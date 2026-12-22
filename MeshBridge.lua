-- Runtime bridge from WhereTo route steps to world-space minimap polylines.
local _, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local MB = { requestSeq = 0 }
WT.MeshBridge = MB
ns.MeshBridge = MB

local triedLoad = false
local axisSwapped = {}
local zoneBounds = {}
local deferredRoute, pendingSearch
local routeUpdated, targetZ, lastSearchOrigin, lastStrayCheck
local revision = 0

local TRANSPORT = { ship = true, zeppelin = true, tram = true, portal = true, ferry = true, skycutter = true }

local function publicValue(value)
    if type(_G.issecretvalue) == "function" then
        local ok, secret = pcall(_G.issecretvalue, value)
        if not ok or secret then return nil end
    end
    return value
end

local function safeCall(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok then return nil end
    return publicValue(a), publicValue(b), publicValue(c), publicValue(d)
end

local function isNumber(value)
    return type(value) == "number" and value > -math.huge and value < math.huge
end

local function installedEngine()
    if type(_G.WhereTo_NavEngine) == "table" then return _G.WhereTo_NavEngine, "WhereTo_Mesh" end
    if type(_G.Polestar_NavEngine) == "table" then return _G.Polestar_NavEngine, "Polestar_Nav" end
    if type(_G.ShortestPathForever_NavEngine) == "table" then return _G.ShortestPathForever_NavEngine, "ShortestPathForever" end
    return nil, "TravelGraph"
end

function MB.GetEngine()
    local engine, provider = installedEngine()
    if engine then return engine, provider end
    if triedLoad then return nil, "TravelGraph" end
    if type(_G.InCombatLockdown) == "function" and safeCall(_G.InCombatLockdown) then
        return nil, "TravelGraph"
    end
    triedLoad = true
    local addons = _G.C_AddOns
    if addons and type(addons.LoadAddOn) == "function" then
        local order = type(_G.Polestar) == "table"
            and { "Polestar_Nav", "WhereTo_Mesh", "ShortestPathForever" }
            or { "WhereTo_Mesh", "Polestar_Nav", "ShortestPathForever" }
        for i = 1, #order do
            pcall(addons.LoadAddOn, order[i])
            engine, provider = installedEngine()
            if engine then return engine, provider end
        end
    end
    return nil, "TravelGraph"
end

function MB.GetProviderName()
    local _, provider = installedEngine()
    if provider ~= "TravelGraph" then return provider end
    if not triedLoad and not (type(_G.InCombatLockdown) == "function" and safeCall(_G.InCombatLockdown)) then
        _, provider = MB.GetEngine()
    end
    return provider
end

function MB.ResetEngine()
    if MB.activeJob or pendingSearch then
        MB.requestSeq = MB.requestSeq + 1
        local search, job = pendingSearch, MB.activeJob
        deferredRoute, pendingSearch, MB.activeJob = nil, nil, nil
        if search and search.engine then
            if job and type(search.engine.Cancel) == "function" then pcall(search.engine.Cancel, job) end
            if search.coarse and type(search.engine.Cancel) == "function" then pcall(search.engine.Cancel, search.coarse) end
        end
    else
        deferredRoute = nil
    end
    MB.currentData = nil
    triedLoad = false
    axisSwapped = {}
    zoneBounds = {}
end

function MB.HasMesh(continentID)
    local engine = MB.GetEngine()
    return engine and safeCall(engine.Available, continentID) and true or false
end

local function getVectorXY(pos)
    return pos:GetXY()
end

local function vectorXY(pos)
    local kind = type(pos)
    if kind ~= "table" and kind ~= "userdata" then return nil end
    local x, y = safeCall(getVectorXY, pos)
    if not (isNumber(x) and isNumber(y)) and kind == "table" then
        x, y = publicValue(pos.x), publicValue(pos.y)
    end
    if isNumber(x) and isNumber(y) then return x, y end
end

local function nativeMapToWorld(mapID, xPct, yPct)
    local map = _G.C_Map
    if not map or type(map.GetWorldPosFromMapPos) ~= "function" then return nil end
    local pos = safeCall(_G.CreateVector2D, xPct / 100, yPct / 100)
    if not pos then return nil end
    local c, world = safeCall(map.GetWorldPosFromMapPos, mapID, pos)
    local x, y = vectorXY(world)
    if isNumber(c) and x then return c, x, y end
end

local function getBounds(mapID)
    local bounds = zoneBounds[mapID]
    if bounds ~= nil then return bounds end
    local c, top, left = nativeMapToWorld(mapID, 0, 0)
    if not c then return nil end
    local otherC, bottom, right = nativeMapToWorld(mapID, 100, 100)
    if not otherC then return nil end
    local centerC, centerX, centerY = nativeMapToWorld(mapID, 50, 50)
    if not centerC then return nil end

    -- Allow for rounding in the native world coordinates.
    local tolerance = 0.01
    if c ~= otherC or c ~= centerC or top == bottom or left == right
        or math.abs(top + (bottom - top) / 2 - centerX) > tolerance
        or math.abs(left + (right - left) / 2 - centerY) > tolerance then
        zoneBounds[mapID] = false
        return false
    end
    bounds = { c = c, top = top, left = left, bottom = bottom, right = right }
    zoneBounds[mapID] = bounds
    return bounds
end

function MB.MapToWorld(uiMapID, xPct, yPct)
    uiMapID, xPct, yPct = publicValue(uiMapID), publicValue(xPct), publicValue(yPct)
    if not (isNumber(uiMapID) and isNumber(xPct) and isNumber(yPct)) then return nil end
    local bounds = zoneBounds[uiMapID]
    if bounds then
        return bounds.c, bounds.top + (bounds.bottom - bounds.top) * (yPct / 100),
            bounds.left + (bounds.right - bounds.left) * (xPct / 100)
    end
    local c, x, y = nativeMapToWorld(uiMapID, xPct, yPct)
    if c and bounds == nil then getBounds(uiMapID) end
    return c, x, y
end

local function inMap(x, y)
    return x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100
end

function MB.WorldToMap(continentID, wx, wy, targetUiMapID)
    continentID, wx, wy = publicValue(continentID), publicValue(wx), publicValue(wy)
    targetUiMapID = publicValue(targetUiMapID)
    if not (isNumber(continentID) and isNumber(wx) and isNumber(wy)) then return nil end
    local map = _G.C_Map
    if map and type(map.GetMapPosFromWorldPos) == "function" then
        local world = safeCall(_G.CreateVector2D, wx, wy)
        if world then
            local mapID, pos = safeCall(map.GetMapPosFromWorldPos, continentID, world, targetUiMapID)
            local x, y = vectorXY(pos)
            if isNumber(mapID) and (not targetUiMapID or targetUiMapID == mapID) and x then
                x, y = x * 100, y * 100
                if inMap(x, y) then return x, y end
            end
        end
    end
    if not isNumber(targetUiMapID) then return nil end
    local bounds = getBounds(targetUiMapID)
    if bounds and bounds.c == continentID then
        local x = (wy - bounds.left) / (bounds.right - bounds.left) * 100
        local y = (wx - bounds.top) / (bounds.bottom - bounds.top) * 100
        if inMap(x, y) then return x, y end
    end
end

local function distanceSquared(x1, y1, x2, y2)
    local dx, dy = x2 - x1, y2 - y1
    return dx * dx + dy * dy
end

function MB.GetPlayerWorldPos()
    local u1, u2, z, instanceID = safeCall(_G.UnitPosition, "player")
    local hasUnitXY = isNumber(u1) and isNumber(u2)
    if not isNumber(z) or z == 0 then z = nil end
    if hasUnitXY and isNumber(instanceID) then
        local swap = axisSwapped[instanceID]
        if swap == true then return instanceID, u2, u1, z end
        if swap == false then return instanceID, u1, u2, z end
    end

    local map = _G.C_Map
    if not map then return nil end
    local mapID = safeCall(map.GetBestMapForUnit, "player")
    if not isNumber(mapID) then return nil end
    local pos = safeCall(map.GetPlayerMapPosition, mapID, "player")
    local x, y = vectorXY(pos)
    if not x then return nil end
    if not hasUnitXY then return MB.MapToWorld(mapID, x * 100, y * 100) end

    local c, world = safeCall(map.GetWorldPosFromMapPos, mapID, pos)
    local wx, wy = vectorXY(world)
    if not (isNumber(c) and wx) then return MB.MapToWorld(mapID, x * 100, y * 100) end
    if instanceID == c or instanceID == nil then
        local swap = axisSwapped[c]
        if swap == nil then
            local directMatches = distanceSquared(u1, u2, wx, wy) <= 10 * 10
            local reversedMatches = distanceSquared(u2, u1, wx, wy) <= 10 * 10
            if directMatches ~= reversedMatches then
                swap = reversedMatches
                axisSwapped[c] = swap
            end
        end
        if swap == true then return c, u2, u1, z end
        if swap == false then return c, u1, u2, z end
    end
    return c, wx, wy
end

local function classifyKind(kind)
    if kind == "flight" then return "flight" end
    if TRANSPORT[kind] then return "transport" end
    return "walk"
end

local function mapPoint(mapID, x, y, z)
    local c, wx, wy = MB.MapToWorld(mapID, x, y)
    if c then
        z = publicValue(z)
        return { c = c, x = wx, y = wy, z = isNumber(z) and z or nil }
    end
end

local function addLeg(legs, from, to, kind, later)
    if from and to and from.c == to.c then
        legs[#legs + 1] = { kind = kind, later = later, meshReady = false, points = { from, to } }
    end
end

local function fallbackRoute(steps, index, origin)
    local data = { legs = {} }
    local previous = origin
    for i = index, #steps do
        local step = steps[i]
        local point = mapPoint(step.mapID, step.x, step.y, step.z)
        if i == index and point then
            data.target = { c = point.c, x = point.x, y = point.y, title = step.title }
        end

        local kind = classifyKind(step.kind)
        local instant = step.kind == "hearth" or step.kind == "teleport"
        if not instant or step.toMapID then
            addLeg(data.legs, previous, point, kind, i > index)
        end
        previous = point
        if step.toMapID and (kind ~= "walk" or instant) then
            -- TravelGraph stores a departure waypoint and separate arrival coordinates.
            local arrival = mapPoint(step.toMapID, step.arriveX, step.arriveY)
            if not instant and step.kind ~= "portal" then
                addLeg(data.legs, point, arrival, kind, true)
            end
            previous = arrival
        end
    end
    return data
end

local function publish(data)
    if data then
        revision = revision + 1
        data.revision = revision
    end
    if type(routeUpdated) == "function" then routeUpdated(data) end
end

local function cancelJob(engine, job)
    if job and type(engine.Cancel) == "function" then pcall(engine.Cancel, job) end
end

local function beginRequest()
    local seq = MB.requestSeq + 1
    MB.requestSeq = seq
    local search, job = pendingSearch, MB.activeJob
    deferredRoute, pendingSearch, MB.activeJob = nil, nil, nil
    if search then
        cancelJob(search.engine, job)
        cancelJob(search.engine, search.coarse)
    end
    return seq
end

local function movementRestricted()
    return safeCall(_G.UnitOnTaxi, "player") or safeCall(_G.InCombatLockdown)
end

local function meshPoints(points, c)
    if type(points) ~= "table" or #points < 2 then return nil end
    local result = {}
    for i = 1, #points do
        local point = points[i]
        if type(point) ~= "table" then return nil end
        local x, y, z = publicValue(point.x), publicValue(point.y), publicValue(point.z)
        if not (isNumber(x) and isNumber(y)) then return nil end
        result[i] = { c = c, x = x, y = y, z = isNumber(z) and z or nil }
    end
    return result
end

local function startSearch(seq, engine, from, preview)
    local faction = safeCall(_G.UnitFactionGroup, "player") or "Alliance"
    if seq ~= MB.requestSeq or pendingSearch or not engine or type(engine.Find) ~= "function" then return end
    local data = MB.currentData
    local target, leg = data.target, data.legs[1]
    local c = target.c
    local to = { x = target.x, y = target.y, z = targetZ, reach = targetZ and 10 or nil }
    local opts = { profile = faction, style = "balanced" }
    local oldPoints, oldReady = leg.points, leg.meshReady
    local search = { engine = engine }
    pendingSearch = search
    lastSearchOrigin = from

    local function isCurrent()
        return seq == MB.requestSeq and pendingSearch == search
    end

    local function update(points)
        leg.points, leg.meshReady = points, true
        publish(data)
    end

    if preview and type(engine.FindCoarse) == "function" then
        local coarseDone = false
        local function coarseUpdated(points)
            if coarseDone or not isCurrent() then return end
            coarseDone, search.coarse = true, nil
            points = meshPoints(points, c)
            if points then update(points) end
        end
        local ok, job = pcall(engine.FindCoarse, c, from, to, coarseUpdated, opts)
        if ok and not coarseDone then
            if isCurrent() then search.coarse = job else cancelJob(engine, job) end
        end
    end
    if not isCurrent() then return end

    local fullDone = false
    local function finished(points)
        if not isCurrent() then return end
        fullDone, pendingSearch, MB.activeJob = true, nil, nil
        cancelJob(engine, search.coarse)
        if seq ~= MB.requestSeq then return end
        points = meshPoints(points, c)
        if points then
            update(points)
        elseif leg.points ~= oldPoints then
            leg.points, leg.meshReady = oldPoints, oldReady
            publish(data)
        end
    end

    local ok, job = pcall(engine.Find, c, from, to, finished, opts)
    if isCurrent() then
        if ok and job then MB.activeJob = job else finished(nil) end
    elseif ok and not fullDone then
        cancelJob(engine, job)
    end
end

local function activeLeg()
    local data = MB.currentData
    local leg = data and data.legs[1]
    if leg and not leg.later then return leg end
end

local function updateRoute(seq, steps, index, c, x, y, z)
    local origin = c and { c = c, x = x, y = y, z = z }
    local data = fallbackRoute(steps, index, origin)
    if seq ~= MB.requestSeq then return end
    MB.currentData = data
    local height = publicValue(steps[index] and steps[index].z)
    targetZ = isNumber(height) and height or nil

    local leg = activeLeg()
    local walking = leg and leg.kind == "walk"
    local restricted = walking and movementRestricted()
    deferredRoute = (not c or restricted) and { steps = steps, index = index, waitingForPosition = not c } or nil
    publish(data)
    if seq ~= MB.requestSeq then return end

    if walking and not restricted and MB.HasMesh(c) then
        startSearch(seq, MB.GetEngine(), { x = x, y = y, z = z }, true)
    end
end

function MB.RequestForRoute(route, onUpdated)
    local seq = beginRequest()
    if seq ~= MB.requestSeq then return end
    routeUpdated, targetZ, lastSearchOrigin, lastStrayCheck = onUpdated, nil, nil, nil
    local steps = route and route.steps
    if not steps or #steps == 0 then
        MB.currentData = nil
        publish(nil)
        return
    end
    updateRoute(seq, steps, route.activeIndex or 1, MB.GetPlayerWorldPos())
end

function MB.RetryDeferredRoute()
    local route = deferredRoute
    if not route or (not route.waitingForPosition and movementRestricted()) then return end
    local seq = MB.requestSeq
    local c, x, y, z = MB.GetPlayerWorldPos()
    if c and deferredRoute == route then
        updateRoute(seq, route.steps, route.index, c, x, y, z)
    end
end

function MB.GetCurrentData()
    return MB.currentData
end

local function closestSegment(points, x, y)
    local bestIndex, bestT, bestDistance = nil, nil, math.huge
    for i = 1, #points - 1 do
        local a, b = points[i], points[i + 1]
        local dx, dy = b.x - a.x, b.y - a.y
        local lengthSquared = dx * dx + dy * dy
        local t = 0
        if lengthSquared > 0 then
            t = ((x - a.x) * dx + (y - a.y) * dy) / lengthSquared
            t = math.max(0, math.min(1, t))
        end
        local distance = distanceSquared(x, y, a.x + t * dx, a.y + t * dy)
        if distance < bestDistance then bestIndex, bestT, bestDistance = i, t, distance end
    end
    return bestIndex, bestT, bestDistance
end

function MB.CheckStray(pc, px, py, now)
    local leg = activeLeg()
    if not leg or not leg.meshReady or pendingSearch then return end
    pc, px, py, now = publicValue(pc), publicValue(px), publicValue(py), publicValue(now)
    if pc ~= leg.points[1].c then return end
    if not (isNumber(px) and isNumber(py) and isNumber(now)) or movementRestricted() then return end
    if lastStrayCheck and now - lastStrayCheck < 1.5 then return end
    lastStrayCheck = now

    local _, _, distance = closestSegment(leg.points, px, py)
    if distance <= 28 * 28 then return end
    local origin = lastSearchOrigin
    if origin and distanceSquared(px, py, origin.x, origin.y) < 8 * 8 then return end

    local seq = MB.requestSeq
    if not MB.HasMesh(pc) then return end
    local c, _, _, z = MB.GetPlayerWorldPos()
    startSearch(seq, MB.GetEngine(), { x = px, y = py, z = c == pc and z or nil }, false)
end

function MB.GetNextPoint(pc, px, py, lookaheadYards)
    local leg = activeLeg()
    pc, px, py = publicValue(pc), publicValue(px), publicValue(py)
    if not leg or pc ~= leg.points[1].c or not (isNumber(px) and isNumber(py)) then return nil end
    local points = leg.points
    local index, t = closestSegment(points, px, py)
    lookaheadYards = publicValue(lookaheadYards)
    local remaining = isNumber(lookaheadYards) and math.max(0, lookaheadYards) or 20
    for i = index, #points - 1 do
        local a, b = points[i], points[i + 1]
        local length = math.sqrt(distanceSquared(a.x, a.y, b.x, b.y))
        local available = length * (1 - t)
        if length > 0 and remaining <= available then
            local fraction = t + remaining / length
            return a.x + (b.x - a.x) * fraction, a.y + (b.y - a.y) * fraction
        end
        remaining, t = remaining - available, 0
    end
    local last = points[#points]
    return last.x, last.y
end
