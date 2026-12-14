-- Vice Services: fixed-zone backup team (independent of companion AI).
local NPC = require("npc_director")
local Nav = require("world_nav")
local Location = require("vcser_location")
local Protection = require("vcser_protection")
local Actor = require("vcser_actor")
local Policy = require("vcser_ai_policy")
local Runtime = require("vcser_ai_runtime")
local Arrival = require("vcser_arrival")
local Team = require("vcser_team_transport")
local Cleanup = require("vcser_cleanup")
local Backup = {}
Backup.radii = {"40 m", "60 m", "90 m"}
local ZERO = string.rep("\0",16)
local MODELS = {
    "s_m_x_yh_yhotelstaffsecurityexterior_00",
    "s_m_x_yh_yhotelstaffsecurityinterior_00",
    "s_m_x_aa_lplsecurity_00",
    "s_m_x_aa_sprunksecurity_00",
    "s_m_x_cellerica_security_01",
    "s_m_x_ca_tacticallight_00",
    "s_m_x_vb_tacticallight_00",
    "s_m_x_kc_tacticallight_00",
}
local function call(name,sig,...)
    return pcall(vise.native.call,name,sig,...)
end
local function read(name,sig,...)
    local ok,a,b,c=call(name,sig,...)
    if ok then return a,b,c end
end
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1000000
end
local function exists(h)
    return type(h)=="string" and #h==16 and h~=ZERO and
        vise.native.handle_valid(h) and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function alive(h)
    return exists(h) and read("PED::IS_PED_DEAD_OR_DYING","h,b->b",h,true)==false
end
local function pos(h,checked)
    if not checked and not exists(h) then return nil end
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function distance(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function inside(ctx,p,margin)
    return p~=nil and distance(ctx.center,p)<=ctx.radius-(margin or 0)
end
local function nav_point(center,angle,radius,probe)
    local x,y=center.x+radius*math.cos(angle),center.y+radius*math.sin(angle)
    local nx,ny,nz=read("PATH::_FIND_CLOSEST_NAVMESH_POINT","v3,f32,i32->v3",
        x,y,center.z,probe or 7.0,0)
    if not (finite(nx) and finite(ny) and finite(nz)) or (nx==0 and ny==0 and nz==0) then return nil end
    local p={x=nx,y=ny,z=nz}
    if math.abs(nz-center.z)>6 or distance(p,{x=x,y=y,z=center.z})>(probe or 7) then return nil end
    return p
end
local function make_posts(center,radius,count,interior)
    -- Separate fixed posts and short patrol loops; no player-follow task.
    local posts={}
    local indoors=interior~=0
    local zone={center=center,radius=radius,zone_interior=interior}
    local rings=indoors and {6,3.5,10,14,20} or {radius*0.48,radius*0.30,radius*0.65}
    local start=math.random()*math.pi*2
    for i=1,count do
        local a=start+(i-1)*math.pi*2/count
        local found=nil
        for _,ring in ipairs(rings) do
            for j=0,5 do
                local q=nav_point(center,a+(j-2.5)*0.20,ring,indoors and 2.5 or 7)
                if q and Location.in_zone(zone,q,Location.at(q),5)
                    and (not indoors or math.abs(q.z-center.z)<=1.8) then
                    local clear=true
                    for _,p in ipairs(posts) do
                        if distance(q,p)<(indoors and 3 or 8) then clear=false; break end
                    end
                    if clear then found=q; break end
                end
            end
            if found then break end
        end
        if not found then return nil end
        table.insert(posts,found)
    end
    return posts
end
local function walk(ped,point,speed)
    -- Documented coordinate movement task; no vehicle is supplied.
    return call("TASK::TASK_GO_TO_COORD_ANY_MEANS","h,v3,f32,h,b,u32,f32->",
        ped,point.x,point.y,point.z,speed or 1.4,ZERO,false,0,2.0)
end
local function stop_task(member)
    if alive(member.ped) then
        local onFoot=read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",member.ped,false,false,false)==false
        NPC.clear_tasks(member.ped,onFoot)
    end
    member.target=nil
    member.task=nil
    member.command=99
end
local function marker(ctx)
    if ctx.blip then Nav.remove_blip(ctx.blip); ctx.blip=nil end
    ctx.blip=Nav.add_radius_blip(ctx.center.x,ctx.center.y,ctx.center.z,ctx.radius)
end
local function select_models()
    local pool={}
    for _,name in ipairs(MODELS) do
        local key=NPC.resolve_model_hash(name)
        if key and read("STREAMING::IS_MODEL_A_PED","u64->b",key)==true then
            table.insert(pool,key)
        end
    end
    for i=#pool,2,-1 do
        local j=math.random(1,i)
        pool[i],pool[j]=pool[j],pool[i]
    end
    return pool
end
function Backup.begin(ctx,config)
    ctx.radius=tonumber(ctx.transport and string.match(ctx.transport,"^%d+")) or 60
    ctx.radius=math.clamp(ctx.radius,40,90)
    ctx.team_size=4
    ctx.team_alive=0
    ctx.team_ready=0
    ctx.center=pos(ctx.owner)
    ctx.members={}
    ctx.alliances={}
    ctx.elapsed=0
    ctx.scan_timer=0
    ctx.next_member=1
    ctx.ai_status="Dispatching backup"
    ctx.cast=NPC.Director.new({default_cleanup_mode="release",auto_cleanup_on_unload=false,
        prune_dead_on_tick=false})
    if not ctx.center then ctx.failure="Zone location unavailable"; return end
    ctx.zone_interior=Location.of(ctx.owner)
    if ctx.zone_interior==nil then ctx.failure="Zone interior unavailable";return end
    ctx.arrival_origins={}
    ctx.posts=make_posts(ctx.center,ctx.radius,ctx.team_size,ctx.zone_interior)
    if not ctx.posts then ctx.failure="No suitable patrol positions"; return end
    ctx.models=select_models()
    if #ctx.models==0 then ctx.failure="No backup models available"; return end
    ctx.armed=config.armed~=false
    ctx.proactive=config.proactive_defense~=false
    ctx.defend_wanted_police=config.defend_wanted_police~=false
    local ok,why=Team.begin(ctx)
    if not ok then ctx.failure=why;return end
    marker(ctx)
end

local function spawn_next(ctx)
    local index=ctx.next_member
    local post=ctx.posts[index]
    local avoid=ctx.arrival_origins or {}
    ctx.arrival_origins=avoid
    local q
    if ctx.state~="replacing" and ctx.team_trip and ctx.team_trip.phase=="boarding" and not ctx.replacing_member then
        q=Team.spawn_point(ctx,avoid)
    else
        local customer=pos(ctx.owner)
        if customer then q=Arrival.foot(ctx.center,ctx.zone_interior or 0,avoid,post,customer) end
    end
    if not q then
        ctx.spawnRetries=(ctx.spawnRetries or 0)+1
        ctx.spawnDelay=1
        if ctx.spawnRetries>=5 then ctx.failure="No safe backup boarding or approach point" end
        return
    end
    ctx.spawnRetries=0
    table.insert(avoid,q)
    local model=ctx.models[(index-1)%#ctx.models+1]
    ctx.pending=true
    ctx.cast:spawn_async({model=model,x=q.x,y=q.y,z=q.z,heading=0,
        snap_ground=false,behavior="none",block_non_temp_events=true,
        tag="vice_backup",search_radius=3,timeout_ms=15000},function(ped,err)
        ctx.pending=false
        ctx.spawn_result={ped=ped,error=err,index=index,origin=q}
    end)
end
local function setup_member(ctx,result,replacement)
    local ped=result.ped
    if not alive(ped) or ped==ctx.owner or (ctx.is_friendly and ctx.is_friendly(ped))
        or Location.of(ped)~=0 or distance(pos(ped),result.origin)>8 then return false end
    for _,member in ipairs(ctx.members) do
        if member.ped==ped then return false end
    end
    if ctx.bridge then
        local ok,why=Actor.check_model(ped,ctx.models[(result.index-1)%#ctx.models+1])
        if not ok then ctx.failure=why;return false end
    end
    local link={owner=ctx.owner,ped=ped}
    ctx.alliances[ped]=link
    if not Protection.align(link) then return false end
    if ctx.armed and not NPC.give_loadout(ped,NPC.LOADOUTS.POLICE_OFFICER) then return false end
    local post=ctx.posts[result.index]
    local profile
    if ctx.bridge then
        local reason
        profile,reason=Actor.start(ctx.bridge,ped,ctx.models[(result.index-1)%#ctx.models+1],"backup")
        if not profile then ctx.failure=reason;return false end
    end
    local member={ped=ped,post=post,index=result.index,command=99,profile=profile,
        task=nil,target=nil,patrol_wait=0,goal=nil,goal_age=0}
    if not replacement then table.insert(ctx.members,member);ctx.team_alive=#ctx.members end
    return member
end
-- Poll the native profile during boarding as well as walking: do not leave
-- a two-second ASI reply waiting until the vehicle has reached the zone.
local function equipment_ready(ctx,m,dt)
    if not alive(m.ped) then return false,"Backup member lost before arrival" end
    local profileReady=true
    if ctx.bridge then
        local ok,why=Actor.poll(ctx.bridge,m.profile)
        if ok==false then return false,why end
        profileReady=ok==true
    end
    local key=ctx.armed and read("WEAPON::GET_BEST_PED_WEAPON","h,b,b->u32",m.ped,false,false) or nil
    local armed=not ctx.armed or (type(key)=="number" and key~=0 and key~=0x5595784F and
        read("WEAPON::IS_WEAPON_VALID","u32->b",key)==true and
        read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",m.ped,key,0,false)==true)
    if not armed or not profileReady then
        m.gear_wait=(m.gear_wait or 0)+dt
        if m.gear_wait>12 then return false,"Backup equipment unavailable" end
    else m.gear_wait=0 end
    return armed and profileReady
end
-- Activation still requires all four members at their assigned posts.
local function arrival_ready(ctx,m,dt)
    local equipped,why=equipment_ready(ctx,m,dt)
    if why then return false,why end
    local p=pos(m.ped)
    if not p then return false,"Backup member position unavailable" end
    m.command=(m.command or 0)+dt
    local arrived=Location.in_zone(ctx,p,Location.of(m.ped),0) and distance(p,m.post)<=4
        and ((ctx.zone_interior or 0)==0 or math.abs(p.z-m.post.z)<=1.8)
    if not arrived then
        local watch=Runtime.arrival_watch(m,"post",p,dt,6,.7)
        if watch=="failed" or watch=="unavailable" then return false,"Backup member approach blocked" end
        if watch then
            m.task=nil;m.retryAt=nil;m.command=99
            if watch=="retry" then vise.log("Vice Backup: retrying member approach "..tostring(m.index)) end
        end
        if not Runtime.issue(m,"arrive",math.huge,function()return walk(m.ped,m.post,2.2)end,"task","command") then
            return false,"Backup approach unavailable"
        end
        return false
    end
    Runtime.reset_arrival(m)
    Runtime.issue(m,"arrived",4,function()
        return call("TASK::TASK_STAND_STILL","h,i32->",m.ped,5000)
    end,"task","command")
    return equipped
end
function Backup.dispatch(ctx,dt)
    if ctx.failure then return false,ctx.failure end
    ctx.elapsed=ctx.elapsed+dt
    ctx.cast:tick(dt)
    local trip=ctx.team_trip
    if ctx.cancelled then
        if ctx.pending then return false end
        if Team.cancel(ctx,dt) then return false,"Backup cancelled" end
        return false
    end
    if ctx.elapsed>240 and not ctx.pending then return false,"Backup arrival timed out" end
    if not trip then return false,"Backup vehicle dispatch unavailable" end
    if trip.phase=="stream" or trip.phase=="await" then
        local ready,why=Team.prepare(ctx,dt)
        if why then return false,why end
        if not ready then return false end
    end
    if trip.phase=="boarding" then
        if ctx.spawn_result then
            local result=ctx.spawn_result;ctx.spawn_result=nil
            if not setup_member(ctx,result) then return false,ctx.failure or "Backup member unavailable" end
            ctx.next_member+=1
        end
        local boarded,equipped=0,0
        for _,m in ipairs(ctx.members) do
            local gear,why=equipment_ready(ctx,m,dt)
            if why then return false,why end
            if gear then equipped+=1 end
            local seated,reason=Team.board(ctx,m,dt)
            if reason then return false,reason end
            if seated then boarded+=1 end
        end
        ctx.ai_status=string.format("Boarding SUV %d/%d",boarded,ctx.team_size)
        if boarded==ctx.team_size and equipped==ctx.team_size then
            local _,why=Team.trip(ctx,dt)
            return false,why
        end
        ctx.spawnDelay=math.max(0,(ctx.spawnDelay or 0)-dt)
        if #ctx.members<ctx.team_size and not ctx.pending and ctx.spawnDelay==0 then spawn_next(ctx) end
        return false
    elseif trip.phase~="done" then
        -- Nothing can walk to a post until the whole squad has exited.
        local ready,why=Team.trip(ctx,dt)
        if why then return false,why end
        if not ready then return false end
    end
    local ready=0
    for _,m in ipairs(ctx.members) do
        local ok,why=arrival_ready(ctx,m,dt)
        if why then return false,why end
        if ok then ready+=1 end
    end
    ctx.team_ready=ready
    ctx.ai_status=string.format("Walking to posts %d/%d",ready,ctx.team_size)
    if ready==ctx.team_size and #ctx.members==ctx.team_size then
        Protection.poll(ctx,0);ctx.ai_status="Patrol active";return true
    end
    return false
end

local function set_task(m,name,interval,fn)
    return Runtime.issue(m,name,interval,fn,"task","command")
end
local function sector_goal(ctx,m)
    -- Each member covers a different wedge of the fixed zone, rather than
    -- walking tiny circles around a single point.
    if (ctx.zone_interior or 0)~=0 then
        for i=1,5 do
            local q=nav_point(m.post,math.random()*math.pi*2,2.5,2)
            if q and Location.in_zone(ctx,q,Location.at(q),5) and math.abs(q.z-m.post.z)<=1.8 then return q end
        end
        return m.post
    end
    local a=math.atan2(m.post.y-ctx.center.y,m.post.x-ctx.center.x)
    for _=1,5 do
        local angle=a+(math.random()*0.8-0.4)
        local radius=ctx.radius*(0.30+math.random()*0.42)
        local q=nav_point(ctx.center,angle,radius,6)
        if inside(ctx,q,6) and Location.at(q)==0 then return q end
    end
    return m.post
end
local function patrol(ctx,m,p,dt,interior)
    if m.target then stop_task(m) end
    if not Location.in_zone(ctx,p,interior,5) then
        if m.task~="return" then stop_task(m) end
        set_task(m,"return",2,function() return walk(m.ped,m.post,2.5) end)
        return "return"
    end
    m.goal_age=(m.goal_age or 0)+dt
    if not m.goal or distance(m.goal,p)<3 or m.goal_age>=16 then
        if m.goal and distance(m.goal,p)<3 and m.patrol_wait<3 then
            m.patrol_wait=m.patrol_wait+dt
            set_task(m,"wait",5,function()
                return call("TASK::TASK_STAND_STILL","h,i32->",m.ped,4000)
            end)
            return "patrol"
        end
        m.goal=sector_goal(ctx,m)
        m.patrol_wait=0
        m.goal_age=0
        m.task=nil
    end
    set_task(m,"patrol",12,function() return walk(m.ped,m.goal,1.4) end)
    return "patrol"
end
function Backup.tick(ctx,dt)
    ctx.cast:tick(dt)
    if ctx.proactive==nil then ctx.proactive=true end
    local customerInside=Location.in_zone(ctx,pos(ctx.owner),Location.of(ctx.owner),0)
    if not customerInside and ctx.protection then
        -- Drop customer threats immediately. Team self-defense stays active.
        for ped,foe in pairs(ctx.protection.foes) do
            if foe.victim==ctx.owner then ctx.protection.foes[ped]=nil end
        end
    end
    ctx.scan_timer=ctx.scan_timer+dt
    local living,missing=0,0
    local ranked={}
    ctx.allianceTimer=(ctx.allianceTimer or 0)-dt
    local refresh=ctx.allianceTimer<=0
    if refresh then ctx.allianceTimer=2 end
    for _,m in ipairs(ctx.members) do
        local observed=Actor.loss(m.ped)
        if observed=="alive" then
            m.missing_time=0
            living=living+1
            local link=ctx.alliances and ctx.alliances[m.ped]
            if refresh and link then
                local matched=Protection.align(link)
                link.failures=matched and 0 or (link.failures or 0)+1
                if link.hostileRelation or link.failures>=2 then return "Patrol alliance lost" end
            end
            m.command=m.command+dt
            local p=pos(m.ped,true)
            local interior=Location.of(m.ped)
            table.insert(ranked,{member=m,position=p,interior=interior})
            -- Enforce the fixed boundary every tick, not only on a threat scan.
            if m.target then
                local validTarget=alive(m.target) and Protection.within(ctx,m.target)
                if not Location.in_zone(ctx,p,interior,3) or not validTarget
                    or (not customerInside and (not ctx.protection or not ctx.protection.foes[m.target])) then
                    if not validTarget then Protection.forget(ctx,m.target) end
                    stop_task(m)
                end
            end
            if not Location.in_zone(ctx,p,interior,0) then
                if m.task~="return" then stop_task(m) end
                set_task(m,"return",2,function() return walk(m.ped,m.post,2.5) end)
            end
        elseif observed=="confirmed_dead" then
            if not m.loss_reported then m.loss_reported=true;ctx.loss_index=ctx.loss_index or m.index end
        else
            m.missing_time=(m.missing_time or 0)+dt
            if m.missing_time<=30 then missing+=1 end
        end
    end
    ctx.team_alive=living
    if living==0 then
        if missing>0 and not ctx.loss_index then ctx.ai_status="Reconnecting to patrol";return end
        return "Backup team lost"
    end
    if not Protection.poll(ctx,dt) then return end
    local elapsed=ctx.scan_timer; ctx.scan_timer=0
    local enemies=Protection.scan(ctx)
    local assignments={}
    local fighting,returning,injuredCount=0,0,0
    -- Allocate the nearest eligible responders first. At most two members
    -- respond to one target so the remainder keep covering their sectors.
    if #enemies>0 then
        for _,entry in ipairs(ranked) do
            local cost=math.huge
            for _,e in ipairs(enemies) do
                cost=math.min(cost,e.rank*1000+distance(entry.position,e.position))
            end
            entry.cost=cost
        end
        table.sort(ranked,function(a,b)
            if a.cost~=b.cost then return a.cost<b.cost end
            return a.member.ped<b.member.ped
        end)
    end
    for _,entry in ipairs(ranked) do
        local m=entry.member
        if entry.position then
            local p=entry.position
            local target
            local injured=Policy.injured(m,Actor.ratio(m.ped))
            if not injured and Location.in_zone(ctx,p,entry.interior,5) then
                target=Protection.pick(enemies,p,m.target,assignments,2)
            end
            if injured and #enemies>0 then
                injuredCount=injuredCount+1
                if m.target or m.task=="defend" then stop_task(m) end
                m.goal=nil
                if distance(p,m.post)>3 then
                    set_task(m,"retreat",4,function() return walk(m.ped,m.post,2.0) end)
                else
                    set_task(m,"retreat_wait",4,function()
                        return call("TASK::TASK_STAND_STILL","h,i32->",m.ped,5000)
                    end)
                end
                returning=returning+1
            elseif target then
                local continuing=target==m.target and m.task=="defend" and not m.retryAt
                if target~=m.target then
                    if m.target then stop_task(m) end
                    m.task=nil
                end
                if set_task(m,"defend",1.2,function() return Protection.engage(ctx,m.ped,target,continuing) end) then
                    m.target=target
                    assignments[target]=(assignments[target] or 0)+1
                    fighting=fighting+1
                end
            elseif patrol(ctx,m,p,elapsed,entry.interior)=="return" then
                returning=returning+1
            end
        end
    end
    ctx.team_fighting=fighting
    ctx.team_patrolling=math.max(0,living-fighting-returning)
    ctx.team_injured=injuredCount
    if fighting>0 then ctx.ai_status=string.format("Defending zone (%d/%d)",fighting,living)
    elseif returning>0 then ctx.ai_status="Returning to posts"
    else ctx.ai_status="Patrolling zone" end
end
-- A replacement fills the original sector, never creates a second team.
function Backup.replace_begin(ctx,index)
    local at=nil
    for i,m in ipairs(ctx.members) do
        if m.index==index and m.loss_reported and Actor.loss(m.ped)~="alive" then at=i;break end
    end
    if not at then return false,"Lost member not confirmed" end
    local lost=table.remove(ctx.members,at)
    ctx.alliances[lost.ped]=nil
    if exists(lost.ped) then ctx.cast:release(lost.ped) end
    ctx.next_member=index;ctx.spawnRetries=0;ctx.spawnDelay=0
    ctx.replacing_member=true
    ctx.arrival_origins={}
    ctx.pending=false;ctx.spawn_result=nil;ctx.failure=nil
    ctx.replacement_elapsed=0;ctx.replacement_member=nil;ctx.replacement_ped=nil
    ctx.ai_status="Deploying replacement"
    return true
end
function Backup.replace_abort(ctx)
    local m=ctx.replacement_member
    if m then Actor.cancel(ctx.bridge,m.profile) end
    local ped=ctx.replacement_ped
    if ped and alive(ped) then
        if ctx.alliances[ped] then
            NPC.clear_tasks(ped,false)
            Protection.restore(ctx.alliances[ped])
        end
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ped,false)
    end
    if ped then
        ctx.alliances[ped]=nil
        if exists(ped) then ctx.cast:release(ped) end
    end
    ctx.replacement_member=nil;ctx.replacement_ped=nil;ctx.spawn_result=nil
    ctx.failure=nil;ctx.loss_index=nil;ctx.replacing_member=nil
    ctx.ai_status="Patrolling with reduced team"
end
function Backup.replace_drain(ctx,dt)
    ctx.cast:tick(dt)
    if ctx.pending then return false end
    if ctx.spawn_result then
        local ped=ctx.spawn_result.ped
        if ped and ped~=ctx.owner and not (ctx.is_friendly and ctx.is_friendly(ped)) then ctx.replacement_ped=ped end
        ctx.spawn_result=nil
    end
    return true
end
function Backup.replace_step(ctx,dt)
    ctx.replacement_elapsed=(ctx.replacement_elapsed or 0)+dt
    if ctx.cancelled then
        ctx.cast:tick(dt)
        if ctx.pending then return false end
        return false,"Replacement cancelled"
    end
    local reason=Backup.tick(ctx,dt)
    if reason and reason~="Backup team lost" then return false,reason end
    if ctx.failure then return false,ctx.failure end
    if ctx.replacement_elapsed>135 then return false,"Replacement arrival timed out" end
    if ctx.spawn_result then
        local result=ctx.spawn_result;ctx.spawn_result=nil
        if result.ped and result.ped~=ctx.owner and not (ctx.is_friendly and ctx.is_friendly(result.ped)) then
            ctx.replacement_ped=result.ped
        end
        local m=setup_member(ctx,result,true)
        if not m then return false,ctx.failure or "Replacement member unavailable" end
        ctx.replacement_member=m
    end
    local m=ctx.replacement_member
    if m then
        local ready,why=arrival_ready(ctx,m,dt)
        if why then return false,why end
        if ready then
            table.insert(ctx.members,m);ctx.team_alive=(ctx.team_alive or 0)+1
            ctx.replacement_member=nil;ctx.replacement_ped=nil;ctx.loss_index=nil;ctx.replacing_member=nil
            ctx.ai_status="Patrol replacement ready";return true
        end
        ctx.ai_status="Replacement approaching from street"
        return false
    end
    ctx.spawnDelay=math.max(0,(ctx.spawnDelay or 0)-dt)
    if not ctx.pending and ctx.spawnDelay==0 then spawn_next(ctx) end
    ctx.ai_status="Deploying replacement"
    return false
end

function Backup.relocate(ctx)
    local interior=Location.of(ctx.owner)
    if interior==nil then return false,"Location unavailable" end
    local center=pos(ctx.owner)
    if not center or distance(center,ctx.center)>ctx.radius*2 then
        return false,"Move closer to the current zone"
    end
    local posts=make_posts(center,ctx.radius,ctx.team_size,interior)
    if not posts then return false,"No suitable patrol positions" end
    ctx.center=center; ctx.posts=posts;ctx.zone_interior=interior
    ctx.protection=nil
    for _,m in ipairs(ctx.members) do
        m.post=posts[m.index]; m.goal=nil; m.patrol_wait=0; m.goal_age=0; m.retryAt=nil
        stop_task(m)
    end
    marker(ctx)
    ctx.ai_status="Relocating zone"
    ctx.scan_timer=1
    return true
end
function Backup.cancel(ctx)
    ctx.cancelled=true
    ctx.ai_status="Cancelling backup"
end
function Backup.drain(ctx,dt)
    if ctx.blip then Nav.remove_blip(ctx.blip);ctx.blip=nil end
    if ctx.replacement_member then Actor.cancel(ctx.bridge,ctx.replacement_member.profile) end
    for _,m in ipairs(ctx.members or {}) do
        Actor.cancel(ctx.bridge,m.profile)
        if not m.cleanup_quiet and alive(m.ped) then
            if read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",m.ped,false,false,false)==false then NPC.clear_tasks(m.ped,false) end
            local link=ctx.alliances and ctx.alliances[m.ped]
            if link then Protection.restore(link);ctx.alliances[m.ped]=nil end
            call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",m.ped,false)
            m.cleanup_quiet=true
        end
    end
    if not Cleanup.drain_cast(ctx.cast,dt) then return false end
    ctx.pending=false
    return Team.cancel(ctx,dt)
end
function Backup.stop(ctx)
    Team.stop(ctx)
    if ctx.replacement_member then Actor.cancel(ctx.bridge,ctx.replacement_member.profile) end
    for _,m in ipairs(ctx.members or {}) do Actor.cancel(ctx.bridge,m.profile) end
    if ctx.blip then Nav.remove_blip(ctx.blip); ctx.blip=nil end
    if ctx.cast then
        for _,ped in ipairs(ctx.cast:peds()) do
            if alive(ped) then
                if read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)==false then
                    NPC.clear_tasks(ped,false)
                end
                call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ped,false)
                local link=ctx.alliances and ctx.alliances[ped]
                if link then Protection.restore(link) end
            end
        end
        ctx.cast:cleanup("release")
    end
end
return Backup
