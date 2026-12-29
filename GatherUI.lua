-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- The gathering view of the Spots window (the third entry of the switch at its top left):
-- * the zones with herbs, ore or skinning your skill can take, by your gold per hour there;
-- * a zone as a route: an own simple sketch from the node positions, a round through them, the
--   next node filled, gathered ones dimmed, the player as an arrow.
-- The data is Gather.lua's (own, other players', QuestieDB's). Nothing runs while it is hidden.

local _, ns = ...
local L = ns.L
local Farm, Gather, FarmUI = ns.Farm, ns.Gather, ns.FarmUI
local floor, max, min, sqrt, ceil = math.floor, math.max, math.min, math.sqrt, math.ceil
local tsort = table.sort

local GatherUI = {}
ns.GatherUI = GatherUI

local HERB, ORE, SKIN = Gather.HERB, Gather.ORE, Gather.SKIN
local KINDS = { HERB, ORE, SKIN }
local ICON = "Interface\\AddOns\\Bonanza\\Icons\\"
local KIND_ICON = { [HERB] = ICON .. "herb", [ORE] = ICON .. "ore", [SKIN] = ICON .. "skin" }
local KIND_NAME = { [HERB] = L["Herbalism"], [ORE] = L["Mining"], [SKIN] = L["Skinning"] }
GatherUI.KIND_ICON = KIND_ICON
local ASPECT = 2 / 3
local PAD = 16               -- free room around the route in the sketch
local DASH, GAP, DASHES = 4, 4, 500

local kit = FarmUI.kit
local THEME = kit.THEME

local function nodesText(n)
  return (n == 1 and L["%d node"] or L["%d nodes"]):format(n)
end
GatherUI.nodesText = nodesText

local function ago(sec)
  sec = max(0, sec)
  if sec < 3600 then return (L["%d min"]):format(max(1, floor(sec / 60))) end
  if sec < 86400 then return (L["%d h"]):format(floor(sec / 3600)) end
  local d = floor(sec / 86400)
  return (d == 1 and L["%d day"] or L["%d days"]):format(d)
end

-- The kinds of the learned professions; all three while the game tells none.
function GatherUI.Kinds()
  local out = {}
  for _, k in ipairs(KINDS) do
    if Gather.Skill(k) then out[#out + 1] = k end
  end
  if #out == 0 then return { HERB, ORE, SKIN } end
  return out
end

-- never cut: the wanted size, then smaller while the text is wider than its room
local function fit(fs, size, room)
  kit.sizeFont(fs, size)
  room = room or fs:GetWidth() or 0
  if room <= 0 then return end
  while size > 7 and ((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth()) or fs:GetStringWidth() or 0) > room do
    size = size - 1
    kit.sizeFont(fs, size)
  end
end

local function fontString(parent, template, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

-- The node types of a list of entries, the highest skill first, then the most nodes:
-- { name, n }.
function GatherUI.Types(list)
  local by, out = {}, {}
  for _, e in ipairs(list) do
    local key = (e.k == SKIN and e.id) or Gather.TypeKey(e.id) or (e.own and e.own.name) or 0
    local t = by[key]
    if not t then
      t = { n = 0, skill = Gather.RequiredSkill(e.own or e) or 0, key = key }
      by[key] = t
      out[#out + 1] = t
    end
    t.n = t.n + 1
    if not t.node or (e.own and e.own.name) then t.node = e.own or e end
  end
  for _, t in ipairs(out) do t.name = Gather.NodeName(t.node) end
  tsort(out, function(a, b)
    if a.skill ~= b.skill then return a.skill > b.skill end
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  return out
end

local function counts(list)
  local others, q = 0, 0
  for _, e in ipairs(list) do
    if e.q then q = q + 1 elseif not e.own and e.others > 0 then others = others + 1 end
  end
  return others, q
end

local function currentMap()
  local _, map, _, _, x, y = Farm.whereAmI()
  return map, x, y
end

---------------------------------------------------------------------------
-- the route: order, what is done, what is next
---------------------------------------------------------------------------

local function nodeKey(e) return ("%d:%d:%.1f:%.1f"):format(e.k, e.id or 0, e.x, e.y) end

local function isDone(route, e)
  for _, d in ipairs(route.done) do
    if Gather.Same(d, e) then return true end
  end
  return false
end

-- The first node not done after index i, round; when all are done a new round starts.
local function after(route, i)
  local n = #route.list
  if n == 0 then return nil end
  for step = 1, n do
    local j = (i + step - 1) % n + 1
    if not isDone(route, route.list[j]) then return j end
  end
  route.done = {}
  return i % n + 1
end

-- Builds or updates a route { map, kind, list, done, next }. The order is kept while the nodes
-- stay the same.
function GatherUI.BuildRoute(route, map, kind, skill, px, py)
  if not route or route.map ~= map or route.kind ~= kind then route = { map = map, kind = kind, done = {}, list = {} } end
  local entries = Gather.Fitting(map, kind, skill)
  local keys = {}
  for i, e in ipairs(entries) do keys[i] = nodeKey(e) end
  tsort(keys)
  local sig = table.concat(keys, " ")
  if sig == route.sig then
    local by = {}
    for _, e in ipairs(entries) do by[nodeKey(e)] = e end
    for i, e in ipairs(route.list) do route.list[i] = by[nodeKey(e)] or e end
    return route
  end
  local first, nextNode = route.list[1], route.next and route.list[route.next]
  route.sig = sig
  route.list = Gather.Route(entries, first and first.x or px, first and first.y or py)
  route.next = nil
  for i, e in ipairs(route.list) do
    if nextNode and Gather.Same(e, nextNode) and not isDone(route, e) then route.next = i break end
  end
  if not route.next and #route.list > 0 then route.next = after(route, #route.list) end
  return route
end

-- A gather at node: it is done for this round and the route goes on behind it.
function GatherUI.Gathered(route, map, node)
  if not route or route.map ~= map or route.kind ~= node.k then return false end
  for i, e in ipairs(route.list) do
    if Gather.Same(e, node) then
      route.done[#route.done + 1] = { k = e.k, id = e.id, x = e.x, y = e.y }
      route.next = after(route, i)
      return true
    end
  end
  return false
end

-- Skip the next node: done for this round.
function GatherUI.Skip(route)
  local e = route and route.next and route.list[route.next]
  if not e then return end
  route.done[#route.done + 1] = { k = e.k, id = e.id, x = e.x, y = e.y }
  route.next = after(route, route.next)
end

---------------------------------------------------------------------------
-- the view
---------------------------------------------------------------------------

-- win: the Spots window; o.refresh: refreshes the whole window.
function GatherUI.Attach(win, o)
  local UI = kit.UI()
  local cfg = Farm.db().settings
  local view = {}
  local zone         -- the map whose route shows, nil: the zone list
  local route

  local panel = CreateFrame("Frame", nil, win)
  panel:Hide()

  local function kindNow()
    local kinds = GatherUI.Kinds()
    for _, k in ipairs(kinds) do
      if k == cfg.gatherKind then return k, kinds end
    end
    return kinds[1], kinds
  end

  local kinds = kit.segmented(panel, { { HERB, "0", KIND_ICON[HERB] }, { ORE, "0", KIND_ICON[ORE] },
    { SKIN, "0", KIND_ICON[SKIN] } }, function() return (kindNow()) end,
    function(k) cfg.gatherKind = k o.refresh() end, { KIND_NAME[HERB], KIND_NAME[ORE], KIND_NAME[SKIN] })

  local line = panel:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", 0, -36)
  line:SetPoint("TOPRIGHT", 0, -36)

  local hint = fontString(win, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 12)
  hint:SetPoint("BOTTOMRIGHT", -110, 12)
  hint:Hide()

  ------------------------------------------------ the zone list
  local zones = CreateFrame("Frame", nil, panel)
  zones:SetAllPoints()
  local headZone, headNodes, headGold = fontString(zones, "GameFontDisableSmall"),
    fontString(zones, "GameFontDisableSmall", "CENTER"), fontString(zones, "GameFontDisableSmall", "RIGHT")
  headZone:SetPoint("TOPLEFT", 14, -43)
  headZone:SetText(L["ZONE"])
  headNodes:SetText(L["NODES"])
  headGold:SetText(L["GOLD/H"])
  local body = CreateFrame("Frame", nil, zones)
  body:SetPoint("TOPLEFT", 0, -58)
  body:SetPoint("BOTTOMRIGHT", 0, 0)
  body.rows, body.data, body.offset = {}, {}, 0
  local empty = body:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  empty:SetPoint("TOPLEFT", 16, -16)
  empty:SetPoint("TOPRIGHT", -16, -16)
  empty:SetWordWrap(true)

  local function rowH() return kit.textSize() * 2 + 10 end
  local function nodesW() return floor(52 * max(12, kit.textSize()) / 13 + 0.5) end
  local function goldW() return floor(96 * max(12, kit.textSize()) / 13 + 0.5) end
  local function visible() return max(1, floor((body:GetHeight() or 200) / rowH())) end

  local function zoneTip(tip, z)
    local kind = kindNow()
    local skill = Gather.Skill(kind)
    local list = Gather.Fitting(z.map, kind, skill)
    tip:AddLine(z.name)
    tip:AddDoubleLine(KIND_NAME[kind], skill or "-", 1, 1, 1, 1, 1, 1)
    for i, t in ipairs(GatherUI.Types(list)) do
      if i > 8 then break end
      tip:AddDoubleLine(t.name, nodesText(t.n), 1, 1, 1, 1, 1, 1)
    end
    local rec = Gather.db().zones[z.map]
    rec = rec and rec.k[kind]
    if rec and (rec.t or 0) > 0 then
      tip:AddDoubleLine(L["Gathered here"], (L["%d min"]):format(max(1, floor(rec.t / 60))), 1, 1, 1, 1, 1, 1)
    end
    local others, q = counts(list)
    if others > 0 then tip:AddDoubleLine(L["From other players"], nodesText(others), 0.66, 0.55, 1, 0.66, 0.55, 1) end
    if q > 0 then tip:AddDoubleLine(L["From other addons"], nodesText(q), 0.6, 0.6, 0.6, 0.6, 0.6, 0.6) end
    tip:AddLine(L["Click: route"], 0.6, 0.8, 1)
  end

  local function row(i)
    local r = body.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, body)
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
    r.name = fontString(r)
    r.name:SetPoint("TOPLEFT", 14, -5)
    r.sub = fontString(r, "GameFontDisableSmall")
    r.nodes = fontString(r, nil, "CENTER")
    r.gold = fontString(r, nil, "RIGHT")
    r.gold:SetPoint("TOPRIGHT", -12, -5)
    r:SetScript("OnClick", function(self)
      if not self.zone then return end
      zone, route = self.zone.map, nil
      GameTooltip:Hide()
      o.refresh()
    end)
    r:SetScript("OnEnter", function(self)
      if not self.zone then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      zoneTip(GameTooltip, self.zone)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    body.rows[i] = r
    return r
  end

  function body:Draw()
    local size, rh, n = kit.textSize(), rowH(), visible()
    local here = currentMap()
    local kind = kindNow()
    local skill = Gather.Skill(kind)
    local width = win:GetWidth() or 360
    local nw, gw = nodesW(), goldW()
    local room = width - 14 - 12 - nw - gw - 8
    headGold:ClearAllPoints()
    headGold:SetPoint("TOPRIGHT", -12, -43)
    headNodes:ClearAllPoints()
    headNodes:SetPoint("TOPRIGHT", -12 - gw, -43)
    headNodes:SetWidth(nw)
    for i = 1, n do
      local z = self.data[i + self.offset]
      local r = z and row(i) or self.rows[i]
      if r then
        r.zone = z
        r:SetShown(z ~= nil)
      end
      if z then
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rh)
        r:SetPoint("TOPRIGHT", 0, -(i - 1) * rh)
        r:SetHeight(rh)
        r.name:SetWidth(room)
        r.name:SetText(z.name)
        fit(r.name, size, room)
        local names = {}
        for j, t in ipairs(GatherUI.Types(Gather.Fitting(z.map, kind, skill))) do
          if j > 2 then break end
          names[j] = t.name
        end
        r.sub:ClearAllPoints()
        r.sub:SetPoint("TOPLEFT", 14, -(size + 9))
        r.sub:SetWidth(width - 26)
        r.sub:SetText(table.concat(names, " \194\183 "))
        fit(r.sub, size - 2, width - 26)
        r.nodes:ClearAllPoints()
        r.nodes:SetPoint("TOPRIGHT", -12 - gw, -5)
        r.nodes:SetWidth(nw)
        r.nodes:SetText(z.nodes)
        kit.sizeFont(r.nodes, size - 1)
        r.gold:SetWidth(gw)
        r.gold:SetText(z.gph and UI:Coins(z.gph, 10) or (kit.MUTED .. "-|r"))
        fit(r.gold, size - 1, gw)
        r.line:SetShown(i > 1)
        r.bg:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], z.map == here and 0.10 or 0)
        r.mark:SetColorTexture(0.373, 0.827, 0.604, (z.gph and i + self.offset <= 3) and 1 or 0)
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
  end
  body:EnableMouseWheel(true)
  body:SetScript("OnMouseWheel", function(self, delta)
    self.offset = max(0, min(self.offset - delta * 2, max(0, #self.data - visible())))
    self:Draw()
  end)

  ------------------------------------------------ the route
  local routeView = CreateFrame("Frame", nil, panel)
  routeView:SetAllPoints()
  routeView:Hide()

  ---@class BonanzaSketch: Frame, BackdropTemplate
  local map = CreateFrame("Frame", nil, routeView, "BackdropTemplate")
  map:SetPoint("TOPLEFT", 10, -40)
  map:SetPoint("BOTTOMRIGHT", -10, 56)
  map:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  UI:Paint(map, THEME.well, 1)
  map:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  if map.SetClipsChildren then map:SetClipsChildren(true) end
  local grid = {}
  for i = 1, 7 do
    local t = map:CreateTexture(nil, "BORDER")
    t:SetColorTexture(THEME.line[1], THEME.line[2], THEME.line[3], 0.35)
    grid[i] = t
  end
  local lines, dots = {}, {}
  local arrowFrame = CreateFrame("Frame", nil, map)
  arrowFrame:SetAllPoints()
  arrowFrame:SetFrameLevel((map:GetFrameLevel() or 1) + 5)
  local arrow = arrowFrame:CreateTexture(nil, "OVERLAY")
  arrow:SetTexture(ICON .. "arrow")
  arrow:SetSize(15, 15)
  arrow:SetVertexColor(FarmUI.GOLD_RGB[1], FarmUI.GOLD_RGB[2], FarmUI.GOLD_RGB[3], 1)

  local projection -- { w, h, midx, midy, scale }
  local function place(x, y)
    local p = projection
    if not p then return 0, 0 end
    return p.w / 2 + (x - p.midx) * p.scale, p.h / 2 + (y - p.midy) * ASPECT * p.scale
  end

  local function placeArrow()
    local here, x, y = currentMap()
    if not projection or here ~= zone or not x then arrow:Hide() return end
    local px, py = place(x, y)
    if px < 0 or py < 0 or px > projection.w or py > projection.h then arrow:Hide() return end
    arrow:ClearAllPoints()
    arrow:SetPoint("CENTER", map, "TOPLEFT", px, -py)
    local facing = GetPlayerFacing and GetPlayerFacing()
    if type(facing) == "number" and not (issecretvalue and issecretvalue(facing)) then arrow:SetRotation(facing) end
    arrow:Show()
  end
  local age = 0
  map:SetScript("OnUpdate", function(_, dt) -- runs only while the sketch shows
    age = age + dt
    if age < 0.2 then return end
    age = 0
    placeArrow()
  end)

  local function nodeTip(tip, i, e)
    local node = e.own or e
    tip:AddLine(("%d \194\183 %s"):format(i, Gather.NodeName(node)))
    local req = Gather.RequiredSkill(node)
    if req then tip:AddDoubleLine(L["Skill needed"], req, 1, 1, 1, 1, 1, 1) end
    if e.own then
      local n = e.own.n or 1
      tip:AddDoubleLine(L["Gathered"], (n == 1 and L["%d time"] or L["%d times"]):format(n), 1, 1, 1, 1, 1, 1)
      local back = Gather.BackWithin(e.own)
      if back then
        tip:AddDoubleLine(L["Back within"], "\226\137\164 " .. (L["%d min"]):format(ceil(back / 60)), 1, 1, 1, 1, 1, 1)
        tip:AddLine(L["Shortest time between two of your visits. It may be back sooner."], 0.6, 0.6, 0.6, true)
      end
    end
    if e.others > 0 then
      tip:AddLine((e.others == 1 and L["From %d other player"] or L["From %d other players"]):format(e.others), 0.66, 0.55, 1)
    end
    if e.q then tip:AddLine(L["Known from %s"]:format(e.q), 0.6, 0.6, 0.6) end
  end

  local function dot(i)
    local d = dots[i]
    if d then return d end
    d = CreateFrame("Button", nil, map)
    d:SetFrameLevel((map:GetFrameLevel() or 1) + 2)
    local circle = UI:Art("Bonanza") .. "circle"
    d.halo = d:CreateTexture(nil, "BACKGROUND")
    d.halo:SetTexture(circle)
    d.halo:SetPoint("CENTER")
    d.halo:SetVertexColor(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.30)
    d.ring = d:CreateTexture(nil, "BORDER")
    d.ring:SetTexture(circle)
    d.ring:SetPoint("CENTER")
    d.fill = d:CreateTexture(nil, "ARTWORK")
    d.fill:SetTexture(circle)
    d.fill:SetPoint("CENTER")
    d.num = d:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    d.num:SetPoint("CENTER", 0, 0)
    d:SetScript("OnEnter", function(self)
      if not self.entry then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      nodeTip(GameTooltip, self.index, self.entry)
      GameTooltip:Show()
    end)
    d:SetScript("OnLeave", function() GameTooltip:Hide() end)
    dots[i] = d
    return d
  end

  local used = 0
  local function segment(x1, y1, x2, y2, stretch)
    local dx, dy = x2 - x1, y2 - y1
    local len = sqrt(dx * dx + dy * dy)
    if len < 1 then return end
    local ux, uy = dx / len, dy / len
    local at = 0
    while at < len and used < DASHES do
      local to = min(len, at + DASH * stretch)
      used = used + 1
      local l = lines[used]
      if not l then
        l = map:CreateLine(nil, "ARTWORK")
        l:SetThickness(1.5)
        l:SetColorTexture(THEME.accent[1], THEME.accent[2], THEME.accent[3], 0.55)
        lines[used] = l
      end
      l:SetStartPoint("TOPLEFT", map, x1 + ux * at, -(y1 + uy * at))
      l:SetEndPoint("TOPLEFT", map, x1 + ux * to, -(y1 + uy * to))
      l:Show()
      at = to + GAP * stretch
    end
  end

  local function drawMap()
    local list = route and route.list or {}
    local w, h = map:GetWidth() or 0, map:GetHeight() or 0
    if w < 40 or h < 40 then w, h = 340, 240 end
    local x1, x2, y1, y2
    local function include(x, y)
      x1, x2 = min(x1 or x, x), max(x2 or x, x)
      y1, y2 = min(y1 or y, y), max(y2 or y, y)
    end
    for _, e in ipairs(list) do include(e.x, e.y) end
    local here, px, py = currentMap()
    if here == zone and px then include(px, py) end
    if not x1 then x1, x2, y1, y2 = 0, 100, 0, 100 end
    local dx, dy = max(8, x2 - x1), max(8, (y2 - y1) * ASPECT)
    projection = { w = w, h = h, midx = (x1 + x2) / 2, midy = (y1 + y2) / 2,
      scale = min((w - 2 * PAD) / dx, (h - 2 * PAD) / dy) }
    for i = 1, 7 do
      local t = grid[i]
      t:ClearAllPoints()
      if i <= 4 then
        t:SetPoint("TOPLEFT", floor(w * i / 5), -1)
        t:SetSize(1, h - 2)
      else
        t:SetPoint("TOPLEFT", 1, -floor(h * (i - 4) / 4))
        t:SetSize(w - 2, 1)
      end
    end
    -- the dashed round; longer dashes when it would take too many
    used = 0
    if map.CreateLine and #list > 1 then
      local points, total = {}, 0
      for i, e in ipairs(list) do points[i] = { place(e.x, e.y) } end
      for i, a in ipairs(points) do
        local b = points[i % #points + 1]
        total = total + sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2)
      end
      local stretch = max(1, ceil(total / ((DASH + GAP) * (DASHES - #list))))
      for i, a in ipairs(points) do
        local b = points[i % #points + 1]
        segment(a[1], a[2], b[1], b[2], stretch)
      end
    end
    for i = used + 1, #lines do lines[i]:Hide() end
    local many = #list > 30
    for i, e in ipairs(list) do
      local d = dot(i)
      local nextOne, done = i == route.next, isDone(route, e)
      local size = nextOne and 22 or (many and 13 or 18)
      d.entry, d.index = e, i
      d:SetSize(size, size)
      d.halo:SetSize(size + 12, size + 12)
      d.halo:SetShown(nextOne)
      d.ring:SetSize(size, size)
      d.fill:SetSize(size - 3, size - 3)
      local accent, panelC, l2 = THEME.accent, THEME.panel, THEME.line
      if nextOne then
        d.ring:SetVertexColor(THEME.text[1], THEME.text[2], THEME.text[3], 1)
        d.fill:SetVertexColor(accent[1], accent[2], accent[3], 1)
        d.num:SetTextColor(0.07, 0.06, 0.04)
      elseif done then
        d.ring:SetVertexColor(l2[1], l2[2], l2[3], 1)
        d.fill:SetVertexColor(panelC[1], panelC[2], panelC[3], 1)
        d.num:SetTextColor(THEME.muted[1], THEME.muted[2], THEME.muted[3])
      else
        d.ring:SetVertexColor(accent[1], accent[2], accent[3], 1)
        d.fill:SetVertexColor(panelC[1], panelC[2], panelC[3], 1)
        d.num:SetTextColor(THEME.text[1], THEME.text[2], THEME.text[3])
      end
      d.num:SetText(tostring(i))
      kit.sizeFont(d.num, many and 8 or 10)
      local x, y = place(e.x, e.y)
      d:ClearAllPoints()
      d:SetPoint("CENTER", map, "TOPLEFT", x, -y)
      d:Show()
    end
    for i = #list + 1, #dots do dots[i]:Hide() end
    placeArrow()
  end

  -- the card under the sketch: the next node
  local card = CreateFrame("Frame", nil, routeView, "BackdropTemplate")
  card:SetPoint("BOTTOMLEFT", 10, 2)
  card:SetPoint("BOTTOMRIGHT", -10, 2)
  card:SetHeight(46)
  card:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  UI:Paint(card, THEME.panel, 1)
  card:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
  local badge = kit.artIcon(card, "circle", 22, THEME.accent)
  badge:SetPoint("LEFT", 9, 0)
  local badgeNum = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  badgeNum:SetPoint("CENTER", badge, "CENTER", 0, 0)
  badgeNum:SetTextColor(0.07, 0.06, 0.04)
  local kindIcon = kit.artIcon(card, KIND_ICON[HERB], 18, THEME.accent, "OVERLAY")
  kindIcon:SetPoint("LEFT", badge, "RIGHT", 9, 0)
  local cardName, cardSub = fontString(card), fontString(card, "GameFontDisableSmall")
  cardName:SetPoint("TOPLEFT", 68, -9)
  cardSub:SetPoint("BOTTOMLEFT", 68, 9)

  local function square(icon, title, onClick)
    local b = CreateFrame("Button", nil, card, "BackdropTemplate")
    b:SetSize(26, 26)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    UI:Paint(b, THEME.bg, 1)
    b:SetBackdropBorderColor(THEME.line[1], THEME.line[2], THEME.line[3], 1)
    local t = kit.artIcon(b, icon, 14, THEME.accent)
    t:SetPoint("CENTER")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:AddLine(title)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
  end
  local skip = square("chevron_right", L["Skip this node"], function()
    GatherUI.Skip(route)
    o.refresh()
  end)
  skip:SetPoint("RIGHT", -9, 0)
  local pin = square("map", L["Map pin on the next node"], function()
    local e = route and route.next and route.list[route.next]
    if route and e then kit.setWaypoint({ map = route.map, x = e.x, y = e.y, name = Gather.NodeName(e.own or e) }) end
  end)
  pin:SetPoint("RIGHT", skip, "LEFT", -8, 0)

  local function drawCard()
    local e = route and route.next and route.list[route.next]
    local size = kit.textSize()
    local room = max(60, (win:GetWidth() or 360) - 20 - 68 - 78)
    badge:SetShown(e ~= nil)
    kindIcon:SetShown(e ~= nil)
    pin:SetShown(e ~= nil)
    skip:SetShown(e ~= nil)
    badgeNum:SetText(e and route.next or "")
    cardName:SetWidth(room)
    cardSub:SetWidth(room)
    if e then
      kindIcon:SetTexture(KIND_ICON[e.k])
      cardName:SetText(Gather.NodeName(e.own or e))
      local sub
      if e.own then
        sub = (L["last gathered %s ago"]):format(ago(time() - (e.own.last or time())))
      elseif e.others > 0 then
        sub = (e.others == 1 and L["From %d other player"] or L["From %d other players"]):format(e.others)
      else
        sub = L["Known from %s"]:format(e.q or "?")
      end
      cardSub:SetText(sub)
    else
      cardName:SetText(L["No node for your skill here."])
      cardSub:SetText("")
    end
    fit(cardName, size, room)
    fit(cardSub, size - 2, room)
  end

  -- back to the zone list, in the header's left corner
  local back = CreateFrame("Button", nil, win)
  back:SetSize(22, 22)
  back:SetPoint("LEFT", win, "TOPLEFT", 10, -19)
  local ring = kit.artIcon(back, "ring", 22, THEME.line, "BORDER")
  ring:SetPoint("CENTER")
  local chevron = kit.artIcon(back, "chevron_right", 12, THEME.muted)
  chevron:SetPoint("CENTER")
  chevron:SetTexCoord(1, 0, 0, 1) -- pointing left
  back:SetScript("OnClick", function()
    zone, route = nil, nil
    GameTooltip:Hide()
    o.refresh()
  end)
  back:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(L["All zones"])
    GameTooltip:Show()
  end)
  back:SetScript("OnLeave", function() GameTooltip:Hide() end)
  back:Hide()

  ------------------------------------------------ both
  -- the header's name (a zone on the route): smaller while it would reach the buttons beside it
  local titleSize
  local function title(text)
    local fs = win.headTitle
    if not fs then return end
    local _, size = fs:GetFont()
    titleSize = titleSize or size or 15
    fs:SetText(text)
    -- 72 px of buttons on each side, the logo and its gap
    fit(fs, titleSize, max(60, (win:GetWidth() or 360) - 2 * 72 - 32))
  end

  -- QuestieDB's nodes are read while this view is open
  local redraw = false
  local function changed()
    if redraw or not (C_Timer and C_Timer.After) then return end
    redraw = true
    C_Timer.After(0.2, function()
      redraw = false
      if panel:IsShown() and win:IsShown() then o.refresh() end
    end)
  end
  local function active() return panel:IsShown() and win:IsShown() end

  function view:InRoute() return zone ~= nil end
  function view:Zone() return zone end
  function view:Route() return route end
  function view:Open(uiMap) zone, route = uiMap, nil o.refresh() end

  -- y: where the view begins (below the header and the sharing question)
  function view:Show(y)
    panel:ClearAllPoints()
    panel:SetPoint("TOPLEFT", 0, y)
    panel:SetPoint("BOTTOMRIGHT", 0, 30)
    panel:Show()
    hint:Show()
    if ns.GatherDB then ns.GatherDB.Load(active, changed) end
    local kind, list = kindNow()
    local size = kit.textSize()
    local shown = {}
    for _, k in ipairs(list) do shown[k] = true end
    for _, b in ipairs(kinds.buttons) do
      b.off = not shown[b.value] or nil
      b:SetShown(shown[b.value] == true)
      local n = zone and #Gather.Fitting(zone, b.value, Gather.Skill(b.value))
      b.text:SetText(n or Gather.Skill(b.value) or "-")
    end
    kinds:SetWidth((zone and 60 or 70) * #list)
    kinds:ClearAllPoints()
    kinds:SetPoint("TOP", 0, -7)
    kinds:Layout()
    kinds:Refresh()
    zones:SetShown(zone == nil)
    routeView:SetShown(zone ~= nil)
    back:SetShown(zone ~= nil)
    local skill = Gather.Skill(kind)
    if zone then
      title(Gather.ZoneName(zone))
      local here, x, y2 = currentMap()
      route = GatherUI.BuildRoute(route, zone, kind, skill, here == zone and x or nil, here == zone and y2 or nil)
      drawMap()
      drawCard()
      local _, gph = Gather.ZoneRate(zone, kind)
      hint:SetText(nodesText(#Gather.Fitting(zone, kind, skill)) .. " \194\183 "
        .. (gph and UI:Coins(gph, 10) or "-") .. " /h")
    else
      title(L["Spots"])
      body.data = Gather.ZonesForSkill(kind, skill)
      body.offset = max(0, min(body.offset, max(0, #body.data - visible())))
      local msg = ""
      if #body.data == 0 then
        local db = ns.GatherDB
        if db and db.state == "loading" then
          msg = L["Loading known nodes..."]
        elseif db and db.Available() then
          msg = L["Fills as you gather and from other players."]
        else
          msg = L["Fills as you gather and from other players. The free addons GatherMate2_Data and QuestieDB add known nodes at once."]
        end
      end
      empty:SetText(msg)
      body:Draw()
      hint:SetText(L["Click a zone: its route."])
    end
    fit(hint, max(8, min(11, size - 2)), max(60, (win:GetWidth() or 360) - 124))
  end

  function view:Hide()
    if not panel:IsShown() then return end
    panel:Hide()
    hint:Hide()
    back:Hide()
    title(L["Spots"])
  end

  panel:SetScript("OnSizeChanged", function()
    if not panel:IsShown() then return end
    if zone then drawMap() drawCard() else body:Draw() end
  end)

  -- a gather moves the open route on
  Gather.onGather = function(uiMap, node)
    if route then GatherUI.Gathered(route, uiMap, node) end
    if panel:IsShown() then changed() end
  end

  view.test = { body = body, empty = empty, hint = hint, map = map, dots = dots, card = card, skip = skip, pin = pin,
    back = back, kinds = kinds, zoneTip = zoneTip, nodeTip = nodeTip }
  return view
end
