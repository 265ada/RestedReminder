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

local function Print(msg) print("|cff66ccffRested Reminder|r: " .. msg) end

local function DB()
    RestedReminderDB = RestedReminderDB or {}
    local db = RestedReminderDB
    if db.wuber == nil then db.wuber = true end
    if db.wuberMin == nil then db.wuberMin = 180 end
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
                    found[#found + 1] = { name = d.name, dest = d.dest, price = tonumber(d.price) or 0,
                        total = total, saves = saves, wait = wait }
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

local function Place()
    panel:ClearAllPoints()
    local arrow = _G.PolestarNavArrow
    if arrow and arrow:IsShown() and not DB().wuberPoint then
        panel:SetPoint("TOP", arrow, "BOTTOM", 0, -6)
    else
        local p = DB().wuberPoint or { "CENTER", "UIParent", "CENTER", 0, -180 }
        panel:SetPoint(p[1], UIParent, p[3], p[4], p[5])
    end
end

local function MakeRow(i)
    local b = CreateFrame("Button", nil, panel)
    b:SetHeight(18)
    b:SetPoint("TOPLEFT", 10, -26 - (i - 1) * 20)
    b:SetPoint("RIGHT", -10, 0)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetAllPoints()
    b.text:SetJustifyH("LEFT")
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b:SetScript("OnClick", function(self)
        if self.dest then OpenInWuber(self.dest) end
    end)
    b:SetScript("OnEnter", function(self)
        if not self.dest then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("Wuber to " .. self.dest)
        GameTooltip:AddLine("Opens this place in Wuber. You book the ride there.", 1, 1, 1, true)
        if self.info then
            GameTooltip:AddDoubleLine("Summon wait (about)", Clock(self.info.wait), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Then to the target", Clock(self.info.total - self.info.wait), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Warlock", self.info.name or "?", 1, 1, 1, 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = b
    return b
end

local function Build()
    panel = CreateFrame("Frame", "RestedReminderShortcut", UIParent, "BackdropTemplate")
    panel:SetSize(300, 90)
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
    panel:Hide()

    panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    panel.title:SetPoint("TOPLEFT", 10, -8)
    panel.title:SetText("|cff66ccffShortcut|r")

    local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        testUntil = 0
        hiddenFor = best and best.key
        panel:Hide()
    end)

    for i = 1, 3 do MakeRow(i) end
    panel.hint = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    panel.hint:SetPoint("BOTTOMLEFT", 10, 6)
    panel.hint:SetText("Click a Wuber line to open it  |  Shift-drag to move")
end

local function Render()
    if not best then
        if panel then panel:Hide() end
        return
    end
    if not panel then Build() end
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
            r.text:SetText(("|cff9482c9Wuber|r to %s: %s  %s  |cff33ff33saves %s|r")
                :format(o.dest, Clock(o.total), Coins(o.price), Clock(o.saves)))
            r:Show()
        else
            r.dest, r.info = nil, nil
            r:Hide()
        end
    end
    panel:SetHeight(26 + n * 20 + 20)
    Place()
    panel:Show()
end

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
    elseif arg == "reset" then
        db.wuberPoint = nil
        Print("Shortcut box goes back under Polestar's arrow.")
    elseif arg == "test" then
        hiddenFor = nil
        best = { route = 1260, key = "test", options = {
            { name = "Testlock", dest = "Booty Bay", price = 1500, total = 330, saves = 930, wait = 75 },
            { name = "Otherlock", dest = "Gadgetzan", price = 800, total = 510, saves = 750, wait = 105 } } }
        testUntil = GetTime() + 20
        Render()
        return
    else
        db.wuber = not db.wuber
        Print("Wuber shortcut " .. (db.wuber and "on" or "off"))
    end
    Tick()
end
