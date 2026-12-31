local wow = require("tests.helpers.wow")

describe("Bonanza farming", function()
	local ns, env, Farm, Share, FarmUI

	before_each(function()
		ns, env = wow.Load("Bonanza", { "SpotsData.lua", "Farm.lua", "Share.lua", "FarmUI.lua", "Bonanza.lua" }, function(e)
			e.BonanzaDB = {}
			e.mapID = 1411
			e.sub = "Skull Rock"
			e.C_Map = {
				GetBestMapForUnit = function() return e.mapID end,
				GetPlayerMapPosition = function() return { GetXY = function() return 0.55, 0.10 end } end,
				GetMapInfo = function(id) return { name = "Map " .. id } end,
			}
			e.GetSubZoneText = function() return e.sub end
			e.GetZoneText = function() return "Durotar" end
			e.GetServerTime = function() return e.now end
			e.strsplit = function(sep, s)
				local out = {}
				for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%-", "%%-")) do out[#out + 1] = part end
				return (table.unpack or unpack)(out)
			end
		end)
		Farm, Share, FarmUI = ns.Farm, ns.Share, ns.FarmUI
		Farm.test.setNow(function() return env.now end)
	end)

	local function guid(npc, spawnTime)
		-- low 23 bits of the spawn UID hold the spawn time
		local low = spawnTime % 8388608
		return ("Creature-0-5250-0-12-%d-00%08X"):format(npc, low)
	end

	it("only English mob names take an English plural", function()
		assert.equal("Murloc Hunters", Farm.plural("Murloc Hunter"))
		for _, locale in ipairs({ "deDE", "ruRU", "frFR" }) do
			env.GetLocale = function() return locale end
			assert.equal("Мурлок-охотник", Farm.plural("Мурлок-охотник"))
		end
	end)

	it("reads the spawn time from a creature GUID", function()
		local npc, layer, spawn = Farm.parseGUID(guid(3197, env.now - 40))
		assert.equal(3197, npc)
		assert.equal("12", layer)
		assert.equal(env.now - 40, Farm.spawnTime(spawn, env.now))
		assert.is_nil(Farm.parseGUID("Player-1-0000ABCD"))
	end)

	it("counts loot, coins and kills of a loot window for the session and the spot", function()
		env.items[2589] = { name = "Linen Cloth", sell = 13 }
		env.GetNumLootItems = function() return 1 end
		env.GetLootSlotLink = function() return "|Hitem:2589::|h[Linen Cloth]|h" end
		env.GetLootSlotInfo = function() return nil, "Linen Cloth", 3 end
		env.GetLootSourceInfo = function() return guid(3197, env.now - 300), 3 end
		env.money = 1000
		Farm.StartSession()
		Farm.test.onLootOpened()
		env.money = 1250
		Farm.test.onMoney()
		Farm.test.onLootSlotCleared(1)
		Farm.test.onLootClosed()
		local s = Farm.session()
		assert.equal(250, s.copper)
		assert.equal(3, s.items[2589])
		assert.equal(1, s.kills)
		local key, spot = Farm.CurrentSpot()
		assert.equal("1411|Skull Rock", key)
		assert.equal(250, spot.copper)
		assert.equal(3, spot.items[2589])
		-- the same corpse looted again is no second kill
		Farm.test.onLootOpened()
		assert.equal(1, Farm.session().kills)
		local r = Farm.Rates(s)
		assert.equal(250 + 3 * 13, r.gold)
	end)

	it("counts coins that arrive just after the loot window closed (auto loot)", function()
		env.GetNumLootItems = function() return 0 end
		env.money = 500
		Farm.StartSession()
		Farm.test.onLootOpened()
		Farm.test.onLootClosed()
		env.money = 800
		Farm.test.onMoney()
		assert.equal(300, Farm.session().copper)
	end)

	it("does not count the whole bar as gained when XP still read 0 at login", function()
		local xp, xpMax = 0, 0
		env.UnitXP = function() return xp end
		env.UnitXPMax = function() return xpMax end
		Farm.StartSession()
		Farm.test.onXP() -- the values are not there yet
		xp, xpMax = 4000, 7600
		Farm.test.onXP()
		assert.equal(0, Farm.session().xp)
		xp = 4100
		Farm.test.onXP()
		assert.equal(100, Farm.session().xp)
	end)

	it("gives a kill's XP to its mob, whether the XP comes before or after the kill", function()
		env.xp = 0
		env.UnitXP = function() return env.xp end
		env.UnitXPMax = function() return 1000 end
		env.UnitLevel = function() return 10 end
		Farm.StartSession()
		Farm.test.onXP() -- the starting point
		Farm.addKill(1, "Boar")
		env.xp = 50
		Farm.test.onXP()
		env.xp = 80
		Farm.test.onXP()
		Farm.addKill(2, "Wolf")
		local mobs = Farm.session().mobs
		assert.equal(50, mobs[1].xp)
		assert.equal(30, mobs[2].xp)
		assert.equal(80, Farm.session().xp)
	end)

	it("values items at the auction price when it is higher, gear at the vendor price", function()
		env.items[2589] = { name = "Linen Cloth", sell = 13 }
		env.items[100] = { name = "Sword", sell = 50, classID = 2 }
		env.VendorFloorDB = { prices = { ["2589:5:0:0"] = { [20000] = 100, [20001] = 120, [20002] = 140 },
			["100:20:0:0"] = { [20000] = 9999 } } }
		local v, src = Farm.ItemPrice(2589)
		assert.equal(120, v)
		assert.equal("ah", src)
		assert.equal(50, (Farm.ItemPrice(100)))
		Farm.SetSetting("valueAt", "vendor")
		assert.equal(13, (Farm.ItemPrice(2589)))
	end)

	it("asks VendorFloor's API first, then its saved prices, and empties the cache on PricesUpdated", function()
		env.items[2589] = { name = "Linen Cloth", sell = 13 }
		env.items[2592] = { name = "Wool Cloth", sell = 33 }
		env.VendorFloorDB = { prices = { ["2589:5:0:0"] = { [20000] = 100 }, ["2592:15:0:0"] = { [20000] = 400 } } }
		local usual, cbs = { [2589] = 250 }, {}
		env.VendorFloorAPI = { version = 1,
			GetPrice = function(id) if usual[id] then return usual[id] - 50, usual[id], "scan", 30 end end,
			RegisterCallback = function(owner, event, fn) cbs[event] = { owner, fn } end,
		}
		assert.is_true(Farm.HookVendorFloor())
		assert.is_not_nil(cbs.PricesUpdated)
		assert.equal(250, (Farm.ItemPrice(2589)))
		assert.equal(400, (Farm.ItemPrice(2592))) -- no API price: VendorFloorDB
		usual[2589] = 300
		assert.equal(250, (Farm.ItemPrice(2589))) -- cached
		cbs.PricesUpdated[2]()
		assert.equal(300, (Farm.ItemPrice(2589)))
		env.VendorFloorAPI.version = 0 -- an API too old: VendorFloorDB as before
		cbs.PricesUpdated[2]()
		assert.equal(100, (Farm.ItemPrice(2589)))
	end)

	it("starts the session by itself with the first loot (Start on kill or loot)", function()
		env.items[2589] = { name = "Linen Cloth", sell = 13 }
		env.GetNumLootItems = function() return 1 end
		env.GetLootSlotLink = function() return "|Hitem:2589::|h[Linen Cloth]|h" end
		env.GetLootSlotInfo = function() return nil, "Linen Cloth", 2 end
		env.GetLootSourceInfo = function() return guid(3197, env.now - 300), 2 end
		assert.is_false(Farm.Running())
		Farm.test.onLootOpened()
		Farm.test.onLootSlotCleared(1)
		assert.is_true(Farm.Running())
		assert.equal(2, Farm.session().items[2589])
		Farm.StopSession()
	end)

	it("counts nothing for the session before Start, the spot all the same", function()
		Farm.SetSetting("autoStart", false)
		env.items[2589] = { name = "Linen Cloth", sell = 13 }
		env.GetNumLootItems = function() return 1 end
		env.GetLootSlotLink = function() return "|Hitem:2589::|h[Linen Cloth]|h" end
		env.GetLootSlotInfo = function() return nil, "Linen Cloth", 2 end
		env.GetLootSourceInfo = function() return guid(3197, env.now - 300), 2 end
		Farm.test.onLootOpened()
		Farm.test.onLootSlotCleared(1)
		assert.is_nil(Farm.session().items[2589])
		assert.equal(0, Farm.session().kills)
		local _, spot = Farm.CurrentSpot()
		assert.equal(2, spot.items[2589])
		Farm.StartSession()
		assert.is_true(Farm.Running())
		Farm.ResetSession()
		assert.is_true(Farm.Running()) -- a reset of a running session keeps it running
		Farm.StopSession()
		assert.is_false(Farm.Running())
	end)

	it("counts farming time only while something happens", function()
		Farm.StartSession()
		Farm.activity()
		for _ = 1, 10 do env.now = env.now + 1; Farm.Tick() end
		assert.equal(9, Farm.session().active) -- the first tick only starts the clock
		env.now = env.now + 200
		Farm.Tick()
		for _ = 1, 5 do env.now = env.now + 1; Farm.Tick() end
		assert.equal(9, Farm.session().active)
		Farm.StopSession()
		Farm.activity()
		for _ = 1, 5 do env.now = env.now + 1; Farm.Tick() end
		assert.equal(9, Farm.session().active)
	end)

	it("measures respawns from deaths and new spawns and flags a hyperspawn", function()
		local key = Farm.CurrentSpot()
		for i = 1, 3 do
			local died = env.now
			Farm.test.deaths[key] = Farm.test.deaths[key] or {}
			Farm.test.deaths[key][3197] = { died }
			env.now = env.now + 30
			Farm.pairRespawn(key, 3197, died + 20 + i, "12", true)
		end
		local spot = Farm.db().spots[key]
		local resp, n = Farm.Respawn(spot)
		assert.equal(22, resp)
		assert.equal(3, n)
		assert.is_true(Farm.IsHyper(resp, n))
		Farm.SetSetting("hyperSec", 15)
		assert.is_false(Farm.IsHyper(resp, n))
	end)

	it("pairs a death seen on a nameplate with the next mob of that kind", function()
		env.UnitCanAttack = function() return true end
		env.UnitIsPlayer = function() return false end
		env.UnitCreatureType = function() return "Humanoid" end
		env.UnitIsTapDenied = function() return false end
		env.UnitLevel = function() return 10 end
		local units = {}
		env.UnitGUID = function(u) return units[u].guid end
		env.UnitIsDead = function(u) return units[u].dead end
		units.nameplate1 = { guid = guid(3197, env.now - 500), dead = false }
		Farm.StartSession()
		Farm.test.onPlateAdded("nameplate1")
		units.nameplate1.dead = true
		Farm.test.onPlateRemoved("nameplate1")
		assert.equal(1, Farm.session().kills)
		env.now = env.now + 25
		units.nameplate2 = { guid = guid(3197, env.now - 5), dead = false }
		Farm.test.onPlateAdded("nameplate2")
		local resp, n = Farm.Respawn(Farm.db().spots["1411|Skull Rock"])
		assert.equal(20, resp)
		assert.equal(1, n)
	end)

	it("does not count critters on a client in another language", function()
		env.UnitCanAttack = function() return true end
		env.UnitIsPlayer = function() return false end
		env.UnitIsTapDenied = function() return false end
		env.UnitLevel = function() return 1 end
		env.UnitIsDead = function() return false end
		env.UnitGUID = function() return guid(721, env.now - 500) end
		Farm.StartSession()
		for _, answer in ipairs({ { "Kleintier" }, { "Bestiole", 8 } }) do
			env.UnitCreatureType = function() return answer[1], answer[2] end
			env.UnitIsDead = function() return false end
			Farm.test.onPlateAdded("nameplate1")
			env.UnitIsDead = function() return true end
			Farm.test.onPlateRemoved("nameplate1")
		end
		assert.equal(0, Farm.session().kills)
	end)

	it("keeps watching nameplates when the game hides the creature type (secret value)", function()
		local secret = {}
		env.issecretvalue = function(v) return v == secret end
		env.UnitCanAttack = function() return true end
		env.UnitIsPlayer = function() return false end
		env.UnitCreatureType = function() return secret end
		env.UnitIsTapDenied = function() return false end
		env.UnitLevel = function() return 10 end
		env.UnitIsDead = function() return false end
		env.UnitGUID = function() return guid(3197, env.now - 500) end
		Farm.StartSession()
		Farm.test.onPlateAdded("nameplate1")
		env.UnitIsDead = function() return true end
		Farm.test.onPlateRemoved("nameplate1")
		assert.equal(1, Farm.session().kills)
	end)

	it("sends a spot and reads it back", function()
		local spot = Farm.spotRec("1411|Skull Rock")
		spot.active, spot.copper, spot.xp, spot.x, spot.y = 1800, 50000, 20000, 55.2, 10.4
		spot.mobs[3197] = { name = "Burning Blade Fanatic", kills = 40, min = 9, max = 11 }
		spot.samples = { { 20 }, { 25 }, { 30 } }
		local msg = Share.Encode("1411|Skull Rock", spot)
		assert.truthy(msg)
		assert.truthy(#msg <= 250)
		local key, d = Share.Decode(msg)
		assert.equal("1411|Skull Rock", key)
		assert.equal(25, d.resp)
		assert.equal(3, d.n)
		assert.equal(100000, d.gph)
		assert.equal(40000, d.xph)
		assert.equal(9, d.lo)
		assert.equal(11, d.hi)
		assert.equal(55.2, d.x)
		assert.equal("Burning Blade Fanatic", d.mob)
		assert.is_nil(Share.Decode("1P x;y"))
		-- a crafted message cannot carry colour codes, links or textures
		local badKey, bad = Share.Decode("1P 1;|cffff0000Red|r;;1;;;1;1;0;0;0;|TInterface:64|t")
		assert.is_nil(badKey:match("^%w+|(.*)$"):find("|", 1, true))
		assert.is_nil(bad.mob:find("|", 1, true))
		-- too little farmed: nothing sent
		local small = Farm.spotRec("1411|Other")
		small.active = 60
		assert.is_nil(Share.Encode("1411|Other", small))
	end)

	it("takes other players' spots only with sharing on and merges them", function()
		env.Ambiguate = function(s) return s end
		local msg = "1P " .. table.concat({ "137", "Beren's Peril", "a", "5", "", "", "i", "l", "", "", "1e", "Ghoul" }, ";")
		Share.OnMessage(msg, "Other")
		assert.is_nil(next(Farm.db().shared))
		Farm.SetSetting("share", true)
		Share.OnMessage(msg, "Other")
		Share.OnMessage(msg, "Tester") -- own messages are ignored
		local e = Farm.db().shared["1411|Beren's Peril"]
		assert.truthy(e)
		local sum = Share.Summary(e)
		assert.equal(10, sum.resp)
		assert.equal(1, sum.players)
		assert.equal(18, sum.lo)
	end)

	it("treats your own characters as you and drops what they stored (sender with the second name)", function()
		env.Ambiguate = function(n) return n end
		Farm.SetSetting("share", true)
		Farm.db().sessions["Alt-"] = {} -- GetRealmName is empty on Forever
		env.BonanzaRested = { chars = { ["Alt-Family"] = {} } }
		local msg = "1P " .. table.concat({ "137", "Beren's Peril", "a", "5", "", "", "i", "l", "", "", "1e", "Ghoul" }, ";")
		Share.OnMessage(msg, "Alt Family")
		Share.OnMessage(msg, "Alt-Family")
		assert.is_nil(next(Farm.db().shared))
		Share.OnMessage(msg, "Alt Other") -- the same first name, another player
		assert.truthy(next(Farm.db().shared))
		local e = Farm.db().shared["1411|Beren's Peril"]
		e.players[Share.test.Token("Alt Family")] = { day = math.floor(env.now / 86400) }
		Share.Prune()
		assert.is_nil(e.players[Share.test.Token("Alt Family")])
		assert.truthy(e.players[Share.test.Token("Alt Other")])
	end)

	it("neither shares nor ranks a city (disenchanting there is no farming)", function()
		Farm.SetSetting("share", true)
		local city = Farm.spotRec("1454|Valley of Strength")
		city.map, city.active, city.copper, city.last = 1454, 7200, 5000000, env.now
		assert.is_nil(Share.Encode("1454|Valley of Strength", city))
		local day = math.floor(env.now / 86400)
		Farm.db().shared["1454|Valley of Strength"] = { map = 1454, sub = "Valley of Strength",
			players = { a = { day = day, mins = 60, gph = 100 } } }
		assert.equal(0, #Share.Board("gph"))
	end)

	it("does not count what is disenchanted in a town, nor the time there", function()
		Farm.StartSession()
		env.IsResting = function() return true end
		Farm.test.addItem(11176, 5)
		Farm.activity()
		Farm.Tick()
		env.now = env.now + 1
		Farm.Tick()
		assert.is_nil(Farm.session().items[11176])
		assert.equal(0, Farm.session().active)
		env.IsResting = function() return false end
		Farm.test.addItem(11176, 5)
		env.now = env.now + 1
		Farm.Tick()
		assert.equal(5, Farm.session().items[11176])
		assert.equal(1, Farm.session().active)
	end)

	it("counts neither kills nor XP in a town", function()
		local xp = 1000
		env.UnitXP = function() return xp end
		env.UnitXPMax = function() return 7600 end
		Farm.StartSession()
		Farm.test.onXP()
		env.IsResting = function() return true end
		Farm.addKill(3, "Guard", 30)
		xp = 1500
		Farm.test.onXP()
		assert.equal(0, Farm.session().kills or 0)
		assert.equal(0, Farm.session().xp or 0)
		env.IsResting = function() return false end
		Farm.addKill(3, "Boar", 10)
		xp = 1600
		Farm.test.onXP()
		assert.equal(1, Farm.session().kills)
		assert.equal(100, Farm.session().xp)
	end)

	it("drops shared spots saved with uncleaned names before 2.0.1", function()
		local day = math.floor(env.now / 86400)
		local shared = Farm.db().shared
		shared["1411|Beren's Peril"] = { map = 1411, sub = "Beren's Peril",
			players = { a = { day = day, mob = "|cffff0000Ghoul|r" } } }
		shared["1411||TInterface:64|t"] = { map = 1411, sub = "|TInterface:64|t", players = { a = { day = day } } }
		Share.Prune()
		assert.is_nil(shared["1411||TInterface:64|t"])
		local mob = shared["1411|Beren's Peril"].players.a.mob
		assert.is_nil(mob:find("|", 1, true))
	end)

	it("names a mob whose name was secret from the game's tooltip data", function()
		env.C_TooltipInfo = { GetHyperlink = function(l)
			return l:find("-11318-", 1, true) and { lines = { { leftText = "Ragefire Trogg" } } } or nil
		end }
		assert.equal("Ragefire Trogg", Farm.MobName(11318))
		assert.is_nil(Farm.MobName(1))
	end)

	it("leaves a secret addon message alone, even its length", function()
		env.Ambiguate = function(s) return s end
		local msg = "1P " .. table.concat({ "137", "Beren's Peril", "a", "5", "", "", "i", "l", "", "", "1e", "Ghoul" }, ";")
		env.issecretvalue = function(v) return v == msg end
		Farm.SetSetting("share", true)
		Share.OnMessage(msg, "Other")
		assert.is_nil(next(Farm.db().shared))
	end)

	it("keeps at most 2000 of other players' spots", function()
		local shared = Farm.db().shared
		for i = 1, 2000 do shared["1|spot" .. i] = { map = 1, sub = "spot" .. i, players = { t = { day = 1 } } } end
		Share.Store("1|new", { map = 1, sub = "new" }, "tok")
		assert.is_nil(shared["1|new"])
		Share.Store("1|spot5", { map = 1, sub = "spot5", resp = 30 }, "tok")
		assert.equal(30, shared["1|spot5"].players.tok.resp)
	end)

	it("answers no spot request it could not send", function()
		env.Ambiguate = function(s) return s end
		env.C_ChatInfo = { SendAddonMessage = function() return true end }
		Farm.SetSetting("share", true)
		Share.OnMessage("1Q", "Other") -- not in the channel: cannot send
		env.now = env.now + 20
		Share.Pump()
		assert.equal(0, #Share.test.Queue())
	end)

	it("takes quest XP off the next XP update only for a few seconds", function()
		env.xp = 0
		env.UnitXP = function() return env.xp end
		env.UnitXPMax = function() return 5000 end
		env.UnitLevel = function() return 10 end
		Farm.StartSession()
		Farm.test.onXP() -- the starting point
		Farm.test.onEvent(nil, "QUEST_TURNED_IN", 100, 200)
		env.xp = 200
		Farm.test.onXP()
		assert.equal(0, Farm.session().xp) -- the quest's own XP
		-- a reward that never showed as XP no longer eats the XP of a kill later on
		Farm.test.onEvent(nil, "QUEST_TURNED_IN", 101, 300)
		env.now = env.now + 10
		env.xp = 250
		Farm.test.onXP()
		assert.equal(50, Farm.session().xp)
	end)

	it("keeps the session under the character's known realm when the client reports none", function()
		env.BonanzaDB["Tester-Realm"] = { name = "Tester", realm = "Realm", ts = 1 }
		env.GetRealmName = function() return "" end
		Farm.StartSession()
		assert.truthy(Farm.db().sessions["Tester-Realm"])
		assert.is_nil(Farm.db().sessions["Tester-"])
	end)

	it("answers the sharing question with Yes, No or /bz share, refreshing the windows once", function()
		local refreshes = 0
		Farm.onChange = function() refreshes = refreshes + 1 end
		assert.is_nil(Farm.db().settings.asked) -- the Spots window shows the strip
		Share.Set(false)
		assert.is_true(Farm.db().settings.asked)
		assert.is_false(Share.Enabled())
		assert.equal(1, refreshes)
		Share.Set(true)
		assert.is_true(Share.Enabled())
	end)

	it("lists spots for the player's level, hyperspawns first", function()
		local spot = Farm.spotRec("1411|Skull Rock")
		spot.active = 600
		spot.mobs[3197] = { name = "Fanatic", kills = 10, min = 9, max = 11 }
		spot.samples = { { 20 }, { 22 }, { 24 } }
		spot.kills = 20
		local rows = FarmUI.SpotsFor(10, 3, "respawn", false)
		assert.equal("own", rows[1].source)
		-- a rest area (town, capital) is no grinding spot
		spot.rest = true
		assert.is_false(FarmUI.IsGrindSpot(spot))
		spot.rest = nil
		local city = Farm.spotRec("1454|Valley of Strength")
		city.map, city.kills, city.samples = 1454, 50, { { 20 }, { 22 }, { 24 } }
		assert.is_false(FarmUI.IsGrindSpot(city))
		assert.equal("own", rows[1].source)
		for _, r in ipairs(rows) do
			assert.truthy((r.lo or 0) <= 13 and (r.hi or 99) >= 7)
		end
		local all = FarmUI.SpotsFor(10, 3, "respawn", true)
		assert.truthy(#all >= #ns.SPOTS + 1)
	end)

	it("adds name flag and class only with the leaderboard name switch on, older readers unaffected", function()
		env.UnitClass = function() return "Mage", "MAGE" end
		local spot = Farm.spotRec("1411|Skull Rock")
		spot.active, spot.copper, spot.xp = 3600, 50000, 20000
		local plain = Share.Encode("1411|Skull Rock", spot)
		local _, d = Share.Decode(plain)
		assert.is_nil(d.class)
		Farm.SetSetting("shareName", true)
		local msg = Share.Encode("1411|Skull Rock", spot)
		assert.truthy(msg:match(";1;M$"))
		assert.truthy(#msg <= 250)
		local _, d2 = Share.Decode(msg)
		assert.equal("M", d2.class)
		assert.is_true(d2.named)
		-- the name comes from the sender, only when allowed
		env.Ambiguate = function(s) return (s:gsub("%-.*", "")) end
		Farm.SetSetting("share", true)
		local tail = { "137", "Beren's Peril", "a", "5", "1hs", "", "i", "l", "", "", "1e", "Ghoul" }
		Share.OnMessage("1P " .. table.concat(tail, ";") .. ";1;W", "Named-Realm")
		Share.OnMessage("1P " .. table.concat(tail, ";"), "Anon-Realm")
		local named, anon = 0, 0
		for _, p in pairs(Farm.db().shared["1411|Beren's Peril"].players) do
			if p.name == "Named" and p.class == "W" then named = named + 1 end
			if not p.name and not p.class then anon = anon + 1 end
		end
		assert.equal(1, named)
		assert.equal(1, anon)
	end)

	it("ranks the leaderboard: 30 minutes, outliers dropped, anonymous players numbered", function()
		Farm.SetSetting("share", true)
		local today = math.floor(env.now / 86400)
		local players = {
			a = { day = today, mins = 60, gph = 100, name = "Ann" },
			b = { day = today, mins = 60, gph = 120 },
			c = { day = today, mins = 60, gph = 110 },
			d = { day = today, mins = 60, gph = 1000 }, -- more than 3x the median
			e = { day = today, mins = 10, gph = 500 },  -- too short
			f = { day = today - 8, mins = 60, gph = 300 }, -- older than a week
		}
		Farm.db().shared["1411|Skull Rock"] = { map = 1411, sub = "Skull Rock", players = players }
		local board = Share.Board("gph")
		assert.equal(3, #board)
		assert.equal("Player 1", board[1].label)
		assert.equal(120, board[1].gph)
		assert.equal("Player 2", board[2].label)
		assert.equal("Ann", board[3].label)
		Farm.SetSetting("share", false)
		assert.equal(0, #Share.Board("gph"))
	end)

	it("sorts spots for you with a reason, the right level first", function()
		local near = Farm.spotRec("1411|Skull Rock")
		near.map, near.active, near.kills, near.xp = 1411, 3600, 60, 50000
		near.mobs[1] = { name = "Fanatic", kills = 60, min = 10, max = 11 }
		near.samples = { { 20 }, { 22 }, { 24 } }
		local low = Farm.spotRec("1411|Low")
		low.map, low.active, low.kills, low.xp = 1411, 3600, 60, 60000
		low.mobs[2] = { name = "Boar", kills = 60, min = 6, max = 6 }
		local rows = FarmUI.SpotsFor(10, 5, "foryou", false)
		assert.equal("1411|Skull Rock", rows[1].key)
		assert.truthy(rows[1].fy.reason:find("Your level", 1, true))
		assert.truthy(rows[1].fy.reason:find("hyperspawn", 1, true))
		assert.truthy(rows[1].fy.reason:find("same zone", 1, true))
		local lines = {}
		FarmUI.WhyLines({ AddLine = function(_, t) lines[#lines + 1] = t end,
			AddDoubleLine = function(_, t) lines[#lines + 1] = t end }, rows[1])
		assert.truthy(#lines >= 6)
	end)

	it("formats money and numbers", function()
		assert.equal("12g 34s", FarmUI.money(123456, true))
		assert.equal("5s 6c", FarmUI.money(506, true))
		assert.equal("1500", FarmUI.num(1500))
		assert.equal("12.3k", FarmUI.num(12345))
	end)
end)
