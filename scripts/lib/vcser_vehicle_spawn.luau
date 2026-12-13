-- Vice Services: bounded before/after snapshots for a fresh vehicle spawn.
-- Uses the documented nearby-vehicle script array and guarded memory reads.
-- No raw writes, closest-vehicle queries, or guessed async task type tokens.
local Spawn = {}
local MAX_COUNT = 32
local HEADER = 0x28
local STRIDE = 16
local ZERO = string.rep("\0",16)
local BAD_LANE = 0xFFFFFFFF
local quarantined = false

local function valid_handle(h)
    if type(h)~="string" or #h~=16 or h==ZERO or not vise.native.handle_valid(h) then return false end
    local b=buffer.fromstring(h)
    for offset=0,12,4 do
        if buffer.readu32(b,offset)==BAD_LANE then return false end
    end
    return true
end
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
local function guarded_read(address,size)
    local ok,b=pcall(vise.memory.read,address,size)
    if ok and typeof(b)=="buffer" and buffer.len(b)==size then return b end
end
function Spawn.available()
    return not quarantined and type(vise.memory)=="table" and type(vise.memory.read)=="function"
end
function Spawn.snapshot(owner)
    if not Spawn.available() then return nil,"Vehicle snapshot unavailable" end
    if not valid_handle(owner) then return nil,"Player unavailable" end
    local center=coords(owner)
    if not center then return nil,"Player position unavailable" end
    local out=buffer.create(16)
    -- Native writes a managed array pointer into out[0]. Copy it immediately;
    -- the array is unrooted and must not survive the current script tick.
    local ok,err=pcall(vise.native.call,"PED::GET_PED_NEARBY_VEHICLES","h,buf->",owner,out)
    if not ok then
        quarantined=true
        vise.log("Vice Services: nearby-vehicle snapshot failed: "..tostring(err))
        return nil,"Vehicle snapshot native failed"
    end
    local lo,hi=buffer.readu32(out,0),buffer.readu32(out,4)
    if hi==0 and lo<0x10000 then return nil,"Vehicle array unavailable" end
    local address=string.format("0x%08X%08X",hi,lo)
    local header=guarded_read(address,HEADER)
    if not header then return nil,"Vehicle array unreadable" end
    -- Documented layout: count +0x08, capacity +0x0C, stride +0x10,
    -- inline handles +0x28. Reject other layouts, including saturated lists.
    local count=buffer.readu32(header,8)
    local cap=buffer.readu32(header,12)
    local stride=buffer.readu32(header,16)
    if cap~=MAX_COUNT or stride~=STRIDE or count>=cap then
        return nil,"Vehicle list full or unsupported layout"
    end
    local copy=guarded_read(address,HEADER+count*STRIDE)
    if not copy or buffer.readu32(copy,8)~=count or buffer.readu32(copy,12)~=cap
        or buffer.readu32(copy,16)~=stride then return nil,"Vehicle list changed during copy" end
    local handles={}
    local list={}
    for i=0,count-1 do
        local h=buffer.readstring(copy,HEADER+i*STRIDE,STRIDE)
        if not valid_handle(h) or handles[h] then return nil,"Vehicle list contains invalid handle" end
        handles[h]=true
        table.insert(list,h)
    end
    -- Only copied handles remain; the array address is never retained.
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

function Spawn.match(before,after,point,model)
    if dist(before.center,after.center)>5 or dist(point,after.center)>42 then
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
