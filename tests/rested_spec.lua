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

	it("records the character and keeps the last XP and its time when it reads 0 at logout", function()
		env.xp, env.xpMax, env.exhaustion, env.resting = 4000, 10000, 2500, true
		local t0 = env.now
		local rec = Rested.Record()
		assert.equal("Alt", rec.name)
		assert.equal("WARRIOR", rec.class)
		assert.equal(2500, rec.rested)
		assert.is_true(rec.resting)
		env.xp, env.xpMax = 0, 0
		env.now = env.now + 60
		rec = Rested.Record(true)
		assert.equal(4000, rec.xp)
		assert.equal(10000, rec.xpMax)
		assert.equal(t0, rec.time) -- the estimate counts from the last good values
		assert.equal(rec, env.BonanzaRested.chars["Alt-Realm"])
	end)

	describe("resting state at logout", function()
		before_each(function() Rested.ResetSession() end)

		it("keeps the last state seen in the world when IsResting reads false at logout (Ben's alts)", function()
			env.xp, env.xpMax, env.exhaustion, env.resting = 4000, 10000, 2500, true
			Rested.SeeResting() -- PLAYER_UPDATE_RESTING in the inn
			Rested.Record()
			env.resting = false -- the game has torn the player down
			env.now = env.now + 30
			local rec = Rested.Record(true)
			assert.is_true(rec.resting)
		end)

		it("records leaving the inn before the logout", function()
			env.xp, env.xpMax, env.exhaustion, env.resting = 4000, 10000, 2500, true
			Rested.Record()
			env.resting = false
			env.now = env.now + 10
			Rested.SeeResting() -- PLAYER_UPDATE_RESTING on the way out
			local rec = Rested.Record(true)
			assert.is_nil(rec.resting)
			assert.equal(env.now, rec.restingAt)
		end)

		it("counts a capital city as resting when IsResting does not", function()
			env.xp, env.xpMax, env.exhaustion, env.resting = 4000, 10000, 0, false
			env.C_Map = { GetBestMapForUnit = function() return 1454 end } -- Orgrimmar
			assert.is_true(Rested.Record().resting)
			env.C_Map = { GetBestMapForUnit = function() return 1411 end } -- Durotar
			assert.is_nil(Rested.Record().resting)
		end)
	end)

	describe("learning from the next login", function()
		before_each(function() Rested.ResetSession() end)

		local function saved(resting)
			Rested.db().chars["Alt-Realm"] = { name = "Alt", realm = "Realm", level = 20, xp = 100, xpMax = 10000,
				rested = 1000, resting = resting, time = env.now - 8 * H }
		end

		it("sees the inn rate where the record said away and counts the fix", function()
			saved(nil)
			env.xp, env.xpMax, env.exhaustion = 100, 10000, 1500 -- +500 in 8 h: the inn rate
			local rec = Rested.Record()
			assert.equal("resting", rec.lastOffline)
			assert.equal(1, Rested.db().settings.restFixed)
			assert.equal(1, Rested.db().settings.restSamples[1])
			assert.equal(1500, rec.rested)
		end)

		it("sees the outside rate", function()
			saved(nil)
			env.xp, env.xpMax, env.exhaustion = 100, 10000, 1125
			local rec = Rested.Record()
			assert.equal("away", rec.lastOffline)
			assert.is_nil(Rested.db().settings.restFixed)
		end)

		it("learns only once per session and not from a short gap, a new level or a full cap", function()
			saved(true)
			Rested.db().chars["Alt-Realm"].time = env.now - 60
			env.xp, env.xpMax, env.exhaustion = 100, 10000, 1010
			assert.is_nil(Rested.Record().lastOffline)
			assert.is_nil(Rested.Observe({ level = 19, xpMax = 10000, rested = 0, time = 0 }, 500, 10000, 20, 8 * H))
			assert.is_nil(Rested.Observe({ level = 20, xpMax = 10000, rested = 0, time = 0 }, 15000, 10000, 20, 800 * H))
		end)

		it("waits for real XP after login before it learns", function()
			saved(true)
			env.xp, env.xpMax, env.exhaustion = 0, 0, 0
			assert.is_nil(Rested.Record().lastOffline)
			env.xp, env.xpMax, env.exhaustion = 100, 10000, 1500
			assert.equal("resting", Rested.Record().lastOffline)
		end)

		it("corrects the rate by the median of at least three samples", function()
			assert.equal(1, Rested.Factor())
			Rested.db().settings.restSamples = { 1.2, 1.2 }
			assert.equal(1, Rested.Factor())
			Rested.db().settings.restSamples = { 1.2, 1.1, 5 }
			assert.equal(1.2, Rested.Factor())
			local rested = Rested.Estimate({ xpMax = 10000, rested = 0, resting = true, time = env.now - 8 * H }, env.now, 0)
			assert.equal(600, rested)
			Rested.db().settings.restSamples = { 9, 9, 9 }
			assert.equal(2, Rested.Factor())
		end)
	end)

	describe("sorting the window", function()
		local function chars()
			local c = Rested.db().chars
			c["Bob-R"] = { name = "Bob", level = 30, xpMax = 10000, rested = 1000, resting = true, time = env.now }
			c["amy-R"] = { name = "amy", level = 10, xpMax = 1000, rested = 1400, resting = true, time = env.now }
			c["Cid-R"] = { name = "Cid", level = 20, xpMax = 5000, rested = 7400, resting = true, time = env.now }
			c["Max-R"] = { name = "Max", level = 60, xpMax = 0, rested = 0, maxed = true, time = env.now }
		end
		local function order(rows)
			local out = {}
			for i, r in ipairs(rows) do out[i] = r.rec.name end
			return table.concat(out, ",")
		end

		it("sorts by level, name, rested amount and time until full, both ways", function()
			chars()
			assert.equal("Max,Bob,Cid,amy", order(Rested.Rows(env.now, true, "level", true)))
			assert.equal("amy,Cid,Bob,Max", order(Rested.Rows(env.now, true, "level", false)))
			assert.equal("amy,Bob,Cid,Max", order(Rested.Rows(env.now, true, "name", false)))
			assert.equal("Cid,amy,Bob", order(Rested.Rows(env.now, false, "rested", true)))
			-- full: amy 100 XP left, Cid 100 XP left at a faster rate, Bob 14000; max level last both ways
			assert.equal("Cid,amy,Bob,Max", order(Rested.Rows(env.now, true, "full", false)))
			assert.equal("Bob,amy,Cid,Max", order(Rested.Rows(env.now, true, "full", true)))
		end)

		it("keeps the old order without a saved sort", function()
			chars()
			assert.equal("Cid,amy,Bob", order(Rested.Rows(env.now)))
		end)

		it("a click sorts by the column in its natural direction, a second click reverses, saved per account", function()
			chars()
			Rested.ClickSort("level")
			local s = env.BonanzaRested.settings
			assert.equal("level", s.sort)
			assert.is_true(s.sortDesc)
			assert.equal("Bob,Cid,amy", order(Rested.Rows(env.now)))
			Rested.ClickSort("level")
			assert.is_false(s.sortDesc)
			assert.equal("amy,Cid,Bob", order(Rested.Rows(env.now)))
			Rested.ClickSort("name")
			assert.equal("name", s.sort)
			assert.is_false(s.sortDesc)
			Rested.ClickSort("full")
			assert.is_false(s.sortDesc)
			Rested.ClickSort("bogus")
			assert.equal("full", s.sort)
		end)
	end)

	it("sorts the Rested column by the percent of a level the bar shows", function()
		local chars = Rested.db().chars
		-- more XP rested does not mean more percent: a high level needs much more XP
		local function add(n, xpMax, rested, maxed)
			chars[n .. "-R"] = { name = n, level = 10, xp = 0, xpMax = xpMax, rested = rested, maxed = maxed, time = env.now }
		end
		add("a", 100000, 61000)
		add("b", 1000, 680)
		add("c", 50000, 21500)
		add("d", 200000, 40000)
		add("e", 1000, 20)
		add("m", 0, 0, true)
		local function pcts(desc)
			local out = {}
			for _, r in ipairs(Rested.Rows(env.now, true, "rested", desc)) do
				local b = Rested.Bars(r.rec, r.rested, r.cap)
				out[#out + 1] = b and tostring(b.restedPct) or "max"
			end
			return table.concat(out, ",")
		end
		assert.equal("68,61,43,20,2,max", pcts(true))
		assert.equal("2,20,43,61,68,max", pcts(false))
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

		it("finds the percentage in a description of any language", function()
			for text, pct in pairs({ ["Rested XP accumulates 8% faster, cap 8%."] = 8,
				["Erholung 12 % schneller."] = 12, ["\228\188\145 16\239\188\133"] = 16,
				["Une vitesse accrue de 20\194\160%."] = 20 }) do
				assert.equal(pct, Rested.DescriptionBonus(text), text)
			end
			assert.is_nil(Rested.DescriptionBonus("150% of a level"))
			assert.is_nil(Rested.DescriptionBonus("no number"))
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
	describe("the bars of a row", function()
		it("fills XP by the level and rested by its cap, texts in percent of a level", function()
			local b = Rested.Bars({ level = 20, xp = 4200, xpMax = 10000 }, 8700, 15000)
			assert.equal(0.42, b.xp)
			assert.equal(0.58, b.rested)
			assert.equal("XP 42%", b.xpText)
			assert.equal("Rested 87%", b.restedText)
			assert.equal("42%", b.xpShort)
			assert.equal("87%", b.restedShort)
		end)

		it("shows a full cap as a full bar and 150%, never rounds up to a full level", function()
			local b = Rested.Bars({ xp = 9999, xpMax = 10000 }, 15000, 15000)
			assert.equal(1, b.rested)
			assert.equal("Rested 150%", b.restedText)
			assert.equal("XP 99%", b.xpText)
		end)

		it("uses the raised cap of Well Rested and clamps odd values", function()
			local b = Rested.Bars({ xp = -5, xpMax = 10000 }, 18000, 18000)
			assert.equal(0, b.xp)
			assert.equal("XP 0%", b.xpText)
			assert.equal(1, b.rested)
			assert.equal("Rested 180%", b.restedText)
			assert.equal(0, Rested.Bars({ xp = 100, xpMax = 1000 }, 0, 1500).rested)
		end)

		it("has none at max level or without XP data", function()
			assert.is_nil(Rested.Bars({ maxed = true, xp = 0, xpMax = 0 }, 0, 0))
			assert.is_nil(Rested.Bars({ xpMax = 0 }, 0, 0))
			assert.is_nil(Rested.Bars(nil, 0, 0))
		end)

		it("agrees with the estimate for a recorded character", function()
			local rec = { xp = 2500, xpMax = 10000, rested = 0, resting = true, time = env.now - 8 * H }
			local rested, cap = Rested.Estimate(rec, env.now, 0)
			local b = Rested.Bars(rec, rested, cap)
			assert.equal("XP 25%", b.xpText)
			assert.equal("Rested 5%", b.restedText)
			assert.is_true(math.abs(b.rested - 500 / 15000) < 1e-9)
		end)
	end)
end)
