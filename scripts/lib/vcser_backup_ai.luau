-- Vice Services: fixed-zone backup team (independent of companion AI).
local NPC = require("npc_director")
local Nav = require("world_nav")
local Location = require("vcser_location")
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
        for j=0,5 do
            local q=nav_point(center,a+(j-2.5)*0.12,radius*0.48,7)
            if q and distance(q,center)<radius-5 and Location.at(q)==0 then
                local clear=true
                for _,p in ipairs(posts) do
                    if distance(q,p)<8 then clear=false; break end
                end
                if clear then found=q; break end
            end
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
    if alive(member.ped) then NPC.clear_tasks(member.ped,true) end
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
    ctx.original_groups={}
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
    local out=buffer.create(16)
    local found=read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
        post.x,post.y,post.z,3.0,true,true,out,false,false,false,false)
    if found==nil or (found==true and exists(buffer.readstring(out,0,16))) then
        ctx.failure="Patrol spawn position occupied or unavailable"; return
    end
    local model=ctx.models[(index-1)%#ctx.models+1]
    ctx.pending=true
    ctx.cast:spawn_async({model=model,x=post.x,y=post.y,z=post.z,heading=0,
        snap_ground=true,behavior="none",block_non_temp_events=true,
        tag="vice_backup",search_radius=3,timeout_ms=15000},function(ped,err)
        ctx.pending=false
        ctx.spawn_result={ped=ped,error=err,index=index}
    end)
end
local function setup_member(ctx,result)
    local ped=result.ped
    if not alive(ped) or ped==ctx.owner then return false end
    for _,member in ipairs(ctx.members) do
        if member.ped==ped then return false end
    end
    local relation=read("PED::GET_PED_RELATIONSHIP_GROUP_HASH","h->i32",ctx.owner)
    local original=read("PED::GET_PED_RELATIONSHIP_GROUP_HASH","h->i32",ped)
    if type(original)=="number" then ctx.original_groups[ped]=original%4294967296 end
    if type(relation)=="number" and type(original)=="number" then
        call("PED::SET_PED_RELATIONSHIP_GROUP_HASH","h,u32->",ped,relation%4294967296)
    end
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
    if ctx.elapsed>85 then return false,"Backup arrival timed out" end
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
        if ready==ctx.team_size then ctx.ai_status="Patrol active"; return true end
        ctx.gear_wait=(ctx.gear_wait or 0)+dt
        ctx.ai_status="Confirming team equipment"
        if ctx.gear_wait>6 then return false,"Team equipment unavailable" end
        return false
    end
    if not ctx.pending then spawn_next(ctx) end
    return false
end

local function attacking(ped,victim)
    return read("PED::IS_PED_IN_COMBAT","h,h->b",ped,victim)==true
        or read("PED::GET_MELEE_TARGET_FOR_PED","h->h",ped)==victim
end
local function hostile(ctx,ped)
    if ped==ctx.owner or (ctx.is_friendly and ctx.is_friendly(ped)) or
        not alive(ped) or not inside(ctx,pos(ped),3) then return false end
    for _,m in ipairs(ctx.members) do
        if ped==m.ped then return false end
    end
    -- Do not start fights with arbitrary nearby civilians or law enforcement.
    -- Only a confirmed attacker of a team member or the customer in this zone.
    if alive(ctx.owner) and inside(ctx,pos(ctx.owner),0) and attacking(ped,ctx.owner) then return true end
    for _,m in ipairs(ctx.members) do
        if alive(m.ped) and inside(ctx,pos(m.ped),0) and attacking(ped,m.ped) then return true end
    end
    return false
end
local function threats(ctx)
    local result,seen={},{}
    local function scan(p)
        if not p or not inside(ctx,p,0) then return end
        local out=buffer.create(16)
        local found=read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
            p.x,p.y,p.z,9.0,true,true,out,false,false,false,false)
        if found==true then
            local h=buffer.readstring(out,0,16)
            if not seen[h] then
                seen[h]=true
                if hostile(ctx,h) then table.insert(result,h) end
            end
        end
    end
    -- Bounded sampling across the fixed zone, plus positions near the team.
    -- Closest-ped queries cannot enumerate all NPCs.
    scan(ctx.center)
    for i=0,7 do
        local a=i*math.pi/4
        scan({x=ctx.center.x+ctx.radius*0.48*math.cos(a),
            y=ctx.center.y+ctx.radius*0.48*math.sin(a),z=ctx.center.z})
    end
    for _,m in ipairs(ctx.members) do
        local p=pos(m.ped)
        if p then
            for i=0,3 do
                local a=i*math.pi/2
                scan({x=p.x+6*math.cos(a),y=p.y+6*math.sin(a),z=p.z})
            end
        end
        if m.target and not seen[m.target] and hostile(ctx,m.target) then
            seen[m.target]=true; table.insert(result,m.target)
        end
    end
    local p=pos(ctx.owner)
    if inside(ctx,p,0) then
        for i=0,3 do
            local a=i*math.pi/2
            scan({x=p.x+6*math.cos(a),y=p.y+6*math.sin(a),z=p.z})
        end
    end
    return result
end
local function set_task(m,name,interval,fn)
    if m.task==name and m.command<interval then return true end
    if not fn() then m.task=nil; m.command=0; return false end
    m.task=name; m.command=0; return true
end
local function patrol(ctx,m,p,dt)
    if m.target then stop_task(m) end
    if not inside(ctx,p,5) then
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
        local a=math.random()*math.pi*2
        local goal=nav_point(m.post,a,math.min(8,ctx.radius*0.15),5)
        m.goal=inside(ctx,goal,6) and goal or m.post
        m.patrol_wait=0
        m.goal_age=0
        m.task=nil
    end
    set_task(m,"patrol",12,function() return walk(m.ped,m.goal,1.4) end)
    return "patrol"
end
function Backup.tick(ctx,dt)
    ctx.cast:tick(dt)
    ctx.scan_timer=ctx.scan_timer+dt
    local living=0
    for _,m in ipairs(ctx.members) do
        if alive(m.ped) then
            living=living+1
            m.command=m.command+dt
            local p=pos(m.ped)
            -- Enforce the fixed boundary every tick, not only on a threat scan.
            if m.target and (not inside(ctx,p,3) or not hostile(ctx,m.target)) then
                stop_task(m)
            end
            if not inside(ctx,p,0) then
                if m.task~="return" then stop_task(m) end
                set_task(m,"return",2,function() return walk(m.ped,m.post,2.5) end)
            end
        end
    end
    ctx.team_alive=living
    if living==0 then return "Backup team lost" end
    if ctx.scan_timer<0.7 then return end
    local elapsed=ctx.scan_timer; ctx.scan_timer=0
    local enemies=threats(ctx)
    local assignments={}
    local fighting,returning=0,0
    for _,m in ipairs(ctx.members) do
        if alive(m.ped) then
            local p=pos(m.ped)
            local target,score=nil,math.huge
            if inside(ctx,p,5) then
                for _,h in ipairs(enemies) do
                    local d=distance(p,pos(h))+(assignments[h] or 0)*10
                    if d<score then score=d; target=h end
                end
            end
            if target then
                if target~=m.target then stop_task(m) end
                if set_task(m,"defend",4,function() return NPC.set_combat_target(m.ped,target) end) then
                    m.target=target
                    assignments[target]=(assignments[target] or 0)+1
                    fighting=fighting+1
                end
            elseif patrol(ctx,m,p,elapsed)=="return" then
                returning=returning+1
            end
        end
    end
    if returning>0 then ctx.ai_status="Returning to zone"
    elseif fighting>0 then ctx.ai_status="Defending zone"
    else ctx.ai_status="Patrolling zone" end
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
    for _,m in ipairs(ctx.members) do
        m.post=posts[m.index]; m.goal=nil; m.patrol_wait=0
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
    if ctx.blip then Nav.remove_blip(ctx.blip); ctx.blip=nil end
    if ctx.cast then
        for _,ped in ipairs(ctx.cast:peds()) do
            if alive(ped) then
                NPC.clear_tasks(ped,true)
                call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ped,false)
                local group=ctx.original_groups and ctx.original_groups[ped]
                if group then call("PED::SET_PED_RELATIONSHIP_GROUP_HASH","h,u32->",ped,group) end
            end
        end
        ctx.cast:cleanup("release")
    end
end
return Backup
