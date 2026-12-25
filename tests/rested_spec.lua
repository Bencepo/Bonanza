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
			e.IsPlayerSpell = function(id) return e.knownSpells and e.knownSpells[id] or false end
			e.C_UnitAuras = { GetPlayerAuraBySpellID = function(id)
				return e.auraPoints and id == 1225478 and { spellId = id, points = { e.auraPoints } } or nil
			end }
			e.C_Spell = { GetSpellDescription = function(id) return e.spellDesc and e.spellDesc[id] or "" end }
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

	describe("Well Rested (Legacy talent)", function()
		it("adds 4% per rank to the rate and the cap", function()
			local rec = { xpMax = 10000, rested = 0, resting = true, time = env.now - 8 * H }
			local rested, cap = Rested.Estimate(rec, env.now, 5)
			assert.equal(600, rested) -- 5% * 1.2
			assert.equal(18000, cap)   -- 1.5 levels * 1.2 = 1.8 levels
			rested, cap = Rested.Estimate(rec, env.now, 2)
			assert.equal(540, rested)
			assert.equal(16200, cap)
			rested = Rested.Estimate({ xpMax = 10000, rested = 0, time = env.now - 8 * H }, env.now, 5)
			assert.equal(150, rested) -- a quarter out in the world
		end)

		it("stops at the raised cap", function()
			local rested, cap, left = Rested.Estimate({ xpMax = 10000, rested = 17000, resting = true,
				time = env.now - 100 * H }, env.now, 5)
			assert.equal(18000, cap)
			assert.equal(18000, rested)
			assert.equal(0, left)
		end)

		it("uses the rank set by the player when the game does not tell", function()
			local rec = { xpMax = 10000, rested = 0, resting = true, time = env.now - 8 * H }
			assert.equal(0, (Rested.Rank(rec)))
			Rested.db().settings.wellRested = 3
			local rank, src = Rested.Rank(rec)
			assert.equal(3, rank)
			assert.equal("manual", src)
			assert.equal(560, (Rested.Estimate(rec, env.now)))
		end)

		it("prefers the character's rank from the game over the setting", function()
			Rested.db().settings.wellRested = 1
			local rank, src = Rested.Rank({ wellRested = 4 })
			assert.equal(4, rank)
			assert.equal("game", src)
			assert.equal(5, (Rested.Rank({ wellRested = 9 })))
		end)

		it("reads the rank from the hidden aura, else the description, only when the spell is known", function()
			assert.is_nil(Rested.GameRank())
			env.auraPoints = 12
			assert.is_nil(Rested.GameRank()) -- not known: nothing read
			env.knownSpells = { [1225478] = true }
			assert.equal(3, Rested.GameRank())
			env.auraPoints = nil
			env.spellDesc = { [1225478] = "Your rested experience accumulates 8% faster and your rested experience cap is increased by 8%." }
			assert.equal(2, Rested.GameRank())
			env.spellDesc = nil
			assert.is_nil(Rested.GameRank())
		end)

		it("records the rank with the character and seeds the setting once", function()
			env.xp, env.xpMax, env.exhaustion = 100, 10000, 0
			env.knownSpells = { [1225478] = true }
			env.auraPoints = 20
			local rec = Rested.Record()
			assert.equal(5, rec.wellRested)
			assert.equal(5, Rested.db().settings.wellRested)
			Rested.db().settings.wellRested = 2
			env.auraPoints = nil
			rec = Rested.Record()
			assert.equal(5, rec.wellRested) -- kept when the game says nothing this time
			assert.equal(2, Rested.db().settings.wellRested)
		end)
	end)
end)
