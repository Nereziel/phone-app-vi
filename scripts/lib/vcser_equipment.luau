-- Vice Services: premium equipment verification.
-- Rifle spec keys come from the upstream weapon catalog, not collection IDs.
-- Never use an unverified async item-task token to grant an arbitrary weapon.
local Gear={}
local rifles={
    {key=0xD20C3144,label="AdB FRA"},
    {key=0x298D4E30,label="Duke 556"},
    {key=0x1CDD313E,label="Hillinger Heathen"},
    {key=0x01B42DD9,label="Kozlov Hind"},
    {key=0x5DD5E66D,label="Kozlov KZ-59"},
    {key=0xB371B958,label="Vom Feuer VF-G1"},
}
local function read(name,sig,...)
    local ok,a=pcall(vise.native.call,name,sig,...)
    if ok then return a end
end
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1000000
end
function Gear.rifle(ped)
    for _,r in ipairs(rifles) do
        if read("WEAPON::IS_WEAPON_VALID","u32->b",r.key)==true
            and read("WEAPON::HAS_PED_GOT_WEAPON","h,u32,i32,b->b",ped,r.key,0,false)==true then
            return r.key,r.label
        end
    end
end

-- Preserve the engine's capacity. Never create armor capacity, invulnerability
-- or repeat refills in combat. Fill only zones supported by the model.
function Gear.apply_armor(ped)
    for zone=0,5 do
        local cap=read("PED::_GET_PED_MAX_ARMOUR_ON_BODY_PART","h,i32->f32",ped,zone)
        local current=read("PED::_GET_PED_ARMOUR_ON_BODY_PART","h,i32->f32",ped,zone)
        if finite(cap) and cap>0 and finite(current) and current>=0 and current<cap*0.9 then
            pcall(vise.native.call,"PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART","h,f32,i32,b->",ped,cap*0.9,zone,false)
        end
    end
end
function Gear.armor_ready(ped)
    local capacity,total=0,0
    for zone=0,5 do
        local cap=read("PED::_GET_PED_MAX_ARMOUR_ON_BODY_PART","h,i32->f32",ped,zone)
        if not finite(cap) or cap<0 then return false end
        if cap>0 then
            local current=read("PED::_GET_PED_ARMOUR_ON_BODY_PART","h,i32->f32",ped,zone)
            if not finite(current) or current<0 then return false end
            capacity+=cap
            total+=math.min(current,cap)
        end
    end
    return capacity>0 and total>=capacity*0.8
end
return Gear
