-- Vice Services: fixed-zone backup team (independent of companion AI).
local NPC = require("npc_director")
local Nav = require("world_nav")
local Location = require("vcser_location")
local Protection = require("vcser_protection")
local Backup = {}
Backup.radii = {"40 m", "60 m", "90 m"}
local ZERO = string.rep("\0",16)
local MODELS = {
    "s_m_x_yh_yhotelstaffsecurityexterior_00",
    "s_m_x_yh_yhotelstaffsecurityinterior_00",
    "s_m_x_aa_lplsecurity_00",
    "s_m_x_aa_sprunksecurity_00",
    "s_m_x_cellerica_security_01",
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
local function pos(h)
    if not exists(h) then return nil end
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
local function make_posts(center,radius,count)
    -- Separate fixed posts and short patrol loops; no player-follow task.
    local posts={}
    local start=math.random()*math.pi*2
    for i=1,count do
        local a=start+(i-1)*math.pi*2/count
        local found=nil
        for _,ring in ipairs({0.48,0.30,0.65}) do
            for j=0,5 do
                local q=nav_point(center,a+(j-2.5)*0.20,radius*ring,7)
                if q and distance(q,center)<radius-5 and Location.at(q)==0 then
                    local clear=true
                    for _,p in ipairs(posts) do
                        if distance(q,p)<8 then clear=false; break end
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
    member.retryAt=nil
    member.task_failed=nil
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
    Protection.configure(ctx,config,true)
    ctx.team_size=ctx.ai_settings.team_size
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
    if Location.of(ctx.owner)~=0 then ctx.failure="Backup needs an outdoor zone"; return end
    ctx.posts=make_posts(ctx.center,ctx.radius,ctx.team_size)
    if not ctx.posts then ctx.failure="No suitable patrol positions"; return end
    ctx.models=select_models()
    if #ctx.models==0 then ctx.failure="No backup models available"; return end
    ctx.armed=config.armed~=false
    marker(ctx)
end

local function spawn_next(ctx)
    local index=ctx.next_member
    local post=ctx.posts[index]
    local q=nil
    for i=0,6 do
        local v=if i==0 then post else nav_point(post,i*math.pi/3,6,3)
        if inside(ctx,v,5) and Location.at(v)==0 then
            local out=buffer.create(16)
            local found=read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                v.x,v.y,v.z,3.0,true,true,out,false,false,false,false)
            if found==false then q=v; break end
        end
    end
    if not q then
        ctx.spawnRetries=(ctx.spawnRetries or 0)+1
        ctx.spawnDelay=1
        if ctx.spawnRetries>=5 then ctx.failure="Patrol spawn positions occupied or unavailable" end
        return
    end
    ctx.spawnRetries=0
    local model=ctx.models[(index-1)%#ctx.models+1]
    ctx.pending=true
    ctx.cast:spawn_async({model=model,x=q.x,y=q.y,z=q.z,heading=0,
        snap_ground=false,behavior="none",block_non_temp_events=true,
        tag="vice_backup",search_radius=3,timeout_ms=15000},function(ped,err)
        ctx.pending=false
        ctx.spawn_result={ped=ped,error=err,index=index}
    end)
end
local function setup_member(ctx,result)
    local ped=result.ped
    if not alive(ped) or ped==ctx.owner or (ctx.is_friendly and ctx.is_friendly(ped))
        or not inside(ctx,pos(ped),0) or Location.of(ped)~=0 then return false end
    for _,member in ipairs(ctx.members) do
        if member.ped==ped then return false end
    end
    -- Some police/tactical models keep native law behavior despite faction
    -- overrides. Reject confirmed law peds before charging the customer.
    if read("PED::_IS_PED_A_COP","h->b",ped)==true then return false end
    local link={owner=ctx.owner,ped=ped}
    ctx.alliances[ped]=link
    if not Protection.align(link) then return false end
    if ctx.armed and not NPC.give_loadout(ped,NPC.LOADOUTS.POLICE_OFFICER) then return false end
    local post=ctx.posts[result.index]
    table.insert(ctx.members,{ped=ped,post=post,index=result.index,command=99,
        task=nil,target=nil,patrol_wait=0,goal=nil,goal_age=0})
    ctx.team_alive=#ctx.members
    return inside(ctx,pos(ped),0)
end
function Backup.dispatch(ctx,dt)
    if ctx.failure then return false,ctx.failure end
    ctx.elapsed=ctx.elapsed+dt
    ctx.cast:tick(dt)
    if ctx.cancelled then
        if not ctx.pending then return false,"Backup cancelled" end
        return false
    end
    if ctx.elapsed>math.max(85,ctx.team_size*20) then return false,"Backup arrival timed out" end
    if ctx.spawn_result then
        local result=ctx.spawn_result; ctx.spawn_result=nil
        if not setup_member(ctx,result) then return false,"Backup member unavailable" end
        ctx.next_member=ctx.next_member+1
    end
    ctx.ai_status=string.format("Deploying team %d/%d",#ctx.members,ctx.team_size)
    if #ctx.members==ctx.team_size then
        local ready=0
        for _,m in ipairs(ctx.members) do
            if not alive(m.ped) or Location.of(m.ped)~=0 or not inside(ctx,pos(m.ped),0) then
                return false,"Team not ready in zone"
            end
            local key=ctx.armed and read("WEAPON::GET_BEST_PED_WEAPON","h,b,b->u32",m.ped,false,false) or nil
            if not ctx.armed or (type(key)=="number" and key~=0 and key~=0x5595784F and
                read("WEAPON::IS_WEAPON_VALID","u32->b",key)==true and
                read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",m.ped,key,0,false)==true) then
                ready=ready+1
            end
        end
        ctx.team_ready=ready
        if ready==ctx.team_size then Protection.poll(ctx,0); ctx.ai_status="Patrol active"; return true end
        ctx.gear_wait=(ctx.gear_wait or 0)+dt
        ctx.ai_status="Confirming team equipment"
        if ctx.gear_wait>6 then return false,"Team equipment unavailable" end
        return false
    end
    ctx.spawnDelay=math.max(0,(ctx.spawnDelay or 0)-dt)
    if not ctx.pending and ctx.spawnDelay==0 then spawn_next(ctx) end
    return false
end

local function set_task(m,name,interval,fn)
    if m.task==name and m.command<interval then return true end
    if m.retryAt and m.command<m.retryAt then return false end
    if not fn() then
        m.task=nil; m.target=nil; m.command=0; m.retryAt=0.8; m.task_failed=true
        return false
    end
    m.retryAt=nil
    m.task_failed=nil
    m.task=name; m.command=0; return true
end
local function sector_goal(ctx,m)
    -- Each member covers a different wedge of the fixed zone, rather than
    -- walking tiny circles around a single point.
    local a=math.atan2(m.post.y-ctx.center.y,m.post.x-ctx.center.x)
    for _=1,5 do
        local angle=a+(math.random()*0.8-0.4)
        local radius=ctx.radius*(0.30+math.random()*0.42)
        local q=nav_point(ctx.center,angle,radius,6)
        if inside(ctx,q,6) and Location.at(q)==0 then return q end
    end
    return m.post
end
local function patrol(ctx,m,p,dt)
    if m.target then stop_task(m) end
    if not inside(ctx,p,5) or Location.of(m.ped)~=0 then
        if m.task~="return" then stop_task(m) end
        set_task(m,"return",2,function() return walk(m.ped,m.post,2.5) end)
        return "return"
    end
    m.goal_age=(m.goal_age or 0)+dt
    -- A valid navmesh endpoint is not proof of a traversable route.
    -- Abandon a blocked patrol leg early instead of restarting it forever.
    if m.goal and p and distance(m.goal,p)>=3 then
        if not m.progress_pos or distance(p,m.progress_pos)>=1.0 then
            m.progress_pos=p; m.stuck_time=0
        else
            m.stuck_time=(m.stuck_time or 0)+dt
        end
        if m.stuck_time>=Protection.setting(ctx,"stuck_timeout",6) then
            stop_task(m)
            m.goal=nil; m.goal_age=0; m.stuck_time=0; m.progress_pos=nil
        end
    else
        m.stuck_time=0; m.progress_pos=nil
    end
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
        m.stuck_time=0; m.progress_pos=p
        m.task=nil
    end
    set_task(m,"patrol",12,function() return walk(m.ped,m.goal,1.4) end)
    return "patrol"
end
-- Report accepted script tasks, not an assertion that the engine is
-- actually executing them. Update on every tick, including boundary checks.
local function summarize(ctx)
    local fighting,patrolling,returning,injured,restoring,waiting,living=0,0,0,0,0,0,0
    for _,m in ipairs(ctx.members) do
        local status
        if not m.present then status="Unavailable"
        else
            living+=1
            if m.loyalty_paused then restoring+=1; status="Restoring alliance"
            elseif m.task_failed then waiting+=1; status="Task retry"
            elseif m.task=="defend" and m.target then fighting+=1; status="Defending"
            elseif m.task=="retreat" or m.task=="retreat_wait" then injured+=1; status="Retreating"
            elseif m.task=="return" then returning+=1; status="Returning"
            elseif m.task=="patrol" or m.task=="wait" then patrolling+=1; status="Patrolling"
            else waiting+=1; status="Awaiting task" end
        end
        m.status=status
    end
    ctx.team_alive=living
    ctx.team_fighting=fighting
    ctx.team_patrolling=patrolling
    ctx.team_returning=returning
    ctx.team_injured=injured
    ctx.team_restoring=restoring
    ctx.team_waiting=waiting
    if restoring>0 then ctx.ai_status="Restoring alliance"
    elseif fighting>0 then ctx.ai_status=string.format("Defending zone (%d/%d)",fighting,living)
    elseif injured>0 then ctx.ai_status="Injured members retreating"
    elseif returning>0 then ctx.ai_status="Returning to posts"
    elseif waiting>0 then ctx.ai_status="Assigning patrol tasks"
    else ctx.ai_status="Patrolling zone" end
end
function Backup.tick(ctx,dt)
    ctx.cast:tick(dt)
    if ctx.proactive==nil then ctx.proactive=true end
    local customerInside=inside(ctx,pos(ctx.owner),0) and Location.of(ctx.owner)==0
    if not customerInside and ctx.protection then
        -- Drop customer threats immediately. Team self-defense stays active.
        Protection.drop_victim(ctx,ctx.owner)
    end
    ctx.scan_timer=ctx.scan_timer+dt
    local living=0
    ctx.allianceTimer=(ctx.allianceTimer or 0)-dt
    local refresh=ctx.allianceTimer<=0
    if refresh then ctx.allianceTimer=2 end
    for _,m in ipairs(ctx.members) do
        m.present=alive(m.ped)
        if m.present then
            living=living+1
            local link=ctx.alliances and ctx.alliances[m.ped]
            if refresh and link then
                local matched=Protection.align(link)
                link.failures=matched and 0 or (link.failures or 0)+1
                if link.hostileRelation or link.failures>=2 then return "Patrol alliance lost" end
            end
            local loyalty=link and Protection.watchdog(ctx,link,dt)
            if loyalty=="lost" then return "Patrol alliance lost" end
            m.loyalty_paused=loyalty=="paused"
            if m.loyalty_paused then
                m.target=nil; m.task=nil; m.command=99; m.retryAt=nil; m.task_failed=nil
                continue
            end
            m.command=m.command+dt
            local p=pos(m.ped)
            -- Enforce the fixed boundary every tick, not only on a threat scan.
            if m.target and (not inside(ctx,p,3) or Location.of(m.ped)~=0
                or not alive(m.target) or Protection.friendly(ctx,m.target) or not Protection.within(ctx,m.target)
                or (not customerInside and (not ctx.protection or not ctx.protection.foes[m.target]))) then
                if not Protection.within(ctx,m.target) then Protection.forget(ctx,m.target) end
                stop_task(m)
            end
            if not inside(ctx,p,0) or Location.of(m.ped)~=0 then
                if m.task~="return" then stop_task(m) end
                set_task(m,"return",2,function() return walk(m.ped,m.post,2.5) end)
            end
        end
    end
    ctx.team_alive=living
    if living==0 then return "Backup team lost" end
    if not Protection.poll(ctx,dt) then summarize(ctx); return end
    local elapsed=ctx.scan_timer; ctx.scan_timer=0
    local enemies=Protection.scan(ctx)
    local assignments={}
    -- Allocate the nearest eligible responders first. At most two members
    -- respond to one target by default so the remainder keep covering their sectors.
    local ranked={}
    for _,m in ipairs(ctx.members) do
        if m.present and not m.loyalty_paused then
            local p=pos(m.ped)
            local cost=math.huge
            for _,e in ipairs(enemies) do
                cost=math.min(cost,e.rank*1000+distance(p,e.position)-(m.target==e.ped and 12 or 0))
            end
            table.insert(ranked,{member=m,position=p,cost=cost})
        end
    end
    table.sort(ranked,function(a,b)
        if a.cost~=b.cost then return a.cost<b.cost end
        return a.member.ped<b.member.ped
    end)
    for _,entry in ipairs(ranked) do
        local m=entry.member
        if m.present then
            local p=entry.position
            local target
            local hp=read("ENTITY::GET_ENTITY_HEALTH","h->i32",m.ped)
            local maxHp=read("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",m.ped,false)
            local injured=type(hp)=="number" and type(maxHp)=="number" and maxHp>0 and hp/maxHp<Protection.setting(ctx,"retreat_health",0.25)
            if not injured and inside(ctx,p,5) and Location.of(m.ped)==0 then
                local available={}
                for _,e in ipairs(enemies) do
                    if (assignments[e.ped] or 0)<Protection.setting(ctx,"responders",2) then table.insert(available,e) end
                end
                target=Protection.pick(available,p,m.target,assignments)
            end
            if injured and #enemies>0 then
                if m.target or m.task=="defend" then stop_task(m) end
                m.goal=nil
                if distance(p,m.post)>3 then
                    set_task(m,"retreat",4,function() return walk(m.ped,m.post,2.0) end)
                else
                    set_task(m,"retreat_wait",4,function()
                        return call("TASK::TASK_STAND_STILL","h,i32->",m.ped,5000)
                    end)
                end
            elseif target then
                if target~=m.target then
                    if m.target then stop_task(m) end
                    m.task=nil
                end
                if set_task(m,"defend",1.2,function() return Protection.engage(ctx,m.ped,target) end) then
                    m.target=target
                    assignments[target]=(assignments[target] or 0)+1
                end
            else
                patrol(ctx,m,p,elapsed)
            end
        end
    end
    summarize(ctx)
end
function Backup.relocate(ctx)
    if Location.of(ctx.owner)~=0 then return false,"Move outdoors first" end
    local center=pos(ctx.owner)
    if not center or distance(center,ctx.center)>ctx.radius*2 then
        return false,"Move closer to the current zone"
    end
    local posts=make_posts(center,ctx.radius,ctx.team_size)
    if not posts then return false,"No suitable patrol positions" end
    ctx.center=center; ctx.posts=posts
    ctx.protection=nil
    for _,m in ipairs(ctx.members) do
        m.post=posts[m.index]; m.goal=nil; m.patrol_wait=0; m.goal_age=0; m.retryAt=nil
        m.stuck_time=0; m.progress_pos=nil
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
function Backup.stop(ctx)
    if ctx.blip then
        local id=ctx.blip
        ctx.blip=nil
        local ok,err=pcall(Nav.remove_blip,id)
        if not ok then vise.log("Vice Backup radius cleanup: "..tostring(err)) end
    end
    if ctx.cast then
        for _,ped in ipairs(ctx.cast:peds()) do
            if ped~=ctx.owner and exists(ped) then
                if alive(ped) then pcall(NPC.clear_tasks,ped,false) end
                call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ped,false)
                local link=ctx.alliances and ctx.alliances[ped]
                if link then Protection.restore(link) end
            end
        end
        ctx.cast:cleanup("release")
    end
    ctx.spawn_result=nil
end
return Backup
