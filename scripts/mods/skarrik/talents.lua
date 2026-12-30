return function(mod,S)
    local list=mod:dofile("scripts/mods/skarrik/talent_list")
    local choices=setmetatable({},{__mode="k"})
    local by_id={}
    local function cell_key(row,col) return (row-1)*3+col end
    function S.make_talents(slot,offset)
        local indicator="skarrik_trophy"
        assert(not rawget(BuffTemplates,indicator) and not rawget(NetworkLookup.buff_templates,indicator))
        -- Keep the earned stacks separate from the local progress display.
        local entries,tree,buffs={},{},{{indicator,{name=indicator,max_stacks=4}}}
        local order="skarrik_war_order"
        assert(not rawget(BuffTemplates,order) and not rawget(NetworkLookup.buff_templates,order))
        buffs[#buffs+1]={order,{name=order,icon="skarrik_icon_order",duration=8,max_stacks=1}}
        for row,columns in ipairs(list) do
            tree[row]={}
            for col,spec in ipairs(columns) do
                local key=S.name.."_t"..row.."_"..col
                local id=offset+#entries+1
                assert(not rawget(TalentIDLookup,key),"Duplicate Skarrik talent")
                local effect=spec.native
                if effect then assert(rawget(BuffTemplates,effect),"Missing native talent buff "..effect) end
                entries[#entries+1]={name=key,description=key.."_desc",icon=spec.icon,row=row,coulumn=col,tree=slot,
                    talent_id=id,num_ranks=1,description_values={},buffs=effect and {effect} or {},buffer=effect and "server" or "both"}
                tree[row][col]=key
                by_id[id]=cell_key(row,col)
            end
        end
        return entries,tree,buffs
    end
    function S.register_talent_buffs(buffs)
        -- The owner evaluates movement, action speed and predicted power.
        -- For guest hits the host also resolves power, without owning the HUD.
        -- Neither local template uses a network buff index.
        local hunt="skarrik_hunt"
        local mirror="skarrik_hunt_power"
        assert(not rawget(BuffTemplates,hunt) and not rawget(BuffTemplates,mirror))
        local function speed(key,bonus,full)
            assert(not rawget(BuffTemplates,key) and not rawget(NetworkLookup.buff_templates,key))
            local stats={{name=key,
                stat_buff="attack_speed",multiplier=bonus,max_stacks=1}}
            if full then stats[#stats+1]={name=mirror,stat_buff="power_level",multiplier=.10,max_stacks=1} end
            for _,setting in ipairs({"move_speed","walk_move_speed","crouch_move_speed"}) do
                stats[#stats+1]={name=key.."_"..setting,max_stacks=1,multiplier=1+bonus,
                    path_to_movement_setting_to_modify={setting},
                    apply_buff_func="apply_movement_buff",remove_buff_func="remove_movement_buff"}
            end
            rawset(BuffTemplates,key,{buffs=stats})
        end
        speed(hunt,.10,true)
        -- One absolute movement multiplier avoids compounding the 10% passive with the per-trophy bonuses.
        for i=1,4 do speed("skarrik_frenzy_"..i,.05*i+(i>=3 and .10 or 0),i>=3) end
        rawset(BuffTemplates,mirror,{buffs={table.shallow_copy(BuffTemplates[hunt].buffs[2])}})
        S.register_bleeds()
        -- Like bardin_engineer_2_1_cooldown, use one stock cooldown icon.
        -- This passive has no proc, timer or network index. CareerExtension
        -- owns its lifetime, including when there is no spendable trophy.
        local guard="skarrik_muster_timer"
        assert(not rawget(BuffTemplates,guard) and not rawget(NetworkLookup.buff_templates,guard))
        rawset(BuffTemplates,guard,{buffs={{name=guard,icon="skarrik_icon_guard",is_cooldown=true,
            max_stacks=1,icon_modifier_func=function(unit,icon)
                if S.guard_timer and S.guard_timer(unit) then return icon end
            end}}})
        local meter="skarrik_trophy_progress"
        assert(not rawget(BuffTemplates,meter) and not rawget(NetworkLookup.buff_templates,meter))
        rawset(BuffTemplates,meter,{buffs={{name=meter,icon="skarrik_icon_rack",is_cooldown=true,
            max_stacks=1,icon_modifier_func=function(unit,icon)
                if S.trophy_display(unit) then return icon end
            end}}})
        local ids=NetworkLookup.buff_templates
        for _,pair in ipairs(buffs) do
            local key=pair[1]
            rawset(BuffTemplates,key,{buffs={pair[2]}})
            local i=#ids+1
            rawset(ids,i,key);rawset(ids,key,i)
        end
    end
    -- A live expedition can only add career talents. A town respec, another
    -- player or the next level must never inherit this unit's expedition set.
    local function in_expedition(previous)
        local gm=Managers and Managers.state and Managers.state.game_mode
        local key=gm and gm.game_mode_key and gm:game_mode_key()
        if S.skill_exiting then return false end
        if not key then return previous and previous.expedition end
        return key=="deus"
    end
    function S.reset_talent_cache()
        choices=setmetatable({},{__mode="k"})
    end
    local function read_run(selected,player)
        if not player or player.bot_player or not player.network_id or not player.local_player_id then return end
        local manager=Managers.mechanism
        local mechanism=manager and manager.game_mechanism and manager:game_mechanism()
        local run=mechanism and mechanism.get_deus_run_controller and mechanism:get_deus_run_controller()
        if not run or run._destroyed or run:get_run_ended() then return end
        local state=run._run_state
        local net=state and state._network_handler
        if not net or not net.profile_synchronizer then return end
        local peer,id=player:network_id(),player:local_player_id()
        if not peer or not id then return end
        local profile,career=run:get_player_profile(peer,id)
        local hero=profile and SPProfiles[profile]
        local class=hero and hero.careers and hero.careers[career]
        if not class or class.name~=S.name then return end
        -- Same tuple and talent indices as DeusMechanism:_update_career_loadout.
        -- In particular, never use the local player's boons for a remote husk.
        for _,instance in ipairs(run:get_power_ups(peer,id,profile,career) or {}) do
            local group=DeusPowerUps and DeusPowerUps[instance.rarity]
            local power=group and group[instance.name]
            if power and power.talent and power.talent_tier and power.talent_index then
                selected[cell_key(power.talent_tier,power.talent_index)]=true
            end
        end
    end
    local function store(ext,ids)
        local unit=ext._unit
        local previous=choices[unit]
        local selected={}
        for _,id in ipairs(ids or {}) do
            local cell=by_id[id]
            if cell then selected[cell]=true end
        end
        local reset=false
        if in_expedition(previous) then
            selected.expedition=true
            if previous and previous.expedition then
                for cell in pairs(previous) do selected[cell]=true end
            end
            -- The current loadout may arrive before shared state, or vice versa.
            read_run(selected,ext.player)
        elseif previous then
            for cell in pairs(previous) do
                if cell~="expedition" and not selected[cell] then reset=true;break end
            end
        end
        choices[unit]=selected
        if reset then
            S.clear_rack(unit)
        elseif previous and selected[cell_key(2,3)] and not previous[cell_key(2,3)] then
            S.refresh_trophy_bonuses(unit)
        end
        return selected
    end
    local function accept(ext,ids)
        if not S.skill_exiting and ext._career_name==S.name and ext._unit then store(ext,ids) end
    end
    mod:hook_safe("TalentExtension","apply_buffs_from_talents",accept)
    mod:hook_safe("HuskTalentExtension","set_talent_ids",accept)
    -- Restoring the local DEUS loadout does not fire talents_changed. Only
    -- refresh our own cache, without recreating buffs or sending another RPC.
    mod:hook_safe("DeusMechanism","_update_career_loadout",function(mechanism,id,name,bot)
        if name~=S.name or bot or not in_expedition() then return end
        local pm=Managers.player
        local player=pm and pm.local_player_safe and pm:local_player_safe(id)
        local unit=player and player.local_player and not player.bot_player and player.player_unit
        if not unit or not choices[unit] or not Unit.alive(unit) then return end
        local ext=ScriptUnit.has_extension(unit,"talent_system")
        if ext and ext.player==player and ext._career_name==S.name and ext.get_talent_ids then
            store(ext,ext:get_talent_ids())
        end
    end)
    function S.has_talent(unit,row,col)
        local selected=choices[unit]
        if not selected then
            local ext=ScriptUnit.has_extension(unit,"talent_system")
            if not ext or ext._career_name~=S.name or not ext.get_talent_ids then return false end
            selected=store(ext,ext:get_talent_ids())
        end
        return selected[cell_key(row,col)]==true
    end
end
