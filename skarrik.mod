return {
    run = function()
        fassert(type(rawget(_G, "new_mod")) == "function",
            "Skarrik requires Vermintide Mod Framework (VMF). Enable VMF and load it before Skarrik.")
        new_mod("skarrik", {
            mod_script = "scripts/mods/skarrik/main",
            mod_data = "scripts/mods/skarrik/data",
            mod_localization = "scripts/mods/skarrik/localization",
        })
    end,
    packages = {"resource_packages/skarrik/skarrik"},
}
