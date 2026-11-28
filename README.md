# FinalMap

One seamless world map for **WoW Forever**: every zone stitched together, zoom out of one into the next.
Blizzard's map, quest log and Questie keep working. It also adds the **Deck**, a companion panel beside the
map: your quest log (with Blizzard's quest icons, hover to light a quest's area, click to read it), a
**Route** planner that follows roads, boats, airships and flights, nearest-inn/bank/auction/trainer finders,
and a party / raid / friends list with class icons on the map.

Zephras Isle is on the map too, with its own painted island, detailed map and minimap.

- Slash commands: `/finalmap` (options), `/fmdeck` (the Deck).
- Needs the **QuestieDB** data addon.
- Interface 16001 (WoW Forever).

## Credits and licences

FinalMap is a fork of [OpenMap](https://www.curseforge.com/wow/addons/openmap) (MIT). **The credit for the
map, its art and most of the code belongs to OpenMap**, whose authors and contributors are listed in the
addon (What's new > Credits). Terrain routing uses data and code from
Lodestar (MIT, `LICENSE-Lodestar.txt`); toolbar glyphs are from Lucide (ISC, `LICENSE-Lucide.txt`);
Ace3 libraries under `Libs/`. QuestieDB (GPLv3) is a dependency only and is not included.

Map art is Blizzard Entertainment's, used as in OpenMap; see `Media/Textures/Forever/NOTICE.md` for where
every texture comes from, and which were drawn by other artists with their permission.
The code is MIT (`LICENSE.txt`).
