-- The dungeon view of the Spots window, the recording behind it and the bar's level tooltip.
local wow = require("tests.helpers.wow")
local ui = require("tests.helpers.ui")

local FILES = { "Libs/LibStub/LibStub.lua", "Libs/BencepoUI/BencepoUI.lua", "SpotsData.lua", "Farm.lua",
	"Share.lua", "Gather.lua", "GatherDB.lua", "FarmUI.lua", "GatherUI.lua", "Dungeons.lua", "Rested.lua", "Bonanza.lua" }

for _, locale in ipairs({ "enUS", "deDE" }) do
	describe("Bonanza dungeons (" .. locale .. ")", function()
		local ns, env, D, char_

		before_each(function()
			local files = {}
			if locale == "deDE" then files[1] = "Locales.deDE.lua" end
			for _, f in ipairs(FILES) do files[#files + 1] = f end
			ns, env = wow.Load("Bonanza", files, function(e)
				ui.install(e)
				e.GetLocale = function() return locale end
				e.C_Map = { GetBestMapForUnit = function() return 1411 end, GetMapInfo = function() return { name = "Durotar" } end }
			end)
			D, char_ = ns.Dungeons, ns.store()
			env.level = 45
			char_.dungeons = {
				{ name = "Uldaman", level = 43, minutes = 60, xp = 30000, copper = 10000, loot = 50000, kills = 80, deaths = 1, date = "2026-12-01 10:00" },
				{ id = 70, name = "Uldaman", level = 44, minutes = 120, xp = 60000, copper = 0, loot = 10000, worth = 120000, kills = 90, deaths = 0, date = "2026-12-03 10:00" },
				{ name = "Zul'Farrak", level = 45, minutes = 30, xp = 20000, copper = 20000, loot = 0, date = "2026-12-04 10:00" },
				{ name = "Ragefire Chasm", level = 15, minutes = 20, xp = 4000, copper = 1000, loot = 0, date = "2026-11-01 10:00" },
			}
		end)

		it("sums visits per dungeon, older ones without an ID included", function()
			local list = D.Sort(D.Groups(char_.dungeons, 45), "gph")
			assert.equal(2, #list)
			local u = list[1]
			assert.equal(70, u.key)
			assert.equal(2, u.visits)
			assert.equal(90, u.avg)
			assert.equal(60000, u.gph) -- (10000 + 50000 + 120000) copper in 3 hours
			assert.equal(30000, u.xph)
			assert.equal(1, u.ah)
			assert.same({ 43, 44 }, { u.lo, u.hi })
			assert.equal("Zul'Farrak", D.Sort(list, "xph")[1].name)
			assert.equal(3, #D.Groups(char_.dungeons))
		end)

		it("gives no rate below 10 minutes and sorts those last", function()
			local list = D.Sort(D.Groups({ { name = "A", level = 45, minutes = 3, copper = 90000 },
				{ name = "B", level = 45, minutes = 30, copper = -500 } }), "gph")
			assert.equal("B", list[1].name)
			assert.equal(-1000, list[1].gph)
			assert.is_nil(list[2].gph)
			assert.same({}, D.Groups(nil))
		end)

		it("shows the list, filters by level and hides the other views", function()
			ns.FarmUI.ToggleDungeons()
			local t = ns.FarmUI.dungeonView.test
			assert.equal(2, #t.body.data)
			assert.equal("Zul'Farrak", t.body.rows[1].name.text)
			assert.is_true(t.body.rows[1].mark.shown)
			assert.is_false(t.body.rows[2].mark.shown)
			assert.is_true(t.sort.shown)
			t.tip(env.GameTooltip, t.body.data[2])
			ns.Farm.db().settings.dungeonsAll = true
			ns.FarmUI.Refresh()
			assert.equal(3, #t.body.data)
			ns.FarmUI.ToggleDungeons()
			assert.is_false(env.BonanzaSpotsWindow.shown)
			for _, v in ipairs({ "gather", "top", "spots" }) do
				ns.Farm.db().settings.spotsView = v
				if not env.BonanzaSpotsWindow.shown then ns.FarmUI.ToggleSpots() end
				ns.FarmUI.Refresh()
				assert.is_false(t.body.parent.shown)
			end
		end)

		it("leaves XP out at the level cap", function()
			env.level = 60
			ns.Farm.db().settings.dungeonsAll = true
			ns.FarmUI.ToggleDungeons()
			local t = ns.FarmUI.dungeonView.test
			assert.is_false(t.sort.shown)
			assert.is_false(t.heads[3].shown)
			assert.is_false(t.body.rows[1].cells[3].shown)
			assert.equal("Uldaman", t.body.rows[1].name.text)
			assert.equal("xph", (function() env.level = 45 return D.SortBy(ns.Farm.db().settings) end)())
		end)

		it("keeps dungeons out of the Spots list, the entrance outside stays", function()
			local now = os.time()
			local function spot(t)
				t.active, t.copper, t.xp, t.kills, t.last, t.first = 3600, 50000, 9000, 60, now, now
				t.items, t.mobs, t.samples = {}, { [1] = { kills = 60, min = 44, max = 46 } }, {}
				return t
			end
			ns.Farm.db().spots = {
				["1|Outside"] = spot({ map = 1411, zone = "Durotar", sub = "Skull Rock", x = 50, y = 20 }),
				["2|New"] = spot({ map = 1411, zone = "Some Dungeon", sub = "Hall", inst = true }),
				["3|Old"] = spot({ map = 1411, zone = "Uldaman", sub = "Hall of the Keepers" }),
				["4|Sub"] = spot({ map = 1411, zone = "Badlands", sub = "Uldaman" }),
				["5|Gate"] = spot({ map = 1411, zone = "Badlands", sub = "Uldaman", x = 44, y = 12 }),
			}
			local got = {}
			for _, s in ipairs(ns.FarmUI.AllSpots()) do if s.source == "own" then got[#got + 1] = s.key end end
			table.sort(got)
			assert.same({ "1|Outside", "5|Gate" }, got)
		end)

		it("says when there is nothing yet", function()
			local t
			char_.dungeons = nil
			ns.FarmUI.ToggleDungeons()
			t = ns.FarmUI.dungeonView.test
			assert.equal(ns.L["No dungeon runs yet. Your next one shows up here."], t.empty.text)
			char_.dungeons = { { name = "Ragefire Chasm", level = 15, minutes = 20 } }
			ns.FarmUI.Refresh()
			assert.equal(ns.L["No visit around your level yet. All shows the others."], t.empty.text)
		end)

		it("records the instance ID and the loot's auction value", function()
			local T = ns.test
			char_.dungeons = nil
			ns.Farm.ItemsValue = function(items) return (items[4306] or 0) * 1000 end
			env.inInstance, env.instanceType = true, "party"
			env.GetInstanceInfo = function() return "Uldaman", "party", 1, "", 5, 0, false, 70 end
			T.dungeonCheck()
			T.dungeonLoot("You receive loot: |cffffffff|Hitem:4306::::|h[Silk Cloth]|h|rx3.")
			T.dungeonLoot("Somebody says hello")
			assert.same({ [4306] = 3 }, char_.dungeonRun.items)
			env.now = env.now + 1200
			T.dungeonCheck()
			env.inInstance, env.instanceType = false, "none"
			T.dungeonCheck()
			local d = char_.dungeons[1]
			assert.equal(70, d.id)
			assert.equal(3000, d.worth)
			assert.is_nil(d.items)
		end)

		it("lists the last full levels in the level tooltip, not at the cap", function()
			local T = ns.test
			char_.splits = { { level = 40, dur = 100, partial = true } }
			for l = 41, 46 do char_.splits[#char_.splits + 1] = { level = l, dur = 3600 * (l - 40) } end
			local list, avg = T.lastLevels(char_, 5)
			assert.equal(5, #list)
			assert.same({ level = 45, sec = 6 * 3600 }, list[1])
			assert.equal(4 * 3600, avg)
			local n = 0
			local tip = { AddLine = function() n = n + 1 end, AddDoubleLine = function() n = n + 1 end }
			T.levelTip(tip)
			assert.equal(8, n)
			env.level, n = 60, 0
			T.levelTip(tip)
			assert.equal(0, n)
		end)
	end)
end
