-- Shared role-independent injury hysteresis. Unknown health never clears injury.
local Policy={}
function Policy.injured(actor,ratio)
    if type(ratio)=="number" and ratio==ratio and ratio>=0 and ratio<=1 then
        if ratio<=0.4 then actor.injured=true
        elseif ratio>=0.55 then actor.injured=false end
    end
    return actor.injured==true
end
return Policy
