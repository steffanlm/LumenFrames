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

local function NewStats() return { total = 0, over = 0, casts = 0, unmeasured = 0, start = GetTime(),
  seen = 0, noSpell = 0, noHealth = 0, noAmount = 0, noLand = 0 } end
local fight, session = NewStats(), NewStats()
local missing = {}   -- GUID -> last readable missing health
local landing = {}   -- GUID -> { t = when your heal landed, spell = name, missing = before }
local sentTarget
local function GUIDOf(u) return u and Readable(UnitGUID(u)) end
local function Both(k) fight[k], session[k] = fight[k] + 1, session[k] + 1 end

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
  local g = GUIDOf(unit)
  if not g then return end
  local hp, max = Readable(UnitHealth(unit)), Readable(UnitHealthMax(unit))
  if type(hp) == "number" and type(max) == "number" then missing[g] = max - hp else missing[g] = nil end
end

local function Short(v)
  if v >= 10000 then return ("%.1fk"):format(v / 1000) end
  return tostring(math.floor(v + 0.5))
end

local function Line(t, label)
  if t.casts == 0 and t.unmeasured == 0 then
    if t.noSpell > 0 then
      return label .. (": no heals measured. %d of your casts had their spell hidden by the game."):format(t.noSpell)
    end
    return label .. ": no heals of yours measured."
  end
  local pct = t.total > 0 and (t.over / t.total * 100) or 0
  local s = ("%s: %s healed, %s overheal (|cffffd100%d%%|r) over %d heals"):format(label,
    Short(t.total), Short(t.over), math.floor(pct + 0.5), t.casts)
  if t.unmeasured > 0 then
    local why = {}
    if t.noHealth > 0 then why[#why + 1] = t.noHealth .. " health hidden" end
    if t.noAmount > 0 then why[#why + 1] = t.noAmount .. " heal number hidden" end
    if t.noLand > 0 then why[#why + 1] = t.noLand .. " no heal number seen" end
    s = s .. (", |cff8a8a8a%d not measurable (%s)|r"):format(t.unmeasured, table.concat(why, ", "))
  end
  return s .. "."
end

function ns.OverhealReport()
  ns.Print(Line(fight, "Last fight"))
  ns.Print(Line(session, "This session"))
  if ns.overhealFromLog then
    ns.Print("|cff8a8a8aExact numbers from your Combat Log chat tab: all your heals, HoT ticks included.|r")
  else
    ns.Print("|cff8a8a8aEstimate from your direct heals only. For exact numbers keep a Combat Log chat tab open (it can sit behind General).|r")
  end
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
    fight = NewStats()
  elseif event == "PLAYER_REGEN_ENABLED" then
    if db.overhealChat ~= false and (fight.casts > 0 or fight.unmeasured > 0 or fight.noSpell > 0)
      and GetTime() - fight.start > 3 then
      ns.Print(Line(fight, "Fight"))
    end
  elseif event == "UNIT_HEALTH" then
    -- Keep the last readable "missing health" for everyone. A heal that just
    -- landed updates health right after its number, so skip that moment.
    local g = GUIDOf(unit)
    local l = g and landing[g]
    if not (l and GetTime() - l.t < 0.4) then Snapshot(unit) end
  elseif ns.overhealFromLog then
    return -- the Combat Log tab gives exact numbers; skip the estimate below
  elseif event == "UNIT_SPELLCAST_SENT" then
    sentTarget = Readable(a2)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local click = ns.lastClickCast
    local fresh = click and GetTime() - (click.t or 0) < 2
    local name = SpellName(a3)
    if not name then
      if fresh then name = click.spell else Both("noSpell") return end
    end
    if not DIRECT[name] then return end
    Both("seen")
    local u = (fresh and click.spell == name and click.unit)
      or UnitByName(sentTarget) or (UnitExists("target") and Readable(UnitIsFriend("player", "target")) and "target") or "player"
    if fresh then ns.lastClickCast = nil end
    local g = GUIDOf(u)
    if not g then Both("unmeasured") Both("noHealth") return end
    -- The last reading from before the heal; read now only if there's none.
    if missing[g] == nil then Snapshot(u) end
    local l = { t = GetTime(), spell = name, missing = missing[g] }
    landing[g] = l
    -- Heals with a travel time land a moment later; give it a second.
    C_Timer.After(1.2, function()
      if landing[g] == l and not l.done then
        Both("unmeasured") Both("noLand")
        landing[g] = nil
      end
    end)
  elseif event == "UNIT_COMBAT" then
    if Readable(a2) ~= "HEAL" then return end
    local g = GUIDOf(unit)
    local l = g and landing[g]
    if not l or l.done or GetTime() - l.t > 1.1 then return end
    l.done = true
    landing[g] = nil
    local amount = Readable(a4)
    local miss = l.missing
    if type(amount) ~= "number" then Both("unmeasured") Both("noAmount") return end
    if type(miss) ~= "number" then Both("unmeasured") Both("noHealth") return end
    local over = math.max(0, amount - math.max(0, miss))
    for _, t in ipairs({ fight, session }) do
      t.total, t.over, t.casts = t.total + amount, t.over + over, t.casts + 1
    end
    C_Timer.After(0.5, function() if UnitExists(unit) then Snapshot(unit) end end)
  end
end)

---------------------------------------------------------------------------
-- Exact numbers from the Combat Log chat tab. The game itself prints
-- "Your Holy Binding healed You 66 Holy. (343 Overhealed)" there; Lumen
-- reads those lines as they're added (it never registers the combat log
-- event itself, which Forever blocks). Needs a Combat Log tab that shows
-- your own actions; English client text.
---------------------------------------------------------------------------
local function Num(v) return tonumber((v or ""):gsub("[^%d]", "")) end
local function Plain(t)
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  t = t:gsub("|H.-|h(.-)|h", "%1")
  return t
end
local function FromLog(_, text)
  local db = ns.db
  if not db or db.overheal == false then return end
  text = Readable(text)
  if type(text) ~= "string" or not text:find("Overheal", 1, true) and not text:find("heal", 1, true) then return end
  local t = Plain(text)
  local spell, rest = t:match("^Your (.-) critically healed (.+)$")
  if not spell then spell, rest = t:match("^Your (.-) healed (.+)$") end
  if not spell then return end
  local eff = Num(rest:match("([%d,%.]+) %a+%.") or rest:match("([%d,%.]+)"))
  if not eff then return end
  local over = Num(rest:match("%(([%d,%.]+) [Oo]verheal")) or 0
  ns.overhealFromLog = true
  for _, s in ipairs({ fight, session }) do
    s.total, s.over, s.casts = s.total + eff + over, s.over + over, s.casts + 1
  end
end

local hooked = {}
local function HookFrames()
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local f = _G["ChatFrame" .. i]
    if f and not hooked[f] and f.AddMessage then
      hooked[f] = true
      hooksecurefunc(f, "AddMessage", FromLog)
    end
  end
  local cl = _G.COMBATLOG
  if cl and not hooked[cl] and cl.AddMessage then
    hooked[cl] = true
    hooksecurefunc(cl, "AddMessage", FromLog)
  end
end
local hk = CreateFrame("Frame")
hk:RegisterEvent("PLAYER_LOGIN")
hk:RegisterEvent("ADDON_LOADED")
hk:SetScript("OnEvent", function() pcall(HookFrames) end)
