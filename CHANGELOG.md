# WhereTo Changelog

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
