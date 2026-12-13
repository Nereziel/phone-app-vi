-- Vice Services v0.1 | VISE Luau
-- Install: copy to <runner>/scripts/vice_services.luau.
-- Requires the upstream phone_app, npc_director and world_nav modules.
-- Set enable_overlay = true in vise.ini. Native gameplay is not needed to load.
-- All native calls are made from the script tick (or cleanup during unload).
local PhoneApp = require("phone_app")
local NpcDirector = require("npc_director")

local CONFIG = {
    -- Example model from VISE's gameplay library documentation. Replace with
    -- a known-good security model from your build if desired.
    model = "a_m_y_skater_01",
    price = 500,
    duration = 600, -- seconds of active script time
    wallet = 0x96F2DE61,
    armed = true, -- documented VISE police loadout; not a custom uniform
    icon_path = "examples/ui_kit_examples/icon_pin.png",
    fallback_icon = "0x6FC7906F07CE87BA", -- known stock Settings asset
}
local APP_ID = "vice_services"
local cast = NpcDirector.Director.new({
    default_cleanup_mode = "delete",
    auto_cleanup_on_unload = false,
    prune_dead_on_tick = false,
})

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

local function coords(h)
    local ok, x, y, z = native("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok and type(x) == "number" and type(y) == "number" and type(z) == "number" then
        return x, y, z
    end
    return nil
end

local function wallet(delta)
    local ok, amount = native("VISE::_ADD_CASH", "u32,i64->i64", CONFIG.wallet, delta)
    if ok and type(amount) == "number" and amount >= 0 then return amount end
    return nil
end

local function follow(guard, owner)
    -- ABI 1.0.2.1: 128-bit entity handles and packed v3.
    return native("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY",
        "h,h,v3,f32,i32,f32,b,b,b,b,b->",
        guard, owner, 0.0, -2.0, 0.0, 2.0, -1, 2.0,
        false, false, true, false, true)
end

local function join_group(guard, owner)
    local ok, group = native("PED::GET_PED_GROUP_INDEX", "h->h", owner)
    if not ok or type(group) ~= "string" or not vise.native.handle_valid(group) then return nil end
    local joined = native("PED::SET_PED_AS_GROUP_MEMBER", "h,h->", guard, group)
    if not joined then return nil end
    local checked, member = native("PED::IS_PED_GROUP_MEMBER", "h,h,b->b", guard, group, false)
    if checked and member then return group end
    native("PED::REMOVE_PED_FROM_GROUP", "h->", guard)
    return nil
end

local function hostile_to(ped, owner)
    if not alive(ped) or ped == owner then return false end
    local ok, fighting = native("PED::IS_PED_IN_COMBAT", "h,h->b", ped, owner)
    if ok and fighting == true then return true end
    local m, target = native("PED::GET_MELEE_TARGET_FOR_PED", "h->h", ped)
    return m and target == owner
end

-- Bounded, local scan using the same pointer-safe GET_CLOSEST_PED call
-- as upstream npc_director. It cannot discover every attacker.
local scan_offsets = {{0,0},{6,0},{-6,0},{0,6},{0,-6}}
local function find_threat(owner, guard)
    local x,y,z = coords(owner)
    if not x then return nil end
    for _, offset in ipairs(scan_offsets) do
        local out = buffer.create(16)
        local ok, found = native("PED::GET_CLOSEST_PED", "v3,f32,b,b,buf,b,b,b,b->b",
            x + offset[1], y + offset[2], z, 8.0,
            true, true, out, false, false, false, false)
        if ok and found == true then
            local candidate = buffer.readstring(out, 0, 16)
            if candidate ~= guard and candidate ~= owner and hostile_to(candidate, owner) then
                return candidate
            end
        end
    end
    return nil
end

-- Service interface: begin(ctx), tick(ctx, dt), stop(ctx).
-- Only one live order is supported. New services can reuse the payment/UI flow.
local services = {}
local bodyguard = {
    id = "bodyguard",
    label = "Bodyguard",
    price = CONFIG.price,
    duration = CONFIG.duration,
}

function bodyguard.begin(ctx)
    local x,y,z = coords(ctx.owner)
    if not x then ctx.result = { error = "Player position unavailable" }; return end
    cast:spawn_async({
        model = CONFIG.model,
        x = x + 3.0, y = y + 3.0, z = z,
        heading = 0.0, snap_ground = true,
        behavior = "none", block_non_temp_events = false,
        tag = "vice_services_guard", timeout_ms = 15000,
        search_radius = 4.0,
    }, function(ped, err)
        -- Do not mutate the director's pending list from inside its callback.
        ctx.result = { ped = ped, error = err }
    end)
end

function bodyguard.activate(ctx, ped)
    if not alive(ped) or not alive(ctx.owner) then return false end
    ctx.ped = ped
    local ok, relation = native("PED::GET_PED_RELATIONSHIP_GROUP_HASH", "h->i32", ctx.owner)
    if ok and type(relation) == "number" then
        native("PED::SET_PED_RELATIONSHIP_GROUP_HASH", "h,u32->", ped, relation % 4294967296)
    end
    ctx.group = join_group(ped, ctx.owner)
    if not ctx.group and not follow(ped, ctx.owner) then return false end
    if CONFIG.armed then
        NpcDirector.give_loadout(ped, NpcDirector.LOADOUTS.POLICE_OFFICER)
    end
    ctx.scan = 0
    return true
end

function bodyguard.tick(ctx, dt)
    if not alive(ctx.ped) then return "Bodyguard lost" end
    ctx.scan = ctx.scan - dt
    if ctx.scan > 0 then return nil end
    ctx.scan = 1.0

    -- Fight only a ped observed attacking the customer. Do not clear the world,
    -- target nearby civilians blindly, or change global relationship tables.
    if ctx.target and hostile_to(ctx.target, ctx.owner) then return nil end
    local was_fighting = ctx.target ~= nil
    ctx.target = find_threat(ctx.owner, ctx.ped)
    if ctx.target then
        if not NpcDirector.set_combat_target(ctx.ped, ctx.target) then
            ctx.target = nil
        end
    elseif was_fighting or not ctx.group then
        -- With no native group, reissue follow only if separated, or combat ended.
        local x,y,z = coords(ctx.owner)
        local gx,gy,gz = coords(ctx.ped)
        if was_fighting or (x and gx and (x-gx)^2 + (y-gy)^2 + (z-gz)^2 > 36) then
            follow(ctx.ped, ctx.owner)
        end
    end
    return nil
end

function bodyguard.stop(ctx)
    if ctx.ped and exists(ctx.ped) and ctx.group then
        native("PED::REMOVE_PED_FROM_GROUP", "h->", ctx.ped)
    end
    cast:cleanup("delete")
end

table.insert(services, bodyguard)

local order = nil
local balance = nil
local status = "Ready"
local page = "home"
local selected_service = nil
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

local function request(service)
    if order then notice("One service at a time"); return end
    local owner = player()
    local available = wallet(0)
    if not owner or available == nil then notice("Service unavailable"); return end
    if available < service.price then notice("Not enough cash"); return end
    order = { service = service, owner = owner, state = "dispatch", remaining = service.duration }
    notice("Dispatching...")
    local ok, err = pcall(service.begin, order)
    if not ok then finish("Dispatch failed"); vise.log(tostring(err)) end
end

local function advance(dt)
    cast:tick(dt)
    if not order then return end
    local ctx = order
    if player() ~= ctx.owner then finish("Service ended: player changed"); return end
    if ctx.state == "dispatch" then
        if not ctx.result then return end
        local result = ctx.result
        if not result.ped then
            finish("Dispatch failed; no charge")
            vise.log("Vice Services spawn: " .. tostring(result.error))
            return
        end
        local ok, ready = pcall(ctx.service.activate, ctx, result.ped)
        if not ok or not ready then finish("Setup failed; no charge"); return end
        -- Charge only after the spawned service has been configured successfully.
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
        table.insert(rows, action("Confirm hire", "$" .. service.price, function()
            pending_action = { kind = "hire", service = service }
            page = "home"; selected_service = nil; dirty = true
        end))
        table.insert(rows, action("Back", nil, function() page = "home"; selected_service = nil; dirty = true end))
    elseif order then
        table.insert(rows, { kind = "header", label = "Current order" })
        if order.state == "dispatch" then
            table.insert(rows, { kind = "info", label = "Awaiting arrival..." })
        else
            local seconds = math.ceil(order.remaining)
            table.insert(rows, { kind = "info", label = string.format("Time left: %02d:%02d", math.floor(seconds / 60), seconds % 60) })
            table.insert(rows, action("Dismiss", nil, function() pending_action = {kind = "dismiss"} end))
        end
    else
        table.insert(rows, { kind = "header", label = "Services" })
        for _, service in ipairs(services) do
            local s = service
            table.insert(rows, action(s.label, "$" .. s.price, function()
                selected_service = s; page = "confirm"; dirty = true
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
        advance(dt)
        if pending_action then
            local cmd = pending_action; pending_action = nil
            if cmd.kind == "hire" then request(cmd.service)
            elseif cmd.kind == "dismiss" and order and order.state == "active" then finish(order.service.label .. " dismissed") end
        end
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
