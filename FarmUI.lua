-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The farm window: a small card (236 px wide), open by default, dragged anywhere.
-- Header: the spot you are at, its zone and mob levels, the measured respawn (HYPER badge).
-- Tabs:
-- * Session: gold per hour large, XP per hour, kills per hour and farming time, top loot.
-- * Spots: farm spots for your level (own, other Bonanza players', the starting list),
--   hyperspawns first. A click sets a map pin, the tooltip has gold and XP per hour.
-- * Loot: everything looted this session by value, pause and new session.
-- * Options: sharing, chat line, hyperspawn limit, item values.
-- Toggle: /bz, right-click on the minimap button. Closed stays closed until opened again.

local _, ns = ...
local Farm, Share = ns.Farm, ns.Share
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort

local FarmUI = {}
ns.FarmUI = FarmUI

-- Bonanza logo colours
local THEME = {
  bg = { 0.071, 0.063, 0.051, 0.94 },
  panel = { 0.110, 0.098, 0.078, 1 },
  line = { 0.227, 0.196, 0.141, 1 },
  well = { 0.051, 0.043, 0.035, 1 },
  text = { 0.910, 0.882, 0.827, 1 },
  muted = { 0.604, 0.580, 0.525, 1 },
  accent = { 0.929, 0.737, 0.349, 1 },
}
local GOLD, GREEN, VIOLET, MUTED = "|cffedbc59", "|cff5fd39a", "|cffa98bff", "|cff9a9486"
local W = 236
local HEAD_H, BODY_H, TABS_H = 42, 150, 26
local ROW_H = 17
local win, tabs, pages, current

---------------------------------------------------------------------------
-- formatting
---------------------------------------------------------------------------

local function money(c, short)
  c = floor(tonumber(c) or 0)
  local g, s, k = floor(c / 10000), floor(c / 100) % 100, c % 100
  if short then
    if g >= 100 then return ("%dg"):format(g) end
    if g > 0 then return ("%dg %ds"):format(g, s) end
    if s > 0 then return ("%ds %dc"):format(s, k) end
    return ("%dc"):format(k)
  end
  if g > 0 then return ("|cffffd700%d|rg |cffc7c7cf%02d|rs |cffeda55f%02d|rc"):format(g, s, k) end
  if s > 0 then return ("|cffc7c7cf%d|rs |cffeda55f%02d|rc"):format(s, k) end
  return ("|cffeda55f%d|rc"):format(k)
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

local function respawnText(sec, n)
  if not sec then return "|cff808080-|r" end
  local t = sec < 120 and ("%ds"):format(sec) or ("%dm"):format(floor(sec / 60 + 0.5))
  if Farm.IsHyper(sec, n) then return "|cff5fd39a" .. t .. " HYPER|r" end
  return t
end
FarmUI.respawnText = respawnText

---------------------------------------------------------------------------
-- spots: own, other players, the starting list
---------------------------------------------------------------------------

local STATUS_TEXT = { confirmed = "Confirmed fast by Blizzard and players.", reported = "Reported fast by players.",
  quest = "Fast while a quest there is active.", unconfirmed = "From guides, not confirmed.",
  slowed = "Blizzard slowed it since launch." }

-- All spots: own, other players', starting list. Each: name, lo, hi, resp, n, gph, xph, source,
-- map, x, y, note.
function FarmUI.AllSpots()
  local out, have = {}, {}
  local d = Farm.db()
  for key, s in pairs(d.spots) do
    if type(s) == "table" and ((s.active or 0) >= 120 or #(s.samples or {}) > 0) then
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
      local sm = type(e) == "table" and Share.Summary(e)
      if sm then
        local own = have[key]
        if own then
          own.players = sm.players
          if not own.resp and sm.resp then own.resp, own.n = sm.resp, sm.n end
        else
          local name = e.sub ~= "" and e.sub or nil
          local info = e.map and C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(e.map)
          local zone = info and info.name or "?"
          out[#out + 1] = { key = key, name = name and (name .. " (" .. zone .. ")") or zone, lo = sm.lo, hi = sm.hi,
            resp = sm.resp, n = sm.n, gph = sm.gph, xph = sm.xph, source = "shared", map = e.map, x = sm.x,
            y = sm.y, mob = sm.mob, players = sm.players }
        end
      end
    end
  end
  for i, s in ipairs(ns.SPOTS or {}) do
    out[#out + 1] = { key = "list:" .. i, name = s.sub .. " (" .. s.zone .. ")", lo = s.min, hi = s.max,
      source = "list", map = s.map, x = s.x, y = s.y, mob = s.mobs, status = s.status, note = s.note,
      kind = s.kind }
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
  tsort(rows, function(a, b)
    local sa, sb = spotScore(a, sortBy), spotScore(b, sortBy)
    if sa ~= sb then return sa > sb end
    return a.name < b.name
  end)
  return rows
end

local function setWaypoint(s)
  if not (s.map and s.x and s.y and C_Map and C_Map.SetUserWaypoint and UiMapPoint) then
    print("|cff7fbf3fBonanza:|r no map position known for " .. s.name .. ".")
    return
  end
  local ok = pcall(function()
    C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(s.map, s.x / 100, s.y / 100))
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  end)
  if ok then
    print(("|cff7fbf3fBonanza:|r map pin set: %s at %.1f, %.1f"):format(s.name, s.x, s.y))
  else
    print(("|cff7fbf3fBonanza:|r %s is at %.1f, %.1f"):format(s.name, s.x, s.y))
  end
end


---------------------------------------------------------------------------
-- building blocks
---------------------------------------------------------------------------

local function text(parent, template, x, y, width, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetPoint("TOPLEFT", x, y)
  if width then fs:SetWidth(width) end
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

-- Rows of two texts (left, right), mouse wheel scrolls, a click and a tooltip per item.
local function makeList(parent, y, rows, onClick, tooltip)
  local list = CreateFrame("Frame", nil, parent)
  list:SetPoint("TOPLEFT", 0, y)
  list:SetSize(W, rows * ROW_H)
  list.offset, list.data, list.rows = 0, {}, {}
  for i = 1, rows do
    local r = CreateFrame("Button", nil, list)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetSize(W, ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.10)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(13, 13)
    r.icon:SetPoint("LEFT", 10, 0)
    r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.left:SetJustifyH("LEFT")
    r.left:SetWordWrap(false)
    r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.right:SetPoint("RIGHT", -10, 0)
    r.right:SetJustifyH("RIGHT")
    r:SetScript("OnClick", function(self) if self.item and onClick then onClick(self.item) end end)
    r:SetScript("OnEnter", function(self)
      if self.item and tooltip and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        tooltip(GameTooltip, self.item)
        GameTooltip:Show()
      end
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    list.rows[i] = r
  end
  list.empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  list.empty:SetPoint("TOP", 0, -24)
  list.empty:SetWidth(W - 32)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = max(0, min(self.offset - delta * 2, max(0, #self.data - rows)))
    self:Draw()
  end)
  function list:Set(data, emptyText)
    self.data = data
    self.offset = max(0, min(self.offset, max(0, #data - rows)))
    self.empty:SetText(#data == 0 and (emptyText or "") or "")
    self:Draw()
  end
  function list:Draw()
    for i, r in ipairs(self.rows) do
      local item = self.data[i + self.offset]
      r.item = item
      if item then
        local x = item.icon and 28 or 10
        r.left:ClearAllPoints()
        r.left:SetPoint("LEFT", x, 0)
        r.left:SetWidth(W - x - (item.rightW or 60) - 14)
        r.right:SetWidth(item.rightW or 60)
        r.left:SetText(item.left or "")
        r.right:SetText(item.right or "")
        r.icon:SetTexture(item.icon)
        r.icon:SetShown(item.icon ~= nil)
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
  end
  return list
end

local function itemInfo(id)
  if not (C_Item and C_Item.GetItemInfo) then return nil end
  local ok, name, _, quality, _, _, _, _, _, _, texture = pcall(C_Item.GetItemInfo, id)
  if not ok then return nil end
  return name, quality, texture
end

local function qualityColor(q)
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q or 1]
  if c and c.hex then return c.hex end
  return "|cffffffff"
end

-- Loot of a record sorted by value: list items for makeList.
local function lootRows(items, limit)
  local data, best = {}, 0
  for id, n in pairs(items or {}) do
    local v, src = Farm.ItemPrice(id)
    local name, q, tex = itemInfo(id)
    local total = (v or 0) * n
    best = max(best, total)
    data[#data + 1] = { id = id, total = total, icon = tex, src = src, rightW = 58,
      left = qualityColor(q) .. (name or ("item " .. id)) .. "|r" .. (n > 1 and (MUTED .. " x" .. n .. "|r") or ""),
      right = v and money(total, true) or "?" }
  end
  tsort(data, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    return a.id < b.id
  end)
  for i, d in ipairs(data) do d.hl = i <= 3 and d.total > 0 and d.total >= best * 0.25 end
  if limit then for i = #data, limit + 1, -1 do data[i] = nil end end
  return data
end

local function lootTooltip(tip, item)
  if item.id and tip.SetItemByID then tip:SetItemByID(item.id) end
  if item.src == "ah" then tip:AddLine("Bonanza: valued at the auction price", 0.6, 0.8, 1)
  elseif item.src then tip:AddLine("Bonanza: valued at the vendor price", 0.6, 0.8, 1) end
end

---------------------------------------------------------------------------
-- header: the spot you are at
---------------------------------------------------------------------------

local head = {}

local function buildHeader()
  local icon = win:CreateTexture(nil, "ARTWORK")
  icon:SetSize(22, 22)
  icon:SetPoint("TOPLEFT", 10, -10)
  icon:SetTexture("Interface\\AddOns\\Bonanza\\Icons\\minimap")
  head.name = text(win, "GameFontHighlight", 38, -9, 120)
  head.sub = text(win, "GameFontDisableSmall", 38, -25, 120)
  local badge = CreateFrame("Frame", nil, win)
  badge:SetPoint("TOPRIGHT", -36, -14)
  badge:SetSize(60, 15)
  badge.bg = badge:CreateTexture(nil, "BACKGROUND")
  badge.bg:SetAllPoints()
  badge.text = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  badge.text:SetPoint("CENTER")
  head.badge = badge
  separator(win, -HEAD_H)
end

local function refreshHeader()
  local key, spot = Farm.CurrentSpot()
  local _, map, zone, sub = Farm.whereAmI()
  local name = sub ~= "" and sub or zone
  head.name:SetText(name ~= "" and name or "Bonanza")
  local lo, hi
  if spot then lo, hi = Farm.SpotLevels(spot) end
  local zoneName = zone
  if (not zoneName or zoneName == "") and map and C_Map and C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(map)
    zoneName = info and info.name or ""
  end
  head.sub:SetText((sub ~= "" and zoneName or "") .. (lo and ((sub ~= "" and " · " or "") .. "lvl " ..
    (lo == hi and lo or (lo .. "-" .. hi))) or ""))
  local resp, n = Farm.Respawn(spot)
  local b = head.badge
  if Farm.IsHyper(resp, n) then
    b.bg:SetColorTexture(0.373, 0.827, 0.604, 1)
    b.text:SetText(("|cff10251aHYPER %ds|r"):format(floor(resp + 0.5)))
  elseif resp then
    b.bg:SetColorTexture(THEME.panel[1], THEME.panel[2], THEME.panel[3], 1)
    b.text:SetText(MUTED .. "respawn|r " .. (resp < 120 and ("%ds"):format(floor(resp + 0.5)) or ("%dm"):format(floor(resp / 60 + 0.5))))
  else
    b.bg:SetColorTexture(0, 0, 0, 0)
    b.text:SetText(MUTED .. (n and n > 0 and ("measuring %d/3"):format(n) or "") .. "|r")
  end
  b:SetWidth(max(40, b.text:GetStringWidth() + 10))
  head.key = key
end

---------------------------------------------------------------------------
-- tabs
---------------------------------------------------------------------------

local function buildSession(page)
  text(page, "GameFontDisableSmall", 12, -8):SetText("GOLD PER HOUR")
  local gph = text(page, "GameFontNormalHuge", 12, -21, W - 24)
  local tiles = {}
  local tw = floor((W - 24 - 12) / 3)
  for i, label in ipairs({ "XP/h", "Kills/h", "Time" }) do
    local t = CreateFrame("Frame", nil, page)
    t:SetPoint("TOPLEFT", 12 + (i - 1) * (tw + 6), -50)
    t:SetSize(tw, 32)
    rect(t, THEME.panel):SetAllPoints()
    text(t, "GameFontDisableSmall", 6, -4):SetText(label)
    tiles[i] = text(t, "GameFontHighlight", 6, -16, tw - 8)
  end
  separator(page, -90)
  local list = makeList(page, -93, 3, nil, lootTooltip)
  local total = text(page, "GameFontDisableSmall", 110, -8, W - 122, "RIGHT")

  page.refresh = function()
    local s = Farm.session()
    local r = Farm.Rates(s)
    gph:SetText(r.gph and money(r.gph) or (MUTED .. "kill and loot to start|r"))
    tiles[1]:SetText(VIOLET .. (r.xph and num(r.xph) or "-") .. "|r")
    tiles[2]:SetText(r.kph and num(r.kph) or "-")
    tiles[3]:SetText(hm(s.active) .. (s.paused and " |cffff8040II|r" or ""))
    list:Set(lootRows(s.items, 3), "No loot yet.")
    total:SetText(r.gold > 0 and ("total " .. money(r.gold, true)) or "")
  end
end

local function buildSpots(page)
  local cfg = Farm.db().settings
  local title = text(page, "GameFontDisableSmall", 12, -7, 140)
  local sortBtn = CreateFrame("Button", nil, page)
  sortBtn:SetPoint("TOPRIGHT", -10, -4)
  sortBtn:SetSize(80, 16)
  local sortText = sortBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sortText:SetPoint("RIGHT")
  sortText:SetJustifyH("RIGHT")
  local SORTS = { respawn = { "gold", "by respawn" }, gold = { "xp", "by gold/h" }, xp = { "respawn", "by XP/h" } }
  local list
  local function tooltip(tip, item)
    local s = item.spot
    tip:AddLine(s.name)
    if s.mob then tip:AddLine(s.mob, 1, 1, 1, true) end
    if s.lo then tip:AddLine(("Level %s"):format(s.lo == s.hi and s.lo or (s.lo .. "-" .. (s.hi or s.lo))), 0.8, 0.8, 0.8) end
    if s.resp then tip:AddLine(("Respawn %ds (%d samples)"):format(floor(s.resp + 0.5), s.n or 0), 0.8, 0.8, 0.8) end
    if s.gph then tip:AddLine("Gold per hour " .. money(s.gph), 0.8, 0.8, 0.8) end
    if s.xph then tip:AddLine("XP per hour " .. num(s.xph), 0.8, 0.8, 0.8) end
    if s.hours then tip:AddLine("You farmed here " .. hm(s.hours * 3600), 0.8, 0.8, 0.8) end
    if s.players then tip:AddLine(("Measured by %d player%s"):format(s.players, s.players == 1 and "" or "s"), 0.66, 0.55, 1) end
    if s.status then tip:AddLine(STATUS_TEXT[s.status] or s.status, 0.8, 0.8, 0.8) end
    if s.note then tip:AddLine(s.note, 1, 0.82, 0, true) end
    if s.x then tip:AddLine("Click: map pin", 0.6, 0.8, 1) end
  end
  list = makeList(page, -24, 7, function(item) setWaypoint(item.spot) end, tooltip)
  sortBtn:SetScript("OnClick", function()
    cfg.spotSort = SORTS[cfg.spotSort or "respawn"][1]
    page.refresh()
  end)

  page.refresh = function()
    local sortBy = SORTS[cfg.spotSort or ""] and cfg.spotSort or "respawn"
    sortText:SetText(GOLD .. SORTS[sortBy][2] .. "|r")
    local level = UnitLevel("player") or 1
    local all = cfg.spotsAll == true
    title:SetText(all and "ALL SPOTS" or ("SPOTS FOR LEVEL %d"):format(level))
    local data = {}
    for _, s in ipairs(FarmUI.SpotsFor(level, 3, sortBy, all)) do
      local right
      if sortBy == "gold" and s.gph then
        right = money(s.gph, true)
      elseif sortBy == "xp" and s.xph then
        right = VIOLET .. num(s.xph) .. "|r"
      elseif s.resp then
        right = (Farm.IsHyper(s.resp, s.n) and GREEN or "") .. (s.resp < 120 and ("%ds"):format(floor(s.resp + 0.5))
          or ("%dm"):format(floor(s.resp / 60 + 0.5))) .. "|r"
      else
        right = ({ confirmed = GREEN .. "fast|r", reported = GREEN .. "fast?|r", quest = VIOLET .. "quest|r",
          slowed = "|cffff8040slowed|r" })[s.status or ""] or (MUTED .. "-|r")
      end
      local name = s.name:gsub(" %(.*%)$", "")
      local dot = s.source == "own" and "|cff7fbf3f•|r " or (s.source == "shared" and VIOLET .. "•|r " or "")
      data[#data + 1] = { spot = s, left = dot .. name, right = right, rightW = 54, hl = Farm.IsHyper(s.resp, s.n) }
    end
    list:Set(data, "No spots for your level yet. Farm somewhere: Bonanza measures the respawn.")
  end
end

local function buildLoot(page)
  local list = makeList(page, -4, 7, nil, lootTooltip)
  local pause = win.Button(page, "Pause", 70, function() Farm.SetPaused(not Farm.session().paused) end,
    "Stops counting time, gold and XP until you press it again.")
  pause:SetPoint("BOTTOMLEFT", 10, 4)
  local reset = win.Button(page, "New session", 96, function() Farm.ResetSession() end,
    "Starts a new farming session. Spots keep what they measured.")
  reset:SetPoint("LEFT", pause, "RIGHT", 6, 0)
  page.refresh = function()
    local s = Farm.session()
    list:Set(lootRows(s.items), "Loot something: coins and items show up here.")
    pause:SetText(s.paused and "Resume" or "Pause")
  end
end

local function buildOptions(page)
  local cfg = Farm.db().settings
  win.Check(page, 12, -8, "Share spots", "Sends what Bonanza measured at your spots (respawn, gold and XP per hour, "
    .. "levels, position) over a hidden addon channel and receives other Bonanza players' spots. Nothing about "
    .. "your gold, items or character.", function() return Share.Enabled() end, function(v) Share.Set(v) end)
  local online = text(page, "GameFontDisableSmall", 130, -10, W - 140)
  win.Check(page, 12, -30, "Chat line on a hyperspawn", "Prints a line when the spot you are at turns out to be a hyperspawn.",
    function() return Farm.Setting("announce", true) end, function(v) Farm.SetSetting("announce", v) end)
  win.Check(page, 12, -52, "Spots of all levels", "The Spots tab shows every spot, not only those for your level.",
    function() return cfg.spotsAll == true end, function(v) cfg.spotsAll = v end)
  win.Slider(page, 12, -76, "Hyperspawn up to", 15, 120, 5, function() return Farm.Setting("hyperSec", Farm.HYPER_SEC) end,
    function(v) Farm.SetSetting("hyperSec", v) end,
    "A spot counts as a hyperspawn when its median respawn is at most this long (3 samples or more).", 150,
    function(v) return v .. " s" end)
  win.Dropdown(page, 12, -108, "Value items at", 150, { { "ah", "Auction, else vendor" }, { "vendor", "Vendor price" } },
    function() return Farm.Setting("valueAt", "ah") end, function(v) Farm.SetSetting("valueAt", v) end,
    "Auction prices come from Auctionator or VendorFloor. Gear and bound items count at the vendor price.")
  page.refresh = function()
    online:SetText(Share.Enabled() and (("%d online"):format(Share.Online())) or "")
  end
end

---------------------------------------------------------------------------
-- the window
---------------------------------------------------------------------------

local function selectTab(name)
  if not pages[name] then name = "session" end
  current = name
  for n, p in pairs(pages) do p:SetShown(n == name) end
  for n, t in pairs(tabs) do
    local on = n == name
    t.text:SetTextColor(on and THEME.accent[1] or 0.6, on and THEME.accent[2] or 0.58, on and THEME.accent[3] or 0.53)
    t.line:SetShown(on)
  end
  Farm.db().settings.tab = name
  if pages[name].refresh then pcall(pages[name].refresh) end
end

local function refreshAll()
  pcall(refreshHeader)
  if current and pages[current].refresh then pcall(pages[current].refresh) end
end

local function build()
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not UI then return nil end
  local cfg = Farm.db().settings
  win = UI:CreateWindow({ title = "", hint = "", width = W, height = HEAD_H + BODY_H + TABS_H, theme = THEME,
    accent = THEME.accent, db = cfg, posKey = "farmPos",
    onShow = function() cfg.closed = nil; Share.AskOnce() end,
    onHide = function() if not win:IsShown() then cfg.closed = true end end })
  if not cfg.farmPos then
    win:ClearAllPoints()
    win:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -220)
  end
  buildHeader()
  tabs, pages = {}, {}
  local TABS = { { "session", "Session" }, { "spots", "Spots" }, { "loot", "Loot" }, { "options", "Options" } }
  local tw = W / #TABS
  separator(win, -(HEAD_H + BODY_H))
  for i, t in ipairs(TABS) do
    local p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 0, -HEAD_H - 1)
    p:SetSize(W, BODY_H - 1)
    p:Hide()
    -- a page takes BencepoUI's controls (its methods called with the page as self)
    p.T = win.T
    p.OnRefresh = function(_, fn) win:OnRefresh(fn) end
    p.Refresh = function() win:Refresh() end
    p:SetScript("OnHide", function(f) if f.list then f.list:Hide() end end)
    pages[t[1]] = p
    local b = CreateFrame("Button", nil, win)
    b:SetPoint("BOTTOMLEFT", (i - 1) * tw, 0)
    b:SetSize(tw, TABS_H)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER", 0, 1)
    b.text:SetText(t[2])
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetPoint("BOTTOMLEFT", 10, 0)
    b.line:SetPoint("BOTTOMRIGHT", -10, 0)
    b.line:SetHeight(2)
    b.line:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 1)
    b:SetScript("OnClick", function() selectTab(t[1]) end)
    tabs[t[1]] = b
  end
  buildSession(pages.session)
  buildSpots(pages.spots)
  buildLoot(pages.loot)
  buildOptions(pages.options)
  win:OnRefresh(refreshAll)
  local acc = 0
  win:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 1 then return end
    acc = 0
    pcall(refreshHeader)
    if current == "session" or current == "options" then pcall(pages[current].refresh) end
  end)
  selectTab(cfg.tab or "session")
  return win
end

function FarmUI.Toggle(tab)
  if not win and not build() then
    print("|cffff5555Bonanza:|r the farm window did not load.")
    return
  end
  if tab then
    win:Show()
    selectTab(tab)
  else
    win:Toggle()
  end
end

function FarmUI.Refresh()
  if win and win:IsShown() then refreshAll() end
end

Farm.onChange = FarmUI.Refresh

-- Open at login unless it was closed.
local loginFrame = CreateFrame("Frame")
loginFrame:RegisterEvent("PLAYER_LOGIN")
loginFrame:SetScript("OnEvent", function()
  if Farm.db().settings.closed then return end
  if C_Timer and C_Timer.After then
    C_Timer.After(1, function() pcall(FarmUI.Toggle) end)
  else
    pcall(FarmUI.Toggle)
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
    print(("|cff7fbf3fBonanza:|r |cff5fd39ahyperspawn|r at %s: mobs come back after %ds (median of %d)."):format(
      Farm.SpotName(spot, key), floor(resp + 0.5), n))
  end
end
