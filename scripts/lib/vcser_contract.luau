-- Paid contract state is independent of the currently assigned NPC.
local Contract={}
function Contract.begin_replacement(ctx,loss)
    if loss~="confirmed_dead" or ctx.state~="active" or not ctx.paid_amount
        or (ctx.remaining or 0)<=0 or (ctx.replacements or 0)<=0 or ctx.ending or ctx.cancelled then return false end
    ctx.replacements-=1
    ctx.state="replacing"
    ctx.replacement_age=0
    return true
end
function Contract.ready(ctx)
    if ctx.state~="replacing" or ctx.cancelled then return false end
    ctx.state="active"
    ctx.replacement_age=nil
    return true
end
function Contract.advance(ctx,dt)
    dt=math.clamp(tonumber(dt) or 0,0,60)
    if ctx.state=="active" and ctx.remaining then ctx.remaining=math.max(0,ctx.remaining-dt)
    elseif ctx.state=="replacing" then ctx.replacement_age=(ctx.replacement_age or 0)+dt end
end
return Contract
