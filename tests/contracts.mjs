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
