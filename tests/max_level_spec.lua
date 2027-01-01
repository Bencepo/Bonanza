-- At the level cap XP per hour is left out of the cards, the Spots window and the bar; the saved
-- choices stay for the characters still levelling.
local wow = require("tests.helpers.wow")
local ui = require("tests.helpers.ui")

local FILES = { "Libs/LibStub/LibStub.lua", "Libs/BencepoUI/BencepoUI.lua", "SpotsData.lua", "Farm.lua",
	"Share.lua", "Gather.lua", "GatherDB.lua", "FarmUI.lua", "GatherUI.lua", "Rested.lua", "Bonanza.lua" }

describe("Bonanza at max level", function()
	local ns, env

	before_each(function()
		ns, env = wow.Load("Bonanza", FILES, function(e)
			ui.install(e)
			e.C_Map = {
				GetBestMapForUnit = function() return 1411 end,
				GetMapInfo = function(id) return { name = "Map " .. id } end,
			}
		end)
		ns.charKey = function() return "Tester-Realm" end
		ns.Farm.db().sessions["Tester-Realm"] = { running = true, active = 3600, copper = 320000, xp = 5000, kills = 210,
			items = {}, mobs = {}, spots = {} }
		ns.FarmUI.ToggleSpots() -- sets the look up
		ns.FarmUI.ToggleSpots()
	end)

	it("knows the cap", function()
		env.level = 59
		assert.is_false(ns.FarmUI.AtMax())
		env.level = 60
		assert.is_true(ns.FarmUI.AtMax())
	end)

	it("shows kills instead of XP on the simple card", function()
		ns.FarmUI.useShape("simple")
		ns.FarmUI.Toggle()
		local seen
		local card = env.BonanzaCard
		card.xp.value = { SetText = function(_, t) seen = t end }
		env.level = 59
		ns.FarmUI.Refresh()
		assert.truthy(seen:find("5000 XP", 1, true) or seen:find("XP", 1, true))
		env.level = 60
		ns.FarmUI.Refresh()
		assert.equal("210 kills", seen)
	end)

	it("shows kills and no inner ring on the radar card", function()
		ns.FarmUI.useShape("round")
		ns.FarmUI.Toggle()
		local card = env.BonanzaRadar
		env.level, env.xp, env.xpMax = 59, 50, 100
		ns.FarmUI.Refresh()
		assert.truthy(card.xp.text:find("XP", 1, true))
		assert.is_true(card.inner.tex.shown)
		env.level = 60
		ns.FarmUI.Refresh()
		assert.equal("210 kills", card.xp.text)
		assert.is_false(card.inner.tex.shown)
		card:Fire("OnEnter")
		local all = table.concat(env.GameTooltip.lines, "\n")
		assert.is_nil(all:find("Next level", 1, true))
		assert.is_nil(all:find("Inner ring", 1, true))
	end)

	it("leaves XP per hour out of the bar and its tooltip", function()
		local function keys(all)
			local out = {}
			for _, e in ipairs(ns.test.hudLineList(all)) do out[e.key] = e.text end
			return out
		end
		ns.test.hudSettings().lines.farm = true
		env.level = 59
		assert.truthy(keys().xp)
		assert.truthy(keys().farm:find("XP", 1, true))
		env.level = 60
		assert.is_nil(keys().xp)
		assert.is_nil(keys(true).xp)
		assert.truthy(keys().gold)
		assert.truthy(keys().kills)
		assert.is_nil(keys().farm:find("XP", 1, true))
	end)

	it("keeps the XP sort saved but does not use it", function()
		local cfg = ns.Farm.db().settings
		cfg.spotSort, cfg.topSort = "xp", "xph"
		env.level = 60
		assert.equal("foryou", ns.FarmUI.SpotSort(cfg))
		assert.equal("gph", ns.FarmUI.TopSort(cfg))
		env.level = 59
		assert.equal("xp", ns.FarmUI.SpotSort(cfg))
		assert.equal("xph", ns.FarmUI.TopSort(cfg))
		assert.equal("xp", cfg.spotSort)
	end)

	it("drops the XP column of the Spots window, also on a level up while it is open", function()
		env.level = 59
		ns.FarmUI.ToggleSpots()
		ns.Farm.db().settings.spotsAll = true
		ns.FarmUI.Refresh()
		local function xpCols()
			local n = 0
			for _, f in ipairs(env.frames) do
				if f.cols and f.shown and f.cols[3].shown then n = n + 1 end
			end
			return n
		end
		assert.is_true(xpCols() > 0)
		env.level = 60
		ns.FarmUI.Refresh()
		assert.equal(0, xpCols())
		env.level = 59
		ns.FarmUI.Refresh()
		assert.is_true(xpCols() > 0)
	end)
end)
