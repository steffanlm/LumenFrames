-- Lumen Frames: aura scanning and display.
--
-- Midnight rules we design around:
--  * In combat, most AuraData fields (spellId, name, icon, dispelName, duration,
--    expirationTime, applications) can be secret. auraInstanceID,
--    isHelpful/isHarmful and isFromPlayerOrPlayerPet are never secret.
--  * Filter strings are evaluated by the game client, so "which debuffs can I
--    dispel" and "which buffs are mine" are answered by the filter itself, not
--    by Lua comparing secret fields.
--  * Secret icon fileIDs, stack counts and duration objects can be handed to
--    widgets directly; we never compare or do math on them.
local _, ns = ...

local C_UnitAuras = C_UnitAuras
local Readable = ns.Readable

---------------------------------------------------------------------------
-- Aura queries
---------------------------------------------------------------------------
local function QueryAuras(unit, filter, maxCount)
  if C_UnitAuras.GetUnitAuras then
    local ok, list = pcall(C_UnitAuras.GetUnitAuras, unit, filter, maxCount)
    if ok then return list or {} end
    return nil -- filter token not supported on this client
  end
  local list = {}
  for i = 1, maxCount or 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filter)
    if not ok then return nil end -- refused (enemy auras in combat)
    if not a then break end
    list[#list + 1] = a
  end
  return list
end

-- Crowd control on a friend (Polymorph, fears, stuns...): always worth seeing,
-- dispellable by you or not. The game's own CROWD_CONTROL filter where the
-- client has it, else by name (names can be hidden in combat).
local CC_NAMES = {}
for _, n in ipairs({ "Polymorph", "Polymorph: Pig", "Polymorph: Turtle", "Fear", "Psychic Scream",
  "Howl of Terror", "Intimidating Shout", "Hammer of Justice", "Sap", "Gouge", "Blind", "Hibernate",
  "Sleep", "Mind Control", "Seduction", "Kidney Shot", "Cheap Shot", "Freezing Trap", "Freezing Trap Effect",
  "Scatter Shot", "Entangling Roots", "Frost Nova", "War Stomp", "Banish", "Death Coil", "Hex", "Repentance",
  "Charm", "Dominate Mind", "Shackle Undead", "Wyvern Sting", "Bash", "Pounce", "Silence", "Counterspell",
  "Stun", "Knockdown", "Terrify", "Horrify", "Panic" }) do CC_NAMES[n] = true end
local ccFilterOK -- nil = untested, false = unsupported
local function GetCrowdControl(unit, skip, maxCount)
  local out = {}
  if ccFilterOK ~= false then
    local list = QueryAuras(unit, "HARMFUL|CROWD_CONTROL", maxCount)
    if list then ccFilterOK = true end
    if list and #list > 0 then
      for _, a in ipairs(list) do if not skip[a.auraInstanceID] then out[#out + 1] = a end end
      return out
    end
    if not list then ccFilterOK = false end
  end
  for _, a in ipairs(QueryAuras(unit, "HARMFUL", 40) or {}) do
    local name = Readable(a.name)
    if type(name) == "string" and not skip[a.auraInstanceID]
      and (CC_NAMES[name] or name:find("^Polymorph")) then
      out[#out + 1] = a
      if #out >= maxCount then break end
    end
  end
  return out
end

-- Pick the best "debuffs I can dispel" filter the client supports.
local DISPEL_FILTERS = { "HARMFUL|RAID_PLAYER_DISPELLABLE", "HARMFUL|RAID" }
local dispelFilter
local function FilterDispellable(unit, maxCount)
  if dispelFilter then return QueryAuras(unit, dispelFilter, maxCount) or {} end
  for _, filt in ipairs(DISPEL_FILTERS) do
    local list = QueryAuras(unit, filt, maxCount)
    if list then
      dispelFilter = filt
      return list
    end
  end
  return {}
end
-- For the dispel alert: is this debuff surely yours to remove? With the
-- strict filter, yes; with the loose "HARMFUL|RAID" fallback (every raid
-- debuff) only when its type is readable and one you can dispel.
function ns.DispelSure(aura)
  if dispelFilter == "HARMFUL|RAID_PLAYER_DISPELLABLE" then return true end
  local t = aura and Readable(aura.dispelName)
  return t ~= nil and ns.dispelTypes and ns.dispelTypes[t] and true or false
end
-- The game's filter, plus any debuff whose type we can read and can remove.
-- (The filter missed Magic debuffs in Zul'Farrak, 2026-12-22.)
local function GetDispellable(unit, maxCount)
  local list = FilterDispellable(unit, maxCount)
  if not next(ns.dispelTypes or {}) then return list end
  local have = {}
  for _, a in ipairs(list) do have[a.auraInstanceID] = true end
  for _, a in ipairs(QueryAuras(unit, "HARMFUL", 40) or {}) do
    if #list >= (maxCount or 40) then break end
    local t = Readable(a.dispelName)
    if t and ns.dispelTypes[t] and not have[a.auraInstanceID] then
      list[#list + 1] = a
      have[a.auraInstanceID] = true
    end
  end
  return list
end
-- /lumen dispels: every debuff on you and the party, and whether Lumen sees it as dispellable.
function ns.DispelReport()
  local P = ns.Print
  P("Dispel filter in use: " .. tostring(dispelFilter or "not chosen yet"))
  local units = { "player" }
  for i = 1, 4 do if UnitExists("party" .. i) then units[#units + 1] = "party" .. i end end
  local any = false
  for _, u in ipairs(units) do
    local inFilter = {}
    for _, a in ipairs(FilterDispellable(u, 40)) do inFilter[a.auraInstanceID] = true end
    local mine = {}
    for _, a in ipairs(GetDispellable(u, 40)) do mine[a.auraInstanceID] = true end
    local all = QueryAuras(u, "HARMFUL", 40)
    if all == nil then P(u .. ": debuffs hidden by the game") end
    for _, a in ipairs(all or {}) do
      any = true
      local name, t = Readable(a.name), a.dispelName
      P(("%s: %s, type %s, game filter %s, Lumen %s"):format(u, tostring(name or "hidden"),
        t == nil and "none" or (Readable(t) and tostring(t) or "hidden"),
        inFilter[a.auraInstanceID] and "yes" or "no", mine[a.auraInstanceID] and "dispellable" or "not dispellable"))
    end
  end
  if not any then P("No debuffs on you or the party right now.") end
end

---------------------------------------------------------------------------
-- Dispel colors. Out of combat dispelName is readable and we use our own table.
-- In combat we ask the game for the color through a color curve (12.x API);
-- if that is unavailable we fall back to one "dispellable" highlight color.
---------------------------------------------------------------------------
local DISPEL_ENUM = { [1] = "Magic", [2] = "Curse", [3] = "Disease", [4] = "Poison", [11] = "Bleed" }
local dispelCurve -- nil = not built yet, false = unsupported

local function GetDispelCurve()
  if dispelCurve == nil then
    dispelCurve = false
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
      local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
      if ok and curve then
        if Enum.LuaCurveType and curve.SetType then
          pcall(curve.SetType, curve, Enum.LuaCurveType.Step)
        end
        for id, name in pairs(DISPEL_ENUM) do
          local c = ns.DISPEL_COLORS[name]
          pcall(curve.AddPoint, curve, id, CreateColor(c[1], c[2], c[3], 1))
        end
        dispelCurve = curve
      end
    end
  end
  return dispelCurve or nil
end

-- "Can I remove this?" curves for when the type is hidden (in combat): the
-- game picks the color, Lua never reads the type. border: your types in their
-- color, everything else red. glow: your types in their color, others invisible.
local canCurves, canSig = {}, nil
local function CanDispelCurve(kind)
  if not (C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor) then return nil end
  local sig = ""
  for _, name in pairs(DISPEL_ENUM) do if ns.dispelTypes[name] then sig = sig .. name end end
  if sig ~= canSig then canCurves, canSig = {}, sig end
  if canCurves[kind] == nil then
    canCurves[kind] = false
    local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
    if ok and curve then
      if Enum.LuaCurveType and curve.SetType then pcall(curve.SetType, curve, Enum.LuaCurveType.Step) end
      local other = kind == "border" and CreateColor(1, 0.15, 0.15, 1) or CreateColor(0, 0, 0, 0)
      pcall(curve.AddPoint, curve, 0, other)
      for id = 1, 11 do
        local name = DISPEL_ENUM[id]
        local c = name and ns.dispelTypes[name] and ns.DISPEL_COLORS[name]
        pcall(curve.AddPoint, curve, id, c and CreateColor(c[1], c[2], c[3], 1) or other)
      end
      canCurves[kind] = curve
    end
  end
  return canCurves[kind] or nil
end
-- setter(r, g, b, a) with the game's answer; false when it can't tell.
local function ApplyCanDispel(unit, aura, kind, setter)
  local curve = CanDispelCurve(kind)
  if not (curve and C_UnitAuras.GetAuraDispelTypeColor) then return false end
  local ok, color = pcall(C_UnitAuras.GetAuraDispelTypeColor, unit, aura.auraInstanceID, curve)
  return ok and color and pcall(function() setter(color:GetRGBA()) end) and true or false
end

-- Applies the dispel color of an aura to a texture-like object (SetVertexColor)
-- or a backdrop border (SetBackdropBorderColor via setter).
local function ApplyDispelColor(unit, aura, setter)
  local name = Readable(aura.dispelName)
  if name and ns.DISPEL_COLORS[name] then
    local c = ns.DISPEL_COLORS[name]
    setter(c[1], c[2], c[3])
    return
  end
  local curve = GetDispelCurve()
  if curve and C_UnitAuras.GetAuraDispelTypeColor then
    local ok, color = pcall(C_UnitAuras.GetAuraDispelTypeColor, unit, aura.auraInstanceID, curve)
    if ok and color and pcall(function() setter(color:GetRGB()) end) then return end
  end
  local c = ns.DISPEL_COLORS.Unknown
  setter(c[1], c[2], c[3])
end

---------------------------------------------------------------------------
-- Frame-wide dispel highlight: thick colored border (pulsing), a strong
-- tint over the health and a big icon of the debuff, so it can't be missed.
---------------------------------------------------------------------------
local function DispelWidgets(btn)
  local db, glow = ns.db, btn.dispelGlow
  local size = db.dispelBorderSize or 4
  if btn.dispelSize ~= size then
    glow:ClearAllPoints()
    glow:SetPoint("TOPLEFT", -size, size)
    glow:SetPoint("BOTTOMRIGHT", size, -size)
    glow:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = size })
    btn.dispelSize = size
  end
  if not glow.pulse then
    local ag = glow:CreateAnimationGroup()
    ag:SetLooping("BOUNCE")
    local a = ag:CreateAnimation("Alpha")
    a:SetFromAlpha(1)
    a:SetToAlpha(0.3)
    a:SetDuration(0.45)
    a:SetSmoothing("IN_OUT")
    glow.pulse = ag
  end
  if not btn.dispelIcon then
    local holder = CreateFrame("Frame", nil, btn.overlay or btn)
    holder:SetFrameLevel((btn.overlay or btn):GetFrameLevel() + 3)
    local t = holder:CreateTexture(nil, "OVERLAY")
    t:SetAllPoints()
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    holder.border = holder:CreateTexture(nil, "BORDER")
    holder.border:SetPoint("TOPLEFT", -2, 2)
    holder.border:SetPoint("BOTTOMRIGHT", 2, -2)
    holder.border:SetColorTexture(1, 1, 1, 1)
    holder.tex = t
    holder:Hide()
    btn.dispelIcon = holder
  end
end

-- color(setter) paints the parts; icon is the aura's icon (secret is fine).
local function DispelOn(btn, color, icon)
  local db = ns.db
  DispelWidgets(btn)
  local ta = db.dispelTintAlpha or 0.4
  local di = btn.dispelIcon
  -- a: 1, or the game's hidden answer (0 = not yours to remove).
  color(function(r, g, b, a)
    a = a or 1
    btn.dispelGlow:SetBackdropBorderColor(r, g, b, a)
    btn.dispelTint:SetVertexColor(r, g, b, a)
    btn.dispelTint:SetAlpha(ta)
    di.border:SetVertexColor(r, g, b, a)
    di.tex:SetVertexColor(1, 1, 1, a)
  end)
  btn.dispelGlow:Show()
  btn.dispelTint:SetShown(ta > 0)
  if db.dispelPulse ~= false then
    if not btn.dispelGlow.pulse:IsPlaying() then btn.dispelGlow.pulse:Play() end
  else
    btn.dispelGlow.pulse:Stop()
    btn.dispelGlow:SetAlpha(1)
  end
  local pos = db.dispelIconPos or "right"
  if icon and pos ~= "none" then
    local h = btn.health:GetHeight() or 20
    local size = math.max(10, math.min(db.dispelIconSize or 24, h - 4))
    di:SetSize(size, size)
    di:ClearAllPoints()
    if pos == "center" then di:SetPoint("CENTER", btn.health, "CENTER")
    elseif pos == "left" then di:SetPoint("LEFT", btn.health, "LEFT", 4, 0)
    else di:SetPoint("RIGHT", btn.health, "RIGHT", -4, 0) end
    di.tex:SetTexture(icon)
    di:Show()
  else
    di:Hide()
  end
end
ns.DispelOn = DispelOn

local function DispelOff(btn)
  btn.dispelGlow:Hide()
  btn.dispelTint:Hide()
  if btn.dispelGlow.pulse then btn.dispelGlow.pulse:Stop() end
  if btn.dispelIcon then btn.dispelIcon:Hide() end
end
ns.DispelOff = DispelOff

---------------------------------------------------------------------------
-- Icon widgets
---------------------------------------------------------------------------
function ns.CreateAuraIcon(parent, size)
  local icon = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  icon:SetSize(size, size)
  icon:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  icon:SetBackdropBorderColor(0, 0, 0, 1)

  icon.tex = icon:CreateTexture(nil, "ARTWORK")
  icon.tex:SetPoint("TOPLEFT", 1, -1)
  icon.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  icon.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  icon.cd = CreateFrame("Cooldown", nil, icon, "CooldownFrameTemplate")
  icon.cd:SetAllPoints(icon.tex)
  icon.cd:SetReverse(true)
  icon.cd:SetDrawEdge(false)
  icon.cd:SetHideCountdownNumbers(size < 18)

  icon.count = icon:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
  icon.count:SetPoint("BOTTOMRIGHT", 2, -1)

  -- Hover: the game's own aura tooltip (rank, time left, who cast it).
  -- Clicks pass through, so click-casting on the frame keeps working.
  icon:SetScript("OnEnter", function(self) ns.AuraTooltip(self) end)
  icon:SetScript("OnLeave", function() GameTooltip:Hide() end)
  icon:EnableMouse(false)
  icon:Hide()
  return icon
end

function ns.AuraTooltip(icon)
  if ns.db.auraTooltipCombat == false and InCombatLockdown() then return end
  GameTooltip:SetOwner(icon, "ANCHOR_BOTTOMRIGHT")
  if icon.lumenMissing then
    GameTooltip:SetText("Missing: " .. icon.lumenMissing, 1, 0.3, 0.3)
    GameTooltip:AddLine("Lumen reminder, not a buff you have. Turn it off under /lumen > Group helpers.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
    return
  end
  -- Show the aura as the game shows it on the unit ("+56 Stamina"), never
  -- the spell's own tooltip (mana cost, cast time), which is what the user
  -- saw on tracked icons (2026-12-26).
  local fn = icon.harmful and GameTooltip.SetUnitDebuffByAuraInstanceID or GameTooltip.SetUnitBuffByAuraInstanceID
  local function Try(unit, inst)
    if not (fn and unit and inst) then return false end
    GameTooltip:ClearLines()
    local ok = pcall(fn, GameTooltip, unit, inst)
    return ok and (GameTooltip:NumLines() or 0) > 0
  end
  local ok = Try(icon.auraUnit, icon.auraInstance)
  local spell, unit = icon.auraSpell, icon.lumenUnit or icon.auraUnit
  if not ok and spell and unit and C_UnitAuras and C_UnitAuras.GetUnitAuraBySpellID then
    -- Tracked icon: find the real aura on the unit, if the game lets us.
    local okA, a = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, spell)
    if okA and a then ok = Try(unit, a.auraInstanceID) end
  end
  if not ok and spell and C_Spell then
    -- Last resort: the spell's description (what it does), not its cost.
    GameTooltip:ClearLines()
    local function Get(f) if f then local okF, v = pcall(f, spell); if okF then return v end end end
    local name, desc = Get(C_Spell.GetSpellName), Get(C_Spell.GetSpellDescription)
    if name then pcall(GameTooltip.AddLine, GameTooltip, name, 1, 1, 1) end
    if desc then pcall(GameTooltip.AddLine, GameTooltip, desc, 1, 0.82, 0, true) end
    ok = (GameTooltip:NumLines() or 0) > 0
  end
  if ok then GameTooltip:Show() else GameTooltip:Hide() end
end

-- Turn the hover on for a frame's icons (setting per frame type).
function ns.ApplyAuraMouse(btn)
  local db = ns.db
  local party = not btn.isPlayer and not btn.kind
  local on = db.auraTooltips ~= false and (not party or db.auraTooltipsParty)
  for _, list in ipairs({ btn.debuffs or {}, btn.buffs or {}, btn.buffs2 or {} }) do
    for _, icon in ipairs(list) do
      icon:EnableMouse(on)
      if on and icon.SetMouseClickEnabled then icon:SetMouseClickEnabled(false) end
    end
  end
end

local function SetIconCooldown(icon, unit, aura)
  icon.cd:Clear()
  -- 12.x: duration objects are the secret-safe path.
  if C_UnitAuras.GetAuraDuration and icon.cd.SetCooldownFromDurationObject then
    local ok, dur = pcall(C_UnitAuras.GetAuraDuration, unit, aura.auraInstanceID)
    if ok and dur and pcall(icon.cd.SetCooldownFromDurationObject, icon.cd, dur) then return end
  end
  local duration, expires = Readable(aura.duration), Readable(aura.expirationTime)
  if duration and expires and duration > 0 then
    icon.cd:SetCooldown(expires - duration, duration)
  end
end

local function SetIconCount(icon, unit, aura)
  if C_UnitAuras.GetAuraApplicationDisplayCount then
    local ok, text = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, unit, aura.auraInstanceID, 2, 99)
    if ok then icon.count:SetText(text) return end
  end
  local n = Readable(aura.applications)
  icon.count:SetText((n and n > 1) and n or "")
end

-- Long buffs (Fortitude, Mark of the Wild, Beacon...) vs HoTs and short
-- buffs. In combat the duration can be secret, so what we learned about each
-- aura out of combat is remembered by its instance id. Unknown auras (a HoT
-- cast mid-fight) count as short.
local LONG_BUFF = 300 -- seconds
local function IsLongBuff(btn, aura)
  local id = Readable(aura.auraInstanceID)
  local dur = Readable(aura.duration)
  btn.longBuffs = btn.longBuffs or {}
  if dur then
    local long = dur == 0 or dur >= LONG_BUFF
    if id then btn.longBuffs[id] = long end
    return long
  end
  return id and btn.longBuffs[id] or false
end

-- Tracking (Find Herbs, Find Minerals, Track Humanoids...) is a buff too,
-- but means nothing on a party member's frame. Known by spell ID, with the
-- name as a fallback; remembered by instance id for combat, where both
-- can be secret.
local TRACKING = {
  [2383] = true, [2580] = true, [2481] = true, [43308] = true, -- herbs, minerals, treasure, fish
  [1494] = true, [19883] = true, [19884] = true, [19885] = true, [19880] = true,
  [19878] = true, [19882] = true, [19879] = true, [5225] = true, [5500] = true, [5502] = true,
}
local function IsTracking(btn, aura)
  local key = Readable(aura.auraInstanceID)
  btn.tracking = btn.tracking or {}
  local id, name = Readable(aura.spellId), Readable(aura.name)
  if id or name then
    local t = (id and TRACKING[id]) or (type(name) == "string"
      and (name:find("^Find ") or name:find("^Track ") or name:find("^Sense ")) and true) or false
    if key then btn.tracking[key] = t end
    return t
  end
  return key and btn.tracking[key] or false
end

local function ShowAura(icon, unit, aura)
  -- What the hover tooltip needs (ids are passed as-is; secret is fine).
  icon.auraUnit, icon.auraInstance, icon.auraSpell, icon.lumenUnit = unit, aura.auraInstanceID, aura.spellId, unit
  icon.tex:SetTexture(aura.icon) -- secret fileIDs are accepted here
  SetIconCooldown(icon, unit, aura)
  SetIconCount(icon, unit, aura)
  icon:Show()
end

---------------------------------------------------------------------------
-- Prayer of Mending: its own marker on the frame, with the jumps left.
---------------------------------------------------------------------------
-- Buff + cast ids of every rank (41635/48110/48111 buffs, 33076/48112/48113 casts).
local POM_IDS = { [41635] = true, [33076] = true, [225275] = true, [48110] = true, [48111] = true,
  [48112] = true, [48113] = true }
local pomNameOf = {}
-- Any PoM id, also ranks this list lacks: checked by the spell's name.
local function IsPomId(id)
  id = Readable(id)
  if not id then return false end
  if POM_IDS[id] then return true end
  if pomNameOf[id] == nil then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    pomNameOf[id] = (ok and Readable(n) == "Prayer of Mending") or false
  end
  return pomNameOf[id]
end
local POM_ICON = 135944
-- Is this aura Prayer of Mending? By id or name; nil when both are hidden.
local function IsPomAura(a)
  local id, name = Readable(a.spellId), Readable(a.name)
  if id == nil and name == nil then return nil end
  return (id and IsPomId(id)) or name == "Prayer of Mending" or false
end
-- HoTs from any healer, shown on tanks (user ask 2026-12-26). By name, so
-- every rank matches.
local HOT_NAMES = { ["Renew"] = true, ["Rejuvenation"] = true, ["Regrowth"] = true, ["Lifebloom"] = true,
  ["Wild Growth"] = true, ["Riptide"] = true, ["Earth Shield"] = true, ["Earthliving"] = true,
  ["Tranquility"] = true, ["Gift of the Naaru"] = true, ["First Aid"] = true, ["Holy Word: Renew"] = true }

local function PomWidget(btn)
  if btn.pom then return btn.pom end
  local parent = btn.overlay or btn
  local f = CreateFrame("Frame", nil, parent)
  f:SetFrameLevel(parent:GetFrameLevel() + 5)
  f.border = f:CreateTexture(nil, "BORDER")
  f.border:SetPoint("TOPLEFT", -2, 2)
  f.border:SetPoint("BOTTOMRIGHT", 2, -2)
  f.border:SetColorTexture(1, 0.85, 0.2, 1)
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetAllPoints()
  f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  f.count = f:CreateFontString(nil, "OVERLAY")
  f.count:SetPoint("CENTER", f, "CENTER", 0, 0)
  f.count:SetShadowOffset(1, -1)
  f.count:SetShadowColor(0, 0, 0, 1)
  f:Hide()
  btn.pom = f
  return f
end

local function FindPom(unit)
  local onlyMine = ns.db.pomOnlyMine
  -- Direct lookup first (some clients allow it when a full scan is refused).
  if C_UnitAuras.GetUnitAuraBySpellID then
    for id in pairs(POM_IDS) do
      local ok, a = pcall(C_UnitAuras.GetUnitAuraBySpellID, unit, id)
      -- Caster hidden (combat): count it as yours; only "not yours" for sure skips it.
      if ok and a and (not onlyMine or Readable(a.isFromPlayerOrPlayerPet) ~= false) then return a end
    end
  end
  local list = QueryAuras(unit, onlyMine and "HELPFUL|PLAYER" or "HELPFUL", 40)
  if not list then return nil, true end -- refused
  local secret = false
  for _, a in ipairs(list) do
    local id = Readable(a.spellId)
    if id == nil then secret = true end
    if id and IsPomId(id) then return a end
    local name = Readable(a.name)
    if name == "Prayer of Mending" then return a end
  end
  return nil, secret
end

-- Where the marker sits. "MISSING": in the missing-buff row, right after
-- the last reminder icon shown (or in the row's first spot when none is).
-- Called again after the missing-buff icons change (Helpers.lua).
function ns.PlacePom(btn)
  local f, db = btn.pom, ns.db
  if not f then return end
  f:ClearAllPoints()
  local pos = db.pomPos or "MISSING"
  local nx, ny = db.pomX or 0, db.pomY or 0
  if pos == "HOTS" and btn.buffs and btn.buffs[1] and not btn.kind then
    -- Party: in the HoT row inside the frame, in the next free icon spot.
    local n = 0
    for i, ic in ipairs(btn.buffs) do if ic:IsShown() then n = i else break end end
    local slot = btn.buffs[math.min(n + 1, #btn.buffs)]
    f:SetPoint("CENTER", slot, "CENTER", nx, ny)
    f:SetFrameLevel(slot:GetFrameLevel() + 1)
    return
  end
  if pos == "HOTS" then pos = "MISSING" end
  if pos == "MISSING" and btn.missing and not btn.isPet then
    local last = btn.missing:IsShown() and btn.missing or nil
    if last and btn.missingExtra then
      for i = 2, 20 do -- keys start at 2, so # can't be used
        local ic = btn.missingExtra[i]
        if ic and ic:IsShown() then last = ic else break end
      end
    end
    if not last then
      f:SetPoint("CENTER", btn.missing, "CENTER", nx, ny)
    elseif btn.missingWhere == "left" then
      f:SetPoint("RIGHT", last, "LEFT", -3 + nx, ny)
    else
      f:SetPoint("LEFT", last, "RIGHT", 3 + nx, ny)
    end
    f:SetFrameLevel(btn.missing:GetFrameLevel() + 1)
    return
  end
  if pos == "MISSING" then pos = "TOPRIGHT" end
  local ix = pos:find("LEFT") and 3 or pos:find("RIGHT") and -3 or 0
  local iy = pos:find("TOP") and -3 or pos:find("BOTTOM") and 3 or 0
  f:SetPoint(pos, btn.health, pos, ix + nx, iy + ny)
  f:SetFrameLevel((btn.overlay or btn):GetFrameLevel() + 5)
end

ns.FindPom = function(unit) return FindPom(unit) end
-- Did you cast this buff? Needs both: the game says you're the caster AND
-- it's a spell you know (the caster flag alone let a shaman's Maelstrom
-- Weapon through, 2026-12-25). true / false, or nil when hidden.
local function IsMine(aura)
  local from = Readable(aura.isFromPlayerOrPlayerPet)
  local src = Readable(aura.sourceUnit)
  if from == false then return false end
  if src ~= nil and src ~= "" and src ~= "player" and src ~= "pet" and src ~= "vehicle" then return false end
  local id, name = Readable(aura.spellId), Readable(aura.name)
  if id == nil and name == nil then return nil end
  if not ns.KnownSpell(id, name) then return false end
  if from == true or src == "player" or src == "pet" or src == "vehicle" then return true end
  return nil -- your spell, but the caster is hidden: could be another priest's
end
local function UpdatePom(btn, unit)
  local db = ns.db
  local f = btn.pom
  if db.pomIndicator == false or btn.hostile then if f then f:Hide() end return end
  local aura, unsure = FindPom(unit)
  if not aura and unsure then
    -- The game hid the buffs: keep what we showed, but not past its end.
    if f and f:IsShown() and f.expires and GetTime() > f.expires then f:Hide() end
    return
  end
  if not aura then btn.pomInstance = nil if f then f:Hide() end return end
  btn.pomInstance = Readable(aura.auraInstanceID)
  f = PomWidget(btn)
  local size = db.pomSize or 16
  f:SetSize(size, size)
  ns.PlacePom(btn)
  f.tex:SetTexture(aura.icon or POM_ICON)
  f.count:SetFont(STANDARD_TEXT_FONT, math.max(9, math.floor(size * 0.75)), "THICKOUTLINE")
  local shown = false
  if C_UnitAuras.GetAuraApplicationDisplayCount then
    local ok, text = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, unit, aura.auraInstanceID, 1, 99)
    if ok then f.count:SetText(text) shown = true end
  end
  if not shown then
    local n = Readable(aura.applications)
    f.count:SetText((n and n > 0) and n or "")
  end
  local exp = Readable(aura.expirationTime)
  f.expires = (exp and exp > 0) and exp or (GetTime() + 30)
  f:Show()
end
ns.UpdatePom = UpdatePom

---------------------------------------------------------------------------
-- Per-frame update
---------------------------------------------------------------------------
-- Enemy on the target / target-of-target frame: your debuffs (or all
-- debuffs) on it, and its buffs, with ones you can purge/steal outlined blue.
local function UpdateEnemyAuras(btn, unit, cfg)
  local db = ns.db
  DispelOff(btn)
  if btn.pom then btn.pom:Hide() end
  btn.missing:Hide()
  local filter = db.targetOnlyMyDebuffs and "HARMFUL|PLAYER" or "HARMFUL"
  local shown = 0
  -- Fall back to all debuffs if this client rejects the "mine only" filter.
  local list = QueryAuras(unit, filter, cfg.maxDebuffs) or QueryAuras(unit, "HARMFUL", cfg.maxDebuffs)
  local T = ns.DebuffTracker
  -- In combat the game sometimes answers with an empty list instead of
  -- refusing: then the debuffs we tracked ourselves are the better answer.
  if list and #list == 0 and InCombatLockdown() and T and db.trackMyDebuffs ~= false then
    local tracked = T.Get(unit)
    if tracked and #tracked > 0 then list = nil end
  end
  if list then
    for _, aura in ipairs(list) do
      if shown >= cfg.maxDebuffs then break end
      shown = shown + 1
      local icon = btn.debuffs[shown]
      ShowAura(icon, unit, aura)
      icon:SetBackdropBorderColor(0.8, 0.1, 0.1, 1)
    end
  elseif T and db.trackMyDebuffs ~= false then
    -- The game refused the read (enemy, in combat): show the debuffs we
    -- tracked ourselves from your casts / the combat log.
    for _, e in ipairs(T.Get(unit) or {}) do
      if shown >= cfg.maxDebuffs then break end
      shown = shown + 1
      local icon = btn.debuffs[shown]
      icon.auraUnit, icon.auraInstance, icon.auraSpell, icon.lumenUnit = nil, nil, e.id, unit
      icon.tex:SetTexture(e.icon)
      icon.cd:Clear()
      if e.dur > 0 then icon.cd:SetCooldown(e.start, e.dur) end
      icon.count:SetText("")
      icon:SetBackdropBorderColor(0.8, 0.1, 0.1, 1)
      icon:Show()
    end
  end
  for i = shown + 1, #btn.debuffs do btn.debuffs[i]:Hide() end
  local b = 0
  for _, aura in ipairs(QueryAuras(unit, "HELPFUL", cfg.maxBuffs) or {}) do
    if b >= cfg.maxBuffs then break end
    b = b + 1
    local icon = btn.buffs[b]
    ShowAura(icon, unit, aura)
    if Readable(aura.isStealable) == true then
      icon:SetBackdropBorderColor(0.3, 0.7, 1, 1)
    else
      icon:SetBackdropBorderColor(0, 0, 0, 1)
    end
  end
  for i = b + 1, #btn.buffs do btn.buffs[i]:Hide() end
end

function ns.UpdateAuras(btn)
  local unit, db = btn.unit, ns.db
  if not unit or not UnitExists(unit) then return end
  local cfg = btn.cfg or ns.FrameCfg(btn)
  if btn.hostile then return UpdateEnemyAuras(btn, unit, cfg) end
  local maxDebuffs, maxBuffs = cfg.maxDebuffs, cfg.maxBuffs

  -- Debuffs ----------------------------------------------------------------
  -- The target frame shows every debuff on friends (dispellable ones first,
  -- in their color); party, player and ToT follow "Only debuffs I can dispel".
  local onlyDisp = db.onlyDispellable and btn.kind ~= "target"
  local dispellable = GetDispellable(unit, onlyDisp and math.max(maxDebuffs, 1) or 40)
  local shown = 0
  local firstDispellable
  local ccMaybe -- crowd control whose type is hidden: maybe yours to remove

  if onlyDisp then
    local seen = {}
    for _, aura in ipairs(dispellable) do
      if shown >= maxDebuffs then break end
      shown = shown + 1
      local icon = btn.debuffs[shown]
      ShowAura(icon, unit, aura)
      ApplyDispelColor(unit, aura, function(r, g, b) icon:SetBackdropBorderColor(r, g, b, 1) end)
      firstDispellable = firstDispellable or aura
      seen[aura.auraInstanceID] = true
    end
    -- Crowd control you can't dispel still shows, with a red border.
    if db.showCrowdControl ~= false and shown < math.max(maxDebuffs, 1) then
      for _, aura in ipairs(GetCrowdControl(unit, seen, math.max(maxDebuffs, 1) - shown)) do
        if shown >= math.max(maxDebuffs, 1) then break end
        shown = shown + 1
        local icon = btn.debuffs[shown]
        if not icon then break end
        ShowAura(icon, unit, aura)
        -- Type hidden (combat): the game colors it blue etc. if you can remove
        -- it (Hex in Zul'Farrak is Magic), red if not.
        if Readable(aura.dispelName) ~= nil
          or not ApplyCanDispel(unit, aura, "border", function(r, g, b, a) icon:SetBackdropBorderColor(r, g, b, a) end) then
          icon:SetBackdropBorderColor(1, 0.15, 0.15, 1)
        elseif not ccMaybe then
          ccMaybe = aura
        end
      end
    end
  else
    -- auraInstanceID is never secret, so it is safe as a table key.
    local canDispel = {}
    for _, aura in ipairs(dispellable) do canDispel[aura.auraInstanceID] = true end
    -- Dispellable debuffs first so they never get pushed off the frame.
    local all = QueryAuras(unit, "HARMFUL", 40) or {}
    table.sort(all, function(a, b)
      return (canDispel[a.auraInstanceID] and 1 or 0) > (canDispel[b.auraInstanceID] and 1 or 0)
    end)
    for _, aura in ipairs(all) do
      if shown >= maxDebuffs then break end
      shown = shown + 1
      local icon = btn.debuffs[shown]
      ShowAura(icon, unit, aura)
      if canDispel[aura.auraInstanceID] then
        ApplyDispelColor(unit, aura, function(r, g, b) icon:SetBackdropBorderColor(r, g, b, 1) end)
        firstDispellable = firstDispellable or aura
      else
        icon:SetBackdropBorderColor(0, 0, 0, 1)
      end
    end
  end
  for i = shown + 1, #btn.debuffs do btn.debuffs[i]:Hide() end
  -- Click a debuff icon to dispel it (out of combat, like the missing-buff icons).
  for i = 1, #btn.debuffs do
    local icon = btn.debuffs[i]
    local spell, name
    if i <= shown and not InCombatLockdown() and icon.auraInstance and ns.DispelSpellFor
      and C_UnitAuras.GetAuraDataByAuraInstanceID then
      local ok, a = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, icon.auraInstance)
      if ok and a then
        spell = ns.DispelSpellFor(Readable(a.dispelName))
        name = Readable(a.name)
      end
    end
    icon.lumenCast, icon.lumenDispel = spell, spell and (name or "debuff") or nil
    icon.lumenUseItem, icon.lumenMissing = nil, nil
    if spell then
      icon.lumenCastUnit, icon.lumenCastBtn = unit, btn
      if ns.missingIcons then ns.missingIcons[icon] = true end
    end
  end

  -- Frame-wide dispel highlight
  if db.dispelBorder and firstDispellable then
    DispelOn(btn, function(set) ApplyDispelColor(unit, firstDispellable, set) end, firstDispellable.icon)
  elseif db.dispelBorder and ccMaybe then
    -- Shown only if the game says you can remove it (invisible otherwise).
    DispelOn(btn, function(set)
      if not ApplyCanDispel(unit, ccMaybe, "glow", set) then set(0, 0, 0, 0) end
    end, ccMaybe.icon)
  else
    DispelOff(btn)
  end
  if ns.DispelAlert then ns.SafeCall("dispel alert", ns.DispelAlert, btn, unit, firstDispellable) end

  ns.SafeCall("prayer of mending", UpdatePom, btn, unit)

  -- Your buffs / HoTs ---------------------------------------------------------
  local all = (btn.isPlayer and db.playerAllBuffs) or (btn.kind == "target" and db.targetAllBuffs ~= false)
    or (not btn.isPlayer and not btn.kind and db.partyAllBuffs)
  local T = ns.DebuffTracker
  if T and T.Snapshot and not InCombatLockdown() then T.Snapshot(unit) end
  local buffFilter = all and "HELPFUL" or "HELPFUL|PLAYER"
  local mine = QueryAuras(unit, buffFilter, all and 40 or math.max(maxBuffs, 1))
  if mine == nil and all then mine = QueryAuras(unit, "HELPFUL|PLAYER", math.max(maxBuffs, 1)) end
  -- In combat the game sometimes answers with an empty list instead of
  -- refusing: then show what we know (snapshot + your own casts) instead
  -- of nothing (seen on the tank as target).
  if mine and #mine == 0 and InCombatLockdown() and T and T.GetHoTs and T.GetHoTs(unit, all) then mine = nil end
  local b = 0
  if mine and all then
    -- Your own buffs and HoTs first, so others' buffs never push them off.
    -- (isFromPlayerOrPlayerPet is never secret.)
    local own, other = {}, {}
    for _, a in ipairs(mine) do
      if a.isFromPlayerOrPlayerPet == true then own[#own + 1] = a else other[#other + 1] = a end
    end
    for _, a in ipairs(other) do own[#own + 1] = a end
    mine = own
  end
  -- Party: long buffs (Fortitude, Mark of the Wild...) go on a second line.
  local split = btn.buffs2 and cfg.splitBuffs
  -- Out of combat every duration is readable: start the memory afresh.
  if mine and not InCombatLockdown() then
    if btn.longBuffs then wipe(btn.longBuffs) end
    if btn.tracking then wipe(btn.tracking) end
    if btn.mineIds then wipe(btn.mineIds) end
  end
  -- Only yours: decide per aura; remember the answer by aura id (never
  -- secret) for combat. An aura nobody can place (new in combat, everything
  -- hidden): don't guess, show the HoTs tracked from your own casts instead
  -- (Battle Shout showed on every party frame in combat, 2026-12-25).
  local mineOf = {}
  if mine and not all then
    btn.mineIds = btn.mineIds or {}
    mineOf = {}
    local unknown = false
    for _, a in ipairs(mine) do
      local iid = Readable(a.auraInstanceID)
      local m = IsMine(a)
      if m == nil and iid then m = btn.mineIds[iid] end
      if m == nil then unknown = true elseif iid then btn.mineIds[iid] = m end
      mineOf[a] = m
    end
    if unknown and T and T.GetHoTs then mine = nil end
  end
  local party = not btn.isPlayer and not btn.kind
  local b2 = 0
  local function Slot(long)
    if split and long then
      if b2 >= maxBuffs then return end
      b2 = b2 + 1
      return btn.buffs2[b2]
    end
    if b >= maxBuffs then return end
    b = b + 1
    return btn.buffs[b]
  end
  if mine then
    btn.buffReadRefused = nil
    local hotsOnly = party and db.partyHotsOnly ~= false
    local pomId = db.pomIndicator ~= false and btn.pomInstance
    local pomShown = db.pomIndicator ~= false and btn.pom and btn.pom:IsShown()
    for _, aura in ipairs(mine) do
      -- Only yours unless "all": some clients ignore the PLAYER filter token
      -- (Battle Shout showed on party frames, 2026-12-25).
      local notMine = not all and mineOf[aura] ~= true
      local long = IsLongBuff(btn, aura)
      local skip = notMine or (party and IsTracking(btn, aura)) or (hotsOnly and long)
        or (pomId and Readable(aura.auraInstanceID) == pomId) -- shown by its own marker
        or (pomShown and IsPomAura(aura)) -- same, when the instance id is hidden (PoM showed twice, 2026-12-26)
      local icon = not skip and Slot(split and long)
      if icon then
        ShowAura(icon, unit, aura)
        icon:SetBackdropBorderColor(0, 0, 0, 1)
        icon.lumenWhy = all and "all buffs on" or ("yours (" .. tostring(mineOf[aura]) .. ")")
      end
    end
  elseif T and T.GetHoTs then
    -- The game refused the read (in combat): show the HoTs we tracked from
    -- your own casts instead.
    btn.buffReadRefused = true
    for _, e in ipairs(T.GetHoTs(unit, all) or {}) do
      local long = e.dur == 0 or e.dur >= LONG_BUFF
      local skip = (party and TRACKING[e.id]) or (party and db.partyHotsOnly ~= false and long)
        or (IsPomId(e.id) and db.pomIndicator ~= false and btn.pom and btn.pom:IsShown()) -- has its own icon (any rank)
      local icon = not skip and Slot(long)
      if icon then
        icon.auraUnit, icon.auraInstance, icon.auraSpell, icon.lumenUnit = nil, nil, e.id, unit
      icon.tex:SetTexture(e.icon)
        icon.cd:Clear()
        if e.dur > 0 then icon.cd:SetCooldown(e.start, e.dur) end
        icon.count:SetText("")
        icon:SetBackdropBorderColor(0, 0, 0, 1)
        icon.lumenWhy = "tracked " .. (e.mine and "snapshot (yours)" or (all and "snapshot (all)" or "own cast"))
        icon:Show()
      end
    end
  end
  -- Tanks: HoTs from other healers too (green border). Out of combat they
  -- are read and remembered with their end time; in combat, when the game
  -- hides party buffs, the remembered ones show until they would run out
  -- (a refresh or dispel by someone else in combat can't be seen).
  if party and not all and btn.roleName == "TANK" and db.tankAllHots ~= false then
    btn.otherHots = btn.otherHots or {}
    local live = QueryAuras(unit, "HELPFUL", 40)
    local list = {}
    local shownInst = {} -- never repeat an icon your own row already shows
    for i = 1, b do local iid = Readable(btn.buffs[i].auraInstance) if iid then shownInst[iid] = true end end
    if live then
      local readable = false
      for _, a in ipairs(live) do
        local name = Readable(a.name)
        if name then readable = true end
        local iid = Readable(a.auraInstanceID)
        local own = IsMine(a) == true or (iid and (shownInst[iid] or (btn.mineIds and btn.mineIds[iid] == true)))
        if name and HOT_NAMES[name] and not own and not IsPomAura(a) then list[#list + 1] = a end
      end
      if readable then
        wipe(btn.otherHots)
        for _, a in ipairs(list) do
          local dur, exp = Readable(a.duration), Readable(a.expirationTime)
          btn.otherHots[#btn.otherHots + 1] = { icon = a.icon, dur = dur or 0, exp = exp or 0,
            spell = Readable(a.spellId), inst = Readable(a.auraInstanceID) }
        end
      else
        list = nil
      end
    end
    local function Border(icon) icon:SetBackdropBorderColor(0.1, 0.6, 0.15, 1) end
    if list then
      for _, a in ipairs(list) do
        local icon = Slot(false)
        if not icon then break end
        ShowAura(icon, unit, a)
        Border(icon)
        icon.lumenWhy = "other healer's HoT (tank)"
      end
    else
      local now = GetTime()
      for _, e in ipairs(btn.otherHots) do
        if e.exp == 0 or e.exp > now then
          local icon = Slot(false)
          if not icon then break end
          icon.auraUnit, icon.auraInstance, icon.auraSpell, icon.lumenUnit = unit, e.inst, e.spell, unit
          icon.tex:SetTexture(e.icon)
          icon.cd:Clear()
          if e.dur > 0 and e.exp > 0 then icon.cd:SetCooldown(e.exp - e.dur, e.dur) end
          icon.count:SetText("")
          Border(icon)
          icon.lumenWhy = "other healer's HoT (remembered)"
          icon:Show()
        end
      end
    end
  elseif btn.otherHots then
    wipe(btn.otherHots)
  end
  for i = b + 1, #btn.buffs do btn.buffs[i]:Hide() end
  if btn.buffs2 then for i = b2 + 1, #btn.buffs2 do btn.buffs2[i]:Hide() end end
  if btn.pom and ns.PlacePom then ns.PlacePom(btn) end -- after the HoT row is known

  -- Missing group buffs (out of combat only; Helpers.lua) --
  if ns.UpdateMissingBuffs then
    local auras = (db.missingBuffs and not InCombatLockdown()) and QueryAuras(unit, "HELPFUL", 40) or nil
    ns.UpdateMissingBuffs(btn, unit, auras)
  else
    btn.missing:Hide()
  end
end

-- /lumen auras: what the target frame sees (for bug reports).
function ns.AuraDebug(btn)
  local P = ns.Print
  btn = btn or ns.targetFrame
  if not btn or not btn.unit then P("No Lumen target frame.") return end
  local unit = btn.unit
  if not UnitExists(unit) then P("No target.") return end
  local cfg = btn.cfg or ns.FrameCfg(btn)
  P(("Target %s: hostile %s, max debuffs %s, max buffs %s, debuff position %s, only mine %s."):format(
    tostring(ns.Readable(UnitName(unit)) or "?"), tostring(btn.hostile), tostring(cfg.maxDebuffs),
    tostring(cfg.maxBuffs), tostring(cfg.debuffPos), tostring(ns.db.targetOnlyMyDebuffs)))
  for _, filt in ipairs({ "HARMFUL|PLAYER", "HARMFUL", "HELPFUL" }) do
    local a = "-"
    if C_UnitAuras.GetUnitAuras then
      local ok, list = pcall(C_UnitAuras.GetUnitAuras, unit, filt, 10)
      a = ok and tostring(list and #list or "nil") or ("error: " .. tostring(list):sub(1, 80))
    end
    local n = 0
    for i = 1, 40 do
      local ok, x = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, filt)
      if not ok or not x then break end
      n = n + 1
    end
    P(("  %s: list %s, by index %d"):format(filt, a, n))
  end
  local shown, vis = 0, 0
  for _, icon in ipairs(btn.debuffs) do
    if icon:IsShown() then shown = shown + 1 end
    if icon:IsVisible() then vis = vis + 1 end
  end
  local i1 = btn.debuffs[1]
  local ok, a1 = pcall(i1.GetEffectiveAlpha, i1)
  P(("  debuff icons shown %d, visible %d, first icon alpha %s, size %s"):format(shown, vis,
    tostring(ok and ns.Readable(a1)), tostring(ns.Readable(i1:GetWidth()))))
end


-- /lumen buffs: can we read buffs on your target and party right now?
function ns.BuffDebug()
  local P = ns.Print
  P(("Buffs (in combat: %s):"):format(tostring(InCombatLockdown())))
  for _, unit in ipairs({ "player", "target", "party1", "party2", "party3", "party4" }) do
    if UnitExists(unit) then
      local res = {}
      for _, filt in ipairs({ "HELPFUL|PLAYER", "HELPFUL" }) do
        local list = QueryAuras(unit, filt, 40)
        res[#res + 1] = filt .. ": " .. (list and tostring(#list) or "refused")
      end
      local T = ns.DebuffTracker
      local hots = T and T.GetHoTs and T.GetHoTs(unit)
      P(("  %s: %s, tracked HoTs %d"):format(unit, table.concat(res, ", "), hots and #hots or 0))
    end
  end
end

-- /lumen buffs: why each icon in the buff row is there (for bug reports).
function ns.BuffReport()
  local P, db = ns.Print, ns.db
  P(("Lumen build %s. partyAllBuffs=%s partyHotsOnly=%s playerAllBuffs=%s targetAllBuffs=%s profile=%s (group %s, solo %s)"):format(
    tostring(ns.BUILD), tostring(db.partyAllBuffs), tostring(db.partyHotsOnly), tostring(db.playerAllBuffs),
    tostring(db.targetAllBuffs), tostring(db.activeProfile), tostring(db.profileGroup), tostring(db.profileSolo)))
  if not ns.ForEachFrame then return end
  ns.ForEachFrame(function(btn)
    local unit = btn.unit or (btn.GetAttribute and btn:GetAttribute("unit"))
    if not unit or not UnitExists(unit) then return end
    local parts = {}
    for i, ic in ipairs(btn.buffs or {}) do
      if ic:IsShown() then
        local id = Readable(ic.auraSpell)
        local name = id and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(id)
        parts[#parts + 1] = ("%d:%s[%s]"):format(i, tostring(name or id or "hidden"), tostring(ic.lumenWhy))
      end
    end
    P(("%s (%s): %s"):format(tostring(Readable(UnitName(unit))), unit, #parts > 0 and table.concat(parts, "  ") or "no buff icons"))
  end)
  -- The first line scrolls away: the build again, plus a self-test of the
  -- "spell you know" check (Battle Shout 6673 must say false for a priest).
  P(("Build %s. Known-spell check: Battle Shout=%s, Renew=%s"):format(tostring(ns.BUILD),
    tostring(ns.KnownSpell and ns.KnownSpell(6673, "Battle Shout")), tostring(ns.KnownSpell and ns.KnownSpell(139, "Renew"))))
end
