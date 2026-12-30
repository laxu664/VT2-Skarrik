return function(mod,S)
    -- Owner-selected colours. A body's original gradient depends on its unit;
    -- never tint the host soldier, a breed definition, or a shared material.
    local body="skarrik_body_paint"
    local guard="skarrik_guard_paint"
    local paths="textures/skarrik/cloth/"
    local stock="units/beings/enemies/textures/tint_atlas"
    local originals={
        warlord=stock.."_stormvermin",
        skaven_storm_vermin=stock.."_stormvermin",
        skaven_storm_vermin_with_shield=stock.."_stormvermin",
        skaven_slave=stock,
        skaven_plague_monk=stock,
    }
    -- The visible edge stays lighter than the fabric. No change to the
    -- separate red focus-target outline, ping priority, or ally template.
    local edges={
        blood={255,255,123,91},iron={255,163,186,209},bone={255,255,242,196},
        plague={255,152,234,65},blue={255,76,175,255},purple={255,188,129,255},
        bronze={255,250,175,65},pink={255,255,139,196},
    }
    -- Only palette indices travel. The host identifies each contributor from
    -- the VMF sender. Reuse the roster heartbeat, including in the Keep.
    local names={"original","blood","iron","bone","plague","blue","purple","bronze","pink"}
    local index={}
    for i,key in ipairs(names) do index[key]=i-1 end
    local function choice(id) return index[mod:get(id)] or 0 end
    local function mine() return choice(body)*9+choice(guard) end
    local peers,colours={},{}
    local request,version,received,tries=0,0,0,0
    local pending,refresh,changed,token=true,false,false,nil
    local function peer_id(id) return type(id)=="string" and #id>0 and #id<=64 end
    local function number(x,limit)
        return type(x)=="number" and x>=0 and x<=limit and x%1==0
    end
    local function me() return Network and Network.peer_id and Network.peer_id() end
    local function palette(record,coat)
        local peer=record.dye_peer
        if coat then
            if record.preview then return names[choice(body)+1] end
            local pm=Managers.player
            local p=pm and record.owner and Unit.alive(record.owner) and pm:owner(record.owner)
            if not p or p.bot_player then return "original" end
            if p.local_player then return names[choice(body)+1] end
            peer=p.network_id and p:network_id() or p.peer_id
        elseif record.dye_local or (peer and peer==me()) then
            return names[choice(guard)+1]
        end
        local code=colours[peer] or 0
        return names[(coat and math.floor(code/9) or code%9)+1]
    end
    function S.reset_dyes()
        peers,colours={},{}
        received,token,pending,refresh,changed,tries=0,nil,true,true,false,0
    end
    function S.forget_dyes(peer)
        if not peer then return end
        if peers[peer] then changed=true;peers[peer]=nil end
        if colours[peer] then colours[peer]=nil;refresh=true end
    end
    local function player(peer)
        local pm=Managers.player
        local p=pm.player_from_peer_id and pm:player_from_peer_id(peer)
        if p and not p.local_player and not p.bot_player and p.network_id and p:network_id()==peer then return p end
    end
    function S.accept_dyes(sender,epoch,seq,code)
        if not Managers.player.is_server or not peer_id(sender) or not number(epoch,2147483647)
            or not number(seq,2147483647) or not number(code,80) or not player(sender) then return end
        local r=peers[sender]
        if r and (epoch<r.epoch or (epoch==r.epoch and seq<=r.seq)) then return end
        peers[sender]={epoch=epoch,seq=seq,reply=true}
        if (colours[sender] or 0)~=code then
            colours[sender]=code
            refresh,changed=true,true
        end
    end
    -- A complete replacement instead of a delta heals missed joins, changes
    -- back to stock and departures. Never copy a remote value into VMF settings.
    mod:network_register("skarrik_dyes_r101",function(sender,epoch,seq,coat_and_guards,...)
        if not token or token~=epoch or not peer_id(sender) or not S.warband_active()
            or Managers.player.is_server or not Managers.mechanism or sender~=Managers.mechanism:server_peer_id()
            or not number(seq,2147483647) or seq<=received or not number(coat_and_guards,80) then return end
        local count=select("#",...)
        if count>14 or count%2~=0 then return end
        local current={[sender]=coat_and_guards}
        for i=1,count,2 do
            local id,code=select(i,...)
            if not peer_id(id) or current[id] or id==me() or not number(code,80) then return end
            current[id]=code
        end
        received=seq
        for k,c in pairs(colours) do if current[k]~=c then refresh=true end end
        for k,c in pairs(current) do if colours[k]~=c then refresh=true end end
        colours=current
    end)
    function S.dye_roster(peer,epoch,level)
        token=epoch
        request=request+1
        tries=tries+1
        pending=false
        mod:network_send("skarrik_roster_r7",peer,false,epoch,level or false,97,request,mine())
        -- In the Keep there is no duty snapshot. Allow for a VMF dictionary
        -- that finishes syncing after the player unit has already spawned.
        return received==0 and tries<3
    end
    function S.dye_tick()
        if refresh then
            refresh=false
            S.refresh_warlord_dye()
            S.refresh_guard_dye()
        end
        if not Managers.player.is_server then return pending end
        for id,r in pairs(peers) do
            if not player(id) then S.forget_dyes(id) end
        end
        for id,r in pairs(peers) do
            if changed or r.reply then
                local extra={}
                for owner,code in pairs(colours) do
                    if owner~=id and code~=0 and peers[owner] then
                        extra[#extra+1]=owner;extra[#extra+1]=code
                    end
                end
                version=version+1
                mod:network_send("skarrik_dyes_r101",id,r.epoch,version,mine(),unpack(extra))
                r.reply=nil
            end
        end
        changed=false
    end
    function S.guard_edge(record)
        local rgba=edges[palette(record,false)]
        if not rgba then return OutlineSettings.colors.ally end
        return {color=rgba,pulsate=false,pulse_multiplier=0}
    end

    local slot,sampler="mtr_outfit","gradient_atlas_cb79f20d"
    local function apply(u,record,breed,clear)
        local source=originals[breed]
        if not source or not u or not Unit.alive(u) then return end
        local key=clear and "original" or palette(record,breed=="warlord")
        local path=key~="original" and paths..key or nil
        if record.dye==path then return end
        if not (Material and Material.set_texture and Mesh and Mesh.has_material and Mesh.material
            and Unit.mesh and Unit.num_meshes and Application and Application.can_get) then return end
        -- Do not apply an override unless we can restore this exact material.
        if not Application.can_get("texture",source) or (path and not Application.can_get("texture",path)) then return end
        local seen={}
        for i=0,Unit.num_meshes(u)-1 do
            local mesh=Unit.mesh(u,i)
            if mesh and Mesh.has_material(mesh,slot) then
                local mat=Mesh.material(mesh,slot)
                if mat and not seen[mat] then
                    Material.set_texture(mat,sampler,path or source)
                    seen[mat]=true
                    record.dye=path
                end
            end
        end
    end
    function S.dye_cloth(u,record,breed,clear)
        -- No retained mesh/material handles across freezes or scene changes.
        local ok,err=pcall(apply,u,record,breed,clear)
        if not ok and not S.dye_error then
            S.dye_error=tostring(err)
            mod:warning("Cloth colour unavailable: %s",S.dye_error)
        end
    end
    local previous=mod.on_setting_changed
    mod.on_setting_changed=function(id,...)
        if id==body or id==guard then pending,changed=true,true end
    if id==body then S.refresh_warlord_dye()
        elseif id==guard then S.refresh_guard_dye() end
        if previous then return previous(id,...) end
    end

    -- Keep VMF's selection, labels and mouse handlers. As in Chaos Warrior,
    -- move each hit area with its label and fit the popup in the scrolled mask.
    local rows=setmetatable({},{__mode="kv"})
    local function grid(widget,...)
        local content=widget and widget.content
        local popup=content and content.popup_menu_widget
        local style=popup and popup.style
        local bg=style and style.background
        if not (bg and bg.size and bg.offset and content.options_texts and #content.options_texts==9) then return widget,... end
        for i=1,9 do
            local hit,label=style["hotspot"..i],style["text"..i]
            if not (hit and hit.offset and hit.size and label and label.offset) then return widget,... end
        end
        local w,h=174,35
        local x=bg.offset[1]+bg.size[1]-3*w
        local y=bg.offset[2]+bg.size[2]
        bg.size[1],bg.size[2]=3*w,3*h
        bg.offset[1],bg.offset[2]=x,y-3*h
        for i=1,9 do
            local hit,label=style["hotspot"..i],style["text"..i]
            local left=x+((i-1)%3)*w
            local bottom=y-math.ceil(i/3)*h
            hit.offset[1],hit.offset[2]=left,bottom
            hit.size[1],hit.size[2]=w,h
            label.offset[1],label.offset[2]=left+w/2,bottom
        end
        rows[content]=widget
        return widget,...
    end
    -- Long property lists need the same clipping bounds as the paint picker,
    -- but retain the native one-column layout and click targets.
    local function track(widget,...)
        if widget and widget.content then rows[widget.content]=widget end
        return widget,...
    end
    mod:hook("VMFOptionsView","initialize_dropdown_widget",function(next,view,def,...)
        if def and def.mod_name=="skarrik" then
            local fit=S.fit_option
            if def.setting_id==body or def.setting_id==guard then
                if fit then return fit(grid(next(view,def,...))) end
                return grid(next(view,def,...))
            end
            if S.property_owner and S.property_owner[def.setting_id] then
                if fit then return fit(track(next(view,def,...))) end
                return track(next(view,def,...))
            end
            if fit then return fit(next(view,def,...)) end
        end
        return next(view,def,...)
    end)
    local function restore(row,popup,...)
        popup.offset[2]=row.offset[2]
        return ...
    end
    mod:hook("VMFOptionsView","callback_draw_dropdown_menu",function(next,view,content,...)
        local row=rows[content]
        local popup=row and content.popup_menu_widget
        local graph,list=view.ui_scenegraph,view.settings_list_scenegraph_id_start
        local mask=graph and graph.sg_settings_list_mask
        if not (popup and popup.offset and row.offset and list and mask and mask.size and graph[list]
            and UISceneGraph and UISceneGraph.get_world_position) then return next(view,content,...) end
        local origin=UISceneGraph.get_world_position(graph,list)[2]+row.offset[2]
        local lower=UISceneGraph.get_world_position(graph,"sg_settings_list_mask")[2]+5
        local bg=popup.style and popup.style.background
        if not bg or not bg.size or not bg.offset then return next(view,content,...) end
        local upper=lower+mask.size[2]-10-bg.size[2]
        local bottom=origin+bg.offset[2]
        local border=row.style and row.style.border_top
        local above=border and origin+border.offset[2]+border.size[2]
        local y=bottom<lower and above and above<=upper and above or bottom
        popup.offset[2]=row.offset[2]+(math.max(lower,math.min(y,upper))-bottom)
        return restore(row,popup,next(view,content,...))
    end)
end
