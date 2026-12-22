-- tests/run_tests.lua — WhereTo v1.1.0 test suite
-- Run:  luajit /Users/mine/Documents/WOW/WhereTo/tests/run_tests.lua
-- Mocks the WoW API (C_Map, C_QuestLog, C_Timer, CreateFrame, TomTom, LibQuestieDB, NpcDB, ObjectDB,
-- QuestDB, ItemDB, QuestieLoader/ZoneDB, Unit*), loads the addon in .toc order and drives real scenarios.
-- string.format is replaced by a strict Lua 5.1 emulation (nil for %s / non-number for %d is an error),
-- so code that only works on LuaJIT's lenient format fails here.

local print = print -- keep the real print: the WoW mock below replaces _G.print to capture chat
local ROOT = ((arg and arg[0]) or ""):match("^(.*)/tests/[^/]*$") or "."
local ADDON = "WhereTo"

--------------------------------------------------------------------------------
-- Tiny test framework
--------------------------------------------------------------------------------

local passed, failed, failures = 0, 0, {}
local currentTest = "?"

local function test(name, fn)
    currentTest = name
    local ok, err = xpcall(fn, function(e) return debug.traceback(tostring(e), 2) end)
    if ok then
        passed = passed + 1
        io.write("  PASS  ", name, "\n")
    else
        failed = failed + 1
        failures[#failures + 1] = name .. "\n" .. tostring(err)
        io.write("  FAIL  ", name, "\n        ", tostring(err):gsub("\n", "\n        "), "\n")
    end
end

local function eq(a, b, msg)
    if a ~= b then error((msg or "eq") .. ": expected [" .. tostring(b) .. "] got [" .. tostring(a) .. "]", 2) end
end
local function ok(v, msg) if not v then error(msg or "expected truthy", 2) end end
local function near(a, b, eps, msg)
    if type(a) ~= "number" or math.abs(a - b) > (eps or 0.051) then
        error((msg or "near") .. ": expected ~" .. tostring(b) .. " got " .. tostring(a), 2)
    end
end
local function contains(s, sub, msg)
    if type(s) ~= "string" or not s:find(sub, 1, true) then
        error((msg or "contains") .. ": [" .. tostring(s) .. "] lacks [" .. tostring(sub) .. "]", 2)
    end
end

local function readFile(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a")
    f:close()
    return s
end

local function listLua()
    local files = {}
    local p = io.popen('ls "' .. ROOT .. '"/*.lua 2>/dev/null')
    for line in p:lines() do files[#files + 1] = line end
    p:close()
    table.sort(files)
    return files
end

--------------------------------------------------------------------------------
-- Strict Lua 5.1 string.format
--------------------------------------------------------------------------------

local realFormat = string.format
local function strictFormat(fmtStr, ...)
    local n = select("#", ...)
    local args = { ... }
    local i = 0
    for spec in fmtStr:gmatch("%%([%-%+ #0]*%d*%.?%d*[%a%%])") do
        local conv = spec:sub(-1)
        if conv ~= "%" then
            i = i + 1
            local v = args[i]
            if i > n then error("Lua 5.1 strict format: bad argument #" .. (i + 1) .. " (no value) in '" .. fmtStr .. "'", 2) end
            if conv == "s" then
                if type(v) ~= "string" and type(v) ~= "number" then
                    error("Lua 5.1 strict format: bad argument #" .. (i + 1) .. " to 'format' (string expected, got " .. type(v) .. ") in '" .. fmtStr .. "'", 2)
                end
            elseif conv:match("[dicouxX]") then
                if type(v) ~= "number" then error("Lua 5.1 strict format: %" .. conv .. " expects number, got " .. type(v), 2) end
                if v ~= math.floor(v) then error("LuaJIT/5.1 portability: %" .. conv .. " with non-integer " .. tostring(v), 2) end
            elseif conv:match("[eEfgGq]") then
                if conv ~= "q" and type(v) ~= "number" then error("Lua 5.1 strict format: %" .. conv .. " expects number, got " .. type(v), 2) end
            end
        end
    end
    return realFormat(fmtStr, ...)
end
string.format = strictFormat

--------------------------------------------------------------------------------
-- WoW API mocks
--------------------------------------------------------------------------------

_G.bit = _G.bit or require("bit")

local S = { mapID = 1439, x = 0.37, y = 0.44, faction = "Alliance", class = "ROGUE", classLoc = "Разбойник", level = 16, inInstance = false }
local chatLog, uiErrors = {}, {}

local function vec(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
_G.CreateVector2D = function(x, y) return vec(x, y) end

local MAP_PARENT = { [9999] = 1453, [291] = 1436 }
_G.C_Map = {
    GetBestMapForUnit = function() return S.mapID end,
    GetPlayerMapPosition = function(mapID)
        if S.inInstance then return nil end
        if mapID == S.mapID then return vec(S.x, S.y) end
        if S.parentPos and mapID == MAP_PARENT[S.mapID] then return vec(S.parentPos[1], S.parentPos[2]) end
        return nil
    end,
    GetMapInfo = function(id)
        local TG = _G.WhereTo and _G.WhereTo.TravelGraph
        local z = TG and TG.ZONES[id]
        return { mapID = id, name = z and z.en or ("Map" .. id), parentMapID = MAP_PARENT[id] or ((id >= 1411 and id <= 1458) and 947 or nil) }
    end,
    SetUserWaypoint = function(p) S.userWaypoint = p end,
    ClearUserWaypoint = function() S.userWaypoint = nil end,
}
_G.UiMapPoint = { CreateFromCoordinates = function(m, x, y) return { uiMapID = m, x = x, y = y } end }
_G.C_SuperTrack = { SetSuperTrackedUserWaypoint = function(v) S.superTracked = v end }
_G.UnitFactionGroup = function() return S.faction, S.faction end
_G.UnitClass = function() return S.classLoc, S.class end
_G.UnitLevel = function() return S.level end
_G.UnitName = function() return "Groza" end
_G.GetTime = function() return os.clock() end
_G.debugprofilestop = function() return os.clock() * 1000 end
_G.GetRealZoneText = function() return "Zone" end
_G.hooksecurefunc = function() end
_G.IsShiftKeyDown = function() return false end
_G.UISpecialFrames = {}
_G.SlashCmdList = {}
_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) chatLog[#chatLog + 1] = m end }
_G.UIErrorsFrame = { AddMessage = function(_, m) uiErrors[#uiErrors + 1] = m end }
_G.print = function(...) chatLog[#chatLog + 1] = table.concat({ ... }, " ") end

-- C_Timer with manual pumping
local timers, tickers = {}, {}
_G.C_Timer = {
    After = function(d, fn) timers[#timers + 1] = fn end,
    NewTicker = function(d, fn)
        local t = { fn = fn, cancelled = false }
        function t:Cancel() self.cancelled = true end
        tickers[#tickers + 1] = t
        return t
    end,
}
local function pumpTimers()
    local guard = 0
    while (#timers > 0 or #tickers > 0) and guard < 100000 do
        guard = guard + 1
        local list = timers
        timers = {}
        for i = 1, #list do list[i]() end
        local still = {}
        for i = 1, #tickers do
            local t = tickers[i]
            if not t.cancelled then
                t.fn(t)
                t.ticks = (t.ticks or 0) + 1
                if not t.cancelled then still[#still + 1] = t end
            end
        end
        tickers = still
    end
    return guard
end

-- CreateFrame mock (records scripts, shown state, text; unknown methods are no-ops)
local noop = function() end
local FrameMethods = {}
-- Unknown CamelCase keys are API methods (no-op); other unknown keys are nil fields, like real frames.
local FrameMT = { __index = function(t, k)
    local m = FrameMethods[k]
    if m then return m end
    if type(k) == "string" and k:match("^%u") then return noop end
    return nil
end }
local function newObj(kind, name, parent)
    local o = setmetatable({ __kind = kind, __name = name, __parent = parent, __scripts = {}, __shown = true, __text = "", __events = {} }, FrameMT)
    if name then _G[name] = o end
    return o
end
function FrameMethods:SetScript(k, fn) self.__scripts[k] = fn end
function FrameMethods:GetScript(k) return self.__scripts[k] end
function FrameMethods:HookScript(k, fn) self.__scripts[k] = fn end
function FrameMethods:Show()
    local was = self.__shown
    self.__shown = true
    if not was and self.__scripts.OnShow then self.__scripts.OnShow(self) end
end
function FrameMethods:Hide()
    local was = self.__shown
    self.__shown = false
    if was and self.__scripts.OnHide then self.__scripts.OnHide(self) end
end
function FrameMethods:IsShown() return self.__shown end
function FrameMethods:IsVisible() return self.__shown end
function FrameMethods:SetShown(v) if v then self:Show() else self:Hide() end end
function FrameMethods:SetText(t)
    if t ~= nil and type(t) ~= "string" and type(t) ~= "number" then error("SetText with " .. type(t), 2) end
    self.__text = t and tostring(t) or ""
end
function FrameMethods:GetText() return self.__text end
function FrameMethods:CreateTexture(name) return newObj("Texture", name, self) end
function FrameMethods:CreateFontString(name) return newObj("FontString", name, self) end
function FrameMethods:GetFont() return "Fonts\\FRIZQT__.TTF", 12 end
function FrameMethods:RegisterEvent(e) self.__events[e] = true end
function FrameMethods:GetPoint() return "TOP", _G.UIParent, "TOP", 10, -50 end
function FrameMethods:GetFrameLevel() return 1 end
function FrameMethods:GetVerticalScroll() return self.__vs or 0 end
function FrameMethods:SetVerticalScroll(v) self.__vs = v end
function FrameMethods:GetName() return self.__name end
function FrameMethods:GetParent() return self.__parent end
function FrameMethods:GetStringHeight() return 14 end
function FrameMethods:HasFocus() return self.__focus end
function FrameMethods:SetFocus() self.__focus = true end
function FrameMethods:ClearFocus() self.__focus = false end
function FrameMethods:SetSize(w, h) self.__w, self.__h = w, h end
function FrameMethods:SetWidth(w) self.__w = w end
function FrameMethods:SetHeight(h) self.__h = h end
function FrameMethods:GetWidth() return self.__w end
function FrameMethods:GetHeight() return self.__h end
function FrameMethods:SetScale(v) self.__scale = v end
function FrameMethods:GetScale() return self.__scale or 1 end
function FrameMethods:SetFrameStrata(v) self.__strata = v end
function FrameMethods:HighlightText() self.__highlighted = true end
function FrameMethods:SetColorTexture(r, g, b, a)
    for _, v in ipairs({ r, g, b }) do if type(v) ~= "number" then error("SetColorTexture non-number", 2) end end
end
local createdFrames = {}
_G.CreateFrame = function(kind, name, parent, template)
    local f = newObj(kind, name, parent)
    f.__template = template
    createdFrames[#createdFrames + 1] = f
    return f
end
_G.UIParent = newObj("Frame", "UIParent")
_G.GameTooltip = newObj("GameTooltip", "GameTooltip")
_G.QuestLogFrame = newObj("Frame", "QuestLogFrame")
_G.WorldMapFrame = newObj("Frame", "WorldMapFrame")

-- TomTom mock (records calls exactly as the real API receives them)
local TomTom = { adds = {}, removes = {}, crazies = {}, active = {} }
_G.TomTom = TomTom
function TomTom:AddWaypoint(m, x, y, opts)
    local uid = { m, x, y, title = opts and opts.title, from = opts and opts.from }
    self.adds[#self.adds + 1] = { m = m, x = x, y = y, opts = opts, uid = uid }
    self.active[uid] = true
    return uid
end
function TomTom:RemoveWaypoint(uid)
    if type(uid) ~= "table" then error("TomTom:RemoveWaypoint(uid) UID is not a table.") end
    self.removes[#self.removes + 1] = uid
    self.active[uid] = nil
end
function TomTom:SetCrazyArrow(uid, dist, title)
    self.crazies[#self.crazies + 1] = { uid = uid, dist = dist, title = title }
    self.arrow = uid
end
function TomTom:DefaultCallbacks(opts) return { minimap = {}, world = {}, distance = {} } end
local function resetTomTom()
    TomTom.adds, TomTom.removes, TomTom.crazies = {}, {}, {}
end
local function activeCount()
    local n = 0
    for _ in pairs(TomTom.active) do n = n + 1 end
    return n
end
local function lastAdd() return TomTom.adds[#TomTom.adds] end

-- QuestieDB mocks -------------------------------------------------------------
local F = { VENDOR = 4, FLIGHT_MASTER = 8, TRAINER = 16, INNKEEPER = 128, BANKER = 256, AUCTIONEER = 4096, STABLEMASTER = 8192, REPAIR = 16384 }
_G.LibQuestieDB = { Enum = { npcFlags = F } }

local NPCS = {
    [5164] = { "Тургрум Глубокая Кузня", "Ремонт брони", F.REPAIR + F.VENDOR, "A", { [1537] = { { 51.7, 42.8 } } } },
    [5170] = { "Хьорульф Тяжелый Молот", "Ремонт", F.REPAIR + F.VENDOR, "A", { [1537] = { { 20.0, 70.0 } } } },
    [9001] = { "Гоблин-ремонтник", "Ремонт", F.REPAIR, "H", { [1537] = { { 44.0, 51.0 } } } },
    [9002] = { "Кузнец Оргриммара", "Ремонт", F.REPAIR, "H", { [1637] = { { 48.0, 75.0 } } } },
    [9003] = { "Нейтральный ремонтник", "Ремонт", F.REPAIR, "AH", { [33] = { { 27.0, 77.0 } } } },
    [9004] = { "Враждебный ремонтник", "Ремонт", F.REPAIR, nil, { [1637] = { { 46.0, 80.0 } } } },
    [4200] = { "Ремонтник Аубердина", "Ремонт", F.REPAIR, "A", { [148] = { { 37.6, 40.0 } } } },
    [1573] = { "Грифон Стальгорна", "Укротитель грифонов", F.FLIGHT_MASTER, "A", { [1537] = { { 55.5, 47.7 } } } },
    [3310] = { "Дорас", "Укротитель ветрокрылов", F.FLIGHT_MASTER, "H", { [1637] = { { 45.1, 63.9 } } } },
    [5111] = { "Трактирщик Огнебород", "Трактирщик", F.INNKEEPER, "A", { [1537] = { { 18.1, 51.4 } } } },
    [5099] = { "Банкир Стальгорна", "Банкир", F.BANKER, "A", { [1537] = { { 35.0, 60.0 } } } },
    [8720] = { "Аукционист Стальгорна", "Аукционист", F.AUCTIONEER, "A", { [1537] = { { 24.0, 74.0 } } } },
    [5166] = { "Фенвик Тимс", "Тренер разбойников", F.TRAINER, "A", { [1537] = { { 51.5, 15.3 } } } },
    [5167] = { "Брандур Железный Молот", "Тренер воинов", F.TRAINER, "A", { [1537] = { { 65.0, 88.0 } } } },
    [11865] = { "Буливо Ремень", "Мастер оружия", F.TRAINER, "A", { [1537] = { { 61.0, 89.0 } } } },
    [5150] = { "Нисса Огненный Шаг", "Тренер кузнечного дела", F.TRAINER, "A", { [1537] = { { 52.0, 41.0 } } } },
    [2000] = { "Капитан Кьюрис", "", 2, "A", { [148] = { { 36.6, 45.6 } } } },
    [2003] = { "Дозорная Линдрия", "", 2, "A", { [148] = { { 38.0, 43.0 } } } },
    [2001] = { "Бешеный волк", "", 0, nil, { [148] = { { 40.0, 60.0 }, { 45.0, 65.0 }, { 60.0, 20.0 } } } },
    [2002] = { "Мурлок-налётчик", "", 0, nil, { [148] = { { 36.0, 70.0 } } } },
}
local function entity(rows, fields)
    local e = {}
    for name, idx in pairs(fields) do
        e[name] = function(id) local r = rows[id]; return r and r[idx] end
    end
    e.GetAllIds = function()
        local ids = {}
        for id in pairs(rows) do ids[#ids + 1] = id end
        table.sort(ids)
        return ids
    end
    return e
end
_G.NpcDB = entity(NPCS, { name = 1, subName = 2, npcFlags = 3, friendlyToFaction = 4, spawns = 5 })
_G.ObjectDB = entity({
    [50] = { "Почтовый ящик", { [1537] = { { 30.0, 60.0 } }, [148] = { { 37.0, 44.5 } } } },
    [51] = { "Сундук", { [148] = { { 50.0, 50.0 } } } },
}, { name = 1, spawns = 2 })
_G.ItemDB = entity({ [3000] = { "Клык волка", { 2001 }, nil, nil } }, { name = 1, npcDrops = 2, objectDrops = 3, vendors = 4 })
_G.QuestDB = entity({
    [100] = { "Волчьи клыки", { { 2000 } }, { nil, nil, { { 3000, "Клык волка" } } }, nil },
    [101] = { "Тайна мурлоков", { { 2003 } }, {}, nil },
    [102] = { "Охота на мурлоков", { { 2000 } }, { { { 2002, "Мурлок-налётчик" } } }, nil },
}, { name = 1, finishedBy = 2, objectives = 3, triggerEnd = 4 })
_G.QuestDB.extraObjectives = function() return nil end

local AREA = { [1537] = 1455, [148] = 1439, [1637] = 1454, [33] = 1434, [1519] = 1453 }
local ZoneDB = { GetUiMapIdByAreaId = function(self, areaId) return AREA[areaId] end }
_G.QuestieLoader = { ImportModule = function(self, name) if name == "ZoneDB" then return ZoneDB end end }

-- Quest log
local QUESTS = {
    { title = "Тёмные берега", isHeader = true },
    { title = "Волчьи клыки", questID = 100, level = 14 },
    { title = "Тайна мурлоков", questID = 101, level = 15 },
    { title = "Охота на мурлоков", questID = 102, level = 15 },
}
local COMPLETE = { [101] = true }
local LIVE_OBJ = {
    [100] = { { text = "Клык волка: 2/8", type = "item", finished = false } },
    [101] = { { text = "Узнать тайну", type = "event", finished = true } },
    [102] = { { text = "Мурлок-налётчик убит: 0/5", type = "monster", finished = false } },
}
_G.C_QuestLog = {
    GetNumQuestLogEntries = function() return #QUESTS end,
    GetInfo = function(i) return QUESTS[i] end,
    IsComplete = function(q) return COMPLETE[q] or false end,
    GetQuestObjectives = function(q) return LIVE_OBJ[q] or {} end,
    GetSelectedQuest = function() return S.selectedQuest end,
}

--------------------------------------------------------------------------------
-- 1. Static checks
--------------------------------------------------------------------------------

print("== WhereTo v1.1.0 tests ==  root: " .. ROOT)
print("-- static checks")

local luaFiles = listLua()

test("all .lua files compile (loadfile, Lua 5.1 syntax via LuaJIT)", function()
    ok(#luaFiles >= 6, "expected >= 6 lua files, got " .. #luaFiles)
    for i = 1, #luaFiles do
        local fn, err = loadfile(luaFiles[i])
        ok(fn, "compile error: " .. tostring(err))
    end
end)

test("zero ReloadUI / ANTIGRAVITY_AI_INBOX in addon .lua", function()
    for i = 1, #luaFiles do
        local src = readFile(luaFiles[i])
        ok(not src:find("ReloadUI", 1, true), "ReloadUI found in " .. luaFiles[i])
        ok(not src:find("ANTIGRAVITY_AI_INBOX", 1, true), "ANTIGRAVITY_AI_INBOX found in " .. luaFiles[i])
    end
end)

test("no Lua 5.2+ constructs (goto, \\z, //, table.unpack, string.rep sep)", function()
    for i = 1, #luaFiles do
        local src = readFile(luaFiles[i])
        local code = src:gsub("%-%-[^\n]*", "")
        ok(not code:find("%f[%w_]goto%f[^%w_]"), "goto in " .. luaFiles[i])
        ok(not code:find("::[%a_][%w_]*::"), "label in " .. luaFiles[i])
        ok(not code:find("\\z", 1, true), "\\z in " .. luaFiles[i])
        ok(not code:find("table%.unpack"), "table.unpack in " .. luaFiles[i])
        ok(not code:find("table%.pack"), "table.pack in " .. luaFiles[i])
        ok(not code:find("[^%-]//[^%s]") or code:find("Interface\\\\"), "// operator? in " .. luaFiles[i])
    end
end)

local tocOrder
test(".toc files synchronized, headers present, all .lua listed in load order", function()
    local tocs = { ADDON .. ".toc", ADDON .. "_Forever.toc", ADDON .. "_Camelot.toc", ADDON .. "_Vanilla.toc" }
    local first
    for _, t in ipairs(tocs) do
        local s = readFile(ROOT .. "/" .. t)
        ok(s, "missing " .. t)
        if not first then first = s end
        contains(s, "## OptionalDeps: TomTom, Questie, QuestieDB")
        contains(s, "## SavedVariables: WhereToDB")
        contains(s, "## AddonCompartmentFunc: WhereTo_OnAddonCompartmentClick")
        contains(s, "## IconTexture: Interface\\AddOns\\WhereTo\\Media\\Icon")
    end
    eq(readFile(ROOT .. "/WhereTo_Forever.toc"), readFile(ROOT .. "/WhereTo_Camelot.toc"), "Forever & Camelot TOCs match")
    tocOrder = {}
    for line in first:gmatch("[^\r\n]+") do
        if line:match("%.lua$") then tocOrder[#tocOrder + 1] = line end
    end
    local expect = { "Locale.lua", "TextSearch.lua", "TravelGraph.lua", "OverridesDB.lua", "ServiceFinder.lua", "TomTomBridge.lua", "NavigatorEngine.lua", "MeshBridge.lua", "MinimapLine.lua", "RouteChain.lua", "QuestScout.lua", "WhereTo.lua" }
    eq(#tocOrder, #expect, "toc lua count")
    for i = 1, #expect do eq(tocOrder[i], expect[i], "toc order " .. i) end
    for i = 1, #luaFiles do
        local base = luaFiles[i]:match("([^/]+)$")
        local listed = false
        for k = 1, #tocOrder do if tocOrder[k] == base then listed = true end end
        ok(listed, base .. " not listed in .toc")
    end
    ok(readFile(ROOT .. "/Bindings.xml"), "Bindings.xml missing")
end)

--------------------------------------------------------------------------------
-- 2. Load addon in the mock environment
--------------------------------------------------------------------------------

print("-- loading addon in mock WoW environment")
local globalsBefore = {}
for k in pairs(_G) do globalsBefore[k] = true end
local ns = {}
local AG

test("addon loads in .toc order without errors", function()
    for i = 1, #tocOrder do
        local fn = assert(loadfile(ROOT .. "/" .. tocOrder[i]))
        fn(ADDON, ns)
    end
    AG = _G.WhereTo
    ok(AG and AG.TextSearch and AG.TravelGraph and AG.ServiceFinder and AG.TomTomBridge and AG.Engine and AG.UI, "modules missing")
end)

test("PLAYER_LOGIN: floating button, frame buttons, background index warmer", function()
    AG.ServiceFinder.BATCH = 5
    local onEvent = AG.eventFrame:GetScript("OnEvent")
    ok(AG.eventFrame.__events.ZONE_CHANGED_NEW_AREA and AG.eventFrame.__events.PLAYER_ENTERING_WORLD, "zone events registered")
    onEvent(AG.eventFrame, "PLAYER_LOGIN")
    ok(_G.WhereToFloatingButton, "floating button")
    eq(_G.WhereToNavigatorBtn_QuestLog, nil, "QuestLogFrame untouched (zero Midnight UI taint)")
    eq(_G.WhereToNavigatorBtn_WorldMap, nil, "WorldMapFrame untouched (zero Midnight UI taint)")
    ok(not AG.ServiceFinder.IsReady(), "index must not be built synchronously at login")
    local loops = pumpTimers()
    ok(loops > 3, "warmer should take several ticks, took " .. loops)
    ok(AG.ServiceFinder.IsReady(), "index ready after ticks")
    ok(#AG.ServiceFinder.index.services >= 15, "services indexed: " .. #AG.ServiceFinder.index.services)
    eq(#AG.ServiceFinder.index.nameIds, 20, "all NPC names indexed")
    eq(#AG.ServiceFinder.index.mailboxes, 1, "mailboxes")
end)

local function setPos(mapID, x, y, faction)
    S.mapID, S.x, S.y = mapID, x / 100, y / 100
    if faction then S.faction = faction end
    S.inInstance = false
    S.parentPos = nil
end

local function fireZone()
    AG.eventFrame:GetScript("OnEvent")(AG.eventFrame, "ZONE_CHANGED_NEW_AREA")
    timers = {}
end

local function stepMaps(res)
    local t = {}
    for i = 1, #res.steps do t[#t + 1] = res.steps[i].mapID end
    return table.concat(t, ",")
end

--------------------------------------------------------------------------------
-- 3. TextSearch unit tests
--------------------------------------------------------------------------------

print("-- TextSearch")
local TS

test("UTF-8 Cyrillic lowercase + ё->е", function()
    TS = AG.TextSearch
    eq(TS.Lower("ЁЛКА Привет СТАЛЬГОРН"), "елка привет стальгорн")
    eq(TS.Lower("Чертоги ТАНОВ ё"), "чертоги танов е")
    eq(TS.Lower("ABC Яя"), "abc яя")
    eq(TS.Len("Стальгорн"), 9)
end)

test("normalization strips punctuation, quotes, dashes, apostrophes", function()
    eq(TS.Normalize("Как в «Чертоги Танов» — попасть?!"), "как в чертоги танов попасть")
    eq(TS.Normalize("Зул'Фаррак"), "зулфаррак")
    eq(TS.Normalize("  |cFFFF0000Штормград|r,  пожалуйста. "), "штормград пожалуйста")
end)

test("wrong keyboard layout EN->RU", function()
    eq(TS.LayoutEnToRu("gjxbyrf"), "починка")
    eq(TS.LayoutEnToRu("gjtpl"), "поезд")
    eq(TS.LayoutEnToRu("xthnjub nfyjd"), "чертоги танов")
    eq(TS.LayoutEnToRu("ghbdtn"), "привет")
end)

test("mixed Latin typo inside Cyrillic words", function()
    eq(TS.NormalizeFix("rак отсюда до руин лордаерона добраться?"), "как отсюда до руин лордаерона добраться")
    eq(TS.FixMixedWord("пoчинка"), "починка") -- Latin o inside
end)

test("Russian stemmer (cases)", function()
    eq(TS.Stem("чертогах"), "чертог")
    eq(TS.Stem("чертоги"), "чертог")
    eq(TS.Stem("руины"), "руин")
    eq(TS.Stem("руин"), "руин")
    eq(TS.Stem("абердина"), "абердин")
    eq(TS.Stem("стальгорне"), "стальгорн")
    eq(TS.Stem("лордаерона"), TS.Stem(TS.Fold("лордаэрона")))
    eq(TS.Stem("ах"), "ах")
end)

test("Levenshtein over UTF-8", function()
    eq(TS.Distance("чертог", "члертог"), 1)
    eq(TS.Distance("стальгорн", "стальгорн"), 0)
    ok(TS.Distance("абвгд", "еёжзи", 1) > 1)
end)

test("parse: origin vs destination, intents, turn-in", function()
    local p = TS.Parse(TS.NormalizeFix("Как в Чертоги Танов попасть из Абердина?"))
    eq(table.concat(p.destTokens, " "), "чертоги танов")
    eq(table.concat(p.originTokens, " "), "абердина")
    p = TS.Parse(TS.NormalizeFix("в чертоги танов из абердина"))
    eq(table.concat(p.destTokens, " "), "чертоги танов")
    p = TS.Parse(TS.NormalizeFix("Где ближайшая починка?"))
    eq(p.intent, "repair")
    eq(#p.destTokens, 0)
    p = TS.Parse("тренер разбойника")
    eq(p.intent, "class_trainer"); eq(p.intentExtra.class, "ROGUE")
    p = TS.Parse("наставник воина")
    eq(p.intent, "class_trainer"); eq(p.intentExtra.class, "WARRIOR")
    p = TS.Parse("тренер кузнечного дела")
    eq(p.intent, "prof_trainer")
    eq(TS.Parse("мастер оружия").intent, "weapon_trainer")
    eq(TS.Parse("полетка").intent, "flight")
    eq(TS.Parse("грифон").intent, "flight")
    eq(TS.Parse("ах").intent, "auction")
    eq(TS.Parse("банк").intent, "bank")
    eq(TS.Parse("таверна").intent, "inn")
    eq(TS.Parse("почта").intent, "mailbox")
    eq(TS.Parse("конюшни").intent, "stable")
    eq(TS.Parse("корабль").intent, "transport")
    eq(TS.Parse("где сдать волчьи клыки").turnIn, true)
end)

test("mandatory slang/transliteration aliases resolve to places", function()
    AG.TravelGraph._ensurePrepared()
    local cases = {
        { "абердин", "auberdine" }, { "auberdine", "auberdine" }, { "иф", "ironforge" }, { "стальгорн", "ironforge" },
        { "шг", "stormwind" }, { "sw", "stormwind" }, { "дарнас", "darnassus" }, { "uc", "undercity" }, { "подгород", "undercity" },
        { "оргри", "orgrimmar" }, { "тб", "thunderbluff" }, { "громовой утес", "thunderbluff" }, { "бб", "bootybay" },
        { "кабестан", "ratchet" }, { "саутшор", "southshore" }, { "менетил", "menethil" }, { "гаджетзан", "gadgetzan" },
        { "чт", "hallofthanes" }, { "halls of thanes", "hallofthanes" }, { "рл", "ruinslordaeron" }, { "лордаэрон", "ruinslordaeron" },
        { "мк", "deadmines" }, { "vc", "deadmines" }, { "стоккады", "stockade" }, { "пс", "wailingcaverns" }, { "rfc", "ragefire" },
        { "ктк", "shadowfang" }, { "bfd", "blackfathom" }, { "гномереган", "gnomeregan" }, { "см", "scarlet" }, { "ли", "rfk" },
        { "ки", "rfd" }, { "зф", "zulfarrak" }, { "ульдаман", "uldaman" }, { "мара", "maraudon" }, { "st", "sunkentemple" },
        { "гчг", "brd" }, { "ubrs", "brs" }, { "дм", "diremaul" }, { "шоломанс", "scholomance" }, { "страт", "stratholme" },
        { "метро", "tram" }, { "deeprun tram", "tram" }, { "тельдрассил", "teldrassil" },
    }
    for _, c in ipairs(cases) do
        local key = TS.AliasExact(TS.Fold(TS.Normalize(c[1])))
        eq(key, c[2], "alias " .. c[1])
        ok(AG.TravelGraph.PLACES[key], "alias target place exists: " .. key)
    end
    -- stemmed (cases) through FindAlias
    eq((TS.FindAlias({ "чертогах", "танов" })), "hallofthanes")
    eq((TS.FindAlias({ "руин", "лордаерона" })), "ruinslordaeron")
    eq((TS.FindAlias({ "стальгорне" })), "ironforge")
    eq((TS.FindAlias({ "абердина" })), "auberdine")
end)

--------------------------------------------------------------------------------
-- 4. TravelGraph
--------------------------------------------------------------------------------

print("-- TravelGraph")

test("every classic zone 1411..1458 (+Forever 2482, 2521, 2548, 2652) is in the atlas", function()
    local TG = AG.TravelGraph
    for id = 1411, 1458 do
        if id ~= 1414 and id ~= 1415 then ok(TG.ZONES[id], "zone missing " .. id) end
    end
    for _, id in ipairs({ 2482, 2521, 2548, 2652 }) do ok(TG.ZONES[id], "forever zone missing " .. id) end
end)

test("zone graph fully connected for Alliance and Horde", function()
    local TG = AG.TravelGraph
    local mA = TG.CheckConnectivity("Alliance")
    eq(#mA, 0, "Alliance unreachable: " .. table.concat(mA, ","))
    -- Teldrassil/Darnassus are reachable only by Alliance boats/portal: strict Horde planner may miss them,
    -- the relaxed fallback (with a warning) must reach everything.
    local mH = TG.CheckConnectivity("Horde")
    for _, id in ipairs(mH) do ok(id == 1438 or id == 1457, "Horde strictly unreachable: " .. id) end
    local mHr = TG.CheckConnectivity("Horde", true)
    eq(#mHr, 0, "Horde relaxed unreachable: " .. table.concat(mHr, ","))
end)

test("every zone-to-zone pair yields a valid route (both factions)", function()
    local TG = AG.TravelGraph
    local ids = {}
    for id in pairs(TG.ZONES) do ids[#ids + 1] = id end
    table.sort(ids)
    local n = 0
    for _, fac in ipairs({ "Alliance", "Horde" }) do
        for _, a in ipairs(ids) do
            for _, b in ipairs(ids) do
                if a ~= b then
                    local r = TG.Route({ mapID = a, x = 50, y = 50 }, { mapID = b, zoneTarget = true, title = "x" }, { faction = fac })
                    ok(r and #r.steps >= 1, fac .. " route " .. a .. "->" .. b)
                    eq(r.steps[#r.steps].mapID, b, "route ends in target zone " .. a .. "->" .. b)
                    n = n + 1
                end
            end
        end
    end
    ok(n > 4000, "pairs checked " .. n)
end)

test("Forever coordinates match QuestieDB dungeons.lua", function()
    local P = AG.TravelGraph.PLACES
    eq(P.hallofthanes.mapID, 1455); near(P.hallofthanes.x, 27.6); near(P.hallofthanes.y, 47.8)
    eq(P.ruinslordaeron.mapID, 1458); near(P.ruinslordaeron.x, 72.4); near(P.ruinslordaeron.y, 11.4)
    eq(P.excavation.mapID, 1437); near(P.excavation.x, 47.8); near(P.excavation.y, 56.2)
    eq(P.stockade.mapID, 1453); near(P.stockade.x, 52.4); near(P.stockade.y, 70.0)
    eq(P.scarlet.mapID, 1420); near(P.scarlet.x, 82.6); near(P.scarlet.y, 33.8)
    eq(P.ragefire.mapID, 1454); near(P.ragefire.x, 52.6); near(P.ragefire.y, 49.0)
    eq(P.tram.points[1][1], 1453); near(P.tram.points[1][2], 72.0); near(P.tram.points[1][3], 27.6)
    eq(P.tram.points[2][1], 1455); near(P.tram.points[2][2], 84.1); near(P.tram.points[2][3], 53.1)
end)

--------------------------------------------------------------------------------
-- 5. Real user scenarios
--------------------------------------------------------------------------------

print("-- scenarios")
local E

test("Auberdine (Alliance): «Как в Чертоги Танов попасть из Абердина?» -> ship SW -> tram -> High Seat -> portal", function()
    E = AG.Engine
    setPos(1439, 37.0, 44.0, "Alliance")
    resetTomTom()
    local res = E.Query("Как в Чертоги Танов попасть из Абердина?")
    ok(res.ok, res.message)
    eq(res.placeKey, "hallofthanes")
    eq(res.title, "Чертоги Танов")
    eq(stepMaps(res), "1439,1453,1455,1455")
    near(res.steps[1].x, 30.8); near(res.steps[1].y, 41.0)
    contains(res.steps[1].title, "Штормград")
    contains(res.steps[1].note, "западный")
    near(res.steps[2].x, 72.0); near(res.steps[2].y, 27.6)
    contains(res.steps[2].title, "Подземный поезд")
    near(res.steps[3].x, 43.6); near(res.steps[3].y, 51.7)
    contains(res.steps[3].title, "Высокий Трон")
    near(res.steps[4].x, 27.6); near(res.steps[4].y, 47.8)
    -- TomTom: exactly one waypoint, step 1 in Darkshore, arrow on it
    eq(#TomTom.adds, 1, "one AddWaypoint")
    local a = lastAdd()
    eq(a.m, 1439); near(a.x, 0.308, 0.0005); near(a.y, 0.410, 0.0005)
    eq(a.opts.crazy, true); eq(a.opts.persistent, false); eq(a.opts.from, "WhereTo")
    -- Cross-zone departure pier keeps cleardistance=0 so the pin/arrow stays on the pier until zone change
    eq(a.opts.cleardistance, 0); eq(a.opts.arrivaldistance, 15)
    eq(TomTom.arrow, a.uid, "CrazyArrow on step 1")
    eq(AG.TomTomBridge.currentRoute.activeIndex, 1)
end)

test("«в чертоги танов из абердина» while in Ironforge: destination stays Hall of Thanes, origin note", function()
    setPos(1455, 50.0, 50.0, "Alliance")
    local res = E.Query("в чертоги танов из абердина")
    eq(res.placeKey, "hallofthanes")
    eq(res.steps[1].mapID, 1455)
    near(res.steps[1].x, 43.6)
    contains(table.concat(res.notes, " "), "Аубердин")
end)

test("in Old Ironforge near the portal: High Seat via-step skipped", function()
    setPos(1455, 30.0, 48.0, "Alliance")
    local res = E.Query("чт")
    eq(#res.steps, 1)
    near(res.steps[1].x, 27.6)
end)

test("Stormwind (78,32): «Куда бежать до этого поезда?» -> tram [72.0, 27.6]", function()
    setPos(1453, 78.0, 32.0, "Alliance")
    resetTomTom()
    local res = E.Query("Куда бежать до этого поезда?")
    ok(res.ok, res.message)
    eq(res.placeKey, "tram")
    eq(#res.steps, 1)
    eq(res.steps[1].mapID, 1453); near(res.steps[1].x, 72.0); near(res.steps[1].y, 27.6)
    ok(res.yards and res.yards > 0, "yards shown")
    local a = lastAdd()
    eq(a.m, 1453); near(a.x, 0.72, 0.0005); near(a.y, 0.276, 0.0005)
    eq(TomTom.arrow, a.uid)
end)

test("Ironforge (43.6,51.7): «Где ближайшая починка?» -> Тургрум [51.7, 42.8] (Horde vendor nearer is skipped)", function()
    setPos(1455, 43.6, 51.7, "Alliance")
    resetTomTom()
    local res = E.Query("Где ближайшая починка?")
    ok(res.ok, res.message)
    eq(res.kind, "service"); eq(res.category, "repair")
    eq(res.npcId, 5164)
    contains(res.title, "Тургрум")
    eq(res.steps[1].mapID, 1455); near(res.steps[1].x, 51.7); near(res.steps[1].y, 42.8)
    local a = lastAdd()
    eq(a.m, 1455); near(a.x, 0.517, 0.0005); near(a.y, 0.428, 0.0005)
    eq(TomTom.arrow, a.uid)
    ok(#res.alternatives >= 1, "alternatives")
    for _, alt in ipairs(res.alternatives) do ok(alt.point.npcId ~= 9001, "Horde vendor in alternatives") end
end)

test("Ironforge: Quick Chip «Починка» -> same NPC + arrow", function()
    setPos(1455, 43.6, 51.7, "Alliance")
    resetTomTom()
    local res = AG.UI.RunChip("repair")
    eq(res.npcId, 5164)
    eq(lastAdd().m, 1455)
end)

test("Ironforge (51.9,11.7): «rак отсюда до руин лордаерона добраться?» -> tram, harbor, Auberdine south pier, Southshore, Silverpine, Tirisfal, Ruins", function()
    setPos(1455, 51.9, 11.7, "Alliance")
    resetTomTom()
    local res = E.Query("rак отсюда до руин лордаерона добраться?")
    ok(res.ok, res.message)
    eq(res.placeKey, "ruinslordaeron")
    eq(res.title, "Руины Лордаэрона")
    eq(stepMaps(res), "1455,1453,1439,1424,1421,1420,1458")
    near(res.steps[1].x, 84.1); near(res.steps[1].y, 53.1)
    near(res.steps[2].x, 22.4); near(res.steps[2].y, 56.1)
    near(res.steps[3].x, 32.4); near(res.steps[3].y, 43.8)
    contains(res.steps[3].note, "не сходи в Менетиле")
    contains(res.steps[4].zoneName, "Хилсбрад")
    contains(res.steps[6].title, "Руины Лордаэрона")
    near(res.steps[6].x, 61.8); near(res.steps[6].y, 65.0)
    near(res.steps[7].x, 72.4); near(res.steps[7].y, 11.4)
    for _, s in ipairs(res.steps) do ok(s.kind ~= "zeppelin", "Alliance must not use zeppelins") end
    contains(table.concat(res.notes, " "), "Если уже открыта полётка в Южнобережье — просто долети на грифоне из Стальгорна [55.5, 47.7] до Южнобережья!")
    contains(table.concat(res.notes, " "), "[55.5, 47.7]")
    local a = lastAdd()
    eq(a.m, 1455); near(a.x, 0.841, 0.0005); near(a.y, 0.531, 0.0005)
    eq(TomTom.arrow, a.uid)
end)

test("level-safe overland: level 30 Alliance IF -> Scarlet Monastery avoids Western Plaguelands (51+)", function()
    setPos(1455, 50.0, 50.0, "Alliance")
    S.level = 30
    local res = E.Query("монастырь алого ордена")
    eq(res.placeKey, "scarlet")
    for _, s in ipairs(res.steps) do ok(s.mapID ~= 1422 and s.mapID ~= 1416, "unsafe zone " .. s.mapID) end
    eq(res.steps[#res.steps].mapID, 1420)
    near(res.steps[#res.steps].x, 82.6)
    S.level = 16
    setPos(1455, 51.9, 11.7, "Alliance")
    E.Query("rак отсюда до руин лордаерона добраться?")
end)

test("auto-advance: ZONE_CHANGED_NEW_AREA 1455 -> 1453 -> 1439 -> 1424 moves arrow to steps 2, 3, 4", function()
    local TB = AG.TomTomBridge
    eq(TB.currentRoute.activeIndex, 1)
    local removesBefore = #TomTom.removes
    chatLog = {}
    setPos(1453, 72.0, 27.6); fireZone()
    eq(TB.currentRoute.activeIndex, 2)
    eq(lastAdd().m, 1453); near(lastAdd().x, 0.224, 0.0005); near(lastAdd().y, 0.561, 0.0005)
    eq(TomTom.arrow, lastAdd().uid)
    ok(#TomTom.removes > removesBefore, "old waypoint removed")
    setPos(1439, 30.8, 41.0); fireZone()
    eq(TB.currentRoute.activeIndex, 3)
    eq(lastAdd().m, 1439); near(lastAdd().x, 0.324, 0.0005); near(lastAdd().y, 0.438, 0.0005)
    setPos(1424, 50.6, 58.6); fireZone()
    eq(TB.currentRoute.activeIndex, 4)
    eq(lastAdd().m, 1424)
    eq(activeCount(), 1, "only the active waypoint remains")
    contains(chatLog[#chatLog], "Маршрут (шаг 4/7)")
    eq(#uiErrors, 0, "UIErrorsFrame untouched (zero Midnight UI taint)")
    -- an unrelated map does not move the route backwards
    setPos(1453, 50, 50); fireZone()
    eq(TB.currentRoute.activeIndex, 4)
    -- saved for logout mid-trip
    eq(_G.WhereToDB.activeRoute.activeIndex, 4)
end)

test("arrival callback advances to the next step on the same map", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    E.Query("чертоги танов")
    local TB = AG.TomTomBridge
    setPos(1455, 60.0, 50.0); fireZone()
    eq(TB.currentRoute.activeIndex, 3)
    local cb = lastAdd().opts.callbacks.distance[15]
    ok(type(cb) == "function", "distance callback installed")
    cb("distance", lastAdd().uid, 15, 10, 20)
    eq(TB.currentRoute.activeIndex, 4)
    near(lastAdd().x, 0.276, 0.0005)
end)

test("wrong keyboard layout: «gjxbyrf» -> Починка, «gjtpl» -> Подземный поезд, «xkthnjub nfyjd» -> Чертоги Танов", function()
    setPos(1455, 43.6, 51.7, "Alliance")
    local r1 = E.Query("gjxbyrf")
    ok(r1.ok, r1.message); eq(r1.kind, "service"); eq(r1.category, "repair"); eq(r1.npcId, 5164)
    local r2 = E.Query("gjtpl")
    ok(r2.ok, r2.message); eq(r2.placeKey, "tram")
    eq(r2.steps[#r2.steps].mapID, 1455); near(r2.steps[#r2.steps].x, 84.1)
    local r3 = E.Query("xkthnjub nfyjd")
    eq(r3.placeKey, "hallofthanes")
    local r4 = E.Query("xthnjub nfyjd")
    eq(r4.placeKey, "hallofthanes")
end)

test("Horde in Orgrimmar: «Подгород» / «Руины Лордаэрона» -> gate -> Durotar zeppelin [50.8,13.8] -> Tirisfal, no Alliance transport", function()
    setPos(1454, 50.0, 50.0, "Horde")
    S.class = "WARRIOR"
    for _, q in ipairs({ "Подгород", "Руины Лордаэрона", "андерсити" }) do
        resetTomTom()
        local res = E.Query(q)
        ok(res.ok, res.message)
        eq(res.steps[1].mapID, 1454); near(res.steps[1].x, 45.4); near(res.steps[1].y, 93.8)
        eq(res.steps[2].mapID, 1411); near(res.steps[2].x, 50.8); near(res.steps[2].y, 13.8)
        contains(res.steps[2].title, "Дирижабль")
        local sawTirisfal = false
        for _, s in ipairs(res.steps) do
            ok(s.kind ~= "tram" and s.kind ~= "ship", q .. ": Horde must not use " .. tostring(s.kind))
            ok(s.mapID ~= 1453 and s.mapID ~= 1455, q .. ": Horde through Alliance city")
            if s.mapID == 1420 then sawTirisfal = true end
        end
        ok(sawTirisfal, "via Tirisfal")
        eq(res.steps[#res.steps].mapID, 1458)
        eq(lastAdd().m, 1454)
    end
end)

test("Horde: «починка» never returns Alliance-only or hostile vendors", function()
    setPos(1454, 50.0, 50.0, "Horde")
    local res = E.Query("починка")
    ok(res.ok, res.message)
    eq(res.npcId, 9002)
    local fr = NPCS[res.npcId][4]
    ok(fr == "H" or fr == "AH", "faction " .. tostring(fr))
    for _, alt in ipairs(res.alternatives) do
        local f2 = NPCS[alt.point.npcId][4]
        ok(f2 == "H" or f2 == "AH", "alt faction " .. tostring(f2))
    end
    local chip = E.Chip("flight")
    eq(chip.npcId, 3310)
end)

test("Horde to Alliance-only area falls back with a warning instead of failing", function()
    setPos(1454, 50.0, 50.0, "Horde")
    local res = E.Query("дарнас")
    ok(res.ok, res.message)
    eq(res.steps[#res.steps].mapID, 1457)
    contains(table.concat(res.notes, " "), "другой фракции")
end)

test("Active quest: in-progress -> nearest objective spawn; [ГОТОВ] -> turn-in NPC (+ TomTom arrow)", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    S.class = "ROGUE"
    resetTomTom()
    local r1 = AG.UI.RunQuest(100)
    ok(r1.ok, r1.message)
    eq(r1.mode, "objective")
    eq(r1.steps[#r1.steps].mapID, 1439); near(r1.x, 40.0); near(r1.y, 60.0)
    contains(r1.stepTitle, "Клык волка")
    contains(r1.stepTitle, "Бешеный волк")
    eq(lastAdd().m, 1439); near(lastAdd().x, 0.40, 0.0005); near(lastAdd().y, 0.60, 0.0005)
    eq(TomTom.arrow, lastAdd().uid)
    local r2 = AG.UI.RunQuest(101)
    ok(r2.ok, r2.message)
    eq(r2.mode, "turnin")
    contains(r2.title, "[ГОТОВ]")
    near(r2.x, 38.0); near(r2.y, 43.0)
    contains(r2.stepTitle, "Дозорная Линдрия")
    near(lastAdd().x, 0.38, 0.0005)
    local r3 = E.Quest(102)
    near(r3.x, 36.0); near(r3.y, 70.0)
    local r4 = E.Query("где сдать волчьи клыки")
    eq(r4.kind, "quest"); eq(r4.mode, "turnin"); near(r4.x, 36.6); near(r4.y, 45.6)
end)

test("Active quest in another zone: TravelGraph route prepended", function()
    setPos(1455, 50.0, 50.0, "Alliance")
    local r = E.Quest(100)
    ok(r.ok, r.message)
    ok(#r.steps >= 3, "multi-step")
    eq(r.steps[1].mapID, 1455)
    eq(r.steps[#r.steps].mapID, 1439)
end)

test("services in Ironforge: flight, inn, bank, auction, trainers, weapon, profession, mailbox, transport", function()
    setPos(1455, 43.6, 51.7, "Alliance")
    S.class = "ROGUE"
    eq(E.Query("полётка").npcId, 1573)
    eq(E.Query("где грифон").npcId, 1573)
    eq(E.Query("таверна").npcId, 5111)
    eq(E.Query("банк").npcId, 5099)
    eq(E.Query("аукцион").npcId, 8720)
    eq(E.Query("тренер").npcId, 5166)
    eq(E.Query("тренер разбойника").npcId, 5166)
    eq(E.Query("наставник воина").npcId, 5167)
    eq(E.Query("оружейник").npcId, 11865)
    eq(E.Query("тренер кузнечного дела").npcId, 5150)
    local m = E.Query("почта")
    ok(m.ok, m.message); near(m.x, 30.0); near(m.y, 60.0)
    local t = E.Query("транспорт")
    ok(t.ok, t.message); eq(t.category, "transport"); near(t.x, 84.1); near(t.y, 53.1)
    local s = E.Query("починка в стальгорне")
    eq(s.npcId, 5164)
end)

test("service with no candidate on this map routes to another zone", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    local r = E.Query("аукцион")
    ok(r.ok, r.message)
    eq(r.npcId, 8720)
    eq(r.steps[1].mapID, 1439)
    eq(r.steps[#r.steps].mapID, 1455)
    ok(#r.steps >= 3)
end)

test("NPC search by name (friendly) and hostile mob warning", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    local r = E.Query("капитан кьюрис")
    ok(r.ok, r.message); eq(r.kind, "npc"); near(r.x, 36.6)
    local m = E.Query("бешеный волк")
    ok(m.ok, m.message); near(m.x, 40.0)
    contains(table.concat(m.notes, " "), "враждебный")
end)

test("instance fallback: uses WhereToDB.lastOutdoorPos", function()
    setPos(1436, 42.0, 70.0, "Alliance")
    E.GetPlayerPos()
    S.mapID = 291
    S.inInstance = true
    local p = E.GetPlayerPos()
    eq(p.mapID, 1436); ok(p.stale)
    local r = E.Query("штормград")
    ok(r.ok, r.message)
    eq(r.steps[1].mapID, 1436)
    S.inInstance = false
end)

test("sub-map position resolves to its zone", function()
    S.mapID, S.x, S.y = 9999, 0.5, 0.5
    S.parentPos = { 0.72, 0.28 }
    local p = E.GetPlayerPos()
    eq(p.mapID, 1453); near(p.x, 72.0); near(p.y, 28.0)
    S.parentPos = nil
end)

test("no TomTom: Blizzard user waypoint fallback", function()
    local saved = _G.TomTom
    _G.TomTom = nil
    setPos(1453, 78.0, 32.0, "Alliance")
    local r = E.Query("поезд")
    ok(r.ok)
    ok(S.userWaypoint, "SetUserWaypoint called")
    eq(S.userWaypoint.uiMapID, 1453); near(S.userWaypoint.x, 0.72, 0.0005)
    eq(S.superTracked, true)
    AG.TomTomBridge.ClearRoute()
    eq(S.userWaypoint, nil)
    _G.TomTom = saved
end)

test("ClearOurWaypoints removes only addon pins", function()
    local userUid = TomTom:AddWaypoint(1453, 0.5, 0.5, { title = "user pin" })
    setPos(1439, 37.0, 44.0, "Alliance")
    E.Query("чертоги танов")
    AG.TomTomBridge.SetAllRouteWaypoints()
    ok(activeCount() >= 5, "all route pins + user pin")
    AG.TomTomBridge.ClearRoute()
    eq(activeCount(), 1, "only the user's own pin remains")
    ok(TomTom.active[userUid], "user pin intact")
    TomTom:RemoveWaypoint(userUid)
end)

test("restore unfinished route after login (SavedVariables)", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    E.Query("чертоги танов")
    local saved = _G.WhereToDB.activeRoute
    AG.TomTomBridge.currentRoute = nil
    _G.WhereToDB.activeRoute = saved
    setPos(1453, 50, 50)
    ok(AG.TomTomBridge.RestoreSaved(1453))
    eq(AG.TomTomBridge.currentRoute.activeIndex, 2)
end)

test("v1.2.0+: stale saved route (>30 min or legacy without savedAt) is dropped on login, not resurrected", function()
    setPos(1453, 50, 50, "Alliance")
    E.Query("чертоги танов")
    local saved = _G.WhereToDB.activeRoute
    ok(type(saved.savedAt) == "number", "save() stamps savedAt")
    AG.TomTomBridge.currentRoute = nil
    saved.savedAt = os.time() - 31 * 60
    _G.WhereToDB.activeRoute = saved
    ok(not AG.TomTomBridge.RestoreSaved(1433), "31-min-old route not restored")
    eq(_G.WhereToDB.activeRoute, nil, "stale route cleared from SavedVariables")
    _G.WhereToDB.activeRoute = { title = "Карла Гренжер", activeIndex = 1, steps = { { mapID = 1453, x = 62, y = 67.8, title = "Карла Гренжер", kind = "target", final = true } } }
    ok(not AG.TomTomBridge.RestoreSaved(1433), "legacy route without savedAt not restored")
    eq(_G.WhereToDB.activeRoute, nil)
end)

test("/wtway backward compatibility", function()
    setPos(1438, 50, 50, "Alliance")
    resetTomTom()
    SlashCmdList.WHERETOWAY("#1438 44.6 58.9 Вход; #1438 45.6 57.4 Сундук")
    eq(#AG.TomTomBridge.currentRoute.steps, 2)
    eq(lastAdd().m, 1438); near(lastAdd().x, 0.446, 0.0005)
end)

test("answers are instant: average query time < 15 ms", function()
    setPos(1455, 51.9, 11.7, "Alliance")
    local qs = { "rак отсюда до руин лордаерона добраться?", "починка", "чертоги танов", "gjtpl", "тренер",
        "Как в Чертоги Танов попасть из Абердина?", "монастырь", "бешеный волк", "транспорт", "гадгетзан" }
    local t0 = os.clock()
    local rounds = 3
    for _ = 1, rounds do for _, q in ipairs(qs) do E.Query(q) end end
    local avg = (os.clock() - t0) * 1000 / (rounds * #qs)
    io.write(string.format("        avg %.2f ms/query\n", avg))
    ok(avg < 15, string.format("avg %.2f ms", avg))
end)

--------------------------------------------------------------------------------
-- 6. Full UI smoke test
--------------------------------------------------------------------------------

print("-- UI smoke")

local function click(btn, mouse)
    ok(btn, "button exists")
    local fn = btn:GetScript("OnClick")
    ok(fn, "OnClick set")
    fn(btn, mouse or "LeftButton")
end

test("window: open, chips, tabs, search+Enter, step arrow, alternatives, clear arrow — no nil errors", function()
    local UI = AG.UI
    setPos(1455, 43.6, 51.7, "Alliance")
    S.class = "ROGUE"
    SlashCmdList.WHERETO("")
    ok(UI.frame:IsShown(), "window shown by /kuda and /wt")
    eq(UI.frame.__name, "WhereToNavigatorFrame")
    -- Midnight (16001) zero-taint: UISpecialFrames is intentionally untouched!
    local inSpecial = false
    for _, n in ipairs(UISpecialFrames) do if n == "WhereToNavigatorFrame" then inSpecial = true end end
    ok(not inSpecial, "UISpecialFrames untouched (zero Midnight taint)")
    ok(UI.searchBox.__focus, "search box focused")
    contains(UI.coords:GetText(), "Стальгорн")
    eq(#UI.chips, 8)
    local labels = {}
    for i, b in ipairs(UI.chips) do labels[i] = b:GetText() end
    eq(table.concat(labels, "|"), "Починка|Полётка|Транспорт|Таверна|Банк|Аукцион|Тренер|Оружейник")
    for _, b in ipairs(UI.chips) do
        resetTomTom()
        click(b)
        ok(UI.lastResult, "result for chip " .. b.category)
        ok(UI.lastResult.ok, "chip " .. b.category .. ": " .. tostring(UI.lastResult.message))
        eq(#TomTom.adds, 1, "chip sets arrow " .. b.category)
        contains(UI.pill.text:GetText(), "Стрелка TomTom ведёт")
    end
    click(UI.tabQuests)
    eq(UI.tab, "quests")
    contains(UI.tabQuests:GetText(), "Квесты (3)")
    -- Position #1 is ALWAYS arbitrary free-form query ("Произвольный запрос")
    ok(UI.listItems[1].isFreeMode, "Position #1 is arbitrary free query")
    contains(UI.listItems[1].text, "Произвольный запрос")
    local sawDone = false
    for _, it in ipairs(UI.listItems) do if it.text:find("[ГОТОВ]", 1, true) then sawDone = true end end
    ok(sawDone, "completed quest marked [ГОТОВ]")
    -- Click Quest row #2 -> selects quest as active context + sets arrow
    click(UI.listRows[2])
    ok(UI.selectedQuestID and UI.selectedQuestID > 0, "quest context selected on click")
    contains(UI.contextText:GetText(), "Контекст квеста")
    ok(UI.lastResult.ok, "quest row click renders route")
    -- Ask follow-up question in context of selected quest ("кому сдавать?")
    UI.searchBox:SetText("кому сдавать?")
    UI.searchBox:GetScript("OnEnterPressed")(UI.searchBox)
    ok(UI.lastResult.ok and UI.lastResult.mode == "turnin", "follow-up turn-in question in quest context")
    -- Switch back to Position #1 (Произвольный запрос)
    click(UI.listRows[1])
    eq(UI.selectedQuestID, 0, "Position #1 resets to arbitrary query mode")
    contains(UI.contextText:GetText(), "Произвольный запрос")

    click(UI.tabPlaces)
    eq(UI.tab, "places")
    local placeRow
    for i = 1, #UI.listRows do if UI.listRows[i].placeKey == "hallofthanes" then placeRow = UI.listRows[i] end end
    ok(placeRow, "Hall of Thanes listed")
    contains(placeRow.text:GetText(), "|cFF33FF66", "near-level dungeon highlighted")
    click(placeRow)
    eq(UI.lastResult.placeKey, "hallofthanes")
    ok(UI.listItems[1].text:find("Подземелья", 1, true), "dungeon header first")
    -- search box + Enter (free mode)
    UI.searchBox:SetText("руины лордаэрона")
    resetTomTom()
    UI.searchBox:GetScript("OnEnterPressed")(UI.searchBox)
    eq(UI.lastResult.placeKey, "ruinslordaeron")
    eq(#TomTom.adds, 1)
    ok(not UI.searchBox.__focus, "focus cleared after Enter")
    contains(UI.cardTitle:GetText(), "Руины Лордаэрона")
    contains(UI.cardSub:GetText(), "Маршрут: 7 шагов")
    -- step arrow buttons (4 visible at 675x465 default + step paging to step 3)
    for i = 1, UI.visibleStepSlots do ok(UI.stepRows[i]:IsShown(), "visible step row " .. i) end
    ok(UI.stepNextBtn:IsShown(), "step pager shown")
    click(UI.stepNextBtn)
    eq(UI.stepOffset, 1)
    click(UI.stepRows[2].arrowBtn)
    eq(AG.TomTomBridge.currentRoute.activeIndex, 3)
    eq(lastAdd().m, 1439)
    click(UI.allBtn)
    -- alternatives footer
    UI.searchBox:SetText("починка")
    click(UI.goBtn)
    ok(UI.altButtons[1] and UI.altButtons[1]:IsShown(), "alternative buttons")
    click(UI.altButtons[1])
    ok(UI.lastResult.ok)
    -- not found
    UI.RunSearch("абракадабра неизвестная")
    eq(UI.lastResult.ok, false)
    contains(UI.cardTitle:GetText(), "Не найдено")
    -- clear arrow
    click(UI.clearBtn)
    eq(AG.TomTomBridge.currentRoute, nil)
    eq(activeCount(), 0)
    -- mouse wheel, OnUpdate, close
    UI.cardScroll:GetScript("OnMouseWheel")(UI.cardScroll, -1)
    UI.frame:GetScript("OnUpdate")(UI.frame, 0.3)
    click(UI.closeBtn)
    ok(not UI.frame:IsShown())
end)

test("floating button, frame buttons, compartment, slash commands", function()
    local UI = AG.UI
    local fb = _G.WhereToFloatingButton
    click(fb, "LeftButton"); ok(UI.frame:IsShown())
    click(fb, "LeftButton"); ok(not UI.frame:IsShown())
    click(fb, "RightButton"); ok(UI.frame:IsShown()); eq(UI.tab, "places")
    fb:GetScript("OnDragStop")(fb)
    ok(_G.WhereToDB.buttonPos, "button position saved")
    fb:GetScript("OnEnter")(fb); fb:GetScript("OnLeave")(fb)
    -- Midnight zero-taint: WorldMapFrame and QuestLogFrame are untouched
    eq(_G.QuestLogFrame._agNavBtn, nil, "QuestLogFrame untouched (zero taint)")
    eq(_G.WorldMapFrame._agNavBtn, nil, "WorldMapFrame untouched (zero taint)")
    WhereTo_OnAddonCompartmentClick(nil, "LeftButton")
    WhereTo_OnAddonCompartmentClick(nil, "RightButton")
    for _, cmd in ipairs({ "help", "hide", "show", "reset", "clear" }) do SlashCmdList.WHERETO(cmd) end
    ok(fb:IsShown(), "button visible after reset")
    UI.frame:Hide()
    chatLog = {}
    resetTomTom()
    setPos(1455, 43.6, 51.7, "Alliance")
    SlashCmdList.WHERETO("починка")
    ok(not UI.frame:IsShown(), "/ai <query> does not force the window open")
    eq(#TomTom.adds, 1, "/ai <query> sets arrow")
    local all = table.concat(chatLog, "\n")
    contains(all, "Тургрум")
    contains(all, "[51.7, 42.8]")
    eq(SLASH_WHERETO1, "/kuda"); eq(SLASH_WHERETO2, "/куда"); eq(SLASH_WHERETO3, "/wt"); eq(SLASH_WHERETO4, "/whereto"); eq(SLASH_WHERETOWAY1, "/wtway")
    -- quest log update refresh path
    UI.Show("quests")
    AG.eventFrame:GetScript("OnEvent")(AG.eventFrame, "QUEST_LOG_UPDATE")
    AG.eventFrame:GetScript("OnEvent")(AG.eventFrame, "PLAYER_ENTERING_WORLD")
    timers = {}
end)

test("audit regression: QuestieDB ruRU NBSP (U+00A0) and real trainer titles (Оружейник, Кузнец-искусник, Врач)", function()
    local TS = AG.TextSearch
    eq(TS.Normalize("Великий\194\160наставник\194\160разбойников"), "великии наставник разбоиников" ~= "" and "великий наставник разбойников")
    -- Temporarily inject NBSP-formatted real Forever NPCs
    NPCS[99001] = { "Хоггар\194\160Гром", "Великий\194\160наставник\194\160разбойников", 19, "A", { [1537] = { { 50.1, 12.3 } } } }
    NPCS[99002] = { "Бикси\194\160Буравчик", "Оружейник", 19, "A", { [1537] = { { 61.5, 89.0 } } } }
    NPCS[99003] = { "Бенгус\194\160Глубокая\194\160Кузня", "Кузнец-искусник", 19, "A", { [1537] = { { 52.0, 41.0 } } } }
    NPCS[99004] = { "Нисcа\194\160Огневар", "Врач", 19, "A", { [1537] = { { 54.0, 58.0 } } } }
    AG.ServiceFinder.ResetIndex()
    S.class = "ROGUE"
    setPos(1455, 50.0, 12.0, "Alliance")
    local rRogue = E.Query("тренер")
    ok(rRogue.ok, rRogue.message); eq(rRogue.npcId, 99001)
    setPos(1455, 61.5, 89.0, "Alliance")
    local rWeap = E.Query("оружейник")
    ok(rWeap.ok, rWeap.message); eq(rWeap.npcId, 99002)
    setPos(1455, 52.0, 41.0, "Alliance")
    local rBs = E.Query("тренер кузнечного дела")
    ok(rBs.ok, rBs.message); eq(rBs.npcId, 99003)
    setPos(1455, 54.0, 58.0, "Alliance")
    local rFa = E.Query("тренер первой помощи")
    ok(rFa.ok, rFa.message); eq(rFa.npcId, 99004)
    local rByName = E.Query("Бенгус Глубокая Кузня")
    ok(rByName.ok, rByName.message); contains(rByName.title, "Бенгус")
    NPCS[99001], NPCS[99002], NPCS[99003], NPCS[99004] = nil, nil, nil, nil
    AG.ServiceFinder.ResetIndex()
end)

test("audit regression: arrival callback ignores initial lastdistance==nil, UnitOnTaxi, and cross-zone piers", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    E.Query("чертоги танов")
    local TB = AG.TomTomBridge
    -- Step 1 (1439 -> 1453 ship) is a cross-zone hop: no auto-clear distance callback
    eq(lastAdd().opts.cleardistance, 0)
    ok(not (lastAdd().opts.callbacks and lastAdd().opts.callbacks.distance and lastAdd().opts.callbacks.distance[15]),
        "cross-zone pier must not advance on 15yd approach")
    -- Enter Ironforge (Step 3 -> Step 4, both on 1455)
    setPos(1455, 60.0, 50.0); fireZone()
    eq(TB.currentRoute.activeIndex, 3)
    local cb = lastAdd().opts.callbacks.distance[15]
    ok(type(cb) == "function", "same-map step has arrival callback")
    -- Initial tick (lastdistance == nil) must NOT advance
    cb("distance", lastAdd().uid, 15, 5, nil)
    eq(TB.currentRoute.activeIndex, 3)
    -- Flying on taxi must NOT advance
    local oldTaxi = _G.UnitOnTaxi
    _G.UnitOnTaxi = function() return true end
    cb("distance", lastAdd().uid, 15, 10, 20)
    eq(TB.currentRoute.activeIndex, 3)
    _G.UnitOnTaxi = oldTaxi
    -- Real walking arrival advances to Step 4
    cb("distance", lastAdd().uid, 15, 10, 20)
    eq(TB.currentRoute.activeIndex, 4)
end)

test("audit regression: indoor tunnel / Deeprun Tram / Hall of Thanes with nil C_Map and no lastOutdoorPos NEVER fails", function()
    -- Reproduce exact user bug: /reload inside unmapped tunnel/tram where GetBestMapForUnit==nil and lastOutdoorPos==nil
    _G.WhereToDB.lastOutdoorPos = nil
    S.map = nil; S.x = nil; S.y = nil; S.faction = "Alliance"; S.class = "ROGUE"
    _G.GetRealZoneText = function() return "Стальгорн" end
    _G.GetSubZoneText = function() return "Старый Стальгорн" end
    resetTomTom()
    local r1 = E.Query("починка")
    ok(r1.ok, r1.message)
    eq(r1.steps[1].mapID, 1455)
    eq(#TomTom.adds, 1)

    -- Test GetInstanceInfo() for Deeprun Tram (instanceID 369)
    _G.GetSubZoneText = function() return "" end
    _G.GetRealZoneText = function() return "Подземный поезд" end
    _G.GetInstanceInfo = function() return "Подземный поезд", "party", 0, "", 5, 0, false, 369 end
    local r2 = E.Query("чертоги танов")
    ok(r2.ok, r2.message)
    eq(r2.placeKey, "hallofthanes")
    eq(r2.steps[1].mapID, 1455)

    -- Test issecretvalue protection
    _G.issecretvalue = function(v) return v == 999999 end
    S.map = 999999
    local r3 = E.Query("штормград")
    ok(r3.ok, r3.message)
    _G.issecretvalue = nil
    _G.GetInstanceInfo = nil
    _G.GetRealZoneText = nil
    _G.GetSubZoneText = nil
    setPos(1455, 50, 50, "Alliance")
end)

test("colloquial spelling, double consonants, districts & cross-faction («Огримар», «город Огримар», «Хилсбрад», «Старый город»)", function()
    setPos(1455, 50, 50, "Alliance")
    for _, q in ipairs({ "Огримар", "город Огримар", "juhbvfh", "оргримар", "огриммар" }) do
        local r = E.Query(q)
        ok(r.ok, q .. " -> " .. tostring(r.message))
        eq(r.mapID, 1454, q)
        contains(table.concat(r.notes, " "), "враждебной фракции")
    end
    -- Even when an active quest is selected on the left, typing an explicit city like "Огримар" still routes to Orgrimmar
    local rq = E.Query("город Огримар", { selectedQuestID = 2001 })
    ok(rq.ok, rq.message); eq(rq.mapID, 1454)

    eq(E.Query("Прибамбаск").mapID, 1446)
    eq(E.Query("Зулфарак").mapID, 1446)
    eq(E.Query("Телдрасил").mapID, 1438)
    eq(E.Query("Хилсбрад").mapID, 1424)
    eq(E.Query("Арати").mapID, 1417)
    eq(E.Query("Старый город").mapID, 1453)
    eq(E.Query("Луноречье").mapID, 1436)
    eq(E.Query("Расселина Теней").mapID, 1454)
end)


test("rebrand cleanliness: zero Antigravity references, Media/Icon.tga present, OptionalDeps declared", function()
    local checkFiles = { "Locale.lua", "TextSearch.lua", "TravelGraph.lua", "ServiceFinder.lua", "TomTomBridge.lua", "NavigatorEngine.lua", "MeshBridge.lua", "MinimapLine.lua", "RouteChain.lua", "QuestScout.lua", "WhereTo.lua" }
    local checkTocs = { "WhereTo.toc", "WhereTo_Forever.toc", "WhereTo_Camelot.toc", "WhereTo_Vanilla.toc" }
    for _, f in ipairs(checkFiles) do
        local s = readFile(ROOT .. "/" .. f)
        ok(not s:find("Antigravity", 1, true), f .. " still mentions Antigravity!")
    end
    for _, toc in ipairs(checkTocs) do
        local s = readFile(ROOT .. "/" .. toc)
        ok(not s:find("Antigravity", 1, true), toc .. " still mentions Antigravity!")
        contains(s, "OptionalDeps: TomTom, Questie, QuestieDB, WhereTo_Mesh, Polestar_Nav, ShortestPathForever")
        contains(s, "SavedVariables: WhereToDB")
        contains(s, "IconTexture: Interface\\AddOns\\WhereTo\\Media\\Icon")
    end
    local bxml = readFile(ROOT .. "/Bindings.xml")
    ok(not bxml:find("Antigravity", 1, true) and not bxml:find("ANTIGRAVITY", 1, true), "Bindings.xml clean")
    local iconF = io.open(ROOT .. "/Media/Icon.tga", "rb")
    ok(iconF ~= nil, "Media/Icon.tga exists")
    local iconBytes = iconF:read("*a"); iconF:close()
    eq(#iconBytes, 18 + 64 * 64 * 4, "Media/Icon.tga is valid 64x64 32-bit TGA")
end)

test("slash commands: /kuda, /куда, /wt, /whereto, /wtway, /kudaway", function()
    eq(_G.SLASH_WHERETO1, "/kuda")
    eq(_G.SLASH_WHERETO2, "/куда")
    eq(_G.SLASH_WHERETO3, "/wt")
    eq(_G.SLASH_WHERETO4, "/whereto")
    eq(_G.SLASH_WHERETOWAY1, "/wtway")
    eq(_G.SLASH_WHERETOWAY2, "/kudaway")
    setPos(1455, 50, 50, "Alliance")
    local r = AG.Slash("чертоги танов")
    ok(r and r.ok and r.placeKey == "hallofthanes")
end)

test("prerequisite diagnostic checker (/kuda check, /wt check) across all states", function()
    local pr1 = AG.CheckPrerequisites()
    ok(pr1.questieDB and pr1.tomTom and pr1.allOptimal, "all prerequisites present")
    contains(pr1.badge, "QuestieDB |TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t")
    contains(pr1.badge, "TomTom |TInterface\\RaidFrame\\ReadyCheck-Ready:12:12|t")

    local savedNpc, savedTT = _G.NpcDB, _G.TomTom
    _G.NpcDB = nil
    local pr2 = AG.CheckPrerequisites()
    ok(not pr2.questieDB and pr2.tomTom and not pr2.allOptimal)
    contains(pr2.badge, "QuestieDB |TInterface\\RaidFrame\\ReadyCheck-NotReady:12:12|t")

    _G.TomTom = nil
    local pr3 = AG.CheckPrerequisites()
    ok(not pr3.questieDB and not pr3.tomTom and not pr3.allOptimal)
    contains(pr3.badge, "TomTom |TInterface\\RaidFrame\\ReadyCheck-NotReady:12:12|t")

    _G.NpcDB, _G.TomTom = savedNpc, savedTT
    local pr4 = AG.Slash("check")
    ok(pr4 and pr4.allOptimal, "/wt check returns optimal prerequisites")
end)

test("bilingual English (enUS) UI + English queries + clean switch back to Russian (ruRU)", function()
    AG.SetLocale("enUS")
    AG.UI.RefreshLocaleLabels()
    AG.UI.RefreshList()
    contains(AG.UI.title:GetText(), "WhereTo — Azeroth Navigator")
    eq(AG.UI.chips[1]:GetText(), "Repair")
    eq(AG.UI.chips[2]:GetText(), "Flight")

    setPos(1455, 43.6, 51.7, "Alliance")
    local r1 = E.Query("how do i get to deadmines")
    ok(r1.ok, r1.message)
    eq(r1.title, "The Deadmines")
    eq(r1.zoneName, "Westfall")
    contains(r1.subtitleExtra, "dungeon lvl")

    local r2 = E.Query("nearest repair")
    ok(r2.ok, r2.message)
    eq(r2.category, "repair")

    local r3 = E.Query("city orgrimmar")
    ok(r3.ok, r3.message)
    eq(r3.title, "Orgrimmar")
    contains(table.concat(r3.notes, " "), "enemy capital")

    -- Restore Russian locale
    AG.SetLocale("ruRU")
    AG.UI.RefreshLocaleLabels()
    AG.UI.RefreshList()
    contains(AG.UI.title:GetText(), "WhereTo — Куда идти")
    eq(AG.UI.chips[1]:GetText(), "Починка")
end)

--------------------------------------------------------------------------------
-- 7. v1.1.0: 3-layer micro-navigation, flight toggle, user refinement, resizable UI
--------------------------------------------------------------------------------

print("-- v1.1.0")

local OD
local function userDB()
    _G.WhereToDB.userOverrides = _G.WhereToDB.userOverrides or {}
    return _G.WhereToDB.userOverrides
end
local function wipeUser() _G.WhereToDB.userOverrides = {} end
local function find(list, pred) for i = 1, #list do if pred(list[i]) then return list[i], i end end end

test("v1.1.0: OverridesDB loads after TravelGraph with intact NPCS / QUESTS / ENTRANCE_ZONES + helpers", function()
    OD = AG.OverridesDB
    ok(OD and OD == ns.OverridesDB, "WT.OverridesDB exported")
    local n, q = 0, 0
    for _ in pairs(OD.NPCS) do n = n + 1 end
    for _ in pairs(OD.QUESTS) do q = q + 1 end
    eq(n, 148, "OD.NPCS entries"); eq(q, 193, "OD.QUESTS entries"); eq(#OD.ENTRANCE_ZONES, 110, "ENTRANCE_ZONES")
    near(OD.NPCS[4163].x, 36.99, 0.001); near(OD.NPCS[461].classic.x, 25.3, 0.001)
    for _, fn in ipairs({ "IsForeverStormwind", "ResetCache", "GetNpc", "GetQuest", "FindEntranceZone", "ResolveTarget" }) do
        eq(type(OD[fn]), "function", "OD." .. fn)
    end
    local src = readFile(ROOT .. "/OverridesDB.lua")
    ok(src:find("function OD.ResolveTarget", 1, true) < src:find("\nreturn OD", 1, true), "helpers sit before `return OD`")
    eq(tocOrder[4], "OverridesDB.lua", "toc: OverridesDB.lua right after TravelGraph.lua")
end)

test("v1.1.0: Stormwind flavor auto-detect (NpcDB #461 probe, GetBuildInfo fallback, cache + ResetCache)", function()
    OD.ResetCache()
    eq(OD.IsForeverStormwind(), true, "no probe, no GetBuildInfo -> WoW Forever default")
    _G.GetBuildInfo = function() return "1.15.8", "60000", "Dec 1 2026", 11508 end
    eq(OD.IsForeverStormwind(), true, "cached until ResetCache")
    OD.ResetCache(); eq(OD.IsForeverStormwind(), false, "interface 11508 -> Classic Era")
    _G.GetBuildInfo = function() return "1.60.1", "70000", "Dec 1 2026", 16001 end
    OD.ResetCache(); eq(OD.IsForeverStormwind(), true, "interface 16001 -> Forever")
    _G.GetBuildInfo = nil
    NPCS[461] = { "Демизетта Клойс", "Тренер чернокнижников", F.TRAINER, "A", { [1519] = { { 25.3, 78.7 } } } }
    OD.ResetCache(); eq(OD.IsForeverStormwind(), false, "#461 spawn x < 32 -> Classic Era")
    local c = OD.GetNpc(461)
    near(c.x, 25.3); near(c.via[2].x, 27.2); near(c.via[2].y, 78.1)
    near(OD.NPCS[461].x, 39.24, 0.001, "raw table untouched")
    NPCS[461][5] = { [1519] = { { 39.24, 84.96 } } }
    OD.ResetCache(); eq(OD.IsForeverStormwind(), true, "#461 spawn x >= 32 -> Forever")
    near(OD.GetNpc(461).via[2].x, 40.64, 0.001)
    NPCS[461] = nil
    OD.ResetCache()
end)

test("v1.1.0: ResolveTarget priority — user override > curated NPC > quest > entrance zone (smallest circle)", function()
    wipeUser()
    local r = OD.ResolveTarget({ mapID = 1457, x = 37.0, y = 21.9, npcId = 4163 })
    eq(r.layer, 2); near(r.vias[1].x, 31.84, 0.001); near(r.x, 37.0, 0.001, "QuestieDB x kept")
    contains(r.note, "дупл")
    -- far-away spawn of the same id: curated via does not apply (sanity radius)
    eq(OD.ResolveTarget({ mapID = 1457, x = 80, y = 80, npcId = 4163 }).vias, nil)
    -- QuestieDB lacks spawns -> curated point
    local r0 = OD.ResolveTarget({ mapID = 1457, npcId = 4163 })
    near(r0.x, 36.99, 0.001); near(r0.y, 21.91, 0.001)
    -- quest layer
    local rq = OD.ResolveTarget({ mapID = 2521, x = 50, y = 30, questID = 92517 })
    eq(rq.layer, 2); near(rq.vias[1].x, 48.81, 0.001)
    eq(OD.ResolveTarget({ mapID = 2521, x = 50, y = 30, questID = 92517, noQuestVia = true }).layer, nil, "turn-in NPC does not take the objective cave")
    -- entrance zone: point inside the rogue burrow circle, no npc / quest
    local rz = OD.ResolveTarget({ mapID = 1457, x = 37.4, y = 21.2 })
    eq(rz.layer, 2); near(rz.vias[1].x, 31.84, 0.001)
    local ez = OD.FindEntranceZone(1457, 37.4, 21.2)
    eq(ez.id, "ez_1457_rogue_burrow")
    eq(OD.FindEntranceZone(1457, 70, 70), nil)
    -- smallest radius wins among overlapping circles
    local best
    for _, z in ipairs(OD.ENTRANCE_ZONES) do
        if z.mapID == 1439 and AG.TravelGraph.Yards(1439, z.centerX, z.centerY, 55.66, 34.89) <= z.radiusYards then
            if not best or z.radiusYards < best.radiusYards then best = z end
        end
    end
    eq(OD.FindEntranceZone(1439, 55.66, 34.89).id, best.id, "smallest circle")
    -- Layer 3 beats everything
    userDB()["npc:4163"] = { key = "npc:4163", exact = { mapID = 1457, x = 36.0, y = 20.0 }, via = { { mapID = 1457, x = 30.0, y = 15.0, title = "Мой вход" } }, note = "под корнями" }
    local ru = OD.ResolveTarget({ mapID = 1457, x = 37.0, y = 21.9, npcId = 4163 })
    eq(ru.layer, 3); ok(ru.hasUserOverride); eq(ru.overrideKey, "npc:4163")
    near(ru.x, 36.0); near(ru.y, 20.0); near(ru.vias[1].x, 30.0)
    contains(ru.note, "под корнями")
    -- user exact without own via: entrance circle around the new point still applies
    userDB()["npc:4163"] = { key = "npc:4163", exact = { mapID = 1457, x = 37.3, y = 21.5 } }
    local rx = OD.ResolveTarget({ mapID = 1457, x = 37.0, y = 21.9, npcId = 4163 })
    near(rx.vias[1].x, 31.84, 0.001)
    userDB()["npc:4163"].noVia = true
    eq(OD.ResolveTarget({ mapID = 1457, x = 37.0, y = 21.9, npcId = 4163 }).vias, nil, "noVia")
    -- spatial "spot:" match within 18 yards
    wipeUser()
    userDB()["spot:1457:50:50"] = { key = "spot:1457:50:50", spot = { mapID = 1457, x = 50.2, y = 50.3 }, exact = { mapID = 1457, x = 51, y = 51 } }
    eq(OD.ResolveTarget({ mapID = 1457, x = 50.6, y = 50.9 }).overrideKey, "spot:1457:50:50")
    eq(OD.ResolveTarget({ mapID = 1457, x = 55, y = 55 }).hasUserOverride, nil, "too far for the spot")
    wipeUser()
end)

test("v1.1.0: TG.Route accepts target.vias (multi-step) and legacy target.via; close waypoints merge", function()
    local TG = AG.TravelGraph
    local start = { mapID = 1439, x = 37, y = 44 }
    local tgt = { mapID = 1457, x = 37.0, y = 21.9, title = "T", vias = {
        { mapID = 1457, x = 40.0, y = 30.0, title_ru = "Первый", title_en = "First" },
        { mapID = 1457, x = 40.5, y = 30.5, title_ru = "Рядом", title_en = "Near" },
        { mapID = 1457, x = 31.8, y = 16.7, title_ru = "Вход", title_en = "Entrance", note_ru = "вниз", note_en = "down" } } }
    local r = TG.Route(start, tgt, { faction = "Alliance", noFlightAlt = true })
    eq(stepMaps(r), "1439,1438,1457,1457,1457")
    eq(r.steps[3].title, "Рядом", "consecutive waypoints < 1.5 merged into the later one")
    eq(r.steps[4].title, "Вход"); eq(r.steps[4].note, "вниз"); eq(r.steps[4].kind, "walk")
    for i = 1, #r.steps do eq(r.steps[i].index, i) end
    local legacy = TG.Route(start, { mapID = 1457, x = 37.0, y = 21.9, via = { mapID = 1457, x = 31.8, y = 16.7, title = "Вход" } }, { faction = "Alliance", noFlightAlt = true })
    eq(stepMaps(legacy), "1439,1438,1457,1457")
    near(legacy.steps[3].x, 31.8)
end)

local function injectTrainers()
    NPCS[4163] = { "Сиарна", "Тренер разбойников", F.TRAINER, "A", { [1657] = { { 37.0, 21.9 } } } }
    NPCS[461] = { "Демизетта Клойс", "Тренер чернокнижников", F.TRAINER, "A", { [1519] = { { 39.24, 84.96 } } } }
    AG.ServiceFinder.ResetIndex()
    OD.ResetCache()
end
local function removeTrainers()
    NPCS[4163], NPCS[461] = nil, nil
    AG.ServiceFinder.ResetIndex()
    OD.ResetCache()
end

test("v1.1.0: Darnassus rogue trainer, same map — Hollow Tree Burrow Entrance [31.8, 16.7] before Syurna [37.0, 21.9]", function()
    injectTrainers()
    wipeUser()
    _G.WhereToDB.preferFlight = nil
    S.class = "ROGUE"
    setPos(1457, 40.0, 50.0, "Alliance")
    resetTomTom()
    local res = E.Query("тренер")
    ok(res.ok, res.message)
    eq(res.npcId, 4163)
    eq(#res.steps, 2, "same-map route now carries the via")
    eq(res.steps[1].mapID, 1457); near(res.steps[1].x, 31.8); near(res.steps[1].y, 16.7)
    contains(res.steps[1].title, "Вход в подземное дупло")
    eq(res.steps[1].kind, "walk")
    near(res.steps[2].x, 37.0); near(res.steps[2].y, 21.9)
    contains(res.steps[2].note, "Под землёй")
    near(lastAdd().x, 0.318, 0.0005, "arrow on the burrow entrance")
    eq(lastAdd().opts.arrivaldistance, 15); ok(lastAdd().opts.callbacks.distance[15], "walk step auto-advances at 15 yd")
    ok(res.yards and res.yards > 0)
    -- chip path gives the same answer
    eq(AG.UI.RunChip("class_trainer").steps[1].x, res.steps[1].x)
end)

test("v1.1.0: Darnassus, player already inside the burrow [36.2, 21.3] — entrance step skipped", function()
    setPos(1457, 36.2, 21.3, "Alliance")
    local res = E.Query("тренер")
    ok(res.ok, res.message)
    eq(#res.steps, 1)
    near(res.steps[1].x, 37.0); near(res.steps[1].y, 21.9)
    -- stale (instance) position never skips
    local TG = AG.TravelGraph
    local st = TG.AppendVias({}, { { mapID = 1457, x = 31.84, y = 16.69 } }, { mapID = 1457, x = 36.2, y = 21.3, stale = true }, 1457, 37.0, 21.9)
    eq(#st, 1, "stale coordinates keep the entrance")
end)

test("v1.1.0: Auberdine -> Darnassus rogue trainer: ship [33.2, 40.2] -> portal -> burrow entrance -> Syurna", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    _G.WhereToDB.preferFlight = nil
    resetTomTom()
    local res = E.Query("тренер")
    ok(res.ok, res.message)
    eq(res.npcId, 4163)
    eq(stepMaps(res), "1439,1438,1457,1457")
    eq(res.steps[1].kind, "ship"); near(res.steps[1].x, 33.2); near(res.steps[1].y, 40.2)
    near(res.steps[2].x, 55.9); near(res.steps[2].y, 90.0)
    near(res.steps[3].x, 31.8); near(res.steps[3].y, 16.7)
    near(res.steps[4].x, 37.0); near(res.steps[4].y, 21.9)
    ok(res.hasFlightOption, "flight alternative offered"); eq(res.usingFlight, false)
    eq(res.steps, res.groundSteps)
    eq(lastAdd().m, 1439); near(lastAdd().x, 0.332, 0.0005)
end)

test("v1.1.0: flight toggle — Auberdine FM [36.3, 45.6] -> Rut'theran portal [55.9, 90.0] -> entrance [31.8, 16.7] -> Syurna", function()
    setPos(1439, 37.0, 44.0, "Alliance")
    local res = E.Query("тренер")
    resetTomTom()
    E.ToggleFlightMode(res)
    eq(_G.WhereToDB.preferFlight, true, "choice remembered")
    eq(res.usingFlight, true); eq(res.steps, res.flightSteps)
    eq(stepMaps(res), "1439,1438,1457,1457")
    local s1 = res.steps[1]
    eq(s1.kind, "flight"); near(s1.x, 36.3); near(s1.y, 45.6); eq(s1.toMapID, 1438)
    eq(s1.title, "Полётка: Аубердин -> Рут'теран")
    eq(s1.note, "Лети на грифоне до точки: Рут'теран (если маршрут уже открыт)")
    near(res.steps[2].x, 55.9); near(res.steps[2].y, 90.0)
    near(res.steps[3].x, 31.8); near(res.steps[3].y, 16.7)
    near(res.steps[4].x, 37.0); near(res.steps[4].y, 21.9)
    for i = 1, #res.steps do eq(res.steps[i].index, i) end
    -- TomTom: arrow locked on the flight master (no 15 yd auto-advance), landing jumps ahead
    local a = lastAdd()
    eq(a.m, 1439); near(a.x, 0.363, 0.0005); eq(a.opts.cleardistance, 0)
    ok(not (a.opts.callbacks and a.opts.callbacks.distance and a.opts.callbacks.distance[15]), "flight step waits")
    setPos(1438, 58.4, 94.0); fireZone()
    eq(AG.TomTomBridge.currentRoute.activeIndex, 2)
    -- next query keeps the preferred mode
    setPos(1439, 37.0, 44.0)
    local again = E.Query("тренер")
    eq(again.usingFlight, true); eq(again.steps[1].kind, "flight")
    E.ToggleFlightMode(again, false)
    eq(_G.WhereToDB.preferFlight, false); eq(again.steps[1].kind, "ship")
    -- English labels
    AG.SetLocale("enUS")
    local en = E.Query("trainer")
    E.ToggleFlightMode(en, true)
    eq(en.steps[1].title, "Flight Path: Auberdine -> Rut'theran Village")
    eq(en.steps[1].note, "Fly to Rut'theran Village (if flight path is unlocked)")
    eq(en.steps[3].title, "Hollow Tree Burrow Entrance (under roots)")
    E.ToggleFlightMode(en, false)
    AG.SetLocale("ruRU")
    _G.WhereToDB.preferFlight = nil
    -- same-zone / trivial routes get no flight offer
    setPos(1457, 40.0, 50.0)
    eq(E.Query("тренер").hasFlightOption, false)
end)

test("v1.1.0: Stormwind warlock trainer — Slaughtered Lamb entrance [40.6, 84.9] -> Demisette [39.2, 85.0]; Classic layout [27.2, 78.1]", function()
    S.class = "WARLOCK"
    setPos(1453, 60.0, 70.0, "Alliance")
    local res = E.Query("тренер")
    ok(res.ok, res.message)
    eq(res.npcId, 461)
    eq(#res.steps, 3)
    near(res.steps[1].x, 42.3); near(res.steps[1].y, 81.8)
    near(res.steps[2].x, 40.6); near(res.steps[2].y, 84.9)
    contains(res.steps[2].title, "Забитый ягнёнок")
    near(res.steps[3].x, 39.2); near(res.steps[3].y, 85.0)
    -- Classic Era: QuestieDB has the old spot -> `.classic` layout
    NPCS[461][5] = { [1519] = { { 25.3, 78.7 } } }
    AG.ServiceFinder.ResetIndex(); OD.ResetCache()
    local c = E.Query("тренер")
    ok(c.ok, c.message)
    eq(#c.steps, 3)
    near(c.steps[1].x, 29.2); near(c.steps[1].y, 74.0)
    near(c.steps[2].x, 27.2); near(c.steps[2].y, 78.1)
    near(c.steps[3].x, 25.3); near(c.steps[3].y, 78.7)
    NPCS[461][5] = { [1519] = { { 39.24, 84.96 } } }
    AG.ServiceFinder.ResetIndex(); OD.ResetCache()
    S.class = "ROGUE"
end)

test("v1.1.0: ENTRANCE_ZONES caves + WoW Forever Zephras Isle (2521) houses/caves are prepended automatically", function()
    setPos(2521, 60.0, 75.0, "Alliance")
    local house = E.RouteToPointResult({ mapID = 2521, x = 65.58, y = 65.63, npcId = 252666 }, "Командир Бельгилос")
    eq(#house.steps, 2)
    near(house.steps[1].x, 65.7); near(house.steps[1].y, 65.6)
    contains(house.steps[1].title, "Вход в дом")
    eq(house.npcId, 252666)
    local ez = OD.FindEntranceZone(2521, 49.6, 34.4)
    ok(ez, "bandit cave circle")
    local cave = E.RouteToPointResult({ mapID = 2521, x = 49.6, y = 34.4 }, "Бандит")
    eq(#cave.steps, 2)
    near(cave.steps[1].x, ez.via[1].x); near(cave.steps[1].y, ez.via[1].y)
    contains(cave.steps[2].note or "", OD.LocalNote(ez):sub(1, 10))
    -- cross-zone into a cave: Darkshore cave circle from Auberdine
    setPos(1439, 37.0, 44.0)
    local z = OD.ENTRANCE_ZONES[find(OD.ENTRANCE_ZONES, function(e) return e.id == "cave_1439_112" end) and select(2, find(OD.ENTRANCE_ZONES, function(e) return e.id == "cave_1439_112" end))]
    local cz = E.RouteToPointResult({ mapID = 1439, x = z.centerX, y = z.centerY }, "Пещера")
    near(cz.steps[#cz.steps - 1].x, AG.TravelGraph.Round1(OD.FindEntranceZone(1439, z.centerX, z.centerY).via[1].x))
    -- places keep their curated via, quest objectives use OD.QUESTS
    eq(OD.ResolveTarget({ mapID = 1455, x = 27.6, y = 47.8, placeKey = "hallofthanes", via = AG.TravelGraph.PLACES.hallofthanes.via }).layer, "place")
end)

test("v1.1.0: MarkEntranceHere (Layer 3 via, in-place update within 8 yd, indoor rejection)", function()
    wipeUser()
    setPos(1457, 40.0, 50.0, "Alliance")
    local res = E.Query("тренер")
    eq(E.TargetOverrideKey(res), "npc:4163")
    setPos(1457, 30.5, 15.5)
    local okE, key, v = E.MarkEntranceHere(res)
    ok(okE, key); eq(key, "npc:4163")
    near(v.x, 30.5); eq(v.title, AG.L.USER_ENTRANCE_TITLE)
    eq(#userDB()["npc:4163"].via, 1)
    ok(res.hasUserOverride, "result recomputed immediately")
    setPos(1457, 40.0, 50.0)
    local r2 = AG.Engine.RecomputeResult(res)
    near(r2.steps[1].x, 30.5, 0.06, "user via replaces the curated chain"); eq(#r2.steps, 2)
    -- nearby mark updates in place, a custom note becomes the title
    E.MarkEntranceHere(res, "под корнями", { mapID = 1457, x = 30.9, y = 15.8 })
    eq(#userDB()["npc:4163"].via, 1); near(userDB()["npc:4163"].via[1].x, 30.9); eq(userDB()["npc:4163"].via[1].title, "под корнями")
    -- far mark appends (multi-step user chain)
    E.MarkEntranceHere(res, "дверь", { mapID = 1457, x = 34.0, y = 19.0 })
    eq(#userDB()["npc:4163"].via, 2)
    eq(#res.steps, 3)
    -- inside an instance: rejected
    S.inInstance = true
    local okI, err = E.MarkEntranceHere(res)
    eq(okI, false); eq(err, AG.L.ERR_REFINE_INDOOR)
    S.inInstance = false
    eq(E.MarkEntranceHere(nil), false)
end)

test("v1.1.0: MarkExactHere with UnitGUID(\"target\") NPC auto-detection; NpcPoints ranks by the corrected point", function()
    wipeUser()
    setPos(1457, 36.5, 21.0, "Alliance")
    local res = E.RouteToPointResult({ mapID = 1457, x = 37.0, y = 21.9 }, "Цель", nil, "npc")
    eq(res.npcId, nil)
    eq(E.TargetOverrideKey(res), "spot:1457:37:22")
    _G.UnitExists = function(u) return u == "target" end
    _G.UnitGUID = function(u) return "Creature-0-4170-0-12-4163-00004ABCDE" end
    local okX, key, ex = E.MarkExactHere(res)
    _G.UnitExists, _G.UnitGUID = nil, nil
    ok(okX, key); eq(key, "npc:4163"); eq(res.npcId, 4163)
    near(ex.x, 36.5); near(ex.y, 21.0)
    near(res.x, 36.5); near(res.y, 21.0)
    local pts = AG.ServiceFinder.NpcPoints(4163)
    eq(#pts, 1); ok(pts[1].userExact); near(pts[1].x, 36.5)
    -- custom note + explicit position, rejection of indoor/stale
    local okN = E.MarkExactHere(res, "у колонны", { mapID = 1457, x = 36.8, y = 21.4 })
    ok(okN); eq(userDB()["npc:4163"].note, "у колонны")
    eq((E.MarkExactHere(res, nil, { mapID = 1457, x = 36, y = 21, stale = true })), false)
    wipeUser()
    near(AG.ServiceFinder.NpcPoints(4163)[1].x, 37.0, 0.06, "QuestieDB spawn again")
end)

test("v1.1.0: RefineFreeText — «31.8 16.7 вход в пещеру» (entrance), «#1457 31.8, 16.7» (exact), «за водопадом» (note)", function()
    wipeUser()
    setPos(1457, 40.0, 50.0, "Alliance")
    local res = E.Query("тренер")
    local okA, kindA, keyA = E.RefineFreeText(res, "31.8 16.7 вход в пещеру")
    ok(okA, kindA); eq(kindA, "entrance"); eq(keyA, "npc:4163")
    local via = userDB()["npc:4163"].via[1]
    eq(via.mapID, 1457); near(via.x, 31.8); near(via.y, 16.7); eq(via.title, "вход в пещеру")
    local okB, kindB = E.RefineFreeText(res, "#1457 36.4, 21.0")
    ok(okB); eq(kindB, "exact")
    near(userDB()["npc:4163"].exact.x, 36.4); near(res.steps[#res.steps].x, 36.4)
    local okC, kindC = E.RefineFreeText(res, "за водопадом")
    ok(okC); eq(kindC, "note"); eq(userDB()["npc:4163"].note, "за водопадом")
    contains(res.steps[#res.steps].note, "за водопадом")
    eq(E.RefineFreeText(res, "36.4, 21.0 second floor", "entrance") and select(2, E.RefineFreeText(res, "36.4, 21.0 second floor", "entrance")), "entrance")
    eq(select(2, E.RefineFreeText(res, "45 55 upstairs")), "entrance", "English keyword")
    local bad, err = E.RefineFreeText(res, "150 20 вход")
    eq(bad, false); eq(err, AG.L.ERR_REFINE_COORDS)
    eq((E.RefineFreeText(res, "#1457 вход")), false)
    eq((E.RefineFreeText(res, "   ")), false)
    ok(E.IsEntranceText("Спуск в ПОДВАЛ") and E.IsEntranceText("Second Floor") and not E.IsEntranceText("за водопадом"))
end)

test("v1.1.0: ResetUserOverride deletes the key and recomputes the route", function()
    setPos(1457, 40.0, 50.0, "Alliance")
    local res = E.Query("тренер")
    ok(res.hasUserOverride, "override from previous test applies")
    local had, key = E.ResetUserOverride(res)
    ok(had); eq(key, "npc:4163")
    eq(userDB()["npc:4163"], nil)
    eq(res.hasUserOverride, false)
    near(res.steps[1].x, 31.8); near(res.steps[#res.steps].x, 37.0)
    eq((E.ResetUserOverride(res)), false, "nothing left to reset")
end)

test("v1.1.0: ExportUserOverrides / ImportUserOverrides round-trip (escapes | ; : %, chat || and glued records)", function()
    wipeUser()
    local uo = userDB()
    uo["npc:4163"] = { key = "npc:4163", mapID = 1457, exact = { mapID = 1457, x = 36.45, y = 21.0 },
        via = { { mapID = 1457, x = 31.8, y = 16.7, title = "Вход: корни; 100% | лево" }, { mapID = 1457, x = 34, y = 19, title = "Дверь" } },
        note = "за водопадом: 2 этаж" }
    uo["place:hallofthanes"] = { key = "place:hallofthanes", mapID = 1455, via = { { mapID = 1455, x = 40, y = 50, title = "Паутина" } } }
    uo["spot:2521:50:34"] = { key = "spot:2521:50:34", mapID = 2521, note = "пещера бандитов" }
    local text, n = E.ExportUserOverrides()
    eq(n, 3)
    local lines = {}
    for l in text:gmatch("[^\n]+") do lines[#lines + 1] = l end
    eq(lines[1], "# WhereTo User Overrides v1.1.0")
    eq(lines[2], "WHERETO1|npc:4163|1457|1457:36.5:21.0|1457:31.8:16.7:Вход%3A корни%3B 100%25 %7C лево;1457:34.0:19.0:Дверь|за водопадом%3A 2 этаж")
    eq(lines[3], "WHERETO1|place:hallofthanes|1455||1455:40.0:50.0:Паутина|")
    eq(lines[4], "WHERETO1|spot:2521:50:34|2521|||пещера бандитов")
    wipeUser()
    local imp, rej = E.ImportUserOverrides(text .. "\nWHERETO1|bogus|1||| x\nmalformed line")
    eq(imp, 3); eq(rej, 1)
    local e = userDB()["npc:4163"]
    eq(e.mapID, 1457); near(e.exact.x, 36.5); eq(#e.via, 2)
    eq(e.via[1].title, "Вход: корни; 100% | лево"); eq(e.note, "за водопадом: 2 этаж")
    eq(userDB()["spot:2521:50:34"].spot.x, 50)
    local again = E.ExportUserOverrides()
    eq(again, text, "stable round-trip")
    -- chat: pipes typed as ||, several records on one line, via /kuda import
    wipeUser()
    local oneLine = (lines[2] .. " " .. lines[3]):gsub("|", "||")
    chatLog = {}
    eq(SlashCmdList.WHERETO("import " .. oneLine), nil)
    eq(AG.Slash("import " .. oneLine), 2)
    eq(userDB()["place:hallofthanes"].via[1].title, "Паутина")
    contains(table.concat(chatLog, "\n"), "Импортировано уточнений: 2")
    wipeUser()
end)

test("v1.1.0: TargetOverrideKey priority npc > quest > place > spot, spot key from the original point", function()
    eq(E.TargetOverrideKey({ npcId = 5, questID = 7, placeKey = "x", mapID = 1, x = 1, y = 1 }), "npc:5")
    eq(E.TargetOverrideKey({ questID = 7, placeKey = "x" }), "quest:7")
    eq(E.TargetOverrideKey({ questID = 7, placeKey = "x", target = { noQuestVia = true } }), "place:x")
    eq(E.TargetOverrideKey({ placeKey = "tram" }), "place:tram")
    eq(E.TargetOverrideKey({ mapID = 1457, x = 31.84, y = 16.5, origX = 30.4, origY = 15.6, origMapID = 1457 }), "spot:1457:30:16")
    eq(E.TargetOverrideKey({}), nil)
    setPos(1455, 50, 50, "Alliance")
    local p = E.Query("чт")
    eq(E.TargetOverrideKey(p), "place:hallofthanes")
    E.MarkEntranceHere(p, "Мой спуск", { mapID = 1455, x = 40, y = 50 })
    local p2 = E.Query("чт")
    ok(p2.hasUserOverride); contains(p2.steps[1].title, "Мой спуск")
    eq(p2.steps[#p2.steps].mapID, 1455); near(p2.steps[#p2.steps].x, 27.6)
    E.ResetUserOverride(p2)
    contains(E.Query("чт").steps[1].title, "Высокий Трон")
    wipeUser()
end)

local function shownCount(list, from, to)
    local n = 0
    for i = from, to do if list[i] and list[i]:IsShown() then n = n + 1 end end
    return n
end

test("v1.1.0: OS-style resizable window (UI.Relayout 460x320 / 920x700, bounds, grip, OnSizeChanged, saved size & migration)", function()
    local UI = AG.UI
    setPos(1455, 51.9, 11.7, "Alliance")
    UI.Show("quests")
    UI.RunSearch("руины лордаэрона")
    eq(#UI.listRows, 22, "pool of 22 list rows")
    eq(UI.W, 675); eq(UI.H, 465); eq(UI.visibleListSlots, 11); eq(UI.visibleStepSlots, 4)
    eq(UI.LEFT_W, 222); eq(UI.RIGHT_W, 425)
    UI.Relayout(460, 320)
    eq(UI.frame.__w, 460); eq(UI.frame.__h, 320)
    eq(UI.LEFT_W, 164); eq(UI.RIGHT_W, 268); eq(UI.visibleListSlots, 6); eq(UI.visibleStepSlots, 2)
    eq(UI.left.__w, 164); eq(UI.right.__w, 278); eq(UI.searchBox.__w, 294); eq(UI.footer.__w, 436)
    ok(UI.tabQuests.__w + UI.tabPlaces.__w <= UI.LEFT_W, "tabs fit within compact left column")
    eq(shownCount(UI.listRows, 7, 22), 0, "rows beyond 6 hidden")
    eq(shownCount(UI.stepRows, 1, #UI.stepRows), 2, "two step rows at minimum height")
    ok(UI.stepNextBtn:IsShown(), "step paging")
    eq(UI.chips[8].__w, math.floor((460 - 24 - 28) / 8))
    UI.Relayout(920, 700)
    eq(UI.LEFT_W, 260); eq(UI.RIGHT_W, 632); eq(UI.visibleListSlots, 21); eq(UI.visibleStepSlots, 8)
    eq(shownCount(UI.stepRows, 1, #UI.stepRows), 7, "all 7 steps visible")
    eq(UI.stepRows[1].__w, 628)
    UI.Relayout(2000, 100)
    eq(UI.W, 980); eq(UI.H, 320, "clamped to bounds")
    -- grip + OnSizeChanged
    ok(UI.resizeGrip, "grip"); eq(UI.resizeGrip.__w, 18)
    UI.resizeGrip:GetScript("OnMouseDown")(UI.resizeGrip, "LeftButton")
    UI.frame:SetSize(800, 600)
    UI.resizeGrip:GetScript("OnMouseUp")(UI.resizeGrip, "LeftButton")
    eq(_G.WhereToDB.windowSize.w, 800); eq(_G.WhereToDB.windowSize.h, 600); eq(UI.W, 800)
    UI.frame:GetScript("OnSizeChanged")(UI.frame, 700, 500)
    eq(UI.W, 700); eq(UI.H, 500)
    -- legacy oversized windowSize (version nil) resets cleanly on Create / reset command
    _G.WhereToDB.windowSize = { w = 760, h = 511 }
    _G.WhereToDB.windowSizeVersion = nil
    UI.frame = nil
    UI.Create()
    eq(UI.W, 675); eq(UI.H, 465); eq(_G.WhereToDB.windowSizeVersion, 3)
    UI.Relayout(820, 620)
    AG.Slash("reset")
    eq(UI.W, 675); eq(UI.H, 465)
    eq(_G.WhereToDB.windowSize, nil)
    eq(UI.visibleListSlots, 11)
end)

test("v1.1.0: Mini-Tracker HUD (UI.SetMiniMode true/false, step line, ◀ ▶ buttons, auto-update)", function()
    local UI = AG.UI
    setPos(1455, 51.9, 11.7, "Alliance")
    UI.RunSearch("руины лордаэрона")
    eq(UI.miniBtn:GetText(), "Мини")
    click(UI.miniBtn)
    local mf = _G.WhereToMiniFrame
    ok(mf and mf:IsShown(), "mini shown"); ok(not UI.frame:IsShown(), "main window hidden")
    eq(_G.WhereToDB.miniMode, true); eq(mf.__strata, "MEDIUM"); eq(mf.__w, 284); eq(mf.__h, 108)
    contains(mf.stepText:GetText(), "Шаг 1/7: Подземный поезд")
    contains(mf.title:GetText(), "Руины Лордаэрона")
    click(mf.nextBtn)
    eq(AG.TomTomBridge.currentRoute.activeIndex, 2)
    contains(mf.stepText:GetText(), "Шаг 2/7")
    click(mf.prevBtn)
    contains(mf.stepText:GetText(), "Шаг 1/7")
    setPos(1453, 72.0, 27.6); fireZone()
    contains(mf.stepText:GetText(), "Шаг 2/7", "auto-updates when TomTomBridge advances")
    mf:GetScript("OnDragStop")(mf)
    ok(_G.WhereToDB.miniPos, "mini position saved")
    click(mf.expandBtn)
    ok(not mf:IsShown()); ok(UI.frame:IsShown()); eq(_G.WhereToDB.miniMode, false)
    eq(UI.SetMiniMode(true), true); click(mf.closeBtn)
    ok(not mf:IsShown()); eq(_G.WhereToDB.miniMode, false)
    AG.Slash("mini"); ok(mf:IsShown())
    AG.Slash("mini"); ok(not mf:IsShown())
    UI.frame:Hide()
end)

test("v1.1.0: 3x smaller floating button 68x20 (/kuda | /wt label), /kuda scale 75|100|125", function()
    local UI = AG.UI
    local fb = _G.WhereToFloatingButton
    eq(fb.__w, 68); eq(fb.__h, 20)
    ok(156 * 28 / (fb.__w * fb.__h) >= 3.2, "area at least 3.2x smaller")
    eq(UI.floatLabel:GetText(), AG.ICON .. " |cFF00FFAA/kuda|r")
    AG.SetLocale("enUS"); UI.RefreshLocaleLabels()
    eq(UI.floatLabel:GetText(), AG.ICON .. " |cFF00FFAA/wt|r")
    AG.SetLocale("ruRU"); UI.RefreshLocaleLabels()
    SlashCmdList.WHERETO("scale 75")
    eq(_G.WhereToDB.buttonScale, 0.75); eq(fb.__scale, 0.75)
    eq(AG.Slash("scale 125"), true); eq(fb.__scale, 1.25)
    eq(AG.Slash("scale 50"), false); eq(fb.__scale, 1.25, "invalid scale ignored")
    eq(AG.Slash("масштаб 100"), true); eq(fb.__scale, 1.0)
    -- Shift-drag still never turns into a click
    fb:GetScript("OnMouseDown")(fb, "LeftButton")
    fb:GetScript("OnMouseUp")(fb, "LeftButton")
    click(fb, "LeftButton"); ok(UI.frame:IsShown()); click(fb, "LeftButton"); ok(not UI.frame:IsShown())
end)

test("v1.1.2: route card — explicit [Своим ходом] + [Через полётку] mode buttons + refinement bar ([Вход здесь] [Это здесь] [Уточнить] [Сброс] [Экспорт])", function()
    local UI = AG.UI
    wipeUser()
    _G.WhereToDB.preferFlight = nil
    S.class = "ROGUE"
    setPos(1439, 37.0, 44.0, "Alliance")
    UI.Show("quests")
    UI.RunSearch("тренер")
    ok(UI.lastResult.hasFlightOption)
    ok(UI.modeBar:IsShown() and UI.groundBtn:IsShown() and UI.flightBtn:IsShown(), "both explicit mode buttons visible")
    eq(UI.groundBtn._active, true); eq(UI.flightBtn._active, false)
    contains(UI.groundBtn:GetText(), "Своим ходом")
    eq(UI.flightBtn:GetText(), "Через полётку")
    -- Clicking [Своим ходом] when already active keeps it ON (never flips!)
    click(UI.groundBtn)
    eq(UI.lastResult.usingFlight, false); eq(UI.lastResult.steps[1].kind, "ship")
    eq(UI.groundBtn._active, true); eq(UI.flightBtn._active, false)
    -- Clicking [Через полётку] turns ON flight mode
    click(UI.flightBtn)
    eq(UI.lastResult.usingFlight, true); eq(UI.lastResult.steps[1].kind, "flight")
    eq(UI.flightBtn._active, true); eq(UI.groundBtn._active, false)
    contains(UI.flightBtn:GetText(), "Через полётку")
    eq(UI.groundBtn:GetText(), "Своим ходом")
    contains(UI.stepRows[1].text:GetText(), "Полётка: Аубердин -> Рут'теран")
    -- Clicking [Через полётку] a second time keeps flight mode ON (never flips!)
    click(UI.flightBtn)
    eq(UI.lastResult.usingFlight, true); eq(UI.lastResult.steps[1].kind, "flight")
    eq(UI.flightBtn._active, true); eq(UI.groundBtn._active, false)
    -- Clicking [Своим ходом] turns ON ground/ship mode
    click(UI.groundBtn)
    eq(UI.lastResult.usingFlight, false); eq(UI.lastResult.steps[1].kind, "ship")
    eq(UI.groundBtn._active, true); eq(UI.flightBtn._active, false)
    _G.WhereToDB.preferFlight = nil
    -- refinement bar: [Уточнить] is one-way ON, [X] closes
    ok(UI.refineBar:IsShown())
    eq(UI.entranceBtn:GetText(), "Вход здесь"); eq(UI.exactBtn:GetText(), "Это здесь"); eq(UI.refineBtn:GetText(), "Уточнить")
    ok(not UI.resetOverrideBtn:IsShown(), "no override yet"); ok(not UI.exportBtn:IsShown(), "nothing to export")
    setPos(1439, 37.2, 44.1)
    click(UI.entranceBtn)
    ok(UI.lastResult.hasUserOverride)
    ok(UI.resetOverrideBtn:IsShown()); eq(UI.resetOverrideBtn:GetText(), "Сброс")
    ok(UI.exportBtn:IsShown()); eq(UI.exportBtn:GetText(), "Экспорт")
    click(UI.refineBtn)
    ok(UI.refineEditRow:IsShown()); ok(UI.refineEdit.__focus); eq(UI.refineBtn._active, true)
    UI.refineEdit:SetText("на 2 этаже слева")
    -- Clicking [Уточнить] again keeps the input box OPEN and keeps typed text (no 2-state toggle!)
    click(UI.refineBtn)
    ok(UI.refineEditRow:IsShown()); eq(UI.refineEdit:GetText(), "на 2 этаже слева"); eq(UI.refineBtn._active, true)
    UI.refineEdit:GetScript("OnEnterPressed")(UI.refineEdit)
    ok(not UI.refineEditRow:IsShown()); eq(UI.refineBtn._active, false)
    eq(userDB()["npc:4163"].note, "на 2 этаже слева")
    click(UI.refineBtn); ok(UI.refineEditRow:IsShown())
    click(UI.refineCancelBtn); ok(not UI.refineEditRow:IsShown()); eq(UI.refineBtn._active, false)
    click(UI.refineBtn); UI.refineEdit:GetScript("OnEscapePressed")(UI.refineEdit); ok(not UI.refineEditRow:IsShown())
    chatLog = {}
    click(UI.exportBtn)
    local dlg = _G.WhereToExportDialog
    ok(dlg and dlg:IsShown(), "export dialog"); eq(dlg.__strata, "MEDIUM")
    ok(dlg.edit.__highlighted and dlg.edit.__focus, "text pre-highlighted for Ctrl+C")
    contains(dlg.edit:GetText(), "WHERETO1|npc:4163|")
    contains(table.concat(chatLog, "\n"), "Уточнений для экспорта: 1")
    dlg.edit:GetScript("OnEscapePressed")(dlg.edit); ok(not dlg:IsShown())
    -- [Это здесь] while targeting nothing: spot of the target -> npc key kept
    setPos(1439, 37.0, 44.0)
    click(UI.exactBtn)
    ok(userDB()["npc:4163"].exact, "exact saved")
    click(UI.resetOverrideBtn)
    eq(userDB()["npc:4163"], nil); ok(not UI.resetOverrideBtn:IsShown())
    -- /kuda export with nothing saved
    chatLog = {}
    eq(AG.Slash("export"), nil)
    contains(table.concat(chatLog, "\n"), "Уточнений пока нет")
    -- not-found result hides the bars
    UI.RunSearch("абракадабра неизвестная")
    ok(not UI.refineBar:IsShown()); ok(not UI.modeBar:IsShown()); ok(not UI.flightBtn:IsShown()); ok(not UI.groundBtn:IsShown())
    UI.frame:Hide()
end)

test("v1.1.0: bilingual ruRU/enUS parity — every RU key exists in EN and vice versa, new labels switch cleanly", function()
    local RU, EN = AG.LOCALES.ruRU, AG.LOCALES.enUS
    for k, v in pairs(RU) do ok(EN[k] ~= nil, "EN missing " .. k); eq(type(EN[k]), type(v), "type " .. k) end
    for k in pairs(EN) do ok(RU[k] ~= nil, "RU missing " .. k) end
    for _, k in ipairs({ "BTN_FLIGHT_ON", "BTN_FLIGHT_OFF", "BTN_ENTRANCE_HERE", "BTN_EXACT_HERE", "BTN_REFINE", "BTN_RESET_OVERRIDE",
        "BTN_EXPORT", "BTN_MINI", "MINI_EXPAND", "MINI_STEP_FMT", "USER_ENTRANCE_TITLE", "ERR_REFINE_INDOOR", "EXPORT_HINT", "HELP_LINE4", "TT_RESIZE" }) do
        ok(RU[k] and EN[k] and RU[k] ~= "" and EN[k] ~= "", "key " .. k)
    end
    eq(EN.BTN_FLIGHT_ON, "Via Flight"); eq(EN.BTN_FLIGHT_OFF, "By Ground/Ship")
    eq(RU.BTN_FLIGHT_ON, "Через полётку"); eq(RU.BTN_FLIGHT_OFF, "Своим ходом")
    local UI = AG.UI
    AG.SetLocale("enUS"); UI.RefreshLocaleLabels()
    eq(UI.entranceBtn:GetText(), "Entrance Here"); eq(UI.exactBtn:GetText(), "Exact Spot"); eq(UI.refineBtn:GetText(), "Refine")
    eq(UI.exportBtn:GetText(), "Export"); eq(UI.miniBtn:GetText(), "Mini"); eq(_G.WhereToMiniFrame.expandBtn:GetText(), "Window")
    chatLog = {}
    AG.Slash("help")
    contains(table.concat(chatLog, "\n"), "/wt mini")
    AG.SetLocale("ruRU"); UI.RefreshLocaleLabels()
    eq(UI.entranceBtn:GetText(), "Вход здесь"); eq(_G.WhereToMiniFrame.expandBtn:GetText(), "Окно")
end)

test("v1.1.0: Midnight 16001 zero-taint static scan + strict Lua 5.1 (no \\xNN, no bitwise ops, MEDIUM strata only)", function()
    for i = 1, #luaFiles do
        local f = luaFiles[i]
        local code = readFile(f):gsub("%-%-[^\n]*", "")
        ok(not code:find("UISpecialFrames", 1, true), "UISpecialFrames in " .. f)
        ok(not code:find("SetSelectedQuest", 1, true), "SetSelectedQuest in " .. f)
        ok(not code:find("SelectQuestLogEntry", 1, true), "SelectQuestLogEntry in " .. f)
        ok(not code:find("UIErrorsFrame", 1, true), "UIErrorsFrame in " .. f)
        ok(not code:find("SlashCmdList%s*=[^=]"), "SlashCmdList reassigned in " .. f)
        ok(not code:find("CreateFrame%b()") or not (code:find("CreateFrame%([^)]*WorldMapFrame") or code:find("CreateFrame%([^)]*QuestLogFrame") or code:find("CreateFrame%([^)]*QuestMapFrame")), "Blizzard parent in " .. f)
        ok(not code:find("SetParent%(%s*_?G?%.?WorldMapFrame") and not code:find("SetParent%(%s*QuestMapFrame") and not code:find("SetParent%(%s*QuestLogFrame"), "SetParent to Blizzard frame in " .. f)
        ok(not code:find("\\x%x%x"), "\\xNN escape in " .. f)
        ok(not code:find("[^<]<<[^<]") and not code:find(">>"), "bitwise shift in " .. f)
        local bare = code:gsub('\\"', ""):gsub('"[^"\n]*"', '""')
        ok(not bare:find("%s&%s"), "bitwise & in " .. f)
        for strata in code:gmatch("SetFrameStrata%(%s*\"(%u+)\"") do eq(strata, "MEDIUM", "strata in " .. f) end
        ok(not code:find("ReloadUI", 1, true), "ReloadUI in " .. f)
    end
    for _, fr in ipairs(createdFrames) do
        ok(fr.__parent ~= _G.WorldMapFrame and fr.__parent ~= _G.QuestLogFrame, "frame parented to Blizzard UI")
        if fr.__strata then eq(fr.__strata, "MEDIUM") end
    end
    eq(#uiErrors, 0, "UIErrorsFrame untouched")
    eq(type(SlashCmdList.WHERETO), "function"); eq(type(SlashCmdList.WHERETOWAY), "function")
end)

test("v1.2.0: version 1.2.0 everywhere + WoW FRIZQT font-glyph guard + Erion Shadewhisper (#4214) burrow entrance + selector highlights", function()
    eq(AG.VERSION, "1.2.0")
    for _, t in ipairs({ "WhereTo.toc", "WhereTo_Forever.toc", "WhereTo_Camelot.toc", "WhereTo_Vanilla.toc" }) do
        contains(readFile(ROOT .. "/" .. t), "## Version: 1.2.0")
    end
    local bb = readFile(ROOT .. "/build_bundle.py")
    contains(bb, '"OverridesDB.lua"'); contains(bb, '"MeshBridge.lua"'); contains(bb, '"MinimapLine.lua"'); contains(bb, '"RouteChain.lua"'); contains(bb, "WhereTo-v1.2.0.zip")

    -- Tab & chip active state highlights + persistent candidate pool across alternative clicks
    local UI = AG.UI
    UI.Show("quests")
    eq(UI.tabQuests._active, true); eq(UI.tabPlaces._active, false)
    click(UI.tabPlaces)
    eq(UI.tabPlaces._active, true); eq(UI.tabQuests._active, false)
    click(UI.tabPlaces) -- clicking active tab keeps it ON!
    eq(UI.tabPlaces._active, true); eq(UI.tabQuests._active, false)
    click(UI.tabQuests)
    eq(UI.tabQuests._active, true); eq(UI.tabPlaces._active, false)

    setPos(1455, 43.6, 51.7, "Alliance")
    UI.RunChip("repair")
    eq(UI.chips.repair._active, true); eq(UI.chips.bank._active, false)
    ok(#UI.lastResult.alternatives >= 1, "repair alternatives present")
    local firstNpc = UI.lastResult.npcId
    click(UI.altButtons[1])
    ok(UI.lastResult.ok and UI.lastResult.npcId ~= firstNpc, "switched to alternative repair NPC")
    eq(UI.chips.repair._active, true, "repair chip stays active after choosing variant")
    ok(#UI.lastResult.alternatives >= 1, "alternative pool preserved so user can switch back!")
    UI.RunPlace("tram")
    eq(UI.chips.repair._active, false, "service chip unhighlights on place route")
    UI.frame:Hide()

    -- Static WoW FRIZQT__.TTF missing-glyph ban across runtime UI/data files
    local bannedGlyphs = { "\194\183", "\195\151", "\226\134\146", "\226\150\178", "\226\150\188", "\226\150\182", "\226\151\128", "\226\154\160", "\226\156\147", "\226\156\166", "\226\128\153", "\226\137\164" }
    for i = 1, #luaFiles do
        local f = luaFiles[i]
        if not f:find("TextSearch%.lua$") then
            local raw = readFile(f)
            for g = 1, #bannedGlyphs do
                ok(not raw:find(bannedGlyphs[g], 1, true), "banned missing-font glyph #" .. g .. " in " .. f)
            end
        end
    end

    -- Erion Shadewhisper (#4214, [34.52, 25.93]) routes via Hollow Tree Burrow Entrance [31.8, 16.7]!
    local od4214 = AG.OverridesDB.ResolveTarget({ mapID = 1457, x = 34.52, y = 25.93, npcId = 4214 })
    ok(od4214 and od4214.vias and #od4214.vias == 1, "Erion #4214 has burrow via")
    near(od4214.vias[1].x, 31.84, 0.05); near(od4214.vias[1].y, 16.69, 0.05)

    -- Portal step title uses WoW-safe characters (no U+2192 square)
    local r = AG.TravelGraph.Route({ mapID = 1439, x = 36.5, y = 45.5 }, { mapID = 1457, x = 34.52, y = 25.93, vias = od4214.vias, title = "Эрион Шепот Тени" }, { faction = "Alliance", level = 18 })
    eq(#r.steps, 4, "4 steps Auberdine -> Erion Shadewhisper")
    eq(r.steps[2].title, "Портал в Дарнас")
    near(r.steps[3].x, 31.8, 0.11); near(r.steps[3].y, 16.7, 0.11)

    removeTrainers()
    wipeUser()
    _G.WhereToDB.preferFlight = nil
end)

--------------------------------------------------------------------------------
-- v1.1.3: smart /kudaway (bare mapID, zone name, current map), strict validation,
-- direct coordinates in /kuda, flight-point outposts as places
--------------------------------------------------------------------------------

local function wayStep(res, i)
    local s = res.steps[i]
    return s.mapID, s.x, s.y, s.title
end

test("v1.1.3: /kudaway bare mapID '1447 11.9 77.6 Застава Талрендис' from Ashenvale; 1437 stays Wetlands (never remapped)", function()
    setPos(1440, 34.6, 48.0, "Alliance")
    resetTomTom()
    local r = E.ImportWay("1447 11.9 77.6 Застава Талрендис")
    ok(r.ok, r.message)
    eq(#r.steps, 1)
    local m, x, y, t = wayStep(r, 1)
    eq(m, 1447); eq(x, 11.9); eq(y, 77.6); eq(t, "Застава Талрендис")
    eq(lastAdd().m, 1447); near(lastAdd().x, 0.119, 0.0005); near(lastAdd().y, 0.776, 0.0005)
    eq(TomTom.arrow, lastAdd().uid)

    local w = E.ImportWay("1437 9.5 59.7", { noArrow = true })
    ok(w.ok, w.message)
    eq(w.steps[1].mapID, 1437, "uiMapId 1437 (Wetlands) is NOT remapped via AREA_TO_UIMAP")
    eq(w.steps[1].x, 9.5); eq(w.steps[1].y, 59.7)

    -- '#' form, commas, and 'x y' on the current map still work
    local h = E.ImportWay("#1447 11.9, 77.6 Застава Талрендис", { noArrow = true })
    ok(h.ok); eq(h.steps[1].mapID, 1447); eq(h.steps[1].y, 77.6); eq(h.steps[1].title, "Застава Талрендис")
    local c = E.ImportWay("44.6 58.9 Тут", { noArrow = true })
    ok(c.ok); eq(c.steps[1].mapID, 1440); eq(c.steps[1].x, 44.6); eq(c.steps[1].title, "Тут")
    -- empty input
    eq(E.ImportWay(" ; ;  ").ok, false)
    eq(E.ImportWay("").message, AG.L.ERR_WAY_FORMAT)
end)

test("v1.1.3: /kudaway zone-name prefix (RU/EN), multi-step across the Ashenvale -> Azshara border", function()
    setPos(1440, 34.6, 48.0, "Alliance")
    local cases = {
        { "Азшара 11.9 77.6 Застава Талрендис", 1447, 11.9, 77.6, "Застава Талрендис" },
        { "Azshara 11.9, 77.6 Talrendis Point", 1447, 11.9, 77.6, "Talrendis Point" },
        { "The Barrens 63.1 37.2 Ratchet", 1413, 63.1, 37.2, "Ratchet" },
        { "Ясеневый лес 93.0, 40.0 Мост", 1440, 93.0, 40.0, "Мост" },
        { "Оргриммар 45.1 63.9", 1454, 45.1, 63.9, "Точка 1" },
    }
    for _, cs in ipairs(cases) do
        local r = E.ImportWay(cs[1], { noArrow = true })
        ok(r.ok, cs[1] .. ": " .. tostring(r.message))
        local m, x, y, t = wayStep(r, 1)
        eq(m, cs[2], cs[1]); eq(x, cs[3], cs[1]); eq(y, cs[4], cs[1]); eq(t, cs[5], cs[1])
    end
    resetTomTom()
    local r = E.ImportWay("Ясеневый лес 93.0 40.0 Мост; Азшара 11.9 77.6 Застава Талрендис")
    ok(r.ok, r.message)
    eq(#r.steps, 2)
    eq(r.steps[1].mapID, 1440); eq(r.steps[1].x, 93.0); eq(r.steps[1].y, 40.0); eq(r.steps[1].title, "Мост")
    eq(r.steps[2].mapID, 1447); eq(r.steps[2].x, 11.9); eq(r.steps[2].y, 77.6); eq(r.steps[2].title, "Застава Талрендис")
    eq(r.title, "Застава Талрендис")
    eq(#AG.TomTomBridge.currentRoute.steps, 2)
    eq(lastAdd().m, 1440, "arrow on step 1 (we are in Ashenvale)")
    -- mixed formats in one command
    local mix = E.ImportWay("#1440 50 50 A; 1447 11.9 77.6 B; Azshara 20 30 C; 10 20 D", { noArrow = true })
    ok(mix.ok, mix.message); eq(#mix.steps, 4)
    eq(mix.steps[3].mapID, 1447); eq(mix.steps[4].mapID, 1440); eq(mix.steps[4].title, "D")
end)

test("v1.1.3: /kudaway rejects bad syntax / out-of-range / unknown zone and keeps active TomTom waypoints", function()
    setPos(1440, 34.6, 48.0, "Alliance")
    resetTomTom()
    ok(E.ImportWay("#1438 44.6 58.9 Вход; #1438 45.6 57.4 Сундук").ok)
    local route = AG.TomTomBridge.currentRoute
    local adds, removes, active = #TomTom.adds, #TomTom.removes, activeCount()
    local arrow = TomTom.arrow
    local bad = {
        "1447 11.9", "0 50", "50 105", "50 150", "НесуществующаяЗона 10 20", "UnknownZoneXYZ 10 20",
        "#1447 0 50", "#1447 11.9", "Азшара 11.9", "abc", "1447 11.9 77.6 OK; 0 50 Bad",
        "Азшара 11.9 77.6 OK; НесуществующаяЗона 10 20", "-5 10", "11.9.1 50", "#1447 101 50",
    }
    for _, b in ipairs(bad) do
        local r = E.ImportWay(b)
        eq(r.ok, false, "must reject: " .. b)
        ok(type(r.message) == "string" and r.message ~= "", "message for " .. b)
        SlashCmdList.WHERETOWAY(b)
    end
    eq(#TomTom.adds, adds, "no AddWaypoint on rejection"); eq(#TomTom.removes, removes, "no RemoveWaypoint on rejection")
    eq(activeCount(), active); eq(TomTom.arrow, arrow)
    ok(AG.TomTomBridge.currentRoute == route, "active route untouched")
    contains(E.ImportWay("50 105").message, "50 105")
    contains(E.ImportWay("НесуществующаяЗона 10 20").message, "НесуществующаяЗона")
    -- no position -> ERR_NO_POS for current-map segments only
    local savedGP = E.GetPlayerPos
    E.GetPlayerPos = function() return nil end
    local np = E.ImportWay("44.6 58.9 X", { ctx = { pos = nil } })
    local np2 = E.ImportWay("#1447 11.9 77.6 X", { ctx = { pos = nil }, noArrow = true })
    E.GetPlayerPos = savedGP
    eq(np.ok, false); eq(np.message, AG.L.ERR_NO_POS)
    ok(np2.ok, "explicit mapID needs no position")
    eq(#TomTom.adds, adds, "still no AddWaypoint")
end)

test("v1.1.3: direct coordinates in /kuda: '1447 11.9 77.6 ...' and '#1447 ...' (noArrow honoured)", function()
    setPos(1440, 34.6, 48.0, "Alliance")
    for _, q in ipairs({ "1447 11.9 77.6 Застава Талрендис", "#1447 11.9 77.6 Застава Талрендис", "  1447 11.9, 77.6 Застава Талрендис " }) do
        resetTomTom()
        local r = E.Query(q)
        ok(r.ok, q .. ": " .. tostring(r.message))
        eq(r.kind, "way"); eq(r.query, q); ok(type(r.ms) == "number", "timing")
        eq(r.mapID, 1447); eq(r.x, 11.9); eq(r.y, 77.6); eq(r.title, "Застава Талрендис")
        eq(lastAdd().m, 1447)
        resetTomTom()
        local n = E.Query(q, { noArrow = true })
        ok(n.ok); eq(n.mapID, 1447); eq(#TomTom.adds, 0, "noArrow: no waypoint")
    end
    -- invalid coordinates fall back to normal text search (no crash, no way result)
    local f = E.Query("1447 11.9", { noArrow = true })
    ok(f.kind ~= "way")
end)

test("v1.1.3: every TG.FLIGHT_HUBS hub is a place; «Застава Талрендис» from Astranaar -> border [93.0,40.0] -> [11.9,77.6]", function()
    local TG = AG.TravelGraph
    local TS = AG.TextSearch
    local n = 0
    for mapID, hubs in pairs(TG.FLIGHT_HUBS) do
        for fac, h in pairs(hubs) do
            n = n + 1
            local found = false
            for _, p in pairs(TG.PLACES) do
                if (p.ru == h[3] or p.en == h.name_en or (p.zoneTarget and p.mapID == mapID))
                    and (p.mapID == mapID or p.mapID == TG.ResolveMap(mapID)) then
                    found = true; break
                end
            end
            if not found then
                local mm = TG.MatchPlaces(TS.Tokens(TS.NormalizeFix(h.name_en)), 3)
                for i = 1, #mm do if mm[i].place.mapID == mapID then found = true end end
            end
            ok(found, string.format("flight hub %s (%s, %d) has no place", h.name_en, fac, mapID))
        end
    end
    ok(n >= 60, "hub count " .. n)
    for _, key in ipairs({ "talrendis", "valormok", "talonbranch", "bloodvenom", "stonetalonpeak", "thalanaar", "zoramgar", "morgansvigil", "flamecrest", "revantusk" }) do
        ok(TG.PLACES[key], "place " .. key)
        ok(TS.ALIASES[key] and #TS.ALIASES[key] >= 2, "aliases " .. key)
        eq(TG.PLACES[key].kind, "hub")
    end
    eq(TG.PLACES.zoramgar.en, "Zoram'gar Outpost")
    local aliasChecks = { { "талрендис", "talrendis" }, { "валормок", "valormok" }, { "зорамгар", "zoramgar" },
        { "таланаар", "thalanaar" }, { "Форт Зорам'гар", "zoramgar" }, { "Дозор Моргана", "morgansvigil" },
        { "Revantusk Village", "revantusk" }, { "Bloodvenom Post", "bloodvenom" }, { "Stonetalon Peak", "stonetalonpeak" },
        { "Пламенеющий Стяг", "flamecrest" }, { "Talonbranch Glade", "talonbranch" } }
    for _, a in ipairs(aliasChecks) do
        local mm = TG.MatchPlaces(TS.Tokens(TS.NormalizeFix(a[1])), 1)
        ok(mm[1] and mm[1].place == TG.PLACES[a[2]], a[1] .. " -> " .. a[2] .. " got " .. tostring(mm[1] and mm[1].key))
    end

    local savedLevel, savedPref = S.level, _G.WhereToDB.preferFlight
    S.level = 19
    _G.WhereToDB.preferFlight = false
    for _, q in ipairs({ "Застава Талрендис", "Талрендис", "Talrendis Point" }) do
        setPos(1440, 34.6, 48.0, "Alliance")
        resetTomTom()
        local r = E.Query(q)
        ok(r.ok, q .. ": " .. tostring(r.message))
        eq(r.placeKey, "talrendis", q)
        eq(#r.steps, 2, q .. " 2 steps")
        eq(r.steps[1].mapID, 1440); near(r.steps[1].x, 93.0); near(r.steps[1].y, 40.0)
        eq(r.steps[2].mapID, 1447); near(r.steps[2].x, 11.9); near(r.steps[2].y, 77.6)
        eq(lastAdd().m, 1440, "arrow on the border step")
    end
    S.level = savedLevel
    _G.WhereToDB.preferFlight = savedPref
end)

test("v1.1.3+: Stormwind Forever main gates [73.8,91.8], archway pre-via [65.8,78.4], Redridge -5.09 X shift, and RestoreSaved migration", function()
    resetTomTom()
    -- 1. Trade District (65.1, 75.4) -> Lakeshire (Приозерье): guides through Valley of Heroes archway first, then Forever gates, then Redridge shifted coords
    setPos(1453, 65.1, 75.4, "Alliance")
    local savedPref = _G.WhereToDB.preferFlight
    _G.WhereToDB.preferFlight = false
    local res = E.Query("Приозерье")
    ok(res.ok, res.message)
    eq(res.placeKey, "lakeshire")
    eq(stepMaps(res), "1453,1453,1429,1433")
    eq(res.steps[1].via, true)
    eq(res.steps[1].title, "Арка выхода на Аллею Героев")
    near(res.steps[1].x, 65.8); near(res.steps[1].y, 78.4)
    near(res.steps[2].x, 73.8); near(res.steps[2].y, 91.8)
    contains(res.steps[2].title, "Главные ворота Штормграда")
    eq(res.steps[3].mapID, 1429); near(res.steps[3].arriveX, 3.0)
    eq(res.steps[4].mapID, 1433); near(res.steps[4].x, 21.9); near(res.steps[4].y, 45.0)
    eq(lastAdd().m, 1453); near(lastAdd().x, 0.658, 0.0005); near(lastAdd().y, 0.784, 0.0005)
    -- Arriving at the archway advances arrow to Stormwind Main Gates [73.8, 91.8]
    local cb = lastAdd().opts.callbacks.distance[15]
    ok(type(cb) == "function", "archway step has 15yd arrival callback")
    cb("distance", lastAdd().uid, 15, 10, 20)
    eq(AG.TomTomBridge.currentRoute.activeIndex, 2)
    near(lastAdd().x, 0.738, 0.0005); near(lastAdd().y, 0.918, 0.0005)

    -- 2. Old Town SI:7 (78.3, 71.1) -> Goldshire: also routes through the Valley of Heroes archway first
    resetTomTom()
    setPos(1453, 78.3, 71.1, "Alliance")
    local oldtown = E.Query("Златоземье")
    ok(oldtown.ok, oldtown.message)
    eq(stepMaps(oldtown), "1453,1453,1429")
    near(oldtown.steps[1].x, 65.8); near(oldtown.steps[1].y, 78.4)
    near(oldtown.steps[2].x, 73.8); near(oldtown.steps[2].y, 91.8)

    -- 3. Already past the archway on Valley of Heroes bridge (71.5, 88.0): pre-via skipped automatically
    resetTomTom()
    setPos(1453, 71.5, 88.0, "Alliance")
    local voh = E.Query("Златоземье")
    ok(voh.ok, voh.message)
    eq(stepMaps(voh), "1453,1429")
    near(voh.steps[1].x, 73.8); near(voh.steps[1].y, 91.8)

    -- 4. Saved route migration on RestoreSaved: legacy (60.5, 89.5) + Redridge (8.0 / 27.0)
    resetTomTom()
    setPos(1453, 65.1, 75.4, "Alliance")
    _G.WhereToDB.activeRoute = {
        title = "Приозерье",
        activeIndex = 1,
        savedAt = os.time(),
        steps = {
            { mapID = 1453, x = 60.5, y = 89.5, title = "Главные ворота Штормграда -> Элвиннский лес", zoneName = "Штормград", kind = "walk", toMapID = 1429, arriveX = 32.2, arriveY = 49.6 },
            { mapID = 1429, x = 91.0, y = 72.0, title = "Переход: Красногорье", zoneName = "Элвиннский лес", kind = "walk", toMapID = 1433, arriveX = 8.0, arriveY = 72.0 },
            { mapID = 1433, x = 27.0, y = 45.0, title = "Приозерье", zoneName = "Красногорье", kind = "target", final = true },
        },
    }
    ok(AG.TomTomBridge.RestoreSaved(1453), "RestoreSaved migrated stale route")
    local restored = AG.TomTomBridge.currentRoute
    eq(#restored.steps, 4)
    eq(restored.activeIndex, 1)
    near(restored.steps[1].x, 65.8); near(restored.steps[1].y, 78.4)
    near(restored.steps[2].x, 73.8); near(restored.steps[2].y, 91.8)
    near(restored.steps[3].arriveX, 3.0)
    near(restored.steps[4].x, 21.9)
    near(lastAdd().x, 0.658, 0.0005); near(lastAdd().y, 0.784, 0.0005)
    _G.WhereToDB.preferFlight = savedPref
end)

test("v1.1.3+: Forever audit fixes (Mulgore/EPL caves, Stormwind Keep & Battlemasters, SW Harbor archway, UC elevator, Maraudon/RFC/Dalaran/Dun Algaz)", function()
    local savedPref = _G.WhereToDB.preferFlight
    _G.WhereToDB.preferFlight = false

    -- 1. Mulgore (1412) & EPL (1423) Forever shifted caves + .classic fallback preservation
    local ez6 = OD.FindEntranceZone(1412, 34.31, 43.29)
    ok(ez6 and ez6.id == "cave_1412_6", "Forever cave_1412_6 centered on [34.32, 43.29]")
    local f6 = OD.Flavor(ez6)
    near(f6.centerX, 34.32, 0.02); near(f6.centerY, 43.29, 0.02)
    near(f6.via[1].x, 34.86, 0.02); near(f6.via[1].y, 43.65, 0.02)
    local fq772 = OD.GetQuest(772)
    near(fq772.via[1].x, 34.86, 0.02); near(fq772.via[1].y, 43.65, 0.02)

    local ez31 = OD.FindEntranceZone(1423, 22.90, 72.96)
    ok(ez31 and ez31.id == "cave_1423_31", "Forever cave_1423_31 covers [22.90, 72.96]")
    local f31 = OD.Flavor(ez31)
    near(f31.centerX, 22.99, 0.02); near(f31.centerY, 72.79, 0.02)
    near(f31.via[1].x, 23.41, 0.02); near(f31.via[1].y, 73.88, 0.02)
    local fq6024 = OD.GetQuest(6024)
    near(fq6024.via[1].x, 23.41, 0.02); near(fq6024.via[1].y, 73.88, 0.02)

    local saved461 = NPCS[461]
    local savedBuild = _G.GetBuildInfo
    NPCS[461] = { "Демизетта Клойс", "Тренер чернокнижников", F.TRAINER, "A", { [1519] = { { 25.3, 78.7 } } } }
    _G.GetBuildInfo = function() return "1.15.8", "60000", "Dec 1 2026", 11508 end
    AG.ServiceFinder.ResetIndex(); OD.ResetCache()
    local ez6Classic = OD.FindEntranceZone(1412, 32.72, 36.09)
    ok(ez6Classic and ez6Classic.id == "cave_1412_6", "Classic cave_1412_6 stays at [32.72, 36.09]")
    near(OD.GetQuest(772).via[1].x, 33.37, 0.02)
    near(OD.GetQuest(6024).via[1].x, 27.85, 0.02)
    NPCS[461] = saved461
    _G.GetBuildInfo = savedBuild
    AG.ServiceFinder.ResetIndex(); OD.ResetCache()

    -- 2. Stormwind Harbor archway conditional via (south districts use archway, Dwarven tram stays direct)
    resetTomTom()
    setPos(1453, 65.1, 75.4, "Alliance")
    local harborSouth = E.Query("Аубердин")
    ok(harborSouth.ok, harborSouth.message)
    eq(harborSouth.steps[1].via, true)
    near(harborSouth.steps[1].x, 44.0); near(harborSouth.steps[1].y, 44.5)
    eq(harborSouth.steps[2].kind, "ship")

    resetTomTom()
    setPos(1453, 72.0, 27.6, "Alliance")
    local harborTram = E.Query("Аубердин")
    ok(harborTram.ok, harborTram.message)
    eq(harborTram.steps[1].kind, "ship")

    -- 3. Battlemaster intent + Stormwind Keep entrance zone (ez_1453_stormwind_keep)
    NPCS[14981] = { "Эльфвин", "Военачальник Ущелья Песни Войны", 2049, "A", { [1519] = { { 80.81, 39.61 } } } }
    AG.ServiceFinder.ResetIndex()
    for _, q in ipairs({ "поле боя", "военачальник", "бг" }) do
        resetTomTom()
        setPos(1453, 65.1, 75.4, "Alliance")
        local bm = E.Query(q)
        ok(bm.ok, q .. ": " .. tostring(bm.message))
        eq(bm.category, "battlemaster", q)
        eq(bm.npcId, 14981, q)
        eq(#bm.steps, 3, q .. " Keep bridge -> doors -> NPC")
        near(bm.steps[1].x, 74.2); near(bm.steps[1].y, 45.7)
        near(bm.steps[2].x, 77.3); near(bm.steps[2].y, 42.2)
        near(bm.steps[3].x, 80.8); near(bm.steps[3].y, 39.6)
    end
    NPCS[14981] = nil
    AG.ServiceFinder.ResetIndex()

    -- 4. Undercity Apothecarium elevator corridor viaBA
    resetTomTom()
    setPos(1458, 52.0, 72.0, "Horde")
    local uc = E.Query("Брилл")
    ok(uc.ok, uc.message)
    eq(stepMaps(uc), "1458,1458,1420")
    eq(uc.steps[1].via, true)
    near(uc.steps[1].x, 66.0); near(uc.steps[1].y, 35.0)
    near(uc.steps[2].x, 68.0); near(uc.steps[2].y, 8.0)
    near(uc.steps[3].x, 61.0); near(uc.steps[3].y, 52.0)

    -- 5. Orgrimmar Ragefire tunnel via, Dalaran central hub, Dun Algaz Wetlands border
    resetTomTom()
    setPos(1454, 52.0, 78.0, "Horde")
    local rfc = E.Query("Огненная Пропасть")
    ok(rfc.ok, rfc.message)
    eq(#rfc.steps, 2)
    eq(rfc.steps[1].via, true)
    near(rfc.steps[1].x, 38.9); near(rfc.steps[1].y, 54.6)
    near(rfc.steps[2].x, 52.6); near(rfc.steps[2].y, 49.0)

    local TG = AG.TravelGraph
    near(TG.PLACES.dalaran.x, 14.0); near(TG.PLACES.dalaran.y, 66.0)
    ok(TG.PLACES.maraudon.via and TG.PLACES.maraudon.via.mapID == 1443)
    near(TG.PLACES.maraudon.via.x, 31.5); near(TG.PLACES.maraudon.via.y, 62.4)
    resetTomTom()
    setPos(1443, 50.0, 50.0, "Alliance")
    local mara = E.Query("Марадон")
    ok(mara.ok, mara.message)
    eq(mara.steps[1].via, true)
    near(mara.steps[1].x, 31.5); near(mara.steps[1].y, 62.4)
    near(mara.steps[2].x, 29.1); near(mara.steps[2].y, 62.5)

    resetTomTom()
    setPos(1437, 45.0, 60.0, "Alliance")
    local algaz = E.Query("Телсамар")
    ok(algaz.ok, algaz.message)
    near(algaz.steps[1].x, 52.6); near(algaz.steps[1].y, 84.5)

    _G.WhereToDB.preferFlight = savedPref
end)

test("v1.2.0: MeshBridge WhereTo_Mesh discovery, combat deferral, MinimapLine rotation/clipping, and RouteChain queue", function()
    local restoreKeys = {
        "Minimap", "C_AddOns", "WhereTo_NavEngine", "Polestar_NavEngine",
        "ShortestPathForever_NavEngine", "Polestar", "UnitPosition",
        "GetPlayerFacing", "GetCVar", "GetMinimapShape", "InCombatLockdown",
        "IsIndoors", "C_Minimap", "GetWorldPosFromMapPos", "GetMapPosFromWorldPos",
    }
    local savedGlobals = {}
    for _, k in ipairs(restoreKeys) do
        if k == "GetWorldPosFromMapPos" or k == "GetMapPosFromWorldPos" then
            savedGlobals[k] = _G.C_Map[k]
        else
            savedGlobals[k] = _G[k]
        end
    end
    local savedArea12, savedArea40 = AREA[12], AREA[40]
    AREA[12] = 1429
    AREA[40] = 1436

    local MB, ML, RC, TB, SF = AG.MeshBridge, AG.MinimapLine, AG.RouteChain, AG.TomTomBridge, AG.ServiceFinder
    local function zoneWorldBounds(mapID)
        if mapID == 1436 then -- Westfall approx bounding box (north->south, west->east)
            return 0, -9400, 3016.67, -11733.33, -483.33
        elseif mapID == 1429 then -- Elwynn Forest approx bounding box
            return 0, -7939.58, 1535.42, -10254.17, -1935.42
        elseif mapID == 1453 then -- Stormwind
            return 0, -7995.83, 1722.92, -9154.17, -14.58
        end
        return nil
    end

    local _, wTop, wLeft, wBot, wRight = zoneWorldBounds(1436)
    -- Align UnitPosition with setPos(1436, 56.0, 48.0) so C_Map and UnitPosition agree within 10 yd
    local playerWX = wTop + (wBot - wTop) * 0.48
    local playerWY = wLeft + (wRight - wLeft) * 0.56
    local facing, rotate, shape, inCombat = 0, "0", "ROUND", false
    local loadedAddOns = {}

    _G.C_Map.GetWorldPosFromMapPos = function(mapID, pos)
        local c, top, left, bottom, right = zoneWorldBounds(mapID)
        if not c then return nil end
        local px, py = pos:GetXY()
        return c, vec(top + (bottom - top) * py, left + (right - left) * px)
    end
    _G.C_Map.GetMapPosFromWorldPos = function(c, world, targetMapID)
        local _, top, left, bottom, right = zoneWorldBounds(targetMapID or 1436)
        if not top then return nil end
        local wx, wy = world:GetXY()
        return targetMapID or 1436, vec((wy - left) / (right - left), (wx - top) / (bottom - top))
    end
    _G.UnitPosition = function() return playerWX, playerWY, 40, 0 end
    _G.GetPlayerFacing = function() return facing end
    _G.GetCVar = function(k) if k == "rotateMinimap" then return rotate end end
    _G.GetMinimapShape = function() return shape end
    _G.InCombatLockdown = function() return inCombat end
    _G.IsIndoors = function() return false end
    _G.C_Minimap = { GetViewRadius = function() return 70 end }

    local function newLineObj(parent)
        local o = { __parent = parent, __shown = false }
        function o:SetStartPoint(rel, anchor, x, y) self.x1, self.y1 = x, y end
        function o:SetEndPoint(rel, anchor, x, y) self.x2, self.y2 = x, y end
        function o:SetColorTexture(r, g, b, a) self.r, self.g, self.b, self.a = r, g, b, a end
        function o:SetThickness(t) self.t = t end
        function o:Show() self.__shown = true end
        function o:Hide() self.__shown = false end
        return o
    end

    local minimap = { __w = 140, __h = 140, __zoom = 4, __children = {} }
    function minimap:GetWidth() return self.__w end
    function minimap:GetHeight() return self.__h end
    function minimap:GetFrameLevel() return 2 end
    function minimap:GetZoom() return self.__zoom end
    _G.Minimap = minimap

    local realCreateFrame = _G.CreateFrame
    _G.CreateFrame = function(kind, name, parent, template)
        local f = realCreateFrame(kind, name, parent, template)
        function f:CreateLine() return newLineObj(self) end
        function f:EnableMouse(v) self.__mouse = v end
        function f:SetFrameLevel(l) self.__lvl = l end
        return f
    end

    local function cleanupV120()
        NPCS[514] = nil
        NPCS[515] = nil
        AREA[12] = savedArea12
        AREA[40] = savedArea40
        SF.ResetIndex()
        MB.ResetEngine()
        ML.Clear()
        _G.CreateFrame = realCreateFrame
        for _, k in ipairs(restoreKeys) do
            if k == "GetWorldPosFromMapPos" or k == "GetMapPosFromWorldPos" then
                _G.C_Map[k] = savedGlobals[k]
            else
                _G[k] = savedGlobals[k]
            end
        end
    end

    local okRun, runErr = xpcall(function()
        -- 1. Without any mesh engine: TravelGraph fallback works and CheckPrerequisites reports "TravelGraph"
        MB.ResetEngine()
        _G.WhereTo_NavEngine, _G.Polestar_NavEngine, _G.ShortestPathForever_NavEngine, _G.Polestar = nil, nil, nil, nil
        _G.C_AddOns = {
            LoadAddOn = function(name)
                loadedAddOns[#loadedAddOns + 1] = name
                if name == "WhereTo_Mesh" then
                    _G.WhereTo_NavEngine = {
                        Available = function(c) return c == 0 end,
                        Find = function(c, from, to, cb)
                            timers[#timers + 1] = function()
                                cb({
                                    { x = from.x, y = from.y, z = 40 },
                                    { x = (from.x + to.x) * 0.5 + 30, y = (from.y + to.y) * 0.5 - 30, z = 40 },
                                    { x = to.x, y = to.y, z = 40 },
                                }, 120)
                            end
                            return { id = 1 }
                        end,
                        Cancel = function() end,
                    }
                    return true
                end
                return false
            end
        }
        eq(MB.GetProviderName(), "WhereTo_Mesh", "loads WhereTo_Mesh cleanly when Polestar absent")
        eq(loadedAddOns[1], "WhereTo_Mesh")

        -- Combat deferral check: combat prevents LoD mesh loading and retries on PLAYER_REGEN_ENABLED
        MB.ResetEngine()
        _G.WhereTo_NavEngine = nil
        loadedAddOns = {}
        inCombat = true
        setPos(1436, 56.0, 48.0, "Alliance")
        E.Query("мёртвые копи")
        eq(#loadedAddOns, 0, "never calls LoadAddOn in combat")
        eq(MB.GetProviderName(), "TravelGraph", "provider stays TravelGraph in combat")
        inCombat = false
        for _, f in ipairs(createdFrames) do
            if f.__events and f.__events.PLAYER_REGEN_ENABLED and f.__scripts.OnEvent then
                f.__scripts.OnEvent(f, "PLAYER_REGEN_ENABLED")
            end
        end
        eq(#loadedAddOns, 1, "post-combat PLAYER_REGEN_ENABLED loads WhereTo_Mesh")
        pumpTimers()
        local curMesh = MB.GetCurrentData()
        ok(curMesh and curMesh.legs[1] and curMesh.legs[1].meshReady and #curMesh.legs[1].points == 3, "deferred route upgraded to mesh polyline after combat")

        -- 2. MinimapLine rotation invariant (facing West: West target UP, North target RIGHT), rim clip & 7px arrow clearance
        ML.Init()
        ML.SetEnabled(true)
        ML.SetStyle("line")
        rotate, facing = "1", math.pi / 2 -- facing due West
        ML.SetRouteData({
            revision = 9001,
            legs = {
                {
                    kind = "walk", later = false, meshReady = true,
                    points = {
                        { c = 0, x = playerWX, y = playerWY }, -- origin (0,0)
                        { c = 0, x = playerWX, y = playerWY + 30 }, -- 30 yd due West -> UP (+y)
                    },
                },
            },
        })
        local nW, gW = ML.Refresh(true)
        ok(nW == 1 and gW[1], "rendered West ray")
        near(gW[1].x1, 0, 0.2); ok(gW[1].y1 >= 6.8 and gW[1].y1 <= 9.6, "center 7px arrow gap observed on West ray")
        near(gW[1].x2, 0, 0.2); near(gW[1].y2, 30, 0.5)

        -- Facing West, due North target -> straight RIGHT (+x)
        ML.SetRouteData({
            revision = 9002,
            legs = {
                {
                    kind = "walk", later = false, meshReady = true,
                    points = {
                        { c = 0, x = playerWX, y = playerWY },
                        { c = 0, x = playerWX + 30, y = playerWY }, -- 30 yd due North -> RIGHT (+x)
                    },
                },
            },
        })
        local nN, gN = ML.Refresh(true)
        ok(nN == 1 and gN[1], "rendered North ray")
        near(gN[1].y1, 0, 0.2); near(gN[1].y2, 0, 0.2); near(gN[1].x2, 30, 0.5)

        -- Square clipping at 3 px rim inset + slash line toggle/dots
        shape, rotate, facing = "SQUARE", "0", 0
        ML.SetRouteData({
            revision = 9003,
            legs = {
                {
                    kind = "flight", later = false, meshReady = false,
                    points = {
                        { c = 0, x = playerWX, y = playerWY },
                        { c = 0, x = playerWX, y = playerWY - 200 }, -- 200 yd East -> clipped to +67 px
                    },
                },
            },
        })
        local nF, gF = ML.Refresh(true)
        ok(nF >= 3, "flight leg dashed into multiple strokes")
        ok(gF[#gF].x2 <= 67.05, "clipped inside square 70-3=67 px rim")
        ok(AG.Slash("line dots"))
        eq(ML.GetStyle(), "dots")
        ok(AG.Slash("line off"))
        eq(ML.IsEnabled(), false)
        ok(AG.Slash("line solid"))
        ok(AG.Slash("line on"))
        eq(ML.IsEnabled(), true)

        -- 3. RouteChain + exact NPC "Кузнец Аргус" resolution + retired TomTom pin token rejection
        NPCS[514] = { "Кузнец Аргус", "Кузнец", 0, "A", { [12] = { { 41.7, 65.6 } } } }
        NPCS[515] = { "Западный ремонтник", "Ремонт", F.REPAIR, "A", { [40] = { { 55.2, 48.0 } } } }
        SF.ResetIndex()
        setPos(1436, 56.2, 47.5, "Alliance")
        resetTomTom()
        local qArgus = E.Query("Кузнец Аргус")
        ok(qArgus and qArgus.ok and qArgus.kind == "npc" and qArgus.npcId == 514, "exact multi-word NPC Кузнец Аргус beats repair keyword")
        local qRepair = E.Query("кузнец")
        ok(qRepair and qRepair.ok and qRepair.kind == "service" and qRepair.category == "repair", "single word кузнец remains repair service")

        ok(AG.Slash("Починка -> Кузнец Аргус -> Полётка -> 1436:42.5,71.7 Мёртвые копи"))
        ok(RC.IsActive())
        local cIdx, cTot = RC.GetProgress()
        eq(cIdx, 1); eq(cTot, 4)
        local stalePinCb = lastAdd().opts.callbacks.distance[TB.DISTANCE]
        -- Advance to final step of task 1 -> arrival triggers task 2
        local curRoute = TB.currentRoute
        curRoute.activeIndex = #curRoute.steps
        local cb1 = lastAdd().opts.callbacks.distance[TB.DISTANCE]
        cb1("distance", lastAdd().uid, TB.DISTANCE, 5, 20)
        -- Firing retired pin callback from replaced task 1 must NOT advance task 2!
        stalePinCb("distance", {}, TB.DISTANCE, 5, 20)
        local idxAfter, _ = RC.GetProgress()
        eq(idxAfter, 2, "retired pin callback rejected; stays on task 2 (Кузнец Аргус)")
        contains(TB.currentRoute.title, "Кузнец Аргус")
        ok(AG.Slash("next"))
        eq((RC.GetProgress()), 3)
        ok(AG.Slash("prev"))
        eq((RC.GetProgress()), 2)
        ok(AG.Slash("list"))
        AG.Slash("clear")
        eq(RC.IsActive(), false)
        eq(TB.currentRoute, nil)
        eq(AG.CheckPrerequisites().meshProvider, "WhereTo_Mesh")
        -- Reset preserves windowSizeVersion = 3
        AG.Slash("reset")
        eq(_G.WhereToDB.windowSizeVersion, 3)
    end, debug.traceback)
    cleanupV120()
    if not okRun then error(runErr, 0) end
end)

test("v1.2.0+: QuestScout — /kuda квест by target, /kuda анализ radius scan, verdicts, route/queue on click only, tooltip hint", function()
    local QS = AG.QuestScout
    ok(QS, "QuestScout module loaded")
    local savedQ, savedRank, savedRace, savedCQ = _G.QuestDB, _G.NpcDB.rank, _G.UnitRace, _G.C_QuestLog.IsQuestFlaggedCompleted
    local savedSpawns = _G.NpcDB.spawns
    NPCS[2005] = { "Элитный огр", "", 0, nil, { [148] = { { 39.0, 50.0 } } } }
    _G.NpcDB.rank = function(id) return id == 2005 and 1 or 0 end
    _G.UnitRace = function() return "Ночной эльф", "NightElf", 4 end
    local DONE = { [207] = true }
    _G.C_QuestLog.IsQuestFlaggedCompleted = function(q) return DONE[q] or false end
    local rows = {
        -- name, startedBy, finishedBy, objectives, requiredLevel, questLevel, requiredRaces, preQuestSingle, preQuestGroup, exclusiveTo
        [100] = { "Волчьи клыки", { { 2000 } }, { { 2000 } }, { nil, nil, { { 3000, "Клык волка" } } }, 10, 14 },
        [101] = { "Тайна мурлоков", { { 2003 } }, { { 2003 } }, {}, 10, 15 },
        [102] = { "Охота на мурлоков", { { 2000 } }, { { 2000 } }, { { { 2002, "Мурлок-налётчик" } } }, 10, 15 },
        [200] = { "Волчья напасть", { { 2000 } }, { { 2000 } }, { { { 2001, "Бешеный волк" } } }, 10, 16 },
        [201] = { "Шкуры волков", { { 2003 } }, { { 2003 } }, { nil, nil, { { 3000, "Клык волка" } } }, 10, 17, nil, { 200 } },
        [203] = { "Старая просьба", { { 2003 } }, { { 2003 } }, { { { 2001 } } }, 1, 5 },
        [204] = { "Ордынский заказ", { { 2000 } }, { { 2000 } }, { { { 2001 } } }, 10, 16, 178 },
        [205] = { "Огр у дороги", { { 2003 } }, { { 2003 } }, { { { 2005 } } }, 10, 16 },
        [206] = { "Волки для Стальгорна", { { 5164 } }, { { 5164 } }, { { { 2001 } } }, 10, 16 },
        [207] = { "Уже сделано", { { 2000 } }, { { 2000 } }, { { { 2001 } } }, 10, 16 },
    }
    _G.QuestDB = entity(rows, { name = 1, startedBy = 2, finishedBy = 3, objectives = 4, requiredLevel = 5, questLevel = 6, requiredRaces = 7, preQuestSingle = 8, preQuestGroup = 9, exclusiveTo = 10 })
    _G.QuestDB.extraObjectives = function() return nil end
    _G.QuestDB.triggerEnd = function() return nil end
    QS.ResetIndex()
    setPos(1439, 39.0, 56.0, "Alliance")
    S.level = 16

    QS.EnsureIndex()
    ok(QS.index.ready, "index ready")
    ok(QS.index.quests[200] and not QS.index.quests[204], "race-filtered Horde quest not indexed")
    local refs = QS.index.byNpc[2001]
    ok(refs and #refs >= 4, "wolf referenced by several quests")

    -- Area scan
    local list, r = QS.Analyze(1000)
    eq(r, 1000)
    local byQ = {}
    for i = 1, #list do byQ[list[i].questID] = list[i] end
    ok(byQ[200] and byQ[200].verdict == "ok", "200 available, giver nearby -> ok")
    ok(byQ[203] and byQ[203].verdict == "warn" and byQ[203].diff == "grey", "203 grey -> warn")
    ok(byQ[205] and byQ[205].verdict == "warn" and byQ[205].elite, "205 elite -> warn")
    ok(byQ[206] and byQ[206].verdict == "bad", "206 giver in Ironforge -> bad (far)")
    ok(byQ[201] and byQ[201].status == "locked" and byQ[201].verdict == "bad", "201 locked behind 200")
    ok(not byQ[204] and not byQ[207] and not byQ[100] and not byQ[102], "no Horde / completed / active quests in the scan")
    eq(list[1].questID, 200, "best verdict first")
    local l1, l2 = QS.RowLines(byQ[200], QS.NewContext())
    contains(l1, "Волчья напасть"); contains(l2, "Капитан Кьюрис")
    local l1b, l2b = QS.RowLines(byQ[201], QS.NewContext())
    contains(l2b, "«Волчья напасть»")
    local small = QS.Analyze(50)
    eq(#small, 0, "tiny radius finds nothing")

    -- Quests for a target (wolf)
    local trows = QS.ForNpc(2001, false)
    local tq = {}
    for i = 1, #trows do tq[trows[i].questID] = trows[i] end
    ok(tq[200] and tq[201] and tq[203] and tq[206] and not tq[207] and not tq[204], "ForNpc wolf: correct quest set")
    contains(tq[201].how, "Клык волка", "drop explained")
    local mrows = QS.ForNpc(2002, false)
    eq(mrows[1].questID, 102); eq(mrows[1].verdict, "active")

    -- No routing until a button is clicked
    resetTomTom()
    _G.UnitExists = function() return true end
    _G.UnitGUID = function() return "Creature-0-4170-0-12-2001-00004ABCDE" end
    local shown = QS.ShowForTarget()
    ok(shown and #shown >= 4, "card rows for target")
    ok(QS.frame:IsShown(), "card visible")
    eq(#TomTom.adds, 0, "no route before click")
    local row1 = QS.rows[1]
    eq(row1.row.questID, 200)
    click(row1.route)
    ok(#TomTom.adds > 0, "route set after [Маршрут]")
    near(lastAdd().x, 0.366, 0.002); near(lastAdd().y, 0.456, 0.002)
    ok(not QS.frame:IsShown(), "card closes after route")
    local qtext = QS.QueueText(byQ[200])
    contains(qtext, "plan "); contains(qtext, " -> "); contains(qtext, "1439:")
    ok(AG.RouteChain.ParseChain(qtext), "queue text parses as a task chain")
    AG.RouteChain.Clear()

    -- Tooltip hint
    local hint = QS.TooltipHint(2001)
    contains(hint, "Волчья напасть")
    contains(hint, "Капитан Кьюрис")
    ok(hint:find("%(%d+ м, ") ~= nil, "tooltip hint shows giver distance in metres: " .. hint)
    eq(QS.DistText(699), "640 м"); eq(QS.DistText(50), "46 м"); eq(QS.DistText(1094), "1,0 км")
    near(QS.RadiusFromInput(500), 546.8, 0.1); eq(QS.RadiusFromInput(nil), QS.DEFAULT_RADIUS)
    _G.C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 200 or q == 207 end
    QUESTS[#QUESTS + 1] = { title = "Волчья напасть", questID = 200, level = 16 }
    local savedDone = DONE
    _G.C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 207 end
    local lockedHint = QS.TooltipHint(2001)
    QUESTS[#QUESTS] = nil
    _G.C_QuestLog.IsQuestFlaggedCompleted = function(q) return DONE[q] or false end
    ok(lockedHint and lockedHint:find("сначала сдай «Волчья напасть»", 1, true) and lockedHint:find(" м, ", 1, true), "locked hint (prereq in log) names the prereq turn-in with distance")
    local added = {}
    local tt = _G.GameTooltip
    tt.GetUnit = function() return "Бешеный волк", "mouseover" end
    tt.AddLine = function(_, text) added[#added + 1] = text end
    QS.OnUnitTooltip(tt)
    ok(#added == 1 and added[1]:find("Волчья напасть", 1, true), "tooltip line added (legacy GetUnit path)")
    QS.OnUnitTooltip(tt, { guid = "Creature-0-4170-0-12-2001-00004ABCDE" })
    eq(#added, 2, "tooltip line added from public TooltipDataProcessor data")
    _G.issecretvalue = function(v) return v == "SECRET" end
    QS.OnUnitTooltip(tt, { guid = "SECRET" })
    eq(#added, 2, "secret GUID skipped")
    _G.issecretvalue = nil
    _G.InCombatLockdown = function() return true end
    QS.OnUnitTooltip(tt)
    eq(#added, 2, "no tooltip work in combat")
    _G.InCombatLockdown = nil
    _G.IsInInstance = function() return true end
    QS.OnUnitTooltip(tt, { guid = "Creature-0-4170-0-12-2001-00004ABCDE" })
    eq(#added, 2, "no tooltip work inside instances")
    _G.IsInInstance = nil

    -- Slash commands
    SlashCmdList.WHERETO("анализ 1000")
    ok(QS.frame:IsShown(), "/kuda анализ opens the card")
    _G.UnitGUID = function() return nil end
    SlashCmdList.WHERETO("квест")
    _G.UnitExists, _G.UnitGUID = nil, nil
    tt.GetUnit, tt.AddLine = nil, nil

    _G.QuestDB, _G.NpcDB.rank, _G.UnitRace, _G.C_QuestLog.IsQuestFlaggedCompleted = savedQ, savedRank, savedRace, savedCQ
    NPCS[2005] = nil
    S.level = 16
    QS.ResetIndex()
end)

test("no unexpected global variables leaked", function()
    local allowed = {
        WhereTo = true, WhereToDB = true, WhereTo_OnAddonCompartmentClick = true,
        WhereToNavigatorFrame = true, WhereToNavigatorSearch = true, WhereToFloatingButton = true,
        WhereToNavigatorBtn_QuestLog = true, WhereToNavigatorBtn_WorldMap = true,
        WhereToMiniFrame = true, WhereToExportDialog = true, WhereToQuestScoutFrame = true,
    }
    local bad = {}
    for k in pairs(_G) do
        if not globalsBefore[k] and not allowed[k] and not tostring(k):match("^BINDING_") and not tostring(k):match("^SLASH_") then
            bad[#bad + 1] = tostring(k)
        end
    end
    table.sort(bad)
    eq(#bad, 0, "leaked globals: " .. table.concat(bad, ", "))
end)

--------------------------------------------------------------------------------
print(string.format("\n== RESULT: %d passed, %d failed (%s) ==", passed, failed,
    (failed == 0) and "100% PASS" or string.format("%.1f%%", 100 * passed / (passed + failed))))
os.exit(failed == 0 and 0 or 1)
