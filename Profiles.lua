-- Lumen Frames: profiles.
-- A profile is a saved copy of all Lumen settings (sizes, colors, positions,
-- click casting...). Learned data (boat times, play time) is not part of it.
-- Profiles can be loaded by hand, picked per character, or switched
-- automatically when you go solo / join a group.
local _, ns = ...

local SKIP = { profiles = true, charProfiles = true, profileSolo = true, profileGroup = true,
  boatDocks = true }

local function Copy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = Copy(x) end
  return t
end

-- Settings keys: everything with a default, the per-frame copies
-- (player_ / target_ / tot_) and the click-cast list.
local function IsSetting(k)
  if type(k) ~= "string" or SKIP[k] then return false end
  if ns.defaults[k] ~= nil then return true end
  if k == "bindings" then return true end
  if k:find("^player_") or k:find("^target_") or k:find("^tot_") then return true end
  return false
end

local function Profiles()
  ns.db.profiles = ns.db.profiles or {}
  return ns.db.profiles
end

local function CharKey()
  local name = UnitName("player") or "?"
  local realm = GetRealmName and GetRealmName() or ""
  return name .. " - " .. realm
end

function ns.ProfileNames()
  local list = {}
  for name in pairs(Profiles()) do list[#list + 1] = name end
  table.sort(list)
  return list
end

function ns.SaveProfile(name)
  name = name and strtrim(name) or ""
  if name == "" then ns.Print("Give the profile a name first.") return end
  local snap = {}
  for k, v in pairs(ns.db) do
    if IsSetting(k) then snap[k] = Copy(v) end
  end
  Profiles()[name] = snap
  ns.db.activeProfile = name
  ns.Print(("Profile '%s' saved."):format(name))
end

local function ApplyAll()
  if InCombatLockdown() then
    ns.AfterCombat("profile", ApplyAll)
    ns.Print("Profile will apply when combat ends.")
    return
  end
  ns.SafeCall("profile layout", ns.ApplyLayout)
  ns.SafeCall("profile lock", ns.ApplyLock)
  if ns.ApplyPlayerLayout and ns.playerPlate then ns.SafeCall("profile player", ns.ApplyPlayerLayout) end
  if ns.ApplyBindings then ns.SafeCall("profile bindings", ns.ApplyBindings) end
  if ns.HideBlizzardFrames then ns.SafeCall("profile blizzard", ns.HideBlizzardFrames) end
  if ns.RestyleAll then ns.SafeCall("profile style", ns.RestyleAll) end
  if ns.RefreshOptions then ns.SafeCall("profile options", ns.RefreshOptions) end
end

function ns.LoadProfile(name, quiet)
  local snap = name and Profiles()[name]
  if not snap then ns.Print(("No profile called '%s'."):format(tostring(name))) return end
  for k, v in pairs(snap) do
    if IsSetting(k) then ns.db[k] = Copy(v) end
  end
  ns.db.activeProfile = name
  ApplyAll()
  if not quiet then
    ns.Print(("Profile '%s' loaded. A few things (like hiding Blizzard frames) need /reload."):format(name))
  end
end

function ns.DeleteProfile(name)
  if not Profiles()[name] then return end
  Profiles()[name] = nil
  local db = ns.db
  if db.activeProfile == name then db.activeProfile = nil end
  if db.profileSolo == name then db.profileSolo = nil end
  if db.profileGroup == name then db.profileGroup = nil end
  for c, p in pairs(db.charProfiles or {}) do if p == name then db.charProfiles[c] = nil end end
  ns.Print(("Profile '%s' deleted."):format(name))
end

function ns.GetCharProfile() return (ns.db.charProfiles or {})[CharKey()] end
function ns.SetCharProfile(name)
  ns.db.charProfiles = ns.db.charProfiles or {}
  ns.db.charProfiles[CharKey()] = (name ~= "" and name) or nil
end

-- Which profile should be active now? Solo/group switching wins over the
-- character's own profile.
local function Wanted()
  local db = ns.db
  local grouped = IsInGroup and IsInGroup()
  local p = grouped and db.profileGroup or (not grouped and db.profileSolo) or nil
  if p and p ~= "" and Profiles()[p] then return p end
  p = ns.GetCharProfile()
  if p and Profiles()[p] then return p end
end

local function Check(force)
  local want = Wanted()
  if want and (force or want ~= ns.db.activeProfile) then
    ns.LoadProfile(want, true)
    ns.Print(("Using profile '%s'."):format(want))
  end
end
ns.CheckProfile = Check

local wasGrouped
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:SetScript("OnEvent", function(_, event)
  if not ns.db then return end
  local grouped = IsInGroup and IsInGroup() or false
  if event == "PLAYER_LOGIN" then
    C_Timer.After(1, function() Check(false) end)
  elseif grouped ~= wasGrouped then
    Check(false)
  end
  wasGrouped = grouped
end)
