-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The farm window (/bz, right-click on the minimap button): three tabs.
-- * Session: like MoneyLooter, the gold and items of this farming session with gold, XP and
--   kills per hour, and the loot list by value. Plus the spot you are at and its respawn.
-- * Spots: farm spots for your level, from your own measurements, other Bonanza players'
--   (sharing on) and the starting list. Hyperspawns first. A click sets a map pin.
-- * Settings: sharing, the hyperspawn limit, how items are valued, chat messages.

local _, ns = ...
local Farm, Share = ns.Farm, ns.Share
local floor, max, min = math.floor, math.max, math.min
local tsort = table.sort

local FarmUI = {}
ns.FarmUI = FarmUI

local ACCENT = { 0.929, 0.737, 0.349, 1 } -- the gold of the Bonanza logo
local W, H = 640, 430
local ROW_H = 18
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
-- a simple scroll list: fixed rows, mouse wheel
---------------------------------------------------------------------------

local function makeList(parent, x, y, width, rows, columns, onClick)
  local list = CreateFrame("Frame", nil, parent)
  list:SetPoint("TOPLEFT", x, y)
  list:SetSize(width, rows * ROW_H + 20)
  list.offset, list.data, list.rows = 0, {}, {}
  -- header
  local cx = 0
  for _, col in ipairs(columns) do
    local h = list:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("TOPLEFT", cx + 4, 0)
    h:SetWidth(col.w - 8)
    h:SetJustifyH(col.right and "RIGHT" or "LEFT")
    h:SetText(col.title)
    cx = cx + col.w
  end
  for i = 1, rows do
    local r = CreateFrame("Button", nil, list)
    r:SetPoint("TOPLEFT", 0, -16 - (i - 1) * ROW_H)
    r:SetSize(width, ROW_H)
    local bg = r:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0)
    r.bg = bg
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 0.12)
    r.cells = {}
    cx = 0
    for c, col in ipairs(columns) do
      local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", cx + 4 + (col.icon and 18 or 0), 0)
      fs:SetWidth(col.w - 8 - (col.icon and 18 or 0))
      fs:SetJustifyH(col.right and "RIGHT" or "LEFT")
      fs:SetWordWrap(false)
      r.cells[c] = fs
      if col.icon then
        local ic = r:CreateTexture(nil, "ARTWORK")
        ic:SetSize(15, 15)
        ic:SetPoint("LEFT", cx + 3, 0)
        r.icon = ic
      end
      cx = cx + col.w
    end
    r:SetScript("OnClick", function(self)
      if self.item and onClick then onClick(self.item) end
    end)
    r:SetScript("OnEnter", function(self)
      if self.item and list.tooltip and GameTooltip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        list.tooltip(GameTooltip, self.item)
        GameTooltip:Show()
      end
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    list.rows[i] = r
  end
  local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  empty:SetPoint("TOP", 0, -40)
  empty:SetWidth(width - 40)
  list.empty = empty
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta)
    self.offset = max(0, min(self.offset - delta * 3, max(0, #self.data - rows)))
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
        for c, fs in ipairs(r.cells) do fs:SetText(item.cells[c] or "") end
        if r.icon then r.icon:SetTexture(item.icon); r.icon:SetShown(item.icon ~= nil) end
        r.bg:SetColorTexture(item.hl and ACCENT[1] or 1, item.hl and ACCENT[2] or 1, item.hl and ACCENT[3] or 1,
          item.hl and 0.10 or ((i % 2 == 0) and 0.03 or 0))
        r:Show()
      else
        r:Hide()
      end
    end
  end
  return list
end

---------------------------------------------------------------------------
-- Session tab
---------------------------------------------------------------------------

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

local function buildSession(page)
  local stats = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  stats:SetPoint("TOPLEFT", 16, -8)
  stats:SetWidth(220)
  stats:SetJustifyH("LEFT")
  stats:SetJustifyV("TOP")
  stats:SetSpacing(4)

  local list = makeList(page, 250, -8, 374, 15, {
    { title = "Loot (most valuable first)", w = 214, icon = true },
    { title = "Count", w = 50, right = true },
    { title = "Value", w = 110, right = true },
  })
  list.tooltip = function(tip, item)
    if item.id and tip.SetItemByID then tip:SetItemByID(item.id) end
    if item.src then tip:AddLine(item.src, 0.6, 0.8, 1) end
  end

  local pause = win.Button(page, "Pause", 80, function()
    Farm.SetPaused(not Farm.session().paused)
  end, "Stops counting time, gold and XP for this session until you press it again.")
  pause:SetPoint("BOTTOMLEFT", 16, 8)
  local reset = win.Button(page, "New session", 100, function()
    Farm.ResetSession()
  end, "Starts a new farming session. Spots keep what they measured.")
  reset:SetPoint("LEFT", pause, "RIGHT", 8, 0)

  page.refresh = function()
    local s = Farm.session()
    local r = Farm.Rates(s)
    local key, spot = Farm.CurrentSpot()
    local lines = {
      ("|cffaaaaaaFarming time|r  %s%s"):format(hm(s.active), s.paused and "  |cffff8040paused|r" or ""),
      ("|cffaaaaaaCoins looted|r  %s"):format(money(r.copper)),
      ("|cffaaaaaaItems|r  %s"):format(money(r.items)),
      ("   |cff808080auction %s, vendor %s|r"):format(money(r.ah, true), money(r.vendor, true)),
      ("|cffaaaaaaTotal|r  %s"):format(money(r.gold)),
      " ",
      ("|cffaaaaaaGold per hour|r  %s"):format(r.gph and money(r.gph) or "-"),
      ("|cffaaaaaaXP per hour|r  %s"):format(r.xph and num(r.xph) or "-"),
      ("|cffaaaaaaKills|r  %d%s"):format(r.kills, r.kph and ("  (%s/h)"):format(num(r.kph)) or ""),
      " ",
      "|cffaaaaaaHere|r  " .. (spot and Farm.SpotName(spot, key) or "-"),
    }
    if spot then
      local resp, n = Farm.Respawn(spot)
      lines[#lines + 1] = ("|cffaaaaaaRespawn|r  %s  |cff808080(%d samples)|r"):format(respawnText(resp, n), n)
      local sr = Farm.Rates(spot)
      if sr.gph then
        lines[#lines + 1] = ("|cffaaaaaaThis spot|r  %s/h, %s XP/h"):format(money(sr.gph, true), num(sr.xph))
      end
    end
    if r.missing > 0 then lines[#lines + 1] = ("|cff808080%d items not priced yet|r"):format(r.missing) end
    stats:SetText(table.concat(lines, "\n"))
    pause:SetText(s.paused and "Resume" or "Pause")

    local data, best = {}, 0
    for id, n in pairs(s.items) do
      local v, src = Farm.ItemPrice(id)
      local name, q, tex = itemInfo(id)
      local total = (v or 0) * n
      best = max(best, total)
      data[#data + 1] = { id = id, total = total, icon = tex,
        src = src == "ah" and "Valued at the auction price" or (src and "Valued at the vendor price" or nil),
        cells = { qualityColor(q) .. (name or ("item " .. id)) .. "|r", tostring(n), v and money(total, true) or "?" } }
    end
    tsort(data, function(a, b)
      if a.total ~= b.total then return a.total > b.total end
      return a.id < b.id
    end)
    for i, d in ipairs(data) do d.hl = i <= 3 and d.total > 0 and d.total >= best * 0.25 end
    list:Set(data, "Loot something: coins and items show up here.")
  end
end

---------------------------------------------------------------------------
-- Spots tab
---------------------------------------------------------------------------

local SOURCE_TEXT = { own = "|cff7fbf3fyou|r", shared = "|cffa98bffplayers|r", list = "|cff808080list|r" }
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

local function buildSpots(page)
  local view = { sortBy = "respawn", all = false }
  local cfg = Farm.db().settings
  view.sortBy = cfg.spotSort or "respawn"
  local title = page:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  title:SetPoint("TOPLEFT", 16, -6)
  local list = makeList(page, 12, -28, 616, 15, {
    { title = "Spot", w = 250 },
    { title = "Levels", w = 60, right = true },
    { title = "Respawn", w = 96, right = true },
    { title = "Gold/h", w = 74, right = true },
    { title = "XP/h", w = 64, right = true },
    { title = "Source", w = 72, right = true },
  }, setWaypoint)
  list.tooltip = function(tip, item)
    local s = item.spot
    tip:AddLine(s.name)
    if s.mob then tip:AddLine(s.mob, 1, 1, 1) end
    if s.n and s.n > 0 then tip:AddLine(("Respawn from %d samples"):format(s.n), 0.8, 0.8, 0.8) end
    if s.hours then tip:AddLine(("You farmed here %s"):format(hm(s.hours * 3600)), 0.8, 0.8, 0.8) end
    if s.players then tip:AddLine(("Measured by %d player%s"):format(s.players, s.players == 1 and "" or "s"), 0.66, 0.55, 1) end
    if s.status then tip:AddLine(STATUS_TEXT[s.status] or s.status, 0.8, 0.8, 0.8) end
    if s.note then tip:AddLine(s.note, 1, 0.82, 0, true) end
    if s.x then tip:AddLine("Click: map pin", 0.6, 0.8, 1) end
  end
  win.Dropdown(page, 330, -2, "", 130, { { "respawn", "Fastest respawn" }, { "gold", "Gold per hour" },
    { "xp", "XP per hour" } }, function() return view.sortBy end,
    function(v) view.sortBy = v; cfg.spotSort = v end, "How the spots are sorted.")
  win.Check(page, 500, -6, "All levels", "Shows every spot, not only those for your level.",
    function() return view.all end, function(v) view.all = v end)

  page.refresh = function()
    local level = UnitLevel("player") or 1
    local rows = FarmUI.SpotsFor(level, 3, view.sortBy, view.all)
    title:SetText(view.all and "All farm spots" or ("Farm spots for level %d"):format(level))
    local data = {}
    for _, s in ipairs(rows) do
      local lv = s.lo and (s.lo == s.hi and tostring(s.lo) or (s.lo .. "-" .. (s.hi or s.lo))) or "-"
      local resp = respawnText(s.resp, s.n)
      if not s.resp and s.status then
        resp = ({ confirmed = "|cff5fd39afast|r", reported = "|cff5fd39afast?|r", quest = "|cffa98bffquest|r",
          slowed = "|cffff8040slowed|r" })[s.status] or "|cff808080?|r"
      end
      data[#data + 1] = { spot = s, hl = Farm.IsHyper(s.resp, s.n), cells = {
        s.name, lv, resp, s.gph and money(s.gph, true) or "-", s.xph and num(s.xph) or "-",
        SOURCE_TEXT[s.source] .. (s.players and s.source == "own" and " |cffa98bff+" .. s.players .. "|r" or ""),
      } }
    end
    list:Set(data, "No spots for your level yet. Farm somewhere: Bonanza measures the respawn and gold per hour.")
  end
end

---------------------------------------------------------------------------
-- Settings tab
---------------------------------------------------------------------------

local function buildSettings(page)
  win.Check(page, 16, -10, "Share spots with other Bonanza players",
    "Sends what Bonanza measured at your spots (respawn, gold and XP per hour, levels, position) over a hidden addon "
      .. "channel and receives theirs. Nothing about your gold, items or character.",
    function() return Share.Enabled() end, function(v) Share.Set(v) end)
  local online = page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  online:SetPoint("TOPLEFT", 44, -36)
  win.Check(page, 16, -60, "Chat message on a hyperspawn",
    "Prints a line when the spot you are at turns out to be a hyperspawn.",
    function() return Farm.Setting("announce", true) end, function(v) Farm.SetSetting("announce", v) end)
  win.Slider(page, 16, -96, "Hyperspawn up to", 15, 120, 5, function() return Farm.Setting("hyperSec", Farm.HYPER_SEC) end,
    function(v) Farm.SetSetting("hyperSec", v) end,
    "A spot counts as a hyperspawn when its median respawn is at most this long (3 samples or more).", 200,
    function(v) return v .. " s" end)
  win.Dropdown(page, 16, -146, "Value items at", 200, { { "ah", "Auction price, else vendor" }, { "vendor", "Vendor price" } },
    function() return Farm.Setting("valueAt", "ah") end, function(v) Farm.SetSetting("valueAt", v) end,
    "Auction prices come from Auctionator or VendorFloor. Gear and bound items always count at the vendor price.")
  local note = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  note:SetPoint("TOPLEFT", 16, -220)
  note:SetWidth(600)
  note:SetJustifyH("LEFT")
  note:SetSpacing(3)
  note:SetText("|cffaaaaaaHow Bonanza measures|r\n"
    .. "Respawn: when a mob of a kind that died at the spot shows up again, the time between is one sample. "
    .. "The mob's spawn time comes from the game where it can, else the moment its nameplate first shows (turn "
    .. "enemy nameplates on). Farming time only counts while you kill, loot or fight, so breaks do not lower "
    .. "gold and XP per hour. XP from quest rewards is left out.\n\n"
    .. "|cffaaaaaaThe leveling run|r (time per level, deaths, dungeons, the export for the web viewer) is in the "
    .. "settings window: left-click on the minimap button or /trail options.")
  page.refresh = function()
    if Share.Enabled() then
      online:SetText(("%d Bonanza player%s heard in the last 35 minutes"):format(Share.Online(),
        Share.Online() == 1 and "" or "s"))
    else
      online:SetText("Off: only your own measurements and the starting list.")
    end
  end
end

---------------------------------------------------------------------------
-- the window
---------------------------------------------------------------------------

local function selectTab(name)
  current = name
  for n, p in pairs(pages) do p:SetShown(n == name) end
  for n, t in pairs(tabs) do
    local on = n == name
    t.text:SetTextColor(on and ACCENT[1] or 0.7, on and ACCENT[2] or 0.7, on and ACCENT[3] or 0.7)
    t.line:SetShown(on)
  end
  Farm.db().settings.tab = name
  if pages[name].refresh then pcall(pages[name].refresh) end
end

local function build()
  local UI = LibStub and LibStub("BencepoUI-1.0", true)
  if not UI then return nil end
  local cfg = Farm.db().settings
  win = UI:CreateWindow({ name = "BonanzaFarmWindow", title = "Bonanza", subtitle = "farming",
    width = W, height = H, accent = ACCENT, db = cfg, posKey = "farmPos", bugUrl = ns.BUG_URL,
    hint = "drag to move", onShow = function() Share.AskOnce() end })
  tabs, pages = {}, {}
  local tx = 16
  for _, t in ipairs({ { "session", "Session" }, { "spots", "Spots" }, { "settings", "Settings" } }) do
    local b = CreateFrame("Button", nil, win)
    b:SetPoint("TOPLEFT", tx, -40)
    b:SetSize(90, 22)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.text:SetPoint("CENTER")
    b.text:SetText(t[2])
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetPoint("BOTTOMLEFT", 8, 0)
    b.line:SetPoint("BOTTOMRIGHT", -8, 0)
    b.line:SetHeight(2)
    b.line:SetColorTexture(ACCENT[1], ACCENT[2], ACCENT[3], 1)
    b:SetScript("OnClick", function() selectTab(t[1]) end)
    tabs[t[1]] = b
    tx = tx + 94
    local p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 0, -68)
    p:SetPoint("BOTTOMRIGHT", 0, 32)
    p:Hide()
    -- a page takes the window's controls (BencepoUI methods called with the page as self)
    p.T = win.T
    p.OnRefresh = function(_, fn) win:OnRefresh(fn) end
    p.Refresh = function() win:Refresh() end
    p:SetScript("OnHide", function(f) if f.list then f.list:Hide() end end)
    pages[t[1]] = p
  end
  buildSession(pages.session)
  buildSpots(pages.spots)
  buildSettings(pages.settings)
  win:OnRefresh(function() if current and pages[current].refresh then pcall(pages[current].refresh) end end)
  -- live numbers while open
  local acc = 0
  win:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 1 then return end
    acc = 0
    if current == "session" or current == "settings" then pcall(pages[current].refresh) end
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
  if win and win:IsShown() and current and pages[current].refresh then pcall(pages[current].refresh) end
end

Farm.onChange = FarmUI.Refresh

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
