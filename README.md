# Skarrik Spinemanglr

Lua source for **r117** of the playable Skaven warlord in *Warhammer: Vermintide 2*. For the playable build, use the [Steam Workshop release](https://steamcommunity.com/sharedfiles/filedetails/?id=3858940473) with [Vermintide Mod Framework](https://steamcommunity.com/sharedfiles/filedetails/?id=1369573612) loaded first in the Modded Realm.

## Why does Skarrik sometimes show up as Foot Knight?

Skarrik starts with the Foot Knight career template (`es_knight`). [standalone.lua](scripts/mods/skarrik/standalone.lua) selects the template. [standalone_profile.lua](scripts/mods/skarrik/standalone_profile.lua) creates a separate hero profile (`skarrik_roster`), and [register.lua](scripts/mods/skarrik/register.lua) registers his own career (`skarrik_warlord`). A tool that reads inherited fields can still show the template name.

The game keeps the player unit for movement, combat and networking. In [appearance.lua](scripts/mods/skarrik/appearance.lua), the `spawn` function hides the original mesh, links the warlord to the player and disables physics on the cosmetic units. The warlord has its own animation state machine. [first_person.lua](scripts/mods/skarrik/first_person.lua) handles the first-person arms and weapons separately.

## Reading the code

| Area | Starting points |
| --- | --- |
| VMF entry and module order | [skarrik.mod](skarrik.mod) · [main.lua](scripts/mods/skarrik/main.lua) |
| Character selection and inventory | [standalone_picker.lua](scripts/mods/skarrik/standalone_picker.lua) · [inventory.lua](scripts/mods/skarrik/inventory.lua) |
| Weapons and equipment sync | [weapons.lua](scripts/mods/skarrik/weapons.lua) · [equipment_sync.lua](scripts/mods/skarrik/equipment_sync.lua) |
| Abilities and talents | [ability.lua](scripts/mods/skarrik/ability.lua) · [talents.lua](scripts/mods/skarrik/talents.lua) · [order_sync.lua](scripts/mods/skarrik/order_sync.lua) |
| Clan Guard | [warband.lua](scripts/mods/skarrik/warband.lua) · [warband_ai.lua](scripts/mods/skarrik/warband_ai.lua) · [retinue_combat.lua](scripts/mods/skarrik/retinue_combat.lua) |
| Chaos Wastes | [wastes.lua](scripts/mods/skarrik/wastes.lua) |
| Mod settings and translations | [data.lua](scripts/mods/skarrik/data.lua) · [language.lua](scripts/mods/skarrik/language.lua) · [localization.lua](scripts/mods/skarrik/localization.lua) |

## Scope of this snapshot

This repository is for reading the code. It cannot be built or played on its own. The game assets, packaged resources, preview video, build and publishing tools, and three tables sampled from game animation clips (`arm_poses.lua`, `control_tracks.lua` and `sweeps.lua`) are omitted. References to the original resource paths remain in the scripts.
