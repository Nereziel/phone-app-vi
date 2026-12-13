-- Vice Services phone overlay input ownership.
-- Uses VISE's frame-local PAD suppression and raw keyboard/gamepad input.
-- No VM memory patches or global input disable. The phone's own UI routing
-- may bypass PAD actions on some runners; the numpad mode avoids shared keys.
local Input = {}

-- Navigation action families from upstream ui_kit_game.luau.
local ACTIONS = {
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, -- up
    0x4403F97F, 0xB1DA5574, 0x05CA7C52, -- down
    0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4, -- left
    0x65F9EC5B, 0x82A9B758, 0xDEB34313, -- right
    0x43DBF61F, 0x37933367, 0xC7B5340A, -- accept
    0x308588E6, 0x22A3B800, 0x156F7119, -- back
    0x4CF871D0, -- phone
    vise.joaat("INPUT_CELLPHONE_CANCEL"),
}
local STANDARD_KEYS = {"UP","DOWN","LEFT","RIGHT","ENTER","BACKSPACE"}
local STANDARD_PAD = {"DPAD_UP","DPAD_DOWN","DPAD_LEFT","DPAD_RIGHT","A","B"}
local NUMPAD_KEYS = {"NUMPAD8","NUMPAD2","NUMPAD4","NUMPAD6","NUMPAD5","NUMPAD0"}

local captured = false
local warned = false

local function held(keys, pad)
    for _, key in ipairs(keys) do
        if vise.input.is_down(key) then return true end
    end
    if pad then
        for _, button in ipairs(STANDARD_PAD) do
            if vise.input.pad_is_down(button) then return true end
        end
    end
    return false
end

function Input.released(mode)
    if mode == "numpad" then return not held(NUMPAD_KEYS, false) end
    return not held(STANDARD_KEYS, true)
end

function Input.is_capturing()
    return captured
end

-- Call every script tick, before overlay commands. Keep suppression active
-- on the closing tick and until the last navigation button is released.
-- Do not call ENABLE_CONTROL_ACTION: that could override another mod/game.
function Input.capture(visible, phone_open, mode)
    if not phone_open or mode == "numpad" then
        captured = false
        return
    end
    if visible then captured = true end
    if not captured then return end
    if not vise.native.available() then
        if not warned then
            warned = true
            vise.log("Vice Services: phone PAD suppression unavailable; use numpad mode if needed")
        end
    else
        local failed = false
        for _, hash in ipairs(ACTIONS) do
            local ok = pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->",
                0, hash, false)
            if not ok then failed = true end
        end
        if failed and not warned then
            warned = true
            vise.log("Vice Services: some phone PAD actions could not be suppressed; use numpad mode if needed")
        end
    end
    if not visible and Input.released(mode) then captured = false end
end

function Input.handle(app, mode, on_back)
    if not app.visible or not app.installed then return end
    if mode ~= "numpad" then
        app:handle_input()
        return
    end
    if vise.input.just_pressed("NUMPAD8") then
        app:move_selection(-1)
    elseif vise.input.just_pressed("NUMPAD2") then
        app:move_selection(1)
    elseif vise.input.just_pressed("NUMPAD4") then
        app:adjust_selected(-1)
    elseif vise.input.just_pressed("NUMPAD6") then
        app:adjust_selected(1)
    elseif vise.input.just_pressed("NUMPAD5") then
        app:activate_selected()
    elseif vise.input.just_pressed("NUMPAD0") then
        on_back()
    end
end

function Input.draw_footer(app, PhoneApp, mode)
    if mode ~= "numpad" then return end
    local rect = PhoneApp.screen_pixels()
    local x,y,w = rect.x,rect.y+rect.h-24,rect.w
    local muted = app.theme.muted
    vise.ui.draw_rect(x,y,w,24,0.03,0.04,0.06,1,0)
    vise.ui.draw_text(x+10,y+4,"NUM 5 Select   NUM 0 Back",muted[1],muted[2],muted[3],muted[4])
end

return Input
