return function(mod,C)
    local attributes,attributes_ready
    C.lobby_profile_key="skarrik_profile_r16"
    function C.accepts_mode(mode)
        return mode=="adventure" or (mode=="deus" and C.wastes_ready==true)
    end
    local function supported()
        local mechanism=Managers.mechanism
        return mechanism and C.accepts_mode(mechanism:current_mechanism_name())
    end
    -- Legacy clients accept only a bare numeric profile in adventure.
    -- Require matching expedition support as well as the same profile index.
    function C.lobby_value(mode)
        if not C.registered or not C.enabled() or not C.profile_index or not C.accepts_mode(mode) then return end
        if mode=="deus" then return "deus43_"..tostring(C.profile_index) end
        return tostring(C.profile_index)
    end
    function C.lobby_accepts_profile(lobby)
        local profile=lobby and C.lobby_value(lobby:lobby_data("mechanism"))
        return profile and tostring(lobby:lobby_data(C.lobby_profile_key))==profile
    end
    mod:hook("LobbyHost","set_lobby_data",function(next,self,data,...)
        local profile=C.lobby_value(data.mechanism)
        if profile or (data.mechanism and data[C.lobby_profile_key]~=nil) then
            data=table.shallow_copy(data)
            data[C.lobby_profile_key]=profile or ""
        end
        return next(self,data,...)
    end)
    function C.register_profile()
        if MODDED_REALM~=true or C.conflict then return false end
        if C.profile_registered then return true end
        local source=PROFILES_BY_NAME and PROFILES_BY_NAME[C.source_hero]
        if not source or not SPProfiles then return false end
        if PROFILES_BY_NAME[C.hero] then
            C.conflict=true;mod:error("Skarrik profile identity is already occupied.");return false
        end
        local index=#SPProfiles+1
        -- VMF loads mod scripts before the engine's network schema is ready.
        -- Only this known transient error may defer registration; unrelated
        -- native errors and exhausted protocol ranges must remain visible.
        if not Network or not Network.type_info then C.profile_waiting_network=true;return false end
        local ok,limits=pcall(Network.type_info,"profile_index")
        if not ok then
            if type(limits)=="string" and limits:find("Network config not loaded",1,true) then
                C.profile_waiting_network=true;return false
            end
            error(limits,0)
        end
        C.profile_waiting_network=nil
        if not limits or type(limits.max)~="number" or index>limits.max then
            C.conflict=true;mod:error("Skarrik cannot register profile %s: native network profile range is unavailable or exhausted.",index);return false
        end
        local own={}
        for key,value in pairs(source) do if key~="careers" then own[key]=C.copy(value) end end
        own.index,own.display_name,own.careers=index,C.hero,{}
        own.character_name,own.ingame_display_name,own.ingame_short_display_name="skarrik_faction","skarrik_faction","skarrik_faction"
        -- Use the overhead pawn for Wastes ready and map badges. The H row keeps the flat emblem.
        own.hero_selection_image,own.ui_portrait="skarrik_wastes_token","skarrik_warlord_portrait"
        -- Keep the resource/voice rig identifiers; the logical hero identity is
        -- the independent display_name/index used for ownership and reservations.
        own.affiliation,own.role="heroes","hero"
        SPProfiles[index]=own;PROFILES_BY_NAME[C.hero]=own
        local affiliations=PROFILES_BY_AFFILIATION
        if affiliations and affiliations.heroes then
            affiliations.heroes[#affiliations.heroes+1]=C.hero;affiliations.heroes[C.hero]=true
        end
        if ProfileIndexToPriorityIndex then ProfileIndexToPriorityIndex[index]=6 end
        C.profile_index,C.profile_registered=index,true
        if Colors and Colors.color_definitions then Colors.color_definitions[C.hero]={255,120,145,65} end
        return true
    end
    -- The roster starts at the native level-35 threshold, even if the first
    -- attribute request precedes ExperienceSettings. Never copy Kruber's XP.
    local function number(value)
        if type(value)=="table" then value=rawget(value,"Value") end
        value=tonumber(value)
        if value and value>=0 and value<math.huge then return value end
    end
    local function cap_xp()
        local required=ExperienceSettings and ExperienceSettings.get_total_experience_required_for_level
        local cap=required and number(required(35))
        return cap and cap>0 and cap or 60850
    end
    local function own_attributes()
        if attributes_ready then return attributes end
        local saved=mod:get("skarrik_hero_attributes")
        attributes=type(saved)=="table" and C.copy(saved) or {}
        local offline=rawget(_G,"OfflineBackendSaveData")
        local data=type(offline)=="table" and rawget(offline,"user_read_only_data")
        for _,key in ipairs({"experience","experience_pool","prestige"}) do
            local entry=type(data)=="table" and rawget(data,C.hero.."_"..key)
            attributes[key]=number(attributes[key]) or number(entry) or 0
        end
        attributes.experience=math.max(cap_xp(),attributes.experience)
        attributes.career,attributes.bot_career=1,1
        mod:set("skarrik_hero_attributes",C.copy(attributes))
        attributes_ready=true
        return attributes
    end
    function C.get_profile_attribute(func,self,attribute)
        return own_attributes()[attribute]
    end
    function C.set_profile_attribute(self,attribute,value)
        if value==nil then return end
        if attribute=="career" or attribute=="bot_career" then
            if value~=1 then return false end
        elseif attribute=="experience" or attribute=="experience_pool" or attribute=="prestige" then
            if type(value)~="number" or not number(value) then return false end
            if attribute=="experience" then value=math.max(cap_xp(),value) end
        else return false end
        local own=own_attributes()
        if own[attribute]==value then return end
        own[attribute]=value
        mod:set("skarrik_hero_attributes",C.copy(own))
    end
    -- Supply the two missing inputs to the offline reward code, without
    -- expanding its list of stock heroes or editing its tables in place.
    local loot_api="BackendInterfaceLootPlayfab"
    local pool_key,prestige_key=C.hero.."_experience_pool",C.hero.."_prestige"
    local function ours(hero) return hero==C.hero and C.enabled() end
    -- The offline chest generator looks up a stock hero's loot pool.
    -- Keep Skarrik in the view, profile and progress, including victory XP.
    local function request_chest(func,self,hero,...)
        if ours(hero) and GameSettingsDevelopment and GameSettingsDevelopment.use_offline_backend then
            local title=rawget(_G,"OfflineBackendTitleInternalData")
            local pools=type(title)=="table" and rawget(title,"loot_tables")
            if not (type(pools)=="table" and rawget(pools,hero)) then
                hero=C.source_hero
            end
        end
        return func(self,hero,...)
    end
    mod:hook(loot_api,"open_loot_chest",request_chest)
    -- An earlier instance hook may have captured the native method before
    -- our class hook existed. Join only that object's chain before dispatch.
    -- Never rewrite the active hero or replay a request after consumption.
    local watched=setmetatable({},{__mode="k"})
    mod:hook("HeroViewStateLoot","_open_chest",function(next_method,view,...)
        if ours(view.hero_name) and GameSettingsDevelopment and GameSettingsDevelopment.use_offline_backend then
            local api=Managers.backend:get_interface("loot")
            if type(api)=="table" and not watched[api] and type(rawget(api,"open_loot_chest"))=="function" then
                mod:hook(api,"open_loot_chest",request_chest)
                watched[api]=true
            end
        end
        return next_method(view,...)
    end)

    local function settle(next_method,args,title,user,version,hero,...)
        if not ours(hero) or type(user)~="table" then return next_method(args,title,user,version,hero,...) end
        local own=own_attributes()
        local input=table.shallow_copy(user)
        input[pool_key]={Value=number(rawget(user,pool_key)) or own.experience_pool}
        input[prestige_key]={Value=number(rawget(user,prestige_key)) or own.prestige}
        -- Rebase a stale level-1 or post-cap packet. Neither the promotion
        -- to 35 nor an existing bonus is XP earned during this mission.
        local cap=cap_xp()
        local start,finish=number(args.start_experience),number(args.end_experience)
        if start~=cap or not finish or finish<cap or type(args.start_experience)~="number" or type(args.end_experience)~="number" then
            args=table.shallow_copy(args)
            args.start_experience=cap
            args.end_experience=cap+(start and finish and math.max(0,finish-start) or 0)
        end
        return next_method(args,title,input,version,hero,...)
    end
    local function level_chests(next_method,rewards,hero,...)
        if ours(hero) and type(rewards)=="table" and not rewards[hero] then
            -- No donor weapons. The original function still pays each level chest.
            rewards=table.shallow_copy(rewards)
            rewards[hero]={}
        end
        return next_method(rewards,hero,...)
    end
    local pending={handle_end_of_level_level_up=settle,add_level_up_rewards=level_chests}
    local function bind_rewards()
        for name,fn in pairs(pending) do
            if type(rawget(_G,name))=="function" then
                mod:hook(name,fn)
                pending[name]=nil
            end
        end
    end
    bind_rewards()
    if next(pending) then
        -- VMF can register us before the offline backend finishes loading.
        mod:hook(loot_api,"generate_end_of_level_loot",function(func,self,won,quick,difficulty,level,hero,...)
            if ours(hero) and next(pending) then bind_rewards() end
            return func(self,won,quick,difficulty,level,hero,...)
        end)
    end
    mod:hook(loot_api,"end_of_level_loot_request_cb",function(func,self,data,result,...)
        if not ours(data and data.hero_name) or not result or result.Error or type(result.FunctionResult)~="table" then
            return func(self,data,result,...)
        end
        local reply=result.FunctionResult
        local values=C.pack(func(self,data,result,...))
        -- Absolute pool only, after native success. Its capped base XP must
        -- not erase legacy bonus XP or double-pay a replayed callback.
        local pool=number(reply.ExperiencePool)
        if pool then C.set_profile_attribute(nil,"experience_pool",pool) end
        return C.unpack(values)
    end)
    mod:hook("TwitchVoteUI","_show_multiple_choice_vote",function(func,self,...)
        local vote=self._active_vote
        local index=C.profile_index
        local inputs=vote and vote.inputs
        if index and index>5 and type(inputs)=="table" and rawget(inputs,index)==nil then
            -- Native Twitch uses five profile-indexed input strings, but the
            -- roster includes our independent profile. Sending nil to the text
            -- pass crashes during a campaign vote. This copy belongs only to
            -- the HUD: never add an unsupported sixth network vote or alias a
            -- living native hero's input/recipient. Other mods' valid mappings
            -- and the manager's option_strings remain untouched.
            inputs=C.copy(inputs)
            inputs[index]="—"
            vote.inputs=inputs
        end
        return func(self,...)
    end)
    for _,target in ipairs({{"CharacterSelectionStateCharacter","_save_selected_profile"},{"HeroSpawnerHandler","save_selected_profile"}}) do
        mod:hook(target[1],target[2],function(func,self,index,...)
            if index==C.profile_index then
                mod:set("skarrik_last_hero",C.hero)
                -- Do not put a mod-only numeric profile into the native save.
                -- A game restarted without the mod must retain a valid fallback.
                return func(self,FindProfileIndex(C.source_hero),...)
            end
            mod:set("skarrik_last_hero",false)
            return func(self,index,...)
        end)
    end
    function C.restore_wanted_profile(index,tutorial)
        -- StateLoading may still hold the previous map's explicit profile.
        if not supported() then
            if C.profile_index and index==C.profile_index then return FindProfileIndex(C.source_hero) end
            return index
        end
        if not tutorial and not DEDICATED_SERVER and C.enabled() and C.profile_registered
            and mod:get("skarrik_last_hero")==C.hero
            and (index==nil or index==0 or index==FindProfileIndex(C.source_hero) or index==C.profile_index) then
            return C.profile_index
        end
        return index
    end
    mod:hook("StateIngame","wanted_profile_index",function(func,self,...)
        local wanted=func(self,...)
        local restored=C.restore_wanted_profile(wanted,self.is_in_tutorial)
        if restored==wanted or wanted==C.profile_index then return restored end
        -- Native precedence is matchmaking selection, current player, saved
        -- preference. Only the last of those can be our Kruber save fallback.
        if Managers.matchmaking.selected_profile_index then return wanted end
        local player=Managers.player:player_from_peer_id(Network.peer_id())
        if player and player:profile_index() then return wanted end
        return restored
    end)
    local function initial_network_profile(index)
        -- StateLoading passes the choice made before the old session closed.
        if index and index~=0 and index~=C.profile_index then return index end
        return C.restore_wanted_profile(index)
    end
    mod:hook("NetworkServer","init",function(func,self,players,lobby,index,...)
        return func(self,players,lobby,initial_network_profile(index),...)
    end)
    mod:hook("NetworkClient","init",function(func,self,peer,index,party,clear_peers,lobby,...)
        local wanted=initial_network_profile(index)
        if lobby and C.profile_index and wanted==C.profile_index and not C.lobby_accepts_profile(lobby) then
            wanted=FindProfileIndex(C.source_hero)
        end
        return func(self,peer,wanted,party,clear_peers,lobby,...)
    end)
    local function clear_own_reservations(self,peer)
        if not C.profile_index then return end
        local state=self._state
        for party=1,Managers.party:get_num_parties() do
            if state:get_profile_index_reservation(party,C.profile_index)==peer then
                state:set_profile_index_reservation(party,C.profile_index,nil,"")
            end
        end
    end
    local function after_clear(self,peer,...)
        clear_own_reservations(self,peer)
        return ...
    end
    mod:hook("ProfileSynchronizer","_clear_profile_index_reservation",function(func,self,peer,...)
        -- The native function captured its original hero count before VMF loaded.
        return after_clear(self,peer,func(self,peer,...))
    end)
    mod:hook("ProfileSynchronizer","get_first_free_profile",function(func,self,party,...)
        if not C.enabled() or not C.profile_registered or not supported() then return func(self,party,...) end
        -- Native index six is a tutorial profile, not the sixth playable hero.
        -- Enumerate real hero indices explicitly, rather than 1..hero_count.
        for _,hero in ipairs(PROFILES_BY_AFFILIATION.heroes) do
            local profile=PROFILES_BY_NAME[hero]
            -- Policy mods may deliberately expose a reservation as free. Use
            -- their effective public query, not the underlying exclusive map.
            if profile and not self:get_profile_index_reservation(party,profile.index) then return profile.index,1 end
        end
        return func(self,party,...)
    end)
    mod:hook("PlayerManager","next_available_local_player_id",function(func,self,peer,index,...)
        -- Its static bot-ID table was built before this profile existed. Let
        -- the native free-ID allocator choose an ID, without formatting nil.
        if index==C.profile_index then return func(self,peer,nil,...) end
        return func(self,peer,index,...)
    end)
    mod:hook("CosmeticUtils","color_tint_unit",function(func,unit,hero,...)
        return func(unit,hero==C.hero and C.source_hero or hero,...)
    end)
    local lobby_sync
    local function finish_lobby(previous,ok,...)
        lobby_sync=previous
        if not ok then error((...),0) end
        return ...
    end
    mod:hook("NetworkServer","_update_lobby_data",function(func,self,...)
        local previous=lobby_sync
        lobby_sync=self.profile_synchronizer
        return finish_lobby(previous,pcall(func,self,...))
    end)
    mod:hook("LobbyAux","serialize_lobby_reservation_data",function(func,parties,...)
        -- The native fallback publishes only indices 1..5. Extend its fresh
        -- reservation array within this server call; unrelated serializers and
        -- slot-reservation handlers retain their data and do not get duplicates.
        if lobby_sync and C.profile_index then
            for party,entries in ipairs(parties) do
                local peer=lobby_sync:get_profile_index_reservation(party,C.profile_index)
                if peer then
                    local found=false
                    local pending
                    for _,entry in ipairs(entries) do
                        if type(entry)=="table" and entry.profile_index==C.profile_index then found=true;break end
                        if type(entry)=="table" and entry.peer_id==peer and not entry.profile_index then pending=entry end
                    end
                    if not found then
                        if pending then pending.profile_index=C.profile_index
                        else entries[#entries+1]={peer_id=peer,profile_index=C.profile_index} end
                    end
                end
            end
        end
        return func(parties,...)
    end)
    mod:hook("LobbyAux","deserialize_lobby_reservation_data",function(func,data,include_pending,...)
        local parties=func(data,include_pending,...)
        local wire=data.reserved_profiles
        if include_pending or not C.profile_index or type(wire)~="string"
            or not wire:find("=-1",1,true) or not wire:find("="..C.profile_index,1,true) then return parties end
        -- Native drops unassigned peers but retains their slot numbers. Its
        -- matchmaking readers use 1..#entries and dereference every entry.
        for _,entries in ipairs(parties) do
            local last,count=0,0
            for slot in pairs(entries) do
                last=math.max(last,slot)
                count=count+1
            end
            if count<last then
                local next_slot=1
                for slot=1,last do
                    if entries[slot] then
                        if slot~=next_slot then entries[next_slot],entries[slot]=entries[slot],nil end
                        next_slot=next_slot+1
                    end
                end
            end
        end
        return parties
    end)
end
