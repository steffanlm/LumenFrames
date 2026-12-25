-- Lumen Frames: profiles.
-- A profile is a saved copy of all Lumen settings (sizes, colors, positions,
-- click casting...). Learned data (boat times, play time) is not part of it.
-- Profiles can be loaded by hand, picked per character, or switched
-- automatically when you go solo / join a group.
local _, ns = ...

local SKIP = { profiles = true, charProfiles = true, profileSolo = true, profileGroup = true,
  boatDocks = true, knownRecipes = true }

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
  if k:find("^player_") or k:find("^target_") or k:find("^tot_") or k:find("^pet_") then return true end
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

ns.ApplyAllSettings = ApplyAll

---------------------------------------------------------------------------
-- Export / import as text. Own simple format (never run as code):
-- s<len>:<text>  n<number>;  t / f  { key value key value ... }
---------------------------------------------------------------------------
local function Ok(x) local t = type(x) return t == "string" or t == "number" or t == "boolean" or t == "table" end
local function Ser(v, out)
  local t = type(v)
  if t == "string" then out[#out + 1] = "s" .. #v .. ":" .. v
  elseif t == "number" then out[#out + 1] = "n" .. ("%.17g"):format(v) .. ";"
  elseif t == "boolean" then out[#out + 1] = v and "t" or "f"
  elseif t == "table" then
    out[#out + 1] = "{"
    for k, x in pairs(v) do
      if (type(k) == "string" or type(k) == "number") and Ok(x) then Ser(k, out) Ser(x, out) end
    end
    out[#out + 1] = "}"
  end
end

local function Parse(s, i, depth)
  if depth > 6 then error("too deep") end
  local c = s:sub(i, i)
  if c == "s" then
    local colon = s:find(":", i, true)
    local len = colon and tonumber(s:sub(i + 1, colon - 1))
    if not len or len < 0 or colon + len > #s then error("bad text") end
    return s:sub(colon + 1, colon + len), colon + len + 1
  elseif c == "n" then
    local semi = s:find(";", i, true)
    local n = semi and tonumber(s:sub(i + 1, semi - 1))
    if not n then error("bad number") end
    return n, semi + 1
  elseif c == "t" then return true, i + 1
  elseif c == "f" then return false, i + 1
  elseif c == "{" then
    local t, count = {}, 0
    i = i + 1
    while s:sub(i, i) ~= "}" do
      if i > #s then error("cut off") end
      local k, v
      k, i = Parse(s, i, depth + 1)
      v, i = Parse(s, i, depth + 1)
      if type(k) == "table" then error("bad key") end
      t[k] = v
      count = count + 1
      if count > 20000 then error("too big") end
    end
    return t, i + 1
  end
  error("unknown data")
end

local HEADER = "LUMEN1:"
function ns.ExportProfile(name)
  local snap = name and Profiles()[name]
  if not snap then return nil end
  local out = { HEADER }
  Ser(snap, out)
  return table.concat(out)
end

-- Returns true, or false and a reason.
function ns.ImportProfile(name, text)
  name = name and strtrim(name) or ""
  if name == "" then return false, "Give the profile a name first." end
  text = strtrim(text or "")
  if text:sub(1, #HEADER) ~= HEADER then return false, "That isn't a Lumen profile text (it should start with LUMEN1:)." end
  local ok, data = pcall(Parse, text, #HEADER + 1, 0)
  if not ok or type(data) ~= "table" then return false, "The text is damaged or cut off. Copy all of it again." end
  local snap, n = {}, 0
  for k, v in pairs(data) do
    if IsSetting(k) then snap[k] = v n = n + 1 end
  end
  if n == 0 then return false, "No Lumen settings found in that text." end
  Profiles()[name] = snap
  return true, n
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
