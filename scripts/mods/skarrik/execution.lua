return function(mod,S)
    -- One host-confirmed event, independent of the dying enemy's network id.
    -- No damage templates or combat callbacks are used for presentation.
    local pending,heard={},{}
    local serial=0
    local accent
    local sound_at=-math.huge
    local function session()
        return not S.skill_exiting and S.career and Managers.player and S.C and S.C.play_session()
    end
    function S.reset_executions()
        pending,heard={},{}
        sound_at,accent=-math.huge,nil
    end
    function S.execution_mark(owner,target)
        local game=session()
        local state=game and Managers.state
        local storage=state and state.unit_storage
        local id=storage and storage:go_id(owner)
        if not id or not Managers.player.is_server or storage:unit(id)~=owner
            or not Unit.alive(target) or not Unit.alive(owner) then return end
        -- Capture the torso before native death can replace the unit or its rig.
        local joint=Unit.has_node(target,"j_spine1") and "j_spine1"
            or Unit.has_node(target,"j_spine") and "j_spine"
        local pos=joint and Unit.world_position(target,Unit.node(target,joint)) or Unit.world_position(target,0)+Vector3.up()*.9
        if not Vector3.is_valid(pos) then return end
        return {id=id,owner=owner,game=game,storage=storage,x=pos.x,y=pos.y,z=pos.z,t=Managers.time:time("game")}
    end
    function S.confirm_execution(mark)
        pending[#pending+1]=mark
    end
    local function coord(x)
        return type(x)=="number" and x>=-100000 and x<=100000
    end
    local function play(game,id,seq,x,y,z)
        if DEDICATED_SERVER or not game or not Managers.world or not Managers.world:has_world("level_world")
            or not coord(x) or not coord(y) or not coord(z) then return end
        local store=Managers.state.unit_storage
        local owner=store and store:unit(id)
        if not owner or not Unit.alive(owner) or store:go_id(owner)~=id or not GameSession.game_object_exists(game,id) then return end
        local career=ScriptUnit.has_extension(owner,"career_system")
        if not career or career:career_name()~=S.name or seq<=(heard[id] or 0) then return end
        heard[id]=seq
        local world=Managers.world:world("level_world")
        local pos=Vector3(x,y,z)
        local away=Vector3.flat(pos-Unit.world_position(owner,0))
        local dir=Vector3.length_squared(away)>.001 and Vector3.normalize(away) or Vector3.forward()
        -- Only finite retail material effects at the confirmed hit point.
        -- A slash across the wound, then an upward spray away from the camera.
        local facing=Quaternion.look(dir)
        local blood=not BloodSettings or ((not BloodSettings.enemy_blood or BloodSettings.enemy_blood.enabled)
            and (not BloodSettings.hit_effects or BloodSettings.hit_effects.enabled))
        local slash=blood and "fx/hit_flesh_slash" or "fx/hit_cloth_slash"
        if Application.can_get("particles",slash) then
            World.create_particles(world,slash,pos,facing)
        end
        if blood then
            if Application.can_get("particles","fx/impact_blood_02") then
                World.create_particles(world,"fx/impact_blood_02",pos,facing)
            end
            if Application.can_get("particles","fx/impact_blood") then
                World.create_particles(world,"fx/impact_blood",pos,Quaternion.look(Vector3.normalize(dir*.45+Vector3.up())))
            end
        end
        if Application.can_get("particles","fx/sword_sparks") then
            World.create_particles(world,"fx/sword_sparks",pos,Quaternion.look(Vector3.normalize(Vector3.up()-dir*.7)))
        end
        local t=Managers.time:time("game")
        local player=Managers.player:owner(owner)
        local fp=player and player.local_player and not player.bot_player and ScriptUnit.has_extension(owner,"first_person_system")
        -- No explosion template, additional hits, remote audio RPC or screen overlay.
        -- Every victim gets VFX. Clustered deaths share one cut and bass transient.
        if t<sound_at then return end
        sound_at=t+.20
        if WwiseUtils and WwiseUtils.trigger_position_event then
            local hit=blood and "Play_combat_enemy_head_crush" or "axe_2h_hit"
            WwiseUtils.trigger_position_event(world,hit,pos)
        end
        if fp and fp.play_sound_event then
            fp:play_sound_event("slashing_hit")
            accent={game=game,owner=owner,id=id,t=t}
        end
    end
    local function finish_accent()
        local e=accent
        local now=Managers.time:time("game")
        if now>=e.t and now<e.t+.07 then return end
        accent=nil
        if now<e.t or now>e.t+.22 or session()~=e.game or not Managers.state
            or not Managers.state.unit_storage or Managers.state.unit_storage:unit(e.id)~=e.owner
            or not Unit.alive(e.owner) then return end
        local p=Managers.player:owner(e.owner)
        local fp=p and p.local_player and not p.bot_player and ScriptUnit.has_extension(e.owner,"first_person_system")
        if not fp or not fp.play_sound_event then return end
        -- Chaos Wastes buff_explosion sound only. The regular weapon bank
        -- contains its own play targets, including in the Keep.
        fp:play_sound_event("fireball_big_hit")
        local cam=Managers.state.camera
        if cam and cam.camera_effect_shake_event and fp.first_person_mode_active and fp:first_person_mode_active() then
            cam:camera_effect_shake_event("swing_impact_down_no_damage",now,.67)
        end
    end
    function S.flush_executions()
        if accent then finish_accent() end
        if #pending==0 then return end
        local batch=pending
        pending={}
        local game=session()
        if not game or not Managers.player.is_server then return end
        local t=Managers.time:time("game")
        for _,e in ipairs(batch) do
            if e.game==game and e.storage==Managers.state.unit_storage and e.storage:unit(e.id)==e.owner
                and t>=e.t and t-e.t<1 and Unit.alive(e.owner) and GameSession.game_object_exists(game,e.id) then
                serial=serial+1
                mod:network_send("skarrik_execution_r75","all",e.id,serial,e.x,e.y,e.z)
                play(game,e.id,serial,e.x,e.y,e.z)
            end
        end
    end
    mod:network_register("skarrik_execution_r75",function(sender,id,seq,x,y,z)
        local game=session()
        if not game or Managers.player.is_server or not Managers.mechanism or sender~=Managers.mechanism:server_peer_id()
            or type(id)~="number" or id<0 or id>65535 or id%1~=0
            or type(seq)~="number" or seq<=0 or seq>2147483647 or seq%1~=0 then return end
        play(game,id,seq,x,y,z)
    end)
end
