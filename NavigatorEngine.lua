-- NavigatorEngine.lua — WhereTo v1.1.0
-- Единый планировщик: свободный текст / быстрые кнопки / клик по квесту / клик по месту / `/ai <запрос>`
--   TextSearch (разбор) + ServiceFinder (QuestieDB) + TravelGraph (маршрут) + C_QuestLog
--   -> результат (карточка маршрута) -> TomTomBridge (стрелка сразу).

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local NE = {}
WT.Engine = NE
ns.Engine = NE

local fmt = string.format
local function f1(v) return fmt("%.1f", tonumber(v) or 0) end
NE.f1 = f1

local function db()
    _G.WhereToDB = _G.WhereToDB or {}
    return _G.WhereToDB
end

--------------------------------------------------------------------------------
-- Player context
--------------------------------------------------------------------------------

local function unsecret(v)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, v)
        if not ok or secret then return nil end
    end
    return v
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local results = { pcall(fn, ...) }
    if not results[1] then return nil end
    for i = 2, 10 do results[i] = unsecret(results[i]) end
    return results[2], results[3], results[4], results[5], results[6], results[7], results[8], results[9]
end

local function extractXY(pos)
    if not pos then return nil, nil end
    local px, py
    if type(pos.GetXY) == "function" then
        px, py = safeCall(pos.GetXY, pos)
    end
    if (not px or not py) and type(pos) == "table" then
        px, py = unsecret(pos.x), unsecret(pos.y)
    end
    if type(px) == "number" and type(py) == "number" and (px > 0 or py > 0) then
        return px * 100, py * 100
    end
    return nil, nil
end

function NE.Faction()
    local f = safeCall(UnitFactionGroup, "player")
    if f == "Alliance" or f == "Horde" then return f end
    return nil
end

function NE.ClassFile()
    local _, cls = safeCall(UnitClass, "player")
    return cls
end

function NE.Level()
    return safeCall(UnitLevel, "player") or 1
end

local function resolvePosFromZoneNames()
    local TG, TS = WT.TravelGraph, WT.TextSearch
    local candidates = {
        safeCall(GetSubZoneText),
        safeCall(GetMinimapZoneText),
        safeCall(GetRealZoneText),
        safeCall(GetZoneText),
    }
    for i = 1, #candidates do
        local zt = candidates[i]
        if type(zt) == "string" and zt ~= "" then
            local norm = TS.NormalizeFix(zt)
            if norm == "старый стальгорн" or norm == "старыи стальгорн" or norm == "old ironforge" then
                return { mapID = 1455, x = 27.6, y = 47.8, zoneName = "Старый Стальгорн", inInstance = true, stale = true, zoneExact = true }
            end
            local exact = TS.AliasExact(norm)
            local p = exact and TG.PLACES[exact]
            if not p then
                local m = TG.MatchPlaces(TS.Tokens(norm), 1)[1]
                if m and m.score >= 2.5 then p = m.place end
            end
            if p and p.mapID then
                return {
                    mapID = p.mapID, x = p.x or 50, y = p.y or 50,
                    zoneName = p.ru or TG.ZoneName(p.mapID), inInstance = true, stale = true,
                }
            end
        end
    end
    return nil
end

function NE.GetPlayerMapID()
    local mapID = safeCall(C_Map and C_Map.GetBestMapForUnit, "player")
    if type(mapID) == "number" then return mapID end
end

--- Current player position {mapID, x, y, zoneName, stale, inInstance}.
--- Multi-tier cascade so indoor tunnels, Deeprun Tram, dungeons, and instances NEVER fail with nil!
function NE.GetPlayerPos()
    local TG = WT.TravelGraph
    local mapID = NE.GetPlayerMapID()
    local x, y
    if mapID and C_Map and C_Map.GetPlayerMapPosition then
        x, y = extractXY(safeCall(C_Map.GetPlayerMapPosition, mapID, "player"))
    end
    -- Fallback 1b: TomTom / HereBeDragons live position if C_Map returned nil
    if (not mapID or not x) and _G.TomTom and type(_G.TomTom.GetCurrentPlayerPosition) == "function" then
        local tm, tx, ty = safeCall(_G.TomTom.GetCurrentPlayerPosition, _G.TomTom)
        if type(tm) == "number" and type(tx) == "number" and type(ty) == "number" and (tx > 0 or ty > 0) then
            mapID, x, y = tm, tx * 100, ty * 100
        end
    end
    if mapID and x then
        local resolved = TG.ResolveMap(mapID)
        local p = { mapID = mapID, x = x, y = y, zoneName = TG.ZoneName(resolved or mapID) }
        if resolved and resolved ~= mapID then
            p.rawMapID = mapID
            local zx, zy = extractXY(C_Map and C_Map.GetPlayerMapPosition and safeCall(C_Map.GetPlayerMapPosition, resolved, "player"))
            if zx and zy then
                p.mapID, p.x, p.y = resolved, zx, zy
            else
                p.mapID, p.x, p.y = resolved, 50, 50
            end
        end
        if TG.ZONES[p.mapID] then
            db().lastOutdoorPos = { mapID = p.mapID, x = p.x, y = p.y, zoneName = p.zoneName }
        end
        return p
    end

    -- Tier 2: Saved lastOutdoorPos from before entering the tunnel/instance
    local last = db().lastOutdoorPos
    if type(last) == "table" and last.mapID and TG.ZONES[last.mapID] then
        return { mapID = last.mapID, x = last.x or 50, y = last.y or 50, zoneName = last.zoneName or TG.ZoneName(last.mapID), stale = true, inInstance = true }
    end

    -- Tier 3: GetInstanceInfo() -> exact outdoor entrance of current dungeon / Deeprun Tram
    if type(GetInstanceInfo) == "function" then
        local instName, instType, _, _, _, _, _, instanceID = safeCall(GetInstanceInfo)
        local ent = instanceID and TG.INSTANCE_ENTRANCES and TG.INSTANCE_ENTRANCES[instanceID]
        if ent and (instType and instType ~= "none" or not mapID) then
            local useMap, useX, useY = ent.mapID, ent.x, ent.y
            -- For Deeprun Tram (369), check if zone text or legacy SavedVariables hints Stormwind side
            if instanceID == 369 and ent.altMapID then
                local ztxt = WT.TextSearch.Lower(tostring(safeCall(GetRealZoneText) or "") .. " " .. tostring(db().lastPosition or ""))
                if string.find(ztxt, "штормград", 1, true) then
                    useMap, useX, useY = ent.altMapID, ent.altX, ent.altY
                end
            end
            return { mapID = useMap, x = useX, y = useY, zoneName = ent.ru or instName or TG.ZoneName(useMap), stale = true, inInstance = true }
        end
    end

    -- Tier 4: If mapID exists without coordinates (e.g. dungeon floor map or city indoor area)
    if mapID then
        local resolved = TG.ResolveMap(mapID) or mapID
        if TG.ZONES[resolved] then
            return { mapID = resolved, x = 50, y = 50, zoneName = TG.ZoneName(resolved), stale = true, inInstance = true }
        end
    end

    -- Tier 5: Parse GetSubZoneText / GetRealZoneText / GetZoneText (e.g. "Стальгорн", "Подземный поезд", "Чертоги танов")
    local byName = resolvePosFromZoneNames()
    if byName then return byName end

    -- Tier 6: Legacy saved lastPosition string ("... — 51.9, 11.7 (#1455)")
    local legacy = db().lastPosition
    if type(legacy) == "string" and legacy ~= "" then
        local lx, ly, lm = string.match(legacy, "([%d%.]+)%s*,%s*([%d%.]+)%s*%(#(%d+)%)")
        if lm and TG.ZONES[tonumber(lm)] then
            local mid = tonumber(lm)
            return { mapID = mid, x = tonumber(lx) or 50, y = tonumber(ly) or 50, zoneName = TG.ZoneName(mid), stale = true, inInstance = true }
        end
        local legNorm = WT.TextSearch.NormalizeFix(string.match(legacy, "^(.-)%s*\226\128\148") or legacy)
        local legMatch = TG.MatchPlaces(WT.TextSearch.Tokens(legNorm), 1)[1]
        if legMatch and legMatch.place and legMatch.place.mapID then
            local p = legMatch.place
            return { mapID = p.mapID, x = p.x or 50, y = p.y or 50, zoneName = p.ru, stale = true, inInstance = true }
        end
    end

    -- Tier 7: Player faction capital fallback (never touch Blizzard's WorldMapFrame to avoid Midnight UI taint!)
    local fac = NE.Faction()
    local defMap = (fac == "Horde") and 1454 or 1455
    return { mapID = defMap, x = 50, y = 50, zoneName = TG.ZoneName(defMap), stale = true, inInstance = true, fallback = true }
end

function NE.Context()
    local pos = NE.GetPlayerPos()
    local faction = NE.Faction()
    local ctx = { pos = pos, faction = faction, classFile = NE.ClassFile(), level = NE.Level() }
    -- The Dijkstra planner is built lazily: only queries that rank cross-zone candidates pay for it.
    if pos then
        setmetatable(ctx, { __index = function(t, k)
            if k == "planner" then
                local p = WT.TravelGraph.NewPlanner(pos, { faction = faction, level = t.level })
                rawset(t, "planner", p)
                return p
            end
            return nil
        end })
    end
    return ctx
end

--------------------------------------------------------------------------------
-- Result building
--------------------------------------------------------------------------------

local function yardsText(y)
    if not y then return nil end
    return fmt((WT.L and WT.L.YARDS_FMT) or "%d ярд.", math.floor(y + 0.5))
end

local function stepsWord(n)
    if WT.isRU == false then return (n == 1) and "step" or "steps" end
    local m10, m100 = n % 10, n % 100
    if m10 == 1 and m100 ~= 11 then return "шаг" end
    if m10 >= 2 and m10 <= 4 and (m100 < 10 or m100 >= 20) then return "шага" end
    return "шагов"
end
NE.StepsWord = stepsWord

local function Lget(k, fallback) return (WT.L and WT.L[k]) or fallback end

local function copyList(t)
    local o = {}
    if type(t) == "table" then for i = 1, #t do o[i] = t[i] end end
    return o
end

--- Route (with 3-layer micro-navigation: user overrides > OverridesDB > QuestieDB) towards a target identity.
--- tgt = { mapID, x, y, title, note, npcId, objectId, questID, noQuestVia, placeKey, isPlace, points, via, zoneTarget, yards }
--- Returns the route part of a result: steps, groundSteps, flightSteps, notes, yards, override flags.
function NE.BuildRoute(ctx, tgt)
    local TG, OD, SF = WT.TravelGraph, WT.OverridesDB, WT.ServiceFinder
    local pos = ctx and ctx.pos
    local rt = OD.ResolveTarget(tgt)
    local tMap = TG.ResolveMap(rt.mapID) or rt.mapID
    local stepNote = OD.JoinNotes(tgt.note, rt.note)
    local zoneTarget = tgt.zoneTarget and not rt.exactApplied
    local part = {
        notes = {}, target = tgt, hasUserOverride = rt.hasUserOverride and true or false, overrideKey = rt.overrideKey,
        overrideLayer = rt.layer, origMapID = tgt.mapID, origX = tgt.x, origY = tgt.y,
    }
    local vias = rt.vias
    local localOnly = true
    if vias then for i = 1, #vias do if vias[i].mapID ~= tMap then localOnly = false end end end
    local pMap = pos and (TG.ResolveMap(pos.mapID) or pos.mapID)

    if pos and pMap == tMap and not tgt.isPlace and not zoneTarget and not rt.points and localOnly
        and type(rt.x) == "number" and type(rt.y) == "number" then
        -- same map: [vias still ahead of the player] -> target
        local steps = {}
        TG.AppendVias(steps, vias, pos, tMap, rt.x, rt.y)
        steps[#steps + 1] = { mapID = rt.mapID, x = rt.x, y = rt.y, title = tgt.title, note = stepNote,
            zoneName = TG.ZoneName(tMap), kind = "target", final = true }
        part.steps = TG.FinalizeSteps(steps)
        if tgt.yards and not rt.exactApplied then
            part.yards = tgt.yards
        elseif type(pos.x) == "number" and type(pos.y) == "number" then
            part.yards = SF.SameMapYards(tMap, pos.x, pos.y, rt.x, rt.y)
        end
    else
        local route, err
        if pos then
            route, err = TG.Route(pos, {
                mapID = rt.mapID, x = rt.x, y = rt.y, points = (not zoneTarget) and rt.points or nil, vias = vias,
                zoneTarget = zoneTarget, title = tgt.title, note = stepNote,
            }, { faction = ctx.faction, level = ctx.level })
        end
        if route then
            part.steps, part.notes, part.flightSteps = route.steps, route.notes or {}, route.flightSteps
        else
            part.routeErr = err or "?"
            part.steps = { { mapID = rt.mapID, x = TG.Round1(rt.x or 50), y = TG.Round1(rt.y or 50), title = tgt.title, note = stepNote,
                zoneName = TG.ZoneName(rt.mapID), final = true, index = 1 } }
        end
    end

    if part.flightSteps then
        part.groundSteps = part.steps
        part.hasFlightOption = true
        part.usingFlight = (db().preferFlight == true)
        if part.usingFlight then part.steps = part.flightSteps end
    else
        part.hasFlightOption, part.usingFlight = false, false
    end
    if rt.hasUserOverride then
        part.notes[#part.notes + 1] = Lget("NOTE_USER_OVERRIDE", "Учтено твоё уточнение точки.")
    end
    return part
end

local ROUTE_FIELDS = {
    "steps", "groundSteps", "flightSteps", "hasFlightOption", "usingFlight", "yards", "hasUserOverride",
    "overrideKey", "overrideLayer", "origMapID", "origX", "origY", "target",
}

--- Copy a BuildRoute part into a result (route notes are tracked so a recompute replaces only them).
local function applyRoutePart(res, part)
    for i = 1, #ROUTE_FIELDS do
        local k = ROUTE_FIELDS[i]
        res[k] = part[k]
    end
    local old = {}
    local routeNotes = res.routeNotes or {}
    for i = 1, #routeNotes do old[routeNotes[i]] = (old[routeNotes[i]] or 0) + 1 end
    local kept = {}
    local notes = res.notes or {}
    for i = 1, #notes do
        local n = notes[i]
        if old[n] and old[n] > 0 then old[n] = old[n] - 1 else kept[#kept + 1] = n end
    end
    for i = 1, #part.notes do kept[#kept + 1] = part.notes[i] end
    res.notes = kept
    res.routeNotes = copyList(part.notes)
    local last = res.steps and res.steps[#res.steps]
    if last then res.mapID, res.x, res.y = last.mapID, last.x, last.y end
    return res
end
NE.ApplyRoutePart = applyRoutePart

local function finish(res, ctx)
    local steps = res.steps or {}
    local last = steps[#steps]
    if last then
        res.mapID, res.x, res.y = last.mapID, last.x, last.y
        res.zoneName = res.zoneName or last.zoneName
    end
    if ctx and ctx.pos and last and #steps == 1 then
        local TG = WT.TravelGraph
        local pm = TG.ResolveMap(ctx.pos.mapID) or ctx.pos.mapID
        if pm == (TG.ResolveMap(last.mapID) or last.mapID) and not res.yards then
            res.yards = WT.ServiceFinder.SameMapYards(pm, ctx.pos.x, ctx.pos.y, last.x, last.y)
        end
    end
    res.ok = true
    res.notes = res.notes or {}
    if ctx and ctx.pos and ctx.pos.inInstance then
        res.notes[#res.notes + 1] = (WT.L and WT.L.NOTE_IN_INSTANCE) or "Inside instance — pin placed outside."
    end
    res.alternatives = res.alternatives or {}
    return res
end

--- Chat lines for a result (concise, for `/ai <query>` while running/fighting).
function NE.FormatChat(res)
    local lines = {}
    if not res or not res.ok then
        lines[1] = (res and res.message) or "Ничего не найдено."
        return lines
    end
    local head = fmt("%s — %s [%s, %s]", tostring(res.title), tostring(res.zoneName or "?"), f1(res.x), f1(res.y))
    if res.yards then head = head .. " • " .. yardsText(res.yards) end
    lines[#lines + 1] = head
    if #res.steps > 1 then
        for i = 1, #res.steps do
            local s = res.steps[i]
            lines[#lines + 1] = fmt("  %d) %s — %s [%s, %s]", i, tostring(s.title), tostring(s.zoneName or ""), f1(s.x), f1(s.y))
        end
    elseif res.steps[1] and res.steps[1].note then
        lines[#lines + 1] = "  " .. tostring(res.steps[1].note)
    end
    for i = 1, #res.notes do lines[#lines + 1] = "  • " .. tostring(res.notes[i]) end
    return lines
end

--------------------------------------------------------------------------------
-- Answer builders
--------------------------------------------------------------------------------

function NE.RouteToPlace(key, ctx)
    ctx = ctx or NE.Context()
    local TG = WT.TravelGraph
    local p = TG.PLACES[key]
    if not p then return { ok = false, message = Lget("ERR_UNKNOWN_PLACE", "Неизвестное место.") } end
    if not ctx.pos then return { ok = false, message = Lget("ERR_NO_POS", "Не удалось определить твою позицию.") } end
    local part = NE.BuildRoute(ctx, {
        isPlace = true, placeKey = key, mapID = p.mapID, x = p.x, y = p.y, points = p.points, via = p.via,
        zoneTarget = p.zoneTarget, title = TG.PlaceTitle(p), note = (WT.isRU ~= false) and p.note or nil,
    })
    if part.routeErr then return { ok = false, message = "Маршрут не найден: " .. tostring(part.routeErr) } end
    local res = { kind = "place", placeKey = key, title = TG.PlaceTitle(p) }
    applyRoutePart(res, part)
    if p.kind == "dungeon" and p.lvlMin then
        res.subtitleExtra = fmt((WT.L and WT.L.DUNGEON_LVL_FMT) or "подземелье %d–%d ур.", p.lvlMin, p.lvlMax or p.lvlMin)
    end
    return finish(res, ctx)
end

local function serviceTitle(p, category)
    local SF = WT.ServiceFinder
    local label = p.label or SF.CATEGORY_LABEL[category] or "NPC"
    if p.sub and p.sub ~= "" and not p.viaInn then label = label .. " <" .. p.sub .. ">" end
    return label
end

function NE.FindService(category, ctx, extra)
    ctx = ctx or NE.Context()
    local SF, TG = WT.ServiceFinder, WT.TravelGraph
    if not ctx.pos then return { ok = false, message = "Не удалось определить твою позицию." } end
    extra = extra or {}
    if category == "class_trainer" and not extra.class then extra.class = ctx.classFile end

    if category == "transport" then
        local r = TG.NearestTransport(ctx.pos, { faction = ctx.faction })
        if not r then return { ok = false, message = "Транспорт рядом не найден." } end
        return finish({ kind = "service", category = "transport", title = r.edge.title, steps = r.steps, notes = r.notes }, ctx)
    end

    if not SF.HasDB() then
        return { ok = false, kind = "service", category = category,
            message = (WT.L and WT.L.ERR_NO_QUESTIEDB) or "QuestieDB not loaded." }
    end
    local points = SF.FindService(category, ctx, extra)
    if extra.restrictMap then
        local filtered = {}
        for i = 1, #points do if points[i].zoneMap == extra.restrictMap then filtered[#filtered + 1] = points[i] end end
        if #filtered > 0 then points = filtered end
    end
    if #points == 0 then
        return { ok = false, kind = "service", category = category,
            message = fmt((WT.L and WT.L.ERR_SERVICE_NOT_FOUND) or "Не нашёл: %s", SF.CATEGORY_LABEL[category] or category) }
    end
    local best = points[1]
    local title = serviceTitle(best, category)
    local part = NE.BuildRoute(ctx, {
        mapID = best.dbMapID or best.mapID, x = best.dbX or best.x, y = best.dbY or best.y, title = title, note = SF.CATEGORY_LABEL[category],
        npcId = best.npcId, objectId = best.objectId, yards = best.sameMap and best.yards or nil,
    })
    local res = { kind = "service", category = category, title = title, npcId = best.npcId, objectId = best.objectId }
    applyRoutePart(res, part)
    res.alternatives = {}
    local pool = {}
    for i = 1, math.min(#points, 4) do pool[i] = points[i] end
    for i = 2, #pool do
        local p = pool[i]
        res.alternatives[#res.alternatives + 1] = {
            label = fmt("%s (%s)", p.label or "?", p.sameMap and yardsText(p.yards) or TG.ZoneName(p.zoneMap or p.mapID)),
            point = p, category = category, pool = pool,
        }
    end
    if best.viaInn then res.notes[#res.notes + 1] = (WT.L and WT.L.NOTE_MAILBOX_INN) or "Почтовый ящик стоит у входа в таверну." end
    return finish(res, ctx)
end

--- Route to an arbitrary point (alternatives, NPC search results).
--- ident = { questID, noQuestVia } (quest routing context for Layer 2/3 lookups).
function NE.RouteToPointResult(point, title, ctx, kind, ident)
    ctx = ctx or NE.Context()
    ident = ident or {}
    local part = NE.BuildRoute(ctx, {
        mapID = point.dbMapID or point.mapID, x = point.dbX or point.x, y = point.dbY or point.y, title = title, note = point.objLabel,
        npcId = point.npcId, objectId = point.objectId, questID = ident.questID, noQuestVia = ident.noQuestVia,
        yards = point.sameMap and point.yards or nil,
    })
    local res = { kind = kind or "npc", title = title, npcId = point.npcId, objectId = point.objectId, questID = ident.questID }
    applyRoutePart(res, part)
    return finish(res, ctx)
end

function NE.RouteToQuest(questID, forceTurnIn, ctx, focusOpt)
    ctx = ctx or NE.Context()
    local SF, TG = WT.ServiceFinder, WT.TravelGraph
    local bd = SF.QuestBreakdown(questID, ctx)
    local q = bd.quest
    local title = (q and q.title) or (SF.safe(_G.QuestDB and _G.QuestDB.name, questID)) or ("Квест #" .. tostring(questID))
    local turnIn = forceTurnIn or (q and q.isComplete)

    local best, mode, info
    if focusOpt and focusOpt.point then
        best = focusOpt.point
        mode = focusOpt.mode or "objective"
        info = focusOpt.info
    else
        local points
        points, mode, info = SF.QuestPoints(questID, turnIn)
        if #points == 0 and not turnIn then
            points, mode = SF.QuestPoints(questID, true)
            if #points > 0 then info = info or "Целей для фарма нет — веду сразу к NPC сдачи." end
        end
        if #points > 0 then
            SF.RankPoints(points, ctx)
            best = points[1]
        elseif #bd.starter > 0 then
            best = bd.starter[1]
            mode = "starter"
            info = "Точек целей в базе нет — показываю, где начинается квест."
        end
    end

    if not best then
        local msgNotes = {}
        if bd.objSummary and bd.objSummary ~= "" then msgNotes[#msgNotes + 1] = "Задача: " .. bd.objSummary end
        return { ok = false, kind = "quest", questID = questID, title = title,
            message = "Для квеста «" .. title .. "» нет координат в QuestieDB." .. (#msgNotes > 0 and ("\n" .. table.concat(msgNotes, "\n")) or "") }
    end

    local stepTitle
    if mode == "turnin" then
        stepTitle = "Сдать: " .. tostring(best.label or "NPC")
    elseif mode == "starter" then
        stepTitle = "Взять квест: " .. tostring(best.label or "NPC")
    else
        stepTitle = tostring(best.objLabel or best.label or "Цель квеста")
        if best.label and best.objLabel and best.label ~= best.objLabel then stepTitle = stepTitle .. " — " .. best.label end
    end

    local res = NE.RouteToPointResult(best, stepTitle, ctx, "quest", { questID = questID, noQuestVia = (mode ~= "objective") })
    res.questID = questID
    res.mode = mode
    res.title = ((q and q.isComplete) and "[ГОТОВ] " or "") .. title
    res.stepTitle = stepTitle

    -- Rich quest context notes (objective text, live progress, turn-in NPC coordinates)
    local qNotes = {}
    if info then qNotes[#qNotes + 1] = info end
    if bd.objSummary and bd.objSummary ~= "" then
        qNotes[#qNotes + 1] = "Задача: " .. bd.objSummary
    end
    for i = 1, #bd.liveObjectives do
        local lo = bd.liveObjectives[i]
        qNotes[#qNotes + 1] = (lo.finished and "|cFF33FF66[Готово]|r " or "Прогресс: ") .. lo.text
    end
    if #bd.turnIn > 0 then
        local tp = bd.turnIn[1]
        qNotes[#qNotes + 1] = fmt("Кому сдавать: %s — %s [%s, %s]", tostring(tp.label or "NPC"), TG.ZoneName(tp.mapID), f1(tp.x), f1(tp.y))
    end
    if focusOpt and focusOpt.includeDesc and bd.desc and bd.desc ~= "" then
        local shortDesc = (#bd.desc > 320) and (string.sub(bd.desc, 1, 320) .. "...") or bd.desc
        qNotes[#qNotes + 1] = "Описание: " .. shortDesc
    end
    for i = #qNotes, 1, -1 do table.insert(res.notes, 1, qNotes[i]) end

    -- Clickable quick targets on the card: each objective + Turn-in NPC + Quest Giver
    res.alternatives = {}
    for i = 1, #bd.objectives do
        local ob = bd.objectives[i]
        if ob.best and #res.alternatives < 4 then
            local mark = ob.finished and "[OK] " or ""
            res.alternatives[#res.alternatives + 1] = {
                label = mark .. tostring(ob.name),
                point = ob.best, questID = questID, questMode = "objective",
            }
        end
    end
    if #bd.turnIn > 0 and #res.alternatives < 5 then
        res.alternatives[#res.alternatives + 1] = {
            label = "Сдать: " .. tostring(bd.turnIn[1].label or "NPC"),
            point = bd.turnIn[1], questID = questID, questMode = "turnin",
        }
    end
    if #bd.starter > 0 and #res.alternatives < 5 and (not bd.turnIn[1] or bd.starter[1].npcId ~= bd.turnIn[1].npcId) then
        res.alternatives[#res.alternatives + 1] = {
            label = "Начало: " .. tostring(bd.starter[1].label or "NPC"),
            point = bd.starter[1], questID = questID, questMode = "starter",
        }
    end
    return res
end

--- Answer a user question asked specifically in the context of a selected quest (`questID > 0`).
function NE.QueryInQuestContext(questID, normText, ctx)
    ctx = ctx or NE.Context()
    local TS, TG, SF = WT.TextSearch, WT.TravelGraph, WT.ServiceFinder
    local bd = SF.QuestBreakdown(questID, ctx)
    if normText == "" then
        return NE.RouteToQuest(questID, false, ctx)
    end

    local parsed = TS.Parse(normText)
    -- If user explicitly typed a global service ("починка", "полётка", "аукцион", "банк", "тренер", "оружейник")
    if parsed.intent and parsed.intent ~= "transport" then
        return NE.FindService(parsed.intent, ctx, parsed.intentExtra)
    end

    -- Check start / quest-giver keywords
    local ftext = " " .. TS.Fold(normText) .. " "
    local wantStart = string.find(ftext, " вяз", 1, true) or string.find(ftext, " взят", 1, true)
        or string.find(ftext, " начал", 1, true) or string.find(ftext, " кто дал", 1, true)
        or string.find(ftext, " где брал", 1, true) or string.find(ftext, " квестодател", 1, true)
    local wantDesc = string.find(ftext, " описан", 1, true) or string.find(ftext, " подробн", 1, true)
        or string.find(ftext, " что делат", 1, true) or string.find(ftext, " текст", 1, true)

    if parsed.turnIn and #bd.turnIn > 0 then
        return NE.RouteToQuest(questID, true, ctx, { point = bd.turnIn[1], mode = "turnin", includeDesc = wantDesc })
    end
    if wantStart and #bd.starter > 0 then
        return NE.RouteToQuest(questID, false, ctx, { point = bd.starter[1], mode = "starter", includeDesc = wantDesc })
    end

    -- Match query tokens against individual objectives / turn-in NPC / starter NPC of THIS quest
    local qTokens = (#parsed.destTokens > 0) and parsed.destTokens or parsed.tokens
    local contentTokens = {}
    for i = 1, #qTokens do
        if not TS.IsStop(qTokens[i]) then contentTokens[#contentTokens + 1] = qTokens[i] end
    end
    if #contentTokens > 0 then
        local bestObj, bestScore, bestMode = nil, 0, "objective"
        for i = 1, #bd.objectives do
            local ob = bd.objectives[i]
            local s1 = TS.ScoreTokens(contentTokens, TS.PrepareName(ob.name))
            local s2 = ob.best and ob.best.label and TS.ScoreTokens(contentTokens, TS.PrepareName(ob.best.label)) or 0
            local s = math.max(s1, s2)
            if s > bestScore and ob.best then bestScore, bestObj, bestMode = s, ob.best, "objective" end
        end
        for i = 1, #bd.turnIn do
            local tp = bd.turnIn[i]
            local s = tp.label and TS.ScoreTokens(contentTokens, TS.PrepareName(tp.label)) or 0
            if s > bestScore then bestScore, bestObj, bestMode = s, tp, "turnin" end
        end
        for i = 1, #bd.starter do
            local sp = bd.starter[i]
            local s = sp.label and TS.ScoreTokens(contentTokens, TS.PrepareName(sp.label)) or 0
            if s > bestScore then bestScore, bestObj, bestMode = s, sp, "starter" end
        end
        if bestObj and bestScore >= 1.8 then
            return NE.RouteToQuest(questID, bestMode == "turnin", ctx, { point = bestObj, mode = bestMode, includeDesc = wantDesc })
        end

        -- Check if user explicitly typed an unrelated place/city/dungeon while quest was selected
        local exactKey = TS.AliasExact(table.concat(contentTokens, " "))
        if exactKey and TG.PLACES[exactKey] then
            return NE.RouteToPlace(exactKey, ctx)
        end
        local placeHits = TG.MatchPlaces(contentTokens, 1)
        if placeHits[1] and placeHits[1].score >= 2.5 then
            return NE.RouteToPlace(placeHits[1].key, ctx)
        end
    end

    -- Default for any question on the selected quest ("как добраться", "куда идти", "где вход", "коорды", etc.):
    -- route to the quest's active objective (or turn-in if complete) with full quest summary!
    return NE.RouteToQuest(questID, parsed.turnIn, ctx, { includeDesc = wantDesc })
end

--------------------------------------------------------------------------------
-- Free-text query
--------------------------------------------------------------------------------

local function matchQuests(tokens)
    local SF, TS = WT.ServiceFinder, WT.TextSearch
    local quests = SF.GetActiveQuests()
    local best, bestS = nil, 0
    for i = 1, #quests do
        local s = TS.ScoreTokens(tokens, TS.PrepareName(quests[i].title))
        if s > bestS then best, bestS = quests[i], s end
    end
    return best, bestS
end

local function placeResultWithAlts(matches, ctx, originNote)
    local res = NE.RouteToPlace(matches[1].key, ctx)
    if res.ok then
        res.alternatives = {}
        for i = 2, math.min(#matches, 4) do
            res.alternatives[#res.alternatives + 1] = { label = WT.TravelGraph.PlaceTitle(matches[i].place), placeKey = matches[i].key }
        end
        if originNote then table.insert(res.notes, 1, originNote) end
    end
    return res
end

local function npcResultWithAlts(found, ctx)
    local best = found[1]
    local title = tostring(best.label)
    if best.sub and best.sub ~= "" then title = title .. " <" .. best.sub .. ">" end
    local res = NE.RouteToPointResult(best, title, ctx, "npc")
    res.alternatives = {}
    local pool = {}
    for i = 1, math.min(#found, 4) do pool[i] = found[i] end
    for i = 2, #pool do
        res.alternatives[#res.alternatives + 1] = { label = tostring(pool[i].label), point = pool[i], pool = pool }
    end
    if best.friendly == false then res.notes[#res.notes + 1] = (WT.L and WT.L.NOTE_HOSTILE_NPC) or "Враждебный NPC." end
    if (best.spawnCount or 1) > 1 then res.notes[#res.notes + 1] = fmt((WT.L and WT.L.NOTE_SPAWNS_FMT) or "Точек появления: %d", best.spawnCount) end
    return res
end

--- Evaluate one normalized candidate string. Returns result, confidence score.
local function evaluate(norm, ctx)
    local TS, TG, SF = WT.TextSearch, WT.TravelGraph, WT.ServiceFinder
    if norm == "" then return nil, 0 end
    TG._ensurePrepared()

    -- 0) the whole query is exactly an alias ("ли", "чт", "иф", "gjtpl"->"поезд" ...)
    local exactKey = TS.AliasExact(norm)
    if exactKey and TG.PLACES[exactKey] then
        return NE.RouteToPlace(exactKey, ctx), 10
    end

    local parsed = TS.Parse(norm)
    local originNote
    if #parsed.originTokens > 0 and ctx.pos then
        local om = TG.MatchPlaces(parsed.originTokens, 1)[1]
        if om then
            local pm = TG.ResolveMap(ctx.pos.mapID) or ctx.pos.mapID
            if om.place.mapID ~= pm then
                originNote = "Ты сейчас не в «" .. om.place.ru .. "» — маршрут построен от твоей текущей позиции (" .. TG.ZoneName(pm) .. ")."
            end
        end
    end

    local placeMatches = TG.MatchPlaces(parsed.destTokens, 5)
    local topPlace = placeMatches[1]

    -- 1) quest turn-in / quest name
    if parsed.turnIn or (#parsed.destTokens > 0 and not parsed.intent) then
        local q, qs = matchQuests(#parsed.destTokens > 0 and parsed.destTokens or parsed.tokens)
        if q and (qs >= 2.4) and (parsed.turnIn or not topPlace or qs > topPlace.score) then
            return NE.RouteToQuest(q.questID, parsed.turnIn, ctx), 6 + qs
        end
    end

    -- 2) service intent (optionally restricted to a named zone/city)
    if parsed.intent then
        -- A service keyword can also be part of an NPC's name.
        if #parsed.tokens > 1 and SF.HasDB() then
            local found = SF.FindByName(parsed.tokens, ctx, 5, true)
            if #found > 0 then return npcResultWithAlts(found, ctx), 10 end
        end
        local extra = {}
        for k, v in pairs(parsed.intentExtra or {}) do extra[k] = v end
        if topPlace and topPlace.score >= 2.3 and (topPlace.place.kind == "city" or topPlace.place.kind == "zone" or topPlace.place.kind == "hub" or topPlace.place.kind == "district") then
            extra.restrictMap = topPlace.place.mapID
        elseif topPlace and topPlace.score >= 4 and parsed.intent == "transport" then
            -- "портал в дарнас" -> route to the place
            return placeResultWithAlts(placeMatches, ctx, originNote), 8
        end
        local res = NE.FindService(parsed.intent, ctx, extra)
        return res, 7
    end

    -- 3) place
    if topPlace and topPlace.score >= 2.0 then
        return placeResultWithAlts(placeMatches, ctx, originNote), 3 + topPlace.score
    end

    -- 4) NPC / object by name
    if #parsed.destTokens > 0 and SF.HasDB() then
        local found = SF.FindByName(parsed.destTokens, ctx, 5)
        if #found > 0 then
            return npcResultWithAlts(found, ctx), 2 + (found[1].score or 0) * 0.5
        end
    end
    if topPlace then return placeResultWithAlts(placeMatches, ctx, originNote), 1 + topPlace.score end
    return nil, 0
end

local PREFIX_NOUNS = {
    ["город"] = true, ["деревня"] = true, ["лагерь"] = true,
    ["крепость"] = true, ["остров"] = true, ["район"] = true,
    ["city"] = true, ["town"] = true, ["village"] = true, ["camp"] = true,
    ["застава"] = true, ["форт"] = true, ["дозор"] = true, ["пост"] = true, ["оплот"] = true,
    ["outpost"] = true, ["post"] = true,
}

local function stripLeadingNoun(s)
    local first, rest = string.match(s, "^(%S+)%s+(.+)$")
    if first and rest and PREFIX_NOUNS[first] then return rest end
    return s
end

--- Answer any free-text query. Sets the TomTom arrow unless opts.noArrow.
function NE.Query(text, opts)
    opts = opts or {}
    local TS = WT.TextSearch
    local t0 = (type(debugprofilestop) == "function") and debugprofilestop() or nil
    local ctx = opts.ctx or NE.Context()
    local raw = text or ""
    if not (opts.selectedQuestID and opts.selectedQuestID > 0) then
        local trimmed = string.match(raw, "^%s*(.-)%s*$")
        if string.find(trimmed, "^#%d") or string.find(trimmed, "^%d") then
            local res = NE.ImportWay(trimmed, { noArrow = true, ctx = ctx })
            if res and res.ok then
                res.query = raw
                if t0 then res.ms = debugprofilestop() - t0 end
                if not opts.noArrow then NE.Apply(res, ctx) end
                return res
            end
        end
    end
    local candidates = {}
    local fixed = TS.NormalizeFix(raw)
    candidates[#candidates + 1] = fixed
    local stripped = stripLeadingNoun(fixed)
    if stripped ~= fixed and stripped ~= "" then
        candidates[#candidates + 1] = stripped
    end
    local lat, cyr = TS.ScriptStats(TS.Normalize(raw))
    if lat > 0 and lat >= cyr then
        local conv = TS.Normalize(TS.LayoutEnToRu(raw))
        if conv ~= fixed then
            candidates[#candidates + 1] = conv
            local s2 = stripLeadingNoun(conv)
            if s2 ~= conv and s2 ~= "" then candidates[#candidates + 1] = s2 end
        end
    end
    local best, bestScore = nil, -1
    if opts.selectedQuestID and opts.selectedQuestID > 0 then
        for i = 1, #candidates do
            local ok, res = pcall(NE.QueryInQuestContext, opts.selectedQuestID, candidates[i], ctx)
            if ok and res and res.ok then best = res; break end
            if ok and res and not best then best = res end
        end
    else
        for i = 1, #candidates do
            local ok, res, score = pcall(evaluate, candidates[i], ctx)
            if not ok then
                res, score = { ok = false, message = "Ошибка разбора: " .. tostring(res) }, 0
            end
            if res and res.ok and (score or 0) > bestScore then best, bestScore = res, score or 0 end
            if res and not res.ok and not best then best = res end
        end
    end
    if not best then
        best = { ok = false, message = fmt((WT.L and WT.L.ERR_QUERY_UNKNOWN) or "Не понял запрос «%s».", raw) }
    end
    best.query = raw
    if t0 then best.ms = debugprofilestop() - t0 end
    if best.ok and not opts.noArrow then NE.Apply(best, ctx) end
    return best
end

--- Push a result into TomTom (arrow on the right step immediately).
function NE.Apply(res, ctx)
    if not res or not res.ok or not res.steps or #res.steps == 0 then return nil end
    local pos = (ctx and ctx.pos) or NE.GetPlayerPos()
    local idx = WT.TomTomBridge.SetRoute(res.steps, true, {
        playerMapID = pos and (WT.TravelGraph.ResolveMap(pos.mapID) or pos.mapID), title = res.title,
    })
    res.activeIndex = idx
    NE.lastResult = res
    return idx
end

--- Quick chip click.
function NE.Chip(category, opts)
    opts = opts or {}
    local ctx = NE.Context()
    local res = NE.FindService(category, ctx, opts.extra)
    if res.ok and not opts.noArrow then NE.Apply(res, ctx) end
    return res
end

function NE.Place(key, opts)
    opts = opts or {}
    local ctx = NE.Context()
    local res = NE.RouteToPlace(key, ctx)
    if res.ok and not opts.noArrow then NE.Apply(res, ctx) end
    return res
end

function NE.Quest(questID, forceTurnIn, opts)
    opts = opts or {}
    local ctx = NE.Context()
    local res = NE.RouteToQuest(questID, forceTurnIn, ctx)
    if res.ok and not opts.noArrow then NE.Apply(res, ctx) end
    return res
end

--- Alternative button click from a result card.
function NE.Alternative(alt, opts)
    opts = opts or {}
    if alt.placeKey then return NE.Place(alt.placeKey, opts) end
    if alt.questID and alt.point then
        local ctx = NE.Context()
        local res = NE.RouteToQuest(alt.questID, alt.questMode == "turnin", ctx, { point = alt.point, mode = alt.questMode })
        if res.ok and not opts.noArrow then NE.Apply(res, ctx) end
        return res
    end
    if alt.point then
        local ctx = NE.Context()
        local TG = WT.TravelGraph
        local title = alt.label
        if alt.category then
            title = serviceTitle(alt.point, alt.category)
        elseif alt.point.sub and alt.point.sub ~= "" then
            title = tostring(alt.point.label) .. " <" .. alt.point.sub .. ">"
        end
        local res = NE.RouteToPointResult(alt.point, title, ctx, alt.category and "service" or "npc")
        if alt.category then res.category = alt.category end
        if type(alt.pool) == "table" and #alt.pool > 1 then
            res.alternatives = {}
            for i = 1, #alt.pool do
                local p = alt.pool[i]
                if p ~= alt.point then
                    local lbl = alt.category
                        and fmt("%s (%s)", p.label or "?", p.sameMap and yardsText(p.yards) or TG.ZoneName(p.zoneMap or p.mapID))
                        or tostring(p.label or "?")
                    res.alternatives[#res.alternatives + 1] = {
                        label = lbl, point = p, category = alt.category, pool = alt.pool,
                    }
                end
            end
        end
        if res.ok and not opts.noArrow then NE.Apply(res, ctx) end
        return res
    end
    return { ok = false, message = "?" }
end

local function wayTrim(s) return (string.gsub(s or "", "^%s*(.-)%s*$", "%1")) end

--- Resolve a zone / city name prefix ("Азшара", "The Barrens") to a uiMapID, or nil.
local function wayZoneFromText(text)
    local TS, TG = WT.TextSearch, WT.TravelGraph
    local toks = TS.Tokens(TS.NormalizeFix(text))
    if #toks == 0 then return nil end
    local best, bestScore = nil, -1
    local matches = TG.MatchPlaces(toks, 5)
    for i = 1, #matches do
        local mt = matches[i]
        local p = mt.place
        if p and (p.kind == "zone" or p.kind == "city") and (mt.score or 0) >= 2.3 and mt.score > bestScore and p.mapID then
            best, bestScore = p.mapID, mt.score
        end
    end
    return best
end

local function wayValidXY(x, y)
    return type(x) == "number" and type(y) == "number" and x > 0 and x <= 100 and y > 0 and y <= 100
end

--- Parse one ';' segment. Returns mapID, x, y, title  or  nil, errKind ("format" | "coords" | "zone" | "nopos").
local function wayParseSegment(seg, curMap)
    local mStr, xStr, yStr, rest
    local mapID, x, y
    if string.sub(seg, 1, 1) == "#" then
        -- a) #mapID x y [Title]
        mStr, xStr, yStr, rest = string.match(seg, "^#(%d+)[%s,]+([%d%.]+)[%s,]+([%d%.]+)(.*)$")
        if not mStr then return nil, "format" end
        mapID = tonumber(mStr)
    elseif string.find(seg, "^[%d%.]") then
        local aStr, bStr, tail = string.match(seg, "^([%d%.]+)[%s,]+([%d%.]+)(.*)$")
        if not aStr then return nil, "format" end
        local cStr, tail2 = string.match(tail, "^[%s,]+([%d%.]+)(.*)$")
        local aNum = tonumber(aStr)
        if cStr and string.find(aStr, "^%d+$") and aNum and aNum > 100
            and (tail2 == "" or string.find(tail2, "^[%s,]")) then
            -- b) mapID x y [Title] (x <= 100 always, so a leading integer > 100 is a uiMapID; never remapped)
            mapID, xStr, yStr, rest = aNum, bStr, cStr, tail2
        else
            -- d) x y [Title] on the current map
            if not curMap then return nil, "nopos" end
            mapID, xStr, yStr, rest = curMap, aStr, bStr, tail
        end
    else
        -- c) ZoneOrCity x y [Title]
        local prefix
        prefix, xStr, yStr, rest = string.match(seg, "^(.-)[%s,]+([%d%.]+)[%s,]+([%d%.]+)(.*)$")
        if not prefix then return nil, "format" end
        prefix = wayTrim(prefix)
        if prefix == "" then return nil, "format" end
        mapID = wayZoneFromText(prefix)
        if not mapID then return nil, "zone" end
    end
    if rest ~= "" and not string.find(rest, "^[%s,]") then return nil, "format" end
    x, y = tonumber(xStr), tonumber(yStr)
    if not wayValidXY(x, y) then return nil, "coords" end
    local title = wayTrim(string.gsub(rest, "^[%s,]+", ""))
    return mapID, x, y, title
end

--- Custom `/wtway` (`/kudaway`) import. Each ';' segment is one of:
---   #1438 44.6 58.9 Title | 1447 11.9 77.6 Title | Azshara 11.9 77.6 Title | 44.6 58.9 Title
--- Any bad segment rejects the whole command (active waypoints stay untouched).
--- opts = { noArrow = bool, ctx = ctx } (optional).
function NE.ImportWay(raw, opts)
    local TG = WT.TravelGraph
    local L = WT.L
    local ctx = opts and opts.ctx
    raw = tostring(raw or "")
    local segs = {}
    for part in string.gmatch(raw, "[^;]+") do
        local s = wayTrim(part)
        if s ~= "" then segs[#segs + 1] = s end
    end
    local formatMsg = (L and L.ERR_WAY_FORMAT) or "Format: /wtway #mapID x y Title"
    if #segs == 0 then return { ok = false, message = formatMsg } end
    local curMap
    local pos = (ctx and ctx.pos) or NE.GetPlayerPos()
    if pos and pos.mapID then curMap = TG.ResolveMap(pos.mapID) or pos.mapID end
    local steps = {}
    for i = 1, #segs do
        local m, x, y, title = wayParseSegment(segs[i], curMap)
        if not m then
            local kind = x
            local msg
            if kind == "nopos" then
                msg = (L and L.ERR_NO_POS) or "Could not determine your player position."
            elseif kind == "coords" then
                msg = fmt((L and L.ERR_WAY_COORDS) or "Bad point '%s': x and y must be in 0-100.", segs[i])
            elseif kind == "zone" then
                msg = fmt((L and L.ERR_WAY_ZONE) or "Unknown zone in '%s'.", segs[i])
            else
                msg = formatMsg
            end
            return { ok = false, message = msg }
        end
        local n = #steps + 1
        steps[n] = { mapID = m, x = x, y = y, title = (title ~= "") and title or ("Точка " .. n),
            zoneName = TG.ZoneName(m), index = n }
    end
    local res = finish({ kind = "way", title = steps[#steps].title, steps = steps, notes = {} }, ctx)
    if not (opts and opts.noArrow) then NE.Apply(res, ctx) end
    return res
end

--------------------------------------------------------------------------------
-- v1.1.0: flight toggle, recompute, in-game refinement (WhereToDB.userOverrides), export/import
--------------------------------------------------------------------------------

--- Rebuild the route of a result (after the user changed an override); re-applies the arrow.
function NE.RecomputeResult(res, ctx)
    if type(res) ~= "table" or not res.ok or type(res.target) ~= "table" then return res end
    ctx = ctx or NE.Context()
    local part = NE.BuildRoute(ctx, res.target)
    if part.routeErr and res.target.isPlace then return res end
    applyRoutePart(res, part)
    if #res.steps == 1 and not res.yards and ctx.pos then
        local TG = WT.TravelGraph
        local last = res.steps[1]
        local pm = TG.ResolveMap(ctx.pos.mapID) or ctx.pos.mapID
        if pm == (TG.ResolveMap(last.mapID) or last.mapID) and ctx.pos.x and ctx.pos.y then
            res.yards = WT.ServiceFinder.SameMapYards(pm, ctx.pos.x, ctx.pos.y, last.x, last.y)
        end
    end
    NE.Apply(res, ctx)
    return res
end

--- [Через полётку] / [Своим ходом]: switch a result between its ground and flight step lists.
--- forceBool = true (flight) | false (ground) | nil (flip). The choice is remembered in WhereToDB.preferFlight.
function NE.ToggleFlightMode(res, forceBool)
    if type(res) ~= "table" or not res.hasFlightOption or not res.flightSteps or not res.groundSteps then return res end
    local want
    if forceBool == nil then want = not (db().preferFlight == true) else want = forceBool and true or false end
    db().preferFlight = want
    res.usingFlight = want
    res.steps = want and res.flightSteps or res.groundSteps
    local last = res.steps[#res.steps]
    if last then res.mapID, res.x, res.y = last.mapID, last.x, last.y end
    if res.ok then NE.Apply(res) end
    return res
end

local GUID_NPC_PATTERN = "^Creature%-0%-%d+%-%d+%-%d+%-(%d+)%-"

--- Canonical Layer 3 key of a result: npc:<id> > quest:<id> > place:<key> > spot:<map>:<x>:<y>.
--- detectTargetUnit: take the npcId from the current target's GUID when the result has none ([Это здесь]).
function NE.TargetOverrideKey(res, detectTargetUnit)
    if type(res) ~= "table" then return nil end
    if detectTargetUnit and not res.npcId then
        local exists = safeCall(UnitExists, "target")
        if exists then
            local guid = safeCall(UnitGUID, "target")
            local id = type(guid) == "string" and tonumber(string.match(guid, GUID_NPC_PATTERN)) or nil
            if id then
                res.npcId = id
                if type(res.target) == "table" then res.target.npcId = id end
            end
        end
    end
    if res.npcId then return "npc:" .. tostring(res.npcId) end
    if res.questID and not (type(res.target) == "table" and res.target.noQuestVia) then return "quest:" .. tostring(res.questID) end
    if res.placeKey then return "place:" .. tostring(res.placeKey) end
    local m = res.origMapID or res.mapID
    local x, y = res.origX or res.x, res.origY or res.y
    if not m or type(x) ~= "number" or type(y) ~= "number" then return nil end
    return WT.OverridesDB.SpotKey(m, x, y)
end

local function userOverrides()
    local d = db()
    if type(d.userOverrides) ~= "table" then d.userOverrides = {} end
    return d.userOverrides
end

local function nowStamp()
    if type(time) == "function" then
        local ok, t = pcall(time)
        if ok and type(t) == "number" then return t end
    end
    return (os and os.time and os.time()) or 0
end

local function ensureEntry(key, res)
    local uo = userOverrides()
    local e = uo[key]
    if type(e) ~= "table" then
        e = { key = key, label = res.title, mapID = res.origMapID or res.mapID }
        if string.sub(key, 1, 5) == "spot:" then
            e.spot = { mapID = res.origMapID or res.mapID, x = res.origX or res.x, y = res.origY or res.y }
        end
        uo[key] = e
    end
    e.updatedAt = nowStamp()
    return e
end

--- Validated outdoor position for a refinement ({mapID, x, y} rounded to 0.1) or nil.
local function refinePos(customPos)
    local pos = customPos or NE.GetPlayerPos()
    if type(pos) ~= "table" or pos.inInstance or pos.stale or not pos.mapID
        or type(pos.x) ~= "number" or type(pos.y) ~= "number" then
        return nil
    end
    local TG = WT.TravelGraph
    return { mapID = TG.ResolveMap(pos.mapID) or pos.mapID, x = TG.Round1(pos.x), y = TG.Round1(pos.y) }
end

local function hasText(s) return type(s) == "string" and s ~= "" end

--- [Вход здесь]: remember the player's spot as an entrance (via) of the current target.
---@return boolean ok, string keyOrError, table via
function NE.MarkEntranceHere(res, customNote, customPos)
    if type(res) ~= "table" or not res.ok then return false, Lget("ERR_REFINE_NO_TARGET", "Нет активного маршрута.") end
    local p = refinePos(customPos)
    if not p then return false, Lget("ERR_REFINE_INDOOR", "Координаты недоступны.") end
    local key = NE.TargetOverrideKey(res, false)
    if not key then return false, Lget("ERR_REFINE_NO_TARGET", "Нет активного маршрута.") end
    local TG = WT.TravelGraph
    local e = ensureEntry(key, res)
    if type(e.via) ~= "table" then e.via = {} end
    local v = { mapID = p.mapID, x = p.x, y = p.y,
        title = hasText(customNote) and customNote or Lget("USER_ENTRANCE_TITLE", "Вход"),
        note = Lget("USER_ENTRANCE_NOTE", "") }
    local replaced = false
    for i = 1, #e.via do
        local o = e.via[i]
        if type(o) == "table" and o.mapID == v.mapID and type(o.x) == "number" and type(o.y) == "number"
            and TG.Yards(v.mapID, o.x, o.y, v.x, v.y) <= 8 then
            e.via[i] = v
            replaced = true
            break
        end
    end
    if not replaced then e.via[#e.via + 1] = v end
    e.noVia = nil
    NE.RecomputeResult(res)
    return true, key, v
end

--- [Это здесь]: the target is exactly where the player stands.
---@return boolean ok, string keyOrError, table exact
function NE.MarkExactHere(res, customNote, customPos, noTargetDetect)
    if type(res) ~= "table" or not res.ok then return false, Lget("ERR_REFINE_NO_TARGET", "Нет активного маршрута.") end
    local p = refinePos(customPos)
    if not p then return false, Lget("ERR_REFINE_INDOOR", "Координаты недоступны.") end
    local key = NE.TargetOverrideKey(res, not noTargetDetect)
    if not key then return false, Lget("ERR_REFINE_NO_TARGET", "Нет активного маршрута.") end
    local e = ensureEntry(key, res)
    e.exact = { mapID = p.mapID, x = p.x, y = p.y }
    if hasText(customNote) then e.note = customNote end
    NE.RecomputeResult(res)
    return true, key, e.exact
end

NE.ENTRANCE_KEYWORDS = {
    "вход", "пещер", "туннел", "лестниц", "подвал", "этаж", "двер", "ворота", "пандус", "дупло", "курган", "шахт",
    "проход", "спуск", "подъем", "entrance", "cave", "tunnel", "stairs", "basement", "cellar", "floor", "upstairs",
    "downstairs", "door", "gate", "burrow", "mine", "ramp",
}

function NE.IsEntranceText(text)
    local low = WT.TextSearch.Lower(tostring(text or ""))
    for i = 1, #NE.ENTRANCE_KEYWORDS do
        if string.find(low, NE.ENTRANCE_KEYWORDS[i], 1, true) then return true end
    end
    return false
end

--- [Уточнить]: free-form refinement.
---   "31.8 16.7 вход под корнями", "31.8, 16.7", "#1457 31.8 16.7 туннель" -> entrance / exact point;
---   "под корнями большого дерева слева" -> note on the target.
---@return boolean ok, string kindOrError ("entrance"|"exact"|"note"), string key
function NE.RefineFreeText(res, rawText, asKind)
    if type(res) ~= "table" or not res.ok then return false, Lget("ERR_REFINE_NO_TARGET", "Нет активного маршрута.") end
    local text = string.match(tostring(rawText or ""), "^%s*(.-)%s*$")
    if text == "" then return false, Lget("ERR_REFINE_EMPTY", "Пустой текст.") end
    local m, rest = string.match(text, "^#(%d+)[%s,;]*(.*)$")
    if not m then rest = text end
    local xs, ys, note = string.match(rest, "^(%d+%.?%d*)%s*[,;]?%s*(%d+%.?%d*)%s*(.-)$")
    if not xs then
        if m then return false, Lget("ERR_REFINE_COORDS", "Координаты: 0 < x, y <= 100.") end
        local key = NE.TargetOverrideKey(res, false)
        if not key then return false, Lget("ERR_REFINE_NO_TARGET", "Нет активного маршрута.") end
        local e = ensureEntry(key, res)
        e.note = text
        NE.RecomputeResult(res)
        return true, "note", key
    end
    local x, y = tonumber(xs), tonumber(ys)
    if not x or not y or x <= 0 or x > 100 or y <= 0 or y > 100 then
        return false, Lget("ERR_REFINE_COORDS", "Координаты: 0 < x, y <= 100.")
    end
    local kind = asKind
    if kind ~= "entrance" and kind ~= "exact" then kind = NE.IsEntranceText(text) and "entrance" or "exact" end
    local pos = { mapID = tonumber(m) or res.origMapID or res.mapID, x = x, y = y }
    local noteText = hasText(note) and note or nil
    local ok, keyOrErr
    if kind == "entrance" then
        ok, keyOrErr = NE.MarkEntranceHere(res, noteText, pos)
    else
        ok, keyOrErr = NE.MarkExactHere(res, noteText, pos, true)
    end
    if not ok then return false, keyOrErr end
    return true, kind, keyOrErr
end

--- [Сброс]: forget the user's override for this target.
function NE.ResetUserOverride(res)
    if type(res) ~= "table" then return false end
    local key = res.overrideKey or NE.TargetOverrideKey(res, false)
    local uo = db().userOverrides
    local had = type(uo) == "table" and key ~= nil and uo[key] ~= nil
    if had then uo[key] = nil end
    NE.RecomputeResult(res)
    return had, key
end

NE.EXPORT_HEADER = "# WhereTo User Overrides v1.1.0"
NE.EXPORT_PREFIX = "WHERETO1|"

local function esc(s)
    s = tostring(s or "")
    s = string.gsub(s, "%%", "%%25")
    s = string.gsub(s, "|", "%%7C")
    s = string.gsub(s, ";", "%%3B")
    s = string.gsub(s, ":", "%%3A")
    s = string.gsub(s, "[\r\n]", " ")
    return s
end

local function unesc(s)
    return (string.gsub(tostring(s or ""), "%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function intStr(v) return fmt("%d", math.floor((tonumber(v) or 0) + 0.5)) end

--- Serialize WhereToDB.userOverrides:
---   # WhereTo User Overrides v1.1.0
---   WHERETO1|key|mapID|exactMap:exactX:exactY|viaMap:viaX:viaY:viaTitle;...|note
---@return string text, number count
function NE.ExportUserOverrides()
    local uo = db().userOverrides
    local keys = {}
    if type(uo) == "table" then
        for k, e in pairs(uo) do if type(k) == "string" and type(e) == "table" then keys[#keys + 1] = k end end
    end
    table.sort(keys)
    local lines = { NE.EXPORT_HEADER }
    for i = 1, #keys do
        local e = uo[keys[i]]
        local exact = ""
        if type(e.exact) == "table" and e.exact.mapID and e.exact.x and e.exact.y then
            exact = intStr(e.exact.mapID) .. ":" .. f1(e.exact.x) .. ":" .. f1(e.exact.y)
        end
        local vias = {}
        if type(e.via) == "table" then
            for k = 1, #e.via do
                local v = e.via[k]
                if type(v) == "table" and v.mapID and v.x and v.y then
                    vias[#vias + 1] = intStr(v.mapID) .. ":" .. f1(v.x) .. ":" .. f1(v.y) .. ":" .. esc(v.title)
                end
            end
        end
        lines[#lines + 1] = NE.EXPORT_PREFIX .. keys[i] .. "|" .. (e.mapID and intStr(e.mapID) or "") .. "|" .. exact
            .. "|" .. table.concat(vias, ";") .. "|" .. esc(e.note)
    end
    return table.concat(lines, "\n"), #keys
end

local function splitPipes(s)
    local out, start = {}, 1
    while true do
        local i = string.find(s, "|", start, true)
        if not i then out[#out + 1] = string.sub(s, start); break end
        out[#out + 1] = string.sub(s, start, i - 1)
        start = i + 1
    end
    return out
end

local function validKey(k)
    return string.match(k, "^npc:%d+$") or string.match(k, "^quest:%d+$") or string.match(k, "^place:[%w_]+$")
        or string.match(k, "^spot:%d+:%d+:%d+$")
end

--- Import lines produced by NE.ExportUserOverrides (also several records glued on one chat line).
---@return number imported, number rejected
function NE.ImportUserOverrides(str)
    local text = tostring(str or "")
    -- WoW chat escapes a typed "|" as "||": un-double only chat-escaped payloads (keeps empty fields intact)
    if string.find(text, "WHERETO1||", 1, true) then text = string.gsub(text, "||", "|") end
    text = string.gsub(text, "WHERETO1|", "\nWHERETO1|")
    local uo = userOverrides()
    local n, bad = 0, 0
    for line in string.gmatch(text, "[^\r\n]+") do
        line = string.match(line, "^%s*(.-)%s*$")
        if string.sub(line, 1, #NE.EXPORT_PREFIX) == NE.EXPORT_PREFIX then
            local fld = splitPipes(string.sub(line, #NE.EXPORT_PREFIX + 1))
            local key = fld[1] or ""
            local e = { key = key, mapID = tonumber(fld[2]), updatedAt = nowStamp(), imported = true }
            local em, ex, ey = string.match(fld[3] or "", "^(%d+):([%d%.]+):([%d%.]+)$")
            if em then e.exact = { mapID = tonumber(em), x = tonumber(ex), y = tonumber(ey) } end
            local vias = {}
            for part in string.gmatch(fld[4] or "", "[^;]+") do
                local vm, vx, vy, vt = string.match(part, "^(%d+):([%d%.]+):([%d%.]+):?(.*)$")
                if vm then
                    vias[#vias + 1] = { mapID = tonumber(vm), x = tonumber(vx), y = tonumber(vy),
                        title = (vt ~= "" and unesc(vt)) or Lget("USER_ENTRANCE_TITLE", "Вход") }
                end
            end
            if #vias > 0 then e.via = vias end
            local note = string.match(unesc(fld[5] or ""), "^%s*(.-)%s*$")
            if note ~= "" then e.note = note end
            if string.sub(key, 1, 5) == "spot:" then
                local sm, sx, sy = string.match(key, "^spot:(%d+):(%d+):(%d+)$")
                if sm then e.spot = { mapID = tonumber(sm), x = tonumber(sx), y = tonumber(sy) } end
            end
            if validKey(key) and (e.exact or e.via or e.note) then
                uo[key] = e
                n = n + 1
            else
                bad = bad + 1
            end
        end
    end
    return n, bad
end

function NE.UserOverrideCount()
    local uo = db().userOverrides
    local n = 0
    if type(uo) == "table" then for _ in pairs(uo) do n = n + 1 end end
    return n
end

return NE
