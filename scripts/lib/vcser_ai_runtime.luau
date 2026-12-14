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
return Runtime
