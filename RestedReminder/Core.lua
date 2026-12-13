-- Rested Reminder
-- When the logout/quit countdown starts and you're NOT in a rested area,
-- shows a reminder to log out at an inn, plus the nearest friendly inn's
-- distance and travel time (uses Questie's innkeeper data when installed).
local ADDON = ...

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
-- Nearest inn lookup (Questie)
---------------------------------------------------------------------------
local BASE_RUN_SPEED = 7 -- yards per second, unbuffed on foot

local innCache -- list of { name, uiMapId, x, y, continent, wx, wy }

local function QuestieReady()
    return QuestieLoader and Questie and Questie.db and Questie.db.char
        and Questie.db.char.townsfolk and Questie.db.char.townsfolk["Innkeeper"]
        and (not Questie.API or Questie.API.isReady ~= false)
end

local function BuildInnCache()
    if innCache then return innCache end
    if not QuestieReady() then return nil end

    local ok, QuestieDB = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")
    local ok2, ZoneDB = pcall(QuestieLoader.ImportModule, QuestieLoader, "ZoneDB")
    if not (ok and ok2 and QuestieDB and ZoneDB) then return nil end

    local faction = UnitFactionGroup("player")
    local list = {}

    for _, id in ipairs(Questie.db.char.townsfolk["Innkeeper"]) do
        local friendly = QuestieDB.QueryNPCSingle(id, "friendlyToFaction")
        if (not friendly) or friendly == "AH"
            or (faction == "Alliance" and friendly == "A")
            or (faction == "Horde" and friendly == "H") then

            local name = QuestieDB.QueryNPCSingle(id, "name") or "Innkeeper"
            local spawns = QuestieDB.QueryNPCSingle(id, "spawns")
            if spawns then
                for areaId, coordsList in pairs(spawns) do
                    if not ZoneDB.IsDungeonZone(areaId) then
                        local uiMapId = ZoneDB:GetUiMapIdByAreaId(areaId)
                        if uiMapId then
                            for _, c in ipairs(coordsList) do
                                if c[1] and c[1] >= 0 and c[2] >= 0 then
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
    local inns = BuildInnCache()
    if not inns then return nil, "noquestie" end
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
        if dist == "noquestie" then return nil, "Install Questie to see the nearest inn." end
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

local function SetInnWaypoint(inn)
    if not inn then return end
    if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(inn.uiMapId) then
        Print("Can't place a waypoint on that map.")
        return
    end
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(inn.uiMapId, inn.x, inn.y))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
    end
    Print(("Waypoint set on %s."):format(inn.name))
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
waypoint:SetScript("OnClick", function() SetInnWaypoint(popup.inn) end)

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
        self:RegisterEvent("PLAYER_CAMPING")   -- /logout countdown started
        self:RegisterEvent("PLAYER_QUITING")   -- /quit countdown started
        self:RegisterEvent("LOGOUT_CANCEL")    -- countdown cancelled

    elseif event == "PLAYER_CAMPING" or event == "PLAYER_QUITING" then
        if not IsResting() then
            ShowPopup()
        end

    elseif event == "LOGOUT_CANCEL" then
        popup:Hide()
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
    else
        Print("/rr test  |  /rr inn (nearest inn + waypoint)  |  /rr sound  |  /rr reset")
    end
end
