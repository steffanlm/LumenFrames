-- Lumen Frames: standalone settings window (/lumen). A small launcher entry in
-- Esc > Options > AddOns opens it too.
local ADDON, ns = ...

---------------------------------------------------------------------------
-- Applying changes
--  "layout":   party header (waits for combat to end if needed)
--  "player":   player frame size/position
--  "portrait": portrait and icon placement
--  "style":    icon sizes/counts, safe any time
--  "refresh":  redraw only
---------------------------------------------------------------------------
local function Apply(kind)
  if kind == "layout" then
    if not ns.AfterCombat("layout", ns.ApplyLayout) then
      ns.Print("Layout change will apply when combat ends.")
    end
  elseif kind == "lock" then
    ns.AfterCombat("lock", ns.ApplyLock)
  elseif kind == "player" then
    ns.ApplyPlayerLayout()
    ns.RestyleAll()
  elseif kind == "portrait" then
    ns.RestyleAll()
    ns.ApplyPlayerLayout()
  elseif kind == "blizzard" then
    if ns.db.hidePlayerFrame then
      ns.AfterCombat("plate", function() ns.CreatePlayerPlate() ns.ApplyBindings() end)
    end
    ns.AfterCombat("blizz", ns.HideBlizzardFrames)
    if not ns.db.hideBlizzard or not ns.db.hidePlayerFrame then
      ns.Print("Frames you turned off take effect after /reload.")
    end
  elseif kind == "target" then
    if ns.ApplyTargetLayout then ns.ApplyTargetLayout() end
    ns.RestyleAll()
  elseif kind == "targetborder" then
    if ns.ApplyTargetBorders then ns.ApplyTargetBorders() end
    if ns.LayoutTargetCastbar then ns.LayoutTargetCastbar() end
    ns.RestyleAll()
  elseif kind == "castbar" then
    if ns.LayoutTargetCastbar then ns.LayoutTargetCastbar() end
  elseif kind == "targetstyle" then
    if ns.UpdateTargetAnchors then ns.UpdateTargetAnchors() end
    ns.RestyleAll()
  elseif kind == "targetframe" then
    if ns.db.hideTargetFrame then
      ns.AfterCombat("targetCreate", function()
        ns.CreateTargetFrames()
        ns.HideBlizzardFrames()
        ns.ApplyBindings()
      end)
    else
      ns.Print("Blizzard's target frame comes back after /reload.")
    end
  elseif kind == "nameplates" then
    if ns.RestyleNameplates then ns.RestyleNameplates() end
  elseif kind == "drown" then
    if ns.UpdateDrowning then ns.UpdateDrowning() end
  elseif kind == "xptext" then
    if ns.UpdateXPText then ns.UpdateXPText() end
  elseif kind == "playtime" then
    if ns.PlacePlayTime then ns.PlacePlayTime() end
  elseif kind == "boattimer" then
    if ns.PlaceBoatTimer then ns.PlaceBoatTimer() end
  elseif kind == "flighttimer" then
    if ns.PlaceFlightTimer then ns.PlaceFlightTimer() end
  elseif kind == "combaticon" then
    if ns.UpdateCombatIcon then ns.UpdateCombatIcon() end
  elseif kind == "borderradius" then
    if ns.ApplyBorderRadius then ns.ApplyBorderRadius() end
  elseif kind == "style" then
    ns.RestyleAll()
  else
    ns.RefreshAll()
  end
end

local function ResetPartyPosition()
  for _, k in ipairs({ "point", "relPoint", "x", "y" }) do ns.db[k] = ns.defaults[k] end
  Apply("layout")
end

local function ResetPlayerPosition()
  ns.db.playerX, ns.db.playerY = false, false
  ns.ApplyPlayerLayout()
end

-- Put the player's buff/debuff icons back at the default spot for the
-- position chosen in the dropdown: clears the nudges and the free anchor.
local function ResetIconPosition(kind)
  local db = ns.db
  if kind == "buff" then
    db.playerBuffX, db.playerBuffY = 0, 0
    db.buffAnchorX, db.buffAnchorY = false, false
  else
    db.playerDebuffX, db.playerDebuffY = 0, 0
    db.debuffAnchorX, db.debuffAnchorY = false, false
  end
  if ns.UpdateHealthHolder then ns.UpdateHealthHolder() end
  ns.ApplyPlayerLayout()
  ns.RestyleAll()
  if ns.RefreshOptions then ns.RefreshOptions() end
end

local PCT = function(v) return ("%d%%"):format(v * 100 + 0.5) end
local PORTRAITS = { { "none", "None" }, { "portrait", "Character portrait" }, { "class", "Class icon" } }

---------------------------------------------------------------------------
-- Settings description. Each entry: type, key, label, kind, extras.
---------------------------------------------------------------------------
local BOTH, PLAYER, PARTY = "Both frames (player and party)", "Player frame only", "Party frames only"
local TARGET, TOT = "Target frame only", "Target of target only"
local PETS = "Pet frames only"
local NAMEPLATES = "Enemy nameplates (added on top of Blizzard's)"
local function H(text) return { "header", nil, text } end
local ICONPOS = {
  { "inside", "Inside the frame" }, { "below", "Below the frame" }, { "above", "Above the frame" },
  { "left", "Left of the frame" }, { "right", "Right of the frame" },
}
local ICONPOS_FREE = { unpack(ICONPOS) }
local REACT_STYLES = { { "band", "Colored band behind the name" }, { "name", "Name in the reaction color" },
  { "border", "Colored border around the frame" }, { "none", "Don't show" } }
local function ReactGet(k, old) return function()
  local v = ns.db[k]
  if v == nil then v = (ns.db[old] == false) and "none" or "band" end
  return v
end end
local BADGE_CORNERS = {
  { "TOPLEFT", "Top left" }, { "TOPRIGHT", "Top right" },
  { "BOTTOMLEFT", "Bottom left" }, { "BOTTOMRIGHT", "Bottom right" },
  { "inside", "Anywhere on the frame (pick the spot below)" }, { "none", "Keep by the name" },
}
ICONPOS_FREE[#ICONPOS_FREE + 1] = { "free", "Free (drag anywhere)" }

local BORDER_STYLES = { { "none", "None" }, { "gold", "Gold (classic)" }, { "stone", "Stone (classic)" }, { "tooltip", "Thin" }, { "goldline", "Gold line (like the level circle)" } }

-- Health and mana text settings, the same for every frame. Party frames use
-- the plain keys, the others "<kind>_<key>" (see ns.TDB in Frames.lua).
local function Refresh() ns.RestyleAll() ns.RefreshAll() if ns.RefreshOptions then ns.RefreshOptions() end end
local MISSINGWHERE = { { "inside", "On the frame (pick the spot)" }, { "above", "Above the frame" },
  { "below", "Below the frame" }, { "left", "Left of the frame" }, { "right", "Right of the frame" } }
local function Own(pre, e)
  if pre == "" then return e end
  local base = e[2]
  local key = pre .. base
  e[2] = key
  e.get = function()
    local v = ns.db[key]
    if v == nil then v = ns.db[base] end
    return v
  end
  return e
end
local function CopyFromParty(pre, keys, what)
  if pre == "" then return nil end
  return { "button", nil, "Copy " .. what .. " from party frames", fn = function()
    for k in pairs(keys) do ns.db[pre .. k] = ns.CopySettingValue(ns.db[k]) end
    Refresh()
  end, tip = "Makes this frame's " .. what .. " look like the party frames' (you can change it again after)." }
end
local function Add(list, ...)
  for i = 1, select("#", ...) do
    local e = select(i, ...)
    if e then list[#list + 1] = e end
  end
  return list
end

local NUMFMT = { { "full", "Full (1902)" }, { "short", "Short (1.9k)" } }
local SEPS = { { ".", "Period (1.902)" }, { ",", "Comma (1,902)" }, { " ", "Space (1 902)" }, { "", "None (1902)" } }

local function HealthText(pre, outsideOptions)
  return {
    Own(pre, { "choice", "healthTextMode", "Health text", "refresh",
      options = { { "deficit", "Missing health" }, { "percent", "Percent" },
        { "current", "Current health" }, { "none", "None" } } }),
    Own(pre, { "choice", "healthNumberFormat", "Health number format", "refresh", options = NUMFMT }),
    Own(pre, { "choice", "healthThousandsSep", "Health thousands separator", "refresh", options = SEPS,
      tip = "Used for full numbers. In combat, if the game hides the exact value, it formats the number itself." }),
    Own(pre, { "grid", "healthTextPos", "Health text position", "style" }),
    Own(pre, { "slider", "healthTextX", "Nudge left / right", "style", min = -100, max = 100, step = 1 }),
    Own(pre, { "slider", "healthTextY", "Nudge down / up", "style", min = -50, max = 50, step = 1 }),
    Own(pre, { "slider", "healthTextSize", "Health text size", "style", min = 6, max = 30, step = 1 }),
    Own(pre, { "color", "colorDeficitText", "Missing health text color", "refresh" }),
    Own(pre, { "color", "colorHealthText", "Health text color (percent / current)", "refresh" }),
    Own(pre, { "check", "showMaxHealth", "Show total health", "refresh" }),
    Own(pre, { "grid", "maxHealthPos", "Total health position", "style" }),
    Own(pre, { "slider", "maxHealthSize", "Total health text size", "style", min = 6, max = 24, step = 1 }),
    Own(pre, { "color", "colorMaxHealthText", "Total health text color", "style" }),
    Own(pre, { "choice", "textOutside", "Health numbers outside the frame", "style", options = outsideOptions,
      tip = "Outside: top spots go above the frame, bottom spots below, left and right beside it." }),
    Own(pre, { "check", "healthTextOutline", "Outline health text", "style" }),
    Own(pre, { "check", "textBackdrop", "Transparent dark background behind health numbers", "style",
      tip = "Turn off to remove the background on this frame only. Opacity and rounding: General tab." }),
  }
end
local OUTSIDE2 = { { "none", "No, inside" }, { "all", "Yes, outside" } }

local function ManaText(pre)
  return {
    Own(pre, { "choice", "powerText", "Mana text", "refresh",
      options = { { "none", "None" }, { "percent", "Percent" }, { "current", "Current mana" } } }),
    Own(pre, { "choice", "manaNumberFormat", "Mana number format", "refresh", options = NUMFMT }),
    Own(pre, { "choice", "manaThousandsSep", "Mana thousands separator", "refresh", options = SEPS,
      tip = "Used for full numbers. In combat, if the game hides the exact value, it formats the number itself." }),
    Own(pre, { "grid", "powerTextPos", "Mana text position", "style" }),
    Own(pre, { "slider", "powerTextX", "Nudge left / right", "style", min = -100, max = 100, step = 1 }),
    Own(pre, { "slider", "powerTextY", "Nudge down / up", "style", min = -40, max = 40, step = 1 }),
    Own(pre, { "slider", "powerTextSize", "Mana text size", "style", min = 6, max = 24, step = 1 }),
    Own(pre, { "color", "colorPowerText", "Mana text color", "style" }),
    Own(pre, { "check", "powerTextBackdrop", "Dark rounded background behind mana text", "style",
      tip = "Opacity and rounding: General tab." }),
  }
end
-- extras go first; tail entries go at the bottom, after the shared ones.
-- Damage / heal numbers and dodge / parry text, one tab per frame.
local function CombatTab(pre, kind)
  local function O(e) return Own(pre, e) end
  local list = {
    H("Damage and healing numbers"),
    { "check", "combatText_" .. kind, "Show numbers on this frame", "refresh" },
    O({ "check", "combatTextHeals", "Show heals and HoT ticks (green)", "refresh" }),
    O({ "check", "combatTextDamage", "Show damage (red)", "refresh" }),
    O({ "slider", "combatTextSize", "Number size", "style", min = 8, max = 30, step = 1,
      tip = "Crits show 4 bigger." }),
    O({ "grid", "combatTextPos", "Number position on the health bar", "refresh" }),
    O({ "slider", "combatTextX", "Nudge left / right", "refresh", min = -100, max = 100, step = 1 }),
    O({ "slider", "combatTextY", "Nudge down / up", "refresh", min = -40, max = 40, step = 1 }),
    O({ "color", "colorCombatHeal", "Heal color", "refresh" }),
    O({ "color", "colorCombatDamage", "Damage color", "refresh" }),
    O({ "check", "combatTextSpread", "Spread numbers sideways when several land at once", "refresh" }),
    O({ "slider", "combatTextDuration", "How long numbers stay (seconds)", "refresh", min = 0.5, max = 3, step = 0.1,
      fmt = function(v) return ("%.1f s"):format(v) end }),
    O({ "slider", "combatTextRise", "How far numbers float up", "refresh", min = 0, max = 40, step = 1 }),
    H("Dodge, parry, miss, block..."),
    O({ "check", "combatTextAvoid", "Show dodge, parry, miss, block, resist, immune", "refresh",
      tip = "Their own small text with its own spot, apart from the damage and heal numbers." }),
    O({ "slider", "avoidTextSize", "Text size", "refresh", min = 6, max = 24, step = 1 }),
    O({ "grid", "avoidTextPos", "Position on the health bar", "refresh" }),
    O({ "slider", "avoidTextX", "Nudge left / right", "refresh", min = -100, max = 100, step = 1 }),
    O({ "slider", "avoidTextY", "Nudge down / up", "refresh", min = -40, max = 40, step = 1 }),
    O({ "slider", "avoidTextRise", "How far it floats up", "refresh", min = 0, max = 30, step = 1 }),
    O({ "color", "colorAvoidText", "Color", "refresh" }),
  }
  local copy = CopyFromParty(pre, ns.COMBAT_KEYS or {}, "combat text")
  if copy then list[#list + 1] = copy end
  return list
end
local function HealthTab(pre, outsideOptions, tail, ...)
  local t = Add({}, ...)
  for _, e in ipairs(HealthText(pre, outsideOptions)) do t[#t + 1] = e end
  for _, e in ipairs(tail or {}) do t[#t + 1] = e end
  return Add(t, CopyFromParty(pre, ns.HEALTH_TEXT_KEYS, "health text"))
end
-- Name and roles tab, one per frame. corner: suffix of the circle corner
-- keys ("other" = party). extras go at the end (frame-only settings).
local function NameTab(pre, corner, ...)
  local SHADOW = function(v) return ("%.1f"):format(v) end
  local t = {
    Own(pre, { "check", "showName", "Show the name", "style" }),
    Own(pre, { "grid", "namePos", "Name line position (icons, level, name)", "style" }),
    Own(pre, { "slider", "nameX", "Nudge left / right", "style", min = -60, max = 60, step = 1 }),
    Own(pre, { "slider", "nameY", "Nudge down / up", "style", min = -30, max = 30, step = 1 }),
    Own(pre, { "slider", "nameSize", "Name text size", "style", min = 5, max = 24, step = 1 }),
    Own(pre, { "check", "nameOutline", "Thin black outline on the name (more contrast)", "style" }),
    Own(pre, { "check", "nameShadow", "Shadow behind the name", "style" }),
    Own(pre, { "check", "showLevel", "Show level", "refresh" }),
    Own(pre, { "slider", "levelSize", "Level text size", "style", min = 5, max = 24, step = 1 }),
    Own(pre, { "check", "levelShadow", "Shadow behind the level number", "style" }),
    Own(pre, { "slider", "textShadowAlpha", "Shadow strength", "style", min = 0.2, max = 1, step = 0.05, fmt = PCT }),
    Own(pre, { "slider", "textShadowSpread", "Shadow size", "style", min = 1, max = 3, step = 0.5, fmt = SHADOW }),
    Own(pre, { "check", "raidIcon", "Show raid marker (skull, cross, star...)", "refresh" }),
    Own(pre, { "choice", "raidIconPos", "Raid marker position", "refresh", options = {
      { "afterhealth", "After the health number" }, { "beforehealth", "Before the health number" },
      { "grid", "Anywhere on the frame (pick the spot below)" } } }),
    Own(pre, { "grid", "raidIconGridPos", "Raid marker spot on the frame", "refresh" }),
    Own(pre, { "slider", "raidIconSize", "Raid marker size", "refresh", min = 8, max = 40, step = 1 }),
    Own(pre, { "slider", "raidIconX", "Raid marker: nudge left / right", "refresh", min = -80, max = 80, step = 1 }),
    Own(pre, { "slider", "raidIconY", "Raid marker: nudge down / up", "refresh", min = -40, max = 40, step = 1 }),
    Own(pre, { "check", "levelBadge", "Level in a circle on a corner of the frame", "style",
      tip = "Takes the level out of the name line. It sits above everything else. Ring look: General > Level and class circles." }),
    { "choice", "levelBadgeCorner_" .. corner, "Level circle corner", "style", options = BADGE_CORNERS,
      get = corner == "tot" and function() return ns.db.levelBadgeCorner_tot or ns.db.levelBadgeCorner_other end or nil },
    Own(pre, { "grid", "levelBadgeGridPos", "Level spot on the frame (with \"Anywhere on the frame\")", "style" }),
    Own(pre, { "slider", "levelBadgeSize", "Level circle size", "style", min = 12, max = 40, step = 1 }),
    Own(pre, { "slider", "levelBadgeX", "Level circle: nudge left / right", "style", min = -30, max = 30, step = 1 }),
    Own(pre, { "slider", "levelBadgeY", "Level circle: nudge down / up", "style", min = -30, max = 30, step = 1 }),
    Own(pre, { "choice", "levelBadgeStyle", "Circle ring (level and class)", "style", options = {
      { "frame", "Same as the frame's border" }, { "gold", "Gold (classic)" },
      { "stone", "Stone (classic)" }, { "thin", "Thin" }, { "none", "No ring (just the number)" } } }),
    Own(pre, { "check", "portraitGoldRing", "Gold ring around the round portrait", "style",
      tip = "A shaded gold band with dark edges. Off: a plain ring. Color: General > Level and class circles." }),
    { "slider", "portraitRingThickness", "Ring thickness around the round portrait", "style",
      min = 1, max = 12, step = 1,
      get = function()
        local db = ns.db
        if db.portraitRingLinked ~= false or pre == "" then return db.portraitRingThickness end
        local v = db[pre .. "portraitRingThickness"]
        if v == nil then v = db.portraitRingThickness end
        return v
      end,
      set = function(v)
        local db = ns.db
        if db.portraitRingLinked ~= false or pre == "" then db.portraitRingThickness = v
        else db[pre .. "portraitRingThickness"] = v end
      end,
      tip = "While \"Same ring thickness on all frames\" is on, this changes every frame." },
    { "check", "portraitRingLinked", "Same ring thickness on all frames", "style",
      tip = "On: player, target, target of target and party share one ring thickness. Off: each frame keeps its own." },
    Own(pre, { "check", "showClassIcon", "Show class icon", "style" }),
    Own(pre, { "check", "classBadge", "Class icon in a circle on a corner of the frame", "style",
      tip = "Needs Show class icon. Uses the same ring as the level circle." }),
    { "choice", "classBadgeCorner_" .. corner, "Class circle corner", "style", options = BADGE_CORNERS,
      get = corner == "tot" and function() return ns.db.classBadgeCorner_tot or ns.db.classBadgeCorner_other end or nil },
    Own(pre, { "grid", "classBadgeGridPos", "Class spot on the frame (with \"Anywhere on the frame\")", "style" }),
    Own(pre, { "slider", "classBadgeSize", "Class circle size", "style", min = 12, max = 40, step = 1 }),
    Own(pre, { "slider", "classBadgeX", "Class circle: nudge left / right", "style", min = -30, max = 30, step = 1 }),
    Own(pre, { "slider", "classBadgeY", "Class circle: nudge down / up", "style", min = -30, max = 30, step = 1 }),
    H("Role icon (tank shield, healer plus)"),
    Own(pre, { "check", "showTankIcon", "Show tank role icon", "refresh" }),
    Own(pre, { "check", "showHealerIcon", "Show healer role icon", "refresh" }),
    Own(pre, { "check", "showDpsIcon", "Show damage role icon", "refresh" }),
    Own(pre, { "slider", "roleIconSize", "Role icon size", "style", min = 6, max = 40, step = 1 }),
    Own(pre, { "check", "roleIconFree", "Place the role icon anywhere on the frame", "style",
      tip = "Off: at the start of the name line." }),
    Own(pre, { "grid", "roleIconPos", "Role icon spot on the frame", "style",
      enabledIf = function() local v = ns.db[pre .. "roleIconFree"] if v == nil then v = ns.db.roleIconFree end return v end }),
    Own(pre, { "slider", "roleIconX", "Role icon: nudge left / right", "style", min = -80, max = 80, step = 1 }),
    Own(pre, { "slider", "roleIconY", "Role icon: nudge down / up", "style", min = -40, max = 40, step = 1 }),
    Own(pre, { "check", "roleStripe", "Role color stripe (tank blue, healer green)", "refresh" }),
  }
  return Add(t, ...)
end

local function ManaTab(pre, ...)
  -- The mana number first: it's what people come here to move.
  local t = { H("Mana number on the bar") }
  for _, e in ipairs(ManaText(pre)) do t[#t + 1] = e end
  Add(t, CopyFromParty(pre, ns.MANA_TEXT_KEYS, "mana text"))
  t[#t + 1] = H("Mana bar")
  return Add(t, ...)
end

-- Sections: { name, entries } or { name, scope = ..., subs = { { tab, entries }, ... } }.
-- Frame pages have the same four tabs: Frame, Health, Mana, Buffs and debuffs.
local SECTIONS = {
  { "General", scope = BOTH, ownSubs = true, subs = {
    { "Frames", {
      { "check", "unlocked", "Unlock frames (drag to move)", "lock",
        get = function() return not ns.db.locked end,
        set = function(v) ns.db.locked = not v end },
      { "check", "autoLock", "Lock frames again when this window closes", "refresh" },
      { "check", "hoverLocation", "Show where a player is when I hover their frame", "refresh",
        tip = "Adds the zone (and subzone when they're near you) to the tooltip on party, raid and target frames." },
      { "check", "hoverDistance", "Show how far away a group member is when I hover their frame", "refresh",
        tip = "Yards next to their location. Inside dungeons the game gives no positions, so it only says within or over 40 yards." },
      { "check", "hoverTravel", "Show if they're on a flight, on a boat or mounted", "refresh",
        tip = "Added after the distance. Nothing is shown when they're on foot. For other players a boat is guessed from their speed." },
      { "check", "minimapButton", "Show the minimap button", nil,
        get = function() return ns.db.minimapButton ~= false end,
        set = function(v) ns.db.minimapButton = v if ns.ApplyMinimapButton then ns.ApplyMinimapButton() end end,
        tip = "Left-click opens these settings, right-click locks / unlocks the frames (test mode). Drag it around the minimap." },
      { "check", "partyChatDefault", "Chat starts on /p (party) after login, /reload or joining a party", "refresh",
        tip = "Only when you're in a party (not a raid). You can still switch channel as usual." },
      { "slider", "barCornerRadius", "Rounded bar corners (0 = square)", "style", min = 0, max = 12, step = 1 },
      { "slider", "innerRadius", "Rounded frame background: player, target, target of target", "style", min = 0, max = 16, step = 1,
        tip = "Rounds the black background behind the bars. The bars move in a little and round with it." },
      { "slider", "partyInnerRadius", "Rounded frame background: party frames", "style", min = 0, max = 16, step = 1 },
      { "slider", "borderRadius", "Rounded outer borders (0 = square)", "borderradius", min = 0, max = 16, step = 1,
        tip = "Roundness of the borders around the frames: aggro, dispel and the friendly / hostile border on target frames." },
      { "slider", "textBackdropAlpha", "Text background opacity (health and mana)", "style", min = 0.1, max = 1, step = 0.05, fmt = PCT },
      { "slider", "textBackdropRadius", "Text background rounding (0 = square)", "style", min = 0, max = 12, step = 1 },
    } },
    { "Debuffs and dispels", {
      { "check", "onlyDispellable", "Only debuffs I can dispel", "refresh" },
      { "check", "dispelBorder", "Color frame by dispel type", "refresh" },
      { "check", "showCrowdControl", "Always show crowd control (Polymorph, fears, stuns)", "refresh",
        tip = "Shown with a red border even when you can't dispel it, so you know why someone isn't doing anything." },
      { "slider", "dispelBorderSize", "Dispel border thickness", "refresh", min = 1, max = 8, step = 1 },
      { "check", "debuffClickDispel", "Click a debuff icon to dispel it (out of combat)", "refresh",
        tip = "Player and party frames. Uses the right spell for the debuff type. In combat the game locks this, and clicks go to the frame as usual." },
      { "slider", "dispelTintAlpha", "Dispel color over the health bar", "refresh", min = 0, max = 0.8, step = 0.05, fmt = PCT },
      { "check", "dispelPulse", "Dispel border pulses", "refresh" },
      { "choice", "dispelIconPos", "Big icon of the debuff on the bar", "refresh", options = {
        { "right", "Right" }, { "left", "Left" }, { "center", "Center" }, { "none", "None" } } },
      { "slider", "dispelIconSize", "Big debuff icon size", "refresh", min = 12, max = 40, step = 1,
        tip = "Never taller than the health bar." },
      { "slider", "debuffSize", "Debuff icon size", "style", min = 12, max = 48, step = 1 },
      { "slider", "debuffTimerSize", "Debuff duration text size (0 hides)", "style", min = 0, max = 24, step = 1 },
      { "slider", "maxDebuffs", "Max debuff icons", "style", min = 1, max = 6, step = 1 },
    } },
    { "Buffs", {
      { "check", "pomIndicator", "Prayer of Mending marker (with jumps left)", "refresh",
        tip = "Its icon on the frame of whoever has it, with the number of jumps left on it. By default it sits next to the missing-buff icons; change that under position." },
      { "check", "pomOnlyMine", "Prayer of Mending: only mine", "refresh" },
      { "choice", "pomPos", "Prayer of Mending: position", "refresh", options = {
        { "HOTS", "In the HoT row (party)" }, { "MISSING", "Next to missing buffs" }, { "TOPRIGHT", "Top right" }, { "TOPLEFT", "Top left" }, { "BOTTOMRIGHT", "Bottom right" },
        { "BOTTOMLEFT", "Bottom left" }, { "TOP", "Top" }, { "BOTTOM", "Bottom" }, { "CENTER", "Center" },
        { "LEFT", "Left" }, { "RIGHT", "Right" } } },
      { "slider", "pomSize", "Prayer of Mending: size", "refresh", min = 10, max = 36, step = 1 },
      { "slider", "pomX", "Prayer of Mending: nudge left / right", "refresh", min = -60, max = 60, step = 1 },
      { "slider", "pomY", "Prayer of Mending: nudge down / up", "refresh", min = -40, max = 40, step = 1 },
      { "slider", "buffSize", "Buff icon size", "style", min = 8, max = 48, step = 1 },
      { "slider", "buffTimerSize", "Buff duration text size (0 hides)", "style", min = 0, max = 24, step = 1 },
      { "slider", "maxBuffs", "Max buff icons (0 hides)", "style", min = 0, max = 16, step = 1 },
      { "check", "missingBuffs", "Remind me of missing group buffs (out of combat)", "refresh" },
    } },
    { "XP bar", {
      { "check", "xpText", "Experience text on the XP bar (current / needed, left to level)", "xptext",
        tip = "Always shown on the game's experience bar. Hidden at max level." },
      { "check", "xpTextPercent", "XP text: show percent", "xptext" },
      { "check", "xpTextRested", "XP text: show rested XP", "xptext" },
      { "choice", "xpTextHover", "When I hover the XP bar", "xptext",
        options = { { "mine", "Keep Lumen's text (hide the game's)" }, { "game", "Show the game's text instead" } },
        tip = "The game shows its own XP text when you hover the bar, in the same spot. One of the two steps aside so you can read it." },
      { "check", "xpQuest", "XP text: show XP from finished quests not handed in", "xptext",
        tip = "Adds the XP waiting in quests that are done but not turned in yet." },
      { "check", "xpQuestZoneOnly", "Finished quests: only this zone", "xptext",
        tip = "Counts quests under this zone's heading in your quest log. Off: every finished quest." },
      { "check", "xpQuestOverlay", "Show that XP as a strip on the XP bar", "xptext" },
      { "color", "colorXpQuest", "Quest XP strip color", "xptext" },
      { "slider", "xpQuestAlpha", "Quest XP strip strength", "xptext", min = 0.1, max = 1, step = 0.05, fmt = PCT },
      { "slider", "xpTextSize", "XP text size", "xptext", min = 8, max = 20, step = 1 },
      { "slider", "xpTextY", "XP text: nudge down / up", "xptext", min = -40, max = 40, step = 1,
        tip = "To move it anywhere: turn on Unlock frames (General > Frames) and drag the blue box." },
      { "button", nil, "Put XP text back on the XP bar", fn = function() ns.ResetXPTextPosition() if ns.RefreshOptions then ns.RefreshOptions() end end },
    } },
    { "Play time", {
      { "check", "playTime", "Play time (this session and today)", "playtime",
        tip = "Today counts all your characters and starts over at midnight. Drag it while frames are unlocked." },
      { "check", "playTimeSession", "Show session time (since this character logged in)", "playtime" },
      { "check", "playTimeToday", "Show time played today", "playtime" },
      { "check", "playTimeLevel", "Show time played at this level", "playtime",
        tip = "Asks the server once when you log in or /reload (like /played), without printing it in chat." },
      { "slider", "playTimeSize", "Play time size", "playtime", min = 8, max = 32, step = 1 },
      { "color", "playTimeColor", "Play time color", "playtime" },
      { "choice", "playTimeFont", "Play time font", "playtime", options = ns.FLIGHT_FONTS },
      H("Sleeping bag"),
      { "check", "sleepTimer", "Show how long I've been in my sleeping bag", "playtime",
      tip = "A line in the play time box while you lie in the bag (a buff with \"sleep\", \"bedroll\" or \"camp\" in its name). Without such a buff it shows \"Resting\" and the time since your Zzz came on (inn, city or bag). Shows even with the play time turned off. /lumen sleep lists your buffs to pick the bag one." },
      { "check", "sleepRemind", "Remind me when the sleeping bag buff (Well-Rested) runs out", "refresh",
        tip = "Only when it runs out by itself, not when you get up early. Shows a button that uses your sleeping bag again (if it's in your bags). Right-click it to dismiss." },
      { "check", "sleepWarn", "Also warn before it runs out", "refresh",
        enabledIf = function() return ns.db.sleepRemind ~= false end },
      { "slider", "sleepWarnMins", "Warn this many minutes before", "refresh", min = 1, max = 30, step = 1,
        enabledIf = function() return ns.db.sleepRemind ~= false and ns.db.sleepWarn ~= false end },
    } },
    { "Low mana", {
      { "check", "lowMana", "Warn when mana gets low", "refresh" },
      { "slider", "lowManaPct", "Warn below this much mana", "refresh", min = 5, max = 80, step = 5,
        fmt = function(v) return ("%d%%"):format(v) end },
      { "choice", "lowManaStyle", "How to show it", "refresh", options = {
        { "both", "Flash the mana bar and a border around the frame" }, { "bar", "Flash the mana bar" },
        { "border", "Border around the frame" }, { "none", "Only the text below" } } },
      { "check", "lowManaText", "Show \"LOW MANA\" on the frame", "refresh" },
      { "slider", "lowManaTextSize", "Text size", "refresh", min = 8, max = 28, step = 1 },
      { "check", "lowManaPulse", "Pulse", "refresh" },
      { "slider", "lowManaAlpha", "Mana bar flash strength", "refresh", min = 0.2, max = 1, step = 0.05, fmt = PCT },
      { "color", "colorLowMana", "Warning color", "refresh" },
      { "check", "lowManaParty", "Also warn for party members' mana", "refresh",
        tip = "Off: only your own frames (player frame, and you in the party frames)." },
    } },
    { "Boats", {
      { "check", "boatTimer", "Boat and zeppelin times at the dock", "boattimer",
        tip = "The game has no timetable, so Lumen learns it: ride a boat from a dock twice (or stay aboard for a round trip) and from then on it shows when the next one arrives and leaves. A server restart shifts the times until you ride again." },
      { "slider", "boatRange", "Show within this many yards of a dock", "boattimer", min = 30, max = 500, step = 10 },
      { "check", "boatChat", "Say in chat when a departure or arrival is noted", "boattimer",
        tip = "So you can see it's learning. Type /lumen boats to see everything it knows." },
      { "slider", "boatSize", "Text size", "boattimer", min = 8, max = 28, step = 1 },
      { "button", nil, "Forget learned boat times", fn = function() if ns.ResetBoatTimes then ns.ResetBoatTimes() end end },
    } },
    { "Enchant hints", {
      { "check", "enchantHints", "Suggest enchants on gear that has none (item tooltip)", "refresh",
        tip = "Hover a weapon or armor piece without an enchant: Lumen lists good enchants and Leatherworking armor kits for that slot, for your role." },
      { "choice", "enchantRole", "Suggest for", "refresh", options = {
        { "auto", "My talents (automatic)" }, { "healer", "Healer" }, { "caster", "Caster" },
        { "strength", "Melee, strength" }, { "agility", "Melee, agility" }, { "tank", "Tank" } },
        enabledIf = function() return ns.db.enchantHints ~= false end },
      { "slider", "enchantHintCount", "Suggestions per item", "refresh", min = 1, max = 3, step = 1,
        enabledIf = function() return ns.db.enchantHints ~= false end },
      { "check", "enchantBetter", "Also on enchanted gear: show better enchants", "refresh",
        tip = "Only when Lumen knows the enchant on it and knows something better for your role.",
        enabledIf = function() return ns.db.enchantHints ~= false end },
      { "check", "enchantOwn", "Also show the best one I can make myself", "refresh",
        tip = "From your Enchanting / Leatherworking recipes. Open that window once (and after learning new recipes) so Lumen can read them.",
        enabledIf = function() return ns.db.enchantHints ~= false end },
    } },
    { "Flight timer", {
      { "check", "flightTimer", "Flight timer (time left on flight paths)", "refresh",
        tip = "Each route's time is learned the first time you fly it. Drag it while frames are unlocked." },
      { "choice", "flightTimeFont", "Flight time font", "flighttimer", options = ns.FLIGHT_FONTS },
      { "slider", "flightTimerSize", "Flight time size", "flighttimer", min = 16, max = 48, step = 1 },
      { "color", "flightTimeColor", "Flight time color", "flighttimer" },
      { "check", "flightDestShow", "Show destination name", "flighttimer" },
      { "choice", "flightDestFont", "Destination font", "flighttimer", options = ns.FLIGHT_FONTS },
      { "slider", "flightDestSize", "Destination size", "flighttimer", min = 8, max = 24, step = 1 },
      { "color", "flightDestColor", "Destination color", "flighttimer" },
      { "check", "flightBar", "Show progress bar", "flighttimer" },
      { "button", nil, "Preview flight timer", fn = function() ns.FlightTimerPreview(true) end },
    } },
  } },
  { "Party", scope = PARTY, subs = {
    { "Frame", {
      { "check", "hideBlizzard", "Hide Blizzard party frames", "blizzard" },
      { "button", nil, "Reset party frame position", fn = ResetPartyPosition },
      { "choice", "orientation", "Direction", "layout",
        options = { { "vertical", "Vertical" }, { "horizontal", "Horizontal" } } },
      { "slider", "width", "Width", "layout", min = 60, max = 250, step = 1 },
      { "slider", "height", "Height", "layout", min = 24, max = 120, step = 1 },
      { "slider", "spacing", "Spacing", "layout", min = 0, max = 30, step = 1 },
      { "check", "showPlayer", "Show myself in the party frames", "layout" },
      { "check", "sortByRole", "Sort by role (tank, healer, damage)", "layout" },
      { "choice", "partyPortrait", "Round portrait", "portrait", options = PORTRAITS },
      { "slider", "rangeAlpha", "Out of range opacity", "refresh", min = 0.1, max = 1, step = 0.05, fmt = PCT },
      { "check", "partyNameClassColor", "Color names by class", "refresh" },
      { "slider", "nameColorLighten", "Lighten class-colored names", "refresh", min = 0, max = 0.8, step = 0.05, fmt = PCT,
        tip = "Mixes the class color with white so names stand out on the health bar. Also used for target names." },
      { "check", "partyPvP", "Show PvP flag", "refresh",
        tip = "Size and nudges: Player > Frame." },
    } },
    { "Name and roles", NameTab("", "other",
      { "slider", "partyClassIconSize", "Class icon size", "style", min = 6, max = 40, step = 1 },
      { "check", "partyClassIconFree", "Place the class icon anywhere on the frame", "style",
        tip = "Off: by the name. Needs Show class icon (above)." },
      { "grid", "partyClassIconPos", "Class icon position", "style" },
      { "slider", "partyClassIconX", "Class icon: nudge left / right", "style", min = -60, max = 60, step = 1 },
      { "slider", "partyClassIconY", "Class icon: nudge down / up", "style", min = -30, max = 30, step = 1 }) },
    { "Health", HealthTab("", OUTSIDE2, nil) },
    { "Combat text", CombatTab("", "party") },
    { "Mana", ManaTab("",
      { "choice", "partyPower", "Mana bars", "refresh",
        options = { { "none", "None" }, { "healers", "Healers only" }, { "all", "Everyone" } } },
      { "slider", "powerHeight", "Mana bar height", "style", min = 2, max = 30, step = 1 }) },
    { "Buffs and debuffs", {
      H("Debuffs"),
      { "check", "partyShowDebuffs", "Show debuffs", "style" },
      { "choice", "partyDebuffPos", "Debuff position", "style", options = ICONPOS,
        tip = "Below or above needs enough frame spacing (Frame tab)." },
      H("Buffs"),
      { "check", "partyShowBuffs", "Show buffs", "style" },
      { "check", "partyHotsOnly", "Only HoTs (hide Fortitude, Mark of the Wild and other long buffs)", "refresh",
        tip = "Buffs of 5 minutes or more are hidden. Prayer of Mending has its own icon in the HoT row." },
      { "slider", "auraGap", "Extra space between the frame and icons beside it", "style", min = -4, max = 20, step = 1,
        tip = "Icons outside the frame already clear the red aggro border. Raise this for more room (all frames)." },
      { "check", "tankAllHots", "On tanks: HoTs from every healer (green border)", "refresh",
        tip = "Out of combat they are read live. In combat the game hides party buffs, so the ones seen before the pull are shown until they would run out; HoTs other healers cast during the fight can't be seen." },
      { "check", "partyAllBuffs", "Show other people's buffs and HoTs too", "refresh",
        tip = "Off: only what you cast." },
      { "check", "partySplitBuffs", "Long buffs (Fortitude...) on their own line, HoTs on another", "style",
        tip = "Buffs over 5 minutes or without a timer go on the second line." },
      { "choice", "partyBuffPos", "Buff position", "style", options = ICONPOS,
        tip = "Below or above needs enough frame spacing (Frame tab) so the icons don't overlap the next frame." },
      H("Missing buff icon (out of combat)"),
      Own("", { "choice", "missingWhere", "Where", "style", options = MISSINGWHERE,
        tip = "Above or below sits outside the frame, like the threat sign over a nameplate. The nudge sliders still move it." }),
      Own("", { "grid", "missingPos", "Spot on the frame", "style",
        enabledIf = function() local v = ns.db["missingWhere"]; if v == nil then v = ns.db.missingWhere end return (v or "inside") == "inside" end }),
      Own("", { "slider", "missingX", "Nudge left / right", "style", min = -150, max = 150, step = 1 }),
      Own("", { "slider", "missingY", "Nudge down / up", "style", min = -80, max = 80, step = 1 }),
      Own("", { "slider", "missingSize", "Size", "style", min = 8, max = 40, step = 1 }),
      H("Icon sizes and counts: General tab"),
    } },
  } },
  { "Player", scope = PLAYER, subs = {
    { "Frame", {
      { "check", "hidePlayerFrame", "Use Lumen player frame", "blizzard",
        tip = "Replaces Blizzard's player frame in the same spot. Turning it off needs a /reload." },
      { "button", nil, "Reset to Blizzard's spot", fn = ResetPlayerPosition },
      { "slider", "playerWidth", "Width", "player", min = 120, max = 400, step = 1 },
      { "slider", "playerHeight", "Height", "player", min = 30, max = 120, step = 1 },
      { "choice", "playerPortrait", "Round portrait", "portrait", options = PORTRAITS },
      { "choice", "playerBorder", "Classic border", "player", options = BORDER_STYLES },
      { "check", "playerHealthDetached", "Detach health bar (move it anywhere)", "player",
        tip = "Moves your health bar out of the player frame into its own box. Use Unlock frames to drag it." },
      { "slider", "detachedWidth", "Detached bar width", "player", min = 60, max = 600, step = 1 },
      { "slider", "detachedHeight", "Detached bar height", "player", min = 6, max = 80, step = 1 },
    } },
    { "Name and roles", NameTab("player_", "player",
      { "check", "playerClassIcon", "Small class icon by the name", "style",
        tip = "Needs Show class icon. Turn off if the portrait already shows your class." }) },
    { "Health", HealthTab("player_", OUTSIDE2, nil) },
    { "Combat text", CombatTab("player_", "player") },
    { "Mana", ManaTab("player_",
      { "check", "playerPower", "Show mana bar", "refresh" },
      { "slider", "playerPowerHeight", "Mana bar height", "style", min = 2, max = 40, step = 1 },
      { "check", "smoothMana", "Smooth mana bar (glides as mana comes in)", "refresh",
        tip = "Updates on every mana change the game sends and animates between them." },
      { "choice", "playerPowerMax", "Show max mana", "refresh",
        options = { { "same", "No" }, { "currentmax", "Current / max" },
          { "currentmaxpct", "Current / max (percent)" }, { "separate", "Max mana as its own text" } },
        tip = "Its own text: place it with the max mana settings below. The main mana text then shows current mana (or the Mana text choice)." },
      H("Max mana text (only with 'Max mana as its own text')"),
      { "grid", "playerMaxManaPos", "Max mana text position", "style", enabledIf = function() return ns.db.playerPowerMax == "separate" end,
        tip = "Spot on the mana bar. Use the nudges to move it outside the bar." },
      { "slider", "playerMaxManaX", "Max mana: nudge left / right", "style", min = -200, max = 200, step = 1, enabledIf = function() return ns.db.playerPowerMax == "separate" end },
      { "slider", "playerMaxManaY", "Max mana: nudge down / up", "style", min = -100, max = 100, step = 1, enabledIf = function() return ns.db.playerPowerMax == "separate" end },
      { "slider", "playerMaxManaSize", "Max mana text size", "style", min = 6, max = 24, step = 1, enabledIf = function() return ns.db.playerPowerMax == "separate" end },
      { "color", "colorMaxPowerText", "Max mana text color", "style", enabledIf = function() return ns.db.playerPowerMax == "separate" end },
      { "button", nil, "Reset max mana text", fn = function()
          local db, d = ns.db, ns.defaults
          db.playerMaxManaPos, db.playerMaxManaX, db.playerMaxManaY, db.playerMaxManaSize =
            d.playerMaxManaPos, d.playerMaxManaX, d.playerMaxManaY, d.playerMaxManaSize
          Refresh()
        end, tip = "Back to the right side of the mana bar at the default size." },
      { "check", "manaTimer", "Show time until mana is full", "refresh",
        tip = "Uses your current mana regeneration, including the five-second rule after casting. Hidden at full mana. Also shows on your own party frame." },
      { "choice", "manaTimerPos", "Time until full position", "refresh",
        options = { { "RIGHT", "Inside the bar, right" }, { "LEFT", "Inside the bar, left" },
          { "OUTSIDE", "Right of the bar" }, { "BELOW", "Below the bar" } } },
      { "slider", "manaTimerSize", "Time until full text size", "refresh", min = 6, max = 18, step = 1 }) },
    { "Buffs and debuffs", {
      H("Debuffs"),
      { "check", "playerShowDebuffs", "Show debuffs", "style" },
      { "choice", "playerDebuffPos", "Debuff position", "player", options = ICONPOS_FREE,
        tip = "Free: turn on Unlock frames (General) and drag the blue 'Lumen debuffs' handle." },
      { "slider", "playerDebuffX", "Debuffs: nudge left / right", "style", min = -100, max = 100, step = 1 },
      { "slider", "playerDebuffY", "Debuffs: nudge down / up", "style", min = -100, max = 100, step = 1 },
      { "button", nil, "Reset debuff position", fn = function() ResetIconPosition("debuff") end,
        tip = "Back to the default spot for the position chosen above (clears nudges and the dragged spot)." },
      H("Buffs"),
      { "check", "playerShowBuffs", "Show buffs", "style" },
      { "choice", "playerBuffPos", "Buff position", "player", options = ICONPOS_FREE,
        tip = "Free: turn on Unlock frames (General) and drag the blue 'Lumen buffs' handle." },
      { "slider", "playerBuffX", "Buffs: nudge left / right", "style", min = -100, max = 100, step = 1 },
      { "slider", "playerBuffY", "Buffs: nudge down / up", "style", min = -100, max = 100, step = 1 },
      { "button", nil, "Reset buff position", fn = function() ResetIconPosition("buff") end,
        tip = "Back to the default spot for the position chosen above (clears nudges and the dragged spot)." },
      { "check", "playerAllBuffs", "Show all my buffs, not only ones I cast", "refresh" },
      H("Missing buff icon (out of combat)"),
      Own("player_", { "choice", "missingWhere", "Where", "style", options = MISSINGWHERE,
        tip = "Above or below sits outside the frame, like the threat sign over a nameplate. The nudge sliders still move it." }),
      Own("player_", { "grid", "missingPos", "Spot on the frame", "style",
        enabledIf = function() local v = ns.db["player_missingWhere"]; if v == nil then v = ns.db.missingWhere end return (v or "inside") == "inside" end }),
      Own("player_", { "slider", "missingX", "Nudge left / right", "style", min = -150, max = 150, step = 1 }),
      Own("player_", { "slider", "missingY", "Nudge down / up", "style", min = -80, max = 80, step = 1 }),
      Own("player_", { "slider", "missingSize", "Size", "style", min = 8, max = 40, step = 1 }),
    } },
    { "Icons", {
      H("In-combat icon"),
      { "check", "playerCombatIcon", "Show in-combat icon (upper left corner)", "combaticon" },
      { "slider", "playerCombatIconSize", "In-combat icon size", "combaticon", min = 10, max = 40, step = 1 },
      { "slider", "playerCombatIconX", "In-combat icon: nudge left / right", "combaticon", min = -60, max = 60, step = 1 },
      { "slider", "playerCombatIconY", "In-combat icon: nudge down / up", "combaticon", min = -40, max = 40, step = 1 },
      { "check", "playerCombatIconPulse", "In-combat icon pulses", "combaticon" },
      H("Resting Zzz"),
      { "check", "playerRestIcon", "Show resting Zzz (inn or city)", "combaticon",
        tip = "Unlock frames, then drag the Zzz anywhere on or around the player frame." },
      { "slider", "playerRestIconSize", "Resting Zzz size", "combaticon", min = 8, max = 64, step = 1 },
      { "check", "playerRestIconPulse", "Resting Zzz pulses", "combaticon" },
      { "button", nil, "Put the Zzz back in the corner", fn = function()
        ns.db.playerRestIconX, ns.db.playerRestIconY = nil, nil
        if ns.UpdateRestIcon then ns.UpdateRestIcon() end
      end },
      H("PvP flag"),
      { "check", "playerPvP", "Show PvP flag", "refresh" },
      { "choice", "pvpPos", "PvP flag position (player and party)", "refresh",
        options = { { "portrait", "On the portrait (timer under it)" }, { "left", "Left of the portrait (timer left of it)" } },
        tip = "Without a portrait, the flag sits in the frame's top left corner." },
      { "check", "playerPvPTimer", "Show PvP timer (time until the flag drops)", "refresh" },
      { "slider", "pvpIconSize", "PvP icon size (player and party)", "refresh", min = 12, max = 48, step = 1 },
      { "slider", "pvpTimerSize", "PvP timer text size", "refresh", min = 6, max = 20, step = 1 },
      { "slider", "pvpX", "PvP icon: nudge left / right", "refresh", min = -100, max = 100, step = 1 },
      { "slider", "pvpY", "PvP icon: nudge down / up", "refresh", min = -60, max = 60, step = 1 },
    } },
  } },
  { "Target", scope = TARGET, subs = {
    { "Frame", {
      { "check", "hideTargetFrame", "Use Lumen target frame", "targetframe",
        tip = "Replaces Blizzard's target frame (and its target of target). Turning it off needs a /reload. Use Unlock frames (General) to drag it." },
      { "button", nil, "Reset target position", fn = function() ns.ResetTargetPosition("target") end },
      { "slider", "targetWidth", "Width", "target", min = 120, max = 400, step = 1 },
      { "slider", "targetHeight", "Height", "target", min = 30, max = 120, step = 1 },
      { "check", "targetMarkerMenu", "Right-click the portrait to set a raid marker (skull, cross...)", "refresh",
        tip = "A row of the eight markers pops up above the portrait. Picking the one it already has removes it. In a group only the leader or an assistant can mark." },
      { "choice", "targetPortrait", "Round portrait (right side)", "target", options = PORTRAITS },
      { "choice", "targetBorder", "Classic border", "targetborder", options = BORDER_STYLES,
        tip = "Around the frame and portrait, like the player frame. With the elite/rare border style, that border replaces it on elites and rares; the dragon sits on top of it." },
      { "check", "targetTapIndicator", "Show when the mob is tagged by someone else (grey bar)", "refresh",
        tip = "Tagged by a player outside your group: you get no loot or XP from it. Also used on the target of target." },
      { "check", "targetTapPortrait", "Tagged: grey portrait too", "refresh" },
      { "check", "targetTapText", "Tagged: show \"Tagged by others\" above the frame", "refresh" },
      { "check", "targetNameClassColor", "Color player names by class", "refresh" },
    } },
    { "Name and roles", NameTab("target_", "target") },
    { "Health", HealthTab("target_", OUTSIDE2, {
      { "check", "targetReaction", "Color NPC health bars by reaction (red, yellow, green)", "refresh",
        tip = "Only when Colors > Health bar color is Class color. Players keep their class color; grey means tapped by someone else." } },
      { "choice", "targetEnemyText", "Health text on enemies", "refresh",
        options = { { "percent", "Percent" }, { "current", "Current health" }, { "deficit", "Missing health" },
          { "same", "Same as below" }, { "none", "None" } },
        tip = "Enemies use this; friendly targets use the Health text choice below." }) },
    { "Combat text", CombatTab("target_", "target") },
    { "Mana", ManaTab("target_",
      { "check", "targetPower", "Show mana / power bar", "target" },
      { "slider", "targetPowerHeight", "Power bar height", "target", min = 2, max = 40, step = 1 }) },
    { "Buffs and debuffs", {
      H("Debuffs"),
      { "check", "targetShowDebuffs", "Show debuffs", "targetstyle" },
      { "check", "targetOnlyMyDebuffs", "Enemies: only debuffs I applied", "refresh" },
      { "check", "trackMyDebuffs", "Enemies in combat: track my own debuffs", "refresh",
        tip = "The game hides enemy debuffs from addons in combat. This shows the ones you cast yourself, tracked by Lumen. Type /lumen dots to see what it tracks." },
      { "choice", "targetDebuffPos", "Debuff position", "targetstyle", options = ICONPOS_FREE,
        tip = "Free: turn on Unlock frames (General) and drag the blue 'Lumen target debuffs' handle." },
      { "slider", "targetDebuffX", "Debuffs: nudge left / right", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "targetDebuffY", "Debuffs: nudge down / up", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "targetMaxDebuffs", "Max debuffs", "targetstyle", min = 0, max = 6, step = 1 },
      { "button", nil, "Reset debuff position", fn = function() ns.ResetTargetAuras("target", "Debuff") end,
        tip = "Back to the default spot for the position chosen above (clears nudges and the dragged spot)." },
      H("Buffs"),
      { "check", "targetShowBuffs", "Show buffs", "targetstyle" },
      { "check", "targetAllBuffs", "Friends: show all buffs (not only mine)", "refresh" },
      { "choice", "targetBuffPos", "Buff position", "targetstyle", options = ICONPOS_FREE,
        tip = "Enemies: all their buffs, ones you can purge or steal outlined blue. Friendly targets: your buffs and HoTs. Free: drag the blue 'Lumen target buffs' handle while unlocked." },
      { "slider", "targetBuffX", "Buffs: nudge left / right", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "targetBuffY", "Buffs: nudge down / up", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "targetMaxBuffs", "Max buffs", "targetstyle", min = 0, max = 16, step = 1 },
      { "button", nil, "Reset buff position", fn = function() ns.ResetTargetAuras("target", "Buff") end,
        tip = "Back to the default spot for the position chosen above (clears nudges and the dragged spot)." },
    } },
    { "Class icon", {
      { "check", "targetClassIcon", "Class icon on player targets", "refresh" },
      { "choice", "targetClassIconPos", "Class icon position", "refresh",
        options = { { "portrait", "Corner of the portrait" }, { "left", "Left of the frame" },
          { "topleft", "Above the frame (left)" }, { "inside", "Inside the bar (left)" } } },
      { "slider", "targetClassIconSize", "Class icon size", "refresh", min = 10, max = 40, step = 1 },
      { "slider", "targetClassIconX", "Class icon: nudge left / right", "refresh", min = -100, max = 100, step = 1 },
      { "slider", "targetClassIconY", "Class icon: nudge down / up", "refresh", min = -100, max = 100, step = 1 },
    } },
    { "Reaction and elite", {
      H("Friendly or hostile"),
      { "choice", "targetReactionStyle", "Show friendly / hostile as", "targetborder", options = REACT_STYLES,
        get = ReactGet("targetReactionStyle", "targetReactionBorder"),
        tip = "Green friendly, yellow neutral, orange unfriendly, red hostile. Colors below are shared with the target of target." },
      { "slider", "reactionBandAlpha", "Band strength", "targetborder", min = 0.2, max = 1, step = 0.05, fmt = PCT },
      { "slider", "reactionBorderSize", "Reaction border thickness (border style)", "targetborder", min = 1, max = 8, step = 1 },
      { "slider", "reactionBorderAlpha", "Reaction border opacity", "targetborder", min = 0.2, max = 1, step = 0.05, fmt = PCT },
      { "color", "reactColor_friendly", "Reaction: friendly", "targetborder" },
      { "color", "reactColor_neutral", "Reaction: neutral", "targetborder" },
      { "color", "reactColor_unfriendly", "Reaction: unfriendly", "targetborder" },
      { "color", "reactColor_hostile", "Reaction: hostile", "targetborder" },
      H("Elite and rare"),
      { "check", "targetEliteBorder", "Mark elites (gold) and rares (silver)", "target" },
      { "choice", "targetEliteStyle", "Elite and rare look", "refresh",
        options = { { "dragon", "WoW dragon around the portrait" }, { "border", "Classic border around the frame" } },
        tip = "The dragon needs the round portrait; without it the border is used." },
      { "slider", "targetEliteArtScale", "Dragon size", "refresh", min = 0.6, max = 1.6, step = 0.05, fmt = PCT },
      { "slider", "targetEliteArtX", "Dragon: nudge left / right", "refresh", min = -40, max = 40, step = 1 },
      { "slider", "targetEliteArtY", "Dragon: nudge down / up", "refresh", min = -40, max = 40, step = 1 },
    } },
    { "Cast bar", {
      { "check", "targetCastbar", "Cast bar under the target", "castbar",
        tip = "Turn on Unlock frames (General) to see a sample bar while you place it." },
      { "slider", "targetCastHeight", "Cast bar height", "castbar", min = 8, max = 30, step = 1 },
      { "slider", "targetCastWidth", "Cast bar width (0 = same as frame)", "castbar", min = 0, max = 500, step = 1 },
      { "slider", "targetCastX", "Cast bar: nudge left / right", "castbar", min = -200, max = 200, step = 1 },
      { "slider", "targetCastY", "Cast bar: nudge down / up", "castbar", min = -150, max = 150, step = 1 },
      { "button", nil, "Reset cast bar", fn = function() ns.ResetTargetCastbar() end,
        tip = "Back under the target frame at the default size." },
    } },
  } },
  { "Target of target", scope = TOT, subs = {
    { "Frame", {
      { "check", "showToT", "Show target of target", "target" },
      { "button", nil, "Reset target of target position", fn = function() ns.ResetTargetPosition("tot") end,
        tip = "Puts it back at the lower right of the target frame." },
      { "slider", "totWidth", "Width", "target", min = 60, max = 250, step = 1 },
      { "slider", "totHeight", "Height", "target", min = 16, max = 60, step = 1 },
      { "choice", "totBorder", "Classic border", "targetborder", options = BORDER_STYLES },
      { "check", "totNameClassColor", "Color player names by class", "refresh" },
      { "choice", "totReactionStyle", "Show friendly / hostile as", "targetborder", options = REACT_STYLES,
        get = ReactGet("totReactionStyle", "totReactionBorder"),
        tip = "Green friendly, yellow neutral, orange unfriendly, red hostile. Colors: Target > Frame." },
    } },
    { "Name and roles", NameTab("tot_", "tot") },
    { "Health", HealthTab("tot_", OUTSIDE2, nil) },
    { "Combat text", CombatTab("tot_", "tot") },
    { "Mana", ManaTab("tot_",
      { "check", "totPower", "Show mana / power bar", "target" },
      { "slider", "totPowerHeight", "Power bar height", "target", min = 2, max = 20, step = 1 }) },
    { "Buffs and debuffs", {
      H("Debuffs"),
      { "check", "totShowDebuffs", "Show debuffs (dispellable ones on friends, mine on enemies)", "targetstyle" },
      { "choice", "totDebuffPos", "Debuff position", "targetstyle", options = ICONPOS_FREE,
        tip = "Free: turn on Unlock frames (General) and drag the blue 'Lumen ToT debuffs' handle." },
      { "slider", "totDebuffX", "Debuffs: nudge left / right", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "totDebuffY", "Debuffs: nudge down / up", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "totMaxDebuffs", "Max debuffs", "targetstyle", min = 1, max = 6, step = 1 },
      { "button", nil, "Reset debuff position", fn = function() ns.ResetTargetAuras("tot", "Debuff") end },
      H("Buffs"),
      { "check", "totShowBuffs", "Show buffs", "targetstyle" },
      { "choice", "totBuffPos", "Buff position", "targetstyle", options = ICONPOS_FREE,
        tip = "Free: turn on Unlock frames (General) and drag the blue 'Lumen ToT buffs' handle." },
      { "slider", "totBuffX", "Buffs: nudge left / right", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "totBuffY", "Buffs: nudge down / up", "targetstyle", min = -100, max = 100, step = 1 },
      { "slider", "totMaxBuffs", "Max buffs (0 hides)", "targetstyle", min = 0, max = 16, step = 1 },
      { "button", nil, "Reset buff position", fn = function() ns.ResetTargetAuras("tot", "Buff") end },
    } },
  } },
  { "Nameplates", {
    H(NAMEPLATES),
    { "check", "npThreat", "Show threat signs on enemy nameplates", "nameplates",
      tip = "Adds a small icon next to Blizzard's nameplates. The plates themselves are not changed. Nameplates the game protects (some instances) can't get signs." },
    { "check", "npShow_aggro", "It's attacking me (red warning sign)", "nameplates" },
    { "color", "npColor_aggro", "Attacking me: color", "nameplates" },
    { "check", "npPulse", "Pulse the warning sign", "nameplates" },
    { "check", "npShow_medium", "About to pull it, my threat is above the tank's (orange !)", "nameplates" },
    { "color", "npColor_medium", "About to pull: color", "nameplates" },
    { "check", "npShow_low", "In combat, not after me (small green check)", "nameplates" },
    { "color", "npColor_low", "Low threat: color", "nameplates" },
    { "slider", "npIconSize", "Icon size", "nameplates", min = 8, max = 48, step = 1 },
    { "choice", "npPos", "Position", "nameplates",
      options = { { "RIGHT", "Right of the health bar" }, { "LEFT", "Left of the health bar" }, { "TOP", "Above the name" } } },
    { "slider", "npX", "Nudge left / right", "nameplates", min = -60, max = 60, step = 1 },
    { "slider", "npY", "Nudge down / up", "nameplates", min = -40, max = 40, step = 1 },
    H("Raid markers"),
    { "check", "npMarker", "Show raid markers (skull, X ...) where I choose", "nameplates",
      tip = "Moves the plate's own marker to the spot you pick, so it never shows twice. Set apart from the threat sign: each has its own position." },
    { "slider", "npMarkerSize", "Marker size", "nameplates", min = 10, max = 48, step = 1,
      enabledIf = function() return ns.db.npMarker end },
    { "choice", "npMarkerPos", "Marker position", "nameplates",
      options = { { "TOP", "Above the name" }, { "LEFT", "Left of the health bar" }, { "RIGHT", "Right of the health bar" } },
      enabledIf = function() return ns.db.npMarker end },
    { "slider", "npMarkerX", "Marker: nudge left / right", "nameplates", min = -60, max = 60, step = 1,
      enabledIf = function() return ns.db.npMarker end },
    { "slider", "npMarkerY", "Marker: nudge down / up", "nameplates", min = -40, max = 40, step = 1,
      enabledIf = function() return ns.db.npMarker end },
    H("Prayer of Mending"),
    { "check", "npPom", "Show Prayer of Mending on friendly players' nameplates", "nameplates",
      tip = "Its icon left of their name, with the jumps left. The game hides friendly nameplates' details in dungeons." },
    { "slider", "npPomSize", "Prayer of Mending: icon size", "nameplates", min = 10, max = 36, step = 1,
      enabledIf = function() return ns.db.npPom ~= false end },
  } },
  { "Colors", {
    H(BOTH),
    { "choice", "healthColorMode", "Health bar color", "refresh",
      options = { { "class", "Class color" }, { "gradient", "Green > yellow > red by health" }, { "custom", "One custom color" } } },
    { "color", "colorHigh", "Gradient: full health", "refresh" },
    { "color", "colorMid", "Gradient: half health", "refresh" },
    { "color", "colorLow", "Gradient: low health", "refresh" },
    { "color", "colorCustom", "Custom color", "refresh" },
    { "check", "missingArea", "Red missing-health area", "refresh" },
    { "color", "colorMissing", "Missing-health area", "refresh" },
    { "slider", "barSoftness", "Softer colors (0 = full colors)", "targetborder", min = 0, max = 1, step = 0.05, fmt = PCT,
      tip = "Mutes the health and mana bars, the friendly / hostile border colors and the PvP flag on all frames. The red aggro warning stays bright." },
    { "button", nil, "Reset colors to defaults", fn = function()
      for _, k in ipairs({ "colorHigh", "colorMid", "colorLow", "colorCustom", "colorMissing" }) do
        local d = ns.defaults[k]
        ns.db[k] = { r = d.r, g = d.g, b = d.b }
      end
      ns.db.healthColorMode = ns.defaults.healthColorMode
      ns.RefreshAll()
      if ns.RefreshOptions then ns.RefreshOptions() end
    end, tip = "Text colors are on each frame's Health and Mana tabs." },
  } },
  { "Combat feedback", ownSubs = true, subs = {
    { "Health line", {
    H("Health line (marks where the health ends)"),
    { "check", "healthMarker_target", "Target frame", "style" },
    { "check", "healthMarker_tot", "Target of target", "style" },
    { "check", "healthMarker_player", "Player frame", "style" },
    { "check", "healthMarker_party", "Party frames", "style" },
    { "slider", "healthMarkerWidth", "Line width", "style", min = 1, max = 5, step = 1 },
    { "color", "colorHealthMarker", "Line color", "style" },
    } },
    { "Incoming heals", {
    H("Friendly frames"),
    { "check", "healPrediction", "Show incoming heals", "refresh",
      tip = "A light green bar after the health: heals being cast on this player." },
    { "color", "colorHealPred", "Incoming heals color", "style" },
    { "check", "critPrediction", "Show what a crit would add", "refresh",
      tip = "A gold band right after the incoming heals: the extra healing if those heals crit." },
    { "slider", "critPredBonus", "Crit bonus", "style", min = 25, max = 150, step = 5,
      fmt = function(v) return ("+%d%%"):format(v) end,
      tip = "How much more a crit heals. +50% is normal; raise it if talents make your crits bigger." },
    { "check", "critPredFull", "Crit band uses the full bar height", "style",
      tip = "On: covers the whole bar height. Off: a thin band along the top, so it stays apart from HoT segments." },
    { "check", "critPredByChance", "Crit band brighter with higher crit chance", "style" },
    { "slider", "critPredAlpha", "Crit band strength", "style", min = 0.2, max = 1, step = 0.05, fmt = PCT },
    { "color", "colorCritPred", "Crit band color", "style" },
    } },
    { "HoTs and DoTs", {
    { "check", "hotPrediction", "Show healing HoTs will still do", "refresh",
      tip = "Up to 5 segments after the incoming heals, one per HoT (yours and other healers'), each fainter than the last. Estimated from the spell tooltips." },
    { "choice", "hotPredPlace", "Where HoT segments go", "refresh", options = {
      { "auto", "Auto: after the health, or inwards from the end when full" },
      { "after", "After the health (hidden when full)" },
      { "end", "Inwards from the end of the bar" } },
      tip = "After the health there is no room when the player is at (nearly) full health, so the segments fall off the bar. Type /lumen hots to see what the estimate finds on you and your target." },
    { "choice", "hotPredColorMode", "HoT tick colors", "refresh", options = {
      { "gradient", "Fade from one color to another" },
      { "frombar", "Fade from the health bar's color to the end color" }, { "perhot", "Each HoT its own color" },
      { "single", "One color, ticks fainter" } },
      tip = "Each HoT is split into its ticks still to come. Fade: the ticks run from the start color (next to the health) to the end color." },
    { "color", "colorHotGradStart", "Fade: start color", "refresh" },
    { "color", "colorHotGradEnd", "Fade: end color", "refresh" },
    { "color", "colorHotPred", "HoT healing color (one color)", "style" },
    { "color", "colorHotPred1", "HoT color 1", "refresh" },
    { "color", "colorHotPred2", "HoT color 2", "refresh" },
    { "color", "colorHotPred3", "HoT color 3", "refresh" },
    { "color", "colorHotPred4", "HoT color 4", "refresh" },
    { "color", "colorHotPred5", "HoT color 5", "refresh" },
    { "slider", "hotPredAlpha", "HoT segments: strength of the first", "style", min = 0.2, max = 1, step = 0.05, fmt = PCT },
    { "check", "partyDotPrediction", "Friendly frames: show damage DoTs on them will still do", "refresh",
      tip = "Up to 5 segments eating into the end of the health, one per DoT, each fainter. Estimated from the spell tooltips; in combat the game may hide new DoTs." },
    { "color", "colorPartyDotPred", "DoT damage color (friendly frames)", "style" },
    { "slider", "partyDotAlpha", "DoT segments: strength of the first", "style", min = 0.2, max = 1, step = 0.05, fmt = PCT },
    { "check", "absorbPrediction", "Show shields (absorbs)", "refresh" },
    { "color", "colorAbsorbPred", "Shield color", "style" },
    H("Enemy target"),
    { "check", "dotPrediction", "Show damage my DoTs will still do", "refresh",
      tip = "A dark part at the end of the health bar. Estimated from your spell tooltips, for DoTs Lumen tracks (Target > Buffs and debuffs)." },
    { "color", "colorDotPred", "DoT damage color", "style" },
    } },
  } },
  { "Level and class circles", {
    H(BOTH),
    H("Turn the circles on and pick their ring per frame: Party / Player / Target / Target of target > Name and roles."),
    { "slider", "badgeRingX", "Gold ring: nudge left / right", "style", min = -10, max = 10, step = 0.5,
      fmt = function(v) return ("%.1f"):format(v) end,
      tip = "Centers the gold / stone ring on the level and class circles." },
    { "slider", "badgeRingY", "Gold ring: nudge down / up", "style", min = -10, max = 10, step = 0.5,
      fmt = function(v) return ("%.1f"):format(v) end },
    { "slider", "badgeRingScale", "Gold ring size", "style", min = 1, max = 2.2, step = 0.05, fmt = PCT },
    { "slider", "badgeFillShade", "Circle background: lightness", "style", min = 0, max = 0.6, step = 0.05, fmt = PCT,
      tip = "0% is black. Higher gives a softer gray behind the number." },
    { "slider", "badgeFillAlpha", "Circle background: opacity", "style", min = 0, max = 1, step = 0.05, fmt = PCT },
    { "slider", "badgeTextX", "Number in the circle: nudge left / right", "style", min = -5, max = 5, step = 0.5,
      fmt = function(v) return ("%.1f"):format(v) end,
      tip = "Centers the level number inside its circle on every frame." },
    { "slider", "badgeTextY", "Number in the circle: nudge down / up", "style", min = -5, max = 5, step = 0.5,
      fmt = function(v) return ("%.1f"):format(v) end },
    { "color", "levelBadgeBorderColor", "Thin ring and gold line color", "player",
      tip = "Also the color of the \"Gold line\" frame border (Player / Target / Target of target > Frame)." },
  } },
  { "Raid", {
    H("Raid frames"),
    { "check", "raidFrames", "Use Lumen raid frames", "layout",
      tip = "Shown only in a raid; the party frames hide there. Unlock frames to drag them by their own bar." },
    { "check", "hideBlizzardRaid", "Hide Blizzard raid frames", "blizzard",
      tip = "Needs /reload to bring them back." },
    { "slider", "raidWidth", "Width", "layout", min = 40, max = 200, step = 1 },
    { "slider", "raidHeight", "Height", "layout", min = 20, max = 100, step = 1 },
    { "slider", "raidSpacing", "Spacing", "layout", min = 0, max = 20, step = 1 },
    { "choice", "raidPower", "Mana bars", "layout", options = {
      { "none", "None" }, { "healers", "Healers only" }, { "all", "Everyone" } } },
    { "slider", "raidPowerHeight", "Mana bar height", "layout", min = 1, max = 10, step = 1 },
    { "slider", "raidMaxDebuffs", "Debuff icons", "layout", min = 0, max = 6, step = 1 },
    { "slider", "raidMaxBuffs", "Buff icons (your HoTs)", "layout", min = 0, max = 6, step = 1 },
    { "check", "raidGroupsHorizontal", "Groups as rows instead of columns", "layout" },
    { "check", "raidSortByRole", "Sort by role instead of group", "layout" },
    H("Missing buff icon"),
    { "grid", "raidMissingPos", "Spot on the frame", "style" },
    { "slider", "raidMissingX", "Nudge left / right", "style", min = -100, max = 100, step = 1 },
    { "slider", "raidMissingY", "Nudge down / up", "style", min = -60, max = 60, step = 1 },
    { "slider", "raidMissingSize", "Size", "style", min = 8, max = 40, step = 1 },
    H("Pet frames: settings are on the Pets tab"),
  } },
  { "Pets", scope = PETS, subs = {
    { "Frame", {
      { "check", "petFrames", "Show pet frames (hunter, warlock and yours)", "layout",
        tip = "Small frames next to the party frames. Click casting works on them too." },
      { "choice", "petPos", "Where", "layout", options = {
        { "below", "Under the party frames" }, { "right", "Right of the party frames" } } },
      { "slider", "petHeight", "Height", "layout", min = 12, max = 60, step = 1 },
      { "slider", "petX", "Nudge left / right", "layout", min = -200, max = 200, step = 1 },
      { "slider", "petY", "Nudge down / up", "layout", min = -200, max = 200, step = 1 },
    } },
    { "Name", NameTab("pet_", "other") },
    { "Health", HealthTab("pet_", OUTSIDE2, nil) },
    { "Buffs and debuffs", {
      H("Debuffs"),
      { "check", "petShowDebuffs", "Show debuffs", "style" },
      { "choice", "petDebuffPos", "Debuff position", "style", options = ICONPOS },
      { "slider", "petDebuffX", "Debuffs: nudge left / right", "style", min = -100, max = 100, step = 1 },
      { "slider", "petDebuffY", "Debuffs: nudge down / up", "style", min = -100, max = 100, step = 1 },
      { "slider", "petMaxDebuffs", "Max debuffs", "style", min = 0, max = 4, step = 1 },
      H("Buffs"),
      { "check", "petShowBuffs", "Show buffs (yours, like HoTs)", "style" },
      { "choice", "petBuffPos", "Buff position", "style", options = ICONPOS },
      { "slider", "petBuffX", "Buffs: nudge left / right", "style", min = -100, max = 100, step = 1 },
      { "slider", "petBuffY", "Buffs: nudge down / up", "style", min = -100, max = 100, step = 1 },
      { "slider", "petMaxBuffs", "Max buffs", "style", min = 0, max = 6, step = 1 },
      H("Icon size"),
      { "slider", "petIconSize", "Icon size", "style", min = 8, max = 30, step = 1 },
    } },
  } },
  { "Group helpers", ownSubs = true, subs = {
    { "Missing buffs", {
    H("Missing buffs (out of combat)"),
    { "check", "missingBuffs", "Show buffs of yours a group member is missing", "refresh",
      tip = "Grey icons on their frame. Every rank and the group version (Prayer of...) count as having it." },
    { "check", "missingClickCast", "Click a reminder icon to cast that buff on the player", "refresh",
      tip = "Out of combat only: in combat the game locks this, and clicks go to the frame as usual. Right-click still goes to the frame." },
    { "check", "missingExpiring", "Also flash the icon when one of your buffs is about to run out", "refresh",
      tip = "Player and party frames, out of combat (the game hides buff timers in combat)." },
    { "slider", "missingExpireSecs", "Start flashing this many seconds before it runs out", "refresh", min = 10, max = 600, step = 10,
      enabledIf = function() return ns.db.missingExpiring ~= false end },
    { "check", "missingSoulstone", "Remind when a healer's Soulstone is gone", "refresh",
      tip = "Healers who had a Soulstone (you too) get a Soulstone reminder icon when it runs out or gets used. Seen out of combat." },
    { "slider", "soulstoneRemindMins", "Keep the Soulstone reminder this many minutes", "refresh", min = 1, max = 30, step = 1,
      enabledIf = function() return ns.db.missingSoulstone ~= false end },
    { "check", "missingConsumables", "Remind me of flasks, elixirs, potions and food buffs on my own frame", "refresh",
      tip = "Flashes before one runs out and stays a while after it ran out. Click the icon to use the item again (out of combat). Lumen learns which buffs come from items in your bags." },
    { "slider", "consumeRemindMins", "Keep the reminder this many minutes after it ran out", "refresh", min = 1, max = 60, step = 1,
      enabledIf = function() return ns.db.missingConsumables ~= false end },
    { "check", "missingFort", "Fortitude", "refresh" },
    { "check", "missingSpirit", "Divine Spirit", "refresh" },
    { "check", "missingSpiritAll", "Spirit / Intellect also on players without mana", "refresh" },
    { "check", "missingShadowProt", "Shadow Protection", "refresh" },
    { "check", "missingShadowProtOnShadow", "Shadow Protection only after shadow damage", "refresh",
      enabledIf = function() return ns.db.missingShadowProt ~= false end,
      tip = "Only reminds you when you or your group took shadow damage recently (time below). The game hides some damage in combat, so a hit may be missed." },
    { "slider", "missingShadowProtWindow", "Shadow damage counts for (minutes)", "refresh", min = 1, max = 30, step = 1,
      enabledIf = function() return ns.db.missingShadowProt ~= false and ns.db.missingShadowProtOnShadow ~= false end },
    { "check", "missingInnerFire", "Inner Fire (your own frame)", "refresh" },
    { "check", "missingMotw", "Mark of the Wild (druid)", "refresh" },
    { "check", "missingAI", "Arcane Intellect (mage)", "refresh" },
    } },
    { "Resurrection", {
    H("Resurrection"),
    { "check", "resTracker", "Show who is resurrecting a dead player", "refresh",
      tip = "On the dead player's frame: 'Res: name' while someone casts, then 'Res pending' until they accept (up to a minute)." },
    { "slider", "resTextSize", "Text size", "refresh", min = 8, max = 20, step = 1 },
    { "check", "resDoubleWarn", "Warn when you and someone else res the same player", "refresh",
      tip = "A red warning on screen when your res and another one go to the same dead player, or that player already has a res waiting. Who others res is guessed from their target." },
    { "check", "resDoubleSound", "Play a sound with that warning", "refresh" },
    } },
    { "Cooldowns", {
    H("Cooldowns"),
    { "check", "cdBar", "Show a row with your big heals and cooldowns", "refresh",
      tip = "The game draws the countdown, so it keeps running in combat. Unlock frames to drag the row." },
    { "check", "innervateNote", "Note in chat when a party druid casts Innervate, and when it's ready again", "refresh",
      tip = "Only you see it. Says who got it (the druid's target, else the druid). Needs the group cooldowns option below on." },
    { "check", "cdBarGroup", "Also show group cooldowns others used (Innervate, Power Infusion, Mana Tide...)", "refresh",
      tip = "A second row while they're on cooldown, with who used it. Only casts the game shows to addons count, so some can be missed in combat. Cooldown lengths are the classic ones." },
    { "check", "cdBarGroupOnly", "Only in a group", "refresh" },
    { "slider", "cdBarSize", "Icon size", "refresh", min = 18, max = 56, step = 2 },
    { "button", nil, "Put the cooldown row back in the middle", fn = function()
      ns.db.cdBarX, ns.db.cdBarY = nil, nil
      if ns.PlaceCooldownBar then ns.PlaceCooldownBar() end
    end },
    { "cooldownspells" },
    } },
    { "Announce", {
    H("Announce in party chat"),
    { "check", "announceOOM", "Say \"OOM\" when your mana gets low in combat", "refresh",
      tip = "Once per fight (again only after you're back above the limit + 10%), at most every 30 seconds. Only in a group." },
    { "slider", "announceOOMPct", "OOM below this mana %", "refresh", min = 1, max = 30, step = 1 },
    { "check", "announceCC", "Say when you're silenced or polymorphed and can't heal", "refresh",
      tip = "\"Silenced (4 s) - can't heal\" in party chat. Also locked-out schools and mind control. At most every 6 seconds per kind. Only in a group." },
    { "check", "announceCCStun", "Also when stunned, feared or asleep", "refresh",
      enabledIf = function() return ns.db.announceCC ~= false end },
    { "check", "announceDrink", "Say \"Drinking\" / \"Eating\" when you start", "refresh",
      tip = "Drink buff: \"Drinking\". Food: \"Eating\". Both at once (or Refreshment): \"Eating and drinking\". Waits 2 seconds, then says one of these. At most every 20 seconds. Only in a group." },
    { "check", "announceUsed", "Say when I use a Healthstone or a healing / mana potion", "refresh",
      tip = "\"<< Healthstone used >>\", \"<< Health potion used >>\" or \"<< Mana potion used >>\" in party chat. Only in a group." },
    } },
    { "Mana box", {
    H("Mana break"),
    { "check", "manaBreak", "Show group mana and the 5-second rule", "refresh",
      tip = "A small box: the group's average mana, and how long until your mana regen restarts after your last spell. Unlock frames to drag it." },
    { "check", "manaBreakGroupOnly", "Only in a group", "refresh" },
    { "check", "manaBreakGroupLine", "Show the group mana line", "refresh",
      tip = "The first line of the box: average mana of the group (or your own when solo)." },
    { "check", "manaBreakHideHidden", "Hide that line when the game hides mana (in combat)", "refresh",
      tip = "Instead of 'hidden in combat', the line just goes away until the numbers can be read again.",
      enabledIf = function() return ns.db.manaBreakGroupLine ~= false end },
    { "check", "manaBreakRegen", "Show your mana regen per 5 seconds", "refresh",
      tip = "Your own regen from the game's numbers. MP5 = what keeps ticking while you cast (gear MP5, plus talents like Meditation). Spirit = the extra you get outside the 5-second rule. The first number is what you regenerate right now." },
    { "slider", "manaBreakSize", "Text size", "refresh", min = 8, max = 20, step = 1 },
    { "button", nil, "Put the mana box back in the middle", fn = function()
      ns.db.manaBreakX, ns.db.manaBreakY = nil, nil
      if ns.PlaceManaBreak then ns.PlaceManaBreak() end
    end },
    } },
  } },
  { "Profiles", {
    { "profiles" },
  } },
  { "Click casting", {
    H(BOTH),
    { "check", "auraTooltips", "Hover a buff or debuff icon for details (player, target, target of target)", "style",
      tip = "Shows the game's tooltip: rank, time left and who cast it. Clicks still go to the frame." },
    { "check", "auraTooltipsParty", "Also on party frame icons", "style" },
    { "check", "auraTooltipCombat", "Buff details in combat too", "refresh" },
    { "check", "bindingTooltip", "Show my bindings when I hover a frame", "refresh",
      tip = "Hovering any Lumen frame shows a tooltip: which mouse button or key casts which spell on that player." },
    { "check", "bindingTooltipCombat", "Show that tooltip in combat too", "refresh" },
    { "check", "autoRank", "Heals: cast the cheapest rank that fills the player up", "refresh",
      tip = "Out of combat, while you hover a frame, each click-cast heal (Heal, Flash Heal, Healing Touch, Holy Light...) switches to the smallest rank that covers the missing health, counting heals already on the way. In combat the game locks click casting and hides party health, so there it casts the rank you bound (the top one)." },
    { "check", "rankTooltip", "Show the chosen rank in the binding tooltip", "refresh" },
    { "choice", "bindingTooltipAnchor", "Tooltip position", "refresh",
      options = { { "cursor", "Follow the mouse" }, { "default", "Blizzard's tooltip spot" } } },
    { "bindings" },
  } },
  { "Aggro and alerts", scope = BOTH, ownSubs = true, subs = {
    { "Aggro", {
    { "check", "aggroBorder", "Red border on aggro: in a group", "refresh" },
    { "check", "aggroSolo", "Red border on aggro: when solo", "refresh" },
    { "check", "aggroOnTanks", "Show aggro on tanks too", "refresh" },
    { "check", "aggroAlert", "Warn me when I pull aggro in a group (not when I'm the tank)", "refresh",
      tip = "When a monster turns on you. Only in a group, and not when you're marked as tank." },
    { "check", "aggroAlertSound", "Play a sound", "refresh", enabledIf = function() return ns.db.aggroAlert ~= false end },
    { "check", "aggroAlertText", "Show \"You have aggro!\" on screen", "refresh", enabledIf = function() return ns.db.aggroAlert ~= false end },
    { "check", "aggroAlertGlow", "Pulse an orange glow around my own frames", "refresh", enabledIf = function() return ns.db.aggroAlert ~= false end },
    } },
    { "Dispel alert", {
    { "check", "dispelAlert", "Dispel alert: sound and flash when someone gets a debuff I can remove", "refresh",
      tip = "Once per debuff. Uses the same check as the dispel border, so it only works where the game lets addons see the debuff (it may hide them in combat)." },
    { "choice", "dispelAlertSound", "Dispel alert sound", "refresh",
      enabledIf = function() return ns.db.dispelAlert ~= false end,
      set = function(v) ns.db.dispelAlertSound = v if ns.PlayDispelSound then ns.PlayDispelSound(v) end end,
      tip = "Plays the sound when you pick it.",
      options = { { "click", "Soft click" }, { "page", "Page turn" }, { "book", "Book open" }, { "coin", "Coin" },
        { "chime", "Bell chime" }, { "ping", "Map ping" }, { "whisper", "Whisper ding" }, { "warning", "Raid warning" }, { "ready", "Ready check" }, { "none", "No sound" } } },
    { "check", "dispelAlertFlash", "Flash the player's frame", "refresh", enabledIf = function() return ns.db.dispelAlert ~= false end },
    { "check", "dispelAlertGroupOnly", "Only in a group", "refresh", enabledIf = function() return ns.db.dispelAlert ~= false end },
    } },
    { "Other", {
    { "check", "ghostMarker", "Dead players: show \"Released\" or \"Soulstone\" instead of just \"Dead\"", "refresh" },
    { "check", "drownAlert", "Drowning alert (blue pulsing border)", "drown",
      tip = "Your frame: from your breath bar. Party members: the game hides their breath and combat log from addons on this client, so only your own frame can show it." },
    H("Your own frame"),
    { "check", "drownEarly", "Warn me when my breath is low", "drown" },
    } },
  } },
}

-- One check per cooldown of your class in the cooldown row.
local cdLists = {}
for _, sec in ipairs(SECTIONS) do
  if type(sec[2]) == "table" then cdLists[#cdLists + 1] = sec[2] end
  for _, sub in ipairs(sec.subs or {}) do cdLists[#cdLists + 1] = sub[2] end
end
for _, list in ipairs(cdLists) do
  for i = #list, 1, -1 do
    if type(list[i]) == "table" and list[i][1] == "cooldownspells" then
      table.remove(list, i)
      local spells = ns.CooldownSpellList and ns.CooldownSpellList() or {}
      for j = #spells, 1, -1 do
        local n = spells[j]
        table.insert(list, i, { "check", "cdShow_" .. n, n, nil,
          enabledIf = function() return ns.db.cdBar ~= false end,
          get = function() return not (ns.db.cdHidden and ns.db.cdHidden[n]) end,
          set = function(v)
            ns.db.cdHidden = ns.db.cdHidden or {}
            ns.db.cdHidden[n] = (not v) or nil
            if ns.RebuildCooldownBar then ns.RebuildCooldownBar() end
          end })
      end
      table.insert(list, i, H("In the row (spells you don't know yet are left out)"))
    end
  end
end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local ACCENT = { 0.5, 0.83, 1 }
local BAR = "Interface\\Buttons\\WHITE8x8"

-- Remember which frames each setting belongs to (from the header above it),
-- so party and shared settings can show the party preview.
for _, section in ipairs(SECTIONS) do
  if section.subs then
    for _, sub in ipairs(section.subs) do
      for _, e in ipairs(sub[2]) do e.scope = section.scope end
    end
  else
    local scope = BOTH
    for _, e in ipairs(section[2]) do
      if e[1] == "header" then scope = e[3] else e.scope = scope end
    end
  end
end

-- Reset buttons at the end of every tab (with a yes/no question first).
StaticPopupDialogs["LUMEN_CONFIRM"] = {
  text = "%s", button1 = YES or "Yes", button2 = NO or "No",
  OnAccept = function(_, fn) if fn then fn() end end,
  timeout = 0, whileDead = 1, hideOnEscape = 1, preferredIndex = 3,
}
local function Confirm(text, fn) StaticPopup_Show("LUMEN_CONFIRM", text, nil, fn) end
ns.Confirm = Confirm
local RESETTABLE = { check = true, slider = true, choice = true, grid = true, color = true }
local PREFIXES = { "player_", "target_", "tot_", "pet_" }
local function DefaultFor(key)
  local d = ns.defaults[key]
  if d == nil then
    for _, p in ipairs(PREFIXES) do
      if key:sub(1, #p) == p then d = ns.defaults[key:sub(#p + 1)] break end
    end
  end
  return ns.CopySettingValue and ns.CopySettingValue(d) or d
end
local function Resettable(lists)
  for _, list in ipairs(lists) do
    for _, e in ipairs(list) do
      if RESETTABLE[e[1]] and type(e[2]) == "string" and not e.set then return true end
    end
  end
end
local function ResetLists(lists)
  for _, list in ipairs(lists) do
    for _, e in ipairs(list) do
      if RESETTABLE[e[1]] and type(e[2]) == "string" and not e.set then ns.db[e[2]] = DefaultFor(e[2]) end
    end
  end
  if ns.ApplyAllSettings then ns.ApplyAllSettings() end
  if ns.RefreshAll then ns.RefreshAll() end
  if ns.RefreshOptions then ns.RefreshOptions() end
end
local function ResetButton(label, question, lists)
  return { "button", nil, label, fn = function() Confirm(question, function() ResetLists(lists) end) end,
    tip = "Asks first. Only the settings on this page; your other settings and profiles stay." }
end
for _, section in ipairs(SECTIONS) do
  if section.subs then
    local all = {}
    for _, sub in ipairs(section.subs) do all[#all + 1] = sub[2] end
    local whole = Resettable(all) and section[1] ~= "General"
    for _, sub in ipairs(section.subs) do
      local list = sub[2]
      if Resettable({ list }) then
        list[#list + 1] = H("Reset")
        list[#list + 1] = ResetButton("Reset this tab to defaults",
          ("Reset %s > %s to the default settings?"):format(section[1], sub[1]), { list })
        if whole then
          list[#list + 1] = ResetButton("Reset the whole " .. section[1] .. " page",
            ("Reset ALL %s settings (every tab) to the defaults?"):format(section[1]), all)
        end
      end
    end
  elseif Resettable({ section[2] }) then
    local list = section[2]
    list[#list + 1] = H("Reset")
    list[#list + 1] = ResetButton("Reset this page to defaults",
      ("Reset %s to the default settings?"):format(section[1]), { list })
  end
end

-- After a change, show what it affects for 5 seconds (then fade), even if
-- it isn't on screen right now: party preview, sample auras / mana timer /
-- drowning alert on your frame, the target frames and cast bar.
local function Preview(e)
  local key = e[2] or ""
  if key == "unlocked" or key == "hidePlayerFrame" or key == "hideTargetFrame" or key == "hideBlizzard" then return end
  local s = e.scope
  if (s == BOTH or s == PARTY) and ns.ShowPartyPreview then ns.ShowPartyPreview() end
  if (s == BOTH or s == PLAYER) and ns.PreviewPlayer then ns.PreviewPlayer(key) end
  if (s == BOTH or s == TARGET or s == TOT) and ns.PreviewTarget then ns.PreviewTarget(key) end
  if s == NAMEPLATES and ns.PreviewNameplates then ns.PreviewNameplates() end
end

local function Get(e) if e.get then return e.get() end return ns.db[e[2]] end
local function Set(e, v)
  if e.set then e.set(v) else ns.db[e[2]] = v end
  if e[4] then Apply(e[4]) end
  Preview(e)
  if e[1] == "choice" or e[1] == "check" then
    if ns.RefreshOptions then ns.RefreshOptions() end
  end
end

local function Tooltip(frame, text)
  if not text then return end
  frame:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  frame:HookScript("OnLeave", GameTooltip_Hide)
end

local function Label(parent, text)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetText(text)
  return fs
end

-- Label to the left of a control that starts at x = 200: kept inside 190px,
-- wrapping onto a second line (the row grows) instead of running under it.
local function SideLabel(row, text, minH, point, y)
  local l = Label(row, text)
  l:SetWidth(190)
  l:SetJustifyH("LEFT")
  if l.SetWordWrap then l:SetWordWrap(true) end
  l:SetPoint(point or "LEFT", 4, y or 0)
  local h = (l:GetStringHeight() or 12) + 8
  if h > minH then row:SetHeight(h) end
  return l
end

local function SmallButton(parent, w, h)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(w, h)
  b:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
  b:SetBackdropColor(0.12, 0.12, 0.14, 1)
  b:SetBackdropBorderColor(0.3, 0.3, 0.35, 1)
  b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.text:SetPoint("CENTER")
  b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1) end)
  b:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(0.3, 0.3, 0.35, 1) end)
  return b
end

local builders = {}

function builders.check(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 26)
  local cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("LEFT")
  local l = Label(row, e[3])
  l:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cb:SetScript("OnClick", function(self) Set(e, self:GetChecked() and true or false) end)
  row.Refresh = function() cb:SetChecked(Get(e) and true or false) end
  Tooltip(cb, e.tip)
  return row
end

function builders.slider(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 40)
  local l = Label(row, e[3])
  l:SetPoint("TOPLEFT", 4, 0)
  l:SetWidth(410)
  if l.SetWordWrap then l:SetWordWrap(false) end
  l:SetJustifyH("LEFT")
  -- The number sits after the - / + buttons, on the slider's line, so it
  -- never runs into a long label.
  local value = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")

  local s = CreateFrame("Slider", nil, row, "BackdropTemplate")
  s:SetOrientation("HORIZONTAL")
  s:SetPoint("TOPLEFT", 4, -18)
  s:SetSize(300, 12)
  s:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
  s:SetBackdropColor(0.08, 0.08, 0.1, 1)
  s:SetBackdropBorderColor(0.3, 0.3, 0.35, 1)
  s:SetThumbTexture(BAR)
  local thumb = s:GetThumbTexture()
  thumb:SetSize(10, 16)
  thumb:SetVertexColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
  s:SetMinMaxValues(e.min, e.max)
  s:SetValueStep(e.step)
  s:SetObeyStepOnDrag(true)
  s:EnableMouseWheel(false) -- the wheel scrolls the page, never changes a value

  local fmt = e.fmt or function(v) return ("%d"):format(v + 0.5) end
  local updating = true -- ignore value events until the first Refresh
  s:SetScript("OnValueChanged", function(self, v)
    v = math.floor(v / e.step + 0.5) * e.step
    value:SetText(fmt(v))
    if not updating and v ~= Get(e) then Set(e, v) end
  end)

  local function Step(d)
    local b = SmallButton(row, 18, 16)
    b.text:SetText(d < 0 and "-" or "+")
    b:SetScript("OnClick", function() s:SetValue(s:GetValue() + d * e.step) end)
    return b
  end
  local minus, plus = Step(-1), Step(1)
  minus:SetPoint("LEFT", s, "RIGHT", 6, 0)
  plus:SetPoint("LEFT", minus, "RIGHT", 2, 0)
  value:SetPoint("LEFT", plus, "RIGHT", 8, 0)

  row.Refresh = function()
    updating = true
    -- A setting with no value yet must not break the whole page.
    local v = Get(e)
    if type(v) ~= "number" then v = e.min end
    s:SetValue(v)
    value:SetText(fmt(v))
    updating = false
  end
  Tooltip(s, e.tip)
  return row
end

-- Dropdown: click to open a list of every option, click one to pick it.
local popup
local function ClosePopup() if popup then popup:Hide() end end

local function OpenPopup(anchor, e, onPick)
  if not popup then
    popup = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    popup:SetFrameStrata("FULLSCREEN_DIALOG")
    popup:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
    popup:SetBackdropColor(0.07, 0.07, 0.09, 0.98)
    popup:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    popup:EnableMouse(true)
    popup.items = {}
  end
  if popup:IsShown() and popup.owner == anchor then popup:Hide() return end
  popup.owner = anchor
  for _, it in ipairs(popup.items) do it:Hide() end
  local cur = Get(e)
  for i, o in ipairs(e.options) do
    local it = popup.items[i]
    if not it then
      it = CreateFrame("Button", nil, popup)
      it:SetHeight(20)
      it.hl = it:CreateTexture(nil, "HIGHLIGHT")
      it.hl:SetAllPoints()
      it.hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.2)
      it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      it.text:SetPoint("LEFT", 8, 0)
      popup.items[i] = it
    end
    it:SetPoint("TOPLEFT", 1, -1 - (i - 1) * 20)
    it:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * 20)
    it.text:SetText(o[2])
    if o[1] == cur then it.text:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3]) else it.text:SetTextColor(1, 1, 1) end
    it:SetScript("OnClick", function() popup:Hide() onPick(o[1]) end)
    it:Show()
  end
  -- At least as wide as the button, wider if an option needs it.
  local w = anchor:GetWidth()
  for i = 1, #e.options do w = math.max(w, (popup.items[i].text:GetStringWidth() or 0) + 20) end
  for _, it in ipairs(popup.items) do it.text:SetWidth(0) end
  popup:SetSize(w, #e.options * 20 + 2)
  popup:ClearAllPoints()
  popup:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  popup:Show()
end

function builders.choice(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 28)
  local label = SideLabel(row, e[3], 28)
  -- Wide enough for the longest option (text + arrow). If that doesn't fit
  -- beside the label, the dropdown goes on its own line under it.
  local probe = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  local need = 120
  for _, o in ipairs(e.options) do
    probe:SetText(o[2])
    need = math.max(need, (probe:GetStringWidth() or 0) + 34)
  end
  probe:Hide()
  local b
  if need <= 220 then
    b = SmallButton(row, math.max(200, need), 22)
    b:SetPoint("LEFT", 200, 0)
  else
    b = SmallButton(row, math.min(need, 416), 22)
    label:ClearAllPoints()
    label:SetPoint("TOPLEFT", 4, -4)
    label:SetWidth(410)
    local lh = label:GetStringHeight() or 12
    b:SetPoint("TOPLEFT", 4, -(lh + 10))
    row:SetHeight(lh + 10 + 22 + 4)
  end
  b.text:ClearAllPoints()
  b.text:SetPoint("LEFT", 8, 0)
  b.text:SetPoint("RIGHT", -20, 0)
  b.text:SetJustifyH("LEFT")
  if b.text.SetWordWrap then b.text:SetWordWrap(false) end
  local arrow = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  arrow:SetPoint("RIGHT", -8, 0)
  arrow:SetText("v")
  local function Label_()
    local cur = Get(e)
    for _, o in ipairs(e.options) do if o[1] == cur then return o[2] end end
    return e.options[1][2]
  end
  b:SetScript("OnClick", function()
    OpenPopup(b, e, function(v) Set(e, v) row.Refresh() end)
  end)
  b:HookScript("OnHide", ClosePopup)
  row.Refresh = function() b.text:SetText(Label_()) end
  Tooltip(b, e.tip)
  return row
end

-- 3x3 position picker: a mini frame with nine clickable spots.
local GRID = {
  { "TOPLEFT", "TOP", "TOPRIGHT" },
  { "LEFT", "CENTER", "RIGHT" },
  { "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" },
}
function builders.grid(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 70)
  SideLabel(row, e[3], 70, "TOPLEFT", -4)
  local box = CreateFrame("Frame", nil, row, "BackdropTemplate")
  box:SetSize(132, 66)
  box:SetPoint("TOPLEFT", 200, 0)
  box:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
  box:SetBackdropColor(0.10, 0.35, 0.15, 0.6)
  box:SetBackdropBorderColor(0.3, 0.3, 0.35, 1)
  local spots = {}
  for r, line in ipairs(GRID) do
    for c, point in ipairs(line) do
      local spot = CreateFrame("Button", nil, box, "BackdropTemplate")
      spot:SetSize(36, 16)
      spot:SetPoint("TOPLEFT", 6 + (c - 1) * 42, -4 - (r - 1) * 21)
      spot:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
      spot.point = point
      spot:SetScript("OnClick", function() Set(e, point) row.Refresh() end)
      spots[#spots + 1] = spot
    end
  end
  row.Refresh = function()
    local cur = Get(e)
    for _, spot in ipairs(spots) do
      if spot.point == cur then
        spot:SetBackdropColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
        spot:SetBackdropBorderColor(1, 1, 1, 1)
      else
        spot:SetBackdropColor(0, 0, 0, 0.5)
        spot:SetBackdropBorderColor(0.4, 0.4, 0.45, 1)
      end
    end
  end
  Tooltip(box, e.tip or "Click where on the frame the text should go.")
  return row
end

-- Color swatch: click to open Blizzard's color picker.
local function OpenColorPicker(c, onChange)
  local r0, g0, b0 = c.r, c.g, c.b
  local function Picked()
    local r, g, b = ColorPickerFrame:GetColorRGB()
    onChange(r, g, b)
  end
  local function Cancel() onChange(r0, g0, b0) end
  if ColorPickerFrame.SetupColorPickerAndShow then
    ColorPickerFrame:SetupColorPickerAndShow({
      r = r0, g = g0, b = b0, hasOpacity = false,
      swatchFunc = Picked, cancelFunc = Cancel,
    })
  else
    ColorPickerFrame.hasOpacity = false
    ColorPickerFrame.func, ColorPickerFrame.cancelFunc = Picked, Cancel
    ColorPickerFrame:SetColorRGB(r0, g0, b0)
    ColorPickerFrame:Hide()
    ColorPickerFrame:Show()
  end
end

function builders.color(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 28)
  SideLabel(row, e[3], 28)
  local sw = CreateFrame("Button", nil, row, "BackdropTemplate")
  sw:SetSize(46, 20)
  sw:SetPoint("LEFT", 200, 0)
  sw:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
  sw:SetBackdropBorderColor(0.8, 0.8, 0.8, 1)
  row.Refresh = function()
    local c = Get(e)
    sw:SetBackdropColor(c.r, c.g, c.b, 1)
  end
  sw:SetScript("OnClick", function()
    OpenColorPicker(Get(e), function(r, g, b)
      ns.db[e[2]] = { r = r, g = g, b = b }
      row.Refresh()
      Apply(e[4])
      Preview(e)
    end)
  end)
  Tooltip(sw, "Click to pick a color.")
  return row
end

-- Section header inside a tab: says which frames the settings below affect.
function builders.header(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 30)
  local t = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("BOTTOMLEFT", 4, 6)
  t:SetText(e[3])
  t:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
  local line = row:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
  line:SetPoint("BOTTOMLEFT", 4, 2)
  line:SetPoint("BOTTOMRIGHT", 0, 2)
  line:SetHeight(1)
  return row
end

-- Profiles: save the current settings under a name, load or delete them,
-- and pick which one this character / solo / group play uses.
-- Export / import window: a big text box to copy from or paste into.
local textDlg
function ns.ProfileTextDialog(mode, name, text, onDone)
  if not textDlg then
    local d = CreateFrame("Frame", "LumenProfileText", UIParent, "BackdropTemplate")
    d:SetSize(480, 320)
    d:SetPoint("CENTER")
    d:SetFrameStrata("FULLSCREEN_DIALOG")
    d:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
    d:SetBackdropColor(0.05, 0.05, 0.06, 0.98)
    d:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    d:EnableMouse(true)
    d:SetMovable(true)
    d:RegisterForDrag("LeftButton")
    d:SetScript("OnDragStart", d.StartMoving)
    d:SetScript("OnDragStop", d.StopMovingOrSizing)
    tinsert(UISpecialFrames, "LumenProfileText")
    d.title = d:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    d.title:SetPoint("TOPLEFT", 12, -10)
    d.title:SetPoint("RIGHT", -12, 0)
    d.title:SetJustifyH("LEFT")
    d.nameLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.nameLabel:SetPoint("TOPLEFT", 12, -36)
    d.nameLabel:SetText("Save it as:")
    d.name = CreateFrame("EditBox", nil, d, "InputBoxTemplate")
    d.name:SetSize(200, 20)
    d.name:SetPoint("LEFT", d.nameLabel, "RIGHT", 10, 0)
    d.name:SetAutoFocus(false)
    d.name:SetMaxLetters(30)
    local sc = CreateFrame("ScrollFrame", nil, d, "UIPanelScrollFrameTemplate")
    sc:SetPoint("TOPLEFT", 12, -62)
    sc:SetPoint("BOTTOMRIGHT", -32, 44)
    local bg = d:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetColorTexture(0, 0, 0, 0.5)
    bg:SetPoint("TOPLEFT", sc, -2, 2)
    bg:SetPoint("BOTTOMRIGHT", sc, 2, -2)
    local eb = CreateFrame("EditBox", nil, sc)
    eb:SetMultiLine(true)
    eb:SetFontObject(ChatFontNormal)
    eb:SetWidth(420)
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() d:Hide() end)
    sc:SetScrollChild(eb)
    sc:EnableMouse(true)
    sc:SetScript("OnMouseDown", function() eb:SetFocus() end)
    d.edit = eb
    d.ok = SmallButton(d, 130, 22)
    d.ok:SetPoint("BOTTOMRIGHT", -12, 12)
    d.close = SmallButton(d, 90, 22)
    d.close:SetPoint("RIGHT", d.ok, "LEFT", -8, 0)
    d.close.text:SetText("Close")
    d.close:SetScript("OnClick", function() d:Hide() end)
    d.msg = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.msg:SetPoint("BOTTOMLEFT", 12, 16)
    d.msg:SetPoint("RIGHT", d.close, "LEFT", -8, 0)
    d.msg:SetJustifyH("LEFT")
    textDlg = d
  end
  local d = textDlg
  d.msg:SetText("")
  if mode == "export" then
    d.title:SetText(("Export profile '%s'"):format(name or "?"))
    d.nameLabel:Hide() d.name:Hide()
    d.edit:SetText(text or "")
    d.ok.text:SetText("Select all")
    d.ok:SetScript("OnClick", function() d.edit:SetFocus() d.edit:HighlightText() end)
    d.msg:SetText("Press Ctrl+C to copy, then share the text.")
    d:Show()
    d.edit:SetFocus()
    d.edit:HighlightText()
  else
    d.title:SetText("Import a profile: paste the text below (Ctrl+V)")
    d.nameLabel:Show() d.name:Show()
    d.name:SetText("")
    d.edit:SetText("")
    d.ok.text:SetText("Import")
    d.ok:SetScript("OnClick", function()
      local ok, res = ns.ImportProfile(d.name:GetText(), d.edit:GetText())
      if ok then
        ns.Print(("Profile '%s' imported (%d settings). Load it from the list."):format(strtrim(d.name:GetText()), res))
        d:Hide()
        if onDone then onDone() end
      else
        d.msg:SetText("|cffff5050" .. res .. "|r")
      end
    end)
    d:Show()
    d.edit:SetFocus()
  end
end

function builders.profiles(parent)
  local row = CreateFrame("Frame", nil, parent)
  local MAXP = 10
  row:SetSize(430, 210 + MAXP * 26)
  local intro = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  intro:SetPoint("TOPLEFT", 4, -2)
  intro:SetWidth(420)
  intro:SetJustifyH("LEFT")
  intro:SetText("A profile is a copy of all your Lumen settings (sizes, colors, positions, click casting). "
    .. "Learned boat times and play time are not part of it.")
  local edit = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
  edit:SetSize(200, 20)
  edit:SetPoint("TOPLEFT", 10, -38)
  edit:SetAutoFocus(false)
  edit:SetMaxLetters(30)
  local save = SmallButton(row, 190, 22)
  save:SetPoint("LEFT", edit, "RIGHT", 10, 0)
  save.text:SetText("Save current settings as")
  save:SetScript("OnClick", function()
    ns.SaveProfile(edit:GetText())
    edit:SetText("")
    edit:ClearFocus()
    row.Refresh()
  end)
  edit:SetScript("OnEnterPressed", function() save:Click() end)
  edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

  local function Pick(anchor, getter, setter)
    local opts = { { "", "(none)" } }
    for _, n in ipairs(ns.ProfileNames()) do opts[#opts + 1] = { n, n } end
    OpenPopup(anchor, { get = getter, options = opts }, function(v) setter(v) row.Refresh() end)
  end
  local pickers = {}
  local function Picker(y, label, getter, setter)
    local l = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("TOPLEFT", 6, y - 5)
    l:SetText(label)
    local b = SmallButton(row, 200, 22)
    b:SetPoint("TOPLEFT", 210, y)
    b:SetScript("OnClick", function(self) Pick(self, getter, setter) end)
    b.Refresh = function()
      local v = getter()
      b.text:SetText((v and v ~= "") and v or "(none)")
    end
    pickers[#pickers + 1] = b
  end
  Picker(-70, "This character uses", function() return ns.GetCharProfile() or "" end,
    function(v) ns.SetCharProfile(v) if ns.CheckProfile then ns.CheckProfile(true) end end)
  Picker(-98, "When solo, switch to", function() return ns.db.profileSolo or "" end,
    function(v) ns.db.profileSolo = (v ~= "" and v) or nil if ns.CheckProfile then ns.CheckProfile(false) end end)
  Picker(-126, "In a group, switch to", function() return ns.db.profileGroup or "" end,
    function(v) ns.db.profileGroup = (v ~= "" and v) or nil if ns.CheckProfile then ns.CheckProfile(false) end end)

  local head = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  head:SetPoint("TOPLEFT", 4, -162)
  head:SetText("Saved profiles")
  head:SetTextColor(ACCENT[1], ACCENT[2], ACCENT[3])
  local imp = SmallButton(row, 190, 22)
  imp:SetPoint("TOPLEFT", 210, -158)
  imp.text:SetText("Import a profile...")
  imp:SetScript("OnClick", function() ns.ProfileTextDialog("import", nil, nil, row.Refresh) end)
  local empty = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  empty:SetPoint("TOPLEFT", 8, -184)
  empty:SetText("None yet: type a name above and save.")
  local lines = {}
  for i = 1, MAXP do
    local line = CreateFrame("Frame", nil, row)
    line:SetSize(420, 24)
    line:SetPoint("TOPLEFT", 4, -180 - (i - 1) * 26)
    line.name = line:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    line.name:SetPoint("LEFT", 4, 0)
    line.name:SetWidth(140)
    line.name:SetJustifyH("LEFT")
    line.load = SmallButton(line, 55, 20)
    line.load:SetPoint("LEFT", 148, 0)
    line.load.text:SetText("Load")
    line.over = SmallButton(line, 70, 20)
    line.over:SetPoint("LEFT", line.load, "RIGHT", 4, 0)
    line.over.text:SetText("Overwrite")
    line.del = SmallButton(line, 55, 20)
    line.del:SetPoint("LEFT", line.over, "RIGHT", 4, 0)
    line.del.text:SetText("Delete")
    line.exp = SmallButton(line, 55, 20)
    line.exp:SetPoint("LEFT", line.del, "RIGHT", 4, 0)
    line.exp.text:SetText("Export")
    lines[i] = line
  end
  row.Refresh = function()
    for _, b in ipairs(pickers) do b.Refresh() end
    local names = ns.ProfileNames()
    empty:SetShown(#names == 0)
    for i, line in ipairs(lines) do
      local n = names[i]
      if n then
        line.name:SetText(n == ns.db.activeProfile and ("|cff7fd4ff" .. n .. "|r (in use)") or n)
        line.load:SetScript("OnClick", function() ns.LoadProfile(n) row.Refresh() end)
        line.over:SetScript("OnClick", function() ns.SaveProfile(n) row.Refresh() end)
        line.del:SetScript("OnClick", function()
          ns.Confirm(("Delete the profile '%s'?"):format(n), function() ns.DeleteProfile(n) row.Refresh() end)
        end)
        line.exp:SetScript("OnClick", function()
          ns.ProfileTextDialog("export", n, ns.ExportProfile(n))
        end)
        line:Show()
      else
        line:Hide()
      end
    end
  end
  row:SetScript("OnShow", row.Refresh)
  row.Refresh()
  return row
end

function builders.button(parent, e)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(420, 30)
  local b = SmallButton(row, 220, 22)
  b:SetPoint("LEFT", 4, 0)
  b.text:SetText(e[3])
  b:SetScript("OnClick", function() e.fn() Preview(e) end)
  Tooltip(b, e.tip)
  return row
end

---------------------------------------------------------------------------
-- Click casting list: one row per binding (key or mouse button, modifier
-- toggles, spell). Spells can be typed, dragged, or picked from the spellbook.
---------------------------------------------------------------------------
local MAX_ROWS = 16
local MODKEYS = { LSHIFT = 1, RSHIFT = 1, LCTRL = 1, RCTRL = 1, LALT = 1, RALT = 1, LMETA = 1, RMETA = 1 }
local MOUSEMAP = { LeftButton = "BUTTON1", RightButton = "BUTTON2", MiddleButton = "BUTTON3" }
local MODS = { "ALT", "CTRL", "SHIFT" }

-- "CTRL-SHIFT-BUTTON4" -> { CTRL = true, SHIFT = true }, "BUTTON4"
local function SplitKey(key)
  local parts = {}
  for p in (key or ""):gmatch("[^%-]+") do parts[#parts + 1] = p end
  local base = table.remove(parts) or ""
  local mods = {}
  for _, p in ipairs(parts) do mods[p] = true end
  return mods, base
end

local function JoinKey(mods, base)
  if base == "" then return "" end
  local s = ""
  for _, m in ipairs(MODS) do if mods[m] then s = s .. m .. "-" end end
  return s .. base
end

local function CurrentMods()
  return { ALT = IsAltKeyDown() or nil, CTRL = IsControlKeyDown() or nil, SHIFT = IsShiftKeyDown() or nil }
end

local function MouseKey(button)
  if MOUSEMAP[button] then return MOUSEMAP[button] end
  local n = button and button:match("^Button(%d+)$")
  return n and ("BUTTON" .. n) or "BUTTON1"
end

local capturing -- the key button currently waiting for input
local function StopCapture()
  if not capturing then return end
  local b = capturing
  capturing = nil
  b:EnableKeyboard(false)
  b:EnableMouseWheel(false)
  b:SetScript("OnKeyDown", nil)
  b:SetScript("OnMouseWheel", nil)
  b.Refresh()
end

local function SpellKnown(name)
  if not name or name == "" then return false end
  if C_Spell and C_Spell.GetSpellInfo then return C_Spell.GetSpellInfo(name) ~= nil end
  return GetSpellInfo and GetSpellInfo(name) ~= nil
end

-- Your spellbook: { name, icon, helpful } for every active, castable spell.
local function SpellbookSpells()
  local list, seen = {}, {}
  local function Add(name, icon, helpful)
    if name and not seen[name] then
      seen[name] = true
      list[#list + 1] = { name = name, icon = icon, helpful = helpful }
    end
  end
  local function Helpful(id, index, bank, name)
    -- Dispels count as helpful even when they can also target enemies.
    if (id and ns.FRIENDLY_DISPEL_IDS and ns.FRIENDLY_DISPEL_IDS[id])
        or (name and ns.FRIENDLY_DISPEL_NAMES and ns.FRIENDLY_DISPEL_NAMES[name]) then
      return true
    end
    if C_Spell and C_Spell.IsSpellHelpful and id then
      local ok, v = pcall(C_Spell.IsSpellHelpful, id)
      if ok and v ~= nil then return v and true or false end
    end
    if IsHelpfulSpell and index then
      local ok, v = pcall(IsHelpfulSpell, index, bank)
      if ok and v ~= nil then return v and true or false end
    end
    return nil -- unknown
  end
  if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo then
    local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local SPELL = Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    for l = 1, C_SpellBook.GetNumSpellBookSkillLines() do
      local line = C_SpellBook.GetSpellBookSkillLineInfo(l)
      if line and not line.shouldHide and not line.offSpecID then
        for i = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
          local info = C_SpellBook.GetSpellBookItemInfo(i, bank)
          if info and info.name and not info.isPassive and not info.isOffSpec
              and (SPELL == nil or info.itemType == SPELL) then
            Add(info.name, info.iconID, Helpful(info.spellID or info.actionID, i, "spell", info.name))
          end
        end
      end
    end
  elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
    for t = 1, GetNumSpellTabs() do
      local _, _, offset, num, _, offSpec = GetSpellTabInfo(t)
      if not offSpec or offSpec == 0 then
        for i = offset + 1, offset + num do
          local kind, id = GetSpellBookItemInfo(i, "spell")
          if kind == "SPELL" and not (IsPassiveSpell and IsPassiveSpell(i, "spell")) then
            local name = GetSpellBookItemName(i, "spell")
            Add(name, GetSpellBookItemTexture and GetSpellBookItemTexture(i, "spell"),
              Helpful(id, i, "spell", name))
          end
        end
      end
    end
  end
  table.sort(list, function(a, b) return a.name < b.name end)
  return list
end

-- Spellbook picker: scrollable list of your spells with icons.
local picker
local function OpenSpellPicker(anchor, onPick)
  if not picker then
    picker = CreateFrame("Frame", "LumenFramesSpellPicker", UIParent, "BackdropTemplate")
    picker:SetFrameStrata("FULLSCREEN_DIALOG")
    picker:SetSize(260, 340)
    picker:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
    picker:SetBackdropColor(0.07, 0.07, 0.09, 0.98)
    picker:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 0.8)
    picker:EnableMouse(true)
    picker:Hide()
    local title = picker:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 8, -8)
    title:SetText("Pick a spell")
    picker.helpfulOnly = true
    local filter = SmallButton(picker, 110, 18)
    filter:SetPoint("TOPRIGHT", -8, -6)
    picker.filter = filter
    local scroll = CreateFrame("ScrollFrame", nil, picker, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -30)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetWidth(226)
    scroll:SetScrollChild(child)
    picker.child, picker.rows = child, {}
    picker.Fill = function()
      local all, shown = SpellbookSpells(), {}
      local anyKnown = false
      for _, s in ipairs(all) do if s.helpful ~= nil then anyKnown = true end end
      for _, s in ipairs(all) do
        if not picker.helpfulOnly or not anyKnown or s.helpful then shown[#shown + 1] = s end
      end
      if ns.SmartDispelSpells and (ns.SmartDispelSpells()) or (ns.SmartDispelSpells and select(2, ns.SmartDispelSpells())) then
        table.insert(shown, 1, { name = ns.SMART_DISPEL, icon = 135894 })
      end
      filter.text:SetText(picker.helpfulOnly and "Helpful only" or "All spells")
      for _, r in ipairs(picker.rows) do r:Hide() end
      for i, s in ipairs(shown) do
        local r = picker.rows[i]
        if not r then
          r = CreateFrame("Button", nil, child)
          r:SetSize(226, 22)
          r:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
          r.hl = r:CreateTexture(nil, "HIGHLIGHT")
          r.hl:SetAllPoints()
          r.hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.2)
          r.icon = r:CreateTexture(nil, "ARTWORK")
          r.icon:SetSize(18, 18)
          r.icon:SetPoint("LEFT", 4, 0)
          r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
          r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
          r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
          r.text:SetPoint("RIGHT", -4, 0)
          r.text:SetJustifyH("LEFT")
          picker.rows[i] = r
        end
        r.icon:SetTexture(s.icon)
        r.text:SetText(s.name)
        r:SetScript("OnClick", function() picker:Hide() if picker.onPick then picker.onPick(s.name) end end)
        r:Show()
      end
      child:SetHeight(math.max(#shown * 22, 1))
      if #shown == 0 then
        picker.empty = picker.empty or child:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        picker.empty:SetPoint("TOPLEFT", 6, -6)
        picker.empty:SetText("No spells found. Type the name instead.")
        picker.empty:Show()
      elseif picker.empty then
        picker.empty:Hide()
      end
    end
    filter:SetScript("OnClick", function()
      picker.helpfulOnly = not picker.helpfulOnly
      picker.Fill()
    end)
    Tooltip(filter, "Switch between helpful spells (heals, buffs, dispels) and every spell.")
  end
  if picker:IsShown() and picker.owner == anchor then picker:Hide() return end
  picker.owner, picker.onPick = anchor, onPick
  picker:ClearAllPoints()
  picker:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  ns.SafeCall("spellbook list", picker.Fill)
  picker:Show()
end

function builders.bindings(parent)
  local row = CreateFrame("Frame", nil, parent)
  row:SetSize(430, 120 + MAX_ROWS * 30)

  local intro = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  intro:SetPoint("TOPLEFT", 4, -2)
  intro:SetWidth(420)
  intro:SetJustifyH("LEFT")
  intro:SetText("Hover your frame or a party frame and press the key or mouse button to cast the spell on that person.\n"
    .. "1. Click the key box, then press a key, click any mouse button or roll the wheel.\n"
    .. "2. Pair it with Shift, Ctrl or Alt: hold them while you press, or click S / C / A.\n"
    .. "3. Click the book to pick a spell from your spellbook, or type its name.")

  local warn = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  warn:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -6)
  warn:SetWidth(420)
  warn:SetJustifyH("LEFT")
  warn:SetTextColor(1, 0.6, 0.2)

  local TOP = -86
  local lines = {}
  local function List() ns.db.bindings = ns.db.bindings or {} return ns.db.bindings end
  local function Changed() ns.ApplyBindings() row.Refresh() end

  for i = 1, MAX_ROWS do
    local line = CreateFrame("Frame", nil, row)
    line:SetSize(426, 26)
    line:SetPoint("TOPLEFT", 0, TOP - (i - 1) * 30)

    local key = SmallButton(line, 118, 22)
    key:SetPoint("LEFT", 4, 0)
    key:RegisterForClicks("AnyUp")
    local function SetBase(base)
      local b = List()[i]
      local mods = CurrentMods()
      b.key = JoinKey(mods, base)
      StopCapture()
      Changed()
    end
    key.Refresh = function()
      local b = List()[i]
      if capturing == key then key.text:SetText("|cff7fd4ffPress or click...|r") return end
      local _, base = SplitKey(b and b.key)
      key.text:SetText(base ~= "" and ns.BindingLabel(base) or "Click to set")
    end
    key:SetScript("OnClick", function(self, mouse)
      if capturing == self then SetBase(MouseKey(mouse)) return end
      StopCapture()
      if InCombatLockdown() then ns.Print("Set bindings out of combat.") return end
      capturing = self
      self:EnableKeyboard(true)
      self:SetPropagateKeyboardInput(false)
      self:SetScript("OnKeyDown", function(_, k)
        if MODKEYS[k] then return end
        if k == "ESCAPE" then StopCapture() return end
        if k == "-" then k = "MINUS" end
        SetBase(k)
      end)
      self:EnableMouseWheel(true)
      self:SetScript("OnMouseWheel", function(_, d) SetBase(d > 0 and "MOUSEWHEELUP" or "MOUSEWHEELDOWN") end)
      self.Refresh()
    end)
    key:HookScript("OnHide", StopCapture)
    Tooltip(key, "Click, then press a key, click a mouse button (left, right, middle, 4, 5...) or roll the wheel. Esc cancels.")

    -- Modifier toggles: pair the key or button with Shift, Ctrl and/or Alt.
    local modButtons = {}
    local prev = key
    for _, m in ipairs({ "SHIFT", "CTRL", "ALT" }) do
      local mb = SmallButton(line, 22, 22)
      mb:SetPoint("LEFT", prev, "RIGHT", 3, 0)
      mb.text:SetText(m:sub(1, 1))
      mb:SetScript("OnClick", function()
        local b = List()[i]
        local mods, base = SplitKey(b.key)
        if base == "" then ns.Print("Set a key or mouse button first.") return end
        mods[m] = not mods[m] or nil
        b.key = JoinKey(mods, base)
        Changed()
      end)
      mb:SetScript("OnLeave", function(self) self.Refresh() end)
      mb.Refresh = function()
        local mods = SplitKey(List()[i] and List()[i].key)
        if mods[m] then
          mb:SetBackdropColor(ACCENT[1] * 0.6, ACCENT[2] * 0.6, ACCENT[3] * 0.6, 1)
          mb:SetBackdropBorderColor(ACCENT[1], ACCENT[2], ACCENT[3], 1)
          mb.text:SetTextColor(1, 1, 1)
        else
          mb:SetBackdropColor(0.12, 0.12, 0.14, 1)
          mb:SetBackdropBorderColor(0.3, 0.3, 0.35, 1)
          mb.text:SetTextColor(0.5, 0.5, 0.5)
        end
      end
      Tooltip(mb, "Pair with " .. m:sub(1, 1) .. m:sub(2):lower())
      modButtons[#modButtons + 1] = mb
      prev = mb
    end

    local edit = CreateFrame("EditBox", nil, line, "InputBoxTemplate")
    edit:SetSize(128, 20)
    edit:SetPoint("LEFT", prev, "RIGHT", 10, 0)
    edit:SetAutoFocus(false)
    local function SaveSpell(self)
      local b = List()[i]
      if b and b.spell ~= self:GetText() then b.spell = self:GetText() Changed() end
    end
    edit:SetScript("OnEnterPressed", function(self) SaveSpell(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusLost", SaveSpell)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local function Drop(self)
      local kind, a, b, c = GetCursorInfo()
      if kind ~= "spell" then return end
      local id = c or b
      local name = (C_Spell and C_Spell.GetSpellName and id and C_Spell.GetSpellName(id))
        or (GetSpellInfo and id and GetSpellInfo(id))
      ClearCursor()
      if name then self:SetText(name) SaveSpell(self) end
    end
    edit:SetScript("OnReceiveDrag", Drop)
    edit:SetScript("OnMouseDown", function(self) if GetCursorInfo() then Drop(self) end end)

    local book = CreateFrame("Button", nil, line)
    book:SetSize(22, 22)
    book:SetPoint("LEFT", edit, "RIGHT", 4, 0)
    book:SetNormalTexture("Interface\\Icons\\INV_Misc_Book_09")
    book:GetNormalTexture():SetTexCoord(0.08, 0.92, 0.08, 0.92)
    book:SetHighlightTexture(BAR)
    book:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.2)
    book:SetScript("OnClick", function(self)
      OpenSpellPicker(self, function(name)
        List()[i].spell = name
        edit:SetText(name)
        Changed()
      end)
    end)
    book:HookScript("OnHide", function() if picker and picker.owner == book then picker:Hide() end end)
    Tooltip(book, "Pick from your spellbook")

    local ok = line:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ok:SetPoint("LEFT", book, "RIGHT", 4, 0)

    local del = SmallButton(line, 20, 20)
    del:SetPoint("LEFT", book, "RIGHT", 26, 0)
    del.text:SetText("x")
    del:SetScript("OnClick", function()
      StopCapture()
      table.remove(List(), i)
      Changed()
    end)
    Tooltip(del, "Remove this binding")

    line.Refresh = function()
      local b = List()[i]
      line:SetShown(b ~= nil)
      if not b then return end
      key.Refresh()
      for _, mb in ipairs(modButtons) do mb.Refresh() end
      if not edit:HasFocus() then edit:SetText(b.spell or "") end
      if (b.spell or "") == "" then ok:SetText("")
      elseif SpellKnown(strtrim(b.spell)) then ok:SetText("|cff55ff55ok|r")
      else ok:SetText("|cffff5555?|r") end
    end
    lines[i] = line
  end

  local add = SmallButton(row, 160, 22)
  add:SetScript("OnClick", function()
    local list = List()
    if #list >= MAX_ROWS then return end
    list[#list + 1] = { key = "", spell = "" }
    row.Refresh()
  end)
  add.text:SetText("+ Add binding")

  row.Refresh = function()
    local list = List()
    for _, l in ipairs(lines) do l.Refresh() end
    add:ClearAllPoints()
    add:SetPoint("TOPLEFT", 4, TOP - #list * 30 - 4)
    add:SetShown(#list < MAX_ROWS)
    local msgs, seen, dup = {}, {}, nil
    local other = ns.ClickCastConflict and ns.ClickCastConflict()
    if other then msgs[#msgs + 1] = other .. " is loaded and may override these bindings on the same frames." end
    for _, b in ipairs(list) do
      if b.key == "BUTTON1" or b.key == "BUTTON2" then
        msgs[#msgs + 1] = "Plain left or right click replaces targeting or the menu. Pair it with S, C or A to keep them."
      end
      if b.key ~= "" and seen[b.key] then dup = b.key end
      seen[b.key] = true
    end
    if dup then msgs[#msgs + 1] = ns.BindingLabel(dup) .. " is used twice; only the last one works." end
    warn:SetText(table.concat(msgs, "\n"))
  end
  return row
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local window

local function BuildWindow()
  local f = CreateFrame("Frame", "LumenFramesConfig", UIParent, "BackdropTemplate")
  f:SetScale(1.08) -- a notch bigger text (user ask 2026-12-25)
  f:SetSize(680, 600)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetBackdrop({ bgFile = BAR, edgeFile = BAR, edgeSize = 1 })
  f:SetBackdropColor(0.05, 0.05, 0.06, 0.96)
  f:SetBackdropBorderColor(0.25, 0.25, 0.3, 1)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:Hide()
  tinsert(UISpecialFrames, "LumenFramesConfig") -- Esc closes it

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -12)
  title:SetText("|cff7fd4ffLumen|r Frames")
  local sub = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  sub:SetPoint("LEFT", title, "RIGHT", 8, -1)
  sub:SetText("Healer party frames")

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  -- Blizzard's close button goes through HideUIPanel, which is blocked in
  -- combat. Our window is a plain frame, so just hide it.
  close:SetScript("OnClick", function() f:Hide() end)

  local line = f:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.5)
  line:SetPoint("TOPLEFT", 12, -38)
  line:SetPoint("TOPRIGHT", -12, -38)
  line:SetHeight(1)

  local nav = CreateFrame("Frame", nil, f)
  nav:SetPoint("TOPLEFT", 12, -48)
  nav:SetPoint("BOTTOMLEFT", 12, 12)
  nav:SetWidth(150)

  local pages, tabs = {}, {}
  local lastSub = 1 -- frame pages open on the same sub-tab (Health stays Health)
  local lastSubName  -- ...matched by name first, so Player > Icons and Target's tabs line up
  local lastGroupName -- and on the same tab row choice inside it (Buffs stays Buffs)
  -- Sidebar: the open section's sub-tabs (Frame, Name and roles, Health...)
  -- fold out right below its button.
  local function Relayout(active)
    local y = 0
    for j, tab in ipairs(tabs) do
      tab:ClearAllPoints()
      tab:SetPoint("TOPLEFT", 0, y)
      y = y - 26
      for _, st in ipairs(pages[j] and pages[j].subTabs or {}) do
        st:ClearAllPoints()
        if j == active then
          st:SetPoint("TOPLEFT", 14, y + 1)
          st:Show()
          y = y - 22
        else
          st:Hide()
        end
      end
    end
    -- Grow the window when the open section's sub-tabs need the room, so
    -- the sidebar never runs past the bottom edge.
    f:SetHeight(math.max(600, -y + 48 + 36))
  end
  local results -- search results page (made below)
  local function Show(i)
    if results then results:Hide() end
    if pages[i].ShowSub then pages[i].ShowSub(pages[i].ownSubs and (pages[i].sub or 1) or lastSub, true) end
    for j, p in ipairs(pages) do
      p:SetShown(i == j)
      tabs[j]:SetBackdropColor(i == j and 0.16 or 0.08, i == j and 0.22 or 0.08, i == j and 0.28 or 0.1, 1)
    end
    Relayout(i)
    for _, row in ipairs(pages[i].rows) do row.Refresh() end
  end

  for i, section in ipairs(SECTIONS) do
    local tab = SmallButton(nav, 150, 23)
    tab:SetPoint("TOPLEFT", 0, -(i - 1) * 26)
    tab.text:SetText(section[1])
    tab.text:ClearAllPoints()
    tab.text:SetPoint("LEFT", 10, 0)
    tab:SetScript("OnClick", function() Show(i) end)
    tabs[i] = tab

    local page = CreateFrame("Frame", nil, f)
    page:SetPoint("TOPLEFT", nav, "TOPRIGHT", 16, 0)
    page:SetPoint("BOTTOMRIGHT", -12, 12)
    local head = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    head:SetPoint("TOPLEFT", 4, 0)
    head:SetText(section[1])
    page.rows = {}
    -- Rows live in a scrolling area so long tabs never run off the window.
    local function BuildScroll(parent, entries, top)
      local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
      scroll:SetPoint("TOPLEFT", 0, top)
      scroll:SetPoint("BOTTOMRIGHT", -26, 22)
      local child = CreateFrame("Frame", nil, scroll)
      child:SetWidth(430)
      scroll:SetScrollChild(child)
      local rows, y = {}, 0
      for _, e in ipairs(entries) do
        local row = builders[e[1]](child, e)
        if e.enabledIf then
          -- Settings that do nothing right now are greyed out (still usable).
          local inner = row.Refresh
          row.Refresh = function()
            if inner then inner() end
            row:SetAlpha(e.enabledIf() and 1 or 0.35)
          end
        end
        row:SetPoint("TOPLEFT", 0, y)
        -- For the search: where this setting lives.
        e.lumenRow, e.lumenY, e.lumenScroll, e.lumenPage = row, -y, scroll, i
        e.lumenGroup = nil
        y = y - row:GetHeight() - 6
        if row.Refresh then rows[#rows + 1] = row end
      end
      child:SetHeight(-y + 10)
      return scroll, rows
    end
    -- A long list with several headers gets a row of tabs at the top, one
    -- per header, instead of one long scroll.
    local TAB_MIN_ROWS = 9
    local function BuildList(entries, top)
      local groups, cur = {}, nil
      local count = 0
      for _, e in ipairs(entries) do
        if e[1] == "header" then
          cur = { name = e[3], list = {} }
          groups[#groups + 1] = cur
        else
          if not cur then cur = { name = "Main", list = {} } groups[#groups + 1] = cur end
          cur.list[#cur.list + 1] = e
          count = count + 1
        end
      end
      -- Headers with nothing under them don't make a tab.
      for g = #groups, 1, -1 do if #groups[g].list == 0 then table.remove(groups, g) end end
      if #groups < 2 or count < TAB_MIN_ROWS then return BuildScroll(page, entries, top) end

      local holder = CreateFrame("Frame", nil, page)
      holder:SetPoint("TOPLEFT", 0, top)
      holder:SetPoint("BOTTOMRIGHT", 0, 0)
      local btns, scrolls, allRows = {}, {}, {}
      local function Pick(g, byUser)
        if byUser and not section.ownSubs then lastGroupName = btns[g].text:GetText() end
        for n, sc in ipairs(scrolls) do
          sc:SetShown(n == g)
          btns[n]:SetBackdropColor(n == g and 0.16 or 0.08, n == g and 0.22 or 0.08, n == g and 0.28 or 0.1, 1)
          btns[n].text:SetTextColor(n == g and 1 or 0.8, n == g and 0.82 or 0.8, n == g and 0 or 0.8)
        end
        holder.group = g
      end
      -- Tabs flow left to right and wrap to a new line when full.
      local x, ty, W = 0, 0, 430
      for g, grp in ipairs(groups) do
        local label = (grp.name or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        label = label:gsub("%s*%(.*$", ""):gsub(":%s*$", "")
        if label == "" then label = "Main" end
        local b = SmallButton(holder, 40, 20)
        b.text:SetText(label)
        local w = math.max(50, math.floor((b.text:GetStringWidth() or 40) + 18))
        b:SetWidth(w)
        if x > 0 and x + w > W then x, ty = 0, ty - 24 end
        b:SetPoint("TOPLEFT", x, ty)
        x = x + w + 4
        b:SetScript("OnClick", function() Pick(g, true) end)
        btns[g] = b
      end
      local listTop = ty - 28
      for g, grp in ipairs(groups) do
        local entriesG = grp.list
        -- Keep the full header text inside the tab when it says more than the tab name.
        local label = btns[g].text:GetText()
        if grp.name and grp.name ~= label and grp.name ~= "Main" then
          entriesG = { { "header", nil, grp.name } }
          for _, e in ipairs(grp.list) do entriesG[#entriesG + 1] = e end
        end
        local sc, rows = BuildScroll(holder, entriesG, listTop)
        scrolls[g] = sc
        for _, r in ipairs(rows) do allRows[#allRows + 1] = r end
        for _, e in ipairs(grp.list) do e.lumenGroup = function() Pick(g) end end
      end
      Pick(1)
      -- Frame pages: open on the tab you used last (Buffs on Player -> Buffs on Target).
      holder.Sync = function()
        if section.ownSubs or not lastGroupName then return end
        for g, b in ipairs(btns) do
          if b.text:GetText() == lastGroupName then Pick(g) return end
        end
      end
      return holder, allRows
    end
    if section.subs then
      -- Same tabs on every frame page: Frame, Health, Mana, Buffs and debuffs.
      local subTabs, lists = {}, {}
      local x = 0
      local function ShowSub(k, byName)
        if byName and not section.ownSubs and lastSubName then
          for n, sub in ipairs(section.subs) do
            if sub[1] == lastSubName then k = n break end
          end
        end
        k = math.min(k, #lists)
        page.sub = k
        if not section.ownSubs then lastSub = k lastSubName = section.subs[k][1] end
        if lists[k].scroll.Sync then lists[k].scroll.Sync() end
        for n, l in ipairs(lists) do
          l.scroll:SetShown(n == k)
          subTabs[n]:SetBackdropColor(n == k and 0.16 or 0.08, n == k and 0.22 or 0.08, n == k and 0.28 or 0.1, 1)
        end
        page.rows = lists[k].rows
        head:SetText(section[1] .. "  |cff8a8a8a>  " .. section.subs[k][1] .. "|r")
        for _, row in ipairs(page.rows) do row.Refresh() end
      end
      for k, sub in ipairs(section.subs) do
        local t = SmallButton(nav, 136, 20)
        t.text:SetText(sub[1])
        t.text:ClearAllPoints()
        t.text:SetPoint("LEFT", 10, 0)
        t:SetScript("OnClick", function() ShowSub(k) end)
        t:Hide()
        subTabs[k] = t
        local scroll, rows = BuildList(sub[2], -30)
        lists[k] = { scroll = scroll, rows = rows }
        for _, e in ipairs(sub[2]) do e.lumenSub = k end
      end
      page.subTabs = subTabs
      page.ownSubs = section.ownSubs
      ShowSub(1)
      page.ShowSub = ShowSub
    else
      local _, rows = BuildList(section[2], -30)
      page.rows = rows
    end
    page:Hide()
    pages[i] = page
  end

  -- Search: type part of a setting's name (or its tooltip) and pick it from
  -- the list to jump straight to it.
  local index = {}
  local function Plain(t) return (t or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower() end
  for i, section in ipairs(SECTIONS) do
    local function AddEntries(entries, where)
      for _, e in ipairs(entries) do
        if e[1] ~= "header" and type(e[3]) == "string" and e.lumenRow then
          index[#index + 1] = { e = e, label = e[3], where = where,
            text = Plain(e[3] .. " " .. (e.tip or "") .. " " .. where) }
        end
      end
    end
    if section.subs then
      for _, sub in ipairs(section.subs) do AddEntries(sub[2], section[1] .. " > " .. sub[1]) end
    else
      AddEntries(section[2], section[1])
    end
  end

  results = CreateFrame("Frame", nil, f)
  results:SetPoint("TOPLEFT", nav, "TOPRIGHT", 16, 0)
  results:SetPoint("BOTTOMRIGHT", -12, 12)
  results:Hide()
  local rHead = results:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  rHead:SetPoint("TOPLEFT", 4, 0)
  local rScroll = CreateFrame("ScrollFrame", nil, results, "UIPanelScrollFrameTemplate")
  rScroll:SetPoint("TOPLEFT", 0, -30)
  rScroll:SetPoint("BOTTOMRIGHT", -26, 22)
  local rChild = CreateFrame("Frame", nil, rScroll)
  rChild:SetWidth(430)
  rScroll:SetScrollChild(rChild)
  local lines = {}

  local function Flash(row)
    if not row.lumenFlash then
      local t = row:CreateTexture(nil, "BACKGROUND")
      t:SetPoint("TOPLEFT", -4, 3)
      t:SetPoint("BOTTOMLEFT", -4, -3)
      t:SetWidth(440)
      t:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.35)
      t:SetAlpha(0)
      local ag = t:CreateAnimationGroup()
      local a = ag:CreateAnimation("Alpha")
      a:SetFromAlpha(1) a:SetToAlpha(0) a:SetDuration(2) a:SetStartDelay(0.4)
      ag:SetScript("OnFinished", function() t:SetAlpha(0) end)
      row.lumenFlash = { tex = t, ag = ag }
    end
    row.lumenFlash.tex:SetAlpha(1)
    row.lumenFlash.ag:Stop()
    row.lumenFlash.ag:Play()
  end

  local function JumpTo(e)
    Show(e.lumenPage)
    if e.lumenSub and pages[e.lumenPage].ShowSub then pages[e.lumenPage].ShowSub(e.lumenSub) end
    if e.lumenGroup then e.lumenGroup() end
    C_Timer.After(0, function()
      local sc = e.lumenScroll
      if sc.UpdateScrollChildRect then sc:UpdateScrollChildRect() end
      local max = sc:GetVerticalScrollRange() or 0
      sc:SetVerticalScroll(math.max(0, math.min(max, (e.lumenY or 0) - 40)))
      Flash(e.lumenRow)
    end)
  end

  local function Search(text)
    text = Plain(text):gsub("^%s+", ""):gsub("%s+$", "")
    if #text < 2 then
      if results:IsShown() then
        local current = 1
        for j, p in ipairs(pages) do if p.lumenWasShown then current = j end end
        Show(current)
      end
      return
    end
    if not results:IsShown() then
      for j, p in ipairs(pages) do p.lumenWasShown = p:IsShown(); p:Hide() end
      results:Show()
    end
    local words = {}
    for w in text:gmatch("%S+") do words[#words + 1] = w end
    local n, y = 0, 0
    for _, it in ipairs(index) do
      local ok = true
      for _, w in ipairs(words) do if not it.text:find(w, 1, true) then ok = false break end end
      if ok and n < 80 then
        n = n + 1
        local b = lines[n]
        if not b then
          b = SmallButton(rChild, 430, 34)
          b.text:ClearAllPoints()
          b.text:SetPoint("TOPLEFT", 8, -4)
          b.text:SetPoint("RIGHT", -8, 0)
          b.text:SetJustifyH("LEFT")
          b.text:SetWordWrap(false)
          b.where = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
          b.where:SetPoint("BOTTOMLEFT", 8, 4)
          lines[n] = b
        end
        b.text:SetText(it.label)
        b.where:SetText(it.where)
        b:SetScript("OnClick", function() JumpTo(it.e) end)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, y)
        b:Show()
        y = y - 38
      end
    end
    for k = n + 1, #lines do lines[k]:Hide() end
    rChild:SetHeight(-y + 10)
    rScroll:SetVerticalScroll(0)
    rHead:SetText(n > 0 and ("Search  |cff8a8a8a" .. n .. " found|r") or "Search  |cff8a8a8ano settings found|r")
    for j, tab in ipairs(tabs) do tab:SetBackdropColor(0.08, 0.08, 0.1, 1) end
  end

  local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  box:SetSize(170, 20)
  box:SetPoint("TOPRIGHT", -40, -10)
  box:SetAutoFocus(false)
  box:SetMaxLetters(40)
  local ph = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ph:SetPoint("LEFT", 2, 0)
  ph:SetText("Search settings...")
  box:SetScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    ph:SetShown(t == "")
    Search(t)
  end)
  box:SetScript("OnEscapePressed", function(self)
    if (self:GetText() or "") ~= "" then self:SetText("") else self:ClearFocus() end
  end)
  box:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    local first = lines[1]
    if results:IsShown() and first and first:IsShown() then first:Click() end
  end)
  f.search = box

  local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMRIGHT", -14, 12)
  hint:SetText("Changes apply instantly. Layout changes wait until combat ends.")

  ns.RefreshOptions = function()
    for _, p in ipairs(pages) do
      if p:IsShown() then for _, row in ipairs(p.rows) do row.Refresh() end end
    end
  end

  -- Closing the settings locks the frames again, so nothing gets dragged by accident.
  f:HookScript("OnHide", function()
    if ns.db.autoLock ~= false and not ns.db.locked then
      ns.db.locked = true
      Apply("lock")
      ns.Print("Frames locked.")
    end
    if ns.UpdateCombatIcon then ns.UpdateCombatIcon() end
    if ns.RefreshAll then ns.RefreshAll() end -- drop setting samples (missing buff icon)
    local ft = _G.LumenFlightTimer
    if ft and not ft:IsShown() then ft:EnableMouse(false) end
  end)
  f:SetScript("OnShow", function()
    local current = 1
    for j, p in ipairs(pages) do if p:IsShown() then current = j end end
    Show(current)
  end)
  f:HookScript("OnShow", function() if ns.UpdateCombatIcon then ns.UpdateCombatIcon() end end)
  Show(1)
  return f
end

function ns.OpenOptions()
  window = window or BuildWindow()
  if window:IsShown() then window:Hide() else window:Show() end
end

---------------------------------------------------------------------------
-- Launcher entry in Esc > Options > AddOns
---------------------------------------------------------------------------
function ns.CreateOptions()
  if not (Settings and Settings.RegisterCanvasLayoutCategory) then return end
  local panel = CreateFrame("Frame")
  local t = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  t:SetPoint("TOPLEFT", 16, -16)
  t:SetText("Lumen Frames")
  local b = SmallButton(panel, 220, 26)
  b:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 0, -12)
  b.text:SetText("Open Lumen Frames settings")
  b:SetScript("OnClick", function()
    if SettingsPanel and SettingsPanel:IsShown() then HideUIPanel(SettingsPanel) end
    if not (window and window:IsShown()) then ns.OpenOptions() end
  end)
  local note = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -8)
  note:SetText("Or type /lumen in chat.")
  local category = Settings.RegisterCanvasLayoutCategory(panel, "Lumen Frames")
  Settings.RegisterAddOnCategory(category)
end
