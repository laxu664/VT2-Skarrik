-- Independent player profile. Engine reservations use the actual profile index.
return function(mod,S)
    local C={standalone=true,name=S.name,hero="skarrik_roster",source="es_knight",
        source_hero="empire_soldier",index=1}
    function C.enabled() return MODDED_REALM==true and not C.conflict end
    function C.copy(value,seen)
        if type(value)~="table" then return value end
        seen=seen or {}
        if seen[value] then return seen[value] end
        local out={}
        seen[value]=out
        for key,child in pairs(value) do out[key]=C.copy(child,seen) end
        return out
    end
    function C.pack(...) return {n=select("#",...),...} end
    function C.unpack(t) return unpack(t,1,t.n) end
    function C.dismiss_intro(view) S.select_voice(view,false) end
    function C.play_session()
        local net=Managers.state and Managers.state.network
        if net and not net._leaving_game and not net._left_game and not net._game_session_disconnect
            and not net.game_session_shutdown and net:in_game_session() then return net:game() end
    end
    function S.standalone_profile()
        if not TalentTrees or not Talents or not CareerSettings or not rawget(CareerSettings,C.source)
            or not TalentTrees[C.source_hero] or not TalentIDLookup or not NetworkLookup or not BuffTemplates then return end
        if not C.register_profile then
            mod:dofile("scripts/mods/skarrik/standalone_profile")(mod,C)
            mod:hook("BackendInterfaceHeroAttributesPlayFab","get",function(next,self,hero,attribute,...)
                if hero==C.hero then return C.get_profile_attribute(next,self,attribute) end
                return next(self,hero,attribute,...)
            end)
            mod:hook("BackendInterfaceHeroAttributesPlayFab","set",function(next,self,hero,attribute,value,...)
                if hero==C.hero then return C.set_profile_attribute(self,attribute,value) end
                return next(self,hero,attribute,value,...)
            end)
        end
        if not C.register_profile() then return end
        TalentTrees[C.hero]=TalentTrees[C.hero] or {}
        Talents[C.hero]=Talents[C.hero] or {}
        return C
    end
end
