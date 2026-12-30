return function(mod,S)
    local key="skarrik_back_spike"
    local slot="slot_career_skill_weapon"
    local draw="action_career_dr_4"
    local projectile_pkg="units/weapons/player/wpn_we_javelin_01/prj_we_javelin_01_3ps"
    local carrier="units/weapons/player/wpn_invisible_weapon"
    -- Load the native FP and world materials before the two SDK-built props.
    -- No custom shaders, animation graphs, collision, Flow or split back rack.
    S.spike_graph="units/beings/player/first_person_base/state_machines/ranged/javelin"
    local finish_pkg="units/weapons/player/wpn_we_javelin_01/wpn_we_javelin_01"
    local wood_pkg="resource_packages/skarrik/whittled_ash"
    local wood_unit="units/skarrik/whittled_ash"
    -- Keep the loaded retail pair together until both workshop units are ready.
    S.spike_model,S.spike_model_3p=finish_pkg,finish_pkg.."_3p"
    S.trophy_model="units/weapons/player/wpn_necromancy_skull/wpn_necromancy_skull"
    S.fp_metal="units/weapons/player/wpn_wh_halberd_01/wpn_wh_halberd_01"
    -- Reuse installed materials and bind original surface maps per instance.
    -- No extra shaders, extracted unit, enemy animation graph or weapon Flow.
    local function finish(u,mesh,slot,texture)
        if not (Unit.mesh and Material and Material.set_texture and Mesh and Mesh.material) then return false end
        if Application and Application.can_get and not Application.can_get("texture",texture) then return false end
        local target=Unit.mesh(u,mesh)
        if Mesh.has_material and not Mesh.has_material(target,slot) then return false end
        if Mesh.num_materials and Mesh.num_materials(target)~=1 then return false end
        local m=Mesh.material(target,0)
        Material.set_texture(m,"texture_map_64cc5eb8",texture)
        return true
    end
    local function surface(u,mesh,slot,texture)
        local ok,changed=pcall(finish,u,mesh,slot,texture)
        if not ok then mod:info("Skarrik surface fallback %s: %s",mesh,tostring(changed)) end
        return ok and changed
    end
    -- The same UV islands are used on both hands and the travelling mesh.
    -- Bind all three channels per instance: replacing just colour would
    -- leave the old metallic highlights and engraved normal map in place.
    local ash={
        {"texture_map_c0ba2942","textures/skarrik/carved_ash_df"},
        {"texture_map_59cd86b9","textures/skarrik/carved_ash_nm"},
        {"texture_map_0205ba86","textures/skarrik/carved_ash_ma"},
    }
    -- Only Mod.resource_package can resolve this companion .mod_bundle.
    -- Keep one VMF lease across level changes. Release after the last user.
    -- Load after the retail materials. The last argument requests a sync flush.
    local function load_wood()
        if not (mod.package_status and mod.load_package and Application and Application.can_get) then
            return false,"package API unavailable"
        end
        for _,path in ipairs({finish_pkg,finish_pkg.."_3p"}) do
            if not Application.can_get("material",path) then return false,"missing material "..path end
        end
        for _,tex in ipairs(ash) do
            if not Application.can_get("texture",tex[2]) then return false,"missing texture "..tex[2] end
        end
        if not mod:package_status(wood_pkg) then mod:load_package(wood_pkg,nil,true) end
        if mod:package_status(wood_pkg)~="loaded" then return false,"package not ready" end
        for _,path in ipairs({wood_unit,wood_unit.."_3p"}) do
            if not Application.can_get("unit",path) then return false,"missing unit "..path end
        end
        return true
    end
    function S.prepare_spike_skin()
        local ok,ready,reason=pcall(load_wood)
        if ok and ready then
            S.spike_model,S.spike_model_3p=wood_unit,wood_unit.."_3p"
            mod:info("Skarrik r47 wood ready via VMF (1p, 3p, flight)")
            return true
        end
        S.spike_model,S.spike_model_3p=finish_pkg,finish_pkg.."_3p"
        mod:info("Skarrik r47 using native spike visuals: %s",tostring(ok and reason or ready))
        return false
    end
    local function timber(u)
        if not (Unit.has_mesh and Unit.mesh and Mesh and Mesh.material and Material and Material.set_texture)
            or not Unit.has_mesh(u,"g_whittled_ash") then return false end
        local mesh=Unit.mesh(u,"g_whittled_ash")
        if Mesh.num_materials and Mesh.num_materials(mesh)~=1 then return false end
        local m=Mesh.material(mesh,0)
        for _,tex in ipairs(ash) do Material.set_texture(m,tex[1],tex[2]) end
        return true
    end
    function S.fit_stave(u,first)
        Unit.set_local_position(u,0,Vector3(0,0,first and .31 or .25))
        Unit.set_local_scale(u,0,Vector3(1.34,1.025,first and .76 or .94))
        if S.spike_model~=wood_unit then return end
        local ok,done=pcall(timber,u)
        if not ok or not done then mod:info("Skarrik ash finish unavailable: %s",tostring(done)) end
    end
    function S.mount_trophy(world,u,driver,first,upper)
        Unit.set_unit_visibility(u,false)
        S.disable_cosmetic_physics(u)
        if Unit.set_unit_culling then Unit.set_unit_culling(u,false) end
        -- Independent siblings on the same socket. Thread the shaft through
        -- the cranium behind the face and keep both crowns below the tip.
        World.link_unit(world,u,0,driver,Unit.node(driver,"j_rightweaponattach"))
        local pos,q
        if upper then
            pos=first and Vector3(.006339,.013594,.843000) or Vector3(.006339,.013594,.823000)
            q=Quaternion.from_elements(-.1020507,.0226241,-.2152539,.9709478)
        else
            pos=first and Vector3(.009027,.011979,.708000) or Vector3(.009027,.011979,.672000)
            q=Quaternion.from_elements(-.1073533,.0359199,-.3152650,.9422277)
        end
        Unit.set_local_position(u,0,pos)
        Unit.set_local_rotation(u,0,q)
        Unit.set_local_scale(u,0,Vector3(.61,.50,.49))
        return surface(u,"g_burning_head","burning_head","textures/skarrik/pale_bone")
    end
    function S.trophy_visibility(u,on)
        if not u or not Unit.alive(u) then return end
        Unit.set_unit_visibility(u,on)
        -- Both visibility groups are disabled by the native spawn Flow. Do
        -- not signal "burning_head_init" just to enable the bone geometry.
        Unit.set_visibility(u,"skull_fx",false)
        Unit.set_visibility(u,"skull_base",on)
        if on then
            Unit.set_mesh_visibility(u,"g_fx_mesh",false,"default")
            Unit.set_mesh_visibility(u,"g_fx_mesh",false,"shadow_caster")
            Unit.set_mesh_visibility(u,"g_burning_head",true,"default")
            Unit.set_mesh_visibility(u,"g_burning_head",false,"shadow_caster")
        end
    end
    S.ability={name=key,display_name="skarrik_spike_name",description="skarrik_spike_desc",
        icon="skarrik_icon_spike",cooldown=30,cost=.25,
        weapon_name=key,action_name=draw,activatable_on_wield_chain_only=true,show_gamepad_ability_bar=true}
    function S.disable_cosmetic_physics(unit)
        Unit.disable_physics(unit)
        for i=0,Unit.num_actors(unit)-1 do
            local actor=Unit.actor(unit,i)
            if actor then
                Actor.set_collision_enabled(actor,false)
                Actor.set_scene_query_enabled(actor,false)
            end
        end
    end
    -- Charged stops existing actions, then still dispatches normal weapon
    -- inputs each frame. Gate the local spear only, never a remote husk.
    local function can_handle_spike(unit)
        if not unit or not Unit.alive(unit) then return false end
        local status=ScriptUnit.has_extension(unit,"status_system")
        return status and not (status.is_charged and status:is_charged())
    end
    local spike_inputs={action_one=true,action_one_hold=true,action_one_release=true,
        action_one_softbutton_gamepad=true,action_two=true,action_two_hold=true,action_two_release=true}
    mod:hook_safe("PlayerCharacterStateCharged","on_exit",function(state)
        -- Native on_exit can buffer a held attack. Preserve wield, dodge and
        -- ability inputs, including Q back to the previously held weapon.
        local inv,input,career=state.inventory_extension,state.input_extension,state.career_extension
        if not input or not career or career._career_name~=S.name
            or not inv or inv:get_wielded_slot_name()~=slot then return end
        if spike_inputs[input.buffer_key] then
            input.buffer_key,input.input_buffer,input.input_buffer_timer,input.added_stun_buffer=nil,nil,0,false
        end
        if spike_inputs[input.new_buffer_key] then
            input.new_buffer_key,input.new_input_buffer,input.new_input_buffer_timer,input.new_buffer_key_doubleclick_window=nil,nil,0,nil
        end
    end)
    local function available(unit)
        -- An in-flight order must not eat a throw. _fire uses the most
        -- recent confirmed order at release. A pending rack reset still blocks.
        if not S.owns_combat(unit) or S.cast_pending(unit) or S.order_pending(unit,"reset") then return false end
        local career=ScriptUnit.has_extension(unit,"career_system")
        local buffs=ScriptUnit.has_extension(unit,"buff_system")
        if not career or not buffs or buffs:has_buff_perk("disable_career_ability") or career:current_ability_paused(1) then return false end
        if buffs:has_buff_perk("free_ability") then return true end
        local used,maximum=career:current_ability_cooldown(1)
        local cost=S.ability.cost
        -- A native extra use is distinct from an extra full charge. The engine
        -- consumes that use only when even the default quarter is unavailable.
        if (career._extra_ability_uses or 0)>0 and used>maximum*(1-S.ability.cost) then return true end
        return maximum-used+.00001>=maximum*cost
    end
    local function fire_action(source,aimed)
        local a=table.shallow_copy(source)
        a.hold_input,a.minimum_hold_time,a.ammo_usage=nil,nil,0
        a.skarrik_spike=true
        -- WeaponUnitExtension replicates the 3p event before local playback.
        -- Never send the elf-only last-ammo event to a soldier or its husk.
        a.anim_event_3p="attack_throw"
        a.anim_event_last_ammo_3p="attack_throw"
        a.projectile_info=table.shallow_copy(source.projectile_info)
        a.projectile_info.use_weapon_skin=false
        a.projectile_info.indexed=false
        a.impact_data=table.shallow_copy(source.impact_data)
        a.impact_data.link,a.impact_data.wall_nail=false,false
        a.impact_data.flow_event_on_init,a.impact_data.flow_event_on_walls=nil,nil
        a.chain_condition_func=function(unit)return can_handle_spike(unit) and available(unit) end
        -- The native idle selector considers every non-default action with a
        -- condition_func. The charged shot must be reachable only from aim.
        if aimed then a.condition_func=nil else a.condition_func=a.chain_condition_func end
        a.allowed_chain_actions={
            {input="action_wield",start_time=.12,action="action_wield",sub_action="default"},
            {input="action_two_hold",start_time=.45,action="action_two",sub_action="default"}}
        return a
    end
    function S.register_spike()
        -- The hidden skill weapon spawns with the player inventory, before F
        -- is pressed. Each view uses a separate native resource package.
        Managers.package:load(carrier,"skarrik_spike_carrier",nil,false)
        Managers.package:load(carrier.."_3p","skarrik_spike_carrier",nil,false)
        local original=Weapons.javelin_template
        local w=table.shallow_copy(original)
        -- The career slot bypasses the ordinary first-person loadout manifest.
        -- Pin the graph and bank before this template can be equipped. The
        -- native engine aborts on a missing graph before Lua can recover.
        Managers.package:load(w.state_machine,"skarrik_spike_graph",nil,false)
        for _,bank in ipairs(w.wwise_dep_right_hand or {}) do
            Managers.package:load(bank,"skarrik_spike_audio",nil,false)
        end
        S.bind_wield_events(w,"to_polearm")
        local src=original.actions
        local aim=table.shallow_copy(src.action_two.default)
        aim.skarrik_aim=true
        aim.anim_event_3p="attack_swing_charge"
        aim.condition_func=can_handle_spike
        aim.chain_condition_func=can_handle_spike
        aim.allowed_chain_actions={
            {input="action_wield",start_time=0,action="action_wield",sub_action="default"},
            {input="action_one",start_time=.5,action="action_one",sub_action="throw_charged"},
            {input="action_one_softbutton_gamepad",softbutton_threshold=.5,start_time=.5,action="action_one",sub_action="throw_charged"}}
        local stow=table.shallow_copy(ActionTemplates[draw].default)
        stow.skarrik_stow=true
        stow.weapon_action_hand="right"
        stow.action_priority=10
        stow.chain_condition_func=stow.condition_func
        w.actions={action_one={default=fire_action(src.action_one.throw_charged,false),
            throw_charged=fire_action(src.action_one.throw_charged,true)},action_two={default=aim},
            action_wield=table.clone(ActionTemplates.wield),[draw]={default=stow}}
        w.actions.action_one.shoot_charged=S.edict_spike_action(w.actions.action_one.default)
        assert(rawget(NetworkLookup.sub_actions,"shoot_charged"),"Native projectile sub-action missing")
        for group,sub in pairs(w.actions) do
            for name,a in pairs(sub) do
                if type(a)=="table" and a.kind then
                    a.lookup_data={item_template_name=key,action_name=group,sub_action_name=name}
                end
            end
        end
        w.name,w.ammo_data,w.destroy_indexed_projectiles=key,nil,nil
        w.wield_anim_no_ammo,w.wield_anim_no_ammo_on_husk=nil,nil
        w.default_projectile_action=w.actions.action_one.default
        w.default_spread_template=original.default_spread_template
        w.right_hand_unit,w.left_hand_unit=carrier,nil
        -- Preserve the invisible gameplay carrier and its networking. Only the
        -- locally linked first/third-person cosmetics use the selected meshes.
        local item={name=key,key=key,template=key,item_type=key,can_wield={},is_local=true,
            right_hand_unit=carrier,slot_type="ranged",display_name="skarrik_spike_name",rarity="plentiful",
            inventory_icon="skarrik_item_back_spike",hud_icon="skarrik_hud_back_spike",gamepad_hud_icon="skarrik_hud_back_spike",description="skarrik_spike_desc"}
        assert(not rawget(Weapons,key) and not rawget(ItemMasterList,key))
        for _,kind in ipairs({"item_names","damage_sources","item_template_names"}) do
            assert(not rawget(NetworkLookup[kind],key))
        end
        rawset(Weapons,key,w);rawset(ItemMasterList,key,item)
        for _,kind in ipairs({"item_names","damage_sources","item_template_names"}) do
            local ids=NetworkLookup[kind];local n=#ids+1;rawset(ids,n,key);rawset(ids,key,n)
        end
        Managers.package:load(finish_pkg,"skarrik_spike_view",nil,false)
        Managers.package:load(finish_pkg.."_3p","skarrik_spike_view",nil,false)
        Managers.package:load(S.trophy_model,"skarrik_trophy",nil,false)
        Managers.package:load(S.trophy_model.."_3p","skarrik_trophy",nil,false)
        Managers.package:load(S.fp_metal,"skarrik_view_metal",nil,false)
        Managers.package:load(projectile_pkg,"skarrik_projectile",nil,false)
        S.prepare_spike_skin()
    end
    -- Native wield_switch toggles melee/ranged and treats career weapons
    -- as ranged. Return to the weapon we left, just like tapping F again.
    -- Keep the native input gate, cooldown, storage choice and actual wield RPC.
    mod:hook("CharacterStateHelper","wield_input",function(next,input,inv,action,...)
        if action~="action_wield" or not inv or inv._previously_wielded_weapon_slot~="slot_ranged" then
            return next(input,inv,action,...)
        end
        local chosen,scroll,swap=next(input,inv,action,...)
        if chosen=="slot_melee" and not swap then
            local eq=inv:equipment()
            local slots=eq and eq.wielded_slot==slot and eq.slots
            local active=slots and slots[slot]
            local prior=slots and slots.slot_ranged
            if active and active.item_data and active.item_data.name==key and prior and prior.item_data
                and (input:get("wield_switch") or input:get_buffer("wield_switch")) then
                return "slot_ranged",scroll,swap
            end
        end
        return chosen,scroll,swap
    end)
    mod:hook("ActionInstantWield","client_owner_start_action",function(next,act,a,...)
        if a.skarrik_draw or a.skarrik_stow then
            local input=act.input_extension
            if input then
                -- A chain and an unsuccessful action lookup can both stage a
                -- next-frame press. Only consume our accepted F, never Q/1/2.
                S.clear_career_buffer(input)
                if input.get then input:get("action_career",true) end
            end
        end
        if a.skarrik_stow then
            a=table.shallow_copy(a)
            a.slot_to_wield=act.inventory_extension._previously_wielded_weapon_slot=="slot_ranged" and "slot_ranged" or "slot_melee"
        end
        return next(act,a,...)
    end)
    local function launch(unit,a,power,crit,yaw)
        local first=ScriptUnit.extension(unit,"first_person_system")
        local p,q=first:get_projectile_start_position_rotation()
        if yaw then q=Quaternion.multiply(Quaternion.axis_angle(Vector3.up(),yaw),q) end
        local aim=Vector3.normalize(Vector3.flat(Quaternion.forward(q)))
        ActionUtils.spawn_player_projectile(unit,p,q,0,ActionUtils.pitch_from_rotation(q),aim,a.speed,key,key,
            "action_one",a.lookup_data.sub_action_name,crit,math.min(2000,math.floor(power+.5)))
    end
    mod:hook("ActionThrownProjectile","client_owner_start_action",function(next_method,act,a,t,...)
        if not a.skarrik_spike then return next_method(act,a,t,...) end
        local unit=act.owner_unit
        act.skarrik_plan=nil
        if S.owns_combat(unit) and can_handle_spike(unit) then
            local career=ScriptUnit.has_extension(unit,"career_system")
            local game=career and S.skill_binding(unit,career)
            if game then
                -- The current order determines the variant, never the number of spikes.
                local plan={action=a,t=t,cost=S.ability.cost,
                    fan=S.has_talent(unit,6,3),game=game,career=career}
                -- Native ActionThrownProjectile asks ActionUtils about crit before _fire.
                S.rack_record(unit).shot=plan
                act.skarrik_plan=plan
            end
        end
        local result=next_method(act,a,t,...)
        if act.skarrik_plan and not act.skarrik_plan.released then S.play_motion(unit,"spike_windup") end
        return result
    end)
    mod:hook("ActionThrownProjectile","_fire",function(next_method,act,...)
        local a=act._current_action
        if not a or not a.skarrik_spike then return next_method(act,...) end
        local unit,plan=act.owner_unit,act.skarrik_plan
        if not plan or plan.action~=a or S.C.play_session()~=plan.game or not Unit.alive(unit)
            or not S.owns_combat(unit) or S.rack_record(unit).shot~=plan
            or S.skill_binding(unit,plan.career)~=plan.game then return end
        local inv=ScriptUnit.has_extension(unit,"inventory_system")
        local status=ScriptUnit.has_extension(unit,"status_system")
        local first=ScriptUnit.has_extension(unit,"first_person_system")
        if not inv or not status or not first or inv:get_wielded_slot_name()~=slot then return end
        -- A late fire callback can race the state transition. Never release an
        -- interrupted wind-up, even if the charge ends before another callback.
        if plan.interrupted then return end
        if not plan.released and status.is_charged and status:is_charged() then
            plan.interrupted=true
            return
        end
        if status:is_dead() or status:is_disabled() then return end
        if plan.released then
            -- Only a real native extra_shot tick can repeat the centre projectile.
            if act._extra_buff_shot and act.state=="shooting"
                and act._time_to_shoot and plan.tick~=act._time_to_shoot then
                plan.tick=act._time_to_shoot
                launch(unit,plan.projectile,plan.power,plan.crit)
            end
            return
        end
        if not available(unit) or not S.reserve_cast(unit,plan.career,plan.cost) then return end
        plan.released=true
        local released_at=Managers.time:time("game")
        local power=act._power_level
        local crit=act._is_critical_strike
        -- Commit once, after any order acknowledgement during windup.
        if S.order_active(unit,released_at) then a=Weapons[key].actions.action_one.shoot_charged end
        plan.projectile,plan.power,plan.crit=a,power,crit
        plan.tick=act._time_to_shoot
        launch(unit,a,power,crit)
        -- One paid throw, one animation and one set of ability callbacks per fan.
        if plan.fan then
            launch(unit,a,power,crit,math.rad(-7.5))
            launch(unit,a,power,crit,math.rad(7.5))
        end
        S.play_motion(unit,"spike_throw")
        S.throw_voice(unit)
    end)
    mod:hook("ActionThrownProjectile","finish",function(next_method,act,...)
        if act._current_action and act._current_action.skarrik_spike then
            if act.state=="waiting_to_shoot" then act.state="shot" end
            local plan=act.skarrik_plan
            if plan and act.owner_unit then
                local v=S.rack_record(act.owner_unit)
                if v.shot==plan then
                    v.shot=nil
                    if not plan.released then S.play_motion(act.owner_unit,"spike_ready") end
                end
            end
            act.skarrik_plan=nil
        end
        return next_method(act,...)
    end)
    mod:hook_safe("CareerExtension","destroy",function(ext)
        if ext._unit and ext._career_name==S.name then S.clear_rack(ext._unit,true);S.clear_boss_voice(ext._unit) end
    end)
    -- Keep the networked projectile, its root pose, native effects and hit
    -- actors intact. Replace only the four render meshes with a rigid child.
    local flights=setmetatable({},{__mode="k"})
    S.order_bolts=setmetatable({},{__mode="k"})
    local function clear_flight(ext)
        S.order_bolts[ext]=nil
        local skin,world=ext.skarrik_flight,flights[ext]
        if not skin or not world then return end
        ext.skarrik_flight,flights[ext]=nil,nil
        if Unit.alive(skin) then World.destroy_unit(world,skin) end
    end
    function S.release_spike_skin()
        for ext in pairs(flights) do clear_flight(ext) end
        S.order_bolts=setmetatable({},{__mode="k"})
        S.spike_model,S.spike_model_3p=finish_pkg,finish_pkg.."_3p"
        if mod.package_status and mod:package_status(wood_pkg) then
            mod:unload_package(wood_pkg)
        end
    end
    local function link_flight(ext,world,u)
        local skin=World.spawn_unit(world,S.spike_model_3p)
        if not skin then return end
        ext.skarrik_flight,flights[ext]=skin,world
        Unit.set_unit_visibility(skin,false)
        S.disable_cosmetic_physics(skin)
        if not timber(skin) then clear_flight(ext);return end
        World.link_unit(world,skin,0,u,0)
        Unit.set_local_position(skin,0,Vector3(0,-1.115,0))
        Unit.set_local_rotation(skin,0,Quaternion.axis_angle(Vector3.right(),-math.pi*.5))
        Unit.set_local_scale(skin,0,Vector3(1.34,1.025,1))
        World.update_unit(world,skin)
        Unit.set_unit_visibility(skin,true)
        -- Stock Flow re-enables its "mesh" group after a delay. Keep all
        -- four old render-only children inside the wooden body, even then.
        -- Never shrink or transform node 0, which is the live projectile.
        local tiny=Vector3(.0001,.0001,.0001)
        for _,name in ipairs({"g_javelin_01","g_javelin_01_LOD1","g_javelin_01_LOD2","s_javelin_01"}) do
            if Unit.has_node(u,name) then
                local node=Unit.node(u,name)
                if node and node~=0 then Unit.set_local_scale(u,node,tiny) end
            end
        end
        Unit.set_visibility(u,"mesh",false)
    end
    local function ready(ext,world,u)
        if ext.item_name~=key then return end
        if S.note_spike then S.note_spike(ext) end
        -- This is the exact sub-action sent by the stock projectile codec.
        -- Aim alone never empowers an ordinary throw, even on a late husk.
        local lookup=ext.action_lookup_data
        if lookup and lookup.sub_action_name=="shoot_charged" and ext._owner_unit and world and world==ext._world
            and u and ext._projectile_unit==u and Unit.alive(u) and not S.order_bolts[ext] then
            local loc=ext.locomotion_extension
            S.order_bolts[ext]={world=world,unit=u,start=loc and loc.initial_position_boxed}
        end
        if S.spike_model~=wood_unit then return end
        if ext.skarrik_flight or not u or ext._projectile_unit~=u or not Unit.alive(u)
            or not world or ext._world~=world or not Unit.set_visibility then return end
        local ok,err=pcall(link_flight,ext,world,u)
        if not ok then
            clear_flight(ext)
            mod:info("Skarrik flying prop skipped: %s",tostring(err))
        end
    end
    local function finish_flight(ext)
        if not ext._active then clear_flight(ext) end
    end
    for _,cls in ipairs({"PlayerProjectileUnitExtension","PlayerProjectileHuskExtension"}) do
        mod:hook_safe(cls,"extensions_ready",ready)
        mod:hook_safe(cls,"stop",finish_flight)
        mod:hook_safe(cls,"_stop_by_life_time",finish_flight)
        mod:hook_safe(cls,"destroy",clear_flight)
    end
end
