-- Lumen Frames: your own debuffs on enemies, tracked without the aura API.
--
-- In combat this client refuses addon aura reads on enemies ("Auras cannot be
-- accessed when secret while tainted"). As a fallback we track what YOU put on
-- the target ourselves:
--  1. the combat log, if this client still gives it to addons (exact);
--  2. else your own successful casts of harmful spells on your target, with the
--     duration learned earlier (seen when aura reads worked) or read from the
--     spell's tooltip ("over 18 sec", "for 30 sec").
-- The target frame uses this only when the real aura read is refused.
local _, ns = ...
local Readable = ns.Readable

local T = { byGUID = {}, source = "none", cleuOK = false, cleuSeen = 0, castSeen = 0 }
ns.DebuffTracker = T

local function Now() return GetTime() end

local function GUIDOf(unit)
  local ok, g = pcall(UnitGUID, unit)
  return ok and Readable(g) or nil
end

-- Key for the current target: its GUID when readable, else a per-target token.
local targetToken = 0
local function TargetKey()
  return GUIDOf("target") or ("target#" .. targetToken)
end

---------------------------------------------------------------------------
-- Durations
---------------------------------------------------------------------------
local function Learned()
  local db = ns.db
  if not db then return {} end
  db.learnedDebuffDur = db.learnedDebuffDur or {}
  return db.learnedDebuffDur
end

local descCache = {}
local function DurationFromText(id)
  if descCache[id] ~= nil then return descCache[id] or nil end
  local text
  if C_Spell and C_Spell.GetSpellDescription then
    local ok, t = pcall(C_Spell.GetSpellDescription, id)
    text = ok and Readable(t) or nil
  elseif GetSpellDescription then
    local ok, t = pcall(GetSpellDescription, id)
    text = ok and Readable(t) or nil
  end
  local d
  if type(text) == "string" then
    local n, unit = text:match("over (%d+%.?%d*) (%a+)")
    if not n then n, unit = text:match("for (%d+%.?%d*) (%a+)") end
    n = tonumber(n)
    if n and unit then
      if unit:find("^min") then n = n * 60 elseif not unit:find("^sec") then n = nil end
    end
    d = n
  end
  descCache[id] = d or false
  return d
end

-- Total damage from the tooltip: "Causes 1,234 Shadow damage over 18 sec".
local dmgCache = {}
local function DamageFromText(id)
  if dmgCache[id] ~= nil then return dmgCache[id] or nil end
  local text
  if C_Spell and C_Spell.GetSpellDescription then
    local ok, t = pcall(C_Spell.GetSpellDescription, id)
    text = ok and Readable(t) or nil
  end
  local d
  if type(text) == "string" then
    local n = text:match("(%d[%d,%.]*) %a* ?damage over") or text:match("(%d[%d,%.]*) damage over")
    if n then d = tonumber((n:gsub("[,%.]", ""))) end
  end
  dmgCache[id] = d or false
  return d
end
-- Tooltip numbers change with gear and talents; read them fresh now and then.
C_Timer.NewTicker(60, function() wipe(dmgCache) wipe(descCache) end)
T.DamageFor = DamageFromText

-- Total healing from the tooltip: "Heals the target for 1,234 over 15 sec",
-- "restores 1,234 health over 12 sec".
local healCache = {}
function T.HealFor(id, dur)
  local c = healCache[id]
  if c == nil then
    local text
    if C_Spell and C_Spell.GetSpellDescription then
      local ok, t = pcall(C_Spell.GetSpellDescription, id)
      text = ok and Readable(t) or nil
    end
    c = false
    if type(text) == "string" then
      local function Num(n) return n and tonumber((n:gsub("[,%.]", ""))) end
      -- Total over the duration: "Heals 300 damage over 15 sec", "300 health over 15 sec".
      local total = Num(text:match("[Hh]eal[%a]* [%a ]-for (%d[%d,%.]*) [%a ]-over")
        or text:match("(%d[%d,%.]*) health over") or text:match("[Hh]eal[%a]* (%d[%d,%.]*) [%a ]-over")
        or text:match("(%d[%d,%.]*) [%a ]-over %d"))
      if total then
        c = { total = total }
      else
        -- Per tick: "Heals for 45 every 3 sec for 15 sec", "restoring 20 health every 2 sec".
        local tick, iv = text:match("(%d[%d,%.]*) [%a ]-every (%d+%.?%d*) sec")
        local len = text:match("every %d+%.?%d* sec[%a ]- for (%d+%.?%d*) sec")
        tick, iv = Num(tick), tonumber(iv)
        if tick and iv and iv > 0 then c = { tick = tick, iv = iv, len = tonumber(len) } end
      end
    end
    healCache[id] = c
  end
  if not c then return nil end
  if c.total then return c.total end
  local d = c.len or dur
  if d and d > 0 then return c.tick * d / c.iv end
  return nil
end
C_Timer.NewTicker(60, function() wipe(healCache) end)

-- Seconds between ticks: "every 3 sec" in the tooltip, else 3 (most HoTs).
local tickCache = {}
function T.TickFor(id)
  if tickCache[id] then return tickCache[id] end
  local iv = 3
  if C_Spell and C_Spell.GetSpellDescription then
    local ok, t = pcall(C_Spell.GetSpellDescription, id)
    t = ok and Readable(t) or nil
    local n = type(t) == "string" and t:match("every (%d+%.?%d*) sec")
    if n and tonumber(n) and tonumber(n) > 0 then iv = tonumber(n) end
  end
  tickCache[id] = iv
  return iv
end

local function DurationFor(id)
  return Learned()[id] or DurationFromText(id)
end

local function IsHarmful(id)
  if C_Spell and C_Spell.IsSpellHarmful then
    local ok, v = pcall(C_Spell.IsSpellHarmful, id)
    v = ok and Readable(v)
    if v ~= nil then return v end
  end
  if IsHarmfulSpell then
    local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
    local ok, v = pcall(IsHarmfulSpell, name or id)
    v = ok and Readable(v)
    if v ~= nil then return v and true or false end
  end
  return nil
end

-- While aura reads work (out of combat, or on clients that allow them),
-- remember how long each of your debuffs lasts.
function T.Learn(unit)
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  local L = Learned()
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL|PLAYER")
    if not ok or not a then break end
    local id, dur = Readable(a.spellId), Readable(a.duration)
    if id and dur and dur > 0 then L[id] = dur end
  end
end

---------------------------------------------------------------------------
-- Store
---------------------------------------------------------------------------
local function Changed()
  if ns.targetFrame and ns.UpdateAuras then ns.UpdateAuras(ns.targetFrame) end
  if ns.totFrame and ns.totFrame.unit and UnitExists(ns.totFrame.unit) and ns.UpdateAuras then
    ns.UpdateAuras(ns.totFrame)
  end
end

local function Put(key, id, dur)
  if not key or not id then return end
  local list = T.byGUID[key]
  if not list then list = {}; T.byGUID[key] = list end
  local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
  list[id] = { id = id, start = Now(), dur = dur or 0, icon = Readable(icon) or icon, total = DamageFromText(id) }
  if dur and dur > 0 then C_Timer.After(dur + 0.1, Changed) end
  Changed()
end

local function Remove(key, id)
  local list = key and T.byGUID[key]
  if list and list[id] then list[id] = nil; Changed() end
end

-- Your active debuffs on a unit, soonest to expire last. Used by Auras.lua.
function T.Get(unit)
  local key = unit == "target" and TargetKey() or GUIDOf(unit)
  local list = key and T.byGUID[key]
  if not list then return nil end
  local out, now = {}, Now()
  for id, e in pairs(list) do
    if e.dur > 0 and now > e.start + e.dur then list[id] = nil else out[#out + 1] = e end
  end
  table.sort(out, function(a, b) return a.start < b.start end)
  return out
end

---------------------------------------------------------------------------
-- Sources
---------------------------------------------------------------------------
local f = CreateFrame("Frame")

local function OnCLEU()
  local ok, _, sub, _, srcGUID, _, _, _, dstGUID, _, _, _, id, _, _, auraType =
    pcall(CombatLogGetCurrentEventInfo)
  if not ok then return end
  srcGUID, sub, dstGUID, id = Readable(srcGUID), Readable(sub), Readable(dstGUID), Readable(id)
  if not (sub and srcGUID and dstGUID) then return end
  T.cleuSeen = T.cleuSeen + 1
  T.source = "combat log"
  if sub == "UNIT_DIED" or sub == "UNIT_DESTROYED" then
    if T.byGUID[dstGUID] then T.byGUID[dstGUID] = nil; Changed() end
    return
  end
  if srcGUID ~= UnitGUID("player") or not id or Readable(auraType) ~= "DEBUFF" then return end
  if sub == "SPELL_AURA_APPLIED" or sub == "SPELL_AURA_REFRESH" or sub == "SPELL_AURA_APPLIED_DOSE" then
    Put(dstGUID, id, DurationFor(id))
  elseif sub == "SPELL_AURA_REMOVED" then
    Remove(dstGUID, id)
  end
end

---------------------------------------------------------------------------
-- Your HoTs on friends (fallback when the game refuses friendly aura reads
-- in combat). Stored per unit token: party1, player, target, ...
---------------------------------------------------------------------------
T.hots = {}
T.hotStats = { casts = 0, tracked = 0 }

local function IsHelpful(id)
  if C_Spell and C_Spell.IsSpellHelpful then
    local ok, v = pcall(C_Spell.IsSpellHelpful, id)
    v = ok and Readable(v)
    if v ~= nil then return v end
  end
  return IsHarmful(id) == false
end

function T.LearnHoTs(unit)
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  local L = Learned()
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL|PLAYER")
    if not ok or not a then break end
    local id, dur = Readable(a.spellId), Readable(a.duration)
    if id and dur and dur > 0 and dur <= 3600 then L[id] = dur end
  end
end

local function SameUnit(a, b)
  local ok, v = pcall(UnitIsUnit, a, b)
  return ok and Readable(v) == true
end

-- Who did that heal go to? A hovered Lumen frame (click casting), else your
-- friendly target, else yourself.
local function HealTarget()
  local hb = ns.hoverBtn
  if hb and hb.unit and UnitExists(hb.unit) then return hb.unit end
  if UnitExists("target") and Readable(UnitCanAttack("player", "target")) == false then return "target" end
  return "player"
end

local TOKENS = { "player", "target", "party1", "party2", "party3", "party4" }
-- HoTs and buff snapshots are kept per player (GUID), so the target frame
-- shows the right ones after you switch targets in combat. Without a
-- readable GUID they fall back to the unit token.
local function Key(unit) return GUIDOf(unit) or unit end
T.Key = Key
local function PutHoT(unit, id, dur)
  local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(id)
  local e = { id = id, start = Now(), dur = dur, icon = Readable(icon) or icon }
  local g = GUIDOf(unit)
  if g then
    T.hots[g] = T.hots[g] or {}
    T.hots[g][id] = e
  else
    -- Store under every token that is the same unit (party1 may also be your target).
    for _, tok in ipairs(TOKENS) do
      if tok == unit or SameUnit(tok, unit) then
        T.hots[tok] = T.hots[tok] or {}
        T.hots[tok][id] = e
      end
    end
  end
  T.hotStats.tracked = T.hotStats.tracked + 1
  C_Timer.After(dur + 0.1, function() if ns.RefreshAll then ns.RefreshAll() end end)
  if ns.RefreshAll then ns.RefreshAll() end
end

-- Out of combat we can read every buff; remember them, so long buffs like
-- Power Word: Fortitude (yours or someone else's) stay visible in combat.
T.snap = {}
function T.Snapshot(unit)
  if InCombatLockdown() or not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  local list, now = {}, Now()
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok then return end
    if not a then break end
    local id, dur, exp = Readable(a.spellId), Readable(a.duration), Readable(a.expirationTime)
    if id then
      local mine = (Readable(a.isFromPlayerOrPlayerPet) == true or Readable(a.sourceUnit) == "player")
        and ns.KnownSpell(id, Readable(a.name)) -- the caster flag alone isn't reliable on Forever
      local e = { id = id, icon = Readable(a.icon) or a.icon, mine = mine, dur = 0, start = now }
      if dur and exp and dur > 0 then e.start, e.dur = exp - dur, dur end
      list[#list + 1] = e
    end
  end
  T.snap[Key(unit)] = list
end

-- Buffs to show when the game refuses the real read: the snapshot from
-- before combat plus what you cast since. all = false: only yours.
function T.GetHoTs(unit, all)
  local out, seen, now = {}, {}, Now()
  local key = Key(unit)
  local list = T.hots[key] or (key ~= unit and T.hots[unit]) or nil
  if list then
    for id, e in pairs(list) do
      if now > e.start + e.dur then list[id] = nil else out[#out + 1] = e; seen[id] = true end
    end
  end
  for _, e in ipairs(T.snap[key] or {}) do
    local alive = e.dur == 0 or now < e.start + e.dur
    if alive and not seen[e.id] and (all or e.mine) then out[#out + 1] = e; seen[e.id] = true end
  end
  if #out == 0 then return nil end
  -- Timed ones (HoTs) first, soonest to run out first; permanent ones last.
  table.sort(out, function(a, b)
    local ea = a.dur > 0 and a.start + a.dur or math.huge
    local eb = b.dur > 0 and b.start + b.dur or math.huge
    return ea < eb
  end)
  return out
end

local function OnHealCast(id, unit)
  if not IsHelpful(id) then return end
  local dur = DurationFor(id)
  if not dur or dur <= 0 or dur > 3600 then return end -- not a HoT or buff with a duration
  T.hotStats.casts = T.hotStats.casts + 1
  PutHoT(unit or HealTarget(), id, dur)
end

-- Click casting on a Lumen frame tells us the spell and the unit even when
-- the game hides the spell id of the cast (Bindings.lua fills this in).
local nameToId = {}
local function IdFromName(name)
  if not name then return nil end
  if nameToId[name] then return nameToId[name] end
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, name)
    local id = ok and info and Readable(info.spellID)
    if id then nameToId[name] = id return id end
  end
end
T.IdFromName = IdFromName

local function OnCast(unit, _, spellID)
  if unit == "player" then
    local id = Readable(spellID)
    local pc = ns.pendingCast
    local fresh = pc and GetTime() - pc.t < 2
    if id then
      -- Known spell: if it's the one you just clicked, use that frame's unit.
      OnHealCast(id, (fresh and IdFromName(pc.spell) == id) and pc.unit or nil)
    elseif fresh then
      T.hotStats.hidden = (T.hotStats.hidden or 0) + 1
      local cid = IdFromName(pc.spell)
      if cid then
        T.hotStats.byClick = (T.hotStats.byClick or 0) + 1
        OnHealCast(cid, pc.unit)
      end
    else
      T.hotStats.hidden = (T.hotStats.hidden or 0) + 1
    end
    if fresh then ns.pendingCast = nil end
  end
  if unit ~= "player" or T.cleuOK then return end
  local id = Readable(spellID)
  if not id then return end
  T.castSeen = T.castSeen + 1
  if not UnitExists("target") or Readable(UnitCanAttack("player", "target")) ~= true then return end
  if IsHarmful(id) == false then return end
  local dur = DurationFor(id)
  if not dur or dur <= 0 then return end -- direct damage, not a debuff
  if T.source == "none" then T.source = "your casts" end
  local key = TargetKey()
  local prev = T.byGUID[key] and T.byGUID[key][id]
  Put(key, id, dur)
  T.lastHarm = { key = key, id = id, t = Now(), prev = prev,
    name = C_Spell and C_Spell.GetSpellName and Readable(C_Spell.GetSpellName(id)) }
  -- Several casts in a row (Devouring Plague, then Shadow Word: Pain): keep
  -- them all, so a miss takes back the right one, not just the newest.
  T.recentHarm = T.recentHarm or {}
  table.insert(T.recentHarm, 1, T.lastHarm)
  for i = #T.recentHarm, 1, -1 do
    if i > 6 or Now() - T.recentHarm[i].t > 5 then table.remove(T.recentHarm, i) end
  end
  -- Where the game still lets us read the target's debuffs, check that it
  -- really landed.
  C_Timer.After(0.6, function() T.VerifyLanded(key, id) end)
end

---------------------------------------------------------------------------
-- Missed, resisted, immune: the cast still "succeeds", so take it back.
---------------------------------------------------------------------------
T.misses = { combat = 0, chat = 0, aura = 0 }
-- Spell schools of common DoTs, so a "Resist" in Shadow doesn't take back Holy Fire.
local SCHOOL = { ["Shadow Word: Pain"] = 32, ["Devouring Plague"] = 32, ["Vampiric Embrace"] = 32,
  ["Holy Fire"] = 2, ["Corruption"] = 32, ["Curse of Agony"] = 32, ["Curse of Doom"] = 32,
  ["Siphon Life"] = 32, ["Immolate"] = 4, ["Moonfire"] = 64, ["Insect Swarm"] = 8,
  ["Serpent Sting"] = 8, ["Flame Shock"] = 4, ["Frostbolt"] = 16 }
local function Pick(maxAge, school, name)
  local best
  for i, h in ipairs(T.recentHarm or {}) do
    if Now() - h.t <= maxAge and not h.gone then
      local hs = h.name and SCHOOL[h.name]
      local okSchool = not (school and hs) or hs == school
      if name and h.name == name then return h, i end
      if okSchool and not name and not best then best = h end
    end
  end
  return best
end
local function TakeBack(how, school, name, maxAge)
  -- Up to 4 s: spells like Holy Fire fly a while before they hit (or miss).
  local h = Pick(maxAge or 4, school, name)
  if not h then return false end
  local list = T.byGUID[h.key]
  if list then
    list[h.id] = h.prev -- a refresh that missed: the old one is still ticking
    Changed()
  end
  T.misses[how] = (T.misses[how] or 0) + 1
  h.gone = true
  if T.lastHarm == h then T.lastHarm = nil end
  T.lastTakenName = h.name
  return true
end

function T.VerifyLanded(key, id)
  local h
  for _, e in ipairs(T.recentHarm or {}) do if e.key == key and e.id == id and not e.gone then h = e break end end
  if not h then return end
  if not UnitExists("target") or TargetKey() ~= key then return end
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  -- In combat an empty answer may just mean "hidden": only trust it outside.
  if InCombatLockdown() then return end
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "target", i, "HARMFUL|PLAYER")
    if not ok then return end -- refused: can't tell
    if not a then break end
    local aid = Readable(a.spellId)
    if aid == nil then return end -- hidden: can't tell
    if aid == id then return end   -- it's there
  end
  TakeBack("aura", nil, h.name)
end

-- The target's combat text: "Resist", "Immune", "Miss"... right after your
-- cast. Physical misses (melee from the group) don't count.
local MISS = { RESIST = true, IMMUNE = true, MISS = true, EVADE = true, REFLECT = true, DEFLECT = true }
local function OnUnitCombat(unit, action, _, _, school)
  if unit ~= "target" then return end
  local ra, rs = Readable(action), Readable(school)
  local rec = { action = ra, hidden = ra == nil, school = rs, t = Now(),
    sinceCast = T.lastHarm and (Now() - T.lastHarm.t) or nil }
  T.lastCombatText = rec
  if ra == nil or MISS[ra] then T.lastMissText = rec end
  action, school = ra, rs
  if not action or not MISS[action] then return end
  -- Only a spell school we can read and that isn't physical. A hidden school
  -- used to count too, so the group's missed melee swings took back DoTs
  -- that had landed.
  -- Hidden school (in combat on Forever): only Resist / Immune / Reflect, which
  -- melee swings don't get, and only right after a cast (spell misses show
  -- as "Resist" on this client).
  if school == 1 then return end
  if not school then
    if not (action == "RESIST" or action == "IMMUNE" or action == "REFLECT") then return end
    if TakeBack("combat", nil, nil, 2.5) then T.lastTakeBack = { how = action .. " (school hidden)", t = Now() } end
    return
  end
  if TakeBack("combat", school) then T.lastTakeBack = { how = action, school = school, t = Now() } end
end

-- Older clients also write it to chat: "Your Shadow Word: Pain was resisted by X."
local function OnChat(msg)
  msg = Readable(msg)
  if type(msg) ~= "string" then return end
  local h
  for _, e in ipairs(T.recentHarm or {}) do
    if e.name and not e.gone and msg:find(e.name, 1, true) then h = e break end
  end
  if not h then return end
  if msg:find("resist") or msg:find("immune") or msg:find("miss") or msg:find("evade")
    or msg:find("reflect") or msg:find("fail") then
    if TakeBack("chat", nil, h.name) then T.lastTakeBack = { how = "chat: " .. msg, t = Now() } end
  end
end

f:SetScript("OnEvent", function(_, event, ...)
  if event == "COMBAT_LOG_EVENT_UNFILTERED" then
    OnCLEU()
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    OnCast(...)
  elseif event == "UNIT_COMBAT" then
    OnUnitCombat(...)
  elseif event == "CHAT_MSG_SPELL_SELF_DAMAGE" or event == "CHAT_MSG_COMBAT_SELF_MISSES" then
    OnChat(...)
  elseif event == "PLAYER_TARGET_CHANGED" then
    if not GUIDOf("target") then targetToken = targetToken + 1 end
    if not InCombatLockdown() and UnitExists("target") then T.Learn("target") end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if UnitExists("target") then T.Learn("target") end
    for _, tok in ipairs(TOKENS) do if UnitExists(tok) then T.LearnHoTs(tok) end end
    wipe(T.hots) -- the real aura list works again out of combat
    wipe(T.snap)
    -- Drop entries for targets we can't name any more.
    for k in pairs(T.byGUID) do
      if type(k) == "string" and k:find("^target#") then T.byGUID[k] = nil end
    end
  elseif event == "UNIT_AURA" then
    if ... == "target" and not InCombatLockdown() then T.Learn("target") T.LearnHoTs("target") end
  end
end)

if CombatLogGetCurrentEventInfo then
  T.cleuOK = pcall(f.RegisterEvent, f, "COMBAT_LOG_EVENT_UNFILTERED") and true or false
end
pcall(f.RegisterUnitEvent, f, "UNIT_SPELLCAST_SUCCEEDED", "player")
f:RegisterEvent("PLAYER_TARGET_CHANGED")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(f.RegisterUnitEvent, f, "UNIT_AURA", "target")
pcall(f.RegisterUnitEvent, f, "UNIT_COMBAT", "target")
pcall(f.RegisterEvent, f, "CHAT_MSG_SPELL_SELF_DAMAGE")
pcall(f.RegisterEvent, f, "CHAT_MSG_COMBAT_SELF_MISSES")

-- /lumen dots: what the tracker can see.
function T.Debug()
  local P = ns.Print
  P(("Debuff tracker: combat log %s (events seen %d), your casts seen %d, source in use: %s."):format(
    T.cleuOK and "registered" or "not available", T.cleuSeen, T.castSeen, T.source))
  local n = 0
  for id, d in pairs(Learned()) do n = n + 1 end
  P(("  learned durations: %d spells"):format(n))
  P(("  misses taken back: %d from combat text, %d from chat, %d from an aura check"):format(
    T.misses.combat or 0, T.misses.chat or 0, T.misses.aura or 0))
  local tb = T.lastTakeBack
  if tb then
    P(("  last DoT taken back: %s%s, %.0f s ago"):format(tostring(tb.how),
      tb.school and (" (school " .. tb.school .. ")") or "", Now() - tb.t))
  end
  local m = T.lastMissText
  if m then
    P(("  last miss/resist text on target: %s (school %s), %.0f s ago%s"):format(
      m.hidden and "hidden by the game" or tostring(m.action), tostring(m.school), Now() - m.t,
      m.sinceCast and (", %.1f s after your cast"):format(m.sinceCast) or ""))
  end
  local c = T.lastCombatText
  if c then
    P(("  last combat text on target: %s (school %s), %.0f s ago%s"):format(
      c.hidden and "hidden by the game" or tostring(c.action), tostring(c.school), Now() - c.t,
      c.sinceCast and (", %.1f s after your cast"):format(c.sinceCast) or ""))
  else
    P("  no combat text seen on a target yet")
  end
  P(("  your HoTs: %d heal casts tracked, %d stored."):format(T.hotStats.casts, T.hotStats.tracked))
  local list = UnitExists("target") and T.Get("target")
  if list then
    for _, e in ipairs(list) do
      local name = C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(e.id) or e.id
      P(("  on target: %s, %.0fs left"):format(tostring(name), e.start + e.dur - Now()))
    end
  else
    P("  nothing tracked on your target.")
  end
end
