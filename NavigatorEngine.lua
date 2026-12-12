-- NavigatorEngine.lua — WhereTo v1.0.0
-- Единый планировщик: свободный текст / быстрые кнопки / клик по квесту / клик по месту / `/ai <запрос>`
--   TextSearch (разбор) + ServiceFinder (QuestieDB) + TravelGraph (маршрут) + C_QuestLog
--   → результат (карточка маршрута) → TomTomBridge (стрелка сразу).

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
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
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
                return { mapID = 1455, x = 27.6, y = 47.8, zoneName = "Старый Стальгорн", inInstance = true, stale = true }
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

--- Current player position {mapID, x, y, zoneName, stale, inInstance}.
--- Multi-tier cascade so indoor tunnels, Deeprun Tram, dungeons, and instances NEVER fail with nil!
function NE.GetPlayerPos()
    local TG = WT.TravelGraph
    local mapID = C_Map and C_Map.GetBestMapForUnit and safeCall(C_Map.GetBestMapForUnit, "player")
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

--- Make a full route result towards a point using the travel graph.
local function routeToPoint(ctx, point, title, note)
    local TG = WT.TravelGraph
    local target = { mapID = point.mapID, x = point.x, y = point.y, title = title, note = note }
    local route = TG.Route(ctx.pos, target, { faction = ctx.faction, level = ctx.level })
    if not route then
        return { steps = { { mapID = point.mapID, x = TG.Round1(point.x), y = TG.Round1(point.y), title = title, note = note,
            zoneName = TG.ZoneName(point.mapID), final = true, index = 1 } }, notes = {} }
    end
    return route
end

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
    if res.yards then head = head .. " · " .. yardsText(res.yards) end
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
    if not p then return { ok = false, message = "Неизвестное место." } end
    if not ctx.pos then return { ok = false, message = "Не удалось определить твою позицию." } end
    local route, err = TG.RouteToPlace(key, ctx.pos, { faction = ctx.faction, level = ctx.level })
    if not route then return { ok = false, message = "Маршрут не найден: " .. tostring(err) } end
    local res = {
        kind = "place", placeKey = key, title = TG.PlaceTitle(p), steps = route.steps, notes = route.notes,
    }
    if p.kind == "dungeon" and p.lvlMin then
        res.subtitleExtra = fmt((WT.L and WT.L.DUNGEON_LVL_FMT) or "подземелье %d–%d ур.", p.lvlMin, p.lvlMax or p.lvlMin)
    end
    if (WT.isRU ~= false) and p.note and #route.steps > 0 then route.steps[#route.steps].note = route.steps[#route.steps].note or p.note end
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
    local res
    if best.sameMap then
        res = { steps = { { mapID = best.mapID, x = TG.Round1(best.x), y = TG.Round1(best.y), title = title,
            note = SF.CATEGORY_LABEL[category], zoneName = TG.ZoneName(best.zoneMap or best.mapID), final = true, index = 1 } },
            notes = {}, yards = best.yards }
    else
        res = routeToPoint(ctx, best, title, SF.CATEGORY_LABEL[category])
    end
    res.kind = "service"
    res.category = category
    res.title = title
    res.npcId = best.npcId
    res.alternatives = {}
    for i = 2, math.min(#points, 4) do
        local p = points[i]
        res.alternatives[#res.alternatives + 1] = {
            label = fmt("%s (%s)", p.label or "?", p.sameMap and yardsText(p.yards) or TG.ZoneName(p.zoneMap or p.mapID)),
            point = p, category = category,
        }
    end
    if best.viaInn then res.notes[#res.notes + 1] = (WT.L and WT.L.NOTE_MAILBOX_INN) or "Почтовый ящик стоит у входа в таверну." end
    return finish(res, ctx)
end

--- Route to an arbitrary point (alternatives, NPC search results).
function NE.RouteToPointResult(point, title, ctx, kind)
    ctx = ctx or NE.Context()
    local TG = WT.TravelGraph
    local res
    if point.sameMap or (ctx.pos and (TG.ResolveMap(ctx.pos.mapID) or ctx.pos.mapID) == (TG.ResolveMap(point.mapID) or point.mapID)) then
        res = { steps = { { mapID = point.mapID, x = TG.Round1(point.x), y = TG.Round1(point.y), title = title,
            zoneName = TG.ZoneName(point.mapID), final = true, index = 1, note = point.objLabel } }, notes = {}, yards = point.yards }
    else
        res = routeToPoint(ctx, point, title, point.objLabel)
    end
    res.kind = kind or "npc"
    res.title = title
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

    local res = NE.RouteToPointResult(best, stepTitle, ctx, "quest")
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
            local mark = ob.finished and "✓ " or ""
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
            local best = found[1]
            local title = tostring(best.label)
            if best.sub and best.sub ~= "" then title = title .. " <" .. best.sub .. ">" end
            local res = NE.RouteToPointResult(best, title, ctx, "npc")
            res.alternatives = {}
            for i = 2, #found do
                res.alternatives[#res.alternatives + 1] = { label = tostring(found[i].label), point = found[i] }
            end
            if best.friendly == false then res.notes[#res.notes + 1] = (WT.L and WT.L.NOTE_HOSTILE_NPC) or "Враждебный NPC." end
            if (best.spawnCount or 1) > 1 then res.notes[#res.notes + 1] = fmt((WT.L and WT.L.NOTE_SPAWNS_FMT) or "Точек появления: %d", best.spawnCount) end
            return res, 2 + (best.score or 0) * 0.5
        end
    end
    if topPlace then return placeResultWithAlts(placeMatches, ctx, originNote), 1 + topPlace.score end
    return nil, 0
end

local PREFIX_NOUNS = {
    ["город"] = true, ["деревня"] = true, ["лагерь"] = true,
    ["крепость"] = true, ["остров"] = true, ["район"] = true,
    ["city"] = true, ["town"] = true, ["village"] = true, ["camp"] = true,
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
        local title = alt.label
        if alt.category then title = serviceTitle(alt.point, alt.category) end
        local res = NE.RouteToPointResult(alt.point, title, ctx, alt.category and "service" or "npc")
        if res.ok and not opts.noArrow then NE.Apply(res, ctx) end
        return res
    end
    return { ok = false, message = "?" }
end

--- Custom `/wtway` (`/kudaway`) "#1438 44.6 58.9 Title; ..."` import.
function NE.ImportWay(raw)
    local steps = {}
    local TG = WT.TravelGraph
    raw = tostring(raw or "")
    local curMap = nil
    local pos = NE.GetPlayerPos()
    if pos then curMap = pos.mapID end
    for part in string.gmatch(raw, "[^;]+") do
        local m, x, y, title = string.match(part, "^%s*#(%d+)%s+([%d%.]+)[%s,]+([%d%.]+)%s*(.-)%s*$")
        if not m then
            x, y, title = string.match(part, "^%s*([%d%.]+)[%s,]+([%d%.]+)%s*(.-)%s*$")
            m = curMap
        end
        if m and x and y then
            m = tonumber(m)
            steps[#steps + 1] = { mapID = m, x = tonumber(x), y = tonumber(y), title = (title and title ~= "") and title or ("Точка " .. (#steps + 1)),
                zoneName = TG.ZoneName(m), index = #steps + 1 }
        end
    end
    if #steps == 0 then return { ok = false, message = (WT.L and WT.L.ERR_WAY_FORMAT) or "Format: /wtway #mapID x y Title" } end
    local res = finish({ kind = "way", title = steps[#steps].title, steps = steps, notes = {} }, nil)
    NE.Apply(res)
    return res
end

return NE
