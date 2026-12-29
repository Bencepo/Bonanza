-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Rested XP of every character (#75): each character's level, XP and rested XP are written down
-- at logout (and whenever they change), with whether it rested in an inn or a city. The "Rested"
-- window (button on the Bonanza bar, /bz rested) estimates each alt's rested XP now and when it is
-- full. Saved account-wide in BonanzaRested.chars["Name-Realm"].

local _, ns = ...
local L = ns.L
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

-- The percentage in the talent's description, in any language: the first number followed by "%"
-- (spaces between, also non-breaking ones), if it is one the talent can give.
function Rested.DescriptionBonus(desc)
  desc = desc:gsub("\194\160", " "):gsub("\226\128\175", " "):gsub("\239\188\133", "%%%%")
  local pct = tonumber(desc:match("(%d+)%s*%%"))
  local step = WR.per * 100
  if pct and pct >= step and pct <= step * WR.ranks and pct % step == 0 then return pct end
  return nil
end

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
      if type(desc) == "string" and not secret(desc) then pct = Rested.DescriptionBonus(desc) end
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
  local rate = xpMax * (rec.resting and RATE_RESTING or RATE_AWAY) * bonus * Rested.Factor()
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
  if d > 0 then return (L["%dd %dh"]):format(d, h) end
  if h > 0 then return (L["%dh %dm"]):format(h, m) end
  return (L["%dm"]):format(max(1, m))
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

-- Capital cities count as rest areas. The game's IsResting covers them; this is the fallback for a
-- moment the game does not answer (Classic uiMapIDs of the six capitals).
Rested.CITIES = { [1453] = true, [1454] = true, [1455] = true, [1456] = true, [1457] = true, [1458] = true }

local function inCity()
  local ok, map = pcall(function()
    return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  end)
  return ok and type(map) == "number" and not secret(map) and Rested.CITIES[map] == true
end

-- Resting right now, as far as the game tells: IsResting, else a capital city.
function Rested.RestingNow()
  local r = IsResting and IsResting()
  if r == true and not secret(r) then return true end
  return inCity()
end

-- The last resting state seen while the character was in the world, and since when. At logout the
-- game has already torn the player down (XP reads 0, IsResting false in an inn), so the logout
-- record takes this one instead of asking the game then.
local last = { resting = nil, at = nil }
Rested.last = last

function Rested.SeeResting()
  local r = Rested.RestingNow() and true or false
  if last.resting ~= r then last.resting, last.at = r, now() end
  return r
end

-- Real rest gained while logged out, from the game's own number at the next login: corrects the
-- estimate and learns the rate. A sample is taken when the record is old enough, the level is the
-- same and the rested XP was not at its cap.
local LEARN_MIN_GAP, LEARN_KEEP, LEARN_NEED = 1800, 10, 3
Rested.LEARN_NEED = LEARN_NEED

-- What the logged-out time looked like: "resting" or "away" (nearest rate on a log scale), the
-- observed rate as a share of the expected one, or nil when the gap says nothing.
function Rested.Observe(rec, exhaustion, xpMax, level, t)
  if type(rec) ~= "table" or not rec.time or not rec.xpMax or rec.xpMax <= 0 then return nil end
  if rec.maxed or level ~= rec.level or xpMax ~= rec.xpMax then return nil end
  local gap = t - rec.time
  if gap < LEARN_MIN_GAP then return nil end
  local old = tonumber(rec.rested) or 0
  local gain = (tonumber(exhaustion) or 0) - old
  if gain <= 0 then return nil end
  local bonus = 1 + Rested.Rank(rec) * WR.per
  local cap = floor(xpMax * CAP * bonus)
  if (tonumber(exhaustion) or 0) >= cap - 1 then return nil end -- capped: the rate is hidden
  local rate = gain / gap / (xpMax * bonus)
  -- halfway between both rates on a log scale: factor 2 below the inn rate
  local kind = rate >= RATE_RESTING / 2 and "resting" or "away"
  local expected = kind == "resting" and RATE_RESTING or RATE_AWAY
  return kind, rate / expected
end

-- The learned rate factor (median of the last samples, 0.5 to 2), 1 until there are enough.
function Rested.Factor()
  local s = type(BonanzaRested) == "table" and type(BonanzaRested.settings) == "table" and BonanzaRested.settings
  local list = s and type(s.restSamples) == "table" and s.restSamples
  if not list or #list < LEARN_NEED then return 1 end
  local v = {}
  for i = 1, #list do v[i] = tonumber(list[i]) or 1 end
  tsort(v)
  local n = #v
  local m = n % 2 == 1 and v[(n + 1) / 2] or (v[n / 2] + v[n / 2 + 1]) / 2
  return max(0.5, min(2, m))
end

local function learn(rec, exhaustion, xpMax, level, t)
  local kind, ratio = Rested.Observe(rec, exhaustion, xpMax, level, t)
  if not kind then return nil end
  local s = Rested.db().settings
  s.restSamples = type(s.restSamples) == "table" and s.restSamples or {}
  local list = s.restSamples
  list[#list + 1] = floor(ratio * 1000 + 0.5) / 1000
  while #list > LEARN_KEEP do table.remove(list, 1) end
  -- the saved state said away but the game gave the inn rate: the logout state was wrong
  if kind == "resting" and not rec.resting then s.restFixed = (tonumber(s.restFixed) or 0) + 1 end
  rec.lastOffline = kind
  return kind
end

local learned = false -- once per session: the first good read after login
function Rested.ResetSession() learned = false; last.resting, last.at = nil, nil end -- tests

-- Writes this character's record. XP reads 0 for a moment at login and logout: then the last
-- good values and their time stay, so the estimate keeps counting from them. logout: the game has
-- torn the player down already, so the resting state is the last one seen in the world.
function Rested.Record(logout)
  local k, name, realm = key()
  if not name or name == UNKNOWNOBJECT then return end
  local chars = db().chars
  local rec = chars[k] or {}
  chars[k] = rec
  local level = UnitLevel("player") or rec.level or 1
  local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
  local exhaustion = GetXPExhaustion and GetXPExhaustion() or 0
  local t = now()
  rec.name, rec.realm = name, realm
  rec.class = select(2, UnitClass("player")) or rec.class
  rec.maxed = level >= maxLevel() or nil
  local resting
  if logout then
    resting = (Rested.RestingNow() or last.resting) and true or false
  else
    resting = Rested.SeeResting()
  end
  local good = xpMax > 0 or rec.maxed or not rec.xpMax
  if good then
    if not learned and not logout then
      learned = true
      learn(rec, exhaustion, xpMax, level, t)
    end
    rec.level, rec.xp, rec.xpMax, rec.rested = level, xp, xpMax, exhaustion or 0
    rec.time = t
  end
  if resting ~= (rec.resting or false) or not rec.restingAt then rec.restingAt = last.at or t end
  rec.resting = resting or nil
  -- Well Rested as the game tells it for this character; kept when it says nothing this time
  local rank = not logout and Rested.GameRank()
  if rank then
    rec.wellRested = rank
    -- the Legacy system is account-wide: the first rank read is the default for the others
    local st = db().settings
    if st.wellRested == nil then st.wellRested = rank end
  end
  return rec
end

-- Sort columns of the window: level, name, rested (the estimated amount now) and full (time until
-- the rested XP is full). The first click on a column sorts in its natural direction, a second one
-- reverses it. Characters without rested XP to fill (max level) stay at the end of the time column.
Rested.SORTS = { level = true, name = true, rested = true, full = true }
local FIRST_DESC = { level = true, rested = true } -- highest first; name A-Z, full soonest first

function Rested.FirstDesc(k) return FIRST_DESC[k] == true end

-- The sort in the settings: key and direction, nil = the old order (most rested share first).
function Rested.Sort()
  local s = db().settings
  local k = Rested.SORTS[s.sort] and s.sort or nil
  if not k then return nil, false end
  if s.sortDesc == nil then return k, FIRST_DESC[k] == true end
  return k, s.sortDesc == true
end

-- A click on a column header: a new column starts in its natural direction, the same one flips.
function Rested.ClickSort(k)
  if not Rested.SORTS[k] then return end
  local s = db().settings
  local cur, desc = Rested.Sort()
  if cur == k then
    s.sortDesc = not desc
  else
    s.sort, s.sortDesc = k, FIRST_DESC[k] == true
  end
end

local function lower(v) return type(v) == "string" and v:lower() or "" end

local SORTERS = {
  level = function(r) return tonumber(r.rec.level) or 0 end,
  name = function(r) return lower(r.rec.name or r.key) end,
  -- the percent of a level, as the bar's text shows it (not the XP amount)
  rested = function(r)
    local b = Rested.Bars(r.rec, r.rested, r.cap)
    return b and b.restedPct or 0
  end,
  full = function(r) return r.left end,
}

-- The rows for the window, in the saved sort (default: most rested share first). sortKey and desc
-- given: that sort instead of the saved one.
function Rested.Rows(t, showMaxed, sortKey, desc)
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
  if sortKey == nil then sortKey, desc = Rested.Sort() end
  local get = SORTERS[sortKey]
  tsort(rows, function(a, b)
    if get then
      if sortKey == "rested" then
        -- no bar (max level, no XP data) always last
        local na, nb = not Rested.Bars(a.rec, a.rested, a.cap), not Rested.Bars(b.rec, b.rested, b.cap)
        if na ~= nb then return nb end
      elseif sortKey == "full" then
        -- nothing to fill (max level, no XP data) always last
        local na, nb = a.cap <= 0 or a.rec.maxed or false, b.cap <= 0 or b.rec.maxed or false
        if na ~= nb then return nb end
      end
      local va, vb = get(a), get(b)
      if va ~= vb then
        if desc then return va > vb end
        return va < vb
      end
    elseif a.share ~= b.share then
      return a.share > b.share
    end
    return a.key < b.key
  end)
  return rows
end

-- The two bars of a row (Ben, Dec 25): the XP gathered in the level (share of the level) and the
-- rested XP now (share of its cap, so a full bar is a full cap), with their texts in percent of a
-- level ("XP 42%", "Rested 87%"). nil for max level or a record without a level's XP.
function Rested.Bars(rec, rested, cap)
  local xpMax = tonumber(rec and rec.xpMax) or 0
  if rec == nil or rec.maxed or xpMax <= 0 then return nil end
  local xp = max(0, min(xpMax, tonumber(rec.xp) or 0))
  rested = max(0, tonumber(rested) or 0)
  cap = tonumber(cap) or 0
  local b = {
    xp = xp / xpMax,
    rested = cap > 0 and min(1, rested / cap) or 0,
    xpPct = floor(xp / xpMax * 100),
    restedPct = floor(rested / xpMax * 100),
  }
  b.xpText, b.xpShort = (L["XP %d%%"]):format(b.xpPct), ("%d%%"):format(b.xpPct)
  b.restedText, b.restedShort = (L["Rested %d%%"]):format(b.restedPct), ("%d%%"):format(b.restedPct)
  return b
end

-- The game's XP bar colours (MainMenuExpBar): purple when not rested, blue for rested XP.
Rested.XP_COLOR = { 0.58, 0.0, 0.55 }
Rested.RESTED_COLOR = { 0.0, 0.39, 0.88 }

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local THEME = { accent = { 0.498, 0.749, 0.247, 1 } }
local W, ROW_H, TOP, MAX_ROWS = 420, 36, -46, 30
local BAR_H, BAR_GAP, BAR_X, BAR_FONT = 12, 6, 34, 10 -- the two bars side by side under the name
local HEAD_H = 16 -- the column header row above the list
local SORT_ARROW = "Interface\\Buttons\\UI-SortArrow"
local win ---@type any
local rows = {}
local buildHeads, paintHeads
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
  GameTooltip:AddDoubleLine(L["Level"], tostring(rec.level or "?"), 0.8, 0.8, 0.8, 1, 1, 1)
  if (rec.xpMax or 0) > 0 then
    local bars = Rested.Bars(rec, r.rested, r.cap)
    GameTooltip:AddDoubleLine(L["XP"], ("%s / %s (%d%%)"):format(thousands(rec.xp), thousands(rec.xpMax),
      bars and bars.xpPct or 0), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Rested at logout"], thousands(rec.rested), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Rested now (estimate)"], (L["%s / %s (%d%% of a level)"]):format(thousands(r.rested),
      thousands(r.cap), bars and bars.restedPct or 0), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(L["Full"], r.left > 0 and (L["in %s"]):format(Rested.Duration(r.left)) or L["Yes"], 0.8, 0.8, 0.8, 1, 1, 1)
  end
  GameTooltip:AddDoubleLine(r.current and L["Updated"] or L["Logged out"],
    tostring(date("%d %b %H:%M", rec.time or 0)), 0.8, 0.8, 0.8, 1, 1, 1)
  local rank, src = Rested.Rank(rec)
  local bonus = 1 + rank * WR.per
  GameTooltip:AddDoubleLine(L["Well Rested"], ("%d/%d (%s)"):format(rank, WR.ranks,
    src == "game" and L["read from the game"] or L["set by you"]), 0.8, 0.8, 0.8, 1, 1, 1)
  local per8 = 5 * bonus
  local fmt = function(v) return (("%.2f"):format(v):gsub("%.?0+$", "")) end
  GameTooltip:AddLine(rec.resting and (L["In an inn or a city: %s%% of a level per 8 hours, up to %s levels."]):format(fmt(per8),
    fmt(CAP * bonus)) or (L["Out in the world: %s%% of a level per 8 hours (a quarter of the inn rate), up to %s levels."]):format(
    fmt(per8 / 4), fmt(CAP * bonus)), 0.6, 0.6, 0.6, true)
  if rec.lastOffline then
    GameTooltip:AddLine(rec.lastOffline == "resting" and L["Last time logged out, the game gave the inn rate."]
      or L["Last time logged out, the game gave the rate out in the world."], 0.6, 0.6, 0.6, true)
  end
  local f = Rested.Factor()
  if f ~= 1 then
    GameTooltip:AddLine((L["Rate corrected to %d%% from what the game gave at your last logins."]):format(floor(f * 100 + 0.5)),
      0.6, 0.6, 0.6, true)
  end
  if not r.current then GameTooltip:AddLine(L["Right-click: forget this character"], 0.6, 0.6, 0.6) end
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
  -- max level / no XP data: the empty well as before
  r.barBg = r:CreateTexture(nil, "BORDER")
  r.barBg:SetPoint("BOTTOMLEFT", BAR_X, 6)
  r.barBg:SetPoint("BOTTOMRIGHT", -2, 6)
  r.barBg:SetHeight(6)
  r.barBg:SetColorTexture(T.well[1], T.well[2], T.well[3], 1)
  -- XP (left) and rested (right): a well, the fill in the game's colour, the text on top
  local function bar(anchor, x, color)
    local b = CreateFrame("Frame", nil, r)
    b:SetHeight(BAR_H)
    b:SetPoint(anchor, x, 3)
    b.bg = b:CreateTexture(nil, "BORDER")
    b.bg:SetAllPoints()
    b.bg:SetColorTexture(T.well[1], T.well[2], T.well[3], 1)
    b.fill = b:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("TOPLEFT")
    b.fill:SetPoint("BOTTOMLEFT")
    b.fill:SetColorTexture(color[1], color[2], color[3], 1)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    local font = b.text:GetFont()
    if font then b.text:SetFont(font, BAR_FONT, "OUTLINE") end
    b.text:SetPoint("CENTER", 0, 0)
    b.text:SetWordWrap(false)
    return b
  end
  r.xpBar = bar("BOTTOMLEFT", BAR_X, Rested.XP_COLOR)
  r.restBar = bar("BOTTOMRIGHT", -2, Rested.RESTED_COLOR)
  r:SetScript("OnEnter", function(self) self.hl:Show() rowTip(self) end)
  r:SetScript("OnLeave", function(self) self.hl:Hide() GameTooltip:Hide() end)
  r:SetScript("OnClick", function(self)
    local d = self.data
    if not d or d.current then return end
    UI:Confirm(win.T, { title = "Bonanza", text = L["Forget %s? It comes back the next time you log in with it."],
      args = { d.key }, accept = L["Forget"], onAccept = function()
        db().chars[d.key] = nil
        Rested.Refresh()
      end })
  end)
  rows[i] = r
  return r
end

-- Column headers: small labels in the row font, a click sorts by the column, a second click reverses;
-- the active one is white with the game's sort arrow, the others muted.
local HEADS = {
  { key = "level", text = L["Lvl"], tip = L["Level"] },
  { key = "name", text = L["Name"], tip = L["Name"] },
  { key = "rested", text = L["Rested"], tip = L["Rested XP now (estimate)"] },
  { key = "full", text = L["Full in"], tip = L["Time until the rested XP is full"] },
}

local function headTip(self)
  GameTooltip:SetOwner(self, "ANCHOR_TOP")
  GameTooltip:AddLine((L["Sort by: %s"]):format(self.info.tip), 1, 1, 1)
  GameTooltip:AddLine(L["Click again to reverse."], 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

buildHeads = function()
  win.heads = {}
  for _, h in ipairs(HEADS) do
    local b = CreateFrame("Button", nil, win)
    b.info = h
    b:SetHeight(HEAD_H)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.label:SetText(h.text)
    b.arrow = b:CreateTexture(nil, "OVERLAY")
    b.arrow:SetTexture(SORT_ARROW)
    b.arrow:SetSize(9, 8)
    local tw = b.label:GetStringWidth() + 12
    b:SetWidth(tw)
    if h.key == "level" then
      -- right edge on the level numbers (x 4 + 22 in the list)
      b:SetPoint("TOPRIGHT", win, "TOPLEFT", 12 + 26 + 2, TOP)
      b.label:SetPoint("RIGHT", b, "RIGHT", 0, 0)
      b.arrow:SetPoint("RIGHT", b.label, "LEFT", -2, 0)
    elseif h.key == "name" then
      b:SetPoint("TOPLEFT", win, "TOPLEFT", 12 + 34, TOP)
      b.label:SetPoint("LEFT", b, "LEFT", 0, 0)
      b.arrow:SetPoint("LEFT", b.label, "RIGHT", 2, 0)
    elseif h.key == "rested" then
      b:SetPoint("TOP", win, "TOP", 0, TOP)
      b.label:SetPoint("CENTER", b, "CENTER", -5, 0)
      b.arrow:SetPoint("LEFT", b.label, "RIGHT", 2, 0)
    else
      -- right edge on the "full in" texts (left of the rest icon)
      b:SetPoint("TOPRIGHT", win, "TOPRIGHT", -12 - 22, TOP)
      b.label:SetPoint("RIGHT", b, "RIGHT", 0, 0)
      b.arrow:SetPoint("RIGHT", b.label, "LEFT", -2, 0)
    end
    b:SetScript("OnClick", function()
      Rested.ClickSort(h.key)
      Rested.Refresh()
    end)
    b:SetScript("OnEnter", headTip)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.heads[#win.heads + 1] = b
  end
end

paintHeads = function()
  if not win.heads then return end
  local T = win.T
  local k, desc = Rested.Sort()
  for _, b in ipairs(win.heads) do
    local on = b.info.key == k
    if on then
      b.label:SetTextColor(1, 1, 1)
      -- the game's arrow points down: as is for highest/latest first, flipped for lowest first
      if desc then b.arrow:SetTexCoord(0, 0.5625, 0, 1) else b.arrow:SetTexCoord(0, 0.5625, 1, 0) end
    else
      b.label:SetTextColor(T.muted[1], T.muted[2], T.muted[3])
    end
    b.arrow:SetShown(on)
  end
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
      r.full:SetText(L["Max level"])
    elseif d.cap <= 0 then
      r.full:SetText("-")
    elseif d.left <= 0 then
      r.full:SetText(L["Full"])
    else
      r.full:SetText((L["full in %s"]):format(Rested.Duration(d.left)))
    end
    local c = d.left <= 0 and T.accent or T.muted
    r.full:SetTextColor(c[1], c[2], c[3])
    r.rest:SetShown(rec.resting and not d.current or (d.current and Rested.RestingNow()) or false)
    -- the name gets the room the right side leaves; never under the "full in" text
    r.name:SetWidth(max(40, listW - 34 - r.full:GetStringWidth() - 30))
    local b = Rested.Bars(rec, d.rested, d.cap)
    r.barBg:SetShown(not b)
    r.xpBar:SetShown(b and true or false)
    r.restBar:SetShown(b and true or false)
    if b then
      local half = max(1, floor((listW - BAR_X - 2 - BAR_GAP) / 2))
      for _, part in ipairs({ { r.xpBar, b.xp, b.xpText, b.xpShort }, { r.restBar, b.rested, b.restedText, b.restedShort } }) do
        local f = part[1]
        f:SetWidth(half)
        f.fill:SetWidth(max(0.01, half * part[2]))
        f.fill:SetShown(part[2] > 0)
        -- never cut: the number alone when the label does not fit
        f.text:SetText(part[3])
        if (tonumber(f.text:GetStringWidth()) or 0) > half - 6 then f.text:SetText(part[4]) end
      end
    end
    r:Show()
  end
  for i = n + 1, #rows do rows[i]:Hide() end
  win.empty:SetShown(n == 0)
  paintHeads()
  if win.wr then win.wr:SetText(("%d/%d"):format(Rested.Rank(nil), WR.ranks)) end
  local h = max(1, n) * ROW_H
  win.list:SetHeight(h)
  win:SetHeight(-TOP + HEAD_H + h + 44)
end

local function build()
  local UI = LibStub("BencepoUI-1.0")
  UI:ApplyStyle(THEME, BonanzaSettings and BonanzaSettings.style, UI:Look(BonanzaSettings))
  local d = db()
  win = UI:CreateWindow({ name = "BonanzaRestedWindow", title = L["Rested"], addon = "Bonanza", compact = 38,
    width = W, height = 200, theme = THEME, accent = THEME.accent, db = d.settings, posKey = "pos" })
  if not d.settings.pos then
    win:ClearAllPoints()
    win:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  end
  win.list = CreateFrame("Frame", nil, win)
  win.list:SetPoint("TOPLEFT", 12, TOP - HEAD_H)
  win.list:SetPoint("TOPRIGHT", -12, TOP - HEAD_H)
  buildHeads()
  win.list:SetHeight(ROW_H)
  win.empty = win.list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.empty:SetPoint("TOPLEFT", 4, -6)
  win.empty:SetPoint("TOPRIGHT", -4, -6)
  win.empty:SetText(L["No characters yet. Each character shows up after logging in with it once."])
  win.empty:SetWordWrap(true)
  -- the switch for max-level characters at the bottom
  local cb = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
  cb:SetSize(20, 20)
  cb:SetPoint("BOTTOMLEFT", 12, 10)
  local label = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  label:SetText(L["Show max-level characters"])
  cb:SetHitRectInsets(0, -(label:GetStringWidth() + 8), 0, 0)
  cb:SetScript("OnShow", function(self) self:SetChecked(db().settings.showMaxed and true or false) end)
  cb:SetScript("OnClick", function(self)
    db().settings.showMaxed = self:GetChecked() and true or nil
    Rested.Refresh()
  end)
  -- Well Rested (Legacy talent) on the same line, right: the rank used for characters the game has
  -- not told it for; a click sets the next rank
  win.wr = win:Button(L["Well Rested"], 40, function()
    local s = db().settings
    s.wellRested = ((tonumber(s.wellRested) or 0) + 1) % (WR.ranks + 1)
    Rested.Refresh()
  end, L["Legacy talent (Adventure tree): rested XP builds up 4% faster and its cap is 4% higher per rank (5/5: +20%, up to 1.8 levels). Used for the characters the game has not told it for (their tooltip says \"set by you\"). Click: next rank."])
  win.wr:SetWidth(40) -- created with the name for its tooltip title; shows the rank
  win.wr:SetText(("%d/%d"):format(Rested.Rank(nil), WR.ranks))
  win.wr:SetPoint("BOTTOMRIGHT", -12, 9)
  win.wrLabel = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.wrLabel:SetPoint("RIGHT", win.wr, "LEFT", -6, 0)
  win.wrLabel:SetText(L["Well Rested"])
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
  "UPDATE_EXHAUSTION", "PLAYER_UPDATE_RESTING", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
  "ZONE_CHANGED_NEW_AREA", "PLAYER_CAMPING", "PLAYER_QUITING" }) do ev:RegisterEvent(e) end
local queued = false
ev:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGOUT" then
    -- the player is torn down already: the last resting state seen in the world counts
    Rested.Record(true)
    return
  end
  if event == "PLAYER_CAMPING" or event == "PLAYER_QUITING" then
    -- the logout countdown: the values are still there
    Rested.Record()
    return
  end
  -- keep the resting state current, so logout knows where the character stood
  Rested.SeeResting()
  if event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" or event == "ZONE_CHANGED_NEW_AREA" then return end
  -- several of these come together (a kill: XP and rest); one write a moment later
  if queued then return end
  queued = true
  C_Timer.After(1, function()
    queued = false
    Rested.Record()
    Rested.Refresh()
  end)
end)
