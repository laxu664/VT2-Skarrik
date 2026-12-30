return function(mod,S,drivers,by_owner,hidden)
    local events={
        swing="Play_ewl_grunts_swing",heavy="Play_ewl_grunts_swing_heavy",
        hurt="Play_ewl_grunts_hurt",draw="Play_foley_armour_storm_vermin_warlord",
        throw="Play_enemy_stormvermin_champion_thrust_attack",
        command="Play_foley_armour_storm_vermin_warlord_drastic",
        spin_voice="Play_ewl_grunts_swing",
        spin_cut="Play_enemy_stormvermin_champion_special_swing_heavy",
        spin_tail="Play_enemy_stormvermin_champion_swing",
    }
    local managed={[events.swing]=true,[events.heavy]=true,[events.hurt]=true}
    -- Additional voice-only nodes in chr_skaven_stormvermin_warlord.flow.
    -- In particular, the block grunt is separate from the shield impact.
    local native_voice={Play_ewl_grunts_death=true,Play_stormvermin_block_vce=true,
        ect_order_point_a=true,ect_order_point_b=true}
    function S.rat_sound(r,kind)
        -- Let the weapon carry ordinary swings, including rapid dual strikes.
        local event=events[kind]
        if kind=="swing" or (S.voice_muted and managed[event]) then return end
        if not WwiseUtils or not WwiseWorld or not r or not Unit.alive(r.owner) then return end
        local t=Managers.time:time("game")
        local group=kind
        r.sound_due=r.sound_due or {}
        if t<(r.sound_due[group] or -math.huge) then return end
        r.sound_due[group]=t+(group=="heavy" and 2.8 or .18)
        local body=r.units[1]
        if not body or not Unit.alive(body) then return end
        local node=Unit.has_node(body,"a_voice") and Unit.node(body,"a_voice") or 0
        local src,world=WwiseUtils.make_position_auto_source(r.world,Unit.world_position(body,node))
        local id=WwiseWorld.trigger_event(world,event,src)
        if managed[event] and id and id~=0 then
            -- Keep only the latest playing ID per grunt on this rig.
            r.voice_ids=r.voice_ids or {}
            r.voice_ids[event]=id
        end
    end
    function S.stop_combat_grunts(level)
        if not level then return end
        local ww
        for _,r in pairs(by_owner) do
            if r.world==level and r.voice_ids then
                ww=ww or Managers.world:wwise_world(level)
                for _,id in pairs(r.voice_ids) do
                    if WwiseWorld.is_playing(ww,id) then WwiseWorld.stop_event(ww,id) end
                end
                r.voice_ids=nil
            end
        end
    end
    -- Use the loaded champion bank directly: the duplicate Flow filter
    -- continues to reject copy footsteps, grunts and ambient armour noises.
    function S.spin_cues(r,t)
        local w=r.spin
        local age=t-w.start
        if age<0 or age>=S.spin_duration then return end
        S.spin_whirl(r,w,age)
        -- Cosmetic update runs once, independently of the number of render
        -- passes. A late frame skips obsolete sounds rather than stacking them.
        if age>=.09 and not w.voiced then
            w.voiced=true
            if age<.34 then S.rat_sound(r,"spin_voice") end
        end
        if age>=.16 and not w.cut then
            w.cut=true
            if age<.52 then S.rat_sound(r,"spin_cut") end
        end
        -- The first-person pass belongs to the claws only. No camera impulse.
        if age>=.56 and not w.tail then
            w.tail=true
            if age<.87 then S.rat_sound(r,"spin_tail") end
        end
    end
    -- The player, animated first-person unit and attachment are separate
    -- Flow emitters. Only route this career's emitters, including native husks.
    local audio_owners=setmetatable({},{__mode="k"})
    local bindings=setmetatable({},{__mode="k"})
    local function forget(view)
        local b=bindings[view]
        if not b then return end
        if b.driver and audio_owners[b.driver]==b.owner then audio_owners[b.driver]=nil end
        if b.hands and audio_owners[b.hands]==b.owner then audio_owners[b.hands]=nil end
        bindings[view]=nil
    end
    function S.track_voice(view,owner)
        local driver,hands=view.first_person_unit,view.first_person_attachment_unit
        local prev=bindings[view]
        if prev and prev.owner==owner and prev.driver==driver and prev.hands==hands then return end
        forget(view)
        bindings[view]={owner=owner,driver=driver,hands=hands}
        if driver then audio_owners[driver]=owner end
        if hands then audio_owners[hands]=owner end
    end
    mod:hook_safe("PlayerUnitFirstPerson","init",function(view,ctx,owner,data)
        if owner and data and data.profile and S.C and data.profile.display_name==S.C.hero then
            S.track_voice(view,owner)
        end
    end)
    mod:hook_safe("PlayerUnitFirstPerson","destroy",forget)
    local function actor(unit)
        if not unit then return end
        return by_owner[unit] or by_owner[audio_owners[unit]] or drivers[unit]
    end
    local function context()
        return Application and Application.flow_callback_context_unit and Application.flow_callback_context_unit()
    end
    -- The player supplies ground contacts. Its linked boss copy also runs
    -- locomotion Flow even when all render passes are masked in first person.
    -- Keep native parry, impact, equipment, jump, land and every stop event.
    local steps={footstep_walk=true,footstep_run=true,footstep_sneak=true}
    -- The boss graph uses the enemy material subroutine, including jog
    -- and landing markers inside idle variants. These are not player steps.
    local copy_steps={enemy_footstep_run=true,enemy_stormvermin_champion_footstep_run=true,
        enemy_footstep_land=true,enemy_footstep_ratogre_land=true}
    local function idle_contact(u)
        local r=actor(u)
        if not r or not r.sample or not Unit.alive(r.owner) then return false end
        local loco=ScriptUnit.has_extension(r.owner,"locomotion_system")
        local v=loco and loco.current_velocity and loco:current_velocity()
        return v and v.x*v.x+v.y*v.y<.01
    end
    local armour={movement_light=true,movement_medium=true,movement_heavy=true,movement_extra=true}
    local function duplicate(u,event)
        if not u then return false end
        local copy=drivers[u]
        if not copy and not (hidden and hidden[u]) and not actor(u) then return false end
        if type(event)~="string" then return false end
        local name=string.lower(event)
        if name:find("stop",1,true) or name:find("parry",1,true) or name:find("block",1,true)
            or name:find("hit",1,true) or name:find("impact",1,true) then return false end
        if name=="play_ct_whoosh_heavy_screaming_metal" then return true end
        if copy then
            return name:find("foley",1,true) or steps[name] or name:find("foot_jog",1,true)
                or name:find("foot_walk",1,true) or name:find("foot_sneak",1,true)
                or name:find("footstep",1,true) or name=="play_enemy_stormvermin_champion_thrust_attack"
        end
        return armour[name] or name:find("foley_armour",1,true) or name:find("foley_armor",1,true)
            or name:find("weapon_foley",1,true) or name:find("foley_1h_idle",1,true)
            or name:find("foley_hammer_axe_idle",1,true) or name=="player_foley_sword_grind"
            or name=="sfx_javelin_weapon_foley" or name=="weapon_javelin_foley"
    end
    mod:hook(Unit,"flow_event",function(next,u,name,...)
        if duplicate(u,name) then return end
        return next(u,name,...)
    end)
    mod:hook("flow_callback_play_footstep_surface_material_effects",function(next,p,...)
        if p then
            local name=p.effect_name or p.EffectName
            if steps[name] or copy_steps[name] then
                local u=p.unit or p.Unit or context()
                if drivers[u] or steps[name] and idle_contact(u) then return end
            end
        end
        return next(p,...)
    end)
    local function route(unit,event)
        if type(event)~="string" then return false end
        if duplicate(unit or context(),event) then return true end
        if S.voice_muted and (managed[event] or native_voice[event]) and actor(unit or context()) then
            return true
        end
        if managed[event] then
            return drivers[unit or context()]~=nil
        end
        -- Native knight vocalizations have separate replacements.
        if event:sub(1,8)~="chr_vce_" and event:sub(1,13)~="Play_pes_vce_" then return false end
        local r=actor(unit)
        if not r and not unit then r=actor(context()) end
        if not r then return false end
        if event=="chr_vce_hurt" or event=="chr_vce_hurt_husk" or event=="chr_vce_struggle" then
            S.rat_sound(r,"hurt")
        end
        -- Only tagged heavy motions may request an attack grunt.
        return true
    end
    -- Local feedback, once per genuine contact. Keep the native stab sound.
    function S.halberd_impact(r,w,blocked)
        if not r.sample or r.visible or not r.fp or r.pose or r.draw or r.spin or S.skill_exiting then return end
        local player=Managers.player:owner(r.owner)
        if not player or not player.local_player or player.bot_player then return end
        local fp=ScriptUnit.has_extension(r.owner,"first_person_system")
        if not fp or not fp:first_person_mode_active() or not fp:first_person_units_visible()
            or next(fp.hide_weapon_reasons or {}) then return end
        -- The retail down_heavy preset has zero amplitude. The short
        -- directional pulse still honours the user's camera-shake setting.
        local cam=Managers.state.camera
        if cam and cam.camera_effect_shake_event then
            local scale=blocked and .27 or w.large and .58 or w.resistance>1 and .49 or .36
            local amount=w.name=="attack_heavy_thrust" and .66 or w.name=="attack_heavy_sweep" and .78 or 1
            cam:camera_effect_shake_event("swing_impact_down_no_damage",w.contact,scale*amount)
        end
        -- Keep the original armour, shield, headshot and kill sounds. Add
        -- one local low transient only on the first unblocked contact.
        local thump=w.name=="attack_sweep_right" or w.name=="attack_heavy_down" or (w.name=="attack_heavy_sweep" and (w.large or w.plate))
        if thump and not blocked and fp.play_sound_event then
            local loaded=Application and Application.can_get and Application.can_get("wwise_bank","wwise/enemy_chaos_warrior")
            fp:play_sound_event(loaded and "enemy_chaos_heavy_impact" or "hammer_2h_hit")
        end
    end
    local cuts={attack_sweep_left="axe_2h_swing",attack_sweep_right="axe_2h_charge_swing",
        attack_heavy_sweep="axe_2h_charge_swing",attack_heavy_down="axe_2h_charge_swing"}
    local function weight_sound(p)
        local event=p.name or p.Name
        if event~="halberd_2h_swing" and event~="halberd_2h_charge_swing" then return p end
        local u=p.unit or p.Unit or context()
        local r=hidden and hidden[u] or actor(u)
        if not r or not r.sample or not r.fp or not (r.fp.carriers[u] or r.fp.driver==u or r.owner==u)
            or r.dual or r.lance or not r.swing or not cuts[r.swing.name] then return p end
        local copy=table.shallow_copy(p)
        copy[p.name and "name" or "Name"]=cuts[r.swing.name]
        return copy
    end
    local function wwise(next,p,...)
        if p and route(p.unit or p.Unit,p.name or p.Name) then
            return {playing_id=0,source_id=0}
        end
        return next(p and weight_sound(p),...)
    end
    mod:hook("flow_callback_wwise_trigger_event_with_environment",wwise)
    local callbacks=rawget(_G,"WwiseFlowCallbacks")
    if callbacks and callbacks.wwise_trigger_event then mod:hook(callbacks,"wwise_trigger_event",wwise) end
    mod:hook("flow_callback_trigger_sound",function(next,p,...)
        if p and route(p.unit,p.event) then return end
        return next(p,...)
    end)
    mod:hook("flow_callback_play_voice",function(next,p,...)
        if p and actor(p.playing_unit) then return end
        return next(p,...)
    end)
    mod:hook("flow_callback_trigger_dialogue_event",function(next,p,...)
        -- Boss copies have no DialogueExtension. The real owner still participates.
        if p and drivers[p.source] then return end
        return next(p,...)
    end)
    -- On the host, resolve combat, rescue and hub dialogue rules against
    -- the actual roster entry. Clients must retain vanilla event data keys
    -- for trigger_networked_dialogue_event. Do not change the VO sound bank.
    mod:hook("DialogueSystem","extensions_ready",function(next,system,world,unit,...)
        local ext=system._is_server and system._unit_extension_data[unit]
        if ext and ext.context and ext.context.player_profile=="empire_soldier" and S.C and S.C.hero then
            local career=ScriptUnit.has_extension(unit,"career_system")
            if career and career:career_name()==S.name then ext.context.player_profile=S.C.hero end
        end
        return next(system,world,unit,...)
    end)
    -- Generated by dev/bake_addresses.py. Some spoken names are omitted
    -- from the translated subtitles and some responses have numeric IDs.
    local named_lines={
        ndw_morris_daemon_whispers_25=true,
        ndw_morris_daemon_whispers_26=true,
        ndw_morris_daemon_whispers_30=true,
        nfl_debrief_farmland_01=true,
        nfl_fleur_conversation_thirty_01=true,
        nfl_fleur_conversation_twentynine_01=true,
        nfl_hub_idle_18=true,
        nfl_hub_olesya_conversation_twentyfive_01=true,
        nfl_hub_olesya_conversation_twentytwo_01=true,
        nfl_prologue_which_way_a_01=true,
        nfl_prologue_which_way_a_02=true,
        nfl_whisper_conversation_ten_01=true,
        nfl_wizard_tower_conversation_six_a_01=true,
        nik_comet_conversation_five_01=true,
        nik_hub_cowbell_conversation_five_a_01=true,
        nik_hub_lohner_conversation_kn_three_01=true,
        nik_hub_lohner_conversation_twentyfive_01=true,
        nik_hub_lohner_conversation_twentyone_01=true,
        nik_hub_lohner_conversation_twentythree_01=true,
        nik_hub_lohner_conversation_twentytwo_01=true,
        nik_morris_level_conversations_thirtythree_01=true,
        nik_whispers_conversation_five_01=true,
        npp_cog_conversation_thirty_01=true,
        npp_fleur_conversation_twentyone_01=true,
        npp_fleur_conversation_twentytwo_01=true,
        nwd_shadow_curse_arena_mid_conversation_six_a_01=true,
        pbw_bastion_conversation_three_01=true,
        pbw_bastion_conversation_twelve_02=true,
        pbw_bless_conversation_six_02=true,
        pbw_bless_conversation_twentythree_01=true,
        pbw_bless_conversation_twentythree_02=true,
        pbw_castle_conversation_six_01=true,
        pbw_castle_conversation_twelve_01=true,
        pbw_crater_conversation_eight_01=true,
        pbw_crawl_conversation_three_01=true,
        pbw_crawl_conversation_three_02=true,
        pbw_dal_conversation_group_three_feet_b_01=true,
        pbw_dr_backstory_three_01=true,
        pbw_es_future_one_01=true,
        pbw_es_future_one_02=true,
        pbw_fleur_conversation_fifteen_01=true,
        pbw_fleur_conversation_sixteen_01=true,
        pbw_gameplay_response_108=true,
        pbw_gameplay_response_137=true,
        pbw_gameplay_response_153=true,
        pbw_gameplay_response_17=true,
        pbw_gameplay_soldier_3_special_kills_in_a_row_01=true,
        pbw_gameplay_soldier_caught_by_slaver_3_times_01=true,
        pbw_gameplay_soldier_caught_by_slaver_3_times_02=true,
        pbw_gameplay_soldier_downed_3_times_01=true,
        pbw_gameplay_soldier_downed_3_times_06=true,
        pbw_gameplay_soldier_downed_3_times_07=true,
        pbw_gameplay_soldier_downed_3_times_08=true,
        pbw_gameplay_soldier_excels_dodging_01=true,
        pbw_gameplay_soldier_hit_by_goo_thrice_01=true,
        pbw_gameplay_soldier_hit_by_goo_thrice_02=true,
        pbw_gameplay_soldier_is_bunnyjumping_01=true,
        pbw_gameplay_soldier_killing_a_second_rat_ogre_02=true,
        pbw_gameplay_soldier_killing_rat_ogre_melee_01=true,
        pbw_gameplay_soldier_killing_rat_ogre_ranged_01=true,
        pbw_gameplay_soldier_killing_spawn_ranged_01=true,
        pbw_gameplay_soldier_killing_stormfiend_melee_01=true,
        pbw_gameplay_soldier_killing_stormfiend_ranged_01=true,
        pbw_gameplay_soldier_killing_troll_melee_01=true,
        pbw_gameplay_soldier_killing_troll_ranged_01=true,
        pbw_gameplay_soldier_misses_bomb_02=true,
        pbw_gameplay_soldier_potions_above_half_health_01=true,
        pbw_gameplay_soldier_potions_above_half_health_02=true,
        pbw_gameplay_soldier_potions_above_half_health_03=true,
        pbw_gameplay_wizard_3_special_kills_in_a_row_reply_01=true,
        pbw_gameplay_wizard_killing_rat_ogre_melee_01=true,
        pbw_gameplay_wizard_killing_stormfiend_ranged_01_reply_02=true,
        pbw_gameplay_wizard_potions_above_half_health_02_reply_04=true,
        pbw_gk_morris_level_conversations_thirtynine_01=true,
        pbw_helmgart_military_mid_c_02=true,
        pbw_hub_quiet_drink_11_b_01=true,
        pbw_hub_quiet_drink_19_c_01=true,
        pbw_level_bogenhafen_slum_story_four_01=true,
        pbw_level_catacombs_story_one_01=true,
        pbw_level_chaos_war_camp_story_seven_02=true,
        pbw_level_elven_ruins_story_seven_02=true,
        pbw_level_elven_ruins_story_twelve_02=true,
        pbw_level_ground_zero_story_eleven_01=true,
        pbw_level_mine_story_ten_02=true,
        pbw_level_nurgle_story_ten_01=true,
        pbw_level_prologue_chaos_01=true,
        pbw_level_prologue_dwarf_down_01=true,
        pbw_level_prologue_dwarf_down_02=true,
        pbw_level_prologue_sienna_up_01=true,
        pbw_level_prologue_skittergate_afar_01=true,
        pbw_level_prologue_thanks_01=true,
        pbw_level_prologue_thanks_02=true,
        pbw_level_prologue_thanks_03=true,
        pbw_level_prologue_thanks_04=true,
        pbw_level_skittergate_story_eleven_01=true,
        pbw_level_ussingen_wine_cellar_02=true,
        pbw_morris_level_conversations_thirtytwo_01=true,
        pbw_morris_loading_conversation_alpha_three_branch_five_reply_01=true,
        pbw_morris_loading_conversation_delta_three_branch_five_reply_01=true,
        pbw_nm_reik2_loading_screen_a_01=true,
        pbw_nm_reik2_loading_screen_a_02=true,
        pbw_nm_shovel_conversation_twelve_01=true,
        pbw_nm_shovel_conversation_twenty_01=true,
        pbw_nm_shovel_conversation_twentyfive_02=true,
        pbw_nm_shovel_conversation_twentyone_01=true,
        pbw_nm_shovel_conversation_twentythree_01=true,
        pbw_nm_village_03_gather_c_03=true,
        pbw_nm_village_21_elevator_ride_rant_01_b_01=true,
        pbw_prologue_move_b_01=true,
        pbw_reik2_conversation_group_one_05_b_01=true,
        pbw_reik2_conversation_group_two_03_b_01=true,
        pbw_reik2_conversation_group_two_05_b_01=true,
        pbw_reik2_player_has_found_sword_a_01=true,
        pbw_reik2_skaven_outpost_a_01=true,
        pbw_reik2_skaven_outpost_a_02=true,
        pbw_reik2_war_camp_event_empty_tent_02_a_02=true,
        pbw_shadow_curse_conversation_seven_e_01=true,
        pbw_village_03_gather_c_01=true,
        pbw_village_35_missing_comrade_a_02=true,
        pbw_vs_safe_room_farmlands_05_b_01=true,
        pbw_vs_safe_room_fort_05_b_01=true,
        pbw_vs_safe_room_military_05_b_01=true,
        pbw_wizard_tower_welcome_d_01=true,
        pbw_woods_conversation_twentyeight_01=true,
        pdr_crawl_conversation_eight_02=true,
        pdr_de_reik2_loading_screen_a_01=true,
        pdr_de_reik2_loading_screen_a_02=true,
        pdr_fleur_conversation_twentyeight_01=true,
        pdr_gameplay_healing_bright_wizard_05=true,
        pdr_gameplay_soldier_caught_by_slaver_3_times_01=true,
        pdr_gameplay_soldier_caught_by_slaver_3_times_03=true,
        pdr_gameplay_soldier_downed_3_times_10=true,
        pdr_gameplay_soldier_killing_rat_ogre_melee_01=true,
        pdr_gameplay_soldier_killing_rat_ogre_melee_01_reply_01=true,
        pdr_gameplay_witch_hunter_grabbed_05=true,
        pdr_gameplay_wizard_downed_3_times_05_reply_01=true,
        pdr_level_prologue_chaos_03=true,
        pdr_level_skittergate_searching_gatekeeper_01=true,
        pdr_shovel_conversation_twelve_01=true,
        pdr_shovel_conversation_twelve_03=true,
        pdr_village_21_elevator_ride_rant_02_a_01=true,
        pdr_wh_backstory_one_01=true,
        pes_activate_ability_knight_02=true,
        pes_activate_ability_knight_10=true,
        pes_activate_ability_mercenary_07=true,
        pes_arena_citadel_start_03=true,
        pes_crater_plan_banter_c_02=true,
        pes_crawl_drunk_buff_wears_off_05=true,
        pes_crawl_drunk_buff_wears_off_07=true,
        pes_crawl_end_event_keep_running_02=true,
        pes_crawl_end_event_waystone_03=true,
        pes_crawl_have_a_drink_01=true,
        pes_crawl_killing_spree_b_02=true,
        pes_crawl_old_path_blocked_01=true,
        pes_crawl_pub_brazers_03=true,
        pes_crawl_pub_district_sign_01=true,
        pes_crawl_pub_district_sign_03=true,
        pes_crawl_pub_horde_end_02=true,
        pes_crawl_pub_horde_end_04=true,
        pes_dal_lifts_path_pipe_shutter_walk_b_01=true,
        pes_dal_lifts_path_pipe_traversal_b_01=true,
        pes_dwarf_external_safety_c_03=true,
        pes_fleur_conversation_eleven_01=true,
        pes_fleur_conversation_seventeen_01=true,
        pes_gameplay_friendly_fire_bright_wizard_06=true,
        pes_gameplay_isha_blessing_03=true,
        pes_gameplay_killing_a_minotaur_01=true,
        pes_gameplay_purchasing_blessing_01=true,
        pes_gameplay_seeing_a_chaos_warrior_champion_combat_03=true,
        pes_gameplay_seeing_a_standard_bearer_08=true,
        pes_gameplay_wizard_potions_above_half_health_03_reply_01=true,
        pes_generic_search_complete_02=true,
        pes_gk_crawl_drunk_buff_wears_off_07=true,
        pes_gk_crawl_pub_horde_end_04=true,
        pes_gk_dwarf_beacons_loading_screen_02=true,
        pes_gk_gateway_loading_screen_a_01=true,
        pes_gk_loading_screen_crawl_02=true,
        pes_gk_loading_screen_elven_ruins_02=true,
        pes_gk_loading_screen_nurgle_01=true,
        pes_gk_loading_screen_nurgle_01_short=true,
        pes_gk_loading_screen_nurgle_02=true,
        pes_gk_loading_screen_nurgle_02_short=true,
        pes_gk_loading_screen_skittergate_01=true,
        pes_gk_mines_event_start_01=true,
        pes_gk_morris_arena_survive_12=true,
        pes_gk_morris_level_conversations_fortyeight_01=true,
        pes_gk_objective_interacting_with_objective_03=true,
        pes_gk_wizard_trail_loading_screen_01=true,
        pes_gk_wizard_trail_loading_screen_02=true,
        pes_kn_level_bogenhafen_city_infestation_01=true,
        pes_kn_level_bogenhafen_city_keep_moving_01=true,
        pes_kn_level_bogenhafen_city_sewers_01=true,
        pes_kn_level_bogenhafen_city_torch_01=true,
        pes_kn_level_bogenhafen_slum_escape_01=true,
        pes_kn_level_bogenhafen_slum_stolen_goods_01=true,
        pes_kn_level_bogenhafen_slum_too_quiet_01=true,
        pes_last_hero_standing_08=true,
        pes_level_crawl_intro_c_02=true,
        pes_level_fort_fire_cannon_first_hit_01=true,
        pes_level_ground_zero_boss_taunt_reply_01=true,
        pes_level_prologue_ability_01=true,
        pes_level_prologue_alone_03=true,
        pes_level_prologue_barred_01=true,
        pes_level_prologue_dodge_02=true,
        pes_level_prologue_fighting_pit_01b=true,
        pes_level_prologue_fighting_pit_04=true,
        pes_level_skittergate_dead_seer_04=true,
        pes_level_skittergate_gate_activated_03=true,
        pes_level_skittergate_gatekeeper_appear_03=true,
        pes_level_skittergate_gatekeeper_appear_04=true,
        pes_level_skittergate_through_the_gate_04=true,
        pes_level_skittergate_through_the_gate_04b=true,
        pes_level_ussingen_escape_04=true,
        pes_loading_screen_prologue_01=true,
        pes_mines_event_start_01=true,
        pes_morris_arena_survive_15=true,
        pes_morris_introspection_01=true,
        pes_morris_run_complete_04=true,
        pes_morris_tower_ledge_01=true,
        pes_objective_picking_up_grimoire_04=true,
        pes_power_cavern_disable_warp_sphere_complete_c_02=true,
        pes_prologue_others_c_01=true,
        pes_reik2_player_has_found_sword_a_01=true,
        pes_reik2_power_event_mid_b_02=true,
        pes_shadow_curse_arena_b_03=true,
        pes_shovel_conversation_twentyfive_02=true,
        pes_temple_sanctum_find_waystone_puzzle_area_open_b_01=true,
        pes_village_00_loading_screen_a_02=true,
        pes_village_02_beach_a_03=true,
        pes_village_27_factory_yard_unique_02_b_01=true,
        pes_vw_answer_ping_04=true,
        pes_vw_answer_ping_05=true,
        pes_witch_hunter_eaten_03=true,
        pes_witch_hunter_eaten_03a=true,
        pes_wizard_tower_welcome_c_01=true,
        pes_wizard_trail_illusion_fades_a_03=true,
        pwe_bastion_conversation_six_01=true,
        pwe_bless_conversation_seven_01=true,
        pwe_crater_conversation_one_01=true,
        pwe_es_backstory_huntsman_five_01=true,
        pwe_es_backstory_one_03=true,
        pwe_es_future_four_01=true,
        pwe_fleur_conversation_one_01=true,
        pwe_fleur_conversation_twentyfour_01=true,
        pwe_gameplay_elf_downed_3_times_09_reply_01=true,
        pwe_gameplay_elf_potions_above_half_health_01_reply_02=true,
        pwe_gameplay_elf_potions_above_half_health_02_reply_02=true,
        pwe_gameplay_response_125=true,
        pwe_gameplay_response_161=true,
        pwe_gameplay_response_29=true,
        pwe_gameplay_soldier_3_special_kills_in_a_row_01=true,
        pwe_gameplay_soldier_caught_by_slaver_3_times_02=true,
        pwe_gameplay_soldier_downed_3_times_02=true,
        pwe_gameplay_soldier_downed_3_times_12=true,
        pwe_gameplay_soldier_excels_dodging_01=true,
        pwe_gameplay_soldier_hit_by_goo_thrice_02=true,
        pwe_gameplay_soldier_is_bunnyjumping_01=true,
        pwe_gameplay_soldier_killing_rat_ogre_melee_01_reply_02=true,
        pwe_gameplay_soldier_killing_rat_ogre_ranged_01=true,
        pwe_gameplay_soldier_killing_spawn_ranged_01=true,
        pwe_gameplay_soldier_killing_stormfiend_melee_02=true,
        pwe_gameplay_soldier_killing_troll_ranged_01=true,
        pwe_gameplay_soldier_misses_bomb_02=true,
        pwe_gameplay_soldier_potions_above_half_health_01=true,
        pwe_gameplay_soldier_potions_above_half_health_03=true,
        pwe_gameplay_soldier_tentacle_grabbed_3_times_01=true,
        pwe_gameplay_solider_caught_by_slaver_3_times_01=true,
        pwe_gameplay_solider_caught_by_slaver_3_times_03=true,
        pwe_gameplay_warlord_cleave_attack_taunt_01=true,
        pwe_gameplay_wizard_3_special_kills_in_a_row_reply_01=true,
        pwe_gk_morris_level_conversations_forty_01=true,
        pwe_hub_quiet_drink_17_a_01=true,
        pwe_hub_quiet_drink_19_b_01=true,
        pwe_level_bogenhafen_city_story_one_02=true,
        pwe_level_bogenhafen_slum_story_six_01=true,
        pwe_level_catacombs_story_four_01=true,
        pwe_level_catacombs_story_four_03=true,
        pwe_level_elven_ruins_story_four_02=true,
        pwe_level_farmlands_story_one_01=true,
        pwe_level_ground_zero_story_two_01=true,
        pwe_level_prologue_chaos_01=true,
        pwe_level_prologue_thanks_03=true,
        pwe_level_prologue_thanks_04=true,
        pwe_level_skittergate_gatekeeper_appear_02=true,
        pwe_level_skittergate_get_down_to_the_cooling_04=true,
        pwe_level_ussingen_story_one_02=true,
        pwe_mine_intro_c_01=true,
        pwe_morris_level_conversations_khorne_twentyfive_02=true,
        pwe_morris_snare_c_three_03=true,
        pwe_reik2_boat_conversation_group_one_05_b_01=true,
        pwe_reik2_skaven_outpost_a_01=true,
        pwe_reik2_skaven_outpost_a_02=true,
        pwe_reik2_war_camp_event_empty_tent_01_a_01=true,
        pwe_shadow_curse_arena_mid_conversation_nine_c_01=true,
        pwe_shadow_curse_conversation_nine_c_01=true,
        pwe_shadow_curse_conversation_three_d_01=true,
        pwe_st_reik2_loading_screen_a_01=true,
        pwe_st_reik2_loading_screen_a_02=true,
        pwe_st_woods_conversation_one_01=true,
        pwe_st_woods_conversation_two_01=true,
        pwe_temple_lake_landing_stage_conversation_05_b_01=true,
        pwe_temple_wilds_conversation_elf_04_b_01=true,
        pwe_village_02_beach_a_01=true,
        pwe_village_09_chaos_ships_a_02=true,
        pwe_village_21_elevator_ride_rant_01_b_01=true,
        pwe_village_35_missing_comrade_a_02=true,
        pwe_vs_safe_room_forest_ambush_10_b_01=true,
        pwe_we_future_two_01=true,
        pwe_wizard_tower_conversation_one_c_01=true,
        pwe_wizard_tower_conversation_six_c_01=true,
        pwh_bastion_conversation_one_01=true,
        pwh_comet_conversation_nine_01=true,
        pwh_crater_conversation_ten_01=true,
        pwh_crawl_conversation_seven_02=true,
        pwh_dal_conversation_group_one_title_two_b_01=true,
        pwh_dal_conversation_group_three_feet_b_01=true,
        pwh_dal_conversation_group_two_respect_b_01=true,
        pwh_es_backstory_three_01=true,
        pwh_es_future_two_01=true,
        pwh_fleur_conversation_eleven_01=true,
        pwh_fleur_conversation_nine_01=true,
        pwh_fleur_conversation_ten_01=true,
        pwh_fleur_conversation_twentyfive_01=true,
        pwh_gameplay_elf_killing_stormfiend_ranged_01_reply_01=true,
        pwh_gameplay_hunter_3_special_kills_in_a_row_01=true,
        pwh_gameplay_hunter_downed_3_times_05_reply_01=true,
        pwh_gameplay_hunter_downed_3_times_07_reply_01=true,
        pwh_gameplay_hunter_killing_rat_ogre_melee_01_reply_03=true,
        pwh_gameplay_hunter_potions_above_half_health_02_reply_01=true,
        pwh_gameplay_hunter_potions_above_half_health_03_reply_01=true,
        pwh_gameplay_response_125=true,
        pwh_gameplay_response_127=true,
        pwh_gameplay_response_163=true,
        pwh_gameplay_response_181=true,
        pwh_gameplay_response_22=true,
        pwh_gameplay_soldier_3_special_kills_in_a_row_01=true,
        pwh_gameplay_soldier_3_special_kills_in_a_row_agnostic_01_c_01=true,
        pwh_gameplay_soldier_caught_by_slaver_3_times_01=true,
        pwh_gameplay_soldier_caught_by_slaver_3_times_02=true,
        pwh_gameplay_soldier_caught_by_slaver_3_times_03=true,
        pwh_gameplay_soldier_downed_3_times_03=true,
        pwh_gameplay_soldier_downed_3_times_04=true,
        pwh_gameplay_soldier_downed_3_times_05=true,
        pwh_gameplay_soldier_excels_dodging_01=true,
        pwh_gameplay_soldier_hit_by_goo_thrice_02=true,
        pwh_gameplay_soldier_is_bunnyjumping_01=true,
        pwh_gameplay_soldier_killing_a_second_rat_ogre_02=true,
        pwh_gameplay_soldier_killing_rat_ogre_melee_01=true,
        pwh_gameplay_soldier_killing_rat_ogre_ranged_01=true,
        pwh_gameplay_soldier_killing_spawn_melee_01=true,
        pwh_gameplay_soldier_killing_spawn_ranged_01=true,
        pwh_gameplay_soldier_killing_stormfiend_melee_01=true,
        pwh_gameplay_soldier_killing_stormfiend_ranged_01=true,
        pwh_gameplay_soldier_killing_stormfiend_ranged_01_reply_01=true,
        pwh_gameplay_soldier_killing_stormfiend_ranged_01_reply_02=true,
        pwh_gameplay_soldier_killing_stormfiend_ranged_01_reply_03=true,
        pwh_gameplay_soldier_killing_troll_melee_01=true,
        pwh_gameplay_soldier_killing_troll_ranged_01=true,
        pwh_gameplay_soldier_misses_bomb_02=true,
        pwh_gameplay_soldier_potions_above_half_health_02=true,
        pwh_gameplay_soldier_potions_above_half_health_03=true,
        pwh_gameplay_solider_misses_bomb_01=true,
        pwh_gk_gameplay_interrupt_04=true,
        pwh_level_bell_story_one_02=true,
        pwh_level_bogenhafen_slum_story_two_02=true,
        pwh_level_catacombs_story_nine_01=true,
        pwh_level_farmlands_story_fourteen_01=true,
        pwh_level_farmlands_story_fourteen_02=true,
        pwh_level_fort_story_seven_02=true,
        pwh_level_mine_story_six_01=true,
        pwh_level_mine_story_six_02=true,
        pwh_level_mine_story_six_a_01=true,
        pwh_level_mine_story_three_02=true,
        pwh_level_skaven_stronghold_story_eight_02=true,
        pwh_level_skaven_stronghold_story_five_01=true,
        pwh_level_skaven_stronghold_story_victor_one_02=true,
        pwh_level_ussingen_story_twelve_01=true,
        pwh_morris_level_conversations_thirtyfour_01=true,
        pwh_morris_level_conversations_two_01=true,
        pwh_portals_conversation_seven_01=true,
        pwh_reik2_boat_conversation_group_one_00_b_01=true,
        pwh_reik2_conversation_group_one_05_b_01=true,
        pwh_reik2_conversation_group_three_05_b_01=true,
        pwh_reik2_light_beacon_b_02=true,
        pwh_reik2_skaven_outpost_a_01=true,
        pwh_reik2_skaven_outpost_a_02=true,
        pwh_reik2_war_camp_event_empty_tent_02_a_02=true,
        pwh_shadow_curse_conversation_seven_c_01=true,
        pwh_shovel_conversation_twentysix_01=true,
        pwh_temple_lake_crossing_first_conversation_no_elf_04_c_01=true,
        pwh_temple_lake_landing_stage_conversation_01_c_01=true,
        pwh_temple_wilds_felled_trees_conversation_05_b_01=true,
        pwh_village_03_gather_c_02=true,
        pwh_village_08_ravine_unique_01_f_01=true,
        pwh_village_21_elevator_ride_rant_01_b_01=true,
        pwh_vs_safe_room_bell_05_b_01=true,
        pwh_vs_safe_room_farmlands_05_b_01=true,
        pwh_vs_safe_room_military_05_b_01=true,
        pwh_wh_backstory_four_04=true,
        pwh_wizard_trail_conversation_three_d_01=true,
        pwh_woods_conversation_twentyeight_01=true,
        pwh_wp_bless_conversation_eighteen_01=true,
        pwh_wp_bless_conversation_nineteen_01=true,
        pwh_wp_bless_conversation_sixteen_01=true,
        pwh_wp_bless_conversation_twenty_02=true,
        pwh_wp_bless_conversation_twentysix_01=true,
        pwh_wp_bless_conversation_twentysix_03=true,
        pwh_wp_loading_screen_magnus_tower_01=true,
        pwh_wp_reik2_loading_screen_a_01=true,
        pwh_wp_reik2_loading_screen_a_02=true,
        pwh_wp_shovel_conversation_twentyeight_01=true,
    } -- end of named lines
    local function addressed(key)
        return type(key)=="string" and (named_lines[key] or key:find("empire_soldier",1,true)
            or key:find("kruber",1,true) or key:find("markus",1,true))
    end
    local function borrowed_address(system,def,index,sound)
        local roster=system._global_context
        if not roster or not roster[S.name] then return false end
        -- Test real careers, not the shared carrier VO flag, which can
        -- also be set by another modded hero, or by a client-side husk.
        if roster.es_mercenary or roster.es_huntsman or roster.es_knight or roster.es_questingknight then return false end
        return def.intended_player_profile=="empire_soldier" or addressed(sound)
            or addressed(def.localization_strings and def.localization_strings[index])
    end
    local muted={}
    mod:hook("DialogueSystem","_check_play_debug_sound",function(next,system,sound,...)
        if sound and muted[system]==sound then return true end
        return next(system,sound,...)
    end)
    local function pack(...) return {n=select("#",...),...} end
    mod:hook("DialogueSystem","rpc_play_dialogue_event",function(next,system,channel,id,level,line,index,...)
        local net=Managers.state and Managers.state.network
        local unit=net and net:game_object_or_level_unit(id,level)
        local ext=unit and system._unit_extension_data[unit]
        local def=ext and system._dialogues[NetworkLookup.dialogues[line]]
        local sound=def and def.sound_events and def.sound_events[index]
        if sound and not (by_owner[unit] or ext.context and ext.context.player_career==S.name
            or borrowed_address(system,def,index,sound)) then sound=nil end
        if not sound and not muted[system] then return next(system,channel,id,level,line,index,...) end
        local prev,before=muted[system],ext and ext.currently_playing_dialogue
        muted[system]=sound
        local values=pack(pcall(next,system,channel,id,level,line,index,...))
        muted[system]=prev
        if not values[1] then error(values[2],0) end
        if sound and ext.currently_playing_dialogue and ext.currently_playing_dialogue~=before then
            ext.currently_playing_dialogue.currently_playing_subtitle=""
        end
        return unpack(values,2,values.n)
    end)
end
