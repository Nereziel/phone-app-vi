-- Only game sprites reach the handset. Never queue a HUD fallback.
local Draw = require("ui_kit_draw")
local Display = {}
local rt, handset, original, defaultId
local frames = 0

local function call(name, sig, ...)
    local ok, value = pcall(vise.native.call, name, sig, ...)
    if ok then return value end
    error(name .. ": " .. tostring(value))
end

local function findPhone(ped)
    if not ped then return nil end
    local model = call("MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u32", ped)
    if not model or model == 0 then return nil end
    for _, hand in ipairs({"RIGHT", "LEFT"}) do
        local entity = call("ENTITY::_GET_ENTITY_ATTACHED_TO_PED_" .. hand .. "_HAND", "h->h", ped)
        if entity and vise.native.handle_valid(entity)
            and call("ENTITY::GET_ENTITY_MODEL", "h->u32", entity) == model then
            return entity
        end
    end
end

local function bind(id)
    call("GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", handset, 0, id)
end

function Display.close()
    if not rt or not vise.native.available() then return end
    if original and vise.native.handle_valid(handset)
        and call("ENTITY::DOES_ENTITY_EXIST", "h->b", handset)
        and call("HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", handset, 0) == rt then
        bind(original)
    end
    call("GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", rt)
    rt, handset, original, defaultId, frames = nil, nil, nil, nil, 0
end

local white, mint, muted = {245,250,255}, {92,240,201}, {183,205,216}
local function label(s, y, size, color, width, right)
    Draw.text(s, right and Draw.width()-44 or 44, y, {
        size=size, color=color, align=right and "right" or "left",
        max_width=width, bold=size>=40, capline=true,
    })
end

local function paint(app, mode)
    local w = Draw.width()
    Draw.rect(0,0,w,1080,{10,22,32})
    Draw.rect(0,0,w,155,{14,64,69})
    label(app.title,70,53,white,w-88)
    local rows = app.rows
    local height = math.min(94, 800/#rows)
    for i,row in ipairs(rows) do
        local y = 172 + (i-1)*height
        local selected = i == app.selected
        local info = row.kind == "info" or row.kind == "header"
        local detail = row.detail
        if row.kind == "choice" then detail = "< " .. row.choices[row.value] .. " >" end
        if not info then
            Draw.rect(23,y,w-46,height-5,selected and {18,109,99} or {25,43,57})
            if selected then Draw.rect(23,y,6,height-5,mint) end
        end
        local size = math.min(height-19, info and 30 or 37)
        local top = y+(height-size-5)/2
        label(row.label,top,size,row.kind=="header" and mint or (info and muted or white),
            detail and w-350 or w-88)
        if detail then label(detail,top,math.min(30,size),mint,250,true) end
    end
    label(mode=="numpad" and "NUM 5 Select    NUM 0 Back" or "A / Enter Select    B / Backspace Back",995,24,muted,w-88)
end

local function render(app, mode)
    assert(Draw.backend()=="game", "VISE game sprites unavailable")
    local sw, sh = Draw.width(), Draw.height()
    Draw.set_screen(690,1206)
    local ok, err = pcall(function()
        call("HUD::SET_TEXT_RENDER_ID", "i32->", rt)
        paint(app, mode)
    end)
    call("HUD::SET_TEXT_RENDER_ID", "i32->", defaultId)
    Draw.set_screen(sw,sh)
    if not ok then error(err) end
end

function Display.frame(app, mode, ped, dt)
    if not rt then
        handset = findPhone(ped)
        if not handset then return false end
        defaultId = call("HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID", "->i32")
        assert(type(defaultId)=="number" and defaultId>=0, "missing default target")
        local id = call("GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32",690,1206,28,false)
        assert(type(id)=="number" and id>=0 and id~=defaultId, "invalid render target")
        rt = id
    end
    assert(vise.native.handle_valid(handset) and call("ENTITY::DOES_ENTITY_EXIST","h->b",handset), "phone lost")
    Draw.begin_frame(dt)
    local ok, err = pcall(render,app,mode)
    Draw.end_frame()
    if not ok then error(err) end
    frames += 1
    if frames < 3 then return false end
    if not original then
        local id = call("HUD::_GET_ENTITY_RENDER_TARGET_ID","h,i32->i32",handset,0)
        if type(id)~="number" or id<=0 or id==rt then return false end
        original = id
        bind(rt)
        vise.log("Vice Services: phone target " .. rt .. ", original " .. original)
    end
    return true
end

return Display
