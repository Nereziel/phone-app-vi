-- Shared pedestrian staging. Always start outside, well away from the order.
-- A road is preferred; outdoor remote areas may use a distant navmesh point.
-- No teleport or spawning inside a building as a fallback.
local Road=require("vcser_road")
local Location=require("vcser_location")
local Arrival={}
local function finite(n)
    return type(n)=="number" and n==n and math.abs(n)<1000000
end
local function read(n,s,...)
    local ok,a,b,c=pcall(vise.native.call,n,s,...)
    if ok then return a,b,c end
end
local function dist(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
local function horizontal(a,b)
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
end
local function nav(p,probe)
    local x,y,z=read("PATH::_FIND_CLOSEST_NAVMESH_POINT","v3,f32,i32->v3",p.x,p.y,p.z,probe,0)
    if not (finite(x) and finite(y) and finite(z)) or (x==0 and y==0 and z==0) then return nil end
    local q={x=x,y=y,z=z}
    if dist(p,q)>probe or math.abs(z-p.z)>3 then return nil end
    return q
end
function Arrival.foot(center,interior,avoid,post,customer)
    if not center or interior==nil then return nil end
    local out=buffer.create(16)
    local function clear(q)
        if not q or Location.at(q)~=0 then return false end
        local d=horizontal(center,q)
        if d<50 or d>150 or (customer and (horizontal(customer,q)<50 or horizontal(customer,q)>150)) or math.abs(q.z-center.z)>(interior==0 and 5 or 24) then return false end
        if post and dist(post,q)<12 then return false end
        for _,p in ipairs(avoid or {}) do if dist(p,q)<7 then return false end end
        return read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
            q.x,q.y,q.z,3.0,true,true,out,false,false,false,false)==false
    end
    local start=math.random(0,7)
    for _,radius in ipairs({58,75,95,120,140}) do
        for i=0,7 do
            local angle=((start+i)%8)*math.pi/4
            local r=Road.nearest({x=center.x+radius*math.cos(angle),y=center.y+radius*math.sin(angle),z=center.z})
            if r and Location.at(r)==0 then
                -- Try the sides of the road, not the lane itself.
                for _,side in ipairs({4.5,-4.5,7,-7}) do
                    local q=nav({x=r.x-math.sin(r.heading)*side,y=r.y+math.cos(r.heading)*side,z=r.z},4)
                    if clear(q) then return q end
                end
            end
        end
    end
    if interior~=0 then return nil end
    for _,radius in ipairs({58,75,95,120,140}) do
        for i=0,7 do
            local angle=((start+i)%8)*math.pi/4
            local q=nav({x=center.x+radius*math.cos(angle),y=center.y+radius*math.sin(angle),z=center.z},5)
            if clear(q) then return q end
        end
    end
end
return Arrival
