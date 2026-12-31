-- BencepoUI-1.0
-- Copyright (c) 2026 Bencepo. All rights reserved.
--
-- Small shared toolkit for the settings windows of Bencepo's addons: a window of its
-- own that can be dragged anywhere and stays open while you play, so every change is
-- seen live. Flat look, one accent colour per addon. Every control reads and writes
-- through get/set functions, so it works with any saved table.
--
--   local win = LibStub("BencepoUI-1.0"):CreateWindow({ name = "MyAddonOptions", title = "MyAddon",
--       addon = "MyAddon", width = 500, height = 400, accent = { 0.3, 0.7, 1, 1 }, db = db, posKey = "optPos" })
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
-- the window follows in height. Open/closed is kept in opts.db.uiSections.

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
-- Minor 20: no new features: section centring runs once per window and frame, dropdowns measure
-- each choice once, UI:Coins shows a minus sign, Window:Header (unused) is gone.
-- Minor 21: opts.addon is required. The plain header of windows without it is gone, and with it
-- opts.hint, opts.noMoreLink, opts.kofiUrl, opts.sectionKey, the checkbox (always a switch now)
-- and the footer buttons. The reload prompt (UI:AskReload) and the colour picker (Window:Swatch)
-- are popups of their own in the look of UI:ShowLink: StaticPopupDialogs and ColorPickerFrame are
-- not touched any more.
-- Minor 22: UI:PickColor(T, title, colour, onChange, onDone, withAlpha, anchor) opens the colour
-- picker for an addon's own colours, with an opacity slider when withAlpha is set; onDone(ok)
-- tells OK from Cancel (Window:Swatch passes it on to its onDone too). UI:AskReload
-- takes the question as an optional second argument (an addon's translated text). A background
-- colour of the window look also colours panels and wells (darker than it). The TrinketDock blue
-- preset is a light silver grey (it was too close to ProcFlare's blue).
-- Minor 23: contrast on a bright background colour: panels and wells taken from it stay dark
-- enough (by relative luminance) for texts, icons and the round buttons' discs. Settings windows
-- (opts.solid) keep the style's own colours completely, frame lines and discs included. With
-- WindowLook's noOpacity there is no "Background colour" (nothing to colour) and a saved one goes.
-- Minor 24: no discs behind the round buttons. Header bars take theme.head instead: the background
-- colour, kept as dark as the panels, so names and icons stay readable on a bright colour (the
-- headers of windows that follow the look get such a bar while a background colour is set).
-- A background colour applies completely live: UI:OnLook(owner, fn) repaints what an addon colours
-- itself (gradients, textures) after every look change; switches and auction house tabs follow.
-- Minor 25: the header with a background colour is a vertical gradient: theme.head (near black)
-- behind the name, the crest and the buttons, then fading into the background colour towards the
-- body, without a hard edge (UI:HeaderShade). The buttons on it keep their normal light colours.
-- Minor 26: UI:SkinCloseButton shows only the X, without a ring: light grey, accent on hover.
-- Minor 27: the header shade lies above the window's backdrop (BACKGROUND sublevel 1; the backdrop's
-- centre is at 0, so at -7 a bright background colour covered it), the logo's glow above the shade.
-- UI:EditMode(frame, o) puts an addon's frame into the game's Edit Mode: a mover with the addon's
-- name, drag, Snap (Edit Mode's grid, the screen, the game's frames and the other addons' ones) and
-- the frame's own size or scale in a small panel on a click. UI:Snap(frame): the same snapping after a
-- drag of the addon's own move mode, also outside Edit Mode.
-- Minor 28: skinned auction house tabs keep their text centred, also on the selected tab (the game
-- moves it down there); UI:AHMovable(db, key) makes the whole auction house movable by its header,
-- one position shared by every addon that registers (the newest save wins).
-- Minor 29: the Edit Mode panel shows choices as dropdown rows above the sliders (o.choices); Window:Dropdown takes a text for a value that matches no item (none).
-- Minor 30: UI:Confirm(T, o), a question with two buttons and an optional edit box in the look of UI:ShowLink (for StaticPopupDialogs of the addons); UI:EditMode handles get h:Refresh() and h.panel is documented.
-- Minor 31: UI:Toast(T, o), a short message that goes by itself (title, lines, icon, sound, click), stacked
-- at a place of each addon's own that Edit Mode moves (UI:ToastAnchor); UI:CloseToast, UI:CloseToasts.
-- Minor 32: errors of the addon's own files kept with their count and the addon's last steps
-- (UI:CatchErrors, UI:Trail, UI:Errors, UI:ClearErrors, UI:ErrorReport), also through BugGrabber;
-- UI:WhatsNewDue; settings strings (UI:Export, UI:Import, UI:SettingsPick, UI:SettingsApply,
-- UI:SettingsDiff). The auction house no longer snaps after a drag (UI:AHMovable).
-- Minor 33: UI:Register(addon, o) wires an addon into the shared windows: the "Report a bug" window
-- (UI:ShowBugReport) with a toast once per new error, "What's new" after an update (UI:ShowWhatsNew,
-- lines from the addon's generated WhatsNew.lua), settings strings with a preview (UI:ShowExport,
-- UI:ShowImport), the import offer on new characters and one shared queue for these popups.
-- Settings windows with tabs (opts.tabs: centred header with the logo next to the name, round
-- buttons, a tab bar, win:Tab, win:Footer); clicks on the controls are noted as steps (UI:Trail).
-- Minor 34: pages inside a long tab (tab:SubTabs): a small centred pill switch under the tab bar,
-- the selected page in the accent colour; sections go into a page as into a tab (page:Section,
-- tab:Page(key) then win:Section). The last page per tab is kept in opts.db.uiPage[tabKey]. Each page
-- counts on its own for the window's height, so a split tab no longer makes the window tall.
-- win:SelectPage(tabKey, pageKey), win:ShowSection(key) (the tab and page of a section, scrolled to it).
-- Minor 35: the round buttons left of a header's logo keep at least 14 px from it (crest, compact and
-- tab headers): set further left, then smaller (never under a minimum), and only when even that does
-- not fit, the window grows on both sides alike, so the logo and the name stay centred. The close
-- button takes the same size as the buttons on the left. Measured again when the window is shown or
-- changes its width (a long addon name, a wider tab bar).
-- Minor 36 (fixes only): a popup of the queue opened again by its own button no longer blocks the
-- queue; Cancel in the background and accent colour picker restores "none" instead of saving the
-- style's colour; UI:SettingsApply fills existing tables in place (controls keep working after an
-- import without a reload); a toast anchor moves to its saved place when the addon's table comes later
-- than its first toast; the version is not shown twice under a window's name; auction house tab names
-- are not cut at a small window scale.
-- Minor 37: the size of the auction house window (UI:AHGrip, UI:AHScaleShare, UI:AHScaleHold): one
-- grip and one size for every addon with a tab there.
-- Minor 38: the pill switch of tab:SubTabs reads better: larger text and icons, the other pages in the
-- text colour (was muted), no shadow behind the dark text on the accent pill (it looked blurred).
-- The same on the main buttons (footer, shared windows).

local UI = LibStub:NewLibrary("BencepoUI-1.0", 38)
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
-- owner -> function(owner): repaints of colours set by hand (UI:OnLook), run after a look change
local onLook = setmetatable({}, { __mode = "k" })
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
			local e = solid and border.base or border -- a settings window: the style's own line
			f:SetBackdropBorderColor(e[1], e[2], e[3], off and 0 or (border[4] or 1))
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

-- Paints f in a theme colour (a: its own alpha) and keeps it for repaints after a look change.
local function paint(f, c, a, border)
	local solid = solidOf(f)
	setBg(f, c, a, solid, border)
	remember(f, c, a, solid, border)
end

local function flat(f, bg, border)
	f:SetBackdrop(BACKDROP)
	paint(f, bg, nil, border)
end

-- The frame line of a flat control turns to the accent colour while the mouse is over it.
local function hoverBorder(b, T)
	b:SetScript("OnEnter", function() b:SetBackdropBorderColor(T.accent[1], T.accent[2], T.accent[3], 1) end)
	b:SetScript("OnLeave", function() b:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1) end)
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

-- minor 33: a click on a control is one of the addon's steps (UI:Trail) for the bug report
local function trailStep(f, what)
	local w = f and (f.win or f)
	local a = w and w.opts and w.opts.addon
	if a and what and UI.Trail then UI:Trail(a, "Settings: " .. tostring(what)) end
end


-- Popups (minor 21: the link, the reload prompt, the colour picker): a dark box with an accent line
-- along the top, a title and a close button; Escape closes them. One frame of each, made on first
-- use and shared by all windows; dress() paints it in the theme of the window that opens it.
local function popup(name, w, h)
	local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	f:SetSize(w, h)
	f:SetFrameStrata("FULLSCREEN_DIALOG")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
	f:EnableMouse(true)
	f:SetBackdrop(BACKDROP)
	tinsert(UISpecialFrames, name)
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
	f.buttons = {}
	f.bencepoSolid = true
	f:Hide()
	return f
end

local function dress(f, T, title)
	f.T = T
	paint(f, T.bg, nil, T.line)
	paint(f.close, T.panel, nil, T.line)
	if f.well then paint(f.well, T.well, nil, T.line) end
	for _, b in ipairs(f.buttons) do paint(b, T.panel, nil, T.line) end
	f.top:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
	f.title:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	f.title:SetText(title or "")
end

-- A text button of a popup; its frame line turns to the accent colour under the mouse.
local function popupButton(f, text, width, onClick)
	local b = CreateFrame("Button", nil, f, "BackdropTemplate")
	b:SetSize(width, 22)
	b:SetBackdrop(BACKDROP)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("CENTER")
	b:SetFontString(fs)
	b:SetText(text)
	local need = math.ceil((fs:GetStringWidth() or 0) + 16)
	if need > width then b:SetWidth(need) end
	b:SetScript("OnClick", onClick)
	b:SetScript("OnEnter", function() local c = f.T.accent b:SetBackdropBorderColor(c[1], c[2], c[3], 1) end)
	b:SetScript("OnLeave", function() local c = f.T.line b:SetBackdropBorderColor(c[1], c[2], c[3], 1) end)
	f.buttons[#f.buttons + 1] = b
	return b
end

-- Popup with a link selected for Ctrl+C (addons cannot open a browser).
local linkPopup
function UI:ShowLink(T, title, url, note)
	T = T or BASE
	local f = linkPopup
	if not f then
		f = popup("BencepoUILinkPopup", 420, 96)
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
		linkPopup = f
	end
	dress(f, T, title)
	f.note:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	f.note:SetText(note or "Copy with Ctrl+C.")
	f.url = url
	f:Show()
	f.eb:SetText(url)
	f.eb:SetFocus()
	f.eb:HighlightText()
end

-- The theme of the window shown last: popups opened without one (UI:AskReload()) use it.
local shownT

-- opts: addon (required: the folder name, for the crest header and the art), name (global frame
-- name, for Escape), title, subtitle, width, height, accent, theme (colours as BASE), db and posKey
-- (where the window's position is kept), bugUrl ("Report a bug" in the header), compact, logo,
-- solid, onShow, onHide.
function UI:CreateWindow(opts)
	if type(opts.addon) ~= "string" then error("BencepoUI: CreateWindow needs opts.addon", 2) end
	local T = {}
	for k, v in pairs(BASE) do T[k] = (opts.theme and opts.theme[k]) or v end
	if opts.accent then T.accent = opts.accent end
	-- a settings window keeps the style's own colours completely (minor 23): copies of bg, panel
	-- and well, so nothing in it (frame lines, discs, knobs) takes the window look's colour
	if opts.solid then
		for _, k in ipairs({ "bg", "panel", "well" }) do
			local c = T[k]
			local b = c.base or c
			T[k] = { b[1], b[2], b[3], c[4] }
		end
	end

	local win = CreateFrame("Frame", opts.name, UIParent, "BackdropTemplate")
	for k, f in pairs(Window) do win[k] = f end
	win.T, win.refreshers, win.opts, win.sections = T, {}, opts, {}
	win:SetSize(opts.width or 500, opts.height or 400)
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

	win.art = "Interface\\AddOns\\" .. opts.addon .. "\\Libs\\BencepoUI\\art\\"
	if opts.tabs then win:TabHeader(opts) elseif opts.compact then win:CompactHeader(opts) else win:CrestHeader(opts) end

	win:SetScript("OnShow", function(f)
		shownT = T
		if f.headFit then f.headFit() end -- minor 35: the name's width is sure once the font is loaded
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

-- A round button with an icon (crest header): thin ring, icon; accent on hover. No disc (minor 24):
-- it sits on a header that stays dark (theme.head), so the icon needs no backing.
local function roundButton(win, icon, size, title, tip, onClick)
	local T, art = win.T, win.art
	local b = CreateFrame("Button", nil, win)
	b:SetSize(size, size)
	local ring = artTex(b, art, "ring", "BORDER", size, T.line)
	local ic = artTex(b, art, icon, "ARTWORK", math.floor(size * 0.55), T.muted)
	ic:SetPoint("CENTER")
	-- minor 35: a header may make it smaller to keep its distance from the logo
	function b.Resize(_, s)
		b:SetSize(s, s)
		ring:SetSize(s, s)
		ic:SetSize(math.floor(s * 0.55), math.floor(s * 0.55))
	end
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

-- A vertical fade of colour c on texture t: alpha aTop at the top, aBottom at the bottom.
local function vfade(t, c, aTop, aBottom)
	t:SetTexture(WHITE)
	t:SetVertexColor(1, 1, 1, 1)
	if t.SetGradient and CreateColor then
		local ok = pcall(t.SetGradient, t, "VERTICAL", CreateColor(c[1], c[2], c[3], aBottom), CreateColor(c[1], c[2], c[3], aTop))
		if ok then return end
	end
	if t.SetGradientAlpha then
		t:SetGradientAlpha("VERTICAL", c[1], c[2], c[3], aBottom, c[1], c[2], c[3], aTop)
	else
		t:SetVertexColor(c[1], c[2], c[3], (aTop + aBottom) / 2)
	end
end

-- True while the window look of theme has a background colour of the player's own.
local function ownBg(theme)
	local look = type(theme) == "table" and theme.look
	return type(look) == "table" and type(look.bg) == "table" and type(theme.head) == "table"
end

-- Header shade (minor 25): theme.head (near black with a background colour of the player's own) from
-- the top of frame down to o.dark px, then fading out over o.soft px into what lies below (the window's
-- own colour), so there is no hard edge. o.alpha(): its opacity, 0 hides it (default: 1 while a
-- background colour is set, else 0). o.inset: distance from the frame's sides and top (default 0);
-- o.sublevel: of the BACKGROUND layer (default 1: a backdrop's centre lies at 0 and would cover it,
-- minor 27). Repainted after every look change. Returns the dark and the fading texture.
function UI:HeaderShade(frame, theme, o)
	o = o or {}
	local inset, sub = o.inset or 0, o.sublevel or 1
	local dark = frame:CreateTexture(nil, "BACKGROUND", nil, sub)
	dark:SetPoint("TOPLEFT", inset, -inset)
	dark:SetPoint("TOPRIGHT", -inset, -inset)
	dark:SetHeight(o.dark or 40)
	local soft = frame:CreateTexture(nil, "BACKGROUND", nil, sub)
	soft:SetPoint("TOPLEFT", dark, "BOTTOMLEFT")
	soft:SetPoint("TOPRIGHT", dark, "BOTTOMRIGHT")
	soft:SetHeight(o.soft or 32)
	UI:OnLook(dark, function()
		local a = o.alpha and o.alpha() or (ownBg(theme) and 1 or 0)
		local c = theme.head or { 0, 0, 0 }
		dark:SetColorTexture(c[1], c[2], c[3], a)
		vfade(soft, c, a, 0)
	end)
	return dark, soft
end

-- The header shade of a window that follows the window look (minor 24, a gradient since minor 25),
-- shown while a background colour is set, with the window's opacity. Settings windows keep their look.
local function headBar(win, height, soft)
	local theme = win.opts and win.opts.theme
	if win.bencepoSolid or type(theme) ~= "table" then return end
	win.headBar, win.headFade = UI:HeaderShade(win, theme, { dark = height, soft = soft, inset = 1,
		alpha = function() return ownBg(theme) and alphaOf(win.T.bg) or 0 end })
end

-- Minor 35: the round buttons in a header's top left corner keep at least HEAD_GAP px from the logo.
-- list: the buttons from left to right; close: the close button (same size, top right). o: y (their
-- centre below the top), size/step/margin (normal), minSize/minStep/minMargin (the least they may take),
-- crest() (from the window's centre to the logo's left edge), right() (what the right half needs from
-- the centre: name, gap and close button), closeMargin. Placed from the left edge with the normal
-- margin and step if they fit, else closer to the edge and smaller; if even the least does not fit,
-- the window grows (both halves alike: the logo and the name stay centred). Runs again on every width
-- change and when the window is shown (win.headFit).
local HEAD_GAP = 14
local function fitHeadButtons(win, list, close, o)
	local function layout()
		local n = #list
		if n == 0 or win.headFitting then return end
		local W = win:GetWidth() or 0
		if W <= 0 then return end
		local crest = o.crest()
		local need = math.ceil(2 * math.max(crest + HEAD_GAP + o.minMargin + n * o.minSize + (n - 1) * o.minStep, o.right()))
		if W < need then
			win.headFitting = true
			win:SetWidth(need)
			win.headFitting = nil
			W = need
			if win.tabs and UI.layoutTabBar then UI.layoutTabBar(win) end
		end
		local room = W / 2 - crest - HEAD_GAP -- from the window's left edge to the gap before the logo
		local size, step, margin = o.size, o.step, o.margin
		if margin + n * size + (n - 1) * step > room then
			margin, step = o.minMargin, o.minStep
			if margin + n * size + (n - 1) * step > room then
				size = math.max(o.minSize, math.floor((room - margin - (n - 1) * step) / n))
			end
		end
		local x = margin
		for _, b in ipairs(list) do
			b:Resize(size)
			b:ClearAllPoints()
			b:SetPoint("LEFT", win, "TOPLEFT", x, o.y)
			x = x + size + step
		end
		if close then
			close:Resize(size)
			close:ClearAllPoints()
			close:SetPoint("RIGHT", win, "TOPRIGHT", -o.closeMargin, o.y)
		end
		win.headButtonSize = size
	end
	win:HookScript("OnSizeChanged", layout)
	win.headFit = layout
	layout()
end
UI.HEAD_GAP = HEAD_GAP

-- Crest header (minor 8): the logo large in the middle with a soft glow, the name in Cinzel under
-- it, the version below; Report a bug, Ko-fi and the website as round buttons top left, close top
-- right; a gold line with a diamond under it all. The content starts at win.contentTop.
function Window:CrestHeader(opts)
	local T, art = self.T, self.art
	local glow = artTex(self, art, "glow", "BACKGROUND", 128, { T.accent[1], T.accent[2], T.accent[3], 0.35 })
	glow:SetDrawLayer("BACKGROUND", 2) -- above the header shade (sublevel 1)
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
	left:SetTexture(WHITE)
	left:SetSize(w, 1)
	left:SetPoint("TOPRIGHT", self, "TOP", -9, y)
	fade(left, T.accent, 0, 0.6)
	local right = self:CreateTexture(nil, "ARTWORK")
	right:SetTexture(WHITE)
	right:SetSize(w, 1)
	right:SetPoint("TOPLEFT", self, "TOP", 9, y)
	fade(right, T.accent, 0.6, 0)
	local gem = self:CreateTexture(nil, "ARTWORK")
	gem:SetTexture(WHITE)
	gem:SetSize(6, 6)
	gem:SetPoint("CENTER", self, "TOP", 0, y)
	gem:SetRotation(math.rad(45))
	gem:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
	self.contentTop = y - 12
	headBar(self, -y - 1, 36)

	local list = {}
	if opts.bugUrl then
		list[#list + 1] = roundButton(self, "bug", 32, "Report a bug", "Shows the link to the bug reports and what to copy into them.", function()
			if UI.reg and UI.reg[opts.addon] then return UI:ShowBugReport(opts.addon) end
			UI:ShowLink(T, "Report a bug", opts.bugUrl, "Copy with Ctrl+C. No GitHub account? Comment on CurseForge.")
		end)
	end
	list[#list + 1] = roundButton(self, "kofi", 32, "Support on Ko-fi", "Shows the link to Bencepo's Ko-fi page to copy. Thank you!", function()
		UI:ShowLink(T, "Support on Ko-fi", KOFI_URL, "Copy with Ctrl+C. Every coffee keeps the addons going.")
	end)
	list[#list + 1] = roundButton(self, "compass", 32, "More from Bencepo", "Shows the link to all Bencepo addons to copy.", function()
		UI:ShowLink(T, "More from Bencepo", SITE_URL, "Copy with Ctrl+C. All Bencepo addons in one place.")
	end)
	local close = roundButton(self, "close", 32, CLOSE or "Close", nil, function() self:Hide() end)
	close:SetPoint("RIGHT", self, "TOPRIGHT", -14, -30)
	-- minor 35: the logo (64 px, centred) is the crest; the name sits below the buttons
	fitHeadButtons(self, list, close, { y = -30, size = 32, step = 6, margin = 14, minSize = 24, minStep = 4,
		minMargin = 8, closeMargin = 14, crest = function() return 32 end,
		right = function() return 32 + HEAD_GAP + 14 + 32 end })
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
	glow:SetDrawLayer("BACKGROUND", 2) -- above the header shade (sublevel 1)
	glow:SetPoint("CENTER", logo, "CENTER")
	self.headTitle = title
	local close = roundButton(self, "close", 22, CLOSE or "Close", nil, function() self:Hide() end)
	close:SetPoint("RIGHT", self, "TOPRIGHT", -9, -h / 2)
	self.headClose = close
	-- minor 33: settings windows (opts.bugUrl) get Report a bug and What's new on the left
	if opts.bugUrl then
		local addon = opts.addon
		local list = {}
		list[1] = roundButton(self, "bug", 22, "Report a bug", "Shows the link to the bug reports and what to copy into them.", function()
			if UI.reg and UI.reg[addon] then return UI:ShowBugReport(addon) end
			UI:ShowLink(T, "Report a bug", opts.bugUrl, "Copy with Ctrl+C. No GitHub account? Comment on CurseForge.")
		end)
		local r = UI.reg and UI.reg[addon]
		if r and r.whatsNew then
			list[2] = roundButton(self, "sparkle", 22, "What's new", "The changes of this version.", function()
				UI:ShowWhatsNew(addon)
			end)
		end
		-- minor 35: at least HEAD_GAP from the logo (left of the name, both centred together)
		local half = (logoSize + 8) / 2
		fitHeadButtons(self, list, close, { y = -h / 2, size = 22, step = 6, margin = 9, minSize = 18, minStep = 4,
			minMargin = 6, closeMargin = 9,
			crest = function() return (title:GetStringWidth() or 0) / 2 - half + 8 + logoSize end,
			right = function() return half + (title:GetStringWidth() or 0) / 2 + HEAD_GAP + 9 + 22 end })
	end
	local line = self:CreateTexture(nil, "ARTWORK")
	line:SetTexture(WHITE)
	line:SetHeight(1)
	line:SetPoint("TOPLEFT", 1, -h)
	line:SetPoint("TOPRIGHT", -1, -h)
	fade(line, T.accent, 0.7, 0.05)
	headBar(self, h - 1, 24)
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

-- A tile: icon (an art icon name) over a short label, for lists and tools. Returns the button.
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
	local ic = artTex(b, art, icon, "ARTWORK", 20, T.accent)
	ic:SetPoint("CENTER", 0, 8 + lift)
	fs:SetPoint("TOP", ic, "BOTTOM", 0, -5)
	b.icon = ic
	b:SetFontString(fs)
	b:SetScript("OnClick", function()
		trailStep(self, label)
		onClick()
		self:Refresh()
	end)
	hoverBorder(b, T)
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

-- A switch: accent track and dark knob when on.
function Window:Check(x, y, label, tip, get, set)
	local T, art = self.T, artOf(self)
	local b = CreateFrame("Button", nil, self)
	b:SetSize(32, 16)
	b:SetPoint("TOPLEFT", x, y)
	local track = artTex(b, art, "pill", "BACKGROUND")
	track:SetAllPoints()
	local knob = artTex(b, art, "circle", "ARTWORK", 12)
	local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:SetPoint("LEFT", b, "RIGHT", 8, 0)
	fs:SetText(label)
	b.label = fs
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
	b:SetScript("OnClick", function()
		trailStep(self, label .. (get() and " off" or " on"))
		changed(self, set, not get())
	end)
	onLook[b] = paint -- the knob is in the background colour
	b:SetScript("OnEnter", function() hover = true; paint() end)
	b:SetScript("OnLeave", function() hover = false; paint() end)
	tooltip(b, label, tip)
	self:OnRefresh(paint)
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
		trailStep(self, text)
		onClick()
		self:Refresh()
	end)
	hoverBorder(b, T)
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
-- none: the text shown when get() matches no item (e.g. "Custom"; default empty).
function Window:Dropdown(x, y, label, width, items, get, set, tip, none)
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
	local chev = artTex(b, artOf(self), "chevron_down", "ARTWORK", 12, T.muted)
	chev:SetPoint("RIGHT", -7, 0)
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
					trailStep(list.win, (list.label or "") .. ": " .. tostring(row.fs:GetText()))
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
		list.owner, list.set, list.win, list.label = b, set, self, label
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
	hoverBorder(b, T)
	tooltip(b, label, tip)
	-- the box grows to the longest choice, so the chosen one is never cut off; each text is
	-- measured once (a refresh follows every change in the window, sound lists can be long)
	local widest, measured = 0, {}
	self:OnRefresh(function()
		local cur, text = get(), none or ""
		for _, it in ipairs(getItems()) do
			if it[2] ~= nil and not measured[it[2]] then
				measured[it[2]] = true
				fs:SetText(it[2])
				widest = math.max(widest, fs:GetStringWidth() or 0)
			end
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

local SECTION_HEAD, SECTION_GAP = 24, 4

local function sectionStore(win)
	local o = win.opts
	if not o.db then return nil end
	if type(o.db.uiSections) ~= "table" then o.db.uiSections = {} end
	return o.db.uiSections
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

-- One centring pass per window a frame later, however often the layout ran in between (building
-- a window lays it out once per section).
local centring = setmetatable({}, { __mode = "k" })
local function centreLater(win)
	if centring[win] or not (C_Timer and C_Timer.After) then return end
	centring[win] = true
	C_Timer.After(0, function()
		centring[win] = nil
		for _, sec in ipairs(win.sections) do centreSection(sec) end
	end)
end

local function layoutSections(win)
	if win.tabs then return UI.layoutTabs(win) end
	local y = win.contentTop - (win.banner and (win.banner.h + SECTION_GAP) or 0)
	local w = win:GetWidth()
	for _, sec in ipairs(win.sections) do
		sec.head:ClearAllPoints()
		sec.head:SetPoint("TOPLEFT", win, "TOPLEFT", 12, y)
		sec.head:SetWidth(w - 24)
		y = y - SECTION_HEAD - 6
		sec.chevron:SetTexture(win.art .. (sec.open and "chevron_down" or "chevron_right"))
		sec:SetShown(sec.open)
		if sec.open then
			sec:ClearAllPoints()
			sec:SetPoint("TOPLEFT", win, "TOPLEFT", 0, y)
			sec:SetSize(w, sec.h)
			y = y - sec.h
		end
		y = y - SECTION_GAP
	end
	centreLater(win)
	win:SetHeight(-y + 8)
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
	if self.tabs then return UI.tabBanner(self, height) end
	local win, T = self, self.T
	local b = CreateFrame("Frame", nil, win, "BackdropTemplate")
	adopt(b, win)
	b.h = height
	-- no box: the tiles and cards inside make the shape
	flat(b, T.bg, T.bg)
	local top = win.contentTop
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
	if self.tabs then return UI.tabSection(self, key, title, height) end
	local win, T = self, self.T
	local store = sectionStore(win)
	if store and store[key] ~= nil then open = store[key] end

	local sec = CreateFrame("Frame", nil, win)
	adopt(sec, win)
	sec.h, sec.open = height, open and true or false

	local head = CreateFrame("Button", nil, win, "BackdropTemplate")
	-- icon and title centred in the bar (minor 10), the title in the text colour, a chevron
	head:SetHeight(SECTION_HEAD + 6)
	flat(head, T.panel, T.line)
	local fs = head:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	fs:SetPoint("CENTER", head, "CENTER", icon and 12 or 0, 0)
	fs:SetTextColor(T.text[1], T.text[2], T.text[3])
	fs:SetText(title)
	if icon then
		local ic = artTex(head, win.art, icon, "ARTWORK", 16, T.accent)
		ic:SetPoint("RIGHT", fs, "LEFT", -8, 0)
	end
	sec.chevron = artTex(head, win.art, "chevron_right", "ARTWORK", 14, T.muted)
	sec.chevron:SetPoint("RIGHT", -10, 0)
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
	hoverBorder(head, T)
	sec.head = head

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
-- With a background colour of the player's own, panels and wells (lists, header bars) take it too,
-- darker than the frame (minor 22). On a bright colour they are darkened further until their
-- relative luminance (minor 23; gamma 2.2) is at most MAX_Y: on a panel the muted texts and icons
-- keep 3:1 and the texts 7:1, on a well (fields, the round buttons' discs) the muted ones 4.5:1.
-- theme.head (minor 24), for header bars: the background colour itself, near black since minor 25
-- (relative luminance at most 0.01), so the name, the crest and the icons on it (Menu, Close, gear)
-- keep their normal light colours at 4.5:1 or more.
local DERIVED = { panel = 0.7, well = 0.35, head = 1 }
local MAX_Y = { panel = 0.06, well = 0.024, head = 0.01 }
local function luminance(r, g, b)
	return 0.2126 * r ^ 2.2 + 0.7152 * g ^ 2.2 + 0.0722 * b ^ 2.2
end
local function derive(bg, f, maxY)
	local r, g, b = (tonumber(bg[1]) or 0) * f, (tonumber(bg[2]) or 0) * f, (tonumber(bg[3]) or 0) * f
	r, g, b = math.min(math.max(r, 0), 1), math.min(math.max(g, 0), 1), math.min(math.max(b, 0), 1)
	local y = luminance(r, g, b)
	if y > maxY then
		local k = (maxY / y) ^ (1 / 2.2)
		r, g, b = r * k, g * k, b * k
	end
	return r, g, b
end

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
	for _, k in ipairs({ "bg", "accent", "panel", "well" }) do
		local c = theme[k]
		if c and not base[k] then base[k] = { c[1], c[2], c[3] } end
	end
	if type(theme.head) ~= "table" and base.bg then theme.head = { base.bg[1], base.bg[2], base.bg[3], 1 } end
	if theme.head and not base.head then base.head = { base.bg[1], base.bg[2], base.bg[3] } end
	lookBase[look] = lookBase[look] or base
	local op = tonumber(look.opacity) or 1
	for _, k in ipairs(FADING) do
		if type(theme[k]) == "table" then theme[k].op = op end
	end
	-- look.noBg: the window background off (panels and wells keep the opacity)
	if look.noBg and type(theme.bg) == "table" then theme.bg.op = 0 end
	-- c.base: settings windows (solid) keep the style's own colours
	for _, k in ipairs(FADING) do
		if type(theme[k]) == "table" and base[k] then theme[k].base = base[k] end
	end
	for _, k in ipairs({ "bg", "accent" }) do
		local c, want = theme[k], look[k] or base[k]
		if type(c) == "table" and type(want) == "table" then c[1], c[2], c[3] = want[1], want[2], want[3] end
	end
	local bg = type(look.bg) == "table" and look.bg or nil
	for k, f in pairs(DERIVED) do
		local c, b = theme[k], base[k]
		if type(c) == "table" and b then
			if bg then c[1], c[2], c[3] = derive(bg, f, MAX_Y[k]) else c[1], c[2], c[3] = b[1], b[2], b[3] end
		end
	end
	looks[theme] = true
	return theme
end

-- Repaints every remembered background (after a look change).
function UI:Repaint()
	for f, p in pairs(painted) do setBg(f, p[1], p[2], p[3], p[4]) end
	for o, fn in pairs(onLook) do fn(o) end
end

-- owner (a frame or texture) is painted by fn(owner) now and again after every change of the window
-- look (minor 24): for the colours an addon sets itself from a theme (gradients, textures), so a
-- background colour applies at once everywhere.
function UI:OnLook(owner, fn)
	onLook[owner] = fn
	fn(owner)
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
function UI:Paint(f, c, a, border) paint(f, c, a, border) end

-- Colour picker (minor 21), a popup in the look of UI:ShowLink instead of the game's: presets and
-- a hex field, with withAlpha (minor 22) also an opacity slider. onChange(r, g, b, a) runs on every
-- pick, so the change shows live, and with the old colour when the picker closes without OK
-- (Cancel, close, Escape); onDone(ok) after it closed, ok true after OK. a is nil without withAlpha.
local PRESETS = { -- the logo accents of the Bencepo addons and a silver grey, then the style backgrounds
	{ 0.878, 0.706, 0.353 }, -- VendorFloor gold
	{ 0.804, 0.471, 0.282 }, -- VendorFloor copper
	{ 1.000, 0.550, 0.100 }, -- SwingCast orange
	{ 0.898, 0.224, 0.176 }, -- SpikeSpotter red
	{ 0.640, 0.208, 0.933 }, -- TransmogSweep purple
	{ 0.310, 0.700, 1.000 }, -- ProcFlare blue
	{ 0.780, 0.800, 0.820 }, -- light silver grey
	{ 0.118, 0.784, 0.235 }, -- ProfCD and StatTrim green
	{ 0.498, 0.749, 0.247 }, -- Bonanza green
	{ 0.949, 0.918, 0.847 }, -- logo text
	{ 0.067, 0.055, 0.043 }, -- logo background
	{ 0.118, 0.098, 0.071 }, -- logo panel
	{ 0.059, 0.075, 0.094 }, -- slate background
	{ 0.110, 0.137, 0.173 }, -- slate panel
	{ 0.071, 0.071, 0.071 }, -- graphite background
	{ 0.125, 0.125, 0.125 }, -- graphite panel
}

local function toHex(r, g, b)
	return ("%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- "#a335ee" or "a335ee" -> r, g, b (0..1); nil for anything else.
local function fromHex(text)
	local h = tostring(text or ""):match("^%s*#?(%x%x%x%x%x%x)%s*$")
	if not h then return nil end
	return tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
end

local picker
local function makePicker()
	local f = popup("BencepoUIColorPicker", 262, 170)
	-- frame line of a preset: accent under the mouse, the text colour on the colour picked
	local function edge(s)
		local c = (s.hover and f.T.accent) or (s.hex == f.hex and f.T.text) or f.T.line
		s:SetBackdropBorderColor(c[1], c[2], c[3], 1)
	end
	local function alpha() return f.alphaOn and f.a or nil end -- nil without withAlpha
	-- shows r, g, b as the new colour; typed: it came from the hex field, which keeps its text
	function f.show(r, g, b, typed)
		f.cur, f.hex = { r, g, b }, toHex(r, g, b)
		f.new:SetColorTexture(r, g, b, alpha() or 1)
		if not typed then f.eb:SetText(f.hex) end
		for _, s in ipairs(f.presets) do edge(s) end
	end
	function f.pick(r, g, b, typed)
		f.show(r, g, b, typed)
		f.changed = true
		if f.onChange then f.onChange(r, g, b, alpha()) end
	end
	f.presets = {}
	for i, c in ipairs(PRESETS) do
		local s = CreateFrame("Button", nil, f, "BackdropTemplate")
		s:SetSize(24, 24)
		s:SetPoint("TOPLEFT", 14 + ((i - 1) % 8) * 30, -36 - math.floor((i - 1) / 8) * 30)
		s:SetBackdrop(BACKDROP)
		s:SetBackdropColor(c[1], c[2], c[3], 1)
		s.hex = toHex(c[1], c[2], c[3])
		s:SetScript("OnClick", function() f.pick(c[1], c[2], c[3]) end)
		s:SetScript("OnEnter", function() s.hover = true edge(s) end)
		s:SetScript("OnLeave", function() s.hover = nil edge(s) end)
		f.presets[i] = s
	end
	-- the hex field: a valid colour applies while typing, Enter takes it like OK
	f.well = CreateFrame("Frame", nil, f, "BackdropTemplate")
	f.well:SetSize(96, 24)
	f.well:SetPoint("TOPLEFT", 14, -102)
	f.well:SetBackdrop(BACKDROP)
	f.sharp = f.well:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.sharp:SetPoint("LEFT", 7, 0)
	f.sharp:SetText("#")
	local eb = CreateFrame("EditBox", nil, f.well)
	eb:SetPoint("TOPLEFT", 18, 0)
	eb:SetPoint("BOTTOMRIGHT", -6, 0)
	eb:SetFontObject(GameFontHighlight)
	eb:SetAutoFocus(false)
	eb:SetMaxLetters(7)
	eb:SetScript("OnTextChanged", function(self, userInput)
		if not userInput then return end
		local r, g, b = fromHex(self:GetText())
		if r then f.pick(r, g, b, true) end
	end)
	eb:SetScript("OnEnterPressed", function(self)
		local r, g, b = fromHex(self:GetText())
		if not r then self:SetText(f.hex) self:ClearFocus() return end
		if toHex(r, g, b) ~= f.hex then f.pick(r, g, b, true) end
		f.ok = true
		f:Hide()
	end)
	eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	eb:SetScript("OnEscapePressed", function() f:Hide() end)
	f.eb = eb
	-- old colour left, new colour right
	f.preview = CreateFrame("Frame", nil, f, "BackdropTemplate")
	f.preview:SetSize(72, 24)
	f.preview:SetPoint("LEFT", f.well, "RIGHT", 10, 0)
	f.preview:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
	f.old = f.preview:CreateTexture(nil, "ARTWORK")
	f.old:SetPoint("TOPLEFT", 1, -1)
	f.old:SetPoint("BOTTOMRIGHT", f.preview, "BOTTOM", 0, 1)
	f.new = f.preview:CreateTexture(nil, "ARTWORK")
	f.new:SetPoint("TOPLEFT", f.preview, "TOP", 0, -1)
	f.new:SetPoint("BOTTOMRIGHT", -1, 1)
	-- opacity (withAlpha only): 0 to 100 %, in steps of 5
	local row = CreateFrame("Frame", nil, f)
	row:SetSize(234, 20)
	row:SetPoint("TOPLEFT", 14, -136)
	f.alphaRow = row
	f.alphaLabel = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.alphaLabel:SetPoint("LEFT", 0, 0)
	f.alphaLabel:SetText(OPACITY or "Opacity")
	local sl = CreateFrame("Slider", nil, row, "BackdropTemplate")
	sl:SetOrientation("HORIZONTAL")
	sl:SetSize(110, 8)
	sl:SetPoint("LEFT", 70, 0)
	sl:SetBackdrop(BACKDROP)
	sl:SetThumbTexture(WHITE)
	sl:GetThumbTexture():SetSize(8, 16)
	sl:SetMinMaxValues(0, 100)
	sl:SetValueStep(5)
	sl:SetObeyStepOnDrag(true)
	sl:SetHitRectInsets(-4, -4, -6, -6)
	f.alphaValue = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.alphaValue:SetPoint("LEFT", sl, "RIGHT", 10, 0)
	sl:SetScript("OnValueChanged", function(_, v)
		v = math.floor(v / 5 + 0.5) * 5
		f.alphaValue:SetText(v .. " %")
		if f.syncing or not f.alphaOn or v == math.floor(f.a * 100 + 0.5) then return end
		f.a = v / 100
		local c = f.cur
		f.new:SetColorTexture(c[1], c[2], c[3], f.a)
		f.changed = true
		if f.onChange then f.onChange(c[1], c[2], c[3], f.a) end
	end)
	f.slider = sl
	local cancel = popupButton(f, CANCEL or "Cancel", 80, function() f:Hide() end)
	cancel:SetPoint("BOTTOMRIGHT", -14, 12)
	local ok = popupButton(f, OKAY or "OK", 80, function() f.ok = true f:Hide() end)
	ok:SetPoint("RIGHT", cancel, "LEFT", -8, 0)
	f.cancelButton, f.okButton = cancel, ok
	-- every way out but OK puts the old colour back
	f:SetScript("OnHide", function()
		local change, done, was = f.onChange, f.onDone, f.was
		f.onChange, f.onDone = nil, nil
		if not f.ok and f.changed and change then change(was[1], was[2], was[3], f.alphaOn and was[4] or nil) end
		if done then done(f.ok and true or false) end
	end)
	return f
end

-- T: theme of the window; title: the swatch's name; c: the colour now ({ r, g, b }, with withAlpha
-- { r, g, b, a }); anchor: the swatch, the picker opens below it.
local function pickColor(T, title, c, onChange, onDone, anchor, withAlpha)
	local f = picker or makePicker()
	picker = f
	if f:IsShown() then f:Hide() end -- one open for another swatch is cancelled
	f.ok, f.changed = false, false
	f.was = { tonumber(c and c[1]) or 1, tonumber(c and c[2]) or 1, tonumber(c and c[3]) or 1,
		math.min(math.max(tonumber(c and c[4]) or 1, 0), 1) }
	f.alphaOn, f.a = withAlpha and true or false, f.was[4]
	f.onChange, f.onDone = onChange, onDone
	dress(f, T, title)
	f:SetHeight(withAlpha and 200 or 170)
	f.alphaRow:SetShown(f.alphaOn)
	f.alphaLabel:SetTextColor(T.text[1], T.text[2], T.text[3])
	paint(f.slider, T.well, nil, T.line)
	f.slider:GetThumbTexture():SetVertexColor(T.accent[1], T.accent[2], T.accent[3])
	f.syncing = true
	f.slider:SetValue(math.floor(f.a * 100 + 0.5))
	f.syncing = false
	f.alphaValue:SetText(math.floor(f.a * 100 + 0.5) .. " %")
	f.sharp:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	f.preview:SetBackdropBorderColor(T.line[1], T.line[2], T.line[3], 1)
	f.old:SetColorTexture(f.was[1], f.was[2], f.was[3], f.alphaOn and f.was[4] or 1)
	f.show(f.was[1], f.was[2], f.was[3])
	if anchor then
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -6)
	end
	f:Show()
end

-- The colour picker for an addon's own colours (minor 22), e.g. from a button in its settings:
-- T: the window's theme (nil: the window shown last); title: what is picked; c: { r, g, b } or,
-- with withAlpha, { r, g, b, a }; onChange(r, g, b, a) on every change and with the old colour on
-- Cancel; onDone(ok) after the picker closed (ok: closed with OK); anchor: a frame it opens below.
function UI:PickColor(T, title, c, onChange, onDone, withAlpha, anchor)
	pickColor(T or shownT or BASE, title, c, onChange, onDone, anchor, withAlpha)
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
		pickColor(T, label, get(), function(r, g, bl) set({ r, g, bl }) paint() end, onDone, b)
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
-- noOpacity: leave the opacity, the background switch and the background colour out (addons whose
-- only window is the settings window). The block is 104 px tall, 44 with noOpacity.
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
	-- the accent before the picker's first change: no reload prompt when it is back to that (Cancel)
	local accentWas, accentNone
	local bgWas -- the background colour before the picker's first change (false: none)
	if not noOpacity then self:Slider(16, y, "Window opacity", 20, 100, 5,
		function() return math.floor((tonumber(look.opacity) or 1) * 100 + 0.5) end,
		function(v) look.opacity = (v < 100) and v / 100 or nil UI:SetLook(look) end,
		"How much of the game shows through the addon's windows. The settings window stays solid. Applies at once.",
		math.min(150, R - 76), function(v) return v .. " %" end) end
	-- noOpacity (an addon whose only window is this settings window, minor 23): no background
	-- colour either, it would have nothing to colour; one saved before goes
	if noOpacity then
		if look.bg then look.bg = nil UI:SetLook(look) end
	else
		self:Swatch(R, y - 6, "Background colour", "Colour of the addon's window background (not of this settings window). Applies at once.",
			function() return look.bg or base("bg") end,
			function(c)
				if bgWas == nil then bgWas = look.bg or false end
				look.bg = c
				UI:SetLook(look)
			end,
			function(ok)
				if not ok and bgWas == false then look.bg = nil UI:SetLook(look) end -- Cancel: none again
				bgWas = nil
			end)
	end
	if not noOpacity then
		self:Check(16, y - 46, "Background", "The window background and its frame line. Off: only the content shows.",
			function() return not look.noBg end, function(v) look.noBg = (not v) or nil UI:SetLook(look) end)
	end
	self:Swatch(R, noOpacity and (y - 8) or (y - 46), "Accent colour", "Colour of titles, switches and lines. Applies fully after a reload.",
		function() return look.accent or base("accent") end,
		function(c)
			if not accentWas then
				local a = look.accent or base("accent")
				accentWas, accentNone = { a[1], a[2], a[3] }, look.accent == nil
			end
			look.accent = c
			UI:SetLook(look)
		end,
		function(ok)
			if not ok and accentWas and accentNone then look.accent = nil UI:SetLook(look) end
			local was, now = accentWas, look.accent or base("accent")
			accentWas = nil
			if was and toHex(was[1], was[2], was[3]) ~= toHex(now[1], now[2], now[3]) then UI:AskReload(win.T) end
		end)
	local reset = self:Button("Reset look", 110, function()
		local hadAccent = look.accent ~= nil
		look.opacity, look.bg, look.accent, look.noBg = nil, nil, nil, nil
		UI:SetLook(look)
		if hadAccent then UI:AskReload(win.T) end
	end, "Back to the style's own colours and full opacity.", "reset")
	reset:SetPoint("TOPLEFT", self, "TOPLEFT", noOpacity and 16 or R, noOpacity and (y - 6) or (y - 74))
	if atY then return end
	self.h = (self.h or 0) + (noOpacity and 44 or 104)
	self:Relayout()
end

-- A new style needs a reload: frames keep the colours they were built with. A popup of its own
-- (minor 21; it was a StaticPopup before). T: optional theme, else the window shown last.
-- text (minor 22): the question in the addon's own words (e.g. translated); nil: the default.
local RELOAD_TEXT = "The change applies fully after reloading the interface. Reload now?"
local reloadPopup
function UI:AskReload(T, text)
	T = T or shownT or BASE
	local f = reloadPopup
	if not f then
		f = popup("BencepoUIReloadPopup", 360, 104)
		f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		f.text:SetPoint("TOPLEFT", 14, -36)
		f.text:SetPoint("TOPRIGHT", -14, -36)
		f.text:SetJustifyH("LEFT")
		local no = popupButton(f, NO or "No", 80, function() f:Hide() end)
		no:SetPoint("BOTTOMRIGHT", -14, 12)
		local yes = popupButton(f, YES or "Yes", 80, function() ReloadUI() end)
		yes:SetPoint("RIGHT", no, "LEFT", -8, 0)
		f.noButton, f.yesButton = no, yes
		reloadPopup = f
	end
	dress(f, T, RELOADUI or "Reload UI")
	f.text:SetText(text or RELOAD_TEXT)
	f.text:SetTextColor(T.text[1], T.text[2], T.text[3])
	f:Show()
end

-- A question with two buttons (minor 30), in the look of UI:ShowLink; for what addons asked with
-- StaticPopupDialogs (StaticPopupDialogs, StaticPopup_Show and other Blizzard globals stay untouched).
-- T: the addon's theme (else the window shown last). o:
--   title       the line at the top in the accent colour (e.g. the addon's name)
--   text        the question; with o.args it is a format string: text:format(unpack(args))
--   accept      the accept button's label (default ACCEPT), cancel the other one (default CANCEL)
--   onAccept(data, text)   accept button, or Enter in the edit box; text: the edit box's text
--   onCancel(data)         cancel button, the x, Escape, or hidden any other way (once)
--   data        handed to both, e.g. the character a question is about
--   edit        an edit box under the text: { default = "", max = 0 (no limit), focus = true }; the
--               default is selected, so typing replaces it. Enter accepts, Escape cancels.
--   key         a second question with the same key takes the open one's place (its onCancel is not
--               called); questions with other keys, or none, open next to each other
--   width       default 360
-- Returns the popup frame (f:Hide() cancels it). Escape closes it through UISpecialFrames, as the
-- other popups do. A plain frame, nothing protected: it also opens in combat.
local confirms = {}
local CONFIRM_TEXT_Y, CONFIRM_EDIT_H, CONFIRM_FOOT = -36, 32, 48

local function confirmFrame(key)
	if key ~= nil then
		for _, f in ipairs(confirms) do
			if f:IsShown() and f.key == key then return f, true end
		end
	end
	for _, f in ipairs(confirms) do
		if not f:IsShown() then return f, false end
	end
	local n = #confirms + 1
	local f = popup("BencepoUIConfirm" .. n, 360, 120)
	f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	f.text:SetPoint("TOPLEFT", 14, CONFIRM_TEXT_Y)
	f.text:SetPoint("TOPRIGHT", -14, CONFIRM_TEXT_Y)
	f.text:SetJustifyH("LEFT")
	f.well = CreateFrame("Frame", nil, f, "BackdropTemplate")
	f.well:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -8)
	f.well:SetPoint("TOPRIGHT", f.text, "BOTTOMRIGHT", 0, -8)
	f.well:SetHeight(24)
	f.well:SetBackdrop(BACKDROP)
	local eb = CreateFrame("EditBox", nil, f.well)
	eb:SetPoint("TOPLEFT", 6, 0)
	eb:SetPoint("BOTTOMRIGHT", -6, 0)
	eb:SetFontObject(GameFontHighlight)
	eb:SetAutoFocus(false)
	f.eb = eb
	-- accept: answered, so hiding does not cancel; everything else that hides it cancels
	local function accept()
		local o = f.o
		if not o then return end
		f.o = nil
		local text = f.well:IsShown() and eb:GetText() or nil
		f:Hide()
		if o.onAccept then o.onAccept(o.data, text) end
	end
	eb:SetScript("OnEnterPressed", accept)
	eb:SetScript("OnEscapePressed", function() f:Hide() end)
	local cancel = popupButton(f, CANCEL or "Cancel", 80, function() f:Hide() end)
	cancel:SetPoint("BOTTOMRIGHT", -14, 12)
	local ok = popupButton(f, ACCEPT or "Accept", 80, accept)
	ok:SetPoint("RIGHT", cancel, "LEFT", -8, 0)
	f.okButton, f.cancelButton = ok, cancel
	f:SetScript("OnHide", function()
		eb:ClearFocus()
		local o = f.o
		f.o = nil
		if o and o.onCancel then o.onCancel(o.data) end
	end)
	confirms[n] = f
	return f, false
end

function UI:Confirm(T, o)
	o = o or {}
	T = T or shownT or BASE
	local f, replacing = confirmFrame(o.key)
	if replacing then f.o = nil end -- the new question takes its place without cancelling it
	f.key = o.key
	local w = tonumber(o.width) or 360
	f:SetWidth(w)
	dress(f, T, o.title)
	local text = o.text or ""
	if type(o.args) == "table" then
		local ok, out = pcall(string.format, text, (table.unpack or unpack)(o.args))
		if ok then text = out end
	end
	f.text:SetText(text)
	f.text:SetTextColor(T.text[1], T.text[2], T.text[3])
	f.text:SetWidth(w - 28)
	local h = -CONFIRM_TEXT_Y + math.ceil(f.text:GetStringHeight() or 0) + CONFIRM_FOOT
	local ed = type(o.edit) == "table" and o.edit or nil
	f.well:SetShown(ed ~= nil)
	if ed then
		h = h + CONFIRM_EDIT_H
		f.eb:SetMaxLetters(tonumber(ed.max) or 0)
		f.eb:SetText(ed.default ~= nil and tostring(ed.default) or "")
	end
	f:SetHeight(h)
	-- the accept and cancel labels; the buttons grow to fit them
	for b, label in pairs({ [f.okButton] = o.accept or ACCEPT or "Accept", [f.cancelButton] = o.cancel or CANCEL or "Cancel" }) do
		b:SetText(label)
		local fs = b:GetFontString()
		b:SetWidth(math.max(80, math.ceil((fs and fs:GetStringWidth() or 0) + 16)))
	end
	-- a second open question sits below the first
	if not replacing then
		local open = 0
		for _, other in ipairs(confirms) do if other ~= f and other:IsShown() then open = open + 1 end end
		f:ClearAllPoints()
		f:SetPoint("CENTER", UIParent, "CENTER", 0, 120 - open * 40)
	end
	f.o = o
	f:Show()
	f:Raise()
	if ed and ed.focus ~= false then
		f.eb:SetFocus()
		f.eb:HighlightText()
	end
	return f
end

-- Toasts (minor 31) -------------------------------------------------------------------------
-- A short message on screen that goes by itself, e.g. a login digest or a finished job. Every addon
-- has its own place for them (an anchor), set in the game's Edit Mode like its other frames.
-- UI:ToastAnchor(o): the addon's anchor, best made at login so Edit Mode can show it before the
-- first toast (UI:Toast makes it with the defaults otherwise). o:
--   addon     the addon's name (required): the anchor's key, the Edit Mode label
--   db, key   the saved place: db[key] = { x, y }, the top left in UIParent units (none: the default)
--   theme     the addon's theme for the sample toast in Edit Mode
--   label     the Edit Mode label (default "<addon>: toasts")
--   point     the default place: { point, x, y } on UIParent (default { "TOP", 0, -160 })
-- Returns the anchor frame; anchor.edit is its UI:EditMode handle.
-- UI:Toast(T, o): shows a toast at the addon's anchor and returns its frame. T: the addon's theme
-- (else the window shown last). o:
--   addon     the addon's name (required)
--   title     the first line, in the accent colour
--   text      one line below it; or lines: { "text", { "text", r, g, b }, ... } (colours 0 to 1; |c codes
--             in a line work too)
--   maxLines  at most this many lines below the title (default 8): a longer list shows its first
--             ones and ends with "+N more" (o.more: that text as a format string, for translations)
--   icon      a texture (file ID or path) to the left
--   sound     a pick as for UI:PlaySound (e.g. "kit:UI_BNET_TOAST"); none: silent
--   duration  seconds until it fades (default 8); 0 keeps it until it is clicked or closed. The
--             time stands still while the mouse is over it.
--   onClick(data, button)  a left click; the toast closes after it unless onClick returns true
--   onClose(data)          it closed, any way (once)
--   data      handed to both
--   key       a toast with the same key (same addon) takes the place of the shown or waiting one
--   width     default 300
-- A right click or the x closes it. At most UI.TOAST_MAX toasts of an addon are shown at once;
-- more wait and follow as others close. They stack away from the nearer screen edge: downwards from
-- an anchor in the upper half, upwards in the lower half. UI:CloseToasts(addon) closes them all.
-- A plain frame, nothing protected: it also shows in combat.
UI.TOAST_MAX = 4
local toast = { anchors = {}, shown = {}, waiting = {}, pool = {} }
local TOAST_FADE, TOAST_GAP, TOAST_PAD = 0.5, 6, 10

local function toastLine(l)
	if type(l) ~= "table" then return tostring(l or "") end
	local r, g, b = tonumber(l[2]), tonumber(l[3]), tonumber(l[4])
	if not (r and g and b) then return tostring(l[1] or "") end
	return ("|cff%02x%02x%02x%s|r"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5),
		math.floor(b * 255 + 0.5), tostring(l[1] or ""))
end

function UI:ToastAnchor(o)
	o = o or {}
	local addon = o.addon
	if not addon then return nil end
	local a = toast.anchors[addon]
	if a then
		if o.db then
			a.db, a.key = o.db, o.key
			local at = a.key and a.db[a.key]
			if type(at) == "table" and tonumber(at[1]) and tonumber(at[2]) then
				a:ClearAllPoints()
				a:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at[1], at[2])
			end
		end
		if o.theme then a.theme = o.theme end
		return a
	end
	a = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	a:SetSize(300, 56)
	a:SetClampedToScreen(true)
	a:SetBackdrop(BACKDROP)
	a.db, a.key, a.theme = o.db, o.key, o.theme
	local p = o.point or { "TOP", 0, -160 }
	a.home = p
	local saved = a.db and a.key and a.db[a.key]
	if type(saved) == "table" and tonumber(saved[1]) and tonumber(saved[2]) then
		a:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", saved[1], saved[2])
	else
		a:SetPoint(p[1], UIParent, p[1], p[2], p[3])
	end
	a.sample = a:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	a.sample:SetPoint("CENTER")
	a.sample:SetText(addon)
	a:Hide()
	toast.anchors[addon] = a
	toast.shown[addon], toast.waiting[addon] = {}, {}
	a.edit = UI:EditMode(a, { addon = addon, label = o.label or (addon .. ": toasts"), theme = o.theme,
		onEnter = function()
			local T = a.theme or shownT or BASE
			paint(a, T.bg, nil, T.accent)
			a:Show()
		end,
		onExit = function() a:Hide() end,
		onMoved = function(f)
			local x, y = f:GetLeft(), f:GetTop()
			if a.db and a.key and x and y then a.db[a.key] = { math.floor(x + 0.5), math.floor(y + 0.5) } end
			UI:LayoutToasts(addon)
		end })
	return a
end

-- Places the shown toasts of an addon below (or above) its anchor, oldest first.
function UI:LayoutToasts(addon)
	local a, list = toast.anchors[addon], toast.shown[addon]
	if not (a and list) then return end
	local top, h = a:GetTop(), UIParent:GetHeight()
	local up = top and h and h > 0 and top < h / 2 or false
	local prev
	for _, f in ipairs(list) do
		f:ClearAllPoints()
		if up then
			if prev then f:SetPoint("BOTTOM", prev, "TOP", 0, TOAST_GAP) else f:SetPoint("BOTTOM", a, "BOTTOM") end
		else
			if prev then f:SetPoint("TOP", prev, "BOTTOM", 0, -TOAST_GAP) else f:SetPoint("TOP", a, "TOP") end
		end
		prev = f
	end
end

local function toastFrame()
	local f = table.remove(toast.pool)
	if f then return f end
	f = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
	f:SetFrameStrata("HIGH")
	f:SetClampedToScreen(true)
	f:SetBackdrop(BACKDROP)
	f:EnableMouse(true)
	f.top = f:CreateTexture(nil, "ARTWORK")
	f.top:SetPoint("TOPLEFT", 1, -1)
	f.top:SetPoint("TOPRIGHT", -1, -1)
	f.top:SetHeight(2)
	f.icon = f:CreateTexture(nil, "ARTWORK")
	f.icon:SetSize(32, 32)
	f.icon:SetPoint("TOPLEFT", TOAST_PAD, -TOAST_PAD)
	f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	f.title:SetJustifyH("LEFT")
	f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.body:SetJustifyH("LEFT")
	f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
	local close = CreateFrame("Button", nil, f)
	close:SetSize(16, 16)
	close:SetPoint("TOPRIGHT", -4, -4)
	local x = close:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	x:SetPoint("CENTER")
	x:SetText("x")
	close:SetScript("OnClick", function() UI:CloseToast(f) end)
	f.close = close
	f:SetScript("OnEnter", function() f.hover = true; f:SetAlpha(1) end)
	f:SetScript("OnLeave", function() f.hover = false end)
	f:SetScript("OnMouseUp", function(_, button)
		local o = f.o
		if not o then return end
		if button == "LeftButton" and o.onClick then
			local ok, keep = pcall(o.onClick, o.data, button)
			if not ok and geterrorhandler then geterrorhandler()(keep) end
			if ok and keep == true then return end
		end
		UI:CloseToast(f)
	end)
	f:SetScript("OnUpdate", function(_, elapsed)
		if not f.left or f.hover then return end
		f.left = f.left - (elapsed or 0)
		if f.left <= 0 then
			UI:CloseToast(f)
		elseif f.left < TOAST_FADE then
			f:SetAlpha(f.left / TOAST_FADE)
		end
	end)
	return f
end

local function toastShow(o)
	local f = toastFrame()
	local T = o.T
	f.o, f.addon, f.key, f.hover = o, o.addon, o.key, false
	local w = tonumber(o.width) or 300
	f:SetWidth(w)
	paint(f, T.bg, nil, T.line)
	f.top:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
	local left = TOAST_PAD
	f.icon:SetShown(o.icon ~= nil)
	if o.icon ~= nil then
		f.icon:SetTexture(o.icon)
		left = TOAST_PAD + 32 + 8
	end
	f.title:ClearAllPoints()
	f.title:SetPoint("TOPLEFT", left, -TOAST_PAD)
	f.title:SetWidth(w - left - 24)
	f.title:SetText(o.title or "")
	f.title:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	local lines = type(o.lines) == "table" and o.lines or (o.text and { o.text }) or {}
	local out, cap = {}, math.max(1, math.floor(tonumber(o.maxLines) or 8))
	-- a long list keeps the toast on screen: its first lines, then "+N more"
	local n = #lines > cap and cap - 1 or #lines
	for i = 1, n do out[i] = toastLine(lines[i]) end
	if #lines > n then
		local ok, more = pcall(string.format, o.more or "+%d more", #lines - n)
		out[n + 1] = ok and more or ("+" .. (#lines - n))
	end
	f.body:SetWidth(w - left - TOAST_PAD)
	f.body:SetText(table.concat(out, "\n"))
	f.body:SetTextColor(T.text[1], T.text[2], T.text[3])
	local th = math.ceil(f.title:GetStringHeight() or 0)
	local bh = #out > 0 and math.ceil(f.body:GetStringHeight() or 0) + 3 or 0
	f:SetHeight(math.max(TOAST_PAD * 2 + th + bh, o.icon ~= nil and TOAST_PAD * 2 + 32 or 0, 36))
	local d = tonumber(o.duration) or 8
	f.left = d > 0 and d or nil
	f:SetAlpha(1)
	local list = toast.shown[o.addon]
	list[#list + 1] = f
	UI:LayoutToasts(o.addon)
	f:Show()
	if o.sound then UI:PlaySound(o.sound) end
	return f
end

function UI:Toast(T, o)
	o = o or {}
	if not o.addon then return nil end
	o.T = T or shownT or BASE
	UI:ToastAnchor({ addon = o.addon })
	local list, wait = toast.shown[o.addon], toast.waiting[o.addon]
	if o.key ~= nil then
		for i, f in ipairs(list) do
			if f.key == o.key then
				-- the same key takes the shown one's place, without its onClose
				f.o, f.addon, f.key, f.left = nil, nil, nil, nil
				table.remove(list, i)
				f:Hide()
				toast.pool[#toast.pool + 1] = f
				local nf = toastShow(o)
				table.remove(list)
				table.insert(list, i, nf)
				UI:LayoutToasts(o.addon)
				return nf
			end
		end
		for i, w in ipairs(wait) do
			if w.key == o.key then
				wait[i] = o
				return nil
			end
		end
	end
	if #list >= UI.TOAST_MAX then
		wait[#wait + 1] = o
		return nil
	end
	return toastShow(o)
end

-- Closes one toast (f: a frame UI:Toast returned); the next waiting one of its addon follows.
function UI:CloseToast(f)
	if not (f and f.addon) then return end
	local addon, o = f.addon, f.o
	local list = toast.shown[addon] or {}
	for i, g in ipairs(list) do
		if g == f then table.remove(list, i) break end
	end
	f.o, f.addon, f.key, f.left = nil, nil, nil, nil
	f:Hide()
	toast.pool[#toast.pool + 1] = f
	if o and o.onClose then
		local ok, err = pcall(o.onClose, o.data)
		if not ok and geterrorhandler then geterrorhandler()(err) end
	end
	local wait = toast.waiting[addon]
	if wait and wait[1] and #list < UI.TOAST_MAX then toastShow(table.remove(wait, 1)) else UI:LayoutToasts(addon) end
end

-- Closes every toast of an addon; the waiting ones go without showing (no onClose for them).
function UI:CloseToasts(addon)
	if toast.waiting[addon] then wipe(toast.waiting[addon]) end
	local list = toast.shown[addon]
	while list and list[1] do UI:CloseToast(list[1]) end
end

-- The toasts of an addon shown now (frames, oldest first) and the number waiting.
function UI:Toasts(addon)
	return toast.shown[addon] or {}, toast.waiting[addon] and #toast.waiting[addon] or 0
end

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
		local line = opts.border or T.line
		paint(f, T.bg, opts.alpha)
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
-- copper only below one gold. size: icon size in pixels (default 0 = the text height). A loss
-- gets a minus sign (minor 20; before, -5 copper read as 99 silver).
function UI:Coins(copper, size)
	copper = math.floor(tonumber(copper) or 0)
	local sign = ""
	if copper < 0 then sign, copper = "-", -copper end
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local z = size or 0
	local function coin(n, tex) return ("%d|TInterface\\MoneyFrame\\UI-%sIcon:%d:%d:2:0|t"):format(n, tex, z, z) end
	local parts = {}
	if g > 0 then parts[#parts + 1] = coin(g, "Gold") end
	if s > 0 or (g > 0 and c > 0) then parts[#parts + 1] = coin(s, "Silver") end
	if g == 0 and (c > 0 or s == 0) then parts[#parts + 1] = coin(c, "Copper") end
	return sign .. table.concat(parts, " ")
end

-- The auction house's tabs at the bottom (Blizzard's and LibAHTab's) in the logo look while an
-- addon's own window covers the auction house (minor 13): flat panels with a thin line, the
-- addon's own tab in its accent colour. UI:UnskinAHTabs puts the game's look back.
local tabAlpha, tabSkinned, tabHooked = {}, {}, false
local tabSkins = setmetatable({}, { __mode = "k" }) -- tab -> our textures (no field on the game's frames)
local function ahTabs()
	local list = {}
	for _, t in ipairs(AuctionHouseFrame and AuctionHouseFrame.Tabs or {}) do list[#list + 1] = t end
	local lib = LibStub("LibAHTab-1-0", true)
	local own = lib and lib.internalState and lib.internalState.Tabs
	for _, t in ipairs(own or {}) do list[#list + 1] = t end
	return list
end
-- bg and frame line of a skinned tab, again after a look change
local function tintTab(sk)
	local T = sk.T
	local bg, edge = sk.on and T.panel or T.bg, sk.on and T.accent or T.line
	sk.bg:SetVertexColor(bg[1], bg[2], bg[3], 1)
	for _, k in ipairs({ "top", "bottom", "left", "right" }) do sk[k]:SetVertexColor(edge[1], edge[2], edge[3], 1) end
end
-- The game moves a tab's text down on the selected tab and up on the others
-- (PanelTemplates_SelectTab / DeselectTab): on our flat tabs it stays centred on every tab.
local function centreTabText(tab)
	if not (tab and tabSkinned[tab] and tab.Text) then return end
	tab.Text:SetPoint("CENTER", tab, "CENTER", 0, 0)
	-- at a small window scale the game's width for the text can be a little short: "VendorFlo..."
	if tab.Text.IsTruncated and tab.Text:IsTruncated() then tab.Text:SetWidth(0) end
end
-- back to the game's offsets (as in PanelTemplates_SelectTab / DeselectTab)
local function gameTabText(tab)
	if not tab.Text then return end
	local selected = tab.LeftActive and tab.LeftActive:IsShown()
	local x, y
	if selected then
		x, y = tab.selectedTextX or 0, tab.selectedTextY or -3
		if tab.isTopTab then y = -y - 7 end
	else
		x, y = tab.deselectedTextX or 0, tab.deselectedTextY or 2
		if tab.isTopTab then y = -y - 6 end
	end
	tab.Text:SetPoint("CENTER", tab, "CENTER", x, y)
end
function UI:SkinAHTabs(T, ownTab)
	UI.ahTabOwner = ownTab or true
	if not tabHooked and hooksecurefunc and PanelTemplates_SelectTab then
		tabHooked = true
		hooksecurefunc("PanelTemplates_SelectTab", centreTabText)
		hooksecurefunc("PanelTemplates_DeselectTab", centreTabText)
	end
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
			onLook[sk.bg] = function() tintTab(sk) end
			tabSkins[tab] = sk
		end
		for _, r in ipairs({ tab:GetRegions() }) do
			if r.GetObjectType and r:GetObjectType() == "Texture" and not sk.own[r] then
				if tabAlpha[r] == nil then tabAlpha[r] = r:GetAlpha() end
				r:SetAlpha(0)
			end
		end
		sk.T, sk.on = T, tab == ownTab
		tintTab(sk)
		for _, t in ipairs(sk) do t:Show() end
		tabSkinned[tab] = true
		centreTabText(tab)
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
		gameTabText(tab)
	end
	wipe(tabSkinned)
end

-- A close button of the game (e.g. the auction house's) in the look of the menus (minor 14): only
-- the X, light grey, accent on hover, without a ring (minor 26).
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
		sk.icon = artTex(f, art, "close", "ARTWORK", math.floor(size * 0.55), T.muted)
		sk.icon:SetPoint("CENTER")
		for _, r in ipairs({ f:GetRegions() }) do r:SetPoint("CENTER") end
		sk.frame = f
		button:HookScript("OnEnter", function()
			if not sk.on then return end
			sk.icon:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
		end)
		button:HookScript("OnLeave", function()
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

-- Edit Mode (minor 27) ----------------------------------------------------------------------------
-- UI:EditMode(frame, o): while the game's Edit Mode is open, frame shows a mover in the look of Edit
-- Mode's own frames (blue, the addon's name above it, yellow when selected). Dragging it moves frame;
-- with Edit Mode's Snap on, frame snaps flush to Edit Mode's grid (while shown), the screen's edges
-- and centre lines, the game's Edit Mode frames and the other frames shown with a mover. A click
-- selects it and opens a small panel with the frame's own choices (o.choices) and size or scale
-- (o.sliders). Edit Mode is
-- never opened in combat; a drag in combat does nothing.
--   o.addon     the addon's name: the label and the panel's logo (required)
--   o.label     the label, when it is not the addon's name alone (e.g. "ProcFlare: rebuff")
--   o.theme     the addon's theme for the panel (default: the logo look)
--   o.pad       the mover's margin around frame: a number or { left, top, right, bottom } (default 4)
--   o.onEnter() Edit Mode opens: show frame (a preview, also when it is hidden as set); false:
--               nothing to place now (e.g. the feature is off), no mover
--   o.onExit()  Edit Mode closes: back to how it was
--   o.onDragStart()        before a drag (e.g. take frame off what it is attached to)
--   o.onMoved(frame, edge) after a drag: frame is anchored by its top left to UIParent's bottom
--                          left (snapped); edge: "TOP" or "BOTTOM" when it snapped by that edge
--   o.choices   { { label, items, get, set, tip, none }, ... }: dropdown rows above the sliders
--               (minor 29); items as for Window:Dropdown; after a choice the sliders show the
--               new values; none: the text when get() matches no item (e.g. "Custom")
--   o.sliders   { { label, min, max, step, get, set, format, tip }, ... }
-- Returns a handle: h.mover, h:Shown() (true while Edit Mode shows the mover), h:StartDrag() and
-- h:StopDrag() for more handles of the addon's own (e.g. the parts of frame the mover leaves free),
-- h.panel (the panel window once it was opened, else nil) and h:Refresh() (minor 30: redraws the
-- panel's controls from their get functions while it is shown, e.g. after a change elsewhere).
--
-- UI:Snap(frame): after a drag of the addon's own (its move mode, outside Edit Mode too). With Edit
-- Mode's Snap on, frame snaps the same way; then it is anchored by its top left to UIParent's bottom
-- left. Returns "TOP" or "BOTTOM" when it snapped by that edge. Frames given to UI:Snap or
-- UI:EditMode are snap targets for each other while shown.
local EDIT_BLUE, EDIT_BLUE_LINE = { 0.25, 0.55, 1, 0.3 }, { 0.35, 0.65, 1, 1 }
local EDIT_SEL, EDIT_SEL_LINE = { 1, 0.82, 0, 0.25 }, { 1, 0.82, 0, 1 }
local EDIT_SNAP = 12 -- screen pixels within which an edge snaps
local edit = { handles = {}, owner = {} }
-- frames with a mover or snapped by UI:Snap, shared by every copy of the toolkit (snap targets)
UI.editFrames = UI.editFrames or setmetatable({}, { __mode = "k" })

local function editActive()
	local m = EditModeManagerFrame
	if edit.open ~= nil then return edit.open end
	if not (m and m.IsEditModeActive) then return false end
	local ok, on = pcall(m.IsEditModeActive, m)
	return ok and on and true or false
end

local function editSnapOn()
	local m = EditModeManagerFrame
	if not (m and m.IsSnapEnabled) then return false end
	local ok, on = pcall(m.IsSnapEnabled, m)
	return ok and on and true or false
end

-- The rectangle of other in the units of a frame with effective scale scale: left, right, bottom, top.
local function editRect(other, scale)
	if not (other and other.IsVisible and other:IsVisible()) then return nil end
	local l, r, b, t = other:GetLeft(), other:GetRight(), other:GetBottom(), other:GetTop()
	if not (l and r and b and t) then return nil end
	local k = other:GetEffectiveScale() / scale
	return l * k, r * k, b * k, t * k
end

-- The shift that puts the nearest of edges onto a target, and which edge that was.
local function editNearest(edges, targets, range)
	local best, bestAbs, which
	for i, e in ipairs(edges) do
		for _, v in ipairs(targets) do
			local d = v - e
			local ad = math.abs(d)
			if ad <= range and (not bestAbs or ad < bestAbs) then best, bestAbs, which = d, ad, i end
		end
	end
	return best or 0, which
end

-- How far frame (rectangle l, r, b, t in its own units) moves to snap, and by which vertical edge.
local function editSnap(frame, l, r, b, t)
	local scale = frame:GetEffectiveScale()
	local k = UIParent:GetEffectiveScale() / scale
	local range = EDIT_SNAP * k
	local W, H = UIParent:GetWidth() * k, UIParent:GetHeight() * k
	local xs, ys = { 0, W / 2, W }, { 0, H / 2, H }
	-- another frame counts for one axis only when it is near on the other one
	local function add(other)
		if other == frame then return end
		local fl, fr, fb, ft = editRect(other, scale)
		if not fl then return end
		if fb - range <= t and b <= ft + range then xs[#xs + 1], xs[#xs + 2], xs[#xs + 3] = fl, fr, (fl + fr) / 2 end
		if fl - range <= r and l <= fr + range then ys[#ys + 1], ys[#ys + 2], ys[#ys + 3] = fb, ft, (fb + ft) / 2 end
	end
	local m = EditModeManagerFrame
	if m and type(m.registeredSystemFrames) == "table" then
		for _, other in ipairs(m.registeredSystemFrames) do add(other) end
	end
	for other in pairs(UI.editFrames) do add(other) end
	-- Edit Mode's grid when it is switched on (Edit Mode's "Show grid", also outside Edit Mode):
	-- lines from the screen's centre every gridSpacing
	local grid = m and m.Grid
	local sp = grid and grid.IsShown and grid:IsShown() and tonumber(grid.gridSpacing)
	if sp and sp > 0 then
		local g, cx, cy, gw, gh = grid:GetEffectiveScale(), grid:GetCenter()
		if not (cx and cy) then
			-- not laid out while Edit Mode is closed: the grid covers the screen
			g, gw, gh = UIParent:GetEffectiveScale(), UIParent:GetWidth(), UIParent:GetHeight()
			cx, cy = gw / 2, gh / 2
		else
			gw, gh = grid:GetWidth(), grid:GetHeight()
		end
		g = g / scale
		for i = 0, math.floor(gw / sp / 2) do xs[#xs + 1], xs[#xs + 2] = (cx + i * sp) * g, (cx - i * sp) * g end
		for i = 0, math.floor(gh / sp / 2) do ys[#ys + 1], ys[#ys + 2] = (cy + i * sp) * g, (cy - i * sp) * g end
	end
	local dx = editNearest({ l, r, (l + r) / 2 }, xs, range)
	local dy, e = editNearest({ b, t, (b + t) / 2 }, ys, range)
	return dx, dy, e == 1 and "BOTTOM" or e == 2 and "TOP" or nil
end

local function editPaint(h)
	local sel = edit.selected == h
	local c, l = sel and EDIT_SEL or EDIT_BLUE, sel and EDIT_SEL_LINE or EDIT_BLUE_LINE
	h.mover:SetBackdropColor(c[1], c[2], c[3], c[4])
	h.mover:SetBackdropBorderColor(l[1], l[2], l[3], l[4])
end

local function editDeselect()
	local h = edit.selected
	if not h then return end
	edit.selected = nil
	editPaint(h)
	if h.panel then h.panel:Hide() end
end

-- The panel with the frame's own choices and size or scale, next to the mover on the side with
-- more room. A choice refreshes the whole panel, so the sliders show the values it set.
local EDIT_CHOICE, EDIT_SLIDER = 48, 46

local function editHasPanel(o)
	return (type(o.choices) == "table" and o.choices[1] ~= nil) or (type(o.sliders) == "table" and o.sliders[1] ~= nil)
end

local function editPanel(h)
	local o = h.o
	if not h.panel then
		local choices = type(o.choices) == "table" and o.choices or {}
		local sliders = type(o.sliders) == "table" and o.sliders or {}
		local nc, n = #choices, #sliders
		local p = UI:CreateWindow({ addon = o.addon, title = o.label or o.addon, compact = 34, solid = true,
			theme = o.theme, width = 250, height = 34 + 14 + nc * EDIT_CHOICE + n * EDIT_SLIDER,
			onHide = function() if h.panel and edit.selected == h then editDeselect() end end })
		p:SetFrameStrata("FULLSCREEN_DIALOG")
		for i, c in ipairs(choices) do
			p:Dropdown(16, p.contentTop - (i - 1) * EDIT_CHOICE, c[1], 150, c[2], c[3], c[4], c[5], c[6] or c.none)
		end
		local top = p.contentTop - nc * EDIT_CHOICE
		for i, s in ipairs(sliders) do
			p:Slider(16, top - (i - 1) * EDIT_SLIDER, s[1], s[2], s[3], s[4], s[5], s[6], s[8], 150, s[7])
		end
		h.panel = p
	end
	local p, m = h.panel, h.mover
	p:ClearAllPoints()
	local x = m:GetCenter()
	local right = x and x * m:GetEffectiveScale() < UIParent:GetWidth() * UIParent:GetEffectiveScale() / 2
	if right then p:SetPoint("TOPLEFT", m, "TOPRIGHT", 12, 0) else p:SetPoint("TOPRIGHT", m, "TOPLEFT", -12, 0) end
	p:Show()
end

local function editSelect(h)
	if edit.selected ~= h then editDeselect() end
	edit.selected = h
	editPaint(h)
	if editHasPanel(h.o) then editPanel(h) end
end

-- After a drag: anchored by the top left (snapped with Snap on), then the addon saves it.
function UI:Snap(f)
	if not f then return nil end
	if not UI.editFrames[f] then UI.editFrames[f] = true end
	local l, r, b, t = f:GetLeft(), f:GetRight(), f:GetBottom(), f:GetTop()
	if not (l and r and b and t) then return nil end
	local dx, dy, edge = 0, 0, nil
	if editSnapOn() then
		local ok, x, y, e = pcall(editSnap, f, l, r, b, t)
		if ok then dx, dy, edge = x, y, e end
	end
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l + dx, t + dy)
	return edge
end

local function editPlace(h)
	local edge = UI:Snap(h.frame)
	if h.o.onMoved then h.o.onMoved(h.frame, edge) end
end

local function editShow(h, on)
	if on then
		if h.o.onEnter and h.o.onEnter() == false then return end
		editPaint(h)
		h.mover:Show()
	else
		h.mover:Hide()
		h.dragging = false
		if h.o.onExit then h.o.onExit() end
	end
end

local function editSwitch(on)
	edit.open = on
	if not on then editDeselect() end
	for h in pairs(edit.handles) do
		local ok, err = pcall(editShow, h, on)
		if not ok and geterrorhandler then geterrorhandler()(err) end
	end
end

-- Once per copy of the toolkit: the game's Edit Mode opening and closing, and its own selection
-- (selecting one of the game's frames, or clicking off, deselects ours).
local function editHook()
	if edit.hooked then return end
	edit.hooked = true
	if EventRegistry and EventRegistry.RegisterCallback then
		EventRegistry:RegisterCallback("EditMode.Enter", function() editSwitch(true) end, edit.owner)
		EventRegistry:RegisterCallback("EditMode.Exit", function() editSwitch(false) end, edit.owner)
	elseif EditModeManagerFrame and hooksecurefunc then
		hooksecurefunc(EditModeManagerFrame, "EnterEditMode", function() editSwitch(true) end)
		hooksecurefunc(EditModeManagerFrame, "ExitEditMode", function() editSwitch(false) end)
	end
	local m = EditModeManagerFrame
	if m and hooksecurefunc then
		if m.SelectSystem then pcall(hooksecurefunc, m, "SelectSystem", editDeselect) end
		if m.ClearSelectedSystem then pcall(hooksecurefunc, m, "ClearSelectedSystem", editDeselect) end
	end
end

function UI:EditMode(frame, o)
	if not frame then return nil end
	o = o or {}
	local h = { frame = frame, o = o }
	local pad = o.pad or 4
	if type(pad) ~= "table" then pad = { pad, pad, pad, pad } end
	-- above frame's own buttons, so a drag moves frame and a click never reaches them
	local m = CreateFrame("Frame", nil, frame, "BackdropTemplate")
	m:SetPoint("TOPLEFT", -pad[1], pad[2])
	m:SetPoint("BOTTOMRIGHT", pad[3], -pad[4])
	m:SetFrameLevel(frame:GetFrameLevel() + 20)
	m:SetBackdrop(BACKDROP)
	m:EnableMouse(true)
	m:RegisterForDrag("LeftButton")
	local label = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	label:SetPoint("BOTTOM", m, "TOP", 0, 3)
	label:SetText(o.label or o.addon or "")
	m.label = label
	function h:StartDrag()
		if InCombatLockdown() then return end
		h.dragging = true
		editSelect(h)
		if o.onDragStart then o.onDragStart() end
		if not frame:IsMovable() then frame:SetMovable(true) end
		frame:StartMoving()
	end
	function h:StopDrag()
		if not h.dragging then return end
		h.dragging = false
		frame:StopMovingOrSizing()
		if not InCombatLockdown() then editPlace(h) end
		if h.panel and h.panel:IsShown() then editPanel(h) end
	end
	m:SetScript("OnDragStart", function() h:StartDrag() end)
	m:SetScript("OnDragStop", function() h:StopDrag() end)
	m:SetScript("OnMouseUp", function(_, button)
		if button == "LeftButton" and not h.dragging then editSelect(h) end
	end)
	m:Hide()
	h.mover = m
	function h:Shown() return m:IsShown() end
	function h:Refresh()
		if h.panel and h.panel:IsShown() then h.panel:Refresh() end
	end
	UI.editFrames[frame] = m
	edit.handles[h] = true
	editHook()
	if editActive() then editShow(h, true) end
	return h
end

-- The auction house movable (minor 28) -------------------------------------------------------------
-- UI:AHMovable(db, key): the whole auction house window can be dragged by its header: the game's
-- title bar (a handle the toolkit lays over it) and an addon's own header (UI:AHHandle(frame)).
-- No snapping (minor 32): it stays where it is dropped. Right-click on a handle: back to the game's place.
-- The position lives in db[key] of every addon that registers: { x, y, t } (top left in UIParent
-- units, time of the save) or { reset = true, t }; the newest one counts, so moving the window in
-- one addon moves it for all of them, also after one was switched off for a while.
-- Taint: the game places the auction house itself on every show (its panel manager, in
-- UpdateUIPanelPositions); a hook on that function puts it back at the saved spot right after.
-- UIPanelWindows and the attributes stay untouched, no ShowUIPanel / HideUIPanel, nothing in combat.
-- UI:AHStartDrag(), UI:AHStopDrag(), UI:AHReset() for handles with scripts of their own.
local ah = { stores = {} }

local function ahSaved()
	local best
	for _, s in ipairs(ah.stores) do
		local p = s[1][s[2]]
		if type(p) == "table" and tonumber(p.t) and (p.reset or (tonumber(p.x) and tonumber(p.y)))
			and (not best or p.t > best.t) then best = p end
	end
	return best
end

local function ahWrite(p)
	for _, s in ipairs(ah.stores) do
		local c = {}
		for k, v in pairs(p) do c[k] = v end
		s[1][s[2]] = c
	end
end

-- at the saved spot, right after the game placed it (remembered for the reset)
local function ahApply(fromGame)
	local f = AuctionHouseFrame
	if not (f and f:IsShown()) or ah.dragging or InCombatLockdown() then return end
	if fromGame then
		-- the game anchors it to UIParent's top left; ours hangs from the bottom left
		local pt = { f:GetPoint(1) }
		if pt[1] and pt[3] ~= "BOTTOMLEFT" then ah.game = pt end
	end
	local p = ahSaved()
	if not p or p.reset then return end
	local k = UIParent:GetEffectiveScale() / f:GetEffectiveScale()
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", p.x * k, p.y * k)
end

function UI:AHStartDrag()
	local f = AuctionHouseFrame
	if not f or InCombatLockdown() then return end
	ah.dragging = true
	if not f:IsMovable() then f:SetMovable(true) end
	f:SetClampedToScreen(true)
	f:StartMoving()
end

function UI:AHStopDrag()
	local f = AuctionHouseFrame
	if not (f and ah.dragging) then return end
	ah.dragging = false
	f:StopMovingOrSizing()
	-- not into the game's layout cache: the saved spot is ours
	if f.SetUserPlaced then pcall(f.SetUserPlaced, f, false) end
	if InCombatLockdown() then return end
	local l, t = f:GetLeft(), f:GetTop()
	if not (l and t) then return end
	local k = f:GetEffectiveScale() / UIParent:GetEffectiveScale()
	ahWrite({ x = l * k, y = t * k, t = time() })
end

function UI:AHReset()
	local f = AuctionHouseFrame
	if InCombatLockdown() then return end
	ahWrite({ reset = true, t = time() })
	if f and ah.game and ah.game[1] then
		f:ClearAllPoints()
		f:SetPoint(unpack(ah.game))
	end
end

function UI:AHHandle(frame)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function() UI:AHStartDrag() end)
	frame:SetScript("OnDragStop", function() UI:AHStopDrag() end)
	frame:SetScript("OnMouseUp", function(_, button) if button == "RightButton" then UI:AHReset() end end)
	return frame
end

-- the game's title bar as a handle, once the auction house is loaded
local function ahTitle()
	local f = AuctionHouseFrame
	if ah.title or not f then return end
	local t = CreateFrame("Frame", nil, f)
	if f.TitleContainer then
		t:SetAllPoints(f.TitleContainer)
	else
		t:SetPoint("TOPLEFT", 58, -1)
		t:SetPoint("TOPRIGHT", -24, -1)
		t:SetHeight(20)
	end
	t:SetFrameLevel(f:GetFrameLevel() + 2)
	UI:AHHandle(t)
	t:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine("Auction house")
		GameTooltip:AddLine("Drag: move the window. Right-click: back to its place.", 0.8, 0.8, 0.8, true)
		GameTooltip:Show()
	end)
	t:SetScript("OnLeave", function() GameTooltip:Hide() end)
	f:HookScript("OnShow", function() ahApply(false) end)
	ah.title = t
end

function UI:AHMovable(db, key)
	if type(db) ~= "table" or not key then return end
	for _, s in ipairs(ah.stores) do
		if s[1] == db and s[2] == key then return end
	end
	ah.stores[#ah.stores + 1] = { db, key }
	-- the newest saved spot is everyone's
	local p = ahSaved()
	if p then ahWrite(p) end
	if not ah.hooked and hooksecurefunc and UpdateUIPanelPositions then
		ah.hooked = true
		hooksecurefunc("UpdateUIPanelPositions", function()
			ahTitle()
			ahApply(true)
		end)
	end
	ahTitle()
	ahApply(false)
end

-- The auction house's size (minor 37) --------------------------------------------------------------
-- An addon's tab fills the auction house window, so the window itself is scaled while such a tab
-- shows, and gets its own scale back when none does. One size for all addons that register:
-- UI:AHScaleShare(db, key): the size lives in db[key] (nil: 1) of each of them, with the time of the
-- save in db[key .. "At"]; the newest one counts, so it also holds after one was switched off.
-- UI:AHScaleHold(owner, on): owner's tab shows / is gone. UI:AHScale(): the saved size.
-- UI:AHGrip(frame, color, tip): the grip at the bottom right of an addon's tab, everything wired.
-- UI:AHScaleStart(), UI:AHScaleMove(), UI:AHScaleStop(), UI:AHScaleReset() for a grip of its own.
-- UI:AHScaleSave(s): a size set elsewhere (an addon's window outside the auction house).
-- Frame methods only (SetScale, SetPoint), no Blizzard value is written.
local sz = { stores = {}, owners = {}, MIN = 0.7, MAX = 1.6, TABS = 32 } -- TABS: the tabs below the window

local function szClamp(s)
	return math.max(sz.MIN, math.min(sz.MAX, tonumber(s) or 1))
end

function UI:AHScale()
	local best, at
	for _, st in ipairs(sz.stores) do
		local s, t = st[1][st[2]], tonumber(st[1][st[2] .. "At"]) or 0
		-- the same time: one that has a size (saved before minor 37, without a time)
		if not at or t > at or (t == at and best == nil) then best, at = s, t end
	end
	return szClamp(best), at or 0
end

local function szWrite(s, at)
	for _, st in ipairs(sz.stores) do
		st[1][st[2]] = s ~= 1 and s or nil
		st[1][st[2] .. "At"] = at > 0 and at or nil
	end
end

function UI:AHScaleSave(s)
	szWrite(szClamp(s), time())
end

function UI:AHScaleShare(db, key)
	if type(db) ~= "table" or not key then return end
	for _, st in ipairs(sz.stores) do
		if st[1] == db and st[2] == key then return end
	end
	sz.stores[#sz.stores + 1] = { db, key }
	szWrite(UI:AHScale())
end

local function szCorner(f)
	local l, t, e = f:GetLeft(), f:GetTop(), f:GetEffectiveScale()
	if l and t then return l * e, t * e end
end

local function szPin(f, x, y)
	local e = f:GetEffectiveScale()
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / e, y / e)
end

-- The auction house at s times its own scale, never larger than the screen; the top left corner
-- stays, moved only as far as it takes to keep the window on the screen.
local function szSet(s)
	local f = AuctionHouseFrame
	if not f then return end
	if s == 1 and not sz.base then return end -- never changed: nothing to do
	sz.base = sz.base or f:GetScale()
	local now, base, e = f:GetScale(), sz.base, f:GetEffectiveScale()
	local w, h = f:GetWidth() * e / now * base, (f:GetHeight() + sz.TABS) * e / now * base -- at size 1
	local ui = UIParent:GetEffectiveScale()
	local sw, sh = UIParent:GetWidth() * ui, UIParent:GetHeight() * ui
	if s > 1 and w > 0 and h > 0 then s = math.max(1, math.min(s, sw / w, sh / h)) end
	if math.abs(now - base * s) >= 0.0005 then
		local x, y = szCorner(f)
		f:SetScale(base * s)
		if x then szPin(f, math.max(0, math.min(x, sw - w * s)), math.min(sh, math.max(y, h * s))) end
	end
	if s == 1 then sz.base = nil end
end

function UI:AHScaleHold(owner, on)
	sz.owners[owner] = on and true or nil
	if sz.drag and not on then sz.drag = nil end
	szSet(next(sz.owners) and UI:AHScale() or 1)
end

function UI:AHScaleStart()
	local f = AuctionHouseFrame
	if not f then return end
	local x, y = szCorner(f)
	if not x then return end
	local base = sz.base or f:GetScale()
	local e = f:GetEffectiveScale()
	local cx, cy = GetCursorPosition()
	sz.drag = { x = x, y = y, w = f:GetWidth() * e, h = f:GetHeight() * e, below = sz.TABS * e,
		cx = cx, cy = cy, s = f:GetScale() / base, now = f:GetScale() / base, base = base }
end

-- The top left corner stays, the window grows to the bottom right, no further than the screen.
function UI:AHScaleMove()
	local d, f = sz.drag, AuctionHouseFrame
	if not (d and f) then return end
	local cx, cy = GetCursorPosition()
	local dx, dy = cx - d.cx, d.cy - cy
	local s = szClamp(d.s * (1 + (dx * d.w + dy * d.h) / (d.w * d.w + d.h * d.h)))
	local sw = UIParent:GetWidth() * UIParent:GetEffectiveScale()
	s = math.min(s, math.max(sz.MIN, d.s * math.min((sw - d.x) / d.w, d.y / (d.h + d.below))))
	if math.abs(s - 1) < 0.015 then s = 1 end
	if s == d.now then return end
	d.now, sz.base = s, d.base
	f:SetScale(d.base * s)
	szPin(f, d.x, d.y)
end

function UI:AHScaleStop()
	local d = sz.drag
	sz.drag = nil
	if not d or d.now == d.s then return end
	UI:AHScaleSave(d.now)
	if d.now == 1 then sz.base = nil end
end

function UI:AHScaleReset()
	sz.drag = nil
	UI:AHScaleSave(1)
	szSet(1)
end

-- color: { r, g, b }; tip: the tooltip's line (translated by the addon). Returns the button.
function UI:AHGrip(frame, color, tip)
	local g = CreateFrame("Button", nil, frame)
	g:SetSize(12, 12)
	g:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	g:SetFrameLevel(frame:GetFrameLevel() + 200) -- over everything in the tab
	local path = "Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-"
	g:SetNormalTexture(path .. "Up")
	g:SetPushedTexture(path .. "Down")
	g:SetHighlightTexture(path .. "Highlight")
	UI:OnLook(g, function()
		for _, t in ipairs({ g:GetNormalTexture(), g:GetPushedTexture(), g:GetHighlightTexture() }) do
			t:SetVertexColor(color[1], color[2], color[3], 1)
		end
	end)
	g:SetScript("OnMouseDown", function(self, button)
		if button ~= "LeftButton" then return end
		GameTooltip:Hide()
		UI:AHScaleStart()
		self:SetScript("OnUpdate", function() UI:AHScaleMove() end)
	end)
	local function stop(self)
		self:SetScript("OnUpdate", nil)
		UI:AHScaleStop()
	end
	g:SetScript("OnMouseUp", stop)
	g:SetScript("OnHide", stop)
	g:SetScript("OnDoubleClick", function(self)
		self:SetScript("OnUpdate", nil)
		UI:AHScaleReset()
	end)
	g:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
		GameTooltip:AddLine(tip or "Drag to resize, double-click to reset")
		GameTooltip:Show()
	end)
	g:SetScript("OnLeave", function(self)
		if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
	end)
	frame:HookScript("OnShow", function() UI:AHScaleHold(frame, true) end)
	frame:HookScript("OnHide", function() UI:AHScaleHold(frame, false) end)
	return g
end

-- Errors (minor 32) ------------------------------------------------------------------------
-- UI:CatchErrors(addon, sv, o) keeps the Lua errors that come from the addon's own files in sv.errors
-- (sv: the addon's account-wide saved table), across reloads: the last UI.ERROR_MAX distinct ones,
-- newest first, the same error counted, not kept twice. One entry: { msg, stack, n (count), t (time of
-- the last one), first (time of the first one), ver (the addon's version), trail (its last steps) }.
-- An error is the addon's when its folder (AddOns/<addon>/) is the first registered one named in the
-- message, then in the stack; a path into Libs/ only counts when no other one follows, so an error in
-- the shared toolkit goes to the addon that called it. The game's ADDON_ACTION_BLOCKED and
-- ADDON_ACTION_FORBIDDEN naming the addon are kept too.
-- How: one handler for all Bencepo addons, in front of the one that was there (geterrorhandler). It only
-- reads the error and the stack and always passes the error on, so the game's error frame and BugSack
-- see everything as before. !BugGrabber keeps the handler to itself (it turns seterrorhandler into a
-- no-op); then the lib listens to its "BugGrabber.BugGrabbed" callback (EventRegistry) instead and reads
-- the error object (BugGrabber:GetErrorByID). Secret values are never read. More than 10 errors in a
-- second stop the catching until it calms down.
-- o.onError(e, first): after an error is kept; first is true the first time this session. Never in
--   combat: it waits until combat ends (the hint, e.g. a toast, is the addon's).
-- UI:Trail(addon, text): one step of the addon (a slash command, a click, a key event), the last
-- UI.TRAIL_MAX per session; every kept error takes a copy.
-- UI:Errors(addon): the kept list (newest first). UI:ClearErrors(addon) empties it.
-- UI:ErrorReport(addon, o): the copyable report text: addon and version, client version and build,
-- locale, then per error its count, times, message, the stack (o.stackLines lines, default 12) and the
-- steps before it; without errors only the version block and a line asking for a description.
UI.ERROR_MAX, UI.TRAIL_MAX, UI.ERRORS_PER_SEC = 10, 15, 10

-- kept on the library table, so a later minor takes over the same state and handler
local errs = UI.errState or { addons = {}, order = {}, trail = {}, seen = {}, queue = {} }
UI.errState = errs

local function errPlain(v)
	if v == nil then return nil end
	if issecretvalue and issecretvalue(v) then return nil end
	if type(v) ~= "string" then
		local ok, s = pcall(tostring, v)
		if not ok or (issecretvalue and issecretvalue(s)) then return nil end
		v = s
	end
	return v
end

local function errVersion(addon)
	local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
	if not get then return "?" end
	local ok, v = pcall(get, addon, "Version")
	return ok and type(v) == "string" and v or "?"
end

-- the registered addon an error belongs to; text: message and stack, slashes made forward
local function errOwner(text)
	local lib
	for name, rest in text:gmatch("AddOns/([^/\n]+)/([^\n]*)") do
		if errs.addons[name] then
			if rest:sub(1, 5) ~= "Libs/" then return name end
			lib = lib or name
		end
	end
	return lib
end

local function errStack(stack, lines)
	if not stack then return nil end
	local out, n = {}, 0
	for line in stack:gmatch("[^\n]+") do
		n = n + 1
		if n > (lines or 12) then
			out[#out + 1] = "..."
			break
		end
		out[#out + 1] = line
	end
	return table.concat(out, "\n")
end

local function errFlush()
	if InCombatLockdown and InCombatLockdown() then return end
	local q = errs.queue
	errs.queue = {}
	for _, it in ipairs(q) do
		local a = errs.addons[it[1]]
		if a and a.o.onError then pcall(a.o.onError, it[2], it[3]) end
	end
end

local function errKeep(name, msg, stack)
	local a = errs.addons[name]
	if not a then return end
	local list = a.sv.errors
	if type(list) ~= "table" then
		list = {}
		a.sv.errors = list
	end
	local now = time and time() or 0
	local e
	for i, x in ipairs(list) do
		if type(x) == "table" and x.msg == msg then
			e = table.remove(list, i)
			break
		end
	end
	if e then
		e.n, e.t = (tonumber(e.n) or 1) + 1, now
		e.stack = stack or e.stack
	else
		e = { msg = msg, stack = stack, n = 1, t = now, first = now }
	end
	e.ver = errVersion(name)
	local trail = {}
	for i, s in ipairs(errs.trail[name] or {}) do trail[i] = s end
	e.trail = trail
	table.insert(list, 1, e)
	for i = #list, UI.ERROR_MAX + 1, -1 do list[i] = nil end
	local key = name .. "\0" .. msg
	local first = not errs.seen[key]
	errs.seen[key] = true
	if a.o.onError then
		errs.queue[#errs.queue + 1] = { name, e, first }
		errFlush()
	end
end

-- one error from any source; returns nothing and never fails
function UI.errCatch(msg, stack)
	local now = GetTime and GetTime() or 0
	errs.budget = math.min(UI.ERRORS_PER_SEC, (errs.budget or UI.ERRORS_PER_SEC)
		+ (now - (errs.budgetAt or now)) * UI.ERRORS_PER_SEC)
	errs.budgetAt = now
	if errs.budget < 1 then return end
	errs.budget = errs.budget - 1
	msg, stack = errPlain(msg), errPlain(stack)
	if not msg then return end
	msg = msg:sub(1, 1000)
	local m, s = msg:gsub("\\", "/"), stack and stack:gsub("\\", "/")
	local name = errOwner(m) or (s and errOwner(s))
	if name then errKeep(name, msg, errStack(stack, 30)) end
end

-- the game's taint messages for our addons (BugGrabber takes these over when it is there)
local function errBlocked(event, addonName, func)
	if BugGrabber then return end
	local name = errPlain(addonName)
	if not (name and errs.addons[name]) then return end
	errKeep(name, ("%s: %s tried to call the protected function '%s'."):format(event, name,
		errPlain(func) or "?"), nil)
end

local function errInstall()
	if not errs.frame and CreateFrame then
		local f = CreateFrame("Frame")
		errs.frame = f
		f:RegisterEvent("PLAYER_REGEN_ENABLED")
		f:RegisterEvent("ADDON_ACTION_BLOCKED")
		f:RegisterEvent("ADDON_ACTION_FORBIDDEN")
	end
	if errs.frame then
		errs.frame:SetScript("OnEvent", function(_, event, ...)
			if event == "PLAYER_REGEN_ENABLED" then
				errFlush()
			else
				pcall(errBlocked, event, ...)
			end
		end)
	end
	if not errs.bugGrabber and EventRegistry and EventRegistry.RegisterCallback then
		errs.bugGrabber = true
		EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", function(_, id)
			local bg = BugGrabber
			if not (bg and bg.GetErrorByID) then return end
			local ok, e = pcall(bg.GetErrorByID, bg, id)
			if ok and type(e) == "table" then pcall(UI.errCatch, e.message, e.stack) end
		end, errs)
	end
	if not errs.handler and geterrorhandler and seterrorhandler and not BugGrabber then
		local prev = geterrorhandler()
		errs.handler = function(msg, ...)
			-- BugGrabber, loaded later, reports through its callback
			if not BugGrabber then
				pcall(UI.errCatch, msg, debugstack and errPlain(debugstack(2)))
			end
			if prev then return prev(msg, ...) end
		end
		seterrorhandler(errs.handler)
	end
end

function UI:CatchErrors(addon, sv, o)
	if type(addon) ~= "string" or type(sv) ~= "table" then return end
	if type(sv.errors) ~= "table" then sv.errors = {} end
	if not errs.addons[addon] then errs.order[#errs.order + 1] = addon end
	errs.addons[addon] = { sv = sv, o = o or {} }
	errInstall()
end

function UI:Trail(addon, text)
	text = errPlain(text)
	if type(addon) ~= "string" or not text then return end
	local t = errs.trail[addon]
	if not t then
		t = {}
		errs.trail[addon] = t
	end
	local at = date and date("%H:%M:%S") or ""
	t[#t + 1] = at .. " " .. text:sub(1, 200)
	while #t > UI.TRAIL_MAX do table.remove(t, 1) end
end

function UI:Errors(addon)
	local a = errs.addons[addon]
	return a and a.sv.errors or {}
end

function UI:ClearErrors(addon)
	local a = errs.addons[addon]
	if a then a.sv.errors = {} end
	for k in pairs(errs.seen) do
		if k:sub(1, #addon + 1) == addon .. "\0" then errs.seen[k] = nil end
	end
end

function UI:ErrorReport(addon, o)
	o = o or {}
	local out = {}
	local function add(s) out[#out + 1] = s end
	local ver, build, _, toc = "?", "?", nil, "?"
	if GetBuildInfo then ver, build, _, toc = GetBuildInfo() end
	add(("%s %s"):format(addon, errVersion(addon)))
	add(("WoW %s (%s, %s), %s"):format(tostring(ver), tostring(build), tostring(toc),
		GetLocale and GetLocale() or "?"))
	local list = UI:Errors(addon)
	if #list == 0 then
		add("")
		add(o.none or "No errors caught. Please describe what happened.")
		return table.concat(out, "\n")
	end
	for i, e in ipairs(list) do
		add("")
		local when = date and e.t and date("%d %b %Y %H:%M", e.t) or ""
		local n = tonumber(e.n) or 1
		add(("%d) %s%s, %s %s"):format(i, n > 1 and ("x" .. n .. ", last ") or "", when,
			addon, tostring(e.ver or "?")))
		add(tostring(e.msg))
		local s = errStack(e.stack, o.stackLines or 12)
		if s and s ~= "" then add(s) end
		if type(e.trail) == "table" and #e.trail > 0 then
			add("Steps before it:")
			for _, step in ipairs(e.trail) do add("  " .. tostring(step)) end
		end
	end
	return table.concat(out, "\n")
end

-- What's new (minor 32) --------------------------------------------------------------------
-- UI:WhatsNewDue(addon, sv, key): true once per version and account after an update. The first run
-- (nothing saved yet) only notes the version; a dev checkout (the version still reads
-- "@project-version@") never counts. key: the saved field (default "whatsNewSeen"). The caller shows
-- the window a few seconds after login and outside combat, and only when its switch is on.
function UI:WhatsNewDue(addon, sv, key)
	if type(sv) ~= "table" then return false end
	key = key or "whatsNewSeen"
	local v = errVersion(addon)
	if v == "?" or v:find("@", 1, true) then return false end
	local seen = sv[key]
	sv[key] = v
	return seen ~= nil and seen ~= v
end

-- Settings strings (minor 32) --------------------------------------------------------------
-- UI:Export(addon, data, version): one line of text, "BUI1:<addon>:<body>:<sum>". body is "c" and
-- base64 of deflated CBOR (C_EncodingUtil) where the client has it, else "s" and base64 of the
-- toolkit's own plain serialisation; sum: an Adler-32 of the body, 8 hex digits. version: the
-- addon's own settings format number, so an older addon can refuse a newer string.
-- data: strings, numbers, booleans and tables of them (no functions, no cycles).
-- UI:Import(addon, text, version): data, version on success; nil, reason, detail otherwise. Reasons:
--   "empty", "broken" (not a settings string or damaged), "foreign" (detail: the addon it is for),
--   "newer" (made by a newer format; detail: its version), "codec" (compressed, this client cannot
--   read it). White space and line breaks in the pasted text are ignored.
-- UI:SettingsPick(src, keys): a deep copy of the listed keys. UI:SettingsApply(dst, data, keys): writes
-- the listed keys from data (a value of another type than the one there is skipped); returns how many.
-- UI:SettingsDiff(now, new, keys, fmt): the rows { key, label, now, new } that differ, as texts (a list
-- as "N entries"); keys: { key, ... } or { { key, label }, ... }; fmt(key, value) may give a text.
do
	local B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
	local B64I = {}
	for i = 1, 64 do B64I[B64:byte(i)] = i - 1 end

	local function b64enc(s)
		local out = {}
		for i = 1, #s, 3 do
			local a, b, c = s:byte(i, i + 2)
			local n = a * 65536 + (b or 0) * 256 + (c or 0)
			local q1, q2 = math.floor(n / 262144), math.floor(n / 4096) % 64
			local q3, q4 = math.floor(n / 64) % 64, n % 64
			out[#out + 1] = B64:sub(q1 + 1, q1 + 1) .. B64:sub(q2 + 1, q2 + 1)
				.. (b and B64:sub(q3 + 1, q3 + 1) or "=") .. (c and B64:sub(q4 + 1, q4 + 1) or "=")
		end
		return table.concat(out)
	end

	local function b64dec(s)
		s = s:gsub("=+$", "")
		if #s % 4 == 1 or s:find("[^%w%+/]") then return nil end
		local out = {}
		for i = 1, #s, 4 do
			local n, k = 0, 0
			for j = i, math.min(i + 3, #s) do
				n = n * 64 + B64I[s:byte(j)]
				k = k + 1
			end
			for _ = k + 1, 4 do n = n * 64 end
			local c1, c2, c3 = math.floor(n / 65536), math.floor(n / 256) % 256, n % 256
			out[#out + 1] = string.char(c1) .. (k > 2 and string.char(c2) or "") .. (k > 3 and string.char(c3) or "")
		end
		return table.concat(out)
	end

	local function adler(s)
		local a, b = 1, 0
		for i = 1, #s do
			a = (a + s:byte(i)) % 65521
			b = (b + a) % 65521
		end
		return ("%08x"):format(b * 65536 + a)
	end

	-- the plain serialisation: S<len>:<bytes>, N<number>;, B (true), b (false), T<pairs>t, keys sorted
	local function ser(v, out, depth)
		local tv = type(v)
		if tv == "string" then
			out[#out + 1] = "S" .. #v .. ":" .. v
		elseif tv == "number" then
			if v ~= v or v == math.huge or v == -math.huge then error("bad number") end
			out[#out + 1] = ("N%.17g;"):format(v)
		elseif tv == "boolean" then
			out[#out + 1] = v and "B" or "b"
		elseif tv == "table" then
			if depth > 20 then error("too deep") end
			local keys = {}
			for k in pairs(v) do
				local tk = type(k)
				if tk ~= "string" and tk ~= "number" and tk ~= "boolean" then error("bad key") end
				keys[#keys + 1] = k
			end
			table.sort(keys, function(x, y)
				local tx, ty = type(x), type(y)
				if tx ~= ty then return tx < ty end
				if tx == "boolean" then return (not x) and y end
				return x < y
			end)
			out[#out + 1] = "T"
			for _, k in ipairs(keys) do
				ser(k, out, depth + 1)
				ser(v[k], out, depth + 1)
			end
			out[#out + 1] = "t"
		else
			error("bad value")
		end
	end

	-- reads one value at i; returns value, next index (nil on anything unexpected)
	local function deser(s, i, depth)
		local c = s:sub(i, i)
		if c == "S" then
			local len, j = s:match("^(%d+):()", i + 1)
			len = tonumber(len)
			if not len or j + len - 1 > #s then return nil end
			return s:sub(j, j + len - 1), j + len
		elseif c == "N" then
			local num, j = s:match("^([%d%.eE%+%-]+);()", i + 1)
			num = tonumber(num)
			if not num then return nil end
			return num, j
		elseif c == "B" then
			return true, i + 1
		elseif c == "b" then
			return false, i + 1
		elseif c == "T" then
			if depth > 20 then return nil end
			local t = {}
			i = i + 1
			while s:sub(i, i) ~= "t" do
				if i > #s then return nil end
				local k, v
				k, i = deser(s, i, depth + 1)
				if k == nil then return nil end
				v, i = deser(s, i, depth + 1)
				if v == nil then return nil end
				t[k] = v
			end
			return t, i + 1
		end
		return nil
	end

	local function codec()
		local E = C_EncodingUtil
		return E and E.SerializeCBOR and E.DeserializeCBOR and E.CompressString and E.DecompressString
			and E.EncodeBase64 and E.DecodeBase64 and E
	end

	function UI:Export(addon, data, version)
		local payload = { v = tonumber(version) or 1, a = addon, d = data }
		local body
		local E = codec()
		if E then
			local ok, s = pcall(function()
				return E.EncodeBase64(E.CompressString(E.SerializeCBOR(payload)))
			end)
			if ok and type(s) == "string" then body = "c" .. s end
		end
		if not body then
			local out = {}
			ser(payload, out, 0)
			body = "s" .. b64enc(table.concat(out))
		end
		return ("BUI1:%s:%s:%s"):format(addon, body, adler(body))
	end

	function UI:Import(addon, text, version)
		if type(text) ~= "string" then return nil, "empty" end
		text = text:gsub("%s+", "")
		if text == "" then return nil, "empty" end
		local who, body, sum = text:match("^BUI1:([^:]+):([cs][%w%+/=]+):(%x%x%x%x%x%x%x%x)$")
		if not who then return nil, "broken" end
		if who ~= addon then return nil, "foreign", who end
		if adler(body) ~= sum:lower() then return nil, "broken" end
		local payload
		if body:sub(1, 1) == "c" then
			local E = codec()
			if not E then return nil, "codec" end
			local ok, p = pcall(function()
				return E.DeserializeCBOR(E.DecompressString(E.DecodeBase64(body:sub(2))))
			end)
			if ok then payload = p end
		else
			local raw = b64dec(body:sub(2))
			if raw then
				local ok, p, nxt = pcall(deser, raw, 1, 0)
				if ok and nxt == #raw + 1 then payload = p end
			end
		end
		if type(payload) ~= "table" or payload.a ~= addon or type(payload.v) ~= "number" then
			return nil, "broken"
		end
		if payload.v > (tonumber(version) or 1) then return nil, "newer", payload.v end
		return payload.d, payload.v
	end

	local function copy(v)
		if type(v) ~= "table" then return v end
		local t = {}
		for k, x in pairs(v) do t[k] = copy(x) end
		return t
	end
	local function keyOf(k) if type(k) == "table" then return k[1], k[2] end return k, k end

	function UI:SettingsPick(src, keys)
		local out = {}
		for _, k in ipairs(keys or {}) do
			local key = keyOf(k)
			if src[key] ~= nil then out[key] = copy(src[key]) end
		end
		return out
	end

	function UI:SettingsApply(dst, data, keys)
		local n = 0
		if type(data) ~= "table" then return 0 end
		for _, k in ipairs(keys or {}) do
			local key = keyOf(k)
			local v = data[key]
			if v ~= nil and (dst[key] == nil or type(dst[key]) == type(v)) then
				local new, old = copy(v), dst[key]
				if type(new) == "table" and type(old) == "table" then
					for ok in pairs(old) do old[ok] = nil end
					for nk, nv in pairs(new) do old[nk] = nv end
				else
					dst[key] = new
				end
				n = n + 1
			end
		end
		return n
	end

	local function same(a, b)
		if type(a) ~= type(b) then return false end
		if type(a) ~= "table" then return a == b end
		for k, v in pairs(a) do if not same(v, b[k]) then return false end end
		for k in pairs(b) do if a[k] == nil then return false end end
		return true
	end

	local function show(v)
		if type(v) == "table" then
			local n = 0
			for _ in pairs(v) do n = n + 1 end
			return n == 1 and "1 entry" or (n .. " entries")
		end
		if v == nil then return "-" end
		return tostring(v)
	end

	function UI:SettingsDiff(now, new, keys, fmt)
		local rows = {}
		if type(new) ~= "table" then return rows end
		for _, k in ipairs(keys or {}) do
			local key, label = keyOf(k)
			local a, b = now and now[key], new[key]
			if b ~= nil and not same(a, b) then
				rows[#rows + 1] = { key = key, label = label,
					now = (fmt and fmt(key, a)) or show(a), new = (fmt and fmt(key, b)) or show(b) }
			end
		end
		return rows
	end
end

-- Tabs (minor 33) --------------------------------------------------------------------------------
-- For the larger settings windows: CreateWindow{ tabs = true, site = url, ... } gives a centred header
-- (the round logo next to the name in Cinzel, the version and opts.subtitle below; What's new, Report
-- a bug and Website as round buttons on the left, the X on the right) and a tab bar under it.
--   local tab = win:Tab("alerts", "Alerts", "bell") -- key, short label, art icon; again: switch to it
--   win:Section(...) / win:Banner(h)                -- go into the tab made or picked last (tab:Section too)
--   win:SelectTab("alerts")                          -- e.g. from a button elsewhere
--   win:Footer({ actions = { { "Preview", fn, tip, "play", primary = true } } })
-- Sections inside a tab are always open: a centred Cinzel title with lines fading out to both sides,
-- then the controls. The window is as tall as the tallest tab, so switching never makes it jump, and
-- at least as wide as the tab bar needs. The last tab is kept in opts.db.uiTab.
local TAB_HEAD, TAB_BAR, TAB_FOOT, TSEC_HEAD, TSEC_GAP = 84, 54, 46, 28, 8
-- minor 34: the page switch inside a tab: its room under the tab bar and the pill's height
local SUB_BAR, SUB_H = 40, 26

local function logoOf(addon, logo)
	return logo or ("Interface\\AddOns\\" .. addon .. "\\Icons\\logo")
end

-- a centred title with lines fading out to the left and right; returns the frame (height TSEC_HEAD)
local function fadeTitle(parent, T, art, text, size)
	local head = CreateFrame("Frame", nil, parent)
	head:SetHeight(TSEC_HEAD)
	local fs = head:CreateFontString(nil, "OVERLAY")
	titleFont(fs, art, size or 13, "GameFontNormal")
	fs:SetPoint("CENTER", 0, 0)
	fs:SetTextColor(T.text[1], T.text[2], T.text[3])
	fs:SetText(text)
	local l = head:CreateTexture(nil, "ARTWORK")
	l:SetTexture(WHITE)
	l:SetHeight(1)
	l:SetPoint("LEFT", head, "LEFT", 8, 0)
	l:SetPoint("RIGHT", fs, "LEFT", -12, 0)
	fade(l, T.accent, 0, 0.45)
	local r = head:CreateTexture(nil, "ARTWORK")
	r:SetTexture(WHITE)
	r:SetHeight(1)
	r:SetPoint("LEFT", fs, "RIGHT", 12, 0)
	r:SetPoint("RIGHT", head, "RIGHT", -8, 0)
	fade(r, T.accent, 0.45, 0)
	head.fs = fs
	return head
end
UI.fadeTitle = fadeTitle

local function versionOf(addon)
	local get = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
	local ok, v = false, nil
	if get then ok, v = pcall(get, addon, "Version") end
	if not ok or type(v) ~= "string" or v == "" or v:find("@", 1, true) then return nil end
	return v
end
UI.versionOf = versionOf

function Window:TabHeader(opts)
	local T, art, addon = self.T, self.art, opts.addon
	local LOGO = 40
	local title = self:CreateFontString(nil, "OVERLAY")
	titleFont(title, art, 22)
	title:SetTextColor(T.text[1], T.text[2], T.text[3])
	title:SetText(opts.title or addon)
	title:SetPoint("CENTER", self, "TOP", (LOGO + 10) / 2, -34)
	local logo = self:CreateTexture(nil, "ARTWORK")
	logo:SetTexture(logoOf(addon, opts.logo))
	logo:SetSize(LOGO, LOGO)
	logo:SetPoint("RIGHT", title, "LEFT", -10, 0)
	local ring = artTex(self, art, "ring", "OVERLAY", LOGO + 6, { T.accent[1], T.accent[2], T.accent[3], 0.55 })
	ring:SetPoint("CENTER", logo, "CENTER")
	local glow = artTex(self, art, "glow", "BACKGROUND", 96, { T.accent[1], T.accent[2], T.accent[3], 0.25 })
	glow:SetDrawLayer("BACKGROUND", 2)
	glow:SetPoint("CENTER", logo, "CENTER")
	local v = versionOf(addon)
	local line = (v and opts.subtitle and opts.subtitle ~= v) and (v .. " \194\183 " .. opts.subtitle) or v or opts.subtitle
	if line then
		local sub = self:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		sub:SetPoint("TOP", self, "TOP", 0, -60)
		sub:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
		sub:SetText(line)
	end
	self.headTitle = title
	local list = {}
	list[1] = roundButton(self, "sparkle", 30, "What's new", "The changes of this version.", function()
		UI:ShowWhatsNew(addon)
	end)
	list[2] = roundButton(self, "bug", 30, "Report a bug", "Shows the link to the bug reports and what to copy into them.", function()
		if UI.reg and UI.reg[addon] then return UI:ShowBugReport(addon) end
		if opts.bugUrl then UI:ShowLink(T, "Report a bug", opts.bugUrl, "Copy with Ctrl+C. No GitHub account? Comment on CurseForge.") end
	end)
	local site = opts.site or (UI.reg and UI.reg[addon] and UI.reg[addon].site)
	if site then
		list[3] = roundButton(self, "compass", 30, "Website", "Shows the link to " .. addon .. "'s page to copy.", function()
			UI:ShowLink(T, "Website", site, "Copy with Ctrl+C.")
		end)
	end
	local close = roundButton(self, "close", 30, CLOSE or "Close", nil, function() self:Hide() end)
	self.headClose = close
	-- minor 35: at least HEAD_GAP between the buttons and the logo's ring (LOGO + 6, left of the name;
	-- name and logo are centred together)
	local half = (LOGO + 10) / 2
	fitHeadButtons(self, list, close, { y = -31, size = 30, step = 6, margin = 14, minSize = 22, minStep = 4,
		minMargin = 8, closeMargin = 14,
		crest = function() return (title:GetStringWidth() or 0) / 2 - half + 10 + LOGO + 3 end,
		right = function() return half + (title:GetStringWidth() or 0) / 2 + HEAD_GAP + 14 + 30 end })
	-- lines under the header and under the tab bar
	for _, y in ipairs({ TAB_HEAD, TAB_HEAD + TAB_BAR }) do
		local l = self:CreateTexture(nil, "ARTWORK")
		l:SetTexture(WHITE)
		l:SetHeight(1)
		l:SetPoint("TOPLEFT", 1, -y)
		l:SetPoint("TOPRIGHT", -1, -y)
		l:SetVertexColor(T.line[1], T.line[2], T.line[3], 1)
	end
	local bar = CreateFrame("Frame", nil, self)
	bar:SetPoint("TOPLEFT", 0, -TAB_HEAD)
	bar:SetPoint("TOPRIGHT", 0, -TAB_HEAD)
	bar:SetHeight(TAB_BAR)
	self.tabBar = bar
	self.tabs = {}
	-- the tabs' sections lie in a scroll frame: a tab taller than the screen scrolls with the wheel
	local sf = CreateFrame("ScrollFrame", nil, self)
	sf:SetPoint("TOPLEFT", 0, -TAB_HEAD - TAB_BAR - 1)
	sf:SetPoint("BOTTOMRIGHT", 0, 0)
	local body = CreateFrame("Frame", nil, sf)
	body:SetSize(opts.width or 500, 10)
	sf:SetScrollChild(body)
	sf:EnableMouseWheel(true)
	sf:SetScript("OnMouseWheel", function(f, d)
		local max = f:GetVerticalScrollRange() or 0
		f:SetVerticalScroll(math.max(0, math.min(max, (f:GetVerticalScroll() or 0) - d * 40)))
	end)
	self.tabScroll, self.tabBody = sf, body
	self.contentTop = -TAB_HEAD - TAB_BAR - 8
	headBar(self, TAB_HEAD - 1, 24)
end

local function paintTab(win, t)
	local T = win.T
	local on = win.shownTab == t
	local c = (on or t.hover) and (on and T.accent or T.text) or T.muted
	t.button.icon:SetVertexColor(c[1], c[2], c[3], 1)
	t.button.fs:SetTextColor(c[1], c[2], c[3])
	t.button.line:SetShown(on)
end

local function layoutTabBar(win)
	local total, gap = 0, 4
	for _, t in ipairs(win.tabs) do total = total + t.button:GetWidth() + gap end
	total = total - gap
	-- never cut a label: the window grows to the tab bar
	if total + 40 > win:GetWidth() then win:SetWidth(total + 40) end
	local x = math.floor((win:GetWidth() - total) / 2)
	for _, t in ipairs(win.tabs) do
		t.button:ClearAllPoints()
		t.button:SetPoint("TOPLEFT", win.tabBar, "TOPLEFT", x, 0)
		x = x + t.button:GetWidth() + gap
		paintTab(win, t)
	end
end
UI.layoutTabBar = layoutTabBar -- minor 35: the header centres the tabs again after it widened the window

function UI.layoutTabs(win)
	local w = win:GetWidth()
	local body = win.tabBody
	local tallest, shownH = 0, 0
	-- one tab or one page of a tab: its sections one under the other; returns its height
	local function stack(sections, shown)
		local y = -8
		for _, sec in ipairs(sections) do
			if sec.headFrame then
				sec.headFrame:ClearAllPoints()
				sec.headFrame:SetPoint("TOPLEFT", body, "TOPLEFT", 12, y)
				sec.headFrame:SetWidth(w - 24)
				sec.headFrame:SetShown(shown)
				y = y - TSEC_HEAD
			end
			sec:ClearAllPoints()
			if sec.isBanner then
				sec:SetPoint("TOPLEFT", body, "TOPLEFT", 12, y)
				sec:SetSize(w - 24, sec.h)
			else
				sec:SetPoint("TOPLEFT", body, "TOPLEFT", 0, y)
				sec:SetSize(w, sec.h)
			end
			sec.open = shown
			sec:SetShown(shown)
			y = y - sec.h - TSEC_GAP
		end
		return -y
	end
	local sub = 0 -- the page switch's room under the tab bar, while the shown tab has pages
	for _, tab in ipairs(win.tabs) do
		local shown = tab == win.shownTab
		if tab.pages then
			-- minor 34: every page counts on its own, the switch's room on top of it
			for _, page in ipairs(tab.pages) do
				local on = shown and page == tab.shownPage
				local ph = stack(page.sections, on)
				tallest = math.max(tallest, ph + SUB_BAR)
				if on then shownH = ph end
			end
			if tab.switch then
				tab.switch:SetShown(shown)
				if shown then tab.switch:Layout() end
			end
			if shown then sub = SUB_BAR end
		else
			local th = stack(tab.sections, shown)
			tallest = math.max(tallest, th)
			if shown then shownH = th end
		end
	end
	local foot = win.footer and TAB_FOOT or 0
	local chrome = TAB_HEAD + TAB_BAR + 1 + foot
	local h = tallest + chrome
	-- never taller than most of the screen: a longer tab scrolls
	local screen = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 0
	if screen and screen > 0 then h = math.min(h, math.floor(screen * 0.85)) end
	win:SetHeight(h)
	body:SetSize(w, math.max(shownH, 10))
	win.tabScroll:ClearAllPoints()
	win.tabScroll:SetPoint("TOPLEFT", 0, -TAB_HEAD - TAB_BAR - 1 - sub)
	win.tabScroll:SetPoint("BOTTOMRIGHT", 0, foot)
	centreLater(win)
end

function Window:SelectTab(key)
	local win = self.win or self
	if not win.tabs then return end
	for _, t in ipairs(win.tabs) do
		if t.key == key then
			win.shownTab = t
			if win.opts.db then win.opts.db.uiTab = key end
			if win.list then win.list:Hide() end
			if win.tabScroll.SetVerticalScroll then win.tabScroll:SetVerticalScroll(0) end
			for _, x in ipairs(win.tabs) do paintTab(win, x) end
			UI.layoutTabs(win)
			win:Refresh()
			return t
		end
	end
end

local TabProto = {}
function TabProto:Section(...) self.win.curTab = self return self.win:Section(...) end
function TabProto:Banner(...) self.win.curTab = self return self.win:Banner(...) end
function TabProto:Select() return self.win:SelectTab(self.key) end

function Window:Tab(key, label, icon)
	local win = self.win or self
	if not win.tabs then return nil end
	for _, t in ipairs(win.tabs) do
		if t.key == key then
			win.curTab = t
			return t
		end
	end
	local T, art = win.T, win.art
	local t = setmetatable({ key = key, label = label, win = win, sections = {} }, { __index = TabProto })
	local b = CreateFrame("Button", nil, win.tabBar)
	b:SetHeight(TAB_BAR)
	b.icon = artTex(b, art, icon or "gear", "ARTWORK", 18)
	b.icon:SetPoint("TOP", 0, -9)
	b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	b.fs:SetPoint("TOP", b.icon, "BOTTOM", 0, -5)
	b.fs:SetText(label)
	b:SetWidth(math.max(64, math.ceil((b.fs:GetStringWidth() or 0) + 24)))
	b.line = b:CreateTexture(nil, "OVERLAY")
	b.line:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
	b.line:SetHeight(2)
	b.line:SetPoint("BOTTOMLEFT", 6, 0)
	b.line:SetPoint("BOTTOMRIGHT", -6, 0)
	b:SetScript("OnClick", function()
		trailStep(win, "tab " .. label)
		win:SelectTab(key)
	end)
	b:SetScript("OnEnter", function() t.hover = true paintTab(win, t) end)
	b:SetScript("OnLeave", function() t.hover = false paintTab(win, t) end)
	t.button = b
	win.tabs[#win.tabs + 1] = t
	win.curTab = t
	local saved = win.opts.db and win.opts.db.uiTab
	if not win.shownTab or saved == key then win.shownTab = t end
	layoutTabBar(win)
	UI.layoutTabs(win)
	return t
end

local function curTab(win)
	return win.curTab or win:Tab("main", win.opts.title or win.opts.addon, "gear")
end

-- where a new section goes: the tab, or with pages (minor 34) the page picked last (else the first)
local function curHolder(tab)
	if not tab.pages then return tab, nil end
	local page = tab.curPage or tab.pages[1]
	return page, page
end

function UI.tabSection(win, key, title, height)
	local tab = curTab(win)
	local holder, page = curHolder(tab)
	local sec = CreateFrame("Frame", nil, win.tabBody)
	adopt(sec, win)
	sec.key, sec.h, sec.open, sec.tab, sec.page = key, height, true, tab, page
	sec.headFrame = fadeTitle(win.tabBody, win.T, win.art, title)
	-- the old field for addons that read it (a plain frame; nothing to click)
	sec.head = sec.headFrame
	holder.sections[#holder.sections + 1] = sec
	win.sections[#win.sections + 1] = sec
	UI.layoutTabs(win)
	return sec
end

function UI.tabBanner(win, height)
	local tab = curTab(win)
	local holder, page = curHolder(tab)
	local b = CreateFrame("Frame", nil, win.tabBody, "BackdropTemplate")
	adopt(b, win)
	b.h, b.isBanner, b.tab, b.page = height, true, tab, page
	flat(b, win.T.bg, win.T.bg)
	table.insert(holder.sections, 1, b)
	win.banner = b
	UI.layoutTabs(win)
	return b
end

-- Pages inside a tab (minor 34) -------------------------------------------------------------------
-- For a tab too long to see at once: a small pill switch, centred under the tab bar, picks one page.
--   local pages = win:Tab("cons"):SubTabs({ { "items", "Items", "bag" }, { "bar", "Bar" }, ... })
--   pages.items:Section(...)          -- or pages[1]; same controls as in a tab
--   win:Tab("cons"):Page("bar")       -- then win:Section(...) goes into that page (for code that gets win)
--   win:SelectPage("cons", "bar")     -- shows the tab on that page
-- Sections the tab had before go into the first page. The page shown last is kept per tab in
-- opts.db.uiPage[tabKey]. The window is as tall as the tallest page or tab (switching never makes it
-- jump), a page taller than most of the screen scrolls.

-- a pill of any width from three pieces of the art's pill (64x32, round ends of 16)
local function pillTex(parent, art, layer, sub)
	local p = {}
	local coords = { { 0, 0.25 }, { 0.25, 0.75 }, { 0.75, 1 } }
	for i = 1, 3 do
		local t = parent:CreateTexture(nil, layer, nil, sub)
		t:SetTexture(art .. "pill")
		t:SetTexCoord(coords[i][1], coords[i][2], 0, 1)
		p[i] = t
	end
	local pill = {}
	function pill.Place(_, x, w, h)
		local cap = h / 2
		for _, t in ipairs(p) do
			t:ClearAllPoints()
			t:SetHeight(h)
		end
		p[1]:SetWidth(cap)
		p[1]:SetPoint("LEFT", parent, "LEFT", x, 0)
		p[3]:SetWidth(cap)
		p[3]:SetPoint("LEFT", parent, "LEFT", x + w - cap, 0)
		p[2]:SetPoint("TOPLEFT", p[1], "TOPRIGHT")
		p[2]:SetPoint("BOTTOMRIGHT", p[3], "BOTTOMLEFT")
	end
	function pill.Color(_, c, a)
		for _, t in ipairs(p) do t:SetVertexColor(c[1], c[2], c[3], a or 1) end
	end
	return pill
end

-- the switch of one tab: a segment per page, each as wide as its text (never cut: the window grows)
local function pageSwitch(win, tab)
	local T, art = win.T, win.art
	local sw = CreateFrame("Frame", nil, win)
	sw:SetHeight(SUB_H)
	local rim, track, thumb = pillTex(sw, art, "BACKGROUND", 1), pillTex(sw, art, "BACKGROUND", 2), pillTex(sw, art, "ARTWORK", 0)
	local segs = {}
	local function paint()
		for _, s in ipairs(segs) do
			local on = tab.shownPage == s.page
			local c = on and T.bg or (s.hover and T.accent or T.text)
			s.fs:SetTextColor(c[1], c[2], c[3])
			s.fs:SetShadowOffset(on and 0 or 1, on and 0 or -1)
			if s.icon then s.icon:SetVertexColor(c[1], c[2], c[3], 1) end
		end
		rim:Color(T.line)
		track:Color(T.well or T.bg)
		thumb:Color(T.accent)
	end
	function sw.Layout()
		local total = 2
		for _, s in ipairs(segs) do
			local tw = math.ceil(s.fs:GetStringWidth() or 0)
			s.w = tw + 28 + (s.icon and 21 or 0)
			total = total + s.w
		end
		total = total + 2
		if total + 40 > win:GetWidth() then win:SetWidth(total + 40) end
		sw:SetWidth(total)
		sw:ClearAllPoints()
		sw:SetPoint("TOP", win, "TOP", 0, -TAB_HEAD - TAB_BAR - 1 - math.floor((SUB_BAR - SUB_H) / 2) - 2)
		rim:Place(0, total, SUB_H)
		track:Place(1, total - 2, SUB_H - 2)
		local x = 2
		for _, s in ipairs(segs) do
			s.b:ClearAllPoints()
			s.b:SetPoint("LEFT", sw, "LEFT", x, 0)
			s.b:SetSize(s.w, SUB_H - 4)
			local tw = math.ceil(s.fs:GetStringWidth() or 0) + (s.icon and 21 or 0)
			s.fs:ClearAllPoints()
			if s.icon then
				s.icon:ClearAllPoints()
				s.icon:SetPoint("LEFT", s.b, "LEFT", math.floor((s.w - tw) / 2), 0)
				s.fs:SetPoint("LEFT", s.icon, "RIGHT", 6, 0)
			else
				s.fs:SetPoint("CENTER", s.b, "CENTER", 0, 0)
			end
			if tab.shownPage == s.page then thumb:Place(x, s.w, SUB_H - 4) end
			x = x + s.w
		end
		paint()
	end
	function sw.Add(_, page, icon)
		local b = CreateFrame("Button", nil, sw)
		local s = { page = page, b = b }
		if icon then s.icon = artTex(b, art, icon, "OVERLAY", 15) end
		s.fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		s.fs:SetText(page.label)
		b:SetScript("OnClick", function()
			trailStep(win, "page " .. tostring(page.label))
			win:SelectPage(tab.key, page.key)
		end)
		b:SetScript("OnEnter", function() s.hover = true paint() end)
		b:SetScript("OnLeave", function() s.hover = false paint() end)
		segs[#segs + 1] = s
	end
	onLook[sw] = paint
	sw:Hide()
	return sw
end

local PageProto = {}
function PageProto:Section(...)
	self.win.curTab, self.tab.curPage = self.tab, self
	return self.win:Section(...)
end
function PageProto:Banner(...)
	self.win.curTab, self.tab.curPage = self.tab, self
	return self.win:Banner(...)
end
function PageProto:Select() return self.win:SelectPage(self.tab.key, self.key) end
function PageProto:Relayout() return self.win:Relayout() end
function PageProto:Refresh() return self.win:Refresh() end
function PageProto:OnRefresh(fn) return self.win:OnRefresh(fn) end

-- list: { { key, label, icon }, ... } (or { key = , label = , icon = }); returns the pages, in order
-- and by key. Called again on the same tab: the pages it has.
function TabProto:SubTabs(list)
	local win = self.win
	if self.pages then return self.pages end
	local pages = {}
	self.switch = pageSwitch(win, self)
	local store = win.opts.db and win.opts.db.uiPage
	for i, it in ipairs(list or {}) do
		local key, label, icon = it[1] or it.key, it[2] or it.label, it[3] or it.icon
		local page = setmetatable({ key = key, label = label or tostring(key), tab = self, win = win,
			T = win.T, art = win.art, sections = {} }, { __index = PageProto })
		pages[i], pages[key] = page, page
		self.switch:Add(page, icon)
		if i == 1 or (type(store) == "table" and store[self.key] == key) then self.shownPage = page end
	end
	if not pages[1] then return pages end
	-- what the tab already held goes into the first page
	for _, sec in ipairs(self.sections) do
		sec.page = pages[1]
		pages[1].sections[#pages[1].sections + 1] = sec
	end
	wipe(self.sections)
	self.pages = pages
	win.curTab, self.curPage = self, nil
	UI.layoutTabs(win)
	return pages
end

-- picks a page: the sections made next on this tab go into it (also through win:Section)
function TabProto:Page(key)
	local page = self.pages and self.pages[key]
	self.win.curTab = self
	if page then self.curPage = page end
	return page
end

function Window:SelectPage(tabKey, pageKey)
	local win = self.win or self
	local tab
	for _, t in ipairs(win.tabs or {}) do
		if t.key == tabKey then tab = t end
	end
	local page = tab and tab.pages and tab.pages[pageKey]
	if not page then return win:SelectTab(tabKey) end
	tab.shownPage = page
	local db = win.opts.db
	if db then
		if type(db.uiPage) ~= "table" then db.uiPage = {} end
		db.uiPage[tab.key] = page.key
	end
	if win.shownTab ~= tab then
		win:SelectTab(tabKey)
		return page
	end
	if win.list then win.list:Hide() end
	if win.tabScroll.SetVerticalScroll then win.tabScroll:SetVerticalScroll(0) end
	UI.layoutTabs(win)
	win:Refresh()
	return page
end

-- shows the tab (and page) that holds the section with this key and scrolls it into view
function Window:ShowSection(key)
	local win = self.win or self
	for _, sec in ipairs(win.sections or {}) do
		if sec.key == key and sec.tab then
			if sec.page then win:SelectPage(sec.tab.key, sec.page.key) else win:SelectTab(sec.tab.key) end
			if not (C_Timer and C_Timer.After) then return sec end
			C_Timer.After(0, function()
				local body, scroll, head = win.tabBody, win.tabScroll, sec.headFrame or sec
				if head and body and scroll and scroll.SetVerticalScroll and head:GetTop() and body:GetTop() then
					local y = body:GetTop() - head:GetTop() - 8
					local most = scroll.GetVerticalScrollRange and scroll:GetVerticalScrollRange() or y
					scroll:SetVerticalScroll(math.max(0, math.min(y, most)))
				end
			end)
			return sec
		end
	end
end

-- The footer of a tabbed window: o.share (default true) puts Export and Import on the left (the
-- addon's settings string, UI:Register); o.actions = { { text, onClick, tip, icon, primary = true }, ... }
-- on the right, the last one outermost. Returns the footer: footer:AddLeft(frame) and
-- footer:AddRight(frame) place more, footer:Choice(label, width, items, get, set, tip) a labelled
-- dropdown on the left (e.g. the addon's own named profiles).
function Window:Footer(o)
	o = o or {}
	local win = self.win or self
	local T = win.T
	local f = CreateFrame("Frame", nil, win)
	adopt(f, win)
	f:SetPoint("BOTTOMLEFT", 0, 0)
	f:SetPoint("BOTTOMRIGHT", 0, 0)
	f:SetHeight(TAB_FOOT)
	local l = f:CreateTexture(nil, "ARTWORK")
	l:SetTexture(WHITE)
	l:SetHeight(1)
	l:SetPoint("TOPLEFT", 1, 0)
	l:SetPoint("TOPRIGHT", -1, 0)
	l:SetVertexColor(T.line[1], T.line[2], T.line[3], 1)
	local lx, rx = 16, -16
	function f.AddLeft(_, fr, gap)
		fr:ClearAllPoints()
		fr:SetPoint("LEFT", f, "LEFT", lx, 0)
		lx = lx + fr:GetWidth() + (gap or 8)
		return fr
	end
	function f.AddRight(_, fr, gap)
		fr:ClearAllPoints()
		fr:SetPoint("RIGHT", f, "RIGHT", rx, 0)
		rx = rx - fr:GetWidth() - (gap or 8)
		return fr
	end
	function f.Choice(_, label, width, items, get, set, tip, none)
		local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		fs:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
		fs:SetText(label)
		fs:SetWidth(math.ceil(fs:GetStringWidth() or 0) + 2)
		f:AddLeft(fs, 6)
		local b = f:Dropdown(0, 0, "", width, items, get, set, tip, none)
		f:AddLeft(b)
		return b
	end
	local addon = win.opts.addon
	if o.share ~= false then
		f:AddLeft(f:Button("Export", 80, function() UI:ShowExport(addon) end,
			"A text with your settings, to copy to another character or a friend.", "export"))
		f:AddLeft(f:Button("Import", 80, function() UI:ShowImport(addon) end,
			"Paste a settings text: you see what changes before anything is applied.", "copy"))
	end
	for i = #(o.actions or {}), 1, -1 do
		local a = o.actions[i]
		local b = f:Button(a[1], 80, a[2], a[3], a[4])
		if a.primary then
			paint(b, T.accent, nil, T.accent)
			local fs = b:GetFontString()
			if fs then
				fs:SetTextColor(T.bg[1], T.bg[2], T.bg[3])
				fs:SetShadowOffset(0, 0) -- dark text on the accent: the shadow blurs it
			end
			if b.icon then b.icon:SetVertexColor(T.bg[1], T.bg[2], T.bg[3], 1) end
		end
		f:AddRight(b)
	end
	win.footer = f
	if win.tabs then UI.layoutTabs(win) end
	return f
end

-- Shared windows (minor 33) ----------------------------------------------------------------------
-- UI:Register(addon, o), once at login after the saved variables are there:
--   sv        the addon's account-wide saved table: errors, whatsNewSeen, whatsNewOff, offerOff, offerSkip
--   theme     the addon's theme (a table or a function returning it); logo: a texture (default Icons\logo)
--   bugUrl    the new-issue link; site: the addon's web page (the Website button)
--   whatsNew  the lines of WhatsNew.lua: { "p", text } paragraph, { "h", text } section title,
--             { 1, text } bullet, { 2, text } nested bullet
--   share     settings strings: { version = 1, db = function() return savedTable end,
--             keys = { key, { key, label }, ... } or a function, or defaults = DEFAULTS (its keys) with
--             skip = { key = true }; labels = { key = label }; names = { keys with character names, only
--             exported with "Include character names" }; fmt(key, value) -> text; apply(data) instead
--             of copying the keys; after() once applied; reload = false: no reload prompt }
--   offer     the import on new characters: { has() -> this character has its own settings (read now),
--             sources() -> { { key, label }, ... } newest first, data(key) -> that character's part,
--             rows(data) -> { { label, now, new }, ... }, apply(data) }
-- Errors of the addon are caught (UI:CatchErrors) with a toast once per new error and session; What's
-- new and the offer go into one queue for all addons: a few seconds after the loading screen, What's
-- new first, one popup at a time, never opened in combat, "1 of N" over the whole queue.
UI.reg = UI.reg or {}
local queue = UI.popupQueue or { items = {}, total = 0, done = 0 }
UI.popupQueue = queue

local function regOf(addon) return UI.reg[addon] end
local function themeOf(r)
	local t = r and r.theme
	if type(t) == "function" then
		local ok, v = pcall(t)
		t = ok and v or nil
	end
	return type(t) == "table" and t.accent and t or shownT or BASE
end
local function charKey()
	local n = UnitName and UnitName("player") or "?"
	local r = GetRealmName and GetRealmName() or "?"
	return tostring(n) .. "-" .. tostring(r)
end

-- a popup in the look of the approved sketch: the logo and a centred Cinzel title, a line under it,
-- one frame per addon and kind (the controls keep the addon's colours)
local sheets = {}
local function sheet(addon, kind, w)
	local id = addon .. kind
	local f = sheets[id]
	if f then return f, false end
	f = popup("BencepoUI" .. kind .. addon, w, 200)
	for k, fn in pairs(Window) do f[k] = fn end
	f.refreshers, f.art = {}, UI:Art(addon)
	f.opts = { addon = addon }
	f.T = themeOf(regOf(addon))
	f.top:Hide()
	f.close:Hide()
	f.title:Hide()
	f.head = f:CreateFontString(nil, "OVERLAY")
	titleFont(f.head, f.art, 15)
	f.logo = f:CreateTexture(nil, "ARTWORK")
	f.logo:SetSize(24, 24)
	f.logo:SetPoint("RIGHT", f.head, "LEFT", -8, 0)
	f.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	f.sub:SetPoint("TOP", 0, -40)
	f.hline = f:CreateTexture(nil, "ARTWORK")
	f.hline:SetTexture(WHITE)
	f.hline:SetHeight(1)
	f:SetScript("OnHide", function()
		if f.list then f.list:Hide() end
		local d = f.qdone
		f.qdone = nil
		if f.onHide then f.onHide() end
		if d then d() end
	end)
	sheets[id] = f
	return f, true
end

-- paints a sheet for addon r and sets its title; returns the y where the body starts
local function sheetDress(f, r, title, sub)
	local T = themeOf(r)
	f.T = T
	dress(f, T, nil)
	f.title:Hide()
	f.head:SetText(title)
	f.head:SetTextColor(T.text[1], T.text[2], T.text[3])
	f.head:ClearAllPoints()
	f.head:SetPoint("TOP", f, "TOP", 16, -16)
	f.logo:SetTexture(logoOf(r.addon, r.logo))
	f.sub:SetShown(sub ~= nil)
	f.sub:SetText(sub or "")
	f.sub:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	local y = sub and -60 or -46
	f.hline:ClearAllPoints()
	f.hline:SetPoint("TOPLEFT", 1, y)
	f.hline:SetPoint("TOPRIGHT", -1, y)
	f.hline:SetVertexColor(T.line[1], T.line[2], T.line[3], 1)
	for _, b in ipairs(f.buttons) do
		if b.primary then
			paint(b, T.accent, nil, T.accent)
			local fs = b:GetFontString()
			if fs then
				fs:SetTextColor(T.bg[1], T.bg[2], T.bg[3])
				fs:SetShadowOffset(0, 0) -- dark text on the accent: the shadow blurs it
			end
		end
	end
	f:ClearAllPoints()
	f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
	return y
end

local function primaryButton(f, text, width, onClick)
	local b = popupButton(f, text, width, onClick)
	b.primary = true
	b:SetScript("OnLeave", function() local c = f.T.accent b:SetBackdropBorderColor(c[1], c[2], c[3], 1) end)
	return b
end

-- a scrolling read-only (or pasting) text box in a well
local function textBox(f, readOnly)
	local well = CreateFrame("Frame", nil, f, "BackdropTemplate")
	well:SetBackdrop(BACKDROP)
	local sf = CreateFrame("ScrollFrame", nil, well)
	sf:SetPoint("TOPLEFT", 8, -6)
	sf:SetPoint("BOTTOMRIGHT", -8, 6)
	local eb = CreateFrame("EditBox", nil, sf)
	eb:SetMultiLine(true)
	eb:SetAutoFocus(false)
	eb:SetFontObject(GameFontHighlightSmall)
	eb:SetWidth(200)
	sf:SetScrollChild(eb)
	well:SetScript("OnSizeChanged", function(_, w) eb:SetWidth(math.max(40, (w or 200) - 16)) end)
	sf:EnableMouseWheel(true)
	sf:SetScript("OnMouseWheel", function(self, d)
		local max = self:GetVerticalScrollRange() or 0
		self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * 30)))
	end)
	eb:SetScript("OnCursorChanged", function(_, _, y, _, h)
		local top, view = sf:GetVerticalScroll(), sf:GetHeight()
		y = -y
		if y < top then sf:SetVerticalScroll(y) elseif y + h > top + view then sf:SetVerticalScroll(y + h - view) end
	end)
	eb:SetScript("OnEscapePressed", function() f:Hide() end)
	if readOnly then
		eb:SetScript("OnTextChanged", function(self, user)
			if user and self:GetText() ~= well.text then self:SetText(well.text or "") self:HighlightText() end
		end)
	end
	well:EnableMouse(true)
	well:SetScript("OnMouseDown", function() eb:SetFocus() end)
	well.eb, well.sf = eb, sf
	function well.Set(_, text)
		well.text = text
		eb:SetText(text)
		sf:SetVerticalScroll(0)
	end
	f.well = well
	return well
end

-- Report a bug ------------------------------------------------------------------------------------
function UI:ShowBugReport(addon)
	local r = regOf(addon) or { addon = addon }
	local f, new = sheet(addon, "Bug", 560)
	if new then
		f.link = CreateFrame("Frame", nil, f, "BackdropTemplate")
		f.link:SetBackdrop(BACKDROP)
		f.link:SetHeight(24)
		local eb = CreateFrame("EditBox", nil, f.link)
		eb:SetPoint("TOPLEFT", 6, 0)
		eb:SetPoint("BOTTOMRIGHT", -6, 0)
		eb:SetFontObject(GameFontHighlight)
		eb:SetAutoFocus(false)
		eb:SetScript("OnTextChanged", function(self, user)
			if user and self:GetText() ~= f.url then self:SetText(f.url or "") self:HighlightText() end
		end)
		eb:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
		eb:SetScript("OnEscapePressed", function() f:Hide() end)
		f.linkEb = eb
		f.box = textBox(f, true)
		local close = primaryButton(f, CLOSE or "Close", 80, function() f:Hide() end)
		close:SetPoint("BOTTOMRIGHT", -14, 12)
		local all = popupButton(f, "Select all", 90, function()
			f.box.eb:SetFocus()
			f.box.eb:HighlightText()
		end)
		all:SetPoint("RIGHT", close, "LEFT", -8, 0)
		local clear = popupButton(f, "Clear errors", 100, function()
			UI:ClearErrors(f.addon)
			f.box:Set(UI:ErrorReport(f.addon, { stackLines = 6 }))
		end)
		clear:SetPoint("BOTTOMLEFT", 14, 12)
		f.linkNote = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	end
	f.addon = addon
	local y = sheetDress(f, r, "Report a bug", "Copy the text below into a new issue:")
	local T = f.T
	paint(f.link, T.well, nil, T.line)
	f.url = r.bugUrl or ("https://github.com/Bencepo/" .. addon .. "/issues/new")
	f.link:ClearAllPoints()
	f.link:SetPoint("TOPLEFT", 14, y - 10)
	f.link:SetPoint("TOPRIGHT", -14, y - 10)
	f.linkEb:SetText(f.url)
	f.linkEb:SetTextColor(T.accent[1], T.accent[2], T.accent[3])
	f.linkNote:ClearAllPoints()
	f.linkNote:SetPoint("TOPLEFT", f.link, "BOTTOMLEFT", 0, -4)
	f.linkNote:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	f.linkNote:SetText("No GitHub account? Paste it into a comment on CurseForge.")
	f.box:ClearAllPoints()
	f.box:SetPoint("TOPLEFT", 14, y - 56)
	f.box:SetPoint("TOPRIGHT", -14, y - 56)
	f.box:SetHeight(220)
	f:SetHeight(-y + 56 + 220 + 12 + 22 + 14)
	f.box:Set(UI:ErrorReport(addon, { stackLines = 6 }))
	f.box.eb:SetTextColor(T.text[1], T.text[2], T.text[3])
	f:Show()
	f:Raise()
	f.linkEb:SetFocus()
	f.linkEb:HighlightText()
	return f
end

-- What's new ---------------------------------------------------------------------------------------
local function plain(s)
	s = tostring(s or "")
	s = s:gsub("%*%*(.-)%*%*", "%1"):gsub("`", ""):gsub("%[([^%]]-)%]%([^%)]-%)", "%1")
	return s
end

function UI:ShowWhatsNew(addon, o)
	o = o or {}
	local r = regOf(addon) or { addon = addon }
	local f, new = sheet(addon, "News", 520)
	if new then
		f.sf = CreateFrame("ScrollFrame", nil, f)
		f.body = CreateFrame("Frame", nil, f.sf)
		f.sf:SetScrollChild(f.body)
		f.sf:EnableMouseWheel(true)
		f.sf:SetScript("OnMouseWheel", function(self, d)
			local max = self:GetVerticalScrollRange() or 0
			self:SetVerticalScroll(math.max(0, math.min(max, self:GetVerticalScroll() - d * 40)))
		end)
		f.parts = {}
		local close = primaryButton(f, CLOSE or "Close", 80, function() f:Hide() end)
		close:SetPoint("BOTTOMRIGHT", -14, 12)
		f.flineTop = f:CreateTexture(nil, "ARTWORK")
		f.flineTop:SetTexture(WHITE)
		f.flineTop:SetHeight(1)
		f.flineTop:SetPoint("BOTTOMLEFT", 1, 46)
		f.flineTop:SetPoint("BOTTOMRIGHT", -1, 46)
		f.switch = f:Check(14, 0, "Show after an update", "Opens this window once after each update of " .. addon .. ".",
			function() local rr = regOf(f.addon) return not (rr and rr.sv and rr.sv.whatsNewOff) end,
			function(v) local rr = regOf(f.addon) if rr and rr.sv then rr.sv.whatsNewOff = (not v) or nil end end)
		f.switch:ClearAllPoints()
		f.switch:SetPoint("BOTTOMLEFT", 16, 17)
	end
	f.addon = addon
	local v = versionOf(addon)
	local count = o.total and o.total > 1 and ("  \194\183  " .. o.index .. " of " .. o.total) or ""
	local y = sheetDress(f, r, "What's new in " .. addon .. (v and (" " .. v) or "") .. count, nil)
	local T = f.T
	f.flineTop:SetVertexColor(T.line[1], T.line[2], T.line[3], 1)
	for _, p in ipairs(f.parts) do p:Hide() end
	local used = 0
	local function part(kind)
		used = used + 1
		local p = f.parts[used]
		if p and p.kind ~= kind then p = nil end
		if not p then
			if kind == "h" then
				p = fadeTitle(f.body, T, f.art, "", 12)
			else
				p = CreateFrame("Frame", nil, f.body)
				p.fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
				p.fs:SetJustifyH("LEFT")
				p.fs:SetWordWrap(true)
				p.dot = artTex(p, f.art, "circle", "ARTWORK", 5)
			end
			p.kind = kind
			if f.parts[used] then f.parts[used]:Hide() end
			f.parts[used] = p
		end
		return p
	end
	local W = 520 - 28 - 8
	f.body:SetWidth(W)
	local yy = 0
	local lines = r.whatsNew or {}
	if #lines == 0 then lines = { { "p", "No notes for this version." } } end
	for _, l in ipairs(lines) do
		local kind, text = l[1], plain(l[2])
		if kind == "h" then
			local p = part("h")
			p.fs:SetText(text)
			p.fs:SetTextColor(T.text[1], T.text[2], T.text[3])
			p:ClearAllPoints()
			p:SetPoint("TOPLEFT", 0, yy - 4)
			p:SetWidth(W)
			p:Show()
			yy = yy - 4 - TSEC_HEAD
		else
			local p = part("t")
			local indent = kind == 2 and 30 or (kind == 1 and 14 or 0)
			p:ClearAllPoints()
			p:SetPoint("TOPLEFT", indent, yy - 3)
			p:SetWidth(W - indent)
			p.fs:ClearAllPoints()
			p.fs:SetPoint("TOPLEFT", 0, 0)
			p.fs:SetWidth(W - indent)
			p.fs:SetText(text)
			local c = kind == "p" and T.muted or T.text
			p.fs:SetTextColor(c[1], c[2], c[3])
			p.dot:SetShown(kind ~= "p")
			p.dot:ClearAllPoints()
			p.dot:SetPoint("TOPRIGHT", p, "TOPLEFT", -6, -5)
			p.dot:SetVertexColor(T.accent[1], T.accent[2], T.accent[3], 1)
			local h = math.ceil(p.fs:GetStringHeight() or 12)
			p:SetHeight(h)
			p:Show()
			yy = yy - 3 - h - 3
		end
	end
	f.body:SetHeight(-yy + 6)
	local maxH = math.floor((UIParent:GetHeight() or 768) * 0.7)
	local bodyH = math.min(-yy + 8, maxH + y - 8 - 48)
	f.sf:ClearAllPoints()
	f.sf:SetPoint("TOPLEFT", 18, y - 8)
	f.sf:SetPoint("TOPRIGHT", -18, y - 8)
	f.sf:SetHeight(bodyH)
	f.sf:SetVerticalScroll(0)
	f:SetHeight(-y + 8 + bodyH + 8 + 48)
	f:Refresh()
	f.qdone = o.done or f.qdone -- shown again by its button while the queue waits for it
	f:Show()
	f:Raise()
	return f
end

-- Settings strings: export and import ------------------------------------------------------------
local function humanize(key)
	local s = tostring(key):gsub("(%l)(%u)", "%1 %2"):gsub("(%a)(%d)", "%1 %2"):gsub("_", " ")
	s = s:lower()
	return s:sub(1, 1):upper() .. s:sub(2)
end

local NOT_SHARED = { errors = true, whatsNewSeen = true, whatsNewOff = true, offerOff = true, offerSkip = true,
	uiSections = true, uiTab = true, uiPage = true, minimap = true }
local function shareKeys(r, withNames)
	local sh = r.share or {}
	local keys = sh.keys
	if type(keys) == "function" then keys = keys() end
	local out, seen = {}, {}
	local function add(k)
		local key = type(k) == "table" and k[1] or k
		if seen[key] or NOT_SHARED[key] then return end
		seen[key] = true
		local label = type(k) == "table" and k[2] or (sh.labels and sh.labels[key]) or humanize(key)
		out[#out + 1] = { key, label }
	end
	if type(keys) == "table" then
		for _, k in ipairs(keys) do add(k) end
	elseif type(sh.defaults) == "table" then
		local list = {}
		for k in pairs(sh.defaults) do
			if type(k) == "string" and not NOT_SHARED[k] and not (sh.skip and sh.skip[k])
				and not k:lower():find("pos") and not k:lower():find("point") then
				list[#list + 1] = k
			end
		end
		table.sort(list)
		for _, k in ipairs(list) do add(k) end
	end
	if withNames and type(sh.names) == "table" then for _, k in ipairs(sh.names) do add(k) end end
	return out
end

local function shareDb(r)
	local sh = r.share or {}
	local db = type(sh.db) == "function" and sh.db() or sh.db
	return type(db) == "table" and db or {}
end

local function fmtValue(r, key, v)
	local sh = r.share or {}
	if sh.fmt then
		local ok, t = pcall(sh.fmt, key, v)
		if ok and t ~= nil then return tostring(t) end
	end
	if v == nil then return "-" end
	if type(v) == "boolean" then return v and "On" or "Off" end
	if type(v) == "number" then
		if v == math.floor(v) then return tostring(v) end
		return (("%.2f"):format(v):gsub("0+$", ""):gsub("%.$", ""))
	end
	if type(v) == "table" then
		local n = 0
		for _ in pairs(v) do n = n + 1 end
		return n == 1 and "1 entry" or (n .. " entries")
	end
	return tostring(v)
end

local REFUSED = {
	empty = "Paste a settings text first.",
	broken = "This is not a settings text, or it is incomplete.",
	foreign = "This is a %s text.",
	newer = "Made by a newer version of %s. Update it first.",
	codec = "This text is compressed and this game client cannot read it.",
}

function UI:ShowExport(addon)
	local r = regOf(addon)
	if not (r and r.share) then return end
	local f, new = sheet(addon, "Export", 420)
	if new then
		f.box = textBox(f, true)
		local close = primaryButton(f, CLOSE or "Close", 80, function() f:Hide() end)
		close:SetPoint("BOTTOMRIGHT", -14, 12)
		f.note = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.note:SetJustifyH("LEFT")
		if r.share.names then
			f.names = f:Check(16, 0, "Include character names", "Adds the parts that are kept per character name.",
				function() return f.withNames end, function(v) f.withNames = v f.fill() end)
		end
	end
	local y = sheetDress(f, r, "Export settings", "Copy this text and paste it into Import on another character.")
	local T = f.T
	function f.fill()
		local db = shareDb(r)
		local data = {}
		for _, k in ipairs(shareKeys(r, f.withNames)) do
			if db[k[1]] ~= nil then data[k[1]] = db[k[1]] end
		end
		if r.share.export then data = r.share.export(data, f.withNames) or data end
		local ok, text = pcall(UI.Export, UI, addon, data, r.share.version or 1)
		f.box:Set(ok and text or "")
		f.box.eb:SetFocus()
		f.box.eb:HighlightText()
	end
	f.box:ClearAllPoints()
	f.box:SetPoint("TOPLEFT", 14, y - 12)
	f.box:SetPoint("TOPRIGHT", -14, y - 12)
	f.box:SetHeight(80)
	f.box.eb:SetTextColor(T.text[1], T.text[2], T.text[3])
	f.note:ClearAllPoints()
	f.note:SetPoint("TOPLEFT", f.box, "BOTTOMLEFT", 2, -6)
	f.note:SetPoint("TOPRIGHT", f.box, "BOTTOMRIGHT", -2, -6)
	f.note:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	f.note:SetText("Ctrl+A, Ctrl+C. Window positions and histories are not part of it.")
	local h = -y + 12 + 80 + 6 + 14
	if f.names then
		f.names:ClearAllPoints()
		f.names:SetPoint("TOPLEFT", f, "TOPLEFT", 16, -h - 8)
		h = h + 28
	end
	f:SetHeight(h + 12 + 22 + 14)
	f:Show()
	f:Raise()
	f.fill()
	f:Refresh()
	return f
end

-- UI:ShowImport(addon, o): paste a string, see "Setting: now -> new", Import or Cancel. o.offer: the
-- new-character offer (a "Copy from" dropdown instead of the paste box, Skip and Not for new characters).
function UI:ShowImport(addon, o)
	o = o or {}
	local r = regOf(addon)
	if not r or not (r.share or (o.offer and r.offer)) then return end
	local f, new = sheet(addon, "Import", 400)
	local ROWS = 12
	if new then
		f.paste = textBox(f, false)
		f.paste.eb:SetScript("OnTextChanged", function(_, user) if user then f.parse() end end)
		f.hint = f.paste:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.hint:SetPoint("CENTER")
		f.hint:SetText("Paste a settings text here (Ctrl+V).")
		f.err = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		f.err:SetJustifyH("LEFT")
		f.err:SetWordWrap(true)
		f.count = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		f.count:SetJustifyH("CENTER")
		f.count:SetWordWrap(true)
		f.rows = {}
		for i = 1, ROWS + 1 do
			local a = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			a:SetJustifyH("LEFT")
			a:SetWordWrap(true)
			local b = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
			b:SetJustifyH("RIGHT")
			b:SetWordWrap(true)
			f.rows[i] = { a, b }
		end
		f.ok = primaryButton(f, "Import", 80, function() f.accept() end)
		f.ok:SetPoint("BOTTOMRIGHT", -14, 12)
		f.cancel = popupButton(f, CANCEL or "Cancel", 80, function() f:Hide() end)
		f.cancel:SetPoint("RIGHT", f.ok, "LEFT", -8, 0)
		f.never = popupButton(f, "Not for new characters", 150, function()
			local rr = regOf(f.addon)
			if rr and rr.sv then rr.sv.offerOff = true end
			f:Hide()
		end)
		f.never:SetPoint("BOTTOMLEFT", 14, 12)
		if r.offer then
			f.src = f:Dropdown(16, 0, "Copy from", 220, function() return f.sources or {} end,
				function() return f.source end, function(v) f.source = v f.parse() end, nil, "Choose a character")
		end
	end
	f.addon, f.data, f.offer = addon, nil, o.offer and true or false
	local count = o.total and o.total > 1 and ("  \194\183  " .. o.index .. " of " .. o.total) or ""
	local y = sheetDress(f, r, "Import settings" .. count,
		f.offer and ("Settings for " .. (UnitName and UnitName("player") or "this character") .. " from another character")
		or "From another character or a friend")
	local T = f.T
	paint(f.paste, T.well, nil, T.line)
	f.paste.eb:SetTextColor(T.text[1], T.text[2], T.text[3])
	f.hint:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
	f.cancel:SetText(f.offer and "Skip" or (CANCEL or "Cancel"))
	f.never:SetShown(f.offer)
	if f.src then f.src:SetShown(f.offer) end
	local W = 400 - 28

	function f.layout()
		local yy = y - 12
		local srcTitle = f.src and select(2, f.src:GetPoint(1))
		if srcTitle and srcTitle.SetShown then srcTitle:SetShown(f.offer) end
		if f.offer then
			-- the dropdown's label sits above its box
			local p = select(2, f.src:GetPoint(1))
			if p and p.ClearAllPoints then
				p:ClearAllPoints()
				p:SetPoint("TOPLEFT", f, "TOPLEFT", 16, yy)
			end
			yy = yy - 46
			f.paste:Hide()
		else
			f.paste:ClearAllPoints()
			f.paste:SetPoint("TOPLEFT", 14, yy)
			f.paste:SetPoint("TOPRIGHT", -14, yy)
			f.paste:SetHeight(f.data and 34 or 70)
			f.paste:Show()
			f.hint:SetShown(f.paste.eb:GetText() == "")
			yy = yy - (f.data and 34 or 70) - 8
		end
		f.err:SetShown(f.errText ~= nil)
		if f.errText then
			f.err:ClearAllPoints()
			f.err:SetPoint("TOPLEFT", 16, yy)
			f.err:SetWidth(W - 4)
			f.err:SetText(f.errText)
			f.err:SetTextColor(1, 0.35, 0.3)
			yy = yy - math.ceil(f.err:GetStringHeight() or 12) - 8
		end
		local rows = f.data and f.rowsList or {}
		f.count:SetShown(f.data ~= nil)
		if f.data then
			f.count:ClearAllPoints()
			f.count:SetPoint("TOPLEFT", 14, yy)
			f.count:SetWidth(W)
			f.count:SetText(f.countText)
			f.count:SetTextColor(T.text[1], T.text[2], T.text[3])
			yy = yy - math.ceil(f.count:GetStringHeight() or 14) - 8
		end
		local shown = math.min(#rows, #rows > ROWS + 1 and ROWS or ROWS + 1)
		for i, pair in ipairs(f.rows) do
			local a, b = pair[1], pair[2]
			local row = rows[i]
			if i <= shown and row then
				a:ClearAllPoints()
				a:SetPoint("TOPLEFT", 16, yy)
				a:SetWidth(math.floor(W * 0.5) - 6)
				a:SetText(row.label)
				a:SetTextColor(T.text[1], T.text[2], T.text[3])
				b:ClearAllPoints()
				b:SetPoint("TOPRIGHT", -16, yy)
				b:SetWidth(math.floor(W * 0.5) - 6)
				local c = T.accent
				local r8, g8, b8 = math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)
				b:SetText(("%s |T%schevron_right:10:10:0:0:64:64:0:64:0:64:%d:%d:%d|t |cff%02x%02x%02x%s|r"):format(
					tostring(row.now), f.art, r8, g8, b8, r8, g8, b8, tostring(row.new)))
				b:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
				a:Show()
				b:Show()
				yy = yy - math.max(math.ceil(a:GetStringHeight() or 12), math.ceil(b:GetStringHeight() or 12)) - 7
			elseif i == shown + 1 and #rows > shown then
				a:ClearAllPoints()
				a:SetPoint("TOPLEFT", 16, yy)
				a:SetWidth(W - 4)
				a:SetJustifyH("CENTER")
				a:SetText("+ " .. (#rows - shown) .. " more")
				a:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
				a:Show()
				b:Hide()
				yy = yy - 18
			else
				a:Hide()
				b:Hide()
			end
			if not (i == shown + 1 and #rows > shown) then a:SetJustifyH("LEFT") end
		end
		local enable = f.data ~= nil and #rows > 0
		f.ok:SetEnabled(enable)
		f.ok:SetAlpha(enable and 1 or 0.45)
		f:SetHeight(-yy + 8 + 22 + 14)
	end

	function f.parse()
		f.errText, f.data, f.rowsList = nil, nil, nil
		local rr = regOf(f.addon)
		if f.offer then
			if f.source ~= nil then
				local ok, data = pcall(rr.offer.data, f.source)
				if ok and data ~= nil then
					local ok2, rows = pcall(rr.offer.rows, data)
					f.data, f.rowsList = data, ok2 and rows or {}
					local n = #f.rowsList
					f.countText = n == 0 and "Nothing changes" or (n == 1 and "1 setting changes" or (n .. " settings change"))
				end
			end
		else
			local text = f.paste.eb:GetText()
			if text and text:find("%S") then
				local data, why, detail = UI:Import(f.addon, text, rr.share.version or 1)
				if data == nil then
					f.errText = (REFUSED[why] or REFUSED.broken):format(why == "foreign" and tostring(detail) or f.addon)
				elseif type(data) ~= "table" then
					f.errText = REFUSED.broken
				else
					local db, rows, lists = shareDb(rr), {}, 0
					for _, k in ipairs(shareKeys(rr, true)) do
						local key, label = k[1], k[2]
						local a, b = db[key], data[key]
						if b ~= nil then
							local d = UI:SettingsDiff({ [key] = a }, { [key] = b }, { key })
							if d[1] then
								rows[#rows + 1] = { label = label, now = fmtValue(rr, key, a), new = fmtValue(rr, key, b) }
								if type(b) == "table" then lists = lists + 1 end
							end
						end
					end
					f.data, f.rowsList = data, rows
					local n = #rows - lists
					local parts = {}
					if n > 0 then parts[#parts + 1] = n == 1 and "1 setting changes" or (n .. " settings change") end
					if lists > 0 then parts[#parts + 1] = lists == 1 and "1 list is replaced" or (lists .. " lists are replaced") end
					f.countText = #parts > 0 and table.concat(parts, " \194\183 ") or "Nothing changes: these are your settings already."
				end
			end
		end
		f.layout()
	end

	function f.accept()
		local rr = regOf(f.addon)
		local data = f.data
		if not (rr and data) then return end
		local ok, err
		if f.offer then
			ok, err = pcall(rr.offer.apply, data)
		elseif rr.share.apply then
			ok, err = pcall(rr.share.apply, data)
		else
			ok, err = pcall(function()
				local db = shareDb(rr)
				local keys = {}
				for _, k in ipairs(shareKeys(rr, true)) do keys[#keys + 1] = k[1] end
				UI:SettingsApply(db, data, keys)
			end)
		end
		if not ok then
			f.errText = "Could not apply: " .. tostring(err)
			f.layout()
			return
		end
		if rr.share and rr.share.after then pcall(rr.share.after) end
		UI:Trail(f.addon, f.offer and "Import offer accepted" or "Settings imported")
		local reload = rr.share == nil or rr.share.reload ~= false
		if f.offer and rr.offer.reload ~= nil then reload = rr.offer.reload end
		f.answered = true
		f:Hide()
		if reload then UI:AskReload(themeOf(rr)) end
	end

	f.onHide = function()
		-- Skip on a new character: never asked again for this one
		if f.offer and not f.answered then
			local rr = regOf(f.addon)
			if rr and rr.sv then
				rr.sv.offerSkip = type(rr.sv.offerSkip) == "table" and rr.sv.offerSkip or {}
				rr.sv.offerSkip[charKey()] = true
			end
		end
		f.answered = nil
	end

	f.paste.eb:SetText("")
	f.errText = nil
	if f.offer then
		local ok, list = pcall(r.offer.sources)
		f.sources = {}
		for _, s in ipairs(ok and list or {}) do f.sources[#f.sources + 1] = { s[1], s[2] or s[1] } end
		f.source = f.sources[1] and f.sources[1][1]
	end
	f.qdone = o.done or f.qdone -- shown again by its button while the queue waits for it
	f:Show()
	f:Raise()
	f:Refresh()
	f.parse()
	if not f.offer then f.paste.eb:SetFocus() end
	return f
end

-- A "Share settings" block for a section of the small addons: Export, Import and, with an offer, the
-- switch to offer the import on new characters again. Returns the height used.
function Window:ShareSettings(x, y, addon)
	local win = self.win or self
	addon = addon or win.opts.addon
	self:Button("Export", 90, function() UI:ShowExport(addon) end,
		"A text with your settings, to copy to another character or a friend.", "export"):SetPoint("TOPLEFT", x, y)
	self:Button("Import", 90, function() UI:ShowImport(addon) end,
		"Paste a settings text: you see what changes before anything is applied.", "copy"):SetPoint("TOPLEFT", x + 100, y)
	local r = regOf(addon)
	if r and r.offer then
		self:OfferCheck(x, y - 34, addon)
		return 56
	end
	return 24
end

function Window:OfferCheck(x, y, addon)
	local win = self.win or self
	addon = addon or win.opts.addon
	return self:Check(x, y, "Offer the import on new characters",
		"On the first login of a character without its own settings, offers to copy them from another character.",
		function() local r = regOf(addon) return not (r and r.sv and r.sv.offerOff) end,
		function(v) local r = regOf(addon) if r and r.sv then r.sv.offerOff = (not v) or nil end end)
end

-- The queue --------------------------------------------------------------------------------------
local function qNext()
	if not queue.started or queue.open then return end
	if InCombatLockdown and InCombatLockdown() then
		queue.wait = true
		return
	end
	-- What's new first, then the offers, each in the order they came
	local pick
	for i, it in ipairs(queue.items) do
		if not pick or (it.rank < queue.items[pick].rank) then pick = i end
	end
	if not pick then return end
	local it = table.remove(queue.items, pick)
	queue.done = queue.done + 1
	queue.open = it
	local function done()
		if queue.open ~= it then return end
		queue.open = nil
		if C_Timer and C_Timer.After then C_Timer.After(0.3, qNext) else qNext() end
	end
	local ok, f = pcall(it.show, { index = queue.done, total = queue.total, done = done })
	if not ok and geterrorhandler then pcall(geterrorhandler(), f) end
	if not ok or not f then done() end
end
UI.queueNext = qNext

local function qAdd(rank, show)
	queue.items[#queue.items + 1] = { rank = rank, show = show }
	queue.total = queue.total + 1
	qNext()
end

do
	local qf = queue.frame or (CreateFrame and CreateFrame("Frame"))
	queue.frame = qf
	if qf then
		qf:RegisterEvent("PLAYER_ENTERING_WORLD")
		qf:RegisterEvent("PLAYER_REGEN_ENABLED")
		qf:SetScript("OnEvent", function(_, event)
			if event == "PLAYER_ENTERING_WORLD" then
				if queue.timer then return end
				queue.timer = true
				local function go()
					queue.started = true
					qNext()
				end
				if C_Timer and C_Timer.After then C_Timer.After(5, go) else go() end
			elseif queue.wait then
				queue.wait = nil
				qNext()
			end
		end)
	end
end

function UI:Register(addon, o)
	if type(addon) ~= "string" or type(o) ~= "table" then return end
	local r = UI.reg[addon] or {}
	for k, v in pairs(o) do r[k] = v end
	r.addon = addon
	UI.reg[addon] = r
	local sv = r.sv
	if type(sv) ~= "table" then return r end
	UI:CatchErrors(addon, sv, { onError = function(_, first)
		if not first then return end
		UI:Toast(themeOf(r), { addon = addon, key = "bencepoError", title = addon .. " caught an error",
			text = "Click to see the report.", icon = logoOf(addon, r.logo), duration = 12,
			onClick = function() UI:ShowBugReport(addon) end })
	end })
	if r.queued then return r end
	r.queued = true
	if r.whatsNew and UI:WhatsNewDue(addon, sv) and not sv.whatsNewOff then
		qAdd(1, function(q) return UI:ShowWhatsNew(addon, q) end)
	end
	if r.offer then
		local ok, has = pcall(r.offer.has)
		local skip = type(sv.offerSkip) == "table" and sv.offerSkip[charKey()]
		if ok and not has and not sv.offerOff and not skip then
			local ok2, list = pcall(r.offer.sources)
			if ok2 and type(list) == "table" and #list > 0 then
				qAdd(2, function(q)
					q.offer = true
					return UI:ShowImport(addon, q)
				end)
			end
		end
	end
	return r
end
