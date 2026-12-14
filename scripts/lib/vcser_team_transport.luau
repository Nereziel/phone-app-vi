-- Shared vehicle for the initial four-person Backup dispatch.
-- Uses the bounded existing vehicle snapshots; never look up the closest car,
-- force an occupied seat, or delete an ambiguously owned entity.
local Spawn=require("vcser_vehicle_spawn")
local Road=require("vcser_road")
local Location=require("vcser_location")
local Runtime=require("vcser_ai_runtime")
local Driving=require("vcser_driving")
local Team={}
local ZERO=string.rep("\0",16)
local MODELS={
    {key="0xE10EC77986103679",name="Albany Cavalcade XL"},
    {key="0xEAA63C6E490A96D5",name="Declasse Granger 3600LX"},
    {key="0x0969E976D376E60B",name="Dundreary Landstalker XL"},
    {key="0x96CED66C211414ED",name="Vapid Aleutian"},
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
    return type(h)=="string" and #h==16 and h~=ZERO and vise.native.handle_valid(h)
        and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function pos(h)
    if not exists(h) then return nil end
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function dist(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function same_model(ctx)
    if not exists(ctx.ride) then return false end
    local key=read("ENTITY::GET_ENTITY_MODEL","h->u64",ctx.ride)
    return type(key)=="string" and string.lower(key)==string.lower(ctx.team_trip.model)
end
local function stopped(ctx)
    local s=read("ENTITY::GET_ENTITY_SPEED","h->f32",ctx.ride)
    return finite(s) and s>=0 and s<0.8
end
local function occupant(ctx,seat)
    return read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",ctx.ride,seat)
end
local function phase(ctx,name,status)
    local t=ctx.team_trip
    t.phase=name;t.age=0;t.command=99
    ctx.ai_status=status
end
local function release_model(t)
    if t and t.loading then
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",t.loading)
        t.loading=nil
    end
end
local function release_vehicle(ctx)
    if ctx.ride and same_model(ctx) then
        local b=buffer.create(16)
        buffer.writestring(b,0,ctx.ride)
        call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED","buf->",b)
    end
    ctx.ride=nil
end
local function driver(ctx)
    for _,m in ipairs(ctx.members) do
        if m.index==1 and occupant(ctx,-1)==m.ped then return m.ped end
    end
end
local function brake(ctx)
    local ped=driver(ctx)
    if ped then return call("TASK::TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",ped,ctx.ride,27,1500) end
    return false
end
local function goal(ctx,origin,before,model)
    local best,cost
    local p=ctx.center
    -- Choose a separate exterior node close to the fixed order, not to the
    -- moving customer. No parking inside the building or at the spawn point.
    for _,radius in ipairs({0,10,20,27,32}) do
        for i=0,(radius==0 and 0 or 7) do
            local a=i*math.pi/4
            local q=Road.nearest({x=p.x+radius*math.cos(a),y=p.y+radius*math.sin(a),z=p.z})
            local d=dist(q,p)
            if q and Location.at(q)==0 and dist(q,origin)>=18 and d<=38
                and math.abs(q.z-p.z)<=((ctx.zone_interior or 0)==0 and 5 or 20)
                and Spawn.clear_at(before,q,model) and (not cost or d<cost) then
                best,cost=q,d
            end
        end
        if best and cost<=radius then break end
    end
    return best
end
function Team.begin(ctx)
    if not Spawn.available() then return false,"Backup vehicle snapshots unavailable" end
    local start=math.random(1,#MODELS)
    for i=0,#MODELS-1 do
        local m=MODELS[(start+i-1)%#MODELS+1]
        if read("STREAMING::IS_MODEL_A_VEHICLE","u64->b",m.key)==true
            and call("STREAMING::REQUEST_MODEL","u64->",m.key) then
            ctx.team_trip={model=m.key,loading=m.key}
            ctx.actual_transport="SUV"
            ctx.vehicle_name=m.name
            phase(ctx,"stream","Preparing team SUV")
            return true
        end
    end
    return false,"No backup SUV model available"
end

-- Accepted asynchronous creation remains leased until a handle is confirmed
-- or the bounded observation window closes. Ambiguous snapshots never become
-- a license to adopt a different ambient car.
function Team.prepare(ctx,dt)
    local t=ctx.team_trip
    t.age+=dt;t.command+=dt
    if t.phase=="boarding" then return true end
    if t.phase=="stream" then
        if ctx.cancelled then return false,"Backup cancelled" end
        if t.age>12 then return false,"Backup SUV streaming timed out" end
        if read("STREAMING::HAS_MODEL_LOADED","u64->b",t.loading)~=true or t.command<0.25 then return false end
        t.command=0
        local before,why=Spawn.snapshot(ctx.owner)
        if not before then return false,why or "Vehicle snapshot unavailable" end
        if dist(before.center,ctx.center)>15 then return false,"Customer moved away from order" end
        local origin=Road.spawn(before,t.model,true)
        local destination=origin and goal(ctx,origin,before,t.model)
        if not origin or not destination then return false,"No safe exterior vehicle route" end
        local result=read("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",
            t.model,origin.x,origin.y,origin.z,origin.heading)
        if result==0 then return false end
        if result~=1 then return false,"Backup SUV creation failed" end
        t.before=before;t.origin=origin;t.goal=destination
        phase(ctx,"await","Waiting for team SUV")
        return false
    end
    if t.phase~="await" then return false,"Invalid vehicle dispatch state" end
    if t.age>12 then return false,ctx.cancelled and "Backup cancelled" or (t.abandoned or "Backup SUV not confirmed") end
    if t.abandoned or t.command<0.25 then return false end
    t.command=0
    local after,why=Spawn.snapshot(ctx.owner)
    if not after then
        t.abandoned=why or "Vehicle snapshot unavailable"
        return false
    end
    local candidate,err=Spawn.match(t.before,after,t.origin,t.model,true)
    if err then t.abandoned=err;return false end
    if not candidate or candidate~=t.candidate then t.candidate=candidate;return false end
    ctx.ride=candidate
    t.before=nil;t.candidate=nil
    release_model(t)
    if ctx.cancelled then return false,"Backup cancelled" end
    if not same_model(ctx) or not stopped(ctx) or Location.of(ctx.ride)~=0 or dist(pos(ctx.ride),t.origin)>8 then
        return false,"Backup SUV changed before boarding"
    end
    local capacity=read("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",ctx.ride)
    if not finite(capacity) or capacity%1~=0 or capacity<3 or capacity>16 then return false,"Backup SUV has too few seats" end
    for seat=-1,2 do
        if read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",ctx.ride,seat)~=true then
            return false,"Backup SUV seats unavailable"
        end
    end
    t.start=pos(ctx.ride)
    phase(ctx,"boarding","Boarding team SUV")
    return true
end
function Team.spawn_point(ctx,avoid)
    local t=ctx.team_trip
    if not same_model(ctx) or not stopped(ctx) or dist(pos(ctx.ride),t.origin)>10 then return nil end
    local p=pos(ctx.ride)
    local out=buffer.create(16)
    local start=math.random(0,7)
    for _,radius in ipairs({5.5,7.5}) do
        for i=0,7 do
            local a=(start+i)*math.pi/4
            local x,y,z=read("PATH::_FIND_CLOSEST_NAVMESH_POINT","v3,f32,i32->v3",
                p.x+radius*math.cos(a),p.y+radius*math.sin(a),p.z,3.0,0)
            if finite(x) and finite(y) and finite(z) and (x~=0 or y~=0 or z~=0) then
                local q={x=x,y=y,z=z}
                local d=dist(p,q)
                local clear=d>=3 and d<=9 and dist(ctx.center,q)>=50 and dist(pos(ctx.owner),q)>=50 and math.abs(q.z-p.z)<2 and Location.at(q)==0
                for _,prev in ipairs(avoid) do if dist(q,prev)<3.5 then clear=false;break end end
                if clear and read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                    x,y,z,2.0,true,true,out,false,false,false,false)==false then return q end
            end
        end
    end
end
function Team.board(ctx,m,dt)
    if not same_model(ctx) or not stopped(ctx) or dist(pos(ctx.ride),ctx.team_trip.origin)>10 then
        return false,"Backup SUV moved during boarding"
    end
    local seat=m.index-2
    if seat< -1 or seat>2 then return false,"Invalid team seat" end
    if occupant(ctx,seat)==m.ped then return true end
    m.board_age=(m.board_age or 0)+dt
    if m.board_age>5 then return false,"Backup member could not board" end
    if m.board_requested then return false end
    if read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",ctx.ride,seat)~=true
        or read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",m.ped,false,false,false)~=false
        or dist(pos(ctx.ride),pos(m.ped))>10 then return false,"Backup seat unavailable" end
    if not call("PED::SET_PED_INTO_VEHICLE","h,h,i32->",m.ped,ctx.ride,seat) then
        return false,"Backup boarding failed"
    end
    m.board_requested=true
    return false
end
local function all_seated(ctx)
    if #ctx.members~=4 then return false end
    for _,m in ipairs(ctx.members) do
        if not exists(m.ped) or read("PED::IS_PED_DEAD_OR_DYING","h,b->b",m.ped,true)~=false
            or occupant(ctx,m.index-2)~=m.ped then return false end
    end
    return true
end
local function drive(ctx,band)
    local t=ctx.team_trip
    local ped=driver(ctx)
    if not ped then return false end
    t.band=band
    t.cruise_max=t.cruise_max or Driving.maximum(ctx.ride,18)
    return call("TASK::TASK_VEHICLE_DRIVE_TO_COORD","h,h,v3,f32,i32,u64,i32,f32,f32->",
        ped,ctx.ride,t.goal.x,t.goal.y,t.goal.z,Driving.target(t.cruise_max,band),0,"0x0000000000000000",Driving.flags("Response"),6.0,2.0)
end
-- Explicitly distinguish unknown vehicle state from being safely on foot.
local function exit_team(ctx)
    if not stopped(ctx) then return false end
    local done=true
    for _,m in ipairs(ctx.members) do
        if exists(m.ped) then
            local inVehicle=read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",m.ped,false,false,false)
            if inVehicle~=false then
                done=false
                if inVehicle==true and read("PED::GET_VEHICLE_PED_IS_USING","h,b->h",m.ped,false)==ctx.ride
                    and occupant(ctx,m.index-2)==m.ped then
                    call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",m.ped,0,0)
                end
            elseif occupant(ctx,m.index-2)==m.ped then done=false end
        end
    end
    return done
end
function Team.trip(ctx,dt)
    local t=ctx.team_trip
    t.age+=dt;t.command+=dt
    if not same_model(ctx) then return false,"Backup SUV unavailable" end
    if t.phase=="fault" then
        if t.age>15 then return false,"Backup SUV disabled; cleanup timed out" end
        if not stopped(ctx) then
            if t.command>=1 then t.command=0;brake(ctx) end
        elseif t.command>=1 then
            t.command=0
            if exit_team(ctx) then return false,"Backup SUV disabled" end
        end
        return false
    end
    if t.phase=="boarding" then
        if not all_seated(ctx) or not stopped(ctx) then return false,"Team not seated safely" end
        local disabled,suspect=Driving.disabled(t,ctx.ride,dt)
        if disabled then phase(ctx,"fault","SUV disabled; exiting safely");return false end
        if suspect then return false end
        if not call("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",ctx.ride,true,true,false) then return false,"Backup engine unavailable" end
        local start=pos(ctx.ride)
        if not start or not drive(ctx,Driving.approach(dist(start,t.goal),nil,true)) then return false,"Backup route unavailable" end
        Runtime.reset_arrival(t)
        Runtime.arrival_watch(t,"team_drive",pos(ctx.ride),0,10,1.5)
        phase(ctx,"drive","Team en route")
        t.command=0
        return false
    elseif t.phase=="drive" then
        if not all_seated(ctx) then return false,"Backup passenger lost during trip" end
        local disabled,suspect=Driving.disabled(t,ctx.ride,dt)
        if disabled then
            brake(ctx);phase(ctx,"fault","SUV disabled; exiting safely");return false
        elseif suspect then return false end
        local p=pos(ctx.ride)
        if not p then return false,"Backup vehicle position unavailable" end
        local d=dist(p,t.goal)
        if d<=7 and dist(p,t.start)>=10 and Location.of(ctx.ride)==0 then
            brake(ctx);phase(ctx,"park","Parking team SUV")
        elseif t.age>70 then return false,"Backup drive timed out"
        else
            local watch=Runtime.arrival_watch(t,"team_drive",p,dt,10,1.5)
            if watch=="failed" or watch=="unavailable" then return false,"Backup route blocked" end
            local band=Driving.approach(d,t.band,true)
            if watch=="retry" or band~=t.band then
                if not drive(ctx,band) then return false,"Backup route unavailable" end
                t.command=0
                if watch=="retry" then ctx.ai_status="Retrying team SUV route" end
            end
        end
        return false
    elseif t.phase=="park" then
        if t.age>15 then return false,"Could not park backup safely" end
        if stopped(ctx) then phase(ctx,"exit","Team exiting SUV")
        elseif t.command>=1 then t.command=0;brake(ctx) end
        return false
    elseif t.phase=="exit" then
        if t.age>15 then return false,"Backup could not exit SUV" end
        if t.command<1 then return false end
        t.command=0
        if exit_team(ctx) then
            release_vehicle(ctx)
            phase(ctx,"done","Walking to patrol positions")
            return true
        end
        return false
    end
    return false,"Invalid backup trip"
end
function Team.cancel(ctx,dt)
    local t=ctx.team_trip
    if not t or t.phase=="done" or t.phase=="stream" then return true end
    if t.phase=="await" then
        local _,why=Team.prepare(ctx,dt)
        return why~=nil
    end
    if not same_model(ctx) then return true end
    t.cancel_age=(t.cancel_age or 0)+dt
    if t.cancel_age>15 then return true end
    if not stopped(ctx) then brake(ctx);return false end
    return exit_team(ctx)
end
function Team.stop(ctx)
    local t=ctx.team_trip
    if not t then return end
    release_model(t)
    if same_model(ctx) and not stopped(ctx) then brake(ctx) end
    release_vehicle(ctx)
end
return Team
