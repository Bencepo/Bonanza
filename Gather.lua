-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Gathering (#71): herbalism, mining and skinning. Recorded silently; the window is GatherUI.lua.
-- Everything is told apart by ID (spell, game object, creature, item), never by name.
--
-- A gather is: the player's gathering cast succeeded, a loot window opened within PENDING
-- seconds (a game object for herbs and ore, a corpse for skinning), Farm counts the items taken.
-- Kept in BonanzaFarm.gather:
--   nodes[map] = list of { k = kind, x, y (percent of the map), id (object or creature id),
--     name (as the client gave it), first, last, n (gathers), layer, items = {id = count},
--     resp = {seconds, ...}, skill (lowest own skill it was gathered with), level (skinned
--     creature), sent (when it was last shared) }
--   others[map] = list of { k, id, x, y, level, by = {sender token = day} }: other players' nodes
--   zones[map] = { name, k = { [kind] = { t = seconds, n = gathers, items } } }
-- A running farm session holds the same per session in s.gather.
--
-- Respawn: the time between two own gathers of a node is only an upper bound (the node was back
-- at least that early, maybe much earlier). Never show it as the respawn time.
--
-- Sharing (only with Share.GatherOn, sent and received by Share.lua): message "1G entry;entry;...",
-- entry "map,kind,id,x*10,y*10[,level]", numbers in base 36, at most BATCH entries and 250 chars.
-- No names, times, counts, items or character. Versions before this one ignore "1G".

local _, ns = ...
local L = ns.L
local Farm, Share = ns.Farm, ns.Share
local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt
local tsort, tremove, tconcat = table.sort, table.remove, table.concat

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
local OTHERS_MAX = 3000    -- other players' nodes kept at most
local SENDER_NODES = 400   -- new nodes one sender can add
local SENDERS_PER_NODE = 8
local OTHERS_DAYS = 30     -- a reported node not heard of for this long is dropped
local RESEND = 86400       -- a node gathered again is shared again after this long
local BATCH = 8            -- nodes per message
local MAX_ID = 2000000
local CARD_TIME = 5 * 60   -- the small card shows gathering this long after a gather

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
  g.others = type(g.others) == "table" and g.others or {}
  g.names = type(g.names) == "table" and g.names or {}
  return g
end
Gather.db = db

---------------------------------------------------------------------------
-- the gathering spells
---------------------------------------------------------------------------

-- Gathering cast and rank spell IDs (Forever tooltips / Wowhead). The name the game gives the cast
-- spell is only the last fallback, for a rank not listed.
local SPELLS = { [2366] = HERB, [2368] = HERB, [3570] = HERB, [11993] = HERB,
  [2575] = ORE, [2576] = ORE, [3564] = ORE, [10248] = ORE,
  [8613] = SKIN, [8617] = SKIN, [8618] = SKIN, [10768] = SKIN }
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
-- node types by game object ID
---------------------------------------------------------------------------

-- { skill, main item (0: none), object IDs... }. Object IDs, names and Forever skill values from
-- Wowhead (Forever tooltip scan in github.com/Kneasch/wow-forever-wiki, Nov 2026, and Wowhead
-- Classic object pages for IDs outside its ranges, Dec 2026); not checked in game. The first
-- object ID stands for the type. Comments name the type, the code never uses names.
local TYPES = {
  [HERB] = {
    { 1, 2447, 1618, 3724 },              -- Peacebloom
    { 1, 765, 1617, 3725 },               -- Silverleaf
    { 15, 2449, 1619, 3726 },             -- Earthroot
    { 50, 785, 1620, 3727 },              -- Mageroyal
    { 70, 2450, 1621, 3729 },             -- Briarthorn
    { 85, 3820, 2045, 618987 },           -- Stranglekelp
    { 100, 2453, 1622, 3730 },            -- Bruiseweed
    { 115, 3355, 1623 },                  -- Wild Steelbloom
    { 120, 3369, 1628 },                  -- Grave Moss
    { 125, 3356, 1624 },                  -- Kingsblood
    { 150, 3357, 2041 },                  -- Liferoot
    { 160, 3818, 2042 },                  -- Fadeleaf
    { 170, 3821, 2046 },                  -- Goldthorn
    { 185, 3358, 2043 },                  -- Khadgar's Whisker
    { 195, 3819, 2044 },                  -- Wintersbite
    { 205, 4625, 2866 },                  -- Firebloom
    { 210, 8831, 142140, 180165 },        -- Purple Lotus
    { 220, 8836, 142141, 176642 },        -- Arthas' Tears
    { 230, 8838, 142142, 176636, 180164 }, -- Sungrass
    { 235, 8839, 142143 },                -- Blindweed
    { 245, 8845, 142144 },                -- Ghost Mushroom
    { 250, 8846, 142145, 176637 },        -- Gromsblood
    { 260, 13464, 176583, 176638, 180167 }, -- Golden Sansam
    { 270, 13463, 176584, 176639, 180168 }, -- Dreamfoil
    { 280, 13465, 176586, 176640, 180166 }, -- Mountain Silversage
    { 285, 13466, 176587, 176641 },       -- Plaguebloom
    { 290, 13467, 176588 },               -- Icecap
    { 300, 13468, 176589 },               -- Black Lotus
    { 1, 0, 656160 },                     -- Wilted Peacebloom
    { 1, 0, 656161 },                     -- Stunted Silverleaf
    { 1, 0, 654624 },                     -- Hyjal Silphium
    { 1, 0, 694732 },                     -- Tomb Weed
    { 300, 248821, 566786 },              -- Demonsage (Wowhead Forever; 657410 has the same name, no skill)
    { 300, 0, -4402 },                    -- Marefoil: object ID not known yet, the ID of GatherMate2 negated
  },
  [ORE] = {
    { 1, 2770, 1731, 2055, 3763, 103713 }, -- Copper Vein
    { 65, 2771, 1732, 2054, 3764, 103711 }, -- Tin Vein
    { 65, 3340, 1610, 1667 },             -- Incendicite Mineral Vein
    { 75, 2775, 1733, 105569 },           -- Silver Vein
    { 75, 2775, 73940 },                  -- Ooze Covered Silver Vein
    { 75, 4278, 2653 },                   -- Lesser Bloodstone Deposit
    { 125, 2772, 1735 },                  -- Iron Deposit
    { 150, 5833, 19903 },                 -- Indurium Mineral Vein
    { 155, 2776, 1734, 150080, 181109 },  -- Gold Vein
    { 155, 2776, 73941 },                 -- Ooze Covered Gold Vein
    { 175, 3858, 2040, 150079, 176645 },  -- Mithril Deposit
    { 175, 3858, 123310 },                -- Ooze Covered Mithril Deposit
    { 230, 7911, 2047, 150081, 181108 },  -- Truesilver Deposit
    { 230, 7911, 123309 },                -- Ooze Covered Truesilver Deposit
    { 230, 11370, 165658 },               -- Dark Iron Deposit (skill: Classic value)
    { 245, 10620, 324, 150082, 176643 },  -- Small Thorium Vein
    { 245, 10620, 123848 },               -- Ooze Covered Thorium Vein
    { 275, 10620, 175404 },               -- Rich Thorium Vein
    { 275, 10620, 177388 },               -- Ooze Covered Rich Thorium Vein
    { 275, 10620, 180215 },               -- Hakkari Thorium Vein
    { 300, 248815, 566779 },              -- Heavy Thorium Vein
    { 305, 22202, 181068 },               -- Small Obsidian Chunk
    { 305, 22203, 181069 },               -- Large Obsidian Chunk
    { 1, 0, 656332 },                     -- Chunk of Amber
    { 1, 0, 656333 },                     -- Large Chunk of Amber
  },
}

-- object ID -> { kind, skill, item, key (first object ID of the type), ids }
local OBJECTS = {}
for kind, list in pairs(TYPES) do
  for _, row in ipairs(list) do
    local t = { kind = kind, skill = row[1], item = row[2] > 0 and row[2] or nil, key = row[3], ids = {} }
    for i = 3, #row do
      t.ids[#t.ids + 1] = row[i]
      OBJECTS[row[i]] = t
    end
  end
end
Gather.OBJECTS = OBJECTS

local function typeKey(id)
  local t = id and OBJECTS[id]
  return t and t.key or id
end
Gather.TypeKey = typeKey

-- Skill needed to skin a creature of a level (Classic server rule, unconfirmed for Forever).
function Gather.SkinSkill(level)
  if type(level) ~= "number" or level < 1 then return nil end
  if level <= 10 then return 1 end
  if level <= 20 then return (level - 10) * 10 end
  return level * 5
end

-- Skill a node needs: from the object ID (herbs, ore) or the level (skinning); else the lowest
-- own skill it was gathered with; nil when unknown.
function Gather.RequiredSkill(node)
  if node.k == SKIN then return Gather.SkinSkill(node.level) or node.skill end
  local t = node.id and OBJECTS[node.id]
  if t then return t.skill end
  return node.skill
end

-- Node types of a kind (HERB or ORE) that a skill level can gather, the highest first:
-- { id (stands for the type), skill }.
function Gather.TypesForSkill(kind, skill)
  local list = {}
  for _, row in ipairs(TYPES[kind] or {}) do
    if row[1] <= (skill or 0) then list[#list + 1] = { id = row[3], skill = row[1] } end
  end
  tsort(list, function(a, b)
    if a.skill ~= b.skill then return a.skill > b.skill end
    return a.id < b.id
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
  local n = ok and plain(rank, "number") or nil
  return n and n > 0 and n or nil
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
  if a.id and b.id then return typeKey(a.id) == typeKey(b.id) end
  return true
end

-- The same node: same type, within reach on the map.
function Gather.Same(a, b)
  return sameType(a, b) and distance(a.x, a.y, b.x, b.y) <= (a.k == SKIN and MERGE_SKIN or MERGE_NODE)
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

-- Bumped on every change, so merged lists are built again.
Gather.rev = 0
local function touched() Gather.rev = Gather.rev + 1 end
Gather.touched = touched

local function itemName(id)
  local f = C_Item and C_Item.GetItemInfo
  if not (id and f) then return nil end
  local ok, result = pcall(f, id)
  local name = ok and plain(result, "string") or nil
  if not name and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return name
end

-- A node's name, from the client: what it called the node or creature when you gathered it, the
-- creature's tooltip, else QuestieDB or GatherMate2, else the name of the herb or ore the node yields.
function Gather.NodeName(node)
  if node.k == SKIN then
    return node.name or (node.id and Farm.MobName(node.id)) or L["Unknown creature"]
  end
  if node.name then return node.name end
  local t = node.id and OBJECTS[node.id]
  local names = db().names
  if node.id and names[node.id] then return names[node.id] end
  local q = ns.GatherDB and node.id and ns.GatherDB.Name(node.id)
  if q then return q end
  for _, id in ipairs(t and t.ids or {}) do
    if names[id] then return names[id] end
  end
  return (t and itemName(t.item)) or L["Unknown node"]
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
  touched()
  if probe.k ~= SKIN and probe.id and probe.name then db().names[probe.id] = probe.name end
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

---------------------------------------------------------------------------
-- all known nodes: yours, other players' and those of other addons (GatherDB.lua)
---------------------------------------------------------------------------

local function sharedOn()
  return ns.Share and ns.Share.GatherOn and ns.Share.GatherOn() or false
end

local function senders(node)
  local n, cut = 0, floor(time() / 86400) - OTHERS_DAYS
  for _, day in pairs(node.by or {}) do
    if day > cut then n = n + 1 end
  end
  return n
end

local cache, cacheRev, cacheShared = {}, -1, nil -- [map * 10 + kind] = { nodes, rev = the map's in GatherDB }

-- The nodes of a kind on a map: { k, id, x, y, level, own = your node or nil, others = number of
-- other players who reported it, q = the addon it is only known from (QuestieDB, GatherMate2), last, n }. Your own data
-- wins over a report, and both over other addons.
function Gather.Nodes(map, kind)
  local on = sharedOn()
  if Gather.rev ~= cacheRev or on ~= cacheShared then cache, cacheRev, cacheShared = {}, Gather.rev, on end
  local key, mapRev = map * 10 + kind, ns.GatherDB and ns.GatherDB.mapRev[map] or 0
  local hit = cache[key]
  if hit and hit.rev == mapRev then return hit.nodes end
  local out = {}
  local function find(node)
    for _, e in ipairs(out) do
      if Gather.Same(e, node) then return e end
    end
  end
  for _, node in ipairs(db().nodes[map] or {}) do
    if node.k == kind then
      out[#out + 1] = { k = kind, id = node.id, x = node.x, y = node.y, level = node.level, own = node, others = 0,
        last = node.last, n = node.n }
    end
  end
  for _, node in ipairs(on and db().others[map] or {}) do
    local n = node.k == kind and senders(node) or 0
    if n > 0 then
      local e = find(node)
      if e then
        e.others = max(e.others, n)
      else
        out[#out + 1] = { k = kind, id = node.id, x = node.x, y = node.y, level = node.level, others = n }
      end
    end
  end
  local listed = #out
  for _, node in ipairs(ns.GatherDB and ns.GatherDB.nodes[map] or {}) do
    if node.k == kind then
      local known = false
      for i = 1, listed do
        if Gather.Same(out[i], node) then known = true break end
      end
      if not known then out[#out + 1] = node end -- not copied: tens of thousands of them
    end
  end
  cache[key] = { nodes = out, rev = mapRev }
  return out
end

-- The nodes a skill level can gather; skill nil (the game does not tell): all of them.
function Gather.Fitting(map, kind, skill)
  local out = {}
  for _, e in ipairs(Gather.Nodes(map, kind)) do
    local req = skill and Gather.RequiredSkill(e.own or e)
    if not skill or (req and req <= skill) then out[#out + 1] = e end
  end
  return out
end

-- How many of them, without building the list.
function Gather.Count(map, kind, skill)
  local nodes = Gather.Nodes(map, kind)
  if not skill then return #nodes end
  local n = 0
  for _, e in ipairs(nodes) do
    local req = Gather.RequiredSkill(e.own or e)
    if req and req <= skill then n = n + 1 end
  end
  return n
end

local function zoneName(map)
  local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
  local name = info and plain(info.name, "string")
  local z = db().zones[map]
  return name or (z and z.name) or "?"
end
Gather.ZoneName = zoneName

-- Zones with nodes a skill level can gather: { map, name, nodes, gph }, zones with a measured
-- gold per hour first (the best first), then by the number of nodes.
function Gather.ZonesForSkill(kind, skill, value)
  local maps = {}
  for map in pairs(db().nodes) do maps[map] = true end
  if sharedOn() then
    for map in pairs(db().others) do maps[map] = true end
  end
  for map in pairs(ns.GatherDB and ns.GatherDB.nodes or {}) do maps[map] = true end
  local out = {}
  for map in pairs(maps) do
    local n = Gather.Count(map, kind, skill)
    if n > 0 then
      local _, gph = Gather.ZoneRate(map, kind, value)
      out[#out + 1] = { map = map, name = zoneName(map), nodes = n, gph = gph }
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
-- nearest to x, y (the player); at most ROUTE_MAX, the most recently gathered ones, then the
-- nearest to the player.
function Gather.Route(nodes, x, y)
  local pool = {}
  for i = 1, #(nodes or {}) do pool[i] = nodes[i] end
  if #pool > ROUTE_MAX then
    local from = { x = x or 50, y = y or 50 }
    tsort(pool, function(a, b)
      if (a.last or 0) ~= (b.last or 0) then return (a.last or 0) > (b.last or 0) end
      return distance(a.x, a.y, from.x, from.y) < distance(b.x, b.y, from.x, from.y)
    end)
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
    local ok, result = pcall(GetLootSourceInfo, slot)
    local guid = ok and plain(result, "string") or nil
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
  if not Farm.InTown() then Gather.lastAt, Gather.lastKind = p.time, p.k end
  if Gather.onGather then
    local ok, err = pcall(Gather.onGather, p.map, open.node)
    if not ok then Farm.log(true, "error in onGather: %s", tostring(err)) end
  end
end

local function onLootClose()
  if open then open.closed = now() end
end

-- The session's gathering for the small card: nil unless you gathered in the last CARD_TIME
-- seconds of a session, else { nodes, t (seconds), items = {id = count}, kind (last gathered) }.
function Gather.CardState()
  if not Gather.lastAt or now() - Gather.lastAt > CARD_TIME then return nil end
  local g = Farm.session().gather
  if not g then return nil end
  local out = { nodes = 0, t = 0, items = {}, kind = Gather.lastKind }
  for _, r in pairs(g.k or {}) do
    out.nodes, out.t = out.nodes + (r.n or 0), out.t + (r.t or 0)
    for id, c in pairs(r.items or {}) do out.items[id] = (out.items[id] or 0) + c end
  end
  if out.nodes == 0 then return nil end
  return out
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
-- sharing (Share.lua sends and receives, only with Share.GatherOn)
---------------------------------------------------------------------------

local MAX_LEN = 250

local function num(s, lo, hi)
  if #s < 1 or #s > 6 or not s:match("^[0-9a-z]+$") then return nil end
  local n = tonumber(s, 36)
  if not n or n < lo or n > hi then return nil end
  return n
end

-- A map the client knows.
local function knownMap(map)
  local f = C_Map and C_Map.GetMapInfo
  if not f then return false end
  local ok, info = pcall(f, map)
  return ok and type(info) == "table"
end

-- One entry "map,kind,id,x,y[,level]" -> { map, k, id, x, y, level }, or nil when anything is off.
local function entry(text)
  local f = {}
  for part in (text .. ","):gmatch("([^,]*),") do f[#f + 1] = part end
  if #f < 5 or #f > 6 then return nil end
  local map, k = num(f[1], 1, 100000), num(f[2], HERB, SKIN)
  local id, x, y = num(f[3], 1, MAX_ID), num(f[4], 0, 1000), num(f[5], 0, 1000)
  if not (map and k and id and x and y) or (x == 0 and y == 0) or not knownMap(map) then return nil end
  local level
  if f[6] then
    level = k == SKIN and num(f[6], 1, 63) or nil
    if not level then return nil end
  end
  -- herbs and ore: only object IDs of the table, with their own kind
  if k ~= SKIN and not (OBJECTS[id] and OBJECTS[id].kind == k) then return nil end
  return { map = map, k = k, id = id, x = x / 10, y = y / 10, level = level }
end

function Gather.Encode(map, node)
  if type(map) ~= "number" or type(node) ~= "table" or type(node.id) ~= "number" then return nil end
  local b = Share.B36
  local f = { b(map), b(node.k), b(node.id), b(floor(node.x * 10 + 0.5)), b(floor(node.y * 10 + 0.5)) }
  if node.k == SKIN and node.level and node.level >= 1 then f[6] = b(node.level) end
  local text = tconcat(f, ",")
  return entry(text) and text or nil
end

-- A message: the list of its nodes, or nil when any part of it is off.
function Gather.Decode(text)
  if isSecret(text) or type(text) ~= "string" or #text > MAX_LEN or text:find("|", 1, true) then return nil end
  local body = text:match("^1G (.+)$")
  if not body then return nil end
  local out = {}
  for part in (body .. ";"):gmatch("([^;]*);") do
    local e = #out < BATCH and entry(part)
    if not e then return nil end
    out[#out + 1] = e
  end
  return out
end

-- The next message of your own nodes: new ones, and ones gathered again a day or more after they
-- were last sent; the most recent first. Returns the message and its nodes, or nil.
function Gather.NextBatch()
  local t = now()
  local due = {}
  for map, list in pairs(db().nodes) do
    for _, node in ipairs(list) do
      local sent = node.sent
      if (node.n or 0) >= 1 and (not sent or ((node.last or 0) > sent and t - sent >= RESEND)) then
        due[#due + 1] = { map = map, node = node }
      end
    end
  end
  tsort(due, function(a, b) return (a.node.last or 0) > (b.node.last or 0) end)
  local parts, nodes, len = {}, {}, 3
  for _, d in ipairs(due) do
    local e = Gather.Encode(d.map, d.node)
    if e then
      if len + #e + 1 > MAX_LEN then break end
      parts[#parts + 1], nodes[#nodes + 1] = e, d.node
      len = len + #e + 1
      if #parts >= BATCH then break end
    end
  end
  if #parts == 0 then return nil end
  return "1G " .. tconcat(parts, ";"), nodes
end

function Gather.MarkSent(nodes)
  local t = now()
  for _, node in ipairs(nodes) do node.sent = t end
end

local othersCount, senderCount -- counted once, then kept

local function countOthers()
  if othersCount then return end
  othersCount, senderCount = 0, {}
  for _, list in pairs(db().others) do
    for _, node in ipairs(list) do
      othersCount = othersCount + 1
      for tok in pairs(node.by or {}) do senderCount[tok] = (senderCount[tok] or 0) + 1 end
    end
  end
end

-- A message from another player (tok: the sender's anonymous token).
function Gather.Receive(text, tok)
  local list = Gather.Decode(text)
  if not list then return end
  countOthers()
  local today = floor(time() / 86400)
  for _, e in ipairs(list) do
    local nodes = db().others[e.map] or {}
    local node
    for _, o in ipairs(nodes) do
      if Gather.Same(o, e) then node = o break end
    end
    if not node and othersCount < OTHERS_MAX and (senderCount[tok] or 0) < SENDER_NODES then
      node = { k = e.k, id = e.id, x = e.x, y = e.y, level = e.level, by = {} }
      nodes[#nodes + 1] = node
      db().others[e.map] = nodes
      othersCount = othersCount + 1
    end
    if node then
      if not node.by[tok] then senderCount[tok] = (senderCount[tok] or 0) + 1 end
      node.by[tok] = today
      node.level = e.level or node.level
      local n, oldest, oldestDay = 0, nil, nil
      for t, day in pairs(node.by) do
        n = n + 1
        if t ~= tok and (not oldestDay or day < oldestDay) then oldest, oldestDay = t, day end
      end
      if n > SENDERS_PER_NODE and oldest then node.by[oldest] = nil end
    end
  end
  touched()
end

-- Drops reports older than OTHERS_DAYS and those of your own characters (mine: token -> true).
function Gather.PruneShared(mine)
  othersCount, senderCount = nil, nil
  local cut = floor(time() / 86400) - OTHERS_DAYS
  local others = db().others
  for map, list in pairs(others) do
    for i = #list, 1, -1 do
      local by = type(list[i]) == "table" and list[i].by
      for tok, day in pairs(by or {}) do
        if type(day) ~= "number" or day <= cut or (mine and mine[tok]) then by[tok] = nil end
      end
      if not by or not next(by) then tremove(list, i) end
    end
    if #list == 0 then others[map] = nil end
  end
  touched()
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
  reset = function()
    sentName, sentSpell, pending, open, lastGather, nodeCount = nil, nil, nil, nil, nil, nil
    othersCount, senderCount, cacheRev, Gather.lastAt = nil, nil, -1, nil
  end,
  NODES_MAX = NODES_MAX, TYPES = TYPES, SENDER_NODES = SENDER_NODES, OTHERS_MAX = OTHERS_MAX, BATCH = BATCH,
}
