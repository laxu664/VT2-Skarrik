local mod = get_mod("skarrik")
local S = {name = "skarrik_warlord", package = "resource_packages/breeds/skaven_storm_vermin_warlord"}
local prefix = "scripts/mods/skarrik/"
for _, name in ipairs({"icons","boss_voice","equipment_icons","talents","warband_ai","warband","retinue_combat","rack","order_sync","skill_events","weapons","edict","spear_impacts","execution","blood","ability","standalone","register","wastes","inventory","equipment_sync","picker","first_person","appearance","dyes","language"}) do mod:dofile(prefix .. name)(mod, S) end
mod:hook("Localize", function(next, key, ...)
    if type(key)=="string" and key:match("^skarrik_") then return mod:localize(key, ...) end
    return next(key, ...)
end)
local warned, mods_loaded, elapsed = false, false, 0
local function prepare()
    if not mods_loaded or MODDED_REALM ~= true or warned then return end
    if not S.career then
        local ok, err = xpcall(S.register, debug.traceback)
        if not ok then warned = true; mod:error("Skarrik registration: %s", err); return end
    end
    if S.career then S.check_backend() end
end
local voice_option="skarrik_mute_voice"
local changed=mod.on_setting_changed
mod.on_setting_changed=function(id,...)
    if id==voice_option then
        S.set_voice_muted(mod:get(voice_option)==true)
        return
    end
    if changed then return changed(id,...) end
end
mod.on_all_mods_loaded = function()
    mods_loaded=true
    S.set_voice_muted(mod:get(voice_option)==true)
    prepare()
end
mod.on_game_state_changed = function(status,state)
    if state=="StateIngame" then
        S.skill_level_state(status=="exit")
        S.warband_level_state(status=="exit")
        S.voice_level_state(status=="exit")
    end
    if status=="enter" then
        prepare()
        -- Some loading orders register the career before area templates exist.
        if S.career then S.bind_gas_immunity() end
    end
end
mod.on_disabled = function()
    if not S.skill_exiting then S.reset_racks() end
    S.skill_level_state(true)
    S.voice_level_state(true)
end
mod.on_unload = function()
    mod.on_disabled()
    S.warband_level_state(true)
    S.release_visuals()
    S.release_spike_skin()
end
mod.on_enabled = function() S.skill_level_state(false);S.voice_level_state(false) end
mod.update = function(dt)
    S.watch_team_kills()
    S.warband_update(dt)
    elapsed = elapsed + dt
    if elapsed >= 0.5 then elapsed = 0; prepare(); S.update_idle_voice() end
end
