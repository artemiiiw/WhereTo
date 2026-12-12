-- Locale.lua — WhereTo v1.0.0 (Azeroth & WoW Forever GPS Navigator)
-- Bilingual localization: native Russian (ruRU) and English (enUS / international fallback).
-- Pure Lua 5.1, zero external dependencies, zero Blizzard UI taint.

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT
WT.ns = ns

local RU = {
    ADDON_TITLE = "WhereTo — Куда идти",
    FLOAT_LABEL = "|cFF00FFAAКуда идти|r |cFFAAAAAA(/kuda)|r",
    PREFIX = "|cFF00FFAA[WhereTo]|r ",
    CLEAR_BTN = "Сброс стрелки",
    RESET_CTX_BTN = "× Произвольный",
    GO_BTN_FIND = "Найти / Стрелка",
    GO_BTN_ASK = "Показать / Стрелка",
    TAB_QUESTS = "Квесты",
    TAB_PLACES = "Места",
    FREE_MODE_ROW = "|cFF00FFAA✦ Произвольный запрос|r",
    CTX_QUEST_FMT = "|cFF00FFAAКонтекст квеста:|r |cFFFFFFFF«%s»|r |cFFAAAAAA— пиши вопрос по квесту и жми Enter|r",
    CTX_FREE = "|cFFFFD100Режим:|r |cFF00FFAA✦ Произвольный запрос|r |cFFAAAAAA— любое место, данж, NPC или сервис|r",
    HINT_TITLE = "✦ Произвольный запрос",
    HINT_SUB = "1) Введи куда добраться («чертоги танов», «огримар», «починка», «поезд»...) и жми Enter.\n2) Или выбери КВЕСТ слева — он станет контекстом, покажет координаты и цели!",
    QUEST_LOG_EMPTY = "|cFF999999Журнал квестов пуст|r",
    READY_TAG = "[ГОТОВ]",
    HDR_DUNGEONS = "Подземелья",
    HDR_CITIES = "Столицы",
    HDR_HUBS = "Города и транспорт",
    BTN_UP = "▲ Выше",
    BTN_MORE = "▼ Ещё",
    BTN_MORE_FMT = "▼ Ещё (%d/%d)",
    BTN_ALL_PINS = "Все точки",
    BTN_STEP_ARROW = "Стрелка",
    ALT_LABEL = "Цели / варианты (клик — стрелка):",
    NOT_FOUND = "|cFFFF6666Не найдено|r",
    YOU_LABEL = "|cFFFFD100Ты:|r",
    IN_INSTANCE_TAG = "|cFF999999(внутри / инстанс)|r",
    LAST_KNOWN_TAG = " |cFF999999(посл. известная)|r",
    NO_COORDS = "|cFF999999нет координат|r",
    PILL_TOMTOM = "Стрелка TomTom ведёт",
    PILL_BLIZZARD = "Метка на карте ведёт",
    ROUTE_STEPS_FMT = "Маршрут: %d %s",
    YARDS_FMT = "%d ярд.",
    DUNGEON_LVL_FMT = "подземелье %d–%d ур.",
    ARROW_CLEARED = "Стрелка сброшена.",
    ALL_PINS_SET = "Все точки маршрута поставлены на карту.",
    STEP_ARROW_FMT = "Стрелка: шаг %d — %s [%s, %s]",
    ROUTE_STEP_ANNOUNCE = "Маршрут (шаг %d/%d): %s [%s, %s]",
    ARRIVED_FMT = "Ты на месте: %s",
    RESUME_ROUTE_FMT = "Продолжаем маршрут (шаг %d/%d): %s [%s, %s]",
    READY_LOGIN_FMT = "v%s готов. /kuda (/wt) — окно, /kuda <куда> — стрелка сразу.",
    BTN_HIDDEN_MSG = "Кнопка скрыта. Вернуть: /kuda show",
    BTN_RESET_MSG = "Кнопка возвращена наверх экрана.",
    HELP_LINE1 = "/kuda (/куда, /wt, /whereto) — окно · /kuda <куда> — стрелка сразу (напр. /kuda починка, /kuda чертоги)",
    HELP_LINE2 = "/kuda clear — сброс стрелки · /kuda check — проверка пререквизитов · /kuda hide|show|reset — кнопка",
    HELP_LINE3 = "/wtway (/kudaway) #карта x y Название; ... — свой многошаговый маршрут",
    TT_TITLE_FMT = "WhereTo «Куда идти» v%s",
    TT_CLICKS = "ЛКМ: открыть/закрыть · ПКМ: список мест",
    TT_DRAG = "Shift + ЛКМ: перетащить кнопку",
    TT_SLASH = "/kuda <запрос> или /wt <запрос> — стрелка сразу",
    CHIP_REPAIR = "Починка",
    CHIP_FLIGHT = "Полётка",
    CHIP_TRANSPORT = "Транспорт",
    CHIP_INN = "Таверна",
    CHIP_BANK = "Банк",
    CHIP_AUCTION = "Аукцион",
    CHIP_TRAINER = "Тренер",
    CHIP_WEAPON = "Оружейник",
    CAT_REPAIR = "Починка",
    CAT_FLIGHT = "Мастер полётов",
    CAT_INN = "Таверна",
    CAT_BANK = "Банк",
    CAT_AUCTION = "Аукцион",
    CAT_STABLE = "Смотритель стойл",
    CAT_CLASS_TRAINER = "Тренер класса",
    CAT_WEAPON_TRAINER = "Мастер оружия",
    CAT_PROF_TRAINER = "Тренер профессии",
    CAT_MAILBOX = "Почтовый ящик",
    CAT_TRANSPORT = "Транспорт",
    ERR_NO_QUESTIEDB = "Пререквизит QuestieDB не загружен — поиск NPC и квестов недоступен. Установи и включи аддоны Questie + QuestieDB (/kuda check).",
    ERR_SERVICE_NOT_FOUND = "Не нашёл: %s (дружественных для твоей фракции).",
    ERR_QUERY_UNKNOWN = "Не понял запрос «%s». Попробуй: «починка», «чертоги танов», «тренер», «полётка».",
    ERR_UNKNOWN_PLACE = "Неизвестное место.",
    ERR_NO_POS = "Не удалось определить твою позицию.",
    ERR_NO_TRANSPORT = "Транспорт рядом не найден.",
    ERR_WAY_FORMAT = "Формат: /wtway #1453 72.0 27.6 Поезд; #1455 27.6 47.8 Чертоги",
    NOTE_IN_INSTANCE = "Ты сейчас внутри туннеля/инстанса (игра скрывает координаты) — точка поставлена снаружи, стрелка подхватится сразу на выходе.",
    NOTE_MAILBOX_INN = "Почтовый ящик стоит у входа в таверну.",
    NOTE_HOSTILE_NPC = "Это враждебный NPC/моб — будь осторожен.",
    NOTE_SPAWNS_FMT = "Точек появления: %d — веду к ближайшей.",
    PREREQ_HEADER = "Проверка пререквизитов WhereTo:",
    PREREQ_QDB_OK = "  |cFF33FF66[OK]|r QuestieDB — подключён (база NPC, сервисов и квестов активна)",
    PREREQ_QDB_MISS = "  |cFFFFAA00[НЕТ]|r QuestieDB — не найден! Доступны города/данжи/корабли; для NPC и квестов установи Questie + QuestieDB",
    PREREQ_TT_OK = "  |cFF33FF66[OK]|r TomTom — подключён (3D-стрелка CrazyArrow активна)",
    PREREQ_TT_MISS = "  |cFFFFAA00[НЕТ]|r TomTom — не найден! Используется штатная метка карты Blizzard (для 3D-стрелки установи TomTom)",
    PREREQ_Q_OK = "  |cFF33FF66[OK]|r Questie — подключён",
    PREREQ_Q_OPT = "  |cFFAAAAAA[Инфо]|r Questie — не загружен (встроенная таблица 1066 зон WhereTo активна)",
    PREREQ_BADGE_OK = "|cFF33FF66QuestieDB ✓ · TomTom ✓|r",
}

local EN = {
    ADDON_TITLE = "WhereTo — Azeroth Navigator",
    FLOAT_LABEL = "|cFF00FFAAWhereTo|r |cFFAAAAAA(/wt)|r",
    PREFIX = "|cFF00FFAA[WhereTo]|r ",
    CLEAR_BTN = "Clear Arrow",
    RESET_CTX_BTN = "× Free Search",
    GO_BTN_FIND = "Find / Arrow",
    GO_BTN_ASK = "Route / Arrow",
    TAB_QUESTS = "Quests",
    TAB_PLACES = "Places",
    FREE_MODE_ROW = "|cFF00FFAA✦ Free Search|r",
    CTX_QUEST_FMT = "|cFF00FFAAQuest context:|r |cFFFFFFFF\"%s\"|r |cFFAAAAAA— ask about objective / turn-in & press Enter|r",
    CTX_FREE = "|cFFFFD100Mode:|r |cFF00FFAA✦ Free Search|r |cFFAAAAAA— any zone, city, dungeon, NPC or service|r",
    HINT_TITLE = "✦ Free Search",
    HINT_SUB = "1) Type where to go (\"deadmines\", \"orgrimmar\", \"repair\", \"tram\", \"hall of thanes\"...) and press Enter.\n2) Or click any QUEST on the left to route to its nearest objective or turn-in!",
    QUEST_LOG_EMPTY = "|cFF999999Quest log is empty|r",
    READY_TAG = "[READY]",
    HDR_DUNGEONS = "Dungeons",
    HDR_CITIES = "Capitals",
    HDR_HUBS = "Towns & Transit",
    BTN_UP = "▲ Up",
    BTN_MORE = "▼ More",
    BTN_MORE_FMT = "▼ More (%d/%d)",
    BTN_ALL_PINS = "All Pins",
    BTN_STEP_ARROW = "Arrow",
    ALT_LABEL = "Objectives / alternatives (click for arrow):",
    NOT_FOUND = "|cFFFF6666Not Found|r",
    YOU_LABEL = "|cFFFFD100You:|r",
    IN_INSTANCE_TAG = "|cFF999999(indoors / instance)|r",
    LAST_KNOWN_TAG = " |cFF999999(last known)|r",
    NO_COORDS = "|cFF999999no coordinates|r",
    PILL_TOMTOM = "TomTom arrow active",
    PILL_BLIZZARD = "Map waypoint active",
    ROUTE_STEPS_FMT = "Route: %d %s",
    YARDS_FMT = "%d yd",
    DUNGEON_LVL_FMT = "dungeon lvl %d–%d",
    ARROW_CLEARED = "Waypoint arrow cleared.",
    ALL_PINS_SET = "All route waypoints placed on the map.",
    STEP_ARROW_FMT = "Arrow: step %d — %s [%s, %s]",
    ROUTE_STEP_ANNOUNCE = "Route (step %d/%d): %s [%s, %s]",
    ARRIVED_FMT = "Arrived: %s",
    RESUME_ROUTE_FMT = "Resuming route (step %d/%d): %s [%s, %s]",
    READY_LOGIN_FMT = "v%s ready. /wt (/kuda) — window, /wt <target> — instant arrow.",
    BTN_HIDDEN_MSG = "Floating button hidden. Restore with: /wt show",
    BTN_RESET_MSG = "Floating button reset to top center.",
    HELP_LINE1 = "/wt (/whereto, /kuda, /куда) — toggle window · /wt <where> — instant route & arrow (e.g. /wt repair, /wt deadmines)",
    HELP_LINE2 = "/wt clear — clear arrow · /wt check — check prerequisites · /wt hide|show|reset — floating button",
    HELP_LINE3 = "/wtway (/kudaway) #mapID x y Title; ... — custom multi-step route",
    TT_TITLE_FMT = "WhereTo Navigator v%s",
    TT_CLICKS = "Left-Click: toggle window · Right-Click: places list",
    TT_DRAG = "Shift + Left-Click: drag button",
    TT_SLASH = "/wt <query> or /kuda <query> — instant arrow",
    CHIP_REPAIR = "Repair",
    CHIP_FLIGHT = "Flight",
    CHIP_TRANSPORT = "Transit",
    CHIP_INN = "Inn",
    CHIP_BANK = "Bank",
    CHIP_AUCTION = "Auction",
    CHIP_TRAINER = "Trainer",
    CHIP_WEAPON = "Weapons",
    CAT_REPAIR = "Repair",
    CAT_FLIGHT = "Flight Master",
    CAT_INN = "Innkeeper",
    CAT_BANK = "Banker",
    CAT_AUCTION = "Auctioneer",
    CAT_STABLE = "Stable Master",
    CAT_CLASS_TRAINER = "Class Trainer",
    CAT_WEAPON_TRAINER = "Weapon Master",
    CAT_PROF_TRAINER = "Profession Trainer",
    CAT_MAILBOX = "Mailbox",
    CAT_TRANSPORT = "Transit",
    ERR_NO_QUESTIEDB = "Prerequisite QuestieDB is not loaded — NPC & quest spawns unavailable. Install & enable Questie + QuestieDB (/wt check).",
    ERR_SERVICE_NOT_FOUND = "Could not find friendly %s for your faction.",
    ERR_QUERY_UNKNOWN = "Could not understand \"%s\". Try: \"repair\", \"deadmines\", \"trainer\", \"flight\", \"orgrimmar\".",
    ERR_UNKNOWN_PLACE = "Unknown destination.",
    ERR_NO_POS = "Could not determine your player position.",
    ERR_NO_TRANSPORT = "No nearby transport found.",
    ERR_WAY_FORMAT = "Format: /wtway #1453 72.0 27.6 Tram; #1455 27.6 47.8 Hall of Thanes",
    NOTE_IN_INSTANCE = "You are inside a tunnel/instance (Blizzard hides indoor coordinates) — pin placed outside, arrow engages on exit.",
    NOTE_MAILBOX_INN = "A mailbox is located right outside the inn.",
    NOTE_HOSTILE_NPC = "Warning: hostile NPC/mob — approach with caution.",
    NOTE_SPAWNS_FMT = "Spawn locations: %d — routing to the nearest one.",
    PREREQ_HEADER = "WhereTo Prerequisite Check:",
    PREREQ_QDB_OK = "  |cFF33FF66[OK]|r QuestieDB — loaded (15,500+ NPCs, services & quest spawns active)",
    PREREQ_QDB_MISS = "  |cFFFFAA00[MISSING]|r QuestieDB — not loaded! Zones/dungeons/ships work; install Questie + QuestieDB for NPC & quest routing",
    PREREQ_TT_OK = "  |cFF33FF66[OK]|r TomTom — loaded (3D CrazyArrow active)",
    PREREQ_TT_MISS = "  |cFFFFAA00[MISSING]|r TomTom — not loaded! Using Blizzard map waypoint fallback (install TomTom for 3D arrow)",
    PREREQ_Q_OK = "  |cFF33FF66[OK]|r Questie — loaded",
    PREREQ_Q_OPT = "  |cFFAAAAAA[Info]|r Questie — not loaded (WhereTo built-in 1,066-area table active)",
    PREREQ_BADGE_OK = "|cFF33FF66QuestieDB ✓ · TomTom ✓|r",
}

WT.LOCALES = { ruRU = RU, enUS = EN }

function WT.SetLocale(loc)
    if loc == "ruRU" then
        WT.locale = "ruRU"
        WT.isRU = true
        WT.L = RU
    else
        WT.locale = "enUS"
        WT.isRU = false
        WT.L = EN
    end
    return WT.L
end

local clientLoc = (type(GetLocale) == "function" and GetLocale()) or "ruRU"
WT.SetLocale(clientLoc == "ruRU" and "ruRU" or "enUS")

--- Localized display name for a place or zone table `{ ru = ..., en = ... }`.
function WT.PlaceName(p)
    if type(p) ~= "table" then return tostring(p or "") end
    if WT.isRU then return p.ru or p.en or "" end
    return p.en or p.ru or ""
end

--- Inspect runtime status of optional/recommended prerequisites (QuestieDB, TomTom, Questie).
function WT.CheckPrerequisites()
    local hasQuestieDB = type(_G.NpcDB) == "table" and type(_G.NpcDB.name) == "function"
        and type(_G.QuestDB) == "table"
    local hasTomTom = type(_G.TomTom) == "table" and type(_G.TomTom.AddWaypoint) == "function"
    local hasQuestie = type(_G.QuestieLoader) == "table"
    local hasBlizzWay = type(_G.C_Map) == "table" and type(_G.C_Map.SetUserWaypoint) == "function"
    local L = WT.L
    local badge
    if hasQuestieDB and hasTomTom then
        badge = L.PREREQ_BADGE_OK
    else
        local qPart = hasQuestieDB and "|cFF33FF66QuestieDB ✓|r" or "|cFFFFAA00QuestieDB ⚠|r"
        local tPart = hasTomTom and "|cFF33FF66TomTom ✓|r" or "|cFFFFAA00TomTom ⚠|r"
        badge = qPart .. " |cFF888888·|r " .. tPart
    end
    return {
        questieDB = hasQuestieDB,
        tomTom = hasTomTom,
        questie = hasQuestie,
        blizzardWaypoint = hasBlizzWay,
        allOptimal = hasQuestieDB and hasTomTom,
        badge = badge,
        lines = {
            L.PREREQ_HEADER,
            hasQuestieDB and L.PREREQ_QDB_OK or L.PREREQ_QDB_MISS,
            hasTomTom and L.PREREQ_TT_OK or L.PREREQ_TT_MISS,
            hasQuestie and L.PREREQ_Q_OK or L.PREREQ_Q_OPT,
        },
    }
end

return WT.L
