-- Rested Reminder
-- When the logout/quit countdown starts and you're NOT in a rested area,
-- shows a reminder to log out at an inn, plus the nearest friendly inn's
-- distance and travel time (uses QuestieDB's NPC data; full Questie not needed).
local ADDON, ns = ...

local defaults = { sound = true, point = { "TOP", "TOP", 0, -120 } }
local db

local function Print(msg)
    print("|cff66ccffRested Reminder|r: " .. msg)
end

-- Midnight/Forever secret value guard
local function safe(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

---------------------------------------------------------------------------
-- Nearest inn lookup (QuestieDB; full Questie not required)
---------------------------------------------------------------------------
local BASE_RUN_SPEED = 7 -- yards per second, unbuffed on foot
local QDB_CONTRACT = 6

local lib              -- LibQuestieDB
local innIds           -- innkeeper NPC ids (cached in SavedVariables per QuestieDB version)
local scanning = false
local innCache         -- list of { name, uiMapId, x, y, continent, wx, wy }

local function GetQDB()
    if lib then return lib end
    if not GetLibQuestieDB then return nil end
    local ok, l = pcall(GetLibQuestieDB, QDB_CONTRACT, ADDON)
    if ok and l then lib = l end
    return lib
end

local function QDBVersion()
    local get = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    return get and get("QuestieDB", "Version") or "?"
end

-- areaId -> uiMapId, from QuestieDB's Forever zone support data
local areaToUiMap, dungeonAreas
local function LoadZoneTables()
    if areaToUiMap then return true end
    local zoneDB = lib.Support and lib.Support.Get and lib.Support.Get("ZoneDB")
    local priv = zoneDB and zoneDB.private
    if not priv then return false end

    local function decode(v)
        if type(v) == "table" then return v end
        if type(v) == "string" then
            local fn = loadstring(v)
            if fn then
                local ok, t = pcall(fn)
                if ok and type(t) == "table" then return t end
            end
        end
    end

    local base = decode(priv.areaIdToUiMapId) or {}
    local override = decode(priv.areaIdToUiMapIdOverride) or {}
    areaToUiMap = setmetatable({}, { __index = function(_, k)
        local v = override[k]
        if v == nil then v = base[k] end
        return v
    end })
    dungeonAreas = (type(priv.dungeons) == "table") and priv.dungeons or {}
    return true
end

-- One time scan of every NPC for the innkeeper flag, spread over frames so it doesn't hitch.
local function ScanInnkeepers()
    if innIds or scanning or not GetQDB() then return end
    local version = QDBVersion()
    if db.innIds and db.innIds.version == version and db.innIds.faction == UnitFactionGroup("player") then
        innIds = db.innIds.ids
        return
    end

    local flag = lib.Enum and lib.Enum.npcFlags and lib.Enum.npcFlags.INNKEEPER
    if not flag then return end
    local ids = lib.Npc.GetAllIds()
    if not ids then return end

    scanning = true
    local found, i, n = {}, 1, #ids
    local faction = UnitFactionGroup("player")
    C_Timer.NewTicker(0.01, function(ticker)
        local stop = math.min(i + 1500, n)
        for j = i, stop do
            local id = ids[j]
            local flags = lib.Npc.npcFlags(id)
            if flags and bit.band(flags, flag) ~= 0 then
                local friendly = lib.Npc.friendlyToFaction(id)
                if (not friendly) or friendly == "AH"
                    or (faction == "Alliance" and friendly == "A")
                    or (faction == "Horde" and friendly == "H") then
                    found[#found + 1] = id
                end
            end
        end
        i = stop + 1
        if i > n then
            ticker:Cancel()
            innIds = found
            scanning = false
            db.innIds = { version = version, faction = faction, ids = found }
        end
    end)
end

local function BuildInnCache()
    if innCache then return innCache end
    if not innIds then return nil end
    if not LoadZoneTables() then return nil end

    local list = {}
    for _, id in ipairs(innIds) do
        local name = lib.Npc.name(id) or "Innkeeper"
        local spawns = lib.Npc.spawns(id)
        if spawns then
            for areaId, coordsList in pairs(spawns) do
                local uiMapId = (not dungeonAreas[areaId]) and areaToUiMap[areaId]
                if uiMapId and uiMapId > 0 then
                    for _, c in ipairs(coordsList) do
                        if c[1] and c[2] and c[1] >= 0 and c[2] >= 0 then
                            local x, y = c[1] / 100, c[2] / 100
                            local continent, wpos = C_Map.GetWorldPosFromMapPos(uiMapId, CreateVector2D(x, y))
                            if continent and wpos then
                                local wx, wy = wpos:GetXY()
                                list[#list + 1] = {
                                    name = name, uiMapId = uiMapId, x = x, y = y,
                                    continent = continent, wx = wx, wy = wy,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    if #list > 0 then innCache = list end
    return innCache
end

local function PlayerWorldPos()
    local uiMapId = C_Map.GetBestMapForUnit("player")
    if not uiMapId then return end
    local pos = C_Map.GetPlayerMapPosition(uiMapId, "player")
    if not pos then return end
    local continent, wpos = C_Map.GetWorldPosFromMapPos(uiMapId, pos)
    if not (continent and wpos) then return end
    local wx, wy = wpos:GetXY()
    return safe(continent), safe(wx), safe(wy)
end

local function FindNearestInn()
    if not GetQDB() then return nil, "noqdb" end
    local inns = BuildInnCache()
    if not inns then
        ScanInnkeepers()
        return nil, scanning and "scanning" or "none"
    end
    local pc, px, py = PlayerWorldPos()
    if not (pc and px and py) then return nil, "nopos" end

    local best, bestDist
    for _, inn in ipairs(inns) do
        if inn.continent == pc then
            local dx, dy = inn.wx - px, inn.wy - py
            local d = math.sqrt(dx * dx + dy * dy)
            if not bestDist or d < bestDist then best, bestDist = inn, d end
        end
    end
    if not best then return nil, "none" end
    return best, bestDist
end

local function FormatTime(sec)
    sec = math.floor(sec + 0.5)
    if sec < 60 then return sec .. "s" end
    local m, s = math.floor(sec / 60), sec % 60
    if m < 60 then return ("%dm %02ds"):format(m, s) end
    return ("%dh %02dm"):format(math.floor(m / 60), m % 60)
end

local function InnSummary()
    local inn, dist = FindNearestInn()
    if not inn then
        if dist == "noqdb" then return nil, "Enable QuestieDB to see the nearest inn." end
        if dist == "scanning" then return nil, "Still loading the inn list, try again in a few seconds." end
        if dist == "nopos" then return nil, "Can't read your position here." end
        return nil, "No friendly inn found on this continent."
    end

    local mapInfo = C_Map.GetMapInfo(inn.uiMapId)
    local zone = mapInfo and mapInfo.name or "?"

    local _, runSpeed = GetUnitSpeed("player")
    runSpeed = safe(runSpeed)
    if not runSpeed or runSpeed <= 0 then runSpeed = BASE_RUN_SPEED end
    local footSpeed = math.max(runSpeed, BASE_RUN_SPEED)

    local line = ("Nearest inn: |cffffd100%s|r, %s\n%d yards, about %s running"):format(
        inn.name, zone, math.floor(dist + 0.5), FormatTime(dist / footSpeed))
    if runSpeed > BASE_RUN_SPEED * 1.2 then
        line = line .. (" (%s at current speed)"):format(FormatTime(dist / runSpeed))
    end
    return inn, line
end

---------------------------------------------------------------------------
-- Waypoint: Polestar's arrow, walking route and ground trail when Polestar is
-- installed, otherwise the game's own map pin
---------------------------------------------------------------------------
local POLESTAR_OWNER = "RestedReminder"
local polestarGuiding = false -- we pointed Polestar's arrow at an inn and haven't let go yet

-- Polestar.Nav.API (version 1): Navigate(owner, uiMapID, x, y, title) points
-- Polestar's arrow at the spot (x, y as 0-1 fractions, like C_Map), routed
-- like any Polestar target: arrow, route lines and ground trail.
-- Cancel(owner) lets go, and Polestar goes back to the guide.
local function PolestarNav()
    local P = _G.Polestar
    local nav = type(P) == "table" and P.Nav
    local api = type(nav) == "table" and nav.API
    if type(api) == "table" and api.version == 1 and type(api.Navigate) == "function" then
        return api
    end
end

local function SetBlizzardWaypoint(inn)
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(inn.uiMapId) then
        return false
    end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(inn.uiMapId, inn.x, inn.y))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end
    return true
end

local function SetInnWaypoint(inn)
    if not inn then return end

    local api = PolestarNav()
    if api then
        local ok, set = pcall(api.Navigate, POLESTAR_OWNER, inn.uiMapId, inn.x, inn.y, inn.name)
        if ok and set then
            polestarGuiding = true
            Print(("Polestar is guiding you to %s."):format(inn.name))
            return
        end
    end

    if SetBlizzardWaypoint(inn) then
        Print(("Waypoint set on %s."):format(inn.name))
    else
        Print("Can't place a waypoint on that map.")
    end
end

-- Once you're resting, Polestar's arrow goes back to your guide. Cancel only
-- lets go while the inn is still Polestar's target, so a target you picked
-- since then is left alone.
local function ReleasePolestar()
    if not polestarGuiding then return end
    polestarGuiding = false
    local api = PolestarNav()
    if api and type(api.Cancel) == "function" then
        pcall(api.Cancel, POLESTAR_OWNER)
    end
end

---------------------------------------------------------------------------
-- Popup frame
---------------------------------------------------------------------------
local popup = CreateFrame("Frame", "RestedReminderPopup", UIParent, "BackdropTemplate")
popup:SetSize(360, 140)
popup:SetFrameStrata("DIALOG")
popup:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
})
popup:Hide()

popup:SetMovable(true)
popup:EnableMouse(true)
popup:RegisterForDrag("LeftButton")
popup:SetClampedToScreen(true)
popup:SetScript("OnDragStart", popup.StartMoving)
popup:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    db.point = { point, relPoint, x, y }
end)

local title = popup:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOP", 0, -16)
title:SetText("Not in a rested area")

local text = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
text:SetPoint("TOP", title, "BOTTOM", 0, -6)
text:SetText("Log out at an |cffffd100Inn|r to earn rested XP.")

local innText = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
innText:SetPoint("TOP", text, "BOTTOM", 0, -8)
innText:SetWidth(330)
innText:SetJustifyH("CENTER")

local dismiss = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
dismiss:SetSize(100, 22)
dismiss:SetText("Dismiss")
dismiss:SetScript("OnClick", function() popup:Hide() end)

local waypoint = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
waypoint:SetSize(110, 22)
waypoint:SetText("Waypoint")
-- Set the pin, then cancel the logout/quit so you can start moving right away
local function CancelPendingLogout()
    local kind = popup.logoutKind
    popup.logoutKind = nil
    if kind == "quit" then
        if CancelQuit then CancelQuit() end
        StaticPopup_Hide("QUIT")
    elseif kind == "logout" then
        if CancelLogout then CancelLogout() end
        StaticPopup_Hide("CAMP")
    end
end

waypoint:SetScript("OnClick", function()
    SetInnWaypoint(popup.inn)
    CancelPendingLogout()
    popup:Hide()
end)

local function LayoutButtons()
    dismiss:ClearAllPoints()
    if waypoint:IsShown() then
        waypoint:SetPoint("BOTTOMRIGHT", popup, "BOTTOM", -4, 14)
        dismiss:SetPoint("BOTTOMLEFT", popup, "BOTTOM", 4, 14)
    else
        dismiss:SetPoint("BOTTOM", 0, 14)
    end
end

local function ShowPopup()
    local inn, line = InnSummary()
    popup.inn = inn
    innText:SetText(line or "")
    waypoint:SetShown(inn ~= nil)
    LayoutButtons()
    popup:SetHeight(innText:GetStringHeight() > 0 and (108 + innText:GetStringHeight()) or 96)

    local p = db.point
    popup:ClearAllPoints()
    popup:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    popup:Show()
    if db.sound then
        PlaySound(SOUNDKIT.RAID_WARNING, "Master")
    end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON then return end
        RestedReminderDB = RestedReminderDB or {}
        db = RestedReminderDB
        for k, v in pairs(defaults) do
            if db[k] == nil then db[k] = (type(v) == "table") and CopyTable(v) or v end
        end
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        self:RegisterEvent("PLAYER_CAMPING")   -- /logout countdown started
        self:RegisterEvent("PLAYER_QUITING")   -- /quit countdown started
        self:RegisterEvent("LOGOUT_CANCEL")    -- countdown cancelled
        self:RegisterEvent("PLAYER_UPDATE_RESTING") -- entered or left a rested area

    elseif event == "PLAYER_ENTERING_WORLD" then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        C_Timer.After(5, ScanInnkeepers) -- build the inn list in the background after login

    elseif event == "PLAYER_CAMPING" or event == "PLAYER_QUITING" then
        if not IsResting() then
            ShowPopup()
            popup.logoutKind = (event == "PLAYER_QUITING") and "quit" or "logout"
        end

    elseif event == "LOGOUT_CANCEL" then
        popup.logoutKind = nil
        popup:Hide()

    elseif event == "PLAYER_UPDATE_RESTING" then
        if IsResting() then ReleasePolestar() end
    end
end)

---------------------------------------------------------------------------
-- /rr test | inn | sound | reset
---------------------------------------------------------------------------
SLASH_RESTEDREMINDER1 = "/rr"
SLASH_RESTEDREMINDER2 = "/restedreminder"
SlashCmdList.RESTEDREMINDER = function(msg)
    local cmd = (msg or ""):lower():match("^(%S*)")
    if cmd == "test" then
        ShowPopup()
        popup.logoutKind = nil
    elseif cmd == "inn" then
        local inn, line = InnSummary()
        Print((line or ""):gsub("\n", ", "))
        if inn then SetInnWaypoint(inn) end
    elseif cmd == "sound" then
        db.sound = not db.sound
        Print("Sound " .. (db.sound and "on" or "off"))
    elseif cmd == "reset" then
        db.point = CopyTable(defaults.point)
        Print("Popup position reset")
    elseif cmd == "alts" then
        ns.ToggleAlts()
    elseif cmd == "glowey" then
        ns.ToggleGlowey((msg or ""):lower():match("^%S+%s+(%S+)"))
    elseif cmd == "omq" then
        ns.ToggleOMQ((msg or ""):lower():match("^%S+%s+(%S+)"))
    elseif cmd == "wuber" then
        local a, b = (msg or ""):lower():match("^%S+%s+(%S+)%s*(%S*)")
        ns.ToggleWuber(a == "fade" and ("fade" .. b) or a)
    elseif cmd == "rxp" then
        ns.ToggleRXP((msg or ""):lower():match("^%S+%s+(%S+)"))
    else
        Print("/rr test  |  /rr inn (nearest inn + waypoint)  |  /rr alts (rested on all characters)  |  /rr glowey (Glowey pins to Polestar)  |  /rr omq (OneMoreQuest to Polestar)  |  /rr wuber (Wuber shortcut on long trips)  |  /rr rxp (RestedXP steps to Polestar)  |  /rr sound  |  /rr reset")
    end
end
