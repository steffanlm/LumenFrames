-- Lumen Frames: overheal stats.
-- The game won't give addons the combat log here, so Lumen builds this from
-- your own direct heals: when one of your heals lands on someone, the heal
-- number the game reports (UNIT_COMBAT) is compared with how much health
-- they were missing just before. Whatever didn't fit is overheal.
-- Approximate by nature: HoT ticks and heals the game hides in combat are
-- not counted (the summary says how many it couldn't measure).
local _, ns = ...
local function Readable(v) if ns.Readable then return ns.Readable(v) end return v end

local DIRECT = {}
for _, n in ipairs({ "Heal", "Lesser Heal", "Greater Heal", "Flash Heal", "Binding Heal", "Holy Light",
  "Flash of Light", "Holy Shock", "Healing Wave", "Lesser Healing Wave", "Healing Touch", "Regrowth",
  "Swiftmend", "Nourish", "Penance", "Desperate Prayer", "Lay on Hands", "Riptide", "Healing Surge",
  "Holy Word: Serenity", "Word of Glory" }) do DIRECT[n] = true end

local fight = { total = 0, over = 0, casts = 0, unmeasured = 0, start = 0 }
local session = { total = 0, over = 0, casts = 0, unmeasured = 0 }
local missing = {}   -- unit token -> last readable missing health
local landing = {}   -- unit token -> { t = when your heal landed, spell = name }
local sentTarget

local function SpellName(id)
  id = Readable(id)
  if not id then return end
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok then return Readable(n) end
  end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function UnitByName(name)
  if not name then return end
  local list = { "player", "target" }
  if IsInRaid and IsInRaid() then for i = 1, 40 do list[#list + 1] = "raid" .. i end
  else for i = 1, 4 do list[#list + 1] = "party" .. i end end
  for _, u in ipairs(list) do
    if UnitExists(u) then
      local n = Readable(UnitName(u))
      if n and (n == name or name:match("^([^-]+)") == n) then return u end
    end
  end
end

local function Snapshot(unit)
  local hp, max = Readable(UnitHealth(unit)), Readable(UnitHealthMax(unit))
  if hp and max then missing[unit] = max - hp else missing[unit] = nil end
end

local function Short(v)
  if v >= 10000 then return ("%.1fk"):format(v / 1000) end
  return tostring(math.floor(v + 0.5))
end

local function Line(t, label)
  if t.casts == 0 and t.unmeasured == 0 then return label .. ": no heals of yours measured." end
  local pct = t.total > 0 and (t.over / t.total * 100) or 0
  local s = ("%s: %s healed, %s overheal (|cffffd100%d%%|r) over %d heals"):format(label,
    Short(t.total), Short(t.over), math.floor(pct + 0.5), t.casts)
  if t.unmeasured > 0 then s = s .. (", |cff8a8a8a%d not measurable|r"):format(t.unmeasured) end
  return s .. "."
end

function ns.OverhealReport()
  ns.Print(Line(fight, "Last fight"))
  ns.Print(Line(session, "This session"))
  ns.Print("|cff8a8a8aOnly your direct heals; HoT ticks and heals hidden by the game aren't counted.|r")
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("UNIT_HEALTH")
ev:RegisterEvent("UNIT_COMBAT")
ev:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
ev:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
ev:SetScript("OnEvent", function(_, event, unit, a2, a3, a4)
  local db = ns.db
  if not db or db.overheal == false then return end
  if event == "PLAYER_REGEN_DISABLED" then
    fight = { total = 0, over = 0, casts = 0, unmeasured = 0, start = GetTime() }
  elseif event == "PLAYER_REGEN_ENABLED" then
    if db.overhealChat ~= false and (fight.casts > 0 or fight.unmeasured > 0) and GetTime() - fight.start > 3 then
      ns.Print(Line(fight, "Fight"))
    end
  elseif event == "UNIT_HEALTH" then
    -- Keep the last readable "missing health" for everyone. A heal that just
    -- landed updates health right after its number, so skip that moment.
    local l = landing[unit]
    if not (l and GetTime() - l.t < 0.4) then Snapshot(unit) end
  elseif event == "UNIT_SPELLCAST_SENT" then
    sentTarget = Readable(a2)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local name = SpellName(a3)
    if not name and ns.pendingCast and GetTime() - (ns.pendingCast.t or 0) < 2 then name = ns.pendingCast.spell end
    if not name or not DIRECT[name] then return end
    local u = (ns.pendingCast and GetTime() - (ns.pendingCast.t or 0) < 2 and ns.pendingCast.unit)
      or UnitByName(sentTarget) or (UnitExists("target") and "target") or "player"
    landing[u] = { t = GetTime(), spell = name, missing = missing[u] }
    -- Heals with a travel time land a moment later; give it a second.
    C_Timer.After(1.2, function()
      local l = landing[u]
      if l and l.t and GetTime() - l.t >= 1.1 and not l.done then
        fight.unmeasured, session.unmeasured = fight.unmeasured + 1, session.unmeasured + 1
        landing[u] = nil
      end
    end)
  elseif event == "UNIT_COMBAT" then
    local l = landing[unit]
    if not l or l.done or GetTime() - l.t > 1.1 then return end
    if Readable(a2) ~= "HEAL" then return end
    l.done = true
    landing[unit] = nil
    local amount = Readable(a4)
    local miss = l.missing
    if not amount or not miss then
      fight.unmeasured, session.unmeasured = fight.unmeasured + 1, session.unmeasured + 1
      return
    end
    local over = math.max(0, amount - math.max(0, miss))
    for _, t in ipairs({ fight, session }) do
      t.total, t.over, t.casts = t.total + amount, t.over + over, t.casts + 1
    end
    C_Timer.After(0.5, function() Snapshot(unit) end)
  end
end)
