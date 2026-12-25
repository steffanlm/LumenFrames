-- Lumen Frames: target and target-of-target frames.
-- Same building blocks as the party and player frames, adapted for targets:
--  * reaction colors for NPCs (red hostile, yellow neutral, green friendly),
--    grey when tapped by someone else
--  * level colored by difficulty, with +, R or Boss for elites and rares,
--    and a gold (elite) or silver (rare) classic border
--  * enemies show your debuffs on them and their buffs (purgeable ones in blue);
--    friendly targets work like party frames (dispellable debuffs, your HoTs)
--  * cast bar under the target (secret-safe duration objects where available)
--  * compact target of target to the lower right
-- Shown and hidden by the game itself (RegisterUnitWatch), so it works in combat.
local _, ns = ...

-- Level colors the way Forever (classic XP rules) does them. The game's
-- GetCreatureDifficultyColor uses modern ranges and showed a lvl 47 mob grey
-- for a lvl 54 player, though it still gives XP (green on the nameplate).
local function GrayLevel(me)
  if me <= 5 then return 0 end
  if me <= 39 then return me - math.floor(me / 10) - 5 end
  if me <= 59 then return me - math.floor(me / 5) - 1 end
  return me - 9
end
function ns.LevelColor(lvl)
  if not lvl or lvl <= 0 then return 1, 0.1, 0.1 end -- "??": far above you
  local me = UnitLevel("player") or 1
  local d = lvl - me
  if d >= 5 then return 1, 0.1, 0.1 end
  if d >= 3 then return 1, 0.5, 0.25 end
  if d >= -2 then return 1, 0.82, 0 end
  if lvl > GrayLevel(me) then return 0.25, 0.75, 0.25 end
  return 0.5, 0.5, 0.5
end

local Readable = ns.Readable
local BAR = "Interface\\Buttons\\WHITE8x8"
local target, tot, castbar

local REACTION = {
  hostile = { 0.85, 0.20, 0.20 }, neutral = { 0.95, 0.80, 0.20 },
  friendly = { 0.25, 0.80, 0.30 }, tapped = { 0.50, 0.50, 0.50 },
}
local CLASS_BORDER = {
  elite = { "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", "+" },
  worldboss = { "Interface\\DialogFrame\\UI-DialogBox-Gold-Border", " Boss" },
  rareelite = { "Interface\\DialogFrame\\UI-DialogBox-Border", " R+" },
  rare = { "Interface\\DialogFrame\\UI-DialogBox-Border", " R" },
}

-- Blizzard's own elite/rare art around the portrait: modern atlases first,
-- the classic dragon textures as a fallback. Gold = elite/boss, silver = rare.
local ART = {
  elite = { atlas = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold" },
    tex = "Interface\\TargetingFrame\\UI-TargetingFrame-Elite" },
  rare = { atlas = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Star",
      "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare" },
    tex = "Interface\\TargetingFrame\\UI-TargetingFrame-Rare" },
  rareelite = { atlas = { "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver", "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged" },
    tex = "Interface\\TargetingFrame\\UI-TargetingFrame-Rare-Elite" },
}
ART.worldboss = ART.elite

local function FindAtlas(list)
  if not (C_Texture and C_Texture.GetAtlasInfo) then return nil end
  for _, name in ipairs(list) do
    local info = C_Texture.GetAtlasInfo(name)
    if info then return name, info.width, info.height end
  end
end

-- Returns true if the art could be shown (needs the round portrait).
local function ShowEliteArt(btn, class)
  local art, a = btn.eliteArt, ART[class or ""]
  if not a or not btn.portrait:IsShown() then art:Hide() return false end
  local tex = art.tex
  local p = btn.portrait:GetWidth() or 0
  if p <= 0 then art:Hide() return false end
  local scaleDb = ns.db.targetEliteArtScale or 1
  local atlas, w, h = FindAtlas(a.atlas)
  tex:ClearAllPoints()
  if atlas then
    -- Blizzard: 58px portrait, art TOPRIGHT 15px right of and 11px above it.
    local s = p / 58 * scaleDb
    tex:SetAtlas(atlas)
    tex:SetTexCoord(0, 1, 0, 1)
    tex:SetSize(w * s, h * s)
  else
    -- Classic 256x128 texture: keep only the dragon and portrait ring part.
    -- Its 64px portrait sits 42px from the right edge and 12px from the top.
    local s = p / 64 * scaleDb
    tex:SetTexture(a.tex)
    local left = 82 / 256 -- crop off the classic name/health area on the left
    tex:SetTexCoord(left, 232 / 256, 0, 100 / 128)
    tex:SetSize((232 - 82) * s, 100 * s)
  end
  -- Line the art up the way Blizzard's target frame does: its top-right
  -- corner sits a fixed distance from the portrait's top-right corner
  -- (58px portrait; winged art 34 right / 12 up, the others 15 / 11).
  -- The nudge sliders fine-tune from there.
  local db = ns.db
  local ox, oy
  if atlas then
    local k = p / 58 * scaleDb
    if atlas:find("Winged", 1, true) then ox, oy = 34 * k, 12 * k else ox, oy = 15 * k, 11 * k end
  else
    -- Classic texture: portrait's right edge at 167px of the 232px art, 14px from the top.
    local k = p / 64 * scaleDb
    ox, oy = 65 * k, 14 * k
  end
  tex:SetPoint("TOPRIGHT", btn.portrait, "TOPRIGHT", ox + (db.targetEliteArtX or 0), oy + (db.targetEliteArtY or 0))
  art:Show()
  return true
end

---------------------------------------------------------------------------
-- Per-update tweaks (called from UpdateAll before and after the usual work)
---------------------------------------------------------------------------
local function PreUpdate(btn)
  local unit, db = btn.unit, ns.db
  btn.hostile = Readable(UnitCanAttack("player", unit)) == true
  if btn.kind == "tot" then
    btn.textMode = nil -- its own Health tab decides
  elseif btn.hostile and db.targetEnemyText ~= "same" then
    btn.textMode = db.targetEnemyText
  else
    btn.textMode = nil
  end
end

-- Classic border around the frame (and portrait), like the player frame.
-- An elite/rare border replaces it; the dragon art sits on top of it.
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

-- Put a border box around the frame plus portrait, with the same gap on
-- every side. The portrait is taller than the frame, so top and bottom come
-- from whichever of the two is taller.
local function Around(f, btn, right, gap)
  local tall = btn
  if right ~= btn and (right:GetHeight() or 0) > (btn:GetHeight() or 0) then tall = right end
  f:ClearAllPoints()
  f:SetPoint("LEFT", btn, "LEFT", -gap, 0)
  f:SetPoint("RIGHT", right, "RIGHT", gap, 0)
  f:SetPoint("TOP", tall, "TOP", 0, gap)
  f:SetPoint("BOTTOM", tall, "BOTTOM", 0, -gap)
end
ns.TargetAround = Around

local function ApplyFrameBorder(btn, eliteBorderShown)
  local db = ns.db
  local style = BORDERS[btn.kind == "tot" and db.totBorder or db.targetBorder]
  if eliteBorderShown then style = nil end
  local b, a = btn.frameBorder, btn.aggro
  local right = (btn.portrait:IsShown() and btn.portrait) or btn
  local rOn = ns.ReactionStyle(btn) == "border"
  local rT = db.reactionBorderSize or 3
  if btn.classBorder then Around(btn.classBorder, btn, right, 7) end
  local key = tostring(style and style.edge) .. table.concat({ BorderColor(style) }, ",") .. tostring(right == btn) .. tostring(eliteBorderShown)
    .. tostring(rOn) .. rT .. "_" .. math.floor(right:GetHeight() or 0) .. "_" .. math.floor(btn:GetHeight() or 0)
  if b.key == key then return end
  b.key = key
  a:ClearAllPoints()
  -- Reaction border hugs the outside of whatever border is showing; the
  -- aggro border then moves outside the reaction border.
  local rb = btn.reactBorder
  local box, pad = btn, 1
  if style then box, pad = b, -2
  elseif eliteBorderShown and btn.classBorder then box, pad = btn.classBorder, -2 end
  rb:ClearAllPoints()
  if box == btn then
    Around(rb, btn, right, pad + rT)
  else
    rb:SetPoint("TOPLEFT", box, "TOPLEFT", -pad - rT, pad + rT)
    rb:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", pad + rT, -pad - rT)
  end
  rb:SetBackdrop({ edgeFile = BAR, edgeSize = rT })
  rb.on = rOn
  if not rOn then rb:Hide() end
  local out = rOn and (pad + rT) or 0
  if style then
    b:SetBackdrop({ edgeFile = style.edge, edgeSize = style.size })
    b:SetBackdropBorderColor(BorderColor(style))
    Around(b, btn, right, style.inset)
    b:Show()
    -- Aggro border goes outside the classic border so both stay visible.
    a:SetPoint("TOPLEFT", b, "TOPLEFT", -3 - out, 3 + out)
    a:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 3 + out, -3 - out)
    a:SetFrameLevel(b:GetFrameLevel() + 1)
    rb:SetFrameLevel(b:GetFrameLevel() + 1)
  else
    b:Hide()
    local src = eliteBorderShown and btn.classBorder
    if src then
      a:SetPoint("TOPLEFT", src, "TOPLEFT", -3 - out, 3 + out)
      a:SetPoint("BOTTOMRIGHT", src, "BOTTOMRIGHT", 3 + out, -3 - out)
      a:SetFrameLevel(src:GetFrameLevel() + 1)
      rb:SetFrameLevel(src:GetFrameLevel() + 1)
    else
      Around(a, btn, right, 4 + out)
      a:SetFrameLevel(btn.health:GetFrameLevel() + 3)
      rb:SetFrameLevel(btn.health:GetFrameLevel() + 3)
    end
  end
end
-- Reaction color around the whole frame: friendly green, neutral yellow,
-- unfriendly orange, hostile red. Hidden if the game keeps it secret.
local function ReactionKey(unit)
  local r = Readable(UnitReaction(unit, "player"))
  if r then
    return (r <= 2 and "hostile") or (r == 3 and "unfriendly") or (r == 4 and "neutral") or "friendly"
  end
  if Readable(UnitIsFriend("player", unit)) == true then return "friendly" end
  if Readable(UnitCanAttack("player", unit)) == true then return "hostile" end
end
-- How friendly / hostile is shown: "band" (colored band behind the name,
-- fading out, like Blizzard's classic target frame), "name" (name text in
-- the reaction color), "border" (colored border around the frame), "none".
function ns.ReactionStyle(btn)
  local db = ns.db
  local s = db[btn.kind == "tot" and "totReactionStyle" or "targetReactionStyle"]
  if s == nil then -- older settings: the on/off border switch
    local on = db[btn.kind == "tot" and "totReactionBorder" or "targetReactionBorder"]
    s = (on == false) and "none" or "band"
  end
  return s
end

local function UpdateReactionBorder(btn)
  local rb = btn.reactBorder
  if not rb then return end
  local style = ns.ReactionStyle(btn)
  local key = btn.unit and UnitExists(btn.unit) and ReactionKey(btn.unit)
  local c = key and ns.db["reactColor_" .. key]
  local r, g, b
  if c then r, g, b = ns.Soften(c.r, c.g, c.b) end
  if c and style == "border" and rb.on then
    rb:SetBackdropBorderColor(r, g, b, ns.db.reactionBorderAlpha or 1)
    rb:Show()
  else
    rb:Hide()
  end
  local band = btn.reactBand
  if band then
    if c and style == "band" then
      local a = ns.db.reactionBandAlpha or 0.85
      band:ClearAllPoints()
      band:SetPoint("LEFT", btn.health, "LEFT", 0, 0)
      band:SetPoint("RIGHT", btn.health, "RIGHT", 0, 0)
      band:SetPoint("TOP", btn.name, "TOP", 0, 3)
      band:SetPoint("BOTTOM", btn.name, "BOTTOM", 0, -3)
      band:SetColorTexture(1, 1, 1, 1)
      if band.SetGradient and CreateColor then
        band:SetGradient("HORIZONTAL", CreateColor(r, g, b, a), CreateColor(r, g, b, 0))
      else
        band:SetColorTexture(r, g, b, a * 0.6)
      end
      band:Show()
    else
      band:Hide()
    end
  end
  if c and style == "name" then btn.name:SetTextColor(r, g, b) end
end

ns.ApplyTargetBorders = function()
  for _, f in ipairs(ns.extraFrames) do
    if f.frameBorder then
      f.frameBorder.key = nil
      ApplyFrameBorder(f, f.classBorder:IsShown())
      UpdateReactionBorder(f)
    end
  end
end

-- Small class icon for player targets (target frame only).
local function LayoutClassIcon(btn)
  local ic, db = btn.targetClass, ns.db
  if not ic then return end
  local size = db.targetClassIconSize or 18
  ic:SetSize(size, size)
  ic:ClearAllPoints()
  local pos, x, y = db.targetClassIconPos or "portrait", db.targetClassIconX or 0, db.targetClassIconY or 0
  if pos == "portrait" and not btn.portrait:IsShown() then pos = "left" end
  if pos == "portrait" then
    ic:SetPoint("CENTER", btn.portrait, "BOTTOMRIGHT", -size * 0.25 + x, size * 0.25 + y)
  elseif pos == "left" then
    ic:SetPoint("RIGHT", btn, "LEFT", -3 + x, y)
  elseif pos == "topleft" then
    ic:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", x, 2 + y)
  else -- "inside": left end of the health bar
    ic:SetPoint("LEFT", btn.overlay, "LEFT", 3 + x, y)
  end
end
ns.LayoutTargetClassIcon = function() if target then LayoutClassIcon(target) end end

local function UpdateClassIcon(btn, isPlayer)
  local ic = btn.targetClass
  if not ic then return end
  local class = ns.UnitClassToken(btn.unit)
  local coords = class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class]
  if ns.db.targetClassIcon and isPlayer and coords then
    ic.tex:SetTexCoord(unpack(coords))
    LayoutClassIcon(btn)
    ic:Show()
  else
    ic:Hide()
  end
end

-- Tap status: a mob tagged by someone outside your group gives you no loot
-- or XP. Grey bar, grey portrait and a small "Tagged" label above the frame.
local function UpdateTap(btn)
  local db, unit = ns.db, btn.unit
  local tapped = db.targetTapIndicator ~= false and unit
    and Readable(UnitIsTapDenied(unit)) == true or false
  btn.lumenTapped = tapped
  local tex = btn.portrait and btn.portrait.tex
  if tex and tex.SetDesaturated then tex:SetDesaturated(tapped and db.targetTapPortrait ~= false) end
  if tapped then btn.health:SetStatusBarColor(0.5, 0.5, 0.5) end
  local lbl = btn.tapLabel
  if tapped and db.targetTapText ~= false then
    if not lbl then
      lbl = ns.BumpFS(btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall"))
      lbl:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 2, 2)
      lbl:SetTextColor(0.75, 0.75, 0.75)
      lbl:SetText("Tagged by others")
      btn.tapLabel = lbl
    end
    lbl:Show()
  elseif lbl then
    lbl:Hide()
  end
end
ns.UpdateTap = UpdateTap

local function PostUpdate(btn)
  local unit, db = btn.unit, ns.db
  local isPlayer = Readable(UnitIsPlayer(unit))
  UpdateClassIcon(btn, isPlayer)

  -- Reaction color for NPCs (class color stays for players).
  if db.healthColorMode == "class" and db.targetReaction and isPlayer == false then
    local c
    if Readable(UnitIsTapDenied(unit)) then
      c = REACTION.tapped
    else
      local r = Readable(UnitReaction(unit, "player"))
      if r then c = (r <= 3 and REACTION.hostile) or (r == 4 and REACTION.neutral) or REACTION.friendly end
    end
    if c then btn.health:SetStatusBarColor(c[1], c[2], c[3]) end
  end
  UpdateTap(btn)

  if btn.kind == "tot" then
    ApplyFrameBorder(btn, false)
    UpdateReactionBorder(btn)
    return
  end

  -- Level: difficulty color plus elite/rare tag.
  local lvl = Readable(UnitLevel(unit))
  local class = Readable(UnitClassification(unit))
  local tag = CLASS_BORDER[class or ""]
  if ns.TDB(btn).showLevel and lvl then
    btn.level:SetText(((lvl <= 0) and "??" or lvl) .. (tag and tag[2] or ""))
    local r, g, b = ns.LevelColor(lvl)
    btn.level:SetTextColor(r, g, b)
  end

  -- Elites and rares: Blizzard's dragon art around the portrait, or a
  -- classic border (also used when the portrait is turned off).
  local b = btn.classBorder
  local dragon = db.targetEliteBorder and db.targetEliteStyle == "dragon" and tag
    and ShowEliteArt(btn, class)
  if not dragon then btn.eliteArt:Hide() end
  if db.targetEliteBorder and tag and not dragon then
    b:SetBackdrop({ edgeFile = tag[1], edgeSize = 16 })
    b:SetBackdropBorderColor(1, 1, 1, 1)
    b:Show()
  else
    b:Hide()
  end
  ApplyFrameBorder(btn, b:IsShown())
  UpdateReactionBorder(btn)
end

---------------------------------------------------------------------------
-- Cast bar
---------------------------------------------------------------------------
local function CastStop(interrupted)
  if not castbar then return end
  castbar:SetScript("OnUpdate", nil)
  if interrupted and castbar:IsShown() then
    castbar:SetStatusBarColor(0.8, 0.1, 0.1)
    castbar.text:SetText(INTERRUPTED or "Interrupted")
    castbar.time:SetText("")
    C_Timer.After(0.6, function() if castbar.stoppedAt then castbar:Hide() end end)
    castbar.stoppedAt = GetTime()
  else
    castbar:Hide()
  end
end

local function CastStart()
  if not castbar or not ns.db.targetCastbar then return end
  local unit = "target"
  local channel = false
  local name, text, tex, startMS, endMS, _, _, notInt = UnitCastingInfo(unit)
  if not name then
    name, text, tex, startMS, endMS, _, notInt = UnitChannelInfo(unit)
    channel = name ~= nil
  end
  if not name then CastStop() return end
  castbar.stoppedAt = nil
  castbar.icon:SetTexture(tex)
  castbar.text:SetText(text or name)
  if Readable(notInt) == true then
    castbar:SetStatusBarColor(0.55, 0.55, 0.6)
  else
    castbar:SetStatusBarColor(1, 0.7, 0.1)
  end
  castbar.time:SetText("")
  castbar:SetScript("OnUpdate", nil)

  -- 12.x: duration objects drive the bar without Lua reading secret times.
  local durFn = channel and UnitChannelDuration or UnitCastingDuration
  if durFn and castbar.SetTimerDuration then
    local ok, dur = pcall(durFn, unit)
    if ok and dur then
      local dir = Enum.StatusBarTimerDirection
      local okSet = pcall(castbar.SetTimerDuration, castbar, dur, nil,
        dir and (channel and dir.RemainingTime or dir.ElapsedTime) or nil)
      if okSet then castbar:Show() return end
    end
  end
  -- Readable times: animate it ourselves.
  local s, e = Readable(startMS), Readable(endMS)
  if s and e and e > s then
    castbar:SetMinMaxValues(0, (e - s) / 1000)
    castbar:SetScript("OnUpdate", function(self)
      local now = GetTime() * 1000
      local left = math.max(e - now, 0) / 1000
      self:SetValue(channel and left or ((now - s) / 1000))
      self.time:SetFormattedText("%.1f", left)
    end)
  else
    castbar:SetMinMaxValues(0, 1)
    castbar:SetValue(1)
  end
  castbar:Show()
end

local function CreateCastbar()
  local cb = CreateFrame("StatusBar", "LumenFramesTargetCastbar", target.content)
  cb:SetStatusBarTexture(BAR)
  cb:SetFrameLevel(target.overlay:GetFrameLevel() + 3)
  local bg = cb:CreateTexture(nil, "BACKGROUND")
  bg:SetPoint("TOPLEFT", -1, 1)
  bg:SetPoint("BOTTOMRIGHT", 1, -1)
  bg:SetColorTexture(0, 0, 0, 0.85)
  cb.icon = cb:CreateTexture(nil, "ARTWORK")
  cb.icon:SetPoint("RIGHT", cb, "LEFT", -3, 0)
  cb.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  cb.text = cb:CreateFontString(nil, "OVERLAY")
  cb.text:SetFont(STANDARD_TEXT_FONT, ns.FS(10), "OUTLINE")
  cb.text:SetPoint("LEFT", 4, 0)
  cb.text:SetPoint("RIGHT", -30, 0)
  cb.text:SetJustifyH("LEFT")
  cb.text:SetWordWrap(false)
  cb.time = cb:CreateFontString(nil, "OVERLAY")
  cb.time:SetFont(STANDARD_TEXT_FONT, ns.FS(10), "OUTLINE")
  cb.time:SetPoint("RIGHT", -4, 0)
  cb:Hide()

  local ev = CreateFrame("Frame")
  ev:SetScript("OnEvent", function(_, event)
    if event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_CHANNEL_STOP"
        or event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_EMPOWER_STOP" then
      CastStop()
    elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
      CastStop(true)
    else
      CastStart()
    end
  end)
  for _, e in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
      "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
      "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_INTERRUPTIBLE",
      "UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "UNIT_SPELLCAST_EMPOWER_START", "UNIT_SPELLCAST_EMPOWER_STOP" }) do
    pcall(ev.RegisterUnitEvent, ev, e, "target")
  end
  cb.events = ev
  castbar = cb
end

local function ShowCastSample()
  castbar:SetScript("OnUpdate", nil)
  castbar:SetMinMaxValues(0, 1)
  castbar:SetValue(0.6)
  castbar:SetStatusBarColor(1, 0.7, 0.1)
  castbar.icon:SetTexture("Interface\\Icons\\Spell_Holy_FlashHeal")
  castbar.text:SetText("Lumen cast bar")
  castbar.time:SetText("1.2")
  castbar:Show()
end

local function Casting()
  return UnitCastingInfo("target") or UnitChannelInfo("target")
end

local function LayoutCastbar()
  if not castbar then return end
  local db = ns.db
  local h = db.targetCastHeight
  local x, y = db.targetCastX or 0, db.targetCastY or 0
  local top = -((db.targetEliteBorder or db.targetBorder ~= "none") and 10 or 4) + y
  castbar:ClearAllPoints()
  if (db.targetCastWidth or 0) > 0 then
    castbar:SetPoint("TOPLEFT", target, "BOTTOMLEFT", h + 4 + x, top)
    castbar:SetWidth(db.targetCastWidth)
  else -- match the frame's width
    castbar:SetPoint("TOPLEFT", target, "BOTTOMLEFT", h + 4 + x, top)
    castbar:SetPoint("TOPRIGHT", target, "BOTTOMRIGHT", x, top)
  end
  castbar:SetHeight(h)
  castbar.icon:SetSize(h, h)
  local fs = math.max(7, math.min(14, h - 3))
  castbar.text:SetFont(STANDARD_TEXT_FONT, fs, "OUTLINE")
  castbar.time:SetFont(STANDARD_TEXT_FONT, fs, "OUTLINE")
  -- Icons placed below the frame leave a fixed gap for the cast bar at its
  -- default spot; nudging the cast bar never moves the icons.
  target.extraBelow = db.targetCastbar and (h + 6) or 0
  if not db.targetCastbar then
    castbar:Hide()
  elseif not db.locked and not Casting() then
    ShowCastSample() -- unlocked: a sample bar so it can be placed
  elseif db.locked and not castbar.previewing then
    CastStart()
  end
end

function ns.LayoutTargetCastbar()
  if not target then return end
  LayoutCastbar()
  ns.RestyleButton(target)
end

function ns.ResetTargetCastbar()
  local db = ns.db
  db.targetCastX, db.targetCastY, db.targetCastWidth = 0, 0, 0
  db.targetCastHeight = ns.defaults.targetCastHeight
  ns.LayoutTargetCastbar()
  if ns.RefreshOptions then ns.RefreshOptions() end
end

---------------------------------------------------------------------------
-- Free (drag anywhere) spots for buffs and debuffs, like the player frame.
-- Saved keys: <prefix>BuffAnchorX/Y and <prefix>DebuffAnchorX/Y.
---------------------------------------------------------------------------
local function MakeAnchor(f, prefix, what, label)
  local db = ns.db
  local kx, ky = prefix .. what .. "AnchorX", prefix .. what .. "AnchorY"
  local ba = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  ba:SetSize(60, 16)
  ba:SetMovable(true)
  ba:SetClampedToScreen(true)
  ba:RegisterForDrag("LeftButton")
  ba:SetBackdrop({ bgFile = BAR })
  ba.hint = ns.BumpFS(ba:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  ba.hint:SetPoint("BOTTOMLEFT", ba, "TOPLEFT", 0, 2)
  ba.hint:SetText(label)
  ba.kx, ba.ky, ba.owner = kx, ky, f
  ba.posKey = prefix .. what .. "Pos"
  ba.defaultY = (what == "Buff") and -44 or -24
  ba:SetScript("OnDragStart", function(self) if not db.locked then self:StartMoving() end end)
  ba:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    db[kx], db[ky] = self:GetLeft(), self:GetTop()
  end)
  ba:Hide()
  return ba
end

local function UpdateAnchor(ba)
  local db = ns.db
  ba:ClearAllPoints()
  if db[ba.kx] then
    ba:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db[ba.kx], db[ba.ky])
  else
    ba:SetPoint("TOPLEFT", ba.owner, "BOTTOMLEFT", 0, ba.defaultY)
  end
  local free = db[ba.posKey] == "free"
  local unlocked = not db.locked
  ba:SetShown(free)
  ba:EnableMouse(free and unlocked)
  ba:SetBackdropColor(0.5, 0.83, 1, unlocked and 0.5 or 0)
  ba.hint:SetShown(unlocked)
end

function ns.UpdateTargetAnchors()
  if not target then return end
  for _, f in ipairs({ target, tot }) do
    UpdateAnchor(f.buffAnchor)
    UpdateAnchor(f.debuffAnchor)
  end
end

-- Back to the default spot for the chosen position: clear nudges and drags.
function ns.ResetTargetAuras(prefix, what)
  local db = ns.db
  db[prefix .. what .. "X"], db[prefix .. what .. "Y"] = 0, 0
  db[prefix .. what .. "AnchorX"], db[prefix .. what .. "AnchorY"] = false, false
  ns.UpdateTargetAnchors()
  ns.RestyleAll()
  if ns.RefreshOptions then ns.RefreshOptions() end
end

---------------------------------------------------------------------------
-- Frame creation and placement
---------------------------------------------------------------------------
local function BlizzardTargetPosition()
  local tf = TargetFrame
  if tf and tf:GetLeft() and tf:GetTop() then
    local scale = tf:GetEffectiveScale() / UIParent:GetEffectiveScale()
    return tf:GetLeft() * scale, tf:GetTop() * scale
  end
  return UIParent:GetWidth() / 2 + 120, UIParent:GetHeight() - 20
end

---------------------------------------------------------------------------
-- Raid markers: right-click the target's portrait for a row of the eight
-- markers (and "clear"). Works in combat too; in a group the game only lets
-- the leader or an assistant mark.
---------------------------------------------------------------------------
local MARKERS = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
-- Setting a marker is protected on this client ("only available to the
-- Blizzard UI"), so the row is made of secure buttons (the game's own
-- "raidtarget" action, or a /tm macro), opened by a secure right-click on
-- the portrait. That way it also works in combat.
local markerMenu
local function MarkerMenu()
  if markerMenu then return markerMenu end
  local m = CreateFrame("Frame", "LumenMarkerMenu", UIParent, "SecureHandlerBaseTemplate,BackdropTemplate")
  m:SetFrameStrata("DIALOG")
  m:SetClampedToScreen(true)
  m:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
  m:SetBackdropColor(0.05, 0.05, 0.07, 0.92)
  m:SetBackdropBorderColor(0.5, 0.83, 1, 0.8)
  local size, gap = 24, 3
  m:SetSize(9 * (size + gap) + gap, size + 2 * gap)
  m.btns = {}
  local useAction = SECURE_ACTIONS and SECURE_ACTIONS.raidtarget
  for i = 1, 9 do
    local b = CreateFrame("Button", nil, m, "SecureActionButtonTemplate")
    b:SetSize(size, size)
    b:SetPoint("LEFT", gap + (i - 1) * (size + gap), 0)
    b:RegisterForClicks("AnyUp", "AnyDown")
    local idx = i <= 8 and (9 - i) or 0 -- skull first, like the game's menu
    if useAction then
      b:SetAttribute("type", "raidtarget")
      b:SetAttribute("unit", "target")
      b:SetAttribute("action", idx > 0 and "toggle" or "clear")
      b:SetAttribute("marker", idx)
    else
      b:SetAttribute("type", "macro")
      b:SetAttribute("macrotext", "/tm " .. idx)
    end
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    if idx > 0 then
      b.tex:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. idx)
    else
      b.tex:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
    end
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetPoint("TOPLEFT", -2, 2)
    b.sel:SetPoint("BOTTOMRIGHT", 2, -2)
    b.sel:SetColorTexture(1, 0.82, 0, 0.6)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    -- Close the row after a pick (in the restricted environment, so it works in combat).
    -- Only on the button's release, so the click itself always gets through.
    SecureHandlerWrapScript(b, "OnClick", m, [[ return nil, true ]], [[ if not down then owner:Hide() end ]])
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(idx > 0 and MARKERS[idx] or "Clear marker")
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    b.idx = idx
    m.btns[i] = b
  end
  m:HookScript("OnShow", function(self)
    local cur = GetRaidTargetIndex and GetRaidTargetIndex("target")
    for _, b in ipairs(self.btns) do b.sel:SetShown(b.idx > 0 and b.idx == cur) end
  end)
  m:RegisterEvent("PLAYER_TARGET_CHANGED")
  m:SetScript("OnEvent", function(self) if not InCombatLockdown() then self:Hide() end end)
  m:Hide()
  markerMenu = m
  return m
end

local function SetupMarkerClick(f)
  local m = MarkerMenu()
  -- A secure button lying over the portrait. It's parented to the target
  -- frame (secure), not to the portrait, and follows the portrait's size.
  local o = CreateFrame("Button", "LumenMarkerOpener", f, "SecureHandlerClickTemplate")
  o:SetFrameLevel(f:GetFrameLevel() + 20)
  o:RegisterForClicks("RightButtonUp")
  o:SetFrameRef("menu", m)
  o:SetAttribute("_onclick", [[
    local m = self:GetFrameRef("menu")
    if m:IsShown() then m:Hide() return end
    if not UnitExists("target") then return end
    m:ClearAllPoints()
    m:SetPoint("BOTTOM", self, "TOP", 0, 4)
    m:Show()
    m:RegisterAutoHide(1.5)
    m:AddToAutoHide(self)
  ]])
  o:HookScript("OnEnter", function(self)
    if not UnitExists("target") then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Right-click: raid marker", 1, 0.82, 0)
    GameTooltip:Show()
  end)
  o:HookScript("OnLeave", function() GameTooltip:Hide() end)
  -- Out of combat: match the portrait (spot, size, shown) and the setting.
  local function Sync()
    if InCombatLockdown() then return end
    local p = f.portrait
    local on = ns.db and ns.db.targetMarkerMenu ~= false and p:IsShown()
    if on then
      local w, h = p:GetSize()
      o:SetSize(w or 40, h or 40)
      o:ClearAllPoints()
      o:SetPoint("LEFT", f, "RIGHT", 3, 0)
      o:Show()
    else
      o:Hide()
      m:Hide()
    end
  end
  local t = CreateFrame("Frame")
  local acc = 0
  t:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 1 then return end
    acc = 0
    ns.SafeCall("marker menu", Sync)
  end)
end

local function MakeFrame(name, unit, kind)
  local f = CreateFrame("Button", name, UIParent, "SecureUnitButtonTemplate")
  f.kind = kind
  f.realUnit = unit
  f:SetAttribute("unit", unit)
  f:SetAttribute("*type1", "target")
  f:SetAttribute("*type2", "togglemenu")
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetFrameStrata("LOW")
  local db = ns.db
  f:SetSize(kind == "tot" and db.totWidth or db.targetWidth, kind == "tot" and db.totHeight or db.targetHeight)
  f.PreUpdate, f.PostUpdate = PreUpdate, PostUpdate
  local prefix = kind == "tot" and "tot" or "target"
  local who = kind == "tot" and "Lumen ToT" or "Lumen target"
  f.buffAnchor = MakeAnchor(f, prefix, "Buff", who .. " buffs (drag)")
  f.debuffAnchor = MakeAnchor(f, prefix, "Debuff", who .. " debuffs (drag)")
  ns.SetupButton(f)
  -- Portrait on the right, like Blizzard's target frame.
  f.portraitRight = true
  f.portrait:ClearAllPoints()
  f.portrait:SetPoint("LEFT", f, "RIGHT", 3, 0)
  local border = CreateFrame("Frame", nil, f.content, "BackdropTemplate")
  Around(border, f, f.portrait, 7)
  border:SetFrameLevel(f.overlay:GetFrameLevel() + 4)
  border:Hide()
  f.classBorder = border
  local fb = CreateFrame("Frame", nil, f.content, "BackdropTemplate")
  fb:SetFrameLevel(f.overlay:GetFrameLevel() + 4)
  fb:Hide()
  f.frameBorder = fb
  local rb = CreateFrame("Frame", nil, f.content, "BackdropTemplate")
  ns.RoundBorder(rb)
  rb:Hide()
  f.reactBorder = rb
  f.reactBand = f.overlay:CreateTexture(nil, "BACKGROUND", nil, 1)
  f.reactBand:Hide()
  local art = CreateFrame("Frame", nil, f.content)
  art:SetAllPoints(f.portrait)
  art:SetFrameLevel(f.overlay:GetFrameLevel() + 5)
  art.tex = art:CreateTexture(nil, "OVERLAY")
  art:Hide()
  f.eliteArt = art
  if kind == "target" then
    local ic = CreateFrame("Frame", nil, f.content)
    ic:SetFrameLevel(f.overlay:GetFrameLevel() + 7)
    ic.tex = ic:CreateTexture(nil, "OVERLAY")
    ic.tex:SetAllPoints()
    ic.tex:SetTexture("Interface\\TargetingFrame\\UI-Classes-Circles")
    ic:Hide()
    f.targetClass = ic
    SetupMarkerClick(f)
  end
  f.dragHint = ns.BumpFS(f.overlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  f.dragHint:SetPoint("BOTTOM", f, "TOP", 0, 2)
  f.dragHint:SetText(kind == "tot" and "Lumen target of target (drag)" or "Lumen target (drag)")
  f.dragHint:Hide()
  ns.extraFrames[#ns.extraFrames + 1] = f
  return f
end

local function PlaceTarget()
  local db = ns.db
  if not db.targetX then db.targetX, db.targetY = BlizzardTargetPosition() end
  target:ClearAllPoints()
  target:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.targetX, db.targetY)
  tot:ClearAllPoints()
  if db.totX then
    tot:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", db.totX, db.totY)
  else
    -- Secure frames should only anchor to secure frames, so offset past the
    -- portrait instead of anchoring to it.
    local px = target.portrait:IsShown() and (db.targetHeight + 9) or 0
    tot:SetPoint("TOPLEFT", target, "BOTTOMRIGHT", px + 4, 6)
  end
end

-- Unlocked: show both frames with you as a stand-in so they can be placed.
-- Locked: the game shows them only when you have a target.
local function ApplyWatch()
  local db = ns.db
  for _, f in ipairs({ target, tot }) do
    local wanted = (f == target) or db.showToT
    if not wanted then
      UnregisterUnitWatch(f)
      f:Hide()
    elseif not db.locked then
      UnregisterUnitWatch(f)
      f:SetAttribute("unit", "player")
      f:Show()
    else
      f:SetAttribute("unit", f.realUnit)
      RegisterUnitWatch(f)
    end
    f.dragHint:SetShown(not db.locked and wanted)
  end
  ns.UpdateTargetAnchors()
  LayoutCastbar()
end

function ns.ApplyTargetLayout()
  if not target then return end
  ns.AfterCombat("targetLayout", function()
    local db = ns.db
    target:SetSize(db.targetWidth, db.targetHeight)
    tot:SetSize(db.totWidth, db.totHeight)
    ns.RestyleButton(target)
    ns.RestyleButton(tot)
    if target.unit then ns.UpdateAll(target) end
    ns.RestyleButton(target) -- again, now the portrait's visibility is known
    LayoutCastbar()
    ns.RestyleButton(target)
    PlaceTarget()
    ApplyWatch()
  end)
end

function ns.ApplyTargetLock()
  if not target then return end
  ns.AfterCombat("targetWatch", ApplyWatch)
end

function ns.ResetTargetPosition(which)
  local db = ns.db
  if which ~= "tot" then db.targetX, db.targetY = false, false end
  db.totX, db.totY = false, false
  ns.ApplyTargetLayout()
end

function ns.CreateTargetFrames()
  if target then return end
  local db = ns.db
  if not db.targetX then db.targetX, db.targetY = BlizzardTargetPosition() end
  target = MakeFrame("LumenFramesTarget", "target", "target")
  tot = MakeFrame("LumenFramesTargetTarget", "targettarget", "tot")
  ns.targetFrame, ns.totFrame = target, tot
  CreateCastbar()

  target:SetScript("OnDragStart", function(self)
    if not db.locked and not InCombatLockdown() then self:StartMoving() end
  end)
  target:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    db.targetX, db.targetY = self:GetLeft(), self:GetTop()
    ns.ApplyTargetLayout()
  end)
  tot:SetScript("OnDragStart", function(self)
    if not db.locked and not InCombatLockdown() then self:StartMoving() end
  end)
  tot:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    db.totX, db.totY = self:GetLeft(), self:GetTop()
    ns.ApplyTargetLayout()
  end)

  -- Target changes: no unit event covers these, so refresh on the game event.
  local ev = CreateFrame("Frame")
  ev:RegisterEvent("PLAYER_TARGET_CHANGED")
  pcall(ev.RegisterUnitEvent, ev, "UNIT_TARGET", "target")
  pcall(ev.RegisterUnitEvent, ev, "UNIT_FACTION", "target")
  pcall(ev.RegisterUnitEvent, ev, "UNIT_CLASSIFICATION_CHANGED", "target")
  ev:SetScript("OnEvent", function(_, event)
    if target.unit and target:IsShown() then ns.UpdateAll(target) end
    if tot.unit and tot:IsShown() then ns.UpdateAll(tot) end
    if event == "PLAYER_TARGET_CHANGED" then CastStart() end
  end)
  -- Target of target has no events of its own: poll while it's shown.
  local t = 0
  tot:HookScript("OnUpdate", function(self, dt)
    t = t + dt
    if t < 0.3 then return end
    t = 0
    if self.unit then ns.UpdateAll(self) end
  end)

  ns.SafeCall("target frame layout", function()
    ns.ApplyTargetLayout()
  end)
end

---------------------------------------------------------------------------
-- Settings preview: after a target setting changes, show the frames (with
-- you as a stand-in if you have no target), sample buffs/debuffs and a
-- sample cast bar for 5 seconds, then fade out. Showing a secure frame
-- with no target is only possible out of combat; in combat only the parts
-- already on screen get samples.
---------------------------------------------------------------------------
function ns.PreviewTarget()
  if not target then return end
  local db = ns.db
  ns.SamplePreview("target", function()
    local regions = {}
    for _, f in ipairs({ target, tot }) do
      local wanted = (f == target) or db.showToT
      if wanted and db.locked and not InCombatLockdown() and not UnitExists(f.realUnit) then
        UnregisterUnitWatch(f)
        f:SetAttribute("unit", "player")
        f:Show()
        f.previewing = true
        regions[#regions + 1] = f
      end
      if f:IsShown() then
        local icons = ns.ShowSampleAuras(f)
        if not f.previewing then
          for _, icon in ipairs(icons) do regions[#regions + 1] = icon end
        end
      end
    end
    if db.targetCastbar and castbar and target:IsShown() and not Casting() then
      castbar.previewing = true
      ShowCastSample()
      if not target.previewing then regions[#regions + 1] = castbar end
    end
    return regions
  end, function(regs)
    if castbar then
      castbar.previewing = nil
      castbar:SetAlpha(1)
      if db.locked then CastStart() end
    end
    for _, r in ipairs(regs) do if r.cd then r:Hide() r:SetAlpha(1) end end
    for _, f in ipairs({ target, tot }) do
      if f.previewing then
        -- Back to "show only with a target"; the frame stays invisible
        -- until that can be applied (after combat).
        ns.AfterCombat("targetPreview" .. f.kind, function()
          f.previewing = nil
          ApplyWatch()
          f:SetAlpha(1)
        end)
      elseif f.unit and f:IsShown() then
        ns.UpdateAll(f)
      end
    end
  end)
end
