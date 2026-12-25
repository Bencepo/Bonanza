local wow = require("tests.helpers.wow")

-- Dec 25 (Ben's SpikeSpotter log): Bonanza 6-21 ms a second after each craft, in the same frame as
-- VendorFloor. Crafting fires TRADE_SKILL_LIST_UPDATE after every craft and every recipe was read
-- again each time. Event counts against work done.
describe("recipes while crafting", function()
	local ns, env, T, reads, ids, prof, timers, clock

	local RECIPES = 300

	before_each(function()
		reads, prof, timers, clock = 0, "Tailoring", {}, 0
		ids = {}
		for i = 1, RECIPES do ids[i] = i end
		ns, env = wow.Load("Bonanza", { "SpotsData.lua", "Farm.lua", "Share.lua", "FarmUI.lua", "Bonanza.lua" }, function(e)
			e.BonanzaDB = {}
			e.C_TradeSkillUI = {
				GetAllRecipeIDs = function() local t = {} for i, v in ipairs(ids) do t[i] = v end return t end,
				GetRecipeInfo = function(id) reads = reads + 1 return { name = "Recipe " .. id, learned = id % 2 == 0, relativeDifficulty = 1 } end,
				GetBaseProfessionInfo = function() return { professionName = prof } end,
				IsTradeSkillLinked = function() return false end,
				IsTradeSkillGuild = function() return false end,
				IsNPCCrafting = function() return false end,
			}
		end)
		T = ns.test
		rawset(env, "C_Timer", { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return wow.stub end })
		rawset(env, "GetTime", function() return clock end)
	end)

	local function RunTimers()
		local run = timers
		timers = {}
		for _, fn in ipairs(run) do fn() end
	end
	local function Update(forced)
		T.recipesSoon(forced)
		clock = clock + 1.5
		RunTimers()
	end

	it("50 crafts read the recipes once, not 50 times", function()
		Update(true) -- the window opens
		assert.equal(RECIPES, reads)
		local t0 = os.clock()
		for _ = 1, 50 do
			for _ = 1, 4 do T.recipesSoon(false) end -- a few list updates per craft
			clock = clock + 1.5
			RunTimers()
		end
		print(("\n[perf] 50 crafts (200 TRADE_SKILL_LIST_UPDATE, %d recipes): %d recipe reads (before: %d), %.1f ms"):format(
			RECIPES, reads - RECIPES, 50 * RECIPES, (os.clock() - t0) * 1000))
		assert.equal(RECIPES, reads)
		assert.equal(150, #T.store().recipes.Tailoring.known)
	end)

	it("reads again for a new count, another profession, a learned recipe or after 10 minutes", function()
		Update(true)
		local n = reads
		ids[#ids + 1] = RECIPES + 1
		Update(false)
		assert.is_true(reads > n)
		n = reads
		prof = "Alchemy"
		Update(false)
		assert.is_true(reads > n)
		assert.is_table(T.store().recipes.Alchemy)
		n = reads
		Update(true) -- NEW_RECIPE_LEARNED
		assert.is_true(reads > n)
		n = reads
		Update(false)
		assert.equal(n, reads)
		clock = clock + 601
		Update(false)
		assert.is_true(reads > n)
	end)

	it("a window still loading is read again on its next update", function()
		prof = ""
		Update(true)
		assert.is_nil(T.store().recipes)
		prof = "Tailoring"
		Update(false)
		assert.is_table(T.store().recipes.Tailoring)
	end)
end)
