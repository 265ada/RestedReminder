-- Rested Reminder: Glowey's Recipes -> Polestar
-- When Glowey's Recipes drops a map pin (clicking where a recipe, trainer or vendor is),
-- the same spot goes to Polestar's arrow, route lines and ground trail, like the inn
-- waypoint does. Glowey's own pin stays on the map and minimap.
--
-- How: a post-hook on the game's C_Map.SetUserWaypoint. Only pins set from inside
-- Glowey's Recipes' folder (DaylightRecipes) are passed on; yours from the world map
-- and other addons' are left alone. Nothing of Glowey's Recipes is changed or copied.
-- Polestar is reached only through its public API, Polestar.Nav.API (version 1).
local ADDON, ns = ...

local OWNER = "RestedReminder:Glowey"
local GLOWEY_FOLDER = "AddOns[/\\]DaylightRecipes[/\\]"

local guiding = false   -- Polestar is pointed at a Glowey spot of ours
local armedAt = 0       -- GetTime() when Glowey just set a pin: its chat line comes right after
local lastName          -- the place name from that chat line

local function Print(msg) print("|cff66ccffRested Reminder|r: " .. msg) end

local function On()
    return not (RestedReminderDB and RestedReminderDB.glowey == false)
end

local function PolestarNav()
    local P = _G.Polestar
    local nav = type(P) == "table" and P.Nav
    local api = type(nav) == "table" and nav.API
    if type(api) == "table" and api.version == 1 and type(api.Navigate) == "function" then
        return api
    end
end

-- Glowey says "Map pin: <name>, <zone> (x, y)." right after setting a pin. Read the name
-- from it so Polestar's arrow is labelled; without it the label is generic.
local function Sniff(text)
    if type(text) ~= "string" or GetTime() - armedAt > 1 then return end
    if issecretvalue and issecretvalue(text) then return end
    local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
    local name = plain:match("[Pp]in: (.-), [^,]+ %(%d+, %d+%)") or plain:match("[Ww]aypoint: (.-), [^,]+ %(%d+, %d+%)")
    if name and name ~= "" then lastName = name end
end

hooksecurefunc("print", function(...) Sniff(select(1, ...)) end)
if DEFAULT_CHAT_FRAME then
    hooksecurefunc(DEFAULT_CHAT_FRAME, "AddMessage", function(_, text) Sniff(text) end)
end

local function HandOff(point)
    local api = PolestarNav()
    if not api or not point then return end
    local map = point.uiMapID
    local pos = point.position
    local x, y = pos and pos.x, pos and pos.y
    if not (map and x and y) then return end

    local title = lastName or "Glowey's Recipes"
    local ok, set = pcall(api.Navigate, OWNER, map, x, y, title)
    if ok and set then
        guiding = true
        Print(("Polestar is guiding you to %s."):format(title))
    end
    lastName = nil
end

if C_Map and C_Map.SetUserWaypoint then
    hooksecurefunc(C_Map, "SetUserWaypoint", function(point)
        if not On() or not PolestarNav() then return end
        local stack = debugstack(2, 12, 0) or ""
        if not stack:find(GLOWEY_FOLDER) then return end
        armedAt = GetTime()
        lastName = nil
        -- Next frame: Glowey's chat line with the name has printed by then.
        C_Timer.After(0, function() HandOff(point) end)
    end)
end

-- Clearing the pin (Glowey's Clear Pin, or yours on the map) lets Polestar go back to
-- your guide. Cancel only takes effect while our spot is still Polestar's target.
local ev = CreateFrame("Frame")
ev:RegisterEvent("USER_WAYPOINT_UPDATED")
ev:SetScript("OnEvent", function()
    if not guiding then return end
    if C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() then return end
    guiding = false
    local api = PolestarNav()
    if api and type(api.Cancel) == "function" then pcall(api.Cancel, OWNER) end
end)

function ns.ToggleGlowey(arg)
    RestedReminderDB = RestedReminderDB or {}
    if arg == "on" then
        RestedReminderDB.glowey = true
    elseif arg == "off" then
        RestedReminderDB.glowey = false
    else
        RestedReminderDB.glowey = not On()
    end
    Print("Glowey's Recipes pins to Polestar: " .. (On() and "on" or "off"))
end
