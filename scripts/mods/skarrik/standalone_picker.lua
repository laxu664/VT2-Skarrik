return function(mod,C)
    local function chaos_profile()
        local host=get_mod("chaos_warrior")
        local chaos=host and host.chaos
        if chaos and chaos.registered and (not host.is_enabled or host:is_enabled()) and chaos.enabled() then return SPProfiles[chaos.profile_index] end
    end
    -- The join popup builds and navigates its columns using ProfilePriority.
    -- Give only that popup an extra column. The bot and matchmaking priority
    -- lists elsewhere in the game still belong to their original owners.
    local function restore_priority(original,ok,...)
        _G.ProfilePriority=original
        if not ok then error((...),0) end
        return ...
    end
    local function with_order(order,func,self,...)
        if not order or order==ProfilePriority then return func(self,...) end
        local original=ProfilePriority
        _G.ProfilePriority=order
        return restore_priority(original,pcall(func,self,...))
    end
    local function with_picker_order(func,self,...)
        return with_order(self._skarrik_join_order,func,self,...)
    end
    local function show_browser_portrait(self,area,visible,order)
        local list=self["_lobby_info_box_"..area.."_widgets"]
        local by_name=self["_lobby_info_box_"..area.."_widgets_by_name"]
        if not list or not by_name or not by_name.hero_tabs then return end
        self._skarrik_browser_tabs=self._skarrik_browser_tabs or {}
        local tabs=self._skarrik_browser_tabs[area]
        if not tabs or (by_name.hero_tabs~=tabs.base and by_name.hero_tabs~=tabs.extended) then
            tabs={base=by_name.hero_tabs}
            self._skarrik_browser_tabs[area]=tabs
        end
        if visible and not tabs.extended then
            local icons={}
            for i,index in ipairs(order) do icons[i]=SPProfiles[index].ui_portrait end
            local scale=.75*(#order-1)/#order
            local definition=UIWidgets.create_icon_selector("lobby_info_hero_tabs",{96*scale,112*scale},
                icons,5*scale,true,{86*scale,108*scale},true)
            tabs.extended=UIWidget.init(definition)
        end
        local wanted=visible and tabs.extended or tabs.base
        for i,widget in ipairs(list) do
            if widget==by_name.hero_tabs then list[i]=wanted;break end
        end
        by_name.hero_tabs=wanted
    end
    mod:hook("StartGameWindowLobbyBrowser","_setup_lobby_info_box",function(func,self,lobby,...)
        local expected=C.lobby_value(lobby.mechanism)
        local visible=expected and tostring(lobby[C.lobby_profile_key])==expected
        local order
        if visible then
            order=table.shallow_copy(ProfilePriority)
            local present=false
            for _,id in ipairs(order) do if id==C.profile_index then present=true;break end end
            if not present then order[#order+1]=C.profile_index end
        end
        show_browser_portrait(self,"base",visible,order)
        return with_order(order,func,self,lobby,...)
    end)
    mod:hook("PopupProfilePicker","_create_ui_elements",function(func,self,...)
        if not C.enabled() or not C.registered then return func(self,...) end
        local order={}
        local column
        for i,index in ipairs(ProfilePriority) do
            order[i]=index
            if index==C.profile_index then column=i end
        end
        local chaos=chaos_profile()
        if chaos then
            local present=false
            for _,index in ipairs(order) do
                if index==chaos.index then present=true;break end
            end
            if not present then order[#order+1]=chaos.index end
        end
        column=column or #order+1
        order[column]=C.profile_index
        self._skarrik_join_order,self._skarrik_join_column=order,column
        with_picker_order(func,self,...)
        -- Fit the six native-size icons inside the original five-column span.
        local icons=self._hero_icon_widgets
        local step=124*4/(#icons-1)
        for i,widget in ipairs(icons) do widget.offset[1]=(i-1)*step end
    end)
    -- Availability can depend on the TARGET room's advertised rules, rather
    -- than the local toggle or the old session we are leaving. Keep its ID in
    -- all three query paths; policy mods resolve their own fields from it.
    local function lobby_query(lobby)
        return {id=lobby.id and lobby:id(),reserved_profiles=lobby:lobby_data("reserved_profiles")}
    end
    mod:hook("PopupProfilePicker","_update_occupied_profiles",function(func,self,...)
        if self._skarrik_join_order and self._makeshift_lobby_data and self._lobby_client then
            local lobby=self._lobby_client
            self._makeshift_lobby_data.id=lobby.id and lobby:id()
        end
        local result=C.pack(with_picker_order(func,self,...))
        if self._skarrik_join_column and self._lobby_client and not C.lobby_accepts_profile(self._lobby_client) then
            local marker=self._hero_icon_widgets[self._skarrik_join_column]
            if marker then marker.content.taken=true end
            if self._selected_profile_index==C.profile_index then self:set_select_button_enable_state(false) end
        end
        return C.unpack(result)
    end)
    for _,method in ipairs({"_handle_mouse_selection","_handle_gamepad_selection"}) do
        mod:hook("PopupProfilePicker",method,with_picker_order)
    end
    mod:hook("PopupProfilePicker","_set_hero_icon_selected",function(func,self,column,...)
        if self._skarrik_join_column and self._selected_profile_index==C.profile_index then
            column=self._skarrik_join_column
            self._selected_hero_column=column
        end
        return func(self,column,...)
    end)
    mod:hook("PopupProfilePicker","show",function(func,self,index,career,timer,browser,difficulty,lobby,party,locked,...)
        if self._skarrik_join_order and index==C.profile_index then
            local data=lobby_query(lobby)
            -- Use the effective native query: More Players replaces it when
            -- duplicate heroes are allowed. A host refusal outranks stale data.
            local free=ProfileSynchronizer.is_free_in_lobby(index,data,party)
            local mm=Managers.matchmaking
            local join=mm and mm._state
            if join and join.lobby_client==lobby and mm.selected_profile_index==index
                and join._denied_reason=="profile_declined" and free then locked=index end
            if locked==index or not free or not C.lobby_accepts_profile(lobby) then
                -- Open on a visible, playable career. Native input still owns
                -- confirmation, cancellation, polling and the reservation RPC.
                local dlcs=Managers.backend:get_interface("dlcs")
                local attributes=Managers.backend:get_interface("hero_attributes")
                for _,other in ipairs(self._skarrik_join_order) do
                    if other~=index and other~=locked and ProfileSynchronizer.is_free_in_lobby(other,data,party) then
                        local profile=SPProfiles[other]
                        local level=ExperienceSettings.get_level(attributes:get(profile.display_name,"experience") or 0)
                        for i=1,math.min(#profile.careers,self._num_max_career_columns) do
                            local choice=profile.careers[i]
                            if not dlcs:is_unreleased_career(choice.name) and choice:is_unlocked_function(profile.display_name,level) then
                                return func(self,other,i,timer,browser,difficulty,lobby,party,locked,...)
                            end
                        end
                    end
                end
                -- All heroes taken: show the occupied Chaos column. Native
                -- polling keeps confirm disabled and leaves cancel available.
            end
        end
        return func(self,index,career,timer,browser,difficulty,lobby,party,locked,...)
    end)
    mod:hook("PopupProfilePicker","set_result",function(func,self,accepted,...)
        if accepted and self._skarrik_join_order and self._selected_profile_index==C.profile_index then
            -- Input can change columns after the native availability poll on
            -- the same frame. Recheck before sending the guest's choice.
            local data=lobby_query(self._lobby_client)
            if not C.lobby_accepts_profile(self._lobby_client) or self._optional_locked_profile_index==C.profile_index
                or not ProfileSynchronizer.is_free_in_lobby(C.profile_index,data,self._reserved_party_id) then
                self:set_select_button_enable_state(false)
                return
            end
        end
        return func(self,accepted,...)
    end)
    local definitions_path="scripts/ui/views/character_selection_view/states/definitions/character_selection_state_character_definitions"
    local function profiles()
        local priority=PlayerData and PlayerData.bot_spawn_priority
        return priority and priority[1] and priority or ProfileIndexToPriorityIndex
    end
    local function active(self)
        local layout=self._skarrik_selection
        return layout and layout.projected and layout
    end
    local function new_career_widget(definitions,career,index,priority)
        local definition=C.copy(definitions.hero_widget)
        local widget=UIWidget.init(definition)
        local content=widget.content
        content.career_settings,content.portrait=career,"medium_"..career.portrait_image
        local attrs=Managers.backend:get_interface("hero_attributes")
        local hero=career.profile_name or C.hero
        local level=ExperienceSettings.get_level(attrs:get(hero,"experience") or 0)
        local unlocked,reason,dlc,localized=career:is_unlocked_function(hero,level)
        content.locked,content.dlc_name=not unlocked,dlc
        content.locked_reason=not unlocked and (localized and reason or reason and Localize(reason)) or nil
        if index and (attrs:get(hero,"bot_career") or attrs:get(hero,"career") or 1)==index then
            content.bot_selected=true
            content.bot_priority=priority
        end
        return widget
    end
    local function position(rows,pitch,top,projected)
        for row,data in ipairs(rows) do
            for column,entry in ipairs(data) do
                -- Death Control paints its card over wizard 4. The visible Storm
                -- Mage slot is still the fifth, independent of registration order.
                local slot=projected and entry.visual_column or column
                if projected and entry.widget.content.career_settings.name=="bw_storm_mage" then slot=5 end
                entry.widget.offset[1],entry.widget.offset[2]=(slot-1)*124,top-(row-1)*pitch
            end
        end
    end
    local function select_display(self)
        local layout=active(self)
        if not layout then return end
        local selected
        for row,entries in ipairs(layout.rows) do
            for column,entry in ipairs(entries) do
                local content=entry.widget.content
                local matches=entry.profile==self._selected_profile_index and entry.career==self._selected_career_index
                content.button_hotspot.is_selected=matches
                if matches then
                    self._selected_hero_row,self._selected_hero_column=row,column
                    selected=content
                end
            end
        end
        self:_set_hero_icon_selected(self._selected_hero_row)
        local locked=self._widgets_by_name and self._widgets_by_name.locked_info_text
        if selected and locked then
            locked.content.locked=selected.locked_reason or selected.locked
            locked.content.text=selected.locked_reason
            locked.content.visible=selected.locked_reason~=nil and selected.locked_reason~=false
        end
    end
    local function use_native_layout(self)
        local layout=self._skarrik_selection
        if not layout then return end
        layout.projected=false
        self._hero_widgets,self._hero_icon_widgets=layout.native_widgets,layout.native_icons
        self._num_hero_columns,self._num_max_hero_rows=layout.native_columns,#layout.native_rows
        position(layout.native_rows,144,0)
        for row,icon in ipairs(layout.native_icons) do
            if row<layout.faction_row then
                icon.offset[2]=-(row-1)*144
                if icon.style and icon.style.holder then icon.style.holder.texture_size={48,144} end
            end
        end
        local found=false
        for row,entries in ipairs(layout.native_rows) do
            for column,entry in ipairs(entries) do
                if entry.profile==self._selected_profile_index and entry.career==self._selected_career_index then
                    self._selected_hero_row,self._selected_hero_column=row,column
                    found=true
                end
            end
        end
        if not found and layout.native_rows[1] and layout.native_rows[1][1] then
            local entry=layout.native_rows[1][1]
            self._selected_profile_index,self._selected_career_index=entry.profile,entry.career
            self._selected_hero_row,self._selected_hero_column=1,1
        end
        self:_set_hero_icon_selected(self._selected_hero_row)
        local locked=self._widgets_by_name and self._widgets_by_name.locked_info_text
        if locked and layout.locked_offset then locked.offset[1],locked.offset[2]=layout.locked_offset[1],layout.locked_offset[2] end
    end
    local function setup(self)
        if not C.enabled() or not C.registered or not self._hero_widgets or not self._hero_icon_widgets then return end
        local order=profiles()
        -- The independent profile uses its real native index, while bot priorities
        -- retain the original five heroes. No fake index is sent over the network.
        -- A co-operating picker may already own this exact card. Let it keep
        -- its controls; an unrelated sixth marker alone is not a roster.
        local allied=self._greyseer_selection
        if allied and allied.projected and allied.rows then
            for _,entries in ipairs(allied.rows) do
                for _,e in ipairs(entries) do
                    if e.profile==C.profile_index and e.career==C.index then return end
                end
            end
        end
        local shared=self._cw_selection
        local source_icons=shared and shared.projected and shared.native_icons or self._hero_icon_widgets
        if not order or not order[1] or not source_icons[1] then return end
        -- Keep the original bot order separate from the display. Other
        -- mods may append profiles, cards, or just decorative icons.
        local base_count=math.min(5,#order,#source_icons)
        local bottom=base_count+1
        local native_icons={}
        for i=1,math.min(#order,#source_icons) do native_icons[i]=source_icons[i] end
        local definitions=local_require(definitions_path)
        local by_name={}
        for _,widget in ipairs(self._hero_widgets) do
            local career=widget.content.career_settings
            if career and career.name then by_name[career.name]=widget end
        end
        local career=CareerSettings[C.name]
        local own=new_career_widget(definitions,career,C.index)
        own.content.portrait=career.picking_image
        by_name[C.name]=own
        local layout={native_rows={},native_widgets={},native_columns={},native_icons=native_icons,rows={},widgets={},columns={},projected=false}
        local own_entry={widget=own,profile=C.profile_index,career=C.index,priority=bottom}
        layout.faction_row=bottom
        local represented={[C.name]=true}
        for row,index in ipairs(order) do
            local profile=SPProfiles[index]
            if not profile or not profile.careers then break end
            local entries,visible={},{}
            layout.native_rows[row]=entries
            if row<bottom then layout.rows[row]=visible end
            for career_index,career in ipairs(profile.careers) do
                local visible_widget=by_name[career.name]
                -- Both wizard mods reuse an existing card by career name. Adopt or
                -- create it before projecting the menu, regardless of hook order.
                local extra_wizard=career.name=="bw_death_control" or career.name=="bw_storm_mage"
                if not visible_widget and extra_wizard and SPProfiles[index].display_name=="bright_wizard" then
                    visible_widget=new_career_widget(definitions,career,career_index,row)
                end
                local widget=visible_widget
                if not widget then
                    -- Native bot code indexes every career, including an unreleased
                    -- DLC hidden by the normal menu. Keep a locked placeholder in
                    -- its canonical array so later heroes cannot shift by one.
                    widget=new_career_widget(definitions,career)
                    widget.content.locked=true
                    widget.content.locked_reason=mod:localize("skarrik_hidden_career")
                end
                if widget then
                    local entry={widget=widget,profile=index,career=career_index,priority=row}
                    entries[#entries+1]=entry;layout.native_widgets[#layout.native_widgets+1]=widget
                    if row<bottom and visible_widget and career.name~=C.name then
                        represented[career.name]=true
                        visible[#visible+1]=entry;layout.widgets[#layout.widgets+1]=widget
                    end
                end
            end
            layout.native_columns[row]=#entries
            if row<bottom then layout.columns[row]=#visible end
        end
        local faction={}
        local chaos=chaos_profile()
        if chaos then
            for index,settings in ipairs(chaos.careers) do
                if settings.name~="progre_career" or get_mod("pact_rat_ogre") then
                    local card=by_name[settings.name] or new_career_widget(definitions,settings,index)
                    if settings.picking_image then card.content.portrait=settings.picking_image end
                    represented[settings.name]=true
                    faction[#faction+1]={widget=card,profile=chaos.index,career=index,priority=bottom}
                end
            end
        end
        -- Keep additional real careers selectable in the same bottom row.
        -- Recover their IDs from the registry, never from a visual column.
        local function retain(card)
            local content=card.content
            local settings=content and content.career_settings
            local name=settings and settings.name
            if not name or represented[name] or content.visible==false then return end
            for id,profile in ipairs(SPProfiles) do
                for slot,other in ipairs(profile.careers or {}) do
                    if other==settings or (type(other)=="table" and other.name==name) then
                        represented[name]=true
                        faction[#faction+1]={widget=card,profile=id,career=slot,priority=bottom}
                        return
                    end
                end
            end
        end
        for _,card in ipairs(self._hero_widgets) do retain(card) end
        -- Compact visible cards in selection order. Never renumber the careers
        -- attached to the Warrior profile or insert a dummy selectable card.
        own_entry.visual_column=2
        table.insert(faction,math.min(own_entry.visual_column,#faction+1),own_entry)
        for i,entry in ipairs(faction) do
            if entry~=own_entry then entry.visual_column=i end
        end
        layout.rows[bottom],layout.columns[bottom]=faction,#faction
        for _,entry in ipairs(faction) do layout.widgets[#layout.widgets+1]=entry.widget end
        self._skarrik_selection=layout
        if self._skarrik_selection_mode=="bot" then use_native_layout(self);return end
        -- The combined row is owned by this picker. The other picker still
        -- owns its BOT controls and its own career's preview.
        if shared then shared.projected=false end
        local icons={}
        for i=1,bottom-1 do icons[i]=layout.native_icons[i] end
        -- Strip bot-order controls from this display-only faction marker.
        local marker_definition=C.copy(definitions.hero_icon_widget)
        local passes={}
        for _,pass in ipairs(marker_definition.element.passes) do
            if pass.style_id=="icon" or pass.style_id=="icon_selected" or pass.style_id=="holder" then passes[#passes+1]=pass end
        end
        marker_definition.element.passes=passes
        local marker=UIWidget.init(marker_definition)
        -- Use the shared A2 pair when fully registered. The local pair also
        -- works when CW is missing, disabled, or still registering its atlas.
        local atlas=UIAtlasHelper and UIAtlasHelper._ui_atlas_settings
        local shared=chaos and chaos.hero_selection_image=="cwnew_faction_icon" and atlas
            and atlas.cwnew_faction_icon and atlas.cwnew_faction_icon_glow
        marker.content.icon=shared and "cwnew_faction_icon" or "skarrik_faction_icon"
        marker.content.icon_selected=shared and "cwnew_faction_icon_glow" or "skarrik_faction_icon_glow"
        icons[bottom]=marker
        -- Six 130px portraits with 2px gaps fit above the 79px bottom panel.
        position(layout.rows,132,60,true)
        for row,icon in ipairs(icons) do
            icon.offset[2]=60-(row-1)*132
            if icon.style and icon.style.holder then icon.style.holder.texture_size={48,132} end
        end
        local locked=self._widgets_by_name and self._widgets_by_name.locked_info_text
        if locked then
            layout.locked_offset={locked.offset[1],locked.offset[2]}
            -- Use the unoccupied area beside the final row for lock explanations.
            locked.offset[1],locked.offset[2]=faction[#faction].visual_column*124+12,-640
        end
        layout.projected=true
        self._hero_widgets,self._hero_icon_widgets=layout.widgets,icons
        self._num_hero_columns,self._num_max_hero_rows=layout.columns,bottom
        select_display(self)
    end
    -- The warlord avatar owns its rack and weapon meshes. Native preview equipment
    -- plays the donor's equip events even if its mesh is immediately hidden.
    mod:hook("CharacterSelectionStateCharacter","cb_hero_unit_spawned",function(func,self,hero,...)
        if C.enabled() and (hero==C.hero or self._selected_profile_index==C.profile_index) then return end
        return func(self,hero,...)
    end)
    mod:hook("HeroPreviewer","play_character_animation",function(func,self,event,force,...)
        if self.unique_id=="CharacterSelectionView" and (self._current_career_name==C.name or self._skarrik_awaiting_preview)
            and type(event)=="string" and event:match("^career_select_") and C.enabled() then return end
        return func(self,event,force,...)
    end)
    mod:hook("CharacterSelectionStateCharacter","_setup_hero_selection_widgets",function(func,self,...)
        local profile,career=self._selected_profile_index,self._selected_career_index
        use_native_layout(self)
        if self._skarrik_selection_mode~="bot" then
            self._selected_profile_index,self._selected_career_index=profile,career
        end
        self._skarrik_selection=nil
        local result=C.pack(func(self,...))
        -- Our expedition identity extends SPProfilesAbbreviation. Native menu
        -- setup uses its length for rows, but builds columns from the five bot
        -- profiles. When the career is disabled, setup() below cannot replace
        -- that layout: selecting a native hero then loops over a nil column.
        -- Use the rows the native builder actually created, without changing
        -- the shared expedition/profile lookup or another mod's real rows.
        local columns,icons=self._num_hero_columns,self._hero_icon_widgets
        if C.profile_registered and SPProfilesAbbreviation
            and SPProfilesAbbreviation[C.profile_index]==C.hero
            and columns and icons and #columns==#icons
            and self._num_max_hero_rows>#columns then
            self._num_max_hero_rows=#columns
        end
        setup(self)
        return C.unpack(result)
    end)
    mod:hook("CharacterSelectionStateCharacter","_select_hero",function(func,self,profile,career,...)
        local _,skip_spawn=...
        local preview=self.world_previewer
        if preview and not skip_spawn then preview._skarrik_awaiting_preview=profile==C.profile_index and C.enabled() end
        if not skip_spawn and profile==C.profile_index and self._selected_profile_index~=profile and C.enabled()
            and preview and preview.character_unit_visible then
            -- The native spawn request is deferred while the menu transitions.
            preview:_set_character_visibility(false,nil,true)
        end
        local result=C.pack(func(self,profile,career,...))
        select_display(self)
        return C.unpack(result)
    end)
    mod:hook("CharacterSelectionStateCharacter","_handle_mouse_selection",function(func,self,...)
        local layout=active(self)
        if not layout then return func(self,...) end
        for row,entries in ipairs(layout.rows) do for column,entry in ipairs(entries) do
            if entry.widget.content.visible~=false and entry.widget.content.button_hotspot.on_pressed then
                if row==layout.faction_row or entry.career~=column or PlayerData.bot_spawn_priority[row]~=entry.profile then
                    if entry.profile~=self._selected_profile_index or entry.career~=self._selected_career_index then
                        self:_select_hero(entry.profile,entry.career)
                    end
                    return
                end
                return func(self,...)
            end
        end end
        return func(self,...)
    end)
    -- A native continuous-direction filter advances its repeat timer on every
    -- get(). Forward the vertical samples we already read to the next picker.
    -- Keep this adapter local to this call, including on error or re-entry.
    local function forward_navigation(func,self,input,up,down,...)
        local sampled=setmetatable({}, {__index=input})
        function sampled:get(key,consume,...)
            if not consume then
                if key=="move_up_hold_continuous" then return up end
                if key=="move_down_hold_continuous" then return down end
            end
            return input:get(key,consume,...)
        end
        return func(self,sampled,...)
    end
    mod:hook("CharacterSelectionStateCharacter","_handle_gamepad_selection",function(func,self,input,...)
        local layout=active(self)
        if not layout then return func(self,input,...) end
        local row,column=self._selected_hero_row,self._selected_hero_column
        if not row or not column or not layout.rows[row] or not layout.rows[row][column] then return end
        -- Other pickers use this hook for their own keys (including a held W).
        -- Delegate normal rows. Only navigate ourselves at a projected boundary
        -- or where omitted native cards change the displayed career indices.
        local entries=layout.rows[row]
        local order=PlayerData.bot_spawn_priority
        local function native(i)
            local entries=layout.rows[i]
            local index=order and order[i]
            local profile=index and SPProfiles[index]
            return i<layout.faction_row and entries and profile and #entries==#profile.careers
        end
        if native(row) and (row==1 or native(row-1)) and native(row+1) then
            return func(self,input,...)
        end
        local down=input:get("move_down_hold_continuous")
        local up=input:get("move_up_hold_continuous")
        local destination=(up and row>1 and row-1) or (down and row<#layout.rows and row+1) or row
        if native(row) and native(destination) then
            return forward_navigation(func,self,input,up,down,...)
        end
        -- W may also be pressed while hovering wizard 4 from the sixth row.
        -- Only delegate there when the other picker will consume the input;
        -- vanilla navigation cannot index a sixth entry in the bot priority list.
        if self._ndc_extra and not self._current_selected_row then
            local other=get_mod("necromancer_death_control")
            local picker=other and other.death_control
            if picker and picker.enabled() then
                picker.refresh_picker(self)
                local analog=input:get("analog_input")
                local wants_up=up or input:get("move_up_hold_raw") or input:get("move_up_alt_hold_raw") or analog and analog[2]>.7
                local selected=self._selected_profile_index==self._ndc_profile and (self._selected_career_index==4 or self._selected_career_index==picker.index)
                if wants_up and (selected or self._ndc_hovered) then return forward_navigation(func,self,input,up,down,...) end
            end
        end
        if input:get("refresh") then self:_enter_bot_selection(row);return end
        if self._current_selected_row then return end
        local old_row,old_column=row,column
        if column>1 and input:get("move_left_hold_continuous") then column=column-1
        elseif column<#layout.rows[row] and input:get("move_right_hold_continuous") then column=column+1 end
        if row>1 and up then row=row-1
        elseif row<#layout.rows and down then row=row+1 end
        -- A solo Skarrik is a single selectable entry drawn in physical slot
        -- two. Going back up should return to that screen column when present.
        if row~=old_row and old_row==layout.faction_row then column=entries[column].visual_column end
        column=math.min(column,#layout.rows[row])
        local entry=layout.rows[row][column]
        if entry and (row~=old_row or column~=old_column) then self:_select_hero(entry.profile,entry.career,nil,false) end
    end)
    mod:hook("CharacterSelectionStateCharacter","_update_available_profiles",function(func,self,...)
        local layout=active(self)
        if not layout then return func(self,...) end
        local player=Managers.player:local_player()
        local own=player and player:profile_index()
        local available={}
        for _,entries in ipairs(layout.rows) do
            for _,entry in ipairs(entries) do
                local index=entry.profile
                if available[index]==nil then
                    local _,party
                    if player then _,party=Managers.party:get_party_from_unique_id(player:unique_id()) end
                    available[index]=player and Managers.mechanism:profile_available_for_peer(party,player:network_id(),index) or false
                end
                local content=entry.widget.content
                local can_play=own==index or available[index]
                content.taken=not can_play
                if entry.profile==self._selected_profile_index and entry.career==self._selected_career_index then
                    self:_set_select_button_enabled(can_play and not content.locked,content.locked and content.dlc_name,content.dlc_name)
                end
            end
        end
    end)
    mod:hook("CharacterSelectionStateCharacter","_update_equipped_bots",function(func,self,...)
        local layout=active(self)
        if not layout then return func(self,...) end
        local attrs=Managers.backend:get_interface("hero_attributes")
        for _,entries in ipairs(layout.rows) do for _,entry in ipairs(entries) do
            local hero=SPProfiles[entry.profile].display_name
            local selected=attrs:get(hero,"bot_career") or attrs:get(hero,"career") or 1
            entry.widget.content.bot_selected=selected==entry.career
            entry.widget.content.bot_priority=nil
        end end
    end)
    mod:hook("CharacterSelectionStateCharacter","_enter_bot_selection",function(func,self,...)
        if active(self) and self._selected_profile_index==C.profile_index then
            self._skarrik_return_profile=C.profile_index
        end
        if C.dismiss_intro then C.dismiss_intro(self) end
        self._skarrik_selection_mode="bot"
        -- Bot priorities still describe the five original heroes. The native bot
        -- editor temporarily uses the underlying career row, including slot five.
        use_native_layout(self)
        self:_select_hero(self._selected_profile_index,self._selected_career_index,true,true)
        local result=C.pack(func(self,...))
        return C.unpack(result)
    end)
    mod:hook("CharacterSelectionStateCharacter","_exit_bot_selection",function(func,self,...)
        self._skarrik_selection_mode=nil
        -- Native exit rebuilds widgets before clearing its own _bot_selection flag.
        local result=C.pack(func(self,...))
        if self._skarrik_return_profile then
            self._skarrik_return_profile=nil
            self:_select_hero(C.profile_index,C.index,true)
        end
        return C.unpack(result)
    end)
end
