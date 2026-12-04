# CurseForge listing

## Project fields

- **Name:** FinalMap
- **Summary:** One seamless world map with quest tracking, search and directions, for WoW Forever.
- **Game:** World of Warcraft
- **Categories:** Map & Minimap; Quests & Leveling as a second
- **Logo:** `release/logo.png` (400 x 400: the minimap button's round icon, enlarged from 128 x 128)
- **License:** MIT License
- **Source:** https://github.com/mwbhtx/FinalMap

## Builds

CurseForge packages the GitHub repository itself (`.pkgmeta`), with every commit turned on:

- An untagged commit becomes an **Alpha** file.
- A tag such as `v0.1.0` becomes a **Release** file (one with `alpha` or `beta` in its name, that type).
  A project with no Release file may not show in the app.
- The version in the `.toc` is filled in from the tag, or the commit.
- QuestieDB is listed in `.pkgmeta` as a **Required dependency**, so the CurseForge app installs it with
  FinalMap.
- **Game version:** WoW Forever (1.60.1), matching Interface 16001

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

## What's new in game

After editing `CHANGELOG.md`, run `python tools/changelog.py` and commit both.

## Steps

1. Sign in at https://authors.curseforge.com and create a World of Warcraft addon project.
2. Fill in the fields above and add the logo and screenshots.
3. Create an API token at https://www.curseforge.com/account/api-tokens, then add a webhook in the GitHub
   repository (Settings > Webhooks) with the payload URL
   `https://www.curseforge.com/api/projects/<project id>/package?token=<token>`. Never commit the token.
4. To release: `git tag -a v0.1.1 -m v0.1.1`, then `git push origin v0.1.1`.
5. Optional: add `## X-Curse-Project-ID: <id>` to `FinalMap.toc` once the project exists.

`python tools/package.py` builds the same zip in `dist/`, for testing or uploading by hand.
