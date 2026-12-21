-- Rested Reminder: OneMoreQuest -> Polestar
-- Two parts, both only through what OneMoreQuest and Polestar offer other addons:
--
-- 1. Polestar as OneMoreQuest's waypoint arrow. OneMoreQuest's public API (OneMoreQuestAPI,
--    version 1) takes "waypoints" integrations, the way it plugs in TomTom. Registered here,
--    its tracker menu's "Set a waypoint" and its "keep a waypoint on the focused quest"
--    setting point Polestar's arrow, route lines and ground trail.
--
-- 2. Place links in OneMoreQuest's quest pages ("Feralas 62, 51"). OneMoreQuest only turns the
--    map for those. When one is left-clicked, the same spot also goes to Polestar. The spot is
--    read from the clicked link (its quest and place) and confirmed against the API's
--    GetQuestPlaces, which gives the map ID. Nothing of OneMoreQuest's is changed.
local ADDON, ns = ...

local OWNER = "RestedReminder:OneMoreQuest"
local SAME_SPOT = 0.002 -- 0-1 map units: a link's place this close to an API place is that place

local function Print(msg) print("|cff66ccffRested Reminder|r: " .. msg) end

local function On()
    return not (RestedReminderDB and RestedReminderDB.omq == false)
end

local function PolestarNav()
    local P = _G.Polestar
    local nav = type(P) == "table" and P.Nav
    local api = type(nav) == "table" and nav.API
    if type(api) == "table" and api.version == 1 and type(api.Navigate) == "function" then
        return api
    end
end

local omq -- OneMoreQuest's interface (version 1)
local function OMQ()
    if omq then return omq end
    local root = rawget(_G, "OneMoreQuestAPI")
    if type(root) == "table" and type(root.GetInterface) == "function" then
        local ok, iface = pcall(root.GetInterface, 1, ADDON)
        if ok and type(iface) == "table" then omq = iface end
    end
    return omq
end

local function Navigate(uiMapId, x, y, title, quiet)
    local api = PolestarNav()
    if not api then return false end
    local ok, set = pcall(api.Navigate, OWNER, uiMapId, x, y, title)
    if ok and set then
        if not quiet then Print(("Polestar is guiding you to %s."):format(title)) end
        return true
    end
    return false
end

local function QuestTitle(questId)
    local api = OMQ()
    if api and type(api.GetQuest) == "function" then
        local ok, q = pcall(api.GetQuest, questId)
        if ok and type(q) == "table" and type(q.title) == "string" then return q.title end
    end
    return C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questId) or "Quest"
end

---------------------------------------------------------------------------
-- 1. Polestar as OneMoreQuest's waypoint arrow
---------------------------------------------------------------------------
local function Register()
    local api = OMQ()
    if not api or type(api.RegisterIntegration) ~= "function" then return end
    pcall(api.RegisterIntegration, {
        id = "RestedReminderPolestar",
        by = ADDON,
        addon = "Polestar",
        label = "Polestar (via Rested Reminder)",
        about = "Waypoints to quests go to Polestar's arrow, route lines and ground trail.",
        detect = function() return On() and PolestarNav() ~= nil end,
        providers = {
            waypoints = {
                menuLabel = "Polestar arrow to it",
                set = function(uiMapId, x, y, title)
                    if Navigate(uiMapId, x, y, title or "Quest", true) then return OWNER end
                    return false
                end,
                clear = function()
                    local nav = PolestarNav()
                    if nav and type(nav.Cancel) == "function" then pcall(nav.Cancel, OWNER) end
                end,
            },
        },
    })
end

---------------------------------------------------------------------------
-- 2. Place links in the quest pages
---------------------------------------------------------------------------
-- A clicked frame that's one of OneMoreQuest's place links: a pooled button whose data is
-- { questId = number, place = { x, y (0-100), zoneId, ... } } and that runs a click handler.
local function LinkData(frame)
    if type(frame) ~= "table" or type(frame.handleClick) ~= "function" then return end
    local d = frame.data
    if type(d) ~= "table" or type(d.questId) ~= "number" then return end
    local p = d.place
    if type(p) ~= "table" or type(p.x) ~= "number" or type(p.y) ~= "number" or p.x < 0 then return end
    return d.questId, p
end

local function MapFor(questId, place)
    local x, y = place.x / 100, place.y / 100
    local api = OMQ()
    if api and type(api.GetQuestPlaces) == "function" then
        local ok, places = pcall(api.GetQuestPlaces, questId)
        if ok and type(places) == "table" then
            for _, p in ipairs(places) do
                if type(p) == "table" and p.uiMapId and math.abs((p.x or -1) - x) <= SAME_SPOT
                    and math.abs((p.y or -1) - y) <= SAME_SPOT then
                    return p.uiMapId, x, y
                end
            end
        end
    end
    -- Not one of the quest's marked places (a vendor for an item, a spot seen before): OneMoreQuest
    -- has just turned the world map to that place's zone, so its map is the place's map.
    local samemap = place.mapZoneId == nil or place.mapZoneId == place.zoneId
    if samemap and WorldMapFrame and WorldMapFrame:IsShown() then
        local m = WorldMapFrame:GetMapID()
        if m then return m, x, y end
    end
end

local function OnLinkClick(frame)
    if not On() or not PolestarNav() then return end
    local questId, place = LinkData(frame)
    if not questId then return end
    -- Next frame, after OneMoreQuest has turned the map
    C_Timer.After(0, function()
        local map, x, y = MapFor(questId, place)
        if map then Navigate(map, x, y, QuestTitle(questId)) end
    end)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("GLOBAL_MOUSE_UP")
ev:SetScript("OnEvent", function(_, event, button)
    if event == "PLAYER_LOGIN" then
        Register()
        return
    end
    if button ~= "LeftButton" or not OMQ() then return end
    local foci = GetMouseFoci and GetMouseFoci()
    local frame = (type(foci) == "table" and foci[1]) or (GetMouseFocus and GetMouseFocus())
    OnLinkClick(frame)
end)

function ns.ToggleOMQ(arg)
    RestedReminderDB = RestedReminderDB or {}
    if arg == "on" then
        RestedReminderDB.omq = true
    elseif arg == "off" then
        RestedReminderDB.omq = false
    else
        RestedReminderDB.omq = not On()
    end
    local api = OMQ()
    if api and type(api.NotifyChanged) == "function" then pcall(api.NotifyChanged) end
    Print("OneMoreQuest places to Polestar: " .. (On() and "on" or "off"))
end
