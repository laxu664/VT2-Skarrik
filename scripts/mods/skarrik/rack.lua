return function(mod,S)
    local records=setmetatable({},{__mode="k"})
    local presses=setmetatable({},{__mode="k"})
    function S.owns_combat(unit)
        local player=Managers.player and Managers.player:owner(unit)
        return player and (player.local_player or player.bot_player and Managers.player.is_server)
    end
    local function record(unit)
        local v=records[unit]
        if not v then v={skulls=0,progress=0,icons={}};records[unit]=v end
        return v
    end
    function S.trophy_cap(unit)
        return S.has_talent(unit,5,2) and 4 or 3
    end
    local function hunt(unit,v,buff,p)
        -- Reconcile absolute host counts. A repeat snapshot or a fourth
        -- trophy cannot add a second copy or refresh a timed attack token.
        local stacks=math.max(v.skulls,v.order_floor or 0)
        local kind
        if stacks>0 and p then
            if p.local_player or p.bot_player and Managers.player.is_server then
                if S.has_talent(unit,2,3) then kind="skarrik_frenzy_"..stacks
                elseif stacks>=3 then kind="skarrik_hunt" end
            elseif Managers.player.is_server and stacks>=3 then kind="skarrik_hunt_power" end
        end
        if v.hunt_id and v.hunt_kind~=kind then
            buff:remove_buff(v.hunt_id,true)
            v.hunt_id,v.hunt_kind=nil,nil
        end
        if kind and not v.hunt_id then
            local id,added=buff:add_buff(kind)
            if id and added~=0 then v.hunt_id,v.hunt_kind=id,kind end
        end
        v.retry_speed=kind and not v.hunt_id
    end
    function S.refresh_trophy_bonuses(unit)
        local v=records[unit]
        if not v or S.skill_exiting or not Managers.player or not Unit.alive(unit) then return end
        local buff=ScriptUnit.has_extension(unit,"buff_system")
        if buff then hunt(unit,v,buff,Managers.player:owner(unit)) end
    end
    local function count(unit,v,n)
        if n>3 then n=math.min(n,S.trophy_cap(unit)) end
        v.skulls=n
        local p=Managers.player:owner(unit)
        local buff=ScriptUnit.has_extension(unit,"buff_system")
        if not buff then return end
        hunt(unit,v,buff,p)
        if not p or not p.local_player then return end
        while #v.icons>n do buff:remove_buff(table.remove(v.icons),true) end
        while #v.icons<n do
            local id,added=buff:add_buff("skarrik_trophy")
            if not id or added==0 then break end
            v.icons[#v.icons+1]=id
        end
    end
    S.rack_record=record
    S.set_skulls=count
    function S.reset_racks()
        -- An in-game disable leaves the native unit alive. Release our
        -- persistent buff IDs before losing their handles. During map exit
        -- BuffExtension:clear already owns this work, so never touch its world.
        if not S.skill_exiting and Managers.player and Managers.state and Managers.state.entity then
            for unit,v in pairs(records) do
                if Unit.alive(unit) then
                    count(unit,v,0)
                    S.end_order(unit,v)
                end
            end
        end
        records,presses=setmetatable({},{__mode="k"}),setmetatable({},{__mode="k"})
    end
    function S.clear_rack(unit,destroy)
        presses[unit]=nil
        if S.forget_flights then S.forget_flights(unit) end
        local v=records[unit]
        if v and not S.skill_exiting and Managers.player and Managers.state and Managers.state.entity and Unit.alive(unit) then
            count(unit,v,0)
            S.end_order(unit,v)
        end
        records[unit]=nil
        S.forget_order(unit,destroy)
        if destroy then S.clear_skill_jobs(unit) end
    end
    function S.order_active(unit,t)
        local v=records[unit]
        return v and t<(v.order_until or 0)
    end
    local function timer(buff,id)
        local current=id and buff.get_buff_by_id and buff:get_buff_by_id(id)
        if current and not current.removed and not current.is_stale and current.template
            and current.template.name=="skarrik_war_order" then return current end
    end
    local function clear_icon(unit,v)
        local buff=v.order_icon and ScriptUnit.has_extension(unit,"buff_system")
        if buff and (not buff.get_buff_by_id or timer(buff,v.order_icon)) then
            buff:remove_buff(v.order_icon,true)
        end
        v.order_icon=nil
    end
    function S.end_order(unit,v)
        v.order_until,v.order_since=nil,nil
        clear_icon(unit,v)
        if v.order_floor then
            v.order_floor=nil
            if Unit.alive(unit) and Managers.player then
                local buff=ScriptUnit.has_extension(unit,"buff_system")
                if buff then hunt(unit,v,buff,Managers.player:owner(unit)) end
            end
        end
    end
    -- Only an actual release below the threshold may enter the stock wield
    -- selector. A long gesture is finished even when the order was refused.
    local hold_time=.30
    local function valid_slot(slot)
        return slot=="slot_melee" or slot=="slot_ranged" or slot=="slot_career_skill_weapon"
    end
    local function accepts_input(input)
        return input and input.enabled~=false and not (input.is_input_blocked and input:is_input_blocked())
    end
    function S.can_order(unit)
        local status=ScriptUnit.has_extension(unit,"status_system")
        if not status or status:is_dead() or status:is_disabled() then return false end
        local buff=ScriptUnit.has_extension(unit,"buff_system")
        return buff and not (buff.has_buff_perk and buff:has_buff_perk("disable_career_ability"))
    end
    -- The VMF hotkey is an edge, never a synthetic career press. Resolve it
    -- on the player's next input tick, alongside the F hold and its buffers.
    mod.skarrik_issue_order=function()
        if S.skill_exiting or not S.C or not Managers.player or not S.C.play_session() then return end
        local p=Managers.player:local_player_safe(1)
        local unit=p and p.local_player and not p.bot_player and p.player_unit
        local v=unit and records[unit]
        if not v or v.skulls<1 or not Unit.alive(unit) or S.order_pending(unit) or not S.can_order(unit) then return end
        local inv=ScriptUnit.has_extension(unit,"inventory_system")
        local slot=inv and inv:get_wielded_slot_name()
        local input=ScriptUnit.has_extension(unit,"input_system")
        if not valid_slot(slot) or not accepts_input(input) then return end
        v.quick={at=Managers.time:time("game"),slot=slot,input=input}
    end
    function S.clear_career_buffer(input)
        if input.buffer_key=="action_career" then
            input.buffer_key,input.input_buffer,input.input_buffer_timer=nil,nil,0
        end
        if input.new_buffer_key=="action_career" then
            input.new_buffer_key,input.new_input_buffer,input.new_input_buffer_timer=nil,nil,0
            input.new_buffer_key_doubleclick_window=nil
        end
    end
    mod:hook("PlayerInputExtension","get",function(next,input,key,consume,...)
        if key~="action_career" or input.skarrik_tap==nil then return next(input,key,consume,...) end
        local tap=input.skarrik_tap
        if consume then input.skarrik_tap=false end
        if tap and tap==records[input.unit] and input.enabled and not input:is_input_blocked() then return true end
    end)
    function S.command_tick(unit,t,input)
        input=input or ScriptUnit.has_extension(unit,"input_system")
        local prior=records[unit]
        local quick=prior and prior.quick
        if quick then prior.quick=nil end
        if not input then presses[unit]=nil;return end
        -- Read the raw edge once, before the weapon state machine and its
        -- two chain/buffer paths. Other careers keep every native binding.
        input.skarrik_tap=nil
        if S.skill_exiting or not S.owns_combat(unit) then presses[unit]=nil;return end
        local talent=ScriptUnit.has_extension(unit,"talent_system")
        if not talent or talent._career_name~=S.name then presses[unit]=nil;return end
        local pressed=input:get("action_career")
        input.skarrik_tap=false
        local v=record(unit)
        local inv=ScriptUnit.has_extension(unit,"inventory_system")
        local status=ScriptUnit.has_extension(unit,"status_system")
        local slot=inv and inv:get_wielded_slot_name()
        local dead=status and status:is_dead()
        if v.order_until and (t>=v.order_until or dead) then S.end_order(unit,v) end
        -- A frozen unit can reject an add. Retry on the first live input
        -- without granting another trophy or reissuing a command.
        if (v.skulls>0 or v.order_floor) and v.retry_speed and not dead then count(unit,v,v.skulls) end
        if not status or dead or status:is_disabled()
            or not valid_slot(slot) or not accepts_input(input) then
            S.clear_career_buffer(input)
            presses[unit]=nil
            return
        end
        if v.tap_slot~=slot then S.clear_career_buffer(input) end
        local p=presses[unit]
        if pressed and not p then
            S.clear_career_buffer(input)
            p={slot=slot,start=t,can_issue=v.skulls>0}
            presses[unit]=p
        end
        if quick and input==quick.input and slot==quick.slot and t>=quick.at and t-quick.at<=.2
            and v.skulls>0 and (not p or not p.done) then
            -- A simultaneous F gesture is finished, even if its release is
            -- in this same update. Do not leak a tap or spend two trophies.
            if p then p.done=true end
            S.clear_career_buffer(input)
            S.request_order(unit,t,true)
        end
        if not p then return end
        local up=input:get("action_career_release")
        if p.slot~=slot or t<p.start or not (pressed or up or input:get("action_career_hold")) then
            presses[unit]=nil
            return
        end
        if up then presses[unit]=nil end
        if p.done then return end
        if t-p.start>=hold_time-.000001 then
            p.done=true
            S.clear_career_buffer(input)
            if p.can_issue and v.skulls>0 then
                S.request_order(unit,t,true)
            end
        elseif up then
            input.skarrik_tap=v
            v.tap_slot=slot
            -- The native add_buffer queries the raw keyboard press, which is
            -- already up. Replay only a tap across the native recovery gate.
            local window=input.input_buffer_user_setting
            local priority=input.priority_input
            if window and window>0 and priority and not priority[input.buffer_key]
                and not input.new_buffer_key then
                input.new_buffer_key,input.new_input_buffer="action_career",true
                input.new_input_buffer_timer,input.new_buffer_key_doubleclick_window=window,0
            end
        end
    end
    mod:hook_safe("PlayerInputExtension","update",function(input,unit,_,dt,context,t)
        S.command_tick(unit,t,input)
    end)
    function S.start_order(unit,t,input,left)
        local v=record(unit)
        local since=S.order_active(unit,t) and v.order_since or t
        v.order_since,v.order_until=since,t+left
        local p=input and S.owns_combat(unit) and Managers.player:owner(unit)
        local buff=p and p.local_player and ScriptUnit.has_extension(unit,"buff_system")
        if not buff then clear_icon(unit,v);return end
        -- BuffUI tracks the buff object and retains its original sort key.
        -- Refresh the same timer so a stale widget cannot hide a renewal.
        local current=timer(buff,v.order_icon)
        if current then
            buff:_refresh_duration(current,t,left,v.order_until,nil,current.template)
            return
        end
        clear_icon(unit,v)
        local id,added=buff:add_buff("skarrik_war_order",{external_optional_duration=left})
        if id and added~=0 then v.order_icon=id end
    end
    -- The original slayer view uses a vignette and a full-screen grading map.
    -- Amber falloff begins at radius 0.409 in normalized UVs. Keep the centre free of grading.
    -- The engine rebuilds this table every frame, even on player changes.
    mod:hook_safe("MoodHandler","update_environment_variables",function(handler)
        local camera=Managers.state and Managers.state.camera
        if S.skill_exiting or not camera or camera.mood_handler~=handler or not handler.world
            or handler.current_mood~="default" or handler.environment_weight_remainder~=1 then return end
        local vars=handler.environment_variables_to_set
        local types=handler.environment_variables_type_map
        if not vars or next(vars) or not types or types.vignette_color~="vector3"
            or types.vignette_scale_falloff_opacity~="vector3" or types.vignette_enabled~="scalar" then return end
        local p=Managers.player and Managers.player:local_player_safe(1)
        local unit=p and p.local_player and not p.bot_player and p.player_unit
        local v=unit and records[unit]
        if not v or not v.order_until or not v.order_since or not Unit.alive(unit) then return end
        local t=Managers.time:time("game")
        local weight=math.min(1,(t-v.order_since)/.32,(v.order_until-t)/.25)
        if weight<=0 or not S.C.play_session() then return end
        local career=ScriptUnit.has_extension(unit,"career_system")
        local view=ScriptUnit.has_extension(unit,"first_person_system")
        local status=ScriptUnit.has_extension(unit,"status_system")
        if not career or career:career_name()~=S.name or not view or not view:first_person_mode_active()
            or not status or status:is_dead() or status:is_disabled() then return end
        local edge=Vector3Box(2.94*weight,5.45*weight,.99*weight)
        local tint=Vector3Box(1.0*weight,.58*weight,.025*weight)
        vars.vignette_scale_falloff_opacity=edge
        vars.vignette_color=tint
        vars.vignette_enabled=weight
        handler.environment_weight_remainder=1-weight
        if S.draw_order_view then S.draw_order_view(unit,handler.world,weight) end
    end)
    -- One slot in the native BuffUI. Kill progress is authoritative and
    -- discrete: an idle frame must never advance a synthetic countdown.
    local meter="skarrik_trophy_progress"
    function S.trophy_display(unit)
        local v=records[unit]
        if not v or (v.skulls==0 and v.progress==0) or S.skill_exiting or not Unit.alive(unit)
            or not S.C or not S.C.play_session() then return end
        local p=Managers.player and Managers.player:owner(unit)
        if not p or not p.local_player or p.bot_player or p.player_unit~=unit then return end
        local status=ScriptUnit.has_extension(unit,"status_system")
        local career=ScriptUnit.has_extension(unit,"career_system")
        if career and career:career_name()==S.name and status and not status:is_dead() then return v end
    end
    -- The stock count hides a single stack. A partially filled icon with
    -- zero charges must be distinguishable from one with a ready charge.
    -- Only clone the two count checks, never edit the shared UI definition.
    local function show_count(content) return content.stack_count>0 end
    local function own_count_passes(w)
        local passes=w.element.passes
        if not passes or w.skarrik_passes then return end
        local private=table.shallow_copy(passes)
        for i,pass in ipairs(passes) do
            if pass.pass_type=="text" and pass.text_id=="stack_count" then
                private[i]=table.shallow_copy(pass)
                private[i].content_check_function=show_count
            end
        end
        w.skarrik_passes,w.element.passes=passes,private
    end
    mod:hook("BuffUI","_remove_buff",function(next,ui,index,...)
        local w=ui._active_buff_widgets and ui._active_buff_widgets[index]
        if w and w.skarrik_passes then
            w.element.passes,w.skarrik_passes,w.skarrik_count=w.skarrik_passes,nil,nil
        end
        return next(ui,index,...)
    end)
    -- BuffUI can restore both cooldown shaders on any sync or widget reuse.
    -- Keep the exposed icon in colour and desaturate only the unfilled mask.
    local function meter_style(ui,w,progress,count)
        local c,style=w.content,w.style
        local partial=progress<1
        if c.progress~=progress or w.skarrik_count~=count or style.texture_icon_bg.saturated~=false
            or style.texture_icon.saturated~=partial then
            c.progress,w.skarrik_count=progress,count
            style.texture_icon_bg.saturated=false
            style.texture_icon.saturated=partial
            w.element.dirty,ui._dirty=true,true
        end
    end
    -- A native, icon-only passive on the owner's bar. The host supplies
    -- the active summon clock. Rescue squads never touch this meter.
    local function sync_guard_meter(ui)
        local w=ui._buff_name_to_widget and ui._buff_name_to_widget.skarrik_muster_timer
        if not w or not w.content or w.content.name~="skarrik_muster_timer" then return end
        local u=ui._is_spectator and ui._spectated_player_unit or ui._player and ui._player.player_unit
        local remaining,duration=S.guard_timer(u)
        if not remaining then return end
        -- The original text and shadow passes hide a single passive stack.
        w.content.stack_count=1
        meter_style(ui,w,1-math.clamp(remaining/duration,0,1))
    end
    mod:hook_safe("BuffUI","_sync_buffs",function(ui)
        if S.guard_timer then sync_guard_meter(ui) end
        local w=ui._buff_name_to_widget and ui._buff_name_to_widget[meter]
        if not w or not w.content or w.content.name~=meter then return end
        local unit=ui._is_spectator and ui._spectated_player_unit or ui._player and ui._player.player_unit
        local v=unit and records[unit]
        if not v then return end
        local c=w.content
        local full=v.skulls>=S.trophy_cap(unit)
        local progress=full and 1 or v.progress/100
        -- The native pass counter resets every sync. Do not touch real
        -- buff stacks, durations, or the separate timed order.
        c.stack_count=v.skulls
        own_count_passes(w)
        meter_style(ui,w,progress,v.skulls)
    end)
    -- The host stores integer percentage points. Reaching the cap freezes
    -- the exact remainder. The personal 25-2 bonus is a separate real award.
    function S.team_trophy(unit,points,bonus)
        local v=record(unit)
        local cap=S.trophy_cap(unit)
        if v.skulls>=cap then
            if v.retry_speed then count(unit,v,v.skulls) end
            return
        end
        local value=v.progress+points
        local earned=value>=100 and 1 or 0
        v.progress=value-100*earned
        local gain=math.min(cap-v.skulls,earned+(bonus and 1 or 0))
        if gain==0 then return end
        count(unit,v,v.skulls+gain)
        if S.has_talent(unit,1,2) then
            for i=1,gain do S.blood_health(unit,10) end
        end
    end
end
