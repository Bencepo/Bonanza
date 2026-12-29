local wow = require("tests.helpers.wow")

describe("Bonanza gathering", function()
	local ns, env, Farm, Gather
	local SPELL_NAMES = { [2366] = "Herb Gathering", [2575] = "Mining", [8613] = "Skinning", [2368] = "Herb Gathering",
		[133] = "Fireball" }

	before_each(function()
		ns, env = wow.Load("Bonanza", { "Farm.lua", "Share.lua", "Gather.lua", "GatherDB.lua" }, function(e)
			e.pos = { 0.40, 0.50 }
			e.map = 1411
			e.C_Map = {
				GetBestMapForUnit = function() return e.map end,
				GetPlayerMapPosition = function()
					if not e.pos then return nil end
					return { GetXY = function() return e.pos[1], e.pos[2] end }
				end,
			}
			e.C_Spell = { GetSpellName = function(id) return SPELL_NAMES[id] end }
			e.GetZoneText = function() return "Durotar" end
			e.strsplit = function(sep, s)
				local out = {}
				for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = part end
				return (table.unpack or unpack)(out)
			end
			e.GetProfessions = function() return 1, 2 end
			e.GetProfessionInfo = function(i)
				if i == 1 then return "Herbalism", nil, 80, 150, 1, 0, 182 end
				return "Mining", nil, 60, 150, 1, 0, 186
			end
		end)
		ns.charKey = function() return "Tester-Realm" end
		Farm, Gather = ns.Farm, ns.Gather
		Farm.test.setNow(function() return env.now end)
		Gather.test.setNow(function() return env.now end)
		Gather.test.reset()
		env.items[2447] = { name = "Peacebloom", sell = 10 }
		env.items[2934] = { name = "Ruined Leather Scraps", sell = 5 }
		env.GetNumLootItems = function() return 1 end
		env.GetLootSlotInfo = function() return nil, "x", env.quantity or 2 end
		env.GetLootSlotLink = function() return "|Hitem:" .. (env.loot or 2447) .. "::|h[x]|h" end
		env.GetLootSourceInfo = function() return env.sourceGUID, 1 end
		env.sourceGUID = "GameObject-0-1-0-12-1618-000001"
	end)

	local function loot()
		Farm.test.onLootOpened("LOOT_READY")
		Farm.test.onLootOpened("LOOT_OPENED")
		Farm.test.onLootSlotCleared(1)
		Farm.test.onLootClosed()
	end

	local function gather(spell, name)
		Gather.test.onSent("player", name or "Peacebloom", spell or 2366)
		Gather.test.onSucceeded("player", spell or 2366)
		loot()
	end

	it("records a gather from the cast and its loot, once", function()
		gather()
		local node = Gather.db().nodes[1411][1]
		assert.equal(1, #Gather.db().nodes[1411])
		assert.equal("Peacebloom", node.name)
		assert.equal(1618, node.id)
		assert.equal(40, node.x)
		assert.equal(50, node.y)
		assert.equal(2, node.items[2447])
		assert.equal(80, node.skill)
		assert.equal(1, Farm.session().gather.k[Gather.HERB].n)
		assert.equal("Durotar", Gather.db().zones[1411].name)
	end)

	it("matches spells by id and by name, and ignores other spells and units", function()
		assert.equal(Gather.ORE, Gather.SpellKind(10248))
		assert.equal(Gather.HERB, Gather.SpellKind(2368))
		assert.is_nil(Gather.SpellKind(133))
		assert.is_nil(Gather.SpellKind(nil))
		Gather.test.onSucceeded("target", 2366)
		loot()
		Gather.test.onSucceeded("player", 133)
		loot()
		assert.is_nil(Gather.db().nodes[1411])
	end)

	it("does not take a mob's loot for a node, and forgets a cast without loot", function()
		env.sourceGUID = "Creature-0-1-0-12-3197-000001"
		gather()
		assert.is_nil(Gather.db().nodes[1411])
		env.sourceGUID = "GameObject-0-1-0-12-1618-000001"
		Gather.test.onSucceeded("player", 2366)
		env.now = env.now + 30
		loot()
		assert.is_nil(Gather.db().nodes[1411])
	end)

	it("records nothing without a position, in town, or with secret values", function()
		env.pos = nil
		gather()
		env.pos = { 0.40, 0.50 }
		env.IsResting = function() return true end
		gather()
		env.IsResting = nil
		env.issecretvalue = function(v) return v == 2366 end
		gather()
		assert.is_nil(Gather.db().nodes[1411])
	end)

	it("merges a node, counts hits once and keeps the time between visits as an upper bound", function()
		gather()
		env.now = env.now + 10
		gather() -- another hit of the same node
		env.now = env.now + 400
		env.pos = { 0.402, 0.501 }
		gather()
		local list = Gather.db().nodes[1411]
		assert.equal(1, #list)
		assert.equal(2, list[1].n)
		assert.equal(2, Farm.session().gather.k[Gather.HERB].n) -- the second hit is no second node
		assert.equal(400, Gather.BackWithin(list[1]))
		env.now = env.now + 300
		env.sourceGUID = "GameObject-0-1-0-99-1618-000002" -- another layer: no sample
		gather()
		assert.equal(1, #list[1].resp)
		env.pos = { 0.70, 0.50 }
		gather()
		assert.equal(2, #list)
	end)

	it("counts skinning on corpses with the level Farm saw", function()
		Farm.db().spots["1411|x"] = { mobs = { [3197] = { min = 14, max = 15 } } }
		env.sourceGUID = "Creature-0-1-0-12-3197-000001"
		env.loot = 2934
		gather(8613, "Boar")
		local node = Gather.db().nodes[1411][1]
		assert.equal(Gather.SKIN, node.k)
		assert.equal(50, Gather.RequiredSkill(node))
		assert.is_nil(Gather.BackWithin(node))
	end)

	it("computes gold per hour for the session and the zone, after three gathers", function()
		for i = 1, 3 do
			env.pos = { 0.1 * i, 0.5 }
			gather()
			env.now = env.now + 120
		end
		-- 60 s for the first, then 120 s each: 300 s, 6 items at 10 copper
		local value, gph = Gather.SessionRate()
		assert.equal(60, value)
		assert.equal(720, gph)
		local _, zone = Gather.ZoneRate(1411, Gather.HERB)
		assert.equal(720, zone)
		assert.is_nil(select(2, Gather.ZoneRate(1411, Gather.ORE)))
		assert.is_nil(select(2, Gather.Rate({ n = 2, t = 100, items = {} })))
		Farm.ResetSession()
		assert.equal(0, (Gather.SessionRate()))
	end)

	it("does not count a long pause as gathering time", function()
		gather()
		env.now = env.now + 3600
		env.pos = { 0.6, 0.5 }
		gather()
		assert.equal(120, Gather.db().zones[1411].k[Gather.HERB].t)
	end)

	it("lists node types and zones for a skill level, by object ID", function()
		local types = Gather.TypesForSkill(Gather.ORE, 70)
		assert.equal(5, #types) -- copper, tin, incendicite and the two amber chunks
		assert.equal(65, types[1].skill)
		assert.equal(1731, types[3].id)
		assert.equal(65, Gather.RequiredSkill({ k = Gather.ORE, id = 103711 }))
		assert.equal(75, Gather.RequiredSkill({ k = Gather.ORE, id = 73940 }))
		-- a name alone says nothing: the lowest own skill stays
		assert.equal(33, Gather.RequiredSkill({ k = Gather.HERB, id = 999999, name = "Sungrass", skill = 33 }))
		assert.equal(80, Gather.Skill(Gather.HERB))
		assert.is_nil(Gather.Skill(Gather.SKIN))
		Gather.AddNode(1411, { k = Gather.HERB, x = 1, y = 1, id = 1618 }, 1)
		Gather.AddNode(1411, { k = Gather.HERB, x = 20, y = 1, id = 142142 }, 1)
		Gather.AddNode(1413, { k = Gather.HERB, x = 1, y = 1, id = 176636 }, 1)
		local zones = Gather.ZonesForSkill(Gather.HERB, 80)
		assert.equal(1, #zones)
		assert.equal(1, zones[1].nodes)
		assert.equal(2, #Gather.ZonesForSkill(Gather.HERB, nil)) -- the game tells no skill: all
	end)

	it("has a consistent object ID table", function()
		local seen, n = {}, 0
		for kind, list in pairs(Gather.test.TYPES) do
			for _, row in ipairs(list) do
				assert.is_true(row[1] >= 1 and row[1] <= 375)
				for i = 3, #row do
					assert.is_nil(seen[row[i]], tostring(row[i]))
					seen[row[i]], n = true, n + 1
					assert.equal(kind, Gather.OBJECTS[row[i]].kind)
				end
			end
		end
		assert.is_true(n > 90)
		-- variants of one plant at one place are one node
		Gather.AddNode(1411, { k = Gather.HERB, x = 1, y = 1, id = 1618 }, 1)
		Gather.AddNode(1411, { k = Gather.HERB, x = 1.2, y = 1, id = 3724 }, 1000)
		assert.equal(1, #Gather.db().nodes[1411])
	end)

	it("routes a round through the nodes without crossings, starting near the player", function()
		local nodes = { { x = 0, y = 0 }, { x = 10, y = 10 }, { x = 10, y = 0 }, { x = 0, y = 10 }, { x = 5, y = 12 } }
		local route = Gather.Route(nodes, 9, 1)
		assert.equal(5, #route)
		assert.equal(nodes[3], route[1])
		local len = 0
		for i, a in ipairs(route) do
			local b = route[i % #route + 1]
			len = len + math.sqrt((a.x - b.x) ^ 2 + ((a.y - b.y) * 2 / 3) ^ 2)
		end
		assert.is_true(len < 36)
		assert.equal(0, #Gather.Route({}, 1, 1))
		local many = {}
		for i = 1, 100 do many[i] = { x = i, y = i % 7, last = i } end
		assert.equal(60, #Gather.Route(many, 0, 0))
	end)

	it("caps the saved nodes, the oldest first", function()
		for i = 1, Gather.test.NODES_MAX + 1 do
			Gather.AddNode(i % 3, { k = Gather.ORE, x = i % 90, y = 0, id = i }, i)
		end
		local n, oldest = 0, math.huge
		for _, list in pairs(Gather.db().nodes) do
			for _, node in ipairs(list) do n, oldest = n + 1, math.min(oldest, node.last) end
		end
		assert.equal(Gather.test.NODES_MAX - 50, n)
		assert.equal(52, oldest)
	end)

	local function known()
		env.C_Map.GetMapInfo = function(map) if map == 1411 or map == 1413 then return { name = "Map " .. map } end end
	end

	it("encodes a node and decodes only valid messages", function()
		known()
		local e = Gather.Encode(1411, { k = Gather.HERB, x = 40.2, y = 50, n = 3, id = 1618, name = "Peacebloom" })
		assert.is_nil(e:find("Peacebloom", 1, true))
		local list = Gather.Decode("1G " .. e)
		assert.same({ map = 1411, k = 1, id = 1618, x = 40.2, y = 50 }, list[1])
		local b = ns.Share.B36
		local function msg(map, k, id, x, y, lvl)
			return "1G " .. table.concat({ b(map), b(k), b(id), b(x), b(y), lvl and b(lvl) }, ",")
		end
		assert.is_table(Gather.Decode(msg(1411, 3, 3197, 100, 100, 14)))
		for _, bad in ipairs({ "", "1P x", "1G ", "1G a", msg(9999, 1, 1618, 1, 1), msg(1411, 4, 1618, 1, 1),
			msg(1411, 1, 424242, 1, 1), msg(1411, 2, 1618, 1, 1), msg(1411, 1, 1618, 1001, 1), msg(1411, 1, 1618, 0, 0),
			msg(1411, 1, 1618, 1, 1, 5), msg(1411, 3, 3197, 1, 1, 99), "1G " .. e .. ";", "1G " .. e .. "|r",
			"1G " .. e .. ";broken", "1G -1,1,1,1,1", "1G " .. (e .. ";"):rep(9) .. e, "1G " .. ("1"):rep(300) }) do
			assert.is_nil(Gather.Decode(bad), bad)
		end
		assert.is_nil(Gather.Decode(nil))
	end)

	describe("sharing", function()
		local sent, printed

		before_each(function()
			known()
			sent, printed = {}, {}
			env.print = function(t) printed[#printed + 1] = t end
			env.GetChannelName = function() return 5 end
			env.JoinTemporaryChannel = function() end
			env.C_ChatInfo = { SendAddonMessage = function(_, msg) sent[#sent + 1] = msg return true end }
		end)

		local function pump(seconds)
			for _ = 1, seconds do
				env.now = env.now + 1
				ns.Share.Pump()
			end
		end
		local function gatherMessages()
			local out = {}
			for _, m in ipairs(sent) do
				if m:sub(1, 2) == "1G" then out[#out + 1] = m end
			end
			return out
		end
		local function nodes(n)
			for i = 1, n do Gather.AddNode(1411, { k = Gather.HERB, x = i * 2, y = 5, id = 1618 }, env.now - n + i) end
		end

		it("sends nothing and takes nothing without the opt-in", function()
			nodes(3)
			pump(600)
			assert.equal(0, #sent)
			ns.Share.OnMessage("1G " .. Gather.Encode(1413, { k = 1, x = 1, y = 1, id = 1618 }), "Other-Player")
			assert.same({}, Gather.db().others)
		end)

		it("can be switched off on its own", function()
			ns.Share.Set(true)
			Farm.db().settings.shareGather = false
			nodes(3)
			pump(600)
			assert.equal(0, #gatherMessages())
			ns.Share.OnMessage("1G " .. Gather.Encode(1413, { k = 1, x = 1, y = 1, id = 1618 }), "Other-Player")
			assert.same({}, Gather.db().others)
		end)

		it("sends own nodes in small batches, once, and again a day after a new gather", function()
			ns.Share.Set(true)
			nodes(20)
			pump(50)
			assert.equal(1, #gatherMessages())
			pump(600)
			local msgs = gatherMessages()
			assert.equal(3, #msgs)
			local count = 0
			for _, m in ipairs(msgs) do
				assert.is_true(#m <= 250)
				count = count + #Gather.Decode(m)
			end
			assert.equal(20, count)
			env.now = env.now + 90000
			pump(100)
			assert.equal(3, #gatherMessages()) -- nothing changed
			Gather.AddNode(1411, { k = Gather.HERB, x = 2, y = 5, id = 1618 }, env.now)
			pump(100)
			assert.equal(4, #gatherMessages())
		end)

		it("never sends in combat or instances", function()
			ns.Share.Set(true)
			nodes(3)
			env.InCombatLockdown = function() return true end
			pump(300)
			env.InCombatLockdown = nil
			env.inInstance = true
			pump(300)
			assert.equal(0, #sent)
		end)

		it("tells a player who shared before, once, and waits before the first nodes", function()
			Farm.db().settings.share, Farm.db().settings.asked = true, true
			env.C_Timer = { After = function(_, f) f() end }
			nodes(2)
			ns.Share.test.Join()
			ns.Share.test.Join()
			assert.equal(1, #printed)
			pump(290)
			assert.equal(0, #gatherMessages())
			pump(30)
			assert.equal(1, #gatherMessages())
		end)

		it("merges reports by object and place, counts senders, and own data wins", function()
			ns.Share.Set(true)
			local function from(who, x, id)
				ns.Share.OnMessage("1G " .. Gather.Encode(1411, { k = 1, x = x, y = 10, id = id or 1618 }), who)
			end
			from("Anna-X", 10)
			from("Anna-X", 10.2)
			from("Ben-X", 10.3, 3724)
			local list = Gather.Nodes(1411, Gather.HERB)
			assert.equal(1, #list)
			assert.equal(2, list[1].others)
			assert.is_nil(Gather.db().nodes[1411])
			for tok in pairs(Gather.db().others[1411][1].by) do assert.is_nil(tok:find("Anna", 1, true)) end
			Gather.AddNode(1411, { k = Gather.HERB, x = 10.4, y = 10, id = 1618 }, env.now)
			list = Gather.Nodes(1411, Gather.HERB)
			assert.equal(1, #list)
			assert.equal(10.4, list[1].x)
			assert.equal(2, list[1].others)
			env.now = env.now + 31 * 86400
			ns.Share.Prune()
			assert.same({}, Gather.db().others)
		end)

		it("limits what one sender and all senders can add", function()
			ns.Share.Set(true)
			local b, n = ns.Share.B36, 0
			local function flood(tok, messages)
				for _ = 1, messages do
					local parts = {}
					for i = 1, 8 do
						n = n + 1
						parts[i] = table.concat({ b(1411), "3", b(n), "a", "a" }, ",")
					end
					Gather.Receive("1G " .. table.concat(parts, ";"), tok)
				end
			end
			flood("x", 100)
			assert.equal(Gather.test.SENDER_NODES, #Gather.db().others[1411])
			for i = 1, 8 do flood("y" .. i, 50) end
			assert.equal(Gather.test.OTHERS_MAX, #Gather.db().others[1411])
		end)

		it("is ignored by the spot code and ignores players on the ignore list", function()
			ns.Share.Set(true)
			local msg = "1G " .. Gather.Encode(1411, { k = 1, x = 1, y = 1, id = 1618 })
			assert.is_nil(ns.Share.Decode(msg))
			env.C_FriendList = { IsIgnored = function() return true end }
			ns.Share.OnMessage(msg, "Other-Player")
			assert.same({}, Gather.db().others)
		end)
	end)

	describe("GatherMate2_Data", function()
		local loads
		local DB
		before_each(function()
			DB = ns.GatherDB
			DB.test.reset()
			loads = 0
			env.C_Timer = { After = function(_, f) f() end }
			env.C_AddOns = {
				IsAddOnLoaded = function() return false end,
				GetAddOnInfo = function(name) return name, name, "", loads ~= nil, "DEMAND_LOADED" end,
				LoadAddOn = function(name)
					assert.equal("GatherMate2_Data", name)
					loads = loads + 1
					env.GatherMateData2HerbDB = { [1411] = { [1000200000] = 401, [1010200000] = 401, [6000600000] = 401, [3000300000] = 999 },
						[2482] = { [5000500000] = 4401, [5500550000] = 4402 } }
					env.GatherMateData2MineDB = { [2482] = { [4000400000] = 4201 } }
				end,
			}
		end)
		after_each(function()
			env.GatherMateData2HerbDB, env.GatherMateData2MineDB, env.C_AddOns, env.GetLibQuestieDB = nil, nil, nil, nil
			DB.test.reset()
		end)

		it("is loaded when the view opens and gives nodes by object ID, near ones of a type once", function()
			assert.is_true(DB.Available())
			assert.equal(0, loads)
			DB.Load(function() return true end)
			assert.equal(1, loads)
			assert.equal("done", DB.state)
			assert.equal(2, #DB.nodes[1411])
			assert.equal(1618, DB.nodes[1411][1].id)
			assert.equal("GatherMate2", DB.nodes[1411][1].from)
			assert.equal(2, #Gather.Fitting(2482, Gather.HERB, 300))
			assert.equal(0, #Gather.Fitting(2482, Gather.HERB, 299))
			local vein = Gather.Fitting(2482, Gather.ORE, 300)[1]
			assert.equal(566779, vein.id)
			assert.is_true(math.abs(vein.x - 40) < 0.001 and math.abs(vein.y - 40) < 0.001)
			assert.is_nil(next(Gather.db().nodes)) -- never saved
		end)

		it("reads in small steps when the frame's time is up", function()
			local clock, steps, waiting = 0, 0, nil
			env.debugprofilestop = function() clock = clock + 3 return clock end
			env.C_Timer = { After = function(_, f) waiting = f end }
			DB.Load(function() return true end)
			while waiting do
				local f = waiting
				waiting = nil
				steps = steps + 1
				f()
			end
			env.debugprofilestop = nil
			assert.is_true(steps > 2)
			assert.equal("done", DB.state)
			assert.equal(2, #DB.nodes[1411])
			assert.equal(2, Gather.Count(2482, Gather.HERB, 300))
			assert.equal(0, Gather.Count(2482, Gather.HERB, 299))
			assert.equal(1, Gather.Count(2482, Gather.ORE))
		end)

		it("knows the type of every GatherMate ID it maps", function()
			for kind, ids in ipairs(DB.GM_IDS) do
				for _, object in pairs(ids) do assert.equal(kind, Gather.OBJECTS[object] and Gather.OBJECTS[object].kind) end
			end
		end)
	end)

	describe("QuestieDB", function()
		local asked
		local function install(maxContract, zones)
			asked = {}
			env.C_Timer = { After = function(_, f) f() end }
			env.loadstring = loadstring or load
			env.setfenv = setfenv
			env.GetLibQuestieDB = function(contract, addon)
				asked[#asked + 1] = contract
				assert.equal("Bonanza", addon)
				if contract > maxContract then return nil, "too new" end
				return {
					Object = {
						Exists = function(id) return id == 1618 or id == 3724 end,
						spawns = function(id)
							if id == 1618 then return { [14] = { { 10, 20 }, { 10.1, 20 }, { 60, 60, 1 } }, [999] = { { 1, 1 } } } end
							if id == 3724 then return { [14] = { { 10, 20 }, { -1, -1 } } } end
						end,
						name = function() return "Friedensblume" end,
					},
					Support = zones ~= false and { Get = function() return { private = { areaIdToUiMapId = "return { [14] = 1411 }" } } end } or nil,
					EraToForever = function() error("not for Forever data") end,
				}
			end
		end
		local DB
		before_each(function() DB = ns.GatherDB; DB.test.reset() end)

		it("is not needed", function()
			DB.Load(function() return true end)
			assert.is_false(DB.Available())
			assert.same({}, DB.nodes)
			assert.same({}, Gather.ZonesForSkill(Gather.HERB, 300))
		end)

		it("fills the list from its Forever data, by zone, without saving it", function()
			install(8)
			DB.Load(function() return true end)
			assert.equal("done", DB.state)
			assert.equal(2, #DB.nodes[1411]) -- near spawns and both IDs of the plant are one
			assert.equal("Friedensblume", Gather.NodeName(DB.nodes[1411][1]))
			local zones = Gather.ZonesForSkill(Gather.HERB, 1)
			assert.equal(2, zones[1].nodes)
			assert.is_nil(zones[1].gph)
			assert.is_nil(Gather.db().nodes[1411])
			assert.same({ 8 }, asked)
		end)

		it("falls back to an older contract, and to none", function()
			install(6)
			assert.is_true(DB.Available())
			assert.same({ 8, 6 }, asked)
			DB.test.reset()
			install(5)
			DB.Load(function() return true end)
			assert.is_false(DB.Available())
			assert.same({}, DB.nodes)
		end)

		it("uses the client's area and zone names without the support data", function()
			install(8, false)
			env.C_Map.GetAreaInfo = function(area) if area == 14 then return "Durotar" end end
			env.C_Map.GetMapChildrenInfo = function() return { { name = "Durotar", mapID = 1411 } } end
			DB.Load(function() return true end)
			assert.equal(2, #DB.nodes[1411])
		end)

		it("waits while the view is closed", function()
			install(8)
			DB.Load(function() return false end)
			assert.equal("loading", DB.state)
			DB.Load(function() return true end)
			assert.equal("done", DB.state)
		end)
	end)
end)
