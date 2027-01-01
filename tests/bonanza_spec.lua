local wow = require("tests.helpers.wow")

describe("Bonanza", function()
	local ns, env, T

	before_each(function()
		ns, env = wow.Load("Bonanza", { "SpotsData.lua", "Farm.lua", "Share.lua", "FarmUI.lua", "Bonanza.lua" }, function(e)
			e.BonanzaDB = {}
		end)
		T = ns.test
	end)

	local function char() return env.BonanzaDB["Tester-Realm"] end

	describe("the former export", function()
		it("is gone: /trail and /bz export open the settings, /trail help the /bz help", function()
			local said = {}
			env.print = function(x) said[#said + 1] = tostring(x) end
			for _, word in ipairs({ "", "chat", "old 1" }) do
				assert.has_no.errors(function() env.SlashCmdList.BONANZA(word) end)
			end
			assert.has_no.errors(function() env.SlashCmdList.BONANZAFARM("export") end)
			said = {}
			env.SlashCmdList.BONANZA("help")
			assert.truthy(said[1]:find("/bz dungeons", 1, true))
			assert.is_nil(said[1]:find("export", 1, true))
		end)
		it("leaves what older versions saved alone and scans none of it", function()
			local s = T.store()
			s.bank, s.recipes, s.reputation = { kinds = 3 }, { Cooking = {} }, { { name = "Orgrimmar" } }
			T.snapshot()
			assert.same({ kinds = 3 }, s.bank)
			assert.same({ Cooking = {} }, s.recipes)
			assert.equal(1, #s.reputation)
			for _, key in ipairs({ "items", "bags", "questLog", "talents", "spells", "sheet", "libraryBooks" }) do
				assert.is_nil(s[key], key)
			end
		end)
		it("joins a record saved under the realm \"?\"", function()
			env.BonanzaDB = { ["Tester-Realm"] = { ts = 200, online = 60 }, ["Tester-?"] = { ts = 100, online = 500 } }
			T.mergeEmptyRealm()
			assert.equal(560, char().online)
			assert.is_nil(env.BonanzaDB["Tester-?"])
		end)
	end)

	describe("old LevelTrail data", function()
		it("joins a record Bonanza started before the old data was loaded", function()
			env.BonanzaDB = { ["Tester-Realm"] = { ts = 200, level = 12, online = 60, deathCount = 1 } }
			env.LevelTrailDB = { ["Tester-Realm"] = { ts = 100, level = 11, online = 500, deathCount = 2,
				splits = { { level = 11, online = 400 } } }, ["Alt-Realm"] = { ts = 50 } }
			T.moveFromLevelTrail()
			assert.equal(12, char().level)
			assert.equal(560, char().online)
			assert.equal(3, char().deathCount)
			assert.equal(11, char().splits[1].level)
			assert.equal(50, env.BonanzaDB["Alt-Realm"].ts)
		end)
	end)

	describe("tracker lines", function()
		it("keeps every line once, in the chosen order, lines added later at the end", function()
			local t = T.hudSettings()
			t.order = { "pace", "level", "pace", "gone" }
			local order = T.lineOrder()
			assert.equal("pace", order[1])
			assert.equal("level", order[2])
			assert.equal(14, #order)
		end)
		it("moves a line and stops at the ends", function()
			T.hudSettings().order = {}
			T.moveLine("gold", -1)
			assert.equal("gold", T.lineOrder()[1])
			T.moveLine("gold", -1)
			assert.equal("gold", T.lineOrder()[1])
			local last = T.lineOrder()[14]
			T.moveLine(last, 1)
			assert.equal(last, T.lineOrder()[14])
		end)
		it("keeps the text size within its limits", function()
			local t = T.hudSettings()
			assert.equal(10, T.lineSize("level"))
			t.sizes.level = 50
			assert.equal(20, T.lineSize("level"))
			t.sizes.level = 2
			assert.equal(8, T.lineSize("level"))
		end)
	end)

	describe("chat lines", function()
		it("reads the XP of a kill", function()
			local p = T.toPattern(env.COMBATLOG_XPGAIN_FIRSTPERSON)
			assert.equal(85, T.numberIn("Kobold Miner dies, you gain 85 experience.", p))
			assert.is_nil(T.numberIn("Something else", p))
		end)
		it("handles numbered placeholders", function()
			local p = T.toPattern("%1$s dies, you gain %2$d experience.")
			assert.equal(40, T.numberIn("Wolf dies, you gain 40 experience.", p))
		end)
		it("handles a literal percent sign", function()
			local p = T.toPattern("%d%% rested bonus for %s")
			assert.equal(50, T.numberIn("50% rested bonus for you", p))
		end)
		it("skips secret chat values", function()
			local p = T.toPattern(env.COMBATLOG_XPGAIN_FIRSTPERSON)
			local msg = "Kobold Miner dies, you gain 85 experience."
			env.issecretvalue = function(v) return v == msg end
			assert.is_nil(T.numberIn(msg, p))
			assert.equal(0, T.lootValue(msg))
			env.issecretvalue = nil
		end)
		it("values looted items at their vendor price", function()
			env.items[2589] = { name = "Linen Cloth", sell = 13 }
			local link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r"
			assert.equal(65, T.lootValue("You receive loot: " .. link .. "x5."))
			assert.equal(13, T.lootValue("You receive loot: " .. link .. "."))
		end)
		it("ignores lines that are not loot", function()
			assert.equal(0, T.lootValue("Tester has gone offline."))
			assert.equal(0, T.lootValue(nil))
		end)
		it("queues uncached items and values them when the data arrives", function()
			local link = "|cffffffff|Hitem:4306::::::::|h[Silk Cloth]|h|r"
			local v, id, n = T.lootValue("You receive loot: " .. link .. "x3.")
			assert.equal(0, v)
			assert.equal(4306, id)
			assert.equal(3, n)
			T.trackXP() -- starts XP tracking, so a session can exist
			T.lootQueue(id, n)
			env.items[4306] = { name = "Silk Cloth", sell = 38 }
			T.lootReceived(4306, true)
			assert.equal(114, char().session.loot)
		end)
	end)

	describe("XP and sessions", function()
		it("counts the first XP gain of a fresh install and of a new session", function()
			env.xp = 1000
			T.trackXP() -- baseline at login
			env.xp = 1200
			T.trackXP()
			assert.equal(200, char().session.xpGained)
			assert.equal(200, char().xpSources.total)
			-- a long break: the next gain opens a new session and is counted there
			env.now = env.now + 3600
			env.xp = 1500
			T.trackXP()
			assert.equal(300, char().session.xpGained)
			assert.equal(500, char().xpSources.total)
			assert.equal(1, #char().sessions) -- the old one was saved
			assert.equal(200, char().sessions[1].xpGained)
		end)

		it("adds the full XP of levels skipped by one big gain", function()
			env.level, env.xp, env.xpMax = 10, 7000, 7600
			T.trackXP()
			env.level, env.xp, env.xpMax = 12, 100, 10100
			T.trackXP()
			-- 600 to finish level 10, all of level 11 (8800), 100 into level 12
			assert.equal(600 + 8800 + 100, char().xpSources.total)
			assert.equal(8800, char().xpSources.byLevel["11"].total)
		end)

		it("waits when the XP event comes before the level change", function()
			env.level, env.xp, env.xpMax = 10, 7500, 7600
			T.trackXP()
			env.xp = 50 -- new XP, level not updated yet
			T.trackXP()
			assert.is_nil(char().xpSources)
			env.level, env.xpMax = 11, 8800
			T.trackXP()
			assert.equal(100 + 50, char().xpSources.total)
		end)

		it("keeps sessions at the level cap", function()
			env.level, env.xp, env.xpMax = 60, 0, 0
			assert.is_table(T.sessionGet())
		end)

		it("counts kills for the dungeon run without a session", function()
			local char_ = T.store()
			char_.dungeonRun = { name = "Wailing Caverns", start = env.now }
			env.xpMax = 0 -- values not loaded: no session
			T.bump("kills")
			assert.equal(1, char_.dungeonRun.kills)
			assert.is_nil(char_.session)
		end)

		it("puts counters after a break into a new session", function()
			T.trackXP()
			T.bump("kills")
			env.now = env.now + 2000
			T.bump("kills")
			assert.equal(1, char().session.kills)
			assert.equal(1, char().sessions[1].kills)
		end)
	end)

	describe("deaths", function()
		it("counts every death per level", function()
			for _ = 1, 3 do T.onDeath() end
			assert.equal(3, char().deathsByLevel["10"])
			assert.equal(3, char().deathCount)
		end)
		it("rebuilds the count per level from a complete death list", function()
			local s = T.store()
			s.deaths = { { level = 5 }, { level = 5 }, { level = 7 } }
			s.deathCount = 3
			T.migrate()
			assert.equal(2, s.deathsByLevel["5"])
			assert.equal(1, s.deathsByLevel["7"])
		end)
	end)

	describe("try", function()
		it("returns more than 8 values including nil gaps", function()
			local function eleven()
				return "Orgrimmar", nil, 6, 9000, 21000, 14200, false, false, true, false, true
			end
			local a, b, c, d, e, f, g, h, i, j, k = T.try(eleven)
			assert.equal("Orgrimmar", a)
			assert.is_nil(b)
			assert.equal(6, c)
			assert.equal(9000, d)
			assert.equal(21000, e)
			assert.equal(14200, f)
			assert.is_false(g)
			assert.is_false(h)
			assert.is_true(i)
			assert.is_false(j)
			assert.is_true(k)
		end)
		it("returns nil on non-function or error", function()
			assert.is_nil(T.try(nil))
			assert.is_nil(T.try(function() error("boom") end))
		end)
	end)

	describe("mergeRecord", function()
		it("caps deaths at 100, sessions at 30 with monthly archiving, and dungeons at 50", function()
			local dst = { deaths = {}, sessions = {}, dungeons = {} }
			local src = { deaths = {}, sessions = {}, dungeons = {} }
			for i = 1, 70 do
				src.deaths[i] = { level = 10, ts = i }
				dst.deaths[i] = { level = 20, ts = 100 + i }
			end
			for i = 1, 20 do
				src.sessions[i] = { date = "2026-10-01 10:00", minutes = 10, xpGained = 100, copperDelta = 50 }
				dst.sessions[i] = { date = "2026-11-01 10:00", minutes = 20, xpGained = 200, copperDelta = 100 }
			end
			for i = 1, 30 do
				src.dungeons[i] = { name = "RFC" }
				dst.dungeons[i] = { name = "WC" }
			end
			T.mergeRecord(dst, src)
			assert.equal(100, #dst.deaths)
			assert.equal(140, dst.deathCount)
			assert.equal(30, #dst.sessions)
			assert.equal(10, dst.sessionMonths["2026-10"].sessions)
			assert.equal(1000, dst.sessionMonths["2026-10"].xp)
			assert.equal(50, #dst.dungeons)
		end)
	end)

	describe("goldDay", function()
		it("prunes older days above 120 when a new day is added", function()
			local s = { goldDays = {} }
			for i = 1, 120 do
				s.goldDays[string.format("2020-01-%03d", i)] = i
			end
			env.money = 999
			T.goldDay(s)
			local n = 0
			for _ in pairs(s.goldDays) do n = n + 1 end
			assert.equal(120, n)
			assert.is_nil(s.goldDays["2020-01-001"])
		end)
	end)

	describe("snapshot", function()
		it("skips sessionSave and clockTick on fromLogout", function()
			local s = T.snapshot()
			assert.is_table(s)
			assert.is_nil(s.api)
			s.online = 500
			env.now = env.now + 120
			T.snapshot(true)
			assert.equal(500, s.online)
		end)
	end)

	describe("pace", function()
		it("XP per hour comes from the finished levels", function()
			local need = T.xpForLevel(9)
			local p = T.pace({ splits = { { level = 10, dur = 3600 } } })
			assert.equal(need, p.xpPerHour)
			assert.equal(7600, p.xpToNext)
			assert.equal(math.floor(7600 / need * 3600 + 0.5), p.secToNext)
			assert.equal("levels", p.rateFrom)
		end)
		it("no rate without data", function()
			local p = T.pace({ splits = {} })
			assert.is_nil(p.xpPerHour)
			assert.is_nil(p.secToNext)
		end)
		it("stops at the level cap", function()
			env.level = 60
			assert.is_true(T.pace({}).atCap)
		end)
		it("gives no time to the cap when the XP table does not reach it", function()
			env.GetMaxPlayerLevel = function() return 70 end
			local p = T.pace({ splits = { { level = 10, dur = 3600 } } })
			assert.is_nil(p.xpToCap)
			assert.is_nil(p.secToCap)
			assert.is_number(p.secToNext)
		end)
	end)

	describe("session recap", function()
		local printed
		before_each(function()
			printed = {}
			env.print = function(msg) printed[#printed + 1] = msg end
			env.C_Timer.After = function(_, fn) fn() end
		end)

		-- a session of 2 hours: level 10 -> 11, 9,000 XP, 1g 50s more, 2 deaths, 40 kills
		local function play()
			env.money, env.xp = 10000, 1000
			T.trackXP()
			T.sessionGet() -- the login snapshot starts the session
			for _ = 1, 12 do -- online for 2 hours: the minute clock keeps the session going
				env.now = env.now + 600
				T.bump("loot", 0)
			end
			env.level, env.xp, env.money = 11, 2400, 25000
			T.trackXP()
			T.bump("kills", 40)
			T.bump("deaths", 2)
		end

		it("prints the running session when the logout countdown starts", function()
			play()
			T.store().dungeons = { { name = "Ragefire Chasm", date = char().session.date } }
			T.recap.logout()
			assert.equal(1, #printed)
			assert.equal("|cff7fbf3fBonanza|r session: 2 h 0 min, level 10 -> 11, 9,000 XP (4,500 XP/h), gold +1g 50s 0c, 2 deaths, 40 kills. Dungeons: Ragefire Chasm.", printed[1])
			-- camping and quitting right after each other print once
			T.recap.logout()
			assert.equal(1, #printed)
		end)

		it("leaves out dungeons of earlier sessions", function()
			play()
			T.store().dungeons = { { name = "Ragefire Chasm", date = "2000-01-01 10:00" } }
			T.recap.logout()
			assert.is_nil(printed[1]:find("Dungeons", 1, true))
		end)

		it("shows an ended session once at the next login when logout was instant", function()
			play()
			env.now = env.now + 3600 -- logged out without a countdown, back an hour later
			T.recap.login()
			assert.equal(1, #printed)
			assert.truthy(printed[1]:find("Last session (", 1, true))
			assert.truthy(printed[1]:find("level 10 -> 11, 9,000 XP", 1, true))
			T.recap.login() -- a /reload: not again
			assert.equal(1, #printed)
		end)

		it("does not repeat at login what was shown at logout", function()
			play()
			T.recap.logout()
			env.now = env.now + 3600
			T.recap.login()
			assert.equal(1, #printed)
		end)

		it("shows the session at login when play went on after a cancelled logout", function()
			play()
			T.recap.logout()
			env.now = env.now + 600
			T.bump("kills") -- still playing: the session goes on
			env.now = env.now + 3600
			T.recap.login()
			assert.equal(2, #printed)
			assert.truthy(printed[2]:find("41 kills", 1, true))
		end)

		it("says nothing for a running session at login (a /reload)", function()
			play()
			env.now = env.now + 60
			T.recap.login()
			assert.equal(0, #printed)
		end)

		it("is silent when switched off", function()
			env.BonanzaSettings = { recap = false }
			play()
			T.recap.logout()
			env.now = env.now + 3600
			T.recap.login()
			assert.equal(0, #printed)
			env.BonanzaSettings = {}
			assert.is_true(T.recap.on())
		end)

		it("skips a session without play", function()
			T.trackXP()
			T.recap.logout()
			assert.equal(0, #printed)
		end)

		it("formats gold losses and copper", function()
			assert.equal("-2s 5c", T.recap.coins(-205))
			assert.equal("+1,234g 0s 0c", T.recap.coins(12340000))
		end)
	end)

	describe("formatting", function()
		it("hours and minutes", function()
			assert.equal("1 h 30 min", T.hm(5400))
			assert.equal("5 min", T.hm(300))
			assert.equal("?", T.hm(nil))
		end)
		it("thousands separators", function()
			assert.equal("1,234,567", T.thousands(1234567))
			assert.equal("123,456", T.thousands(123456))
			assert.equal("12", T.thousands(12))
			assert.equal("-123,456", T.thousands(-123456))
			assert.equal("-12", T.thousands(-12))
		end)
	end)
end)
