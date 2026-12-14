-- Shared road probes for dispatched vehicles.
local VehicleSpawn = require("vcser_vehicle_spawn")
local Location = require("vcser_location")
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1000000
end
local function distance(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function read(name,sig,...)
    local ok,result=pcall(vise.native.call,name,sig,...)
    if ok then return result end
end
local function road(p)
    -- Output buffers are aligned by the VISE bridge, not raw pointers.
    local v, h = buffer.create(16), buffer.create(4)
    local yes = read("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING","v3,buf,buf,i32->b",
        p.x,p.y,p.z,v,h,1)
    if yes ~= true then return nil end
    local r = {x=buffer.readf32(v,0),y=buffer.readf32(v,4),z=buffer.readf32(v,8),
        heading=buffer.readf32(h,0)}
    if not (finite(r.x) and finite(r.y) and finite(r.z) and finite(r.heading)) then return nil end
    if distance(r,p)>30 then return nil end
    return r
end
local function choose_spawn(snapshot,model,distant)
    local p=snapshot.center
    -- Keep the road node within the nearby-list observation radius.
    local start=math.random(0,7)
    local ring,minDist,maxDist=30,22,35
    if distant then ring,minDist,maxDist=54,50,55 end
    for i=0,7 do
        local a=((start+i)%8)*math.pi/4
        local q=road({x=p.x+ring*math.cos(a),y=p.y+ring*math.sin(a),z=p.z})
        if q and distance(q,p)>=minDist and distance(q,p)<=maxDist and math.abs(q.z-p.z)<6
            and Location.at(q)==0 and VehicleSpawn.clear_at(snapshot,q,model) then return q end
    end
end
-- Waypoint routing: choose a bounded exterior road point, then prefer the
-- engine's roadside candidate when its coordinates can be validated.
local function acceptable(q,p)
    return q and finite(q.x) and finite(q.y) and finite(q.z)
        and (q.x~=0 or q.y~=0 or q.z~=0) and distance(q,p)<=30
        and math.abs(q.z-p.z)<=4 and Location.at(q)==0
end
local function side_of_road(node,p)
    local v,h=buffer.create(16),buffer.create(4)
    if read("PATH::_GET_POSITION_BY_SIDE_OF_ROAD_USING_HEADING","v3,f32,buf,buf->b",
        node.x,node.y,node.z,node.heading,v,h)~=true then return nil end
    -- Heading input is radians; the returned heading is degrees. Only
    -- coordinates are used in the existing native route task.
    local q={x=buffer.readf32(v,0),y=buffer.readf32(v,4),z=buffer.readf32(v,8)}
    if finite(buffer.readf32(h,0)) and acceptable(q,p) and distance(q,node)<=12 then
        q.roadside=true
        return q
    end
end
local function destination(p)
    if not p or not finite(p.x) or not finite(p.y) or not finite(p.z) then return nil end
    local best=road(p)
    if not acceptable(best,p) then
        best=nil
        local cost=math.huge
        for _,radius in ipairs({12,24}) do
            for i=0,7 do
                local a=i*math.pi/4
                local q=road({x=p.x+radius*math.cos(a),y=p.y+radius*math.sin(a),z=p.z})
                if acceptable(q,p) then
                    local d=distance(q,p)
                    if d<cost then best,cost=q,d end
                end
            end
        end
    end
    if best then return side_of_road(best,p) or best end
end
return {nearest=road, spawn=choose_spawn,destination=destination,side_of_road=side_of_road}
