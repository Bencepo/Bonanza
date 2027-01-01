-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Farming: a loot and gold tracker in the spirit of MoneyLooter, plus what it does not
-- have: every farm spot keeps its own gold and XP per hour, and Bonanza measures how fast
-- the mobs there respawn. A spot whose mobs come back in HYPER_SEC seconds or less is a
-- hyperspawn. The spot list (FarmUI.lua) ranks the spots for your level: yours, other
-- Bonanza players' (Share.lua, opt-in) and the starting list in SpotsData.lua.
--
-- How it measures, with what WoW Forever lets addons see (the combat log is closed):
-- * Loot: the loot window's slots (item, count, source corpse), counted when a slot is
--   taken. Coins: the money gained while the loot window is open. Locale independent.
-- * Kills: enemy nameplates that disappear dead and were not tapped by someone else, plus
--   corpses you loot. Deaths of mobs others killed count for the respawn only.
-- * Respawn: a mob's GUID carries the server time it spawned. A new mob of a kind that died
--   at the spot before gives one sample: its spawn time minus the oldest unpaired death.
--   Without a usable spawn time the time it was first seen counts, as an upper bound.
-- * Active time: farming time only counts while something happens (a kill, loot, XP or
--   combat in the last IDLE_GAP seconds), so breaks do not lower gold and XP per hour.
--
-- Data: BonanzaFarm (account): spots, other players' spots, settings, sessions per character.

local _, ns = ...
local L = ns.L
local floor, max, min = math.floor, math.max, math.min
local tsort, tremove = table.sort, table.remove

local Farm = {}
ns.Farm = Farm

local priceCache, priceCacheAt = {}, 0 -- item prices, kept a minute
local vfIndex -- VendorFloor's prices by item ID, dropped with the price cache

Farm.HYPER_SEC = 45        -- a median respawn at or below this is a hyperspawn (setting)
local IDLE_GAP = 180       -- seconds without activity after which farming time stops counting
local RESPAWN_MAX = 30 * 60
local RESPAWN_MIN = 2
local SAMPLES_KEPT = 15
local SPOT_ITEMS_MAX = 150 -- item kinds kept per spot (the most valuable stay)
local SPOT_DAYS = 60       -- own spots not farmed for this long are dropped
local GUID_MEMORY = 3000

---------------------------------------------------------------------------
-- saved data
---------------------------------------------------------------------------

local function db()
  if type(BonanzaFarm) ~= "table" then BonanzaFarm = {} end
  local d = BonanzaFarm
  d.spots = type(d.spots) == "table" and d.spots or {}
  d.shared = type(d.shared) == "table" and d.shared or {}
  d.sessions = type(d.sessions) == "table" and d.sessions or {}
  d.settings = type(d.settings) == "table" and d.settings or {}
  return d
end
Farm.db = db

function Farm.Setting(key, default)
  local v = db().settings[key]
  if v == nil then return default end
  return v
end

function Farm.SetSetting(key, value)
  db().settings[key] = value
  if key == "valueAt" then wipe(priceCache); vfIndex = nil end
  if Farm.onChange then pcall(Farm.onChange) end
end

local function isSecret(v)
  return issecretvalue ~= nil and issecretvalue(v) == true
end

local function now() return time() end

-- Diagnosis log (/bz debug): loot, money and XP events with what Bonanza made of them, kept in
-- BonanzaFarm.log (last LOG_MAX lines) for a look after /reload. Errors of the event handlers
-- are always kept there, debug on or off.
local LOG_MAX = 300
local function log(always, fmt, ...)
  local d = BonanzaFarm
  if type(d) ~= "table" or not (always or (type(d.settings) == "table" and d.settings.debug)) then return end
  d.log = type(d.log) == "table" and d.log or {}
  local ok, line = pcall(string.format, fmt, ...)
  d.log[#d.log + 1] = date("%H:%M:%S ") .. (ok and line or fmt)
  while #d.log > LOG_MAX do table.remove(d.log, 1) end
end
Farm.log = log

-- runs a handler; an error goes to the log instead of stopping the event
local function run(name, f, ...)
  local ok, err = pcall(f, ...)
  if not ok then log(true, "error in %s: %s", name, tostring(err)) end
end

-- Text for the log: secret values are never read, only named.
local function show(v)
  if issecretvalue ~= nil and issecretvalue(v) then return "<secret>" end
  return tostring(v)
end

-- The character's key: Bonanza.lua's (ns.charKey, loaded after this file and called only later),
-- which keeps the realm when the client reports an empty one and is cached, so the session does
-- not move to a new key then.
local function charKey() return (ns.charKey()) end

---------------------------------------------------------------------------
-- creature GUIDs: kind, layer and spawn time
-- "Creature-0-<server>-<instance>-<zoneUID>-<npcID>-<spawnUID>"
---------------------------------------------------------------------------

local function parseGUID(guid)
  if type(guid) ~= "string" or isSecret(guid) then return nil end
  local kind, _, _, _, zoneUID, npcID, spawnUID = strsplit("-", guid)
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(npcID), zoneUID, spawnUID
end
Farm.parseGUID = parseGUID

-- Server time the mob spawned, from the low 23 bits of the spawn UID; nil when the value
-- is not plausible (the client may hide it).
local function spawnTime(spawnUID, serverNow)
  if type(spawnUID) ~= "string" or #spawnUID < 6 then return nil end
  local low = tonumber(spawnUID:sub(5), 16)
  if not low then return nil end
  local bits = low % 8388608 -- 2^23
  serverNow = serverNow or (GetServerTime and GetServerTime()) or now()
  local base = serverNow - (serverNow % 8388608)
  local t = base + bits
  if t > serverNow + 60 then t = t - 8388608 end
  local age = serverNow - t
  if age < -60 or age > 86400 then return nil end
  return t
end
Farm.spawnTime = spawnTime

---------------------------------------------------------------------------
-- where the player is: the spot key
---------------------------------------------------------------------------

local spotCache, spotCacheAt = nil, 0

-- Map, subzone text and position of the player; the spot key is map + subzone, or map +
-- a 5% grid cell where there is no subzone name.
local function whereAmI()
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  local sub = GetSubZoneText and GetSubZoneText() or ""
  if isSecret(sub) or type(sub) ~= "string" then sub = "" end
  local zone = GetZoneText and GetZoneText() or ""
  if isSecret(zone) or type(zone) ~= "string" then zone = "" end
  local x, y
  if map and C_Map.GetPlayerMapPosition then
    local ok, pos = pcall(C_Map.GetPlayerMapPosition, map, "player")
    if ok and pos and pos.GetXY then
      local okXY, px, py = pcall(pos.GetXY, pos)
      if okXY and type(px) == "number" and type(py) == "number" and not isSecret(px) then
        x, y = px * 100, py * 100
      end
    end
  end
  local key
  if not map then
    key = "?|" .. (sub ~= "" and sub or zone)
  elseif sub ~= "" then
    key = map .. "|" .. sub
  elseif x then
    key = map .. "|~" .. floor(x / 5) .. "," .. floor(y / 5)
  else
    key = map .. "|" .. zone
  end
  return key, map, zone, sub, x, y
end
Farm.whereAmI = whereAmI

-- capitals and battlegrounds (Alterac Valley, Warsong Gulch, Arathi Basin)
local CITIES = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }
local CAPITALS = { [1459] = true, [1460] = true, [1461] = true }
for map in pairs(CITIES) do CAPITALS[map] = true end
local CAPITAL_NAMES = { Orgrimmar = true, ["Thunder Bluff"] = true, Undercity = true, ["Stormwind City"] = true,
  Ironforge = true, Darnassus = true, ["Warsong Gulch"] = true, ["Arathi Basin"] = true, ["Alterac Valley"] = true }
-- A capital, a rest area or a battleground: what is gained there (disenchanting, bank mail, guards)
-- is no farming, so it is no spot, is not shared and is not ranked.
function Farm.IsTown(s)
  return (s.rest or s.pvp or (s.map and CAPITALS[s.map]) or CAPITAL_NAMES[s.zone or ""]) and true or false
end

-- A spot inside a dungeon or raid. names: the dungeons the characters visited (Dungeons.Names), for
-- spots saved before `inst` and other players' spots: these have no position, the entrance outside has.
function Farm.IsDungeon(s, names)
  if s.inst then return true end
  local info = s.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(s.map)
  if info and info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Dungeon or 4) then return true end
  if not names then return false end
  if names[s.zone or ""] then return true end
  return names[s.sub or ""] == true and (s.x or 0) == 0 and (s.y or 0) == 0
end

-- In a rest area or capital right now (battlegrounds not included): disenchanting and opened boxes
-- there are no farming (Ben, Dec 27), so neither loot, coins nor time count for the session.
function Farm.InTown()
  local ok, resting = pcall(IsResting)
  if ok and not isSecret(resting) and resting == true then return true end
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  return type(map) == "number" and not isSecret(map) and CITIES[map] == true
end

-- A creature's name from its ID. Names are secret in dungeons, so a kill there is kept without one;
-- the game's tooltip data has it later. Asked once per second at most until it is there.
local mobNames, mobAsked = {}, {}
function Farm.MobName(id)
  if mobNames[id] then return mobNames[id] end
  for _, spot in pairs(db().spots) do
    local m = type(spot) == "table" and type(spot.mobs) == "table" and spot.mobs[id]
    if type(m) == "table" and type(m.name) == "string" then
      mobNames[id] = m.name
      return m.name
    end
  end
  local t = now()
  if mobAsked[id] == t or not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
  mobAsked[id] = t
  local ok, data = pcall(C_TooltipInfo.GetHyperlink, ("unit:Creature-0-0-0-0-%d-0000000000"):format(id))
  local line = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1]
  local text = type(line) == "table" and line.leftText or nil
  if text == nil or isSecret(text) or type(text) ~= "string" or text == "" then return nil end
  mobNames[id] = text
  return text
end

local function currentSpotKey()
  local t = GetTime and GetTime() or now()
  if spotCache and t - spotCacheAt < 2 then return spotCache end
  spotCache, spotCacheAt = whereAmI(), t
  return spotCache
end

local function spotRec(key)
  if not key then return nil end
  local spots = db().spots
  local s = spots[key]
  if not s then
    local _, map, zone, sub, x, y = whereAmI()
    s = { map = map, zone = zone, sub = sub, x = x, y = y, active = 0, copper = 0, xp = 0, kills = 0,
      items = {}, mobs = {}, samples = {}, first = now() }
    spots[key] = s
  end
  -- a battleground or arena: player kills, no grinding spot
  if IsInInstance and not s.pvp then
    local ok, _, kind = pcall(IsInInstance)
    if ok and (kind == "pvp" or kind == "arena") then s.pvp = true end
    -- a dungeon or raid: it has its own view (Dungeons.lua), the Spots list leaves it out
    if ok and (kind == "party" or kind == "raid") then s.inst = true end
  end
  -- a rest area (city, town with an inn): no grinding spot, whatever dies there
  if IsResting and not s.rest then
    local ok, resting = pcall(IsResting)
    if ok and resting == true then s.rest = true end
  end
  s.items = type(s.items) == "table" and s.items or {}
  s.mobs = type(s.mobs) == "table" and s.mobs or {}
  s.samples = type(s.samples) == "table" and s.samples or {}
  return s
end
Farm.spotRec = spotRec

---------------------------------------------------------------------------
-- the farming session (per character, survives /reload)
---------------------------------------------------------------------------

-- A session counts only while it runs: started and stopped by hand (Start / Stop).
-- Spots measure all the time, running session or not.
local function newSession(running)
  return { start = running and now() or nil, running = running or nil, active = 0, copper = 0, xp = 0, kills = 0,
    items = {}, mobs = {}, spots = {}, last = 0 }
end

local function session()
  local all = db().sessions
  local key = charKey()
  local s = all[key]
  if type(s) ~= "table" then
    s = newSession()
    all[key] = s
  end
  s.items = type(s.items) == "table" and s.items or {}
  s.mobs = type(s.mobs) == "table" and s.mobs or {}
  s.spots = type(s.spots) == "table" and s.spots or {}
  if s.paused ~= nil then s.paused = nil end -- sessions of the first test build ran on their own
  return s
end
Farm.session = session

local function running() return session().running == true end
Farm.Running = running

local function changed() if Farm.onChange then pcall(Farm.onChange) end end

-- Starts or resumes the session.
function Farm.StartSession()
  local s = session()
  s.running = true
  s.start = s.start or now()
  changed()
end

function Farm.StopSession()
  session().running = nil
  changed()
end

-- A kill, loot, coins or XP from a kill start the session by themselves (setting "autoStart",
-- on by default), so nothing is lost when Start was not pressed.
local function autoStart()
  if running() or Farm.Setting("autoStart", true) == false then return end
  Farm.StartSession()
end
Farm.autoStart = autoStart

-- A new, empty session; it runs at once when the old one was running.
function Farm.ResetSession()
  db().sessions[charKey()] = newSession(running())
  changed()
end

local lastActivity = 0
local function activity()
  lastActivity = now()
  local s = session()
  s.last = lastActivity
end
Farm.activity = activity

-- Runs every second: counts farming time for the session and the spot the player is at.
local lastTick
function Farm.Tick()
  local t = now()
  local dt = lastTick and (t - lastTick) or 0
  lastTick = t
  if dt <= 0 or dt > 5 then return end
  local s = session()
  if t - lastActivity > IDLE_GAP then return end
  if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
  if UnitOnTaxi and UnitOnTaxi("player") then return end
  if Farm.InTown() then return end
  local key = currentSpotKey()
  if s.running then
    s.active = (s.active or 0) + dt
    s.spots[key] = (s.spots[key] or 0) + dt
  end
  local spot = spotRec(key)
  if spot then
    spot.active = (spot.active or 0) + dt
    spot.last = t
  end
end

---------------------------------------------------------------------------
-- item values: auction price (VendorFloor's API, its saved prices, else Auctionator) or vendor
---------------------------------------------------------------------------

-- VendorFloor's public API (version 1 and later), when VendorFloor is loaded and new enough
local function vfAPI()
  local api = _G["VendorFloorAPI"]
  if type(api) == "table" and type(api.version) == "number" and api.version >= 1 then return api end
  return nil
end

-- VendorFloor's price through its API (Ben, Dec 24: VendorFloor's scans are the base of every
-- addon that needs auction data): the usual price, else the lowest of its last scan.
local function vfApiPrice(id)
  local api = vfAPI()
  if not api or type(api.GetPrice) ~= "function" then return nil end
  local ok, low, usual = pcall(api.GetPrice, id)
  if not ok then return nil end
  local v = (type(usual) == "number" and usual > 0 and usual) or (type(low) == "number" and low > 0 and low) or nil
  return v
end

-- "PricesUpdated" (a new scan, shared prices): the price cache is emptied, so values are read again
local vfHooked = false
function Farm.HookVendorFloor()
  if vfHooked then return true end
  local api = vfAPI()
  if not api or type(api.RegisterCallback) ~= "function" then return false end
  local ok = pcall(api.RegisterCallback, Farm, "PricesUpdated", function()
    wipe(priceCache); vfIndex = nil -- the bar and the windows read them again on their next redraw
  end)
  vfHooked = ok
  return ok
end

local function vendorPrice(id)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local ok, name, _, _, _, _, _, _, _, _, _, sell = pcall(C_Item.GetItemInfo, id)
  if not ok or name == nil then
    if C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    return nil
  end
  return tonumber(sell) or 0
end

-- Gear and pets differ by level and roll, and bound items cannot be sold: vendor price only.
local function sellableOnAH(id)
  if not (C_Item and C_Item.GetItemInfo) then return false end
  local ok, name, _, _, _, _, _, _, _, _, _, _, classID, _, bindType = pcall(C_Item.GetItemInfo, id)
  if not ok or name == nil then return false end
  if classID == 2 or classID == 4 or classID == 17 then return false end
  if bindType == 1 or bindType == 4 then return false end
  return true
end

local function auctionatorPrice(id)
  local A = _G["Auctionator"]
  local api = type(A) == "table" and type(A.API) == "table" and A.API.v1
  if type(api) ~= "table" or type(api.GetAuctionPriceByItemID) ~= "function" then return nil end
  local ok, v = pcall(api.GetAuctionPriceByItemID, "Bonanza", id)
  if ok and type(v) == "number" and v > 0 then return v end
  return nil
end

-- VendorFloor keeps daily medians per price key "itemID:itemLevel:suffix:pet". Its price list can
-- hold tens of thousands of keys, so it is read once into itemID -> history (the first key of an
-- item with a price) and the index is dropped with the price cache, once a minute.
local function vendorFloorPrice(id)
  if not vfIndex then
    vfIndex = {}
    local vf = _G["VendorFloorDB"]
    local prices = type(vf) == "table" and vf.prices
    if type(prices) ~= "table" then return nil end
    for pk, h in pairs(prices) do
      local item = type(pk) == "string" and type(h) == "table" and pk:match("^(%d+):%-?%d+:0:0$")
      item = item and tonumber(item)
      if item and not vfIndex[item] then
        for _, v in pairs(h) do
          if type(v) == "number" then vfIndex[item] = h break end
        end
      end
    end
  end
  local h = vfIndex[id]
  if not h then return nil end
  local list = {}
  for _, v in pairs(h) do if type(v) == "number" then list[#list + 1] = v end end
  tsort(list)
  return list[floor((#list + 1) / 2)]
end

-- Price of one item: value, source ("ah" or "vendor"); nil while the item is not cached.
function Farm.ItemPrice(id)
  local t = GetTime and GetTime() or now()
  if t - priceCacheAt > 60 then wipe(priceCache); priceCacheAt = t; vfIndex = nil end
  local c = priceCache[id]
  if c then return c[1], c[2] end
  local vendor = vendorPrice(id)
  if vendor == nil then return nil end
  local value, source = vendor, "vendor"
  if Farm.Setting("valueAt", "ah") == "ah" and sellableOnAH(id) then
    -- VendorFloor leads (Ben, Dec 2026): its API, its saved prices (older versions), then Auctionator
    local ah = vfApiPrice(id) or vendorFloorPrice(id) or auctionatorPrice(id)
    if ah and ah > vendor then value, source = ah, "ah" end
  end
  priceCache[id] = { value, source }
  return value, source
end

-- Value of a table itemID -> count: total, vendor part, auction part, items not priced yet.
function Farm.ItemsValue(items)
  local total, vendor, ah, missing = 0, 0, 0, 0
  for id, n in pairs(items or {}) do
    local v, src = Farm.ItemPrice(id)
    if v then
      total = total + v * n
      if src == "ah" then ah = ah + v * n else vendor = vendor + v * n end
    else
      missing = missing + 1
    end
  end
  return total, vendor, ah, missing
end

---------------------------------------------------------------------------
-- loot
---------------------------------------------------------------------------

local lootOpen, lootSlots, lootMoney = false, {}, 0
local countedGUID, countedN = {}, 0

local function rememberGUID(guid)
  if countedGUID[guid] then return false end
  countedN = countedN + 1
  if countedN > GUID_MEMORY then wipe(countedGUID); countedN = 1 end
  countedGUID[guid] = true
  return true
end

-- XP per mob: the kill and its XP arrive within moments, in either order. XP goes to the last
-- kill that has none yet (up to XP_PAIR seconds back), else it waits that long for the next kill.
local XP_PAIR = 3
local lastKill   -- { npcID, time, paid }
local pendingXP  -- { amount, time }

local function creditXP(npcID, amount)
  local m = session().mobs[npcID]
  if m then m.xp = (m.xp or 0) + amount end
end

local function addKill(npcID, name, level)
  -- in a town nothing counts, like the time there (guards, duels, critters)
  if Farm.InTown() then return end
  autoStart()
  local s = session()
  if s.running then
    s.kills = (s.kills or 0) + 1
    if npcID then
      local m = s.mobs[npcID] or { kills = 0, xp = 0 }
      s.mobs[npcID] = m
      m.kills = (m.kills or 0) + 1
      if type(name) == "string" and not isSecret(name) then m.name = name end
    end
  end
  if npcID then
    lastKill = { npcID, now() }
    if pendingXP and now() - pendingXP[2] <= XP_PAIR and s.running then
      creditXP(npcID, pendingXP[1])
      lastKill[3] = true
    end
    pendingXP = nil
  end
  local spot = spotRec(currentSpotKey())
  if spot then
    spot.kills = (spot.kills or 0) + 1
    if npcID then
      local m = spot.mobs[npcID] or { kills = 0 }
      spot.mobs[npcID] = m
      m.kills = (m.kills or 0) + 1
      if type(name) == "string" and not isSecret(name) then m.name = name end
      if type(level) == "number" and level > 0 then
        m.min = min(m.min or level, level)
        m.max = max(m.max or level, level)
      end
    end
    local _, _, _, _, x, y = whereAmI()
    if x and y then
      local k = spot.kills
      spot.x = spot.x and (spot.x + (x - spot.x) / min(k, 50)) or x
      spot.y = spot.y and (spot.y + (y - spot.y) / min(k, 50)) or y
    end
  end
  activity()
end
Farm.addKill = addKill

-- Loot is read at LOOT_READY and again at LOOT_OPENED (with auto loot the slots can be taken
-- before LOOT_OPENED). Money counts from LOOT_READY until a moment after LOOT_CLOSED, as the
-- coins of auto loot can arrive after the window closed. Items taken before Bonanza saw their
-- slot come from the loot chat line instead (checked a second later, so nothing counts twice).
local LOOT_GRACE = 1.5
local lootUntil = 0
local recentSlots = {} -- itemID -> count counted from slots in the last seconds (for the chat check)

local function addItem(id, count, how)
  if Farm.InTown() then
    log(false, "item %d x%d from %s, not counted in a town", id, count, how or "slot")
    return
  end
  autoStart()
  local s = session()
  log(false, "item %d x%d from %s, session %s", id, count, how or "slot", s.running and "running" or "stopped")
  if s.running then s.items[id] = (s.items[id] or 0) + count end
  local spot = spotRec(currentSpotKey())
  if spot then spot.items[id] = (spot.items[id] or 0) + count end
  activity()
  if Farm.onItem then run("onItem", Farm.onItem, id, count) end
end

local function clock() return GetTime and GetTime() or now() end

local function onLootOpened(event)
  log(false, "%s: open=%s, %s slots, money %s", event or "LOOT_OPENED", tostring(lootOpen),
    show(GetNumLootItems and GetNumLootItems()), show(GetMoney and GetMoney()))
  if not lootOpen then
    lootOpen = true
    lootMoney = GetMoney and GetMoney() or 0
    wipe(lootSlots)
  end
  local n = GetNumLootItems and GetNumLootItems() or 0
  for slot = 1, n do
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    local count = 1
    if GetLootSlotInfo then
      local _, _, quantity = GetLootSlotInfo(slot)
      if type(quantity) == "number" and quantity > 0 then count = quantity end
    end
    local id = type(link) == "string" and not isSecret(link) and tonumber(link:match("item:(%d+)"))
    log(false, "  slot %d: link %s, count %s", slot, show(link), show(count))
    if id and lootSlots[slot] == nil then lootSlots[slot] = { id = id, count = count } end
    -- the corpses of this window count as kills once (also those killed by your group)
    if GetLootSourceInfo then
      local src = { pcall(GetLootSourceInfo, slot) }
      if src[1] then
        for i = 2, #src, 2 do
          local guid = src[i]
          local npcID = parseGUID(guid)
          if npcID and rememberGUID(guid) then addKill(npcID) end
        end
      end
    end
  end
  activity()
  if Farm.onLootOpen then run("onLootOpen", Farm.onLootOpen) end
end

local function onLootSlotCleared(slot)
  local l = lootSlots[slot]
  log(false, "slot %s cleared: %s", show(slot), l and ("item " .. l.id) or "not known")
  if not l then return end
  lootSlots[slot] = false
  addItem(l.id, l.count)
  recentSlots[l.id] = (recentSlots[l.id] or 0) + l.count
  if C_Timer and C_Timer.After then
    C_Timer.After(5, function()
      local left = (recentSlots[l.id] or 0) - l.count
      recentSlots[l.id] = left > 0 and left or nil
    end)
  end
end

local function onMoney()
  local m = GetMoney and GetMoney() or 0
  log(false, "money %s (was %s), loot open %s, after close %s", show(m), show(lootMoney), tostring(lootOpen),
    tostring(clock() <= lootUntil))
  local gained = m - lootMoney
  lootMoney = m
  if not lootOpen and clock() > lootUntil then return end
  if gained <= 0 or Farm.InTown() then return end
  autoStart()
  local s = session()
  if s.running then s.copper = (s.copper or 0) + gained end
  local spot = spotRec(currentSpotKey())
  if spot then spot.copper = (spot.copper or 0) + gained end
  activity()
end

local function onLootClosed()
  lootOpen = false
  lootUntil = clock() + LOOT_GRACE
  wipe(lootSlots)
  if Farm.onLootClose then run("onLootClose", Farm.onLootClose) end
end

-- "You receive loot: %s." / "%sx%d." as patterns (quest rewards and crafted items use other lines)
local function toPattern(fmt)
  if type(fmt) ~= "string" then return nil end
  fmt = fmt:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  fmt = fmt:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. fmt .. "$"
end
local LOOT_MULTI = toPattern(_G["LOOT_ITEM_SELF_MULTIPLE"])
local LOOT_SINGLE = toPattern(_G["LOOT_ITEM_SELF"])
Farm.toPattern = toPattern

-- A loot line: counts the item a second later unless its slot was counted already.
local function onLootChat(msg)
  log(false, "loot line %s", show(msg))
  if type(msg) ~= "string" or isSecret(msg) then return end
  local link, count
  if LOOT_MULTI then link, count = msg:match(LOOT_MULTI) end
  if not link and LOOT_SINGLE then link = msg:match(LOOT_SINGLE) end
  local id = link and tonumber(link:match("item:(%d+)"))
  if not id then return end
  count = tonumber(count) or 1
  local function check()
    local seen = recentSlots[id] or 0
    local covered = min(seen, count)
    if covered > 0 then recentSlots[id] = seen - covered > 0 and (seen - covered) or nil end
    if count - covered > 0 then addItem(id, count - covered, "loot line") end
  end
  if C_Timer and C_Timer.After then C_Timer.After(1, function() pcall(check) end) else check() end
end

---------------------------------------------------------------------------
-- XP (quest rewards are left out: they are no farming XP)
---------------------------------------------------------------------------

local xpLast, xpMaxLast, levelLast
-- Quest reward XP (QUEST_TURNED_IN) not yet matched with its XP update. It is only held for
-- QUEST_XP_HOLD seconds: a reward that never shows as XP (XP locked, the level cap) would
-- otherwise eat the XP of the next kills.
local QUEST_XP_HOLD = 5
local questXP, questXPAt = 0, 0

local function onXP()
  local xp, xpMax, lvl = UnitXP("player") or 0, UnitXPMax("player") or 0, UnitLevel("player") or 0
  if isSecret(xp) or isSecret(xpMax) then return end
  local gained = 0
  -- a seed read while XP was still 0 (login) is no start value: the whole bar would count as gained
  if xpLast and levelLast and (xpMaxLast or 0) > 0 then
    if lvl > levelLast then
      gained = max(0, (xpMaxLast or 0) - xpLast) + xp
    elseif lvl == levelLast and xp > xpLast then
      gained = xp - xpLast
    end
  end
  xpLast, xpMaxLast, levelLast = xp, xpMax, lvl
  if gained <= 0 then return end
  if questXP > 0 and now() - questXPAt > QUEST_XP_HOLD then questXP = 0 end
  if questXP > 0 then
    local q = min(questXP, gained)
    questXP = questXP - q
    gained = gained - q
    if gained <= 0 then return end
  end
  -- in a town neither XP nor time count (the start values above still move on)
  if Farm.InTown() then return end
  autoStart()
  local s = session()
  if s.running then
    s.xp = (s.xp or 0) + gained
    if lastKill and not lastKill[3] and now() - lastKill[2] <= XP_PAIR then
      creditXP(lastKill[1], gained)
      lastKill[3] = true
    else
      pendingXP = { gained, now() }
    end
    log(false, "xp +%d", gained)
  end
  local spot = spotRec(currentSpotKey())
  if spot then spot.xp = (spot.xp or 0) + gained end
  activity()
end

---------------------------------------------------------------------------
-- nameplates: mob levels, kills and respawns
---------------------------------------------------------------------------

local plates = {}   -- unit token -> { guid, npc, name, level, spot }
local seen = {}     -- guid -> true: mobs already seen alive (a respawn is a new guid)
local seenN = 0
local deaths = {}   -- spot key -> npcID -> list of death times not paired with a respawn yet

-- A unit query's answer, or nil when the game hides it (secret values can't even be compared).
local function plain(f, ...)
  if not f then return nil end
  local v = f(...)
  if isSecret(v) then return nil end
  return v
end

-- Creature types that are no mobs: Critter, Totem, Non-combat Pet. The type's name is in the client's
-- language, so the ID (second answer) decides; the names are for a client that gives none.
local NO_MOB_ID = { [8] = true, [11] = true, [12] = true }
local NO_MOB_NAME = { Critter = true, Totem = true, ["Non-combat Pet"] = true, -- enUS
  Kleintier = true, Haustier = true, -- deDE
  ["Существо"] = true, ["Тотем"] = true, ["Спутник"] = true } -- ruRU

local function isCritter(unit)
  if not UnitCreatureType then return false end
  local name, id = UnitCreatureType(unit)
  if not isSecret(id) and id and NO_MOB_ID[id] then return true end
  return not isSecret(name) and name ~= nil and NO_MOB_NAME[name] == true
end

-- Enemy NPC worth counting. Hidden answers (in combat some are secret) don't rule a mob out.
local function isFoe(unit)
  if plain(UnitCanAttack, "player", unit) == false then return false end
  if plain(UnitIsPlayer, unit) then return false end
  return not isCritter(unit)
end

local function median(list)
  local n = #list
  if n == 0 then return nil end
  local c = {}
  for i = 1, n do c[i] = list[i] end
  tsort(c)
  if n % 2 == 1 then return c[(n + 1) / 2] end
  return (c[n / 2] + c[n / 2 + 1]) / 2
end
Farm.median = median

-- Median respawn of a spot (all mob kinds and layers): seconds, number of samples.
function Farm.Respawn(spot)
  local list = {}
  for _, smp in ipairs(spot and spot.samples or {}) do
    -- samples of the first test builds without the GUID spawn time ({ sec, layer, 0 }) don't count
    if type(smp) ~= "table" then list[#list + 1] = smp elseif smp[3] ~= 0 then list[#list + 1] = smp[1] end
  end
  return median(list), #list
end

function Farm.IsHyper(respawn, n)
  return respawn ~= nil and (n or 0) >= 3 and respawn <= Farm.Setting("hyperSec", Farm.HYPER_SEC)
end

local function addSample(spot, sec, layer, exact)
  local list = spot.samples
  list[#list + 1] = { floor(sec + 0.5), layer, exact and 1 or 0 }
  while #list > SAMPLES_KEPT do tremove(list, 1) end
end

-- A new mob of a kind that died here before: one respawn sample.
local function pairRespawn(key, npcID, born, layer, exact)
  local byNpc = deaths[key]
  local list = byNpc and byNpc[npcID]
  if not list or #list == 0 then return end
  local t = now()
  -- drop deaths too old to pair
  while list[1] and t - list[1] > RESPAWN_MAX do tremove(list, 1) end
  local d = list[1]
  if not d or born < d then return end
  local sec = born - d
  if sec < RESPAWN_MIN or sec > RESPAWN_MAX then return end
  tremove(list, 1)
  local spot = spotRec(key)
  if spot then addSample(spot, sec, layer, exact) end
  if Farm.onRespawn then pcall(Farm.onRespawn, key, sec) end
end
Farm.pairRespawn = pairRespawn

local function rememberSeen(guid)
  if seen[guid] then return false end
  seenN = seenN + 1
  if seenN > GUID_MEMORY then wipe(seen); seenN = 1 end
  seen[guid] = true
  return true
end


local function onPlateAdded(unit)
  if type(unit) ~= "string" or not isFoe(unit) then return end
  local guid = UnitGUID(unit)
  local npcID, layer, spawnUID = parseGUID(guid)
  if not npcID then return end
  local rawLevel, rawName = UnitLevel(unit), UnitName(unit)
  local level = (not isSecret(rawLevel)) and rawLevel or nil
  local name = (not isSecret(rawName)) and rawName or nil
  local key = currentSpotKey()
  plates[unit] = { guid = guid, npc = npcID, name = name, level = level, spot = key }
  local spot = spotRec(key)
  if spot and type(level) == "number" and level > 0 and spot.mobs then
    local m = spot.mobs[npcID] or { kills = 0 }
    spot.mobs[npcID] = m
    if name then m.name = name end
    m.min = min(m.min or level, level)
    m.max = max(m.max or level, level)
  end
  if plain(UnitIsDead, unit) then return end
  if not rememberSeen(guid) then return end
  local serverNow = GetServerTime and GetServerTime() or now()
  local born = spawnTime(spawnUID, serverNow)
  log(false, "mob %s: spawn %s, server time %d", guid, tostring(born and (serverNow - born) .. " s ago"), serverNow)
  -- Without the spawn time from the GUID no sample: the moment a nameplate first shows says
  -- nothing about when the mob spawned (it may have stood out of range for minutes).
  if not born then return end
  pairRespawn(key, npcID, born - serverNow + now(), layer, true)
end

local function onPlateRemoved(unit)
  local p = plates[unit]
  plates[unit] = nil
  if not p then return end
  local dead = UnitIsDead and UnitIsDead(unit)
  if isSecret(dead) or not dead then return end
  local key = p.spot or currentSpotKey()
  deaths[key] = deaths[key] or {}
  local list = deaths[key][p.npc] or {}
  deaths[key][p.npc] = list
  list[#list + 1] = now()
  if #list > 40 then tremove(list, 1) end
  -- a kill of yours or your group's: not tapped by someone else
  local denied = UnitIsTapDenied and UnitIsTapDenied(unit)
  if not isSecret(denied) and not denied and rememberGUID(p.guid) then
    addKill(p.npc, p.name, p.level)
  end
end

---------------------------------------------------------------------------
-- numbers for the windows
---------------------------------------------------------------------------

-- Gold per hour, XP per hour and more of a record with active, copper, xp, kills, items.
function Farm.Rates(rec)
  local hours = (rec.active or 0) / 3600
  local itemsValue, vendorPart, ahPart, missing = Farm.ItemsValue(rec.items)
  local gold = (rec.copper or 0) + itemsValue
  local r = { hours = hours, copper = rec.copper or 0, items = itemsValue, vendor = vendorPart, ah = ahPart,
    missing = missing, gold = gold, xp = rec.xp or 0, kills = rec.kills or 0 }
  if hours >= 1 / 60 then
    r.gph = gold / hours
    r.xph = (rec.xp or 0) / hours
    r.kph = (rec.kills or 0) / hours
  end
  return r
end

-- Level range of a spot's mobs.
function Farm.SpotLevels(spot)
  local lo, hi
  for _, m in pairs(spot.mobs or {}) do
    if type(m) == "table" and m.min then
      lo = lo and min(lo, m.min) or m.min
      hi = hi and max(hi, m.max or m.min) or (m.max or m.min)
    end
  end
  return lo, hi
end

-- The mob killed most at a spot.
function Farm.SpotMainMob(spot)
  local best, bestN
  for _, m in pairs(spot.mobs or {}) do
    if type(m) == "table" and m.name and (m.kills or 0) > (bestN or -1) then best, bestN = m.name, m.kills or 0 end
  end
  return best
end

-- English plural of a mob name's last word: Thug -> Thugs, Harpy -> Harpies, Wolf -> Wolves.
local function plural(name)
  -- only English names take an English "s": on every other client they stay as the game writes them
  if not (GetLocale() or "enUS"):find("^en") then return name end
  local irregular = { Wolf = "Wolves", Thief = "Thieves", Dwarf = "Dwarves", Elf = "Elves", Mouse = "Mice" }
  local head, last = name:match("^(.-)(%S+)$")
  if not last then return name end
  if irregular[last] then return head .. irregular[last] end
  if last:match("man$") then return head .. last:sub(1, -4) .. "men" end
  if last:match("[^aeiou]y$") then return head .. last:sub(1, -2) .. "ies" end
  if last:match("[sx]$") or last:match("[cs]h$") then return head .. last .. "es" end
  return head .. last .. "s"
end
Farm.plural = plural

-- A title from the mobs killed at a spot, for spots without a place name: the main mob in the
-- plural ("Murloc Streamrunners"), or the word most of them share ("Defias", "Plainstriders").
function Farm.SpotMobTitle(spot)
  local list, total = {}, 0
  for _, m in pairs(spot.mobs or {}) do
    if type(m) == "table" and type(m.name) == "string" and m.name ~= "" then
      list[#list + 1] = m
      total = total + (m.kills or 0) + 1
    end
  end
  if #list == 0 then return nil end
  table.sort(list, function(x, y) return (x.kills or 0) > (y.kills or 0) end)
  if #list == 1 then return plural(list[1].name) end
  -- a word shared by the mobs that make up most of the kills
  local first, last = {}, {}
  for _, m in ipairs(list) do
    local w = (m.kills or 0) + 1
    local f, l = m.name:match("^(%S+)"), m.name:match("(%S+)$")
    if f then first[f] = (first[f] or 0) + w end
    if l then last[l] = (last[l] or 0) + w end
  end
  local bestF, nF, bestL, nL = nil, 0, nil, 0
  for k, v in pairs(first) do if v > nF then bestF, nF = k, v end end
  for k, v in pairs(last) do if v > nL then bestL, nL = k, v end end
  if nL >= total * 0.6 and nL >= nF then return plural(bestL) end
  if nF >= total * 0.6 then return bestF end
  return plural(list[1].name)
end

function Farm.SpotName(spot, key)
  local sub = spot.sub
  if type(sub) ~= "string" or sub == "" then
    -- a spot on the grid has no place name: it is named after its mobs, else after the cell
    sub = Farm.SpotMobTitle(spot)
    local cell = not sub and type(key) == "string" and key:match("|~(%d+,%d+)$")
    if cell then
      local cx, cy = cell:match("(%d+),(%d+)")
      sub = (L["Spot at %d, %d"]):format(tonumber(cx) * 5 + 2, tonumber(cy) * 5 + 2)
    end
    sub = sub or ""
  end
  local zone = spot.zone
  if (type(zone) ~= "string" or zone == "") and spot.map and C_Map and C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(spot.map)
    zone = info and info.name or "?"
  end
  if sub == "" then return zone or "?" end
  return sub .. " (" .. (zone or "?") .. ")"
end

function Farm.CurrentSpot()
  local key = currentSpotKey()
  return key, db().spots[key]
end

-- Drops own spots not farmed for SPOT_DAYS days and keeps item lists short.
function Farm.Prune()
  local d = db()
  local cut = now() - SPOT_DAYS * 86400
  for key, s in pairs(d.spots) do
    if type(s) ~= "table" or (s.last or s.first or 0) < cut then
      d.spots[key] = nil
    else
      local n = 0
      for _ in pairs(s.items or {}) do n = n + 1 end
      if n > SPOT_ITEMS_MAX then
        local list = {}
        for id, c in pairs(s.items) do list[#list + 1] = { id, c * (Farm.ItemPrice(id) or 0) } end
        tsort(list, function(a, b) return a[2] > b[2] end)
        for i = SPOT_ITEMS_MAX + 1, #list do s.items[list[i][1]] = nil end
      end
    end
  end
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
Farm.frame = ev
for _, e in ipairs({ "PLAYER_LOGIN", "LOOT_READY", "LOOT_OPENED", "LOOT_SLOT_CLEARED", "CHAT_MSG_LOOT", "LOOT_CLOSED", "PLAYER_MONEY",
  "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED", "QUEST_TURNED_IN", "PLAYER_REGEN_DISABLED",
  "PLAYER_ENTERING_WORLD", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP",
  "MERCHANT_SHOW", "TAXIMAP_OPENED", "QUEST_DETAIL", "QUEST_COMPLETE", "TRAINER_SHOW", "BANKFRAME_OPENED" }) do
  pcall(ev.RegisterEvent, ev, e)
end

local function onEvent(_, event, a1, a2)
  if event == "LOOT_READY" or event == "LOOT_OPENED" then
    run(event, onLootOpened, event)
  elseif event == "CHAT_MSG_LOOT" then
    run(event, onLootChat, a1)
  elseif event == "LOOT_SLOT_CLEARED" then
    run(event, onLootSlotCleared, a1)
  elseif event == "LOOT_CLOSED" then
    onLootClosed()
  elseif event == "PLAYER_MONEY" then
    run(event, onMoney)
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    run(event, onPlateAdded, a1)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    run(event, onPlateRemoved, a1)
  elseif event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" then
    run(event, onXP)
  elseif event == "MERCHANT_SHOW" or event == "TAXIMAP_OPENED" or event == "QUEST_DETAIL" or event == "QUEST_COMPLETE"
    or event == "TRAINER_SHOW" or event == "BANKFRAME_OPENED" then
    -- a vendor, flight master, quest giver, trainer or bank here: a camp or town, no grinding spot
    local okS, rec = pcall(spotRec, currentSpotKey())
    if okS and rec then rec.hub = true end
  elseif event == "QUEST_TURNED_IN" then
    local xp = tonumber(a2)
    if xp and xp > 0 then questXP, questXPAt = questXP + xp, now() end
  elseif event == "PLAYER_REGEN_DISABLED" then
    activity()
  elseif event == "PLAYER_ENTERING_WORLD" then
    spotCache = nil
    wipe(plates)
  elseif event == "PLAYER_LOGIN" then
    db()
    xpLast, xpMaxLast, levelLast = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
    pcall(Farm.Prune)
    Farm.HookVendorFloor()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() pcall(Farm.Tick) end) end
  end
end
ev:SetScript("OnEvent", onEvent)

-- for the tests
Farm.test = { addItem = addItem, onLootOpened = onLootOpened, onLootSlotCleared = onLootSlotCleared, onMoney = onMoney,
  onLootClosed = onLootClosed, onLootChat = onLootChat, onXP = onXP, onPlateAdded = onPlateAdded, onPlateRemoved = onPlateRemoved,
  deaths = deaths, setNow = function(f) now = f end, onEvent = onEvent }
