local wow = require("tests.helpers.wow")

describe("Bonanza rested XP of alts", function()
	local Rested, env
	local H = 3600

	before_each(function()
		local ns
		ns, env = wow.Load("Bonanza", { "Rested.lua" }, function(e)
			e.now = 1000000
			e.GetServerTime = function() return e.now end
			e.UnitFullName = function() return "Alt", "Realm" end
			e.UnitLevel = function() return e.level or 20 end
			e.UnitXP = function() return e.xp or 0 end
			e.UnitXPMax = function() return e.xpMax or 10000 end
			e.GetXPExhaustion = function() return e.exhaustion end
			e.IsResting = function() return e.resting or false end
			e.UnitClass = function() return "Warrior", "WARRIOR" end
			e.GetMaxPlayerLevel = function() return 60 end
		end)
		Rested = ns.Rested
		Rested.setNow(function() return env.now end)
	end)

	it("gains 5% of a level per 8 hours when resting", function()
		local rested, cap, left = Rested.Estimate({ xpMax = 10000, rested = 0, resting = true, time = env.now - 8 * H }, env.now)
		assert.equal(500, rested)
		assert.equal(15000, cap)
		assert.is_true(math.abs(left - 29 * 8 * H) < 1)
	end)

	it("gains a quarter of that out in the world", function()
		local rested = Rested.Estimate({ xpMax = 10000, rested = 1000, time = env.now - 8 * H }, env.now)
		assert.equal(1125, rested)
	end)

	it("stops at one and a half levels", function()
		local rested, cap, left = Rested.Estimate({ xpMax = 10000, rested = 14900, resting = true, time = env.now - 100 * H }, env.now)
		assert.equal(15000, rested)
		assert.equal(cap, rested)
		assert.equal(0, left)
	end)

	it("gives nothing without a level's XP (max level)", function()
		local rested, cap, left = Rested.Estimate({ xpMax = 0, rested = 0, time = 0 }, env.now)
		assert.equal(0, rested); assert.equal(0, cap); assert.equal(0, left)
	end)

	it("formats the time until full", function()
		assert.equal("3d 4h", Rested.Duration(3 * 86400 + 4 * H + 59))
		assert.equal("5h 12m", Rested.Duration(5 * H + 12 * 60))
		assert.equal("1m", Rested.Duration(10))
	end)

	it("records the character and keeps the last XP when it reads 0 at logout", function()
		env.xp, env.xpMax, env.exhaustion, env.resting = 4000, 10000, 2500, true
		local rec = Rested.Record()
		assert.equal("Alt", rec.name)
		assert.equal("WARRIOR", rec.class)
		assert.equal(2500, rec.rested)
		assert.is_true(rec.resting)
		env.xp, env.xpMax, env.resting = 0, 0, false
		env.now = env.now + 60
		rec = Rested.Record()
		assert.equal(4000, rec.xp)
		assert.equal(10000, rec.xpMax)
		assert.is_nil(rec.resting)
		assert.equal(env.now, rec.time)
		assert.equal(rec, env.BonanzaRested.chars["Alt-Realm"])
	end)

	it("sorts the most rested first and hides max level unless asked", function()
		local chars = Rested.db().chars
		chars["A-R"] = { name = "A", level = 10, xpMax = 1000, rested = 100, time = env.now }
		chars["B-R"] = { name = "B", level = 30, xpMax = 1000, rested = 900, time = env.now }
		chars["C-R"] = { name = "C", level = 60, xpMax = 0, rested = 0, maxed = true, time = env.now }
		local rows = Rested.Rows(env.now)
		assert.equal(2, #rows)
		assert.equal("B-R", rows[1].key)
		assert.equal(3, #Rested.Rows(env.now, true))
	end)
end)
