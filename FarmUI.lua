-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The farm window: a small card in the look of the Bonanza menu, open by default, dragged anywhere.
-- Header: logo and name, the measured respawn (HYPER); below it gold and XP per hour side by side
-- (both counted all the time, so there is no mode to pick since 1.7) and the spot as the caption.
-- Tabs:
-- * Session: three values, Start / Stop / Reset (a session only counts while started), and
--   the loot by value (gold) or the mobs by XP (XP).
-- * Spots: farm spots for your level (own, other Bonanza players', the starting list),
--   hyperspawns first. A click sets a map pin, the tooltip has gold and XP per hour.
-- * Options: sharing, chat line, hyperspawn limit, item values.
-- Toggle: /bz, right-click on the minimap button. Closed stays closed until opened again.

local _, ns = ...
local Farm, Share = ns.Farm, ns.Share
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort

local FarmUI = {}
ns.FarmUI = FarmUI

-- the logo family with Bonanza's green, as in the options window
local THEME = { accent = { 0.498, 0.749, 0.247, 1 } }
local GOLD_RGB, XP_RGB = { 0.929, 0.737, 0.349 }, { 0.663, 0.545, 1 }
local GOLD, GREEN, VIOLET, MUTED = "|cffedbc59", "|cff5fd39a", "|cffa98bff", "|cff9a9486"
local W = 280
local HEAD_H, BODY_H, TABS_H = 110, 226, 40
local ROW_H = 17
local MAX_ROWS = 40
local MIN_W, MIN_H, MAX_W, MAX_H = 250, 330, 560, 860
local win, pages, current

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
local function makeList(parent, y, onClick, tooltip)
  local list = CreateFrame("Frame", nil, parent)
  list:SetPoint("TOPLEFT", 0, y)
  list:SetPoint("BOTTOMRIGHT", 0, 2)
  list.offset, list.data, list.rows = 0, {}, {}
  local function row(i)
    local r = list.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, list)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    r:SetHeight(ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.10)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(13, 13)
    r.icon:SetPoint("LEFT", 10, 0)
    r.right = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.right:SetPoint("RIGHT", -10, 0)
    r.right:SetJustifyH("RIGHT")
    r.left = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.left:SetJustifyH("LEFT")
    r.left:SetWordWrap(false)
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
    return min(MAX_ROWS, max(1, floor((tonumber(h) or 0) / ROW_H)))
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
    local n = self:Visible()
    for i = 1, n do
      local r = row(i)
      local item = self.data[i + self.offset]
      r.item = item
      if item then
        local x = item.icon and 28 or 10
        r.left:ClearAllPoints()
        r.left:SetPoint("LEFT", x, 0)
        r.left:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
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
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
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

local paint = {} -- functions that recolour parts of the window (the open tab)
local layouts = {} -- functions that place parts of the window for its width
local UI -- BencepoUI, set when the window is built

-- A card like the menu's tiles: panel, thin line, a soft shade from the top.
local function card(parent, h)
  local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  f:SetHeight(h)
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  f:SetBackdropColor(THEME.panel[1], THEME.panel[2], THEME.panel[3], 1)
  f:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  local shade = f:CreateTexture(nil, "BORDER")
  shade:SetPoint("TOPLEFT", 1, -1)
  shade:SetPoint("BOTTOMRIGHT", -1, 1)
  shade:SetColorTexture(0, 0, 0, 1)
  if shade.SetGradient and CreateColor then
    pcall(shade.SetGradient, shade, "VERTICAL", CreateColor(0, 0, 0, 0.35), CreateColor(0, 0, 0, 0))
  else
    shade:SetAlpha(0.15)
  end
  return f
end

---------------------------------------------------------------------------
-- header: logo and name (BencepoUI), gold and XP per hour, the spot as the caption
---------------------------------------------------------------------------

local head = {}

-- A large value with its symbol: the gold coin for gold, a violet star for XP; "per hour" small
-- under the value, the full name on hover.
local function heroCard(label, rgb, icon)
  local c = card(win, 44)
  local strip = c:CreateTexture(nil, "ARTWORK")
  strip:SetPoint("TOPLEFT", 1, -1)
  strip:SetPoint("BOTTOMLEFT", 1, 1)
  strip:SetWidth(2)
  strip:SetColorTexture(rgb[1], rgb[2], rgb[3], 1)
  local glow = c:CreateTexture(nil, "BORDER")
  glow:SetTexture(UI:Art("Bonanza") .. "glow")
  glow:SetBlendMode("ADD")
  glow:SetSize(56, 56)
  glow:SetVertexColor(rgb[1], rgb[2], rgb[3], 0.25)
  local ic = c:CreateTexture(nil, "ARTWORK")
  if icon == "gold" then
    ic:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  else
    ic:SetTexture(UI:Art("Bonanza") .. icon)
    ic:SetVertexColor(rgb[1], rgb[2], rgb[3], 1)
  end
  ic:SetSize(22, 22)
  ic:SetPoint("LEFT", 12, 0)
  glow:SetPoint("CENTER", ic, "CENTER")
  c.value = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  c.value:SetPoint("TOPLEFT", ic, "TOPRIGHT", 8, 3)
  c.value:SetPoint("RIGHT", -6, 0)
  c.value:SetJustifyH("LEFT")
  c.value:SetWordWrap(false)
  c.label = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  c.label:SetPoint("TOPLEFT", c.value, "BOTTOMLEFT", 0, -1)
  c.label:SetText("per hour")
  c:EnableMouse(true)
  c:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(label)
    GameTooltip:Show()
  end)
  c:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return c
end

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
      GameTooltip:AddLine("Hyperspawn", 0.373, 0.827, 0.604)
      GameTooltip:AddLine(("The mobs here come back after %d seconds (median of %d kills): farm right here."):format(floor(resp + 0.5), n), 1, 1, 1, true)
    elseif resp then
      GameTooltip:AddLine("Respawn")
      GameTooltip:AddLine(("The mobs here come back after %s (median of %d kills). A hyperspawn is %d s or less."):format(
        resp < 120 and ("%d s"):format(floor(resp + 0.5)) or ("%d min"):format(floor(resp / 60 + 0.5)), n, Farm.Setting("hyperSec", Farm.HYPER_SEC)), 1, 1, 1, true)
    else
      GameTooltip:AddLine("Measuring the respawn")
      GameTooltip:AddLine(("Bonanza times how fast the mobs here come back: %d of 3 kills so far."):format(n or 0), 1, 1, 1, true)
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

local function buildHeader()
  head.badge = respawnIcon(win, 16)
  head.badge:SetPoint("RIGHT", win.headClose, "LEFT", -40, 0)
  head.gold = heroCard("Gold per hour: coins and loot at auction or vendor prices", GOLD_RGB, "gold")
  head.xp = heroCard("XP per hour", XP_RGB, "star")
  head.caption = text(win, "GameFontDisableSmall", 12, -94, -12)
  layouts[#layouts + 1] = function(w)
    local cw = floor((w - 24 - 8) / 2)
    head.gold:ClearAllPoints()
    head.gold:SetPoint("TOPLEFT", 12, -46)
    head.gold:SetWidth(cw)
    head.xp:ClearAllPoints()
    head.xp:SetPoint("TOPLEFT", 12 + cw + 8, -46)
    head.xp:SetWidth(cw)
  end
end

local function refreshHeader()
  local s = Farm.session()
  local r = Farm.Rates(s)
  head.gold.value:SetText(r.gph and UI:Coins(r.gph, 14) or (MUTED .. "-|r"))
  head.xp.value:SetText(r.xph and (VIOLET .. num(r.xph) .. " XP|r") or (MUTED .. "-|r"))
  local _, spot = Farm.CurrentSpot()
  local _, map, zone, sub = Farm.whereAmI()
  if (not zone or zone == "") and map and C_Map and C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(map)
    zone = info and info.name or ""
  end
  local parts = {}
  if sub ~= "" then parts[#parts + 1] = sub end
  if zone ~= "" then parts[#parts + 1] = zone end
  local lo, hi
  if spot then lo, hi = Farm.SpotLevels(spot) end
  if lo then parts[#parts + 1] = "lvl " .. (lo == hi and lo or (lo .. "-" .. hi)) end
  head.caption:SetText(table.concat(parts, " · "))
  head.badge:Set(Farm.Respawn(spot))
end

---------------------------------------------------------------------------
-- The compact card (default): spot, respawn icon, gold and XP per hour. Hover: the rest.
-- Click: the full window. Right-click: start / stop the session. Drag: move.
---------------------------------------------------------------------------

local mini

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
  if lo then sub = sub .. (sub ~= "" and " · " or "") .. "lvl " .. (lo == hi and lo or (lo .. "-" .. hi)) end
  return title or (zone ~= "" and zone) or "Bonanza", (title and sub) or (lo and ("lvl " .. (lo == hi and lo or (lo .. "-" .. hi))) or ""), spot, key
end

local COIN_TIERS = {
  { from = 0, to = 5, rgb = { 0.78, 0.47, 0.25 } },   -- copper
  { from = 5, to = 25, rgb = { 0.80, 0.82, 0.86 } },  -- silver
  { from = 25, to = 50, rgb = { 0.93, 0.74, 0.35 } }, -- gold
}

local function refreshRound(r, spot)
  mini.gold:SetText(r.gph and UI:Coins(r.gph, 12) or (MUTED .. "-|r"))
  mini.xp:SetText(r.xph and (VIOLET .. num(r.xph) .. " XP|r") or (MUTED .. "-|r"))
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
  mini.resp:Set(Farm.Respawn(spot))
  if Farm.Setting("cardRespawn", true) == false then mini.resp:Hide() end
end

local function refreshCard()
  if not mini or not mini:IsShown() then return end
  local s = Farm.session()
  local r = Farm.Rates(s)
  local title, sub, spot = spotLine()
  if mini.round then return refreshRound(r, spot) end
  mini.title:SetText(title)
  -- the level next to the spot (the zone is in the tooltip), the row kept centred and inside
  local lvl = sub:match("lvl [%d%-]+") or ""
  mini.sub:SetText(lvl)
  local room = mini:GetWidth() - 2 * 26
  local w = 18 + 6 + (mini.title:GetStringWidth() or 0) + (lvl ~= "" and 5 + (mini.sub:GetStringWidth() or 0) or 0)
  if w > room then
    mini.title:SetWidth(room - (w - (mini.title:GetStringWidth() or 0)))
    w = room
  else
    mini.title:SetWidth(0)
  end
  mini.headRow:SetWidth(w)
  mini.gold.value:SetText(r.gph and UI:Coins(r.gph, 12) or (MUTED .. "-|r"))
  mini.xp.value:SetText(r.xph and (VIOLET .. num(r.xph) .. " XP|r") or (MUTED .. "-|r"))
  mini.resp:Set(Farm.Respawn(spot))
  if Farm.Setting("cardRespawn", true) == false then mini.resp:Hide() end
  mini.run:SetShown(Farm.Running())
end

local function cardTooltip(self)
  local s = Farm.session()
  local r = Farm.Rates(s)
  local title, sub = spotLine()
  GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
  GameTooltip:AddLine(title)
  if sub ~= "" then GameTooltip:AddLine(sub, THEME.muted[1], THEME.muted[2], THEME.muted[3]) end
  GameTooltip:AddLine(" ")
  local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
  local toNext = r.xph and r.xph > 0 and xpMax > xp and (xpMax - xp) / r.xph * 3600
  GameTooltip:AddDoubleLine("Kills/h", r.kph and num(r.kph) or "-", 0.7, 0.7, 0.7, 1, 1, 1)
  GameTooltip:AddDoubleLine("Next level", toNext and hm(toNext) or "-", 0.7, 0.7, 0.7, 1, 1, 1)
  GameTooltip:AddDoubleLine("Total", r.gold > 0 and money(r.gold, true) or "-", 0.7, 0.7, 0.7, 1, 1, 1)
  GameTooltip:AddDoubleLine("Session", Farm.Running() and hm(s.active or 0) or "stopped", 0.7, 0.7, 0.7, 1, 1, 1)
  GameTooltip:AddLine(" ")
  if mini and mini.round then
    GameTooltip:AddLine("Outer ring: gold per hour, copper under 5g, silver up to 25g, gold above. Inner ring: the way to the next level.", 0.6, 0.6, 0.6, true)
  end
  GameTooltip:AddLine("Click: full window. Right-click: start or stop. Drag: move.", 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

-- A value with its symbol, centred in a small pill: the gold coin or a violet star, "/h" after it.
local function valueCard(parent, label, rgb)
  local c = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  c:SetHeight(24)
  c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  c:SetBackdropColor(THEME.panel[1], THEME.panel[2], THEME.panel[3], 1)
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
  c.value = { SetText = function(_, t)
    value:SetText(t)
    holder:SetWidth(14 + 5 + (value:GetStringWidth() or 0) + 3 + (per:GetStringWidth() or 0))
  end }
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
  mini:SetBackdropColor(THEME.bg[1], THEME.bg[2], THEME.bg[3], 0.94)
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

-- Position, clicks, tooltip and the second ticker, the same for both shapes.
local function wireCard(frame)
  local cfg = Farm.db().settings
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
    cfg.full = true
    self:Hide()
    if win then win:Show() end
  end)
  frame:SetScript("OnEnter", cardTooltip)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
  frame:SetScript("OnShow", function() cfg.closed = nil refreshCard() end)
  frame:SetScript("OnHide", function() GameTooltip:Hide() end)
  local tick, angle = 0, 0
  frame:SetScript("OnUpdate", function(self, dt)
    tick = tick + dt
    if tick >= 1 then tick = 0 refreshCard() end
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
local function buildRound()
  local art = UI:Art("Bonanza")
  local c = CreateFrame("Button", "BonanzaRadar", UIParent)
  c:SetSize(132, 132)
  c.round = true
  -- the face: dark disc, bevelled gold rim, grooves for the two rings, tick marks
  local face = c:CreateTexture(nil, "BACKGROUND")
  face:SetTexture(art .. "radar_face")
  face:SetSize(132, 132)
  face:SetPoint("CENTER")
  local glow = c:CreateTexture(nil, "BACKGROUND", nil, -1)
  glow:SetTexture(art .. "glow")
  glow:SetBlendMode("ADD")
  glow:SetSize(190, 190)
  glow:SetPoint("CENTER")
  glow:SetVertexColor(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.18)
  c.glow = glow
  c.outer = progressRing(c, art .. "arc_outer", GOLD_RGB)
  c.inner = progressRing(c, art .. "arc_inner", XP_RGB)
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
  per:SetText("per hour")
  -- the respawn symbol on a small dark button at the rim
  c.resp = respawnIcon(mid, 13)
  c.resp:SetPoint("CENTER", c, "CENTER", 0, 31)
  c.run = mid:CreateTexture(nil, "OVERLAY") -- the beam shows the running session
  c.run:Hide()
  return c
end

local cards = {}
-- The card of the chosen shape ("round" or "square"); a change shows the new one where the old was.
local function useShape(shape)
  shape = shape == "square" and "square" or "round"
  local was = mini and mini:IsShown()
  if mini then mini:Hide() end
  if not cards[shape] then
    cards[shape] = shape == "square" and buildSquare() or buildRound()
    wireCard(cards[shape])
  end
  mini = cards[shape]
  if shape == "round" then FarmUI.ApplyCardLook() end
  if was then mini:Show() end
end
FarmUI.useShape = useShape

-- The parts of the round card that can be switched off or recoloured (Bonanza options > Small card).
function FarmUI.ApplyCardLook()
  local c = cards.round
  if c then
    c.glow:SetShown(Farm.Setting("cardGlow", true) ~= false)
    c.outer:SetEnabled(Farm.Setting("cardGoldRing", true) ~= false)
    c.inner:SetEnabled(Farm.Setting("cardXPRing", true) ~= false)
    c.outer.rgb, c.inner.rgb = nil, nil -- recoloured at the next refresh
  end
  pcall(refreshCard)
end

-- The game's colour picker for a ring colour setting; cancel puts the old colour back.
function FarmUI.PickColor(key, default)
  local cur = Farm.Setting(key, nil)
  local old = type(cur) == "table" and cur or nil
  local start = old or default
  local cpf = ColorPickerFrame
  local function set() local r, g, b = cpf:GetColorRGB() Farm.SetSetting(key, { r, g, b }) FarmUI.ApplyCardLook() end
  local function cancel() Farm.SetSetting(key, old) FarmUI.ApplyCardLook() end
  if cpf.SetupColorPickerAndShow then
    cpf:SetupColorPickerAndShow({ r = start[1], g = start[2], b = start[3], swatchFunc = set, cancelFunc = cancel })
  else
    cpf.func, cpf.cancelFunc = set, cancel
    cpf:SetColorRGB(start[1], start[2], start[3])
    cpf:Show()
  end
end
FarmUI.XP_RGB, FarmUI.GOLD_RGB = XP_RGB, GOLD_RGB

local function buildCard()
  useShape(Farm.Setting("cardShape", "round"))
end

---------------------------------------------------------------------------
-- Session tab: three values, Start / Stop, and the loot or the mobs
---------------------------------------------------------------------------

local function mobRows(mobs)
  local data = {}
  for id, mob in pairs(mobs or {}) do
    if type(mob) == "table" then
      data[#data + 1] = { id = id, xp = mob.xp or 0, kills = mob.kills or 0, rightW = 58,
        left = (mob.name or ("mob " .. id)) .. MUTED .. " x" .. (mob.kills or 0) .. "|r",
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
  tip:AddLine(("%d kills, %s XP"):format(item.kills, num(item.xp)), 1, 1, 1)
  if item.kills > 0 and item.xp > 0 then tip:AddLine(("%s XP each"):format(num(item.xp / item.kills)), 0.8, 0.8, 0.8) end
end

local function buildSession(page)
  local tiles = {}
  for i, k in ipairs({ { "skull", "Kills per hour" }, { "levelup", "Time to the next level" }, { "gold", "Gold this session" } }) do
    local t = card(page, 30)
    local ic = t:CreateTexture(nil, "ARTWORK")
    if k[1] == "gold" then
      ic:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
    else
      ic:SetTexture(UI:Art("Bonanza") .. k[1])
      ic:SetVertexColor(THEME.muted[1], THEME.muted[2], THEME.muted[3], 1)
    end
    ic:SetSize(14, 14)
    ic:SetPoint("LEFT", 8, 0)
    t.value = t:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    t.value:SetPoint("LEFT", ic, "RIGHT", 6, 0)
    t.value:SetPoint("RIGHT", -4, 0)
    t.value:SetJustifyH("LEFT")
    t.value:SetWordWrap(false)
    t:EnableMouse(true)
    t:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine(k[2])
      GameTooltip:Show()
    end)
    t:SetScript("OnLeave", function() GameTooltip:Hide() end)
    tiles[i] = t
  end
  -- three tiles across the width
  layouts[#layouts + 1] = function(w)
    local tw = floor((w - 24 - 12) / 3)
    for i, t in ipairs(tiles) do
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", 12 + (i - 1) * (tw + 6), -8)
      t:SetWidth(tw)
    end
  end
  local startBtn = win.Button(page, "Start", 70, function()
    if Farm.Running() then Farm.StopSession() else Farm.StartSession() end
  end, "Starts or stops counting gold, XP, loot and kills for this session. Spots measure all the time.", "play")
  startBtn:SetPoint("TOPLEFT", 12, -50)
  startBtn:SetHeight(22)
  local reset = win.Button(page, "Reset", 54, function() Farm.ResetSession() end,
    "Empties the session. Spots keep what they measured.", "reset")
  reset:SetPoint("LEFT", startBtn, "RIGHT", 6, 0)
  reset:SetHeight(22)
  local clock = text(page, "GameFontHighlight", 140, -55, -12, "RIGHT")
  separator(page, -80)
  -- the list: loot or mobs, in either mode (both are always counted)
  local cfg = Farm.db().settings
  local kinds = {}
  -- loot or mobs: two symbols, the open one in the accent colour
  for i, k in ipairs({ { "loot", "Loot", "bag" }, { "mobs", "Mobs", "skull" } }) do
    local b = CreateFrame("Button", nil, page)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 54, -84)
    b:SetSize(50, 16)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(UI:Art("Bonanza") .. k[3])
    b.icon:SetSize(14, 14)
    b.icon:SetPoint("LEFT")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
    b.text:SetText(k[2])
    b:SetScript("OnClick", function() cfg.list = k[1]; page.refresh() end)
    kinds[k[1]] = b
  end
  local listInfo = text(page, "GameFontDisableSmall", 100, -86, -12, "RIGHT")
  local list = makeList(page, -102, nil, nil)
  local fill = startBtn:CreateTexture(nil, "BACKGROUND", nil, 1)
  fill:SetPoint("TOPLEFT", 1, -1)
  fill:SetPoint("BOTTOMRIGHT", -1, 1)

  page.refresh = function()
    local s = Farm.session()
    local r = Farm.Rates(s)
    local c = THEME.accent
    tiles[1].value:SetText(r.kph and num(r.kph) or "-")
    local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
    local toNext = r.xph and r.xph > 0 and xpMax > xp and (xpMax - xp) / r.xph * 3600
    tiles[2].value:SetText(toNext and hm(toNext) or "-")
    tiles[3].value:SetText(r.gold > 0 and UI:Coins(r.gold) or "-")
    local on = s.running == true
    startBtn:SetText(on and "Stop" or "Start")
    local fs = startBtn:GetFontString()
    if startBtn.icon then startBtn.icon:SetTexture(UI:Art("Bonanza") .. (on and "pause" or "play")) end
    if on then
      fill:SetColorTexture(0, 0, 0, 0)
      if fs then fs:SetTextColor(THEME.text[1], THEME.text[2], THEME.text[3]) end
      if startBtn.icon then startBtn.icon:SetVertexColor(c[1], c[2], c[3], 1) end
    else
      fill:SetColorTexture(c[1], c[2], c[3], 1)
      if fs then fs:SetTextColor(0.07, 0.06, 0.05) end
      if startBtn.icon then startBtn.icon:SetVertexColor(0.07, 0.06, 0.05, 1) end
    end
    clock:SetText((on and (GREEN .. "running  |r") or (MUTED .. "stopped  |r")) .. hm(s.active))
    local kind = cfg.list == "mobs" and "mobs" or "loot"
    for k, b in pairs(kinds) do
      local col = k == kind and c or THEME.muted
      b.text:SetTextColor(col[1], col[2], col[3])
      b.icon:SetVertexColor(col[1], col[2], col[3], 1)
    end
    if kind == "mobs" then
      list.tooltipFn = mobTooltip
      local nKinds = 0
      for _ in pairs(s.mobs or {}) do nKinds = nKinds + 1 end
      listInfo:SetText(nKinds > 0 and (("%d kills · %s XP"):format(s.kills or 0, num(s.xp))) or "")
      list:Set(mobRows(s.mobs), on and "Kill something: the mobs and their XP show up here."
        or "Press Start to count gold, XP, loot and kills.")
    else
      list.tooltipFn = lootTooltip
      listInfo:SetText(r.gold > 0 and ("coins " .. money(r.copper, true) .. " · items " .. money(r.items, true)) or "")
      list:Set(lootRows(s.items), on and "Loot something: coins and items show up here."
        or "Press Start to count gold, XP, loot and kills.")
    end
  end
end

local function buildSpots(page)
  local cfg = Farm.db().settings
  local title = text(page, "GameFontDisableSmall", 12, -7, -96)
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
  list = makeList(page, -24, function(item) setWaypoint(item.spot) end, tooltip)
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

local function buildOptions(page)
  local cfg = Farm.db().settings
  win.Check(page, 12, -8, "Share spots", "Sends what Bonanza measured at your spots (respawn, gold and XP per hour, "
    .. "levels, position) over a hidden addon channel and receives other Bonanza players' spots. Nothing about "
    .. "your gold, items or character.", function() return Share.Enabled() end, function(v) Share.Set(v) end)
  local online = text(page, "GameFontDisableSmall", 130, -10, -10)
  win.Check(page, 12, -30, "Chat line on a hyperspawn", "Prints a line when the spot you are at turns out to be a hyperspawn.",
    function() return Farm.Setting("announce", true) end, function(v) Farm.SetSetting("announce", v) end)
  win.Check(page, 12, -52, "Spots of all levels", "The Spots tab shows every spot, not only those for your level.",
    function() return cfg.spotsAll == true end, function(v) cfg.spotsAll = v end)
  win.Check(page, 12, -74, "Start on kill or loot", "The session starts by itself with the first kill, loot or XP, so you never need to press Start.",
    function() return Farm.Setting("autoStart", true) end, function(v) Farm.SetSetting("autoStart", v) end)
  win.Slider(page, 12, -98, "Hyperspawn up to", 15, 120, 5, function() return Farm.Setting("hyperSec", Farm.HYPER_SEC) end,
    function(v) Farm.SetSetting("hyperSec", v) end,
    "A spot counts as a hyperspawn when its median respawn is at most this long (3 samples or more).", 150,
    function(v) return v .. " s" end)
  win.Dropdown(page, 12, -130, "Value items at", 150, { { "ah", "Auction, else vendor" }, { "vendor", "Vendor price" } },
    function() return Farm.Setting("valueAt", "ah") end, function(v) Farm.SetSetting("valueAt", v) end,
    "Auction prices come from Auctionator or VendorFloor. Gear and bound items count at the vendor price.")
  win.Dropdown(page, 12, -176, "Small card", 150, { { "round", "Round (radar)" }, { "square", "Square" } },
    function() return Farm.Setting("cardShape", "round") end, function(v)
      Farm.SetSetting("cardShape", v)
      useShape(v)
    end, "The shape of the small card that shows when the window is collapsed.")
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
  Farm.db().settings.tab = name
  for _, f in ipairs(paint) do f() end
  if pages[name].refresh then pcall(pages[name].refresh) end
end

local function refreshAll()
  pcall(refreshCard)
  pcall(refreshHeader)
  if current and pages[current].refresh then pcall(pages[current].refresh) end
end

local function build()
  UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not (UI and UI.Art) then return nil end
  local cfg = Farm.db().settings
  -- the player's style (Bonanza options > Appearance) recolours the farm window too
  UI:ApplyStyle(THEME, BonanzaSettings and BonanzaSettings.style)
  win = UI:CreateWindow({ title = "Bonanza", addon = "Bonanza", compact = 38, width = W,
    height = HEAD_H + BODY_H + TABS_H, theme = THEME, accent = THEME.accent, db = cfg, posKey = "farmPos",
    onShow = function() cfg.closed = nil; Share.AskOnce() end,
    -- win is still nil while CreateWindow hides the new window: that hide is no closing
    onHide = function() if win and not win:IsShown() and not win.collapsing then cfg.closed = true end end })
  if not cfg.farmPos then
    win:ClearAllPoints()
    win:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -200)
  end
  local size = cfg.farmSize
  if type(size) == "table" and tonumber(size[1]) and tonumber(size[2]) then
    win:SetSize(max(MIN_W, min(MAX_W, size[1])), max(MIN_H, min(MAX_H, size[2])))
  end
  buildHeader()
  buildCard()
  -- back to the compact card
  local collapse = UI:RoundButton(win, "chevron_down", 22, "Compact", "Back to the small card.", function()
    cfg.full = nil
    win.collapsing = true
    win:Hide()
    win.collapsing = nil
    mini:Show()
  end)
  collapse:SetPoint("RIGHT", win.headClose, "LEFT", -8, 0)
  pages = {}
  local TABS = { { "session", "Session", "hourglass" }, { "spots", "Spots", "map" }, { "options", "Options", "gear" } }
  local tabButtons = {}
  for _, t in ipairs(TABS) do
    local p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 0, -HEAD_H - 1)
    p:SetPoint("BOTTOMRIGHT", 0, TABS_H + 8)
    p:Hide()
    -- a page takes BencepoUI's controls (its methods called with the page as self)
    p.T, p.win = win.T, win
    p.OnRefresh = function(_, fn) win:OnRefresh(fn) end
    p.Refresh = function() win:Refresh() end
    p:SetScript("OnHide", function(f) if f.list then f.list:Hide() end end)
    pages[t[1]] = p
    -- tabs as small tiles like the menu's: icon and name, the open one in the accent colour
    local b = CreateFrame("Button", nil, win, "BackdropTemplate")
    b:SetHeight(TABS_H - 8)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    tabButtons[#tabButtons + 1] = b
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetTexture(UI:Art("Bonanza") .. t[3])
    b.icon:SetSize(14, 14)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetText(t[2])
    b.icon:SetPoint("RIGHT", b.text, "LEFT", -6, 0)
    b.text:SetPoint("CENTER", 10, 0)
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetPoint("TOPLEFT", 1, -1)
    b.line:SetPoint("TOPRIGHT", -1, -1)
    b.line:SetHeight(2)
    b:SetScript("OnClick", function() selectTab(t[1]) end)
    local function look(hover)
      local on, c, m = current == t[1], THEME.accent, THEME.muted
      local edge = (on or hover) and c or THEME.line
      b:SetBackdropColor(THEME.panel[1], THEME.panel[2], THEME.panel[3], on and 1 or 0.6)
      b:SetBackdropBorderColor(edge[1], edge[2], edge[3], 1)
      b.line:SetColorTexture(c[1], c[2], c[3], 1)
      b.line:SetShown(on)
      local col = on and c or m
      b.icon:SetVertexColor(col[1], col[2], col[3], 1)
      if on then b.text:SetTextColor(THEME.text[1], THEME.text[2], THEME.text[3]) else b.text:SetTextColor(m[1], m[2], m[3]) end
    end
    b:SetScript("OnEnter", function() look(true) end)
    b:SetScript("OnLeave", function() look(false) end)
    paint[#paint + 1] = function() look(false) end
  end
  layouts[#layouts + 1] = function(w)
    local gap = 6
    local tw = (w - 24 - gap * (#tabButtons - 1)) / #tabButtons
    for i, b in ipairs(tabButtons) do
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", 12 + (i - 1) * (tw + gap), 10)
      b:SetWidth(tw)
    end
  end
  buildSession(pages.session)
  buildSpots(pages.spots)
  buildOptions(pages.options)
  win:OnRefresh(refreshAll)

  -- resizing: drag the grip at the bottom right; the content follows the size
  win:SetResizable(true)
  if win.SetResizeBounds then
    win:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  elseif win.SetMinResize then
    win:SetMinResize(MIN_W, MIN_H)
    win:SetMaxResize(MAX_W, MAX_H)
  end
  local function relayout()
    local w = win:GetWidth()
    w = tonumber(w) or W
    for _, f in ipairs(layouts) do pcall(f, w) end
  end
  local function savePlace()
    cfg.farmPos = { "TOPLEFT", "BOTTOMLEFT", win:GetLeft(), win:GetTop() }
    local w, h = win:GetWidth(), win:GetHeight()
    cfg.farmSize = { floor((tonumber(w) or W) + 0.5), floor((tonumber(h) or 300) + 0.5) }
  end
  local grip = CreateFrame("Button", nil, win)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetFrameLevel((win:GetFrameLevel() or 1) + 10)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    win:StopMovingOrSizing()
    savePlace()
    relayout()
    refreshAll()
  end)
  win:SetScript("OnSizeChanged", function() relayout() end)

  -- moving: in the game's Edit Mode with Snap on, it snaps like the game's frames
  win:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local EM = ns.EditMode
    if EM and EM.active() and EM.snapOn() then
      local dx, dy = EM.snap(f)
      if dx ~= 0 or dy ~= 0 then
        local l, t = f:GetLeft(), f:GetTop()
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l + dx, t + dy)
      end
    end
    savePlace()
  end)
  ns.snapFrames = ns.snapFrames or {}
  table.insert(ns.snapFrames, win)

  -- Edit Mode look: blue like the game's frames, with the name above
  local edit = win:CreateTexture(nil, "OVERLAY", nil, 7)
  edit:SetAllPoints()
  edit:SetColorTexture(0.25, 0.55, 1, 0.25)
  edit:Hide()
  local editLabel = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  editLabel:SetPoint("BOTTOM", win, "TOP", 0, 4)
  editLabel:SetText("Bonanza farm window")
  editLabel:Hide()
  win.editLook = function(on)
    edit:SetShown(on)
    editLabel:SetShown(on)
  end
  relayout()
  local acc = 0
  win:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 1 then return end
    acc = 0
    pcall(refreshHeader)
    if current == "session" or current == "options" then pcall(pages[current].refresh) end
  end)
  selectTab(cfg.tab == "loot" and "session" or (cfg.tab or "session"))
  return win
end

function FarmUI.Toggle(tab)
  if not win and not build() then
    print("|cffff5555Bonanza:|r the farm window did not load.")
    return
  end
  local cfg = Farm.db().settings
  if tab then
    cfg.full = true
    mini:Hide()
    win:Show()
    selectTab(tab)
  elseif win:IsShown() or mini:IsShown() then
    win:Hide()
    mini:Hide()
    cfg.closed = true
  elseif cfg.full then
    win:Show()
  else
    mini:Show()
  end
end

-- The game's Edit Mode: the window shows there (also when closed) and snaps.
local editShown = false
function FarmUI.SetEditMode(on)
  if on then
    if not win and not build() then return end
    editShown = not win:IsShown()
    if editShown then win:Show() end
    win.editLook(true)
  elseif win then
    win.editLook(false)
    if editShown then
      editShown = false
      win:Hide()
      Farm.db().settings.closed = true
    end
  end
end

function FarmUI.Refresh()
  if win and win:IsShown() then refreshAll() end
  if mini and mini:IsShown() then pcall(refreshCard) end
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
