-- Required VISE ASI protocol. No native calls or arbitrary memory access here.
local Bridge={}
Bridge.__index=Bridge
local function hex(s)
    if type(s)~="string" or #s~=16 or s==string.rep("\0",16) then return nil end
    local out={}
    for i=1,16 do out[i]=string.format("%02x",string.byte(s,i)) end
    return table.concat(out)
end
local function integer(x,lo,hi)
    return type(x)=="number" and x%1==0 and x>=lo and x<=hi
end
function Bridge.new(events,nonce)
    local self=setmetatable({events=events,nonce=nonce or string.format("%08x%08x%08x",math.random(0,2147483647),math.random(0,2147483647),math.random(0,2147483647)),
        now=0,nextHello=0,nextId=0,pending={},tokens={}},Bridge)
    if type(events)~="table" or type(events.on)~="function" or type(events.emit)~="function" then return self end
    local function on(name,fn)
        local ok,token=pcall(events.on,name,fn)
        if ok and token~=nil then table.insert(self.tokens,token) end
    end
    on("vcser:hello_reply",function(payload)
        if type(payload)~="string" then return end
        local n,status=string.match(payload,"^2|(%x+)|(%a+)$")
        if n==self.nonce then self.lastHello=status=="ok" and self.now or nil end
    end)
    on("vcser:profile_reply",function(payload)
        if type(payload)~="string" or #payload>256 then return end
        local n,i,status,m,h,a=string.match(payload,"^2|(%x+)|(%d+)|(%a+)|(%d+)|(%d+)|([01])$")
        local id=tonumber(i)
        local req=id and self.pending[id]
        if n~=self.nonce or not req or req.result or self.now-req.at>2 then return end
        local max,hp=tonumber(m),tonumber(h)
        if status=="ok" and integer(max,1,10000) and integer(hp,1,max) then
            req.result={ok=true,max=max,hp=hp,armor=a=="1"}
        elseif status=="refused" or status=="unsupported" or status=="uncertain" then
            req.result={ok=false,reason="Native profile "..status}
        end
    end)
    return self
end
function Bridge:emit(name,payload)
    if self.closed or #self.tokens~=2 then return false end
    return pcall(self.events.emit,name,payload)
end
function Bridge:tick(dt)
    self.now+=math.clamp(tonumber(dt) or 0,0,60)
    if self.now>=self.nextHello then
        self.nextHello=self.now+1
        self:emit("vcser:hello","2|"..self.nonce)
    end
end
function Bridge:ready()
    return not self.closed and self.lastHello~=nil and self.now-self.lastHello<=3
end
function Bridge:prepare(ped,model,max,hp,package)
    if not self:ready() then return nil,"ASI unavailable" end
    local handle=hex(ped)
    local key=type(model)=="string" and string.match(model,"^0[xX](%x+)$")
    if not handle or not key or #key~=16 or not integer(max,1,10000) or not integer(hp,1,max)
        or not ({standard=true,professional=true,tactical=true,backup=true})[package] then return nil,"Invalid actor profile" end
    local count=0;for _ in pairs(self.pending) do count+=1 end
    if count>=8 or self.nextId>=1000000000 then return nil,"Native profile queue full" end
    self.nextId+=1
    local id=self.nextId
    self.pending[id]={at=self.now}
    if not self:emit("vcser:profile",table.concat({"2",self.nonce,tostring(id),handle,string.lower(key),tostring(max),tostring(hp),package},"|")) then
        self.pending[id]=nil
        return nil,"Native profile dispatch failed"
    end
    return id
end
function Bridge:cancel(id)
    if not id or not self.pending[id] then return end
    self.pending[id]=nil
    self:emit("vcser:cancel","2|"..self.nonce.."|"..tostring(id))
end
function Bridge:poll(id)
    local req=self.pending[id]
    if not req then return nil end
    if req.result then
        self.pending[id]=nil
        if req.result.ok then return true,req.result end
        return false,req.result.reason
    end
    if self.now-req.at>2 then self:cancel(id);return false,"Native profile timeout" end
    return nil
end
function Bridge:close()
    for id in pairs(self.pending) do self:cancel(id) end
    self.closed=true
    self.lastHello=nil
    if self.events and type(self.events.off)=="function" then
        for _,token in ipairs(self.tokens) do pcall(self.events.off,token) end
    end
    self.tokens={}
end
return Bridge
