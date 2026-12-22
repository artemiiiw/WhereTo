-- WhereTo.lua — WhereTo v1.2.0 («Куда идти») — Azeroth & WoW Forever GPS Navigator
-- Resizable main window, Mini-Tracker HUD, terrain minimap route line, one-line task queues, slash commands
-- (/kuda, /куда, /wt, /whereto, /wtway, /kudaway), and automatic cross-zone arrow switching.
-- ZERO UI reloads, ZERO Blizzard UI taint (Midnight 16001 compliant).

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

WT.VERSION = "1.2.0"
-- Custom packaged icon + safe Blizzard texture escapes (WoW fonts have no emoji glyphs).
WT.ICON = "|TInterface\\AddOns\\WhereTo\\Media\\Icon:14:14|t"
WT.ICON_TEXT = WT.ICON
WT.ICON_OK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:14:14|t"
WT.ICON_CLEAR = "|TInterface\\RaidFrame\\ReadyCheck-NotReady:14:14|t"
WT.ICON_ARROW = "|TInterface\\Icons\\Ability_Hunter_SniperShot:14:14|t"
WT.ICON_QUEST = "|TInterface\\GossipFrame\\ActiveQuestIcon:14:14|t"
WT.ICON_PLACE = "|TInterface\\Icons\\INV_Misc_Map02:14:14|t"
WT.ICON_PIN = "|TInterface\\Icons\\INV_Misc_Map_01:14:14|t"

local function L() return WT.L end

BINDING_HEADER_WHERETO = (WT.isRU ~= false) and "WhereTo — Куда идти" or "WhereTo Navigator"
BINDING_NAME_WHERETO_TOGGLE = (WT.isRU ~= false) and "Открыть / закрыть WhereTo (/kuda)" or "Toggle WhereTo (/wt)"
BINDING_NAME_WHERETO_BUTTON = (WT.isRU ~= false) and "Показать / скрыть кнопку WhereTo" or "Show / Hide WhereTo Button"
BINDING_NAME_WHERETO_CLEAR = (WT.isRU ~= false) and "Сбросить стрелку WhereTo" or "Clear WhereTo Arrow"
BINDING_NAME_WHERETO_SCOUT_TARGET = (WT.isRU ~= false) and "Для какого квеста эта цель (/kuda квест)" or "Which quest needs my target (/wt quest)"
BINDING_NAME_WHERETO_SCOUT_AREA = (WT.isRU ~= false) and "Анализ района: невзятые квесты рядом" or "Area scan: untaken quests nearby"

local f1 = function(v) return string.format("%.1f", tonumber(v) or 0) end

function WT.Print(text)
    local pref = (WT.L and WT.L.PREFIX) or "|cFF00FFAA[WhereTo]|r "
    local frame = DEFAULT_CHAT_FRAME
    if frame and frame.AddMessage then frame:AddMessage(pref .. tostring(text)) elseif print then print(pref .. tostring(text)) end
end

local function DB()
    _G.WhereToDB = _G.WhereToDB or {}
    return _G.WhereToDB
end

local UI = {}
WT.UI = UI

-- OS-style resizable window: compact default so WoW world stays visible on all sides; list & step slots follow height.
local DEFAULT_W, DEFAULT_H = 675, 465
local MIN_W, MIN_H, MAX_W, MAX_H = 460, 320, 980, 760
local LIST_POOL = 22
UI.DEFAULT_W, UI.DEFAULT_H = DEFAULT_W, DEFAULT_H
UI.MIN_W, UI.MIN_H, UI.MAX_W, UI.MAX_H = MIN_W, MIN_H, MAX_W, MAX_H
UI.LIST_POOL = LIST_POOL
UI.FLOAT_W, UI.FLOAT_H = 68, 20
UI.MINI_W, UI.MINI_H = 284, 108
local CHIP_DEFS = {
    { key = "repair", lkey = "CHIP_REPAIR" },
    { key = "flight", lkey = "CHIP_FLIGHT" },
    { key = "transport", lkey = "CHIP_TRANSPORT" },
    { key = "inn", lkey = "CHIP_INN" },
    { key = "bank", lkey = "CHIP_BANK" },
    { key = "auction", lkey = "CHIP_AUCTION" },
    { key = "class_trainer", lkey = "CHIP_TRAINER" },
    { key = "weapon_trainer", lkey = "CHIP_WEAPON" },
}
UI.CHIP_DEFS = CHIP_DEFS
UI.selectedQuestID = 0
UI.selectedQuestTitle = nil
UI.listOffset = 0
UI.stepOffset = 0

--------------------------------------------------------------------------------
-- Small widget helpers
--------------------------------------------------------------------------------

local function Bg(frame, r, g, b, a, layer)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(r, g, b, a)
    return t
end

local function Text(parent, template, size)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlight")
    if size and fs.SetFont then
        local font = fs:GetFont()
        if font then fs:SetFont(font, size) end
    end
    fs:SetJustifyH("LEFT")
    return fs
end

local function Button(parent, label, w, h)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 80, h or 22)
    b:SetText(label)
    if b.RegisterForClicks then b:RegisterForClicks("AnyUp") end
    return b
end

--- Visually mark a selector button as ON (active) or OFF. Clicking a selector button always turns its option ON.
local function SetButtonActive(b, active)
    if not b then return end
    active = active and true or false
    b._active = active
    if not b.activeFill then
        local fill = b:CreateTexture(nil, "ARTWORK")
        fill:SetPoint("TOPLEFT", 2, -2)
        fill:SetPoint("BOTTOMRIGHT", -2, 2)
        fill:SetColorTexture(0.0, 0.55, 0.42, 0.34)
        b.activeFill = fill
        local bar = b:CreateTexture(nil, "OVERLAY")
        bar:SetPoint("BOTTOMLEFT", 2, 1)
        bar:SetPoint("BOTTOMRIGHT", -2, 1)
        bar:SetHeight(2)
        bar:SetColorTexture(0.0, 0.96, 0.74, 0.98)
        b.activeBar = bar
    end
    if active then
        b.activeFill:Show()
        b.activeBar:Show()
        if b.LockHighlight then b:LockHighlight() end
    else
        b.activeFill:Hide()
        b.activeBar:Hide()
        if b.UnlockHighlight then b:UnlockHighlight() end
    end
end
UI.SetButtonActive = SetButtonActive

--------------------------------------------------------------------------------
-- Main window (zero raw ScrollFrame — 100% direct clickable buttons, zero taint)
--------------------------------------------------------------------------------

function UI.UpdatePrereqBadge()
    if not UI.prereqText then return end
    local pr = WT.CheckPrerequisites()
    UI.prereqText:SetText(pr.badge)
end

function UI.UpdateContextBar()
    if not UI.contextText then return end
    local loc = L()
    if UI.selectedQuestID and UI.selectedQuestID > 0 then
        local qName = UI.selectedQuestTitle or ("#" .. tostring(UI.selectedQuestID))
        UI.contextText:SetText(string.format(loc.CTX_QUEST_FMT, qName))
        if UI.resetCtxBtn then UI.resetCtxBtn:SetText(loc.RESET_CTX_BTN); UI.resetCtxBtn:Show() end
        if UI.goBtn then UI.goBtn:SetText(loc.GO_BTN_ASK) end
    else
        UI.contextText:SetText(loc.CTX_FREE)
        if UI.resetCtxBtn then UI.resetCtxBtn:Hide() end
        if UI.goBtn then UI.goBtn:SetText(loc.GO_BTN_FIND) end
    end
end

function UI.RefreshLocaleLabels()
    if not UI.frame then
        if UI.floatLabel then UI.floatLabel:SetText(WT.ICON .. " " .. L().FLOAT_LABEL) end
        UI.RefreshMiniLabels()
        return
    end
    local loc = L()
    UI.title:SetText(WT.ICON .. " |cFF00FFAA" .. loc.ADDON_TITLE .. "|r")
    UI.clearBtn:SetText(WT.ICON_CLEAR .. " " .. loc.CLEAR_BTN)
    UI.miniBtn:SetText(loc.BTN_MINI)
    UI.resetCtxBtn:SetText(loc.RESET_CTX_BTN)
    for i = 1, #CHIP_DEFS do
        if UI.chips[i] then UI.chips[i]:SetText(loc[CHIP_DEFS[i].lkey]) end
    end
    UI.listUpBtn:SetText(loc.BTN_UP)
    UI.allBtn:SetText(WT.ICON_PIN .. " " .. loc.BTN_ALL_PINS)
    UI.altLabel:SetText(loc.ALT_LABEL)
    for i = 1, #UI.stepRows do
        if UI.stepRows[i] and UI.stepRows[i].arrowBtn then
            UI.stepRows[i].arrowBtn:SetText(WT.ICON_ARROW .. " " .. loc.BTN_STEP_ARROW)
        end
    end
    UI.entranceBtn:SetText(loc.BTN_ENTRANCE_HERE)
    UI.exactBtn:SetText(loc.BTN_EXACT_HERE)
    UI.refineBtn:SetText(loc.BTN_REFINE)
    UI.resetOverrideBtn:SetText(loc.BTN_RESET_OVERRIDE)
    UI.exportBtn:SetText(loc.BTN_EXPORT)
    UI.refineOkBtn:SetText(loc.BTN_OK)
    if UI.refineCancelBtn then UI.refineCancelBtn:SetText(loc.BTN_CANCEL) end
    UI.SyncModeButtons(UI.lastResult)
    UI.UpdateTabHighlights()
    UI.UpdateChipHighlights(UI.lastResult)
    if UI.floatLabel then UI.floatLabel:SetText(WT.ICON .. " " .. loc.FLOAT_LABEL) end
    UI.RefreshMiniLabels()
    UI.UpdatePrereqBadge()
    UI.UpdateContextBar()
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

--- Pure layout metrics for a window size (clamped to 460x320 .. 980x760).
function UI.ComputeLayout(w, h)
    w = clamp(math.floor((tonumber(w) or DEFAULT_W) + 0.5), MIN_W, MAX_W)
    h = clamp(math.floor((tonumber(h) or DEFAULT_H) + 0.5), MIN_H, MAX_H)
    local left = math.max(164, math.min(260, math.floor(w * 0.33)))
    return {
        w = w, h = h, left = left, right = w - left - 28,
        listSlots = math.max(6, math.min(LIST_POOL, math.floor((h - 196) / 24))),
        stepSlots = math.max(2, math.min(8, math.floor((h - 266) / 46))),
    }
end

local function setLayoutMetrics(m)
    UI.W, UI.H, UI.LEFT_W, UI.RIGHT_W = m.w, m.h, m.left, m.right
    UI.visibleListSlots, UI.visibleStepSlots = m.listSlots, m.stepSlots
end
setLayoutMetrics(UI.ComputeLayout(DEFAULT_W, DEFAULT_H))

local function refineBarHeight()
    local hgt = 24
    if UI.refineEditRow and UI.refineEditRow:IsShown() then hgt = hgt + 26 end
    return hgt
end

--- Lay the refinement bar buttons out left-to-right (optional ones only when relevant).
function UI.LayoutRefineBar()
    if not UI.refineBar then return end
    local order = { UI.entranceBtn, UI.exactBtn, UI.refineBtn }
    if UI.resetOverrideBtn:IsShown() then order[#order + 1] = UI.resetOverrideBtn end
    if UI.exportBtn:IsShown() then order[#order + 1] = UI.exportBtn end
    local gap = 3
    local bw = math.floor((UI.RIGHT_W - gap * 4) / 5)
    UI.refineBar:SetSize(UI.RIGHT_W, 20)
    for i = 1, #order do
        local b = order[i]
        b:SetSize(bw, 20)
        b:ClearAllPoints()
        b:SetPoint("LEFT", UI.refineBar, "LEFT", (i - 1) * (bw + gap), 0)
    end
    if UI.refineEditRow then
        UI.refineEditRow:SetSize(UI.RIGHT_W, 22)
        UI.refineEdit:SetSize(UI.RIGHT_W - 92, 20)
    end
end

function UI.LayoutModeBar()
    if not UI.modeBar then return end
    local bw = math.min(164, math.max(110, math.floor((UI.RIGHT_W - 14) / 2)))
    UI.modeBar:SetSize(UI.RIGHT_W - 8, 20)
    UI.groundBtn:SetSize(bw, 20)
    UI.flightBtn:SetSize(bw, 20)
end

function UI.SyncModeButtons(res)
    if not UI.modeBar then return end
    local loc = L()
    if res and res.ok and res.hasFlightOption then
        local fly = res.usingFlight and true or false
        UI.groundBtn:SetText((not fly) and (WT.ICON_OK .. " |cFF00FFAA" .. loc.BTN_FLIGHT_OFF .. "|r") or loc.BTN_FLIGHT_OFF)
        UI.flightBtn:SetText(fly and (WT.ICON_OK .. " |cFF00FFAA" .. loc.BTN_FLIGHT_ON .. "|r") or loc.BTN_FLIGHT_ON)
        SetButtonActive(UI.groundBtn, not fly)
        SetButtonActive(UI.flightBtn, fly)
        UI.LayoutModeBar()
        UI.modeBar:Show()
        UI.groundBtn:Show()
        UI.flightBtn:Show()
    else
        SetButtonActive(UI.groundBtn, false)
        SetButtonActive(UI.flightBtn, false)
        UI.groundBtn:SetText(loc.BTN_FLIGHT_OFF)
        UI.flightBtn:SetText(loc.BTN_FLIGHT_ON)
        UI.modeBar:Hide()
        UI.groundBtn:Hide()
        UI.flightBtn:Hide()
    end
end

function UI.UpdateTabHighlights()
    SetButtonActive(UI.tabQuests, UI.tab == "quests")
    SetButtonActive(UI.tabPlaces, UI.tab == "places")
end

function UI.UpdateChipHighlights(res)
    if not UI.chips then return end
    local activeCat = (res and res.ok and res.kind == "service" and res.category) or nil
    for i = 1, #CHIP_DEFS do
        local b = UI.chips[i]
        if b then SetButtonActive(b, activeCat == CHIP_DEFS[i].key) end
    end
end

--- Re-layout every widget for a new window size (OnSizeChanged / resize grip / tests).
function UI.Relayout(w, h, fromSizeEvent)
    if UI._inRelayout then return end
    local m = UI.ComputeLayout(w or UI.W, h or UI.H)
    setLayoutMetrics(m)
    local f = UI.frame
    if not f then return m end
    UI._inRelayout = true
    if not fromSizeEvent or m.w ~= w or m.h ~= h then f:SetSize(m.w, m.h) end
    local W, H, LW, RW = m.w, m.h, m.left, m.right
    UI.contextBar:SetSize(W - 24, 20)
    UI.searchBox:SetSize(W - 166, 24)
    local chipW = math.floor((W - 24 - 7 * 4) / 8)
    for i = 1, #UI.chips do
        local b = UI.chips[i]
        b:SetSize(chipW, 22)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 12 + (i - 1) * (chipW + 4), -88)
    end
    UI.left:SetSize(LW, H - 138)
    local tabW = math.floor((LW - 8) / 2)
    if UI.tabQuests then UI.tabQuests:SetSize(tabW, 22) end
    if UI.tabPlaces then UI.tabPlaces:SetSize(tabW, 22) end
    for slot = 1, #UI.listRows do UI.listRows[slot]:SetSize(LW - 8, 22) end
    UI.listDownBtn:SetSize(math.max(72, math.min(142, LW - 84)), 20)
    UI.right:SetSize(RW + 10, H - 138)
    UI.cardSub:SetWidth(RW - 8)
    UI.pill:SetSize(RW - 6, 22)
    UI.pill.text:SetWidth(RW - 16)
    UI.cardNotes:SetWidth(RW - 8)
    for i = 1, #UI.stepRows do
        UI.stepRows[i]:SetWidth(RW - 4)
        UI.stepRows[i].text:SetWidth(RW - 106)
    end
    UI.footer:SetSize(W - 24, 16)
    UI.LayoutModeBar()
    UI.LayoutRefineBar()
    UI._inRelayout = false
    UI.RenderListSlots()
    if UI.lastResult then UI.Render(UI.lastResult, true) end
    return m
end

local function saveWindowGeometry(f)
    local w = (f.GetWidth and f:GetWidth()) or UI.W
    local h = (f.GetHeight and f:GetHeight()) or UI.H
    if type(w) ~= "number" then w = UI.W end
    if type(h) ~= "number" then h = UI.H end
    local m = UI.ComputeLayout(w, h)
    DB().windowSize = { w = m.w, h = m.h }
    return m
end

function UI.Create()
    if UI.frame then return UI.frame end
    local loc = L()
    local db = DB()
    if db.windowSizeVersion ~= 3 then
        db.windowSize = nil
        db.windowPos = nil
        db.windowSizeVersion = 3
    end
    local ws = db.windowSize
    local m = UI.ComputeLayout(type(ws) == "table" and ws.w or DEFAULT_W, type(ws) == "table" and ws.h or DEFAULT_H)
    setLayoutMetrics(m)
    local W, H, LEFT_W, RIGHT_W = m.w, m.h, m.left, m.right

    local f = CreateFrame("Frame", "WhereToNavigatorFrame", UIParent)
    UI.frame = f
    f:SetSize(W, H)
    local wp = db.windowPos
    if type(wp) == "table" and wp.point and wp.x and wp.y then
        f:SetPoint(wp.point, UIParent, wp.relPoint or wp.point, wp.x, wp.y)
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    f:SetFrameStrata("MEDIUM")
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H) -- Midnight 12.0
    else
        if f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end -- legacy clients
        if f.SetMaxResize then f:SetMaxResize(MAX_W, MAX_H) end
    end
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        DB().windowPos = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    Bg(f, 0.02, 0.09, 0.10, 0.96)
    local border = f:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetPoint("TOPRIGHT", 0, 0)
    border:SetHeight(2)
    border:SetColorTexture(0.0, 0.85, 0.7, 0.9)
    f:Hide()
    -- Midnight (16001) zero-taint rule: NEVER touch Blizzard's UISpecialFrames!

    -- Header
    local title = Text(f, "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText(WT.ICON .. " |cFF00FFAA" .. loc.ADDON_TITLE .. "|r")
    UI.title = title

    local coords = Text(f, "GameFontHighlightSmall")
    coords:SetPoint("LEFT", title, "RIGHT", 14, 0)
    coords:SetPoint("RIGHT", f, "TOPRIGHT", -306, 0)
    coords:SetWordWrap(false)
    coords:SetText("")
    UI.coords = coords

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() f:Hide() end)
    UI.closeBtn = close

    local clear = Button(f, WT.ICON_CLEAR .. " " .. loc.CLEAR_BTN, 128, 20)
    clear:SetPoint("TOPRIGHT", -34, -8)
    clear:SetScript("OnClick", function() UI.ClearArrow() end)
    UI.clearBtn = clear

    local mini = Button(f, loc.BTN_MINI, 58, 20)
    mini:SetPoint("RIGHT", clear, "LEFT", -4, 0)
    mini:SetScript("OnClick", function() UI.SetMiniMode(true) end)
    UI.miniBtn = mini

    local scout = Button(f, WT.QuestScout.T[(WT.isRU ~= false) and "ru" or "en"].ANALYZE_BTN, 70, 20)
    scout:SetPoint("RIGHT", mini, "LEFT", -4, 0)
    scout:SetScript("OnClick", function() WT.QuestScout.ShowAnalyze() end)
    UI.scoutBtn = scout

    -- Context indicator bar
    local ctxBar = CreateFrame("Frame", nil, f)
    ctxBar:SetSize(W - 24, 20)
    ctxBar:SetPoint("TOPLEFT", 12, -34)
    Bg(ctxBar, 0.04, 0.15, 0.18, 0.90)
    local ctxText = Text(ctxBar, "GameFontHighlightSmall")
    ctxText:SetPoint("LEFT", 8, 0)
    ctxText:SetPoint("RIGHT", -136, 0)
    ctxText:SetWordWrap(false)
    UI.contextBar = ctxBar
    UI.contextText = ctxText

    local resetCtx = Button(ctxBar, loc.RESET_CTX_BTN, 126, 18)
    resetCtx:SetPoint("RIGHT", ctxBar, "RIGHT", -2, 0)
    resetCtx:SetScript("OnClick", function() UI.SelectFreeMode(true) end)
    resetCtx:Hide()
    UI.resetCtxBtn = resetCtx

    -- Search / Question row
    local box = CreateFrame("EditBox", "WhereToNavigatorSearch", f, "InputBoxTemplate")
    box:SetSize(W - 166, 24)
    box:SetPoint("TOPLEFT", 18, -58)
    box:SetAutoFocus(false)
    box:SetMaxLetters(220)
    box:SetScript("OnEnterPressed", function(self) UI.RunSearch(self:GetText()) end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        if f:IsShown() then f:Hide() end
    end)
    UI.searchBox = box

    local go = Button(f, loc.GO_BTN_FIND, 134, 24)
    go:SetPoint("LEFT", box, "RIGHT", 8, 0)
    go:SetScript("OnClick", function() UI.RunSearch(box:GetText()) end)
    UI.goBtn = go

    -- Quick service chips
    UI.chips = {}
    local chipW = math.floor((W - 24 - 7 * 4) / 8)
    for i = 1, #CHIP_DEFS do
        local c = CHIP_DEFS[i]
        local b = Button(f, loc[c.lkey], chipW, 22)
        b:SetPoint("TOPLEFT", 12 + (i - 1) * (chipW + 4), -88)
        b.category = c.key
        b:SetScript("OnClick", function() UI.RunChip(c.key) end)
        UI.chips[#UI.chips + 1] = b
        UI.chips[c.key] = b
    end

    -- Left column (Direct Button Slots, pool of 22 rows; visible count follows the window height)
    local left = CreateFrame("Frame", nil, f)
    left:SetSize(LEFT_W, H - 138)
    left:SetPoint("TOPLEFT", 10, -116)
    left:EnableMouse(true)
    left:EnableMouseWheel(true)
    Bg(left, 0.01, 0.03, 0.05, 0.80)
    UI.left = left
    UI.listChild = left

    local tabW = math.floor((LEFT_W - 8) / 2)
    local tq = Button(left, WT.ICON_QUEST .. " " .. loc.TAB_QUESTS, tabW, 22)
    tq:SetPoint("TOPLEFT", 2, -2)
    tq:SetScript("OnClick", function() UI.SetTab("quests") end)
    UI.tabQuests = tq
    local tp = Button(left, WT.ICON_PLACE .. " " .. loc.TAB_PLACES, tabW, 22)
    tp:SetPoint("LEFT", tq, "RIGHT", 4, 0)
    tp:SetScript("OnClick", function() UI.SetTab("places") end)
    UI.tabPlaces = tp

    UI.listRows = {}
    for slot = 1, LIST_POOL do
        local row = CreateFrame("Button", nil, left)
        row:SetSize(LEFT_W - 8, 22)
        row:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -28 - (slot - 1) * 24)
        row:EnableMouse(true)
        if row.RegisterForClicks then row:RegisterForClicks("AnyUp") end
        row.bg = Bg(row, 0.07, 0.12, 0.17, 0.88)
        local fs = Text(row, "GameFontHighlightSmall")
        fs:SetPoint("LEFT", 6, 0)
        fs:SetPoint("RIGHT", -6, 0)
        fs:SetWordWrap(false)
        row.text = fs

        row:SetScript("OnEnter", function(self)
            if not self.isHeader and not self.isSelected then
                self.bg:SetColorTexture(0.14, 0.28, 0.36, 0.95)
            end
        end)
        row:SetScript("OnLeave", function()
            UI.UpdateListRowColors()
        end)
        row:SetScript("OnClick", function(self, mouse)
            if self.isHeader then return end
            if self.isFreeMode then
                UI.SelectFreeMode(true)
            elseif self.questID and self.questID > 0 then
                UI.SelectQuest(self.questID, self.rawTitle, mouse == "RightButton")
            elseif self.placeKey then
                UI.RunPlace(self.placeKey)
            end
        end)
        if slot > UI.visibleListSlots then row:Hide() end
        UI.listRows[slot] = row
    end

    local upBtn = Button(left, loc.BTN_UP, 82, 20)
    upBtn:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 4, 4)
    upBtn:SetScript("OnClick", function()
        UI.listOffset = math.max(0, (UI.listOffset or 0) - 6)
        UI.RenderListSlots()
    end)
    UI.listUpBtn = upBtn

    local downBtn = Button(left, loc.BTN_MORE, math.min(142, LEFT_W - 92), 20)
    downBtn:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
    downBtn:SetScript("OnClick", function()
        local total = #(UI.listItems or {})
        local maxOff = math.max(0, total - UI.visibleListSlots)
        UI.listOffset = math.min(maxOff, (UI.listOffset or 0) + 6)
        UI.RenderListSlots()
    end)
    UI.listDownBtn = downBtn

    left:SetScript("OnMouseWheel", function(_, delta)
        local total = #(UI.listItems or {})
        local maxOff = math.max(0, total - UI.visibleListSlots)
        UI.listOffset = math.max(0, math.min(maxOff, (UI.listOffset or 0) - delta * 2))
        UI.RenderListSlots()
    end)

    -- Right column
    local right = CreateFrame("Frame", nil, f)
    right:SetSize(RIGHT_W + 10, H - 138)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
    right:EnableMouse(true)
    right:EnableMouseWheel(true)
    Bg(right, 0.01, 0.05, 0.07, 0.72)
    UI.right = right
    UI.card = right
    UI.cardScroll = right
    UI.listScroll = left

    right:SetScript("OnMouseWheel", function(_, delta)
        if not UI.lastResult or not UI.lastResult.steps then return end
        local total = #UI.lastResult.steps
        if total <= UI.visibleStepSlots then return end
        local maxOff = math.max(0, total - UI.visibleStepSlots)
        UI.stepOffset = math.max(0, math.min(maxOff, (UI.stepOffset or 0) - delta))
        UI.Render(UI.lastResult, true)
    end)

    local ct = Text(right, "GameFontNormalLarge")
    ct:SetPoint("TOPLEFT", 8, -6)
    ct:SetWidth(RIGHT_W - 156)
    UI.cardTitle = ct
    local cs = Text(right, "GameFontHighlight")
    cs:SetPoint("TOPLEFT", ct, "BOTTOMLEFT", 0, -4)
    cs:SetWidth(RIGHT_W - 8)
    UI.cardSub = cs

    local pill = CreateFrame("Frame", nil, right)
    pill:SetSize(RIGHT_W - 6, 22)
    pill:SetPoint("TOPLEFT", cs, "BOTTOMLEFT", 0, -5)
    Bg(pill, 0.05, 0.45, 0.2, 0.88)
    local pt = Text(pill, "GameFontHighlightSmall")
    pt:SetPoint("LEFT", 6, 0)
    pt:SetWidth(RIGHT_W - 16)
    pt:SetWordWrap(false)
    pill.text = pt
    pill:Hide()
    UI.pill = pill

    local allBtn = Button(right, WT.ICON_PIN .. " " .. loc.BTN_ALL_PINS, 110, 20)
    allBtn:SetPoint("TOPRIGHT", right, "TOPRIGHT", -6, -6)
    allBtn:SetScript("OnClick", function()
        if WT.TomTomBridge.SetAllRouteWaypoints() then WT.Print(L().ALL_PINS_SET) end
    end)
    allBtn:Hide()
    UI.allBtn = allBtn

    -- Explicit 2-button route mode selector: [Своим ходом] [Через полётку] (each button turns its mode ON)
    local modeBar = CreateFrame("Frame", nil, right)
    modeBar:SetSize(RIGHT_W - 8, 20)
    modeBar:SetPoint("TOPLEFT", cs, "BOTTOMLEFT", 0, -5)
    modeBar:Hide()
    UI.modeBar = modeBar

    local groundBtn = Button(modeBar, loc.BTN_FLIGHT_OFF, 148, 20)
    groundBtn:SetPoint("LEFT", modeBar, "LEFT", 0, 0)
    groundBtn:SetScript("OnClick", function() UI.SetFlightMode(false) end)
    groundBtn:SetScript("OnEnter", function(self)
        if GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(L().TT_FLIGHT_OFF, 1, 1, 1); GameTooltip:Show() end
    end)
    groundBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    groundBtn:Hide()
    UI.groundBtn = groundBtn

    local flightBtn = Button(modeBar, loc.BTN_FLIGHT_ON, 148, 20)
    flightBtn:SetPoint("LEFT", groundBtn, "RIGHT", 6, 0)
    flightBtn:SetScript("OnClick", function() UI.SetFlightMode(true) end)
    flightBtn:SetScript("OnEnter", function(self)
        if GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(L().TT_FLIGHT_ON, 1, 1, 1); GameTooltip:Show() end
    end)
    flightBtn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    flightBtn:Hide()
    UI.flightBtn = flightBtn
    UI.LayoutModeBar()

    local stepPrevBtn = Button(right, "^", 24, 20)
    stepPrevBtn:SetPoint("RIGHT", allBtn, "LEFT", -2, 0)
    stepPrevBtn:SetScript("OnClick", function()
        UI.stepOffset = math.max(0, (UI.stepOffset or 0) - 1)
        if UI.lastResult then UI.Render(UI.lastResult, true) end
    end)
    stepPrevBtn:Hide()
    UI.stepPrevBtn = stepPrevBtn

    local stepNextBtn = Button(right, "v", 24, 20)
    stepNextBtn:SetPoint("RIGHT", stepPrevBtn, "LEFT", -2, 0)
    stepNextBtn:SetScript("OnClick", function()
        local total = (UI.lastResult and UI.lastResult.steps and #UI.lastResult.steps) or 0
        UI.stepOffset = math.min(math.max(0, total - UI.visibleStepSlots), (UI.stepOffset or 0) + 1)
        if UI.lastResult then UI.Render(UI.lastResult, true) end
    end)
    stepNextBtn:Hide()
    UI.stepNextBtn = stepNextBtn

    UI.stepRows = {}
    UI.altButtons = {}
    local notes = Text(right, "GameFontHighlightSmall")
    notes:SetWidth(RIGHT_W - 8)
    UI.cardNotes = notes
    local altLabel = Text(right, "GameFontNormalSmall")
    altLabel:SetText(loc.ALT_LABEL)
    altLabel:Hide()
    UI.altLabel = altLabel

    -- Refinement bar: [Вход здесь] [Это здесь] [Уточнить] [Сброс] [Экспорт] (+ inline EditBox above)
    local bar = CreateFrame("Frame", nil, right)
    bar:SetSize(RIGHT_W, 20)
    bar:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 4, 4)
    bar:Hide()
    UI.refineBar = bar
    local function barButton(lkey, ttKey, onClick)
        local b = Button(bar, loc[lkey], 80, 20)
        b:SetScript("OnClick", onClick)
        b:SetScript("OnEnter", function(self)
            if GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(L()[ttKey], 1, 1, 1); GameTooltip:Show() end
        end)
        b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
        return b
    end
    UI.entranceBtn = barButton("BTN_ENTRANCE_HERE", "TT_ENTRANCE_HERE", function() UI.DoMarkEntrance() end)
    UI.exactBtn = barButton("BTN_EXACT_HERE", "TT_EXACT_HERE", function() UI.DoMarkExact() end)
    UI.refineBtn = barButton("BTN_REFINE", "TT_REFINE", function() UI.OpenRefineInput() end)
    UI.resetOverrideBtn = barButton("BTN_RESET_OVERRIDE", "TT_RESET_OVERRIDE", function() UI.DoResetOverride() end)
    UI.exportBtn = barButton("BTN_EXPORT", "TT_EXPORT", function() UI.ShowExportDialog() end)
    UI.resetOverrideBtn:Hide()
    UI.exportBtn:Hide()

    local editRow = CreateFrame("Frame", nil, right)
    editRow:SetSize(RIGHT_W, 22)
    editRow:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4)
    editRow:Hide()
    UI.refineEditRow = editRow
    local edit = CreateFrame("EditBox", nil, editRow, "InputBoxTemplate")
    edit:SetSize(RIGHT_W - 92, 20)
    edit:SetPoint("LEFT", editRow, "LEFT", 6, 0)
    edit:SetAutoFocus(false)
    edit:SetMaxLetters(160)
    edit:SetScript("OnEnterPressed", function(self) UI.SubmitRefine(self:GetText()) end)
    edit:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
        UI.CloseRefineInput()
    end)
    UI.refineEdit = edit
    local okBtn = Button(editRow, loc.BTN_OK, 44, 20)
    okBtn:SetPoint("LEFT", edit, "RIGHT", 6, 0)
    okBtn:SetScript("OnClick", function() UI.SubmitRefine(edit:GetText()) end)
    UI.refineOkBtn = okBtn
    local cancelBtn = Button(editRow, loc.BTN_CANCEL, 26, 20)
    cancelBtn:SetPoint("LEFT", okBtn, "RIGHT", 4, 0)
    cancelBtn:SetScript("OnClick", function() UI.CloseRefineInput() end)
    UI.refineCancelBtn = cancelBtn
    UI.LayoutRefineBar()

    -- Footer bar: version + clickable Prerequisite Status Badge
    local footer = CreateFrame("Button", nil, f)
    footer:SetSize(W - 24, 16)
    footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 4)
    if footer.RegisterForClicks then footer:RegisterForClicks("AnyUp") end
    local footerLeft = Text(footer, "GameFontDisableSmall")
    footerLeft:SetPoint("LEFT", 2, 0)
    footerLeft:SetText("WhereTo v" .. WT.VERSION .. "  |cFF666666(/kuda • /куда • /wt)|r")
    local prereqText = Text(footer, "GameFontHighlightSmall")
    prereqText:SetPoint("RIGHT", -24, 0)
    prereqText:SetJustifyH("RIGHT")
    UI.prereqText = prereqText
    UI.prereqBtn = footer
    UI.footer = footer
    footer:SetScript("OnClick", function() WT.PrintPrerequisites() end)
    UI.UpdatePrereqBadge()

    -- OS-style bottom-right resize grip
    local grip = CreateFrame("Button", nil, f)
    grip:SetSize(18, 18)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then f:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", function()
        f:StopMovingOrSizing()
        local gm = saveWindowGeometry(f)
        UI.Relayout(gm.w, gm.h)
    end)
    grip:SetScript("OnEnter", function(self)
        if GameTooltip then GameTooltip:SetOwner(self, "ANCHOR_TOP"); GameTooltip:AddLine(L().TT_RESIZE, 1, 1, 1); GameTooltip:Show() end
    end)
    grip:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    UI.resizeGrip = grip
    f:SetScript("OnSizeChanged", function(_, w, h) UI.Relayout(w, h, true) end)

    f:SetScript("OnShow", function()
        UI.UpdatePrereqBadge()
        UI.UpdateCoords()
        UI.RefreshList()
        UI.UpdateContextBar()
    end)
    local acc = 0
    f:SetScript("OnUpdate", function(_, elapsed)
        acc = acc + (elapsed or 0)
        if acc >= 0.25 then
            acc = 0
            UI.UpdateCoords()
        end
    end)

    UI.tab = "quests"
    UI.UpdateTabHighlights()
    UI.UpdateContextBar()
    UI.ShowHint()
    return f
end

function UI.ShowHint()
    if not UI.cardTitle then return end
    local loc = L()
    UI.cardTitle:SetText(loc.HINT_TITLE)
    UI.cardSub:SetText(loc.HINT_SUB)
    UI.pill:Hide()
    UI.allBtn:Hide()
    UI.SyncModeButtons(nil)
    UI.UpdateChipHighlights(nil)
    if UI.stepPrevBtn then UI.stepPrevBtn:Hide() end
    if UI.stepNextBtn then UI.stepNextBtn:Hide() end
    UI.UpdateRefineBar(nil)
    UI.HideSteps()
end

function UI.UpdateCoords()
    if not UI.coords then return end
    local loc = L()
    local pos = WT.Engine.GetPlayerPos()
    if pos then
        if pos.inInstance then
            UI.coords:SetText(string.format("%s %s %s", loc.YOU_LABEL, tostring(pos.zoneName), loc.IN_INSTANCE_TAG))
        else
            UI.coords:SetText(string.format("%s %s [%s, %s]%s", loc.YOU_LABEL, tostring(pos.zoneName), f1(pos.x), f1(pos.y),
                pos.stale and loc.LAST_KNOWN_TAG or ""))
        end
    else
        UI.coords:SetText(loc.NO_COORDS)
    end
end

--------------------------------------------------------------------------------
-- Left list (Position #1 = Free Search + Quests / Places)
--------------------------------------------------------------------------------

function UI.UpdateListRowColors()
    if not UI.listRows then return end
    for slot = 1, #UI.listRows do
        local row = UI.listRows[slot]
        if row and row:IsShown() then
            if row.isHeader then
                row.bg:SetColorTexture(0.02, 0.06, 0.08, 0.40)
            elseif row.isSelected then
                row.bg:SetColorTexture(0.0, 0.48, 0.36, 0.96)
            elseif row.isFreeMode then
                row.bg:SetColorTexture(0.09, 0.18, 0.24, 0.92)
            else
                row.bg:SetColorTexture(0.06, 0.11, 0.16, 0.86)
            end
        end
    end
end

function UI.RenderListSlots()
    if not UI.listRows then return end
    local loc = L()
    local items = UI.listItems or {}
    local slots = UI.visibleListSlots
    local maxOff = math.max(0, #items - slots)
    if (UI.listOffset or 0) > maxOff then UI.listOffset = maxOff end
    local off = UI.listOffset or 0

    for slot = 1, #UI.listRows do
        local row = UI.listRows[slot]
        local it = (slot <= slots) and items[off + slot] or nil
        if it then
            row.isHeader = it.isHeader and true or false
            row.isFreeMode = it.isFreeMode and true or false
            row.questID = it.questID
            row.rawTitle = it.rawTitle
            row.placeKey = it.placeKey
            local selected = false
            if UI.tab == "quests" then
                if it.isFreeMode and (not UI.selectedQuestID or UI.selectedQuestID == 0) then
                    selected = true
                elseif it.questID and it.questID > 0 and it.questID == UI.selectedQuestID then
                    selected = true
                end
            elseif it.placeKey and UI.selectedPlaceKey == it.placeKey then
                selected = true
            end
            row.isSelected = selected
            local prefix = it.isHeader and "" or (selected and "|cFF00FFAA> |r" or "  ")
            row.text:SetText(prefix .. it.text)
            row:Show()
        else
            row.isHeader = false
            row.isFreeMode = false
            row.isSelected = false
            row.questID = nil
            row.rawTitle = nil
            row.placeKey = nil
            row:Hide()
        end
    end
    UI.UpdateListRowColors()

    if UI.listUpBtn and UI.listDownBtn then
        if #items > slots then
            UI.listUpBtn:Show()
            UI.listDownBtn:SetText(string.format(loc.BTN_MORE_FMT, math.min(#items, off + slots), #items))
            UI.listDownBtn:Show()
        else
            UI.listUpBtn:Hide()
            UI.listDownBtn:Hide()
        end
    end
end

function UI.SetTab(tab)
    UI.tab = tab
    DB().lastTab = tab
    UI.listOffset = 0
    UI.UpdateTabHighlights()
    UI.RefreshList()
end

function UI.RefreshList()
    if not UI.left then return end
    local loc = L()
    local items = {}
    local quests = WT.ServiceFinder.GetActiveQuests()
    if UI.tabQuests then UI.tabQuests:SetText(WT.ICON_QUEST .. " " .. loc.TAB_QUESTS .. " (" .. #quests .. ")") end
    if UI.tabPlaces then UI.tabPlaces:SetText(WT.ICON_PLACE .. " " .. loc.TAB_PLACES) end
    UI.UpdateTabHighlights()

    if UI.selectedQuestID and UI.selectedQuestID > 0 then
        local stillHere = false
        for i = 1, #quests do
            if quests[i].questID == UI.selectedQuestID then
                stillHere = true
                UI.selectedQuestTitle = quests[i].title
                break
            end
        end
        if not stillHere then
            UI.selectedQuestID = 0
            UI.selectedQuestTitle = nil
            UI.UpdateContextBar()
        end
    end

    if UI.tab == "quests" then
        items[#items + 1] = {
            isFreeMode = true,
            questID = 0,
            text = loc.FREE_MODE_ROW,
        }
        if #quests == 0 then
            items[#items + 1] = { isHeader = true, text = loc.QUEST_LOG_EMPTY }
        end
        for i = 1, #quests do
            local q = quests[i]
            local label
            if q.isComplete then
                label = "|cFF33FF66" .. loc.READY_TAG .. "|r " .. q.title
            else
                label = string.format("|cFFFFD100[%d]|r %s", q.level or 0, q.title)
            end
            items[#items + 1] = { text = label, questID = q.questID, rawTitle = q.title }
        end
    else
        local list = WT.TravelGraph.PlacesForUI(WT.Engine.Faction(), WT.Engine.Level())
        local lastSection
        for i = 1, #list do
            local e = list[i]
            if e.section ~= lastSection then
                lastSection = e.section
                local hdr = (e.section == "dungeon" and loc.HDR_DUNGEONS) or (e.section == "city" and loc.HDR_CITIES) or loc.HDR_HUBS
                items[#items + 1] = { isHeader = true, text = "|cFF00FFAA— " .. hdr .. " —|r" }
            end
            local p = e.place
            local label = WT.TravelGraph.PlaceTitle(p)
            if p.lvlMin then
                local lv = string.format(" (%d–%d)", p.lvlMin, p.lvlMax or p.lvlMin)
                label = e.near and ("|cFF33FF66" .. label .. lv .. "|r") or (label .. "|cFF999999" .. lv .. "|r")
            elseif e.section == "city" and not e.own then
                label = "|cFFCC6666" .. label .. "|r"
            end
            items[#items + 1] = { text = label, placeKey = p.key }
        end
    end
    UI.listItems = items
    UI.RenderListSlots()
end

--------------------------------------------------------------------------------
-- Result card
--------------------------------------------------------------------------------

function UI.HideSteps()
    for i = 1, #UI.stepRows do UI.stepRows[i]:Hide() end
    for i = 1, #UI.altButtons do UI.altButtons[i]:Hide() end
    if UI.altLabel then UI.altLabel:Hide() end
    if UI.cardNotes then UI.cardNotes:SetText("") end
end

local function activateStep(stepIndex)
    if not stepIndex then return end
    local loc = L()
    local TB = WT.TomTomBridge
    local res = UI.lastResult
    if res and res.ok and res.steps and res.steps[stepIndex] then
        if not TB.currentRoute or TB.currentRoute.steps ~= res.steps then
            TB.SetRoute(res.steps, true, { activeIndex = stepIndex, title = res.title })
        else
            TB.SetSingleStep(stepIndex)
        end
        local s = res.steps[stepIndex]
        WT.Print(string.format(loc.STEP_ARROW_FMT, stepIndex, tostring(s.title), f1(s.x), f1(s.y)))
        UI.Render(res, true)
    elseif TB.SetSingleStep(stepIndex) then
        local r = TB.currentRoute
        local s = r and r.steps[stepIndex]
        if s then
            WT.Print(string.format(loc.STEP_ARROW_FMT, stepIndex, tostring(s.title), f1(s.x), f1(s.y)))
        end
    end
end

local function getStepRow(i)
    local row = UI.stepRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, UI.right)
    row:SetSize(UI.RIGHT_W - 4, 44)
    row:EnableMouse(true)
    if row.RegisterForClicks then row:RegisterForClicks("AnyUp") end
    local bg = Bg(row, 0.05, 0.15, 0.17, 0.85)
    row.bg = bg
    local fs = Text(row, "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", 6, -4)
    fs:SetWidth(UI.RIGHT_W - 106)
    row.text = fs
    row:SetScript("OnClick", function(self) activateStep(self.stepIndex) end)
    row:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(0.10, 0.28, 0.30, 0.94)
    end)
    row:SetScript("OnLeave", function(self)
        local _, activeIdx = WT.TomTomBridge.GetActiveStep()
        local active = (activeIdx == self.stepIndex)
        self.bg:SetColorTexture(0.05, active and 0.30 or 0.15, active and 0.18 or 0.17, 0.88)
    end)
    local b = Button(row, WT.ICON_ARROW .. " " .. L().BTN_STEP_ARROW, 92, 20)
    b:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    b:SetScript("OnClick", function(self) activateStep(self.stepIndex) end)
    row.arrowBtn = b
    UI.stepRows[i] = row
    return row
end

local function getAltButton(i)
    local b = UI.altButtons[i]
    if b then return b end
    b = Button(UI.right, "", 100, 20)
    b:SetScript("OnClick", function(self)
        if self.alt then UI.Render(WT.Engine.Alternative(self.alt)) end
    end)
    UI.altButtons[i] = b
    return b
end

function UI.Render(res, keepStepOffset)
    UI.Create()
    local loc = L()
    local RIGHT_W, SLOTS = UI.RIGHT_W, UI.visibleStepSlots
    UI.lastResult = res
    UI.HideSteps()
    UI.UpdatePrereqBadge()
    UI.UpdateChipHighlights(res)
    if not res then UI.SyncModeButtons(nil); UI.UpdateRefineBar(nil); return end
    if not res.ok then
        UI.cardTitle:SetText(loc.NOT_FOUND)
        UI.cardSub:SetText(tostring(res.message or ""))
        UI.pill:Hide()
        UI.allBtn:Hide()
        UI.SyncModeButtons(nil)
        if UI.stepPrevBtn then UI.stepPrevBtn:Hide() end
        if UI.stepNextBtn then UI.stepNextBtn:Hide() end
        UI.UpdateRefineBar(nil)
        return
    end
    local totalSteps = #res.steps
    local maxOffset = math.max(0, totalSteps - SLOTS)
    local hasPager = totalSteps > SLOTS
    local btnReserve = 12 + ((totalSteps > 1) and 112 or 0) + (hasPager and 52 or 0)
    UI.cardTitle:SetWidth(math.max(90, RIGHT_W - btnReserve))
    UI.cardTitle:SetText(tostring(res.title))
    local sub = string.format("%s — [%s, %s]", tostring(res.zoneName or "?"), f1(res.x), f1(res.y))
    if res.yards then sub = sub .. " • " .. string.format(loc.YARDS_FMT, math.floor(res.yards + 0.5)) end
    if #res.steps > 1 then sub = sub .. " • " .. string.format(loc.ROUTE_STEPS_FMT, #res.steps, WT.Engine.StepsWord(#res.steps)) end
    if res.subtitleExtra then sub = sub .. " • " .. res.subtitleExtra end
    UI.cardSub:SetText(sub)

    local TB = WT.TomTomBridge
    local step, idx = TB.GetActiveStep()
    if step then
        local via = TB.HasTomTom() and loc.PILL_TOMTOM or loc.PILL_BLIZZARD
        UI.pill.text:SetText(string.format("%s %s: %s [%s, %s]", WT.ICON_OK, via, tostring(step.title), f1(step.x), f1(step.y)))
        UI.pill:Show()
    else
        UI.pill:Hide()
    end
    if #res.steps > 1 then UI.allBtn:Show() else UI.allBtn:Hide() end

    UI.stepPrevBtn:ClearAllPoints()
    UI.stepPrevBtn:SetPoint("RIGHT", UI.allBtn, "LEFT", -2, 0)

    if not keepStepOffset then
        if idx and idx > SLOTS then
            UI.stepOffset = math.min(maxOffset, idx - 1)
        else
            UI.stepOffset = 0
        end
    end
    UI.stepOffset = math.min(maxOffset, UI.stepOffset or 0)
    if hasPager then
        UI.stepPrevBtn:Show()
        UI.stepNextBtn:Show()
    else
        UI.stepPrevBtn:Hide()
        UI.stepNextBtn:Hide()
    end

    local rawTitleH = UI.cardTitle.GetStringHeight and UI.cardTitle:GetStringHeight()
    local titleH = (type(rawTitleH) == "number" and rawTitleH > 0) and math.ceil(rawTitleH) or 18
    local rawSubH = UI.cardSub.GetStringHeight and UI.cardSub:GetStringHeight()
    local subH = (type(rawSubH) == "number" and rawSubH > 0) and math.ceil(rawSubH) or 14
    local headerY = -(6 + titleH + 4 + subH)
    if res.hasFlightOption then
        UI.modeBar:ClearAllPoints()
        UI.modeBar:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 8, headerY - 5)
        UI.SyncModeButtons(res)
        headerY = headerY - 25
    else
        UI.SyncModeButtons(nil)
    end
    if UI.pill:IsShown() then
        UI.pill:ClearAllPoints()
        UI.pill:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 6, headerY - 5)
        headerY = headerY - 27
    end
    local y = headerY - 6
    if not res.hasFlightOption and y > -76 then y = -76 end
    local compactStepCap = (res.hasFlightOption and UI.H < 400) and 43 or 68
    local startIdx = (UI.stepOffset or 0) + 1
    local stopIdx = math.min(totalSteps, startIdx + SLOTS - 1)
    local slot = 0
    for i = startIdx, stopIdx do
        slot = slot + 1
        local s = res.steps[i]
        local row = getStepRow(slot)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 6, y)
        row:SetWidth(RIGHT_W - 4)
        row.text:SetWidth(RIGHT_W - 106)
        local active = (idx == i)
        local num = active and string.format("|cFF33FF66%d.|r", i) or string.format("|cFFFFD100%d.|r", i)
        local line = string.format("%s %s\n|cFFAAAAAA%s [%s, %s]|r", num, tostring(s.title), tostring(s.zoneName or ""), f1(s.x), f1(s.y))
        if s.note and s.note ~= "" then line = line .. "\n|cFFCCCCCC" .. tostring(s.note) .. "|r" end
        row.text:SetText(line)
        local rawH = row.text.GetStringHeight and row.text:GetStringHeight()
        local textH = (type(rawH) == "number") and rawH or 0
        local minH = (s.note and s.note ~= "") and math.min(50, compactStepCap) or 38
        local hgt = math.min(compactStepCap, math.max(minH, math.ceil(textH) + 10))
        row:SetHeight(hgt)
        row.bg:SetColorTexture(0.05, active and 0.30 or 0.15, active and 0.18 or 0.17, 0.88)
        row.stepIndex = i
        row.arrowBtn.stepIndex = i
        row.arrowBtn:SetText((active and WT.ICON_OK or WT.ICON_ARROW) .. " " .. loc.BTN_STEP_ARROW)
        SetButtonActive(row.arrowBtn, active)
        row:Show()
        y = y - hgt - 3
    end

    if res.notes and #res.notes > 0 then
        local maxNotes = math.min(#res.notes, 4)
        local shownNotes = {}
        for i = 1, maxNotes do shownNotes[i] = res.notes[i] end
        UI.cardNotes:ClearAllPoints()
        UI.cardNotes:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 8, y - 2)
        UI.cardNotes:SetText("|cFFFFD100•|r " .. table.concat(shownNotes, "\n|cFFFFD100•|r "))
        y = y - 15 * (#shownNotes + 1)
    end

    UI.UpdateRefineBar(res)
    local alts = res.alternatives or {}
    if #alts > 0 and y > -(UI.H - 185 - refineBarHeight()) then
        UI.altLabel:ClearAllPoints()
        UI.altLabel:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 8, y - 2)
        UI.altLabel:Show()
        y = y - 18
        local x = 8
        for i = 1, math.min(#alts, 5) do
            local b = getAltButton(i)
            local alt = alts[i]
            b.alt = alt
            local label = tostring(alt.label)
            local isCurrentAlt = false
            if alt.questID and res.kind == "quest" and alt.point then
                local p = alt.point
                isCurrentAlt = (alt.questMode == res.mode)
                    and ((p.npcId and p.npcId == res.npcId) or (p.objectId and p.objectId == res.objectId))
                    and true or false
            end
            b:SetText(label)
            SetButtonActive(b, isCurrentAlt)
            local w = math.min(205, 22 + 6 * WT.TextSearch.Len(label))
            b:SetWidth(w)
            if x + w > RIGHT_W then x = 8; y = y - 22 end
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", UI.right, "TOPLEFT", x, y)
            b:Show()
            x = x + w + 4
        end
    end
end

--- Show/hide the refinement bar and its optional buttons for a result.
function UI.UpdateRefineBar(res)
    if not UI.refineBar then return end
    if not res or not res.ok then
        UI.refineBar:Hide()
        if UI.refineEditRow then UI.refineEditRow:Hide() end
        SetButtonActive(UI.refineBtn, false)
        return
    end
    UI.refineBar:Show()
    SetButtonActive(UI.refineBtn, UI.refineEditRow and UI.refineEditRow:IsShown())
    UI.resetOverrideBtn:SetShown(res.hasUserOverride and true or false)
    UI.exportBtn:SetShown(next(DB().userOverrides or {}) ~= nil)
    UI.LayoutRefineBar()
end

--------------------------------------------------------------------------------
-- Actions
--------------------------------------------------------------------------------

local function after(res)
    UI.lastResult = res
    if UI.frame and UI.frame:IsShown() then UI.Render(res) end
    return res
end

function UI.SelectFreeMode(focusInput)
    UI.Create()
    UI.selectedQuestID = 0
    UI.selectedQuestTitle = nil
    UI.selectedPlaceKey = nil
    UI.UpdateContextBar()
    UI.RenderListSlots()
    UI.ShowHint()
    if focusInput and UI.searchBox then
        UI.searchBox:SetText("")
        UI.searchBox:SetFocus()
    end
end

function UI.SelectQuest(questID, questTitle, forceTurnIn)
    UI.Create()
    UI.selectedQuestID = questID
    UI.selectedPlaceKey = nil
    if not questTitle then
        local quests = WT.ServiceFinder.GetActiveQuests()
        for i = 1, #quests do
            if quests[i].questID == questID then questTitle = quests[i].title; break end
        end
    end
    UI.selectedQuestTitle = questTitle
    UI.UpdateContextBar()
    UI.RenderListSlots()
    local res = WT.Engine.Quest(questID, forceTurnIn)
    UI.Render(res)
    if UI.searchBox then
        UI.searchBox:SetText("")
        UI.searchBox:SetFocus()
    end
    return res
end

function UI.RunSearch(text)
    UI.Create()
    text = tostring(text or "")
    if text:match("^%s*$") then
        if UI.selectedQuestID and UI.selectedQuestID > 0 then
            local res = WT.Engine.Quest(UI.selectedQuestID, false)
            UI.Render(res)
            if UI.searchBox then UI.searchBox:ClearFocus() end
            return res
        end
        return nil
    end
    WT.RouteChain.Clear()
    local opts = {}
    if UI.selectedQuestID and UI.selectedQuestID > 0 then
        opts.selectedQuestID = UI.selectedQuestID
    end
    local res = WT.Engine.Query(text, opts)
    UI.Render(res)
    if UI.searchBox then
        UI.searchBox:HighlightText()
        UI.searchBox:ClearFocus()
    end
    return res
end

function UI.RunChip(category)
    local res = WT.Engine.Chip(category)
    UI.Create()
    UI.Render(res)
    return res
end

function UI.RunQuest(questID, forceTurnIn)
    return UI.SelectQuest(questID, nil, forceTurnIn)
end

function UI.RunPlace(key)
    UI.Create()
    UI.selectedPlaceKey = key
    UI.RenderListSlots()
    local res = WT.Engine.Place(key)
    UI.Render(res)
    return res
end

function UI.ClearArrow()
    WT.RouteChain.Clear()
    WT.TomTomBridge.ClearRoute()
    WT.Print(L().ARROW_CLEARED)
    if UI.pill then UI.pill:Hide() end
end

function UI.Show(tab)
    UI.Create()
    if tab then UI.SetTab(tab) end
    if UI.mini and UI.mini:IsShown() then
        UI.mini:Hide()
        DB().miniMode = false
    end
    UI.frame:Show()
    UI.RefreshList()
    if UI.lastResult then UI.Render(UI.lastResult) end
end

function UI.Toggle(focus)
    UI.Create()
    if UI.frame:IsShown() then
        UI.frame:Hide()
    else
        UI.Show()
        if focus and UI.searchBox then UI.searchBox:SetFocus(); UI.searchBox:HighlightText() end
    end
end

--------------------------------------------------------------------------------
-- v1.1.0 actions: flight toggle, refinement bar, export dialog
--------------------------------------------------------------------------------

local function currentResult()
    local r = UI.lastResult
    if r and r.ok then return r end
    r = WT.Engine.lastResult
    if r and r.ok then return r end
    return UI.lastResult
end

local function afterRefine(res)
    if UI.frame and UI.frame:IsShown() and res and res == UI.lastResult then UI.Render(res, true) end
    UI.UpdateMini()
end

--- Explicit mode activation: UI.SetFlightMode(false) = [Своим ходом], UI.SetFlightMode(true) = [Через полётку].
--- Clicking an already-active mode button keeps it ON (never flips to the opposite state).
function UI.SetFlightMode(useFlight)
    local want = useFlight and true or false
    local res = currentResult()
    if not res or not res.hasFlightOption then return nil end
    local changed = (res.usingFlight ~= want)
    WT.Engine.ToggleFlightMode(res, want)
    if changed then
        WT.Print(res.usingFlight and L().FLIGHT_MODE_ON or L().FLIGHT_MODE_OFF)
    end
    afterRefine(res)
    return res
end

--- Programmatic helper (requires explicit boolean when called from UI; nil flips only for legacy callers).
function UI.ToggleFlight(forceBool)
    local res = currentResult()
    if not res or not res.hasFlightOption then return nil end
    if forceBool ~= nil then return UI.SetFlightMode(forceBool) end
    return UI.SetFlightMode(not res.usingFlight)
end

--- [Вход здесь]
function UI.DoMarkEntrance(res)
    res = res or currentResult()
    local ok, keyOrErr, v = WT.Engine.MarkEntranceHere(res)
    if ok then
        WT.Print(string.format(L().REFINE_ENTRANCE_OK_FMT, tostring(v.title), f1(v.x), f1(v.y)))
    else
        WT.Print(tostring(keyOrErr))
    end
    afterRefine(res)
    return ok, keyOrErr
end

--- [Это здесь] (takes the npcId from the current target when the result has none)
function UI.DoMarkExact(res)
    res = res or currentResult()
    local ok, keyOrErr, ex = WT.Engine.MarkExactHere(res)
    if ok then
        WT.Print(string.format(L().REFINE_EXACT_OK_FMT, f1(ex.x), f1(ex.y)))
    else
        WT.Print(tostring(keyOrErr))
    end
    afterRefine(res)
    return ok, keyOrErr
end

--- [Уточнить]: open and focus the inline EditBox above the refinement bar (one-way ON; [X] or Esc closes).
function UI.OpenRefineInput()
    return UI.ToggleRefineInput(true)
end

function UI.CloseRefineInput()
    return UI.ToggleRefineInput(false)
end

function UI.ToggleRefineInput(show)
    if not UI.refineEditRow then return false end
    if show == nil then show = true end
    if show then
        local wasShown = UI.refineEditRow:IsShown()
        UI.refineEditRow:Show()
        if not wasShown and not UI.refineEdit.__keepText then UI.refineEdit:SetText("") end
        UI.refineEdit:SetFocus()
    else
        UI.refineEditRow:Hide()
        UI.refineEdit:ClearFocus()
    end
    SetButtonActive(UI.refineBtn, show)
    if UI.lastResult and UI.lastResult.ok then UI.Render(UI.lastResult, true) end
    return show
end

--- Submit the inline refinement text ("31.8 16.7 вход под корнями" / "на 2 этаже слева").
function UI.SubmitRefine(text, res)
    res = res or currentResult()
    local loc = L()
    local ok, kind, key = WT.Engine.RefineFreeText(res, text)
    if not ok then
        WT.Print(tostring(kind))
        return false, kind
    end
    local e = (DB().userOverrides or {})[key] or {}
    if kind == "entrance" then
        local v = e.via and e.via[#e.via] or {}
        WT.Print(string.format(loc.REFINE_ENTRANCE_OK_FMT, tostring(v.title or ""), f1(v.x), f1(v.y)))
    elseif kind == "exact" then
        local ex = e.exact or {}
        WT.Print(string.format(loc.REFINE_EXACT_OK_FMT, f1(ex.x), f1(ex.y)))
    else
        WT.Print(loc.REFINE_NOTE_OK)
    end
    if UI.refineEditRow then
        UI.refineEdit:SetText("")
        UI.refineEdit:ClearFocus()
        UI.refineEditRow:Hide()
    end
    SetButtonActive(UI.refineBtn, false)
    afterRefine(res)
    return true, kind, key
end

--- [Сброс]
function UI.DoResetOverride(res)
    res = res or currentResult()
    local had = WT.Engine.ResetUserOverride(res)
    WT.Print(had and L().REFINE_RESET_OK or L().REFINE_RESET_NONE)
    afterRefine(res)
    return had
end

--- [Экспорт] / `/kuda export`: pre-highlighted text ready for Ctrl+C.
function UI.ShowExportDialog()
    local loc = L()
    local text, n = WT.Engine.ExportUserOverrides()
    if n == 0 then
        WT.Print(loc.EXPORT_EMPTY)
        return nil, 0
    end
    local d = UI.exportDialog
    if not d then
        d = CreateFrame("Frame", "WhereToExportDialog", UIParent)
        d:SetSize(560, 300)
        d:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        d:SetFrameStrata("MEDIUM")
        if d.SetToplevel then d:SetToplevel(true) end
        d:SetMovable(true)
        d:EnableMouse(true)
        d:SetClampedToScreen(true)
        d:RegisterForDrag("LeftButton")
        d:SetScript("OnDragStart", function(self) self:StartMoving() end)
        d:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
        Bg(d, 0.02, 0.08, 0.10, 0.97)
        local title = Text(d, "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        d.title = title
        local hint = Text(d, "GameFontHighlightSmall")
        hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
        hint:SetWidth(530)
        d.hint = hint
        local close = CreateFrame("Button", nil, d, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", 2, 2)
        close:SetScript("OnClick", function() d:Hide() end)
        d.closeBtn = close
        local scroll = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", 12, -46)
        scroll:SetPoint("BOTTOMRIGHT", -32, 12)
        local edit = CreateFrame("EditBox", nil, scroll)
        edit:SetMultiLine(true)
        edit:SetAutoFocus(false)
        edit:SetWidth(510)
        if edit.SetFontObject and _G.ChatFontNormal then edit:SetFontObject(_G.ChatFontNormal) end
        edit:SetScript("OnEscapePressed", function(self)
            self:ClearFocus()
            d:Hide()
        end)
        scroll:SetScrollChild(edit)
        d.edit = edit
        d:Hide()
        UI.exportDialog = d
    end
    d.title:SetText(WT.ICON .. " |cFF00FFAA" .. loc.EXPORT_TITLE .. "|r")
    d.hint:SetText(loc.EXPORT_HINT)
    d.edit:SetText(text)
    d:Show()
    d.edit:SetFocus()
    d.edit:HighlightText()
    UI.exportText = text
    WT.Print(string.format(loc.EXPORT_COUNT_FMT, n))
    return d, n
end

--------------------------------------------------------------------------------
-- Mini-Tracker HUD (WhereToMiniFrame)
--------------------------------------------------------------------------------

local MINI_CHAIN_NEXT = "|TInterface\\Buttons\\UI-SpellbookIcon-NextPage-Up:14:14|t"

function UI.RefreshMiniLabels()
    local m = UI.mini
    if not m then return end
    local loc = L()
    m.expandBtn:SetText(loc.MINI_EXPAND)
    m.closeBtn:SetText(loc.MINI_CLOSE)
    m.prevBtn:SetText(loc.MINI_PREV)
    m.arrowBtn:SetText(loc.MINI_ARROW)
    m.entranceBtn:SetText(loc.MINI_ENTRANCE)
    m.hereBtn:SetText(loc.MINI_HERE)
    UI.UpdateMini()
end

function UI.CreateMini()
    if UI.mini then return UI.mini end
    local loc = L()
    local m = CreateFrame("Frame", "WhereToMiniFrame", UIParent)
    m:SetSize(UI.MINI_W, UI.MINI_H)
    local mp = DB().miniPos
    if type(mp) == "table" and mp.point and mp.x and mp.y then
        m:SetPoint(mp.point, UIParent, mp.relPoint or mp.point, mp.x, mp.y)
    else
        m:SetPoint("TOP", UIParent, "TOP", 0, -72)
    end
    m:SetFrameStrata("MEDIUM")
    m:SetClampedToScreen(true)
    m:SetMovable(true)
    m:EnableMouse(true)
    m:RegisterForDrag("LeftButton")
    m:SetScript("OnDragStart", function(self) self:StartMoving() end)
    m:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        DB().miniPos = { point = point, relPoint = relPoint, x = x, y = y }
    end)
    Bg(m, 0.02, 0.09, 0.10, 0.92)
    local border = m:CreateTexture(nil, "BORDER")
    border:SetPoint("TOPLEFT", 0, 0)
    border:SetPoint("TOPRIGHT", 0, 0)
    border:SetHeight(2)
    border:SetColorTexture(0.0, 0.85, 0.7, 0.9)

    local title = Text(m, "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 8, -7)
    title:SetWidth(UI.MINI_W - 96)
    title:SetWordWrap(false)
    m.title = title

    local closeBtn = Button(m, loc.MINI_CLOSE, 22, 18)
    closeBtn:SetPoint("TOPRIGHT", m, "TOPRIGHT", -4, -4)
    closeBtn:SetScript("OnClick", function() UI.HideMini() end)
    m.closeBtn = closeBtn
    local expandBtn = Button(m, loc.MINI_EXPAND, 58, 18)
    expandBtn:SetPoint("RIGHT", closeBtn, "LEFT", -3, 0)
    expandBtn:SetScript("OnClick", function() UI.SetMiniMode(false) end)
    m.expandBtn = expandBtn

    local stepText = Text(m, "GameFontHighlightSmall")
    stepText:SetPoint("TOPLEFT", 8, -28)
    stepText:SetWidth(UI.MINI_W - 16)
    stepText:SetWordWrap(false)
    m.stepText = stepText
    local noteText = Text(m, "GameFontDisableSmall")
    noteText:SetPoint("TOPLEFT", 8, -46)
    noteText:SetWidth(UI.MINI_W - 16)
    noteText:SetWordWrap(false)
    m.noteText = noteText

    local function stepBy(delta)
        local TB = WT.TomTomBridge
        local _, i, n = TB.GetActiveStep()
        if not i then return false end
        if delta == 1 and i == n and WT.RouteChain.IsActive() then
            return WT.RouteChain.Next(true)
        end
        local j = i + delta
        if j < 1 or j > n then return false end
        return TB.SetSingleStep(j)
    end
    UI.MiniStep = stepBy
    local defs = {
        { "prevBtn", "MINI_PREV", 28, function() stepBy(-1) end },
        { "arrowBtn", "MINI_ARROW", 70, function() stepBy(0) end },
        { "nextBtn", "MINI_NEXT", 28, function() stepBy(1) end },
        { "entranceBtn", "MINI_ENTRANCE", 66, function() UI.DoMarkEntrance() end },
        { "hereBtn", "MINI_HERE", 66, function() UI.DoMarkExact() end },
    }
    local x = 6
    for i = 1, #defs do
        local d = defs[i]
        local b = Button(m, loc[d[2]], d[3], 20)
        b:SetPoint("BOTTOMLEFT", m, "BOTTOMLEFT", x, 6)
        b:SetScript("OnClick", d[4])
        m[d[1]] = b
        x = x + d[3] + 4
    end
    m:Hide()
    UI.mini = m
    return m
end

--- Refresh the Mini-Tracker lines from the active TomTom route step.
function UI.UpdateMini()
    local m = UI.mini
    if not m then return end
    local loc = L()
    local TB = WT.TomTomBridge
    local s, i, n = TB.GetActiveStep()
    local r = TB.currentRoute
    local task, taskCount, taskTitle = WT.RouteChain.GetProgress()
    local title = (r and r.title) or taskTitle or "WhereTo"
    if task then title = string.format("[%d/%d] %s", task, taskCount, title) end
    m.title:SetText(WT.ICON .. " |cFF00FFAA" .. tostring(title) .. "|r")
    m.nextBtn:SetText((task and s and i == n) and MINI_CHAIN_NEXT or loc.MINI_NEXT)
    if s then
        m.stepText:SetText(string.format(loc.MINI_STEP_FMT, i, n, tostring(s.title), f1(s.x), f1(s.y)))
        local extra = tostring(s.zoneName or "")
        if s.note and s.note ~= "" then extra = extra .. " — " .. tostring(s.note) end
        m.noteText:SetText(extra)
    else
        m.stepText:SetText(loc.MINI_NO_ROUTE)
        m.noteText:SetText("")
    end
end

--- [Мини] (true) / [Окно] (false).
function UI.SetMiniMode(on)
    if on then
        UI.CreateMini()
        DB().miniMode = true
        if UI.frame and UI.frame:IsShown() then UI.frame:Hide() end
        UI.RefreshMiniLabels()
        UI.mini:Show()
        return true
    end
    DB().miniMode = false
    if UI.mini then UI.mini:Hide() end
    UI.Show()
    return false
end

--- [X] on the Mini-Tracker.
function UI.HideMini()
    DB().miniMode = false
    if UI.mini then UI.mini:Hide() end
end

local function updateMinimapRoute(route)
    WT.MeshBridge.RequestForRoute(route, function(data) WT.MinimapLine.SetRouteData(data) end)
end

WT.TomTomBridge.AddListener(updateMinimapRoute)
WT.TomTomBridge.AddArriveListener(WT.RouteChain.OnRouteArrived)
WT.TomTomBridge.AddListener(function()
    if UI.frame and UI.frame:IsShown() and UI.lastResult and UI.lastResult.ok then UI.Render(UI.lastResult) end
    UI.UpdateMini()
end)

--------------------------------------------------------------------------------
-- Floating HUD button (zero micro-drag click loss, zero Midnight UI taint)
--------------------------------------------------------------------------------

function UI.CreateFloatingButton()
    if UI.floatBtn then return UI.floatBtn end
    local db = DB()
    local loc = L()
    local btn = CreateFrame("Button", "WhereToFloatingButton", UIParent)
    btn:SetSize(UI.FLOAT_W, UI.FLOAT_H) -- compact 68x20 pill (old 156x28: 3.2x larger area)
    btn:SetScale(UI.ValidScale(db.buttonScale))
    local pos = db.buttonPos
    if type(pos) == "table" and pos.point and pos.x and pos.y then
        btn:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)
    else
        btn:SetPoint("TOP", UIParent, "TOP", 0, -40)
    end
    btn:SetFrameStrata("MEDIUM")
    btn:SetClampedToScreen(true)
    btn:SetMovable(true)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    Bg(btn, 0.0, 0.85, 0.7, 0.95)
    local inner = btn:CreateTexture(nil, "BORDER")
    inner:SetPoint("TOPLEFT", 2, -2)
    inner:SetPoint("BOTTOMRIGHT", -2, 2)
    inner:SetColorTexture(0.03, 0.12, 0.14, 0.95)
    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER")
    label:SetText(WT.ICON .. " " .. loc.FLOAT_LABEL)
    UI.floatLabel = label
    local function saveFloatPos(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint(1)
        DB().buttonPos = { point = point, relPoint = relPoint, x = x, y = y }
    end
    btn:SetScript("OnMouseDown", function(self, button)
        if button == "LeftButton" and type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
            self._dragging = true
            self:StartMoving()
        end
    end)
    btn:SetScript("OnMouseUp", function(self)
        if self._dragging then
            self._dragging = false
            self._justDragged = true
            saveFloatPos(self)
        end
    end)
    btn:SetScript("OnDragStop", saveFloatPos)
    btn:SetScript("OnClick", function(self, mouse)
        if self._justDragged then
            self._justDragged = false
            return
        end
        if mouse == "RightButton" then
            if UI.frame and UI.frame:IsShown() and UI.tab == "places" then
                UI.frame:Hide()
            else
                UI.Show("places")
            end
        else
            UI.Toggle(true)
        end
    end)
    btn:SetScript("OnEnter", function(self)
        if GameTooltip then
            local tl = L()
            local pr = WT.CheckPrerequisites()
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine(string.format(tl.TT_TITLE_FMT, WT.VERSION), 0, 1, 0.7)
            GameTooltip:AddLine(tl.TT_CLICKS, 1, 1, 1)
            GameTooltip:AddLine(tl.TT_DRAG, 0.7, 0.9, 1)
            GameTooltip:AddLine(tl.TT_SLASH, 0.8, 0.8, 0.8)
            GameTooltip:AddLine(pr.badge, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    if db.hideButton then btn:Hide() end
    UI.floatBtn = btn
    return btn
end

UI.BUTTON_SCALES = { [75] = 0.75, [100] = 1.0, [125] = 1.25 }

function UI.ValidScale(v)
    v = tonumber(v)
    if v == 0.75 or v == 1.25 then return v end
    return 1.0
end

--- `/kuda scale 75|100|125`
function UI.SetButtonScale(pct)
    local sc = UI.BUTTON_SCALES[tonumber(pct) or -1]
    if not sc then
        WT.Print(L().SCALE_USAGE)
        return false
    end
    DB().buttonScale = sc
    local btn = UI.CreateFloatingButton()
    btn:SetScale(sc)
    WT.Print(string.format(L().SCALE_SET_FMT, tonumber(pct)))
    return true
end

function WT.ToggleFloatingButton(forceShow)
    local btn = UI.CreateFloatingButton()
    local show = forceShow
    if show == nil then show = not btn:IsShown() end
    DB().hideButton = not show
    if show then btn:Show() else btn:Hide() end
end

function WT.Toggle() UI.Toggle(true) end
function WT.ClearArrow() UI.ClearArrow() end

function WT.PrintPrerequisites()
    local pr = WT.CheckPrerequisites()
    for i = 1, #pr.lines do
        WT.Print(pr.lines[i])
    end
    return pr
end

function WhereTo_OnAddonCompartmentClick(_, mouseButton)
    if mouseButton == "RightButton" then WT.ToggleFloatingButton() else UI.Toggle(true) end
end

--------------------------------------------------------------------------------
-- Slash commands: /kuda, /куда, /wt, /whereto, /wtway, /kudaway
--------------------------------------------------------------------------------

local function printResult(res)
    local lines = WT.Engine.FormatChat(res)
    for i = 1, #lines do WT.Print(lines[i]) end
    if res and res.ok then
        local s = WT.TomTomBridge.GetActiveStep()
        if s then
            WT.Print(string.format("%s %s: %s [%s, %s]", WT.ICON_OK, L().BTN_STEP_ARROW, tostring(s.title), f1(s.x), f1(s.y)))
        end
    end
end

local function lineCommand(option)
    local line, loc = WT.MinimapLine, L()
    if option == "" then
        line.SetEnabled(not line.IsEnabled())
    elseif option == "on" or option == "вкл" then
        line.SetEnabled(true)
    elseif option == "off" or option == "выкл" then
        line.SetEnabled(false)
    elseif option == "solid" or option == "линия" then
        line.SetStyle("line")
    elseif option == "dots" or option == "точки" then
        line.SetStyle("dots")
    else
        WT.Print(loc.LINE_USAGE)
        return false
    end
    local status = line.IsEnabled() and loc.LINE_ON or loc.LINE_OFF
    local style = line.GetStyle() == "dots" and loc.LINE_DOTS or loc.LINE_SOLID
    local provider = WT.MeshBridge.GetProviderName()
    WT.Print(string.format(loc.LINE_STATUS_FMT, status, style, tostring(provider)))
    return true
end

function WT.Slash(msg)
    local loc = L()
    local trimmed = tostring(msg or ""):match("^%s*(.-)%s*$")
    local low = WT.TextSearch.Lower(trimmed)
    local command, option = low:match("^(%S+)%s*(.*)$")
    local chain = WT.RouteChain
    if trimmed == "" then
        UI.Toggle(true)
    elseif low == "hide" or low == "скрыть" then
        WT.ToggleFloatingButton(false)
        WT.Print(loc.BTN_HIDDEN_MSG)
    elseif low == "show" or low == "показать" then
        WT.ToggleFloatingButton(true)
        UI.Show()
    elseif low == "reset" then
        DB().buttonPos = nil
        DB().hideButton = false
        DB().windowSize = nil
        DB().windowPos = nil
        DB().windowSizeVersion = 3
        if UI.frame then
            UI.Relayout(DEFAULT_W, DEFAULT_H)
            UI.frame:ClearAllPoints()
            UI.frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
        end
        local b = UI.CreateFloatingButton()
        b:ClearAllPoints()
        b:SetPoint("TOP", UIParent, "TOP", 0, -40)
        b:Show()
        WT.Print(loc.BTN_RESET_MSG)
    elseif low == "clear" or low == "сброс" then
        UI.ClearArrow()
    elseif low == "check" or low == "status" or low == "prereq" or low == "проверка" or low == "статус" then
        return WT.PrintPrerequisites()
    elseif low == "help" or low == "помощь" or low == "?" then
        WT.Print(loc.HELP_LINE1)
        WT.Print(loc.HELP_LINE2)
        WT.Print(loc.HELP_LINE3)
        WT.Print(loc.HELP_LINE4)
        WT.Print(loc.HELP_LINE5)
        WT.Print(loc.HELP_LINE6)
        WT.Print(WT.QuestScout.T[(WT.isRU ~= false) and "ru" or "en"].HELP)
    elseif command == "line" or command == "линия" then
        return lineCommand(option)
    elseif low == "квест" or low == "quest" or low == "кв" or low == "q" then
        return WT.QuestScout.ShowForTarget()
    elseif command == "анализ" or command == "analyze" or command == "scan" or command == "разведка" then
        return WT.QuestScout.ShowAnalyze(tonumber(option))
    elseif low == "next" or low == "далее" then
        return chain.Next(true)
    elseif low == "prev" or low == "назад" then
        return chain.Prev()
    elseif low == "list" or low == "очередь" then
        local lines = chain.StatusLines()
        for i = 1, #lines do WT.Print(lines[i]) end
        return lines
    elseif command == "plan" or command == "chain" or command == "план" or command == "очередь" then
        return chain.StartChain(trimmed)
    elseif low == "mini" or low == "мини" then
        return UI.SetMiniMode(not (UI.mini and UI.mini:IsShown()))
    elseif low == "export" or low == "экспорт" then
        return UI.ShowExportDialog()
    elseif low == "import" or low == "импорт" then
        WT.Print(loc.IMPORT_USAGE)
    elseif string.match(low, "^import%s") or string.match(low, "^импорт%s") then
        local prefix = string.match(low, "^(import%s+)") or string.match(low, "^(импорт%s+)")
        local n, bad = WT.Engine.ImportUserOverrides(string.sub(trimmed, #prefix + 1))
        WT.Print(string.format(loc.IMPORT_OK_FMT, n, bad))
        local res = UI.lastResult
        local cur = WT.TomTomBridge.currentRoute
        if n > 0 and res and res.ok and cur and cur.steps == res.steps then
            WT.Engine.RecomputeResult(res)
            afterRefine(res)
        end
        return n
    elseif low == "scale" or low == "масштаб" or string.match(low, "^scale%s") or string.match(low, "^масштаб%s") then
        return UI.SetButtonScale(string.match(low, "(%d+)"))
    else
        if chain.ParseChain(trimmed) then return chain.StartChain(trimmed) end
        chain.Clear()
        local res = WT.Engine.Query(trimmed)
        printResult(res)
        after(res)
        return res
    end
end

SLASH_WHERETO1 = "/kuda"
SLASH_WHERETO2 = "/куда"
SLASH_WHERETO3 = "/wt"
SLASH_WHERETO4 = "/whereto"
if type(SlashCmdList) == "table" then
    SlashCmdList["WHERETO"] = function(msg) WT.Slash(msg) end
end

SLASH_WHERETOWAY1 = "/wtway"
SLASH_WHERETOWAY2 = "/kudaway"
if type(SlashCmdList) == "table" then
    SlashCmdList["WHERETOWAY"] = function(msg)
        local res = WT.Engine.ImportWay(msg)
        printResult(res)
        after(res)
    end
end

--------------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------------

local wasInInstance = false
function WT.OnZoneEvent()
    local pos = WT.Engine.GetPlayerPos()
    local nowInInstance = (pos and pos.inInstance) and true or false
    local mapID = WT.Engine.GetPlayerMapID()
    local advanced = false
    if mapID then advanced = WT.TomTomBridge.OnZoneChanged(mapID) end
    if not advanced and pos and pos.mapID ~= mapID then advanced = WT.TomTomBridge.OnZoneChanged(pos.mapID) end
    if not advanced and wasInInstance and not nowInInstance and WT.TomTomBridge.currentRoute then
        WT.TomTomBridge.SetSingleStep(WT.TomTomBridge.currentRoute.activeIndex)
    end
    wasInInstance = nowInInstance
    UI.UpdateCoords()
    return advanced
end

local loader = CreateFrame("Frame")
WT.eventFrame = loader
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:RegisterEvent("ZONE_CHANGED_NEW_AREA")
loader:RegisterEvent("ZONE_CHANGED")
loader:RegisterEvent("ZONE_CHANGED_INDOORS")
loader:RegisterEvent("QUEST_LOG_UPDATE")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
local questThrottle = 0
loader:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local db = DB()
        WT.MinimapLine.Init()
        if WT.QuestScout and WT.QuestScout.Init then WT.QuestScout.Init() end
        UI.CreateFloatingButton()
        if db.miniMode then UI.SetMiniMode(true) end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.5, function() WT.ServiceFinder.StartWarmer() end)
            C_Timer.After(1.5, function()
                local pos = WT.Engine.GetPlayerPos()
                if WT.TomTomBridge.RestoreSaved(pos and pos.mapID) then
                    local s, i, n = WT.TomTomBridge.GetActiveStep()
                    if s then WT.Print(string.format(L().RESUME_ROUTE_FMT, i, n, tostring(s.title), f1(s.x), f1(s.y))) end
                end
            end)
        else
            WT.ServiceFinder.StartWarmer()
        end
        local pr = WT.CheckPrerequisites()
        WT.Print(string.format(L().READY_LOGIN_FMT, WT.VERSION) .. "  [" .. pr.badge .. "]")
        if not pr.allOptimal and not db.prereqHintShown then
            db.prereqHintShown = true
            WT.PrintPrerequisites()
        end
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
        if event == "PLAYER_ENTERING_WORLD" then WT.MinimapLine.Init() end
        local advanced = WT.OnZoneEvent()
        if event == "PLAYER_ENTERING_WORLD" and not advanced and WT.TomTomBridge.currentRoute then
            updateMinimapRoute(WT.TomTomBridge.currentRoute)
        end
        if (event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA") and C_Timer and C_Timer.After then
            C_Timer.After(0.5, WT.OnZoneEvent)
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        WT.MeshBridge.RetryDeferredRoute()
    elseif event == "QUEST_LOG_UPDATE" then
        local now = (GetTime and GetTime()) or 0
        if now - questThrottle > 1 and UI.frame and UI.frame:IsShown() and UI.tab == "quests" then
            questThrottle = now
            UI.RefreshList()
        end
    end
end)
