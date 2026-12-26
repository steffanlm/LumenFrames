-- Lumen Frames: core, saved settings, events, slash commands.
local ADDON, ns = ...
ns.name = ADDON
ns.BUILD = "2026-12-26 gap-1"

---------------------------------------------------------------------------
-- Secret-value helpers (Midnight 12.x)
-- In combat many unit/aura values are "secret": we may pass them straight to
-- widgets (StatusBar:SetValue, FontString:SetText, Texture:SetTexture with a
-- fileID) but must never compare, do math on, or index tables with them.
---------------------------------------------------------------------------
local issecretvalue = issecretvalue

-- Is this a spell you know (any rank)? By id, else by name. Used to tell
-- your own buffs from others': Forever marked a shaman's Maelstrom Weapon
-- as "from player" (2026-12-25), so the caster flag alone isn't enough.
local POM_AURA = { [41635] = true, [33076] = true, [225275] = true, [48110] = true, [48111] = true, [48112] = true, [48113] = true }
function ns.KnownSpell(id, name)
  if type(id) == "number" then
    if POM_AURA[id] then return true end
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    if IsSpellKnown and IsSpellKnown(id) then return true end
  end
  if type(name) == "string" and C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, name)
    local sid = ok and info and ns.Readable(info.spellID)
    if type(sid) == "number" and IsPlayerSpell and IsPlayerSpell(sid) then return true end
  end
  return false
end

function ns.IsSecret(v)
  return issecretvalue ~= nil and issecretvalue(v) or false
end

-- Returns v only when it is safe to inspect in Lua, else nil.
function ns.Readable(v)
  if v == nil or ns.IsSecret(v) then return nil end
  return v
end

-- Class token ("PRIEST") for a unit, or nil if the game hides it.
function ns.UnitClassToken(unit)
  local ok, _, class = pcall(UnitClass, unit)
  class = ok and ns.Readable(class)
  if not class and UnitClassBase then
    local ok2, base = pcall(UnitClassBase, unit)
    class = ok2 and ns.Readable(base)
  end
  return class or nil
end

-- r, g, b class color, or nil.
function ns.ClassColor(class)
  if not class then return nil end
  local c = (CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
  if not c and C_ClassColor and C_ClassColor.GetClassColor then
    local ok, cc = pcall(C_ClassColor.GetClassColor, class)
    if ok then c = cc end
  end
  if c then return c.r, c.g, c.b end
end

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------
ns.defaults = {
  point = "LEFT", relPoint = "LEFT", x = 320, y = 0,
  width = 130, height = 54, spacing = 4,
  orientation = "vertical",    -- "vertical" or "horizontal"
  locked = true,
  showPlayer = true,
  hideBlizzard = true,
  hidePlayerFrame = true,      -- Lumen player frame replaces Blizzard's, in the same spot
  playerWidth = 230, playerHeight = 62,
  playerPower = true,          -- mana/power bar under the player frame
  playerPowerHeight = 7,
  playerHealthDetached = false, -- player health bar in its own movable box
  detachedWidth = 260, detachedHeight = 22,
  detachedX = false, detachedY = false,
    playerBorder = "gold",       -- "none", "gold", "stone" or "tooltip"
  partyPower = "healers",      -- party power bars: "none", "healers" or "all"
  powerHeight = 4,
  powerText = "none",          -- "none", "percent" or "current"
  powerTextSize = 9,
  powerTextPos = "CENTER",
  powerTextX = 0,
  powerTextY = 0,
  smoothMana = true,           -- player mana bar glides to new values
  playerMaxManaPos = "RIGHT",  -- separate max mana text (playerPowerMax = "separate")
  playerMaxManaX = 0,
  playerMaxManaY = 0,
  playerMaxManaSize = 9,
  colorMaxPowerText = { r = 0.75, g = 0.75, b = 0.75 },
  playerPowerMax = "same",     -- player frame mana text: "same", "currentmax", "currentmaxpct"
  playerX = false, playerY = false, -- false = take Blizzard's player frame position
  sortByRole = true,

  debuffSize = 22, maxDebuffs = 3,
  onlyDispellable = true,      -- false: show all debuffs, dispellable ones highlighted
  dispelBorder = true,
  dispelBorderSize = 4,
  showCrowdControl = true,
  lowMana = true, lowManaPct = 30, lowManaStyle = "both", lowManaText = true, lowManaTextSize = 12,
  lowManaPulse = true, lowManaAlpha = 0.6, lowManaParty = false, colorLowMana = { r = 1, g = 0.25, b = 0.25 },
  raidIcon = true, raidIconPos = "afterhealth", raidIconGridPos = "TOP", raidIconSize = 16, raidIconX = 0, raidIconY = 0,     -- party: always show Polymorph, fears, stuns... even if you can't dispel them        -- dispel border thickness
  dispelTintAlpha = 0.4,       -- dispel color over the health bar
  dispelPulse = true,          -- dispel border pulses
  dispelIconPos = "right",     -- big debuff icon on the bar: "right", "left", "center", "none"
  dispelIconSize = 24,
  boatTimer = true,            -- boat / zeppelin times near a learned dock
  boatRange = 300, boatSize = 14,
  boatChat = true,             -- say in chat when a boat departure / arrival is noted
  pomIndicator = true,         -- Prayer of Mending marker with jumps left
  npPom = true, npPomSize = 18, pomOnlyMine = true, pomPos = "HOTS", pomSize = 16, pomX = 0, pomY = 0,

  buffSize = 14, maxBuffs = 5, -- your own buffs / HoTs on the unit
  partyBuffPos = "right",      -- "inside", "below" or "above"
  playerBuffPos = "inside",     -- also "left", "right" or "free" (drag anywhere)
  playerBuffX = 0, playerBuffY = 0,
  buffAnchorX = false, buffAnchorY = false,
  partyDebuffPos = "inside",   -- "inside", "below", "above", "left", "right"
  playerDebuffPos = "inside",  -- same, plus "free" (drag anywhere)
  playerDebuffX = 0, playerDebuffY = 0,
  debuffAnchorX = false, debuffAnchorY = false,
  playerAllBuffs = false,      -- player frame: show every buff, not only yours
  missingBuffs = true,         -- out-of-combat reminder for your raid buff

  rangeAlpha = 0.4,
  healthTextMode = "deficit",  -- "deficit", "percent", "current" or "none"
  missingArea = true,          -- color the empty part of the health bar red
  showMaxHealth = true,        -- small total health, top right
  classColors = true,
  healthColorMode = "class",   -- "class", "gradient" or "custom"
  colorHigh = { r = 0.20, g = 0.80, b = 0.30 },   -- gradient: full health (green)
  colorMid  = { r = 0.95, g = 0.85, b = 0.15 },   -- gradient: half health (yellow)
  colorLow  = { r = 0.90, g = 0.15, b = 0.10 },   -- gradient: low health (red)
  colorCustom = { r = 0.20, g = 0.75, b = 0.30 },
  colorMissing = { r = 0.55, g = 0.06, b = 0.06 }, -- red missing-health area
    barCornerRadius = 3,         -- rounded bar corners in pixels (0 = square)

  showLevel = true,
  levelBadge = false,          -- level in a small circle on a corner of the frame
  levelBadgeCorner_player = "BOTTOMLEFT", levelBadgeCorner_target = "BOTTOMRIGHT",
  levelBadgeCorner_other = "TOPLEFT", levelBadgeSize = 20, levelBadgeX = 0, levelBadgeY = 0,
  levelBadgeBorderColor = { r = 0.85, g = 0.7, b = 0.3 },
  classBadge = false,          -- class icon in a circle on a corner of the frame
  classBadgeCorner_player = "TOPRIGHT", classBadgeCorner_target = "TOPLEFT",
  classBadgeCorner_other = "TOPRIGHT", classBadgeSize = 20, classBadgeX = 0, classBadgeY = 0,
  portraitRingThickness = 2, portraitRingLinked = true, -- ring around round portraits
  badgeRingX = 0, badgeRingY = 0, badgeRingScale = 1.45, -- gold/stone ring art fit
  badgeFillShade = 0.2, badgeFillAlpha = 0.7, -- background inside the circles
  badgeTextX = 0.5, badgeTextY = 0.5, -- level number position inside its circle
  levelBadgeGridPos = "LEFT", classBadgeGridPos = "RIGHT",
  levelBadgeStyle = "frame",   -- "frame" (same as the frame's border), "gold", "stone", "thin"
  namePos = "TOPLEFT",         -- where the role/class/level/name line sits
  nameX = 0, nameY = 0,
  nameSize = 10,               -- player frame shows it 2 points larger
  levelSize = 10,
  playerNameSize = 12, playerLevelSize = 12,
  showClassIcon = false,
  partyPortrait = "none",      -- "none", "portrait" (round character) or "class" (round class icon)
  playerPortrait = "portrait",
  healthTextPos = "BOTTOMLEFT", -- anchor point inside the frame
  healthTextX = 0, healthTextY = 0,
  maxHealthPos = "TOPRIGHT",   -- where the small total-health number sits
  textOutside = "none",        -- health numbers outside the frame: "none", "player" or "all"
  healthTextSize = 13,
  maxHealthSize = 9,           -- small total-health text
  buffTimerSize = 9,           -- countdown text on buff icons (0 hides)
  debuffTimerSize = 11,        -- countdown text on debuff icons (0 hides)
  healthTextOutline = true,
  textBackdrop = true,         -- dark plate behind health numbers
  powerTextBackdrop = false,   -- dark plate behind mana text
  colorDeficitText = { r = 1.00, g = 0.35, b = 0.35 },   -- missing health text
  colorHealthText = { r = 0.95, g = 0.95, b = 0.95 },    -- percent / current health text
  colorMaxHealthText = { r = 0.75, g = 0.75, b = 0.75 }, -- small total health
  colorPowerText = { r = 1.00, g = 1.00, b = 1.00 },     -- mana text
  textBackdropAlpha = 0.55,
  textBackdropRadius = 5,      -- rounded corners of that plate (0 = square)
  numberFormat = "full",       -- "full" (1.902) or "short" (1.9k)
  thousandsSep = ".",
  trackMyDebuffs = true,
  -- Combat feedback (Feedback.lua)
  combatText_party = true, combatText_player = true, combatText_target = true, combatText_tot = false,
  combatTextSize = 14,
  combatTextHeals = true, combatTextDamage = true,
  combatTextPos = "CENTER", combatTextX = 0, combatTextY = 0,
  combatTextSpread = true, combatTextDuration = 1.1, combatTextRise = 12,
  combatTextAvoid = true, avoidTextPos = "BOTTOMRIGHT", avoidTextX = -3, avoidTextY = 2,
  avoidTextSize = 11, avoidTextRise = 0, colorAvoidText = { r = 0.85, g = 0.85, b = 0.85 },
  colorCombatHeal = { r = 0.35, g = 1, b = 0.45 },
  colorCombatDamage = { r = 1, g = 0.3, b = 0.25 },
  healPrediction = true, absorbPrediction = true, dotPrediction = true,
  colorHealPred = { r = 0.35, g = 0.85, b = 0.45 },
  critPrediction = true, critPredBonus = 50, critPredAlpha = 0.3, critPredByChance = true,
  critPredFull = true, colorCritPred = { r = 1, g = 0.85, b = 0.3 },
  partyDotPrediction = true, partyDotAlpha = 0.75, colorPartyDotPred = { r = 0.75, g = 0.1, b = 0.1 },
  hotPredColorMode = "frombar", -- "frombar" (health color to red, user 2026-12-26), "gradient", "perhot", "single"
  colorHotGradStart = { r = 0.3, g = 0.95, b = 0.45 }, colorHotGradEnd = { r = 1.0, g = 0.15, b = 0.15 },
  colorHotPred1 = { r = 0.30, g = 0.95, b = 0.45 }, colorHotPred2 = { r = 0.20, g = 0.85, b = 0.85 },
  colorHotPred3 = { r = 0.75, g = 0.95, b = 0.25 }, colorHotPred4 = { r = 0.35, g = 0.60, b = 1.00 },
  colorHotPred5 = { r = 1.00, g = 0.85, b = 0.35 },
  hotPredPlace = "auto",       -- HoT segments: "auto", "after" (the health), "end" (inwards from the bar's end)
  hotPrediction = true, hotPredAlpha = 0.6, colorHotPred = { r = 0.3, g = 0.95, b = 0.55 },
  colorAbsorbPred = { r = 0.85, g = 0.9, b = 1.0 },
  colorDotPred = { r = 0.1, g = 0.02, b = 0.02 },
  barSoftness = 0.35,
  healthMarker_target = true, healthMarker_tot = true, healthMarker_party = false, healthMarker_player = false,
  healthMarkerWidth = 2,
  colorHealthMarker = { r = 1, g = 1, b = 1 },
  borderRadius = 0,
  autoLock = true,
  playerCombatIcon = true, playerCombatIconSize = 18, playerCombatIconX = 0, playerCombatIconY = 0,
  playerCombatIconPulse = true,
  playerRestIcon = true, playerRestIconSize = 20, playerRestIconPulse = true,
  nameShadow = false, levelShadow = false, textShadowAlpha = 0.6, textShadowSpread = 1,             -- closing /lumen locks the frames
  innerRadius = 0,             -- rounded black background: player, target, target of target
  partyInnerRadius = 0,        -- same for party frames
  xpQuest = true,              -- XP text: XP from finished quests not handed in yet
  xpQuestZoneOnly = true,      -- only quests in the current zone
  xpQuestOverlay = true,       -- brighter strip on the XP bar for that XP
  xpQuestAlpha = 0.45, colorXpQuest = { r = 1, g = 0.82, b = 0.1 },
  xpText = true, xpTextSize = 11, xpTextY = 0, xpTextPercent = true, xpTextRested = true,
  playTime = true,             -- session and today's play time
  playTimeSession = true, playTimeToday = true, playTimeSize = 13,
  playTimeLevel = true,
  sleepTimer = true,           -- how long you've been in your sleeping bag        -- time played at your current level (from /played)
  playTimeFont = "Fonts\\FRIZQT__.TTF",
  playTimeColor = { r = 1, g = 1, b = 1 },
  flightTimer = true,          -- time left on flight paths
  flightTimerSize = 30,
  flightTimeFont = "Fonts\\MORPHEUS.TTF",
  flightTimeColor = { r = 1, g = 0.82, b = 0.25 },
  flightDestShow = true,
  flightDestFont = "Fonts\\FRIZQT__.TTF",
  flightDestSize = 13,
  flightDestColor = { r = 1, g = 1, b = 1 },
  flightBar = true,            -- roundness of the outer borders (aggro, dispel, friendly/hostile)          -- 0 = full colors, 1 = very muted (health and mana bars)       -- target frame: track your own debuffs when the game hides enemy auras
  roleIconSize = 14,
  partyClassIconSize = 14,
  partyClassIconFree = false, partyClassIconPos = "LEFT", partyClassIconX = 0, partyClassIconY = 0,
  playerClassIcon = true,      -- small class icon on the player frame (needs showClassIcon)     -- class icon on party frames
  roleStripe = true,           -- colored edge for tanks and healers
  showDpsIcon = false,
  auraTooltips = true, auraTooltipsParty = false, auraTooltipCombat = true, -- hover info on buff icons
  aggroBorder = true,          -- red aggro border while in a group
  aggroSolo = false,           -- ...and while solo
  aggroOnTanks = false,        -- tanks are meant to have aggro
  -- Target and target of target
  hideTargetFrame = true,      -- Lumen target frame replaces Blizzard's
  targetWidth = 230, targetHeight = 62,
  targetPower = true, targetPowerHeight = 7,
  targetPortrait = "portrait",
  targetEliteBorder = true,    -- mark elites (gold) and rares (silver)
  targetEliteStyle = "dragon", -- "dragon" (Blizzard's art) or "border"
  targetBorder = "none",       -- classic border: "none", "gold", "stone", "tooltip"
  totBorder = "none",
  targetClassIcon = true,      -- small class icon on player targets
  targetClassIconPos = "portrait", -- "portrait", "left", "topleft", "inside"
  targetClassIconSize = 18,
  targetClassIconX = 0,
  targetClassIconY = 0,
  targetReactionBorder = true, -- colored border around the whole frame by reaction
  totReactionBorder = true,
  reactionBandAlpha = 0.85,    -- strength of the reaction band behind the name
  reactionBorderSize = 3,
  reactionBorderAlpha = 1,
  reactColor_friendly = { r = 0.25, g = 0.85, b = 0.30 },
  reactColor_neutral = { r = 1.00, g = 0.85, b = 0.15 },
  reactColor_unfriendly = { r = 1.00, g = 0.50, b = 0.10 },
  reactColor_hostile = { r = 0.90, g = 0.15, b = 0.15 },
  targetEliteArtScale = 1,
  targetEliteArtX = 0, targetEliteArtY = 0,
  targetTapIndicator = true,   -- grey bar when the mob is tagged by someone outside your group
  targetTapPortrait = true,    -- also grey the portrait
  targetTapText = true,        -- small "Tagged by others" label above the frame
  targetReaction = true,       -- NPC health bar by reaction (red/yellow/green)
  targetEnemyText = "percent", -- health text on enemies: "same", "percent", "current", "deficit", "none"
  targetOnlyMyDebuffs = true,  -- enemies: only debuffs you applied
  targetMaxDebuffs = 6, targetMaxBuffs = 6,
  targetAllBuffs = false,
  partySplitBuffs = true,      -- party frames: HoTs on one line, long buffs (Fortitude...) on another
  auraGap = 0,                 -- extra room between the frame and icons beside it
  tankAllHots = true,          -- tanks: HoTs from every healer
  partyAllBuffs = false, partyHotsOnly = true,       -- party frames: every buff (Fortitude, Mark of the Wild...), not only yours       -- friendly target: every buff, not only yours
  targetDebuffPos = "below", targetBuffPos = "below",
  targetCastbar = true, targetCastHeight = 14,
  targetCastX = 0, targetCastY = 0, targetCastWidth = 0, -- width 0 = same as the frame
  targetX = false, targetY = false,
  playerPvP = true, playerPvPTimer = true, partyPvP = true, -- PvP flag icons and timer
  pvpPos = "portrait", pvpIconSize = 24, pvpTimerSize = 10, pvpX = 0, pvpY = 0,
  nameOutline = true, nameColorLighten = 0.3,
  partyChatDefault = true,
  -- Raid and pet frames (Raid.lua)
  raidFrames = true, hideBlizzardRaid = true, raidWidth = 80, raidHeight = 40, raidPowerHeight = 3,
  raidSpacing = 3, raidPower = "healers", raidMaxDebuffs = 2, raidMaxBuffs = 2,
  raidGroupsHorizontal = false, raidSortByRole = false,
  petFrames = true, petHeight = 22, petMaxDebuffs = 2, petPos = "below", petX = 0, petY = 0,
  -- Group helpers (Helpers.lua)
  missingFort = true, missingSpirit = true, missingShadowProt = false, missingMotw = true, missingAI = true,
  missingSpiritAll = false, missingInnerFire = true,
  missingWhere = "inside", missingPos = "LEFT", missingX = 6, missingY = 1, missingSize = 14,
  -- The player frame has its own spot (not linked to the party frames).
  player_missingWhere = "inside", player_missingPos = "LEFT", player_missingX = 6, player_missingY = 1, player_missingSize = 14,
  missingShadowProtOnShadow = true, missingShadowProtWindow = 5, -- minutes
  raidMissingPos = "BOTTOMLEFT", raidMissingX = 2, raidMissingY = 2, raidMissingSize = 12,
  missingClickCast = true, debuffClickDispel = true, missingConsumables = true, consumeRemindMins = 10, targetMarkerMenu = true, xpTextHover = "mine", dispelAlert = true, dispelAlertSound = "click", dispelAlertFlash = true, dispelAlertGroupOnly = true,
  innervateNote = true,        -- chat line when a party druid casts Innervate / it is ready
  cdBar = true, cdBarGroup = true, cdBarGroupOnly = false, cdBarSize = 30, aggroAlert = true, aggroAlertSound = true, aggroAlertText = true, aggroAlertGlow = true, ghostMarker = true, autoRank = true, rankTooltip = true,
  resTracker = true, resTextSize = 11, resDoubleWarn = true, resDoubleSound = true,
  announceOOM = true, announceCC = true, announceCCStun = true, showName = true, sleepRemind = true, hoverLocation = true, hoverDistance = true, hoverTravel = true, enchantHints = true, enchantOwn = true, enchantBetter = true, enchantRole = "auto", enchantHintCount = 3, sleepWarn = true, sleepWarnMins = 10, minimapButton = true, minimapAngle = 210, showTankIcon = true, showHealerIcon = true, roleIconFree = false, roleIconPos = "TOPLEFT", roleIconX = 0, roleIconY = 0, missingExpiring = true, missingExpireSecs = 30,
  pet_showLevel = false, petShowDebuffs = true, petShowBuffs = false, petMaxBuffs = 2, petIconSize = 14,
  petDebuffPos = "inside", petDebuffX = 0, petDebuffY = 0, petBuffPos = "right", petBuffX = 0, petBuffY = 0, announceOOMPct = 5, announceDrink = true, announceUsed = true, missingSoulstone = true, soulstoneRemindMins = 5,
  manaBreak = true, manaBreakGroupOnly = false, manaBreakSize = 12, manaBreakRegen = true, manaBreakGroupLine = true, manaBreakHideHidden = true,

  partyNameClassColor = false,  -- party names in class color
  targetNameClassColor = false, totNameClassColor = false,
  partyShowDebuffs = true, partyShowBuffs = true,     -- buff / debuff icons per frame
  playerShowDebuffs = true, playerShowBuffs = true,
  targetShowDebuffs = true, targetShowBuffs = true,
  totShowDebuffs = true, totShowBuffs = true,
  showToT = true,
  totPower = false,            -- mana / power bar on the target of target
  totPowerHeight = 4, totWidth = 120, totHeight = 28, totAuras = false,
  totX = false, totY = false,
  totTextPos = "RIGHT", totTextX = 0, totTextY = 0, totTextSize = 11, -- ToT health text
  targetDebuffX = 0, targetDebuffY = 0, targetBuffX = 0, targetBuffY = 0,
  targetDebuffAnchorX = false, targetDebuffAnchorY = false,
  targetBuffAnchorX = false, targetBuffAnchorY = false,
  totDebuffPos = "inside", totBuffPos = "inside",
  totMaxDebuffs = 2, totMaxBuffs = 2,
  totDebuffX = 0, totDebuffY = 0, totBuffX = 0, totBuffY = 0,
  totDebuffAnchorX = false, totDebuffAnchorY = false,
  totBuffAnchorX = false, totBuffAnchorY = false,
  manaTimer = true,            -- "Full in 0:42" on your mana bar
  manaTimerPos = "RIGHT",      -- "RIGHT", "LEFT" (inside the bar), "OUTSIDE" (right of it), "BELOW"
  manaTimerSize = 9,
  -- Threat signs on enemy nameplates (added on top of Blizzard's plates)
  npThreat = true,
  npShow_aggro = true, npShow_medium = true, npShow_low = true,
  npColor_aggro = { r = 1.00, g = 0.20, b = 0.15 },
  npColor_medium = { r = 1.00, g = 0.60, b = 0.10 },
  npColor_low = { r = 0.40, g = 1.00, b = 0.40 },
  npIconSize = 30, npPos = "RIGHT", npX = 0, npY = 0,
  npMarker = true, npMarkerPos = "TOP", npMarkerSize = 22, npMarkerX = 0, npMarkerY = 0,
  npPulse = true,
  drownAlert = true,           -- blue pulsing border when drowning
  drownEarly = true,           -- your frame: warn when breath runs low
  bindingTooltip = true,       -- hover a frame: list your click-casting bindings
  bindingTooltipCombat = true,
  bindingTooltipAnchor = "cursor", -- "cursor" (follows the mouse) or "default" (Blizzard's tooltip spot)
  bindings = {},               -- mouseover click casting: { key = "SHIFT-BUTTON1", spell = "Flash Heal" }
}

local function CopyDefaults(src, dst)
  for k, v in pairs(src) do
    if type(v) == "table" then
      dst[k] = type(dst[k]) == "table" and dst[k] or {}
      CopyDefaults(v, dst[k])
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

function ns.Print(...)
  print("|cff7fd4ffLumen|r:", ...)
end

-- Runs fn and prints any error instead of aborting the caller.
function ns.SafeCall(what, fn, ...)
  local ok, err = xpcall(fn, function(e)
    return tostring(e) .. "\n" .. (debugstack and debugstack(2, 8, 0) or "")
  end, ...)
  if not ok then
    -- First line is the actual error; the stack trace follows, kept short.
    local msg, stack = err:match("^(.-)\n(.*)$")
    ns.Print("|cffff5555error in " .. what .. ":|r " .. (msg or err))
    if stack and stack ~= "" then print("|cff999999" .. stack:sub(1, 400) .. "|r") end
  end
  return ok
end

---------------------------------------------------------------------------
-- Work that must wait until combat ends (secure frames can't change in combat)
---------------------------------------------------------------------------
local pending = {}
function ns.AfterCombat(key, fn)
  if InCombatLockdown() then
    pending[key] = fn
    return false
  end
  fn()
  return true
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local f = CreateFrame("Frame")
ns.eventFrame = f

local dispelTimer
local function QueueDispelRefresh()
  -- Talent/spec changes fire several events in a burst; coalesce them.
  if dispelTimer then return end
  dispelTimer = C_Timer.NewTimer(0.3, function()
    dispelTimer = nil
    ns.UpdateDispelAbilities()
  end)
end

f:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    LumenFramesDB = LumenFramesDB or {}
    CopyDefaults(ns.defaults, LumenFramesDB)
    ns.db = LumenFramesDB
    if not LumenFramesDB.hotGradFlipped then -- asked for: green by the health, red at the far end
      local s, e = LumenFramesDB.colorHotGradStart, LumenFramesDB.colorHotGradEnd
      if s and e and s.r == 1.0 and s.g == 0.45 and e.r == 0.3 and e.g == 0.95 then
        LumenFramesDB.colorHotGradStart, LumenFramesDB.colorHotGradEnd = e, s
      end
      LumenFramesDB.hotGradFlipped = true
    end
    if ns.MigrateTextSettings then ns.MigrateTextSettings(LumenFramesDB) end
    if not LumenFramesDB.missingWhereFix then -- "above" was a default for one day by mistake
      if LumenFramesDB.player_missingWhere == "above" then LumenFramesDB.player_missingWhere = "inside" end
      LumenFramesDB.missingWhereFix = true
    end
    if not LumenFramesDB.pomNextToMissingV1 then -- user asked: PoM beside the missing-buff icons
      if LumenFramesDB.pomPos == nil or LumenFramesDB.pomPos == "TOPRIGHT" then LumenFramesDB.pomPos = "MISSING" end
      LumenFramesDB.pomNextToMissingV1 = true
    end
    if not LumenFramesDB.partyHotsV1 then -- user asked: party frames show only HoTs + PoM, inside the frame
      local d = LumenFramesDB
      d.partyAllBuffs, d.partyHotsOnly, d.partyShowBuffs, d.partyBuffPos, d.pomPos = false, true, true, "inside", "HOTS"
      d.partyHotsV1 = true
    end
    -- Undo the in-game text bump of build "text-1/2" (2026-12-25): the user
    -- only wanted the settings window bigger. Saved sizes go back down by 1,
    -- and the name shadow / extra lightening from "text-2" are taken back.
    if LumenFramesDB.textBumpV1 and not LumenFramesDB.textUnbumpV1 then
      local TEXT = { avoidTextSize = 1, buffTimerSize = 1, combatTextSize = 1, debuffTimerSize = 1, flightDestSize = 1,
        flightTimerSize = 1, healthTextSize = 1, levelSize = 1, lowManaTextSize = 1, manaBreakSize = 1, manaTimerSize = 1,
        maxHealthSize = 1, nameSize = 1, playTimeSize = 1, playerLevelSize = 1, playerMaxManaSize = 1, playerNameSize = 1,
        powerTextSize = 1, pvpTimerSize = 1, resTextSize = 1, totTextSize = 1, xpTextSize = 1, boatSize = 1,
        dodgeTextSize = 1, healTextSize = 1, damageTextSize = 1 }
      local function Unbump(t, names)
        for k, v in pairs(t) do
          local base = type(k) == "string" and (k:gsub("^player_", ""):gsub("^target_", ""):gsub("^tot_", ""):gsub("^pet_", ""))
          if base and TEXT[base] and type(v) == "number" then t[k] = v - 1 end
        end
        if names then
          for _, pre in ipairs({ "", "player_", "target_", "tot_", "pet_" }) do t[pre .. "nameShadow"] = false end
          if t.nameColorLighten == 0.45 then t.nameColorLighten = 0.3 end
        end
      end
      local d = LumenFramesDB
      local names = d.nameContrastV1
      Unbump(d, names)
      for _, snap in pairs(d.profiles or {}) do if type(snap) == "table" then Unbump(snap, names) end end
      d.textUnbumpV1 = true
    end
    if not LumenFramesDB.boatRange300V1 then -- user: show boat times within 300 yards of the dock
      if (LumenFramesDB.boatRange or 0) < 300 then LumenFramesDB.boatRange = 300 end
      for _, snap in pairs(LumenFramesDB.profiles or {}) do
        if type(snap) == "table" and (snap.boatRange or 0) < 300 then snap.boatRange = 300 end
      end
      LumenFramesDB.boatRange300V1 = true
    end
    if not LumenFramesDB.hotGradFlip2V1 then -- user (2026-12-26): fade "turning the wrong way" -> red by the health, green far out
      local function Swap(t)
        if type(t) == "table" and t.colorHotGradStart and t.colorHotGradEnd then
          t.colorHotGradStart, t.colorHotGradEnd = t.colorHotGradEnd, t.colorHotGradStart
        end
      end
      Swap(LumenFramesDB)
      for _, snap in pairs(LumenFramesDB.profiles or {}) do Swap(snap) end
      LumenFramesDB.hotGradFlip2V1 = true
    end
    if not LumenFramesDB.hotFromBarV1 then -- user: "fade from red to current health color" (health color by the bar, red far out)
      local function Fix(t)
        if type(t) ~= "table" then return end
        t.hotPredColorMode = "frombar"
        t.colorHotGradStart = { r = 0.3, g = 0.95, b = 0.45 }
        t.colorHotGradEnd = { r = 1.0, g = 0.15, b = 0.15 }
      end
      Fix(LumenFramesDB)
      for _, snap in pairs(LumenFramesDB.profiles or {}) do Fix(snap) end
      LumenFramesDB.hotFromBarV1 = true
    end
    if not LumenFramesDB.dispelSoftV1 then -- user: the chime was annoying too; a soft click
      if LumenFramesDB.dispelAlertSound == nil or LumenFramesDB.dispelAlertSound == "chime" or LumenFramesDB.dispelAlertSound == "ping" then
        LumenFramesDB.dispelAlertSound = "click"
      end
      LumenFramesDB.dispelSoftV1, LumenFramesDB.dispelChimeV1 = true, true
    end
    if not LumenFramesDB.dispelChimeV1 then -- user: the ping sounded like a map marker
      if LumenFramesDB.dispelAlertSound == nil or LumenFramesDB.dispelAlertSound == "ping" then LumenFramesDB.dispelAlertSound = "chime" end
      LumenFramesDB.dispelChimeV1 = true
    end
    if not LumenFramesDB.partyHotsV2 then -- user asked: only what I cast, outside the frame
      local d = LumenFramesDB
      d.partyAllBuffs, d.pomOnlyMine, d.partyBuffPos = false, true, "right"
      d.partyHotsV2 = true
    end
    if not LumenFramesDB.profilesOnlyMineV1 then
      -- Saved profiles hold every setting; loading one (e.g. the group
      -- profile) brought back "show everyone's buffs". Patch them too.
      local fix = { partyAllBuffs = false, targetAllBuffs = false, playerAllBuffs = false, partyHotsOnly = true,
        partyBuffPos = "right", pomOnlyMine = true, pomPos = "HOTS" }
      for _, snap in pairs(LumenFramesDB.profiles or {}) do
        if type(snap) == "table" then for k, v in pairs(fix) do snap[k] = v end end
      end
      for k, v in pairs(fix) do LumenFramesDB[k] = v end
      LumenFramesDB.profilesOnlyMineV1 = true
    end
    if not LumenFramesDB.onlyMineV1 then -- user: "only things I cast must be shown" (target frame too)
      LumenFramesDB.targetAllBuffs, LumenFramesDB.playerAllBuffs, LumenFramesDB.partyAllBuffs = false, false, false
      LumenFramesDB.onlyMineV1 = true
    end
    if not LumenFramesDB.petTextV1 then -- pet frames are short: name and health on one line
      local d = LumenFramesDB
      d.pet_namePos, d.pet_nameX, d.pet_nameY, d.pet_nameSize = "LEFT", 0, 0, 10
      d.pet_healthTextPos, d.pet_healthTextX, d.pet_healthTextY, d.pet_healthTextSize = "RIGHT", 0, 0, 10
      d.pet_showMaxHealth, d.pet_textOutside = false, "none"
      d.petTextV1 = true
    end
    if not LumenFramesDB.critPredV2 then -- asked for: full height, fainter
      LumenFramesDB.critPredFull, LumenFramesDB.critPredAlpha = true, 0.3
      LumenFramesDB.critPredV2 = true
    end
    if not LumenFramesDB.auraSwitches then -- ToT icons: on by default now
      if LumenFramesDB.totMaxBuffs == 0 then LumenFramesDB.totMaxBuffs = 2 end
      LumenFramesDB.auraSwitches = true
    end
    if not LumenFramesDB.ctPlayerTarget then -- asked for: hit numbers on player and target too
      LumenFramesDB.combatText_player, LumenFramesDB.combatText_target = true, true
      LumenFramesDB.ctPlayerTarget = true
    end
    if not LumenFramesDB.npBigger then -- signs were too small on this client's nameplates
      if LumenFramesDB.npIconSize == 20 then LumenFramesDB.npIconSize = 30 end
      LumenFramesDB.npBigger = true
    end
    f:UnregisterEvent("ADDON_LOADED")

  elseif event == "PLAYER_LOGIN" then
    -- Each step is isolated so one failure can't stop the others (in
    -- particular, the settings panel always gets registered).
    ns.SafeCall("settings panel", ns.CreateOptions)
    ns.SafeCall("dispel detection", ns.UpdateDispelAbilities)
    ns.SafeCall("frames", ns.CreateHeader)
    if ns.db.hidePlayerFrame then ns.SafeCall("player frame", ns.CreatePlayerPlate) end
    if ns.db.hideTargetFrame then ns.SafeCall("target frame", ns.CreateTargetFrames) end
    ns.SafeCall("hiding Blizzard frames", ns.HideBlizzardFrames)
    ns.SafeCall("click casting", ns.ApplyBindings)
    ns.Print("loaded. Type /lumen for settings.")

  elseif event == "PLAYER_REGEN_ENABLED" then
    for key, fn in pairs(pending) do
      pending[key] = nil
      fn()
    end
    ns.RefreshAll() -- missing-buff checks only run out of combat

  elseif event == "PLAYER_REGEN_DISABLED" then
    ns.RefreshAll()

  elseif event == "PLAYER_SPECIALIZATION_CHANGED" then
    if arg1 == "player" then QueueDispelRefresh() end

  elseif event == "SPELLS_CHANGED" or event == "TRAIT_CONFIG_UPDATED"
      or event == "PLAYER_TALENT_UPDATE" or event == "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" then
    QueueDispelRefresh()

  elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_ROLES_ASSIGNED" then
    ns.RefreshAll()
  end
end)

f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("PLAYER_REGEN_DISABLED")
f:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
f:RegisterEvent("SPELLS_CHANGED")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("PLAYER_ROLES_ASSIGNED")
-- Not every event exists on every client build; register defensively.
for _, e in ipairs({ "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "ACTIVE_PLAYER_SPECIALIZATION_CHANGED" }) do
  pcall(f.RegisterEvent, f, e)
end

---------------------------------------------------------------------------
-- Slash commands
---------------------------------------------------------------------------
SLASH_LUMENFRAMES1 = "/lumen"
SlashCmdList.LUMENFRAMES = function(msg)
  local cmd, rest = (msg or ""):lower():match("^(%S*)%s*(.-)$")
  local db = ns.db

  if cmd == "unlock" or cmd == "lock" then
    db.locked = (cmd == "lock")
    db.unlocked = not db.locked
    if not ns.AfterCombat("lock", ns.ApplyLock) then ns.Print("Will apply after combat.") end
    ns.Print(db.locked and "Frames locked." or "Frames unlocked. Drag the handle above the frames to move them.")

  elseif cmd == "reset" then
    for _, k in ipairs({ "point", "relPoint", "x", "y", "playerX", "playerY" }) do db[k] = ns.defaults[k] end
    ns.AfterCombat("layout", ns.ApplyLayout)
    ns.Print("Position reset.")

  elseif cmd == "row" then
    if ns.BuffReport then ns.BuffReport() end

  elseif cmd == "dispels" then
    ns.UpdateDispelAbilities()
    local list = {}
    for t in pairs(ns.dispelTypes) do list[#list + 1] = t end
    table.sort(list)
    ns.Print("You can currently dispel: " .. (#list > 0 and table.concat(list, ", ") or "nothing"))
    if ns.DispelReport then ns.DispelReport() end

  elseif cmd == "class" then
    for _, u in ipairs({ "player", "party1", "party2", "target" }) do
      if UnitExists(u) then
        local ok, _, raw = pcall(UnitClass, u)
        local tok = ns.UnitClassToken(u)
        local r, g, b = ns.ClassColor(tok)
        ns.Print(("%s: class %s, token %s, color %s"):format(u,
          not ok and "error" or (raw == nil and "nil" or (ns.IsSecret(raw) and "secret" or tostring(raw))),
          tostring(tok), r and ("%.2f %.2f %.2f"):format(r, g, b) or "none"))
      end
    end
    ns.Print(("Health bar color: %s. Names by class: party %s, target %s."):format(tostring(db.healthColorMode),
      tostring(db.partyNameClassColor), tostring(db.targetNameClassColor)))

  elseif cmd == "auras" then
    if ns.AuraDebug then ns.AuraDebug() end
  elseif cmd == "missing" then
    if ns.DebugMissing then ns.DebugMissing(rest) end
  elseif cmd == "profile" then
    local orig = (msg or ""):match("^%S*%s*(.-)$") or ""
    local sub, name = orig:match("^(%S*)%s*(.-)$")
    sub = (sub or ""):lower()
    if sub == "save" then ns.SaveProfile(name)
    elseif sub == "load" then ns.LoadProfile(name)
    elseif sub == "delete" then ns.DeleteProfile(name)
    else
      local names = ns.ProfileNames and ns.ProfileNames() or {}
      ns.Print("Profiles: " .. (#names > 0 and table.concat(names, ", ") or "none yet")
        .. ". Use /lumen profile save|load|delete <name>.")
    end
  elseif cmd == "boats" then
    if ns.DebugBoats then ns.DebugBoats() end
  elseif cmd == "hots" then
    if ns.DebugHots then ns.DebugHots() end
  elseif cmd == "sleep" then
    if ns.SleepPick then ns.SleepPick(rest) end
  elseif cmd == "dots" then
    if ns.DebuffTracker then ns.DebuffTracker.Debug() end
  elseif cmd == "buffs" then
    if ns.BuffDebug then ns.BuffDebug() end
  elseif cmd == "ct" then
    if ns.CombatTextDebug then ns.CombatTextDebug() end

  elseif cmd == "np" then
    if ns.NameplateDebug then ns.NameplateDebug() else ns.Print("Nameplates.lua is not loaded (restart the game fully).") end

  elseif cmd == "all" then
    db.onlyDispellable = not db.onlyDispellable
    ns.RefreshAll()
    ns.Print(db.onlyDispellable and "Showing only debuffs you can dispel."
      or "Showing all debuffs; dispellable ones are highlighted.")

  elseif cmd == "player" then
    db.showPlayer = not db.showPlayer
    ns.AfterCombat("layout", ns.ApplyLayout)
    ns.Print(db.showPlayer and "Showing your own frame." or "Hiding your own frame.")

  elseif cmd == "size" then
    local w, h = rest:match("^(%d+)%s+(%d+)$")
    if w then
      db.width, db.height = tonumber(w), tonumber(h)
      ns.AfterCombat("layout", ns.ApplyLayout)
      ns.Print(("Frame size set to %dx%d."):format(db.width, db.height))
    else
      ns.Print("Usage: /lumen size <width> <height>")
    end

  elseif cmd == "blizzard" then
    db.hideBlizzard = not db.hideBlizzard
    ns.Print(db.hideBlizzard and "Blizzard party frames will be hidden."
      or "Blizzard party frames will be shown after /reload.")
    if db.hideBlizzard then ns.AfterCombat("blizz", ns.HideBlizzardFrames) end

  elseif cmd == "debug" then
    ns.Debug()
    if ns.DebugPlayer then ns.DebugPlayer() end

  elseif cmd == "resetplayer" then
    db.hidePlayerFrame = true
    db.playerX, db.playerY = false, false
    if ns.playerPlate then ns.ApplyPlayerLayout() else ns.AfterCombat("plate", ns.CreatePlayerPlate) end
    ns.Print("Player frame turned on and moved back to the top left.")

  elseif cmd == "" or cmd == "config" or cmd == "options" then
    ns.OpenOptions()

  else
    ns.Print("/lumen opens settings. Also: unlock, lock, reset, size <w> <h>, dispels, all, player, blizzard")
  end
end

---------------------------------------------------------------------------
-- Party chat by default: after a login or /reload (and when you join a
-- party) the chat box starts on /p, if you're in a party.
---------------------------------------------------------------------------
do
  local function SetPartyChat()
    local db = ns.db
    if not db or db.partyChatDefault == false then return end
    if not (IsInGroup and IsInGroup(LE_PARTY_CATEGORY_HOME or 1)) then return end
    if IsInRaid and IsInRaid() then return end -- /p still works in a raid, but RAID is the natural default there
    if ChatTypeInfo and ChatTypeInfo.PARTY then ChatTypeInfo.PARTY.sticky = 1 end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
      local eb = _G["ChatFrame" .. i .. "EditBox"]
      if eb and not eb:HasFocus() then
        eb:SetAttribute("chatType", "PARTY")
        eb:SetAttribute("stickyType", "PARTY")
        if ChatEdit_UpdateHeader then pcall(ChatEdit_UpdateHeader, eb) end
      end
    end
  end
  local wasInGroup
  local f = CreateFrame("Frame")
  f:RegisterEvent("PLAYER_ENTERING_WORLD")
  f:RegisterEvent("GROUP_ROSTER_UPDATE")
  f:SetScript("OnEvent", function(_, event, isLogin, isReload)
    local inGroup = IsInGroup and IsInGroup() or false
    if event == "PLAYER_ENTERING_WORLD" then
      -- Only on login / reload, not on every zone change or instance.
      if isLogin or isReload then C_Timer.After(1, SetPartyChat) end
    elseif inGroup and not wasInGroup then
      SetPartyChat() -- just joined a party
    end
    wasInGroup = inGroup
  end)
end
