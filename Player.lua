-- Lumen Frames: standalone player frame, placed where Blizzard's player frame
-- sits (top left). Same look and features as the party frames, plus a power bar.
local _, ns = ...

local BAR = "Interface\\Buttons\\WHITE8x8"
local function Readable(v) if ns.Readable then return ns.Readable(v) end return v end
local plate
local UpdateBuffAnchor -- defined below; declared here so earlier functions can call it

-- Where Blizzard's player frame is, in UIParent coordinates (top-left corner).
local function BlizzardPlayerPosition()
  local pf = PlayerFrame
  if pf and pf:GetLeft() and pf:GetTop() then
    local scale = pf:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return pf:GetLeft() * scale, pf:GetTop() * scale
  end
  return 20, UIParent:GetHeight() - 20
end

local function Place()
  local db = ns.db
  local sw, sh = UIParent:GetWidth(), UIParent:GetHeight()
  if not db.playerX or db.playerX < -50 or db.playerX > sw - 20 or db.playerY < 20 or db.playerY > sh + 50 then
    db.playerX, db.playerY = BlizzardPlayerPosition()
  end
  -- Leave room for the round portrait, which sits to the left of the frame.
  local offset = (db.playerPortrait ~= "none") and (db.playerHeight + 9) or 0
  plate:ClearAllPoints()
  plate:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.playerX + offset, db.playerY)
end

-- Classic-style border around the player frame (and its portrait).
local BORDERS = {
  gold    = { edge = "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", size = 16, inset = 7 },
  stone   = { edge = "Interface\\DialogFrame\\UI-DialogBox-Border", size = 16, inset = 7 },
  tooltip = { edge = "Interface\\Tooltips\\UI-Tooltip-Border", size = 14, inset = 5 },
  -- Thin gold line, the same color as the level and class circles.
  goldline = { edge = "Interface\\Buttons\\WHITE8x8", size = 2, inset = 3, tinted = true },
}
local function BorderColor(style)
  if style and style.tinted then
    local c = ns.db.levelBadgeBorderColor or { r = 0.85, g = 0.7, b = 0.3 }
    return c.r, c.g, c.b, 1
  end
  return 1, 1, 1, 1
end

-- Box around portrait + frame with the same gap on every side. The portrait
-- is taller than the frame, so top and bottom come from the taller one.
local function Around(f, gap)
  local left = plate.portrait:IsShown() and plate.portrait or plate
  local tall = plate
  if left ~= plate and (left:GetHeight() or 0) > (plate:GetHeight() or 0) then tall = left end
  f:ClearAllPoints()
  f:SetPoint("LEFT", left, "LEFT", -gap, 0)
  f:SetPoint("RIGHT", plate, "RIGHT", gap, 0)
  f:SetPoint("TOP", tall, "TOP", 0, gap)
  f:SetPoint("BOTTOM", tall, "BOTTOM", 0, -gap)
end

-- Aggro border wraps everything: outside the classic border if there is one,
-- otherwise around the frame and portrait.
local function PlaceAggro(style)
  local a = plate.aggro
  if style then
    a:ClearAllPoints()
    a:SetPoint("TOPLEFT", plate.classicBorder, "TOPLEFT", -3, 3)
    a:SetPoint("BOTTOMRIGHT", plate.classicBorder, "BOTTOMRIGHT", 3, -3)
  else
    Around(a, 4)
  end
  if not a.thick then -- once only: SetBackdrop resets the color
    a:SetBackdrop({ edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 3 })
    a:SetBackdropBorderColor(1, 0.1, 0.1, 1)
    a.thick = true
  end
  a:SetFrameLevel(plate.classicBorder:GetFrameLevel() + 1)
end

local function UpdateBorder()
  local style = BORDERS[ns.db.playerBorder]
  local b = plate.classicBorder
  PlaceAggro(style)
  if not style then
    b:Hide()
    if ns.UpdateCombatIcon then ns.UpdateCombatIcon() end
    return
  end
  b:SetBackdrop({ edgeFile = style.edge, edgeSize = style.size })
  b:SetBackdropBorderColor(BorderColor(style))
  Around(b, style.inset)
  b:Show()
  if ns.UpdateCombatIcon then ns.UpdateCombatIcon() end
end
ns.UpdatePlayerBorder = function() if plate then UpdateBorder() end end

-- Optional detached health bar: its own movable box, e.g. under your character.
local function UpdateHealthHolder()
  local db, h = ns.db, plate.healthHolder
  if db.playerHealthDetached then
    h:SetSize(db.detachedWidth, db.detachedHeight)
    h:ClearAllPoints()
    if db.detachedX then
      h:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.detachedX, db.detachedY)
    else
      h:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
    end
    h:Show()
  else
    h:Hide()
  end
  h.hint:SetShown(not db.locked)
  h:EnableMouse(not db.locked)
  UpdateBuffAnchor()
end
local function UpdateAnchor(ba, free, defaultY)
  local db = ns.db
  ba:ClearAllPoints()
  if db[ba.kx] then
    ba:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db[ba.kx], db[ba.ky])
  else
    ba:SetPoint("CENTER", UIParent, "CENTER", 0, defaultY)
  end
  local unlocked = not db.locked
  ba:SetShown(free)
  ba:EnableMouse(free and unlocked)
  ba:SetBackdropColor(0.5, 0.83, 1, unlocked and 0.5 or 0)
  ba.hint:SetShown(unlocked)
end

function UpdateBuffAnchor()
  UpdateAnchor(plate.buffAnchor, ns.db.playerBuffPos == "free", -230)
  UpdateAnchor(plate.debuffAnchor, ns.db.playerDebuffPos == "free", -270)
end

ns.UpdateHealthHolder = function() if plate then UpdateHealthHolder() end end

local function ApplyPlayerSize()
  plate:SetSize(ns.db.playerWidth, ns.db.playerHeight)
  UpdateHealthHolder()
  ns.RestyleButton(plate)
  ns.UpdateAll(plate)
  ns.RestyleButton(plate) -- again, now the portrait's visibility is known
  UpdateBorder()
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
function ns.ApplyPlayerLayout()
  if not plate then return end
  ns.AfterCombat("playerLayout", function()
    ApplyPlayerSize()
    Place()
  end)
end

function ns.ApplyPlayerLock()
  if not plate then return end
  plate.dragHint:SetShown(not ns.db.locked)
  UpdateHealthHolder()
end

function ns.CreatePlayerPlate()
  if plate then return end
  local db = ns.db

  -- Read Blizzard's position before it gets hidden.
  if not db.playerX then db.playerX, db.playerY = BlizzardPlayerPosition() end

  plate = CreateFrame("Button", "LumenFramesPlayer", UIParent, "SecureUnitButtonTemplate")
  ns.playerPlate = plate
  plate:SetAttribute("unit", "player")
  plate:SetAttribute("*type1", "target")
  plate:SetAttribute("*type2", "togglemenu")
  plate:SetMovable(true)
  plate:SetClampedToScreen(true)
  plate:RegisterForDrag("LeftButton")
  plate:SetFrameStrata("LOW")
  plate:SetSize(db.playerWidth, db.playerHeight)

  plate.isPlayer = true
  plate.kind = "player" -- its own settings (Player pages in /lumen)
  ns.SetupButton(plate)

  -- Slightly larger text than the party frames.
  plate.name:SetTextColor(1, 1, 1)

  local holder = CreateFrame("Frame", "LumenFramesPlayerHealth", UIParent)
  holder:SetFrameStrata("LOW")
  holder:SetMovable(true)
  holder:SetClampedToScreen(true)
  holder:RegisterForDrag("LeftButton")
  local hbg = holder:CreateTexture(nil, "BACKGROUND")
  hbg:SetAllPoints()
  hbg:SetColorTexture(0, 0, 0, 1)
  holder.hint = ns.BumpFS(holder:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  holder.hint:SetPoint("BOTTOM", holder, "TOP", 0, 2)
  holder.hint:SetText("Lumen health bar (drag)")
  holder:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
  holder:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    db.detachedX, db.detachedY = self:GetCenter()
    UpdateHealthHolder()
  end)
  holder:Hide()
  plate.healthHolder = holder

  -- Movable anchors for the "Free (drag anywhere)" buff and debuff positions.
  local function MakeAnchor(name, label, kx, ky)
    local ba = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    ba:SetSize(60, 16)
    ba:SetMovable(true)
    ba:SetClampedToScreen(true)
    ba:RegisterForDrag("LeftButton")
    ba:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8" })
    ba.hint = ns.BumpFS(ba:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
    ba.hint:SetPoint("BOTTOMLEFT", ba, "TOPLEFT", 0, 2)
    ba.hint:SetText(label)
    ba.kx, ba.ky = kx, ky
    ba:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
    ba:SetScript("OnDragStop", function(self)
      self:StopMovingOrSizing()
      db[kx], db[ky] = self:GetLeft(), self:GetTop()
    end)
    return ba
  end
  plate.buffAnchor = MakeAnchor("LumenFramesPlayerBuffs", "Lumen buffs (drag)", "buffAnchorX", "buffAnchorY")
  plate.debuffAnchor = MakeAnchor("LumenFramesPlayerDebuffs", "Lumen debuffs (drag)", "debuffAnchorX", "debuffAnchorY")

  local border = CreateFrame("Frame", nil, plate.content, "BackdropTemplate")
  border:SetFrameLevel(plate.overlay:GetFrameLevel() + 4)
  plate.classicBorder = border

  -- In-combat icon (crossed swords) on the frame's upper-left corner.
  local cf = CreateFrame("Frame", nil, plate.content)
  cf:SetFrameLevel(plate.overlay:GetFrameLevel() + 8)
  cf.tex = cf:CreateTexture(nil, "OVERLAY")
  cf.tex:SetAllPoints()
  cf.tex:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
  cf.tex:SetTexCoord(0.5, 1, 0, 0.484375)
  local pulse = cf:CreateAnimationGroup()
  pulse:SetLooping("BOUNCE")
  local fade = pulse:CreateAnimation("Alpha")
  fade:SetFromAlpha(1)
  fade:SetToAlpha(0.55)
  fade:SetDuration(0.6)
  cf.pulse = pulse
  cf:Hide()
  plate.combatIcon = cf
  function ns.UpdateCombatIcon()
    -- Also shown while /lumen is open, so you can see where it sits.
    local cfg = _G.LumenFramesConfig
    local on = db.playerCombatIcon and (InCombatLockdown() or UnitAffectingCombat("player")
      or (cfg and cfg:IsShown()))
    local size = db.playerCombatIconSize or 18
    cf:SetSize(size, size)
    cf:ClearAllPoints()
    -- Corner of the whole player frame: the classic border if shown, else
    -- the box around portrait + bars.
    local x, y = db.playerCombatIconX or 0, db.playerCombatIconY or 0
    local b = plate.classicBorder
    if b and b:IsShown() then
      cf:SetPoint("CENTER", b, "TOPLEFT", 5 + x, -5 + y)
    else
      plate.outerBox = plate.outerBox or CreateFrame("Frame", nil, plate)
      Around(plate.outerBox, 0)
      cf:SetPoint("CENTER", plate.outerBox, "TOPLEFT", 2 + x, -2 + y)
    end
    if on then
      cf:Show()
      if db.playerCombatIconPulse ~= false then pulse:Play() else pulse:Stop() cf:SetAlpha(1) end
    else
      pulse:Stop()
      cf:Hide()
    end
  end
  -- Hidden frames still get events, but keep the listener separate anyway.
  local ev = CreateFrame("Frame", nil, plate)
  ev:RegisterEvent("PLAYER_REGEN_DISABLED")
  ev:RegisterEvent("PLAYER_REGEN_ENABLED")
  ev:RegisterEvent("PLAYER_ENTERING_WORLD")
  ev:SetScript("OnEvent", function() ns.UpdateCombatIcon() end)
  ns.UpdateCombatIcon()

  -- Resting "Zzz" (inn or city). Drag it anywhere on/around the frame while
  -- frames are unlocked; its spot is kept relative to the frame's top-left.
  local rf = CreateFrame("Frame", nil, plate.content)
  rf:SetFrameLevel(plate.overlay:GetFrameLevel() + 8)
  rf:SetMovable(true)
  rf:SetClampedToScreen(true)
  rf:RegisterForDrag("LeftButton")
  rf.tex = rf:CreateTexture(nil, "OVERLAY")
  rf.tex:SetAllPoints()
  rf.tex:SetTexture("Interface\\CharacterFrame\\UI-StateIcon")
  rf.tex:SetTexCoord(0, 0.5, 0, 0.421875)
  rf.hint = rf:CreateTexture(nil, "BACKGROUND")
  rf.hint:SetAllPoints()
  rf.hint:SetColorTexture(0.5, 0.83, 1, 0.3)
  local rpulse = rf:CreateAnimationGroup()
  rpulse:SetLooping("BOUNCE")
  local rfade = rpulse:CreateAnimation("Alpha")
  rfade:SetFromAlpha(1)
  rfade:SetToAlpha(0.45)
  rfade:SetDuration(1.2)
  rf:Hide()
  plate.restIcon = rf
  local function RestAnchor()
    local b = plate.classicBorder
    if b and b:IsShown() then return b end
    plate.outerBox = plate.outerBox or CreateFrame("Frame", nil, plate)
    Around(plate.outerBox, 0)
    return plate.outerBox
  end
  rf:SetScript("OnDragStart", function(self)
    if db.locked or InCombatLockdown() then return end
    self:StartMoving()
  end)
  rf:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local a = RestAnchor()
    local cx, cy = self:GetCenter()
    local al, at = a:GetLeft(), a:GetTop()
    if cx and al then
      local s = self:GetEffectiveScale() / a:GetEffectiveScale()
      db.playerRestIconX = math.floor(cx * s - al + 0.5)
      db.playerRestIconY = math.floor(cy * s - at + 0.5)
    end
    ns.UpdateRestIcon()
  end)
  function ns.UpdateRestIcon()
    local cfg = _G.LumenFramesConfig
    local unlocked = not db.locked
    local resting = IsResting and Readable(IsResting())
    local on = db.playerRestIcon ~= false and (resting or unlocked or (cfg and cfg:IsShown()))
    local size = db.playerRestIconSize or 20
    rf:SetSize(size, size)
    if not rf:IsDragging() then
      rf:ClearAllPoints()
      local a = RestAnchor()
      local x, y = db.playerRestIconX, db.playerRestIconY
      if x and y then
        rf:SetPoint("CENTER", a, "TOPLEFT", x, y)
      else
        rf:SetPoint("CENTER", a, "TOPRIGHT", -6, -4) -- default: upper right corner
      end
    end
    rf:EnableMouse(unlocked and on and true or false)
    rf.hint:SetShown(unlocked)
    if on then
      rf:Show()
      if resting and db.playerRestIconPulse ~= false then rpulse:Play() else rpulse:Stop() rf:SetAlpha(resting and 1 or 0.6) end
    else
      rpulse:Stop()
      rf:Hide()
    end
  end
  local rev = CreateFrame("Frame", nil, plate)
  rev:RegisterEvent("PLAYER_UPDATE_RESTING")
  rev:RegisterEvent("PLAYER_ENTERING_WORLD")
  rev:SetScript("OnEvent", function() ns.UpdateRestIcon() end)
  if ns.ApplyLock then hooksecurefunc(ns, "ApplyLock", function() ns.UpdateRestIcon() end) end
  hooksecurefunc(ns, "UpdateCombatIcon", function() ns.UpdateRestIcon() end)
  ns.UpdateRestIcon()

  -- Drag to move while frames are unlocked (/lumen unlock).
  local hint = ns.BumpFS(plate.overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  hint:SetPoint("BOTTOM", plate, "TOP", 0, 2)
  hint:SetText("Lumen player frame (drag)")
  plate.dragHint = hint
  plate:SetScript("OnDragStart", function(self)
    if not db.locked and not InCombatLockdown() then self:StartMoving() end
  end)
  plate:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local offset = (db.playerPortrait ~= "none") and (db.playerHeight + 9) or 0
    db.playerX, db.playerY = self:GetLeft() - offset, self:GetTop()
    Place()
  end)

  -- Position and show first, so a problem in styling can't leave it invisible.
  ns.SafeCall("player frame position", Place)
  plate:Show()
  ns.SafeCall("player frame layout", ApplyPlayerSize)
  ns.SafeCall("player frame position", Place)
  ns.SafeCall("player frame lock", ns.ApplyPlayerLock)
end

function ns.DebugPlayer()
  local db = ns.db
  ns.Print(("player frame: enabled=%s created=%s"):format(tostring(db.hidePlayerFrame), tostring(plate ~= nil)))
  if not plate then return end
  local l, t = plate:GetLeft(), plate:GetTop()
  ns.Print(("  shown=%s visible=%s alpha=%.2f size=%dx%d pos=%s,%s saved=%s,%s"):format(
    tostring(plate:IsShown()), tostring(plate:IsVisible()), plate:GetEffectiveAlpha(),
    plate:GetWidth(), plate:GetHeight(), tostring(l and floor(l)), tostring(t and floor(t)),
    tostring(db.playerX), tostring(db.playerY)))
end
