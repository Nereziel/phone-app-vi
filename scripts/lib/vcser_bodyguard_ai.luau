-- Vice Services: bodyguard dispatch and companion state machine.
-- VISE 1.0.2.1, script-tick thread only. No raw memory or game-global changes.
local NPC = require("npc_director")
local VehicleSpawn = require("vcser_vehicle_spawn")

local Location = require("vcser_location")
local Protection = require("vcser_protection")
local Gear = require("vcser_equipment")
local AI = {}
AI.transports = {"Auto", "Car", "Motorcycle", "Scooter", "On foot"}
-- Model keys from the VISE vehicle and ped catalogs. Scooter = mobility scooter.
local vehicles = {
    Car = {speed = 11, label = "car", models = {
        {key="0xD955DFF62D34D472",name="Impaler"},
        {key="0xBF0A70C52349C98F",name="Stanier G2"},
        {key="0x3E06C57806FDECD2",name="Asterope GZ"},
        {key="0xF859BABFBA9680C7",name="Intruder"},
    }},
    Motorcycle = {speed = 10, label = "motorcycle", models = {
        {key="0x10D323D555AC74DB",name="Sanchez"},
        {key="0x87B6C9B709DD0B2F",name="Esskey"},
        {key="0x736D06980A834213",name="Carbon RS"},
        {key="0x3E6C5CF47EB6609D",name="Lectro"},
    }},
    Scooter = {speed = 5, label = "mobility scooter", models = {
        {key="0x3CBD42C50F146E14",name="Boomazoom"},
    }},
}
-- Curated roster from the supplied ped list and VISE model catalog.
-- Model labels are descriptions, not guaranteed clothing presets.
local roster = {
    {model="s_m_x_privatesecuritybodyguard_00", label="Personal bodyguard"},
    {model="s_m_x_aa_privatesecurityhigh_00", label="Private security"},
    {model="s_m_x_aa_privatesecurityhighend_00", label="High-end security (M)"},
    {model="s_f_x_aa_privatesecurityhighend_00", label="High-end security (F)"},
    {model="s_m_x_di_privatesecurity_00", label="Private security (M)"},
    {model="s_f_x_di_privatesecurity_00", label="Private security (F)"},
    {model="s_m_x_aa_securityguard_00", label="Security guard (M)"},
    {model="s_f_x_aa_securityguard_00", label="Security guard (F)"},
}
-- Try high-end security/tactical models for rifle orders. Their actual
-- equipment and non-police alignment are checked after spawning.
local tactical_roster = {
    {model="s_m_x_aa_privatesecurityhighend_00",label="High-end security (M)"},
    {model="s_f_x_aa_privatesecurityhighend_00",label="High-end security (F)"},
    {model="s_m_x_ca_tacticallight_00",label="Tactical security"},
    {model="s_m_x_kc_tacticallight_00",label="Tactical security"},
    {model="s_m_x_vb_tacticallight_00",label="Tactical security"},
}
-- Weapon-spec keys present in the supplied weapon list and VISE catalog.
-- These describe existing weapons, not arbitrary asynchronous give-item requests.
local personal_weapons = {
    [0x63701876]="Duke 1922", [0x362C337E]="Girardi ES9",
    [0xB46F4EFE]="Girardi ES18", [0x5875B5DC]="Klose K17",
    [0x58A6DAA2]="Klose K17 MCD", [0x9FCAD864]="Schlamm DRX",
    [0xA0F6D6A7]="Scorpio Nipper .38", [0x29EB8AE0]="Fairview Kalinga .50",
    [0x78F78BAD]="AdB PD-90", [0x5EA6E528]="BZI Vatra",
    [0x3B209582]="Deever Tech DSG", [0x42A2194A]="Schlamm DW-9",
    [0x9B877501]="Vom Feuer VF5", [0xEDDA1BF8]="Vom Feuer VF5C",
    [0x241C85A2]="Wortham W-10", [0x817F229B]="Zhang Wu Type 9",
}
local ZERO = "0x0000000000000000"
local ZERO_HANDLE = string.rep("\0",16)
local tracing = false
local traced = {
    ["STREAMING::IS_MODEL_A_PED"]=true,
    ["STREAMING::IS_MODEL_A_VEHICLE"]=true,
    ["STREAMING::REQUEST_MODEL"]=true,
    ["PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING"]=true,
    ["PATH::_FIND_CLOSEST_NAVMESH_POINT"]=true,
    ["VISE::_CREATE_VEHICLE"]=true,
    ["PED::SET_PED_INTO_VEHICLE"]=true,
    ["VEHICLE::SET_VEHICLE_ENGINE_ON"]=true,
    ["TASK::TASK_VEHICLE_DRIVE_TO_COORD"]=true,
    ["TASK::TASK_VEHICLE_TEMP_ACTION"]=true,
    ["TASK::TASK_LEAVE_ANY_VEHICLE"]=true,
    ["TASK::TASK_ENTER_VEHICLE"]=true,
    ["TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY"]=true,
    ["WEAPON::GET_BEST_PED_WEAPON"]=true,
    ["WEAPON::IS_WEAPON_VALID"]=true,
    ["WEAPON::HAS_PED_GOT_WEAPON"]=true,
    ["PED::_GET_PED_MAX_ARMOUR_ON_BODY_PART"]=true,
    ["PED::_GET_PED_ARMOUR_ON_BODY_PART"]=true,
    ["PED::_GET_PED_TOTAL_ARMOUR"]=true,
    ["PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART"]=true,
    ["PED::SET_PED_RELATIONSHIP_GROUP_HASH"]=true,
    ["ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED"]=true,
}
local function trace(message)
    if tracing then vise.log("Vice Services bodyguard: "..message) end
end
local function call(name, sig, ...)
    if tracing and traced[name] then trace("calling "..name.." ["..sig.."]") end
    local ok,a,b,c = pcall(vise.native.call, name, sig, ...)
    if tracing and traced[name] and not ok then trace("native error "..name..": "..tostring(a)) end
    return ok,a,b,c
end
local function read(name, sig, ...)
    local ok, a, b, c = call(name, sig, ...)
    if ok then return a, b, c end
    return nil
end
local function valid(h)
    return type(h) == "string" and #h==16 and h~=ZERO_HANDLE and vise.native.handle_valid(h)
end
local function exists(h)
    return valid(h) and read("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true
end
local function alive(h)
    return exists(h) and read("PED::IS_PED_DEAD_OR_DYING", "h,b->b", h, true) == false
end
local function finite(n)
    return type(n) == "number" and n == n and math.abs(n) < 1000000
end
local function choose_guard(config,gear)
    local candidates=gear and gear.rifle and tactical_roster or roster
    if type(config.model)=="string" and #config.model>0 then
        candidates={{model=config.model,label="Custom bodyguard"}}
    end
    local start=math.random(1,#candidates)
    for i=0,#candidates-1 do
        local entry=candidates[(start+i-1)%#candidates+1]
        local key=NPC.resolve_model_hash(entry.model)
        if key and read("STREAMING::IS_MODEL_A_PED","u64->b",key)==true then
            return key,entry.label
        end
    end
    return nil,nil
end

local function held_weapon(ped)
    local key=read("WEAPON::GET_BEST_PED_WEAPON","h,b,b->u32",ped,false,false)
    if type(key)~="number" then return nil end
    key=key%4294967296
    if key==0 or key==0x5595784F then return nil end
    if read("WEAPON::IS_WEAPON_VALID","u32->b",key)~=true then return nil end
    if read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",ped,key,0,false)~=true then return nil end
    return key
end

local function read_armour(ctx)
    local total=read("PED::_GET_PED_TOTAL_ARMOUR","h->f32",ctx.ped)
    if finite(total) and total>=0 then ctx.armour_total=math.floor(total+0.5) end
end

local function setup_equipment(ctx)
    local key=held_weapon(ctx.ped)
    -- Preserve suitable personal equipment when it exists; otherwise request
    -- the documented security fallback. No guessed item-task type tokens.
    if ctx.gear and ctx.gear.rifle then
        ctx.loadout_name="Rifle check"
        local rifle=Gear.rifle(ctx.ped)
        if not rifle and ctx.rifle_loadout then
            local accepted=NPC.give_loadout(ctx.ped,ctx.rifle_loadout)
            ctx.loadout_name=accepted and "Rifle collection" or "Rifle collection unavailable"
        end
    elseif not ctx.armed then
        ctx.loadout_name="Natural equipment"
    elseif key and personal_weapons[key] then
        ctx.loadout_name="Personal equipment"
    else
        trace("requesting NPC weapon collection")
        local accepted=NPC.give_loadout(ctx.ped,NPC.LOADOUTS.POLICE_OFFICER)
        trace("weapon collection accepted="..tostring(accepted))
        ctx.loadout_name=accepted and "Standard loadout" or "Loadout unavailable"
    end
    ctx.weapon_name="Checking..."
    ctx.equipment_age=0
    ctx.gear_elapsed=0
    ctx.gear_poll=0
    ctx.gear_pending=true

    -- Optional, one-time partial armour fill, only within positive per-zone
    -- capacity reported by the game. Do not invent capacity or refill in combat.
    local caps={}
    if ctx.gear and ctx.gear.armor then
        Gear.apply_armor(ctx.ped)
    elseif math.random()<ctx.armour_chance then
        local fraction=math.random(35,75)/100
        for zone=0,5 do
            local cap=read("PED::_GET_PED_MAX_ARMOUR_ON_BODY_PART","h,i32->f32",ctx.ped,zone)
            local current=read("PED::_GET_PED_ARMOUR_ON_BODY_PART","h,i32->f32",ctx.ped,zone)
            table.insert(caps,tostring(cap))
            if finite(cap) and cap>0 and finite(current) and current>=0 and cap*fraction>current then
                call("PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART","h,f32,i32,b->",
                    ctx.ped,cap*fraction,zone,false)
            end
        end
    end
    read_armour(ctx)
    vise.log("Vice Services bodyguard: armour caps="..(#caps>0 and table.concat(caps,",") or "skipped").." total="..tostring(ctx.armour_total))
end

local function update_equipment(ctx,dt)
    if ctx.equipment_age~=nil then ctx.equipment_age+=dt end
    if not ctx.gear_pending or not alive(ctx.ped) then return end
    ctx.gear_elapsed=ctx.gear_elapsed+dt
    ctx.gear_poll=ctx.gear_poll+dt
    if ctx.gear_poll<(ctx.gear_elapsed>5 and 2 or 0.5) then return end
    ctx.gear_poll=0
    if ctx.gear and ctx.gear.rifle then
        local key,label=Gear.rifle(ctx.ped)
        ctx.weapon_confirmed=key~=nil
        ctx.rifle_key=key
        ctx.weapon_name=label or "Rifle not confirmed"
        ctx.gear_pending=not key and ctx.gear_elapsed<12
        return
    end
    local key=held_weapon(ctx.ped)
    if key then
        ctx.weapon_confirmed=true
        ctx.weapon_name=personal_weapons[key] or string.format("Weapon 0x%08X",key)
        -- A requested collection can arrive asynchronously; wait for its
        -- expected pistol or allow the full observation window to elapse.
        if ctx.loadout_name~="Standard loadout" or key==0x5875B5DC or ctx.gear_elapsed>=5 then
            ctx.gear_pending=false
        end
    elseif ctx.gear_elapsed>=5 then
        ctx.weapon_confirmed=false
        ctx.weapon_name="Not confirmed"
        ctx.gear_pending=ctx.gear_elapsed<30
    end
end

local function equipment_ready(ctx)
    if ctx.gear and ctx.gear.rifle then
        local key,label=Gear.rifle(ctx.ped)
        if not key then
            if not ctx.gear_pending or (ctx.gear_elapsed or 0)>=12 then return false,"Requested rifle unavailable" end
            ctx.ai_status="Confirming rifle"
            return false
        end
        ctx.rifle_key=key
        ctx.weapon_name=label
        ctx.weapon_confirmed=true
        ctx.gear_pending=false
    elseif ctx.armed and not (ctx.weapon_confirmed and not ctx.gear_pending) then
        if not ctx.gear_pending or (ctx.gear_elapsed or 0)>=30 then return false,"Bodyguard weapon unavailable" end
        ctx.ai_status="Confirming equipment"
        return false
    end
    if ctx.gear and ctx.gear.armor then
        if not Gear.armor_ready(ctx.ped) then
            if (ctx.equipment_age or 0)<2 then ctx.ai_status="Confirming armor"; return false end
            return false,"Requested body armor unavailable"
        end
        read_armour(ctx)
    end
    return true
end

local function pos(h)
    if not exists(h) then return nil end
    local x,y,z = read("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function distance(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2 + (a.y-b.y)^2 + (a.z-b.z)^2)
end
local function speed(h)
    return read("ENTITY::GET_ENTITY_SPEED", "h->f32", h)
end
local function vehicle_of(ped)
    local inside = read("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped,false,false,false)
    if inside ~= true then return nil end
    local v = read("PED::GET_VEHICLE_PED_IS_USING","h,b->h",ped,false)
    return exists(v) and v or nil
end
local function driver(v)
    return read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,-1)
end
local function is_driver(ped,v)
    return exists(v) and driver(v) == ped
end
local function empty_driver(v)
    return exists(v) and read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",v,-1) == true
end
-- During a chauffeur handoff reserve one actually free passenger seat for
-- the customer. This is a local choice, not a game-global seat lock.
local function reserved_seat(ctx,v)
    local ride=ctx.chauffeur and ctx.chauffeur()
    if not ride or ride.cancelled or ride.ending or ride.car~=v then return nil end
    local count=read("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",v)
    if type(count)~="number" or count<1 or count>16 or count%1~=0 then return nil end
    for i=0,count-1 do
        if read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,i)==ctx.owner then return nil end
    end
    for i=0,count-1 do
        if read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",v,i)==true then return i end
    end
end

local function free_passenger_seat(v,previous,reserved)
    if not exists(v) then return nil end
    local count=read("VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS","h->i32",v)
    if type(count)~="number" or count<1 or count>16 or count%1~=0 then return nil end
    -- Rotate seats after a failed approach, still respecting vehicle capacity.
    local start=type(previous)=="number" and (previous+1)%count or 0
    for i=0,count-1 do
        local seat=(start+i)%count
        if seat~=reserved and read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",v,seat)==true then return seat end
    end
end

local function cancel_board(ctx)
    ctx.board_probe=nil
    if ctx.board_attempt then
        ctx.board_attempt=nil
        if not vehicle_of(ctx.ped) then NPC.clear_tasks(ctx.ped,false) end
    end
end

-- Keep an accepted five-second entry task alive. Reissuing every two seconds
-- can prevent the NPC from ever reaching the door. Never force a passenger in.
local function board_passenger(ctx,v,dt)
    local a=ctx.board_attempt
    local reserved=reserved_seat(ctx,v)
    local previous
    if a then
        a.elapsed+=dt
        if a.vehicle==v and exists(v) then
            local occupant=read("VEHICLE::GET_PED_IN_VEHICLE_SEAT","h,i32->h",v,a.seat)
            local taken=valid(occupant) and occupant~=ctx.ped and exists(occupant)
            if not taken and a.seat~=reserved and a.elapsed<6 then return "boarding" end
            previous=a.seat
        end
        cancel_board(ctx)
    end
    local probe=ctx.board_probe
    if probe and probe.vehicle==v then
        probe.remaining-=dt
        if probe.remaining>0 then return probe.result end
    end
    local seat=free_passenger_seat(v,previous,reserved)
    if seat==nil then
        ctx.board_probe={vehicle=v,remaining=1,result="full"}
        return "full"
    end
    if not call("TASK::TASK_ENTER_VEHICLE","h,h,i32,i32,f32,i32->",
        ctx.ped,v,5000,seat,1.0,0) then
        ctx.board_probe={vehicle=v,remaining=1,result="retry"}
        return "retry"
    end
    ctx.board_probe=nil
    ctx.board_attempt={vehicle=v,seat=seat,elapsed=0}
    return "boarding"
end
local function follow(ped,owner,fast)
    return call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY",
        "h,h,v3,f32,i32,f32,b,b,b,b,b->",
        ped,owner,0,-1.7,0,fast and 3.0 or 1.5,-1,1.3,false,false,true,false,true)
end
local function release_model(ctx)
    if ctx.loading then
        call("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED","u64->",ctx.loading)
        ctx.loading = nil
    end
end
local function release_vehicle(ctx)
    if exists(ctx.ride) then
        -- Release instead of deleting a vehicle that may have gained an occupant.
        local b = buffer.create(16)
        buffer.writestring(b,0,ctx.ride)
        call("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED","buf->",b)
    end
    ctx.ride = nil
end
local function state(ctx,name,status)
    if ctx.ai~=name then trace("state "..tostring(ctx.ai).." -> "..name) end
    ctx.ai = name
    ctx.phase_time = 0
    ctx.command_time = 0
    ctx.ai_status = status
end
local Road = require("vcser_road")
local road, choose_spawn = Road.nearest, Road.spawn
local function on_foot(ctx,reason)
    ctx.vehicle_before=nil
    ctx.vehicle_candidate=nil
    release_model(ctx)
    release_vehicle(ctx)
    local p=pos(ctx.owner)
    if not p then ctx.failure="Player position unavailable"; return end
    local id=Location.of(ctx.owner)
    if not id then ctx.failure="Location unavailable"; return end
    local indoors=id~=0
    local q=nil
    local start=math.random(0,5)
    for i=0,(indoors and 11 or 5) do
        local a=((start+i)%6)*math.pi/3
        local radius=indoors and (i<6 and 7 or 4) or 18
        local x,y=p.x+radius*math.cos(a),p.y+radius*math.sin(a)
        local nx,ny,nz=read("PATH::_FIND_CLOSEST_NAVMESH_POINT","v3,f32,i32->v3",
            x,y,p.z,indoors and 2.0 or 8.0,0)
        if finite(nx) and finite(ny) and finite(nz) and (nx~=0 or ny~=0 or nz~=0) then
            local v={x=nx,y=ny,z=nz}
            local d=distance(p,v)
            if d>=(indoors and 3 or 8) and d<(indoors and 10 or 30)
                and math.abs(nz-p.z)<(indoors and 1.5 or 4) and Location.at(v)==id then
                local out=buffer.create(16)
                if read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                    nx,ny,nz,2.0,true,true,out,false,false,false,false)==false then
                    q=v; break
                end
            end
        end
    end
    if not q then ctx.failure="No safe pedestrian arrival point"; return end
    ctx.actual_transport="On foot"
    ctx.vehicle_name=nil
    state(ctx,"spawn_ped",reason or "Approaching on foot")
    trace("queueing NPC model "..tostring(ctx.model))
    ctx.cast:spawn_async({model=ctx.model,x=q.x,y=q.y,z=q.z,heading=0,
        snap_ground=false,behavior="none",block_non_temp_events=true,
        search_radius=3,timeout_ms=15000,tag="vice_guard"},function(ped,err)
        trace("NPC spawn callback: "..(ped and "handle received" or tostring(err)))
        ctx.spawn_result={ped=ped,error=err}
    end)
end
local function needs_walk(ctx,p)
    local id=Location.of(ctx.owner)
    if not id or not p then return "Location unavailable" end
    if id~=0 then return "Indoors: walking" end
    local node=road(p)
    if not node or math.abs(node.z-p.z)>4 or distance(node,p)>22 or Location.at(node)~=0 then
        return "No nearby road: walking"
    end
end

local function spawn_driver(ctx)
    local p=pos(ctx.ride)
    if not p then on_foot(ctx,"New vehicle unavailable; walking"); return end
    local heading=ctx.spawn.heading
    local q=nil
    for i=0,5 do
        local a=heading+math.pi/2+i*math.pi/3
        local x,y=p.x+3.5*math.cos(a),p.y+3.5*math.sin(a)
        local nx,ny,nz=read("PATH::_FIND_CLOSEST_NAVMESH_POINT","v3,f32,i32->v3",x,y,p.z,4.0,0)
        if finite(nx) and finite(ny) and finite(nz) and (nx~=0 or ny~=0 or nz~=0) then
            local v={x=nx,y=ny,z=nz}
            if distance(p,v)>=2 and distance(p,v)<=8 and math.abs(nz-p.z)<2 and Location.at(v)==0 then
                local out=buffer.create(16)
                if read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                    nx,ny,nz,3.0,true,true,out,false,false,false,false)==false then q=v; break end
            end
        end
    end
    if not q then on_foot(ctx,"No safe driver spawn; walking"); return end
    state(ctx,"spawn_ped","Preparing driver")
    trace("queueing NPC model "..tostring(ctx.model))
    ctx.cast:spawn_async({model=ctx.model,x=q.x,y=q.y,z=q.z,
        heading=heading,snap_ground=false,behavior="none",block_non_temp_events=true,
        search_radius=3,timeout_ms=15000,tag="vice_guard"},function(ped,err)
        trace("NPC spawn callback: "..(ped and "handle received" or tostring(err)))
        ctx.spawn_result={ped=ped,error=err}
    end)
end
local function start_ride(ctx,transport)
    local category=vehicles[transport]
    if not category then on_foot(ctx); return end
    if not VehicleSpawn.available() then on_foot(ctx,"Vehicle snapshot unavailable; walking"); return end
    -- Stream a validated model before making any vehicle lookup.
    local start=math.random(1,#category.models)
    for i=0,#category.models-1 do
        local model=category.models[(start+i-1)%#category.models+1]
        if read("STREAMING::IS_MODEL_A_VEHICLE","u64->b",model.key)==true then
            if call("STREAMING::REQUEST_MODEL","u64->",model.key) then
                ctx.spec={model=model.key,speed=category.speed,label=category.label}
                ctx.actual_transport=transport
                ctx.vehicle_name=model.name
                ctx.loading=model.key
                state(ctx,"stream_vehicle","Preparing "..category.label)
                return
            end
        end
    end
    on_foot(ctx,"No suitable vehicle; walking")
end

function AI.begin(ctx,config)
    tracing=config.bodyguard_trace==true or config.bodyguard_diagnostic==true
    ctx.diagnostic=config.bodyguard_diagnostic==true
    trace("begin; requested transport="..tostring(ctx.transport).." diagnostic="..tostring(ctx.diagnostic))
    ctx.armed=config.armed~=false or (ctx.gear and ctx.gear.rifle==true)
    ctx.rifle_loadout=config.rifle_loadout
    ctx.armour_chance=math.clamp(tonumber(config.armour_chance) or 0.6,0,1)
    ctx.mode="follow"
    Protection.configure(ctx,config,false)
    ctx.cast=NPC.Director.new({default_cleanup_mode="release",auto_cleanup_on_unload=false,
        prune_dead_on_tick=false})
    ctx.elapsed=0
    ctx.phase_time=0
    ctx.command_time=0
    ctx.scan_timer=0
    ctx.last_target=nil
    local model_config=ctx.diagnostic and {model=config.model or "s_m_x_privatesecuritybodyguard_00"} or config
    ctx.model,ctx.guard_name=choose_guard(model_config,not ctx.diagnostic and ctx.gear or nil)
    if not ctx.model then ctx.failure="No available bodyguard model"; return end
    trace("selected NPC model "..ctx.model)
    if ctx.diagnostic then on_foot(ctx,"Diagnostic: walking"); return end
    if config.bodyguard_vehicle_arrival==false then
        on_foot(ctx,"Vehicle arrivals disabled; walking"); return
    end
    local transport=ctx.transport or "Auto"
    if transport=="On foot" then on_foot(ctx); return end
    local reason=needs_walk(ctx,pos(ctx.owner))
    if reason then on_foot(ctx,reason); return end
    if transport=="Auto" then
        local r=math.random(1,100)
        -- Default weights: car 60%, motorcycle 30%, mobility scooter 10%.
        transport=r<=60 and "Car" or (r<=90 and "Motorcycle" or "Scooter")
    end
    start_ride(ctx,transport)
end

local function drive_to(ctx,p)
    if not is_driver(ctx.ped,ctx.ride) then return false end
    local goal=road(p)
    if not goal then return false end
    if distance(pos(ctx.ride),goal)<7 then return false end
    -- Route task, ABI verified statically. Style flags are configurable by code.
    -- The straight-line driving native is deliberately not used across terrain.
    return call("TASK::TASK_VEHICLE_DRIVE_TO_COORD","h,h,v3,f32,i32,u64,i32,f32,f32->",
        ctx.ped,ctx.ride,goal.x,goal.y,goal.z,ctx.spec.speed,0,ZERO,786603,6.0,2.0)
end
local function brake(ctx)
    if is_driver(ctx.ped,ctx.ride) then
        call("TASK::TASK_VEHICLE_TEMP_ACTION","h,h,i32,i32->",ctx.ped,ctx.ride,27,1500)
    end
end
local function foot_arrival(ctx)
    state(ctx,"walk","Walking to you")
    ctx.last_goal=nil
end
local function stop_ride(ctx)
    state(ctx,"park","Parking and getting out")
    brake(ctx)
end

local group=Protection.group
local function member(ped,party)
    return valid(party) and read("PED::IS_PED_GROUP_MEMBER","h,h,b->b",ped,party,false)==true
end

-- Only remove links installed for this order, never clear the player's buddy list.
local function set_buddy(ctx,enabled)
    if not enabled then
        if ctx.buddyMode then
            call("PED::_SET_ENABLE_BUDDY_MODE","h,b->",ctx.ped,false)
            ctx.buddyMode=nil
        end
        if ctx.addedBuddy and exists(ctx.owner) then
            call("PED::_BUDDY_REMOVE_PED","h,h->",ctx.owner,ctx.ped)
            ctx.addedBuddy=nil
        end
        return false
    end
    local linked=read("PED::_ARE_BOTH_PEDS_IN_SAME_BUDDY_GROUP","h,h->b",ctx.owner,ctx.ped)
    if linked==false and not ctx.last_target then
        local accepted=call("PED::_BUDDY_ADD_PED","h,h->",ctx.owner,ctx.ped)
        linked=read("PED::_ARE_BOTH_PEDS_IN_SAME_BUDDY_GROUP","h,h->b",ctx.owner,ctx.ped)
        if accepted and linked==true then ctx.addedBuddy=true end
    end
    if not ctx.buddyMode or linked==false then
        ctx.buddyMode=call("PED::_SET_ENABLE_BUDDY_MODE","h,b->",ctx.ped,true)
    end
    return linked
end

local function leave_party(ctx)
    set_buddy(ctx,false)
    if member(ctx.ped,ctx.joined) then call("PED::REMOVE_PED_FROM_GROUP","h->",ctx.ped) end
    ctx.joined=nil
end

local function sync_group(ctx,canJoin)
    local ped=ctx.ped
    local matched,side,desired,relation=Protection.align(ctx)
    if not side then return false end
    local linked=canJoin and ctx.mode~="hold" and set_buddy(ctx,true)
    local party=read("PED::GET_PED_GROUP_INDEX","h->h",ctx.owner)
    ctx.party=valid(party) and party or nil
    if canJoin and ctx.party and ctx.mode~="hold" and not ctx.last_target then
        if not member(ped,party) then
            call("PED::SET_PED_AS_GROUP_MEMBER","h,h->",ped,party)
            if member(ped,party) then
                ctx.joined=party
                call("PED::SET_PED_CAN_TELEPORT_TO_GROUP_LEADER","h,h,b->",ped,party,false)
            end
        end
    end
    local status="side="..side.." matched="..tostring(matched).." member="..tostring(member(ped,party))
        .." faction="..desired.." relation="..tostring(relation).." buddy="..tostring(linked)
        .." modeCall="..tostring(ctx.buddyMode==true).." pairCall="..tostring(ctx.pairBlock)
        .." shield="..tostring(ctx.shield==side)
    if ctx.allianceLog~=status then
        vise.log("Vice Services bodyguard: alliance v5 "..status)
        ctx.allianceLog=status
    end
    return matched
end

local function maintain_alliance(ctx,dt)
    ctx.group_timer=(ctx.group_timer or 0)-dt
    if ctx.group_timer>0 then return end
    ctx.group_timer=2
    ctx.allied=sync_group(ctx,true)
    ctx.allianceFailures=ctx.allied and 0 or (ctx.allianceFailures or 0)+1
end

function AI.dispatch(ctx,dt)
    ctx.elapsed=ctx.elapsed+dt
    ctx.phase_time=ctx.phase_time+dt
    ctx.command_time=ctx.command_time+dt
    ctx.cast:tick(dt)
    if ctx.failure then return false,ctx.failure end
    update_equipment(ctx,dt)
    if ctx.gear and ctx.gear.rifle and ctx.gear_pending==false and ctx.weapon_confirmed==false then
        return false,"Requested rifle unavailable"
    end
    if not alive(ctx.owner) then return false,"Customer unavailable" end
    if ctx.cancelled then
        ctx.ai_status="Cancelling order"
        -- Let accepted asynchronous requests settle before releasing resources.
        if ctx.ai=="wait_vehicle" or ctx.ai=="spawn_ped" then
            -- Continue polling below, but never start a fresh service.
        else return false,"Order cancelled" end
    end
    if ctx.elapsed>120 then return false,"Arrival timed out" end
    local p=pos(ctx.owner)
    if not p then return false,"Player position unavailable" end

    if ctx.ai=="stream_vehicle" then
        if ctx.phase_time>12 then on_foot(ctx,"Vehicle load failed; walking")
        elseif read("STREAMING::HAS_MODEL_LOADED","u64->b",ctx.loading)==true then
            if ctx.command_time<0.25 then return false end
            ctx.command_time=0
            local walk=needs_walk(ctx,p)
            if walk then on_foot(ctx,walk); return false end
            trace("taking vehicle snapshot before creation")
            local before,reason=VehicleSpawn.snapshot(ctx.owner)
            if not before then on_foot(ctx,(reason or "Snapshot failed").."; walking"); return false end
            local s=choose_spawn(before,ctx.loading)
            if not s then on_foot(ctx,"No suitable road; walking"); return false end
            ctx.spawn=s
            trace("submitting new vehicle model "..ctx.loading)
            local result=read("VISE::_CREATE_VEHICLE","u64,v3,f32->i32",
                ctx.loading,s.x,s.y,s.z,s.heading)
            if result==1 then
                ctx.vehicle_before=before
                ctx.vehicle_candidate=nil
                state(ctx,"wait_vehicle","Waiting for new vehicle")
            elseif result~=0 then on_foot(ctx,"Vehicle creation failed; walking") end
        end
    elseif ctx.ai=="wait_vehicle" then
        if ctx.phase_time>12 then
            if ctx.cancelled then return false,"Order cancelled" end
            on_foot(ctx,"New vehicle not confirmed; walking"); return false
        end
        if ctx.command_time<0.25 then return false end
        ctx.command_time=0
        local after,reason=VehicleSpawn.snapshot(ctx.owner)
        if not after then
            if ctx.cancelled then return false,"Order cancelled" end
            on_foot(ctx,(reason or "Snapshot failed").."; walking"); return false
        end
        local candidate,match_error=VehicleSpawn.match(ctx.vehicle_before,after,ctx.spawn,ctx.spec.model)
        if match_error then
            if ctx.cancelled then return false,"Order cancelled" end
            on_foot(ctx,match_error.."; walking"); return false
        end
        -- Confirm the same unique new handle in two successive snapshots.
        if candidate and candidate==ctx.vehicle_candidate then
            trace("new vehicle confirmed by before/after snapshots")
            ctx.ride=candidate
            ctx.vehicle_before=nil
            ctx.vehicle_candidate=nil
            release_model(ctx)
            if ctx.cancelled then return false,"Order cancelled" end
            local walk=needs_walk(ctx,p)
            if walk then on_foot(ctx,walk) else spawn_driver(ctx) end
        else
            ctx.vehicle_candidate=candidate
        end
    elseif ctx.ai=="spawn_ped" then
        if ctx.spawn_result then
            local spawned=ctx.spawn_result.ped
            if spawned==ctx.owner or (spawned and ctx.is_friendly and ctx.is_friendly(spawned)) then
                return false,"Invalid bodyguard handle"
            end
            ctx.ped=spawned
            if ctx.cancelled then return false,"Order cancelled" end
            if not alive(ctx.ped) then return false,"Bodyguard spawn failed" end
            if ctx.diagnostic then
                trace("diagnostic: NPC alive; skipping gear and vehicle setup")
                foot_arrival(ctx)
                return false
            end
            NPC.clear_tasks(ctx.ped,false)
            if read("PED::_IS_PED_A_COP","h->b",ctx.ped)==true then return false,"Police model rejected" end
            if type(vise.joaat)=="function" then
                local cop=vise.joaat("COP")%4294967296
                if group(ctx.ped)==cop or group(ctx.ped,true)==cop then return false,"Police model rejected" end
            end
            ctx.allied=sync_group(ctx,false)
            if not ctx.allied then return false,"Bodyguard alliance unavailable" end
            setup_equipment(ctx)
            if exists(ctx.ride) and Location.of(ctx.owner)==0 and empty_driver(ctx.ride) and
                string.lower(tostring(read("ENTITY::GET_ENTITY_MODEL","h->u64",ctx.ride)))==string.lower(ctx.spec.model) and
                distance(pos(ctx.ride),ctx.spawn)<10 then
                -- Seat the newly spawned driver before the visible approach.
                if call("PED::SET_PED_INTO_VEHICLE","h,h,i32->",ctx.ped,ctx.ride,-1) then
                    state(ctx,"seat","Starting vehicle")
                else release_vehicle(ctx); ctx.actual_transport="On foot"; ctx.vehicle_name=nil; foot_arrival(ctx) end
            else release_vehicle(ctx); ctx.actual_transport="On foot"; ctx.vehicle_name=nil; foot_arrival(ctx) end
        elseif ctx.phase_time>32 then return false,"Bodyguard spawn timed out" end
    elseif ctx.ai=="seat" then
        if is_driver(ctx.ped,ctx.ride) then
            call("VEHICLE::SET_VEHICLE_ENGINE_ON","h,b,b,b->",ctx.ride,true,true,false)
            state(ctx,"drive","En route by "..ctx.spec.label)
            ctx.last_goal=nil; ctx.stalled=0; ctx.last_distance=nil
        elseif ctx.phase_time>5 then release_vehicle(ctx); ctx.actual_transport="On foot"; ctx.vehicle_name=nil; foot_arrival(ctx) end
    elseif ctx.ai=="drive" then
        if not alive(ctx.ped) then return false,"Bodyguard lost before arrival" end
        if not is_driver(ctx.ped,ctx.ride) then release_vehicle(ctx); ctx.actual_transport="On foot"; ctx.vehicle_name=nil; foot_arrival(ctx); return false end
        local d=distance(pos(ctx.ride),p)
        if d<14 or (ctx.command_time>=2 and Location.of(ctx.owner)~=0) then stop_ride(ctx)
        elseif ctx.command_time>=2 or not ctx.last_goal then
            local progressed=ctx.last_distance and ctx.last_distance-d>2
            ctx.stalled=progressed and 0 or ctx.stalled+ctx.command_time
            ctx.last_distance=d; ctx.command_time=0
            if ctx.stalled>14 or ctx.phase_time>75 then
                stop_ride(ctx)
            elseif not ctx.last_goal or distance(ctx.last_goal,p)>8 or ctx.stalled>4 then
                if drive_to(ctx,p) then ctx.last_goal=p else stop_ride(ctx) end
            end
        end
    elseif ctx.ai=="park" then
        if not alive(ctx.ped) then return false,"Bodyguard lost before arrival" end
        if not vehicle_of(ctx.ped) then release_vehicle(ctx); foot_arrival(ctx)
        elseif (speed(ctx.ride) or math.huge)<0.8 then
            if ctx.command_time>=1 then
                ctx.command_time=0
                call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",ctx.ped,0,0)
            end
        elseif ctx.command_time>=1 then ctx.command_time=0; brake(ctx) end
        if ctx.phase_time>12 then return false,"Could not park safely" end
    elseif ctx.ai=="walk" then
        if not alive(ctx.ped) then return false,"Bodyguard lost before arrival" end
        local d=distance(pos(ctx.ped),p)
        if not ctx.diagnostic then maintain_alliance(ctx,dt) end
        if ctx.hostileRelation or (ctx.allianceFailures or 0)>=2 then return false,"Bodyguard alliance lost" end
        if ctx.diagnostic then
            -- Exercise only the basic follow task; never activate or bill a diagnostic.
            if not ctx.last_goal or ctx.command_time>=3 then
                ctx.command_time=0; ctx.last_goal=p
                if not follow(ctx.ped,ctx.owner,true) then return false,"Diagnostic follow failed" end
                trace("diagnostic follow accepted; distance="..tostring(math.floor(d)))
            end
            if d<=5 then trace("diagnostic reached customer"); return false,"Diagnostic completed" end
            if ctx.phase_time>50 then return false,"Diagnostic arrival timed out" end
            return false
        end
        local v=vehicle_of(ctx.owner)
        local gv=vehicle_of(ctx.ped)
        if v and gv==v then
            ctx.board_attempt=nil
            local ready,reason=equipment_ready(ctx)
            if not ready then return false,reason end
            if not ctx.allied then return false,"Bodyguard alliance unavailable" end
            Protection.poll(ctx,0)
            state(ctx,"passenger","Riding with you")
            trace("arrival ready in customer vehicle; next step bank payment")
            tracing=false
            return true
        end
        if d<=5 and Location.together(ctx.owner,ctx.ped,p,pos(ctx.ped)) and not gv and not v then
            cancel_board(ctx)
            if ctx.command_time>=3 or not ctx.last_goal then
                if not follow(ctx.ped,ctx.owner,false) then return false,"Follow task unavailable" end
                ctx.command_time=0; ctx.last_goal=p
            end
            local ready,reason=equipment_ready(ctx)
            if not ready then return false,reason end
            if not ctx.allied then return false,"Bodyguard alliance unavailable" end
            Protection.poll(ctx,0)
            state(ctx,"follow","Protection active")
            trace("arrival ready; next step bank payment")
            tracing=false
            return true
        end
        -- If the customer is in a stationary vehicle, try boarding a free seat.
        if gv then
            ctx.board_attempt=nil
            if (speed(gv) or math.huge)<0.8 and ctx.command_time>=3 then
                ctx.command_time=0
                call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",ctx.ped,0,0)
            end
            ctx.ai_status="Waiting to exit vehicle"
        elseif v and d<=10 and (speed(v) or math.huge)<1 then
            local result=board_passenger(ctx,v,dt)
            ctx.ai_status=result=="full" and "Waiting for passenger seat" or "Boarding your vehicle"
        else
            cancel_board(ctx)
            if ctx.command_time>=3 or not ctx.last_goal then
                ctx.command_time=0; ctx.last_goal=p; follow(ctx.ped,ctx.owner,true)
            end
        end
        if ctx.phase_time>50 then return false,"Could not reach you" end
    end
    return false
end

local function health_ratio(ped)
    local hp=read("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
    local max=read("ENTITY::GET_ENTITY_MAX_HEALTH","h,b->i32",ped,false)
    if type(hp)=="number" and type(max)=="number" and max>0 then return hp/max end
    return 1
end
local function next_task(ctx,name,status,fn,interval)
    if ctx.ai~=name or ctx.command_time>=(interval or 3) then
        local ok=fn()
        if ok==false then return false end
        state(ctx,name,status)
    end
    return true
end
-- Only track progress while an escort movement task is active and needed.
-- Measure movement of the guard, not distance to a moving customer. Restart
-- a stalled task at most once per six seconds without teleporting the NPC.
local function follow_owner(ctx,p,g,elapsed,name,status,fast,needsMovement)
    local progress=ctx.move_progress
    if not needsMovement then
        ctx.move_progress=nil
    elseif not progress or progress.name~=name or distance(g,progress.position)>=1 then
        ctx.move_progress={name=name,position=g,stalled=0}
    else
        progress.stalled+=elapsed
        if progress.stalled>=Protection.setting(ctx,"stuck_timeout",6) then
            NPC.clear_tasks(ctx.ped,false)
            ctx.command_time=999
            ctx.move_progress={name=name,position=g,stalled=0}
            vise.log("Vice Services bodyguard: recovering stalled "..name)
            status="Recovering route to you"
        end
    end
    return next_task(ctx,name,status,function()
        return follow(ctx.ped,ctx.owner,fast)
    end,fast and 6 or 8)
end

function AI.set_mode(ctx,mode)
    if mode~="follow" and mode~="hold" then return end
    if ctx.mode==mode or not alive(ctx.ped) then return end
    ctx.mode=mode
    cancel_board(ctx)
    ctx.last_target=nil
    ctx.protection=nil
    ctx.lost_time=0
    ctx.regrouping=false
    ctx.move_progress=nil
    if mode=="hold" then
        leave_party(ctx)
        ctx.hold_point=not vehicle_of(ctx.ped) and pos(ctx.ped) or nil
    else
        ctx.hold_point=nil
        ctx.allied=sync_group(ctx,true)
    end
    if not vehicle_of(ctx.ped) then NPC.clear_tasks(ctx.ped,false) end
    ctx.command_time=999
end

function AI.tick(ctx,dt)
    ctx.cast:tick(dt)
    if not alive(ctx.ped) then return "Bodyguard lost" end
    if not alive(ctx.owner) then return "Customer unavailable" end
    maintain_alliance(ctx,dt)
    if ctx.hostileRelation or (ctx.allianceFailures or 0)>=2 then return "Bodyguard alliance lost" end
    local loyalty=Protection.watchdog(ctx,ctx,dt)
    if loyalty=="lost" then return "Bodyguard alliance lost" end
    if loyalty=="paused" then
        ctx.board_attempt=nil
        ctx.board_probe=nil
        ctx.move_progress=nil
        ctx.last_target=nil
        ctx.command_time=999
        ctx.ai_status="Restoring alliance"
        return
    end
    update_equipment(ctx,dt)
    ctx.command_time=ctx.command_time+dt
    ctx.scan_timer=ctx.scan_timer+dt
    local p,g=pos(ctx.owner),pos(ctx.ped)
    if not p or not g then return "Bodyguard unavailable" end
    if ctx.last_target and (not alive(ctx.last_target) or Protection.friendly(ctx,ctx.last_target) or not Protection.within(ctx,ctx.last_target)
        or (ctx.mode=="hold" and ctx.hold_point and distance(g,ctx.hold_point)>Protection.setting(ctx,"hold_radius",18))) then
        Protection.forget(ctx,ctx.last_target)
        NPC.clear_tasks(ctx.ped,false)
        ctx.last_target=nil
        ctx.command_time=999
        -- A discarded target must not leave the escort detached from the party.
        if ctx.mode~="hold" then ctx.allied=sync_group(ctx,true) end
    end
    if not Protection.poll(ctx,dt) then return end
    local elapsed=ctx.scan_timer
    ctx.scan_timer=0
    read_armour(ctx)
    local d=distance(p,g)
    if ctx.mode~="hold" and d>Protection.setting(ctx,"lost_distance",180) then
        ctx.lost_time=(ctx.lost_time or 0)+elapsed
        if ctx.lost_time>Protection.setting(ctx,"lost_timeout",15) then return "Bodyguard could not keep up" end
    else ctx.lost_time=0 end

    local v=vehicle_of(ctx.owner)
    local gv=vehicle_of(ctx.ped)
    -- Never eject an NPC from a moving vehicle or take an occupied driver seat.
    if gv then
        ctx.board_attempt=nil
        ctx.move_progress=nil
        if gv==v and ctx.mode~="hold" then
            ctx.ai="passenger"; ctx.ai_status="Riding with you"
            return
        end
        if (speed(gv) or math.huge)<0.8 then
            next_task(ctx,"exit","Getting out",function()
                return call("TASK::TASK_LEAVE_ANY_VEHICLE","h,i32,i32->",ctx.ped,0,0)
            end,3)
        else ctx.ai_status="Waiting for vehicle to stop" end
        return
    end

    -- Prioritize getting back to the customer over chasing a distant enemy.
    -- Hysteresis prevents alternating between follow and combat at the edge.
    if ctx.mode=="follow" then
        local ownerInterior,guardInterior=Location.of(ctx.owner),Location.of(ctx.ped)
        local separated=ownerInterior~=nil and guardInterior~=nil and
            (ownerInterior~=guardInterior or (ownerInterior~=0 and math.abs(p.z-g.z)>3))
        ctx.regrouping=d>Protection.setting(ctx,"regroup_distance",35)
            or (ctx.regrouping and d>Protection.setting(ctx,"regroup_resume",18))
        if separated or ctx.regrouping then
            cancel_board(ctx)
            if ctx.last_target then
                Protection.forget(ctx,ctx.last_target)
                NPC.clear_tasks(ctx.ped,false)
                ctx.last_target=nil
                ctx.command_time=999
                ctx.allied=sync_group(ctx,true)
            end
            -- Do not chase a customer threat across interiors or floors.
            local name=separated and "rejoin_interior" or "regroup"
            local status=separated and "Rejoining your location" or "Regrouping with you"
            follow_owner(ctx,p,g,elapsed,name,status,true,true)
            return
        end
    end
    -- Injured guards retreat from confirmed threats and do not become invincible.
    if ctx.mode=="hold" then
        ctx.hold_point=ctx.hold_point or g
        if distance(g,ctx.hold_point)>Protection.setting(ctx,"hold_radius",18)-4 then
            if ctx.last_target then NPC.clear_tasks(ctx.ped,false); ctx.last_target=nil; ctx.command_time=999 end
            next_task(ctx,"return_post","Returning to post",function()
                local q=ctx.hold_point
                return call("TASK::TASK_GO_TO_COORD_ANY_MEANS","h,v3,f32,h,b,u32,f32->",
                    ctx.ped,q.x,q.y,q.z,2.0,ZERO_HANDLE,false,0,1.5)
            end,4)
            return
        end
    end
    local h=health_ratio(ctx.ped)
    local t,rank=Protection.pick(Protection.scan(ctx),g,ctx.last_target)
    if t and not ctx.last_target and member(ctx.ped,ctx.party) then
        -- The group follow task can override defense. Keep the ally faction and buddy link.
        call("PED::REMOVE_PED_FROM_GROUP","h->",ctx.ped)
        ctx.joined=nil
    elseif ctx.last_target and not t then
        NPC.clear_tasks(ctx.ped,false)
        ctx.command_time=999
        ctx.last_target=nil
        if ctx.mode~="hold" then ctx.allied=sync_group(ctx,true) end
    end
    if t and h<Protection.setting(ctx,"retreat_health",0.25) then
        ctx.move_progress=nil
        cancel_board(ctx)
        ctx.last_target=t
        next_task(ctx,"retreat","Injured; retreating",function()
            if ctx.mode=="hold" and ctx.hold_point then
                local q=ctx.hold_point
                return call("TASK::TASK_GO_TO_COORD_ANY_MEANS","h,v3,f32,h,b,u32,f32->",
                    ctx.ped,q.x,q.y,q.z,2.0,ZERO_HANDLE,false,0,1.5)
            end
            return NPC.set_flee_from_player(ctx.ped,t)
        end,4)
        return
    end
    if t then
        ctx.move_progress=nil
        cancel_board(ctx)
        local changed=t~=ctx.last_target
        ctx.last_target=t
        if changed then
            if ctx.ai=="protect" or ctx.ai=="retreat" then NPC.clear_tasks(ctx.ped,false) end
            ctx.command_time=999
            vise.log("Vice Services bodyguard: defending "..(rank==2 and "self" or "customer"))
        end
        next_task(ctx,"protect","Defending you",function()
            if changed and ctx.rifle_key and Gear.rifle(ctx.ped)==ctx.rifle_key
                and read("WEAPON::_GET_PED_CURRENT_HELD_WEAPON","h->u32",ctx.ped)~=ctx.rifle_key then
                call("WEAPON::SET_CURRENT_PED_WEAPON","h,u32,b,i32,b,b,i32->",ctx.ped,ctx.rifle_key,true,0,false,false,0)
            end
            return Protection.engage(ctx,ctx.ped,t)
        end,1.2)
        return
    end
    ctx.last_target=nil
    if ctx.mode=="hold" then
        if distance(g,ctx.hold_point)>2.5 then
            next_task(ctx,"return_post","Returning to post",function()
                local q=ctx.hold_point
                return call("TASK::TASK_GO_TO_COORD_ANY_MEANS","h,v3,f32,h,b,u32,f32->",
                    ctx.ped,q.x,q.y,q.z,1.8,ZERO_HANDLE,false,0,1.5)
            end,4)
        else
            next_task(ctx,"hold","Holding position",function()
                return call("TASK::TASK_STAND_STILL","h,i32->",ctx.ped,5000)
            end,4)
        end
    elseif v and d<15 and (speed(v) or math.huge)<1 then
        ctx.move_progress=nil
        local result=board_passenger(ctx,v,elapsed)
        if result=="boarding" then
            ctx.ai="board"; ctx.ai_status="Boarding your vehicle"
        elseif result=="full" then
            next_task(ctx,"hold","No free seat; waiting",function()
                return call("TASK::TASK_STAND_STILL","h,i32->",ctx.ped,3000)
            end,2)
        end
    else
        cancel_board(ctx)
        local fast=d>5 or (ctx.ai=="catch_up" and d>3)
        follow_owner(ctx,p,g,elapsed,fast and "catch_up" or "follow",
            fast and "Catching up" or "Following you",fast,d>6)
    end
end

function AI.cancel(ctx)
    ctx.cancelled=true
    ctx.ai_status="Cancelling order"
end
function AI.stop(ctx)
    trace("cleanup; state="..tostring(ctx.ai))
    release_model(ctx)
    if ctx.ped and exists(ctx.ped) then
        if ctx.diagnostic then
            NPC.clear_tasks(ctx.ped,false)
        elseif is_driver(ctx.ped,ctx.ride) then
            brake(ctx)
        elseif not vehicle_of(ctx.ped) then
            NPC.clear_tasks(ctx.ped,false)
        end
        leave_party(ctx)
        Protection.restore(ctx)
        call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ctx.ped,false)
        -- Hand NPC and vehicle back to the world without forcing an exit.
    end
    if ctx.cast then
        -- A cancelled async spawn can be tracked without reaching dispatch's
        -- adoption step. Reset only tracked NPCs, never arbitrary candidates.
        if type(ctx.cast.peds)=="function" then
            for _,ped in ipairs(ctx.cast:peds()) do
                if ped~=ctx.ped and ped~=ctx.owner and exists(ped) then
                    if not vehicle_of(ped) then NPC.clear_tasks(ped,false) end
                    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS","h,b->",ped,false)
                end
            end
        end
        ctx.cast:cleanup("release")
    end
    ctx.spawn_result=nil
    release_vehicle(ctx)
    tracing=false
end
return AI
