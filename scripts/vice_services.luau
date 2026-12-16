-- Vice Services v0.9 | VISE Luau
-- Install: copy the repository scripts/ tree into <runner>/scripts/.
-- Requires the upstream phone_app, npc_director and world_nav modules.
local Display = require("vcser_display")
-- All native calls are made from the script tick (or cleanup during unload).
local PhoneApp = require("phone_app")
local BodyguardAI = require("vcser_bodyguard_ai")
local Medical = require("vcser_medical")
local Driver = require("vcser_chauffeur")
local BackupAI = require("vcser_backup_ai")
local Payments = require("vcser_payments")
local Order = require("vcser_order")
local PhoneInput = require("vcser_phone_input")
local WorldNav = require("world_nav")
local Markers = require("vcser_markers")
local Location = require("vcser_location")

local CONFIG = {
    -- Nil chooses a random validated private-security model. A model name or
    -- a 64-bit model key fixes the roster to that model instead.
    model = nil,
    price = 500,
    duration = 600, -- base rate period (10 minutes)
    armor_fee = 300, -- one-time bodyguard equipment surcharge
    rifle_fee = 500, -- one-time bodyguard equipment surcharge
    rifle_loadout = nil, -- optional independently verified rifle collection hash/name; not a weapon spec key
    armed = true, -- keep suitable personal weapons or request standard loadout
    proactive_defense = true, -- react to hostile relationships before damage
    defend_wanted_police = true, -- false: neutral police require confirmed attack evidence
    -- Distances in metres, timeouts in seconds. Zero disables an ambient rule.
    bodyguard_defense_radius = 30,
    bodyguard_hold_radius = 18,
    bodyguard_regroup_distance = 35,
    bodyguard_regroup_resume = 18,
    bodyguard_lost_distance = 180,
    bodyguard_lost_timeout = 15,
    bodyguard_stuck_timeout = 6,
    backup_team_size = 4, -- 2-6 NPCs; price remains the configured flat team rate
    backup_responders_per_target = 2,
    backup_stuck_timeout = 6,
    backup_proactive_defense = nil, -- nil inherits proactive_defense
    backup_defend_wanted_police = nil, -- nil inherits defend_wanted_police
    hostile_defense_distance = 18,
    unfriendly_defense_distance = 8,
    police_defense_distance = 22,
    retreat_health_percent = 25,
    show_ai_details = false, -- show individual tasks and threat evidence in the phone
    armour_chance = 0, -- optional free standard-gear armor supplementation; premium is separate
    bodyguard_vehicle_arrival = true, -- false: pedestrian arrival only
    bodyguard_trace = true, -- temporary dispatch diagnostics in vise.log
    bodyguard_diagnostic = false, -- true: free on-foot spawn/follow test only
    show_guard_blips = true,
    medical_price = 250,
    show_medical_blips = true,
    chauffeur_price = 350,
    chauffeur_duration = 1200,
    show_chauffeur_blip = true,
    backup_price = 2500,
    backup_duration = 600,
    phone_input = "standard", -- standard (arrows / pad) or numpad (separate keys)
    icon_path = "icons/vice_services.png",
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

-- Each service implements begin, dispatch, tick and stop; the payment adapter owns currency access.
local services = {}
local bodyguard = {
    id = "bodyguard",
    label = "Bodyguard",
    price = CONFIG.price,
    duration = CONFIG.duration,
    flex_time = true, term_default = 1,
    armor_fee = CONFIG.armor_fee, rifle_fee = CONFIG.rifle_fee,
    begin = function(ctx) BodyguardAI.begin(ctx, CONFIG) end,
    dispatch = BodyguardAI.dispatch,
    tick = BodyguardAI.tick,
    stop = BodyguardAI.stop,
    cancel = BodyguardAI.cancel,
    set_mode = BodyguardAI.set_mode,
}

local backup = {
    id = "backup",
    label = "Backup",
    price = CONFIG.backup_price,
    duration = CONFIG.backup_duration,
    flex_time = true, term_default = 1,
    transports = BackupAI.radii,
    options_label = "Patrol radius",
    options_default = 2,
    begin = function(ctx) BackupAI.begin(ctx, CONFIG) end,
    dispatch = BackupAI.dispatch,
    tick = BackupAI.tick,
    stop = BackupAI.stop,
    cancel = BackupAI.cancel,
    relocate = BackupAI.relocate,
}
table.insert(services, bodyguard)
table.insert(services, backup)
table.insert(services, {
    id="chauffeur", label="Chauffeur",
    price=CONFIG.chauffeur_price, duration=CONFIG.chauffeur_duration,
    flex_time=true, term_default=2,
    transports=Driver.styles, options_label="Driving style", options_default=2,
    begin=Driver.begin, dispatch=Driver.dispatch, tick=Driver.tick,
    stop=Driver.stop, cancel=Driver.cancel, command=Driver.command,
})

table.insert(services, {
    id="medical", label="Medical", price=CONFIG.medical_price, oneShot=true,
    begin=Medical.begin, dispatch=Medical.dispatch, tick=Medical.tick,
    stop=Medical.stop, cancel=Medical.cancel,
})

-- One live order per service.
local orders = {}
-- Retired orders cannot bill or run service AI. Keep their director alive
-- briefly so an already queued NPC can be identified and released safely.
local retiring = {}
local focus_id = nil
local balance = nil
local status = "Ready"
local page = "home"
local selected_service = nil
local transport_index = 1
local term_index = 1
local gear_index = 1
local dirty = true
local pending_action = nil
local tile_id = nil
local tile_retry = 0
local input_delay = 0
local opening_time = 0
local last_page
local input_armed = false
local refresh = 0
local phone_was_open = false
local app

local function notice(message)
    status = message
    dirty = true
    vise.log("Vice Services: " .. message)
end

local function stop_order(ctx)
    local ok, err = pcall(ctx.service.stop, ctx)
    if not ok then
        vise.log("Vice Services cleanup: " .. tostring(err))
        -- A failing service cleanup must not prevent director release.
        if ctx.cast then
            local released,why=pcall(function() ctx.cast:cleanup("release") end)
            if not released then vise.log("Vice Services fallback release: "..tostring(why)) end
        end
    end
end

local function pending_spawns(ctx)
    if not ctx.cast or type(ctx.cast.pending_count)~="function" then return 0 end
    local ok,n=pcall(function() return ctx.cast:pending_count() end)
    return ok and type(n)=="number" and n or 0
end

local function finish(ctx, message, immediate)
    if not ctx or orders[ctx.service.id] ~= ctx then return end
    orders[ctx.service.id] = nil
    ctx.cancelled=true
    local clean, markerErr=pcall(Markers.clear,ctx)
    if not clean then vise.log("Vice Services marker cleanup: "..tostring(markerErr)) end
    if not immediate and pending_spawns(ctx)>0 then
        ctx.retireTime=0
        table.insert(retiring,ctx)
        vise.log("Vice Services: draining retired "..ctx.service.id.." spawn")
    else
        stop_order(ctx)
    end
    if focus_id == ctx.service.id then page = "home"; focus_id = nil end
    notice(message)
end

local function drain_retired(dt, immediate)
    for i=#retiring,1,-1 do
        local ctx=retiring[i]
        ctx.retireTime+=dt
        local ok=true
        if not immediate and ctx.retireTime<32 and pending_spawns(ctx)>0 then
            ok=pcall(function() ctx.cast:tick(dt) end)
        end
        if immediate or not ok or ctx.retireTime>=32 or pending_spawns(ctx)==0 then
            stop_order(ctx)
            table.remove(retiring,i)
        end
    end
end

local function owns_ped(ctx,ped)
    -- Active dispatch validates a new candidate via is_friendly before
    -- adopting it. A spawn_result is not yet a confirmed service member.
    if ctx.ped==ped then return true end
    for _,member in ipairs(ctx.members or {}) do
        if member.ped==ped then return true end
    end
    return false
end
local function is_friendly(ped)
    for _,ctx in pairs(orders) do
        if owns_ped(ctx,ped) then return true end
    end
    for _,ctx in ipairs(retiring) do
        if owns_ped(ctx,ped) or (ctx.spawn_result and ctx.spawn_result.ped==ped) then return true end
    end
    return false
end

local function request(service, term, gear, option)
    if orders[service.id] then notice("Service already ordered"); return end
    if #retiring>0 then notice("Previous dispatch is still cleaning up"); return end
    -- Keep native spawn queues and before/after snapshots from overlapping.
    for _,other in pairs(orders) do
        if other.state=="dispatch" then notice("Wait for the current dispatch"); return end
    end
    local quote, why=Order.quote(service,term,gear,option)
    if not quote then notice(why); return end
    local owner = player()
    if not owner then notice("Service unavailable"); return end
    if not (service.id=="bodyguard" and CONFIG.bodyguard_diagnostic) then
        local allowed, available, reason = Payments.can_charge(quote.price)
        balance = available
        if not allowed then notice(reason); return end
    end
    local ctx = { service = service, owner = owner, state = "dispatch", remaining = quote.duration,
        price = quote.price, duration = quote.duration, gear = quote.gear,
        transport = quote.transport, is_friendly = is_friendly,
        guard = function() return orders.bodyguard end,
        chauffeur = function() return orders.chauffeur end }
    orders[service.id] = ctx
    focus_id = service.id; page = "detail"
    notice("Dispatching " .. service.label)
    local ok, err = pcall(service.begin, ctx)
    if not ok then finish(ctx,"Dispatch failed"); vise.log(tostring(err)) end
end

local function advance(ctx, dt)
    if not ctx then return end
    if player() ~= ctx.owner then finish(ctx,"Service ended: player changed"); return end
    if ctx.state == "dispatch" then
        local ok, ready, err = pcall(ctx.service.dispatch, ctx, dt)
        if not ok then
            finish(ctx,"Dispatch error; no charge"); vise.log(tostring(ready)); return
        end
        if err then finish(ctx,err .. "; no charge"); return end
        if not ready then return end
        if ctx.cancelled then finish(ctx,"Order cancelled; no charge"); return end
        if ctx.diagnostic then finish(ctx,"Diagnostic ended; no charge"); return end
        vise.log("Vice Services: confirming bank payment for "..ctx.service.id)
        -- Charge only after the service confirms arrival/readiness.
        local paid, after, reason = Payments.charge(ctx.price)
        balance = after
        if ctx.service.oneShot then
            -- Treatment is complete. Always let the crew leave, even on a failed debit.
            ctx.state="active"
            if paid then ctx.paid_amount=ctx.price else ctx.paymentError=reason end
            notice(paid and ("Health +"..ctx.healed) or reason)
            return
        end
        if not paid then finish(ctx, reason); return end
        ctx.paid_amount = ctx.price
        ctx.state = "active"
        notice(ctx.service.label .. " active")
        return
    end
    if ctx.remaining then ctx.remaining = math.max(0, ctx.remaining - dt) end
    if ctx.remaining == 0 then
        if not ctx.service.command then finish(ctx,"Service expired"); return end
        if not ctx.ending then
            local ok,err=pcall(ctx.service.command,ctx,"dismiss")
            if not ok then finish(ctx,"Service command failed"); vise.log(tostring(err)); return end
        end
    end
    local ok, reason = pcall(ctx.service.tick, ctx, dt)
    if not ok then finish(ctx,"Service error"); vise.log(tostring(reason))
    elseif reason then finish(ctx,ctx.paymentError or reason) end
end

local function action(label, detail, cb)
    return { kind = "action", label = label, detail = detail, on_select = cb }
end

local function rebuild()
    local order = focus_id and orders[focus_id] or nil
    local rows = {
        { kind = "info", label = "Bank: " .. (balance and ("$" .. tostring(balance)) or "unavailable") },
    }
    if page~="confirm" then table.insert(rows,{kind="info",label=status}) end
    if page == "confirm" and selected_service and not orders[selected_service.id] then
        local service = selected_service
        table.insert(rows, {kind="header",label=service.label})
        local owner=player()
        local interior=owner and Location.of(owner)
        local outside=interior==0
        local available=interior~=nil and (outside or service.id=="bodyguard")
        local diagnostic=service.id=="bodyguard" and CONFIG.bodyguard_diagnostic
        local quote,why=Order.quote(service,term_index,gear_index,transport_index)
        if not available then
            table.insert(rows,{kind="info",label=interior and (service.oneShot and "Wait outside near a road" or service.id=="chauffeur" and "Park outside first" or "Backup needs an outdoor zone") or "Location unavailable"})
        elseif diagnostic then
            table.insert(rows,{kind="info",label="Free pedestrian test"})
        else
            if service.flex_time then
                table.insert(rows,{kind="choice",label="Duration",choices=Order.term_labels,value=term_index,
                    on_change=function(v) term_index=v; dirty=true end})
            elseif service.oneShot then
                table.insert(rows,{kind="info",label="One visit"})
            end
            if service.id=="bodyguard" then
                table.insert(rows,{kind="choice",label="Equipment",choices=Order.gear_labels,value=gear_index,
                    on_change=function(v) gear_index=v; dirty=true end})
                if quote and quote.gear and quote.gear.surcharge>0 then
                    table.insert(rows,{kind="info",label="Gear fee: $"..quote.gear.surcharge})
                end
                if quote and quote.gear and quote.gear.rifle then
                    table.insert(rows,{kind="info",label="* Rifle subject to availability"})
                end
                if not outside then table.insert(rows,{kind="info",label="Indoor arrival: on foot"}) end
            elseif service.transports then
                table.insert(rows,{kind="choice",label=service.options_label or "Options",choices=service.transports,
                    value=transport_index,on_change=function(v) transport_index=v; dirty=true end})
            end
            if service.oneShot then
                table.insert(rows,{kind="info",label="Wait on foot near a road"})
            elseif service.id=="chauffeur" then
                table.insert(rows,{kind="info",label="Order from your parked car"})
                table.insert(rows,{kind="info",label="Exit, then board as passenger"})
            end
        end
        if available and quote then
            table.insert(rows,{kind="info",label=diagnostic and "No payment" or "Charged when ready"})
            if not diagnostic and balance~=nil and balance<quote.price then
                table.insert(rows,{kind="info",label="Total: $"..quote.price})
                table.insert(rows,{kind="info",label="Insufficient bank funds"})
            else
                table.insert(rows,action(diagnostic and "Run diagnostic" or "Pay by bank",
                    diagnostic and "Free" or "$"..quote.price,function()
                        pending_action={kind="hire",service=service,term=term_index,gear=gear_index,option=transport_index}
                        page="home";selected_service=nil;dirty=true
                    end))
            end
        elseif available and why then
            table.insert(rows,{kind="info",label=why})
        end
        table.insert(rows, action("Back", nil, function() page = "home"; selected_service = nil; dirty = true end))
    elseif page == "detail" and order then
        local id = order.service.id
        table.insert(rows, { kind = "header", label = order.service.label })
        table.insert(rows, {kind = "info", label = order.ai_status or "Preparing service"})
        if order.gear and not order.diagnostic then
            table.insert(rows,{kind="info",label="Equipment: "..order.gear.label})
        end
        if order.guard_name then
            table.insert(rows, {kind = "info", label = order.guard_name})
        end
        if order.weapon_name then
            table.insert(rows, {kind = "info", label = "Weapon: " .. order.weapon_name})
        end
        if order.armour_total ~= nil then
            table.insert(rows, {kind = "info", label = "Armour: " .. tostring(order.armour_total)})
        end
        if CONFIG.show_ai_details and order.last_target and order.protection then
            local foe=order.protection.foes[order.last_target]
            if foe and foe.reason then
                table.insert(rows,{kind="info",label="Threat: "..foe.reason..(foe.stale and " (remembered)" or "")})
            end
        end
        if order.team_size then
            table.insert(rows, {kind = "info", label = string.format("Team: %d/%d", order.team_alive or 0, order.team_size)})
            table.insert(rows, {kind = "info", label = "Zone: " .. tostring(order.radius) .. " m"})
            if order.state == "dispatch" then
                table.insert(rows, {kind = "info", label = string.format("Ready: %d/%d",order.team_ready or 0,order.team_size)})
            elseif order.team_fighting~=nil then
                table.insert(rows, {kind="info", label=string.format("Defense: %d / Patrol: %d",order.team_fighting,order.team_patrolling or 0)})
                local other=(order.team_returning or 0)+(order.team_injured or 0)+(order.team_restoring or 0)+(order.team_waiting or 0)
                if other>0 then
                    table.insert(rows,{kind="info",label=string.format("Return: %d / Retreat: %d",order.team_returning or 0,order.team_injured or 0)})
                    table.insert(rows,{kind="info",label=string.format("Restore: %d / Waiting: %d",order.team_restoring or 0,order.team_waiting or 0)})
                end
                if CONFIG.show_ai_details then
                    for i,m in ipairs(order.members or {}) do
                        local foe=m.target and order.protection and order.protection.foes[m.target]
                        local reason=foe and foe.reason and (" / "..foe.reason..(foe.stale and "*" or "")) or ""
                        table.insert(rows,{kind="info",label=string.format("Guard %d: %s%s",i,m.status or "Awaiting task",reason)})
                    end
                end
            end
        end
        if order.actual_transport then
            table.insert(rows, {kind = "info", label = "Arrival: " .. order.actual_transport})
            if order.vehicle_name then
                table.insert(rows, {kind = "info", label = order.vehicle_name})
            end
        end
        if order.state == "dispatch" then
            if not order.diagnostic then
                table.insert(rows,{kind="info",label="Order: $"..order.price..(order.duration and (" / "..math.floor(order.duration/60).." min") or "")})
            end
            if order.canBoard and not order.cancelled then
                table.insert(rows, action("Board as passenger", nil, function()
                    pending_action = {kind="driver", id=id, command="board"}
                end))
            end
            if not order.cancelled and not order.result then
                table.insert(rows, action("Cancel order", nil, function() pending_action = {kind = "cancel", id = id} end))
            end
        elseif order.service.oneShot then
            table.insert(rows, {kind="info", label="Health +"..order.healed})
            table.insert(rows, {kind="info", label=order.paymentError or ("Paid: $"..order.paid_amount.." / Bank")})
        else
            if order.paid_amount then
                table.insert(rows, {kind = "info", label = "Paid: $" .. tostring(order.paid_amount) .. " / Bank"})
            end
            local seconds = math.ceil(order.remaining)
            table.insert(rows, { kind = "info", label = string.format("Time left: %02d:%02d", math.floor(seconds / 60), seconds % 60) })
            if order.service.command and not order.ending then
                local function command(label, name)
                    table.insert(rows, action(label, nil, function()
                        pending_action = {kind="driver", id=id, command=name}
                    end))
                end
                if order.route then
                    command("Stop and wait", "stop")
                else
                    command("Drive to waypoint", "drive")
                    command("Pick me up", "pickup")
                    command("Board as passenger", "board")
                end
            end
            if order.service.set_mode then
                local hold = order.mode == "hold"
                table.insert(rows, action(hold and "Follow me" or "Wait here", nil, function()
                    pending_action = {kind = "mode", id = id, mode = hold and "follow" or "hold"}
                end))
            end
            if order.service.relocate then
                table.insert(rows, action("Move zone here", nil, function() pending_action = {kind = "relocate", id = id} end))
            end
            table.insert(rows, action(id == "backup" and "Withdraw team" or "Dismiss", nil,
                function() pending_action = {kind = "dismiss", id = id} end))
        end
        table.insert(rows, action("Services", nil, function() page = "home"; focus_id = nil; dirty = true end))
    else
        table.insert(rows, { kind = "header", label = "Services" })
        for _, service in ipairs(services) do
            local s = service
            local active = orders[s.id]
            local base=Order.quote(s,1,1,s.options_default or 1)
            local listed=base and ((s.flex_time and "From $" or "$")..base.price) or "Unavailable"
            if s.id=="bodyguard" and CONFIG.bodyguard_diagnostic then listed="Test" end
            table.insert(rows, action(s.label, active and (active.state == "active" and "Active" or "Dispatching") or listed, function()
                if orders[s.id] then
                    focus_id = s.id; page = "detail"
                else
                    selected_service = s; transport_index = s.options_default or 1
                    term_index=s.term_default or 1; gear_index=1; page = "confirm"
                end
                dirty = true
            end))
        end
    end
    if page=="home" then table.insert(rows, action("Close app", nil, function() app.visible = false end)) end
    if page ~= last_page then app.selected = 0; last_page = page end
    app:set_rows(rows)
    dirty = false
end

local function app_back()
    if page ~= "home" then page = "home"; focus_id = nil; selected_service = nil; dirty = true
    else app.visible = false end
end

app = PhoneApp.create_app({
    id = APP_ID, title = "Vice Services", subtitle = "Help on demand",

    on_back = app_back,
})

local function phone_available()
    return type(vise.gameui) == "table" and vise.gameui.available()
        and type(vise.gameui.phone) == "table" and type(vise.gameui.phone.app_poll) == "function"
end

local function register_tile()
    local key = vise.gameui.picture_load(CONFIG.icon_path)
    if type(key) ~= "string" or key == "0x0000000000000000" then key = CONFIG.fallback_icon end
    local id = vise.gameui.phone.app_add(APP_ID, "Vice Services", key)
    if type(id) == "number" then tile_id = id end
end

local function close_display()
    local ok, err = pcall(Display.close)
    if not ok then vise.log("Vice Services: " .. tostring(err)) end
end

vise.on_tick(function(dt)
    dt = math.clamp(dt or 0, 0, 0.5)
    local can_phone = phone_available()
    local phone_open = can_phone and vise.gameui.phone.is_open()
    if can_phone and vise.native.available() and not tile_id then
        tile_retry = tile_retry - dt
        if tile_retry <= 0 then tile_retry = 5; register_tile() end
    end
    if phone_was_open and not phone_open then
        app.visible = false; page = "home"; focus_id = nil; selected_service = nil; dirty = true
        input_armed = false
    end
    phone_was_open = phone_open
    if tile_id and can_phone then
        local opened, err = vise.gameui.phone.app_poll(tile_id)
        if type(opened) == "number" and opened > 0 and phone_open and not app.visible and not PhoneInput.is_capturing() then
            app.visible = true; page = "home"; focus_id = nil; selected_service = nil
            opening_time = 0; last_page = nil; refresh = 0
            dirty = true; input_delay = 0.25; input_armed = false
        elseif err == "not_found" then tile_id = nil end
    end

    PhoneInput.capture(app.visible and app.installed, phone_open, CONFIG.phone_input)

    if vise.native.available() then
        drain_retired(dt,false)
        if pending_action then
            local cmd = pending_action; pending_action = nil
            local ctx = cmd.id and orders[cmd.id] or nil
            if cmd.kind == "hire" then request(cmd.service,cmd.term,cmd.gear,cmd.option)
            elseif cmd.kind == "cancel" and ctx and ctx.state == "dispatch" and ctx.service.cancel then
                local ok,err=pcall(ctx.service.cancel,ctx)
                if not ok then finish(ctx,"Cancellation failed"); vise.log(tostring(err)) else dirty=true end
            elseif cmd.kind == "mode" and ctx and ctx.state == "active" and ctx.service.set_mode then
                local ok,err=pcall(ctx.service.set_mode,ctx,cmd.mode)
                if not ok then notice("Mode change failed"); vise.log(tostring(err)) else dirty=true end
            elseif cmd.kind == "relocate" and ctx and ctx.state == "active" and ctx.service.relocate then
                local ok, moved, reason = pcall(ctx.service.relocate,ctx)
                notice(ok and moved and "Zone moved" or (ok and reason or "Could not move zone"))
            elseif cmd.kind=="driver" and cmd.command=="board" and ctx and ctx.canBoard and ctx.state=="dispatch" then
                local ok,err=pcall(ctx.service.command,ctx,"board")
                if not ok then notice("Boarding command failed"); vise.log(tostring(err)) else dirty=true end
            elseif (cmd.kind=="driver" or cmd.kind=="dismiss") and ctx and ctx.state=="active" and ctx.service.command then
                local ok,err=pcall(ctx.service.command,ctx,cmd.command or "dismiss")
                if not ok then notice("Service command failed"); vise.log(tostring(err)) else dirty=true end
            elseif cmd.kind == "dismiss" and ctx and ctx.state == "active" then
                finish(ctx,ctx.service.label .. " dismissed")
            end
        end
        -- Protection shares only copied observations during this tick.
        local protectionFrame={}
        for _,service in ipairs(services) do
            local current=orders[service.id]
            if current then current.protection_frame=protectionFrame end
            advance(current,dt)
            if current then current.protection_frame=nil end
            local ctx = orders[service.id]
            local show = if service.id=="medical" then CONFIG.show_medical_blips
                elseif service.id=="chauffeur" then CONFIG.show_chauffeur_blip else CONFIG.show_guard_blips
            if ctx and show then
                local ok,err=pcall(Markers.sync,ctx,dt,alive,exists)
                if not ok then vise.log("Vice Services markers: "..tostring(err)); ctx.markerTimer=5 end
            end
        end
        WorldNav.tick()
        refresh = refresh - dt
        if refresh <= 0 then
            refresh = 1
            if app.visible then balance = Payments.balance(); dirty = true end
        end
    elseif pending_action then
        pending_action = nil
        notice("Game natives unavailable")
    end

    input_delay = math.max(0, input_delay - dt)
    if app.visible then
        if dirty then rebuild() end
        local ok, ready = pcall(Display.frame, app, CONFIG.phone_input, player(), dt)
        opening_time += dt
        if not ok or (not ready and opening_time >= 2) then
            vise.log("Vice Services: " .. (ok and "phone display unavailable" or tostring(ready)))
            app.visible = false
        elseif ready and input_delay == 0 then
            if input_armed then
                PhoneInput.handle(app, CONFIG.phone_input, app_back)
            elseif PhoneInput.released(CONFIG.phone_input) then
                input_armed = true
            end
        end
    end
    if not app.visible then close_display() end
end)

vise.on_unload(function()
    close_display()
    if vise.native.available() then
        for _,service in ipairs(services) do
            finish(orders[service.id],"Service unloaded",true)
        end
        drain_retired(0,true)
    end
    if tile_id and phone_available() then vise.gameui.phone.app_remove(tile_id) end
end)
