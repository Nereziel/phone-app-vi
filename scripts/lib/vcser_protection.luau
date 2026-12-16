-- Shared defensive policy. Each order owns its evidence and its patrol boundary.
local NPC = require("npc_director")
local Location = require("vcser_location")
local Nearby = require("vcser_nearby")
local Protection = {}
-- One validated settings snapshot per order. Defaults preserve existing behavior.
local function bounded(value,default,lo,hi)
    local n=tonumber(value)
    if not n or n~=n or math.abs(n)==math.huge then return default end
    return math.clamp(n,lo,hi)
end
function Protection.configure(ctx,config,backup)
    local regroup=bounded(config.bodyguard_regroup_distance,35,15,80)
    ctx.ai_settings={
        defense_radius=bounded(config.bodyguard_defense_radius,30,10,30),
        hold_radius=bounded(config.bodyguard_hold_radius,18,8,30),
        regroup_distance=regroup,
        regroup_resume=math.min(regroup-3,bounded(config.bodyguard_regroup_resume,18,5,50)),
        lost_distance=math.max(regroup+20,bounded(config.bodyguard_lost_distance,180,60,300)),
        lost_timeout=bounded(config.bodyguard_lost_timeout,15,5,60),
        stuck_timeout=bounded(backup and config.backup_stuck_timeout or config.bodyguard_stuck_timeout,6,3,15),
        team_size=math.floor(bounded(config.backup_team_size,4,2,6)),
        responders=math.floor(bounded(config.backup_responders_per_target,2,1,6)),
        hostile_distance=bounded(config.hostile_defense_distance,18,0,25),
        unfriendly_distance=bounded(config.unfriendly_defense_distance,8,0,15),
        pursuit_distance=bounded(config.police_defense_distance,22,0,25),
        retreat_health=bounded(config.retreat_health_percent,25,5,50)/100,
    }
    ctx.ai_settings.responders=math.min(ctx.ai_settings.team_size,ctx.ai_settings.responders)
    ctx.proactive=config.proactive_defense~=false
    ctx.defend_wanted_police=config.defend_wanted_police~=false
    if backup then
        if config.backup_proactive_defense~=nil then ctx.proactive=config.backup_proactive_defense~=false end
        if config.backup_defend_wanted_police~=nil then ctx.defend_wanted_police=config.backup_defend_wanted_police~=false end
    end
end
function Protection.setting(ctx,key,default)
    local value=ctx.ai_settings and ctx.ai_settings[key]
    return if value~=nil then value else default
end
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
local function boundary(ctx)
    if ctx.center then return ctx.center,ctx.radius end
    if ctx.mode=="hold" then return ctx.hold_point or pos(ctx.ped),Protection.setting(ctx,"hold_radius",18) end
    return nil,Protection.setting(ctx,"defense_radius",30)
end
local function within(ctx,h)
    local p=pos(h)
    if not p then return false end
    local center,radius=boundary(ctx)
    local id=Location.of(h)
    if id==nil then return false end
    if ctx.center then return id==0 and dist(p,center)<=radius end
    if center then return id==Location.of(ctx.ped) and dist(p,center)<=radius end
    return (id==Location.of(ctx.owner) and dist(p,pos(ctx.owner))<=radius)
        or (ctx.ped and id==Location.of(ctx.ped) and dist(p,pos(ctx.ped))<=radius)
end
Protection.within=within
function Protection.forget(ctx,h)
    if ctx.protection and ctx.protection.foes then ctx.protection.foes[h]=nil end
end
-- Retain separate confirmed evidence per victim. A fresh attack on a
-- teammate must not overwrite remembered evidence of an attack on the owner.
local function best_confirmed(ctx,confirmed,now,victims)
    local best,victim,evidence
    for v,info in pairs(confirmed) do
        if info.expires<=now or (victims and not victims[v]) then
            confirmed[v]=nil
        else
            local rank=if v==ctx.owner then 1 else 2
            if not best or rank<best or (rank==best and v<victim) then
                best,victim,evidence=rank,v,info
            end
        end
    end
    return best,victim,evidence
end

function Protection.drop_victim(ctx,victim)
    local s=ctx.protection
    if not s then return end
    for h,foe in pairs(s.foes) do
        local confirmed=foe.confirmed or {}
        confirmed[victim]=nil
        if foe.victim==victim then
            local rank,v,info=best_confirmed(ctx,confirmed,s.now,nil)
            if rank then
                foe.rank,foe.victim,foe.expires,foe.reason=rank,v,info.expires,info.reason
            else
                s.foes[h]=nil
            end
        end
    end
end

local function victim_allowed(ctx,v,p)
    if not p then return false end
    local center,radius=boundary(ctx)
    if center and dist(p,center)>radius then return false end
    if ctx.center then return Location.of(v)==0 end
    if ctx.mode=="hold" and v==ctx.owner then
        local id=Location.of(ctx.ped)
        return id~=nil and id==Location.of(v)
    end
    return true
end
-- The customer's story companions and other paid services are never targets,
-- even when the game reports a hostile task or old damage from them.
function Protection.friendly(ctx,h)
    if not handle(h) then return false end
    if h==ctx.owner or h==ctx.ped then return true end
    if ctx.is_friendly and ctx.is_friendly(h) then return true end
    for _,m in ipairs(ctx.members or {}) do if h==m.ped then return true end end
    if handle(ctx.party) and read("PED::IS_PED_GROUP_MEMBER","h,h,b->b",h,ctx.party,false)==true then return true end
    local side=read("PED::GET_PED_RELATIONSHIP_GROUP_HASH","h->u32",ctx.owner)
    local other=read("PED::GET_PED_RELATIONSHIP_GROUP_HASH","h->u32",h)
    return type(side)=="number" and side~=0 and type(other)=="number" and side%4294967296==other%4294967296
end
local function eligible(ctx,h)
    if not live(h) or Protection.friendly(ctx,h) then return false end
    if read("PED::IS_PED_A_PLAYER","h->b",h)~=false then return false end
    return within(ctx,h)
end

-- Share only raw, read-only observations within a single main script tick.
-- Never share threat rankings, damage history, faction decisions or task state.
-- The main loop supplies a fresh frame; standalone callers read independently.
local function shared(ctx,kind,v,fn)
    local frame=ctx.protection_frame
    if not frame then return fn() end
    frame[kind]=frame[kind] or {}
    local cached=frame[kind][v]
    if not cached then
        cached=fn()
        frame[kind][v]=cached
    end
    return cached
end
local function sample_raw(v)
    if not live(v) then return {alive=false} end
    local hp=read("ENTITY::GET_ENTITY_HEALTH","h->i32",v)
    local flag=read("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ANY_PED","h->b",v)==true
    local melee=read("PED::GET_MELEE_TARGET_FOR_PED","h->h",v)
    if not handle(melee) then melee=nil end
    return {alive=true,hp=hp,flag=flag,melee=melee}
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
    s.nextCheck=s.now+0.15
    ctx.party=shared(ctx,"party",ctx.owner,function()
        return {value=read("PED::GET_PED_GROUP_INDEX","h->h",ctx.owner)}
    end).value
    local urgent=false
    local function sample(v)
        local old=s.victims[v] or {}
        local raw=shared(ctx,"samples",v,function() return sample_raw(v) end)
        if not raw.alive then s.victims[v]=nil; return end
        local hp,flag,melee=raw.hp,raw.flag,raw.melee
        local hurt=(type(hp)=="number" and type(old.hp)=="number" and hp<old.hp)
            or (flag and old.flag==false)
        local info={hp=hp,flag=flag,melee=melee,hurt=hurt}
        if hurt then
            info.source=shared(ctx,"sources",v,function()
                local src=read("ENTITY::_GET_ENTITY_MOST_RECENT_DAMAGER","h->h",v)
                return {value=handle(src) and read("ENTITY::IS_ENTITY_A_PED","h->b",src)==true and src or nil}
            end).value
        end
        if hurt or (melee and melee~=old.melee) then urgent=true end
        s.victims[v]=info
    end
    sample(ctx.owner)
    if ctx.ped then sample(ctx.ped) end
    for _,m in ipairs(ctx.members or {}) do
        sample(m.ped)
    end
    s.wide=urgent or s.now>=s.nextArea
    if s.wide then
        s.nextArea=s.now+0.45
        return true
    end
    return ctx.proactive==true or next(s.foes)~=nil
end

function Protection.scan(ctx)
    local s=ctx.protection
    if not s then return {} end
    local candidates,victims={},{}
    local ownerPos=pos(ctx.owner)
    local wanted=ctx.proactive and ctx.defend_wanted_police~=false and read("PLAYER::GET_PLAYER_WANTED_LEVEL","h->i32",ctx.owner)
    local function add(h)
        if handle(h) then candidates[h]=true end
    end
    local out=buffer.create(16)
    local function probe(p,dx,dy)
        if read("PED::GET_CLOSEST_PED","v3,f32,b,b,buf,b,b,b,b->b",
            p.x+dx,p.y+dy,p.z,9,true,true,out,false,false,false,false)==true then
            add(buffer.readstring(out,0,16))
        end
    end
    -- The complete bounded player-nearby list is more useful than repeatedly
    -- asking only for the closest ped. Remote team posts still need local probes.
    local playerList,full
    if s.wide and victim_allowed(ctx,ctx.owner,ownerPos) then
        local snapshot=shared(ctx,"nearby",ctx.owner,function()
            local list,saturated=Nearby.copy(ctx.owner,"ped")
            return {list=list,full=saturated}
        end)
        playerList,full=snapshot.list,snapshot.full
        s.playerListComplete=playerList~=nil and not full and #playerList>0
        if playerList then for _,h in ipairs(playerList) do add(h) end end
    elseif s.wide then
        s.playerListComplete=false
    end
    for victim,info in pairs(s.victims) do
        local p=victim==ctx.owner and ownerPos or pos(victim)
        if victim_allowed(ctx,victim,p) then
            victims[victim]=info
            add(info.melee)
            add(info.source)
            local covered=s.playerListComplete and ownerPos and dist(p,ownerPos)<=25
                and (victim==ctx.owner or Location.together(ctx.owner,victim,ownerPos,p))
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
            elseif victim==ctx.owner then
                -- Keep one cheap immediate probe between wide snapshots.
                probe(p,0,0)
            end
        end
    end
    if s.wide then
        -- Store only this area snapshot, not the subsequently added old foes.
        s.area=table.clone(candidates)
    elseif s.area then for h in pairs(s.area) do add(h) end end
    for h in pairs(s.foes) do add(h) end
    local result={}
    local identified=false
    for h in pairs(candidates) do
        local old=s.foes[h]
        if eligible(ctx,h) then
            local confirmed=old and old.confirmed or {}
            local fresh={}
            local melee=read("PED::GET_MELEE_TARGET_FOR_PED","h->h",h)
            for v,info in pairs(victims) do
                local evidence
                if info.source==h then evidence="damage"
                elseif info.hurt and not info.source and read("ENTITY::HAS_ENTITY_BEEN_DAMAGED_BY_ENTITY","h,h,b,b->b",v,h,true,false)==true then
                    evidence="damage pair"
                elseif melee==v then evidence="melee"
                elseif read("PED::IS_PED_IN_COMBAT","h,h->b",h,v)==true then evidence="combat" end
                if evidence then
                    confirmed[v]={expires=s.now+3,reason=evidence}
                    fresh[v]=true
                    if v==ctx.owner then identified=true end
                end
            end
            local best,victim,proof=best_confirmed(ctx,confirmed,s.now,victims)
            local reason=proof and proof.reason
            -- Re-evaluate ambient hostility every pass, without carrying it
            -- past the end of a pursuit or a relationship change.
            if not best and ctx.proactive and victims[ctx.owner] then
                local d=dist(ownerPos,pos(h))
                local relation=read("PED::GET_RELATIONSHIP_BETWEEN_PEDS","h,h->u32",h,ctx.owner)
                local pursuit=Protection.setting(ctx,"pursuit_distance",22)
                local hostile=Protection.setting(ctx,"hostile_distance",18)
                local unfriendly=Protection.setting(ctx,"unfriendly_distance",8)
                if type(wanted)=="number" and wanted>0 and pursuit>0 and d<=pursuit
                    and read("PED::_IS_PED_A_COP","h->b",h)==true then
                    best,reason,victim=3,"pursuit",ctx.owner
                elseif (relation==5 and hostile>0 and d<=hostile) or (relation==4 and unfriendly>0 and d<=unfriendly) then
                    best,reason,victim=3,"hostile relation "..relation,ctx.owner
                end
            end
            if best then
                if not old or old.rank~=best then
                    vise.log("Vice protection: "..(ctx.center and "backup" or "guard").." "..reason.." against "..(victim==ctx.owner and "customer" or "team"))
                end
                local expires=proof and proof.expires or s.now+3
                local stale=best<=2 and not fresh[victim]
                s.foes[h]={rank=best,expires=expires,victim=victim,confirmed=confirmed,reason=reason,stale=stale}
                table.insert(result,{ped=h,rank=best,position=pos(h),stale=stale})
            else s.foes[h]=nil end
        else s.foes[h]=nil end
    end
    if victims[ctx.owner] and victims[ctx.owner].hurt and not identified then
        vise.log("Vice protection: "..(ctx.center and "backup" or "guard").." hit without confirmed attacker")
    end
    return result
end

function Protection.pick(enemies,p,previous,assigned)
    local target,score=nil,math.huge
    for _,e in ipairs(enemies) do
        local count=assigned and assigned[e.ped] or 0
        -- Priority is absolute: even a large team must not prefer ambient
        -- hostility over confirmed attacks just because a target has responders.
        local cost=count*200+dist(p,e.position)-(previous==e.ped and 12 or 0)+(e.stale and 50 or 0)
        if not target or e.rank<target.rank or (e.rank==target.rank and
            (cost<score or (cost==score and e.ped<target.ped))) then
            score=cost;target=e
        end
    end
    if target then return target.ped,target.rank end
end

function Protection.engage(ctx,ped,h)
    if not live(ped) or not eligible(ctx,h) then return false end
    if read("PED::IS_PED_IN_COMBAT","h,h->b",ped,h)==true then return true end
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
    -- Engine scripts may reset the law behavior after dispatch.
    ctx.lawConfigured=call("LAW::_SET_MISSION_ENTITY_BEHAVIOUR","h,i32->",ped,0)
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
    if call("ENTITY::SET_ENTITY_CAN_BE_DAMAGED_BY_RELATIONSHIP_GROUP","h,b,u32->",ped,false,side) then
        ctx.shield=side
    end
    ctx.hostileRelation=type(relation)=="number" and relation>=4
    local matched=group(ped)==desired and group(ped,true)==desired
        and type(relation)=="number" and relation>=0 and relation<=2
    return matched,side,desired,relation
end

-- A faction readback alone cannot cancel a combat task installed by the
-- engine. Check explicit combat with a friendly, not just aiming or stray hits.
-- See Kerosene's in-game loyalty research; use VISE's named 1.0.2.1 natives.
function Protection.watchdog(ctx,link,dt)
    local w=link.loyalty or {now=0,nextCheck=0,nextReset=0,turns={}}
    link.loyalty=w
    w.now+=dt
    if w.now<w.nextCheck then return w.blocked and "paused" or nil end
    w.nextCheck=w.now+0.25
    local ped=link.ped
    local target=read("PED::GET_CURRENT_TARGET_FOR_PED","h->h",ped)
    local hostile=read("PED::IS_PED_IN_COMBAT","h,h->b",ped,ctx.owner)==true
    if not hostile and handle(target) and target~=ped and Protection.friendly(ctx,target) then
        hostile=read("PED::IS_PED_IN_COMBAT","h,h->b",ped,target)==true
    end
    if not hostile then
        w.blocked=false
        return nil
    end
    w.blocked=true
    if w.now>=w.nextReset then
        w.nextReset=w.now+1
        local recent={}
        for _,t in ipairs(w.turns) do if w.now-t<=30 then table.insert(recent,t) end end
        table.insert(recent,w.now)
        w.turns=recent
        NPC.clear_tasks(ped,false)
        Protection.align(link)
        if handle(target) and Protection.friendly(ctx,target) then Protection.forget(ctx,target) end
        vise.log("Vice protection: friendly combat interrupted ("..#recent.."/3)")
        if #recent>=3 then return "lost" end
    end
    return "paused"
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
vise.log("Vice protection v10 loaded")
return Protection
