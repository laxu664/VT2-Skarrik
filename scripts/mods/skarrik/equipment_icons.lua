return function(mod)
    local names={skarrik_halberd="halberd",skarrik_blades="blades",skarrik_back_spike="back_spike"}
    mod:hook("UIUtils","get_ui_information_from_item",function(next,item,...)
        local data=type(item)=="table" and item.data
        local symbol=data and names[data.key or data.name]
        if symbol then return data.inventory_icon,data.display_name,data.description,data.store_icon end
        return next(item,...)
    end)
    -- Capture the stock widget after the game has selected its glyph and
    -- controller highlight. Override only the return slot while F is drawn.
    local function render(view,data,gamepad,spike)
        local widget=data.widget
        local content=widget and widget.content
        if not content then return end
        local original=data.skarrik_original
        if spike then
            if not original then
                data.skarrik_original={icon=data.icon,texture=content.texture_icon,glow=content.texture_selected}
            end
            if content.texture_icon=="skarrik_hud_back_spike" then return end
            data.icon,content.texture_icon="skarrik_hud_back_spike","skarrik_hud_back_spike"
            if gamepad then content.texture_selected="skarrik_hud_back_spike_glow" end
        elseif original then
            data.icon,content.texture_icon=original.icon,original.texture
            if gamepad then content.texture_selected=original.glow end
            data.skarrik_original=nil
        else return end
        view:_set_widget_dirty(widget)
    end
    for _,class in ipairs({"EquipmentUI","GamePadEquipmentUI"}) do
        local gamepad=class=="GamePadEquipmentUI"
        mod:hook_safe(class,"_add_item",function(view,slot,existing)
            local rows=view._added_items
            local row=existing or rows and rows[#rows]
            if row and row.skarrik_original and slot and row.slot_name==slot.id then row.skarrik_original=nil end
        end)
        -- Vanilla only allocates its sixth hotbar slot to Bardin. While drawing the
        -- spike, show it on the slot it will return to, including spectator HUDs.
        mod:hook_safe(class,"_sync_player_equipment",function(view)
            local p=view._is_spectator and view._spectated_player or view.player
            if not view._skarrik_drawn and (not p or p:career_name()~="skarrik_warlord") then return end
            local unit=p and p.player_unit
            local inv=unit and Unit.alive(unit) and ScriptUnit.has_extension(unit,"inventory_system")
            local eq=inv and inv:equipment()
            local spike=eq and eq.wielded_slot=="slot_career_skill_weapon" and eq.slots.slot_career_skill_weapon
            local active=spike and spike.item_data and spike.item_data.name=="skarrik_back_spike"
            local items=view._added_items
            if not items or not active and not view._skarrik_drawn then return end
            local prev=inv and inv._previously_wielded_weapon_slot
            if prev~="slot_ranged" then prev="slot_melee" end
            for _,data in ipairs(items) do
                local symbol=names[data.item_name]
                if symbol and symbol~="back_spike" then render(view,data,gamepad,active and data.slot_name==prev) end
            end
            view._skarrik_drawn=active or nil
        end)
    end
end
