return function(mod,S)
    -- A release reserves one native activation until the current frame is complete.
    -- The native callbacks can read POSITION_LOOKUP. Never invoke them from input or RPC.
    local casts,ready,updating={},{},{}
    local leaving=false
    function S.skill_level_state(exit)
        leaving=exit
        S.skill_exiting=exit
        if exit then
            casts,ready,updating={},{},{}
            if S.reset_impacts then S.reset_impacts() end
            if S.reset_executions then S.reset_executions() end
            if S.reset_spins then S.reset_spins() end
            S.reset_orders()
            S.reset_racks()
            if S.reset_talent_cache then S.reset_talent_cache() end
        end
    end
    function S.skill_binding(unit,career)
        if leaving or not S.C or not Managers.player or not career or not unit or not career._abilities or not career._abilities[1] then return end
        local game=S.C.play_session()
        local state=game and Managers.state
        local storage=state and state.unit_storage
        local id=storage and storage:go_id(unit)
        if not id or storage:unit(id)~=unit or not GameSession.game_object_exists(game,id)
            or not Unit.alive(unit) or not S.owns_combat(unit) or career._unit~=unit or career._career_name~=S.name
            or ScriptUnit.has_extension(unit,"career_system")~=career
            or not ScriptUnit.has_extension(unit,"buff_system") then return end
        return game,storage,id,state.network
    end
    local function job(unit,career,cost)
        local game,storage,id,net=S.skill_binding(unit,career)
        if game then return {unit=unit,career=career,cost=cost,game=game,storage=storage,id=id,net=net,ability=career._abilities[1]} end
    end
    local function valid(v)
        if leaving or not Managers.state or Managers.state.network~=v.net or Managers.state.unit_storage~=v.storage
            or S.C.play_session()~=v.game or v.storage:unit(v.id)~=v.unit then return false end
        local game,_,id=S.skill_binding(v.unit,v.career)
        return game==v.game and id==v.id and v.career._abilities and v.career._abilities[1]==v.ability
    end
    function S.clear_skill_jobs(unit)
        casts[unit],ready[unit]=nil,nil
    end
    function S.cast_pending(unit) return casts[unit]~=nil end
    function S.reserve_cast(unit,career,cost)
        if casts[unit] then return false end
        local v=job(unit,career,cost)
        if not v then return false end
        if cost>0 then casts[unit]=v end
        return true
    end
    local function settle_casts()
        if not next(ready) and not next(casts) then return end
        local refunds,releases=ready,casts
        ready,casts={},{}
        for unit,v in pairs(refunds) do
            local ext=v.career
            if valid(v) and ext:current_ability_cooldown(1)==0 then
                ext:_update_game_object_field(unit)
                if ext._buff_extension then ext._buff_extension:trigger_procs("on_ability_recharged") end
            end
        end
        for unit,v in pairs(releases) do
            if valid(v) then
                local ext=v.career
                -- A successful primary throw already checked the fractional threshold.
                ext:start_activated_ability_cooldown(1,0,v.cost,true)
                if valid(v) then ext:_update_game_object_field(unit) end
            end
        end
    end
    mod:hook_safe("StateIngame","post_update",function()
        -- A point-blank hit may arrive before this frame's 25% cost.
        settle_casts()
        if S.update_orders then S.update_orders() end
        if S.flush_order_staggers then S.flush_order_staggers() end
        if S.resolve_spins then S.resolve_spins() end
        -- The spin also deals heavy hits. Drain once after the sweep so
        -- its extra bleed ticks land in the same frame as weapon hits.
        if S.resolve_impacts then S.resolve_impacts() end
        if S.flush_executions then S.flush_executions() end
        if S.resolve_musters then S.resolve_musters() end
    end)
    -- Natural recharge already publishes and triggers once inside the original update.
    local function after_update(ext,unit,t,...)
        updating[ext]=nil
        return ...
    end
    mod:hook("CareerExtension","update",function(next_method,ext,unit,input,dt,ctx,t,...)
        if ext._career_name~=S.name or leaving then return next_method(ext,unit,input,dt,ctx,t,...) end
        updating[ext]=true
        return after_update(ext,unit,t,next_method(ext,unit,input,dt,ctx,t,...))
    end)
    local function after_reduce(ext,unit,ability,...)
        local cds=ability.cooldowns
        if cds and cds[#cds]==0 and ext._abilities and ext._abilities[1]==ability then
            ready[unit]=job(unit,ext)
        end
        return ...
    end
    mod:hook("CareerExtension","reduce_activated_ability_cooldown",function(next_method,ext,...)
        local amount,index=...
        if leaving or updating[ext] or ext._career_name~=S.name or (index or 1)~=1 or not ext._unit or not amount or amount<=0 then
            return next_method(ext,...)
        end
        local ability=ext._abilities and ext._abilities[1]
        local cds=ability and ability.cooldowns
        if not cds or (cds[#cds] or 0)<=0 then return next_method(ext,...) end
        return after_reduce(ext,ext._unit,ability,next_method(ext,...))
    end)
end
