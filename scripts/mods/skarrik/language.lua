-- F4 caches both the definitions and the strings on live widgets. Update
-- them in place so a click cannot shift rows or change another option.
return function(mod,S)
    local setting="skarrik_text_language"
    local views=setmetatable({},{__mode="k"})
    local objectives=setmetatable({},{__mode="kv"})
    local font="core/performance_hud/debug"
    local derived,count={},0
    local function owned(text)
        return type(text)=="string" and (derived[text] or mod.sk_russian_strings and mod.sk_russian_strings[text])
    end
    local function remember(text)
        if type(text)~="string" or owned(text) or not text:find("[\208\209][\128-\191]") then return end
        if count>=1024 then derived,count={},0 end
        derived[text]=true
        count=count+1
    end
    -- Only Russian strings belonging to Skarrik use the boot font.
    -- Measure and draw with the same face, including retained labels.
    local function lines(rows,...)
        if type(rows)=="table" then for _,line in ipairs(rows) do remember(line) end end
        return rows,...
    end
    for _,name in ipairs({"text","text_extents","slug_text","slug_text_extents","word_wrap"}) do
        local wrap=name=="word_wrap"
        mod:hook("Gui",name,function(next,gui,text,face,...)
            if not owned(text) then return next(gui,text,face,...) end
            if wrap then return lines(next(gui,text,font,...)) end
            return next(gui,text,font,...)
        end)
    end
    mod:hook("Gui","update_text",function(next,gui,id,text,face,...)
        return next(gui,id,text,owned(text) and font or face,...)
    end)
    local function transformed(value,...)
        remember(value)
        if type(value)=="string" then remember(value.."...") end
        return value,...
    end
    local function derived_text(next,text,...)
        if owned(text) then return transformed(next(text,...)) end
        return next(text,...)
    end
    mod:hook("Utf8","upper",derived_text)
    mod:hook("UTF8Utils","sub_string",derived_text)
    mod:hook("UIRenderer","crop_text",function(next,gui,text,...)
        if owned(text) then return transformed(next(gui,text,...)) end
        return next(gui,text,...)
    end)
    -- VMF already chooses above/below the pointer. Its offset is in pixels,
    -- while max_width is in UI units. Never edit a shared VMF offset table.
    local function fit_x(style,renderer,offset,...)
        local input=renderer and renderer.input_service
        local res=RESOLUTION_LOOKUP
        if not (input and input.get and style and style.max_width and offset and offset[1]
                and res and res.scale and res.res_w) then return offset,... end
        local cursor=input:get("cursor")
        if not cursor then return offset,... end
        local x=cursor[1]
        local scale=res.scale
        local edge=math.ceil(14*scale)
        local width=math.ceil(style.max_width*scale)
        local right=res.res_w-edge-width
        if x+offset[1]>right then
            local left=math.max(edge,math.min(right,x-width-math.abs(offset[1])))
            return {math.floor(left-x),offset[2]},...
        end
        return offset,...
    end
    mod:hook("VMFOptionsView","callback_fit_tooltip_to_the_screen",function(next,view,content,style,renderer,...)
        if content and content.mod_name=="skarrik" then
            remember(content.tooltip_text)
            return fit_x(style,renderer,next(view,content,style,renderer,...))
        end
        return next(view,content,style,renderer,...)
    end)

    -- Called by the existing colour layout hook, after the 3x3 grid is built.
    function S.fit_option(widget,...)
        local content=widget and widget.content
        local menu=content and content.popup_menu_widget
        local style=widget and widget.style
        if style and content and content.options_texts and menu and menu.style then
            local border=style.border_bottom or style.border_top
            local width=border and border.size and border.size[1] or 270
            local function fit(label,w)
                if label and w and w>20 then
                    label.dynamic_font_size=true
                    label.area_size={w-16,40}
                end
            end
            fit(style.current_option_text,width)
            for i=1,#content.options_texts do
                local hit=menu.style["hotspot"..i]
                fit(menu.style["text"..i],hit and hit.size and hit.size[1] or width)
            end
        end
        return widget,...
    end
    local function apply(row,live)
        if not (row and row.mod_name=="skarrik" and mod.localize) then return end
        local id=row.setting_id
        local header=(row.widget_type or row.type)=="header"
        local source=mod.sk_option_keys and mod.sk_option_keys[id]
        if not (header or source) then return end
        local title=mod:localize(header and "skarrik_warlord" or id)
        local hint=header and mod:localize("skarrik_desc")
            or source and source.tooltip and title.."\n"..mod:localize(source.tooltip) or nil
        remember(hint)
        if live then
            row.text,row.tooltip_text=title,hint
        else
            if header then row.readable_mod_name=title else row.title=title end
            row.tooltip=hint
        end
        if header then return end
        for i,key in ipairs(source.options) do
            local text=mod:localize(key)
            if live then
                local popup=row.popup_menu_widget
                if row.options_texts then row.options_texts[i]=text end
                if popup and popup.content then popup.content["text"..i]=text end
            elseif row.options and row.options[i] then row.options[i].text=text end
        end
        if live and row.options_texts and row.current_option_number then
            row.current_option_text=row.options_texts[row.current_option_number] or row.current_option_text
        end
    end
    local function refresh(groups,live)
        for _,group in ipairs(groups or {}) do
            for _,row in ipairs(group) do
                if live then apply(row.content,true) else apply(row,false) end
            end
        end
    end
    -- A setting changed by its sibling does not receive the dropdown click.
    -- Sync its cached label as well as the saved value, without simulating input.
    function S.clear_property_option(id)
        for view in pairs(views) do
            for _,group in ipairs(view.settings_list_widgets or {}) do
                for _,widget in ipairs(group) do
                    local row=widget.content
                    if row and row.mod_name=="skarrik" and row.setting_id==id and row.options_texts then
                        row.current_option_number,row.current_option_text=1,row.options_texts[1]
                    end
                end
            end
        end
    end
    local function refresh_options()
        local vmf=get_mod("VMF")
        local data=mod.sk_options_data
        if data and mod.localize then
            data.name=mod:localize("skarrik_warlord")
            data.description=mod:localize("skarrik_desc")
        end
        if vmf then refresh(vmf.options_widgets_data,false) end
        for view in pairs(views) do
            refresh(view.definitions and view.definitions.settings_list_widgets,false)
            refresh(view.settings_list_widgets,true)
        end
    end
    mod:hook("VMFOptionsView","initialize_settings_list_widgets",function(next,view,...)
        views[view]=true
        refresh(view.definitions and view.definitions.settings_list_widgets,false)
        return next(view,...)
    end)
    -- The view keeps its widget contents across F4 closes. Reset only our
    -- open popups; VMF owns input routing and the current option value.
    mod:hook("VMFOptionsView","on_exit",function(next,view,...)
        for _,group in ipairs(view.settings_list_widgets or {}) do
            for _,widget in ipairs(group) do
                local c=widget.content
                if c and c.mod_name=="skarrik" and c.popup_menu_widget and c.is_dropdown_menu_opened then
                    c.is_dropdown_menu_opened=false
                    c.wrong_mouse_on_release=false
                end
            end
        end
        return next(view,...)
    end)
    local function after_selection(view,...)
        refresh(view.settings_list_widgets,true)
        return ...
    end
    mod:hook("VMFOptionsView","callback_setting_changed",function(next,view,name,id,...)
        if name=="skarrik" and id==setting then
            return after_selection(view,next(view,name,id,...))
        end
        return next(view,name,id,...)
    end)
    -- Keep the native progress ring at its anchor. Move the two text layers
    -- and their shadows together, only for this career's Russian duties.
    local function fit_duty(w)
        local style=w.style
        if not (style and style.challenge_name and style.challenge_name.size
                and style.challenge_name.offset and w.content) then return end
        local ru=owned(w.content.challenge_name)
        local default=w._sk_narrow
        if not ru then
            if default then w.style=default end
            return
        end
        if w._sk_wide then w.style=w._sk_wide;return end
        local wide=table.shallow_copy(style)
        local extra=144
        for _,k in ipairs({"challenge_name","challenge_name_shadow","reward_name","reward_name_shadow","background_lilies"}) do
            local original=style[k]
            local field=k=="background_lilies" and "texture_size" or "size"
            local size=original and original[field]
            local ofs=original and original.offset
            if size and ofs then
                local s=table.shallow_copy(original)
                s[field]={size[1]+extra,size[2]}
                s.offset={ofs[1]-extra,ofs[2],ofs[3]}
                wide[k]=s
            end
        end
        w._sk_narrow,w._sk_wide,w.style=style,wide,wide
    end
    function S.track_duty_language(w,view)
        objectives[w]=view
        fit_duty(w)
    end
    local function refresh_objectives()
        -- Native ChallengeTrackerUI retains the translated text at creation.
        -- Leave objective IDs, materials, completion and animation queues alone.
        for widget,view in pairs(objectives) do
            local data=view._data
            local content=widget.content
            local q=content and content.challenge
            if q and data and data.widget_by_challenge and data.widget_by_challenge[q]==widget then
                content.challenge_name=mod:localize(q:get_challenge_name())
                content.reward_name=mod:localize(q:get_reward_name())
                fit_duty(widget)
                view:_set_widget_dirty(widget)
            end
        end
    end
    local previous=mod.on_setting_changed
    mod.on_setting_changed=function(id,...)
        if id==setting then
            mod.sk_apply_language()
            refresh_options()
            refresh_objectives()
            return
        end
        if previous then return previous(id,...) end
    end
end
