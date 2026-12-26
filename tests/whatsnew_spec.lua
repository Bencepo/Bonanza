-- WhatsNew.lua (BencepoUI minor 33) is generated from CHANGELOG.md by
-- tools/whatsnew.py; this fails when CHANGELOG.md changed and the file was not generated again.

local function adler(s)
	local a, b = 1, 0
	for i = 1, #s do
		a = (a + s:byte(i)) % 65521
		b = (b + a) % 65521
	end
	return ("%08x"):format(b * 65536 + a)
end

-- under the first "## " heading, down to the end of the first "X.Y.0" section (else the top one)
local function shownSections(s)
	s = "\n" .. s:gsub("\r\n", "\n")
	local _, e = s:find("\n## [^\n]*\n")
	if not e then return "" end
	local zero = s:find("\n## %d+%.%d+%.0%s-\n")
	local from = zero and s:find("\n", zero + 1, true) or e
	local n = s:find("\n## ", from, true)
	return s:sub(e + 1, n or #s)
end

describe("WhatsNew.lua", function()
	it("matches the shown sections of CHANGELOG.md (run python3 tools/whatsnew.py)", function()
		local f = assert(io.open("CHANGELOG.md", "rb"))
		local log = f:read("*a")
		f:close()
		local ns = {}
		local chunk = assert((loadfile or load)("WhatsNew.lua"))
		chunk("addon", ns)
		assert.is_table(ns.WhatsNew)
		assert.are.equal(adler(shownSections(log)), ns.WhatsNewSum)
	end)
end)
