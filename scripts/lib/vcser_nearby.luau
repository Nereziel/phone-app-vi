-- Vice Services: immediate, guarded copies of nearby entity arrays.
-- VISE's current scanner reads q[2] (u64 count at +0x10), followed by
-- 16-byte handles at +0x28. Older research notes disagree about the header.
-- Do not infer a count from an ambiguous legacy-looking header.
local Nearby={}
local HEADER,STRIDE,LIMIT=0x28,16,32
local ZERO=string.rep("\0",16)
local disabled={}

function Nearby.valid(h)
    if type(h)~="string" or #h~=STRIDE or h==ZERO or not vise.native.handle_valid(h) then return false end
    local b=buffer.fromstring(h)
    for i=0,12,4 do if buffer.readu32(b,i)==0xFFFFFFFF then return false end end
    return true
end
function Nearby.available(kind)
    return not disabled[kind] and type(vise.memory)=="table" and type(vise.memory.read)=="function"
end
local function read(address,size)
    local ok,b=pcall(vise.memory.read,address,size)
    if ok and typeof(b)=="buffer" and buffer.len(b)==size then return b end
end
local function count_of(header)
    local n=buffer.readu32(header,16)
    if buffer.readu32(header,20)~=0 or n>LIMIT then return nil end
    if n==16 and buffer.readu32(header,12)==LIMIT and buffer.readu32(header,8)~=n then
        return nil -- contradictory documented layouts; fail closed
    end
    return n
end
function Nearby.copy(owner,kind)
    if kind~="vehicle" and kind~="ped" then return nil,false,"Unsupported nearby array" end
    if not Nearby.available(kind) or not Nearby.valid(owner) then return nil,false,"Nearby array unavailable" end
    local out=buffer.create(64)
    local ok,err
    if kind=="vehicle" then
        ok,err=pcall(vise.native.call,"PED::GET_PED_NEARBY_VEHICLES","h,buf->",owner,out)
    else
        ok,err=pcall(vise.native.call,"PED::GET_PED_NEARBY_PEDS","h,buf,i32->",owner,out,-1)
    end
    if not ok then
        disabled[kind]=true
        vise.log("Vice Services: nearby "..kind.." scan disabled: "..tostring(err))
        return nil,false,"Nearby native failed"
    end
    local lo,hi=buffer.readu32(out,0),buffer.readu32(out,4)
    if hi==0 and lo<0x10000 then return nil,false,"Nearby array unavailable" end
    local address=string.format("0x%08X%08X",hi,lo)
    local header=read(address,HEADER)
    if not header then return nil,false,"Nearby array unreadable" end
    local count=count_of(header)
    if count==nil then return nil,false,"Unsupported nearby array header" end
    local copy=read(address,HEADER+count*STRIDE)
    if not copy or count_of(copy)~=count then return nil,false,"Nearby array changed during copy" end
    local list,seen={},{}
    for i=0,count-1 do
        local h=buffer.readstring(copy,HEADER+i*STRIDE,STRIDE)
        if not Nearby.valid(h) or seen[h] then return nil,false,"Invalid nearby handle" end
        seen[h]=true
        table.insert(list,h)
    end
    -- Do not retain the pointer or wait while reading a managed array.
    return list,count==LIMIT
end
-- Only pedestrian observations share the current tick's copy. Vehicle
-- before/after snapshots must always be independent observations.
local cache,observations=nil,nil
function Nearby.begin_tick()
    cache={};observations={}
end
-- Scoped to one script tick; nil/false are cached too. Store only copied Lua
-- values, not pointers, native output buffers, mutable contracts or tasks.
function Nearby.observe(kind,key,fn)
    if not observations or key==nil then return fn() end
    local bucket=observations[kind]
    if not bucket then bucket={};observations[kind]=bucket end
    local entry=bucket[key]
    if not entry then entry={value=fn()};bucket[key]=entry end
    return entry.value
end
function Nearby.peds(owner)
    if not cache or type(owner)~="string" then return Nearby.copy(owner,"ped") end
    if not cache[owner] then cache[owner]=table.pack(Nearby.copy(owner,"ped")) end
    local value=cache[owner]
    return table.unpack(value,1,value.n)
end
return Nearby
