-- One owned, contextual world interaction. Never override stock dialogue
-- labels, controls, or interactions. The phone remains the fallback.
local Location=require("vcser_location")
local supported,Prompt=pcall(require,"prompt_helpers")
if not supported or type(Prompt)~="table" or type(Prompt.on)~="function"
    or type(Prompt.pressed)~="function" or type(Prompt.remove)~="function"
    or type(Prompt.exists)~="function" or type(Prompt.set_text)~="function" then Prompt=nil end
local GuardPrompt={}
GuardPrompt.__index=GuardPrompt
local RANGE=5
local ZERO=string.rep("\0",16)
local function read(n,s,...)
    local ok,a,b,c=pcall(vise.native.call,n,s,...)
    if ok then return a,b,c end
end
local function alive(h)
    return type(h)=="string" and #h==16 and h~=ZERO and vise.native.handle_valid(h)
        and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
        and read("PED::IS_PED_DEAD_OR_DYING","h,b->b",h,true)==false
end
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1000000
end
local function position(h)
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function eligible(ctx,owner)
    if not ctx or ctx.state~="active" or ctx.cancelled or ctx.ending or ctx.diagnostic
        or not ctx.service or ctx.service.id~="bodyguard" or ctx.owner~=owner
        or (ctx.mode~="follow" and ctx.mode~="hold") or not owner or ctx.ped==owner
        or not alive(ctx.ped) or not alive(owner) then return false end
    local ped=ctx.ped
    local out=buffer.create(16)
    -- Documented interaction focus native: player index, aligned output
    -- entity handle (16 bytes), false, false. No free-aim/nearest-ped fallback.
    if read("0x3CD0DB1EC11E0857","i32,buf,b,b->b",0,out,false,false)~=true
        or buffer.readstring(out,0,16)~=ped then return false end
    if read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",owner,false,false,false)~=false
        or read("PED::IS_PED_IN_ANY_VEHICLE","h,b,b,b->b",ped,false,false,false)~=false then return false end
    local a,b=position(owner),position(ped)
    return a~=nil and b~=nil and (a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2<=RANGE^2
        and Location.together(owner,ped,a,b)
end
local function label(mode) return mode=="hold" and "Follow me" or "Stay here" end
function GuardPrompt.new()
    return setmetatable({retry=0,cooldown=0},GuardPrompt)
end
function GuardPrompt:clear()
    self.ped=nil
    self.mode=nil
    if not self.id then return true end
    -- If removal fails, keep the owned ID for another attempt, and never
    -- create a second prompt or dispatch a command from this stale ID.
    local ok,removed=pcall(Prompt.remove,self.id)
    if ok and removed==true then self.id=nil;return true end
    return false
end
function GuardPrompt:tick(ctx,owner,dt)
    self.retry=math.max(0,self.retry-dt)
    self.cooldown=math.max(0,self.cooldown-dt)
    if not Prompt or not eligible(ctx,owner) then self:clear();return nil end
    if self.id then
        local ok,exists=pcall(Prompt.exists,self.id)
        if self.ped~=ctx.ped or not ok or exists~=true then
            if not self:clear() then return nil end
        end
    end
    if not self.id then
        if self.retry>0 then return nil end
        local ok,id,why=pcall(Prompt.on,ctx.ped,label(ctx.mode),0,0,1)
        if not ok or type(id)~="number" or id==0 then
            self.retry=1;return nil
        end
        self.id=id
        -- Upstream can return an ID even when assigning its words failed.
        -- Never accept a command from an unlabeled interaction.
        if why~=nil then self:clear();self.retry=1;return nil end
        self.ped=ctx.ped
        self.mode=ctx.mode
        -- Consume any initial/stale completion rather than toggle on creation.
        pcall(Prompt.pressed,id)
        return nil
    end
    if self.mode~=ctx.mode then
        local ok,changed=pcall(Prompt.set_text,self.id,label(ctx.mode))
        if not ok or changed~=true then self:clear();self.retry=1;return nil end
        self.mode=ctx.mode
        -- Never apply an event from the previous wording to the new mode.
        pcall(Prompt.pressed,self.id)
        return nil
    end
    local ok,pressed=pcall(Prompt.pressed,self.id)
    if ok and pressed==true and self.cooldown<=0 then
        self.cooldown=.5
        return ctx.mode=="hold" and "follow" or "hold"
    end
    return nil
end
return GuardPrompt
