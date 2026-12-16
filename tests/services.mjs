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
local interior,point,offset=12,12,0
local guardInterior,blocked,roadOffset=nil,false,0
local spawned,vehicles,added,removed=nil,0,0,0
local function call(name,sig,x,y,z,v,h)
    if name=="INTERIOR::GET_INTERIOR_FROM_ENTITY" then return x==guard and guardInterior or interior end
    if name=="PED::GET_CLOSEST_PED" then return blocked end
    if name=="INTERIOR::GET_INTERIOR_AT_COORDS" then return point end
    if name=="ENTITY::DOES_ENTITY_EXIST" or name:find("IS_MODEL_A_") or name:find("HAS_MODEL_LOADED") then return true end
    if name=="ENTITY::GET_ENTITY_COORDS" then return 100,200,30 end
    if name=="PATH::_FIND_CLOSEST_NAVMESH_POINT" then return x,y,z+offset end
    if name:find("CLOSEST_VEHICLE_NODE") then
        buffer.writef32(v,0,x);buffer.writef32(v,4,y);buffer.writef32(v,8,z+roadOffset);return true
    end
    if name:find("CREATE_VEHICLE") then vehicles+=1;return 1 end
    return false
end
local vise={native={call=call,handle_valid=function()return true end},log=print}
local cast={tick=function()end,spawn_async=function(_,opts)spawned=opts end}
local mods={
    npc_director={Director={new=function()return cast end},resolve_model_hash=function()return "model" end},
    vcser_vehicle_spawn={available=function()return true end,clear_at=function()return true end,
        snapshot=function()return {center={x=100,y=200,z=30}} end},
    world_nav={add_entity_blip=function(p,opts)added+=1;return added end,remove_blip=function(id)removed+=1 end},
}
local function require(k)return assert(mods[k],k)end
${["location","markers","road","nearby","protection","equipment","order"].map(n=>fs.existsSync("scripts/lib/vcser_"+n+".luau")?"mods.vcser_"+n+"=(function()\n"+mod(n)+"\nend)()":"").join("\n")}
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
local b={owner=owner};backup.begin(b,{});assert(b.failure and not b.posts)
local loc=mods.vcser_location
assert(loc.together(owner,guard,{z=30},{z=30}))
assert(not loc.together(owner,guard,{z=30},{z=33}))
guardInterior=13;assert(not loc.together(owner,guard,{z=30},{z=30}));guardInterior=nil
blocked=true;c=order();assert(c.failure and not spawned);blocked=false
interior=nil;c=order();assert(c.failure and not spawned);interior=12
point=13;c=order();assert(c.failure and not spawned,"different interior")
point=12;offset=3;c=order();assert(c.failure and not spawned,"wrong floor")
offset=0;interior=0;point=0;c=order();assert(c.ai=="stream_vehicle")
interior=12;point=12;ai.dispatch(c,.3);assert(spawned and vehicles==0,"entered while loading")
interior=0;point=0;c=order();ai.dispatch(c,.3);assert(vehicles==1,"outdoor vehicle")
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
local ownerOutside,edge=false,false
local guardX,customerX,returnX=nil,nil,nil
local injuredMember,weaponReady=nil,false
local teamThreat=false
local testCar=string.rep("v",16)
local riding,carSpeed,seatTaken,entries=false,0,false,{}
local seatOccupant=string.rep("u",16)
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
        if a==owner and customerX then return customerX,200,30 end
    end
    if n=="TASK::TASK_GO_TO_COORD_ANY_MEANS" and a==guard then returnX=b end
    if n=="PED::IS_PED_IN_ANY_VEHICLE" then return a==owner and riding end
    if n=="PED::GET_VEHICLE_PED_IS_USING" and a==owner and riding then return testCar end
    if n=="ENTITY::GET_ENTITY_SPEED" and a==testCar then return carSpeed end
    if n=="VEHICLE::GET_VEHICLE_MAX_NUMBER_OF_PASSENGERS" and a==testCar then return 2 end
    if n=="VEHICLE::IS_VEHICLE_SEAT_FREE" and a==testCar then return not (b==0 and seatTaken) end
    if n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" and a==testCar then return b==0 and seatTaken and seatOccupant or nil end
    if n=="TASK::TASK_ENTER_VEHICLE" and a==guard then table.insert(entries,y);return end
    if n=="WEAPON::GET_BEST_PED_WEAPON" then return weaponReady and 0x5875B5DC or 0 end
    if n=="WEAPON::IS_WEAPON_VALID" or n=="WEAPON::HAS_PED_GOT_WEAPON" then return weaponReady end
    if n=="ENTITY::GET_ENTITY_MAX_HEALTH" then return 100 end
    if n=="ENTITY::GET_ENTITY_COORDS" and edge then
        if a==owner then return ownerOutside and 141 or 138,200,30 end
        if a==attacker then return outside and 141 or 139,200,30 end
    end
    if n=="PLAYER::GET_PLAYER_WANTED_LEVEL" then return wanted end
    if n=="PED::_IS_PED_A_COP" then return cop and a==attacker end
    if n=="PED::GET_RELATIONSHIP_BETWEEN_PEDS" and a==attacker and b==owner then return attitude end
    if n=="PED::IS_PED_IN_COMBAT" and a==guard and b==attacker then return busy end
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
    if n=="PED::GET_PED_RELATIONSHIP_GROUP_HASH" then return a==owner and 11 or (a==guard and group or 99) end
    if n=="PED::SET_PED_RELATIONSHIP_GROUP_HASH" then assert(a==guard);group=b end
    if n=="PED::IS_PED_A_PLAYER" then return a==owner or a==alias end
    if n=="PED::IS_PED_IN_COMBAT" then
        return (a==guard and b==owner and aggro) or (inFight and (a==attacker or a==otherAttacker) and b==owner)
            or (inFight and a==provoker and b==guard) or (teamThreat and a==attacker and b==squad) or a==ally or a==alias
    end
    if n=="PED::GET_CLOSEST_PED" then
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
assert(clears==beforeClear+1 and not aggro and c.ai_status=="Restoring alliance","interrupt engine combat against customer")
ai.tick(c,.3)
assert(group==42 and not joined and buddy and mode and pairBlock,"pause group following without dropping alliance")
assert(target==attacker and registered==attacker,"prioritize owner over guard")
inFight=false;c.last_target=owner;target=nil;sample=0;candidates={owner,ally,alias}
ai.tick(c,5)
ai.tick(c,.6);assert(not target and not c.last_target and joined,"resume party after danger")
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
-- Progress must reflect the guard's actual motion, not the owner's.
customerX=112;guardX=100;sample=0;candidates={}
ai.tick(c,.6)
local beforeRecovery=clears
ai.tick(c,3.1)
assert(clears==beforeRecovery,"do not reset a follow task prematurely")
ai.tick(c,3.1)
assert(clears==beforeRecovery+1 and c.ai=="catch_up","recover a stationary escort")
guardX=102
ai.tick(c,3.1);guardX=104;ai.tick(c,3.1)
assert(clears==beforeRecovery+1,"moving escort must not be reset")
-- Different interiors take priority over an otherwise valid customer threat.
guardX=100;customerX=105;interior=12;guardInterior=13
inFight=true;candidates={attacker};sample=0;target=nil
ai.tick(c,.6)
assert(c.ai=="rejoin_interior" and not target,"rejoin interior before combat")
interior=0;guardInterior=nil;inFight=false;candidates={};sample=0
ai.tick(c,.6)
assert(c.ai~="rejoin_interior","resume normal follow after matching interiors")
guardX=nil;customerX=nil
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
busy=false;attitude=3;ai.tick(c,.16);assert(not c.last_target,"neutral again")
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
-- A walking dispatch must not restart its entry task before the timeout.
local boarding={owner=owner,ped=guard,cast=cast,ai="walk",mode="follow",armed=false,
    allied=true,group_timer=99,elapsed=0,phase_time=0,command_time=99,scan_timer=0}
riding=true; entries={}
ai.dispatch(boarding,.5);assert(#entries==1 and entries[1]==0,"first passenger seat")
ai.dispatch(boarding,2);ai.dispatch(boarding,2)
assert(#entries==1,"do not interrupt entry before timeout")
ai.dispatch(boarding,2.1)
assert(#entries==2 and entries[2]==1,"retry alternate passenger seat")
riding=false; ai.dispatch(boarding,.2);assert(not boarding.board_attempt,"cancel stale boarding")
-- If another ped takes the reserved seat, try a free alternative immediately.
local occupied={owner=owner,ped=guard,cast=cast,ai="walk",mode="follow",armed=false,
    allied=true,group_timer=99,elapsed=0,phase_time=0,command_time=99,scan_timer=0}
riding=true;seatTaken=false;entries={}
ai.dispatch(occupied,.5)
seatTaken=true
ai.dispatch(occupied,.2)
assert(#entries==2 and entries[1]==0 and entries[2]==1,"occupied seat must trigger alternate entry")
carSpeed=5
ai.dispatch(occupied,.2)
assert(not occupied.board_attempt and #entries==2,"cancel entry when car starts moving")
riding=false;seatTaken=false;carSpeed=0
-- A chauffeur handoff needs a seat for the owner, not just for the escort.
local reserved={owner=owner,ped=guard,cast=cast,ai="walk",mode="follow",armed=false,
    allied=true,group_timer=99,elapsed=0,phase_time=0,command_time=99,scan_timer=0,
    chauffeur=function()return {car=testCar} end}
riding=true; entries={}
ai.dispatch(reserved,.5)
assert(#entries==1 and entries[1]==1,"reserve first passenger seat for customer")
riding=false;ai.dispatch(reserved,.2)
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
assert(zone.team_injured==1 and zone.team_fighting==1 and zone.team_patrolling==0,"retreat is not patrol")
injuredMember=nil
attitude=5;edge=false;sample=0;candidates={attacker};sent={}
local fourTeam={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={patrolMember(squad),patrolMember(second),patrolMember(string.rep("j",16)),patrolMember(string.rep("k",16))}}
backup.tick(fourTeam,.7)
assert(fourTeam.team_fighting==2 and fourTeam.team_patrolling==2,"two responders, two patrol members")
-- Recruited/friendly peds must be dropped even during an existing defense.
fourTeam.is_friendly=function(p)return p==attacker end
backup.tick(fourTeam,.02)
for _,m in ipairs(fourTeam.members) do assert(not m.target,"new friendly target must be cleared immediately") end
assert(fourTeam.team_fighting==0,"immediate counters after friendly target cancellation")
assert(fourTeam.team_patrolling+fourTeam.team_waiting==fourTeam.team_alive,"all living members accounted for")
attitude=3
local limited={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={patrolMember(squad),patrolMember(second)}}
mods.vcser_protection.configure(limited,{backup_team_size=2,backup_responders_per_target=1},true)
attitude=5;sample=0;backup.tick(limited,.7)
assert(limited.team_fighting==1,"configured responder limit")
local oldCombat=mods.npc_director.set_combat_target
mods.npc_director.set_combat_target=function()return false end
local failedTeam={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={patrolMember(squad)}}
sample=0;backup.tick(failedTeam,.7)
assert(failedTeam.team_fighting==0 and failedTeam.team_waiting==1 and
    failedTeam.members[1].status=="Task retry","failed defense is not reported as patrol or combat")
mods.npc_director.set_combat_target=oldCombat
attitude=3
-- Simultaneous owner and team evidence must survive independently.
edge=true; ownerOutside=false; inFight=true; teamThreat=true; sample=0; candidates={attacker}
local memoryZone={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={patrolMember(squad),patrolMember(second)}}
backup.tick(memoryZone,.7)
assert(memoryZone.protection.foes[attacker].rank==1,"owner threat has priority")
inFight=false;teamThreat=true;sample=0
backup.tick(memoryZone,.2)
assert(memoryZone.protection.foes[attacker].rank==1,"team evidence must not downgrade remembered owner threat")
ownerOutside=true;teamThreat=false
backup.tick(memoryZone,.02)
assert(memoryZone.protection.foes[attacker].rank==2 and memoryZone.members[1].target==attacker,
    "leaving zone must preserve team self-defense memory")
backup.tick(memoryZone,4)
assert(not memoryZone.protection.foes[attacker],"team evidence expires independently")
edge=false;ownerOutside=false
-- The same owner is sampled only once in a frame; each order retains its
-- own damage history, and the next frame always observes fresh data.
local protect=mods.vcser_protection
local nearTarget={ped=attacker,rank=1,position={x=110,y=200,z=30}}
local farTarget={ped=otherAttacker,rank=1,position={x=115,y=200,z=30}}
assert(protect.pick({nearTarget,farTarget},center,otherAttacker)==otherAttacker,"retain equivalent target")
farTarget.rank=2
assert(protect.pick({nearTarget,farTarget},center,otherAttacker,{[attacker]=6})==attacker,"strict threat priority even with many responders")
farTarget.rank=1;nearTarget.stale=true
assert(protect.pick({nearTarget,farTarget},center,attacker)==otherAttacker,"fresh threat outweighs remembered threat")
local settings={}
protect.configure(settings,{bodyguard_regroup_distance=20,bodyguard_regroup_resume=99,
    bodyguard_lost_distance=1,bodyguard_defense_radius=100,backup_team_size=99,
    backup_responders_per_target=99,backup_proactive_defense=false,
    backup_defend_wanted_police=false,retreat_health_percent=0/0},true)
assert(settings.ai_settings.regroup_resume==17 and settings.ai_settings.lost_distance==60,"clamped hysteresis")
assert(settings.ai_settings.defense_radius==30 and settings.ai_settings.team_size==6 and
    settings.ai_settings.responders==6 and settings.ai_settings.retreat_health==.25,"bounded settings")
assert(not settings.proactive and not settings.defend_wanted_police,"backup overrides")
local defaults={}
protect.configure(defaults,{},false)
assert(defaults.ai_settings.team_size==4 and defaults.ai_settings.regroup_distance==35 and defaults.proactive,"legacy defaults")
local near=mods.vcser_nearby
local oldCopy=near.copy
local oldNative=vise.native.call
local hpReads,nearReads=0,0
near.copy=function()nearReads+=1;return {attacker},false end
vise.native.call=function(n,s,a,...)
    if n=="ENTITY::GET_ENTITY_HEALTH" and a==owner then hpReads+=1 end
    return oldNative(n,s,a,...)
end
local sharedFrame={}
local one={owner=owner,ped=guard,protection_frame=sharedFrame,proactive=true}
local two={owner=owner,center=center,radius=40,members={patrolMember(squad)},protection_frame=sharedFrame,proactive=true}
assert(protect.poll(one,.5) and protect.poll(two,.5))
protect.scan(one);protect.scan(two)
assert(hpReads==1 and nearReads==1,"one owner observation and nearby copy per frame")
local nextFrame={}
one.protection_frame=nextFrame;two.protection_frame=nextFrame
hpNow-=5;source=attacker
assert(protect.poll(one,.5) and protect.poll(two,.5))
assert(one.protection.victims[owner].hurt and two.protection.victims[owner].hurt,"independent damage history")
protect.scan(one);protect.scan(two)
assert(hpReads==2 and nearReads==2,"no cross-frame cache")
assert(one.protection.foes~=two.protection.foes,"no shared threat state")
near.copy=oldCopy;vise.native.call=oldNative;source=nil
-- Disable ambient aggression without disabling confirmed self-defense.
local passive={owner=owner,ped=guard}
protect.configure(passive,{hostile_defense_distance=0,unfriendly_defense_distance=0,police_defense_distance=0},false)
attitude=5;wanted=2;cop=true;inFight=false;candidates={attacker};sample=0
protect.poll(passive,.5);assert(#protect.scan(passive)==0,"disabled proactive distance rules")
inFight=true;sample=0;protect.poll(passive,.5)
assert(protect.pick(protect.scan(passive),center)==attacker,"confirmed attack still protected")
inFight=false;attitude=3;wanted=0;cop=false
-- Stalled patrol routes are replaced before their normal 16-second expiry.
local stuck=patrolMember(squad)
stuck.goal={x=115,y=200,z=30}
local stuckZone={owner=owner,cast=cast,center=center,radius=40,scan_timer=0,
    members={stuck}}
local oldGoal=stuck.goal
backup.tick(stuckZone,.7)
backup.tick(stuckZone,3)
backup.tick(stuckZone,3.2)
assert(stuck.goal~=oldGoal,"replace blocked patrol leg")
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
local function carCall(name,sig,a,b,c,d,e,...)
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
        assert(a==driver and b==car and c==(waypoint or ownerX));drives+=1
    end
    return call(name,sig,a,b,c,d,e)
end
vise.native.call=carCall
cast.spawn_async=function(_,opts,cb)cb(driver)end
cast.cleanup=function()end
mods.npc_director.clear_tasks=function()end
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
seats[1]=guard;ch.tick(ride,1);assert(drives==1)
waypoint=500;ch.tick(ride,1);assert(drives==2,"route update")
-- A new guard joining an already running route must not be left behind.
local oldEscort=escort
escort=nil;ch.tick(ride,1)
seats[1]=nil;escort={ped=guard,mode="follow",state="active"};speed=10
ch.tick(ride,1)
assert(not ride.route and ride.braking and drives==2,"halt for newly hired escort")
speed=0;ch.tick(ride,1)
ch.command(ride,"drive")
for i=1,30 do ch.tick(ride,1) end
assert(not ride.route and ride.ai_status=="Bodyguard boarding timed out","bounded waiting for escort")
escort=oldEscort;seats[1]=guard
ch.command(ride,"drive");ch.tick(ride,1);assert(drives==3,"resume after escort boards")
speed=10;waypoint=nil;ch.tick(ride,1);assert(brakes>0)
speed=0;ch.tick(ride,1)
seats[0]=nil;ownerX=170;ch.command(ride,"pickup");ch.tick(ride,1);assert(drives==4,"pickup")
ownerX=100;ch.tick(ride,1);assert(not ride.route and ride.ai_status=="Arrived. Waiting")
speed=10;ch.command(ride,"dismiss");ch.tick(ride,1);assert(leaves==0)
speed=0;ch.tick(ride,1);assert(leaves==1)
seats[-1]=nil;assert(ch.tick(ride,1))
local hp,writes,leaveCount,departures,ignore=60,0,0,0,false
local ambulance=string.rep("a",16)
local medic=string.rep("m",16)
local ax,mx,seated,siren=130,130,false,false
mods.vise_helpers={model_hash64=function()return "model" end,set_entity_health=function(p,n)
    assert(p==owner and not seated and mx==100)
    writes+=1;if not ignore then hp=n end;return true
end}
mods.vcser_vehicle_spawn.match=function()return ambulance end
mods.vcser_vehicle_spawn.snapshot=function()return {center={x=100,y=200,z=30},list={}} end
cast.spawn_async=function(_,opts,cb)cb(medic)end
vise.native.call=function(n,s,a,b,c,d,e,...)
    if n=="ENTITY::GET_ENTITY_HEALTH" then return hp end
    if n=="ENTITY::GET_ENTITY_MAX_HEALTH" then return 100 end
    if n=="ENTITY::GET_ENTITY_COORDS" then return a==ambulance and ax or (a==medic and mx or 100),200,30 end
    if n=="VISE::_CREATE_VEHICLE" then ax=130;mx=130;return 1 end
    if n=="ENTITY::GET_ENTITY_MODEL" then return "model" end
    if n=="VEHICLE::IS_VEHICLE_SEAT_FREE" then return not seated end
    if n=="VEHICLE::GET_PED_IN_VEHICLE_SEAT" then return seated and medic or nil end
    if n=="PED::SET_PED_INTO_VEHICLE" then seated=true end
    if n=="PED::IS_PED_IN_ANY_VEHICLE" then return a==medic and seated end
    if n=="VEHICLE::SET_VEHICLE_SIREN" then siren=b end
    if n=="ENTITY::GET_ENTITY_SPEED" then return 0 end
    if n=="TASK::TASK_VEHICLE_DRIVE_TO_COORD" then assert(seated);ax=108;mx=108 end
    if n=="TASK::TASK_LEAVE_ANY_VEHICLE" then leaveCount+=1;seated=false end
    if n=="TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY" then mx=100 end
    if n=="TASK::TASK_ENTER_VEHICLE" then assert(b==ambulance and d==-1);seated=true end
    if n=="TASK::TASK_VEHICLE_DRIVE_WANDER" then assert(seated and not siren);departures+=1;ax=180 end
    return call(n,s,a,b,c,d,e)
end
mods.world_nav.add_entity_blip=function(p,style)added+=1;return added end
local med=(function() ${mod("medical")} end)()
local function medical(cancel)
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
            if ready then assert(hp==100);charged=true end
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
local service={id="bodyguard",price=500,duration=600,flex_time=true,armor_fee=300,rifle_fee=500}
local q=assert(Order.quote(service,1,1,1))
assert(q.price==500 and q.duration==600 and q.transport=="Auto")
local q2=assert(Order.quote(service,2,2,1))
assert(q2.price==1300 and q2.duration==1200 and q2.gear.armor and not q2.gear.rifle)
local q3=assert(Order.quote(service,3,4,1))
assert(q3.price==2300 and q3.duration==1800 and q3.gear.rifle and q3.gear.armor)
assert(q.price==500 and not q.gear.armor and service.price==500,"quotes must be independent")
assert(not Order.quote(service,0,1,1))
assert(not Order.quote(service,1,5,1))
service.armor_fee=-5;assert(not Order.quote(service,1,2,1));service.armor_fee=300
local backup={id="backup",price=2500,duration=600,flex_time=true,transports={"40 m","60 m","90 m"}}
local b=assert(Order.quote(backup,3,1,3))
assert(b.price==7500 and b.duration==1800 and b.transport=="90 m" and not b.gear)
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
local playerDead=false
local stoppedOrders=0
local opening=true
local ready=false
local fail=false
local function noOp() end
local vise={
    native={available=function()return true end,handle_valid=function()return true end,
        call=function(n,s,a,b)
            if n=="PLAYER::PLAYER_PED_ID" then return owner end
            if n=="ENTITY::DOES_ENTITY_EXIST" then return true end
            if n=="PED::IS_PED_DEAD_OR_DYING" then return playerDead and a==owner end
            if n=="VISE::_ADD_CASH" then
                assert(a==0x545AA73A,"bank only")
                if b~=0 then table.insert(debits,b); funds+=b end
                return funds
            end
        end},
    gameui={available=function()return true end,picture_load=function()return "icon" end,
        phone={is_open=function()return true end,app_add=function()return 1 end,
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
modules.vcser_location={of=function()return 0 end}
local function dispatch(c)
    if fail then return false,"Requested equipment unavailable" end
    return ready
end
modules.vcser_bodyguard_ai={begin=function(c)ctxGuard=c;c.mode="follow" end,dispatch=dispatch,tick=noOp,
    stop=function(c)stoppedOrders+=1;if c.cast then c.cast:cleanup("release") end end,
    cancel=function(c)c.cancelled=true end,set_mode=noOp}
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
frame()
assert(row("Bodyguard").detail=="From $500")
assert(row("Chauffeur").detail=="From $175")
select("Bodyguard")
assert(not row("Arrival"),"no transport selection")
assert(row("Duration").value==1 and row("Equipment").value==1)
assert(row("Pay by bank").detail=="$500")
change("Duration",3);change("Equipment",4)
assert(row("Pay by bank").detail=="$2300")
funds=2000;frame();frame()
assert(not row("Pay by bank") and row("Total: $2300") and row("Insufficient bank funds"))
funds=10000;frame();frame()
select("Pay by bank")
assert(ctxGuard.price==2300 and ctxGuard.remaining==1800 and ctxGuard.transport=="Auto" and ctxGuard.gear.rifle)
assert(#debits==0 and funds==10000,"no charge during dispatch")
fail=true;frame();fail=false
assert(#debits==0 and funds==10000,"failed equipment must not charge")
select("Bodyguard")
assert(row("Equipment").value==1 and row("Duration").value==1)
change("Duration",2);change("Equipment",2)
assert(row("Pay by bank").detail=="$1300")
select("Pay by bank")
ready=true;frame();frame()
assert(#debits==1 and debits[1]==-1300 and ctxGuard.remaining==1199.5 and ctxGuard.paid_amount==1300)
select("Services")
select("Backup");change("Duration",3);change("Patrol radius",3)
assert(row("Pay by bank").detail=="$7500")
ready=false;select("Pay by bank")
assert(ctxBackup.price==7500 and ctxBackup.remaining==1800 and ctxBackup.transport=="90 m")
ready=true;frame();frame()
assert(#debits==2 and debits[2]==-7500 and funds==1200 and ctxBackup.paid_amount==7500)
assert(ctxGuard.state=="active" and ctxBackup.state=="active")
-- Death ends paid orders. An unresolved asynchronous NPC must be drained
-- without ever running the retired dispatch or issuing a new bank debit.
playerDead=true;frame();playerDead=false;frame()
funds=10000;ready=false
select("Bodyguard");select("Pay by bank")
local retired=ctxGuard
local latePed=string.rep("l",16)
retired.spawn_result={ped=latePed}
assert(not retired.is_friendly(latePed),"unadopted candidate must pass active dispatch validation")
retired.spawn_result=nil
local left=8
local released=0
retired.cast={pending_count=function()return left>0 and 1 or 0 end,
    tick=function()
        left-=1
        if left==0 then
            retired.spawn_result={ped=latePed}
            assert(retired.is_friendly(latePed),"retiring late NPC is friendly until release")
        end
    end,
    cleanup=function()released+=1 end}
local beforeStop=stoppedOrders
playerDead=true;frame()
assert(retired.cancelled and released==0 and stoppedOrders==beforeStop,"retire pending NPC instead of dropping director")
playerDead=false;frame()
select("Bodyguard");select("Pay by bank")
assert(ctxGuard==retired and #debits==2,"no overlapping dispatch during retirement")
ready=true
for i=1,10 do frame() end
assert(released==1 and stoppedOrders==beforeStop+1 and #debits==2,"late spawn drained and released without payment")
return "Phone checkout, bank checks and retired spawn cleanup OK"
`,"checkout",true)
console.log(await checkout())
