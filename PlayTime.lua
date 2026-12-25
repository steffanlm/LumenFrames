-- Lumen Frames: play time. Shows how long this character has been logged in
-- (survives /reload) and how long you've played today on all characters of
-- this account (resets at local midnight).
local _, ns = ...

local session      -- time() when this character logged in
local lastTick     -- GetTime() of the last count

local function Today() return date("%Y-%m-%d") end

local function HMS(s)
  s = math.max(0, math.floor(s))
  local h, m = math.floor(s / 3600), math.floor(s / 60) % 60
  if h > 0 then return ("%d:%02d:%02d"):format(h, m, s % 60) end
  return ("%d:%02d"):format(m, s % 60)
end

local f = CreateFrame("Frame", "LumenPlayTime", UIParent)
f:SetSize(170, 34)
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(false)
f:Hide()

local line1 = f:CreateFontString(nil, "OVERLAY")
local line2 = f:CreateFontString(nil, "OVERLAY")
local line3 = f:CreateFontString(nil, "OVERLAY")
local line4 = f:CreateFontString(nil, "OVERLAY") -- time in the sleeping bag
local LINES = { line1, line2, line3, line4 }

-- Sleeping bag: a buff on you with "sleep" or "bedroll" in its name. The
-- time counts from when that buff went on (survives /reload when the game
-- tells us its start), else from when Lumen first saw it.
local sleepStart -- GetTime() base, nil when not in the bag
local sleepKind  -- "bag" (buff seen) or "rest" (resting, Zzz)
local SLEEP_WORDS = { "sleep", "bedroll", "bed roll", "camp" }
local function SleepAura()
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  local picked = ns.db and ns.db.sleepBuff -- chosen with /lumen sleep
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not a then return end
    local name = ns.Readable(a.name)
    if type(name) == "string" then
      if picked and name == picked then return a end
      local low = name:lower()
      if low == "resting" then return a end -- Forever's sleeping bag buff (not "Well-Rested")
      for _, w in ipairs(SLEEP_WORDS) do
        if low:find(w, 1, true) then return a end
      end
    end
  end
end
-- What the bag leaves on you: "Well-Rested" (long, with stacks). The
-- reminder follows this one; "Resting" only lasts while you lie down, so it
-- ending just means you got up (that once gave a false "ran out").
local function BagBonusAura()
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return end
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not a then return end
    local name = ns.Readable(a.name)
    if type(name) == "string" then
      local low = name:lower()
      if low == "well-rested" or low == "well rested" then return a end
    end
  end
end
for _, fs in ipairs(LINES) do
  fs:SetFont(STANDARD_TEXT_FONT, ns.FS(13), "OUTLINE")
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 1)
end
line1:SetPoint("TOP", 0, 0)
line2:SetPoint("TOP", line1, "BOTTOM", 0, -2)

-- Time at this level comes from the server (/played). We ask once per login
-- or reload and keep the chat quiet for our own request; a /played you type
-- yourself still prints as usual.
local levelSecs, levelAt -- seconds at this level when the answer came, GetTime() then
local hushed = {}
local function Unhush()
  for cf in pairs(hushed) do cf:RegisterEvent("TIME_PLAYED_MSG") end
  wipe(hushed)
end
local function AskPlayed()
  if not RequestTimePlayed then return end
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local cf = _G["ChatFrame" .. i]
    if cf and cf.IsEventRegistered and cf:IsEventRegistered("TIME_PLAYED_MSG") then
      cf:UnregisterEvent("TIME_PLAYED_MSG")
      hushed[cf] = true
    end
  end
  C_Timer.After(10, Unhush) -- never leave chat muted if no answer comes
  RequestTimePlayed()
end

local function Place()
  local db = ns.db
  f:ClearAllPoints()
  if db.playTimeX and db.playTimeY then
    f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.playTimeX, db.playTimeY)
  else
    f:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -200, -12)
  end
  local size = db.playTimeSize or 13
  local font = db.playTimeFont or STANDARD_TEXT_FONT
  local c = db.playTimeColor or { r = 1, g = 1, b = 1 }
  for _, fs in ipairs(LINES) do
    if not fs:SetFont(font, size, "OUTLINE") then fs:SetFont(STANDARD_TEXT_FONT, size, "OUTLINE") end
    fs:SetTextColor(c.r, c.g, c.b)
  end
  local on = db.playTime ~= false
  line1:SetShown(on and db.playTimeSession ~= false)
  line2:SetShown(on and db.playTimeToday ~= false)
  line3:SetShown(on and db.playTimeLevel ~= false)
  line4:SetShown(db.sleepTimer ~= false and sleepStart ~= nil)
  local prev, n = nil, 0
  for _, fs in ipairs(LINES) do
    fs:ClearAllPoints()
    if fs:IsShown() then
      if prev then fs:SetPoint("TOP", prev, "BOTTOM", 0, -2) else fs:SetPoint("TOP", 0, 0) end
      prev, n = fs, n + 1
    end
  end
  f:SetSize(math.max(120, size * 11), math.max(1, n) * (size + 2) + 2)
  f:SetShown(n > 0)
  f:EnableMouse(not db.locked)
end
ns.PlacePlayTime = Place

-- Drag it while the frames are unlocked (General > Unlock frames).
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  ns.db.playTimeX, ns.db.playTimeY = self:GetCenter()
end)

-- Count today's time on a monotonic clock, one second at a time, so a
-- crash loses at most what the game didn't save, and midnight starts over.
local function Count()
  local db = ns.db
  local now = GetTime()
  local dt = lastTick and (now - lastTick) or 0
  lastTick = now
  if dt < 0 or dt > 120 then dt = 0 end -- clock jumps (loading screens are fine)
  local day = Today()
  if db.playDay ~= day then db.playDay, db.playTodaySecs = day, 0 end
  db.playTodaySecs = (db.playTodaySecs or 0) + dt
end

local tick = 0
local counter = CreateFrame("Frame")
counter:SetScript("OnUpdate", function(_, dt)
  tick = tick + dt
  if tick < 1 or not ns.db then return end
  tick = 0
  Count()
  -- Sleeping bag: start / stop the line when the buff comes or goes.
  local db = ns.db
  local a = SleepAura()
  -- No buff we recognise: lying in the bag still makes you rest (Zzz), so
  -- count the resting time instead (on Forever the bag shows no matching buff).
  local resting = not a and IsResting and IsResting()
  if db.sleepTimer ~= false then
    local was = sleepStart ~= nil
    if a then
      if not sleepStart or sleepKind ~= "bag" then
        local dur, exp = ns.Readable(a.duration), ns.Readable(a.expirationTime)
        sleepStart = (dur and exp and dur > 0 and exp > 0) and (exp - dur) or (sleepStart or GetTime())
      end
      sleepKind = "bag"
    elseif resting then
      if not sleepStart then sleepStart = GetTime() end
      sleepKind = "rest"
    else
      sleepStart, sleepKind = nil, nil
    end
    if was ~= (sleepStart ~= nil) then Place() end
  elseif sleepStart then
    sleepStart = nil
    Place()
  end
  if ns.CheckSleepRunOut then ns.CheckSleepRunOut(BagBonusAura() or (a and ns.Readable(a.name) ~= "Resting" and a or nil)) end
  if sleepStart then
    line4:SetText("|cff9fd0ff" .. (sleepKind == "bag" and "Sleeping bag" or "Resting") .. "  " .. HMS(GetTime() - sleepStart) .. "|r")
  end
  if f:IsShown() then
    line1:SetText("Session  " .. HMS(time() - (session or time())))
    line2:SetText("Today  " .. HMS(ns.db.playTodaySecs or 0))
    line3:SetText("This level  " .. (levelSecs and HMS(levelSecs + GetTime() - levelAt) or "..."))
  end
end)

counter:RegisterEvent("PLAYER_ENTERING_WORLD")
counter:RegisterEvent("TIME_PLAYED_MSG")
counter:RegisterEvent("PLAYER_LEVEL_UP")
local asked
counter:SetScript("OnEvent", function(_, event, isLogin, isReload)
  if event == "TIME_PLAYED_MSG" then
    -- args: total seconds, seconds at this level
    if isReload then levelSecs, levelAt = isReload, GetTime() end
    Unhush()
    return
  elseif event == "PLAYER_LEVEL_UP" then
    levelSecs, levelAt = 0, GetTime()
    return
  end
  if not ns.db then return end
  if not asked and ns.db.playTime ~= false and ns.db.playTimeLevel ~= false then
    asked = true
    C_Timer.After(3, AskPlayed) -- after the chat frames and other addons settle
  end
  local db = ns.db
  local guid = UnitGUID("player")
  -- A /reload keeps the session; a real login (or another character) starts one.
  local s = db.playSession
  if isLogin or not s or s.guid ~= guid then
    db.playSession = { guid = guid, start = time() }
  end
  session = db.playSession.start
  lastTick = GetTime()
  Place()
end)

-- Follow the frame lock.
if ns.ApplyLock then
  hooksecurefunc(ns, "ApplyLock", function() if ns.db then f:EnableMouse(not ns.db.locked) end end)
end

---------------------------------------------------------------------------
-- XP text on the game's experience bar: current / needed (left to level),
-- always visible, plus rested XP. Falls back to a spot above the action
-- bars if this client's XP bar can't be found.
---------------------------------------------------------------------------
local xp = CreateFrame("Frame", "LumenXPText", UIParent)
xp:SetFrameStrata("MEDIUM")
xp:SetFrameLevel(500)
xp:SetSize(400, 20)
xp:Hide()
local xpText = xp:CreateFontString(nil, "OVERLAY")
xpText:SetFont(STANDARD_TEXT_FONT, ns.FS(11), "OUTLINE")
xpText:SetPoint("CENTER")
xpText:SetShadowOffset(1, -1)
xpText:SetShadowColor(0, 0, 0, 1)

local function Num(n)
  n = math.floor((n or 0) + 0.5)
  if BreakUpLargeNumbers then return BreakUpLargeNumbers(n) end
  return tostring(n)
end

local function XPBar()
  local c = _G.MainStatusTrackingBarContainer
  if c and c.bars then
    for _, bar in pairs(c.bars) do
      if bar.barIndex == 4 or (bar.GetObjectType and bar.IsShown and bar:IsShown()
        and bar.ExhaustionTick) then return bar end -- 4 = experience
    end
  end
  return _G.MainStatusTrackingBarContainer or _G.MainMenuExpBar
    or (_G.StatusTrackingBarManager and _G.StatusTrackingBarManager.MainStatusTrackingBarContainer)
end

-- XP from quests that are done but not handed in yet. "zone": only quests
-- under the current zone's header in the quest log (or marked on this map);
-- "all": every finished quest in the log.
local function QuestRewardXP(id, index)
  if GetQuestLogRewardXP then
    local ok, v = pcall(GetQuestLogRewardXP, id)
    if ok and type(v) == "number" and v > 0 then return v end
    if index and SelectQuestLogEntry then -- older clients read the selected entry
      local prev = GetQuestLogSelection and GetQuestLogSelection()
      pcall(SelectQuestLogEntry, index)
      ok, v = pcall(GetQuestLogRewardXP)
      if prev then pcall(SelectQuestLogEntry, prev) end
      if ok and type(v) == "number" and v > 0 then return v end
    end
  end
  return 0
end

local function PendingQuestXP(zoneOnly)
  local Q = C_QuestLog
  if not (Q and Q.GetNumQuestLogEntries and Q.GetInfo) then return 0, 0 end
  local zone = GetRealZoneText and GetRealZoneText() or ""
  local zone2 = GetZoneText and GetZoneText() or zone
  local xpSum, count, header = 0, 0, nil
  for i = 1, (Q.GetNumQuestLogEntries() or 0) do
    local ok, info = pcall(Q.GetInfo, i)
    if ok and info then
      if info.isHeader then
        header = info.title
      elseif info.questID and not info.isHidden then
        local id = info.questID
        local done = (Q.ReadyForTurnIn and Q.ReadyForTurnIn(id)) or (Q.IsComplete and Q.IsComplete(id))
          or info.isComplete == 1 or info.isComplete == true
        local here = not zoneOnly or info.isOnMap or header == zone or header == zone2
        if done and here then
          local v = QuestRewardXP(id, i)
          if v > 0 then xpSum, count = xpSum + v, count + 1 end
        end
      end
    end
  end
  return xpSum, count
end

-- Brighter strip on the XP bar from your current XP to where the finished
-- quests will take you (only when the real XP bar is found).
local questBar
local function QuestOverlay(bar, cur, max, q)
  local db = ns.db
  local real = bar and bar ~= _G.MainStatusTrackingBarContainer and bar.IsShown and bar:IsShown()
  if not real or db.xpQuestOverlay == false or q <= 0 or max <= 0 then
    if questBar then questBar:Hide() end
    return
  end
  if not questBar then
    questBar = CreateFrame("Frame", nil, UIParent)
    questBar.tex = questBar:CreateTexture(nil, "OVERLAY")
    questBar.tex:SetAllPoints()
  end
  questBar:SetParent(bar)
  questBar:SetFrameLevel((bar:GetFrameLevel() or 1) + 5)
  local w = bar:GetWidth() or 0
  local x1 = w * math.min(1, cur / max)
  local x2 = w * math.min(1, (cur + q) / max)
  if x2 - x1 < 1 then questBar:Hide() return end
  local c = db.colorXpQuest or { r = 1, g = 0.82, b = 0.1 }
  questBar.tex:SetColorTexture(c.r, c.g, c.b, db.xpQuestAlpha or 0.45)
  questBar:ClearAllPoints()
  questBar:SetPoint("TOPLEFT", bar, "TOPLEFT", x1, 0)
  questBar:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", x1, 0)
  questBar:SetWidth(x2 - x1)
  questBar:Show()
end

local function UpdateXP()
  local db = ns.db
  if not db or db.xpText == false then xp:Hide() if questBar then questBar:Hide() end return end
  local max = UnitXPMax("player") or 0
  local atMax = (IsPlayerAtEffectiveMaxLevel and IsPlayerAtEffectiveMaxLevel()) or max <= 0
  if atMax then xp:Hide() QuestOverlay(nil, 0, 0, 0) return end
  local cur = UnitXP("player") or 0
  local s = ("%s / %s   |cffffd100%s left|r"):format(Num(cur), Num(max), Num(max - cur))
  if db.xpTextPercent ~= false then s = s .. ("   (%d%%)"):format(math.floor(cur / max * 100)) end
  local rested = GetXPExhaustion and GetXPExhaustion()
  if db.xpTextRested ~= false and rested and rested > 0 then
    s = s .. ("   |cff6fa8ff+%s rested|r"):format(Num(rested))
  end
  local q, qn = 0, 0
  if db.xpQuest ~= false then
    q, qn = PendingQuestXP(db.xpQuestZoneOnly ~= false)
    if q > 0 then
      local after = math.floor((cur + q) / max * 100)
      s = s .. ("   |cffffd100+%s from %d quest%s|r"):format(Num(q), qn, qn == 1 and "" or "s")
      if cur + q >= max then s = s .. " |cff40ff40(level up!)|r"
      elseif db.xpTextPercent ~= false then s = s .. (" |cffffd100(%d%%)|r"):format(after) end
    end
  end
  xpText:SetFont(STANDARD_TEXT_FONT, db.xpTextSize or 11, "OUTLINE")
  xpText:SetText(s)
  xp:ClearAllPoints()
  local bar = XPBar()
  QuestOverlay(bar, cur, max, q)
  local y = db.xpTextY or 0
  -- Width follows the text so the drag area matches what you see.
  xp:SetSize(math.max(60, (xpText:GetStringWidth() or 300) + 12), (db.xpTextSize or 11) + 8)
  if db.xpTextPosX and db.xpTextPosY then
    -- Dragged somewhere: stay there (the nudge still applies).
    xp:SetPoint("CENTER", UIParent, "BOTTOMLEFT", db.xpTextPosX, db.xpTextPosY + y)
  elseif bar and bar.IsShown and bar:IsShown() then
    xp:SetPoint("CENTER", bar, "CENTER", 0, y)
  else
    xp:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 4 + y)
  end
  xp:Show()
  local unlocked = not db.locked
  xp:EnableMouse(unlocked)
  xp.hint:SetShown(unlocked)
end
ns.UpdateXPText = UpdateXP

-- Drag it while the frames are unlocked (General > Unlock frames).
xp:SetMovable(true)
xp:SetClampedToScreen(true)
xp:RegisterForDrag("LeftButton")
xp.hint = xp:CreateTexture(nil, "BACKGROUND")
xp.hint:SetAllPoints()
xp.hint:SetColorTexture(0.2, 0.5, 1, 0.25)
xp.hint:Hide()
xp:SetScript("OnDragStart", function(self) if not ns.db.locked then self:StartMoving() end end)
xp:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local x, y = self:GetCenter()
  ns.db.xpTextPosX, ns.db.xpTextPosY = x, y - (ns.db.xpTextY or 0)
  UpdateXP()
end)
function ns.ResetXPTextPosition()
  ns.db.xpTextPosX, ns.db.xpTextPosY, ns.db.xpTextY = nil, nil, 0
  UpdateXP()
end
if ns.ApplyLock then hooksecurefunc(ns, "ApplyLock", function() if ns.db then UpdateXP() end end) end

-- Hovering the XP bar makes the game show its own text in the same spot.
-- Two texts on top of each other can't be read, so one of them steps aside:
-- the game's (default) or Lumen's (setting "xpTextHover").
local function GameHoverTexts()
  local list = {}
  local function add(o) if o and o.SetAlpha then list[#list + 1] = o end end
  add(_G.MainMenuBarExpText)
  add(_G.MainMenuBarOverlayFrame and _G.MainMenuBarOverlayFrame.text)
  local c = _G.MainStatusTrackingBarContainer
  if c and c.bars then
    for _, b in pairs(c.bars) do add(b.OverlayFrame) add(b.Text) end
  end
  local bar = XPBar()
  if bar and bar ~= c then add(bar.OverlayFrame) add(bar.Text) add(bar.text) end
  return list
end
local hoverAcc, lastGameAlpha = 0, nil
xp:SetScript("OnUpdate", function(_, dt)
  hoverAcc = hoverAcc + dt
  if hoverAcc < 0.1 then return end
  hoverAcc = 0
  local db = ns.db
  if not db then return end
  local mode = db.xpTextHover or "mine"
  local bar = XPBar()
  local over = bar and MouseIsOver and bar.IsVisible and bar:IsVisible() and MouseIsOver(bar)
  -- Lumen's text: hidden while hovering only when the game's text should win.
  xpText:SetAlpha((over and mode == "game") and 0 or 1)
  local ga = (mode == "mine") and 0 or 1
  if ga ~= lastGameAlpha or over then
    lastGameAlpha = ga
    for _, o in ipairs(GameHoverTexts()) do pcall(o.SetAlpha, o, ga) end
  end
end)
xp:HookScript("OnHide", function()
  -- Lumen's XP text off: give the game its hover text back.
  for _, o in ipairs(GameHoverTexts()) do pcall(o.SetAlpha, o, 1) end
  lastGameAlpha = nil
end)

local xe = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION",
  "PLAYER_UPDATE_RESTING", "DISABLE_XP_GAIN", "ENABLE_XP_GAIN",
  "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED" }) do pcall(xe.RegisterEvent, xe, e) end
-- QUEST_LOG_UPDATE fires in bursts: one refresh per burst.
local pending
xe:SetScript("OnEvent", function()
  if pending then return end
  pending = true
  C_Timer.After(0.3, function() pending = nil; UpdateXP() end)
end)

---------------------------------------------------------------------------
-- Sleeping bag reminder: when the sleeping bag buff runs out by itself
-- (not when you get up early), suggest using the bag again, with a button
-- that uses it (if one is in your bags).
---------------------------------------------------------------------------
local BAG_WORDS = { "sleeping bag", "bedroll" }
local function FindBagItem()
  if not (C_Container and C_Container.GetContainerNumSlots) then return end
  for bag = 0, 4 do
    for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
      local info = C_Container.GetContainerItemInfo(bag, slot)
      local id = info and ns.Readable(info.itemID)
      if id then
        local name = (C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or (GetItemInfo and GetItemInfo(id))
        name = ns.Readable(name)
        if type(name) == "string" then
          local low = name:lower()
          for _, w in ipairs(BAG_WORDS) do
            if low:find(w, 1, true) then return name, id end
          end
        end
      end
    end
  end
end

local rem = CreateFrame("Button", "LumenSleepReminder", UIParent, "SecureActionButtonTemplate,BackdropTemplate")
rem:SetSize(260, 26)
rem:SetPoint("TOP", UIParent, "TOP", 0, -170)
rem:SetFrameStrata("HIGH")
rem:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
rem:SetBackdropColor(0.05, 0.1, 0.2, 0.85)
rem:SetBackdropBorderColor(0.5, 0.83, 1, 0.9)
rem:RegisterForClicks("AnyUp", "AnyDown")
rem.text = ns.BumpFS(rem:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
rem.text:SetPoint("CENTER")
rem:Hide()
rem:SetScript("PostClick", function(self, button)
  if not InCombatLockdown() then self:Hide() end
end)
rem:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:SetText("Sleeping bag")
  GameTooltip:AddLine(self.kind == "warn" and "Your Well-Rested buff runs out soon. Using the bag again tops it up." or "Your sleeping bag buff ran out. Using the bag again could be worth it.", 1, 1, 1, true)
  GameTooltip:AddLine(self.itemName and "Left-click: use it. Right-click: dismiss." or "Click to dismiss.", 0.7, 0.7, 0.7, true)
  GameTooltip:Show()
end)
rem:SetScript("OnLeave", function() GameTooltip:Hide() end)

-- left = seconds still on the buff (an early warning), nil = it ran out.
local function ShowReminder(left)
  if InCombatLockdown() then ns.AfterCombat("sleep reminder", function() ShowReminder(left) end) return end
  local name = FindBagItem()
  rem.itemName = name
  rem.kind = left and "warn" or "out"
  local head = left and ("|cffffd100Sleeping bag: %d min left|r"):format(math.max(1, math.floor(left / 60 + 0.5)))
    or "|cff9fd0ffSleeping bag ran out|r"
  if name then
    rem:SetAttribute("type1", "item")
    rem:SetAttribute("item1", name)
    rem:SetAttribute("type2", nil)
    rem.text:SetText(head .. " - click to use it again")
  else
    rem:SetAttribute("type1", nil)
    rem:SetAttribute("item1", nil)
    rem.text:SetText(head .. " - using it again could help")
  end
  rem:SetWidth(math.max(200, (rem.text:GetStringWidth() or 200) + 20))
  rem:Show()
  ns.Print(left and ("Your sleeping bag buff (Well-Rested) runs out in %d minutes."):format(math.max(1, math.floor(left / 60 + 0.5)))
    or "Your sleeping bag buff ran out. Using the sleeping bag again could be worth it.")
  if PlaySound and SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3 then pcall(PlaySound, SOUNDKIT.ALARM_CLOCK_WARNING_3, "Master") end
end

local lastSeen -- { name, exp } of the sleeping bag buff while it's on
local warnedFor  -- the end time we already warned about
function ns.CheckSleepRunOut(a)
  local db = ns.db
  if a then
    local exp = ns.Readable(a.expirationTime)
    exp = (type(exp) == "number" and exp > 0) and exp or nil
    lastSeen = { exp = exp }
    local warnAt = (db.sleepWarnMins or 10) * 60
    local left = exp and (exp - GetTime())
    if left and left > 0 and left <= warnAt and db.sleepRemind ~= false and db.sleepWarn ~= false
      and not (warnedFor and math.abs(warnedFor - exp) < 5) then
      warnedFor = exp
      ShowReminder(left)
    elseif rem:IsShown() and not InCombatLockdown() and (rem.kind ~= "warn" or not left or left > warnAt) then
      rem:Hide() -- back in the bag, or the bag was used again
    end
    return
  end
  if not lastSeen then return end
  local seen = lastSeen
  lastSeen = nil
  if db.sleepRemind == false then return end
  -- Only when it ran out on its own: gone at (or after) its end time.
  if seen.exp and GetTime() >= seen.exp - 2 then ShowReminder() end
end

-- /lumen sleep: list your buffs; /lumen sleep <number> picks the sleeping bag one.
function ns.SleepPick(arg)
  local P, list = ns.Print, {}
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok or not a then break end
    local name = ns.Readable(a.name)
    if type(name) == "string" then list[#list + 1] = name end
  end
  local n = tonumber(arg or "")
  if n and list[n] then
    ns.db.sleepBuff = list[n]
    P("Sleeping bag buff set to: " .. list[n])
    return
  end
  if arg == "clear" then ns.db.sleepBuff = nil P("Sleeping bag buff cleared.") return end
  local a = SleepAura()
  P("Sleeping bag buff seen now: " .. tostring(a and ns.Readable(a.name) or "none") ..
    (ns.db.sleepBuff and (" (picked: " .. ns.db.sleepBuff .. ")") or ""))
  for i, name in ipairs(list) do P(("  %d. %s"):format(i, name)) end
  P("Type /lumen sleep <number> to pick the sleeping bag buff.")
end
