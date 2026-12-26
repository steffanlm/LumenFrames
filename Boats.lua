-- Lumen Frames: boat and zeppelin times at the dock.
-- The game has no timetable for boats, so Lumen learns them by riding:
--  * While you stand still and still move across the map (not on a flight
--    path), you're on a boat or zeppelin. Where it started is a dock, and
--    the moment it set off is a departure.
--  * When it stops again you've arrived: that dock and the trip time are
--    saved, and staying aboard teaches how long it waits there.
--  * Two departures from the same dock give the cycle time; after that the
--    next departure is worked out from the last one seen.
-- Near a learned dock (default 300 yards) a small text shows when the next
-- boat arrives and leaves. Times are server-wide and saved for every
-- character, but a server restart shifts the schedule until you ride again.
local _, ns = ...
local Readable = ns.Readable or function(v) return v end

local SAMPLE = 0.5      -- seconds between position checks
local MOVE_SPEED = 2.5  -- yards/second that counts as being carried
local START_SAMPLES = 16 -- in a row (8 s) before a ride counts as started
local STOP_SECONDS = 6  -- standing still this long ends a ride
local MIN_TRIP = 30     -- seconds: shorter "rides" are lifts, knockbacks, carts
local MIN_DIST = 150    -- yards between the two docks
local MAX_JITTER = 0.5  -- boats keep a steady speed; walking/mounts vary more
local DOCK_MATCH = 80   -- yards: same dock
local MIN_CYCLE, MAX_CYCLE = 90, 2400

local function Now() return (GetServerTime and GetServerTime()) or time() end

local function Clock(s)
  s = math.max(0, math.floor(s + 0.5))
  return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

-- World position in yards (continent id, x, y), or nil.
local function WorldPos()
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetWorldPosFromMapPos) then return end
  local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
  map = ok and Readable(map)
  if not map then return end
  local ok2, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
  if not ok2 or not pos then return end
  local ok3, cont, wp = pcall(C_Map.GetWorldPosFromMapPos, map, pos)
  if not ok3 or not cont or not wp then return end
  local x, y = Readable(wp.x), Readable(wp.y)
  cont = Readable(cont)
  if not (cont and x and y) then return end
  return cont, x, y
end

local function Docks()
  local db = ns.db
  db.boatDocks = db.boatDocks or {}
  return db.boatDocks
end

local function PlaceName()
  local sub = GetSubZoneText and GetSubZoneText() or ""
  local zone = GetZoneText and GetZoneText() or ""
  if sub ~= "" and sub ~= zone then return sub .. ", " .. zone end
  return zone
end

local function FindDock(cont, x, y, range)
  local best, bestD
  for _, d in ipairs(Docks()) do
    if d.cont == cont then
      local dist = math.sqrt((d.x - x) ^ 2 + (d.y - y) ^ 2)
      if dist <= (range or DOCK_MATCH) and (not bestD or dist < bestD) then best, bestD = d, dist end
    end
  end
  return best, bestD
end

local function GetDock(cont, x, y)
  local d = FindDock(cont, x, y)
  if d then return d end
  d = { cont = cont, x = x, y = y, name = PlaceName(), departures = {} }
  table.insert(Docks(), d)
  return d
end

-- Cycle time from the departures seen at a dock. A new gap is either one
-- cycle, several cycles (you missed some) or a shorter real cycle.
local function LearnCycle(d, t)
  local last = d.departures[#d.departures]
  if last then
    local gap = t - last
    if gap >= MIN_CYCLE then
      local P = d.period
      if not P then
        if gap <= MAX_CYCLE then d.period = gap end
      else
        local k = math.floor(gap / P + 0.5)
        if k >= 1 and math.abs(gap / k - P) <= 10 then
          d.period = (P * 3 + gap / k) / 4 -- settle slowly
        elseif gap < P - 10 and gap <= MAX_CYCLE then
          d.period = gap -- the real cycle is shorter than we thought
        end
      end
    end
  end
  table.insert(d.departures, t)
  while #d.departures > 10 do table.remove(d.departures, 1) end
end


---------------------------------------------------------------------------
-- Known timetables (WoW Forever). Each ship runs a fixed loop of P seconds;
-- per stop: name, continent, x, y (UnitPosition order), and when in the
-- loop it arrives and leaves. Taken from the transport paths that the
-- Forever addons NaowhForever and Guild Ledger publish (both agree within a
-- fraction of a second). Where on the loop a ship is right now isn't known
-- until one ride (or one departure Lumen saw earlier) sets its clock.
---------------------------------------------------------------------------
local SHIPS = {
  { name = "The Bravery", kind = "Boat", P = 486.155, stops = {
    { "Menethil Harbor", 0, -3709.5, -575.1, 43.530, 103.554 },
    { "Southshore", 0, -1102.6, -554.7, 245.597, 305.621 },
    { "Auberdine", 1, 6406.2, 823.1, 390.196, 450.219 } } },
  { name = "The Lady Mehley", kind = "Boat", P = 329.313, stops = {
    { "Menethil Harbor", 0, -3905.2, -585.8, 54.297, 114.325 },
    { "Theramore", 1, -4016.4, -4740.6, 217.967, 277.995 } } },
  { name = "The Moonspray", kind = "Boat", P = 316.251, stops = {
    { "Rut'theran Village", 1, 8533.7, 1025.1, 41.862, 101.875 },
    { "Auberdine", 1, 6594.4, 759.8, 206.420, 266.433 } } },
  { name = "Stormwind ferry", kind = "Boat", P = 247.081, stops = {
    { "Auberdine", 1, 6548.3, 942.2, 34.802, 94.825 },
    { "Stormwind Harbor", 0, -8654.5, 1344.4, 162.080, 222.103 } } },
  { name = "The Maiden's Fancy", kind = "Boat", P = 350.818, stops = {
    { "Ratchet", 1, -1005.6, -3841.6, 66.861, 126.887 },
    { "Booty Bay", 0, -14277.7, 582.9, 233.741, 293.768 } } },
  { name = "Feathermoon Ferry", kind = "Boat", P = 317.038, stops = {
    { "the Forgotten Coast", 1, -4347.8, 2444.4, 90.127, 150.150 },
    { "Feathermoon", 1, -4197.3, 3286.6, 287.026, 30.012 } } },
  { name = "Powderfuse ferry", kind = "Boat", P = 271.091, stops = {
    { "Steamwheedle Port", 1, -6932.6, -4950.8, 37.913, 97.936 },
    { "Powderfuse Port", 0, -8232.3, -5800.8, 174.415, 234.438 } } },
  { name = "The Iron Eagle", kind = "Zeppelin", P = 303.463, stops = {
    { "Grom'gol", 0, -12464.0, 231.6, 38.573, 98.603 },
    { "Orgrimmar", 1, 1360.9, -4631.3, 203.559, 263.589 } } },
  { name = "The Purple Princess", kind = "Zeppelin", P = 333.044, stops = {
    { "Grom'gol", 0, -12406.9, 211.8, 53.810, 113.840 },
    { "Undercity", 0, 2062.6, 235.3, 230.877, 290.907 } } },
  { name = "The Thundercaller", kind = "Zeppelin", P = 356.284, stops = {
    { "Orgrimmar", 1, 1318.1, -4658.0, 49.775, 109.793 },
    { "Undercity", 0, 2062.4, 293.0, 240.706, 300.725 } } },
  { name = "Dalaran zeppelin", kind = "Zeppelin", P = 358.672, stops = {
    { "Dalaran", 0, 544.8, 424.2, 85.102, 145.125 },
    { "Zephras Isle", 2991, 1848.3, 569.1, 252.637, 312.660 } } },
  { name = "Mulgore zeppelin", kind = "Zeppelin", P = 320.417, stops = {
    { "Mulgore", 1, -802.0, 366.5, 78.412, 138.436 },
    { "Zephras Isle", 2991, 1952.5, 1019.1, 222.196, 252.208 } } },
}
local KNOWN_MATCH = 120 -- yards from a timetable dock

-- Distance to a timetable stop. The two map APIs disagree on which axis
-- comes first, so either order counts.
local function StopDist(st, cont, x, y)
  if st[2] ~= cont then return math.huge end
  local a = math.sqrt((st[3] - x) ^ 2 + (st[4] - y) ^ 2)
  local b = math.sqrt((st[3] - y) ^ 2 + (st[4] - x) ^ 2)
  return math.min(a, b)
end

local function Anchors()
  ns.db.boatAnchors = ns.db.boatAnchors or {}
  return ns.db.boatAnchors
end

-- Set a ship's clock: it left stop i at time t.
local function SetAnchor(ship, i, t, src)
  Anchors()[ship.name] = { t = t - ship.stops[i][6], at = Now(), src = src }
end

-- A finished ride from (c1,x1,y1) at t1 to (c2,x2,y2) at t2: which ship was it?
local function MatchRide(c1, x1, y1, t1, c2, x2, y2, t2)
  local best, bi, bd
  for _, ship in ipairs(SHIPS) do
    local n = #ship.stops
    for i, st in ipairs(ship.stops) do
      local d1 = StopDist(st, c1, x1, y1)
      local d2 = StopDist(ship.stops[i % n + 1], c2, x2, y2)
      if d1 <= KNOWN_MATCH and d2 <= KNOWN_MATCH * 1.5 and (not bd or d1 + d2 < bd) then
        best, bi, bd = ship, i, d1 + d2
      end
    end
  end
  if not best then return end
  -- Departure and arrival each give the clock; average the two.
  local P = best.P
  local nxt = best.stops[bi % #best.stops + 1]
  local a = t1 - best.stops[bi][6]
  local b = t2 - nxt[5]
  b = b + math.floor((a - b) / P + 0.5) * P
  Anchors()[best.name] = { t = (a + b) / 2, at = Now(), src = "ride" }
  return best
end

---------------------------------------------------------------------------
-- Ride detection
---------------------------------------------------------------------------
local ride          -- { dock = d, start = t } while carried
local moving = 0    -- samples in a row that looked like being carried
local still = 0     -- seconds not carried while on a ride
local carried       -- { cont, x, y, t } the last spot we were carried to
local last          -- { cont, x, y, t }
local startPos      -- where the current run of "carried" samples began
local lastArrival   -- { dock = d, t = t } after a ride ends
local lastRide      -- { from = dock, to = dock, start = t, arrive = t } (this session)
local dbg = {}      -- last sample, for /lumen boats

-- A ride is only a guess until it ends: nothing is saved (and nothing is
-- said in chat) unless it lasted long enough, went far enough and kept the
-- steady speed of a boat.
local function OnDeparture(cont, x, y, t)
  ride = { cont = cont, x = x, y = y, start = t, name = PlaceName(),
    dock = FindDock(cont, x, y), minV = math.huge, maxV = 0, n = 0 }
  local bd
  for _, ship in ipairs(SHIPS) do
    for _, st in ipairs(ship.stops) do
      local dd = StopDist(st, cont, x, y)
      if dd <= KNOWN_MATCH and (not bd or dd < bd) then ride.known, bd = ship, dd end
    end
  end
end

local function OnArrival(cont, x, y, t)
  local r = ride
  ride = nil
  if not r then return end
  local trip = t - r.start
  local dist = (cont == r.cont) and math.sqrt((x - r.x) ^ 2 + (y - r.y) ^ 2) or math.huge
  local steady = r.n >= START_SAMPLES
  if trip < MIN_TRIP or dist < MIN_DIST or not steady then
    dbg.rejected = ("%s, %ds, %s yd, speed %.1f-%.1f"):format(r.name or "?", math.floor(trip),
      dist == math.huge and "other continent" or math.floor(dist), r.minV == math.huge and 0 or r.minV, r.maxV)
    return
  end
  local from = FindDock(r.cont, r.x, r.y)
  if not from then
    from = { cont = r.cont, x = r.x, y = r.y, name = r.name, departures = {} }
    table.insert(Docks(), from)
  end
  -- Stayed aboard since arriving here: that's how long it waits.
  if lastArrival and lastArrival.dock == from and r.start - lastArrival.t < 600 then
    from.wait = r.start - lastArrival.t
  end
  LearnCycle(from, r.start)
  local ship = MatchRide(r.cont, r.x, r.y, r.start, cont, x, y, t)
  local d = GetDock(cont, x, y)
  from.dest, from.trip = d.name, trip
  from.destCont, from.destX, from.destY = cont, x, y
  if ns.db.boatChat ~= false then
    ns.Print(("Boat %s -> %s noted: trip %s (%d departures seen%s)."):format(from.name or "?", d.name or "?",
      Clock(trip), #from.departures, from.period and (", every " .. Clock(from.period)) or ""))
    if ship then ns.Print(("That was %s: its clock is set, so every stop on its route now shows times."):format(ship.name)) end
  end
  d.lastArrival = t
  -- Same boat both ways: one cycle time for the pair of docks.
  if from.period and not d.period then d.period = from.period end
  if d.period and not from.period then from.period = d.period end
  -- There and back while staying aboard gives the cycle in one go:
  -- left d, sailed here (trip), waited, left here (r.start), sails back
  -- (trip again) and waits at d once more.
  if lastRide and lastRide.from == d and lastRide.to == from and r.start - lastRide.arrive < 600 then
    local waitHere = r.start - lastRide.arrive
    from.wait = from.wait or waitHere
    local P = (r.start - lastRide.start) + trip + (d.wait or waitHere)
    if P >= MIN_CYCLE and P <= MAX_CYCLE then
      if not from.period then from.period = P end
      if not d.period then d.period = P end
    end
  end
  lastRide = { from = from, to = d, start = r.start, arrive = t }
  lastArrival = { dock = d, t = t }
end

-- Are you moving by yourself? On a boat GetUnitSpeed can report the boat's
-- speed, so prefer IsPlayerMoving (your own input) where the client has it.
-- Returns nil when the client hides both answers: then Lumen can't tell a
-- boat from walking and doesn't guess (that guess made "boats" in Un'Goro).
local function SelfMoving(own)
  if IsPlayerMoving then
    local ok, v = pcall(IsPlayerMoving)
    if ok then
      v = Readable(v)
      if v ~= nil then return v and true or false end
    end
  end
  if own ~= nil then return own > 0 end
  return nil
end

local function Flag(fn, ...)
  if not fn then return false end
  local ok, v = pcall(fn, ...)
  if not ok then return false end
  v = Readable(v)
  return v and true or false
end

local function Sample()
  local cont, x, y = WorldPos()
  local t = GetTime()
  dbg.pos = cont and true or false
  if not cont then last = nil return end
  local own
  if GetUnitSpeed then
    local ok, v = pcall(GetUnitSpeed, "player")
    if ok then own = Readable(v) end
  end
  local selfMove = SelfMoving(own)
  local falling = Flag(IsFalling)
  local taxi = Flag(UnitOnTaxi, "player")
  local flying = Flag(IsFlying)
  local vehicle = Flag(UnitInVehicle, "player") or Flag(UnitUsingVehicle, "player")
  local swimming = Flag(IsSwimming)
  -- Mounted and moving on your own is never a boat; a passenger seat isn't
  -- one either. Own speed hidden and no IsPlayerMoving: don't guess.
  local excluded = taxi or flying or vehicle or falling or swimming or selfMove ~= false
  if last and last.cont == cont and not taxi and not flying and not vehicle then
    local dt = t - last.t
    local dist = math.sqrt((x - last.x) ^ 2 + (y - last.y) ^ 2)
    local speed = dt > 0 and dist / dt or 0
    dbg.speed, dbg.own, dbg.self, dbg.cont, dbg.x, dbg.y = speed, own or 0, selfMove, cont, x, y
    if dist > 80 then
      -- Teleport or loading screen: start over from here.
      moving = 0
    elseif speed >= MOVE_SPEED and not excluded then
      if moving == 0 then startPos = { cont = last.cont, x = last.x, y = last.y, minV = speed, maxV = speed } end
      startPos.minV = math.min(startPos.minV, speed)
      startPos.maxV = math.max(startPos.maxV, speed)
      if ride then
        ride.minV, ride.maxV, ride.n = math.min(ride.minV, speed), math.max(ride.maxV, speed), ride.n + 1
      end
      moving = moving + 1
      still = 0
      carried = { cont = cont, x = x, y = y }
      if not ride and moving >= START_SAMPLES then
        -- Walking or riding a mount speeds up and slows down; a boat doesn't.
        if (startPos.maxV - startPos.minV) / startPos.maxV <= MAX_JITTER then
          OnDeparture(startPos.cont, startPos.x, startPos.y, Now() - START_SAMPLES * SAMPLE)
          ride.minV, ride.maxV, ride.n = startPos.minV, startPos.maxV, moving
        else
          moving = 0
        end
      end
    else
      moving = 0
      -- Moving by yourself mid "ride" (walking, mounted): it wasn't a boat
      -- unless it was already long, since you can walk around on deck.
      if ride and selfMove and Now() - ride.start < MIN_TRIP then ride = nil end
      -- Not carried for a while (docked, whether you stay aboard or walk
      -- off): arrived where it last carried you.
      if ride then
        still = still + dt
        if still >= STOP_SECONDS then
          local c = carried or { cont = cont, x = x, y = y }
          OnArrival(c.cont, c.x, c.y, Now() - still)
          still, carried = 0, nil
        end
      end
    end
  elseif last and last.cont ~= cont then
    moving = 0 -- crossed to another continent mid trip: keep the ride
  end
  if taxi or flying or vehicle then ride = nil moving = 0 end
  last = { cont = cont, x = x, y = y, t = t }
end

---------------------------------------------------------------------------
-- Display
---------------------------------------------------------------------------
local f = CreateFrame("Frame", "LumenBoatTimer", UIParent)
f:SetSize(260, 40)
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(false)
f:Hide()
local text = f:CreateFontString(nil, "OVERLAY")
text:SetPoint("TOP")
text:SetJustifyH("CENTER")
text:SetShadowOffset(1, -1)
text:SetShadowColor(0, 0, 0, 1)
local hint = f:CreateTexture(nil, "BACKGROUND")
hint:SetAllPoints()
hint:SetColorTexture(0.5, 0.83, 1, 0.25)
hint:Hide()

f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving() end end)
f:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  ns.db.boatX, ns.db.boatY = self:GetCenter()
end)

local preview = 0
local function Place()
  local db = ns.db
  f:ClearAllPoints()
  if db.boatX and db.boatY then
    f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.boatX, db.boatY)
  else
    f:SetPoint("TOP", UIParent, "TOP", 0, -120)
  end
  text:SetFont(STANDARD_TEXT_FONT, db.boatSize or 14, "OUTLINE")
  local unlocked = not db.locked
  f:EnableMouse(unlocked)
  hint:SetShown(unlocked)
end
ns.PlaceBoatTimer = function() Place() preview = GetTime() + 8 end

-- The dock whose boat sails to d (the other end of the route), if learned.
local function SourceFor(d)
  for _, e in ipairs(Docks()) do
    if e ~= d and e.destCont and e.trip and FindDock(e.destCont, e.destX, e.destY) == d then return e end
  end
end

-- The first time t0 + k * P that is still ahead (k may be 0 or more).
local function NextAfter(t0, P, now)
  return t0 + math.ceil((now - t0) / P) * P
end

local function Line(d, now)
  local src = SourceFor(d)
  local dest = (d.dest and ("Boat to " .. d.dest)) or (src and src.name and ("Boat to " .. src.name)) or "Boat"
  if ride and ride.dock == d and Now() - ride.start >= MIN_TRIP then return dest .. ": |cff40ff40on its way|r" end
  local P = d.period or (src and src.period)
  if not P then
    return dest .. ": |cff8a8a8aride it there and back once (staying aboard) to learn its times|r"
  end
  -- Next departure from here: seen here, or worked out from the other end.
  local dep, depGuess
  if #d.departures > 0 then dep = NextAfter(d.departures[#d.departures], P, now) end
  -- Next arrival here: it left the other end and takes "trip" to get here.
  local arr
  if src and #src.departures > 0 then
    arr = NextAfter(src.departures[#src.departures] + src.trip, P, now)
  elseif dep and d.wait then
    arr = NextAfter(dep - d.wait, P, now)
  end
  if not dep and arr then dep, depGuess = arr + (d.wait or 45), not d.wait end
  if not dep then return dest .. ": |cff8a8a8aride it from here once more to learn its times|r" end
  local leaves = dep - now
  local s = dest .. ":"
  if arr and arr < dep then
    s = s .. "  arrives in |cffffd100" .. Clock(arr - now) .. "|r"
  elseif d.wait or arr then
    s = s .. "  |cff40ff40at the dock now|r"
  end
  s = s .. "   leaves in |cffffd100" .. (depGuess and "~" or "") .. Clock(math.max(0, leaves)) .. "|r"
  return s
end


-- No clock for a ship yet: a departure Lumen saw at one of its docks earlier
-- sets it too.
local function AnchorFromLearned(ship)
  for _, d in ipairs(Docks()) do
    if #d.departures > 0 then
      for i, st in ipairs(ship.stops) do
        if StopDist(st, d.cont, d.x, d.y) <= KNOWN_MATCH then
          SetAnchor(ship, i, d.departures[#d.departures], "seen")
          return Anchors()[ship.name]
        end
      end
    end
  end
end

-- Lines for timetable docks near you; also returns whether any matched.
local function KnownLines(cont, x, y, now, lines)
  local range = math.max(ns.db.boatRange or 300, KNOWN_MATCH)
  local any = false
  for _, ship in ipairs(SHIPS) do
    local n = #ship.stops
    for i, st in ipairs(ship.stops) do
      if StopDist(st, cont, x, y) <= range then
        any = true
        local dest = ship.kind .. " to " .. ship.stops[i % n + 1][1]
        local an = Anchors()[ship.name] or AnchorFromLearned(ship)
        if ride and ride.known == ship and now - ride.start >= MIN_TRIP then
          lines[#lines + 1] = dest .. ": |cff40ff40on its way|r"
        elseif not an then
          lines[#lines + 1] = dest .. ": every " .. Clock(ship.P) .. "  |cff8a8a8a(ride it once to set its clock)|r"
        else
          local P = ship.P
          local arr = NextAfter(an.t + st[5], P, now)
          local dep = NextAfter(an.t + st[6], P, now)
          local s = dest .. ":"
          if dep < arr then
            s = s .. "  |cff40ff40at the dock now|r"
          else
            s = s .. "  arrives in |cffffd100" .. Clock(arr - now) .. "|r"
          end
          lines[#lines + 1] = s .. "   leaves in |cffffd100" .. Clock(dep - now) .. "|r"
        end
      end
    end
  end
  return any
end

local function Update()
  local db = ns.db
  if not db then return end
  if db.boatTimer == false then f:Hide() return end
  local lines = {}
  local cont, x, y = WorldPos()
  local now = Now()
  if cont then
    KnownLines(cont, x, y, now, lines)
    for _, d in ipairs(Docks()) do
      local isKnown = false
      for _, ship in ipairs(SHIPS) do
        for _, st in ipairs(ship.stops) do
          if StopDist(st, d.cont, d.x, d.y) <= KNOWN_MATCH then isKnown = true end
        end
      end
      if not isKnown and (d.dest or SourceFor(d)) and d.cont == cont and math.sqrt((d.x - x) ^ 2 + (d.y - y) ^ 2) <= (db.boatRange or 300) then
        lines[#lines + 1] = Line(d, now)
      end
    end
  end
  if #lines == 0 and (GetTime() < preview or not db.locked) then
    lines[1] = "Boat to Somewhere:  leaves in |cffffd1001:23|r   arrives in |cffffd1000:41|r"
  end
  if #lines == 0 then f:Hide() return end
  text:SetText(table.concat(lines, "\n"))
  f:SetSize(math.max(200, (text:GetStringWidth() or 200) + 16), (text:GetStringHeight() or 16) + 8)
  f:Show()
end

function ns.DebugBoats()
  local P = function(...) ns.Print(...) end
  P(("Boats: position %s, continent %s, at %s, %s; moving %.1f yd/s (own %.1f, walking %s)"):format(
    tostring(dbg.pos), tostring(dbg.cont), tostring(dbg.x and math.floor(dbg.x)), tostring(dbg.y and math.floor(dbg.y)),
    dbg.speed or 0, dbg.own or 0, tostring(dbg.self)))
  P(ride and ("Maybe on a boat from " .. (ride.name or "?") .. " for " .. Clock(Now() - ride.start)) or "Not on a boat right now.")
  if dbg.rejected then P("Last ride ignored (too short, too close or uneven speed): " .. dbg.rejected) end
  for _, ship in ipairs(SHIPS) do
    local an = Anchors()[ship.name]
    if an then
      P(("  %s: every %s, clock set by a %s %s ago"):format(ship.name, Clock(ship.P),
        an.src == "ride" and "ride" or "departure seen", Clock(Now() - (an.at or Now()))))
    end
  end
  local docks = Docks()
  if #docks == 0 then P("No docks learned yet: ride a boat once.") end
  local cont, x, y = WorldPos()
  for _, d in ipairs(docks) do
    local dist = (cont == d.cont and x) and math.floor(math.sqrt((d.x - x) ^ 2 + (d.y - y) ^ 2)) or nil
    P(("  %s -> %s: %d departures, cycle %s, trip %s, wait %s%s"):format(d.name or "?", d.dest or "?",
      #d.departures, d.period and Clock(d.period) or "?", d.trip and Clock(d.trip) or "?",
      d.wait and Clock(d.wait) or "?", dist and (", " .. dist .. " yd away") or ""))
  end
end

function ns.ResetBoatTimes()
  ns.db.boatDocks = {}
  ns.db.boatAnchors = {}
  ride, lastArrival = nil, nil
  Update()
  ns.Print("Boat times forgotten.")
end

-- Docks learned before 2026-12-18 may be from walking or mounts; start clean once.
local function Migrate()
  local db = ns.db
  if db and not db.boatDocksV2 then
    db.boatDocks, db.boatDocksV2 = {}, true
  end
end

local ticker = CreateFrame("Frame")
local acc, uacc = 0, 0
ticker:SetScript("OnUpdate", function(_, dt)
  if not ns.db or ns.db.boatTimer == false then return end
  acc, uacc = acc + dt, uacc + dt
  if acc >= SAMPLE then acc = 0 ns.SafeCall("boat detection", Sample) end
  if uacc >= 1 then uacc = 0 Update() end
end)
ticker:RegisterEvent("PLAYER_ENTERING_WORLD")
ticker:SetScript("OnEvent", function()
  if ns.db then Migrate() Place() end
  last, moving = nil, 0
end)
if ns.ApplyLock then
  hooksecurefunc(ns, "ApplyLock", function() if ns.db then Place() Update() end end)
end

-- For the hover tooltip (Bindings.lua): are you being carried by a boat now?
function ns.OnBoat() return ride ~= nil end
