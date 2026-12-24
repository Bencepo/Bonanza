-- luacheck configuration for Bonanza (WoW Forever, Lua 5.1)
std = "lua51"
max_line_length = false
codes = true

-- Reading WoW API globals (113) is not reported: there are too many to list.
-- Writing globals is, so a typo cannot create a new global without notice.
ignore = { "113", "212/self" }

globals = {
	"BonanzaDB",
	"BonanzaSettings",
	"SLASH_BONANZA1",
	"SLASH_BONANZA2",
	"SLASH_BONANZAFARM1",
	"SLASH_BONANZAFARM2",
	"BonanzaFarm",
	"BonanzaRested",
	"SlashCmdList",
	"Bonanza_OnCompartmentClick",
}

-- read only: VendorFloor's public scan API (optional)
read_globals = { "VendorFloorAPI" }

exclude_files = { ".release/**", "Libs/**" }
