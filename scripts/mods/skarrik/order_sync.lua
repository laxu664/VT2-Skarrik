return function(mod,S)
    -- State is keyed by the actual player unit, bound to its session and spawn.
    -- Never serialize a VMF-local buff_templates index.
    local function weak() return setmetatable({},{__mode="k"}) end
    local base_duration,extension_cap=8,6
    local peers,shocks=weak(),weak()
    local revision,epoch,serial=0,0,0
    local function host() return Managers.player and Managers.player.is_server end
    local function time() return Managers.time:time("game") end
    local function int(n,min,max)
        return type(n)=="number" and n>=min and n<=(max or 2147483647) and n%1==0
    end
    local function resolve(u,id)
        if S.skill_exiting then return end
        local game=S.C and S.C.play_session()
        local storage=game and Managers.player and Managers.state.unit_storage
        if not storage then return end
        id=id or storage:go_id(u)
        if not int(id,0,65535) then return end
        local unit=storage:unit(id)
        if not unit or (u and unit~=u) or storage:go_id(unit)~=id or not GameSession.game_object_exists(game,id)
            or not Unit.alive(unit) then return end
        local ext=ScriptUnit.has_extension(unit,"career_system")
        local p=Managers.player:owner(unit)
        if not p or not ext or ext:career_name()~=S.name then return end
        local r=peers[unit]
        if not r or r.game~=game or r.storage~=storage or r.id~=id or r.ext~=ext then
            if host() then epoch=epoch+1 end
            r={game=game,storage=storage,id=id,ext=ext,key=host() and epoch or 0,version=0,ack=0,order=0,extra=0}
            peers[unit]=r
        end
        return unit,r,p
    end
    S.resolve_order_peer=resolve
    local function publish(u,r,peer)
        local p=Managers.player:owner(u)
        if not p then return end
        local owner=p:network_id()
        if not owner then return end
        local v=S.rack_record(u)
        local left=math.clamp((v.order_until or 0)-time(),0,base_duration+r.extra)
        revision=revision+1
        -- Append-only state. Existing order IDs, owner authentication and
        -- message positions stay intact. No client reports its own kills.
        mod:network_send("skarrik_state_r20",peer,r.id,r.key,revision,r.ack,v.skulls,r.order,left,owner,r.extra,
            v.progress,left>0 and v.order_floor or 0)
        if peer=="all" or peer==owner then r.bar_dirty=nil;r.next_bar=time()+.12 end
    end
    function S.sync_orders(peer)
        if not host() then return end
        for unit,r in pairs(peers) do
            local u,cur,p=resolve(unit)
            if u and cur==r and (S.order_active(u,time()) or (not p.local_player and not p.bot_player and p:network_id()==peer)) then
                publish(u,r,peer)
            end
        end
    end
    function S.reset_orders() peers,shocks=weak(),weak() end
    local function request(u,r,kind,n,input)
        local peer=Managers.mechanism and Managers.mechanism:server_peer_id()
        if not peer then return end
        serial=serial+1
        local t=time()
        r.probe_due=nil
        r.pending={id=serial,kind=kind,input=input,probe_at=t+.4,expires=t+3}
        mod:network_send("skarrik_command_r20",peer,r.id,r.key,serial,kind,n)
    end
    function S.forget_order(unit,destroy)
        shocks[unit]=nil
        local r=peers[unit]
        if not r then return end
        if destroy then peers[unit]=nil;return end
        local u,cur,p=resolve(unit)
        if u and cur==r then
            r.pending=nil
            if host() then
                epoch=epoch+1
                r.key,r.order,r.extra,r.issued_at=epoch,0,0,nil
                publish(unit,r,"all")
            elseif p.local_player and r.key>0 then
                request(u,r,"reset",0)
            end
        end
    end
    -- Advance the timeout even when the player never presses F again.
    -- A missing request may leave the host's acknowledgement below its ID.
    local function expire_pending(r,t)
        if r.pending and t>=r.pending.expires then
            r.pending=nil
            r.probe_due=true
        end
    end
    -- Only request a snapshot. Never replay the order or predict a payment.
    -- Use the existing roster clock and stop startup probes on the first state.
    function S.order_resync_due(t)
        if host() or S.skill_exiting then return false end
        local pm=Managers.player
        local p=pm and pm.local_player_safe and pm:local_player_safe(1)
        if not p or not p.local_player or p.bot_player or not p.player_unit then return false end
        local u,r=resolve(p.player_unit)
        if not u then return false end
        expire_pending(r,t)
        if r.probe_due then r.probe_due=nil;return true end
        local pending=r.pending
        if pending and pending.probe_at and t>=pending.probe_at then
            pending.probe_at=nil
            return true
        end
        if r.version==0 then
            -- VMF's peer dictionary can become ready after the native spawn.
            -- Three extra checks at about 0.5, 1.5 and 3.5 seconds.
            if not r.first_probe then
                r.first_probe,r.probe_step=t+.5,1
            elseif r.probe_step<=4 and t>=r.first_probe then
                r.first_probe,r.probe_step=t+r.probe_step,r.probe_step*2
                return true
            end
        end
        return false
    end
    function S.order_pending(unit,kind)
        local r=peers[unit]
        if r and r.pending then expire_pending(r,time()) end
        return r and r.pending~=nil and (not kind or r.pending.kind==kind)
    end
    function S.award_trophy(u,points,bonus)
        local unit,r,p=resolve(u)
        if not unit or not host() then return end
        local v=S.rack_record(unit)
        local before,progress=v.skulls,v.progress
        -- Catch up on ordinary team kills only when the stock and order are
        -- both empty. Read the host clock, not a possibly late HUD expiry.
        if before==0 and points==2 and not S.order_active(unit,time()) then points=4 end
        S.team_trophy(unit,points,bonus)
        if p.local_player or p.bot_player then return end
        if v.skulls~=before then
            publish(unit,r,p:network_id())
        elseif v.progress~=progress then
            r.bar_dirty=true
        end
    end
    -- Coalesce horde kills. Expire the host's remote power mirror even
    -- without any further command, death or local input on that player.
    function S.update_orders()
        if not next(peers) or S.skill_exiting or not host() then return end
        local now=time()
        for unit,r in pairs(peers) do
            local v=S.rack_record(unit)
            local expired=v.order_until and (now>=v.order_until or HEALTH_ALIVE and HEALTH_ALIVE[unit]==false)
            if expired or r.bar_dirty and now>=(r.next_bar or 0) then
                local u,cur,p=resolve(unit)
                if u and cur==r then
                    if expired then S.end_order(u,v) end
                    if r.bar_dirty and not p.local_player and not p.bot_player then publish(u,r,p:network_id()) end
                else
                    r.bar_dirty=nil
                end
            end
        end
    end
    local function activate(unit,r,t,input)
        local v=S.rack_record(unit)
        if v.skulls<1 or r.issued_at==t or not S.can_order(unit) then return false end
        -- Refresh the base clock without shortening a longer Press the Hunt
        -- timer. Count any carried time against the three 2s extensions.
        local left=math.clamp((v.order_until or 0)-t,base_duration,base_duration+extension_cap)
        r.issued_at=t
        v.order_floor=math.max(v.skulls,S.order_active(unit,t) and v.order_floor or 0)
        S.set_skulls(unit,v,v.skulls-1)
        r.order,r.extra=r.order+1,2*math.ceil((left-base_duration)/2)
        S.start_order(unit,t,input,left)
        shocks[unit]={peer=r,key=r.key,order=r.order}
        publish(unit,r,"all")
        return true
    end
    -- Resolve after the current frame, away from VMF network callbacks.
    -- Keep no temporary vectors or physics handles across frames.
    function S.flush_order_staggers()
        if not next(shocks) then return end
        local work=shocks
        shocks=weak()
        if S.skill_exiting or not host() or not S.C.play_session() then return end
        local t=time()
        for unit,job in pairs(work) do
            local u,r=resolve(unit)
            if u and r==job.peer and r.key==job.key and r.order==job.order
                and S.order_active(u,t) and S.can_order(u) then
                S.order_stagger(u,t)
                if S.muster_on_order then S.muster_on_order(u,r.key,r.order,t) end
                -- Only paid activations reach this job, never timer extensions or sync snapshots.
                S.order_voice(u)
            end
        end
    end
    -- The host credits a personal kill once, separately from trophy gains.
    -- Send cumulative seconds so even a lost intermediate update is harmless.
    function S.extend_order(unit)
        if not host() then return end
        local u,r,p=resolve(unit)
        local t=time()
        if not u or r.order==0 or r.extra>=extension_cap or not S.order_active(u,t) then return end
        r.extra=r.extra+2
        S.start_order(u,t,p.local_player,S.rack_record(u).order_until-t+2)
        publish(u,r,"all")
    end
    function S.request_order(unit,t,input)
        if S.order_pending(unit) or S.cast_pending(unit) then return end
        local u,r=resolve(unit)
        if not u or not S.owns_combat(u) or S.rack_record(u).skulls<1 or not S.can_order(u) then return end
        if host() then activate(u,r,t,input)
        elseif r.key>0 then request(u,r,"order",1,input) end
    end
    mod:network_register("skarrik_command_r20",function(sender,id,key,seq,kind,n)
        if not host() or not int(id,0,65535) or not int(key,1) or not int(seq,1) or not int(n,0,3)
            or not ((kind=="order" and n==1) or (kind=="reset" and n==0)) then return end
        local u,r,p=resolve(nil,id)
        if not u or p.local_player or p.bot_player or p:network_id()~=sender or key~=r.key or seq<=r.ack then return end
        r.ack=seq
        if kind=="reset" then S.clear_rack(u);return end
        if activate(u,r,time()) then return end
        publish(u,r,sender)
    end)
    mod:network_register("skarrik_state_r20",function(sender,id,key,ver,ack,n,order,left,owner,extra,progress,held)
        if extra==nil then extra=0 end
        if progress==nil then progress=0 end
        if held==nil then held=0 end
        if not int(progress,0,99) or not int(held,0,4) then return end
        if host() or not Managers.mechanism or sender~=Managers.mechanism:server_peer_id()
            or not int(id,0,65535) or not int(key,1) or not int(ver,1) or not int(ack,0) or not int(n,0,4)
            or not int(order,0) or not int(extra,0,extension_cap) or extra%2~=0
            or type(left)~="number" or not (left>=0 and left<=base_duration+extra) then return end
        local u,r,p=resolve(nil,id)
        if not u or not owner or p:network_id()~=owner or key<r.key or ver<=r.version then return end
        if key~=r.key then
            r.pending=nil;r.order=0;r.extra=0;r.key=key
            S.end_order(u,S.rack_record(u))
        elseif order<r.order or (order==r.order and extra<r.extra) then
            return
        end
        r.version=ver
        -- A valid new snapshot can itself satisfy the timeout refresh.
        expire_pending(r,time())
        r.probe_due=nil
        local pending=r.pending
        local v=S.rack_record(u)
        if not pending or ack>=pending.id then
            r.pending=nil
            if p.local_player then
                v.progress=progress
                local running=left>0 and order>0 and (order>r.order or extra>r.extra or S.order_active(u,time()))
                v.order_floor=running and held>0 and held or nil
                S.set_skulls(u,v,n)
            end
        end
        if left<=0 or order==0 then
            S.end_order(u,v)
        elseif order>r.order then
            local input=pending and ack==pending.id and pending.kind=="order" and pending.input
            S.start_order(u,time(),input or p.local_player,left)
        elseif extra>r.extra then
            local t=time()
            local remain=v.order_until and math.min(left,v.order_until-t+(extra-r.extra)) or left
            if remain>0 then S.start_order(u,t,p.local_player,remain) end
        elseif v.order_until then
            -- A repeated roster snapshot must not restart or lengthen the order.
            v.order_until=math.min(v.order_until,time()+left)
        end
        r.order,r.extra=order,extra
    end)
end
