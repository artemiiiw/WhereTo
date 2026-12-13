# WhereTo — Azeroth & WoW Forever GPS Navigator (`/wt`, `/kuda`, `/куда`)

<p align="center">
  <img src="Media/WhereTo_Logo_400.png" alt="WhereTo Logo" width="160" />
</p>

**WhereTo** (*«Куда идти»*, **v1.1.0**) is an instant, zero-reload in-game GPS navigator for **World of Warcraft: Forever (`1.60.1` / `Interface: 16001`)** and **Classic Era**. Ask where to go in plain English or Russian — a dungeon, capital, city district, ship, tram, nearest repair vendor, underground class trainer, cave objective, or active quest — and **WhereTo** plots a turn-by-turn multi-hop route and points your **TomTom** arrow automatically as you cross zones and enter caves or multi-floor buildings.

---

## ✨ Features

- **3-Layer 3D Micro-Navigation (Caves, Underground Burrows, Cellars & Multi-Floor Towers):**
  - **Layer 1 (`QuestieDB` + `TravelGraph`):** `15,500+` NPCs, services, objects & quest spawns across `54` zones, `6` capitals, `31` dungeons, `47` towns/hubs, and `58` city districts.
  - **Layer 2 (`OverridesDB`):** Built-in ground-truth approach waypoints for **`143` multi-level NPCs, `193` quests, and `109` caves, mines, barrow dens, cellars & multi-floor buildings** — routes you **first to the cave mouth / hollow tree root tunnel / tavern basement door / 2nd-floor stairs** and **then inside to the NPC or quest objective** (automatically skipping the entrance once you are already inside!).
  - **Layer 3 (In-Game User Refinements):** One-click **`[Entrance Here]` (`[Вход здесь]`)** and **`[Exact Spot]` (`[Это здесь]`)** buttons right on the route card, plus free-form coordinate/note input (`"31.8 16.7 tunnel under roots"` or `"upstairs left room"`) and **`/wt export` / `/wt import`** to share discoveries.
- **1-Click Flight-Path vs. Ground/Ship Toggle (`[Via Flight]` / `[By Ground/Ship]`):** Instantly switch cross-zone routes between your local **Flight Master** and overland/ship/tram transit.
- **Multi-Hop Transit Routing (Dijkstra Pathfinder):** Knows ships, zeppelins, the Deeprun Tram, portals, Goblin Ferries, and **WoW Forever** custom transit (Stormwind Harbor ⇄ Auberdine direct boat, Auberdine → Baradin Bay / Menethil → Southshore loop boat, Skycutters to Zephras Isle, Cartel Port ⇄ Powderfuse Port ferry).
- **OS-Style Resizable Window, Mini-Tracker HUD & Compact Top Pill:** Drag the bottom-right corner to resize the window (`520×356` to `980×760`), collapse to a compact **Mini-Tracker HUD** (`/wt mini`), or scale the sleek `68×20` top pill (`/wt scale 75|100|125`).
- **Smart Bilingual Search (`enUS` & `ruRU`):** Understands English & Russian queries, colloquial spellings (`orgrimmar` / `огримар`, `hillsbrad` / `хилсбрад`, `stv` / `ств`, `чт`, `мк`), typos, Russian grammatical cases, and accidental wrong keyboard layout (`gjxbyrf` → `починка`).
- **Zero Reloads & Zero Midnight UI Taint:** Runs in ~3 ms purely in Lua memory and never touches Blizzard's protected `UISpecialFrames`, `WorldMapFrame`, `PVEFrame` (Group Finder), or `C_QuestLog.SetSelectedQuest`.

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
| `/wt <destination>` or `/kuda <куда>` | Plot route & set arrow immediately without opening the window (e.g. `/wt repair`, `/wt rogue trainer`, `/kuda починка`, `/kuda огримар`) |
| `/wt mini` or `/kuda mini` | Toggle the compact **Mini-Tracker HUD** |
| `/wt scale 75\|100\|125` | Adjust top floating button size (**Shift + Left-Click** to drag) |
| `/wt export` / `/wt import <text>` | Export or import custom in-game coordinate & entrance refinements |
| `/wt clear` or `/kuda clear` (`/kuda сброс`) | Clear the active route and arrow |
| `/wt check` or `/kuda check` (`/kuda статус`) | Check status of prerequisites (`QuestieDB`, `TomTom`, `Questie`) |
| `/wt hide` / `show` / `reset` | Hide, show, or reset the top floating HUD button |
| `/wtway #mapID x y Title; ...` (`/kudaway`) | Import a custom multi-step coordinate chain |

---

## 🇷🇺 Кратко на русском

**WhereTo («Куда идти», v1.1.0)** — мгновенный внутриигровой GPS-навигатор для **WoW Forever (`1.60.1`)** и Classic без перезагрузок интерфейса (`/reload`) и без единого конфликта с системным Поиском группы.

- **3D-микронавигация по пещерам, дуплам, подвалам и этажам:** ведёт сначала ко входу в пещеру / туннель в корнях дерева / подвал таверны / лестницу 2-го этажа, а затем внутрь к тренеру или цели квеста (и сам пропускает вход, если вы уже внутри).
- **Уточнение точек прямо в игре:** кнопки **«Вход здесь»**, **«Это здесь»** и **«Уточнить»** (можно ввести `31.8 16.7 вход под корнями` или текстовую заметку) + экспорт `/kuda export`.
- **Переключатель «Через полётку / Своим ходом»**, изменение размера окна мышкой за правый нижний угол, компактный **Мини-трекер** (`/kuda mini`) и уменьшенная в 3 раза кнопка `/kuda` сверху экрана (`Shift + ЛКМ` — перетащить, `/kuda scale 75|100|125` — масштаб).
- **Пререквизиты:** **TomTom** (3D-стрелка) + **Questie / QuestieDB** (база 15 500+ NPC и квестов; проверка в игре: `/kuda check`).

---

## 📄 License

Released under the [MIT License](LICENSE).
