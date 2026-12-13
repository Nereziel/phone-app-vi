-- Vice Services: verified VISE currency adapter.
-- Call from the script tick. This changes game balances, not BuckMe history.
local Payments = {}

local accounts = {
    wallet = {pathset = 0x96F2DE61, label = "Wallet"},
    bank = {pathset = 0x545AA73A, label = "Bank"},
}
local MAX_BALANCE = 999999999

local function valid_balance(n)
    return type(n) == "number" and n >= 0 and n <= MAX_BALANCE and n % 1 == 0
end

function Payments.label(account)
    local spec = accounts[account]
    return spec and spec.label or "Invalid account"
end

local function adjust(account, delta)
    local spec = accounts[account]
    if not spec or not vise.native.available() then return nil end
    local ok, amount = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64",
        spec.pathset, delta)
    if ok and valid_balance(amount) then return amount end
    return nil
end

function Payments.balance(account)
    return adjust(account, 0)
end

function Payments.can_charge(account, amount)
    if not valid_balance(amount) or amount == 0 then
        return false, nil, "Invalid price; no charge"
    end
    local before = Payments.balance(account)
    if before == nil then return false, nil, "Account unavailable; no charge" end
    if before < amount then return false, before, "Insufficient funds; no charge" end
    return true, before
end

-- Returns success, reported balance, message.
-- Re-check available funds at activation. Never retry an uncertain debit,
-- automatically switch accounts, or compensate a mismatch with a blind refund.
-- The underlying read and debit are separate native calls, not atomic.
function Payments.charge(account, amount)
    local allowed, before, reason = Payments.can_charge(account, amount)
    if not allowed then return false, before, reason end
    local after = adjust(account, -amount)
    if after ~= before - amount then
        if type(vise.log) == "function" then
            vise.log("Vice Services payment unconfirmed: account=" .. tostring(account)
                .. " before=" .. tostring(before) .. " after=" .. tostring(after))
        end
        return false, after, "Payment unconfirmed; check account"
    end
    return true, after
end

return Payments
