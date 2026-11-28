# CurseForge listing

## Before you submit

- **Artist permission.** The maps and sea art by Santiago Reyes (`MapDungeonDrawn/`, `MapChart/`,
  `MapGapFill/`) are not covered by the MIT licence. `NOTICE.md` records permission given to
  **OpenMap**. Credit alone doesn't pass that on: get Santiago Reyes's OK for FinalMap before
  publishing, or leave that art out.

## Project fields

- **Name:** FinalMap
- **Summary:** One seamless world map with quest tracking, search and directions, for WoW Forever.
- **Game:** World of Warcraft
- **Categories:** Map & Minimap; Quests & Leveling as a second
- **Logo:** `release/logo.png` (square, at least 400 x 400: the original parchment-and-compass image)
- **License:** MIT License
- **Source:** leave blank (the GitHub repository isn't public)

## File upload

- **File:** `dist/FinalMap-0.1.0.zip`
- **Release type:** Release. (A project with no Release file may not show in the app.)
- **Game version:** WoW Forever (1.60.1), matching Interface 16001
- **Changelog:** the 0.1.0 section of `CHANGELOG.md`
- **Related projects:** [QuestieDB](https://www.curseforge.com/wow/addons/questiedb) (project ID 1696795) as a
  **Required dependency**, so the CurseForge app installs it with FinalMap

## Description

**FinalMap** stitches every zone into one seamless world map. Zoom out of one zone and straight into
the next, with your quest log, a search box and directions beside it. Blizzard's map and quest log
keep working.

**Map**

- Every zone on one map, including Zephras Isle
- Painted maps for WoW Forever's own dungeons
- Quest areas and objective dots on the map and minimap
- Class icons for your party, raid, friends and guild

**Search**

- Find places, NPCs, services, class and profession trainers, and your own quests
- Find items and recipes, with the item tooltip, and see who sells or drops them
- Filter results by kind
- Left-click a result for a line to it on the map and minimap, with a minimap arrow; click again to
  remove it
- Right-click a result to set a waypoint

**Getting there**

- Routes that follow roads, boats, airships and flights
- Quick Search buttons for the things you look up most

Needs the **QuestieDB** addon. The CurseForge app installs it for you; if you install by hand, download
it too.

Type `/finalmap` for settings.

**Credits**

FinalMap is a fork of [OpenMap](https://www.curseforge.com/wow/addons/openmap) (MIT). The credit for
the map, its art and most of the code belongs to OpenMap's authors and contributors. Terrain routing uses data and code from Lodestar by Daniel Costa (MIT). Toolbar glyphs
are from Lucide (ISC). Hand-painted art by Santiago Reyes, made for OpenMap. Map art is Blizzard Entertainment's.
QuestieDB is a separate addon by its own authors.

## Screenshots to take

1. The world map zoomed out across several zones
2. The quest log beside the map, with a quest area lit
3. Search results with the filter buttons
4. An item's sellers, with its tooltip showing
5. The line and gold arrow on the minimap
6. A painted dungeon map

## Steps

1. Sign in at https://authors.curseforge.com and create a World of Warcraft addon project.
2. Fill in the fields above and add the logo and screenshots.
3. Run `python tools/package.py`, then upload the zip from `dist/`.
4. Optional: add `## X-Curse-Project-ID: <id>` to `FinalMap.toc` once the project exists.
