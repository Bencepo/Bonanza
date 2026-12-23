-- Bonanza
-- Copyright (c) 2026 Bencepo. All rights reserved. See LICENSE.
--
-- Spot sharing (opt-in: Settings > Farming > Share spots, or /bz share): Bonanza
-- players exchange what they measured at their farm spots over a hidden addon channel, so the
-- spot list knows hyperspawns before you got there. No website, no server. Sent: map, spot
-- name, median respawn and samples, gold and XP per hour, mob levels, position, minutes
-- farmed and the main mob. Nothing about you, your gold or your character. Others' data is
-- never passed on.
--
-- Messages (prefix "Bonanza", channel "BonanzaShare"), numbers in base 36, at most 250 chars:
--   1P map;spot;respawn;samples;gold/h;xp/h;minLvl;maxLvl;x;y;minutes;mob
--   1Q        a player who just joined asks for spots (answered by at most two players)
--   1A        "I answer that request"

local _, ns = ...
local Farm = ns.Farm
local floor, min, max, random = math.floor, math.min, math.max, math.random
local tconcat, tsort = table.concat, table.sort

local Share = {}
ns.Share = Share

local PREFIX = "Bonanza"
local CHANNEL = "BonanzaShare"
local MAX_LEN = 250
local SEND_GAP = 2.5
local BACKOFF = 10
local SEND_EVERY = 10 * 60   -- own spots go out every 10 minutes
local SPOTS_SENT = 12        -- own spots per round (the most recently farmed)
local MIN_MINUTES = 10       -- a spot is sent once farmed this long or with 3 respawn samples
local KEEP_DAYS = 14         -- other players' spots are kept this long
local PER_SPOT = 8           -- players kept per spot
local MAX_SPOTS = 2000       -- other players' spots kept at most (new ones beyond are not stored)
local JOIN_DELAY = 15
local ANSWER_GAP = 10 * 60
local IN_WINDOW, IN_PER_SENDER = 600, 60
local MAX_NUM = 2147483647

local chan
local nextSend, nextRound = 0, 0
local sendQueue = {}
local inCount, heard = {}, {}
local queried = false -- "1Q" (who is there?) sent since joining
local answerAt, answersHeard, lastAnswer = nil, 0, -ANSWER_GAP

local function Now() return time() end
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function Today() return floor(time() / 86400) end
function Share.Enabled() return Farm.Setting("share", false) == true end
local Enabled = Share.Enabled

---------------------------------------------------------------------------
-- encoding
---------------------------------------------------------------------------

local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
  n = floor(tonumber(n) or 0)
  if n <= 0 then return "0" end
  local t = {}
  while n > 0 do
    local r = n % 36
    t[#t + 1] = DIGITS:sub(r + 1, r + 1)
    n = floor(n / 36)
  end
  return tconcat(t):reverse()
end
Share.B36 = B36

local function Num(s, limit)
  local n = tonumber(s, 36)
  if not n or n < 0 or n > (limit or MAX_NUM) or n ~= floor(n) then return nil end
  return n
end

-- Text fields lose the separator and are cut so the message stays short.
local function clean(s, len)
  if type(s) ~= "string" then return "" end
  s = s:gsub("[;|\n\r]", " ")
  if #s > len then s = s:sub(1, len) end
  return s
end

-- One spot as a message; nil when there is nothing worth sending.
function Share.Encode(key, spot)
  if type(spot) ~= "table" or not spot.map then return nil end
  local respawn, n = Farm.Respawn(spot)
  local minutes = floor((spot.active or 0) / 60)
  if minutes < MIN_MINUTES and n < 3 then return nil end
  local r = Farm.Rates(spot)
  local lo, hi = Farm.SpotLevels(spot)
  local name = spot.sub
  if type(name) ~= "string" or name == "" then
    local cell = key:match("|(~%d+,%d+)$")
    name = cell or ""
  end
  local fields = {
    B36(spot.map), clean(name, 40), respawn and B36(respawn) or "", B36(n),
    r.gph and B36(r.gph) or "", r.xph and B36(r.xph) or "", B36(lo or 0), B36(hi or 0),
    B36((spot.x or 0) * 10), B36((spot.y or 0) * 10), B36(minutes), clean(Farm.SpotMainMob(spot) or "", 40),
  }
  local msg = "1P " .. tconcat(fields, ";")
  if #msg > MAX_LEN then return nil end
  return msg
end

-- A received spot message: key and data, or nil when it is not valid.
function Share.Decode(text)
  if type(text) ~= "string" or text:sub(1, 3) ~= "1P " then return nil end
  local f = {}
  for part in (text:sub(4) .. ";"):gmatch("([^;]*);") do f[#f + 1] = part end
  if #f < 12 then return nil end
  local map = Num(f[1], 100000)
  if not map or map == 0 then return nil end
  local name = f[2]
  local d = {
    resp = f[3] ~= "" and Num(f[3], 1800) or nil,
    n = Num(f[4], 1000) or 0,
    gph = f[5] ~= "" and Num(f[5], 10000000000) or nil,
    xph = f[6] ~= "" and Num(f[6], 10000000) or nil,
    lo = Num(f[7], 100) or 0,
    hi = Num(f[8], 100) or 0,
    x = (Num(f[9], 1000) or 0) / 10,
    y = (Num(f[10], 1000) or 0) / 10,
    mins = Num(f[11], 1000000) or 0,
    mob = f[12] ~= "" and f[12] or nil,
  }
  if d.lo == 0 then d.lo = nil end
  if d.hi == 0 then d.hi = nil end
  local key = map .. "|" .. name
  d.sub = name:match("^~") and "" or name
  d.map = map
  return key, d
end

---------------------------------------------------------------------------
-- other players' spots: BonanzaFarm.shared[key] = { sub, map, players = { token = data } }
---------------------------------------------------------------------------

local function salt()
  local s = Farm.db().settings
  if not s.salt then s.salt = B36(random(1, 2147483646)) .. B36(time()) end
  return s.salt
end

local function Token(sender)
  local s, h = salt() .. sender, 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  return B36(h)
end

local function Allow(tok)
  local now = Now()
  local c = inCount[tok]
  if not c or now - c[1] >= IN_WINDOW then
    c = { now, 0 }
    inCount[tok] = c
  end
  if c[2] >= IN_PER_SENDER then return false end
  c[2] = c[2] + 1
  return true
end

local function Me(sender)
  local name = Ambiguate and Ambiguate(sender, "none") or sender:match("^[^%-]+")
  return name == (UnitName and UnitName("player"))
end

-- Number of spots in BonanzaFarm.shared, counted once and then kept up to date.
local sharedCount

local function Store(key, d, tok)
  local shared = Farm.db().shared
  local e = shared[key]
  if type(e) ~= "table" then
    -- a player sending many made-up spots cannot grow the saved data without end
    if not sharedCount then
      sharedCount = 0
      for _ in pairs(shared) do sharedCount = sharedCount + 1 end
    end
    if sharedCount >= MAX_SPOTS then return end
    sharedCount = sharedCount + 1
    e = { players = {} }
    shared[key] = e
  end
  e.players = type(e.players) == "table" and e.players or {}
  e.map, e.sub = d.map, d.sub
  d.day = Today()
  e.players[tok] = d
  -- beyond PER_SPOT players the oldest goes
  local n, oldest, oldestDay = 0, nil, nil
  for t, p in pairs(e.players) do
    n = n + 1
    if not oldestDay or (p.day or 0) < oldestDay then oldest, oldestDay = t, p.day or 0 end
  end
  if n > PER_SPOT and oldest then e.players[oldest] = nil end
end
Share.Store = Store

local CanSend -- defined with the sending below

-- A request heard in combat, in an instance or without the channel gets no answer: it would wait
-- in the queue and go out stale later.
local function QueueAnswer()
  local now = Now()
  if answerAt or now - lastAnswer < ANSWER_GAP or not CanSend() then return end
  answerAt, answersHeard = now + random(3, 15), 0
end

function Share.OnMessage(text, sender)
  -- secret payloads first: even their length must not be read
  if isSecret(text) or isSecret(sender) or not Enabled() then return end
  if type(text) ~= "string" or type(sender) ~= "string" or #text > 255 or Me(sender) then return end
  if text:sub(1, 1) ~= "1" then return end
  local kind = text:sub(2, 2)
  local tok = Token(sender)
  heard[tok] = Now()
  if kind == "Q" then return QueueAnswer() end
  if kind == "A" then
    if answerAt then answersHeard = answersHeard + 1 end
    return
  end
  if kind ~= "P" or not Allow(tok) then return end
  local key, d = Share.Decode(text)
  if key then Store(key, d, tok) end
end

-- Merged view of the players' data for a spot: median respawn, samples, gold/h, XP/h,
-- levels, position, players.
function Share.Summary(e)
  local resps, gphs, xphs, n, lo, hi, x, y, players, mob = {}, {}, {}, 0, nil, nil, nil, nil, 0, nil
  local cut = Today() - KEEP_DAYS
  for _, p in pairs(e.players or {}) do
    if type(p) == "table" and (p.day or 0) > cut then
      players = players + 1
      if p.resp and (p.n or 0) > 0 then resps[#resps + 1] = p.resp; n = n + p.n end
      if p.gph then gphs[#gphs + 1] = p.gph end
      if p.xph then xphs[#xphs + 1] = p.xph end
      if p.lo then lo = lo and min(lo, p.lo) or p.lo end
      if p.hi then hi = hi and max(hi, p.hi) or p.hi end
      if p.x and p.x > 0 then x, y = p.x, p.y end
      mob = mob or p.mob
    end
  end
  if players == 0 then return nil end
  return { resp = Farm.median(resps), n = n, gph = Farm.median(gphs), xph = Farm.median(xphs),
    lo = lo, hi = hi, x = x, y = y, players = players, mob = mob }
end

-- Players heard in the last 35 minutes.
function Share.Online()
  local now, n = Now(), 0
  for tok, at in pairs(heard) do
    if now - at <= 35 * 60 then n = n + 1 else heard[tok] = nil end
  end
  return n
end

function Share.Prune()
  sharedCount = nil
  local cut = Today() - KEEP_DAYS
  local shared = Farm.db().shared
  for key, e in pairs(shared) do
    if type(e) ~= "table" or type(e.players) ~= "table" then
      shared[key] = nil
    else
      for tok, p in pairs(e.players) do
        if type(p) ~= "table" or (p.day or 0) <= cut then e.players[tok] = nil end
      end
      if not next(e.players) then shared[key] = nil end
    end
  end
end

---------------------------------------------------------------------------
-- sending
---------------------------------------------------------------------------

local function QueueSpots(limit)
  local rows = {}
  local cut = Now() - KEEP_DAYS * 86400
  for key, s in pairs(Farm.db().spots) do
    if type(s) == "table" and (s.last or 0) > cut then rows[#rows + 1] = { key, s } end
  end
  tsort(rows, function(a, b) return (a[2].last or 0) > (b[2].last or 0) end)
  local n = 0
  for _, r in ipairs(rows) do
    local msg = Share.Encode(r[1], r[2])
    if msg then
      sendQueue[#sendQueue + 1] = msg
      n = n + 1
      if n >= limit then break end
    end
  end
end

local function ChannelID()
  if not chan then return nil end
  local id = GetChannelName and GetChannelName(chan)
  if type(id) == "number" and id > 0 then return id end
  return nil
end

CanSend = function()
  if InCombatLockdown and InCombatLockdown() then return false end
  if IsInInstance and IsInInstance() then return false end
  return ChannelID() ~= nil
end

local function SendNow(msg)
  local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "CHANNEL", ChannelID())
  if not ok or result == false or (type(result) == "number" and result ~= 0) then return false end
  return true
end

function Share.Pump()
  if not Enabled() or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return end
  local now = Now()
  if answerAt and now >= answerAt then
    if answersHeard < 2 and CanSend() then
      sendQueue[#sendQueue + 1] = "1A"
      QueueSpots(30)
    end
    answerAt, lastAnswer = nil, now
  end
  if not queried and ChannelID() then
    queried = true
    sendQueue[#sendQueue + 1] = "1Q"
  end
  if now < nextSend or not CanSend() then return end
  if not sendQueue[1] and now >= nextRound then
    nextRound = now + SEND_EVERY
    QueueSpots(SPOTS_SENT)
  end
  local msg = sendQueue[1]
  if not msg then return end
  if SendNow(msg) then
    table.remove(sendQueue, 1)
    nextSend = now + SEND_GAP
  else
    nextSend = now + BACKOFF
  end
end

---------------------------------------------------------------------------
-- the channel: joined with a delay, hidden from every chat window, left when switched off
---------------------------------------------------------------------------

local function HideChannel(name)
  local remove = _G["ChatFrame_RemoveChannel"]
  for i = 1, tonumber(_G["NUM_CHAT_WINDOWS"]) or 10 do
    local frame = _G["ChatFrame" .. i]
    if frame then
      if remove then
        pcall(remove, frame, name)
      elseif frame.RemoveChannel then
        pcall(frame.RemoveChannel, frame, name)
      end
    end
  end
end

local function Join()
  if not Enabled() or not JoinTemporaryChannel then return end
  chan = CHANNEL
  if not ChannelID() then pcall(JoinTemporaryChannel, CHANNEL) end
  HideChannel(CHANNEL)
  if C_Timer then C_Timer.After(2, function() HideChannel(CHANNEL) end) end
end

local function Leave()
  if chan and LeaveChannelByName then pcall(LeaveChannelByName, chan) end
  chan, queried = nil, false
  wipe(sendQueue)
  answerAt = nil
end

-- "asked": answered once (the strip in the Spots window, FarmUI.lua, shows until then)
function Share.Set(on)
  Farm.db().settings.asked = true -- no refresh of its own: the next line refreshes
  Farm.SetSetting("share", on and true or false)
  if on then Join() else Leave() end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("CHAT_MSG_ADDON")
events:SetScript("OnEvent", function(_, event, prefix, text, channel, sender)
  if event == "CHAT_MSG_ADDON" then
    if isSecret(prefix) or isSecret(channel) then return end
    if prefix == PREFIX and channel == "CHANNEL" then pcall(Share.OnMessage, text, sender) end
  elseif event == "PLAYER_ENTERING_WORLD" then
    local fresh = prefix or text
    if fresh then pcall(Share.Prune) end
    if C_Timer then C_Timer.After(fresh and JOIN_DELAY or 3, Join) end
  end
end)
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, function() pcall(Share.Pump) end) end

-- for the tests
Share.test = { Queue = function() return sendQueue end, QueueSpots = QueueSpots, Token = Token }
