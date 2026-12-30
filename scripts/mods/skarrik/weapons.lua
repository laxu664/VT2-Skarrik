return function(mod,S)
    local halberd={
        light_attack_left="attack_sweep_left",light_attack_down="attack_sweep_right",
        light_attack_stab="attack_special",light_attack_last="attack_sweep_right",
        heavy_attack_left="attack_heavy_sweep",heavy_attack_stab="attack_heavy_thrust",
        heavy_attack_down="attack_heavy_down",
    }
    -- These are cosmetic pose IDs. Combat always uses the original weapon
    -- data, including its choice of single-hand or paired sweep tracks.
    local blades={
        light_attack_left="attack_blades_l1",light_attack_right="attack_blades_r2",
        light_attack_up_left="attack_blades_r3",light_attack_up_right="attack_blades_l4",
        heavy_attack="attack_blades_heavy1",heavy_attack_2="attack_blades_heavy2",
        push_stab="attack_blades_riposte",
    }
    local gear={
        {"skarrik_halberd","es_halberd","two_handed_halberds_template_1",halberd},
        {"skarrik_blades","we_dual_wield_swords","dual_wield_swords_template_1",blades},
    }
    local function add_id(lookup,key)
        local i=#lookup+1
        rawset(lookup,i,key)
        rawset(lookup,key,i)
    end
    -- HeroPreviewer uses the career-specific 3p entry, then falls straight
    -- back to the 1p lookup. Menu and Flow callers can also omit the career.
    -- Give every unqualified lookup a valid soldier event. Only the owner's
    -- career-specific first-person branch should request the elf animation.
    function S.bind_wield_events(template,third)
        local first=template.wield_anim
        template.wield_anim_career={[S.name]=first}
        template.wield_anim_career_3p={[S.name]=third}
        template.wield_anim=third
        template.wield_anim_3p=third
    end
    -- Both specials start on the native press edge. Only the right-hand
    -- extension requests a hit, even on the two-weapon rig.
    -- The native boss graph has a fixed clock. Keep only these two V actions
    -- independent of melee haste so their chain windows match the host sweep.
    mod:hook("ActionUtils","get_action_time_scale",function(next,owner,action,...)
        if action and action.skarrik_spin then return 1 end
        return next(owner,action,...)
    end)
    local function bind_spin(weapon,id)
        local function ready(owner,_,_,ext)
            return ext and ext.item_name==id and S.can_spin(owner,id) or false
        end
        weapon.actions.action_three={default={
            kind="dummy",weapon_action_hand="right",skarrik_spin=true,uninterruptible=true,
            total_time=S.spin_duration,anim_time_scale=1,buff_data={},
            condition_func=ready,chain_condition_func=ready,
            enter_function=function(owner,_,_,ext)
                if not ext or ext.item_name~=id then return end
                local accepted,awaiting=S.request_spin(owner,id)
                if accepted and not awaiting then
                    S.play_motion(owner,id=="skarrik_blades" and "spin_blades" or "spin_halberd",
                        1/S.spin_duration)
                end
            end,
            allowed_chain_actions={
                {input="action_two_hold",start_time=1.08,action="action_two",sub_action="default"},
                {input="action_one",start_time=1.16,action="action_one",sub_action="default"},
                {input="action_wield",start_time=1.16,action="action_wield",sub_action="default"},
            },
        }}
        -- Normal cuts and pushes keep their contact window. A block can
        -- transition on the same frame that a weapon switch would be legal.
        for _,group in ipairs({"action_one","action_two"}) do
            for _,a in pairs(weapon.actions[group]) do
                if type(a)=="table" and (a.kind=="sweep" or a.kind=="block" or a.kind=="push_stagger") then
                    local chains=a.allowed_chain_actions
                    for _,chain in ipairs(chains or {}) do
                        if chain.action=="action_wield" then
                            chains[#chains+1]={input="action_three",start_time=chain.start_time,action="action_three",sub_action="default"}
                            break
                        end
                    end
                end
            end
        end
    end
    local function redirect(links,previous,destination)
        for _,link in ipairs(links) do
            if link.action=="action_one" and link.sub_action==previous then link.sub_action=destination end
        end
    end
    local function bind_finisher(weapon)
        -- L2 already leads to default_last. Both tap and hold after H2
        -- use that same third windup. H1 keeps its original thrust.
        local one=weapon.actions.action_one
        local heavy=one.heavy_attack_stab
        local last=one.default_last
        redirect(one.heavy_attack_left.allowed_chain_actions,"default","default_last")
        redirect(last.allowed_chain_actions,"heavy_attack_stab","heavy_attack_down")
        last.skarrik_motion,last.skarrik_playback="charge_attack_overhead",1
        -- Use the stock downward sweep and its reach, with the native
        -- polearm heavy profile, haste, release reset and guard windows.
        -- heavy_attack_down already exists in the game's sub-action lookup.
        local cut=table.clone(one.light_attack_last)
        cut.first_person_hit_anim=one.light_attack_down.first_person_hit_anim
        cut.damage_profile=heavy.damage_profile
        cut.critical_strike=table.clone(heavy.critical_strike or {})
        cut.anim_time_scale=heavy.anim_time_scale
        cut.enter_function=heavy.enter_function
        cut.total_time=heavy.total_time
        cut.allowed_chain_actions=table.clone(heavy.allowed_chain_actions)
        redirect(cut.allowed_chain_actions,"default_right","default")
        one.heavy_attack_down=cut
        -- Use the shortest charged range, as settings/equipment/weapons does.
        local hold=weapon.attack_meta_data.hold_attack
        if hold.max_range then hold.max_range=math.min(hold.max_range,.65+1.919366*cut.range_mod) end
    end
    function S.register_weapons()
        for _,spec in ipairs(gear) do
            local id=spec[1]
            assert(not rawget(ItemMasterList,id) and not rawget(Weapons,id),"Skarrik weapon already exists")
            for _,type_name in ipairs({"item_names","damage_sources","item_template_names"}) do
                assert(not rawget(NetworkLookup[type_name],id),"Skarrik network ID already exists")
            end
        end
        for _,spec in ipairs(gear) do
            local id,base,template,events=unpack(spec)
            local item=table.shallow_copy(ItemMasterList[base])
            -- Native units provide the player action extensions, block, trail nodes and inventory package.
            -- The career only substitutes the visible model and adds its own input.
            item.name,item.key,item.template=id,id,id
            local symbol=id:sub(9)
            item.inventory_icon="skarrik_item_"..symbol
            -- Keep the donor HUD fields. Both melee items use the native slot glyphs.
            item.display_name,item.description=id,id.."_desc"
            item.can_wield,item.mechanisms={S.name},{"adventure","deus"}
            item.skin_combination_table=nil
            local weapon=table.clone(Weapons[template])
            weapon.name=id
            if id=="skarrik_halberd" then bind_finisher(weapon) end
            bind_spin(weapon,id)
            -- Profile sync normally owns these. Keep the graphs available
            -- even while a previous profile is being released on a swap.
            Managers.package:load(weapon.state_machine,"skarrik_melee_graph",nil,false)
            S.bind_wield_events(weapon,id=="skarrik_blades" and "to_dual_hammer_sword_es" or "to_polearm")
            for group,sub in pairs(weapon.actions) do
                for key,action in pairs(sub) do
                    if type(action)=="table" and action.kind then
                        action.lookup_data={item_template_name=id,action_name=group,sub_action_name=key}
                        local event=group=="action_one" and events[key]
                        if event then
                            -- The local animation, damage interval, reach, hit stop, hand,
                            -- damage profile and recovery branches are an indivisible set.
                            -- In particular push_stab uses a single right-hand thrust, not
                            -- a left-hand boss combo. Only the displayed rig needs scaling.
                            action.skarrik_weight=key:match("^(%a+)_attack")
                            action.skarrik_motion=event
                            -- Same overhead graph, but the combo finisher lacks
                            -- the push follow-up's first-person impact event.
                            if id=="skarrik_halberd" and key=="light_attack_last" and not action.first_person_hit_anim then
                                action.first_person_hit_anim=weapon.actions.action_one.light_attack_down.first_person_hit_anim
                            end
                            -- Keep the original armour, stop and chain rules.
                            if id=="skarrik_halberd" then
                                action.impact_sound_event=key:find("stab",1,true) and "stab_hit" or "axe_2h_hit"
                            end
                            action.skarrik_playback=1/(action.damage_window_start+action.damage_window_end)
                        elseif action.kind=="melee_start" and not action.skarrik_motion then
                            action.skarrik_motion=id=="skarrik_halberd" and "charge_attack_step" or "blades_charge"
                        elseif action.kind=="block" then
                            action.skarrik_motion="defensive_idle"
                        elseif action.kind=="push_stagger" then
                            action.skarrik_motion=id=="skarrik_blades" and "blades_push" or "halberd_push"
                            action.skarrik_playback=1/(action.damage_window_start+action.damage_window_end)
                        end
                    end
                end
            end
            -- The game injects profile actions before we clone the source.
            -- A rejected elf career action can queue another F after selection.
            -- Drop those bindings on our copy only, never on the source weapon.
            for group,sub in pairs(weapon.actions) do
                if group:match("^action_career_") and sub.default and sub.default.input_override=="action_career" then
                    weapon.actions[group]=nil
                end
            end
            local draw=table.clone(ActionTemplates.action_career_dr_4)
            draw.default.lookup_data={item_template_name=id,action_name="action_career_dr_4",sub_action_name="default"}
            draw.default.skarrik_draw=true
            draw.default.weapon_action_hand="right"
            draw.default.action_priority=10
            draw.default.chain_condition_func=draw.default.condition_func
            weapon.actions.action_career_dr_4=draw
            rawset(ItemMasterList,id,item)
            rawset(Weapons,id,weapon)
            for _,type_name in ipairs({"item_names","damage_sources","item_template_names"}) do add_id(NetworkLookup[type_name],id) end
        end
    end

    -- ActionSweep:init keeps the native damage-unit box. The shortened
    -- cosmetic blade bounds are not the extent of the sweep after a push.
    -- Local hand poses come from the equipped native first-person graph.
    -- Only the hidden soldier's replicated melee events must be suppressed.
    mod:hook("WeaponUnitExtension","_play_3p_anim",function(next,ext,...)
        local a=ext.current_action_settings
        if a and (a.skarrik_motion or a.skarrik_spin) then return end
        return next(ext,...)
    end)
    -- WeaponUnitExtension runs once for each participating hand on paired sweeps.
    local started=setmetatable({},{__mode="k"})
    mod:hook("WeaponUnitExtension","start_action",function(next,ext,group,sub,actions,t,...)

        if ext.item_name=="skarrik_back_spike" and group=="action_two" then
            local result=next(ext,group,sub,actions,t,...)
            if ext.current_action_settings and ext.current_action_settings.skarrik_aim then S.play_motion(ext.owner_unit,"spike_aim") end
            return result
        end
        if ext.item_name~="skarrik_halberd" and ext.item_name~="skarrik_blades" then
            return next(ext,group,sub,actions,t,...)
        end
        next(ext,group,sub,actions,t,...)
        local action=ext.current_action_settings
        local event=group and action and action.skarrik_motion
        if not event then return end
        local owner=ext.owner_unit
        local last=started[owner]
        if last and last.t==t and last.action==action then return end
        started[owner]={t=t,action=action}
        local rate=action.skarrik_playback and ActionUtils.get_action_time_scale(owner,action) or 1
        S.play_motion(owner,event,rate*(action.skarrik_playback or 1))
    end)
    mod:hook("WeaponUnitExtension","_finish_action",function(next,ext,reason,data,...)
        local current=ext.current_action_settings
        if current and current.skarrik_aim then S.play_motion(ext.owner_unit,"spike_ready") end
        if current and current.skarrik_motion and reason~="new_interupting_action" then
            S.play_motion(ext.owner_unit,"idle")
        end
        return next(ext,reason,data,...)
    end)
end
