-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Gathering (#71): herbalism, mining and skinning. Recorded silently, no window yet.
--
-- A gather is: the player's gathering cast succeeded, a loot window opened within PENDING
-- seconds (a game object for herbs and ore, a corpse for skinning), Farm counts the items taken.
-- Kept in BonanzaFarm.gather:
--   nodes[map] = list of { k = kind, x, y (percent of the map), id (object or creature id),
--     name, first, last, n (gathers), layer, items = {id = count}, resp = {seconds, ...},
--     skill (lowest own skill it was gathered with), level (skinned creature) }
--   zones[map] = { name, k = { [kind] = { t = seconds, n = gathers, items } } }
-- A running farm session holds the same per session in s.gather.
--
-- Respawn: the time between two own gathers of a node is only an upper bound (the node was back
-- at least that early, maybe much earlier). Never show it as the respawn time.
--
-- Sharing: Gather.Encode and Gather.Decode only. Nothing is sent or received yet.

local _, ns = ...
local Farm, Share = ns.Farm, ns.Share
local floor, min, sqrt = math.floor, math.min, math.sqrt
local tsort, tremove = table.sort, table.remove

local Gather = {}
ns.Gather = Gather

local HERB, ORE, SKIN = 1, 2, 3
Gather.HERB, Gather.ORE, Gather.SKIN = HERB, ORE, SKIN

local VERSION = 1
local PENDING = 5          -- seconds from the cast to its loot window
local LOOT_TAIL = 2        -- items still counted this long after the window closed (loot line)
local REHIT = 120          -- the same node again within this is the same harvest (a vein takes hits)
local RESPAWN_MAX = 2 * 3600
local SAMPLES_KEPT = 5
local GAP_MAX = 5 * 60     -- a longer pause between two gathers is not gathering time
local STRETCH_START = 60   -- time assumed for the first gather after a pause (search and cast)
local RATE_MIN_N = 3       -- gold per hour needs this many gathers
local MERGE_NODE = 0.6     -- same node: distance in percent of the map width
local MERGE_SKIN = 3       -- same skinning ground
local NODES_MAX = 1500     -- nodes kept in all, the longest not gathered go first
local NODES_DROP = 50
local ROUTE_MAX = 60
local OPT_PASSES = 20
local ASPECT = 2 / 3       -- zone maps are 3:2, so a percent of height is shorter than of width

local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local now = function() return time() end

-- A value of the game, or nil when it is secret or of another type.
local function plain(v, kind)
  if isSecret(v) or type(v) ~= kind then return nil end
  return v
end

---------------------------------------------------------------------------
-- saved data
---------------------------------------------------------------------------

local function db()
  local d = Farm.db()
  local g = d.gather
  if type(g) ~= "table" or g.v ~= VERSION then
    g = { v = VERSION }
    d.gather = g
  end
  g.nodes = type(g.nodes) == "table" and g.nodes or {}
  g.zones = type(g.zones) == "table" and g.zones or {}
  return g
end
Gather.db = db

---------------------------------------------------------------------------
-- the gathering spells
---------------------------------------------------------------------------

-- Classic spell IDs (checked on Wowhead / classicdb; not confirmed in WoW Forever). Other ranks
-- are matched by the name the game gives the cast spell.
local SPELLS = { [2366] = HERB, [2575] = ORE, [2576] = ORE, [3564] = ORE, [10248] = ORE,
  [8613] = SKIN, [10768] = SKIN }
local BASE = { [HERB] = 2366, [ORE] = 2575, [SKIN] = 8613 }

local function spellName(id)
  local f = C_Spell and C_Spell.GetSpellName or _G["GetSpellInfo"]
  if not f then return nil end
  local ok, name = pcall(f, id)
  return ok and plain(name, "string") or nil
end

-- Kind of a cast spell, or nil.
function Gather.SpellKind(id)
  id = plain(id, "number")
  if not id then return nil end
  if SPELLS[id] then return SPELLS[id] end
  local name = spellName(id)
  if not name then return nil end
  for kind, base in pairs(BASE) do
    if spellName(base) == name then return kind end
  end
  return nil
end

---------------------------------------------------------------------------
-- required skill (Classic values, NOT verified for WoW Forever)
---------------------------------------------------------------------------

-- Node names (enUS). Source: warcraftmaps.com/professions/gathering-skill-levels (Dec 2026), which
-- says it read them from Forever's files; not checked in game.
local SKILL = {
  [HERB] = {
    ["Peacebloom"] = 1, ["Silverleaf"] = 1, ["Earthroot"] = 15, ["Mageroyal"] = 50, ["Briarthorn"] = 70,
    ["Stranglekelp"] = 85, ["Bruiseweed"] = 100, ["Wild Steelbloom"] = 115, ["Grave Moss"] = 120,
    ["Kingsblood"] = 125, ["Liferoot"] = 150, ["Fadeleaf"] = 160, ["Goldthorn"] = 170,
    ["Khadgar's Whisker"] = 185, ["Wintersbite"] = 195, ["Firebloom"] = 205, ["Purple Lotus"] = 210,
    ["Arthas' Tears"] = 220, ["Sungrass"] = 230, ["Blindweed"] = 235, ["Ghost Mushroom"] = 245,
    ["Gromsblood"] = 250, ["Golden Sansam"] = 260, ["Dreamfoil"] = 270, ["Mountain Silversage"] = 280,
    ["Plaguebloom"] = 285, ["Icecap"] = 290, ["Black Lotus"] = 300,
  },
  [ORE] = {
    ["Copper Vein"] = 1, ["Tin Vein"] = 65, ["Incendicite Mineral Vein"] = 65, ["Silver Vein"] = 75,
    ["Iron Deposit"] = 125, ["Indurium Mineral Vein"] = 150, ["Gold Vein"] = 155, ["Mithril Deposit"] = 175,
    ["Truesilver Deposit"] = 230, ["Dark Iron Deposit"] = 230, ["Small Thorium Vein"] = 245,
    ["Rich Thorium Vein"] = 275, ["Hakkari Thorium Vein"] = 275,
  },
}
Gather.SKILL = SKILL

-- Skill needed to skin a creature of a level (Classic server rule, unconfirmed for Forever).
function Gather.SkinSkill(level)
  if type(level) ~= "number" or level < 1 then return nil end
  if level <= 10 then return 1 end
  if level <= 20 then return (level - 10) * 10 end
  return level * 5
end

-- Skill a node needs: from the table (herbs, ore) or the level (skinning); else the lowest own
-- skill it was gathered with; nil when unknown.
function Gather.RequiredSkill(node)
  if node.k == SKIN then return Gather.SkinSkill(node.level) or node.skill end
  local t, name = SKILL[node.k], node.name
  if t and name then
    local v = t[name] or t[(name:gsub("^Ooze Covered ", ""))]
    if v then return v end
  end
  return node.skill
end

-- Node types of a kind (HERB or ORE) that a skill level can gather, the highest first.
function Gather.TypesForSkill(kind, skill)
  local list = {}
  for name, req in pairs(SKILL[kind] or {}) do
    if req <= (skill or 0) then list[#list + 1] = { name = name, skill = req } end
  end
  tsort(list, function(a, b)
    if a.skill ~= b.skill then return a.skill > b.skill end
    return a.name < b.name
  end)
  return list
end

-- The character's skill in a gathering profession, or nil (not learned, or the game does not tell).
local LINES = { [HERB] = 182, [ORE] = 186, [SKIN] = 393 } -- SkillLine IDs (warcraft.wiki.gg)
function Gather.Skill(kind)
  local ok, rank = pcall(function()
    if GetProfessions and GetProfessionInfo then
      local p = { GetProfessions() }
      for i = 1, 6 do
        if p[i] then
          local _, _, level, _, _, _, line = GetProfessionInfo(p[i])
          if line == LINES[kind] then return level end
        end
      end
    end
    local T = C_TradeSkillUI
    local info = T and T.GetProfessionInfoBySkillLineID and T.GetProfessionInfoBySkillLineID(LINES[kind])
    return info and info.skillLevel
  end)
  rank = ok and plain(rank, "number") or nil
  return rank and rank > 0 and rank or nil
end

---------------------------------------------------------------------------
-- nodes
---------------------------------------------------------------------------

local function distance(ax, ay, bx, by)
  local dx, dy = ax - bx, (ay - by) * ASPECT
  return sqrt(dx * dx + dy * dy)
end

local function sameType(a, b)
  if a.k ~= b.k then return false end
  if a.id and b.id then return a.id == b.id end
  if a.name and b.name then return a.name == b.name end
  return true
end

-- The closest node of the same type within reach.
function Gather.Find(map, probe)
  local best, bestD = nil, probe.k == SKIN and MERGE_SKIN or MERGE_NODE
  for _, node in ipairs(db().nodes[map] or {}) do
    if sameType(node, probe) then
      local d = distance(node.x, node.y, probe.x, probe.y)
      if d <= bestD then best, bestD = node, d end
    end
  end
  return best
end

local nodeCount -- counted once, then kept
local function countNodes()
  if not nodeCount then
    nodeCount = 0
    for _, list in pairs(db().nodes) do nodeCount = nodeCount + #list end
  end
  return nodeCount
end

function Gather.Prune()
  nodeCount = nil
  local n = countNodes()
  if n <= NODES_MAX then return end
  local all = {}
  for _, list in pairs(db().nodes) do
    for _, node in ipairs(list) do all[#all + 1] = node end
  end
  tsort(all, function(a, b) return (a.last or 0) < (b.last or 0) end)
  local drop = {}
  for i = 1, min(#all, n - NODES_MAX + NODES_DROP) do drop[all[i]] = true end
  for map, list in pairs(db().nodes) do
    for i = #list, 1, -1 do
      if drop[list[i]] then tremove(list, i) end
    end
    if #list == 0 then db().nodes[map] = nil end
  end
  nodeCount = nil
end

-- One gather at a place: merged into a known node or a new one. Returns the node.
function Gather.AddNode(map, probe, t)
  local node = Gather.Find(map, probe)
  if node then
    local gap = t - (node.last or t)
    if node.k == SKIN then
      node.n = (node.n or 1) + 1 -- every corpse is its own
    elseif gap >= REHIT then
      node.n = (node.n or 1) + 1
      -- only on the same layer: another layer has its own copy of the node
      if gap <= RESPAWN_MAX and node.layer == probe.layer then
        node.resp = node.resp or {}
        node.resp[#node.resp + 1] = gap
        while #node.resp > SAMPLES_KEPT do tremove(node.resp, 1) end
      end
    end
    node.last, node.layer = t, probe.layer
    node.name = node.name or probe.name
    node.id = node.id or probe.id
    node.level = probe.level or node.level
    if probe.skill then node.skill = min(node.skill or probe.skill, probe.skill) end
    return node
  end
  countNodes()
  node = { k = probe.k, x = probe.x, y = probe.y, id = probe.id, name = probe.name, layer = probe.layer,
    level = probe.level, skill = probe.skill, first = t, last = t, n = 1, items = {} }
  local list = db().nodes[map] or {}
  db().nodes[map] = list
  list[#list + 1] = node
  nodeCount = nodeCount + 1
  if nodeCount > NODES_MAX then Gather.Prune() end
  return node
end

-- The shortest time seen between two gathers of a node: it was back within this, or earlier.
function Gather.BackWithin(node)
  local best
  for _, v in ipairs(node and node.resp or {}) do
    if not best or v < best then best = v end
  end
  return best
end

---------------------------------------------------------------------------
-- gold per hour
---------------------------------------------------------------------------

-- Gold per hour of a record { t = seconds, n = gathers, items }: value, per hour (nil until there
-- are RATE_MIN_N gathers). value: function(items) -> copper, default Farm's price sources.
function Gather.Rate(rec, value)
  if type(rec) ~= "table" then return 0, nil end
  local total = (value or Farm.ItemsValue)(rec.items or {}) or 0
  if (rec.n or 0) < RATE_MIN_N or (rec.t or 0) <= 0 then return total, nil end
  return total, total * 3600 / rec.t
end

local function addTo(list, sum)
  for _, kind in ipairs({ HERB, ORE, SKIN }) do
    local r = list and list[kind]
    if r then
      sum.t, sum.n = sum.t + (r.t or 0), sum.n + (r.n or 0)
      for id, c in pairs(r.items or {}) do sum.items[id] = (sum.items[id] or 0) + c end
    end
  end
end

local function rateOf(list, kind, value)
  if kind then return Gather.Rate(list and list[kind], value) end
  local sum = { t = 0, n = 0, items = {} }
  addTo(list, sum)
  return Gather.Rate(sum, value)
end

-- The running or last farm session's gathering: value, per hour. kind nil: all three.
function Gather.SessionRate(kind, value)
  local g = Farm.session().gather
  return rateOf(g and g.k, kind, value)
end

function Gather.ZoneRate(map, kind, value)
  local z = db().zones[map]
  return rateOf(z and z.k, kind, value)
end

-- Zones with known nodes a skill level can gather: { map, name, nodes, unknown (skill not known,
-- counted in nodes too: none), gph }, the best gold per hour first.
function Gather.ZonesForSkill(kind, skill, value)
  local out = {}
  for map, list in pairs(db().nodes) do
    local n, unknown = 0, 0
    for _, node in ipairs(list) do
      if node.k == kind then
        local req = Gather.RequiredSkill(node)
        if not req then
          unknown = unknown + 1
        elseif req <= (skill or 0) then
          n = n + 1
        end
      end
    end
    if n > 0 or unknown > 0 then
      local _, gph = Gather.ZoneRate(map, kind, value)
      local z = db().zones[map]
      out[#out + 1] = { map = map, name = z and z.name, nodes = n, unknown = unknown, gph = gph }
    end
  end
  tsort(out, function(a, b)
    if (a.gph or -1) ~= (b.gph or -1) then return (a.gph or -1) > (b.gph or -1) end
    if a.nodes ~= b.nodes then return a.nodes > b.nodes end
    return a.map < b.map
  end)
  return out
end

---------------------------------------------------------------------------
-- route: a round through the nodes (nearest neighbour, then 2-opt)
---------------------------------------------------------------------------

-- nodes: list of { x, y }. Returns the nodes in walking order (a round), beginning with the one
-- nearest to x, y (the player); at most ROUTE_MAX, the most recently gathered ones.
function Gather.Route(nodes, x, y)
  local pool = {}
  for i = 1, #(nodes or {}) do pool[i] = nodes[i] end
  if #pool > ROUTE_MAX then
    tsort(pool, function(a, b) return (a.last or 0) > (b.last or 0) end)
    for i = #pool, ROUTE_MAX + 1, -1 do pool[i] = nil end
  end
  if #pool == 0 then return pool end
  local function d(a, b) return distance(a.x, a.y, b.x, b.y) end
  local function takeNearest(from)
    local best, bestD = 1, nil
    for i, node in ipairs(pool) do
      local v = d(from, node)
      if not bestD or v < bestD then best, bestD = i, v end
    end
    return tremove(pool, best)
  end
  local route = { takeNearest({ x = x or pool[1].x, y = y or pool[1].y }) }
  while #pool > 0 do route[#route + 1] = takeNearest(route[#route]) end
  -- 2-opt on the round; route[1] stays first
  local n = #route
  for _ = 1, OPT_PASSES do
    local better = false
    for i = 2, n - 1 do
      for j = i + 1, n do
        local a, b, c, e = route[i - 1], route[i], route[j], route[j % n + 1]
        if d(a, c) + d(b, e) < d(a, b) + d(c, e) - 1e-9 then
          local l, r = i, j
          while l < r do
            route[l], route[r] = route[r], route[l]
            l, r = l + 1, r - 1
          end
          better = true
        end
      end
    end
    if not better then break end
  end
  return route
end

---------------------------------------------------------------------------
-- recording
---------------------------------------------------------------------------

local sentName, sentSpell -- the cast's target, from UNIT_SPELLCAST_SENT
local pending             -- a successful cast waiting for its loot window
local open                -- the gather whose loot is being taken
local lastGather          -- { map, time }: for gathering time

-- "GameObject-0-server-instance-zoneUID-id-spawnUID" or a creature GUID: type, id, layer
local function source()
  if not (GetLootSourceInfo and GetNumLootItems) then return nil end
  for slot = 1, plain(GetNumLootItems(), "number") or 0 do
    local ok, guid = pcall(GetLootSourceInfo, slot)
    guid = ok and plain(guid, "string") or nil
    if guid then
      local kind, _, _, _, layer, id = strsplit("-", guid)
      return kind, tonumber(id), layer
    end
  end
  return nil
end

-- The level of a skinned creature, from what Farm saw on its nameplate.
local function creatureLevel(id)
  if not id then return nil end
  for _, spot in pairs(Farm.db().spots) do
    local m = type(spot) == "table" and type(spot.mobs) == "table" and spot.mobs[id]
    if type(m) == "table" and m.max then return m.max end
  end
  return nil
end

local function onSent(unit, target, spellID)
  if plain(unit, "string") ~= "player" then return end
  sentName, sentSpell = plain(target, "string"), plain(spellID, "number")
  if sentName == "" then sentName = nil end
end

local function onSucceeded(unit, spellID)
  if plain(unit, "string") ~= "player" then return end
  local kind = Gather.SpellKind(spellID)
  if not kind then return end
  pending, open = nil, nil
  local name = sentSpell == spellID and sentName or nil
  sentName, sentSpell = nil, nil
  if Farm.InTown() then return end
  local _, map, zone, _, x, y = Farm.whereAmI()
  map, x, y = plain(map, "number"), plain(x, "number"), plain(y, "number")
  -- no position (instances): nothing to record
  if not (map and x and y) or (x == 0 and y == 0) then return end
  pending = { k = kind, map = map, zone = zone, x = floor(x * 10 + 0.5) / 10, y = floor(y * 10 + 0.5) / 10,
    name = name, time = now() }
end

local function onLootOpen()
  local p = pending
  if not p then
    -- another window than the gather's: it gets no more items (LOOT_READY and LOOT_OPENED
    -- both come for the gather's own window, the second one has the same source)
    if open and open.closed then open = nil end
    return
  end
  if now() - p.time > PENDING then pending = nil return end
  local from, id, layer = source()
  if from then
    local corpse = from == "Creature" or from == "Vehicle"
    if (p.k == SKIN) ~= corpse then return end -- not this cast's loot
  end
  pending = nil
  local probe = { k = p.k, x = p.x, y = p.y, name = p.name, id = id, layer = layer, skill = Gather.Skill(p.k) }
  if p.k == SKIN then probe.level = creatureLevel(id) end
  local known = p.k ~= SKIN and Gather.Find(p.map, probe)
  local rehit = known and p.time - known.last < REHIT or false
  open = { rehit = rehit, node = Gather.AddNode(p.map, probe, p.time), map = p.map, zone = p.zone, k = p.k, time = p.time }
end

local function onLootClose()
  if open then open.closed = now() end
end

-- Adds one gather's time and items to a { [kind] = rec } table.
local function count(list, kind, dt, newNode, itemID, n)
  local r = list[kind] or { t = 0, n = 0, items = {} }
  list[kind] = r
  if dt then r.t, r.n = r.t + dt, r.n + (newNode and 1 or 0) end
  r.items[itemID] = (r.items[itemID] or 0) + n
end

-- An item Farm counted (town and rest areas are already left out there).
local function onItem(itemID, n)
  local o = open
  if not o then return end
  if o.closed and now() - o.closed > LOOT_TAIL then open = nil return end
  local node = o.node
  node.items[itemID] = (node.items[itemID] or 0) + n
  local dt, zoneDt
  if not o.timed then
    o.timed = true
    local gap = lastGather and (o.time - lastGather.time)
    dt = (gap and gap >= 0 and gap <= GAP_MAX) and gap or STRETCH_START
    zoneDt = (lastGather and lastGather.map == o.map) and dt or STRETCH_START
    lastGather = { map = o.map, time = o.time }
  end
  local zones = db().zones
  local z = zones[o.map] or { k = {} }
  zones[o.map] = z
  if type(o.zone) == "string" and o.zone ~= "" then z.name = o.zone end
  count(z.k, o.k, zoneDt, not o.rehit, itemID, n)
  local s = Farm.session()
  if s.running then
    s.gather = type(s.gather) == "table" and s.gather or { k = {} }
    count(s.gather.k, o.k, dt, not o.rehit, itemID, n)
  end
end

---------------------------------------------------------------------------
-- sharing: encoding only. NOTHING IS SENT OR RECEIVED YET.
---------------------------------------------------------------------------

-- "1G map;kind;x*10;y*10;gathers;name", numbers in base 36. Versions before this one ignore "1G".
-- No times, no character, no items.
local MAX_LEN = 250
local NAME_MAX = 40

local function cleanName(s)
  if type(s) ~= "string" then return nil end
  if s == "" or #s > NAME_MAX or s:find("[;|%c]") then return nil end
  return s
end

function Gather.Encode(map, node)
  if type(map) ~= "number" or type(node) ~= "table" then return nil end
  local name = cleanName(node.name)
  if not name then return nil end
  local b = Share.B36
  local msg = "1G " .. table.concat({ b(map), b(node.k), b(floor(node.x * 10 + 0.5)),
    b(floor(node.y * 10 + 0.5)), b(node.n or 1), name }, ";")
  if #msg > MAX_LEN or not Gather.Decode(msg) then return nil end
  return msg
end

local function num(s, lo, hi)
  if #s > 6 or not s:match("^[0-9a-z]+$") then return nil end
  local n = tonumber(s, 36)
  if not n or n < lo or n > hi then return nil end
  return n
end

-- A received node: map and { k, x, y, n, name }, or nil when anything is off.
function Gather.Decode(text)
  if isSecret(text) or type(text) ~= "string" or #text > MAX_LEN then return nil end
  local body = text:match("^1G (.+)$")
  if not body then return nil end
  local m, k, x, y, n, name = body:match("^([^;]*);([^;]*);([^;]*);([^;]*);([^;]*);([^;]*)$")
  if not m then return nil end
  m, k, x, y, n = num(m, 1, 100000), num(k, HERB, SKIN), num(x, 0, 1000), num(y, 0, 1000), num(n, 1, 100000)
  name = cleanName(name)
  if not (m and k and x and y and n and name) then return nil end
  return m, { k = k, x = x / 10, y = y / 10, n = n, name = name }
end

---------------------------------------------------------------------------
-- events
---------------------------------------------------------------------------

Farm.onLootOpen = onLootOpen
Farm.onLootClose = onLootClose
Farm.onItem = onItem

local ev = CreateFrame("Frame")
for _, e in ipairs({ "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED" }) do
  if not (ev.RegisterUnitEvent and pcall(ev.RegisterUnitEvent, ev, e, "player")) then pcall(ev.RegisterEvent, ev, e) end
end
ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  local ok, err
  if event == "UNIT_SPELLCAST_SENT" then
    ok, err = pcall(onSent, a1, a2, a4)    -- unit, target, castGUID, spellID
  else
    ok, err = pcall(onSucceeded, a1, a3)   -- unit, castGUID, spellID
  end
  if not ok then Farm.log(true, "error in %s: %s", event, tostring(err)) end
end)

-- for the tests
Gather.test = {
  onSent = onSent, onSucceeded = onSucceeded, setNow = function(f) now = f end,
  reset = function() sentName, sentSpell, pending, open, lastGather, nodeCount = nil, nil, nil, nil, nil, nil end,
  NODES_MAX = NODES_MAX,
}
