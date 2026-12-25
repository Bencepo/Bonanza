-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Rested XP of every character (#75): each character's level, XP and rested XP are written down
-- at logout (and whenever they change), with whether it rested in an inn or a city. The "Rested"
-- window (button on the Bonanza bar, /bz rested) estimates each alt's rested XP now and when it is
-- full. Saved account-wide in BonanzaRested.chars["Name-Realm"].

local _, ns = ...
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort

local Rested = {}
ns.Rested = Rested

-- Rest in WoW Classic: 5% of a level per 8 hours in an inn or a city, a quarter of that elsewhere,
-- up to one and a half levels.
local RATE_RESTING = 0.05 / (8 * 3600) -- share of a level per second
local RATE_AWAY = RATE_RESTING / 4
local CAP = 1.5 -- levels
Rested.RATE_RESTING, Rested.RATE_AWAY, Rested.CAP = RATE_RESTING, RATE_AWAY, CAP

-- WoW Forever's Legacy talent Well Rested (Adventure tree, 5 ranks): "Your rested experience
-- accumulates 4/8/12/16/20% faster, and your rested experience cap is increased by 4/8/12/16/20%."
-- Wowhead Forever spell=1225478 (passive, Mod Rest Gain %, 4 per rank) and Icy Veins' Legacy guide.
-- The only Legacy talent that changes rested XP (Wowhead news=383067). At 5/5: 1.8 levels.
Rested.WELL_RESTED = { spell = 1225478, ranks = 5, per = 0.04 }
local WR = Rested.WELL_RESTED

local now = function() return (GetServerTime and GetServerTime()) or time() end
function Rested.setNow(fn) now = fn end -- tests

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
-- an older (Classic) API by name, so the annotations do not mark it deprecated
local function legacyFn(name) return _G[name] end

-- Well Rested's rank from the game, or nil when it does not tell: the hidden passive aura's value
-- (4 per rank), else the number in its description. Only when the spell is known to the character.
function Rested.GameRank()
  local ok, rank = pcall(function()
    local known = legacyFn("IsPlayerSpell")
    if not (known and known(WR.spell) == true) then return nil end
    local pct
    local A = C_UnitAuras
    local aura = A and A.GetPlayerAuraBySpellID and A.GetPlayerAuraBySpellID(WR.spell)
    local p = type(aura) == "table" and type(aura.points) == "table" and aura.points[1]
    if type(p) == "number" and not secret(p) and p > 0 then pct = p end
    if not pct then
      local desc = C_Spell and C_Spell.GetSpellDescription and C_Spell.GetSpellDescription(WR.spell)
      if type(desc) == "string" and not secret(desc) then pct = tonumber(desc:match("(%d+)%% faster")) end
    end
    if not pct then return nil end
    return max(1, min(WR.ranks, floor(pct / (WR.per * 100) + 0.5)))
  end)
  return ok and rank or nil
end

-- The Well Rested rank for a record: what the game told for that character ("game"), else the rank
-- the player set in the window ("manual", account-wide; 0 by default).
function Rested.Rank(rec)
  local r = rec and tonumber(rec.wellRested)
  if r then return max(0, min(WR.ranks, r)), "game" end
  local s = type(BonanzaRested) == "table" and type(BonanzaRested.settings) == "table" and BonanzaRested.settings
  return max(0, min(WR.ranks, tonumber(s and s.wellRested) or 0)), "manual"
end

-- Estimate for a saved record at time t: rested XP now, the cap, seconds until full (0 = full).
-- rank: Well Rested's rank (default Rested.Rank(rec)); each rank adds 4% to the rate and the cap.
function Rested.Estimate(rec, t, rank)
  local xpMax = tonumber(rec.xpMax) or 0
  if xpMax <= 0 then return 0, 0, 0 end
  local bonus = 1 + (rank or Rested.Rank(rec)) * WR.per
  local cap = floor(xpMax * CAP * bonus)
  local rate = xpMax * (rec.resting and RATE_RESTING or RATE_AWAY) * bonus
  local elapsed = max(0, (t or now()) - (tonumber(rec.time) or 0))
  local rested = min(cap, (tonumber(rec.rested) or 0) + rate * elapsed)
  local left = cap - rested
  if left <= 0 then return cap, cap, 0 end
  return floor(rested), cap, left / rate
end

-- "3d 4h", "5h 12m", "40m"
function Rested.Duration(s)
  s = max(0, floor(s or 0))
  local d, h, m = floor(s / 86400), floor(s % 86400 / 3600), floor(s % 3600 / 60)
  if d > 0 then return ("%dd %dh"):format(d, h) end
  if h > 0 then return ("%dh %dm"):format(h, m) end
  return ("%dm"):format(max(1, m))
end

local function db()
  BonanzaRested = type(BonanzaRested) == "table" and BonanzaRested or {}
  local d = BonanzaRested
  d.chars = type(d.chars) == "table" and d.chars or {}
  d.settings = type(d.settings) == "table" and d.settings or {}
  return d
end
Rested.db = db

local function maxLevel()
  local m = GetMaxPlayerLevel and GetMaxPlayerLevel()
  return tonumber(m) or tonumber(MAX_PLAYER_LEVEL) or 60
end

local function key()
  local name, realm = UnitFullName("player")
  realm = (realm and realm ~= "") and realm or (GetRealmName and GetRealmName()) or ""
  return (name or "?") .. "-" .. realm, name, realm
end

-- Writes this character's record. XP reads 0 for a moment at login and logout: then the last
-- good values stay and only the time and the resting state are new.
function Rested.Record()
  local k, name, realm = key()
  if not name or name == UNKNOWNOBJECT then return end
  local chars = db().chars
  local rec = chars[k] or {}
  chars[k] = rec
  local level = UnitLevel("player") or rec.level or 1
  local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
  local exhaustion = GetXPExhaustion and GetXPExhaustion() or 0
  rec.name, rec.realm = name, realm
  rec.class = select(2, UnitClass("player")) or rec.class
  rec.maxed = level >= maxLevel() or nil
  if xpMax > 0 or rec.maxed or not rec.xpMax then
    rec.level, rec.xp, rec.xpMax, rec.rested = level, xp, xpMax, exhaustion or 0
  end
  rec.resting = IsResting() and true or nil
  -- Well Rested as the game tells it for this character; kept when it says nothing this time
  local rank = Rested.GameRank()
  if rank then
    rec.wellRested = rank
    -- the Legacy system is account-wide: the first rank read is the default for the others
    local st = db().settings
    if st.wellRested == nil then st.wellRested = rank end
  end
  rec.time = now()
  return rec
end

-- The rows for the window: the current character first among equals, most rested first.
function Rested.Rows(t, showMaxed)
  t = t or now()
  local rows = {}
  local current = key()
  for k, rec in pairs(db().chars) do
    if showMaxed or not rec.maxed then
      local rested, cap, left = Rested.Estimate(rec, t)
      rows[#rows + 1] = { key = k, rec = rec, rested = rested, cap = cap, left = left,
        share = cap > 0 and rested / cap or 0, current = k == current }
    end
  end
  tsort(rows, function(a, b)
    if a.share ~= b.share then return a.share > b.share end
    return a.key < b.key
  end)
  return rows
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local THEME = { accent = { 0.498, 0.749, 0.247, 1 } }
local W, ROW_H, TOP, MAX_ROWS = 340, 34, -46, 30
local win ---@type any
local rows = {}
local REST_ICON, REST_COORDS = "Interface\\CharacterFrame\\UI-StateIcon", { 0, 0.5, 0, 0.421875 }

local function classColor(class)
  local c = class and ((CUSTOM_CLASS_COLORS and CUSTOM_CLASS_COLORS[class]) or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]))
  if c then return c.r, c.g, c.b end
  return 0.9, 0.9, 0.9
end

local function thousands(n)
  local s = tostring(floor(n or 0))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (out:gsub("^,", ""))
end

local function rowTip(self)
  local r = self.data
  if not r then return end
  local rec = r.rec
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:AddLine(("%s - %s"):format(rec.name or "?", rec.realm or ""), classColor(rec.class))
  GameTooltip:AddDoubleLine("Level", tostring(rec.level or "?"), 0.8, 0.8, 0.8, 1, 1, 1)
  if (rec.xpMax or 0) > 0 then
    GameTooltip:AddDoubleLine("XP", ("%s / %s"):format(thousands(rec.xp), thousands(rec.xpMax)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Rested at logout", thousands(rec.rested), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Rested now (estimate)", ("%s / %s (%d%%)"):format(thousands(r.rested), thousands(r.cap),
      floor(r.share * 100 + 0.5)), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Full", r.left > 0 and ("in " .. Rested.Duration(r.left)) or "Yes", 0.8, 0.8, 0.8, 1, 1, 1)
  end
  GameTooltip:AddDoubleLine(r.current and "Updated" or "Logged out",
    tostring(date("%d %b %H:%M", rec.time or 0)), 0.8, 0.8, 0.8, 1, 1, 1)
  local rank, src = Rested.Rank(rec)
  local bonus = 1 + rank * WR.per
  GameTooltip:AddDoubleLine("Well Rested", ("%d/%d (%s)"):format(rank, WR.ranks,
    src == "game" and "read from the game" or "set by you"), 0.8, 0.8, 0.8, 1, 1, 1)
  local per8 = 5 * bonus
  local fmt = function(v) return (("%.2f"):format(v):gsub("%.?0+$", "")) end
  GameTooltip:AddLine(rec.resting and ("In an inn or a city: %s%% of a level per 8 hours, up to %s levels."):format(fmt(per8),
    fmt(CAP * bonus)) or ("Out in the world: %s%% of a level per 8 hours (a quarter of the inn rate), up to %s levels."):format(
    fmt(per8 / 4), fmt(CAP * bonus)), 0.6, 0.6, 0.6, true)
  if not r.current then GameTooltip:AddLine("Right-click: forget this character", 0.6, 0.6, 0.6) end
  GameTooltip:Show()
end

local function getRow(i)
  local r = rows[i]
  if r then return r end
  local UI, T = LibStub("BencepoUI-1.0"), win.T
  r = CreateFrame("Button", nil, win.list)
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
  r:RegisterForClicks("RightButtonUp")
  r.hl = r:CreateTexture(nil, "BACKGROUND")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 1, 1, 0.04)
  r.hl:Hide()
  r.rest = r:CreateTexture(nil, "ARTWORK")
  r.rest:SetTexture(REST_ICON)
  r.rest:SetTexCoord(REST_COORDS[1], REST_COORDS[2], REST_COORDS[3], REST_COORDS[4])
  r.rest:SetSize(16, 16)
  r.rest:SetPoint("TOPRIGHT", -2, -1)
  r.level = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.level:SetPoint("TOPLEFT", 4, -4)
  r.level:SetWidth(22)
  r.level:SetJustifyH("RIGHT")
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.name:SetPoint("TOPLEFT", r.level, "TOPRIGHT", 8, 1)
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.full = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.full:SetPoint("TOPRIGHT", r.rest, "TOPLEFT", -4, -3)
  r.full:SetJustifyH("RIGHT")
  r.barBg = r:CreateTexture(nil, "BORDER")
  r.barBg:SetPoint("BOTTOMLEFT", 34, 6)
  r.barBg:SetPoint("BOTTOMRIGHT", -2, 6)
  r.barBg:SetHeight(6)
  r.barBg:SetColorTexture(T.well[1], T.well[2], T.well[3], 1)
  r.bar = r:CreateTexture(nil, "ARTWORK")
  r.bar:SetPoint("TOPLEFT", r.barBg, "TOPLEFT")
  r.bar:SetPoint("BOTTOMLEFT", r.barBg, "BOTTOMLEFT")
  r.bar:SetColorTexture(T.accent[1], T.accent[2], T.accent[3], 1)
  r:SetScript("OnEnter", function(self) self.hl:Show() rowTip(self) end)
  r:SetScript("OnLeave", function(self) self.hl:Hide() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self)
    local d = self.data
    if not d or d.current then return end
    UI:Confirm(win.T, { title = "Bonanza", text = "Forget %s? It comes back the next time you log in with it.",
      args = { d.key }, accept = "Forget", onAccept = function()
        db().chars[d.key] = nil
        Rested.Refresh()
      end })
  end)
  rows[i] = r
  return r
end

function Rested.Refresh()
  if not (win and win:IsShown()) then return end
  Rested.Record()
  local list = Rested.Rows(now(), db().settings.showMaxed)
  local T = win.T
  local n = min(#list, MAX_ROWS)
  local listW = tonumber(win.list:GetWidth()) or 0
  if listW <= 0 then listW = W - 24 end
  for i = 1, n do
    local d = list[i]
    local r = getRow(i)
    r.data = d
    local rec = d.rec
    r.level:SetText(tostring(rec.level or "?"))
    r.name:SetText(rec.name or d.key)
    r.name:SetTextColor(classColor(rec.class))
    if rec.maxed then
      r.full:SetText("Max level")
    elseif d.cap <= 0 then
      r.full:SetText("-")
    elseif d.left <= 0 then
      r.full:SetText("Full")
    else
      r.full:SetText("full in " .. Rested.Duration(d.left))
    end
    local c = d.left <= 0 and T.accent or T.muted
    r.full:SetTextColor(c[1], c[2], c[3])
    r.rest:SetShown(rec.resting and not d.current or (d.current and IsResting()) or false)
    -- the name gets the room the right side leaves; never under the "full in" text
    r.name:SetWidth(max(40, listW - 34 - r.full:GetStringWidth() - 30))
    local bw = max(1, listW - 36)
    r.bar:SetWidth(max(0.01, bw * d.share))
    r.bar:SetShown(d.share > 0)
    r:Show()
  end
  for i = n + 1, #rows do rows[i]:Hide() end
  win.empty:SetShown(n == 0)
  if win.wr then win.wr:SetText(("%d/%d"):format(Rested.Rank(nil), WR.ranks)) end
  local h = max(1, n) * ROW_H
  win.list:SetHeight(h)
  win:SetHeight(-TOP + h + 44)
end

local function build()
  local UI = LibStub("BencepoUI-1.0")
  UI:ApplyStyle(THEME, BonanzaSettings and BonanzaSettings.style, UI:Look(BonanzaSettings))
  local d = db()
  win = UI:CreateWindow({ name = "BonanzaRestedWindow", title = "Rested", addon = "Bonanza", compact = 38,
    width = W, height = 200, theme = THEME, accent = THEME.accent, db = d.settings, posKey = "pos" })
  if not d.settings.pos then
    win:ClearAllPoints()
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  end
  win.list = CreateFrame("Frame", nil, win)
  win.list:SetPoint("TOPLEFT", 12, TOP)
  win.list:SetPoint("TOPRIGHT", -12, TOP)
  win.list:SetHeight(ROW_H)
  win.empty = win.list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.empty:SetPoint("TOPLEFT", 4, -6)
  win.empty:SetPoint("TOPRIGHT", -4, -6)
  win.empty:SetText("No characters yet. Each character shows up after logging in with it once.")
  win.empty:SetWordWrap(true)
  -- the switch for max-level characters at the bottom
  local cb = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
  cb:SetSize(20, 20)
  cb:SetPoint("BOTTOMLEFT", 12, 10)
  local label = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  label:SetText("Show max-level characters")
  cb:SetHitRectInsets(0, -(label:GetStringWidth() + 8), 0, 0)
  cb:SetScript("OnShow", function(self) self:SetChecked(db().settings.showMaxed and true or false) end)
  cb:SetScript("OnClick", function(self)
    db().settings.showMaxed = self:GetChecked() and true or nil
    Rested.Refresh()
  end)
  -- Well Rested (Legacy talent) on the same line, right: the rank used for characters the game has
  -- not told it for; a click sets the next rank
  win.wr = win:Button("Well Rested", 40, function()
    local s = db().settings
    s.wellRested = ((tonumber(s.wellRested) or 0) + 1) % (WR.ranks + 1)
    Rested.Refresh()
  end, "Legacy talent (Adventure tree): rested XP builds up 4% faster and its cap is 4% higher per rank "
    .. "(5/5: +20%, up to 1.8 levels). Used for the characters the game has not told it for (their tooltip "
    .. "says \"set by you\"). Click: next rank.")
  win.wr:SetWidth(40) -- created with the name for its tooltip title; shows the rank
  win.wr:SetText(("%d/%d"):format(Rested.Rank(nil), WR.ranks))
  win.wr:SetPoint("BOTTOMRIGHT", -12, 9)
  win.wrLabel = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.wrLabel:SetPoint("RIGHT", win.wr, "LEFT", -6, 0)
  win.wrLabel:SetText("Well Rested")
  win:HookScript("OnShow", function() Rested.Refresh() end)
  -- the estimates move: redraw once a minute while open
  local acc = 0
  win:HookScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc >= 60 then acc = 0 Rested.Refresh() end
  end)
end

function Rested.Toggle()
  if not LibStub or not LibStub("BencepoUI-1.0", true) then return end
  if not win then build() win:Hide() end
  win:SetShown(not win:IsShown())
end

---------------------------------------------------------------------------
-- Events: write the record when it changes and at logout
---------------------------------------------------------------------------
local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_LEVEL_UP", "PLAYER_XP_UPDATE",
  "UPDATE_EXHAUSTION", "PLAYER_UPDATE_RESTING" }) do ev:RegisterEvent(e) end
local queued = false
ev:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGOUT" then
    Rested.Record()
    return
  end
  -- several of these come together (a kill: XP and rest); one write a moment later
  if queued then return end
  queued = true
  C_Timer.After(1, function()
    queued = false
    Rested.Record()
    Rested.Refresh()
  end)
end)
