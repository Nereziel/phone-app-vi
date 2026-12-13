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
${["location","markers"].map(n=>fs.existsSync("scripts/lib/vcser_"+n+".luau")?"mods.vcser_"+n+"=(function()\n"+mod(n)+"\nend)()":"").join("\n")}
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
return "OK"
`,"dispatch",true)
console.log(await test())
