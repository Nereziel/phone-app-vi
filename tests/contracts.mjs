import fs from "node:fs"
import { LuauState } from "luau-web"
const state=await LuauState.createAsync()
const mod=n=>fs.readFileSync("scripts/lib/vcser_"+n+".luau","utf8")
const run=async (name,src)=>{await state.loadstring(src,name,true)();console.log(name+" OK")}
await run("Protection packages",`
local Order=(function()
${mod("order")}
end)()
local service={id="bodyguard",price=200,duration=600,flex_time=true,professional_price=300,tactical_price=400,tactical_available=true}
assert(Order.quote(service,1,1,1).price==200)
local q=assert(Order.quote(service,3,2,1))
assert(q.price==900 and q.duration==1800 and q.gear.armor and not q.gear.rifle)
assert(Order.quote(service,2,3,1).price==800)
service.tactical_available=false
assert(not Order.quote(service,1,3,1),"unavailable rifle package must not sell")
local b=assert(Order.quote({id="backup",price=800,duration=600,flex_time=true,transports={"40 m","60 m","90 m"}},3,1,3))
assert(b.price==2400 and b.transport=="90 m")
`)
await run("Contract recovery",`
local Contracts=(function()
${mod("contract")}
end)()
local c={remaining=600,paid_amount=200,state="active",replacements=1}
assert(Contracts.begin_replacement(c,"confirmed_dead"))
assert(c.state=="replacing" and c.replacements==0)
Contracts.advance(c,12)
assert(c.remaining==600 and c.paid_amount==200)
assert(Contracts.ready(c))
Contracts.advance(c,1)
assert(c.remaining==599)
assert(not Contracts.begin_replacement(c,"confirmed_dead"))
local missing={remaining=600,paid_amount=200,state="active",replacements=1}
assert(not Contracts.begin_replacement(missing,"missing"))
assert(missing.replacements==1)
`)
await run("Health hysteresis",`
local Policy=(function()
${mod("ai_policy")}
end)()
local actor={}
assert(not Policy.injured(actor,.8))
assert(Policy.injured(actor,.4))
assert(Policy.injured(actor,.5))
assert(not Policy.injured(actor,.55))
assert(not Policy.injured(actor,.5))
`)

await run("Native bridge correlation",`
local Bridge=(function()
${mod("native_bridge")}
end)()
local callbacks={}
local sent={}
local events={
    on=function(name,fn)callbacks[name]=fn;return name end,
    off=function(name)callbacks[name]=nil end,
    emit=function(name,payload)table.insert(sent,{name,payload})end
}
local b=Bridge.new(events,"1234abcd")
b:tick(.1)
assert(not b:ready(),"no plugin response")
callbacks["vcser:hello_reply"]("1|deadbeef|ok")
assert(not b:ready(),"stale session")
callbacks["vcser:hello_reply"]("1|1234abcd|ok")
assert(b:ready())
local p=string.rep(string.char(1),16)
local id=assert(b:prepare(p,"0x1234567890ABCDEF",200,100,"professional"))
assert(sent[#sent][1]=="vcser:profile")
assert(sent[#sent][2]=="1|1234abcd|1|01010101010101010101010101010101|1234567890abcdef|200|100|professional")
assert(b:poll(id)==nil)
callbacks["vcser:profile_reply"]("1|deadbeef|1|ok|300|150|1")
assert(b:poll(id)==nil)
callbacks["vcser:profile_reply"]("1|1234abcd|1|ok|300|150|1")
local ok,r=b:poll(id)
assert(ok and r.max==300 and r.hp==150 and r.armor)
callbacks["vcser:profile_reply"]("1|1234abcd|1|ok|300|150|1")
assert(not b:poll(id),"duplicate reply must not resurrect request")
local nextId=assert(b:prepare(p,"0x1234567890ABCDEF",200,100,"standard"))
b:tick(2.1)
local success,why=b:poll(nextId)
assert(success==false and why=="Native profile timeout")
assert(sent[#sent][1]=="vcser:cancel")
b:tick(3)
assert(not b:ready())
b:close()
assert(not next(callbacks))
`)

await run("Shared task scheduler",`
local Runtime=(function()
${mod("ai_runtime")}
end)()
local a={command=99}
local calls=0
local function issue() calls+=1;return true end
assert(Runtime.issue(a,"follow",3,issue,"task","command"))
for i=1,10 do a.command+=.15;assert(Runtime.issue(a,"follow",3,issue,"task","command")) end
assert(calls==1,"unchanged intent must not spam")
assert(Runtime.issue(a,"defend",2,issue,"task","command") and calls==2)
a.command=99
assert(not Runtime.issue(a,"defend",2,function()calls+=1;return false end,"task","command"))
a.command=.1
assert(not Runtime.issue(a,"defend",2,issue,"task","command") and calls==3)
a.command=.9
assert(Runtime.issue(a,"defend",2,issue,"task","command") and calls==4)
`)
