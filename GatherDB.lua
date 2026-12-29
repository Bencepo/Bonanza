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

local _, ns = ...
local floor = math.floor
local tsort = table.sort

local DB = {}
ns.GatherDB = DB

local CONTRACTS = { 8, 6 }  -- the current one, else the one that brought GetLibQuestieDB
local PER_FRAME = 3         -- object types read per frame
local CELL = 0.6            -- spawns closer than this (percent) are one node
local ASPECT = 2 / 3

DB.nodes = {}               -- uiMapID -> list of { k, id, x, y }
DB.rev = 0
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

function DB.Available() return library() ~= nil end

function DB.Name(id)
  local l = lib
  if not l then return nil end
  local ok, name = pcall(l.Object.name, id)
  if ok and type(name) == "string" and name ~= "" and not name:find("|", 1, true) then return name end
  return nil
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

local function addObject(job)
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
          local cell = ("%d:%d:%d:%d"):format(map, job.key, floor(x / CELL), floor(y * ASPECT / CELL))
          if not seen[cell] then
            seen[cell] = true
            local nodes = DB.nodes[map] or {}
            DB.nodes[map] = nodes
            nodes[#nodes + 1] = { k = job.k, id = job.id, x = x, y = y }
          end
        end
      end
    end
  end
end

local scheduled = false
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
  for _ = 1, PER_FRAME do
    local job = queue[at]
    if not job then break end
    at = at + 1
    pcall(addObject, job)
  end
  if not queue[at] then
    DB.state, queue, seen = "done", nil, nil
    DB.rev = DB.rev + 1
    if onStep then onStep() end
    return
  end
  -- the list fills in a few steps, without building it again every frame
  if at % 30 < PER_FRAME then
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
    if not library() then return end
    queue, at, seen = {}, 1, {}
    for id, t in pairs(ns.Gather.OBJECTS) do queue[#queue + 1] = { id = id, k = t.kind, key = t.key } end
    tsort(queue, function(a, b) return a.id < b.id end)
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
    DB.nodes, DB.rev, DB.state = {}, 0, nil
  end,
}
