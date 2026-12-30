return function(mod,S)
    -- The forge only knows PlayFab careers. Its first post-update assumes
    -- several valid weapon and amulet IDs. Never fabricate an ES loadout.
    mod:hook("HeroView","_change_screen_by_name",function(next,view,screen,...)
        if screen=="weave_forge" and S.career and S.C then
            -- Resolve exactly the local profile the forge would query, even
            -- when another career has been highlighted in the inventory.
            local sync=view.profile_synchronizer
            local profile=sync and sync:profile_by_peer(view.peer_id,view.local_player_id)
            if (profile and profile==S.C.profile_index) or (not profile and view._hero_name==S.C.hero) then
                mod:echo(mod:localize("skarrik_forge_unavailable"))
                if view._machine then return end
                local equipment={menu_state_name="overview",menu_sub_state_name="equipment"}
                return next(view,"overview","equipment",equipment)
            end
        end
        return next(view,screen,...)
    end)
    -- H and controller pages accept four separate text perks. The two
    -- keyboard inventory layouts expose only three widgets. Combine the
    -- last two perks there without modifying the shared career definition.
    local compact={display_name="skarrik_rescue_gas",description="skarrik_rescue_gas_desc"}
    mod:hook_safe("HeroWindowCharacterSummary","_populate_career_info",function(view,name)
        if name~=S.name then return end
        local w=view._carrer_info_widgets_by_name
        local third=w and not w.career_perk_4 and w.career_perk_3
        local node=third and view._ui_scenegraph and view._ui_scenegraph[third.scenegraph_id]
        if not node or not third.content or not third.style then return end
        local text=mod:localize(compact.description)
        local style=third.style
        local h=UIUtils.get_text_height(view._ui_renderer,node.size,style.description_text,text)
        third.content.title_text=mod:localize(compact.display_name)
        third.content.description_text=text
        style.description_text.offset[2]=-h
        style.description_text_shadow.offset[2]=-h-2
    end)
    mod:hook_safe("HeroWindowTalents","_populate_career_info",function(view)
        local widgets=view._widgets_by_name
        local third=widgets and not widgets.career_perk_4 and widgets.career_perk_3
        local content=third and third.content
        local tip=content and content.tooltip_data
        if tip and tip.display_name=="skarrik_gas" then
            content.text=mod:localize(compact.display_name)
            content.tooltip_data=compact
        end
    end)
    local records,slots={},{}
    local function saved_frame(items)
        local key=mod:get("skarrik_portrait_frame")
        if type(key)~="string" then return end
        local id=items:get_backend_id_from_cosmetic_item(key)
        local item=id and items:get_item_from_id(id)
        if item and item.data and item.data.slot_type=="frame" then return id,key end
    end
    local function save_frame(items,id)
        local item=id and items:get_item_from_id(id)
        if not S.career or not item or not item.data or item.data.slot_type~="frame" then return false end
        local key=item.override_id or item.ItemId
        if type(key)~="string" or not items:get_backend_id_from_cosmetic_item(key) then return false end
        mod:set("skarrik_portrait_frame",key)
        return true
    end
    local function make_item(slot,key,power)
        local id="skarrik:"..slot
        local data=ItemMasterList[key]
        local item={key=key,ItemId=key,ItemInstanceId=id,backend_id=id,data=data,rarity="plentiful",traits={},properties={},power_level=power}
        records[id],slots[slot]=item,item
    end
    -- VMF stores the choice per player. Only campaign session weapons use it.
    local trait_slots={skarrik_halberd_trait="slot_melee",skarrik_blades_trait="slot_ranged"}
    local melee_traits={
        melee_attack_speed_on_crit=true, melee_timed_block_cost=true, melee_counter_push_power=true,
        melee_increase_damage_on_block=true, melee_reduce_cooldown_on_crit=true, melee_shield_on_assist=true,
    }
    local function trait_for(setting)
        local key=mod:get(setting)
        if melee_traits[key] then return key end
    end
    -- The standard melee property pool. A value of 1 is the top of the
    -- native roll range, not an extra multiplier applied to combat damage.
    local fields={
        skarrik_halberd_trait={"skarrik_halberd_property_1","skarrik_halberd_property_2"},
        skarrik_blades_trait={"skarrik_blades_property_1","skarrik_blades_property_2"},
    }
    local property_owner={}
    S.property_owner=property_owner
    for owner,ids in pairs(fields) do
        for _,id in ipairs(ids) do property_owner[id]=owner end
    end
    local allowed={attack_speed=true,crit_chance=true,crit_boost=true,stamina=true,
        block_cost=true,push_block_arc=true,power_vs_skaven=true,power_vs_chaos=true}
    local versus={power_vs_skaven=true,power_vs_chaos=true}
    local function property(id)
        local key=mod:get(id)
        if allowed[key] then return key end
    end
    local function properties_for(owner,changed)
        local ids=fields[owner]
        local a,b=property(ids[1]),property(ids[2])
        -- Last edit wins. A malformed saved pair has no edit order: keep #1.
        if a and b and (a==b or (versus[a] and versus[b])) then
            local clear=changed==ids[2] and ids[1] or ids[2]
            mod:set(clear,"none")
            if S.clear_property_option then S.clear_property_option(clear) end
            if clear==ids[1] then a=nil else b=nil end
        end
        return a,b
    end
    local function matches(item,key,a,b)
        local props=item.properties
        if item.traits[1]~=key or (a and props[a]~=1) or (b and props[b]~=1) then return false end
        for name in pairs(props) do if name~=a and name~=b then return false end end
        return true
    end
    local function set_weapon(item,key,a,b)
        item.traits=key and {key} or {}
        local props={}
        if a then props[a]=1 end
        if b then props[b]=1 end
        item.properties=props
        item.rarity="unique" -- Session weapons only. DEUS owns its own rarities.
    end
    -- IDs, traits and properties stay attached to the weapon. Only the player's physical
    -- hand slots are permuted. Bots and existing expedition rows have their own order.
    local opposite={slot_melee="slot_ranged",slot_ranged="slot_melee"}
    local swapped=false
    function S.weapon_slot(slot,bot)
        return not bot and swapped and opposite[slot] or slot
    end
    local function hand_item(slot,bot)
        return slots[S.weapon_slot(slot,bot)]
    end
    local pending={}
    mod.on_setting_changed=function(id)
        local owner=property_owner[id]
        if owner then
            properties_for(owner,id)
            pending[owner]=true
        elseif trait_slots[id] or id=="skarrik_swap_weapons" then
            pending[id]=true
        end
    end
    -- The native resync normally draws the freshly equipped weapon. Preserve the
    -- other hand's selection for just the jobs we requested, including late sync.
    local refreshes=setmetatable({},{__mode="k"})
    mod:hook("SimpleInventoryExtension","_spawn_resynced_loadout",function(next_method,inv,job,skip,...)
        if refreshes[job] then
            local target=refreshes[job]
            refreshes[job]=nil
            local current=inv:get_wielded_slot_name()
            if type(target)=="string" then skip=job.slot_id~=target
            elseif current and current~=job.slot_id then skip=true end
        end
        return next_method(inv,job,skip,...)
    end)
    local function acting(u)
        local ext=u and Unit.alive(u) and ScriptUnit.has_extension(u,"weapon_system")
        return ext and ext.current_action_settings
    end
    local function refresh_traits()
        local setting=pending.skarrik_swap_weapons and "skarrik_swap_weapons" or next(pending)
        if not setting or not S.career or S.skill_exiting or not S.C.enabled() then return end
        local swap=setting=="skarrik_swap_weapons"
        local desired=swap and mod:get(setting)==true
        local slot=S.weapon_slot(trait_slots[setting])
        local item=hand_item(slot)
        local key=not swap and trait_for(setting)
        local a,b
        if not swap then a,b=properties_for(setting) end
        if (swap and desired==swapped) or (not swap and matches(item,key,a,b)) then pending[setting]=nil;return end
        -- A changed record also affects the next native wield. Freeze it in
        -- missions and while DEUS owns the loadout, including level transitions.
        local state=Managers.state
        local mode=state and state.game_mode
        if not mode or (mode:game_mode_key()~="inn" and mode:game_mode_key()~="inn_deus") or not S.C.play_session() then return end
        local _,deus=S.run_loadout(false)
        if deus then return end
        local player=Managers.player and Managers.player:local_player()
        local unit=player and player.player_unit
        if not unit or not Unit.alive(unit) then return end
        local career=ScriptUnit.has_extension(unit,"career_system")
        if not career then return end
        local inv
        if career:career_name()==S.name then
            inv=ScriptUnit.has_extension(unit,"inventory_system")
            local status=ScriptUnit.has_extension(unit,"status_system")
            if not inv or not inv._equipment or not inv._items_to_spawn or next(inv._items_to_spawn)
                or not status or status:is_dead() or status:is_disabled() then return end
            local current=inv:get_wielded_slot_name()
            if current~="slot_melee" and current~="slot_ranged" then return end
            if (status.is_blocking and status:is_blocking()) or (status.is_charged and status:is_charged()) then return end
            local eq=inv._equipment
            if acting(eq.left_hand_wielded_unit) or acting(eq.right_hand_wielded_unit)
                or (S.spin_in_progress and S.spin_in_progress(unit)) then return end
            if swap then
                -- Do not replace missing, temporary or still loading equipment.
                for hand in pairs(opposite) do
                    local current_item=hand_item(hand)
                    local equipped=inv:get_slot_data(hand)
                    local data=equipped and equipped.item_data
                    if not data or data.backend_id~=current_item.backend_id or data.name~=current_item.key then return end
                end
                -- Publish the complete mapping before the first resync. The native
                -- queue sends each slot and its buffs after the new loadout is synced.
                swapped=desired
                pending[setting]=nil
                for _,hand in ipairs({opposite[current],current}) do
                    local target=hand_item(hand)
                    inv:create_equipment_in_slot(hand,target.backend_id,1)
                    local job=inv._items_to_spawn[hand]
                    if job and job.item_data and job.item_data.backend_id==target.backend_id then refreshes[job]=current end
                end
                return
            end
            local equipped=inv:get_slot_data(slot)
            local data=equipped and equipped.item_data
            if not data or data.backend_id~=item.backend_id or data.name~=item.key then return end
        end
        if swap then swapped=desired;pending[setting]=nil;return end
        set_weapon(item,key,a,b)
        pending[setting]=nil
        if inv then
            inv:create_equipment_in_slot(slot,item.backend_id,1)
            local job=inv._items_to_spawn[slot]
            if job and job.item_data and job.item_data.backend_id==item.backend_id then refreshes[job]=true end
        end
    end
    -- The native grid and its filter read item.data.can_wield directly.
    -- Extend the three adventure types only. The original list is also shared
    -- by unrelated cosmetics, currency and other heroes.
    local accessories={slot_necklace="necklace",slot_ring="ring",slot_trinket_1="trinket"}
    local saved_key="skarrik_accessories_v1"
    local function enable_accessories()
        local eligible={necklace=true,ring=true,trinket=true}
        for _,data in pairs(ItemMasterList) do
            if type(data)=="table" and eligible[rawget(data,"slot_type")] and data.rarity~="magic" then
                local list=data.can_wield
                if type(list)=="table" and table.contains(list,S.C.source) and not table.contains(list,S.name) then
                    local allowed=table.shallow_copy(list)
                    allowed[#allowed+1]=S.name
                    data.can_wield=allowed
                end
            end
        end
    end
    function S.prepare_items()
        enable_accessories()
        swapped=mod:get("skarrik_swap_weapons")==true
        make_item("slot_melee","skarrik_halberd",300)
        make_item("slot_ranged","skarrik_blades",300)
        make_item("slot_skin",S.career.base_skin,nil)
        for id,slot in pairs(trait_slots) do set_weapon(slots[slot],trait_for(id),properties_for(id)) end
    end
    local function active_row(bot)
        if S.run_loadout then return S.run_loadout(bot) end
    end
    local function weapon_slot(slot)
        return slot=="slot_melee" or slot=="slot_ranged"
    end
    -- Keep real instance IDs, not item keys. Two identical necklaces may have
    -- different properties. Re-resolve on read after rerolls, salvage or login.
    local function accessory(items,id,slot)
        if (type(id)~="string" and type(id)~="number") or records[id] then return end
        local item=items:get_item_from_id(id)
        local data=item and item.data
        if not data or item.backend_id~=id or item.rarity=="magic" or data.rarity=="magic"
            or data.slot_type~=accessories[slot] or not data.slot_type then return end
        if type(data.can_wield)=="table" and table.contains(data.can_wield,S.C.source) then return item end
    end
    local function saved_accessory(items,slot)
        local saved=mod:get(saved_key)
        if type(saved)=="table" then return accessory(items,saved[slot],slot) end
    end
    local function save_accessory(items,id,slot)
        if not S.career or not S.C.enabled() or not accessories[slot] then return false end
        local _,deus=active_row(false)
        if deus or not accessory(items,id,slot) then return false end
        local saved=mod:get(saved_key)
        local copy=type(saved)=="table" and table.shallow_copy(saved) or {}
        if copy[slot]~=id then
            copy[slot]=id
            mod:set(saved_key,copy)
        end
        return true
    end
    local function own_row(items,source,bot,live,deus)
        local result=table.shallow_copy(source or {})
        result.slot_hat,result.slot_pose=nil,nil
        for slot,item in pairs(slots) do
            local hand=S.weapon_slot(slot,bot)
            result[hand]=live and weapon_slot(hand) and live[hand] or item.backend_id
        end
        if not bot then
            if not deus then
                for slot in pairs(accessories) do
                    local item=saved_accessory(items,slot)
                    if item then result[slot]=item.backend_id end
                end
            end
            local _,key=saved_frame(items)
            if key then result.slot_frame=key end
        end
        return result
    end
    local function row(items,bot)
        return own_row(items,items:get_loadout_by_career_name(S.C.source,bot),bot,active_row(bot))
    end
    local readers={}
    function readers.get_item_from_id(next,self,id,...)
        if records[id] then return records[id] end
        return next(self,id,...)
    end
    -- Victory statistics ask for the name of both weapons by backend ID.
    -- PlayFab's get_item_name indexes its real item map directly, bypassing
    -- get_item_from_id. Keep virtual equipment out of that persistent map.
    function readers.get_item_name(next,self,id,...)
        local item=records[id]
        if item then return item.key end
        return next(self,id,...)
    end
    -- Spawn and the gear UI ask for power by backend ID, independently of
    -- get_loadout_item. Read only our three exact session records. A later
    -- instance hook can skip the class-level get_item_from_id chain entirely.
    function readers.get_item_power_level(next,self,id,...)
        local item=records[id]
        if item then return item.power_level end
        return next(self,id,...)
    end
    function readers.get_item_masterlist_data(next,self,id,...)
        if records[id] then return records[id].data end
        return next(self,id,...)
    end
    function readers.get_skin(next,self,id,...)
        if records[id] then return records[id].skin end
        return next(self,id,...)
    end
    function readers.get_loadout_by_career_name(next,self,career,bot,...)
        if career==S.name then return row(self,bot) end
        return next(self,career,bot,...)
    end
    function readers.get_loadout_item_id(next,self,career,slot,bot,...)
        if career==S.name then
            if weapon_slot(slot) then
                local live=active_row(bot)
                if live and live[slot] then return live[slot] end
            end
            if slots[slot] then return hand_item(slot,bot).backend_id end
            if slot=="slot_hat" or slot=="slot_pose" then return nil end
            if accessories[slot] and not bot then
                local _,deus=active_row(false)
                if not deus then
                    local item=saved_accessory(self,slot)
                    if item then return item.backend_id end
                end
            end
            if slot=="slot_frame" and not bot then
                local id=saved_frame(self)
                if id then return id end
            end
            career=S.C.source
        end
        return next(self,career,slot,bot,...)
    end
    function readers.set_loadout_item(next,self,id,career,slot,...)
        if career==S.name then
            if weapon_slot(slot) and S.set_run_weapon then return S.set_run_weapon(id,slot) end
            if accessories[slot] then return save_accessory(self,id,slot) end
            return slot=="slot_frame" and save_frame(self,id)
        end
        if records[id] then return false end
        return next(self,id,career,slot,...)
    end
    -- UI item comparisons read the entire loadout map on the active items
    -- instance. Its methods can be shadowed by the backend or another mod.
    -- Only ever overlay a copy, including for the shared bot cache.
    local function overlay(items,bot,all,...)
        if not S.career or not slots.slot_skin or type(all)~="table" then return all,... end
        local v=all[S.name]
        local live,deus=active_row(bot)
        if type(v)=="table" and v.slot_melee==(live and live.slot_melee or hand_item("slot_melee",bot).backend_id)
            and v.slot_ranged==(live and live.slot_ranged or hand_item("slot_ranged",bot).backend_id) and v.slot_skin==slots.slot_skin.backend_id then
            return all,...
        end
        local copy=table.shallow_copy(all)
        copy[S.name]=own_row(items,all[S.C.source],bot,live,deus)
        return copy,...
    end
    function readers.get_loadout(next,self,...)
        return overlay(self,false,next(self,...))
    end
    function readers.get_bot_loadout(next,self,...)
        return overlay(self,true,next(self,...))
    end
    mod:hook("BackendInterfaceCommon","can_wield",function(next,self,career,data,...)
        if S.career and career==S.name and data then
            if data==slots.slot_melee.data or data==slots.slot_ranged.data or data==slots.slot_skin.data then return true end
        end
        return next(self,career,data,...)
    end)
    for name,fn in pairs(readers) do mod:hook("BackendInterfaceItemPlayfab",name,fn) end
    -- A VMF instance chain can appear after registration (or on reconnect).
    -- Track individual methods, not just the backend. Leave inherited item
    -- getters on their class chain so other careers keep their own hooks.
    local hooked=setmetatable({},{__mode="k"})
    local function bind_instance(items,bound,name)
        if bound[name] then return end
        local map=name=="get_loadout" or name=="get_bot_loadout"
        if type(rawget(items,name))=="function" or (map and type(items[name])=="function") then
            mod:hook(items,name,readers[name])
            bound[name]=true
        end
    end
    local function check_instance(items,all)
        if not items then return end
        local bound=hooked[items]
        if not bound then
            bound={}
            hooked[items]=bound
            all=true
        end
        if all then
            for name in pairs(readers) do bind_instance(items,bound,name) end
        else
            bind_instance(items,bound,"get_item_from_id")
            bind_instance(items,bound,"get_item_power_level")
            bind_instance(items,bound,"get_item_name")
        end
    end
    function S.check_backend()
        if S.register_wastes and S.career then S.register_wastes() end
        local backend=Managers.backend
        if backend and backend.get_interface then
            check_instance(backend:get_interface("items"),true)
            refresh_traits()
        end
    end
    mod:hook(BackendUtils,"get_loadout_item",function(next,career,slot,bot,...)
        if career==S.name then
            if weapon_slot(slot) then
                local live,deus=active_row(bot)
                if live and live[slot] then return deus:get_loadout_item(live[slot]) end
            end
            if slots[slot] then
                -- The very first spawn can precede the next half-second update.
                local backend=Managers.backend
                if backend and backend.get_interface then check_instance(backend:get_interface("items"),false) end
                return hand_item(slot,bot)
            end
            if slot=="slot_hat" or slot=="slot_pose" then return nil end
            if accessories[slot] and not bot then
                local _,deus=active_row(false)
                if not deus then
                    local item=saved_accessory(Managers.backend:get_interface("items"),slot)
                    if item then return item end
                end
            end
            if slot=="slot_frame" and not bot then
                local items=Managers.backend:get_interface("items")
                local id=saved_frame(items)
                if id then return items:get_item_from_id(id) end
            end
            return next(S.C.source,slot,bot,...)
        end
        return next(career,slot,bot,...)
    end)
    mod:hook(BackendUtils,"set_loadout_item",function(next,id,career,slot,...)
        if career==S.name then
            if weapon_slot(slot) and S.set_run_weapon then return S.set_run_weapon(id,slot) end
            if accessories[slot] then return save_accessory(Managers.backend:get_interface("items"),id,slot) end
            return slot=="slot_frame" and save_frame(Managers.backend:get_interface("items"),id)
        end
        if records[id] then return false end
        return next(id,career,slot,...)
    end)
    -- These two native tooltip/salvage lookups bypass get_loadout and scan
    -- PlayFab presets. Never put a mod career in those persistent presets.
    local function selected(items,id)
        if not S.career or not id then return end
        local saved=mod:get(saved_key)
        if type(saved)=="table" then
            for slot in pairs(accessories) do
                if saved[slot]==id then return accessory(items,id,slot) end
            end
        end
    end
    mod:hook("BackendInterfaceItemPlayfab","equipped_by_loadout",function(next_method,items,id,...)
        local result=next_method(items,id,...)
        if selected(items,id) then
            result=table.shallow_copy(result)
            result[S.name]={1,num_loadouts=1}
        end
        return result
    end)
    mod:hook("BackendInterfaceItemPlayfab","is_equipped_by_any_loadout",function(next_method,items,id,...)
        local result=next_method(items,id,...)
        if selected(items,id) then
            result=table.shallow_copy(result)
            result[#result+1]=S.name.."_1"
        end
        return result
    end)
    for _,name in ipairs({"get_career_loadouts","get_default_loadouts"}) do
        mod:hook("BackendInterfaceItemPlayfab",name,function(next,self,career,...)
            if career==S.name then return {row(self,false)} end
            return next(self,career,...)
        end)
    end
    for _,name in ipairs({"get_selected_career_loadout","set_loadout_index","add_loadout","delete_loadout"}) do
        mod:hook("BackendInterfaceItemPlayfab",name,function(next,self,career,...)
            if career==S.name then return 1 end
            return next(self,career,...)
        end)
    end
    local function unlocked()
        if not S.C then return 0 end
        local xp=ExperienceSettings.get_experience(S.C.hero)
        return math.min(6,math.floor(ExperienceSettings.get_level(xp or 0)/5))
    end
    local function load_talents(saved)
        saved=saved or mod:get("talents")
        local rows=unlocked()
        local out={}
        for i=1,6 do
            local n=type(saved)=="table" and saved[i]
            out[i]=i<=rows and type(n)=="number" and n%1==0 and n>=1 and n<=3 and n or 0
        end
        return out
    end
    mod:hook("BackendInterfaceTalentsPlayfab","get_talent_ids",function(next,self,career,optional,...)
        if career==S.name and optional then optional=load_talents(optional) end
        return next(self,career,optional,...)
    end)
    for _,name in ipairs({"get_talents","get_bot_talents","get_career_talents","get_default_talents"}) do
        local nested=name=="get_career_talents" or name=="get_default_talents"
        mod:hook("BackendInterfaceTalentsPlayfab",name,function(next,self,career,...)
            if career==S.name then
                local choices=load_talents()
                return nested and {choices} or choices
            end
            return next(self,career,...)
        end)
    end
    mod:hook("BackendInterfaceTalentsPlayfab","set_talents",function(next,self,career,choices,...)
        if career~=S.name then return next(self,career,choices,...) end
        if type(choices)~="table" or #choices~=6 then return false end
        local unlocked_rows=unlocked()
        for i=1,6 do
            local v=choices[i]
            if type(v)~="number" or v%1~=0 or v<0 or v>3 or (i>unlocked_rows and v~=0) then return false end
        end
        mod:set("talents",table.clone(choices))
        return true
    end)
end
