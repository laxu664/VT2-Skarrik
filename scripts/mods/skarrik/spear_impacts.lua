return function(mod,S)
    local flights=setmetatable({},{__mode="k"})
    local jobs={}
    local spear="skarrik_back_spike"
    local function session()
        if not S.skill_exiting and S.career and Managers.player and Managers.player.is_server and S.C then
            return S.C.play_session()
        end
    end
    function S.reset_impacts()
        flights=setmetatable({},{__mode="k"})
        jobs={}
    end
    function S.forget_flights(owner)
        flights[owner]=nil
    end

    -- Both the player's projectile and the host's husk have a locomotion
    -- extension. Record the launch, not the moving player's position at impact.
    function S.note_spike(ext)
        if ext.item_name~=spear then return end
        local game=session()
        local u,l=ext._owner_unit,ext.locomotion_extension
        if not game or not u or not l or not l.initial_position_boxed or not l.target_vector_boxed
            or not Unit.alive(u) or not S.has_talent(u,4,3) then return end
        local list=flights[u] or {}
        flights[u]=list
        if #list>=12 then table.remove(list,1) end
        list[#list+1]={game=game,t=Managers.time:time("game"),
            start=Vector3Box(l.initial_position_boxed:unbox()),aim=Vector3Box(l.target_vector_boxed:unbox()),
            pitch=l.radians or 0,seen={}}
    end
    local function match(u,game,t,point,dir,first)
        local list=flights[u]
        local best,score
        -- Native hit RPCs carry first_hit, direction and position but no
        -- projectile ID. Separate the fan by its three horizontal headings.
        for i=list and #list or 0,1,-1 do
            local f=list[i]
            local age=t-f.t
            if age<0 or age>8 or f.game~=game then table.remove(list,i)
            elseif not first or not f.last then
                local path=Vector3.flat(point-f.start:unbox())
                local length=Vector3.length(path)
                local aim=length>.05 and path*(1/length) or Vector3.flat(dir)
                local dot=Vector3.dot(aim,f.aim:unbox())
                local weight=dot-age*.0001
                if (dot>.97 or length<.25) and (not score or weight>score) then best,score=f,weight end
            end
        end
        if not best then
            -- Late join or a missing spawn. Bound the fallback to the validated
            -- hit ray, never sweep from the current camera to a distant point.
            local d=math.min(128,Vector3.distance(Unit.world_position(u,0),point))
            best={start=Vector3Box(point-dir*d),seen={}}
        end
        return best
    end
    local function enqueue(u)
        local game=session()
        local storage=game and Managers.state.unit_storage
        local id=storage and storage:go_id(u)
        if not id or storage:unit(id)~=u then return end
        local j={owner=u,id=id,game=game,storage=storage,t=Managers.time:time("game"),
            career=ScriptUnit.has_extension(u,"career_system"),net=Managers.state.network}
        jobs[#jobs+1]=j
        return j
    end
    -- PlayerProjectileUnitExtension tracks _hit_units per projectile. Count
    -- those damage events only, never targets in the wider stagger area.
    function S.queue_spike_refund(u)
        local j=enqueue(u)
        if j then j.refill=true end
    end
    -- Queue for the same post-update as spear impacts. Never call a second
    -- damage proc while the original proc is iterating its shared buffers.
    function S.queue_bleed_ticks(u,target,buff)
        local j=enqueue(u)
        if j then
            j.victim,j.buff,j.board=target,buff,BLACKBOARDS[target]
            j.target_id=j.storage:go_id(target)
        end
    end
    local function bleed_ticks(j,t)
        local u,target=j.owner,j.victim
        local profile=rawget(DamageProfileTemplates,"bleed")
        if not profile or not j.board or not S.has_talent(u,3,1) then return end
        local power=j.career:get_career_power_level()
        -- Separate native damage events preserve Deathblow rolls and Blood
        -- Draw. Stop immediately if a previous tick killed or recycled the AI.
        for i=1,3 do
            if not HEALTH_ALIVE[u] or not Unit.alive(target) or not HEALTH_ALIVE[target]
                or BLACKBOARDS[target]~=j.board or not Managers.state.side:is_enemy(u,target)
                or ScriptUnit.has_extension(target,"buff_system")~=j.buff
                or j.buff:has_buff_perk("invulnerable") then return end
            if j.target_id and (j.storage:unit(j.target_id)~=target or not GameSession.game_object_exists(j.game,j.target_id)) then return end
            DamageUtils.server_apply_hit(t,u,target,"neck",nil,Vector3.down(),nil,"dot_debuff",
                power,profile,nil,0,false,true,false,false,false,nil,nil,nil,u)
        end
    end
    local refund_fraction=.04
    local function restore_energy(j)
        local u,ext=j.owner,j.career
        local player=Managers.player:owner(u)
        if not player or not HEALTH_ALIVE[u] or not S.has_talent(u,6,2) then return end
        if player.local_player or player.bot_player then
            if ext._abilities and ext._abilities[1] then
                ext:reduce_activated_ability_cooldown_percent(refund_fraction,1,true)
            end
        else
            local peer=player:network_id()
            local tx=j.net and j.net.network_transmit
            if tx and peer then tx:send_rpc("rpc_reduce_activated_ability_cooldown_percent",peer,j.id,refund_fraction,1,true) end
        end
    end
    function S.queue_spike_impact(u,target,pos,dir,first,wave,burst)
        local j=enqueue(u)
        if not j then return end
        local centre=Unit.world_position(target,0)+Vector3.up()
        if not pos or not Vector3.is_valid(pos) or Vector3.distance_squared(pos,centre)>36 then pos=centre end
        j.point,j.burst=Vector3Box(pos),burst
        if wave then
            dir=dir and Vector3.length_squared(dir)>.0001 and Vector3.normalize(dir) or Vector3.forward()
            local f=match(u,j.game,j.t,pos,dir,first)
            j.start=f.last or f.start
            j.seen=f.seen
            j.pitch=not f.last and f.pitch or nil
            j.dir=Vector3Box(dir)
            f.last=j.point
        end
    end
    local function segment(j,side,a,b,t)
        local u,delta=j.owner,b-a
        local len2=Vector3.length_squared(delta)
        local hits={}
        local n=AiUtils.broadphase_query((a+b)*.5,math.sqrt(len2)*.5+3.5,hits,side.enemy_broadphase_categories)
        for i=1,n do
            local target=hits[i]
            local bb=not j.seen[target] and HEALTH_ALIVE[target] and BLACKBOARDS[target]
            if bb and bb.breed and not bb.breed.is_hero and Managers.state.side:is_enemy(u,target) then
                local p=Unit.world_position(target,0)+Vector3.up()
                local f=len2>.0001 and math.clamp(Vector3.dot(p-a,delta)/len2,0,1) or 0
                local nearest=a+delta*f
                local offset=p-nearest
                if Vector3.length_squared(offset)<=4 and S.warband_visible(nearest,target) then
                    j.seen[target]=true
                    local push=Vector3.flat(offset+j.dir:unbox()*.55)
                    push=Vector3.length_squared(push)>.001 and Vector3.normalize(push) or Vector3.forward()
                    local previous=bb.stagger_direction
                    AiUtils.stagger(target,bb,u,push,2,6,1.25,1,t,2,true,true,false,nil,spear)
                    -- AiUtils.stagger has no return value. A successful stagger
                    -- writes a fresh direction box and the pushing unit.
                    if bb.stagger_direction~=previous and bb.pushing_unit==u then
                        S.spear_bleed(u,target,bb,j.career)
                    end
                end
            end
        end
    end
    local function path(j,side,point,t)
        local start=j.start:unbox()
        local delta=point-start
        local length=Vector3.length(delta)
        if length>160 then return end
        local steps=math.max(1,math.ceil(length/7))
        -- Match the initial pitch and the confirmed endpoint of a ballistic arc.
        local lift=0
        if j.pitch and math.abs(j.pitch)<1.5 then
            lift=math.clamp(Vector3.length(Vector3.flat(delta))*math.tan(j.pitch)-delta.z,0,length)
        end
        local a=start
        for i=1,steps do
            local f=i/steps
            local b=start+delta*f+Vector3.up()*(lift*f*(1-f))
            segment(j,side,a,b,t)
            a=b
        end
    end
    -- Use the native explosion query (including occlusion and target size).
    -- Capture only this server call. Delayed AoE damage and unrelated Wastes
    -- explosions keep their own native queue entries, sources and RPCs.
    local collecting
    mod:hook_safe("AreaDamageSystem","add_aoe_damage_target",function(area,target,attacker,pos,blocked,damaging,zone,source,
            distance,push,radius,inner,min,max,power,actual,dir,template)
        local c=collecting
        if not c or c.area~=area or attacker~=c.owner or source~="buff" or template~="buff_explosion"
            or not damaging or not actual or actual<=0 or not distance or distance>3
            or Vector3.distance_squared(c.point:unbox(),pos)>.0001 then return end
        local bb=BLACKBOARDS[target]
        if bb then c.targets[target]=bb end
    end)
    local function explode(j,area,point)
        local u=j.owner
        local prior=collecting
        local power=j.career:get_career_power_level()
        local rotation=Quaternion.identity()
        -- Rend already adds one bleed on every damaging explosion.
        local c=not S.has_talent(u,2,1) and {area=area,owner=u,point=j.point,targets={}}
        collecting=c
        local ok,err=pcall(area.create_explosion,area,u,point,rotation,"buff_explosion",1,"buff",power,false,u)
        collecting=prior
        if not ok then error(err,0) end
        if c and err~=false then
            for target,bb in pairs(c.targets) do
                S.spear_bleed(u,target,bb,j.career)
            end
        end
    end
    function S.resolve_impacts()
        if #jobs==0 then return end
        local work=jobs
        jobs={}
        local game=session()
        local state=Managers.state
        if not game or not state or not state.entity or not state.side then return end
        local t=Managers.time:time("game")
        for _,j in ipairs(work) do
            local u=j.owner
            if game==j.game and state.network==j.net and state.unit_storage==j.storage and t>=j.t and t-j.t<1
                and j.storage:unit(j.id)==u and GameSession.game_object_exists(game,j.id) and Unit.alive(u)
                and j.career and ScriptUnit.has_extension(u,"career_system")==j.career and j.career:career_name()==S.name then
                local side=state.side.side_by_unit[u]
                if side and j.victim then
                    local a,b,c=Script.temp_count()
                    bleed_ticks(j,t)
                    Script.set_temp_count(a,b,c)
                end
                if side and j.refill then restore_energy(j) end
                local point=j.point and j.point:unbox()
                if side and j.start and S.has_talent(u,4,3) and S.warband_nav() then path(j,side,point,t) end
                if side and j.burst and S.has_talent(u,6,1) and rawget(NetworkLookup.explosion_templates,"buff_explosion")
                    and rawget(NetworkLookup.damage_sources,"buff") and Application.can_get("particles","fx/cw_enemy_explosion") then
                    local area=state.entity:system("area_damage_system")
                    if area then
                        -- Native Chaos Wastes 3m burst includes its own visuals,
                        -- friendly-fire filter and RPC. Never send a second one.
                        explode(j,area,point)
                    end
                end
            end
        end
    end
end
