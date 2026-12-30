return function(mod,S)
    local spike="skarrik_back_spike"
    local edict_profile="skarrik_edict_javelin"
    local gear={
        slot_melee={key="skarrik_halberd",base="es_halberd"},
        slot_ranged={key="skarrik_blades",base="we_dual_wield_swords"},
        slot_career_skill_weapon={key=spike,base="we_javelin"},
    }
    -- Use the weapon carried by this packet, never the receiver's F4 choice.
    -- Keep the career weapon separate from the two melee-capable hand slots.
    local function gear_for(slot,key)
        if not key or not gear[slot] then return end
        if slot=="slot_career_skill_weapon" then return gear[slot] end
        if key==gear.slot_melee.key or key==gear.slot_melee.base then return gear.slot_melee end
        if key==gear.slot_ranged.key or key==gear.slot_ranged.base then return gear.slot_ranged end
    end
    local source_to_wire,source_from_wire={},{}
    for _,weapon in pairs(gear) do
        source_to_wire[weapon.key]=weapon.base
        source_from_wire[weapon.base]=weapon.key
    end
    local function pack(...) return {n=select("#",...),...} end
    local function skarrik_unit(unit)
        if not S.career or not unit or not Unit.alive(unit) then return false end
        local ext=ScriptUnit.has_extension(unit,"career_system")
        if ext then return ext:career_name()==S.name end
        local player=Managers.player:owner(unit)
        return player and player:profile_index()==S.C.profile_index and player:career_index()==S.slot
    end
    mod:hook("LoadoutUtils","sync_loadout_slot",function(next,player,slot,item,...)
        local weapon=gear_for(slot,item and item.key)
        if weapon and item and item.key==weapon.key then
            item=table.shallow_copy(item)
            item.key=weapon.base
        end
        return next(player,slot,item,...)
    end)

    -- The host receives the client's wield-only buffs for *both* weapons.
    -- Native set_buffs_to_slot already cached them before calling _refresh_buffs.
    -- An update for a stowed weapon must not replace the active weapon's buffs.
    mod:hook("SimpleHuskInventoryExtension","_refresh_buffs",function(next_method,inv,buffs,reason,slot,...)
        if reason=="wield" and (slot=="slot_melee" or slot=="slot_ranged")
            and inv._career_name==S.name and inv.wielded_slot~=slot then
            local data=inv._equipment.slots[slot]
            local name=data and data.item_data and data.item_data.name
            local weapon=gear_for(slot,name)
            if weapon and name==weapon.key then return end
        end
        return next_method(inv,buffs,reason,slot,...)
    end)
    -- The career weapon has no native wield-buff bucket on a husk. Clear the
    -- previous melee trait while the stave is out; returning restores it natively.
    mod:hook_safe("SimpleHuskInventoryExtension","wield",function(inv,slot)
        if slot~="slot_career_skill_weapon" or inv.wielded_slot~=slot or inv._career_name~=S.name
            or not Managers.player.is_server or inv._slot_buffs.wield[slot] then return end
        local data=inv._equipment.slots[slot]
        if data and data.item_data and data.item_data.name==spike and #inv.current_item_buffs.wield>0 then
            inv:_refresh_buffs({},"wield",slot)
        end
    end)

    mod:hook("PlayerManager","player_loadouts",function(next,self,...)
        local loadouts=next(self,...)
        if not S.career then return loadouts end
        local view=loadouts
        for id,player in pairs(self:players()) do
            local slots=loadouts[id]
            if slots and player:profile_index()==S.C.profile_index and player:career_index()==S.slot then
                local shown=slots
                for slot in pairs(gear) do
                    local item=slots[slot]
                    local weapon=gear_for(slot,item and item.key)
                    if weapon and item.key==weapon.base then
                        if shown==slots then
                            if view==loadouts then view=table.shallow_copy(loadouts) end
                            shown=table.shallow_copy(slots)
                            view[id]=shown
                        end
                        local entry=table.shallow_copy(item)
                        entry.key,entry.ItemId,entry.data=weapon.key,weapon.key,ItemMasterList[weapon.key]
                        shown[slot]=entry
                    end
                end
            end
        end
        return view
    end)

    mod:hook("GearUtils","hot_join_sync",function(next,peer,unit,equipment,...)
        local view=equipment
        for slot in pairs(gear) do
            local entry=equipment.slots[slot]
            local weapon=gear_for(slot,entry and entry.item_data and entry.item_data.name)
            if weapon and entry.item_data.name==weapon.key then
                if view==equipment then
                    view=table.shallow_copy(equipment)
                    view.slots=table.shallow_copy(equipment.slots)
                end
                local mapped=table.shallow_copy(entry)
                mapped.item_data=table.shallow_copy(entry.item_data)
                mapped.item_data.name=weapon.base
                view.slots[slot]=mapped
            end
        end
        return next(peer,unit,view,...)
    end)

    local equipment_rpcs={rpc_add_equipment=true,rpc_add_inventory_slot_item=true}
    local damage_fields={rpc_attack_hit=1,rpc_buff_on_attack=8,rpc_add_damage=11,rpc_add_damage_network=11}
    local function wire_args(rpc,...)
        if equipment_rpcs[rpc] then
            local unit,slot_id,item_id=...
            local weapon=gear_for(rawget(NetworkLookup.equipment_slots,slot_id),rawget(NetworkLookup.item_names,item_id))
            local items=NetworkLookup.item_names
            if weapon and rawget(items,item_id)==weapon.key then
                return unit,slot_id,items[weapon.base],select(4,...)
            end
        end
        local field=damage_fields[rpc]
        if field then
            local sources=NetworkLookup.damage_sources
            local source_id=select(field,...)
            local source=rawget(sources,source_id)
            local base=source_to_wire[source]
            if base then
                local values=pack(...)
                if rpc=="rpc_attack_hit" and source==spike and rawget(NetworkLookup.damage_profiles,values[7])==edict_profile then
                    base="we_javelin_magic"
                    values[7]=NetworkLookup.damage_profiles[S.edict_base_profile]
                end
                values[field]=sources[base]
                return unpack(values,1,values.n)
            end
        end
        return ...
    end
    for _,method in ipairs({"send_rpc_clients","send_rpc_server","send_rpc_all"}) do
        mod:hook("NetworkTransmit",method,function(next,self,rpc,...)
            return next(self,rpc,wire_args(rpc,...))
        end)
    end
    for _,method in ipairs({"send_rpc","send_rpc_clients_except"}) do
        mod:hook("NetworkTransmit",method,function(next,self,rpc,peer,...)
            return next(self,rpc,peer,wire_args(rpc,...))
        end)
    end
    for _,method in ipairs({"rpc_add_equipment","rpc_add_inventory_slot_item"}) do
        mod:hook("InventorySystem",method,function(next,self,channel,unit,slot_id,item_id,...)
            local weapon=gear_for(rawget(NetworkLookup.equipment_slots,slot_id),rawget(NetworkLookup.item_names,item_id))
            local items=NetworkLookup.item_names
            if weapon and rawget(items,item_id)==weapon.base and skarrik_unit(self.unit_storage:unit(unit)) then
                item_id=items[weapon.key]
            end
            return next(self,channel,unit,slot_id,item_id,...)
        end)
    end
    mod:hook("WeaponSystem","rpc_attack_hit",function(next,self,channel,source_id,attacker,hit,zone,pos,dir,profile_id,...)
        local sources=NetworkLookup.damage_sources
        local source=rawget(sources,source_id)
        local mapped=source_from_wire[source]
        local empowered=source=="we_javelin_magic" and rawget(NetworkLookup.damage_profiles,profile_id)==S.edict_base_profile
        if channel and (mapped or empowered) and not select(11,...) and skarrik_unit(self.unit_storage:unit(attacker)) then
            source_id=sources[empowered and spike or mapped]
            if empowered then profile_id=NetworkLookup.damage_profiles[edict_profile] end
        end
        return next(self,channel,source_id,attacker,hit,zone,pos,dir,profile_id,...)
    end)
    mod:hook("BuffSystem","rpc_buff_on_attack",function(next,self,channel,attacker,hit,attack_type,critical,zone,target,buff_type,source,...)
        local sources=NetworkLookup.damage_sources
        local mapped=source_from_wire[rawget(sources,source)]
        if mapped and skarrik_unit(self.unit_storage:unit(attacker)) then source=sources[mapped] end
        return next(self,channel,attacker,hit,attack_type,critical,zone,target,buff_type,source,...)
    end)

    -- Each pair uses stock network IDs and a stock javelin action. The crossed
    -- item/template pairs are distinct from all three native javelins.
    local projectile_variants={
        default={item="we_javelin",template="javelin_template_vs"},
        throw_charged={item="we_javelin_magic",template="javelin_template_vs"},
        shoot_charged={item="vs_we_javelin",template="javelin_template"},
    }
    mod:hook("UnitSpawner","set_gameobject_initializer_data",function(next,self,initializers,extractors,...)
        local encode,decode=initializers.player_projectile_unit,extractors.player_projectile_unit
        initializers,extractors=table.shallow_copy(initializers),table.shallow_copy(extractors)
        initializers.player_projectile_unit=function(...)
            local wire=encode(...)
            local lookup=NetworkLookup
            if rawget(lookup.item_template_names,wire.item_template_name)==spike then
                local variant=projectile_variants[rawget(lookup.sub_actions,wire.sub_action_name)]
                wire.item_name=lookup.item_names[variant.item]
                wire.item_template_name=lookup.item_template_names[variant.template]
                wire.sub_action_name=lookup.sub_actions.throw_charged
            end
            return wire
        end
        extractors.player_projectile_unit=function(...)
            local template,data=decode(...)
            local projectile=data.projectile_system
            if S.career and projectile.action_name=="action_one" and projectile.sub_action_name=="throw_charged" then
                for mode,variant in pairs(projectile_variants) do
                    if projectile.item_name==variant.item and projectile.item_template_name==variant.template then
                        projectile.item_name,projectile.item_template_name,projectile.sub_action_name=spike,spike,mode
                        data.projectile_impact_system.item_name=spike
                        break
                    end
                end
            end
            return template,data
        end
        return next(self,initializers,extractors,...)
    end)
end
