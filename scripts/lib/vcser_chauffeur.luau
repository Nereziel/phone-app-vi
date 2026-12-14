-- The customer selects the car by sitting in it. Never take a nearby car.
local NPC = require("npc_director")
local Location = require("vcser_location")
local Cleanup = require("vcser_cleanup")
local Runtime = require("vcser_ai_runtime")
local Driving = require("vcser_driving")
local Road = require("vcser_road")
local Driver = {styles={"Relaxed","Normal","Express"}}
-- Previous role targets are only used when the estimated-speed native fails.
local fallback = {Relaxed=10, Normal=15, Express=21}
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
    local s=read("ENTITY::GET_ENTITY_SPEED","h->f32",c.car)
    return type(s)=="number" and s>=0 and s<.5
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
    -- Revalidate boarding permission on every dispatch step, including early exits.
    c.canBoard=false
    if c.failure then return false,c.failure end
    c.cast:tick(dt)
    c.elapsed+=dt
    if c.cancelled and c.ped then return false,"Cancelled" end
    if c.failure or c.elapsed>90 then return false,c.failure or "Driver timed out" end
    if not exists(c.car) then return false,"Car unavailable" end
    local disabled,suspect=Driving.disabled(c,c.car,dt)
    if disabled then
        if c.ped and alive(c.ped) and seat(c,-1)==c.ped then
            c.fault_age=(c.fault_age or 0)+dt
            c.fault_delay=(c.fault_delay or 0)-dt
            c.ai_status="Car disabled; driver getting out"
            if c.fault_age>=15 then return false,"Chauffeur vehicle disabled; cleanup timed out" end
            if c.fault_delay<=0 then
                c.fault_delay=1
                if stopped(c) then task("TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0)
                else task("TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",c.ped,c.car,27,1500) end
            end
            return false
        end
        -- A failed pre-activation order still owns any accepted spawn.
        if not c.ped then
            c.ai_status="Car disabled; finishing pending driver spawn"
            return false
        end
        return false,"Chauffeur vehicle disabled"
    elseif suspect then return false end
    if not stopped(c) then return false,"Keep car parked" end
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
local function reset_route(c)
    c.route,c.goal,c.distance=nil,nil,nil
    c.raw_goal,c.road_goal,c.road_verified,c.resolve_wait=nil,nil,nil,nil
    c.band,c.cruise_max=nil,nil
    Runtime.reset_arrival(c)
end
local function finish_stop(c)
    if not stopped(c) or not NPC.clear_tasks(c.ped,false) then return false end
    c.driving_task=nil
    c.braking=false
    c.ai_status=c.stop_status or "Waiting"
    c.stop_status=nil
    return true
end
local function stop_motion(c,message)
    -- Route intent and the native task have different lifetimes. Do not
    -- resume until the old task has been cleared while the car is stopped.
    if not c.braking then brake(c) end
    c.braking=true
    c.stop_status=message
    if not finish_stop(c) then c.ai_status="Stopping" end
end
local function halt(c,message)
    reset_route(c)
    stop_motion(c,message=="Stopping" and "Waiting" or message)
end
local function pause(c,message)
    if c.driving_task or c.goal or not stopped(c) then
        c.goal=nil;c.band=nil
        Runtime.reset_arrival(c)
        stop_motion(c,message)
    else c.ai_status=message end
end
function Driver.command(c,action)
    if c.ending or c.cancelled then return end
    if action=="board" then
        if c.state=="dispatch" and not c.canBoard then return end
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
    if action~="drive" and action~="pickup" then return end
    reset_route(c)
    c.route=action
    c.poll=0
end

local function requested(c)
    if c.route=="pickup" then
        if Location.of(c.owner)~=0 or exists(vehicle(c.owner)) then return nil end
        return pos(c.owner)
    elseif c.route=="drive" and read("MAP::IS_WAYPOINT_ACTIVE","->b")==true then
        return point(read("MAP::_GET_WAYPOINT_COORDS","->v3"))
    end
end
local function destination(c,p,raw,elapsed)
    local changed=dist(c.raw_goal,raw)>8
    c.resolve_wait=math.max(0,(c.resolve_wait or 0)-elapsed)
    if changed then
        c.raw_goal=raw;c.road_goal=nil;c.road_verified=false
        c.goal=nil;c.band=nil;Runtime.reset_arrival(c)
    end
    if c.road_verified then return c.road_goal end
    local near=dist(p,raw)<=90
    if changed or not c.road_goal or c.resolve_wait<=0 or near then
        local q=Road.destination(raw)
        if q then
            c.road_goal=q;c.road_verified=true
            c.goal=nil;c.band=nil;Runtime.reset_arrival(c)
            return q
        end
        if near or c.route=="pickup" then return nil end
        -- A distant waypoint may not be streamed. Keep the engine's coarse
        -- native route task, but never declare arrival at an unresolved point.
        c.road_goal=raw;c.resolve_wait=5
    end
    return c.road_goal
end

function Driver.tick(c,dt)
    c.cast:tick(dt)
    if not exists(c.car) or not alive(c.ped) then return "Driver or car unavailable" end
    c.poll-=dt
    c.poll_elapsed=(c.poll_elapsed or 0)+dt
    if c.poll>0 then return end
    local elapsed=c.poll_elapsed;c.poll_elapsed=0
    c.poll=0.5
    if seat(c,-1)~=c.ped then return c.end_reason or (c.ending and "Chauffeur dismissed" or "Driver left car") end
    if not c.ending then
        local disabled,suspect=Driving.disabled(c,c.car,elapsed)
        if disabled then
            c.ending=true;c.end_reason="Chauffeur vehicle disabled"
            halt(c,"Vehicle disabled")
        elseif suspect then
            -- Do not issue fresh route tasks while confirming a zero reading.
            return
        end
    end
    if c.braking and not finish_stop(c) then
        if c.ending then
            c.brake_age=(c.brake_age or 0)+elapsed
            if c.brake_age>=15 then return (c.end_reason or "Chauffeur stopping").."; cleanup timed out" end
        end
        brake(c);return
    end
    if c.ending then
        if not stopped(c) then brake(c); return end
        c.ai_status="Driver leaving"
        c.exitTime=(c.exitTime or 0)+elapsed
        if c.exitTime>15 then return (c.end_reason or "Driver exit").."; cleanup timed out" end
        c.exitDelay=(c.exitDelay or 0)-elapsed
        if c.exitDelay<=0 then
            task("TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0)
            c.exitDelay=3
        end
        return
    end
    if not c.route then return end
    local raw=requested(c)
    if not raw then
        halt(c,c.route=="drive" and "Set waypoint, then Drive" or "No pickup road");return
    end
    if c.route=="drive" then
        if not passenger(c,c.owner) then pause(c,"Waiting for you");return end
        local g=escort(c)
        if g and not passenger(c,g.ped) then
            pause(c,space(c) and "Waiting for bodyguard" or "No seat for guard");return
        end
    end
    local p=pos(c.car)
    if not p then halt(c,"Vehicle position unavailable");return end
    local q=destination(c,p,raw,elapsed)
    if not q then halt(c,"No accessible road");return end
    local d=dist(p,q)
    c.distance=math.floor(d)
    if c.road_verified and d<(q.roadside and 5 or 8) then halt(c,"Arrived. Waiting");return end
    local band=Driving.approach(d,c.band,false)
    local watch=Runtime.arrival_watch(c,"chauffeur_route",p,elapsed,25,1.5)
    if watch=="failed" or watch=="unavailable" then halt(c,"Route blocked");return end
    c.ai_status=(band>0 and "Approaching: " or (c.route=="drive" and "Driving: " or "Pickup: "))..c.distance.." m"
    if not watch and c.goal and band==c.band then return end
    c.cruise_max=c.cruise_max or Driving.maximum(c.car,fallback[c.transport] or 15)
    if not task("TASK_VEHICLE_DRIVE_TO_COORD","h,h,v3,f32,i32,u64,i32,f32,f32->",
        c.ped,c.car,q.x,q.y,q.z,Driving.target(c.cruise_max,band),0,"0x0000000000000000",Driving.flags(c.transport),q.roadside and 3.0 or 6.0,2.0) then
        halt(c,"Route unavailable");return
    end
    c.goal=q;c.band=band;c.driving_task=true
    if watch=="retry" then c.ai_status="Recalculating route" end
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
