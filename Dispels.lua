-- Lumen Frames: work out which debuff types the player can remove right now.
-- Re-run on spec, talent and spellbook changes (see Core.lua).
--
-- The game's own "dispellable" aura filter is what decides in combat; this
-- table drives /lumen dispels and the out-of-combat fallback.
-- NOTE: Spell IDs are from The War Within / early Midnight data. Verify each one
-- in game with /lumen dispels on every healer spec before release.
local _, ns = ...

-- Each entry: a spell (or talent passive) that, when known, grants dispel types.
-- "Improved" talents are listed as their own entries so they add their extra type.
local DISPEL_SPELLS = {
  PRIEST = {
    { 527,    { Magic = true } },              -- Purify (Holy/Disc) / Dispel Magic rank 1 (older class kit)
    { 988,    { Magic = true } },              -- Dispel Magic rank 2 (older class kit)
    { 390632, { Disease = true } },            -- Improved Purify (talent)
    { 213634, { Disease = true } },            -- Purify Disease (Shadow)
    { 528,    { Disease = true } },            -- Cure Disease (older class kit)
    { 552,    { Disease = true } },            -- Abolish Disease (older class kit)
  },
  PALADIN = {
    { 4987,   { Magic = true } },              -- Cleanse (Holy)
    { 393024, { Poison = true, Disease = true } }, -- Improved Cleanse (talent)
    { 213644, { Poison = true, Disease = true } }, -- Cleanse Toxins (Prot/Ret)
    { 1152,   { Poison = true, Disease = true } }, -- Purify (older class kit)
  },
  DRUID = {
    { 88423,  { Magic = true } },              -- Nature's Cure (Resto)
    { 392378, { Curse = true, Poison = true } }, -- Improved Nature's Cure (talent)
    { 2782,   { Curse = true, Poison = true } }, -- Remove Corruption
    { 8946,   { Poison = true } },             -- Cure Poison (older class kit)
    { 2893,   { Poison = true } },             -- Abolish Poison (older class kit)
  },
  SHAMAN = {
    { 77130,  { Magic = true } },              -- Purify Spirit (Resto)
    { 383016, { Curse = true } },              -- Improved Purify Spirit (talent)
    { 51886,  { Curse = true } },              -- Cleanse Spirit
    { 383013, { Poison = true } },             -- Poison Cleansing Totem
    { 526,    { Poison = true } },             -- Cure Poison (older class kit)
    { 2870,   { Disease = true } },            -- Cure Disease (older class kit)
  },
  MONK = {
    { 115450, { Magic = true } },              -- Detox (Mistweaver)
    { 388874, { Poison = true, Disease = true } }, -- Improved Detox (talent)
    { 218164, { Poison = true, Disease = true } }, -- Detox (Brewmaster/Windwalker)
  },
  EVOKER = {
    { 360823, { Magic = true, Poison = true } }, -- Naturalize (Preservation)
    { 365585, { Poison = true } },             -- Expunge
    { 374251, { Curse = true, Poison = true, Disease = true, Bleed = true } }, -- Cauterizing Flame
  },
  MAGE = {
    { 475,    { Curse = true } },              -- Remove Curse
  },
  WARLOCK = {
    { 89808,  { Magic = true }, pet = true },  -- Singe Magic (Imp)
  },
}

-- Spells that remove debuffs from friends. Several can also hit enemies
-- (Dispel Magic, Purify), so the game doesn't call them "helpful"; the click
-- casting spell picker uses this to list them anyway.
ns.FRIENDLY_DISPEL_IDS = {}
for _, list in pairs(DISPEL_SPELLS) do
  for _, e in ipairs(list) do ns.FRIENDLY_DISPEL_IDS[e[1]] = true end
end
ns.FRIENDLY_DISPEL_IDS[988] = true -- Dispel Magic rank 2 (older class kit)
ns.FRIENDLY_DISPEL_NAMES = {
  ["Dispel Magic"] = true, ["Mass Dispel"] = true, ["Purify"] = true, ["Cleanse"] = true,
  ["Cleanse Toxins"] = true, ["Cure Disease"] = true, ["Abolish Disease"] = true,
  ["Purify Disease"] = true, ["Cure Poison"] = true, ["Abolish Poison"] = true,
  ["Remove Curse"] = true, ["Remove Lesser Curse"] = true, ["Remove Corruption"] = true,
  ["Nature's Cure"] = true, ["Purify Spirit"] = true, ["Cleanse Spirit"] = true,
  ["Detox"] = true, ["Naturalize"] = true, ["Expunge"] = true, ["Cauterizing Flame"] = true,
}

local function IsKnown(spellID, isPet)
  if isPet then
    return (IsSpellKnown and IsSpellKnown(spellID, true)) or false
  end
  if IsPlayerSpell and IsPlayerSpell(spellID) then return true end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
    if ok and known then return true end
  end
  return (IsSpellKnown and IsSpellKnown(spellID)) or false
end

ns.dispelTypes = {}

-- Colors match Blizzard's DebuffTypeColor so players recognise them.
ns.DISPEL_COLORS = {
  Magic   = { 0.15, 0.75, 1.00 }, -- a little brighter than Blizzard's blue so it stands out
  Curse   = { 0.60, 0.00, 1.00 },
  Disease = { 0.90, 0.55, 0.10 }, -- brighter than Blizzard's brown so it stands out
  Poison  = { 0.00, 0.60, 0.00 },
  Bleed   = { 0.80, 0.00, 0.00 },
  Unknown = { 1.00, 0.82, 0.00 }, -- used in combat when the type is secret
}

function ns.UpdateDispelAbilities()
  local _, class = UnitClass("player")
  local found = {}
  for _, entry in ipairs(DISPEL_SPELLS[class] or {}) do
    if IsKnown(entry[1], entry.pet) then
      for t in pairs(entry[2]) do found[t] = true end
    end
  end

  -- Only refresh frames if something actually changed.
  local changed = false
  for t in pairs(found) do if not ns.dispelTypes[t] then changed = true end end
  for t in pairs(ns.dispelTypes) do if not found[t] then changed = true end end
  ns.dispelTypes = found
  if changed and ns.RefreshAll then ns.RefreshAll() end
end

-- The spell name that removes this type (last known entry wins: the better one).
function ns.DispelSpellFor(dispelName)
  if not dispelName or not ns.dispelTypes[dispelName] then return nil end
  local _, class = UnitClass("player")
  local best
  for _, entry in ipairs(DISPEL_SPELLS[class] or {}) do
    if entry[2][dispelName] and not entry.pet and IsKnown(entry[1]) then best = entry[1] end
  end
  local name = best and C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(best)
  return type(name) == "string" and name or nil
end

function ns.CanDispelType(dispelName)
  return dispelName ~= nil and ns.dispelTypes[dispelName] == true
end

---------------------------------------------------------------------------
-- Group buffs the player provides, for the out-of-combat "missing" reminder.
-- { castSpellID, auraSpellID }
---------------------------------------------------------------------------
local RAID_BUFFS = {
  PRIEST  = { 21562, 21562 }, -- Power Word: Fortitude
  DRUID   = { 1126, 1126 },   -- Mark of the Wild
  MAGE    = { 1459, 1459 },   -- Arcane Intellect
  WARRIOR = { 6673, 6673 },   -- Battle Shout
  SHAMAN  = { 462854, 462854 }, -- Skyfury
  -- EVOKER Blessing of the Bronze applies a different aura per class; not handled yet.
}

function ns.GetPlayerRaidBuff()
  local _, class = UnitClass("player")
  local b = RAID_BUFFS[class]
  if b and IsKnown(b[1]) then return b[1], b[2] end
end
