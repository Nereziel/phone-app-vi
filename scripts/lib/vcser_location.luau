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

return Location
