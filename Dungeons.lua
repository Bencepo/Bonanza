-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The dungeon view of the Spots window (the fourth entry of the switch at its top left): every
-- dungeon and raid you visited with average time, gold and XP per hour, best first. It reads the
-- visits Bonanza.lua records (the character's `dungeons`, last 50); nothing runs while hidden.

local _, ns = ...
local L = ns.L
local Farm, FarmUI = ns.Farm, ns.FarmUI
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort

local Dungeons = {}
ns.Dungeons = Dungeons

local MIN_MINUTES = 10 -- a rate per hour needs this much time inside
local LEVELS = 3       -- "your level": visits up to this many levels away

local kit = FarmUI.kit
local THEME = kit.THEME

---------------------------------------------------------------------------
-- numbers (no frames: tests/dungeons_spec.lua)
---------------------------------------------------------------------------

-- Visits per dungeon: { key, name, visits, minutes, avg, lo, hi, kills, deaths, last, gph, xph, ah }.
-- Grouped by instance ID; older visits have only a name and join the ID seen with that name.
-- level: only visits around it, nil: all. Gold = the change of your gold inside plus the loot's value.
function Dungeons.Groups(list, level)
  local idOf = {}
  for _, d in ipairs(list or {}) do
    if d.id and d.name then idOf[d.name] = d.id end
  end
  local by, out = {}, {}
  for _, d in ipairs(list or {}) do
    local minutes, at = tonumber(d.minutes) or 0, tonumber(d.level)
    if d.name and minutes > 0 and (not level or (at and math.abs(at - level) <= LEVELS)) then
      local key = d.id or idOf[d.name] or d.name
      local g = by[key]
      if not g then
        g = { key = key, visits = 0, minutes = 0, kills = 0, deaths = 0, copper = 0, xp = 0, ah = 0 }
        by[key] = g
        out[#out + 1] = g
      end
      g.name = d.name -- the newest visit names it (the client language may have changed)
      g.visits = g.visits + 1
      g.minutes = g.minutes + minutes
      g.kills = g.kills + (d.kills or 0)
      g.deaths = g.deaths + (d.deaths or 0)
      g.copper = g.copper + (d.copper or 0) + (d.worth or d.loot or 0)
      g.xp = g.xp + (d.xp or 0)
      if d.worth then g.ah = g.ah + 1 end
      if at then g.lo, g.hi = min(g.lo or at, at), max(g.hi or at, at) end
      if d.date and (not g.last or d.date > g.last) then g.last = d.date end
    end
  end
  for _, g in ipairs(out) do
    g.avg = g.minutes / g.visits
    if g.minutes >= MIN_MINUTES then
      g.gph = g.copper * 60 / g.minutes
      if g.xp > 0 then g.xph = g.xp * 60 / g.minutes end
    end
  end
  return out
end

-- The names of all dungeons any character visited: { [name] = true }.
function Dungeons.Names()
  local out = {}
  for _, rec in pairs(type(BonanzaDB) == "table" and BonanzaDB or {}) do
    for _, d in ipairs(type(rec) == "table" and type(rec.dungeons) == "table" and rec.dungeons or {}) do
      if d.name then out[d.name] = true end
    end
  end
  return out
end

-- Best first by "gph" or "xph"; those without a rate last, by name.
function Dungeons.Sort(groups, by)
  tsort(groups, function(a, b)
    local x, y = a[by], b[by]
    if x ~= y then
      if x and y then return x > y end
      return x ~= nil
    end
    return a.name < b.name
  end)
  return groups
end

-- XP per hour while leveling, gold at the level cap; the saved choice stays for later.
function Dungeons.SortBy(cfg)
  if FarmUI.AtMax() or cfg.dungeonSort == "gph" then return "gph" end
  return "xph"
end

local function duration(minutes)
  minutes = max(1, floor(minutes + 0.5))
  if minutes < 60 then return (L["%dm"]):format(minutes) end
  return (L["%dh %02dm"]):format(floor(minutes / 60), minutes % 60)
end
Dungeons.duration = duration

local function levels(g)
  if not g.lo then return nil end
  return (L["lvl %s"]):format(g.lo == g.hi and tostring(g.lo) or (g.lo .. "-" .. g.hi))
end

---------------------------------------------------------------------------
-- the view
---------------------------------------------------------------------------

local function fontString(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

-- never cut: the wanted size, then smaller while the text is wider than its room
local function fit(fs, size, room)
  kit.sizeFont(fs, size)
  while size > 7 and ((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0) > room do
    size = size - 1
    kit.sizeFont(fs, size)
  end
end

-- win: the Spots window; o.refresh draws it again.
function Dungeons.Attach(win, o)
  local UI = kit.UI()
  local cfg = Farm.db().settings
  local view = {}

  local panel = CreateFrame("Frame", nil, win)
  panel:Hide()

  local which = kit.segmented(panel, { { false, L["Your level"] }, { true, L["All"] } },
    function() return cfg.dungeonsAll == true end, function(v) cfg.dungeonsAll = v or nil o.refresh() end,
    { L["Visits up to 3 levels from yours"], L["All recorded visits (the last 50)"] })
  which:SetWidth(GetLocale() == "deDE" and 150 or 130)
  which:SetPoint("TOPLEFT", 12, -6)
  local sort = kit.segmented(panel, { { "gph", nil, "coin" }, { "xph", nil, "star" } },
    function() return Dungeons.SortBy(cfg) end, function(v) cfg.dungeonSort = v o.refresh() end,
    { L["Sort by gold per hour"], L["Sort by XP per hour"] })
  sort:SetWidth(68)
  sort:SetPoint("TOPRIGHT", -12, -6)

  local line = panel:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 0, -36)
  line:SetPoint("TOPRIGHT", 0, -36)

  local hint = fontString(win, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 12)
  hint:SetPoint("BOTTOMRIGHT", -110, 12)
  hint:SetText(L["Mouse over: details."])
  hint:Hide()

  -- columns from the right: width at text size 12
  local COLS = { { L["TIME"], 52 }, { L["GOLD/H"], 84 }, { L["XP/H"], 46 } }
  local headName = fontString(panel, "GameFontDisableSmall")
  headName:SetPoint("TOPLEFT", 14, -43)
  headName:SetText(L["DUNGEON"])
  local heads = {}
  for i, c in ipairs(COLS) do
    heads[i] = fontString(panel, "GameFontDisableSmall", "CENTER")
    heads[i]:SetText(c[1])
  end
  local function colW(i) return floor(COLS[i][2] * kit.textSize() / 12 + 0.5) end
  -- places the cells right to left and returns the room they take
  local function place(cells, y)
    local top, x = FarmUI.AtMax(), 12
    cells[3]:SetShown(not top)
    for i = top and 2 or 3, 1, -1 do
      cells[i]:ClearAllPoints()
      cells[i]:SetPoint("TOPRIGHT", -x, y)
      cells[i]:SetWidth(colW(i))
      x = x + colW(i) + 4
    end
    return x
  end

  local body = CreateFrame("Frame", nil, panel)
  body:SetPoint("TOPLEFT", 0, -58)
  body:SetPoint("BOTTOMRIGHT", 0, 0)
  body.rows, body.data, body.offset = {}, {}, 0
  local empty = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  empty:SetPoint("TOPLEFT", 16, -16)
  empty:SetPoint("TOPRIGHT", -16, -16)
  empty:SetWordWrap(true)

  local function rowH() return kit.textSize() * 2 + 10 end
  local function visible() return max(1, floor((body:GetHeight() or 200) / rowH())) end

  local function tip(t, g)
    local function add(label, value) t:AddDoubleLine(label, value, 0.7, 0.7, 0.7, 1, 1, 1) end
    t:AddLine(g.name)
    add(L["Visits"], g.visits)
    add(L["Average time"], duration(g.avg))
    -- kills are counted by their XP line, so there are none to show at the level cap
    if g.kills > 0 then add(L["Kills"], FarmUI.num(g.kills)) end
    add(L["Deaths"], g.deaths)
    if g.last then add(L["Last visit"], g.last:sub(1, 10)) end
    if not g.gph then t:AddLine(L["Per hour from 10 minutes inside."], 0.6, 0.6, 0.6, true) end
    t:AddLine(g.ah == 0 and L["Loot at the vendor price."]
      or g.ah == g.visits and L["Loot at the auction price, else the vendor price."]
      or L["Loot at the auction price, older visits at the vendor price."], 0.6, 0.6, 0.6, true)
  end

  local function row(i)
    local r = body.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, body)
    r:EnableMouse(true)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.line = r:CreateTexture(nil, "BORDER")
    r.line:SetPoint("TOPLEFT", 10, 0)
    r.line:SetPoint("TOPRIGHT", -10, 0)
    r.line:SetHeight(1)
    r.line:SetColorTexture(THEME.line[1], THEME.line[2], THEME.line[3], 0.6)
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetPoint("TOPLEFT", 0, 0)
    r.mark:SetPoint("BOTTOMLEFT", 0, 0)
    r.mark:SetWidth(2)
    r.mark:SetColorTexture(0.373, 0.827, 0.604, 1)
    r.name = fontString(r)
    r.name:SetPoint("TOPLEFT", 14, -5)
    r.sub = fontString(r, "GameFontDisableSmall")
    r.cells = { fontString(r, nil, "CENTER"), fontString(r, nil, "CENTER"), fontString(r, nil, "CENTER") }
    r:SetScript("OnEnter", function(self)
      if not self.group then return end
      self.bg:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.10)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      tip(GameTooltip, self.group)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function(self)
      self.bg:SetColorTexture(0, 0, 0, 0)
      GameTooltip:Hide()
    end)
    body.rows[i] = r
    return r
  end

  function body:Draw()
    local size, rh, n = kit.textSize(), rowH(), visible()
    local width, by = win:GetWidth() or 360, Dungeons.SortBy(cfg)
    place(heads, -43)
    for i = 1, n do
      local g = self.data[i + self.offset]
      local r = g and row(i) or self.rows[i]
      if r then
        r.group = g
        r:SetShown(g ~= nil)
      end
      if g then
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rh)
        r:SetPoint("TOPRIGHT", 0, -(i - 1) * rh)
        r:SetHeight(rh)
        local room = width - 14 - place(r.cells, -5)
        r.name:SetWidth(room)
        r.name:SetText(g.name)
        fit(r.name, size, room)
        local lv = levels(g)
        r.sub:ClearAllPoints()
        r.sub:SetPoint("TOPLEFT", 14, -(size + 9))
        r.sub:SetWidth(width - 26)
        r.sub:SetText((g.visits == 1 and L["%d visit"] or L["%d visits"]):format(g.visits) .. (lv and ns.SEP .. lv or ""))
        fit(r.sub, size - 2, width - 26)
        local none = kit.MUTED .. "-|r"
        r.cells[1]:SetText(duration(g.avg))
        r.cells[2]:SetText(g.gph and UI:Coins(g.gph, 10) or none)
        r.cells[3]:SetText(g.xph and ("|cffa98bff" .. FarmUI.num(g.xph) .. "|r") or none)
        for c = 1, 3 do fit(r.cells[c], size - 1, colW(c)) end
        r.line:SetShown(i > 1)
        r.mark:SetShown(i + self.offset == 1 and g[by] ~= nil)
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
  end
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(self, delta)
    self.offset = max(0, min(self.offset - delta * 2, max(0, #self.data - visible())))
    self:Draw()
  end)
  body:SetScript("OnSizeChanged", function(self) self:Draw() end)

  -- y: where the view starts below the window's header
  function view:Show(y)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", 0, y)
    panel:SetPoint("BOTTOMRIGHT", 0, 30)
    panel:Show()
    hint:Show()
    local level = UnitLevel("player") or 1
    which.buttons[1].text:SetText((L["Level %d"]):format(level))
    which:Refresh()
    sort:SetShown(not FarmUI.AtMax()) -- gold alone: nothing to choose
    sort:Refresh()
    local visits = ns.store and ns.store().dungeons or {}
    body.data = Dungeons.Sort(Dungeons.Groups(visits, cfg.dungeonsAll ~= true and level or nil), Dungeons.SortBy(cfg))
    body.offset = max(0, min(body.offset, max(0, #body.data - visible())))
    empty:SetText(#body.data > 0 and "" or #visits > 0 and L["No visit around your level yet. All shows the others."]
      or L["No dungeon runs yet. Your next one shows up here."])
    body:Draw()
  end

  function view:Hide()
    panel:Hide()
    hint:Hide()
  end

  view.test = { body = body, sort = sort, which = which, empty = empty, tip = tip, heads = heads }
  return view
end
