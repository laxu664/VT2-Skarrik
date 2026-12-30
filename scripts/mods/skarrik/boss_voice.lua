-- Original Skarrik events are in the career's existing enemy_stormvermin_champion bank.
return function(mod,S)
    local opening,banter={},{}
    for i=1,4 do opening[i]=("ewl_level_skaven_stronghold_taunt_reply_%02d"):format(i) end
    for i=1,8 do banter[i]=("ewl_gameplay_banter_%02d"):format(i) end
    local muster=9
    local muster_event="ewl_gameplay_summoning_skaven_02"
    local idle_events={}
    for _,group in ipairs({
        {"ewl_gameplay_banter_saltzpyre_",4},
        {"ewl_level_skaven_stronghold_taunt_reply_saltzpyre_",4},
        {"ewl_gameplay_banter_rasknitt_",5},
    }) do
        for i=1,group[2] do idle_events[#idle_events+1]=group[1]..("%02d"):format(i) end
    end
    -- Append after the original voice IDs (1-8 throws, 9 muster, 10-22 idle).
    local edict=23
    local edict_event="ewl_gameplay_summoning_skaven_01"
    local function weak() return setmetatable({},{__mode="k"}) end
    local actors=weak()
    local menus=weak()
    local session,level,clock_due,next_check,active_idle,idle_unit,previous_idle
    local remaining={}
    local leaving=false
    local request_serial,voice_serial,last_intro=0,0,nil
    local function actor(unit)
        local a=actors[unit]
        if not a then a={};actors[unit]=a end
        return a
    end
    local function pick(count,previous)
        if not previous then return math.random(count) end
        local n=math.random(count-1)
        return n>=previous and n+1 or n
    end
    local function stop(state,world)
        local id=state.playing
        if id and state.world==world and WwiseWorld.is_playing(world,id) then WwiseWorld.stop_event(world,id) end
        state.playing=nil
        if active_idle==state then active_idle,idle_unit=nil,nil end
    end
    local function level_world()
        local worlds=Managers.world
        if worlds and worlds:has_world("level_world") then return worlds:world("level_world") end
    end
    local function stop_idle()
        if not active_idle then return end
        local world=level_world()
        if world and active_idle.level==world then
            stop(active_idle,Managers.world:wwise_world(world))
        else
            active_idle.playing=nil
            active_idle,idle_unit=nil,nil
        end
    end
    function S.voice_menu(view,open)
        menus[view]=open or nil
        if open then stop_idle() end
    end
    function S.select_voice(view,selected)
        local old=view._skarrik_opening
        if not selected or S.voice_muted then
            if old then stop(old,view.wwise_world);view._skarrik_opening=nil end
        elseif not old and view.wwise_world then
            last_intro=pick(#opening,last_intro)
            old={world=view.wwise_world}
            view._skarrik_opening=old
            local listener=view.local_player and view.local_player.player_unit
            if listener and Unit.alive(listener) then
                local node=Unit.has_node(listener,"j_head") and Unit.node(listener,"j_head") or 0
                local source=WwiseWorld.make_auto_source(old.world,listener,node)
                old.playing=WwiseWorld.trigger_event(old.world,opening[last_intro],source)
            else
                old.playing=WwiseWorld.trigger_event(old.world,opening[last_intro])
            end
        end
    end
    local function is_skarrik(unit)
        local ext=unit and Unit.alive(unit) and ScriptUnit.has_extension(unit,"career_system")
        return ext and ext:career_name()==S.name
    end
    local function storage()
        local state=Managers.state
        local network=state and state.network
        if not leaving and network and not network._leaving_game and not network._left_game
            and not network._game_session_disconnect and not network.game_session_shutdown
            and state.unit_storage and network.game and network:game() then
            return state.unit_storage
        end
    end
    local function quiet_audio()
        if next(menus) then return false end
        local entity=Managers.state.entity
        local dialogue=entity and entity:system("dialogue_system")
        local scene=entity and entity:system("cutscene_system")
        return dialogue and not dialogue:is_dialogue_playing() and scene and not scene:is_active()
    end
    local function active_speaker(unit)
        if not is_skarrik(unit) then return false end
        local status=ScriptUnit.has_extension(unit,"status_system")
        return status and not status:is_disabled()
    end
    local function session_ready()
        local C=S.C
        return S.career and C and (not C.enabled or C.enabled())
            and (not C.play_session or C.play_session()) and storage()
    end
    local function hear(unit,a,line)
        -- Suppress playback at the listener only. Keep the server scheduler,
        -- throw requests and sequence numbers identical for every listener.
        if DEDICATED_SERVER or S.voice_muted then return end
        local world=level_world()
        if not world then return end
        local ww=Managers.world:wwise_world(world)
        if line==edict and not active_speaker(unit) then return end
        local idle=line>muster and line~=edict
        if idle then
            if not session_ready() or not active_speaker(unit) or not quiet_audio() then return end
            for _,other in pairs(actors) do
                if other.playing and other.level==world and other.world==ww and WwiseWorld.is_playing(ww,other.playing) then return end
            end
        else
            -- Keep a running shout intact across a fast refresh or a throw.
            local protect=(line<muster and a~=active_idle) or (line==edict and a.line==edict)
            if protect and a.playing and a.level==world and a.world==ww
                and WwiseWorld.is_playing(ww,a.playing) then return end
            stop_idle()
            stop(a,ww)
        end
        a.world,a.level,a.line=ww,world,line
        local head=Unit.has_node(unit,"j_head") and Unit.node(unit,"j_head") or nil
        local event=line==edict and edict_event or line==muster and muster_event
            or idle_events[line-muster] or banter[line]
        a.playing=WwiseUtils.trigger_unit_event(world,event,unit,head)
        if idle and a.playing then active_idle,idle_unit=a,unit end
    end
    local function broadcast(unit,id,a,line)
        if line<=muster or line==edict then
            local now=Managers.time:time("game")
            a.quiet_after=now+10
            -- Avoid requesting throw banter during the 2.623s order line.
            if line==edict then a.ready=math.max(a.ready or 0,now+2.7) end
        end
        voice_serial=voice_serial+1
        mod:network_send("skarrik_boss_line_r13","all",id,voice_serial,line)
        hear(unit,a,line)
    end
    local function grant_throw(unit,id,a)
        local now=Managers.time:time("game")
        if now<(a.ready or -math.huge) then return end
        local status=ScriptUnit.has_extension(unit,"status_system")
        if status and status:is_disabled() then return end
        -- One line per volley at most. This is independent of ability cost.
        a.ready=now+8
        a.last=pick(#banter,a.last)
        broadcast(unit,id,a,a.last)
    end
    function S.throw_voice(unit)
        local units=storage()
        local id=units and units:go_id(unit)
        if not id then return end
        if Managers.player.is_server then grant_throw(unit,id,actor(unit));return end
        local peer=Managers.mechanism and Managers.mechanism:server_peer_id()
        if not peer then return end
        request_serial=request_serial+1
        mod:network_send("skarrik_throw_line_request_r13",peer,id,request_serial)
    end
    local function integer(n)
        return type(n)=="number" and n>=0 and n<=2147483647 and n%1==0
    end
    mod:network_register("skarrik_throw_line_request_r13",function(sender,id,seq)
        if not Managers.player.is_server or not integer(id) or not integer(seq) or seq==0 then return end
        local units=storage()
        local unit=units and units:unit(id)
        local player=unit and Managers.player:owner(unit)
        if not player or player:network_id()~=sender or not is_skarrik(unit) then return end
        local a=actor(unit)
        if seq<=(a.request_seen or 0) then return end
        a.request_seen=seq
        grant_throw(unit,id,a)
    end)
    function S.order_voice(unit)
        local units=Managers.player and Managers.player.is_server and storage()
        local id=units and units:go_id(unit)
        if id and units:unit(id)==unit and active_speaker(unit) then
            broadcast(unit,id,actor(unit),edict)
        end
    end
    function S.muster_voice(unit)
        local units=Managers.player.is_server and storage()
        local id=units and units:go_id(unit)
        if id and is_skarrik(unit) then broadcast(unit,id,actor(unit),muster) end
    end
    mod:network_register("skarrik_boss_line_r13",function(sender,id,seq,line)
        if Managers.player.is_server or sender~=Managers.mechanism:server_peer_id() or not integer(id)
            or not integer(seq) or seq==0 or not integer(line) or line<1 or line>edict then return end
        local units=storage()
        local unit=units and units:unit(id)
        if not is_skarrik(unit) or units:go_id(unit)~=id then return end
        local a=actor(unit)
        if seq<=(a.heard or 0) then return end
        a.heard=seq
        hear(unit,a,line)
    end)
    local function clear_schedule()
        session,level,clock_due,next_check,previous_idle=nil,nil,nil,nil,nil
        remaining={}
    end
    local function stop_lines()
        local world=level_world()
        if not world or DEDICATED_SERVER then return end
        local ww
        for _,a in pairs(actors) do
            if a.playing and a.level==world then
                ww=ww or Managers.world:wwise_world(world)
                stop(a,ww)
            end
        end
    end
    function S.set_voice_muted(muted)
        if S.voice_muted==muted then return end
        S.voice_muted=muted
        if not muted or DEDICATED_SERVER then return end
        for view in pairs(menus) do S.select_voice(view,false) end
        stop_idle()
        stop_lines()
        if S.stop_combat_grunts then S.stop_combat_grunts(level_world()) end
    end
    function S.voice_level_state(exiting)
        stop_idle()
        if exiting then
            stop_lines()
            actors=weak()
        end
        leaving=exiting
        clear_schedule()
        menus=weak()
    end
    local function next_idle()
        if #remaining==0 then
            for i=1,#idle_events do remaining[i]=i end
            for i=#remaining,2,-1 do
                local j=math.random(i)
                remaining[i],remaining[j]=remaining[j],remaining[i]
            end
            if remaining[#remaining]==previous_idle then
                remaining[1],remaining[#remaining]=remaining[#remaining],remaining[1]
            end
        end
        previous_idle=table.remove(remaining)
        return muster+previous_idle
    end
    local function quiet_near(unit)
        local state=Managers.state
        local side=state.side and state.side.side_by_unit[unit]
        local ai=state.entity:system("ai_system")
        local pos=Unit.world_position(unit,0)
        if not side or not side.enemy_broadphase_categories or not pos
            or not ai or not ai.broadphase or not ai.group_blackboard or not ai.group_blackboard.broadphase then return false end
        local hits={}
        local count=AiUtils.broadphase_query(pos,15,hits,side.enemy_broadphase_categories)
        for i=1,count do
            if HEALTH_ALIVE[hits[i]] and state.side:is_enemy(unit,hits[i]) then return false end
        end
        return true
    end
    function S.update_idle_voice()
        if leaving or not S.career or not Managers.player then return end
        if not Managers.player.is_server and not active_idle then return end
        local units=session_ready()
        local world=units and level_world()
        if active_idle then
            local a=active_idle
            if a.level~=world or not world or not active_speaker(idle_unit) or not quiet_audio() then
                stop_idle()
            elseif not WwiseWorld.is_playing(a.world,a.playing) then
                active_idle,idle_unit=nil,nil
                a.playing=nil
            end
        end
        if not Managers.player.is_server then return end
        if session~=units or level~=world then
            clear_schedule()
            session,level=units,world
        end
        if not world then return end
        local now=Managers.time:time("game")
        if next_check and now<next_check then return end
        next_check=now+2
        local speakers={}
        for _,player in pairs(Managers.player:human_and_bot_players()) do
            local unit=player.player_unit
            if is_skarrik(unit) then
                local id=units:go_id(unit)
                if id and units:unit(id)==unit then speakers[#speakers+1]=unit end
            end
        end
        if #speakers==0 then clock_due=nil;return end
        if not clock_due then clock_due=now+math.random(90,180);return end
        if now<clock_due then return end
        clock_due=now+10
        if not quiet_audio() then return end
        for _,u in ipairs(speakers) do
            if actors[u] and now<(actors[u].quiet_after or 0) then return end
        end
        local candidates={}
        for _,u in ipairs(speakers) do
            if active_speaker(u) and quiet_near(u) then candidates[#candidates+1]=u end
        end
        if #candidates>0 then
            local u=candidates[math.random(#candidates)]
            broadcast(u,units:go_id(u),actor(u),next_idle())
            clock_due=now+math.random(90,180)
        end
    end
    function S.clear_boss_voice(unit)
        local a=actors[unit]
        if not a then return end
        if a==active_idle then
            stop_idle()
        elseif a.playing and not DEDICATED_SERVER then
            local world=level_world()
            if world and a.level==world then stop(a,Managers.world:wwise_world(world)) end
        end
        actors[unit]=nil
    end
end
