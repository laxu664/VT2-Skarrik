return function(mod,S)
    local text_styles={"title_text","title_text_shadow","description_text","description_text_shadow"}
    function S.set_perk_text_only(view,selected)
        local widgets=view._widgets_by_name
        if not widgets then return end
        for i=1,5 do
            local w=widgets["career_perk_"..i]
            local icon=w and w.style.icon
            if icon then
                local original=w.skarrik_perk_style
                if selected and not original then
                    original={color=icon.color}
                    w.skarrik_perk_style=original
                    icon.color={0,255,255,255}
                    for _,name in ipairs(text_styles) do
                        local offset=w.style[name].offset
                        original[name]=offset[1]
                        offset[1]=offset[1]-20
                    end
                elseif not selected and original then
                    icon.color=original.color
                    for _,name in ipairs(text_styles) do
                        w.style[name].offset[1]=original[name]
                    end
                    w.skarrik_perk_style=nil
                end
            end
        end
    end
end
