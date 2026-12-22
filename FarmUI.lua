-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The farm window: a small card (radar round, radar square or simple), open by default, dragged
-- anywhere; a click opens the full window:
-- * the spot with its respawn symbol (HYPER), gold and XP per hour side by side, the way to the
--   next level with kills per hour, time to the level and the session time;
-- * Start / Stop (round, filled while stopped), the loot button with the session's gold, Reset;
-- * the spots for your level (own, other Bonanza players', the starting list), hyperspawns first.
--   A click sets a map pin, the tooltip has gold and XP per hour.
-- The loot window opens from the loot button: the loot as a bag (item icons with counts, value on
-- hover) or the mobs by XP. Settings live in the Bonanza menu (gear).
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
local W, H = 300, 400
local ROW_H = 17
local MAX_ROWS = 40
local MIN_W, MIN_H, MAX_W, MAX_H = 270, 300, 520, 860
local win, lootWin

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
        local x = (item.icon or item.dot) and 28 or 10
        r.left:ClearAllPoints()
        r.left:SetPoint("LEFT", x, 0)
        r.left:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
        r.right:SetWidth(item.rightW or 60)
        r.left:SetText(item.left or "")
        r.right:SetText(item.right or "")
        if item.dot then
          r.icon:SetColorTexture(item.dot[1], item.dot[2], item.dot[3], 1)
          r.icon:SetSize(6, 6)
          r.icon:SetPoint("LEFT", 14, 0)
        else
          r.icon:SetTexture(item.icon)
          r.icon:SetSize(13, 13)
          r.icon:SetPoint("LEFT", 10, 0)
        end
        r.icon:SetShown(item.icon ~= nil or item.dot ~= nil)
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
local function lootRows(items)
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
  return data
end

local function lootTooltip(tip, item)
  if item.id and tip.SetItemByID then tip:SetItemByID(item.id) end
  if item.src == "ah" then tip:AddLine("Bonanza: valued at the auction price", 0.6, 0.8, 1)
  elseif item.src then tip:AddLine("Bonanza: valued at the vendor price", 0.6, 0.8, 1) end
end

local layouts = {} -- functions that place parts of the window for its width
local UI -- BencepoUI, set when the window is built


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
  -- a long spot name widens the card instead of being cut off
  mini.title:SetWidth(0)
  local w = 18 + 6 + (mini.title:GetStringWidth() or 0) + (lvl ~= "" and 5 + (mini.sub:GetStringWidth() or 0) or 0)
  mini:SetWidth(max(220, math.ceil(w) + 2 * 26))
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
  GameTooltip:AddLine("Click: full window. Right-click: start or stop. Drag: move. The gear: settings.", 0.6, 0.6, 0.6, true)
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
  local gear = UI:RoundButton(frame, "gear", 22, "Settings", "Opens the Bonanza menu.", function() FarmUI.OpenMenu() end)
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
  per:SetText("per hour")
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
-- Mobs of the session (the loot window's second list)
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

---------------------------------------------------------------------------
-- The full window (2.0): the spot, gold and XP per hour, the way to the next level, Start / Stop,
-- the loot button and the spots for your level. Loot and mobs open in a window of their own.
---------------------------------------------------------------------------

local TOP = -44 -- below the compact header
local main = {}
local refreshLoot -- set by buildLoot

local function hoverTip(frame, title, body)
  frame:EnableMouse(true)
  frame:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(title)
    if body then GameTooltip:AddLine(body, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function artIcon(parent, name, size, rgb, layer)
  local t = parent:CreateTexture(nil, layer or "ARTWORK")
  if name == "gold" then
    t:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  else
    t:SetTexture(UI:Art("Bonanza") .. name)
    if rgb then t:SetVertexColor(rgb[1], rgb[2], rgb[3], 1) end
  end
  t:SetSize(size, size)
  return t
end

-- A large value with a small caption (symbol and words) centred under it.
local function hero(parent, icon, rgb, caption, title, body)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(42)
  f.value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  f.value:SetPoint("TOP", 0, 0)
  f.cap = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f.cap:SetPoint("TOP", f.value, "BOTTOM", 7, -5)
  f.cap:SetText(caption)
  local ic = artIcon(f, icon, 11, rgb)
  ic:SetPoint("RIGHT", f.cap, "LEFT", -4, 0)
  hoverTip(f, title, body)
  return f
end

-- A small symbol with a value, for the line under the XP bar.
local function stat(parent, icon, title, body)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(80, 16)
  f.icon = artIcon(f, icon, 12, THEME.muted)
  f.icon:SetPoint("LEFT")
  f.value = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.value:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
  hoverTip(f, title, body)
  return f
end

-- Start / Stop: a round button, filled in the accent colour while stopped (the thing to press).
local function playButton(parent, size)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(size, size)
  b.disc = artIcon(b, "circle", size, nil, "BACKGROUND")
  b.disc:SetPoint("CENTER")
  b.ring = artIcon(b, "ring", size, THEME.line, "BORDER")
  b.ring:SetPoint("CENTER")
  b.icon = artIcon(b, "play", floor(size * 0.5), nil)
  b.icon:SetPoint("CENTER")
  b:SetScript("OnClick", function()
    if Farm.Running() then Farm.StopSession() else Farm.StartSession() end
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(Farm.Running() and "Stop the session" or "Start a session")
    GameTooltip:AddLine("A session counts gold, XP, loot and kills. Spots measure all the time.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  function b:Set(on)
    local c, d = THEME.accent, THEME.bg
    self.icon:SetTexture(UI:Art("Bonanza") .. (on and "pause" or "play"))
    if on then
      self.disc:SetVertexColor(THEME.well[1], THEME.well[2], THEME.well[3], 1)
      self.ring:SetVertexColor(c[1], c[2], c[3], 1)
      self.icon:SetVertexColor(c[1], c[2], c[3], 1)
    else
      self.disc:SetVertexColor(c[1], c[2], c[3], 1)
      self.ring:SetVertexColor(c[1], c[2], c[3], 1)
      self.icon:SetVertexColor(d[1], d[2], d[3], 1)
    end
  end
  return b
end

local function buildMain()
  local cfg = Farm.db().settings
  -- the spot: respawn symbol, name, levels
  main.badge = respawnIcon(win, 16)
  main.badge:SetPoint("TOPLEFT", 14, TOP - 3)
  main.spot = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  main.spot:SetPoint("TOPLEFT", 36, TOP - 4)
  main.spot:SetJustifyH("LEFT")
  main.spot:SetWordWrap(false)
  main.level = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  main.level:SetPoint("TOPRIGHT", -14, TOP - 6)
  main.level:SetJustifyH("RIGHT")
  main.spot:SetPoint("RIGHT", main.level, "LEFT", -8, 0)
  separator(win, TOP - 26)

  -- gold and XP per hour, side by side
  main.gold = hero(win, "gold", GOLD_RGB, "per hour", "Gold per hour",
    "Coins and loot at auction or vendor prices, for the time the session ran.")
  main.xp = hero(win, "star", XP_RGB, "XP per hour", "XP per hour", "Experience for the time the session ran.")

  -- the way to the next level
  main.track = rect(win, THEME.well)
  main.track:SetHeight(4)
  main.fill = win:CreateTexture(nil, "ARTWORK")
  main.fill:SetColorTexture(XP_RGB[1], XP_RGB[2], XP_RGB[3], 1)
  main.fill:SetHeight(4)
  main.fill:SetPoint("LEFT", main.track, "LEFT")
  main.kills = stat(win, "skull", "Kills per hour")
  main.level2 = stat(win, "levelup", "Time to the next level", "At the XP per hour of this session.")
  main.clock = stat(win, "clock", "Session time", "Only the time the session ran.")

  -- Start / Stop, the loot, Reset
  main.play = playButton(win, 28)
  main.play:SetPoint("TOPLEFT", 12, TOP - 112)
  local loot = CreateFrame("Button", nil, win, "BackdropTemplate")
  loot:SetHeight(28)
  loot:SetPoint("LEFT", main.play, "RIGHT", 8, 0)
  loot:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  UI:Paint(loot, THEME.panel, 1)
  loot:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  local bag = artIcon(loot, "bag", 14, THEME.accent)
  bag:SetPoint("LEFT", 10, 0)
  local lootText = loot:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  lootText:SetPoint("LEFT", bag, "RIGHT", 6, 0)
  lootText:SetText("Loot")
  main.lootValue = loot:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  main.lootValue:SetPoint("RIGHT", -10, 0)
  main.lootValue:SetJustifyH("RIGHT")
  loot:SetScript("OnClick", function() FarmUI.ToggleLoot() end)
  loot:SetScript("OnEnter", function(self)
    self:SetBackdropBorderColor(THEME.accent[1], THEME.accent[2], THEME.accent[3], 1)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Loot and mobs of this session")
    GameTooltip:AddLine("Click: opens or closes the loot window.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  loot:SetScript("OnLeave", function(self)
    self:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
    GameTooltip:Hide()
  end)
  local reset = UI:RoundButton(win, "reset", 28, "Reset", "Empties the session. Spots keep what they measured.",
    function() Farm.ResetSession() end)
  reset:SetPoint("TOPRIGHT", -12, TOP - 112)
  loot:SetPoint("RIGHT", reset, "LEFT", -8, 0)

  -- the spots for your level; a click sets a map pin
  separator(win, TOP - 152)
  main.spotsTitle = text(win, "GameFontDisableSmall", 14, TOP - 160, -110)
  local sortBtn = CreateFrame("Button", nil, win)
  sortBtn:SetPoint("TOPRIGHT", -12, TOP - 157)
  sortBtn:SetSize(90, 16)
  local sortText = sortBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  sortText:SetPoint("RIGHT")
  sortText:SetJustifyH("RIGHT")
  local SORTS = { respawn = { "gold", "by respawn" }, gold = { "xp", "by gold/h" }, xp = { "respawn", "by XP/h" } }
  sortBtn:SetScript("OnClick", function()
    cfg.spotSort = SORTS[cfg.spotSort or "respawn"][1]
    main.refreshSpots()
  end)
  local function spotTip(tip, item)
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
  main.spots = makeList(win, TOP - 178, function(item) setWaypoint(item.spot) end, spotTip)
  main.spots:SetPoint("BOTTOMRIGHT", 0, 16)

  function main.refreshSpots()
    local sortBy = SORTS[cfg.spotSort or ""] and cfg.spotSort or "respawn"
    sortText:SetText(GOLD .. SORTS[sortBy][2] .. "|r")
    local level = UnitLevel("player") or 1
    local all = cfg.spotsAll == true
    main.spotsTitle:SetText(all and "ALL SPOTS" or ("SPOTS FOR LEVEL %d"):format(level))
    local data = {}
    for _, s in ipairs(FarmUI.SpotsFor(level, 3, sortBy, all)) do
      local right
      if sortBy == "gold" and s.gph then
        right = money(s.gph, true)
      elseif sortBy == "xp" and s.xph then
        right = VIOLET .. num(s.xph) .. "|r"
      elseif s.resp then
        right = (Farm.IsHyper(s.resp, s.n) and GREEN or "") .. secs(s.resp) .. "|r"
      else
        right = ({ confirmed = GREEN .. "fast|r", reported = GREEN .. "fast?|r", quest = VIOLET .. "quest|r",
          slowed = "|cffff8040slowed|r" })[s.status or ""] or (MUTED .. "-|r")
      end
      local name = s.name:gsub(" %(.*%)$", "")
      data[#data + 1] = { spot = s, left = name, right = right, rightW = 54, hl = Farm.IsHyper(s.resp, s.n),
        dot = s.source == "own" and { 0.498, 0.749, 0.247 } or (s.source == "shared" and { 0.663, 0.545, 1 } or nil) }
    end
    main.spots:Set(data, "No spots for your level yet. Farm somewhere: Bonanza measures the respawn.")
  end

  layouts[#layouts + 1] = function(w)
    local half = floor((w - 24) / 2)
    main.gold:ClearAllPoints()
    main.gold:SetPoint("TOPLEFT", 12, TOP - 36)
    main.gold:SetWidth(half)
    main.xp:ClearAllPoints()
    main.xp:SetPoint("TOPLEFT", 12 + half, TOP - 36)
    main.xp:SetWidth(half)
    main.track:ClearAllPoints()
    main.track:SetPoint("TOPLEFT", 14, TOP - 84)
    main.track:SetWidth(w - 28)
    main.trackW = w - 28
    main.kills:ClearAllPoints()
    main.kills:SetPoint("TOPLEFT", 14, TOP - 92)
    main.level2:ClearAllPoints()
    main.level2:SetPoint("TOP", win, "TOP", 0, TOP - 92)
    main.clock:ClearAllPoints()
    main.clock:SetPoint("TOPRIGHT", -14, TOP - 92)
  end
end

-- the per-second part: spot, rates, the bar, the line under it, the buttons
local function refreshMain()
  local s = Farm.session()
  local r = Farm.Rates(s)
  local _, spot = Farm.CurrentSpot()
  local _, map, zone, sub = Farm.whereAmI()
  if (not zone or zone == "") and map and C_Map and C_Map.GetMapInfo then
    local info = C_Map.GetMapInfo(map)
    zone = info and info.name or ""
  end
  local name = spot and (spot.sub ~= nil and spot.sub ~= "" and spot.sub or Farm.SpotMobTitle(spot))
  main.spot:SetText(name or (sub ~= "" and sub) or zone or "")
  local lo, hi
  if spot then lo, hi = Farm.SpotLevels(spot) end
  main.level:SetText(lo and ("lvl " .. (lo == hi and lo or (lo .. "-" .. hi))) or (name and zone or ""))
  main.badge:Set(Farm.Respawn(spot))
  main.gold.value:SetText(r.gph and UI:Coins(r.gph, 14) or (MUTED .. "-|r"))
  main.xp.value:SetText(r.xph and (VIOLET .. num(r.xph) .. "|r") or (MUTED .. "-|r"))
  local xp, xpMax = UnitXP("player") or 0, UnitXPMax("player") or 0
  local pct = xpMax > 0 and min(1, xp / xpMax) or 0
  main.fill:SetWidth(max(1, (main.trackW or 200) * pct))
  main.fill:SetShown(pct > 0)
  local toNext = r.xph and r.xph > 0 and xpMax > xp and (xpMax - xp) / r.xph * 3600
  main.kills.value:SetText(r.kph and num(r.kph) or "-")
  main.level2.value:SetText(toNext and hm(toNext) or (floor(pct * 100) .. " %"))
  local on = s.running == true
  main.clock.value:SetText((on and GREEN or MUTED) .. hm(s.active) .. "|r")
  main.clock.icon:SetVertexColor((on and { 0.373, 0.827, 0.604 } or THEME.muted)[1],
    (on and { 0.373, 0.827, 0.604 } or THEME.muted)[2], (on and { 0.373, 0.827, 0.604 } or THEME.muted)[3], 1)
  main.play:Set(on)
  main.lootValue:SetText(r.gold > 0 and UI:Coins(r.gold, 12) or (MUTED .. "-|r"))
end

---------------------------------------------------------------------------
-- The loot window: what the session brought, as a bag (item icons with counts, value on hover),
-- or the mobs by XP. Opens from the loot button of the full window.
---------------------------------------------------------------------------

local CELL, GAP = 36, 5

-- A resize grip at the bottom right; the size is kept in cfg[key].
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
end

local function buildLoot()
  local cfg = Farm.db().settings
  lootWin = UI:CreateWindow({ name = "BonanzaLootWindow", title = "Loot", addon = "Bonanza", compact = 38,
    width = 300, height = 300, theme = THEME, accent = THEME.accent, db = cfg, posKey = "lootPos",
    onHide = function() if lootWin and not lootWin.withMain then cfg.lootOpen = nil end end })
  if not cfg.lootPos then
    lootWin:ClearAllPoints()
    lootWin:SetPoint("TOPLEFT", win, "TOPRIGHT", 8, 0)
  end
  -- loot or mobs: two symbols, the open one in the accent colour
  local kinds = {}
  for i, k in ipairs({ { "loot", "Loot", "bag" }, { "mobs", "Mobs", "skull" } }) do
    local b = CreateFrame("Button", nil, lootWin)
    b:SetPoint("TOPLEFT", 14 + (i - 1) * 60, TOP - 4)
    b:SetSize(54, 16)
    b.icon = artIcon(b, k[3], 14)
    b.icon:SetPoint("LEFT")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", b.icon, "RIGHT", 4, 0)
    b.text:SetText(k[2])
    b:SetScript("OnClick", function() cfg.list = k[1] refreshLoot() end)
    kinds[k[1]] = b
  end
  local info = text(lootWin, "GameFontDisableSmall", 130, TOP - 6, -14, "RIGHT")
  separator(lootWin, TOP - 26)

  -- the bag: a grid of item buttons
  local grid = CreateFrame("Frame", nil, lootWin)
  grid:SetPoint("TOPLEFT", 12, TOP - 34)
  grid:SetPoint("BOTTOMRIGHT", -12, 30)
  grid.cells, grid.offset, grid.data = {}, 0, {}
  local function cell(i)
    local c = grid.cells[i]
    if c then return c end
    c = CreateFrame("Button", nil, grid, "BackdropTemplate")
    c:SetSize(CELL, CELL)
    c:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    c:SetBackdropColor(0, 0, 0, 0.5)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetPoint("TOPLEFT", 2, -2)
    c.icon:SetPoint("BOTTOMRIGHT", -2, 2)
    c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    c.count = c:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    c.count:SetPoint("BOTTOMRIGHT", -2, 2)
    c:SetScript("OnEnter", function(self)
      local d = self.item
      if not d then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      lootTooltip(GameTooltip, d)
      GameTooltip:AddLine(("Bonanza: %d looted, worth %s"):format(d.n, d.value and money(d.total) or "?"), 1, 1, 1)
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    c:SetScript("OnClick", function(self)
      if self.item and IsModifiedClick and IsModifiedClick("CHATLINK") and ChatEdit_InsertLink then
        local _, link = C_Item.GetItemInfo(self.item.id)
        if link then ChatEdit_InsertLink(link) end
      end
    end)
    grid.cells[i] = c
    return c
  end
  local function cols() return max(1, floor(((grid:GetWidth() or 276) + GAP) / (CELL + GAP))) end
  local function rows() return max(1, floor(((grid:GetHeight() or 200) + GAP) / (CELL + GAP))) end
  function grid:Draw()
    local nc, nr = cols(), rows()
    local shown = nc * nr
    -- centred in the width
    local used = nc * CELL + (nc - 1) * GAP
    local x0 = floor(((self:GetWidth() or used) - used) / 2)
    for i = 1, shown do
      local c = cell(i)
      local d = self.data[i + self.offset * nc]
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", x0 + ((i - 1) % nc) * (CELL + GAP), -floor((i - 1) / nc) * (CELL + GAP))
      c.item = d
      if d then
        c.icon:SetTexture(d.icon or 134400)
        c.count:SetText(d.n > 1 and d.n or "")
        local q = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d.q or 1]
        if q then c:SetBackdropBorderColor(q.r, q.g, q.b, (d.q or 1) >= 2 and 1 or 0.5)
        else c:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1) end
        c:Show()
      else
        c:Hide()
      end
    end
    for i = shown + 1, #self.cells do self.cells[i]:Hide() end
  end
  grid:EnableMouseWheel(true)
  grid:SetScript("OnMouseWheel", function(self, delta)
    local nc = cols()
    local maxOff = max(0, math.ceil(#self.data / nc) - rows())
    self.offset = max(0, min(self.offset - delta, maxOff))
    self:Draw()
  end)
  grid:SetScript("OnSizeChanged", function(self) self:Draw() end)
  grid.empty = grid:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  grid.empty:SetPoint("TOPLEFT", 4, -20)
  grid.empty:SetPoint("TOPRIGHT", -4, -20)
  -- the mobs: a list
  local mobs = makeList(lootWin, TOP - 32, nil, mobTooltip)
  mobs:SetPoint("BOTTOMRIGHT", 0, 30)
  local foot = text(lootWin, "GameFontDisableSmall", 14, 0, -14)
  foot:ClearAllPoints()
  foot:SetPoint("BOTTOMLEFT", 14, 12)
  foot:SetPoint("BOTTOMRIGHT", -24, 12)

  refreshLoot = function()
    if not lootWin:IsShown() then return end
    local s = Farm.session()
    local r = Farm.Rates(s)
    local c = THEME.accent
    local kind = cfg.list == "mobs" and "mobs" or "loot"
    for k, b in pairs(kinds) do
      local col = k == kind and c or THEME.muted
      b.text:SetTextColor(col[1], col[2], col[3])
      b.icon:SetVertexColor(col[1], col[2], col[3], 1)
    end
    grid:SetShown(kind == "loot")
    mobs:SetShown(kind == "mobs")
    local on = s.running == true
    if kind == "mobs" then
      info:SetText(("%d kills · %s XP"):format(s.kills or 0, num(s.xp)))
      mobs:Set(mobRows(s.mobs), on and "Kill something: the mobs and their XP show up here."
        or "Press Start to count gold, XP, loot and kills.")
      foot:SetText("")
    else
      local data = {}
      for _, d in ipairs(lootRows(s.items)) do
        local _, q = itemInfo(d.id)
        data[#data + 1] = { id = d.id, icon = d.icon, n = s.items[d.id] or 1, q = q, total = d.total, value = d.total > 0,
          src = d.src }
      end
      grid.data = data
      grid.offset = min(grid.offset, max(0, math.ceil(#data / cols()) - rows()))
      grid.empty:SetText(#data == 0 and (on and "Loot something: the items show up here."
        or "Press Start to count gold, XP, loot and kills.") or "")
      grid:Draw()
      info:SetText(r.gold > 0 and ("total " .. money(r.gold, true)) or "")
      foot:SetText(r.gold > 0 and ("coins " .. money(r.copper, true) .. "   items " .. money(r.items, true)) or "")
    end
  end
  lootWin:HookScript("OnShow", function() cfg.lootOpen = true refreshLoot() end)
  addGrip(lootWin, 240, 200, 520, 640, "lootSize", function() grid:Draw() end)
  local size = cfg.lootSize
  if type(size) == "table" and tonumber(size[1]) and tonumber(size[2]) then
    lootWin:SetSize(max(240, min(520, size[1])), max(200, min(640, size[2])))
  end
  lootWin:Hide()
end

function FarmUI.ToggleLoot()
  if not win then FarmUI.Toggle("main") end
  if not win then return end
  if not lootWin then buildLoot() end
  lootWin:SetShown(not lootWin:IsShown())
end

local function refreshAll()
  pcall(refreshMain)
  if main.refreshSpots then pcall(main.refreshSpots) end
  if refreshLoot then pcall(refreshLoot) end
end

local function build()
  UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not (UI and UI.Art) then return nil end
  local cfg = Farm.db().settings
  -- the player's style (Bonanza options > Appearance) recolours the farm window too
  UI:ApplyStyle(THEME, BonanzaSettings and BonanzaSettings.style, UI:Look(BonanzaSettings))
  win = UI:CreateWindow({ title = "Bonanza", addon = "Bonanza", compact = 38, width = W,
    height = H, theme = THEME, accent = THEME.accent, db = cfg, posKey = "farmPos",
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
  local gear = UI:RoundButton(win, "gear", 22, "Settings", "Opens the Bonanza menu.", function() FarmUI.OpenMenu() end)
  gear:SetPoint("RIGHT", collapse, "LEFT", -8, 0)
  buildMain()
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
    pcall(refreshMain)
    if refreshLoot and lootWin and lootWin:IsShown() then pcall(refreshLoot) end
  end)
  -- the loot window follows the full window: closed with it, open again with it
  win:HookScript("OnShow", function()
    pcall(refreshAll)
    if cfg.lootOpen and not (lootWin and lootWin:IsShown()) then FarmUI.ToggleLoot() end
  end)
  win:HookScript("OnHide", function()
    if lootWin and lootWin:IsShown() then
      lootWin.withMain = true
      lootWin:Hide()
      lootWin.withMain = nil
    end
  end)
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
    if tab == "loot" then FarmUI.ToggleLoot() end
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
