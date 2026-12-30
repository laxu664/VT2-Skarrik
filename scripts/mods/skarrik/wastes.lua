-- The game's local DEUS_CAREERS is captured before VMF registers our profile.
-- Extend only this expedition's snapshots, before the controller reads them.
return function(mod,S)
    local definitions={
        {slot="slot_melee",key="skarrik_halberd",source="es_halberd",pool="melee"},
        {slot="slot_ranged",key="skarrik_blades",source="we_dual_wield_swords",pool="ranged"},
    }
    local slot_for_key={}
    for _,v in ipairs(definitions) do slot_for_key[v.key]=v.slot end

    -- The spawn event is fired by AISimpleExtension before the conflict
    -- director calls our spawned_func. This tag belongs to the current spawn
    -- request only, so a pooled Stormvermin can be an enemy again next time.
    local function guard(unit)
        local b=BLACKBOARDS and BLACKBOARDS[unit]
        local args=b and b.optional_spawn_data
        return args and args.skarrik_retinue==true
    end
    -- Death callbacks may run after retire() has released pets[unit].
    -- The current spawn tag survives that transition. The live registry
    -- also covers event callbacks without optional spawn data.
    local function is_guard(unit)
        return unit and (guard(unit) or S.is_clan_guard and S.is_clan_guard(unit))
    end
    local bound=setmetatable({},{__mode="k"})
    local aura_bound=false
    local function skip_candidate(next_method,context,data,unit,...)
        if is_guard(unit) then return false end
        return next_method(context,data,unit,...)
    end
    local function skip_effect(next_method,context,data,unit,...)
        if is_guard(unit) then return end
        return next_method(context,data,unit,...)
    end
    local function bind_mark(t)
        if t and not bound[t] and type(t.can_enemy_be_marked)=="function" and type(t.mark_enemy)=="function" then
            -- Check both selection and commitment after the network ID arrives.
            mod:hook(t,"can_enemy_be_marked",skip_candidate)
            mod:hook(t,"mark_enemy",skip_effect)
            bound[t]=true
        end
    end
    local function bind_death(t)
        if t and not bound[t] and type(t.server_ai_killed_function)=="function" then
            -- Leave AI death, the corpse and every other mutator untouched.
            mod:hook(t,"server_ai_killed_function",skip_effect)
            bound[t]=true
        end
    end
    local function bind_champion_checks()
        local templates=MutatorTemplates
        if templates then
            local bolt=rawget(templates,"curse_bolt_of_change")
            if bolt and type(bolt.change_ai)=="function" and not bound[bolt] then
                mod:hook(bolt,"change_ai",function(next_method,data,unit,...)
                    if is_guard(unit) then return false end
                    return next_method(data,unit,...)
                end)
                bound[bolt]=true
            end
            bind_mark(rawget(templates,"curse_khorne_champions"))
            bind_mark(rawget(templates,"curse_corrupted_flesh"))
            bind_mark(rawget(templates,"curse_greed_pinata"))
            bind_death(rawget(templates,"curse_change_of_tzeentch"))
            bind_death(rawget(templates,"curse_skulls_of_fury"))
        end
        local f=BuffFunctionTemplates and BuffFunctionTemplates.functions
        if not aura_bound and f and f.unit_entered_range_champions_aoe and f.unit_left_range_champions_aoe then
            mod:hook(f,"unit_entered_range_champions_aoe",function(next_method,unit,leader,...)
                if guard(leader) or guard(unit) then return end
                local network=Managers.state and Managers.state.network
                if network and network.is_server then
                    -- Only the AI health extension satisfies this curse's contract.
                    -- A player may be in the sphere of an already marked friendly.
                    local hp=ScriptUnit.has_extension(unit,"health_system")
                    if not hp or type(hp.unmodified_max_health)~="number" or not hp.get_max_health or not hp.set_max_health then return end
                end
                return next_method(unit,leader,...)
            end)
            mod:hook(f,"unit_left_range_champions_aoe",function(next_method,unit,id,...)
                -- BuffAreaHelper substitutes true when entry awarded no buff.
                if id==true then return end
                return next_method(unit,id,...)
            end)
            aura_bound=true
        end
    end

    function S.register_wastes()
        if not S.career or not S.C.enabled() then return false end
        bind_champion_checks()
        if S.C.wastes_ready then return true end
        if not DeusWeapons or not DeusWeaponGroups or not DeusStartingWeaponTypeMapping then return false end
        local staged={}
        for _,v in ipairs(definitions) do
            local src=rawget(DeusWeapons,"deus_"..v.source)
            if not src then return false end
            local key="deus_"..v.key
            assert(not rawget(DeusWeapons,key) and not rawget(DeusWeaponGroups,v.key)
                and not rawget(DeusStartingWeaponTypeMapping,v.key),"Skarrik expedition weapon key in use: "..v.key)
            local item=table.shallow_copy(src)
            item.base_item=v.key
            staged[v]={key=key,item=item,group={default=key,slot_type=v.pool,can_wield={S.name},items_per_rarity={}}}
        end
        for _,v in ipairs(definitions) do
            local entry=staged[v]
            v.run_key=entry.key
            rawset(DeusWeapons,entry.key,entry.item)
            rawset(DeusStartingWeaponTypeMapping,v.key,entry.key)
            rawset(DeusWeaponGroups,v.key,entry.group)
        end
        S.C.wastes_ready=true
        return true
    end

    local function seed(loadouts,talent_sets,backend_sets,bot,deus,talents,difficulty)
        local name=S.name
        local initial=loadouts[name] or {}
        local live=backend_sets[name] or {}
        local changed=false
        if not talent_sets[name] then
            local selected
            if bot then selected=talents:get_bot_talents(name) else selected=talents:get_talents(name) end
            talent_sets[name]=table.shallow_copy(selected)
        end
        for _,v in ipairs(definitions) do
            local slot=S.weapon_slot and S.weapon_slot(v.slot,bot) or v.slot
            local item=initial[slot]
            if not item then
                item=DeusWeaponGeneration.generate_item_from_item_key(v.run_key,difficulty,0,"plentiful",0)
                item.power_level=DeusStarterWeaponPowerLevels[difficulty] or DeusStarterWeaponPowerLevels.default
                initial[slot]=item
            end
            -- Never re-grant or overwrite the equipped (possibly upgraded) weapon.
            if not live[slot] then
                live[slot]=deus:grant_deus_weapon(item)
                changed=true
            end
        end
        loadouts[name],backend_sets[name]=initial,live
        return changed
    end
    mod:hook("DeusRunController","setup_run",function(next,self,run_seed,difficulty,...)
        if S.register_wastes() then
            local state=self._run_state
            local deus=Managers.backend:get_interface("deus")
            local talents=Managers.backend:get_interface("talents")
            local player=seed(state:get_own_initial_loadout(),state:get_own_initial_talents(),
                deus._loadouts,false,deus,talents,difficulty)
            local bots=seed(state:get_own_initial_bot_loadout(),state:get_own_initial_bot_talents(),
                deus._bot_loadouts,true,deus,talents,difficulty)
            if player or bots then deus:refresh_deus_weapons_in_items_backend() end
            mod:info("Skarrik r47 expedition starters ready (player and bot), difficulty %s",tostring(difficulty))
        end
        return next(self,run_seed,difficulty,...)
    end)
    mod:hook("DeusWeaponGeneration","generate_weapon_pool",function(next,career,allowed,...)
        if career==S.name and S.register_wastes() then
            allowed=table.shallow_copy(allowed)
            for _,v in ipairs(definitions) do allowed[v.key]=true end
        end
        return next(career,allowed,...)
    end)
    -- The global weapon pool and its network keys are shared with other peers.
    -- Resolve upgrades from the actual expedition inventory, including restored
    -- runs whose order can differ from this player's current Keep preference.
    local function run_slot(key)
        local slot=slot_for_key[key]
        if not slot then return end
        local row,deus=S.run_loadout(false)
        local items=deus and deus._extra_deus_inventory
        if row and items then
            for _,def in ipairs(definitions) do
                local item=items[row[def.slot]]
                if item and item.key==key then return def.slot end
            end
        end
        return S.weapon_slot and S.weapon_slot(slot,false) or slot
    end
    -- The native shrine maps every non-melee slot to slot_ranged. While
    -- the temporary spike is drawn, use the same physical slot as F stow/Q.
    -- Never infer it from the Keep preference or change the actual inventory.
    local function spike_slot(chest)
        if not chest or chest._chest_type~=DEUS_CHEST_TYPES.upgrade then return end
        local inv=chest._inventory_extension
        if not inv or inv:get_wielded_slot_name()~="slot_career_skill_weapon" then return end
        local p=SPProfiles and SPProfiles[chest._profile_index]
        local career=p and p.careers and p.careers[chest._career_index]
        if not career or career.name~=S.name then return end
        return inv._previously_wielded_weapon_slot=="slot_ranged" and "slot_ranged" or "slot_melee"
    end
    mod:hook("DeusChestExtension","_get_wielded_weapon",function(next_method,chest,...)
        local slot=spike_slot(chest)
        if slot then
            local primary,secondary=chest._deus_run_controller:get_own_loadout()
            local current=primary
            if slot=="slot_ranged" then current=secondary end
            if current and slot_for_key[current.key] then return current,slot end
        end
        return next_method(chest,...)
    end)
    -- The payment check can precede the UI refresh by one frame.
    mod:hook("DeusChestExtension","can_be_unlocked",function(next_method,chest,...)
        local ok=next_method(chest,...)
        local slot=ok and spike_slot(chest)
        if slot and chest._stored_purchase and chest._stored_purchase.preferred_slot_name~=slot then
            chest:on_interact()
        end
        return ok
    end)
    mod:hook("DeusUpgradeWeaponInteractionUI","_populate_widget",function(next_method,ui,unit,slot,...)
        if unit and slot=="slot_career_skill_weapon" then
            local chest=ScriptUnit.has_extension(unit,"pickup_system")
            slot=spike_slot(chest) or slot
        end
        return next_method(ui,unit,slot,...)
    end)
    -- The stock widget caches the raw career slot as secondary. Invalidate
    -- only on entering/leaving a primary preview so F -> 2 redraws as well.
    mod:hook("DeusUpgradeWeaponInteractionUI","_evaluate_interactable",function(next_method,ui,player,...)
        local inv=player and ScriptUnit.has_extension(player,"inventory_system")
        local primary
        if inv and inv:get_wielded_slot_name()=="slot_career_skill_weapon" and inv._previously_wielded_weapon_slot~="slot_ranged" then
            local career=ScriptUnit.has_extension(player,"career_system")
            if career and career:career_name()==S.name then primary=true end
        end
        if ui._skarrik_primary~=primary then
            ui._skarrik_primary=primary
            ui._weapon_slot_name=nil
        end
        return next_method(ui,player,...)
    end)
    mod:hook("DeusChestExtension","_generate_stored_weapon",function(next_method,self,pools,rarity,id,profile,career,...)
        local p=SPProfiles and SPProfiles[profile]
        local c=p and p.careers and p.careers[career]
        if c and c.name==S.name and S.C.wastes_ready and pools and #pools==1
            and run_slot("skarrik_blades")=="slot_melee" then
            if pools[1]=="melee" then pools={"ranged"}
            elseif pools[1]=="ranged" then pools={"melee"} end
        end
        return next_method(self,pools,rarity,id,profile,career,...)
    end)
    mod:hook("DeusChestExtension","_get_best_slot_name",function(next,self,item,chest,career,...)
        if career and career.name==S.name and item and S.C and S.C.wastes_ready then
            local data=item.data
            local slot=data and run_slot(data.name or data.key)
            if slot then return slot,data.slot_type end
        end
        return next(self,item,chest,career,...)
    end)
    -- Mode overrides are temporarily cleared while the inn builds the next run.
    -- A previous run may still have a populated backend after returning to town.
    function S.run_loadout(bot)
        if not S.C or not S.C.wastes_ready then return end
        local backend=Managers.backend
        if not backend or not backend.get_interface then return end
        -- StateLoading switches the slot owner before resynchronizing equipment.
        -- During teardown the transition handler may have neither an offline
        -- level nor a network state, so do not query it from inventory getters.
        local owner=backend.get_loadout_interface_by_slot and backend:get_loadout_interface_by_slot("slot_melee")
        local deus
        if owner and owner._extra_deus_inventory then
            deus=owner
        else
            local gm=Managers.state and Managers.state.game_mode
            local mode=gm and gm.game_mode_key and gm:game_mode_key()
            if mode~="deus" and mode~="map_deus" then return end
            deus=backend:get_interface("deus")
        end
        if not deus then return end
        local rows
        if bot then rows=deus._bot_loadouts else rows=deus._loadouts end
        return rows and rows[S.name],deus
    end
    function S.set_run_weapon(id,slot)
        local live,deus=S.run_loadout(false)
        local item=live and id and deus._extra_deus_inventory[id]
        if item and slot and run_slot(item.key)==slot then
            return deus:set_loadout_item(id,S.name,slot)
        end
        return false
    end

    -- Native poses are indexed by seat. The native lifetime table, however,
    -- only has one slot per hero. Keep a bounded per-seat pool for duplicate picks.
    -- Same A2 mesh and surface as the Warrior. Each mod owns its VMF
    -- package so closing either scene cannot invalidate the other vote.
    local package="resource_packages/skarrik/wastes_pawn"
    local model="units/skarrik/wastes_pawn"
    local fallback="units/morris_map/player_token/markus_token"
    local users=0
    local function mine(index) return S.C and index and index==S.C.profile_index end
    local function alive(u) return u and Unit.alive(u) end
    local function ready(scene)
        if not (Application and Application.can_get and mod.package_status and mod.load_package and mod.unload_package)
            or not Application.can_get("material","shaders/env_standard_metallic") then return false end
        if not mod:package_status(package) then mod:load_package(package,nil,true) end
        if mod:package_status(package)~="loaded" then return false end
        if not scene._skarrik_lease then scene._skarrik_lease=true;users=users+1 end
        if not Application.can_get("unit",model) or not Application.can_get("material","materials/skarrik/wastes_pawn") then return false end
        for _,suffix in ipairs({"df","ma","nm"}) do
            if not Application.can_get("texture","textures/skarrik/wastes_pawn_"..suffix) then return false end
        end
        return true
    end
    local function create(scene)
        local ok,custom=pcall(ready,scene)
        local unit=ok and custom and World.spawn_unit(scene._world,model)
        if not alive(unit) then
            custom=false
            unit=World.spawn_unit(scene._world,fallback)
        end
        if not alive(unit) then return end
        Unit.set_unit_visibility(unit,false)
        if not scene._skarrik_notice then
            mod:info("Skarrik r47 expedition pawn %s",custom and "Pact A2" or "native fallback")
            scene._skarrik_notice=true
        end
        return {unit=unit,custom=custom}
    end
    local function conceal(p)
        if p.visible and alive(p.unit) then Unit.set_unit_visibility(p.unit,false) end
        p.visible,p.base,p.node=false,nil,nil
    end
    local function settle(p,dt)
        local u=p.unit
        if not alive(u) then p.base=nil;return end
        p.age=p.age+math.max(dt,0)
        Unit.set_local_pose(u,0,p.base:unbox())
        if p.age>=.32 then p.base=nil;return end
        local fall=math.max(0,1-p.age/.14)
        local f=math.max(0,(p.age-.14)/.18)
        local tilt=.079*fall+.07*math.sin(f*3*math.pi)*(1-f)^2
        local lift=.055*fall^2+.032*math.abs(tilt)+.004*math.sin(f*math.pi)
        local q=Unit.local_rotation(u,0)
        Unit.set_local_position(u,0,Unit.local_position(u,0)+Quaternion.rotate(q,Vector3(0,0,lift)))
        Unit.set_local_rotation(u,0,Quaternion.multiply(q,Quaternion.axis_angle(Vector3(0,1,0),tilt)))
    end
    local function placed(list,index,primary,p,node,ok,...)
        list[index]=primary
        if not ok then error((...),0) end
        if p.custom then
            if not p.visible or p.node~=node then
                p.age=0;p.base=Matrix4x4Box(Unit.local_pose(p.unit,0))
            elseif p.base then p.base:store(Unit.local_pose(p.unit,0)) end
            if p.base then settle(p,0) end
        end
        p.visible,p.node=true,node
        return ...
    end
    mod:hook("DeusMapScene","_place_token",function(next,self,index,slot,node,...)
        if not mine(index) then return next(self,index,slot,node,...) end
        local list=self._profile_index_to_token
        local refs=self._level_ref_values
        local poses=refs and refs.referenced_token_poses
        if not list or not self._world or type(slot)~="number" or slot%1~=0 or slot<1 or slot>4
            or not poses or not poses[slot] or not self._nodes_to_units or not alive(self._nodes_to_units[node]) then return end
        local pool=self._skarrik_pawns or {}
        self._skarrik_pawns=pool
        local p=pool[slot]
        if not p or not alive(p.unit) then
            if p and list[index]==p.unit then list[index]=nil end
            p=create(self);pool[slot]=p
            if not p then return end
        end
        if self._skarrik_votes then self._skarrik_votes[slot]=true end
        local primary=alive(list[index]) and list[index] or p.unit
        list[index]=p.unit
        return placed(list,index,primary,p,node,pcall(next,self,index,slot,node,...))
    end)
    mod:hook("DeusMapScene","update",function(next,self,dt,...)
        local pool=self._skarrik_pawns
        if pool then
            for _,p in pairs(pool) do if p.base then settle(p,dt) end end
        end
        return next(self,dt,...)
    end)
    mod:hook("DeusMapScene","_hide_token",function(next,self,index,...)
        if mine(index) then
            if self._skarrik_pawns then for _,p in pairs(self._skarrik_pawns) do conceal(p) end end
            if not alive(self._profile_index_to_token and self._profile_index_to_token[index]) then return end
        end
        return next(self,index,...)
    end)
    mod:hook("DeusMapScene","set_own_hero_name",function(next,self,hero,...)
        if S.C and hero==S.C.hero then hero=S.C.source_hero end
        return next(self,hero,...)
    end)
    local function after_vote(scene,previous,used,ok,...)
        scene._skarrik_votes=previous
        if not ok then error((...),0) end
        if scene._skarrik_pawns then
            for slot,p in pairs(scene._skarrik_pawns) do if not used[slot] then conceal(p) end end
        end
        return ...
    end
    mod:hook("DeusMapDecisionView","_update_player_state",function(next,self,...)
        local scene=self._scene
        if not scene then return next(self,...) end
        local used,previous={},scene._skarrik_votes
        scene._skarrik_votes=used
        return after_vote(scene,previous,used,pcall(next,self,...))
    end)
    local function cleared(scene,...)
        if scene._skarrik_lease then
            scene._skarrik_lease=nil;users=users-1
            if users==0 and mod:package_status(package) then mod:unload_package(package) end
        end
        return ...
    end
    mod:hook("DeusMapScene","_clear",function(next,self,...)
        local list=self._profile_index_to_token
        local key=S.C and S.C.profile_index
        if self._skarrik_pawns then
            for _,p in pairs(self._skarrik_pawns) do
                if list and key and list[key]==p.unit then
                    if not alive(p.unit) then list[key]=nil end
                elseif alive(p.unit) then World.destroy_unit(self._world,p.unit) end
            end
        end
        self._skarrik_pawns,self._skarrik_votes,self._skarrik_notice=nil,nil,nil
        return cleared(self,next(self,...))
    end)
end
