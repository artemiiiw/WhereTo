# WhereTo — Azeroth & WoW Forever GPS Navigator (`/wt`, `/kuda`, `/куда`)

<p align="center">
  <img src="Media/WhereTo_Logo_400.png" alt="WhereTo Logo" width="160" />
</p>

**WhereTo** (*«Куда идти»*) is an instant, zero-reload in-game GPS navigator for **World of Warcraft: Forever (`1.60.1` / `Interface: 16001`)** and **Classic Era**. Ask where to go in plain English or Russian — a dungeon, capital, city district, ship, tram, nearest repair vendor, profession trainer, or quest objective — and **WhereTo** plots a turn-by-turn multi-hop route and points your **TomTom** arrow automatically as you cross zones.

---

## ✨ Features

- **Multi-Hop Transit Routing (Dijkstra Pathfinder):** Knows ships, zeppelins, the Deeprun Tram, portals, Goblin Ferries, and **WoW Forever** custom transit (Stormwind Harbor ⇄ Auberdine direct boat, Auberdine → Baradin Bay / Menethil → Southshore loop boat, Skycutters to Zephras Isle, Cartel Port ⇄ Powderfuse Port ferry).
- **Dungeon Entrance Micro-Navigation:** Guides you through multi-level approaches — such as the **High Seat spiderweb passage (`43.6, 51.7`)** down to **The Hall of Thanes (`27.6, 47.8`)** in Old Ironforge, or the upper courtyard entrance of **Ruins of Lordaeron** before the Undercity lift.
- **1-Click Nearest Town Services:** Instant faction-aware lookup for **Repair, Flight Master, Transit, Inn, Bank, Auction House, Class Trainer, Weapon Master, Profession Trainers, Stable Master, and Mailboxes**.
- **Active Quest Context:** Click any quest in the left panel to route directly to its nearest unfinished objective or `[READY]` turn-in NPC, or filter by objective / turn-in / starter NPC.
- **Smart Bilingual Search (`enUS` & `ruRU`):** Understands English & Russian queries, colloquial spellings (`orgrimmar` / `огримар`, `hillsbrad` / `хилсбрад`, `stv` / `ств`, `чт`, `мк`), typos, Russian grammatical cases, and accidental wrong keyboard layout (`gjxbyrf` → `починка`).
- **Auto-Advancing Waypoints:** Locks pins on departure piers while you wait for a boat/tram and automatically advances your arrow to the next leg on zone transitions or overland border arrival.
- **Zero Reloads & Zero Midnight UI Taint:** Runs in ~2–3 ms purely in Lua memory and never touches Blizzard's protected `UISpecialFrames`, `WorldMapFrame`, `PVEFrame` (Group Finder), or `C_QuestLog.SetSelectedQuest`.

---

## 📦 Prerequisites (Recommended Companion Addons)

**WhereTo** works standalone out of the box for all **zones, capitals, city districts, towns, transport routes, and dungeon entrances** (using Blizzard's native Map Pin & SuperTrack arrow if `TomTom` is absent). For the complete experience, install these two standard addons:

1. **[TomTom](https://www.curseforge.com/wow/addons/tomtom)** *(Recommended)* — Enables the floating 3D directional **CrazyArrow** and multi-pin route markers.
2. **[Questie](https://www.curseforge.com/wow/addons/questie) + `QuestieDB`** *(Recommended)* — Provides the 15,500+ NPC & quest spawn database for **nearest repair, trainers, vendors, NPC name search, and quest objective routing**.

Run **`/wt check`** (or **`/kuda check`**) in-game at any time to verify that all prerequisites are active.

---

## ⌨️ Slash Commands

| Command | Action |
|---|---|
| `/wt` or `/whereto` or `/kuda` or `/куда` | Open / close the **WhereTo** navigator window |
| `/wt <destination>` or `/kuda <куда>` | Plot route & set arrow immediately without opening the window (e.g. `/wt repair`, `/wt hall of thanes`, `/kuda починка`, `/kuda огримар`) |
| `/wt clear` or `/kuda clear` (`/kuda сброс`) | Clear the active route and arrow |
| `/wt check` or `/kuda check` (`/kuda статус`) | Check status of prerequisites (`QuestieDB`, `TomTom`, `Questie`) |
| `/wt hide` / `show` / `reset` | Hide, show, or reset the top floating HUD button (**Shift + Left-Click** to drag) |
| `/wtway #mapID x y Title; ...` (`/kudaway`) | Import a custom multi-step coordinate chain |

---

## 🇷🇺 Кратко на русском

**WhereTo («Куда идти»)** — мгновенный внутриигровой GPS-навигатор для **WoW Forever (`1.60.1`)** и Classic без перезагрузок интерфейса (`/reload`) и без единого конфликта с системным Поиском группы.

- **Команды:** `/kuda`, `/куда`, `/wt`, `/whereto` (или кнопка **«Куда идти (/kuda)»** сверху экрана; перетаскивание кнопки — **Shift + ЛКМ**).
- **Пререквизиты:** для 3D-стрелки установите **TomTom**, для поиска ближайшей починки, учителей, NPC и целей квестов — **Questie + QuestieDB** (проверить в игре: `/kuda check`, статус также виден внизу окна навигатора).

---

## 📄 License

Released under the [MIT License](LICENSE).
