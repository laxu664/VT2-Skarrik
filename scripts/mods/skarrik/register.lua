return function(mod, S)
    local function stat_copy(source, name)
        if source.value ~= nil then
            return {name=name, value=type(source.value)=="table" and table.clone(source.value) or source.value}
        end
        local out = {}
        for key, child in pairs(source) do
            if type(child)=="table" then out[key]=stat_copy(child,key) end
        end
        return out
    end
    mod:hook("StatisticsDatabase","get_persistent_stat",function(next, db, id, ...)
        local group, key = ...
        local value=next(db,id,...)
        local solo=S.C and S.C.standalone and key==S.C.hero and group=="completed_hero_journey_difficulty"
        local career=key==S.name and (group=="completed_career_levels" or group=="mission_streak")
        if value~=nil or not (solo or career) then return value end
        local leaf=StatisticsDefinitions.player[group][key]
        for i=3,select("#",...) do leaf=type(leaf)=="table" and leaf[select(i,...)] end
        if type(leaf)=="table" and type(leaf.value)=="number" then return leaf.value end
    end)
    function S.register()
        if not Managers.package then return end
        local host=get_mod("chaos_warrior")
        local chaos=host and (not host.is_enabled or host:is_enabled()) and host.chaos
        -- Use a consistent registration order when both mods are enabled.
        -- Each hero still gets its own profile and ownership reservation.
        if chaos and chaos.enabled and chaos.enabled() and not chaos.profile_registered and not chaos.conflict then return end
        local C=S.standalone_profile()
        if not C then return end
        local profile = PROFILES_BY_NAME[C.hero]
        local slot=C.index
        assert(not profile.careers[slot] and not rawget(CareerSettings,S.name),"Skarrik career slot occupied")
        local source=CareerSettings[C.source]
        local own=table.shallow_copy(source)
        own.name,own.display_name,own.description=S.name,S.name,"skarrik_desc"
        own.profile_name,own.playfab_name,own.sort_order,own.talent_tree_index=C.hero,nil,slot,slot
        own.video={material_name="skarrik_warlord",resource="video/career_videos/skarrik/skarrik_warlord"}
        S.portraits(own)
        own.base_weapon="skarrik_halberd"
        own.activated_ability={S.ability}
        own.passive_ability={display_name="skarrik_trophy",description="skarrik_trophy_desc",
            icon="skarrik_icon_rack",
            buffs={"skarrik_critical_bleed","skarrik_trophy_progress","skarrik_muster_timer"},
            perks={{display_name="skarrik_muster",description="skarrik_muster_desc"},
                {display_name="skarrik_critical_bleed",description="skarrik_critical_bleed_desc"},
                {display_name="skarrik_gas",description="skarrik_gas_desc"},
                {display_name="skarrik_last_stand",description="skarrik_last_stand_desc"}}}
        own.item_slot_types_by_slot_name=table.shallow_copy(source.item_slot_types_by_slot_name)
        own.item_slot_types_by_slot_name.slot_ranged={"melee"}
        own.preview_items={{item_name="skarrik_halberd"}}
        own.is_unlocked_function=function()
            local m=Managers.mechanism and Managers.mechanism:current_mechanism_name()
            if C.enabled() and (not m or C.accepts_mode(m)) then return true end
            return false,"skarrik_desc"
        end
        local trees,defs=TalentTrees[C.hero],Talents[C.hero]
        assert(not rawget(trees,slot),"Faction talent slot occupied")
        local entries,own_tree,buffs=S.make_talents(slot,#defs)
        assert(#defs+#entries<256,"Faction talent network capacity exceeded")
        Managers.package:load(S.package,"skarrik_visuals",nil,false)
        Managers.package:load(S.claw_package,"skarrik_claws",nil,false)
        Managers.package:load("resource_packages/dlcs/morris_ingame","skarrik_burst",nil,false)
        S.register_weapons()
        S.register_spike()
        S.register_talent_buffs(buffs)
        for _,entry in ipairs(entries) do
            defs[entry.talent_id]=entry
            rawset(TalentIDLookup,entry.name,{hero_name=C.hero,talent_id=entry.talent_id})
        end
        trees[slot]=own_tree
        rawset(CareerSettings,S.name,own)
        if CareerSettingsOriginal then rawset(CareerSettingsOriginal,S.name,own) end
        add_career_to_profile(C.hero,own)
        PROFILES_BY_CAREER_NAMES[S.name]=profile
        for _,group in pairs(StatisticsDefinitions and StatisticsDefinitions.player or {}) do
            if type(group)=="table" and type(rawget(group,C.source))=="table" then group[S.name]=stat_copy(group[C.source],S.name) end
        end
        if C.standalone then
            local stats=StatisticsDefinitions and StatisticsDefinitions.player or {}
            for _,group in pairs(stats) do
                if type(group)=="table" and type(rawget(group,C.source_hero))=="table" then
                    group[C.hero]=stat_copy(group[C.source_hero],C.hero)
                end
            end
            local levels=stats["completed_levels_"..C.source_hero]
            if levels then stats["completed_levels_"..C.hero]=stat_copy(levels,"completed_levels_"..C.hero) end
            local journey=stats.completed_hero_journey_difficulty
            if journey and journey.es and SPProfilesAbbreviation then
                SPProfilesAbbreviation[C.profile_index]=C.hero
                journey[C.hero]=stat_copy(journey.es,C.hero)
            end
            if Colors and Colors.color_definitions then Colors.color_definitions[S.name]={255,120,145,65} end
        end
        if profile.career_voice_parameter_values then profile.career_voice_parameter_values[slot]=0 end
        S.C,S.slot,S.career=C,slot,own
        S.bind_gas_immunity()
        C.registered=true
        mod:dofile("scripts/mods/skarrik/standalone_picker")(mod,C)
        local getter,setter=C.get_profile_attribute,C.set_profile_attribute
        C.get_profile_attribute=function(func,backend,attribute)
            if attribute=="career" and C.enabled() and mod:get("selected")==true then return slot end
            return getter(func,backend,attribute)
        end
        C.set_profile_attribute=function(backend,attribute,value)
            if attribute=="career" and type(value)=="number" and profile.careers[value] then
                mod:set("selected",value==slot)
                if value==slot then return true end
            end
            return setter(backend,attribute,value)
        end
        S.prepare_items()
        S.register_wastes()
        mod:info("Skarrik r107 registered on %s, profile %d, career %d",C.hero,C.profile_index,slot)
    end
end
