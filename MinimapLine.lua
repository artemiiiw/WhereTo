local _, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local MAX_SEGMENTS = 220
local ML = { MAX_SEGMENTS = MAX_SEGMENTS }
WT.MinimapLine = ML
ns.MinimapLine = ML

local OUTDOOR = { [0] = 233.3, 200, 166.7, 133.3, 100, 66.7 }
local INDOOR = { [0] = 150, 120, 90, 60, 40, 25 }
local COLORS = {
    walk = { 0.10, 0.95, 0.72 },
    flight = { 0.35, 0.80, 1.00 },
    transport = { 1.00, 0.78, 0.22 },
}
local ARROW_RADIUS, RIM_INSET = 7, 3
local OUTLINE_THICKNESS = 5.0
local ADVANCE_DISTANCE_SQUARED = 55 * 55
local UPDATE_INTERVAL = 0.05
local EPSILON = 1e-6

local pool = {}
local routeData
local progressPoints, progressRevision
local progressIndex, progressFraction = 1, 0
local drawnSegments, drawLimit = 0, MAX_SEGMENTS
local elapsed, lastRefresh = 0, nil
local refresh

local function call(fn, ...)
    if type(fn) == "function" then
        local ok, a, b, c = pcall(fn, ...)
        if ok then return a, b, c end
    end
    return nil
end

local function invokeMethod(object, name, ...)
    local method = object and object[name]
    if type(method) ~= "function" then return false end
    method(object, ...)
    return true
end

local function tryMethod(object, name, ...)
    return call(invokeMethod, object, name, ...)
end

local function readable(value)
    local isSecret = _G.issecretvalue or _G.IsSecret
    if type(isSecret) ~= "function" then return value end
    local ok, secret = pcall(isSecret, value)
    if ok and not secret then return value end
    return nil
end

local function number(value)
    value = readable(value)
    if type(value) == "number" and value > -math.huge and value < math.huge then
        return value
    end
end

local function settings()
    local db = _G.WhereToDB
    if type(db) == "table" then return db end
end

local function save(key, value)
    local db = settings()
    if not db then
        db = {}
        _G.WhereToDB = db
    end
    db[key] = value
end

function ML.IsEnabled()
    local db = settings()
    return not db or db.lineEnabled ~= false
end

function ML.GetStyle()
    local db = settings()
    return db and db.lineStyle == "dots" and "dots" or "line"
end

function ML.GetViewRadius()
    local api = _G.C_Minimap
    local radius = number(call(api and api.GetViewRadius))
    if radius and radius > 0 then return radius end

    local minimap = _G.Minimap
    local zoom = type(minimap) == "table" and number(call(minimap.GetZoom, minimap)) or nil
    local indoors = readable(call(_G.IsIndoors))
    if indoors == nil and zoom then
        local insideZoom = tonumber(readable(call(_G.GetCVar, "minimapInsideZoom")))
        local outsideZoom = tonumber(readable(call(_G.GetCVar, "minimapZoom")))
        indoors = zoom == insideZoom and zoom ~= outsideZoom
    end
    local diameters = indoors and INDOOR or OUTDOOR
    return (diameters[zoom] or diameters[0]) / 2
end

local function onUpdate(_, delta)
    if not routeData then return end
    elapsed = elapsed + delta
    if elapsed >= UPDATE_INTERVAL then
        elapsed = 0
        WT.MeshBridge.RetryDeferredRoute()
        if ML.IsEnabled() then refresh(true, true) end
    end
end

function ML.Init()
    local minimap, createFrame = _G.Minimap, _G.CreateFrame
    if type(minimap) ~= "table" or type(minimap.GetWidth) ~= "function"
        or type(createFrame) ~= "function" then
        return false
    end
    if ML.driver then return true end

    if not ML.overlay then
        local overlay = call(createFrame, "Frame", nil, minimap)
        local level = (number(call(minimap.GetFrameLevel, minimap)) or 1) + 4
        if not tryMethod(overlay, "SetAllPoints", minimap)
            or not tryMethod(overlay, "SetFrameLevel", level)
            or not tryMethod(overlay, "EnableMouse", false) then
            return false
        end
        ML.overlay = overlay
    end

    local driver = call(createFrame, "Frame", nil, ML.overlay)
    if not tryMethod(driver, "EnableMouse", false)
        or not tryMethod(driver, "SetScript", "OnUpdate", onUpdate) then
        return false
    end
    ML.driver = driver
    return true
end

local function hidePair(pair)
    local outlineHidden = tryMethod(pair.outline, "Hide")
    local coreHidden = tryMethod(pair.core, "Hide")
    -- A nil visibility means both strokes must be hidden before reuse.
    pair.visible = nil
    pair.stroke = nil
    if outlineHidden and coreHidden then
        pair.visible = false
        return true
    end
    return false
end

local function acquirePair(index)
    local pair = pool[index]
    if not pair then
        pair = {}
        pool[index] = pair
    end

    local overlay = ML.overlay
    if not pair.outline then
        pair.outline = call(overlay.CreateLine, overlay, nil, "ARTWORK", nil, -1)
    end
    if not pair.core then
        pair.core = call(overlay.CreateLine, overlay, nil, "ARTWORK", nil, 0)
    end
    if pair.visible == nil and not hidePair(pair) then return nil end
    return pair
end

local function placeLine(line, x1, y1, x2, y2, r, g, b, a, thickness)
    return tryMethod(line, "SetStartPoint", "CENTER", ML.overlay, x1, y1)
        and tryMethod(line, "SetEndPoint", "CENTER", ML.overlay, x2, y2)
        and tryMethod(line, "SetColorTexture", r, g, b, a)
        and tryMethod(line, "SetThickness", thickness)
end

local function drawSegment(stroke, x1, y1, x2, y2)
    local index = drawnSegments + 1
    local pair = acquirePair(index)
    if not pair then
        drawLimit = drawnSegments
        return
    end

    local color, alpha = stroke.color, stroke.alpha
    local positioned = placeLine(pair.outline, x1, y1, x2, y2, 0.02, 0.05, 0.08, alpha, OUTLINE_THICKNESS)
        and placeLine(pair.core, x1, y1, x2, y2, color[1], color[2], color[3], alpha, stroke.thickness)
    if not positioned or (not pair.visible
        and not (tryMethod(pair.outline, "Show") and tryMethod(pair.core, "Show"))) then
        hidePair(pair)
        drawLimit = drawnSegments
        return
    end
    pair.visible = true
    pair.x1, pair.y1, pair.x2, pair.y2 = x1, y1, x2, y2
    pair.stroke = stroke
    drawnSegments = index
end

-- Clip the distance interval of an edge against one pair of Liang-Barsky boundaries.
local function clipAxis(first, last, origin, direction, extent)
    if direction == 0 then
        if math.abs(origin) <= extent then return first, last end
        return nil
    end
    local a, b = (-extent - origin) / direction, (extent - origin) / direction
    if a > b then a, b = b, a end
    return math.max(first, a), math.min(last, b)
end

local function circleInterval(x, y, ux, uy, radius, halfWidth)
    local perpendicular = x * uy - y * ux
    -- A flat-ended stroke intersects the circle at the nearest point across its width.
    if halfWidth then perpendicular = math.max(0, math.abs(perpendicular) - halfWidth) end
    local reachSquared = radius * radius - perpendicular * perpendicular
    if reachSquared < 0 then return nil end
    local middle = -(x * ux + y * uy)
    local reach = math.sqrt(reachSquared)
    return middle - reach, middle + reach
end

local function drawInterval(stroke, phase, x, y, ux, uy, first, last)
    if last - first <= EPSILON or drawnSegments >= drawLimit then return end
    local period = stroke.period
    if not period then
        drawSegment(stroke, x + ux * first, y + uy * first, x + ux * last, y + uy * last)
        return
    end

    -- Carry the phase across bends and hidden portions of the polyline.
    local dashStart = first - (phase + first) % period
    while dashStart < last and drawnSegments < drawLimit do
        local a = math.max(first, dashStart)
        local b = math.min(last, dashStart + stroke.dashLength)
        if b - a > EPSILON then
            drawSegment(stroke, x + ux * a, y + uy * a, x + ux * b, y + uy * b)
        end
        dashStart = dashStart + period
    end
end

local function drawEdge(view, stroke, phase, x, y, endX, endY)
    local dx, dy = endX - x, endY - y
    local length = math.sqrt(dx * dx + dy * dy)
    if length <= EPSILON then return phase end
    local ux, uy = dx / length, dy / length
    local first, last

    if view.square then
        first, last = clipAxis(0, length, x, ux, view.rimX)
        if first then first, last = clipAxis(first, last, y, uy, view.rimY) end
    else
        first, last = circleInterval(x, y, ux, uy, view.rimX)
        if first then first, last = math.max(0, first), math.min(length, last) end
    end

    if first and first < last then
        local cutFirst, cutLast = circleInterval(x, y, ux, uy, ARROW_RADIUS, OUTLINE_THICKNESS / 2)
        if cutFirst and cutFirst < cutLast and cutFirst < last and cutLast > first then
            drawInterval(stroke, phase, x, y, ux, uy, first, math.min(last, cutFirst))
            drawInterval(stroke, phase, x, y, ux, uy, math.max(first, cutLast), last)
        else
            drawInterval(stroke, phase, x, y, ux, uy, first, last)
        end
    end
    return stroke.period and (phase + length) % stroke.period or 0
end

local function project(view, wx, wy)
    local east, north = view.wy - wy, wx - view.wx
    local c, s = view.cosine, view.sine
    local rx, ry = east * c + north * s, -east * s + north * c
    return rx * view.scale, ry * view.scale
end

local function advance(view, points)
    local bestDistance
    local bestIndex, bestFraction = progressIndex, progressFraction
    -- Search only the remaining path so GPS movement cannot restore a walked segment.
    for i = progressIndex, #points - 1 do
        local a, b = points[i], points[i + 1]
        if a.c == view.continent and b.c == view.continent then
            local dx, dy = b.x - a.x, b.y - a.y
            local lengthSquared = dx * dx + dy * dy
            local fraction = 0
            if lengthSquared > 0 then
                fraction = ((view.wx - a.x) * dx + (view.wy - a.y) * dy) / lengthSquared
            end
            local minimum = i == progressIndex and progressFraction or 0
            fraction = math.max(minimum, math.min(1, fraction))
            local offsetX, offsetY = a.x + dx * fraction - view.wx, a.y + dy * fraction - view.wy
            local distanceSquared = offsetX * offsetX + offsetY * offsetY
            if distanceSquared <= ADVANCE_DISTANCE_SQUARED
                and (not bestDistance or distanceSquared < bestDistance) then
                bestDistance, bestIndex, bestFraction = distanceSquared, i, fraction
            end
        end
    end
    progressIndex, progressFraction = bestIndex, bestFraction
    return bestDistance ~= nil
end

local function drawLeg(view, leg, active, dots)
    local points = leg.points
    if not points or #points < 2 then return end

    local stroke = {
        color = COLORS[leg.kind] or COLORS.walk,
        alpha = leg.later and 0.40 or 0.95,
        thickness = dots and 3.5 or 3.0,
    }
    if dots then
        stroke.period, stroke.dashLength = 8.5, 2.5
    elseif leg.kind == "flight" then
        stroke.period, stroke.dashLength = 12, 7
    end

    local index, phase = 1, 0
    local x, y
    if active then
        local joinPlayer = advance(view, points)
        index = progressIndex
        local a, b = points[index], points[index + 1]
        if a.c == view.continent and b.c == view.continent then
            local wx = a.x + (b.x - a.x) * progressFraction
            local wy = a.y + (b.y - a.y) * progressFraction
            x, y = project(view, wx, wy)
            if joinPlayer then phase = drawEdge(view, stroke, phase, 0, 0, x, y) end
            index = index + 1
        end
    end

    for i = index, #points do
        if drawnSegments >= drawLimit then break end
        local point = points[i]
        if point.c == view.continent then
            local nextX, nextY = project(view, point.x, point.y)
            if x then phase = drawEdge(view, stroke, phase, x, y, nextX, nextY) end
            x, y = nextX, nextY
        else
            x, y, phase = nil, nil, 0
        end
    end
end

local function makeView(minimap)
    local bridge = WT.MeshBridge
    local continent, wx, wy = call(bridge and bridge.GetPlayerWorldPos)
    continent, wx, wy = number(continent), number(wx), number(wy)
    if not continent or not wx or not wy then return nil end

    local width = number(call(minimap.GetWidth, minimap)) or 140
    local height = number(call(minimap.GetHeight, minimap)) or 140
    local half = math.min(width, height) / 2
    if half <= RIM_INSET then return nil end

    local facing = 0
    if readable(call(_G.GetCVar, "rotateMinimap")) == "1" then
        local api = _G.C_Minimap
        if not readable(call(api and api.IsRotateMinimapIgnored)) then
            facing = number(call(_G.GetPlayerFacing)) or 0
        end
    end
    local square = readable(call(_G.GetMinimapShape)) == "SQUARE"
    return {
        continent = continent, wx = wx, wy = wy,
        cosine = math.cos(facing), sine = math.sin(facing),
        scale = half / ML.GetViewRadius(),
        square = square,
        rimX = (square and width / 2 or half) - RIM_INSET,
        rimY = height / 2 - RIM_INSET,
    }
end

local function hideSurplus(previousCount)
    for i = drawnSegments + 1, previousCount do
        hidePair(pool[i])
    end
end

refresh = function(force, checkStray)
    local now = number(call(_G.GetTime))
    if not force and now and lastRefresh and now >= lastRefresh and now - lastRefresh < UPDATE_INTERVAL then
        return
    end
    lastRefresh, elapsed = now, 0

    local previousCount = drawnSegments
    drawnSegments, drawLimit = 0, MAX_SEGMENTS
    local legs = routeData and routeData.legs
    local view
    if legs and legs[1] and ML.IsEnabled() and ML.Init() and type(ML.overlay.CreateLine) == "function" then
        view = makeView(_G.Minimap)
        if view then
            local points, revision = legs[1].points, routeData.revision
            if progressPoints ~= points or progressRevision ~= revision then
                progressPoints, progressRevision = points, revision
                progressIndex, progressFraction = 1, 0
            end
            local dots = ML.GetStyle() == "dots"
            for i, leg in ipairs(legs) do
                if drawnSegments >= drawLimit then break end
                drawLeg(view, leg, i == 1 and not leg.later, dots)
            end
        end
    end
    hideSurplus(previousCount)
    if checkStray and view and legs[1].meshReady then
        WT.MeshBridge.CheckStray(view.continent, view.wx, view.wy, now)
    end
end

function ML.Refresh(force)
    refresh(force)
    -- Copy the visible core geometry so later pool reuse leaves the snapshot intact.
    local geometry = {}
    for i = 1, drawnSegments do
        local pair = pool[i]
        local stroke = pair.stroke
        local color = stroke.color
        geometry[i] = {
            x1 = pair.x1, y1 = pair.y1, x2 = pair.x2, y2 = pair.y2,
            r = color[1], g = color[2], b = color[3], a = stroke.alpha,
            thickness = stroke.thickness,
        }
    end
    return drawnSegments, geometry
end

function ML.SetRouteData(data)
    if data ~= routeData then
        progressPoints, progressRevision = nil, nil
        progressIndex, progressFraction = 1, 0
    end
    routeData = data
    refresh(true)
end

function ML.SetEnabled(on)
    save("lineEnabled", not not on)
    refresh(true)
end

function ML.SetStyle(style)
    if style ~= "line" and style ~= "dots" then return end
    save("lineStyle", style)
    refresh(true)
end

function ML.Clear()
    ML.SetRouteData(nil)
end
