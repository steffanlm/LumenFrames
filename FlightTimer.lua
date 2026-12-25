-- Lumen Frames: flight timer. While on a flight path, shows the time left
-- (mm:ss) and where you're going. The game has no "flight duration" API, so
-- each route's time is learned the first time you fly it. Until then the
-- time left is estimated from the route's length on the flight map and your
-- learned flight speed (shown with a "~").
local _, ns = ...

local FONT = "Fonts\\MORPHEUS.TTF" -- Blizzard's fantasy title font, ships with every client

local route      -- { from, to, key } picked at the flight master
local started    -- GetTime() when the flight began
local onTaxi = false

local function Times()
  ns.db.flightTimes = ns.db.flightTimes or {}
  return ns.db.flightTimes
end

local function NodeName(i)
  local ok, name = pcall(TaxiNodeName, i)
  return ok and ns.Readable(name) or nil
end

local function CurrentNode()
  if not NumTaxiNodes then return nil end
  for i = 1, NumTaxiNodes() do
    local ok, t = pcall(TaxiNodeGetType, i)
    if ok and t == "CURRENT" then return NodeName(i) end
  end
end

-- Flight path length on the flight map (map units, 0..1), hop by hop.
local function Pos(slot)
  local ok, x, y = pcall(TaxiNodePosition, slot)
  if ok and x and y then return x, y end
end
local function RouteLength(i)
  local total = 0
  local hops = GetNumRoutes and select(2, pcall(GetNumRoutes, i)) or nil
  if type(hops) == "number" and hops > 0 and TaxiGetNodeSlot then
    for h = 1, hops do
      local ok1, a = pcall(TaxiGetNodeSlot, i, h, true)
      local ok2, b = pcall(TaxiGetNodeSlot, i, h, false)
      local ax, ay, bx, by
      if ok1 and a then ax, ay = Pos(a) end
      if ok2 and b then bx, by = Pos(b) end
      if not (ax and bx) then total = nil break end
      total = total + math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2)
    end
    if total and total > 0 then return total end
  end
  -- Fallback: straight line from where you are.
  local cx, cy
  for n = 1, NumTaxiNodes() do
    local ok, t = pcall(TaxiNodeGetType, n)
    if ok and t == "CURRENT" then cx, cy = Pos(n) end
  end
  local dx, dy = Pos(i)
  if cx and dx then return math.sqrt((cx - dx) ^ 2 + (cy - dy) ^ 2) * 1.15 end
end

local function MapKey()
  local id = GetTaxiMapID and select(2, pcall(GetTaxiMapID))
  if type(id) ~= "number" and C_Map and C_Map.GetBestMapForUnit then id = C_Map.GetBestMapForUnit("player") end
  return tostring(id or "?")
end

-- Flight speed in map units per second, learned per flight map from your
-- own flights. Until then a typical gryphon speed is assumed.
local DEFAULT_SPEED = 0.0034
local function Speed(map)
  ns.db.flightSpeeds = ns.db.flightSpeeds or {}
  return ns.db.flightSpeeds[map]
end

local function Short(name)
  return name and (name:match("^([^,]+)") or name) or "?"
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------
local f = CreateFrame("Frame", "LumenFlightTimer", UIParent)
f:SetSize(220, 60)
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(false)
f:Hide()

local time = f:CreateFontString(nil, "OVERLAY")
time:SetFont(FONT, ns.FS(30), "OUTLINE")
time:SetShadowOffset(2, -2)
time:SetShadowColor(0, 0, 0, 0.8)
time:SetPoint("TOP", 0, 0)

local dest = f:CreateFontString(nil, "OVERLAY")
dest:SetFont(STANDARD_TEXT_FONT, ns.FS(13), "OUTLINE")
dest:SetShadowOffset(1, -1)
dest:SetShadowColor(0, 0, 0, 1)
dest:SetPoint("TOP", time, "BOTTOM", 0, -2)

local bar = CreateFrame("StatusBar", nil, f)
bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
bar:SetSize(180, 3)
bar:SetPoint("TOP", dest, "BOTTOM", 0, -4)
local barBg = bar:CreateTexture(nil, "BACKGROUND")
barBg:SetAllPoints()
barBg:SetColorTexture(0, 0, 0, 0.5)

-- Fonts that ship with every client.
ns.FLIGHT_FONTS = {
  { "Fonts\\MORPHEUS.TTF", "Morpheus (fantasy title)" },
  { "Fonts\\FRIZQT__.TTF", "Friz Quadrata (game text)" },
  { "Fonts\\ARIALN.TTF", "Arial Narrow (clean)" },
  { "Fonts\\skurri.ttf", "Skurri (bold numbers)" },
}

local function Place()
  local db = ns.db
  f:ClearAllPoints()
  if db.flightX and db.flightY then
    f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.flightX, db.flightY)
  else
    f:SetPoint("TOP", UIParent, "TOP", 0, -120)
  end
  local size = db.flightTimerSize or 30
  local c = db.flightTimeColor or { r = 1, g = 0.82, b = 0.25 }
  if not time:SetFont(db.flightTimeFont or FONT, size, "OUTLINE") then time:SetFont(FONT, size, "OUTLINE") end
  time:SetTextColor(c.r, c.g, c.b)
  c = db.flightDestColor or { r = 1, g = 1, b = 1 }
  local dsize = db.flightDestSize or 13
  if not dest:SetFont(db.flightDestFont or STANDARD_TEXT_FONT, dsize, "OUTLINE") then
    dest:SetFont(STANDARD_TEXT_FONT, dsize, "OUTLINE")
  end
  dest:SetTextColor(c.r, c.g, c.b)
  dest:SetShown(db.flightDestShow ~= false)
  bar:SetShown(db.flightBar ~= false)
  bar:SetWidth(math.max(120, size * 6))
  c = db.flightTimeColor or { r = 1, g = 0.82, b = 0.25 }
  bar:SetStatusBarColor(c.r, c.g, c.b, 0.9)
end
ns.PlaceFlightTimer = Place

-- Drag it while the frames are unlocked (General > Unlock frames).
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local x, y = self:GetCenter()
  ns.db.flightX, ns.db.flightY = x, y
end)

local function MMSS(s)
  s = math.max(0, math.floor(s + 0.5))
  return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

local elapsedTick = 0
f:SetScript("OnUpdate", function(_, dt)
  elapsedTick = elapsedTick + dt
  if elapsedTick < 0.1 then return end
  elapsedTick = 0
  local spent = GetTime() - (started or GetTime())
  local total = route and (Times()[route.key] or Times()[route.reverse or ""])
  local estimated = false
  if not total and route and route.length then
    total = route.length / (Speed(route.map) or DEFAULT_SPEED)
    estimated = true
  end
  if total then
    local left = total - spent
    if estimated and left < 0 then left = 0 end
    time:SetText((estimated and "~" or "") .. MMSS(left))
    bar:SetMinMaxValues(0, total)
    bar:SetValue(math.min(spent, total))
    bar:SetShown(ns.db.flightBar ~= false)
  else
    time:SetText(MMSS(spent))
    bar:Hide()
  end
  local to = route and Short(route.to) or "Flying"
  if not route then
    dest:SetText("Flying")
  elseif estimated then
    dest:SetText(to .. "  |cffbbbbbb(estimate, learning this route)|r")
  elseif total then
    dest:SetText(to)
  else
    dest:SetText(to .. "  |cffbbbbbb(learning this route)|r")
  end
end)

---------------------------------------------------------------------------
-- Flight tracking
---------------------------------------------------------------------------
local function Start()
  if not ns.db.flightTimer then return end
  started = GetTime()
  Place()
  f:EnableMouse(not ns.db.locked)
  f:Show()
end

local function Stop(landed)
  if landed and route and started then
    local spent = GetTime() - started
    -- Ignore very short "flights" (dismount bugs, cancelled taxis).
    if spent > 10 then
      Times()[route.key] = math.floor(spent + 0.5)
      -- Learn the speed on this map so new routes get a better estimate.
      if route.length and route.length > 0 then
        local sp = Speed(route.map)
        local now = route.length / spent
        ns.db.flightSpeeds[route.map] = sp and (sp * 0.7 + now * 0.3) or now
      end
    end
  end
  route, started = nil, nil
  f:Hide()
end

if TakeTaxiNode then
  hooksecurefunc("TakeTaxiNode", function(i)
    local from, to = CurrentNode(), NodeName(i)
    if to then
      local ok, len = pcall(RouteLength, i)
      route = { from = from, to = to, key = (from or "?") .. " > " .. to,
        reverse = from and (to .. " > " .. from), length = ok and len or nil, map = MapKey() }
    end
  end)
end

local watch = CreateFrame("Frame")
watch.t = 0
watch:SetScript("OnUpdate", function(self, dt)
  self.t = self.t + dt
  if self.t < 0.25 then return end
  self.t = 0
  if not ns.db then return end
  local now = UnitOnTaxi("player") and true or false
  if now == onTaxi then return end
  onTaxi = now
  if now then Start() else Stop(true) end
end)
watch:RegisterEvent("PLAYER_ENTERING_WORLD")
watch:SetScript("OnEvent", function()
  -- Logged in or zoned mid-flight: we don't know the route or the start.
  if ns.db and UnitOnTaxi("player") and not started then onTaxi = true Start() end
end)

-- Preview from the options window (hides itself after a few seconds).
function ns.FlightTimerPreview(show)
  if show then C_Timer.After(8, function() ns.FlightTimerPreview(false) end) end
  if show then
    route = route or { from = "Stormwind", to = "Ironforge, Dun Morogh", key = "__preview" }
    Times().__preview = 180
    started = started or GetTime()
    Place()
    f:EnableMouse(true)
    f:Show()
  elseif not onTaxi then
    Times().__preview = nil
    Stop(false)
  end
end
