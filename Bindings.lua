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
local PickRanks, ResetRanks -- defined further down (heal ranks)
-- Where a player is: zone (and subzone when they're near you). Group
-- members anywhere; other players only when near you (then it's your zone).
local function MapName(id)
  local info = id and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
  return info and ns.Readable(info.name)
end
function ns.UnitLocation(unit)
  local R = ns.Readable
  if not unit or not R(UnitExists(unit)) or not R(UnitIsPlayer(unit)) then return nil end
  if R(UnitIsConnected(unit)) == false then return "Offline" end
  local near = R(UnitIsUnit(unit, "player")) or R(UnitIsVisible(unit))
  local zone
  if R(UnitInParty(unit)) or R(UnitInRaid(unit)) then
    if C_Map and C_Map.GetBestMapForUnit then
      local ok, id = pcall(C_Map.GetBestMapForUnit, unit)
      zone = ok and MapName(R(id))
    end
    if not zone and IsInRaid() and GetNumGroupMembers then
      for i = 1, GetNumGroupMembers() do
        local name, _, _, _, _, _, z = GetRaidRosterInfo(i)
        if name and R(UnitIsUnit(unit, "raid" .. i)) then zone = R(z) break end
      end
    end
  end
  if near then
    local mine = R(GetRealZoneText())
    zone = zone or mine
    local sub = R(GetSubZoneText())
    if zone and zone == mine and sub and sub ~= "" and sub ~= zone then zone = zone .. " - " .. sub end
  end
  return zone
end

-- Distance to a group member: yards from map positions when the game gives
-- them (not inside dungeons), else the 40-yard range check, else nil.
local function WorldPos(unit)
  local R = ns.Readable
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and C_Map.GetWorldPosFromMapPos) then return end
  local ok, map = pcall(C_Map.GetBestMapForUnit, unit)
  map = ok and R(map)
  if not map then return end
  local ok2, pos = pcall(C_Map.GetPlayerMapPosition, map, unit)
  if not ok2 or not pos then return end
  local ok3, cont, wp = pcall(C_Map.GetWorldPosFromMapPos, map, pos)
  if not ok3 or not cont or not wp then return end
  local x, y = R(wp.x), R(wp.y)
  cont = R(cont)
  if not (cont and x and y) or (x == 0 and y == 0) then return end
  return cont, x, y
end
-- The continent a unit is on (Kalimdor, Eastern Kingdoms, ...), from the
-- map's parents. nil when the game gives no map (some instances).
local function ContinentName(unit)
  local R = ns.Readable
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then return end
  local ok, id = pcall(C_Map.GetBestMapForUnit, unit)
  id = ok and R(id)
  local CONT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2
  for _ = 1, 10 do
    if not id or id == 0 then return end
    local info = C_Map.GetMapInfo(id)
    if not info then return end
    if R(info.mapType) == CONT then return R(info.name) end
    id = R(info.parentMapID)
  end
end

function ns.UnitDistance(unit)
  local R = ns.Readable
  if not unit or R(UnitIsUnit(unit, "player")) then return nil end
  if not (R(UnitInParty(unit)) or R(UnitInRaid(unit))) then return nil end
  -- Other continent: say which one instead of a distance.
  local k1, k2 = ContinentName("player"), ContinentName(unit)
  if k1 and k2 and k1 ~= k2 then return "on " .. k2 end
  local c1, x1, y1 = WorldPos("player")
  local c2, x2, y2 = WorldPos(unit)
  if c1 and c2 and c1 ~= c2 and k2 then return "on " .. k2 end
  if c1 and c2 and c1 == c2 then
    local d = math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
    if d < 1000 then return ("%d yd"):format(math.floor(d + 0.5)) end
    return ("%.1f km"):format(d * 0.9144 / 1000)
  end
  if UnitInRange then
    local ok, inRange, checked = pcall(UnitInRange, unit)
    inRange, checked = ok and R(inRange), ok and R(checked)
    if checked then return inRange and "within 40 yd" or "over 40 yd" end
  end
  return nil
end

-- How a group member travels right now: "on a flight", "on a boat",
-- "mounted", or nil (on foot / unknown). The game tells addons little about
-- other players, so besides UnitOnTaxi and mount buffs Lumen samples their
-- map position each second and goes by speed:
--   over 22 yd/s = flight path (an epic mount does 14);
--   steady 8.5-14 yd/s with no mount or speed buff readable = boat/zeppelin.
local track = {} -- unit token -> { {t, cont, x, y}, ... } newest last
local SPEED_BUFF = { ["Travel Form"] = true, ["Ghost Wolf"] = true, ["Aspect of the Cheetah"] = true,
  ["Aspect of the Pack"] = true, ["Sprint"] = true, ["Cat Form"] = true, ["Swim Speed"] = true }
local sampler = CreateFrame("Frame")
local acc = 0
sampler:SetScript("OnUpdate", function(_, el)
  acc = acc + el
  if acc < 1 then return end
  acc = 0
  if not ns.db or ns.db.hoverDistance == false or not IsInGroup() then wipe(track) return end
  local t = GetTime()
  local prefix, n = "party", 4
  if IsInRaid() then prefix, n = "raid", GetNumGroupMembers() end
  for i = 1, n do
    local u = prefix .. i
    if UnitExists(u) then
      local c, x, y = WorldPos(u)
      local list = track[u] or {}
      track[u] = list
      if c then list[#list + 1] = { t, c, x, y } else wipe(list) end
      while #list > 6 do table.remove(list, 1) end
    else
      track[u] = nil
    end
  end
end)
local function Speeds(unit)
  for u, list in pairs(track) do
    if ns.Readable(UnitIsUnit(unit, u)) and #list >= 4 then
      local v = {}
      for i = #list - 2, #list do
        local a, b = list[i - 1], list[i]
        if not a or a[2] ~= b[2] or b[1] - a[1] > 4 then return nil end
        v[#v + 1] = math.sqrt((b[3] - a[3]) ^ 2 + (b[4] - a[4]) ^ 2) / (b[1] - a[1])
      end
      return math.min(unpack(v)), math.max(unpack(v))
    end
  end
end
local function MountOrSpeedBuff(unit)
  -- true = mount buff, "speed" = a speed buff, false = none, nil = can't tell
  if not (C_UnitAuras and C_UnitAuras.GetAuraDataByIndex) then return nil end
  local R, found = ns.Readable, false
  for i = 1, 40 do
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok then return nil end
    if not a then break end
    local id, name = R(a.spellId), R(a.name)
    if not id and not name then return nil end -- hidden (combat)
    if id and C_MountJournal and C_MountJournal.GetMountFromSpell then
      local ok2, m = pcall(C_MountJournal.GetMountFromSpell, id)
      if ok2 and R(m) then return true end
    end
    if name and SPEED_BUFF[name] then found = "speed" end
  end
  return found
end
function ns.UnitTravel(unit)
  local R = ns.Readable
  if not unit or not R(UnitExists(unit)) or not R(UnitIsPlayer(unit)) then return nil end
  if R(UnitIsUnit(unit, "player")) then
    if UnitOnTaxi("player") then return "on a flight" end
    if ns.OnBoat and ns.OnBoat() then return "on a boat" end
    if IsMounted() then return "mounted" end
    return nil
  end
  local ok, taxi = pcall(UnitOnTaxi, unit)
  if ok and R(taxi) then return "on a flight" end
  local mount = MountOrSpeedBuff(unit)
  local lo, hi = Speeds(unit)
  if hi and lo > 22 then return "on a flight" end
  if mount == true then return "mounted" end
  -- Next to you while you're on a boat: on it too.
  if ns.OnBoat and ns.OnBoat() and R(UnitIsVisible(unit)) then return "on a boat" end
  -- Moving across the map while not moving by themselves = carried.
  if lo and lo >= 4 and GetUnitSpeed then
    local ok2, own = pcall(GetUnitSpeed, unit)
    if ok2 and R(own) == 0 then return "on a boat" end
  end
  if mount == false and lo and lo >= 8.5 and hi <= 14 and (hi - lo) / hi <= 0.15 then return "on a boat" end
  return nil
end

local function ShowBindingTooltip(btn)
  local db = ns.db
  local unit = btn.unit or btn:GetAttribute("unit")
  local where = db.hoverLocation ~= false and ns.UnitLocation(unit) or nil
  local dist = db.hoverDistance ~= false and ns.UnitDistance(unit) or nil
  if dist then where = where and (where .. " - " .. dist) or dist end
  local how = db.hoverTravel ~= false and ns.UnitTravel(unit) or nil
  if how then where = where and (where .. " - " .. how) or how end
  local bindingsOn = db.bindingTooltip and not (db.bindingTooltipCombat == false and InCombatLockdown())
  local list = {}
  for _, b in ipairs(db.bindings or {}) do
    local spell = b.spell and strtrim(b.spell) or ""
    if b.key and b.key ~= "" and spell ~= "" then list[#list + 1] = { b.key, spell } end
  end
  if not bindingsOn then list = {} end
  if #list == 0 and not where then return end
  if (db.bindingTooltipAnchor or "cursor") == "cursor" then
    -- Follows the mouse; a little right of the cursor so it doesn't cover it.
    if not pcall(GameTooltip.SetOwner, GameTooltip, btn, "ANCHOR_CURSOR_RIGHT", 20, -10) then
      GameTooltip:SetOwner(btn, "ANCHOR_CURSOR")
    end
  else
    GameTooltip_SetDefaultAnchor(GameTooltip, btn)
  end
  local name = unit and ns.Readable(UnitName(unit))
  -- One line: "name - location - distance" (location in light blue).
  GameTooltip:SetText((name or "Click casting") .. (where and (" - |cff99e6ff" .. where .. "|r") or ""), 1, 0.82, 0)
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
    -- (not "a and f()": that keeps only f's first value)
    local lr, lrow
    if ns.LevelRank then lr, _, lrow = ns.LevelRank(e[2], unit) end
    if lr and lrow then
      label = label .. " |cffffd100rank for level " .. lrow[2] .. " (target lvl " .. tostring(ns.Readable(UnitLevel(unit))) .. ")|r"
    elseif db.rankTooltip ~= false and ns.BestRank then
      local best, need, list = ns.BestRank(e[2], unit)
      if list and InCombatLockdown() then
        label = label .. " |cff8a8a8a(in combat: top rank)|r"
      elseif best and ns.db.autoRank ~= false then
        label = label .. " |cff40ff40" .. (best.sub or "rank") .. " (~" .. math.floor(best.heal + 0.5) .. ")|r"
      elseif best then
        label = label .. " |cff8a8a8abest: " .. (best.sub or "rank") .. " (~" .. math.floor(best.heal + 0.5) .. ")|r"
      elseif list then
        label = label .. " |cff8a8a8a(health hidden: top rank)|r"
      end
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
    if PickRanks then ns.SafeCall("heal rank", PickRanks, self) end
    ns.SafeCall("binding tooltip", ShowBindingTooltip, self)
  end)
  btn:HookScript("OnLeave", function(self)
    if ns.hoverBtn == self then ns.hoverBtn = nil end
    if self.lumenRankOn and not InCombatLockdown() then ResetRanks(self) end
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


---------------------------------------------------------------------------
-- Best heal rank: out of combat, while you hover a frame, each click-cast
-- heal is switched to the cheapest rank that still fills the player up
-- (missing health minus heals already on the way). Heal sizes come from the
-- spell tooltips, so your +healing is included the way the game shows it.
-- In combat the game locks click-cast spells and hides party health, so
-- there the binding casts the spell as you bound it (its highest rank).
---------------------------------------------------------------------------
local RANK_IDS = {
  ["Lesser Heal"] = { 2050, 2052, 2053 },
  ["Heal"] = { 2054, 2055, 6063, 6064 },
  ["Greater Heal"] = { 2060, 10963, 10964, 10965, 25314 },
  ["Flash Heal"] = { 2061, 9472, 9473, 9474, 10915, 10916, 10917 },
  ["Prayer of Healing"] = { 596, 996, 10960, 10961, 25316 },
  ["Healing Touch"] = { 5185, 5186, 5187, 5188, 5189, 6778, 8903, 9758, 9888, 9889, 25297 },
  ["Regrowth"] = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 },
  ["Healing Wave"] = { 331, 332, 547, 913, 939, 959, 8005, 10395, 10396, 25357 },
  ["Lesser Healing Wave"] = { 8004, 8008, 8010, 10466, 10467, 10468 },
  ["Chain Heal"] = { 1064, 10622, 10623 },
  ["Holy Light"] = { 635, 639, 647, 1026, 1042, 3472, 10328, 10329, 25292 },
  ["Flash of Light"] = { 19750, 19939, 19940, 19941, 19942, 19943 },
}
local Readable = function(v) if ns.Readable then return ns.Readable(v) end return v end

-- Buffs and HoTs: the game refuses a rank whose level is more than 10 above
-- the target's ("lvl 39 can't get Renew rank 8"). { id, level learned }.
local LEVEL_RANKS = {
  ["Renew"] = { {139,8},{6074,14},{6075,20},{6076,26},{6077,32},{6078,38},{10927,44},{10928,50},{10929,56},{25315,60} },
  ["Power Word: Shield"] = { {17,6},{592,12},{600,18},{3747,24},{6065,30},{6066,36},{10898,42},{10899,48},{10900,54},{10901,60} },
  ["Power Word: Fortitude"] = { {1243,1},{1244,12},{1245,24},{2791,36},{10937,48},{10938,60} },
  ["Divine Spirit"] = { {14752,30},{14818,40},{14819,50},{27841,60} },
  ["Shadow Protection"] = { {976,30},{10957,42},{10958,56} },
  ["Rejuvenation"] = { {774,4},{1058,10},{1430,16},{2090,22},{2091,28},{3627,34},{8910,40},{9839,46},{9840,52},{9841,58},{25299,60} },
  ["Mark of the Wild"] = { {1126,1},{5232,10},{6756,20},{5234,30},{8907,40},{9884,50},{9885,60} },
  ["Thorns"] = { {467,6},{782,14},{1075,24},{8914,34},{9756,44},{9910,54} },
  ["Arcane Intellect"] = { {1459,1},{1460,14},{1461,28},{10156,42},{10157,56} },
  ["Blessing of Might"] = { {19740,4},{19834,12},{19835,22},{19836,32},{19837,42},{19838,52},{25291,60} },
  ["Blessing of Wisdom"] = { {19742,14},{19850,24},{19852,34},{19853,44},{19854,54},{25290,60} },
}
ns.LEVEL_RANKS = LEVEL_RANKS

local function SpellName(id)
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, id)
    if ok and Readable(n) then return n end
  end
  if GetSpellInfo then return (GetSpellInfo(id)) end
end

local function IsKnownId(id)
  if IsPlayerSpell then local ok, v = pcall(IsPlayerSpell, id) if ok and v then return true end end
  if IsSpellKnown then local ok, v = pcall(IsSpellKnown, id) if ok and v then return true end end
  return false
end

-- Average heal from the tooltip ("Heals your target for 307 to 353").
local function HealOf(id)
  if not (C_TooltipInfo and C_TooltipInfo.GetSpellByID) then return end
  local ok, data = pcall(C_TooltipInfo.GetSpellByID, id)
  if not ok or not data or not data.lines then return end
  for i = 2, #data.lines do
    local t = Readable(data.lines[i].leftText)
    if type(t) == "string" then
      t = t:gsub("(%d),(%d)", "%1%2")
      local a, b = t:match("(%d+) to (%d+)")
      if a then return (tonumber(a) + tonumber(b)) / 2 end
      local one = t:match("[Hh]eals?[^%d]- for (%d+)")
      if one then return tonumber(one) end
    end
  end
end

local function SubText(id)
  if C_Spell and C_Spell.GetSpellSubtext then
    local ok, v = pcall(C_Spell.GetSpellSubtext, id)
    if ok and Readable(v) and v ~= "" then return v end
  end
end

-- Spellbook entries named like the spell (a client that lists every rank).
local function BookIds(base, out, seen)
  if not (C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo) then return end
  local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
  local okN, n = pcall(C_SpellBook.GetNumSpellBookSkillLines)
  if not okN or not n then return end
  for i = 1, n do
    local ok, line = pcall(C_SpellBook.GetSpellBookSkillLineInfo, i)
    if ok and line and line.numSpellBookItems then
      for j = line.itemIndexOffset + 1, line.itemIndexOffset + line.numSpellBookItems do
        local ok2, info = pcall(C_SpellBook.GetSpellBookItemInfo, j, bank)
        local id = ok2 and info and Readable(info.spellID)
        if id and not seen[id] and Readable(info.name) == base then seen[id] = true out[#out + 1] = id end
      end
    end
  end
end

local rankCache = {}
local function RanksOf(base)
  if rankCache[base] ~= nil then return rankCache[base] or nil end
  local ids, seen = {}, {}
  for _, id in ipairs(RANK_IDS[base] or {}) do
    if not seen[id] and IsKnownId(id) and SpellName(id) == base then seen[id] = true ids[#ids + 1] = id end
  end
  BookIds(base, ids, seen)
  local list = {}
  for _, id in ipairs(ids) do
    local heal = HealOf(id)
    if heal then list[#list + 1] = { id = id, heal = heal, sub = SubText(id) } end
  end
  table.sort(list, function(a, b) return a.heal < b.heal end)
  -- One rank (or none readable): nothing to choose.
  rankCache[base] = #list >= 2 and list or false
  return rankCache[base] or nil
end

local rankEv = CreateFrame("Frame")
for _, e in ipairs({ "SPELLS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_TAB" }) do
  pcall(rankEv.RegisterEvent, rankEv, e)
end

-- Highest known rank of a buff / HoT the unit's level allows (nil = any rank,
-- or no rank table). Second value: true when it had to go below your top rank.
local function LevelRank(base, unit)
  local list = LEVEL_RANKS[base]
  if not list or not unit or not UnitExists(unit) then return end
  local lvl = Readable(UnitLevel(unit))
  if type(lvl) ~= "number" or lvl <= 0 then return end -- hidden or "??"
  local function Scan(known)
    local best, top, n
    n = 0
    for _, r in ipairs(list) do
      if known(r) then
        top, n = r[1], n + 1
        if r[2] <= lvl + 10 then best = r end
      end
    end
    return best, top, n
  end
  local best, top, n = Scan(function(r) return IsKnownId(r[1]) end)
  if n <= 1 then
    -- Client that only reports your top rank as known: assume every rank up
    -- to your level is trained (the trainer teaches them in order).
    local me = Readable(UnitLevel("player")) or 0
    best, top = Scan(function(r) return r[2] <= me end)
  end
  if not best or best[1] == top then return end -- top rank is fine: cast as bound
  return best[1], true, best
end
ns.LevelRank = LevelRank

-- What the unit needs, or nil when the game hides it.
local function Need(unit)
  if not unit or not UnitExists(unit) then return end
  if Readable(UnitIsDeadOrGhost(unit)) ~= false then return end
  local hp, max = Readable(UnitHealth(unit)), Readable(UnitHealthMax(unit))
  if not hp or not max or max <= 0 then return end
  local inc = 0
  if UnitGetIncomingHeals then
    local ok, v = pcall(UnitGetIncomingHeals, unit)
    inc = ok and Readable(v) or 0
  end
  return math.max(0, max - hp - inc)
end

-- The cheapest rank that fills them up, else the biggest.
function ns.BestRank(base, unit)
  local list = RanksOf(base)
  if not list then return end
  local need = Need(unit)
  if not need then return nil, nil, list end
  for _, r in ipairs(list) do
    if r.heal >= need then return r, need, list end
  end
  return list[#list], need, list
end

local ranked = setmetatable({}, { __mode = "k" }) -- buttons with a rank picked
ResetRanks = function(btn)
  local unit = btn.unit or btn:GetAttribute("unit")
  -- Buffs and HoTs keep the rank the player's level allows (that stays true in combat).
  for _, a in ipairs(btn.lumenRankAttrs or {}) do btn:SetAttribute(a[1], LevelRank(a[2], unit) or a[2]) end
  btn.lumenRankOn = nil
  ranked[btn] = nil
end

-- Entering combat: put every picked rank back to the spell as bound, since
-- the game won't let it change until combat ends. (This event still comes
-- just before the lock.)
local function RankSignature()
  local t = {}
  for _, b in ipairs(ns.db.bindings or {}) do
    local sp = b.spell and strtrim(b.spell) or ""
    local l = sp ~= "" and RanksOf(sp)
    if l then t[#t + 1] = sp .. #l end
  end
  return table.concat(t, ",")
end
local lastSig
rankEv:RegisterEvent("PLAYER_REGEN_DISABLED")
rankEv:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_REGEN_DISABLED" then
    for b in pairs(ranked) do pcall(ResetRanks, b) end
    return
  end
  wipe(rankCache)
  if event == "PLAYER_EQUIPMENT_CHANGED" or not ns.db then return end
  if rankEv.pending then return end
  rankEv.pending = true
  C_Timer.After(2, function()
    rankEv.pending = nil
    if not ns.db then return end
    local sig = RankSignature()
    if sig ~= lastSig then
      lastSig = sig
      if not InCombatLockdown() and ns.ApplyBindings then ns.SafeCall("click casting", ns.ApplyBindings) end
    end
  end)
end)

PickRanks = function(btn)
  if InCombatLockdown() or not btn.lumenRankAttrs or #btn.lumenRankAttrs == 0 then return end
  if ns.db.autoRank == false then if btn.lumenRankOn then ResetRanks(btn) end return end
  local unit = btn.unit or btn:GetAttribute("unit")
  for _, a in ipairs(btn.lumenRankAttrs) do
    local r = ns.BestRank(a[2], unit)
    local want = r and r.id or LevelRank(a[2], unit) or a[2]
    if btn:GetAttribute(a[1]) ~= want then btn:SetAttribute(a[1], want) end
  end
  btn.lumenRankOn = true
  ranked[btn] = true
end

local rankTick = CreateFrame("Frame")
local rankAcc = 0
rankTick:SetScript("OnUpdate", function(_, dt)
  rankAcc = rankAcc + dt
  if rankAcc < 0.25 then return end
  rankAcc = 0
  local b = ns.hoverBtn
  if b and b.lumenRankAttrs then ns.SafeCall("heal rank", PickRanks, b) end
end)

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
  local rankAttrs = {}
  btn.lumenRankAttrs = rankAttrs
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
        if not macro and (RanksOf(spell) or LEVEL_RANKS[spell]) then rankAttrs[#rankAttrs + 1] = { prefix .. "spell" .. n, spell } end
      elseif keys < MAX_KEYS then
        keys = keys + 1
        Set(btn, "lumen-key" .. keys, b.key)
        Set(btn, "*type-LumenKey" .. keys, macro and "macro" or "spell")
        Set(btn, (macro and "*macrotext-LumenKey" or "*spell-LumenKey") .. keys, macro or spell)
        if not macro and (RanksOf(spell) or LEVEL_RANKS[spell]) then rankAttrs[#rankAttrs + 1] = { "*spell-LumenKey" .. keys, spell } end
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

local AllButtons
-- Every 2 s out of combat: buff / HoT ranks follow each frame's player level
-- (party changes, level ups), so they're right before a pull, not only on hover.
C_Timer.NewTicker(2, function()
  if InCombatLockdown() or not ns.db or not AllButtons then return end
  for _, btn in ipairs(AllButtons()) do
    if btn.lumenRankAttrs and #btn.lumenRankAttrs > 0 and btn ~= ns.hoverBtn then
      local unit = btn.unit or btn:GetAttribute("unit")
      for _, a in ipairs(btn.lumenRankAttrs) do
        if LEVEL_RANKS[a[2]] then
          local want = LevelRank(a[2], unit) or a[2]
          if btn:GetAttribute(a[1]) ~= want then btn:SetAttribute(a[1], want) end
        end
      end
    end
  end
end)

AllButtons = function()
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
