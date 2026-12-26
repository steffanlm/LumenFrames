-- Lumen Frames: combat feedback on the frames.
--  * Damage and healing numbers that pop up when a unit is hit or healed.
--  * Incoming heals and shields (absorbs) drawn after the health fill.
--  * On enemies: the damage your tracked DoTs will still do, drawn over the
--    end of the health fill.
--  * Softer bar colors (less saturated, a bit darker).
-- Secret numbers (in combat) go straight to StatusBars / FontStrings; we only
-- do math on values Lua may read.
local _, ns = ...
local Readable = ns.Readable
local BAR = "Interface\\Buttons\\WHITE8x8"

---------------------------------------------------------------------------
-- Softer colors
---------------------------------------------------------------------------
-- softness 0 = colors as they are, 1 = very muted.
function ns.Soften(r, g, b)
  local s = (ns.db and ns.db.barSoftness) or 0
  if s <= 0 then return r, g, b end
  -- Blend toward a grey (never too dark, so deep blues get lifted too).
  local l = math.max(r * 0.3 + g * 0.59 + b * 0.11, 0.4)
  local k = 1 - s * 0.8    -- keep this much of the color
  local dim = 1 - s * 0.25 -- and this much of the brightness
  return (l + (r - l) * k) * dim, (l + (g - l) * k) * dim, (l + (b - l) * k) * dim
end

-- Every color set on this bar goes through Soften when it is readable.
function ns.SoftenBar(bar)
  if bar.lumenSoft then return end
  bar.lumenSoft = true
  local raw = bar.SetStatusBarColor
  bar.SetStatusBarColor = function(self, r, g, b, a)
    local rr, rg, rb = Readable(r), Readable(g), Readable(b)
    if rr and rg and rb then r, g, b = ns.Soften(rr, rg, rb) end
    return raw(self, r, g, b, a)
  end
end

---------------------------------------------------------------------------
-- Prediction bars
---------------------------------------------------------------------------
local function MakeBar(parent, level)
  local b = CreateFrame("StatusBar", nil, parent)
  b:SetStatusBarTexture(BAR)
  b:SetFrameLevel(parent:GetFrameLevel() + (level or 1))
  b:SetMinMaxValues(0, 1)
  b:SetValue(0)
  b:Hide()
  return b
end

function ns.SetupFeedback(btn)
  if btn.healPred then return end
  local health = btn.health
  if health.SetClipsChildren then health:SetClipsChildren(true) end
  local fill = health:GetStatusBarTexture()
  -- Remember this bar's last readable color: in combat the "green to red by
  -- health" color can be secret, and the HoT fade still needs a start color.
  -- Taken from the color we set (softened like the bar shows it), not from
  -- GetStatusBarColor: on some clients that returns white.
  local function Remember(_, r, g, b)
    r, g, b = Readable(r), Readable(g), Readable(b)
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
      if ns.Soften then r, g, b = ns.Soften(r, g, b) end
      health.lumenRGB = { r = r, g = g, b = b }
    end
  end
  hooksecurefunc(health, "SetStatusBarColor", Remember)

  -- Incoming heals, then shields, to the right of the current health.
  local heal = MakeBar(health, 1)
  heal:SetPoint("TOPLEFT", fill, "TOPRIGHT")
  heal:SetPoint("BOTTOMLEFT", fill, "BOTTOMRIGHT")
  btn.healPred = heal
  -- What the incoming heals would add on a crit: a thin band along the top,
  -- right after them. Its own width is health width x crit bonus, so with
  -- the same min/max and value as the heal bar it fills exactly the extra
  -- part, with no math on (possibly secret) heal numbers.
  local crit = MakeBar(health, 3)
  crit:SetPoint("TOPLEFT", heal:GetStatusBarTexture(), "TOPRIGHT")
  btn.critPred = crit
  local shield = MakeBar(health, 1)
  btn.absorbPred = shield
  -- On enemies: what your DoTs will still take off, over the end of the fill.
  local dot = MakeBar(health, 2)
  dot:SetReverseFill(true)
  dot:SetPoint("TOPRIGHT", fill, "TOPRIGHT")
  dot:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
  btn.dotPred = dot
  -- HoTs still to tick: up to 5 segments after the incoming heals, one per
  -- HoT, each a little fainter than the one before.
  btn.hotPred = {}
  for i = 1, 12 do btn.hotPred[i] = MakeBar(health, 1) end
  -- Party: damage the DoTs on this player will still do, up to 5 segments
  -- eating into the end of the health, one per DoT, each fainter.
  btn.dotSegs = {}
  for i = 1, 5 do
    local s = MakeBar(health, 2)
    s:SetReverseFill(true)
    btn.dotSegs[i] = s
  end

  -- Thin bright line where the health ends, above the prediction bars.
  local mk = CreateFrame("Frame", nil, health)
  mk:SetFrameLevel(health:GetFrameLevel() + 4)
  mk:SetPoint("TOP", fill, "TOPRIGHT")
  mk:SetPoint("BOTTOM", fill, "BOTTOMRIGHT")
  mk:SetWidth(2)
  mk.tex = mk:CreateTexture(nil, "OVERLAY")
  mk.tex:SetAllPoints()
  mk.tex:SetColorTexture(1, 1, 1, 1)
  mk:Hide()
  btn.healthMarker = mk

  local function Width()
    local w = health:GetWidth()
    if w and w > 0 then heal:SetWidth(w) shield:SetWidth(w) dot:SetWidth(w) end
    ns.SizeCritPred(btn)
  end
  health:HookScript("OnSizeChanged", Width)
  Width()

  -- Floating combat numbers: a small pool, so HoT ticks and heals landing
  -- close together each get their own number instead of replacing each other.
  local holder = CreateFrame("Frame", nil, btn.content)
  holder:SetAllPoints(health)
  holder:SetFrameLevel(health:GetFrameLevel() + 12)
  btn.combatPool, btn.combatNext = {}, 1
  for i = 1, 4 do
    local fs = holder:CreateFontString(nil, "OVERLAY")
    fs:SetFont(STANDARD_TEXT_FONT, 14, "OUTLINE")
    fs:SetAlpha(0)
    local ag = fs:CreateAnimationGroup()
    local move = ag:CreateAnimation("Translation")
    move:SetOffset(0, 12)
    move:SetDuration(1.1)
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    fade:SetStartDelay(0.6)
    fade:SetDuration(0.5)
    ag:SetScript("OnFinished", function() fs:SetAlpha(0) end)
    fs.anim, fs.move, fs.fade = ag, move, fade
    btn.combatPool[i] = fs
  end
  btn.combatText = btn.combatPool[1]
  -- Dodge, parry, miss...: their own text with its own spot, apart from
  -- the damage and heal numbers.
  do
    local fs = holder:CreateFontString(nil, "OVERLAY")
    fs:SetFont(STANDARD_TEXT_FONT, 11, "OUTLINE")
    fs:SetAlpha(0)
    local ag = fs:CreateAnimationGroup()
    local move = ag:CreateAnimation("Translation")
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1)
    fade:SetToAlpha(0)
    ag:SetScript("OnFinished", function() fs:SetAlpha(0) end)
    fs.anim, fs.move, fs.fade = ag, move, fade
    btn.avoidText = fs
  end
  ns.StyleFeedback(btn)
end

function ns.SizeCritPred(btn)
  local crit, health = btn.critPred, btn.health
  if not crit then return end
  local db = ns.db
  local w, h = health:GetWidth(), health:GetHeight()
  local bonus = (db.critPredBonus or 50) / 100
  if w and w > 0 then crit:SetWidth(math.max(1, w * bonus)) end
  if h and h > 0 then
    crit:SetHeight(db.critPredFull and h or math.max(2, math.floor(h * 0.35 + 0.5)))
  end
end

-- Brighter the higher your healing crit chance, when the game tells us.
local function CritAlpha(db)
  local a = db.critPredAlpha or 0.7
  if db.critPredByChance ~= false and GetSpellCritChance then
    local ok, v = pcall(GetSpellCritChance, 2) -- holy school
    v = ok and Readable(v)
    if type(v) == "number" then a = a * math.min(1, 0.4 + v / 25) end
  end
  return a
end

function ns.StyleFeedback(btn)
  if not btn.healPred then return end
  local db = ns.db
  if btn.critPred then
    local cc = db.colorCritPred or { r = 1, g = 0.85, b = 0.3 }
    btn.critPred:SetStatusBarColor(cc.r, cc.g, cc.b, CritAlpha(db))
    ns.SizeCritPred(btn)
  end
  local c = db.colorHealPred
  btn.healPred:SetStatusBarColor(c.r, c.g, c.b, 0.55)
  c = db.colorAbsorbPred
  btn.absorbPred:SetStatusBarColor(c.r, c.g, c.b, 0.85) -- solid enough to stay blue-white over the red missing area
  local hc = db.colorHotPred or { r = 0.3, g = 0.95, b = 0.55 }
  local top = db.hotPredAlpha or 0.6
  for i, b in ipairs(btn.hotPred or {}) do
    b:SetStatusBarColor(hc.r, hc.g, hc.b, top * (1 - (i - 1) * 0.17))
  end
  c = db.colorDotPred
  btn.dotPred:SetStatusBarColor(c.r, c.g, c.b, 0.7)
  local pc = db.colorPartyDotPred or { r = 0.75, g = 0.1, b = 0.1 }
  local ptop = db.partyDotAlpha or 0.75
  for i, s in ipairs(btn.dotSegs or {}) do
    s:SetStatusBarColor(pc.r, pc.g, pc.b, ptop * (1 - (i - 1) * 0.17))
  end
  local kind = btn.kind or (btn.isPlayer and "player") or "party"
  local mk = btn.healthMarker
  mk:SetWidth(db.healthMarkerWidth or 2)
  c = db.colorHealthMarker
  mk.tex:SetColorTexture(c.r, c.g, c.b, 0.9)
  mk:SetShown(db["healthMarker_" .. kind] and true or false)
end

local function Call(fn, ...)
  if not fn then return nil end
  local ok, v = pcall(fn, ...)
  if ok then return v end
end

-- Remaining damage of your tracked DoTs on this unit (a readable number).
local function DotRemaining(unit)
  local T = ns.DebuffTracker
  local list = T and T.Get(unit)
  if not list then return 0 end
  local now, sum = GetTime(), 0
  for _, e in ipairs(list) do
    if e.total and e.dur > 0 then
      local left = e.start + e.dur - now
      if left > 0 then sum = sum + e.total * left / e.dur end
    end
  end
  return sum
end

-- HoTs on this unit (anyone's, so other healers' too) with the healing they
-- still have to do, biggest first. Read from the unit's buffs while the game
-- allows it; in combat, if it refuses, the last read is kept and counted
-- down, plus the HoTs you cast since. Amounts come from the spell tooltips.
local hotCache = {}
local function HotsRemaining(unit)
  local T = ns.DebuffTracker
  if not T or not T.HealFor then return nil end
  local now = GetTime()
  local list
  local partial = false
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    list = {}
    for i = 1, 40 do
      local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
      if not ok then list = nil break end
      if not a then break end
      local id, dur, exp = Readable(a.spellId), Readable(a.duration), Readable(a.expirationTime)
      -- A buff with its numbers hidden (some class or pet buffs always are,
      -- and in combat many may be): skip it, but don't trust an empty read.
      if id == nil or dur == nil or exp == nil then
        partial = true
      elseif dur > 0 and dur <= 300 then
        list[#list + 1] = { id = id, start = exp - dur, dur = dur }
      end
    end
  end
  -- Remember under the GUID and the unit token: in combat the GUID may be
  -- hidden, and the token is then the only way back to the last read.
  local key = Readable(UnitGUID(unit))
  if list and partial and #list == 0 then list = nil end -- nothing readable: use the memory
  if list then
    if key then hotCache[key] = list end
    hotCache[unit] = list
    -- Your own HoTs cast since, in case the game listed them late.
    local seen = {}
    for _, e in ipairs(list) do seen[e.id] = true end
    for _, e in ipairs((T.GetHoTs and T.GetHoTs(unit, false)) or {}) do
      if not seen[e.id] and e.dur and e.dur > 0 then list[#list + 1] = e end
    end
  else
    -- Refused: last read, plus your own casts tracked since.
    list = {}
    local seen = {}
    for _, e in ipairs((key and hotCache[key]) or hotCache[unit] or {}) do list[#list + 1] = e; seen[e.id] = true end
    for _, e in ipairs((T.GetHoTs and T.GetHoTs(unit, false)) or {}) do
      if not seen[e.id] then list[#list + 1] = e end
    end
  end
  local out = {}
  for _, e in ipairs(list) do
    if e.dur > 0 and e.dur <= 300 then
      local total = T.HealFor(e.id, e.dur)
      local left = e.start + e.dur - now
      if total and left > 0 then out[#out + 1] = { v = total * left / e.dur, start = e.start, id = e.id } end
    end
  end
  -- Color by when each HoT landed (first one = color 1), so a HoT keeps its
  -- color while it runs even when the order of the segments changes.
  table.sort(out, function(a, b) if a.start ~= b.start then return a.start < b.start end return a.id < b.id end)
  for i, e in ipairs(out) do e.color = i end
  table.sort(out, function(a, b) return a.v > b.v end)
  -- Split each HoT into its ticks still to come (up to 5 per HoT, 12 in
  -- all): the next tick strongest, later ticks fainter.
  local segs = {}
  for _, e in ipairs(out) do
    local iv = (T.TickFor and T.TickFor(e.id)) or 3
    local n, ends = 1, now + iv
    for _, src in ipairs(list) do
      if src.id == e.id and src.start == e.start then
        ends = src.start + src.dur
        n = math.ceil((ends - now) / iv - 0.01)
        break
      end
    end
    n = math.max(1, math.min(n, 5))
    for k = 1, n do
      -- When this tick lands: the last one at the HoT's end, earlier ones iv apart.
      segs[#segs + 1] = { v = e.v / n, color = e.color, tick = k, at = ends - (n - k) * iv }
    end
  end
  -- In time order (2026-12-26): the soonest tick next to the health, the
  -- last tick of all furthest out, so the fade follows time across HoTs.
  -- Before, the ticks were grouped per HoT, so with two HoTs the colors
  -- jumped back and looked like they ran the wrong way.
  table.sort(segs, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.color < b.color end)
  for i = #segs, 13, -1 do segs[i] = nil end
  return segs
end

local function HideHots(btn) for _, b in ipairs(btn.hotPred or {}) do b:Hide() end end
local function HideDots(btn) for _, b in ipairs(btn.dotSegs or {}) do b:Hide() end end

-- DoTs on a party member (anyone's), with the damage they still have to do.
-- Read while the game allows it; in combat, if it refuses, the last read is
-- kept and counted down. Damage comes from the spell's tooltip.
local dotCache = {}
local function PartyDots(unit)
  local T = ns.DebuffTracker
  local now = GetTime()
  local list
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    list = {}
    for i = 1, 40 do
      local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
      if not ok then list = nil break end
      if not a then break end
      local id, dur, exp = Readable(a.spellId), Readable(a.duration), Readable(a.expirationTime)
      if id and dur and exp and dur > 0 and dur <= 120 then
        list[#list + 1] = { id = id, start = exp - dur, dur = dur }
      end
    end
  end
  local key = UnitGUID(unit)
  key = Readable(key) or unit
  if list then dotCache[key] = list else list = dotCache[key] or {} end
  local out = {}
  for _, e in ipairs(list) do
    local total = T and T.DamageFor and T.DamageFor(e.id)
    local left = e.start + e.dur - now
    if total and left > 0 then out[#out + 1] = total * left / e.dur end
  end
  table.sort(out, function(a, b) return a > b end)
  return out
end

function ns.UpdatePrediction(btn)
  if not btn.healPred then return end
  local unit, db = btn.unit, ns.db
  local heal, shield, dot = btn.healPred, btn.absorbPred, btn.dotPred
  local crit = btn.critPred
  if crit then crit:Hide() end
  if not unit or not UnitExists(unit) then heal:Hide() shield:Hide() dot:Hide() HideHots(btn) HideDots(btn) return end
  local max = UnitHealthMax(unit)

  if btn.hostile then
    heal:Hide() shield:Hide() HideHots(btn) HideDots(btn)
    local left = db.dotPrediction and DotRemaining(unit) or 0
    if left > 0 then
      dot:SetMinMaxValues(0, max)
      dot:SetValue(left)
      dot:Show()
    else
      dot:Hide()
    end
    return
  end
  dot:Hide()

  -- DoT segments on party frames (you included), from the end of the health leftwards.
  local dots = db.partyDotPrediction ~= false and PartyDots(unit) or nil
  local edge = btn.health:GetStatusBarTexture()
  for i, s in ipairs(btn.dotSegs or {}) do
    local v = dots and dots[i]
    if v and v > 0 then
      s:ClearAllPoints()
      if i == 1 then
        s:SetPoint("TOPRIGHT", edge, "TOPRIGHT")
        s:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT")
      else
        s:SetPoint("TOPRIGHT", edge, "TOPLEFT")
        s:SetPoint("BOTTOMRIGHT", edge, "BOTTOMLEFT")
      end
      s:SetWidth(btn.health:GetWidth())
      s:SetMinMaxValues(0, max)
      s:SetValue(v)
      s:Show()
      edge = s:GetStatusBarTexture()
    else
      s:Hide()
    end
  end

  local inc = db.healPrediction and Call(UnitGetIncomingHeals, unit) or nil
  if inc ~= nil then
    heal:SetMinMaxValues(0, max)
    heal:SetValue(inc)
    heal:Show()
    if crit and db.critPrediction ~= false and Readable(inc) ~= 0 then
      crit:SetMinMaxValues(0, max)
      crit:SetValue(inc)
      local cc = db.colorCritPred or { r = 1, g = 0.85, b = 0.3 }
      crit:SetStatusBarColor(cc.r, cc.g, cc.b, CritAlpha(db))
      crit:Show()
    end
  else
    heal:Hide()
  end
  -- HoT segments, chained after the incoming heals.
  local after = (heal:IsShown() and Readable(inc) ~= 0) and heal:GetStatusBarTexture() or btn.health:GetStatusBarTexture()
  local hots = db.hotPrediction ~= false and HotsRemaining(unit) or nil
  local mode = db.hotPredColorMode or "gradient"
  local multi = mode == "perhot"
  local top = db.hotPredAlpha or 0.6
  local nSegs = hots and #hots or 0
  local ca = db.colorHotGradStart or { r = 0.3, g = 0.95, b = 0.45 }
  local cb = db.colorHotGradEnd or { r = 1.0, g = 0.45, b = 0.2 }
  if mode == "frombar" then
    -- Start from the health bar's own color right now (class, health...).
    -- This frame's own bar (player, target, party...): its color now, or
    -- the last one that could be read.
    if btn.health.lumenRGB then
      ca = btn.health.lumenRGB
    else
      local tex = btn.health:GetStatusBarTexture()
      local ok, r, g, bl = pcall(tex.GetVertexColor, tex)
      r, g, bl = ok and Readable(r), ok and Readable(g), ok and Readable(bl)
      if type(r) == "number" and type(g) == "number" and type(bl) == "number" then
        ca = { r = r, g = g, b = bl }
      end
    end
    -- ...to the red of the missing-health area behind the bar (user
    -- 2026-12-26), so the fade runs from the bar into its background.
    if db.missingArea and db.colorMissing then cb = db.colorMissing end
    mode = "gradient"
  end
  -- Where the segments go. After the health they fall off the end of the bar
  -- when the unit is (nearly) full, so "auto" then draws them inwards from
  -- the bar's right end instead, over the health. Needs readable health; if
  -- the game hides it, they stay after the health.
  local place = db.hotPredPlace or "auto"
  local atEnd = place == "end"
  if place == "auto" and nSegs > 0 then
    local hp, mx = Readable(UnitHealth(unit)), Readable(max)
    local incR = heal:IsShown() and Readable(inc) or 0
    if hp and mx and incR then
      local total = 0
      for _, e in ipairs(hots) do total = total + (e.v or 0) end
      atEnd = (mx - hp - incR) < total * 0.5
    end
  end
  local endEdge = nil -- inward chain: previous segment's texture
  -- Inwards from the bar end the chain starts at the far end, so walk the
  -- segments backwards: the next tick then still sits by the health and the
  -- fade still runs start color (by the health) -> end color (far end).
  -- Walking forwards put the start color at the far end (user saw the fade
  -- "turning the wrong way", 2026-12-26).
  local bars = btn.hotPred or {}
  local order = {}
  for i = 1, #bars do order[i] = atEnd and (#bars - i + 1) or i end
  for _, i in ipairs(order) do
    local b = bars[i]
    local e = hots and hots[i]
    local v = e and e.v
    if e and mode == "gradient" then
      -- One smooth run from the start color (next to the health) to the
      -- end color (furthest out), across every tick segment.
      local t = nSegs > 1 and (i - 1) / (nSegs - 1) or 0 -- one segment: the start color
      b:SetStatusBarColor(ca.r + (cb.r - ca.r) * t, ca.g + (cb.g - ca.g) * t, ca.b + (cb.b - ca.b) * t, top)
    elseif e then
      -- Color per HoT (or one color), opacity per tick: next tick strongest.
      local hc = multi and (db["colorHotPred" .. math.min(e.color, 5)] or db.colorHotPred) or db.colorHotPred
      local fade = multi and 0.17 or 0.15
      b:SetStatusBarColor(hc.r, hc.g, hc.b, top * math.max(0.25, 1 - (e.tick - 1) * fade))
    end
    if v and v > 0 then
      b:ClearAllPoints()
      if atEnd then
        b:SetReverseFill(true)
        if endEdge then
          b:SetPoint("TOPRIGHT", endEdge, "TOPLEFT")
          b:SetPoint("BOTTOMRIGHT", endEdge, "BOTTOMLEFT")
        else
          b:SetPoint("TOPRIGHT", btn.health, "TOPRIGHT")
          b:SetPoint("BOTTOMRIGHT", btn.health, "BOTTOMRIGHT")
        end
      else
        b:SetReverseFill(false)
        b:SetPoint("TOPLEFT", after, "TOPRIGHT")
        b:SetPoint("BOTTOMLEFT", after, "BOTTOMRIGHT")
      end
      b:SetWidth(btn.health:GetWidth())
      b:SetMinMaxValues(0, max)
      b:SetValue(v)
      b:Show()
      if atEnd then endEdge = b:GetStatusBarTexture() else after = b:GetStatusBarTexture() end
    else
      b:Hide()
    end
  end
  local abs = db.absorbPrediction and Call(UnitGetTotalAbsorbs, unit) or nil
  if abs ~= nil then
    shield:ClearAllPoints()
    -- After the heals and HoTs; else right after the health.
    shield:SetPoint("TOPLEFT", after, "TOPRIGHT")
    shield:SetPoint("BOTTOMLEFT", after, "BOTTOMRIGHT")
    shield:SetMinMaxValues(0, max)
    shield:SetValue(abs)
    shield:Show()
  else
    shield:Hide()
  end
end

-- /lumen hots: what the HoT estimate sees on you and your target.
function ns.DebugHots()
  local T0 = ns.DebuffTracker
  if T0 and T0.hotStats then
    print(("|cff66ccffLumen|r HoT tracker: %d heal casts seen, %d stored, %d with a hidden spell (matched to your click: %d)."):format(
      T0.hotStats.casts, T0.hotStats.tracked, T0.hotStats.hidden or 0, T0.hotStats.byClick or 0))
  end
  for _, u in ipairs({ "player", "target", "party1", "party2", "party3", "party4" }) do
    if UnitExists(u) then
      local segs = HotsRemaining(u)
      local n, total = 0, 0
      for _, e in ipairs(segs or {}) do n = n + 1; total = total + (e.v or 0) end
      local T0 = ns.DebuffTracker
      local tracked = 0
      for _ in pairs((T0 and T0.hots and T0.hots[u]) or {}) do tracked = tracked + 1 end
      print(("  your casts tracked on %s: %d"):format(u, tracked))
      print(("|cff66ccffLumen|r HoTs on %s (%s): %s segments, %d healing left; health %s / %s"):format(u,
        Readable(UnitName(u)) or "?", segs and n or "no data", total,
        tostring(Readable(UnitHealth(u)) or "hidden"), tostring(Readable(UnitHealthMax(u)) or "hidden")))
      if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
        for i = 1, 40 do
          local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, u, i, "HELPFUL")
          if not ok then print("  buffs hidden by the game right now") break end
          if not a then break end
          local id, dur = Readable(a.spellId), Readable(a.duration)
          if id == nil or dur == nil then print("  a buff with its details hidden by the game") end
          if id and dur and dur > 0 and dur <= 300 then
            local T = ns.DebuffTracker
            print(("  %s (%d): %ss, tooltip amount %s"):format(Readable(a.name) or "?", id, dur,
              tostring(T and T.HealFor and T.HealFor(id, dur) or "not found")))
          end
        end
      end
    end
  end
end

-- DoT prediction shrinks over time: refresh the target frames twice a second.
local ticker = CreateFrame("Frame")
ticker.t = 0
ticker:SetScript("OnUpdate", function(self, dt)
  self.t = self.t + dt
  if self.t < 0.5 then return end
  self.t = 0
  if not ns.db then return end
  if ns.db.dotPrediction then
    for _, f in ipairs(ns.extraFrames or {}) do
      if f.hostile and f.unit and UnitExists(f.unit) then ns.UpdatePrediction(f) end
    end
  end
  -- Party DoT segments: new DoTs land and old ones shrink, so refresh all.
  if ns.db.partyDotPrediction ~= false and ns.ForEachFrame then
    ns.ForEachFrame(function(f)
      if not f.hostile and f.unit and UnitExists(f.unit) then
        ns.UpdatePrediction(f)
      end
    end)
  end
  -- HoT segments: new HoTs land and old ones shrink, so refresh friendly frames.
  if ns.db.hotPrediction ~= false and ns.ForEachFrame then
    ns.ForEachFrame(function(f)
      if not f.hostile and f.unit and f.hotPred and UnitExists(f.unit) then ns.UpdatePrediction(f) end
    end)
  end
end)

---------------------------------------------------------------------------
-- Combat numbers (UNIT_COMBAT: unit, action, flags, amount, school)
---------------------------------------------------------------------------
local function Wanted(btn)
  local db = ns.db
  local kind = btn.kind or (btn.isPlayer and "player") or "party"
  return db["combatText_" .. kind]
end

local stats = { events = 0, readable = 0, heals = 0, last = "none" }
ns.CombatTextStats = stats

-- Next free number on this frame; each one starts a little to the side of
-- the last so a burst of ticks fans out instead of stacking.
local X_STEPS = { 0, -18, 18, -9 }
local function NextText(btn)
  local i = btn.combatNext
  btn.combatNext = i % #btn.combatPool + 1
  local fs = btn.combatPool[i]
  fs.anim:Stop()
  fs:ClearAllPoints()
  local db = ns.TDB(btn)
  local pos = db.combatTextPos or "CENTER"
  local spread = db.combatTextSpread ~= false and (X_STEPS[i] or 0) or 0
  fs:SetPoint(pos, spread + (db.combatTextX or 0), (db.combatTextY or 0) - 2)
  return fs
end

function ns.CombatText(btn, action, flags, amount)
  if not btn.combatPool or not Wanted(btn) then return end
  local db = ns.TDB(btn) -- each frame its own sizes, spots and colors
  stats.events = stats.events + 1
  local a = Readable(action)
  if a == nil then stats.last = "hidden by the game" return end -- can't tell damage from healing
  stats.readable = stats.readable + 1
  stats.last = a .. (amount == nil and " (no amount)" or (Readable(amount) and " (amount readable)" or " (amount hidden)"))
  local fs, sign
  if a == "HEAL" then
    if amount == nil or db.combatTextHeals == false then return end
    stats.heals = stats.heals + 1
    fs, sign = NextText(btn), "+"
    local c = db.colorCombatHeal or { r = 0.35, g = 1, b = 0.45 }
    fs:SetTextColor(c.r, c.g, c.b)
  elseif a == "WOUND" then
    if amount == nil or db.combatTextDamage == false then return end
    fs, sign = NextText(btn), "-"
    local c = db.colorCombatDamage or { r = 1, g = 0.3, b = 0.25 }
    fs:SetTextColor(c.r, c.g, c.b)
  elseif a == "MISS" or a == "DODGE" or a == "PARRY" or a == "BLOCK" or a == "RESIST" or a == "ABSORB" or a == "IMMUNE"
    or a == "EVADE" or a == "DEFLECT" or a == "REFLECT" then
    if db.combatTextAvoid == false then return end
    fs = btn.avoidText
    if not fs then return end
    fs.anim:Stop()
    fs:ClearAllPoints()
    fs:SetPoint(db.avoidTextPos or "BOTTOMRIGHT", db.avoidTextX or -3, db.avoidTextY or 2)
    local c = db.colorAvoidText or { r = 0.85, g = 0.85, b = 0.85 }
    fs:SetTextColor(c.r, c.g, c.b)
    fs:SetFont(STANDARD_TEXT_FONT, db.avoidTextSize or 11, "OUTLINE")
    fs:SetText(_G[a] or a:lower())
    local dur = db.combatTextDuration or 1.1
    fs.move:SetOffset(0, db.avoidTextRise or 0)
    fs.move:SetDuration(dur)
    fs.fade:SetStartDelay(dur * 0.55)
    fs.fade:SetDuration(dur * 0.45)
    fs:SetAlpha(1)
    fs.anim:Play()
    return
  else
    return
  end
  if sign then
    local text = ns.FormatNumber(amount, ns.TDB(btn), "health")
    if not pcall(fs.SetFormattedText, fs, sign .. "%s", text) then return end
  end
  -- Crits a bit bigger.
  local size = db.combatTextSize or 14
  if Readable(flags) == "CRITICAL" then size = size + 4 end
  fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
  local dur = db.combatTextDuration or 1.1
  fs.move:SetOffset(0, db.combatTextRise or 12)
  fs.move:SetDuration(dur)
  fs.fade:SetStartDelay(dur * 0.55)
  fs.fade:SetDuration(dur * 0.45)
  fs:SetAlpha(1)
  fs.anim:Play()
end

-- /lumen ct: can this client tell us heals and damage?
function ns.CombatTextDebug()
  ns.Print(("Combat numbers: %d events, %d readable, %d heals shown. Last: %s."):format(
    stats.events, stats.readable, stats.heals, stats.last))
  if stats.events > 0 and stats.readable == 0 then
    ns.Print("  The game hides heal/damage events from addons here, so numbers can't be shown.")
  end
end

---------------------------------------------------------------------------
-- Rounded outer borders (aggro, dispel, friendly/hostile border)
---------------------------------------------------------------------------
-- A ring made of four straight strips and four quarter-ring corners. It
-- replaces the square backdrop edge of a border frame; SetBackdrop and
-- SetBackdropBorderColor calls on that frame keep working.
local RING = "Interface\\AddOns\\LumenFrames\\Media\\Ring"
local RING_K = { 1.0, 0.5, 0.34, 0.25, 0.17, 0.12, 0.08 } -- thickness / radius per texture
local CORNER_TC = {
  TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 },
  BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 },
}
local rings = {}

local function LayoutRing(f)
  local ring = f.lumenRing
  local t = ring.thickness or 2
  local r = (ns.db and ns.db.borderRadius) or 0
  if r > 0 then r = math.max(r + t, t) end -- radius of the outer edge
  local s = ring.strips
  for _, x in pairs(s) do x:ClearAllPoints() end
  s.top:SetPoint("TOPLEFT", r, 0)
  s.top:SetPoint("BOTTOMRIGHT", f, "TOPRIGHT", -r, -t)
  s.bottom:SetPoint("BOTTOMLEFT", r, 0)
  s.bottom:SetPoint("TOPRIGHT", f, "BOTTOMRIGHT", -r, t)
  local v = math.max(r, t)
  s.left:SetPoint("TOPLEFT", 0, -v)
  s.left:SetPoint("BOTTOMRIGHT", f, "BOTTOMLEFT", t, v)
  s.right:SetPoint("TOPRIGHT", 0, -v)
  s.right:SetPoint("BOTTOMLEFT", f, "BOTTOMRIGHT", -t, v)
  if r > 0 then
    local k, best = t / r, 1
    for i, rk in ipairs(RING_K) do
      if math.abs(rk - k) < math.abs(RING_K[best] - k) then best = i end
    end
    for point, tex in pairs(ring.corners) do
      tex:SetTexture(RING .. best)
      local tc = CORNER_TC[point]
      tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
      tex:SetSize(r, r)
      tex:ClearAllPoints()
      tex:SetPoint(point)
      tex:Show()
    end
  else
    -- Square: top and bottom run the full width, so no corner pieces.
    for _, tex in pairs(ring.corners) do tex:Hide() end
  end
  ring.radius = r
  ring:Color()
end

function ns.RoundBorder(f)
  if f.lumenRing then return end
  local ring = { strips = {}, corners = {}, color = { 1, 1, 1, 1 } }
  f.lumenRing = ring
  for _, k in ipairs({ "top", "bottom", "left", "right" }) do
    local t = f:CreateTexture(nil, "BORDER")
    t:SetColorTexture(1, 1, 1, 1)
    ring.strips[k] = t
  end
  for point in pairs(CORNER_TC) do ring.corners[point] = f:CreateTexture(nil, "BORDER") end
  function ring:Color()
    local c = self.color
    for _, t in pairs(self.strips) do t:SetVertexColor(c[1], c[2], c[3], c[4]) end
    for _, t in pairs(self.corners) do t:SetVertexColor(c[1], c[2], c[3], c[4]) end
  end
  -- Keep the old backdrop calls working: they now size and color the ring.
  local rawSet = f.SetBackdrop
  f.SetBackdrop = function(self, info)
    rawSet(self, nil)
    ring.thickness = info and info.edgeSize or ring.thickness or 2
    LayoutRing(self)
  end
  f.SetBackdropBorderColor = function(_, r, g, b, ...)
    -- No "a or 1": the alpha may be secret (low mana curve), and a secret
    -- can't be tested. Count the arguments instead.
    local a = 1
    if select("#", ...) > 0 then a = ... end
    ring.color[1], ring.color[2], ring.color[3], ring.color[4] = r, g, b, a
    ring:Color()
  end
  rings[#rings + 1] = f
  rawSet(f, nil)
  LayoutRing(f)
end

function ns.ApplyBorderRadius()
  for _, f in ipairs(rings) do LayoutRing(f) end
end


---------------------------------------------------------------------------
-- Low mana warning: the mana bar flashes, a border lights up around the
-- frame and/or "LOW MANA" shows, once mana drops under a set percent.
-- When the game hides mana in combat, a color curve lets the game itself
-- decide (fully see-through above the limit, solid below it).
---------------------------------------------------------------------------
local lowCurve, lowKey
-- The curve gives the warning color below the limit and black above it.
-- Black drawn with "ADD" blending shows nothing, so the game's hidden mana
-- value switches the warning on and off by itself. (Curves don't reliably
-- carry alpha, which made it flash at full mana before.)
local function LowManaCurve(pct, c)
  local key = table.concat({ pct, c.r, c.g, c.b }, ",")
  if key == lowKey then return lowCurve end
  lowKey, lowCurve = key, nil
  if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
    local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
    if ok and curve then
      if Enum.LuaCurveType and curve.SetType then pcall(curve.SetType, curve, Enum.LuaCurveType.Linear) end
      local t = pct / 100
      pcall(curve.AddPoint, curve, 0, CreateColor(c.r, c.g, c.b, 1))
      pcall(curve.AddPoint, curve, t, CreateColor(c.r, c.g, c.b, 1))
      pcall(curve.AddPoint, curve, t + 0.002, CreateColor(0, 0, 0, 1))
      pcall(curve.AddPoint, curve, 1, CreateColor(0, 0, 0, 1))
      lowCurve = curve
    end
  end
  return lowCurve
end

local function SetBlend(w, mode)
  w.bar.tex:SetBlendMode(mode)
  local ring = w.border.lumenRing
  if ring then
    for _, t in pairs(ring.strips) do t:SetBlendMode(mode) end
    for _, t in pairs(ring.corners) do t:SetBlendMode(mode) end
  end
end

local function LowWidgets(btn)
  if btn.lowMana then return btn.lowMana end
  local w = {}
  local bar = CreateFrame("Frame", nil, btn.power)
  bar:SetAllPoints(btn.power)
  bar:SetFrameLevel(btn.power:GetFrameLevel() + 3)
  bar.tex = bar:CreateTexture(nil, "OVERLAY")
  bar.tex:SetAllPoints()
  bar.tex:SetTexture(BAR)
  w.bar = bar
  local border = CreateFrame("Frame", nil, btn.content or btn, "BackdropTemplate")
  border:SetPoint("TOPLEFT", -4, 4)
  border:SetPoint("BOTTOMRIGHT", 4, -4)
  if ns.RoundBorder then ns.RoundBorder(border) end
  border:SetBackdrop({ edgeFile = BAR, edgeSize = 3 })
  border:SetFrameLevel((btn.health:GetFrameLevel() or 1) + 4)
  w.border = border
  local tf = CreateFrame("Frame", nil, btn.overlay or btn)
  tf:SetAllPoints(btn.health)
  tf:SetFrameLevel(((btn.overlay or btn):GetFrameLevel() or 1) + 4)
  w.text = tf:CreateFontString(nil, "OVERLAY")
  w.text:SetFont(STANDARD_TEXT_FONT, 12, "OUTLINE") -- a font before any text
  w.text:SetPoint("CENTER")
  w.text:SetText("LOW MANA")
  w.tf = tf
  bar:Hide() border:Hide() tf:Hide() -- shown by UpdateLowMana once colored
  -- One pulse for all three parts.
  for _, f in ipairs({ bar, border, tf }) do
    local ag = f:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1) a:SetToAlpha(0.25) a:SetDuration(0.5) a:SetSmoothing("IN_OUT")
    f.pulse = ag
  end
  btn.lowMana = w
  return w
end

local function HideLow(btn)
  local w = btn.lowMana
  if not w then return end
  for _, f in ipairs({ w.bar, w.border, w.tf }) do f.pulse:Stop() f:Hide() end
end

function ns.UpdateLowMana(btn)
  local db = ns.db
  local unit = btn.unit
  local mine = unit == "player" or btn.isPlayer
  if db.lowMana == false or not unit or not btn.power or not btn.power:IsShown()
    or (not mine and not db.lowManaParty) then
    HideLow(btn) return
  end
  local ptype = UnitPowerType(unit)
  ptype = Readable(ptype)
  local MANA = (Enum and Enum.PowerType and Enum.PowerType.Mana) or 0
  if ptype ~= MANA then HideLow(btn) return end
  local pct = db.lowManaPct or 30
  local cur, max = Readable(UnitPower(unit, MANA)), Readable(UnitPowerMax(unit, MANA))
  local a -- 1 = low, 0 = fine, nil = hidden by the game
  if cur and max and max > 0 then a = (cur / max * 100 <= pct) and 1 or 0 end
  local color
  if a == nil then
    local curve = LowManaCurve(pct, db.colorLowMana or { r = 1, g = 0.25, b = 0.25 })
    if curve and UnitPowerPercent then
      local ok, c = pcall(UnitPowerPercent, unit, MANA, false, curve)
      if ok and c then color = c end
    end
    if not color then HideLow(btn) return end
  elseif a == 0 then
    HideLow(btn) return
  end
  local w = LowWidgets(btn)
  local c = db.colorLowMana or { r = 1, g = 0.25, b = 0.25 }
  local style = db.lowManaStyle or "both"
  local parts = {
    { w.bar, style == "bar" or style == "both" },
    { w.border, style == "border" or style == "both" },
    { w.tf, db.lowManaText ~= false },
  }
  w.text:SetFont(STANDARD_TEXT_FONT, db.lowManaTextSize or 12, "OUTLINE")
  -- Alpha: 1 when readable; else the curve's (secret) alpha.
  w.bar.tex:SetAlpha(db.lowManaAlpha or 0.6)
  if color then
    -- Hidden mana: secret color straight to the widgets, added on top.
    -- The text can't blend like that, so it stays off in this case.
    parts[3][2] = false
    SetBlend(w, "ADD")
    if not pcall(function()
      local r, g, b = color:GetRGB()
      w.bar.tex:SetVertexColor(r, g, b, 1)
      w.border:SetBackdropBorderColor(r, g, b, 1)
    end) then HideLow(btn) return end
  else
    SetBlend(w, "BLEND")
    w.bar.tex:SetVertexColor(c.r, c.g, c.b, 1)
    w.border:SetBackdropBorderColor(c.r, c.g, c.b, 1)
    w.text:SetTextColor(c.r, c.g, c.b, 1)
  end
  for _, part in ipairs(parts) do
    local f, on = part[1], part[2]
    f:SetShown(on)
    if on and db.lowManaPulse ~= false then
      if not f.pulse:IsPlaying() then f.pulse:Play() end
    else
      f.pulse:Stop()
    end
  end
end
