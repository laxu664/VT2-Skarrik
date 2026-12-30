return function(mod,S)
    local shield,glaive="skaven_storm_vermin_with_shield","skaven_storm_vermin"
    local slave,monk="skaven_slave","skaven_plague_monk"
    local kinds={[shield]=true,[glaive]=true,[slave]=true,[monk]=true}
    local packages={"resource_packages/careers/dr_ranger","resource_packages/careers/es_mercenary"}
    local director,fx_loaded,sequence=nil,false,0
    local owners,jobs,pets,visuals,pending,particles={},{},{},{},{},{}
    local next_update,next_sync,token=0,0,0
    local function now() return Managers.time:time("game") end
    local function host() return Managers.player and Managers.player.is_server end
    local function host_peer() return Managers.mechanism and Managers.mechanism:server_peer_id() end
    local function live(u) return u and Unit.alive(u) end
    local function career(u)
        local ext=live(u) and ScriptUnit.has_extension(u,"career_system")
        return ext and ext:career_name()==S.name
    end
    local function game_id(u) return Managers.state.network:unit_game_object_id(u) end
    -- Friendly side membership does not disable either of the two native
    -- player movement constraints. Never edit the shared breed or the
    -- minion's mover, navbot, hit actors or floor collision.
    local reason="skarrik_guard_passage"
    local passage={}
    local function allow_passage(u)
        local ai=ScriptUnit.has_extension(u,"ai_system")
        if not ai then return end
        local v=passage[u]
        if not v or v.ai~=ai then
            v={ai=ai,radius=ai.player_locomotion_constrain_radius}
            passage[u]=v
        end
        ai.player_locomotion_constrain_radius=nil
        local loc=ScriptUnit.has_extension(u,"locomotion_system")
        local state=loc and loc._collision_state
        if state and state.actor and state.disable_reasons and loc.set_collision_disabled then
            if not state.disable_reasons[reason] then loc:set_collision_disabled(reason,true) end
            v.loc,v.state=loc,state
        end
    end
    local function restore_passage(u)
        local v=passage[u]
        passage[u]=nil
        if not v or not live(u) then return end
        local ai=ScriptUnit.has_extension(u,"ai_system")
        if ai==v.ai and ai.player_locomotion_constrain_radius==nil then
            ai.player_locomotion_constrain_radius=v.radius
        end
        local loc=ScriptUnit.has_extension(u,"locomotion_system")
        if loc and loc==v.loc and loc._collision_state==v.state and v.state.disable_reasons[reason] then
            loc:set_collision_disabled(reason,false)
        end
    end
    -- Only the issuing player sees the current command, as with Undead
    -- Servants. Never remove the party's ping or the summon's ally outline.
    local focus_duration=12
    local marked,requests=nil,{}
    local last_ack=0
    local function unmark()
        local m=marked
        marked=nil
        if not m then return end
        local ext=live(m.target) and ScriptUnit.has_extension(m.target,"outline_system")
        if ext and ext==m.ext then ext:remove_outline(m.id) end
    end
    local function valid_target(u,target)
        if not career(u) or not live(target) or not HEALTH_ALIVE[target] then return false end
        local status=ScriptUnit.has_extension(u,"status_system")
        local enemy_status=ScriptUnit.has_extension(target,"status_system")
        return status and not status:is_dead() and Managers.state.side:is_enemy(u,target)
            and not (enemy_status and enemy_status.is_invisible and enemy_status:is_invisible())
    end
    local function confirm_focus(u,target,serial,expires)
        if not valid_target(u,target) then unmark();return end
        local ext=ScriptUnit.has_extension(target,"outline_system")
        if marked and marked.target==target and marked.ext==ext and marked.owner==u then
            marked.expires,marked.serial=expires,serial
            return
        end
        unmark()
        if not ext then return end
        local style=table.shallow_copy(OutlineSettings.templates.necromancer_command)
        style.outline_color=OutlineSettings.templates.target_enemy.outline_color
        local id=ext:add_outline(style)
        if id then marked={owner=u,target=target,serial=serial,expires=expires,ext=ext,id=id} end
    end
    local remove_visual
    -- The director still registers the unit after spawned_func returns.
    -- Defer failed spawns until post_update, scoped to this session and generation.
    local rejected={}
    local wave_limit=15
    local function on_reuse(ext,unit)
        local u=unit or ext._unit or ext.unit
        if not u then return end
        rejected[u]=nil
        if marked and marked.target==u then unmark() end
        for key,req in pairs(requests) do if req.target==u then requests[key]=nil end end
        for _,r in pairs(owners) do if r.focus==u then r.focus=nil end end
        if not passage[u] and not visuals[u] then return end
        remove_visual(u)
        local r=pets[u]
        if r then
            pets[u],jobs[r]=nil,nil
            S.detach_warband_unit(u)
        end
    end
    for _,class in ipairs({"AISimpleExtension","AiHuskBaseExtension"}) do
        mod:hook_safe(class,"freeze",function(ext)on_reuse(ext)end)
        mod:hook_safe(class,"unfreeze",on_reuse)
    end
    local callbacks=AnimationCallbackTemplates and AnimationCallbackTemplates.client
    if callbacks and callbacks.anim_cb_enable_skeleton_collison then
        mod:hook_safe(callbacks,"anim_cb_enable_skeleton_collison",function(u)
            if passage[u] and live(u) and S.warband_active() then allow_passage(u) end
        end)
    end
    local clear_duties
    local function reset()
        clear_duties()
        rejected={}
        unmark()
        requests,last_ack={},0
        for u in pairs(visuals) do remove_visual(u) end
        for u in pairs(passage) do restore_passage(u) end
        owners,jobs,pets,visuals,pending,particles={},{},{},{},{},{}
        if S.reset_dyes then S.reset_dyes() end
        next_update,next_sync=0,0
        S.reset_warband_ai()
    end
    local world_key,game_key,prepared,leaving
    function S.warband_level_state(exiting)
        leaving=exiting
        if exiting then
            reset()
            director,world_key,game_key,prepared=nil,nil,nil,nil
        end
    end
    local function active_game()
        if not leaving and Managers.player and S.C then return S.C.play_session() end
    end
    function S.warband_active()
        local state=Managers.state
        return game_key and state and state.unit_storage==world_key and state.conflict==director and active_game()==game_key
    end
    function S.is_clan_guard(unit)
        local r=pets[unit]
        local b=r and BLACKBOARDS and BLACKBOARDS[unit]
        return b and r.unit==unit and r.board==b and r.generation==b.unique_id and S.warband_active() or false
    end
    local function session()
        local state=Managers.state
        local key=state and state.unit_storage
        local game=key and active_game()
        if not game then return end
        local d=state.conflict
        if key~=world_key or d~=director or game~=game_key then
            reset()
            world_key,director,game_key,prepared=key,d,game,nil
        end
        return host() and d or (not host() and key)
    end
    -- Team duties are map-local. The host alone owns the rolls and rewards.
    -- Never register entries in the game's shared quest/reward network arrays.
    local squads={
        {slave,6,150}, {false,0,100},
        {monk,2,15}, {shield,2,10},
        {glaive,3,1}
    }
    local duties,subscribers,cds,epoch,revision,received,dirty
    local next_send,next_check,next_dispatch,next_load,preload_owner
    clear_duties=function()
        duties,subscribers,cds=nil,{},{}
        epoch,revision,received,dirty=(epoch or 0)+1,0,-1,false
        next_send,next_check,next_dispatch,next_load,preload_owner=0,0,0,0,nil
    end
    clear_duties()
    local function map_info()
        local m=Managers.state and Managers.state.game_mode
        local mode=m and m.game_mode_key and m:game_mode_key()
        if mode~="adventure" and mode~="deus" and mode~="survival" then return end
        local tr=Managers.level_transition_handler
        local level=tr and tr:get_current_level_keys()
        local info=level and LevelSettings and LevelSettings[level]
        if not info or info.hub_level or info.tutorial_level then return end
        return level,mode
    end
    local quest={}
    quest.__index=quest
    function quest:get_progress() return self.value,self.limit end
    function quest:get_status()
        if self.board~=duties or not duties.active or self.index>duties.count or self~=duties[self.index] then
            return InGameChallengeStatus.Paused
        end
        return self.value>=self.limit and InGameChallengeStatus.Finished or InGameChallengeStatus.InProgress
    end
    function quest:get_result() return InGameChallengeResult.Completed end
    function quest:get_challenge_name() return "skarrik_duty_"..self.id end
    function quest:is_repeatable() return false end
    function quest:get_reward() return {icon="skarrik_faction_icon",description_values={}} end
    function quest:get_reward_name() return "skarrik_squad_"..self.id end
    local function task(board,i,id,limit,value)
        board[i]=setmetatable({board=board,index=i,id=id,limit=limit,value=value or 0},quest)
    end
    local function roll(side,level,mode)
        local diff=Managers.state.difficulty
        local rank=diff and diff:get_difficulty_rank()
        if not rank then return end
        local seed=tonumber(Managers.level_transition_handler:get_current_level_seed())
        if not seed then return end
        -- Don't advance combat RNG or the expedition's seed.
        for i=1,#level do seed=(seed*31+level:byte(i))%2147483647 end
        local function choose(pool)
            seed=(seed*48271+1)%2147483647
            return table.remove(pool,1+seed%#pool)
        end
        local first,second=choose({1,2}),choose({3,4,5})
        local rest={}
        for id=1,5 do if id~=first and id~=second then rest[#rest+1]=id end end
        local ratio=math.max(.50,math.min(1,(rank-2)*.125+.50))
        if mode=="deus" then ratio=ratio*.5 end
        local board={level=level,side=side,count=2,active=true}
        for i,id in ipairs({first,second,choose(rest)}) do
            task(board,i,id,math.max(1,math.ceil(squads[id][3]*ratio)))
        end
        duties,dirty=board,true
    end
    local function refresh_board(t,side)
        local level,mode=map_info()
        if not level then
            local gm=Managers.state.game_mode
            if duties and gm and gm.game_mode_key and gm:game_mode_key() then clear_duties() end
            return
        end
        local sides=Managers.state.side
        side=side or (sides and sides.get_side_from_name and sides:get_side_from_name("heroes"))
        if not side or not side.PLAYER_AND_BOT_UNITS then return end
        if duties and duties.level~=level then clear_duties() end
        local any,extra=false,false
        for _,u in ipairs(side.PLAYER_AND_BOT_UNITS) do
            if career(u) then
                any=true
                preload_owner=u
                extra=extra or S.has_talent(u,3,2)
            end
        end
        if any and not duties then roll(side,level,mode) end
        local board=duties
        if not board then return end
        if any then
            board.last_seen,board.side=t,side
            -- Subsequent expedition boons add a third independent objective,
            -- without rerolling either current duty or replaying past kills.
            local count=extra and 3 or 2
            if not board.active or board.count~=count then dirty=true end
            board.active,board.count=true,count
        elseif board.active and t-(board.last_seen or t)>2 then
            board.active,dirty=false,true
        end
    end
    function S.duty_kill(side,breed,killer)
        if not host() or not session() or pets[killer] then return end
        local member=false
        for _,u in ipairs(side.PLAYER_AND_BOT_UNITS) do if killer==u then member=true;break end end
        if not member then return end
        if not duties or not duties.active then
            local t=now()
            if t<next_check then return end
            refresh_board(t,side)
        end
        local board=duties
        if not board or not board.active or board.side~=side then return end
        local kind=(breed.boss or breed.lord) and 5 or breed.special and 4 or breed.elite and 3
        for i=1,board.count do
            local q=board[i]
            if (q.id<=2 or kind==q.id) and q.value<q.limit then
                q.value=q.value+1
                dirty=true
            end
        end
    end

    -- Each payload is an absolute snapshot. A fresh client token on every
    -- world and a monotone sequence reject previous levels and reordered RPCs.
    local function integer(n,hi)
        return type(n)=="number" and n>=0 and n<=hi and n%1==0
    end
    local function encode(q)
        return q.id*1000000+q.limit*1000+q.value
    end
    local function player_slot(p)
        local peer=p and p:network_id()
        if peer then return tostring(peer).."/"..tostring(p.local_player_id and p:local_player_id() or 1) end
    end
    local function unlocked(u)
        local board=duties
        if not board or not board.active then return end
        local count=board.count==3 and S.has_talent(u,3,2) and 3 or 2
        local can_summon,cd=false,60
        for i=1,count do
            local q=board[i]
            if q.value>=q.limit then
                if q.id==2 then cd=42 else can_summon=true end
            end
        end
        if can_summon then return cd,count end
    end
    local function clock_for(p)
        local u=p and p.player_unit
        local cd=career(u) and unlocked(u)
        if not cd then return 0,0 end
        local wave=owners[u] and owners[u].muster
        if wave and not wave.announced and wave.board==duties then return cd,cd,true end
        local started=cds[player_slot(p)]
        return cd,started and math.clamp(started+cd-now(),0,cd) or 0
    end
    function S.guard_timer(u)
        if not duties or not duties.active or S.skill_exiting or not S.warband_active() or not career(u) then return end
        local p=Managers.player:owner(u)
        if not p or not p.local_player or p.bot_player or p.player_unit~=u then return end
        local status=ScriptUnit.has_extension(u,"status_system")
        if not status or status:is_dead() then return end
        if host() then
            local cd,left=clock_for(p)
            if cd>0 then return left,cd end
        elseif duties.duration and duties.duration>0 then
            if duties.preparing and now()<duties.preparing then return duties.duration,duties.duration end
            return math.clamp(duties.end_t-now(),0,duties.duration),duties.duration
        end
    end
    local function snapshot(peer,token)
        local b=duties
        revision=revision+1
        local active=b and b.active
        local cd,left,preparing=clock_for(Managers.player:player_from_peer_id(peer))
        mod:network_send("skarrik_duties_r97",peer,token,revision,
            active and encode(b[1]) or 0,active and encode(b[2]) or 0,
            active and b.count==3 and encode(b[3]) or 0,cd,math.floor(left*1000+.5),preparing==true)
    end
    local function subscribe(sender,token,level)
        if not integer(token,2147483647) or not level or map_info()~=level then return end
        local players=Managers.player
        if not players:player_from_peer_id(sender) then return end
        subscribers[sender]=token
        snapshot(sender,token)
    end
    local function decode(v)
        if not integer(v,5999999) then return end
        local id,limit,value=math.floor(v/1000000),math.floor(v/1000)%1000,v%1000
        if squads[id] and limit>0 and limit<=squads[id][3] and value<=limit then return id,limit,value end
    end
    mod:network_register("skarrik_duties_r97",function(sender,token,seq,x,y,z,cd,ms,preparing)
        if host() or not sender or sender~=host_peer() or not S.warband_active() or not map_info()
            or token~=epoch or not integer(seq,2147483647) or seq<=received
            or (cd~=0 and cd~=60 and cd~=42) or not integer(ms,cd*1000) then return end
        if x==0 and y==0 and z==0 then received,duties=seq,nil;return end
        local a=decode(x)
        local b=decode(y)
        local c=decode(z)
        if not a or a>2 or not b or b<3 or (z~=0 and (not c or c==a or c==b)) then return end
        received=seq
        local board=duties or {}
        board.active,board.count=true,z~=0 and 3 or 2
        board.duration,board.end_t=cd,now()+ms*.001
        board.preparing=preparing==true and ms==cd*1000 and now()+wave_limit or nil
        for i,v in ipairs({x,y,z}) do
            if v~=0 then
                local id,limit,value=decode(v)
                local q=board[i]
                if not q or q.id~=id or q.limit~=limit then task(board,i,id,limit,value)
                else q.value=value end
            else board[i]=nil end
        end
        duties=board
    end)
    local function send_progress(t)
        if t<next_send or not dirty then return end
        next_send,dirty=t+.25,false
        for peer,token in pairs(subscribers) do
            if Managers.player:player_from_peer_id(peer) then snapshot(peer,token)
            else subscribers[peer]=nil end
        end
    end

    -- Join the stock challenge tracker (including HUD customizer, retained
    -- renderer, sound milestones and restacking). Never tint native widgets.
    local tints={
        background_rect={0,0,0,0},background_lilies={255,255,255,255},
        corner_top_right={0,0,0,0},corner_bot_right={0,0,0,0},lily={0,0,0,0},
        progress={255,241,61,41},progress_bg={215,215,179,161},
        reward_icon={255,255,234,209},challenge_name={255,255,249,235},
        reward_name={255,245,128,99},progress_text={255,255,249,232}
    }
    local function decorate(w)
        -- Feather the edges with the same mask used under the team HUD.
        -- No opaque rect, extra badge, lily pattern or hard corner trims.
        w.content.background_id="numeric_ui_brush_stroke"
        local styles=table.shallow_copy(w.style)
        w.style=styles
        for k,color in pairs(tints) do
            local original=styles[k]
            if original then
                local s=table.shallow_copy(original)
                styles[k]=s
                s[s.text_color and "text_color" or "color"]={unpack(color)}
                if k=="background_lilies" then
                    s.texture_size={310,105}
                    s.offset={-23,-15,0}
                elseif k=="reward_icon" then
                    s.texture_size={46,46}
                    s.offset={-17,7,50}
                elseif k=="progress_text" then
                    s.offset={original.offset[1],8,51}
                    s.font_size=16
                end
            end
        end
    end
    local defs
    mod:hook_safe("ChallengeTrackerUI","_refresh_challenge_data",function(view,data)
        local board=duties
        if not board or not board.active or not S.warband_active() then return end
        if not data or not data.widgets or not data.widget_by_challenge or not view._ui_renderer then return end
        defs=defs or local_require("scripts/ui/hud_ui/challenge_tracker_ui_definitions")
        if not defs or not defs.create_objective then return end
        local gui=defs.RETAINED_MODE_ENABLED and view._ui_renderer.gui_retained or view._ui_renderer.gui
        if not gui then return end
        for i=1,board.count do
            local q=board[i]
            local w=data.widget_by_challenge[q]
            if not w and q:get_status()==InGameChallengeStatus.InProgress then
                local index=#data.widgets+1
                w=defs.create_objective(q,gui,data.offset,index)
                decorate(w)
                if S.track_duty_language then S.track_duty_language(w,view) end
                data.widgets[index],data.widget_by_challenge[q]=w,w
                view:_play_animation_queued("on_enter",w)
                view:_set_widget_dirty(w)
            elseif w then
                -- A horde can finish several kills during a single animation.
                -- Only one pending progress tween is needed for the latest count.
                local queue=view._animation_queue and view._animation_queue[w]
                if queue then
                    for j=#queue,2,-1 do
                        if queue[j].name=="on_progress" and queue[j-1].name=="on_progress" then table.remove(queue,j) end
                    end
                end
            end
        end
    end)
    local function owner_record(u)
        local r=owners[u]
        if not r then
            local p=Managers.player:owner(u)
            r={peer=p and p:network_id()}
            owners[u]=r
        end
        return r
    end
    remove_visual=function(u)
        restore_passage(u)
        local v=visuals[u]
        local ext=live(u) and ScriptUnit.has_extension(u,"outline_system")
        if v and v.dye and S.dye_cloth then S.dye_cloth(u,v,v.breed,true) end
        if v and ext and ext==v.edge_ext and v.outline then ext:remove_outline(v.outline) end
        visuals[u]=nil
    end
    local function effect(world,name,pos,rotation,duration)
        local id=World.create_particles(world,name,pos,rotation or Quaternion.identity())
        if id then particles[#particles+1]={world=world,id=id,stop=now()+duration} end
    end
    local function display(u,breed,serial,smoke,peer,own)
        local v=visuals[u]
        if v and v.serial~=serial then remove_visual(u);v=nil end
        allow_passage(u)
        if v and v.outline then return true end
        local side=Managers.state.side.side_by_unit[u]
        v=v or {serial=serial,breed=breed,side=side and side.side_id,dye_peer=peer,dye_local=own}
        visuals[u]=v
        if S.dye_cloth then S.dye_cloth(u,v,breed) end
        local ext=ScriptUnit.has_extension(u,"outline_system")
        if not ext then return false end
        local settings=table.shallow_copy(OutlineSettings.templates.necromancer_command)
        settings.outline_color=S.guard_edge and S.guard_edge(v) or OutlineSettings.colors.ally
        settings.priority=22
        v.edge_ext,v.outline=ext,ext:add_outline(settings)
        if smoke and fx_loaded then
            local world=Managers.world:world("level_world")
            local pos=Unit.world_position(u,0)
            -- One wave per summon, including rescue. Never replay on roster sync.
            if Application.can_get("particles","fx/chr_kruber_shockwave") then
                effect(world,"fx/chr_kruber_shockwave",pos+Vector3.up()*.28,nil,1.5)
            end
            if Application.can_get("particles","fx/wpnfx_smoke_grenade_impact") then
                effect(world,"fx/wpnfx_smoke_grenade_impact",pos+Vector3.up()*.12,nil,1.25)
            end
        end
        return true
    end
    function S.refresh_guard_dye()
        -- Only the live host roster or its validated replica. A hostile unit
        -- of the same breed must never be discovered by a breed-wide scan.
        if not next(visuals) or not S.warband_active() then return end
        local sides=Managers.state.side and Managers.state.side.side_by_unit
        for u,v in pairs(visuals) do
            local side=sides and live(u) and sides[u]
            local breed=side and Unit.get_data(u,"breed")
            if breed and breed.name==v.breed and side.side_id==v.side and HEALTH_ALIVE[u] then
                S.dye_cloth(u,v,v.breed)
                local ext=ScriptUnit.has_extension(u,"outline_system")
                if v.outline and ext and ext==v.edge_ext and ext.update_outline then
                    ext:update_outline({outline_color=S.guard_edge(v)},v.outline)
                end
            end
        end
    end
    local function visual_msg(sender,id,breed,serial,side_id,smoke,peer)
        if host() or not session() or sender~=host_peer() or type(id)~="number" or type(serial)~="number" or not kinds[breed] then return end
        local old=pending[id]
        if not old or old.serial<serial then
            pending[id]={breed=breed,serial=serial,side=side_id,smoke=smoke,at=now(),peer=type(peer)=="string" and peer or nil}
        elseif old.serial==serial then old.smoke=old.smoke or smoke end
    end
    mod:network_register("skarrik_ally_r7",visual_msg)
    local function announce(u,r,peer,smoke)
        local id=game_id(u)
        if id then mod:network_send("skarrik_ally_r7",peer,id,r.breed,r.serial,r.side.side_id,smoke,r.paint_peer or false) end
    end
    mod:network_register("skarrik_roster_r7",function(sender,orders_only,nonce,level,protocol,request,paint)
        if not sender or not host() or not S.warband_active() then return end
        if S.sync_orders then S.sync_orders(sender) end
        if orders_only==true or not director then return end
        if protocol==97 then
            subscribe(sender,nonce,level)
            if S.accept_dyes then S.accept_dyes(sender,nonce,request,paint) end
        end
        for u,r in pairs(pets) do if live(u) and HEALTH_ALIVE[u] then announce(u,r,sender,false) end end
    end)
    local function cancel_queued(r)
        local id=r.queue
        r.queue=nil
        if r.wave and r.wave.pending==r then r.wave.pending=nil end
        r.wave=nil
        if not id or not director then return end
        local queue,first,count=director.spawn_queue,director.first_spawn_index,director.spawn_queue_size
        if not queue or not first or not count then return end
        for i=first,first+count-1 do
            local item=queue[i]
            if item and item[10]==id and item[7]==r.options then
                director:remove_queued_unit(id)
                return
            end
        end
    end
    local function retire(r,expired)
        jobs[r]=nil
        if r.queue then cancel_queued(r) end
        if r.unit then
            local u=r.unit
            pets[u]=nil;remove_visual(u)
            if live(u) and HEALTH_ALIVE[u] and BLACKBOARDS[u] and not BLACKBOARDS[u].about_to_be_destroyed then
                if expired and BLACKBOARDS[u]==r.board and r.board.unique_id==r.generation then
                    -- Use the normal replicated AI death, with no hero killer,
                    -- loot, trophy or scripted deletion of the resulting corpse.
                    AiUtils.kill_unit(u,u,"torso","kinetic",Vector3.up(),"suicide")
                elseif not expired and BLACKBOARDS[u]==r.board and r.board.unique_id==r.generation then
                    director:destroy_unit(u,BLACKBOARDS[u],"skarrik_retinue")
                end
            end
            S.detach_warband_unit(u)
        end
    end
    local function positioned(u)
        local state=owners[u]
        local loc=ScriptUnit.has_extension(u,"locomotion_system")
        local air=loc and loc.is_on_ground and not loc:is_on_ground()
        local pos=not air and S.snap_warband(Unit.world_position(u,0))
        if pos then
            if state then state.last_ground=Vector3Box(pos) end
            return pos
        end
        if state and state.last_ground then return state.last_ground:unbox() end
    end
    local valid_wave
    local function finish_wave(r,w)
        if w.pending then retire(w.pending) end
        if w.rescue then
            if r.rescues and r.rescues[1]==w then table.remove(r.rescues,1) end
        elseif r.muster==w then
            r.muster=nil
            dirty=true
        end
    end
    local function retry(r,w,t)
        jobs[r],r.wave=nil,nil
        if w.pending~=r then return end
        w.pending=nil
        w.failures=(w.failures or 0)+1
        if w.failures>=3 then
            -- Broken AI setup must not create and discard units every frame.
            finish_wave(r.command,w)
        else
            w.next_try=t+.25*w.failures
        end
    end
    local function discard_rejected()
        for u,item in pairs(rejected) do
            rejected[u]=nil
            local b=live(u) and BLACKBOARDS[u]
            if b and b==item.board and b.unique_id==item.generation and not pets[u]
                and HEALTH_ALIVE[u] and not b.about_to_be_destroyed
                and (not b.optional_spawn_data or b.optional_spawn_data==item.options) then
                director:destroy_unit(u,b,"skarrik_cancelled")
            end
        end
    end
    local function spawn(u,side,origin,breed,i,expires,wave)
        local angle=(i-1)*2*math.pi/wave.count
        local radius=wave.count>=8 and 2.2 or 1.8
        local offset=Vector3(math.cos(angle)*radius,math.sin(angle)*radius,0)
        local point=S.guard_point(origin,offset) or origin
        sequence=sequence+1
        local r={owner=u,side=side,origin=Vector3Box(origin),offset=Vector3Box(offset),
            command=owners[u],breed=breed,expires=expires,serial=sequence}
        local d=director
        jobs[r]=true
        r.wave,wave.pending=wave,r
        local session_rejects=rejected
        local options={side_id=side.side_id,skarrik_retinue=true,ignore_breed_limits=true,ignore_event_counter=true,far_off_despawn_immunity=true}
        r.options=options
        options.spawned_func=function(unit,actual)
            r.queue,r.options=nil,nil
            if director~=d or session_rejects~=rejected or not host() or not S.warband_active() then return end
            local b=live(unit) and BLACKBOARDS[unit]
            local t=now()
            if r.unit then return end
            local own=b and not pets[unit] and (not b.optional_spawn_data or b.optional_spawn_data==options)
            if own and jobs[r] and wave.pending==r and owners[u]==r.command and actual and actual.name==breed
                and HEALTH_ALIVE[unit] and not b.about_to_be_destroyed and t>=wave.at and t-wave.at<wave_limit and valid_wave(u,wave) then
                r.unit,r.board,r.generation=unit,b,b.unique_id
                r.elite=S.has_talent(u,5,3)
                if S.attach_warband_unit(unit,r) then pets[unit]=r end
            end
            if pets[unit]~=r then
                if own then rejected[unit]={board=b,generation=b.unique_id,options=options} end
                retry(r,wave,t)
                return
            end
            wave.pending,r.wave=nil,nil
            wave.index,wave.failures=i,0
            if i==wave.count then finish_wave(r.command,wave) end
            next_dispatch=t+.085
            -- Each guard gets its full lifetime after a successful spawn.
            -- A rescue may be interleaved with an order for the same breed.
            r.expires=t+(wave.rescue and 20 or 25)
            local first=not wave.announced
            if first then
                wave.announced=true
                if not wave.rescue then cds[wave.slot]=t;dirty=true end
            end
            -- Emit a single effect at the first successful spawn of each wave.
            -- An owner record can predate PlayerManager attaching the peer.
            -- Freeze the actual summoner on this guard, including rescue waves.
            local player=Managers.player:owner(u)
            r.paint_peer=player and not player.bot_player and player:network_id() or nil
            display(unit,breed,r.serial,first,r.paint_peer,player and player.local_player and not player.bot_player)
            announce(unit,r,"all",first)
        end
        options.despawned_func=function(unit)
            if pets[unit]==r and S.warband_active() then
                jobs[r]=nil;pets[unit]=nil;remove_visual(unit);S.detach_warband_unit(unit)
            end
        end
        local id=d:spawn_queued_unit(Breeds[breed],Vector3Box(point),QuaternionBox(Quaternion.identity()),"raw_spawner",nil,nil,options)
        if jobs[r] and not r.unit then
            if id then r.queue=id else retry(r,wave,now()) end
        end
    end
    local function guarded(u)
        for job in pairs(jobs) do if job.owner==u then return true end end
    end
    mod:network_register("skarrik_focus_ack_r8",function(sender,id,serial,ended)
        if host() or not session() or sender~=host_peer() or type(id)~="number" then return end
        -- An older host echoes only the target. Still require a local request.
        if serial==nil then
            for key,req in pairs(requests) do
                if req.id==id and key>(serial or 0) then serial=key end
            end
        end
        if type(serial)~="number" or serial%1~=0 or serial<1 or serial>token or serial<last_ack then return end
        local req=requests[serial]
        requests[serial]=nil
        if ended then
            if marked and marked.serial==serial then unmark() end
            return
        end
        if not req or req.id~=id or req.expires<=now() or Managers.state.unit_storage:unit(id)~=req.target then return end
        local p=Managers.player:local_player_safe(1)
        if not p or p.player_unit~=req.owner then return end
        last_ack=serial
        confirm_focus(req.owner,req.target,serial,req.expires)
    end)
    local function focus(u,target,serial)
        if not host() or not session() or not valid_target(u,target) or not BLACKBOARDS[target] then return end
        local r=owners[u]
        if not r then return end
        local t=now()
        if serial<=(r.command_seq or 0) or t<(r.next_command or 0) then return end
        if not guarded(u) then return end
        local pos=Unit.world_position(u,0)
        if Vector3.distance_squared(pos,Unit.world_position(target,0))>32*32 then return end
        if not S.warband_visible(pos+Vector3.up(),target) then return end
        r.focus_board,r.focus_id=BLACKBOARDS[target],BLACKBOARDS[target].unique_id
        r.focus=target;r.focus_until=t+focus_duration;r.command_seq=serial;r.next_command=t+.15
        for _,pet in pairs(pets) do
            if pet.owner==u then
                pet.next_scan=0
                if pet.strike and pet.strike~=target then
                    pet.strike,pet.chain=nil,nil
                    pet.ready=math.min(pet.ready,t+.10)
                end
            end
        end
        local p=Managers.player:owner(u)
        if p and p.local_player then confirm_focus(u,target,serial,r.focus_until)
        elseif p then
            r.ack_id=game_id(target)
            if r.ack_id then mod:network_send("skarrik_focus_ack_r8",p:network_id(),r.ack_id,serial) end
        end
    end
    mod:network_register("skarrik_focus_r8",function(sender,id,target_id,serial)
        if not host() or not session() or type(id)~="number" or type(target_id)~="number" or type(serial)~="number"
            or serial%1~=0 or serial<1 or serial>2147483647 then return end
        local units=Managers.state.unit_storage
        local u=units and units:unit(id)
        local player=live(u) and Managers.player:owner(u)
        if player and player:network_id()==sender then focus(u,units:unit(target_id),serial) end
    end)
    mod.skarrik_focus_guards=function()
        if not session() or not Managers.state.network or not Managers.state.network:game() then return end
        local p=Managers.player:local_player_safe(1)
        local u=p and p.player_unit
        if not career(u) or not p.viewport_name then return end
        local camera=Managers.state.camera
        if not camera or not camera:has_viewport(p.viewport_name) then return end
        local origin=camera:camera_position(p.viewport_name)
        local forward=Quaternion.forward(camera:camera_rotation(p.viewport_name))
        local world=Managers.world:world("level_world")
        local hits=PhysicsWorld.immediate_raycast(World.get_data(world,"physics_world"),origin,forward,30,"all","collision_filter","filter_player_ray_projectile")
        local nearest,nearest_d,wall=nil,math.huge,math.huge
        for _,hit in ipairs(hits or {}) do
            local actor,distance=hit[4],hit[2]
            local hit_unit=actor and Actor.unit(actor)
            if S.warband_obstacle(actor) then wall=math.min(wall,distance) end
            if live(hit_unit) and HEALTH_ALIVE[hit_unit] and Unit.get_data(hit_unit,"breed")
                and Managers.state.side:is_enemy(u,hit_unit) and distance<nearest_d then nearest,nearest_d=hit_unit,distance end
        end
        if not nearest or nearest_d>=wall then return end
        token=token+1
        if host() then focus(u,nearest,token)
        else
            local owner_id,target_id=game_id(u),game_id(nearest)
            local peer=host_peer()
            if peer and owner_id and target_id then
                requests[token]={owner=u,target=nearest,id=target_id,expires=now()+focus_duration}
                mod:network_send("skarrik_focus_r8",peer,owner_id,target_id,token)
            end
        end
    end
    local function available(u,allow_down)
        local status=career(u) and ScriptUnit.has_extension(u,"status_system")
        if not status or status:is_dead() or (status.is_ready_for_assisted_respawn and status:is_ready_for_assisted_respawn()) then return false end
        if allow_down and status:is_knocked_down() then return true end
        return HEALTH_ALIVE[u] and not status:is_knocked_down()
    end
    local function prefetch(u,t)
        if not director or not duties or not duties.active or t<next_load then return end
        local loader=director.enemy_package_loader
        if not loader then return end
        prepared=prepared or {}
        for i=0,duties.count do
            local name=i==0 and shield or squads[duties[i].id][1]
            if name and not prepared[name] and Breeds[name] then
                prepared[name]=true
                if not loader:is_breed_processed(name) then
                    loader:request_breed(name,true,"raw_spawner")
                    next_load=t+.25
                    return
                end
            end
        end
    end
    -- Only accepted orders can use the active cooldown. Learning Mobilisation
    -- during cooldown immediately moves its deadline, without a new order.
    function S.muster_on_order(u,key,number,t)
        if not host() or not session() or not available(u) then return end
        local side=Managers.state.side and Managers.state.side.side_by_unit[u]
        if not side or not side.enemy_broadphase_categories then return end
        refresh_board(t,side)
        local board=duties
        if not board or board.side~=side or not board.active then return end
        local r=owner_record(u)
        if r.key==key and number<=(r.number or 0) then return end
        r.key,r.number=key,number
        local id=game_id(u)
        local slot=player_slot(Managers.player:owner(u))
        local cd,n=unlocked(u)
        if not cd or not slot or not id or r.muster or (cds[slot] and t<cds[slot]+cd) then return end
        local wave={id=id,slot=slot,side=side,board=board,at=t,key=key,count=0,index=0,cd=cd}
        for i=1,n do
            local q=board[i]
            local kind=squads[q.id]
            if q.value>=q.limit and kind[1] and Breeds[kind[1]] then
                for j=1,kind[2] do
                    wave.count=wave.count+1
                    wave[wave.count]=kind[1]
                end
            end
        end
        if wave.count>0 then r.muster=wave;r.focus=nil;dirty=true end
    end
    -- Track transitions on the host, never raw health values. Keep an
    -- independent queue so a rescue cannot erase an already paid order.
    local function observe_down(ext,u,from_event)
        if not ext or not ext.is_knocked_down then return end
        local r=owner_record(u)
        local down=not not ext:is_knocked_down()
        local previous=r.down
        r.down=down
        if not down or previous or (previous==nil and not from_event) then return end
        if not available(u,true) or not map_info() or not Breeds[shield]
            or (ext.get_is_ledge_hanging and ext:get_is_ledge_hanging())
            or (ext.is_hanging_from_hook and ext:is_hanging_from_hook()) then return end
        local side=Managers.state.side and Managers.state.side.side_by_unit[u]
        local id=game_id(u)
        if not id or not side or not side.enemy_broadphase_categories then return end
        local waves=r.rescues or {}
        r.rescues=waves
        waves[#waves+1]={shield,shield,shield,id=id,side=side,rescue=true,at=now(),count=3,index=0}
    end
    mod:hook_safe("GenericStatusExtension","set_knocked_down",function(ext)
        local u=ext.unit
        if host() and career(u) and session() and ScriptUnit.has_extension(u,"status_system")==ext then
            observe_down(ext,u,true)
        end
    end)
    valid_wave=function(u,w)
        -- Once an order is accepted, an intervening knockdown must not truncate its squad.
        if not available(u,true) or world_key:unit(w.id)~=u or game_id(u)~=w.id
            or not Managers.state.side or Managers.state.side.side_by_unit[u]~=w.side then return false end
        if w.rescue then return map_info()~=nil end
        if w.board~=duties then return false end
        if S.resolve_order_peer then
            local unit,r=S.resolve_order_peer(u)
            if unit~=u or not r or r.key~=w.key then return false end
        end
        return true
    end
    -- Keep unloaded breeds out of the shared engine queue. A peer may
    -- finish loading the other reward (or rescue shields) much earlier.
    local function ready_index(w,t)
        local loader=director.enemy_package_loader
        local seen={}
        for i=w.index+1,w.count do
            local name=w[i]
            if not seen[name] and Breeds[name] then
                seen[name]=true
                if loader and not loader:is_breed_processed(name) then
                    if t>=next_load then
                        next_load=t+.5
                        loader:request_breed(name,true,"raw_spawner")
                    end
                elseif not loader or not loader.is_breed_loaded_on_all_peers or loader:is_breed_loaded_on_all_peers(name) then
                    return i
                end
            end
        end
    end
    local function dispatch(u,r,w,t)
        if t<w.at or t-w.at>=wave_limit or not valid_wave(u,w)
            or (not w.rescue and not w.announced and cds[w.slot] and t<cds[w.slot]+w.cd) then
            finish_wave(r,w)
            return
        end
        if w.pending then
            if t>=w.pending.expires then
                retire(w.pending)
                w.next_try=t+.25
            end
            return
        end
        if t<(w.next_try or 0) then return end
        local j=ready_index(w,t)
        local pos=j and S.warband_nav() and positioned(u)
        if not pos then w.next_try=t+.1;return end
        local i=w.index+1
        w[i],w[j]=w[j],w[i]
        next_dispatch=t+.085
        -- Reserve one slot per wave. Only a successful AI attach consumes it.
        spawn(u,w.side,pos,w[i],i,t+5,w)
        return true
    end
    function S.resolve_musters()
        if not host() or not director or not S.warband_active() then return end
        discard_rejected()
        local t=now()
        if t<next_dispatch then return end
        for u,r in pairs(owners) do
            local w=r.rescues and r.rescues[1]
            if w and dispatch(u,r,w,t) then return end
        end
        for u,r in pairs(owners) do
            if r.muster and dispatch(u,r,r.muster,t) then return end
        end
    end
    mod:hook_safe("GenericStatusExtension","update",function(ext,u,input,dt,context,t)
        if not host() or not career(u) or not session() then return end
        local r=owner_record(u)
        observe_down(ext,u,false)
        if t<(r.ground_check or 0) or ext:is_disabled() or not S.warband_nav() then return end
        r.ground_check=t+.25
        if not duties then refresh_board(t,Managers.state.side and Managers.state.side.side_by_unit[u]) end
        positioned(u)
        prefetch(u,t)
    end)
    mod.on_user_left=function(peer)
        if S.forget_dyes then S.forget_dyes(peer) end
        subscribers[peer]=nil
        if not director or not host() or not S.warband_active() then return end
        for u,r in pairs(owners) do
            if r.peer==peer then
                for job in pairs(jobs) do if job.owner==u then retire(job) end end
                owners[u]=nil
            end
        end
    end
    function S.warband_update(dt)
        if not session() or not Managers.state.unit_storage or not Managers.time or not Managers.player then return end
        if not Managers.state.network or not Managers.state.network:game() or not Managers.state.side then return end
        if not fx_loaded then
            for _,pkg in ipairs(packages) do Managers.package:load(pkg,"skarrik_retinue_fx",nil,false) end
            fx_loaded=true
        end
        local t=now()
        if t<next_update then return end
        next_update=t+.1
        local paint_due=S.dye_tick and S.dye_tick()
        if host() then
            if t>=next_check then
                next_check=t+.25
                refresh_board(t)
                if career(preload_owner) then prefetch(preload_owner,t) end
            end
            send_progress(t)
        end
        for i=#particles,1,-1 do
            local p=particles[i]
            if t>=p.stop then
                local worlds=Managers.world
                if worlds and worlds:has_world("level_world") and worlds:world("level_world")==p.world
                    and World.are_particles_playing(p.world,p.id) then
                    World.stop_spawning_particles(p.world,p.id)
                end
                table.remove(particles,i)
            end
        end
        for u,v in pairs(visuals) do
            local side=live(u) and Managers.state.side.side_by_unit[u]
            local breed=side and Unit.get_data(u,"breed")
            if not HEALTH_ALIVE[u] or not breed or breed.name~=v.breed or side.side_id~=v.side then
                remove_visual(u)
            else
                allow_passage(u)
            end
        end
        if host() then
            for r in pairs(jobs) do
                if r.unit and r.expires<=t then retire(r,true)
                elseif r.unit and (not live(r.unit) or not HEALTH_ALIVE[r.unit]) then retire(r)
                elseif not r.unit and not career(r.owner) then retire(r) end
            end
            for u,r in pairs(owners) do
                if r.focus and (t>=r.focus_until or not guarded(u) or not valid_target(u,r.focus)
                    or not r.focus_board or BLACKBOARDS[r.focus]~=r.focus_board or r.focus_board.unique_id~=r.focus_id) then r.focus=nil end
                if not r.focus then r.focus_board,r.focus_id=nil,nil end
                if r.ack_id and not r.focus then
                    if r.peer then mod:network_send("skarrik_focus_ack_r8",r.peer,r.ack_id,r.command_seq,true) end
                    r.ack_id=nil
                end
                if not career(u) then
                    local retained=false
                    for job in pairs(jobs) do if job.owner==u then retained=true;break end end
                    if not retained then owners[u]=nil end
                end
            end
        else
            local peer=host_peer()
            if peer then
                local probe=S.order_resync_due and S.order_resync_due(t)
                if t>=next_sync or paint_due then
                    local level=map_info()
                    local retry
                    if S.dye_roster then retry=S.dye_roster(peer,epoch,level)
                    elseif level then mod:network_send("skarrik_roster_r7",peer,false,epoch,level,97)
                    else mod:network_send("skarrik_roster_r7",peer) end
                    next_sync=t+((retry or level and received<0) and 2 or 8)
                elseif probe then
                    -- Optional flag keeps regular guard sync on its 8s cadence.
                    mod:network_send("skarrik_roster_r7",peer,true)
                end
            end
            for id,msg in pairs(pending) do
                local u=Managers.state.unit_storage:unit(id)
                local side=live(u) and Managers.state.side.side_by_unit[u]
                local breed=side and Unit.get_data(u,"breed")
                local v=u and visuals[u]
                if t-msg.at>6 or (v and v.serial>msg.serial) then pending[id]=nil
                elseif side and side.side_id==msg.side and breed and breed.name==msg.breed then
                    if display(u,msg.breed,msg.serial,msg.smoke and t-msg.at<2,msg.peer) then pending[id]=nil end
                end
            end
        end
        for key,req in pairs(requests) do if key<=last_ack or t>=req.expires then requests[key]=nil end end
        if marked then
            local r=owners[marked.owner]
            if t>=marked.expires or not valid_target(marked.owner,marked.target)
                or host() and (not r or r.focus~=marked.target)
                or ScriptUnit.has_extension(marked.target,"outline_system")~=marked.ext then unmark() end
        end
    end
end
