-- Exile Compass by Buffa0. Unofficial helper for Path of Exile 2, not affiliated with Grinding Gear Games.
-- Runs Path of Building 2 without a window and compares an item with the equipped one. Never saves anything in PoB.
local pob = os.getenv("APPDATA"):gsub("\\", "/") .. "/Path of Building Community (PoE2)"
local tmp = os.getenv("TEMP"):gsub("\\", "/") .. "/"
package.path = pob .. "/lua/?.lua;" .. pob .. "/lua/?/init.lua;" .. package.path
package.cpath = pob .. "/?.dll;" .. package.cpath
for _, m in ipairs({ "lzip" }) do package.preload[m] = function() return {} end end

local callbacks, mainObject = {}, nil
function runCallback(name, ...)
  if callbacks[name] then return callbacks[name](...) end
  if mainObject and mainObject[name] then return mainObject[name](mainObject, ...) end
end
function SetCallback(n, f) callbacks[n] = f end
function GetCallback(n) return callbacks[n] end
function SetMainObject(o) mainObject = o end

local img = {}; img.__index = img
function img:Load() self.valid = true end
function img:Unload() self.valid = false end
function img:IsValid() return self.valid end
function img:SetLoadingPriority() end
function img:ImageSize() return 1, 1 end
function NewImageHandle() return setmetatable({}, img) end

for _, n in ipairs({ "RenderInit", "SetClearColor", "SetDrawLayer", "SetViewport", "SetDrawColor", "DrawImage",
  "DrawImageQuad", "DrawString", "SetWindowTitle", "SetCursorPos", "ShowCursor", "Copy", "MakeDir", "RemoveDir",
  "SetProfiling", "TakeScreenshot", "Restart", "Exit", "SetForeground", "ConClear", "ConExecute", "OpenURL",
  "SpawnProcess", "AbortSubScript", "ConPrintf", "ConPrintTable", "SetDPIScaleOverridePercent" }) do _G[n] = function() end end
function GetScreenSize() return 1920, 1080 end
function GetVirtualScreenSize() return 1920, 1080 end
function GetScreenScale() return 1 end
function GetDPIScaleOverridePercent() return 1 end
function GetDrawColor() return 1, 1, 1, 1 end
function DrawStringWidth() return 1 end
function DrawStringCursorIndex() return 0 end
function StripEscapes(t) return (t:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")) end
function GetAsyncCount() return 0 end
function NewFileSearch() end
function GetCursorPos() return 0, 0 end
function IsKeyDown() return false end
function Paste() return "" end
function Deflate() return "" end
function Inflate() return "" end
function GetTime() return math.floor(os.clock() * 1000) end
function GetScriptPath() return pob end
function GetRuntimePath() return pob end
function GetUserPath() return tmp end
function GetWorkDir() return pob end
function SetWorkDir() end
function LaunchSubScript() end
function IsSubScriptRunning() return false end
function GetCloudProvider() end

local function path(f) if not f:match("%.lua$") then f = f .. ".lua" end return pob .. "/" .. f end
function LoadModule(f, ...) return assert(loadfile(path(f)))(...) end
function PCall(fn, ...)
  local a, n = { ... }, select("#", ...)
  local r = { xpcall(function() return fn(unpack(a, 1, n)) end, debug.traceback) }
  if r[1] then return nil, unpack(r, 2) end
  return r[2]
end
function PLoadModule(f, ...)
  local fn, err = loadfile(path(f))
  if not fn then return err end
  return PCall(fn, ...)
end

arg = {}
local src = io.open(pob .. "/Launch.lua", "r"):read("*a"):gsub("^#[^\n]*", "")
assert(loadstring(src, "@Launch.lua"))()
mainObject.continuousIntegrationMode = true
runCallback("OnInit")
runCallback("OnFrame")
assert(not mainObject.promptMsg, mainObject.promptMsg)

local build
local function recalc()
  build.buildFlag = true
  runCallback("OnFrame")
end

-- The answers are lines with tab-separated fields that the window draws.
local function round(v) return math.floor((v or 0) * 10 + 0.5) / 10 end
local function row(...)
  local t = { ... }
  for i = 1, select("#", ...) do t[i] = (tostring(t[i]):gsub("[\t\r\n]", " ")) end
  return table.concat(t, "\t")
end

-- arg: rad 1 = build-fil, rad 2 = resistance-straff, rad 3 = klarade Spirit-quests, t.ex. "100"
-- the game's own estimates for your level (evasion is exact, armour approximate)
local function evadePct(evasion)
  local acc = data.monsterAccuracyTable[build.characterLevel]
  return math.floor(95 * evasion / (evasion + 4 * acc) + 0.5)
end
local function armourPct(armour)
  if armour <= 0 then return 0 end
  return math.floor(armour / (armour + data.monsterDamageTable[build.characterLevel] * data.misc.ArmourRatio) * 100 + 0.5)
end
local function minionLevels(it)
  local n = 0
  for _, list in ipairs({ it and it.implicitModLines or {}, it and it.explicitModLines or {} }) do
    for _, m in ipairs(list) do
      local v = m.line:match("([%+%-]?%d+) to Level of all Minion")
      if v then n = n + tonumber(v) end
    end
  end
  return n
end

-- the quest rewards the config knows about; the account API does not send them, so the player ticks them
function Quests()
  local out = {}
  local function flat(t) return (t:gsub("[\r\n\t]+", ", ")) end
  for _, q in ipairs(data.questRewards) do
    if q.useConfig then
      local f = { "QUEST", q.Info, q.Description, q.Area, q.Stat and flat(q.Stat) or "" }
      for _, o in ipairs(q.Options or {}) do f[#f + 1] = flat(o) end
      out[#out + 1] = table.concat(f, "\t")
    end
  end
  return table.concat(out, "\n")
end

-- "Beira=1;Tasalio's Test=2": 1 is taken, or the number of the chosen option
local function applyQuests(input, quests)
  local taken = {}
  for info, n in quests:gmatch("([^;=]+)=(%d+)") do taken[info] = tonumber(n) end
  for _, q in ipairs(data.questRewards) do
    if q.useConfig then
      local key, n = "quest" .. q.Description .. q.Area .. q.Info, taken[q.Info]
      if q.Stat then input[key] = n ~= nil else input[key] = n and q.Options[n] or "None" end
    end
  end
end

function Load(args)
  local file, penalty, quests, logLevel = args:match("([^\n]*)\n([^\n]*)\n([^\n]*)\n?([^\n]*)")
  local f = assert(io.open(file, "r"), "Cannot open " .. file)
  local xml = f:read("*a"); f:close()
  mainObject.main:SetMode("BUILD", false, "Gearvag", xml)
  runCallback("OnFrame"); runCallback("OnFrame")
  build = mainObject.main.modes["BUILD"]
  local input = build.configTab.input
  input.resistancePenalty = tonumber(penalty)
  local keys = { "questAct 1FreythornKing In The Mists", "questAct 3Azak BogIgnagduk", "questInterlude 3Kriar VillageLythara" }
  -- "100" is the old form with only the three Spirit bosses
  if quests:match("^[01]+$") then
    for i, k in ipairs(keys) do input[k] = quests:sub(i, i) == "1" end
  else
    applyQuests(input, quests)
  end
  -- like the game's own numbers: no made-up enemy (PoB otherwise guesses level 82 with armour and res)
  for _, k in ipairs({ "enemyArmour", "enemyEvasion", "enemyFireResist", "enemyColdResist", "enemyLightningResist", "enemyChaosResist" }) do input[k] = 0 end
  build.configTab:BuildModList()
  -- if all weapons are in set II, PoB still counts minions on the empty set I. Move them in memory (never saved).
  local tab = build.itemsTab
  local function id(slot) return tab.slots[slot] and tab.slots[slot].selItemId or 0 end
  if id("Weapon 1") == 0 and id("Weapon 2") == 0 and id("Weapon 1 Swap") ~= 0 then
    for _, slot in ipairs({ "Weapon 1", "Weapon 2" }) do
      tab.slots[slot]:SetSelItemId(id(slot .. " Swap"))
      tab.slots[slot .. " Swap"]:SetSelItemId(0)
    end
    for _, group in ipairs(build.skillsTab.socketGroupList) do
      if group.slot then group.slot = group.slot:gsub(" Swap$", "") end
      group.set1, group.set2 = true, true
    end
  end
  recalc(); recalc()
  -- the game's log knows about a new level at once, pathofexile.com only on an area change
  if (tonumber(logLevel) or 0) > build.characterLevel then
    build.characterLevel = tonumber(logLevel)
    build.characterLevelAutoMode = false
    build.configTab:UpdateLevel()
    recalc()
  end
  local o = build.calcsTab.mainOutput
  return row("CHAR", build.characterLevel, round(o.Life), round(o.EnergyShield), round(o.Spirit), o.FireResist, o.ColdResist, o.LightningResist, o.ChaosResist, armourPct(o.Armour or 0), evadePct(o.Evasion or 0))
end
-- Sync: fetches the character from the account with PoB's saved, temporary key and saves the build file.
-- The key is never renewed and PoB's Settings.xml is not changed.
local function apiGet(token, endpoint)
  local curl = require("lcurl.safe")
  local body = {}
  local easy = curl.easy()
  easy:setopt_url("https://api.pathofexile.com" .. endpoint)
  easy:setopt(curl.OPT_HTTPHEADER, { "Authorization: Bearer " .. token })
  easy:setopt(curl.OPT_USERAGENT, "Path of Building/" .. tostring(launch.versionNumber))
  easy:setopt(curl.OPT_ACCEPT_ENCODING, "")
  easy:setopt(curl.OPT_TIMEOUT, 20)
  easy:setopt_writefunction(function(d) body[#body + 1] = d return true end)
  local _, err = easy:perform()
  local code = easy:getinfo(curl.INFO_RESPONSE_CODE)
  easy:close()
  if err then error("No contact with pathofexile.com: " .. err:msg(), 0) end
  if code == 401 then error("The login is not accepted. Open PoB2 and log in again.", 0) end
  if code == 429 then error("Too many requests. Wait a minute.", 0) end
  if code ~= 200 then error("pathofexile.com svarade " .. code, 0) end
  return (assert(require("dkjson").decode(table.concat(body)), "Could not parse the answer."))
end

-- Renews the saved login the same way PoB does (refresh token), and saves the new values in PoB's Settings.xml, so you do not
-- have to open PoB. Only called when the login has expired and PoB is not running. A copy of the old file is kept next to it.
-- arg: line 1 = Settings.xml, line 2 (only for tests) = address of the token service
function Refresh(args)
  local settingsFile, url = args:match("([^\n]*)\n?([^\n]*)")
  if url == "" then url = "https://www.pathofexile.com/oauth/token" end
  local f = assert(io.open(settingsFile, "r"), "PoB2 has no settings yet. Log in to PoB2 first.")
  local text = f:read("*a"); f:close()
  local refresh = text:match('lastRefreshToken="([^"]+)"')
  if not refresh or refresh == "nil" or not text:match('lastToken="[^"]*"') or not text:match('tokenExpiry="[^"]*"') then
    error("There is no saved login. Open PoB2, go to Import/Export Build and log in once.", 0)
  end
  -- the old token stops working when a new one is issued, so make sure the file can be written first
  local probe = io.open(settingsFile, "a")
  if not probe then error("Cannot write PoB2's settings file.", 0) end
  probe:close()
  local curl = require("lcurl.safe")
  local body = {}
  local easy = curl.easy()
  easy:setopt_url(url)
  easy:setopt_postfields("client_id=pob&grant_type=refresh_token&refresh_token=" .. refresh)
  easy:setopt(curl.OPT_USERAGENT, "Path of Building/" .. tostring(launch.versionNumber))
  easy:setopt(curl.OPT_TIMEOUT, 20)
  easy:setopt_writefunction(function(d) body[#body + 1] = d return true end)
  local _, err = easy:perform()
  local code = easy:getinfo(curl.INFO_RESPONSE_CODE)
  easy:close()
  if err then error("No contact with pathofexile.com: " .. err:msg(), 0) end
  if code ~= 200 then error("pathofexile.com did not accept the saved login (" .. tostring(code) .. "). Open PoB2 and log in again.", 0) end
  local data = require("dkjson").decode(table.concat(body))
  if type(data) ~= "table" or not data.access_token or not data.refresh_token or not data.expires_in then error("Unexpected answer when renewing the login.", 0) end
  local bak = io.open(settingsFile .. ".exile-compass.bak", "w")
  if bak then bak:write(text); bak:close() end
  local function set(t, key, value) return (t:gsub(key .. '="[^"]*"', function() return key .. '="' .. value .. '"' end, 1)) end
  text = set(text, "lastToken", data.access_token)
  text = set(text, "lastRefreshToken", data.refresh_token)
  text = set(text, "tokenExpiry", tostring(os.time() + data.expires_in))
  local out = assert(io.open(settingsFile, "w"), "Cannot write PoB2's settings file.")
  out:write(text); out:close()
  return "ok"
end
-- the account's characters; current = the one you played last. arg: PoB's Settings.xml
function Chars(settingsFile)
  local f = assert(io.open(settingsFile, "r"), "PoB2 has no settings yet. Log in to PoB2 first.")
  local settings = f:read("*a"); f:close()
  local token = settings:match('lastToken="([^"]+)"')
  local expiry = tonumber(settings:match('tokenExpiry="(%d+)"'))
  if not token or token == "nil" or not expiry or expiry < os.time() + 30 then error("The login has expired. Open PoB2 and fetch the character list once.", 0) end
  local out = {}
  for _, c in ipairs(apiGet(token, "/character/poe2").characters or {}) do
    out[#out + 1] = row("CHAR", c.name, c.class, c.level, c.league or "", c.current and 1 or 0)
  end
  return table.concat(out, "\n")
end

-- stable text of a table, to see whether anything has changed since the last sync
local function stable(v)
  if type(v) ~= "table" then return tostring(v) end
  local keys = {}
  for k in pairs(v) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  local t = {}
  for _, k in ipairs(keys) do t[#t + 1] = tostring(k) .. "=" .. stable(v[k]) end
  return "{" .. table.concat(t, ",") .. "}"
end
local lastSig

-- The gem in PoB's data that a skill or support from the account stands for.
local function accountGem(item)
  local name = tostring(item.typeLine or "") .. (item.support and " Support" or "")
  return data.gems[data.gemForBaseName[name:lower()] or ""]
end
-- How much the supports raise the skill's limit, from PoB's gem data (Overabundance: "base_limit_+").
-- The number on the gem itself does not include this. Only skills that have a limit are affected.
local function effectLimit(main, supports)
  if not (main and main.skillTypes[SkillType.Limit]) then return 0 end
  local bonus = 0
  for _, effect in ipairs(supports) do
    for _, set in ipairs(effect.statSets or {}) do
      for _, stat in ipairs(set.constantStats or {}) do
        if stat[1] == "base_limit_+" then bonus = bonus + stat[2] end
      end
    end
  end
  return bonus
end
local function limitBonus(skill)
  local gem, supports = accountGem(skill), {}
  for _, item in ipairs(skill.socketedItems or {}) do
    local support = accountGem(item)
    if support then supports[#supports + 1] = support.grantedEffect end
  end
  return effectLimit(gem and gem.grantedEffect, supports)
end
-- the same for a group of gems in PoB (the first is the skill)
local function gemLimit(gems)
  local effects = {}
  for i, gem in ipairs(gems) do
    local d = gem.gemData or build.data.gems[gem.gemId or ""]
    local effect = d and d.grantedEffect
    if i == 1 then effects.main = effect elseif effect then effects[#effects + 1] = effect end
  end
  return effectLimit(effects.main, effects)
end
-- How many minions each skill summons: "name=count;name=count"
local function summonsOf(skills)
  local out = {}
  for _, s in ipairs(skills or {}) do
    for _, tab in ipairs(s.gemTabs or {}) do
      for _, page in ipairs(tab.pages or {}) do
        for _, line in ipairs(page.stats or {}) do
          local n = tostring(line):match("^Summons (%d+) ")
          if n then out[#out + 1] = tostring(s.typeLine) .. "=" .. (tonumber(n) + limitBonus(s)) end
        end
      end
    end
  end
  return table.concat(out, ";")
end
-- for the tests: the same count from a file with the account's skills
function Summons(path)
  local f = assert(io.open(path, "r"), "Cannot open " .. path)
  local text = f:read("*a"); f:close()
  return summonsOf(require("dkjson").decode(text))
end

-- line 4 = the character's name if already known (saves a request to the list)
-- arg: line 1 = PoB's Settings.xml, line 2 = build file, line 3 = resistance penalty for your act
function Sync(args)
  local settingsFile, file, penalty, known = args:match("([^\n]*)\n([^\n]*)\n([^\n]*)\n([^\n]*)")
  local f = assert(io.open(settingsFile, "r"), "PoB2 has no settings yet. Log in to PoB2 first.")
  local settings = f:read("*a"); f:close()
  local token = settings:match('lastToken="([^"]+)"')
  local expiry = tonumber(settings:match('tokenExpiry="(%d+)"'))
  if not token or token == "nil" or not expiry or expiry < os.time() + 30 then
    error("The login has expired. Open PoB2, go to Import/Export Build and fetch the character list once. Then sync again.", 0)
  end

  local name = known ~= "" and known or nil
  if not name then
    local list = apiGet(token, "/character/poe2").characters or {}
    local lower = file:match("[^\\/]*$"):lower()
    for _, c in ipairs(list) do
      if lower:find(c.name:lower(), 1, true) and (not name or #c.name > #name) then name = c.name end
    end
    if not name and #list == 1 then name = list[1].name end
  end
  if not name then error("Cannot find a character whose name is in the build file's name.", 0) end
  local char = apiGet(token, "/character/poe2/" .. name:gsub("[^%w_%-]", function(ch) return string.format("%%%02X", ch:byte()) end)).character
  assert(char, "Got no character data.")
  local summons = summonsOf(char.skills)
  local sig = file .. penalty .. stable({ char.level, char.equipment, char.skills, char.passives, char.jewels, char.quest_stats })
  if sig == lastSig then return row("SYNC", name, char.level, 0, char.league or "", char.class or "", summons) end

  local fh = io.open(file, "r")
  local old = fh and fh:read("*a") or nil
  if fh then fh:close() end
  mainObject.main:SetMode("BUILD", false, "Gearvag", old)
  runCallback("OnFrame"); runCallback("OnFrame")
  build = mainObject.main.modes["BUILD"]
  local okBefore, before = pcall(Snapshot, build)
  build.importTab:ImportPassiveTreeAndJewels(char)
  build.importTab:ImportItemsAndSkills(char)
  -- PoB's import guesses the act wrong here, so the chosen act applies
  build.configTab.input.resistancePenalty = tonumber(penalty)
  build.configTab:BuildModList()
  recalc(); recalc()
  -- a change list that cannot be made must not stop the sync
  local ok, changes = pcall(function() return Changes(before, Snapshot(build)) end)
  lastChanges = okBefore and ok and changes or ""
  local xml = assert(build:SaveDB(file), "PoB could not create the build file.")

  if old then local bak = assert(io.open(file .. ".bak", "w")); bak:write(old); bak:close() end
  local out = assert(io.open(file, "w")); out:write(xml); out:close()
  lastSig = sig
  return row("SYNC", name, char.level, 1, char.league or "", char.class or "", summons)
end

local DEF = { { "Life", "Life" }, { "EnergyShield", "Energy Shield" }, { "Spirit", "Spirit" }, { "FireResist", "Fire res" },
  { "ColdResist", "Cold res" }, { "LightningResist", "Lightning res" }, { "ChaosResist", "Chaos res" }, { "Armour", "Armour" },
  { "Evasion", "Evasion" }, { "Str", "Strength" }, { "Dex", "Dexterity" }, { "Int", "Intelligence" } }
local SLOTS = { "Weapon 1", "Weapon 2", "Weapon 1 Swap", "Weapon 2 Swap", "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Belt" }

-- minions first; otherwise the skills marked "Include in Full DPS" in PoB, otherwise the main skill
local function dps(o)
  if o.Minion then return o.Minion.CombinedDPS or 0 end
  if (o.FullDPS or 0) > 0 then return o.FullDPS end
  return o.CombinedDPS or 0
end
-- the same number the game shows: the basic attack as DPS without recharge, other skills as damage per hit
local function shown(o, group)
  if o.Minion then return dps(o), "DPS" end
  if tostring(group.source):match("Default Attack") and o.FiringRate then return o.AverageDamage * o.FiringRate, "DPS" end
  if (o.AverageDamage or 0) > 0 then return o.AverageDamage, "DMG" end
  return dps(o), "DPS"
end
local function pct(a, b) if a == 0 then return 0 end return (b - a) / a * 100 end

local counts = {}
function SetCounts(args)
  counts = {}
  for name, n in args:gmatch("([^\n=]+)=(%d+)") do counts[name] = tonumber(n) end
  return "ok"
end

-- Which act the game's log shows: "0".."5" for acts 1-6 (the highest act in the text, since the penalty follows how far the character has come,
-- not where they stand right now), "6" for Endgame (a map area in the text), "" if the log says nothing.
function ActFromLog(text)
  -- read in order: a map means Endgame, but campaign areas after it mean the character is back in the campaign
  -- (the log also holds old runs, and an old map must not make a character in act 4 look like Endgame)
  local best, mapSeen
  for line in text:gmatch("[^\n]+") do
    if line:find('Generating level %d+ area "Map%u') then
      best = 6; mapSeen = true
    else
      local act = line:match('Generating level %d+ area "G(%d)_')
      local n = act and tonumber(act)
      if n and n >= 1 and n <= 6 then
        if mapSeen then best = n - 1; mapSeen = false else best = math.max(best or 0, n - 1) end
      end
    end
  end
  return best and tostring(best) or ""
end

-- How many skeletons fit in free Spirit. Arg: line 1 = free Spirit, then "name=cost" per type.
-- The guide's rule: Skeletal Sniper first, as many as fit, then Skeletal Warrior, then the rest in the order they came.
-- Answer: one line "FIT<tab>name<tab>count" per type.
function SkeletonFit(args)
  local free = tonumber(args:match("^%s*(-?%d+)")) or 0
  local list = {}
  for name, cost in args:gmatch("\n([^\n=]+)=(%-?%d+)") do list[#list + 1] = { name = name, cost = tonumber(cost) } end
  local rank = { ["Skeletal Sniper"] = 1, ["Skeletal Warrior"] = 2 }
  local order = {}
  for i, s in ipairs(list) do order[i] = { s = s, i = i } end
  table.sort(order, function(a, b)
    local ra, rb = rank[a.s.name] or 3, rank[b.s.name] or 3
    if ra ~= rb then return ra < rb end
    return a.i < b.i
  end)
  local left, out = math.max(free, 0), {}
  for _, o in ipairs(order) do
    local n = o.s.cost > 0 and math.floor(left / o.s.cost) or 0
    left = left - n * math.max(o.s.cost, 0)
    out[o.s.name] = n
  end
  local rows = {}
  for _, s in ipairs(list) do rows[#rows + 1] = row("FIT", s.name, out[s.name]) end
  return table.concat(rows, "\n")
end

-- minions with and without Pain Offering, what they cost in Spirit, and the skeleton type you have not added
local costCache = {}
function Minions()
  local tab = build.skillsTab
  local original = build.mainSocketGroup
  local function refresh() recalc() end
  local function label(i, group) return StripEscapes(tostring(group.displayLabel or ("Skill " .. i))) end
  local SKELETONS = { ["Skeletal Sniper"] = true, ["Skeletal Warrior"] = true }

  local added
  local have, template = {}, nil
  for i, group in ipairs(tab.socketGroupList) do
    local name = label(i, group)
    if group.enabled and SKELETONS[name] then have[name] = true; template = group end
  end
  if template then
    local other = not have["Skeletal Warrior"] and "Skeletal Warrior" or (not have["Skeletal Sniper"] and "Skeletal Sniper") or nil
    if other then
      local id
      for key, d in pairs(build.data.gems) do if d.name == other then id = key; break end end
      if id then
        added = { enabled = true, label = "", gemList = {} }
        for i, gem in ipairs(template.gemList) do
          added.gemList[i] = { nameSpec = "", gemId = i == 1 and id or gem.gemId, skillId = i ~= 1 and gem.skillId or nil,
            level = gem.level, quality = 0, enabled = true, enableGlobal1 = true, enableGlobal2 = true, count = 1 }
        end
        table.insert(tab.socketGroupList, added)
        tab:ProcessSocketGroup(added)
      end
    end
  end
  refresh()

  local list = {}
  local function measure(field)
    for i, group in ipairs(tab.socketGroupList) do
      if group.enabled then
        build.mainSocketGroup = i; recalc()
        local o = build.calcsTab.mainOutput
        if o.Minion then
          local r = list[group] or { name = (group == added and added.gemList[1].gemData.name) or label(i, group) }
          r[field] = math.floor((o.Minion.CombinedDPS or 0) + 0.001)
          r.hit = r.hit or math.floor((o.Minion.AverageDamage or 0) + 0.001)
          list[group] = r
        end
      end
    end
  end
  -- the made-up group must not take Spirit when the others are measured
  measure("with")
  local offering
  for i, group in ipairs(tab.socketGroupList) do
    if group.enabled and label(i, group) == "Pain Offering" then offering = group end
  end
  if offering then offering.enabled = false; refresh(); measure("without"); offering.enabled = true end
  refresh()

  -- kostnaden per minion = skillnaden i reserverad Spirit
  local function reserved() build.mainSocketGroup = original; recalc(); return build.calcsTab.mainOutput.SpiritReserved or 0 end
  local parts = {}
  for _, group in ipairs(tab.socketGroupList) do
    for _, gem in ipairs(group.gemList) do parts[#parts + 1] = tostring(gem.nameSpec) .. tostring(gem.level) .. tostring(gem.enabled) end
    parts[#parts + 1] = tostring(group.enabled)
  end
  local signature = table.concat(parts, ",")
  for group, r in pairs(list) do
    local key = signature .. "|" .. r.name
    if not costCache[key] then
      local all = reserved()
      group.enabled = false; refresh()
      costCache[key] = math.floor(all - reserved() + 0.5)
      group.enabled = true; refresh()
    end
    r.cost = costCache[key]
  end
  if added then added.enabled = false; refresh() end
  local spirit = build.calcsTab.mainOutput.Spirit or 0
  local used = reserved()
  for group, r in pairs(list) do if group ~= added and SKELETONS[r.name] then used = used - r.cost end end

  -- PoB reserves no Spirit for the added group: take the cost from the gem table,
  -- with the same surcharge from supports as the type you already have
  if added and list[added] then
    local function flat(gem) local lv = gem and gem.gemData and gem.gemData.grantedEffect.levels[gem.level]; return lv and lv.spiritReservationFlat end
    local own = flat(template.gemList[1])
    local scale = (own and list[template] and list[template].cost > 0) and list[template].cost / own or 1
    list[added].cost = math.floor((flat(added.gemList[1]) or 0) * scale + 0.5)
  end
  local out = { row("SPIRIT", math.floor(spirit), math.floor(used + 0.5)) }
  -- Pain Offering impales a skeleton, and one more with Danse Macabre
  if offering then
    local takes = 1
    for _, gem in ipairs(offering.gemList) do
      if gem.enabled and tostring(gem.nameSpec or (gem.gemData and gem.gemData.name)):match("Danse Macabre") then takes = 2 end
    end
    out[#out + 1] = row("OFFER", takes)
  end
  for i, group in ipairs(tab.socketGroupList) do
    local r = list[group]
    if r then out[#out + 1] = row("MIN", r.name, r.with or 0, r.without or r.with or 0, r.hit or 0, r.cost or 0, SKELETONS[r.name] and 1 or 0, group == added and 0 or 1) end
  end
  if added then
    for i, group in ipairs(tab.socketGroupList) do if group == added then table.remove(tab.socketGroupList, i); break end end
  end
  build.mainSocketGroup = original
  refresh()
  return table.concat(out, "\n")
end

local function compareSlot(item, slot)
  -- PoB lacks sceptre in its weapon table and therefore counts it as a two-handed weapon, which removes the shield
  local types = build.data.weaponTypeInfo
  local patched = item.type == "Sceptre" and not types.Sceptre
  if patched then types.Sceptre = { oneHand = true } end
  local tab = build.itemsTab
  local worn = tab.items[tab.slots[slot].selItemId]
  local out, skills, total, n = {}, {}, 0, 0
  local mtotal, mn = 0, 0
  local mbefore, mafter = 0, 0
  local base, with
  local original = build.mainSocketGroup
  for i, group in ipairs(build.skillsTab.socketGroupList) do
    local label = StripEscapes(tostring(group.displayLabel or ("Skill " .. i)))
    if group.enabled and label ~= "Thorns" and label ~= "Raise Shield" and label ~= "<No active skills>" then
      build.mainSocketGroup = i; recalc()
      local calc, b = build.calcsTab:GetMiscCalculator()
      local w = calc({ repSlotName = slot, repItem = item })
      base, with = base or b, with or w
      local a, c = dps(b), dps(w)
      if a > 0 or c > 0 then
        local p = pct(a, c)
        total, n = total + p, n + 1
        if b.Minion then
          mtotal, mn = mtotal + p, mn + 1
          mbefore, mafter = mbefore + a * (counts[label] or 1), mafter + c * (counts[label] or 1)
        end
        local sa, unit = shown(b, group)
        local sc = shown(w, group)
        skills[#skills + 1] = row("DPS", label .. " (" .. unit .. ")", math.floor(sa + 0.001), math.floor(sc + 0.001), round(p))
      end
    end
  end
  build.mainSocketGroup = original; recalc()
  if not base then
    local calc, b = build.calcsTab:GetMiscCalculator()
    base, with = b, calc({ repSlotName = slot, repItem = item })
  end

  local dmg = n > 0 and total / n or 0
  -- minions: the change in your total DPS, so that the one that does the most weighs the most
  if mn >= 1 and mn * 2 >= n and mbefore > 0 then dmg = pct(mbefore, mafter) end
  local ehp = pct(base.TotalEHP or 0, with.TotalEHP or 0)
  local verdict
  if dmg > -1 and ehp > -1 and (dmg >= 1 or ehp >= 1) then verdict = "take"
  elseif dmg < 1 and ehp < 1 and (dmg <= -1 or ehp <= -1) then verdict = "keep"
  elseif math.abs(dmg) < 1 and math.abs(ehp) < 1 then verdict = "same"
  else verdict = "mixed" end

  -- movement speed counts: at least 5 % more or less changes the verdict
  local move = ((with.EffectiveMovementSpeedMod or 1) - (base.EffectiveMovementSpeedMod or 1)) * 100
  if move >= 5 then
    if verdict == "keep" then verdict = "mixed" elseif verdict == "same" then verdict = "take" end
  elseif move <= -5 then
    if verdict == "take" then verdict = "mixed" elseif verdict == "same" then verdict = "keep" end
  end

  -- more Spirit gives more minions, which the damage percentage does not show
  local spirit = round((with.Spirit or 0) - (base.Spirit or 0))
  if spirit >= 20 and (verdict == "keep" or verdict == "same") then verdict = "mixed" end
  if spirit <= -20 and verdict == "take" then verdict = "mixed" end

  out[#out + 1] = row("SLOT", slot, worn and worn.name or "empty slot")
  if spirit >= 20 then out[#out + 1] = row("TAG", "good", "+" .. spirit .. " Spirit. The damage figure counts the minions you have now, not more.") end
  -- if you lose attributes, skills and other gear can stop working, then the old one should be kept
  for _, a in ipairs({ { "str", "Str", "Strength" }, { "dex", "Dex", "Dexterity" }, { "int", "Int", "Intelligence" } }) do
    local had, has = math.floor(base[a[2]] or 0), math.floor(with[a[2]] or 0)
    if has < had then
      local broken, seen = {}, {}
      local function check(name, need)
        need = need or 0
        if need > has and need <= had and not seen[name] then seen[name] = true; broken[#broken + 1] = name .. " (" .. need .. ")" end
      end
      for _, group in ipairs(build.skillsTab.socketGroupList) do
        if group.enabled then for _, gem in ipairs(group.gemList) do check(gem.nameSpec, gem["req" .. a[2]]) end end
      end
      for other, s in pairs(tab.slots) do
        local it = tab.items[s.selItemId]
        if it and other ~= slot and it.requirements then check(it.title or it.name, it.requirements[a[1] .. "Mod"] or it.requirements[a[1]]) end
      end
      if #broken > 0 then
        verdict = "keep"
        out[#out + 1] = row("WARN", "Equipping it loses " .. a[3] .. " (" .. had .. " to " .. has .. "). This will stop working: " .. table.concat(broken, ", ") .. ".")
      end
    end
  end
  if not (worn and worn.name == item.name) then
    local calc = build.calcsTab:GetMiscCalculator()
    local bare = calc({ repSlotName = slot })
    local req = item.requirements or {}
    for _, a in ipairs({ { "str", "Str", "Strength" }, { "dex", "Dex", "Dexterity" }, { "int", "Int", "Intelligence" } }) do
      local need, have = req[a[1] .. "Mod"] or req[a[1]] or 0, math.floor(bare[a[2]] or 0)
      if need > have then out[#out + 1] = row("WARN", "Cannot equip it: requires " .. need .. " " .. a[3] .. ", you have " .. have .. ".") end
    end
  end
  -- a resistance that falls far below the cap is a real cost, even when survivability barely moves
  for _, k in ipairs({ { "FireResist", "Fire" }, { "ColdResist", "Cold" }, { "LightningResist", "Lightning" } }) do
    local had, has = math.floor((base[k[1]] or 0) + 0.5), math.floor((with[k[1]] or 0) + 0.5)
    if has <= had - 10 and has < 75 then
      if verdict == "take" or verdict == "same" then verdict = "mixed" end
      out[#out + 1] = row("WARN", k[2] .. " resistance falls from " .. had .. " % to " .. has .. " %.")
    end
  end
  out[#out + 1] = row("VERDICT", verdict, round(dmg), round(ehp), round(move))
  local newMin, oldMin = minionLevels(item), minionLevels(worn)
  if newMin > oldMin then out[#out + 1] = row("TAG", "good", "+" .. newMin .. " minion skills." .. (mn >= 2 and "" or " Keep it for the switch to minions, even if it does not help now."))
  elseif oldMin > newMin then out[#out + 1] = row("TAG", "bad", "You lose " .. (oldMin - newMin) .. " level(s) of minion skills. Keep the old item.") end
  local weak
  for _, k in ipairs({ { "FireResist", "Fire" }, { "ColdResist", "Cold" }, { "LightningResist", "Lightning" } }) do
    if not weak or (base[k[1]] or 0) < (base[weak[1]] or 0) then weak = k end
  end
  local before, after = base[weak[1]] or 0, with[weak[1]] or 0
  if after ~= before then
    out[#out + 1] = row("TAG", after > before and "good" or "bad", (after > before and "Raises" or "Lowers") .. " your weakest resistance: " .. weak[2] .. " " .. before .. " % to " .. after .. " %.")
  end
  for _, s in ipairs(skills) do out[#out + 1] = s end
  local ea, ec = evadePct(base.Evasion or 0), evadePct(with.Evasion or 0)
  if ea ~= ec then out[#out + 1] = row("STAT", "Avoid hit (chance)", ea, ec, ec - ea) end
  local aa, ac = armourPct(base.Armour or 0), armourPct(with.Armour or 0)
  if aa ~= ac then out[#out + 1] = row("STAT", "Armour damage reduction", aa, ac, ac - aa) end
  for _, d in ipairs(DEF) do
    local a, c = base[d[1]] or 0, with[d[1]] or 0
    if round(a) ~= round(c) then out[#out + 1] = row("STAT", d[2], round(a), round(c), round(c - a)) end
  end
  local ma, mc = (base.EffectiveMovementSpeedMod or 1) * 100, (with.EffectiveMovementSpeedMod or 1) * 100
  if round(ma) ~= round(mc) then out[#out + 1] = row("STAT", "Movement speed %", round(ma - 100), round(mc - 100), round(mc - ma)) end
  if (with.Spirit or 0) < (base.Spirit or 0) then out[#out + 1] = row("WARN", "You lose Spirit, which decides how many minions you get.") end
  local changed = false
  for _, line in ipairs(out) do
    if line:match("^STAT\t") or line:match("^TAG\t") or line:match("^WARN\t") then changed = true end
    local a, c, p = line:match("^DPS\t[^\t]*\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
    if a and (a ~= c or tonumber(p) ~= 0) then changed = true end
  end
  if patched then types.Sceptre = nil end
  return table.concat(out, "\n"), (worn ~= nil and worn.name == item.name and not changed)
end

-- the guide's build file as a table, or nil if the path is missing or the file cannot be read
local function readGuide(path)
  if not path or path == "" then return nil end
  local f = io.open(path, "rb")
  if not f then return nil end
  local text = f:read("*a"); f:close()
  local ok, data = pcall(require("dkjson").decode, (text:gsub("^\239\187\191", "")))
  if not ok or type(data) ~= "table" or not data.skills then return nil end
  return data
end

local function gemNamer()
  local names = {}
  for id, d in pairs(build.data.gems) do names[tostring(d.gameId or id):match("[^/]+$")] = d.name end
  return function(id) local key = tostring(id):match("[^/]+$"); return names[key] end
end

-- the guide's passives in order: { { id, step } ... }, the step from "Allocation Step #N"
local function guideSteps(data)
  local list = {}
  for _, p in ipairs(data.passives or {}) do
    local n = tonumber(tostring(p.additional_text or ""):match("Allocation Step #(%d+)"))
    if n and p.id then list[#list + 1] = { id = p.id, step = n } end
  end
  table.sort(list, function(a, b) return a.step < b.step end)
  return list
end

-- the ascendancy nodes from the guide in order: { { name, step } ... } (only notables, with names from PoB's tree)
local function guideAscendancy(data)
  local byId = {}
  for _, node in pairs(build.spec.nodes) do if node.iname then byId[node.iname] = node end end
  local out = {}
  for _, s in ipairs(guideSteps(data)) do
    if s.id:find("^Ascendancy") and s.id:find("Notable") then
      local node = byId[s.id]
      if node and node.dn then out[#out + 1] = { name = node.dn, step = s.step } end
    end
  end
  return out
end

-- the interval that covers the level, otherwise the earliest. Also gives the earliest interval's start.
local function guideInterval(data, level)
  local low
  for _, s in ipairs(data.skills) do
    local a = (s.level_interval or {})[1] or 1
    low = low and math.min(low, a) or a
  end
  return math.max(level, low or 1), low
end

-- skills and supports from a build file, for a level
local function guideSkills(data, level)
  local name = gemNamer()
  local level, low = guideInterval(data, level)
  local out, seen = {}, {}
  local function take(test)
    for _, s in ipairs(data.skills) do
      local iv = s.level_interval or { 1, 100 }
      local n = name(s.id)
      if n and not seen[n] and test(iv) then
        seen[n] = true
        local supports = {}
        for _, sup in ipairs(s.support_skills or {}) do supports[#supports + 1] = name(sup.id) end
        out[#out + 1] = { n, supports }
      end
    end
  end
  take(function(iv) return level >= iv[1] and level <= iv[2] end)
  if #out == 0 then take(function(iv) return iv[1] == low end) end
  return out
end

-- upcoming changes: what the guide adds in the next level interval, as text lines "<skill>: <support> (from level N)"
local function guideUpcoming(data, level)
  local name = gemNamer()
  local level = guideInterval(data, level)
  local nextStart
  for _, s in ipairs(data.skills) do
    local a = (s.level_interval or {})[1] or 1
    if a > level and (not nextStart or a < nextStart) then nextStart = a end
  end
  if not nextStart then return {} end
  local now = {}
  for _, s in ipairs(data.skills) do
    local iv = s.level_interval or { 1, 100 }
    local n = name(s.id)
    if n and level >= iv[1] and level <= iv[2] then
      now[n] = now[n] or {}
      for _, sup in ipairs(s.support_skills or {}) do now[n][name(sup.id) or ""] = true end
    end
  end
  local out, seen = {}, {}
  for _, s in ipairs(data.skills) do
    local iv = s.level_interval or { 1, 100 }
    local n = name(s.id)
    if n and iv[1] == nextStart and not seen[n] then
      seen[n] = true
      if not now[n] then out[#out + 1] = n .. " (from level " .. nextStart .. ")"
      else
        for _, sup in ipairs(s.support_skills or {}) do
          local sn = name(sup.id)
          if sn and not now[n][sn] then out[#out + 1] = n .. ": " .. sn .. " (from level " .. nextStart .. ")" end
        end
      end
    end
  end
  return out
end

-- the gem's level (Tier in PoB's gem data: 1-3), as a number. Empty string if the gem is missing or has no level.
local function supportTier(name)
  for _, d in pairs(build.data.gems) do
    if d.name == name and d.Tier then return tostring(d.Tier) end
  end
  return ""
end
function SupportTier(name) return supportTier(name) end

-- the number without its level: "Feeding Frenzy II" and "Feeding Frenzy I" are the same support
local function supportBase(n) return (tostring(n):gsub(" I+V?$", "")) end
-- the guide's supports that a group lacks. names = the group's gems
local function missingSupports(names, support)
  local have, missing = {}, {}
  for _, n in ipairs(names) do have[supportBase(n)] = true end
  for _, sup in ipairs(support) do if not have[supportBase(sup)] then missing[#missing + 1] = sup end end
  return missing
end
-- the area level the Djinn Barya needs for your third and fourth ascendancy (poe2wiki, Ascension trials). It is the key's level, not yours.
local ascensionLevel = { [3] = 60, [4] = 75 }
local function gemName(gem) return (gem.grantedEffect and gem.grantedEffect.name) or (gem.gemData and gem.gemData.name) or gem.nameSpec end

-- arg: line 1 = step, line 2 = 1 if King in the Mists is defeated, line 3 = the guide's build file, line 4 = level (otherwise the character's)
function Advise(args)
  local step, king, path, lvl = args:match("([^\n]*)\n([^\n]*)\n?([^\n]*)\n?([^\n]*)")
  local level = tonumber(lvl) or build.characterLevel
  local data = readGuide(path)
  local plan = { skills = data and guideSkills(data, level) or {}, asc = data and guideAscendancy(data) or {}, next = data and guideUpcoming(data, level) or {} }
  local out = {}
  local function add(status, cat, text) out[#out + 1] = row("ADVICE", status, cat, text) end
  if not data then add("none", "Guide", "No guide chosen") end

  local groups = {}
  for _, g in ipairs(build.skillsTab.socketGroupList) do
    local names = {}
    for _, gem in ipairs(g.gemList or {}) do
      names[#names + 1] = gemName(gem)
    end
    if #names > 0 and g.enabled then groups[#groups + 1] = { names = names, source = tostring(g.source) } end
  end
  local function find(name)
    for _, g in ipairs(groups) do
      for _, n in ipairs(g.names) do
        if n == name or (name == "Companion" and n:find("^Companion")) then return g end
      end
    end
  end
  local nodes = {}
  for _, node in pairs(build.spec.allocNodes) do if node.dn then nodes[node.dn] = true end end

  local wanted = { ["Crossbow Shot"] = true, ["Thorns"] = true, ["Raise Shield"] = true, ["Wild Protector"] = true, ["Wolf Pack"] = true, ["Tame Beast"] = true, ["Freezing Mark"] = true }
  for _, s in ipairs(plan.skills) do
    local name, support, note = s[1], s[2], s[3]
    wanted[name] = true
    local g = find(name)
    local label = name == "Companion" and "Companion" or name
    if type(support) == "table" then
      local missing = missingSupports(g and g.names or {}, support)
      if not g then add("todo", "Skills", "Missing " .. label .. (#support > 0 and " (supports: " .. table.concat(support, ", ") .. ")" or ""))
      elseif #missing > 0 then
        local parts = {}
        for _, sup in ipairs(missing) do
          local tier = supportTier(sup)
          parts[#parts + 1] = sup .. (tier ~= "" and " (level " .. tier .. ")" or "")
        end
        local extra, listed = {}, {}
        for _, sup in ipairs(support) do listed[supportBase(sup)] = true end
        for i = 2, #g.names do if not listed[supportBase(g.names[i])] then extra[#extra + 1] = g.names[i] end end
        add("todo", "Skills", label .. ": add " .. table.concat(parts, ", ") .. (#extra > 0 and (#g.names - 1 + #missing > #support)
          and (" in place of " .. table.concat(extra, ", ") .. ", which the guide does not use")
          or (" (the guide has " .. #support .. " supports, you have " .. (#g.names - 1) .. ")")))
      else add("ok", "Skills", label) end
    else
    if not g then
      if not (name == "War Banner" and king ~= "1") then add("todo", "Skills", "Missing " .. label .. (note and " (" .. note .. ")" or "")) end
    else
      local has = not support
      for _, n in ipairs(g.names) do if support and n:find(support, 1, true) == 1 then has = true end end
      if has then add("ok", "Skills", label .. (support and " with " .. support or ""))
      else add("todo", "Skills", label .. ": add the support " .. support) end
    end
    end
  end
  for _, g in ipairs(groups) do
    local n = g.names[1]
    if data and not wanted[n] and not n:find("^Companion") and g.source ~= "Default Attack" and not tostring(g.source):match("^Item:") then add("warn", "Skills", n .. " is not in the guide for this step") end
  end

  for i, a in ipairs(plan.asc) do
    if nodes[a.name] then add("ok", "Ascendancy", a.name)
    else add("todo", "Ascendancy", "Ascendancy " .. i .. ": " .. a.name .. (ascensionLevel[i] and (". Needs a Djinn Barya with area level " .. ascensionLevel[i] .. " or higher.") or "")); break end
  end

  local tab = build.itemsTab
  local function worn(slot) return tab.slots[slot] and tab.items[tab.slots[slot].selItemId] end
  local function has(it, text)
    for _, list in ipairs({ it.implicitModLines or {}, it.explicitModLines or {} }) do
      for _, m in ipairs(list) do if m.line:find(text, 1, true) then return true end end
    end
    return false
  end
  local empty = {}
  for _, slot in ipairs({ "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Belt" }) do
    if not worn(slot) then empty[#empty + 1] = slot end
  end
  if #empty > 0 then add("todo", "Gear", "Empty slots: " .. table.concat(empty, ", ")) end
  local boots = worn("Boots")
  if boots then
    if has(boots, "Movement Speed") then add("ok", "Gear", "Movement speed on boots")
    else add("todo", "Gear", "Boots lack movement speed. Swap when a pair with movement speed does not cost you too much resistance.") end
  end
  if step ~= "Campaign Crossbow" and IsMinionBuild() == "YES" then
    for _, slot in ipairs({ "Weapon 1", "Helmet", "Amulet" }) do
      local it = worn(slot)
      if it and minionLevels(it) == 0 then add("todo", "Gear", slot .. ": lacks + minion skill levels") end
    end
  end

  local o = build.calcsTab.mainOutput
  local low = {}
  for _, r in ipairs({ { "FireResist", "Fire" }, { "ColdResist", "Cold" }, { "LightningResist", "Lightning" } }) do
    if (o[r[1]] or 0) < 75 then low[#low + 1] = { r[2], o[r[1]] or 0 } end
  end
  table.sort(low, function(a, b) return a[2] < b[2] end)
  if #low == 0 then add("ok", "Defence", "All elemental resistances are 75 %")
  else
    for _, r in ipairs(low) do add(r[2] < 30 and "warn" or "todo", "Defence", r[1] .. " res " .. r[2] .. " %, " .. (75 - r[2]) .. " to go to 75 %") end
  end

  for _, t in ipairs(plan.next) do add("next", "Next up", t) end
  return table.concat(out, "\n")
end

-- Answer "YES" if the character has any active skill that gives minions (companion, skeletons, wolves...), otherwise "NO".
-- Only reads the gems' data, so no recalculation is needed.
-- effective hit pool: how much damage the character can take in all
function Ehp() return round(build.calcsTab.mainOutput.TotalEHP or 0) end

function IsMinionBuild()
  for _, group in ipairs(build.skillsTab.socketGroupList) do
    if group.enabled then
      for _, gem in ipairs(group.gemList or {}) do
        local effect = gem.grantedEffect
        if gem.enabled ~= false and (gem.skillMinion or (effect and effect.minionList and #effect.minionList > 0)) then return "YES" end
      end
    end
  end
  return "NO"
end

-- ---------------- what to know before you act ----------------
-- Your total DPS, the same number as "Total DPS" in the window: every minion times how many you have,
-- minus the skeletons Pain Offering takes. Without minions: the same number as the attack view.
local function teamTotal(extra)
  if IsMinionBuild() ~= "YES" then return tonumber(Attack():match("^ATTACK\t[^\t]*\t(%d+)")) or 0 end
  local original, list = build.mainSocketGroup, build.skillsTab.socketGroupList
  local function label(group) return StripEscapes(tostring(group.displayLabel)) end
  local function measure()
    local sum, bones, n = 0, 0, 0
    for i, group in ipairs(list) do
      if group.enabled then
        build.mainSocketGroup = i; recalc()
        local m = build.calcsTab.mainOutput.Minion
        if m then
          local count = math.max(0, (counts[label(group)] or 1) + (extra and extra[group] or 0))
          local dps = math.floor((m.CombinedDPS or 0) + 0.001) * count
          sum = sum + dps
          if label(group) == "Skeletal Sniper" or label(group) == "Skeletal Warrior" then bones = bones + dps; n = n + count end
        end
      end
    end
    return sum, bones, n
  end
  local offering, takes = nil, 0
  for _, group in ipairs(list) do
    if group.enabled and label(group) == "Pain Offering" then
      offering, takes = group, 1
      for _, gem in ipairs(group.gemList) do if gem.enabled and tostring(gem.nameSpec):match("Danse Macabre") then takes = 2 end end
    end
  end
  local sum, bones, n = measure()
  if offering and n >= takes then sum = sum - takes * bones / n
  elseif offering then offering.enabled = false; sum = measure(); offering.enabled = true end
  build.mainSocketGroup = original; recalc()
  return math.floor(sum + 0.5)
end

-- Steps in the guide you have jumped over: the first gap that has a taken step after it.
-- arg: line 1 = the guide's file, line 2 = "quick" to skip the DPS
-- Answer: MISSED, first step, last step, how many, total DPS now, total DPS with them. Empty if there is no gap.
function MissedSteps(args)
  local path, quick = args:match("([^\n]*)\n?([^\n]*)")
  local data_ = readGuide(path)
  if not data_ then return "" end
  local byId = {}
  for _, node in pairs(build.spec.nodes) do if node.iname then byId[node.iname] = node end end
  local gap, found = {}, nil
  for _, s in ipairs(guideSteps(data_)) do
    local node = byId[s.id]
    if node and not node.ascendancyName then
      if not node.alloc then gap[#gap + 1] = { node = node, step = s.step }
      elseif #gap > 0 then found = gap; break end
    end
  end
  if not found then return "" end
  if quick == "quick" then return row("MISSED", found[1].step, found[#found].step, #found) end
  local from = teamTotal()
  local spec = build.spec
  local state = spec:CreateUndoState()
  local ok, to = pcall(function()
    for _, g in ipairs(found) do if not g.node.alloc then spec:AllocNode(g.node) end end
    return teamTotal()
  end)
  spec:RestoreUndoState(state); recalc()
  if not ok then error(to, 0) end
  return row("MISSED", found[1].step, found[#found].step, #found, from, to)
end

-- What the guide's missing supports would do to your total DPS if you put them in now.
-- With no free socket, the supports the guide does not use go out. arg: line 1 = the guide's file, line 2 = level,
-- line 3 = only the guide's skill number N (it takes a second each), "END" when there are no more
-- Lines: CHECK, skill, in, out, total DPS now, total DPS after
function AdviceCheck(args)
  local path, lvl, only = args:match("([^\n]*)\n?([^\n]*)\n?([^\n]*)")
  only = tonumber(only)
  local data_ = readGuide(path)
  if not data_ then return only and "END" or "" end
  local out, from = {}, nil
  local input = build.configTab.input
  local skills = guideSkills(data_, tonumber(lvl) or build.characterLevel)
  if only then
    if not skills[only] then return "END" end
    skills = { skills[only] }
  end
  for _, s in ipairs(skills) do
    local name, support = s[1], s[2]
    local group
    for _, g in ipairs(build.skillsTab.socketGroupList) do
      local first = g.enabled and g.gemList[1] and tostring(gemName(g.gemList[1])) or ""
      if first == name or (name == "Companion" and first:find("^Companion")) then group = g; break end
    end
    if group then
      local old, names = group.gemList, {}
      for i = 2, #old do names[#names + 1] = gemName(old[i]) end
      local missing = missingSupports(names, support)
      if #missing > 0 then
        local inGuide = {}
        for _, sup in ipairs(support) do inGuide[supportBase(sup)] = true end
        local room = math.max(#support, #old - 1) - #missing
        local new, removed, known = { old[1] }, {}, true
        for i = 2, #old do if inGuide[supportBase(gemName(old[i]))] then new[#new + 1] = old[i]; room = room - 1 end end
        for i = 2, #old do
          if not inGuide[supportBase(gemName(old[i]))] then
            if room > 0 then new[#new + 1] = old[i]; room = room - 1 else removed[#removed + 1] = gemName(old[i]) end
          end
        end
        local rage = false
        for _, sup in ipairs(missing) do
          local id, gem
          for key, d in pairs(build.data.gems) do if d.name == sup then id, gem = key, d; break end end
          if not id then known = false; break end
          if sup:find("^Rage") then rage = true end
          new[#new + 1] = { nameSpec = sup, gemId = id, skillId = gem.grantedEffectId, level = 1, quality = 0, enabled = true, enableGlobal1 = true, enableGlobal2 = true, count = 1 }
        end
        if known then
          from = from or teamTotal()
          -- PoB only counts the damage from Rage if it is told how much the minions have: assume full, so the advice is not judged too hard
          local oldRage = input.multiplierMinionRage
          local ok, to = pcall(function()
            if rage then input.multiplierMinionRage = 100; build.configTab:BuildModList() end
            group.gemList = new; build.skillsTab:ProcessSocketGroup(group)
            return teamTotal({ [group] = gemLimit(new) - gemLimit(old) })
          end)
          group.gemList = old; build.skillsTab:ProcessSocketGroup(group)
          if rage then input.multiplierMinionRage = oldRage; build.configTab:BuildModList() end
          recalc()
          if not ok then error(to, 0) end
          out[#out + 1] = row("CHECK", name, table.concat(missing, ", "), table.concat(removed, ", "), from, to)
        end
      end
    end
  end
  return table.concat(out, "\n")
end

-- What changes soon, told six levels ahead.
-- arg: line 1 = the guide's file now, line 2 = the guide's next file, line 3 = the level it starts at, line 4 = your level
-- Lines: STAGE, level / SPIRIT, how much you lose, your item, the guide's next item / ASC, number, name, area level, floors
function ComingUp(args)
  local path, nextPath, start, lvl = args:match("([^\n]*)\n([^\n]*)\n([^\n]*)\n?([^\n]*)")
  local level, start = tonumber(lvl) or build.characterLevel, tonumber(start)
  local out = {}
  local now, after = readGuide(path), readGuide(nextPath)
  if now and after and start and level < start and start - level <= 6 then
    out[#out + 1] = row("STAGE", start)
    local tab = build.itemsTab
    for id, slot in pairs({ BodyArmour1 = "Body Armour", Helm1 = "Helmet", Amulet1 = "Amulet" }) do
      local it = tab.items[tab.slots[slot].selItemId]
      local function guideItem(data)
        for _, s in ipairs(data.inventory_slots or {}) do if s.inventory_id == id then return s end end
      end
      local a, b = guideItem(now), guideItem(after)
      local worn = it and (it.title or it.name)
      if a and b and worn and a.unique_name == worn and b.unique_name ~= worn then
        local calc, base = build.calcsTab:GetMiscCalculator()
        local lost = math.floor((base.Spirit or 0) - (calc({ repSlotName = slot }).Spirit or 0) + 0.5)
        local new = b.unique_name or tostring(b.additional_text or ""):gsub("<[^>]*>", ""):gsub("[{}]", ""):match("^[^\r\n(]*"):gsub("%s+$", "")
        if lost > 0 then out[#out + 1] = row("SPIRIT", lost, worn, new) end
      end
    end
  end
  local taken = {}
  for _, node in pairs(build.spec.allocNodes) do if node.dn then taken[node.dn] = true end end
  local need = ascensionLevel
  for i, a in ipairs(now and guideAscendancy(now) or {}) do
    if not taken[a.name] then
      if need[i] and level >= need[i] - 6 then out[#out + 1] = row("ASC", i, a.name, need[i], i) end
      break
    end
  end
  return table.concat(out, "\n")
end

-- ---------------- next passives ----------------
-- PoB's own node calculation (Power Report) runs in slices, one slice per PowerStep, so the window does not freeze.
-- The measure is damage (Combined DPS, player and minions) for the main skill of the loaded character.
-- Everything belongs to the build object: a new Load gives a new build and thus a new, empty calculation.
local function powerStat()
  -- skills marked "Include in Full DPS" in PoB count; otherwise the main skill (and minions)
  local want = ((build.calcsTab.mainOutput.FullDPS or 0) > 0 and not build.calcsTab.mainOutput.Minion) and "FullDPS" or "CombinedDPS"
  for _, e in ipairs(data.powerStatList) do if e.stat == want then return e end end
end

-- Runs one slice. Answer: "1" = still running, "0" = done.
function PowerStep()
  local calcs = build.calcsTab
  if not build.gvPower then
    build.gvPower = { done = false }
    calcs.powerStat = powerStat()
    calcs.nodePowerMaxDepth = 5
    calcs.powerBuildFlag = true
  end
  if build.gvPower.done then return "0" end
  calcs:BuildPower()
  if not calcs.powerBuilder and not calcs.powerBuildFlag then build.gvPower.done = true; return "0" end
  return "1"
end

-- Runs slices until the calculation is done or the maximum is reached. Answer as PowerStep.
function PowerAll(maxSteps)
  for _ = 1, tonumber(maxSteps) or 200 do
    if PowerStep() == "0" then return "0" end
  end
  return "1"
end

-- Arg: the guide's build file (may be empty). Answer: lines "PASSIVE<tab>source<tab>node<tab>points<tab>info".
-- Source: guide (the lowest steps in the guide you have not taken), calc (most damage per point according to PoB), or both.
-- While the calculation runs, first comes a line "PASSIVE<tab>wait" and then only the guide lines.
function NextPassives(path)
  local data_ = readGuide(path)
  local byId = {}
  for _, node in pairs(build.spec.nodes) do if node.iname then byId[node.iname] = node end end
  local function points(node)
    local d = node.pathDist
    return (d and d < 1000) and tostring(d) or "?"
  end
  local ready = build.gvPower and build.gvPower.done
  local function dmg(node)
    local v = ready and node.power and node.power.singleStat or 0
    return v > 0 and v or nil
  end

  local picks, order = {}, {}
  local function pick(node, source, info)
    local key = node.id
    if not picks[key] then picks[key] = { node = node, sources = {}, info = {} }; order[#order + 1] = key end
    picks[key].sources[source] = true
    if info then picks[key].info[#picks[key].info + 1] = info end
  end

  if data_ then
    local n = 0
    for _, s in ipairs(guideSteps(data_)) do
      local node = byId[s.id]
      if node and not node.alloc and not node.ascendancyName and node.dn then
        pick(node, "guide", "guide step #" .. s.step)
        n = n + 1
        if n == 3 then break end
      end
    end
  end

  if ready then
    local list = {}
    for _, node in pairs(build.spec.nodes) do
      local t = node.type
      local dist = node.power and node.power.distance
      if not node.alloc and not node.ascendancyName and (t == "Normal" or t == "Notable" or t == "Keystone")
        and dmg(node) and dist and dist >= 1 and dist <= 5 and node.dn then
        list[#list + 1] = { node = node, score = node.power.singleStat / dist }
      end
    end
    table.sort(list, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.node.id < b.node.id end)
    for i = 1, math.min(3, #list) do
      pick(list[i].node, "calc", string.format("+%d DPS", math.floor(list[i].node.power.singleStat + 0.5)))
    end
  end

  local out = {}
  if not ready then out[1] = row("PASSIVE", "wait") end
  for _, key in ipairs(order) do
    local p = picks[key]
    local source = (p.sources.guide and p.sources.calc) and "both" or (p.sources.guide and "guide" or "calc")
    local info = table.concat(p.info, ", ")
    local extra = dmg(p.node)
    if extra and not info:find("DPS", 1, true) then info = info .. ", +" .. math.floor(extra + 0.5) .. " DPS" end
    out[#out + 1] = row("PASSIVE", source, p.node.dn, points(p.node), info)
  end
  return table.concat(out, "\n")
end

-- Which skills count in Full DPS. "SkillList" lists the real skills (SKILLGROUP<tab>label<tab>1 if counted). "SetFullDps" takes one
-- skill label per line and counts exactly those, in memory only (the build file is never changed). "*" goes back to PoB's own marks.
local fullPick
local function realSkill(group, label)
  return group.enabled and label ~= "Thorns" and label ~= "Raise Shield" and label ~= "<No active skills>" and label ~= ""
end
function SkillList()
  local out = {}
  for i, group in ipairs(build.skillsTab.socketGroupList) do
    local label = StripEscapes(tostring(group.displayLabel or ""))
    if realSkill(group, label) then out[#out + 1] = row("SKILLGROUP", label, group.includeInFullDPS and 1 or 0) end
  end
  return table.concat(out, "\n")
end
function SetFullDps(args)
  if args == "*" then fullPick = nil; return "ok" end
  fullPick = {}
  for line in (args .. "\n"):gmatch("([^\n]*)\n") do if line ~= "" and line ~= "-" then fullPick[line] = true end end
  for _, group in ipairs(build.skillsTab.socketGroupList) do
    group.includeInFullDPS = fullPick[StripEscapes(tostring(group.displayLabel or ""))] == true
  end
  recalc()
  return "ok"
end
-- DPS for attack builds. Lines: "ATTACK<tab>full<tab>total" + "SKILL<tab>name<tab>dps" per marked skill (skills marked
-- "Include in Full DPS" in PoB), or "ATTACK<tab>main<tab>dps<tab>skill name" when nothing is marked.
function Attack()
  local o = build.calcsTab.mainOutput
  local out = {}
  if (o.FullDPS or 0) > 0 and type(o.SkillDPS) == "table" then
    out[1] = row("ATTACK", "full", math.floor(o.FullDPS + 0.5))
    for _, s in ipairs(o.SkillDPS) do
      local count = s.count or 1
      local name = StripEscapes(tostring(s.name or "?")) .. (count ~= 1 and (" x" .. count) or "")
      local value = (s.dps or 0) * count
      if value > 0 then out[#out + 1] = row("SKILL", name, math.floor(value + 0.5)) end
    end
    return table.concat(out, "\n")
  end
  local main = build.calcsTab.mainEnv and build.calcsTab.mainEnv.player.mainSkill
  local name = main and main.activeEffect and main.activeEffect.grantedEffect and main.activeEffect.grantedEffect.name or "?"
  return row("ATTACK", "main", math.floor(dps(o) + 0.5), StripEscapes(tostring(name)))
end

-- what one skill does, in plain lines, from the last calculation
local function detail(s)
  local lines = {}
  local function add(...) lines[#lines + 1] = string.format(...) end
  local function has(v) return (v or 0) >= 1 end
  if has(s.AverageDamage) then
    local types = {}
    for _, t in ipairs({ "Physical", "Fire", "Cold", "Lightning", "Chaos" }) do
      local v = s[t .. "HitAverage"] or (s.MainHand and s.MainHand[t .. "HitAverage"]) or 0
      if has(v) then types[#types + 1] = string.format("%.0f %s", v, t:lower()) end
    end
    add("Hit: %.0f damage on average%s", s.AverageDamage, #types > 0 and (" (before crits: " .. table.concat(types, ", ") .. ")") or "")
    if (s.Speed or 0) > 0 then add("Uses per second: %.2f", s.Speed) end
    if (s.CritChance or 0) > 0 then add("Critical hit chance: %.1f %%", s.CritChance) end
    if s.HitChance and s.HitChance < 100 then add("Chance to hit: %.0f %%", s.HitChance) end
  end
  if has(s.TotalDPS) then add("From hits: %.0f damage per second", s.TotalDPS) end
  for _, a in ipairs({ "Poison", "Bleed", "Ignite" }) do
    local v = s["Total" .. a .. "DPS"] or s[a .. "DPS"]
    if has(v) then
      local time, chance = s[a .. "Duration"], s[a .. "Chance"]
      add("%s: %.0f damage per second%s%s", a, v, time and string.format(" for %.1f seconds", time) or "",
        (chance and chance < 100) and string.format(", %.0f %% chance per hit", chance) or "")
    end
  end
  if has(s.ManaCost) then add("Mana cost: %.0f", s.ManaCost) end
  return lines
end
-- a skill can have several parts (an arrow and the burst it leaves); PoB works out one at a time
local function details(group)
  local main = build.calcsTab.mainEnv and build.calcsTab.mainEnv.player.mainSkill
  local effect = main and main.activeEffect
  local granted, src = effect and effect.grantedEffect, effect and effect.srcInstance
  local out = build.calcsTab.mainOutput
  if out.Minion then return detail(out.Minion) end
  if not (granted and src and granted.statSets and #granted.statSets > 1) then return detail(out) end
  local lines, saved = {}, src.statSet
  for i, set in ipairs(granted.statSets) do
    src.statSet = { [granted.id] = i }; recalc()
    local part = detail(build.calcsTab.mainOutput)
    if #part > 0 then
      lines[#lines + 1] = "# " .. StripEscapes(tostring(set.label or ("Part " .. i)))
      for _, l in ipairs(part) do lines[#lines + 1] = l end
    end
  end
  src.statSet = saved; recalc()
  return lines
end

-- The same information as the game's character window. Lines: INFO, group, name, value
function Character()
  local o = build.calcsTab.mainOutput
  local out = {}
  local function add(group, name, value) out[#out + 1] = row("INFO", group, name, value) end
  local function n(v) return math.floor((v or 0) + 0.5) end
  -- damage per skill: line "name", value "damage per hit|DPS"
  local original = build.mainSocketGroup
  for i, group in ipairs(build.skillsTab.socketGroupList) do
    local label = StripEscapes(tostring(group.displayLabel or ("Skill " .. i)))
    if group.enabled and label ~= "Thorns" and label ~= "Raise Shield" and label ~= "<No active skills>" then
      build.mainSocketGroup = i; recalc()
      local s = build.calcsTab.mainOutput
      local hit = (s.Minion and s.Minion.AverageDamage) or s.AverageDamage or 0
      -- this skill alone: dps() would give Full DPS on every row
      local total = (s.Minion and s.Minion.CombinedDPS) or s.CombinedDPS or 0
      if not s.Minion and tostring(group.source):match("Default Attack") and s.FiringRate then total = hit * s.FiringRate end
      if s.Minion then label = label .. " (per minion)" end
      if hit > 0 or total > 0 then add("skill", label, math.floor(hit + 0.5) .. "|" .. math.floor(total + 0.5))
        for _, l in ipairs(details(group)) do out[#out + 1] = row("INFO", "detail", label, l) end
      end
    end
  end
  build.mainSocketGroup = original; recalc()
  o = build.calcsTab.mainOutput
  add("top", "Level", build.characterLevel)
  add("attr", "Strength", n(o.Str)); add("attr", "Dexterity", n(o.Dex)); add("attr", "Intelligence", n(o.Int))
  add("pool", "Life", n(o.Life)); add("pool", "Energy Shield", n(o.EnergyShield)); add("pool", "Mana", n(o.Mana)); add("pool", "Spirit", n(o.Spirit))
  add("def", "Armour", armourPct(o.Armour or 0) .. " %"); add("def", "Evasion", evadePct(o.Evasion or 0) .. " %"); add("def", "Block", n(o.EffectiveBlockChance) .. " %")
  for _, r in ipairs({ { "Fire", "Fire" }, { "Cold", "Cold" }, { "Lightning", "Lightning" }, { "Chaos", "Chaos" } }) do
    local v, over = n(o[r[1] .. "Resist"]), n(o[r[1] .. "ResistOverCap"])
    add("res", r[2], v .. "|" .. (v + over))
  end
  add("more", "Life regeneration per second", round(o.LifeRegenRecovery))
  add("more", "Mana regeneration per second", round(o.ManaRegenRecovery))
  add("more", "Energy Shield recharge per second", round(o.EnergyShieldRecharge))
  add("more", "Energy Shield delay", round(o.EnergyShieldRechargeDelay) .. " s")
  add("more", "Armour (value)", n(o.Armour)); add("more", "Evasion (value)", n(o.Evasion))
  add("more", "Movement speed", string.format("%+d %%", n(((o.EffectiveMovementSpeedMod or 1) - 1) * 100)))
  return table.concat(out, "\n")
end

-- arg: step. Ranks the slots by how little the current item gives the character.
-- Lines: NEXT, slot, reason, stats to search for, max str, dex, int, level, lowest weapon DPS
function NextUp(step)
  local tab = build.itemsTab
  local lvl = build.characterLevel
  local minionStep = step ~= "Campaign Crossbow"
  local weapon = tab.items[tab.slots["Weapon 1"].selItemId] and "Weapon 1" or (tab.items[tab.slots["Weapon 1 Swap"].selItemId] and "Weapon 1 Swap") or "Weapon 1"
  local slots = { weapon, "Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Ring 2", "Belt" }
  local function item(slot) return tab.slots[slot] and tab.items[tab.slots[slot].selItemId] end

  -- each item is removed in turn, and the difference is what it gives
  local gain, count = {}, {}
  local original = build.mainSocketGroup
  local base
  for i, group in ipairs(build.skillsTab.socketGroupList) do
    if group.enabled then
      build.mainSocketGroup = i; recalc()
      local calc, b = build.calcsTab:GetMiscCalculator()
      base = base or b
      if dps(b) > 0 and tostring(group.displayLabel) ~= "Thorns" then
        for _, slot in ipairs(slots) do
          if item(slot) then
            -- weighted by damage and count, so that the one that does the most weighs the most
            local n = b.Minion and counts[StripEscapes(tostring(group.displayLabel))] or 1
            gain[slot] = (gain[slot] or 0) + (dps(b) - dps(calc({ repSlotName = slot }))) * n
            count[slot] = (count[slot] or 0) + dps(b) * n
          end
        end
      end
    end
  end
  build.mainSocketGroup = original; recalc()
  local calc, b = build.calcsTab:GetMiscCalculator()
  base = b

  local weakest = { "lightning", 999 }
  for _, r in ipairs({ "Fire", "Cold", "Lightning" }) do
    if (base[r .. "Resist"] or 0) < weakest[2] then weakest = { r:lower(), base[r .. "Resist"] or 0 } end
  end

  local found = {}
  for _, slot in ipairs(slots) do
    local it = item(slot)
    local why, keys, dpsMin = {}, {}, 0
    local score, value = 0, 0
    if not it then
      score = 10; why[1] = "the slot is empty"
    else
      local bare = calc({ repSlotName = slot })
      local res = 0
      for _, r in ipairs({ "FireResist", "ColdResist", "LightningResist" }) do res = res + (base[r] or 0) - (bare[r] or 0) end
      local ehp = (base.TotalEHP or 0) > 0 and ((base.TotalEHP or 0) - (bare.TotalEHP or 0)) / base.TotalEHP * 100 or 0
      local dmg = (count[slot] or 0) > 0 and gain[slot] / count[slot] * 100 or 0
      local move = ((base.EffectiveMovementSpeedMod or 1) - (bare.EffectiveMovementSpeedMod or 1)) * 100
      local spirit = (base.Spirit or 0) - (bare.Spirit or 0)
      value = math.max(res, 0) / 10 + math.max(ehp, 0) / 5 + math.max(dmg, 0) / 5 + math.max(move, 0) / 3 + spirit / 10
      if minionStep then value = value + minionLevels(it) * 3 end
      local gives = {}
      if res >= 1 then gives[#gives + 1] = math.floor(res + 0.5) .. " % res" end
      if ehp >= 1 then gives[#gives + 1] = math.floor(ehp + 0.5) .. " % survivability" end
      if dmg >= 1 then gives[#gives + 1] = math.floor(dmg + 0.5) .. " % damage" end
      if move >= 1 then gives[#gives + 1] = math.floor(move + 0.5) .. " % movement speed" end
      why[1] = #gives > 0 and ("gives only " .. table.concat(gives, ", ") .. " compared with an empty slot") or "gives almost nothing compared with an empty slot"
      score = math.max(0, 5 - value)
      local need = it.requirements and it.requirements.level or 0
      local data1 = it.weaponData and it.weaponData[1]
      if slot == weapon and not minionStep then
        -- the weapon carries almost all the damage, so it is judged on age instead
        score = math.max(0, (lvl - need - 5) / 3)
        why[1] = "the weapon is for level " .. need .. ", you are " .. lvl
        if data1 then dpsMin = math.floor((data1.TotalDPS or 0) * 1.1) end
      end
    end
    if slot == "Boots" and it and ((base.EffectiveMovementSpeedMod or 1) - (calc({ repSlotName = slot }).EffectiveMovementSpeedMod or 1)) < 0.01 then
      why[#why + 1] = "lacks movement speed"
    end
    if score >= 1.5 then
      -- the search must not give worse resistance than what you have
      if it and slot ~= weapon then
        local bare = calc({ repSlotName = slot })
        local res = 0
        for _, r in ipairs({ "FireResist", "ColdResist", "LightningResist" }) do res = res + (base[r] or 0) - (bare[r] or 0) end
        if slot == "Boots" then keys[#keys + 1] = "ms" end
        keys[#keys + 1] = weakest[1]
        if res >= 10 then keys[#keys + 1] = "eres:" .. math.floor(res + 0.5) end
      end
      found[#found + 1] = { slot, score, table.concat(why, ", "), table.concat(keys, ","), dpsMin }
    end
  end
  table.sort(found, function(x, y) return x[2] > y[2] end)
  local out = {}
  for i = 1, math.min(3, #found) do
    local f = found[i]
    out[#out + 1] = row("NEXT", f[1], f[3], f[4], math.floor(base.Str or 0), math.floor(base.Dex or 0), math.floor(base.Int or 0), lvl, f[5])
  end
  return table.concat(out, "\n")
end
local function carriesSceptre()
  for _, slot in ipairs({ "Weapon 1", "Weapon 1 Swap" }) do
    local it = build.itemsTab.items[build.itemsTab.slots[slot].selItemId]
    if it and it.type == "Sceptre" then return true end
  end
  return false
end

-- Lines: FUTURE, verdict (good|ok|bad), what was found
local function judgeSceptre(item)
  local levels, flat, other, found = minionLevels(item), 0, 0, {}
  for _, list in ipairs({ item.implicitModLines or {}, item.explicitModLines or {}, item.runeModLines or {} }) do
    for _, m in ipairs(list) do
      local l = m.line
      if l:find("Level of all Minion", 1, true) then found[#found + 1] = l
      elseif l:find("Allies in your Presence", 1, true) then
        if l:find("added", 1, true) then flat = flat + 1 else other = other + 1 end
        found[#found + 1] = l
      elseif l:find("increased Spirit", 1, true) then other = other + 1; found[#found + 1] = l end
    end
  end
  local grade = "bad"
  if levels >= 2 or (levels >= 1 and flat + other >= 2) then grade = "good"
  elseif levels >= 1 or flat >= 3 or flat + other >= 3 then grade = "ok" end
  local why = #found > 0 and table.concat(found, " | ") or "no mods for minions"
  if levels == 0 and grade == "bad" then why = "lacks + minion skill levels. " .. why end
  return row("FUTURE", grade, why)
end

-- basis for a trade search: PRICE, type, unique name, base. STAT, id, lowest value
local CATEGORY = { Crossbow = "weapon.crossbow", Sceptre = "weapon.sceptre", Dagger = "weapon.dagger", Bow = "weapon.bow", Spear = "weapon.spear", Wand = "weapon.wand", Staff = "weapon.staff", Shield = "armour.shield", Focus = "armour.focus", Helmet = "armour.helmet", ["Body Armour"] = "armour.chest", Gloves = "armour.gloves", Boots = "armour.boots", Amulet = "accessory.amulet", Ring = "accessory.ring", Belt = "accessory.belt" }
local tradeIds
local function loadTradeIds()
  if tradeIds then return tradeIds end
  tradeIds = {}
  for _, group in ipairs(LoadModule("Data/TradeSiteStats")) do
    for _, entry in ipairs(group.entries or {}) do
      if entry.type == "explicit" then
        local t = tradeIds[entry.text] or {}
        t[#t + 1] = entry.id
        tradeIds[entry.text] = t
      end
    end
  end
  return tradeIds
end

function PriceQuery(text)
  local item = new("Item"):Item(text)
  if not item.base then return "" end
  local unique = item.rarity == "UNIQUE" or item.rarity == "RELIC"
  local out = { row("PRICE", CATEGORY[item.type] or "", unique and (item.title or "") or "", item.baseName or "") }
  if unique then return out[1] end
  local ids = loadTradeIds()
  for _, m in ipairs(item.explicitModLines or {}) do
    local line = m.line
    local sum, n = 0, 0
    for v in line:gmatch("%d+%.?%d*") do sum, n = sum + tonumber(v), n + 1 end
    local key = line:gsub("%d+%.?%d*", "#"):gsub("%+#", "#")
    local found = ids[key .. " (Local)"] or ids[key]
    if found and n > 0 then
      for _, id in ipairs(found) do out[#out + 1] = row("STAT", id, math.floor(sum / n * 0.8)) end
    end
  end
  return table.concat(out, "\n")
end

-- rating for the minion build. Lines: RATE, type, used now (1/0), used by minions (1/0), verdict, reason
local ARMOUR = { Helmet = true, ["Body Armour"] = true, Gloves = true, Boots = true, Amulet = true, Ring = true, Belt = true }
function MinionRate(text)
  local item = new("Item"):Item(text)
  if not item.base then return row("RATE", "unknown", 0, 0, "bad", "PoB does not recognize the item") end
  local t = item.type
  local now = (ARMOUR[t] or t == "Crossbow") and 1 or 0
  local later = (ARMOUR[t] or t == "Sceptre" or t == "Shield") and 1 or 0
  local function out(grade, why) return row("RATE", t, now, later, grade, why) end
  if text:find("\nUnidentified", 1, true) then return out("unknown", "oidentifierat") end
  if later == 0 then return out("bad", t == "Crossbow" and "the crossbow is not used after the switch" or "wrong type for the build") end
  if t == "Sceptre" or t == "Shield" then
    local f = judgeSceptre(item)
    local grade, why = f:match("^FUTURE\t([^\t]*)\t(.*)$")
    return out(grade, why)
  end
  local res, life, ms, spirit = 0, false, false, false
  for _, list in ipairs({ item.implicitModLines or {}, item.explicitModLines or {}, item.runeModLines or {} }) do
    for _, m in ipairs(list) do
      local l = m.line
      if not l:find("Minions", 1, true) then
        if l:find("Resistance", 1, true) then res = res + 1 end
        if l:find("to maximum Life", 1, true) then life = true end
        if l:find("Movement Speed", 1, true) then ms = true end
        if l:find("to Spirit", 1, true) then spirit = true end
      end
    end
  end
  local levels = minionLevels(item)
  local why = {}
  if levels > 0 then why[#why + 1] = "+" .. levels .. " minion levels" end
  if spirit then why[#why + 1] = "Spirit" end
  if ms then why[#why + 1] = "movement speed" end
  if res > 0 then why[#why + 1] = res .. " resistance-mods" end
  if life then why[#why + 1] = "life" end
  local grade = "bad"
  if levels > 0 or (t == "Body Armour" and spirit) or (t == "Boots" and ms and (res > 0 or life)) then grade = "good"
  elseif spirit or ms or res >= 2 or (res >= 1 and life) then grade = "ok" end
  return out(grade, #why > 0 and table.concat(why, ", ") or "nothing the guide looks for")
end

function Compare(text)
  local item = new("Item"):Item(text)
  if not item.base then return row("WARN", "PoB does not recognize this item.") end
  if text:find("\nUnidentified", 1, true) then
    return row("NEW", item.name) .. "\n" .. row("WARN", "Unidentified. Identify it first so I can judge it.")
  end
  if item.type == "Sceptre" and not carriesSceptre() then
    local out = { row("NEW", item.name), judgeSceptre(item) }
    local req = item.requirements and item.requirements.level
    if req and req > build.characterLevel then out[#out + 1] = row("WARN", "Requires level " .. req .. ", you are " .. build.characterLevel .. ".") end
    return table.concat(out, "\n")
  end
  local tab = build.itemsTab
  local worn, empty = {}, {}
  for _, slot in ipairs(SLOTS) do
    if tab.slots[slot] and tab:IsItemValidForSlot(item, slot) then
      if tab.items[tab.slots[slot].selItemId] then worn[#worn + 1] = slot
      elseif not slot:match("Swap") then empty[#empty + 1] = slot end
    end
  end
  local slots = worn
  -- the game allows only one sceptre, PoB allows two
  if item.type == "Sceptre" then
    local function sceptre(name) local it = tab.slots[name] and tab.items[tab.slots[name].selItemId] return it and it.type == "Sceptre" end
    local kept = {}
    for _, s in ipairs(slots) do
      local other = s:gsub("Weapon (%d)", function(n) return "Weapon " .. (3 - tonumber(n)) end)
      if not sceptre(other) then kept[#kept + 1] = s end
    end
    slots = kept
    local first = {}
    for _, s in ipairs(empty) do if not s:match("Weapon 2") then first[#first + 1] = s end end
    empty = first
    if #slots == 0 then slots = { empty[1] or "Weapon 1" } end
  end
  if item.type == "Ring" then for _, s in ipairs(empty) do slots[#slots + 1] = s end
  elseif #slots == 0 then slots = { empty[1] } end
  if #slots == 0 then return row("WARN", "I cannot compare this item type.") end

  local out = { row("NEW", item.name) }
  local req = item.requirements and item.requirements.level
  if req and req > build.characterLevel then out[#out + 1] = row("WARN", "Requires level " .. req .. ", you are " .. build.characterLevel .. ".") end
  local unknown = {}
  for _, list in ipairs({ item.implicitModLines, item.explicitModLines }) do
    for _, m in ipairs(list or {}) do if m.extra then unknown[#unknown + 1] = m.line end end
  end
  if #unknown > 0 then out[#out + 1] = row("WARN", "PoB does not count: " .. table.concat(unknown, " | ")) end
  for _, slot in ipairs(slots) do
    local text, same = compareSlot(item, slot)
    if same then return row("SAME", item.name) end
    out[#out + 1] = text
  end
  return table.concat(out, "\n")
end
-- what a character has, to tell what a sync changed
function Snapshot(b)
  local s = { level = b.characterLevel, items = {}, nodes = {}, gems = {} }
  local tab = b.itemsTab
  for _, slot in ipairs(SLOTS) do
    local it = tab.slots[slot] and tab.items[tab.slots[slot].selItemId]
    s.items[slot] = it and (it.title or it.name) or nil
  end
  for _, node in pairs(b.spec.allocNodes) do if node.dn then s.nodes[node.dn] = (s.nodes[node.dn] or 0) + 1 end end
  for _, group in ipairs(b.skillsTab.socketGroupList) do
    for _, gem in ipairs(group.gemList) do local n = gemName(gem); if n then s.gems[n] = (s.gems[n] or 0) + 1 end end
  end
  return s
end
-- "Gloves: Torment Hold; Passives: +Bond of the Viper; Gems: +Rage III", sorted so the same change reads the same
function Changes(a, b)
  local out = {}
  if b.level ~= a.level then out[#out + 1] = "Level " .. b.level end
  for _, slot in ipairs(SLOTS) do
    if b.items[slot] ~= a.items[slot] then out[#out + 1] = slot .. ": " .. (b.items[slot] or "removed") end
  end
  local function diff(label, x, y)
    local list = {}
    -- counted, since small passives share a name (Attribute)
    for k, n in pairs(y) do if n > (x[k] or 0) then list[#list + 1] = "+" .. k end end
    for k, n in pairs(x) do if n > (y[k] or 0) then list[#list + 1] = "-" .. k end end
    table.sort(list)
    if #list > 0 then out[#out + 1] = label .. ": " .. table.concat(list, ", ") end
  end
  diff("Passives", a.nodes, b.nodes)
  diff("Gems", a.gems, b.gems)
  return table.concat(out, "; ")
end
-- what the last sync changed
function LastChanges() return lastChanges or "" end
return "ok"
