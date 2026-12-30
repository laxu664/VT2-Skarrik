return function(mod,S)
    local spike="skarrik_edict_javelin"
    -- The projectile's existing network action/sub-action fields carry the variant
    -- selected at release, including to hosts resolving late impacts.
    function S.edict_spike_action(source)
        local action=table.shallow_copy(source)
        action.impact_data=table.shallow_copy(source.impact_data)
        local original=DamageProfileTemplates[source.impact_data.damage_profile]
        S.edict_base_profile=source.impact_data.damage_profile
        assert(original and not rawget(DamageProfileTemplates,spike))
        local profile=table.shallow_copy(original)
        profile.name=spike
        rawset(DamageProfileTemplates,spike,profile)
        local ids=NetworkLookup.damage_profiles
        assert(not rawget(ids,spike))
        local i=#ids+1;rawset(ids,i,spike);rawset(ids,spike,i)
        action.impact_data.damage_profile=spike
        action.ignore_armor=true
        action.condition_func=function()return false end
        action.chain_condition_func=action.condition_func
        return action
    end
    -- Native hit_enemy spends extra penetrations and stops on mass, heavy armour
    -- or zero damage. Grant the allowance only around an enemy-character impact.
    mod:hook("PlayerProjectileUnitExtension","hit_enemy",function(next_method,ext,impact,...)
        if impact.damage_profile~=spike then return next_method(ext,impact,...) end
        local old=ext._num_additional_penetrations
        ext._num_additional_penetrations=2
        ext._amount_of_mass_hit=0
        next_method(ext,impact,...)
        ext._num_additional_penetrations=old
    end)
    local soft_breed,soft_zone
    local function unarmored(category)
        if category==2 or category==6 then return 1 end
        return category
    end
    mod:hook("ActionUtils","get_target_armor",function(next_method,zone,breed,...)
        local attack,impact,primary,primary_impact=next_method(zone,breed,...)
        if soft_breed and breed==soft_breed and zone==soft_zone then
            return unarmored(attack),impact,unarmored(primary),primary_impact
        end
        return attack,impact,primary,primary_impact
    end)
    -- Use the native crit flag for this hit. Scale the returned damage once,
    -- after the weapon profile, armour and hit zone have been resolved.
    mod:hook("DamageUtils","calculate_damage",function(next_method,output,target,attacker,zone,power,curve,boost,crit,profile,index,backstab,source,...)
        local shot=profile and profile.name==spike and source=="skarrik_back_spike"
        local melee=(source=="skarrik_halberd" or source=="skarrik_blades") and profile and not profile.is_dot
        if (shot or melee) and target and attacker and Managers.state.side:is_enemy(attacker,target) then
            if shot then
                local previous,previous_zone=soft_breed,soft_zone
                soft_breed,soft_zone=AiUtils.unit_breed(target),zone
                local ok,amount,immune=pcall(next_method,output,target,attacker,zone,power,curve,boost,crit,profile,index,backstab,source,...)
                soft_breed,soft_zone=previous,previous_zone
                if not ok then error(amount,0) end
                return amount*(crit and 4 or 2),immune
            end
            if S.order_active(attacker,Managers.time:time("game")) then
                local amount,immune=next_method(output,target,attacker,zone,power,curve,boost,crit,profile,index,backstab,source,...)
                return amount*(crit and 6 or 3),immune
            end
        end
        return next_method(output,target,attacker,zone,power,curve,boost,crit,profile,index,backstab,source,...)
    end)
end
