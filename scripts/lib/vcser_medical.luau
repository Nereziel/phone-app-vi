-- One treatment per dispatch. Only confirmed healing signals payment readiness.
local NPC = require("npc_director")
local Helpers = require("vise_helpers")
local Spawn = require("vcser_vehicle_spawn")
local Road = require("vcser_road")
local Location = require("vcser_location")
local Cleanup = require("vcser_cleanup")
local Runtime = require("vcser_ai_runtime")
local Driving = require("vcser_driving")
local Medical = {}

local function call(name,sig,...)
    return pcall(vise.native.call,name,sig,...)
end
local function read(name,sig,...)
    local ok,a,b,c=call(name,sig,...)
    if ok then return a,b,c end
end
local function exists(h)
    return type(h)=="string" and #h==16 and vise.native.handle_valid(h)
        and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
end
local function pos(h)
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if type(x)=="number" and type(y)=="number" and type(z)=="number"
        and math.abs(x)<100000 and math.abs(y)<100000 and math.abs(z)<100000 then
        return {x=x,y=y,z=z}
    end
end
local function distance(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function health(ped)
    local hp=read("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
    local max=read("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",ped,false)
    if type(hp)=="number" and type(max)=="number" and hp>0 and max>0 then return hp,max end
end
local function insideCar(ped)
    return read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)
end
local function driving(c)
    return c.ped and read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",c.ride,-1)==c.ped
end
local function stopped(c)
    local s=read("ENTITY::GET_ENTITY_SPEED","h->f32",c.ride)
    return type(s)=="number" and s>=0 and s<.6
end
local function phase(c,name,status)
    c.phase,c.ai_status,c.time,c.delay=name,status,0,0
    vise.log("Vice Medical: "..name)
end
local function releaseModel(c)
    if c.loading then
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",c.loading)
        c.loading=nil
    end
end
local function goal(p)
    local q=p and Road.nearest(p)
    if q and distance(q,p)<=25 and math.abs(q.z-p.z)<4 and Location.at(q)==0 then return q end
end

function Medical.begin(c)
    local hp,max=health(c.owner)
    if not hp then c.failure="Health unavailable"; return end
    if hp>=max then c.failure="Already healthy"; return end
    if Location.of(c.owner)~=0 or not goal(pos(c.owner)) then c.failure="Wait outside near a road"; return end
    if not Spawn.available() then c.failure="Vehicle tracking unavailable"; return end
    for _,name in ipairs({"ambulance","ambulance2"}) do
        local key=Helpers.model_hash64(name)
        if key and read("STREAMING::IS_MODEL_A_VEHICLE","u64->b",key)==true then
            c.model=key; break
        end
    end
    for _,name in ipairs({"s_m_x_aa_medicalstaff_00","s_f_x_aa_medicalstaff_00"}) do
        local key=NPC.resolve_model_hash(name)
        if key and read("STREAMING::IS_MODEL_A_PED","u64->b",key)==true then
            c.staff=key; break
        end
    end
    if not c.model or not c.staff then c.failure="Medical models unavailable"; return end
    if not call("STREAMING::REQUEST_MODEL","u64->",c.model) then c.failure="Ambulance unavailable"; return end
    c.loading=c.model
    c.elapsed=0
    phase(c,"load","Preparing ambulance")
end

local function prepare(c)
    if c.phase=="load" then
        if c.cancelled then return "Cancelled" end
        if c.time>15 then return "Ambulance load timeout" end
        if read("STREAMING::HAS_MODEL_LOADED","u64->b",c.model)~=true then return end
        if Location.of(c.owner)~=0 then return "Move outdoors" end
        local before,err=Spawn.snapshot(c.owner)
        if not before then return err or "Vehicle list unavailable" end
        local q=Road.spawn(before,c.model)
        if not q then return "No clear road" end
        local result=read("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",c.model,q.x,q.y,q.z,q.heading)
        if result==0 then c.delay=0.5; return end
        if result~=1 then return "Ambulance creation failed" end
        c.before,c.spawn=before,q
        phase(c,"match","Locating ambulance")
    elseif c.phase=="match" then
        if c.time>12 then return "Ambulance not confirmed" end
        c.delay=0.25
        local after,err=Spawn.snapshot(c.owner)
        if not after then return err or "Vehicle list unavailable" end
        local h,why=Spawn.match(c.before,after,c.spawn,c.model)
        if why then return why end
        if not h or h~=c.candidate then c.candidate=h; return end
        c.ride=h
        c.before=nil
        releaseModel(c)
        if c.cancelled then return "Cancelled" end
        local p=pos(h)
        if not p then return "Ambulance missing" end
        c.cast=NPC.Director.new({default_cleanup_mode="release",auto_cleanup_on_unload=false})
        phase(c,"spawn","Preparing medic")
        c.cast:spawn_async({model=c.staff,x=p.x+2,y=p.y+2,z=p.z,heading=c.spawn.heading,
            snap_ground=true,behavior="none",block_non_temp_events=true,search_radius=3,
            timeout_ms=15000,tag="vice_medic"},function(ped,err)
            c.ped=ped
            if not ped then c.failure=err or "Medic unavailable" end
        end)
    elseif c.phase=="spawn" then
        if c.time>32 then return "Medic timeout" end
        if not c.ped then return end
        if c.cancelled then return "Cancelled" end
        local model=read("ENTITY::GET_ENTITY_MODEL","h->u64",c.ride)
        if not exists(c.ped) or not exists(c.ride) or type(model)~="string"
            or string.lower(model)~=string.lower(c.model)
            or read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",c.ride,-1)~=true
            or not call("PED::SET_PED_INTO_VEHICLE","h,h,i32->",c.ped,c.ride,-1) then
            return "Ambulance seat unavailable"
        end
        phase(c,"seat","Starting ambulance")
    elseif c.phase=="seat" then
        if c.time>6 then return "Medic could not board" end
        if not driving(c) then return end
        call("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",c.ride,true,true,false)
        call("VEHICLE::SET_VEHICLE_SIREN","h,b->",c.ride,true)
        phase(c,"drive","Ambulance en route")
    end
end

local function returning(c,reason)
    c.result=reason
    call("VEHICLE::SET_VEHICLE_SIREN","h,b->",c.ride,false)
    phase(c,"return","Returning to ambulance")
end
local function disabled_step(c,dt)
    if not c.vehicle_failed then
        local disabled,suspect=Driving.disabled(c,c.ride,dt)
        if not disabled then return suspect,nil end
        c.vehicle_failed=true;c.fault_age=0;c.fault_delay=0
        call("VEHICLE::SET_VEHICLE_SIREN","h,b->",c.ride,false)
        c.ai_status="Ambulance disabled; getting out"
    end
    c.fault_age+=dt;c.fault_delay-=dt
    local inside=insideCar(c.ped)
    if inside==false then return true,"Ambulance disabled" end
    if c.fault_age>=15 then return true,"Ambulance disabled; cleanup timed out" end
    if c.fault_delay<=0 and driving(c) then
        c.fault_delay=1
        if stopped(c) then call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0)
        else call("TASK::TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",c.ped,c.ride,27,1500) end
    end
    return true,nil
end
local function depart(c)
    if c.phase=="return" then
        if driving(c) then
            c.onFoot=false
            if not call("TASK::TASK_VEHICLE_DRIVE_WANDER","h,h,f32,u32,b->",
                c.ped,c.ride,10.0,0x00104083,false) then return "Departure unavailable" end
            call("PED::SET_PED_KEEP_TASK","h,b->",c.ped,true)
            c.origin=pos(c.ride)
            phase(c,"depart","Ambulance departing")
        elseif c.time>30 then return "Medic could not reboard"
        elseif stopped(c) and read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",c.ride,-1)==true then
            call("TASK::TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",c.ped,c.ride,14000,-1,1.5,1)
            phase(c,"boarding","Boarding ambulance")
        end
    elseif c.phase=="boarding" then
        if driving(c) then phase(c,"return","Starting ambulance")
        elseif c.time>16 then return "Medic could not reboard" end
    elseif c.phase=="depart" then
        local p=pos(c.ride)
        if p and c.origin and distance(p,c.origin)>35 then return c.result end
        if c.time>25 then return "Ambulance departure unconfirmed" end
    end
end
local function validCrew(c)
    return exists(c.ride) and exists(c.ped)
        and read("PED::IS_PED_DEAD_OR_DYING","h,b->b",c.ped,true)==false
end
local function treatment(c,dt,p)
    local m=pos(c.ped)
    if distance(m,p)>2.6 or not Location.together(c.owner,c.ped,p,m) or insideCar(c.owner)~=false then
        if c.progress>0 then c.delay=0 end
        c.progress=0
        c.ai_status="Wait on foot near medic"
        if insideCar(c.owner)==false then
            local watch=Runtime.arrival_watch(c,"medic_walk",m,dt,6,.7)
            if watch=="failed" or watch=="unavailable" then returning(c,"Medic approach blocked");return false end
            if watch then
                if not call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY","h,h,v3,f32,i32,f32,b,b,b,b,b->",
                    c.ped,c.owner,0,-1.2,0,2.4,-1,1.2,false,false,true,false,true) then
                    returning(c,"Medic approach unavailable");return false
                end
                if watch=="retry" then c.ai_status="Retrying medic approach" end
            end
        else Runtime.reset_arrival(c) end
        return false
    end
    Runtime.reset_arrival(c)
    if c.progress==0 then call("TASK::TASK_STAND_STILL","h,i32->",c.ped,4500) end
    c.progress+=dt
    c.ai_status="Treating: "..math.min(100,math.floor(c.progress*25)).."%"
    if c.progress<4 then return false end
    local hp,max=health(c.owner)
    if not hp or hp>=max then returning(c,"No treatment needed"); return false end
    local ok=Helpers.set_entity_health(c.owner,max,false,false)
    local after=health(c.owner)
    if not ok or not after or after<=hp then returning(c,"Healing not confirmed"); return false end
    c.healed=after-hp
    returning(c,"Medical complete")
    return true
end

function Medical.dispatch(c,dt)
    if c.failure then return false,c.failure end
    if c.cast then c.cast:tick(dt) end
    c.elapsed+=dt; c.time+=dt; c.delay-=dt
    if c.phase=="load" or c.phase=="match" or c.phase=="spawn" or c.phase=="seat" then
        if c.delay<=0 then return false,prepare(c) end
        return false
    end
    if not validCrew(c) then return false,"Ambulance or medic lost" end
    if c.vehicle_failed or c.phase=="drive" or c.result then
        local blocked,reason=disabled_step(c,dt)
        if blocked then return false,reason end
    end
    if c.result then return false,depart(c) end
    if c.cancelled or c.elapsed>150 then
        returning(c,c.cancelled and "Medical cancelled" or "Medical timeout")
        return false
    end
    local p=pos(c.owner)
    if c.phase=="drive" then
        if not driving(c) then return false,"Driver unavailable" end
        local ambulance=pos(c.ride)
        if not ambulance or not p then returning(c,"Location unavailable"); return false end
        local d=distance(ambulance,p)
        if d<14 or distance(ambulance,c.goal)<8 or c.time>50 then
            call("VEHICLE::SET_VEHICLE_SIREN","h,b->",c.ride,false)
            phase(c,"park","Stopping ambulance")
        else
            local watch=Runtime.arrival_watch(c,"ambulance_drive",ambulance,dt,10,1.5)
            if watch=="failed" or watch=="unavailable" then returning(c,"Ambulance route blocked");return false end
            local band=Driving.approach(d,c.drive_band,true)
            if watch or band~=c.drive_band or c.delay<=0 then
                local q=goal(p)
                if not q then returning(c,"No accessible road"); return false end
                c.ai_status="Ambulance: "..math.floor(d).." m"
                if watch or band~=c.drive_band or distance(c.goal,q)>6 then
                    c.cruise_max=c.cruise_max or Driving.maximum(c.ride,14)
                    if not call("TASK::TASK_VEHICLE_DRIVE_TO_COORD","h,h,v3,f32,i32,u64,i32,f32,f32->",
                        c.ped,c.ride,q.x,q.y,q.z,Driving.target(c.cruise_max,band),0,"0x0000000000000000",Driving.flags("Response"),6.0,2.0) then
                        returning(c,"Routing unavailable"); return false
                    end
                    c.goal=q;c.drive_band=band
                    if watch=="retry" then c.ai_status="Retrying ambulance route" end
                end
                c.delay=3
            end
        end
    elseif c.phase=="park" then
        if c.time>15 then returning(c,"Unable to stop safely")
        elseif not driving(c) and insideCar(c.ped)==false then
            c.onFoot=true; c.progress=0
            phase(c,"care","Medic approaching")
        elseif c.delay<=0 and driving(c) then
            if stopped(c) then call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0)
            else call("TASK::TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",c.ped,c.ride,27,1500) end
            c.delay=1
        end
    elseif c.phase=="care" then
        return treatment(c,dt,p)
    end
    return false
end

function Medical.tick(c,dt)
    c.cast:tick(dt)
    c.time+=dt
    if not validCrew(c) then return "Medical crew unavailable" end
    local blocked,reason=disabled_step(c,dt)
    if blocked then return reason end
    return depart(c)
end
function Medical.cancel(c)
    c.cancelled=true
    c.ai_status="Cancelling dispatch"
end
function Medical.drain(c,dt)
    if c.phase=="match" and c.before then
        local done,ride=Cleanup.drain_vehicle(c,dt,Spawn,c.before,c.spawn,c.model)
        if not done then return false end
        c.ride=ride or c.ride;c.before=nil
    end
    if not Cleanup.drain_cast(c.cast,dt) then return false end
    if exists(c.ped) and exists(c.ride) and driving(c) then
        call("VEHICLE::SET_VEHICLE_SIREN","h,b->",c.ride,false)
        if stopped(c) then call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",c.ped,0,0)
        else call("TASK::TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",c.ped,c.ride,27,1500) end
        c.cleanup_exit=(c.cleanup_exit or 0)+dt
        return c.cleanup_exit>=12
    end
    return true
end
function Medical.stop(c)
    releaseModel(c)
    if exists(c.ride) then
        call("VEHICLE::SET_VEHICLE_SIREN","h,b->",c.ride,false)
        local b=buffer.create(16)
        buffer.writestring(b,0,c.ride)
        call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED","buf->",b)
    end
    if exists(c.ped) then
        if insideCar(c.ped)==false then NPC.clear_tasks(c.ped,false) end
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",c.ped,false)
    end
    if c.cast then c.cast:cleanup("release") end
end
return Medical
