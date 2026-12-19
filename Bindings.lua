-- Lumen Frames: mouseover click casting.
-- While the mouse is over the player frame or a party frame, a bound mouse
-- button or key casts a chosen spell on that frame's unit.
--
--  * Mouse buttons become secure attributes on the button itself, e.g.
--    "shift-type2" = "spell", "shift-spell2" = "Flash Heal".
--  * Keys are bound only while hovering: a secure OnEnter wrapper calls
--    SetBindingClick for each key, OnLeave/OnHide clears them. Each key
--    clicks the frame with a virtual button "LumenKeyN", mapped to
--    "*type-LumenKeyN" = "spell". This works in combat, because the
--    wrappers run in the restricted environment.
-- All attribute changes happen out of combat (ns.AfterCombat).
local _, ns = ...

local MAX_KEYS = 20
local MOUSE = { BUTTON1 = "1", BUTTON2 = "2", BUTTON3 = "3", BUTTON4 = "4", BUTTON5 = "5" }

-- "ALT-CTRL-SHIFT-BUTTON2" -> attribute prefix "alt-ctrl-shift-", button "2".
-- "SHIFT-F" -> nil (a key, not a mouse button).
local function ParseMouse(binding)
  local mods, last = binding:match("^(.-)([^%-]+)$")
  local n = MOUSE[last]
  if not n then return nil end
  local prefix = ""
  for _, m in ipairs({ "ALT", "CTRL", "SHIFT" }) do
    if mods:find(m .. "-", 1, true) then prefix = prefix .. m:lower() .. "-" end
  end
  return prefix, n
end
ns.ParseMouseBinding = ParseMouse

local wrapper -- secure handler that owns the OnEnter/OnLeave wrappers
local wrapped = {}
local applied = setmetatable({}, { __mode = "k" }) -- btn -> attribute names we set

local function Wrap(btn)
  if wrapped[btn] then return end
  wrapper = wrapper or CreateFrame("Frame", "LumenFramesBindingHandler", UIParent, "SecureHandlerBaseTemplate")
  SecureHandlerWrapScript(btn, "OnEnter", wrapper, [[
    local n = self:GetAttribute("lumen-nkeys") or 0
    for i = 1, n do
      local key = self:GetAttribute("lumen-key" .. i)
      if key then self:SetBindingClick(true, key, self, "LumenKey" .. i) end
    end
  ]])
  SecureHandlerWrapScript(btn, "OnLeave", wrapper, [[ self:ClearBindings() ]])
  SecureHandlerWrapScript(btn, "OnHide", wrapper, [[ self:ClearBindings() ]])
  wrapped[btn] = true
end

-- Hover tooltip: which mouse buttons / keys cast what on this frame's unit.
local hooked = setmetatable({}, { __mode = "k" })
local function ShowBindingTooltip(btn)
  local db = ns.db
  if not db.bindingTooltip then return end
  if db.bindingTooltipCombat == false and InCombatLockdown() then return end
  local unit = btn.unit or btn:GetAttribute("unit")
  local list = {}
  for _, b in ipairs(db.bindings or {}) do
    local spell = b.spell and strtrim(b.spell) or ""
    if b.key and b.key ~= "" and spell ~= "" then list[#list + 1] = { b.key, spell } end
  end
  if #list == 0 then return end
  if (db.bindingTooltipAnchor or "cursor") == "cursor" then
    -- Follows the mouse; a little right of the cursor so it doesn't cover it.
    if not pcall(GameTooltip.SetOwner, GameTooltip, btn, "ANCHOR_CURSOR_RIGHT", 20, -10) then
      GameTooltip:SetOwner(btn, "ANCHOR_CURSOR")
    end
  else
    GameTooltip_SetDefaultAnchor(GameTooltip, btn)
  end
  local name = unit and ns.Readable(UnitName(unit))
  GameTooltip:SetText(name or "Click casting", 1, 0.82, 0)
  for _, e in ipairs(list) do
    if e[2] == ns.SMART_DISPEL then
      local m, d = ns.SmartDispelSpells()
      e = { e[1], (m and d) and (m .. " / " .. d) or m or d or "Smart dispel (no dispel known)" }
    end
    local icon = C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(e[2])
    local label = icon and ("|T" .. tostring(icon) .. ":14:14:0:0:64:64:5:59:5:59|t " .. e[2]) or e[2]
    local r, g, b = 1, 1, 1
    if C_Spell and C_Spell.IsSpellUsable then
      local ok, usable = pcall(C_Spell.IsSpellUsable, e[2])
      if ok and ns.Readable(usable) == false then r, g, b = 0.55, 0.55, 0.55 end
    end
    GameTooltip:AddDoubleLine(ns.BindingLabel(e[1]), label, 0.6, 0.8, 1, r, g, b)
  end
  GameTooltip:Show()
end
local function HookTooltip(btn)
  if hooked[btn] then return end
  hooked[btn] = true
  btn:HookScript("OnEnter", function(self)
    ns.hoverBtn = self -- the HoT tracker uses this to know who a click-cast went to
    ns.SafeCall("binding tooltip", ShowBindingTooltip, self)
  end)
  btn:HookScript("OnLeave", function(self)
    if ns.hoverBtn == self then ns.hoverBtn = nil end
    GameTooltip:Hide()
  end)
end

-- "Smart dispel": one binding that removes magic or disease, whichever the
-- unit has. The game can't pick a spell by debuff type for us in combat, so
-- it's a macro: the magic dispel first; if there's nothing magic to remove,
-- the game refuses it before casting and the next line (disease) goes.
ns.SMART_DISPEL = "Smart dispel"
local MAGIC = { "Dispel Magic", "Cleanse", "Purify", "Nature's Cure", "Purify Spirit", "Detox", "Naturalize" }
local DISEASE = { "Abolish Disease", "Cure Disease", "Purify Disease", "Cleanse Toxins", "Purify", "Cleanse", "Detox" }
local function Known(name)
  if C_Spell and C_Spell.GetSpellInfo then
    local ok, info = pcall(C_Spell.GetSpellInfo, name)
    local id = ok and info and ns.Readable(info.spellID)
    if id then
      if IsPlayerSpell and IsPlayerSpell(id) then return true end
      if IsSpellKnown and IsSpellKnown(id) then return true end
    end
  end
  return GetSpellInfo and GetSpellInfo(name) ~= nil or false
end
local function FirstKnown(list)
  for _, n in ipairs(list) do if Known(n) then return n end end
end
function ns.SmartDispelSpells()
  local m, d = FirstKnown(MAGIC), FirstKnown(DISEASE)
  if m == d then d = nil end
  return m, d
end
local function SmartDispelMacro()
  local m, d = ns.SmartDispelSpells()
  if not m and not d then return nil end
  local lines = {}
  if m then lines[#lines + 1] = "/cast [@mouseover,help,nodead] " .. m end
  if d then lines[#lines + 1] = "/cast [@mouseover,help,nodead] " .. d end
  lines[#lines + 1] = "/run UIErrorsFrame:Clear()" -- hide "Nothing to dispel" from the first try
  return table.concat(lines, "\n")
end

local function Set(btn, name, value)
  btn:SetAttribute(name, value)
  applied[btn][#applied[btn] + 1] = name
end

local function ApplyTo(btn)
  if not btn or not btn.content then return end
  applied[btn] = applied[btn] or {}
  -- Undo what we set last time, so removed bindings really go away.
  for _, name in ipairs(applied[btn]) do btn:SetAttribute(name, nil) end
  wipe(applied[btn])
  ClearOverrideBindings(btn) -- hover keys; frame:ClearBindings() exists only in secure snippets

  local keys = 0
  for _, b in ipairs(ns.db.bindings or {}) do
    local spell = b.spell and strtrim(b.spell) or ""
    if b.key and b.key ~= "" and spell ~= "" then
      local prefix, n = ParseMouse(b.key)
      local macro = spell == ns.SMART_DISPEL and SmartDispelMacro() or nil
      if spell == ns.SMART_DISPEL and not macro then
        -- No dispel known: leave the button alone.
      elseif prefix then
        Set(btn, prefix .. "type" .. n, macro and "macro" or "spell")
        Set(btn, prefix .. (macro and "macrotext" or "spell") .. n, macro or spell)
      elseif keys < MAX_KEYS then
        keys = keys + 1
        Set(btn, "lumen-key" .. keys, b.key)
        Set(btn, "*type-LumenKey" .. keys, macro and "macro" or "spell")
        Set(btn, (macro and "*macrotext-LumenKey" or "*spell-LumenKey") .. keys, macro or spell)
      end
    end
  end
  Set(btn, "lumen-nkeys", keys)
  if keys > 0 then Wrap(btn) end
  HookTooltip(btn)
  -- Which spell each button / key casts here, so the HoT tracker knows what
  -- you cast on whom even when the game hides the spell id in combat.
  local map = {}
  local k = 0
  for _, b in ipairs(ns.db.bindings or {}) do
    local spell = b.spell and strtrim(b.spell) or ""
    if b.key and b.key ~= "" and spell ~= "" and spell ~= ns.SMART_DISPEL then
      local prefix, n = ParseMouse(b.key)
      if prefix then map[prefix .. n] = spell
      elseif k < MAX_KEYS then k = k + 1 map["LumenKey" .. k] = spell end
      if ns.DebuffTracker and ns.DebuffTracker.IdFromName then ns.DebuffTracker.IdFromName(spell) end
    elseif b.key and b.key ~= "" and spell == ns.SMART_DISPEL and not ParseMouse(b.key) and k < MAX_KEYS
      and SmartDispelMacro() then -- ApplyTo gave it a key slot too
      k = k + 1
    end
  end
  btn.lumenBindSpells = map
  if not btn.lumenPreClick then
    btn.lumenPreClick = true
    local BTN = { LeftButton = "1", RightButton = "2", MiddleButton = "3", Button4 = "4", Button5 = "5" }
    btn:HookScript("PreClick", function(self, button)
      local m = self.lumenBindSpells
      if not m then return end
      local spell
      if BTN[button] then
        local prefix = (IsAltKeyDown() and "alt-" or "") .. (IsControlKeyDown() and "ctrl-" or "")
          .. (IsShiftKeyDown() and "shift-" or "")
        spell = m[prefix .. BTN[button]]
      else
        spell = m[button]
      end
      if spell then
        ns.pendingCast = { spell = spell, unit = self.unit or self:GetAttribute("unit"), t = GetTime() }
        ns.lastClickCast = ns.pendingCast -- Tracker clears pendingCast; Overheal reads this copy
      end
    end)
  end
end

local function AllButtons()
  local list = {}
  if ns.playerPlate then list[#list + 1] = ns.playerPlate end
  for _, f in ipairs(ns.extraFrames or {}) do list[#list + 1] = f end
  local header = LumenFramesPartyHeader
  if header then
    for _, child in ipairs({ header:GetChildren() }) do
      if child.content then list[#list + 1] = child end
    end
  end
  for _, h in ipairs(ns.extraHeaders or {}) do -- raid and pet frames
    for _, child in ipairs({ h:GetChildren() }) do
      if child.content then list[#list + 1] = child end
    end
  end
  return list
end

function ns.ApplyBindings()
  ns.db.bindings = ns.db.bindings or {}
  local queued = not ns.AfterCombat("bindings", function()
    for _, btn in ipairs(AllButtons()) do ns.SafeCall("click casting", ApplyTo, btn) end
  end)
  if queued then ns.Print("Click casting changes will apply when combat ends.") end
end

-- Clique (or a similar addon) also writes click attributes on our frames.
function ns.ClickCastConflict()
  local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
  if loaded and loaded("Clique") then return "Clique" end
end

-- "SHIFT-BUTTON2" -> "Shift + Right click", "CTRL-F" -> "Ctrl + F".
local MOUSE_NAMES = { BUTTON1 = "Left click", BUTTON2 = "Right click", BUTTON3 = "Middle click",
  BUTTON4 = "Mouse button 4", BUTTON5 = "Mouse button 5",
  MOUSEWHEELUP = "Wheel up", MOUSEWHEELDOWN = "Wheel down" }
function ns.BindingLabel(key)
  if not key or key == "" then return "Click to set" end
  local parts = {}
  for p in key:gmatch("[^%-]+") do
    local n = p:match("^BUTTON(%d+)$")
    parts[#parts + 1] = MOUSE_NAMES[p] or (n and ("Mouse button " .. n)) or (p:sub(1, 1) .. p:sub(2):lower())
  end
  return table.concat(parts, " + ")
end
