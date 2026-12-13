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

await run("Backup replaces one confirmed loss in original sector",`
local owner,dead,survivor,fresh=string.rep("p",16),string.rep("d",16),string.rep("s",16),string.rep("f",16)
local known={[owner]=true,[dead]=true,[survivor]=true,[fresh]=true}
local released,queued={},nil
local point={x=100,y=200,z=30}
local freshPosition=point
local walkGoal=nil
local vise={native={handle_valid=function(h)return type(h)=="string" and #h==16 end,
    call=function(n,s,a,b,c,d)
        if n=="ENTITY::DOES_ENTITY_EXIST" then return known[a]==true end
        if n=="PED::IS_PED_DEAD_OR_DYING" then return a==dead end
        if n=="ENTITY::GET_ENTITY_COORDS" then
            local q=a==fresh and freshPosition or point
            return q.x,q.y,q.z
        end
        if n=="TASK::TASK_GO_TO_COORD_ANY_MEANS" then walkGoal={x=b,y=c,z=d};return end
        if n=="PATH::_FIND_CLOSEST_NAVMESH_POINT" then return a,b,c end
        if n=="PED::GET_CLOSEST_PED" then return false end
        if n=="WEAPON::GET_BEST_PED_WEAPON" then return 0x5875B5DC end
        if n=="WEAPON::IS_WEAPON_VALID" or n=="WEAPON::HAS_PED_GOT_WEAPON" then return true end
    end}}
local cast={release=function(_,h)released[h]=true end,
    spawn_async=function(_,opts,cb)
        queued=cb
        freshPosition={x=opts.x,y=opts.y,z=opts.z}
        assert((opts.x-100)^2+(opts.y-200)^2>=32^2,"replacement starts outside immediate area")
    end,
    tick=function()if queued then local cb=queued;queued=nil;cb(fresh,nil)end end}
local noop=function()end
local mods={npc_director={give_loadout=function()return true end,LOADOUTS={POLICE_OFFICER=1},clear_tasks=noop},
    world_nav={},vcser_vehicle_spawn={clear_at=function()return true end},
    vcser_protection={align=function()return true end,poll=function()return false end,restore=noop}}
local function require(k)return assert(mods[k],k)end
mods.vcser_location=(function() ${mod("location")} end)()
local loc=mods.vcser_location
loc.of=function()return 0 end;loc.at=function()return 0 end
mods.vcser_road=(function() ${mod("road")} end)()
${fs.existsSync("scripts/lib/vcser_arrival.luau")?"mods.vcser_arrival=(function()"+mod("arrival")+" end)()":""}
mods.vcser_actor=(function() ${mod("actor")} end)()
mods.vcser_ai_policy=(function() ${mod("ai_policy")} end)()
mods.vcser_ai_runtime=(function() ${mod("ai_runtime")} end)()
local Backup=(function() ${mod("backup_ai")} end)()
local ctx={owner=owner,cast=cast,center=point,radius=60,team_size=4,armed=true,scan_timer=0,alliances={},
    posts={point,{x=120,y=200,z=30}},models={"0x0000000000000001"},
    members={{ped=dead,index=1,post=point,command=99},{ped=survivor,index=2,post=point,command=99}}}
Backup.tick(ctx,.1)
assert(ctx.loss_index==1 and ctx.team_alive==1)
known[dead]=false
assert(Backup.replace_begin(ctx,1),"confirmed death must survive later streaming loss")
assert(#ctx.members==1 and ctx.members[1].ped==survivor)
assert(not Backup.replace_step(ctx,.5))
assert(ctx.pending and not ctx.replacement_member)
local ok,why=Backup.replace_step(ctx,.5)
assert(not ok and not why and walkGoal and walkGoal.x==100 and walkGoal.y==200,"replacement must walk before ready")
freshPosition=point
ok,why=Backup.replace_step(ctx,.5)
assert(ok and not why)
assert(ctx.center==point and #ctx.members==2 and ctx.members[1].ped==survivor)
assert(ctx.members[2].ped==fresh and ctx.members[2].index==1 and ctx.members[2].post==point)
assert(not released[survivor])
`)
