-- Owner loss cleanup. Stop issuing service work, but observe already accepted
-- asynchronous requests for a bounded time. Never delete an inferred entity.
local NPC=require("npc_director")
local Cleanup={}
function Cleanup.drain_cast(cast,dt)
    if not cast then return true end
    -- VISE 0.5.0 Director has pending_count but no cancel-before-submit API.
    -- The pinned Lua implementation exposes these two stages. If a later
    -- version changes that structure, fail closed and let cleanup release it.
    if type(cast.pending_count)~="function" then return true end
    local count=cast:pending_count()
    if count==0 then return true end
    if type(cast._pending)~="table" or #cast._pending~=count then return true end
    for _,r in ipairs(cast._pending) do
        if type(r)~="table" or (r.stage~="request_model" and r.stage~="wait_ped")
            or type(r.hash64)~="string" then return true end
    end
    local keep={}
    for _,r in ipairs(cast._pending) do
        if r.stage=="wait_ped" then table.insert(keep,r)
        else NPC.release_model(r.hash64) end
    end
    cast._pending=keep
    if #keep==0 then return true end
    cast:tick(dt)
    return cast:pending_count()==0
end
function Cleanup.drain_vehicle(ctx,dt,spawn,before,point,model,distant)
    if not before or not point or not model then return true end
    ctx.cleanup_vehicle_age=(ctx.cleanup_vehicle_age or 0)+dt
    if ctx.cleanup_vehicle_age>=12 then return true end
    ctx.cleanup_vehicle_poll=(ctx.cleanup_vehicle_poll or 0)+dt
    if ctx.cleanup_vehicle_poll<.25 then return false end
    ctx.cleanup_vehicle_poll=0
    if ctx.cleanup_vehicle_abandoned then return false end
    local after=spawn.snapshot(ctx.owner)
    if not after then return false end
    local h,why=spawn.match(before,after,point,model,distant)
    if why then ctx.cleanup_vehicle_abandoned=true;return false end
    if h and h==ctx.cleanup_vehicle_candidate then return true,h end
    ctx.cleanup_vehicle_candidate=h
    return false
end
return Cleanup
