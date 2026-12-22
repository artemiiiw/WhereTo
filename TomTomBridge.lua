-- TomTomBridge.lua — WhereTo v1.1.0
-- Чистое управление точками TomTom и стрелкой CrazyArrow:
--  * удаляет только свои старые точки перед новым маршрутом;
--  * многошаговый маршрут с автопереключением при смене зоны и при прибытии в точку;
--  * запасной вариант без TomTom — штатная метка Blizzard (C_Map.SetUserWaypoint + C_SuperTrack).

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local TB = {}
WT.TomTomBridge = TB
ns.TomTomBridge = TB

TB.FROM = "WhereTo"
TB.DISTANCE = 15
TB.activeOurUids = {}
TB.currentRoute = nil
TB.listeners = {}
local arriveListeners = {}
local activePinToken

local function msg(text)
    if WT.Print then WT.Print(text) elseif DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage(text) end
end

function TB.HasTomTom()
    local T = _G.TomTom
    return type(T) == "table" and type(T.AddWaypoint) == "function"
end

local function db()
    _G.WhereToDB = _G.WhereToDB or {}
    return _G.WhereToDB
end

--- Remove every TomTom waypoint we created (never touches the user's own pins).
function TB.ClearOurWaypoints()
    activePinToken = nil
    local T = _G.TomTom
    if T and T.RemoveWaypoint then
        for i = #TB.activeOurUids, 1, -1 do
            pcall(T.RemoveWaypoint, T, TB.activeOurUids[i])
        end
        TB.activeOurUids = {}
    end
    if TB.usedBlizzard and C_Map and C_Map.ClearUserWaypoint then
        pcall(C_Map.ClearUserWaypoint)
        TB.usedBlizzard = false
    end
end

local function fmt1(v) return string.format("%.1f", tonumber(v) or 0) end
TB.fmt1 = fmt1

-- "flight": the arrow stays locked on the departure flight master while talking to him / flying (UnitOnTaxi)
-- and jumps to the arrival zone step on landing (OnZoneChanged).
local WAIT_KINDS = { ship = true, zeppelin = true, tram = true, portal = true, ferry = true, skycutter = true, elevator = true, flight = true }
TB.WAIT_KINDS = WAIT_KINDS

--- Place one waypoint. crazy=true points the arrow at it.
local function placeWaypoint(step, crazy, index)
    if not step or not step.mapID or not step.x or not step.y then return nil end
    local title = step.title or "Цель"
    local r = TB.currentRoute
    local nextStep = (r and index and r.steps) and r.steps[index + 1] or nil
    local crossZoneHop = (nextStep ~= nil and nextStep.mapID ~= step.mapID)
    -- Lock pin ONLY on transport docks/portals where you wait in place; overland "walk" borders auto-advance on arrival!
    local lockOnDock = crossZoneHop and (WAIT_KINDS[step.kind] == true)
    local arriveDist = (crossZoneHop and not lockOnDock) and 22 or TB.DISTANCE
    local clearDist = lockOnDock and 0 or arriveDist
    if TB.HasTomTom() then
        local T = _G.TomTom
        local token = {}
        local opts = {
            title = title, persistent = false, minimap = true, world = true, crazy = crazy and true or false,
            cleardistance = clearDist, arrivaldistance = arriveDist, from = TB.FROM, silent = true,
        }
        -- Arrival callback: advance same-map steps AND overland zone borders (ignore initial tick where lastdistance==nil and taxi flights).
        if crazy and not lockOnDock and T.DefaultCallbacks then
            local ok, cbs = pcall(T.DefaultCallbacks, T, opts)
            if ok and type(cbs) == "table" then
                cbs.distance = cbs.distance or {}
                local orig = cbs.distance[arriveDist]
                cbs.distance[arriveDist] = function(event, uid, range, distance, lastdistance, ...)
                    if activePinToken ~= token then return end
                    if orig then pcall(orig, event, uid, range, distance, lastdistance, ...) end
                    if activePinToken ~= token or lastdistance == nil or TB.currentRoute ~= r then return end
                    if type(UnitOnTaxi) == "function" and UnitOnTaxi("player") then return end
                    TB.OnArrive(index)
                end
                opts.callbacks = cbs
            end
        end
        local ok, uid = pcall(T.AddWaypoint, T, step.mapID, step.x / 100, step.y / 100, opts)
        if ok and uid then
            TB.activeOurUids[#TB.activeOurUids + 1] = uid
            if crazy then
                activePinToken = token
                if T.SetCrazyArrow then pcall(T.SetCrazyArrow, T, uid, arriveDist, title) end
            end
            return uid
        end
        return nil
    end
    -- Blizzard fallback (only for the arrow target)
    if crazy and C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
        local ok = pcall(function()
            C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(step.mapID, step.x / 100, step.y / 100))
            if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
        end)
        if ok then TB.usedBlizzard = true; return "blizzard" end
    end
    return nil
end

local function notify()
    for i = 1, #TB.listeners do pcall(TB.listeners[i], TB.currentRoute) end
end
function TB.AddListener(fn) TB.listeners[#TB.listeners + 1] = fn end
function TB.AddArriveListener(fn) arriveListeners[#arriveListeners + 1] = fn end

local function nowSec()
    if type(time) == "function" then return time() end
    return (os and os.time and os.time()) or 0
end
--- Saved routes older than this are dropped on login instead of resurrecting a stale arrow
--- that fights with the guide arrow (Polestar) — e.g. an old "Починка" target in another zone.
TB.RESTORE_MAX_AGE = 30 * 60

local function save()
    local d = db()
    if TB.currentRoute then
        d.activeRoute = { steps = TB.currentRoute.steps, activeIndex = TB.currentRoute.activeIndex, title = TB.currentRoute.title, savedAt = nowSec() }
    else
        d.activeRoute = nil
    end
end

local function stepIndexForMap(steps, mapID, from)
    if not mapID then return nil end
    local TG = WT.TravelGraph
    local resolved = TG and TG.ResolveMap(mapID) or mapID
    for i = from or 1, #steps do
        local m = steps[i].mapID
        if m == mapID or m == resolved then return i end
    end
    return nil
end

--- Determine the active step for the player's current map (first step on that map, else 1).
function TB.ActiveIndexFor(steps, mapID)
    return stepIndexForMap(steps, mapID, 1) or 1
end

--- Set a whole route. steps = {{mapID,x,y,title,zoneName,note}, ...}
function TB.SetRoute(steps, autoSetFirst, meta)
    TB.ClearOurWaypoints()
    if type(steps) ~= "table" or #steps == 0 then
        TB.currentRoute = nil
        save()
        notify()
        return nil
    end
    local mapID = meta and meta.playerMapID
    local idx = (meta and meta.activeIndex) or TB.ActiveIndexFor(steps, mapID)
    if idx > #steps then idx = #steps end
    TB.currentRoute = { steps = steps, activeIndex = idx, title = meta and meta.title }
    if autoSetFirst ~= false then
        placeWaypoint(steps[idx], true, idx)
    end
    save()
    notify()
    return idx
end

--- Point the arrow at a specific step (the [Стрелка] button on a row).
function TB.SetSingleStep(index)
    local r = TB.currentRoute
    if not r or not r.steps[index] then return false end
    TB.ClearOurWaypoints()
    r.activeIndex = index
    placeWaypoint(r.steps[index], true, index)
    save()
    notify()
    return true
end

--- All route pins on the map at once, arrow kept on the active step.
function TB.SetAllRouteWaypoints()
    local r = TB.currentRoute
    if not r then return false end
    TB.ClearOurWaypoints()
    for i = 1, #r.steps do
        if i ~= r.activeIndex then placeWaypoint(r.steps[i], false, i) end
    end
    placeWaypoint(r.steps[r.activeIndex], true, r.activeIndex)
    return true
end

local function announce(r)
    local s = r.steps[r.activeIndex]
    local fmtStr = (WT.L and WT.L.ROUTE_STEP_ANNOUNCE) or "Маршрут (шаг %d/%d): %s [%s, %s]"
    local text = ((WT.ICON_TEXT and (WT.ICON_TEXT .. " ")) or "") .. string.format(fmtStr, r.activeIndex, #r.steps, tostring(s.title or ""), fmt1(s.x), fmt1(s.y))
    msg("|cFF33FF66" .. text .. "|r")
end

local function advanceTo(j)
    local r = TB.currentRoute
    if not r or not r.steps[j] then return false end
    TB.ClearOurWaypoints()
    r.activeIndex = j
    placeWaypoint(r.steps[j], true, j)
    save()
    announce(r)
    notify()
    return true
end

--- Zone changed: jump forward to the first later step on the new map.
function TB.OnZoneChanged(mapID)
    local r = TB.currentRoute
    if not r or not mapID then return false end
    local j = stepIndexForMap(r.steps, mapID, r.activeIndex + 1)
    if j and j > r.activeIndex then return advanceTo(j) end
    return false
end

--- Arrived at the active step's point: go to the next one.
function TB.OnArrive(index)
    local r = TB.currentRoute
    if not r or index ~= r.activeIndex then return false end
    if r.activeIndex < #r.steps then
        return advanceTo(r.activeIndex + 1)
    end
    local af = (WT.L and WT.L.ARRIVED_FMT) or "Ты на месте: %s"
    msg("|cFF33FF66" .. (WT.ICON_TEXT or "") .. " " .. string.format(af, tostring(r.steps[r.activeIndex].title)) .. "|r")
    local handled = false
    for i = 1, #arriveListeners do
        local ok, result = pcall(arriveListeners[i], r)
        if ok and result then handled = true end
    end
    return handled
end

function TB.ClearRoute()
    TB.ClearOurWaypoints()
    TB.currentRoute = nil
    save()
    notify()
end

local function migrateForeverSavedRoute(saved, playerMapID, idx)
    local TG = WT.TravelGraph
    if not TG or not TG.IsForeverMapLayout or not TG.IsForeverMapLayout() then
        return saved.steps, idx, false
    end
    local steps = saved.steps
    local migrated = {}
    local changed = false
    local ru = (WT.isRU ~= false)
    local pos = (WT.Engine and WT.Engine.GetPlayerPos and WT.Engine.GetPlayerPos()) or nil
    if not pos and playerMapID then pos = { mapID = playerMapID } end

    for i = 1, #steps do
        local s = steps[i]
        if type(s) == "table" then
            if s.mapID == 1453 and s.toMapID == 1429 and type(s.x) == "number"
                and math.abs(s.x - 60.5) < 1.0 and math.abs((s.y or 0) - 89.5) < 1.0 then
                s.x = 73.8
                s.y = 91.8
                s.note = ru
                    and "Пройди на юго-восток по мосту со статуями (Аллея Героев) через главные ворота в Элвиннский лес."
                    or "Cross the Valley of Heroes statue bridge southeast through the Main Gates into Elwynn Forest."
                changed = true

                local prev = migrated[#migrated]
                local hasArch = prev and prev.mapID == 1453 and type(prev.x) == "number"
                    and math.abs(prev.x - 65.8) < 1.5 and math.abs((prev.y or 0) - 78.4) < 1.5
                if not hasArch and type(TG.AppendVias) == "function" then
                    local vias = {
                        {
                            mapID = 1453,
                            x = 65.8,
                            y = 78.4,
                            title_ru = "Арка выхода на Аллею Героев",
                            title_en = "Valley of Heroes Exit Archway",
                            note_ru = "Выйди из Торгового квартала на юго-восток через арку между двумя башнями на мост Аллеи Героев.",
                            note_en = "Exit the Trade District southeast through the archway between the two towers onto the Valley of Heroes bridge.",
                        },
                    }
                    local pre = {}
                    TG.AppendVias(pre, vias, pos, 1453, 73.8, 91.8)
                    if #pre > 0 then
                        local insertPos = #migrated + 1
                        migrated[insertPos] = pre[1]
                        if insertPos < idx then idx = idx + 1 end
                    end
                end
            elseif s.mapID == 1429 and s.toMapID == 1433 and type(s.arriveX) == "number"
                and math.abs(s.arriveX - 8.0) < 0.5 and math.abs((s.arriveY or 0) - 72.0) < 0.5 then
                s.arriveX = 3.0
                changed = true
            elseif s.mapID == 1433 and type(s.x) == "number"
                and math.abs(s.x - 27.0) < 0.5 and math.abs((s.y or 0) - 45.0) < 0.5 then
                s.x = 21.9
                changed = true
            end
            migrated[#migrated + 1] = s
        end
    end

    if changed then
        if type(TG.FinalizeSteps) == "function" then
            TG.FinalizeSteps(migrated)
        else
            for i = 1, #migrated do migrated[i].index = i end
        end
    end
    return migrated, idx, changed
end

--- Restore an unfinished route after login/reload (arrow re-placed on the saved step).
function TB.RestoreSaved(playerMapID)
    local saved = db().activeRoute
    if type(saved) ~= "table" or type(saved.steps) ~= "table" or #saved.steps == 0 then return false end
    local age = type(saved.savedAt) == "number" and (nowSec() - saved.savedAt) or nil
    if not age or age < 0 or age > TB.RESTORE_MAX_AGE then
        db().activeRoute = nil
        return false
    end
    local idx = saved.activeIndex or 1
    local steps, newIdx, changed = migrateForeverSavedRoute(saved, playerMapID, idx)
    if changed then
        saved.steps = steps
        idx = newIdx
    end
    local j = stepIndexForMap(steps, playerMapID, idx)
    if j then idx = j end
    TB.SetRoute(steps, true, { activeIndex = idx, title = saved.title })
    return true
end

function TB.GetActiveStep()
    local r = TB.currentRoute
    if not r then return nil end
    return r.steps[r.activeIndex], r.activeIndex, #r.steps
end

return TB
