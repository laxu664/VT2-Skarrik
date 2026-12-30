return function(mod,S)
    -- The native first-person driver retains camera, animation and action
    -- ownership. The rat mesh has its own skin, fur and forearm armour.
    local claws=mod:dofile("scripts/mods/skarrik/claw_links")
    S.claw_package=claws.model
    S.arm_tracks=mod:dofile("scripts/mods/skarrik/arm_poses")
    local function live(u) return u and Unit.alive(u) end
    local maps={
        {"texture_map_c0ba2942","df"},{"texture_map_59cd86b9","nm"},{"texture_map_0205ba86","ma"},
    }
    local texture_root="units/weapons/enemy/wpn_skaven_set/textures/wpn_skaven_set_"
    -- Enemy metal is rendered in world projection. Bind a retail first-person
    -- material on these three instances only, then restore the rat texture set.
    local function fit_metal(u,mesh)
        if not (Unit.set_material and Mesh and Mesh.material and Material and Material.set_texture) then return false end
        if Application and Application.can_get then
            if not Application.can_get("material",S.fp_metal) then return false end
            for _,row in ipairs(maps) do
                if not Application.can_get("texture",texture_root..row[2]) then return false end
            end
        end
        local target=Unit.mesh(u,mesh)
        if Mesh.has_material and not Mesh.has_material(target,"wpn_skaven_set") then return false end
        if Mesh.num_materials and Mesh.num_materials(target)~=1 then return false end
        Unit.set_material(u,"wpn_skaven_set",S.fp_metal)
        local material=Mesh.material(Unit.mesh(u,mesh),0)
        for _,row in ipairs(maps) do Material.set_texture(material,row[1],texture_root..row[2]) end
        return true
    end
    local function attach(fp,name,socket,mesh)
        local u=World.spawn_unit(fp.world,name)
        fp.units[#fp.units+1]=u
        Unit.set_unit_visibility(u,false)
        S.disable_cosmetic_physics(u)
        if Unit.set_unit_culling then Unit.set_unit_culling(u,false) end
        World.link_unit(fp.world,u,0,fp.driver,Unit.node(fp.driver,socket))
        Unit.set_local_position(u,0,Vector3.zero())
        Unit.set_local_rotation(u,0,Quaternion.identity())
        if mesh then
            local ok,fitted=pcall(fit_metal,u,mesh)
            if ok and fitted then fp.metal=fp.metal+1
            elseif not ok then
                Unit.set_material(u,"wpn_skaven_set","units/weapons/enemy/wpn_skaven_set/wpn_skaven_set")
                mod:info("Skarrik FP metal fallback %s",tostring(fitted))
            end
            if mesh=="g_sword" then
                -- Idle and guard use non-mirrored wrist rotations. Center
                -- the guard on the knuckles of each fitted claw separately.
                local left=socket=="j_leftweaponattach"
                Unit.set_local_scale(u,0,Vector3(.82,.82,.92))
                Unit.set_local_position(u,0,left and Vector3(-.011,-.005,0) or Vector3(.011,-.008,0))
            else
                Unit.set_local_scale(u,0,Vector3(.94,.94,.97))
                Unit.set_local_position(u,0,Vector3(.001,.002,0))
            end
        end
        return {unit=u,mesh=mesh,visible=false}
    end
    local function show(item,on)
        if item.visible==on then return end
        local u=item.unit
        Unit.set_unit_visibility(u,on)
        if on and item.mesh then
            for i=0,Unit.num_meshes(u)-1 do
                Unit.set_mesh_visibility(u,i,false,"default")
                Unit.set_mesh_visibility(u,i,false,"shadow_caster")
            end
            Unit.set_mesh_visibility(u,item.mesh,true,"default")
        end
        item.visible=on
    end
    local function spear(fp,on)
        if fp.stave.visible==on then return end
        show(fp.stave,on)
        S.trophy_visibility(fp.trophy,on)
        S.trophy_visibility(fp.lower_trophy,on)
    end
    local function bind_claws(fp)
        local driver,world=fp.driver,fp.world
        if Application and Application.can_get and not Application.can_get("unit",claws.model) then
            error("Skaven first-person mesh was not loaded")
        end
        local u=World.spawn_unit(world,claws.model)
        fp.units[#fp.units+1]=u
        Unit.set_unit_visibility(u,false)
        S.disable_cosmetic_physics(u)
        if Unit.set_unit_culling then Unit.set_unit_culling(u,false) end
        for _,row in ipairs(claws.bones) do
            local name=row[1]
            if not Unit.has_node(driver,name) or not Unit.has_node(u,name) then
                error("Missing first-person joint "..name)
            end
        end
        -- Only owned child nodes are changed. Every link crosses two units,
        -- so the root can never become its own parent.
        World.link_unit(world,u,0,driver,0)
        Unit.set_local_position(u,0,Vector3.zero())
        Unit.set_local_rotation(u,0,Quaternion.identity())
        for _,row in ipairs(claws.bones) do
            local dst,k=Unit.node(u,row[1]),row[2]
            World.link_unit(world,u,dst,driver,Unit.node(driver,row[1]))
            Unit.set_local_position(u,dst,Vector3.zero())
            Unit.set_local_rotation(u,dst,Quaternion.from_elements(row[3],row[4],row[5],row[6]))
            Unit.set_local_scale(u,dst,Vector3(k,k,k))
        end
        return {unit=u,visible=false}
    end
    local function build(r,driver,hands)
        local fp={world=r.world,units={},driver=driver,hands=hands,carriers={},metal=0}
        r.fp=fp
        fp.halberd=attach(fp,S.models[2],"j_rightweaponattach","g_halberd")
        fp.right=attach(fp,S.models[3],"j_rightweaponattach","g_sword")
        fp.left=attach(fp,S.models[4],"j_leftweaponattach","g_sword")
        fp.stave=attach(fp,S.spike_model,"j_rightweaponattach")
        fp.claws=bind_claws(fp)
        fp.trophy=World.spawn_unit(fp.world,S.trophy_model)
        fp.units[#fp.units+1]=fp.trophy
        fp.lower_trophy=World.spawn_unit(fp.world,S.trophy_model)
        fp.units[#fp.units+1]=fp.lower_trophy
        S.fit_stave(fp.stave.unit,true)
        local top=S.mount_trophy(fp.world,fp.trophy,driver,true,true)
        local bottom=S.mount_trophy(fp.world,fp.lower_trophy,driver,true,false)
        fp.surface_count=(top and 1 or 0)+(bottom and 1 or 0)
        -- Do not mask the donor until every skinned bone has been attached.
        S.hide_native(r,hands)
        return fp
    end
    -- The career slot has no ammo extension. The javelin graph still uses
    -- ammo_count to blend idle, walk and sprint between occupied and empty hands.
    -- Set a visual value on this instance only, not the player's cached variables.
    local function hold_stave(view,driver)
        if view._current_state_machine~=S.spike_graph or not live(driver)
            or not Unit.has_animation_state_machine(driver)
            or not Unit.animation_has_variable(driver,"ammo_count") then return end
        local id=Unit.animation_find_variable(driver,"ammo_count")
        if id and Unit.animation_get_variable(driver,id)<1 then
            Unit.animation_set_variable(driver,id,1)
        end
    end
    mod:hook_safe("PlayerUnitFirstPerson","set_state_machine",function(view,graph)
        if graph~=S.spike_graph or not live(view.unit) then return end
        local career=ScriptUnit.has_extension(view.unit,"career_system")
        if career and career._career_name==S.name then hold_stave(view,view.first_person_unit) end
    end)
    -- Allow the native hand graph to emit exactly one set of slash / stab arcs.
    -- Hidden donors stay masked. Never turn on trails the user disabled.
    local function trails(u,state,allow)
        if not live(u) or not Unit.get_data or not Unit.set_data then return end
        local now=Unit.get_data(u,"trails_enabled")
        if now==nil then return end
        if state.requested==nil or now~=state.applied then state.requested=now end
        local desired=allow and state.requested or false
        if now~=desired then Unit.set_data(u,"trails_enabled",desired) end
        state.applied=desired
    end
    local function restore(u,state)
        if state.requested~=nil and live(u) and Unit.get_data(u,"trails_enabled")==state.applied then
            Unit.set_data(u,"trails_enabled",state.requested)
        end
        state.requested,state.applied=nil,nil
    end
    local function release(r,fp,u,entry)
        restore(u,entry)
        S.release_hidden(r,u)
        fp.carriers[u]=nil
    end
    local function mask(r,fp,u)
        if not live(u) or u==fp.hands or u==fp.driver then return end
        local entry=fp.carriers[u]
        if not entry then
            S.hide_native(r,u)
            entry={}
            fp.carriers[u]=entry
        end
        trails(u,entry,false)
    end
    local function matches(item,u)
        return item and (item.left_unit_1p==u or item.right_unit_1p==u)
    end
    local function keep_masked(r,fp,slots,slot)
        if not slots then return end
        local current=(slot=="slot_melee" or slot=="slot_ranged") and slots[slot]
        if current then
            mask(r,fp,current.left_unit_1p)
            mask(r,fp,current.right_unit_1p)
        end
        for u,entry in pairs(fp.carriers) do
            if not live(u) or not (matches(slots.slot_melee,u) or matches(slots.slot_ranged,u)) then
                release(r,fp,u,entry)
            elseif not matches(current,u) then mask(r,fp,u) end
        end
    end
    function S.remove_first(r)
        local fp=r.fp
        if not fp then return end
        restore(fp.driver,fp)
        for u,entry in pairs(fp.carriers) do release(r,fp,u,entry) end
        if fp.claws then S.release_hidden(r,fp.hands) end
        for i=#fp.units,1,-1 do
            local u=fp.units[i]
            if live(u) then World.destroy_unit(r.world,u) end
        end
        r.fp=nil
    end
    local function pause(r,suppress)
        local fp=r.fp
        if not fp then return end
        if suppress then trails(fp.driver,fp,false) else restore(fp.driver,fp) end
        show(fp.halberd,false);show(fp.left,false);show(fp.right,false);spear(fp,false)
    end
    -- Work exclusively on our linked cosmetic children. A common displacement
    -- in view space keeps each finger and both trophies locked to the grip.
    local function bind_push(fp)
        local links={}
        local function link(u,node,parent,weight)
            links[#links+1]={u=u,node=node,src=Unit.node(fp.driver,parent),
                rest=Vector3Box(Unit.local_position(u,node)),weight=weight,left=parent:find("left",1,true)~=nil}
        end
        for _,bone in ipairs(claws.bones) do
            local name=bone[1]
            local weight=name:find("forearm") and .79 or name:find("arm") and .36 or 1
            link(fp.claws.unit,Unit.node(fp.claws.unit,name),name,weight)
        end
        for _,u in ipairs({fp.halberd.unit,fp.right.unit,fp.stave.unit,fp.trophy,fp.lower_trophy}) do
            link(u,0,"j_rightweaponattach",1)
        end
        link(fp.left.unit,0,"j_leftweaponattach",1)
        fp.push_links=links
    end
    local function ease(a)
        a=math.clamp(a,0,1)
        return a*a*(3-2*a)
    end
    -- Axes are local to the view. A cut travels left and down, the
    -- overhead mostly down, and a thrust forward. Distances in metres.
    -- The native graph, trails and sweep still run on the original clock.
    local heft={
        charge_attack_step={.013,-.044,.023},
        charge_attack_overhead={.008,-.048,.044},
        attack_heavy_down={.006,-.058,.077,1.06},
        attack_sweep_left={.031,-.040,.025},
        attack_sweep_right={.006,-.057,.074},
        attack_special={0,-.049,-.010},
        attack_heavy_sweep={.049,-.052,.035,1.35},
        attack_heavy_thrust={0,-.068,-.011,1.35},
    }
    local function overhead_cut(w)
        return w.name=="attack_sweep_right" or w.name=="attack_heavy_down"
    end
    local function carry(fp,w,t)
        local a=heft[w.name]
        local age=t-w.start
        if age<0 then return end
        local charge=w.name=="charge_attack_step" or w.name=="charge_attack_overhead"
        local p=charge and 0 or age*w.rate*2
        local lift_age=w.name=="charge_attack_overhead" and age*w.rate or age
        local rise=ease(charge and lift_age/.27 or p/.48)
        if not w.fp_started then
            w.fp_started=true
            if fp.heft_at and t>=fp.heft_at and t-fp.heft_at<.11 then
                w.fx,w.fy,w.fz=fp.hx,fp.hy,fp.hz
            end
        end
        -- Ease from the previous hold or cut. At the window centre the
        -- offset is exactly zero unless a target actually resisted the hit.
        local overhead=overhead_cut(w)
        local thrust=w.name=="attack_heavy_thrust"
        local sweep=w.name=="attack_heavy_sweep"
        -- Later drop, no change in contact time. Once the edge bites,
        -- let the recoil settle before carrying the weight down again.
        local release=overhead and .63 or thrust and .57 or sweep and .54 or .49
        local back=rise*(1-ease((p-release)/(1-release)))
        local follow=ease((p-1)/.28)*(1-ease((p-1.28)/.66))
        local kick=0
        if w.contact then
            local dt=t-w.contact
            local span=overhead and math.min(.188,.48/w.rate) or
                thrust and math.min(.135,.46/w.rate) or sweep and math.min(.155,.48/w.rate) or .124
            local peak=math.min(thrust and .022 or overhead and .029 or .030,span*.32)
            if overhead then follow=follow*ease((dt-.028)/.068)
            elseif thrust then
                -- Stop pushing forward as the point bites. Absorb a hit at
                -- the beginning of the window without stacking two pullbacks.
                back=back*(1-ease(dt/peak))
                follow=follow*ease((dt-.018)/.052)
            end
            kick=ease(dt/peak)*(1-ease((dt-peak)/(span-peak)))*w.resistance
        end
        local power=a[4] or 1
        -- Cleaving keeps the lateral follow-through. Recoil goes mainly
        -- into the grip, so the blade never jumps back across the target.
        local x=a[1]*(back-(sweep and .95 or .82)*follow+(sweep and .32 or .84)*kick)
        local recoil=overhead and .056 or thrust and .046 or sweep and .041 or .036
        local y=a[2]*back+power*((thrust and .042 or a[1]==0 and .037 or .020)*follow-recoil*kick)
        local z=a[3]*back+power*((overhead and -.072 or sweep and -.031 or -.026)*follow+
            (overhead and .048 or thrust and .011 or .018)*kick)
        if w.fx and rise<1 then
            x,y,z=x+w.fx*(1-rise),y+w.fy*(1-rise),z+w.fz*(1-rise)
        end
        if thrust or sweep then
            local d2=x*x+y*y+z*z
            if d2>.097^2 then
                local scale=.097/math.sqrt(d2)
                x,y,z=x*scale,y*scale,z*scale
            end
        end
        fp.hx,fp.hy,fp.hz,fp.heft_at=x,y,z,t
        return x,y,z
    end
    -- Each cosmetic claw joint is independently linked to the corresponding
    -- driver joint. Convert fitted root-space samples into those link frames.
    -- The polearm graph, hitboxes, camera and native units are read-only.
    local function base_rotation(i)
        local v=claws.bones[i]
        if v then return Quaternion.from_elements(v[3],v[4],v[5],v[6]) end
        return Quaternion.identity()
    end
    local function release_spin(fp)
        if not fp.spinning then return end
        for i,v in ipairs(fp.push_links) do
            if v.swept then
                Unit.set_local_position(v.u,v.node,v.rest:unbox())
                Unit.set_local_rotation(v.u,v.node,base_rotation(i))
                v.swept=nil
            end
        end
        fp.spinning=nil
    end
    -- A shallow rising draw, fast horizontal pass and low carried finish,
    -- after the Grail cleave. Reverse its path for the clockwise boss attack.
    -- The gameplay clock crosses the front at .35, not halfway through V.
    local function cut_frame(driver,view,eye,src,age,theta,mix,dual,left)
        local pivot=Unit.world_position(driver,src)
        local socket=Unit.world_rotation(driver,src)
        local inv=Quaternion.inverse(view)
        local axis=Quaternion.rotate(inv,Quaternion.rotate(socket,Vector3(0,0,1)))
        -- Swing the current shaft towards view forward before banking. Using
        -- two arcs avoids a wrist flip when the idle sword points opposite.
        local norm=math.sqrt(axis.z*axis.z+axis.x*axis.x+(1+axis.y)^2)
        local face=norm>.0001 and Quaternion.from_elements(-axis.z/norm,0,axis.x/norm,(1+axis.y)/norm)
            or Quaternion.axis_angle(Vector3(1,0,0),math.pi)
        local delta=theta-math.pi-(left and .42 or 0)
        local arc=1.29*math.atan(delta*1.19)
        local side=math.sin(arc)
        local reach=math.max(0,math.cos(arc))
        local trail=ease((age-.36)/.30)
        local low=ease((age-.45)/.33)*(1-ease((age-.79)/.28))
        local x,y,z,bias
        if dual then
            x=(left and -.205 or .225)+(left and .325 or .37)*side
            y=.26+.325*reach-.10*low
            z=(left and -.292 or -.176)-.104*trail-.064*low
            bias=left and .19 or -.20
        else
            x=.106+.362*side
            y=.315+.342*reach-.104*low
            z=-.187-.115*trail-.054*low
            bias=-.078
        end
        local yaw=arc+bias*reach
        local pitch=.10-.22*trail-.115*low
        local turn=Quaternion.multiply(Quaternion.axis_angle(Vector3(0,0,1),-yaw*mix),
            Quaternion.axis_angle(Vector3(1,0,0),pitch*mix))
        local to_view=Quaternion.lerp(Quaternion.identity(),face,mix)
        local twist=Quaternion.multiply(view,Quaternion.multiply(Quaternion.multiply(turn,to_view),inv))
        local shift=(eye+Quaternion.rotate(view,Vector3(x,y,z))-pivot)*mix
        return pivot,shift,twist
    end
    local function spin(fp,w,t)
        local p=(t-w.start)*w.rate
        -- A client may only draw back before the host acknowledges V.
        -- Meet the host pose before the first edge enters the player's view.
        if w.preparing then p=math.min(p,.10)
        elseif w.lead then p=p+w.lead*(1-ease(p/.18)) end
        if p<0 or p>=.92 then release_spin(fp);return end
        if not fp.push_links then bind_push(fp) end
        fp.spinning=true
        local driver=fp.driver
        local view=Unit.world_rotation(driver,0)
        local eye=Unit.world_position(driver,0)
        local age=p*S.spin_duration
        local theta=S.spin_arc(age)
        local mix=ease(age/.205)*(1-ease((age-.69)/.50))
        local first=#claws.bones
        local right=fp.push_links[first+(w.dual and 2 or 1)]
        local pivot,shift,twist=cut_frame(driver,view,eye,right.src,age,theta,mix,w.dual,false)
        if not w.dual then
            -- The rear grip describes a shorter arc. As the shaft passes
            -- through forward during the draw it can come behind the near
            -- plane. Advance both hands together without changing their span.
            local rear=Unit.world_position(driver,fp.push_links[#fp.push_links].src)
            local inv=Quaternion.inverse(view)
            local depth=Quaternion.rotate(inv,pivot-eye+shift+Quaternion.rotate(twist,rear-pivot)).y
            local limit=math.min(.145,Quaternion.rotate(inv,rear-eye).y)
            if depth<limit then shift=shift+Quaternion.rotate(view,Vector3(0,limit-depth,0)) end
        end
        -- Both polearm grips move as one. Paired blades each have a wrist
        -- pivot and follow the same angular separation as the visible arcs.
        local lp,ls,lt=pivot,shift,twist
        if w.dual then
            lp,ls,lt=cut_frame(driver,view,eye,fp.push_links[#fp.push_links].src,age,theta,mix,true,true)
        end
        local va,qa,ma=Script.temp_count()
        for i,v in ipairs(fp.push_links) do
            if i<=first or (w.dual and (v.u==fp.right.unit or v.u==fp.left.unit))
                or (not w.dual and v.u==fp.halberd.unit) then
                local joint=v.left and lp or pivot
                local move=v.left and ls or shift
                local turn=v.left and lt or twist
                local src=Unit.world_rotation(driver,v.src)
                local inv=Quaternion.inverse(src)
                local rest=v.rest:unbox()
                local arm=Unit.world_position(driver,v.src)-joint+Quaternion.rotate(src,rest)
                -- Finger and weapon links get the same rigid transform. Let the
                -- upper arm travel less than the wrist on the backswing.
                local weight=v.weight
                local follow=weight==1 and 1 or (weight>.5 and .34 or .075)
                local delta=move*weight+(Quaternion.rotate(turn,arm)-arm)*follow
                local rot=Quaternion.multiply(inv,Quaternion.multiply(turn,src))
                if weight~=1 then rot=Quaternion.lerp(Quaternion.identity(),rot,follow) end
                v.swept=true
                Unit.set_local_position(v.u,v.node,rest+Quaternion.rotate(inv,delta))
                Unit.set_local_rotation(v.u,v.node,Quaternion.multiply(rot,base_rotation(i)))
            end
            if i%6==0 then
                Script.set_temp_count(va,qa,ma)
                va,qa,ma=Script.temp_count()
            end
        end
        Script.set_temp_count(va,qa,ma)
    end
    -- Catch the visible blade on the first confirmed overhead or thrust contact.
    -- Cache a single socket relative to the camera, never a world transform.
    -- Motion, aim, attack timing and the live hitbox keep running underneath.
    local function catches(w)
        return w and w.contact and (overhead_cut(w) or w.name=="attack_heavy_thrust")
    end
    local function plant(fp,w,t)
        if not catches(w) or not QuaternionBox then return end
        local age=t-w.contact
        -- One extra 60 Hz frame of resistance on a large target, like
        -- the great axe. Only catch the linked hands and pole, never the
        -- weapon action, driver, movement, or input clock.
        local hold=(w.resistance>1 and .051 or .041)+(w.large and 1/60 or 0)
        local thrust=w.name=="attack_heavy_thrust"
        if thrust then hold=hold*.62 end
        hold=math.min(hold,.155/w.rate)
        local release=math.min(thrust and .051 or .078,.23/w.rate)
        if age<0 or age>=hold+release then return end
        local root=fp.driver
        local node=fp.push_links[#claws.bones+1].src
        local origin,view=Unit.world_position(root,0),Unit.world_rotation(root,0)
        local grip,rot=Unit.world_position(root,node),Unit.world_rotation(root,node)
        if not w.plant then
            if age>hold then return end
            local inv=Quaternion.inverse(view)
            w.plant={at=Vector3Box(Quaternion.rotate(inv,grip-origin)),q=QuaternionBox(Quaternion.multiply(inv,rot))}
            return
        end
        local to=origin+Quaternion.rotate(view,w.plant.at:unbox())
        if Vector3.distance_squared(grip,to)>.09 then return end
        local mix=1-ease((age-hold)/release)
        local change=Quaternion.multiply(Quaternion.multiply(view,w.plant.q:unbox()),Quaternion.inverse(rot))
        return grip,(to-grip)*mix,Quaternion.lerp(Quaternion.identity(),change,mix)
    end
    local function settle(fp)
        if not fp.planted then return end
        for i=1,#claws.bones+1 do
            local link=fp.push_links[i]
            Unit.set_local_rotation(link.u,link.node,base_rotation(i))
        end
        fp.planted=nil
    end
    -- Only the linked display claws and held prop receive this translation.
    -- The native driver still owns the projectile origin, pitch and fire tick.
    local function thrust(r,t)
        local age=math.max(0,t-(r.throw_at or t))
        local state,high=r.throw_state,r.aim_weight
        if state=="spike_throw" then
            if age>=.376 then return end
            local strength=high and 1 or .83
            local punch=ease((age+.009)/.074)*(1-ease((age-.075)/.189))
            local sweep=ease((age-.022)/.112)*(1-ease((age-.15)/.226))
            local back=(high and .041 or .024)*(1-ease(age/.054))
            local catch=ease((age-.166)/.091)*(1-ease((age-.263)/.113))
            return .22*back-strength*(.021*punch+.066*sweep),
                -back+strength*(.131*punch-.019*catch),
                .36*back-strength*(.021*punch+.078*sweep-.011*catch),
                -.18*back-.016*sweep,.54*back-.087*punch,-.012*back-.035*sweep
        end
        local draw=0
        if state=="spike_aim" then draw=.045*ease((high or 0)+age/.30)
        elseif state=="spike_ready" then draw=.045*ease((high or 0)-age/.20)
        elseif state=="spike_windup" and age<.2 then
            draw=high and .045-.004*ease(age/.03) or .024*ease(age/.03)
        end
        if draw>0 then return .22*draw,-draw,.36*draw,-.18*draw,.54*draw,-.012*draw end
    end
    local function push(fp,t,w,cast)
        local special=w and w.spin
        if not special then release_spin(fp) end
        local x,y,z,lx,ly,lz
        if cast then
            fp.heft_at=nil
            x,y,z,lx,ly,lz=thrust(cast,t)
        elseif w and not special then
            x,y,z=carry(fp,w,t)
        else
            fp.heft_at=nil
        end
        local landing=catches(w) and t-w.contact>=0 and t-w.contact<.146
        if not x or (not landing and x==0 and y==0 and z==0) then
            settle(fp)
            if fp.pushing then
                for _,v in ipairs(fp.push_links) do Unit.set_local_position(v.u,v.node,v.rest:unbox()) end
                fp.pushing=nil
            end
            if special then spin(fp,w,t) end
            return
        end
        if not fp.push_links then bind_push(fp) end
        local view=Unit.world_rotation(fp.driver,0)
        local delta=Quaternion.rotate(view,Vector3(x,y,z))
        local lead=lx and Quaternion.rotate(view,Vector3(lx,ly,lz))
        fp.pushing=true
        local pivot,shift,twist=plant(fp,w,t)
        if pivot then fp.planted=true else settle(fp) end
        local va,qa,ma=Script.temp_count()
        for i,v in ipairs(fp.push_links) do
            local src=Unit.world_rotation(fp.driver,v.src)
            local q=Quaternion.inverse(src)
            local pos=v.rest:unbox()
            local move=lead and v.left and lead or delta
            if pivot and i<=#claws.bones+1 then
                local arm=(Unit.world_position(fp.driver,v.src)-pivot)+Quaternion.rotate(src,pos)
                move=move+shift+(Quaternion.rotate(twist,arm)-arm)
                local adjusted=Quaternion.multiply(q,Quaternion.multiply(twist,src))
                local correction=Quaternion.lerp(Quaternion.identity(),adjusted,v.weight)
                Unit.set_local_rotation(v.u,v.node,Quaternion.multiply(correction,base_rotation(i)))
            end
            Unit.set_local_position(v.u,v.node,pos+Quaternion.rotate(q,move)*v.weight)
            if i%6==0 then
                Script.set_temp_count(va,qa,ma)
                va,qa,ma=Script.temp_count()
            end
        end
        Script.set_temp_count(va,qa,ma)
    end
    function S.update_first(r)
        local view=ScriptUnit.has_extension(r.owner,"first_person_system")
        local inv=ScriptUnit.has_extension(r.owner,"inventory_system")
        local player=Managers.player and Managers.player:owner(r.owner)
        if not view or not inv or not player or not player.local_player or player.bot_player
            or view.world~=r.world then
            S.remove_first(r)
            return
        end
        S.track_voice(view,r.owner)
        local driver=view:get_first_person_unit()
        local hands=view.first_person_attachment_unit
        if r.fp then
            local fp=r.fp
            if fp.driver~=driver or fp.hands~=hands or not live(driver) or not live(hands)
                or not live(fp.halberd.unit) or not live(fp.left.unit) or not live(fp.right.unit)
                or not live(fp.stave.unit) or not live(fp.claws.unit) or not live(fp.trophy) or not live(fp.lower_trophy) then
                S.remove_first(r)
            end
        end
        local slot=inv:get_wielded_slot_name()
        local hand=slot=="slot_melee" or slot=="slot_ranged"
        local entry=hand and inv._equipment and inv._equipment.slots and inv._equipment.slots[slot]
        local key=entry and entry.item_data and entry.item_data.name
        local dual=key=="skarrik_blades" or (not key and slot=="slot_ranged")
        local lance=slot=="slot_career_skill_weapon"
        if lance then hold_stave(view,driver) end
        if not player.viewport_name or not ScriptWorld.has_viewport(view.world,player.viewport_name)
            or not view:first_person_mode_active() or not view:first_person_units_visible()
            or not live(driver) or not live(hands) then
            if r.fp then show(r.fp.claws,false) end
            pause(r,lance or hand)
            return
        end
        if not r.fp and (not Unit.has_node(driver,"j_rightweaponattach")
            or not Unit.has_node(driver,"j_leftweaponattach")) then return end
        local fp=r.fp or build(r,driver,hands)
        keep_masked(r,fp,inv._equipment and inv._equipment.slots,slot)
        local visible=not r.hidden or r.hidden[hands]~=false
        -- Sync the animated source before reading any linked joint. A child
        -- update alone reuses the previous cached step when the camera bobs.
        if visible then
            World.update_unit(r.world,driver)
            World.update_unit(r.world,hands)
            local current=S.spin_windup and S.spin_windup(r.owner) or r.swing
            local w=(hand and not dual or dual and current and current.spin) and not r.pose and not r.arms_blocked and not r.draw
                and not next(view.hide_weapon_reasons or {}) and current
            if w and (w.fp_failed or w.spin and w.dual~=dual or not w.spin and not heft[w.name]) then w=nil end
            local cast=lance and not r.pose and not r.arms_blocked and not fp.cast_failed
                and not next(view.hide_weapon_reasons or {}) and r.throw_at and r.throw_state and r
            if fp.pushing or w or fp.spinning or cast then
                local a,b,c=Script.temp_count()
                local ok,err=pcall(push,fp,Managers.time:time("game"),w,cast)
                Script.set_temp_count(a,b,c)
                if not ok then
                    if w then w.fp_failed=true end
                    if cast then fp.cast_failed=true end
                    mod:info("Skarrik hand motion skipped: %s",tostring(err))
                end
            end
            World.update_unit(r.world,fp.claws.unit)
        end
        show(fp.claws,visible)
        if r.pose or not visible or not (lance or hand)
            or next(view.hide_weapon_reasons or {}) then
            pause(r)
            return
        end
        local enabled=not Application or not Application.user_setting or Application.user_setting("weapon_trails")~="none"
        show(fp.halberd,not dual and not lance)
        show(fp.right,dual);show(fp.left,dual)
        spear(fp,lance and not r.spike_out)
        if dual then
            World.update_unit(r.world,fp.left.unit)
            World.update_unit(r.world,fp.right.unit)
        elseif not lance or not r.spike_out then
            World.update_unit(r.world,lance and fp.stave.unit or fp.halberd.unit)
            if lance then
                World.update_unit(r.world,fp.trophy)
                World.update_unit(r.world,fp.lower_trophy)
            end
        end
        local custom_trail=false
        if not lance and enabled and S.order_first_trails and not r.first_trail_error then
            local a,b,c=Script.temp_count()
            local ok,result=pcall(S.order_first_trails,r,fp,dual)
            Script.set_temp_count(a,b,c)
            if ok then custom_trail=result else
                r.first_trail_error=true
                mod:info("Skarrik using native weapon trails: %s",tostring(result))
            end
        end
        trails(driver,fp,not lance and enabled and not custom_trail)
        if not fp.reported then
            fp.reported=true
            mod:info("Skarrik r47 Skaven claws active, %d fitted bones, FP metal %d/3, twin skull surfaces %d/2, slot %s",#claws.bones,fp.metal,fp.surface_count,slot)
        end
    end
end
