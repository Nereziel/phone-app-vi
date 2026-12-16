-- WorldNav owns removal retries. Only track handles created for this order.
local Nav = require("world_nav")
local Markers = {}
local solo = {color=0x96085F9C, scale=1.0} -- COLOR_YELLOW
local chauffeur = {color=0x0490DEB3, scale=1.15} -- COLOR_OBJECTIVE
local ambulance = {color=0x333FC632, scale=1.15}
local medic = {color=0x41DD2EAF, scale=0.9}
local team = {color=0x41DD2EAF, scale=0.78} -- COLOR_WHITE

function Markers.clear(ctx)
    local ids=ctx.markers or {}
    ctx.markers=nil
    for _,id in pairs(ids) do
        local ok,err=pcall(Nav.remove_blip,id)
        if not ok then vise.log("Vice Services marker removal: "..tostring(err)) end
    end
end

function Markers.sync(ctx, dt, alive, exists)
    if ctx.cancelled or ctx.diagnostic then
        if ctx.markers then Markers.clear(ctx) end
        return
    end
    ctx.markerTimer = (ctx.markerTimer or 0) - dt
    if ctx.markerTimer > 0 then return end
    ctx.markerTimer = 0.5
    local ids = ctx.markers or {}
    ctx.markers = ids
    local wanted = {}
    if ctx.service and ctx.service.id=="medical" then
        if ctx.ride then wanted[ctx.ride] = ambulance end
        if ctx.ped and ctx.onFoot then wanted[ctx.ped] = medic end
    elseif ctx.ped then
        wanted[ctx.ped] = ctx.service and ctx.service.id=="chauffeur" and chauffeur or solo
    end
    for _,m in ipairs(ctx.members or {}) do wanted[m.ped] = team end
    for ped,style in pairs(wanted) do
        local valid = if style==ambulance then exists(ped) else alive(ped)
        if not valid then
            wanted[ped] = nil
        elseif not ids[ped] then
            ids[ped] = Nav.add_entity_blip(ped, style)
            if not ids[ped] then ctx.markerTimer = 2 end
        end
    end
    for ped,id in pairs(ids) do
        if not wanted[ped] then
            Nav.remove_blip(id)
            ids[ped] = nil
        end
    end
end

return Markers
