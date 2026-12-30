return function(mod,S)
    local body="units/beings/enemies/skaven_stormvermin_champion/chr_skaven_stormvermin_warlord"
    local weapons="units/weapons/enemy/wpn_skaven_set/"
    local names={body,weapons.."wpn_skaven_halberd_stormvermin_champion",weapons.."wpn_skaven_sword_dual_right",weapons.."wpn_skaven_sword_dual_left"}
    S.models=names
    local rigs,by_owner,hidden,drivers={},{},{},{}
    -- Cosmetic meshes can be rebuilt without replacing the networked player.
    local sent_seq=setmetatable({},{__mode="k"})
    local seen_seq=setmetatable({},{__mode="k"})
    mod:dofile("scripts/mods/skarrik/control_pose")(mod,S)
    mod:dofile("scripts/mods/skarrik/grip_pose")(mod,S,by_owner)
    mod:dofile("scripts/mods/skarrik/sound")(mod,S,drivers,by_owner,hidden)
    local native_visibility=Unit.set_unit_visibility
    local function live(u) return u and Unit.alive(u) end
    local function event(r,name)
        local b=r.units[1]
        if live(b) and Unit.has_animation_state_machine(b) and Unit.has_animation_event(b,name) then Unit.animation_event(b,name);return true end
    end
    local function hide(r,u)
        if live(u) and not hidden[u] then
            -- A previously installed VMF wrapper can re-enter our hook. Hide
            -- before tracking so our initial mask is not read as a game request.
            native_visibility(u,false)
            hidden[u]=r
            r.hidden[u]=true
        end
    end
    S.hide_native=hide
    function S.release_hidden(r,u)
        if hidden[u]~=r then return end
        local on=r.hidden[u]
        hidden[u],r.hidden[u]=nil,nil
        if live(u) then native_visibility(u,on==true) end
    end
    mod:hook(Unit,"set_unit_visibility",function(next,u,vis,...)
        local rig=hidden[u]
        if rig then rig.hidden[u]=vis==true; return next(u,false,...) end
        return next(u,vis,...)
    end)
    local function remove(key,restore)
        local r=rigs[key]
        if not r then return end
        if live(r.lower_trophy) then World.destroy_unit(r.world,r.lower_trophy) end
        if live(r.trophy) then World.destroy_unit(r.world,r.trophy) end
        if live(r.spike) then World.destroy_unit(r.world,r.spike) end
        if r.spin then S.stop_spin(r,true) end
        S.clear_stroke(r)
        if S.remove_first then S.remove_first(r) end
        if r.units[1] then drivers[r.units[1]]=nil end
        rigs[key],by_owner[r.owner]=nil,nil
        for u,visible in pairs(r.hidden) do
            hidden[u]=nil
            if restore and live(u) then native_visibility(u,visible) end
        end
        for i=#r.units,1,-1 do
            local u=r.units[i]
            if live(u) then World.destroy_unit(r.world,u) end
        end
    end
    function S.refresh_warlord_dye()
        for _,r in pairs(rigs) do
            S.dye_cloth(r.units[1],r,"warlord")
        end
    end
    function S.release_visuals()
        for key in pairs(rigs) do remove(key,true) end
    end
    -- Keep the skinned back rack whole. The held prop is independent of the
    -- replicated projectile and its cosmetic child.
    local function draw_spike(r)
        if live(r.spike) and live(r.trophy) and live(r.lower_trophy) then return end
        if live(r.lower_trophy) then World.destroy_unit(r.world,r.lower_trophy) end
        if live(r.trophy) then World.destroy_unit(r.world,r.trophy) end
        if live(r.spike) then World.destroy_unit(r.world,r.spike) end
        local u=World.spawn_unit(r.world,S.spike_model_3p)
        r.spike=u
        if Unit.set_unit_culling then Unit.set_unit_culling(u,false) end
        Unit.set_unit_visibility(u,false)
        S.disable_cosmetic_physics(u)
        World.link_unit(r.world,u,0,r.units[1],Unit.node(r.units[1],"j_rightweaponattach"))
        Unit.set_local_position(u,0,Vector3.zero())
        Unit.set_local_rotation(u,0,Quaternion.identity())
        S.fit_stave(u,false)
        r.trophy=World.spawn_unit(r.world,S.trophy_model.."_3p")
        S.mount_trophy(r.world,r.trophy,r.units[1],false,true)
        r.lower_trophy=World.spawn_unit(r.world,S.trophy_model.."_3p")
        S.mount_trophy(r.world,r.lower_trophy,r.units[1],false,false)
    end
    local function show_spike(r,visible)
        if live(r.spike) then
            local on=r.lance and visible and not r.spike_out and not r.pose and not r.arms_blocked or false
            Unit.set_unit_visibility(r.spike,on)
            S.trophy_visibility(r.trophy,on)
            S.trophy_visibility(r.lower_trophy,on)
        end
    end
    local function show(r,visible)
        if r.visible==visible then return end
        r.visible=visible
        if not visible then r.upper_sample=nil end
        if not visible and r.swing then r.swing[2],r.swing[3],r.swing[4]=nil,nil,nil end
        for index,u in ipairs(r.units) do
            -- Keep the locally sampled skeleton animated with its render passes masked.
            if index==1 and r.sample then
                Unit.set_unit_visibility(u,true)
                for j=0,Unit.num_meshes(u)-1 do
                    local on=visible and r.meshes[index][j+1]
                    Unit.set_mesh_visibility(u,j,on,"default")
                    Unit.set_mesh_visibility(u,j,on,"shadow_caster")
                end
            else Unit.set_unit_visibility(u,visible) end
            if visible and r.meshes[index] then
                for mesh=0,#r.meshes[index]-1 do
                    Unit.set_mesh_visibility(u,mesh,r.meshes[index][mesh+1],"default")
                end
            end
        end
        show_spike(r,visible)
        if r.pose then
            for i=2,4 do Unit.set_unit_visibility(r.units[i],false) end
        end
    end
    local function mode(r,dual)
        event(r,dual and "to_dual_wield" or "to_halberd")
    end
    function S.finish_spin_graph(r,w)
        if not w.native or r.pose or r.arms_blocked or not live(r.units[1]) then return end
        if w.dual then mode(r,true) end
        event(r,"idle")
        r.last_move=nil
    end
    local function mount(r,sockets,fallback)
        for i,node in ipairs(sockets) do
            local weapon=r.units[i+1]
            if r.dual~=nil then World.unlink_unit(r.world,weapon) end
            local parent=r.units[1]
            local socket=Unit.has_node(parent,node) and node or fallback
            World.link_unit(r.world,weapon,0,parent,Unit.has_node(parent,socket) and Unit.node(parent,socket) or 0)
            Unit.set_local_position(weapon,0,Vector3.zero())
            Unit.set_local_rotation(weapon,0,Quaternion.identity())
        end
    end
    local function equip(r,dual,already_in_mode)
        local pending=r.draw
        r.draw=nil
        if dual==r.dual and not r.sheathed then
            if pending and pending.dual~=dual then mode(r,dual) end
            return
        end
        local sockets=dual and {"a_spear","j_rightweaponattach","j_leftweaponattach"}
            or {"j_rightweaponattach","a_sword_right","a_sword"}
        mount(r,sockets,dual and "j_spine1" or "j_backpack")
        r.sheathed=nil
        r.dual=dual
        if not already_in_mode then mode(r,dual) end
    end
    local function draw(r,dual,t)
        if r.draw and r.draw.dual~=dual then
            r.draw=nil
            mode(r,dual)
            event(r,"idle")
        end
        if dual==r.dual then return end
        if r.draw then
            if t>=r.draw.contact then equip(r,dual,true) end
        else
            r.swing,r.last_move=nil,nil
            mode(r,dual)
            event(r,dual and "equip_dual_wield" or "equip_halberd")
            r.draw={dual=dual,contact=t+(dual and 10/30 or 11/30)}
            r.action_until=t+.55
        end
    end
    -- The warlord's defensive_idle is a full-body idle_shouting loop and
    -- doesn't even have a dual-wield transition. Keep the r6 packet as a
    -- guard cue, but let the ordinary locomotion graph drive the legs.
    local function guard(r,active,t)
        local g=r.guard
        if active then
            if not g or g.released then
                r.guard={name="defensive_idle",start=t}
            end
            if not r.draw then r.action_until=0 end
        elseif g then
            g.released=g.released or t
            if t-g.released>=.12 then
                r.guard=nil
                if not r.swing then r.upper_sample=nil end
            end
        end
    end
    local function gait(r,unit,t)
        if r.spin or r.draw or t<(r.action_until or 0) then return end
        local locomotion=ScriptUnit.has_extension(unit,"locomotion_system")
        if not locomotion or not locomotion.current_velocity then return end
        local velocity=locomotion:current_velocity()
        if not velocity then return end
        local v=Quaternion.rotate(Quaternion.inverse(Unit.world_rotation(unit,0)),velocity)
        local x,y=v.x,v.y
        local speed2=x*x+y*y
        local name="idle"
        local stop=r.last_move=="idle" and .35 or .18
        if speed2>stop*stop then
            local lateral=math.abs(x)>math.abs(y)*(r.lateral and .85 or 1.12)
            r.lateral=lateral
            if lateral then name=x<0 and "move_left_walk" or "move_right_walk"
            elseif y<0 then name="move_bwd_walk"
            else name=speed2>(r.last_move=="move_fwd" and 6.25 or 9) and "move_fwd" or "move_fwd_walk" end
        end
        if name~=r.last_move then event(r,name);r.last_move=name end
    end
    local function spawn(key,world,owner,mesh,preview)
        if not live(owner) or not live(mesh) then return end
        local r={world=world,owner=owner,preview=preview,units={},meshes={},hidden={}}
        rigs[key],by_owner[owner]=r,r
        local pos,rot=Unit.world_position(owner,0),Unit.world_rotation(owner,0)
        for i,name in ipairs(names) do
            local u=World.spawn_unit(world,name,pos,rot)
            r.units[i]=u
            S.disable_cosmetic_physics(u)
            local defaults={}
            for j=0,Unit.num_meshes(u)-1 do
                defaults[j+1]=not Mesh.visibility or Mesh.visibility(Unit.mesh(u,j))
            end
            r.meshes[i]=defaults
        end
        drivers[r.units[1]]=r
        local player=not preview and Managers.player and Managers.player:owner(owner)
        r.sample=player and player.local_player
        local driver=r.units[1]
        if S.dye_cloth then S.dye_cloth(driver,r,"warlord") end
        Unit.enable_animation_state_machine(driver)
        Unit.set_animation_root_mode(driver,"ignore")
        Unit.set_animation_bone_mode(driver,"transform")
        Unit.set_bones_lod(driver,0)
        World.link_unit(world,r.units[1],0,owner,0)
        Unit.set_local_position(r.units[1],0,Vector3.zero())
        Unit.set_local_rotation(r.units[1],0,Quaternion.identity())
        if preview then Unit.set_local_scale(r.units[1],0,Vector3(1.14,1.14,1.14)) end
        event(r,"to_combat")
        equip(r,preview)
        event(r,"idle")
        show(r,false)
        hide(r,mesh)
        return r
    end
    local function create(key,world,owner,mesh,preview)
        remove(key,true)
        local ok,r=pcall(spawn,key,world,owner,mesh,preview)
        if not ok then remove(key,true); mod:error("Skarrik model: %s",tostring(r)); return end
        return r
    end
    mod:hook_safe("HeroPreviewer","_spawn_hero_unit",function(view)
        if S.career and view._current_career_name==S.name then create(view,view.world,view.character_unit,view.mesh_unit,true) end
    end)
    mod:hook("HeroPreviewer","_update_units_visibility",function(next,view,...)
        if view._current_career_name==S.name then view._cw_awaiting_preview=false;view._skarrik_awaiting_preview=false end
        return next(view,...)
    end)
    mod:hook_safe("HeroPreviewer","post_update",function(view)
        local r=rigs[view]
        if not r then return end
        for _,slot in pairs(view._equipment_units or {}) do
            if type(slot)=="table" then hide(r,slot.left);hide(r,slot.right) else hide(r,slot) end
        end
        show(r,view.character_unit_visible==true and view._draw_character==true)
    end)
    mod:hook("HeroPreviewer","clear_units",function(next,view,...)
        remove(view,false)
        return next(view,...)
    end)
    mod:hook_safe("PlayerUnitCosmeticExtension","_init_mesh_attachment",function(ext,world,unit,skin,profile,career)
        local previous=rigs[ext]
        if previous then remove(ext,true) end
        if S.career and career and career.name==S.name then
            local r=create(ext,world,unit,ext._tp_unit_mesh,false)
            if r and previous and previous.owner==unit and previous.world==world then
                r.rescue_at,r.rescue_cue=previous.rescue_at,previous.rescue_cue
                r.rescue_length,r.rescue_local=previous.rescue_length,previous.rescue_local
            end
            if r then show(r,ext._tp_mesh_visible~=false) end
        end
    end)
    mod:hook_safe("PlayerUnitCosmeticExtension","show_third_person_mesh",function(ext,visible)
        local r=rigs[ext]
        if r then show(r,visible==true) end
    end)
    -- A spin cue can arrive before the husk's native wield packet.
    local function dual_hand(inv,slot)
        if slot~="slot_melee" and slot~="slot_ranged" then return nil end
        local eq=inv and inv._equipment
        local data=eq and eq.slots and eq.slots[slot]
        local key=data and data.item_data and data.item_data.name
        if key=="skarrik_blades" then return true end
        if key=="skarrik_halberd" then return false end
        if not eq or not eq.slots then return slot=="slot_ranged" end
    end
    local function begin_spin(r,dual,t,lead)
        equip(r,dual)
        local w={spin=true,dual=dual,start=t,lead=lead,rate=1/S.spin_duration,facing=S.spin_heading(r.owner),
            name=dual and "attack_blades_heavy1" or "attack_heavy_sweep"}
        r.spin,r.swing,r.guard,r.pending_spike,r.action_until=w,w,nil,nil,0
        r.upper_sample,r.last_move=nil,nil
        -- Only the linked cosmetic warlord owns this graph. Leave both
        -- live swords mounted; the attack state is in the halberd branch.
        local body=r.units[1]
        if live(body) and Unit.has_animation_state_machine(body) and Unit.has_animation_event(body,"attack_spin") then
            if dual then mode(r,false) end
            w.native=event(r,"attack_spin")
        end
    end
    function S.clear_queued_spin_poses()
        for _,r in pairs(rigs) do r.queued_spin=nil end
    end
    local function valid_pose(r,q,t)
        if S.skill_exiting or t<q.at or t-q.at>.20 or r.pose or not live(r.owner)
            or not live(r.units[1]) or S.C.play_session()~=q.game then return false end
        if not q.peer then return S.owns_combat(r.owner) end
        local storage=Managers.state and Managers.state.unit_storage
        local player=Managers.player and Managers.player:owner(r.owner)
        local peer=player and (player.network_id and player:network_id() or player.peer_id)
        return storage and storage:unit(q.id)==r.owner and peer==q.peer and not S.owns_combat(r.owner)
    end
    mod:hook_safe("PlayerUnitCosmeticExtension","update",function(ext,unit,input,dt,context,t)
        local r=rigs[ext]
        if not r then return end
        -- Player ownership can be assigned after cosmetic attachment creation.
        if r.sample==nil and Managers.player then
            local player=Managers.player:owner(unit)
            if player then
                r.sample=player.local_player==true;r.visible=nil
                if S.dye_cloth then S.dye_cloth(r.units[1],r,"warlord") end
            end
        end
        local controlled,recovered=S.update_control(r,t)
        local status=ScriptUnit.has_extension(unit,"status_system")
        local blocked=controlled or status and ((status.is_dead and status:is_dead()) or (status.is_disabled and status:is_disabled())) or false
        if r.queued_spin and (blocked or not valid_pose(r,r.queued_spin,t)) then r.queued_spin=nil end
        if blocked~=(r.arms_blocked or false) then r.visible=nil;r.arms_blocked=blocked end
        if blocked then
            r.upper_sample=nil
            r.throw_state,r.aim_weight,r.pending_spike,r.spike_out,r.swing=nil,nil,nil,nil,nil
        end
        if recovered then
            r.visible=nil
            mode(r,r.dual and not r.lance)
            event(r,"idle")
        end
        local inv=ScriptUnit.has_extension(unit,"inventory_system")
        local eq=inv and inv._equipment
        if not eq or not eq.slots then
            -- On hot join the status can arrive before the equipment slots.
            if controlled and not r.pose_weapons_hidden then
                for i=2,4 do Unit.set_unit_visibility(r.units[i],false) end
                show_spike(r,false)
                r.pose_weapons_hidden=true
            elseif not controlled then r.pose_weapons_hidden=nil end
            return
        end
        local slot=inv:get_wielded_slot_name()
        local lance=slot=="slot_career_skill_weapon"
        if not controlled and lance~=(r.lance or false) then
            if lance and r.slot_seen then S.rat_sound(r,"draw") end
            r.upper_sample=nil
            r.lance,r.visible,r.swing,r.draw=lance,nil,nil,nil
            r.throw_state,r.aim_weight,r.spike_out=nil,nil,nil
            r.action_until,r.last_move=0,nil
            if lance then
                draw_spike(r)
                mount(r,{"a_spear","a_sword_right","a_sword"},"j_spine1")
                r.sheathed=true
                mode(r,false)
                event(r,"idle")
                local p=r.pending_spike
                if p and t-p.at<=.25 and t>=p.at then
                    S.stave_state(r,p.name,p.at)
                    if p.name=="spike_throw" then r.spike_out=p.at+.38 end
                end
                r.pending_spike=nil
            else
                r.pending_spike=nil
                equip(r,r.dual)
            end
        end
        r.slot_seen=true
        local q=r.queued_spin
        local dual=dual_hand(inv,slot)
        if q and not r.lance and dual==q.dual then
            r.queued_spin=nil
            begin_spin(r,q.dual,t,q.lead)
        end
        if r.spike_out and t>=r.spike_out then r.spike_out=nil;show_spike(r,ext._tp_mesh_visible~=false) end
        local holding=dual~=nil
        if r.spin and (not holding or blocked or r.swing~=r.spin or dual~=r.spin.dual
            or (t-r.spin.start)*r.spin.rate>=1) then S.stop_spin(r) end
        if r.spin then S.spin_cues(r,t) end
        if holding and not r.spin and not controlled then
            draw(r,dual,t)
        elseif not holding and (r.holding or r.draw) then
            r.draw,r.swing,r.action_until,r.last_move=nil,nil,0,nil
        end
        -- Native status is also present after a late join or a lost release
        -- cue. Push, attack and incapacitation always own their own poses.
        if not holding or blocked or r.spin or r.draw or r.sheathed or r.swing then
            r.guard=nil
        elseif status and status.is_blocking then
            guard(r,status:is_blocking(),t)
        elseif r.guard and r.guard.released then
            guard(r,false,t)
        end
        if not controlled then gait(r,unit,t) end
        for _,key in ipairs({"slot_melee","slot_ranged","slot_hat","slot_career_skill_weapon"}) do
            local data=eq.slots[key]
            if data then hide(r,data.left_unit_3p);hide(r,data.right_unit_3p) end
        end
        if r.holding~=holding then
            r.holding=holding
            if not holding and not lance then for i=2,4 do Unit.set_unit_visibility(r.units[i],false) end
            else r.visible=nil end
        end
        local visible=ext._tp_mesh_visible~=false
        if r.visible~=visible then
            show(r,visible)
            if not holding and not lance then for i=2,4 do Unit.set_unit_visibility(r.units[i],false) end end
        end
        if controlled and not r.pose_weapons_hidden then
            for i=2,4 do Unit.set_unit_visibility(r.units[i],false) end
            show_spike(r,false)
        end
        r.pose_weapons_hidden=controlled and visible or nil
    end)
    mod:hook("PlayerUnitCosmeticExtension","destroy",function(next,ext,...)
        remove(ext,false)
        return next(ext,...)
    end)
    local allowed={spin_halberd=true,spin_blades=true,attack_sweep_left=true,attack_sweep_right=true,attack_special=true,attack_combo_1=true,
        attack_combo_2=true,attack_combo_3=true,defensive_idle=true,blocked=true,idle=true,charge_attack_step=true,
        spike_throw=true,spike_aim=true,spike_ready=true,spike_windup=true}
    for name in pairs(S.blade_forms) do allowed[name]=true end
    for name in pairs(S.pole_forms) do allowed[name]=true end
    local function motion(r,name,rate,sender,id)
        r.queued_spin=nil
        if r.spin then S.stop_spin(r) end
        if r.pose and not (name~="idle" and S.resume_combat(r)) then return end
        if name=="spin_halberd" or name=="spin_blades" then
            if r.arms_blocked or S.skill_exiting then return end
            local dual=name=="spin_blades"
            -- The weapon, rather than an assumed slot, identifies the pending pose.
            local inv=ScriptUnit.has_extension(r.owner,"inventory_system")
            local t=Managers.time:time("game")
            local prep=not sender and S.spin_windup and S.spin_windup(r.owner)
            local lead=prep and math.clamp((t-prep.start)*prep.rate,0,.10)
            r.pending_spike=nil
            if not r.lance and inv and dual_hand(inv,inv:get_wielded_slot_name())==dual then
                begin_spin(r,dual,t,lead)
            else
                -- Native wield and the cosmetic channel can arrive in either order.
                local game=S.C and S.C.play_session()
                if game then r.queued_spin={at=t,dual=dual,game=game,peer=sender,id=id,lead=lead} end
            end
            return
        end
        if name:match("^spike_") then
            if r.arms_blocked then return end
            local now=Managers.time:time("game")
            if not r.lance then
                -- VMF motion may precede the native husk inventory change by a frame.
                local inv=ScriptUnit.has_extension(r.owner,"inventory_system")
                if not S.owns_combat(r.owner) or inv and inv:get_wielded_slot_name()=="slot_career_skill_weapon" then
                    r.pending_spike={name=name,at=now}
                end
                return
            end
            S.stave_state(r,name,now)
            if name=="spike_throw" then
                S.rat_sound(r,"throw")
                r.spike_out=now+.38
                show_spike(r,false)
            end
            return
        end
        if r.lance then
            local inv=ScriptUnit.has_extension(r.owner,"inventory_system")
            if name=="idle" or not inv or inv:get_wielded_slot_name()=="slot_career_skill_weapon" then return end
        end
        r.pending_spike=nil
        if name:match("^attack_heavy_") or name:match("^attack_blades_heavy") then S.rat_sound(r,"heavy") end
        local now=Managers.time:time("game")
        if name=="defensive_idle" then
            if r.arms_blocked or r.spin or r.lance then return end
            r.swing=nil
            guard(r,true,now)
            return
        elseif name=="idle" and r.guard then
            -- Preserve the current stride through release. Sending the
            -- stock idle here would interrupt the moving legs for a frame.
            guard(r,false,now)
            return
        end
        r.guard=nil
        local track=S.arm_tracks and S.arm_tracks[name]
        local overlay=S.blade_forms[name] or S.pole_forms[name]
        r.swing=overlay and {name=name,start=now,rate=rate or 1} or nil
        if not overlay then r.upper_sample,r.last_move=nil,nil end
        r.action_until=now+(track and track[#track][1]/(rate or 1) or name=="idle" and 0 or .6)
        do
            -- Slot changes and attack messages can arrive in the same frame.
            local inv=ScriptUnit.has_extension(r.owner,"inventory_system")
            if S.blade_forms[name] or name:match("^attack_combo_") then equip(r,true)
            elseif S.pole_forms[name] or name=="charge_attack_step" then equip(r,false)
            elseif inv then
                local dual=dual_hand(inv,inv:get_wielded_slot_name())
                if dual~=nil then equip(r,dual) end
            end
            if overlay then
                -- Keep the feet on the locomotion graph while the arms run on
                -- the player's hit clock. Do not start a competing boss attack.
                r.action_until=0
                if not r.last_move then event(r,"idle") end
            else event(r,name) end
        end
    end
    local weighted={attack_sweep_right=true,attack_heavy_down=true,attack_heavy_thrust=true,attack_heavy_sweep=true}
    -- A dodge can run _play_hit_animations without _play_character_impact.
    -- Tag the actual local sweep, not the target (which may already be dead).
    mod:hook_safe("ActionSweep","_play_character_impact",function(sweep,server,owner,target,breed,pos,zone,a,profile,index,power,dir,blocked)
        if not a or not weighted[a.skarrik_motion] or not breed or not target or target==owner then return end
        local r=by_owner[owner]
        local w=r and r.sample and r.swing
        if not w or w.contact or w.name~=a.skarrik_motion or r.spin or r.lance or r.dual or r.arms_blocked
            or sweep.item_name~="skarrik_halberd" or sweep.owner_unit~=owner or sweep._current_action~=a then return end
        if not Managers.state.side or not Managers.state.side:is_enemy(owner,target) then return end
        local armour=breed.hitzone_armor_categories and breed.hitzone_armor_categories[zone] or breed.armor_category
        w.edge=sweep
        w.large=breed.boss or breed.lord or breed.large or breed.is_large
        w.plate=armour==2 or armour==6
    end)
    mod:hook_safe("ActionSweep","_play_hit_animations",function(sweep,owner,a,abort,zone,armor,block)
        local r=by_owner[owner]
        local w=r and r.sample and r.swing
        if not w or w.contact or not (zone or armor or block) or r.lance or r.dual or r.arms_blocked then return end
        if not a or not a.lookup_data or a.lookup_data.item_template_name~="skarrik_halberd"
            or a.kind~="sweep" or w.name~=a.skarrik_motion then return end
        local impact=weighted[w.name]
        if impact and (w.edge~=sweep or r.spin) then return end
        w.edge=nil
        w.contact=Managers.time:time("game")
        w.resistance=(block or armor==2 or armor==6 or w.plate) and 1.22 or abort and 1.1 or 1
        if impact then S.halberd_impact(r,w,block) end
    end)
    function S.play_motion(owner,name,rate)
        local r=by_owner[owner]
        if not r or not allowed[name] or not S.owns_combat(owner) then return end
        motion(r,name,rate)
        local n=Managers.state.network
        local id=n and n:unit_game_object_id(owner)
        if id and n:game() then
            sent_seq[owner]=(sent_seq[owner] or 0)+1
            mod:network_send("skarrik_motion_r6","all",id,name,rate or 1,sent_seq[owner])
        end
    end
    mod:network_register("skarrik_motion_r6",function(sender,id,name,rate,seq)
        if type(id)~="number" or not allowed[name] or not S.C or not S.C.play_session() then return end
        if sender==Network.peer_id() then return end
        if type(rate)~="number" or not (rate>0 and rate<=16) then return end
        local storage=Managers.state.unit_storage
        local unit=storage and storage:unit(id)
        local r=unit and by_owner[unit]
        if not r or not live(unit) or S.owns_combat(unit) then return end
        if type(seq)~="number" or seq%1~=0 or seq<1 or seq<=(seen_seq[unit] or 0) then return end
        local player=Managers.player:owner(unit)
        local peer=player and (player.network_id and player:network_id() or player.peer_id)
        if peer==sender then seen_seq[unit]=seq;motion(r,name,rate,sender,id) end
    end)
    -- Visual copies have no enemy inventory, blackboard or AI damage extension.
    mod:hook("flow_callback_animation_callback",function(next,params,...)
        if params and drivers[params.unit] then return end
        return next(params,...)
    end)
    mod:hook("flow_callback_chr_enemy_inventory_send_event",function(next,params,...)
        local r=params and drivers[params.unit]
        if not r then return next(params,...) end
        -- In first person the invisible copy must not spawn another trail
        -- or a second weapon swing. Its sampled bones remain active.
        if r.lance or r.sample and not r.visible then return end
        -- V supplies its own one-shot weapon audio; the hidden native
        -- inventory must not play a second copy on the displayed weapon.
        if r.spin and params.event=="sfx_enemy_combat_stormvermin_slow_swing_attack" then return end
        local weapon=r.units[r.dual and 3 or 2]
        if live(weapon) and type(params.event)=="string" then Unit.flow_event(weapon,params.event) end
    end)
    local function frame(next,world,...)
        if S.draw_order_bolts then S.draw_order_bolts(world) end
        for _,r in pairs(rigs) do
            if r.spin and r.world==world and live(r.owner) and live(r.units[1]) then
                local a,b,c=Script.temp_count()
                local ok,err=pcall(S.draw_spin,r,Managers.time:time("game"))
                Script.set_temp_count(a,b,c)
                if not ok then
                    S.stop_spin(r)
                    mod:info("Skarrik V display skipped: %s",tostring(err))
                end
            end
            if r.world==world and r.pose and live(r.owner) and live(r.units[1]) then
                local a,b,c=Script.temp_count()
                S.render_control(r)
                Script.set_temp_count(a,b,c)
            elseif r.world==world and r.visible and (r.lance or r.swing or r.guard) and live(r.owner) and live(r.units[1]) and not r.arm_error then
                local a,b,c=Script.temp_count()
                local ok,err=pcall(S.pose_equipment,r,Managers.time:time("game"))
                Script.set_temp_count(a,b,c)
                if not ok then
                    r.arm_error=true
                    mod:error("Skarrik visual arm overlay: %s",tostring(err))
                end
            end
            if r.sample and r.world==world and live(r.owner) and live(r.units[1]) and not r.fp_failed then
                local ok,err=pcall(S.update_first,r)
                if not ok then
                    local inv=ScriptUnit.has_extension(r.owner,"inventory_system")
                    for _,d in pairs(inv and inv._equipment and inv._equipment.slots or {}) do
                        if d.left_unit_1p then S.release_hidden(r,d.left_unit_1p) end
                        if d.right_unit_1p then S.release_hidden(r,d.right_unit_1p) end
                    end
                    S.remove_first(r)
                    r.fp_failed=true
                    mod:error("Skarrik first person: %s",tostring(err))
                end
            end
        end
        return next(world,...)
    end
    mod:hook(World,"update_scene",frame)
    mod:hook(World,"update_scene_with_callback",frame)
    local dodges={dodge_left="stagger_left_dodge",dodge_right="stagger_right_dodge",dodge_bwd="stagger_bwd_dodge"}
    mod:hook(Unit,"animation_event",function(next,unit,name,...)
        local r=by_owner[unit]
        if r and (name=="jump_attack" or name=="jump_attack_stand_up" or name=="respawn_revive") then
            S.control_release_event(r,name,Managers.time:time("game"))
        end
        if r and not r.pose and not r.spin and not r.draw and dodges[name] then
            event(r,dodges[name])
            r.last_move=nil
        end
        return next(unit,name,...)
    end)
end
