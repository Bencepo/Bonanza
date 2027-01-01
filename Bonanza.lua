-- Bonanza (formerly LevelTrail)
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Records a character's leveling into SavedVariables: a snapshot of the character
-- (gold, bags, gear, professions, quests, talents, reputation) plus a history of
-- level splits, XP sources, play sessions, deaths, gold, repairs and time/XP per zone.
-- A small tracker window (/trail hud) shows the pace: XP per hour and the time to the
-- next level and to the level cap.
-- /trail shows everything as JSON to copy into a companion app.
-- The game writes the file on /reload and on logout:
--   WTF\Account\<ACCOUNT>\SavedVariables\Bonanza.lua
-- Nothing here sends input to the game; it only reads.
BonanzaDB = BonanzaDB or {}

local ADDON, ns = ...
local L = ns.L
ns = ns or {}
local VERSION = 9 -- data version
local BUG_URL = "https://github.com/Bencepo/Bonanza/issues/new/choose"
ns.BUG_URL = BUG_URL
local GetMetadata = C_AddOns.GetAddOnMetadata

-- Item and money functions live in C_Item / C_CurrencyInfo on current clients. The old
-- globals are only fallbacks for clients without them and are read in this one place.
---@diagnostic disable: deprecated
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local GetCoinTextureString = (C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString) or GetCoinTextureString
---@diagnostic enable: deprecated
local ADDON_VERSION = GetMetadata and GetMetadata(ADDON, "Version") or ""
if ADDON_VERSION == "" or ADDON_VERSION:find("^@") then ADDON_VERSION = "dev" end
local TITLE = "Bonanza " .. ADDON_VERSION

local abs, floor, max, min = math.abs, math.floor, math.max, math.min
local format = string.format
local tconcat, tremove, tsort = table.concat, table.remove, table.sort
local ipairs, next, pairs, pcall, select, tonumber, tostring, type, wipe =
  ipairs, next, pairs, pcall, select, tonumber, tostring, type, wipe

local try
do
  local function tryTail(ok, ...)
    if ok then return ... end
    return nil
  end

  function try(fn, ...)
    if type(fn) ~= "function" then return nil end
    return tryTail(pcall(fn, ...))
  end
end

---------------------------------------------------------------- XP table and level cap
-- XP needed for each level up to 60 (Classic table). If the game reports a different
-- value for the current level, the other levels are scaled by the same factor.
local XP_TABLE = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
  16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
  50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500,
  123200, 129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }

local function maxLevel()
  local m = try(GetMaxPlayerLevel)
  if type(m) == "number" and m > 0 then return m end
  return 60
end

local function xpForLevel(level, scale)
  local v = XP_TABLE[level]
  if not v then return nil end
  return floor(v * (scale or 1) + 0.5)
end

-- XP values are 0 for a moment at login and logout; at the level cap UnitXPMax may stay 0.
local function xpReady()
  local level = UnitLevel("player") or 0
  if level == 0 then return false end
  return (UnitXPMax("player") or 0) > 0 or level >= maxLevel()
end

-- Last character bag: 4 on Classic clients, 5 where a reagent bag exists. Bank bags follow it.
local function lastBagID()
  return NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
end

-- Some clients return an empty realm name (seen on WoW Forever in Nov 2026). The record then
-- stays under the realm this character already has a record for, instead of starting a new one.
local charCache = {}
local function charKey()
  if charCache.key then return charCache.key, charCache.name, charCache.realm end
  local name = UnitName("player") or "?"
  local realm = GetRealmName and GetRealmName() or "?"
  if realm == "" then
    if not charCache.knownRealm then
      local best
      for _, rec in pairs(BonanzaDB or {}) do
        if type(rec) == "table" and rec.name == name and type(rec.realm) == "string" and rec.realm ~= ""
          and (not best or (rec.ts or 0) > (best.ts or 0)) then best = rec end
      end
      charCache.knownRealm = best and best.realm or nil
    end
    realm = charCache.knownRealm or realm
  else
    charCache.knownRealm = realm
  end
  local key = name .. "-" .. realm
  if name ~= "" and name ~= "?" and realm ~= "" and realm ~= "?" then
    charCache.key, charCache.name, charCache.realm = key, name, realm
  end
  return key, name, realm
end
ns.charKey = charKey -- the farming session (Farm.lua) is kept under the same key

local function archiveSession(s, old)
  s.sessionMonths = s.sessionMonths or {}
  local m = tostring(old.date or ""):sub(1, 7)
  local agg = s.sessionMonths[m] or { sessions = 0, minutes = 0, xp = 0, copper = 0 }
  agg.sessions = agg.sessions + 1
  agg.minutes = agg.minutes + (old.minutes or 0)
  agg.xp = agg.xp + (old.xpGained or 0)
  agg.copper = agg.copper + (old.copperDelta or 0)
  s.sessionMonths[m] = agg
end

-- Adds the history of an older record (src) to the newer one (dst). Snapshot values (level,
-- bags, gear, quests...) stay as in dst; counters are added up, lists are joined.
local mergeRecord
do
  local MERGE_NUMBER_KEYS = { "deathsByLevel", "sessionMonths", "zoneLevels", "xpSources", "travel", "questsByLevel" }

  local function sortSplitsByLevel(a, b) return a.level < b.level end

  local function addNumbers(dst, src)
    for k, v in pairs(src) do
      if type(v) == "number" and (dst[k] == nil or type(dst[k]) == "number") then
        dst[k] = (dst[k] or 0) + v
      elseif type(v) == "table" then
        if type(dst[k]) ~= "table" then dst[k] = {} end
        addNumbers(dst[k], v)
      elseif dst[k] == nil then
        dst[k] = v
      end
    end
  end

  function mergeRecord(dst, src)
    local off = src.online or 0
    dst.online = (dst.online or 0) + off
    if dst.levelSince then dst.levelSince.online = (dst.levelSince.online or 0) + off end
    local byLevel = {}
    for _, sp in ipairs(src.splits or {}) do if sp.level then byLevel[sp.level] = sp end end
    for _, sp in ipairs(dst.splits or {}) do
      if sp.online then sp.online = sp.online + off end
      if sp.level then byLevel[sp.level] = sp end
    end
    local splits = {}
    for _, sp in pairs(byLevel) do splits[#splits + 1] = sp end
    tsort(splits, sortSplitsByLevel)
    dst.splits = splits
    local function join(key, limit, onDrop)
      local list = {}
      for _, x in ipairs(src[key] or {}) do list[#list + 1] = x end
      for _, x in ipairs(dst[key] or {}) do list[#list + 1] = x end
      while limit and #list > limit do
        local old = tremove(list, 1)
        if onDrop then onDrop(dst, old) end
      end
      if #list > 0 then dst[key] = list end
    end
    dst.deathCount = (dst.deathCount or #(dst.deaths or {})) + (src.deathCount or #(src.deaths or {}))
    join("deaths", 100); join("sessions", 30, archiveSession); join("dungeons", 50)
    for _, key in ipairs(MERGE_NUMBER_KEYS) do
      if type(src[key]) == "table" then
        dst[key] = type(dst[key]) == "table" and dst[key] or {}
        addNumbers(dst[key], src[key])
      end
    end
    for zone, z in pairs(src.zones or {}) do
      dst.zones = dst.zones or {}
      local d = dst.zones[zone]
      if not d then dst.zones[zone] = z else
        d.time, d.xp, d.deaths = (d.time or 0) + (z.time or 0), (d.xp or 0) + (z.xp or 0), (d.deaths or 0) + (z.deaths or 0)
        if z.first and (not d.first or z.first < d.first) then d.first = z.first end
        if z.last and (not d.last or z.last > d.last) then d.last = z.last end
      end
    end
    if src.repairs then
      dst.repairs = dst.repairs or { total = 0, count = 0 }
      dst.repairs.total = (dst.repairs.total or 0) + (src.repairs.total or 0)
      dst.repairs.count = (dst.repairs.count or 0) + (src.repairs.count or 0)
      dst.repairs.last = dst.repairs.last or src.repairs.last
    end
    for day, c in pairs(src.goldDays or {}) do
      dst.goldDays = dst.goldDays or {}
      if dst.goldDays[day] == nil then dst.goldDays[day] = c end
    end
    if src.firstLevel and (not dst.firstLevel or src.firstLevel < dst.firstLevel) then dst.firstLevel = src.firstLevel end
    -- anything only the older record has (tracker position, bank...) is kept
    for k, v in pairs(src) do if dst[k] == nil then dst[k] = v end end
  end
end

-- Two records of one character: the older one's history goes into the newer one (a tie keeps a),
-- which is returned.
local function joinNewer(a, b)
  if (a.ts or 0) >= (b.ts or 0) then
    mergeRecord(a, b)
    return a
  end
  mergeRecord(b, a)
  return b
end

-- Records of this character saved under an empty realm name go into the record of its realm.
local function mergeEmptyRealm()
  local key, name, realm = charKey()
  if realm == "" or realm == "?" then return end
  local loose = BonanzaDB[name .. "-"]
  if type(loose) ~= "table" or loose == BonanzaDB[key] then return end
  local main = BonanzaDB[key]
  local rec = type(main) == "table" and joinNewer(loose, main) or loose
  rec.realm = realm
  BonanzaDB[key] = rec
  BonanzaDB[name .. "-"] = nil
end

local function store()
  local key = charKey()
  BonanzaDB[key] = BonanzaDB[key] or {}
  return BonanzaDB[key]
end
ns.store = store -- the dungeon view (Dungeons.lua) reads the visits

---------------------------------------------------------------- online clock and level splits
-- Online time is counted by the addon itself (once a minute while logged in), so it
-- starts at the install. A level the addon did not see from its start is "partial".
local clockLast, clockZone

local function currentZone()
  local z = GetRealZoneText and GetRealZoneText() or ""
  if z == "" then return nil end
  return z
end

-- Per-zone totals: online seconds, XP and deaths.
local function zoneRec(s, zone)
  if not zone then return nil end
  s.zones = s.zones or {}
  local z = s.zones[zone]
  if not z then
    z = { time = 0, xp = 0, deaths = 0, first = date("%Y-%m-%d") }
    s.zones[zone] = z
  end
  return z
end

-- Per zone and level: online seconds (t) and XP (x), for the best zone per level range.
local function zoneLevelRec(s, zone, level)
  level = tonumber(level)
  if not zone or not level or level < 1 then return nil end
  s.zoneLevels = s.zoneLevels or {}
  local z = s.zoneLevels[zone] or {}
  s.zoneLevels[zone] = z
  local r = z[level]
  if not r then r = { t = 0, x = 0 }; z[level] = r end
  return r
end

local sessionTouch -- defined with the sessions below
local eventFrame, hudSettings, hudUpdate, hudRefreshShown, onLoginUI -- defined below
local inCombat = false

local function clockTick()
  local s = store()
  local now = time()
  if clockLast then
    local d = now - clockLast
    if d > 0 and d <= 600 then
      s.online = (s.online or 0) + d
      local z = zoneRec(s, clockZone)
      if z then z.time = z.time + d; z.last = date("%Y-%m-%d") end
      local zl = zoneLevelRec(s, clockZone, UnitLevel("player"))
      if zl then zl.t = zl.t + d end
      -- a dungeon visit only runs on while the player is inside
      if s.dungeonRun and try(IsInInstance) then s.dungeonRun.last = now end
      -- being online keeps the play session going, XP or not
      if sessionTouch then pcall(sessionTouch) end
    end
  end
  clockLast = now
  clockZone = currentZone()
  if hudUpdate then pcall(hudUpdate) end
end

local function levelInit()
  local s = store()
  local lvl = UnitLevel("player") or 0
  if lvl == 0 then return end
  s.firstLevel = s.firstLevel or (s.splits and s.splits[1] and s.splits[1].level and s.splits[1].level - 1) or lvl
  if not s.levelSince or s.levelSince.level ~= lvl then
    s.levelSince = { level = lvl, online = s.online or 0, ts = time(), date = date("%Y-%m-%d %H:%M"), partial = true }
  end
end

local function onLevelUp(newLevel)
  clockTick()
  local s = store()
  newLevel = tonumber(newLevel) or UnitLevel("player")
  local since = s.levelSince
  s.splits = s.splits or {}
  local rec = { level = newLevel, date = date("%Y-%m-%d %H:%M"), ts = time(), online = s.online or 0 }
  if since and since.level == newLevel - 1 then
    rec.dur = (s.online or 0) - (since.online or 0)
    rec.partial = since.partial or nil
  end
  s.splits[#s.splits + 1] = rec
  s.levelSince = { level = newLevel, online = s.online or 0, ts = time(), date = rec.date }
end

---------------------------------------------------------------- XP sources
-- Quest XP comes with QUEST_TURNED_IN, kill and exploration XP from the game's own
-- (localized) chat lines. Everything else (e.g. profession or turn-in items) shows as
-- the difference to the total.
local function toPattern(fmt)
  if type(fmt) ~= "string" or fmt == "" then return nil end
  local p = fmt:gsub("%%%%", "\1") -- a literal percent sign
  p = p:gsub("%%%d+%$", "%%")
  p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.-)")
  p = p:gsub("%%d", "(%%d+)")
  p = p:gsub("\1", "%%%%")
  return "^" .. p
end

local KILL_PATTERN = toPattern(COMBATLOG_XPGAIN_FIRSTPERSON)
local EXPLORE_PATTERN = toPattern(ERR_ZONE_EXPLORED_XP)

-- chat payloads can be secret values (restricted contexts); never touch them
local function isSecret(v)
  return issecretvalue ~= nil and issecretvalue(v) == true
end

local function numberIn(msg, pattern)
  if not pattern or type(msg) ~= "string" or isSecret(msg) then return nil end
  local ok, m1, m2, m3, m4 = pcall(string.match, msg, pattern)
  if not ok or m1 == nil then return nil end
  return tonumber(m1) or tonumber(m2) or tonumber(m3) or tonumber(m4)
end

local function addXP(level, field, amount)
  amount = tonumber(amount)
  if not amount or amount <= 0 then return end
  local s = store()
  local x = s.xpSources or { quest = 0, kill = 0, explore = 0, total = 0, byLevel = {} }
  s.xpSources = x
  x.byLevel = x.byLevel or {}
  x[field] = (x[field] or 0) + amount
  local key = tostring(level or UnitLevel("player") or 0)
  local b = x.byLevel[key] or { quest = 0, kill = 0, explore = 0, total = 0 }
  x.byLevel[key] = b
  b[field] = (b[field] or 0) + amount
  if field == "total" then
    local zone = currentZone()
    local z = zoneRec(s, zone)
    if z then z.xp = z.xp + amount end
    local zl = zoneLevelRec(s, zone, level or UnitLevel("player"))
    if zl then zl.x = zl.x + amount end
  end
end

---------------------------------------------------------------- counters (session recap and dungeon runs)
-- Kills (with XP), quests, deaths and loot value count for the running play session
-- and, inside an instance, for the running dungeon visit.
local function bump(field, n)
  n = tonumber(n) or 1
  local s = store()
  local cur = sessionTouch and sessionTouch()
  if cur then cur[field] = (cur[field] or 0) + n end
  if s.dungeonRun then s.dungeonRun[field] = (s.dungeonRun[field] or 0) + n end
end

-- Vendor value of looted items, from the game's own loot lines.
-- For an item the client has not cached yet it returns 0 plus the item ID and count,
-- so the value can be added once the item data arrives.
local LOOT_MULTI = toPattern(LOOT_ITEM_SELF_MULTIPLE)
local LOOT_SINGLE = toPattern(LOOT_ITEM_SELF)
-- The item link and count of an own loot line, nil for any other line.
local function lootLine(msg)
  if type(msg) ~= "string" or isSecret(msg) then return nil end
  local link, count
  if LOOT_MULTI then link, count = msg:match(LOOT_MULTI) end
  if not link and LOOT_SINGLE then link = msg:match(LOOT_SINGLE) end
  if not link then return nil end
  return link, tonumber(count) or 1
end

local function lootValue(msg)
  local link, count = lootLine(msg)
  if not link then return 0 end
  if not GetItemInfo then return 0 end
  local name, _, _, _, _, _, _, _, _, _, sell = try(GetItemInfo, link)
  if name == nil then return 0, tonumber(link:match("item:(%d+)")), count end
  return (tonumber(sell) or 0) * count
end

-- Loot of uncached items: item ID -> count, valued on GET_ITEM_INFO_RECEIVED.
local lootPending = {}
local function lootQueue(id, count)
  if not id then return end
  local wasEmpty = next(lootPending) == nil
  lootPending[id] = (lootPending[id] or 0) + (count or 1)
  if wasEmpty and eventFrame then pcall(eventFrame.RegisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED") end
  if C_Item and C_Item.RequestLoadItemDataByID then try(C_Item.RequestLoadItemDataByID, id) end
end

local function lootReceived(id, ok)
  local count = id and lootPending[id]
  if not count then return end
  lootPending[id] = nil
  if next(lootPending) == nil and eventFrame then pcall(eventFrame.UnregisterEvent, eventFrame, "GET_ITEM_INFO_RECEIVED") end
  if ok == false then return end
  local sell = select(11, try(GetItemInfo, id))
  local v = (tonumber(sell) or 0) * count
  if v > 0 then bump("loot", v) end
end

---------------------------------------------------------------- dungeon runs
-- The items looted in a dungeon, by ID: priced when the visit ends.
local function dungeonLoot(msg)
  local run = store().dungeonRun
  if not run then return end
  local link, count = lootLine(msg)
  local id = link and tonumber(link:match("item:(%d+)"))
  if not id then return end
  run.items = run.items or {}
  run.items[id] = (run.items[id] or 0) + count
end

-- Their value (auction price, else vendor, as in the Loot window); never below the vendor value
-- counted on the way, which also covers items the game has not loaded.
local function dungeonWorth(run)
  if not run.items or not (ns.Farm and ns.Farm.ItemsValue) then return nil end
  local ok, total = pcall(ns.Farm.ItemsValue, run.items)
  return ok and max(total, run.loot or 0) or nil
end

local function xpTotal(s) return (s.xpSources and s.xpSources.total) or 0 end

local function dungeonFinish(s)
  local run = s.dungeonRun
  if not run then return end
  s.dungeonRun = nil
  local stop = run.last or time()
  local minutes = floor((stop - run.start) / 60)
  if minutes < 2 then return end
  s.dungeons = s.dungeons or {}
  s.dungeons[#s.dungeons + 1] = { id = run.id, name = run.name, type = run.type, date = run.date, level = run.level,
    minutes = minutes, xp = xpTotal(s) - (run.xp0 or 0), copper = (GetMoney() or 0) - (run.copper0 or 0),
    kills = run.kills or 0, deaths = run.deaths or 0, loot = run.loot or 0, worth = dungeonWorth(run) }
  while #s.dungeons > 50 do tremove(s.dungeons, 1) end
end

local function dungeonCheck()
  local s = store()
  local inside, kind = try(IsInInstance)
  local name = inside and (try(GetInstanceInfo)) or nil
  local run = s.dungeonRun
  if run and (time() - (run.last or run.start)) > 1800 then dungeonFinish(s); run = nil end
  if inside and (kind == "party" or kind == "raid") and name then
    if run and run.name ~= name then dungeonFinish(s); run = nil end
    if not run then
      s.dungeonRun = { id = tonumber((select(8, try(GetInstanceInfo)))), name = name, type = kind, start = time(), last = time(), date = date("%Y-%m-%d %H:%M"),
        level = UnitLevel("player"), xp0 = xpTotal(s), copper0 = GetMoney() or 0 }
    else
      run.last = time()
      run.outDead = nil
    end
  elseif run then
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then
      -- released outside: a corpse run back in keeps the visit going; the clock stops meanwhile
      if not run.outDead then run.last = time(); run.outDead = true end
    else
      -- left the instance alive, or came back to life outside it
      if not run.outDead then run.last = time() end
      dungeonFinish(s)
    end
  end
end

---------------------------------------------------------------- travel (flights and corpse runs)
local flightStart, deadStart

local function travelRec(s)
  local t = s.travel or { flight = 0, flights = 0, ghost = 0, ghostRuns = 0, byLevel = {} }
  t.byLevel = t.byLevel or {}
  s.travel = t
  return t
end

local function travelAdd(kind, sec)
  if not sec or sec <= 0 or sec > 3600 then return end
  local s = store()
  local t = travelRec(s)
  t[kind] = (t[kind] or 0) + sec
  if kind == "flight" then t.flights = (t.flights or 0) + 1 else t.ghostRuns = (t.ghostRuns or 0) + 1 end
  local key = tostring(UnitLevel("player") or 0)
  local b = t.byLevel[key] or { flight = 0, ghost = 0 }
  b[kind] = (b[kind] or 0) + sec
  t.byLevel[key] = b
end

local function flightCheck()
  local onTaxi = UnitOnTaxi and UnitOnTaxi("player")
  if onTaxi and not flightStart then
    flightStart = time()
  elseif not onTaxi and flightStart then
    travelAdd("flight", time() - flightStart)
    flightStart = nil
  end
end

local function ghostCheck()
  if deadStart and not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then
    travelAdd("ghost", time() - deadStart)
    deadStart = nil
  end
end

---------------------------------------------------------------- library books (WoW Forever)
-- Every library book is handed in with a quest of its own (same IDs for both factions),
-- so the count is simply the number of these quests the character has completed.
-- Quest IDs from Questie's Forever data (QuestieDB, foreverQuestFixes.lua).
local BOOK_IDS = {}
local libraryBooks
do
  local BOOK_QUESTS = {
    { 78124, "Nar'thalas Almanac, Vol. 74" },
    { 78127, "The Dalaran Digest, Vol. 23" },
    { 78142, "Bewitchments and Glamours" },
    { 78143, "Secrets of the Dreamers" },
    { 78145, "Arcanic Systems Manual" },
    { 78146, "Goaz Scrolls" },
    { 78147, "Crimes Against Anatomy" },
    { 78148, "Runes of the Sorcerer-Kings" },
    { 78149, "Fury of the Land" },
    { 79091, "Archmage Antonidas: The Unabridged Autobiography" },
    { 79092, "Archmage Theocritus' Research Journal" },
    { 79093, "Rumi of Gnomeregan: The Collected Works" },
    { 79094, "The Lessons of Ta'zo" },
    { 79095, "The Apothecary's Metaphysical Primer" },
    { 79096, "Ataeric: On Arcane Curiosities" },
    { 79097, "Baxtan: On Destructive Magics" },
    { 79535, "Basilisks: Should Petrification be Feared?" },
    { 79947, "Geomancy: The Stone-Cold Truth" },
    { 79948, "Defensive Magics 101" },
    { 79949, "A Web of Lies: Debunking Myths and Legends" },
    { 79950, "Demons and You" },
    { 79951, "Mummies: A Guide to the Unsavory Undead" },
    { 79952, "RwlRwlRwlRwl!" },
    { 79953, "A Ludite's Guide to Caring for Your Demonic Pet" },
    { 81947, "Sanguine Sorcery" },
    { 81949, "Legends of the Tidesages" },
    { 81951, "The Liminal and the Arcane" },
    { 81952, "Everyday Etiquette" },
    { 81953, "Stonewrought Design" },
    { 81954, "Venomous Journeys" },
    { 81955, "A Mind of Metal" },
    { 81956, "Conjurer's Codex" },
    { 84395, "Undead Potatoes" },
    { 84396, "Magma or Lava?" },
    { 84397, "Northern Kalimdor - A Comprehensive Guide" },
    { 84398, "A Study of the Light" },
    { 84399, "Ka-Boom!" },
    { 84400, "The Knight and the Lady" },
    { 84401, "Scourge: Undead Menace or Misunderstood?" },
    { 84402, "Necromancy 101" },
  }
  local BOOK_REWARDS = { friend = 78150, greater20 = 79536, greater25 = 82208 }
  for _, b in ipairs(BOOK_QUESTS) do BOOK_IDS[b[1]] = b[2] end

  local function questDone(id)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return try(C_QuestLog.IsQuestFlaggedCompleted, id) and true or false end
    if IsQuestFlaggedCompleted then return try(IsQuestFlaggedCompleted, id) and true or false end
    return false
  end

  function libraryBooks()
    local done, missing = {}, {}
    for _, b in ipairs(BOOK_QUESTS) do
      local list = questDone(b[1]) and done or missing
      list[#list + 1] = { quest = b[1], title = b[2] }
    end
    local rewards = {}
    for k, id in pairs(BOOK_REWARDS) do rewards[k] = questDone(id) end
    return { count = #done, total = #BOOK_QUESTS, done = done, missing = missing, rewards = rewards }
  end
end

---------------------------------------------------------------- deaths, gold and repairs
local function onDeath()
  local s = store()
  s.deaths = s.deaths or {}
  s.deaths[#s.deaths + 1] = { date = date("%Y-%m-%d %H:%M"), ts = time(), level = UnitLevel("player"),
    zone = GetRealZoneText and GetRealZoneText() or "", subzone = GetSubZoneText and GetSubZoneText() or "" }
  while #s.deaths > 100 do tremove(s.deaths, 1) end
  s.deathCount = (s.deathCount or 0) + 1
  -- every death per level (the list above keeps only the latest)
  s.deathsByLevel = s.deathsByLevel or {}
  local key = tostring(UnitLevel("player") or 0)
  s.deathsByLevel[key] = (s.deathsByLevel[key] or 0) + 1
  local z = zoneRec(s, currentZone())
  if z then z.deaths = z.deaths + 1 end
  bump("deaths")
  deadStart = time()
end

local function goldDay(s)
  s.goldDays = s.goldDays or {}
  local today = date("%Y-%m-%d")
  local isNew = s.goldDays[today] == nil
  s.goldDays[today] = GetMoney and GetMoney() or 0
  if isNew then
    local keys = {}
    for k in pairs(s.goldDays) do keys[#keys + 1] = k end
    if #keys > 120 then
      tsort(keys)
      for i = 1, #keys - 120 do s.goldDays[keys[i]] = nil end
    end
  end
end

-- A repair shows as the repair cost dropping while a merchant is open: the drop is
-- what was paid (single-item repairs included, guild bank repairs too).
local merchantOpen, repairCost = false, nil
local function repairCheck()
  if not (merchantOpen and GetRepairAllCost) then return end
  local cost = try(GetRepairAllCost) or 0
  if repairCost and cost < repairCost then
    local s = store()
    local r = s.repairs or { total = 0, count = 0 }
    r.total, r.count = r.total + (repairCost - cost), r.count + 1
    r.last = { date = date("%Y-%m-%d %H:%M"), cost = repairCost - cost }
    s.repairs = r
  end
  repairCost = cost
end

---------------------------------------------------------------- items
local function itemName(link)
  return (try(GetItemInfo, link))
end

local function itemEquipLoc(link)
  -- GetItemInfoInstant returns itemID, itemType, itemSubType, itemEquipLoc, icon, classID, subclassID
  local id, _, _, loc = try(GetItemInfoInstant, link)
  if id ~= nil then return loc, id end
  return nil
end

local function itemStats(link)
  local t
  if C_Item and C_Item.GetItemStats then t = try(C_Item.GetItemStats, link) end
  if type(t) ~= "table" and GetItemStats then t = try(GetItemStats, link) end
  if type(t) ~= "table" then return nil end
  local out = {}
  for k, v in pairs(t) do out[k] = v end
  return out
end

local function itemLevel(link)
  return (try(GetDetailedItemLevelInfo, link))
end

-- Items the client has not loaded yet (right after login) have no name, level or stats.
-- Their record is marked partial and the data requested: the next snapshot reads them again.
local function itemRecord(link, count, loc, id)
  if not link then return nil end
  if loc == nil and id == nil then loc, id = itemEquipLoc(link) end
  local name, ilvl = itemName(link), itemLevel(link)
  local partial = name == nil or ilvl == nil or nil
  if partial and id and C_Item and C_Item.RequestLoadItemDataByID then try(C_Item.RequestLoadItemDataByID, id) end
  return {
    id = id,
    link = link,
    name = name or tostring(link):match("|h%[(.-)%]|h"),
    ilvl = ilvl,
    equipLoc = loc,
    count = count,
    stats = itemStats(link),
    partial = partial,
  }
end

local function anyPartial(list)
  for _, it in pairs(list or {}) do
    if it.partial then return true end
  end
  return false
end

local equipped
do
  local SLOT_NAMES = {
    [1] = "head", [2] = "neck", [3] = "shoulder", [4] = "shirt", [5] = "chest", [6] = "waist",
    [7] = "legs", [8] = "feet", [9] = "wrist", [10] = "hands", [11] = "finger1", [12] = "finger2",
    [13] = "trinket1", [14] = "trinket2", [15] = "back", [16] = "mainhand", [17] = "offhand",
    [18] = "relic", [19] = "tabard",
  }

  function equipped()
    local out = {}
    for slot, name in pairs(SLOT_NAMES) do
      local link = try(GetInventoryItemLink, "player", slot)
      if link then out[name] = itemRecord(link, 1) end
    end
    return out
  end
end

---------------------------------------------------------------- containers
local function numSlots(bag)
  ---@diagnostic disable-next-line: deprecated
  local fn = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
  return try(fn, bag) or 0
end

local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = try(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) == "table" then return info.itemID, info.stackCount or 1, info.hyperlink end
  end
  if C_Container and C_Container.GetContainerItemID then
    local id = try(C_Container.GetContainerItemID, bag, slot)
    if id then return id, 1, C_Container.GetContainerItemLink and try(C_Container.GetContainerItemLink, bag, slot) or nil end
  end
  return nil
end

local function freeSlots(bag)
  ---@diagnostic disable-next-line: deprecated
  local fn = C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
  return (try(fn, bag)) or 0
end

-- Equippable gear worth listing (not bags, ammo or items that only look equippable).
local gearEquipLoc
do
  local NOT_GEAR = { [""] = true, INVTYPE_BAG = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_AMMO = true }
  function gearEquipLoc(link)
    local loc, id = itemEquipLoc(link)
    if loc ~= nil and not NOT_GEAR[loc] then return loc, id end
    return nil
  end
end

-- returns sizes per bag, item counts by id, and equippable gear found
local function scanBags(first, last)
  local sizes, items, gear, free = {}, {}, {}, 0
  for bag = first, last do
    local n = numSlots(bag)
    sizes[bag] = n
    free = free + freeSlots(bag)
    for slot = 1, n do
      local id, count, link = slotItem(bag, slot)
      if id then
        items[id] = (items[id] or 0) + (count or 1)
        if link then
          local loc, itemID = gearEquipLoc(link)
          if loc then gear[#gear + 1] = itemRecord(link, count, loc, itemID) end
        end
      end
    end
  end
  return sizes, items, gear, free
end

---------------------------------------------------------------- professions
local professions
do
  local function addProf(out, name, rank, maxRank)
    if name and rank and maxRank and maxRank > 1 then out[name] = { rank = rank, max = maxRank } end
  end

  local function addProfIndex(out, idx)
    if not idx then return end
    local name, _, rank, maxRank = try(GetProfessionInfo, idx)
    addProf(out, name, rank, maxRank)
  end

  function professions()
    local out = {}
    if GetProfessions and GetProfessionInfo then
      local p1, p2, p3, p4, p5, p6 = try(GetProfessions)
      addProfIndex(out, p1)
      addProfIndex(out, p2)
      addProfIndex(out, p3)
      addProfIndex(out, p4)
      addProfIndex(out, p5)
      addProfIndex(out, p6)
    end
    if C_TradeSkillUI and C_TradeSkillUI.GetAllProfessionTradeSkillLines and C_TradeSkillUI.GetProfessionInfoBySkillLineID then
      local lines = try(C_TradeSkillUI.GetAllProfessionTradeSkillLines)
      if type(lines) == "table" then
        for _, id in ipairs(lines) do
          local info = try(C_TradeSkillUI.GetProfessionInfoBySkillLineID, id)
          if type(info) == "table" and (info.skillLevel or 0) > 0 then
            -- the base name ("Mining"), not the expansion skill line, so it merges with GetProfessionInfo
            addProf(out, info.parentProfessionName or info.professionName, info.skillLevel, info.maxSkillLevel)
          end
        end
      end
    end
    return out
  end
end

-- Recipes can only be read while a profession window is open.
local function scanRecipes()
  if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo) then return end
  -- someone else's profession (a link, the guild list, an NPC crafter) is not the player's
  if try(C_TradeSkillUI.IsTradeSkillLinked) or try(C_TradeSkillUI.IsTradeSkillGuild)
    or try(C_TradeSkillUI.IsNPCCrafting) or try(IsTradeSkillLinked) then return end
  local ids = try(C_TradeSkillUI.GetAllRecipeIDs)
  if type(ids) ~= "table" or #ids == 0 then return end
  -- the name can come back empty (window closed or still loading): then nothing is saved,
  -- otherwise the last profession would be stored a second time under ""
  local profName
  if C_TradeSkillUI.GetBaseProfessionInfo then
    local info = try(C_TradeSkillUI.GetBaseProfessionInfo)
    if type(info) == "table" then profName = info.parentProfessionName or info.professionName end
  end
  if (not profName or profName == "") and GetTradeSkillLine then
    profName = (try(GetTradeSkillLine))
  end
  if type(profName) ~= "string" or profName == "" or profName == "UNKNOWN" then return end
  local known, unknown = {}, {}
  for _, id in ipairs(ids) do
    local info = try(C_TradeSkillUI.GetRecipeInfo, id)
    if type(info) == "table" and info.name then
      local rec = { id = id, name = info.name, difficulty = info.relativeDifficulty }
      if info.learned then known[#known + 1] = rec else unknown[#unknown + 1] = rec end
    end
  end
  local s = store()
  s.recipes = s.recipes or {}
  s.recipes[profName] = { date = date("%Y-%m-%d %H:%M"), known = known, unknown = unknown }
  return true
end

---------------------------------------------------------------- quests
local function questLog()
  local out = {}
  if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
  local n = try(C_QuestLog.GetNumQuestLogEntries) or 0
  for i = 1, n do
    local info = try(C_QuestLog.GetInfo, i)
    if type(info) == "table" and info.title and not info.isHeader then
      local done = C_QuestLog.IsComplete and try(C_QuestLog.IsComplete, info.questID) or false
      local objectives = {}
      if C_QuestLog.GetQuestObjectives then
        local objs = try(C_QuestLog.GetQuestObjectives, info.questID)
        if type(objs) == "table" then
          for _, o in ipairs(objs) do
            objectives[#objectives + 1] = { text = o.text, done = o.finished and true or false, have = o.numFulfilled, need = o.numRequired }
          end
        end
      end
      out[#out + 1] = { id = info.questID, title = info.title, level = info.level,
        complete = done and true or false, objectives = objectives }
    end
  end
  return out
end

local function completedQuests()
  if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
    local ids = try(C_QuestLog.GetAllCompletedQuestIDs)
    if type(ids) == "table" then return ids end
  end
  return {}
end

---------------------------------------------------------------- talents
local function spellName(id)
  if not id then return nil end
  if C_Spell and C_Spell.GetSpellName then
    local n = try(C_Spell.GetSpellName, id)
    if n then return n end
  end
  return (try(GetSpellInfo, id))
end

local function talents()
  local out = { trees = {}, list = {} }
  -- old style trees
  if GetNumTalentTabs and GetNumTalents and GetTalentInfo then
    local tabs = try(GetNumTalentTabs) or 0
    for tab = 1, tabs do
      local tree = { talents = {}, points = 0 }
      if GetTalentTabInfo then
        -- the tree name is the first text value (older clients start with it, newer ones with an id)
        local a, b, c = try(GetTalentTabInfo, tab)
        if type(a) == "string" and a ~= "" then tree.name = a
        elseif type(b) == "string" and b ~= "" then tree.name = b
        elseif type(c) == "string" and c ~= "" then tree.name = c end
      end
      local n = try(GetNumTalents, tab) or 0
      for i = 1, n do
        local name, _, tier, column, rank, maxRank = try(GetTalentInfo, tab, i)
        if name and (rank or 0) > 0 then
          tree.talents[#tree.talents + 1] = { name = name, tier = tier, column = column, rank = rank, max = maxRank }
          tree.points = tree.points + rank
        end
      end
      out.trees[#out.trees + 1] = tree
    end
  end
  -- trait system
  if C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo then
    local cfg = try(C_ClassTalents.GetActiveConfigID)
    out.configID = cfg
    local info = cfg and try(C_Traits.GetConfigInfo, cfg)
    if type(info) == "table" and type(info.treeIDs) == "table" then
      for _, treeID in ipairs(info.treeIDs) do
        local nodes = try(C_Traits.GetTreeNodes, treeID)
        if type(nodes) == "table" then
          for _, nodeID in ipairs(nodes) do
            local node = try(C_Traits.GetNodeInfo, cfg, nodeID)
            -- currentRank includes granted (free) nodes, ranksPurchased does not
            local rank = 0
            if type(node) == "table" then rank = node.currentRank or node.ranksPurchased or 0 end
            if type(node) == "table" and rank > 0 then
              local name
              local entryID = node.activeEntry and node.activeEntry.entryID or (node.entryIDs and node.entryIDs[1])
              local entry = entryID and try(C_Traits.GetEntryInfo, cfg, entryID)
              local def = type(entry) == "table" and entry.definitionID and try(C_Traits.GetDefinitionInfo, entry.definitionID)
              if type(def) == "table" then name = def.overrideName or spellName(def.spellID) end
              out.list[#out.list + 1] = { name = name, rank = rank, max = node.maxRanks,
                tree = treeID, node = nodeID, x = node.posX, y = node.posY }
            end
          end
        end
      end
    end
  end
  if UnitCharacterPoints then out.unspent = (try(UnitCharacterPoints, "player")) end
  return out
end

local function talentCount(talentsData)
  if type(talentsData) ~= "table" then return 0 end
  local n = #(talentsData.list or {})
  if n == 0 then
    for _, tree in ipairs(talentsData.trees or {}) do
      n = n + (tree.points or 0)
    end
  end
  return n
end

---------------------------------------------------------------- reputation
-- One reputation API for both client styles: count, row(i) and expand/collapse.
-- row(i) returns: name, isHeader, isCollapsed, hasRep, standing, value, min, max.
local repCache = {}
local reputation
do
  local function repRowModern(i)
    local data = try(C_Reputation.GetFactionDataByIndex, i)
    if type(data) ~= "table" or not data.name then return nil end
    return data.name, data.isHeader, data.isCollapsed, data.isHeaderWithRep,
      data.reaction, data.currentStanding, data.currentReactionThreshold, data.nextReactionThreshold
  end

  local function repRowLegacy(i)
    local name, _, standing, minRep, maxRep, value, _, _, isHeader, isCollapsed, hasRep = try(GetFactionInfo, i)
    if not name then return nil end
    return name, isHeader, isCollapsed, hasRep, standing, value, minRep, maxRep
  end

  local function repAPI()
    if not repCache.resolved then
      repCache.resolved = true
      if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        repCache.num, repCache.row, repCache.expand, repCache.collapse =
          C_Reputation.GetNumFactions, repRowModern, C_Reputation.ExpandFactionHeader, C_Reputation.CollapseFactionHeader
      elseif GetNumFactions and GetFactionInfo then
        repCache.num, repCache.row, repCache.expand, repCache.collapse =
          GetNumFactions, repRowLegacy, ExpandFactionHeader, CollapseFactionHeader
      end
    end
    return repCache.num, repCache.row, repCache.expand, repCache.collapse
  end

  -- The game lists only the rows the player has expanded: open every header for the
  -- scan and close the ones that were closed again afterwards.
  function reputation()
    local out = {}
    local numFn, row, expand, collapse = repAPI()
    if not numFn then return out end
    local repFrame = _G["ReputationFrame"]
    local canToggle = expand and not (InCombatLockdown and InCombatLockdown())
      and not (repFrame and repFrame:IsShown())
    local reopened
    if canToggle then
      reopened = {}
      local i, guard = 1, 0
      while i <= (try(numFn) or 0) and guard < 500 do
        guard = guard + 1
        local name, isHeader, isCollapsed = row(i)
        if name and isHeader and isCollapsed then
          reopened[name] = true
          repCache.scanning = true
          try(expand, i)
          repCache.scanning = false
        end
        i = i + 1
      end
    end
    for i = 1, try(numFn) or 0 do
      local name, isHeader, _, hasRep, standing, value, minRep, maxRep = row(i)
      -- headers with a standing of their own (hasRep) are factions too
      if name and (not isHeader or hasRep) then
        out[#out + 1] = { name = name, standing = standing, value = value, min = minRep, max = maxRep }
      end
    end
    if collapse and reopened and next(reopened) then
      for i = try(numFn) or 0, 1, -1 do
        local name, isHeader, isCollapsed = row(i)
        if name and isHeader and reopened[name] and not isCollapsed then
          repCache.scanning = true
          try(collapse, i)
          repCache.scanning = false
        end
      end
    end
    return out
  end
end

---------------------------------------------------------------- character sheet
local sheet
do
  local STAT_NAMES = { "str", "agi", "sta", "int", "spi" }
  function sheet()
    local t = {}
    for i, n in ipairs(STAT_NAMES) do
      local base, total = try(UnitStat, "player", i)
      t[n] = total or base
    end
    local b, p, n = try(UnitAttackPower, "player")
    if b then t.ap = b + (p or 0) + (n or 0) end
    local _, armor = try(UnitArmor, "player")
    t.armor = armor
    t.crit = try(GetCritChance)
    t.dodge = try(GetDodgeChance)
    t.health = try(UnitHealthMax, "player")
    t.form = try(GetShapeshiftForm)
    return t
  end
end

---------------------------------------------------------------- spells (known, for trainer reminders)
local function spells()
  local out = {}
  if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookSkillLineInfo and C_SpellBook.GetSpellBookItemInfo then
    local lines = try(C_SpellBook.GetNumSpellBookSkillLines) or 0
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    -- only learned spells: no "future" (not yet learned) entries, no flyouts, no off-spec lines
    local SPELL = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
    for l = 1, lines do
      local li = try(C_SpellBook.GetSpellBookSkillLineInfo, l)
      if type(li) == "table" and not li.offSpecID then
        for i = (li.itemIndexOffset or 0) + 1, (li.itemIndexOffset or 0) + (li.numSpellBookItems or 0) do
          local si = try(C_SpellBook.GetSpellBookItemInfo, i, bank)
          if type(si) == "table" and si.name and not si.isPassive and not si.isOffSpec
            and (not SPELL or si.itemType == nil or si.itemType == SPELL) then
            out[#out + 1] = { id = si.spellID, name = si.name, sub = si.subName, tab = li.name }
          end
        end
      end
    end
  elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
    local tabs = try(GetNumSpellTabs) or 0
    for tab = 1, tabs do
      local tabName, _, offset, num = try(GetSpellTabInfo, tab)
      for i = (offset or 0) + 1, (offset or 0) + (num or 0) do
        local name, sub, id = try(GetSpellBookItemName, i, "spell")
        local kind = GetSpellBookItemInfo and try(GetSpellBookItemInfo, i, "spell")
        if name and kind ~= "FUTURESPELL" then out[#out + 1] = { id = id, name = name, sub = sub, tab = tabName } end
      end
    end
  end
  return out
end

---------------------------------------------------------------- VendorFloor (optional)
-- If Bencepo's VendorFloor is installed, its ledger (account-wide) is read through
-- VendorFloor_Ledger(). Without it nothing changes.
local function vendorFloorLedger()
  if type(VendorFloor_Ledger) ~= "function" then return nil end
  local ok, l = pcall(VendorFloor_Ledger)
  if ok and type(l) == "table" then return l end
  return nil
end

local function flipProfit()
  local l = vendorFloorLedger()
  return l and tonumber(l.profit) or nil
end

---------------------------------------------------------------- sessions (xp and gold per play session)
-- The current session lives in the saved data so a /reload continues it. It ends after
-- 15 minutes without the player being online (the minute clock keeps it alive).
local SESSION_GAP = 900

-- Writes a session into the list. A closed session ends at its last activity.
local function sessionSave(cur, closed)
  if not cur or not cur.start then return end
  local s = store()
  s.sessions = s.sessions or {}
  local stop = closed and (cur.last or cur.start) or time()
  local copperNow = closed and cur.lastCopper or GetMoney() or 0
  local rec = { date = cur.date, minutes = floor(max(0, stop - cur.start) / 60),
    levelStart = cur.level, levelEnd = closed and (cur.lastLevel or cur.level) or UnitLevel("player"),
    xpGained = cur.xpGained or 0, copperDelta = copperNow - (cur.copper or copperNow),
    kills = cur.kills or 0, quests = cur.quests or 0, deaths = cur.deaths or 0, loot = cur.loot or 0 }
  local flip = closed and cur.lastFlip or flipProfit()
  if flip then
    if not cur.flip then cur.flip = flip end
    rec.flipProfit = flip - cur.flip
  end
  local list = s.sessions
  if list[#list] and list[#list].date == rec.date then list[#list] = rec else list[#list + 1] = rec end
  -- older sessions are summed up per month instead of being dropped
  while #list > 30 do archiveSession(s, tremove(list, 1)) end
end

local function sessionExpired(cur)
  return not cur or (time() - (cur.last or 0)) > SESSION_GAP
end

-- The running session; an expired one is saved and a new one started.
local function sessionGet()
  if not xpReady() then return nil end
  local s = store()
  local cur = s.session
  if cur and sessionExpired(cur) then
    sessionSave(cur, true)
    cur = nil
  end
  if not cur then
    local now = time()
    cur = { start = now, last = now, date = date("%Y-%m-%d %H:%M"), level = UnitLevel("player"),
      copper = GetMoney() or 0, xpGained = 0, flip = flipProfit() }
    s.session = cur
  end
  return cur
end

-- Marks activity: keeps the session from expiring and remembers where it stands.
sessionTouch = function()
  local cur = sessionGet()
  if not cur then return nil end
  cur.last = time()
  cur.lastCopper = GetMoney() or cur.lastCopper
  cur.lastLevel = UnitLevel("player") or cur.lastLevel
  cur.lastFlip = flipProfit() or cur.lastFlip
  return cur
end

-- XP gained since the last check, kept apart from the session so no gain is lost when a
-- session starts. A jump over several levels adds the full XP of the levels in between.
local function trackXP()
  if not xpReady() then return end
  local s = store()
  local xp, xpMax, lvl = UnitXP("player") or 0, UnitXPMax("player") or 0, UnitLevel("player") or 0
  local t = s.xpTrack
  local gained = 0
  if t and t.level then
    if lvl > t.level then
      local scale = XP_TABLE[t.level] and (t.max or 0) > 0 and t.max / XP_TABLE[t.level] or 1
      local first = max(0, (t.max or 0) - (t.xp or 0))
      addXP(t.level, "total", first)
      gained = first
      for at = t.level + 1, lvl - 1 do
        local need = xpForLevel(at, scale) or 0
        addXP(at, "total", need)
        gained = gained + need
      end
      addXP(lvl, "total", xp)
      gained = gained + xp
    elseif lvl == t.level and xp > (t.xp or 0) then
      gained = xp - (t.xp or 0)
      addXP(lvl, "total", gained)
    elseif lvl == t.level and xp < (t.xp or 0) and not t.dropSeen then
      -- the XP event can come before the level changes: wait for the level instead of
      -- taking the small value as the new start (a second drop in a row is taken as it is)
      t.dropSeen = true
      return
    end
  end
  s.xpTrack = { xp = xp, max = xpMax, level = lvl }
  if gained > 0 then
    local cur = sessionTouch()
    if cur then cur.xpGained = (cur.xpGained or 0) + gained end
  end
end

---------------------------------------------------------------- bank (only readable while the bank is open)
-- Bank bag IDs: the bank itself plus the bank bags after the character bags (5-10 on
-- Classic clients); the character bank tabs where the client has them.
local function bankBagIDs()
  local B = Enum and Enum.BagIndex
  if B and B.CharacterBankTab_1 then
    local ids = {}
    for i = 1, 6 do
      local id = B["CharacterBankTab_" .. i]
      if id then ids[#ids + 1] = id end
    end
    return ids
  end
  local ids = { BANK_CONTAINER or -1 }
  local first = lastBagID() + 1
  for bag = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do ids[#ids + 1] = bag end
  return ids
end

local bankOpen = false
local function scanBank()
  -- bank contents can only be read while it is open (the scan may run a second late)
  if not bankOpen then return end
  local items, gear, sizes, total = {}, {}, {}, 0
  for _, bag in ipairs(bankBagIDs()) do
    local n = numSlots(bag)
    if n > 0 then
      sizes[#sizes + 1] = { bag = bag, slots = n }
      total = total + n
      for slot = 1, n do
        local id, count, link = slotItem(bag, slot)
        if id then
          items[id] = (items[id] or 0) + (count or 1)
          if link then
            local loc, itemID = gearEquipLoc(link)
            if loc then gear[#gear + 1] = itemRecord(link, count, loc, itemID) end
          end
        end
      end
    end
  end
  if total == 0 then return end
  local s = store()
  local found = 0
  for _ in pairs(items) do found = found + 1 end
  s.bank = { date = date("%Y-%m-%d %H:%M"), sizes = sizes, items = items, gear = gear, kinds = found }
end

---------------------------------------------------------------- pace (XP per hour, time to the next level and the cap)
-- XP per online hour from the last full levels (up to 5) plus the running level.
-- Session XP per hour comes from the current play session.
local function pace(s)
  s = s or store()
  local level = UnitLevel("player") or s.level or 0
  local xp = UnitXP("player") or s.xp or 0
  local xpMax = UnitXPMax("player") or s.xpMax or 0
  local cap = maxLevel()
  local out = { level = level, maxLevel = cap }
  if level >= cap or xpMax == 0 then out.atCap = level >= cap or nil; return out end
  local scale = XP_TABLE[level] and xpMax / XP_TABLE[level] or 1
  local gained, secs, used = 0, 0, 0
  local splits = s.splits or {}
  for i = #splits, 1, -1 do
    local sp = splits[i]
    if used >= 5 then break end
    if sp.dur and sp.dur > 0 and not sp.partial then
      local need = xpForLevel(sp.level - 1, scale)
      if need then gained, secs, used = gained + need, secs + sp.dur, used + 1 end
    end
  end
  local since = s.levelSince
  if since and since.level == level and not since.partial and s.online and since.online then
    local d = s.online - since.online
    if d > 300 then gained, secs = gained + xp, secs + d end
  end
  if secs > 0 and gained > 0 then out.xpPerHour = floor(gained / secs * 3600 + 0.5) end
  out.levelsUsed = used
  local cur = s.session
  if cur and cur.start and (time() - (cur.last or 0)) <= 900 then
    local d = time() - cur.start
    out.sessionMinutes = floor(d / 60)
    if d >= 300 and (cur.xpGained or 0) > 0 then out.sessionXpPerHour = floor(cur.xpGained / d * 3600 + 0.5) end
  end
  local toNext = xpMax - xp
  local toCap = toNext ---@type number?
  -- without XP values for every level up to the cap there is no honest total
  for at = level + 1, cap - 1 do
    local need = xpForLevel(at, scale)
    if not need then toCap = nil; break end
    toCap = (toCap or 0) + need
  end
  out.xpToNext, out.xpToCap = toNext, toCap
  local rate = out.xpPerHour or out.sessionXpPerHour
  if rate and rate > 0 then
    out.secToNext = floor(toNext / rate * 3600 + 0.5)
    out.secToCap = toCap and floor(toCap / rate * 3600 + 0.5) or nil
    out.rateFrom = out.xpPerHour and "levels" or "session"
  end
  return out
end

local function hm(sec)
  if not sec then return "?" end
  local h = floor(sec / 3600)
  local m = floor((sec % 3600) / 60)
  if h > 0 then return h .. " h " .. m .. " min" end
  return m .. " min"
end

-- The last full levels for the bar's level tooltip, newest first: { level, sec }, and their average.
-- Levels Bonanza did not see from the start are left out.
local function lastLevels(s, n)
  local out, sum = {}, 0
  for i = #(s.splits or {}), 1, -1 do
    local sp = s.splits[i]
    if sp.dur and sp.dur > 0 and not sp.partial and sp.level then
      out[#out + 1] = { level = sp.level - 1, sec = sp.dur }
      sum = sum + sp.dur
      if #out >= n then break end
    end
  end
  return out, #out > 0 and sum / #out or nil
end

local function thousands(n)
  n = floor(tonumber(n) or 0)
  local sign = n < 0 and "-" or ""
  local out = tostring(abs(n)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return sign .. (out:gsub("^,", ""))
end

-- Copper as money text: the game's coin icons, or "1,234g 5s 6c" without them.
local function coins(c)
  c = floor(tonumber(c) or 0)
  if GetCoinTextureString then return GetCoinTextureString(c) end
  local g, sv, k = floor(c / 10000), floor((c % 10000) / 100), c % 100
  if g > 0 then return thousands(g) .. "g " .. sv .. "s " .. k .. "c" end
  if sv > 0 then return sv .. "s " .. k .. "c" end
  return k .. "c"
end

---------------------------------------------------------------- snapshot
-- Rarely-changing subsystems are only re-scanned when their events mark them dirty
-- (all start dirty so the initial snapshot captures everything).
local dirty = { quests = true, rep = true, spells = true, prof = true, talents = true, equip = true, bags = true }

-- Returns the character data, or nil and "not ready" while the game has not loaded the
-- character's values yet (a moment after login).
local function snapshot(fromLogout)
  local _, name, realm = charKey()
  if not xpReady() then return nil, "not ready" end
  local s = store()
  s.version = VERSION
  s.ts = time()
  s.date = date("%Y-%m-%d %H:%M")
  s.name, s.realm = name, realm
  s.class = select(2, try(UnitClass, "player"))
  s.race = select(2, try(UnitRace, "player"))
  s.level = UnitLevel("player")
  s.xp = UnitXP("player")
  s.xpMax = UnitXPMax("player")
  s.rested = GetXPExhaustion and GetXPExhaustion() or 0
  s.copper = GetMoney and GetMoney() or 0
  s.zone = GetRealZoneText and GetRealZoneText() or ""
  s.subzone = GetSubZoneText and GetSubZoneText() or ""
  s.hearth = try(GetBindLocation)
  if dirty.bags or not s.bags then
    local lastBag = lastBagID()
    local sizes, items, gear, free = scanBags(0, lastBag)
    s.bags = { backpack = sizes[0], sizes[1], sizes[2], sizes[3], sizes[4] }
    s.reagentBag = lastBag >= 5 and sizes[5] or nil
    s.freeSlots = free
    s.items = items
    s.bagGear = gear
    dirty.bags = anyPartial(gear)
  end
  if dirty.equip or not s.equipped then
    s.equipped = equipped()
    dirty.equip = anyPartial(s.equipped)
  end
  if dirty.prof or not s.professions then
    s.professions = professions()
    dirty.prof = false
  end
  s.questLog = questLog()
  if dirty.quests or not s.completedQuests or not s.libraryBooks then
    s.completedQuests = completedQuests()
    s.libraryBooks = libraryBooks()
    dirty.quests = false
  end
  if dirty.talents or not s.talents then
    s.talents = talents()
    dirty.talents = false
  end
  if dirty.rep or not s.reputation then
    s.reputation = reputation()
    dirty.rep = false
  end
  s.vendorFloor = nil -- read from VendorFloor at export time instead of copying its ledger here
  s.sheet = sheet()
  if dirty.spells or not s.spells then
    s.spells = spells()
    dirty.spells = false
  end
  trackXP()
  if not fromLogout then
    sessionSave(sessionGet())
    clockTick()
  end
  levelInit()
  goldDay(s)
  return s
end

-- A snapshot scans dirty subsystems. Frequent events (looting, selling, money, XP) only
-- mark it as stale; it is then rebuilt at most once a minute by the clock ticker (deferred
-- until combat ends if in combat), and always at logout and when the export opens.
-- Level-ups and zone changes rebuild it two seconds later (one run for a burst of events).
local snapDirty, snapPending = false, false
local function scheduleSnapshot()
  snapDirty = true
end
local function flushSnapshot(force, fromLogout)
  if not (snapDirty or force) then return end
  if not force and (inCombat or (InCombatLockdown and InCombatLockdown())) then
    snapDirty = true
    return
  end
  snapDirty = false
  pcall(snapshot, fromLogout)
end
local function runSnapshotSoon()
  snapPending = false
  if inCombat or (InCombatLockdown and InCombatLockdown()) then
    snapDirty = true
    return
  end
  snapDirty = false
  pcall(snapshot)
end

local function snapshotSoon()
  if snapPending then return end
  snapPending = true
  C_Timer.After(2, runSnapshotSoon)
end

---------------------------------------------------------------- data from older versions
local function migrate()
  local s = store()
  s.api = nil
  -- recipes saved without a profession name (before 1.5.4) are copies of another profession
  if s.recipes then s.recipes[""], s.recipes["?"] = nil, nil end
  -- XP tracking moved out of the session (1.4)
  if not s.xpTrack then
    local cur = s.session
    if cur and cur.lastLevel and cur.lastXP then
      s.xpTrack = { xp = cur.lastXP, max = cur.lastMax, level = cur.lastLevel }
    elseif s.level and s.xp then
      s.xpTrack = { xp = s.xp, max = s.xpMax, level = s.level }
    end
  end
  if s.session then s.session.lastXP, s.session.lastMax = nil, nil end
  -- deaths per level: rebuilt from the death list when it still holds every death
  if not s.deathsByLevel and s.deaths and #s.deaths >= (s.deathCount or 0) then
    s.deathsByLevel = {}
    for _, d in ipairs(s.deaths) do
      local key = tostring(d.level or 0)
      s.deathsByLevel[key] = (s.deathsByLevel[key] or 0) + 1
    end
  end
end

---------------------------------------------------------------- events
eventFrame = CreateFrame("Frame")
local EVENTS = { "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD", "PLAYER_MONEY",
  "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "UPDATE_FACTION",
  "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP", "QUEST_TURNED_IN", "QUEST_ACCEPTED", "CHARACTER_POINTS_CHANGED",
  "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "PLAYER_DEAD",
  "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_SYSTEM", "MERCHANT_SHOW", "MERCHANT_CLOSED",
  "CHAT_MSG_LOOT", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_ALIVE", "PLAYER_UNGHOST",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_CAMPING", "PLAYER_QUITING" }
for _, ev in ipairs(EVENTS) do pcall(eventFrame.RegisterEvent, eventFrame, ev) end
if eventFrame.RegisterUnitEvent then
  if not pcall(eventFrame.RegisterUnitEvent, eventFrame, "PLAYER_XP_UPDATE", "player") then
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_XP_UPDATE")
  end
else
  pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_XP_UPDATE")
end

-- Moving items in the bank and crafting fire these events many times in a row:
-- one scan a second after the first of a burst.
local soonPending = {}
local function soon(fn)
  if soonPending[fn] then return end
  if C_Timer and C_Timer.After then
    soonPending[fn] = true
    C_Timer.After(1, function()
      soonPending[fn] = nil
      pcall(fn)
    end)
  else
    pcall(fn)
  end
end

-- Crafting fires TRADE_SKILL_LIST_UPDATE after every craft, and reading every recipe each time cost
-- 6-21 ms a second after each craft (SpikeSpotter, Dec 25). The list only changes when the window
-- opens, the profession or the number of recipes changes, or a recipe is learned: the same list
-- (profession and count) is read again only after 10 minutes.
local recipesSoon
do
  local RESCAN_AFTER = 600
  local force, lastSig, lastAt = false, nil, nil
  local function sig()
    local T = C_TradeSkillUI
    local ids = T and T.GetAllRecipeIDs and try(T.GetAllRecipeIDs)
    if type(ids) ~= "table" then return nil end
    local info = T.GetBaseProfessionInfo and try(T.GetBaseProfessionInfo)
    local prof = type(info) == "table" and (info.parentProfessionName or info.professionName) or ""
    return tostring(prof) .. "#" .. #ids
  end
  local function run()
    local s, t = sig(), GetTime()
    if not force and s and s == lastSig and lastAt and t - lastAt < RESCAN_AFTER then return end
    if scanRecipes() then force, lastSig, lastAt = false, s, t end
  end
  recipesSoon = function(forced)
    if forced then force = true end
    soon(run)
  end
end

local function onMinuteTick()
  pcall(clockTick)
  flushSnapshot()
end

local function saveLogoutSession()
  local cur = store().session
  if cur and not sessionExpired(cur) then sessionSave(cur, true) end
end

---------------------------------------------------------------- session recap in chat (logout and next login)
-- Chat at the moment of logout is barely seen, so the recap is printed when the logout or
-- quit countdown starts, and at the next login for a session that ended without one
-- (instant logout in an inn or a city). Nothing runs outside those events.
local recap = {}

function recap.on()
  return not (type(BonanzaSettings) == "table" and BonanzaSettings.recap == false)
end

function recap.coins(c)
  c = floor(tonumber(c) or 0)
  return (c < 0 and "-" or "+") .. coins(abs(c))
end

-- Dungeons and raids entered during the session, in the order of the visits.
function recap.dungeons(s, cur)
  local names, seen = {}, {}
  local function add(name)
    if type(name) == "string" and name ~= "" and not seen[name] then seen[name] = true; names[#names + 1] = name end
  end
  for _, d in ipairs(s.dungeons or {}) do
    if type(d.date) == "string" and type(cur.date) == "string" and d.date >= cur.date then add(d.name) end
  end
  local run = s.dungeonRun
  if run and (run.start or 0) >= cur.start then add(run.name) end
  return names
end

-- One line: duration, levels, XP and XP per hour, gold, deaths, kills, quests, dungeons.
-- live: the session is still running (logout countdown); otherwise its saved last values.
function recap.text(cur, live)
  if not cur or not cur.start then return nil end
  local secs = max(0, (live and time() or (cur.last or cur.start)) - cur.start)
  local xp = cur.xpGained or 0
  if secs < 60 and xp == 0 then return nil end
  local from = cur.level or 0
  local to = (live and UnitLevel("player")) or cur.lastLevel or from
  local parts = { hm(secs) }
  parts[#parts + 1] = (to > from) and (L["level %d -> %d"]):format(from, to) or (L["level %d"]):format(to)
  if xp > 0 then
    parts[#parts + 1] = (L["%s XP"]):format(thousands(xp)) .. (secs >= 300 and (" (" .. (L["%s XP/h"]):format(thousands(xp / secs * 3600 + 0.5)) .. ")") or "")
  end
  local money = live and GetMoney() or cur.lastCopper
  if money and cur.copper then parts[#parts + 1] = (L["gold %s"]):format(recap.coins(money - cur.copper)) end
  local deaths = cur.deaths or 0
  parts[#parts + 1] = deaths == 0 and L["no deaths"] or (deaths == 1 and L["%d death"] or L["%d deaths"]):format(deaths)
  if (cur.kills or 0) > 0 then parts[#parts + 1] = (L["%s kills"]):format(thousands(cur.kills)) end
  if (cur.quests or 0) > 0 then parts[#parts + 1] = (cur.quests == 1 and L["%d quest"] or L["%d quests"]):format(cur.quests) end
  local text = tconcat(parts, ", ") .. "."
  local names = recap.dungeons(store(), cur)
  if #names > 0 then text = text .. (L[" Dungeons: %s."]):format(tconcat(names, ", ")) end
  return text
end

-- PLAYER_CAMPING / PLAYER_QUITING: the running session.
function recap.logout()
  if not recap.on() then return end
  pcall(trackXP)
  local cur = store().session
  if not cur or sessionExpired(cur) then return end
  -- both countdown events in a row print once
  if cur.recapAt and time() - cur.recapAt < 30 then return end
  local text = recap.text(cur, true)
  if not text then return end
  print((L["|cff7fbf3fBonanza|r session: %s"]):format(text))
  cur.recapAt = time()
end

-- PLAYER_LOGIN, before the snapshot replaces an ended session: its recap, unless it was
-- printed at logout (a session that went on for more than two minutes after that is shown).
function recap.login()
  if not recap.on() then return end
  local cur = store().session
  if not cur or not cur.start or not sessionExpired(cur) then return end
  if cur.recapAt and (cur.last or 0) <= cur.recapAt + 120 then return end
  local text = recap.text(cur, false)
  cur.recapAt = max(cur.last or 0, time())
  if not text then return end
  local line = (L["|cff7fbf3fBonanza|r Last session (%s): %s"]):format(tostring(cur.date), text)
  -- a moment after login, so it is not lost among the login messages
  if C_Timer and C_Timer.After then C_Timer.After(5, function() print(line) end) else print(line) end
end

local function onQuestTurnedInCount()
  local s = store()
  s.questsByLevel = s.questsByLevel or {}
  local key = tostring(UnitLevel("player") or 0)
  s.questsByLevel[key] = (s.questsByLevel[key] or 0) + 1
  bump("quests")
end

-- Bonanza was called LevelTrail until Dec 2026. WoW keeps saved data per addon folder, so
-- an old LevelTrail folder that is still installed loads its data (it is an
-- optional dependency, so it loads first). On the first login Bonanza copies it over once;
-- from the next login on it tells the player that the LevelTrail folder can be deleted.
local movedThisSession = false
local function moveFromLevelTrail()
  BonanzaSettings = type(BonanzaSettings) == "table" and BonanzaSettings or {}
  local old = rawget(_G, "LevelTrailDB")
  local loaded = C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("LevelTrail")
  if BonanzaSettings.movedFromLevelTrail then
    if loaded and not movedThisSession then
      print(L["|cff7fbf3fBonanza:|r your LevelTrail runs are saved in Bonanza now. You can delete the folder Interface\\AddOns\\LevelTrail."])
    end
    return
  end
  if type(old) ~= "table" then return end
  if type(BonanzaDB) ~= "table" then BonanzaDB = {} end
  local n = 0
  for k, v in pairs(old) do
    local mine = BonanzaDB[k]
    local isChar = type(v) == "table" and k ~= "_minimap"
    if mine == nil then
      BonanzaDB[k] = v
      if isChar then n = n + 1 end
    elseif isChar and type(mine) == "table" then
      -- Bonanza recorded this character before the old data was loaded: both histories count
      BonanzaDB[k] = joinNewer(mine, v)
      n = n + 1
    end
  end
  local oldSet = rawget(_G, "LevelTrailSettings")
  if type(oldSet) == "table" then
    for k, v in pairs(oldSet) do if BonanzaSettings[k] == nil then BonanzaSettings[k] = v end end
  end
  BonanzaSettings.movedFromLevelTrail = time and time() or true
  movedThisSession = true
  print((n == 1 and L["|cff7fbf3fBonanza:|r LevelTrail is now Bonanza. Your runs (%d character) were copied over and are saved at the next logout or /reload."]
    or L["|cff7fbf3fBonanza:|r LevelTrail is now Bonanza. Your runs (%d characters) were copied over and are saved at the next logout or /reload."]):format(n))
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_LOGIN" then
    pcall(moveFromLevelTrail)
    inCombat = (InCombatLockdown and InCombatLockdown()) or false
    dirty.rep = true
    pcall(mergeEmptyRealm)
    pcall(migrate)
    pcall(recap.login)
    pcall(snapshot)
    clockZone = currentZone()
    C_Timer.NewTicker(60, onMinuteTick)
    if onLoginUI then pcall(onLoginUI) end
    pcall(eventFrame.UnregisterEvent, eventFrame, "PLAYER_LOGIN")
  elseif event == "PLAYER_LOGOUT" then
    pcall(clockTick)
    pcall(flightCheck)
    -- the session as of its last activity, in case the values are gone already
    pcall(saveLogoutSession)
    flushSnapshot(true, true)
  elseif event == "PLAYER_CAMPING" or event == "PLAYER_QUITING" then
    pcall(recap.logout)
  elseif event == "PLAYER_REGEN_DISABLED" then
    inCombat = true
    if hudSettings and hudSettings().hideInCombat and hudRefreshShown then pcall(hudRefreshShown) end
  elseif event == "PLAYER_REGEN_ENABLED" then
    inCombat = false
    if hudSettings and hudSettings().hideInCombat and hudRefreshShown then pcall(hudRefreshShown) end
    if snapDirty then flushSnapshot() end
  elseif event == "PLAYER_LEVEL_UP" then
    dirty.spells = true
    dirty.talents = true
    pcall(onLevelUp, ...)
    pcall(trackXP)
    if hudUpdate then pcall(hudUpdate) end
    snapshotSoon()
  elseif event == "QUEST_TURNED_IN" then
    local questID, xpReward = ...
    pcall(addXP, UnitLevel("player"), "quest", xpReward)
    pcall(onQuestTurnedInCount)
    dirty.quests = true
    if BOOK_IDS[questID] then
      -- the completed flag can lag behind the event a moment
      local function report()
        local ok, lb = pcall(libraryBooks)
        if ok and lb then
          print((L["|cff7fbf3fBonanza:|r library book %d of %d handed in (%s)."]):format(lb.count, lb.total, BOOK_IDS[questID]))
        end
      end
      if C_Timer and C_Timer.After then C_Timer.After(1, report) else report() end
    end
    scheduleSnapshot()
  elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
    local n = numberIn(..., KILL_PATTERN)
    if n then
      pcall(addXP, UnitLevel("player"), "kill", n)
      pcall(bump, "kills")
    end
  elseif event == "CHAT_MSG_LOOT" then
    pcall(dungeonLoot, ...)
    local okV, v, id, n = pcall(lootValue, ...)
    if okV and v > 0 then pcall(bump, "loot", v)
    elseif okV and id then pcall(lootQueue, id, n) end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    pcall(lootReceived, ...)
  elseif event == "PLAYER_CONTROL_LOST" or event == "PLAYER_CONTROL_GAINED" then
    -- the taxi flag can lag behind the control event a moment
    soon(flightCheck)
  elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
    pcall(ghostCheck)
    pcall(dungeonCheck)
  elseif event == "CHAT_MSG_SYSTEM" then
    local n = numberIn(..., EXPLORE_PATTERN)
    if n then pcall(addXP, UnitLevel("player"), "explore", n) end
  elseif event == "PLAYER_DEAD" then
    pcall(onDeath)
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    pcall(clockTick)
    pcall(dungeonCheck)
    snapshotSoon()
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- the time before the loading screen belongs to the zone left behind
    pcall(clockTick)
    pcall(dungeonCheck)
    pcall(flightCheck)
    snapshotSoon()
  elseif event == "MERCHANT_SHOW" then
    merchantOpen = true
    repairCost = try(GetRepairAllCost)
    pcall(eventFrame.RegisterEvent, eventFrame, "UPDATE_INVENTORY_DURABILITY")
  elseif event == "MERCHANT_CLOSED" then
    merchantOpen, repairCost = false, nil
    pcall(eventFrame.UnregisterEvent, eventFrame, "UPDATE_INVENTORY_DURABILITY")
  elseif event == "UPDATE_INVENTORY_DURABILITY" then
    pcall(repairCheck)
  elseif event == "PLAYER_XP_UPDATE" then
    pcall(trackXP)
    if hudUpdate then pcall(hudUpdate) end
    scheduleSnapshot()
  elseif event == "BANKFRAME_OPENED" then
    bankOpen = true
    pcall(eventFrame.RegisterEvent, eventFrame, "PLAYERBANKSLOTS_CHANGED")
    pcall(scanBank)
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen = false
    pcall(eventFrame.UnregisterEvent, eventFrame, "PLAYERBANKSLOTS_CHANGED")
  elseif event == "PLAYERBANKSLOTS_CHANGED" then
    if bankOpen then soon(scanBank) end
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "NEW_RECIPE_LEARNED" then
    recipesSoon(event ~= "TRADE_SKILL_LIST_UPDATE")
  elseif event == "BAG_UPDATE_DELAYED" then
    dirty.bags = true
    scheduleSnapshot()
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    dirty.equip = true
    scheduleSnapshot()
  elseif event == "SKILL_LINES_CHANGED" then
    dirty.prof = true
    scheduleSnapshot()
  elseif event == "SPELLS_CHANGED" then
    dirty.spells = true
    scheduleSnapshot()
  elseif event == "UPDATE_FACTION" then
    if not repCache.scanning then
      dirty.rep = true
      scheduleSnapshot()
    end
  elseif event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" or event == "TRAIT_CONFIG_UPDATED" then
    dirty.talents = true
    scheduleSnapshot()
  else
    scheduleSnapshot()
  end
end)

---------------------------------------------------------------- text export (copy and paste into the app)
local enc, buildExport
do
  local ARR_MT = { __arr = true }
  local function A(t) return setmetatable(t or {}, ARR_MT) end

  local function escChar(c)
    if c == '"' then return '\\"'
    elseif c == "\\" then return "\\\\"
    elseif c == "\n" then return "\\n"
    else return format("\\u%04x", c:byte()) end
  end

  enc = function(v, out)
    local t = type(v)
    if t == "nil" then out[#out + 1] = "null"
    elseif t == "boolean" then out[#out + 1] = v and "true" or "false"
    elseif t == "number" then
      if v ~= v or v == math.huge or v == -math.huge then out[#out + 1] = "null"
      elseif v == floor(v) then out[#out + 1] = v == 0 and "0" or format("%.0f", v)
      else out[#out + 1] = (format("%.2f", v):gsub("0+$", ""):gsub("%.$", "")) end
    elseif t == "string" then
      out[#out + 1] = '"' .. v:gsub('[%c"\\]', escChar) .. '"'
    elseif t == "table" then
      local n = #v
      local mt = getmetatable(v)
      local isArr = n > 0 or (mt and mt.__arr) or false
      if isArr then for k in pairs(v) do if type(k) ~= "number" then isArr = false break end end end
      if isArr then
        out[#out + 1] = "["
        for i = 1, n do if i > 1 then out[#out + 1] = "," end enc(v[i], out) end
        out[#out + 1] = "]"
      else
        out[#out + 1] = "{"
        local first = true
        for k, val in pairs(v) do
          if not first then out[#out + 1] = "," end
          first = false
          enc(tostring(k), out) out[#out + 1] = ":" enc(val, out)
        end
        out[#out + 1] = "}"
      end
    else
      out[#out + 1] = "null"
    end
  end

  local STAT = { ITEM_MOD_STRENGTH_SHORT = "str", ITEM_MOD_AGILITY_SHORT = "agi", ITEM_MOD_STAMINA_SHORT = "sta",
    ITEM_MOD_INTELLECT_SHORT = "int", ITEM_MOD_SPIRIT_SHORT = "spi", ITEM_MOD_ATTACK_POWER_SHORT = "ap",
    RESISTANCE0_NAME = "armor", ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "dps" }
  local NOTE = { ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "Defense", ITEM_MOD_FIRE_RESISTANCE_SHORT = "Fire Resistance",
    ITEM_MOD_NATURE_RESISTANCE_SHORT = "Nature Resistance", ITEM_MOD_FROST_RESISTANCE_SHORT = "Frost Resistance",
    ITEM_MOD_SHADOW_RESISTANCE_SHORT = "Shadow Resistance", ITEM_MOD_ARCANE_RESISTANCE_SHORT = "Arcane Resistance",
    ITEM_MOD_MANA_REGENERATION_SHORT = "mana regeneration", ITEM_MOD_SPELL_POWER_SHORT = "spell power",
    ITEM_MOD_HERBALISM_SHORT = "Herbalism", ITEM_MOD_CRIT_RATING_SHORT = "Crit", ITEM_MOD_HIT_RATING_SHORT = "Hit",
    ITEM_MOD_DODGE_RATING_SHORT = "Dodge", ITEM_MOD_HEALTH_REGENERATION_SHORT = "health regeneration" }

  local function gearOut(it)
    local o = { name = it.name, ilvl = it.ilvl, wid = it.id, loc = it.equipLoc }
    local q = tostring(it.link or ""):match("|cnIQ(%d)")
    if q then o.q = tonumber(q) end
    local notes = {}
    for k, v in pairs(it.stats or {}) do
      if STAT[k] then
        o[STAT[k]] = v
      elseif NOTE[k] then
        notes[#notes + 1] = "+" .. tostring(v) .. " " .. NOTE[k]
      elseif not k:match("^RESISTANCE") then
        notes[#notes + 1] = "+" .. tostring(v) .. " " .. k:gsub("ITEM_MOD_", ""):gsub("_SHORT", ""):gsub("_", " "):lower()
      end
    end
    tsort(notes)
    if #notes > 0 then o.note = tconcat(notes, ", ") end
    return o
  end

  local FORM = { [0] = "Caster", [1] = "Bear", [2] = "Aquatic", [3] = "Cat", [4] = "Travel" }
  local function sortZonesByTime(a, b) return (a.time or 0) > (b.time or 0) end

  -- VendorFloor ledger for the export: totals and an array of days, oldest first.
  local function vfOut(l)
    if type(l) ~= "table" then return nil end
    local days, keys = A(), {}
    for k in pairs(l.days or {}) do keys[#keys + 1] = k end
    tsort(keys)
    for _, k in ipairs(keys) do
      local d = l.days[k]
      days[#days + 1] = { d = k, spent = d.spent, sold = d.sold, profit = floor((d.sold or 0) - (d.soldCost or 0)) }
    end
    return { buys = l.buys, spent = l.spent, sold = l.sold, profit = l.profit,
      unsoldUnits = l.unsoldUnits, unsoldValue = l.unsoldValue, days = days }
  end

  -- Same document shapes the app database uses, so the app can import the text directly.
  buildExport = function(s)
    local sheets = {}
    if s.sheet and s.sheet.form ~= nil then
      local sh = { date = s.date }
      for k, v in pairs(s.sheet) do if k ~= "form" then sh[k] = v end end
      sheets[FORM[s.sheet.form] or ("Form " .. tostring(s.sheet.form))] = sh
    end
    local items = {}
    for id, c in pairs(s.items or {}) do items["i" .. id] = c end
    local bagGear = A()
    for _, g in ipairs(s.bagGear or {}) do bagGear[#bagGear + 1] = gearOut(g) end
    local equippedOut = {}
    for slot, it in pairs(s.equipped or {}) do
      if slot ~= "shirt" and slot ~= "tabard" then equippedOut[slot] = gearOut(it) end
    end
    local sessions = A()
    for _, x in ipairs(s.sessions or {}) do sessions[#sessions + 1] = x end
    local talentList = A()
    for _, t in ipairs((s.talents or {}).list or {}) do talentList[#talentList + 1] = { name = t.name, rank = t.rank, max = t.max } end
    local rep = A()
    for _, r in ipairs(s.reputation or {}) do rep[#rep + 1] = r end
    local splits = A()
    for _, x in ipairs(s.splits or {}) do splits[#splits + 1] = x end
    local deaths = A()
    local allDeaths = s.deaths or {}
    for i = max(1, #allDeaths - 19), #allDeaths do deaths[#deaths + 1] = allDeaths[i] end
    local goldDays = A()
    local days = {}
    for d in pairs(s.goldDays or {}) do days[#days + 1] = d end
    tsort(days)
    for _, d in ipairs(days) do goldDays[#goldDays + 1] = { d = d, c = s.goldDays[d] } end
    local months = A()
    local mkeys = {}
    for m in pairs(s.sessionMonths or {}) do mkeys[#mkeys + 1] = m end
    tsort(mkeys)
    for _, m in ipairs(mkeys) do
      local v = s.sessionMonths[m]
      months[#months + 1] = { month = m, sessions = v.sessions, minutes = v.minutes, xp = v.xp, copper = v.copper }
    end
    local zones = A()
    for name, z in pairs(s.zones or {}) do
      zones[#zones + 1] = { zone = name, time = z.time, xp = z.xp, deaths = z.deaths, first = z.first, last = z.last }
    end
    tsort(zones, sortZonesByTime)
    local zoneLevels = A()
    for name, levels in pairs(s.zoneLevels or {}) do
      for lvl, r in pairs(levels) do
        if (r.t or 0) >= 60 or (r.x or 0) > 0 then
          zoneLevels[#zoneLevels + 1] = { zone = name, level = tonumber(lvl), time = r.t, xp = r.x }
        end
      end
    end
    local dungeons = A()
    for _, d in ipairs(s.dungeons or {}) do dungeons[#dungeons + 1] = d end
    local trees = A()
    for _, t in ipairs((s.talents or {}).trees or {}) do trees[#trees + 1] = { name = t.name, points = t.points or 0 } end
    local logDone = 0
    for _, q in ipairs(s.questLog or {}) do if q.complete then logDone = logDone + 1 end end
    local questStats = { completed = #(s.completedQuests or {}), log = #(s.questLog or {}), logComplete = logDone,
      byLevel = s.questsByLevel }
    local char = { name = s.name, realm = s.realm, class = s.class, race = s.race, date = s.date, ts = s.ts,
      addonVersion = s.version, level = s.level, xp = s.xp, xpMax = s.xpMax,
      online = s.online, splits = splits, levelSince = s.levelSince, xpSources = s.xpSources,
      deaths = deaths, deathCount = s.deathCount or #allDeaths, goldDays = goldDays, repairs = s.repairs,
      sessionMonths = months, libraryBooks = s.libraryBooks, zones = zones, pace = pace(s), vendorFloor = vfOut(vendorFloorLedger()),
      deathsByLevel = s.deathsByLevel, firstLevel = s.firstLevel,
      zoneLevels = zoneLevels, dungeons = dungeons, dungeonRun = s.dungeonRun and { name = s.dungeonRun.name, date = s.dungeonRun.date } or nil,
      travel = s.travel, questStats = questStats, talentTrees = trees,
      rested = s.rested, copper = s.copper, zone = s.zone, subzone = s.subzone, hearth = s.hearth,
      bags = A({ s.bags[1] or 0, s.bags[2] or 0, s.bags[3] or 0, s.bags[4] or 0 }), backpack = s.bags.backpack,
      reagentBag = s.reagentBag, freeSlots = s.freeSlots, professions = s.professions, reputation = rep, sheets = sheets,
      sessions = sessions, items = items, bagGear = bagGear, talents = talentList, unspent = s.talents and s.talents.unspent,
      bank = s.bank and { date = s.bank.date, kinds = s.bank.kinds } or nil }
    local log = A()
    for _, q in ipairs(s.questLog or {}) do
      local objs = A()
      for _, o in ipairs(q.objectives or {}) do objs[#objs + 1] = { text = o.text, done = o.done } end
      log[#log + 1] = { id = q.id, title = q.title, level = q.level, complete = q.complete, objectives = objs }
    end
    local known, open = {}, {}
    for prof, r in pairs(s.recipes or {}) do
      known[prof] = A()
      for _, x in ipairs(r.known or {}) do known[prof][#known[prof] + 1] = x.name end
      open[prof] = A()
      -- still gives skill: optimal (0), medium (1) or easy (2); trivial is 3
      for _, x in ipairs(r.unknown or {}) do
        if x.difficulty and x.difficulty < 3 then open[prof][#open[prof] + 1] = x.name end
      end
    end
    local best, order = {}, {}
    for _, sp in ipairs(s.spells or {}) do
      -- "Rank 3", "Rang 3", "Rango 3": the number is the rank in every language
      local r = tonumber((sp.sub or ""):match("(%d+)")) or 0
      if not best[sp.name] then
        best[sp.name] = { name = sp.name, rank = r, tab = sp.tab }
        order[#order + 1] = sp.name
      elseif r > best[sp.name].rank then
        best[sp.name].rank = r
      end
    end
    local completed = A()
    for i, id in ipairs(s.completedQuests or {}) do completed[i] = id end
    local spellList = A()
    for _, n in ipairs(order) do spellList[#spellList + 1] = best[n] end
    return { levelTrail = 4, char = char,
      quests = { date = s.date, log = log, completed = completed },
      recipes = { date = s.date, known = known, inRange = open },
      spells = { date = s.date, spells = spellList },
      equipped = equippedOut }
  end
end

---------------------------------------------------------------- report a bug
-- Addons cannot open a browser: the shared BencepoUI popup holds the issue link, selected for Ctrl+C.
local function showBugReport()
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  if UI and UI.ShowLink then
    UI:ShowLink(nil, L["Report a bug"], BUG_URL, L["Copy with Ctrl+C. No GitHub account? Comment on CurseForge."])
  else
    print((L["|cff7fbf3fBonanza:|r report a bug at %s"]):format(BUG_URL))
  end
end

local exportFrame
local function showExport(text, summary)
  if not exportFrame then
    local UI = LibStub and LibStub("BencepoUI-1.0", true)
    if not (UI and UI.Art) then
      print(L["|cffff5555Bonanza:|r the export window did not load."])
      return
    end
    local db = BonanzaSettings
    local T = UI:Theme({ 0.498, 0.749, 0.247, 1 }, db and db.style, UI:Look(db))
    local win = UI:CreateWindow({ name = "BonanzaFrame", title = TITLE, addon = "Bonanza", compact = true,
      width = 560, height = 380, theme = T, accent = T.accent })
    exportFrame = win
    local top = win.contentTop
    local bug = win:Button(L["Report a bug"], 110, showBugReport, L["Shows the link to the bug reports to copy."])
    bug:SetPoint("TOPRIGHT", -14, top)
    win.info = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    win.info:SetPoint("TOPLEFT", 14, top - 2)
    win.info:SetPoint("RIGHT", bug, "LEFT", -10, 0)
    win.info:SetJustifyH("LEFT")
    win.info:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
    -- the text in a dark well, like the menus' input fields
    local well = CreateFrame("Frame", nil, win, "BackdropTemplate")
    well:SetPoint("TOPLEFT", 12, top - 40)
    well:SetPoint("BOTTOMRIGHT", -12, 12)
    well:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    LibStub("BencepoUI-1.0"):Paint(well, T.well, 1)
    well:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1)
    local scroll = CreateFrame("ScrollFrame", "BonanzaScroll", well, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 8, -6)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetTextColor(T.text[1], T.text[2], T.text[3])
    edit:SetWidth(490)
    edit:SetMaxLetters(0)
    edit:SetScript("OnEscapePressed", function() win:Hide() end)
    -- keep the text unchanged and selected so Ctrl+C always copies everything
    edit:SetScript("OnTextChanged", function(self, user)
      if user and win.text then self:SetText(win.text) self:HighlightText() end
    end)
    edit:SetScript("OnMouseUp", function(self) self:HighlightText() end)
    scroll:SetScrollChild(edit)
    win.edit = edit
  end
  exportFrame.text = text
  exportFrame.info:SetText((summary or "") .. "\n" .. L["Press Ctrl+C, then paste it at bencepo.github.io/leveltrail. Esc closes."])
  exportFrame.edit:SetText(text)
  exportFrame:Show()
  exportFrame.edit:SetFocus()
  exportFrame.edit:HighlightText()
end

---------------------------------------------------------------- tracker window (/trail hud)
-- A small movable window with the running level, XP per hour and the time to the next
-- level and the cap. Whether it is shown and where it sits are kept per character; its
-- look (lines, size, background, lock, hide in combat) is kept for the account.
local hud
-- Since 2.0 the tracker is the Bonanza bar: the same parts side by side (layout "bar") or stacked
-- (layout "list"), with the farming numbers and buttons that replaced the big farm window.
-- short: the caption under the value in the bar; off: off until switched on.
local HUD_LINES = {
  { key = "spotName", label = L["Farm spot and respawn"], short = L["Spot"] },
  { key = "gold", label = L["Gold per hour (farming)"], short = L["gold per hour"] },
  { key = "xp", label = L["XP per hour (farming)"], short = L["XP per hour"] },
  { key = "level", label = L["Level and progress"], short = L["Level"] },
  { key = "next", label = L["Time to the next level"], short = L["next level"] },
  { key = "kills", label = L["Kills per hour"], short = L["kills per hour"] },
  { key = "timer", label = L["Farm session time"], short = L["farming"] },
  { key = "onLevel", label = L["Time on this level"], short = L["on this level"] },
  { key = "session", label = L["Play session"], short = L["play session"] },
  { key = "pace", label = L["Pace (XP per hour, last levels)"], short = L["pace"] },
  { key = "cap", label = L["Time to the level cap"], short = L["to the cap"] },
  { key = "farm", label = L["Farming: gold and XP per hour in one line"], short = L["farming"], off = true },
  { key = "spot", label = L["Farming: respawn at this spot"], short = L["respawn"], off = true },
  { key = "controls", label = L["Buttons: start / stop, loot, spots, rested, menu"], short = "" },
}
local HUD_INFO = {}
for _, l in ipairs(HUD_LINES) do HUD_INFO[l.key] = l end
local HUD_KNOWN = {}
for _, l in ipairs(HUD_LINES) do HUD_KNOWN[l.key] = true end
local HUD_DEFAULTS = { scale = 1, alpha = 0.6, opacity = 1, locked = false, hideInCombat = false, align = "LEFT",
  layout = "bar", lines = {}, order = {}, sizes = {} }
local HUD_ALIGN = { LEFT = true, CENTER = true, RIGHT = true }
local HUD_SIZE_MIN, HUD_SIZE_MAX, HUD_SIZE_DEFAULT = 8, 20, 10 -- font size per line

local hudCfg, normalizedOrder
hudSettings = function()
  if hudCfg and BonanzaSettings and BonanzaSettings.tracker == hudCfg then return hudCfg end
  BonanzaSettings = type(BonanzaSettings) == "table" and BonanzaSettings or {}
  local t = type(BonanzaSettings.tracker) == "table" and BonanzaSettings.tracker or {}
  BonanzaSettings.tracker = t
  for k, v in pairs(HUD_DEFAULTS) do
    if t[k] == nil then t[k] = type(v) == "table" and {} or v end
  end
  -- 2.0: the farm parts come first, so the order starts over once (on/off and sizes stay)
  if not t.v2 then
    t.v2, t.order = true, {}
  end
  hudCfg = t
  return t
end

-- Every line is on unless switched off, so lines added later show up by default.
local function lineOn(key)
  local v = hudSettings().lines[key]
  if v == nil then return not (HUD_INFO[key] and HUD_INFO[key].off) end
  return v
end

-- The lines in the order chosen in the settings; lines added later go to the end.
local function lineOrder()
  local t = hudSettings()
  if normalizedOrder and t.order == normalizedOrder then return normalizedOrder end
  local seen, out = {}, {}
  for _, key in ipairs(t.order) do
    if HUD_KNOWN[key] and not seen[key] then seen[key] = true; out[#out + 1] = key end
  end
  for _, l in ipairs(HUD_LINES) do
    if not seen[l.key] then out[#out + 1] = l.key end
  end
  t.order = out
  normalizedOrder = out
  return out
end

-- Moves a line one place up (-1) or down (1).
local function moveLine(key, dir)
  local order = lineOrder()
  for i, k in ipairs(order) do
    if k == key then
      local j = i + dir
      if order[j] then order[i], order[j] = order[j], order[i] end
      return
    end
  end
end

local function lineSize(key)
  local v = tonumber(hudSettings().sizes[key])
  return v and min(max(v, HUD_SIZE_MIN), HUD_SIZE_MAX) or HUD_SIZE_DEFAULT
end

-- The tracker's lines as { key, text } in the chosen order.
-- all = true for the minimap tooltip, which always shows every line.
local Bar = {} -- the bar layout and the buttons (kept in a table: Bonanza.lua is near Lua's 200 locals)
local hudLineList
do
  local hudByKey, hudListBuf, hudEntryPool, barByKey = {}, {}, {}, {}

  hudLineList = function(all)
    local s = store()
    local p = pace(s)
    wipe(hudByKey)
    wipe(hudListBuf)
    wipe(barByKey)
    local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
    if all or lineOn("level") then
      if p.atCap then
        hudByKey.level = (L["Level %d, the cap"]):format(p.level)
        barByKey.level = tostring(p.level)
      else
        local pct = xpMax > 0 and floor(xp / xpMax * 100) or 0
        hudByKey.level = (L["Level %d  %d%%"]):format(p.level, pct)
        barByKey.level = ("%d  |cff9a9486%d%%|r"):format(p.level, pct)
      end
    end
    local since = s.levelSince
    if (all or lineOn("onLevel")) and since and since.level == p.level and s.online and since.online then
      hudByKey.onLevel = (since.partial and L["On this level: %s (since install)"] or L["On this level: %s"]):format(hm(s.online - since.online))
      barByKey.onLevel = hm(s.online - since.online)
    end
    if all or lineOn("session") then
      if p.sessionXpPerHour then
        hudByKey.session = (L["Session: %s XP/h, %s"]):format(thousands(p.sessionXpPerHour), hm((p.sessionMinutes or 0) * 60))
        barByKey.session = hm((p.sessionMinutes or 0) * 60)
      elseif p.sessionMinutes then
        hudByKey.session = (L["Session: %s"]):format(hm(p.sessionMinutes * 60))
        barByKey.session = hm(p.sessionMinutes * 60)
      end
    end
    if (all or lineOn("pace")) and p.xpPerHour then
      hudByKey.pace = (L["Pace: %s XP/h (last %d levels)"]):format(thousands(p.xpPerHour), p.levelsUsed or 0)
      barByKey.pace = "|cffa98bff" .. thousands(p.xpPerHour) .. "|r"
    end
    if not p.atCap then
      if p.secToNext then
        if all or lineOn("next") then
          hudByKey.next = (L["Next level: %s"]):format(hm(p.secToNext))
          barByKey.next = hm(p.secToNext)
        end
        if all or lineOn("cap") then
          hudByKey.cap = (L["Level %d: %s online"]):format(p.maxLevel, hm(p.secToCap))
          barByKey.cap = hm(p.secToCap)
        end
      elseif all or lineOn("next") then
        hudByKey.next = L["Time to level: after the first full level"]
        barByKey.next = "-"
      end
    end
    local Farm, FarmUI = ns.Farm, ns.FarmUI
    local UIlib = LibStub and LibStub("BencepoUI-1.0", true)
    local r = {} -- the session's rates, read once for all farm parts
    if Farm then
      local okR, rates = pcall(Farm.Rates, Farm.session())
      if okR then r = rates end
    end
    if Farm and FarmUI then
      Bar.hyper = nil
      if all or lineOn("spotName") then
        local _, spot = Farm.CurrentSpot()
        local _, _, zone, sub = Farm.whereAmI()
        local name = spot and (spot.sub ~= nil and spot.sub ~= "" and spot.sub or Farm.SpotMobTitle(spot))
        name = name or (sub ~= "" and sub) or zone
        if name and name ~= "" then
          local resp, nS = Farm.Respawn(spot)
          local hyper = resp and Farm.IsHyper(resp, nS)
          local tail = resp and ((hyper and " |cff5fd39a" or " |cff9a9486") .. floor(resp + 0.5) .. " s|r") or ""
          hudByKey.spotName = (L["Spot: %s"]):format(name .. tail) .. (hyper and L[" |cff5fd39a(hyperspawn)|r"] or "")
          barByKey.spotName = name .. tail
          Bar.hyper = hyper
        end
      end
      if all or lineOn("gold") then
        local v = r.gph and (UIlib and UIlib.Coins and UIlib:Coins(r.gph, 12) or FarmUI.money(r.gph, true)) or "|cff9a9486-|r"
        hudByKey.gold, barByKey.gold = (L["Gold per hour: %s"]):format(v), v
      end
      if (all or lineOn("xp")) and not p.atCap then
        local v = r.xph and ("|cffa98bff" .. FarmUI.num(r.xph) .. "|r") or "|cff9a9486-|r"
        hudByKey.xp, barByKey.xp = (L["XP per hour: %s"]):format(v), v
      end
      if all or lineOn("kills") then
        local v = r.kph and FarmUI.num(r.kph) or "-"
        hudByKey.kills, barByKey.kills = (L["Kills per hour: %s"]):format(v), v
      end
      if all or lineOn("timer") then
        local ses = Farm.session()
        local on = ses.running == true
        local v = (on and "|cff5fd39a" or "|cff9a9486") .. hm(ses.active or 0) .. "|r" .. (on and "" or L[" |cff9a9486stopped|r"])
        hudByKey.timer, barByKey.timer = (L["Farming: %s"]):format(v), v
      end
    end
    if not all and lineOn("controls") then hudByKey.controls, barByKey.controls = "", "" end
    if Farm and (all or lineOn("farm")) then
      if r.gph and p.atCap then
        hudByKey.farm = (L["Farming: %s"]):format(ns.FarmUI.money(r.gph, true) .. "/h")
      elseif r.gph then
        hudByKey.farm = (L["Farming: %s/h, %s XP/h"]):format(ns.FarmUI.money(r.gph, true), ns.FarmUI.num(r.xph))
      end
    end
    if Farm and (all or lineOn("spot")) then
      local _, spot = Farm.CurrentSpot()
      local resp, nS = Farm.Respawn(spot)
      if resp then
        hudByKey.spot = (L["Respawn here: %s"]):format(ns.FarmUI.respawnText(resp, nS))
        barByKey.spot = floor(resp + 0.5) .. " s"
      end
    end
    local n = 0
    for _, key in ipairs(lineOrder()) do
      local text = hudByKey[key]
      if text then
        n = n + 1
        local e = hudEntryPool[n]
        if not e then
          e = {}
          hudEntryPool[n] = e
        end
        e.key, e.text = key, text
        e.value = barByKey[key] or text:match("^[^:|]+:%s*(.*)$") or text
        hudListBuf[n] = e
      end
    end
    return hudListBuf
  end
end

-- One text per line, stacked in the chosen order, each in its own size.
local HUD_GAP = 2
local HUD_EMPTY_LINES = { { key = "none", text = L["Bonanza: no lines chosen"], value = L["Bonanza: no parts chosen"] } }
local changedLayout = false

-- The buttons part: Start / Stop, loot, spots, menu as small round buttons.
function Bar.controls()
  if hud.controls then return hud.controls end
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  local T = hud.T or (UI and UI:Theme({ 0.498, 0.749, 0.247, 1 }, nil)) or {}
  local art = "Interface\\AddOns\\Bonanza\\Libs\\BencepoUI\\art\\"
  local f = CreateFrame("Frame", nil, hud)
  f:SetSize(5 * 22 + 4 * 6, 22)
  local function button(i, icon, title, tip, onClick)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(22, 22)
    b:SetPoint("LEFT", (i - 1) * 28, 0)
    b.ring = b:CreateTexture(nil, "BORDER")
    b.ring:SetTexture(art .. "ring")
    b.ring:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(art .. icon)
    b.icon:SetSize(12, 12)
    b.icon:SetPoint("CENTER")
    -- thin ring and icon, no disc (BencepoUI 25, like the menus' round buttons): the accent colour
    -- under the mouse and while active (Start while stopped)
    function b:Look(hover)
      local lit = hover or (self.active and self.active())
      local a, l, m = T.accent or { 0.5, 0.75, 0.25 }, T.line or { 0.3, 0.3, 0.3 }, T.muted or { 0.6, 0.6, 0.6 }
      local c = lit and a or l
      self.ring:SetVertexColor(c[1], c[2], c[3], 1)
      c = lit and a or m
      self.icon:SetVertexColor(c[1], c[2], c[3], 1)
    end
    b:SetScript("OnClick", function(self) onClick() self:Look(true) Bar.refreshControls() end)
    b:SetScript("OnEnter", function(self)
      self:Look(true)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(type(title) == "function" and title() or title)
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self) self:Look(false) GameTooltip:Hide() end)
    b:Look(false)
    return b
  end
  local Farm, FarmUI = ns.Farm, ns.FarmUI
  f.play = button(1, "play", function() return Farm.Running() and L["Stop farming"] or L["Start farming"] end,
    L["A farming session counts gold, XP, loot and kills. Spots measure all the time."], function()
      if Farm.Running() then Farm.StopSession() else Farm.StartSession() end
    end)
  f.play.active = function() return not Farm.Running() end
  button(2, "bag", L["Loot"], L["The loot and the mobs of this session, in a window of their own."], function() FarmUI.ToggleLoot() end)
  button(3, "map", L["Spots"], L["Farm spots for your level: respawn, gold and XP per hour. Click a spot: map pin."],
    function() FarmUI.ToggleSpots() end)
  button(4, "hourglass", L["Rested"], L["Rested XP of all your characters and when each is full."], function() ns.Rested.Toggle() end)
  button(5, "gear", L["Settings"], L["Opens the Bonanza menu: the bar's parts, layout and look."], function() FarmUI.OpenMenu() end)
  hud.controls = f
  return f
end

function Bar.refreshControls()
  local f = hud and hud.controls
  if not f then return end
  f.play.icon:SetTexture("Interface\\AddOns\\Bonanza\\Libs\\BencepoUI\\art\\" .. (ns.Farm.Running() and "pause" or "play"))
  f.play:Look(f.play:IsMouseOver())
end

-- Side by side, centred on the bar's anchor: the logo, then per part its value (in the part's
-- size) over a symbol and a small caption, both centred, thin fading lines between the parts.
Bar.ART = "Interface\\AddOns\\Bonanza\\Libs\\BencepoUI\\art\\"
Bar.ICON = { -- symbol and its colour per part (nil: the muted colour)
  spotName = { "map" }, gold = { "coin", { 0.929, 0.737, 0.349 } }, xp = { "star", { 0.663, 0.545, 1 } },
  level = { "levelup", { 0.663, 0.545, 1 } }, next = { "hourglass" }, kills = { "skull" }, timer = { "clock" },
  onLevel = { "clock" }, session = { "play" }, pace = { "chart" }, cap = { "star" }, farm = { "coin" }, spot = { "clock" },
}

function Bar.logo()
  if hud.logo then return hud.logo end
  local f = CreateFrame("Button", nil, hud)
  f:SetSize(30, 30)
  local T = hud.T
  local a = T and T.accent or { 0.498, 0.749, 0.247 }
  f.glow = f:CreateTexture(nil, "BACKGROUND")
  f.glow:SetTexture(Bar.ART .. "glow")
  f.glow:SetBlendMode("ADD")
  f.glow:SetSize(64, 64)
  f.glow:SetPoint("CENTER")
  f.glow:SetVertexColor(a[1], a[2], a[3], 0.35)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  -- the round radar alone (transparent outside the gold ring), so no dark square corners show
  -- on a bright background colour
  f.icon:SetTexture("Interface\\AddOns\\Bonanza\\Icons\\logo_small")
  f.icon:SetAllPoints()
  f:SetScript("OnClick", function() if ns.FarmUI then ns.FarmUI.OpenMenu() end end)
  f:SetScript("OnEnter", function(self)
    self.glow:SetVertexColor(a[1], a[2], a[3], 0.6)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Bonanza")
    GameTooltip:AddLine(L["Click: settings. Drag the bar to move it; the game's Edit Mode moves it too."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function(self)
    self.glow:SetVertexColor(a[1], a[2], a[3], 0.35)
    GameTooltip:Hide()
  end)
  f:RegisterForDrag("LeftButton")
  -- dragging the logo drags the bar (the bar's own drag scripts keep its place)
  f:SetScript("OnDragStart", function()
    local fn = hud:GetScript("OnDragStart")
    if fn and not hudSettings().locked then fn(hud) end
  end)
  f:SetScript("OnDragStop", function()
    local fn = hud:GetScript("OnDragStop")
    if fn then fn(hud) end
  end)
  hud.logo = f
  return f
end

-- Readable on any background: with a faint or no background the texts get an outline and the
-- symbols a dark backing.
function Bar.faint()
  local bg = hud.T and hud.T.bg
  return (tonumber(hudSettings().alpha) or 1) < 0.35 or (bg and bg.op == 0) or false
end
function Bar.flags()
  return Bar.faint() and "OUTLINE" or hud.fontFlags
end

-- Fixed part widths: each part reserves the width of its widest usual value, so the bar keeps
-- its size while the numbers change (other UIs are laid out around it). A value wider than its
-- slot is drawn in a smaller font instead of making the bar grow.
Bar.SAMPLE = {
  gold = function()
    local UIlib = LibStub and LibStub("BencepoUI-1.0", true)
    return UIlib and UIlib.Coins and UIlib:Coins(9999999, 12) or "999g 99s 99c"
  end,
  xp = function() return ns.FarmUI and ns.FarmUI.num(999999) or "999.9k" end,
  kills = function() return ns.FarmUI and ns.FarmUI.num(9999) or "9999" end,
  level = function() return "60  100%" end,
  next = function() return hm(359940) end,
  onLevel = function() return hm(359940) end,
  session = function() return hm(359940) end,
  cap = function() return hm(3599940) end,
  pace = function() return ns.FarmUI and ns.FarmUI.num(999999) or "999.9k" end,
  timer = function() return hm(35940) .. L[" stopped"] end,
  spot = function() return "999 s" end,
}
Bar.SPOT_W = 160 -- the farm spot's name gets a fixed width; longer names are cut with "..."
function Bar.slot(key, font, size)
  local cache = hud.slotCache or {}
  hud.slotCache = cache
  local id = key .. "|" .. tostring(font) .. "|" .. size
  if cache[id] then return cache[id] end
  if key == "spotName" then cache[id] = Bar.SPOT_W return Bar.SPOT_W end
  local f = Bar.SAMPLE[key]
  if not f then return nil end
  if not hud.meter then
    hud.meter = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    hud.meter:Hide()
  end
  if font then hud.meter:SetFont(font, size, "") end
  local ok, text = pcall(f)
  hud.meter:SetText(ok and text or "")
  local w = math.ceil((hud.meter:GetStringWidth() or 0) + 2)
  cache[id] = w
  return w
end

-- Added to the tooltip of the level and the next level part: how long the last levels took. Nothing at the level cap.
function Bar.levelTip(tip)
  if (UnitLevel("player") or 0) >= maxLevel() then return end
  local list, avg = lastLevels(store(), 5)
  if not avg then return end
  tip:AddLine(" ")
  tip:AddLine(L["Last levels"])
  for _, e in ipairs(list) do tip:AddDoubleLine((L["Level %d"]):format(e.level), hm(e.sec), 1, 1, 1, 1, 1, 1) end
  if #list > 1 then tip:AddDoubleLine(L["Average"], hm(avg), 0.7, 0.7, 0.7, 1, 1, 1) end
end

function Bar.draw(lines)
  hud.cells = hud.cells or {}
  local faint = Bar.faint()
  for _, fs in ipairs(hud.rows) do fs:Hide() end
  hud.rowCount = 0
  local font = hud.font
  local T = hud.T
  local muted = T and T.muted or { 0.6, 0.6, 0.6 }
  local line = T and T.line or { 0.3, 0.3, 0.3 }
  local logo = Bar.logo()
  logo:ClearAllPoints()
  logo:SetPoint("LEFT", hud, "LEFT", 10, 0)
  logo:Show()
  local x, height = 10 + 30 + 18, 30
  local n = 0
  for i, l in ipairs(lines) do
    n = i
    local c = hud.cells[i]
    if not c then
      c = CreateFrame("Frame", nil, hud)
      -- the row: symbol and value, centred in the part
      c.row = CreateFrame("Frame", nil, c)
      c.row:SetPoint("TOP", c, "TOP", 0, 0)
      c.icon = c.row:CreateTexture(nil, "ARTWORK")
      c.icon:SetPoint("LEFT")
      c.glow = c.row:CreateTexture(nil, "BACKGROUND")
      c.glow:SetTexture(Bar.ART .. "glow")
      c.glow:SetBlendMode("ADD")
      c.glow:SetPoint("CENTER", c.icon, "CENTER")
      c.value = c.row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      c.value:SetJustifyH("LEFT")
      c.value:SetWordWrap(false)
      c.cap = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      c.cap:SetPoint("TOP", c.row, "BOTTOM", 0, -3)
      c.cap:SetJustifyH("CENTER")
      -- hover: the full name and the full line
      c:SetScript("OnEnter", function(self)
        if not self.tipTitle then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(self.tipTitle)
        if self.tipText and self.tipText ~= "" then GameTooltip:AddLine(self.tipText, 1, 1, 1, true) end
        if self.tipKey == "level" or self.tipKey == "next" then Bar.levelTip(GameTooltip) end
        GameTooltip:Show()
      end)
      c:SetScript("OnLeave", function() GameTooltip:Hide() end)
      c.sep = hud:CreateTexture(nil, "ARTWORK")
      c.sep:SetWidth(1)
      c.sep:SetTexture("Interface\\Buttons\\WHITE8x8")
      c.bar = c:CreateTexture(nil, "ARTWORK")
      c.bar:SetHeight(3)
      c.barBg = c:CreateTexture(nil, "BORDER")
      c.barBg:SetHeight(3)
      hud.cells[i] = c
    end
    -- the line between two parts fades out to both ends (set again only when the colour changes:
    -- the bar is drawn every second)
    if c.sepColor ~= line then
      c.sepColor = line
      if c.sep.SetGradient and CreateColor then
        pcall(c.sep.SetGradient, c.sep, "VERTICAL", CreateColor(line[1], line[2], line[3], 0.2), CreateColor(line[1], line[2], line[3], 1))
      else
        c.sep:SetVertexColor(line[1], line[2], line[3], 1)
      end
    end
    c.cap:SetTextColor(muted[1], muted[2], muted[3])
    local w, h
    c.tipTitle, c.tipText, c.tipKey = nil, nil, l.key
    local locked = hudSettings().locked
    c:EnableMouse(not locked and l.key ~= "controls")
    -- a locked bar lets clicks through; the parts with the last levels still answer to pointing
    if locked and (l.key == "level" or l.key == "next") and c.SetMouseMotionEnabled then
      c:SetMouseMotionEnabled(true)
    end
    if l.key == "controls" then
      c.row:Hide()
      c.cap:Hide()
      c.bar:Hide()
      c.barBg:Hide()
      local ctl = Bar.controls()
      ctl:ClearAllPoints()
      ctl:SetPoint("CENTER", c, "CENTER", 0, 0)
      ctl:Show()
      w, h = ctl:GetWidth(), 30
    else
      c.row:Show()
      local size = lineSize(l.key) + 3
      if font then c.value:SetFont(font, size, Bar.flags()) end
      if faint then
        local cf, cs = c.cap:GetFont()
        if cf then c.cap:SetFont(cf, cs, "OUTLINE") end
      elseif c.capFlagsSet then
        c.cap:SetFontObject("GameFontDisableSmall")
      end
      c.capFlagsSet = faint
      c.value:SetWidth(0)
      c.value:SetText(l.value or l.text)
      local info = HUD_INFO[l.key]
      c.tipTitle, c.tipText = info and info.label or l.key, l.text
      -- the symbol in front of the value, as large as the text, in the part's colour
      local ic = Bar.ICON[l.key]
      local col = ic and ic[2] or muted
      local name = ic and ic[1]
      if l.key == "timer" and ns.Farm and ns.Farm.Running() then col = { 0.373, 0.827, 0.604 } end
      if l.key == "spotName" and Bar.hyper then name, col = "flame", { 0.373, 0.827, 0.604 } end
      local isize = floor(size * 1.15 + 0.5)
      c.icon:SetSize(isize, isize)
      c.icon:SetShown(name ~= nil)
      c.glow:SetShown(name ~= nil and ic and ic[2] ~= nil or (l.key == "spotName" and Bar.hyper) or false)
      -- a dark backing behind the symbol when the background is faint
      if not c.back then
        c.back = c.row:CreateTexture(nil, "BACKGROUND", nil, -1)
        c.back:SetTexture(Bar.ART .. "glow")
        c.back:SetPoint("CENTER", c.icon, "CENTER")
      end
      c.back:SetSize(isize * 2.2, isize * 2.2)
      c.back:SetVertexColor(0, 0, 0, 0.7)
      c.back:SetShown(faint and name ~= nil)
      c.glow:SetSize(isize * 3, isize * 3)
      if name then
        c.icon:SetTexture(Bar.ART .. name)
        c.icon:SetVertexColor(col[1], col[2], col[3], 1)
        c.glow:SetVertexColor(col[1], col[2], col[3], 0.18)
      end
      c.value:ClearAllPoints()
      if name then c.value:SetPoint("LEFT", c.icon, "RIGHT", 5, 0) else c.value:SetPoint("LEFT") end
      local vw = c.value:GetStringWidth() or 0
      local slotW = Bar.slot(l.key, font, size)
      if slotW and vw > slotW then
        -- too wide for its slot: a smaller font first, then cut
        local fs = size
        while vw > slotW and fs > max(7, size - 5) and font do
          fs = fs - 1
          c.value:SetFont(font, fs, Bar.flags())
          vw = c.value:GetStringWidth() or 0
        end
        if vw > slotW then
          vw = slotW
          c.value:SetWidth(vw)
        end
      end
      local rowW = vw + (name and isize + 5 or 0)
      local slotRowW = slotW and (slotW + (name and isize + 5 or 0)) or rowW
      local vh = c.value:GetStringHeight() or 12
      c.row:SetSize(rowW, max(vh, isize))
      -- the small caption under the row: optional (settings), the name is on hover anyway
      local capOn = hudSettings().captions == true
      c.cap:SetShown(capOn)
      c.cap:SetText(info and info.short or "")
      w = max(slotRowW, capOn and (c.cap:GetStringWidth() or 0) or 0)
      h = max(vh, isize) + (capOn and (3 + 11) or 0)
      -- the level part: a thin bar to the next level under the caption
      local showBar = l.key == "level"
      c.bar:SetShown(showBar)
      c.barBg:SetShown(showBar)
      if showBar then
        w = max(w, 72)
        local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
        local pct = xpMax > 0 and min(1, xp / xpMax) or 0
        c.barBg:ClearAllPoints()
        c.barBg:SetPoint("TOP", c.cap:IsShown() and c.cap or c.row, "BOTTOM", 0, -4)
        c.barBg:SetWidth(w)
        c.barBg:SetColorTexture(0, 0, 0, 0.55)
        c.bar:ClearAllPoints()
        c.bar:SetPoint("LEFT", c.barBg, "LEFT")
        c.bar:SetWidth(max(1, w * pct))
        if not c.barPainted then
          c.barPainted = true
          if c.bar.SetGradient and CreateColor then
            c.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
            pcall(c.bar.SetGradient, c.bar, "HORIZONTAL", CreateColor(0.478, 0.373, 0.878, 1), CreateColor(0.663, 0.545, 1, 1))
          else
            c.bar:SetColorTexture(0.663, 0.545, 1, 1)
          end
        end
        h = h + 7
      end
    end
    c:SetSize(w, h)
    c:ClearAllPoints()
    c:SetPoint("LEFT", hud, "LEFT", x, 0)
    c:Show()
    c.sep:ClearAllPoints()
    c.sep:SetPoint("TOP", hud, "TOPLEFT", x - 10, -9)
    c.sep:SetPoint("BOTTOM", hud, "BOTTOMLEFT", x - 10, 9)
    c.sep:Show()
    x = x + w + 20
    height = max(height, h)
  end
  for i = n + 1, #hud.cells do
    hud.cells[i]:Hide()
    hud.cells[i].sep:Hide()
  end
  if hud.controls and not hud.controlsInBar then hud.controls:Hide() end
  hud:SetSize(x - 8, height + 20)
  hud.isBar = true
end

hudUpdate = function()
  if not (hud and hud:IsShown()) then return end
  local ok, lines = pcall(hudLineList)
  if not ok then lines = { { key = "error", text = "Bonanza: " .. tostring(lines), value = "Bonanza: " .. tostring(lines) } }
  elseif #lines == 0 then lines = HUD_EMPTY_LINES end
  local t = hudSettings()
  local hasControls = false
  for _, l in ipairs(lines) do if l.key == "controls" then hasControls = true end end
  hud.controlsInBar = hasControls
  if hud.controls then hud.controls:SetShown(hasControls) end
  if hasControls then Bar.refreshControls() end
  if t.layout == "bar" then
    Bar.draw(lines)
    if hasControls then Bar.refreshControls() end
    return
  end
  -- the list: one text per part; the buttons as a row at the bottom
  if hud.logo then hud.logo:Hide() end
  if hud.isBar then
    hud.isBar = nil
    for _, c in ipairs(hud.cells or {}) do c:Hide() c.sep:Hide() end
    hud:SetWidth(230)
    wipe(hud.rowText)
    changedLayout = true
  end
  if hasControls then
    local rest = {}
    for _, l in ipairs(lines) do if l.key ~= "controls" then rest[#rest + 1] = l end end
    lines = rest
  end
  local align = HUD_ALIGN[t.align] and t.align or "LEFT"
  local font = hud.font
  local prevCount = hud.rowCount or 0
  local n = #lines
  local changed = n ~= prevCount or changedLayout
  changedLayout = false
  for i = 1, n do
    local l = lines[i]
    local fs = hud.rows[i]
    if not fs then
      fs = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      if i > 1 then
        fs:SetPoint("TOPLEFT", hud.rows[i - 1], "BOTTOMLEFT", 0, -HUD_GAP)
        fs:SetPoint("TOPRIGHT", hud.rows[i - 1], "BOTTOMRIGHT", 0, -HUD_GAP)
      else
        fs:SetPoint("TOPLEFT", 8, -8)
        fs:SetPoint("TOPRIGHT", -8, -8)
      end
      hud.rows[i] = fs
      changed = true
    end
    local size = lineSize(l.key)
    local flags = Bar.flags()
    hud.rowFlags = hud.rowFlags or {}
    if font and (hud.rowSize[i] ~= size or hud.rowFlags[i] ~= flags) then
      hud.rowFlags[i] = flags
      fs:SetFont(font, size, flags)
      hud.rowSize[i] = size
      changed = true
    end
    if hud.rowAlign[i] ~= align then
      fs:SetJustifyH(align)
      hud.rowAlign[i] = align
    end
    if hud.rowText[i] ~= l.text then
      local shown = l.text
      if hud.T then
        -- "Label: value": the label in the menus' muted colour, the value bright
        local m = hud.T.muted
        local lab, rest = shown:match("^([^:|]+:)(.*)$")
        if lab then shown = ("|cff%02x%02x%02x%s|r%s"):format(m[1] * 255, m[2] * 255, m[3] * 255, lab, rest) end
      end
      fs:SetText(shown)
      hud.rowText[i] = l.text
      changed = true
    end
    fs:Show()
  end
  if n < prevCount then
    for i = n + 1, prevCount do hud.rows[i]:Hide() end
  end
  hud.rowCount = n
  local ctl = hasControls and Bar.controls()
  if ctl then
    ctl:ClearAllPoints()
    if n > 0 then ctl:SetPoint("TOPLEFT", hud.rows[n], "BOTTOMLEFT", 0, -6) else ctl:SetPoint("TOPLEFT", 8, -8) end
    ctl:Show()
    Bar.refreshControls()
  end
  if changed or ctl ~= hud.lastCtl then
    hud.lastCtl = ctl
    local height = 16
    for i = 1, n do
      height = height + hud.rows[i]:GetStringHeight() + (i > 1 and HUD_GAP or 0)
    end
    if ctl then height = height + 28 end
    hud:SetHeight(height)
  end
end

local editMode = false -- the game's Edit Mode is open: the tracker shows and moves there

local function hudApplyLook()
  if not hud then return end
  local t = hudSettings()
  hud:SetScale(t.scale)
  if hud.SetBackdropColor then
    if hud.T then
      -- the logo look: the menus' dark colour, a thin line, the green fading along the top
      local T = hud.T
      LibStub("BencepoUI-1.0"):Paint(hud, T.bg, t.alpha)
      hud:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], t.alpha > 0 and 1 or 0)
    else
      hud:SetBackdropColor(0, 0, 0, t.alpha)
      hud:SetBackdropBorderColor(1, 1, 1, t.alpha > 0 and 1 or 0)
    end
  end
  if hud.topLine then hud.topLine:SetShown(t.alpha > 0) end
  local o = tonumber(t.opacity) or 1
  if editMode or o >= 1 then
    hud.over = true
    hud:SetAlpha(1)
  else
    hud.over = nil -- the opacity is set again on the next hover check
  end
  -- locked: clicks go through to the game world (Edit Mode can always move it: its mover lies on top)
  hud:EnableMouse(not t.locked)
  hudUpdate()
end

-- Shown when the character wants it and it is not hidden for combat, and always in Edit Mode.
hudRefreshShown = function()
  local st = store().hud
  -- shown unless switched off (the bar replaced the farm window, which was open by default)
  local want = editMode or (not (st and st.shown == false) and not (inCombat and hudSettings().hideInCombat))
  if want then
    if not hud then return end
    hud:Show()
    hudUpdate()
  elseif hud then
    hud:Hide()
  end
end

local function hudSavePosition()
  local point, _, rel, x, y = hud:GetPoint()
  local st = store()
  st.hud = st.hud or {}
  st.hud.point, st.hud.rel, st.hud.x, st.hud.y = point, rel, x, y
end

-- The tracker is held at one edge, so it grows and shrinks from the other one when lines
-- change: edge (the one it snapped to in Edit Mode), else the edge nearer the screen's border
-- (lower half: its bottom edge, upper half: its top edge).
local function hudPlace(edge)
  local l, r, b, t = hud:GetLeft(), hud:GetRight(), hud:GetBottom(), hud:GetTop()
  if not (l and r and b and t) then return end
  if edge ~= "TOP" and edge ~= "BOTTOM" then
    local mid = UIParent:GetHeight() * UIParent:GetEffectiveScale() / hud:GetEffectiveScale() / 2
    edge = (b + t) / 2 < mid and "BOTTOM" or "TOP"
  end
  hud:ClearAllPoints()
  hud:SetPoint(edge, UIParent, "BOTTOMLEFT", (l + r) / 2, edge == "BOTTOM" and b or t)
  hudSavePosition()
end

local function hudCreate()
  if hud then return hud end
  local win = CreateFrame("Frame", "BonanzaTracker", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  win:SetSize(230, 80)
  win:SetPoint("TOP", UIParent, "TOP", 0, -40)
  win:SetFrameStrata("MEDIUM")
  win:SetClampedToScreen(true)
  win:SetMovable(true)
  win:EnableMouse(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    hud = self
    -- with Edit Mode's Snap on it snaps like in Edit Mode (grid, screen, other frames)
    local UI = LibStub and LibStub("BencepoUI-1.0", true)
    hudPlace(UI and UI.Snap and UI:Snap(self) or nil)
  end)
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  local style = BonanzaSettings and BonanzaSettings.style
  if win.SetBackdrop and UI and UI.Theme and style ~= "blizzard" then
    -- the look of the Bonanza menu (Appearance "Blizzard" keeps the game's tooltip look)
    win.T = UI:Theme({ 0.498, 0.749, 0.247, 1 }, style, UI:Look(BonanzaSettings))
    win:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    local line = win:CreateTexture(nil, "ARTWORK")
    line:SetTexture("Interface\\Buttons\\WHITE8x8")
    line:SetPoint("TOPLEFT", 1, -1)
    line:SetPoint("TOPRIGHT", -1, -1)
    line:SetHeight(2)
    local a = win.T.accent
    if line.SetGradient and CreateColor then
      pcall(line.SetGradient, line, "HORIZONTAL", CreateColor(a[1], a[2], a[3], 0.9), CreateColor(a[1], a[2], a[3], 0.1))
    else
      line:SetVertexColor(a[1], a[2], a[3], 0.7)
    end
    win.topLine = line
  elseif win.SetBackdrop then
    win:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    win:SetBackdropColor(0, 0, 0, 0.6)
  end
  win.rows, win.rowText, win.rowSize, win.rowAlign, win.rowCount = {}, {}, {}, {}, 0
  -- the tracker's font; each line sets only its own size
  if GameFontHighlightSmall and GameFontHighlightSmall.GetFont then
    local path, _, flags = GameFontHighlightSmall:GetFont()
    win.font, win.fontFlags = path, flags
  end
  local st = store().hud
  if st and st.point then
    win:ClearAllPoints()
    win:SetPoint(st.point, UIParent, st.rel or st.point, st.x or 0, st.y or 0)
  end
  local acc, accOver = 0, 0
  -- the whole window (text too) at its opacity, fully visible while the mouse is over it
  -- (also when locked: IsMouseOver needs no mouse input) and in Edit Mode
  win:SetScript("OnUpdate", function(self, elapsed)
    acc = acc + elapsed
    if acc >= 1 then acc = 0; hudUpdate() end
    if editMode then return end
    local o = tonumber(hudSettings().opacity) or 1
    if o >= 1 then return end
    accOver = accOver + elapsed
    if accOver >= 0.1 then
      accOver = 0
      local over = self:IsMouseOver()
      if over ~= self.over then
        self.over = over
        self:SetAlpha(over and 1 or max(o, 0))
      end
    end
  end)
  hud = win
  hudApplyLook()
  -- a position saved before 1.5.5 hangs from the top: hold it at its nearer edge instead
  if C_Timer and C_Timer.After then
    C_Timer.After(0, function() if hud and hud:IsShown() then pcall(hudPlace) end end)
  end
  return win
end

local function hudShow(show)
  local st = store()
  st.hud = st.hud or {}
  st.hud.shown = show and true or false
  if show then hudCreate() end
  hudRefreshShown()
end

local function hudResetPosition()
  local st = store()
  st.hud = st.hud or {}
  st.hud.point, st.hud.rel, st.hud.x, st.hud.y = nil, nil, nil, nil
  if hud then
    hud:ClearAllPoints()
    hud:SetPoint("TOP", UIParent, "TOP", 0, -40)
  end
end

---------------------------------------------------------------- options window (/trail options)
-- Its own window, dragged anywhere and left open while playing, so every change shows at once.
local minimapShown, setMinimapShown -- defined with the minimap button below
local optionsWin
local function showOptions()
  if optionsWin then optionsWin:Toggle(); return end
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not UI then
    print(L["|cffff5555Bonanza:|r the options window did not load. /bz still turns the bar on and off."])
    return
  end
  local t = hudSettings()
  local db = BonanzaSettings
  -- colours of the logo family with Bonanza's green; the player's style (Appearance) on top
  local ACCENT = { 0.498, 0.749, 0.247, 1 }
  local THEME = UI:ApplyStyle({ accent = ACCENT }, db.style, UI:Look(db))
  local win = UI:CreateWindow({ name = "BonanzaOptions", solid = true, title = "Bonanza", addon = "Bonanza",
    width = 540, height = 300, theme = THEME, accent = ACCENT, db = db, posKey = "optPos",
    bugUrl = BUG_URL, tabs = true, site = "https://bencepo.github.io/leveltrail/" })
  local X1, X2 = 16, 290
  -- tabs (BencepoUI 33), in this order; the sections below pick theirs with win:Tab(key)
  -- menu audit (Dec 25): the General tab went (Minimap button on Look, Session recap on Bar);
  -- a saved tab of the old layout opens its new place
  if db.uiTab == "general" then db.uiTab = "look" end
  for _, tb in ipairs({ { "bar", L["Bar"], "hourglass" }, { "farm", L["Farming"], "map" }, { "look", L["Look"], "palette" } }) do
    win:Tab(tb[1], tb[2], tb[3])
  end
  -- the Bar tab in two pages (BencepoUI 34, Ben's design A: a small switch inside the tab, each page fits);
  -- the page key "bar" stays for the saved page, its label is Layout (menu audit)
  local barPages = win:Tab("bar"):SubTabs({ { "bar", L["Layout"], "hourglass" }, { "parts", L["Parts"], "list" } })

  -- always visible: the windows Bonanza opens
  local top = barPages.bar:Banner(84)
  top:Tiles(0, 0, 516, 4, {
    { "export", L["Export"], function() SlashCmdList["BONANZA"]("") end,
      L["Opens the export for the web viewer at bencepo.github.io/leveltrail."] },
    { "map", L["Spots"], function() ns.FarmUI.ToggleSpots() end,
      L["Farm spots for your level: respawn, gold and XP per hour. Also /bz spots."] },
    { "bag", L["Loot"], function() ns.FarmUI.ToggleLoot() end,
      L["The loot and the mobs of this farming session. Also /bz loot."] },
    { "hourglass", L["Rested"], function() ns.Rested.Toggle() end,
      L["Rested XP of all your characters and when each is full. Also /bz rested."] },
  }, 54)
  top:Text(2, -64, L["Open this window with /trail menu or /bz menu."], 500)

  -- collapsible sections, all closed at first
  local function pct(v) return v .. "%" end
  local tracker = barPages.bar:Section("tracker", L["Bonanza bar"], 204, "hourglass")
  tracker:Check(X1, -8, L["Show the bar"], L["The bar with your farm spot, gold and XP per hour, level and buttons. Saved per character. Also /bz."],
    function() local st = store().hud; return not (st and st.shown == false) end, function(v) hudShow(v) end)
  tracker:Check(X1, -32, L["Lock position"], L["The bar cannot be dragged, and clicks go through it to the game (its buttons still work)."],
    function() return t.locked end, function(v) t.locked = v; hudApplyLook() end)
  tracker:Check(X1, -56, L["Hide in combat"], L["Hides the bar while you are in combat."],
    function() return t.hideInCombat end, function(v) t.hideInCombat = v; hudRefreshShown() end)
  tracker:Dropdown(X1, -84, L["Layout"], 150, { { "bar", L["Bar (side by side)"] }, { "list", L["List (stacked)"] } },
    function() return t.layout end, function(v) t.layout = v; hudApplyLook() end, L["Side by side as a bar, or stacked like the old tracker."])
  tracker:Dropdown(X1, -130, L["Text alignment (list)"], 150, { { "LEFT", L["Left"] }, { "CENTER", L["Centre"] }, { "RIGHT", L["Right"] } },
    function() return t.align end, function(v) t.align = v; hudApplyLook() end, L["Alignment of the text in the list layout."])
  tracker:Check(X1, -176, L["Captions"], L["A small caption under each value. Off: symbols and numbers only, the name on hover."],
    function() return t.captions == true end, function(v) t.captions = v or nil; hudUpdate() end)
  local resetPos = tracker:Button(L["Reset position"], 130, function() hudResetPosition() end,
    L["Puts the bar back to its starting place at the top centre. The game's Edit Mode moves it too."], "target")
  resetPos:SetPoint("TOPLEFT", X2, -134)
  tracker:Slider(X2, -8, L["Size"], 50, 200, 10, function() return floor(t.scale * 100 + 0.5) end,
    function(v) t.scale = v / 100; hudApplyLook() end, L["Scale of the bar."], 150, pct)
  tracker:Slider(X2, -48, L["Background"], 0, 100, 10, function() return floor(t.alpha * 100 + 0.5) end,
    function(v) t.alpha = v / 100; hudApplyLook() end, L["Opacity of the background. 0% shows only the text."], 150, pct)
  tracker:Slider(X2, -88, L["Window opacity"], 0, 100, 10, function() return floor((t.opacity or 1) * 100 + 0.5) end,
    function(v) t.opacity = v / 100; hudApplyLook() end,
    L["Opacity of the whole bar, text included. With the mouse over it, it is fully visible."], 150, pct)

  -- lines: on/off, order (arrows) and font size (- / +); the rows follow the chosen order
  local lines = barPages.parts:Section("lines", L["Parts of the bar"], 20 + #HUD_LINES * 24 + 30, "list")
  local sizeHead = lines:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  -- the controls sit at the right edge, so long line names keep their room
  local COL = 380
  sizeHead:SetPoint("TOPLEFT", COL + 4, -4)
  sizeHead:SetText(L["Order"])
  local sizeHead2 = lines:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  sizeHead2:SetPoint("TOPLEFT", COL + 70, -4)
  sizeHead2:SetText(L["Size"])
  local rows = {}
  local function small(text, tip, onClick)
    local b = lines:Button(text, 20, onClick, tip)
    b:SetHeight(18)
    return b
  end
  for _, line in ipairs(HUD_LINES) do
    local key = line.key
    local r = {}
    r.check = lines:Check(X1, -8, line.label, L["Show this part in the bar."],
      function() return lineOn(key) end, function(v) t.lines[key] = v; hudUpdate() end)
    r.up = small("^", L["Move this line up."], function() moveLine(key, -1); hudUpdate() end)
    r.down = small("v", L["Move this line down."], function() moveLine(key, 1); hudUpdate() end)
    r.minus = small("-", L["Smaller text for this line."], function()
      t.sizes[key] = max(lineSize(key) - 1, HUD_SIZE_MIN); hudUpdate()
    end)
    r.plus = small("+", L["Larger text for this line."], function()
      t.sizes[key] = min(lineSize(key) + 1, HUD_SIZE_MAX); hudUpdate()
    end)
    r.size = lines:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.size:SetWidth(22)
    r.size:SetJustifyH("CENTER")
    rows[key] = r
  end
  win:OnRefresh(function()
    for i, key in ipairs(lineOrder()) do
      local r, y = rows[key], -20 - (i - 1) * 24
      r.check:ClearAllPoints()
      r.check:SetPoint("TOPLEFT", X1, y)
      r.up:ClearAllPoints()
      r.up:SetPoint("TOPLEFT", COL, y + 1)
      r.down:ClearAllPoints()
      r.down:SetPoint("LEFT", r.up, "RIGHT", 2, 0)
      r.minus:ClearAllPoints()
      r.minus:SetPoint("LEFT", r.down, "RIGHT", 14, 0)
      r.size:ClearAllPoints()
      r.size:SetPoint("LEFT", r.minus, "RIGHT", 2, 0)
      r.size:SetText(lineSize(key))
      r.plus:ClearAllPoints()
      r.plus:SetPoint("LEFT", r.size, "RIGHT", 2, 0)
      r.up:SetEnabled(i > 1)
      r.down:SetEnabled(i < #HUD_LINES)
    end
  end)
  local resetLines = lines:Button(L["Default parts"], 120, function()
    t.order, t.sizes, t.lines = {}, {}, {}
    hudUpdate()
  end, L["The default parts, order and sizes."])
  resetLines:SetPoint("TOPLEFT", X1, -20 - #HUD_LINES * 24 - 2)

  local session = barPages.bar:Section("session", L["Session"], 32, "clock")
  session:Check(X1, -8, L["Session recap in chat"], L["When you log out or quit: time, levels, XP per hour, gold, deaths and dungeons of the play session. Shown at the next login if the logout was instant."],
    recap.on, function(v) BonanzaSettings.recap = v end)

  -- farming (was the Options tab of the farm window); the small card on its own page (menu audit)
  local FarmUI, Farm = ns.FarmUI, ns.Farm
  local farmPages = win:Tab("farm"):SubTabs({ { "farm", L["Farming"], "map" }, { "card", L["Card"], "target" } })
  if Farm and ns.Share then
    local Share = ns.Share
    local farm = farmPages.farm:Section("farm", L["Farming"], 186, "map")
    farm:Check(X1, -8, L["Share spots"], L["Sends what Bonanza measured at your spots (respawn, gold and XP per hour, levels, position) and your gathering nodes over a hidden addon channel and receives other Bonanza players'. Nothing about your gold, items or character."], function() return Share.Enabled() end, function(v) Share.Set(v) end)
    farm:Check(X2, -8, L["Chat line on a hyperspawn"], L["Prints a line when the spot you are at turns out to be a hyperspawn."],
      function() return Farm.Setting("announce", true) end, function(v) Farm.SetSetting("announce", v) end)
    farm:Check(X1, -32, L["Start on kill or loot"], L["The session starts by itself with the first kill, loot or XP, so you never need to press Start."],
      function() return Farm.Setting("autoStart", true) end, function(v) Farm.SetSetting("autoStart", v) end)
    farm:Check(X2, -32, L["Spots of all levels"], L["The Spots window shows every spot, not only those for your level."],
      function() return Farm.db().settings.spotsAll == true end, function(v) Farm.SetSetting("spotsAll", v and true or nil) end)
    farm:Slider(X1, -60, L["Hyperspawn up to"], 15, 120, 5, function() return Farm.Setting("hyperSec", Farm.HYPER_SEC) end,
      function(v) Farm.SetSetting("hyperSec", v) end,
      L["A spot counts as a hyperspawn when its median respawn is at most this long (3 samples or more)."], 180,
      function(v) return v .. " s" end)
    farm:Dropdown(X2, -58, L["Value items at"], 200, { { "ah", L["Auction, else vendor"] }, { "vendor", L["Vendor price"] } },
      function() return Farm.Setting("valueAt", "ah") end, function(v) Farm.SetSetting("valueAt", v) end,
      L["Auction prices come from VendorFloor, else Auctionator. Gear and bound items count at the vendor price."])
    farm:Slider(X1, -104, L["Text in Spots and Loot"], 10, 20, 1, function() return FarmUI.TextSize and FarmUI.TextSize() or 13 end,
      function(v) Farm.SetSetting("windowText", v) end,
      L["Text size of the Spots and Loot windows; rows and columns grow with it."], 180, function(v) return v .. " pt" end)
    local unhide = farm:Button(L["Show hidden spots"], 160, function()
      Farm.db().settings.hiddenSpots = nil
      FarmUI.Refresh()
    end, L["Spots you hid with a right-click in the Spots window come back."], "eye")
    unhide:SetPoint("TOPLEFT", farm, "TOPLEFT", X2, -112)
    farm:Check(X1, -150, L["Show my name on the leaderboard"], L["Other Bonanza players see your character name and class in the Spots window's Top list instead of \"Player n\". Off: you are listed without a name. Needs Share spots."],
      function() return ns.Share.ShowName() end, function(v) Farm.SetSetting("shareName", v and true or nil) end)
    farm:Check(X2, -150, L["Share gathering nodes"], L["Kind and position of the herbs, ore and skinning grounds you gathered, without your name; you get other players' nodes. Needs Share spots."],
      function() return ns.Share.GatherOn() end, function(v)
        Farm.db().settings.gatherTold = true
        Farm.SetSetting("shareGather", v and true or false)
      end)
  end

  -- the small card of the farm window: shape and every part of the radar
  if FarmUI and Farm and FarmUI.ApplyCardLook then
    local function on(key) return function() return Farm.Setting(key, true) ~= false end end
    local function set(key) return function(v) Farm.SetSetting(key, v and true or false) FarmUI.ApplyCardLook() end end
    local card = farmPages.card:Section("card", L["Small card"], 186, "target")
    card:Dropdown(X1, -6, L["Shape"], 200, { { "round", L["Radar, round"] }, { "square", L["Radar, square"] }, { "simple", L["Simple"] } },
      function() return Farm.Setting("cardShape", "round") end,
      function(v) Farm.SetSetting("cardShape", v) if FarmUI.useShape then FarmUI.useShape(v) end end,
      L["The small farm card. Both radars show the same rings; Simple is a small panel with the two values."])
    card:Check(X2, -14, L["Show the card"], L["The small card in addition to the Bonanza bar. Off by default. Also /bz card."],
      function() return FarmUI.CardShown and FarmUI.CardShown() end,
      function(v) if (FarmUI.CardShown() and true or false) ~= (v and true or false) then FarmUI.Toggle() end end)
    card:Check(X1, -58, L["Glow"], L["The soft glow around the radar card."], on("cardGlow"), set("cardGlow"))
    card:Check(X2, -58, L["Radar beam"], L["The beam that turns while the session runs."], on("cardBeam"), set("cardBeam"))
    card:Check(X1, -82, L["Gold ring"], L["The outer ring: gold per hour."], on("cardGoldRing"), set("cardGoldRing"))
    card:Check(X2, -82, L["XP ring"], L["The inner ring: the way to the next level."], on("cardXPRing"), set("cardXPRing"))
    card:Check(X1, -106, L["Respawn symbol"], L["The flame on a hyperspawn, the clock or hourglass while the respawn is measured."],
      on("cardRespawn"), set("cardRespawn"))
    local goldBtn, xpBtn
    card:Check(X1, -130, L["Gold ring in coin colours"], L["Copper under 5 gold an hour, silver up to 25, gold above. Off: your own colour."],
      function() return type(Farm.Setting("cardGoldColor", nil)) ~= "table" end,
      function(v)
        if v then Farm.SetSetting("cardGoldColor", nil) FarmUI.ApplyCardLook()
        else FarmUI.PickColor("cardGoldColor", FarmUI.GOLD_RGB, L["Gold ring colour"], win.T, goldBtn) end
      end)
    goldBtn = card:Button(L["Gold ring colour"], 140,
      function() FarmUI.PickColor("cardGoldColor", FarmUI.GOLD_RGB, L["Gold ring colour"], win.T, goldBtn) end,
      L["Your own colour for the gold ring."], "palette")
    goldBtn:SetPoint("TOPLEFT", X1, -156)
    xpBtn = card:Button(L["XP ring colour"], 140,
      function() FarmUI.PickColor("cardXPColor", FarmUI.XP_RGB, L["XP ring colour"], win.T, xpBtn) end,
      L["The colour of the XP ring."], "palette")
    xpBtn:SetPoint("TOPLEFT", X2, -156)
  end

  local function style() return db.style or "logo" end
  win:Tab("look")
  local appearance = win:Section("style", L["Window"], 56, "palette")
  appearance:Dropdown(X1, -6, L["Style"], 200, UI:StyleChoices(true), style, function(v)
    if v == style() then return end
    db.style = v
    UI:AskReload()
  end, L["Colours of Bonanza's windows and bar. Blizzard keeps the game's look for the bar. Applies after reloading the interface."])
  appearance:Text(X2, -10, L["A new style applies after reloading the interface (/reload)."], 230)
  appearance:WindowLook(UI:Look(db))
  -- the minimap switch sits here in every Bencepo addon (menu audit, Dec 25)
  local general = win:Section("general", L["General"], 32, "gear")
  general:Check(X1, -8, L["Minimap button"], L["Show the Bonanza button at the minimap. The addon menu next to the minimap has it either way."],
    function() return minimapShown() end, function(v) setMinimapShown(v) end)
  win:Footer()
  optionsWin = win
  win:Show()
end

-- The farm window and its small card open the menu (shown, not toggled).
if ns.FarmUI then
  ns.FarmUI.openMenu = function()
    if optionsWin and optionsWin:IsShown() then optionsWin:Raise() return end
    showOptions()
  end
end

local function hudToggle()
  local st = store().hud
  hudShow(st and st.shown == false)
  if optionsWin then optionsWin:Refresh() end
end
ns.ToggleBar = hudToggle

-- The game's Edit Mode: the tracker shows there (also when switched off) and is placed with
-- BencepoUI's mover like the game's own frames: drag, snap, its size.
local function setEditMode(on)
  editMode = on
  hudApplyLook()
  hudRefreshShown()
end
local function hookEditMode()
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not (UI and UI.EditMode) then return end
  hudCreate()
  hudRefreshShown()
  local T = hud.T or UI:Theme({ 0.498, 0.749, 0.247, 1 }, BonanzaSettings and BonanzaSettings.style)
  UI:EditMode(hud, { addon = "Bonanza", theme = T,
    onEnter = function() setEditMode(true) end,
    onExit = function() setEditMode(false) end,
    onMoved = function(_, edge) hudPlace(edge) end,
    sliders = { { L["Size"], 50, 200, 10, function() return floor(hudSettings().scale * 100 + 0.5) end,
      function(v)
        hudSettings().scale = v / 100
        hudApplyLook()
        if optionsWin then optionsWin:Refresh() end
      end, function(v) return v .. "%" end, L["Scale of the bar."] } } })
end

---------------------------------------------------------------- minimap button
-- Minimap icon through LibDataBroker and LibDBIcon (shipped in Libs), so minimap button
-- managers can collect it.
local function MinimapIcon(name, icon, db, onClick, onTooltip)
  local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
  local dbi = LibStub and LibStub("LibDBIcon-1.0", true)
  if not (ldb and dbi) then return nil end
  if db.minimapPos == nil and db.angle then db.minimapPos = db.angle % 360 end
  local obj = ldb:GetDataObjectByName(name) or ldb:NewDataObject(name, {
    type = "launcher", label = name, icon = icon,
    OnClick = function(_, button) onClick(button) end,
    OnTooltipShow = function(tip) onTooltip(tip) end,
  })
  if not dbi:IsRegistered(name) then dbi:Register(name, obj, db) end
  return { SetShown = function(_, show) if show then dbi:Show(name) else dbi:Hide(name) end end }
end

local minimapButton

-- Left-click: settings, like every Bencepo addon. Right-click: the bar on/off. Shift-click: the card on/off.
local function minimapClick(button)
  if IsShiftKeyDown and IsShiftKeyDown() then
    local okF, errF = pcall(ns.FarmUI.Toggle)
    if not okF then print(L["|cffff5555Bonanza: farm card failed:|r "] .. tostring(errF)) end
  elseif button == "RightButton" then
    local okH, errH = pcall(hudToggle)
    if not okH then print(L["|cffff5555Bonanza: bar failed:|r "] .. tostring(errH)) end
  else
    local okO, errO = pcall(showOptions)
    if not okO then print(L["|cffff5555Bonanza: options failed:|r "] .. tostring(errO)) end
  end
end

local function minimapTooltip(tip)
  tip:AddLine(TITLE)
  local ok, lines = pcall(hudLineList, true)
  if ok and lines then
    for _, l in ipairs(lines) do tip:AddLine(l.text, 1, 1, 1) end
  end
  tip:AddLine(" ")
  tip:AddLine(L["Left-click: settings"], 0.6, 0.8, 1)
  tip:AddLine(L["Right-click: the Bonanza bar on/off"], 0.6, 0.8, 1)
  tip:AddLine(L["Shift-click: the small card on/off"], 0.6, 0.8, 1)
  tip:AddLine(L["Drag: move. Hide it in the settings."], 0.6, 0.8, 1)
end

-- Account-wide settings live in their own saved variable, apart from the characters
-- in BonanzaDB (which only holds "Name-Realm" entries).
local function minimapSettings()
  BonanzaSettings = type(BonanzaSettings) == "table" and BonanzaSettings or {}
  if type(BonanzaDB._minimap) == "table" then
    BonanzaSettings.minimap = BonanzaSettings.minimap or BonanzaDB._minimap
    BonanzaDB._minimap = nil
  end
  BonanzaSettings.minimap = BonanzaSettings.minimap or {}
  return BonanzaSettings.minimap
end

minimapShown = function() return not minimapSettings().hide end
-- returns false when there is no minimap button (LibDBIcon did not load)
setMinimapShown = function(show)
  if not minimapButton then return false end
  minimapSettings().hide = not show
  minimapButton:SetShown(show)
  return true
end

onLoginUI = function()
  pcall(hookEditMode)
  -- Report a bug, What's new and settings strings (BencepoUI 33): the account-wide options, no
  -- positions, no records
  pcall(function()
    local UI = LibStub("BencepoUI-1.0")
    local db = BonanzaSettings
    if not (UI.Register and type(db) == "table") then return end
    UI:Register("Bonanza", { sv = db, bugUrl = BUG_URL, site = "https://bencepo.github.io/leveltrail/",
      whatsNew = ns.WhatsNew,
      theme = function() return optionsWin and optionsWin.T or UI:ApplyStyle({ accent = { 0.498, 0.749, 0.247, 1 } }, db.style, UI:Look(db)) end,
      share = { version = 1, db = function() return db end, keys = function()
        local list = {}
        for k, v in pairs(db) do
          local t, lk = type(v), type(k) == "string" and k:lower() or ""
          if lk ~= "" and not lk:find("pos") and not lk:find("point") and not lk:find("moved")
            and (t == "boolean" or t == "number" or t == "string" or (t == "table" and k == "look")) then
            list[#list + 1] = k
          end
        end
        table.sort(list)
        return list
      end } })
  end)
  local st = store().hud
  if not (st and st.shown == false) then pcall(hudShow, true) end
  local ok, b = pcall(MinimapIcon, "Bonanza", "Interface\\AddOns\\Bonanza\\Icons\\minimap",
    minimapSettings(), minimapClick, minimapTooltip)
  if ok then minimapButton = b else print(L["|cffff5555Bonanza: minimap button failed:|r "] .. tostring(b)) end
end

-- Entry in the game's addon menu (the compartment next to the minimap), if the client has one.
-- Depending on the client the second argument is the button name or a table with it.
function Bonanza_OnCompartmentClick(_, input)
  local button = type(input) == "table" and input.buttonName or input
  minimapClick(button)
end

---------------------------------------------------------------- slash command
local function count(t)
  local n = 0
  if type(t) == "table" then for _ in pairs(t) do n = n + 1 end end
  return n
end

-- Other records of this character name (the realm text changed, e.g. "?" before the game knew it).
local function sortByRecordTs(a, b) return (a.rec.ts or 0) < (b.rec.ts or 0) end

local function otherRecords()
  local key, name = charKey()
  local list = {}
  for k, rec in pairs(BonanzaDB or {}) do
    if k ~= key and type(rec) == "table" and rec.name == name then list[#list + 1] = { key = k, rec = rec } end
  end
  tsort(list, sortByRecordTs)
  return list
end

-- Builds the export of a record and shows it; false when the window could not open.
local function exportRecord(rec, summary)
  local okE, data = pcall(buildExport, rec)
  if not okE then print(L["|cffff5555Bonanza: export failed:|r "] .. tostring(data)) return true end
  local out = {}
  local okJ, err = pcall(enc, data, out)
  if not okJ then print(L["|cffff5555Bonanza: encoding failed:|r "] .. tostring(err)) return true end
  local okS, err2 = pcall(showExport, tconcat(out), summary)
  if not okS then print(L["|cffff5555Bonanza: window failed:|r "] .. tostring(err2)) end
  return okS
end

SLASH_BONANZA1 = "/trail"
SLASH_BONANZA2 = "/lt"
SlashCmdList["BONANZA"] = function(msg)
  msg = (msg or ""):lower():match("^%s*(.-)%s*$")
  pcall(function() LibStub("BencepoUI-1.0"):Trail("Bonanza", "/trail " .. msg) end)
  if msg == "hud" then
    local okH, errH = pcall(hudToggle)
    if not okH then print(L["|cffff5555Bonanza: bar failed:|r "] .. tostring(errH)) end
    return
  elseif msg == "options" or msg == "config" or msg == "menu" or msg == "settings" then
    local okO, errO = pcall(showOptions)
    if not okO then print(L["|cffff5555Bonanza: options failed:|r "] .. tostring(errO)) end
    return
  elseif msg == "minimap" then
    local show = not minimapShown()
    if not setMinimapShown(show) then
      print(L["|cffff5555Bonanza:|r there is no minimap button (LibDBIcon did not load). Use /trail or the addon menu."])
      return
    end
    print("|cff7fbf3f" .. TITLE .. "|r " .. (show and L["minimap button shown"] or L["minimap button hidden"]))
    if optionsWin then optionsWin:Refresh() end
    return
  elseif msg == "bug" then
    showBugReport()
    return
  elseif msg == "session" then
    local cur = store().session
    if not cur or not cur.start then print(L["|cff7fbf3fBonanza:|r no session yet."]); return end
    if sessionExpired(cur) then
      print((L["|cff7fbf3fBonanza:|r no running session. The last one started %s and lasted %s."]):format(
        tostring(cur.date), hm((cur.last or cur.start) - cur.start)))
      return
    end
    print((L["|cff7fbf3fBonanza session|r %s: %s, %s XP, %d kills, %d quests, %d deaths, loot worth %s"]):format(
      hm(time() - cur.start), cur.level == UnitLevel("player") and (L["level %d"]):format(cur.level) or (cur.level .. " -> " .. UnitLevel("player")),
      thousands(cur.xpGained), cur.kills or 0, cur.quests or 0, cur.deaths or 0,
      coins(cur.loot)))
    return
  elseif msg:match("^old") then
    local list = otherRecords()
    if #list == 0 then print(L["|cff7fbf3fBonanza:|r no other record of this character."]) return end
    local i = tonumber(msg:match("^old%s*(%d+)")) or 1
    local o = list[i]
    if not o then print((L["|cff7fbf3fBonanza:|r there are %d older records: /trail old 1 to /trail old %d."]):format(#list, #list)) return end
    exportRecord(o.rec, (L["Older record %d/%d (%s), level %s, %s. Paste it into the web viewer: it is added to this character's history."]):format(
      i, #list, tostring(o.key), tostring(o.rec.level), tostring(o.rec.date)))
    return
  elseif msg == "help" then
    print("|cff7fbf3f" .. TITLE .. L["|r /trail: export window, /trail chat: summary in chat, /trail session: this session so far, /trail hud: the Bonanza bar on/off, /trail options: settings, /trail minimap: minimap button on/off, /trail bug: report a bug, /trail old: export an older record of this character. Farming: /bz help"])
    return
  end
  -- export and chat summary: refresh the parts that only load with their window open, then everything
  pcall(scanRecipes)
  dirty.rep = true
  local ok, s, why = pcall(snapshot)
  if ok and not s and why == "not ready" then
    print(L["|cff7fbf3fBonanza:|r the game has not loaded your character yet. Try again in a moment."])
    return
  end
  if not ok or not s then print(L["|cffff5555Bonanza: snapshot failed:|r "] .. tostring(s)) return end
  local g = floor(s.copper / 10000)
  local sv = floor((s.copper % 10000) / 100)
  local tal = talentCount(s.talents)
  local lb = s.libraryBooks
  local summary = (L["Level %s, %dg %ds, %s"]):format(tostring(s.level), g, sv, tostring(s.zone)) ..
    (lb and (L[", library books %d/%d"]):format(lb.count, lb.total) or "") .. " | " ..
    (L["%d items, %d talents, %d quests, %d professions with recipes"]):format(count(s.equipped), tal, #s.questLog, count(s.recipes))
  local okP, p = pcall(pace, s)
  if okP and p and p.secToNext then
    summary = summary .. " | " .. (L["%s XP/h, next level in %s, level %d in %s"]):format(
      thousands(p.xpPerHour or p.sessionXpPerHour), hm(p.secToNext), p.maxLevel, hm(p.secToCap))
  end
  if msg == "chat" then
    print("|cff7fbf3f" .. TITLE .. "|r " .. summary)
    return
  end
  if not exportRecord(s, summary) then
    print("|cff7fbf3f" .. TITLE .. "|r " .. summary .. L[" (type /reload to write the file instead)"])
  end
  local others = otherRecords()
  if #others > 0 then
    print((L["|cff7fbf3fBonanza:|r %d older record(s) of this character found. Type /trail old to export them for the web viewer."]):format(#others))
  end
end

-- /bonanza and /bz: the farm window; its own words, everything else goes to /trail.
SLASH_BONANZAFARM1 = "/bonanza"
SLASH_BONANZAFARM2 = "/bz"
SlashCmdList["BONANZAFARM"] = function(msg)
  local m = (msg or ""):lower():match("^%s*(.-)%s*$")
  local FarmUI, Farm = ns.FarmUI, ns.Farm
  if m == "" or m == "bar" then
    hudToggle()
  elseif m == "card" or m == "farm" then
    FarmUI.Toggle()
  elseif m == "loot" then
    FarmUI.ToggleLoot()
  elseif m == "spots" then
    FarmUI.ToggleSpots()
  elseif m == "dungeons" then
    FarmUI.ToggleDungeons()
  elseif m == "rested" then
    ns.Rested.Toggle()
  elseif m == "reset" or m == "new" then
    Farm.ResetSession()
    print(L["|cff7fbf3fBonanza:|r new farming session started."])
  elseif m == "start" then
    Farm.StartSession()
    print(L["|cff7fbf3fBonanza:|r farming session running."])
  elseif m == "stop" or m == "pause" then
    Farm.StopSession()
    print(L["|cff7fbf3fBonanza:|r farming session stopped. /bz start goes on."])
  elseif m == "share" then
    ns.Share.Set(not ns.Share.Enabled())
    print(ns.Share.Enabled() and L["|cff7fbf3fBonanza:|r spot sharing on."] or L["|cff7fbf3fBonanza:|r spot sharing off."])
  elseif m == "debug" then
    local cfg = Farm.db().settings
    cfg.debug = not cfg.debug or nil
    if cfg.debug then Farm.db().log = {} end
    print(cfg.debug and L["|cff7fbf3fBonanza:|r diagnosis log on: loot, money and XP events are written down until /bz debug again (saved at /reload or logout)."] or L["|cff7fbf3fBonanza:|r diagnosis log off."])
  elseif m == "export" then
    SlashCmdList["BONANZA"]("")
  elseif m == "help" then
    print("|cff7fbf3f" .. TITLE .. L["|r /bz: the Bonanza bar on/off, /bz card: the small card, /bz spots: spots for your level, /bz dungeons: your dungeons by time, gold and XP per hour, /bz loot: loot of the session, /bz rested: rested XP of your characters, /bz start, /bz stop, /bz reset: new farming session, /bz share: spot sharing on/off, /bz export: export for the web viewer. Leveling: /trail help"])
  else
    SlashCmdList["BONANZA"](msg)
  end
end

-- For the automated tests (tests/*_spec.lua, run with busted outside the game); unused in the game.
ns.test = {
  try = try, toPattern = toPattern, numberIn = numberIn, lootValue = lootValue, xpForLevel = xpForLevel,
  pace = pace, hm = hm, thousands = thousands, trackXP = trackXP, sessionGet = sessionGet,
  sessionSave = sessionSave, bump = bump, onDeath = onDeath, buildExport = buildExport, enc = enc,
  mergeRecord = mergeRecord, mergeEmptyRealm = mergeEmptyRealm, charKey = charKey,
  migrate = migrate, bankBagIDs = bankBagIDs, store = store, lootQueue = lootQueue, lootReceived = lootReceived,
  hudLineList = hudLineList, lineOrder = lineOrder, moveLine = moveLine, lineSize = lineSize, hudSettings = hudSettings,
  reputation = reputation, talentCount = talentCount, goldDay = goldDay, snapshot = snapshot, dirty = dirty,
  dungeonCheck = dungeonCheck, dungeonLoot = dungeonLoot, lastLevels = lastLevels, levelTip = Bar.levelTip,
  recap = recap, recipesSoon = recipesSoon, scanRecipes = scanRecipes, moveFromLevelTrail = moveFromLevelTrail,
}
