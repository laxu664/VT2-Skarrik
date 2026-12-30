return function(mod,S)
    local key="skarrik_warlord_portrait"
    local small="small_"..key
    local feed_id="hero_"..S.name
    local function bind_feed()
        local textures=UISettings and UISettings.breed_textures
        if textures then
            if rawget(textures,feed_id)~=small then rawset(textures,feed_id,small) end
            return true
        end
    end
    function S.portraits(career)
        bind_feed()
        local atlas=UIAtlasHelper._ui_atlas_settings
        for name, entry in pairs(mod:dofile("scripts/mods/skarrik/selection_atlas")) do
            atlas[name] = entry
        end
        career.portrait_image,career.picking_image=key,"medium_"..key
        career.portrait_image_picking,career.portrait_thumbnail=key.."_picking",key.."_thumbnail"
    end
    -- Loot has a dedicated world. The creation frame can be tail-called
    -- away, so rely on the renderer used for drawing the widget.
    local loot_context={ingame_ui=true,ingame_ui_settings=true,hero_view_state_loot=true}
    local function loot_texture(renderer,texture)
        if texture~=key then return texture end
        local meta=type(renderer)=="table" and rawget(renderer,"vmf_data")
        if meta and meta.is_modified and loot_context[meta.ui_renderer_creator] then return key end
        return "unit_frame_portrait_kruber_knight"
    end
    mod:hook("HeroViewStateLoot","_create_portrait_frame_widget",function(func,view,frame,texture,...)
        return func(view,frame,loot_texture(view.loot_ui_renderer,texture),...)
    end)
    -- Frame rewards render on the top GUI, independent of the loot GUI.
    mod:hook("HeroViewStateLoot","_create_player_portrait",function(func,view,id,frame,texture,...)
        return func(view,id,frame,loot_texture(view.ui_top_renderer,texture),...)
    end)
    local function my_career(index)
        local C=S.C
        if not C or not index or index~=C.profile_index or not C.enabled() then return end
        local profile=SPProfiles[index]
        local career=profile and profile.careers and profile.careers[C.index]
        if career and career.name==S.name then return career,C end
    end
    local function podium(func,view,row,...)
        local career,C=my_career(row and row.profile_index)
        if not career then return func(view,row,...) end
        -- The preview rig already holds its own weapons and has a helmet.
        -- Do not re-equip stale equipment or play a donor pose on top of it.
        return {profile_index=C.profile_index,career_index=C.index,hero_name=C.hero,
            skin_name=career.base_skin,preview_items={}}
    end
    mod:hook("LevelEndView","_get_hero_from_score",podium)
    mod:hook("LevelEndViewWeave","get_hero_from_score",podium)
    local function score_rows(func,view,rows,...)
        local C=S.C
        if not C or not rows or not my_career(C.profile_index) then return func(view,rows,...) end
        local copy
        for id,row in pairs(rows) do
            if row.profile_index==C.profile_index and row.career_index~=C.index then
                copy=copy or table.shallow_copy(rows)
                copy[id]=table.shallow_copy(row)
                copy[id].career_index=C.index
            end
        end
        -- Ubersreik5 records the iteration order before building columns.
        -- Realign only its matching map, never a separately sorted scoreboard.
        local ids=copy and view._stats_id_by_widget_index
        if type(ids)=="table" then
            local i,same=0,true
            for id in pairs(rows) do
                i=i+1
                if ids[i]~=id then same=false;break end
            end
            if same and i==#ids then
                local order={}
                for id in pairs(copy) do order[#order+1]=id end
                view._stats_id_by_widget_index=order
            end
        end
        return func(view,copy or rows,...)
    end
    mod:hook("EndViewStateScore","_setup_player_scores",score_rows)
    mod:hook("EndViewStateWeave","_setup_team_results",score_rows)
    mod:hook("HeroWindowCosmeticsLoadoutPoseInventoryConsole","_show_equipped_weapon_pose",function(func,view,...)
        if view._career_name==S.name then return end
        return func(view,...)
    end)
    -- In the custom rig the helmet is part of the body mesh. Preview the
    -- actual slots locally, without changing the shared affiliation list.
    mod:hook("HeroWindowBackgroundConsole","_populate_loadout",function(func,view,...)
        local C=S.C
        if not C or view.hero_name~=C.hero or view.career_index~=C.index or not my_career(C.profile_index) then
            return func(view,...)
        end
        local preview=view.world_previewer
        local slots=InventorySettings.slots_per_affiliation[view:_hero_affiliation()]
        for _,name in pairs(slots) do
            local slot=InventorySettings.slots_by_name[name]
            if slot and name~="slot_hat" and name~="slot_pose" then
                local kind=slot.type
                local item=view.parent:get_temporary_loadout_item(kind) or BackendUtils.get_loadout_item(S.name,name)
                local item_name=item and item.data and item.data.name
                if item_name and (kind=="melee" or kind=="ranged" or preview:item_name_by_slot_type(kind)~=item_name) then
                    local shown=preview:get_equipped_item_info(slot)
                    if not shown or shown.backend_id~=item.backend_id then
                        preview:equip_item(item_name,slot,item.backend_id)
                    end
                end
            end
        end
    end)
    -- No native pose packages exist for the two custom weapons. Leave
    -- communication pages in place and clear any previous hero's weapon tab.
    mod:hook("SocialWheelUI","_inject_weapon_poses",function(func,view,...)
        local player=Managers.player:local_player()
        local unit=player and player.player_unit
        if unit and ALIVE[unit] and player:career_name()==S.name then
            local inv=ScriptUnit.has_extension(unit,"inventory_system")
            local slot=inv and inv:get_wielded_slot_name()
            if slot=="slot_melee" or slot=="slot_ranged" then
                local item=BackendUtils.get_loadout_item(S.name,slot)
                local item_type=item and item.data and item.data.key
                if not item_type or item_type=="skarrik_halberd" or item_type=="skarrik_blades" then
                    if not item_type or not Application.can_get("package","resource_packages/pose_packages/"..item_type) then
                        view._wielded_item_type=nil
                        return view:_reset_social_wheel()
                    end
                end
            end
        end
        return func(view,...)
    end)
    -- Kill notifications normally use a breed texture, which is shared with
    -- another career. Translate only this widget's inputs, never the actual breed.
    local function is_skarrik(player,C)
        if type(player)~="table" then return false end
        local unit=player.player_unit
        local ext=unit and Unit.alive(unit) and ScriptUnit.has_extension(unit,"career_system")
        if ext then return ext:career_name()==S.name end
        local network=player.network_manager
        local index,slot=player._profile_index,player._career_index
        if network and network.profile_synchronizer and player.profile_index and player.career_index then
            index,slot=player:profile_index(),player:career_index()
        end
        local profile=index and index==C.profile_index and SPProfiles[index]
        return profile and profile.display_name==C.hero and slot==C.index
    end
    mod:hook("PositiveReinforcementUI","event_add_positive_enforcement_kill",function(next_method,self,hash,local_player,event,attacker_key,victim_key,...)
        local C=S.C
        if C and C.enabled() and not S.skill_exiting and bind_feed() then
            local attacker,victim=...
            if is_skarrik(attacker,C) then attacker_key=feed_id end
            if is_skarrik(victim,C) then victim_key=feed_id end
        end
        return next_method(self,hash,local_player,event,attacker_key,victim_key,...)
    end)
    -- The downed/death variant sends only a profile, omitting the career index.
    mod:hook("PositiveReinforcementUI","_get_hero_portrait",function(next_method,self,index,slot,...)
        local C=S.C
        if C and C.enabled() and index==C.profile_index and (slot==nil or slot==C.index)
            and SPProfiles[index] and SPProfiles[index].display_name==C.hero then return small end
        return next_method(self,index,slot,...)
    end)
    -- I and H add different view transforms to these per-profile offsets.
    -- Copy the map for each preview. H also shares its input with StartMenuView.
    local framing={
        HeroWindowBackgroundConsole={x=0.41,y=0.57,z=0.33},
        -- Keep the H view's depth and height. Offset the leaning head slightly
        -- from the stock x=0 axis so the chest lines up with the confirm button.
        CharacterSelectionView={x=0.05,y=1.36,z=0.93},
    }
    mod:hook("MenuWorldPreviewer","init",function(next,self,context,positions,id,...)
        local C=S.C
        if C and positions and not positions[C.hero] and C.enabled() then
            local camera=framing[id]
            if id=="HeroWindowCharacterPreview" and not positions.default then
                camera=positions[C.source_hero]
            end
            if camera then
                positions=table.shallow_copy(positions)
                positions[C.hero]=table.shallow_copy(camera)
            end
        end
        return next(self,context,positions,id,...)
    end)
    -- The pose tab passes a map instead of an XYZ vector for custom profiles.
    -- Keep the same origin as the equipment tab before the native lerp runs.
    mod:hook_safe("HeroWindowBackgroundConsole","_update_character_visibility",function(view,layout)
        local C=S.C
        if layout~="pose_selection" or not C or view.hero_name~=C.hero or not C.enabled() then return end
        local preview=view.world_previewer
        local dest=preview and preview._character_destination_location
        if type(dest)=="table" and type(dest[1])~="number" then
            local xyz=dest[C.source_hero] or dest.default
            if type(xyz)=="table" and type(xyz[1])=="number" and type(xyz[2])=="number" and type(xyz[3])=="number" then
                preview._character_destination_location={0,0,0}
            else
                preview._character_destination_location=nil
                preview._lerp_time,preview._lerp_end_time=nil,nil
            end
        end
    end)
    mod:hook_safe("CharacterSelectionStateCharacter","on_enter",function(view)
        S.voice_menu(view,true)
    end)
    mod:hook("CharacterSelectionStateCharacter","on_exit",function(next,view,...)
        S.voice_menu(view,false)
        S.select_voice(view,false)
        return next(view,...)
    end)
    mod:hook_safe("CharacterSelectionStateCharacter","_populate_career_info",function(view,profile,career)
        local selected=S.career and profile==S.C.profile_index and career==S.slot
        S.select_voice(view,selected and not view._bot_selection)
        S.set_perk_text_only(view,selected)
    end)
end
