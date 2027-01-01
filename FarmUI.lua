-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The farm card: a small card (radar round, radar square or simple), open by default, dragged
-- anywhere. Click: the Bonanza bar (Bonanza.lua) on or off. Right-click: start / stop.
-- Since 2.0 the big farm window is gone: its numbers and buttons are parts of the Bonanza bar, and
-- two windows of their own open from the bar's buttons:
-- * Spots: a table of the spots for your level (respawn, gold and XP per hour), yours lit,
--   hyperspawns with the green flame. A click sets a map pin.
-- * Loot: the session's loot as a list by value with a share bar, or the mobs by XP.
-- Settings live in the Bonanza menu (gear).
-- Card on/off: /bz card, Shift-click on the minimap button. Closed stays closed until opened again.

local _, ns = ...
local Farm, Share = ns.Farm, ns.Share
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort
local L = ns.L

local FarmUI = {}
ns.FarmUI = FarmUI

-- the logo family with Bonanza's green, as in the options window
local THEME = { accent = { 0.498, 0.749, 0.247, 1 } }
local GOLD_RGB, XP_RGB = { 0.929, 0.737, 0.349 }, { 0.663, 0.545, 1 }
local GREEN, VIOLET, MUTED = "|cff5fd39a", "|cffa98bff", "|cff9a9486"
local ROW_H = 17
local MAX_ROWS = 40
local lootWin

---------------------------------------------------------------------------
-- formatting
---------------------------------------------------------------------------

local function money(c, short)
  c = floor(tonumber(c) or 0)
  local g, s, k = floor(c / 10000), floor(c / 100) % 100, c % 100
  if short then
    if g >= 100 then return ("%dg"):format(g) end
    if g > 0 then return ("%dg %ds"):format(g, s) end
    if s > 0 then return (L["%ds %dc"]):format(s, k) end
    return (L["%dc"]):format(k)
  end
  if g > 0 then return (L["|cffffd700%d|rg |cffc7c7cf%02d|rs |cffeda55f%02d|rc"]):format(g, s, k) end
  if s > 0 then return (L["|cffc7c7cf%d|rs |cffeda55f%02d|rc"]):format(s, k) end
  return (L["|cffeda55f%d|rc"]):format(k)
end
FarmUI.money = money

local function num(n)
  n = floor((tonumber(n) or 0) + 0.5)
  if n >= 1000000 then return ("%.1fM"):format(n / 1000000) end
  if n >= 10000 then return ("%.1fk"):format(n / 1000) end
  return tostring(n)
end
FarmUI.num = num

local function hm(sec)
  sec = floor(tonumber(sec) or 0)
  return ("%d:%02d"):format(floor(sec / 3600), floor(sec / 60) % 60)
end

-- A respawn time: seconds below two minutes, else minutes.
local function secs(sec)
  if sec < 120 then return ("%ds"):format(floor(sec + 0.5)) end
  return ("%dm"):format(floor(sec / 60 + 0.5))
end

local function respawnText(sec, n)
  if not sec then return "|cff808080-|r" end
  if Farm.IsHyper(sec, n) then return "|cff5fd39a" .. secs(sec) .. " HYPER|r" end
  return secs(sec)
end
FarmUI.respawnText = respawnText

---------------------------------------------------------------------------
-- spots: own, other players, the starting list
---------------------------------------------------------------------------

local STATUS_TEXT = { confirmed = L["Confirmed fast by Blizzard and players."], reported = L["Reported fast by players."],
  quest = L["Fast while a quest there is active."], unconfirmed = L["From guides, not confirmed."],
  slowed = L["Blizzard slowed it since launch."] }

-- All spots: own, other players', starting list. Each: name, lo, hi, resp, n, gph, xph, source,
-- map, x, y, note.
-- A grinding spot: your own kills there (15 or more) with a measured respawn or a steady pace
-- (40 kills an hour). Capitals and other rest areas never count: things die there too (guards,
-- critters, duels), but nobody grinds there.
function FarmUI.IsGrindSpot(s)
  if s.hub or Farm.IsTown(s) then return false end
  if (s.kills or 0) < 15 then return false end
  if #(s.samples or {}) > 0 then return true end
  local r = Farm.Rates(s)
  return (r.kph or 0) >= 40
end

function FarmUI.AllSpots()
  local out, have = {}, {}
  local d = Farm.db()
  local hidden = d.settings and d.settings.hiddenSpots or {}
  local names = ns.Dungeons and ns.Dungeons.Names()
  for key, s in pairs(d.spots) do
    if type(s) == "table" and not hidden[key] and FarmUI.IsGrindSpot(s) and not Farm.IsDungeon(s, names) then
      local lo, hi = Farm.SpotLevels(s)
      local resp, n = Farm.Respawn(s)
      local r = Farm.Rates(s)
      out[#out + 1] = { key = key, name = Farm.SpotName(s, key), lo = lo, hi = hi, resp = resp, n = n,
        gph = r.gph, xph = r.xph, source = "own", map = s.map, x = s.x, y = s.y, mob = Farm.SpotMainMob(s),
        hours = r.hours }
      have[key] = out[#out]
    end
  end
  if Share and Share.Enabled() then
    for key, e in pairs(d.shared) do
      local sm = type(e) == "table" and not Farm.IsTown(e) and Share.Summary(e)
      if sm and not hidden[key] and not Farm.IsDungeon({ map = e.map, sub = e.sub, x = sm.x, y = sm.y }, names) then
        local own = have[key]
        if own then
          own.players, own.entry = sm.players, e
          if not own.resp and sm.resp then own.resp, own.n = sm.resp, sm.n end
        else
          local name = e.sub ~= "" and e.sub or nil
          local info = e.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(e.map)
          local zone = info and info.name or "?"
          out[#out + 1] = { key = key, name = name and (name .. " (" .. zone .. ")") or zone, lo = sm.lo, hi = sm.hi,
            resp = sm.resp, n = sm.n, gph = sm.gph, xph = sm.xph, source = "shared", map = e.map, x = sm.x,
            y = sm.y, mob = sm.mob, players = sm.players, entry = e }
        end
      end
    end
  end
  for i, s in ipairs(ns.SPOTS or {}) do
    if not hidden["list:" .. i] then out[#out + 1] = { key = "list:" .. i, name = s.sub .. " (" .. s.zone .. ")", lo = s.min, hi = s.max,
      source = "list", map = s.map, x = s.x, y = s.y, mob = s.mobs, status = s.status, note = s.note,
      kind = s.kind } end
  end
  return out
end

local LIST_RANK = { confirmed = 1, reported = 2, quest = 3, unconfirmed = 4, slowed = 6 }

local function spotScore(s, sortBy)
  if sortBy == "xp" then return s.xph or -1 end
  if sortBy == "gold" then return s.gph or -1 end
  -- respawn: measured hyperspawns first, then the fastest, then the list by status
  if s.resp then return 100000 - s.resp end
  if s.status then return 1000 - (LIST_RANK[s.status] or 5) * 10 end
  return 0
end

---------------------------------------------------------------------------
-- "For you" (#70, 1a): one score per spot from its parts, each 0..1 times its weight.
-- Value: XP per hour while levelling, gold per hour at max level (your class's median where 2 or
-- more players of your class reported the spot, else everyone's), measured against the best spot
-- in the list. Level fit: mobs from 1 below to 2 above you best, 3 or more below low (grey XP).
-- Data: your own measurements > other players' medians > the starting list. Hyperspawn. Travel:
-- same zone > same continent > elsewhere (no flight path data, so it stays that coarse).
---------------------------------------------------------------------------

local WEIGHTS = { value = 35, level = 25, data = 15, hyper = 15, travel = 10 }
local PART_NAMES = { value = L["Value"], level = L["Level fit"], data = L["Data"], hyper = L["Respawn"], travel = L["Travel"] }
local PART_ORDER = { "value", "level", "data", "hyper", "travel" }
FarmUI.WEIGHTS = WEIGHTS
local LIST_HYPER = { confirmed = 0.8, reported = 0.6, quest = 0.4, unconfirmed = 0.3, slowed = 0 }

local continentOf = {}
local function continent(map)
  if not map then return nil end
  if continentOf[map] ~= nil then return continentOf[map] or nil end
  local id, found = map, false
  for _ = 1, 8 do
    local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(id)
    if not info then break end
    if info.mapType == 2 then found = id break end -- Enum.UIMapType.Continent
    if not info.parentMapID or info.parentMapID == 0 then break end
    id = info.parentMapID
  end
  continentOf[map] = found
  return found or nil
end

local function maxLevel()
  local m = GetMaxPlayerLevel and GetMaxPlayerLevel()
  return tonumber(m) or 60
end

-- At the level cap XP means nothing: the bar, the cards and the Spots window leave it out. The
-- saved choices (sort, parts of the bar, XP ring) stay for the characters still levelling.
function FarmUI.AtMax() return (UnitLevel("player") or 0) >= maxLevel() end

-- What "For you" needs about the player, read once per refresh.
function FarmUI.ForYouContext(level)
  local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
  if (issecretvalue and issecretvalue(map)) or type(map) ~= "number" then map = nil end
  return { level = level, max = level >= maxLevel(), map = map, continent = continent(map),
    class = Share and Share.MyClassLetter and Share.MyClassLetter() or nil }
end

local function levelFit(s, level)
  if not (s.lo or s.hi) then return 0.5, nil end
  local lo, hi = s.lo or s.hi, s.hi or s.lo
  local d = floor((lo + hi) / 2 + 0.5) - level
  local fit
  if d >= -1 and d <= 2 then fit = 1
  elseif d > 2 then fit = max(0, 1 - (d - 2) * 0.3)
  elseif d == -2 then fit = 0.5
  else fit = 0.1 end
  local why
  if d >= -1 and d <= 1 then why = L["Your level"] elseif d > 0 then why = (L["+%d levels"]):format(d) else why = (L["%d levels"]):format(d) end
  return fit, why
end

-- Score, parts and reason of every row (in place: s.fy = { score, parts, reason }).
function FarmUI.ScoreForYou(rows, ctx)
  local metric = ctx.max and "gph" or "xph"
  local best = 0
  for _, s in ipairs(rows) do
    local v, cls = s[metric], nil
    if s.entry and ctx.class and Share and Share.ClassRate then
      local cv = Share.ClassRate(s.entry, ctx.class, metric)
      if cv then v, cls = cv, true end
    end
    s.fyValue, s.fyClass = v, cls
    if v and v > best then best = v end
  end
  for _, s in ipairs(rows) do
    local parts, why = {}, {}
    local lf, lwhy = levelFit(s, ctx.level)
    parts.level = lf
    if lwhy then why[#why + 1] = lwhy end
    local hyper = Farm.IsHyper(s.resp, s.n)
    if hyper then
      parts.hyper = 1
      why[#why + 1] = (L["hyperspawn (%d s)"]):format(floor(s.resp + 0.5))
    elseif s.resp then
      parts.hyper = max(0, min(0.7, 1 - s.resp / 300))
    else
      parts.hyper = LIST_HYPER[s.status or ""] or 0
    end
    if s.fyValue and best > 0 then
      parts.value = s.fyValue / best
      if s.fyClass then why[#why + 1] = L["your class did well"] end
      if s.source == "shared" and s.players then
        local amount = metric == "gph" and money(s.fyValue, true) or (L["%s XP"]):format(num(s.fyValue))
        why[#why + 1] = (s.players == 1 and L["%s/h from %d player"] or L["%s/h from %d players"]):format(amount, s.players)
      end
    else
      parts.value = s.source == "list" and 0.3 or 0
    end
    parts.data = s.source == "own" and 1 or (s.source == "shared" and min(0.8, 0.4 + 0.1 * (s.players or 1)) or 0.25)
    if s.source == "own" then why[#why + 1] = L["your data"] end
    if ctx.map and s.map == ctx.map then
      parts.travel = 1
      why[#why + 1] = L["same zone"]
    elseif ctx.continent and continent(s.map) == ctx.continent then
      parts.travel = 0.5
      why[#why + 1] = L["same continent"]
    else
      parts.travel = 0
      local zone = (s.name or ""):match("%(([^()]*)%)$")
      if zone then why[#why + 1] = (L["%s (other zone)"]):format(zone) end
    end
    local score = 0
    for k, w in pairs(WEIGHTS) do score = score + (parts[k] or 0) * w end
    s.fy = { score = score, parts = parts, reason = table.concat(why, ns.SEP) }
  end
end

-- The "Why" block of a spot's tooltip.
function FarmUI.WhyLines(tip, s)
  if not s.fy then return end
  tip:AddLine(" ")
  tip:AddLine((L["Why (score %d of 100)"]):format(floor(s.fy.score + 0.5)), THEME.accent[1], THEME.accent[2], THEME.accent[3])
  for _, k in ipairs(PART_ORDER) do
    local got = (s.fy.parts[k] or 0) * WEIGHTS[k]
    tip:AddDoubleLine(PART_NAMES[k], ("%d / %d"):format(floor(got + 0.5), WEIGHTS[k]), 0.8, 0.8, 0.8, 1, 1, 1)
  end
  if s.fyClass then tip:AddLine(L["Value from players of your class."], 0.66, 0.55, 1) end
end

function FarmUI.SpotsFor(level, range, sortBy, all)
  local rows = {}
  for _, s in ipairs(FarmUI.AllSpots()) do
    local fits = all
    if not fits then
      if s.lo or s.hi then
        local lo, hi = s.lo or s.hi, s.hi or s.lo
        fits = lo <= level + range and hi >= level - range
      else
        fits = s.source ~= "list"
      end
    end
    if fits then rows[#rows + 1] = s end
  end
  if sortBy == "foryou" then
    FarmUI.ScoreForYou(rows, FarmUI.ForYouContext(level))
    tsort(rows, function(a, b)
      if a.fy.score ~= b.fy.score then return a.fy.score > b.fy.score end
      return a.name < b.name
    end)
    return rows
  end
  tsort(rows, function(a, b)
    local sa, sb = spotScore(a, sortBy), spotScore(b, sortBy)
    if sa ~= sb then return sa > sb end
    return a.name < b.name
  end)
  return rows
end

-- Leaderboard rows (Share.Board) with a spot name for the list and the map pin.
function FarmUI.TopRows(metric, level, all)
  if not Share then return {} end
  local rows = Share.Board(metric, not all and level or nil, 3)
  for _, b in ipairs(rows) do
    if not b.spot then
      local info = b.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(b.map)
      local zone = info and info.name or "?"
      b.spot = (b.sub and b.sub ~= "" and not b.sub:match("^~")) and (b.sub .. " (" .. zone .. ")") or zone
    end
    b.name = b.spot
  end
  return rows
end

local function setWaypoint(s)
  -- x and y 0: a shared result without a position
  if not (s.map and s.x and s.y and (s.x > 0 or s.y > 0) and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then
    print((L["|cff7fbf3fBonanza:|r no map position known for %s."]):format(s.name))
    return
  end
  local ok = pcall(function()
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.map, s.x / 100, s.y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  end)
  if ok then
    print((L["|cff7fbf3fBonanza:|r map pin set: %s at %.1f, %.1f"]):format(s.name, s.x, s.y))
  else
    print((L["|cff7fbf3fBonanza:|r %s is at %.1f, %.1f"]):format(s.name, s.x, s.y))
  end
end


---------------------------------------------------------------------------
-- building blocks
---------------------------------------------------------------------------

-- width < 0: the text reaches to that distance from the parent's right edge (follows resizing)
local function text(parent, template, x, y, width, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", x, y)
  if width and width < 0 then fs:SetPoint("TOPRIGHT", width, y) elseif width then fs:SetWidth(width) end
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function rect(parent, color, a)
  local t = parent:CreateTexture(nil, "BACKGROUND")
  t:SetColorTexture(color[1], color[2], color[3], a or color[4] or 1)
  return t
end

local function separator(parent, y)
  local t = rect(parent, THEME.line)
  t:SetPoint("TOPLEFT", 0, y)
  t:SetPoint("TOPRIGHT", 0, y)
  t:SetHeight(1)
  return t
end

-- Rows of two texts (left, right): as many as the height allows, mouse wheel scrolls, a click
-- and a tooltip per item. Fills its parent below y.
-- The text size of the Spots and Loot windows (Bonanza menu > Farming), 10 to 20.
local function textSize()
  local v = tonumber(Farm.Setting("windowText", 13)) or 13
  return max(10, min(20, floor(v)))
end
-- fn every period seconds while frame shows; skip(frame) true: not this time.
local function every(frame, period, fn, skip)
  local age = 0
  frame:HookScript("OnUpdate", function(self, dt)
    age = age + dt
    if age < period or (skip and skip(self)) then return end
    age = 0
    pcall(fn)
  end)
end

local function sizeFont(fs, size)
  local path, _, flags = fs:GetFont()
  if path then fs:SetFont(path, size, flags) end
end

-- big: rows in the windows' text size (the loot window), else small rows.
local function makeList(parent, y, onClick, tooltip, big)
  local rowH = big and (textSize() + 9) or ROW_H
  local font = big and "GameFontHighlight" or "GameFontHighlightSmall"
  local list = CreateFrame("Frame", nil, parent)
  list:SetPoint("TOPLEFT", 0, y)
  list:SetPoint("BOTTOMRIGHT", 0, 2)
  list.offset, list.data, list.rows = 0, {}, {}
  local function row(i)
    local r = list.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, list)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
    r:SetPoint("TOPRIGHT", 0, -(i - 1) * rowH)
    r:SetHeight(rowH)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.10)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(13, 13)
    r.icon:SetPoint("LEFT", 10, 0)
    r.right = r:CreateFontString(nil, "OVERLAY", font)
    r.right:SetPoint("RIGHT", -10, 0)
    r.right:SetJustifyH("RIGHT")
    r.left = r:CreateFontString(nil, "OVERLAY", font)
    r.left:SetJustifyH("LEFT")
    r.left:SetWordWrap(false)
    if big then
      sizeFont(r.left, textSize())
      sizeFont(r.right, textSize())
    end
    r:SetScript("OnClick", function(self) if self.item and onClick then onClick(self.item) end end)
    r:SetScript("OnEnter", function(self)
      local tip = list.tooltipFn or tooltip
      if self.item and tip and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        tip(GameTooltip, self.item)
        GameTooltip:Show()
      end
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    list.rows[i] = r
    return r
  end
  list.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  list.empty:SetPoint("TOPLEFT", 16, -24)
  list.empty:SetPoint("TOPRIGHT", -16, -24)
  function list:Visible()
    local h = self:GetHeight()
    return min(MAX_ROWS, max(1, floor((tonumber(h) or 0) / rowH)))
  end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = max(0, min(self.offset - delta * 2, max(0, #self.data - self:Visible())))
    self:Draw()
  end)
  list:SetScript("OnSizeChanged", function(self) self:Draw() end)
  function list:Set(data, emptyText)
    self.data = data
    self.offset = max(0, min(self.offset, max(0, #data - self:Visible())))
    self.empty:SetText(#data == 0 and (emptyText or "") or "")
    self:Draw()
  end
  function list:Draw()
    -- the windows' text size: fonts, row heights and places follow a change
    if big and self.size ~= textSize() then
      self.size = textSize()
      rowH = self.size + 9
      for i, r in ipairs(self.rows) do
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        r:SetPoint("TOPRIGHT", 0, -(i - 1) * rowH)
        r:SetHeight(rowH)
        sizeFont(r.left, self.size)
        sizeFont(r.right, self.size)
      end
    end
    local n = self:Visible()
    for i = 1, n do
      local r = row(i)
      local item = self.data[i + self.offset]
      r.item = item
      if item then
        local x = (item.icon or item.dot) and (big and rowH + 10 or 28) or 10
        r.left:ClearAllPoints()
        r.left:SetPoint("LEFT", x, 0)
        r.left:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
        -- big rows: the value takes the room it needs, the name gives way
        r.right:SetWidth(big and 0 or (item.rightW or 60))
        r.right:SetWordWrap(false)
        r.left:SetText(item.left or "")
        r.right:SetText(item.right or "")
        if item.dot then
          r.icon:SetColorTexture(item.dot[1], item.dot[2], item.dot[3], 1)
          r.icon:SetSize(6, 6)
          r.icon:SetPoint("LEFT", 14, 0)
        else
          r.icon:SetTexture(item.icon)
          r.icon:SetSize(big and rowH - 5 or 13, big and rowH - 5 or 13)
          r.icon:SetPoint("LEFT", 10, 0)
        end
        r.icon:SetShown(item.icon ~= nil or item.dot ~= nil)
        if item.bar then
          r.bar = r.bar or r:CreateTexture(nil, "BORDER")
          r.bar:ClearAllPoints()
          r.bar:SetPoint("BOTTOMLEFT", x, 1)
          r.bar:SetHeight(2)
          local bw = (r:GetWidth() or 200) - x - 10
          r.bar:SetWidth(max(1, bw * min(1, item.bar)))
          local c = item.barColor or THEME.accent
          r.bar:SetColorTexture(c[1], c[2], c[3], c[4] or 0.6)
          r.bar:Show()
        elseif r.bar then
          r.bar:Hide()
        end
        if item.hl then
          r.bg:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.08)
        else
          r.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.025 or 0)
        end
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
  end
  return list
end

-- Name, quality and icon. An item the game has not loaded yet is requested; the loot window
-- redraws when it arrives (GET_ITEM_INFO_RECEIVED). The icon is known at once.
-- Items asked for (item ID -> true): only their data makes the loot window redraw, not the bursts
-- other addons ask for (SpikeSpotter, Dec 25: a profession addon requested hundreds).
local itemAsked = {}
local function itemInfo(id)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local ok, name, _, quality, _, _, _, _, _, _, texture = pcall(C_Item.GetItemInfo, id)
  if not ok then return nil end
  if not name and C_Item.RequestLoadItemDataByID then
    itemAsked[id] = true
    pcall(C_Item.RequestLoadItemDataByID, id)
  end
  local icon
  if texture then
    icon = texture
  elseif C_Item.GetItemIconByID then
    local okI, ic = pcall(C_Item.GetItemIconByID, id)
    if okI then icon = ic end
  end
  return name, quality, icon
end

local function qualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
  if c and c.hex then return c.hex end
  return "|cffffffff"
end

-- Loot of a record sorted by value: list items for makeList.
local function lootRows(items)
  local data, best, sum = {}, 0, 0
  for id, n in pairs(items or {}) do
    local v, src = Farm.ItemPrice(id)
    local name, q, tex = itemInfo(id)
    local total = (v or 0) * n
    best = max(best, total)
    sum = sum + total
    data[#data + 1] = { id = id, total = total, icon = tex, src = src, rightW = 96, n = n, v = v,
      left = (name and (qualityColor(q) .. name .. "|r") or (MUTED .. L["loading..."] .. "|r")) .. (n > 1 and (MUTED .. " x" .. n .. "|r") or "") }
  end
  -- the value and, small behind it, its share of the items' value
  for _, d in ipairs(data) do
    local share = sum > 0 and floor(d.total / sum * 100 + 0.5) or 0
    d.right = d.v and (money(d.total, true) .. MUTED .. ("  %d%%|r"):format(share)) or "?"
  end
  tsort(data, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    return a.id < b.id
  end)
  for i, d in ipairs(data) do d.hl = i <= 3 and d.total > 0 and d.total >= best * 0.25 end
  return data
end

local function lootTooltip(tip, item)
  if item.id and tip.SetItemByID then tip:SetItemByID(item.id) end
  if item.src == "ah" then tip:AddLine(L["Bonanza: valued at the auction price"], 0.6, 0.8, 1)
  elseif item.src then tip:AddLine(L["Bonanza: valued at the vendor price"], 0.6, 0.8, 1) end
end

local UI -- BencepoUI, set by ready()


-- The respawn as an icon: a green flame on a hyperspawn, a clock once a respawn is measured,
-- an hourglass while measuring; the details on hover.
local function respawnIcon(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.icon:SetAllPoints()
  f.glow = f:CreateTexture(nil, "BACKGROUND")
  f.glow:SetTexture(UI:Art("Bonanza") .. "glow")
  f.glow:SetBlendMode("ADD")
  f.glow:SetSize(size * 2.6, size * 2.6)
  f.glow:SetPoint("CENTER")
  f.glow:SetVertexColor(0.373, 0.827, 0.604, 0.55)
  f:EnableMouse(true)
  f:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    local resp, n = self.resp, self.n
    if self.hyper then
      GameTooltip:AddLine(L["Hyperspawn"], 0.373, 0.827, 0.604)
      GameTooltip:AddLine((L["The mobs here come back after %d seconds (median of %d kills): farm right here."]):format(floor(resp + 0.5), n), 1, 1, 1, true)
    elseif resp then
      GameTooltip:AddLine(L["Respawn"])
      GameTooltip:AddLine((L["The mobs here come back after %s (median of %d kills). A hyperspawn is %d s or less."]):format(
        resp < 120 and (L["%d s"]):format(floor(resp + 0.5)) or (L["%d min"]):format(floor(resp / 60 + 0.5)), n, Farm.Setting("hyperSec", Farm.HYPER_SEC)), 1, 1, 1, true)
    else
      GameTooltip:AddLine(L["Measuring the respawn"])
      GameTooltip:AddLine((L["Bonanza times how fast the mobs here come back: %d of 3 kills so far."]):format(n or 0), 1, 1, 1, true)
    end
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function f:Set(resp, n)
    self.resp, self.n, self.hyper = resp, n, Farm.IsHyper(resp, n)
    local art = UI:Art("Bonanza")
    if self.hyper then
      self.icon:SetTexture(art .. "flame")
      self.icon:SetVertexColor(0.373, 0.827, 0.604, 1)
    elseif resp then
      self.icon:SetTexture(art .. "clock")
      self.icon:SetVertexColor(THEME.muted[1], THEME.muted[2], THEME.muted[3], 1)
    else
      self.icon:SetTexture(art .. "hourglass")
      self.icon:SetVertexColor(THEME.muted[1], THEME.muted[2], THEME.muted[3], 0.7)
    end
    self.glow:SetShown(self.hyper)
    self:SetShown(self.hyper or resp ~= nil or (n and n > 0) or false)
  end
  return f
end

---------------------------------------------------------------------------
-- The compact card (default): spot, respawn icon, gold and XP per hour. Hover: the rest.
-- Click: the Bonanza bar on or off. Right-click: start / stop the session. Drag: move.
---------------------------------------------------------------------------

local mini

-- "12" or "12-15"
local function levelRange(lo, hi) return lo == hi and lo or (lo .. "-" .. (hi or lo)) end

-- What the cards show per hour: kills at the level cap, else XP.
local function killsText(r) return r.kph and (L["%s kills"]):format(num(r.kph)) or (MUTED .. "-|r") end
local function xpText(r) return r.xph and (VIOLET .. (L["%s XP"]):format(num(r.xph)) .. "|r") or (MUTED .. "-|r") end

local function spotLine()
  local key, spot = Farm.CurrentSpot()
  local _, map, zone = Farm.whereAmI()
  if (not zone or zone == "") and map and C_Map and C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(map)
    zone = info and info.name or ""
  end
  local title = spot and (spot.sub ~= nil and spot.sub ~= "" and spot.sub or Farm.SpotMobTitle(spot))
  local lo, hi
  if spot then lo, hi = Farm.SpotLevels(spot) end
  local sub = zone or ""
  local lvl = lo and (L["lvl %s"]):format(levelRange(lo, hi)) or ""
  if lo then sub = sub .. (sub ~= "" and ns.SEP or "") .. lvl end
  return title or (zone ~= "" and zone) or "Bonanza", (title and sub) or lvl, spot, key, lvl
end

local COIN_TIERS = {
  { from = 0, to = 5, rgb = { 0.78, 0.47, 0.25 } },   -- copper
  { from = 5, to = 25, rgb = { 0.80, 0.82, 0.86 } },  -- silver
  { from = 25, to = 50, rgb = { 0.93, 0.74, 0.35 } }, -- gold
}

local function refreshRound(r, spot)
  mini.gold:SetText(r.gph and UI:Coins(r.gph, 12) or (MUTED .. "-|r"))
  local top = FarmUI.AtMax()
  mini.xp:SetText(top and killsText(r) or xpText(r))
  -- the gold ring in coin colours: copper under 5 gold an hour, silver from 5 to 25, gold above;
  -- it fills within its step (gold: full at 50 gold an hour)
  local g = (r.gph or 0) / 10000
  local tier = g < 5 and COIN_TIERS[1] or g < 25 and COIN_TIERS[2] or COIN_TIERS[3]
  local own = Farm.Setting("cardGoldColor", nil)
  local rgb = type(own) == "table" and own or tier.rgb
  if mini.outer.rgb ~= rgb then mini.outer:SetColor(rgb) end
  mini.outer:SetValue((g - tier.from) / (tier.to - tier.from))
  local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
  mini.inner:SetValue(xpMax > 0 and xp / xpMax or 0)
  local xpc = Farm.Setting("cardXPColor", nil)
  xpc = type(xpc) == "table" and xpc or XP_RGB
  if mini.inner.rgb ~= xpc then mini.inner:SetColor(xpc) end
  mini.inner:SetEnabled(not top and Farm.Setting("cardXPRing", true) ~= false)
  mini.resp:Set(Farm.Respawn(spot))
  if Farm.Setting("cardRespawn", true) == false then mini.resp:Hide() end
end

local function refreshCard()
  if not mini or not mini:IsShown() then return end
  local s = Farm.session()
  local r = Farm.Rates(s)
  local title, _, spot, _, lvl = spotLine()
  if mini.round then return refreshRound(r, spot) end
  mini.title:SetText(title)
  -- the level next to the spot (the zone is in the tooltip), the row kept centred and inside
  mini.sub:SetText(lvl)
  -- a long spot name widens the card instead of being cut off
  mini.title:SetWidth(0)
  local w = 18 + 6 + (mini.title:GetStringWidth() or 0) + (lvl ~= "" and 5 + (mini.sub:GetStringWidth() or 0) or 0)
  mini:SetWidth(max(220, math.ceil(w) + 2 * 26))
  mini.headRow:SetWidth(w)
  -- after a gather: gathering gold per hour and the gathered nodes instead of XP
  local g = ns.Gather and ns.Gather.CardState()
  local gph = r.gph
  if g then gph = select(2, ns.Gather.SessionRate()) end
  mini.gold.value:SetText(gph and UI:Coins(gph, 12) or (MUTED .. "-|r"))
  if g then
    mini.xp:Look(ns.GatherUI.KIND_ICON[g.kind], THEME.accent, g.nodes == 1 and L["node"] or L["nodes"])
    mini.xp.value:SetText(tostring(g.nodes))
  elseif FarmUI.AtMax() then
    mini.xp:Look(UI:Art("Bonanza") .. "skull", THEME.muted)
    mini.xp.value:SetText(killsText(r))
  else
    mini.xp:Look()
    mini.xp.value:SetText(xpText(r))
  end
  mini.resp:Set(Farm.Respawn(spot))
  if Farm.Setting("cardRespawn", true) == false then mini.resp:Hide() end
  mini.run:SetShown(Farm.Running())
end

-- The gathering session, on the small card while you gather: items and their value.
local function gatherTooltip(self, g)
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(L["Gathering"])
  GameTooltip:AddLine(ns.GatherUI.nodesText(g.nodes) .. ns.SEP .. (L["%d min"]):format(floor(g.t / 60)),
    THEME.muted[1], THEME.muted[2], THEME.muted[3])
  local rows, total = {}, 0
  for id, n in pairs(g.items) do
    local v = (Farm.ItemPrice(id) or 0) * n
    total = total + v
    rows[#rows + 1] = { id = id, n = n, v = v }
  end
  tsort(rows, function(a, b)
    if a.v ~= b.v then return a.v > b.v end
    return a.id < b.id
  end)
  for i = 1, min(#rows, 8) do
    local it = rows[i]
    local name = FarmUI.itemInfo(it.id)
    GameTooltip:AddDoubleLine(("%s \195\151%d"):format(name or L["loading..."], it.n), UI:Coins(it.v, 10), 1, 1, 1, 1, 1, 1)
  end
  if #rows > 8 then GameTooltip:AddLine((L["+%d more"]):format(#rows - 8), 0.6, 0.6, 0.6) end
  GameTooltip:AddDoubleLine(L["Total"], UI:Coins(total, 10), 1, 1, 1, 1, 1, 1)
  GameTooltip:AddLine(L["Gold/h counts gathered items only."], 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

local function cardTooltip(self)
  if mini and not mini.round then
    local g = ns.Gather and ns.Gather.CardState()
    if g then return gatherTooltip(self, g) end
  end
  local s = Farm.session()
  local r = Farm.Rates(s)
  local title, sub = spotLine()
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(title)
  if sub ~= "" then GameTooltip:AddLine(sub, THEME.muted[1], THEME.muted[2], THEME.muted[3]) end
  GameTooltip:AddLine(" ")
  local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
  local toNext = r.xph and r.xph > 0 and xpMax > xp and (xpMax - xp) / r.xph * 3600
  GameTooltip:AddDoubleLine(L["Kills/h"], r.kph and num(r.kph) or "-", 0.7, 0.7, 0.7, 1, 1, 1)
  local top = FarmUI.AtMax()
  if not top then GameTooltip:AddDoubleLine(L["Next level"], toNext and hm(toNext) or "-", 0.7, 0.7, 0.7, 1, 1, 1) end
  GameTooltip:AddDoubleLine(L["Total"], r.gold > 0 and money(r.gold, true) or "-", 0.7, 0.7, 0.7, 1, 1, 1)
  GameTooltip:AddDoubleLine(L["Session"], Farm.Running() and hm(s.active or 0) or L["stopped"], 0.7, 0.7, 0.7, 1, 1, 1)
  GameTooltip:AddLine(" ")
  if mini and mini.round then
    GameTooltip:AddLine(top and L["Outer ring: gold per hour, copper under 5g, silver up to 25g, gold above."]
      or L["Outer ring: gold per hour, copper under 5g, silver up to 25g, gold above. Inner ring: the way to the next level."], 0.6, 0.6, 0.6, true)
  end
  GameTooltip:AddLine(L["Click: the Bonanza bar on or off. Right-click: start or stop. Drag: move. The gear: settings."], 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

-- A value with its symbol, centred in a small pill: the gold coin or a violet star, "/h" after it.
local function valueCard(parent, label, rgb)
  local c = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  c:SetHeight(24)
  c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  LibStub("BencepoUI-1.0"):Paint(c, THEME.panel, 1)
  c:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  local strip = c:CreateTexture(nil, "ARTWORK")
  strip:SetPoint("TOPLEFT", 1, -1)
  strip:SetPoint("BOTTOMLEFT", 1, 1)
  strip:SetWidth(2)
  strip:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
  local holder = CreateFrame("Frame", nil, c)
  holder:SetHeight(16)
  holder:SetPoint("CENTER", 1, 0)
  local ic = holder:CreateTexture(nil, "ARTWORK")
  if label == "gold" then
    ic:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  else
    ic:SetTexture(UI:Art("Bonanza") .. "star")
    ic:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
  end
  ic:SetSize(14, 14)
  ic:SetPoint("LEFT", 0, 0)
  local value = holder:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  value:SetPoint("LEFT", ic, "RIGHT", 5, 0)
  local per = holder:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  per:SetPoint("LEFT", value, "RIGHT", 3, 0)
  per:SetText("/h")
  -- the content stays centred whatever the width of the value
  local function width()
    holder:SetWidth(14 + 5 + (value:GetStringWidth() or 0) + 3 + (per:GetStringWidth() or 0))
  end
  c.value = { SetText = function(_, t)
    value:SetText(t)
    width()
  end }
  -- another symbol, colour and unit (the gathering card); no icon: the card's own again
  local own = label == "gold" and "Interface\\MoneyFrame\\UI-GoldIcon" or (UI:Art("Bonanza") .. "star")
  function c:Look(icon, colour, unit)
    ic:SetTexture(icon or own)
    local v = colour or (label ~= "gold" and rgb) or { 1, 1, 1 }
    ic:SetVertexColor(v[1], v[2], v[3], 1)
    local s = colour or rgb
    strip:SetColorTexture(s[1], s[2], s[3], 1)
    per:SetText(unit or "/h")
    width()
  end
  c:EnableMouse(false)
  return c
end

local function buildSquare()
  mini = CreateFrame("Button", "BonanzaCard", UIParent, "BackdropTemplate")
  mini:SetSize(220, 62)
  mini:SetFrameStrata("MEDIUM")
  mini:SetClampedToScreen(true)
  mini:SetMovable(true)
  mini:RegisterForDrag("LeftButton")
  mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  mini:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  LibStub("BencepoUI-1.0"):Paint(mini, THEME.bg, 0.94)
  mini:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  local top = mini:CreateTexture(nil, "ARTWORK")
  top:SetPoint("TOPLEFT", 1, -1)
  top:SetPoint("TOPRIGHT", -1, -1)
  top:SetHeight(2)
  top:SetColorTexture(1, 1, 1, 1)
  local a = THEME.accent
  if not (CreateColor and pcall(top.SetGradient, top, "HORIZONTAL", CreateColor(a[1], a[2], a[3], 1), CreateColor(a[1], a[2], a[3], 0))) then
    top:SetColorTexture(a[1], a[2], a[3], 0.8)
  end
  -- row 1, centred: logo, spot and level; the respawn symbol in the corner
  local headRow = CreateFrame("Frame", nil, mini)
  headRow:SetHeight(18)
  headRow:SetPoint("TOP", 0, -7)
  local logo = headRow:CreateTexture(nil, "ARTWORK")
  logo:SetTexture("Interface\\AddOns\\Bonanza\\Icons\\logo")
  logo:SetSize(18, 18)
  logo:SetPoint("LEFT")
  mini.title = headRow:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  mini.title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
  mini.title:SetWordWrap(false)
  mini.sub = headRow:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  mini.sub:SetPoint("LEFT", mini.title, "RIGHT", 5, 0)
  mini.sub:SetWordWrap(false)
  mini.headRow = headRow
  mini.resp = respawnIcon(mini, 14)
  mini.resp:SetPoint("TOPRIGHT", -7, -8)
  -- a small green dot while the session runs
  mini.run = mini:CreateTexture(nil, "OVERLAY")
  mini.run:SetTexture(UI:Art("Bonanza") .. "circle")
  mini.run:SetSize(6, 6)
  mini.run:SetVertexColor(a[1], a[2], a[3], 1)
  mini.run:SetPoint("BOTTOMRIGHT", logo, "BOTTOMRIGHT", 2, -2)
  -- row 2: gold and XP per hour, each centred in its half
  mini.gold = valueCard(mini, "gold", GOLD_RGB)
  mini.xp = valueCard(mini, "xp", XP_RGB)
  mini.gold:SetPoint("BOTTOMLEFT", 8, 8)
  mini.gold:SetPoint("RIGHT", mini, "CENTER", -3, 0)
  mini.xp:SetPoint("BOTTOMRIGHT", -8, 8)
  mini.xp:SetPoint("LEFT", mini, "CENTER", 3, 0)
  return mini
end

-- The Bonanza menu (settings window in Bonanza.lua), opened, not toggled.
function FarmUI.OpenMenu()
  if FarmUI.openMenu then pcall(FarmUI.openMenu) end
end

-- Position, clicks, tooltip and the second ticker, the same for both shapes.
local function wireCard(frame)
  local cfg = Farm.db().settings
  -- a small gear while the mouse is over the card: the Bonanza menu
  frame.T, frame.art = THEME, UI:Art("Bonanza")
  local gear = UI:RoundButton(frame, "gear", 22, L["Settings"], L["Opens the Bonanza menu."], function() FarmUI.OpenMenu() end)
  if frame.round then
    gear:SetPoint("CENTER", frame, "CENTER", 47, -47)
  else
    gear:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", 0, 4)
  end
  gear:SetFrameLevel(frame:GetFrameLevel() + 10)
  gear:Hide()
  frame:SetFrameStrata("MEDIUM")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local pos = cfg.cardPos
  if type(pos) == "table" and pos[1] then
    frame:SetPoint(pos[1], UIParent, pos[2] or pos[1], tonumber(pos[3]) or 0, tonumber(pos[4]) or 0)
  else
    frame:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -200)
  end
  frame:SetScript("OnDragStart", function(self) self.dragged = true self:StartMoving() end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    -- with Edit Mode's Snap on it snaps like in Edit Mode (grid, screen, other frames)
    if UI and UI.Snap then UI:Snap(self) end
    local p, _, rp, x, y = self:GetPoint(1)
    cfg.cardPos = { p, rp, x, y }
  end)
  frame:SetScript("OnClick", function(self, button)
    if self.dragged then self.dragged = nil return end
    if button == "RightButton" then
      if Farm.Running() then Farm.StopSession() else Farm.StartSession() end
      refreshCard()
      if GameTooltip:GetOwner() == self then cardTooltip(self) end
      return
    end
    -- left-click: the Bonanza bar on or off (Bonanza.lua)
    if ns.ToggleBar then ns.ToggleBar() end
  end)
  frame:SetScript("OnEnter", cardTooltip)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- shown for Edit Mode only (editPreview): the card stays switched off
  frame:SetScript("OnShow", function(self)
    if not self.editPreview then cfg.cardOn = true end
    refreshCard()
  end)
  frame:SetScript("OnHide", function() GameTooltip:Hide() end)
  local tick, angle = 0, 0
  frame:SetScript("OnUpdate", function(self, dt)
    tick = tick + dt
    if tick >= 1 then tick = 0 refreshCard() end
    gear:SetShown(self:IsMouseOver(4, -4, -4, 4) or gear:IsMouseOver())
    -- the radar beam turns while the session runs
    if self.beam then
      local on = Farm.Running() and Farm.Setting("cardBeam", true) ~= false
      self.beam:SetShown(on)
      if on then
        angle = (angle - dt * 1.6) % (2 * math.pi)
        self.beam:SetRotation(angle)
      end
    end
  end)
  -- the game's Edit Mode: the card of the chosen shape shows there (also when switched off)
  -- and is placed with BencepoUI's mover like the game's own frames
  if UI.EditMode then
    UI:EditMode(frame, { addon = "Bonanza", label = L["Bonanza card"], theme = THEME,
      onEnter = function()
        if frame ~= mini then return false end
        if not frame:IsShown() then
          frame.editPreview = true
          frame:Show()
        end
      end,
      onExit = function()
        if frame.editPreview then
          frame.editPreview = nil
          frame:Hide()
        end
      end,
      onMoved = function(self)
        local p, _, rp, x, y = self:GetPoint(1)
        cfg.cardPos = { p, rp, x, y }
      end })
  end
  frame:Hide()
end

-- A ring that fills clockwise from the top like the XP bar: one pre-drawn arc out of 64 steps
-- (an 8 x 8 atlas of smooth arcs with round ends and a soft glow), tinted.
local function progressRing(parent, atlas, rgb)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetTexture(atlas)
  t:SetSize(132, 132)
  t:SetPoint("CENTER")
  local ring = { step = -1, tex = t }
  function ring:SetColor(c)
    self.rgb = c
    t:SetVertexColor(c[1], c[2], c[3], 1)
  end
  function ring:SetValue(frac)
    local k = floor(max(0, min(1, frac or 0)) * 63 + 0.5)
    if k == self.step then return end
    self.step = k
    local col, row = k % 8, floor(k / 8)
    t:SetTexCoord(col / 8, (col + 1) / 8, row / 8, (row + 1) / 8)
    t:SetShown(k > 0 and not self.off)
  end
  function ring:SetEnabled(on)
    self.off = not on
    t:SetShown(on and self.step > 0)
  end
  ring:SetColor(rgb)
  ring:SetValue(0)
  return ring
end

-- The round card (default), like the Bonanza radar: a dark disc in a gold rim, outer ring gold per
-- hour against your best spot, inner ring the way to the next level, values in the middle.
-- The radar card: round (disc) or square (the same design with rounded corners).
local function buildRound(square)
  local art = UI:Art("Bonanza")
  local sq = square and "sq" or ""
  local c = CreateFrame("Button", square and "BonanzaRadarSquare" or "BonanzaRadar", UIParent)
  c:SetSize(132, 132)
  c.round = true
  -- the face: dark plate, bevelled gold rim, grooves for the two rings, tick marks
  local face = c:CreateTexture(nil, "BACKGROUND")
  face:SetTexture(art .. "radar_face" .. (square and "_sq" or ""))
  face:SetSize(132, 132)
  face:SetPoint("CENTER")
  local glow = c:CreateTexture(nil, "BACKGROUND", nil, -1)
  glow:SetTexture(art .. (square and "glow_sq" or "glow"))
  glow:SetBlendMode("ADD")
  glow:SetSize(square and 240 or 190, square and 240 or 190)
  glow:SetPoint("CENTER")
  glow:SetVertexColor(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.18)
  c.glow = glow
  c.outer = progressRing(c, art .. "arc" .. sq .. "_outer", GOLD_RGB)
  c.inner = progressRing(c, art .. "arc" .. sq .. "_inner", XP_RGB)
  -- the values above the rings
  local mid = CreateFrame("Frame", nil, c)
  mid:SetAllPoints()
  mid:SetFrameLevel(c:GetFrameLevel() + 2)
  c.beam = mid:CreateTexture(nil, "BACKGROUND")
  c.beam:SetTexture(art .. "sweep")
  c.beam:SetSize(128, 128)
  c.beam:SetPoint("CENTER")
  c.beam:SetVertexColor(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.55)
  c.gold = mid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  c.gold:SetPoint("CENTER", 0, 11)
  c.xp = mid:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  c.xp:SetPoint("CENTER", 0, -5)
  local per = mid:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  per:SetPoint("CENTER", 0, -20)
  per:SetText(L["per hour"])
  -- the respawn symbol on a small dark button at the rim
  c.resp = respawnIcon(mid, 13)
  c.resp:SetPoint("CENTER", c, "CENTER", 0, 31)
  c.run = mid:CreateTexture(nil, "OVERLAY") -- the beam shows the running session
  c.run:Hide()
  return c
end

local cards = {}
-- The card of the chosen shape: "round" and "square" are the radar, "simple" the small panel.
-- A change shows the new one where the old was.
local function useShape(shape)
  shape = (shape == "square" or shape == "simple") and shape or "round"
  local was = mini and mini:IsShown()
  if mini then mini:Hide() end
  if not cards[shape] then
    if shape == "simple" then cards[shape] = buildSquare() else cards[shape] = buildRound(shape == "square") end
    wireCard(cards[shape])
  end
  mini = cards[shape]
  if shape ~= "simple" then FarmUI.ApplyCardLook() end
  if was then mini:Show() end
end
FarmUI.useShape = useShape

-- The parts of the radar cards that can be switched off or recoloured (Bonanza options > Small card).
function FarmUI.ApplyCardLook()
  for _, key in ipairs({ "round", "square" }) do
    local c = cards[key]
    if c then
      c.glow:SetShown(Farm.Setting("cardGlow", true) ~= false)
      c.outer:SetEnabled(Farm.Setting("cardGoldRing", true) ~= false)
      c.inner:SetEnabled(Farm.Setting("cardXPRing", true) ~= false)
      c.outer.rgb, c.inner.rgb = nil, nil -- recoloured at the next refresh
    end
  end
  pcall(refreshCard)
end

-- BencepoUI's own colour picker for a ring colour setting (the game's ColorPickerFrame is left
-- alone). Cancel puts the old colour back, also none (coin colours, default XP colour); OK keeps
-- the colour shown, the start colour too. T: theme of the options window; anchor: the button.
function FarmUI.PickColor(key, default, title, T, anchor)
  local cur = Farm.Setting(key, nil)
  local old = type(cur) == "table" and cur or nil
  local start = old or default
  LibStub("BencepoUI-1.0"):PickColor(T, title, { start[1], start[2], start[3] },
    function(r, g, b) Farm.SetSetting(key, { r, g, b }) FarmUI.ApplyCardLook() end,
    function(ok)
      if not ok then
        Farm.SetSetting(key, old)
      elseif type(Farm.Setting(key, nil)) ~= "table" then
        Farm.SetSetting(key, { start[1], start[2], start[3] })
      end
      FarmUI.ApplyCardLook()
    end, false, anchor)
end
FarmUI.XP_RGB, FarmUI.GOLD_RGB = XP_RGB, GOLD_RGB

local function buildCard()
  useShape(Farm.Setting("cardShape", "round"))
end

---------------------------------------------------------------------------
-- Mobs of the session (the loot window's second list)
---------------------------------------------------------------------------

local function mobRows(mobs)
  local data = {}
  for id, mob in pairs(mobs or {}) do
    if type(mob) == "table" then
      data[#data + 1] = { id = id, xp = mob.xp or 0, kills = mob.kills or 0, rightW = 58,
        left = (mob.name or Farm.MobName(id) or (L["mob %s"]):format(id)) .. MUTED .. " x" .. (mob.kills or 0) .. "|r",
        right = (mob.xp or 0) > 0 and (VIOLET .. num(mob.xp) .. "|r") or (MUTED .. "-|r") }
    end
  end
  tsort(data, function(a, b)
    if a.xp ~= b.xp then return a.xp > b.xp end
    if a.kills ~= b.kills then return a.kills > b.kills end
    return a.id < b.id
  end)
  for i, d in ipairs(data) do d.hl = i == 1 and d.xp > 0 end
  return data
end

local function mobTooltip(tip, item)
  tip:AddLine(item.left)
  tip:AddLine((L["%d kills, %s XP"]):format(item.kills, num(item.xp)), 1, 1, 1)
  if item.kills > 0 and item.xp > 0 then tip:AddLine((L["%s XP each"]):format(num(item.xp / item.kills)), 0.8, 0.8, 0.8) end
end

---------------------------------------------------------------------------
-- Windows of their own (2.0): the spots for your level and the loot of the session. The numbers
-- (spot, gold and XP per hour, level, Start / Stop) live in the Bonanza bar (Bonanza.lua) and on
-- the card; the bar's and the card's buttons open these two.
---------------------------------------------------------------------------

local TOP = -44 -- below the compact header
local spotsWin, refreshSpots, refreshLoot

-- name: an icon of BencepoUI's art, or a full texture path
local function artIcon(parent, name, size, rgb, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  t:SetTexture(name:find("\\", 1, true) and name or (UI:Art("Bonanza") .. name))
  if rgb then t:SetVertexColor(rgb[1], rgb[2], rgb[3], 1) end
  t:SetSize(size, size)
  return t
end

-- A resize grip at the bottom right; the size is kept in the settings under key.
local function addGrip(f, minW, minH, maxW, maxH, key, onDone)
  f:SetResizable(true)
  if f.SetResizeBounds then
    f:SetResizeBounds(minW, minH, maxW, maxH)
  elseif f.SetMinResize then
    f:SetMinResize(minW, minH)
    f:SetMaxResize(maxW, maxH)
  end
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetFrameLevel((f:GetFrameLevel() or 1) + 10)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    f:StopMovingOrSizing()
    local w, h = f:GetWidth(), f:GetHeight()
    Farm.db().settings[key] = { floor((tonumber(w) or minW) + 0.5), floor((tonumber(h) or minH) + 0.5) }
    if onDone then onDone() end
  end)
  local size = Farm.db().settings[key]
  if type(size) == "table" and tonumber(size[1]) and tonumber(size[2]) then
    f:SetSize(max(minW, min(maxW, size[1])), max(minH, min(maxH, size[2])))
  end
end

-- A segmented switch: items { value, text or nil, icon }, the chosen one on a lighter pill.
local function segmented(parent, items, get, set, tips)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetHeight(22)
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  UI:Paint(f, THEME.well, 1)
  f:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  f.buttons = {}
  for i, it in ipairs(items) do
    local b = CreateFrame("Button", nil, f)
    b.value = it[1]
    b.pill = b:CreateTexture(nil, "BACKGROUND")
    b.pill:SetAllPoints()
    b.icon = it[3] and artIcon(b, it[3], 13)
    b.text = it[2] and b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if b.text then
      b.text:SetText(it[2])
      b.text:SetPoint("CENTER", b.icon and 8 or 0, 0)
      if b.icon then b.icon:SetPoint("RIGHT", b.text, "LEFT", -4, 0) end
    elseif b.icon then
      b.icon:SetPoint("CENTER")
    end
    b:SetScript("OnClick", function() set(b.value) f:Refresh() end)
    if tips and tips[i] then
      b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine(tips[i])
        GameTooltip:Show()
      end)
      b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    f.buttons[i] = b
  end
  -- buttons marked off (hidden) take no room
  local function layout()
    local on = {}
    for _, b in ipairs(f.buttons) do
      if not b.off then on[#on + 1] = b end
    end
    local bw = ((f:GetWidth() or 100) - 2) / max(1, #on)
    for i, b in ipairs(on) do
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", 1 + (i - 1) * bw, -1)
      b:SetSize(bw, 20)
    end
  end
  f:SetScript("OnSizeChanged", layout)
  f.Layout = layout
  function f:Refresh()
    local v, c, m = get(), THEME.accent, THEME.muted
    for _, b in ipairs(self.buttons) do
      local on = b.value == v
      b.pill:SetColorTexture(THEME.panel[1], THEME.panel[2], THEME.panel[3], on and 1 or 0)
      local col = on and c or m
      if b.icon then b.icon:SetVertexColor(col[1], col[2], col[3], 1) end
      if b.text then
        local tc = on and THEME.text or m
        b.text:SetTextColor(tc[1], tc[2], tc[3])
      end
    end
  end
  -- the pill follows a new background colour at once (BencepoUI 24)
  if UI.OnLook then UI:OnLook(f, function() f:Refresh() end) end
  return f
end

local function newWindow(name, title, posKey, w, h)
  local cfg = Farm.db().settings
  local f = UI:CreateWindow({ name = name, title = title, addon = "Bonanza", compact = 38, width = w, height = h,
    theme = THEME, accent = THEME.accent, db = cfg, posKey = posKey })
  local gear = UI:RoundButton(f, "gear", 22, L["Settings"], L["Opens the Bonanza menu."], function() FarmUI.OpenMenu() end)
  gear:SetPoint("RIGHT", f.headClose, "LEFT", -8, 0)
  if not cfg[posKey] then
    f:ClearAllPoints()
    f:SetPoint("CENTER", UIParent, "CENTER", name == "BonanzaSpotsWindow" and 220 or -160, 40)
  end
  return f
end

-- A small text-size slider for a window's bottom right ("Aa" and a short bar), the same setting
-- as Settings > Farming > Text in Spots and Loot.
local function sizeSlider(f)
  local label = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  label:SetText("Aa")
  local sl = CreateFrame("Slider", nil, f, "BackdropTemplate")
  sl:SetOrientation("HORIZONTAL")
  sl:SetSize(56, 6)
  sl:SetPoint("BOTTOMRIGHT", -24, 15)
  sl:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  local function well() sl:SetBackdropColor(THEME.well[1], THEME.well[2], THEME.well[3], 1) end
  if UI.OnLook then UI:OnLook(sl, well) else well() end -- follows a new background colour at once
  sl:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  sl:SetThumbTexture("Interface\\Buttons\\WHITE8x8")
  local thumb = sl:GetThumbTexture()
  thumb:SetSize(6, 12)
  thumb:SetVertexColor(THEME.accent[1], THEME.accent[2], THEME.accent[3], 1)
  sl:SetMinMaxValues(10, 20)
  sl:SetValueStep(1)
  sl:SetObeyStepOnDrag(true)
  sl:SetHitRectInsets(-4, -4, -8, -8)
  sl:SetValue(textSize())
  label:SetPoint("RIGHT", sl, "LEFT", -6, 0)
  sl:SetScript("OnValueChanged", function(_, v)
    v = floor(v + 0.5)
    if v == textSize() then return end
    Farm.SetSetting("windowText", v) -- Farm.onChange refreshes the windows
  end)
  sl:EnableMouseWheel(true)
  sl:SetScript("OnMouseWheel", function(self, delta) self:SetValue(min(20, max(10, textSize() + delta))) end)
  sl:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine((L["Text size: %d pt"]):format(textSize()))
    GameTooltip:AddLine(L["For the Spots and Loot windows. Drag or use the mouse wheel."], 1, 1, 1, true)
    GameTooltip:Show()
  end)
  sl:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f:HookScript("OnShow", function() sl:SetValue(textSize()) end)
  f.sizeSlider = sl
  return sl
end

---------------------------------------------------------------- the spots window
-- A table: spot (name, zone and levels), respawn, gold and XP per hour. Your spot is lit, a
-- hyperspawn has the green flame. Click: map pin.

local function spotRowH() return textSize() * 2 + 6 end

-- Spot sharing, asked once: a strip at the top of the window until Yes or No is clicked. The
-- answer is the same option as Settings > Farming > Share spots and /bz share (Share.Set marks it
-- answered), so the strip also goes once sharing was switched there.
local STRIP_H = 42
local function shareStrip(win)
  local strip = CreateFrame("Frame", nil, win, "BackdropTemplate")
  strip:SetPoint("TOPLEFT", 10, TOP - 4)
  strip:SetPoint("TOPRIGHT", -10, TOP - 4)
  strip:SetHeight(STRIP_H - 6)
  strip:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  UI:Paint(strip, THEME.panel, 1)
  strip:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  local mark = strip:CreateTexture(nil, "ARTWORK")
  mark:SetPoint("TOPLEFT", 1, -1)
  mark:SetPoint("BOTTOMLEFT", 1, 1)
  mark:SetWidth(2)
  mark:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 1)
  local tip = L["Sends what Bonanza measured at your spots (respawn, gold and XP per hour, levels, position) and where you gathered herbs, ore and skins, and receives the same from other Bonanza players. Nothing about your gold, items or character. Change it any time: Settings > Farming, or /bz share."]
  local no = win:Button(L["No"], 44, function() Share.Set(false) end, tip)
  no:SetParent(strip)
  no:SetPoint("RIGHT", -6, 0)
  local yes = win:Button(L["Yes"], 44, function() Share.Set(true) end, tip)
  yes:SetParent(strip)
  yes:SetPoint("RIGHT", no, "LEFT", -6, 0)
  local q = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  q:SetPoint("LEFT", 10, 0)
  q:SetPoint("RIGHT", yes, "LEFT", -8, 0)
  q:SetJustifyH("LEFT")
  q:SetText(L["Share spots and gathering nodes with other players?"])
  strip:Hide()
  return strip
end

-- The chosen order; at the level cap XP falls back to the default (the choice stays saved).
function FarmUI.SpotSort(cfg)
  local v = cfg.spotSort or "foryou"
  return v == "xp" and FarmUI.AtMax() and "foryou" or v
end
function FarmUI.TopSort(cfg) return cfg.topSort == "xph" and not FarmUI.AtMax() and "xph" or "gph" end

local function buildSpots()
  local cfg = Farm.db().settings
  spotsWin = newWindow("BonanzaSpotsWindow", L["Spots"], "spotsPos", 360, 380)
  local which = segmented(spotsWin, { { false, L["Your level"] }, { true, L["All"] } },
    function() return cfg.spotsAll == true end, function(v) cfg.spotsAll = v or nil refreshSpots() end,
    { L["Spots for your level (3 levels around it)"], L["All spots Bonanza knows"] })
  which:SetWidth(GetLocale() == "deDE" and 150 or 130) -- "Deine Stufe" needs more room
  -- Spots | Top in the header row, left of the title (#70)
  local view = segmented(spotsWin, { { "spots", nil, "compass" }, { "top", nil, "chart" },
    { "gather", nil, "Interface\\AddOns\\Bonanza\\Icons\\herb" }, { "dungeons", nil, "skull" } },
    function() return cfg.spotsView or "spots" end, function(v) cfg.spotsView = v ~= "spots" and v or nil refreshSpots() end,
    { L["Spots for you"], L["Leaderboard: gold and XP per hour players measured this week"],
      L["Gathering: herbs, ore and skinning"], L["Dungeons: your time, gold and XP per hour"] })
  view:SetWidth(104)
  view:SetPoint("LEFT", spotsWin, "TOPLEFT", 10, -19)
  local sort = segmented(spotsWin, { { "foryou", nil, "target" }, { "respawn", nil, "clock" }, { "gold", nil, "coin" },
    { "xp", nil, "star" } },
    function() return FarmUI.SpotSort(cfg) end, function(v) cfg.spotSort = v refreshSpots() end,
    { L["For you: your level, class, data, respawn and travel"], L["Sort by respawn"], L["Sort by gold per hour"],
      L["Sort by XP per hour"] })
  sort:SetWidth(132)
  local topSort = segmented(spotsWin, { { "gph", nil, "coin" }, { "xph", nil, "star" } },
    function() return FarmUI.TopSort(cfg) end, function(v) cfg.topSort = v ~= "gph" and v or nil refreshSpots() end,
    { L["Rank by gold per hour"], L["Rank by XP per hour"] })
  topSort:SetWidth(68)
  local function isTop() return cfg.spotsView == "top" end
  local sep = separator(spotsWin, TOP - 36)
  -- column heads
  local COLS = { { L["RESP."], 46, "RIGHT" }, { L["GOLD/H"], 62, "CENTER" }, { L["XP/H"], 46, "CENTER" } }
  local heads = {}
  for i, c in ipairs(COLS) do
    local fs = spotsWin:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fs:SetJustifyH(c[3])
    fs:SetWidth(c[2])
    fs:SetText(c[1])
    heads[i] = fs
  end
  local spotHead = text(spotsWin, "GameFontDisableSmall", 14, TOP - 44, 120)
  spotHead:SetText(L["SPOT"])
  -- column widths grow with the text size
  local function colW(i) return floor(COLS[i][2] * textSize() / 12 + 0.5) end
  local function placeCols(parent, list, y, anchor)
    local x = -12
    list[3]:SetShown(not FarmUI.AtMax())
    for i = FarmUI.AtMax() and 2 or #COLS, 1, -1 do
      list[i]:SetWidth(colW(i))
      list[i]:ClearAllPoints()
      if anchor then
        -- on the first line, so the line under the name has the whole row
        list[i]:SetPoint("TOPRIGHT", anchor, "TOPRIGHT", x, -4)
      else
        list[i]:SetPoint("TOPRIGHT", parent, "TOPRIGHT", x, y)
      end
      x = x - colW(i) - 6
    end
  end
  local body = CreateFrame("Frame", nil, spotsWin)
  local strip = shareStrip(spotsWin)
  -- everything below the header moves down while the sharing strip shows
  local function place()
    strip:SetShown(Farm.Setting("asked", false) ~= true)
    local y = TOP - (strip:IsShown() and STRIP_H or 0)
    which:ClearAllPoints()
    which:SetPoint("TOPLEFT", 12, y - 6)
    sort:ClearAllPoints()
    sort:SetPoint("TOPRIGHT", -12, y - 6)
    topSort:ClearAllPoints()
    topSort:SetPoint("TOPRIGHT", -12, y - 6)
    sort:SetShown(not isTop())
    -- at the level cap: no sorting by XP, and with gold alone there is nothing to choose
    local top = FarmUI.AtMax()
    sort.buttons[4].off = top
    sort.buttons[4]:SetShown(not top)
    sort:SetWidth(top and 99 or 132)
    sort.Layout()
    topSort:SetShown(isTop() and not top)
    sep:ClearAllPoints()
    sep:SetPoint("TOPLEFT", 0, y - 36)
    sep:SetPoint("TOPRIGHT", 0, y - 36)
    spotHead:ClearAllPoints()
    spotHead:SetPoint("TOPLEFT", 14, y - 44)
    placeCols(spotsWin, heads, y - 44)
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", 0, y - 60)
    body:SetPoint("BOTTOMRIGHT", 0, 30)
  end
  place()
  body.rows, body.offset, body.data = {}, 0, {}
  local hint = text(spotsWin, "GameFontDisableSmall", 14, 0, -24)
  hint:ClearAllPoints()
  hint:SetPoint("BOTTOMLEFT", 14, 12)
  hint:SetPoint("BOTTOMRIGHT", -110, 12)
  hint:SetText(L["Click: map pin. Right-click: hide."])
  local empty = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  empty:SetPoint("TOPLEFT", 16, -20)
  empty:SetPoint("TOPRIGHT", -16, -20)

  local function spotTip(tip, s)
    tip:AddLine(s.name)
    if s.mob then tip:AddLine(s.mob, 1, 1, 1, true) end
    if s.lo then tip:AddLine((L["Level %s"]):format(levelRange(s.lo, s.hi)), 0.8, 0.8, 0.8) end
    if s.resp then tip:AddLine((L["Respawn %ds (%d samples)"]):format(floor(s.resp + 0.5), s.n or 0), 0.8, 0.8, 0.8) end
    if s.gph then tip:AddLine((L["Gold per hour %s"]):format(money(s.gph)), 0.8, 0.8, 0.8) end
    if s.xph and not FarmUI.AtMax() then tip:AddLine((L["XP per hour %s"]):format(num(s.xph)), 0.8, 0.8, 0.8) end
    if s.hours then tip:AddLine((L["You farmed here %s"]):format(hm(s.hours * 3600)), 0.8, 0.8, 0.8) end
    if s.players then tip:AddLine((s.players == 1 and L["Measured by %d player"] or L["Measured by %d players"]):format(s.players), 0.66, 0.55, 1) end
    if s.status then tip:AddLine(STATUS_TEXT[s.status] or s.status, 0.8, 0.8, 0.8) end
    if s.note then tip:AddLine(s.note, 1, 0.82, 0, true) end
    FarmUI.WhyLines(tip, s)
    -- this week's top 3 at the spot
    if s.key and Share and Share.Enabled() then
      local board = Share.Board(FarmUI.TopSort(cfg), nil, nil, 3, s.key)
      if board[1] then
        tip:AddLine(" ")
        tip:AddLine(L["Top this week"], THEME.accent[1], THEME.accent[2], THEME.accent[3])
        for _, b in ipairs(board) do
          local gold = b.gph and money(b.gph, true) or "-"
          tip:AddDoubleLine(("%d. %s"):format(b.rank, b.label), FarmUI.AtMax() and (gold .. "/h")
            or (L["%s/h  %s XP/h"]):format(gold, b.xph and num(b.xph) or "-"), b.you and 0.37 or 1, b.you and 0.83 or 1, b.you and 0.6 or 1, 1, 1, 1)
        end
      end
    end
    if s.x then tip:AddLine(L["Click: map pin"], 0.6, 0.8, 1) end
    tip:AddLine(L["Right-click: hide this spot"], 0.6, 0.8, 1)
  end

  local CLASS_NAME = { W = L["Warrior"], P = L["Paladin"], H = L["Hunter"], R = L["Rogue"], I = L["Priest"], S = L["Shaman"], M = L["Mage"],
    L = L["Warlock"], D = L["Druid"] }
  local function topTip(tip, b)
    tip:AddLine(("%d. %s"):format(b.rank, b.label))
    tip:AddLine(b.name or "", 1, 1, 1, true)
    if b.gph then tip:AddLine((L["Gold per hour %s"]):format(money(b.gph)), 0.8, 0.8, 0.8) end
    if b.xph and not FarmUI.AtMax() then tip:AddLine((L["XP per hour %s"]):format(num(b.xph)), 0.8, 0.8, 0.8) end
    tip:AddLine((L["Farmed %s"]):format(hm((b.mins or 0) * 60)), 0.8, 0.8, 0.8)
    if (b.n or 0) > 0 then tip:AddLine((L["%d respawn samples"]):format(b.n), 0.8, 0.8, 0.8) end
    if b.class and CLASS_NAME[b.class] then tip:AddLine((L["Class: %s"]):format(CLASS_NAME[b.class]), 0.8, 0.8, 0.8) end
    tip:AddLine(L["Measured by players, unverified."], 0.66, 0.55, 1, true)
    if b.x and b.x > 0 then tip:AddLine(L["Click: map pin"], 0.6, 0.8, 1) end
  end

  local function row(i)
    local r = body.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, body)
    r:SetHeight(spotRowH())
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.10)
    r.line = r:CreateTexture(nil, "BORDER")
    r.line:SetPoint("TOPLEFT", 10, 0)
    r.line:SetPoint("TOPRIGHT", -10, 0)
    r.line:SetHeight(1)
    r.line:SetColorTexture(THEME.line[1], THEME.line[2], THEME.line[3], 0.6)
    r.mark = r:CreateTexture(nil, "ARTWORK")
    r.mark:SetPoint("TOPLEFT", 0, 0)
    r.mark:SetPoint("BOTTOMLEFT", 0, 0)
    r.mark:SetWidth(2)
    r.icon = artIcon(r, "flame", 11)
    r.icon:SetPoint("TOPLEFT", 14, -5)
    r.dot = r:CreateTexture(nil, "ARTWORK")
    r.dot:SetSize(5, 5)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.sub = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.sub:SetWordWrap(false)
    r.sub:SetJustifyH("LEFT")
    r.cols = {}
    for c = 1, #COLS do
      local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetJustifyH(COLS[c][3])
      fs:SetWidth(COLS[c][2])
      r.cols[c] = fs
    end
    placeCols(r, r.cols, 0, r)
    r.name:SetPoint("RIGHT", r.cols[1], "LEFT", -6, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button)
      if not self.spot then return end
      if self.top then
        if button ~= "RightButton" then setWaypoint(self.spot) end
        return
      end
      if button == "RightButton" then
        -- right-click: hide this spot (Settings > Farming > Show hidden spots brings it back)
        cfg.hiddenSpots = cfg.hiddenSpots or {}
        cfg.hiddenSpots[self.spot.key] = true
        refreshSpots()
        return
      end
      setWaypoint(self.spot)
    end)
    r:SetScript("OnEnter", function(self)
      if not self.spot then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if self.top then topTip(GameTooltip, self.spot) else spotTip(GameTooltip, self.spot) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    body.rows[i] = r
    return r
  end
  local function visible() return max(1, floor((body:GetHeight() or 200) / spotRowH())) end
  -- never cut: back to the row's text size, then smaller while the line is wider than its room
  local function fit(fs, size)
    sizeFont(fs, size)
    local room = fs:GetWidth() or 0
    if room <= 0 then return end
    while size > 7 and ((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0) > room do
      size = size - 1
      sizeFont(fs, size)
    end
  end
  function body:Draw()
    local n = visible()
    local here = select(1, Farm.CurrentSpot())
    local size, rh, top = textSize(), spotRowH(), FarmUI.AtMax()
    for i = 1, n do
      local r = row(i)
      -- place and fonts follow the windows' text size
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", 0, -(i - 1) * rh)
      r:SetPoint("TOPRIGHT", 0, -(i - 1) * rh)
      r:SetHeight(rh)
      if r.size ~= size or r.atMax ~= top then
        r.size, r.atMax = size, top
        for _, fs in ipairs(r.cols) do sizeFont(fs, size - 1) end
        placeCols(r, r.cols, 0, r)
        r.icon:SetSize(size - 2, size - 2)
        r.sub:ClearAllPoints()
        r.sub:SetPoint("TOPLEFT", 14, -(size + 6))
        r.sub:SetPoint("TOPRIGHT", -12, -(size + 6))
      end
      local s = self.data[i + self.offset]
      r.spot, r.top = s, isTop()
      if s and r.top then
        -- leaderboard row: rank and player, the spot below; gold and XP per hour
        r.icon:Hide()
        r.dot:Hide()
        r.name:ClearAllPoints()
        r.name:SetPoint("TOPLEFT", 14, -4)
        r.name:SetPoint("RIGHT", r.cols[1], "LEFT", -6, 0)
        r.name:SetText(("%s%d.|r  %s"):format(MUTED, s.rank, s.you and (GREEN .. L["You"] .. "|r") or s.label))
        r.sub:SetText(s.name or "")
        r.cols[1]:SetText("")
        r.cols[2]:SetText(s.gph and UI:Coins(s.gph, 10) or (MUTED .. "-|r"))
        r.cols[3]:SetText(s.xph and (VIOLET .. num(s.xph) .. "|r") or (MUTED .. "-|r"))
        r.line:SetShown(i > 1)
        r.bg:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], s.you and 0.10 or 0)
        r.mark:SetColorTexture(0.373, 0.827, 0.604, s.you and 1 or 0)
        r:Show()
      elseif s then
        local hyper = Farm.IsHyper(s.resp, s.n)
        local mine = s.key and here and s.key == here
        r.icon:SetShown(hyper)
        r.icon:SetVertexColor(0.373, 0.827, 0.604, 1)
        r.name:ClearAllPoints()
        r.name:SetPoint("TOPLEFT", hyper and (size + 18) or 14, -4)
        r.name:SetPoint("RIGHT", r.cols[1], "LEFT", -6, 0)
        r.name:SetText((s.name or ""):gsub(" %(.*%)$", ""))
        local lv = s.lo and (L["lvl %s"]):format(levelRange(s.lo, s.hi)) or ""
        local zone = (s.name or ""):match("%(([^()]*)%)$") or ""
        if s.fy then
          r.sub:SetText(s.fy.reason) -- "For you": the reason instead of zone and levels
        else
          r.sub:SetText((zone ~= "" and (zone .. (lv ~= "" and ns.SEP or "")) or "") .. lv)
        end
        local dot = s.source == "own" and { 0.498, 0.749, 0.247 } or (s.source == "shared" and { 0.663, 0.545, 1 } or nil)
        r.dot:SetShown(dot ~= nil)
        if dot then
          r.dot:SetColorTexture(dot[1], dot[2], dot[3], 1)
          r.dot:ClearAllPoints()
          r.dot:SetPoint("LEFT", r.name, "LEFT", min(r.name:GetStringWidth() or 0, (r.name:GetWidth() or 100) - 6) + 5, 0)
        end
        local resp
        if s.resp then
          resp = (hyper and GREEN or "") .. secs(s.resp) .. "|r"
        else
          resp = ({ confirmed = GREEN .. L["fast"] .. "|r", reported = GREEN .. L["fast?"] .. "|r", quest = VIOLET .. L["quest"] .. "|r",
            slowed = "|cffff8040" .. L["slowed"] .. "|r" })[s.status or ""] or (MUTED .. "-|r")
        end
        r.cols[1]:SetText(resp)
        r.cols[2]:SetText(s.gph and UI:Coins(s.gph, 10) or (MUTED .. "-|r"))
        r.cols[3]:SetText(s.xph and (VIOLET .. num(s.xph) .. "|r") or (MUTED .. "-|r"))
        r.line:SetShown(i > 1)
        r.bg:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], mine and 0.10 or 0)
        -- "For you": the top three get the green mark, else hyperspawns
        local marked = s.fy and (i + self.offset) <= 3 or (not s.fy and hyper)
        r.mark:SetColorTexture(0.373, 0.827, 0.604, marked and 1 or 0)
        r:Show()
      else
        r:Hide()
      end
      if s then
        fit(r.name, size)
        fit(r.sub, size - 2)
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

  local gather = ns.GatherUI and ns.GatherUI.Attach(spotsWin, { refresh = function() refreshSpots() end })
  FarmUI.gatherView = gather
  local dungeons = ns.Dungeons and ns.Dungeons.Attach(spotsWin, { refresh = function() refreshSpots() end })
  FarmUI.dungeonView = dungeons

  refreshSpots = function()
    if not spotsWin:IsShown() then return end
    which:Refresh()
    sort:Refresh()
    topSort:Refresh()
    view:Refresh()
    place()
    local isGather = gather ~= nil and cfg.spotsView == "gather"
    local isDungeons = dungeons ~= nil and cfg.spotsView == "dungeons"
    local own = isGather or isDungeons -- these views bring their own head, list and hint
    for _, f in ipairs({ which, sep, spotHead, body, hint, heads[1], heads[2] }) do f:SetShown(not own) end
    heads[3]:SetShown(not own and not FarmUI.AtMax())
    if dungeons and not isDungeons then dungeons:Hide() end
    if isDungeons then
      sort:Hide()
      topSort:Hide()
      if gather then gather:Hide() end
      view:Show()
      dungeons:Show(TOP - (strip:IsShown() and STRIP_H or 0))
      return
    end
    if isGather then
      sort:Hide()
      topSort:Hide()
      gather:Show(TOP - (strip:IsShown() and STRIP_H or 0))
      view:SetShown(not gather:InRoute()) -- the route has its back button there
      return
    end
    view:Show()
    if gather then gather:Hide() end
    local level = UnitLevel("player") or 1
    which.buttons[1].text:SetText((L["Level %d"]):format(level))
    if isTop() then
      heads[1]:SetText("")
      spotHead:SetText((L["PLAYER · SPOT"]:gsub(" · ", ns.SEP)))
      hint:SetText(L["Click: map pin. Measured by players."])
      body.data = FarmUI.TopRows(FarmUI.TopSort(cfg), level, cfg.spotsAll == true)
      local msg = ""
      if #body.data == 0 then
        msg = Share.Enabled() and L["No results this week yet."] or L["Turn on Share spots to see other players' results."]
      end
      empty:SetText(msg)
    else
      heads[1]:SetText(L["RESP."])
      spotHead:SetText(L["SPOT"])
      hint:SetText(L["Click: map pin. Right-click: hide."])
      body.data = FarmUI.SpotsFor(level, 3, FarmUI.SpotSort(cfg), cfg.spotsAll == true)
      empty:SetText(#body.data == 0 and L["No spots for your level yet. Farm somewhere: Bonanza measures the respawn."] or "")
    end
    body.offset = max(0, min(body.offset, max(0, #body.data - visible())))
    body:Draw()
  end
  addGrip(spotsWin, 340, 240, 560, 800, "spotsSize", function() body:Draw() end)
  sizeSlider(spotsWin)
  -- new numbers while it is open; not under the mouse, so a row does not move away from a click
  every(spotsWin, 5, refreshSpots, spotsWin.IsMouseOver)
  spotsWin:HookScript("OnShow", function() cfg.spotsOpen = true refreshSpots() end)
  spotsWin:HookScript("OnHide", function() cfg.spotsOpen = nil end)
  spotsWin:Hide()
end

---------------------------------------------------------------- the loot window
-- The loot of the session as a list by value (name in its quality colour, count, value and a thin
-- bar for its share), or the mobs by XP. Total at the top, coins and items at the bottom.

local function buildLoot()
  local cfg = Farm.db().settings
  lootWin = newWindow("BonanzaLootWindow", L["Loot"], "lootPos", 320, 340)
  local kind = segmented(lootWin, { { "loot", L["Items"], "bag" }, { "mobs", L["Mobs"], "skull" } },
    function() return cfg.list == "mobs" and "mobs" or "loot" end, function(v) cfg.list = v refreshLoot() end)
  kind:SetPoint("TOPLEFT", 12, TOP - 6)
  kind:SetWidth(150)
  local total = lootWin:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  total:SetPoint("TOPRIGHT", -14, TOP - 10)
  total:SetJustifyH("RIGHT")
  separator(lootWin, TOP - 36)
  local list = makeList(lootWin, TOP - 42, function(item)
    if item.id and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
      local _, link = C_Item.GetItemInfo(item.id)
      if link then ChatEdit_InsertLink(link) end
    end
  end, lootTooltip, true)
  list:SetPoint("BOTTOMRIGHT", 0, 30)
  local foot = text(lootWin, "GameFontDisableSmall", 14, 0, -24)
  foot:ClearAllPoints()
  foot:SetPoint("BOTTOMLEFT", 14, 12)
  foot:SetPoint("BOTTOMRIGHT", -110, 12)

  refreshLoot = function()
    if not lootWin:IsShown() then return end
    kind:Refresh()
    local s = Farm.session()
    local r = Farm.Rates(s)
    local on = s.running == true
    if cfg.list == "mobs" then
      list.tooltipFn = mobTooltip
      local rows, sum = mobRows(s.mobs), 0
      for _, d in ipairs(rows) do sum = sum + d.xp end
      for _, d in ipairs(rows) do
        d.rightW = 96
        if d.xp > 0 and sum > 0 then d.right = d.right .. MUTED .. ("  %d%%|r"):format(floor(d.xp / sum * 100 + 0.5)) end
      end
      list:Set(rows, on and L["Kill something: the mobs and their XP show up here."]
        or L["Press Start (bar or card) to count gold, XP, loot and kills."])
      total:SetText(VIOLET .. (L["%s XP"]):format(num(s.xp)) .. "|r")
      foot:SetText((L["%d kills"]):format(s.kills or 0))
    else
      list.tooltipFn = lootTooltip
      local rows = lootRows(s.items)
      list:Set(rows, on and L["Loot something: coins and items show up here."]
        or L["Press Start (bar or card) to count gold, XP, loot and kills."])
      total:SetText(r.gold > 0 and UI:Coins(r.gold, 12) or (MUTED .. "-|r"))
      foot:SetText(r.gold > 0 and (L["coins %s    items %s"]):format(money(r.copper, true), money(r.items, true)) or "")
    end
  end
  addGrip(lootWin, 260, 200, 520, 800, "lootSize", function() list:Draw() end)
  sizeSlider(lootWin)
  -- loot, coins and XP come in while it is open; not under the mouse, so a row does not move away
  -- from a click or its tooltip
  every(lootWin, 1, refreshLoot, lootWin.IsMouseOver)
  lootWin:HookScript("OnShow", function() cfg.lootOpen = true refreshLoot() end)
  lootWin:HookScript("OnHide", function() cfg.lootOpen = nil end)
  lootWin:Hide()
end

---------------------------------------------------------------- set-up and toggles

-- The look and the card, once.
local function ready()
  if UI then return true end
  UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not (UI and UI.Art) then
    UI = nil
    return false
  end
  UI:ApplyStyle(THEME, BonanzaSettings and BonanzaSettings.style, UI:Look(BonanzaSettings))
  buildCard()
  return true
end

function FarmUI.ToggleLoot()
  if not ready() then return end
  if not lootWin then buildLoot() end
  lootWin:SetShown(not lootWin:IsShown())
end

function FarmUI.ToggleSpots()
  if not ready() then return end
  if not spotsWin then buildSpots() end
  spotsWin:SetShown(not spotsWin:IsShown())
end

-- The Spots window with its dungeon view; closes it when that view shows already.
function FarmUI.ToggleDungeons()
  if not ready() then return end
  local cfg = Farm.db().settings
  if spotsWin and spotsWin:IsShown() and cfg.spotsView == "dungeons" then
    spotsWin:Hide()
    return
  end
  cfg.spotsView = "dungeons"
  if spotsWin and spotsWin:IsShown() then refreshSpots() else FarmUI.ToggleSpots() end
end

-- No tab: the card on or off. "spots" / "loot": that window.
function FarmUI.Toggle(tab)
  if not ready() then
    print(L["|cffff5555Bonanza:|r the farm card did not load."])
    return
  end
  if tab == "spots" then return FarmUI.ToggleSpots() end
  if tab == "loot" then return FarmUI.ToggleLoot() end
  local cfg = Farm.db().settings
  if mini.editPreview then -- shown for Edit Mode: switching it on keeps it after Edit Mode
    mini.editPreview = nil
    cfg.cardOn = true
  elseif mini:IsShown() then
    mini:Hide()
    cfg.cardOn = nil
  else
    mini:Show()
  end
end

function FarmUI.CardShown() return mini ~= nil and mini:IsShown() end

-- Items the game loads later (names "loading..."): the loot window redraws once they arrive.
local itemPending = false
local itemEvents = CreateFrame("Frame")
itemEvents:RegisterEvent("GET_ITEM_INFO_RECEIVED")
function FarmUI.OnItemData(_, _, id)
  id = tonumber(id)
  if not (id and itemAsked[id]) then return end
  itemAsked[id] = nil
  if itemPending or not (lootWin and lootWin:IsShown()) then return end
  itemPending = true
  C_Timer.After(0.3, function()
    itemPending = false
    if refreshLoot then pcall(refreshLoot) end
  end)
end
itemEvents:SetScript("OnEvent", FarmUI.OnItemData)
FarmUI.itemInfo = itemInfo -- for the tests

FarmUI.TextSize = textSize

-- what the gathering view (GatherUI.lua, loaded after this file) builds with
FarmUI.kit = { THEME = THEME, UI = function() return UI end, segmented = segmented, artIcon = artIcon,
  textSize = textSize, sizeFont = sizeFont, setWaypoint = setWaypoint, MUTED = MUTED }

function FarmUI.Refresh()
  if mini and mini:IsShown() then pcall(refreshCard) end
  for _, w in ipairs({ spotsWin, lootWin }) do
    if w and w.sizeSlider and w.sizeSlider:GetValue() ~= textSize() then w.sizeSlider:SetValue(textSize()) end
  end
  if refreshSpots then pcall(refreshSpots) end
  if refreshLoot then pcall(refreshLoot) end
end

Farm.onChange = FarmUI.Refresh

-- Open at login unless it was closed.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
  local cfg = Farm.db().settings
  local function open()
    if not ready() then return end
    -- the card only when switched on (since 2.0 the Bonanza bar is the default)
    if cfg.cardOn then mini:Show() end
    if cfg.spotsOpen then FarmUI.ToggleSpots() end
    if cfg.lootOpen then FarmUI.ToggleLoot() end
  end
  if C_Timer and C_Timer.After then
    C_Timer.After(1, function() pcall(open) end)
  else
    pcall(open)
  end
end)

-- A chat line the first time a spot proves to be a hyperspawn in this session.
local announced = {}
Farm.onRespawn = function(key)
  FarmUI.Refresh()
  if not Farm.Setting("announce", true) or announced[key] then return end
  local spot = Farm.db().spots[key]
  local resp, n = Farm.Respawn(spot)
  if Farm.IsHyper(resp, n) then
    announced[key] = true
    print((L["|cff7fbf3fBonanza:|r |cff5fd39ahyperspawn|r at %s: mobs come back after %ds (median of %d)."]):format(
      Farm.SpotName(spot, key), floor(resp + 0.5), n))
  end
end
