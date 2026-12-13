-- Rested Reminder
-- When the logout/quit countdown starts and you're NOT in a rested area,
-- shows a reminder to log out at an inn. Dismiss it or ignore it, your call.
local ADDON = ...

local defaults = { sound = true, point = { "TOP", "TOP", 0, -120 } }
local db

local function Print(msg)
    print("|cff66ccffRested Reminder|r: " .. msg)
end

---------------------------------------------------------------------------
-- Popup frame
---------------------------------------------------------------------------
local popup = CreateFrame("Frame", "RestedReminderPopup", UIParent, "BackdropTemplate")
popup:SetSize(320, 96)
popup:SetFrameStrata("DIALOG")
popup:SetBackdrop({
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
    edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
    edgeSize = 24,
    insets = { left = 6, right = 6, top = 6, bottom = 6 },
})
popup:Hide()

-- Draggable so you can park it wherever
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

local dismiss = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
dismiss:SetSize(100, 22)
dismiss:SetPoint("BOTTOM", 0, 14)
dismiss:SetText("Dismiss")
dismiss:SetScript("OnClick", function() popup:Hide() end)

local function ShowPopup()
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
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("PLAYER_CAMPING")   -- /logout countdown started
        self:RegisterEvent("PLAYER_QUITING")   -- /quit countdown started
        self:RegisterEvent("LOGOUT_CANCEL")    -- countdown cancelled (moved, button, etc.)

    elseif event == "PLAYER_CAMPING" or event == "PLAYER_QUITING" then
        if not IsResting() then
            ShowPopup()
        end

    elseif event == "LOGOUT_CANCEL" then
        popup:Hide()
    end
end)

---------------------------------------------------------------------------
-- /rr test | sound | reset
---------------------------------------------------------------------------
SLASH_RESTEDREMINDER1 = "/rr"
SLASH_RESTEDREMINDER2 = "/restedreminder"
SlashCmdList.RESTEDREMINDER = function(msg)
    local cmd = (msg or ""):lower():match("^(%S*)")
    if cmd == "test" then
        ShowPopup()
    elseif cmd == "sound" then
        db.sound = not db.sound
        Print("Sound " .. (db.sound and "on" or "off"))
    elseif cmd == "reset" then
        db.point = CopyTable(defaults.point)
        Print("Popup position reset")
    else
        Print("/rr test  |  /rr sound (toggle)  |  /rr reset (position)")
    end
end
