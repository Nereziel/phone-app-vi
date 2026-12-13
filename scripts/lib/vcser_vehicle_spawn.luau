-- Vice Services: bounded before/after snapshots for a fresh vehicle spawn.
-- Uses the documented nearby-vehicle script array and guarded memory reads.
-- No raw writes, closest-vehicle queries, or guessed async task type tokens.
local Nearby = require("vcser_nearby")
local Spawn = {}
local valid_handle=Nearby.valid
local function read(name,sig,...)
    local ok,a,b,c=pcall(vise.native.call,name,sig,...)
    if ok then return a,b,c end
end
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1000000
end
local function coords(h)
    if not valid_handle(h) or read("ENTITY::DOES_ENTITY_EXIST","h->b",h)~=true then return nil end
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function dist(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
function Spawn.available()
    return Nearby.available("vehicle")
end
function Spawn.snapshot(owner)
    if not Spawn.available() then return nil,"Vehicle snapshot unavailable" end
    local center=coords(owner)
    if not center then return nil,"Player position unavailable" end
    local list,full,reason=Nearby.copy(owner,"vehicle")
    if not list then return nil,reason end
    if full then return nil,"Vehicle list full" end
    local handles={}
    for _,h in ipairs(list) do handles[h]=true end
    return {center=center,handles=handles,list=list}
end

function Spawn.clear_at(snapshot,point,model)
    for _,h in ipairs(snapshot.list) do
        local p=coords(h)
        if not p then return false end
        local d=dist(point,p)
        if d<5 then return false end
        if d<10 then
            local key=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
            if type(key)~="string" or string.lower(key)==string.lower(model) then return false end
        end
    end
    return true
end

function Spawn.match(before,after,point,model,distant)
    -- Only protection staging opts into the larger observation bound. The
    -- real nearby list remains engine-limited (~50–66 m), never assume 150 m.
    if dist(before.center,after.center)>5 or dist(point,after.center)>(distant and 60 or 42) then
        return nil,"Player moved outside the spawn observation area"
    end
    local candidate=nil
    for _,h in ipairs(after.list) do
        if not before.handles[h] then
            local p=coords(h)
            if p and dist(p,point)<8 then
                local key=read("ENTITY::GET_ENTITY_MODEL","h->u64",h)
                if type(key)=="string" and string.lower(key)==string.lower(model) then
                    if candidate then return nil,"Ambiguous new vehicles" end
                    candidate=h
                end
            end
        end
    end
    -- Only an empty driver seat is eligible. A later seating check is still
    -- required; snapshots cannot establish absolute request ownership.
    if candidate and read("VEHICLE::IS_VEHICLE_SEAT_FREE","h,i32->b",candidate,-1)==true then
        return candidate
    end
    return nil
end
return Spawn
