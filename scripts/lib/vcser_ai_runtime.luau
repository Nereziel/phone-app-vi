-- Shared task scheduler. Role policies decide intents; this owns refresh/backoff.
local Runtime={}
function Runtime.issue(actor,kind,interval,fn,taskKey,timerKey)
    local elapsed=actor[timerKey] or 0
    if actor[taskKey]==kind and elapsed<interval and not actor.retryAt then return true,false end
    if actor.retryAt and elapsed<actor.retryAt then return false,false end
    if not fn() then actor[taskKey]=nil;actor[timerKey]=0;actor.retryAt=.8;return false,false end
    actor.retryAt=nil;actor[taskKey]=kind;actor[timerKey]=0
    return true,true
end
-- Observe closing distance before overriding the engine's Buddy movement.
-- Once a fallback starts, retain it until close enough to hand control back.
function Runtime.buddy_follow(actor,d,dt,linked,fleeing)
    if not linked then
        actor.buddy_distance=nil;actor.buddy_wait=0;actor.buddy_fallback=nil
        return false
    end
    if fleeing==true then actor.buddy_fallback=true;return false end
    if d<=6 then
        actor.buddy_distance=d;actor.buddy_wait=0;actor.buddy_fallback=nil
        return true
    end
    if actor.buddy_fallback then return false end
    if actor.buddy_distance==nil or d<actor.buddy_distance-.35 then
        actor.buddy_distance=d;actor.buddy_wait=0
    else
        actor.buddy_wait=(actor.buddy_wait or 0)+dt
    end
    if actor.buddy_wait>=1.5 then actor.buddy_fallback=true;return false end
    return true
end
function Runtime.reset_buddy(actor)
    actor.buddy_distance=nil;actor.buddy_wait=0;actor.buddy_fallback=nil
end
-- Arrival movement watchdog. A task is submitted on entry, then at most
-- twice after sustained lack of real displacement. Distance to a moving
-- customer is deliberately not a progress signal. Role timeouts remain.
function Runtime.arrival_watch(actor,kind,p,dt,idle,minimum)
    if not p or type(p.x)~="number" or type(p.y)~="number" or type(p.z)~="number"
        or p.x~=p.x or p.y~=p.y or p.z~=p.z
        or math.abs(p.x)>=1000000 or math.abs(p.y)>=1000000 or math.abs(p.z)>=1000000 then return "unavailable" end
    local s=actor.arrival_watch
    if not s or s.kind~=kind then
        actor.arrival_watch={kind=kind,anchor={x=p.x,y=p.y,z=p.z},age=0,attempts=0}
        return "start"
    end
    if s.failed then return "failed" end
    local a=s.anchor
    if (p.x-a.x)^2+(p.y-a.y)^2+(p.z-a.z)^2>=minimum^2 then
        s.anchor={x=p.x,y=p.y,z=p.z};s.age=0
        return nil
    end
    s.age+=math.max(0,dt)
    if s.age<idle then return nil end
    if s.attempts>=2 then s.failed=true;return "failed" end
    s.attempts+=1;s.age=0;s.anchor={x=p.x,y=p.y,z=p.z}
    return "retry"
end
function Runtime.reset_arrival(actor)
    actor.arrival_watch=nil
end
return Runtime
