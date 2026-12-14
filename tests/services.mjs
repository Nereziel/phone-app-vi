// Run with Node and luau-web installed. No game files required.
import fs from "node:fs"
import { LuauState } from "luau-web"
const state = await LuauState.createAsync()
const read = f => fs.readFileSync(f,"utf8")
const mod = name => read("scripts/lib/vcser_"+name+".luau")
for (const name of fs.readdirSync("scripts/lib")) state.loadstring(read("scripts/lib/"+name),name,true)
state.loadstring(read("scripts/vice_services.luau"),"main",true)
const test = state.loadstring(`
local owner=string.rep("p",16)
local guard=string.rep("g",16)
local function building(x,y,z)
    return (x-100)^2+(y-200)^2<23^2 and 12 or 0
end
local interior,point,offset=12,building,0
local guardInterior,blocked,roadOffset=nil,false,0
local spawned,vehicles,added,removed=nil,0,0,0
local vehiclePoint
local function call(name,sig,x,y,z,v,h)
    if name=="INTERIOR::GET_INTERIOR_FROM_ENTITY" then return x==guard and guardInterior or interior end
    if name=="PED::GET_CLOSEST_PED" then return blocked end
    if name=="INTERIOR::GET_INTERIOR_AT_COORDS" then return type(point)=="function" and point(x,y,z) or point end
    if name=="ENTITY::DOES_ENTITY_EXIST" or name:find("IS_MODEL_A_") or name:find("HAS_MODEL_LOADED") then return true end
    if name=="ENTITY::GET_ENTITY_COORDS" then return 100,200,30 end
    if name=="PATH::_FIND_CLOSEST_NAVMESH_POINT" then return x,y,z+offset end
    if name:find("CLOSEST_VEHICLE_NODE") then
        buffer.writef32(v,0,x);buffer.writef32(v,4,y);buffer.writef32(v,8,z+roadOffset);return true
    end
    if name:find("CREATE_VEHICLE") then vehicles+=1;vehiclePoint={x=y,y=z,z=v};return 1 end
    return false
end
local vise={native={call=call,handle_valid=function()return true end},log=print}
local cast={tick=function()end,spawn_async=function(_,opts)spawned=opts end}
local mods={
    npc_director={Director={new=function()return cast end},resolve_model_hash=function()return "model" end},
    vcser_vehicle_spawn={available=function()return true end,clear_at=function()return true end,
        snapshot=function()return {center={x=100,y=200,z=30}} end},
    world_nav={add_entity_blip=function(p,opts)added+=1;return added end,add_radius_blip=function()added+=1;return added end,remove_blip=function(id)removed+=1 end},
}
local function require(k)return assert(mods[k],k)end
${["location","markers","road","nearby","protection","equipment","order","actor","ai_policy","ai_runtime","arrival","driving","team_transport","cleanup"].map(n=>fs.existsSync("scripts/lib/vcser_"+n+".luau")?"mods.vcser_"+n+"=(function()\n"+mod(n)+"\nend)()":"").join("\n")}
local ai=(function() ${mod("bodyguard_ai")} end)()
local backup=(function() ${mod("backup_ai")} end)()
local function order()
    spawned=nil
    local ctx={owner=owner,transport="Car"}
    ai.begin(ctx,{})
    return ctx
end
local c=order()
assert(spawned and not spawned.snap_ground and c.actual_transport=="On foot","indoor car request")
local function distanceFromPlayer(p)return math.sqrt((p.x-100)^2+(p.y-200)^2) end
assert(distanceFromPlayer(spawned)>=50 and distanceFromPlayer(spawned)<=150 and building(spawned.x,spawned.y,spawned.z)==0,"indoor guard must start remotely outdoors")
local b={owner=owner};backup.begin(b,{})
assert(not b.failure and b.zone_interior==12 and #b.posts==4,"indoor backup")
for _,p in ipairs(b.posts) do assert(building(p.x,p.y,p.z)==12 and math.abs(p.z-30)<=1.8) end
spawned=nil;backup.dispatch(b,.5)
assert(vehicles==1 and not spawned,"backup must request vehicle before spawning team")
assert(distanceFromPlayer(vehiclePoint)>=50 and distanceFromPlayer(vehiclePoint)<=150,"Backup vehicle minimum distance")
vehicles=0
added,removed=0,0
local loc=mods.vcser_location
assert(loc.together(owner,guard,{z=30},{z=30}))
assert(not loc.together(owner,guard,{z=30},{z=33}))
guardInterior=13;assert(not loc.together(owner,guard,{z=30},{z=30}));guardInterior=nil
blocked=true;c=order();assert(c.failure and not spawned);blocked=false
interior=nil;c=order();assert(c.failure and not spawned);interior=12
point=13;c=order();assert(c.failure and not spawned,"different interior")
point=12;offset=3;c=order();assert(c.failure and not spawned,"no outdoor approach")
offset=0;interior=0;point=0;c=order();assert(c.ai=="stream_vehicle")
interior=12;point=building;ai.dispatch(c,.3);assert(spawned and distanceFromPlayer(spawned)>=50 and distanceFromPlayer(spawned)<=150 and vehicles==0,"entered while loading")
interior=0;point=0;c=order();ai.dispatch(c,.3);assert(vehicles==1,"outdoor vehicle")
assert(distanceFromPlayer(vehiclePoint)>=50 and distanceFromPlayer(vehiclePoint)<=150,"bodyguard vehicle minimum distance")
assert(c.spec.speed>=17,"bodyguard car should arrive briskly")
roadOffset=6;c=order();assert(spawned and c.actual_transport=="On foot","road on bridge")
assert(spawned.block_non_temp_events,"guard must ignore ambient provocations")
local attacker=string.rep("x",16)
local ally=string.rep("a",16)
local provoker=string.rep("z",16)
local alias=string.rep("q",16)
local group,clears,target,aggro=7,0,nil,true
local party=string.rep("t",16)
local home,joined,damage,law=8,false,true,1
local allyRelation=1
local buddy,mode,pairBlock,adds=false,false,false,0
vise.joaat=function(name)return name=="rel_player_ally" and 42 or 99 end
local candidates={alias,ally,provoker,attacker}
local sample=0
local hpNow,source,inFight=100,nil,true
local incoming=false
local wanted,cop,attitude,busy=0,false,3,false
local shooting,fleeing,followCalls=false,false,0
local ownerOutside,edge=false,false
local guardX,customerX,returnX=nil,nil,nil
local attackerX,geometricProbe=nil,false
local injuredMember,weaponReady=nil,false
local hitFlag,melee,registered,outside=false,nil,nil,false
local otherAttacker=string.rep("r",16)
local second=string.rep("s",16)
local squad=string.rep("b",16)
mods.npc_director.clear_tasks=function(p)assert(p==guard);clears+=1;aggro=false;return true end
mods.npc_director.set_combat_target=function(p,t)assert(p==guard and t==attacker);target=t;return true end
mods.npc_director.give_loadout=function()return true end
cast.cleanup=function()end
vise.native.call=function(n,s,a,b,x,y,z,out1,out2,...)
    if n=="ENTITY::GET_ENTITY_COORDS" then
        if a==guard and guardX then return guardX,200,30 end
        if a==attacker and attackerX then return attackerX,200,30 end
        if a==owner and customerX then return customerX,200,30 end
    end
    if n=="TASK::TASK_GO_TO_COORD_ANY_MEANS" and a==guard then returnX=b end
    if n=="WEAPON::GET_BEST_PED_WEAPON" then return weaponReady and 0x5875B5DC or 0 end
    if n=="WEAPON::IS_WEAPON_VALID" or n=="WEAPON::HAS_PED_GOT_WEAPON" then return weaponReady end
    if n=="ENTITY::GET_ENTITY_MAX_HEALTH" or n=="0x17CDB10CB8FF5BE9" then return 100 end
    if n=="ENTITY::GET_ENTITY_COORDS" and edge then
        if a==owner then return ownerOutside and 141 or 138,200,30 end
        if a==attacker then return outside and 141 or 139,200,30 end
    end
    if n=="PLAYER::GET_PLAYER_WANTED_LEVEL" then return wanted end
    if n=="PED::_IS_PED_A_COP" then return cop and a==attacker end
    if n=="PED::GET_RELATIONSHIP_BETWEEN_PEDS" and a==attacker and b==owner then return attitude end
    if n=="PED::IS_PED_IN_COMBAT" and a==guard and b==attacker then return busy end
    if n=="PED::IS_PED_SHOOTING" then return a==guard and shooting end
    if n=="PED::IS_PED_FLEEING" then return a==guard and fleeing end
    if n=="TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY" and a==guard then followCalls+=1;return true end
    if n=="PED::REGISTER_TARGET" then registered=b end
    if n=="ENTITY::GET_ENTITY_COORDS" and outside and a==attacker then return 160,200,30 end
    if n=="ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED" then return a==owner and hitFlag end
    if n=="ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY" then return a==owner and hitFlag and b==attacker end
    if n=="PED::GET_MELEE_TARGET_FOR_PED" and a==attacker and incoming then return owner end
    if n=="PED::GET_MELEE_TARGET_FOR_PED" and a==owner then return melee end
    if n=="ENTITY::GET_ENTITY_HEALTH" then return a==owner and hpNow or (a==injuredMember and 20 or 100) end
    if n=="ENTITY::_GET_ENTITY_MOST_RECENT_DAMAGER" then return source end
    if n=="ENTITY::IS_ENTITY_A_PED" then return true end
    if n=="PED::_ARE_BOTH_PEDS_IN_SAME_BUDDY_GROUP" then return buddy end
    if n=="PED::_BUDDY_ADD_PED" then assert(a==owner and b==guard);buddy=true;adds+=1 end
    if n=="PED::_BUDDY_REMOVE_PED" then assert(a==owner and b==guard);buddy=false end
    if n=="PED::_SET_ENABLE_BUDDY_MODE" then assert(a==guard);mode=b end
    if n=="PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS" then assert(a==owner and b==guard and y==false);pairBlock=x end
    if n=="PED::GET_RELATIONSHIP_BETWEEN_PEDS" then return group==42 and allyRelation or 1 end
    if n=="PED::GET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH" then return home end
    if n=="PED::SET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH" then home=b end
    if n=="PED::GET_PED_GROUP_INDEX" then return party end
    if n=="PED::IS_PED_GROUP_MEMBER" then return a==guard and joined end
    if n=="PED::SET_PED_AS_GROUP_MEMBER" then assert(a==guard and b==party);joined=true end
    if n=="PED::REMOVE_PED_FROM_GROUP" then joined=false end
    if n=="LAW::_SET_MISSION_ENTITY_BEHAVIOUR" then law=b end
    if n=="ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP" then assert(x==11);damage=b end
    if n=="PED::GET_PED_RELATIONSHIP_GROUP_HASH" then return a==owner and 11 or group end
    if n=="PED::SET_PED_RELATIONSHIP_GROUP_HASH" then assert(a==guard);group=b end
    if n=="PED::IS_PED_A_PLAYER" then return a==owner or a==alias end
    if n=="PED::IS_PED_IN_COMBAT" then
        return (a==guard and b==owner and aggro) or (inFight and (a==attacker or a==otherAttacker) and b==owner)
            or (inFight and a==provoker and b==guard) or a==ally or a==alias
    end
    if n=="PED::GET_CLOSEST_PED" then
        if geometricProbe then
            if attackerX and (a-attackerX)^2+(b-200)^2+(x-30)^2<=9^2 then
                buffer.writestring(out2,0,attacker);return true
            end
            return false
        end
        sample+=1
        local h=candidates[sample]
        if h then buffer.writestring(out2,0,h);return true end
        return false
    end
    return call(n,s,a,b,x,y,z)
end
c.armed=false;c.armour_chance=0;c.spawn_result={ped=guard}
c.is_friendly=function(p)return p==ally end
ai.dispatch(c,.1);assert(group==42 and home==42 and not damage and law==0,"native alliance")
aggro=true;group=9
local beforeClear=clears
ai.tick(c,.6)
assert(clears==beforeClear and group==42 and not joined and buddy and mode and pairBlock,"pause group following without dropping alliance")
assert(target==attacker and registered==attacker,"prioritize owner over guard")
inFight=false;c.last_target=owner;target=nil;sample=0;candidates={owner,ally,alias}
ai.tick(c,5)
ai.tick(c,.6);assert(not target and not c.last_target and joined,"resume party after danger")
assert(c.ai=="native_follow","linked guard uses native follow when close")
local followBefore=followCalls;ai.tick(c,.6);ai.tick(c,.6);assert(followCalls==followBefore,"no redundant explicit follow")
ai.set_mode(c,"hold");assert(not joined and not mode and not buddy and pairBlock)
assert(c.hold_point and c.hold_point.x==100,"remember hold position")
guardX=110;customerX=400;returnX=nil;sample=0
assert(not ai.tick(c,.6) and c.ai=="return_post" and returnX==100,"return to fixed post")
assert(c.lost_time==0,"held guard must not expire for player separation")
guardX=100;ai.tick(c,.6);assert(c.ai=="hold","stand at post")
guardX=nil;customerX=nil
ai.set_mode(c,"follow");assert(joined and buddy and mode and adds==2 and not c.hold_point)
customerX=150;sample=0;ai.tick(c,.6);assert(c.ai=="regroup","regroup instead of chasing")
customerX=105;sample=0;ai.tick(c,.6);assert(not c.regrouping,"regroup hysteresis")
customerX=nil
local savedParty=party
party=nil;joined=false;home=8;group=7;sample=0
ai.tick(c,2.1);assert(group==42 and home==42 and not joined and not damage)
assert(adds==2,"no duplicate buddy registration")
buddy=false;party=savedParty;ai.tick(c,2.1);assert(joined and buddy and adds==3,"rejoin restored player group")
inFight=false;candidates={};source=attacker;hpNow=89;target=nil
ai.tick(c,.2);assert(target==attacker,"fresh hit missed by nearby scan")
target=nil;ai.tick(c,5);assert(not target and not c.last_target,"old damage must expire")
hpNow=80;source=ally;ai.tick(c,.6);assert(not target,"friendly hit")
source=nil;cop=true;sample=0;candidates={attacker}
ai.tick(c,.6);assert(not target,"neutral patrol")
wanted=2;sample=0
ai.tick(c,.16);assert(target==attacker,"nearby police while wanted")
wanted=0;target=nil;ai.tick(c,.16);assert(not c.last_target,"stand down after pursuit")
cop=false;attitude=4;sample=0
ai.tick(c,.16);assert(target==attacker,"unfriendly before first hit")
target=nil;attitude=5;ai.tick(c,1.3);assert(target==attacker,"retry stalled defense")
target=nil;busy=true;ai.tick(c,1.3);assert(not target,"do not restart active defense")
busy=false;shooting=true;ai.tick(c,1.3);assert(not target,"shooting guard keeps native combat task")
shooting=false;fleeing=true;local panicClear=clears;ai.tick(c,1.3);assert(target==attacker and clears==panicClear+1,"panic recovery once per retry")
fleeing=false;target=nil;attitude=3;ai.tick(c,.16);assert(not c.last_target,"neutral again")
-- Test evidence-specific limits and the geometry of the distant fallback.
local protection=mods.vcser_protection
local function threat_at(x,relation,fighting)
    attackerX=x;attitude=relation;inFight=fighting
    local q={owner=owner,ped=guard,mode="follow",proactive=true,defend_wanted_police=false}
    candidates={attacker};sample=0
    assert(protection.poll(q,0))
    return protection.pick(protection.scan(q),{x=100,y=200,z=30})
end
assert(threat_at(145,5,false)==attacker,"strong hostile reaction at 45m")
assert(not threat_at(146,5,false),"strong hostility cutoff")
assert(threat_at(125,4,false)==attacker,"weak hostile reaction at 25m")
assert(not threat_at(126,4,false),"weak hostility cutoff")
assert(threat_at(160,3,true)==attacker,"confirmed threat at 60m")
assert(not threat_at(161,3,true),"escort radius cutoff")
assert(not threat_at(150,3,false),"neutral actor at distance")
geometricProbe=true
assert(threat_at(154,3,true)==attacker,"distant fallback when nearby list is missing")
geometricProbe=false
attackerX=145
assert(not protection.within({owner=owner,center={x=100,y=200,z=30},radius=40,zone_interior=0},attacker),"fixed patrol boundary unchanged")
attackerX=nil;attitude=3;inFight=false;candidates={attacker};sample=0
incoming=true;sample=0;ai.tick(c,.16);assert(target==attacker,"intercept melee between wide scans")
incoming=false;target=nil;candidates={};ai.tick(c,4)
allyRelation=5
ai.tick(c,2.1);assert(group==11 and home==11 and buddy,"hostile ally faction must fall back")
ai.stop(c);assert(group==7 and home==8 and damage and not joined and not mode and not pairBlock and not buddy,"restore original group")
local equipment={owner=owner,ped=guard,cast=cast,ai="walk",mode="follow",armed=true,
    allied=true,group_timer=99,elapsed=0,phase_time=0,command_time=99,scan_timer=0,
    gear_pending=true,gear_elapsed=0,gear_poll=0,loadout_name="Standard loadout"}
local ready,why=ai.dispatch(equipment,.5)
assert(not ready and not why and equipment.ai_status=="Confirming equipment","no activation before equipment")
weaponReady=true
ready,why=ai.dispatch(equipment,.5)
assert(ready and not why and equipment.weapon_confirmed,"activate after confirmed weapon")
weaponReady=false
equipment.ai="walk";equipment.gear_pending=true;equipment.gear_elapsed=30;equipment.gear_poll=2
ready,why=ai.dispatch(equipment,.5)
assert(not ready and why=="Bodyguard weapon unavailable","failed weapon grant must not charge")
local stuck={owner=owner,ped=guard,cast=cast,ai="walk",mode="follow",armed=false,diagnostic=true,
    allied=true,group_timer=99,elapsed=0,phase_time=0,command_time=99,scan_timer=0}
guardX=140;customerX=100
local beforeFollow=followCalls
local blockedWhy=nil
for i=1,40 do
    local ok,reason=ai.dispatch(stuck,.5)
    assert(not ok,"stalled NPC must not activate")
    if reason then blockedWhy=reason;break end
end
assert(blockedWhy=="Diagnostic approach blocked" and followCalls-beforeFollow==3,"initial walk plus two retries")
guardX=nil;customerX=nil
local guardRide=string.rep("v",16)
local rideX=150
local guardEngine=1
local guardDriveSpeeds={}
local previousNative=vise.native.call
local previousOffset=roadOffset
roadOffset=0
vise.native.call=function(n,s,a,b,x,y,z,f,mode,model,flags,...)
    if n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" and a==guardRide then return guard end
    if n=="ENTITY::GET_ENTITY_COORDS" and a==guardRide then return rideX,200,30 end
    if n=="VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED" and a==guardRide then return 51 end
    if n=="VEHICLE::GET_VEHICLE_ENGINE_HEALTH" and a==guardRide then return guardEngine end
    if n=="TASK::TASK_VEHICLE_DRIVE_TO_COORD" then
        assert(a==guard and b==guardRide and flags==0x180083)
        table.insert(guardDriveSpeeds,f);return
    end
    return previousNative(n,s,a,b,x,y,z,f,mode,model,flags,...)
end
local drivingGuard={owner=owner,ped=guard,ride=guardRide,cast=cast,ai="drive",mode="follow",armed=false,
    elapsed=0,phase_time=0,command_time=99,spec={speed=18,label="car"}}
assert(not ai.dispatch(drivingGuard,.5) and guardDriveSpeeds[1]==51,"guard uses actual maximum on cruise")
rideX=120;assert(not ai.dispatch(drivingGuard,.5) and guardDriveSpeeds[2]==9,"guard slows only on final approach")
rideX=131;assert(not ai.dispatch(drivingGuard,.5) and #guardDriveSpeeds==2,"no oscillation around approach threshold")
rideX=140;assert(not ai.dispatch(drivingGuard,.5) and guardDriveSpeeds[3]==51,"guard resumes vehicle-specific cruise")
guardEngine=0;ai.dispatch(drivingGuard,.5);ai.dispatch(drivingGuard,.5)
assert(drivingGuard.ai=="park" and #guardDriveSpeeds==3,"disabled guard car transitions to safe park instead of retrying")
vise.native.call=previousNative;roadOffset=previousOffset
local center={x=100,y=200,z=30}
local function patrolMember(ped)
    return {ped=ped,post=center,goal=center,command=99,patrol_wait=0}
end
local zone={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={patrolMember(squad),patrolMember(second)},is_friendly=c.is_friendly}
local sent={}
mods.npc_director.clear_tasks=function()return true end
mods.npc_director.set_combat_target=function(p,t,opts)
    assert(registered==t and opts.threat_response==0)
    sent[p]=t;return true
end
source=nil;backup.tick(zone,.7)
hitFlag=true;melee=attacker
backup.tick(zone,.2)
assert(sent[squad]==attacker and sent[second]==attacker,"team missed melee without HP loss")
hitFlag=false;melee=nil;backup.tick(zone,.7)
assert(zone.members[1].target==attacker,"team forgot attacker")
outside=true;backup.tick(zone,.1);assert(not zone.members[1].target,"zone escape")
outside=false;backup.tick(zone,5)
sent={};hpNow=65;source=ally;backup.tick(zone,.7);assert(not next(sent),"attacked ally")
source=attacker;hpNow=57;backup.tick(zone,.2);assert(sent[squad]==attacker,"team missed direct damage")
sample=0;candidates={attacker,otherAttacker};inFight=true
backup.tick(zone,.7)
assert(sent[squad]~=sent[second] and (sent[squad]==otherAttacker or sent[second]==otherAttacker),"split threats")
inFight=false;sample=0;candidates={}
backup.tick(zone,5)
assert(not zone.members[1].target and not zone.members[2].target,"end of threat memory")
sent={};melee=attacker;source=nil;hitFlag=false;backup.tick(zone,.5)
assert(not next(sent),"player melee selection alone is not proof")
incoming=true;backup.tick(zone,.5)
assert(sent[squad]==attacker,"incoming melee before damage")
incoming=false;melee=nil;candidates={};backup.tick(zone,4)
edge=true;sent={};sample=0;candidates={attacker};cop=true;wanted=2
backup.tick(zone,.16)
assert(sent[squad]==attacker and sent[second]==attacker,"police inside patrol boundary")
sent={};backup.tick(zone,1.3);assert(sent[squad]==attacker,"retry stalled patrol task")
outside=true;sent={};backup.tick(zone,.02)
assert(not zone.members[1].target and not zone.members[2].target,"stop at zone edge immediately")
sample=0;backup.tick(zone,.16);assert(not next(sent),"no police pursuit outside")
outside=false;wanted=0;sample=0;backup.tick(zone,.16);assert(not next(sent),"neutral police")
cop=false;attitude=4;sample=0;backup.tick(zone,.16);assert(sent[squad]==attacker,"unfriendly in zone")
ownerOutside=true;sent={};backup.tick(zone,.02)
assert(not zone.members[1].target,"customer left zone")
sample=0;attitude=5;backup.tick(zone,.16);assert(not next(sent),"no proactive orders for absent customer")
ownerOutside=false;sample=0;backup.tick(zone,.16);assert(sent[second]==attacker,"hostile on return")
injuredMember=squad;sent={};sample=0;backup.tick(zone,.7)
assert(not zone.members[1].target and zone.members[1].task=="retreat_wait","injured member withdraws")
assert(zone.members[2].target==attacker,"other member maintains defense")
injuredMember=nil
attitude=5;edge=false;sample=0;candidates={attacker};sent={}
local fourTeam={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={patrolMember(squad),patrolMember(second),patrolMember(string.rep("j",16)),patrolMember(string.rep("k",16))}}
backup.tick(fourTeam,.7)
assert(fourTeam.team_fighting==2 and fourTeam.team_patrolling==2,"two responders, two patrol members")
local indoorZone={center=center,radius=40,zone_interior=12,owner=owner,members={}}
interior=12
assert(mods.vcser_protection.within(indoorZone,attacker),"same-interior attacker eligible")
interior=0
assert(not mods.vcser_protection.within(indoorZone,attacker),"outdoor threat excluded from indoor zone")
assert(not loc.in_zone(indoorZone,{x=100,y=200,z=34},12,0),"other floor excluded")
assert(not loc.in_zone(indoorZone,center,13,0),"other interior excluded")
assert(not loc.in_zone(indoorZone,center,nil,0),"unknown interior excluded")
attitude=3
vise.native.call=call
local m=mods.vcser_markers
local team={members={{ped=guard},{ped=owner}}}
local function alive(p)return p~=owner end
m.sync(team,.5,alive);m.sync(team,.5,alive);assert(added==1)
m.sync(team,.5,function()return false end);assert(removed==1)
local solo={ped=guard}
m.sync(solo,.5,alive);m.clear(solo);m.clear(solo);assert(added==2 and removed==2)
local four={members={}}
for i=1,4 do table.insert(four.members,{ped=tostring(i)}) end
m.sync(four,.5,alive);assert(added==6)
four.cancelled=true;m.sync(four,.01,alive);assert(removed==6)
local driver=string.rep("d",16)
local car=string.rep("c",16)
local seats={[-1]=owner}
local speed,waypoint,drives,brakes,entries,leaves=0,300,0,0,0,0
local capacity=2
local boardRequests=0
local ownerX=100
local carX=100
local routeSpeeds,routeFlags,roadQueries={}, {}, 0
local curb=false
local stopClears,failClear=0,false
local driverEngine=1
local function carCall(name,sig,a,b,c,d,e,f,g,h,i,...)
    if name=="ENTITY::GET_ENTITY_COORDS" and a==car then return carX,200,30 end
    if name=="VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED" then return 48 end
    if name=="VEHICLE::GET_VEHICLE_ENGINE_HEALTH" then return driverEngine end
    if name=="PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING" then
        roadQueries+=1;buffer.writef32(d,0,a);buffer.writef32(d,4,b);buffer.writef32(d,8,c);buffer.writef32(e,0,0);return true
    end
    if name=="PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING" then
        if not curb then return false end
        assert(d==0);buffer.writef32(e,0,a+3);buffer.writef32(e,4,b);buffer.writef32(e,8,c);buffer.writef32(f,0,0);return true
    end
    if name=="ENTITY::GET_ENTITY_COORDS" and a==owner then return ownerX,200,30 end
    if name=="PED::GET_VEHICLE_PED_IS_USING" then
        for _,p in pairs(seats) do if p==a then return car end end
        return nil
    end
    if name=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" then return seats[b] end
    if name=="VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS" then return capacity end
    if name=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return seats[b]==nil end
    if name=="ENTITY::GET_ENTITY_SPEED" then return speed end
    if name=="ENTITY::GET_ENTITY_MODEL" then return "model" end
    if name=="VEHICLE::IS_THIS_MODEL_A_CAR" then return true end
    if name=="TASK::TASK_ENTER_VEHICLE" then
        if a==owner and d==0 then boardRequests+=1 else assert(a==driver and d==-1);entries+=1 end
    end
    if name=="TASK::TASK_LEAVE_ANY_VEHICLE" then leaves+=1 end
    if name=="TASK::TASK_VEHICLE_TEMP_ACTION" then brakes+=1 end
    if name=="MAP::IS_WAYPOINT_ACTIVE" then return waypoint~=nil end
    if name=="MAP::_GET_WAYPOINT_COORDS" then return waypoint,200,30 end
    if name=="TASK::TASK_VEHICLE_DRIVE_TO_COORD" then
        assert(a==driver and b==car and c==(waypoint or ownerX)+(curb and 3 or 0));drives+=1
        table.insert(routeSpeeds,f);table.insert(routeFlags,i)
    end
    return call(name,sig,a,b,c,d,e)
end
vise.native.call=carCall
cast.spawn_async=function(_,opts,cb)cb(driver)end
cast.cleanup=function()end
mods.npc_director.clear_tasks=function()stopClears+=1;return not failClear end
local ch=(function() ${mod("chauffeur")} end)()
local escort={ped=guard,mode="follow",state="active"}
local function hire()
    local ctx={owner=owner,transport="Normal",guard=function()return escort end}
    ch.begin(ctx,{})
    return ctx
end
roadOffset=0
capacity=1;assert(hire().failure,"two seats insufficient")
capacity=2;speed=4;assert(hire().failure,"moving car")
speed=0;local ride=hire();assert(not ride.failure)
local driverStyle
mods.world_nav.add_entity_blip=function(p,style)assert(p==driver);driverStyle=style;return 77 end
ride.service={id="chauffeur"}
m.sync(ride,.5,alive);assert(driverStyle.color==0x0490DEB3 and ride.markers[driver]==77)
m.clear(ride);assert(ride.markers==nil)
assert(not ch.dispatch(ride,.5) and entries==0)
seats[-1]=nil;ch.dispatch(ride,.5);assert(entries==1)
seats[-1]=driver;assert(not ch.dispatch(ride,.5),"no passenger")
ch.command(ride,"board");assert(boardRequests==1)
seats[0]=owner;assert(ch.dispatch(ride,.5))
ch.command(ride,"drive");ch.tick(ride,.5);assert(drives==0,"wait for guard")
seats[1]=guard;ch.tick(ride,1);assert(drives==1 and routeSpeeds[1]==48 and routeFlags[1]==0x100083,"vehicle-specific maximum, normal style")
local cachedQueries=roadQueries
ch.tick(ride,1);assert(drives==1 and roadQueries==cachedQueries,"unchanged route not recomputed")
carX=250;ch.tick(ride,1);assert(drives==2 and routeSpeeds[2]==18,"first approach band")
carX=278;ch.tick(ride,1);assert(drives==3 and routeSpeeds[3]==9,"final approach band")
carX=100;waypoint=500;curb=true;ch.tick(ride,1);assert(drives==4 and routeSpeeds[4]==48,"route update with roadside point")
seats[0]=nil;speed=10;ch.tick(ride,1);assert(drives==4 and brakes>0,"brake when customer leaves")
speed=0;ch.tick(ride,1);assert(drives==4,"wait for customer")
seats[0]=owner;ch.tick(ride,1);assert(drives==5,"resume waypoint on reboard")
seats[0]=nil;ch.tick(ride,1);waypoint=nil;ch.tick(ride,1);seats[0]=owner;ch.tick(ride,1);assert(drives==5 and not ride.route,"removed waypoint cannot resume")
waypoint=500;curb=false;ch.command(ride,"drive");ch.tick(ride,1);assert(drives==6)
seats[0]=nil;speed=0;failClear=true;local prevClear=stopClears
ch.command(ride,"drive");ch.tick(ride,1)
assert(stopClears==prevClear+1 and ride.braking and drives==6,"new command at a red light must cancel the old task while waiting for customer")
seats[0]=owner;ch.tick(ride,1);assert(drives==6 and ride.braking,"cannot resume if previous task could not be cleared")
failClear=false;ch.tick(ride,1);assert(drives==7 and not ride.braking,"resume only after successful clear")
speed=10;waypoint=nil;ch.tick(ride,1);assert(brakes>0)
speed=0;ch.tick(ride,1)
seats[0]=nil;ownerX=170;ch.command(ride,"pickup");ch.tick(ride,1);assert(drives==8,"pickup")
ownerX=100;ch.tick(ride,1);assert(not ride.route and ride.ai_status=="Arrived. Waiting")
ownerX=100;seats[0]=owner;waypoint=500;ch.command(ride,"drive");ch.tick(ride,1)
local priorDrives=drives
speed=10;driverEngine=0;ch.tick(ride,1);ch.tick(ride,1)
assert(ride.ending and not ride.route and leaves==0,"engine failure stops before driver exit")
ch.command(ride,"drive");assert(not ride.route,"disabled chauffeur cannot resume")
speed=0;ch.tick(ride,1);assert(leaves==1 and drives==priorDrives)
seats[-1]=nil;assert(ch.tick(ride,1)=="Chauffeur vehicle disabled")
driverEngine=1
seats[-1]=owner;seats[0]=nil;seats[1]=nil
local damagedDispatch=hire();damagedDispatch.state="dispatch"
assert(not damagedDispatch.failure)
seats[-1]=driver;assert(not ch.dispatch(damagedDispatch,.5) and damagedDispatch.canBoard)
driverEngine=0;assert(not ch.dispatch(damagedDispatch,.5))
assert(not damagedDispatch.canBoard,"suspected engine failure must disable boarding")
local beforeBoard=boardRequests;ch.command(damagedDispatch,"board");assert(boardRequests==beforeBoard,"stale phone action cannot board damaged car")
assert(not ch.dispatch(damagedDispatch,.5));seats[-1]=nil
local _,disabledReason=ch.dispatch(damagedDispatch,.5);assert(disabledReason=="Chauffeur vehicle disabled")
ch.stop(damagedDispatch);driverEngine=1
local hp,writes,leaveCount,departures,ignore=60,0,0,0,false
local ambulance=string.rep("a",16)
local medic=string.rep("m",16)
local ax,mx,seated,siren=130,130,false,false
local medEngine=1
mods.vise_helpers={model_hash64=function()return "model" end,set_entity_health=function(p,n)
    assert(p==owner and not seated and mx==100)
    writes+=1;if not ignore then hp=n end;return true
end}
mods.vcser_vehicle_spawn.match=function()return ambulance end
mods.vcser_vehicle_spawn.snapshot=function()return {center={x=100,y=200,z=30},list={}} end
cast.spawn_async=function(_,opts,cb)cb(medic)end
vise.native.call=function(n,s,a,b,c,d,e,...)
    if n=="ENTITY::GET_ENTITY_HEALTH" then return hp end
    if n=="ENTITY::GET_ENTITY_MAX_HEALTH" or n=="0x17CDB10CB8FF5BE9" then return 100 end
    if n=="ENTITY::GET_ENTITY_COORDS" then return a==ambulance and ax or (a==medic and mx or 100),200,30 end
    if n=="VISE::_CREATE_VEHICLE" then ax=130;mx=130;return 1 end
    if n=="ENTITY::GET_ENTITY_MODEL" then return "model" end
    if n=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return not seated end
    if n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" then return seated and medic or nil end
    if n=="PED::SET_PED_INTO_VEHICLE" then seated=true end
    if n=="PED::IS_PED_IN_ANY_VEHICLE" then return a==medic and seated end
    if n=="VEHICLE::SET_VEHICLE_SIREN" then siren=b end
    if n=="ENTITY::GET_ENTITY_SPEED" then return 0 end
    if n=="VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED" then return 42 end
    if n=="VEHICLE::GET_VEHICLE_ENGINE_HEALTH" then return medEngine end
    if n=="TASK::TASK_VEHICLE_DRIVE_TO_COORD" then assert(seated and select(1,...)==42,"ambulance uses estimated maximum");if medEngine>0 then ax=108;mx=108 end end
    if n=="TASK::TASK_LEAVE_ANY_VEHICLE" then leaveCount+=1;seated=false end
    if n=="TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY" then mx=100 end
    if n=="TASK::TASK_ENTER_VEHICLE" then assert(b==ambulance and d==-1);seated=true end
    if n=="TASK::TASK_VEHICLE_DRIVE_WANDER" then assert(seated and not siren);departures+=1;ax=180 end
    return call(n,s,a,b,c,d,e)
end
mods.world_nav.add_entity_blip=function(p,style)added+=1;return added end
local med=(function() ${mod("medical")} end)()
local function medical(cancel,damageAfterTreatment)
    seated=false
    local ctx={owner=owner,service={id="medical",price=250}}
    med.begin(ctx)
    local charged=false
    for i=1,400 do
        if charged then
            if med.tick(ctx,.5) then break end
        else
            local ready,err=med.dispatch(ctx,.5)
            if err then assert(not ready);break end
            if ready then assert(hp==100);charged=true;if damageAfterTreatment then medEngine=0 end end
        end
        if cancel and not seated and ctx.ped and mx==100 then med.cancel(ctx) end
        m.sync(ctx,.5,alive,function()return true end)
        if ctx.phase=="care" and not ctx.cancelled then
            assert(ctx.markers[ambulance] and ctx.markers[medic])
        end
    end
    med.stop(ctx);m.clear(ctx)
    return charged
end
assert(medical(false) and writes==1 and departures==1 and leaveCount==1)
assert(not medical(false) and writes==1,"full health")
hp=50;ignore=true
assert(not medical(false) and writes==2 and departures==2,"failed heal")
ignore=false
assert(not medical(true) and writes==2 and departures==3,"cancelled")
medEngine=0;local beforeLeave=leaveCount;assert(not medical(false) and writes==2 and departures==3 and leaveCount==beforeLeave+1 and not siren,"disabled ambulance safely exits without charge or departure")
medEngine=1;hp=50;assert(medical(false,true) and writes==3 and departures==3,"post-treatment fault does not repeat healing or attempt departure");medEngine=1
return "OK"
`,"dispatch",true)
console.log(await test())

// Exercise the real managed-array decoder, rather than the dispatch mock.
const snapshots = state.loadstring(`
local owner=string.rep("p",16)
local old=string.rep("a",16)
local fresh=string.rep("b",16)
local third=string.rep("c",16)
local handles={old}
local overrideCount=nil
local high=0
local legacy=false
local unreadable=false
local failNative=false
local calls=0
local function make(size)
    if unreadable then return nil end
    local b=buffer.create(size)
    if legacy then
        buffer.writeu32(b,8,1)
        buffer.writeu32(b,12,32)
        buffer.writeu32(b,16,16)
    else
        buffer.writeu32(b,16,overrideCount or #handles)
        buffer.writeu32(b,20,high)
    end
    for i,h in ipairs(handles) do
        if 0x28+i*16<=size then buffer.writestring(b,0x28+(i-1)*16,h) end
    end
    return b
end
local vise={native={
    handle_valid=function(h)return type(h)=="string" and #h==16 end,
    call=function(n,s,a,b,c)
        if n=="PED::GET_PED_NEARBY_VEHICLES" or n=="PED::GET_PED_NEARBY_PEDS" then
            calls+=1
            if failNative then error("simulated failure") end
            buffer.writeu32(b,0,0x20000)
            return
        end
        if n=="ENTITY::DOES_ENTITY_EXIST" then return true end
        if n=="ENTITY::GET_ENTITY_COORDS" then return a==owner and 0 or a==old and 15 or 30,0,0 end
        if n=="ENTITY::GET_ENTITY_MODEL" then return "0x0000000000000001" end
        if n=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return true end
        return false
    end
},memory={read=function(_,size)return make(size)end},log=function()end}
local modules={}
local function require(k)return assert(modules[k],k)end
modules.vcser_nearby=(function()
${mod("nearby")}
end)()
local near=modules.vcser_nearby
local spawn=(function()
${mod("vehicle_spawn")}
end)()
local observations=0
near.begin_tick()
assert(near.observe("test",owner,function()observations+=1;return false end)==false)
assert(near.observe("test",owner,function()observations+=1;return true end)==false and observations==1)
near.begin_tick()
assert(near.observe("test",owner,function()observations+=1;return nil end)==nil)
assert(near.observe("test",owner,function()observations+=1;return true end)==nil and observations==2)
local before=assert(spawn.snapshot(owner))
assert(before.handles[old] and #before.list==1)
handles={old,fresh}
local after=assert(spawn.snapshot(owner))
local point={x=30,y=0,z=0}
assert(spawn.match(before,after,point,"0x0000000000000001")==fresh,"new unique vehicle")
assert(not spawn.match(after,after,point,"0x0000000000000001"),"ignore old handle")
handles={old,fresh,third}
local candidate,reason=spawn.match(before,assert(spawn.snapshot(owner)),point,"0x0000000000000001")
assert(not candidate and reason=="Ambiguous new vehicles")
handles={}
assert(#assert(near.copy(owner,"ped"))==0,"empty list")
overrideCount=33;assert(not near.copy(owner,"vehicle"));overrideCount=nil
high=1;assert(not near.copy(owner,"vehicle"));high=0
legacy=true;assert(not near.copy(owner,"vehicle"));legacy=false
handles={old,old};assert(not near.copy(owner,"vehicle"),"duplicate handles")
handles={string.rep(string.char(255),16)};assert(not near.copy(owner,"vehicle"),"invalid handle lanes")
handles={};for i=1,32 do handles[i]=string.rep(string.char(i),16)end
local list,full=near.copy(owner,"vehicle")
assert(list and full and #list==32)
assert(not spawn.snapshot(owner),"saturated list cannot prove new vehicle")
unreadable=true;assert(not near.copy(owner,"ped"));unreadable=false
failNative=true;assert(not near.copy(owner,"ped"))
local prev=calls;assert(not near.copy(owner,"ped") and calls==prev,"fault quarantine")
return "Snapshot regression OK"
`,"snapshots",true)
console.log(await snapshots())

// Quotes and premium gear use the real modules; all native results are simulated.
const pricing = state.loadstring(`
local Order=(function()
${mod("order")}
end)()
local service={id="bodyguard",price=200,duration=600,flex_time=true,professional_price=300,tactical_price=400,tactical_available=true}
local q=assert(Order.quote(service,1,1,1))
assert(q.price==200 and q.duration==600 and q.transport=="Auto")
local q2=assert(Order.quote(service,2,2,1))
assert(q2.price==600 and q2.duration==1200 and q2.gear.armor and not q2.gear.rifle)
local q3=assert(Order.quote(service,3,3,1))
assert(q3.price==1200 and q3.duration==1800 and q3.gear.rifle and q3.gear.armor)
assert(q.price==200 and not q.gear.armor and service.price==200,"quotes must be independent")
assert(not Order.quote(service,0,1,1))
assert(not Order.quote(service,1,5,1))
service.professional_price=-5;assert(not Order.quote(service,1,2,1));service.professional_price=300
local backup={id="backup",price=800,duration=600,flex_time=true,transports={"40 m","60 m","90 m"}}
local b=assert(Order.quote(backup,3,1,3))
assert(b.price==2400 and b.duration==1800 and b.transport=="90 m" and not b.gear)
assert(not Order.quote(backup,3,1,4))
local car={id="chauffeur",price=350,duration=1200,flex_time=true,transports={"Normal"}}
assert(Order.quote(car,1,1,1).price==175 and Order.quote(car,2,1,1).price==350)
local med=assert(Order.quote({id="medical",price=250,oneShot=true},3,4,1))
assert(med.price==250 and not med.duration and not med.gear)
local ped=string.rep("g",16)
local owned={}
local cap={ [0]=0, [1]=100, [2]=20, [3]=0,[4]=0,[5]=0 }
local armor={ [0]=0,[1]=0,[2]=20,[3]=0,[4]=0,[5]=0 }
local writes=0
local ignore=false
local vise={native={call=function(n,s,a,b,c,d)
    if n=="WEAPON::IS_WEAPON_VALID" then return true end
    if n=="WEAPON::HAS_PED_GOT_WEAPON" then return owned[b]==true end
    if n=="PED::_GET_PED_MAX_ARMOUR_ON_BODY_PART" then return cap[b] end
    if n=="PED::_GET_PED_ARMOUR_ON_BODY_PART" then return armor[b] end
    if n=="PED::_FORCE_SET_PED_ARMOUR_ON_BODY_PART" then
        writes+=1
        assert(b<=cap[c] and b>=armor[c],"armor only within capacity")
        if not ignore then armor[c]=b end
    end
end}}
local Gear=(function()
${mod("equipment")}
end)()
owned[0x5875B5DC]=true
assert(not Gear.rifle(ped),"pistol is not a rifle")
owned[0x298D4E30]=true
local key,name=Gear.rifle(ped)
assert(key==0x298D4E30 and name=="Duke 556")
assert(not Gear.armor_ready(ped))
Gear.apply_armor(ped)
assert(writes==1 and armor[1]==90 and armor[2]==20 and Gear.armor_ready(ped))
armor[1]=0;ignore=true
Gear.apply_armor(ped);assert(not Gear.armor_ready(ped),"ignored setter is not success")
for i=0,5 do cap[i]=0;armor[i]=0 end
assert(not Gear.armor_ready(ped),"zero capacity cannot satisfy premium")
return "Quote and premium gear checks OK"
`,"pricing",true)
console.log(await pricing())

// Run the actual phone order flow with fake services and the real bank adapter.
const checkout = state.loadstring(`
local owner=string.rep("p",16)
local funds=10000
local debits={}
local tick,phone,ctxGuard,ctxBackup
local guardPed=string.rep("g",16)
local phoneOpen=true
local focus,worldText,worldPressed=nil,nil,false
local worldCreates,worldRemoves,worldModes=0,0,0
local opening=true
local ready=false
local fail=false
local guardDead=false
local pluginOnline=true
local customerInterior=0
local customerDead=false
local function noOp() end
local vise={
    native={available=function()return true end,handle_valid=function()return true end,
        call=function(n,s,a,b)
            if n=="PLAYER::PLAYER_PED_ID" then return owner end
            if n=="0x3CD0DB1EC11E0857" then
                assert(s=="i32,buf,b,b->b" and a==0)
                if focus then buffer.writestring(b,0,focus);return true end
                return false
            end
            if n=="PED::IS_PED_IN_ANY_VEHICLE" then return false end
            if n=="ENTITY::GET_ENTITY_COORDS" then return a==owner and 100 or 102,200,30 end
            if n=="ENTITY::DOES_ENTITY_EXIST" then return true end
            if n=="PED::IS_PED_DEAD_OR_DYING" then return a==owner and customerDead end
            if n=="VISE::_ADD_CASH" then
                assert(a==0x545AA73A,"bank only")
                if b~=0 then table.insert(debits,b); funds+=b end
                return funds
            end
        end},
    gameui={available=function()return true end,picture_load=function()return "icon" end,
        phone={is_open=function()return phoneOpen end,app_add=function()return 1 end,
            app_poll=function()
                if opening then opening=false; return 1 end
            end,app_remove=noOp}},
    on_tick=function(f)tick=f end,on_unload=noOp,log=noOp
}
local modules={}
local function require(k)return assert(modules[k],k)end
modules.vcser_order=(function()
${mod("order")}
end)()
modules.vcser_native_bridge=(function()
${mod("native_bridge")}
end)()
modules.vcser_contract=(function()
${mod("contract")}
end)()
modules.vcser_service_manager=(function()
${mod("service_manager")}
end)()
local eventHandlers={}
vise.events={on=function(n,fn)eventHandlers[n]=fn;return n end,off=function(n)eventHandlers[n]=nil end,
    emit=function(n,p)if n=="vcser:hello" and pluginOnline then eventHandlers["vcser:hello_reply"](p.."|ok") end end}
modules.vcser_payments=(function()
${mod("payments")}
end)()
modules.phone_app={create_app=function(opts)
    phone={installed=true,visible=false,set_rows=function(self,rows)self.rows=rows end}
    return phone
end}
modules.vcser_display={frame=function()return true end,close=noOp}
modules.vcser_phone_input={capture=noOp,is_capturing=function()return false end,handle=noOp,released=function()return true end}
modules.world_nav={tick=noOp}
modules.vcser_markers={sync=noOp,clear=noOp}
modules.vcser_location={of=function()return customerInterior end,together=function()return true end}
modules.vcser_nearby={begin_tick=noOp}
modules.prompt_helpers={on=function(ped,label)assert(ped==guardPed);worldCreates+=1;worldText=label;return worldCreates end,
    exists=function()return worldText~=nil end,set_text=function(_,label)worldText=label;return true end,
    pressed=function()local pressed=worldPressed;worldPressed=false;return pressed end,
    remove=function()worldRemoves+=1;worldText=nil;return true end}
modules.vcser_guard_prompt=(function()
${mod("guard_prompt")}
end)()
local function dispatch(c)
    if fail then return false,"Requested equipment unavailable" end
    return ready
end
modules.vcser_bodyguard_ai={begin=function(c)ctxGuard=c;c.mode="follow";c.ped=guardPed end,dispatch=dispatch,tick=function()
    if guardDead then guardDead=false;return "Bodyguard lost","confirmed_dead" end
end,stop=noOp,drain=function(c)
    assert(c.cancelled)
    c.drainCount=(c.drainCount or 0)+1
    return c.drainCount>=2
end,cancel=function(c)c.cancelled=true end,set_mode=function(c,m)c.mode=m;worldModes+=1 end}
modules.vcser_backup_ai={radii={"40 m","60 m","90 m"},begin=function(c)ctxBackup=c end,dispatch=dispatch,tick=noOp,stop=noOp,cancel=noOp,relocate=noOp}
modules.vcser_chauffeur={styles={"Normal","Fast"},begin=noOp,dispatch=dispatch,tick=noOp,stop=noOp,cancel=noOp,command=noOp}
modules.vcser_medical={begin=noOp,dispatch=dispatch,tick=noOp,stop=noOp,cancel=noOp}
;(function()
${read("scripts/vice_services.luau")}
end)()
local function frame()tick(.5)end
local function row(label)
    for _,r in ipairs(phone.rows or {}) do if r.label==label then return r end end
end
local function select(label)
    assert(row(label),label).on_select()
    frame()
end
local function change(label,i)
    assert(row(label),label).on_change(i)
    frame()
end
pluginOnline=false;frame()
select("Bodyguard")
assert(not row("Pay by bank") and row("ASI unavailable - install plugin"),"required plugin missing")
assert(#debits==0 and not ctxGuard)
select("Back");pluginOnline=true;frame();frame()
assert(row("Bodyguard").detail=="From $200")
assert(row("Chauffeur").detail=="From $175")
select("Bodyguard")
assert(not row("Arrival"),"no transport selection")
assert(row("Duration").value==1 and row("Equipment").value==2)
assert(row("Pay by bank").detail=="$300")
change("Duration",3);change("Equipment",3)
assert(not row("Pay by bank") and row("Tactical unavailable"))
change("Equipment",2)
assert(row("Pay by bank").detail=="$900")
funds=800;frame();frame()
assert(not row("Pay by bank") and row("Total: $900") and row("Insufficient bank funds"))
funds=10000;frame();frame()
select("Pay by bank")
assert(ctxGuard.price==900 and ctxGuard.remaining==1800 and ctxGuard.transport=="Auto" and ctxGuard.gear.armor)
assert(#debits==0 and funds==10000,"no charge during dispatch")
fail=true;frame();fail=false
assert(#debits==0 and funds==10000,"failed equipment must not charge")
select("Bodyguard")
assert(row("Last: Requested equipment unavailable; no charge") and row("Last paid: $0"),"show prior failure on correct service page")
assert(row("Equipment").value==2 and row("Duration").value==1)
change("Duration",2);change("Equipment",2)
assert(row("Pay by bank").detail=="$600")
select("Pay by bank")
ready=true;frame();frame()
assert(#debits==1 and debits[1]==-600 and ctxGuard.remaining==1199.5 and ctxGuard.paid_amount==600)
assert(row("Stay here") and row("Dismiss"),"phone controls retained")
focus=guardPed;frame();assert(not worldText,"no world command while phone open")
phoneOpen=false;frame();assert(worldText=="Stay here" and worldCreates==1)
worldPressed=true;frame();assert(ctxGuard.mode=="hold" and worldModes==1)
frame();assert(worldText=="Follow me" and worldCreates==1,"same prompt gets new text")
worldPressed=true;frame();assert(ctxGuard.mode=="follow" and worldModes==2)
frame();assert(worldText=="Stay here")
focus=owner;worldPressed=true;frame();assert(not worldText and worldRemoves==1 and worldModes==2,"no command after focus loss")
worldPressed=false;focus=guardPed;frame();assert(worldText=="Stay here")
phoneOpen=true;opening=true;frame();assert(not worldText,"phone closes world prompt")
-- Opening the phone resets its page. Confirm the current mode in its detail
-- page before returning to the service list.
assert(row("Services") and row("Services").kind=="header","reopened on service list")
select("Bodyguard");assert(row("Stay here") and row("Dismiss"),"world mode synchronized with phone")
select("Services")
customerInterior=12
select("Backup");change("Duration",3);change("Patrol radius",3)
assert(row("Pay by bank").detail=="$2400")
ready=false;select("Pay by bank")
assert(ctxBackup.price==2400 and ctxBackup.remaining==1800 and ctxBackup.transport=="90 m")
ready=true;frame();frame()
assert(#debits==2 and debits[2]==-2400 and funds==7000 and ctxBackup.paid_amount==2400)
assert(ctxGuard.state=="active" and ctxBackup.state=="active")
local before=ctxGuard.remaining
ready=false;guardDead=true;frame()
assert(ctxGuard.state=="replacing" and ctxGuard.replacements==0)
local saved=ctxGuard.remaining
assert(saved>=before-.5)
frame();frame();frame()
assert(ctxGuard.state=="replacing" and ctxGuard.remaining==saved and #debits==2)
ready=true;frame();frame()
assert(ctxGuard.state=="active" and ctxGuard.paid_amount==600 and #debits==2 and ctxGuard.remaining<=saved)
guardDead=true;frame()
assert(#debits==2 and funds==7000,"second loss must not charge")
select("Services");select("Bodyguard")
ready=false;select("Pay by bank")
assert(ctxGuard.state=="dispatch" and ctxBackup.state=="active")
customerDead=true;ready=true;frame()
assert(ctxGuard.state=="ending" and ctxGuard.cancelled and ctxBackup.state=="ended","death cancels pending and active services")
assert(#debits==2 and funds==7000)
customerDead=false;frame();frame()
assert(ctxGuard.state=="ended" and #debits==2 and funds==7000,"respawn cannot resume old order")
return "Phone checkout, bank, replacement and owner-loss checks OK"
`,"checkout",true)
console.log(await checkout())
