-- One-line task queues. Each task gets its own navigation route when activated.
local _, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

local RC = {}
WT.RouteChain = RC
ns.RouteChain = RC

local SLASH_COMMANDS = { ["/kuda"] = true, ["/куда"] = true, ["/wt"] = true, ["/whereto"] = true }
local CHAIN_COMMANDS = { plan = true, chain = true, ["план"] = true, ["очередь"] = true }
local WAY_COORDS = "([%d.]+)[%s,]+([%d.]+)(.*)$"
local taskRoute, taskResult

local function clearTaskRoute()
    if taskRoute then
        taskRoute.steps[#taskRoute.steps].routeChainIndex = nil
        taskRoute = nil
    end
end

local function chat(key, ...)
    if WT.Print then WT.Print(string.format(WT.L[key], ...)) end
end

local function trim(text)
    return text:match("^%s*(.-)%s*$")
end

local function hasLabelSeparator(tail)
    return tail == "" or tail:match("^[%s,]") ~= nil
end

local function wayImportSpec(mapID, x, y, label)
    local spec = "#" .. mapID .. " " .. x .. " " .. y
    if label ~= "" then spec = spec .. " " .. label end
    return spec
end

local function parseItem(raw)
    local mapID, x, y, tail = raw:match("^(%d+)%s*:%s*([%d.]+)%s*,%s*([%d.]+)(.*)$")
    local compact = mapID ~= nil
    if not x then mapID, x, y, tail = raw:match("^#(%d+)[%s,]+" .. WAY_COORDS) end
    if not x then
        local id, mapX, mapY, mapTail = raw:match("^(%d+)[%s,]+" .. WAY_COORDS)
        if id and tonumber(id) > 100 and hasLabelSeparator(mapTail) then
            mapID, x, y, tail = id, mapX, mapY, mapTail
        end
    end

    local place
    if not x then x, y, tail = raw:match("^" .. WAY_COORDS) end
    if not x then place, x, y, tail = raw:match("^(.-)[%s,]+" .. WAY_COORDS) end
    if not x or not hasLabelSeparator(tail) then
        return { raw = raw, kind = "query", query = raw }, false, false
    end

    local label = trim((tail:gsub("^[%s,]+", "")))
    local waySpec = compact and wayImportSpec(mapID, x, y, label) or raw
    return { raw = raw, kind = "way", waySpec = waySpec, mapID = mapID,
        x = x, y = y, place = place, label = label }, not compact and not place and label == "", compact
end

--- Return task items for an explicit plan, compact waypoint, or multi-task query.
function RC.ParseChain(raw)
    if type(raw) ~= "string" then return nil end
    local spec = trim(raw)
    local lower = WT.TextSearch and WT.TextSearch.Lower or string.lower
    local command, rest = spec:match("^(/%S+)%s+(.*)$")
    if spec:sub(1, 1) == "/" then
        if not command or not SLASH_COMMANDS[lower(command)] then return nil end
        spec = rest
    end

    local head, body = spec:match("^(%S+)%s+(.*)$")
    local explicit = head and CHAIN_COMMANDS[lower(head)]
    if explicit then spec = body end

    local items, onlyPlainWaypoints, hasCompactWaypoint = {}, true, false
    local split, arrows = spec:gsub("%-%>", ";")
    local unicodeArrows
    split, unicodeArrows = split:gsub("\226\134\146", ";")
    for part in split:gmatch("[^;]+") do
        local rawItem = trim(part)
        if rawItem ~= "" then
            local item, plain, compact = parseItem(rawItem)
            items[#items + 1] = item
            onlyPlainWaypoints = onlyPlainWaypoints and plain
            hasCompactWaypoint = hasCompactWaypoint or compact
        end
    end

    -- Leave unlabelled numeric lists on the existing waypoint import path.
    if #items == 0 then return nil end
    if explicit or hasCompactWaypoint
        or (#items >= 2 and (arrows > 0 or unicodeArrows > 0 or not onlyPlainWaypoints)) then
        return items
    end
    return nil
end

local function activeChain()
    local chain = _G.WhereToDB and _G.WhereToDB.activeChain
    if type(chain) == "table" and type(chain.items) == "table"
        and type(chain.currentIndex) == "number" and type(chain.items[chain.currentIndex]) == "table" then
        return chain
    end
end

function RC.IsActive()
    return activeChain() ~= nil
end

function RC.GetProgress()
    local chain = activeChain()
    if not chain then return nil end
    local item = chain.items[chain.currentIndex]
    return chain.currentIndex, #chain.items, item.resolvedTitle or item.raw
end

local function placeMapID(place)
    local TS, TG = WT.TextSearch, WT.TravelGraph
    if type(TS) ~= "table" or type(TS.Tokens) ~= "function" or type(TS.NormalizeFix) ~= "function"
        or type(TG) ~= "table" or type(TG.MatchPlaces) ~= "function" then
        return nil
    end
    local match = TG.MatchPlaces(TS.Tokens(TS.NormalizeFix(place)), 1)[1]
    if match and match.score >= 2.3 then return match.place.mapID end
end

local function resolve(engine, item)
    local ctx = engine.Context()
    local opts = { noArrow = true, ctx = ctx }
    if item.kind ~= "way" then return engine.Query(item.query, opts), ctx end

    local spec = item.waySpec
    if item.place then
        -- ImportWay accepts zone and city names. The place index also covers hubs and subzones.
        local mapID = placeMapID(item.place)
        if mapID then spec = wayImportSpec(mapID, item.x, item.y, item.label) end
    end
    return engine.ImportWay(spec, opts), ctx
end

local function activate(chain, index)
    local item = chain.items[index]
    local engine, bridge = WT.Engine, WT.TomTomBridge
    if type(engine) ~= "table" or type(engine.Context) ~= "function" or type(engine.Apply) ~= "function"
        or type(bridge) ~= "table" or type(bridge.SetRoute) ~= "function" then
        return false
    end
    local resolveItem = item.kind == "way" and "ImportWay" or "Query"
    if type(engine[resolveItem]) ~= "function" then return false end

    local result, ctx = resolve(engine, item)
    if not result or not result.ok or type(result.steps) ~= "table" or #result.steps == 0 then
        local detail = result and result.message
        chat("CHAIN_TASK_ERROR_FMT", index, #chain.items, item.raw, detail and (": " .. detail) or ".")
        return false
    end

    if item.kind == "way" and item.label == "" then
        result.title = string.format(WT.L.CHAIN_WAYPOINT_FMT, index)
        result.steps[#result.steps].title = result.title
    end

    clearTaskRoute()
    chain.currentIndex = index
    item.resolvedTitle = result.title
    taskResult = result
    _G.WhereToDB = _G.WhereToDB or {}
    _G.WhereToDB.activeChain = chain

    -- The TomTom route listeners refresh the main window, mini tracker and minimap.
    if WT.UI then WT.UI.lastResult = result end
    engine.Apply(result, ctx)
    chat("CHAIN_PROGRESS_FMT", #chain.items, index, #chain.items, result.title or item.raw)
    return true, chain
end

function RC.StartChain(raw)
    local items = RC.ParseChain(raw)
    if not items then
        chat("CHAIN_USAGE")
        return false
    end
    return activate({ items = items, currentIndex = 1, raw = raw }, 1)
end

function RC.ActivateCurrent()
    local chain = activeChain()
    if not chain then return false end
    return activate(chain, chain.currentIndex)
end

function RC.Next(manual)
    local chain = activeChain()
    if not chain then
        if manual ~= false then chat("CHAIN_NONE") end
        return false
    end
    if chain.currentIndex == #chain.items then
        RC.Clear()
        chat("CHAIN_COMPLETE")
        return true
    end
    return activate(chain, chain.currentIndex + 1)
end

function RC.Prev()
    local chain = activeChain()
    if not chain then
        chat("CHAIN_NONE")
        return false
    end
    if chain.currentIndex == 1 then
        chat("CHAIN_FIRST")
        return false
    end
    return activate(chain, chain.currentIndex - 1)
end

function RC.OnRouteArrived(route)
    local bridge = WT.TomTomBridge
    if type(bridge) ~= "table" or not RC.IsActive() or type(route) ~= "table"
        or route ~= taskRoute or route ~= bridge.currentRoute
        or type(route.steps) ~= "table"
        or #route.steps == 0 or route.activeIndex ~= #route.steps then
        return false
    end
    return RC.Next(false)
end

function RC.Clear()
    clearTaskRoute()
    taskResult = nil
    local db = _G.WhereToDB
    if not db or not db.activeChain then return end
    db.activeChain = nil
    if WT.UI and WT.UI.UpdateMini then WT.UI.UpdateMini() end
end

function RC.ExportChain()
    local chain = activeChain()
    if not chain then return nil end
    local parts = {}
    for i, item in ipairs(chain.items) do
        local mapID = item.mapID or (item.place and placeMapID(item.place))
        if mapID then
            local spec = mapID .. ":" .. item.x .. "," .. item.y
            if item.label ~= "" then spec = spec .. " " .. item.label end
            parts[i] = spec
        else
            parts[i] = item.raw
        end
    end
    return "/kuda plan " .. table.concat(parts, "; "):gsub("[\r\n]+", " ")
end

function RC.StatusLines()
    local chain = activeChain()
    if not chain then return { WT.L.CHAIN_NONE } end
    local lines = {}
    for i, item in ipairs(chain.items) do
        local marker = (i == chain.currentIndex and "> ") or (i < chain.currentIndex and "+ ") or "  "
        lines[i] = string.format("%s%d/%d %s", marker, i, #chain.items, item.resolvedTitle or item.raw)
    end
    return lines
end

local bridge = WT.TomTomBridge
if type(bridge) == "table" and type(bridge.AddListener) == "function" then
    bridge.AddListener(function(route)
        if route and route == taskRoute then return end
        local chain = activeChain()
        local steps = route and route.steps
        local finalStep = steps and steps[#steps]
        -- Recomputed routes use the task result. Restored routes carry the marker in their saved steps.
        if chain and finalStep and ((taskResult and steps == taskResult.steps)
            or finalStep.routeChainIndex == chain.currentIndex) then
            clearTaskRoute()
            taskRoute = route
            finalStep.routeChainIndex = chain.currentIndex
        elseif chain then
            RC.Clear()
        end
    end)
end

return RC
