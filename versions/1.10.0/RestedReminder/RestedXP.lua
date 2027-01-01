-- Rested Reminder: RestedXP guides -> Polestar
-- RestedXP decides the step and where to go; each time its arrow moves to a new spot, that
-- spot goes to Polestar, so Polestar's arrow, route lines, ground trail, flight paths and
-- boats take you there. RestedXP's own guide window, step list and checkoffs keep working.
--
-- How: post-hooks on RestedXP's UpdateMap, UpdateGotoSteps and UpdateArrowData (the same
-- places WaypointUI hooks), reading the spot off RestedXP's arrow (RXPG_ARROW.element).
-- Nothing of RestedXP is changed and no guide text is copied: only the live step's spot and
-- its title. Polestar is reached only through Polestar.Nav.API (version 1).
local ADDON, ns = ...

local OWNER = "RestedReminder:RestedXP"
local RECHECK = 2           -- seconds: a backstop in case a hook is missed

local RXP
local sent                  -- { step, map, x, y } last handed to Polestar
local queued = false

local function Print(msg) print("|cff66ccffRested Reminder|r: " .. msg) end

local function On()
    return not (RestedReminderDB and RestedReminderDB.rxp == false)
end

local function Nav()
    local P = _G.Polestar
    local api = type(P) == "table" and type(P.Nav) == "table" and P.Nav.API
    if type(api) == "table" and api.version == 1 and type(api.Navigate) == "function" then
        return api
    end
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function Clean(text)
    if type(text) ~= "string" or Secret(text) then return nil end
    text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|cRXP_[A-Z]+_", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("::%d+", ""):gsub("%s+", " ")
    text = strtrim(text)
    if text == "" then return nil end
    if #text > 70 then text = text:sub(1, 67) .. "..." end
    return text
end

-- A short label for Polestar's arrow: the step's title, else the first line of its text.
local function Title(step, element)
    if type(step.title) == "string" and step.title ~= "" then return Clean(step.title) end
    local function lineOf(e)
        local t = e.frame and e.frame.text and e.frame.text.GetText and e.frame.text:GetText()
        if not t or t == "" or t == " " then t = e.text or e.tooltipText or e.rawtext end
        if t and RXP.ReplaceNpcIds then
            local ok, r = pcall(RXP.ReplaceNpcIds, RXP.locale and RXP.locale.Get and RXP.locale.Get(t) or t, e)
            if ok then t = r end
        end
        return Clean(t)
    end
    local own = element and lineOf(element)
    if own then return own end
    for _, e in ipairs(step.elements or {}) do
        local t = lineOf(e)
        if t then return t end
    end
    return "RestedXP step"
end

-- The spot RestedXP's arrow points at now: step, map, x, y (0-1), or nil.
local function Current()
    local af = RXP and RXP.arrowFrame
    local el = af and af.element
    if type(el) ~= "table" then return nil end
    if el.hidden or el.skip then return nil end
    local step = el.step
    if type(step) ~= "table" or not step.active then return nil end
    if el.parent and (el.parent.completed or el.parent.skip) then return nil end
    local map, x, y = el.zone, el.x, el.y
    if Secret(map) or Secret(x) or Secret(y) then return nil end
    map, x, y = tonumber(map), tonumber(x), tonumber(y)
    if not (map and x and y) then return nil end
    if x > 1 or y > 1 then x, y = x / 100, y / 100 end
    if x < 0 or x > 1 or y < 0 or y > 1 then return nil end
    return step, map, x, y, el
end

local function Release()
    if not sent then return end
    sent = nil
    local nav = Nav()
    if nav and nav.Cancel then pcall(nav.Cancel, OWNER) end
end

local function Refresh()
    queued = false
    if not (On() and RXP) then Release() return end
    if UnitIsDeadOrGhost("player") then return end -- RestedXP points at your corpse or a spirit healer: leave Polestar alone
    local nav = Nav()
    if not nav then return end
    local step, map, x, y, el = Current()
    if not step then
        Release()
        return
    end
    if sent and sent.step == step and sent.map == map
        and math.abs(sent.x - x) < 0.0005 and math.abs(sent.y - y) < 0.0005 then
        return
    end
    local ok, done = pcall(nav.Navigate, OWNER, map, x, y, Title(step, el))
    if ok and done then
        sent = { step = step, map = map, x = x, y = y }
    end
end

local function Queue()
    if queued then return end
    queued = true
    C_Timer.After(0.1, Refresh)
end

local function Hook()
    if RXP then return true end
    local AA = LibStub and LibStub("AceAddon-3.0", true)
    local a = AA and AA:GetAddon("RXPGuides", true)
    if not (a and a.arrowFrame) then return false end
    RXP = a
    for _, fn in ipairs({ "UpdateMap", "UpdateGotoSteps", "UpdateArrowData" }) do
        if type(RXP[fn]) == "function" then hooksecurefunc(RXP, fn, Queue) end
    end
    RXP.arrowFrame:HookScript("OnShow", Queue)
    C_Timer.NewTicker(RECHECK, Refresh)
    Queue()
    return true
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_UNGHOST")
f:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_UNGHOST" then
        sent = nil
        Queue()
        return
    end
    if event == "ADDON_LOADED" and name ~= "RXPGuides" then return end
    if Hook() then self:UnregisterEvent("ADDON_LOADED") end
end)

function ns.ToggleRXP(arg)
    RestedReminderDB = RestedReminderDB or {}
    if arg == "on" then RestedReminderDB.rxp = true
    elseif arg == "off" then RestedReminderDB.rxp = false
    elseif arg == "now" then
        sent = nil
        Queue()
        Print("Sent RestedXP's current step to Polestar again.")
        return
    else RestedReminderDB.rxp = not On() end
    Print("RestedXP steps to Polestar " .. (On() and "on" or "off")
        .. (RXP and "" or " (RestedXP isn't loaded)"))
    if On() then sent = nil; Queue() else Release() end
end
