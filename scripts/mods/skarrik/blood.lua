return function(mod,S)
    -- Use the native server-side bleed path. Like weapon_bleed_dot_whc these
    -- are target-local buffs, never serialized as new NetworkLookup indices.
    local normal,extended="skarrik_rend","skarrik_open_wounds"
    local proc="skarrik_critical_bleed"
    local function apply_bleed(owner,target,buff,ext,source)
        local key=S.has_talent(owner,4,2) and extended or normal
        buff:add_buff(key,{attacker_unit=owner,source_attacker_unit=owner,
            damage_source=source,power_level=ext:get_career_power_level()})
    end
    local damage_dealt
    function S.register_bleeds()
        assert(not rawget(BuffTemplates,proc) and not rawget(ProcFunctions,proc) and not rawget(NetworkLookup.buff_templates,proc))
        rawset(ProcFunctions,proc,damage_dealt)
        rawset(BuffTemplates,proc,{buffs={{name=proc,event="on_damage_dealt",buff_func=proc,authority="server",max_stacks=1}}})
        local native=assert(rawget(BuffTemplates,"weapon_bleed_dot_whc"))
        for _,key in ipairs({normal,extended}) do
            assert(not rawget(BuffTemplates,key) and not rawget(NetworkLookup.buff_templates,key))
            local dot=table.shallow_copy(native.buffs[1])
            dot.name=key
            dot.duration=5
            if key==extended then
                -- One finite stack. Refresh through BuffExtension so another
                -- successful application renews its expiry without a second DoT.
                dot.duration=10
                dot.max_stacks,dot.max_stacks_func=1,nil
                dot.refresh_durations,dot.refresh_durations_func=true,nil
                dot.on_max_stacks_overflow_func=nil
            end
            rawset(BuffTemplates,key,{buffs={dot}})
        end
    end
    function S.blood_health(unit,n)
        if not Managers.player.is_server or not HEALTH_ALIVE[unit] then return end
        local status=ScriptUnit.has_extension(unit,"status_system")
        if status and not status:is_dead() and not status:is_knocked_down() then
            DamageUtils.heal_network(unit,unit,n,"heal_from_proc")
        end
    end
    local function career(u)
        if not u or not Unit.alive(u) then return end
        local ext=ScriptUnit.has_extension(u,"career_system")
        if ext and ext:career_name()==S.name then return ext end
    end
    -- Both impact damage and later ticks use the same native area template.
    -- Skip the poison status as well as the hit, even after the thrower dies.
    -- Other poisons, bile, arrows and Skaven attacks retain their normal rules.
    local gas_hooked=false
    function S.bind_gas_immunity()
        if gas_hooked then return end
        local all=AreaDamageTemplates and AreaDamageTemplates.templates
        local gas=all and rawget(all,"globadier_area_dot_damage")
        if not gas or not gas.server or not gas.server.do_damage then return end
        gas_hooked=true
        mod:hook(gas.server,"do_damage",function(next_method,data,...)
            if not S.skill_exiting and S.career and data and career(data.unit) then return end
            return next_method(data,...)
        end)
        -- The screen overlay and the shared cloud are separate effects. Only
        -- the player breathing the gas should lose their local poison overlay.
        if gas.client and gas.client.update then
            mod:hook(gas.client,"update",function(next_method,world,radius,unit,fx,particles,damage_players,...)
                if damage_players and not S.skill_exiting and S.career and Managers.player then
                    local p=Managers.player:local_player_safe(1)
                    if p and p.local_player and career(p.player_unit) then return end
                end
                return next_method(world,radius,unit,fx,particles,damage_players,...)
            end)
        end
    end
    local function enemy(owner,u)
        local board=u and HEALTH_ALIVE[u] and BLACKBOARDS[u]
        return board and board.breed and not board.breed.is_hero and Managers.state.side:is_enemy(owner,u)
            and not (Managers.player.is_player_unit and Managers.player:is_player_unit(u))
    end
    local function bleeding(buff)
        return buff and buff:has_buff_perk("bleeding")
    end
    local function active()
        return not S.skill_exiting and S.career and Managers.player and Managers.player.is_server
            and Managers.state and Managers.state.side and S.C.play_session()
    end

    -- Native bonus bleeds are added before the damage procs and bypass
    -- enemy(). Restrict only a Skarrik player's bleed, never the direct hit.
    local function friendly_bleed(attacker,target,origin)
        if not active() or not target or not Unit.alive(target)
            or not ScriptUnit.has_extension(target,"career_system") then return false end
        local owner=attacker
        if not career(owner) then
            if not origin or origin==attacker or not career(origin) then return false end
            owner=origin
        end
        return owner~=target and Managers.state.side:is_ally(owner,target)
    end
    local bonus_bleeds={weapon_bleed_dot_whc=true,boon_career_ability_bleed_aoe=true}
    mod:hook("DamageUtils","apply_dot",function(next_method,profile,index,power,target,attacker,...)
        local area,origin,custom=select(5,...)
        local context=custom or area
        local name=context and context.dot_template_name
        if bonus_bleeds[name] and friendly_bleed(attacker,target,origin) then return false end
        return next_method(profile,index,power,target,attacker,...)
    end)

    -- Both spear effects use the very same native bleed as a critical hit.
    -- No synthetic hit, recursive spear proc, extra refund or explosion RPC.
    function S.spear_bleed(owner,target,board,ext)
        if not active() or not board or BLACKBOARDS[target]~=board or not Unit.alive(target)
            or not enemy(owner,target) or board.about_to_be_destroyed or board.invulnerable then return end
        local buff=ScriptUnit.has_extension(target,"buff_system")
        if not buff or buff:has_buff_perk("invulnerable") then return end
        apply_bleed(owner,target,buff,ext,"skarrik_back_spike")
    end
    -- Current and husk careers share this native proc. The host receives it
    -- once for real damage, including a lethal hit, before health is deducted.
    damage_dealt=function(owner,_,args,world,order)
        local source=args[order.damage_source]
        local critical=args[order.is_critical_strike]
        local heavy=args[order.buff_attack_type]=="heavy_attack"
        if not critical and not heavy and source~="skarrik_back_spike" then return end
        if not active() or (args[order.damage_amount] or 0)<=0 or args[order.damage_type]=="bleed"
            or source=="dot_debuff" or args[order.buff_attack_type]=="dot" then return end
        local target=args[order.attacked_unit]
        local ext=career(owner)
        if not ext or not enemy(owner,target) then return end
        if source=="skarrik_back_spike" and S.has_talent(owner,6,2) then S.queue_spike_refund(owner) end
        local disembowel=heavy and S.has_talent(owner,3,1)
        if critical or disembowel then
            local buff=ScriptUnit.has_extension(target,"buff_system")
            if not buff then return end
            -- A critical heavy hit is still one application. Rend
            -- already added its stack in apply_buffs_to_damage.
            if not S.has_talent(owner,2,1) then apply_bleed(owner,target,buff,ext,source) end
            if disembowel then S.queue_bleed_ticks(owner,target,buff) end
        end
    end

    -- Both native damage paths call this once, after immunity checks.
    mod:hook("DamageUtils","apply_buffs_to_damage",function(next,base,target,attacker,source,victims,kind,attack,first,origin,...)
        local amount=next(base,target,attacker,source,victims,kind,attack,first,origin,...)
        if not amount or amount<=0 or not target or not HEALTH_ALIVE[target] or not active() then return amount end
        if career(target) then
            local side=Managers.state.side
            local from=origin or attacker
            if from~=attacker and (not Unit.alive(from) or not side:is_enemy(target,from)) then
                if from~=target and Unit.alive(from) and side:is_ally(target,from) then return amount end
                from=attacker
            end
            local live=from and from~=target and Unit.alive(from)
            if live and side:is_ally(target,from) then return amount end
            local hostile=live and side:is_enemy(target,from)
            if hostile and S.has_talent(target,4,1) and bleeding(ScriptUnit.has_extension(from,"buff_system")) then
                amount=amount*.40
            end
            return amount
        end
        local owner=attacker
        local ext=career(owner)
        if not ext and origin and origin~=attacker then owner=origin;ext=career(owner) end
        if not ext then return amount end
        if not enemy(owner,target) then return amount end
        local buff=ScriptUnit.has_extension(target,"buff_system")
        -- Read the target before Rend or a critical/headshot applies bleed.
        -- This path runs once for each positive hit, including a bleed tick,
        -- before the native health extension can split large damage packets.
        if bleeding(buff) then
            if S.has_talent(owner,1,3) then S.blood_health(owner,1) end
        end
        if S.has_talent(owner,5,1) then
            local health=ScriptUnit.has_extension(target,"health_system")
            if health and health.current_health_percent and health:current_health_percent()<.5 then amount=amount*1.50 end
        end
        if buff and S.has_talent(owner,2,1) and kind~="bleed" then apply_bleed(owner,target,buff,ext,source) end
        return amount
    end)

    -- Resolve the actual source, never the last attacker. A guard returns
    -- false (veto) rather than nil (unknown): the other field can contain
    -- its commander. Check the same rule for projectile and area owners.
    local function responsible(unit)
        for _=1,4 do
            if not unit or not Unit.alive(unit) then return end
            if S.is_clan_guard and S.is_clan_guard(unit) then return false end
            if ScriptUnit.has_extension(unit,"career_system") then return unit end
            local owner=AiUtils.get_actual_attacker_unit(unit)
            if ScriptUnit.has_extension(unit,"area_damage_system") then
                local systems=Managers.state.entity
                local area=systems and systems:system("area_damage_system")
                local data=area and area.has_source_attacker_unit_data and area:has_source_attacker_unit_data(unit)
                local source=data and data.source_attacker_unit
                if source and source~=unit and Unit.alive(source) then owner=source end
            end
            if owner==unit then return end
            unit=owner
        end
    end
    -- add_damage_network_player can split one hit across multiple network
    -- packets. Restore the outer call after nested boons (including lightning
    -- hitting the very same enemy). No per-frame target deduplication.
    local split_target,rolled
    local function restore(target,used,...)
        split_target,rolled=target,used
        return ...
    end
    mod:hook("DamageUtils","add_damage_network_player",function(next_method,profile,index,power,target,...)
        local outer,used=split_target,rolled
        split_target,rolled=target,false
        return restore(outer,used,next_method(profile,index,power,target,...))
    end)
    local function forward_packet(next_method,...)
        if not split_target then return next_method(...) end
        local outer,used=split_target,rolled
        split_target,rolled=nil,false
        return restore(outer,used,next_method(...))
    end
    mod:hook("DamageUtils","add_damage_network",function(next_method,...)
        if S.guard_hit then
            local victim,attacker,amount=...
            local corrected=S.guard_damage(...)
            if corrected~=amount then
                return forward_packet(next_method,victim,attacker,corrected,select(4,...))
            end
        end
        return forward_packet(next_method,...)
    end)

    -- Roll at the server health sink, after on_damage_dealt and rounding.
    -- Boons that copy the hit must see its real damage, not execution HP.
    local function deathblow(hp,attacker,amount,origin)
        local target=hp.unit
        if not amount or amount<=0 or not target or hp.dead or not HEALTH_ALIVE[target]
            or not BLACKBOARDS[target] or not active() then return end
        if split_target==target then
            if rolled then return end
            rolled=true
        end
        if attacker==target and (not origin or origin==target) then return end
        local owner=responsible(attacker)
        if owner==false then return end
        if origin and origin~=attacker then
            local source=responsible(origin)
            if source~=nil then owner=source end
        end
        if not owner or not career(owner) or not S.has_talent(owner,2,2) or not enemy(owner,target) then return end
        if hp.get_is_invincible and hp:get_is_invincible() then return end
        local remaining=hp:current_health()
        if not (remaining>0 and remaining<math.huge) then return end
        if hp._min_health_percentage and remaining<=math.max(hp._min_health_percentage*hp.health,.25) then return end
        if remaining<=1 then
            local buffs=ScriptUnit.has_extension(target,"buff_system")
            if buffs and buffs:has_buff_perk("ignore_death") then return end
        end
        if math.random()<.005 and remaining>amount then return math.ceil(remaining),owner end
    end
    local function confirmed(hp,mark,...)
        if mark and hp.dead then S.confirm_execution(mark) end
        return ...
    end
    -- The game copies GenericHealthExtension.add_damage onto
    -- RatOgreHealthExtension before VMF wraps it. Ogre and Stormfiend
    -- enter this copy directly. Troll and loot rat call super.
    local function apply_deathblow(next_method,hp,attacker,amount,...)
        local lethal,owner=deathblow(hp,attacker,amount,select(7,...))
        if not lethal or lethal<=amount then return next_method(hp,attacker,amount,...) end
        local mark=S.execution_mark and S.execution_mark(owner,hp.unit)
        -- Both hit paths have the same wire limit, but add_damage_network
        -- clamps instead of splitting. Keep every packet within the limit,
        -- preserving native invulnerability, phase gates and death handling.
        local limit=NetworkConstants.damage.max
        while lethal>limit do
            local before=hp:current_health()
            next_method(hp,attacker,limit,...)
            if hp.dead then return confirmed(hp,mark) end
            if not HEALTH_ALIVE[hp.unit] or hp:current_health()>=before then return end
            lethal=lethal-limit
        end
        return confirmed(hp,mark,next_method(hp,attacker,lethal,...))
    end
    mod:hook("GenericHealthExtension","add_damage",apply_deathblow)
    mod:hook("RatOgreHealthExtension","add_damage",apply_deathblow)

    -- Only a confirmed spear hit has an impact path. Retain the prior bleed
    -- state even for a killing hit, and never explode on newly applied bleed.
    mod:hook("DamageUtils","server_apply_hit",function(next,t,owner,target,zone,pos,dir,rag,source,power,profile,...)
        -- A bleed already on the target, or added directly by another
        -- effect, may tick without going through DamageUtils.apply_dot.
        if source=="dot_debuff" and profile and profile==DamageProfileTemplates.bleed
            and friendly_bleed(owner,target,select(11,...)) then return end
        if source=="skarrik_back_spike" and active() and career(owner) and enemy(owner,target) then
            local index,boost,crit,can_damage,can_stagger,blocked,broken,backstab,first=...
            local buff=ScriptUnit.has_extension(target,"buff_system")
            local immune=buff and (buff:has_buff_perk("invulnerable") or buff:has_buff_perk("invulnerable_ranged"))
            if can_damage and not blocked and not immune and power>0 then
                local wave=S.has_talent(owner,4,3)
                local burst=S.has_talent(owner,6,1) and bleeding(buff)
                if wave or burst then S.queue_spike_impact(owner,target,pos,dir,first,wave,burst) end
            end
        end
        return next(t,owner,target,zone,pos,dir,rag,source,power,profile,...)
    end)
end
