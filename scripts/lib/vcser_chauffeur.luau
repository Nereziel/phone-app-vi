-- The customer selects the car by sitting in it. Never take a nearby car.
local NPC = require("npc_director")
local Location = require("vcser_location")
local Cleanup = require("vcser_cleanup")
local Runtime = require("vcser_ai_runtime")
local Driver = {styles={"Relaxed","Normal","Express"}}
local speeds = {Relaxed=10, Normal=15, Express=21}
local models = {
    "a_m_x_aa_rydemepremiumdriver_mixed_mixed_mid_00",
    "a_f_x_aa_rydemepremiumdriver_mixed_mixed_mid_00",
    "a_m_x_aa_rydemedriver_mixed_mixed_mid_00",
}

local function read(name,sig,...)
    local ok,a,b,c=pcall(vise.native.call,name,sig,...)
    if ok then return a,b,c end
end
local function task(name,sig,...)
    local ok,err=pcall(vise.native.call,"TASK::"..name,sig,...)
    if not ok then vise.log("Chauffeur "..name..": "..tostring(err)) end
    return ok
end
local function exists(h)
    return type(h)=="string" and #h==16 and vise.native.handle_valid(h)
        and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function alive(ped)
    return exists(ped) and read("PED::IS_PED_DEAD_OR_DYING","h,b->b",ped,true)==false
end
local function point(x,y,z)
    if type(x)=="number" and type(y)=="number" and type(z)=="number"
        and math.abs(x)<100000 and math.abs(y)<100000 and math.abs(z)<100000
        and (x~=0 or y~=0 or z~=0) then return {x=x,y=y,z=z} end
end
local function pos(h)
    return point(read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true))
end
local function dist(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function vehicle(ped)
    return read("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
end
local function seat(c,i)
    return read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",c.car,i)
end
local function free(c,i)
    return read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",c.car,i)==true
end
local function stopped(c)
    return (read("ENTITY::GET_ENTITY_SPEED","h->f32",c.car) or math.huge)<0.5
end
local function passenger(c,ped)
    if not ped or vehicle(ped)~=c.car then return false end
    for i=0,c.capacity-1 do
        if seat(c,i)==ped then return true end
    end
    return false
end
local function escort(c)
    local g=c.guard()
    if g and not g.cancelled and not g.diagnostic and g.mode~="hold" then return g end
end
local function space(c)
    local g=escort(c)
    local needed=passenger(c,c.owner) and 0 or 1
    if g and not passenger(c,g.ped) then needed+=1 end
    for i=0,c.capacity-1 do
        if free(c,i) then needed-=1 end
    end
    return needed<=0
end
local function sidewalk(p)
    if not p then return end
    for i=0,7 do
        local a=i*math.pi/4
        local q=point(read("PATH::_FIND_CLOSEST_NAVMESH_POINT","v3,f32,i32->v3",
            p.x+12*math.cos(a),p.y+12*math.sin(a),p.z,5.0,0))
        if q and dist(p,q)>6 and dist(p,q)<19 and math.abs(p.z-q.z)<2.5 and Location.at(q)==0
            and read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                q.x,q.y,q.z,2.0,true,true,buffer.create(16),false,false,false,false)==false then
            return q
        end
    end
end
function Driver.begin(c)
    c.car=vehicle(c.owner)
    if not exists(c.car) or not stopped(c) or Location.of(c.owner)~=0 then
        c.failure="Sit in a parked car outside"; return
    end
    local model=read("ENTITY::GET_ENTITY_MODEL","h->u64",c.car)
    if not model or read("VEHICLE::IS_THIS_MODEL_A_CAR","u64->b",model)~=true then
        c.failure="A passenger car is required"; return
    end
    if seat(c,-1)~=c.owner and not free(c,-1) then c.failure="Driver seat occupied"; return end
    c.capacity=read("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",c.car)
    if type(c.capacity)~="number" or c.capacity<1 or c.capacity>15 or not space(c) then
        c.failure="Not enough passenger seats"; return
    end
    local q=sidewalk(pos(c.car))
    if not q then c.failure="No safe driver arrival point"; return end
    local first=math.random(#models)
    for i=0,#models-1 do
        local key=NPC.resolve_model_hash(models[(first+i-1)%#models+1])
        if key and read("STREAMING::IS_MODEL_A_PED","u64->b",key)==true then
            c.cast=NPC.Director.new({default_cleanup_mode="release",auto_cleanup_on_unload=false})
            c.elapsed,c.cooldown,c.poll=0,0,0
            c.ai_status="Driver coming. Free driver seat"
            c.cast:spawn_async({model=key,x=q.x,y=q.y,z=q.z,heading=0,snap_ground=false,
                behavior="none",block_non_temp_events=true,search_radius=3,timeout_ms=15000,
                tag="vice_chauffeur"},function(ped,err)
                c.ped=ped
                if not ped then c.failure=err or "Driver unavailable" end
            end)
            return
        end
    end
    c.failure="Driver model unavailable"
end

function Driver.cancel(c)
    c.cancelled=true
    c.ai_status="Cancelling"
end
function Driver.dispatch(c,dt)
    if c.failure then return false,c.failure end
    c.cast:tick(dt)
    c.elapsed+=dt
    if c.cancelled and c.ped then return false,"Cancelled" end
    if c.failure or c.elapsed>90 then return false,c.failure or "Driver timed out" end
    if not exists(c.car) or not stopped(c) then return false,"Keep car parked" end
    if not c.ped then return false end
    if not alive(c.ped) then return false,"Driver unavailable" end
    local current=seat(c,-1)
    c.canBoard=false
    if current==c.ped then
        Runtime.reset_arrival(c)
        c.canBoard=true
        c.ai_status="Enter as passenger"
        if passenger(c,c.owner) and space(c) then
            c.ai_status="Ready. Choose destination"
            return true
        end
    elseif current==c.owner then
        Runtime.reset_arrival(c)
        c.ai_status="Exit to free driver seat"
    elseif free(c,-1) then
        c.ai_status="Driver boarding"
        local watch=Runtime.arrival_watch(c,"driver_board",pos(c.ped),dt,12,.7)
        if watch=="failed" or watch=="unavailable" then return false,"Driver approach blocked" end
        if watch then
            if not task("TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",c.ped,c.car,12000,-1,1.5,1) then
                return false,"Cannot enter car"
            end
            if watch=="retry" then c.ai_status="Retrying driver boarding" end
        end
    elseif exists(current) then return false,"Another driver took the seat" end
    return false
end

local function brake(c)
    task("TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",c.ped,c.car,27,1500)
end
local function halt(c,message)
    c.route,c.goal,c.distance=nil,nil,nil
    c.ai_status=message
    c.braking=true
    c.poll=0
    brake(c)
end
function Driver.command(c,action)
    if c.ending or c.cancelled then return end
    if action=="board" then
        if not exists(c.car) or not stopped(c) or not c.ped or seat(c,-1)~=c.ped
            or exists(vehicle(c.owner)) or dist(pos(c.owner),pos(c.car))>12 then return end
        for i=0,c.capacity-1 do
            if free(c,i) then
                task("TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",c.owner,c.car,10000,i,1.0,1)
                return
            end
        end
        c.ai_status="No passenger seat"
        return
    end
    if action=="dismiss" then c.ending=true end
    if action=="stop" or action=="dismiss" then
        if seat(c,-1)==c.ped then halt(c,"Stopping") end
        return
    end
    if action=="pickup" and (exists(vehicle(c.owner)) or Location.of(c.owner)~=0) then
        c.ai_status="Request pickup outside on foot"; return
    end
    c.route=action
    c.goal,c.braking,c.poll=nil,false,0
end

local function destination(c)
    if c.route=="pickup" then
        if Location.of(c.owner)~=0 or exists(vehicle(c.owner)) then return nil end
        local p=pos(c.owner)
        if not p then return nil end
        local v,h=buffer.create(16),buffer.create(4)
        if read("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING","v3,buf,buf,i32->b",
            p.x,p.y,p.z,v,h,1)~=true then return nil end
        local q=point(buffer.readf32(v,0),buffer.readf32(v,4),buffer.readf32(v,8))
        if q and dist(q,p)<30 and math.abs(q.z-p.z)<4 then return q end
    elseif read("MAP::IS_WAYPOINT_ACTIVE","->b")==true then
        return point(read("MAP::_GET_WAYPOINT_COORDS","->v3"))
    end
    return nil
end

function Driver.tick(c,dt)
    c.cast:tick(dt)
    if not exists(c.car) or not alive(c.ped) then return "Driver or car unavailable" end
    c.poll-=dt
    if c.poll>0 then return end
    c.poll=0.5
    if seat(c,-1)~=c.ped then return c.ending and "Chauffeur dismissed" or "Driver left car" end
    if c.braking then
        if not stopped(c) then brake(c); return end
        c.braking=false
        if c.ai_status=="Stopping" then c.ai_status="Waiting" end
    end
    if c.ending then
        if not stopped(c) then brake(c); return end
        c.ai_status="Driver leaving"
        c.exitTime=(c.exitTime or 0)+0.5
        if c.exitTime>15 then return "Driver exit timed out" end
        c.exitDelay=(c.exitDelay or 0)-0.5
        if c.exitDelay<=0 then
            task("TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0)
            c.exitDelay=3
        end
        return
    end
    if not c.route then return end
    if c.route=="drive" then
        if not passenger(c,c.owner) then halt(c,"Enter as passenger"); return end
        local g=escort(c)
        if g and not passenger(c,g.ped) and (not c.goal or c.guardAboard) then
            if c.goal then halt(c,"Bodyguard left car"); return end
            if not space(c) then halt(c,"No seat for guard"); return end
            c.ai_status="Waiting for bodyguard"
            return
        end
        c.guardAboard=g~=nil and passenger(c,g.ped)
    end
    local p=pos(c.car)
    local q=destination(c)
    if not p or not q then
        halt(c,c.route=="drive" and "Set waypoint, then Drive" or "No pickup road"); return
    end
    local d=dist(p,q)
    c.distance=math.floor(d)
    if d<10 then halt(c,"Arrived. Waiting"); return end
    c.ai_status=(c.route=="drive" and "Driving: " or "Pickup: ")..c.distance.." m"
    local changed=dist(c.goal,q)>8
    if changed then c.retries=0 end
    if changed or dist(c.anchor,p)>4 then c.anchor=p; c.idle=0 else c.idle+=0.5 end
    if not changed and c.idle<25 then return end
    if not changed then
        if c.retries>=2 then halt(c,"Route blocked"); return end
        c.retries+=1; c.idle=0
    end
    if not task("TASK_VEHICLE_DRIVE_TO_COORD","h,h,v3,f32,i32,u64,i32,f32,f32->",
        c.ped,c.car,q.x,q.y,q.z,speeds[c.transport] or 15,0,"0x0000000000000000",786603,6.0,2.0) then
        halt(c,"Route unavailable"); return
    end
    c.goal=q
end

function Driver.drain(c,dt)
    if not Cleanup.drain_cast(c.cast,dt) then return false end
    if alive(c.ped) and exists(c.car) and seat(c,-1)==c.ped then
        if stopped(c) then task("TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0) else brake(c) end
        c.cleanup_exit=(c.cleanup_exit or 0)+dt
        return c.cleanup_exit>=12
    end
    return true
end
function Driver.stop(c)
    if c.cast then
        if alive(c.ped) then
            if exists(c.car) and seat(c,-1)==c.ped then
                brake(c)
                if stopped(c) then task("TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0) end
            else NPC.clear_tasks(c.ped,false) end
            pcall(vise.native.call,"PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",c.ped,false)
        end
        c.cast:cleanup("release")
    end
end
return Driver
