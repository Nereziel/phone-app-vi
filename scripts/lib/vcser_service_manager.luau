-- Contract lifetime, spawn leases and bank payment have one owner.
local Contract=require("vcser_contract")
local Manager={}
Manager.__index=Manager

function Manager.new(deps)
    return setmetatable({deps=deps,orders={},last_results={},sequence=0},Manager)
end
function Manager:notice(message) self.deps.notice(message) end
function Manager:log(message) self.deps.log(tostring(message)) end
function Manager:is_friendly(ped)
    for _,ctx in pairs(self.orders) do
        if ctx.ped==ped or (ctx.replacement_member and ctx.replacement_member.ped==ped) then return true end
        for _,m in ipairs(ctx.members or {}) do if m.ped==ped then return true end end
    end
    return false
end
function Manager:lease_busy(ctx,includeWaiting)
    for _,other in pairs(self.orders) do
        if other~=ctx and (other.state=="dispatch" or other.state=="ending" or (other.state=="replacing" and (includeWaiting or other.replacement_started))) then return true end
    end
    return false
end
function Manager:finish(ctx,message)
    if not ctx or self.orders[ctx.service.id]~=ctx then return end
    self.orders[ctx.service.id]=nil
    local result={
        id=ctx.order_id,reason=string.sub(tostring(message):gsub("[%c]"," "),1,160),
        state=ctx.state,phase=ctx.ai or ctx.phase or (ctx.team_trip and ctx.team_trip.phase) or ctx.state,
        paid=ctx.paid_amount or 0,
    }
    self.last_results[ctx.service.id]=result
    self:log(string.format("Vice Services result: %s #%s state=%s phase=%s paid=$%s reason=%s",
        ctx.service.id,tostring(result.id),tostring(result.state),tostring(result.phase),tostring(result.paid),result.reason))
    local ok,err=pcall(self.deps.markers.clear,ctx)
    if not ok then self:log(err) end
    ok,err=pcall(ctx.service.stop,ctx)
    if not ok then self:log(err) end
    ctx.state="ended"
    self.deps.on_finish(ctx)
    self:notice(message)
end
function Manager:request(service,quote,diagnostic)
    if not self.deps.bridge:ready() then self:notice("Install or restart vice_services.asi");return end
    if self.orders[service.id] then self:notice("Service already ordered");return end
    if self:lease_busy(nil,true) then self:notice("Wait for the current dispatch");return end
    local owner=self.deps.player()
    if not owner then self:notice("Service unavailable");return end
    if not diagnostic then
        local allowed,balance,why=self.deps.payments.can_charge(quote.price)
        self.deps.on_balance(balance)
        if not allowed then self:notice(why);return end
    end
    self.sequence+=1
    local ctx={service=service,owner=owner,order_id=self.sequence,state="dispatch",remaining=quote.duration,price=quote.price,duration=quote.duration,
        gear=quote.gear,transport=quote.transport,bridge=self.deps.bridge,
        replacements=(service.id=="bodyguard" or service.id=="backup") and 1 or 0,
        is_friendly=function(ped)return self:is_friendly(ped)end,
        guard=function()return self.orders.bodyguard end}
    self.orders[service.id]=ctx
    self.deps.on_open(ctx)
    self:notice("Dispatching "..service.label)
    local ok,err=pcall(service.begin,ctx)
    if not ok then self:log(err);self:finish(ctx,"Dispatch failed; no charge") end
    return ctx
end
function Manager:replacement_failed(ctx,reason)
    if ctx.pending and ctx.service.replace_drain then
        ctx.replacement_failure=reason;ctx.drain_age=0
        ctx.ai_status="Finishing pending spawn";return
    end
    if ctx.service.id=="backup" and not ctx.cancelled and reason~="Patrol alliance lost" and (ctx.team_alive or 0)>0 and ctx.service.replace_abort then
        local ok,err=pcall(ctx.service.replace_abort,ctx)
        if ok and Contract.ready(ctx) then
            ctx.replacement_started=nil;ctx.loss_index=nil
            self:notice("Backup reduced: "..reason)
            return
        end
        if not ok then self:log(err) end
    end
    self:finish(ctx,reason.."; no further charge")
end
function Manager:start_replacement(ctx)
    ctx.replacement_started=true
    ctx.replacement_age=0
    if ctx.service.replace_begin then
        local ok,ready,why=pcall(ctx.service.replace_begin,ctx,ctx.replacement_index)
        if not ok or not ready then
            if not ok then self:log(ready) end
            self:replacement_failed(ctx,ok and (why or "Replacement unavailable") or "Replacement failed")
        end
        return nil
    end
    -- Bodyguard gets a fresh actor context; the already paid contract survives.
    local nextCtx={service=ctx.service,owner=ctx.owner,order_id=ctx.order_id,state="replacing",remaining=ctx.remaining,price=ctx.price,
        duration=ctx.duration,gear=ctx.gear,transport=ctx.transport,bridge=ctx.bridge,replacements=ctx.replacements,
        paid_amount=ctx.paid_amount,is_friendly=ctx.is_friendly,guard=ctx.guard,replacement_started=true,
        replacement_age=0,resume_mode=ctx.mode,resume_point=ctx.hold_point}
    local clean,err=pcall(self.deps.markers.clear,ctx)
    if not clean then self:log(err) end
    local stopped,why=pcall(ctx.service.stop,ctx)
    if not stopped then self:log(why);self:finish(ctx,"Replacement cleanup failed");return nil end
    self.orders[ctx.service.id]=nextCtx
    local ok,e=pcall(nextCtx.service.begin,nextCtx)
    if not ok then self:log(e);self:finish(nextCtx,"Replacement dispatch failed");return nil end
    return nextCtx
end
function Manager:advance_replacement(ctx,dt)
    Contract.advance(ctx,dt)
    if ctx.replacement_failure then
        ctx.drain_age+=dt
        local ok,done=pcall(ctx.service.replace_drain,ctx,dt)
        if not ok or ctx.drain_age>18 then self:finish(ctx,"Replacement cleanup timed out");return end
        if done then
            local why=ctx.replacement_failure;ctx.replacement_failure=nil
            self:replacement_failed(ctx,why)
        end
        return
    end
    if not ctx.replacement_started then
        if ctx.cancelled then self:finish(ctx,"Replacement cancelled");return end
        if ctx.replacement_age>30 then self:replacement_failed(ctx,"Replacement wait timed out");return end
        if self:lease_busy(ctx,false) or not self.deps.bridge:ready() then
            if ctx.service.id=="backup" then
                local ok,reason=pcall(ctx.service.tick,ctx,dt)
                if not ok then self:log(reason);self:finish(ctx,"Backup error");return end
                if reason and reason~="Backup team lost" then self:finish(ctx,reason);return end
            end
            ctx.ai_status="Waiting for replacement dispatch"
            return
        end
        self:start_replacement(ctx)
        return
    end
    local step=ctx.service.replace_step or ctx.service.dispatch
    local ok,ready,why=pcall(step,ctx,dt)
    if not ok then self:log(ready);self:replacement_failed(ctx,"Replacement error");return end
    if why then self:replacement_failed(ctx,why);return end
    if ctx.replacement_age>(ctx.service.id=="backup" and 135 or 180) then
        self:replacement_failed(ctx,"Replacement timed out");return
    end
    if not ready then return end
    if ctx.cancelled then self:finish(ctx,"Replacement cancelled");return end
    if ctx.resume_mode=="hold" and ctx.service.set_mode then
        local changed,e=pcall(ctx.service.set_mode,ctx,"hold")
        if not changed then self:log(e);self:finish(ctx,"Could not restore post");return end
        ctx.hold_point=ctx.resume_point or ctx.hold_point
    end
    if not Contract.ready(ctx) then self:finish(ctx,"Replacement state invalid");return end
    ctx.replacement_started=nil;ctx.replacement_index=nil;ctx.loss_index=nil
    ctx.resume_mode=nil;ctx.resume_point=nil
    self:notice(ctx.service.label.." replacement ready")
end
-- Owner loss is terminal even if the same player handle returns on respawn.
-- Keep the spawn lease until existing accepted work drains, but never run
-- service dispatch/tick/payment/replacement during this state.
function Manager:advance_termination(ctx,dt)
    ctx.cleanup_age=(ctx.cleanup_age or 0)+dt
    if not ctx.service.drain then self:finish(ctx,"Service ended: customer unavailable");return end
    local ok,done=pcall(ctx.service.drain,ctx,dt)
    if not ok then self:log(done);self:finish(ctx,"Service ended: cleanup error");return end
    if done or ctx.cleanup_age>=35 then
        self:finish(ctx,done and "Service ended: customer unavailable" or "Service ended: cleanup timed out")
    end
end
function Manager:terminate(ctx,dt)
    ctx.state="ending"
    ctx.cancelled=true
    ctx.ending=true
    ctx.ai_status="Ending service / customer unavailable"
    ctx.cleanup_age=0
    local ok,err=pcall(self.deps.markers.clear,ctx)
    if not ok then self:log(err) end
    self:notice(ctx.ai_status)
    self:advance_termination(ctx,dt)
end
function Manager:advance(ctx,dt)
    if not ctx or self.orders[ctx.service.id]~=ctx then return end
    if ctx.state=="ending" then self:advance_termination(ctx,dt);return end
    if self.deps.player()~=ctx.owner then self:terminate(ctx,dt);return end
    if ctx.state=="replacing" then self:advance_replacement(ctx,dt);return end
    if ctx.state=="dispatch" then
        local ok,ready,why=pcall(ctx.service.dispatch,ctx,dt)
        if not ok then self:log(ready);self:finish(ctx,"Dispatch error; no charge");return end
        if why then self:finish(ctx,why.."; no charge");return end
        if not ready then return end
        if ctx.cancelled or ctx.diagnostic then self:finish(ctx,ctx.cancelled and "Order cancelled; no charge" or "Diagnostic ended; no charge");return end
        if not self.deps.bridge:ready() then self:finish(ctx,"ASI unavailable; no charge");return end
        local paid,balance,reason=self.deps.payments.charge(ctx.price)
        self.deps.on_balance(balance)
        if ctx.service.oneShot then
            ctx.state="active"
            if paid then ctx.paid_amount=ctx.price else ctx.paymentError=reason end
            self:notice(paid and ("Health +"..ctx.healed) or reason)
            return
        end
        if not paid then self:finish(ctx,reason);return end
        ctx.paid_amount=ctx.price;ctx.state="active"
        self:notice(ctx.service.label.." active")
        return
    end
    Contract.advance(ctx,dt)
    if ctx.remaining==0 then
        if not ctx.service.command then self:finish(ctx,"Service expired");return end
        if not ctx.ending then
            local ok,err=pcall(ctx.service.command,ctx,"dismiss")
            if not ok then self:log(err);self:finish(ctx,"Service command failed");return end
        end
    end
    local ok,reason,loss=pcall(ctx.service.tick,ctx,dt)
    if not ok then self:log(reason);self:finish(ctx,"Service error");return end
    local index=ctx.loss_index
    ctx.loss_index=nil
    if (loss=="confirmed_dead" or (ctx.service.id=="backup" and index)) and Contract.begin_replacement(ctx,"confirmed_dead") then
        ctx.replacement_index=index
        ctx.ai_status="Replacement included; time paused"
        self:notice(ctx.service.label.." replacement requested")
        return
    end
    if reason then self:finish(ctx,ctx.paymentError or reason) end
end
return Manager
