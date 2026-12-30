return function(mod,S)
    -- Keep all changes per instance. Hostile counterparts use the original brain.
    local controlled={}
    local function position(unit)
        local p=POSITION_LOOKUP[unit]
        if p and Vector3.is_valid(p) then return p end
        return Unit.world_position(unit,0)
    end
    local function anim(unit,event)
        if Unit.has_animation_event(unit,event) then Managers.state.network:anim_event(unit,event) end
    end
    local function enemy(unit,target)
        local bb=target and HEALTH_ALIVE[target] and BLACKBOARDS[target]
        return bb and not bb.about_to_be_destroyed and bb.breed and not bb.breed.is_hero
            and Unit.alive(target) and Managers.state.side:is_enemy(unit,target)
    end
    function S.warband_obstacle(actor)
        if not actor then return false end
        if Actor.is_static(actor) then return true end
        local unit=Actor.unit(actor)
        local door=unit and Unit.alive(unit) and ScriptUnit.has_extension(unit,"door_system")
        return door and not door:is_open()
    end
    local function clear_path(world,origin,point)
        local delta=point-origin
        local distance=Vector3.length(delta)
        if distance<.001 then return true end
        local hits,count=PhysicsWorld.immediate_raycast(world,origin,delta*(1/distance),distance,
            "all","collision_filter","filter_player_ray_projectile")
        for i=1,count or (hits and #hits) or 0 do
            if S.warband_obstacle(hits[i][4]) then return false end
        end
        return true
    end
    function S.warband_visible(origin,target)
        local world=World.get_data(Managers.world:world("level_world"),"physics_world")
        local torso=Unit.has_node(target,"j_spine") and Unit.world_position(target,Unit.node(target,"j_spine"))
            or position(target)+Vector3.up()*.8
        if clear_path(world,origin,torso) then return true end
        return Unit.has_node(target,"j_head")
            and clear_path(world,origin,Unit.world_position(target,Unit.node(target,"j_head")))
    end
    function S.warband_nav()
        local state=Managers.state
        local entity=state and state.entity
        local ai=entity and entity:system("ai_system")
        -- AISystem:destroy clears broadphase before destroying _nav_world,
        -- but nav_world() continues returning the old handle afterwards.
        if ai and ai.broadphase then return ai:nav_world() end
    end
    function S.snap_warband(pos)
        local nav=S.warband_nav()
        return nav and GwNavQueries.inside_position_from_outside_position(nav,pos,1.5,3,2,.15)
    end
    -- Check from the owner's walkable floor, not the minion's distant
    -- island. In tight halls shrink the formation instead of crossing a wall.
    function S.guard_point(center,offset)
        local nav=S.warband_nav()
        if not nav then return end
        local floor=GwNavQueries.triangle_from_position
        if floor then
            local ok,z=floor(nav,center,.6,1.2)
            if not ok or not z then return end
            center=Vector3(center.x,center.y,z)
        end
        for i=1,3 do
            local p=S.snap_warband(center+offset*(i==1 and 1 or i==2 and .55 or .25))
            if p and math.abs(p.z-center.z)<1.4 then
                local ok,z=true,p.z
                if floor then ok,z=floor(nav,p,.4,.65) end
                if ok and z then
                    p=Vector3(p.x,p.y,z)
                    if not GwNavQueries.raycango or GwNavQueries.raycango(nav,center,p) then return p end
                end
            end
        end
        return center
    end
    -- The paid order supplies the single normal stagger for the wave.
    function S.order_stagger(owner,t)
        local state=Managers.state
        local sides=state and state.side
        local side=sides and sides.side_by_unit[owner]
        if not side or not side.enemy_broadphase_categories or not state.entity then return end
        local ai=state.entity:system("ai_system")
        if not ai or not ai.broadphase or not ai.group_blackboard or not ai.group_blackboard.broadphase then return end
        local pos=Unit.world_position(owner,0)
        local origin=pos+Vector3.up()
        local hits,seen={},{}
        local n=AiUtils.broadphase_query(pos,4,hits,side.enemy_broadphase_categories)
        for i=1,n do
            local target=hits[i]
            local bb=target and not seen[target] and target~=owner and HEALTH_ALIVE[target] and BLACKBOARDS[target]
            local breed=bb and bb.breed
            if breed and not breed.is_hero and not breed.boss and not breed.lord and not breed.boss_staggers
                and not bb.override_stagger and Unit.alive(target) and sides:is_enemy(owner,target)
                and not (bb.stagger and ((bb.stagger_type or 0)>2 or (bb.stagger_time or 0)>t+.6)) then
                seen[target]=true
                local d=Unit.world_position(target,0)-pos
                if Vector3.length_squared(d)<=16 and S.warband_visible(origin,target) then
                    local flat=Vector3.flat(d)
                    local dir=Vector3.length_squared(flat)>.001 and Vector3.normalize(flat) or Vector3.forward()
                    AiUtils.stagger(target,bb,owner,dir,.4,2,.6,1,t,1,false,false,false,nil,"career_ability")
                end
            end
        end
    end
    local function anchor(r,pos)
        local owner_status=ALIVE[r.owner] and ScriptUnit.has_extension(r.owner,"status_system")
        if owner_status and not owner_status:is_dead() and (HEALTH_ALIVE[r.owner] or owner_status:is_knocked_down()) then
            local locomotion=ScriptUnit.has_extension(r.owner,"locomotion_system")
            if locomotion and locomotion.is_on_ground and not locomotion:is_on_ground() and r.command.last_ground then
                return r.command.last_ground:unbox()
            end
            return position(r.owner)
        end
        local best,dist
        for _,u in ipairs(r.side.PLAYER_AND_BOT_UNITS) do
            local status=ALIVE[u] and ScriptUnit.has_extension(u,"status_system")
            if status and not status:is_disabled() and HEALTH_ALIVE[u] then
                local d=Vector3.distance_squared(pos,position(u))
                if not dist or d<dist then best,dist=u,d end
            end
        end
        return best and position(best) or r.origin:unbox()
    end
    -- Same split as the original skeleton pets: personal detection, a
    -- commander leash and a committed swing. No shared breed overrides.
    local radius,leash=15,25
    local profiles={
        skaven_slave={interval=1.10,windup=.33,reach=2.1,hit=2.65},
        skaven_plague_monk={interval=.55,windup=.23,reach=2.1,hit=2.65,
            chain={"attack_quick_1","attack_quick_2","attack_quick_3","attack_medium"}},
        skaven_storm_vermin_with_shield={interval=1.30,weapon=true,reach=2.6,hit=2.95,
            chain={"attack_push","attack_pounce","attack_pounce_2"}},
        skaven_storm_vermin={interval=1.15,weapon=true,reach=2.8,hit=3.25,
            chain={"attack_pounce_2","attack_special","attack_pounce","attack_special"}},
    }
    local function same_target(unit,u,bb,generation)
        return bb and BLACKBOARDS[u]==bb and bb.unique_id==generation and enemy(unit,u)
    end
    local function scan_near(c,pos,t)
        -- Guards up to 5m from the cached centre can reuse the broadphase
        -- query. The exact 15m test is always relative to each individual.
        local scans=c.scans
        if not scans or t>=c.scan_until then
            scans={}
            c.scans,c.scan_until=scans,t+.16
        end
        for i=1,#scans do
            local scan=scans[i]
            if Vector3.distance_squared(pos,scan.center:unbox())<=25 then return scan end
        end
        local scan={center=Vector3Box(pos),units={}}
        scans[#scans+1]=scan
        return scan
    end
    local function within(pos,guard,p)
        return Vector3.distance_squared(pos,p)<=radius*radius and Vector3.distance_squared(guard,p)<=leash*leash
    end
    local function target_for(unit,r,pos,guard,t)
        local old=r.target
        local from=pos+Vector3.up()
        if same_target(unit,old,r.target_board,r.target_id) and within(pos,guard,position(old)) then
            if t<(r.sight_until or 0) or S.warband_visible(from,old) then
                if t>=(r.sight_until or 0) then r.sight_until=t+.4 end
                return old
            end
        end
        local scan=scan_near(r.command,pos,t)
        if not scan.n then
            scan.n=AiUtils.broadphase_query(pos,radius+5,scan.units,r.side.enemy_broadphase_categories)
        end
        -- Bound sight checks even inside a dense horde. A nearby rat behind
        -- a closed door must not monopolize the attack slot.
        local a,b,c,da,db,dc=nil,nil,nil,math.huge,math.huge,math.huge
        for i=1,scan.n do
            local u=scan.units[i]
            if u~=old and enemy(unit,u) then
                local p=position(u)
                local d=Vector3.distance_squared(pos,p)
                if d<dc and d<=radius*radius and Vector3.distance_squared(guard,p)<=leash*leash then
                    if d<da then c,dc,b,db,a,da=b,db,a,da,u,d
                    elseif d<db then c,dc,b,db=b,db,u,d
                    else c,dc=u,d end
                end
            end
        end
        local best=(a and S.warband_visible(from,a) and a)
            or (b and S.warband_visible(from,b) and b) or (c and S.warband_visible(from,c) and c)
        if best then r.sight_until=t+.4;return best end
    end
    local function movement(unit,b,r,dest)
        local nav=b.navigation_extension
        -- stop() forwards nil to GwNavBot.clear_followed_path, unlike move_to().
        -- Never infer a live bot from our animation or the level's nav world.
        if not nav or not nav._nav_bot then return end
        if dest then
            b.move_state="moving"
            nav:set_enabled(true)
            local speed=b.breed.run_speed or 4
            nav:set_max_speed(r.following and math.max(6.25,speed) or speed)
            -- move_to() clears the engine failure count. Avoid restarting
            -- the exact same path request every AI scan.
            if not r.moving or not r.destination or Vector3.distance_squared(dest,r.destination:unbox())>.16
                or (nav.number_failed_move_attempts and nav:number_failed_move_attempts()>0) then
                nav:move_to(dest)
                r.destination=Vector3Box(dest)
            end
            if not r.moving then anim(unit,"move_fwd");r.moving=true end
        elseif r.moving then
            nav:stop()
            r.destination=nil
            b.move_state="idle"
            anim(unit,"idle");r.moving=false
        end
    end
    local cut={damage_type="cutting",hit_react_type="light"}
    local step
    local function pick_enemy(unit)
        local r=controlled[unit]
        if r and same_target(unit,r.target,r.target_board,r.target_id) then return r.target,Vector3.distance(position(unit),position(r.target)) end
        return nil,math.huge
    end
    -- Keep the original BT hierarchy for navigation. Calling the whole
    -- hostile selector would also enable attacks on heroes on a failed link.
    local function find_child(parent,condition)
        local list=parent and parent._children
        if list then
            for i=1,#list do
                local node=list[i]
                if node._condition_name==condition then return node end
            end
        end
    end
    local function finish_crossing(u,b,r,t,result)
        local link=r.crossing
        local root=r.root
        if root:current_running_child(b)==link then
            root:set_running_child(u,b,t,nil,result,false)
        end
        r.crossing,r.leaf,r.destination,r.progress=nil,nil,nil,nil
        r.next_scan,r.moving=0,false
        r.retry_link=t+(result=="done" and .12 or .55)
        b.move_state="idle"
        if result=="done" then r.link_failed=nil
        else r.link_failed=r.link_failed or t end
    end
    local function traverse(u,b,r,t,dt)
        local node,leaf=r.crossing,r.leaf
        if not node then
            if b.is_falling and r.fall and r.fall:condition(b) then
                node=r.fall
            elseif r.smart and r.moving and not r.strike and t>=(r.retry_link or 0) and b.is_in_smartobject_range
                and not (r.link_failed and t-r.link_failed>=2.75) then
                local data=b.next_smart_object_data
                if not data or not data.next_smart_object_id or not data.entrance_pos or not data.exit_pos
                    or not r.smart:condition(b) then return end
                local kind=data.smart_object_type
                if kind=="jumps" then leaf=r.jump
                elseif (kind=="ledges" or kind=="ledges_with_fence") and data.smart_object_data
                    and data.smart_object_data.ledge_position then leaf=r.climb end
                if not leaf or not leaf:condition(b) then return end
                node=r.smart
            else return end
            r.crossing,r.leaf,r.traverse_start=node,leaf,t
            r.strike,r.chain,r.destination=nil,nil,nil
            r.root:set_running_child(u,b,t,node,"aborted",false)
            if leaf then node:set_running_child(u,b,t,leaf,"aborted",false) end
        end
        -- While a native action owns movement, suppress C redirects and
        -- catch-up warps. The current command is resolved after leave().
        if r.root:current_running_child(b)~=node or (leaf and node:current_running_child(b)~=leaf)
            or t-r.traverse_start>6 or (leaf and not b.next_smart_object_data) then
            finish_crossing(u,b,r,t,"aborted")
            return true
        end
        local status=(leaf or node):run(u,b,t,dt)
        if status~="running" then finish_crossing(u,b,r,t,status) end
        return true
    end
    function S.attach_warband_unit(unit,r)
        local ai=ScriptUnit.has_extension(unit,"ai_system")
        local brain=ai and ai._brain
        if not brain or not brain._bt then return false end
        local tree=brain._bt
        local root=tree:root()
        local b=BLACKBOARDS[unit]
        if not root or not b or b.about_to_be_destroyed then return false end
        -- Only interrupt an already spawned AI. Fresh guards first need the
        -- native spawning action, including its landing and navigation setup.
        if not b.spawn then
            root:set_running_child(unit,b,Managers.time:time("game"),nil,"aborted",false)
        end
        local generation=b.unique_id
        r.root,r.smart,r.fall=root,find_child(root,"at_smartobject"),find_child(root,"is_falling")
        r.climb,r.jump=find_child(r.smart,"at_climb_smartobject"),find_child(r.smart,"at_jump_smartobject")
        local proxy_root=setmetatable({evaluate=function(_,u,bb,t,dt)
            if u~=unit then return root:evaluate(u,bb,t,dt) end
            if not Managers.player or not Managers.player.is_server or controlled[u]~=r or brain._bt~=r.proxy or not S.warband_active()
                or bb~=b or BLACKBOARDS[u]~=b or b.unique_id~=generation
                or b.about_to_be_destroyed or b.exit_last_action or not HEALTH_ALIVE[u] then return "running" end
            local nav=b.navigation_extension
            local world=S.warband_nav()
            if not world or not nav or nav._unit~=unit or nav._blackboard~=b
                or nav._nav_world~=world or not b.locomotion_extension then return "running" end
            if b.spawn then
                -- All four guard breeds select BTSpawningAction first.
                -- Its leave() is the sole owner of init_position(). Let it finish
                -- even when landing takes several frames. Never rerun it on release.
                if not r.started and not nav._nav_bot then return root:evaluate(u,b,t,dt) end
                return "running"
            end
            if not nav._nav_bot then
                r.moving=false;r.strike=nil;r.target=nil
                return "running"
            end
            if r.started and traverse(unit,b,r,t,dt) then return "running" end
            step(unit,b,r,t)
            return "running"
        end},{__index=root})
        local proxy=setmetatable({root=function() return proxy_root end},{__index=tree})
        brain._bt=proxy
        r.brain,r.tree,r.proxy=brain,tree,proxy
        PerceptionUtils.skarrik_retinue_target=pick_enemy
        controlled[unit]=r
        r.previous_target_selection=b.override_target_selection_name
        b.override_target_selection_name="skarrik_retinue_target"
        b.deny_kill_loot=true
        b.far_off_despawn_immunity=true
        b.target_unit=nil
        r.next_scan=0;r.ready=0
        return true
    end
    function S.detach_warband_unit(unit)
        local r=controlled[unit]
        if r and r.brain._bt==r.proxy then
            r.brain._bt=r.tree
            local b=BLACKBOARDS and BLACKBOARDS[unit]
            if b and b.override_target_selection_name=="skarrik_retinue_target" then
                b.override_target_selection_name=r.previous_target_selection
            end
        end
        controlled[unit]=nil
    end
    function S.reset_warband_ai()
        for u in pairs(controlled) do S.detach_warband_unit(u) end
    end
    -- AiUtils.damage_target multiplies AI vs AI damage AFTER calculating
    -- the hit. Undo only the vanilla .25 term at its matching network call.
    -- Never change breed tables, the target's armour or the actual killer.
    function S.guard_damage(victim,attacker,amount,zone,kind,point,direction,source,actor,commander,attack_type,react)
        local r=S.guard_hit
        if not r or r.unit~=attacker or r.strike~=victim or controlled[attacker]~=r
            or zone~="torso" or kind~=cut.damage_type or source~=r.breed or react~=cut.hit_react_type
            or attack_type or not Managers.player.is_server or type(amount)~="number" then return amount end
        S.guard_hit=nil
        local board=BLACKBOARDS[attacker]
        if not board or board~=r.board or board.unique_id~=r.generation or not board.breed
            or not same_target(attacker,victim,r.target_board,r.target_id) then return amount end
        local factor=board.breed.damage_multiplier_vs_ai or .25
        if factor~=.25 or DamageUtils.is_player_unit(victim) then return amount end
        local _,level=Managers.state.network:game_object_or_level_id(victim)
        if level then return amount end
        return amount/factor
    end
    local function deal(unit,r,victim)
        local previous=S.guard_hit
        S.guard_hit=r
        local ok,err=pcall(AiUtils.damage_target,victim,unit,cut,r.elite and 19.5 or 13,r.breed)
        S.guard_hit=previous
        if not ok then error(err,0) end
    end
    local function face(b,delta)
        local flat=Vector3.flat(delta)
        if Vector3.length_squared(flat)>.001 then b.locomotion_extension:set_wanted_rotation(Quaternion.look(flat,Vector3.up())) end
    end
    -- Observe animation contact only. The host resolves it on the next AI
    -- tick, after validating the same target, reach, generation and sight.
    local function contact(u)
        local r=controlled[u]
        if r and r.strike and r.weapon_event and Managers.player and Managers.player.is_server
            and r.board==BLACKBOARDS[u] and r.board.unique_id==r.generation and not r.crossing then
            local at=Managers.time:time("game")
            if at>=r.started_swing+.12 and at<r.hit_at then r.hit_at=at end
        end
    end
    local callbacks=AnimationCallbackTemplates and AnimationCallbackTemplates.server
    if callbacks then
        for _,key in ipairs({"anim_cb_damage","anim_cb_special_damage","anim_cb_stormvermin_push"}) do
            if callbacks[key] then mod:hook_safe(callbacks,key,contact) end
        end
    end
    local function attack(unit,r,profile,t)
        local event="attack_pounce"
        local windup=profile.windup
        if profile.chain then
            if t>r.ready+.55 then r.chain=nil end
            r.chain=(r.chain or 0)%#profile.chain+1
            local entry=profile.chain[r.chain]
            if Unit.has_animation_event(unit,entry) then event=entry end
        end
        if profile.weapon then
            -- Use native sweep/cleave and shield bash/sword tracks. A
            -- bounded fallback covers animation LODs that omit the marker.
            -- The Keep's sweep marker lands at ~.94s and cleave at ~1.05s.
            windup=event=="attack_special" and 1.10 or event=="attack_push" and .55 or 1.01
            r.weapon_event,r.started_swing=event,t
        end
        r.strike,r.hit_at=r.target,t+windup
        r.ready=t+profile.interval
        anim(unit,event)
    end
    local function shield_state(unit,r)
        if r.breed~="skaven_storm_vermin_with_shield" then return end
        local shield=ScriptUnit.has_extension(unit,"ai_shield_system")
        if shield then
            local block=r.strike==nil
            if shield.is_blocking~=block then shield:set_is_blocking(block) end
        end
    end
    step=function(unit,b,r,t)
        if t>=r.expires then return end
        local profile=profiles[r.breed]
        if not profile then return end
        -- Raw summons skip BTAlertedAction. Mirror the weapon draw in
        -- BTFollowCommanderAction. Inventory sync also covers hot joins.
        if not r.drawn then
            local inv=ScriptUnit.has_extension(unit,"ai_inventory_system")
            if inv and not inv.wielded then
                local network=Managers.state.network
                local id=network:unit_game_object_id(unit)
                if not id then return end
                network.network_transmit:send_rpc_all("rpc_ai_inventory_wield",id,1)
            end
            r.drawn=true
        end
        if not r.started then
            r.started=true
            LocomotionUtils.set_animation_driven_movement(unit,false)
            b.locomotion_extension:use_lerp_rotation(true)
            anim(unit,"to_combat")
            b.in_combat=true
        end
        local pos=position(unit)
        -- Resolve the committed attack before another proximity scan. An
        -- explicit C command can still interrupt it in warband.focus().
        if r.strike then
            local u=r.strike
            if not same_target(unit,u,r.target_board,r.target_id) then
                r.strike=nil;r.next_scan=0;r.ready=math.min(r.ready,t+.10)
            elseif t<r.hit_at then
                return
            else
                if math.abs(pos.z-position(u).z)<1.8 and Vector3.distance_squared(pos,position(u))<profile.hit*profile.hit
                    and S.warband_visible(pos+Vector3.up(),u) then
                    deal(unit,r,u)
                else
                    r.sight_until=nil
                end
                r.strike=nil
                if controlled[unit]~=r or not HEALTH_ALIVE[unit] then return end
                r.next_scan=0
            end
            shield_state(unit,r)
        end
        if t<r.next_scan then return end
        local guard=anchor(r,pos)
        local separation=Vector3.distance_squared(pos,guard)
        local c=r.command
        if c.focus and (t>=c.focus_until or not same_target(unit,c.focus,c.focus_board,c.focus_id)
            or Vector3.distance_squared(guard,position(c.focus))>35*35) then c.focus=nil end
        if c.focus then r.returning=nil
        elseif separation>leash*leash then r.returning=true
        elseif separation<=4*4 then r.returning=nil end
        if not r.progress or not r.moving or Vector3.distance_squared(pos,r.progress:unbox())>.64 then
            r.progress=Vector3Box(pos);r.progress_t=t
        end
        local split=math.abs(pos.z-guard.z)>1.45
        local exhausted=r.link_failed and t-r.link_failed>=2.75
        local stuck=(r.moving and t-r.progress_t>=2.75 or exhausted) and (separation>7*7 or split)
        if exhausted then r.link_failed=nil end
        if ((not c.focus and separation>leash*leash) or (stuck and (not c.focus or split)))
            and not b.is_smart_objecting and not b.is_falling and not b.is_climbing and not b.is_jumping then
            local ground=c.last_ground and c.last_ground:unbox()
            if not ground or Vector3.distance_squared(ground,guard)>4 then ground=S.snap_warband(guard) end
            local p=ground and S.guard_point(ground,r.offset:unbox())
            if p then
                movement(unit,b,r,nil)
                local nav=b.navigation_extension
                b.locomotion_extension:teleport_to(p)
                nav:set_navbot_position(p)
                nav:move_to(p)
                r.progress,r.progress_t,r.link_failed=Vector3Box(p),t,nil
                r.returning,r.following,r.strike,r.target=nil,nil,nil,nil
                b.target_unit=nil
                pos=p
                separation=Vector3.distance_squared(pos,guard)
            end
        end
        local target=c.focus or (not r.returning and target_for(unit,r,pos,guard,t) or nil)
        if target~=r.target then r.chain=nil end
        r.target=target
        r.target_board=target and BLACKBOARDS[target]
        r.target_id=r.target_board and r.target_board.unique_id
        b.target_unit=target
        r.next_scan=t+.20
        if target then
            r.following=nil
            local goal=position(target)
            local in_range=math.abs(pos.z-goal.z)<1.6 and Vector3.distance_squared(pos,goal)<=profile.reach*profile.reach
            -- In a scrum the centre of the enemy is often unreachable.
            -- Try a walkable flank instead of running against the same ally.
            local dest=goal
            if not in_range and r.moving and t-r.progress_t>1.1 and not split
            and Vector3.distance_squared(goal,pos)<5*5 then
                local delta=Vector3.flat(pos-goal)
                if Vector3.length_squared(delta)>.01 then
                    local dir=Vector3.normalize(delta)
                    local sign=(r.serial or 0)%2==0 and 1 or -1
                    local side=Vector3(-dir.y,dir.x,0)*sign
                    dest=S.guard_point(goal,dir*.65+side*1.45) or goal
                end
            end
            movement(unit,b,r,not in_range and dest or nil)
            if in_range then
                face(b,goal-pos)
                if t>=r.ready then
                    if S.warband_visible(pos+Vector3.up(),target) then
                        attack(unit,r,profile,t)
                    else
                        r.sight_until=nil
                    end
                end
                if r.ready>t then r.next_scan=math.min(r.next_scan,r.ready) end
            end
        else
            if split or separation>4.5*4.5 then r.following=true
            elseif separation<=3*3 then r.following=nil end
            local goal
            if r.following then
                local origin=S.snap_warband(guard) or (c.last_ground and c.last_ground:unbox())
                goal=origin and S.guard_point(origin,r.offset:unbox())
                if goal and Vector3.distance_squared(goal,pos)<1.1 then goal=nil;r.following=nil end
            end
            movement(unit,b,r,goal)
        end
        shield_state(unit,r)
    end
end
