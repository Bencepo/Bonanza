-- BencepoUI-1.0
-- Copyright (c) 2026 Bencepo. All rights reserved.
--
-- Small shared toolkit for the settings windows of Bencepo's addons: a window of its
-- own that can be dragged anywhere and stays open while you play, so every change is
-- seen live. Flat look, one accent colour per addon. Every control reads and writes
-- through get/set functions, so it works with any saved table.
--
--   local win = LibStub("BencepoUI-1.0"):CreateWindow({ name = "MyAddonOptions", title = "MyAddon",
--       width = 500, height = 400, accent = { 0.3, 0.7, 1, 1 }, db = db, posKey = "optPos" })
--   win:Check(16, -60, "Label", "Tooltip", function() return db.x end, function(v) db.x = v end)
--   win:Toggle()
--
-- Minor 7 also brings styles and sound picks shared by all Bencepo addons:
--   UI:ApplyStyle(theme, db.style)  -- at login, before building frames: "logo" keeps the addon's own
--                                    -- colours (theme), "slate"/"graphite" swap the greys, the accent stays
--   sec:Dropdown(16, -6, "Style", 200, UI:StyleChoices(), get, function(v) set(v); UI:AskReload() end)
--   sec:Dropdown(..., function() return UI:SoundChoices(extra) end, get, set)  -- game, SharedMedia, extra
--   UI:PlaySound(pick, fallbackSoundKitName, channel)
--
-- Since minor 7, settings can be grouped in collapsible sections, so a long window starts short:
--   local sec = win:Section("alerts", "Alerts", 60, true) -- key, title, content height, open by default
--   sec:Check(16, -6, ...)                                 -- same controls, placed inside the section
--   local tip = win:Banner(50)                              -- always visible box above the sections
-- Sections stack below the title in the order made; a click on a heading opens or closes it and
-- the window follows in height. Open/closed is kept in opts.db[opts.sectionKey or "uiSections"].

-- Minor 14: UI:SkinCloseButton (a game close button in the round look, its click stays the
-- game's own: closing panels from addon code taints them), tab skins kept outside the game's frames.
-- Minor 13: UI:SkinAHTabs / UI:UnskinAHTabs (the auction house tabs in the logo look).
-- Minor 12: compact header centred, buttons with an icon (5th argument), UI:Coins (money with
-- coin icons), more icons (pause, stop, grid, skull, levelup, scan, infinity).
-- Minor 11: UI:RoundButton and UI:ArtTex for the addons' own windows.
-- Minor 10: section titles centred, dropdowns stay inside the window (chevron in crest windows).
-- Minor 9: no text is cut off (buttons, tiles and dropdowns grow or wrap to fit their text),
-- compact header for small windows (opts.compact with opts.addon) and helpers that give the
-- addons' own frames in the game the same look: UI:Theme, UI:Skin, UI:SkinIcon, UI:TitleFont,
-- UI:Art, UI:Gloss; UI:StyleChoices(true) adds "Blizzard (game look)" for addons with own frames.

-- Minor 19: a window look per addon: background opacity (live), background and accent colour.
--   UI:ApplyStyle(theme, db.style, UI:Look(db))  -- or UI:Theme(accent, db.style, UI:Look(db))
--   sec:WindowLook(UI:Look(db))                   -- adds the controls below a section's content
--   UI:Paint(frameOrTexture, colour, alpha)        -- an addon's own panel that follows the opacity

local UI = LibStub:NewLibrary("BencepoUI-1.0", 19)
if not UI then return end

local WHITE = "Interface\\Buttons\\WHITE8x8"
local BACKDROP = { bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 }
local SITE_URL = "https://bencepo.github.io"
local KOFI_URL = "https://ko-fi.com/bencepo"
-- Cinzel (art/Cinzel-Bold.ttf) has Latin letters only: other clients keep the game's font
local NONLATIN = { ruRU = true, koKR = true, zhCN = true, zhTW = true }

-- Minor 8: windows with opts.addon get the crest header (logo, name, round buttons) and the
-- art shipped in Libs/BencepoUI/art of that addon: icons (white, tinted), shapes, the font.
local function artOf(f)
	local win = f.win or f
	return win.art
end

-- Cinzel for a title or caption where the client can show it, else a game font.
local function titleFont(fs, art, size, fallback)
	if art and not NONLATIN[GetLocale()] and fs:SetFont(art .. "Cinzel-Bold.ttf", size, "") then return end
	fs:SetFontObject(fallback or "GameFontNormalLarge")
end

-- A texture from the art folder, tinted.
local function artTex(parent, art, name, layer, size, rgba)
	local t = parent:CreateTexture(nil, layer or "ARTWORK")
	t:SetTexture(art .. name)
	if size then t:SetSize(size, size) end
	if rgba then t:SetVertexColor(rgba[1], rgba[2], rgba[3], rgba[4] or 1) end
	return t
end

-- Gradient helper: modern clients take colour objects, older ones alpha values.
local function fade(t, rgb, a1, a2)
	if t.SetGradient and CreateColor then
		local ok = pcall(t.SetGradient, t, "HORIZONTAL", CreateColor(rgb[1], rgb[2], rgb[3], a1), CreateColor(rgb[1], rgb[2], rgb[3], a2))
		if ok then return end
	end
	if t.SetGradientAlpha then t:SetGradientAlpha("HORIZONTAL", rgb[1], rgb[2], rgb[3], a1, rgb[1], rgb[2], rgb[3], a2) end
end

local BASE = {
	bg = { 0.059, 0.075, 0.094, 0.97 },
	panel = { 0.110, 0.137, 0.173, 1 },
	line = { 0.157, 0.192, 0.235, 1 },
	well = { 0.043, 0.055, 0.071, 1 },
	text = { 0.902, 0.914, 0.933, 1 },
	muted = { 0.553, 0.592, 0.647, 1 },
	accent = { 0.878, 0.659, 0.227, 1 },
}

-- Every background painted from a theme colour is remembered (weakly), so a change of the window
-- look (opacity, background colour) repaints it at once. c.op is the look's opacity factor.
local painted = setmetatable({}, { __mode = "k" })
-- Settings windows (opts.solid) and everything in them keep full opacity.
local function solidOf(f)
	local o = f
	for _ = 1, 12 do
		if not o then return false end
		if o.bencepoSolid then return true end
		o = o.GetParent and o:GetParent()
	end
	return false
end
local function alphaOf(c, a, solid) return (a or c[4] or 1) * (solid and 1 or (c.op or 1)) end
-- Without a background the texts get an outline, so they stay readable on any part of the game
-- world; the old font flags come back when the background is switched on again.
local fontFlags = setmetatable({}, { __mode = "k" }) -- font string -> its own flags
local outlined = setmetatable({}, { __mode = "k" })  -- frame -> outline on
local function outlineTree(f, on, depth)
	for _, r in ipairs({ f:GetRegions() }) do
		if r.GetObjectType and r:GetObjectType() == "FontString" then
			local font, size, flags = r:GetFont()
			if font then
				if on then
					if fontFlags[r] == nil then fontFlags[r] = flags or "" end
					if not (flags or ""):find("OUTLINE") then r:SetFont(font, size, "OUTLINE") end
				elseif fontFlags[r] ~= nil then
					r:SetFont(font, size, fontFlags[r])
					fontFlags[r] = nil
				end
			end
		end
	end
	if (depth or 0) < 8 then
		for _, ch in ipairs({ f:GetChildren() }) do outlineTree(ch, on, (depth or 0) + 1) end
	end
end
local function setOutline(f, on)
	if (outlined[f] or false) == on then return end
	outlined[f] = on
	outlineTree(f, on)
	-- parts made later (lists, rows) get it when the frame shows again
	if on and f.HookScript and not f.bencepoOutlineHook then
		f.bencepoOutlineHook = true
		f:HookScript("OnShow", function(self) if outlined[self] then outlineTree(self, true) end end)
	end
end

-- c.base: the style's own colour before the window look changed it; settings windows keep it.
local function setBg(f, c, a, solid, border)
	local b = solid and c.base or c
	local alpha = alphaOf(c, a, solid)
	if f.SetBackdropColor then
		f:SetBackdropColor(b[1], b[2], b[3], alpha)
		if border then
			-- background switched off: the frame line goes too
			local off = not solid and c.op == 0
			f:SetBackdropBorderColor(border[1], border[2], border[3], off and 0 or (border[4] or 1))
			setOutline(f, off)
		end
	elseif f.SetColorTexture then
		f:SetColorTexture(b[1], b[2], b[3], alpha)
	end
end
local function remember(f, c, a, solid, border)
	local p = painted[f]
	if p then p[1], p[2], p[3], p[4] = c, a, solid, border else painted[f] = { c, a, solid, border } end
end

local function paintFlat(f, bg, border)
	local solid = solidOf(f)
	setBg(f, bg, nil, solid, border)
	remember(f, bg, nil, solid, border)
end

local function flat(f, bg, border)
	f:SetBackdrop(BACKDROP)
	paintFlat(f, bg, border)
end

local function tooltip(frame, title, text)
	if not title then return end
	frame:HookScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title, 1, 1, 1)
		if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
		GameTooltip:Show()
	end)
	frame:HookScript("OnLeave", function() GameTooltip:Hide() end)
end

local Window = {}

-- opts: name (global frame name, for Escape), title, subtitle, width, height, accent,
-- theme (colours as BASE), db and posKey (where the window's position is kept).
-- Popup with a link selected for Ctrl+C (addons cannot open a browser). One for all windows.
local linkPopup
function UI:ShowLink(T, title, url, note)
	T = T or BASE
	local f = linkPopup
	if not f then
		f = CreateFrame("Frame", "BencepoUILinkPopup", UIParent, "BackdropTemplate")
		f:SetSize(420, 96)
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:SetToplevel(true)
		f:SetClampedToScreen(true)
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
		f:EnableMouse(true)
		f:SetBackdrop(BACKDROP)
		tinsert(UISpecialFrames, "BencepoUILinkPopup")
		f.top = f:CreateTexture(nil, "ARTWORK")
		f.top:SetPoint("TOPLEFT", 1, -1)
		f.top:SetPoint("TOPRIGHT", -1, -1)
		f.top:SetHeight(2)
		f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		f.title:SetPoint("TOPLEFT", 14, -12)
		local close = CreateFrame("Button", nil, f, "BackdropTemplate")
		close:SetSize(20, 20)
		close:SetPoint("TOPRIGHT", -8, -8)
		close:SetBackdrop(BACKDROP)
		f.close = close
		local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		x:SetPoint("CENTER", 0, 1)
		x:SetText("x")
		close:SetScript("OnClick", function() f:Hide() end)
		f.well = CreateFrame("Frame", nil, f, "BackdropTemplate")
		f.well:SetPoint("TOPLEFT", 14, -36)
		f.well:SetPoint("TOPRIGHT", -14, -36)
		f.well:SetHeight(24)
		f.well:SetBackdrop(BACKDROP)
		local eb = CreateFrame("EditBox", nil, f.well)
		eb:SetPoint("TOPLEFT", 6, 0)
		eb:SetPoint("BOTTOMRIGHT", -6, 0)
		eb:SetFontObject(GameFontHighlight)
		eb:SetAutoFocus(false)
		-- read-only: typing puts the link back
		eb:SetScript("OnTextChanged", function(self, userInput)
			if userInput and self:GetText() ~= f.url then self:SetText(f.url); self:HighlightText() end
		end)
		eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		eb:SetScript("OnMouseUp", function(self) self:HighlightText() end)
		eb:SetScript("OnEscapePressed", function() f:Hide() end)
		f.eb = eb
		f.note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.note:SetPoint("TOPLEFT", f.well, "BOTTOMLEFT", 0, -8)
		f.bencepoSolid = true
		linkPopup = f
	end
	paintFlat(f, T.bg, T.line)
	paintFlat(f.close, T.panel, T.line)
	paintFlat(f.well, T.well, T.line)
	f.top:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
	f.title:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	f.title:SetText(title or "")
	f.note:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	f.note:SetText(note or "Copy with Ctrl+C.")
	f.url = url
	f:Show()
	f.eb:SetText(url)
	f.eb:SetFocus()
	f.eb:HighlightText()
end

function UI:CreateWindow(opts)
	local T = {}
	for k, v in pairs(BASE) do T[k] = (opts.theme and opts.theme[k]) or v end
	if opts.accent then T.accent = opts.accent end

	local win = CreateFrame("Frame", opts.name, UIParent, "BackdropTemplate")
	for k, f in pairs(Window) do win[k] = f end
	win.T, win.refreshers, win.opts, win.sections = T, {}, opts, {}
	-- opts.bugUrl adds a footer below the content with "More from Bencepo" and "Report a bug" buttons
	-- (in the crest header of opts.addon windows they are round buttons at the top instead)
	local footer = (opts.bugUrl and not opts.addon) and 32 or 0
	win.footer = footer
	win:SetSize(opts.width or 500, (opts.height or 400) + footer)
	win:SetFrameStrata("DIALOG")
	win:SetToplevel(true)
	win:SetClampedToScreen(true)
	win:SetMovable(true)
	win:EnableMouse(true)
	win:RegisterForDrag("LeftButton")
	-- opts.solid: a settings window, never see-through (the window look's opacity is for the addon's
	-- own windows)
	win.bencepoSolid = opts.solid and true or nil
	flat(win, T.bg, T.line)
	win:SetScript("OnDragStart", win.StartMoving)
	win:SetScript("OnDragStop", function(f)
		f:StopMovingOrSizing()
		if opts.db and opts.posKey then
			opts.db[opts.posKey] = { "TOPLEFT", "BOTTOMLEFT", f:GetLeft(), f:GetTop() }
		end
	end)
	local p = opts.db and opts.posKey and opts.db[opts.posKey]
	if type(p) == "table" and p[1] then
		win:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		win:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	end
	if opts.name then tinsert(UISpecialFrames, opts.name) end

	if opts.addon then
		win.art = "Interface\\AddOns\\" .. opts.addon .. "\\Libs\\BencepoUI\\art\\"
		if opts.compact then win:CompactHeader(opts) else win:CrestHeader(opts) end
	else
		-- accent line along the top
		local top = win:CreateTexture(nil, "ARTWORK")
		top:SetPoint("TOPLEFT", 1, -1)
		top:SetPoint("TOPRIGHT", -1, -1)
		top:SetHeight(2)
		top:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)

		local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
		title:SetPoint("TOPLEFT", 14, -12)
		title:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
		title:SetText(opts.title or "")
		local used = 14 + title:GetStringWidth() -- room the title row takes from the left
		if opts.subtitle then
			local sub = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			sub:SetPoint("LEFT", title, "RIGHT", 8, -1)
			sub:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
			sub:SetText(opts.subtitle)
			used = used + 8 + sub:GetStringWidth()
		end
		-- the hint gets what is left of the row: shortened when it does not fit, left out when
		-- there is hardly any room (it ran into the title and version before)
		local hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		hint:SetPoint("TOPRIGHT", -38, -15)
		hint:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
		hint:SetJustifyH("RIGHT")
		hint:SetWordWrap(false)
		hint:SetText(opts.hint or "drag to move, changes apply live")
		local room = (opts.width or 500) - 38 - used - 16
		hint:SetWidth(math.max(room, 1))
		hint:SetShown(room >= 80)

		local close = CreateFrame("Button", nil, win, "BackdropTemplate")
		close:SetSize(22, 22)
		close:SetPoint("TOPRIGHT", -8, -8)
		flat(close, T.panel, T.line)
		local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		x:SetPoint("CENTER", 0, 1)
		x:SetText("x")
		close:SetScript("OnClick", function() win:Hide() end)
		close:SetScript("OnEnter", function() close:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
		close:SetScript("OnLeave", function() close:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)

		if opts.bugUrl then
			local sep = win:CreateTexture(nil, "ARTWORK")
			sep:SetPoint("BOTTOMLEFT", 1, footer)
			sep:SetPoint("BOTTOMRIGHT", -1, footer)
			sep:SetHeight(1)
			sep:SetColorTexture(T.line[1], T.line[2], T.line[3], 1)
			if not opts.noMoreLink then
				local more = win:Button("More from Bencepo", 130, function()
					UI:ShowLink(T, "More from Bencepo", SITE_URL, "Copy with Ctrl+C. All Bencepo addons in one place.")
				end, "Shows the link to all Bencepo addons to copy.")
				more:SetPoint("BOTTOMLEFT", 12, 5)
			end
			local bug = win:Button("Report a bug", 110, function()
				UI:ShowLink(T, "Report a bug", opts.bugUrl, "Copy with Ctrl+C. No GitHub account? Comment on CurseForge.")
			end, "Shows the link to the bug reports to copy.")
			bug:SetPoint("BOTTOMRIGHT", -12, 5)
		end
	end

	win:SetScript("OnShow", function(f)
		f:Refresh()
		if opts.onShow then opts.onShow() end
	end)
	win:SetScript("OnHide", function(f)
		if f.list then f.list:Hide() end
		if opts.onHide then opts.onHide() end
	end)
	win:Hide()
	return win
end

-- A round button with an icon (crest header): dark disc, thin ring, icon; accent on hover.
local function roundButton(win, icon, size, title, tip, onClick)
	local T, art = win.T, win.art
	local b = CreateFrame("Button", nil, win)
	b:SetSize(size, size)
	artTex(b, art, "circle", "BACKGROUND", size, T.well)
	local ring = artTex(b, art, "ring", "BORDER", size, T.line)
	local ic = artTex(b, art, icon, "ARTWORK", math.floor(size * 0.55), T.muted)
	ic:SetPoint("CENTER")
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function()
		ring:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
		ic:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
	end)
	b:SetScript("OnLeave", function()
		ring:SetVertexColor(T.line[1], T.line[2], T.line[3], 1)
		ic:SetVertexColor(T.muted[1], T.muted[2], T.muted[3], 1)
	end)
	tooltip(b, title, tip)
	return b
end

-- Crest header (minor 8): the logo large in the middle with a soft glow, the name in Cinzel under
-- it, the version below; Report a bug, Ko-fi and the website as round buttons top left, close top
-- right; a gold line with a diamond under it all. The content starts at win.contentTop.
function Window:CrestHeader(opts)
	local T, art = self.T, self.art
	local glow = artTex(self, art, "glow", "BACKGROUND", 128, { T.accent[1], T.accent[2], T.accent[3], 0.35 })
	glow:SetPoint("TOP", 0, 16)
	local logo = self:CreateTexture(nil, "ARTWORK")
	logo:SetTexture(opts.logo or ("Interface\\AddOns\\" .. opts.addon .. "\\Icons\\logo"))
	logo:SetSize(64, 64)
	logo:SetPoint("TOP", 0, -16)
	local title = self:CreateFontString(nil, "OVERLAY")
	titleFont(title, art, 20)
	title:SetPoint("TOP", logo, "BOTTOM", 0, -6)
	title:SetTextColor(T.text[1], T.text[2], T.text[3])
	title:SetText(opts.title or opts.addon)
	local y = -16 - 64 - 6 - 24
	if opts.subtitle then
		local sub = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sub:SetPoint("TOP", title, "BOTTOM", 0, -3)
		sub:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
		sub:SetText(opts.subtitle:upper())
		y = y - 15
	end
	-- the line: fades in towards a small diamond in the middle and out again
	y = y - 10
	local w = (opts.width or 500) / 2 - 40
	local left = self:CreateTexture(nil, "ARTWORK")
	left:SetTexture("Interface\\Buttons\\WHITE8x8")
	left:SetSize(w, 1)
	left:SetPoint("TOPRIGHT", self, "TOP", -9, y)
	fade(left, T.accent, 0, 0.6)
	local right = self:CreateTexture(nil, "ARTWORK")
	right:SetTexture("Interface\\Buttons\\WHITE8x8")
	right:SetSize(w, 1)
	right:SetPoint("TOPLEFT", self, "TOP", 9, y)
	fade(right, T.accent, 0.6, 0)
	local gem = self:CreateTexture(nil, "ARTWORK")
	gem:SetTexture("Interface\\Buttons\\WHITE8x8")
	gem:SetSize(6, 6)
	gem:SetPoint("CENTER", self, "TOP", 0, y)
	gem:SetRotation(math.rad(45))
	gem:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
	self.contentTop = y - 12

	local x = 14
	if opts.bugUrl then
		roundButton(self, "bug", 32, "Report a bug", "Shows the link to the bug reports to copy.", function()
			UI:ShowLink(T, "Report a bug", opts.bugUrl, "Copy with Ctrl+C. No GitHub account? Comment on CurseForge.")
		end):SetPoint("TOPLEFT", x, -14)
		x = x + 38
	end
	roundButton(self, "kofi", 32, "Support on Ko-fi", "Shows the link to Bencepo's Ko-fi page to copy. Thank you!", function()
		UI:ShowLink(T, "Support on Ko-fi", opts.kofiUrl or KOFI_URL, "Copy with Ctrl+C. Every coffee keeps the addons going.")
	end):SetPoint("TOPLEFT", x, -14)
	x = x + 38
	if not opts.noMoreLink then
		roundButton(self, "compass", 32, "More from Bencepo", "Shows the link to all Bencepo addons to copy.", function()
			UI:ShowLink(T, "More from Bencepo", SITE_URL, "Copy with Ctrl+C. All Bencepo addons in one place.")
		end):SetPoint("TOPLEFT", x, -14)
	end
	roundButton(self, "close", 32, CLOSE or "Close", nil, function() self:Hide() end):SetPoint("TOPRIGHT", -14, -14)
end

-- Compact header (minor 9) for small windows: logo and name in a row, close button on the right,
-- a gold line under it. opts.compact = true or a number (header height, default 40).
function Window:CompactHeader(opts)
	local T, art = self.T, self.art
	local h = type(opts.compact) == "number" and opts.compact or 40
	-- logo and name together in the middle (minor 12)
	local title = self:CreateFontString(nil, "OVERLAY")
	titleFont(title, art, 15)
	title:SetTextColor(T.text[1], T.text[2], T.text[3])
	title:SetText(opts.title or opts.addon)
	local logoSize = h - 14
	title:SetPoint("CENTER", self, "TOP", (logoSize + 8) / 2, -h / 2 + 1)
	local logo = self:CreateTexture(nil, "ARTWORK")
	logo:SetTexture(opts.logo or ("Interface\\AddOns\\" .. opts.addon .. "\\Icons\\logo"))
	logo:SetSize(logoSize, logoSize)
	logo:SetPoint("RIGHT", title, "LEFT", -8, -1)
	local glow = artTex(self, art, "glow", "BACKGROUND", 72, { T.accent[1], T.accent[2], T.accent[3], 0.25 })
	glow:SetPoint("CENTER", logo, "CENTER")
	self.headTitle = title
	local close = roundButton(self, "close", 22, CLOSE or "Close", nil, function() self:Hide() end)
	close:SetPoint("RIGHT", self, "TOPRIGHT", -9, -h / 2)
	self.headClose = close
	local line = self:CreateTexture(nil, "ARTWORK")
	line:SetTexture(WHITE)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", 1, -h)
	line:SetPoint("TOPRIGHT", -1, -h)
	fade(line, T.accent, 0.7, 0.05)
	self.contentTop = -h - 8
end

-- A caption over a group of controls (crest windows: Cinzel in the accent colour).
function Window:Caption(x, y, text)
	local T = self.T
	local fs = self:CreateFontString(nil, "OVERLAY")
	titleFont(fs, artOf(self), 12, "GameFontNormal")
	fs:SetPoint("TOPLEFT", x, y)
	fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	fs:SetText(text:upper())
	return fs
end

-- A tile: icon over a short label, for lists and tools (crest windows). Returns the button.
function Window:Tile(x, y, width, height, icon, label, onClick, tip)
	local T, art = self.T, artOf(self)
	local b = CreateFrame("Button", nil, self, "BackdropTemplate")
	b:SetSize(width, height)
	b:SetPoint("TOPLEFT", x, y)
	flat(b, T.panel, T.line)
	local shade = b:CreateTexture(nil, "BORDER")
	shade:SetPoint("TOPLEFT", 1, -1)
	shade:SetPoint("BOTTOMRIGHT", -1, 1)
	shade:SetColorTexture(0, 0, 0, 1)
	if shade.SetGradient and CreateColor then
		pcall(shade.SetGradient, shade, "VERTICAL", CreateColor(0, 0, 0, 0.35), CreateColor(0, 0, 0, 0))
	else
		shade:SetAlpha(0.15)
	end
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetTextColor(T.text[1], T.text[2], T.text[3])
	fs:SetWidth(width - 10)
	fs:SetWordWrap(true)
	fs:SetText(label)
	-- a label on two lines lifts the icon, so nothing runs out of the tile
	local lift = (fs:GetStringHeight() or 0) > 14 and 6 or 0
	if art and icon then
		local ic = artTex(b, art, icon, "ARTWORK", 20, T.accent)
		ic:SetPoint("CENTER", 0, 8 + lift)
		fs:SetPoint("TOP", ic, "BOTTOM", 0, -5)
		b.icon = ic
	else
		fs:SetPoint("CENTER")
	end
	b:SetFontString(fs)
	b:SetScript("OnClick", function()
		onClick()
		self:Refresh()
	end)
	b:SetScript("OnEnter", function() b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
	b:SetScript("OnLeave", function() b:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)
	tooltip(b, label, tip)
	return b
end

-- Lays tiles out in a grid: list of { icon, label, onClick, tip }; returns the height used.
function Window:Tiles(x, y, width, cols, list, height)
	height = height or 58
	local gap = 8
	local w = math.floor((width - gap * (cols - 1)) / cols)
	local tiles = {}
	for i, t in ipairs(list) do
		local col, row = (i - 1) % cols, math.floor((i - 1) / cols)
		tiles[i] = self:Tile(x + col * (w + gap), y - row * (height + gap), w, height, t[1], t[2], t[3], t[4])
	end
	return math.ceil(#list / cols) * (height + gap) - gap, tiles
end

function Window:Toggle() self:SetShown(not self:IsShown()) end

-- Redraws every control from its get function.
function Window:Refresh()
	if not self:IsShown() then return end
	for i = 1, #self.refreshers do self.refreshers[i]() end
end

function Window:OnRefresh(fn) self.refreshers[#self.refreshers + 1] = fn end

local function changed(win, set, value)
	set(value)
	win:Refresh()
end

function Window:Header(x, y, text)
	local T = self.T
	local h = self:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h:SetPoint("TOPLEFT", x, y)
	h:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	h:SetText(text)
	return h
end

function Window:Text(x, y, text, width)
	local T = self.T
	local fs = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	fs:SetPoint("TOPLEFT", x, y)
	if width then fs:SetWidth(width) end
	fs:SetJustifyH("LEFT")
	fs:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	fs:SetText(text)
	return fs
end

-- A switch or checkbox label never runs past its section (minor 15): it gets the smaller font
-- when that fits, otherwise it wraps onto a second line. Measured once the section has a width.
local function fitLabel(host, b, fs, x)
	local done = false
	local function fit()
		if done then return end
		local w = host:GetWidth() or 0
		if w <= 0 then return end
		done = true
		local room = w - x - (b:GetWidth() or 16) - 16
		if room <= 40 or fs:GetStringWidth() <= room then return end
		fs:SetFontObject("GameFontHighlightSmall")
		if fs:GetStringWidth() > room then
			fs:SetWidth(room)
			fs:SetJustifyH("LEFT")
			fs:SetWordWrap(true)
		end
		b:SetHitRectInsets(0, -(math.min(fs:GetStringWidth(), room) + 10), -3, -3)
	end
	host:HookScript("OnSizeChanged", fit)
	host:HookScript("OnShow", fit)
	fit()
end

function Window:Check(x, y, label, tip, get, set)
	local T, art = self.T, artOf(self)
	if art then -- crest windows: a switch, accent track and dark knob when on
		local b = CreateFrame("Button", nil, self)
		b:SetSize(32, 16)
		b:SetPoint("TOPLEFT", x, y)
		local track = artTex(b, art, "pill", "BACKGROUND")
		track:SetAllPoints()
		local knob = artTex(b, art, "circle", "ARTWORK", 12)
		local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		fs:SetPoint("LEFT", b, "RIGHT", 8, 0)
		fs:SetText(label)
		b.label = b.label or fs
		b:SetHitRectInsets(0, -(fs:GetStringWidth() + 10), -3, -3)
		fitLabel(self, b, fs, x)
		local hover = false
		local function paint()
			local on = get() and true or false
			knob:ClearAllPoints()
			knob:SetPoint(on and "RIGHT" or "LEFT", on and -2 or 2, 0)
			if on then
				track:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
				knob:SetVertexColor(T.bg[1], T.bg[2], T.bg[3], 1)
			else
				local c = hover and T.accent or T.line
				track:SetVertexColor(c[1] * (hover and 0.45 or 1), c[2] * (hover and 0.45 or 1), c[3] * (hover and 0.45 or 1), 1)
				knob:SetVertexColor(T.muted[1], T.muted[2], T.muted[3], 1)
			end
			fs:SetTextColor((on and T.text or T.muted)[1], (on and T.text or T.muted)[2], (on and T.text or T.muted)[3])
		end
		b:SetScript("OnClick", function() changed(self, set, not get()) end)
		b:SetScript("OnEnter", function() hover = true; paint() end)
		b:SetScript("OnLeave", function() hover = false; paint() end)
		tooltip(b, label, tip)
		self:OnRefresh(paint)
		return b
	end
	local b = CreateFrame("Button", nil, self, "BackdropTemplate")
	b:SetSize(16, 16)
	b:SetPoint("TOPLEFT", x, y)
	flat(b, T.well, T.line)
	local mark = b:CreateTexture(nil, "OVERLAY")
	mark:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
	mark:SetPoint("CENTER", 1, 0)
	mark:SetSize(20, 20)
	mark:SetVertexColor(T.accent[1], T.accent[2], T.accent[3])
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", b, "RIGHT", 8, 0)
	fs:SetText(label)
	b.label = fs
	b:SetHitRectInsets(0, -(fs:GetStringWidth() + 10), -3, -3)
	fitLabel(self, b, fs, x)
	b:SetScript("OnClick", function() changed(self, set, not get()) end)
	b:SetScript("OnEnter", function() b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
	b:SetScript("OnLeave", function() b:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)
	tooltip(b, label, tip)
	self:OnRefresh(function() mark:SetShown(get() and true or false) end)
	return b
end

-- format: optional function(value) -> text shown right of the slider.
function Window:Slider(x, y, label, minV, maxV, step, get, set, tip, width, format)
	local T = self.T
	local title = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	title:SetPoint("TOPLEFT", x, y)
	title:SetTextColor(T.text[1], T.text[2], T.text[3])
	title:SetText(label)
	local s = CreateFrame("Slider", nil, self, "BackdropTemplate")
	s:SetOrientation("HORIZONTAL")
	s:SetSize(width or 170, 8)
	s:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
	flat(s, T.well, T.line)
	s:SetThumbTexture(WHITE)
	local thumb = s:GetThumbTexture()
	thumb:SetSize(8, 16)
	thumb:SetVertexColor(T.accent[1], T.accent[2], T.accent[3])
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	s:SetObeyStepOnDrag(true)
	s:SetHitRectInsets(-4, -4, -6, -6)
	local val = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	val:SetPoint("LEFT", s, "RIGHT", 10, 0)
	-- the bar gets shorter when bar and value would run past the section (minor 15)
	local function room()
		local w = self:GetWidth() or 0
		if w <= 0 then return end
		local need = (width or 170) + 10 + val:GetStringWidth() + 8
		local free = w - x
		s:SetWidth(need > free and math.max(60, free - 18 - val:GetStringWidth()) or (width or 170))
	end
	local function show(v) val:SetText(format and format(v) or tostring(v)) room() end
	local syncing = false
	s:SetScript("OnValueChanged", function(_, v)
		v = math.floor((v - minV) / step + 0.5) * step + minV
		show(v)
		if syncing or v == get() then return end
		set(v)
	end)
	-- the rest of the window only updates when the drag ends, so dragging stays smooth
	s:SetScript("OnMouseUp", function() self:Refresh() end)
	s:EnableMouseWheel(true)
	s:SetScript("OnMouseWheel", function(selfS, delta)
		selfS:SetValue(math.min(math.max(selfS:GetValue() + delta * step, minV), maxV))
		self:Refresh()
	end)
	tooltip(s, label, tip)
	self:OnRefresh(function()
		local v = tonumber(get()) or minV
		syncing = true
		s:SetValue(v)
		syncing = false
		show(v)
	end)
	return s
end

function Window:Button(text, width, onClick, tip, icon)
	local T = self.T
	local b = CreateFrame("Button", nil, self, "BackdropTemplate")
	b:SetSize(width or 100, 22)
	flat(b, T.panel, T.line)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	local art = artOf(self)
	local ic = icon and art and artTex(b, art, icon, "ARTWORK", 14, T.accent)
	fs:SetPoint("CENTER", ic and 9 or 0, 0)
	if ic then ic:SetPoint("RIGHT", fs, "LEFT", -6, 0) end
	b.icon = ic
	b:SetFontString(fs)
	b:SetText(text)
	-- never cut the text: the button grows to fit it
	local need = math.ceil((fs:GetStringWidth() or 0) + 16 + (ic and 20 or 0))
	if need > (width or 100) then b:SetWidth(need) end
	b:SetScript("OnClick", function()
		onClick()
		self:Refresh()
	end)
	b:SetScript("OnEnter", function() b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
	b:SetScript("OnLeave", function() b:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)
	tooltip(b, text, tip)
	return b
end

-- The open list of a dropdown, one per window.
local function listFrame(win)
	win = win.win or win -- a dropdown inside a section uses its window's list
	if win.list then return win.list end
	local T = win.T
	local list = CreateFrame("Frame", nil, win, "BackdropTemplate")
	list:SetFrameStrata("FULLSCREEN_DIALOG")
	list:SetClampedToScreen(true)
	list:EnableMouse(true)
	flat(list, T.panel, T.accent)
	list.rows = {}
	-- the mouse wheel over the list or its rows scrolls a long list (list.scroll, set when it opens)
	list.wheel = function(_, delta) if list.scroll then list.scroll(delta) end end
	list:EnableMouseWheel(true)
	list:SetScript("OnMouseWheel", list.wheel)
	list:Hide()
	win.list = list
	return list
end

local LIST_ROWS = 14

-- items: list of { value, text }, or a function returning one. Longer lists scroll with the wheel.
function Window:Dropdown(x, y, label, width, items, get, set, tip)
	local T = self.T
	local title = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	title:SetPoint("TOPLEFT", x, y)
	title:SetTextColor(T.text[1], T.text[2], T.text[3])
	title:SetText(label)
	local b = CreateFrame("Button", nil, self, "BackdropTemplate")
	b:SetSize(width or 200, 22)
	b:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)
	flat(b, T.well, T.line)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", 8, 0)
	fs:SetPoint("RIGHT", -20, 0)
	fs:SetJustifyH("LEFT")
	local arrow = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	arrow:SetPoint("RIGHT", -7, 0)
	arrow:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	arrow:SetText("v")
	local art = artOf(self)
	if art then -- crest windows: a chevron instead of the letter
		arrow:SetText("")
		local chev = artTex(b, art, "chevron_down", "ARTWORK", 12, T.muted)
		chev:SetPoint("RIGHT", -7, 0)
	end
	local function getItems() return type(items) == "function" and items() or items end

	-- the open list shows up to LIST_ROWS entries; the mouse wheel scrolls through longer ones
	local function fill(list)
		local its, cur = list.items, get()
		local n = math.min(#its, LIST_ROWS)
		for i = 1, n do
			local r = list.rows[i]
			if not r then
				r = CreateFrame("Button", nil, list)
				r:SetHeight(18)
				r:SetPoint("TOPLEFT", 1, -4 - (i - 1) * 18)
				r:SetPoint("TOPRIGHT", -1, -4 - (i - 1) * 18)
				r.hl = r:CreateTexture(nil, "BACKGROUND")
				r.hl:SetAllPoints()
				r.hl:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 0.25)
				r.hl:Hide()
				r.fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				r.fs:SetPoint("LEFT", 8, 0)
				r.fs:SetPoint("RIGHT", -8, 0)
				r.fs:SetJustifyH("LEFT")
				r.fs:SetWordWrap(false)
				r:SetScript("OnEnter", function() r.hl:Show() end)
				r:SetScript("OnLeave", function() r.hl:Hide() end)
				r:SetScript("OnClick", function(row)
					list:Hide()
					changed(list.win, list.set, row.value)
				end)
				r:EnableMouseWheel(true)
				r:SetScript("OnMouseWheel", list.wheel)
				list.rows[i] = r
			end
			local it = its[i + list.offset]
			r.value = it[1]
			r.fs:SetText(it[2])
			if it[1] == cur then r.fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3]) else r.fs:SetTextColor(T.text[1], T.text[2], T.text[3]) end
			r:Show()
		end
		for i = n + 1, #list.rows do list.rows[i]:Hide() end
		return n
	end

	b:SetScript("OnClick", function()
		local list = listFrame(self)
		if list:IsShown() and list.owner == b then list:Hide() return end
		list.owner, list.set, list.win = b, set, self
		list.items = getItems()
		-- open with the current choice in view
		local cur, at = get(), 1
		for i, it in ipairs(list.items) do if it[1] == cur then at = i break end end
		list.offset = math.max(math.min(at - 1, #list.items - LIST_ROWS), 0)
		list.scroll = function(delta)
			list.offset = math.max(math.min(list.offset - delta * 3, #list.items - LIST_ROWS), 0)
			fill(list)
		end
		local n = fill(list)
		list:ClearAllPoints()
		list:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -2)
		list:SetSize(math.max(b:GetWidth(), 160), n * 18 + 8)
		list:Show()
	end)
	b:SetScript("OnEnter", function() b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
	b:SetScript("OnLeave", function() b:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)
	tooltip(b, label, tip)
	-- the box grows to the longest choice, so the chosen one is never cut off
	local widest = 0
	self:OnRefresh(function()
		local cur, text = get(), ""
		for _, it in ipairs(getItems()) do
			fs:SetText(it[2])
			widest = math.max(widest, fs:GetStringWidth() or 0)
			if it[1] == cur then text = it[2] end
		end
		-- grows only as far as the window allows; a longer choice then uses the small font
		local room = (self:GetWidth() or 0) - x - 12
		if room < (width or 200) then room = width or 200 end
		local want = math.min(math.ceil(widest + 30), room)
		if want > b:GetWidth() then b:SetWidth(want) end
		fs:SetText(text)
		fs:SetFontObject((fs:GetStringWidth() or 0) > b:GetWidth() - 28 and "GameFontHighlightSmall" or "GameFontHighlight")
	end)
	return b
end

-- Collapsible sections (minor 7) ---------------------------------------------------------

local SECTION_TOP, SECTION_HEAD, SECTION_GAP = -40, 24, 4

local function sectionStore(win)
	local o = win.opts
	if not o.db then return nil end
	local k = o.sectionKey or "uiSections"
	if type(o.db[k]) ~= "table" then o.db[k] = {} end
	return o.db[k]
end

-- Places the headings and open sections one below the other and sizes the window to fit.
-- A section's controls are centred from top to bottom, and also from left to right when they all
-- sit in the left column (minors 16, 17); with a second column they keep their sides.
-- Measured on screen, so it runs a frame later.
local function centreSection(sec)
	if not (sec:IsShown() and sec:GetLeft() and sec:GetWidth() > 0) then return end
	local w, left, top, bottom = sec:GetWidth(), sec:GetLeft(), sec:GetTop(), sec:GetBottom()
	local anchored, twoCols = {}, false
	local function take(...)
		for i = 1, select("#", ...) do
			local o = select(i, ...)
			if o.GetNumPoints and o:GetNumPoints() == 1 then
				local p, rel, rp, x = o:GetPoint(1)
				if rel == sec and p == "TOPLEFT" and rp == "TOPLEFT" then
					if o.bencepoX == nil then o.bencepoX = x or 0 end
					if o.bencepoX > w * 0.4 then twoCols = true end
					anchored[#anchored + 1] = o
				end
			end
		end
	end
	take(sec:GetChildren())
	take(sec:GetRegions())
	if #anchored == 0 then return end
	local minL, maxR, minB, maxT
	local function measure(o)
		if o.IsShown and not o:IsShown() then return end
		local l, r, t, b = o:GetLeft(), o:GetRight(), o:GetTop(), o:GetBottom()
		if l and r and t and b and r > l then
			minL, maxR = math.min(minL or l, l), math.max(maxR or r, r)
			minB, maxT = math.min(minB or b, b), math.max(maxT or t, t)
		end
	end
	local function walk(f, depth)
		for _, c in ipairs({ f:GetChildren() }) do
			if c:IsShown() then
				measure(c)
				for _, r in ipairs({ c:GetRegions() }) do measure(r) end
				if depth < 2 then walk(c, depth + 1) end
			end
		end
	end
	walk(sec, 1)
	for _, r in ipairs({ sec:GetRegions() }) do measure(r) end
	if not minL then return end
	local dx = twoCols and 0 or math.floor(left + (w - (maxR - minL)) / 2 - minL + 0.5)
	local dy = 0
	if top and bottom then dy = math.floor((top + bottom) / 2 - (maxT + minB) / 2 + 0.5) end
	if math.abs(dx) < 2 then dx = 0 end
	if math.abs(dy) < 2 then dy = 0 end
	if dx == 0 and dy == 0 then return end
	for _, o in ipairs(anchored) do
		local p, rel, rp, x, y = o:GetPoint(1)
		o:ClearAllPoints()
		o:SetPoint(p, rel, rp, (x or 0) + dx, (y or 0) + dy)
	end
end

local function layoutSections(win)
	local y = (win.contentTop or SECTION_TOP) - (win.banner and (win.banner.h + SECTION_GAP) or 0)
	local w = win:GetWidth()
	for _, sec in ipairs(win.sections) do
		sec.head:ClearAllPoints()
		sec.head:SetPoint("TOPLEFT", win, "TOPLEFT", 12, y)
		sec.head:SetWidth(w - 24)
		y = y - SECTION_HEAD - (win.art and 6 or 0)
		if sec.chevron then
			sec.chevron:SetTexture(win.art .. (sec.open and "chevron_down" or "chevron_right"))
		else
			sec.mark:SetText(sec.open and "-" or "+")
		end
		sec:SetShown(sec.open)
		if sec.open then
			sec:ClearAllPoints()
			sec:SetPoint("TOPLEFT", win, "TOPLEFT", 0, y)
			sec:SetSize(w, sec.h)
			y = y - sec.h
			if C_Timer and C_Timer.After then C_Timer.After(0, function() centreSection(sec) end) end
		end
		y = y - SECTION_GAP
	end
	win:SetHeight(-y + 8 + (win.footer or 0))
end

-- A banner or section takes the window's controls and places them inside itself; Refresh and
-- OnRefresh stay the window's.
local function adopt(child, win)
	for k, f in pairs(Window) do child[k] = f end
	child.Section, child.Banner = nil, nil
	child.T, child.win = win.T, win
	child.Refresh = function() win:Refresh() end
	child.OnRefresh = function(_, fn) win:OnRefresh(fn) end
end

-- An always visible box above the sections, for the one thing every player should see
-- (e.g. a key binding). Same controls as a section; height is its content height.
function Window:Banner(height)
	local win, T = self, self.T
	local b = CreateFrame("Frame", nil, win, "BackdropTemplate")
	adopt(b, win)
	b.h = height
	-- crest windows: no box, the tiles and cards inside make the shape
	if win.art then flat(b, T.bg, T.bg) else flat(b, T.panel, T.accent) end
	local top = win.contentTop or SECTION_TOP
	b:SetPoint("TOPLEFT", win, "TOPLEFT", 12, top)
	b:SetPoint("TOPRIGHT", win, "TOPRIGHT", -12, top)
	b:SetHeight(height)
	win.banner = b
	layoutSections(win)
	return b
end

-- After changing a section's height (sec.h), e.g. once its rows are counted.
function Window:Relayout() layoutSections(self.win or self) end

-- icon (minor 8, crest windows): an art icon name shown before the title; may take open's place.
function Window:Section(key, title, height, open, icon)
	if type(open) == "string" then open, icon = nil, open end
	local win, T = self, self.T
	local store = sectionStore(win)
	if store and store[key] ~= nil then open = store[key] end

	local sec = CreateFrame("Frame", nil, win)
	adopt(sec, win)
	sec.h, sec.open = height, open and true or false

	local head = CreateFrame("Button", nil, win, "BackdropTemplate")
	head:SetHeight(SECTION_HEAD - 2)
	flat(head, T.panel, T.line)
	local fs = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fs:SetPoint("LEFT", 10, 0)
	fs:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	fs:SetText(title)
	local mark = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	mark:SetPoint("RIGHT", -10, 0)
	mark:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	if win.art then -- crest windows: icon, title in the text colour, chevron
		head:SetHeight(SECTION_HEAD + 6)
		-- icon and title centred in the bar (minor 10)
		fs:ClearAllPoints()
		fs:SetPoint("CENTER", head, "CENTER", icon and 12 or 0, 0)
		if icon then
			local ic = artTex(head, win.art, icon, "ARTWORK", 16, T.accent)
			ic:SetPoint("RIGHT", fs, "LEFT", -8, 0)
		end
		fs:SetTextColor(T.text[1], T.text[2], T.text[3])
		mark:Hide()
		sec.chevron = artTex(head, win.art, "chevron_right", "ARTWORK", 14, T.muted)
		sec.chevron:SetPoint("RIGHT", -10, 0)
	end
	head:SetScript("OnClick", function()
		sec.open = not sec.open
		if store then store[key] = sec.open end
		-- keep the top edge where it is, so the heading stays under the mouse
		local left, top = win:GetLeft(), win:GetTop()
		if left and top then
			win:ClearAllPoints()
			win:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
		end
		if win.list then win.list:Hide() end
		layoutSections(win)
		win:Refresh()
	end)
	head:SetScript("OnEnter", function() head:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
	head:SetScript("OnLeave", function() head:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)
	sec.head, sec.mark = head, mark

	win.sections[#win.sections + 1] = sec
	layoutSections(win)
	return sec
end

-- Styles (minor 7) ---------------------------------------------------------------------

-- the Bencepo logo family: warm black and dark brown (the accent stays the addon's own)
local LOGO_BASE = { bg = { 0.067, 0.055, 0.043, 0.97 }, panel = { 0.118, 0.098, 0.071, 1 }, line = { 0.239, 0.188, 0.118, 1 },
	well = { 0.039, 0.031, 0.027, 1 }, text = { 0.949, 0.918, 0.847, 1 }, muted = { 0.612, 0.561, 0.471, 1 } }

local STYLE_PRESETS = {
	slate = { bg = { 0.059, 0.075, 0.094, 0.97 }, panel = { 0.110, 0.137, 0.173, 1 }, line = { 0.157, 0.192, 0.235, 1 },
		well = { 0.043, 0.055, 0.071, 1 }, text = { 0.902, 0.914, 0.933, 1 }, muted = { 0.553, 0.592, 0.647, 1 } },
	graphite = { bg = { 0.071, 0.071, 0.071, 0.97 }, panel = { 0.125, 0.125, 0.125, 1 }, line = { 0.220, 0.220, 0.220, 1 },
		well = { 0.047, 0.047, 0.047, 1 }, text = { 0.925, 0.925, 0.925, 1 }, muted = { 0.580, 0.580, 0.580, 1 } },
}

-- withBlizzard: addons with frames of their own in the game add "Blizzard (game look)": those frames
-- then keep the game's look, the windows the logo colours.
function UI:StyleChoices(withBlizzard)
	local list = { { "logo", "Logo" }, { "slate", "Slate (blue grey)" }, { "graphite", "Graphite (neutral)" } }
	if withBlizzard then list[#list + 1] = { "blizzard", "Blizzard (game look)" } end
	return list
end

-- Fills theme (bg, panel, line, well, text, muted) for a style, in place: frames built afterwards
-- use it. "logo" (or nil) keeps the theme's own colours; keys it lacks come from the logo family.
-- look (minor 19): the player's window look, see UI:Look.
function UI:ApplyStyle(theme, style, look)
	for k, v in pairs(LOGO_BASE) do
		if theme[k] == nil then theme[k] = { v[1], v[2], v[3], v[4] } end
	end
	local preset = STYLE_PRESETS[style or "logo"]
	if preset then
		for k, v in pairs(preset) do
			local t = theme[k]
			if type(t) == "table" then
				for i = 1, 4 do t[i] = v[i] end
			else
				theme[k] = { v[1], v[2], v[3], v[4] }
			end
		end
	end
	return UI:ApplyLook(theme, look)
end

-- Window look (minor 19) -----------------------------------------------------------------
-- look = { opacity = 0.2..1, bg = { r, g, b }, accent = { r, g, b } }, kept in the addon's saved
-- table; nil fields keep the style's colours. Opacity and background apply at once, the accent
-- fully after a reload (frames keep the accent they were built with).

local looks = setmetatable({}, { __mode = "k" })    -- theme -> true, for live changes
local lookBase = setmetatable({}, { __mode = "k" }) -- look -> the style's own colours
local FADING = { "bg", "panel", "well" }

-- The look table in an addon's saved table, made on first use.
function UI:Look(saved)
	if type(saved) ~= "table" then return nil end
	if type(saved.look) ~= "table" then saved.look = {} end
	return saved.look
end

function UI:ApplyLook(theme, look)
	if type(look) ~= "table" then return theme end
	theme.look = look
	theme.lookBase = theme.lookBase or {}
	local base = theme.lookBase
	for _, k in ipairs({ "bg", "accent" }) do
		local c = theme[k]
		if c and not base[k] then base[k] = { c[1], c[2], c[3] } end
	end
	lookBase[look] = lookBase[look] or base
	local op = tonumber(look.opacity) or 1
	for _, k in ipairs(FADING) do
		if type(theme[k]) == "table" then theme[k].op = op end
	end
	-- look.noBg: the window background off (panels and wells keep the opacity)
	if look.noBg and type(theme.bg) == "table" then theme.bg.op = 0 end
	if type(theme.bg) == "table" and base.bg then theme.bg.base = base.bg end
	for _, k in ipairs({ "bg", "accent" }) do
		local c, want = theme[k], look[k] or base[k]
		if type(c) == "table" and type(want) == "table" then c[1], c[2], c[3] = want[1], want[2], want[3] end
	end
	looks[theme] = true
	return theme
end

-- Repaints every remembered background (after a look change).
function UI:Repaint()
	for f, p in pairs(painted) do setBg(f, p[1], p[2], p[3], p[4]) end
end

-- After changing look: every theme made with it follows, then everything is repainted.
function UI:SetLook(look)
	for theme in pairs(looks) do
		if theme.look == look then UI:ApplyLook(theme, look) end
	end
	UI:Repaint()
end

-- An addon's own panel or texture in a theme colour (alpha: its own base alpha) that follows
-- the window look; border: its frame line colour (hidden with the background switched off).
function UI:Paint(f, c, a, border)
	local solid = solidOf(f)
	setBg(f, c, a, solid, border)
	remember(f, c, a, solid, border)
end

-- The game's colour picker; onChange(r, g, b) while picking, and with the old colour on Cancel.
local pickerDone, pickerHooked
local function pickColor(c, onChange, onDone)
	local r, g, b = c[1], c[2], c[3]
	pickerDone = onDone
	local function swatch()
		local nr, ng, nb = ColorPickerFrame:GetColorRGB()
		onChange(nr, ng, nb)
	end
	local function cancel() onChange(r, g, b) end
	if ColorPickerFrame.SetupColorPickerAndShow then
		ColorPickerFrame:SetupColorPickerAndShow({ r = r, g = g, b = b, hasOpacity = false,
			swatchFunc = swatch, cancelFunc = cancel })
	else
		ColorPickerFrame.hasOpacity = false
		ColorPickerFrame.func = swatch
		ColorPickerFrame.cancelFunc = cancel
		ColorPickerFrame:SetColorRGB(r, g, b)
		ColorPickerFrame:Show()
	end
	if not pickerHooked then
		pickerHooked = true
		ColorPickerFrame:HookScript("OnHide", function()
			local done = pickerDone
			pickerDone = nil
			if done then done() end
		end)
	end
end

-- A colour box with its name; get() returns { r, g, b }, set({ r, g, b }) stores it.
function Window:Swatch(x, y, label, tip, get, set, onDone)
	local T = self.T
	local b = CreateFrame("Button", nil, self, "BackdropTemplate")
	b:SetSize(30, 18)
	b:SetPoint("TOPLEFT", x, y)
	b:SetBackdrop(BACKDROP)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", b, "RIGHT", 8, 0)
	fs:SetTextColor(T.text[1], T.text[2], T.text[3])
	fs:SetText(label)
	b:SetHitRectInsets(0, -(fs:GetStringWidth() + 10), -3, -3)
	fitLabel(self, b, fs, x)
	local hover = false
	local function paint()
		local c = get()
		b:SetBackdropColor(c[1], c[2], c[3], 1)
		local l = hover and T.accent or T.line
		b:SetBackdropBorderColor(l[1], l[2], l[3], 1)
	end
	b:SetScript("OnClick", function()
		pickColor(get(), function(r, g, bl) set({ r, g, bl }) paint() end, onDone)
	end)
	b:SetScript("OnEnter", function() hover = true paint() end)
	b:SetScript("OnLeave", function() hover = false paint() end)
	tooltip(b, label, tip)
	self:OnRefresh(paint)
	paint()
	return b
end

-- The window look controls (opacity, background, accent, reset) below a section's content;
-- the section grows to fit. Call it on the Appearance section. In a window without sections pass
-- atY (the top of the block); the window keeps its size then.
-- noOpacity: leave the opacity and the background switch out (addons whose only window is the
-- settings window). The block is 104 px tall, 74 with noOpacity.
function Window:WindowLook(look, atY, noOpacity)
	if type(look) ~= "table" then return end
	local win = self.win or self
	local W = (win.opts and win.opts.width) or win:GetWidth() or 500
	local R = math.floor(W / 2) + 8
	local y = atY or (-(self.h or 0) - 4)
	local function base(k)
		local b = lookBase[look] and lookBase[look][k]
		return b or (k == "bg" and win.T.bg) or win.T.accent
	end
	local accentChanged = false
	if not noOpacity then self:Slider(16, y, "Window opacity", 20, 100, 5,
		function() return math.floor((tonumber(look.opacity) or 1) * 100 + 0.5) end,
		function(v) look.opacity = (v < 100) and v / 100 or nil UI:SetLook(look) end,
		"How much of the game shows through the addon's windows. The settings window stays solid. Applies at once.",
		math.min(150, R - 76), function(v) return v .. " %" end) end
	self:Swatch(R, y - 6, "Background colour", "Colour of the addon's window background (not of this settings window). Applies at once.",
		function() return look.bg or base("bg") end,
		function(c) look.bg = c UI:SetLook(look) end)
	if not noOpacity then
		self:Check(16, y - 46, "Background", "The window background and its frame line. Off: only the content shows.",
			function() return not look.noBg end, function(v) look.noBg = (not v) or nil UI:SetLook(look) end)
	end
	self:Swatch(R, noOpacity and (y - 34) or (y - 46), "Accent colour", "Colour of titles, switches and lines. Applies fully after a reload.",
		function() return look.accent or base("accent") end,
		function(c) look.accent = c accentChanged = true UI:SetLook(look) end,
		function() if accentChanged then accentChanged = false UI:AskReload() end end)
	local reset = self:Button("Reset look", 110, function()
		local hadAccent = look.accent ~= nil
		look.opacity, look.bg, look.accent, look.noBg = nil, nil, nil, nil
		UI:SetLook(look)
		if hadAccent then UI:AskReload() end
	end, "Back to the style's own colours and full opacity.", "reset")
	reset:SetPoint("TOPLEFT", self, "TOPLEFT", noOpacity and 16 or R, noOpacity and (y - 6) or (y - 74))
	if atY then return end
	self.h = (self.h or 0) + (noOpacity and 74 or 104)
	self:Relayout()
end

-- A new style needs a reload: frames keep the colours they were built with.
-- Never assign StaticPopupDialogs itself (it taints the game's popups and the Escape menu).
StaticPopupDialogs["BENCEPOUI_RELOAD"] = {
	text = "The change applies fully after reloading the interface. Reload now?",
	button1 = YES, button2 = NO, timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
	OnAccept = function() ReloadUI() end,
}
function UI:AskReload() StaticPopup_Show("BENCEPOUI_RELOAD") end

-- Sounds (minor 7) ---------------------------------------------------------------------
-- A pick is "kit:NAME" (a game sound), "lsm:Name" (SharedMedia), "file:path" (a sound file of the
-- addon) or "none".

local KIT_SOUNDS = {
	{ "RAID_WARNING", "Raid warning" }, { "READY_CHECK", "Ready check" },
	{ "ALARM_CLOCK_WARNING_3", "Alarm clock" }, { "ALARM_CLOCK_WARNING_2", "Alarm clock (short)" },
	{ "AUCTION_WINDOW_OPEN", "Auction house" }, { "LOOT_WINDOW_COIN_SOUND", "Coins" },
	{ "IG_PLAYER_INVITE", "Invite" }, { "TELL_MESSAGE", "Whisper" }, { "MAP_PING", "Map ping" },
	{ "UI_BNET_TOAST", "Battle.net toast" }, { "LEVEL_UP", "Level up" },
}

-- extra: the addon's own choices first, as { pick, text }.
function UI:SoundChoices(extra)
	local list = { { "none", "No sound" } }
	for _, e in ipairs(extra or {}) do list[#list + 1] = e end
	for _, k in ipairs(KIT_SOUNDS) do
		if SOUNDKIT and SOUNDKIT[k[1]] then list[#list + 1] = { "kit:" .. k[1], k[2] } end
	end
	local LSM = LibStub("LibSharedMedia-3.0", true)
	if LSM and LSM.List then
		local names = {}
		for _, name in ipairs(LSM:List("sound")) do
			if name ~= "None" then names[#names + 1] = name end
		end
		table.sort(names)
		for _, name in ipairs(names) do list[#list + 1] = { "lsm:" .. name, name } end
	end
	return list
end

-- Plays a pick; fallback (a SOUNDKIT name) when it is gone, e.g. a SharedMedia addon removed.
function UI:PlaySound(pick, fallback, channel)
	channel = channel or "Master"
	if not pick then pick = fallback and ("kit:" .. fallback) or "none" end
	if pick == "none" then return end
	local kind, name = pick:match("^(%a+):(.+)$")
	if kind == "file" then
		if PlaySoundFile(name, channel) then return end
	elseif kind == "lsm" then
		local LSM = LibStub("LibSharedMedia-3.0", true)
		local file = LSM and LSM:Fetch("sound", name, true)
		if file then PlaySoundFile(file, channel) return end
	elseif kind == "kit" and SOUNDKIT and SOUNDKIT[name] then
		PlaySound(SOUNDKIT[name], channel)
		return
	end
	if fallback and SOUNDKIT and SOUNDKIT[fallback] then PlaySound(SOUNDKIT[fallback], channel) end
end

-- Own frames in the game (minor 9) ---------------------------------------------------------
-- The same look as the windows for an addon's frames on screen (bars, buttons, trackers).

-- A theme for a style and accent: bg, panel, line, well, text, muted, accent.
function UI:Theme(accent, style, look)
	return UI:ApplyStyle({ accent = accent }, style, look)
end

-- The art folder of an addon (icons, shapes, Cinzel), as used by its windows.
function UI:Art(addon) return "Interface\\AddOns\\" .. addon .. "\\Libs\\BencepoUI\\art\\" end

-- Cinzel for a title where the client can show it, else fallback (a font object name).
function UI:TitleFont(fs, addon, size, fallback) titleFont(fs, addon and UI:Art(addon), size, fallback) end

-- Dark flat panel with a thin line border; opts: alpha (background), border (colour), top (accent
-- line along the top edge). Works on any frame (BackdropTemplate is mixed in where missing).
function UI:Skin(f, T, opts)
	opts = opts or {}
	if not f.SetBackdrop and BackdropTemplateMixin and Mixin then
		Mixin(f, BackdropTemplateMixin)
		if f.OnBackdropSizeChanged then f:HookScript("OnSizeChanged", f.OnBackdropSizeChanged) end
	end
	if f.SetBackdrop then
		f:SetBackdrop(BACKDROP)
		local bg, line = T.bg, opts.border or T.line
		local solid = solidOf(f)
		setBg(f, bg, opts.alpha, solid)
		remember(f, bg, opts.alpha, solid)
		f:SetBackdropBorderColor(line[1], line[2], line[3], line[4] or 1)
	end
	if opts.top and not f.bencepoTop then
		local t = f:CreateTexture(nil, "ARTWORK")
		t:SetTexture(WHITE)
		t:SetPoint("TOPLEFT", 1, -1)
		t:SetPoint("TOPRIGHT", -1, -1)
		t:SetHeight(1)
		fade(t, T.accent, 0.9, 0.15)
		f.bencepoTop = t
	end
	return f
end

-- An icon in the logo look: edges trimmed, a 1 px frame in the line colour around it. Returns the
-- frame; frame:SetColor(rgba) recolours it (e.g. the accent while something is ready or active).
function UI:SkinIcon(tex, parent, T)
	tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	f:SetPoint("TOPLEFT", tex, "TOPLEFT", -1, 1)
	f:SetPoint("BOTTOMRIGHT", tex, "BOTTOMRIGHT", 1, -1)
	f:SetFrameLevel((parent:GetFrameLevel() or 1) + 1)
	f:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
	function f:SetColor(c) self:SetBackdropBorderColor(c[1], c[2], c[3], c[4] or 1) end
	f:SetColor(T.line)
	return f
end

-- Bar texture of the logo look (flat) and a soft light along the top of a bar.
UI.BAR = WHITE
function UI:Gloss(bar)
	local g = bar:CreateTexture(nil, "OVERLAY")
	g:SetTexture(WHITE)
	g:SetPoint("TOPLEFT")
	g:SetPoint("TOPRIGHT")
	g:SetHeight(math.max(1, math.floor((bar:GetHeight() or 8) / 2)))
	if g.SetGradient and CreateColor then
		pcall(g.SetGradient, g, "VERTICAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, 0.14))
	else
		g:SetAlpha(0.08)
	end
	return g
end

-- A round icon button like the menus' (minor 11). parent needs .T (theme) and .art (UI:Art(addon)).
function UI:RoundButton(parent, icon, size, title, tip, onClick)
	return roundButton(parent, icon, size, title, tip, onClick)
end

-- An icon from the art folder, tinted (minor 11): UI:ArtTex(frame, art, name, layer, size, rgba).
function UI:ArtTex(frame, art, name, layer, size, color)
	return artTex(frame, art, name, layer, size, color)
end

-- Money with the game's coin icons (minor 12): "12 [gold] 34 [silver]"; the two largest parts,
-- copper only below one gold. size: icon size in pixels (default 0 = the text height).
function UI:Coins(copper, size)
	copper = math.floor(tonumber(copper) or 0)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local z = size or 0
	local function coin(n, tex) return ("%d|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:2:0|t"):format(n, tex, z, z) end
	local parts = {}
	if g > 0 then parts[#parts + 1] = coin(g, "Gold") end
	if s > 0 or (g > 0 and c > 0) then parts[#parts + 1] = coin(s, "Silver") end
	if g == 0 and (c > 0 or s == 0) then parts[#parts + 1] = coin(c, "Copper") end
	return table.concat(parts, " ")
end

-- The auction house's tabs at the bottom (Blizzard's and LibAHTab's) in the logo look while an
-- addon's own window covers the auction house (minor 13): flat panels with a thin line, the
-- addon's own tab in its accent colour. UI:UnskinAHTabs puts the game's look back.
local tabAlpha, tabSkinned = {}, {}
local tabSkins = setmetatable({}, { __mode = "k" }) -- tab -> our textures (no field on the game's frames)
local function ahTabs()
	local list = {}
	for _, t in ipairs(AuctionHouseFrame and AuctionHouseFrame.Tabs or {}) do list[#list + 1] = t end
	local lib = LibStub("LibAHTab-1-0", true)
	local own = lib and lib.internalState and lib.internalState.Tabs
	for _, t in ipairs(own or {}) do list[#list + 1] = t end
	return list
end
function UI:SkinAHTabs(T, ownTab)
	UI.ahTabOwner = ownTab or true
	for _, tab in ipairs(ahTabs()) do
		local sk = tabSkins[tab]
		if not sk then
			sk = {}
			local function tex(sub)
				local t = tab:CreateTexture(nil, "BACKGROUND", nil, sub)
				t:SetTexture(WHITE)
				sk[#sk + 1] = t
				return t
			end
			sk.bg = tex(-7)
			sk.bg:SetPoint("TOPLEFT", 2, -4)
			sk.bg:SetPoint("BOTTOMRIGHT", -2, 4)
			sk.top = tex(-6)
			sk.top:SetPoint("TOPLEFT", sk.bg, "TOPLEFT")
			sk.top:SetPoint("TOPRIGHT", sk.bg, "TOPRIGHT")
			sk.top:SetHeight(1)
			sk.bottom = tex(-6)
			sk.bottom:SetPoint("BOTTOMLEFT", sk.bg, "BOTTOMLEFT")
			sk.bottom:SetPoint("BOTTOMRIGHT", sk.bg, "BOTTOMRIGHT")
			sk.bottom:SetHeight(1)
			sk.left = tex(-6)
			sk.left:SetPoint("TOPLEFT", sk.bg, "TOPLEFT")
			sk.left:SetPoint("BOTTOMLEFT", sk.bg, "BOTTOMLEFT")
			sk.left:SetWidth(1)
			sk.right = tex(-6)
			sk.right:SetPoint("TOPRIGHT", sk.bg, "TOPRIGHT")
			sk.right:SetPoint("BOTTOMRIGHT", sk.bg, "BOTTOMRIGHT")
			sk.right:SetWidth(1)
			sk.own = {}
			for _, t in ipairs(sk) do sk.own[t] = true end
			tabSkins[tab] = sk
		end
		for _, r in ipairs({ tab:GetRegions() }) do
			if r.GetObjectType and r:GetObjectType() == "Texture" and not sk.own[r] then
				if tabAlpha[r] == nil then tabAlpha[r] = r:GetAlpha() end
				r:SetAlpha(0)
			end
		end
		local on = tab == ownTab
		local bg, edge = on and T.panel or T.bg, on and T.accent or T.line
		sk.bg:SetVertexColor(bg[1], bg[2], bg[3], 1)
		for _, k in ipairs({ "top", "bottom", "left", "right" }) do sk[k]:SetVertexColor(edge[1], edge[2], edge[3], 1) end
		for _, t in ipairs(sk) do t:Show() end
		tabSkinned[tab] = true
	end
end
-- ownTab: only when that addon still owns the look (another addon's window may have taken over)
function UI:UnskinAHTabs(ownTab)
	if ownTab and UI.ahTabOwner ~= ownTab then return end
	UI.ahTabOwner = nil
	for r, a in pairs(tabAlpha) do r:SetAlpha(a) end
	wipe(tabAlpha)
	for tab in pairs(tabSkinned) do
		for _, t in ipairs(tabSkins[tab] or {}) do t:Hide() end
	end
	wipe(tabSkinned)
end

-- A close button of the game (e.g. the auction house's) in the round look of the menus (minor 14).
-- Only its textures change: the click stays the game's own, as closing a panel from addon code
-- taints it (blocked actions on Esc, errors with secret values). UI:UnskinCloseButton undoes it.
local closeSkins = setmetatable({}, { __mode = "k" })
function UI:SkinCloseButton(button, T, art, size)
	if not button then return end
	size = size or 28
	local sk = closeSkins[button]
	if not sk then
		sk = { alpha = {} }
		local f = CreateFrame("Frame", nil, button)
		f:SetSize(size, size)
		f:SetPoint("CENTER")
		f:SetFrameLevel(button:GetFrameLevel() + 1)
		f:EnableMouse(false)
		artTex(f, art, "circle", "BACKGROUND", size, T.well)
		sk.ring = artTex(f, art, "ring", "BORDER", size, T.line)
		sk.ring:SetPoint("CENTER")
		sk.icon = artTex(f, art, "close", "ARTWORK", math.floor(size * 0.55), T.muted)
		sk.icon:SetPoint("CENTER")
		for _, r in ipairs({ f:GetRegions() }) do r:SetPoint("CENTER") end
		sk.frame = f
		button:HookScript("OnEnter", function()
			if not sk.on then return end
			sk.ring:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
			sk.icon:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
		end)
		button:HookScript("OnLeave", function()
			sk.ring:SetVertexColor(T.line[1], T.line[2], T.line[3], 1)
			sk.icon:SetVertexColor(T.muted[1], T.muted[2], T.muted[3], 1)
		end)
		closeSkins[button] = sk
	end
	for _, t in ipairs({ button:GetNormalTexture(), button:GetPushedTexture(), button:GetHighlightTexture(), button:GetDisabledTexture() }) do
		if t then
			if sk.alpha[t] == nil then sk.alpha[t] = t:GetAlpha() end
			t:SetAlpha(0)
		end
	end
	for _, r in ipairs({ button:GetRegions() }) do
		if r.GetObjectType and r:GetObjectType() == "Texture" then
			if sk.alpha[r] == nil then sk.alpha[r] = r:GetAlpha() end
			r:SetAlpha(0)
		end
	end
	sk.on = true
	sk.frame:Show()
end
function UI:UnskinCloseButton(button)
	local sk = button and closeSkins[button]
	if not sk then return end
	for t, a in pairs(sk.alpha) do t:SetAlpha(a) end
	wipe(sk.alpha)
	sk.on = false
	sk.frame:Hide()
end
