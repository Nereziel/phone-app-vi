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
callbacks["vcser:hello_reply"]("2|deadbeef|ok")
assert(not b:ready(),"stale session")
callbacks["vcser:hello_reply"]("1|1234abcd|ok")
assert(not b:ready(),"old ASI must not activate new orders")
callbacks["vcser:hello_reply"]("2|1234abcd|ok")
assert(b:ready())
local p=string.rep(string.char(1),16)
local id=assert(b:prepare(p,"0x1234567890ABCDEF",200,100,"professional"))
assert(sent[#sent][1]=="vcser:profile")
assert(sent[#sent][2]=="2|1234abcd|1|01010101010101010101010101010101|1234567890abcdef|200|100|professional")
assert(b:poll(id)==nil)
callbacks["vcser:profile_reply"]("2|deadbeef|1|ok|300|150|1")
assert(b:poll(id)==nil)
callbacks["vcser:profile_reply"]("2|1234abcd|1|ok|300|150|1")
local ok,r=b:poll(id)
assert(ok and r.max==300 and r.hp==150 and r.armor)
callbacks["vcser:profile_reply"]("2|1234abcd|1|ok|300|150|1")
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
local b={}
assert(Runtime.buddy_follow(b,4,.2,true,false),"close linked guard leaves movement to engine")
assert(Runtime.buddy_follow(b,12,.2,true,false))
assert(Runtime.buddy_follow(b,11,.5,true,false),"native progress resets timeout")
assert(Runtime.buddy_follow(b,11,.7,true,false))
assert(not Runtime.buddy_follow(b,11,.8,true,false),"stalled companion requests fallback")
assert(not Runtime.buddy_follow(b,8,.2,true,false),"fallback stays active until close")
assert(Runtime.buddy_follow(b,5,.2,true,false),"handoff on recovery")
assert(not Runtime.buddy_follow(b,5,.2,true,true),"panic requires recovery even nearby")
assert(not Runtime.buddy_follow(b,5,.2,false,false),"lost link uses scripted movement")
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
        assert((opts.x-100)^2+(opts.y-200)^2>=50^2,"replacement starts outside immediate area")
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
${fs.existsSync("scripts/lib/vcser_driving.luau")?"mods.vcser_driving=(function()"+mod("driving")+" end)()":""}
${fs.existsSync("scripts/lib/vcser_arrival.luau")?"mods.vcser_arrival=(function()"+mod("arrival")+" end)()":""}
mods.vcser_actor=(function() ${mod("actor")} end)()
mods.vcser_ai_policy=(function() ${mod("ai_policy")} end)()
mods.vcser_ai_runtime=(function() ${mod("ai_runtime")} end)()
${fs.existsSync("scripts/lib/vcser_team_transport.luau")?"mods.vcser_team_transport=(function()"+mod("team_transport")+" end)()":""}
mods.vcser_cleanup=(function() ${mod("cleanup")} end)()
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

await run("Backup drives four members to an indoor order before readiness",`
local function scenario(capacity,occupied,cancel,death,blocked)
    local owner,car=string.rep("p",16),string.rep("v",16)
    local zero=string.rep(string.char(0),16)
    local center={x=100,y=200,z=30}
    local coords={[owner]=center}
    local seated,seatFor={},{}
    local carModel,carSpeed,carGoal=nil,0,nil
    local engineHealth=1
    local requests,spawns,drives,exits,releases=0,0,0,0,0
    local slowed=false
    local pending,queued,walks=nil,nil,{}
    local walkCount={}
    local function interior(p)
        if not p then return nil end
        return (p.x-100)^2+(p.y-200)^2<23^2 and 12 or 0
    end
    local function pos(h) return seated[seatFor[h] or -9]==h and coords[car] or coords[h] end
    local function distance(a,b)return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)end
    local vise={native={handle_valid=function(h)return type(h)=="string" and #h==16 and h~=zero end,
        call=function(n,s,a,b,c,d,e,f,g,h,i,...)
            if n=="ENTITY::DOES_ENTITY_EXIST" then return coords[a]~=nil end
            if n=="PED::IS_PED_DEAD_OR_DYING" then return false end
            if n=="ENTITY::GET_ENTITY_COORDS" then local q=pos(a);return q.x,q.y,q.z end
            if n=="ENTITY::GET_ENTITY_MODEL" then return a==car and carModel or "0x0000000000000001" end
            if n=="ENTITY::GET_ENTITY_SPEED" then return carSpeed end
            if n=="VEHICLE::GET_VEHICLE_ENGINE_HEALTH" then assert(a==car and s=="h->f32");return engineHealth end
            if n=="VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED" then assert(a==car and s=="h->f32");return 48 end
            if n=="INTERIOR::GET_INTERIOR_FROM_ENTITY" then return interior(pos(a)) end
            if n=="INTERIOR::GET_INTERIOR_AT_COORDS" then return interior({x=a,y=b,z=c}) end
            if n=="PATH::_FIND_CLOSEST_NAVMESH_POINT" then return a,b,c end
            if n=="PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING" then
                buffer.writef32(d,0,a);buffer.writef32(d,4,b);buffer.writef32(d,8,c);buffer.writef32(e,0,0);return true
            end
            if n=="PED::GET_CLOSEST_PED" then return false end
            if n=="STREAMING::IS_MODEL_A_PED" or n=="STREAMING::IS_MODEL_A_VEHICLE" or n=="STREAMING::HAS_MODEL_LOADED" then return true end
            if n=="VISE::_CREATE_VEHICLE" then
                requests+=1;carModel=a;pending={x=b,y=c,z=d}
                assert(distance(pending,center)>=50 and distance(pending,center)<=150 and interior(pending)==0,"distant outdoor vehicle")
                return 1
            end
            if n=="VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS" then return capacity end
            if n=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return seated[b]==nil and not (occupied and b==1) end
            if n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" then return seated[b] or zero end
            if n=="PED::SET_PED_INTO_VEHICLE" then
                assert(b==car and carSpeed<.8 and seated[c]==nil and not (occupied and c==1),"seat safety")
                seated[c]=a;seatFor[a]=c;return
            end
            if n=="PED::IS_PED_IN_ANY_VEHICLE" then return seatFor[a]~=nil end
            if n=="PED::GET_VEHICLE_PED_IS_USING" then return seatFor[a]~=nil and car or zero end
            if n=="TASK::TASK_VEHICLE_DRIVE_TO_COORD" then
                assert(a==seated[-1] and b==car and seated[0] and seated[1] and seated[2],"all four seated before driving")
                local dgoal=distance({x=c,y=d,z=e},coords[car])
                if dgoal>28 then assert(f==48,"request actual SUV estimated maximum speed")
                else assert(f==9,"slow approach before parking");slowed=true end
                assert(i==0x180083,"response stops for cars, pedestrians and lights, allows shortcuts and lane changes")
                drives+=1;carGoal={x=c,y=d,z=e};assert(interior(carGoal)==0 and distance(carGoal,coords[car])>=12,"drive to distinct outdoor destination")
                carSpeed=blocked=="drive" and 0 or 8;return
            end
            if n=="TASK::TASK_VEHICLE_TEMP_ACTION" then carSpeed=0;return end
            if n=="TASK::TASK_LEAVE_ANY_VEHICLE" then
                assert(carSpeed<.8 and seatFor[a]~=nil,"only exit stopped car")
                local seat=seatFor[a];seatFor[a]=nil;seated[seat]=nil;coords[a]=coords[car];exits+=1;return
            end
            if n=="TASK::TASK_GO_TO_COORD_ANY_MEANS" then
                assert(not seatFor[a] and exits==4,"no walking until team exits")
                walks[a]={x=b,y=c,z=d};walkCount[a]=(walkCount[a] or 0)+1
                if blocked=="reject" then error("rejected walk") end
                return
            end
            if n=="ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED" then releases+=1;return end
            if n=="WEAPON::GET_BEST_PED_WEAPON" then return 0x5875B5DC end
            if n=="WEAPON::IS_WEAPON_VALID" or n=="WEAPON::HAS_PED_GOT_WEAPON" then return true end
        end},log=function()end}
    local cast={spawn_async=function(_,opts,cb)
        assert(coords[car] and requests==1,"vehicle exists before personnel")
        spawns+=1
        local ped=string.rep(string.char(64+spawns),16)
        coords[ped]={x=opts.x,y=opts.y,z=opts.z}
        assert(interior(coords[ped])==0 and distance(coords[ped],coords[car])<=9 and distance(coords[ped],center)>=50,"spawn beside distant vehicle")
        queued={cb=cb,ped=ped}
    end,tick=function()
        if queued then local q=queued;queued=nil;q.cb(q.ped,nil) end
    end, peds=function()local list={} for p in pairs(coords)do if p~=owner and p~=car then table.insert(list,p)end end return list end,
    cleanup=function()end}
    local noop=function()end
    local mods={npc_director={Director={new=function()return cast end},resolve_model_hash=function()return "0x0000000000000001" end,give_loadout=function()return true end,LOADOUTS={POLICE_OFFICER=1},clear_tasks=noop},
        world_nav={add_radius_blip=function()return 1 end,remove_blip=noop},vcser_nearby={
            available=function()return true end,valid=function(h)return type(h)=="string" and #h==16 and h~=zero end,
            copy=function()return coords[car] and {car} or {},false end},
        vcser_protection={align=function()return true end,poll=function()return false end,restore=noop}}
    local function require(k)return assert(mods[k],k)end
    ${["location","vehicle_spawn","road","arrival","actor","ai_policy","ai_runtime","driving","team_transport","cleanup"].map(n=>fs.existsSync("scripts/lib/vcser_"+n+".luau")?"mods.vcser_"+n+"=(function()"+mod(n)+" end)()":"").join("\n")}
    local Backup=(function() ${mod("backup_ai")} end)()
    local ctx={owner=owner,transport="60 m"}
    Backup.begin(ctx,{})
    assert(not ctx.failure and ctx.zone_interior==12)
    local function step(dt)return Backup.dispatch(ctx,dt or .5) end
    local ok,why=step()
    assert(not ok and not why and requests==1 and spawns==0,"vehicle must be requested first")
    if cancel then Backup.cancel(ctx);ok,why=step();assert(not ok and not why,"accepted create must drain") end
    coords[car]=pending
    for i=1,16 do
        ok,why=step()
        if why or drives>0 then break end
        assert(not ok,"not ready before vehicle trip")
    end
    if cancel then assert(why and spawns==0 and drives==0);Backup.stop(ctx);assert(releases==1);return end
    if capacity<3 or occupied then assert(why and spawns==0 and drives==0,"reject unsuitable vehicle");Backup.stop(ctx);assert(releases==1);return end
    assert(not why and drives==1 and spawns==4 and not ok,"four members drive together")
    ok,why=step();assert(not ok and not why and exits==0,"no exit during travel")
    if death then
        ctx.cancelled=true
        assert(not Backup.drain(ctx,.5) and carSpeed==0 and exits==0,"stop moving SUV before exiting")
        for i=1,5 do if Backup.drain(ctx,.5) then break end end
        assert(exits==4 and not next(walks),"owner loss cancels patrol arrival")
        Backup.stop(ctx)
        assert(releases==1 and drives==1,"one release and no resumed drive")
        return
    end
    if blocked=="engine" then
        engineHealth=0
        for i=1,40 do
            ok,why=step()
            assert(not ok,"damaged SUV cannot activate")
            if why then break end
        end
        assert(why=="Backup SUV disabled" and drives==1 and exits==4 and not next(walks),"failed motor must stop and exit all members before dispatch fails")
        Backup.stop(ctx);assert(releases==1);return
    end
    if blocked=="drive" then
        for i=1,62 do
            ok,why=step()
            assert(not ok,"stalled SUV cannot activate")
            if why then break end
        end
        assert(why=="Backup route blocked" and drives==3 and spawns==4 and not next(walks),"bounded drive retries; no pedestrian substitute")
        Backup.stop(ctx);assert(releases==1);return
    end
    local initial=coords[car]
    local distanceLeft=distance(initial,carGoal)
    local f=20/distanceLeft
    coords[car]={x=carGoal.x+(initial.x-carGoal.x)*f,y=carGoal.y+(initial.y-carGoal.y)*f,z=carGoal.z+(initial.z-carGoal.z)*f}
    ok,why=step();assert(not ok and not why and slowed,"decelerate before parking")
    coords[car]=carGoal
    for i=1,10 do
        ok,why=step()
        if blocked=="reject" and why then
            assert(not ok and why=="Backup approach unavailable","rejected task must fail without retries")
            Backup.stop(ctx);assert(releases==1);return
        end
        assert(not ok and not why,"no activation before patrol arrival")
        if next(walks) then break end
    end
    assert(exits==4 and releases==1 and next(walks),"park, exit, release, walk")
    if blocked=="walk" then
        for i=1,38 do
            ok,why=step()
            assert(not ok,"stalled squad cannot activate")
            if why then break end
        end
        assert(why=="Backup member approach blocked" and requests==1 and spawns==4,"bounded failure without spawning again")
        for p,count in pairs(walkCount) do assert(count==3,"initial movement plus two retries") end
        Backup.stop(ctx);assert(releases==1);return
    end
    for p,q in pairs(walks) do coords[p]=q end
    -- Give every member a chance to receive the first walk task.
    for i=1,4 do
        ok,why=step()
        if ok then break end
        for p,q in pairs(walks) do coords[p]=q end
    end
    assert(ok and not why and ctx.team_ready==4,"only ready at all four indoor posts")
    assert(requests==1 and drives>=1 and exits==4 and releases==1)
end
scenario(3,false,false)
scenario(2,false,false)
scenario(3,true,false)
scenario(3,false,true)
scenario(3,false,false,true)
scenario(3,false,false,false,"engine")
scenario(3,false,false,false,"drive")
scenario(3,false,false,false,"walk")
scenario(3,false,false,false,"reject")
`)

await run("Owner loss drains accepted work without activation or replacement",`
local Contract=(function()
${mod("contract")}
end)()
local function require(k)assert(k=="vcser_contract");return Contract end
local Manager=(function()
${mod("service_manager")}
end)()
local owner="customer"
local live=owner
local paid,stopped,cleared,drained,dispatched,ticked,started=0,0,0,0,0,0,0
local function noop()end
local manager=Manager.new({
    player=function()return live end,bridge={ready=function()return true end},
    payments={can_charge=function()return true,10000 end,charge=function()paid+=1;return true,10000 end},
    markers={clear=function()cleared+=1 end},notice=noop,log=noop,on_balance=noop,on_open=noop,on_finish=noop})
local service={id="bodyguard",label="Bodyguard",begin=function()started+=1 end,
    dispatch=function()dispatched+=1;return true end,
    tick=function()ticked+=1;return "Bodyguard lost","confirmed_dead" end,
    stop=function()stopped+=1 end,
    drain=function(ctx,dt)
        assert(ctx.cancelled,"abort must prohibit new requests")
        drained+=1;return drained>=2
    end}
local ctx=assert(manager:request(service,{price=200,duration=600}))
live=nil
manager:advance(ctx,.5)
assert(ctx.state=="ending" and drained==1 and cleared>=1 and paid==0 and dispatched==0,"death must drain accepted work")
live="respawned"
assert(not manager:request({id="backup",label="Backup",begin=noop},{price=800,duration=600}),"cleanup retains lease across respawn")
manager:advance(ctx,.5)
assert(ctx.state=="ended" and stopped==1 and not manager.orders.bodyguard and paid==0 and dispatched==0)
live=owner
local active=assert(manager:request(service,{price=200,duration=600}))
manager:advance(active,.5)
assert(active.state=="active" and paid==1)
live=nil
manager:advance(active,.5)
assert(ticked==0 and paid==1 and started==2,"no replacement after death")
manager:advance(active,.5)
assert(not manager.orders.bodyguard and stopped==2)
`)
await run("Cleanup never submits an unaccepted pedestrian spawn",`
local released={}
local NPC={release_model=function(model)table.insert(released,model)end}
local function require(k)assert(k=="npc_director");return NPC end
local Cleanup=(function()
${fs.existsSync("scripts/lib/vcser_cleanup.luau")?mod("cleanup"):"return {}"}
end)()
local advanced=0
local cast={_pending={{stage="request_model",hash64="not submitted"},{stage="wait_ped",hash64="submitted"}}}
function cast:pending_count()return #self._pending end
function cast:tick(dt)
    assert(#self._pending==1 and self._pending[1].stage=="wait_ped")
    advanced+=1
    if advanced==2 then self._pending={} end
end
assert(type(Cleanup.drain_cast)=="function","missing pending spawn cleanup")
assert(not Cleanup.drain_cast(cast,.5))
assert(#released==1 and released[1]=="not submitted" and advanced==1)
assert(Cleanup.drain_cast(cast,.5) and advanced==2)
assert(Cleanup.drain_cast(cast,.5) and advanced==2)
`)

await run("Contextual bodyguard world prompt",`
local owner,ped,other=string.rep("p",16),string.rep("g",16),string.rep("x",16)
local focus=ped
local dist,alive,vehicle,sameFloor,available=2,true,false,true,true
local display=nil
local creates,removes,presses=0,0,0
local pressed,removeFail,unlabeled,lost=false,false,false,false
local api={
    on=function(h,label)assert(h==ped);creates+=1;display=label;lost=false;return creates,unlabeled and "no text" or nil end,
    exists=function()return display~=nil and not lost end,
    set_text=function(id,label)assert(id==creates);display=label;return true end,
    pressed=function()presses+=1;local p=pressed;pressed=false;return p end,
    remove=function(id)assert(id==creates);if removeFail then return false end;removes+=1;display=nil;return true end,
}
local modules={prompt_helpers=api,vcser_location={together=function()return sameFloor end}}
local function require(k)return assert(modules[k],k)end
local vise={native={handle_valid=function()return true end,call=function(n,s,a,b,c,d)
    if n=="ENTITY::DOES_ENTITY_EXIST" then return alive or a~=ped end
    if n=="PED::IS_PED_DEAD_OR_DYING" then return not alive and a==ped end
    if n=="ENTITY::GET_ENTITY_COORDS" then return a==owner and 100 or 100+dist,200,30 end
    if n=="PED::IS_PED_IN_ANY_VEHICLE" then return vehicle end
    if n=="0x3CD0DB1EC11E0857" then
        assert(s=="i32,buf,b,b->b" and a==0 and c==false and d==false)
        if not available then error("unsupported native") end
        if focus then buffer.writestring(b,0,focus);return true end
        return false
    end
    error(n)
end}}
local Prompt=(function()
${mod("guard_prompt")}
end)()
local p=Prompt.new()
local ctx={owner=owner,ped=ped,state="dispatch",service={id="bodyguard"},mode="follow"}
local function tick(dt) return p:tick(ctx,owner,dt or .5) end
assert(not tick() and creates==0,"no dispatch command")
ctx.state="active";focus=other;assert(not tick() and creates==0)
focus=ped;dist=6;assert(not tick() and creates==0)
dist=5;sameFloor=false;assert(not tick() and creates==0)
sameFloor=true;vehicle=true;assert(not tick() and creates==0)
vehicle=false;available=false;assert(not tick() and creates==0)
available=true;pressed=true
assert(not tick() and display=="Stay here" and creates==1,"ignore initial completion")
pressed=true;assert(tick()=="hold")
ctx.mode="hold";pressed=true
assert(not tick() and display=="Follow me" and creates==1,"ignore previous text completion")
pressed=true;assert(tick()=="follow")
ctx.mode="follow";assert(not tick() and display=="Stay here")
focus=nil;pressed=true;removeFail=true
assert(not tick() and p.id==1,"retain failed removal without command")
focus=ped;assert(not tick() and creates==1,"no duplicate after failed removal")
removeFail=false;assert(not tick() and creates==2 and display=="Stay here")
lost=true;assert(not tick() and creates==3,"recover dropped prompt")
ctx.state="replacing";assert(not tick() and not p.id and not display)
ctx.state="active";unlabeled=true
assert(not tick() and not display and not p.id,"no unlabeled command")
unlabeled=false;tick(1);assert(display=="Stay here")
alive=false;assert(not tick() and not display)
alive=true;tick(1);assert(display)
assert(p:clear() and not display)
`)

await run("Arrival watchdog bounds retries without restarting moving NPCs",`
local Runtime=(function()
${mod("ai_runtime")}
end)()
local a={}
local p={x=100,y=200,z=30}
local function step(dt,q,kind,idle,minimum)return Runtime.arrival_watch(a,kind or "walk",q or p,dt,idle or 6,minimum or .7)end
assert(step(0)=="start")
for i=1,5 do assert(not step(1),"no premature restart") end
assert(step(1)=="retry")
for i=1,5 do assert(not step(1)) end
assert(step(1)=="retry")
for i=1,5 do assert(not step(1)) end
assert(step(1)=="failed" and step(1)=="failed")
Runtime.reset_arrival(a)
assert(step(0)=="start")
for i=1,20 do assert(not step(1,{x=100-i,y=200,z=30}),"moving detour is not a stall") end
assert(step(1,p,"board")=="start","new movement phase has independent budget")
Runtime.reset_arrival(a)
assert(step(0,p,"drive",10,1.5)=="start")
assert(not step(9,p,"drive",10,1.5))
assert(step(1,p,"drive",10,1.5)=="retry")
`)

await run("Dense protection scan reuses read-only observations",`
local owner,guard=string.rep("p",16),string.rep("g",16)
local members,ambient={},{}
for i=1,4 do members[i]={ped=string.rep(string.char(64+i),16)} end
for i=1,32 do ambient[i]=string.rep(string.char(i),16) end
local attacker=ambient[32]
local calls={}
local focus=nil
local vise={native={handle_valid=function()return true end,call=function(n,s,a,b)
    calls[n]=(calls[n] or 0)+1
    if n=="ENTITY::DOES_ENTITY_EXIST" then return true end
    if n=="PED::IS_PED_DEAD_OR_DYING" or n=="PED::IS_PED_A_PLAYER" or n=="PED::IS_PED_GROUP_MEMBER" then return false end
    if n=="ENTITY::GET_ENTITY_COORDS" then return a==owner and 100 or 112,200,30 end
    if n=="INTERIOR::GET_INTERIOR_FROM_ENTITY" then return 0 end
    if n=="PED::GET_MELEE_TARGET_FOR_PED" then return a==attacker and focus or nil end
    if n=="PED::IS_PED_IN_COMBAT" then return a==attacker and b==owner end
    if n=="PED::GET_RELATIONSHIP_BETWEEN_PEDS" then return 3 end
    if n=="ENTITY::GET_ENTITY_HEALTH" then return 100 end
    if n=="PED::GET_CLOSEST_PED" then return false end
    if n=="ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED" then return false end
end},memory={},log=function()end}
local modules={npc_director={}}
local function require(k)return assert(modules[k],k)end
modules.vcser_location=(function()
${mod("location")}
end)()
modules.vcser_nearby=(function()
${mod("nearby")}
end)()
local near=modules.vcser_nearby
near.peds=function()return ambient,true end
local Protection=(function()
${mod("protection")}
end)()
local center={x=100,y=200,z=30}
local c={owner=owner,ped=guard,mode="follow",proactive=true,defend_wanted_police=false}
local b={owner=owner,center=center,radius=60,members=members,proactive=true,defend_wanted_police=false}
near.begin_tick()
assert(Protection.poll(c,0) and Protection.poll(b,0))
calls={}
local e=Protection.scan(c)
assert(#e==1 and e[1].ped==attacker and e[1].rank==1)
local firstMelee=calls["PED::GET_MELEE_TARGET_FOR_PED"]
local firstPos=calls["ENTITY::GET_ENTITY_COORDS"]
local firstProbes=calls["PED::GET_CLOSEST_PED"]
assert(firstMelee==32,"one melee query per candidate, not per victim")
local f=Protection.scan(b)
assert(#f==1 and f[1].ped==attacker and f[1].rank==1)
assert(calls["PED::GET_MELEE_TARGET_FOR_PED"]==firstMelee,"second order reuses candidate melee")
assert(calls["ENTITY::GET_ENTITY_COORDS"]<=firstPos+4,"reuse candidate and customer positions")
assert(calls["PED::GET_CLOSEST_PED"]<=firstProbes+4*5,"reuse identical owner probes")
print("Dense mock: "..firstMelee.." candidate melee reads across both protection orders; "..calls["PED::GET_CLOSEST_PED"].." closest-ped probes total")
assert(Protection.pick(f,center,nil,{[attacker]=2},2)==nil,"responder cap unchanged")
near.begin_tick();calls={};focus=guard
Protection.poll(c,.5)
calls={}
local fresh=Protection.scan(c)
assert(#fresh==1 and fresh[1].ped==attacker and calls["PED::GET_MELEE_TARGET_FOR_PED"]==32,"next tick re-reads observations")
`)

await run("Native vehicle maximum and approach hysteresis",`
local result=48
local vise={native={call=function(n,s,h)
    assert(n=="VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED" and s=="h->f32" and h=="vehicle")
    if result=="error" then error("native unavailable") end
    return result
end}}
local Driving=(function()
${mod("driving")}
end)()
assert(Driving.maximum("vehicle",18)==48)
for _,v in ipairs({0,-1,math.huge,0/0,200,false,"error"}) do result=v;assert(Driving.maximum("vehicle",18)==18) end
result=nil;assert(Driving.maximum("vehicle",5)==5)
result=5;assert(Driving.maximum("vehicle",18)==5)
assert(Driving.target(48,0)==48 and Driving.target(48,1)==18 and Driving.target(48,2)==9)
assert(Driving.target(5,1)==5 and Driving.target(5,2)==5)
assert(Driving.approach(100,nil,false)==0 and Driving.approach(55,0,false)==1)
assert(Driving.approach(60,1,false)==1 and Driving.approach(64,1,false)==0)
assert(Driving.approach(28,1,false)==2 and Driving.approach(35,2,false)==2 and Driving.approach(37,2,false)==1)
assert(Driving.approach(50,nil,true)==0 and Driving.approach(28,0,true)==2 and Driving.approach(37,2,true)==0)
assert(Driving.flags("Relaxed")==0x83 and Driving.flags("Normal")==0x100083 and Driving.flags("Express")==0x180083 and Driving.flags("Response")==0x180083)
`)

await run("Exterior destination rejects invalid curb and indoor nodes",`
local desired={x=100,y=200,z=30}
local indoors=true
local badCurb=true
local roadUnavailable=false
local vise={native={call=function(n,s,a,b,c,d,e,f)
    if n=="PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING" then
        if roadUnavailable then return false end
        buffer.writef32(d,0,a);buffer.writef32(d,4,b);buffer.writef32(d,8,c);buffer.writef32(e,0,0);return true
    end
    if n=="PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING" then
        assert(d==0 and s=="v3,f32,buf,buf->b")
        buffer.writef32(e,0,a+(badCurb and 50 or 2));buffer.writef32(e,4,b);buffer.writef32(e,8,c);buffer.writef32(f,0,0);return true
    end
end}}
local mods={vcser_vehicle_spawn={},vcser_location={at=function(p)return indoors and (p.x-100)^2+(p.y-200)^2<10^2 and 12 or 0 end}}
local function require(k)return assert(mods[k],k)end
local Road=(function()
${mod("road")}
end)()
local q=assert(Road.destination(desired));assert(not q.roadside and mods.vcser_location.at(q)==0,"indoor waypoint uses exterior road; distant curb rejected")
indoors=false;badCurb=false;q=assert(Road.destination(desired));assert(q.x==102 and q.roadside)
roadUnavailable=true;assert(not Road.destination(desired),"unknown road never becomes verified destination")
`)

await run("Engine health samples are throttled and require valid confirmation",`
local hp,calls=1,0
local vise={native={call=function(n,s,v)
    assert(n=="VEHICLE::GET_VEHICLE_ENGINE_HEALTH" and s=="h->f32")
    calls+=1;if hp=="error" then error("unsupported") end;return hp
end}}
local D=(function()
${mod("driving")}
end)()
local c={}
assert(D.engine_health("vehicle")==1)
for _,v in ipairs({false,-1,2,math.huge,0/0,"error"}) do hp=v;assert(D.engine_health("vehicle")==nil) end
hp=1;calls=0
assert(not D.disabled(c,"vehicle",0))
for i=1,4 do assert(not D.disabled(c,"vehicle",.1)) end
assert(calls==1,"not every frame")
hp=0;assert(not D.disabled(c,"vehicle",.2),"single zero is not confirmed")
hp=false;assert(not D.disabled(c,"vehicle",.5),"unknown breaks confirmation")
hp=0;assert(not D.disabled(c,"vehicle",.5))
assert(D.disabled(c,"vehicle",.5),"two valid zero observations")
hp=1;assert(D.disabled(c,"vehicle",1),"same failed vehicle stays terminal")
assert(not D.disabled(c,"another",0),"new vehicle resets observation")
`)

await run("Four concurrent service contracts isolate failures and owner loss",`
local Contract=(function()
${mod("contract")}
end)()
local function require(k)assert(k=="vcser_contract");return Contract end
local Manager=(function()
${mod("service_manager")}
end)()
local owner,live="customer","customer"
local paid,logs,stops=0,{},{}
local function noop()end
local manager=Manager.new({player=function()return live end,bridge={ready=function()return true end},
 payments={can_charge=function()return true,10000 end,charge=function(price)paid+=price;return true,10000 end},
 markers={clear=noop},notice=noop,log=function(s)table.insert(logs,s)end,on_balance=noop,on_open=noop,on_finish=noop})
local all={}
for _,id in ipairs({"bodyguard","backup","chauffeur","medical"}) do
 local service={id=id,label=id,begin=function(c)c.ped=id;c.ai="drive" end,dispatch=function()return true end,
 tick=function(c)if c.fail then return "Engine disabled" end end,stop=function()stops[id]=(stops[id] or 0)+1 end,drain=function()return true end}
 local c=assert(manager:request(service,{price=100,duration=1800}));manager:advance(c,0);all[id]=c
end
assert(paid==400 and manager:is_friendly("medical"))
for i=1,2400 do for _,c in pairs(all) do manager:advance(c,.5) end end
assert(all.bodyguard.remaining==600 and all.chauffeur.remaining==600)
all.chauffeur.fail=true;manager:advance(all.chauffeur,.5)
assert(not manager.orders.chauffeur and manager.orders.bodyguard==all.bodyguard and manager.orders.medical==all.medical and stops.chauffeur==1)
local last=manager.last_results.chauffeur
assert(last.reason=="Engine disabled" and last.state=="active" and last.phase=="drive" and last.paid==100 and last.id==3)
assert(not manager:is_friendly("chauffeur") and manager:is_friendly("backup"))
assert(string.find(table.concat(logs," "), "Engine disabled",1,true))
live=nil;for _,c in pairs(all) do manager:advance(c,.5) end
assert(not next(manager.orders) and paid==400 and stops.bodyguard==1 and stops.backup==1 and stops.medical==1)
assert(manager.last_results.bodyguard.reason=="Service ended: customer unavailable" and manager.last_results.chauffeur.reason=="Engine disabled")
live=owner;for _,c in pairs(all) do manager:advance(c,.5) end
assert(not next(manager.orders) and paid==400,"old contracts never resume")
`)
