-- Lumen Frames: threat signs on enemy nameplates.
-- Adds a small icon to Blizzard's own nameplates. Only the plate's raid marker is
-- faded (when Lumen draws its own marker). Three levels, from your point of view:
--   aggro  (it is attacking you)           red warning sign
--   medium (you're above the tank: about to pull it)  orange "!"
--   low    (in combat, it isn't after you)  small green check
-- Uses UnitThreatSituation("player", unit). If the game hides that value in
-- combat (secret), each icon's visibility is picked by the game through a
-- curve, so Lua never reads it. Nameplates the game protects (forbidden,
-- e.g. in some instances) are skipped.
local _, ns = ...

local Readable = ns.Readable
local overlays = {} -- nameplate -> overlay frame

local LEVELS = {
  -- key, threat statuses, icon, default color key
  { key = "aggro",  min = 2, max = 3, tex = "Interface\\DialogFrame\\UI-Dialog-Icon-AlertNew" },
  { key = "medium", min = 1, max = 1, tex = "Interface\\GossipFrame\\AvailableQuestIcon" },
  { key = "low",    min = 0, max = 0, tex = "Interface\\RaidFrame\\ReadyCheck-Ready" },
}

-- Step curves: status -> 1 for this level, 0 otherwise (for secret values).
local curves = {}
local function LevelCurve(lv)
  if curves[lv.key] ~= nil then return curves[lv.key] or nil end
  curves[lv.key] = false
  if C_CurveUtil and C_CurveUtil.CreateCurve then
    local ok, c = pcall(C_CurveUtil.CreateCurve)
    if ok and c then
      if Enum.LuaCurveType and c.SetType then pcall(c.SetType, c, Enum.LuaCurveType.Step) end
      for s = 0, 3 do pcall(c.AddPoint, c, s, (s >= lv.min and s <= lv.max) and 1 or 0) end
      curves[lv.key] = c
    end
  end
  return curves[lv.key] or nil
end

local function Enabled(key)
  local db = ns.db
  return db.npThreat and db["npShow_" .. key]
end

-- The name text on Blizzard's plate: "above the name" anchors to it, since
-- the plate frame itself is taller than what you see (its top isn't the name).
local function PlateName(plate)
  local uf = plate.UnitFrame
  return uf and (uf.name or uf.Name or (uf.NameContainer and uf.NameContainer.Name))
end
-- Marker and threat sign both "above the name": side by side, marker on the
-- left, both touching the middle of the name.
local function BothTop()
  local db = ns.db
  return db.npMarker and (db.npMarkerPos or "TOP") == "TOP" and db.npThreat and db.npPos == "TOP"
end
local function TopAnchor(ov)
  return ov.nameFS or (ov.plate and PlateName(ov.plate)) or ov
end

local function StyleIcon(ov, lv)
  local db, icon = ns.db, ov.icons[lv.key]
  local c = db["npColor_" .. lv.key]
  local size = db.npIconSize * (lv.key == "low" and 0.75 or 1)
  icon:SetSize(size, size)
  icon:SetVertexColor(c.r, c.g, c.b)
  icon:ClearAllPoints()
  local pos, x, y = db.npPos, db.npX, db.npY
  -- The plate also holds the name above the bar, so its middle sits above
  -- the bar's middle. We can't measure the plate here (restricted region),
  -- so side icons drop by a fixed amount to line up with the health bar.
  local side = (ov.isMock and 0 or -7) + y
  if pos == "LEFT" then
    icon:SetPoint("RIGHT", ov, "LEFT", -2 + x, side)
  elseif pos == "TOP" then
    local a = TopAnchor(ov)
    if not pcall(icon.SetPoint, icon, BothTop() and "BOTTOMLEFT" or "BOTTOM", a, "TOP", (BothTop() and 2 or 0) + x, 2 + y) then
      icon:SetPoint("BOTTOM", ov, "TOP", x, 2 + y)
    end
  else
    icon:SetPoint("LEFT", ov, "RIGHT", 16 + x, side) -- clears the level badge
  end
end

-- Raid target marker (skull, X ...) drawn by Lumen, with its own spot.
local MARKER_TEX = "Interface\\TargetingFrame\\UI-RaidTargetingIcons"
local function MarkerOn() return ns.db.npMarker end
local function StyleMarker(ov)
  local db, m = ns.db, ov.marker
  local size = db.npMarkerSize or 22
  m:SetSize(size, size)
  m:ClearAllPoints()
  local pos, x, y = db.npMarkerPos or "TOP", db.npMarkerX or 0, db.npMarkerY or 0
  local side = (ov.isMock and 0 or -7) + y
  if pos == "LEFT" then
    m:SetPoint("RIGHT", ov, "LEFT", -2 + x, side)
  elseif pos == "RIGHT" then
    m:SetPoint("LEFT", ov, "RIGHT", 16 + x, side)
  else
    m:SetPoint(BothTop() and "BOTTOMRIGHT" or "BOTTOM", TopAnchor(ov), "TOP", (BothTop() and -2 or 0) + x, 2 + y)
  end
end
local function SetMarker(m, idx)
  local col, row = (idx - 1) % 4, math.floor((idx - 1) / 4)
  m:SetTexCoord(col * 0.25, (col + 1) * 0.25, row * 0.25, (row + 1) * 0.25)
end
-- Blizzard's own marker on the plate. Lumen MOVES it to the chosen spot
-- (the game still decides which icon, even when that is hidden from addons).
-- Only when no such frame is found does Lumen draw its own marker.
local function IsRaidIconTexture(r)
  if not (r and r.GetObjectType and r:GetObjectType() == "Texture") then return false end
  local ok, tex = pcall(r.GetTexture, r)
  if ok and type(tex) == "string" and tex:lower():find("raidtarget") then return true end
  if ok and tex == 137009 then return true end -- UI-RaidTargetingIcons
  local ok2, atlas = pcall(r.GetAtlas, r)
  return ok2 and type(atlas) == "string" and atlas:lower():find("raidtarget") and true or false
end
-- Finds the marker frame on Blizzard's plate: by name first, then by any
-- field with "raid" in its key, then by a texture showing the raid icons.
local function FindMarker(plate)
  local uf = plate.UnitFrame
  local f = (uf and (uf.RaidTargetFrame or uf.RaidTargetIcon or uf.raidIcon or uf.RaidIcon))
    or plate.RaidTargetFrame
  if f then return f, "named field" end
  for _, owner in ipairs({ uf or false, plate }) do
    if owner then
      for k, v in pairs(owner) do
        if type(k) == "string" and k:lower():find("raid") and type(v) == "table" and v.SetPoint then
          return v, "field " .. k
        end
      end
    end
  end
  local function Scan(frame, depth)
    if depth > 3 then return nil end
    local ok, regions = pcall(function() return { frame:GetRegions() } end)
    if ok then for _, r in ipairs(regions) do if IsRaidIconTexture(r) then return r end end end
    local ok2, kids = pcall(function() return { frame:GetChildren() } end)
    if ok2 then
      for _, c in ipairs(kids) do
        local hit = Scan(c, depth + 1)
        if hit then return hit end
      end
    end
  end
  local hit = Scan(plate, 0)
  if hit then
    -- Move its parent frame when that only holds the icon.
    local parent = hit:GetParent()
    if parent and parent ~= plate and parent ~= uf and parent.GetNumRegions and parent:GetNumRegions() == 1 then
      return parent, "icon texture's frame"
    end
    return hit, "icon texture"
  end
  return nil, "not found"
end
local function BlizzMarker(plate)
  if plate.lumenMarker == nil then
    local f, how = FindMarker(plate)
    plate.lumenMarkerHow = how
    -- Only remember a hit: the texture may not exist yet on a fresh plate.
    if f then plate.lumenMarker = f end
    return f
  end
  return plate.lumenMarker
end
local function PlaceBlizzMarker(f, anchor)
  local db = ns.db
  local pos, x, y = db.npMarkerPos or "TOP", db.npMarkerX or 0, db.npMarkerY or 0
  f.lumenPlacing = true
  local ok, err = pcall(function()
    f:ClearAllPoints()
    if pos == "LEFT" then
      f:SetPoint("RIGHT", anchor, "LEFT", -2 + x, -7 + y)
    elseif pos == "RIGHT" then
      f:SetPoint("LEFT", anchor, "RIGHT", 16 + x, -7 + y)
    else
      local name = PlateName(anchor)
      f:SetPoint(BothTop() and "BOTTOMRIGHT" or "BOTTOM", name or anchor, "TOP", (BothTop() and -2 or 0) + x, 2 + y)
      f.lumenAbove = name and "name" or "plate"
    end
    f:SetSize(db.npMarkerSize or 22, db.npMarkerSize or 22)
    local icon = f.GetObjectType and f:GetObjectType() ~= "Texture" and (f.RaidTargetIcon or f.Icon or f.icon)
    if icon and icon.SetAllPoints then icon:ClearAllPoints() icon:SetAllPoints(f) end
  end)
  f.lumenPlacing = nil
  if not ok then ns.npMarkerError = err end
  return ok
end
local function MoveBlizzMarker(plate)
  local f = BlizzMarker(plate)
  if not f then return false end
  if not f.lumenOrig then
    local pts = {}
    pcall(function() for i = 1, f:GetNumPoints() do pts[i] = { f:GetPoint(i) } end end)
    f.lumenOrig = pts
    -- Blizzard may anchor it again on its own updates: put it back each time.
    pcall(hooksecurefunc, f, "SetPoint", function(self)
      if self.lumenPlacing or not (ns.db and ns.db.npMarker) or not self.lumenPlate then return end
      self.lumenFixes = (self.lumenFixes or 0) + 1
      PlaceBlizzMarker(self, self.lumenPlate)
    end)
  end
  f.lumenPlate = plate
  return PlaceBlizzMarker(f, plate)
end
local function RestoreBlizzMarker(plate)
  local f = BlizzMarker(plate)
  if not (f and f.lumenOrig and #f.lumenOrig > 0) then return end
  f.lumenPlacing = true
  pcall(function()
    f:ClearAllPoints()
    for _, pt in ipairs(f.lumenOrig) do f:SetPoint(unpack(pt)) end
  end)
  f.lumenPlacing = nil
end

local function Restyle(ov)
  for _, lv in ipairs(LEVELS) do StyleIcon(ov, lv) end
  StyleMarker(ov)

  ov.pulseOn = ns.db.npPulse
  if not ov.pulseOn then ov.pulse:Stop() ov.icons.aggro:SetAlpha(1) end
end

local function CreateOverlay(parent, anchor)
  local ov = CreateFrame("Frame", nil, parent)
  ov.plate = anchor
  ov:SetAllPoints(anchor)
  ov:SetFrameLevel((anchor.GetFrameLevel and anchor:GetFrameLevel() or 1) + 30) -- above the level badge
  -- Blizzard fades or hides the plate base while drawing its own unit frame
  -- with ignore-parent-alpha; do the same so the sign isn't invisible.
  if ov.SetIgnoreParentAlpha then ov:SetIgnoreParentAlpha(true) end
  ov.icons = {}
  ov.marker = ov:CreateTexture(nil, "OVERLAY")
  ov.marker:SetTexture(MARKER_TEX)
  ov.marker:Hide()
  for _, lv in ipairs(LEVELS) do
    local t = ov:CreateTexture(nil, "OVERLAY")
    t:SetTexture(lv.tex)
    t:Hide()
    ov.icons[lv.key] = t
  end
  local ag = ov.icons.aggro:CreateAnimationGroup()
  ag:SetLooping("BOUNCE")
  local a = ag:CreateAnimation("Alpha")
  a:SetFromAlpha(1)
  a:SetToAlpha(0.6)
  a:SetDuration(0.5)
  ov.pulse = ag
  Restyle(ov)
  return ov
end

local function PlateFor(unit)
  if not (C_NamePlate and C_NamePlate.GetNamePlateForUnit) then return nil end
  local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit) -- forbidden plates come back nil
  if ok then return plate end
end

local function HideAll(ov)
  for _, t in pairs(ov.icons) do t:Hide() end
  ov.marker:Hide()
  ov.pulse:Stop()
end

-- Raid marker: move Blizzard's (preferred), or draw Lumen's own.
local function UpdateMarker(ov, plate, unit)
  if not MarkerOn() then
    ov.marker:Hide()
    if ov.moved then RestoreBlizzMarker(plate) ov.moved = nil end
    ov.markerMode = "off"
    return
  end
  if MoveBlizzMarker(plate) then
    ov.moved = true
    ov.marker:Hide()
    ov.markerMode = "moved Blizzard's marker"
    return
  end
  local idx = GetRaidTargetIndex and GetRaidTargetIndex(unit)
  local r = Readable(idx)
  if type(r) == "number" and r >= 1 and r <= 8 then
    SetMarker(ov.marker, r)
    ov.marker:Show()
    ov.markerMode = "own marker"
  else
    ov.marker:Hide()
    ov.markerMode = (idx ~= nil and r == nil) and "own marker, index hidden" or "own marker, none"
  end
end

local function UpdateUnit(unit)
  local plate = PlateFor(unit)
  if not plate then return end
  local ov = overlays[plate]
  local db = ns.db
  if not (db.npThreat or db.npMarker) then
    if ov then HideAll(ov) UpdateMarker(ov, plate, unit) end
    return
  end
  if not ov then
    local uf = plate.UnitFrame
    -- Anchor to the nameplate itself: its inner health bar can be a hidden
    -- legacy region on this client, which put the sign nowhere.
    local anchor = plate
    -- Parent to the unit frame Blizzard actually shows (falls back to the plate).
    local ok, made = pcall(CreateOverlay, uf or plate, anchor)
    if not ok and uf then ok, made = pcall(CreateOverlay, plate, anchor) end
    if not ok then
      ns.npLastError = made
      return
    end
    ov = made
    overlays[plate] = ov
  end
  ov.unit = unit
  UpdateMarker(ov, plate, unit)
  if not db.npThreat or Readable(UnitCanAttack("player", unit)) == false then
    for _, t in pairs(ov.icons) do t:Hide() end
    ov.pulse:Stop()
    return
  end
  local status = UnitThreatSituation("player", unit)
  ov.lastStatus = status
  if status == nil then for _, t in pairs(ov.icons) do t:Hide() end ov.pulse:Stop() return end
  local r = Readable(status)
  ov.lastMode = r and "readable" or "secret"
  for _, lv in ipairs(LEVELS) do
    local icon = ov.icons[lv.key]
    if not Enabled(lv.key) then
      icon:Hide()
    elseif r then
      icon:SetShown(r >= lv.min and r <= lv.max)
      icon:SetAlpha(1)
    else
      -- Secret threat: the game decides through the curve (alpha 1 or 0).
      local curve = LevelCurve(lv)
      local ok = curve and pcall(function() icon:SetAlpha(curve:Evaluate(status)) end)
      if not ok and lv.key == "aggro" and icon.SetAlphaFromBoolean then
        -- No curves: at least show "attacking you" from the mob's target.
        ok = pcall(icon.SetAlphaFromBoolean, icon, UnitIsUnit(unit .. "target", "player"), 1, 0)
        ov.lastMode = "secret, target fallback"
      elseif not ok then
        ov.lastMode = "secret, no curve"
      end
      icon:SetShown(ok and true or false)
    end
  end
  local aggroUp = Enabled("aggro") and (r == nil or r >= 2)
  if ov.pulseOn and aggroUp and r then ov.pulse:Play() else ov.pulse:Stop() end
end

-- Prayer of Mending on friendly players' nameplates: its icon left of the
-- name with the jumps left. (The game blocks friendly plates in dungeons.)
local function PomOn() return ns.db.npPom ~= false and ns.db.pomIndicator ~= false end
local function UpdatePomPlate(unit)
  local plate = PlateFor(unit)
  if not plate then return end
  local f = plate.lumenPom
  local R = Readable
  local friendly = R(UnitIsPlayer(unit)) and R(UnitCanAttack("player", unit)) == false
  if not PomOn() or not friendly or not ns.FindPom then if f then f:Hide() end return end
  local aura, unsure = ns.FindPom(unit)
  if not aura then
    if f and (not unsure or (f.expires and GetTime() > f.expires)) then f:Hide() end
    return
  end
  if not f then
    local ok
    ok, f = pcall(CreateFrame, "Frame", nil, plate.UnitFrame or plate)
    if not ok then return end
    if f.SetIgnoreParentAlpha then f:SetIgnoreParentAlpha(true) end
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints()
    f.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    f.border = f:CreateTexture(nil, "BORDER")
    f.border:SetPoint("TOPLEFT", -1, 1)
    f.border:SetPoint("BOTTOMRIGHT", 1, -1)
    f.border:SetColorTexture(1, 0.85, 0.2, 1)
    f.count = f:CreateFontString(nil, "OVERLAY")
    f.count:SetPoint("CENTER", 0, 0)
    f.count:SetShadowOffset(1, -1)
    plate.lumenPom = f
  end
  local size = ns.db.npPomSize or 18
  f:SetSize(size, size)
  f:SetFrameLevel(((plate.UnitFrame or plate):GetFrameLevel() or 1) + 31)
  f:ClearAllPoints()
  local name = PlateName(plate)
  if name then f:SetPoint("RIGHT", name, "LEFT", -3, 0) else f:SetPoint("BOTTOM", plate, "TOP", 0, 2) end
  f.tex:SetTexture(aura.icon or 135944)
  f.count:SetFont(STANDARD_TEXT_FONT, math.max(9, math.floor(size * 0.7)), "THICKOUTLINE")
  local shown = false
  if C_UnitAuras.GetAuraApplicationDisplayCount then
    local ok, text = pcall(C_UnitAuras.GetAuraApplicationDisplayCount, unit, aura.auraInstanceID, 1, 99)
    if ok then f.count:SetText(text) shown = true end
  end
  if not shown then
    local n = R(aura.applications)
    f.count:SetText((n and n > 0) and n or "")
  end
  local exp = R(aura.expirationTime)
  f.expires = (exp and exp > 0) and exp or (GetTime() + 30)
  f:Show()
end

local function UpdateAllPlates()
  if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
  for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
    local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    if unit then UpdateUnit(unit) ns.SafeCall("nameplate pom", UpdatePomPlate, unit) end
  end
end

function ns.RestyleNameplates()
  for _, ov in pairs(overlays) do Restyle(ov) end
  for _, ov in pairs(overlays) do HideAll(ov) end
  UpdateAllPlates()
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, unit)
  if not ns.db then return end
  if event == "NAME_PLATE_UNIT_REMOVED" then
    local plate = PlateFor(unit)
    local ov = plate and overlays[plate]
    if ov then HideAll(ov) end
    if plate and plate.lumenPom then plate.lumenPom:Hide() end
  elseif event == "UNIT_AURA" then
    if unit and unit:find("^nameplate") then ns.SafeCall("nameplate pom", UpdatePomPlate, unit) end
  elseif event == "PLAYER_REGEN_ENABLED" or event == "PLAYER_REGEN_DISABLED" or event == "RAID_TARGET_UPDATE" then
    UpdateAllPlates()
  elseif unit and unit:find("^nameplate") then
    UpdateUnit(unit)
    if event == "NAME_PLATE_UNIT_ADDED" then ns.SafeCall("nameplate pom", UpdatePomPlate, unit) end
  elseif event == "UNIT_THREAT_LIST_UPDATE" or event == "UNIT_THREAT_SITUATION_UPDATE" then
    UpdateAllPlates()
  end
end)
for _, e in ipairs({ "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "UNIT_THREAT_LIST_UPDATE",
    "UNIT_THREAT_SITUATION_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "RAID_TARGET_UPDATE", "UNIT_AURA" }) do
  pcall(ev.RegisterEvent, ev, e)
end
-- Threat shifts don't always fire an event for every plate: refresh in combat.
local t = 0
ev:SetScript("OnUpdate", function(_, dt)
  t = t + dt
  if t < 0.4 then return end
  t = 0
  if ns.db and ns.db.npThreat and InCombatLockdown() then UpdateAllPlates() end
end)

-- /lumen np: what the nameplate signs see right now (for bug reports).
function ns.NameplateDebug()
  local P = ns.Print
  P(("Nameplate signs: %s. Threat API: %s. Curves: %s. In combat: %s."):format(
    ns.db.npThreat and "on" or "off", UnitThreatSituation and "yes" or "no",
    (C_CurveUtil and C_CurveUtil.CreateCurve) and "yes" or "no", InCombatLockdown() and "yes" or "no"))
  if ns.npLastError then P("Last error: " .. tostring(ns.npLastError):sub(1, 200)) end
  if not (C_NamePlate and C_NamePlate.GetNamePlates) then P("No nameplate API.") return end
  local plates = C_NamePlate.GetNamePlates() or {}
  P(("Visible nameplates the addon can see: %d (protected ones are not listed)."):format(#plates))
  for i, plate in ipairs(plates) do
    if i > 6 then break end
    local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    local ov = overlays[plate]
    local name = unit and Readable(UnitName(unit)) or "?"
    local st = unit and UnitThreatSituation("player", unit)
    local shown = {}
    if ov then for k, t in pairs(ov.icons) do if t:IsShown() then shown[#shown + 1] = k end end end
    P(("%s %s: threat %s, overlay %s, icons shown: %s"):format(tostring(unit), tostring(name),
      st == nil and "none" or (Readable(st) and tostring(st) or "secret"),
      ov and (ov.lastMode or "made") or "not made", #shown > 0 and table.concat(shown, ",") or "none"))
    local bm = BlizzMarker(plate)
    P(("  raid marker: %s (Blizzard marker frame %s, above = %s, put back %d times, name text %s)"):format(
      ov and ov.markerMode or "-", bm and "found" or "not found", bm and tostring(bm.lumenAbove) or "-",
      bm and bm.lumenFixes or 0, PlateName(plate) and "found" or "not found"))
    P("  marker found via: " .. tostring(plate.lumenMarkerHow) .. (ns.npMarkerError and (", last error: " .. tostring(ns.npMarkerError):sub(1, 120)) or ""))
    if ov then
      local ic = ov.icons.aggro
      local function N(f, m) local ok, v = pcall(f[m], f) return ok and Readable(v) end
      local function F(v) return type(v) == "number" and ("%.2f"):format(v) or tostring(v) end
      P(("  visible: plate %s, unitframe %s, overlay %s, icon %s; alpha: plate %s, overlay %s, icon %s"):format(
        tostring(plate:IsVisible()), tostring(plate.UnitFrame and plate.UnitFrame:IsVisible()),
        tostring(ov:IsVisible()), tostring(ic:IsVisible()),
        F(N(plate, "GetEffectiveAlpha")), F(N(ov, "GetEffectiveAlpha")), F(N(ic, "GetEffectiveAlpha"))))
      -- Test square: a bright 5-second marker in the middle of the overlay.
      if not ov.test then
        ov.test = ov:CreateTexture(nil, "OVERLAY")
        ov.test:SetColorTexture(1, 0, 1, 0.9)
        ov.test:SetSize(16, 16)
        ov.test:SetPoint("CENTER")
      end
      ov.test:Show()
      C_Timer.After(5, function() ov.test:Hide() end)
      P("  A pink square shows on that nameplate for 5 seconds. Tell me if you see it.")
    end
  end
end

---------------------------------------------------------------------------
-- Preview: three mock nameplates near the top of the screen, one per level.
---------------------------------------------------------------------------
local mock
local MOCK_TEXT = { aggro = "Attacking you", medium = "About to pull (your threat > tank)", low = "Low threat" }
function ns.PreviewNameplates()
  if not mock then
    mock = CreateFrame("Frame", nil, UIParent)
    mock:SetSize(150, 120)
    mock:SetPoint("TOP", UIParent, "TOP", 0, -140)
    mock:SetFrameStrata("HIGH")
    mock.plates = {}
    for i, lv in ipairs(LEVELS) do
      local bar = CreateFrame("StatusBar", nil, mock)
      bar:SetSize(120, 10)
      bar:SetPoint("TOP", mock, "TOP", 0, -(i - 1) * 40 - 16)
      bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
      bar:SetStatusBarColor(0.85, 0.15, 0.1)
      bar:SetMinMaxValues(0, 1)
      bar:SetValue(0.4 + i * 0.15)
      local bg = bar:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      bg:SetColorTexture(0, 0, 0, 0.7)
      local name = bar:CreateFontString(nil, "OVERLAY", "SystemFont_NamePlate")
      name:SetPoint("BOTTOM", bar, "TOP", 0, 2)
      name:SetText(MOCK_TEXT[lv.key])
      bar.ov = CreateOverlay(bar, bar)
      bar.ov.isMock = true
      bar.ov.nameFS = name
      Restyle(bar.ov)
      bar.level = lv
      mock.plates[i] = bar
    end
    local title = ns.BumpFS(mock:CreateFontString(nil, "OVERLAY", "GameFontNormal"))
    title:SetPoint("BOTTOM", mock, "TOP", 0, 4)
    title:SetText("|cff7fd4ffLumen|r nameplate preview")
  end
  ns.SamplePreview("nameplates", function()
    for _, bar in ipairs(mock.plates) do
      local ov, lv = bar.ov, bar.level
      Restyle(ov)
      for _, other in ipairs(LEVELS) do ov.icons[other.key]:Hide() end
      ov.icons[lv.key]:SetShown(Enabled(lv.key) and true or false)
      ov.icons[lv.key]:SetAlpha(1)
      local showMarker = MarkerOn() and lv.key == "aggro"
      if showMarker then SetMarker(ov.marker, 8) end
      ov.marker:SetShown(showMarker and true or false)
      if lv.key == "aggro" and ov.pulseOn and Enabled("aggro") then ov.pulse:Play() else ov.pulse:Stop() end
    end
    mock:Show()
    return { mock }
  end, function()
    mock:Hide()
    mock:SetAlpha(1)
    for _, bar in ipairs(mock.plates) do bar.ov.pulse:Stop() end
  end)
end
