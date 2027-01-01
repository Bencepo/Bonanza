-- Frames good enough to build the addon's windows with the real BencepoUI outside the game: they
-- keep size, text, scripts and visibility; every other method does nothing.
local M = {}

local function nothing() end

local function object(kind, parent)
	local o = { kind = kind, parent = parent, scripts = {}, shown = true, children = {}, text = "" }
	local methods = {}
	function methods:SetScript(k, f) self.scripts[k] = f end
	function methods:GetScript(k) return self.scripts[k] end
	function methods:HookScript(k, f)
		local old = self.scripts[k]
		self.scripts[k] = old and function(...) old(...) f(...) end or f
	end
	function methods:HasScript() return true end
	function methods:Fire(k, ...) if self.scripts[k] then return self.scripts[k](self, ...) end end
	function methods:Show()
		if not self.shown then self.shown = true; self:Fire("OnShow") end
	end
	function methods:Hide()
		if self.shown then self.shown = false; self:Fire("OnHide") end
	end
	function methods:SetShown(v) if v then self:Show() else self:Hide() end end
	function methods:IsShown() return self.shown end
	function methods:IsVisible() return self.shown end
	function methods:SetWidth(w) self.w = w end
	function methods:SetHeight(h) self.h = h end
	function methods:SetSize(w, h) self.w, self.h = w, h end
	function methods:GetWidth() return self.w or 300 end
	function methods:GetHeight() return self.h or 300 end
	function methods:GetSize() return self:GetWidth(), self:GetHeight() end
	function methods:SetText(t) self.text = t == nil and "" or tostring(t) end
	function methods:SetFormattedText(f, ...) self.text = f:format(...) end
	function methods:GetText() return self.text end
	function methods:GetStringWidth() return #self.text * 6 end
	function methods:GetUnboundedStringWidth() return #self.text * 6 end
	function methods:GetStringHeight() return 12 end
	function methods:GetFont() return self.font or "Fonts\\FRIZQT__.TTF", self.fontSize or 12, "" end
	function methods:SetFont(f, s) self.font, self.fontSize = f, s return true end
	function methods:SetFontObject() end
	function methods:CreateTexture() return object("Texture", self) end
	function methods:CreateFontString() return object("FontString", self) end
	function methods:CreateLine() return object("Line", self) end
	function methods:CreateMaskTexture() return object("Texture", self) end
	function methods:CreateAnimationGroup() return object("AnimationGroup", self) end
	function methods:CreateAnimation() return object("Animation", self) end
	function methods:GetFrameLevel() return 1 end
	function methods:GetEffectiveScale() return 1 end
	function methods:GetScale() return 1 end
	function methods:GetAlpha() return 1 end
	function methods:GetLeft() return 100 end
	function methods:GetRight() return 400 end
	function methods:GetTop() return 500 end
	function methods:GetBottom() return 200 end
	function methods:GetCenter() return 250, 350 end
	function methods:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
	function methods:GetNumPoints() return 1 end
	function methods:GetParent() return self.parent end
	function methods:SetParent(p) self.parent = p end
	function methods:GetThumbTexture() self.thumb = self.thumb or object("Texture", self) return self.thumb end
	function methods:GetNormalTexture() return object("Texture", self) end
	function methods:SetValue(v)
		local old = self.value
		self.value = v
		if old ~= v then self:Fire("OnValueChanged", v) end
	end
	function methods:GetValue() return self.value or 0 end
	function methods:SetMinMaxValues() end
	function methods:GetMinMaxValues() return 0, 100 end
	function methods:IsMouseOver() return false end
	function methods:IsEnabled() return true end
	function methods:GetRegions() return end
	function methods:GetChildren() return end
	function methods:GetName() return self.name end
	function methods:GetObjectType() return self.kind end
	return setmetatable(o, { __index = function(_, k)
		if methods[k] then return methods[k] end
		-- methods are PascalCase with a verb; fields of the addon (lowercase, data) stay nil
		if type(k) == "string" and (k:match("^Set%u") or k:match("^Enable%u") or k:match("^Register")
			or k:match("^Unregister") or k:match("^Clear") or k:match("^Add") or k:match("^Start") or k:match("^Stop")
			or k == "Raise" or k == "Lower" or k == "Enable" or k == "Disable" or k == "Click") then
			return nothing
		end
		return nil
	end })
end

-- Adds CreateFrame, UIParent, GameTooltip and the other things the windows use to a test env.
function M.install(env)
	env.frames = {}
	env.strmatch, env.strfind, env.strsub, env.format = string.match, string.find, string.sub, string.format
	env.floor, env.ceil, env.abs = math.floor, math.ceil, math.abs
	env.CreateFrame = function(kind, name, parent)
		local f = object(kind, parent)
		f.name = name
		if name then env[name] = f end
		env.frames[#env.frames + 1] = f
		return f
	end
	env.UIParent = object("Frame")
	local tip = object("GameTooltip")
	tip.lines = {}
	function tip:SetOwner() self.lines = {} end
	function tip:GetOwner() return nil end
	function tip:AddLine(t) self.lines[#self.lines + 1] = tostring(t) end
	function tip:AddDoubleLine(a, b) self.lines[#self.lines + 1] = tostring(a) .. " = " .. tostring(b) end
	env.GameTooltip = tip
	env.UISpecialFrames = {}
	env.SlashCmdList = {}
	env.StaticPopupDialogs = {}
	env.hooksecurefunc = function() end
	env.CreateColor = function(r, g, b, a) return { r, g, b, a } end
	env.geterrorhandler = function() return function(e) error(e) end end
	env.seterrorhandler = function() end
	env.InCombatLockdown = function() return env.combat or false end
end

return M
