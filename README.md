# Skarrik Spinemanglr

Play as a Skaven warlord in *Warhammer: Vermintide 2*. Wield a halberd or dual blades, hurl spears and command your Clan Guard.

[Get Skarrik on Steam Workshop](https://steamcommunity.com/sharedfiles/filedetails/?id=3858940473). In the Modded Realm, load [Vermintide Mod Framework](https://steamcommunity.com/sharedfiles/filedetails/?id=1369573612) first.

[Browse the Lua source (r117)](scripts/mods/skarrik). This snapshot omits game assets, some animation data and build tools, so it can't run on its own.

<details>
<summary>How Skarrik works</summary>

Skarrik has [his own career](scripts/mods/skarrik/register.lua) based on the Foot Knight template. The original player unit handles movement, combat and networking. [appearance.lua](scripts/mods/skarrik/appearance.lua) hides its mesh and attaches Skarrik's model. [first_person.lua](scripts/mods/skarrik/first_person.lua) handles the arms and weapons you see in first person.

</details>
