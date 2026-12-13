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
return Runtime
