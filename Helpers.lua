-- Lumen Frames: group helpers.
--  * Missing buffs: out of combat, desaturated icons on frames of players
--    who lack a buff you can give (Fortitude, Spirit, Shadow Protection,
--    Mark of the Wild, Arcane Intellect). Matched by name, so every rank and
--    the group version count.
--  * Res tracker: on a dead player's frame, who is resurrecting them and,
--    once the cast lands, "Res pending" until they accept.
--  * Mana break: a small movable box with the group's average mana and the
--    time until your 5-second rule ends (mana regen from spirit restarts).
local _, ns = ...
local function Readable(v) if ns.Readable then return ns.Readable(v) end return v end

local function SpellNameOf(id)
  if not id then return end
  id = Readable(id)
  if not id then return end
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok then return Readable(n) end
  end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function KnownByName(name)
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, name)
    local id = ok and info and Readable(info.spellID)
    if id then
      if IsPlayerSpell and IsPlayerSpell(id) then return true end
      if IsSpellKnown and IsSpellKnown(id) then return true end
    end
  end
  return GetSpellInfo and GetSpellInfo(name) ~= nil or false
end

local function SpellIcon(name)
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, name)
    if ok and t then return t end
  end
  if GetSpellTexture then return GetSpellTexture(name) end
end

---------------------------------------------------------------------------
-- Missing buffs
---------------------------------------------------------------------------
-- { setting key, names that count as having it (first = what you cast), mana users only }
local FAMILIES = {
  PRIEST = {
    { "missingFort", { "Power Word: Fortitude", "Prayer of Fortitude" } },
    { "missingSpirit", { "Divine Spirit", "Prayer of Spirit" }, true },
    { "missingShadowProt", { "Shadow Protection", "Prayer of Shadow Protection" } },
    { "missingInnerFire", { "Inner Fire" }, false, true }, -- self only: your own frame
  },
  DRUID = { { "missingMotw", { "Mark of the Wild", "Gift of the Wild" } } },
  MAGE = { { "missingAI", { "Arcane Intellect", "Arcane Brilliance" }, true } },
}

-- Shadow Protection is only worth nagging about when shadow damage is around:
-- remember when you or your group last took some (UNIT_COMBAT school 32).
local lastShadow = 0
local SHADOW = 32
local function IsGroupUnit(u)
  return u == "player" or (u and (u:find("^party%d$") or u:find("^raid%d+$"))) and true or false
end
local shadowEv = CreateFrame("Frame")
shadowEv:RegisterEvent("UNIT_COMBAT")
shadowEv:SetScript("OnEvent", function(_, _, unit, action, _, _, school)
  if not IsGroupUnit(unit) then return end
  if Readable(action) ~= "WOUND" then return end
  local sc = Readable(school)
  if type(sc) == "number" and bit and bit.band(sc, SHADOW) ~= 0 then lastShadow = GetTime() end
end)
function ns.ShadowSeenAgo() return lastShadow > 0 and (GetTime() - lastShadow) or nil end

local myFamilies, knownAt = nil, 0
local function MyFamilies()
  -- Re-check what you know every 30 s (you may learn a rank or talent).
  if myFamilies and GetTime() - knownAt < 30 then return myFamilies end
  knownAt = GetTime()
  local _, class = UnitClass("player")
  myFamilies = {}
  for _, fam in ipairs(FAMILIES[class] or {}) do
    local cast
    for _, n in ipairs(fam[2]) do if KnownByName(n) then cast = cast or n end end
    if cast then
      myFamilies[#myFamilies + 1] = { key = fam[1], names = fam[2], cast = cast, manaOnly = fam[3], selfOnly = fam[4] }
    end
  end
  return myFamilies
end

-- Where the missing-buff icons sit: a spot on the frame plus nudges and a
-- size, per frame type (party, player, target via TDB; raid its own keys).
function ns.PlaceMissing(btn)
  if not btn.missing then return end
  local db = ns.db
  local pos, x, y, size, where
  if btn.isRaid then
    pos, x, y, size = db.raidMissingPos, db.raidMissingX, db.raidMissingY, db.raidMissingSize
  else
    local t = ns.TDB and ns.TDB(btn) or db
    pos, x, y, size, where = t.missingPos, t.missingX, t.missingY, t.missingSize, t.missingWhere
  end
  pos = pos or "LEFT"
  size = size or db.buffSize or 16
  where = where or "inside"
  btn.missingWhere = where
  btn.missing:ClearAllPoints()
  -- Relative to the health bar, not the whole frame: on the player frame
  -- the frame's left edge is under the portrait, which hid the icon.
  local rel = btn.health or btn
  -- Outside spots: the nudges start from 0 there (inside defaults are 6 / 1).
  local ox, oy = (x or 6) - 6, (y or 1) - 1
  if where == "above" then
    btn.missing:SetPoint("BOTTOMLEFT", rel, "TOPLEFT", ox, 7 + (ns.db.auraGap or 0) + oy)
  elseif where == "below" then
    btn.missing:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", ox + (rel ~= btn and (rel:GetLeft() or 0) - (btn:GetLeft() or 0) or 0), -(7 + (ns.db.auraGap or 0)) + oy)
  elseif where == "left" then
    btn.missing:SetPoint("RIGHT", btn, "LEFT", -(7 + (ns.db.auraGap or 0)) + ox, oy)
  elseif where == "right" then
    btn.missing:SetPoint("LEFT", btn, "RIGHT", 7 + (ns.db.auraGap or 0) + ox, oy)
  else
    btn.missing:SetPoint(pos, rel, pos, x or 6, y or 1)
  end
  btn.missing:SetSize(size, size)
  local top = (btn.overlay or btn):GetFrameLevel() + 6
  btn.missing:SetFrameLevel(top)
  if btn.missingExtra then for _, ic in pairs(btn.missingExtra) do ic:SetFrameLevel(top) end end
  if btn.missingExtra then
    for _, ic in pairs(btn.missingExtra) do ic:SetSize(size, size) end
  end
end

local function MissingIcon(btn, i)
  if i == 1 then return btn.missing end
  btn.missingExtra = btn.missingExtra or {}
  local ic = btn.missingExtra[i]
  if not ic then
    ic = ns.CreateAuraIcon(btn.overlay, ns.db.buffSize)
    ic.tex:SetDesaturated(true)
    ic:SetAlpha(0.8)
    btn.missingExtra[i] = ic
  end
  local size = btn.missing:GetWidth() or ns.db.buffSize
  ic:SetSize(size, size)
  ic:ClearAllPoints()
  if btn.missingWhere == "left" then
    ic:SetPoint("RIGHT", MissingIcon(btn, i - 1), "LEFT", -2, 0) -- grow away from the frame
  else
    ic:SetPoint("LEFT", MissingIcon(btn, i - 1), "RIGHT", 2, 0)
  end
  return ic
end

ns.missingIcons = setmetatable({}, { __mode = "k" }) -- reminder icons that can cast on click

-- Pulse a reminder icon (buff about to run out).
function ns.MissingFlash(ic, on)
  if on and not ic.lumenFlash then
    local ag = ic:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.25)
    a:SetDuration(0.5)
    ic.lumenFlash = ag
  end
  if not ic.lumenFlash then return end
  if on then
    if not ic.lumenFlash:IsPlaying() then ic.lumenFlash:Play() end
  else
    ic.lumenFlash:Stop()
  end
end

-- Buffs only send an event when they change, not when they get close to
-- running out: look again once one reaches the warning time.
C_Timer.NewTicker(1, function()
  if not ns.ForEachFrame or not ns.UpdateAuras then return end
  local t = GetTime()
  ns.ForEachFrame(function(b)
    if b.missingRecheck and t >= b.missingRecheck then
      b.missingRecheck = nil
      ns.SafeCall("missing buffs", ns.UpdateAuras, b)
    end
  end)
end)

-- Called from Auras.lua after the buff read. auras: the unit's HELPFUL list.
-- Buff state per player, saved from the last readable (out of combat) look:
-- buffCache[guid][family key] = expiry time (GetTime base), true (on, no
-- timer) or false (missing). In combat, when the game hides buffs, the
-- reminders come from this, plus your own casts seen in combat.
local buffCache = {}
local function UnitOK(unit, inCombat)
  -- In combat some of these may be hidden: then trust the cache.
  local function Check(v, want)
    v = Readable(v)
    if v == nil then return inCombat end
    return v == want
  end
  if not Check(UnitIsConnected(unit), true) then return false end
  if not Check(UnitIsDeadOrGhost(unit), false) then return false end
  if not Check(UnitIsPlayer(unit), true) then return false end
  local inGroup = Readable(UnitIsUnit(unit, "player")) or Readable(UnitInParty(unit)) or Readable(UnitInRaid(unit))
  if not inGroup and not (unit == "player" or unit:find("^party%d") or unit:find("^raid%d")) then return false end
  return true
end

---------------------------------------------------------------------------
-- Consumables on your own frame: flasks, elixirs, potions with a lasting
-- buff, and food ("Well Fed"). Lumen learns which buffs come from items by
-- looking at the use-spells of the consumables in your bags. A reminder
-- flashes before one runs out and stays a while after it ran out. Click it
-- to use the item again (out of combat).
---------------------------------------------------------------------------
local consNow = {}   -- spellId -> { exp, name, icon } seen on you (out of combat)
local consGone = {}  -- spellId -> { at, name, icon } ran out
local function ConsSpells()
  ns.db.consumeSpells = ns.db.consumeSpells or {}
  return ns.db.consumeSpells
end
local function ScanBags()
  if InCombatLockdown() or not (C_Container and C_Container.GetContainerNumSlots) then return end
  local known = ConsSpells()
  for bag = 0, 4 do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = info and info.itemID
      if id then
        pcall(function()
          local classID = select(6, C_Item.GetItemInfoInstant(id))
          if classID == 0 then
            local _, spellID = C_Item.GetItemSpell(id)
            if type(spellID) == "number" then known[spellID] = { item = id } end
          end
        end)
      end
    end
  end
end
local function IsConsumableAura(a)
  local id, name = Readable(a.spellId), Readable(a.name)
  local dur = Readable(a.duration)
  if type(dur) ~= "number" or dur < 60 then return false end
  if name == "Well Fed" then return true end
  return id ~= nil and ConsSpells()[id] ~= nil
end
local function ItemFor(spellID, name)
  local e = spellID and ConsSpells()[spellID]
  if e and e.item and C_Item.GetItemCount and (tonumber(C_Item.GetItemCount(e.item)) or 0) > 0 then return e.item end
  if name == "Well Fed" then return nil end
end

-- Out of combat: refresh what's on you and notice what ran out.
local function ReadConsumables(auras)
  local seen = {}
  for _, a in ipairs(auras or {}) do
    if IsConsumableAura(a) then
      local id = Readable(a.spellId) or Readable(a.name)
      seen[id] = true
      consNow[id] = { exp = Readable(a.expirationTime), name = Readable(a.name), icon = Readable(a.icon), spellID = Readable(a.spellId) }
      consGone[id] = nil
    end
  end
  for id, e in pairs(consNow) do
    if not seen[id] then
      consNow[id] = nil
      -- Gone at about its end time: it ran out (not cancelled, not a death).
      if type(e.exp) == "number" and GetTime() >= e.exp - 5 and not UnitIsDeadOrGhost("player") then
        consGone[id] = { at = GetTime(), name = e.name, icon = e.icon, spellID = e.spellID }
      end
    end
  end
end

-- Adds reminder icons after the group-buff ones; returns the new count.
local function ConsumableIcons(btn, unit, n, soon, inCombat)
  local db = ns.db
  if db.missingConsumables == false then return n end
  local now = GetTime()
  local keep = (db.consumeRemindMins or 10) * 60
  local list = {}
  for id, e in pairs(consNow) do
    local left = type(e.exp) == "number" and (e.exp - now) or nil
    if left and left <= 0 then
      consNow[id] = nil
      consGone[id] = { at = e.exp, name = e.name, icon = e.icon, spellID = e.spellID }
    elseif left and soon > 0 and left <= soon then
      list[#list + 1] = { e = e, left = left }
    elseif left then
      local at = now + left - soon
      if not btn.missingRecheck or at < btn.missingRecheck then btn.missingRecheck = at end
    end
  end
  for id, g in pairs(consGone) do
    if now - g.at > keep then consGone[id] = nil else list[#list + 1] = { e = g } end
  end
  for _, it in ipairs(list) do
    if n >= 5 then break end
    n = n + 1
    local ic = MissingIcon(btn, n)
    local e = it.e
    ic.tex:SetTexture(e.icon or 134400)
    ic.auraUnit, ic.auraInstance, ic.auraSpell = nil, nil, nil
    if not inCombat then
      ic:EnableMouse(true)
      if ic.SetMouseClickEnabled then ic:SetMouseClickEnabled(false) end
    end
    ic.cd:Clear()
    ic.count:SetText("|cffff3030!|r")
    ic:SetBackdropBorderColor(0, 0, 0, 0)
    ic.lumenMissing = it.left and ((e.name or "?") .. (" (runs out in %d s)"):format(math.floor(it.left + 0.5)))
      or ((e.name or "?") .. " ran out")
    ns.MissingFlash(ic, it.left ~= nil)
    ic.lumenCast, ic.lumenCastUnit, ic.lumenCastBtn = nil, unit, btn
    ic.lumenUseItem = ItemFor(e.spellID, e.name)
    ns.missingIcons[ic] = true
    ic:Show()
  end
  return n
end
local bagEv = CreateFrame("Frame")
bagEv:RegisterEvent("BAG_UPDATE_DELAYED")
bagEv:RegisterEvent("PLAYER_ENTERING_WORLD")
bagEv:SetScript("OnEvent", function() if ns.db then ns.SafeCall("consumables", ScanBags) end end)

-- Soulstone on healers: remember who had one; when it's gone (ran out or
-- used), remind for db.soulstoneRemindMins (5) minutes. Seen out of combat.
local SS_NAME, SS_ICON = "Soulstone Resurrection", 136210
local ssHad, ssGone = {}, {} -- guid -> true / time it went away
local HEAL_CLASS = { PRIEST = true, DRUID = true, SHAMAN = true, PALADIN = true }
local function IsHealerUnit(unit, isMe)
  local role = UnitGroupRolesAssigned and Readable(UnitGroupRolesAssigned(unit))
  if role == "HEALER" then return true end
  if isMe then return ns.EnchantRole and ns.EnchantRole() == "healer" end
  if role == "TANK" or role == "DAMAGER" then return false end
  local _, class = UnitClass(unit)
  return HEAL_CLASS[Readable(class) or ""] or false
end
local function TrackSoulstone(guid, has)
  if not guid then return end
  if has then ssHad[guid], ssGone[guid] = true, nil
  elseif ssHad[guid] then ssHad[guid], ssGone[guid] = nil, GetTime() end
end
function ns.SoulstoneGoneAgo(unit)
  local g = Readable(UnitGUID(unit))
  local t = g and ssGone[g]
  return t and (GetTime() - t) or nil
end

local function UpdateMissingReal(btn, unit, auras)
  if btn.missingExtra then for _, ic in pairs(btn.missingExtra) do ic:Hide() ns.MissingFlash(ic, false) end end
  btn.missing:Hide()
  ns.MissingFlash(btn.missing, false)
  local db = ns.db
  ns.PlaceMissing(btn)
  if not db.missingBuffs or btn.isPet or not unit then return end
  -- Your frame, party and raid frames only: never the target or its target,
  -- even when that's you.
  if btn.kind == "target" or btn.kind == "tot" then return end
  local inCombat = InCombatLockdown()
  if not inCombat and not auras then return end
  if not UnitOK(unit, inCombat) then return end
  local guid = Readable(UnitGUID(unit))
  local now = GetTime()
  local cache = guid and buffCache[guid]
  if not inCombat then
    local have, hidden = {}, false
    local expires = {} -- name -> expiry time (only buffs with a readable timer)
    for _, a in ipairs(auras) do
      local n = Readable(a.name)
      if n == nil then hidden = true else
        have[n] = true
        local exp, dur = Readable(a.expirationTime), Readable(a.duration)
        if type(exp) == "number" and type(dur) == "number" and dur > 0 and exp > 0 then
          if not expires[n] or exp > expires[n] then expires[n] = exp end
        end
      end
    end
    if unit == "player" or Readable(UnitIsUnit(unit, "player")) == true then ReadConsumables(auras) end
    if have[SS_NAME] or not hidden then TrackSoulstone(guid, have[SS_NAME]) end
    if hidden then return end -- can't read every buff: don't nag
    cache = {}
    for _, fam in ipairs(MyFamilies()) do
      local st = false
      for _, name in ipairs(fam.names) do
        if have[name] then
          if expires[name] == nil then st = true break end -- one without a timer: fine
          st = math.max(type(st) == "number" and st or 0, expires[name])
        end
      end
      cache[fam.key] = st
    end
    if guid then buffCache[guid] = cache end
  end
  if not cache then return end -- in combat and never seen out of combat
  local mana = Readable(UnitPowerType(unit)) == ((Enum and Enum.PowerType and Enum.PowerType.Mana) or 0)
  local n = 0
  local soon = (db.missingExpiring ~= false) and (db.missingExpireSecs or 30) or 0
  btn.missingRecheck = nil
  local isMe = Readable(UnitIsUnit(unit, "player")) == true or unit == "player"
  for _, fam in ipairs(MyFamilies()) do
    local wanted = db[fam.key] ~= false
    if wanted and fam.key == "missingShadowProt" and db.missingShadowProtOnShadow ~= false then
      local ago = ns.ShadowSeenAgo()
      wanted = ago ~= nil and ago <= (db.missingShadowProtWindow or 5) * 60
    end
    local st = cache[fam.key]
    if wanted and st ~= nil and (not fam.selfOnly or isMe) and (not fam.manaOnly or mana or db.missingSpiritAll) then
      local got = st ~= false
      local left = type(st) == "number" and (st - now) or nil
      if left and left <= 0 then got, left = false, nil end -- ran out (also in combat)
      -- About to run out: show the reminder early, flashing.
      local expiring = got and left and soon > 0 and left <= soon
      if got and left then
        local at = expiring and (now + left + 0.2) or (now + left - soon)
        if not btn.missingRecheck or at < btn.missingRecheck then btn.missingRecheck = at end
      end
      if (not got or expiring) and n < 3 then
        n = n + 1
        local ic = MissingIcon(btn, n)
        ic.tex:SetTexture(SpellIcon(fam.cast))
        ic.auraUnit, ic.auraInstance, ic.auraSpell = nil, nil, nil
        -- Hover shows which buff is missing; clicks still go to the frame.
        if not inCombat then
          ic:EnableMouse(true)
          if ic.SetMouseClickEnabled then ic:SetMouseClickEnabled(false) end
        end
        ic.cd:Clear()
        -- Red border and "!" so a reminder never looks like a buff you have.
        ic.count:SetText("|cffff3030!|r")
        -- Player frame: no red border (asked for); the "!" still marks it.
        if btn.kind == "player" then ic:SetBackdropBorderColor(0, 0, 0, 0)
        else ic:SetBackdropBorderColor(1, 0.15, 0.15, 1) end
        ic.lumenMissing = expiring and (fam.cast .. (" (runs out in %d s)"):format(math.floor(left + 0.5))) or fam.cast
        ns.MissingFlash(ic, expiring)
        ic.lumenCast, ic.lumenCastUnit, ic.lumenCastBtn, ic.lumenUseItem = fam.cast, unit, btn, nil
        ns.missingIcons[ic] = true
        ic:Show()
      end
    end
  end
  -- Soulstone gone from a healer: remind for a few minutes.
  local goneAt = guid and ssGone[guid]
  local keep = (db.soulstoneRemindMins or 5) * 60
  if goneAt and db.missingSoulstone ~= false and n < 5 and now - goneAt < keep and IsHealerUnit(unit, isMe) then
    n = n + 1
    local ic = MissingIcon(btn, n)
    ic.tex:SetTexture(SS_ICON)
    ic.auraUnit, ic.auraInstance, ic.auraSpell = nil, nil, nil
    if not inCombat then
      ic:EnableMouse(true)
      if ic.SetMouseClickEnabled then ic:SetMouseClickEnabled(false) end
    end
    ic.cd:Clear()
    ic.count:SetText("|cffff3030!|r")
    if btn.kind == "player" then ic:SetBackdropBorderColor(0, 0, 0, 0)
    else ic:SetBackdropBorderColor(1, 0.15, 0.15, 1) end
    ic.lumenMissing = ("Soulstone (gone %d min ago)"):format(math.floor((now - goneAt) / 60))
    ns.MissingFlash(ic, false)
    ic.lumenCast, ic.lumenCastUnit, ic.lumenCastBtn, ic.lumenUseItem = nil, unit, btn, nil
    ns.missingIcons[ic] = true
    ic:Show()
    local at = goneAt + keep + 0.2
    if not btn.missingRecheck or at < btn.missingRecheck then btn.missingRecheck = at end
  end
  if btn.kind == "player" then n = ConsumableIcons(btn, unit, n, soon, inCombat) end
end

-- Your own buff casts in combat: the cache learns them, so a reminder goes
-- away when you rebuff someone mid-fight. Group versions (Prayer of...,
-- Gift of..., Arcane Brilliance) count for the whole group.
local GROUP_VERSION = { ["Prayer of Fortitude"] = true, ["Prayer of Spirit"] = true,
  ["Prayer of Shadow Protection"] = true, ["Gift of the Wild"] = true, ["Arcane Brilliance"] = true }
local function AllGroupUnits()
  local list = { "player" }
  if IsInRaid and IsInRaid() then
    for i = 1, 40 do list[#list + 1] = "raid" .. i end
  else
    for i = 1, 4 do list[#list + 1] = "party" .. i end
  end
  return list
end
local castSent
local castEv = CreateFrame("Frame")
castEv:RegisterUnitEvent("UNIT_SPELLCAST_SENT", "player")
castEv:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
castEv:SetScript("OnEvent", function(_, event, _, a2, a3)
  if event == "UNIT_SPELLCAST_SENT" then castSent = Readable(a2) return end
  local click = ns.lastClickCast
  local fresh = click and GetTime() - (click.t or 0) < 2
  local name = SpellNameOf(a3) or (fresh and click.spell)
  if not name then return end
  local fam
  for _, f in ipairs(MyFamilies()) do
    for _, n in ipairs(f.names) do if n == name then fam = f end end
  end
  if not fam then return end
  local units = {}
  if GROUP_VERSION[name] then
    units = AllGroupUnits()
  else
    local u = (fresh and click.spell == name and click.unit) or nil
    if not u and castSent then
      for _, g in ipairs(AllGroupUnits()) do
        if UnitExists(g) and Readable(UnitName(g)) == castSent then u = g break end
      end
    end
    if not u and UnitExists("target") and Readable(UnitIsFriend("player", "target")) then u = "target" end
    units = { u or "player" }
    if fam.selfOnly then units = { "player" } end
  end
  for _, u in ipairs(units) do
    local g = UnitExists(u) and Readable(UnitGUID(u))
    if g then
      buffCache[g] = buffCache[g] or {}
      buffCache[g][fam.key] = true -- on again (exact timer comes with the next out-of-combat look)
    end
  end
  if ns.ForEachFrame and ns.UpdateAuras then
    ns.ForEachFrame(function(b) ns.SafeCall("missing buffs", ns.UpdateAuras, b) end)
  end
end)

-- /lumen missing: why a reminder does or doesn't show on your own frame.
function ns.DebugMissing(unit)
  unit = (unit and unit ~= "") and unit or "player"
  local P = ns.Print
  local fams = MyFamilies()
  if #fams == 0 then P("Missing buffs: no group buff of yours found in your spellbook.") return end
  local have, hidden = {}, 0
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok or not a then break end
    local n = Readable(a.name)
    if n then have[n] = true else hidden = hidden + 1 end
    local exp = Readable(a.expirationTime)
    local left = (type(exp) == "number" and exp > 0) and ("%d s left"):format(math.floor(exp - GetTime())) or ("timer " .. tostring(exp == nil and "hidden" or "none"))
    P(("  buff %d: %s (id %s, %s)"):format(i, tostring(n or "hidden"), tostring(Readable(a.spellId)), left))
  end
  P(("Missing buffs on %s (%s): on=%s, in combat=%s, in your group=%s, hidden buffs=%d (any hidden = no reminder)"):format(
    unit, tostring(Readable(UnitName(unit))), tostring(ns.db.missingBuffs), tostring(InCombatLockdown()),
    tostring((Readable(UnitIsUnit(unit, "player")) or Readable(UnitInParty(unit)) or Readable(UnitInRaid(unit))) and true or false),
    hidden))
  for _, f in ipairs(fams) do
    local got = false
    for _, n in ipairs(f.names) do if have[n] then got = true end end
    P(("  %s (cast %s, icon %s): setting %s, you have it: %s"):format(f.key, f.cast, tostring(SpellIcon(f.cast)), tostring(ns.db[f.key] ~= false), tostring(got)))
    if f.key == "missingShadowProt" then
      local ago = ns.ShadowSeenAgo()
      P(("    shadow damage last seen: %s (only-on-shadow option: %s)"):format(ago and (math.floor(ago) .. " s ago") or "never", tostring(ns.db.missingShadowProtOnShadow ~= false)))
    end
  end
end

function ns.UpdateMissingBuffs(btn, unit, auras)
  UpdateMissingReal(btn, unit, auras)
  -- While /lumen is open, show a faded sample so you can see where it sits.
  local cfg = _G.LumenFramesConfig
  if cfg and cfg:IsShown() and ns.db.missingBuffs and not btn.missing:IsShown() and not btn.isPet
    and btn.kind ~= "target" and btn.kind ~= "tot" then
    local fam = MyFamilies()[1]
    btn.missing.tex:SetTexture((fam and SpellIcon(fam.cast)) or 135987) -- Fortitude icon
    btn.missing.lumenMissing = (fam and fam.cast or "a group buff") .. " (sample)"
    btn.missing.lumenCast = nil -- a sample: clicking it casts nothing
    btn.missing.cd:Clear()
    btn.missing.count:SetText("|cffff3030!|r")
    if btn.kind == "player" then btn.missing:SetBackdropBorderColor(0, 0, 0, 0)
    else btn.missing:SetBackdropBorderColor(1, 0.15, 0.15, 1) end
    btn.missing:Show()
    btn.missing:SetAlpha(0.5)
  else
    btn.missing:SetAlpha(0.8)
  end
  if ns.PlacePom then ns.PlacePom(btn) end
end

---------------------------------------------------------------------------
-- Res tracker
---------------------------------------------------------------------------
local RES = {}
for _, n in ipairs({ "Resurrection", "Redemption", "Rebirth", "Ancestral Spirit", "Revive",
  "Raise Ally", "Mass Resurrection", "Return", "Resuscitate", "Intercession", "Raise Dead" }) do RES[n] = true end

local casting = {}  -- caster GUID -> { name = caster name, target = target name or nil, t = start }
local pending = {}  -- target name -> time the res landed
local sentTarget    -- your own res: who you aimed it at
local PENDING_FOR = 60

local function GroupUnits()
  local list = { "player" }
  if IsInRaid and IsInRaid() then
    for i = 1, 40 do list[#list + 1] = "raid" .. i end
  else
    for i = 1, 4 do list[#list + 1] = "party" .. i end
  end
  return list
end

local function NameOf(unit)
  local n = Readable(UnitName(unit))
  return n
end

local function ResText(btn)
  if btn.resText then return btn.resText end
  local fs = btn.overlay:CreateFontString(nil, "OVERLAY")
  fs:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
  fs:SetPoint("CENTER", btn.health or btn, "CENTER", 0, 0)
  fs:Hide()
  btn.resText = fs
  return fs
end

local function UpdateResFrame(btn)
  local unit = btn.unit
  local db = ns.db
  if not unit or not btn.overlay then return end
  local dead = db.resTracker ~= false and Readable(UnitIsDeadOrGhost(unit)) == true
  local name = dead and NameOf(unit)
  local text
  if dead then
    -- Who is casting on them right now?
    local who, count = nil, 0
    for _, c in pairs(casting) do
      if c.target == nil or c.target == name then
        if c.target == name or Readable(UnitHasIncomingResurrection and UnitHasIncomingResurrection(unit)) then
          who, count = c.name, count + 1
        end
      end
    end
    local incoming = UnitHasIncomingResurrection and Readable(UnitHasIncomingResurrection(unit))
    if count > 0 then
      text = count > 1 and ("|cffff4040Res: " .. count .. " casting!|r")
        or ("|cffffd100Res: " .. (who or "?") .. "|r")
    elseif incoming then
      text = "|cffffd100Being resurrected|r"
    elseif name and pending[name] and GetTime() - pending[name] < PENDING_FOR then
      text = "|cff40ff40Res pending|r"
    end
  elseif Readable(UnitIsDeadOrGhost(unit)) == false then
    local n = NameOf(unit) -- alive again: res accepted
    if n then pending[n] = nil end
  end
  if text then
    local fs = ResText(btn)
    fs:SetFont(STANDARD_TEXT_FONT, db.resTextSize or 11, "OUTLINE")
    fs:SetText(text)
    fs:Show()
  elseif btn.resText then
    btn.resText:Hide()
  end
end

local function UpdateAllRes()
  if ns.ForEachFrame then ns.ForEachFrame(function(b) ns.SafeCall("res tracker", UpdateResFrame, b) end) end
end

local resEv = CreateFrame("Frame")
for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_SENT",
  "INCOMING_RESURRECT_CHANGED", "UNIT_HEALTH", "GROUP_ROSTER_UPDATE" }) do
  pcall(resEv.RegisterEvent, resEv, e)
end
resEv:SetScript("OnEvent", function(_, event, unit, a2, a3, a4)
  if not ns.db or ns.db.resTracker == false then return end
  if event == "UNIT_SPELLCAST_SENT" then
    if unit == "player" then
      local name = SpellNameOf(a4)
      if name and RES[name] then sentTarget = Readable(a2) end
    end
    return
  end
  if event:find("^UNIT_SPELLCAST") then
    if not unit or not (unit == "player" or unit:find("^party%d") or unit:find("^raid%d")) then return end
    local guid = Readable(UnitGUID(unit))
    if not guid then return end
    local spellID = event == "UNIT_SPELLCAST_START" and a3 or (event == "UNIT_SPELLCAST_SUCCEEDED" and a3) or a3
    local sname = SpellNameOf(spellID)
    if not sname and event == "UNIT_SPELLCAST_START" and UnitCastingInfo then
      local n = UnitCastingInfo(unit)
      sname = Readable(n)
    end
    if event == "UNIT_SPELLCAST_START" then
      if sname and RES[sname] then
        local target = unit == "player" and sentTarget or nil
        if not target and unit ~= "player" and Readable(UnitIsDeadOrGhost(unit .. "target")) == true then
          target = NameOf(unit .. "target") -- their target is very likely who they res
        end
        casting[guid] = { name = NameOf(unit), target = target, t = GetTime(), mine = unit == "player" }
        ns.CheckDoubleRes(guid)
      end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
      local c = casting[guid]
      if c or (sname and RES[sname]) then
        local target = c and c.target or (unit == "player" and sentTarget)
        if target then
          pending[target] = GetTime()
        else
          -- Someone else's res: whoever had an incoming res is now pending.
          for _, u in ipairs(GroupUnits()) do
            if UnitExists(u) and Readable(UnitIsDeadOrGhost(u)) == true
              and UnitHasIncomingResurrection and Readable(UnitHasIncomingResurrection(u)) then
              local n = NameOf(u)
              if n then pending[n] = GetTime() end
            end
          end
        end
        casting[guid] = nil
      end
    else
      casting[guid] = nil
    end
  elseif event == "UNIT_HEALTH" then
    if unit and Readable(UnitIsDeadOrGhost(unit)) == false then
      local n = NameOf(unit)
      if n and pending[n] then pending[n] = nil end
    end
  end
  UpdateAllRes()
end)
-- Double res: you and someone else on the same dead player (or one who
-- already has a res waiting). Warn on screen with a sound.
local lastDoubleWarn = 0
local function DoubleWarn(msg)
  if ns.db.resDoubleWarn == false or GetTime() - lastDoubleWarn < 3 then return end
  lastDoubleWarn = GetTime()
  if RaidNotice_AddMessage and RaidWarningFrame then
    RaidNotice_AddMessage(RaidWarningFrame, msg, { r = 1, g = 0.3, b = 0.3 })
  elseif UIErrorsFrame then
    UIErrorsFrame:AddMessage(msg, 1, 0.3, 0.3)
  end
  if ns.db.resDoubleSound ~= false and PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then
    pcall(PlaySound, SOUNDKIT.RAID_WARNING, "Master")
  end
end
function ns.CheckDoubleRes(newGuid)
  local new = casting[newGuid]
  if not new or not new.target then return end
  if new.mine and pending[new.target] and GetTime() - pending[new.target] < PENDING_FOR then
    DoubleWarn(new.target .. " already has a res waiting")
    return
  end
  for g, c in pairs(casting) do
    if g ~= newGuid and c.target == new.target and (c.mine or new.mine) then
      local other = c.mine and new or c
      DoubleWarn((other.name or "Someone") .. " is also resurrecting " .. new.target)
      return
    end
  end
end

-- Pending texts run out on their own.
C_Timer.NewTicker(2, function()
  if next(pending) or next(casting) then UpdateAllRes() end
  for n, t in pairs(pending) do if GetTime() - t > PENDING_FOR then pending[n] = nil end end
  for g, c in pairs(casting) do if GetTime() - c.t > 15 then casting[g] = nil end end
end)

---------------------------------------------------------------------------
-- Mana break helper
---------------------------------------------------------------------------
local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
local lastSpend, lastMana = 0, nil

local mb = CreateFrame("Frame", "LumenManaBreak", UIParent, "BackdropTemplate")
mb:SetSize(170, 38)
mb:SetClampedToScreen(true)
mb:SetMovable(true)
mb:RegisterForDrag("LeftButton")
mb:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
mb:SetBackdropColor(0, 0, 0, 0.45)
mb:Hide()
local l1 = mb:CreateFontString(nil, "OVERLAY")
l1:SetPoint("TOPLEFT", 6, -5)
l1:SetJustifyH("LEFT")
local l2 = mb:CreateFontString(nil, "OVERLAY")
l2:SetPoint("TOPLEFT", l1, "BOTTOMLEFT", 0, -3)
l2:SetJustifyH("LEFT")
local l3 = mb:CreateFontString(nil, "OVERLAY")
l3:SetPoint("TOPLEFT", l2, "BOTTOMLEFT", 0, -3)
l3:SetJustifyH("LEFT")
mb:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving() end end)
mb:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  ns.db.manaBreakX, ns.db.manaBreakY = self:GetCenter()
end)

local function PlaceMB()
  local db = ns.db
  mb:ClearAllPoints()
  if db.manaBreakX and db.manaBreakY then
    mb:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.manaBreakX, db.manaBreakY)
  else
    mb:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
  end
  local size = db.manaBreakSize or 12
  l1:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  l2:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  l3:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  local unlocked = not db.locked
  mb:EnableMouse(unlocked)
  -- Unlocked: on top of everything (also the settings window) and tinted,
  -- so you can grab it and drag it anywhere.
  mb:SetFrameStrata(unlocked and "FULLSCREEN_DIALOG" or "MEDIUM")
  if unlocked then
    mb:SetBackdropColor(0.5, 0.83, 1, 0.35)
  else
    mb:SetBackdropColor(0, 0, 0, 0.45)
  end
end
ns.PlaceManaBreak = PlaceMB

local function GroupMana()
  local sum, n, hidden = 0, 0, false
  local units = { "player" }
  if IsInRaid and IsInRaid() then
    units = {}
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
  elseif IsInGroup and IsInGroup() then
    for i = 1, 4 do units[#units + 1] = "party" .. i end
  end
  for _, u in ipairs(units) do
    if UnitExists(u) and Readable(UnitPowerType(u)) == MANA and Readable(UnitIsDeadOrGhost(u)) == false then
      local cur, max = Readable(UnitPower(u, MANA)), Readable(UnitPowerMax(u, MANA))
      if cur and max and max > 0 then sum, n = sum + cur / max, n + 1 else hidden = true end
    end
  end
  if n == 0 then return nil, hidden end
  return sum / n * 100, hidden
end

local mbEv = CreateFrame("Frame")
mbEv:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
mbEv:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
mbEv:RegisterEvent("PLAYER_LOGIN")
mbEv:SetScript("OnEvent", function(_, event, unit, a2, a3)
  if event == "PLAYER_LOGIN" then PlaceMB() return end
  if event == "UNIT_POWER_FREQUENT" then
    local cur = Readable(UnitPower("player", MANA))
    if cur and lastMana and cur < lastMana then lastSpend = GetTime() end
    if cur then lastMana = cur end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    -- Mana hidden: a spell that costs mana also starts the 5 seconds.
    if Readable(UnitPower("player", MANA)) == nil and C_Spell and C_Spell.GetSpellPowerCost then
      local id = Readable(a3)
      local ok, costs = pcall(C_Spell.GetSpellPowerCost, id)
      if ok and type(costs) == "table" then
        for _, c in ipairs(costs) do
          if Readable(c.type) == MANA and (Readable(c.cost) or 1) > 0 then lastSpend = GetTime() end
        end
      end
    end
  end
end)

local acc = 0
mbEv:SetScript("OnUpdate", function(_, dt)
  acc = acc + dt
  if acc < 0.1 then return end
  acc = 0
  local db = ns.db
  if not db then return end
  local mine = Readable(UnitPowerType("player")) == MANA
  local show = db.manaBreak ~= false and mine
    and (not db.manaBreakGroupOnly or (IsInGroup and IsInGroup()) or not db.locked)
  if not show then mb:Hide() return end
  local avg, hidden = GroupMana()
  local grp = IsInGroup and IsInGroup()
  if avg then
    local c = avg < 30 and "|cffff5050" or avg < 60 and "|cffffd100" or "|cff7fd4ff"
    l1:SetText((grp and "Group mana: " or "Mana: ") .. c .. ("%d%%"):format(math.floor(avg + 0.5)) .. "|r" .. (hidden and " |cff8a8a8a(some hidden)|r" or ""))
  else
    l1:SetText((grp and "Group mana: " or "Mana: ") .. "|cff8a8a8ahidden in combat|r")
  end
  local showGroup = db.manaBreakGroupLine ~= false and not (avg == nil and db.manaBreakHideHidden ~= false)
  if showGroup ~= mb.groupShown then
    mb.groupShown = showGroup
    l1:SetShown(showGroup)
    l2:ClearAllPoints()
    if showGroup then l2:SetPoint("TOPLEFT", l1, "BOTTOMLEFT", 0, -3) else l2:SetPoint("TOPLEFT", 6, -5) end
  end
  local left = 5 - (GetTime() - lastSpend)
  if left > 0 then
    l2:SetText(("5s rule: |cffffd100%.1f|r"):format(left))
  else
    l2:SetText("|cff40ff40Regenerating|r")
  end
  -- Own regen per 5 s. GetManaRegen: (outside the 5 s rule, while casting) per second.
  local regenShown = false
  if db.manaBreakRegen ~= false and GetManaRegen then
    local ok, base, casting = pcall(GetManaRegen)
    base, casting = ok and Readable(base) or nil, ok and Readable(casting) or nil
    -- Hidden (e.g. in combat on Forever): keep showing the last known numbers.
    local stale = false
    if type(base) == "number" and type(casting) == "number" then
      mb.lastRegen = { base, casting }
    elseif mb.lastRegen then
      base, casting, stale = mb.lastRegen[1], mb.lastRegen[2], true
    end
    if type(base) == "number" and type(casting) == "number" then
      -- One line: the rate you get now, and the other one in brackets.
      local R = function(v) return math.floor(v + 0.5) end
      local mp5, full = R(casting * 5), R(base * 5)
      if left > 0 then
        l2:SetText(("5s rule |cffffd100%.1f|r   |cff7fd4ff%d/5s|r  |cff8a8a8a(%d after)|r"):format(left, mp5, full))
      else
        l2:SetText(("|cff40ff40Regenerating %d/5s|r  |cff8a8a8a(%d while casting)|r"):format(full, mp5))
      end
    end
  end
  l3:Hide() -- (was a second line repeating the same numbers)
  regenShown = false
  local w = math.max(showGroup and l1:GetStringWidth() or 0, l2:GetStringWidth() or 0, regenShown and l3:GetStringWidth() or 0)
  local h = (showGroup and ((l1:GetStringHeight() or 12) + 3) or 0) + (l2:GetStringHeight() or 12) + 10
  if regenShown then h = h + (l3:GetStringHeight() or 12) + 3 end
  mb:SetSize(math.max(140, w + 14), h)
  mb:Show()
end)
if ns.ApplyLock then hooksecurefunc(ns, "ApplyLock", function() if ns.db then PlaceMB() end end) end

---------------------------------------------------------------------------
-- Announce: "OOM" in combat under a mana %, "Drinking" when you eat/drink
---------------------------------------------------------------------------
local function Announce(msg)
  if not (IsInGroup and IsInGroup()) then return end
  local chan = "PARTY"
  if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
    and not IsInGroup(LE_PARTY_CATEGORY_HOME) then chan = "INSTANCE_CHAT" end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if send then pcall(send, msg, chan) end
end

local function ManaPct()
  local cur, max = Readable(UnitPower("player", MANA)), Readable(UnitPowerMax("player", MANA))
  if type(cur) == "number" and type(max) == "number" and max > 0 then return cur / max * 100 end
  if UnitPowerPercent then
    local ok, v = pcall(UnitPowerPercent, "player", MANA)
    v = ok and Readable(v) or nil
    if type(v) == "number" then return v <= 1 and v * 100 or v end
  end
end

-- What each buff means: eating, drinking or both.
local DRINK = { ["Drink"] = "drink", ["Food"] = "eat", ["Refreshment"] = "both", ["Food & Drink"] = "both" }
local DRINK_TEXT = { drink = "Drinking", eat = "Eating", both = "Eating and drinking" }
local drinkPending = false
local function EatDrinkState()
  local eat, drink = false, false
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not a then break end
    local k = DRINK[Readable(a.name) or ""]
    if k == "eat" or k == "both" then eat = true end
    if k == "drink" or k == "both" then drink = true end
  end
  return (eat and drink) and "both" or (drink and "drink") or (eat and "eat") or false
end
local oomArmed, lastOOM, drinking, lastDrink = true, 0, false, 0

local anEv = CreateFrame("Frame")
anEv:RegisterUnitEvent("UNIT_POWER_FREQUENT", "player")
anEv:RegisterUnitEvent("UNIT_AURA", "player")
anEv:RegisterEvent("PLAYER_REGEN_ENABLED")
anEv:SetScript("OnEvent", function(_, event)
  local db = ns.db
  if not db then return end
  if event == "PLAYER_REGEN_ENABLED" then oomArmed = true return end
  if event == "UNIT_POWER_FREQUENT" then
    if db.announceOOM == false or Readable(UnitPowerType("player")) ~= MANA then return end
    local pct = ManaPct()
    if not pct then return end
    if pct >= (db.announceOOMPct or 5) + 10 then oomArmed = true end
    if oomArmed and InCombatLockdown() and pct < (db.announceOOMPct or 5) and GetTime() - lastOOM > 30 then
      oomArmed, lastOOM = false, GetTime()
      Announce(db.announceOOMText or "OOM")
    end
  else -- UNIT_AURA
    if db.announceDrink == false then drinking = false return end
    local now = EatDrinkState()
    -- Wait 2 s before saying anything, then say what you're doing by then:
    -- one message ("Eating and drinking"), never "Eating" then a follow-up.
    if now and not drinking and not drinkPending and GetTime() - lastDrink > 20 then
      drinkPending = true
      C_Timer.After(2, function()
        drinkPending = false
        local s = EatDrinkState()
        if not s or (ns.db and ns.db.announceDrink == false) then return end
        lastDrink = GetTime()
        Announce(s == "drink" and ns.db.announceDrinkText or DRINK_TEXT[s])
      end)
    end
    drinking = now
  end
end)

---------------------------------------------------------------------------
-- Announce Healthstones and healing / mana potions you use:
-- "<< Mana potion used >>". Seen as one fewer in your bags right
-- after you cast something (so trading or deleting one says nothing).
---------------------------------------------------------------------------
local USE_PATTERNS = { "Healthstone$", "Healing Potion$", "Mana Potion$" }
local USE_TEXT = { ["Healthstone$"] = "<< Healthstone used >>", ["Healing Potion$"] = "<< Health potion used >>",
  ["Mana Potion$"] = "<< Mana potion used >>" }
local useCounts, lastCast = nil, 0
local function CountUsables()
  if not (C_Container and C_Container.GetContainerNumSlots) then return nil end
  local out = {}
  for bag = 0, 4 do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local link = info and Readable(info.hyperlink)
      local name = type(link) == "string" and link:match("%[(.-)%]")
      if name then
        for _, pat in ipairs(USE_PATTERNS) do
          if name:find(pat) then out[pat] = (out[pat] or 0) + (Readable(info.stackCount) or 1) break end
        end
      end
    end
  end
  return out
end
local useEv = CreateFrame("Frame")
useEv:RegisterEvent("BAG_UPDATE_DELAYED")
useEv:RegisterEvent("PLAYER_ENTERING_WORLD")
useEv:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
useEv:SetScript("OnEvent", function(_, event)
  if event == "UNIT_SPELLCAST_SUCCEEDED" then lastCast = GetTime() return end
  ns.SafeCall("used announce", function()
    local now = CountUsables()
    if not now then return end
    local before = useCounts
    useCounts = now
    if not before or event ~= "BAG_UPDATE_DELAYED" then return end
    if not ns.db or ns.db.announceUsed == false or GetTime() - lastCast > 3 then return end
    for name, n in pairs(before) do
      if (now[name] or 0) < n then Announce(USE_TEXT[name]) return end
    end
  end)
end)

---------------------------------------------------------------------------
-- Announce crowd control on you: "Silenced", "Polymorphed" (you can't heal)
---------------------------------------------------------------------------
-- Loss-of-control types that stop you casting heals.
local CC_CAST = { SILENCE = "Silenced", PACIFYSILENCE = "Silenced", CONFUSE = "Polymorphed",
  POSSESS = "Mind controlled", CHARM = "Mind controlled", SCHOOL_INTERRUPT = "Interrupted (locked out)" }
local CC_OTHER = { STUN = "Stunned", STUN_MECHANIC = "Stunned", FEAR = "Feared", FEAR_MECHANIC = "Feared",
  SLEEP = "Asleep" }
-- Fallback when loss-of-control data is hidden: debuff names on you.
local CC_NAMES = { { "^Polymorph", "Polymorphed" }, { "^Hex$", "Hexed" }, { "^Silence", "Silenced" },
  { "^Counterspell", "Interrupted (locked out)" }, { "^Fear$", "Feared" }, { "^Psychic Scream", "Feared" },
  { "^Howl of Terror", "Feared" }, { "^Intimidating Shout", "Feared" }, { "Mind Control", "Mind controlled" } }
local lastCC = {}

local function SayCC(text, secs)
  local db = ns.db
  if not db or db.announceCC == false then return end
  if lastCC[text] and GetTime() - lastCC[text] < 6 then return end
  lastCC[text] = GetTime()
  local msg = text
  if type(secs) == "number" and secs >= 1 and secs < 60 then msg = ("%s (%d s)"):format(text, math.floor(secs + 0.5)) end
  Announce(msg .. " - can't heal")
end

local function CheckLOC()
  local L = C_LossOfControl
  if not L then return false end
  local count = L.GetActiveLossOfControlDataCount and Readable(L.GetActiveLossOfControlDataCount())
  if type(count) ~= "number" then return false end
  for i = 1, count do
    local ok, d = pcall(L.GetActiveLossOfControlData, i)
    if ok and d then
      local t = Readable(d.locType)
      local text = t and (CC_CAST[t] or (ns.db.announceCCStun ~= false and CC_OTHER[t]))
      if text then
        local shown = Readable(d.displayText)
        if type(shown) == "string" and shown ~= "" and t ~= "SCHOOL_INTERRUPT" then text = shown end
        SayCC(text, Readable(d.duration))
      end
    end
  end
  return true
end

local function CheckDebuffs()
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HARMFUL")
    if not ok or not a then break end
    local n = Readable(a.name)
    if type(n) == "string" then
      for _, p in ipairs(CC_NAMES) do
        if n:find(p[1]) and (p[2] ~= "Feared" or ns.db.announceCCStun ~= false) then
          local exp = Readable(a.expirationTime)
          SayCC(p[2], type(exp) == "number" and exp > 0 and (exp - GetTime()) or nil)
        end
      end
    end
  end
end

local ccEv = CreateFrame("Frame")
for _, e in ipairs({ "LOSS_OF_CONTROL_ADDED", "LOSS_OF_CONTROL_UPDATE" }) do pcall(ccEv.RegisterEvent, ccEv, e) end
ccEv:RegisterUnitEvent("UNIT_AURA", "player")
ccEv:SetScript("OnEvent", function(_, event)
  if not ns.db or ns.db.announceCC == false then return end
  if event == "UNIT_AURA" then
    if not ns.locWorks then CheckDebuffs() end
  else
    if CheckLOC() then ns.locWorks = true else CheckDebuffs() end
  end
end)

---------------------------------------------------------------------------
-- Minimap button: left-click settings, right-click lock / unlock (test mode)
---------------------------------------------------------------------------
local mm
local function PlaceMM()
  local a = math.rad(ns.db.minimapAngle or 210)
  local r = (Minimap:GetWidth() or 140) / 2 + 5
  mm:ClearAllPoints()
  mm:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
local function ToggleLock()
  local db = ns.db
  db.locked = not db.locked
  db.unlocked = not db.locked
  if not ns.AfterCombat("lock", ns.ApplyLock) then ns.Print("Will apply after combat.") end
  ns.Print(db.locked and "Frames locked." or "Frames unlocked (test mode): drag to move. Right-click the minimap button to lock again.")
end
function ns.ApplyMinimapButton()
  if not Minimap or not ns.db then return end
  if not mm then
    mm = CreateFrame("Button", "LumenMinimapButton", Minimap)
    mm:SetSize(31, 31)
    mm:SetFrameStrata("MEDIUM")
    mm:SetFrameLevel(8)
    local bg = mm:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = mm:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\Spell_Holy_FlashHeal")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local border = mm:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")
    mm:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    mm:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    mm:RegisterForDrag("LeftButton")
    mm:SetScript("OnDragStart", function(self)
      self:SetScript("OnUpdate", function()
        local mx, my = Minimap:GetCenter()
        local cx, cy = GetCursorPosition()
        local sc = Minimap:GetEffectiveScale()
        local atan2 = math.atan2 or atan2
        ns.db.minimapAngle = math.deg(atan2(cy / sc - my, cx / sc - mx))
        PlaceMM()
      end)
    end)
    mm:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    mm:SetScript("OnClick", function(_, button)
      if button == "RightButton" then ToggleLock() elseif ns.OpenOptions then ns.OpenOptions() end
    end)
    mm:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:SetText("|cff7fd4ffLumen|r Frames")
      GameTooltip:AddLine("Left-click: settings", 1, 1, 1)
      GameTooltip:AddLine("Right-click: " .. (ns.db.locked and "unlock frames (test mode)" or "lock frames"), 1, 1, 1)
      GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    mm:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end
  PlaceMM()
  mm:SetShown(ns.db.minimapButton ~= false)
end
local mmEv = CreateFrame("Frame")
mmEv:RegisterEvent("PLAYER_LOGIN")
mmEv:SetScript("OnEvent", function() ns.SafeCall("minimap button", ns.ApplyMinimapButton) end)

---------------------------------------------------------------------------
-- Cooldown tracker: a row with your own big heals and cooldowns, and a
-- second row with group cooldowns (Innervate, Power Infusion, Mana Tide...)
-- that party members used where the game shows the cast.
-- The countdown on your own icons is drawn by the game itself, so it keeps
-- working in combat even where the numbers are hidden from addons.
---------------------------------------------------------------------------
local CD_OWN = {
  PRIEST = { "Inner Focus", "Power Infusion", "Pain Suppression", "Guardian Spirit",
    "Prayer of Mending", "Desperate Prayer", "Fear Ward", "Psychic Scream", "Fade", "Shadowfiend",
    "Hymn of Hope", "Divine Hymn", "Lightwell", "Circle of Healing", "Penance" },
  DRUID = { "Swiftmend", "Nature's Swiftness", "Innervate", "Rebirth", "Tranquility", "Barkskin",
    "Wild Growth", "Tree of Life" },
  SHAMAN = { "Nature's Swiftness", "Mana Tide Totem", "Riptide", "Earth Shield", "Reincarnation",
    "Bloodlust", "Heroism", "Earth Elemental Totem", "Grounding Totem" },
  PALADIN = { "Holy Shock", "Divine Favor", "Divine Illumination", "Lay on Hands", "Divine Shield",
    "Divine Protection", "Blessing of Protection", "Hand of Protection", "Blessing of Freedom",
    "Hand of Freedom", "Aura Mastery", "Divine Intervention", "Hammer of Justice" },
}
-- Group cooldowns: name -> seconds (classic values; Forever may differ).
local CD_GROUP = {
  ["Innervate"] = 360, ["Power Infusion"] = 180, ["Pain Suppression"] = 180, ["Guardian Spirit"] = 180,
  ["Mana Tide Totem"] = 300, ["Bloodlust"] = 600, ["Heroism"] = 600, ["Rebirth"] = 1200,
  ["Soulstone Resurrection"] = 1800, ["Tranquility"] = 480, ["Lay on Hands"] = 3600,
  ["Divine Intervention"] = 3600, ["Hymn of Hope"] = 360, ["Divine Hymn"] = 480,
  ["Nature's Swiftness"] = 180, ["Blessing of Protection"] = 300, ["Hand of Protection"] = 300,
}

local function KnownSpell(name)
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, name)
    local id = ok and info and Readable(info.spellID)
    if id then
      if IsPlayerSpell and IsPlayerSpell(id) then return id end
      if IsSpellKnown and IsSpellKnown(id) then return id end
      if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok2, k = pcall(C_SpellBook.IsSpellKnown, id)
        if ok2 and k then return id end
      end
    end
  end
  if GetSpellInfo then
    local _, _, _, _, _, _, id = GetSpellInfo(name)
    if id then return id end
  end
end

local cdBar = CreateFrame("Frame", "LumenCooldownBar", UIParent, "BackdropTemplate")
cdBar:SetSize(100, 30)
cdBar:SetClampedToScreen(true)
cdBar:SetMovable(true)
cdBar:RegisterForDrag("LeftButton")
cdBar:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8" })
cdBar:SetBackdropColor(0, 0, 0, 0)
cdBar:Hide()
cdBar:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving() end end)
cdBar:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  ns.db.cdBarX, ns.db.cdBarY = self:GetCenter()
end)

local ownIcons, grpIcons = {}, {}
local ownList = {}   -- { name, id }
local grpUsed = {}   -- key -> { name, who, start, dur, icon }
local innervateSeen   -- aura instance of the Innervate on you already noted

local function MakeIcon(list, i)
  if list[i] then return list[i] end
  local b = CreateFrame("Frame", nil, cdBar)
  b.tex = b:CreateTexture(nil, "ARTWORK")
  b.tex:SetAllPoints()
  b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.cd = CreateFrame("Cooldown", nil, b, "CooldownFrameTemplate")
  b.cd:SetAllPoints()
  if b.cd.SetHideCountdownNumbers then b.cd:SetHideCountdownNumbers(false) end
  b.who = b:CreateFontString(nil, "OVERLAY")
  b.who:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
  b.who:SetPoint("TOP", b, "BOTTOM", 0, -1)
  b.timer = b:CreateFontString(nil, "OVERLAY")
  b.timer:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE")
  b.timer:SetPoint("CENTER")
  b:EnableMouse(false)
  b:SetScript("OnEnter", function(self)
    if not self.spell then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(self.spell, 1, 0.82, 0)
    if self.whoName then GameTooltip:AddLine("Used by " .. self.whoName, 1, 1, 1) end
    if self.onName then GameTooltip:AddLine("On " .. self.onName, 1, 1, 1) end
    if self.readyAt then
      local left = self.readyAt - GetTime()
      if left > 0 then GameTooltip:AddLine(("Ready again in %d:%02d"):format(left / 60, left % 60), 0.6, 1, 0.6) end
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  list[i] = b
  return b
end

local function SpellIcon(name)
  if C_Spell and C_Spell.GetSpellTexture then
    local ok, t = pcall(C_Spell.GetSpellTexture, name)
    if ok and t then return t end
  end
  return GetSpellTexture and GetSpellTexture(name) or 134400
end

local function BuildOwn()
  wipe(ownList)
  local _, class = UnitClass("player")
  local seen = {}
  for _, n in ipairs(CD_OWN[class] or {}) do
    local id = KnownSpell(n)
    if id and not seen[id] and not (ns.db.cdHidden and ns.db.cdHidden[n]) then
      seen[id] = true
      ownList[#ownList + 1] = { name = n, id = id }
    end
  end
end
ns.CooldownSpellList = function()
  local _, class = UnitClass("player")
  return CD_OWN[class] or {}
end

-- Own cooldown: returns start, duration (maybe secret), and whether it is a
-- real cooldown (not just the global one) when that can be read.
local function OwnCooldown(id)
  if C_Spell and C_Spell.GetSpellCooldown then
    local ok, info = pcall(C_Spell.GetSpellCooldown, id)
    if ok and info then
      local onGCD = Readable(info.isOnGCD)
      return info.startTime, info.duration, onGCD
    end
  end
  if GetSpellCooldown then
    local ok, s, d = pcall(GetSpellCooldown, id)
    if ok then return s, d end
  end
end

local function PlaceCD()
  local db = ns.db
  cdBar:ClearAllPoints()
  if db.cdBarX and db.cdBarY then
    cdBar:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.cdBarX, db.cdBarY)
  else
    cdBar:SetPoint("CENTER", UIParent, "CENTER", 0, -230)
  end
  local unlocked = not db.locked
  cdBar:EnableMouse(unlocked)
  cdBar:SetFrameStrata(unlocked and "FULLSCREEN_DIALOG" or "MEDIUM")
  cdBar:SetBackdropColor(0.5, 0.83, 1, unlocked and 0.35 or 0)
end
ns.PlaceCooldownBar = PlaceCD
if ns.ApplyLock then hooksecurefunc(ns, "ApplyLock", function() if ns.db then PlaceCD() end end) end

local function UpdateCD()
  local db = ns.db
  if not db or db.cdBar == false or (db.cdBarGroupOnly and not IsInGroup()) then cdBar:Hide() return end
  local size, gap = db.cdBarSize or 30, 4
  local now = GetTime()
  -- Own row.
  local n = 0
  for _, sp in ipairs(ownList) do
    n = n + 1
    local b = MakeIcon(ownIcons, n)
    b:SetSize(size, size)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", cdBar, "TOPLEFT", (n - 1) * (size + gap), 0)
    b.tex:SetTexture(SpellIcon(sp.id))
    b.spell, b.whoName, b.onName, b.readyAt = sp.name, nil, nil, nil
    b.who:SetText("")
    b.timer:SetText("")
    local s, d, onGCD = OwnCooldown(sp.id)
    local rs, rd = Readable(s), Readable(d)
    if rs and rd then
      local real = rd > 1.6 and onGCD ~= true
      if real then b.cd:SetCooldown(rs, rd) else b.cd:Clear() end
      b.tex:SetDesaturated(real and (rs + rd - now) > 0)
    elseif s and d then
      pcall(b.cd.SetCooldown, b.cd, s, d) -- hidden numbers: the game draws it
      b.tex:SetDesaturated(false)
    else
      b.cd:Clear()
      b.tex:SetDesaturated(false)
    end
    b:EnableMouse(db.locked and true or false)
    b:Show()
  end
  for i = n + 1, #ownIcons do ownIcons[i]:Hide() end
  -- Group row (only what's on cooldown right now).
  local m = 0
  if db.cdBarGroup ~= false then
    local list = {}
    for k, e in pairs(grpUsed) do
      if now >= e.start + e.dur then
        grpUsed[k] = nil
        if e.name == "Innervate" and db.innervateNote ~= false then
          print(("|cff66ccffLumen|r %s's Innervate is ready again."):format(e.who or "?"))
        end
      else list[#list + 1] = e end
    end
    table.sort(list, function(a, b) return a.start + a.dur < b.start + b.dur end)
    local gs = math.floor(size * 0.8)
    for _, e in ipairs(list) do
      m = m + 1
      local b = MakeIcon(grpIcons, m)
      b:SetSize(gs, gs)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", cdBar, "TOPLEFT", (m - 1) * (gs + gap + 6), -(n > 0 and size + 6 or 0))
      b.tex:SetTexture(e.icon or SpellIcon(e.name))
      b.tex:SetDesaturated(false)
      b.cd:SetCooldown(e.start, e.dur)
      b.spell, b.whoName, b.onName, b.readyAt = e.name, e.who, e.target, e.start + e.dur
      b.who:SetFont(STANDARD_TEXT_FONT, 9, "OUTLINE")
      b.who:SetText((e.who or ""):sub(1, 6))
      b:EnableMouse(db.locked and true or false)
      b:Show()
    end
  end
  for i = m + 1, #grpIcons do grpIcons[i]:Hide() end
  if n == 0 and m == 0 and db.locked then cdBar:Hide() return end
  local cols = math.max(n, 1)
  cdBar:SetSize(math.max(size, cols * (size + gap) - gap), (n > 0 and size or 0) + (m > 0 and (size * 0.8 + 18) or 0) + 2)
  cdBar:Show()
end
ns.UpdateCooldownBar = UpdateCD

local cdEv = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SPELLS_CHANGED", "SPELL_UPDATE_COOLDOWN", "UNIT_SPELLCAST_SUCCEEDED",
  "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD" }) do pcall(cdEv.RegisterEvent, cdEv, e) end
pcall(cdEv.RegisterUnitEvent, cdEv, "UNIT_AURA", "player")
cdEv:SetScript("OnEvent", function(_, event, unit, _, spellID)
  if not ns.db then return end
  if event == "UNIT_SPELLCAST_SUCCEEDED" then
    if ns.db.cdBarGroup == false or not unit or unit == "player" then return end
    if not (unit:match("^party%d") or unit:match("^raid%d")) then return end
    local id = Readable(spellID)
    if not id then return end
    local name
    if C_Spell and C_Spell.GetSpellName then local ok, v = pcall(C_Spell.GetSpellName, id) name = ok and Readable(v) end
    if not name and GetSpellInfo then name = GetSpellInfo(id) end
    local dur = name and CD_GROUP[name]
    if not dur then return end
    local who = Readable(UnitName(unit)) or "?"
    local target
    if name == "Innervate" then
      -- The cast event has no target: the druid's own target if it's a
      -- friend, else the druid themself (Innervate on nobody = self).
      local tu = unit .. "target"
      if Readable(UnitExists(tu)) and Readable(UnitIsFriend(unit, tu)) then target = Readable(UnitName(tu)) end
      target = target or who
    end
    grpUsed[who .. ":" .. name] = { name = name, who = who, target = target, start = GetTime(), dur = dur, icon = SpellIcon(id) }
    if name == "Innervate" and ns.db.innervateNote ~= false then
      print(("|cff66ccffLumen|r %s cast Innervate on %s. Ready again in %d min."):format(who, target or "?", dur / 60))
    end
    ns.SafeCall("cooldowns", UpdateCD)
    return
  end
  if event == "UNIT_AURA" then
    -- Innervate on YOU when the cast itself was hidden (spell id secret in
    -- combat): your own buffs stay readable more often than others' casts.
    if unit ~= "player" or ns.db.cdBarGroup == false then return end
    local ok, a = false, nil
    if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, 29166) end
    if not (ok and a) then innervateSeen = nil return end
    local iid = Readable(a.auraInstanceID) or true
    if innervateSeen == iid then return end
    innervateSeen = iid
    for _, e in pairs(grpUsed) do
      if e.name == "Innervate" and GetTime() - e.start < 5 then return end -- the cast was seen
    end
    local who
    local src = Readable(a.sourceUnit)
    if src and src ~= "player" then who = Readable(UnitName(src)) end
    if not who then -- one druid in the group: it was them
      local found = 0
      for i = 1, 4 do
        local u = "party" .. i
        if UnitExists(u) and Readable(select(2, UnitClass(u))) == "DRUID" then found = found + 1 who = Readable(UnitName(u)) end
      end
      if found ~= 1 then who = nil end
    end
    if not who then return end
    local me = Readable(UnitName("player")) or "you"
    grpUsed[who .. ":Innervate"] = { name = "Innervate", who = who, target = me, start = GetTime(), dur = CD_GROUP["Innervate"], icon = SpellIcon(29166) }
    if ns.db.innervateNote ~= false then
      print(("|cff66ccffLumen|r %s cast Innervate on you. Ready again in %d min."):format(who, CD_GROUP["Innervate"] / 60))
    end
    ns.SafeCall("cooldowns", UpdateCD)
    return
  end
  if event ~= "SPELL_UPDATE_COOLDOWN" then
    BuildOwn()
    PlaceCD()
  end
  ns.SafeCall("cooldowns", UpdateCD)
end)
local cdAcc = 0
cdEv:SetScript("OnUpdate", function(_, dt)
  cdAcc = cdAcc + dt
  if cdAcc < 1 then return end
  cdAcc = 0
  if ns.db then ns.SafeCall("cooldowns", UpdateCD) end
end)
function ns.RebuildCooldownBar() if ns.db then BuildOwn() PlaceCD() UpdateCD() end end

---------------------------------------------------------------------------
-- Aggro alert: when YOU (not the tank) pull a monster's attention in a
-- group: a sound, a warning on screen and a pulsing glow on your frames.
---------------------------------------------------------------------------
local hadAggro, lastAggroSound = false, 0

local function Glow(btn, on)
  if not btn or not btn.content then return end
  if not btn.selfAggro then
    if not on then return end
    local g = CreateFrame("Frame", nil, btn.content, "BackdropTemplate")
    g:SetPoint("TOPLEFT", -6, 6)
    g:SetPoint("BOTTOMRIGHT", 6, -6)
    g:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 3 })
    g:SetBackdropBorderColor(1, 0.35, 0, 1)
    g:SetFrameLevel((btn.content:GetFrameLevel() or 1) + 8)
    local ag = g:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1) a:SetToAlpha(0.25) a:SetDuration(0.45)
    g.anim = ag
    g:Hide()
    btn.selfAggro = g
  end
  local g = btn.selfAggro
  if on then
    if not g:IsShown() then g:Show() g.anim:Play() end
  elseif g:IsShown() then
    g.anim:Stop() g:Hide()
  end
end

local function OwnFrames(fn)
  if ns.playerPlate then fn(ns.playerPlate) end
  local h = LumenFramesPartyHeader
  if h then
    for _, c in ipairs({ h:GetChildren() }) do
      if c.content and c.unit and UnitIsUnit and UnitIsUnit(c.unit, "player") then fn(c) end
    end
  end
end

local function CheckAggro()
  local db = ns.db
  local on = false
  if db and db.aggroAlert ~= false and IsInGroup() then
    local role = UnitGroupRolesAssigned and UnitGroupRolesAssigned("player")
    if role ~= "TANK" then
      local ok, st = pcall(UnitThreatSituation, "player")
      st = ok and Readable(st)
      on = st ~= nil and st >= 2
    end
  end
  if on and not hadAggro then
    if db.aggroAlertSound ~= false and GetTime() - lastAggroSound > 3 then
      lastAggroSound = GetTime()
      pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    end
    if db.aggroAlertText ~= false and RaidNotice_AddMessage and RaidWarningFrame then
      pcall(RaidNotice_AddMessage, RaidWarningFrame, "You have aggro!", { r = 1, g = 0.4, b = 0.1 })
    end
  end
  hadAggro = on
  OwnFrames(function(b) Glow(b, on and db.aggroAlertGlow ~= false) end)
end
ns.CheckSelfAggro = CheckAggro

local aggroEv = CreateFrame("Frame")
aggroEv:RegisterUnitEvent("UNIT_THREAT_SITUATION_UPDATE", "player")
aggroEv:RegisterEvent("PLAYER_REGEN_ENABLED")
aggroEv:RegisterEvent("GROUP_ROSTER_UPDATE")
aggroEv:SetScript("OnEvent", function() ns.SafeCall("aggro alert", CheckAggro) end)


---------------------------------------------------------------------------
-- Dispel alert: a sound and a flash on the frame when a group member gets a
-- debuff you can remove. Each debuff alerts once (by its aura id when the
-- game shows it), and at most one sound every 2 seconds.
---------------------------------------------------------------------------
local SK = SOUNDKIT or {}
local DISPEL_SOUNDS = { ping = 3175, warning = 8959, whisper = 3081, ready = 8960,
  chime = SK.ALARM_CLOCK_WARNING_2 or 12867,
  -- Soft, short ones (user found the chime annoying, 2026-12-25):
  click = SK.IG_MAINMENU_OPTION_CHECKBOX_ON or 856, page = SK.IG_CHARACTER_INFO_TAB or 841,
  coin = SK.LOOT_WINDOW_COIN_SOUND or 120, book = SK.IG_SPELLBOOK_OPEN or 829 }
function ns.PlayDispelSound(key)
  local snd = DISPEL_SOUNDS[key or ""]
  if snd then pcall(PlaySound, snd, "Master") end
end
local dispelSeen = setmetatable({}, { __mode = "k" }) -- btn -> { had = bool, ids = {} }
local lastDispelSound = 0

local function DispelFlash(btn)
  if not btn.content or not btn.health then return end
  local fl = btn.dispelFlash
  if not fl then
    fl = btn.health:CreateTexture(nil, "OVERLAY", nil, 7)
    fl:SetAllPoints(btn.health)
    fl:SetColorTexture(1, 1, 1, 1)
    fl:SetAlpha(0)
    local ag = fl:CreateAnimationGroup()
    local a1 = ag:CreateAnimation("Alpha")
    a1:SetFromAlpha(0) a1:SetToAlpha(0.8) a1:SetDuration(0.12) a1:SetOrder(1)
    local a2 = ag:CreateAnimation("Alpha")
    a2:SetFromAlpha(0.8) a2:SetToAlpha(0) a2:SetDuration(0.35) a2:SetOrder(2)
    ag:SetLooping("NONE")
    ag:SetScript("OnFinished", function() fl:SetAlpha(0) end)
    fl.anim = ag
    btn.dispelFlash = fl
  end
  -- Twice, so it catches the eye.
  fl.anim:Stop()
  fl.anim:Play()
  C_Timer.After(0.5, function() if fl.anim then fl.anim:Play() end end)
end

function ns.DispelAlert(btn, unit, aura)
  local db = ns.db
  if not db or db.dispelAlert == false then return end
  if btn.kind == "target" or btn.kind == "tot" or btn.isPet then return end
  if db.locked == false then return end -- test mode shows fake debuffs
  local st = dispelSeen[btn]
  if not st then st = { had = false, ids = {} } dispelSeen[btn] = st end
  -- Not surely yours (type hidden right now): no alert, but keep the memory,
  -- so the same debuff doesn't alert again when its type shows up.
  if aura and ns.DispelSure and not ns.DispelSure(aura) then return end
  if not aura then st.had = false wipe(st.ids) return end
  local id = Readable(aura.auraInstanceID)
  local new
  if id then
    new = not st.ids[id]
    st.ids[id] = true
  else
    new = not st.had
  end
  st.had = true
  if not new then return end
  if db.dispelAlertGroupOnly ~= false and not IsInGroup() then return end
  if db.dispelAlertFlash ~= false then DispelFlash(btn) end
  local snd = DISPEL_SOUNDS[db.dispelAlertSound or "click"]
  if snd and GetTime() - lastDispelSound > 2 then
    lastDispelSound = GetTime()
    pcall(PlaySound, snd, "Master")
  end
end


---------------------------------------------------------------------------
-- Click a missing-buff icon to cast that buff on the player. Casting needs
-- a secure button, so a small one lies over each shown reminder icon. It is
-- only placed out of combat (the game locks secure buttons in combat); in
-- combat it steps away and clicks go to the frame as before.
---------------------------------------------------------------------------
local clickPool = {}
local function ClickFor(ic)
  local b = clickPool[ic]
  if b then return b end
  b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
  b:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
  b:SetAttribute("type1", "spell")
  if b.SetPassThroughButtons then pcall(b.SetPassThroughButtons, b, "RightButton", "MiddleButton", "Button4", "Button5") end
  b:SetFrameStrata("HIGH")
  b:HookScript("OnEnter", function(self)
    local i = self.icon
    if not i then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    if i.lumenDispel then
      local shownAura = i.auraUnit and i.auraInstance and GameTooltip.SetUnitDebuffByAuraInstanceID
        and pcall(GameTooltip.SetUnitDebuffByAuraInstanceID, GameTooltip, i.auraUnit, i.auraInstance)
      if not shownAura then GameTooltip:SetText(tostring(i.lumenDispel), 1, 0.82, 0) end
      GameTooltip:AddLine("Click: " .. tostring(i.lumenCast), 0.6, 1, 0.6)
      GameTooltip:Show()
      return
    end
    GameTooltip:SetText("Missing: " .. tostring(i.lumenMissing or i.lumenCast or "?"), 1, 0.82, 0)
    if i.lumenUseItem then
      local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(i.lumenUseItem)
      GameTooltip:AddLine("Click: use " .. tostring(name or "it again"), 0.6, 1, 0.6)
    else
      GameTooltip:AddLine("Click: cast " .. tostring(i.lumenCast), 0.6, 1, 0.6)
    end
    GameTooltip:Show()
  end)
  b:HookScript("OnLeave", function() GameTooltip:Hide() end)
  b:Hide()
  clickPool[ic] = b
  return b
end

local function SyncMissingClicks()
  if InCombatLockdown() then return end
  local db = ns.db
  if not db then return end
  for ic in pairs(ns.missingIcons) do
    local btn = ic.lumenCastBtn
    local on
    if ic.lumenDispel then on = db.debuffClickDispel ~= false else on = db.missingClickCast ~= false end
    local ok = on and ic:IsVisible() and (ic.lumenCast or ic.lumenUseItem) and ic.lumenCastUnit and btn
      and btn.kind ~= "target" and btn.kind ~= "tot" and not btn.isPet
    local b = clickPool[ic]
    if ok then
      b = b or ClickFor(ic)
      b.icon = ic
      if ic.lumenUseItem then
        b:SetAttribute("type1", "item")
        b:SetAttribute("item1", "item:" .. ic.lumenUseItem)
        b:SetAttribute("spell1", nil)
      else
        b:SetAttribute("type1", "spell")
        b:SetAttribute("spell1", ic.lumenCast)
        b:SetAttribute("item1", nil)
      end
      b:SetAttribute("unit", ic.lumenCastUnit)
      b:ClearAllPoints()
      b:SetAllPoints(ic)
      b:Show()
    elseif b and b:IsShown() then
      b:Hide()
      b:ClearAllPoints()
    end
  end
end

local mcEv = CreateFrame("Frame")
mcEv:RegisterEvent("PLAYER_REGEN_DISABLED")
mcEv:SetScript("OnEvent", function()
  -- Still allowed here, just before combat locks secure buttons.
  for _, b in pairs(clickPool) do pcall(b.Hide, b) pcall(b.ClearAllPoints, b) end
end)
local mcAcc = 0
mcEv:SetScript("OnUpdate", function(_, dt)
  mcAcc = mcAcc + dt
  if mcAcc < 0.3 then return end
  mcAcc = 0
  ns.SafeCall("missing buff click", SyncMissingClicks)
end)

---------------------------------------------------------------------------
-- Enchant hints: hovering a piece of gear with no enchant lists good
-- enchants (and Leatherworking armor kits) for that slot, picked for your
-- role (healer / caster / melee / tank) from your talents. Names are the
-- ones WoW Forever uses (e.g. "Enchant Chest - Major Intellect" is the old
-- Major Mana), checked against a Forever enchant list (LibItemEnchant_Forever).
---------------------------------------------------------------------------
local KIT = "Rugged Armor Kit (Leatherworking)"
local ZG_HEAL = { PRIEST = "Prophetic Aura", PALADIN = "Syncretist's Sigil", DRUID = "Animist's Caress",
  SHAMAN = "Vodouisant's Vigilant Embrace" }
local CASTER_GLOVES = { MAGE = { "Fire Power", "Frost Power" }, WARLOCK = { "Shadow Power", "Fire Power" },
  PRIEST = { "Shadow Power" }, DRUID = { "Arcane Power" }, SHAMAN = { "Fire Power", "Frost Power" } }

local ENCH = {
  healer = {
    HEAD = { "@zg", "Lesser Arcanum of Rumination (Dire Maul)" },
    LEGS = { "@zg", "Lesser Arcanum of Rumination (Dire Maul)", KIT },
    SHOULDER = { "Zandalar Signet of Serenity (Zul'Gurub)" },
    BACK = { "Enchant Cloak - Subtlety", "Enchant Cloak - Superior Defense" },
    CHEST = { "Enchant Chest - Greater Stats", "Enchant Chest - Major Intellect", KIT },
    WRIST = { "Enchant Bracer - Healing Power", "Enchant Bracer - Mana Regeneration", "Enchant Bracer - Greater Intellect" },
    HANDS = { "Enchant Gloves - Healing Power", KIT },
    FEET = { "Enchant Boots - Minor Speed", "Enchant Boots - Spirit", KIT },
    WEAPON1H = { "Enchant Weapon - Healing Power", "Enchant Weapon - Mighty Intellect", "Enchant Weapon - Mighty Spirit" },
    WEAPON2H = { "Enchant 2H Weapon - Mighty Healing Power", "Enchant 2H Weapon - Major Intellect", "Enchant 2H Weapon - Major Spirit" },
    SHIELD = { "Enchant Shield - Superior Spirit", "Enchant Shield - Stamina" },
    OFFHAND = { "Enchant Off-Hand - Excellent Spirit" },
  },
  caster = {
    HEAD = { "Arcanum of Focus (Zul'Gurub)", "Lesser Arcanum of Rumination (Dire Maul)" },
    LEGS = { "Arcanum of Focus (Zul'Gurub)", "Lesser Arcanum of Rumination (Dire Maul)", KIT },
    SHOULDER = { "Zandalar Signet of Mojo (Zul'Gurub)" },
    BACK = { "Enchant Cloak - Subtlety", "Enchant Cloak - Superior Defense" },
    CHEST = { "Enchant Chest - Greater Stats", "Enchant Chest - Major Intellect", KIT },
    WRIST = { "Enchant Bracer - Greater Spellpower", "Enchant Bracer - Greater Intellect" },
    HANDS = { "@gloves", KIT },
    FEET = { "Enchant Boots - Minor Speed", "Enchant Boots - Greater Stamina", KIT },
    WEAPON1H = { "Enchant Weapon - Spell Power", "Enchant Weapon - Mighty Intellect" },
    WEAPON2H = { "Enchant 2H Weapon - Mighty Spell Power", "Enchant 2H Weapon - Major Intellect" },
    SHIELD = { "Enchant Shield - Stamina" },
  },
  strength = {
    HEAD = { "Lesser Arcanum of Voracity, Strength (Dire Maul)" },
    LEGS = { "Lesser Arcanum of Voracity, Strength (Dire Maul)", KIT },
    SHOULDER = { "Zandalar Signet of Might (Zul'Gurub)" },
    BACK = { "Enchant Cloak - Agility", "Enchant Cloak - Lesser Agility" },
    CHEST = { "Enchant Chest - Greater Stats", "Enchant Chest - Major Stamina", KIT },
    WRIST = { "Enchant Bracer - Superior Strength", "Enchant Bracer - Strength" },
    HANDS = { "Enchant Gloves - Greater Strength", KIT },
    FEET = { "Enchant Boots - Minor Speed", "Enchant Boots - Agility", KIT },
    WEAPON1H = { "Enchant Weapon - Crusader", "Enchant Weapon - Strength" },
    WEAPON2H = { "Enchant Weapon - Crusader", "Enchant 2H Weapon - Superior Impact", "Enchant 2H Weapon - Strength" },
    SHIELD = { "Enchant Shield - Stamina" },
  },
  agility = {
    HEAD = { "Lesser Arcanum of Voracity, Agility (Dire Maul)" },
    LEGS = { "Lesser Arcanum of Voracity, Agility (Dire Maul)", KIT },
    SHOULDER = { "Zandalar Signet of Might (Zul'Gurub)" },
    BACK = { "Enchant Cloak - Agility", "Enchant Cloak - Lesser Agility" },
    CHEST = { "Enchant Chest - Greater Stats", "Enchant Chest - Major Stamina", KIT },
    WRIST = { "Enchant Bracer - Superior Strength", "Enchant Bracer - Agility" },
    HANDS = { "Enchant Gloves - Greater Agility", KIT },
    FEET = { "Enchant Boots - Agility", "Enchant Boots - Minor Speed", KIT },
    WEAPON1H = { "Enchant Weapon - Crusader", "Enchant Weapon - Agility" },
    WEAPON2H = { "Enchant 2H Weapon - Agility", "Enchant Weapon - Crusader" },
  },
  tank = {
    HEAD = { "Lesser Arcanum of Constitution (Dire Maul)", "Arcanum of Protection (Zul'Gurub)" },
    LEGS = { "Lesser Arcanum of Constitution (Dire Maul)", "Arcanum of Protection (Zul'Gurub)", KIT },
    SHOULDER = { "Zandalar Signet of Might (Zul'Gurub)" },
    BACK = { "Enchant Cloak - Superior Defense", "Enchant Cloak - Agility" },
    CHEST = { "Enchant Chest - Major Stamina", "Enchant Chest - Greater Stats", KIT },
    WRIST = { "Enchant Bracer - Superior Stamina", "Enchant Bracer - Superior Deflection" },
    HANDS = { "Enchant Gloves - Threat", "Enchant Gloves - Greater Agility", KIT },
    FEET = { "Enchant Boots - Greater Stamina", "Enchant Boots - Agility", KIT },
    WEAPON1H = { "Enchant Weapon - Crusader", "Enchant Weapon - Agility" },
    WEAPON2H = { "Enchant 2H Weapon - Agility", "Enchant Weapon - Crusader" },
    SHIELD = { "Enchant Shield - Excellent Stamina", "Enchant Shield - Stamina", "Enchant Shield - Lesser Block" },
  },
}
local SLOT_OF = {
  INVTYPE_HEAD = "HEAD", INVTYPE_LEGS = "LEGS", INVTYPE_SHOULDER = "SHOULDER", INVTYPE_CLOAK = "BACK",
  INVTYPE_CHEST = "CHEST", INVTYPE_ROBE = "CHEST", INVTYPE_WRIST = "WRIST", INVTYPE_HAND = "HANDS",
  INVTYPE_FEET = "FEET", INVTYPE_WEAPON = "WEAPON1H", INVTYPE_WEAPONMAINHAND = "WEAPON1H",
  INVTYPE_WEAPONOFFHAND = "WEAPON1H", INVTYPE_2HWEAPON = "WEAPON2H", INVTYPE_SHIELD = "SHIELD",
  INVTYPE_HOLDABLE = "OFFHAND",
}
local ROLE_NAME = { healer = "healer", caster = "caster", strength = "melee (strength)",
  agility = "melee (agility)", tank = "tank" }

-- Your role from the talent tree with the most points (any client shape).
local function TreeRole(class)
  if not GetTalentTabInfo then return end
  local bestName, bestPts = nil, 0
  for i = 1, (GetNumTalentTabs and GetNumTalentTabs() or 3) do
    local r = { pcall(GetTalentTabInfo, i) }
    if r[1] then
      local name, pts
      if type(r[2]) == "number" then name, pts = r[3], r[6] else name, pts = r[2], r[4] end
      name, pts = Readable(name), Readable(pts)
      if type(pts) == "number" and type(name) == "string" and pts > bestPts then bestName, bestPts = name, pts end
    end
  end
  if not bestName then return end
  if bestName:find("Restoration") or bestName:find("Discipline") or (bestName:find("Holy") and class ~= "MAGE") then return "healer" end
  if bestName:find("Protection") then return "tank" end
  for _, w in ipairs({ "Shadow", "Balance", "Elemental", "Arcane", "Fire", "Frost", "Affliction", "Demonology", "Destruction" }) do
    if bestName:find(w) then return "caster" end
  end
  return (class == "ROGUE" or class == "HUNTER" or class == "DRUID") and "agility" or "strength"
end
local CLASS_ROLE = { PRIEST = "healer", PALADIN = "healer", DRUID = "healer", SHAMAN = "healer",
  MAGE = "caster", WARLOCK = "caster", ROGUE = "agility", HUNTER = "agility", WARRIOR = "strength" }
function ns.EnchantRole()
  local pick = ns.db and ns.db.enchantRole
  if pick and pick ~= "auto" and ENCH[pick] then return pick end
  local _, class = UnitClass("player")
  return TreeRole(class) or CLASS_ROLE[class] or "strength"
end

local function Unenchanted(link)
  if type(link) ~= "string" then return false end
  local ench = link:match("item:%-?%d+:(%-?%d*)")
  return ench == nil or ench == "" or ench == "0"
end

local function Suggestions(slot)
  local role = ns.EnchantRole()
  local list = ENCH[role] and ENCH[role][slot]
  if not list then return nil, role end
  local _, class = UnitClass("player")
  local out = {}
  for _, e in ipairs(list) do
    if e == "@zg" then
      if ZG_HEAL[class] then out[#out + 1] = ZG_HEAL[class] .. " (Zul'Gurub)" end
    elseif e == "@gloves" then
      for _, g in ipairs(CASTER_GLOVES[class] or { "Fire Power" }) do out[#out + 1] = "Enchant Gloves - " .. g end
    else
      out[#out + 1] = e
    end
  end
  return out, role
end

---------------------------------------------------------------------------
-- What you can make yourself. The game only lists your recipes while the
-- Enchanting / Leatherworking window is open, so Lumen remembers them then
-- (db.knownRecipes[character]) and ranks them per slot for your role.
---------------------------------------------------------------------------
local function Me() return Readable(UnitName("player")) or "?" end
local function RememberRecipe(name)
  if type(name) ~= "string" then return end
  if not (name:find("^Enchant ") or name:find("Armor Kit")) then return end
  local db = ns.db
  db.knownRecipes = db.knownRecipes or {}
  local mine = db.knownRecipes[Me()] or {}
  db.knownRecipes[Me()] = mine
  mine[name] = true
end
local function ScanRecipes()
  if not ns.db then return end
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local ok, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if ok and type(ids) == "table" then
      for _, id in ipairs(ids) do
        local ok2, info = pcall(C_TradeSkillUI.GetRecipeInfo, id)
        if ok2 and info and Readable(info.learned) ~= false then RememberRecipe(Readable(info.name)) end
      end
    end
  end
  if GetNumCrafts and GetCraftInfo then -- classic Enchanting window
    for i = 1, (GetNumCrafts() or 0) do
      local name, _, kind = GetCraftInfo(i)
      if kind ~= "header" then RememberRecipe(name) end
    end
  end
  if GetNumTradeSkills and GetTradeSkillInfo then -- classic Leatherworking window
    for i = 1, (GetNumTradeSkills() or 0) do
      local name, kind = GetTradeSkillInfo(i)
      if kind ~= "header" then RememberRecipe(name) end
    end
  end
end
local recipeEv = CreateFrame("Frame")
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
  "NEW_RECIPE_LEARNED", "CRAFT_SHOW", "CRAFT_UPDATE", "TRADE_SKILL_UPDATE" }) do
  pcall(recipeEv.RegisterEvent, recipeEv, e)
end
recipeEv:SetScript("OnEvent", function() ns.SafeCall("recipe scan", ScanRecipes) end)

-- Which slot an enchant recipe is for.
local RECIPE_SLOT = { Bracer = { WRIST = true }, Chest = { CHEST = true }, Cloak = { BACK = true },
  Boots = { FEET = true }, Gloves = { HANDS = true }, Shield = { SHIELD = true },
  ["2H Weapon"] = { WEAPON2H = true }, Weapon = { WEAPON1H = true, WEAPON2H = true },
  ["Off-Hand"] = { OFFHAND = true } }
local KIT_SLOTS = { CHEST = true, LEGS = true, HANDS = true, FEET = true }
local TIER = { Minor = 1, Lesser = 2, Greater = 4, Superior = 5, Major = 6, Excellent = 6, Mighty = 7 }
local KIT_TIER = { Light = 1, Medium = 2, Heavy = 3, Thick = 4, Rugged = 5 }
-- Worth of one tier step of each stat, per role. Missing = not worth it.
local WEIGHT = {
  healer = { ["Healing Power"] = 10, ["Mana Regeneration"] = 9, Stats = 7, Intellect = 6, Spirit = 5,
    Mana = 4, Stamina = 2, Health = 1.5, Defense = 1, Armor = 0.5, Protection = 0.5, Deflection = 0.5 },
  caster = { ["Spell Power"] = 10, Spellpower = 10, Stats = 7, Intellect = 6, Mana = 4, Spirit = 3,
    Stamina = 2.5, Health = 1.5, Armor = 0.5, Protection = 0.5 },
  strength = { Crusader = 30, Strength = 7, Stats = 7, Agility = 5, Impact = 6, Striking = 5, Stamina = 2,
    Health = 1.5, Armor = 0.5, Protection = 0.5 },
  agility = { Crusader = 30, Agility = 8, Stats = 7, Strength = 4, Striking = 5, Stamina = 2,
    Health = 1.5, Armor = 0.5, Protection = 0.5 },
  tank = { Stamina = 8, Health = 6, Defense = 6, Deflection = 6, Agility = 5, Stats = 6, Threat = 7,
    Block = 4, Protection = 3, Armor = 3, Absorption = 3, Crusader = 15, Strength = 3 },
}
local function RecipeScore(name, slot, role)
  local w = WEIGHT[role] or {}
  local kit = name:match("^(%a+) Armor Kit")
  if kit then
    if not KIT_SLOTS[slot] then return end
    return (KIT_TIER[kit] or 1) * (w.Armor or 0.5)
  end
  local part, effect = name:match("^Enchant (.-) %- (.+)$")
  if not part then return end
  local slots = RECIPE_SLOT[part]
  if not slots or not slots[slot] then return end
  if effect == "Minor Speed" then return 25 end -- run speed beats small stats
  if effect == "Subtlety" then return (role == "healer" or role == "caster") and 20 or nil end
  if effect == "Crusader" then return w.Crusader end
  local tier = 3
  local first, rest = effect:match("^(%a+) (.+)$")
  if first and TIER[first] then tier, effect = TIER[first], rest end
  local wt = w[effect]
  if not wt then
    for stat, v in pairs(w) do if effect:find(stat, 1, true) then wt = v break end end
  end
  return wt and wt * tier or nil
end
local function BestKnown(slot, role, minScore)
  local mine = ns.db.knownRecipes and ns.db.knownRecipes[Me()]
  if not mine then return nil end
  local best, bestScore = nil, minScore or 0
  for name in pairs(mine) do
    local sc = RecipeScore(name, slot, role)
    if sc and sc > bestScore then best, bestScore = name, sc end
  end
  return best, true
end
local function HasCraft()
  if not GetProfessions then return nil end
  local ok, a, b = pcall(GetProfessions)
  if not ok then return nil end
  for _, i in ipairs({ a, b }) do
    local name = i and GetProfessionInfo and Readable((GetProfessionInfo(i)))
    if name == "Enchanting" or name == "Leatherworking" then return name end
  end
end
ns.EnchantScore = RecipeScore -- for /lumen tests

-- What some suggestions need: reputation (faction id, standing) and your
-- level. From QuestieDB (Forever): ZG class enchant quests need level 58 and
-- Zandalar Tribe Friendly; "The Savage Guard" arcanums (Focus / Rapidity /
-- Protection) level 60 and Zandalar Honored; Dire Maul librams level 50;
-- Rugged Armor Kit level 40. Signets: Zandalar Exalted (vendor).
local REP_REQ = {
  { "Zandalar Signet", 270, 8 },
  { "Arcanum of Focus (Zul'Gurub)", 270, 6, 60 },     -- before "(Zul'Gurub)": these say ZG too
  { "Arcanum of Rapidity", 270, 6, 60 },
  { "Arcanum of Protection (Zul'Gurub)", 270, 6, 60 },
  { "(Zul'Gurub)", 270, 5, 58 },
  { "Lesser Arcanum", nil, nil, 50 },
  { "Rugged Armor Kit", nil, nil, 40 },
}
local FACTION_NAME = { [270] = "Zandalar Tribe", [529] = "Argent Dawn" }
local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
local function Standing(id)
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
    if ok and d then return Readable(d.reaction), Readable(d.name) end
  end
  if GetFactionInfoByID then
    local ok, name, _, standing = pcall(GetFactionInfoByID, id)
    if ok and name then return Readable(standing), Readable(name) end
  end
end
-- nil when you can get it now, else "needs Revered with Argent Dawn (you: Friendly)".
local function Needs(name)
  for _, r in ipairs(REP_REQ) do
    if name:find(r[1], 1, true) then
      local out = {}
      local lvl = Readable(UnitLevel("player")) or 1
      if r[4] and lvl < r[4] then out[#out + 1] = ("level %d (you: %d)"):format(r[4], lvl) end
      if r[2] then
        local have, fname = Standing(r[2])
        if not (have and have >= r[3]) then
          out[#out + 1] = ("%s with %s (you: %s)"):format(STANDING[r[3]], fname or FACTION_NAME[r[2]] or "?",
            have and STANDING[have] or "not met yet")
        end
      end
      if #out == 0 then return nil end
      return "needs " .. table.concat(out, " and ")
    end
  end
end

-- Enchant id (from the item link) -> its name on Forever. From
-- LibItemEnchant_Forever; only enchants, armor kits, arcanums and signets.
local ENCH_NAME = {
  [15]="Light Armor Kit",[24]="Enchant Chest - Minor Intellect",[41]="Enchant Bracer - Inferior Stamina",
  [44]="Enchant Chest - Minor Absorption",[63]="Enchant Chest - Lesser Absorption",
  [65]="Enchant Cloak - Minor Resistance",[66]="Enchant Bracer - Minor Stamina",
  [241]="Enchant Weapon - Lesser Striking",[242]="Enchant Chest - Lesser Stamina",
  [243]="Enchant Bracer - Minor Spirit",[246]="Enchant Chest - Lesser Intellect",
  [247]="Enchant Bracer - Minor Agility",[248]="Enchant Bracer - Minor Strength",
  [249]="Enchant Weapon - Minor Beastslayer",[250]="Enchant Weapon - Minor Striking",
  [254]="Enchant Chest - Stamina",[255]="Enchant Shield - Lesser Spirit",
  [256]="Enchant Cloak - Lesser Fire Resistance",[723]="Enchant 2H Weapon - Lesser Intellect",
  [744]="Enchant Cloak - Lesser Protection",[783]="Enchant Cloak - Minor Protection",
  [803]="Enchant Weapon - Fiery Weapon",[804]="Enchant Cloak - Lesser Shadow Resistance",
  [805]="Enchant 2H Weapon - Minor Impact",[823]="Enchant Bracer - Lesser Strength",
  [843]="Enchant Chest - Intellect",[844]="Enchant Gloves - Mining",[845]="Enchant Gloves - Herbalism",
  [846]="Enchant Gloves - Fishing",[847]="Enchant Chest - Minor Stats",
  [848]="Enchant Shield - Lesser Protection",[849]="Enchant Cloak - Lesser Agility",
  [850]="Enchant Chest - Greater Stamina",[851]="Enchant 2H Weapon - Lesser Spirit",
  [852]="Enchant Shield - Lesser Stamina",[853]="Enchant Weapon - Lesser Beastslayer",
  [854]="Enchant Weapon - Lesser Elemental Slayer",[856]="Enchant Bracer - Strength",
  [857]="Enchant Chest - Greater Intellect",[863]="Enchant Shield - Lesser Block",
  [865]="Enchant Gloves - Skinning",[866]="Enchant Chest - Lesser Stats",
  [884]="Enchant Cloak - Greater Defense",[903]="Enchant Cloak - Resistance",[904]="Enchant Boots - Agility",
  [905]="Enchant Bracer - Intellect",[906]="Enchant Gloves - Advanced Mining",
  [907]="Enchant Bracer - Greater Spirit",[908]="Enchant Chest - Superior Stamina",
  [909]="Enchant Gloves - Advanced Herbalism",[910]="Enchant Cloak - Stealth",
  [911]="Enchant Boots - Minor Speed",[912]="Enchant Weapon - Demonslaying",
  [913]="Enchant Chest - Superior Intellect",[923]="Enchant Bracer - Deflection",
  [924]="Enchant Bracer - Minor Deflect",[925]="Enchant Bracer - Lesser Deflection",
  [926]="Enchant Shield - Frost Resistance",[927]="Enchant Gloves - Strength",[928]="Enchant Chest - Stats",
  [929]="Enchant Shield - Stamina",[930]="Enchant Gloves - Riding Skill",[931]="Enchant Gloves - Minor Haste",
  [943]="Enchant Weapon - Striking",[963]="Enchant 2H Weapon - Greater Impact",
  [1483]="Lesser Arcanum of Rumination",[1503]="Lesser Arcanum of Constitution",
  [1504]="Lesser Arcanum of Tenacity",[1505]="Lesser Arcanum of Resilience",[1506]="Lesser Arcanum of Voracity",
  [1507]="Lesser Arcanum of Voracity",[1508]="Lesser Arcanum of Voracity",[1509]="Lesser Arcanum of Voracity",
  [1510]="Lesser Arcanum of Voracity",[1883]="Enchant Bracer - Greater Intellect",
  [1884]="Enchant Bracer - Superior Spirit",[1885]="Enchant Bracer - Superior Strength",
  [1886]="Enchant Bracer - Superior Stamina",[1887]="Enchant Gloves - Agility",
  [1888]="Enchant Cloak - Greater Resistance",[1889]="Enchant Cloak - Superior Defense",
  [1890]="Enchant Shield - Superior Spirit",[1891]="Enchant Chest - Greater Stats",
  [1892]="Enchant Chest - Major Stamina",[1893]="Enchant Chest - Major Intellect",
  [1894]="Enchant Weapon - Icy Chill",[1896]="Enchant 2H Weapon - Superior Impact",
  [1897]="Enchant 2H Weapon - Lesser Impact",[1898]="Enchant Weapon - Lifestealing",
  [1899]="Enchant Weapon - Unholy Weapon",[1900]="Enchant Weapon - Crusader",
  [1901]="Enchant Bracer - Superior Intellect",[1903]="Enchant 2H Weapon - Major Spirit",
  [1904]="Enchant 2H Weapon - Major Intellect",[2443]="Enchant Weapon - Winter's Might",
  [2463]="Enchant Cloak - Fire Resistance",[2503]="Core Armor Kit",[2504]="Enchant Weapon - Spell Power",
  [2505]="Enchant Weapon - Healing Power",[2543]="Arcanum of Rapidity",[2544]="Arcanum of Focus",
  [2545]="Arcanum of Protection",[2563]="Enchant Weapon - Strength",[2564]="Enchant Weapon - Agility",
  [2565]="Enchant Bracer - Mana Regeneration",[2566]="Enchant Bracer - Healing Power",
  [2567]="Enchant Weapon - Mighty Spirit",[2568]="Enchant Weapon - Mighty Intellect",[2583]="Presence of Might",
  [2584]="Syncretist's Sigil",[2585]="Death's Embrace",[2586]="Falcon's Call",
  [2587]="Vodouisant's Vigilant Embrace",[2588]="Presence of Sight",[2589]="Hoodoo Hex",[2590]="Prophetic Aura",
  [2591]="Animist's Caress",[2604]="Zandalar Signet of Serenity",[2605]="Zandalar Signet of Mojo",
  [2606]="Zandalar Signet of Might",[2613]="Enchant Gloves - Threat",[2614]="Enchant Gloves - Shadow Power",
  [2615]="Enchant Gloves - Frost Power",[2616]="Enchant Gloves - Fire Power",
  [2617]="Enchant Gloves - Healing Power",[2618]="Enchant 2H Weapon - Lesser Agility",
  [2619]="Enchant Cloak - Greater Fire Resistance",[2620]="Enchant Cloak - Greater Nature Resistance",
  [2621]="Enchant Cloak - Subtlety",[2622]="Enchant Cloak - Dodge",[2646]="Enchant 2H Weapon - Agility",
  [7210]="Enchant Weapon - Dismantle",[7223]="Enchant Chest - Retricutioner",
  [7603]="Enchant Shield - Law of Nature",[7613]="Animist's Caress",[7617]="Falcon's Call",
  [7619]="Syncretist's Sigil",[7622]="Prophetic Aura",[7624]="Death's Embrace",[7630]="Hoodoo Hex",
  [7632]="Presence of Might",[7634]="Presence of Sight",[7645]="Enchant Chest - Living Stats",
  [7646]="Enchant Gloves - Holy Power",[7647]="Enchant Gloves - Arcane Power",
  [7655]="Enchant Bracer - Spell Power",[7656]="Enchant Bracer - Agility",
  [7659]="Enchant Off-Hand - Superior Intellect",[7660]="Enchant Off-Hand - Excellent Spirit",
  [7661]="Enchant Off-Hand - Wisdom",[7662]="Enchant 2H Weapon - Spellblasting",
  [7663]="Enchant Shield - Excellent Stamina",[7664]="Enchant Shield - Critical Strike",
  [7665]="Enchant Bracer - Greater Spellpower",[7667]="Enchant Cloak - Agility",
  [7940]="Enchant Weapon - Grand Crusader",[7941]="Enchant 2H Weapon - Grand Arcanist",
  [7942]="Enchant Weapon - Grand Sorcerer",[7943]="Enchant 2H Weapon - Grand Inquisitor",
  [8203]="Enchant Bracer - Lesser Spirit",[8204]="Enchant Boots - Lesser Agility",
  [8205]="Enchant 2H Weapon - Impact",[8206]="Enchant Gloves - Greater Agility",
  [8207]="Enchant Gloves - Greater Strength",[8208]="Enchant Bracer - Minor Healing Power",
  [8209]="Enchant Bracer - Lesser Healing Power",[8210]="Enchant Gloves - Advanced Skinning",
  [8211]="Enchant 2H Weapon - Mighty Spell Power",[8212]="Enchant 2H Weapon - Mighty Healing Power",
  [8213]="Enchant Gloves - Natural Power",[8214]="Enchant Bracer - Superior Deflection",
  [8215]="Enchant 2H Weapon - Strength",[8216]="Enchant Weapon - Insight",[8217]="Enchant Weapon - Revelation",
  [8218]="Enchant Necklace - Spell Power",[8219]="Enchant Necklace - Healing Power",
  [8220]="Enchant Chest - Absorption",[8481]="Medium Armor Kit",[8482]="Mystic Medium Armor Kit",
  [8483]="Forceful Medium Armor Kit",[8484]="Heavy Armor Kit",[8485]="Mystic Heavy Armor Kit",
  [8486]="Forceful Heavy Armor Kit",[8487]="Thick Armor Kit",[8488]="Forceful Thick Armor Kit",
  [8489]="Mystic Thick Armor Kit",[8490]="Rugged Armor Kit",[8491]="Forceful Rugged Armor Kit",
  [8492]="Mystic Rugged Armor Kit",[8695]="Enchant Gloves - Lotus Claw",[8719]="Wild Leather Armor Kit",
  [8721]="Enchant Weapon - Recovery",[8726]="Arcanum of Binding",[8734]="Enchant Bracer - Lesser Intellect",
  [8737]="Enchant Boots - Speed",
}

-- How good an enchant is for this slot and role. Arcanums, ZG enchants and
-- signets beat any plain enchant; nil = can't tell (then suggest nothing).
local function Worth(name, slot, role)
  if name:find("Lesser Arcanum", 1, true) then return 500 end
  if name:find("Arcanum", 1, true) or name:find("Zandalar Signet", 1, true) or name:find("(Zul'Gurub)", 1, true) then return 1000 end
  for _, n in pairs(ZG_HEAL) do if name == n then return 1000 end end
  local base = name:gsub(" %(.-%)$", "")
  return RecipeScore(base, slot, role)
end

local function AddHints(tt)
  local db = ns.db
  if not db or db.enchantHints == false or tt.lumenEnchantDone then return end
  if not tt.GetItem then return end
  local ok, _, link = pcall(tt.GetItem, tt)
  if not ok or type(link) ~= "string" then return end
  local bare = Unenchanted(link)
  local cur, curScore
  if not bare then
    if db.enchantBetter == false then return end
    local id = tonumber(link:match("item:%-?%d+:(%d+)") or "")
    cur = id and ENCH_NAME[id]
    if not cur then return end -- unknown enchant: can't compare
  end
  local equipLoc = C_Item and C_Item.GetItemInfoInstant and select(4, C_Item.GetItemInfoInstant(link))
  local slot = SLOT_OF[equipLoc or ""]
  if not slot then return end
  local list, role = Suggestions(slot)
  if not list or #list == 0 then return end
  if cur then
    curScore = Worth(cur, slot, role)
    if not curScore then return end
    local better = {}
    for _, name in ipairs(list) do
      local w = Worth(name, slot, role)
      if w and w > curScore then better[#better + 1] = name end
    end
    list = better
  end
  local own, learned
  if db.enchantOwn ~= false then own, learned = BestKnown(slot, role, curScore) end
  if cur and #list == 0 and not own then return end -- already the best we know of
  tt.lumenEnchantDone = true
  tt:AddLine(" ")
  if cur then
    tt:AddLine("|cff7fd4ffLumen:|r " .. cur:gsub("^Enchant [^-]+ %- ", "") .. " on it. Better for a "
      .. (ROLE_NAME[role] or role) .. ":", 0.85, 0.85, 0.85)
  else
    tt:AddLine("|cff7fd4ffLumen:|r not enchanted. Good for a " .. (ROLE_NAME[role] or role) .. ":", 0.85, 0.85, 0.85)
  end
  -- What you can get now first; better ones that need more rep or level after.
  local shown, later = 0, {}
  for _, name in ipairs(list) do
    local need = Needs(name)
    if need then
      later[#later + 1] = { name, need }
    elseif shown < (db.enchantHintCount or 3) then
      shown = shown + 1
      tt:AddLine("  " .. name, 0.6, 1, 0.6)
    end
  end
  if shown == 0 and #list > 0 then tt:AddLine("  (nothing you can get right now)", 0.6, 0.6, 0.6) end
  for i, e in ipairs(later) do
    if i > 2 then break end
    tt:AddLine("  " .. e[1] .. " - |cffff8040" .. e[2] .. "|r", 0.6, 0.6, 0.6)
  end
  if own then
    tt:AddLine("|cff7fd4ffYou can make:|r " .. own, 1, 0.82, 0)
  elseif db.enchantOwn ~= false and not learned and not cur and HasCraft() then
    tt:AddLine("  Open your " .. HasCraft() .. " window once so Lumen learns your recipes.", 0.6, 0.6, 0.6)
  end
  tt:Show()
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
    ns.SafeCall("enchant hints", AddHints, tt)
  end)
  for _, tt in ipairs({ GameTooltip, ItemRefTooltip }) do
    if tt then tt:HookScript("OnTooltipCleared", function(self) self.lumenEnchantDone = nil end) end
  end
elseif GameTooltip then
  GameTooltip:HookScript("OnTooltipSetItem", function(tt) ns.SafeCall("enchant hints", AddHints, tt) end)
  GameTooltip:HookScript("OnTooltipCleared", function(self) self.lumenEnchantDone = nil end)
end
