-- Owned security actor profile: ASI sets the stats once, Lua checks the reply.
local Actor={}
local factors={standard=120,professional=150,tactical=175,backup=135}
local function read(n,s,...)
    local ok,v=pcall(vise.native.call,n,s,...)
    if ok then return v end
end
function Actor.loss(ped)
    if type(ped)~="string" or #ped~=16 or not vise.native.handle_valid(ped)
        or read("ENTITY::DOES_ENTITY_EXIST","h->b",ped)~=true then return "missing" end
    local dead=read("PED::IS_PED_DEAD_OR_DYING","h,b->b",ped,true)
    if dead==true then return "confirmed_dead" end
    if dead==false then return "alive" end
    return "missing"
end
function Actor.max_health(ped)
    -- Explicit verified hash avoids an older profile's mislabeled stamina getter.
    return read("0x17CDB10CB8FF5BE9","h->i32",ped)
end
function Actor.ratio(ped)
    local max,hp=Actor.max_health(ped),read("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
    if type(max)=="number" and max>0 and type(hp)=="number" and hp>=0 then return math.clamp(hp/max,0,1) end
end
function Actor.start(bridge,ped,model,package)
    if not bridge or not bridge:ready() then return nil,"ASI unavailable" end
    if Actor.loss(ped)~="alive" then return nil,"Actor unavailable" end
    local actual=read("ENTITY::GET_ENTITY_MODEL","h->u64",ped)
    if type(actual)~="string" or type(model)~="string" or string.lower(actual)~=string.lower(model) then return nil,"Actor model mismatch" end
    local max,hp=Actor.max_health(ped),read("ENTITY::GET_ENTITY_HEALTH","h->i32",ped)
    if type(max)~="number" or type(hp)~="number" or max<=0 or max>10000 or hp<=0 or hp>max then return nil,"Actor health unavailable" end
    local factor=factors[package]
    if not factor then return nil,"Invalid actor package" end
    local id,reason=bridge:prepare(ped,model,max,hp,package)
    if not id then return nil,reason end
    local target=math.max(max,math.min(400,math.floor((max*factor+50)/100)))
    return {id=id,target=target,hp=math.max(1,math.floor(hp*target/max+0.5)),premium=package=="professional" or package=="tactical"}
end
function Actor.poll(bridge,record)
    if not record then return false,"Native profile missing" end
    if record.ready then return true end
    if record.error then return false,record.error end
    local ok,r=bridge:poll(record.id)
    if ok==nil then return nil end
    if ok~=true then record.error=r or "Native profile failed";return false,record.error end
    if r.max~=record.target or r.hp~=record.hp or (record.premium and not r.armor) then
        record.error="Native profile verification failed";return false,record.error
    end
    record.ready=true
    record.max=r.max
    return true
end
function Actor.cancel(bridge,record)
    if bridge and record and not record.ready then bridge:cancel(record.id) end
end
return Actor
