-- ServiceFinder.lua — WhereTo v1.1.0
-- Живой поиск ближайших сервисов (починка, полётка, таверна, банк, аукцион, тренеры,
-- конюшни, почта), NPC по имени и целей активных квестов через QuestieDB
-- (_G.NpcDB/_G.ObjectDB/_G.QuestDB/_G.ItemDB/_G.LibQuestieDB) + QuestieLoader ZoneDB + C_QuestLog.
-- Все обращения к чужим аддонам защищены pcall. Индекс прогревается фоном (C_Timer ticker).

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local SF = {}
WT.ServiceFinder = SF
ns.ServiceFinder = SF

local band = (bit and bit.band) or function(a, b)
    -- pure-Lua fallback (never used in WoW, which always has `bit`)
    local r, m = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + m end
        a, b, m = math.floor(a / 2), math.floor(b / 2), m * 2
    end
    return r
end

local DEFAULT_FLAGS = {
    VENDOR = 4, FLIGHT_MASTER = 8, TRAINER = 16, SPIRIT_HEALER = 32, INNKEEPER = 128, BANKER = 256,
    BATTLEMASTER = 2048, AUCTIONEER = 4096, STABLEMASTER = 8192, REPAIR = 16384,
}

SF.BATCH = 120          -- ids per warm tick (gentle on frame times, <0.4ms/tick)
SF.TICK = 0.05          -- seconds between warm ticks

--------------------------------------------------------------------------------
-- DB handles
--------------------------------------------------------------------------------

local function safe(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c = pcall(fn, ...)
    if ok then return a, b, c end
    return nil
end
SF.safe = safe

local cachedRawFlags, cachedMergedFlags

function SF.Flags()
    local L = _G.LibQuestieDB
    local f = L and L.Enum and L.Enum.npcFlags
    if type(f) == "table" and f.REPAIR then
        if f ~= cachedRawFlags or not cachedMergedFlags then
            local merged = {}
            for k, v in pairs(DEFAULT_FLAGS) do merged[k] = v end
            for k, v in pairs(f) do merged[k] = v end
            cachedRawFlags, cachedMergedFlags = f, merged
        end
        return cachedMergedFlags
    end
    return DEFAULT_FLAGS
end

function SF.HasDB()
    return type(_G.NpcDB) == "table" and type(_G.NpcDB.name) == "function"
end

local zoneDB
local function getZoneDB()
    if zoneDB ~= nil then return zoneDB or nil end
    zoneDB = false
    local QL = _G.QuestieLoader
    if QL and QL.ImportModule then
        local ok, z = pcall(QL.ImportModule, QL, "ZoneDB")
        if ok and type(z) == "table" then zoneDB = z end
    end
    return zoneDB or nil
end
function SF.ResetZoneDB() zoneDB = nil end

local areaCache = {}
--- QuestieDB areaId -> uiMapId (ZoneDB first, built-in table fallback).
function SF.AreaToUiMap(areaId)
    if not areaId then return nil end
    local c = areaCache[areaId]
    if c ~= nil then return c or nil end
    local TG = WT.TravelGraph
    local res = TG and TG.AREA_TO_UIMAP[areaId]
    if not res then
        local z = getZoneDB()
        if z and z.GetUiMapIdByAreaId then
            local ok, id = pcall(z.GetUiMapIdByAreaId, z, areaId)
            if ok and type(id) == "number" and id > 0 then res = id end
        end
    end
    areaCache[areaId] = res or false
    return res
end

--- Convert a QuestieDB spawn table {[areaId]={{x,y},...}} into {{mapID,x,y},...}.
function SF.SpawnsToPoints(spawns, out, label, extra)
    out = out or {}
    if type(spawns) ~= "table" then return out end
    for areaId, list in pairs(spawns) do
        local mapID = SF.AreaToUiMap(areaId)
        if mapID and type(list) == "table" then
            for i = 1, #list do
                local pt = list[i]
                if type(pt) == "table" and type(pt[1]) == "number" and type(pt[2]) == "number" and pt[1] >= 0 and pt[2] >= 0 then
                    local p = { mapID = mapID, x = pt[1], y = pt[2], label = label }
                    if extra then for k, v in pairs(extra) do p[k] = v end end
                    out[#out + 1] = p
                end
            end
        end
    end
    return out
end

local function cleanDisplay(s)
    if type(s) ~= "string" then return s end
    return (s:gsub("\194\160", " "):gsub("\226\128\175", " "))
end

--- NPC spawn points. Layer 3 (WhereToDB.userOverrides["npc:<id>"].exact) replaces QuestieDB spawns so
--- distance ranking uses the user-corrected point; OverridesDB fills NPCs QuestieDB has no spawns for.
function SF.NpcPoints(id, out, extra)
    if not SF.HasDB() then return out or {} end
    out = out or {}
    local name = cleanDisplay(safe(_G.NpcDB.name, id))
    local e = { npcId = id, kind = "npc" }
    if extra then for k, v in pairs(extra) do e[k] = v end end
    local OD = WT.OverridesDB
    local uo = OD and OD.UserOverrides and OD.UserOverrides()
    local ov = uo and uo["npc:" .. tostring(id)]
    local ex = type(ov) == "table" and ov.exact
    local exact = type(ex) == "table" and tonumber(ex.mapID) and tonumber(ex.x) and tonumber(ex.y)
    local before = #out
    SF.SpawnsToPoints(safe(_G.NpcDB.spawns, id), out, name, e)
    if exact then
        -- keep the database spot as the target identity (dbMapID/dbX/dbY) so Reset restores it
        local db1 = out[before + 1]
        for i = #out, before + 1, -1 do out[i] = nil end
        local p = { mapID = tonumber(ex.mapID), x = tonumber(ex.x), y = tonumber(ex.y), label = name, userExact = true }
        if not db1 and OD and OD.GetNpc then db1 = OD.GetNpc(id) end
        if db1 and db1.mapID and db1.x and db1.y then p.dbMapID, p.dbX, p.dbY = db1.mapID, db1.x, db1.y end
        for k, v in pairs(e) do p[k] = v end
        out[#out + 1] = p
        return out
    end
    if #out == before and OD and OD.GetNpc then
        local nv = OD.GetNpc(id)
        if nv and nv.mapID and type(nv.x) == "number" and type(nv.y) == "number" then
            local label = name or ((WT.isRU ~= false) and (nv.name_ru or nv.name_en) or (nv.name_en or nv.name_ru))
            local p = { mapID = nv.mapID, x = nv.x, y = nv.y, label = label, fromOverridesDB = true }
            for k, v in pairs(e) do p[k] = v end
            out[#out + 1] = p
        end
    end
    return out
end

function SF.ObjectPoints(id, out, extra)
    local O = _G.ObjectDB
    if not (O and O.spawns) then return out or {} end
    local name = cleanDisplay(safe(O.name, id))
    local e = { objectId = id, kind = "object" }
    if extra then for k, v in pairs(extra) do e[k] = v end end
    return SF.SpawnsToPoints(safe(O.spawns, id), out, name, e)
end

--------------------------------------------------------------------------------
-- Index (compact entries, warmed in the background)
--------------------------------------------------------------------------------

-- names: parallel arrays (ids / folded normalized names) — compact, no per-NPC table
local function emptyIndex()
    return { services = {}, nameIds = {}, nameNorms = {}, objIds = {}, objNorms = {}, mailboxes = {}, prep = {}, npcDone = false, objDone = false }
end
SF.index = emptyIndex()
local warm = { npcIds = nil, npcPos = 1, objIds = nil, objPos = 1, ticker = nil }

local SERVICE_MASK_KEYS = { "REPAIR", "FLIGHT_MASTER", "INNKEEPER", "BANKER", "AUCTIONEER", "STABLEMASTER", "BATTLEMASTER", "TRAINER", "SPIRIT_HEALER" }

local function serviceMask()
    local F = SF.Flags()
    local m = 0
    for i = 1, #SERVICE_MASK_KEYS do
        local v = F[SERVICE_MASK_KEYS[i]]
        if v and band(m, v) == 0 then m = m + v end
    end
    return m
end

local MAILBOX_NAMES = { ["почтовый ящик"] = true, ["mailbox"] = true }

local function indexNpc(id, mask, TS)
    local N = _G.NpcDB
    local name = safe(N.name, id)
    if type(name) ~= "string" then return end
    local norm = TS.Fold(TS.Normalize(name))
    local ix = SF.index
    ix.nameIds[#ix.nameIds + 1] = id
    ix.nameNorms[#ix.nameNorms + 1] = norm
    local flags = safe(N.npcFlags, id) or 0
    if type(flags) == "number" and band(flags, mask) ~= 0 then
        local sub = cleanDisplay(safe(N.subName, id))
        SF.index.services[#SF.index.services + 1] = {
            id = id, n = norm, s = TS.Fold(TS.Normalize(sub or "")), f = flags,
            fr = safe(N.friendlyToFaction, id), name = cleanDisplay(name), sub = sub,
        }
    end
end

local function indexObject(id, TS)
    local O = _G.ObjectDB
    local name = safe(O.name, id)
    if type(name) ~= "string" then return end
    local norm = TS.Fold(TS.Normalize(name))
    if MAILBOX_NAMES[norm] or MAILBOX_NAMES[TS.Normalize(name)] or norm == TS.Fold("почтовый ящик") then SF.index.mailboxes[#SF.index.mailboxes + 1] = id end
    SF.index.objIds[#SF.index.objIds + 1] = id
    SF.index.objNorms[#SF.index.objNorms + 1] = norm
end

local function getIds(entity)
    if not (entity and entity.GetAllIds) then return {} end
    local ok, ids = pcall(entity.GetAllIds)
    if ok and type(ids) == "table" then return ids end
    return {}
end

--- Process up to `budget` ids; returns true when the whole index is ready.
function SF.WarmStep(budget)
    local TS = WT.TextSearch
    budget = budget or SF.BATCH
    if not SF.HasDB() then
        SF.index.npcDone, SF.index.objDone = true, true
        return true
    end
    local mask = serviceMask()
    if not SF.index.npcDone then
        warm.npcIds = warm.npcIds or getIds(_G.NpcDB)
        local ids = warm.npcIds
        local stop = math.min(#ids, warm.npcPos + budget - 1)
        for i = warm.npcPos, stop do
            pcall(indexNpc, ids[i], mask, TS)
        end
        warm.npcPos = stop + 1
        if warm.npcPos > #ids then SF.index.npcDone = true end
        return false
    end
    if not SF.index.objDone then
        if not (_G.ObjectDB and _G.ObjectDB.name) then SF.index.objDone = true; return true end
        warm.objIds = warm.objIds or getIds(_G.ObjectDB)
        local ids = warm.objIds
        local stop = math.min(#ids, warm.objPos + budget - 1)
        for i = warm.objPos, stop do
            pcall(indexObject, ids[i], TS)
        end
        warm.objPos = stop + 1
        if warm.objPos > #ids then SF.index.objDone = true end
    end
    return SF.index.npcDone and SF.index.objDone
end

function SF.IsReady() return SF.index.npcDone and SF.index.objDone end

--- Synchronously finish the index (used when a query arrives before warming is done).
function SF.EnsureIndex()
    local guard = 0
    while not SF.IsReady() and guard < 100000 do
        SF.WarmStep(5000)
        guard = guard + 1
    end
end

function SF.StartWarmer()
    if warm.ticker or SF.IsReady() then return end
    if C_Timer and C_Timer.NewTicker then
        warm.ticker = C_Timer.NewTicker(SF.TICK, function()
            local done = SF.WarmStep(SF.BATCH)
            if done and warm.ticker then
                if warm.ticker.Cancel then warm.ticker:Cancel() end
                warm.ticker = nil
            end
        end)
    end
end

function SF.ResetIndex()
    if warm.ticker and warm.ticker.Cancel then warm.ticker:Cancel() end
    SF.index = emptyIndex()
    warm = { npcIds = nil, npcPos = 1, objIds = nil, objPos = 1, ticker = nil }
    areaCache = {}
    zoneDB = nil
end

--------------------------------------------------------------------------------
-- Distance & ranking
--------------------------------------------------------------------------------

--- Same-map yards using C_Map world positions when available.
function SF.SameMapYards(mapID, x1, y1, x2, y2)
    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, c1, p1 = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x1 / 100, y1 / 100))
        local ok2, c2, p2 = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x2 / 100, y2 / 100))
        if ok and ok2 and c1 and c1 == c2 and p1 and p2 and p1.GetXY and p2.GetXY then
            local ax, ay = p1:GetXY()
            local bx, by = p2:GetXY()
            if ax and bx and not (ax == 0 and ay == 0 and bx == 0 and by == 0 and (x1 ~= x2 or y1 ~= y2)) then
                local dx, dy = ax - bx, ay - by
                return math.sqrt(dx * dx + dy * dy)
            end
        end
    end
    return WT.TravelGraph.Yards(mapID, x1, y1, x2, y2)
end

--- Rank points relative to the player. Same-map points first (by yards), then by route cost.
---@param points table list of {mapID,x,y,label,...}
---@param ctx table {pos={mapID,x,y}, planner=TG planner}
function SF.RankPoints(points, ctx)
    local TG = WT.TravelGraph
    local pos = ctx.pos
    local pMap = pos and (TG.ResolveMap(pos.mapID) or pos.mapID)
    for i = 1, #points do
        local p = points[i]
        local pm = TG.ResolveMap(p.mapID) or p.mapID
        p.zoneMap = pm
        if pos and pm == pMap and pos.x then
            p.sameMap = true
            p.yards = SF.SameMapYards(pm, pos.x, pos.y, p.x, p.y)
            p.cost = p.yards / 7
        else
            p.sameMap = false
            if ctx.planner then
                p.cost = ctx.planner:CostTo(pm, p.x, p.y)
            else
                p.cost = math.huge
            end
        end
    end
    table.sort(points, function(a, b)
        if a.sameMap ~= b.sameMap then return a.sameMap end
        if a.cost ~= b.cost then return a.cost < b.cost end
        return (a.label or "") < (b.label or "")
    end)
    return points
end

--------------------------------------------------------------------------------
-- Service categories
--------------------------------------------------------------------------------

local function friendlyOk(fr, faction)
    if faction == "Alliance" then return fr == "A" or fr == "AH" end
    if faction == "Horde" then return fr == "H" or fr == "AH" end
    return fr == "A" or fr == "H" or fr == "AH"
end
SF.FriendlyOk = friendlyOk

local function hasWordPrefix(norm, stem)
    if norm == "" then return false end
    for w in string.gmatch(norm, "%S+") do
        if w == stem or (#w > #stem and string.sub(w, 1, #stem) == stem) then return true end
    end
    return false
end

local WEAPON_STEMS = { "оружи", "оружеин", "оружей", "weapon" }
local function anyProfSub(s)
    local TS = WT.TextSearch
    for p = 1, #TS.PROF_WORDS do
        local subs = TS.PROF_WORDS[p].sub
        for k = 1, #subs do
            if string.find(s, TS.Fold(subs[k]), 1, true) then return true end
        end
    end
    return false
end
local function matchesClass(s, cls)
    local TS = WT.TextSearch
    local words = TS.CLASS_WORDS[cls]
    if not words then return false end
    for i = 1, #words do
        local w = TS.Fold(words[i])
        if TS.Len(w) > 3 or w == "маг" then
            if hasWordPrefix(s, w) then return true end
        end
    end
    return false
end
local function isWeapon(s)
    for i = 1, #WEAPON_STEMS do if string.find(s, WEAPON_STEMS[i], 1, true) then return true end end
    return false
end

SF.CATEGORY_KEYS = {
    repair = "CAT_REPAIR", flight = "CAT_FLIGHT", inn = "CAT_INN", bank = "CAT_BANK", auction = "CAT_AUCTION",
    stable = "CAT_STABLE", class_trainer = "CAT_CLASS_TRAINER", weapon_trainer = "CAT_WEAPON_TRAINER",
    prof_trainer = "CAT_PROF_TRAINER", mailbox = "CAT_MAILBOX", battlemaster = "CAT_BATTLEMASTER", transport = "CAT_TRANSPORT",
}
SF.CATEGORY_LABEL = setmetatable({}, {
    __index = function(_, k)
        local lk = SF.CATEGORY_KEYS[k]
        return (lk and WT.L and WT.L[lk]) or tostring(k)
    end
})

--- Filter index entries for a category.
function SF.ServiceCandidates(category, faction, extra)
    SF.EnsureIndex()
    local F = SF.Flags()
    extra = extra or {}
    local out = {}
    local list = SF.index.services
    local TS = WT.TextSearch
    for i = 1, #list do
        local e = list[i]
        if friendlyOk(e.fr, faction) then
            local ok = false
            local f = e.f
            if category == "repair" then ok = band(f, F.REPAIR) ~= 0
            elseif category == "flight" then ok = band(f, F.FLIGHT_MASTER) ~= 0
            elseif category == "inn" then ok = band(f, F.INNKEEPER) ~= 0
            elseif category == "bank" then ok = band(f, F.BANKER) ~= 0
            elseif category == "auction" then ok = band(f, F.AUCTIONEER) ~= 0
            elseif category == "stable" then ok = band(f, F.STABLEMASTER) ~= 0
            elseif category == "battlemaster" then ok = band(f, F.BATTLEMASTER) ~= 0
            elseif category == "class_trainer" then
                ok = band(f, F.TRAINER) ~= 0 and extra.class ~= nil and matchesClass(e.s, extra.class)
                    and not isWeapon(e.s)
            elseif category == "weapon_trainer" then
                ok = band(f, F.TRAINER) ~= 0 and isWeapon(e.s)
            elseif category == "prof_trainer" then
                if band(f, F.TRAINER) ~= 0 or band(f, F.VENDOR) ~= 0 then
                    if extra.prof then
                        for k = 1, #extra.prof do
                            if string.find(e.s, TS.Fold(extra.prof[k]), 1, true) then ok = true end
                        end
                        ok = ok and band(f, F.TRAINER) ~= 0
                    else
                        ok = band(f, F.TRAINER) ~= 0 and anyProfSub(e.s)
                    end
                end
            end
            if ok then out[#out + 1] = e end
        end
    end
    return out
end

--- Find nearest service points.
---@return table points sorted (each with label, sub, npcId, mapID, x, y, cost, yards, sameMap)
function SF.FindService(category, ctx, extra)
    local points = {}
    if category == "mailbox" then
        SF.EnsureIndex()
        for i = 1, #SF.index.mailboxes do
            SF.ObjectPoints(SF.index.mailboxes[i], points, { sub = "Почтовый ящик" })
        end
        if #points == 0 then
            -- every inn has a mailbox right outside
            local inns = SF.ServiceCandidates("inn", ctx.faction)
            for i = 1, #inns do
                SF.NpcPoints(inns[i].id, points, { sub = "Почта у таверны (" .. (inns[i].sub or "трактирщик") .. ")", viaInn = true })
            end
        end
    else
        local cands = SF.ServiceCandidates(category, ctx.faction, extra)
        for i = 1, #cands do
            SF.NpcPoints(cands[i].id, points, { sub = cands[i].sub })
        end
    end
    SF.RankPoints(points, ctx)
    -- one point per NPC
    local out, seen = {}, {}
    for i = 1, #points do
        local p = points[i]
        local k = (p.npcId and ("n" .. p.npcId)) or (p.objectId and ("o" .. p.objectId .. ":" .. p.mapID .. ":" .. math.floor(p.x) .. ":" .. math.floor(p.y))) or tostring(i)
        if not seen[k] then
            seen[k] = true
            out[#out + 1] = p
        end
    end
    return out
end

--------------------------------------------------------------------------------
-- NPC / object by name
--------------------------------------------------------------------------------

local function fuzzyNameMatches(tokens)
    local TS = WT.TextSearch
    local scored = {}
    -- UTF-8 safe head + tail 2-char probes (so a typo in either half of an NPC name still hits!)
    local probes = {}
    local firstChars = {}
    for t = 1, #tokens do
        local st = TS.Stem(TS.Fold(tokens[t]))
        local ch = TS.Chars(st)
        if #ch >= 3 then
            firstChars[ch[1]] = true
            local headLen = math.min(3, #ch)
            probes[#probes + 1] = table.concat(ch, "", 1, headLen)
            if #ch >= 4 then
                probes[#probes + 1] = table.concat(ch, "", #ch - 1, #ch)
                probes[#probes + 1] = table.concat(ch, "", 2, math.min(4, #ch))
            end
        end
    end
    if #probes == 0 then return {} end
    local prepCache = SF.index.prep
    local function scan(ids, norms, kind, fuzzyPass)
        for i = 1, #ids do
            local n = norms[i]
            local hit = false
            if not fuzzyPass then
                for k = 1, #probes do
                    if string.find(n, probes[k], 1, true) then hit = true; break end
                end
            else
                -- Fallback pass when probes missed (e.g. double-letter / middle-letter typos): check first UTF-8 char
                local fc = string.sub(n, 1, (string.byte(n, 1) or 0) >= 192 and 2 or 1)
                hit = firstChars[fc] == true
            end
            if hit then
                local ck = kind .. ids[i]
                local prep = prepCache[ck]
                if not prep then prep = TS.PrepareName(n); prepCache[ck] = prep end
                local s = TS.ScoreTokens(tokens, prep)
                if s >= 2.0 then scored[#scored + 1] = { id = ids[i], kind = kind, score = s, n = n } end
            end
        end
    end
    scan(SF.index.nameIds, SF.index.nameNorms, "npc", false)
    scan(SF.index.objIds, SF.index.objNorms, "object", false)
    if #scored == 0 then
        scan(SF.index.nameIds, SF.index.nameNorms, "npc", true)
        scan(SF.index.objIds, SF.index.objNorms, "object", true)
    end
    return scored
end

--- Search names. Exact mode compares the whole normalized name and only searches NPCs.
function SF.FindByName(tokens, ctx, limit, exactNpcOnly)
    SF.EnsureIndex()
    if not tokens or #tokens == 0 then return {} end
    local scored
    if exactNpcOnly then
        scored = {}
        local name = WT.TextSearch.Fold(table.concat(tokens, " "))
        local index = SF.index
        for i = 1, #index.nameIds do
            if index.nameNorms[i] == name then
                scored[#scored + 1] = { id = index.nameIds[i], kind = "npc", score = 5, n = name }
            end
        end
    else
        scored = fuzzyNameMatches(tokens)
    end
    table.sort(scored, function(a, b)
        if a.score ~= b.score then return a.score > b.score end
        if a.kind ~= b.kind then return a.kind == "npc" end
        return a.id < b.id
    end)
    local out, seenName = {}, {}
    for i = 1, #scored do
        local sc = scored[i]
        if #out >= (limit or 6) then break end
        if not seenName[sc.n] or sc.score >= 4 then
            local pts = {}
            if sc.kind == "npc" then SF.NpcPoints(sc.id, pts) else SF.ObjectPoints(sc.id, pts) end
            if #pts > 0 then
                SF.RankPoints(pts, ctx)
                local best = pts[1]
                best.score = sc.score
                if sc.kind == "npc" then
                    local fr = safe(_G.NpcDB.friendlyToFaction, sc.id)
                    best.friendly = friendlyOk(fr, ctx.faction)
                    best.sub = cleanDisplay(safe(_G.NpcDB.subName, sc.id))
                end
                best.spawnCount = #pts
                if not seenName[sc.n] then
                    seenName[sc.n] = true
                    out[#out + 1] = best
                end
            end
        end
    end
    -- Prefer friendly among equal scores
    table.sort(out, function(a, b)
        if math.abs((a.score or 0) - (b.score or 0)) > 0.01 then return (a.score or 0) > (b.score or 0) end
        if (a.friendly and true or false) ~= (b.friendly and true or false) then return a.friendly and true or false end
        if a.sameMap ~= b.sameMap then return a.sameMap end
        return (a.cost or 0) < (b.cost or 0)
    end)
    return out
end

--------------------------------------------------------------------------------
-- Active quests
--------------------------------------------------------------------------------

function SF.GetActiveQuests()
    local quests = {}
    local CQ = C_QuestLog
    if CQ and CQ.GetNumQuestLogEntries and CQ.GetInfo then
        local n = safe(CQ.GetNumQuestLogEntries) or 0
        local header = ""
        for i = 1, n do
            local info = safe(CQ.GetInfo, i)
            if info then
                if info.isHeader then
                    header = info.title or ""
                elseif info.questID and info.questID > 0 and not info.isHidden then
                    local q = info.questID
                    local done = (CQ.IsComplete and safe(CQ.IsComplete, q)) and true or false
                    quests[#quests + 1] = {
                        questID = q, title = info.title or ("Квест #" .. q), level = info.level or 0,
                        isComplete = done, header = header, logIndex = i,
                    }
                end
            end
        end
    elseif type(GetNumQuestLogEntries) == "function" and type(GetQuestLogTitle) == "function" then
        local n = safe(GetNumQuestLogEntries) or 0
        local header = ""
        for i = 1, n do
            local title, level, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            if isHeader then header = title or ""
            elseif questID then
                quests[#quests + 1] = { questID = questID, title = title, level = level or 0, isComplete = (isComplete == 1 or isComplete == true), header = header, logIndex = i }
            end
        end
    end
    return quests
end

local function objectiveName(kind, id)
    if kind == "npc" then return safe(_G.NpcDB and _G.NpcDB.name, id) end
    if kind == "object" then return safe(_G.ObjectDB and _G.ObjectDB.name, id) end
    if kind == "item" then return safe(_G.ItemDB and _G.ItemDB.name, id) end
    return nil
end

local function itemPoints(itemId, out, label)
    local I = _G.ItemDB
    if not I then return out end
    local extra = { itemId = itemId, objLabel = label }
    local drops = safe(I.npcDrops, itemId)
    if type(drops) == "table" then for i = 1, #drops do SF.NpcPoints(drops[i], out, extra) end end
    local odrops = safe(I.objectDrops, itemId)
    if type(odrops) == "table" then for i = 1, #odrops do SF.ObjectPoints(odrops[i], out, extra) end end
    local vendors = safe(I.vendors, itemId)
    if type(vendors) == "table" then for i = 1, #vendors do SF.NpcPoints(vendors[i], out, { itemId = itemId, objLabel = label, vendor = true }) end end
    return out
end

--- Collect DB objective targets in Questie order.
local function dbObjectiveTargets(questID)
    local Q = _G.QuestDB
    local targets = {}
    local o = Q and safe(Q.objectives, questID)
    if type(o) ~= "table" then return targets end
    if type(o[1]) == "table" then
        for i = 1, #o[1] do
            local e = o[1][i]
            if type(e) == "table" and e[1] then targets[#targets + 1] = { type = "monster", kind = "npc", ids = { e[1] }, text = e[2] } end
        end
    end
    if type(o[2]) == "table" then
        for i = 1, #o[2] do
            local e = o[2][i]
            if type(e) == "table" and e[1] then targets[#targets + 1] = { type = "object", kind = "object", ids = { e[1] }, text = e[2] } end
        end
    end
    if type(o[3]) == "table" then
        for i = 1, #o[3] do
            local e = o[3][i]
            if type(e) == "table" and e[1] then targets[#targets + 1] = { type = "item", kind = "item", ids = { e[1] }, text = e[2] } end
        end
    end
    if type(o[5]) == "table" then
        for i = 1, #o[5] do
            local e = o[5][i]
            if type(e) == "table" and type(e[1]) == "table" then
                local ids = {}
                for k = 1, #e[1] do ids[#ids + 1] = e[1][k] end
                if e[2] then ids[#ids + 1] = e[2] end
                targets[#targets + 1] = { type = "monster", kind = "npc", ids = ids, text = e[3] }
            end
        end
    end
    return targets
end

--- Points for a quest: turn-in NPC/object, or the nearest unfinished objective spawns.
---@return table points, string mode ("turnin"|"objective"), string|nil info
function SF.QuestPoints(questID, wantTurnIn)
    local Q = _G.QuestDB
    local points = {}
    if not Q then return points, wantTurnIn and "turnin" or "objective", "QuestieDB не загружен" end
    if wantTurnIn then
        local fb = safe(Q.finishedBy, questID)
        if type(fb) == "table" then
            if type(fb[1]) == "table" then for i = 1, #fb[1] do SF.NpcPoints(fb[1][i], points, { turnin = true }) end end
            if type(fb[2]) == "table" then for i = 1, #fb[2] do SF.ObjectPoints(fb[2][i], points, { turnin = true }) end end
        end
        return points, "turnin"
    end

    local TS = WT.TextSearch
    local live = (C_QuestLog and C_QuestLog.GetQuestObjectives) and safe(C_QuestLog.GetQuestObjectives, questID) or nil
    local targets = dbObjectiveTargets(questID)
    local wanted = {}
    if type(live) == "table" and #live > 0 then
        local usedT = {}
        local typeCounters = {}
        for i = 1, #live do
            local ob = live[i]
            local ltype = ob.type == "monster" and "monster" or (ob.type == "item" and "item" or (ob.type == "object" and "object" or ob.type))
            typeCounters[ltype] = (typeCounters[ltype] or 0) + 1
            local match
            -- 1) by name in objective text
            local ntext = TS.Fold(TS.Normalize(ob.text or ""))
            for t = 1, #targets do
                if not usedT[t] then
                    local nm = objectiveName(targets[t].kind, targets[t].ids[1])
                    local tt = targets[t].text
                    local n1 = nm and TS.Fold(TS.Normalize(nm)) or nil
                    local n2 = tt and TS.Fold(TS.Normalize(tt)) or nil
                    if (n1 and n1 ~= "" and string.find(ntext, n1, 1, true)) or (n2 and n2 ~= "" and string.find(ntext, n2, 1, true)) then
                        match = t
                        break
                    end
                end
            end
            -- 2) by order within the same type
            if not match then
                local seenOfType = 0
                for t = 1, #targets do
                    if targets[t].type == ltype then
                        seenOfType = seenOfType + 1
                        if seenOfType == typeCounters[ltype] and not usedT[t] then match = t end
                    end
                end
            end
            if match then
                usedT[match] = true
                if not ob.finished then wanted[#wanted + 1] = { target = targets[match], text = ob.text } end
            end
        end
        -- live objectives without DB targets (events/explore) are covered by triggerEnd below
    else
        for t = 1, #targets do wanted[#wanted + 1] = { target = targets[t], text = targets[t].text } end
    end

    for w = 1, #wanted do
        local tg = wanted[w].target
        local label = wanted[w].text
        for k = 1, #tg.ids do
            if tg.kind == "npc" then SF.NpcPoints(tg.ids[k], points, { objLabel = label })
            elseif tg.kind == "object" then SF.ObjectPoints(tg.ids[k], points, { objLabel = label })
            elseif tg.kind == "item" then itemPoints(tg.ids[k], points, label) end
        end
    end

    -- triggerEnd: {text, {[areaId] = {{x,y},...}}}
    local te = safe(Q.triggerEnd, questID)
    if type(te) == "table" and type(te[2]) == "table" then
        local liveUnfinished = true
        if type(live) == "table" and #live > 0 then
            liveUnfinished = false
            for i = 1, #live do
                local ob = live[i]
                if not ob.finished and (ob.type == "event" or ob.type == "log" or #wanted == 0) then liveUnfinished = true end
            end
        end
        if liveUnfinished then SF.SpawnsToPoints(te[2], points, te[1], { objLabel = te[1], kind = "area" }) end
    end
    -- extraObjectives rows: {spawnlist, icon, text, objectiveIndex}
    if #points == 0 then
        local ex = safe(Q.extraObjectives, questID)
        if type(ex) == "table" then
            for i = 1, #ex do
                local row = ex[i]
                if type(row) == "table" and type(row[1]) == "table" then
                    SF.SpawnsToPoints(row[1], points, row[3], { objLabel = row[3], kind = "area" })
                end
            end
        end
    end
    local info
    if #points == 0 and type(live) == "table" and #live > 0 then
        local allDone = true
        for i = 1, #live do if not live[i].finished then allDone = false end end
        if allDone then info = "Все цели выполнены — пора сдавать." end
    end
    return points, "objective", info
end

--- Read quest text purely read-only from QuestieDB (NEVER call C_QuestLog.SetSelectedQuest or SelectQuestLogEntry — taints Blizzard QuestMapFrame/ObjectiveTracker in Midnight 16001!).
function SF.ReadQuestText(_, questID)
    local Q = _G.QuestDB
    if not Q or not questID then return nil, nil end
    local obj = safe(Q.objectivesText, questID)
    if type(obj) == "table" then obj = table.concat(obj, "\n") end
    local details = safe(Q.details, questID)
    if type(details) == "table" then details = table.concat(details, "\n") end
    return cleanDisplay(details), cleanDisplay(obj)
end

--- Detailed structured groups for a quest (individual objectives, turn-in, starter) for quest-context Q&A.
function SF.QuestBreakdown(questID, ctx)
    local Q = _G.QuestDB
    local out = { objectives = {}, turnIn = {}, starter = {}, liveObjectives = {} }
    local quests = SF.GetActiveQuests()
    local qEntry
    for i = 1, #quests do if quests[i].questID == questID then qEntry = quests[i]; break end end
    out.quest = qEntry
    if qEntry and qEntry.logIndex then
        out.desc, out.objSummary = SF.ReadQuestText(qEntry.logIndex, questID)
    end
    local live = (C_QuestLog and C_QuestLog.GetQuestObjectives) and safe(C_QuestLog.GetQuestObjectives, questID) or nil
    if type(live) == "table" then
        for i = 1, #live do
            if live[i] and live[i].text then
                out.liveObjectives[#out.liveObjectives + 1] = {
                    text = cleanDisplay(live[i].text),
                    finished = live[i].finished and true or false,
                    type = live[i].type,
                }
            end
        end
    end
    if not Q then return out end

    -- Starter points
    local sb = safe(Q.startedBy, questID)
    if type(sb) == "table" then
        if type(sb[1]) == "table" then for i = 1, #sb[1] do SF.NpcPoints(sb[1][i], out.starter, { starter = true }) end end
        if type(sb[2]) == "table" then for i = 1, #sb[2] do SF.ObjectPoints(sb[2][i], out.starter, { starter = true }) end end
        if #out.starter > 0 and ctx then SF.RankPoints(out.starter, ctx) end
    end

    -- Turn-in points
    local fb = safe(Q.finishedBy, questID)
    if type(fb) == "table" then
        if type(fb[1]) == "table" then for i = 1, #fb[1] do SF.NpcPoints(fb[1][i], out.turnIn, { turnin = true }) end end
        if type(fb[2]) == "table" then for i = 1, #fb[2] do SF.ObjectPoints(fb[2][i], out.turnIn, { turnin = true }) end end
        if #out.turnIn > 0 and ctx then SF.RankPoints(out.turnIn, ctx) end
    end

    -- Individual objective groups
    local targets = dbObjectiveTargets(questID)
    for t = 1, #targets do
        local tg = targets[t]
        local name = tg.text or objectiveName(tg.kind, tg.ids[1]) or ("Цель #" .. t)
        name = cleanDisplay(name)
        local pts = {}
        for k = 1, #tg.ids do
            if tg.kind == "npc" then SF.NpcPoints(tg.ids[k], pts, { objLabel = name })
            elseif tg.kind == "object" then SF.ObjectPoints(tg.ids[k], pts, { objLabel = name })
            elseif tg.kind == "item" then itemPoints(tg.ids[k], pts, name) end
        end
        if #pts > 0 then
            if ctx then SF.RankPoints(pts, ctx) end
            -- Check if matching live objective is finished
            local done = false
            local liveText = nil
            local TS = WT.TextSearch
            local fn = TS.Fold(TS.Normalize(name))
            for i = 1, #out.liveObjectives do
                local lo = out.liveObjectives[i]
                local fl = TS.Fold(TS.Normalize(lo.text))
                if fn ~= "" and string.find(fl, fn, 1, true) then
                    done = lo.finished
                    liveText = lo.text
                    break
                end
            end
            out.objectives[#out.objectives + 1] = {
                name = name, liveText = liveText, finished = done, points = pts, best = pts[1],
            }
        end
    end
    local te = safe(Q.triggerEnd, questID)
    if type(te) == "table" and type(te[2]) == "table" then
        local pts = SF.SpawnsToPoints(te[2], {}, cleanDisplay(te[1] or "Место выполнения"), { objLabel = cleanDisplay(te[1] or "Место выполнения"), kind = "area" })
        if #pts > 0 then
            if ctx then SF.RankPoints(pts, ctx) end
            out.objectives[#out.objectives + 1] = { name = cleanDisplay(te[1] or "Место выполнения"), finished = false, points = pts, best = pts[1] }
        end
    end
    return out
end

return SF
