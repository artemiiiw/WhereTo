-- QuestScout.lua — WhereTo v1.2.0
-- «Разведка квестов»: what is this mob needed for, and which untaken quests have targets around me?
--   /kuda квест      — quests that need the current target (kill / item drop / item that starts a quest)
--   /kuda анализ [N] — quests NOT in the log whose targets spawn within N yards (default 1000)
--   tooltip hint     — one line on a mob's tooltip when it is needed for a quest you have not taken
-- Pure QuestieDB reads (NpcDB / ObjectDB / ItemDB / QuestDB), all guarded by pcall. A card is shown first:
-- nothing is routed until the player presses [Маршрут] or [В очередь]. Zero Blizzard UI taint.

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local QS = {}
WT.QuestScout = QS
ns.QuestScout = QS

QS.BATCH = 150
QS.TICK = 0.05
QS.DEFAULT_RADIUS = 1094 -- yards (= 1 km)
QS.YARD_M = 0.9144
QS.MAX_ROWS = 10
QS.RUN_SPEED = 7 -- yards per second on foot

local band = (bit and bit.band) or function(a, b)
    local r, m = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + m end
        a, b, m = math.floor(a / 2), math.floor(b / 2), m * 2
    end
    return r
end

local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end

local function isRU() return WT.isRU ~= false end

local T = {
    ru = {
        TITLE_TARGET = "Квесты для цели",
        TITLE_AREA = "Анализ района",
        NO_TARGET = "Выдели моба (или предмет/объект) и снова набери /kuda квест.",
        NO_DB = "Нужна база Questie (QuestieDB) — без неё разведка квестов не работает.",
        NOT_NEEDED = "«%s» не нужен ни для одного квеста из базы.",
        NONE_AROUND = "В радиусе %s нет целей для невзятых квестов.",
        HDR_TARGET = "«%s» нужен для:",
        HDR_AREA = "Невзятые квесты с целями в радиусе %s:",
        ROUTE = "Маршрут",
        QUEUE = "В очередь",
        CLOSE = "Закрыть",
        ANALYZE_BTN = "Анализ",
        KILL = "убить",
        DROP = "добыча: %s",
        STARTS = "начинается с предмета «%s»",
        OBJ = "объект",
        ST_AVAILABLE = "можно взять",
        ST_ACTIVE = "уже в журнале",
        ST_DONE = "уже выполнен",
        ST_LEVEL = "нужен %d ур.",
        ST_LOCKED = "сначала: %s",
        ST_EXCL = "недоступен (взят альтернативный)",
        ST_NOSTART = "нет точки выдачи в базе",
        GIVER = "выдаёт %s",
        GIVER_ITEM = "предмет падает с %s",
        TARGETS_AT = "цели в %s",
        SEC = "~%d сек",
        MIN = "~%d мин",
        OTHER_ZONE = "%s, %s",
        V_GREY = "серый — мало опыта",
        V_ELITE = "элитные цели — лучше в группе",
        V_FAR = "далеко",
        V_WALK = "идти %s",
        V_OK = "рядом, стоит взять",
        V_ACTIVE = "уже взят — веду к цели",
        TT = "|cFFFFD100WhereTo:|r нужен для «%s» — %s",
        TT_GIVER = "не взят, выдаёт %s",
        TT_LOCKED = "не взят, сначала сдай %s",
        TT_TURNIN_AT = "— %s",
        Q_GIVER = "Взять: %s",
        Q_TARGET = "Цель: %s",
        Q_TURNIN = "Сдать: %s",
        IN_LOG = "в журнале",
        INDEXING = "Строю индекс квестов... (один раз за сессию)",
        HELP = "/kuda квест — для какого квеста нужна цель; /kuda анализ [метры] — невзятые квесты с целями рядом",
    },
    en = {
        TITLE_TARGET = "Quests for target",
        TITLE_AREA = "Area scan",
        NO_TARGET = "Target a mob (or object) and type /wt quest again.",
        NO_DB = "Quest scouting needs Questie's database (QuestieDB).",
        NOT_NEEDED = "«%s» is not needed for any quest in the database.",
        NONE_AROUND = "No targets of untaken quests within %s.",
        HDR_TARGET = "«%s» is needed for:",
        HDR_AREA = "Untaken quests with targets within %s:",
        ROUTE = "Route",
        QUEUE = "Queue",
        CLOSE = "Close",
        ANALYZE_BTN = "Scan",
        KILL = "kill",
        DROP = "drops: %s",
        STARTS = "starts from item «%s»",
        OBJ = "object",
        ST_AVAILABLE = "available",
        ST_ACTIVE = "already in log",
        ST_DONE = "completed",
        ST_LEVEL = "needs level %d",
        ST_LOCKED = "first: %s",
        ST_EXCL = "unavailable (alternative taken)",
        ST_NOSTART = "no quest giver in database",
        GIVER = "from %s",
        GIVER_ITEM = "item drops from %s",
        TARGETS_AT = "targets at %s",
        YD = "%d yd",
        SEC = "~%d s",
        MIN = "~%d min",
        OTHER_ZONE = "%s, %s",
        V_GREY = "grey — little XP",
        V_ELITE = "elite targets — group up",
        V_FAR = "far away",
        V_WALK = "walk %s",
        V_OK = "nearby, worth taking",
        V_ACTIVE = "already taken — routing to target",
        TT = "|cFFFFD100WhereTo:|r needed for «%s» — %s",
        TT_GIVER = "not taken, from %s",
        TT_LOCKED = "not taken, first turn in %s",
        TT_TURNIN_AT = "to %s",
        Q_GIVER = "Take: %s",
        Q_TARGET = "Target: %s",
        Q_TURNIN = "Turn in: %s",
        IN_LOG = "in log",
        INDEXING = "Building quest index... (once per session)",
        HELP = "/wt quest — which quest needs your target; /wt scan [yards] — untaken quests with targets nearby",
    },
}
QS.T = T
local function tr(k) return (isRU() and T.ru[k]) or T.en[k] or k end

local ICON = {
    ok = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t",
    warn = "|TInterface\\DialogFrame\\UI-Dialog-Icon-AlertNew:14:14|t",
    bad = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t",
    active = "|TInterface\\GossipFrame\\ActiveQuestIcon:14:14|t",
}
QS.ICON = ICON

local function cleanName(s)
    if type(s) ~= "string" then return s end
    return (s:gsub("\194\160", " "))
end

local function hasDB()
    local Q = _G.QuestDB
    return type(Q) == "table" and type(Q.objectives) == "function" and type(_G.NpcDB) == "table"
end
QS.HasDB = hasDB

--------------------------------------------------------------------------------
-- Player identity (race / class bits)
--------------------------------------------------------------------------------

local function playerBits()
    local raceBit, classBit
    local _, _, raceID = safe(UnitRace, "player")
    if type(raceID) == "number" and raceID > 0 then raceBit = 2 ^ (raceID - 1) end
    local _, _, classID = safe(UnitClass, "player")
    if type(classID) == "number" and classID > 0 then classBit = 2 ^ (classID - 1) end
    return raceBit, classBit
end

--------------------------------------------------------------------------------
-- Reverse index: npc/object -> quests (built once, warmed in the background)
--------------------------------------------------------------------------------

local function emptyIndex()
    return { byNpc = {}, byObj = {}, quests = {}, nQuests = 0, ready = false }
end
QS.index = emptyIndex()
local warm = { ids = nil, pos = 1, ticker = nil, raceBit = nil, classBit = nil }

local function addRef(map, id, entry)
    if type(id) ~= "number" then return end
    local list = map[id]
    if not list then list = {}; map[id] = list end
    list[#list + 1] = entry
end

local function indexQuest(qid)
    local Q, I = _G.QuestDB, _G.ItemDB
    local races = safe(Q.requiredRaces, qid)
    if warm.raceBit and type(races) == "number" and races > 0 and band(races, warm.raceBit) == 0 then return end
    local classes = safe(Q.requiredClasses, qid)
    if warm.classBit and type(classes) == "number" and classes > 0 and band(classes, warm.classBit) == 0 then return end
    if safe(Q.requiredSkill, qid) then return end -- profession quests: out of scope
    local ix = QS.index
    local q = { npcs = {}, objs = {} }
    local any = false
    local function npc(id, item, starts)
        if type(id) ~= "number" then return end
        q.npcs[#q.npcs + 1] = id
        addRef(ix.byNpc, id, { q = qid, item = item, starts = starts })
        any = true
    end
    local function obj(id, item, starts)
        if type(id) ~= "number" then return end
        q.objs[#q.objs + 1] = id
        addRef(ix.byObj, id, { q = qid, item = item, starts = starts })
        any = true
    end
    local o = safe(Q.objectives, qid)
    if type(o) == "table" then
        if type(o[1]) == "table" then
            for i = 1, #o[1] do local e = o[1][i]; if type(e) == "table" then npc(e[1]) end end
        end
        if type(o[5]) == "table" then
            for i = 1, #o[5] do
                local e = o[5][i]
                if type(e) == "table" then
                    if type(e[1]) == "table" then for k = 1, #e[1] do npc(e[1][k]) end end
                    if type(e[2]) == "number" then npc(e[2]) end
                end
            end
        end
        if type(o[2]) == "table" then
            for i = 1, #o[2] do local e = o[2][i]; if type(e) == "table" then obj(e[1]) end end
        end
        if type(o[3]) == "table" and I then
            for i = 1, #o[3] do
                local e = o[3][i]
                local item = type(e) == "table" and e[1]
                if type(item) == "number" then
                    local drops = safe(I.npcDrops, item)
                    if type(drops) == "table" then for k = 1, #drops do npc(drops[k], item) end end
                    local od = safe(I.objectDrops, item)
                    if type(od) == "table" then for k = 1, #od do obj(od[k], item) end end
                end
            end
        end
    end
    -- quests started by an item that drops from a mob ("this mob starts a quest")
    local sb = safe(Q.startedBy, qid)
    if type(sb) == "table" and type(sb[3]) == "table" and I then
        for i = 1, #sb[3] do
            local item = sb[3][i]
            local drops = safe(I.npcDrops, item)
            if type(drops) == "table" then for k = 1, #drops do npc(drops[k], item, true) end end
            local od = safe(I.objectDrops, item)
            if type(od) == "table" then for k = 1, #od do obj(od[k], item, true) end end
        end
    end
    if any then
        ix.quests[qid] = q
        ix.nQuests = ix.nQuests + 1
    end
end

--- Process up to `budget` quest ids; returns true when the index is ready.
function QS.WarmStep(budget)
    local ix = QS.index
    if ix.ready then return true end
    if not hasDB() then ix.ready = true; return true end
    if not warm.ids then
        warm.raceBit, warm.classBit = playerBits()
        local ok, ids = pcall(_G.QuestDB.GetAllIds)
        warm.ids = (ok and type(ids) == "table") and ids or {}
        warm.pos = 1
    end
    local ids = warm.ids
    local stop = math.min(#ids, warm.pos + (budget or QS.BATCH) - 1)
    for i = warm.pos, stop do pcall(indexQuest, ids[i]) end
    warm.pos = stop + 1
    if warm.pos > #ids then ix.ready = true end
    return ix.ready
end

function QS.EnsureIndex()
    local guard = 0
    while not QS.index.ready and guard < 100000 do
        QS.WarmStep(5000)
        guard = guard + 1
    end
end

function QS.StartWarmer()
    if warm.ticker or QS.index.ready then return end
    if C_Timer and C_Timer.NewTicker then
        warm.ticker = C_Timer.NewTicker(QS.TICK, function()
            if QS.WarmStep(QS.BATCH) and warm.ticker then
                if warm.ticker.Cancel then warm.ticker:Cancel() end
                warm.ticker = nil
            end
        end)
    end
end

function QS.ResetIndex()
    if warm.ticker and warm.ticker.Cancel then warm.ticker:Cancel() end
    QS.index = emptyIndex()
    warm = { ids = nil, pos = 1, ticker = nil }
end

--------------------------------------------------------------------------------
-- Quest status (dynamic)
--------------------------------------------------------------------------------

local function completedSet()
    local CQ = C_QuestLog
    if CQ and type(CQ.IsQuestFlaggedCompleted) == "function" then
        return setmetatable({}, { __index = function(t, q)
            local v = safe(CQ.IsQuestFlaggedCompleted, q) and true or false
            rawset(t, q, v)
            return v
        end })
    end
    local set = {}
    if type(GetQuestsCompleted) == "function" then
        local ok, res = pcall(GetQuestsCompleted)
        if ok and type(res) == "table" then for q, v in pairs(res) do if v then set[q] = true end end end
    end
    return set
end

--- Build a per-call status context (completed + active sets, level).
function QS.NewContext()
    local E = WT.Engine
    local ctx = E and E.Context and E.Context() or {}
    ctx.completed = completedSet()
    ctx.active = {}
    local SF = WT.ServiceFinder
    local list = SF and SF.GetActiveQuests and SF.GetActiveQuests() or {}
    for i = 1, #list do ctx.active[list[i].questID] = list[i] end
    ctx.level = ctx.level or (E and E.Level and E.Level()) or 1
    return ctx
end

local function questName(qid)
    return cleanName(safe(_G.QuestDB.name, qid)) or ("#" .. tostring(qid))
end
QS.QuestName = questName

local function greenRange(level)
    if level <= 5 then return 5 end
    if level <= 39 then return 5 + math.floor(level / 10) end
    return 1 + math.floor(level / 5)
end

--- Quest difficulty colour for the player level ("grey"|"green"|"yellow"|"orange"|"red").
function QS.Difficulty(qlvl, plvl)
    if type(qlvl) ~= "number" or qlvl <= 0 then return "yellow" end
    local d = qlvl - plvl
    if d >= 5 then return "red" end
    if d >= 3 then return "orange" end
    if d >= -2 then return "yellow" end
    if -d <= greenRange(plvl) then return "green" end
    return "grey"
end

local DIFF_COLOR = { grey = "FF9D9D9D", green = "FF40C040", yellow = "FFFFFF00", orange = "FFFF8040", red = "FFFF1A1A" }

--- status, detail. status: "done"|"active"|"level"|"locked"|"excluded"|"nostarter"|"available"
function QS.Status(qid, ctx)
    local Q = _G.QuestDB
    if ctx.completed[qid] then return "done" end
    if ctx.active[qid] then return "active" end
    local req = safe(Q.requiredLevel, qid)
    if type(req) == "number" and req > (ctx.level or 1) then return "level", req end
    local missing = {}
    local grp = safe(Q.preQuestGroup, qid)
    if type(grp) == "table" then
        for i = 1, #grp do if not ctx.completed[grp[i]] then missing[#missing + 1] = grp[i] end end
    end
    local single = safe(Q.preQuestSingle, qid)
    if type(single) == "table" and #single > 0 then
        local okAny = false
        for i = 1, #single do if ctx.completed[single[i]] then okAny = true; break end end
        if not okAny then missing[#missing + 1] = single[1] end
    end
    if #missing > 0 then return "locked", missing end
    local ex = safe(Q.exclusiveTo, qid)
    if type(ex) == "table" then
        for i = 1, #ex do if ctx.completed[ex[i]] or ctx.active[ex[i]] then return "excluded" end end
    end
    local sb = safe(Q.startedBy, qid)
    local hasStart = type(sb) == "table" and ((type(sb[1]) == "table" and #sb[1] > 0) or (type(sb[2]) == "table" and #sb[2] > 0) or (type(sb[3]) == "table" and #sb[3] > 0))
    if not hasStart then return "nostarter" end
    return "available"
end

local function statusText(status, detail, ctx)
    if status == "available" then return tr("ST_AVAILABLE") end
    if status == "active" then return tr("ST_ACTIVE") end
    if status == "done" then return tr("ST_DONE") end
    if status == "level" then return string.format(tr("ST_LEVEL"), detail or 0) end
    if status == "excluded" then return tr("ST_EXCL") end
    if status == "nostarter" then return tr("ST_NOSTART") end
    if status == "locked" and type(detail) == "table" then
        local parts = {}
        for i = 1, math.min(2, #detail) do
            local p = detail[i]
            local s = "«" .. questName(p) .. "»"
            if ctx and ctx.active[p] then s = s .. " (" .. tr("IN_LOG") .. ")" end
            parts[#parts + 1] = s
        end
        return string.format(tr("ST_LOCKED"), table.concat(parts, ", "))
    end
    return tostring(status)
end
QS.StatusText = statusText

--------------------------------------------------------------------------------
-- Geometry helpers
--------------------------------------------------------------------------------

local function timeText(sec)
    if not sec or sec == math.huge then return nil end
    if sec < 60 then return string.format(tr("SEC"), math.max(5, math.floor(sec / 5 + 0.5) * 5)) end
    return string.format(tr("MIN"), math.floor(sec / 60 + 0.5))
end
QS.TimeText = timeText

--- Distance for display: metres / km in Russian, yards in English. Input is always yards.
function QS.DistText(yards)
    yards = tonumber(yards) or 0
    if not isRU() then return string.format("%d yd", math.floor(yards + 0.5)) end
    local m = yards * QS.YARD_M
    if m >= 1000 then return (string.format("%.1f км", m / 1000):gsub("%.", ",")) end
    if m >= 100 then return string.format("%d м", math.floor(m / 10 + 0.5) * 10) end
    return string.format("%d м", math.floor(m + 0.5))
end

--- Radius typed by the player (/kuda анализ N): metres in Russian, yards in English. Returns yards.
function QS.RadiusFromInput(n)
    n = tonumber(n)
    if not n or n <= 0 then return QS.DEFAULT_RADIUS end
    if isRU() then return n / QS.YARD_M end
    return n
end

--- Nearest spawn of an npc/object on the player's zone map (yards) or nil.
local function nearestSpawn(spawns, pMap, pos, cache, key)
    if cache and cache[key] ~= nil then return cache[key] or nil end
    local SF, TG = WT.ServiceFinder, WT.TravelGraph
    local best, bx, by
    if type(spawns) == "table" then
        for areaId, list in pairs(spawns) do
            local m = SF.AreaToUiMap(areaId)
            local rm = m and (TG.ResolveMap(m) or m)
            if rm == pMap and type(list) == "table" then
                for i = 1, #list do
                    local pt = list[i]
                    if type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number" and pt[1] >= 0 then
                        local d = TG.Yards(rm, pos.x, pos.y, pt[1], pt[2])
                        if d and (not best or d < best) then best, bx, by = d, pt[1], pt[2] end
                    end
                end
            end
        end
    end
    local res = best and { yards = best, mapID = pMap, x = bx, y = by } or nil
    if cache then cache[key] = res or false end
    return res
end

local function playerMap(ctx)
    local pos = ctx.pos
    if not pos or not pos.mapID or not pos.x then return nil end
    return WT.TravelGraph.ResolveMap(pos.mapID) or pos.mapID
end

--- Nearest target spawn of a quest around the player: {yards, mapID, x, y, npcId|objId, label}
function QS.NearestTarget(qid, ctx, cache)
    local q = QS.index.quests[qid]
    local pMap = playerMap(ctx)
    if not q or not pMap then return nil end
    local best
    for i = 1, #q.npcs do
        local id = q.npcs[i]
        local r = nearestSpawn(safe(_G.NpcDB.spawns, id), pMap, ctx.pos, cache, "n" .. id)
        if r and (not best or r.yards < best.yards) then
            best = { yards = r.yards, mapID = r.mapID, x = r.x, y = r.y, npcId = id }
        end
    end
    local O = _G.ObjectDB
    if O and O.spawns then
        for i = 1, #q.objs do
            local id = q.objs[i]
            local r = nearestSpawn(safe(O.spawns, id), pMap, ctx.pos, cache, "o" .. id)
            if r and (not best or r.yards < best.yards) then
                best = { yards = r.yards, mapID = r.mapID, x = r.x, y = r.y, objId = id }
            end
        end
    end
    if best then
        best.label = cleanName(best.npcId and safe(_G.NpcDB.name, best.npcId) or (best.objId and safe(O.name, best.objId))) or "?"
    end
    return best
end

local function anyElite(qid)
    local q = QS.index.quests[qid]
    local N = _G.NpcDB
    if not q or not N or type(N.rank) ~= "function" then return false end
    for i = 1, #q.npcs do
        local r = safe(N.rank, q.npcs[i])
        if r == 1 or r == 2 or r == 3 then return true end
    end
    return false
end

--- Best quest-giver point (ranked by travel cost), plus whether the quest starts from a dropped item.
function QS.Giver(qid, ctx)
    local Q, SF = _G.QuestDB, WT.ServiceFinder
    local sb = safe(Q.startedBy, qid)
    local pts = {}
    local itemStart
    if type(sb) == "table" then
        if type(sb[1]) == "table" then
            for i = 1, #sb[1] do
                local id = sb[1][i]
                local fr = safe(_G.NpcDB.friendlyToFaction, id)
                if not ctx.faction or not fr or SF.FriendlyOk(fr, ctx.faction) then SF.NpcPoints(id, pts, { giver = true }) end
            end
        end
        if type(sb[2]) == "table" then for i = 1, #sb[2] do SF.ObjectPoints(sb[2][i], pts, { giver = true }) end end
        if #pts == 0 and type(sb[3]) == "table" and sb[3][1] then
            itemStart = sb[3][1]
            local I = _G.ItemDB
            local drops = I and safe(I.npcDrops, itemStart)
            if type(drops) == "table" then for k = 1, math.min(#drops, 6) do SF.NpcPoints(drops[k], pts, { giver = true, itemStart = itemStart }) end end
        end
    end
    if #pts == 0 then return nil, itemStart end
    SF.RankPoints(pts, ctx)
    return pts[1], itemStart
end

local function finisher(qid, ctx)
    local Q, SF = _G.QuestDB, WT.ServiceFinder
    local fb = safe(Q.finishedBy, qid)
    local pts = {}
    if type(fb) == "table" then
        if type(fb[1]) == "table" then for i = 1, #fb[1] do SF.NpcPoints(fb[1][i], pts, { turnin = true }) end end
        if type(fb[2]) == "table" then for i = 1, #fb[2] do SF.ObjectPoints(fb[2][i], pts, { turnin = true }) end end
    end
    if #pts == 0 then return nil end
    SF.RankPoints(pts, ctx)
    return pts[1]
end

local function placeText(p, ctx)
    if not p then return nil end
    local parts = {}
    local TG = WT.TravelGraph
    if p.sameMap and p.yards then
        parts[#parts + 1] = QS.DistText(p.yards)
    else
        parts[#parts + 1] = TG.ZoneName(p.zoneMap or p.mapID) or "?"
    end
    local t = timeText(p.cost)
    if t then parts[#parts + 1] = t end
    return table.concat(parts, ", ")
end

--------------------------------------------------------------------------------
-- Verdict & rows
--------------------------------------------------------------------------------

--- Build a display row for a quest. `near` is an optional nearest-target spawn.
function QS.BuildRow(qid, ctx, near, how)
    local Q = _G.QuestDB
    local status, detail = QS.Status(qid, ctx)
    local qlvl = safe(Q.questLevel, qid)
    local diff = QS.Difficulty(qlvl, ctx.level or 1)
    local row = { questID = qid, title = questName(qid), qlvl = qlvl, diff = diff, status = status, detail = detail, near = near, how = how }
    local giver, itemStart
    if status ~= "done" and status ~= "active" then giver, itemStart = QS.Giver(qid, ctx) end
    row.giver, row.itemStart = giver, itemStart
    row.elite = anyElite(qid)

    local verdict, reason
    if status == "active" then
        verdict, reason = "active", tr("V_ACTIVE")
    elseif status ~= "available" then
        verdict, reason = "bad", statusText(status, detail, ctx)
    elseif not giver then
        verdict, reason = "bad", tr("ST_NOSTART")
    elseif diff == "grey" then
        verdict, reason = "warn", tr("V_GREY")
    elseif row.elite then
        verdict, reason = "warn", tr("V_ELITE")
    else
        local cost = giver.cost or math.huge
        if itemStart and near then cost = (near.yards or 0) / QS.RUN_SPEED end
        if cost <= 120 then verdict, reason = "ok", tr("V_OK")
        elseif cost <= 360 then verdict, reason = "warn", string.format(tr("V_WALK"), timeText(cost) or "?")
        else verdict, reason = "bad", tr("V_FAR") end
    end
    row.verdict, row.reason = verdict, reason
    row.score = ({ ok = 0, active = 1, warn = 2, bad = 3 })[verdict] or 4
    row.cost = (giver and giver.cost) or (near and near.yards and near.yards / QS.RUN_SPEED) or math.huge
    return row
end

local function howText(e)
    if not e then return nil end
    local I = _G.ItemDB
    if e.starts then return string.format(tr("STARTS"), cleanName(I and safe(I.name, e.item)) or "?") end
    if e.item then return string.format(tr("DROP"), cleanName(I and safe(I.name, e.item)) or "?") end
    return nil
end
QS.HowText = howText

--- Two display lines for a row.
function QS.RowLines(row, ctx)
    local col = DIFF_COLOR[row.diff] or DIFF_COLOR.yellow
    local lvl = row.qlvl and ("[" .. row.qlvl .. "] ") or ""
    local line1 = (ICON[row.verdict] or "") .. " |c" .. col .. lvl .. row.title .. "|r"
    local bits = {}
    if row.how then bits[#bits + 1] = row.how end
    if row.near and row.near.yards then bits[#bits + 1] = string.format(tr("TARGETS_AT"), QS.DistText(row.near.yards)) end
    if row.giver and row.status ~= "active" then
        local name = row.giver.label or "?"
        local where = placeText(row.giver, ctx)
        local g = row.itemStart and string.format(tr("GIVER_ITEM"), name) or string.format(tr("GIVER"), name)
        bits[#bits + 1] = g .. (where and (" (" .. where .. ")") or "")
    end
    bits[#bits + 1] = row.reason
    return line1, "|cFFBBBBBB" .. table.concat(bits, "; ") .. "|r"
end

--------------------------------------------------------------------------------
-- Queries
--------------------------------------------------------------------------------

local GUID_PATTERN = "^%a+%-0%-%d+%-%d+%-%d+%-(%d+)%-"

function QS.NpcIdFromGUID(guid)
    if type(guid) ~= "string" then return nil end
    if _G.issecretvalue and safe(_G.issecretvalue, guid) then return nil end
    local kind = guid:match("^(%a+)%-")
    if kind ~= "Creature" and kind ~= "Vehicle" and kind ~= "GameObject" then return nil end
    return tonumber(guid:match(GUID_PATTERN)), kind == "GameObject"
end

--- Quests that need a given npc (or object). Returns rows sorted: available/active first.
function QS.ForNpc(id, isObject, ctx)
    if not hasDB() then return nil, tr("NO_DB") end
    QS.EnsureIndex()
    ctx = ctx or QS.NewContext()
    local refs = (isObject and QS.index.byObj or QS.index.byNpc)[id] or {}
    local rows, seen = {}, {}
    local cache = {}
    for i = 1, #refs do
        local e = refs[i]
        if not seen[e.q] then
            seen[e.q] = true
            local near = QS.NearestTarget(e.q, ctx, cache)
            local row = QS.BuildRow(e.q, ctx, near, howText(e) or (isObject and tr("OBJ") or tr("KILL")))
            if row.status ~= "done" and row.status ~= "excluded" then rows[#rows + 1] = row end
        end
    end
    table.sort(rows, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        return (a.cost or math.huge) < (b.cost or math.huge)
    end)
    return rows
end

--- Untaken quests whose targets spawn within `radius` yards of the player.
function QS.Analyze(radius, ctx)
    if not hasDB() then return nil, tr("NO_DB") end
    radius = tonumber(radius) or QS.DEFAULT_RADIUS
    QS.EnsureIndex()
    ctx = ctx or QS.NewContext()
    if not playerMap(ctx) then return {}, radius end
    local Q = _G.QuestDB
    local cache, rows = {}, {}
    for qid in pairs(QS.index.quests) do
        if not ctx.completed[qid] and not ctx.active[qid] then
            local req = safe(Q.requiredLevel, qid)
            if not (type(req) == "number" and req > (ctx.level or 1) + 2) then
                local near = QS.NearestTarget(qid, ctx, cache)
                if near and near.yards <= radius then
                    local row = QS.BuildRow(qid, ctx, near)
                    if row.status ~= "done" and row.status ~= "excluded" and row.status ~= "nostarter" then
                        rows[#rows + 1] = row
                    end
                end
            end
        end
    end
    table.sort(rows, function(a, b)
        if a.score ~= b.score then return a.score < b.score end
        if (a.cost or math.huge) ~= (b.cost or math.huge) then return (a.cost or math.huge) < (b.cost or math.huge) end
        return a.questID < b.questID
    end)
    return rows, radius
end

--------------------------------------------------------------------------------
-- Actions (route / queue) — only on explicit click
--------------------------------------------------------------------------------

local function sanitize(s)
    s = tostring(s or "?"):gsub("%-%>", " "):gsub("[;#|]", " "):gsub("%d", "")
    s = s:gsub("%s+", " "):match("^%s*(.-)%s*$")
    if s == "" then s = "?" end
    return s
end

local function spot(p, label)
    return string.format("%d:%.1f,%.1f %s", p.zoneMap or p.mapID, p.x, p.y, sanitize(label))
end

--- Destination for [Маршрут]: the quest giver, or the nearest target for an active quest.
function QS.RouteTarget(row)
    if row.status == "active" then
        if row.near then return { mapID = row.near.mapID, x = row.near.x, y = row.near.y }, row.near.label end
        return nil
    end
    if row.giver then return row.giver, row.giver.label end
    return nil
end

function QS.Route(row)
    local p, label = QS.RouteTarget(row)
    if not p then return nil end
    local cmd = string.format("%d %.1f %.1f %s", p.zoneMap or p.mapID, p.x, p.y, sanitize(label))
    if WT.Slash then return WT.Slash(cmd) end
end

--- [В очередь]: giver -> nearest target -> turn-in as a one-line task chain.
function QS.QueueText(row, ctx)
    local parts = {}
    if row.status ~= "active" and row.giver then parts[#parts + 1] = spot(row.giver, string.format(tr("Q_GIVER"), row.giver.label or "")) end
    if row.near then parts[#parts + 1] = spot(row.near, string.format(tr("Q_TARGET"), row.near.label or "")) end
    local fin = finisher(row.questID, ctx or QS.NewContext())
    if fin then parts[#parts + 1] = spot(fin, string.format(tr("Q_TURNIN"), fin.label or "")) end
    if #parts == 0 then return nil end
    if #parts == 1 then return parts[1] end
    return "plan " .. table.concat(parts, " -> ")
end

function QS.Queue(row, ctx)
    local text = QS.QueueText(row, ctx)
    if text and WT.Slash then return WT.Slash(text) end
end

--------------------------------------------------------------------------------
-- Card window
--------------------------------------------------------------------------------

local ROW_H = 36

local function mkButton(parent, label, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h)
    b:SetText(label)
    if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end
    return b
end

function QS.CreateFrame()
    if QS.frame then return QS.frame end
    local f = CreateFrame("Frame", "WhereToQuestScoutFrame", UIParent)
    QS.frame = f
    f:SetSize(520, 80 + QS.MAX_ROWS * ROW_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 260, 40)
    f:SetFrameStrata("MEDIUM")
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.02, 0.09, 0.10, 0.96)
    local bar = f:CreateTexture(nil, "BORDER")
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", 0, 0)
    bar:SetHeight(2)
    bar:SetColorTexture(0.0, 0.85, 0.7, 0.9)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetJustifyH("LEFT")
    QS.titleText = title
    local hdr = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hdr:SetPoint("TOPLEFT", 12, -34)
    hdr:SetPoint("RIGHT", f, "RIGHT", -12, 0)
    hdr:SetJustifyH("LEFT")
    QS.headerText = hdr

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() f:Hide() end)

    QS.rows = {}
    for i = 1, QS.MAX_ROWS do
        local r = CreateFrame("Frame", nil, f)
        r:SetSize(496, ROW_H - 2)
        r:SetPoint("TOPLEFT", 12, -52 - (i - 1) * ROW_H)
        local t1 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t1:SetPoint("TOPLEFT", 0, -1)
        t1:SetPoint("RIGHT", r, "RIGHT", -168, 0)
        t1:SetJustifyH("LEFT")
        if t1.SetWordWrap then t1:SetWordWrap(false) end
        local t2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        t2:SetPoint("TOPLEFT", 0, -17)
        t2:SetPoint("RIGHT", r, "RIGHT", -168, 0)
        t2:SetJustifyH("LEFT")
        if t2.SetWordWrap then t2:SetWordWrap(false) end
        local route = mkButton(r, tr("ROUTE"), 78, 20)
        route:SetPoint("TOPRIGHT", r, "TOPRIGHT", -84, -6)
        local queue = mkButton(r, tr("QUEUE"), 82, 20)
        queue:SetPoint("TOPRIGHT", r, "TOPRIGHT", 0, -6)
        route:SetScript("OnClick", function() if r.row then QS.Route(r.row); f:Hide() end end)
        queue:SetScript("OnClick", function() if r.row then QS.Queue(r.row); f:Hide() end end)
        r.t1, r.t2, r.route, r.queue = t1, t2, route, queue
        r:Hide()
        QS.rows[i] = r
    end

    local closeBtn = mkButton(f, tr("CLOSE"), 90, 22)
    closeBtn:SetPoint("BOTTOMRIGHT", -12, 10)
    closeBtn:SetScript("OnClick", function() f:Hide() end)
    QS.closeBtn = closeBtn
    f:Hide()
    return f
end

--- Render rows into the card. `message` is shown instead when there is nothing to list.
function QS.Render(title, header, rows, ctx)
    local f = QS.CreateFrame()
    QS.titleText:SetText("|cFF00FFAA" .. title .. "|r")
    QS.headerText:SetText(header or "")
    QS.lastRows = rows or {}
    local n = math.min(#QS.lastRows, QS.MAX_ROWS)
    for i = 1, QS.MAX_ROWS do
        local r = QS.rows[i]
        local row = QS.lastRows[i]
        if i <= n and row then
            local l1, l2 = QS.RowLines(row, ctx)
            r.t1:SetText(l1)
            r.t2:SetText(l2)
            r.row = row
            local canRoute = QS.RouteTarget(row) ~= nil
            if canRoute then r.route:Show() else r.route:Hide() end
            if canRoute or row.near then r.queue:Show() else r.queue:Hide() end
            r:Show()
        else
            r.row = nil
            r:Hide()
        end
    end
    f:SetHeight(86 + math.max(1, n) * ROW_H)
    f:Show()
    return f
end

local function say(text) if WT.Print then WT.Print(text) end end

--- /kuda квест: quests for the current target.
function QS.ShowForTarget(unit)
    unit = unit or "target"
    if not hasDB() then say(tr("NO_DB")); return nil end
    local exists = safe(UnitExists, unit)
    local guid = exists and safe(UnitGUID, unit)
    local id, isObject = QS.NpcIdFromGUID(guid)
    if not id then say(tr("NO_TARGET")); return nil end
    if not QS.index.ready then say(tr("INDEXING")) end
    local ctx = QS.NewContext()
    local rows = QS.ForNpc(id, isObject, ctx) or {}
    local name = cleanName(safe(UnitName, unit)) or cleanName(isObject and _G.ObjectDB and safe(_G.ObjectDB.name, id)) or cleanName(safe(_G.NpcDB.name, id)) or ("#" .. id)
    if #rows == 0 then
        say(string.format(tr("NOT_NEEDED"), name))
        if QS.frame then QS.frame:Hide() end
        return rows
    end
    QS.Render(tr("TITLE_TARGET"), string.format(tr("HDR_TARGET"), name), rows, ctx)
    return rows
end

--- /kuda анализ [N]: untaken quests with targets around the player.
function QS.ShowAnalyze(radius)
    if not hasDB() then say(tr("NO_DB")); return nil end
    if not QS.index.ready then say(tr("INDEXING")) end
    local ctx = QS.NewContext()
    local rows, r = QS.Analyze(QS.RadiusFromInput(radius), ctx)
    rows = rows or {}
    r = r or QS.DEFAULT_RADIUS
    if #rows == 0 then
        say(string.format(tr("NONE_AROUND"), QS.DistText(r)))
        if QS.frame then QS.frame:Hide() end
        return rows
    end
    QS.Render(tr("TITLE_AREA"), string.format(tr("HDR_AREA"), QS.DistText(r)), rows, ctx)
    return rows
end

--------------------------------------------------------------------------------
-- Tooltip hint (one line, out of combat only)
--------------------------------------------------------------------------------

--- Text of the hint for an npc id, or nil when the mob is irrelevant / already covered.
function QS.TooltipHint(id, ctx)
    if not id or not QS.index.ready then return nil end
    local refs = QS.index.byNpc[id]
    if not refs then return nil end
    ctx = ctx or QS.NewContext()
    for i = 1, #refs do
        local e = refs[i]
        local status, detail = QS.Status(e.q, ctx)
        if status == "available" then
            local giver = QS.Giver(e.q, ctx)
            local where = giver and (giver.label or "?") or "?"
            local dist = giver and placeText(giver, ctx)
            if dist then where = where .. " (" .. dist .. ")" end
            return string.format(tr("TT"), questName(e.q), string.format(tr("TT_GIVER"), where))
        elseif status == "locked" and type(detail) == "table" then
            for k = 1, #detail do
                if ctx.active[detail[k]] then
                    local what = "«" .. questName(detail[k]) .. "»"
                    local fin = finisher(detail[k], ctx)
                    if fin then
                        local dist = placeText(fin, ctx)
                        what = what .. " " .. string.format(tr("TT_TURNIN_AT"), fin.label or "?") .. (dist and (" (" .. dist .. ")") or "")
                    end
                    return string.format(tr("TT"), questName(e.q), string.format(tr("TT_LOCKED"), what))
                end
            end
        end
    end
    return nil
end

local hintCache = { id = nil, at = 0, text = nil }

local function isSecret(v)
    local f = _G.issecretvalue
    return f and safe(f, v) and true or false
end

local function publicTable(v)
    if isSecret(v) then return false end
    local f = _G.issecrettable
    return type(v) == "table" and not (f and safe(f, v))
end

--- Unit tooltip post-call. Like Questie on Forever: never inside instances, never in combat, and read the GUID
--- from the public tooltip data (calling GameTooltip:GetUnit() there could test a secret value in our context).
local function onUnitTooltip(tt, data)
    if not tt or tt ~= _G.GameTooltip then return end
    if safe(InCombatLockdown) then return end
    if safe(IsInInstance) then return end
    local guid
    if data ~= nil then
        if not publicTable(data) or isSecret(data.guid) then return end
        guid = data.guid
    elseif QS.legacyTooltip or not _G.TooltipDataProcessor then
        if not tt.GetUnit then return end
        local _, unit = safe(tt.GetUnit, tt)
        if not unit then return end
        guid = safe(UnitGUID, unit)
    end
    if isSecret(guid) then return end
    local id, isObject = QS.NpcIdFromGUID(guid)
    if not id or isObject then return end
    local now = (GetTime and GetTime()) or 0
    local text
    if hintCache.id == id and now - hintCache.at < 5 then
        text = hintCache.text
    else
        local ok, t = pcall(QS.TooltipHint, id)
        text = ok and t or nil
        hintCache.id, hintCache.at, hintCache.text = id, now, text
    end
    if text and tt.AddLine then
        tt:AddLine(text, 1, 1, 1, true)
        if QS.legacyTooltip and tt.Show then tt:Show() end
    end
end
QS.OnUnitTooltip = onUnitTooltip

function QS.HookTooltip()
    if QS.hooked then return end
    QS.hooked = true
    local TDP = _G.TooltipDataProcessor
    local E = _G.Enum
    if TDP and type(TDP.AddTooltipPostCall) == "function" and E and E.TooltipDataType and E.TooltipDataType.Unit then
        pcall(TDP.AddTooltipPostCall, E.TooltipDataType.Unit, function(tt, data) pcall(onUnitTooltip, tt, data) end)
    elseif _G.GameTooltip and _G.GameTooltip.HookScript then
        QS.legacyTooltip = true
        pcall(_G.GameTooltip.HookScript, _G.GameTooltip, "OnTooltipSetUnit", function(tt) pcall(onUnitTooltip, tt) end)
    end
end

--- Called once on PLAYER_LOGIN.
function QS.Init()
    QS.HookTooltip()
    if C_Timer and C_Timer.After then
        C_Timer.After(8, function() QS.StartWarmer() end)
    else
        QS.StartWarmer()
    end
end

return QS
