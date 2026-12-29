-- The gathering view built with the real BencepoUI on stand-in frames (tests/helpers/ui.lua).
local wow = require("tests.helpers.wow")
local ui = require("tests.helpers.ui")

local FILES = { "Libs/LibStub/LibStub.lua", "Libs/BencepoUI/BencepoUI.lua", "SpotsData.lua", "Farm.lua",
	"Share.lua", "Gather.lua", "GatherDB.lua", "FarmUI.lua", "GatherUI.lua" }

for _, locale in ipairs({ "enUS", "deDE" }) do
	describe("Bonanza gathering view (" .. locale .. ")", function()
		local ns, env, Gather, view

		before_each(function()
			local files = {}
			if locale == "deDE" then files[1] = "Locales.deDE.lua" end
			for _, f in ipairs(FILES) do files[#files + 1] = f end
			ns, env = wow.Load("Bonanza", files, function(e)
				ui.install(e)
				e.GetLocale = function() return locale end
				e.C_Map = {
					GetBestMapForUnit = function() return 1411 end,
					GetMapInfo = function(id) return { name = id == 1411 and "Durotar" or ("Map " .. id) } end,
					GetPlayerMapPosition = function() return { GetXY = function() return 0.4, 0.5 end } end,
				}
				e.GetProfessions = function() return 1, 2 end
				e.GetProfessionInfo = function(i)
					if i == 1 then return "H", nil, 80, 150, 1, 0, 182 end
					return "M", nil, 60, 150, 1, 0, 186
				end
			end)
			ns.charKey = function() return "Tester-Realm" end
			Gather = ns.Gather
			ns.FarmUI.ToggleSpots()
			ns.Farm.db().settings.spotsView = "gather"
			ns.FarmUI.Refresh()
			view = ns.FarmUI.gatherView
		end)

		local function node(x, y, id, name, kind)
			return Gather.AddNode(1411, { k = kind or Gather.HERB, x = x, y = y, id = id, name = name }, env.now)
		end

		it("shows one line while it knows nothing", function()
			local text = view.test.empty.text
			assert.truthy(text:find("QuestieDB", 1, true))
			assert.truthy(text:find(locale == "deDE" and "Sammeln" or "gather", 1, true))
		end)

		it("lists zones with a dash until gold per hour is measured, learned professions only", function()
			node(10, 10, 1618, "Peacebloom")
			node(50, 60, 1617, "Silverleaf")
			node(70, 60, 176589, "Black Lotus") -- skill 300: not for 80
			ns.FarmUI.Refresh()
			local row = view.test.body.rows[1]
			assert.equal("Durotar", row.name.text)
			assert.equal(2, tonumber(row.nodes.text))
			assert.truthy(row.gold.text:find("-", 1, true))
			assert.truthy(row.sub.text:find("Peacebloom", 1, true))
			assert.equal("80", view.test.kinds.buttons[1].text.text)
			assert.is_false(view.test.kinds.buttons[3].shown)
			view.test.zoneTip(env.GameTooltip, row.zone)
			assert.truthy(#env.GameTooltip.lines >= 5)
		end)

		it("shows a zone as a route that moves on with gathers and skips", function()
			node(10, 10, 1618, "Peacebloom")
			node(40, 50, 1618, "Peacebloom")
			node(70, 20, 1617, "Silverleaf")
			view:Open(1411)
			assert.is_true(view:InRoute())
			local route = view:Route()
			assert.equal(3, #route.list)
			assert.equal(1, route.next)
			assert.equal(40, route.list[1].x) -- the nearest to the player
			assert.equal("1", view.test.dots[1].num.text)
			view.test.nodeTip(env.GameTooltip, 1, route.list[1])
			assert.truthy(env.GameTooltip.lines[1]:find("Peacebloom", 1, true))
			Gather.onGather(1411, node(route.list[1].x, route.list[1].y, 1618, "Peacebloom"))
			ns.FarmUI.Refresh()
			assert.equal(2, view:Route().next)
			view.test.skip:Fire("OnClick")
			assert.equal(3, view:Route().next)
			view.test.skip:Fire("OnClick") -- all done: a new round
			assert.equal(1, view:Route().next)
			view.test.pin:Fire("OnClick")
			view.test.back:Fire("OnClick")
			assert.is_false(view:InRoute())
			ns.Farm.db().settings.spotsView = nil
			ns.FarmUI.Refresh()
		end)

		it("counts other players' nodes in the tooltip", function()
			ns.Farm.db().settings.share = true
			Gather.Receive("1G " .. Gather.Encode(1411, { k = 1, x = 5, y = 5, id = 1618 }), "tok")
			ns.FarmUI.Refresh()
			view.test.zoneTip(env.GameTooltip, view.test.body.rows[1].zone)
			local all = table.concat(env.GameTooltip.lines, "\n")
			assert.truthy(all:find(locale == "deDE" and "Von anderen Spielern" or "From other players", 1, true))
		end)

		it("turns the small card to the gathered nodes after a gather", function()
			ns.Farm.db().settings.cardShape = "simple"
			ns.FarmUI.useShape("simple")
			ns.FarmUI.Toggle()
			ns.Farm.db().sessions["Tester-Realm"] = { running = true, active = 0, copper = 0, xp = 0, kills = 0, items = {},
				mobs = {}, spots = {}, gather = { k = { [1] = { n = 14, t = 2460, items = { [2447] = 19 } } } } }
			Gather.lastAt, Gather.lastKind = env.now, 1
			ns.FarmUI.Refresh()
			local card = env.BonanzaCard
			assert.is_truthy(Gather.CardState())
			card:Fire("OnEnter")
			assert.equal(locale == "deDE" and "Sammeln" or "Gathering", env.GameTooltip.lines[1])
			Gather.lastAt = env.now - 301
			assert.is_nil(Gather.CardState())
			ns.FarmUI.Refresh()
		end)
	end)
end
