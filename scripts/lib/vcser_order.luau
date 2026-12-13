-- Vice Services: deterministic quotes, independent of the phone and natives.
local Order={}
Order.terms={10,20,30}
Order.term_labels={"10 min","20 min","30 min"}
Order.gear_labels={"Standard","Armor","Rifle*","Rifle + Armor*"}
local tiers={
    {id="standard",label="Standard",armor=false,rifle=false},
    {id="armor",label="Armor",armor=true,rifle=false},
    {id="rifle",label="Rifle",armor=false,rifle=true},
    {id="tactical",label="Rifle + Armor",armor=true,rifle=true},
}
local function money(n)
    return type(n)=="number" and n>=0 and n<=999999999 and n%1==0
end
function Order.quote(service,termIndex,gearIndex,optionIndex)
    local price,duration=service.price,service.duration
    if not money(price) or price==0 then return nil,"Invalid service price" end
    local gear
    if not service.oneShot and service.flex_time then
        local minutes=Order.terms[termIndex]
        if not minutes or type(duration)~="number" or duration<=0 or duration~=duration then return nil,"Invalid duration" end
        local baseDuration=duration
        duration=minutes*60
        price=math.ceil(price*duration/baseDuration)
    end
    if service.id=="bodyguard" then
        local tier=tiers[gearIndex]
        if not tier then return nil,"Invalid equipment" end
        gear={id=tier.id,label=tier.label,armor=tier.armor,rifle=tier.rifle,surcharge=0}
        if tier.armor then
            if not money(service.armor_fee) then return nil,"Invalid armor price" end
            gear.surcharge+=service.armor_fee
        end
        if tier.rifle then
            if not money(service.rifle_fee) then return nil,"Invalid rifle price" end
            gear.surcharge+=service.rifle_fee
        end
        price+=gear.surcharge
    end
    local transport
    if service.id=="bodyguard" then
        transport="Auto"
    elseif service.transports then
        transport=service.transports[optionIndex]
        if not transport then return nil,"Invalid service option" end
    end
    if not money(price) or price==0 then return nil,"Invalid total" end
    return {price=price,duration=duration,gear=gear,transport=transport}
end
return Order
