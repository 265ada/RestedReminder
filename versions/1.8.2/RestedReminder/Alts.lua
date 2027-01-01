-- Rested Reminder: alt tracker
-- Saves each character's rested XP when you log in, gain XP, level, enter/leave an inn
-- and log out. Then estimates how much rested every alt has built up since, using the
-- game's rested rules:
--   * resting (inn or city): 5% of a level ("1 bubble") every 8 hours
--   * logged out anywhere else: a quarter of that
--   * capped at 150% of a level (30 bubbles)
-- Shown in a window (/rr alts) and under Options > AddOns > Rested Reminder.
local ADDON, ns = ...

local BUBBLE = 0.05                  -- one bubble = 5% of a level
local SECS_PER_BUBBLE = 8 * 3600     -- while resting
local OUTSIDE_RATE = 0.25            -- logged out outside a rested area
local CAP = 1.5                      -- 150% of a level

local function Print(msg) print("|cff66ccffRested Reminder|r: " .. msg) end

local function safe(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
end

local function Chars()
    RestedReminderDB = RestedReminderDB or {}
    RestedReminderDB.chars = RestedReminderDB.chars or {}
    return RestedReminderDB.chars
end

local function AtMaxLevel()
    if IsPlayerAtEffectiveMaxLevel then return IsPlayerAtEffectiveMaxLevel() end
    return UnitLevel("player") >= (GetMaxPlayerLevel and GetMaxPlayerLevel() or 60)
end

---------------------------------------------------------------------------
-- Snapshot the current character
---------------------------------------------------------------------------
local function Snapshot()
    local xpMax = safe(UnitXPMax("player"))
    if not xpMax or xpMax <= 0 then return end
    local _, class = UnitClass("player")
    Chars()[CharKey()] = {
        name = UnitName("player"),
        realm = GetRealmName(),
        class = class,
        level = UnitLevel("player"),
        xp = safe(UnitXP("player")) or 0,
        xpMax = xpMax,
        rested = safe(GetXPExhaustion()) or 0,
        resting = IsResting() and true or false,
        maxLevel = AtMaxLevel(),
        t = GetServerTime(),
    }
end

---------------------------------------------------------------------------
-- Estimate rested now
---------------------------------------------------------------------------
-- returns restedPctOfLevel (0..150), secondsUntilFull (or 0), isLive
local function Estimate(key, c)
    if key == CharKey() then
        -- Logged in character: the game's live number, no estimating
        local xpMax = safe(UnitXPMax("player")) or c.xpMax
        local rested = safe(GetXPExhaustion()) or 0
        local pct = rested / xpMax * 100
        local perSec = BUBBLE * 100 / SECS_PER_BUBBLE * (IsResting() and 1 or 0)
        local left = (CAP * 100 - pct)
        return math.min(pct, CAP * 100), (perSec > 0 and left > 0) and left / perSec or nil, true
    end

    local elapsed = math.max(0, GetServerTime() - (c.t or GetServerTime()))
    local rate = BUBBLE / SECS_PER_BUBBLE * (c.resting and 1 or OUTSIDE_RATE) -- fraction of level per sec
    local pct = (c.rested / c.xpMax + rate * elapsed) * 100
    pct = math.min(pct, CAP * 100)
    local left = CAP * 100 - pct
    local untilFull = left > 0 and (left / 100) / rate or 0
    return pct, untilFull, false
end

local function FmtTime(sec)
    sec = math.floor(sec + 0.5)
    local d, h, m = math.floor(sec / 86400), math.floor(sec / 3600) % 24, math.floor(sec / 60) % 60
    if d > 0 then return ("%dd %dh"):format(d, h) end
    if h > 0 then return ("%dh %02dm"):format(h, m) end
    return ("%dm"):format(m)
end

---------------------------------------------------------------------------
-- List widget (used by both the window and the Options panel)
---------------------------------------------------------------------------
local ROW_H = 22

local function CreateAltList(parent, width)
    local list = { rows = {}, parent = parent, width = width }

    local function Row(i)
        local r = list.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, parent)
        r:SetSize(width, ROW_H)
        r:SetPoint("TOPLEFT", list.anchor, "BOTTOMLEFT", 0, -(i - 1) * ROW_H - 4)
        r:RegisterForClicks("RightButtonUp")

        r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        r.name:SetPoint("LEFT", 4, 0)
        r.name:SetWidth(130)
        r.name:SetJustifyH("LEFT")

        r.level = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.level:SetPoint("LEFT", 136, 0)
        r.level:SetWidth(30)

        r.bar = CreateFrame("StatusBar", nil, r)
        r.bar:SetPoint("LEFT", 170, 0)
        r.bar:SetSize(150, 12)
        r.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        r.bar:SetStatusBarColor(0.25, 0.5, 1)
        r.bar:SetMinMaxValues(0, CAP * 100)
        r.bar.bg = r.bar:CreateTexture(nil, "BACKGROUND")
        r.bar.bg:SetAllPoints()
        r.bar.bg:SetColorTexture(0, 0, 0, 0.5)
        r.bar.text = r.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.bar.text:SetPoint("CENTER")

        r.status = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        r.status:SetPoint("LEFT", r.bar, "RIGHT", 8, 0)
        r.status:SetJustifyH("LEFT")

        r:SetScript("OnEnter", function(self)
            if not self.key then return end
            local c = Chars()[self.key]
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(self.key)
            if c.maxLevel then
                GameTooltip:AddLine("Max level, no rested XP", 1, 1, 1)
            else
                local pct = Estimate(self.key, c)
                GameTooltip:AddDoubleLine("Rested", ("%d%% of a level (%d bubbles)"):format(pct, pct / 5), 1, 1, 1, 0.4, 0.7, 1)
                GameTooltip:AddDoubleLine("About", ("%s XP"):format(BreakUpLargeNumbers(math.floor(pct / 100 * c.xpMax))), 1, 1, 1, 1, 1, 1)
                GameTooltip:AddDoubleLine("Logged out", c.resting and "in an inn or city" or "out in the world", 1, 1, 1, 1, 1, 1)
            end
            GameTooltip:AddDoubleLine("Last seen", self.live and "now" or (FmtTime(GetServerTime() - c.t) .. " ago"), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Shift + right click to remove", 0.6, 0.6, 0.6)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        r:SetScript("OnClick", function(self, button)
            if button == "RightButton" and IsShiftKeyDown() and self.key and not self.live then
                Chars()[self.key] = nil
                Print(self.key .. " removed from the list.")
                list:Refresh()
            end
        end)

        list.rows[i] = r
        return r
    end

    function list:Refresh()
        if UnitName("player") then Snapshot() end
        local keys = {}
        for k in pairs(Chars()) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b)
            local ca, cb = Chars()[a], Chars()[b]
            if ca.level ~= cb.level then return ca.level > cb.level end
            return a < b
        end)

        for i, key in ipairs(keys) do
            local c = Chars()[key]
            local r = Row(i)
            r.key = key
            local color = RAID_CLASS_COLORS[c.class]
            r.name:SetText(color and color:WrapTextInColorCode(c.name) or c.name)
            r.level:SetText(c.level)

            if c.maxLevel then
                r.live = key == CharKey()
                r.bar:Hide()
                r.status:SetText("|cff888888max level|r")
                r.status:ClearAllPoints()
                r.status:SetPoint("LEFT", 170, 0)
            else
                local pct, untilFull, live = Estimate(key, c)
                r.live = live
                r.bar:Show()
                r.bar:SetValue(pct)
                r.bar:SetStatusBarColor(pct >= CAP * 100 and 0.3 or 0.25, pct >= CAP * 100 and 0.8 or 0.5, pct >= CAP * 100 and 0.3 or 1)
                r.bar.text:SetText(("%d%%  (%d bubbles)"):format(pct, pct / 5))
                r.status:ClearAllPoints()
                r.status:SetPoint("LEFT", r.bar, "RIGHT", 8, 0)
                local where = c.resting and "inn" or "|cffff8040outside|r"
                if live then where = IsResting() and "inn" or "|cffff8040outside|r" end
                if pct >= CAP * 100 then
                    r.status:SetText("|cff40ff40full|r  " .. where)
                elseif untilFull then
                    r.status:SetText(("full in %s  %s"):format(FmtTime(untilFull), where))
                else
                    r.status:SetText(where)
                end
            end
            r:Show()
        end
        for i = #keys + 1, #list.rows do list.rows[i]:Hide() end
        list.count = #keys
        if #keys == 0 then list.empty:Show() else list.empty:Hide() end
    end

    list.anchor = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    list.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    list.empty:SetPoint("TOPLEFT", list.anchor, "BOTTOMLEFT", 4, -8)
    list.empty:SetText("No characters yet. Log in on each alt once and they'll show up here.")
    return list
end

---------------------------------------------------------------------------
-- Window: /rr alts
---------------------------------------------------------------------------
local WIDTH = 470
local win = CreateFrame("Frame", "RestedReminderAlts", UIParent, "BackdropTemplate")
win:SetSize(WIDTH + 24, 120)
win:SetPoint("CENTER")
win:SetFrameStrata("DIALOG")
win:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
})
win:SetMovable(true)
win:EnableMouse(true)
win:RegisterForDrag("LeftButton")
win:SetClampedToScreen(true)
win:SetScript("OnDragStart", win.StartMoving)
win:SetScript("OnDragStop", win.StopMovingOrSizing)
win:Hide()
tinsert(UISpecialFrames, "RestedReminderAlts") -- Escape closes it

local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -4, -4)

local winList = CreateAltList(win, WIDTH)
winList.anchor:SetPoint("TOPLEFT", 16, -16)
winList.anchor:SetText("Rested XP on your characters")

local function RefreshWindow()
    winList:Refresh()
    win:SetHeight(60 + math.max(1, winList.count) * ROW_H)
end

local elapsedWin = 0
win:SetScript("OnShow", RefreshWindow)
win:SetScript("OnUpdate", function(_, e)
    elapsedWin = elapsedWin + e
    if elapsedWin > 5 then elapsedWin = 0; RefreshWindow() end
end)

function ns.ToggleAlts()
    win:SetShown(not win:IsShown())
end

---------------------------------------------------------------------------
-- Options > AddOns > Rested Reminder
---------------------------------------------------------------------------
local panel = CreateFrame("Frame")
panel.name = "Rested Reminder"
local panelList = CreateAltList(panel, WIDTH)
panelList.anchor:SetPoint("TOPLEFT", 16, -16)
panelList.anchor:SetText("Rested XP on your characters")

local help = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
help:SetPoint("BOTTOMLEFT", 16, 16)
help:SetJustifyH("LEFT")
help:SetText("Estimates update from each character's last login. Bubbles: 5% of a level each, 30 max.\n"
    .. "Resting in an inn or city earns 1 bubble every 8 hours, outside earns a quarter of that.\n"
    .. "/rr alts opens this list in its own window.")

panel:SetScript("OnShow", function() panelList:Refresh() end)

local settingsCategory
if Settings and Settings.RegisterCanvasLayoutCategory then
    settingsCategory = Settings.RegisterCanvasLayoutCategory(panel, "Rested Reminder")
    Settings.RegisterAddOnCategory(settingsCategory)
elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
end

---------------------------------------------------------------------------
-- Keep the current character's snapshot fresh
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP",
                     "UPDATE_EXHAUSTION", "PLAYER_UPDATE_RESTING", "PLAYER_LOGOUT" }) do
    ev:RegisterEvent(e)
end
ev:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LEVEL_UP" then
        C_Timer.After(1, Snapshot) -- XP max updates a moment after the level up
    else
        Snapshot()
    end
end)

---------------------------------------------------------------------------
-- Info bar data text (LibDataBroker): shows in DaylightUI's info panel or any
-- broker display, with a per character tooltip like the gold one.
---------------------------------------------------------------------------
local function SortedKeys()
    local keys = {}
    for k in pairs(Chars()) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b)
        local ca, cb = Chars()[a], Chars()[b]
        if ca.level ~= cb.level then return ca.level > cb.level end
        return a < b
    end)
    return keys
end

local function ShortLine(key, c)
    if c.maxLevel then return "|cff888888max level|r" end
    local pct, untilFull = Estimate(key, c)
    local col = pct >= CAP * 100 and "|cff40ff40" or "|cff66b3ff"
    local s = ("%s%d%%|r  %d bubbles"):format(col, pct, pct / 5)
    if pct >= CAP * 100 then
        s = s .. "  |cff40ff40full|r"
    elseif untilFull then
        s = s .. ("  |cffaaaaaa(full in %s)|r"):format(FmtTime(untilFull))
    end
    return s
end

local function BarText()
    if AtMaxLevel() then return "Rested: max" end
    local xpMax = safe(UnitXPMax("player"))
    if not xpMax or xpMax <= 0 then return "Rested" end
    local pct = (safe(GetXPExhaustion()) or 0) / xpMax * 100
    return ("Rested %d%%"):format(math.min(pct, CAP * 100))
end

local LDB = LibStub and LibStub:GetLibrary("LibDataBroker-1.1", true)
local broker
if LDB then
    broker = LDB:NewDataObject("Rested Reminder", {
        type = "data source",
        label = "Rested",
        text = "Rested",
        icon = "Interface\\Icons\\Spell_Nature_Sleep",
        OnClick = function(_, button)
            if button == "RightButton" then
                if settingsCategory and Settings.OpenToCategory then
                    Settings.OpenToCategory(settingsCategory:GetID())
                end
            else
                ns.ToggleAlts()
            end
        end,
        OnTooltipShow = function(tt)
            Snapshot()
            local me = CharKey()
            local myRealm = GetRealmName()
            local c = Chars()[me]
            if c then
                tt:AddDoubleLine("This character", ShortLine(me, c), 1, 0.82, 0)
            end
            tt:AddLine(" ")
            tt:AddLine("Characters on this realm", 1, 0.82, 0)
            local others = 0
            for _, key in ipairs(SortedKeys()) do
                local ch = Chars()[key]
                if ch.realm == myRealm then
                    local color = RAID_CLASS_COLORS[ch.class]
                    local name = ("%s |cffaaaaaa%d|r"):format(color and color:WrapTextInColorCode(ch.name) or ch.name, ch.level)
                    tt:AddDoubleLine(name, ShortLine(key, ch))
                else
                    others = others + 1
                end
            end
            if others > 0 then
                tt:AddLine(("+ %d on other realms (click to see all)"):format(others), 0.6, 0.6, 0.6)
            end
            tt:AddLine(" ")
            tt:AddLine("Click: open list", 0.6, 0.6, 0.6)
            tt:AddLine("Right-click: options", 0.6, 0.6, 0.6)
        end,
    })
end

local function UpdateBroker()
    if broker then broker.text = BarText() end
end

ev:HookScript("OnEvent", UpdateBroker)
C_Timer.NewTicker(60, UpdateBroker)
