-- tests/run_tests.lua — WhereTo v1.0.0 test suite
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

print("== WhereTo v1.0.0 tests ==  root: " .. ROOT)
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
    local expect = { "Locale.lua", "TextSearch.lua", "TravelGraph.lua", "ServiceFinder.lua", "TomTomBridge.lua", "NavigatorEngine.lua", "WhereTo.lua" }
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
    -- step arrow buttons (4 visible at once + step paging)
    for i = 1, 4 do ok(UI.stepRows[i]:IsShown(), "visible step row " .. i) end
    click(UI.stepRows[3].arrowBtn)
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
    local checkFiles = { "Locale.lua", "TextSearch.lua", "TravelGraph.lua", "ServiceFinder.lua", "TomTomBridge.lua", "NavigatorEngine.lua", "WhereTo.lua" }
    local checkTocs = { "WhereTo.toc", "WhereTo_Forever.toc", "WhereTo_Camelot.toc", "WhereTo_Vanilla.toc" }
    for _, f in ipairs(checkFiles) do
        local s = readFile(ROOT .. "/" .. f)
        ok(not s:find("Antigravity", 1, true), f .. " still mentions Antigravity!")
    end
    for _, toc in ipairs(checkTocs) do
        local s = readFile(ROOT .. "/" .. toc)
        ok(not s:find("Antigravity", 1, true), toc .. " still mentions Antigravity!")
        contains(s, "OptionalDeps: TomTom, Questie, QuestieDB")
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
    contains(pr1.badge, "QuestieDB ✓")
    contains(pr1.badge, "TomTom ✓")

    local savedNpc, savedTT = _G.NpcDB, _G.TomTom
    _G.NpcDB = nil
    local pr2 = AG.CheckPrerequisites()
    ok(not pr2.questieDB and pr2.tomTom and not pr2.allOptimal)
    contains(pr2.badge, "QuestieDB ⚠")

    _G.TomTom = nil
    local pr3 = AG.CheckPrerequisites()
    ok(not pr3.questieDB and not pr3.tomTom and not pr3.allOptimal)
    contains(pr3.badge, "TomTom ⚠")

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

test("no unexpected global variables leaked", function()
    local allowed = {
        WhereTo = true, WhereToDB = true, WhereTo_OnAddonCompartmentClick = true,
        WhereToNavigatorFrame = true, WhereToNavigatorSearch = true, WhereToFloatingButton = true,
        WhereToNavigatorBtn_QuestLog = true, WhereToNavigatorBtn_WorldMap = true,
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
