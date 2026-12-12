# WhereTo Changelog

## v1.0.0 (2026-12-13)
- Initial public release of **WhereTo** (`Interface: 16001` WoW Forever & `11508` Classic Era).
- Multi-hop Dijkstra travel router across Kalimdor, Eastern Kingdoms, and custom **WoW Forever** zones (Zephras Isle, Riverglades, Mount Hyjal, Shen'dralas), ships (Stormwind Harbor ⇄ Auberdine, Auberdine → Menethil / Baradin Bay → Southshore loop, Ratchet ⇄ Booty Bay, Goblin Ferry, Skycutters), Deeprun Tram, and Horde Zeppelins.
- Micro-navigation for tricky dungeon entrances (**The Hall of Thanes** spiderweb descent from High Seat to Old Ironforge, **Ruins of Lordaeron** upper courtyard entrance, Blackrock Mountain, Deadmines, Scarlet Monastery, etc.).
- Instant faction-filtered nearest town services via `QuestieDB` (Repair, Flight Master, Innkeeper, Bank, Auctioneer, Class / Weapon / Profession Trainers, Stable Master, Mailbox).
- Interactive Quest Context panel: click any active quest to route to its nearest unfinished objective or turn-in NPC, or ask follow-up filters (`turn in`, `who started`, specific objective items).
- Bilingual **English (`enUS`) + Russian (`ruRU`)** UI and natural-language fuzzy search with typo tolerance, double-consonant folding, Russian case stemming, and automatic wrong keyboard layout (`QWERTY → ЙЦУКЕН`) correction.
- Built-in Prerequisite Diagnostic Checker (`/wt check`, `/kuda check`) verifying `QuestieDB` and `TomTom` with graceful fallback to Blizzard's native map waypoints.
- 100% **Midnight (`12.0` / `16001`) Zero-Taint** architecture — never touches `UISpecialFrames`, `WorldMapFrame`, `QuestLogFrame`, `UIErrorsFrame`, or `C_QuestLog.SetSelectedQuest`.
