-- Lumen Frames: raid frames and pet frames.
--  * Raid: a second secure header that only shows in a raid (the party
--    frames hide themselves there). Same look as the party frames, smaller,
--    in group columns. Its own spot, dragged by its own bar.
--  * Pets: hunter / warlock pets (and yours) in small frames under the party.
-- Both reuse the party button code (SetupButton); btn.isRaid / btn.isPet
-- pick the smaller sizes in ns.FrameCfg.
local _, ns = ...
local BAR = "Interface\\Buttons\\WHITE8x8"
local raid, raidAnchor, pets

local INIT = [[
  local h = self:GetParent()
  self:SetWidth(h:GetAttribute("unitWidth"))
  self:SetHeight(h:GetAttribute("unitHeight"))
  self:SetAttribute("*type1", "target")
  self:SetAttribute("*type2", "togglemenu")
  h:CallMethod("LumenInitButton", self:GetName())
]]

local function MakeHeader(name, template, flag)
  local ok, h = pcall(CreateFrame, "Frame", name, UIParent, template)
  if not ok or not h then return end
  h:SetAttribute("template", "SecureUnitButtonTemplate")
  h:SetAttribute("initialConfigFunction", INIT)
  function h:LumenInitButton(n)
    local btn = n and _G[n]
    if btn and not btn.content then
      btn[flag] = true
      ns.SafeCall("button setup", ns.SetupButton, btn)
    end
  end
  table.insert(ns.extraHeaders, h)
  return h
end

local function Prebuild(h, n)
  -- Make all buttons now, out of combat, so none are built mid-fight.
  h:SetAttribute("startingIndex", -(n - 1))
  h:Show()
  h:SetAttribute("startingIndex", 1)
  for _, child in ipairs({ h:GetChildren() }) do
    if child:GetName() and not child.content then h:LumenInitButton(child:GetName()) end
  end
end

function ns.ApplyRaidLayout()
  local db = ns.db
  if InCombatLockdown() then ns.AfterCombat("raidlayout", ns.ApplyRaidLayout) return end
  if raid then
    local w, hgt, sp = db.raidWidth or 80, db.raidHeight or 40, db.raidSpacing or 3
    raidAnchor:ClearAllPoints()
    raidAnchor:SetPoint(db.raidPoint or "TOPLEFT", UIParent, db.raidRelPoint or "TOPLEFT", db.raidX or 30, db.raidY or -220)
    raidAnchor:SetWidth(w)
    raid:SetAttribute("unitWidth", w)
    raid:SetAttribute("unitHeight", hgt)
    raid:SetAttribute("yOffset", -sp)
    raid:SetAttribute("columnSpacing", sp)
    if db.raidGroupsHorizontal then
      -- Groups as rows instead of columns.
      raid:SetAttribute("point", "LEFT")
      raid:SetAttribute("xOffset", sp)
      raid:SetAttribute("yOffset", 0)
      raid:SetAttribute("columnAnchorPoint", "TOP")
    else
      raid:SetAttribute("point", "TOP")
      raid:SetAttribute("xOffset", 0)
      raid:SetAttribute("columnAnchorPoint", "LEFT")
    end
    raid:SetAttribute("groupBy", db.raidSortByRole and "ASSIGNEDROLE" or "GROUP")
    raid:SetAttribute("groupingOrder", db.raidSortByRole and "TANK,HEALER,DAMAGER,NONE" or "1,2,3,4,5,6,7,8")
    for _, c in ipairs({ raid:GetChildren() }) do if c.content then c:SetSize(w, hgt) end end
    if db.raidFrames == false then raid:Hide() else raid:Show() end
  end
  if pets then
    local pw, ph = db.petWidth or db.width, db.petHeight or 22
    pets:SetAttribute("unitWidth", pw)
    pets:SetAttribute("unitHeight", ph)
    pets:SetAttribute("yOffset", -(db.spacing or 2))
    pets:ClearAllPoints()
    if db.petPos == "right" and ns.partyHeader then
      pets:SetPoint("TOPLEFT", ns.partyHeader, "TOPRIGHT", 6 + (db.petX or 0), db.petY or 0)
    elseif ns.partyHeader then
      pets:SetPoint("TOPLEFT", ns.partyHeader, "BOTTOMLEFT", db.petX or 0, -6 + (db.petY or 0))
    end
    for _, c in ipairs({ pets:GetChildren() }) do if c.content then c:SetSize(pw, ph) end end
    if db.petFrames == false then pets:Hide() else pets:Show() end
  end
  if ns.ApplyRaidLock then ns.ApplyRaidLock() end
end

function ns.ApplyRaidLock()
  if not raidAnchor then return end
  local locked = ns.db.locked
  raidAnchor:EnableMouse(not locked)
  raidAnchor:SetShown(not locked and ns.db.raidFrames ~= false)
end

function ns.CreateRaidHeaders()
  local db = ns.db
  if raid or pets then return end
  -- Raid
  raidAnchor = CreateFrame("Frame", "LumenFramesRaidAnchor", UIParent, "BackdropTemplate")
  raidAnchor:SetHeight(16)
  raidAnchor:SetMovable(true)
  raidAnchor:SetClampedToScreen(true)
  raidAnchor:RegisterForDrag("LeftButton")
  raidAnchor:SetBackdrop({ bgFile = BAR })
  raidAnchor:SetBackdropColor(0.5, 0.83, 1, 0.6)
  local label = ns.BumpFS(raidAnchor:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"))
  label:SetPoint("CENTER")
  label:SetText("Lumen raid (drag)")
  raidAnchor:SetScript("OnDragStart", function(self) if not InCombatLockdown() then self:StartMoving() end end)
  raidAnchor:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    db.raidPoint, db.raidRelPoint, db.raidX, db.raidY = p, rp, x, y
  end)
  raid = MakeHeader("LumenFramesRaidHeader", "SecureGroupHeaderTemplate", "isRaid")
  if raid then
    raid:SetPoint("TOPLEFT", raidAnchor, "BOTTOMLEFT", 0, -2)
    raid:SetAttribute("showRaid", true)
    raid:SetAttribute("showParty", false)
    raid:SetAttribute("showPlayer", true)
    raid:SetAttribute("sortMethod", "INDEX")
    raid:SetAttribute("groupFilter", "1,2,3,4,5,6,7,8")
    raid:SetAttribute("maxColumns", 8)
    raid:SetAttribute("unitsPerColumn", 5)
  end
  -- Pets
  pets = MakeHeader("LumenFramesPetHeader", "SecureGroupPetHeaderTemplate", "isPet")
  if pets then
    pets:SetAttribute("showParty", true)
    pets:SetAttribute("showPlayer", true)
    pets:SetAttribute("showRaid", false)
    pets:SetAttribute("point", "TOP")
    pets:SetAttribute("sortMethod", "INDEX")
  end
  ns.ApplyRaidLayout()
  ns.ApplyRaidLock()
  if raid then Prebuild(raid, 40) end
  if pets then Prebuild(pets, 5) end
  ns.ApplyRaidLayout() -- show/hide per setting after building
  if ns.ApplyBindings then ns.SafeCall("click casting", ns.ApplyBindings) end
  if ns.HideBlizzardFrames then ns.SafeCall("hiding Blizzard frames", ns.HideBlizzardFrames) end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
  ns.SafeCall("raid and pet frames", function()
    if InCombatLockdown() then ns.AfterCombat("raidcreate", ns.CreateRaidHeaders) else ns.CreateRaidHeaders() end
  end)
end)
