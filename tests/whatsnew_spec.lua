-- WhatsNew.lua (BencepoUI minor 33) is generated from the top section of CHANGELOG.md by
-- tools/whatsnew.py; this fails when CHANGELOG.md changed and the file was not generated again.

local function adler(s)
	local a, b = 1, 0
	for i = 1, #s do
		a = (a + s:byte(i)) % 65521
		b = (b + a) % 65521
	end
	return ("%08x"):format(b * 65536 + a)
end

local function topSection(s)
	local p
	if s:sub(1, 3) == "## " then p = 1 else
		p = s:find("\n## ", 1, true)
		if not p then return "" end
		p = p + 1
	end
	local e = s:find("\n", p, true)
	if not e then return "" end
	local n = s:find("\n## ", e, true)
	return n and s:sub(e + 1, n) or s:sub(e + 1)
end

describe("WhatsNew.lua", function()
	it("matches the top section of CHANGELOG.md (run python3 tools/whatsnew.py)", function()
		local f = assert(io.open("CHANGELOG.md", "rb"))
		local log = f:read("*a")
		f:close()
		local ns = {}
		local chunk = assert((loadfile or load)("WhatsNew.lua"))
		chunk("addon", ns)
		assert.is_table(ns.WhatsNew)
		assert.are.equal(adler(topSection(log)), ns.WhatsNewSum)
	end)
end)
