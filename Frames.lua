-- Lumen Frames: secure party header, unit buttons, health, range.
local _, ns = ...

local Readable = ns.Readable
local IsSecret = ns.IsSecret
local header, anchor

local BAR = "Interface\\Buttons\\WHITE8x8"
local ROLE_ATLAS = {
  TANK = "roleicon-tiny-tank", HEALER = "roleicon-tiny-healer", DAMAGER = "roleicon-tiny-dps",
}

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local ROLE_COLORS = {
  TANK = { 0.25, 0.55, 1.00 }, HEALER = { 0.25, 0.90, 0.35 }, DAMAGER = { 0.85, 0.30, 0.30 },
}

-- Number text. "full" = 1.902 / 24.310 (separator configurable),
-- "short" = 1.9k / 24k. Secret numbers can't be split up in Lua, so in combat
-- we try Blizzard's own formatters (which may be secret-safe) and else show raw.
local function Group(n, sep)
  local s = ("%d"):format(n + 0.5)
  if sep == "" then return s end
  local out = s:reverse():gsub("(%d%d%d)", "%1" .. sep):reverse()
  if out:sub(1, #sep) == sep then out = out:sub(#sep + 1) end
  return out
end

-- which: "health" or "mana"; tdb: that frame's settings (ns.TDB).
local function Short(v, tdb, which)
  local db = ns.db
  tdb, which = tdb or db, which or "health"
  local fmt = tdb[which .. "NumberFormat"] or db.numberFormat
  local sep = tdb[which .. "ThousandsSep"]
  if sep == nil then sep = db.thousandsSep or "." end
  local r = Readable(v)
  if r then
    if fmt == "short" then
      if r >= 1e6 then return ("%.1fm"):format(r / 1e6) end
      if r >= 1e4 then return ("%.0fk"):format(r / 1e3) end
      if r >= 1e3 then return ("%.1fk"):format(r / 1e3) end
      return ("%d"):format(r)
    end
    return Group(r, sep)
  end
  if fmt ~= "short" and sep == "" then return v end -- raw number, no separator
  local fn = (fmt == "short") and AbbreviateNumbers or BreakUpLargeNumbers
  if fn then
    local ok, text = pcall(fn, v)
    if ok and text then return text end
  end
  return v
end

ns.FormatNumber = Short

-- Curves (12.x) let the game map a secret value to a widget value without
-- Lua ever reading it. Every use is guarded; older clients just skip them.
local function MakeCurve(points, color)
  if not C_CurveUtil then return nil end
  local create = color and C_CurveUtil.CreateColorCurve or C_CurveUtil.CreateCurve
  if not create then return nil end
  local ok, curve = pcall(create)
  if not ok or not curve then return nil end
  if Enum.LuaCurveType and curve.SetType then pcall(curve.SetType, curve, Enum.LuaCurveType.Step) end
  for _, pt in ipairs(points) do pcall(curve.AddPoint, curve, pt[1], pt[2]) end
  return curve
end

-- Health fraction -> text alpha: hide the missing-health text at full health.
local fullHealthAlpha = MakeCurve({ { 0, 1 }, { 0.995, 0 } })
-- Threat status (0-3) -> border color: 0-1 none, 2-3 red.
local threatColors = CreateColor and MakeCurve({
  { 0, CreateColor(1, 0, 0, 0) }, { 2, CreateColor(1, 0.1, 0.1, 1) },
}, true)

---------------------------------------------------------------------------
-- Per-frame settings. Frame kinds: "party", "player", "target", "tot".
-- Resolved into btn.cfg (one reused table, no garbage) on every full update.
---------------------------------------------------------------------------
-- Every frame kind has its own health / mana text settings. Party frames use
-- the plain keys; player, target and target of target use "<kind>_<key>".
-- TDB(btn) is a view of the settings for that frame (own value, else the
-- plain one as a fallback for keys that were never copied).
local HEALTH_TEXT_KEYS = { healthTextMode = 1, healthTextPos = 1, healthTextX = 1, healthTextY = 1,
  healthTextSize = 1, showMaxHealth = 1, maxHealthPos = 1, maxHealthSize = 1, textOutside = 1,
  healthTextOutline = 1, textBackdrop = 1, colorDeficitText = 1, colorHealthText = 1, colorMaxHealthText = 1,
  healthNumberFormat = 1, healthThousandsSep = 1 }
local MANA_TEXT_KEYS = { powerText = 1, powerTextPos = 1, powerTextX = 1, powerTextY = 1,
  powerTextSize = 1, powerTextBackdrop = 1, colorPowerText = 1, manaNumberFormat = 1, manaThousandsSep = 1 }
-- Name line, level and class settings (each frame its own; unset = party's).
local NAME_KEYS = { namePos = 1, nameX = 1, nameY = 1, nameSize = 1, levelSize = 1, showLevel = 1,
  nameShadow = 1, nameOutline = 1, levelShadow = 1, textShadowAlpha = 1, textShadowSpread = 1, showClassIcon = 1,
  roleIconSize = 1, roleStripe = 1, showDpsIcon = 1, levelBadge = 1, levelBadgeSize = 1,
  levelBadgeX = 1, levelBadgeY = 1, levelBadgeStyle = 1, portraitGoldRing = 1, portraitRingThickness = 1, levelBadgeGridPos = 1, classBadgeGridPos = 1, classBadge = 1, classBadgeSize = 1, classBadgeX = 1, classBadgeY = 1,
  raidIcon = 1, raidIconPos = 1, raidIconGridPos = 1, raidIconSize = 1, raidIconX = 1, raidIconY = 1,
  missingWhere = 1, missingPos = 1, missingX = 1, missingY = 1, missingSize = 1, showName = 1,
  showTankIcon = 1, showHealerIcon = 1, roleIconFree = 1, roleIconPos = 1, roleIconX = 1, roleIconY = 1 }
-- Damage / heal numbers and dodge / parry text (each frame its own).
local COMBAT_KEYS = { combatTextHeals = 1, combatTextDamage = 1, combatTextSize = 1, combatTextPos = 1,
  combatTextX = 1, combatTextY = 1, colorCombatHeal = 1, colorCombatDamage = 1, combatTextSpread = 1,
  combatTextDuration = 1, combatTextRise = 1, combatTextAvoid = 1, avoidTextPos = 1, avoidTextX = 1,
  avoidTextY = 1, avoidTextSize = 1, avoidTextRise = 1, colorAvoidText = 1 }
ns.COMBAT_KEYS = COMBAT_KEYS
ns.HEALTH_TEXT_KEYS, ns.MANA_TEXT_KEYS, ns.NAME_KEYS = HEALTH_TEXT_KEYS, MANA_TEXT_KEYS, NAME_KEYS
local OWN_KINDS = { player = "player_", target = "target_", tot = "tot_", pet = "pet_" }
ns.OWN_KINDS = OWN_KINDS
local views = {}
local function TDB(btn)
  local pre = OWN_KINDS[btn.kind or (btn.isPlayer and "player") or (btn.isPet and "pet") or ""]
  if not pre then return ns.db end
  local v = views[pre]
  if not v then
    v = setmetatable({}, { __index = function(_, k)
      local db = ns.db
      if HEALTH_TEXT_KEYS[k] or MANA_TEXT_KEYS[k] or NAME_KEYS[k] or COMBAT_KEYS[k] then
        local own = db[pre .. k]
        if own ~= nil then return own end
      end
      return db[k]
    end, __newindex = function(_, k, val) ns.db[k] = val end })
    views[pre] = v
  end
  return v
end
ns.TDB = TDB

local function CopyValue(v)
  if type(v) == "table" then return { r = v.r, g = v.g, b = v.b } end
  return v
end
ns.CopySettingValue = CopyValue

-- Saved settings from before per-frame text: give every frame its own copy
-- so nothing changes on screen. Runs once; later logins only fill new keys.
function ns.MigrateTextSettings(db)
  -- Name settings per frame: player and target keep their bigger sizes.
  if not db.namePerFrame then
    for _, pre in ipairs({ "player_", "target_" }) do
      if db[pre .. "nameSize"] == nil then db[pre .. "nameSize"] = db.playerNameSize or 12 end
      if db[pre .. "levelSize"] == nil then db[pre .. "levelSize"] = db.playerLevelSize or 12 end
    end
    db.namePerFrame = true
  end
  if not db.textPerFrame then
    for _, kind in ipairs({ "player", "target" }) do
      local pre = kind .. "_"
      if not db[pre .. "OwnHealth"] then for k in pairs(HEALTH_TEXT_KEYS) do db[pre .. k] = nil end end
      if not db[pre .. "OwnMana"] then for k in pairs(MANA_TEXT_KEYS) do db[pre .. k] = nil end end
      db[pre .. "OwnHealth"], db[pre .. "OwnMana"] = nil, nil
      -- Big frames used to get +3 health text and +2 total health size.
      db[pre .. "healthTextSize"] = (db[pre .. "healthTextSize"] or db.healthTextSize or 12) + 3
      db[pre .. "maxHealthSize"] = (db[pre .. "maxHealthSize"] or db.maxHealthSize or 9) + 2
    end
    -- Target of target: its old text spot, percent text, no total health.
    db.tot_healthTextPos = db.totTextPos or "RIGHT"
    db.tot_healthTextX, db.tot_healthTextY = db.totTextX or 0, db.totTextY or 0
    db.tot_healthTextSize = db.totTextSize or 11
    db.tot_healthTextMode = "percent"
    db.tot_showMaxHealth = false
    db.tot_powerText = "none"
    db.textPerFrame = true
  end
  if db.textOutside == "player" then db.textOutside = "none" end -- party frames: inside
  -- Number format and separator used to be one global setting.
  for _, w in ipairs({ "health", "mana" }) do
    if db[w .. "NumberFormat"] == nil then db[w .. "NumberFormat"] = db.numberFormat or "full" end
    if db[w .. "ThousandsSep"] == nil then db[w .. "ThousandsSep"] = db.thousandsSep or "." end
  end
  for kind, pre in pairs(OWN_KINDS) do
    -- Name keys too: each frame keeps its own value from now on, so changing
    -- one frame (e.g. party role icons) never changes another.
    for _, keys in ipairs({ HEALTH_TEXT_KEYS, MANA_TEXT_KEYS, NAME_KEYS, COMBAT_KEYS }) do
      for k in pairs(keys) do
        if db[pre .. k] == nil then db[pre .. k] = CopyValue(db[k]) end
      end
    end
    -- "Player frame only" meant: outside on the player frame, inside elsewhere.
    if db[pre .. "textOutside"] == "player" then
      db[pre .. "textOutside"] = kind == "player" and "all" or "none"
    end
  end
end

local function ComputeCfg(btn)
  local db = ns.db
  local c = btn.cfg or {}
  btn.cfg = c
  local k = btn.kind or (btn.isPlayer and "player" or "party")
  c.kind = k
  c.dx, c.dy, c.bx, c.by = 0, 0, 0, 0
  c.debuffSize, c.buffSize = nil, nil
  local tdb = TDB(btn)
  c.textPos, c.textX, c.textY = tdb.healthTextPos, tdb.healthTextX, tdb.healthTextY
  c.textSize = nil
  if k == "player" then
    c.height, c.powerHeight, c.portrait = db.playerHeight, db.playerPowerHeight, db.playerPortrait
    c.power = db.playerPower and "all" or "none"
    c.debuffPos, c.buffPos = db.playerDebuffPos, db.playerBuffPos
    c.dx, c.dy, c.bx, c.by = db.playerDebuffX, db.playerDebuffY, db.playerBuffX, db.playerBuffY
    c.big, c.bordered = true, db.playerBorder ~= "none"
    c.maxDebuffs = db.playerShowDebuffs and db.maxDebuffs or 0
    c.maxBuffs = db.playerShowBuffs and db.maxBuffs or 0
  elseif k == "target" then
    c.height, c.powerHeight, c.portrait = db.targetHeight, db.targetPowerHeight, db.targetPortrait
    c.power = db.targetPower and "all" or "none"
    c.debuffPos, c.buffPos = db.targetDebuffPos, db.targetBuffPos
    c.dx, c.dy, c.bx, c.by = db.targetDebuffX, db.targetDebuffY, db.targetBuffX, db.targetBuffY
    c.big, c.bordered = true, db.targetEliteBorder or db.targetBorder ~= "none"
    c.maxDebuffs = db.targetShowDebuffs and db.targetMaxDebuffs or 0
    c.maxBuffs = db.targetShowBuffs and db.targetMaxBuffs or 0
  elseif k == "tot" then
    c.height, c.powerHeight, c.portrait = db.totHeight, db.totPowerHeight or 4, "none"
    c.power = db.totPower and "all" or "none"
    c.debuffPos, c.buffPos = db.totDebuffPos, db.totBuffPos
    c.dx, c.dy, c.bx, c.by = db.totDebuffX, db.totDebuffY, db.totBuffX, db.totBuffY
    c.big, c.bordered = false, db.totBorder ~= "none"
    c.maxDebuffs = db.totShowDebuffs and db.totMaxDebuffs or 0
    c.maxBuffs = db.totShowBuffs and db.totMaxBuffs or 0
  else
    c.height, c.powerHeight, c.portrait = db.height, db.powerHeight, db.partyPortrait
    c.power = db.partyPower
    c.debuffPos, c.buffPos = db.partyDebuffPos, db.partyBuffPos
    c.big, c.bordered = false, false
    c.maxDebuffs = db.partyShowDebuffs and db.maxDebuffs or 0
    c.maxBuffs = db.partyShowBuffs and db.maxBuffs or 0
    c.splitBuffs = db.partySplitBuffs ~= false
    if btn.isRaid then
      -- Raid frames: party look, smaller, fewer icons, no portrait.
      c.height, c.powerHeight, c.portrait = db.raidHeight or 40, db.raidPowerHeight or 3, "none"
      c.power = db.raidPower or "healers"
      c.maxDebuffs = db.raidMaxDebuffs or 2
      c.maxBuffs = db.raidMaxBuffs or 2
      c.splitBuffs = false
    elseif btn.isPet then
      c.height, c.powerHeight, c.portrait = db.petHeight or 22, 0, "none"
      c.power = "none"
      c.maxDebuffs = db.petShowDebuffs ~= false and (db.petMaxDebuffs or 2) or 0
      c.maxBuffs = db.petShowBuffs and (db.petMaxBuffs or 2) or 0
      c.debuffPos, c.buffPos = db.petDebuffPos or "inside", db.petBuffPos or "right"
      c.dx, c.dy, c.bx, c.by = db.petDebuffX or 0, db.petDebuffY or 0, db.petBuffX or 0, db.petBuffY or 0
      c.debuffSize, c.buffSize = db.petIconSize, db.petIconSize
      c.splitBuffs = false
    end
  end
  return c
end
ns.FrameCfg = ComputeCfg

---------------------------------------------------------------------------
-- Updates
---------------------------------------------------------------------------
local function TextColor(fs, key, db)
  local c = (db or ns.db)[key]
  if c then fs:SetTextColor(c.r, c.g, c.b) end
end

local function UpdateName(btn)
  local db, unit = ns.db, btn.unit
  btn.name:SetText(UnitName(unit)) -- secret names are accepted by SetText
  -- Optional class-colored names (party; target and ToT for players only).
  local optKey = (not btn.kind and not btn.isPlayer and "partyNameClassColor")
    or (btn.kind == "target" and "targetNameClassColor") or (btn.kind == "tot" and "totNameClassColor")
  if optKey then
    local c
    if db[optKey] and (optKey == "partyNameClassColor" or Readable(UnitIsPlayer(unit)) == true) then
      local r, g, b = ns.ClassColor(ns.UnitClassToken(unit))
      if r then
        -- Lighter class colors stand out more against the health bar.
        local k = db.nameColorLighten or 0.3
        c = { r = r + (1 - r) * k, g = g + (1 - g) * k, b = b + (1 - b) * k }
      end
    end
    if c then btn.name:SetTextColor(c.r, c.g, c.b) else btn.name:SetTextColor(1, 1, 1) end
  end
  if TDB(btn).showLevel then
    local lvl = UnitLevel(unit)
    local r = Readable(lvl)
    if r and r <= 0 then
      btn.level:SetText("??")
    else
      btn.level:SetText(lvl)
    end
    btn.level:Show()
  else
    btn.level:SetText("")
    btn.level:Hide()
  end
end

local function PortraitMode(btn)
  return (btn.cfg or ComputeCfg(btn)).portrait
end

local function SetClassCircle(tex, class)
  local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
  tex:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
  if coords then tex:SetTexCoord(unpack(coords)) return true end
  return false
end

local function UpdateIcons(btn)
  local db, unit = ns.db, btn.unit
  local class = ns.UnitClassToken(unit)
  local wantClass = TDB(btn).showClassIcon and not (btn.isPlayer and db.playerClassIcon == false)
  if wantClass and SetClassCircle(btn.classIcon, class) then
    btn.classIcon:Show()
  else
    btn.classIcon:Hide()
  end
  local mode = PortraitMode(btn)
  if mode == "portrait" then
    btn.portrait.tex:SetTexCoord(0, 1, 0, 1)
    SetPortraitTexture(btn.portrait.tex, unit)
    btn.portrait:Show()
  elseif mode == "class" and SetClassCircle(btn.portrait.tex, class) then
    btn.portrait:Show()
  else
    btn.portrait:Hide()
  end
end

-- Health bar color. Modes: "class", "gradient" (low -> mid -> high by health %),
-- "custom" (one color). In combat the gradient uses a 12.x color curve so the
-- game picks the color from the secret health value.
local gradientCurve, gradientKey

local function GradientCurve()
  local db = ns.db
  local key = table.concat({ db.colorLow.r, db.colorLow.g, db.colorLow.b, db.colorMid.r, db.colorMid.g,
    db.colorMid.b, db.colorHigh.r, db.colorHigh.g, db.colorHigh.b, db.barSoftness or 0 }, ",")
  if key ~= gradientKey then
    gradientKey = key
    gradientCurve = nil
    if C_CurveUtil and C_CurveUtil.CreateColorCurve and CreateColor then
      local ok, curve = pcall(C_CurveUtil.CreateColorCurve)
      if ok and curve then
        if Enum.LuaCurveType and curve.SetType then pcall(curve.SetType, curve, Enum.LuaCurveType.Linear) end
        for _, pt in ipairs({ { 0, db.colorLow }, { 0.5, db.colorMid }, { 1, db.colorHigh } }) do
          local r, g, b = ns.Soften(pt[2].r, pt[2].g, pt[2].b) -- secret path can't soften later
          pcall(curve.AddPoint, curve, pt[1], CreateColor(r, g, b, 1))
        end
        gradientCurve = curve
      end
    end
  end
  return gradientCurve
end

local function Lerp(a, b, t)
  return a.r + (b.r - a.r) * t, a.g + (b.g - a.g) * t, a.b + (b.b - a.b) * t
end

local function UpdateBarColor(btn)
  local unit, db = btn.unit, ns.db
  if Readable(UnitIsConnected(unit)) == false then
    btn.health:SetStatusBarColor(0.35, 0.35, 0.35)
    return
  end
  if (btn.kind == "target" or btn.kind == "tot") and db.targetTapIndicator ~= false
    and Readable(UnitIsTapDenied(unit)) == true then -- tagged by others
    btn.health:SetStatusBarColor(0.5, 0.5, 0.5)
    return
  end
  local mode = db.healthColorMode
  if mode == "custom" then
    local c = db.colorCustom
    btn.health:SetStatusBarColor(c.r, c.g, c.b)
    return
  elseif mode == "gradient" then
    local hp, max = Readable(UnitHealth(unit)), Readable(UnitHealthMax(unit))
    if hp and max and max > 0 then
      local p = hp / max
      if p >= 0.5 then
        btn.health:SetStatusBarColor(Lerp(db.colorMid, db.colorHigh, (p - 0.5) * 2))
      else
        btn.health:SetStatusBarColor(Lerp(db.colorLow, db.colorMid, p * 2))
      end
      return
    end
    local curve = GradientCurve()
    if curve and UnitHealthPercent and pcall(function()
      btn.health:SetStatusBarColor(UnitHealthPercent(unit, true, curve):GetRGB())
    end) then return end
    local c = db.colorHigh -- fallback when the game hides health and has no curves
    btn.health:SetStatusBarColor(c.r, c.g, c.b)
    return
  end
  local r, g, b = ns.ClassColor(ns.UnitClassToken(unit))
  if r then
    btn.health:SetStatusBarColor(r, g, b)
  else
    btn.health:SetStatusBarColor(db.colorHigh.r, db.colorHigh.g, db.colorHigh.b)
  end
end

local function UpdateColor(btn)
  local db = ns.db
  if db.missingArea then
    local c = db.colorMissing
    btn.healthBg:SetColorTexture(c.r, c.g, c.b, 0.95)
  else
    btn.healthBg:SetColorTexture(0.06, 0.06, 0.07, 0.9)
  end
  UpdateBarColor(btn)
end

-- Which role icons a frame shows (per frame settings).
local function RoleWanted(t, role)
  if role == "DAMAGER" then return t.showDpsIcon end
  if role == "TANK" then return t.showTankIcon ~= false end
  if role == "HEALER" then return t.showHealerIcon ~= false end
end
-- Show or hide the role icon. Hidden on the name line it also gives up its
-- room, so the class icon, level and name move left into its place.
local function SetRoleIcon(btn, atlas, show)
  local t = TDB(btn)
  local size = t.roleIconSize or 12
  if atlas and show then
    btn.role:SetAtlas(atlas)
    btn.role:SetSize(size, size)
    btn.role:Show()
  else
    btn.role:Hide()
    if not t.roleIconFree then btn.role:SetSize(0.001, size) end
  end
end
ns.SetRoleIcon, ns.RoleWanted = SetRoleIcon, RoleWanted

local function UpdateRole(btn)
  local db = ns.db
  local role = Readable(UnitGroupRolesAssigned(btn.unit))
  btn.roleName = role
  local atlas = role and ROLE_ATLAS[role]
  SetRoleIcon(btn, atlas, atlas and RoleWanted(TDB(btn), role))
  local c = ROLE_COLORS[role or ""]
  if TDB(btn).roleStripe and c and role ~= "DAMAGER" then
    btn.roleStripe:SetColorTexture(c[1], c[2], c[3], 1)
    btn.roleStripe:Show()
  else
    btn.roleStripe:Hide()
  end
end

local function UpdateThreat(btn)
  local db, unit = ns.db, btn.unit
  -- Separate switches for solo and for groups (aggroBorder = in a group).
  local on = IsInGroup() and db.aggroBorder or (not IsInGroup() and db.aggroSolo)
  if not on or (btn.roleName == "TANK" and not db.aggroOnTanks) then
    btn.aggro:Hide()
    return
  end
  local status = UnitThreatSituation(unit)
  if status == nil then btn.aggro:Hide() return end
  local r = Readable(status)
  if r then
    if r >= 2 then
      btn.aggro:SetBackdropBorderColor(1, 0.1, 0.1, 1)
      btn.aggro:Show()
    else
      btn.aggro:Hide()
    end
    return
  end
  -- Secret threat: let a color curve pick red or transparent.
  if threatColors and threatColors.Evaluate then
    local ok = pcall(function()
      btn.aggro:SetBackdropBorderColor(threatColors:Evaluate(status):GetRGBA())
    end)
    if ok then btn.aggro:Show() return end
  end
  btn.aggro:Hide()
end

local function MissingHealth(unit)
  if UnitHealthMissing then
    local ok, v = pcall(UnitHealthMissing, unit, true)
    if ok and v ~= nil then return v end
  end
  local hp, max = Readable(UnitHealth(unit)), Readable(UnitHealthMax(unit))
  if hp and max then return max - hp end
end

local function HealthPercent(unit)
  if UnitHealthPercent and CurveConstants then
    local ok, p = pcall(UnitHealthPercent, unit, true, CurveConstants.ScaleTo100)
    if ok and p ~= nil then return p end
  end
  local hp, max = Readable(UnitHealth(unit)), Readable(UnitHealthMax(unit))
  if hp and max and max > 0 then return hp / max * 100 end
end

local function UpdateHealth(btn)
  local unit, db = btn.unit, TDB(btn)
  local max = UnitHealthMax(unit)
  -- StatusBar accepts secret numbers in combat, so no math here.
  btn.health:SetMinMaxValues(0, max)
  btn.health:SetValue(UnitHealth(unit))

  if db.showMaxHealth then
    btn.maxHealth:SetText(Short(max, db))
    btn.maxHealth:Show()
  else
    btn.maxHealth:Hide()
  end
  btn.maxHealthBg:SetShown(db.showMaxHealth and db.textBackdrop)

  local status = btn.status
  local empty = false
  btn.statusBox:SetAlpha(1)
  local connected = Readable(UnitIsConnected(unit))
  local dead = Readable(UnitIsDeadOrGhost(unit))
  local mode = btn.textMode or db.healthTextMode

  -- Dead or offline: grey the empty bar instead of a full red "missing" area.
  local gone = connected == false or dead == true
  if gone then
    btn.healthBg:SetColorTexture(0.12, 0.12, 0.13, 0.95)
  elseif db.missingArea then
    local c = db.colorMissing
    btn.healthBg:SetColorTexture(c.r, c.g, c.b, 0.95)
  else
    btn.healthBg:SetColorTexture(0.06, 0.06, 0.07, 0.9)
  end

  if connected == false then
    status:SetTextColor(0.7, 0.7, 0.7)
    status:SetText("Offline")
  elseif dead == true then
    status:SetTextColor(0.7, 0.7, 0.7)
    local label = "Dead"
    if db.ghostMarker ~= false then
      -- Released: they're a ghost now (a res still works, they accept it at
      -- their corpse). A soulstone means they can come back by themselves.
      if UnitIsGhost and Readable(UnitIsGhost(unit)) == true then
        label = "Released"
        status:SetTextColor(0.6, 0.8, 1)
      elseif C_UnitAuras and C_UnitAuras.GetAuraDataBySpellName then
        local ok, a = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, "Soulstone Resurrection", "HELPFUL")
        if ok and a then
          label = "Soulstone"
          status:SetTextColor(0.75, 0.5, 1)
        end
      end
    end
    status:SetText(label)
  elseif mode == "deficit" then
    TextColor(status, "colorDeficitText", db)
    local miss = MissingHealth(unit)
    local r = Readable(miss)
    if miss == nil or (r and r <= 0) then
      empty = true; status:SetText("")
    else
      status:SetFormattedText("-%s", Short(miss, db))
      if not r and fullHealthAlpha and UnitHealthPercent then
        -- In combat we can't test "is full", so the game sets the alpha.
        pcall(function() btn.statusBox:SetAlpha(UnitHealthPercent(unit, true, fullHealthAlpha)) end)
      end
    end
  elseif mode == "percent" then
    TextColor(status, "colorHealthText", db)
    local pct = HealthPercent(unit)
    if pct ~= nil then status:SetFormattedText("%.0f%%", pct) else empty = true; status:SetText("") end
  elseif mode == "current" then
    TextColor(status, "colorHealthText", db)
    status:SetText(Short(UnitHealth(unit), db))
  else
    empty = true; status:SetText("")
  end
  btn.statusBg:SetShown(db.textBackdrop and not empty)
end

-- Power (mana etc.). Party: "none", "healers" or "all". Player: on/off.
local function PowerWanted(btn)
  local mode = (btn.cfg or ComputeCfg(btn)).power
  if mode == "all" then return true end
  if mode == "healers" then return btn.roleName == "HEALER" end
  return false
end

-- Smooth mana: the player bar glides to each new value instead of jumping.
-- Only when the value is readable; secret values go straight to the widget.
local function SmoothTick(p, dt)
  local d = p.smoothTarget - p.smoothShown
  if math.abs(d) < 0.5 then
    p.smoothShown = p.smoothTarget
    p:SetScript("OnUpdate", nil)
  else
    p.smoothShown = p.smoothShown + d * math.min(1, dt * 12)
  end
  p:SetValue(p.smoothShown)
end
local function SetPowerValue(btn, p, cur)
  local rc = ns.db.smoothMana and btn.kind == "player" and Readable(cur)
  if not rc then
    p:SetScript("OnUpdate", nil)
    p.smoothShown = nil
    p:SetValue(cur) -- secret-safe: straight to the widget
    return
  end
  p.smoothTarget = rc
  if not p.smoothShown then
    p.smoothShown = rc
    p:SetValue(rc)
    return
  end
  p:SetScript("OnUpdate", SmoothTick)
end

local function UpdatePower(btn)
  local p, unit, db = btn.power, btn.unit, TDB(btn)
  local want = PowerWanted(btn)
  if want ~= btn.powerShown then
    btn.powerShown = want
    ns.LayoutBars(btn)
  end
  if not want then p:Hide() return end
  local ptype, ptoken = UnitPowerType(unit)
  local max, cur = UnitPowerMax(unit, ptype), UnitPower(unit, ptype)
  p:SetMinMaxValues(0, max)
  SetPowerValue(btn, p, cur)
  local c = Readable(ptoken) and PowerBarColor and PowerBarColor[ptoken]
  if c then p:SetStatusBarColor(c.r, c.g, c.b) else p:SetStatusBarColor(0, 0.55, 1) end
  p:Show()

  local mode = db.powerText
  local pmax = btn.kind == "player" and db.playerPowerMax or "same"
  local separate = pmax == "separate"
  if separate then
    if mode == "none" then mode = "current" end
    p.maxText:SetText(Short(max, db, "mana"))
  elseif pmax ~= "same" then
    mode = pmax
  end
  p.maxText:SetShown(separate)
  p.maxBg:SetShown(separate and db.powerTextBackdrop and true or false)
  if mode == "currentmax" or mode == "currentmaxpct" then
    local txt = Short(cur, db, "mana") .. " / " .. Short(max, db, "mana")
    if mode == "currentmaxpct" then
      local rc, rm = Readable(cur), Readable(max)
      if rc and rm and rm > 0 then
        txt = ("%s (%.0f%%)"):format(txt, rc / rm * 100)
      elseif UnitPowerPercent and CurveConstants then
        local ok, v = pcall(UnitPowerPercent, unit, ptype, true, CurveConstants.ScaleTo100)
        if ok and v ~= nil then
          local ok2 = pcall(p.text.SetFormattedText, p.text, "%s (%.0f%%)", txt, v)
          if ok2 then txt = nil end
        end
      end
    end
    if txt then p.text:SetText(txt) end
  elseif mode == "percent" then
    local pct
    if UnitPowerPercent and CurveConstants then
      local ok, v = pcall(UnitPowerPercent, unit, ptype, true, CurveConstants.ScaleTo100)
      if ok then pct = v end
    end
    if pct == nil then
      local rc, rm = Readable(cur), Readable(max)
      if rc and rm and rm > 0 then pct = rc / rm * 100 end
    end
    if pct ~= nil then p.text:SetFormattedText("%.0f%%", pct) else p.text:SetText("") end
  elseif mode == "current" then
    p.text:SetText(Short(cur, db, "mana"))
  else
    p.text:SetText("")
  end
  p.textBg:SetShown(db.powerTextBackdrop and mode ~= "none")
end

local function UpdateRange(btn)
  local unit = btn.unit
  if not unit then return end
  -- Range only means something for group members, not your target.
  if unit == "player" or btn.kind then btn.content:SetAlpha(1) return end
  local inRange, checked = UnitInRange(unit)
  local out = ns.db.rangeAlpha
  if IsSecret(inRange) or IsSecret(checked) then
    -- 12.x: let the widget choose alpha from a secret boolean.
    if btn.content.SetAlphaFromBoolean then
      btn.content:SetAlphaFromBoolean(inRange, 1, out)
    else
      btn.content:SetAlpha(1)
    end
  elseif checked and not inRange then
    btn.content:SetAlpha(out)
  else
    btn.content:SetAlpha(1)
  end
end

-- PvP: faction flag (or free-for-all) left of the portrait, plus the time
-- left before the flag drops on the player frame.
local PVP_TEX = { Alliance = "Interface\\TargetingFrame\\UI-PVP-Alliance",
  Horde = "Interface\\TargetingFrame\\UI-PVP-Horde", FFA = "Interface\\TargetingFrame\\UI-PVP-FFA" }
local pvpTicker
local function PvPTimerText(btn)
  local t = btn.pvpTimer
  local running = IsPVPTimerRunning and Readable(IsPVPTimerRunning())
  local ms = running and GetPVPTimer and Readable(GetPVPTimer())
  if ms and ms > 0 and btn.pvp:IsShown() then
    local sec = math.floor(ms / 1000)
    t:SetFormattedText("%d:%02d", math.floor(sec / 60), sec % 60)
    t:Show()
    return true
  end
  t:Hide()
  return false
end
-- Raid target marker (skull, cross, star...): next to the health number by
-- default, or anywhere on the frame.
function ns.UpdateRaidIcon(btn)
  local db = TDB(btn)
  local ic = btn.raidIcon
  local idx = btn.unit and db.raidIcon ~= false and GetRaidTargetIndex and Readable(GetRaidTargetIndex(btn.unit))
  if not idx then if ic then ic:Hide() end return end
  if not ic then
    local holder = CreateFrame("Frame", nil, btn.overlay or btn)
    holder:SetFrameLevel((btn.overlay or btn):GetFrameLevel() + 6)
    ic = holder:CreateTexture(nil, "OVERLAY")
    ic:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    btn.raidIcon = ic
  end
  if SetRaidTargetIconTexture then SetRaidTargetIconTexture(ic, idx) end
  local size = db.raidIconSize or 16
  ic:SetSize(size, size)
  ic:ClearAllPoints()
  local pos, x, y = db.raidIconPos or "afterhealth", db.raidIconX or 0, db.raidIconY or 0
  if pos == "grid" or not btn.status then
    local p = db.raidIconGridPos or "TOP"
    local ix = p:find("LEFT") and 2 or p:find("RIGHT") and -2 or 0
    local iy = p:find("TOP") and -2 or p:find("BOTTOM") and 2 or 0
    ic:SetPoint(p, btn.health, p, ix + x, iy + y)
  elseif pos == "beforehealth" then
    ic:SetPoint("RIGHT", btn.status, "LEFT", -3 + x, y)
  else
    ic:SetPoint("LEFT", btn.status, "RIGHT", 3 + x, y)
  end
  ic:Show()
end

function ns.UpdatePvP(btn)
  if not btn.pvp then return end
  local db, unit = ns.db, btn.unit
  local isPlayerFrame = btn.kind == "player"
  local on = (isPlayerFrame and db.playerPvP) or (not btn.kind and db.partyPvP)
  local tex
  if on and unit and UnitExists(unit) then
    if Readable(UnitIsPVPFreeForAll(unit)) then
      tex = PVP_TEX.FFA
    elseif Readable(UnitIsPVP(unit)) then
      tex = PVP_TEX[Readable(UnitFactionGroup(unit)) or ""]
    end
  end
  if not tex then
    btn.pvp:Hide()
    btn.pvpTimer:Hide()
    return
  end
  local size = db.pvpIconSize or 24
  btn.pvp:SetTexture(tex)
  btn.pvp:SetTexCoord(0, 0.609375, 0, 0.609375)
  -- Follow "Softer bar colors": a bit less saturated and less bright.
  local soft = ns.db.barSoftness or 0
  if btn.pvp.SetDesaturation then btn.pvp:SetDesaturation(soft * 0.6) end
  local v = 1 - soft * 0.25
  btn.pvp:SetVertexColor(v, v, v)
  btn.pvp:SetSize(size, size)
  btn.pvp:ClearAllPoints()
  btn.pvpTimer:ClearAllPoints()
  local x, y = db.pvpX or 0, db.pvpY or 0
  local hasPortrait = btn.portrait:IsShown() and not btn.portraitRight
  if (db.pvpPos or "portrait") == "left" then
    -- Outside, left of the portrait (or frame); timer further left.
    btn.pvp:SetPoint("RIGHT", hasPortrait and btn.portrait or btn, "LEFT", -1 + x, y)
    btn.pvpTimer:SetPoint("RIGHT", btn.pvp, "LEFT", -1, 0)
  elseif hasPortrait then
    -- Badge on the portrait's upper left, like Blizzard; timer under the portrait.
    btn.pvp:SetPoint("CENTER", btn.portrait, "TOPLEFT", size * 0.2 + x, -size * 0.2 + y)
    btn.pvpTimer:SetPoint("TOP", btn.portrait, "BOTTOM", 0, -1)
  else
    btn.pvp:SetPoint("TOPLEFT", btn, "TOPLEFT", 2 + x, -2 + y)
    btn.pvpTimer:SetPoint("LEFT", btn.pvp, "RIGHT", 1, 0)
  end
  btn.pvp:Show()
  btn.pvpTimer:SetFont(STANDARD_TEXT_FONT, db.pvpTimerSize or 10, "OUTLINE")
  if isPlayerFrame and db.playerPvPTimer and PvPTimerText(btn) then
    pvpTicker = pvpTicker or C_Timer.NewTicker(1, function()
      local plate = ns.playerPlate
      if not (plate and plate.pvp and PvPTimerText(plate)) then
        pvpTicker:Cancel()
        pvpTicker = nil
      end
    end)
  else
    btn.pvpTimer:Hide()
  end
end

local function UpdateAll(btn)
  if not btn.unit or not UnitExists(btn.unit) then return end
  ComputeCfg(btn)
  if btn.PreUpdate then btn:PreUpdate() end
  UpdateName(btn)
  UpdateIcons(btn)
  UpdateColor(btn)
  UpdateRole(btn)
  UpdateThreat(btn)
  UpdatePower(btn)
  if ns.UpdateLowMana then ns.SafeCall("low mana", ns.UpdateLowMana, btn) end
  UpdateHealth(btn)
  UpdateRange(btn)
  ns.UpdateAuras(btn)
  ns.UpdatePvP(btn)
  ns.SafeCall("raid icon", ns.UpdateRaidIcon, btn)
  if btn.PostUpdate then btn:PostUpdate() end
  ns.UpdatePrediction(btn) -- after PostUpdate: needs btn.hostile
end

---------------------------------------------------------------------------
-- Events (on a plain child frame, keeping logic off the secure button)
---------------------------------------------------------------------------
local UNIT_EVENTS = {
  "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_AURA", "UNIT_CONNECTION",
  "UNIT_NAME_UPDATE", "UNIT_FLAGS", "UNIT_IN_RANGE_UPDATE",
  "UNIT_THREAT_SITUATION_UPDATE", "UNIT_LEVEL", "UNIT_PORTRAIT_UPDATE",
  "UNIT_POWER_FREQUENT", "UNIT_MAXPOWER", "UNIT_DISPLAYPOWER",
  "UNIT_FACTION", "PLAYER_FLAGS_CHANGED",
  "UNIT_COMBAT", "UNIT_HEAL_PREDICTION", "UNIT_ABSORB_AMOUNT_CHANGED",
}

local function OnUnitEvent(self, event, _, a1, a2, a3)
  local btn = self.btn
  if not btn.unit then return end
  if event == "UNIT_COMBAT" then
    ns.SafeCall("combat text", ns.CombatText, btn, a1, a2, a3)
  elseif event == "UNIT_HEAL_PREDICTION" or event == "UNIT_ABSORB_AMOUNT_CHANGED" then
    ns.UpdatePrediction(btn)
  elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" then
    UpdateHealth(btn)
    ns.UpdatePrediction(btn)
    if (btn.kind == "target" or btn.kind == "tot") and ns.UpdateTap then ns.UpdateTap(btn) end
    if ns.db.healthColorMode == "gradient" then UpdateBarColor(btn) end
  elseif event == "UNIT_AURA" then
    ns.UpdateAuras(btn)
  elseif event == "UNIT_IN_RANGE_UPDATE" then
    UpdateRange(btn)
  elseif event == "UNIT_POWER_FREQUENT" or event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" or event == "UNIT_DISPLAYPOWER" then
    UpdatePower(btn)
    if ns.UpdateLowMana then ns.SafeCall("low mana", ns.UpdateLowMana, btn) end
  elseif event == "UNIT_THREAT_SITUATION_UPDATE" then
    UpdateThreat(btn)
  elseif event == "UNIT_LEVEL" then
    UpdateName(btn)
  elseif event == "UNIT_FACTION" or event == "PLAYER_FLAGS_CHANGED" then
    ns.UpdatePvP(btn)
  else
    UpdateAll(btn)
  end
end

local function SetButtonUnit(btn, unit)
  local ev = btn.events
  ev:UnregisterAllEvents()
  btn.unit = unit
  if unit then
    for _, e in ipairs(UNIT_EVENTS) do pcall(ev.RegisterUnitEvent, ev, e, unit) end
    UpdateAll(btn)
  end
end

---------------------------------------------------------------------------
-- Icon sizing/placement from settings (non-secure, safe in combat)
---------------------------------------------------------------------------
ns.MAX_DEBUFFS, ns.MAX_BUFFS = 6, 16

-- timerSize 0 hides the countdown numbers.
local function CountdownText(cd)
  if cd.GetCountdownFontString then
    local ok, fs = pcall(cd.GetCountdownFontString, cd)
    if ok and fs then return fs end
  end
  for _, r in ipairs({ cd:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" then return r end
  end
end

local function SizeIcon(icon, size, timerSize)
  icon:SetSize(size, size)
  timerSize = timerSize or 0
  icon.cd:SetHideCountdownNumbers(timerSize == 0)
  if timerSize > 0 then
    local fs = CountdownText(icon.cd)
    if fs then fs:SetFont(STANDARD_TEXT_FONT, timerSize, "OUTLINE") end
  end
end

-- Rounded background plate that hugs a font string (works outside the frame
-- too). Built from 4 quarter-disc corners plus 3 solid bands, all anchored to
-- the text so it follows the text's size without Lua reading it.
local DISC = "Interface\\AddOns\\LumenFrames\\Media\\Disc"
local Plate = {}
Plate.__index = Plate

function ns.RoundedPlate(parent, fs, padX, padY)
  local p = setmetatable({ fs = fs, padX = padX, padY = padY, parts = {} }, Plate)
  local function T(tex) local t = parent:CreateTexture(nil, "BACKGROUND"); if tex then t:SetTexture(tex) end; p.parts[#p.parts + 1] = t; return t end
  p.tl, p.tr, p.bl, p.br = T(DISC), T(DISC), T(DISC), T(DISC)
  p.tl:SetTexCoord(0, 0.5, 0, 0.5); p.tr:SetTexCoord(0.5, 1, 0, 0.5)
  p.bl:SetTexCoord(0, 0.5, 0.5, 1); p.br:SetTexCoord(0.5, 1, 0.5, 1)
  p.mid, p.top, p.bot = T(), T(), T()
  p:SetRadius(4)
  p:Hide()
  return p
end

function Plate:SetRadius(r)
  local fs, x, y = self.fs, self.padX, self.padY
  r = math.max(r, 0)
  self.r = r
  for _, t in ipairs(self.parts) do t:ClearAllPoints() end
  local c = math.max(r, 0.001)
  for _, t in ipairs({ self.tl, self.tr, self.bl, self.br }) do t:SetSize(c, c) end
  self.tl:SetPoint("TOPLEFT", fs, "TOPLEFT", -x, y)
  self.tr:SetPoint("TOPRIGHT", fs, "TOPRIGHT", x, y)
  self.bl:SetPoint("BOTTOMLEFT", fs, "BOTTOMLEFT", -x, -y)
  self.br:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", x, -y)
  self.mid:SetPoint("TOPLEFT", fs, "TOPLEFT", -x, y - r)
  self.mid:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", x, -y + r)
  self.top:SetPoint("TOPLEFT", fs, "TOPLEFT", -x + r, y)
  self.top:SetPoint("BOTTOMRIGHT", fs, "TOPRIGHT", x - r, y - r)
  self.bot:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", -x + r, -y + r)
  self.bot:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", x - r, -y)
  self:SetShown(self.shown)
end

function Plate:SetColorTexture(r, g, b, a)
  for _, t in ipairs({ self.mid, self.top, self.bot }) do t:SetColorTexture(r, g, b, a) end
  for _, t in ipairs({ self.tl, self.tr, self.bl, self.br }) do t:SetVertexColor(r, g, b, a) end
end

function Plate:SetShown(show)
  self.shown = show and true or false
  local corners = self.shown and self.r > 0
  for _, t in ipairs({ self.tl, self.tr, self.bl, self.br }) do t:SetShown(corners) end
  for _, t in ipairs({ self.top, self.bot }) do t:SetShown(self.shown and self.r > 0) end
  self.mid:SetShown(self.shown)
end
function Plate:Show() self:SetShown(true) end
function Plate:Hide() self:SetShown(false) end

-- Rounded corners: four small quarter-circle "cutouts" drawn over each bar's
-- corners in the frame's background color. Works at any bar size.
local CORNER = "Interface\\AddOns\\LumenFrames\\Media\\Corner"
local CORNER_COORDS = {
  TOPLEFT = { 0, 1, 0, 1 }, TOPRIGHT = { 1, 0, 0, 1 },
  BOTTOMLEFT = { 0, 1, 1, 0 }, BOTTOMRIGHT = { 1, 0, 1, 0 },
}

local function AddCorners(bar)
  bar.corners = {}
  for point, tc in pairs(CORNER_COORDS) do
    local t = bar:CreateTexture(nil, "OVERLAY", nil, 7)
    t:SetTexture(CORNER)
    t:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    t:SetVertexColor(0, 0, 0, 1)
    t:SetPoint(point)
    bar.corners[point] = t
  end
end

local function StyleCorners(bar, radius)
  if not bar.corners then return end
  for _, t in pairs(bar.corners) do
    t:SetSize(math.max(radius, 1), math.max(radius, 1))
    t:SetShown(radius > 0)
  end
end

-- Health on top, power underneath with the configured thickness.
-- Roundness of the black background behind the bars. Bars move in a little
-- (d) so their corners stay inside the rounded background.
local function InnerRadius(btn)
  local db = ns.db
  local kind = btn.kind or (btn.isPlayer and "player") or "party"
  local r = (kind == "party") and (db.partyInnerRadius or 0) or (db.innerRadius or 0)
  return r
end

function ns.LayoutBars(btn)
  local db = TDB(btn)
  local c = ComputeCfg(btn)
  local ph, fh = c.powerHeight, c.height
  ph = math.min(ph, fh - 12) -- always leave room for the health bar
  local show = btn.powerShown
  local R = InnerRadius(btn)
  local d = R > 0 and math.max(1, math.ceil(R * 0.3)) or 1
  btn.innerR, btn.innerD = R, d
  if btn.bgRound then
    btn.bgRound:SetRadius(R)
    btn.bgRound:SetShown(R > 0)
    btn.bgSquare:SetShown(R <= 0)
  end
  btn.power:ClearAllPoints()
  btn.power:SetPoint("BOTTOMLEFT", d, d)
  btn.power:SetPoint("BOTTOMRIGHT", -d, d)
  btn.health:ClearAllPoints()
  if btn.healthHolder and btn.healthHolder:IsShown() then
    -- Player health bar detached into its own movable box.
    btn.health:SetParent(btn.healthHolder)
    btn.health:SetPoint("TOPLEFT", 1, -1)
    btn.health:SetPoint("BOTTOMRIGHT", -1, 1)
  else
    btn.health:SetParent(btn.content)
    btn.health:SetPoint("TOPLEFT", btn, "TOPLEFT", d, -d)
    btn.health:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -d, show and (ph + d + 1) or d)
  end
  btn.power:SetHeight(ph)
  -- Mana text above the frame's border, so a text taller than a thin bar
  -- isn't cut off by the gold/ring border at the bottom edge.
  if btn.power.textLayer then
    local top = math.max(btn.health:GetFrameLevel(), btn.power:GetFrameLevel(), (btn.overlay or btn):GetFrameLevel())
    btn.power.textLayer:SetFrameLevel(math.min(top + 8, 9000))
  end
  -- Text taller than the bar: lift it so it never hangs below the bar
  -- (it grows up into the health bar instead).
  local function Lift(size) return math.max(0, math.ceil((size + 2 - ph) / 2)) end
  btn.power.text:SetFont(STANDARD_TEXT_FONT, db.powerTextSize, "OUTLINE")
  do
    local pos = db.powerTextPos or "CENTER"
    local ix = pos:find("LEFT") and 3 or pos:find("RIGHT") and -3 or 0
    btn.power.text:ClearAllPoints()
    btn.power.text:SetPoint(pos, btn.power, pos, ix + (db.powerTextX or 0), (db.powerTextY or 0) + Lift(db.powerTextSize or 9))
  end
  TextColor(btn.power.text, "colorPowerText", db)
  btn.power.textBg:SetColorTexture(0, 0, 0, db.textBackdropAlpha)
  btn.power.textBg:SetRadius(math.min(db.textBackdropRadius, math.floor(db.powerTextSize / 2 + 1)))
  -- Player only: max mana as its own text, placed anywhere on/around the bar.
  local mt = btn.power.maxText
  if mt then
    local size = db.playerMaxManaSize or db.powerTextSize
    mt:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE")
    TextColor(mt, "colorMaxPowerText")
    btn.power.maxBg:SetColorTexture(0, 0, 0, db.textBackdropAlpha)
    btn.power.maxBg:SetRadius(math.min(db.textBackdropRadius, math.floor(size / 2 + 1)))
    local pos = db.playerMaxManaPos or "RIGHT"
    local ix = pos:find("LEFT") and 3 or pos:find("RIGHT") and -3 or 0
    mt:ClearAllPoints()
    mt:SetPoint(pos, btn.power, pos, ix + (db.playerMaxManaX or 0), (db.playerMaxManaY or 0) + Lift(size or 9))
  end
end

-- Lay out a row of icons at a position around (or inside) the frame.
-- after: stack this row next to another row's first icon instead of the frame.
local STACK = {
  below = { "TOPLEFT", "BOTTOMLEFT", 0, -2 }, above = { "BOTTOMLEFT", "TOPLEFT", 0, 2 },
  left = { "TOPRIGHT", "BOTTOMRIGHT", 0, -2 }, right = { "TOPLEFT", "BOTTOMLEFT", 0, -2 },
}
local function PlaceRow(btn, icons, size, timer, max, pos, x, y, freeAnchor, inside, gap, leftEdge, after, ax, ay)
  for i, icon in ipairs(icons) do
    SizeIcon(icon, size, timer)
    icon:ClearAllPoints()
    local prev = icons[i - 1]
    local leftward = (pos == "left") or (pos == "inside" and inside == "right")
    if i > 1 then
      if leftward then icon:SetPoint("RIGHT", prev, "LEFT", -2, 0)
      else icon:SetPoint("LEFT", prev, "RIGHT", 2, 0) end
    elseif after and STACK[pos] then
      local st = STACK[pos]
      -- Cancel the other row's nudge so each row moves on its own.
      icon:SetPoint(st[1], after, st[2], st[3] + x - (ax or 0), st[4] + y - (ay or 0))
    elseif pos == "below" then
      icon:SetPoint("TOPLEFT", leftEdge, "BOTTOMLEFT", x, -gap - (btn.extraBelow or 0) + y)
    elseif pos == "above" then
      icon:SetPoint("BOTTOMLEFT", leftEdge, "TOPLEFT", x, gap + y)
    elseif pos == "right" then
      icon:SetPoint("LEFT", btn, "RIGHT", gap + x, y)
    elseif pos == "left" then
      icon:SetPoint("RIGHT", leftEdge, "LEFT", -gap + x, y)
    elseif pos == "free" then
      icon:SetPoint("TOPLEFT", freeAnchor, "TOPLEFT", x, y)
    elseif inside == "center" then
      icon:SetPoint("CENTER", btn.overlay, "CENTER", -((max - 1) * (size + 2)) / 2 + x, 1 + y)
    else
      icon:SetPoint("RIGHT", btn.overlay, "RIGHT", -3 + x, y)
    end
    if i > max then icon:Hide() end
  end
end

-- Soft shadow that follows the letters: a few black copies of the text
-- just behind it, offset around it (down-right heavier), like a blurred glow.
-- The copies mirror every SetText / show / hide / font change of the text.
local SHADOW_OFFSETS = { { 1, -1 }, { 2, -2 }, { -1, -1 }, { 1, 1 }, { 0, -2 }, { 2, 0 } }
local function MirrorText(fs)
  if fs.lumenShadows then return end
  local list = {}
  fs.lumenShadows = list
  local parent = fs:GetParent()
  local _, sub = fs:GetDrawLayer()
  for i, o in ipairs(SHADOW_OFFSETS) do
    local c = parent:CreateFontString(nil, "OVERLAY", nil, math.max((sub or 0) - 1, -8))
    c.o = o
    c:SetTextColor(0, 0, 0)
    c:SetShadowOffset(0, 0)
    list[i] = c
  end
  local function each(fn, ...) for _, c in ipairs(list) do fn(c, ...) end end
  hooksecurefunc(fs, "SetText", function(_, t) if fs.lumenShadowOn then each(list[1].SetText, t) end end)
  hooksecurefunc(fs, "SetFormattedText", function(_, ...)
    if fs.lumenShadowOn then each(list[1].SetFormattedText, ...) end
  end)
  hooksecurefunc(fs, "SetFont", function(_, ...) each(list[1].SetFont, ...) end)
  hooksecurefunc(fs, "SetShown", function(_, v) each(list[1].SetShown, v and fs.lumenShadowOn) end)
  hooksecurefunc(fs, "Show", function() each(list[1].SetShown, fs.lumenShadowOn) end)
  hooksecurefunc(fs, "Hide", function() each(list[1].Hide) end)
  hooksecurefunc(fs, "SetJustifyH", function(_, j) each(list[1].SetJustifyH, j) end)
  hooksecurefunc(fs, "SetWordWrap", function(_, w) each(list[1].SetWordWrap, w) end)
end

function ns.TextShadow(fs, on, tdb)
  if not on and not fs.lumenShadows then return end
  MirrorText(fs)
  fs.lumenShadowOn = on and true or false
  tdb = tdb or ns.db
  local strength = tdb.textShadowAlpha or 0.6
  local spread = tdb.textShadowSpread or 1
  local font, size, flags = fs:GetFont()
  for i, c in ipairs(fs.lumenShadows) do
    if on then
      -- Names use a font family (Cyrillic etc.); copy that, not just the
      -- Latin file GetFont reports, or the shadow copies don't draw at all.
      local fo = fs.lumenFontObject
      if fo then c:SetFontObject(fo) elseif font then c:SetFont(font, size, flags) end
      -- Same box as the text (the name is stretched between two anchors
      -- and left-aligned), just shifted, so the letters line up exactly.
      local dx, dy = c.o[1] * spread, c.o[2] * spread
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", fs, "TOPLEFT", dx, dy)
      c:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", dx, dy)
      c:SetJustifyH(fs:GetJustifyH())
      c:SetJustifyV(fs:GetJustifyV())
      c:SetWordWrap(fs:CanWordWrap())
      -- The first copies (down-right) are the strongest, the rest a soft halo.
      c:SetAlpha(i <= 2 and strength or strength * 0.5)
      pcall(c.SetText, c, fs:GetText()) -- secret names are fine for SetText
      c:SetShown(fs:IsShown())
    else
      c:Hide()
    end
  end
  -- The font's own thin shadow stays as it was.
  fs:SetShadowColor(0, 0, 0, 1)
  fs:SetShadowOffset(1, -1)
end

-- Name line: [role] [class] [level] Name, placed at one of 9 spots.
-- Left spots grow right; center and right spots build leftwards from the name.
-- Player names can be Cyrillic, Korean or Chinese. A plain SetFont with the
-- game's Latin font draws those as squares, so names use a font family that
-- picks the right font file per alphabet, like Blizzard's own frames do.
local nameFamilies = {}
local ALPHABETS = {
  { "roman", nil },
  { "russian", "Fonts\\FRIZQT___CYR.TTF" },
  { "korean", "Fonts\\2002.TTF" },
  { "simplifiedchinese", "Fonts\\ARKai_T.ttf" },
  { "traditionalchinese", "Fonts\\blei00d.TTF" },
}
function ns.NameFont(fs, size, flags)
  size, flags = math.floor((size or 12) + 0.5), flags or ""
  local key = size .. flags
  local fam = nameFamilies[key]
  if fam == nil and CreateFontFamily then
    local members = {}
    for _, a in ipairs(ALPHABETS) do
      members[#members + 1] = { alphabet = a[1], file = a[2] or STANDARD_TEXT_FONT, height = size, flags = flags }
    end
    local ok, f = pcall(CreateFontFamily, "LumenNameFont" .. size .. flags:gsub("%W", ""), members)
    fam = ok and f or false
    nameFamilies[key] = fam
  end
  if fam then
    fs:SetFontObject(fam)
    fs.lumenFontObject = fam
    -- A font object brings no shadow of its own: keep the thin black one.
    fs:SetShadowColor(0, 0, 0, 1)
    fs:SetShadowOffset(1, -1)
    return
  end
  fs.lumenFontObject = nil
  -- No font families: the Cyrillic Friz font also has all Latin letters.
  if not fs:SetFont("Fonts\\FRIZQT___CYR.TTF", size, flags) then
    fs:SetFont(STANDARD_TEXT_FONT, size, flags)
  end
end

local function LayoutNameLine(btn, healthOutside)
  local o = btn.overlay
  local db = TDB(btn)
  local pos, x, y = db.namePos, db.nameX, db.nameY
  local iy = pos:find("TOP") and -3 or pos:find("BOTTOM") and 3 or 0
  local P = (btn.cfg or ComputeCfg(btn)).big
  ns.NameFont(btn.name, db.nameSize, db.nameOutline ~= false and "OUTLINE" or "")
  btn.name:SetAlpha(db.showName == false and 0 or 1)
  btn.level:SetFont(STANDARD_TEXT_FONT, db.levelSize, "")
  -- Optional soft shadow on the letters of the name and level.
  ns.TextShadow(btn.name, db.nameShadow, db)
  -- Level in its own badge: the name line skips it (kept invisible, since
  -- the badge follows the level text and shown state).
  local badge = ns.LevelBadgeOn(btn)
  ns.TextShadow(btn.level, db.levelShadow and not badge, db)
  btn.level:SetAlpha(badge and 0 or 1)
  ns.PlaceLevelBadge(btn)
  for _, r in ipairs({ btn.role, btn.classIcon, btn.level, btn.name }) do r:ClearAllPoints() end
  if pos:find("LEFT") then
    btn.role:SetPoint(pos, o, pos, 5 + x, iy + y)
    btn.classIcon:SetPoint("LEFT", btn.role, "RIGHT", 2, 0)
    btn.level:SetPoint("LEFT", btn.classIcon, "RIGHT", 2, 0)
    btn.name:SetPoint("LEFT", badge and btn.classIcon or btn.level, "RIGHT", badge and 2 or 3, 0)
    btn.name:SetJustifyH("LEFT")
    -- Stop the name before the total-health number if they share the top line.
    if pos == "TOPLEFT" and TDB(btn).maxHealthPos == "TOPRIGHT" and not healthOutside then
      btn.name:SetPoint("RIGHT", btn.maxHealth, "LEFT", -3, 0)
    else
      btn.name:SetPoint("RIGHT", o, "RIGHT", -3, 0)
    end
  else
    local dx = pos:find("RIGHT") and -5 or 0
    btn.name:SetPoint(pos, o, pos, dx + x, iy + y)
    btn.level:SetPoint("RIGHT", btn.name, "LEFT", -3, 0)
    btn.classIcon:SetPoint("RIGHT", badge and btn.name or btn.level, "LEFT", badge and -3 or -2, 0)
    btn.role:SetPoint("RIGHT", btn.classIcon, "LEFT", -2, 0)
  end
  -- Role icon anywhere on the frame: the rest of the name line closes up.
  if db.roleIconFree then
    if pos:find("LEFT") then
      btn.classIcon:ClearAllPoints()
      btn.classIcon:SetPoint(pos, o, pos, 5 + x, iy + y)
    end
    local rp = db.roleIconPos or "TOPLEFT"
    btn.role:ClearAllPoints()
    btn.role:SetPoint(rp, btn.health or o, rp, db.roleIconX or 0, db.roleIconY or 0)
    btn.role:SetDrawLayer("OVERLAY", 7)
  end
end

-- Place a text at one of 9 spots, inside the frame or just outside it.
-- Outside: top spots go above the frame, bottom spots below, left/right beside.
local OUTSIDE = {
  TOPLEFT = { "BOTTOMLEFT", 0, 1 }, TOP = { "BOTTOM", 0, 1 }, TOPRIGHT = { "BOTTOMRIGHT", 0, 1 },
  LEFT = { "RIGHT", -1, 0 }, RIGHT = { "LEFT", 1, 0 },
  BOTTOMLEFT = { "TOPLEFT", 0, -1 }, BOTTOM = { "TOP", 0, -1 }, BOTTOMRIGHT = { "TOPRIGHT", 0, -1 },
}
local function PlaceText(fs, btn, pos, outside, gap, x, y)
  fs:ClearAllPoints()
  local o = outside and OUTSIDE[pos]
  if o then
    fs:SetPoint(o[1], btn, pos, o[2] * gap + x, o[3] * gap + y)
  else
    local ix = pos:find("LEFT") and 6 or pos:find("RIGHT") and -6 or 0
    local iy = pos:find("TOP") and -3 or pos:find("BOTTOM") and 3 or 0
    fs:SetPoint(pos, btn.overlay, pos, ix + x, iy + y)
  end
end

---------------------------------------------------------------------------
-- Level badge: the level in a small circle on a corner of the whole frame
-- (frame plus portrait), drawn above everything else. The badge mirrors the
-- level text, so every place that sets the level keeps working.
---------------------------------------------------------------------------
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local function BadgeKey(btn)
  if btn.isPlayer then return "player" end
  if btn.kind == "target" then return "target" end
  if btn.kind == "tot" then return "tot" end
  return "other" -- party
end
local function Corner(btn, kind)
  local db, k = ns.db, BadgeKey(btn)
  local c = db[kind .. "BadgeCorner_" .. k]
  if c == nil and k == "tot" then c = db[kind .. "BadgeCorner_other"] end
  return c or "none"
end
local function BadgeOn(btn, kind)
  kind = kind or "level"
  return TDB(btn)[kind .. "Badge"] and Corner(btn, kind) ~= "none"
end
ns.LevelBadgeOn = BadgeOn
ns.ClassBadgeOn = function(btn) return BadgeOn(btn, "class") end

-- Ring style: by default the same look as the frame's own border (the
-- player frame's gold or stone classic border, else a thin ring).
local function BadgeStyle(btn)
  local db = ns.db
  local style = TDB(btn).levelBadgeStyle or "frame"
  if style == "frame" then
    local bs
    if btn.isPlayer then bs = db.playerBorder
    elseif btn.kind == "target" then bs = db.targetBorder
    elseif btn.kind == "tot" then bs = db.totBorder end
    style = (bs == "gold" or bs == "stone") and bs or "thin"
  end
  return style
end

-- The whole frame: bars plus portrait (either side), and past a border.
local function OuterBox(btn)
  local box = btn.badgeBox
  local p = btn.portrait
  local shown = p and p:IsShown()
  local left = (shown and not btn.portraitRight) and p or btn
  local right = (shown and btn.portraitRight) and p or btn
  local tall = btn
  if shown and (p:GetHeight() or 0) > (btn:GetHeight() or 0) then tall = p end
  local gap = (btn.cfg and btn.cfg.bordered) and 6 or 0
  box:ClearAllPoints()
  box:SetPoint("LEFT", left, "LEFT", -gap, 0)
  box:SetPoint("RIGHT", right, "RIGHT", gap, 0)
  box:SetPoint("TOP", tall, "TOP", 0, gap)
  box:SetPoint("BOTTOM", tall, "BOTTOM", 0, -gap)
  return box
end

local function PlaceBadge(btn, kind)
  local b = btn[kind .. "Badge"]
  if not b then return end
  local db, tdb = ns.db, TDB(btn)
  if not BadgeOn(btn, kind) then b:Hide() return end
  local size = tdb[kind .. "BadgeSize"] or 20
  b:SetSize(size, size)
  local c = db.levelBadgeBorderColor or { r = 0.85, g = 0.7, b = 0.3 }
  b.border:SetVertexColor(c.r, c.g, c.b, 1)
  -- Softer than pure black: a dark gray, partly see-through (adjustable).
  local g = db.badgeFillShade or 0.2
  b.fill:SetVertexColor(g, g * 0.95, g * 0.85, db.badgeFillAlpha or 0.7)
  local style = BadgeStyle(btn)
  if style == "gold" or style == "stone" then
    -- The ring art isn't centered in its file: nudge and scale it to fit.
    local sc = db.badgeRingScale or 1.45
    b.ring:SetSize(size * sc, size * sc)
    b.ring:ClearAllPoints()
    b.ring:SetPoint("CENTER", b, "CENTER", db.badgeRingX or 0, db.badgeRingY or 0)
    b.ring:SetDesaturated(style == "stone")
    if style == "stone" then b.ring:SetVertexColor(0.75, 0.75, 0.75) else b.ring:SetVertexColor(1, 1, 1) end
    b.ring:Show()
    b.border:Hide()
  else
    b.ring:Hide()
    b.border:Show()
  end
  -- "No ring": just the number (or class icon), no circle behind it.
  local bare = style == "none"
  b.fill:SetShown(not bare)
  if bare then b.border:Hide() b.ring:Hide() end
  if b.text then
    -- The frame's "Level text size", kept small enough to fit the circle.
    local ts = (kind == "level" and tdb.levelSize) or math.floor(size * 0.5 + 0.5)
    b.text:SetFont(STANDARD_TEXT_FONT, math.max(6, bare and ts or math.min(ts, math.floor(size * 0.8))), "")
    ns.TextShadow(b.text, tdb.levelShadow, tdb)
    -- Digits sit a little off the font's middle line: fine-tune with
    -- the "number in the circle" nudges (General > Level and class circles).
    local nx, ny = db.badgeTextX or 0, db.badgeTextY or 0
    b.text:ClearAllPoints()
    b.text:SetPoint("TOPLEFT", b, "TOPLEFT", -20 + nx, ny)
    b.text:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 20 + nx, ny)
  end
  b:ClearAllPoints()
  local corner, x, y = Corner(btn, kind), tdb[kind .. "BadgeX"] or 0, tdb[kind .. "BadgeY"] or 0
  if corner == "inside" then
    -- Anywhere on the frame: one of the 9 spots, then the nudges.
    local pos = tdb[kind .. "BadgeGridPos"] or "LEFT"
    local ix = pos:find("LEFT") and 2 or pos:find("RIGHT") and -2 or 0
    local iy = pos:find("TOP") and -2 or pos:find("BOTTOM") and 2 or 0
    b:SetPoint(pos, btn.overlay, pos, ix + x, iy + y)
  else
    b:SetPoint("CENTER", OuterBox(btn), corner, x, y)
  end
  b:SetShown(b.source:IsShown())
end
function ns.PlaceLevelBadge(btn) PlaceBadge(btn, "level") PlaceBadge(btn, "class") end

local function NewBadge(btn, source)
  local b = CreateFrame("Frame", nil, btn)
  -- Same strata as the frame (so game windows like the quest log cover
  -- it), but above every other part of the frame.
  b:SetFrameStrata(btn:GetFrameStrata())
  b:SetFrameLevel(math.min(btn:GetFrameLevel() + 40, 9000))
  b:Hide()
  b.source = source
  btn.badgeBox = btn.badgeBox or CreateFrame("Frame", nil, btn)
  local function Circle(layer, sub)
    local t = b:CreateTexture(nil, layer, nil, sub)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    local m = b:CreateMaskTexture()
    m:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    m:SetAllPoints(t)
    t:AddMaskTexture(m)
    return t
  end
  b.border = Circle("BACKGROUND", 0)
  b.border:SetPoint("TOPLEFT", -1, 1)
  b.border:SetPoint("BOTTOMRIGHT", 1, -1)
  b.fill = Circle("BACKGROUND", 1)
  b.fill:SetPoint("TOPLEFT", 1, -1)
  b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
  -- Blizzard's classic round gold ring (minimap buttons), centered.
  b.ring = b:CreateTexture(nil, "OVERLAY", nil, 2)
  b.ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b.ring:SetTexCoord(0, 0.6, 0, 0.6)
  b.ring:SetPoint("CENTER", 0, 0)
  b.ring:Hide()
  return b
end

function ns.SetupLevelBadge(btn)
  local b = NewBadge(btn, btn.level)
  b.text = b:CreateFontString(nil, "OVERLAY")
  b.text:SetFont(STANDARD_TEXT_FONT, ns.FS(10), "")
  -- A box as tall as the circle and wider on both sides, centered on it:
  -- any text ("5", "60", "62+", "??") lands in the exact middle, and the
  -- shadow copies follow the same box and justify.
  b.text:SetPoint("TOPLEFT", b, "TOPLEFT", -20, 0)
  b.text:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 20, 0)
  b.text:SetJustifyH("CENTER")
  b.text:SetJustifyV("MIDDLE")
  b.text:SetWordWrap(false)
  b.text:SetTextColor(1, 0.82, 0.3)
  btn.levelBadge = b
  local lv = btn.level
  -- Secret levels are fine: they go straight to SetText.
  hooksecurefunc(lv, "SetText", function(_, t) pcall(b.text.SetText, b.text, t) end)
  hooksecurefunc(lv, "SetTextColor", function(_, ...) b.text:SetTextColor(...) end)
  hooksecurefunc(lv, "Show", function() if BadgeOn(btn) then PlaceBadge(btn, "level") end end)
  hooksecurefunc(lv, "Hide", function() b:Hide() end)
  hooksecurefunc(lv, "SetShown", function(_, v) if not v then b:Hide() elseif BadgeOn(btn) then PlaceBadge(btn, "level") end end)
end

-- Class badge: the class circle art in the same kind of ring, mirrored from
-- the small class icon (which then takes no room on the name line).
function ns.SetupClassBadge(btn)
  local ci = btn.classIcon
  local b = NewBadge(btn, ci)
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  btn.classBadge = b
  hooksecurefunc(ci, "SetTexCoord", function(_, ...) b.icon:SetTexCoord(...) end)
  local function Sync(v)
    if v and BadgeOn(btn, "class") then PlaceBadge(btn, "class") else b:Hide() end
  end
  hooksecurefunc(ci, "Show", function() Sync(true) end)
  hooksecurefunc(ci, "Hide", function() Sync(false) end)
  hooksecurefunc(ci, "SetShown", function(_, v) Sync(v) end)
end

function ns.RestyleButton(btn)
  if ns.StyleFeedback then ns.StyleFeedback(btn) end
  local db = ns.db
  ns.LayoutBars(btn)
  local r = db.barCornerRadius or 0
  -- With a rounded background, round the bars to match it.
  if (btn.innerR or 0) > 0 then r = math.max(r, btn.innerR - (btn.innerD or 1)) end
  StyleCorners(btn.health, r)
  StyleCorners(btn.power, math.min(r, math.floor((btn.power:GetHeight() or 0) / 2)))
  -- Icon rows. Positions: inside, below, above, left, right, free (player only).
  local c = ComputeCfg(btn)
  local gap = c.bordered and 9 or 3
  local leftEdge = (btn.portrait and btn.portrait:IsShown() and not btn.portraitRight) and btn.portrait or btn
  local dpos, bpos = c.debuffPos, c.buffPos
  if dpos == "free" and not btn.debuffAnchor then dpos = "below" end
  if bpos == "free" and not btn.buffAnchor then bpos = "below" end
  PlaceRow(btn, btn.debuffs, c.debuffSize or db.debuffSize, db.debuffTimerSize, c.maxDebuffs, dpos,
    c.dx, c.dy, btn.debuffAnchor, "center", gap, leftEdge)
  -- If buffs share an outside side with debuffs, stack them after the debuff row.
  local after = (bpos == dpos and bpos ~= "inside" and bpos ~= "free") and btn.debuffs[1] or nil
  PlaceRow(btn, btn.buffs, c.buffSize or db.buffSize, db.buffTimerSize, c.maxBuffs, bpos,
    c.bx, c.by, btn.buffAnchor, "right", gap, leftEdge, after, c.dx, c.dy)
  -- Party: long buffs (Fortitude, Mark of the Wild...) on their own line,
  -- next to the HoT line. Beside the frame both lines are centered together.
  if btn.buffs2 then
    PlaceRow(btn, btn.buffs2, db.buffSize, db.buffTimerSize, c.maxBuffs, bpos,
      c.bx, c.by, btn.buffAnchor, "right", gap, leftEdge)
    local b1, a = btn.buffs[1], btn.buffs2[1]
    if c.splitBuffs then
      a:ClearAllPoints()
      if bpos == "below" then
        a:SetPoint("TOPLEFT", b1, "BOTTOMLEFT", 0, -2)
      elseif bpos == "above" then
        a:SetPoint("BOTTOMLEFT", b1, "TOPLEFT", 0, 2)
      else
        local p, rel, rp, ox, oy = b1:GetPoint(1)
        if p then
          b1:ClearAllPoints()
          b1:SetPoint(p, rel, rp, ox, oy - (db.buffSize + 2) / 2)
        end
        if bpos == "right" then a:SetPoint("BOTTOMLEFT", b1, "TOPLEFT", 0, 2)
        else a:SetPoint("BOTTOMRIGHT", b1, "TOPRIGHT", 0, 2) end
      end
    else
      for _, icon in ipairs(btn.buffs2) do icon:Hide() end
    end
  end
  SizeIcon(btn.missing, db.buffSize)
  if ns.PlaceMissing then ns.PlaceMissing(btn) end
  ns.ApplyAuraMouse(btn)
  local ndb = TDB(btn)
  btn.role:SetSize((btn.role:IsShown() or ndb.roleIconFree) and ndb.roleIconSize or 0.001, ndb.roleIconSize)
  local party = not btn.isPlayer and not btn.kind
  local cs = (ndb.showClassIcon and not (btn.isPlayer and db.playerClassIcon == false)) and (party and (db.partyClassIconSize or ndb.roleIconSize) or ndb.roleIconSize) or 0.001
  -- In its own corner circle the class icon takes no room on the name line.
  local freeSize = cs
  if ns.ClassBadgeOn(btn) then cs = 0.001 end
  local free = party and db.partyClassIconFree and not ns.ClassBadgeOn(btn)
  if free then cs = 0.001 end
  btn.classIcon:SetSize(cs, cs)
  if btn.classFree then
    local f = btn.classFree
    f:SetSize(freeSize, freeSize)
    f:ClearAllPoints()
    local pos = db.partyClassIconPos or "LEFT"
    local ix = pos:find("LEFT") and 4 or pos:find("RIGHT") and -4 or 0
    local iy = pos:find("TOP") and -3 or pos:find("BOTTOM") and 3 or 0
    f:SetPoint(pos, btn.overlay, pos, ix + (db.partyClassIconX or 0), iy + (db.partyClassIconY or 0))
    f:SetShown((free and btn.classIcon:IsShown()) and true or false)
  end
  local h = c.height
  btn.portrait:SetSize(h + 6, h + 6)
  do -- Ring around the round portrait: plain, or a shaded gold band.
    local p, gold = btn.portrait, TDB(btn).portraitGoldRing
    -- Thickness: one value for all frames while linked, else per frame.
    -- Snapped to whole screen pixels so every frame draws it the same.
    local t = (db.portraitRingLinked ~= false) and db.portraitRingThickness or TDB(btn).portraitRingThickness
    t = math.max(1, math.min(t or 2, math.floor((h + 6) / 3)))
    local function Px(v)
      if PixelUtil and PixelUtil.GetNearestPixelSize then
        return PixelUtil.GetNearestPixelSize(v, p:GetEffectiveScale(), v)
      end
      return v
    end
    local rc = db.levelBadgeBorderColor or { r = 0.85, g = 0.7, b = 0.3 }
    local edge = gold and Px(1) or 0 -- thin dark edge outside and inside the gold band
    local band = Px(t)
    p.rim:SetShown(gold and true or false)
    p.inner:SetShown(gold and true or false)
    p.ring:ClearAllPoints()
    p.ring:SetPoint("TOPLEFT", edge, -edge)
    p.ring:SetPoint("BOTTOMRIGHT", -edge, edge)
    p.inner:ClearAllPoints()
    p.inner:SetPoint("TOPLEFT", edge + band, -(edge + band))
    p.inner:SetPoint("BOTTOMRIGHT", -(edge + band), edge + band)
    local inset = edge + band + edge
    p.tex:ClearAllPoints()
    p.tex:SetPoint("TOPLEFT", inset, -inset)
    p.tex:SetPoint("BOTTOMRIGHT", -inset, inset)
    p.ring:SetVertexColor(1, 1, 1, 1)
    local ok = false
    if gold and p.ring.SetGradient and CreateColor then
      -- Metal look: light at the top, deeper gold at the bottom.
      ok = pcall(p.ring.SetGradient, p.ring, "VERTICAL",
        CreateColor(rc.r * 0.55, rc.g * 0.45, rc.b * 0.25, 1),
        CreateColor(math.min(1, rc.r * 1.2), math.min(1, rc.g * 1.2), math.min(1, rc.b * 1.5 + 0.2), 1))
    end
    if not ok then
      if p.ring.SetGradient and CreateColor then
        pcall(p.ring.SetGradient, p.ring, "VERTICAL", CreateColor(rc.r, rc.g, rc.b, 1), CreateColor(rc.r, rc.g, rc.b, 1))
      end
      p.ring:SetVertexColor(rc.r, rc.g, rc.b, 1)
    end
  end

  -- Health text placement, size and readability (player/target may have their own).
  db = TDB(btn)
  local outside = db.textOutside == "all" or (db.textOutside == "player" and btn.isPlayer)
  local gap = 3
  if c.bordered then gap = 10 end
  PlaceText(btn.status, btn, c.textPos, outside, gap, c.textX, c.textY)
  PlaceText(btn.maxHealth, btn, db.maxHealthPos, outside, gap, 0, 0)
  LayoutNameLine(btn, outside)
  local font = GameFontNormal:GetFont()
  local size = c.textSize or db.healthTextSize
  btn.status:SetFont(font, size, db.healthTextOutline and "OUTLINE" or "")
  btn.statusBg:SetColorTexture(0, 0, 0, db.textBackdropAlpha)
  btn.statusBg:SetRadius(math.min(db.textBackdropRadius, math.floor(size / 2 + 2)))
  btn.maxHealth:SetFont(STANDARD_TEXT_FONT, db.maxHealthSize,
    db.healthTextOutline and "OUTLINE" or "")
  TextColor(btn.maxHealth, "colorMaxHealthText", db)
  btn.maxHealthBg:SetColorTexture(0, 0, 0, db.textBackdropAlpha)
  btn.maxHealthBg:SetRadius(math.min(db.textBackdropRadius,
    math.floor(db.maxHealthSize / 2 + 1)))
end

---------------------------------------------------------------------------
-- Button construction (non-secure visuals only; size/clicks are set in the
-- header's restricted initialConfigFunction so they work in combat too)
---------------------------------------------------------------------------
local function SetupButton(btn)
  local db = ns.db
  if not InCombatLockdown() then btn:RegisterForClicks("AnyUp") end
  -- Clique and other click-cast addons pick up frames listed here.
  ClickCastFrames = ClickCastFrames or {}
  ClickCastFrames[btn] = true

  local content = CreateFrame("Frame", nil, btn)
  content:SetAllPoints()
  btn.content = content

  local bg = content:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0, 0, 0, 1)
  btn.bgSquare = bg
  -- Rounded version of the same black background (Frame > roundness).
  btn.bgRound = ns.RoundedPlate(content, content, 0, 0)
  btn.bgRound:SetColorTexture(0, 0, 0, 1)

  local health = CreateFrame("StatusBar", nil, content)
  health:SetPoint("TOPLEFT", 1, -1)
  health:SetPoint("BOTTOMRIGHT", -1, 1)
  health:SetStatusBarTexture(BAR)
  health:GetStatusBarTexture():SetHorizTile(false)
  btn.health = health
  ns.SoftenBar(health)

  local power = CreateFrame("StatusBar", nil, content)
  power:SetPoint("BOTTOMLEFT", 1, 1)
  power:SetPoint("BOTTOMRIGHT", -1, 1)
  power:SetStatusBarTexture(BAR)
  ns.SoftenBar(power)
  local pbg = power:CreateTexture(nil, "BACKGROUND")
  pbg:SetAllPoints()
  pbg:SetColorTexture(0.05, 0.05, 0.08, 1)
  -- Mana text sits in its own layer above the bar so its optional rounded
  -- background plate draws over the bar fill.
  local ptl = CreateFrame("Frame", nil, power)
  ptl:SetAllPoints()
  ptl:SetFrameLevel(power:GetFrameLevel() + 2)
  power.textLayer = ptl
  power.text = ptl:CreateFontString(nil, "OVERLAY")
  power.text:SetFont(STANDARD_TEXT_FONT, ns.FS(9), "OUTLINE")
  power.text:SetPoint("CENTER", 0, 0)
  power.textBg = ns.RoundedPlate(ptl, power.text, 3, 0)
  power.maxText = ptl:CreateFontString(nil, "OVERLAY")
  power.maxText:SetFont(STANDARD_TEXT_FONT, ns.FS(9), "OUTLINE")
  power.maxText:Hide()
  power.maxBg = ns.RoundedPlate(ptl, power.maxText, 3, 0)
  power.maxBg:SetShown(false)
  power:Hide()
  btn.power = power
  AddCorners(health)
  AddCorners(power)

  -- The empty part of the bar is the missing health; color it so it stands out.
  btn.healthBg = health:CreateTexture(nil, "BACKGROUND")
  btn.healthBg:SetAllPoints()

  -- Role stripe on the left edge (tank blue, healer green).
  btn.roleStripe = content:CreateTexture(nil, "OVERLAY")
  btn.roleStripe:SetPoint("TOPLEFT", 1, -1)
  btn.roleStripe:SetPoint("BOTTOMLEFT", 1, 1)
  btn.roleStripe:SetWidth(3)
  btn.roleStripe:Hide()

  -- Aggro: red border outside the dispel border.
  local aggro = CreateFrame("Frame", nil, content, "BackdropTemplate")
  aggro:SetPoint("TOPLEFT", -4, 4)
  aggro:SetPoint("BOTTOMRIGHT", 4, -4)
  ns.RoundBorder(aggro)
  aggro:SetBackdrop({ edgeFile = BAR, edgeSize = 2 })
  aggro:SetFrameLevel(health:GetFrameLevel() + 3)
  aggro:Hide()
  btn.aggro = aggro

  local tint = health:CreateTexture(nil, "OVERLAY")
  tint:SetAllPoints()
  tint:SetTexture(BAR)
  tint:Hide()
  btn.dispelTint = tint

  local glow = CreateFrame("Frame", nil, content, "BackdropTemplate")
  glow:SetPoint("TOPLEFT", -2, 2)
  glow:SetPoint("BOTTOMRIGHT", 2, -2)
  ns.RoundBorder(glow)
  glow:SetBackdrop({ edgeFile = BAR, edgeSize = 2 })
  glow:SetFrameLevel(health:GetFrameLevel() + 3)
  glow:Hide()
  btn.dispelGlow = glow

  local overlay = CreateFrame("Frame", nil, content)
  overlay:SetAllPoints()
  overlay:SetFrameLevel(health:GetFrameLevel() + 2)

  -- Top line: [role] [level] Name ............ max health
  btn.role = overlay:CreateTexture(nil, "OVERLAY")
  btn.role:SetPoint("TOPLEFT", 5, -2)

  -- Small round class icon (optional) between role and level.
  btn.classIcon = overlay:CreateTexture(nil, "OVERLAY")
  btn.classIcon:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
  btn.classIcon:SetPoint("LEFT", btn.role, "RIGHT", 2, 0)
  ns.SetupClassBadge(btn)
  -- Party: the class icon placed freely (3x3 spot plus nudges) instead of
  -- by the name; mirrors the name-line icon, which then takes no room.
  do
    local ci = btn.classIcon
    local free = overlay:CreateTexture(nil, "OVERLAY", nil, 3)
    free:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
    free:Hide()
    btn.classFree = free
    local function On() return not btn.isPlayer and not btn.kind and ns.db.partyClassIconFree end
    hooksecurefunc(ci, "SetTexCoord", function(_, ...) free:SetTexCoord(...) end)
    hooksecurefunc(ci, "Show", function() free:SetShown(On() and true or false) end)
    hooksecurefunc(ci, "Hide", function() free:Hide() end)
    hooksecurefunc(ci, "SetShown", function(_, v) free:SetShown((v and On()) and true or false) end)
  end

  -- Classic round portrait (character or class), outside the frame on the left.
  local portrait = CreateFrame("Frame", nil, content)
  portrait:SetPoint("RIGHT", btn, "LEFT", -3, 0)
  -- Ring layers (white discs, colored in RestyleButton): dark rim, the
  -- ring band, a dark inner edge, then the picture on top.
  local function Disc(sub)
    local d = portrait:CreateTexture(nil, "BACKGROUND", nil, sub)
    d:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    return d
  end
  portrait.rim = Disc(0)
  portrait.rim:SetAllPoints()
  portrait.rim:SetVertexColor(0.08, 0.06, 0.02, 1)
  portrait.rim:Hide()
  local ring = Disc(1)
  ring:SetAllPoints()
  ring:SetVertexColor(0.85, 0.7, 0.3, 1)
  portrait.ring = ring
  portrait.inner = Disc(2)
  portrait.inner:SetVertexColor(0.08, 0.06, 0.02, 1)
  portrait.inner:Hide()
  local ptex = portrait:CreateTexture(nil, "ARTWORK")
  ptex:SetPoint("TOPLEFT", 2, -2)
  ptex:SetPoint("BOTTOMRIGHT", -2, 2)
  local mask = portrait:CreateMaskTexture()
  mask:SetAllPoints(ptex)
  mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  ptex:AddMaskTexture(mask)
  portrait.tex = ptex
  portrait:Hide()
  btn.portrait = portrait

  -- PvP flag (player and party) and, on the player frame, the PvP timer.
  local pvpHolder = CreateFrame("Frame", nil, content)
  pvpHolder:SetAllPoints(btn)
  pvpHolder:SetFrameLevel(overlay:GetFrameLevel() + 6)
  btn.pvp = pvpHolder:CreateTexture(nil, "OVERLAY")
  btn.pvp:Hide()
  btn.pvpTimer = ns.BumpFS(pvpHolder:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"))
  btn.pvpTimer:Hide()

  btn.level = ns.BumpFS(overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  btn.level:SetPoint("LEFT", btn.classIcon, "RIGHT", 2, 0)
  btn.level:SetTextColor(1, 0.82, 0.3)
  ns.SetupLevelBadge(btn)

  btn.maxHealth = ns.BumpFS(overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  btn.maxHealth:SetTextColor(0.75, 0.75, 0.75)
  btn.maxHealth:SetFont(btn.maxHealth:GetFont(), ns.FS(9), "")

  btn.name = overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall") -- no BumpFS: a SetFont here blocks NameFont's font object (outline lost)
  btn.name:SetPoint("LEFT", btn.level, "RIGHT", 3, 0)
  btn.name:SetJustifyH("LEFT")
  btn.name:SetWordWrap(false)

  -- Bottom left: missing health, large and red by default.
  -- Health text sits in its own layer so it can fade at full health, with an
  -- optional dark plate behind it. The plate is anchored to the text, so it
  -- follows the text's size without Lua reading it (works with secret text).
  local box = CreateFrame("Frame", nil, overlay)
  box:SetAllPoints()
  box:SetFrameLevel(overlay:GetFrameLevel() + 1)
  btn.statusBox = box
  btn.status = ns.BumpFS(box:CreateFontString(nil, "OVERLAY", "GameFontNormal"))
  btn.statusBg = ns.RoundedPlate(box, btn.status, 4, 2)

  btn.maxHealthBg = ns.RoundedPlate(overlay, btn.maxHealth, 3, 1)

  -- Icons are created up to the maximum the settings allow; RestyleButton
  -- sizes and places them so settings apply live without a /reload.
  btn.overlay = overlay
  btn.debuffs, btn.buffs = {}, {}
  for i = 1, ns.MAX_DEBUFFS do
    btn.debuffs[i] = ns.CreateAuraIcon(overlay, db.debuffSize)
    btn.debuffs[i].harmful = true
  end
  for i = 1, ns.MAX_BUFFS do btn.buffs[i] = ns.CreateAuraIcon(overlay, db.buffSize) end
  -- Second buff line (party): long buffs like Fortitude, apart from HoTs.
  btn.buffs2 = {}
  for i = 1, ns.MAX_BUFFS do btn.buffs2[i] = ns.CreateAuraIcon(overlay, db.buffSize) end

  -- Missing raid buff reminder (desaturated icon, bottom left).
  btn.missing = ns.CreateAuraIcon(overlay, db.buffSize)
  btn.missing:SetPoint("LEFT", 6, 1)
  btn.missing.tex:SetDesaturated(true)
  btn.missing:SetAlpha(0.8)
  ns.SetupFeedback(btn)
  ns.RestyleButton(btn)

  local hl = overlay:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  hl:SetColorTexture(1, 1, 1, 0.08)

  local ev = CreateFrame("Frame", nil, btn)
  ev.btn = btn
  ev:SetScript("OnEvent", OnUnitEvent)
  -- Range backup poll in case UNIT_IN_RANGE_UPDATE is missed.
  ev.elapsed = 0
  ev:SetScript("OnUpdate", function(self, dt)
    self.elapsed = self.elapsed + dt
    if self.elapsed > 0.25 then
      self.elapsed = 0
      UpdateRange(btn)
    end
  end)
  btn.events = ev

  btn:HookScript("OnAttributeChanged", function(self, name, value)
    if name == "unit" then SetButtonUnit(self, value) end
  end)
  btn:HookScript("OnShow", function(self) SetButtonUnit(self, self:GetAttribute("unit")) end)
  SetButtonUnit(btn, btn:GetAttribute("unit"))
end

ns.SetupButton = SetupButton
ns.UpdateAll = UpdateAll

---------------------------------------------------------------------------
-- Header and layout
---------------------------------------------------------------------------
-- Raid and pet headers (Raid.lua) add themselves here.
ns.extraHeaders = {}
function ns.ForEachFrame(fn)
  if ns.playerPlate and ns.playerPlate.content then fn(ns.playerPlate) end
  for _, f in ipairs(ns.extraFrames) do if f.content and f:IsShown() then fn(f) end end
  if header then
    for _, child in ipairs({ header:GetChildren() }) do
      if child.events and child:IsShown() then fn(child) end
    end
  end
  for _, h in ipairs(ns.extraHeaders) do
    for _, child in ipairs({ h:GetChildren() }) do
      if child.events and child:IsShown() then fn(child) end
    end
  end
end

local function Buttons()
  local list = {}
  if header then
    for _, child in ipairs({ header:GetChildren() }) do
      if child.events then list[#list + 1] = child end
    end
  end
  for _, h in ipairs(ns.extraHeaders) do
    for _, child in ipairs({ h:GetChildren() }) do
      if child.events then list[#list + 1] = child end
    end
  end
  local i = 0
  return function()
    i = i + 1
    return list[i]
  end
end

function ns.Debug()
  if not header then ns.Print("no header") return end
  ns.Print(("header shown=%s visible=%s children=%d"):format(
    tostring(header:IsShown()), tostring(header:IsVisible()), select("#", header:GetChildren())))
  for _, c in ipairs({ header:GetChildren() }) do
    ns.Print(("  %s unit=%s shown=%s size=%dx%d setup=%s"):format(tostring(c:GetName()),
      tostring(c:GetAttribute("unit")), tostring(c:IsShown()), c:GetWidth(), c:GetHeight(),
      tostring(c.content ~= nil)))
  end
end

ns.extraFrames = {} -- target, target of target

function ns.RefreshAll()
  local plate = ns.playerPlate
  if plate and plate.content and plate.unit then UpdateAll(plate) end
  for _, f in ipairs(ns.extraFrames) do
    if f.content and f.unit and f:IsShown() then UpdateAll(f) end
  end
  if not header then return end
  for btn in Buttons() do
    if btn.unit then UpdateAll(btn) end
  end
end

function ns.ApplyLayout()
  local db = ns.db
  anchor:ClearAllPoints()
  anchor:SetPoint(db.point, UIParent, db.relPoint, db.x, db.y)
  anchor:SetWidth(db.width)

  header:SetAttribute("unitWidth", db.width)
  header:SetAttribute("unitHeight", db.height)
  if db.orientation == "horizontal" then
    header:SetAttribute("point", "LEFT")
    header:SetAttribute("xOffset", db.spacing)
    header:SetAttribute("yOffset", 0)
  else
    header:SetAttribute("point", "TOP")
    header:SetAttribute("xOffset", 0)
    header:SetAttribute("yOffset", -db.spacing)
  end
  header:SetAttribute("showPlayer", db.showPlayer)
  if db.sortByRole then
    header:SetAttribute("groupBy", "ASSIGNEDROLE")
    header:SetAttribute("groupingOrder", "TANK,HEALER,DAMAGER,NONE")
  else
    header:SetAttribute("groupBy", nil)
  end
  for btn in Buttons() do
    if not btn.isRaid and not btn.isPet then btn:SetSize(db.width, db.height) end
  end
  if ns.ApplyRaidLayout then ns.SafeCall("raid layout", ns.ApplyRaidLayout) end
  ns.RestyleAll()
end

-- Icon and color settings: no secure changes, so these apply even in combat.
function ns.RestyleAll()
  if ns.playerPlate and ns.playerPlate.content then ns.RestyleButton(ns.playerPlate) end
  for _, f in ipairs(ns.extraFrames) do if f.content then ns.RestyleButton(f) end end
  for btn in Buttons() do ns.RestyleButton(btn) end
  ns.RefreshAll()
end

function ns.ApplyLock()
  local db = ns.db
  anchor:EnableMouse(not db.locked)
  anchor:SetShown(not db.locked)
  -- Preview your own frame while solo so you can position things.
  -- Also show it whenever Blizzard's player frame is replaced by ours.
  header:SetAttribute("showSolo", not db.locked)
  if ns.ApplyRaidLock then ns.SafeCall("raid lock", ns.ApplyRaidLock) end
  if ns.ApplyPlayerLock then ns.ApplyPlayerLock() end
  if ns.ApplyTargetLock then ns.ApplyTargetLock() end
end

function ns.CreateHeader()
  local db = ns.db

  anchor = CreateFrame("Frame", "LumenFramesAnchor", UIParent, "BackdropTemplate")
  anchor:SetHeight(16)
  anchor:SetMovable(true)
  anchor:SetClampedToScreen(true)
  anchor:RegisterForDrag("LeftButton")
  anchor:SetBackdrop({ bgFile = BAR })
  anchor:SetBackdropColor(0.5, 0.83, 1, 0.6)
  local label = ns.BumpFS(anchor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  label:SetPoint("CENTER")
  label:SetText("Lumen Frames (drag)")
  anchor:SetScript("OnDragStart", function(self)
    if not InCombatLockdown() then self:StartMoving() end
  end)
  anchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db.point, db.relPoint, db.x, db.y = p, rp, x, y
  end)

  header = CreateFrame("Frame", "LumenFramesPartyHeader", UIParent, "SecureGroupHeaderTemplate")
  ns.partyHeader = header
  header:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  header:SetAttribute("template", "SecureUnitButtonTemplate")
  header:SetAttribute("showParty", true)
  header:SetAttribute("sortMethod", "INDEX")
  header:SetAttribute("initialConfigFunction", [[
    local h = self:GetParent()
    self:SetWidth(h:GetAttribute("unitWidth"))
    self:SetHeight(h:GetAttribute("unitHeight"))
    self:SetAttribute("*type1", "target")
    self:SetAttribute("*type2", "togglemenu")
    h:CallMethod("LumenInitButton", self:GetName())
  ]])
  -- Lua half of button setup. The restricted snippet above can't run Lua
  -- directly, so it calls this method by name for every new button.
  function header:LumenInitButton(name)
    local btn = name and _G[name]
    if btn and not btn.content then ns.SafeCall("button setup", SetupButton, btn) end
  end

  ns.ApplyLayout()
  ns.ApplyLock()

  -- Create all 5 buttons now, out of combat, so none are built mid-fight.
  header:SetAttribute("startingIndex", -4)
  header:Show()
  header:SetAttribute("startingIndex", 1)
  for _, child in ipairs({ header:GetChildren() }) do
    if child:GetName() and not child.content then header:LumenInitButton(child:GetName()) end
  end
end

---------------------------------------------------------------------------
-- Hide Blizzard party frames (reparent to a hidden frame; no event hacks)
---------------------------------------------------------------------------
local hider = CreateFrame("Frame")
hider:Hide()

function ns.HideBlizzardFrames()
  if InCombatLockdown() then
    ns.AfterCombat("blizz", ns.HideBlizzardFrames)
    return
  end
  local db = ns.db
  local names = {}
  if db.hideBlizzard then names[#names + 1] = "PartyFrame"; names[#names + 1] = "CompactPartyFrame" end
  if db.raidFrames and db.hideBlizzardRaid then
    names[#names + 1] = "CompactRaidFrameContainer"; names[#names + 1] = "CompactRaidFrameManager"
  end
  if db.hidePlayerFrame then names[#names + 1] = "PlayerFrame" end
  if db.hideTargetFrame and ns.targetFrame then names[#names + 1] = "TargetFrame" end
  for _, name in ipairs(names) do
    local fr = _G[name]
    if fr and fr:GetParent() ~= hider then fr:SetParent(hider) end
  end
end

-- CompactPartyFrame is created lazily the first time it's needed.
if CompactPartyFrame_Generate then
  hooksecurefunc("CompactPartyFrame_Generate", function()
    if ns.db and ns.db.hideBlizzard then ns.HideBlizzardFrames() end
  end)
end

---------------------------------------------------------------------------
-- Party preview: 5 mock frames with your own class, shown for 5 seconds
-- after a party setting changes, then faded out. They are plain (non-secure)
-- frames with made-up health and auras, so they work solo and in combat.
---------------------------------------------------------------------------
local preview, previewTimer
local MOCK = {
  { role = "TANK",    hp = 0.62, aggro = false, debuff = nil },
  { role = "HEALER",  hp = 0.88, aggro = false, debuff = { "Magic", "Interface\\Icons\\Spell_Shadow_ShadowWordPain" } },
  { role = "DAMAGER", hp = 1.00, aggro = false, debuff = nil },
  { role = "DAMAGER", hp = 0.27, aggro = true,  debuff = { "Poison", "Interface\\Icons\\Ability_Rogue_DualWeild" } },
  { role = "DAMAGER", hp = 0.71, aggro = false, debuff = { "Curse", "Interface\\Icons\\Spell_Shadow_CurseOfTounges" } },
}
local MOCK_BUFFS = {
  "Interface\\Icons\\Spell_Holy_Renew", "Interface\\Icons\\Spell_Holy_PowerWordShield",
  "Interface\\Icons\\Spell_Nature_Rejuvenation", "Interface\\Icons\\Spell_Nature_HealingWaveGreater",
  "Interface\\Icons\\Spell_Holy_FlashHeal",
}

local MOCK_LONG = {
  "Interface\\Icons\\Spell_Holy_WordFortitude", "Interface\\Icons\\Spell_Holy_MagicalSentry",
  "Interface\\Icons\\Spell_Nature_Regeneration",
}

local function MockColor(btn, p, class)
  local db = ns.db
  if db.healthColorMode == "custom" then
    local c = db.colorCustom
    btn.health:SetStatusBarColor(c.r, c.g, c.b)
  elseif db.healthColorMode == "gradient" then
    if p >= 0.5 then btn.health:SetStatusBarColor(Lerp(db.colorMid, db.colorHigh, (p - 0.5) * 2))
    else btn.health:SetStatusBarColor(Lerp(db.colorLow, db.colorMid, p * 2)) end
  else
    local c = class and RAID_CLASS_COLORS[class] or db.colorHigh
    btn.health:SetStatusBarColor(c.r, c.g, c.b)
  end
  local m = db.missingArea and db.colorMissing
  if m then btn.healthBg:SetColorTexture(m.r, m.g, m.b, 0.95)
  else btn.healthBg:SetColorTexture(0.06, 0.06, 0.07, 0.9) end
end

local function MockAura(icon, tex, duration, offset)
  icon.auraUnit, icon.auraInstance, icon.auraSpell = nil, nil, nil
  icon.tex:SetTexture(tex)
  icon.cd:Clear()
  icon.cd:SetCooldown(GetTime() - offset, duration)
  icon.count:SetText("")
  icon:Show()
end

local function FillMock(btn, m, i)
  local db = ns.db
  local _, class = UnitClass("player")
  class = Readable(class) or "PRIEST"
  local max = Readable(UnitHealthMax("player")) or 100000
  if max <= 0 then max = 100000 end
  local hp = math.floor(max * m.hp)

  btn:SetSize(db.width, db.height)
  btn.roleName = m.role
  -- Name, level, class icon and portrait come from your own character.
  btn.unit = "player"
  UpdateName(btn)
  UpdateIcons(btn)
  btn.unit = nil
  btn.powerShown = PowerWanted(btn)
  ns.RestyleButton(btn)

  MockColor(btn, m.hp, class)
  btn.health:SetMinMaxValues(0, max)
  btn.health:SetValue(hp)

  -- Role icon and stripe.
  local atlas = ROLE_ATLAS[m.role]
  SetRoleIcon(btn, atlas, atlas and RoleWanted(TDB(btn), m.role))
  local rc = ROLE_COLORS[m.role]
  if db.roleStripe and m.role ~= "DAMAGER" then
    btn.roleStripe:SetColorTexture(rc[1], rc[2], rc[3], 1)
    btn.roleStripe:Show()
  else
    btn.roleStripe:Hide()
  end

  -- Aggro.
  btn.aggro:SetBackdropBorderColor(1, 0.1, 0.1, 1)
  btn.aggro:SetShown((IsInGroup() and db.aggroBorder or (not IsInGroup() and db.aggroSolo)) and m.aggro and (m.role ~= "TANK" or db.aggroOnTanks))

  -- Health numbers.
  btn.maxHealth:SetText(Short(max, db))
  btn.maxHealth:SetShown(db.showMaxHealth)
  btn.maxHealthBg:SetShown(db.showMaxHealth and db.textBackdrop)
  btn.statusBox:SetAlpha(1)
  local mode, text = db.healthTextMode, ""
  if mode == "deficit" then
    TextColor(btn.status, "colorDeficitText")
    if hp < max then text = "-" .. Short(max - hp, db) end
  elseif mode == "percent" then
    TextColor(btn.status, "colorHealthText")
    text = ("%.0f%%"):format(m.hp * 100)
  elseif mode == "current" then
    TextColor(btn.status, "colorHealthText")
    text = Short(hp, db)
  end
  btn.status:SetText(text)
  btn.statusBg:SetShown(db.textBackdrop and text ~= "")

  -- Mana bar (healers, or everyone, per the setting).
  if btn.powerShown then
    local p = btn.power
    p:SetMinMaxValues(0, 100)
    p:SetValue(64)
    local c = PowerBarColor and PowerBarColor.MANA
    if c then p:SetStatusBarColor(c.r, c.g, c.b) else p:SetStatusBarColor(0, 0.55, 1) end
    p.text:SetText(db.powerText == "percent" and "64%" or db.powerText == "current" and Short(64000, db, "mana") or "")
    p.textBg:SetShown(db.powerTextBackdrop and db.powerText ~= "none")
    p:Show()
  else
    btn.power:Hide()
  end

  -- Debuffs: one dispellable debuff on some frames.
  for _, icon in ipairs(btn.debuffs) do icon:Hide() end
  if ns.DispelOff then ns.DispelOff(btn) else btn.dispelGlow:Hide() btn.dispelTint:Hide() end
  if m.debuff and db.maxDebuffs > 0 and db.partyShowDebuffs then
    local c = ns.DISPEL_COLORS[m.debuff[1]]
    local icon = btn.debuffs[1]
    MockAura(icon, m.debuff[2], 18, 5 + i)
    icon:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    if db.dispelBorder and ns.DispelOn then
      ns.DispelOn(btn, function(set) set(c[1], c[2], c[3]) end, m.debuff[2])
    end
  end

  -- Your buffs / HoTs.
  for b, icon in ipairs(btn.buffs) do
    if db.partyShowBuffs and b <= math.min(db.maxBuffs, 2 + (i % 3)) then
      MockAura(icon, MOCK_BUFFS[(b + i) % #MOCK_BUFFS + 1], 15, b * 2 + i)
    else
      icon:Hide()
    end
  end
  for b, icon in ipairs(btn.buffs2 or {}) do
    if db.partyShowBuffs and db.partySplitBuffs ~= false and b <= math.min(db.maxBuffs, #MOCK_LONG) then
      MockAura(icon, MOCK_LONG[b], 3600, 600 + b * 60)
    else
      icon:Hide()
    end
  end
  btn.missing:Hide()
  btn.content:SetAlpha(1)
  btn.unit = nil
  if ns.SetDrown then ns.SetDrown(btn, (i == 3 and db.drownAlert) and "drowning" or nil) end
end

local function LayoutPreview()
  local db = ns.db
  preview:ClearAllPoints()
  preview:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  preview:SetSize(db.width, db.height)
  for i, btn in ipairs(preview.buttons) do
    btn:ClearAllPoints()
    if db.orientation == "horizontal" then
      btn:SetPoint("TOPLEFT", preview, "TOPLEFT", (i - 1) * (db.width + db.spacing), 0)
    else
      btn:SetPoint("TOPLEFT", preview, "TOPLEFT", 0, -(i - 1) * (db.height + db.spacing))
    end
    FillMock(btn, MOCK[i], i)
  end
end

local function EndPreview()
  if previewTimer then previewTimer:Cancel() previewTimer = nil end
  if not preview then return end
  preview:SetScript("OnUpdate", nil)
  preview:Hide()
  if header then header:SetAlpha(1) end -- alpha is not protected, fine in combat
end

local function StartFade()
  previewTimer = nil
  local t = 0
  preview:SetScript("OnUpdate", function(self, dt)
    t = t + dt
    local a = 1 - t / 0.8
    if a <= 0 then EndPreview() else self:SetAlpha(a) end
  end)
end

function ns.ShowPartyPreview()
  if not anchor then return end
  -- In a group your real party frames show the change: no made-up players
  -- on top of them (asked for).
  if IsInGroup and IsInGroup() then EndPreview() return end
  if not preview then
    preview = CreateFrame("Frame", "LumenFramesPreview", UIParent)
    preview:SetFrameStrata("MEDIUM")
    preview.buttons = {}
    for i = 1, #MOCK do
      local btn = CreateFrame("Button", nil, preview)
      btn:SetSize(ns.db.width, ns.db.height)
      SetupButton(btn)
      if ClickCastFrames then ClickCastFrames[btn] = nil end -- not a real unit frame
      btn:EnableMouse(false)
      btn.events:SetScript("OnUpdate", nil)
      preview.buttons[i] = btn
    end
    local label = ns.BumpFS(preview:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
    label:SetPoint("BOTTOMLEFT", preview, "TOPLEFT", 0, 4)
    label:SetText("|cff7fd4ffLumen|r party preview")
  end
  preview:SetScript("OnUpdate", nil)
  preview:SetAlpha(1)
  preview:Show()
  local ok = ns.SafeCall("party preview", LayoutPreview)
  if not ok then EndPreview() return end
  if header then header:SetAlpha(0) end -- the real frames would sit under the preview
  if previewTimer then previewTimer:Cancel() end
  previewTimer = C_Timer.NewTimer(5, StartFade)
end

---------------------------------------------------------------------------
-- Drowning alert: blue pulsing border and "Drowning!" on the frame.
--  * You: the breath timer (MIRROR_TIMER_*) tells us when you're under water,
--    when breath is low, and when it has run out (you are drowning).
--  * Party: the game only exposes this through the combat log. Where the
--    client lets addons read it, ENVIRONMENTAL_DAMAGE "Drowning" on a party
--    member flashes their frame for a few seconds. If the combat log is
--    blocked (Midnight rules), party members simply won't be flagged.
---------------------------------------------------------------------------
local DROWN_COLOR = { 0.25, 0.65, 1 }
local breath -- { max = ms } while the breath timer runs
local partyDrown = {} -- GUID -> time the alert expires
ns.combatLogDrowning = false -- true once we've seen the combat log work

local function DrownWidget(btn)
  if btn.drown then return btn.drown end
  local d = CreateFrame("Frame", nil, btn.content, "BackdropTemplate")
  d:SetPoint("TOPLEFT", -3, 3)
  d:SetPoint("BOTTOMRIGHT", 3, -3)
  d:SetBackdrop({ edgeFile = BAR, edgeSize = 3 })
  d:SetFrameLevel(btn.health:GetFrameLevel() + 1) -- above the bar, under the text
  d.tint = d:CreateTexture(nil, "ARTWORK")
  d.tint:SetAllPoints(btn.health)
  d.tint:SetColorTexture(DROWN_COLOR[1], DROWN_COLOR[2], DROWN_COLOR[3], 0.3)
  local textFrame = CreateFrame("Frame", nil, btn.overlay)
  textFrame:SetAllPoints(btn.health)
  textFrame:SetFrameLevel(btn.overlay:GetFrameLevel() + 2)
  d.label = textFrame:CreateFontString(nil, "OVERLAY")
  d.label:SetFont(STANDARD_TEXT_FONT, ns.FS(12), "OUTLINE")
  d.label:SetPoint("CENTER", 0, 0)
  d.label:SetTextColor(0.75, 0.9, 1)
  d.textFrame = textFrame
  local ag = d:CreateAnimationGroup()
  ag:SetLooping("BOUNCE")
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0.25)
  a:SetDuration(0.45)
  d.pulse = ag
  d:Hide()
  textFrame:Hide()
  btn.drown = d
  return d
end

-- state: nil, "low" (breath running low) or "drowning".
local function SetDrown(btn, state)
  if not btn or not btn.content then return end
  if not state and not btn.drown then return end
  local d = DrownWidget(btn)
  if state == btn.drownState then return end
  btn.drownState = state
  if not state then
    d.pulse:Stop()
    d:Hide()
    d.textFrame:Hide()
    return
  end
  local c = DROWN_COLOR
  if state == "drowning" then
    d:SetBackdropBorderColor(c[1], c[2], c[3], 1)
    d.tint:SetAlpha(1)
    d.label:SetText("Drowning!")
    d:Show()
    d.pulse:Play()
  else
    d.pulse:Stop()
    d:SetAlpha(1)
    d:SetBackdropBorderColor(c[1], c[2], c[3], 0.7)
    d.tint:SetAlpha(0.4)
    d.label:SetText("Low breath")
    d:Show()
  end
  d.textFrame:Show()
end
ns.SetDrown = SetDrown

local function PlayerState()
  if not breath then return nil end
  local left = GetMirrorTimerProgress and Readable(GetMirrorTimerProgress("BREATH"))
  if not left then return nil end
  if left <= 0 then return "drowning" end
  if ns.db.drownEarly and breath.max and breath.max > 0 and left / breath.max < 0.3 then return "low" end
  return nil
end

local drownTicker = CreateFrame("Frame")
drownTicker:Hide()
local function UpdateDrowning()
  local db, now = ns.db, GetTime()
  local active = breath ~= nil
  local mine = db.drownAlert and PlayerState() or nil
  local function Apply(btn)
    if not btn or not btn.content or btn.drownSample then return end
    local unit = btn.unit
    local state
    if unit == "player" then
      state = mine
    end
    if not state and unit and db.drownAlert then
      local guid = Readable(UnitGUID(unit))
      local untilT = guid and partyDrown[guid]
      if untilT and untilT > now then state = "drowning" end
    end
    SetDrown(btn, state)
  end
  Apply(ns.playerPlate)
  for btn in Buttons() do Apply(btn) end
  for guid, t in pairs(partyDrown) do
    if t <= now then partyDrown[guid] = nil else active = true end
  end
  if not active then drownTicker:Hide() end
end
ns.UpdateDrowning = UpdateDrowning

local elapsed = 0
drownTicker:SetScript("OnUpdate", function(_, dt)
  elapsed = elapsed + dt
  if elapsed < 0.2 then return end
  elapsed = 0
  UpdateDrowning()
end)

drownTicker:SetScript("OnEvent", function(_, event, ...)
  if event == "MIRROR_TIMER_START" then
    local timer, _, maxValue = ...
    if timer == "BREATH" then
      breath = { max = Readable(maxValue) }
      drownTicker:Show()
    end
  elseif event == "MIRROR_TIMER_STOP" then
    if ... == "BREATH" then
      breath = nil
      UpdateDrowning()
    end
  elseif event == "COMBAT_LOG_EVENT_UNFILTERED" then
    if not ns.db or not ns.db.drownAlert then return end
    local ok, _, sub, _, _, _, _, _, destGUID, _, _, _, envType = pcall(CombatLogGetCurrentEventInfo)
    if not ok then return end
    sub, destGUID, envType = Readable(sub), Readable(destGUID), Readable(envType)
    if sub == "ENVIRONMENTAL_DAMAGE" and destGUID and type(envType) == "string"
        and envType:upper() == "DROWNING" then
      ns.combatLogDrowning = true
      partyDrown[destGUID] = GetTime() + 3 -- drowning ticks every 2 seconds
      drownTicker:Show()
      UpdateDrowning()
    end
  end
end)
for _, e in ipairs({ "MIRROR_TIMER_START", "MIRROR_TIMER_STOP" }) do
  pcall(drownTicker.RegisterEvent, drownTicker, e)
end
-- The combat log is Blizzard-only on clients with secret values (Midnight
-- rules, WoW Forever): registering it triggers "blocked from an action only
-- available to the Blizzard UI". Only use it on clients without those rules.
if issecretvalue == nil then
  pcall(drownTicker.RegisterEvent, drownTicker, "COMBAT_LOG_EVENT_UNFILTERED")
end
-- Already under water at login/reload.
C_Timer.After(1, function()
  if not GetMirrorTimerInfo then return end
  for i = 1, (MIRRORTIMER_NUMTIMERS or 3) do
    local ok, timer, _, maxValue = pcall(GetMirrorTimerInfo, i)
    if ok and timer == "BREATH" then
      breath = { max = Readable(maxValue) }
      drownTicker:Show()
    end
  end
end)

---------------------------------------------------------------------------
-- "Full in 0:42": time until your mana is full at your current regen.
-- Only for you: the game gives no regen numbers for other players.
-- Respects the five-second rule: right after spending mana the casting
-- regen applies, then normal regen once 5 seconds have passed.
---------------------------------------------------------------------------
local lastMana, lastSpend = nil, 0
local MANA = (Enum.PowerType and Enum.PowerType.Mana) or 0

local function FormatTime(t)
  if t >= 60 then return ("%d:%02d"):format(math.floor(t / 60), math.floor(t % 60)) end
  return ("%ds"):format(math.ceil(t))
end

local function TimeToFull(now)
  if not GetPowerRegen then return nil end
  local cur, max = Readable(UnitPower("player", MANA)), Readable(UnitPowerMax("player", MANA))
  if not cur or not max or max <= 0 then return nil end
  if lastMana and cur < lastMana then lastSpend = now end
  lastMana = cur
  local missing = max - cur
  if missing <= 0 then return 0 end
  local idle, casting = GetPowerRegen()
  idle, casting = Readable(idle) or 0, Readable(casting) or 0
  local wait = math.max(0, 5 - (now - lastSpend)) -- time left in the five-second rule
  if wait > 0 then
    local gained = casting * wait
    if casting > 0 and missing <= gained then return missing / casting end
    if idle <= 0 then return nil end
    return wait + (missing - math.max(gained, 0)) / idle
  end
  if idle <= 0 then return nil end
  return missing / idle
end

local REGEN_POS = {
  RIGHT = { "RIGHT", "RIGHT", -3, 0 }, LEFT = { "LEFT", "LEFT", 3, 0 },
  OUTSIDE = { "LEFT", "RIGHT", 4, 0 }, BELOW = { "TOPRIGHT", "BOTTOMRIGHT", 0, -2 },
}

local function RegenText(btn)
  local p = btn.power
  if not p.regen then
    p.regen = p:CreateFontString(nil, "OVERLAY")
    p.regen:SetTextColor(0.7, 0.85, 1)
  end
  local db = ns.db
  local key = db.manaTimerPos .. db.manaTimerSize
  if p.regenKey ~= key then
    p.regenKey = key
    local a = REGEN_POS[db.manaTimerPos] or REGEN_POS.RIGHT
    p.regen:ClearAllPoints()
    p.regen:SetPoint(a[1], p, a[2], a[3], a[4])
    p.regen:SetFont(STANDARD_TEXT_FONT, db.manaTimerSize, "OUTLINE")
  end
  return p.regen
end

local regenTicker = CreateFrame("Frame")
local regenElapsed = 0
regenTicker:SetScript("OnUpdate", function(_, dt)
  regenElapsed = regenElapsed + dt
  if regenElapsed < 0.5 then return end
  regenElapsed = 0
  if not ns.db then return end
  local now = GetTime()
  local t = TimeToFull(now)
  local text = ""
  if ns.db.manaTimer and t and t > 0 and Readable(UnitPowerType("player")) == MANA then
    text = "Full in " .. FormatTime(t)
  end
  local function Show(btn)
    if not btn or not btn.power or btn.unit ~= "player" then return end
    if btn.power.regenSample then return end -- a settings preview is showing
    if text == "" and not btn.power.regen then return end
    local fs = RegenText(btn)
    fs:SetText(text)
    fs:SetShown(text ~= "" and btn.power:IsShown())
  end
  Show(ns.playerPlate)
  for btn in Buttons() do Show(btn) end
end)

---------------------------------------------------------------------------
-- Settings previews for things that aren't showing right now: sample
-- buffs/debuffs, the mana timer, the drowning alert (and, in Target.lua,
-- the target frames and cast bar). Shown for 5 seconds after a change,
-- then faded out; every change restarts the timer. Only non-secure regions
-- are touched here, so this is safe in combat.
---------------------------------------------------------------------------
local SAMPLE_DEBUFFS = {
  { "Magic", "Interface\\Icons\\Spell_Shadow_ShadowWordPain" },
  { "Poison", "Interface\\Icons\\Ability_Rogue_DualWeild" },
  { "Curse", "Interface\\Icons\\Spell_Shadow_CurseOfTounges" },
  { "Disease", "Interface\\Icons\\Spell_Shadow_AbominationExplosion" },
  { "Magic", "Interface\\Icons\\Spell_Frost_FrostNova" },
  { "Bleed", "Interface\\Icons\\Ability_Gouge" },
}

-- Fill empty icon slots (up to the frame's max) with sample icons.
-- Returns the sample icons so the caller can fade them.
function ns.ShowSampleAuras(btn)
  local list = {}
  if not btn or not btn.debuffs then return list end
  local c = ComputeCfg(btn)
  for i = 1, math.min(c.maxDebuffs, #btn.debuffs) do
    local icon = btn.debuffs[i]
    if not icon:IsShown() then
      local d = SAMPLE_DEBUFFS[(i - 1) % #SAMPLE_DEBUFFS + 1]
      MockAura(icon, d[2], 18, 3 + i)
      local col = ns.DISPEL_COLORS[d[1]]
      icon:SetBackdropBorderColor(col[1], col[2], col[3], 1)
      list[#list + 1] = icon
    end
  end
  for i = 1, math.min(c.maxBuffs, #btn.buffs) do
    local icon = btn.buffs[i]
    if not icon:IsShown() then
      MockAura(icon, MOCK_BUFFS[(i - 1) % #MOCK_BUFFS + 1], 15, 2 + i)
      icon:SetBackdropBorderColor(0, 0, 0, 1)
      list[#list + 1] = icon
    end
  end
  return list
end

-- One preview "session" per key: show() returns regions to fade,
-- cleanup() puts everything back once the fade is done.
local sessions = {}
function ns.SamplePreview(key, show, cleanup)
  local s = sessions[key]
  if s then
    if s.timer then s.timer:Cancel() end
    s.driver:SetScript("OnUpdate", nil)
    for _, r in ipairs(s.regions) do r:SetAlpha(1) end
  else
    s = { driver = CreateFrame("Frame") }
    sessions[key] = s
  end
  local ok, regions = pcall(show)
  if not ok then ns.Print("|cffff5555preview error:|r " .. tostring(regions)) regions = nil end
  s.regions = regions or {}
  s.cleanup = cleanup
  for _, r in ipairs(s.regions) do r:SetAlpha(1) end
  s.timer = C_Timer.NewTimer(5, function()
    s.timer = nil
    local t = 0
    s.driver:SetScript("OnUpdate", function(self, dt)
      t = t + dt
      local a = 1 - t / 0.8
      if a > 0 then
        for _, r in ipairs(s.regions) do r:SetAlpha(a) end
        return
      end
      self:SetScript("OnUpdate", nil)
      local regs = s.regions
      s.regions = {}
      ns.SafeCall("preview cleanup", s.cleanup, regs)
    end)
  end)
end

-- Player frame: sample auras, plus the mana timer or the drowning alert
-- when one of those settings changed.
function ns.PreviewPlayer(key)
  local plate = ns.playerPlate
  if not plate or not plate.content or not plate:IsShown() then return end
  key = key or ""
  ns.SamplePreview("player", function()
    local regions = ns.ShowSampleAuras(plate)
    local db = ns.db
    if (key:find("^manaTimer") or key:find("^playerPower")) and db.manaTimer and plate.power:IsShown() then
      local fs = RegenText(plate)
      plate.power.regenSample = true
      fs:SetText("Full in 0:42")
      fs:Show()
      regions[#regions + 1] = fs
    end
    if key:find("^drown") and db.drownAlert then
      plate.drownSample = true
      plate.drownState = nil
      SetDrown(plate, (key == "drownEarly" and db.drownEarly) and "low" or "drowning")
      regions[#regions + 1] = plate.drown
      regions[#regions + 1] = plate.drown.textFrame
    end
    return regions
  end, function(regs)
    for _, r in ipairs(regs) do r:SetAlpha(1) end
    plate.power.regenSample = nil
    if plate.power.regen then plate.power.regen:SetText("") plate.power.regen:Hide() end
    if plate.drownSample then
      plate.drownSample = nil
      SetDrown(plate, nil)
      UpdateDrowning()
    end
    for _, r in ipairs(regs) do if r.cd then r:Hide() end end -- sample icons
    if plate.unit then ns.UpdateAuras(plate) end
  end)
end


-- Raid markers change for everyone at once.
do
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("RAID_TARGET_UPDATE")
  ev:SetScript("OnEvent", function()
    if ns.db and ns.ForEachFrame then
      ns.ForEachFrame(function(f) ns.SafeCall("raid icon", ns.UpdateRaidIcon, f) end)
    end
  end)
end
