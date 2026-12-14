-- Shared native route policy. The speed is a task request, not a physical
-- speed limiter. Never modify handling, power, velocity or ambient traffic.
local Driving={}
function Driving.maximum(vehicle,fallback)
    local ok,speed=pcall(vise.native.call,"VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED","h->f32",vehicle)
    if ok and type(speed)=="number" and speed>0 and speed<=134.112 then return speed end
    return fallback
end
-- Verified eDrivingFlags from the pinned SDK: stop for cars/peds/lights.
-- Lane changes and shortcut links are native behavior hints, not guarantees.
function Driving.flags(style)
    if style=="Relaxed" then return 0x83 end
    if style=="Express" or style=="Response" then return 0x180083 end
    return 0x100083
end
-- Short service dispatches start only 50-55 m away; use one final approach
-- band for those so a 55 m band does not cap their whole travel leg.
function Driving.approach(distance,previous,response)
    if distance<=28 or (previous==2 and distance<=36) then return 2 end
    if not response and (distance<=55 or ((previous==1 or previous==2) and distance<=63)) then return 1 end
    return 0
end
function Driving.target(maximum,band)
    if band==2 then return math.min(maximum,9) end
    if band==1 then return math.min(maximum,18) end
    return maximum
end
-- VISE 0.5.0 documents normalized engine health, NOT legacy 0..1000.
-- Invalid/unavailable readings are unknown, not evidence of a failed motor.
function Driving.engine_health(vehicle)
    local ok,hp=pcall(vise.native.call,"VEHICLE::GET_VEHICLE_ENGINE_HEALTH","h->f32",vehicle)
    if ok and type(hp)=="number" and hp>=0 and hp<=1 then return hp end
end
function Driving.disabled(ctx,vehicle,dt)
    local s=ctx.engine_observation
    if not s or s.vehicle~=vehicle then
        s={vehicle=vehicle,wait=0,zeros=0};ctx.engine_observation=s
    end
    if s.failed then return true,true end
    s.wait-=math.max(0,dt)
    if s.wait>0 then return false,s.zeros>0 end
    s.wait=.5
    local hp=Driving.engine_health(vehicle)
    s.zeros=hp==0 and s.zeros+1 or 0
    s.failed=s.zeros>=2
    return s.failed,s.zeros>0
end
return Driving
