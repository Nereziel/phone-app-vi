-- Vice Services: deterministic quotes, independent of the phone and natives.
local Order={}
Order.terms={10,20,30}
Order.term_labels={"10 min","20 min","30 min"}
Order.gear_labels={"Standard","Professional","Tactical"}
local tiers={
    {id="standard",label="Standard",armor=false,rifle=false},
    {id="professional",label="Professional",armor=true,rifle=false},
    {id="tactical",label="Tactical",armor=true,rifle=true},
}
function Order.available_packages(service)
    if service.tactical_available then return Order.gear_labels end
    return {"Standard","Professional","Tactical (unavailable)"}
end
local function money(n)
    return type(n)=="number" and n>=0 and n<=999999999 and n%1==0
end
function Order.quote(service,termIndex,gearIndex,optionIndex)
    local price,duration=service.price,service.duration
    if not money(price) or price==0 then return nil,"Invalid service price" end
    local gear
    if service.id=="bodyguard" then
        local tier=tiers[gearIndex]
        if not tier then return nil,"Invalid package" end
        if tier.rifle and not service.tactical_available then return nil,"Tactical unavailable" end
        if gearIndex==2 then price=service.professional_price
        elseif gearIndex==3 then price=service.tactical_price end
        if not money(price) or price==0 then return nil,"Invalid package price" end
        gear={id=tier.id,label=tier.label,armor=tier.armor,rifle=tier.rifle}
    end
    if not service.oneShot and service.flex_time then
        local minutes=Order.terms[termIndex]
        if not minutes or type(duration)~="number" or duration<=0 or duration~=duration then return nil,"Invalid duration" end
        local baseDuration=duration
        duration=minutes*60
        price=math.ceil(price*duration/baseDuration)
    end
    local transport
    if service.id=="bodyguard" then
        transport="Auto"
    elseif service.transports then
        transport=service.transports[optionIndex]
        if not transport then return nil,"Invalid service option" end
    end
    if not money(price) or price==0 then return nil,"Invalid total" end
    return {price=price,duration=duration,gear=gear,packageId=gear and gear.id or service.id,transport=transport}
end
return Order
