return function(mod,S,by_owner)
    local k=mod:dofile("scripts/mods/skarrik/throw_keys")
    local bones={"j_rightarm","j_rightforearm","j_righthand","j_leftarm","j_leftforearm","j_lefthand",
        "j_rightshoulder","j_leftshoulder","j_rightweaponattach"}
    local form={
        attack_sweep_left=true,attack_sweep_right=true,attack_special=true,
        attack_heavy_sweep=true,attack_heavy_thrust=true,charge_attack_step=true,halberd_push=true,
        attack_heavy_down=true,charge_attack_overhead=true,
    }
    local dual={
        attack_blades_l1="left",attack_blades_r2="right",attack_blades_r3="right",attack_blades_l4="left",
        attack_blades_heavy1="both",attack_blades_heavy2="both",attack_blades_riposte="right",
        blades_charge=true,blades_push=true,
    }
    S.blade_forms=dual
    S.pole_forms=form
    local function smooth(x)
        x=math.max(0,math.min(1,x))
        return x*x*(3-2*x)
    end
    -- Store no engine vectors or quaternions across frames. Imported keys are
    -- numeric arrays and the arm lengths are supplied by the live skeleton.
    local function between(a,b,i,t)
        local j=4*(i-1)
        local x,y,z,w=a[j+1],a[j+2],a[j+3],a[j+4]
        local X,Y,Z,W=b[j+1],b[j+2],b[j+3],b[j+4]
        if x*X+y*Y+z*Z+w*W<0 then X,Y,Z,W=-X,-Y,-Z,-W end
        x,y,z,w=x+(X-x)*t,y+(Y-y)*t,z+(Z-z)*t,w+(W-w)*t
        local d=math.sqrt(x*x+y*y+z*z+w*w)
        return Quaternion.from_elements(x/d,y/d,z/d,w/d)
    end
    -- A reversible, authored arc. Store a phase on input edges, never any
    -- transient engine handles. A cancelled raise can resume from this phase.
    local lift={k.lift0,k.lift1,k.lift2,k.lift3,k.lift4,k.lift5,k.lift6,
        k.lift7,k.lift8,k.lift9,k.lift10,k.lift11,k.aim}
    local function raise_phase(r,t)
        local age=math.max(0,t-(r.throw_at or t))
        local start=r.aim_weight or 0
        if r.throw_state=="spike_aim" then return math.min(1,start+age/.30) end
        if r.throw_state=="spike_ready" then return math.max(0,start-age/.20) end
        if r.throw_state=="spike_windup" then return start end
        return 0
    end
    -- The launch acknowledgement starts the follow-through. Never lead the
    -- live projectile with a guessed timestamp, including for remote players.
    local function release(age,high)
        local first=high and k.advance or k.low_pass
        local reach=high and k.high_reach or k.low_reach
        local finish=high and k.high_finish or k.low_finish
        local drive=high and .068 or .061
        local brake=high and .173 or .154
        local pitch=1-smooth(age/.155)
        local guide=(high and 1 or .34)*(1-smooth((age-.018)/.187))
        local open=smooth(age/.031)*(1-smooth((age-.119)/.139))
        if age<drive then
            local u=age/drive
            return first,reach,u*(1.38-.38*u),pitch,guide,open
        elseif age<brake then
            local u=(age-drive)/(brake-drive)
            return reach,finish,u*(1.60-.60*u),pitch,guide,open
        elseif age<.38 then
            return finish,k.lift0,smooth((age-brake)/(.38-brake)),0,guide,open
        end
        return k.carry,k.carry,0
    end
    local function choose(r,t)
        if not r.lance then return end
        local state=r.throw_state
        local elapsed=math.max(0,t-(r.throw_at or t))
        if state=="spike_throw" then
            return release(elapsed,r.aim_weight)
        elseif state=="spike_windup" and elapsed<.20 then
            local u=math.min(1,elapsed/.030)
            local drive=u*u*(1.45-.45*u)
            if r.aim_weight then return k.aim,k.advance,drive,1,1,0 end
            return k.lift0,k.low_pass,drive,drive,.34*drive,0
        end
        local weight=smooth(raise_phase(r,t))
        if weight>0 then
            local pos=weight*(#lift-1)
            local start=math.min(#lift-2,math.floor(pos))
            return lift[start+1],lift[start+2],pos-start,weight,smooth(weight/.85),0
        end
        return k.carry,k.carry,0
    end
    function S.stave_state(r,name,now)
        if name=="spike_ready" and r.throw_state=="spike_throw" then return end
        local phase=raise_phase(r,now)
        if name=="spike_aim" or name=="spike_ready" then
            r.aim_weight=phase
        else
            -- The action graph can send ready and windup in the same tick.
            -- Use the lift actually reached, never a stale aim flag.
            r.aim_weight=phase>=.90 and 1 or nil
        end
        r.throw_state,r.throw_at=name,now
    end
    -- Only the visible third-person rig receives these optional detail bones.
    -- If a skin omits any of them, its own native fingers remain in control.
    local function detail_nodes(r,body)
        local result={}
        for _,list in ipairs({k.left_nodes,k.right_nodes,{"j_rightforearmroll","j_leftforearmroll"}}) do
            local group={}
            for i,name in ipairs(list) do
                if Unit.has_node(body,name) then group[i]=Unit.node(body,name) end
            end
            result[#result+1]=group
        end
        r.stave_details=result
        return result
    end
    local function fingers(body,nodes,keys,w)
        if w<=0 then return end
        for i=1,#keys/4 do
            local n=nodes[i]
            if n then
                local offset=(i-1)*4
                local q=Quaternion.from_elements(keys[offset+1],keys[offset+2],keys[offset+3],keys[offset+4])
                if w<1 then q=Quaternion.lerp(Unit.local_rotation(body,n),q,w) end
                Unit.set_local_rotation(body,n,q)
            end
        end
    end
    local function detail(r,body,a,b,f,guide,open)
        local groups=r.stave_details or detail_nodes(r,body)
        for i=1,2 do
            local n=groups[3][i]
            if n then Unit.set_local_rotation(body,n,between(a,b,i+6,f)) end
        end
        fingers(body,groups[1],k.left_open,guide)
        fingers(body,groups[2],k.right_open,open)
    end
    local function nodes(r,body)
        local joints={}
        for i,name in ipairs(bones) do
            if not Unit.has_node(body,name) then return end
            joints[i]=Unit.node(body,name)
        end
        if not Unit.has_node(body,"j_leftweaponattach") then return end
        joints[10]=Unit.node(body,"j_leftweaponattach")
        r.arm_nodes=joints
        return joints
    end
    -- The r6 identifiers are a network contract. In particular,
    -- attack_sweep_right carries the two downward cuts, attack_special a jab.
    -- The action graph belongs to the player. Only the displayed rig is posed.
    local tracks=mod:dofile("scripts/mods/skarrik/third_tracks")
    -- Reuse the champion's combat_attack_special for the charged cleave.
    -- The old lunge remains readable for peers still sending that r6 cue.
    tracks.attack_heavy_down=tracks.attack_sweep_right
    local upper_names={"j_spine","j_spine1","j_rightshoulder","j_rightarm","j_rightforearm","j_righthand",
        "j_leftshoulder","j_leftarm","j_leftforearm","j_lefthand","j_rightweaponattach","j_hips"}
    local function upper_nodes(r,body)
        local out={}
        for i,name in ipairs(upper_names) do
            if not Unit.has_node(body,name) then return end
            out[i]=Unit.node(body,name)
        end
        r.upper_nodes=out
        return out
    end
    local function segment(x)
        local phase=tracks.phase
        local lo,hi=1,#phase
        while hi-lo>1 do
            local mid=math.floor((lo+hi)/2)
            if phase[mid]<=x then lo=mid else hi=mid end
        end
        return lo,hi,(x-phase[lo])/(phase[hi]-phase[lo])
    end
    local function upper(r,t,body,j)
        local swing=r.swing or r.guard
        if not swing or not r.holding or r.draw or r.sheathed then return end
        local name=swing.name
        local age=math.max(0,t-swing.start)
        local track,phase,rise,fade
        if swing==r.guard then
            -- Sample only the braced, pre-push posture. Both hands hold the
            -- shaft on the polearm, while the two blades guard the chest.
            -- No sweep, push action, hit event, or lower-body bone is driven.
            track=r.dual and tracks.blades_push or tracks.halberd_push
            local breath=math.sin(age*2.6)
            phase=r.dual and .45+.0075*breath or .20+.02*breath
            local released=swing.released
            rise=smooth(((released or t)-swing.start)/.14)
            fade=released and 1-smooth((t-released)/.12) or 1
        elseif swing.spin and swing.native then
            -- The graph supplies hips, feet, spine and both arms. A dual
            -- wield keeps two independent sockets, with a slight split in
            -- the off hand instead of holding two knives on the same line.
            if r.dual then
                local split=smooth(age/.17)*(1-smooth((age-.75)/.30))
                for n=9,10 do
                    local g=n==9 and k.knifeR or k.knifeL
                    local q=Quaternion.from_elements(g[4],g[5],g[6],g[7])
                    if n==10 then q=Quaternion.multiply(q,Quaternion.axis_angle(Vector3.right(),.42*split)) end
                    Unit.set_local_position(body,j[n],Vector3(g[1],g[2],g[3]))
                    Unit.set_local_rotation(body,j[n],q)
                end
            end
            return true
        elseif swing.spin then
            -- Only for a cosmetic body with no attack_spin event.
            track=tracks[name]
            local p=math.clamp(age*swing.rate,0,1)
            -- Open the arms immediately, hold the broad cut over the
            -- turning arc, then recover before the first block window.
            phase=.65+.70*smooth(p/.8)
            rise=smooth(p/.12)
            fade=1-smooth((p-.64)/.22)
        else
            if (r.dual and not dual[name]) or (not r.dual and not form[name]) then return end
            local lift=name=="charge_attack_overhead"
            local charge=lift or name=="charge_attack_step" or name=="blades_charge"
            local motion=lift and "attack_heavy_down" or charge and (r.dual and "attack_blades_heavy1" or "attack_heavy_sweep") or name
            track=tracks[motion]
            local elapsed=age*swing.rate
            local windup=lift and elapsed or age
            phase=charge and (lift and .66*smooth(windup/.40) or .43*smooth(windup/.32)) or elapsed*2
            -- Continue from the raised pose into the apex. The last part
            -- of the arc stays on the original track through contact.
            if name=="attack_heavy_down" and phase<.85 then
                phase=.66+.19*(phase/.85)^3
            end
            if phase>=2 then r.upper_sample=nil;return end
            rise=charge and smooth(windup/.28) or smooth(elapsed*2/.42)
            fade=charge and 1 or 1-smooth((phase-1.36)/.64)
        end
        if not track then return end
        local joints=r.upper_nodes or upper_nodes(r,body)
        if not joints then return end
        local lo,hi,f=segment(phase)
        -- Hold the previous numeric sample across chained actions. No engine
        -- quaternion or previous swing (which owns trail boxes) is retained.
        local sample=r.upper_sample
        if sample and not swing.begun and sample.dual==r.dual and t>=sample.at and t-sample.at<.11 then
            swing.from=sample
            sample=nil
        end
        swing.begun=true
        if rise>=1 then swing.from=nil end
        local prev=swing.from
        local w=rise*fade
        local hip_basis=Quaternion.multiply(Quaternion.inverse(Unit.world_rotation(body,joints[12])),Unit.world_rotation(body,0))
        local count=r.dual and 10 or 11
        for i=1,count do
            local q=between(track[lo],track[hi],i,f)
            if i==1 then q=Quaternion.multiply(hip_basis,q) end
            if w<1 then
                local base=Unit.local_rotation(body,joints[i])
                if prev and i<=prev.count then
                    local source=between(prev.a,prev.b,i,prev.f)
                    if i==1 then source=Quaternion.multiply(hip_basis,source) end
                    base=Quaternion.lerp(base,source,prev.w)
                end
                q=Quaternion.lerp(base,q,w)
            end
            Unit.set_local_rotation(body,joints[i],q)
        end
        for n=9,r.dual and 10 or 9 do
            local g=r.dual and (n==9 and k.knifeR or k.knifeL) or k.grip
            Unit.set_local_position(body,j[n],Vector3(g[1],g[2],g[3]))
            if r.dual then Unit.set_local_rotation(body,j[n],Quaternion.from_elements(g[4],g[5],g[6],g[7])) end
        end
        sample=sample or {}
        sample.a,sample.b,sample.f,sample.w=track[lo],track[hi],f,w
        sample.at,sample.dual,sample.count=t,r.dual,count
        r.upper_sample=sample
        return true
    end
    local function refresh(world,item)
        if item and Unit.alive(item) then World.update_unit(world,item) end
    end
    -- Both projections and airborne staves share one world GUI per rig.
    local function canvas(r)
        if not r.stroke_gui then
            r.stroke_gui=World.create_world_gui(r.world,Matrix4x4.identity(),1,1,"immediate")
        end
        return r.stroke_gui
    end
    -- A sparse set of tapered capillaries. Distances from an edge are in
    -- short-side units, so wider displays keep the same clear centre. No RNG
    -- or frame-local handles survive between calls to the immediate GUI.
    local beds={
        {0,.115,1.05,1},{0,.40,.72,-1},{0,.72,.9,1},{0,.91,.65,-1},
        {1,.08,.68,1},{1,.27,.87,-1},{1,.60,.69,1},{1,.87,1.07,-1},
        {2,.16,.7,-1},{2,.80,.57,1},{3,.08,.95,1},{3,.28,.58,-1},{3,.74,.63,1},{3,.94,.81,-1},
    }
    local veins={
        {-.004,0, .017,.008, .031,.023, .045,.026, .054,.038, .070,.046, .083,.060, .101,.063},
        {.031,.023, .037,.011, .049,.004, .053,-.009},
        {.054,.038, .058,.055, .068,.067, .069,.079},
        {.017,.008, .028,-.006, .032,-.022, .049,-.035, .053,-.043},
    }
    local function filaments(r,w,h,weight)
        local gui=r.vein_gui or World.create_screen_gui(r.world,"immediate")
        if not gui then return end
        r.vein_gui=gui
        local side=math.min(w,h)
        local blood=Color(119*weight,107,9,21)
        local hair=Color(82*weight,139,17,25)
        for i,root in ipairs(beds) do
            local edge,centre,scale,lean=unpack(root)
            local flip=edge==1 or edge==3
            local across=edge>=2
            local size=side*scale
            local along=(across and w or h)*centre
            local depth=flip and (across and h or w) or 0
            local stretch=lean*(.73+.15*(i%4))
            for j,path in ipairs(veins) do
                local a,b
                local shade=j==1 and blood or hair
                for k=1,#path,2 do
                    local v=depth+(flip and -1 or 1)*size*path[k]
                    local u=along+size*(path[k+1]*stretch+path[k]*((i%5)-2)*.13)
                    local width=(j==1 and 1.65 or .89)*math.max(.65,size/1080)*(1-(k-1)/(#path-1))
                    local lo=across and Vector3(u-width,v,0) or Vector3(v,u-width,0)
                    local hi=across and Vector3(u+width,v,0) or Vector3(v,u+width,0)
                    if a then
                        Gui.triangle(gui,a,b,lo,0,shade)
                        Gui.triangle(gui,lo,b,hi,0,shade)
                    end
                    a,b=lo,hi
                end
            end
        end
    end
    function S.draw_order_view(unit,world,weight)
        local r=by_owner and by_owner[unit]
        if not r or not r.sample or r.world~=world or r.pose or r.vein_error or not Gui
            or not Gui.triangle or not Gui.resolution or not World.create_screen_gui or not World.destroy_gui then return end
        local w,h=Gui.resolution()
        if not w or not h or w<=0 or h<=0 then return end
        local a,b,c=Script.temp_count()
        local ok,err=pcall(filaments,r,w,h,weight)
        Script.set_temp_count(a,b,c)
        if not ok then
            r.vein_error=true
            mod:info("Skarrik order edge skipped: %s",tostring(err))
        end
    end
    local function quad(gui,a,b,c,d,color)
        Gui.triangle(gui,a,b,c,0,color)
        Gui.triangle(gui,a,c,d,0,color)
    end
    local function trails_on()
        return not S.skill_exiting and Gui and Gui.triangle and World.create_world_gui and World.destroy_gui
            and Vector3Box and (not Application or not Application.user_setting or Application.user_setting("weapon_trails")~="none")
    end
    -- The nine champion layers and the delayed mercenary ripple share
    -- a root and a clock, including on remote rigs. Never anchor to the camera.
    local whirl_asset="fx/skarrik/spin_whirl"
    local function level_rig(r)
        local worlds=Managers.world
        return worlds and worlds:has_world("level_world") and worlds:world("level_world")==r.world
            and r.owner and Unit.alive(r.owner)
    end
    local function stop_whirl(r,w)
        local id=w.whirl_id
        w.whirl_id=nil
        -- An orphaned link is destroyed by the engine. Never address
        -- a recycled particle id in the next level.
        if id and level_rig(r) and World.are_particles_playing(r.world,id) then
            World.destroy_particles(r.world,id)
        end
    end
    function S.spin_whirl(r,w,age)
        if S.skill_exiting or r.preview or r.pose or r.arms_blocked or age>=1.15 then
            stop_whirl(r,w)
            return
        end
        -- Start at +.16. Air wave +.32, arcs +.34, blade +.36,
        -- debris +.41 and champion rings +.46 / +.51. No late replay.
        if w.whirl_id or age<.16 or age>=.46 or not level_rig(r) then return end
        if not (Application and Application.can_get and World.create_particles and World.link_particles
            and World.are_particles_playing and World.destroy_particles and Matrix4x4
            and Application.can_get("particles",whirl_asset)
            and Application.can_get("particles","fx/chr_stormvermin_champion_spin")
            and Application.can_get("material","fx/chr_stormvermin_champion_land/lightnings2")
            and Application.can_get("material","fx/bell_shockwave/shockwave")) then return end
        local u=r.owner
        local id=World.create_particles(r.world,whirl_asset,Unit.world_position(u,0),Unit.world_rotation(u,0))
        if id then
            World.link_particles(r.world,id,u,0,Matrix4x4.identity(),"destroy")
            w.whirl_id=id
        end
    end
    -- The linked display turns independently of the player, aim and camera.
    -- Restore its identity transform even if a rescue pose, switch or
    -- subsequent native attack took over before the last sampled frame.
    function S.stop_spin(r,removing)
        local w=r.spin
        if not w then return end
        stop_whirl(r,w)
        r.spin=nil
        if not removing and w.native then S.finish_spin_graph(r,w) end
        if r.swing==w then r.swing,r.upper_sample=nil,nil end
        if w.turned and Unit.alive(r.units[1]) then
            Unit.set_local_rotation(r.units[1],0,Quaternion.identity())
            World.update_unit(r.world,r.units[1])
        end
    end
    -- Retiming offsets in degrees on the display root, based on the native
    -- 1.33 m tip at 60 Hz. Do not add a second revolution to attack_spin.
    local correction={{.18,0},{.23,-3},{.25,0},{.27,6},{.30,18},{.32,25},{.35,47},
        {.38,84},{.40,111},{.42,124},{.45,140},{.48,153},{.52,149},
        {.60,125},{.72,92},{.82,70},{.94,43},{1.07,7},{1.14,0}}
    local function offset(age)
        if age<=correction[1][1] then return 0 end
        for i=2,#correction do
            local b=correction[i]
            if age<=b[1] then
                local a=correction[i-1]
                return math.rad(a[2]+(b[2]-a[2])*(age-a[1])/(b[1]-a[1]))
            end
        end
        return 0
    end
    function S.draw_spin(r,t)
        local w=r.spin
        if not w then return end
        local phase=(t-w.start)*w.rate
        if S.skill_exiting or r.pose or r.arms_blocked or r.lance or r.draw or r.swing~=w
            or r.dual~=w.dual or phase<0 or phase>=1 then S.stop_spin(r);return end
        local age=phase*S.spin_duration
        local angle=S.spin_arc(age)
        local yaw=w.native and offset(age) or -angle
        if w.facing and age<1.08 then
            local delta=(w.facing-S.spin_heading(r.owner)+math.pi)%(2*math.pi)-math.pi
            yaw=yaw+delta*(1-smooth((age-.82)/.26))
        end
        if r.visible or w.turned then
            w.turned=true
            Unit.set_local_rotation(r.units[1],0,Quaternion.axis_angle(Vector3.up(),yaw))
            World.update_unit(r.world,r.units[1])
        end
        if age>=1.02 or age<=.12 or w.no_trail or not trails_on() then return end
        local gui=canvas(r)
        if not gui then return end
        local empowered=S.order_active and S.order_active(r.owner,t)
        local fade=smooth((age-.12)/.10)*(1-smooth((age-.76)/.26))
        local center=Unit.world_position(r.owner,0)
        local facing=w.facing or S.spin_heading(r.owner)
        -- Keep the old low arc as fallback only. Drawing it on top of
        -- the four real shockwaves would double the ground edge.
        if not w.whirl_id and age>.19 and age<.92 then
            local width=math.min(3.5,angle)
            local gap=.24+.36*smooth((age-.22)/.62)
            local up=fade*(1-smooth((age-.65)/.27))
            local a,b
            for i=0,24 do
                local f=i/24
                local theta=facing+math.pi-angle+width*(1-f)
                local x,y=math.cos(theta),math.sin(theta)
                local h=center.z+.34+.073*math.sin(2*theta-age*5)
                local r1=(S.spin_radius or 4.25)-.08-gap*f-.11*math.cos(3*theta)*f
                local r2=r1-.024-.11*math.sin(f*math.pi)
                local l=Vector3(center.x+x*r2,center.y+y*r2,h+.061)
                local m=Vector3(center.x+x*r1,center.y+y*r1,h)
                if a then
                    local k=up*math.sin(math.pi*(i-.5)/24)
                    quad(gui,a,b,m,l,empowered and Color(76*k,255,204,116) or Color(63*k,226,217,198))
                end
                a,b=l,m
            end
        end
        -- A single taper per blade. Align the wake to the actual turn,
        -- leaving the centre and reticle clear in first person.
        for blade=1,w.dual and 2 or 1 do
            local head=facing+math.pi-angle+(blade-1)*.42
            local a,b,c
            for i=0,18 do
                local f=i/18
                local theta=head+(1-f)*math.min(angle,2.44)
                local x,y=math.cos(theta),math.sin(theta)
                local z=center.z+1.21-.84*smooth((age-.26)/.40)+(blade-1)*.18+.11*math.sin(theta*2)
                local radius=(S.spin_radius or 4.25)*(.69+.29*f)-(blade-1)*.43
                local width=.018+.29*math.sin(f*math.pi)
                local function point(d,h) return Vector3(center.x+x*d,center.y+y*d,z+h) end
                local l,m,n=point(radius-width,.05),point(radius-.018,0),point(radius,-.018)
                if a then
                    local k=fade*f
                    local tint=empowered and Color(73*k,255,164,68) or Color(56*k,205,165,127)
                    local edge=empowered and Color(184*k,255,235,185) or Color(133*k,255,240,202)
                    quad(gui,a,b,m,l,tint)
                    quad(gui,b,c,n,m,edge)
                end
                a,b,c=l,m,n
            end
        end
    end
    local function lance_tail(r,u,trail)
        local p=Unit.world_position(u,0)
        if not trail.start then trail.start=Vector3Box(p);return end
        local distance=Vector3.distance(p,trail.start:unbox())
        if distance<.36 then return end
        local gui=canvas(r)
        if not gui then return end
        -- The projectile root is the hit point. Stop short of the launch
        -- eye even on the first frame. A crossed taper stays visible side-on.
        local q=Unit.world_rotation(u,0)
        local dir,right,up=Quaternion.forward(q),Quaternion.right(q),Quaternion.up(q)
        local length=math.min(3.8,distance*.81)
        local neck=p-dir*(length*.09)
        local mid=p-dir*(length*.37)
        local tail=p-dir*length
        local glow=Color(74,255,147,13)
        local light=Color(174,255,232,139)
        local thread=Color(128,255,191,36)
        local width=.073*math.min(1,length/.95)
        for i=1,2 do
            local side=(i==1 and right or up)*width
            quad(gui,neck-side*.38,neck+side*.38,mid+side,mid-side,glow)
            Gui.triangle(gui,mid-side,mid+side,tail,0,glow)
            Gui.triangle(gui,neck-side*.36,neck+side*.36,tail,0,light)
            local along=i==1 and 1 or -.8
            local a=neck+side*(along*.40)
            local b=mid+side*(along*1.14)
            local c=tail+side*(along*1.48)+dir*(length*(i==1 and .18 or .26))
            Gui.triangle(gui,a,b-side*.078,b+side*.078,0,thread)
            Gui.triangle(gui,b-side*.078,c,b+side*.078,0,thread)
        end
    end
    function S.draw_order_bolts(world)
        local list=S.order_bolts
        if not list or not next(list) or not by_owner or not trails_on() then return end
        for ext,trail in pairs(list) do
            if trail.world==world then
                local r=by_owner[ext._owner_unit]
                if not ext._active or ext._world~=world or ext._projectile_unit~=trail.unit or not Unit.alive(trail.unit) then
                    list[ext]=nil
                elseif r and r.world==world and Unit.alive(r.owner) then
                    local a,b,c=Script.temp_count()
                    local ok,err=pcall(lance_tail,r,trail.unit,trail)
                    Script.set_temp_count(a,b,c)
                    if not ok then
                        list[ext]=nil
                        mod:info("Skarrik flying trail skipped: %s",tostring(err))
                    end
                end
            end
        end
    end
    -- The normal FP graph uses a_effects_plane for a cut. These are
    -- palette variants of that emitter, not an extra trail or a crit signal.
    local amber="fx/skarrik/order_light"
    local cleave="fx/skarrik/order_heavy"
    local cross="fx/skarrik/order_pair"
    function S.order_first_trails(r,fp,paired)
        if r.first_trail_error or r.arms_blocked or r.draw or S.skill_exiting or not S.order_active then return false end
        local t=Managers.time:time("game")
        local s=r.swing
        if not S.order_active(r.owner,t) or not s or s.spin or not s.name or not s.name:match("^attack_")
            or not Application or not Application.can_get or Application.user_setting("weapon_trails")=="none"
            or not World.create_particles or not World.link_particles then return false end
        local hand=paired and dual[s.name]
        if paired and not hand or not paired and not form[s.name] then return false end
        -- Leave actual thrusts to their standard point effect.
        if s.name=="attack_special" or s.name=="attack_heavy_thrust" or s.name=="attack_blades_riposte" then return false end
        if s.order_fx then return s.order_fx==fp.driver end
        local driver=fp.driver
        local fx=hand=="both" and cross or (s.name=="attack_heavy_sweep" or s.name=="attack_heavy_down") and cleave or amber
        if not driver or not Unit.alive(driver) or not Application.can_get("particles",fx)
            or not Unit.has_node(driver,"a_effects_plane") then return false end
        local phase=(t-s.start)*s.rate*2
        if phase<0 or phase>1.36 then return false end
        -- Suppress the stock black stroke during windup. Start one short
        -- local-space emitter on the same animated plane just before contact.
        if phase<.62 then return true end
        local node=Unit.node(driver,"a_effects_plane")
        local id=World.create_particles(r.world,fx,Unit.world_position(driver,node),Unit.world_rotation(driver,node))
        if not id then return false end
        World.link_particles(r.world,id,driver,node,Matrix4x4.identity(),"destroy")
        s.order_fx=driver
        return true
    end
    local function edge(r,history,slot,u,reach,span,now,heavy,empowered)
        if not u or not Unit.alive(u) then return end
        local origin=Unit.world_pose(u,0)
        local tip=Matrix4x4.transform(origin,Vector3(0,0,reach))
        local old=history[slot]
        if not old or old.empowered~=empowered then old={empowered=empowered};history[slot]=old end
        local last=old[#old]
        if last and (now<last.t or now-last.t>.09 or Vector3.distance_squared(last.b:unbox(),tip)>2.25) then
            old={empowered=empowered};history[slot]=old;last=nil
        end
        local life=heavy and .082 or .060
        while old[1] and now-old[1].t>=life do table.remove(old,1) end
        if not last or now-last.t>=.007 then
            local base=Matrix4x4.transform(origin,Vector3(0,0,reach-span))
            if #old>=14 then table.remove(old,1) end
            old[#old+1]={t=now,a=Vector3Box(base),b=Vector3Box(tip)}
        end
        if #old<2 then return end
        local gui=canvas(r)
        if not gui then return end
        for n=2,#old do
            local p,q=old[n-1],old[n]
            local a,b,c,d=p.a:unbox(),p.b:unbox(),q.b:unbox(),q.a:unbox()
            local opacity=(heavy and 78 or 53)*(1-(now-p.t)/life)
            local k=1-(now-p.t)/life
            local color=empowered and Color(opacity,255,95+105*k,18+84*k) or Color(opacity,249,188,108)
            quad(gui,a,b,c,d,color)
        end
    end
    local function stroke(r,t)
        local s=r.swing
        -- V already has a moving crescent. Never also leave a history of
        -- the third-person blade in the world while strafing or dodging.
        if not s or s.spin or not s.name:match("^attack_") then return end
        local phase=(t-s.start)*s.rate*2
        if phase<.54 or phase>1.50 then return end
        if not trails_on() then
            s[2],s[3],s[4]=nil,nil,nil
            return
        end
        local empowered=not not (S.order_active and S.order_active(r.owner,t))
        if r.dual then
            local hand=dual[s.name]
            if hand=="both" or hand=="right" then
                edge(r,s,3,r.units[3],.83,.19,t,hand=="both",empowered)
            end
            if hand=="both" or hand=="left" then
                edge(r,s,4,r.units[4],.83,.19,t,hand=="both",empowered)
            end
        elseif form[s.name] then
            edge(r,s,2,r.units[2],1.33,.29,t,true,empowered)
        end
    end
    function S.clear_stroke(r)
        local gui,screen=r.stroke_gui,r.vein_gui
        r.stroke_gui,r.vein_gui=nil,nil
        if screen then World.destroy_gui(r.world,screen) end
        if gui then World.destroy_gui(r.world,gui) end
    end
    -- Rotate the displayed ribcage only. The hips, stride, equipped weapon
    -- inventory, camera and network character retain their native transforms.
    local function cast_turn(r,body,t)
        if not (QuaternionBox and Quaternion.dot) then return end
        local age=math.max(0,t-(r.throw_at or t))
        local yaw,lean=0,0
        if r.lance then
            local state=r.throw_state
            if state=="spike_throw" and age<.38 then
                local high=r.aim_weight
                local p=smooth((age+.024)/.128)
                local brake=1-smooth((age-.126)/.254)
                yaw=((high and .098 or -.035)*(1-p)+(high and .447 or .339)*p)*brake
                lean=-(high and .158 or .117)*smooth(age/.096)*(1-smooth((age-.138)/.23))
            elseif state=="spike_windup" and age<.20 then
                local a=smooth(age/.03)
                yaw=r.aim_weight and (.090+.042*a) or -.002*a
            else
                yaw=.090*smooth(raise_phase(r,t))
            end
        end
        local cache=r.cast_turn
        if not cache and yaw==0 and lean==0 then return end
        if not cache then
            if not Unit.has_node(body,"j_spine1") or not Unit.has_node(body,"j_spine_scale") then return end
            cache={node=Unit.node(body,"j_spine1"),parent=Unit.node(body,"j_spine_scale")}
            r.cast_turn=cache
        end
        local n=cache.node
        local current=Unit.local_rotation(body,n)
        -- Two render entry points can observe a single native animation tick.
        -- Reuse its unmodified sample on re-entry so the twist cannot build up.
        local same=cache.after and math.abs(Quaternion.dot(cache.after:unbox(),current))>.999999
        if yaw==0 and lean==0 then
            if same then
                Unit.set_local_rotation(body,n,cache.before:unbox())
                World.update_unit(r.world,body)
            end
            r.cast_turn=nil
            return
        end
        local base=same and cache.before:unbox() or current
        -- Use the actual parent. Recovering it from two already posed
        -- quaternions amplifies rounding on repeated render passes.
        local parent=Unit.world_rotation(body,cache.parent)
        local root=Unit.world_rotation(body,0)
        local offset=Quaternion.multiply(Quaternion.axis_angle(Vector3(0,0,1),yaw),
            Quaternion.axis_angle(Vector3.right(),lean))
        local frame=Quaternion.multiply(Quaternion.inverse(parent),root)
        local twist=Quaternion.multiply(Quaternion.multiply(frame,offset),Quaternion.inverse(frame))
        local posed=Quaternion.multiply(twist,base)
        if cache.before then
            cache.before:store(base);cache.after:store(posed)
        else
            cache.before,cache.after=QuaternionBox(base),QuaternionBox(posed)
        end
        Unit.set_local_rotation(body,n,posed)
        World.update_unit(r.world,body)
    end
    function S.pose_equipment(r,t)
        if not r.visible or r.pose or (r.spin and r.spin~=r.swing) or r.arms_blocked or r.arm_error then return end
        local body=r.units[1]
        local j=r.arm_nodes or nodes(r,body)
        if not j or not Unit.has_animation_state_machine(body) then return end
        local world=r.world
        local paired=r.dual and not r.lance
        World.update_unit(world,body)
        if r.lance or r.cast_turn then cast_turn(r,body,t) end
        if not r.lance and (r.swing or r.guard) then
            if not upper(r,t,body,j) then return end
        else
            r.upper_sample=nil
            local a,b,alpha,tilt,guide,open=choose(r,t)
            if not a then return end
            local basis=Unit.world_rotation(body,0)
            if tilt and tilt>0 then
                local fp=ScriptUnit.has_extension(r.owner,"first_person_system")
                if fp and fp.current_rotation then
                    local view=fp:current_rotation()
                    if view then
                        local pitch=math.asin(math.clamp(Quaternion.forward(view).z,-.6,.6))
                        basis=Quaternion.multiply(basis,Quaternion.axis_angle(Vector3.right(),pitch*tilt))
                    end
                end
            end
            for i=1,6 do
                local q=between(a,b,i,alpha)
                if i==1 or i==4 then
                    local parent=Unit.world_rotation(body,j[i==1 and 7 or 8])
                    q=Quaternion.multiply(Quaternion.inverse(parent),Quaternion.multiply(basis,q))
                end
                Unit.set_local_rotation(body,j[i],q)
            end
            if guide then detail(r,body,a,b,alpha,guide,open) end
            for n=9,paired and 10 or 9 do
                local g=paired and (n==9 and k.knifeR or k.knifeL) or k.grip
                Unit.set_local_position(body,j[n],Vector3(g[1],g[2],g[3]))
                Unit.set_local_rotation(body,j[n],Quaternion.from_elements(g[4],g[5],g[6],g[7]))
            end
        end
        World.update_unit(world,body)
        if paired then refresh(world,r.units[3]);refresh(world,r.units[4])
        elseif not r.lance then refresh(world,r.units[2])
        elseif not r.spike_out then
            refresh(world,r.spike)
            refresh(world,r.trophy)
            refresh(world,r.lower_trophy)
        end
        if not r.lance and not r.stroke_error then
            local ok,err=pcall(stroke,r,t)
            if not ok then
                r.stroke_error=true
                mod:info("Skarrik trail disabled for this display: %s",tostring(err))
            end
        end
    end
end
