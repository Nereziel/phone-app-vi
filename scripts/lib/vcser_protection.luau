-- Shared defensive policy. Each order owns its evidence and its patrol boundary.
local NPC = require("npc_director")
local Location = require("vcser_location")
local Nearby = require("vcser_nearby")
local Protection = {}
-- Distinguish confirmed aggression from weaker relationship-only evidence.
local ESCORT_THREAT_RADIUS, HOSTILE_RADIUS, UNFRIENDLY_RADIUS = 60,45,25
local function read(name,sig,...)
    local ok,a,b,c=pcall(vise.native.call,name,sig,...)
    if ok then return a,b,c end
end
local zero=string.rep("\0",16)
local function handle(h)
    if type(h)~="string" or #h~=16 or h==zero or not vise.native.handle_valid(h) then return false end
    local b=buffer.fromstring(h)
    for i=0,12,4 do if buffer.readu32(b,i)==0xFFFFFFFF then return false end end
    return true
end
local function live(h)
    return handle(h) and read("ENTITY::DOES_ENTITY_EXIST","h->b",h)==true
        and read("PED::IS_PED_DEAD_OR_DYING","h,b->b",h,true)==false
end
local function pos(h)
    if not handle(h) then return nil end
    local x,y,z=read("ENTITY::GET_ENTITY_COORDS","h,b->v3",h,true)
    local function finite(n) return type(n)=="number" and n==n and math.abs(n)<1000000 end
    if finite(x) and finite(y) and finite(z) then return {x=x,y=y,z=z} end
end
local function dist(a,b)
    if not a or not b then return math.huge end
    return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2+(a.z-b.z)^2)
end
-- Fixed posts are independent of the customer's current position.
local function boundary(ctx,view)
    if ctx.center then return ctx.center,ctx.radius end
    if ctx.mode=="hold" then return ctx.hold_point or (view and view.pos or pos)(ctx.ped),18 end
    return nil,ESCORT_THREAT_RADIUS
end
local function within(ctx,h,view)
    local position=view and view.pos or pos
    local interior=view and view.interior or Location.of
    local p=position(h)
    if not p then return false end
    local center,radius=boundary(ctx,view)
    local id=interior(h)
    if id==nil then return false end
    if ctx.center then return Location.in_zone(ctx,p,id,0) end
    if center then return id==interior(ctx.ped) and dist(p,center)<=radius end
    return (id==interior(ctx.owner) and dist(p,position(ctx.owner))<=radius)
        or (ctx.ped and id==interior(ctx.ped) and dist(p,position(ctx.ped))<=radius)
end
Protection.within=within
function Protection.forget(ctx,h)
    if ctx.protection and ctx.protection.foes then ctx.protection.foes[h]=nil end
end
local function victim_allowed(ctx,v,p,view)
    if not p then return false end
    local interior=view and view.interior or Location.of
    local center,radius=boundary(ctx,view)
    if center and dist(p,center)>radius then return false end
    if ctx.center then return Location.in_zone(ctx,p,interior(v),0) end
    if ctx.mode=="hold" and v==ctx.owner then
        local id=interior(ctx.ped)
        return id~=nil and id==interior(v)
    end
    return true
end
local function is_player(h) return read("PED::IS_PED_A_PLAYER","h->b",h) end
local function melee_target(h) return read("PED::GET_MELEE_TARGET_FOR_PED","h->h",h) end
local function eligible(ctx,h,view)
    if h==ctx.owner or h==ctx.ped or not (view and view.live or live)(h) then return false end
    if ctx.is_friendly and ctx.is_friendly(h) then return false end
    for _,m in ipairs(ctx.members or {}) do if h==m.ped then return false end end
    if (view and view.player or is_player)(h)~=false then return false end
    if handle(ctx.party) and read("PED::IS_PED_GROUP_MEMBER","h,h,b->b",h,ctx.party,false) then return false end
    return within(ctx,h,view)
end
-- Sample each entity field at most once per scan, sharing the immutable
-- observation across protection orders in the same tick where available.
-- Eligibility and liveness are read fresh again when issuing a combat task.
local function scan_view()
    local memo={}
    local function cached(kind,h,fn)
        if h==nil then return nil end
        local bucket=memo[kind]
        if not bucket then bucket={};memo[kind]=bucket end
        local entry=bucket[h]
        if not entry then
            local value
            if type(Nearby.observe)=="function" then value=Nearby.observe(kind,h,function()return fn(h)end)
            else value=fn(h) end
            entry={value=value};bucket[h]=entry
        end
        return entry.value
    end
    return {
        pos=function(h)return cached("protection_position",h,pos)end,
        interior=function(h)return cached("protection_interior",h,Location.of)end,
        live=function(h)return cached("protection_live",h,live)end,
        player=function(h)return cached("protection_player",h,is_player)end,
        melee=function(h)return cached("protection_melee",h,melee_target)end,
    }
end

-- Poll short-lived signals faster than the area scan. Do not clear the game's
-- damage flags: other scripts and simultaneous orders can need the same event.
function Protection.poll(ctx,dt)
    local s=ctx.protection
    if not s then
        s={now=0,nextCheck=0,nextArea=0,victims={},foes={}}
        ctx.protection=s
    end
    s.now+=dt
    if s.now<s.nextCheck then return false end
    -- Higher sampling cadence while a known threat is present; idle stays cheap.
    s.nextCheck=s.now+(next(s.foes) and 0.075 or 0.15)
    ctx.party=read("PED::GET_PED_GROUP_INDEX","h->h",ctx.owner)
    local urgent=false
    local sampled={}
    local function sample(v)
        if not v or sampled[v] then return end
        sampled[v]=true
        local old=s.victims[v] or {}
        if not live(v) then s.victims[v]=nil; return end
        local hp=read("ENTITY::GET_ENTITY_HEALTH","h->i32",v)
        local flag=read("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED","h->b",v)==true
        local melee=read("PED::GET_MELEE_TARGET_FOR_PED","h->h",v)
        if not handle(melee) then melee=nil end
        local hurt=(type(hp)=="number" and type(old.hp)=="number" and hp<old.hp)
            or (flag and old.flag==false)
        local info={hp=hp,flag=flag,melee=melee,hurt=hurt}
        if hurt then
            local src=read("ENTITY::_GET_ENTITY_MOST_RECENT_DAMAGER","h->h",v)
            if handle(src) and read("ENTITY::IS_ENTITY_A_PED","h->b",src)==true then info.source=src end
        end
        if hurt or (melee and melee~=old.melee) then urgent=true end
        s.victims[v]=info
    end
    sample(ctx.owner)
    if ctx.ped then sample(ctx.ped) end
    for _,m in ipairs(ctx.members or {}) do sample(m.ped) end
    for v in pairs(s.victims) do if not sampled[v] then s.victims[v]=nil end end
    s.wide=urgent or s.now>=s.nextArea
    if s.wide then
        s.nextArea=s.now+(next(s.foes) and 0.30 or 0.45)
        return true
    end
    return ctx.proactive==true or next(s.foes)~=nil
end

function Protection.scan(ctx)
    local s=ctx.protection
    if not s then return {} end
    local candidates,victims={},{}
    local view=scan_view()
    local ownerPos=view.pos(ctx.owner)
    local wanted=ctx.proactive and ctx.defend_wanted_police~=false and read("PLAYER::GET_PLAYER_WANTED_LEVEL","h->i32",ctx.owner)
    local function add(h)
        if handle(h) then candidates[h]=true end
    end
    local out=buffer.create(16)
    local function probe(p,dx,dy)
        local x,y,z=p.x+dx,p.y+dy,p.z
        local function observe()
            if read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
                x,y,z,9,true,true,out,false,false,false,false)==true then return buffer.readstring(out,0,16) end
        end
        if type(Nearby.observe)=="function" then
            add(Nearby.observe("protection_probe",tostring(x).."|"..tostring(y).."|"..tostring(z),observe))
        else add(observe()) end
    end
    -- The complete bounded player-nearby list is more useful than repeatedly
    -- asking only for the closest ped. Remote team posts still need local probes.
    local playerList,full
    if s.wide and victim_allowed(ctx,ctx.owner,ownerPos,view) then
        playerList,full=Nearby.peds(ctx.owner)
        s.playerListComplete=playerList~=nil and not full and #playerList>0
        if playerList then for _,h in ipairs(playerList) do add(h) end end
    elseif s.wide then
        s.playerListComplete=false
    end
    for victim,info in pairs(s.victims) do
        local p=victim==ctx.owner and ownerPos or view.pos(victim)
        if victim_allowed(ctx,victim,p,view) then
            victims[victim]=info
            add(info.melee)
            add(info.source)
            local covered=s.playerListComplete and ownerPos and dist(p,ownerPos)<=25
            if (s.wide or victim==ctx.owner) and not covered then
                probe(p,0,0)
                for i=0,3 do
                    local a=i*math.pi/2
                    probe(p,5*math.cos(a),5*math.sin(a))
                    if s.wide and victim==ctx.owner then
                        probe(p,16*math.cos(a),16*math.sin(a))
                        probe(p,12*math.cos(a+0.78),12*math.sin(a+0.78))
                    end
                end
                -- Bounded fallback: alternate cardinal and diagonal bearings on
                -- successive wide scans. A nearby list can be unavailable or full.
                -- Do not infer detection of every actor within the radius.
                if s.wide and victim==ctx.owner then
                    local phase=s.farPhase or 0
                    for i=0,3 do
                        local a=(2*i+phase)*math.pi/4
                        for _,radius in ipairs({36,54}) do
                            probe(p,radius*math.cos(a),radius*math.sin(a))
                        end
                    end
                    s.farPhase=1-phase
                end
            elseif victim==ctx.owner then
                -- Keep one cheap immediate probe between wide snapshots.
                probe(p,0,0)
            end
        end
    end
    if s.wide then s.area=candidates
    elseif s.area then for h in pairs(s.area) do add(h) end end
    for h in pairs(s.foes) do add(h) end
    local result={}
    local identified=false
    -- Owner always wins. Once evidence against the owner or a team member is
    -- established there is no need to ask the same candidate about every
    -- remaining victim of equal/lower rank.
    local victimOrder={}
    if victims[ctx.owner] then table.insert(victimOrder,ctx.owner) end
    for v in pairs(victims) do if v~=ctx.owner then table.insert(victimOrder,v) end end
    for h in pairs(candidates) do
        local old=s.foes[h]
        if eligible(ctx,h,view) then
            local best,reason,victim
            for _,v in ipairs(victimOrder) do
                local info=victims[v]
                local evidence
                if info.source==h then evidence="damage"
                elseif info.hurt and not info.source and read("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY","h,h,b,b->b",v,h,true,false)==true then
                    evidence="damage pair"
                elseif view.melee(h)==v then evidence="melee"
                elseif read("PED::IS_PED_IN_COMBAT","h,h->b",h,v)==true then evidence="combat" end
                if evidence then
                    local rank=if v==ctx.owner then 1 else 2
                    best,reason,victim=rank,evidence,v
                    break
                end
            end
            -- Re-evaluate ambient hostility every pass, without
            -- carrying it past the end of a pursuit or a relationship change.
            if not best and ctx.proactive and victims[ctx.owner] and
                not (old and old.rank<=2 and old.expires>s.now) then
                local d=dist(ownerPos,view.pos(h))
                local relation=read("PED::GET_RELATIONSHIP_BETWEEN_PEDS","h,h->u32",h,ctx.owner)
                if type(wanted)=="number" and wanted>0 and d<=22
                    and read("PED::_IS_PED_A_COP","h->b",h)==true then
                    best,reason,victim=3,"pursuit",ctx.owner
                elseif (relation==5 and d<=HOSTILE_RADIUS) or (relation==4 and d<=UNFRIENDLY_RADIUS) then
                    best,reason,victim=3,"hostile relation "..relation,ctx.owner
                end
            end
            if best then
                if best==1 then identified=true end
                if not old or old.rank~=best then
                    vise.log("Vice protection: "..(ctx.center and "backup" or "guard").." "..reason.." against "..(best==1 and "customer" or "team"))
                end
                old={rank=best,expires=s.now+3,victim=victim}
            elseif old and old.rank==3 then
                old=nil
            end
            if old and old.expires>s.now and victims[old.victim] then
                s.foes[h]=old
                local stale=ctx.proactive and not best
                table.insert(result,{ped=h,rank=old.rank,position=view.pos(h),stale=stale})
            else s.foes[h]=nil end
        else s.foes[h]=nil end
    end
    if victims[ctx.owner] and victims[ctx.owner].hurt and not identified then
        vise.log("Vice protection: "..(ctx.center and "backup" or "guard").." hit without confirmed attacker")
    end
    return result
end

function Protection.pick(enemies,p,previous,assigned,limit)
    local target,score=nil,math.huge
    for _,e in ipairs(enemies) do
        local count=assigned and assigned[e.ped] or 0
        if not limit or count<limit then
            local cost=e.rank*1000+count*200+dist(p,e.position)-(previous==e.ped and 5 or 0)+(e.stale and 50 or 0)
            if cost<score or (cost==score and target and e.ped<target.ped) then score=cost;target=e end
        end
    end
    if target then return target.ped,target.rank end
end

function Protection.engage(ctx,ped,h,continuing)
    if not live(ped) or not eligible(ctx,h) then return false end
    local fleeing=read("PED::IS_PED_FLEEING","h->b",ped)==true
    -- Some engine builds report false for combat while the actor is firing.
    -- Shooting is only a continuation signal, never proof of a NEW target.
    -- Respect native aiming, cover, movement and reload rather than restart
    -- the task every scan. The role scheduler bounds retries for idle actors.
    if not fleeing and (read("PED::IS_PED_IN_COMBAT","h,h->b",ped,h)==true
        or (continuing and read("PED::IS_PED_SHOOTING","h->b",ped)==true)) then return true end
    if fleeing then NPC.clear_tasks(ped,false) end
    local registered=pcall(vise.native.call,"PED::REGISTER_TARGET","h,h,b->",ped,h,true)
    local accepted=NPC.set_combat_target(ped,h,{combat_flags=0,threat_response=0})
    vise.log("Vice protection: "..(ctx.center and "backup" or "guard").." register="..tostring(registered).." task="..tostring(accepted))
    return accepted
end
local function call(name,sig,...)
    return pcall(vise.native.call,name,sig,...)
end
local function group(ped,home)
    local hash=read(home and "PED::GET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH"
        or "PED::GET_PED_RELATIONSHIP_GROUP_HASH","h->u32",ped)
    if type(hash)=="number" then return hash%4294967296 end
end

Protection.group=group

-- Faction and pair settings apply to both services. Only the escort joins the party.
function Protection.align(ctx)
    local ped=ctx.ped
    local side=group(ctx.owner)
    if not side or side==0 then return false end
    local current,home=group(ped),group(ped,true)
    if not current or not home then return false end
    ctx.original_group=ctx.original_group or current
    ctx.original_home=ctx.original_home or home
    -- VISE name for 0x0E8BD0B87E6522A1 (ViceHook _SET_PED_LAW_BEHAVIOUR).
    if not ctx.lawConfigured then ctx.lawConfigured=call("LAW::_SET_MISSION_ENTITY_BEHAVIOUR","h,i32->",ped,0) end
    local ally=vise.joaat("rel_player_ally")%4294967296
    local desired=ctx.usePlayerSide and side or ally
    if home~=desired then call("PED::SET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH","h,u32->",ped,desired) end
    if current~=desired then call("PED::SET_PED_RELATIONSHIP_GROUP_HASH","h,u32->",ped,desired) end
    local relation=read("PED::GET_RELATIONSHIP_BETWEEN_PEDS","h,h->u32",ped,ctx.owner)
    if desired~=side and (group(ped)~=desired or group(ped,true)~=desired
        or type(relation)~="number" or relation>2 or relation<0) then
        ctx.usePlayerSide=true
        desired=side
        call("PED::SET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH","h,u32->",ped,side)
        call("PED::SET_PED_RELATIONSHIP_GROUP_HASH","h,u32->",ped,side)
        relation=read("PED::GET_RELATIONSHIP_BETWEEN_PEDS","h,h->u32",ped,ctx.owner)
    end
    if not ctx.pairBlock then
        ctx.pairBlock=call("PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS","h,h,b,b->",ctx.owner,ped,true,false)
    end

    if ctx.shield and ctx.shield~=side then
        if not call("ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP","h,b,u32->",ped,true,ctx.shield) then
            return false,side,desired,relation
        end
        ctx.shield=nil
    end
    if ctx.shield~=side and call("ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP","h,b,u32->",ped,false,side) then
        ctx.shield=side
    end
    ctx.hostileRelation=type(relation)=="number" and relation>=4
    local matched=group(ped)==desired and group(ped,true)==desired
        and type(relation)=="number" and relation>=0 and relation<=2
    return matched,side,desired,relation
end

function Protection.restore(ctx)
    local ped=ctx.ped
    if ctx.pairBlock and handle(ctx.owner) and read("ENTITY::DOES_ENTITY_EXIST","h->b",ctx.owner)==true then
        call("PED::_SET_BLOCK_EVENTS_FOR_BUDDY_PEDS","h,h,b,b->",ctx.owner,ctx.ped,false,false)
    end
    if ctx.shield then
        call("ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP","h,b,u32->",ctx.ped,true,ctx.shield)
    end
    if ctx.original_home then
        call("PED::SET_PED_RELATIONSHIP_GROUP_DEFAULT_HASH","h,u32->",ctx.ped,ctx.original_home)
    end
    if ctx.original_group then
        call("PED::SET_PED_RELATIONSHIP_GROUP_HASH","h,u32->",ctx.ped,ctx.original_group)
    end
end
vise.log("Vice protection v9 loaded")
return Protection
