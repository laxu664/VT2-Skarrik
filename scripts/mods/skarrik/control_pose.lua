return function(mod,S)
    local tracks=mod:dofile("scripts/mods/skarrik/control_tracks")
    local recovery={down_up=.95,pin_up=1.2,hook_free=1.05,hook_drop=2.25}
    -- Native respawn status reaches husks on spawn and via hot-join sync.
    -- Only the rescued player gets assisted_respawning. Others normally see
    -- respawn_revive through AnimationSystem, NOT the original interaction.
    local function rescue_length(status)
        local u=status.assisted_respawn_flavour_unit
        if u and Unit.alive(u) then
            local seconds=Unit.get_data(u,"recovery_time")
            if type(seconds)=="number" and seconds>0 and seconds<=10 then return seconds end
        end
        return 1.5
    end
    -- A join *during* the rise receives a native animation state instead of
    -- the historical event. Match the hidden player's local pelvis to the
    -- stock clip only inside the ready state. No transforms survive this call.
    local function synced_rise(owner)
        if not Unit.alive(owner) or not Unit.has_animation_state_machine(owner)
            or not Unit.has_node(owner,"j_hips") or not Quaternion.to_elements then return end
        local node=Unit.node(owner,"j_hips")
        local p=Unit.local_position(owner,node)
        if p.z<.258 or p.z>.76 then return end
        local x,y,z,w=Quaternion.to_elements(Unit.local_rotation(owner,node))
        local best,age=.0016
        for _,a in ipairs(tracks.rescue_ref) do
            local d=(p.x-a[2])^2+(p.y-a[3])^2+(p.z-a[4])^2
            local dot=math.abs(x*a[5]+y*a[6]+z*a[7]+w*a[8])
            local score=d+.10*math.max(0,1-dot)
            if dot>.99 and score<best then best,age=score,a[1] end
        end
        return age
    end
    local function rescue_pose(r,status,t)
        local rising=status.is_assisted_respawning and status:is_assisted_respawning()
        if not r.rescue_length then
            r.rescue_length=rescue_length(status)
            r.rescue_probe_until=t+r.rescue_length+.25
        end
        if r.rescue_local and not rising then
            -- An aborted recovery must not replay its old event.
            r.rescue_at,r.rescue_cue,r.rescue_probe_until=nil,nil,nil
        end
        r.rescue_local=rising
        if not r.rescue_at then
            local cue=r.rescue_cue
            if cue and t-cue<=.35 and t>=cue then r.rescue_at=cue
            elseif rising then r.rescue_at=t
            elseif not r.sample and r.rescue_probe_until and t<=r.rescue_probe_until
                and t>=(r.rescue_probe or 0) then
                r.rescue_probe=t+.05
                local age=synced_rise(r.owner)
                if age then r.rescue_at=t-age end
            end
        end
        r.rescue_cue=nil
        return r.rescue_at and "rescue_up" or "rescue_loop"
    end
    local function clear_rescue(r)
        r.rescue_at,r.rescue_cue,r.rescue_length,r.rescue_local=nil,nil,nil,nil
        r.rescue_probe,r.rescue_probe_until=nil,nil
    end
    local function finish(r)
        clear_rescue(r)
        local joints=r.pose_joints
        if joints then
            local body=r.units[1]
            for _,j in ipairs(joints) do
                Unit.set_local_position(body,j.node,j.p:unbox())
                Unit.set_local_rotation(body,j.node,j.q:unbox())
            end
            if r.pose_controller then Unit.enable_animation_state_machine(body) end
            World.update_unit(r.world,body)
        end
        r.pose,r.pose_joints,r.pose_controller,r.pose_override=nil,nil,nil,nil
        r.pose_clock,r.pose_blend,r.pose_from,r.hook_move_until=nil,nil,nil,nil
        r.death_start=nil
        r.last_move,r.action_until=nil,0
    end
    function S.resume_combat(r)
        if not recovery[r.pose] then return false end
        local status=ScriptUnit.has_extension(r.owner,"status_system")
        if status and status.is_disabled and status:is_disabled() then return false end
        finish(r)
        r.visible,r.pose_weapons_hidden=nil,nil
        return true
    end
    function S.control_release_event(r,name,t)
        if name=="respawn_revive" then
            if not r.rescue_at then r.rescue_cue=r.rescue_cue or t end
            return
        end
        if name=="jump_attack" then r.pose_override,r.pin_finished=nil,nil end
        if name=="jump_attack_stand_up" and r.pose and r.pose:match("^pin_") and r.pose~="pin_to_down" and r.pose~="pin_up" then
            r.pose_override=t
        end
    end
    local function begin(r)
        if r.pose_joints then return true end
        local body=r.units[1]
        local joints={}
        for i,name in ipairs(tracks.names) do
            if Unit.has_node(body,name) then
                local node=Unit.node(body,name)
                joints[#joints+1]={i=i,node=node,p=Vector3Box(Unit.local_position(body,node)),q=QuaternionBox(Unit.local_rotation(body,node))}
            elseif name=="j_hips" or name=="j_spine" or name=="j_head" then
                if not r.missing_joint then mod:info("Skarrik control unavailable on this mesh, missing %s",name);r.missing_joint=true end
                return false
            end
        end
        r.pose_controller=Unit.has_animation_state_machine(body)
        if r.pose_controller then Unit.disable_animation_state_machine(body) end
        r.pose_joints=joints
        return true
    end
    local holds={ledge_into="ledge_loop",pin_fall="pin_loop",down_fall="down_loop",pin_to_down="down_loop",
        hook_catch="hook_wait",hook_raise="hook_hang",hook_ko="down_loop",hook_drop_ko="down_loop"}
    local lengths={down_fall=1.45,hook_catch=.72,hook_raise=1.8,hook_ko=1.45,hook_drop_ko=1.95}
    local loops={ledge_loop=true,down_loop=true,pin_loop=true,hook_drag=true,hook_wait=true,hook_hang=true}
    local suspended={hook_raise=true,hook_hang=true}
    local hooked={hook_catch=true,hook_wait=true,hook_drag=true,hook_raise=true,hook_hang=true}
    local pinning={pin_fall=true,pin_loop=true}
    -- pack_master_status is replicated to husks. The grabber can disappear
    -- when a caught player is hung on the pole, before the rescue.
    local function hook_state(r,status,state,t)
        local tag=status.pack_master_status
        if tag=="pack_master_unhooked" or tag=="pack_master_dropping" or tag=="pack_master_released" then return end
        if tag=="pack_master_hanging" or status.is_hanging_from_hook and status:is_hanging_from_hook() then return "hang" end
        if tag=="pack_master_hoisting" then return "raise" end
        if tag=="pack_master_pulling" then return "catch" end
        if tag~="pack_master_dragging" and state~="grabbed_by_pack_master" and
            not (status.is_grabbed_by_pack_master and status:is_grabbed_by_pack_master()) then return end
        -- Use observed displacement on both the owner and remote copies.
        local p=Unit.world_position(r.owner,0)
        if r.hook_x and p.x then
            local dx,dy,dz=p.x-r.hook_x,p.y-r.hook_y,p.z-r.hook_z
            local dist=dx*dx+dy*dy+dz*dz
            if dist>.000004 and dist<16 then r.hook_move_until=t+.16 end
        end
        r.hook_x,r.hook_y,r.hook_z=p.x,p.y,p.z
        return t<(r.hook_move_until or 0) and "drag" or "wait"
    end
    local function choose(current,down,pin,joining,released,hook)
        if hook=="raise" then return current=="hook_hang" and current or "hook_raise" end
        if hook=="hang" then return "hook_hang" end
        if hook=="catch" then
            if current=="hook_catch" or current=="hook_wait" then return current end
            return joining and "hook_wait" or "hook_catch"
        end
        if hook then
            if not joining and not hooked[current] then return "hook_catch" end
            return hook=="drag" and "hook_drag" or "hook_wait"
        end
        if hooked[current] then
            if suspended[current] then return down and "hook_drop_ko" or "hook_drop" end
            return down and "hook_ko" or "hook_free"
        end
        if down then
            if current=="hook_drop" then return "hook_drop_ko" end
            if current=="hook_free" then return "hook_ko" end
            if current=="hook_drop_ko" or current=="hook_ko" then return current end
            if pinning[current] or current=="pin_up" then return "pin_to_down" end
            if current=="pin_to_down" or current=="down_loop" or current=="down_fall" then return current end
            return joining and "down_loop" or "down_fall"
        end
        if pin and not released then
            if pinning[current] then return current end
            return joining and "pin_loop" or "pin_fall"
        end
        if pinning[current] then return "pin_up" end
        if current=="down_fall" or current=="down_loop" or current=="pin_to_down" or current=="hook_ko" or current=="hook_drop_ko" then return "down_up" end
        if recovery[current] then return current end
    end
    local ledges={ledge_into=true,ledge_loop=true,ledge_up=true}
    local function ledge_pose(r,status,state,joining)
        if state=="leave_ledge_hanging_falling" or state=="falling" then return end
        local hanging=state=="ledge_hanging" or (status.get_is_ledge_hanging and status:get_is_ledge_hanging())
            or status.is_ledge_hanging==true
        if state=="leave_ledge_hanging_pull_up" or hanging and
            ((status.is_pulled_up and status:is_pulled_up()) or status.pulled_up==true) then return "ledge_up" end
        if hanging then
            if ledges[r.pose] then return r.pose end
            return joining and "ledge_loop" or "ledge_into"
        end
    end
    function S.update_control(r,t)
        local status=ScriptUnit.has_extension(r.owner,"status_system")
        if not status or not status.is_knocked_down then
            if r.pose then finish(r);return false,true end
            return false
        end
        local machine=ScriptUnit.has_extension(r.owner,"character_state_machine_system")
        local state=machine and machine.current_state and machine:current_state()
        local pin=status.is_pounced_down and status:is_pounced_down() or state=="pounced_down"
        local down=status:is_knocked_down() or state=="knocked_down"
        local hook=hook_state(r,status,state,t)
        if not hook then r.hook_x,r.hook_y,r.hook_z,r.hook_move_until=nil,nil,nil,nil end
        if hook=="drag" or hook=="wait" then
            if r.pose=="hook_catch" and t-r.pose_at<.32 then hook="catch" end
        end
        local was_pin=r.pin_status
        if pin and not was_pin then r.pose_override=nil end
        r.pin_status=pin
        if not pin or not was_pin then r.pin_finished=nil end
        local joining=not r.pose_checked
        local ledge=not hook and not pin and not down and ledge_pose(r,status,state,joining)
        local pose=ledge or choose(r.pose,down and (not pin or r.pin_finished or r.pose_override),pin and not r.pin_finished,
            joining,r.pose_override~=nil,hook)
        r.pose_checked=true
        local dead=state=="dead" or status.is_dead and status:is_dead()
        local waiting=not dead and not down and not pin and not hook and not ledge and
            (state=="waiting_for_assisted_respawn" or
             status.is_ready_for_assisted_respawn and status:is_ready_for_assisted_respawn())
        if waiting then
            pose=rescue_pose(r,status,t)
            -- A husk may have been drawn idle before its health snapshot.
            -- Enter bound immediately; never blend down from a standing pose.
            if r.pose~="rescue_loop" and r.pose~="rescue_up" then joining=true end
        elseif r.rescue_length or r.rescue_cue and (dead or t-r.rescue_cue>.35) then
            clear_rescue(r)
        end
        if dead then pose="death" end
        if not pose then
            if r.pose then finish(r);return false,true end
            return false
        end
        if pose~=r.pose then
            if not begin(r) then return false end
            local entering=not r.pose
            r.pose_from=nil
            if not joining then
                if entering then r.pose_from=r.pose_joints
                else
                    local body=r.units[1]
                    local from={}
                    for i,j in ipairs(r.pose_joints) do
                        from[i]={p=Vector3Box(Unit.local_position(body,j.node)),q=QuaternionBox(Unit.local_rotation(body,j.node))}
                    end
                    r.pose_from=from
                end
            end
            r.death_start=nil
            if pose=="death" then
                -- Blend from the actual victim pose. A downed or pinned
                -- player must not spring upright before the final fall.
                local track=tracks.death
                if joining then r.death_start=track[#track][1]
                elseif r.pose_from and r.pose and r.pose_from[1].p:unbox().z<.60 then
                    r.death_start=.55
                end
            end
            r.pose,r.pose_at=pose,t
            r.swing,r.draw,r.guard,r.action_until=nil,nil,nil,0
            if r.spin then S.stop_spin(r) end
            if entering and not waiting and pose~="death" and not ledges[pose] and not loops[pose] then S.rat_sound(r,"hurt") end
        end
        local track=tracks[pose]
        local duration=track[#track][1]
        local elapsed=math.max(0,t-r.pose_at)
        local span=recovery[pose] or lengths[pose] or duration
        if pose=="rescue_up" then
            -- Hold the last frame while the native respawned message is in
            -- flight. Never unlock controls or extend the native recovery.
            elapsed=duration*math.min(1,math.max(0,t-r.rescue_at)/r.rescue_length)
        elseif pose=="death" then
            elapsed=math.min(duration,elapsed+(r.death_start or 0))
        elseif elapsed>=span then
            if pose=="ledge_up" then
                -- Native status clears on the final teleport. Never loop
                -- the rescue or move the carrier while waiting for its RPC.
                elapsed=duration
            elseif recovery[pose] then
                if pose=="pin_up" then r.pin_finished=pin end
                finish(r)
                return false,true
            elseif holds[pose] then
                pose=holds[pose];r.pose=pose;r.pose_at=r.pose_at+span
                track=tracks[pose];duration=track[#track][1]
                elapsed=math.max(0,t-r.pose_at)%duration
                r.pose_from=nil
            else elapsed=elapsed%duration end
        else elapsed=elapsed*duration/span end
        r.pose_clock=elapsed
        local f=math.max(0,math.min(1,(t-r.pose_at)/(pose=="death" and r.death_start and .30 or .115)))
        r.pose_blend=f*f*(3-2*f)
        if f>=1 then r.pose_from=nil end
        return true
    end
    -- Final visual pass before scene submission. Only this cosmetic body is
    -- posed. Its root, the player's mover and the attacker's constraints stay native.
    function S.render_control(r)
        if not r.pose or not r.pose_joints then return end
        local track,elapsed=tracks[r.pose],r.pose_clock
        local lo,hi=1,#track
        while hi-lo>1 do local mid=math.floor((lo+hi)/2);if track[mid][1]<=elapsed then lo=mid else hi=mid end end
        local a,b=track[lo],track[hi]
        local alpha=math.min(1,(elapsed-a[1])/(b[1]-a[1]))
        local body=r.units[1]
        for idx,j in ipairs(r.pose_joints) do
            local i=j.i
            local k=5+(i-1)*4
            local q1=Quaternion.from_elements(a[k],a[k+1],a[k+2],a[k+3])
            local q2=Quaternion.from_elements(b[k],b[k+1],b[k+2],b[k+3])
            local p=tracks.positions[i]
            local target=i==1 and Vector3(a[2]+(b[2]-a[2])*alpha,a[3]+(b[3]-a[3])*alpha,a[4]+(b[4]-a[4])*alpha)
                or Vector3(p[1],p[2],p[3])
            local rot=Quaternion.lerp(q1,q2,alpha)
            local from=r.pose_from and r.pose_from[idx]
            if from then
                target=Vector3.lerp(from.p:unbox(),target,r.pose_blend)
                rot=Quaternion.lerp(from.q:unbox(),rot,r.pose_blend)
            end
            Unit.set_local_position(body,j.node,target)
            Unit.set_local_rotation(body,j.node,rot)
        end
        World.update_unit(r.world,body)
        -- One diagnostic per control family on this rig, no chat or network event.
        local family=r.pose:match("^[^_]+")
        if r.last_pose_family~=family then
            r.last_pose_family=family
            r.reported_pose=r.reported_pose or {}
            if not r.reported_pose[family] then
                r.reported_pose[family]=true
                mod:info("Skarrik r114 control %s, joints=%d, visible=%s",r.pose,#r.pose_joints,tostring(r.visible))
            end
        end
        return true
    end
end
