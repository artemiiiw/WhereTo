-- WhereTo.lua — WhereTo v1.0.0 («Куда идти») — Azeroth & WoW Forever GPS Navigator
-- Main window, floating HUD button, prerequisite checker, slash commands
-- (/kuda, /куда, /wt, /whereto, /wtway, /kudaway), and automatic cross-zone arrow switching.
-- ZERO UI reloads, ZERO Blizzard UI taint (Midnight 16001 compliant).

local addonName, ns = ...
ns = ns or {}
local WT = _G.WhereTo or {}
_G.WhereTo = WT

WT.VERSION = "1.0.0"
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

local W, H = 700, 488
local LEFT_W, RIGHT_W = 236, 434
local MAX_LIST_SLOTS = 12
local MAX_VISIBLE_STEPS = 4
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
    if not UI.frame then return end
    local loc = L()
    UI.title:SetText(WT.ICON .. " |cFF00FFAA" .. loc.ADDON_TITLE .. "|r")
    UI.clearBtn:SetText(WT.ICON_CLEAR .. " " .. loc.CLEAR_BTN)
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
    if UI.floatLabel then UI.floatLabel:SetText(WT.ICON .. " " .. loc.FLOAT_LABEL) end
    UI.UpdatePrereqBadge()
    UI.UpdateContextBar()
end

function UI.Create()
    if UI.frame then return UI.frame end
    local loc = L()
    local f = CreateFrame("Frame", "WhereToNavigatorFrame", UIParent)
    UI.frame = f
    f:SetSize(W, H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
    f:SetFrameStrata("MEDIUM")
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) self:StartMoving() end)
    f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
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
    coords:SetPoint("RIGHT", f, "TOPRIGHT", -170, 0)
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

    -- Left column (Direct Button Slots)
    local left = CreateFrame("Frame", nil, f)
    left:SetSize(LEFT_W, H - 138)
    left:SetPoint("TOPLEFT", 10, -116)
    left:EnableMouse(true)
    left:EnableMouseWheel(true)
    Bg(left, 0.01, 0.03, 0.05, 0.80)
    UI.left = left
    UI.listChild = left

    local tq = Button(left, WT.ICON_QUEST .. " " .. loc.TAB_QUESTS, 114, 22)
    tq:SetPoint("TOPLEFT", 2, -2)
    tq:SetScript("OnClick", function() UI.SetTab("quests") end)
    UI.tabQuests = tq
    local tp = Button(left, WT.ICON_PLACE .. " " .. loc.TAB_PLACES, 114, 22)
    tp:SetPoint("LEFT", tq, "RIGHT", 4, 0)
    tp:SetScript("OnClick", function() UI.SetTab("places") end)
    UI.tabPlaces = tp

    UI.listRows = {}
    for slot = 1, MAX_LIST_SLOTS do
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
        UI.listRows[slot] = row
    end

    local upBtn = Button(left, loc.BTN_UP, 82, 20)
    upBtn:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 4, 4)
    upBtn:SetScript("OnClick", function()
        UI.listOffset = math.max(0, (UI.listOffset or 0) - 6)
        UI.RenderListSlots()
    end)
    UI.listUpBtn = upBtn

    local downBtn = Button(left, loc.BTN_MORE, 142, 20)
    downBtn:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -4, 4)
    downBtn:SetScript("OnClick", function()
        local total = #(UI.listItems or {})
        local maxOff = math.max(0, total - MAX_LIST_SLOTS)
        UI.listOffset = math.min(maxOff, (UI.listOffset or 0) + 6)
        UI.RenderListSlots()
    end)
    UI.listDownBtn = downBtn

    left:SetScript("OnMouseWheel", function(_, delta)
        local total = #(UI.listItems or {})
        local maxOff = math.max(0, total - MAX_LIST_SLOTS)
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
        if total <= MAX_VISIBLE_STEPS then return end
        local maxOff = math.max(0, total - MAX_VISIBLE_STEPS)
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

    local stepPrevBtn = Button(right, "▲", 24, 20)
    stepPrevBtn:SetPoint("RIGHT", allBtn, "LEFT", -2, 0)
    stepPrevBtn:SetScript("OnClick", function()
        UI.stepOffset = math.max(0, (UI.stepOffset or 0) - 1)
        if UI.lastResult then UI.Render(UI.lastResult, true) end
    end)
    stepPrevBtn:Hide()
    UI.stepPrevBtn = stepPrevBtn

    local stepNextBtn = Button(right, "▼", 24, 20)
    stepNextBtn:SetPoint("RIGHT", stepPrevBtn, "LEFT", -2, 0)
    stepNextBtn:SetScript("OnClick", function()
        local total = (UI.lastResult and UI.lastResult.steps and #UI.lastResult.steps) or 0
        UI.stepOffset = math.min(math.max(0, total - MAX_VISIBLE_STEPS), (UI.stepOffset or 0) + 1)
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

    -- Footer bar: version + clickable Prerequisite Status Badge
    local footer = CreateFrame("Button", nil, f)
    footer:SetSize(W - 24, 16)
    footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 4)
    if footer.RegisterForClicks then footer:RegisterForClicks("AnyUp") end
    local footerLeft = Text(footer, "GameFontDisableSmall")
    footerLeft:SetPoint("LEFT", 2, 0)
    footerLeft:SetText("WhereTo v" .. WT.VERSION .. "  |cFF666666(/kuda · /куда · /wt)|r")
    local prereqText = Text(footer, "GameFontHighlightSmall")
    prereqText:SetPoint("RIGHT", -2, 0)
    prereqText:SetJustifyH("RIGHT")
    UI.prereqText = prereqText
    UI.prereqBtn = footer
    footer:SetScript("OnClick", function() WT.PrintPrerequisites() end)
    UI.UpdatePrereqBadge()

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
    if UI.stepPrevBtn then UI.stepPrevBtn:Hide() end
    if UI.stepNextBtn then UI.stepNextBtn:Hide() end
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
    for slot = 1, MAX_LIST_SLOTS do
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
    local maxOff = math.max(0, #items - MAX_LIST_SLOTS)
    if (UI.listOffset or 0) > maxOff then UI.listOffset = maxOff end
    local off = UI.listOffset or 0

    for slot = 1, MAX_LIST_SLOTS do
        local row = UI.listRows[slot]
        local it = items[off + slot]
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
        if #items > MAX_LIST_SLOTS then
            UI.listUpBtn:Show()
            UI.listDownBtn:SetText(string.format(loc.BTN_MORE_FMT, math.min(#items, off + MAX_LIST_SLOTS), #items))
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
    UI.RefreshList()
end

function UI.RefreshList()
    if not UI.left then return end
    local loc = L()
    local items = {}
    local quests = WT.ServiceFinder.GetActiveQuests()
    if UI.tabQuests then UI.tabQuests:SetText(WT.ICON_QUEST .. " " .. loc.TAB_QUESTS .. " (" .. #quests .. ")") end
    if UI.tabPlaces then UI.tabPlaces:SetText(WT.ICON_PLACE .. " " .. loc.TAB_PLACES) end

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
    row:SetSize(RIGHT_W - 4, 44)
    row:EnableMouse(true)
    if row.RegisterForClicks then row:RegisterForClicks("AnyUp") end
    local bg = Bg(row, 0.05, 0.15, 0.17, 0.85)
    row.bg = bg
    local fs = Text(row, "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", 6, -4)
    fs:SetWidth(RIGHT_W - 106)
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
    UI.lastResult = res
    UI.HideSteps()
    UI.UpdatePrereqBadge()
    if not res then return end
    if not res.ok then
        UI.cardTitle:SetText(loc.NOT_FOUND)
        UI.cardSub:SetText(tostring(res.message or ""))
        UI.pill:Hide()
        UI.allBtn:Hide()
        if UI.stepPrevBtn then UI.stepPrevBtn:Hide() end
        if UI.stepNextBtn then UI.stepNextBtn:Hide() end
        return
    end
    UI.cardTitle:SetText(tostring(res.title))
    local sub = string.format("%s — [%s, %s]", tostring(res.zoneName or "?"), f1(res.x), f1(res.y))
    if res.yards then sub = sub .. " · " .. string.format(loc.YARDS_FMT, math.floor(res.yards + 0.5)) end
    if #res.steps > 1 then sub = sub .. " · " .. string.format(loc.ROUTE_STEPS_FMT, #res.steps, WT.Engine.StepsWord(#res.steps)) end
    if res.subtitleExtra then sub = sub .. " · " .. res.subtitleExtra end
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

    local totalSteps = #res.steps
    if not keepStepOffset then
        if idx and idx > MAX_VISIBLE_STEPS then
            UI.stepOffset = math.min(math.max(0, totalSteps - MAX_VISIBLE_STEPS), idx - 1)
        else
            UI.stepOffset = 0
        end
    end
    if totalSteps > MAX_VISIBLE_STEPS then
        UI.stepPrevBtn:Show()
        UI.stepNextBtn:Show()
    else
        UI.stepPrevBtn:Hide()
        UI.stepNextBtn:Hide()
    end

    local y = -76
    local startIdx = (UI.stepOffset or 0) + 1
    local stopIdx = math.min(totalSteps, startIdx + MAX_VISIBLE_STEPS - 1)
    local slot = 0
    for i = startIdx, stopIdx do
        slot = slot + 1
        local s = res.steps[i]
        local row = getStepRow(slot)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 6, y)
        local active = (idx == i)
        local num = active and string.format("|cFF33FF66%d.|r", i) or string.format("|cFFFFD100%d.|r", i)
        local line = string.format("%s %s\n|cFFAAAAAA%s [%s, %s]|r", num, tostring(s.title), tostring(s.zoneName or ""), f1(s.x), f1(s.y))
        if s.note and s.note ~= "" then line = line .. "\n|cFFCCCCCC" .. tostring(s.note) .. "|r" end
        row.text:SetText(line)
        local rawH = row.text.GetStringHeight and row.text:GetStringHeight()
        local textH = (type(rawH) == "number") and rawH or 0
        local minH = (s.note and s.note ~= "") and 50 or 38
        local hgt = math.min(68, math.max(minH, math.ceil(textH) + 10))
        row:SetHeight(hgt)
        row.bg:SetColorTexture(0.05, active and 0.30 or 0.15, active and 0.18 or 0.17, 0.88)
        row.stepIndex = i
        row.arrowBtn.stepIndex = i
        row.arrowBtn:SetText(WT.ICON_ARROW .. " " .. loc.BTN_STEP_ARROW)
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

    local alts = res.alternatives or {}
    if #alts > 0 and y > -(H - 185) then
        UI.altLabel:ClearAllPoints()
        UI.altLabel:SetPoint("TOPLEFT", UI.right, "TOPLEFT", 8, y - 2)
        UI.altLabel:Show()
        y = y - 18
        local x = 8
        for i = 1, math.min(#alts, 5) do
            local b = getAltButton(i)
            b.alt = alts[i]
            local label = tostring(alts[i].label)
            b:SetText(label)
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
    WT.TomTomBridge.ClearRoute()
    WT.Print(L().ARROW_CLEARED)
    if UI.pill then UI.pill:Hide() end
end

function UI.Show(tab)
    UI.Create()
    if tab then UI.SetTab(tab) end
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

WT.TomTomBridge.AddListener(function()
    if UI.frame and UI.frame:IsShown() and UI.lastResult and UI.lastResult.ok then UI.Render(UI.lastResult) end
end)

--------------------------------------------------------------------------------
-- Floating HUD button (zero micro-drag click loss, zero Midnight UI taint)
--------------------------------------------------------------------------------

function UI.CreateFloatingButton()
    if UI.floatBtn then return UI.floatBtn end
    local db = DB()
    local loc = L()
    local btn = CreateFrame("Button", "WhereToFloatingButton", UIParent)
    btn:SetSize(156, 28)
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
    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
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

function WT.Slash(msg)
    local loc = L()
    local trimmed = tostring(msg or ""):match("^%s*(.-)%s*$")
    local low = WT.TextSearch.Lower(trimmed)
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
    else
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
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if type(issecretvalue) == "function" and issecretvalue(mapID) then mapID = nil end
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
local questThrottle = 0
loader:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        local db = DB()
        UI.CreateFloatingButton()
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
        WT.OnZoneEvent()
        if (event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA") and C_Timer and C_Timer.After then
            C_Timer.After(0.5, WT.OnZoneEvent)
        end
    elseif event == "QUEST_LOG_UPDATE" then
        local now = (GetTime and GetTime()) or 0
        if now - questThrottle > 1 and UI.frame and UI.frame:IsShown() and UI.tab == "quests" then
            questThrottle = now
            UI.RefreshList()
        end
    end
end)
