# WhereTo — In-Game GPS for WoW Forever & Classic (`/wt`, `/kuda`)

<p align="center">
  <img src="Media/WhereTo_Logo_400.png" alt="WhereTo Logo" width="140" />
</p>

**In-game GPS for WoW Forever (`1.60.1`) & Classic Era** — type `/wt repair`, `/wt rogue trainer`, `/wt battlemaster`, or `/wt deadmines` and follow the arrow across ships, trams, flight paths, and cave entrances.

No `/reload`, instant results (~3 ms), and **zero UI taint** (never breaks Group Finder, World Map, or Blizzard frames).

---

## Try Typing in Chat

```text
/wt repair                -> nearest repair vendor for your faction
/wt battlemaster          -> closest PvP Battlemaster (through Stormwind Keep bridge & doors)
/wt rogue trainer         -> leads to the Hollow Tree entrance [31.8, 16.7], then inside to trainer
/wt deadmines             -> full multi-hop route (ships, tram, zone borders, mine tunnel)
/wt via flight            -> route via your local Flight Master instead of boats/walking
/wt 1447 11.9 77.6 Hub    -> direct route across borders to any coordinates
/wt mini                  -> toggle the compact Mini-Tracker HUD while running
/wt quest                 -> check which untaken quests need your targeted mob & where to pick them up
/wt scan                  -> find all untaken quests whose targets spawn within 1000 yd
/kuda line dots           -> set the minimap route style to breadcrumbs
/kuda plan Sentinel Hill -> 1436:42.5,71.7 Deadmines entrance
```

---

## Why Players Use WhereTo

### Stops Sending You Into Walls, Cliffs & Wrong Floors
Standard waypoint addons drop one pin straight through mountains or tavern walls. **WhereTo** includes **148 tricky NPCs, 193 quests, and 110 caves, burrows, keeps, basements & multi-floor buildings**:
- Sends you **first to the cave mouth, hollow tree root tunnel, moat bridge, or basement door**, then guides you inside to the target.
- **Automatically skips entrance steps** when you are already inside.
- **Fix or share any spot in 1 click:** use `[Entrance Here]` or `[Exact Spot]` right on the route card, or type `"31.8 16.7 entrance under roots"`, and share strings with friends via `/wt export` & `/wt import`.

### Built Specifically for WoW Forever (`1.60.1`) + Classic Era
- **Fixed shifted WoW Forever maps:** accurate routes for Stormwind Main Gates & Heroes Archway, Stormwind Harbor & Keep, Redridge Mountains (Lakeshire), Mulgore caves, and Eastern Plaguelands — while keeping Classic Era (`1.15.x`) fallback coordinates intact.
- **Knows custom Forever transit:** Stormwind Harbor ⇄ Auberdine direct boat, Auberdine → Menethil → Southshore loop, Zephras Isle Skycutters, Cartel Port ⇄ Powderfuse Port ferry, Deeprun Tram, Horde Zeppelins, and all **54 zones**, **6 capitals**, **31 dungeons**, and **all flight outposts** (including Talrendis Point, Valormok, Morgan's Vigil, etc.).

### One-Click Travel Modes & Clean HUD
- **`[By Ground/Ship]` vs. `[Via Flight]`:** explicit two-button selector on every cross-zone route — pick ground/ship transit or fly via your local Flight Master; the arrow waits at the Flight Master and auto-advances on landing.
- **Compact Resizable Window + Mini-Tracker HUD (`/wt mini`):** opens balanced by default (`675×465`) so Azeroth stays clearly visible around all sides, drag bottom-right corner (`460×320` up to `980×760`), collapse into a tiny running HUD, or resize the `68×20` top pill (`/wt scale 75|100|125`, `Shift + Left-Click` to move).
- The **minimap route line** follows walking terrain where a navigation mesh is available and connects WhereTo's waypoints elsewhere. It supports rotating, square and round minimaps, with dashed flight segments and a dots style. The line is enabled by default.
- To start a **task queue**, enter destinations in one line, using `->`, `→`, or a semicolon between tasks. Mix places, NPCs, services, quest queries, and coordinates such as `1436:56.2,47.5 Sentinel Hill`. The Mini-Tracker shows task progress such as `[2/4]`. TomTom arrival advances the queue, and the Mini-Tracker's `[▶]` button advances it from the final waypoint of a task. The active queue is saved across reloads.

### Smart Bilingual Search (`enUS` & `ruRU`)
- Handles typos, slang (`dm`, `sm`, `stv`, `org`, `if`, `sw`), Russian cases (`где починиться в стальгорне`), and accidental wrong keyboard layout (`gjxbyrf` → `починка`, `nbhbcafkm` → `тирисфаль`).
- **Active Quest Panel:** click any quest in your log to route straight to its nearest unfinished objective or turn-in NPC.
- **Quest Scout & Mob Tooltip Hints (`v1.2.0`):** hover a mob out of combat to see a one-line tooltip hint if it belongs to an untaken quest (with distance to the quest giver); run `/wt quest` (`/kuda квест`) on a targeted mob to inspect all quests needing it and click `[Route]` or `[Queue]` (`giver -> objective -> turn-in`), or press **`[Scan]`** (`/wt scan`, `/kuda анализ`) to list untaken quests whose targets spawn within `1000 yd`.

---

## Companion Addons

**WhereTo works standalone** out of the box for zones, capitals, districts, ships/trams/flights, and dungeon entrances (using Blizzard's native Map Pin & SuperTrack arrow when `TomTom` isn't installed). For the complete experience, install:

1. **[TomTom](https://www.curseforge.com/wow/addons/tomtom)** *(Recommended)* — floating 3D **CrazyArrow** and multi-step waypoint auto-advance.
2. **[Questie](https://www.curseforge.com/wow/addons/questie) + `QuestieDB`** *(Recommended)* — 15,500+ NPC & quest spawn database for nearest repair, trainers, battlemasters, NPC name search, and quest routing.
3. **`WhereTo_Mesh`** *(Optional — `39.56 MB` standalone companion)*, **`Polestar_Nav`**, or **`Shortest Path Forever`** — supplies the 4.17-yard terrain mesh for obstacle-avoiding minimap walking routes (`WhereTo` auto-detects whichever is installed with zero RAM duplication).

Run **`/wt check`** (or **`/kuda check`**) in-game at any time to verify setup status.

---

## Slash Commands

| Command | Action |
|---|---|
| `/wt` · `/whereto` · `/kuda` · `/куда` | Open / close the **WhereTo** GPS window |
| `/wt <destination>` or `/kuda <куда>` | Plot route & set arrow immediately (e.g. `/wt repair`, `/wt battlemaster`, `/kuda починка`) |
| `/wt <mapID or Zone> <x> <y> [Title]` | Route across zones directly to coordinates (`/wt 1447 11.9 77.6 Talrendis`) |
| `/wt quest` / `/kuda квест` | Inspect targeted mob/object: which quests need it, who gives them, distance & 1-click route/queue |
| `/wt scan [yards]` / `/kuda анализ [м]` | Scan `QuestieDB` spawns within `1000 yd` (default) for untaken nearby quests |
| `/wtway ...` / `/kudaway ...` | Set a multi-step coordinate chain separated by `;` |
| `/kuda line [on\|off\|solid\|dots]` | Toggle the minimap route line or set its visibility or style |
| `/kuda plan <tasks>` / `/kuda chain <tasks>` | Start a task queue, for example `/kuda plan Sentinel Hill -> 1436:42.5,71.7 Deadmines entrance` |
| `/kuda next` / `/kuda prev` / `/kuda list` | Advance, go back, or list the current queue |
| `/wt mini` / `/kuda mini` | Toggle the compact **Mini-Tracker HUD** |
| `/wt scale 75\|100\|125` | Resize the top HUD button (`Shift + Left-Click` to drag) |
| `/wt export` / `/wt import <text>` | Export or import custom in-game entrance & spot refinements |
| `/wt clear` / `/kuda сброс` | Clear the active route, arrow, and task queue |
| `/wt check` / `/kuda статус` | Run diagnostics for `QuestieDB`, `TomTom` & active terrain mesh (`WhereTo_Mesh` / `Polestar_Nav`) |
| `/wt hide` / `show` / `reset` | Hide, show, or reset the floating button position |

---

## 🇷🇺 На русском

**WhereTo («Куда идти», v1.2.0)** — внутриигровой GPS-навигатор для **WoW Forever (`1.60.1`)** и Classic Era без `/reload` и без единого конфликта с Поиском группы.

- Пишите прямо в чат: `/kuda починка`, `/kuda поле боя`, `/kuda тренер разбойников`, `/kuda мёртвые копи`, `/kuda застава талрендис` или `/kuda 1447 11.9 77.6` — стрелка TomTom поведёт через корабли, поезда, дирижабли, полётки и входы в пещеры/подвалы.
- **Исправлены сдвинутые карты WoW Forever:** Главные ворота, порт и Крепость Штормграда (военачальники БГ), Приозерье в Красногорье, пещеры Мулгора и ВЧЗ, лифты Подгорода, туннель Дун Алгаза, Даларан, входы в Огненную Пропасть и Марадон.
- **Умный поиск:** понимает опечатки, падежи, сленг (`бг`, `мк`, `огримар`) и неверную раскладку (`gjxbyrf` → `починка`).
- **Удобный интерфейс:** явные кнопки режима маршрута **`[Своим ходом]`** / **`[Через полётку]`**, **`[Мини]`**-трекер, изменение размера окна за правый нижний угол, уточнения точек в 1 клик (**`[Вход здесь]`**, **`[Это здесь]`**, `/kuda export`).
- **Маршрут на миникарте** автоматически рисует линию в обход скал, стен и каналов Штормграда (подхватывает облегчённый автономный пакет **`WhereTo_Mesh`**, либо **`Polestar_Nav`** / **`Shortest Path Forever`**, а без сетки соединяет путевые точки). Переключение: `/kuda линия вкл|выкл|линия|точки`.
- Для запуска **очереди задач** введите `/kuda план Гриан Камнегрив -> Кузнец Аргус`. Команды `/kuda далее`, `/kuda назад` и `/kuda очередь` управляют очередью.
- **Разведка квестов (`v1.2.0`):** наведите мышь на моба вне боя — в тултипе появится подсказка, для какого невзятого квеста он нужен и сколько метров до квестодателя; выделите моба и введите `/kuda квест` (статус преквестов, кто выдаёт, время пешком и кнопки `[Маршрут]` / `[В очередь]`), либо нажмите **`[Анализ]`** (`/kuda анализ`) для поиска всех невзятых квестов с целями в радиусе 1 км.
- **Проверка готовности в игре:** `/kuda check`.

---

## License

Released under the [MIT License](LICENSE).
