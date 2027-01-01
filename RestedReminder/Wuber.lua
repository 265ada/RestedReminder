-- Rested Reminder: Wuber shortcut for Polestar
-- When Polestar is sending you on a long trip, this checks the Warlocks open on Wuber.
-- If a summon to one of them plus the rest of the way is a lot faster than Polestar's
-- route, a small box under Polestar's arrow shows both: the route time, and the Wuber
-- ride with its price and how much time it saves. Click the Wuber line to open that
-- place in Wuber, where you book it yourself like normal.
--
-- Only public calls are used: Polestar.Nav.API (Target, Estimate, Follow) and
-- WuberAPI.Drivers() (version 3). Nothing of either addon is changed.
local ADDON, ns = ...

local OWNER = "RestedReminder:Wuber"
local TICK = 5            -- seconds between checks
local CACHE = 20          -- seconds a driver's leg estimate is kept
local MAX_DRIVERS = 12    -- most drivers estimated per check
local SUMMON_GUESS = 45   -- a summon's wait when the driver sends no average (usually 30s to a minute)
local QUEUE_EACH = 30     -- extra wait per rider ahead in the queue
local LOAD_PAD = 30       -- accepting the summon, the loading screen, getting moving again
local MIN_SHARE = 0.25    -- a ride must also cut at least this share of the route
local CLOSER = 0.75       -- the summon spot must be at most this share of your distance to the target
local SPEED_CAP = 14      -- yards per second: no leg can be faster than this (fast mount); faster = a guess, skip
local GUESS_SPEED = 7     -- Polestar's straight-line fallback speed: a leg at exactly this is a guess, skip

local panel, rows = nil, {}
local hiddenFor           -- target key the player closed the box for
local legCache = {}       -- driverKey..target -> { secs, at }
local best                -- current suggestion list
local testUntil = 0       -- /rr wuber test keeps its sample up this long
local told                -- target key the chat heads-up was already given for
local shownKey, shownAt   -- the destination the box is up for, and since when
local collapsedFor        -- destination whose box has shrunk to the small Wuber icon
local mini                -- that icon

local function Print(msg) print("|cff66ccffRested Reminder|r: " .. msg) end

local function DB()
    RestedReminderDB = RestedReminderDB or {}
    local db = RestedReminderDB
    if db.wuber == nil then db.wuber = true end
    if db.wuberMin == nil then db.wuberMin = 180 end
    if db.wuberFade == nil then db.wuberFade = 20 end
    return db
end

local function On() return DB().wuber ~= false end

local function Nav()
    local P = _G.Polestar
    local api = type(P) == "table" and type(P.Nav) == "table" and P.Nav.API
    if type(api) == "table" and api.version == 1 and (api.minor or 0) >= 1
        and type(api.Target) == "function" and type(api.Estimate) == "function" then
        return api
    end
end

local function Wuber()
    local api = _G.WuberAPI
    if type(api) == "table" and (api.version or 0) >= 1 and type(api.Drivers) == "function" then
        return api
    end
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

local function Clock(secs)
    secs = math.floor((secs or 0) + 0.5)
    if secs >= 3600 then return ("%dh %dm"):format(secs / 3600, secs % 3600 / 60) end
    if secs >= 60 then return ("%dm %02ds"):format(secs / 60, secs % 60) end
    return secs .. "s"
end

local function Coins(copper)
    copper = tonumber(copper) or 0
    if copper <= 0 then return "free" end
    return GetCoinTextureString and GetCoinTextureString(copper) or (math.floor(copper / 100) / 100 .. "g")
end

local function Busy()
    if InCombatLockdown() or UnitOnTaxi("player") then return true end
    local inInst = IsInInstance()
    return inInst and true or false
end

-- World position (continent, x, y in yards) of a 0-1 map point, or nil.
local function World(map, x, y)
    if not (C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
    local ok, cont, pos = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not (ok and cont and pos) then return nil end
    local wx, wy = pos:GetXY()
    if Secret(wx) or Secret(wy) then return nil end
    return cont, wx, wy
end

local function MyWorld()
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return nil end
    local pos = C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    if Secret(x) or Secret(y) then return nil end
    return World(map, x, y)
end

-- Zone level ranges (English names), used when the game doesn't give them itself.
-- Cities and other safe places are 0.
local ZONE_LEVELS = {
    ["Durotar"] = { 1, 10 }, ["Mulgore"] = { 1, 10 }, ["Tirisfal Glades"] = { 1, 10 }, ["Dun Morogh"] = { 1, 10 },
    ["Elwynn Forest"] = { 1, 10 }, ["Teldrassil"] = { 1, 10 },
    ["The Barrens"] = { 10, 25 }, ["Silverpine Forest"] = { 10, 20 }, ["Loch Modan"] = { 10, 20 },
    ["Westfall"] = { 10, 20 }, ["Darkshore"] = { 10, 20 }, ["Redridge Mountains"] = { 15, 25 },
    ["Stonetalon Mountains"] = { 15, 27 }, ["Ashenvale"] = { 18, 30 }, ["Duskwood"] = { 18, 30 },
    ["Hillsbrad Foothills"] = { 20, 30 }, ["Wetlands"] = { 20, 30 }, ["Thousand Needles"] = { 25, 35 },
    ["Alterac Mountains"] = { 30, 40 }, ["Arathi Highlands"] = { 30, 40 }, ["Desolace"] = { 30, 40 },
    ["Stranglethorn Vale"] = { 30, 45 }, ["Badlands"] = { 35, 45 }, ["Swamp of Sorrows"] = { 35, 45 },
    ["Dustwallow Marsh"] = { 35, 45 }, ["The Hinterlands"] = { 40, 50 }, ["Feralas"] = { 40, 50 },
    ["Tanaris"] = { 40, 50 }, ["Searing Gorge"] = { 43, 50 }, ["Azshara"] = { 45, 55 },
    ["Blasted Lands"] = { 45, 55 }, ["Felwood"] = { 48, 55 }, ["Un'Goro Crater"] = { 48, 55 },
    ["Burning Steppes"] = { 50, 58 }, ["Western Plaguelands"] = { 51, 58 }, ["Eastern Plaguelands"] = { 53, 60 },
    ["Deadwind Pass"] = { 55, 60 }, ["Silithus"] = { 55, 60 }, ["Winterspring"] = { 55, 60 },
    ["Moonglade"] = { 0, 0 }, ["Orgrimmar"] = { 0, 0 }, ["Thunder Bluff"] = { 0, 0 }, ["Undercity"] = { 0, 0 },
    ["Stormwind City"] = { 0, 0 }, ["Ironforge"] = { 0, 0 }, ["Darnassus"] = { 0, 0 },
}

-- The zone a map point is in: its name and level range (min, max), or just the name.
local function ZoneOf(map)
    local info = C_Map.GetMapInfo(map)
    local guard = 0
    while info and info.mapType and info.mapType > 3 and info.parentMapID and guard < 5 do
        info = C_Map.GetMapInfo(info.parentMapID)
        guard = guard + 1
    end
    if not info then return nil end
    local lo, hi
    if C_Map.GetMapLevels then
        local ok, a, b = pcall(C_Map.GetMapLevels, info.mapID)
        if ok and tonumber(a) and tonumber(b) and b > 0 then lo, hi = a, b end
    end
    if not lo then
        local r = ZONE_LEVELS[info.name]
        if r then lo, hi = r[1], r[2] end
    end
    return info.name, lo, hi
end

-- How safe a zone is at your level: label, color, short reason.
local function Safety(lo, hi)
    local me = UnitLevel("player") or 1
    if not lo then return "Unknown", "ffaaaaaa", "no level info for this zone" end
    if hi == 0 then return "Safe", "ff33ff33", "city or safe zone" end
    if me >= hi then return "Safe", "ff33ff33", ("zone is %d-%d, you're %d"):format(lo, hi, me) end
    if me >= lo then return "OK", "ffffff33", ("zone is %d-%d, mobs around your level"):format(lo, hi) end
    if me >= lo - 3 then return "Risky", "ffff9933", ("zone is %d-%d, a bit above you"):format(lo, hi) end
    return "Dangerous", "ffff3333", ("zone is %d-%d, well above your %d"):format(lo, hi, me)
end

local function Dist(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

local function TargetKey(t)
    return ("%d:%.3f:%.3f"):format(t.map, t.x, t.y)
end

-- Seconds from a driver's summon spot to the target, cached.
local function LegFrom(nav, d, t, key, now)
    local ck = (d.key or d.name or "?") .. "|" .. key
    local c = legCache[ck]
    if c and now - c.at < CACHE then return c.secs end
    local ok, secs = pcall(nav.Estimate, d.mapID, d.x, d.y, t.map, t.x, t.y)
    secs = ok and tonumber(secs) or nil
    if secs then legCache[ck] = { secs = secs, at = now } end
    return secs
end

local function Compute()
    best = nil
    if not On() or Busy() then return end
    local nav, wub = Nav(), Wuber()
    if not (nav and wub) then return end

    local ok, t = pcall(nav.Target)
    if not (ok and type(t) == "table") then return end
    if Secret(t.map) or Secret(t.x) or Secret(t.y) then return end
    if not (tonumber(t.map) and tonumber(t.x) and tonumber(t.y)) then return end
    local key = TargetKey(t)
    if key == hiddenFor then return end

    local okr, route = pcall(nav.Estimate, nil, nil, nil, t.map, t.x, t.y)
    route = okr and tonumber(route) or nil
    if not route or route < DB().wuberMin then return end

    local okd, list = pcall(wub.Drivers)
    if not (okd and type(list) == "table") then return end

    -- straight lines, for the sanity checks
    local tc, tx, ty = World(t.map, t.x, t.y)
    local mc, mx, my = MyWorld()
    local myDist = (tc and mc == tc) and Dist(mx, my, tx, ty) or nil

    local need = math.max(DB().wuberMin, route * MIN_SHARE)
    local now, found, checked = GetTime(), {}, 0
    for _, d in ipairs(list) do
        if checked >= MAX_DRIVERS then break end
        if type(d) == "table" and d.state == "open" and d.seats ~= 0
            and tonumber(d.mapID) and tonumber(d.x) and tonumber(d.y) and type(d.dest) == "string" then
            checked = checked + 1
            local leg = LegFrom(nav, d, t, key, now)
            local dc, dx, dy = World(d.mapID, d.x, d.y)
            local sane = leg ~= nil and leg > 0 and leg < route and dc ~= nil
            if sane and dc == tc then
                local dDist = Dist(dx, dy, tx, ty)
                -- a leg quicker than a fast mount could cover it is a guess, not a route
                if dDist / leg > SPEED_CAP then sane = false end
                -- Polestar couldn't plan this one and fell back to a straight line: don't trust it
                if math.abs(dDist / GUESS_SPEED - leg) <= math.max(2, leg * 0.02) then sane = false end
                -- the summon spot has to be a lot closer to the target than you are
                if myDist and dDist > myDist * CLOSER then sane = false end
            elseif sane and mc == tc then
                -- you're already on the target's continent and the summon spot isn't: never worth it
                sane = false
            end
            if sane then
                local wait = (tonumber(d.avgSummon) or SUMMON_GUESS) + (tonumber(d.queue) or 0) * QUEUE_EACH + LOAD_PAD
                local total = wait + leg
                local saves = route - total
                if saves >= need then
                    local zone, lo, hi = ZoneOf(d.mapID)
                    local label, color, why = Safety(lo, hi)
                    found[#found + 1] = { name = d.name, dest = d.dest, price = tonumber(d.price) or 0,
                        total = total, saves = saves, wait = wait, leg = leg, route = route,
                        zone = zone, safe = label, safeColor = color, safeWhy = why,
                        danger = tonumber(d.danger) or 0, queue = tonumber(d.queue) or 0,
                        avg = tonumber(d.avgSummon), target = t.title }
                end
            end
        end
    end
    if #found == 0 then return end

    -- keep one line per place, the fastest; list fastest first
    table.sort(found, function(a, b) return a.total < b.total end)
    local seen, out = {}, {}
    for _, f in ipairs(found) do
        if not seen[f.dest] then
            seen[f.dest] = true
            out[#out + 1] = f
            if #out == 2 then break end
        end
    end
    best = { route = route, key = key, title = t.title, options = out }
    if told ~= key then
        told = key
        ns.WuberToast(out[1])
    end
end

---------------------------------------------------------------------------
-- The toast: a short heads-up when a shortcut first shows up for a destination
---------------------------------------------------------------------------
local toast
local TOAST_SECS = 8

-- Bigger, easy to read text (about 35-40% over the game's small font).
local function Font(fs, size, flags)
    local file = (GameFontNormal and GameFontNormal:GetFont()) or STANDARD_TEXT_FONT
    fs:SetFont(file, size, flags or "")
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetWordWrap(false)
end

local function Width(fs)
    return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
end

local function BuildToast()
    toast = CreateFrame("Button", "RestedReminderShortcutToast", UIParent, "BackdropTemplate")
    toast:SetSize(420, 96)
    toast:SetPoint("TOP", UIParent, "TOP", 0, -140)
    toast:SetFrameStrata("HIGH")
    toast:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
    toast:SetBackdropColor(0.05, 0.06, 0.1, 0.94)
    toast:SetBackdropBorderColor(0.58, 0.51, 0.79, 1)
    toast.icon = toast:CreateTexture(nil, "ARTWORK")
    toast.icon:SetSize(48, 48)
    toast.icon:SetPoint("LEFT", 16, 0)
    toast.icon:SetTexture(136223) -- ritual of summoning
    toast.title = toast:CreateFontString(nil, "OVERLAY")
    Font(toast.title, 17)
    toast.title:SetTextColor(1, 0.82, 0)
    toast.title:SetPoint("TOPLEFT", toast.icon, "TOPRIGHT", 14, 2)
    toast.title:SetJustifyH("LEFT")
    toast.line = toast:CreateFontString(nil, "OVERLAY")
    Font(toast.line, 15)
    toast.line:SetPoint("TOPLEFT", toast.title, "BOTTOMLEFT", 0, -7)
    toast.line:SetJustifyH("LEFT")
    toast.hint = toast:CreateFontString(nil, "OVERLAY")
    Font(toast.hint, 13)
    toast.hint:SetTextColor(0.6, 0.6, 0.6)
    toast.hint:SetPoint("TOPLEFT", toast.line, "BOTTOMLEFT", 0, -7)
    toast.hint:SetJustifyH("LEFT")
    toast.hint:SetText("Click to open in Wuber  ·  right click to dismiss")
    toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    toast:SetScript("OnClick", function(self, button)
        if button == "LeftButton" and self.dest then
            local fn = SlashCmdList and SlashCmdList.WUBER
            if type(fn) == "function" then fn(self.dest) end
        end
        self:Hide()
    end)
    toast:SetScript("OnEnter", function(self) self.hold = true; self:SetAlpha(1) end)
    toast:SetScript("OnLeave", function(self) self.hold = false; self.left = 2 end)
    toast:SetScript("OnUpdate", function(self, el)
        if self.hold then return end
        self.left = (self.left or 0) - el
        if self.left <= 0 then self:Hide() elseif self.left < 1 then self:SetAlpha(self.left) end
    end)
    toast:Hide()
end

function ns.WuberToast(o)
    if not o then return end
    if not toast then BuildToast() end
    toast.dest = o.dest
    toast.title:SetText(("|cff9482c9Shortcut:|r Wuber to %s  |cff33ff33saves %s|r"):format(o.dest, Clock(o.saves)))
    toast.line:SetText(("%s instead of %s  ·  %s  ·  |c%s%s|r at your level")
        :format(Clock(o.total), Clock(o.route), Coins(o.price), o.safeColor, o.safe))
    -- fit the box to the text
    local textW = math.max(Width(toast.title), Width(toast.line), Width(toast.hint))
    local textH = toast.title:GetStringHeight() + toast.line:GetStringHeight() + toast.hint:GetStringHeight() + 14
    toast:SetSize(math.max(380, 16 + 48 + 14 + textW + 22), math.max(48 + 32, textH + 28))
    toast.title:ClearAllPoints()
    toast.title:SetPoint("TOPLEFT", toast, "TOPLEFT", 16 + 48 + 14, -(toast:GetHeight() - textH) / 2)
    toast.left, toast.hold = TOAST_SECS, false
    toast:SetAlpha(1)
    toast:Show()
    if DB().sound ~= false then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.UI_MAP_WAYPOINT_SUPER_TRACK_ON) or 170270, "Master") end
end

---------------------------------------------------------------------------
-- The box
---------------------------------------------------------------------------
local function OpenInWuber(dest)
    local fn = SlashCmdList and SlashCmdList.WUBER
    if type(fn) == "function" then
        fn(dest)
    else
        Print("Wuber isn't loaded.")
    end
end

-- Screen bottom and centre of a frame, in UIParent units.
local function Edge(fr)
    if not (fr and fr:IsShown() and fr:GetBottom()) then return nil end
    local k = fr:GetEffectiveScale() / UIParent:GetEffectiveScale()
    local l, r = fr:GetLeft(), fr:GetRight()
    return fr:GetBottom() * k, l and r and (l + r) / 2 * k
end

local hookedButton = false
local function Place(f)
    f = f or panel
    f:ClearAllPoints()
    local arrow = _G.PolestarNavArrow
    if arrow and arrow:IsShown() and not DB().wuberPoint then
        -- under the arrow, and under Polestar's travel button (Hearth, Astral Recall...) when it's up
        local btn = _G.PolestarTravelButton
        if btn and not hookedButton then
            hookedButton = true
            local again = function() C_Timer.After(0, function()
                if panel and panel:IsShown() then Place(panel) end
                if mini and mini:IsShown() then Place(mini) end
            end) end
            btn:HookScript("OnShow", again)
            btn:HookScript("OnHide", again)
        end
        local bottom, cx = Edge(arrow)
        local bb = Edge(btn)
        if bottom and cx then
            if bb and bb < bottom then bottom = bb end
            f:SetPoint("TOP", UIParent, "BOTTOMLEFT", cx, bottom - 10)
        else
            f:SetPoint("TOP", arrow, "BOTTOM", 0, -6)
        end
    else
        local p = DB().wuberPoint or { "CENTER", "UIParent", "CENTER", 0, -180 }
        f:SetPoint(p[1], UIParent, p[3], p[4], p[5])
    end
end

local function MakeRow(i)
    local b = CreateFrame("Button", nil, panel)
    b:SetHeight(24)
    b:SetPoint("TOPLEFT", 12, -34 - (i - 1) * 26)
    b:SetPoint("RIGHT", -12, 0)
    b.text = b:CreateFontString(nil, "OVERLAY")
    Font(b.text, 15)
    b.text:SetTextColor(1, 1, 1)
    b.text:SetPoint("LEFT", 4, 0)
    b.text:SetJustifyH("LEFT")
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b:SetScript("OnClick", function(self)
        if self.dest then OpenInWuber(self.dest) end
    end)
    b:SetScript("OnEnter", function(self)
        local o = self.info
        if not o then return end
        local W = 1
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Wuber to " .. o.dest)
        if o.target then GameTooltip:AddLine("Going to: " .. o.target, 0.8, 0.8, 0.8) end
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Polestar route (walking it)", Clock(o.route), W, W, W, W, W, W)
        GameTooltip:AddDoubleLine("Wuber way, total", Clock(o.total), W, W, W, W, W, W)
        GameTooltip:AddDoubleLine("|cff33ff33Time saved|r", "|cff33ff33" .. Clock(o.saves) .. "|r")
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Wuber way, step by step", 1, 0.82, 0)
        local avg = o.avg and Clock(o.avg) .. " (their average)" or Clock(SUMMON_GUESS) .. " (guess)"
        GameTooltip:AddDoubleLine("  Warlock's wait", avg, W, W, W, W, W, W)
        if o.queue > 0 then
            GameTooltip:AddDoubleLine(("  %d ahead of you in queue"):format(o.queue), Clock(o.queue * QUEUE_EACH), W, W, W, W, W, W)
        end
        GameTooltip:AddDoubleLine("  Summon and loading screen", Clock(LOAD_PAD), W, W, W, W, W, W)
        GameTooltip:AddDoubleLine("  Then to your destination", Clock(o.leg), W, W, W, W, W, W)
        GameTooltip:AddLine(" ")
        GameTooltip:AddDoubleLine("Cost", Coins(o.price), W, W, W, W, W, W)
        local perMin = o.saves >= 60 and o.price / (o.saves / 60) or nil
        if perMin and o.price > 0 then
            GameTooltip:AddDoubleLine("  per minute saved", Coins(math.floor(perMin)), 0.7, 0.7, 0.7, 0.7, 0.7, 0.7)
        end
        GameTooltip:AddDoubleLine("Where you land", o.zone or "?", W, W, W, W, W, W)
        GameTooltip:AddDoubleLine("Safe at your level?", "|c" .. o.safeColor .. o.safe .. "|r")
        GameTooltip:AddLine("  " .. o.safeWhy, 0.7, 0.7, 0.7)
        if o.danger > 0 then
            GameTooltip:AddLine("  The Warlock says it's dangerous there right now", 1, 0.3, 0.3)
        end
        GameTooltip:AddDoubleLine("Warlock", o.name or "?", W, W, W, W, W, W)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to open this place in Wuber. You book the ride there.", 0.6, 0.8, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = b
    return b
end

local function Build()
    panel = CreateFrame("Frame", "RestedReminderShortcut", UIParent, "BackdropTemplate")
    panel:SetSize(380, 90)
    panel:SetFrameStrata("MEDIUM")
    panel:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    panel:SetBackdropColor(0.05, 0.06, 0.1, 0.85)
    panel:SetBackdropBorderColor(0.4, 0.8, 1, 0.8)
    panel:SetMovable(true)
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
    panel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a, _, r, x, y = self:GetPoint()
        DB().wuberPoint = { a, "UIParent", r, x, y }
    end)
    -- after a while (hovering holds it) it shrinks to a small Wuber icon in its place;
    -- click the icon to bring the box back. A new destination shows the full box again.
    panel:SetScript("OnUpdate", function(self)
        local fade = DB().wuberFade or 0
        if fade <= 0 or not shownAt then self:SetAlpha(1) return end
        if self:IsMouseOver() then shownAt = GetTime() - math.min(GetTime() - shownAt, fade - 3); self:SetAlpha(1) return end
        local left = fade - (GetTime() - shownAt)
        if left <= 0 then
            collapsedFor = shownKey
            self:Hide()
            self:SetAlpha(1)
            ns.WuberMini()
        elseif left < 1 then
            self:SetAlpha(left)
        else
            self:SetAlpha(1)
        end
    end)
    panel:Hide()

    panel.title = panel:CreateFontString(nil, "OVERLAY")
    Font(panel.title, 16)
    panel.title:SetPoint("TOPLEFT", 14, -10)
    panel.title:SetText("|cff66ccffShortcut|r")

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetSize(26, 26)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        testUntil = 0
        hiddenFor = best and best.key
        collapsedFor = nil
        panel:Hide()
        if mini then mini:Hide() end
    end)

    for i = 1, 3 do MakeRow(i) end
    panel.hint = panel:CreateFontString(nil, "OVERLAY")
    Font(panel.hint, 13)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)
    panel.hint:SetPoint("BOTTOMLEFT", 14, 9)
    panel.hint:SetText("Click a Wuber line to open it  |  Shift-drag to move  |  Hover to keep it up")
end

---------------------------------------------------------------------------
-- The small icon the box shrinks to
---------------------------------------------------------------------------
local function BuildMini()
    mini = CreateFrame("Button", "RestedReminderShortcutMini", UIParent, "BackdropTemplate")
    mini:SetSize(44, 44)
    mini:SetFrameStrata("MEDIUM")
    mini:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
    mini:SetBackdropColor(0.05, 0.06, 0.1, 0.9)
    mini:SetBackdropBorderColor(0.58, 0.51, 0.79, 1)
    mini.icon = mini:CreateTexture(nil, "ARTWORK")
    mini.icon:SetPoint("TOPLEFT", 4, -4)
    mini.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    mini.icon:SetTexture("Interface\\AddOns\\Wuber\\Media\\icon")
    if not mini.icon:GetTexture() then mini.icon:SetTexture(136223) end
    mini.saves = mini:CreateFontString(nil, "OVERLAY")
    Font(mini.saves, 13, "OUTLINE")
    mini.saves:SetTextColor(0.2, 1, 0.2)
    mini.saves:SetPoint("TOP", mini, "BOTTOM", 0, -2)
    mini:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mini:SetMovable(true)
    mini:RegisterForDrag("LeftButton")
    mini:SetScript("OnDragStart", function(self) if IsShiftKeyDown() then self:StartMoving() end end)
    mini:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local a, _, r, x, y = self:GetPoint()
        DB().wuberPoint = { a, "UIParent", r, x, y }
    end)
    mini:SetScript("OnClick", function(self, button)
        GameTooltip:Hide()
        if button == "RightButton" then
            hiddenFor = collapsedFor
            collapsedFor = nil
            testUntil = 0
            self:Hide()
            return
        end
        collapsedFor = nil
        shownAt = GetTime()
        self:Hide()
        ns.WuberRender()
    end)
    mini:SetScript("OnEnter", function(self)
        if not best then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("|cff9482c9Wuber shortcut|r")
        GameTooltip:AddDoubleLine("Polestar route", Clock(best.route), 1, 1, 1, 1, 1, 1)
        for _, o in ipairs(best.options) do
            GameTooltip:AddDoubleLine(("Wuber to %s"):format(o.dest),
                ("%s  %s  |cff33ff33-%s|r  |c%s%s|r"):format(Clock(o.total), Coins(o.price), Clock(o.saves), o.safeColor, o.safe),
                1, 1, 1, 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click to open the shortcut box", 0.6, 0.8, 1)
        GameTooltip:AddLine("Right click to dismiss it for this trip", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", GameTooltip_Hide)
    mini:Hide()
end

function ns.WuberMini()
    if not best then
        if mini then mini:Hide() end
        return
    end
    if not mini then BuildMini() end
    local o = best.options[1]
    mini.saves:SetText(o and ("-" .. Clock(o.saves):gsub(" %d+s$", "")) or "")
    Place(mini)
    mini:Show()
end

local function Render()
    if not best then
        if panel then panel:Hide() end
        if mini then mini:Hide() end
        return
    end
    if not panel then Build() end
    if best.key == collapsedFor then
        panel:Hide()
        ns.WuberMini()
        return
    end
    if mini then mini:Hide() end
    if best.key ~= shownKey then shownKey, shownAt = best.key, GetTime() end
    local r1 = rows[1]
    r1.dest, r1.info = nil, nil
    r1.text:SetText(("|cffffd100Polestar route:|r %s"):format(Clock(best.route)))
    local n = 1
    for i = 2, 3 do
        local o = best.options[i - 1]
        local r = rows[i]
        if o then
            n = i
            r.dest, r.info = o.dest, o
            r.text:SetText(("|cff9482c9Wuber|r to %s: %s  %s  |cff33ff33saves %s|r  |c%s%s|r")
                :format(o.dest, Clock(o.total), Coins(o.price), Clock(o.saves), o.safeColor, o.safe))
            r:Show()
        else
            r.dest, r.info = nil, nil
            r:Hide()
        end
    end
    local w = Width(panel.hint)
    for i = 1, n do w = math.max(w, Width(rows[i].text) + 8) end
    panel:SetSize(math.max(360, w + 28), 34 + n * 26 + 32)
    Place()
    panel:Show()
end

function ns.WuberRender() Render() end

local function Tick()
    if GetTime() < testUntil then return end
    local ok = pcall(Compute)
    if not ok then best = nil end
    Render()
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        if panel then panel:Hide() end
        return
    end
    DB()
    C_Timer.NewTicker(TICK, Tick)
    local nav = Nav()
    if nav and type(nav.Follow) == "function" then
        pcall(nav.Follow, OWNER, function()
            hiddenFor = nil
            collapsedFor = nil
            wipe(legCache)
            C_Timer.After(0.5, Tick)
        end)
    end
end)

function ns.ToggleWuber(arg)
    local db = DB()
    local n = tonumber(arg)
    if n then
        db.wuberMin = math.max(30, math.floor(n * 60))
        Print(("Wuber shortcut shows when it saves at least %s."):format(Clock(db.wuberMin)))
    elseif arg == "on" or arg == "off" then
        db.wuber = arg == "on"
        Print("Wuber shortcut " .. (db.wuber and "on" or "off"))
    elseif arg and arg:match("^fade") then
        local secs = tonumber(arg:match("^fade(%d+)") or "")
        if secs then
            db.wuberFade = secs
            Print(secs == 0 and "Shortcut box stays up (no fade)." or ("Shortcut box fades after %d seconds."):format(secs))
        else
            Print("Use /rr wuber fade 20 (seconds, 0 = never fade)")
        end
        return
    elseif arg == "reset" then
        db.wuberPoint = nil
        Print("Shortcut box goes back under Polestar's arrow.")
    elseif arg == "test" then
        hiddenFor = nil
        collapsedFor = nil
        best = { route = 1260, key = "test", options = {
            { name = "Testlock", dest = "Booty Bay", price = 1500, total = 330, saves = 930, wait = 75, leg = 255,
              route = 1260, zone = "Stranglethorn Vale", safe = "OK", safeColor = "ffffff33",
              safeWhy = "zone is 30-45, mobs around your level", danger = 0, queue = 0, avg = nil, target = "Sample quest" },
            { name = "Otherlock", dest = "Gadgetzan", price = 800, total = 510, saves = 750, wait = 105, leg = 405,
              route = 1260, zone = "Tanaris", safe = "Risky", safeColor = "ffff9933",
              safeWhy = "zone is 40-50, a bit above you", danger = 1, queue = 1, avg = 45, target = "Sample quest" } } }
        testUntil = GetTime() + 60
        shownKey = nil
        Render()
        ns.WuberToast(best.options[1])
        return
    else
        db.wuber = not db.wuber
        Print("Wuber shortcut " .. (db.wuber and "on" or "off"))
    end
    Tick()
end
