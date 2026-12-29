-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Known herb and ore positions from QuestieDB, if the player has that addon (optional, GPL, so
-- nothing of it is copied into Bonanza or saved): read through its public API when the gathering
-- view opens, a few objects per frame, kept in memory only.
--   GetLibQuestieDB(contract, addonName) -> library or nil
--   lib.Object.spawns(objectID) -> { [areaID] = { {x, y[, phase]}, ... } }, percent of the zone map
--   lib.Object.name(objectID), lib.Object.Exists(objectID)
-- AreaID -> uiMapID: QuestieDB's support data, Support.Get("ZoneDB").private.areaIdToUiMapId (a
-- Lua table as a string, docs/api.md "Support data"). Without it: the client's own names of the
-- area (C_Map.GetAreaInfo) and of the zone maps, both in the client's language.
-- Its Forever data is already in Forever coordinates: no EraToForever here.
--
-- Also from GatherMate2_Data (Ben, Dec 29: it has the most Forever nodes, Mount Hyjal included), if the
-- player has it: load on demand, no licence given, so nothing is copied or saved either. Its globals
--   GatherMateData2HerbDB, GatherMateData2MineDB = { [uiMapID] = { [xxxxyyyy00] = GatherMate node ID } }
-- are read, never its import function (that would write into GatherMate2's own saved nodes). Without it
-- GatherMate2's own nodes (GatherMate2HerbDB, GatherMate2MineDB, same layout).

local _, ns = ...
local floor = math.floor
local tsort = table.sort

local DB = {}
ns.GatherDB = DB

local CONTRACTS = { 8, 6 }  -- the current one, else the one that brought GetLibQuestieDB
local BUDGET = 4            -- ms of reading per frame
local REDRAW = 0.5          -- seconds between two redraws of the list while reading
local CELL = 0.6            -- spawns closer than this (percent) are one node
local ASPECT = 2 / 3

DB.nodes = {}               -- uiMapID -> list of { k, id, x, y }
DB.rev = 0
DB.mapRev = {}              -- uiMapID -> changes when its nodes do
DB.state = nil              -- nil: not started, "loading", "done", "none" (no usable QuestieDB)

local lib, asked
local function library()
  if asked then return lib end
  local get = _G["GetLibQuestieDB"]
  if type(get) ~= "function" then return nil end -- may load later: ask again
  asked = true
  for _, contract in ipairs(CONTRACTS) do
    local ok, result = pcall(get, contract, "Bonanza")
    if ok and type(result) == "table" and type(result.Object) == "table" and type(result.Object.spawns) == "function" then
      lib = result
      break
    end
  end
  return lib
end

local gmInstalled, gmName

function DB.Available() return library() ~= nil or gmInstalled() end

function DB.Name(id)
  local l = lib
  if not l then return gmName(id) end
  local ok, name = pcall(l.Object.name, id)
  if ok and type(name) == "string" and name ~= "" and not name:find("|", 1, true) then return name end
  return gmName(id)
end

local areaMaps -- areaID -> uiMapID, or false
local byName   -- client zone name -> uiMapID (fallback)

local function fromSupport()
  local l = lib
  if not l then return nil end
  local ok, text = pcall(function() return l.Support.Get("ZoneDB").private.areaIdToUiMapId end)
  if not ok or type(text) ~= "string" or not loadstring then return nil end
  local chunk = loadstring(text)
  if not chunk then return nil end
  if setfenv then setfenv(chunk, {}) end -- a table of numbers needs no globals
  local ok2, t = pcall(chunk)
  return ok2 and type(t) == "table" and t or nil
end

-- uiMapID of an area, or nil.
function DB.MapOfArea(area)
  if areaMaps == nil then areaMaps = fromSupport() or false end
  if areaMaps then
    local map = areaMaps[area]
    return type(map) == "number" and map > 0 and map or nil
  end
  if not (C_Map and C_Map.GetAreaInfo and C_Map.GetMapChildrenInfo) then return nil end
  if not byName then
    byName = {}
    local ok, list = pcall(C_Map.GetMapChildrenInfo, 947, 3, true) -- Azeroth, all zones
    for _, info in ipairs(ok and list or {}) do
      if info.name and info.mapID then byName[info.name] = info.mapID end
    end
  end
  local ok, name = pcall(C_Map.GetAreaInfo, area)
  return ok and name and byName[name] or nil
end

local queue, at, seen

---------------------------------------------------------------------------
-- GatherMate2
---------------------------------------------------------------------------

-- GatherMate node ID -> object ID that stands for the type (Gather.OBJECTS). Comments: the type.
local HERBS = {
  [401] = 1618, [402] = 1617, [403] = 1619, [404] = 1620, [405] = 1621, [407] = 2045,  -- Peacebloom to Stranglekelp
  [408] = 1622, [409] = 1623, [410] = 1628, [411] = 1624, [412] = 2041, [413] = 2042,  -- Bruiseweed to Fadeleaf
  [414] = 2046, [415] = 2043, [416] = 2044, [417] = 2866, [418] = 142140, [420] = 142141, -- Goldthorn to Arthas' Tears
  [421] = 142142, [422] = 142143, [423] = 142144, [424] = 142145, [425] = 176583,      -- Sungrass to Golden Sansam
  [426] = 176584, [427] = 176586, [428] = 176587, [429] = 176588, [431] = 176589,      -- Dreamfoil to Black Lotus
  [4401] = 566786, [4402] = -4402,                                                     -- Demonsage, Marefoil
}
local ORES = {
  [201] = 1731, [202] = 1732, [203] = 1735, [204] = 1733, [205] = 1734, [206] = 2040,  -- Copper to Mithril
  [207] = 123310, [208] = 2047, [209] = 73940, [210] = 73941, [211] = 123309,          -- ooze covered, Truesilver
  [212] = 177388, [213] = 123848, [214] = 324, [215] = 175404, [217] = 165658,         -- Thorium, Dark Iron
  [218] = 2653, [219] = 1610, [220] = 19903, [225] = 181069, [226] = 181068,           -- Bloodstone to Obsidian
  [4201] = 566779,                                                                     -- Heavy Thorium
}
DB.GM_IDS = { HERBS, ORES } -- by kind

local gmChecked, gmTables
local function gatherMate()
  if gmChecked then return gmTables end
  gmChecked = true
  local A = C_AddOns
  if A and A.LoadAddOn and A.IsAddOnLoaded and not A.IsAddOnLoaded("GatherMate2_Data") then
    pcall(A.LoadAddOn, "GatherMate2_Data") -- does nothing when it is missing or switched off
  end
  local herbs = _G["GatherMateData2HerbDB"] or _G["GatherMate2HerbDB"]
  local ores = _G["GatherMateData2MineDB"] or _G["GatherMate2MineDB"]
  if type(herbs) == "table" or type(ores) == "table" then
    gmTables = { type(herbs) == "table" and herbs or {}, type(ores) == "table" and ores or {} }
  end
  return gmTables
end

function gmInstalled()
  if gmChecked then return gmTables ~= nil end
  if _G["GatherMateData2HerbDB"] or _G["GatherMate2HerbDB"] then return true end
  local A = C_AddOns
  if not (A and A.GetAddOnInfo) then return false end
  local ok, _, _, _, loadable, reason = pcall(A.GetAddOnInfo, "GatherMate2_Data")
  return ok and (loadable == true or reason == "DEMAND_LOADED")
end

-- The name in the client's language from GatherMate2's own table, or nil.
local gmNames
function gmName(id)
  if not gmNames then
    gmNames = {}
    local ok, names = pcall(function() return LibStub("AceAddon-3.0"):GetAddon("GatherMate2").reverseNodeIDs end)
    if ok and type(names) == "table" then
      for kind, group in ipairs({ "Herb Gathering", "Mining" }) do
        for gm, object in pairs(DB.GM_IDS[kind]) do
          local n = type(names[group]) == "table" and names[group][gm]
          if type(n) == "string" and n ~= "" and not n:find("|", 1, true) then gmNames[object] = n end
        end
      end
    end
  end
  return gmNames[id]
end

---------------------------------------------------------------------------
-- reading
---------------------------------------------------------------------------

-- Adds a node unless one of its type is within CELL of it (whichever addon it came from).
local function add(map, k, key, id, x, y, from)
  if not seen then return end
  local types = seen[map] or {}
  seen[map] = types
  local grid = types[key] or {}
  types[key] = grid
  local h = y * ASPECT
  local cx, cy = floor(x / CELL), floor(h / CELL)
  for i = cx - 1, cx + 1 do
    for j = cy - 1, cy + 1 do
      local p = grid[i * 1000 + j]
      if p and (p[1] - x) * (p[1] - x) + (p[2] - h) * (p[2] - h) <= CELL * CELL then return end
    end
  end
  grid[cx * 1000 + cy] = { x, h }
  local nodes = DB.nodes[map] or {}
  DB.nodes[map] = nodes
  -- also what Gather.Nodes hands out: others, q
  nodes[#nodes + 1] = { k = k, id = id, x = x, y = y, from = from, others = 0, q = from }
  DB.mapRev[map] = (DB.mapRev[map] or 0) + 1
end

-- Reading runs in a coroutine and hands the frame back after BUDGET ms.
local deadline
local function breathe()
  if deadline and debugprofilestop() > deadline then coroutine.yield() end
end

local function addZone(job)
  local ids, objects = DB.GM_IDS[job.k], ns.Gather.OBJECTS
  for coord, gm in pairs(job.zone) do
    local id = type(coord) == "number" and ids[gm]
    local t = id and objects[id]
    if t then
      add(job.map, job.k, t.key, id, floor(coord / 1000000) / 100, floor(coord % 1000000 / 100) / 100, "GatherMate2")
      breathe()
    end
  end
end

local function addObject(job)
  if job.zone then return addZone(job) end
  if not lib then return end
  local Obj = lib.Object
  if Obj.Exists and not Obj.Exists(job.id) then return end
  local spawns = Obj.spawns(job.id)
  if type(spawns) ~= "table" then return end
  for area, list in pairs(spawns) do
    local map = DB.MapOfArea(area)
    if map and type(list) == "table" then
      for _, p in ipairs(list) do
        local x, y = tonumber(p[1]), tonumber(p[2])
        -- -1, -1 marks an instance without coordinates
        if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
          add(map, job.k, job.key, job.id, x, y, "QuestieDB")
          breathe()
        end
      end
    end
  end
end

local scheduled = false
local running -- the coroutine of the job at `at`
local drawnAt = 0
local active, onStep

local function step()
  scheduled = false
  if DB.state ~= "loading" then return end
  if active and not active() then return end -- the view closed: go on when it opens again
  if InCombatLockdown and InCombatLockdown() then
    scheduled = true
    C_Timer.After(2, step)
    return
  end
  if not (queue and at) then return end
  deadline = debugprofilestop and debugprofilestop() + BUDGET or nil
  while queue[at] do
    running = running or coroutine.create(addObject)
    local ok = coroutine.resume(running, queue[at])
    if ok and coroutine.status(running) ~= "dead" then break end -- out of time, goes on in the next frame
    running = nil -- read, or an error in the other addon's data: the next one
    at = at + 1
    if deadline and debugprofilestop() > deadline then break end
  end
  if not queue[at] then
    DB.state, queue, seen, running = "done", nil, nil, nil
    DB.rev = DB.rev + 1
    if onStep then onStep() end
    return
  end
  -- the list fills in a few steps, without building it again every frame
  local now = GetTime()
  if now - drawnAt >= REDRAW then
    drawnAt = now
    DB.rev = DB.rev + 1
    if onStep then onStep() end
  end
  scheduled = true
  C_Timer.After(0, step)
end

-- Starts or resumes reading. isActive(): reading goes on while true; changed(): new nodes.
function DB.Load(isActive, changed)
  if DB.state == "done" or not (C_Timer and C_Timer.After) then return end
  active, onStep = isActive, changed
  if not DB.state then
    local quest, gm = library(), gatherMate()
    if not (quest or gm) then return end
    queue, at, seen = {}, 1, {}
    -- GatherMate2 first: more nodes; QuestieDB then adds only what is not there yet
    for kind, zones in ipairs(gm or {}) do
      for map, zone in pairs(zones) do
        if type(map) == "number" and type(zone) == "table" then
          queue[#queue + 1] = { zone = zone, map = map, k = kind, id = map * 10 + kind }
        end
      end
    end
    tsort(queue, function(a, b) return a.id < b.id end)
    local objects = {}
    for id, t in pairs(quest and ns.Gather.OBJECTS or {}) do
      if id > 0 then objects[#objects + 1] = { id = id, k = t.kind, key = t.key } end
    end
    tsort(objects, function(a, b) return a.id < b.id end)
    for _, job in ipairs(objects) do queue[#queue + 1] = job end
    DB.state = "loading"
  end
  if not scheduled then
    scheduled = true
    C_Timer.After(0, step)
  end
end

-- for the tests
DB.test = {
  reset = function()
    lib, asked, areaMaps, byName, queue, at, seen, scheduled = nil, nil, nil, nil, nil, nil, nil, false
    running, drawnAt = nil, 0
    gmChecked, gmTables, gmNames = nil, nil, nil
    DB.nodes, DB.mapRev, DB.rev, DB.state = {}, {}, 0, nil
  end,
}
