local Location = {}

local function interior(name, sig, ...)
    local ok, id = pcall(vise.native.call, "INTERIOR::" .. name, sig, ...)
    if ok and type(id) == "number" and id >= 0 then return id end
    return nil
end

function Location.of(ped)
    return interior("GET_INTERIOR_FROM_ENTITY", "h->i32", ped)
end

function Location.at(p)
    return interior("GET_INTERIOR_AT_COORDS", "v3->i32", p.x, p.y, p.z)
end

function Location.together(owner, ped, a, b)
    if not a or not b then return false end
    local id = Location.of(owner)
    return id ~= nil and id == Location.of(ped) and math.abs(a.z-b.z) <= 1.8
end

-- Fixed patrol zone: same interior and floor for indoor security; never follow
-- the customer's interior after they leave. A missing interior is not outdoors.
function Location.in_zone(ctx,p,id,margin)
    if not p or not ctx.center or id==nil or id~=(ctx.zone_interior or 0) then return false end
    local c=ctx.center
    if id~=0 and math.abs(p.z-c.z)>2.0 then return false end
    local r=ctx.radius-(margin or 0)
    return r>=0 and (p.x-c.x)^2+(p.y-c.y)^2+(p.z-c.z)^2<=r*r
end

return Location
