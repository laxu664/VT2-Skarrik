local function trait_picker(id)
    return {setting_id=id,type="dropdown",default_value="none",tooltip="skarrik_trait_note",options={
        {text="skarrik_trait_none",value="none"},
        {text="skarrik_trait_swift",value="melee_attack_speed_on_crit"},
        {text="skarrik_trait_parry",value="melee_timed_block_cost"},
        {text="skarrik_trait_push",value="melee_counter_push_power"},
        {text="skarrik_trait_block",value="melee_increase_damage_on_block"},
        {text="skarrik_trait_cooldown",value="melee_reduce_cooldown_on_crit"},
        {text="skarrik_trait_assist",value="melee_shield_on_assist"},
    }}
end
local function property_picker(id)
    local options={}
    for i,key in ipairs({"none","attack_speed","crit_chance","crit_boost","stamina",
        "block_cost","push_block_arc","power_vs_skaven","power_vs_chaos"}) do
        options[i]={text="skarrik_property_"..key,value=key}
    end
    return {setting_id=id,type="dropdown",default_value="none",tooltip="skarrik_property_note",options=options}
end
local function dye_picker(id)
    return {setting_id=id,type="dropdown",default_value="original",tooltip=id.."_desc",options={
        {text="skarrik_paint_original",value="original"},{text="skarrik_paint_blood",value="blood"},
        {text="skarrik_paint_iron",value="iron"},{text="skarrik_paint_bone",value="bone"},
        {text="skarrik_paint_plague",value="plague"},{text="skarrik_paint_blue",value="blue"},
        {text="skarrik_paint_purple",value="purple"},{text="skarrik_paint_bronze",value="bronze"},
        {text="skarrik_paint_pink",value="pink"},
    }}
end
local material="materials/skarrik/portrait"
local contexts={"ingame_ui_settings","ingame_ui","hero_view_state_loot","game_mode_map_deus","demo_title_ui","loading_view","level_end_view_base","level_end_view_versus","ui_passes"}
local inject={}
for i,context in ipairs(contexts) do inject[i]={context,material} end
local data={
    name="Skarrik Spinemanglr",description="skarrik_desc",is_togglable=false,
    options={widgets={
        {setting_id="skarrik_text_language",type="dropdown",default_value="auto",tooltip="skarrik_text_language_desc",options={
            {text="skarrik_lang_auto",value="auto"},{text="skarrik_lang_zh",value="zh"},
            {text="skarrik_lang_en",value="en"},{text="skarrik_lang_ru",value="ru"}}},
        trait_picker("skarrik_halberd_trait"),
        property_picker("skarrik_halberd_property_1"),
        property_picker("skarrik_halberd_property_2"),
        trait_picker("skarrik_blades_trait"),
        property_picker("skarrik_blades_property_1"),
        property_picker("skarrik_blades_property_2"),
        {setting_id="skarrik_focus_key",type="keybind",default_value={"c"},keybind_global=false,
        keybind_trigger="pressed",keybind_type="function_call",function_name="skarrik_focus_guards"},
        {setting_id="skarrik_order_key",type="keybind",default_value={},keybind_global=false,
        tooltip="skarrik_order_key_desc",keybind_trigger="pressed",keybind_type="function_call",function_name="skarrik_issue_order"},
        dye_picker("skarrik_body_paint"),
        dye_picker("skarrik_guard_paint"),
        {setting_id="skarrik_swap_weapons",type="checkbox",default_value=false,tooltip="skarrik_swap_weapons_desc"},
        {setting_id="skarrik_mute_voice",type="checkbox",default_value=false,tooltip="skarrik_mute_voice_desc"},
    }},
    custom_gui_textures={
        textures={"skarrik_warlord_portrait","skarrik_warlord_portrait_masked","skarrik_warlord_portrait_twitch",
            "skarrik_warlord_portrait_twitch_icon","skarrik_warlord_portrait_saturated"},
        atlases={{"scripts/mods/skarrik/icon_atlas","skarrik_skill_sheet","skarrik_skill_sheet_masked","skarrik_skill_sheet",
            "skarrik_skill_sheet_masked","skarrik_skill_sheet_saturated"},
            {"scripts/mods/skarrik/selection_atlas","skarrik_selection","skarrik_selection_masked","skarrik_selection",
             "skarrik_selection_masked","skarrik_selection_saturated"}},
        ui_renderer_injections=inject,
    },
}
-- VMF replaces displayed option labels when it builds the F4 menu.
-- Keep a separate copy of just the keys, indexed by the setting ID.
local mod=get_mod and get_mod("skarrik")
if mod then
    local keys={}
    for _,def in ipairs(data.options.widgets) do
        local row={tooltip=def.tooltip,options={}}
        for i,item in ipairs(def.options or {}) do row.options[i]=item.text end
        keys[def.setting_id]=row
    end
    mod.sk_option_keys,mod.sk_options_data=keys,data
    if mod.localize and mod.sk_apply_language then
        data.name=mod:localize("skarrik_warlord")
        data.description=mod:localize("skarrik_desc")
    end
end
return data
