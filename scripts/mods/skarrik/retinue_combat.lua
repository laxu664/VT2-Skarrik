return function(mod,S)
    local manager,listener
    local function weak_keys() return setmetatable({},{__mode="k"}) end
    local credited=weak_keys()
    local function is_warlord(unit)
        local ext=unit and Unit.alive(unit) and ScriptUnit.has_extension(unit,"career_system")
        return ext and ext:career_name()==S.name
    end
    local function is_server() return Managers.player and Managers.player.is_server end
    local function connected()
        return not S.skill_exiting and Managers.state and Managers.state.unit_storage and S.C and S.C.play_session()
    end

    local function team_kill(_,blow,breed,attacker_breed,killer,victim)
        if not is_server() or not connected() or not blow or not victim or not killer or not breed or credited[victim] then return end
        if breed.is_hero or breed.is_player or breed.race=="critter" or breed.race=="dummy"
            or breed.name=="skaven_dummy_clan_rat" or breed.name=="skaven_dummy_slave" then return end
        local sides=Managers.state.side
        local side=sides and sides.side_by_unit[killer]
        if not side or not side.PLAYER_AND_BOT_UNITS or not sides:is_enemy(killer,victim) then return end
        credited[victim]=true
        if S.duty_kill then S.duty_kill(side,breed,killer) end
        -- Classify once, even when a lord also has the elite or special flag.
        local ranked=not (breed.boss or breed.lord) and (breed.elite or breed.special)
        local points=(breed.boss or breed.lord) and 80 or breed.special and 25 or breed.elite and 15 or 2
        for _,unit in ipairs(side.PLAYER_AND_BOT_UNITS) do
            local status=is_warlord(unit) and ScriptUnit.has_extension(unit,"status_system")
            if status and not status:is_dead() then
                local personal=ranked and unit==killer
                local weapon=personal and blow[DamageDataIndex.DAMAGE_SOURCE_NAME]
                local extra=(weapon=="skarrik_halberd" or weapon=="skarrik_blades") and S.has_talent(unit,5,2)
                S.award_trophy(unit,points,extra)
                if personal and S.has_talent(unit,3,3) then S.extend_order(unit) end
            end
        end
    end
    function S.watch_team_kills()
        local current=Managers.state and Managers.state.event
        if current==manager then return end
        if manager and listener then
            manager:unregister("on_killed",listener)
            manager:unregister("ai_unit_spawned",listener)
        end
        manager=current
        credited=weak_keys()
        if current then
            listener={killed=team_kill,spawned=function(_,unit) credited[unit]=nil end}
            current:register(listener,"on_killed","killed")
            current:register(listener,"ai_unit_spawned","spawned")
        end
    end
    S.spin_cooldown=8
    S.spin_radius=4.25
    S.spin_duration=1.30
    -- Clockwise travel from behind the wielder. The stock weapon crosses the
    -- front at frame 19/60. Ease its low follow-through into a wider finish.
    local cut={{.13,0},{.20,30},{.27,88},{.32,151},{.35,180},{.40,216},
        {.48,254},{.60,298},{.72,340},{.82,360}}
    function S.spin_arc(age)
        if age<=cut[1][1] then return 0 end
        for i=2,#cut do
            local k=cut[i]
            if age<=k[1] then
                local prev=cut[i-1]
                return math.rad(prev[2]+(k[2]-prev[2])*(age-prev[1])/(k[1]-prev[1]))
            end
        end
        return 2*math.pi
    end
    local slots={skarrik_halberd=true,skarrik_blades=true}
    -- One queued input per unit. Only an accepted sweep owns hit state.
    local pending,waiting,requests=weak_keys(),weak_keys(),weak_keys()
    local grace=.20
    -- A VMF send does not report whether the peer dictionary exists.
    -- requests blocks another press, only an acknowledged cast spends cooldown.
    local late=weak_keys()
    local status_token="status" -- never a weapon, ignored by pre-r112 hosts
    local seq=0
    local function valid_int(n,limit)
        return type(n)=="number" and n>=0 and n<=limit and n%1==0
    end
    local function able(unit)
        local status=ScriptUnit.has_extension(unit,"status_system")
        return status and not status:is_dead() and not status:is_disabled()
            and not (status.is_knocked_down and status:is_knocked_down())
    end
    local function matches(inv,id)
        local slot=inv and inv:get_wielded_slot_name()
        if not slots[id] or (slot~="slot_melee" and slot~="slot_ranged") then return false end
        local weapon=inv:get_wielded_slot_item_template()
        return weapon and weapon.name==id
    end
    local function equipped(unit,id)
        return slots[id] and able(unit) and matches(ScriptUnit.has_extension(unit,"inventory_system"),id)
    end
    local function available(unit,r,id,t)
        return t>=(r.spin_ready or -math.huge) and not pending[unit] and not waiting[unit]
            and not requests[unit] and equipped(unit,id)
    end
    function S.can_spin(unit,id)
        if not unit or not S.owns_combat(unit) then return false end
        local u,r=S.resolve_order_peer(unit)
        return u and available(u,r,id,Managers.time:time("game")) or false
    end
    -- Lock only the angular origin. Aiming during the turn must not cut a
    -- hole in the circle. The centre continues to move with the player.
    function S.spin_heading(unit)
        local f=Quaternion.forward(Unit.world_rotation(unit,0))
        return math.atan2(f.y,f.x)
    end
    local function reserve(unit,r,id,t,peer,kill_serial)
        r.spin_ready=t+S.spin_cooldown
        pending[unit]={record=r,key=r.key,peer=peer,kill_serial=kill_serial,weapon=id,start=t,facing=S.spin_heading(unit),seen={},last=0,first=true}
    end
    -- VMF indexes recipients by peer ID. Keep the same host for the request,
    -- its optional legacy retry and the corresponding acknowledgement.
    local function spin_host()
        local m=Managers.mechanism
        return m and m:server_peer_id()
    end
    -- This is the feedback path used by ActionSweep on a melee kill.
    -- Spin uses server_apply_hit directly, so it never ran _play_character_impact.
    local receipts=weak_keys()
    local function kill_sound(unit,weapon)
        local sound=ScriptUnit.has_extension(unit,"sound_effect_system")
        if sound and sound.melee_kill then sound:melee_kill() end
        local fp=ScriptUnit.has_extension(unit,"first_person_system")
        if fp and fp.play_sound_event then
            fp:play_sound_event(weapon=="skarrik_halberd" and "axe_2h_hit" or "slashing_hit")
        end
    end
    local function confirm_kill(unit,job)
        if job.peer then
            -- A pre-r103 client never asks for this extra owner-only cue.
            if job.kill_serial then
                mod:network_send("skarrik_spin_kill_r103",job.peer,job.record.id,job.key,job.kill_serial)
            end
        else
            kill_sound(unit,job.weapon)
        end
    end
    mod:network_register("skarrik_spin_kill_r103",function(sender,id,key,serial)
        if is_server() or not sender or sender~=spin_host() or not valid_int(id,65535)
            or not valid_int(key,2147483647) or not valid_int(serial,2147483647) then return end
        local unit,r,p=S.resolve_order_peer(nil,id)
        local j=unit and receipts[unit]
        if not j or not p.local_player or p.bot_player or j.record~=r or j.peer~=sender
            or r.key~=key or j.key~=key or j.serial~=serial then return end
        receipts[unit]=nil
        local age=Managers.time:time("game")-j.accepted
        if age>=0 and age<=S.spin_duration and able(unit) then kill_sound(unit,j.weapon) end
    end)
    local function send_request(j)
        local r=j.record
        seq=seq+1
        j.serial,j.retry_at,j.probe_at,j.probes=seq,nil,j.start+.55,0
        mod:network_send("skarrik_spin_r57",j.peer,r.id,r.key,seq,j.weapon,1)
    end
    -- Local arms can start moving on the press. Keep the full motion, audio
    -- and replication behind the host's positive ACK.
    function S.spin_in_progress(unit)
        return pending[unit] or waiting[unit] or requests[unit]
    end
    function S.spin_windup(unit)
        local j=requests[unit]
        -- Stop holding the hands back on silence, but still accept an
        -- in-flight confirmation within the original action window.
        if j and not j.cancelled and not S.skill_exiting and
            (j.confirmed or Managers.time:time("game")-j.start<=.80) then return j end
    end
    function S.request_spin(unit,id)
        if not unit or not S.owns_combat(unit) then return false end
        local u,r=S.resolve_order_peer(unit)
        local t=Managers.time:time("game")
        if not u or not available(u,r,id,t) then return false end
        if is_server() then
            reserve(u,r,id,t)
            return true
        end
        local peer=spin_host()
        if not peer then return false end
        local j={record=r,key=r.key,peer=peer,weapon=id,start=t,spin=true,preparing=true,
            dual=id=="skarrik_blades",rate=1/S.spin_duration}
        late[u],requests[u]=nil,j
        send_request(j)
        return true,true
    end
    local function reply(peer,r,serial,ok,t)
        local left=math.clamp((r.spin_ready or t)-t,0,S.spin_cooldown)
        -- An appended flag tells a new client the host already waited. Older
        -- clients read the same six fields and ignore the extra argument.
        mod:network_send("skarrik_spin_ack_r57",peer,r.id,r.key,serial,ok and 1 or 0,left,1)
    end
    local function try_remote(u,r,j,t)
        if t<j.at or t>j.at+grace or pending[u] or not able(u) then return false end
        local ready=r.spin_ready or -math.huge
        if ready>j.at+grace then return false end
        local inv=ScriptUnit.has_extension(u,"inventory_system")
        if not inv then return false end
        local slot=inv:get_wielded_slot_name()
        if slot and slot~="slot_melee" and slot~="slot_ranged" and slot~="slot_career_skill_weapon" then return false end
        -- The native husk equip RPC and VMF input can land in either order.
        -- Never commit a different weapon or round down the actual cooldown.
        if t<ready or not matches(inv,j.weapon) then return nil end
        reserve(u,r,j.weapon,t,j.peer,j.kill_serial)
        r.spin_grant,r.spin_grant_key=j.serial,r.key
        return true
    end
    mod:network_register("skarrik_spin_r57",function(sender,id,key,serial,weapon,kill_audio)
        if not is_server() or not valid_int(id,65535) or not valid_int(key,2147483647)
            or not valid_int(serial,2147483647) or serial<1 or (not slots[weapon] and weapon~=status_token) then return end
        local u,r,p=S.resolve_order_peer(nil,id)
        if not u or p.local_player or p.bot_player or p:network_id()~=sender then return end
        local t=Managers.time:time("game")
        local seen=r.spin_seen or 0
        if key==0 and seen>0 and serial>seen then
            -- The first cast may have reached us while every reply was lost.
            -- Supply the current identity and CD, never fire an unkeyed recast.
            reply(sender,r,serial,false,t)
            return
        end
        if weapon==status_token then
            -- Reconcile this input only. Never hit, equip or queue a sweep on
            -- a probe. If the probe overtook the request, close its serial
            -- before replying so that the delayed request cannot fire later.
            if serial<seen or (key~=r.key and (key~=0 or (seen~=0 and serial~=seen))) then return end
            if waiting[u] and waiting[u].serial==serial then return end
            if serial>seen then r.spin_seen=serial end
            reply(sender,r,serial,r.spin_grant==serial and r.spin_grant_key==r.key,t)
            return
        end
        if (key~=r.key and (key~=0 or r.spin_seen)) or serial<=seen then return end
        r.spin_seen=serial
        if waiting[u] then reply(sender,r,serial,false,t);return end
        local j={record=r,key=r.key,peer=sender,serial=serial,weapon=weapon,at=t,kill_serial=kill_audio==1 and serial or nil}
        local ok=try_remote(u,r,j,t)
        if ok==nil then waiting[u]=j else reply(sender,r,serial,ok,t) end
    end)
    local function resolve_waiting(t)
        for unit,j in pairs(waiting) do
            local u,r,p=S.resolve_order_peer(unit)
            if not u or r~=j.record or r.key~=j.key or p.local_player or p.bot_player or p:network_id()~=j.peer then
                waiting[unit]=nil
            else
                local ok=try_remote(u,r,j,t)
                if ok~=nil then
                    waiting[unit]=nil
                    reply(j.peer,r,j.serial,ok,t)
                end
            end
        end
    end
    mod:network_register("skarrik_spin_ack_r57",function(sender,id,key,serial,ok,left,buffered)
        if is_server() or not sender or sender~=spin_host()
            or not valid_int(id,65535) or not valid_int(key,2147483647) or key<1
            or not valid_int(serial,2147483647) or not valid_int(ok,1)
            or type(left)~="number" or not (left>=0 and left<=S.spin_cooldown) then return end
        local u,r,p=S.resolve_order_peer(nil,id)
        local j=u and (requests[u] or late[u])
        if not j or sender~=j.peer or r~=j.record or not p.local_player or j.serial~=serial or j.retry_at or j.confirmed
            or (r.key~=0 and r.key~=key) or (j.key~=0 and j.key~=key) then return end
        local t=Managers.time:time("game")
        if t<j.start or t-j.start>=S.spin_cooldown then return end
        local expired=late[u]==j or t-j.start>=S.spin_duration
        late[u]=nil
        if r.key==0 then r.key=key end
        j.key=key
        if ok==0 then
            -- r63 hosts reject immediately. Retry once with a fresh serial
            -- only after an explicit near-boundary rejection, never on silence.
            if buffered==nil and not expired and not j.retried and not j.cancelled and left<=grace
                and t-j.start+math.max(.06,left+.01)<=.35 and equipped(u,j.weapon) then
                j.retried,j.retry_at=true,t+math.max(.06,left+.01)
                return
            end
            r.spin_ready=t+left
            requests[u]=nil
        else
            -- Keep the ordinary recast boundary measured from the original
            -- input. A status reply may already include a smaller remainder.
            r.spin_ready=math.min(j.start+S.spin_cooldown,t+left)
            if expired then requests[u]=nil;return end
            j.confirmed=true
            if not j.cancelled then
                j.accepted=t
                receipts[u]=j
            end
        end
    end)
    local function resolve_requests(t)
        for unit,j in pairs(requests) do
            local u,r,p=S.resolve_order_peer(unit)
            if not u or r~=j.record or not p.local_player or j.peer~=spin_host() or (j.key~=0 and j.key~=r.key)
                or t<j.start then
                requests[unit]=nil
            elseif t-j.start>=S.spin_duration then
                -- Never replay an expired motion. A delayed reply can still
                -- reconcile cooldown until another manual input supersedes it.
                if not j.confirmed then late[unit]=j end
                requests[unit]=nil
            else
                if not equipped(u,j.weapon) then j.cancelled=true;receipts[unit]=nil end
                if j.confirmed then
                    if not j.cancelled and S.play_motion then
                        S.play_motion(u,j.dual and "spin_blades" or "spin_halberd",j.rate)
                    end
                    requests[unit]=nil
                elseif j.retry_at and t>=j.retry_at then
                    if j.cancelled or t-j.start>.40 then
                        requests[unit]=nil
                        r.spin_ready=t
                    else
                        send_request(j)
                    end
                elseif not j.retry_at and j.probe_at and t>=j.probe_at then
                    j.probes=j.probes+1
                    j.probe_at=j.probes<2 and t+.45 or nil
                    mod:network_send("skarrik_spin_r57",j.peer,r.id,r.key,j.serial,status_token,0)
                end
            end
        end
    end
    -- A normal polearm impact is below the monster threshold. A private
    -- copy keeps the original profile name for damage and replication while
    -- identifying only the host's V hit inside native stagger resolution.
    local original,boss_profile
    local function spin_profile(profile,breed)
        if not (breed.boss or breed.lord or breed.boss_staggers) or breed.race=="dummy"
            or (breed.name and breed.name:find("_dummy_",1,true)) then return profile end
        if original~=profile then
            original,boss_profile=profile,table.shallow_copy(profile)
        end
        return boss_profile
    end
    local spin_owner,spin_victim,spin_contact
    -- A V sweep and a normal H2 share the exact same profile. Scope the
    -- exclusion to this synchronous hit, including nested calls and errors.
    local function apply_spin_hit(t,unit,target,hit,dir,weapon,power,contact,first)
        local owner,victim,previous=spin_owner,spin_victim,spin_contact
        spin_owner,spin_victim,spin_contact=unit,target,contact
        local ok,err=pcall(DamageUtils.server_apply_hit,t,unit,target,"torso",hit,dir,nil,weapon,power,contact,
            1,1,false,true,true,false,false,nil,first,nil,unit)
        spin_owner,spin_victim,spin_contact=owner,victim,previous
        if not ok then error(err,0) end
    end

    -- Only scale the native impact range, before armour-specific resistance,
    -- action immunities and threshold tests. Neither damage nor cleave uses it.
    local impact_source,point_impact,sweep_impact
    local function scaled_impact(output,factor)
        local copy=table.shallow_copy(output)
        for armor,row in pairs(output) do
            if type(row)=="table" and row.max and row.min then
                local scaled=table.shallow_copy(row)
                scaled.max=row.min+(row.max-row.min)*factor
                copy[armor]=scaled
            end
        end
        return copy
    end
    local function heavy_impact(output,profile)
        local point=profile==rawget(DamageProfileTemplates,"heavy_slashing_smiter_stab_polearm")
        if not point and profile~=rawget(DamageProfileTemplates,"heavy_slashing_linesman_polearm") then return output end
        if impact_source~=output then
            point_impact=scaled_impact(output,1.60)
            sweep_impact=scaled_impact(output,1.50)
            impact_source=output
        end
        return point and point_impact or sweep_impact
    end
    mod:hook("DamageUtils","calculate_stagger_player",function(next,...)
        local output,target,attacker,_,power,_,_,profile,_,blocked,source=...
        if not boss_profile or profile~=boss_profile then
            if source=="skarrik_halberd" and profile and profile.charge_value=="heavy_attack"
                and not (spin_owner==attacker and spin_victim==target and spin_contact==profile)
                and not blocked and power and power>0 and is_server() and is_warlord(attacker)
                and Managers.state.side and Managers.state.side:is_enemy(attacker,target) then
                return next(heavy_impact(output,profile),select(2,...))
            end
            return next(...)
        end
        if not slots[source] or not is_server() or blocked or not power or power<=0 then return next(...) end
        local kind,duration,distance,value,strength=next(...)
        local bb=BLACKBOARDS[target]
        local buff=bb and ScriptUnit.has_extension(target,"buff_system")
        if not bb or bb.override_stagger or bb.anim_cb_stagger_immune or bb.is_player or bb.invulnerable
            or (bb.stagger_immune_time and Managers.time:time("game")<bb.stagger_immune_time)
            or (buff and buff:has_buff_perk("invulnerable")) then
            return 0,0,0,0,0
        end
        -- STAGGER_TYPES.explosion = 6. DamageUtils.stagger_ai still applies
        -- action/phase immunity and procs once. Never issue a second hit.
        if kind==6 then return kind,math.max(1,duration or 0),distance,value,strength end
        return 6,1,.8,2,strength or 0
    end)
    local function sweep(unit,r,job,t,arc)
        local state=Managers.state
        local sides=state.side
        local side=sides and sides.side_by_unit[unit]
        local ai=state.entity and state.entity:system("ai_system")
        if not ai or not ai.broadphase or not ai.group_blackboard or not ai.group_blackboard.broadphase
            or not side or not side.enemy_broadphase_categories then return end
        local attack=Weapons.skarrik_halberd.actions.action_one.heavy_attack_left
        local profile=DamageProfileTemplates[attack.damage_profile]
        if not profile then return end
        local power=r.ext:get_career_power_level()
        local center=Unit.world_position(unit,0)
        local origin=center+Vector3.up()
        local targets,seen={},job.seen
        local weapon=job.weapon
        local low,high=job.last,arc
        -- Sweep the complete interval, including skipped frames, with a small
        -- edge margin. Each test uses the current mobile centre and line of sight.
        local function crossed(delta)
            if delta.x*delta.x+delta.y*delta.y<.04 then return true end
            local theta=(job.facing+math.pi-math.atan2(delta.y,delta.x))%(2*math.pi)
            return theta>=low-.09 and theta<=high+.09
        end
        local radius=S.spin_radius
        local count=AiUtils.broadphase_query(center,radius,targets,side.enemy_broadphase_categories)
        for i=1,count do
            local target=targets[i]
            local bb=target and target~=unit and not seen[target] and HEALTH_ALIVE[target] and BLACKBOARDS[target]
            local breed=bb and bb.breed
            if breed and not breed.is_hero and not breed.is_player and breed.race~="critter"
                and Unit.alive(target) and sides:is_enemy(unit,target) then
                local a,b,c=Script.temp_count()
                local pos=Unit.world_position(target,0)
                local delta=pos-center
                if Vector3.length_squared(delta)<=radius*radius and crossed(delta) and S.warband_visible(origin,target) then
                    seen[target]=true
                    local flat=Vector3.flat(delta)
                    local dir=Vector3.length_squared(flat)>.001 and Vector3.normalize(flat) or Vector3.forward()
                    local hit=Unit.has_node(target,"j_spine") and Unit.world_position(target,Unit.node(target,"j_spine"))
                        or pos+Vector3.up()*.8
                    -- Single first-contact heavy sweep, including melee procs.
                    local contact=spin_profile(profile,breed)
                    local first=job.first
                    job.first=false
                    apply_spin_hit(t,unit,target,hit,dir,weapon,power,contact,first)
                    -- DeathSystem sets HEALTH_ALIVE to nil synchronously, before
                    -- queued death reactions. Never tag a later bleed or assist.
                    if not job.kill_cued and not HEALTH_ALIVE[target] and breed.race~="dummy"
                        and not (breed.name and breed.name:find("_dummy_",1,true))
                        and Unit.alive(unit) and Managers.state==state and connected() then
                        job.kill_cued=true
                        -- Audio failure must not interrupt the remaining sweep.
                        local ok,err=pcall(confirm_kill,unit,job)
                        if not ok then mod:info("Skarrik spin cue skipped: %s",tostring(err)) end
                    end
                    -- One networked contact per cast, even against a packed horde.
                    -- Use the live wielder as source: the victim can die in apply_hit.
                    if first and NetworkLookup.sound_events and rawget(NetworkLookup.sound_events,"Play_generic_pushed_impact_large")
                        and Unit.alive(unit) and Managers.state==state and connected() then
                        local audio=state.entity:system("audio_system")
                        if audio then audio:play_audio_unit_event("Play_generic_pushed_impact_large",unit) end
                    end
                end
                Script.set_temp_count(a,b,c)
            end
        end
    end
    function S.reset_spins()
        if S.clear_queued_spin_poses then S.clear_queued_spin_poses() end
        pending,waiting,requests,receipts,late=weak_keys(),weak_keys(),weak_keys(),weak_keys(),weak_keys()
    end
    function S.resolve_spins()
        if not next(pending) and not next(waiting) and not next(requests) then return end
        if not connected() then S.reset_spins();return end
        local t=Managers.time:time("game")
        if not is_server() then resolve_requests(t);return end
        resolve_waiting(t)
        for unit,job in pairs(pending) do
            local u,r,p=S.resolve_order_peer(unit)
            local age=t-job.start
            if age<0 or age>=S.spin_duration or not u or r~=job.record or r.key~=job.key
                or job.peer and (p.local_player or p.bot_player or p:network_id()~=job.peer)
                or not equipped(u,job.weapon) then
                pending[unit]=nil
            else
                local arc=S.spin_arc(age)
                -- Bound broadphase work even on high-refresh hosts.
                if arc>job.last and (arc>=2*math.pi or not job.next_tick or t>=job.next_tick) then
                    sweep(u,r,job,t,arc)
                    job.last,job.next_tick=arc,t+1/60
                    if arc>=2*math.pi then pending[unit]=nil end
                end
            end
        end
    end
end
