# WhereTo Changelog

## v1.2.0 (2026-12-23)
- **Quest Scout & Mob Tooltip Quest Hints (`QuestScout.lua`):**
  - **Live Mob Tooltip Hint:** hovering or targeting a mob shows a clean one-line hint whenever that mob is needed for a quest you haven't picked up yet, including the quest giver and distance (runs out of combat & outside instances only, reading public tooltip GUIDs — 100% WoW Forever secret-value safe and zero UI taint).
  - **`/kuda квест` (`/wt quest` + keybinding):** inspect your current target mob or object to see every quest that needs it (kills, item drops, or quest-starting drops), complete with availability/prereq/level status, quest giver, distance, travel time, and verdict — routing starts only when you click **`[Маршрут]`** or **`[В очередь]`** (`giver -> nearest target -> turn-in` as an automatic task chain).
  - **`/kuda анализ [метры]` (`/wt scan [yards]`, `[Анализ]` window button + keybinding):** scans `QuestieDB` spawn tables for all untaken quests whose targets spawn within `1000 yd` (default) of your position, finding nearby quests even when mobs aren't currently alive.
- **Live terrain-aware Minimap route line (`MeshBridge.lua`, `MinimapLine.lua`):**
  - Renders a cliff-, wall-, canal-, and mountain-avoiding walking line directly on Blizzard's `Minimap` (`CreateLine`, passive zero-taint overlay, outer rim clip for circular & square minimaps, `7 px` player-arrow center cutout, walked-tail trimming, dashed flight segments, and instant waypoint polyline fallback when no mesh addon is installed).
  - Supports **three runtime mesh engines** with zero duplicate RAM loading: lightweight standalone companion **`WhereTo_Mesh`** (`39.56 MB`, `-43.9%` size-optimized GPL-3.0 pack, loads on demand even without `Polestar`), **`Polestar_Nav`**, and **`ShortestPathForever`**.
  - Automatic stray reroute (`> 28 yd`), post-combat (`PLAYER_REGEN_ENABLED`) and login coordinate deferral, and slash controls: `/kuda line [on|off|solid|dots]` (`/kuda линия [вкл|выкл|линия|точки]`).
- **One-line Multi-Task Route Queues (`RouteChain.lua`):**
  - Queue multiple destinations in a single line using `->`, `→`, or `;` (e.g. `/kuda Починка -> Кузнец Аргус -> Полётка -> 1436:42.5,71.7 Мёртвые копи` or `/kuda plan ...`).
  - Auto-advances on TomTom arrival (with retired-pin token guard against stale callbacks), persists active queue across reloads, and adds Mini-HUD `[▶]` next-task button + `/kuda next`, `/kuda prev`, `/kuda list`.
- **UI, Persistence & Search Polish:**
  - Saved routes older than 30 minutes are automatically dropped on login instead of restoring stale yesterday's arrows.
  - Balanced `675×465` default window (`4` visible step rows, `11` list rows; synced `/kuda reset` `windowSizeVersion = 3`).
  - Exact multi-word NPC name match before service-keyword dispatch (e.g. `«Кузнец Аргус»` routes straight to NPC #514 instead of generic repair), plus `GetPlayerMapID()` `pcall` + secret-value guard.

## v1.1.3 (2026-12-15)
- **Battlemasters search (`/wt battlemaster`, `/wt bg`, `/kuda поле боя`, `/kuda бг`):**
  - Added new `battlemaster` service category across `TextSearch.lua`, `ServiceFinder.lua`, and `Locale.lua` (with automatic `DEFAULT_FLAGS` fallback when `LibQuestieDB.Enum.npcFlags` omits `BATTLEMASTER`).
  - Added **Stormwind Keep** approach route (`ez_1453_stormwind_keep`: Keep Moat Bridge `[74.2, 45.7]` -> Keep Doors `[77.3, 42.2]`) covering all Stormwind battlemasters.
- **WoW Forever shifted-map audit fixes (Classic Era `.classic` fallbacks preserved):**
  - **Stormwind (`1453`):** Main Gates `[73.8, 91.8]` with Valley of Heroes archway pre-step `[65.8, 78.4]`, conditional Stormwind Harbor archway `[44.0, 44.5]` when routing from southern districts (`y > 48`), plus automatic saved-route migration in `TomTomBridge.lua`.
  - **Redridge Mountains (`1433`):** Lakeshire and zone borders aligned to Forever's `-5.09` X coordinate shift.
  - **Mulgore (`1412`) & Eastern Plaguelands (`1423`):** updated shifted cave entrance circles and quest waypoints (`cave_1412_6/7/8`, `cave_1423_31`, quests `#772`, `#781`, `#6021`, `#6024`).
  - **Capitals, borders & dungeons:** Undercity elevator corridor approach `[66.0, 35.0]` (`y > 28`), Dun Algaz Wetlands border `[52.6, 84.5]`, Dalaran central hub `[14.0, 66.0]`, Ragefire Chasm Cleft tunnel `[38.9, 54.6]`, and Maraudon Canyon Meeting Stone `[31.5, 62.4]`.
- **Smart `/kudaway` (`/wtway`) & direct coordinate queries in `/kuda` (`/wt`):**
  - Supports 4 segment formats separated by `;`: `#<mapID> <x> <y> [Title]`, bare `<mapID> <x> <y> [Title]` without `#` (integers `> 100` stay exact `uiMapId`s and are never remapped), `<ZoneOrCityName> <x> <y> [Title]` (e.g. `Азшара 11.9 77.6 Застава Талрендис` or `Azshara 11.9, 77.6 Talrendis Point`), and `<x> <y> [Title]` on the player's current map.
  - Strict validation on every segment (`0 < x, y <= 100`, valid zone/city prefix, available player position when needed): any invalid segment rejects the whole command without altering active TomTom pins.
  - `/kuda` and `/wt` now accept direct coordinates (`1447 11.9 77.6 ...` or `#1447 11.9 77.6 ...`) right in the search box and slash command.
- **Added all 10 remaining flight-point outposts/hubs to searchable Places & aliases (`TravelGraph.lua`, `TextSearch.lua`):**
  - `Talrendis Point` (`Застава Талрендис`), `Valormok` (`Валормок`), `Talonbranch Glade` (`Поляна Когтистых Ветвей`), `Bloodvenom Post` (`Застава Отравленной Крови`), `Stonetalon Peak` (`Пик Каменного Когтя`), `Thalanaar` (`Таланаар`), `Zoram'gar Outpost` (`Форт Зорам'гар`), `Morgan's Vigil` (`Дозор Моргана`), `Flame Crest` (`Пламенеющий Стяг`), and `Revantusk Village` (`Деревня Сломанного Клыка`).
  - Added RU/EN place aliases and outpost prefix nouns (`застава`, `форт`, `дозор`, `пост`, `оплот`, `outpost`, `post`).

## v1.1.2 (2026-12-13)
- **Replaced 2-state toggle buttons with explicit one-way selector buttons across the entire UI:**
  - **Explicit 2-button route mode selector (`[By Ground/Ship]` + `[Via Flight]` / `[Своим ходом]` + `[Через полётку]`):** Both mode buttons are now shown side-by-side below the route header whenever a flight path alternative exists. Clicking `[Своим ходом]` always enables ground/ship routing; clicking `[Через полётку]` always enables flight-master routing; the active mode button displays a green checkmark and emerald-teal highlight, and clicking an already-active mode button keeps it ON without flipping off.
  - **One-way `[Refine]` / `[Уточнить]` button + explicit `[X]` cancel button:** Clicking `[Refine]` always opens and focuses the inline coordinate/note input without toggling it shut or wiping typed text; added a dedicated `[X]` button next to `[OK]` to close the input row.
  - **Uniform active-selection indicator across tabs, quick service chips, active route step arrows, and persistent alternative target pools:** Active tabs (`Quests` / `Places`), active service chips (`Repair`..`Weapons`), and the active step's `[Arrow]` button now display an unmistakable active highlight, and clicking alternative service/NPC candidates preserves the full candidate pool so you can switch back and forth freely.

## v1.1.1 (2026-12-13)
- **Fixed missing-glyph `▯` squares in WoW Forever / Russian `FRIZQT__.TTF` font:** replaced unsupported Unicode symbols (`·`, `→`, `✦`, `▲`, `▼`, `✓`, `⚠`, `×`, `’`) across all UI strings, route titles (`Портал в Дарнас`, `Полётка: ... -> ...`), list pagers (`^ Выше`, `v Ещё`), context header, and footer prerequisite badges (now rendered with crisp native Blizzard `ReadyCheck` icons and `•` bullets).
- **Expanded underground Rogue/Warlock trainer coverage (`OverridesDB.lua`):** added `Erion Shadewhisper` (`#4214`, `[34.5, 25.9]`) and `Kyrai` (`#3561`) inside Darnassus's Cenarion Enclave hollow tree burrow (`[31.8, 16.7]`), `Osborne the Night Man` (`#918`) in Stormwind SI:7 courtyard, and `Zevrost` (`#3326`) / `Gan'rul Bloodeye` (`#5875`) in Orgrimmar's Cleft of Shadow.
- **Dynamic 2-line card header layout:** route step rows now position dynamically below wrapped 2-line NPC titles + subtitle + green active-arrow pill so long titles never crowd Step 1.

## v1.1.0 (2026-12-13)
- **3-layer micro-navigation**: your own refinements (`WhereToDB.userOverrides`) > built-in `OverridesDB.lua` (caves, burrows, cellars, multi-floor houses, WoW Forever Zephras Isle) > QuestieDB. Same-map routes now get entrance steps too (e.g. Darnassus rogue trainer via the Hollow Tree Burrow entrance); steps you have already passed are skipped.
- Stormwind Forever/Classic layout auto-detection (Slaughtered Lamb basement entrance on both).
- **[Via Flight] / [By Ground/Ship]** route toggle with 40+ flight hubs on both continents; the arrow waits at the flight master and jumps ahead on landing.
- Route card refinement bar: **[Entrance Here] [Exact Spot] [Refine] [Reset] [Export]**, free-form input (`31.8 16.7 entrance under roots`, `#1457 31.8 16.7`, or a plain note), `/kuda export` + `/kuda import <text>`.
- Resizable main window (520x356 .. 980x760, bottom-right grip, size/position saved), **Mini-Tracker HUD** (`[Mini]`, `/kuda mini`), 68x20 floating button with `/kuda scale 75|100|125`.

## v1.0.0 (2026-12-13)
- Initial public release of **WhereTo** (`Interface: 16001` WoW Forever & `11508` Classic Era).
- Multi-hop Dijkstra travel router across Kalimdor, Eastern Kingdoms, and custom **WoW Forever** zones (Zephras Isle, Riverglades, Mount Hyjal, Shen'dralas), ships (Stormwind Harbor ⇄ Auberdine, Auberdine → Menethil / Baradin Bay → Southshore loop, Ratchet ⇄ Booty Bay, Goblin Ferry, Skycutters), Deeprun Tram, and Horde Zeppelins.
- Micro-navigation for tricky dungeon entrances (**The Hall of Thanes** spiderweb descent from High Seat to Old Ironforge, **Ruins of Lordaeron** upper courtyard entrance, Blackrock Mountain, Deadmines, Scarlet Monastery, etc.).
- Instant faction-filtered nearest town services via `QuestieDB` (Repair, Flight Master, Innkeeper, Bank, Auctioneer, Class / Weapon / Profession Trainers, Stable Master, Mailbox).
- Interactive Quest Context panel: click any active quest to route to its nearest unfinished objective or turn-in NPC, or ask follow-up filters (`turn in`, `who started`, specific objective items).
- Bilingual **English (`enUS`) + Russian (`ruRU`)** UI and natural-language fuzzy search with typo tolerance, double-consonant folding, Russian case stemming, and automatic wrong keyboard layout (`QWERTY → ЙЦУКЕН`) correction.
- Built-in Prerequisite Diagnostic Checker (`/wt check`, `/kuda check`) verifying `QuestieDB` and `TomTom` with graceful fallback to Blizzard's native map waypoints.
- 100% **Midnight (`12.0` / `16001`) Zero-Taint** architecture — never touches `UISpecialFrames`, `WorldMapFrame`, `QuestLogFrame`, `UIErrorsFrame`, or `C_QuestLog.SetSelectedQuest`.
