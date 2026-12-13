-- Vice Services v0.3 | VISE Luau
-- Install: copy the repository scripts/ tree into <runner>/scripts/.
-- Requires the upstream phone_app, npc_director and world_nav modules.
-- Set enable_overlay = true in vise.ini. Native gameplay is not needed to load.
-- All native calls are made from the script tick (or cleanup during unload).
local PhoneApp = require("phone_app")
local BodyguardAI = require("bodyguard_ai")

local CONFIG = {
    -- Nil chooses a random validated private-security model. A model name or
    -- a 64-bit model key fixes the roster to that model instead.
    model = nil,
    price = 500,
    duration = 600, -- seconds of active script time
    wallet = 0x96F2DE61,
    armed = true, -- keep suitable personal weapons or request standard loadout
    armour_chance = 0.6, -- chance to supplement existing supported armour zones
    icon_path = "examples/ui_kit_examples/icon_pin.png",
    fallback_icon = "0x6FC7906F07CE87BA", -- known stock Settings asset
}
local APP_ID = "vice_services"
local function native(name, sig, ...)
    return pcall(vise.native.call, name, sig, ...)
end

local function exists(h)
    if type(h) ~= "string" or not vise.native.handle_valid(h) then return false end
    local ok, yes = native("ENTITY::DOES_ENTITY_EXIST", "h->b", h)
    return ok and yes == true
end

local function alive(h)
    if not exists(h) then return false end
    local ok, dead = native("PED::IS_PED_DEAD_OR_DYING", "h,b->b", h, true)
    return ok and dead == false
end

local function player()
    local ok, ped = native("PLAYER::PLAYER_PED_ID", "->h")
    if ok and alive(ped) then return ped end
    return nil
end

local function wallet(delta)
    local ok, amount = native("VISE::_ADD_CASH", "u32,i64->i64", CONFIG.wallet, delta)
    if ok and type(amount) == "number" and amount >= 0 then return amount end
    return nil
end

-- Each service implements begin, dispatch, tick and stop; the app owns payment.
local services = {}
local bodyguard = {
    id = "bodyguard",
    label = "Bodyguard",
    price = CONFIG.price,
    duration = CONFIG.duration,
    transports = BodyguardAI.transports,
    begin = function(ctx) BodyguardAI.begin(ctx, CONFIG) end,
    dispatch = BodyguardAI.dispatch,
    tick = BodyguardAI.tick,
    stop = BodyguardAI.stop,
    cancel = BodyguardAI.cancel,
    set_mode = BodyguardAI.set_mode,
}

table.insert(services, bodyguard)

local order = nil
local balance = nil
local status = "Ready"
local page = "home"
local selected_service = nil
local transport_index = 1
local dirty = true
local pending_action = nil
local tile_id = nil
local tile_retry = 0
local input_delay = 0
local refresh = 0
local phone_was_open = false
local app

local function notice(message)
    status = message
    dirty = true
    vise.log("Vice Services: " .. message)
end

local function finish(message)
    local old = order
    order = nil
    if old then
        local ok, err = pcall(old.service.stop, old)
        if not ok then vise.log("Vice Services cleanup: " .. tostring(err)) end
    end
    notice(message)
end

local function request(service, transport)
    if order then notice("One service at a time"); return end
    local owner = player()
    local available = wallet(0)
    if not owner or available == nil then notice("Service unavailable"); return end
    if available < service.price then notice("Not enough cash"); return end
    order = { service = service, owner = owner, state = "dispatch", remaining = service.duration, transport = transport }
    notice("Dispatching...")
    local ok, err = pcall(service.begin, order)
    if not ok then finish("Dispatch failed"); vise.log(tostring(err)) end
end

local function advance(dt)
    if not order then return end
    local ctx = order
    if player() ~= ctx.owner then finish("Service ended: player changed"); return end
    if ctx.state == "dispatch" then
        local ok, ready, err = pcall(ctx.service.dispatch, ctx, dt)
        if not ok then
            finish("Dispatch error; no charge"); vise.log(tostring(ready)); return
        end
        if err then finish(err .. "; no charge"); return end
        if not ready then return end
        if ctx.cancelled then finish("Order cancelled; no charge"); return end
        -- Charge only after the bodyguard actually reaches the customer.
        local before = wallet(0)
        if before == nil or before < ctx.service.price then
            finish("Payment unavailable; no charge"); return
        end
        local after = wallet(-ctx.service.price)
        if after ~= before - ctx.service.price then
            -- Do not retry an uncertain debit, which could double-charge.
            finish("Payment unconfirmed; check wallet")
            vise.log("Vice Services debit mismatch: before=" .. tostring(before) .. " after=" .. tostring(after))
            return
        end
        balance = after
        ctx.state = "active"
        notice(ctx.service.label .. " active")
        return
    end
    ctx.remaining = math.max(0, ctx.remaining - dt)
    if ctx.remaining <= 0 then finish("Service expired"); return end
    local ok, reason = pcall(ctx.service.tick, ctx, dt)
    if not ok then finish("Service error"); vise.log(tostring(reason))
    elseif reason then finish(reason) end
end

local function action(label, detail, cb)
    return { kind = "action", label = label, detail = detail, on_select = cb }
end

local function rebuild()
    local rows = {
        { kind = "info", label = "Wallet: " .. (balance and ("$" .. tostring(balance)) or "unavailable") },
        { kind = "info", label = status },
    }
    if page == "confirm" and selected_service and not order then
        local service = selected_service
        table.insert(rows, { kind = "header", label = "Confirm order" })
        table.insert(rows, { kind = "info", label = service.label .. " / " .. tostring(math.floor(service.duration / 60)) .. " min" })
        if service.transports then
            table.insert(rows, {kind = "choice", label = "Arrival", choices = service.transports,
                value = transport_index, on_change = function(v) transport_index = v end})
        end
        table.insert(rows, action("Confirm hire", "$" .. service.price, function()
            pending_action = { kind = "hire", service = service,
                transport = service.transports and service.transports[transport_index] or nil }
            page = "home"; selected_service = nil; dirty = true
        end))
        table.insert(rows, action("Back", nil, function() page = "home"; selected_service = nil; dirty = true end))
    elseif order then
        table.insert(rows, { kind = "header", label = "Current order" })
        table.insert(rows, {kind = "info", label = order.ai_status or "Preparing service"})
        if order.guard_name then
            table.insert(rows, {kind = "info", label = order.guard_name})
        end
        if order.weapon_name then
            table.insert(rows, {kind = "info", label = "Weapon: " .. order.weapon_name})
        end
        if order.armour_total ~= nil then
            table.insert(rows, {kind = "info", label = "Armour: " .. tostring(order.armour_total)})
        end
        if order.actual_transport then
            table.insert(rows, {kind = "info", label = "Arrival: " .. order.actual_transport})
            if order.vehicle_name then
                table.insert(rows, {kind = "info", label = order.vehicle_name})
            end
        end
        if order.state == "dispatch" then
            if not order.cancelled then
                table.insert(rows, action("Cancel order", nil, function() pending_action = {kind = "cancel"} end))
            end
        else
            local seconds = math.ceil(order.remaining)
            table.insert(rows, { kind = "info", label = string.format("Time left: %02d:%02d", math.floor(seconds / 60), seconds % 60) })
            if order.service.set_mode then
                local hold = order.mode == "hold"
                table.insert(rows, action(hold and "Follow me" or "Wait here", nil, function()
                    pending_action = {kind = "mode", mode = hold and "follow" or "hold"}
                end))
            end
            table.insert(rows, action("Dismiss", nil, function() pending_action = {kind = "dismiss"} end))
        end
    else
        table.insert(rows, { kind = "header", label = "Services" })
        for _, service in ipairs(services) do
            local s = service
            table.insert(rows, action(s.label, "$" .. s.price, function()
                selected_service = s; transport_index = 1; page = "confirm"; dirty = true
            end))
        end
    end
    table.insert(rows, action("Close app", nil, function() app.visible = false end))
    app:set_rows(rows)
    dirty = false
end

app = PhoneApp.create_app({
    id = APP_ID, title = "Vice Services", subtitle = "Help on demand",
    theme = { header_bg = {0.06,0.22,0.24,1}, accent = {0.21,0.85,0.69,1} },
    on_back = function()
        if page == "confirm" then page = "home"; selected_service = nil; dirty = true
        else app.visible = false end
    end,
})

local function phone_available()
    return type(vise.gameui) == "table" and vise.gameui.available()
        and type(vise.gameui.phone) == "table"
end

local function register_tile()
    local key = vise.gameui.picture_load(CONFIG.icon_path)
    if type(key) ~= "string" then key = CONFIG.fallback_icon end
    local id = vise.gameui.phone.app_add(APP_ID, "Vice Services", key)
    if type(id) == "number" then tile_id = id end
end

if not vise.ui.available() then
    vise.log("Vice Services: enable_overlay = true is required in vise.ini")
end

vise.on_tick(function(dt)
    dt = math.clamp(dt or 0, 0, 0.5)
    local can_phone = phone_available()
    local phone_open = can_phone and vise.gameui.phone.is_open()
    if can_phone and vise.ui.available() and not tile_id then
        tile_retry = tile_retry - dt
        if tile_retry <= 0 then tile_retry = 5; register_tile() end
    end
    if phone_was_open and not phone_open then
        app.visible = false; page = "home"; selected_service = nil; dirty = true
    end
    phone_was_open = phone_open
    if tile_id and can_phone then
        local opened, err = vise.gameui.phone.app_poll(tile_id)
        if opened == tile_id and phone_open then
            app.visible = true; page = "home"; selected_service = nil
            dirty = true; input_delay = 0.25
        elseif err == "not_found" then tile_id = nil end
    end

    if vise.native.available() then
        if pending_action then
            local cmd = pending_action; pending_action = nil
            if cmd.kind == "hire" then request(cmd.service, cmd.transport)
            elseif cmd.kind == "cancel" and order and order.state == "dispatch" and order.service.cancel then
                order.service.cancel(order); dirty = true
            elseif cmd.kind == "mode" and order and order.state == "active" and order.service.set_mode then
                order.service.set_mode(order,cmd.mode); dirty = true
            elseif cmd.kind == "dismiss" and order and order.state == "active" then finish(order.service.label .. " dismissed") end
        end
        advance(dt)
        refresh = refresh - dt
        if refresh <= 0 then
            refresh = 1
            if app.visible then balance = wallet(0); dirty = true end
        end
    elseif pending_action then
        pending_action = nil
        notice("Game natives unavailable")
    end

    input_delay = math.max(0, input_delay - dt)
    if app.visible then
        if dirty then rebuild() end
        if input_delay == 0 then app:handle_input() end
    end
end)

vise.ui.on_hud(function()
    if app.visible and app.installed then app:draw() end
end)

vise.on_unload(function()
    if order and vise.native.available() then finish("Service unloaded") end
    if tile_id and phone_available() then vise.gameui.phone.app_remove(tile_id) end
end)
