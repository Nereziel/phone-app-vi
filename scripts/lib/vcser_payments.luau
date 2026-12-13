-- Vice Services: bank-only VISE payment adapter.
-- Call from the script tick. This changes the bank balance, not BuckMe history.
local Payments = {}

local BANK_PATHSET = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK
local MAX_BALANCE = 999999999

local function valid_balance(n)
    return type(n) == "number" and n >= 0 and n <= MAX_BALANCE and n % 1 == 0
end

local function adjust(delta)
    if not vise.native.available() then return nil end
    local ok, amount = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64",
        BANK_PATHSET, delta)
    if ok and valid_balance(amount) then return amount end
    return nil
end

function Payments.balance()
    return adjust(0)
end

function Payments.can_charge(amount)
    if not valid_balance(amount) or amount == 0 then
        return false, nil, "Invalid price; no charge"
    end
    local before = Payments.balance()
    if before == nil then return false, nil, "Bank unavailable; no charge" end
    if before < amount then return false, before, "Insufficient bank funds; no charge" end
    return true, before
end

-- Returns success, reported balance, message.
-- Re-check available funds at activation. Never retry an uncertain debit,
-- automatically switch accounts, or compensate a mismatch with a blind refund.
-- The underlying read and debit are separate native calls, not atomic.
function Payments.charge(amount)
    local allowed, before, reason = Payments.can_charge(amount)
    if not allowed then return false, before, reason end
    local after = adjust(-amount)
    if after ~= before - amount then
        if type(vise.log) == "function" then
            vise.log("Vice Services bank payment unconfirmed: before=" .. tostring(before)
                .. " after=" .. tostring(after))
        end
        return false, after, "Payment unconfirmed; check bank"
    end
    return true, after
end

return Payments
