local addonName, ns = ...

--[[
    Xius Layer Swap — Core (state & comms)
    Forever 16001 / Retail API.
]]

-- Xius Core is a hard requirement (## Dependencies: XiusCore). If it is missing, load nothing
-- else: Scanner.lua and UI.lua stop at their first line, and the slash commands only explain why.
if not _G.XiusCore then
  ns.missingCore = true
  SLASH_XIUSLAYER1 = "/xlayer"
  SLASH_XIUSLAYER2 = "/xls"
  SLASH_XIUSLAYER3 = "/xiuslayer"
  SLASH_XIUSLAYER4 = "/ls"
  SlashCmdList["XIUSLAYER"] = function()
    print("Xius Layer Swap requires Xius Core to be enabled.")
  end
  return
end

ns.ADDON = addonName
ns.H = ns.H or {}
ns.Layer = ns.Layer or {}
ns.Near = ns.Near or {}
ns.Send = ns.Send or {}
ns.Who = ns.Who or {}
ns.Host = ns.Host or {}
ns.State = ns.State or {}
ns.UI = ns.UI or {}
ns.C = ns.C or {}
ns.Svc = ns.Svc or {}
ns.LayerHelpers = ns.H

local H, Layer, Near, Send, Who, Host = ns.H, ns.Layer, ns.Near, ns.Send, ns.Who, ns.Host
local State, UI, C, Svc = ns.State, ns.UI, ns.C, ns.Svc
local ADDON = addonName
local type, pairs, ipairs, pcall = type, pairs, ipairs, pcall
local tostring, tonumber, print = tostring, tonumber, print
local date, time, GetTime = date, time, GetTime
local CreateFrame, C_Timer = CreateFrame, C_Timer
local string, math, table, rawget, select = string, math, table, rawget, select
local strtrim = strtrim

function ns.EnsureServices()
  if Svc.ready then return Svc end
  if XiusCore and XiusCore.UseService then
    Svc.secret = XiusCore:UseService("SecretValue") or false
    Svc.combat = XiusCore:UseService("CombatGate") or false
    Svc.zone = XiusCore:UseService("ZoneBus") or false
    Svc.ready = true
  end
  return Svc
end
ns.EnsureServices()

C.TOC = (type(GetBuildInfo) == "function" and select(4, GetBuildInfo())) or 16001
C.IS_FOREVER = C.TOC >= 16000 and C.TOC < 20000
C.FOREVER = C.IS_FOREVER or C.TOC >= 120000
C.TBC = C.TOC >= 20000 and C.TOC < 30000
local TOC, IS_FOREVER, FOREVER, TBC = C.TOC, C.IS_FOREVER, C.FOREVER, C.TBC

if not Layer.PARTY_UNITS then
  Layer.PARTY_UNITS = { "party1", "party2", "party3", "party4" }
  Layer.NAMEPLATE_UNITS = {}
  Layer.wordScratch, Layer.partyScratch, Layer.seenScratch = {}, {}, {}
  for i = 1, 40 do Layer.NAMEPLATE_UNITS[i] = "nameplate" .. i end
end
function Layer.key(id)
  if not FOREVER or type(id) ~= "string" then return id end
  return string.match(id, "^(%d+)%-") or id
end
function Layer.same(a, b)
  if a == nil or b == nil then return false end
  return a == b or Layer.key(a) == Layer.key(b)
end

XiusLayerDB = XiusLayerDB or {}

C.LAYER_CHANNEL = "layer"
C.PARTY_MAX = 5
C.PLAYER_COOLDOWN = 60      -- seconds before the same player is invited again
C.INVITE_SPACING = 1        -- seconds between two invites
C.PENDING_TTL = 60          -- an unanswered invite stops counting after this long
C.WATCH_AFTER_INVITE = 6    -- seconds of system/error messages logged after an invite
C.LOG_MAX = 1000            -- 1.14 writes a 'spot' entry per ask on top of the rest (about 100 bytes each)
-- The chat line is a plain "inv layer" that anyone can read. What Xius Layer Swap knows about the
-- layer (the one wanted, or the one being left) goes along out of sight as an addon message
-- in the layer channel - a "note": "want <id>", "not <id>" or "any". Only Xius Layer Swap reads it.
-- On Forever a "zone <map id>" note goes just before it, and a host in that zone who stands on
-- the asker's own layer whispers "same" back instead of an invite that would change nothing; a
-- host that has not read its own layer yet stays out too (1.9).
-- 1.10: the zone and the layer also ride in the chat line, as a short tag (routeTag below) - on
-- 10 Oct 2026 the State.notes State.came 68-139 s late while the line took 0.13-0.34 s. The State.notes still go
-- out for hosts older than 1.10.
C.NOTE_PREFIX = "LayerSwap"
C.NOTE_TTL = 10             -- seconds a host keeps an asker's note
-- The note can land after the chat line although it was sent first (beta 26 Sep 2026: same
-- frame, just after). A plain "inv layer" - Xius Layer Swap's own line - waits this long for it.
C.NOTE_WAIT = 0.5
-- All remaining ns.C constants must be set HERE, before the local aliases below.
-- Binding locals from C.* too early left VOTES / LAYER_TTL / SWAP_* as nil and crashed
-- observe() and PLAYER_LOGIN after the Core/Scanner/UI split.
C.SESSION_NAME_CAP = 256
C.CLAIM_WAIT = 1.5
C.HEARD_COOLDOWN = 10
C.LATE_ACCEPT = 300
C.VOTES = 5
C.LAYER_TTL = 3600
C.SWAP_COOLDOWN = 1
C.SWAP_TTL = 120
C.STOP_AFTER = 1
C.SAME_LAYER_AFTER = 5
C.SAME_LAYER_LEAVE = 15
C.SAME_HOST_TTL = 600
C.LAG_AFTER = 5
C.ASK_MAX_WORDS = 10
C.ZONE_MAP = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
C.PANEL_W, C.PAD, C.ROWS = 280, 12, 5
C.REQUEST_WORDS = { inv = true, invite = true, hop = true, swap = true, switch = true, change = true,
                        pls = true, plz = true, please = true, need = true, lf = true }
C.BLOCK_WORDS = { wts = true, wtb = true, wtt = true, lfm = true, lfg = true, guild = true, raid = true,
                      enchant = true, enchanting = true, recruiting = true, selling = true, buying = true,
                      worldbuffs = true, autoinv = true }
C.BLOCK_PHRASES = { "what layer", "which layer", "how many layer", "auto inv", "pst for" }
C.INVERT_WORDS = { "not", "off", "except", "but", "out", "other than", "besides", "apart from" }

local LAYER_CHANNEL, PARTY_MAX = C.LAYER_CHANNEL, C.PARTY_MAX
local PLAYER_COOLDOWN, INVITE_SPACING = C.PLAYER_COOLDOWN, C.INVITE_SPACING
local PENDING_TTL, WATCH_AFTER_INVITE, LOG_MAX = C.PENDING_TTL, C.WATCH_AFTER_INVITE, C.LOG_MAX
local NOTE_PREFIX, NOTE_TTL, NOTE_WAIT = C.NOTE_PREFIX, C.NOTE_TTL, C.NOTE_WAIT
local SESSION_NAME_CAP, CLAIM_WAIT, HEARD_COOLDOWN = C.SESSION_NAME_CAP, C.CLAIM_WAIT, C.HEARD_COOLDOWN
local LATE_ACCEPT, VOTES, LAYER_TTL = C.LATE_ACCEPT, C.VOTES, C.LAYER_TTL
local SWAP_COOLDOWN, SWAP_TTL, STOP_AFTER = C.SWAP_COOLDOWN, C.SWAP_TTL, C.STOP_AFTER
local SAME_LAYER_AFTER, SAME_LAYER_LEAVE, SAME_HOST_TTL = C.SAME_LAYER_AFTER, C.SAME_LAYER_LEAVE, C.SAME_HOST_TTL
local LAG_AFTER, ZONE_MAP, ASK_MAX_WORDS = C.LAG_AFTER, C.ZONE_MAP, C.ASK_MAX_WORDS
local REQUEST_WORDS, BLOCK_WORDS = C.REQUEST_WORDS, C.BLOCK_WORDS
local BLOCK_PHRASES, INVERT_WORDS = C.BLOCK_PHRASES, C.INVERT_WORDS
local PANEL_W, PAD, ROWS = C.PANEL_W, C.PAD, C.ROWS
-- 1.14: an ask also carries the asker's position, as a note of its own ("pos <zone map id> <x> <y>",
-- whole yards), for a host that skips State.askers near it (the option "Skip State.askers near you", see
-- Near.check). Where the yards come from is one constant: "world" = UnitPosition, which needs no
-- map; "map" = the position on the zone map times the map's size in yards, the fallback, under
-- its own note kind ("posm") so the two frames are never compared with each other.
-- Everything behind it lives in this one table: Lua 5.1 allows 200 locals in a file, and this
-- file is close to that.
Near.SOURCE, Near.DEFAULT, Near.MIN, Near.MAX, Near.later = "world", 150, 50, 200, {}
Near.KIND = Near.SOURCE == "world" and "pos" or "posm"

-- 1.14.2: how the ask leaves the player. The live Forever realms do not let an addon post a chat
-- line (C_ChatInfo.AreOutgoingAddonChatMessagesRestricted, a realm setting; the beta realms
-- allowed it): the server answers "That operation is not permitted in this channel", and the
-- State.notes (addon messages) in the layer channel are refused by the client. On such a realm Swap
-- layer puts the line into the chat box, and the player's own Enter sends it (measured 6 Nov
-- 2026: the line went out and a host invited 5 s later). Everything behind it lives in this one
-- table - the State.invitePending line, the chat box, the channel notices the server sends, and a gate per
-- note kind - for the same reason Near is a table (200 locals).
Send.comms, Send.notices, Send.noticeCount, Send.count = {}, {}, 0, 0
Send.ECHO_WAIT = 3          -- seconds for the line's own echo once it has left the box
Send.BOX_TTL = 600          -- a line that sits in a box the addon cannot read is given up after this
Send.PENDING_TEXT = "|cff40ff40Your request is in the chat box|r - press Enter to send it, Escape to drop it."
-- 1.14.4: the hub channel (the hub). On such a realm the request goes there instead of
-- General whenever we sit in it, so General stays free of it (a user on CurseForge, 7 Nov 2026:
-- "spamming in /1 general"). A custom channel reaches the players of every layer; General may
-- reach only one's own layer (players' reports, and every invite through it so far State.came from the
-- asker's own layer). The hub is joined on a click, the one moment an addon may join a channel,
-- the game rejoins it at every login, and it is taken out of every chat window.
Send.HUB = "LayerSwap"
Send.HUB_WAIT = 10          -- an ask in the hub no host has invited by then: the button offers General (not below SWAP_COOLDOWN)
Send.REPEAT_WAIT = 0        -- no artificial cooldown between requests
Send.lastAt = {}            -- [place] = { zone, at, invited }: our last ask that went out there
Send.REFUSED = { NOT_ALLOWED_IN_CHANNEL = true, MUTED = true, NOT_MEMBER = true, BANNED = true, WRONG_PASSWORD = true }
-- 1.14.6: the hub as a place to ask is off. On 7 Nov 2026 the game disabled the channel for the
-- account of a player who had only joined it, and refused another's rejoin at login after two
-- accepted lines: a custom channel is no place the live realms let an addon's traffic stay. Hosts
-- still read it, for State.askers on 1.14.4; nothing joins it and nothing is said about it. The tests
-- turn the machinery on through this global before the file loads.
Send.HUB_ASKS = rawget(_G, "XiusLayerHubAsks") == true

-- 1.14.6: the ask without a channel. On a realm that refuses chat lines an addon posts, the request
-- needs no channel at all: the click asks the game who stands in the zone (the player search
-- reaches every layer of the realm), and the request goes to each of them as a hidden addon
-- whisper - the one message the live realms still carry between strangers, the kind every addon's
-- version check runs on. Only a Xius Layer Swap user reads it: a host on another layer in the zone
-- invites, every user in the zone answers "heard" the same way, and nothing shows in anyone's
-- chat. General, which the game may keep to one layer, is left to Ask in General. Everything of it
-- lives in this one table (200 locals): the search that waits, the names, the burst, the senders.
-- The client lets an addon send about 10 messages per prefix at once and then about one a second
-- (its State.answer 3 past that): the first round takes up to BURST (two left for a host's own replies), each later round, a second apart,
-- what the budget has grown back - so 49 names take some 40 s, and an invite ends the burst.
Who.WAIT, Who.BURST, Who.BURST_WAIT, Who.ROUNDS, Who.MAX, Who.LATE, Who.from = 5, 8, 1, 45, 49, 30, {}
-- The search asks the players of our own zone: only a host there moves us (8 Nov 2026 23:21, measured
-- on live: a host in Elwynn invited an asker in Westfall and the game moved nobody - 1.14.8 had
-- asked the whole realm). The game answers 50 names at most, so the clicks go round the zone's
-- level range in BANDS slices. FRESH: creatures read after a
-- join that must still show the old layer before Xius Layer Swap calls the host one on our layer - the
-- game's transfer event alone said "not moved" for every host in another zone (7 of 7, Oct 2026),
-- and no creature had been read in any of them. JUDGE_FOR: how long after a join the verdict is tried.
Who.BANDS, Who.FRESH, Who.JUDGE_FOR = 6, 3, 60
-- The map search (8 Nov 2026): the live group finder's who list filters by map, class and race
-- (SendWho's third argument). Each click asks the zone's map, then the map one class at a time -
-- 50 names a class instead of 50 in all. The text filter z-"<zone>" gave 7 of 50 rows in the zone
-- (Westfall, 8 Nov 23:17) and 11 of 50 (Elwynn, 12:56).
Who.CLASSES = { 1, 2, 3, 4, 5, 7, 8, 9, 11 }
-- The book: Xius Layer Swap users who answered our asks (heard, same), whispered first when the search
-- finds them again - an invite in the first burst instead of up to 40 s of whispers.
Who.BOOK_TTL, Who.BOOK_MAX = 7 * 86400, 300
-- 1.14.12: a player a search whispered is not whispered again for ASKED_FOR seconds unless it answered (Who.fresh)
Who.ASKED_FOR, Who.ASKED_MAX = 6 * 3600, 3000
-- The game lists at most LIST_CAP players per search. A full list means the zone holds more, and the next click can
-- reach players this one did not show (13 Nov 2026, live, Westfall: the fourth click found a host none of the three
-- before had listed). zoneFull: whether the last search of the whole zone (no class, no level band) was full.
Who.LIST_CAP, Who.zoneFull = 50, {}
-- 1.14.14: the names whispered lately (Who.sentTo[name] = GetTime()), for the game's "No player named ..." line:
-- within GONE_WAIT seconds of our whisper that line is ours, not the player's own (Who.notPlaying)
-- a known Xius Layer Swap user the game could not find is left alone for GONE_FOR seconds, or until it answers (Adam,
-- 11 Nov 2026: it has to come back by itself - a known host is too rare to drop for six hours)
Who.sentTo, Who.GONE_WAIT, Who.GONE_FOR = {}, 15, 600
-- 1.14.13: seconds after the burst before a host with an unknown layer is asked once more (Who.anyway), and
-- how long a host known to stand on another layer gets to invite before that happens all the same
Who.ANYWAY_WAIT, Who.ANYWAY_LATE = 1, 10   -- 1 s from 1.14.27 (Adam, 17 Nov 2026: "1 sekund fra de nu 3")
-- 1.14.14: an ask for new State.layers only names up to SEEN_MAX State.layers seen in the zone after the one it leaves;
-- the guest leaves a Xius Layer Swap host's group LEAVE_AFTER seconds after the move is confirmed. 1.14.16-18 waited
-- 30 s (two users on CurseForge, 12 Nov 2026: back on the old layer after Xius Layer Swap left the group); 3 s again
-- from 1.14.19 (13 Nov 2026: a host reported being moved to its guests' State.layers, and every State.swap proven on live
-- left the group within a few seconds). The Auto leave box stays for a guest who wants to stay.
Layer.SEEN_MAX, Layer.LEAVE_AFTER, Layer.FALLBACK_LEAVE = 6, 4, 9   -- 4 s after layer read; 9 s hard fallback if no NPCs nearby
-- Auto leave (a user on CurseForge, 12 Nov 2026: back on the old layer seconds after Xius Layer Swap left the
-- host's group). On to start; off, the group of a host that moved the player is left to the player.
function Layer.autoLeave() return XiusLayerDB == nil or XiusLayerDB.autoLeave ~= false end
-- The border probe: the layer read within this long after a zone border is logged with the one
-- before it (which zones share State.layers - Westfall and Duskwood may, Elwynn and Westfall did not).
Who.BORDER_FOR, Who.BORDER_READS, Who.BORDER_QUIET = 60, 3, 15
Who.REFUSED_LINE = "Hidden whispers are refused on this realm."

-- The option "Skip State.askers near you" (1.14): off unless ticked, and its distance in yards.
function Near.on()
  return FOREVER and XiusLayerDB.skipNear == true
end

-- 1.14.22 (Adam, 14 Nov 2026): at most 200 yards, a farming spot - the 1000 the slider went to before let a host skip
-- most of a zone and still count as State.hosting; a value saved above 200 counts as 200
function Near.yards()
  local v = tonumber(XiusLayerDB.skipNearYards)
  if not v or v ~= v then return Near.DEFAULT end
  return math.max(Near.MIN, math.min(Near.MAX, math.floor(v / 10 + 0.5) * 10))
end

State.hosting = false
State.hosted = {}               -- [fullName] = true: players this session invited
State.lastInvite = {}           -- [fullName] = GetTime() of the last invite
State.invitePending = {}              -- [fullName] = GetTime() of an invite not yet answered
State.lastInviteAt = 0
State.watchUntil = 0
State.stats = { requests = 0, askers = 0, invites = 0, joined = 0, skipped = 0 }

-- 1.14.12, live Forever (the realm refuses addon chat): a host sends at most Host.CAP invites in
-- Host.WINDOW seconds, then takes a break until the oldest of them is that old. Invites are what other
-- players see of a host, and players told of Blizzard silences for "spamming group invites"
-- (CurseForge, 10 Nov 2026). Host.left(now): the seconds the break still lasts, nil while the host may
-- invite. Elsewhere there is no break.
Host.CAP, Host.WINDOW, Host.sent = 6, 600, {}
function Host.left(now)
  if not (FOREVER and Send.restricted()) then return nil end
  local sent = Host.sent
  if #sent == 0 then return nil end
  while sent[1] and (now - sent[1] >= Host.WINDOW) do
    table.remove(sent, 1)
  end
  if #sent < Host.CAP then return nil end
  return sent[#sent - Host.CAP + 1] + Host.WINDOW - now
end
-- 1.14.27 (Adam, 17 Nov 2026; players on CurseForge, one of them: "8 times in a row ... the same character joining my
-- group and then MY character swapped"; Blizzard's Forever note of 1 Oct 2026: "Party leaders should no longer be
-- transferred when creating or updating party composition"): the game can move the host - the group's leader - to its
-- guest's layer. Xius Layer Swap cannot stop the game doing that, but it stops it happening again and again:
--   Host.movedBy  [fullName] = GetTime(): a guest whose join or leave moved the host, not invited for Host.MOVED_FOR s
--   Host.fromLayer { layer, at, zone }: the layer the player's own State.swap left, named in the hostMoved line (two reports
--                  said "back"; a skip of asks from that layer was built and taken out again the same day - it cost swaps)
--   Host.watch     a world transfer within Host.WATCH_FOR s of a guest's join or leave, judged by the next layer read
--                  in the same zone (Host.judgeMove), and logged as hostMoved or hostStayed. Nothing is sent.
Host.MOVED_FOR, Host.WATCH_FOR, Host.JUDGE_FOR = 1800, 20, 60
Host.movedBy, Host.joinedOn = {}, {}
State.askers = {}                -- [fullName] = true: the players who asked this session, host on or off
State.notes = {}                -- [First Surname] = { want, avoid, at, zone, zoneAt, from, pos, posAt }: what an asker's State.notes said
State.requestedAt = {}          -- [First Surname] = GetTime() of their last request line
State.came = {}                 -- [fullName] = true: a player we invited who joined
-- Our own ask waits for an invite (waitingAsk, below): the host then invites nobody - a group of
-- our own would keep that invite out (Adam, 11 Oct 2026: a guest joined while he asked, and two
-- hosts' invites to him bounced off "already in a group").
State.ownAskWaiting = function() return false end
-- id of the layer the player stands on, nil while unknown (read in "which layer is this?");
-- declared up here because the host needs it to State.answer requests that name a layer
State.current = nil
-- ---------------------------------------------------------------------------------------
-- helpers

function H.isSecret(v)
  ns.EnsureServices()
  if Svc.secret and Svc.secret.IsSecret then
    return Svc.secret:IsSecret(v) and true or false
  end
  if v == nil then return false end
  if XiusCore and XiusCore.Hidden and XiusCore:Hidden(v) then return true end
  if issecretvalue then
    local ok, secret = pcall(issecretvalue, v)
    if ok then
      if secret then return true end
    elseif type(secret) == "string" and string.find(secret, "secret", 1, true) then
      return true
    end
  end
  if canaccessvalue then
    local ok, can = pcall(canaccessvalue, v)
    if ok and not can then return true end
    if not ok and type(can) == "string" and string.find(can, "secret", 1, true) then
      return true
    end
  end
  return false
end

function H.readableString(v)
  if H.isSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

function H.unitExistsSafe(unit)
  if type(UnitExists) ~= "function" or unit == nil or H.isSecret(unit) then return false end
  local ok, exists = pcall(UnitExists, unit)
  return ok and not H.isSecret(exists) and exists == true
end

function H.unitGUIDSafe(unit)
  if type(UnitGUID) ~= "function" or unit == nil or H.isSecret(unit) then return nil end
  local ok, guid = pcall(UnitGUID, unit)
  if not ok then return nil end
  return H.readableString(guid)
end

function H.inCombatSafe()
  ns.EnsureServices()
  if Svc.combat and Svc.combat.InCombat then
    return Svc.combat:InCombat() and true or false
  end
  if type(InCombatLockdown) ~= "function" then return false end
  local ok, combat = pcall(InCombatLockdown)
  if not ok or H.isSecret(combat) then return true end
  return combat == true
end

-- Secret-safe boolean: only true when the call succeeds and returns a readable true.
function H.plainTrue(fn, ...)
  if type(fn) ~= "function" then return false end
  local ok, v = pcall(fn, ...)
  return ok and not H.isSecret(v) and v == true
end

function H.say(msg)
  print("|cffd4a85aXius|r |cff7fd4ffLayer Swap|r: " .. msg)
end

function H.log(kind, a, b, c, d)
  local db = XiusLayerDB
  db.log = db.log or {}
  if #db.log >= LOG_MAX then return nil end
  local e = { t = date("%H:%M:%S"), g = math.floor(GetTime() * 100) / 100, kind = kind, a = a, b = b, c = c, d = d }
  db.log[#db.log + 1] = e
  return e
end

function H.leaveParty()
  local leave = (C_PartyInfo and C_PartyInfo.LeaveParty) or LeaveParty
  if leave then leave() end
end

function H.surnameSeparator()
  local c = Constants and Constants.CharacterNameSeparatorConsts
  local sep = c and c.CHARACTERNAME_SURNAME_SEPARATOR
  if type(sep) == "string" and sep ~= "" then return sep end
  return " "
end

-- Classic / Retail: every name as "Name-Realm"; Forever uses space-separated "First Surname".
function H.withRealm(name)
  if IS_FOREVER or type(name) ~= "string" or name == "" or string.find(name, "-", 1, true) then return name end
  local realm = GetNormalizedRealmName and GetNormalizedRealmName()
  if type(realm) ~= "string" or realm == "" then return name end
  return name .. "-" .. realm
end

function H.fullName(unit)
  if unit == nil or H.isSecret(unit) or type(UnitName) ~= "function" then return nil end
  local ok, first, surname = pcall(UnitName, unit)
  if not ok then return nil end
  if H.isSecret(first) or type(first) ~= "string" or first == "" then return nil end
  if not IS_FOREVER then
    if not H.isSecret(surname) and type(surname) == "string" and surname ~= "" then return first .. "-" .. surname end
    return H.withRealm(first)
  end
  if not H.isSecret(surname) and type(surname) == "string" and surname ~= "" then
    return first .. H.surnameSeparator() .. surname
  end
  return first
end

-- ---------------------------------------------------------------------------------------
-- is this message a request?

-- REQUEST_WORDS / BLOCK_* / ASK_MAX_WORDS live on ns.C (initialized above the local aliases).

function H.wordsOf(msg)
  local set = Layer.wordScratch
  if wipe then wipe(set) else for k in pairs(set) do set[k] = nil end end
  for w in string.gmatch(msg, "%a+") do set[w] = true end
  return set
end

-- where: "layer" (the custom channel), "general", "guild" or "whisper". Returns true/false, reason.
function H.isRequest(msg, where)
  if H.isSecret(msg) or type(msg) ~= "string" then return false, "unreadable" end
  local lower = string.lower(msg)
  if (where == "general" or where == "guild") and not string.find(lower, "layer", 1, true) then
    return false, "no layer word"
  end
  local words = H.wordsOf(lower)
  for w in pairs(words) do
    if BLOCK_WORDS[w] then return false, "blocked word " .. w end
  end
  for _, phrase in ipairs(BLOCK_PHRASES) do
    if string.find(lower, phrase, 1, true) then return false, "blocked phrase" end
  end
  local saysLayer = words.layer or words.layers
  local asks = false
  for w in pairs(words) do
    if REQUEST_WORDS[w] then asks = true; break end
  end
  if where == "general" or where == "guild" then
    if saysLayer and asks then
      if select(2, string.gsub(lower, "%S+", "")) > ASK_MAX_WORDS then return false, "too long for an ask" end
      return true
    end
    return false, saysLayer and "no request word" or "no layer word"
  end
  if saysLayer or words.inv or words.invite then return true end
  return false, "no layer word"
end

-- Nova World Buffs (Classic): the layer numbers Classic players use. NWB numbers the State.layers it
-- knows and shares them between its users, so "Layer 2" means the same to all of them, and
-- AutoLayer asks and answers with those numbers. Forever has no NWB: letters there.
function H.nwbLayer()
  if FOREVER then return nil end
  local n = tonumber(NWB_CurrentLayer)
  if n and n > 0 and n == math.floor(n) then return n end
end

function H.nwbLayerCount()
  if FOREVER or not LibStub then return nil end
  local ok, ace = pcall(LibStub, "AceAddon-3.0", true)
  if not ok or type(ace) ~= "table" or type(ace.GetAddon) ~= "function" then return nil end
  local found, nwb = pcall(ace.GetAddon, ace, "NovaWorldBuffs", true)
  local known = found and type(nwb) == "table" and type(nwb.data) == "table" and nwb.data.layers
  if type(known) ~= "table" then return nil end
  local count = 0
  for _ in pairs(known) do count = count + 1 end
  return count > 0 and count or nil
end

-- The map the player stands on - AutoLayer's zone for TBC requests.
function H.mapHere()
  local ok, id = pcall(C_Map and C_Map.GetBestMapForUnit, "player")
  if ok and type(id) == "number" and id > 0 then return tostring(id) end
end

-- Forever: the zone a unit stands in, as a map id every client shares (zone names come in the
-- client's language). A cave or a building inside a zone counts as the zone - the layer is the
-- zone's, its id changes at a zone border. nil when the game does not say.
function H.zoneOf(unit)
  if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then return nil end
  local ok, id = pcall(C_Map.GetBestMapForUnit, unit)
  if not ok or H.isSecret(id) or type(id) ~= "number" or id <= 0 then return nil end
  local zone = id
  for _ = 1, 6 do
    local found, info = pcall(C_Map.GetMapInfo, zone)
    if not found or type(info) ~= "table" or H.isSecret(info.mapType) or type(info.mapType) ~= "number" then break end
    if info.mapType == ZONE_MAP then return zone end
    local up = info.parentMapID
    if info.mapType < ZONE_MAP or H.isSecret(up) or type(up) ~= "number" or up <= 0 then break end
    zone = up
  end
  return id
end

function H.zoneName(map)
  if not (C_Map and C_Map.GetMapInfo) then return nil end
  local ok, info = pcall(C_Map.GetMapInfo, map)
  local name = ok and type(info) == "table" and info.name
  if H.isSecret(name) or type(name) ~= "string" or name == "" then return nil end
  return name
end

-- 1.14.14: the name the State.layers are filed under. On Forever the zone-level map's name: the game's own zone text
-- changes inside some buildings (the tower at Sentinel Hill read "Sentinel Tower", 11 Nov 2026, and the layer
-- read there got a new letter). The game's zone text where the map says nothing, and on Classic as before.
-- An instance - a dungeon, a raid, a battleground, an arena - has no State.layers: every group gets a copy of its
-- own (Adam in a dungeon, 12 Nov 2026: the bar said "Detecting..." all the way through). Its name while the
-- player is in one; the bar and the panel show it where the layer stands, and no request is sent from it.
function Layer.instance()
  if not H.plainTrue(IsInInstance) then return nil end
  local name = type(GetInstanceInfo) == "function" and GetInstanceInfo() or nil
  if H.isSecret(name) or type(name) ~= "string" or name == "" then return "Instance" end
  return name
end

function Layer.zone()
  local map = FOREVER and H.zoneOf("player")
  local name = map and H.zoneName(map)
  if name then return name end
  local text = type(GetRealZoneText) == "function" and GetRealZoneText(nil) or nil
  if H.isSecret(text) or type(text) ~= "string" then return nil end
  return text
end

-- 1.14: the player's own position, for the ask's pos note and for a host that skips State.askers
-- near it. x and y in whole yards, and the zone map id the two sides compare on (the number
-- the route tag carries). nil and a reason when the game gives nothing readable - no zone, a
-- missing function, a secret value. Forever only.
-- frame: "world" (UnitPosition) or "map" (the zone map); Near.SOURCE when not given. A position
-- read in the map frame carries the note kind "posm", one from the world frame "pos", so a host
-- compares each asker's position in the frame it State.came in (1.14.2: the tag carries map
-- coordinates, a hidden note world yards).
function Near.read(frame)
  if not FOREVER then return nil, "not Forever" end
  local zone = H.zoneOf("player")
  if not zone then return nil, "zone unknown" end
  frame = frame or Near.SOURCE
  local kind = frame == "world" and "pos" or "posm"
  if frame == "world" then
    if type(UnitPosition) ~= "function" then return nil, "no UnitPosition" end
    local ok, a, b = pcall(UnitPosition, "player")
    if not ok or H.isSecret(a) or H.isSecret(b) or type(a) ~= "number" or type(b) ~= "number" then return nil, "unreadable" end
    return { kind = kind, ref = tostring(zone), x = math.floor(a + 0.5), y = math.floor(b + 0.5) }
  end
  local px, py, why = Near.fraction(zone)
  if not px then return nil, why end
  local w, h = Near.mapSize(zone)
  if not w then return nil, "map size unknown" end
  return { kind = kind, ref = tostring(zone), x = math.floor(px * w + 0.5), y = math.floor(py * h + 0.5), fx = px, fy = py }
end

-- The player's place on a map as the game's own fraction (0-1 across the map), or nil and why.
function Near.fraction(zone)
  if not (C_Map and C_Map.GetPlayerMapPosition) then return nil, "no map position API" end
  local ok, pos = pcall(C_Map.GetPlayerMapPosition, zone, "player")
  if not ok or type(pos) ~= "table" or H.isSecret(pos) then return nil, "no map position" end
  local px, py = pos.x, pos.y
  if type(pos.GetXY) == "function" then
    local okXY, gx, gy = pcall(pos.GetXY, pos)
    if okXY then px, py = gx, gy end
  end
  if H.isSecret(px) or H.isSecret(py) or type(px) ~= "number" or type(py) ~= "number" then return nil, "unreadable" end
  if px < 0 or px > 1 or py < 0 or py > 1 then return nil, "off the map" end
  return px, py
end

-- A map's size in yards, or nil.
function Near.mapSize(zone)
  if not (C_Map and C_Map.GetMapWorldSize) then return nil end
  local ok, w, h = pcall(C_Map.GetMapWorldSize, tonumber(zone) or zone)
  if not ok or H.isSecret(w) or H.isSecret(h) or type(w) ~= "number" or type(h) ~= "number" or w <= 0 or h <= 0 then return nil end
  return w, h
end

-- 1.14.2: the asker's map position from the tag of its line ("48.2,42.5" = percent of the zone
-- map), turned into map yards on the tag's zone and kept with the asker's other State.notes, as a
-- hidden note would be. The hidden notes do not travel on the live realms (the client refuses
-- them), so the line carries the position instead - the asker chose to send it.
function Near.fromTag(sender, tag, from)
  if not (FOREVER and tag and tag.pos and tag.zone) then return end
  local w, h = Near.mapSize(tag.zone)
  if not w then return end
  local was = State.notes[sender]
  State.notes[sender] = { want = was and was.want, avoid = was and was.avoid, at = was and was.at,
                    zone = was and was.zone, zoneAt = was and was.zoneAt, from = (was and was.from) or from or sender,
                    pos = { kind = "posm", ref = tostring(tag.zone), x = tag.pos.x / 100 * w, y = tag.pos.y / 100 * h },
                    posAt = GetTime() }
end

function Near.between(a, b)
  return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- AutoLayer on TBC Anniversary ignores a request without its header (layerSegments is on by
-- default) and turns down one from another zone: "<AL2V1_9_7Z1946> inv layer 1,3". The version
-- in it must be 1.9.5 or later for its hosts to State.answer; 1.9.7 is its State.current one (15 Sep 2026).
function H.autoLayerHeader()
  return string.format("<AL2V%d_%d_%dZ%s>", 1, 9, 7, H.mapHere() or "0")
end

-- AutoLayer's reading of a request: layer numbers 1-20 and ranges ("1-3"), turned around by
-- a word like "not" or "except". Returns the numbers (sorted) and whether they are the ones
-- NOT wanted.
function H.nwbNumbersIn(msg)
  local lower, set, list = string.lower(msg), {}, {}
  for num in string.gmatch(lower, "%d+") do
    local n = tonumber(num)
    if n >= 1 and n <= 20 then set[n] = true end
  end
  for a, b in string.gmatch(lower, "(%d+)%-(%d+)") do
    a, b = tonumber(a), tonumber(b)
    if a > b then a, b = b, a end
    for n = math.max(a, 1), math.min(b, 20) do set[n] = true end
  end
  for n in pairs(set) do list[#list + 1] = n end
  table.sort(list)
  local invert = false
  for _, w in ipairs(INVERT_WORDS) do
    if string.find(lower, "%f[%w]" .. w .. "%f[%W]") then invert = true; break end
  end
  return list, invert
end

-- Xius Layer Swap 1.0 and 1.0.1 named the layer in the chat line itself: "inv layer 4621-72594"
-- wants that one, "inv layer, not 4621-58389" any layer but that one. Newer versions send the
-- same in a note (see NOTE_PREFIX). Returns the wanted id, the avoided id (either may be nil).
function H.namedLayer(msg)
  if H.isSecret(msg) or type(msg) ~= "string" then return nil, nil end
  local lower = string.lower(msg)
  if not FOREVER then return nil, nil end   -- Classic chat carries NWB numbers, not ids
  local avoid = string.match(lower, "not%s+(%d%d%d+%-%d+)")
  for id in string.gmatch(lower, "(%d%d%d+%-%d+)") do
    if id ~= avoid then return id, avoid end
  end
  return nil, avoid
end

-- Forever, 1.10: the route at the end of the chat line - "inv layer <LS 1431 not 6782-1753>":
-- the asker's zone (its map id) and the layer it leaves, or "want <id>" for one layer. The line
-- arrives on time when the State.notes do not (10 Oct 2026), and a host answers only a route it can
-- read (see State.answer). Hosts from 1.0 on read "not <id>" / "want <id>" in it (namedLayer).
-- 1.14.2: the asker's map position closes the tag - "<LS 1429 not 7088-2 48.2,42.5>", percent of
-- the zone map with one decimal (a few yards), x then y - so a host that keeps its spot can judge
-- the distance without a hidden note. Hosts from 1.10 to 1.14.1 read the zone and the layer past
-- it (the zone is the first number, the layer sits after "not"/"want"); "48.2,42.5" matches no id.
function H.routeTag(msg)
  if not FOREVER or H.isSecret(msg) or type(msg) ~= "string" then return nil end
  local body = string.match(msg, "<LS([^<>]*)>")
  if not body then return nil end
  local px, py = string.match(body, "(%d+%.?%d*),(%d+%.?%d*)%s*$")
  local pos
  if px and py then
    local x, y = tonumber(px), tonumber(py)
    if x and y and x >= 0 and x <= 100 and y >= 0 and y <= 100 then pos = { x = x, y = y } end
  end
  -- 1.14.14: an ask for new State.layers only names the State.layers the asker has seen after the one it leaves
  local avoids = {}
  for id in string.gmatch(body, "not%s+(%d+%-%d+)") do avoids[#avoids + 1] = id end
  return { zone = string.match(body, "^%s*(%d+)%s") or string.match(body, "^%s*(%d+)%s*$"),
           want = string.match(body, "want%s+(%d+%-%d+)"), avoid = string.match(body, "not%s+(%d+%-%d+)"), avoids = avoids, pos = pos }
end

function H.routeText(zone, want, avoid, fx, fy, more)
  local parts = { "<LS" }
  if zone then parts[#parts + 1] = tostring(zone) end
  if want then parts[#parts + 1] = "want " .. want elseif avoid then parts[#parts + 1] = "not " .. avoid end
  -- more: the State.layers seen in the zone, after the one we leave - a host from 1.14.14 on any of them skips
  -- the ask; an older host reads the first "not" alone
  if not want and avoid and more then
    for _, id in ipairs(more) do parts[#parts + 1] = "not " .. id end
  end
  if zone and fx and fy then parts[#parts + 1] = string.format("%.1f,%.1f", fx * 100, fy * 100) end
  return table.concat(parts, " ") .. ">"
end

-- ---------------------------------------------------------------------------------------
-- may we invite right now?

-- Drop stale host-session tables so a long host night cannot grow forever.
function H.pruneHostSession(now)
  now = now or GetTime()
  local inviteTTL = PLAYER_COOLDOWN * 4
  for name, at in pairs(State.lastInvite) do
    if type(at) ~= "number" or now - at > inviteTTL then
      State.lastInvite[name] = nil
      if not State.invitePending[name] and not State.came[name] then
        State.hosted[name] = nil
      end
    end
  end
  for name, at in pairs(State.requestedAt) do
    if type(at) ~= "number" or now - at > 600 then
      State.requestedAt[name] = nil
    end
  end
  for name, note in pairs(State.notes) do
    local at = type(note) == "table" and (note.at or note.posAt or note.zoneAt)
    if type(at) ~= "number" or now - at > 600 then
      State.notes[name] = nil
    end
  end
  if Host.movedBy then
    for name, at in pairs(Host.movedBy) do
      if type(at) ~= "number" or now - at > (Host.MOVED_FOR or 1800) then
        Host.movedBy[name] = nil
      end
    end
  end
  -- State.askers is a session set (boolean). Cap by wiping the oldest half when over limit.
  local askerCount = 0
  for _ in pairs(State.askers) do
    askerCount = askerCount + 1
  end
  if askerCount > SESSION_NAME_CAP then
    local drop = math.floor(askerCount / 2)
    for name in pairs(State.askers) do
      if drop <= 0 then break end
      State.askers[name] = nil
      drop = drop - 1
    end
  end
end

function H.pendingCount()
  local now, n = GetTime(), 0
  H.pruneHostSession(now)
  for name, at in pairs(State.invitePending) do
    if now - at > PENDING_TTL then State.invitePending[name] = nil else n = n + 1 end
  end
  return n
end

-- The group as full names, without the player. nil when a member cannot be read.
function H.groupMembers()
  local list = Layer.partyScratch
  if wipe then wipe(list) else for i = #list, 1, -1 do list[i] = nil end end
  if not H.plainTrue(IsInGroup) then return list end
  if H.plainTrue(IsInRaid) then return nil end
  local units = Layer.PARTY_UNITS
  for i = 1, #units do
    local unit = units[i]
    if H.plainTrue(UnitExists, unit) then
      local name = H.fullName(unit)
      if not name then return nil end
      list[#list + 1] = name
    end
  end
  return list
end

-- 1.14.22: Pause State.hosting in combat (a user on CurseForge, 14 Nov 2026; Adam: an option, off to start). With the box on, a
-- host in combat invites nobody and answers no ask as State.hosting - canInvite says no, as on its break - and goes on by itself
-- after the fight. Host itself stays on; nothing more is sent, only less.
function Host.combatPause() return XiusLayerDB.combatPause == true end
function Host.paused()
  if not Host.combatPause() then return false end
  return H.inCombatSafe()
end

-- 1.14.25 (Adam, 15 Nov 2026; a user on CurseForge: a guest who joins takes the player off the dungeon list): while the
-- player is listed in the game's group finder, or queued in its dungeon finder where the client has one, a host invites
-- nobody and answers no ask as State.hosting - canInvite says no - and goes on by itself when the listing ends. Host stays on.
function Host.listed()
  if type(C_LFGList) == "table" and type(C_LFGList.HasActiveEntryInfo) == "function" then
    local ok, v = pcall(C_LFGList.HasActiveEntryInfo)
    if ok and not H.isSecret(v) and v == true then return true end
  end
  if type(GetLFGMode) == "function" then
    for category = 1, (type(NUM_LE_LFG_CATEGORYS) == "number" and NUM_LE_LFG_CATEGORYS or 0) do
      local ok, mode = pcall(GetLFGMode, category)
      if ok and not H.isSecret(mode) and (mode == "queued" or mode == "listed" or mode == "rolecheck" or mode == "proposal") then return true end
    end
  end
  return false
end

function H.canInvite()
  if State.ownAskWaiting() then return false, "our own ask waits for an invite" end
  if H.plainTrue(IsInInstance) then return false, "in an instance" end
  if Host.listed() then return false, "listed in the group finder" end
  if Host.paused() then return false, "in combat (Pause hosting in combat)" end
  local refreshing = Host.refreshing()
  if refreshing then
    return false, "the world refreshes " .. (refreshing == "soon" and "any moment now" or ("in " .. refreshing))
  end
  -- 1.14.12: a host on its break (Host.left) invites nobody, and so makes no claim either
  local pause = Host.left(GetTime())
  if pause then
    return false, Host.CAP .. " invites in " .. (Host.WINDOW / 60) .. " min - a break of " .. math.ceil(pause / 60) .. " min"
  end
  local members = H.groupMembers()
  if not members then return false, "in a raid or a group that cannot be read" end
  for _, name in ipairs(members) do
    if not State.hosted[name] then return false, "in a group with " .. name .. ", who was not invited by Xius Layer Swap" end
  end
  if #members > 0 and not UnitIsGroupLeader("player") then return false, "not the group leader" end
  if 1 + #members + H.pendingCount() >= PARTY_MAX then return false, "group is full - /xlayer kick clears it" end
  return true
end

function H.invite(name, source)
  if State.invitePending[name] then return end          -- an invite to this player is already out
  local now = GetTime()
  if now - State.lastInviteAt < INVITE_SPACING then
    C_Timer.After(INVITE_SPACING, function()
      if State.hosting then H.invite(name, source) end
    end)
    return
  end
  local ok, why = H.canInvite()
  if not ok then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", name, why, source)
    return
  end
  if H.inCombatSafe() then
    H.log("skip", name, "in combat", source)
    return
  end
  -- Call first; only start cooldown / State.invitePending state when InviteUnit actually ran.
  local called, err = pcall((C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit, name)
  H.log("invite", name, called and "called" or ("error: " .. tostring(err)), source)
  if not called then
    return
  end
  State.lastInviteAt, State.lastInvite[name], State.invitePending[name], State.hosted[name] = now, now, now, true
  if FOREVER and Send.restricted() then Host.sent[#Host.sent + 1] = now end
  State.watchUntil = now + WATCH_AFTER_INVITE
  State.stats.invites = State.stats.invites + 1
end

-- The client's own line for a refusal, with its "%s" (the name) taken out: every part of it in
-- the text. Reads in any language the client runs in.
function H.saysGlobal(text, global)
  local s = _G[global]
  if H.isSecret(s) or type(s) ~= "string" or not string.find(s, "%s", 1, true) then return false end
  local found = false
  for part in string.gmatch(s .. "%s", "(.-)%%s") do
    part = strtrim(part)
    if part ~= "" then
      if not string.find(text, part, 1, true) then return false end
      found = true
    end
  end
  return found
end

-- The game's State.answer when our invite cannot count: the asker sits in a group already (the one
-- refusal in the logs, 8 Oct 2026: "X is already in a group." - a guest of another host), or
-- another host's invite got there first. nil for anything else.
function H.refusal(text)
  local lower = string.lower(text)
  if string.find(lower, "already in a group", 1, true) or H.saysGlobal(text, "ERR_ALREADY_IN_GROUP_S") then
    return "already in a group"
  end
  if string.find(lower, "already been invited", 1, true) then return "already invited by another host" end
end

-- ---------------------------------------------------------------------------------------
-- host: chat and roster

UI.refresh = function() end
UI.refreshMini = function() end
UI.mini, UI.toggleMini = nil, nil

-- Several hosts hear the same ask, and the game lets one invite through; the others would only
-- put the asker on their cooldown, so the next ask goes unanswered (a user on CurseForge,
-- 9 Oct 2026: "invited by 4 different players at the same time and only one goes through ...
-- if I try to State.swap again no one invites me"). So a host waits a random moment first and says
-- "claim <asker>" out of sight before inviting. A claim from another host seen meanwhile means
-- that host invites, and this one stays free for the asker's next ask. Hosts older than 1.7
-- make no claim and invite at once; the game's "already been invited" then frees this host.
State.claims = {}                 -- [asker] = { by = host, at = GetTime() }

function H.sendClaim(name, where)
  local kind, channel = "CHANNEL", GetChannelName(LAYER_CHANNEL)
  if where == "guild" then kind, channel = "GUILD", nil end
  local res = Send.note(kind, channel, "claim " .. name)
  if res ~= nil then H.log("claim", name, tostring(res), where) end
end


-- 1.14, the option "Skip State.askers near you" (a user on CurseForge, 23 Oct 2026, farming a spot with
-- Host on): an asker within the distance is skipped, so a State.swap does not bring someone to the
-- spot this host farms. The asker's position State.came as a note of its own (see onNote); without
-- one - an older Xius Layer Swap, an ask in General, a note the game has not passed on yet - the ask
-- is skipped too, because a filter that lets through what it cannot read would invite exactly
-- the asker it is for. Each reason has its own log line, so a timing miss can be told from a
-- real skip. The host's own position is read now, at decision time, and never leaves this
-- client. Runs inside the claim delay (see claimThenInvite): a tagged ask is answered in the
-- frame its line arrives, and every asker's note a host ever logged State.came after its line.
function Near.check(name, where)
  local note = State.notes[name]
  local p = note and note.pos
  if not (p and note.posAt and note.posAt >= (State.requestedAt[name] or 0) - 5) then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", name, "no position in the ask", where)
    return false
  end
  local here = H.zoneOf("player")
  if not here then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", name, "own position unknown", where)
    return false
  end
  if p.ref ~= tostring(here) then
    -- in another zone the asker stays where it is when the State.swap moves it: never near (1.14.8)
    H.log("spot", name, "another zone (map " .. p.ref .. ")", where)
    return true
  end
  local mine = Near.read(p.kind == "posm" and "map" or "world")
  if not mine or mine.kind ~= p.kind then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", name, "own position unknown", where)
    return false
  end
  local d = math.floor(Near.between(p, mine) + 0.5)
  H.log("spot", name, d .. " yards", where, p.kind == "posm" and "from the line" or "from the note")
  if d < Near.yards() then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", name, "too close (" .. d .. " yards)", where)
    return false
  end
  return true
end

function H.claimThenInvite(name, where)
  -- Classic hosts (AutoLayer) make no State.claims; a whisper reached only us
  if not FOREVER or where == "whisper" then H.invite(name, where); return end
  local claimedStamp = GetTime()
  local near = Near.on()
  -- 1.14.5: where the realm refuses addon chat no claim can travel in a channel, and the asker's
  -- spot State.came in its line - the invite goes at once. The wait was the whole margin the auto-
  -- inviters on the asker's own layer won by (two of two invites in General, 7 Nov 2026, within
  -- 2 s). A guild claim may still travel, so the guild keeps the wait.
  local direct = Send.restricted() and where ~= "guild"
  local function go()
    if not State.hosting then Near.settle(name, false); return end
    if near then
      -- the asker's position note has had the delay to arrive; a skip here State.claims nothing, so it
      -- holds back no other host, and the asker is told that this host does not invite it
      if not Near.check(name, where) then Near.settle(name, false); return end
      Near.settle(name, true)
    end
    local c = State.claims[name]
    if c and c.at >= claimedStamp - 0.5 then
      H.log("yield", name, c.by, string.format("claimed %.1f s ago", GetTime() - c.at), where)
      return
    end
    -- a host that cannot invite makes no claim: it would only hold back a host that can (1.10)
    if State.invitePending[name] then return end
    local ok, why = H.canInvite()
    if not ok then
      State.stats.skipped = State.stats.skipped + 1
      H.log("skip", name, why, where)
      return
    end
    H.sendClaim(name, where)
    H.invite(name, where)
    UI.refresh()
  end
  -- with the box on the delay never runs under NOTE_WAIT: an asker's note lands after its line
  -- (32 of 32 logged, up to 0.26 s), and a check in the line's frame would never see it
  local delay = direct and 0 or (near and (NOTE_WAIT + math.random() * (CLAIM_WAIT - NOTE_WAIT)) or (math.random() * CLAIM_WAIT))
  if delay > 0 then C_Timer.After(delay, go) else go() end
end


State.answer = nil
State.onSame = nil
State.onHeard = nil
State.onEcho = nil

-- With Host off, asks are still counted (the panel says how many asked - Adam, 8 Oct 2026) but
-- never answered. A whisper only counts while State.hosting: to anyone else "inv" is not a layer ask.
-- Every Xius Layer Swap user who hears an ask says so to the asker, out of sight: its layer, its zone,
-- and whether it hosts (Adam, 8 Oct 2026: the layer channel State.held 46-56 players and hardly a host;
-- the asker's UI.panel can now say how many Xius Layer Swap users heard it and whether any of them hosts).
-- Only an asker whose zone note is in reads it (1.4 on) - so the reply waits a moment for the
-- note, as the host does - and only once in a while per asker. Same way back as the ask State.came.
-- Only a user in the asker's zone replies (Adam, 11 Oct 2026): only a host there can move the
-- asker, and every user answering every ask to the whole channel, from any zone, was traffic the
-- asker could not use - our own replies State.came back 95-180 s late that day.
State.heardAt = {}              -- [First Surname] = GetTime() of our last reply to them

-- tag: the route the ask carries in its line (1.10, see routeTag), so the asker reads the reply
-- and its zone is known at once - no note to wait for.
-- host: the 4th field of the reply - nil says what State.hosting says now; a host that skips State.askers
-- near it answers "-" for an ask it does not invite (1.14), the same as any Host-off user sends.
-- at: the time of the line a State.held-back reply answers, so its 10 s cooldown counts from the ask
-- and not from the delayed send (the asker's own cooldown is 10 s too: a re-ask the moment its
-- button lights must be answered)
function H.replyHeard(where, sender, tag, host, at)
  local function send(zone)
    local here = H.zoneOf("player")
    if not zone then return end
    if where == "layer" and not (here and tostring(here) == tostring(zone)) then return end
    if State.heardAt[sender] and GetTime() - State.heardAt[sender] < HEARD_COOLDOWN then return end
    local kind, channel = "GUILD", nil
    if where == "layer" then kind, channel = "CHANNEL", GetChannelName(LAYER_CHANNEL)
    elseif where == "direct" then kind, channel = "WHISPER", Who.from[sender] or sender end
    if Send.comms[kind] == "refused" then return end
    State.heardAt[sender] = at or GetTime()
    local flag = host
    if flag == nil then flag = State.hosting end
    -- a host that cannot invite now answers like a Host-off user: on its break (Host.left, 1.14.12), and from
    -- 1.14.19 in someone else's group, with its own ask waiting or its group full (canInvite) - State.askers counted
    -- such hosts and waited for invites that could not come (12 Nov 2026, live: hosts on other State.layers heard
    -- ask after ask and never invited)
    if flag and not H.canInvite() then flag = false end
    local text = "heard " .. sender .. "|" .. (State.current or "-") .. "|" .. (H.zoneOf("player") or "-") .. "|" .. (flag and "h" or "-")
    local res = Send.note(kind, channel, text)
    if res ~= nil then H.log("heard", sender, text, tostring(res)) end
  end
  if tag then send(tag.zone); return end
  C_Timer.After(NOTE_WAIT, function()
    local note = State.notes[sender]
    if note and note.zoneAt and GetTime() - note.zoneAt <= NOTE_TTL then send(note.zone) end
  end)
end

-- A reply State.held back in onChat (a host with the box on) goes out once, when the ask is settled:
-- "h" when this host answers it like any other ask, "-" when it skips it. Nothing after the
-- first call sends a second one.
Near.settle = function(sender, host)
  local heldAsk = Near.later[sender]
  if not heldAsk then return end
  Near.later[sender] = nil
  H.replyHeard(heldAsk.where, sender, heldAsk.tag, host, heldAsk.at)
end

function H.onChat(where, msg, sender)
  if not State.hosting and where == "whisper" then return end
  if H.isSecret(sender) or type(sender) ~= "string" or sender == "" then
    if State.hosting then H.log("skip", "?", "sender not readable", where) end
    return
  end
  sender = H.withRealm(sender)
  -- NWB and AutoLayer post lines of their own with the word "layer" in them
  if not H.isSecret(msg) and type(msg) == "string" and (string.find(msg, "^%[NWB%]") or string.find(msg, "^%[AutoLayer%]")) then
    return
  end
  -- Classic: AutoLayer's TBC header carries the asker's zone; its Era prefix ("<AZ> ") is dropped
  local scope
  if not FOREVER and not H.isSecret(msg) and type(msg) == "string" then
    local z, body = string.match(msg, "^<AL%d+V%d+_%d+_%d+Z(%d+)>%s*(.*)$")
    if z then scope, msg = z, body else msg = string.gsub(msg, "^<%w+> ", "") end
  end
  local wants, reason = H.isRequest(msg, where)
  if not wants then
    if State.hosting and where ~= "general" and where ~= "guild" then H.log("ignored", sender, reason, where) end
    return
  end
  local own = sender == H.fullName("player")
  -- 1.14.12, live Forever (the realm refuses addon chat): a host answers only the players who ask
  -- through Xius Layer Swap (out of sight), whisper this host or ask in the guild. A line in General or a
  -- channel reaches every host around, and with no claim travelling there several of them invite the
  -- same player at once - an invite the player never asked Xius Layer Swap for, and the kind that gets
  -- reported (players told of Blizzard silences for "spamming group invites", CurseForge, 10 Nov 2026).
  -- Such a line is not counted and not logged.
  if FOREVER and not own and Send.restricted() and where ~= "direct" and where ~= "whisper" and where ~= "guild" then return end
  -- 1.14.14: a Xius Layer Swap that has not read its own layer reads it from the units in view the moment an ask
  -- arrives - after a zone border nothing reads them again by itself, and a host that stands still then
  -- skips every ask. Never within BORDER_QUIET of a border (Who.rescan).
  if FOREVER and not own and not State.current then Who.rescan() end
  if own then
    Send.echo(where, msg)
    Near.echoLine(msg)
  else
    State.stats.requests = State.stats.requests + 1
    if not State.askers[sender] then State.askers[sender], State.stats.askers = true, State.stats.askers + 1 end
  end
  State.requestedAt[sender] = GetTime()
  H.log("request", sender, string.sub(msg, 1, 120), where, (not State.hosting) and "host off" or nil)
  if not own and FOREVER and (where == "layer" or where == "guild" or where == "direct") then
    if State.hosting and Near.on() then
      -- the reply waits for the verdict (1.14): the asker reads one reply per user, so it has to
      -- carry whether this host invites it; a timer settles it in any case
      Near.later[sender] = { where = where, tag = H.routeTag(msg), at = GetTime() }
      C_Timer.After(CLAIM_WAIT + 1, function() Near.settle(sender, State.hosting) end)
    else
      H.replyHeard(where, sender, H.routeTag(msg))
    end
  end
  if not State.hosting then UI.refresh(); return end
  if own then H.log("skip", sender, "own message", where); return end
  local last = State.lastInvite[sender]
  if last and GetTime() - last < PLAYER_COOLDOWN then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", sender, "invited less than " .. PLAYER_COOLDOWN .. " s ago", where)
    Near.settle(sender, State.hosting)
    return
  end
  local movedAt = Host.movedBy[sender]
  if movedAt and GetTime() - movedAt < Host.MOVED_FOR then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", sender, "its group moved us " .. math.floor((GetTime() - movedAt) / 60) .. " min ago", where)
    Near.settle(sender, State.hosting)
    return
  end
  local want, avoid = H.namedLayer(msg)
  local note = State.notes[sender]
  local plainAsk = string.lower(strtrim(msg))
  plainAsk = plainAsk == "inv layer" or (not FOREVER and string.find(plainAsk, "^inv layer[%d%s,%-]*$") ~= nil)
  if not (want or avoid) and not (note and note.at and GetTime() - note.at <= NOTE_TTL) and plainAsk then
    -- Xius Layer Swap's own line, its note not here yet: give it a moment
    C_Timer.After(NOTE_WAIT, function() State.answer(where, msg, sender, scope) end)
    return
  end
  State.answer(where, msg, sender, scope)
end

-- An asker on this host's own layer: skipped, and told so out of sight, so it knows a host heard it and why no
-- invite comes (instead of two minutes of waiting).
function Host.sameSkip(sender, where, zone, note, layer, why)
  State.stats.skipped = State.stats.skipped + 1
  H.log("skip", sender, "already on our layer " .. layer .. (why or ""), where)
  Near.settle(sender, State.hosting)
  local to = (where == "direct" and Who.from[sender]) or (note and note.from)
  -- 1.14.22: a host that cannot invite now (its break, combat with Pause State.hosting in combat, someone else's group) sends no
  -- "same", which the asker counts as State.hosting; its heard reply, "-" with its layer, already says it is on the asker's
  if zone and to and H.canInvite() then
    local res = Send.note("WHISPER", to, "same")
    if res ~= nil then H.log("note", "same to " .. sender, tostring(res)) end
  end
end

-- 1.14.14: an ask for new State.layers only names, after the layer it leaves, the State.layers the asker has seen in the zone, and a
-- host on one of them skips it. 1.14.22: the re-ask without them (Who.anyway) meets them as well - the host keeps them
-- with the layer left (Host.leaves) - so a host that has read its layer by then does not invite onto a layer seen.
function Host.seenSkip(sender, where, avoids, why)
  if not (avoids and State.current) then return false end
  for i = 2, #avoids do
    if Layer.same(avoids[i], State.current) then
      State.stats.skipped = State.stats.skipped + 1
      H.log("skip", sender, "on a layer the asker has seen " .. avoids[i] .. (why or ""), where)
      Near.settle(sender, State.hosting)
      return true
    end
  end
  return false
end

-- 1.14.19: the layer each asker said it leaves, kept Host.REASK_FOR seconds. An asker asks a host that has not read its
-- layer once more without that layer (Who.anyway), so it invites; such a host read its own layer only when the
-- ask State.came (13 Nov 2026, live: it invited the re-ask from the asker's own layer and read it a second later).
-- Now the re-ask still meets the same-layer check: an unread host reads the units around it for up to
-- Host.REASK_STEP * (Host.REASK_READS + 1) seconds first, and invites as before when it still cannot tell.
Host.leaves, Host.REASK_FOR, Host.REASK_STEP, Host.REASK_READS = {}, 30, 0.5, 3

-- The State.answer to a request that passed the checks: a host is only any use on another layer
-- than the one the asker is leaving, and only on the layer the asker named.
State.answer = function(where, msg, sender, scope)
  if not State.hosting then Near.settle(sender, false); return end
  if not FOREVER then
    -- TBC: an invite from a leader in another zone does not move the asker (AutoLayer 1.9.6)
    local here = TBC and scope and scope ~= "0" and H.mapHere()
    if here and here ~= scope then
      State.stats.skipped = State.stats.skipped + 1
      H.log("skip", sender, "asks from another zone (map " .. scope .. ", we are on " .. here .. ")", where)
      return
    end
    -- AutoLayer's numbers: only a host on one of the NWB State.layers asked for (or not on the ones
    -- ruled out) is any use
    local numbers, invert = H.nwbNumbersIn(msg)
    if #numbers > 0 then
      local mine = H.nwbLayer()
      local listed = false
      for _, n in ipairs(numbers) do if n == mine then listed = true end end
      local note = State.notes[sender]
      local noted = note and note.at and GetTime() - note.at <= NOTE_TTL   -- a Xius Layer Swap asker: its note decides below
      if (mine and listed == invert) or (not mine and not noted) then
        State.stats.skipped = State.stats.skipped + 1
        H.log("skip", sender, (invert and "not " or "wants ") .. "NWB layer " .. table.concat(numbers, ",") ..
          ", we are on " .. (mine and ("Layer " .. mine) or "an NWB layer we do not know"), where)
        return
      end
    end
  end
  local want, avoid = H.namedLayer(msg)
  local note = State.notes[sender]
  -- Forever: the game moves a guest only to a host in the guest's own zone. Measured 7-9 Oct
  -- 2026 with the host's zone read from the group: every host in another zone moved nobody (6
  -- of 6 by 10 Oct). A Xius Layer Swap asker names its zone - in the line from 1.10 (the tag), in a
  -- note from 1.4 - and a host elsewhere stays out, so the asker is not sent into a group that
  -- changes nothing (a user on CurseForge, 10 Oct 2026).
  local tag = H.routeTag(msg)
  local zone
  if tag then
    zone, want, avoid = tag.zone, tag.want, tag.avoid
    if tag.pos then Near.fromTag(sender, tag, sender); note = State.notes[sender] end
  elseif FOREVER and note and note.zoneAt and GetTime() - note.zoneAt <= NOTE_TTL then
    zone = note.zone
  end
  -- 1.14.8 invited State.askers from the realm search in any zone; measured 8 Nov 2026 23:21 on live, the
  -- game moved nobody (a host in Elwynn, the asker in Westfall). Own zone only again, by any route.
  if zone then
    local here = H.zoneOf("player")
    if not here then
      State.stats.skipped = State.stats.skipped + 1
      H.log("skip", sender, "own zone unknown (the asker is on map " .. zone .. ")", where)
      Near.settle(sender, State.hosting)
      return
    end
    if tostring(here) ~= zone then
      State.stats.skipped = State.stats.skipped + 1
      H.log("skip", sender, "asks from another zone (map " .. zone .. ", we are on " .. here .. ")", where)
      Near.settle(sender, State.hosting)
      return
    end
  elseif FOREVER and where ~= "whisper" and where ~= "general" then
    -- 1.10: no zone, no invite. Before, a host whose note had not come invited anyway, from
    -- wherever it stood (10 Oct 2026: the State.notes State.came minutes late, and every invite that day
    -- State.came from another zone). General is the zone's own channel, so its State.askers stand in ours;
    -- a whisper asked this host by name.
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", sender, "no zone in the ask", where)
    Near.settle(sender, State.hosting)
    return
  end
  if not tag and not (want or avoid) and note and note.at and GetTime() - note.at <= NOTE_TTL then
    want, avoid = note.want, note.avoid
  end
  local now, reask, seen = GetTime(), nil, nil
  local left = Host.leaves[sender]
  if avoid then
    -- 1.14.22: with the State.layers the asker has seen (Only new State.layers), which its re-ask does not name either
    Host.leaves[sender] = { layer = avoid, at = now, seen = tag and tag.avoids or nil }
  elseif want then
    Host.leaves[sender] = nil
  elseif left and now - left.at <= Host.REASK_FOR then
    -- only the hidden re-ask (Who.anyway) carries the seen State.layers; a whisper typed by hand meets the same-layer check
    -- alone, as before 1.14.22
    reask, seen = left.layer, (where == "direct") and left.seen or nil
  end
  if want and not Layer.same(want, State.current) then
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", sender, "wants " .. want .. ", we are on " .. (State.current or "an unknown layer"), where)
    Near.settle(sender, State.hosting)
    return
  end
  if avoid and not State.current then
    -- the asker leaves a layer this host cannot rule out standing on: an invite from that very
    -- layer changes nothing, so it waits for an ask a host on another layer answers (1.9)
    State.stats.skipped = State.stats.skipped + 1
    H.log("skip", sender, "own layer unknown (the asker leaves " .. avoid .. ")", where)
    if State.hosting then Layer.want("a request") end   -- read by the time the asker asks again
    Near.settle(sender, State.hosting)
    return
  end
  if avoid and Layer.same(avoid, State.current) then
    Host.sameSkip(sender, where, zone, note, avoid)
    return
  end
  -- 1.14.14: an ask for new State.layers only - this host stands on a layer the asker has seen
  if Host.seenSkip(sender, where, tag and tag.avoids) then return end
  if reask then
    local AGAIN = " (asked again without it)"
    if State.current then
      if Layer.same(reask, State.current) then Host.sameSkip(sender, where, zone, note, reask, AGAIN); return end
      if Host.seenSkip(sender, where, seen, AGAIN) then return end
    else
      local tries = 0
      local function decide()
        if not State.hosting then Near.settle(sender, false); return end
        if not State.current and tries < Host.REASK_READS then
          tries = tries + 1
          Who.rescan()
          C_Timer.After(Host.REASK_STEP, decide)
          return
        end
        if State.current and Layer.same(reask, State.current) then Host.sameSkip(sender, where, zone, note, reask, AGAIN)
        elseif not Host.seenSkip(sender, where, seen, AGAIN) then H.claimThenInvite(sender, where) end
      end
      C_Timer.After(Host.REASK_STEP, decide)
      return
    end
  end
  H.claimThenInvite(sender, where)
end

-- A note from an asker: kept a few seconds for the chat line that follows it. The asker
-- sends the note first, so it is normally here before the line; one that comes after is
-- logged, to see whether that ever happens.
function H.onNote(text, sender)
  if H.isSecret(text) or H.isSecret(sender) or type(text) ~= "string" or type(sender) ~= "string" then return end
  -- Forever: "First Surname-Realm" -> "First Surname"; Classic keeps "Name-Realm"
  local name = FOREVER and string.match(sender, "^([^%-]+)") or H.withRealm(sender)
  if not name then return end
  if name == H.fullName("player") then
    H.log("note", "came back", text)
    State.onEcho(text)
    Near.echo(text)
    return
  end
  -- another host State.claims an asker (see claimThenInvite)
  local claimed = string.match(text, "^claim (.+)$")
  if claimed then
    State.claims[claimed] = { by = name, at = GetTime() }
    if State.hosting then H.log("claimed", claimed, name) end
    return
  end
  -- a Xius Layer Swap user heard our ask: "heard <asker>|<layer>|<zone>|<h or ->" (see replyHeard)
  local target, layer, zone, host = string.match(text, "^heard (.-)|([^|]*)|([^|]*)|([^|]*)$")
  if target then
    if target == H.fullName("player") then
      Who.from[name] = sender   -- the name as the game gives it, for a whisper back (Who.anyway)
      State.onHeard(name, layer ~= "-" and layer or nil, zone ~= "-" and zone or nil, host == "h")
    end
    return
  end
  -- the asker's position (1.14): "pos <zone map id> <x> <y>" in yards, kept with the asker's other
  -- State.notes for a host that skips State.askers near it (Near.check). Only a note of this host's own kind
  -- counts ("pos" = world yards, "posm" = map yards): two frames are never compared. Hosts
  -- older than 1.14 drop it below, at the gate that drops anything but want, not and any.
  local pKind, pRef, px, py = string.match(text, "^(pos%a?) (%d+) (%-?%d+) (%-?%d+)$")
  if pKind then
    local was = State.notes[name]
    -- only this host's own frame, and only yards a zone can hold (world coordinates stay within
    -- about 20,000): anything else is no position, and a filter without one fails closed
    local x, y = tonumber(px), tonumber(py)
    local pos = ((pKind == "pos" or pKind == "posm") and x and y and math.abs(x) <= 100000 and math.abs(y) <= 100000)
      and { kind = pKind, ref = pRef, x = x, y = y } or nil
    -- a note of neither kind leaves a position the line already gave (1.14.2)
    local posAt = pos and GetTime() or nil
    if not pos and was and was.pos then pos, posAt = was.pos, was.posAt end
    State.notes[name] = { want = was and was.want, avoid = was and was.avoid, at = was and was.at,
                    zone = was and was.zone, zoneAt = was and was.zoneAt, from = sender,
                    pos = pos, posAt = posAt }
    if State.hosting then
      local late = State.requestedAt[name] and GetTime() - State.requestedAt[name] < NOTE_TTL
      H.log("note", name, text, late and "after the chat line" or nil)
    end
    return
  end
  local kind, id = string.match(text, "^(%a+)%s*(%S*)$")
  id = (id ~= "" and id) or nil
  -- a host in our zone on our layer heard our ask (see State.answer)
  if kind == "same" then State.onSame(name); return end
  -- the asker's zone, a note of its own just before the layer note (1.4): hosts older than
  -- that read only want/not/any and go on as before
  local old = State.notes[name]
  if kind == "zone" then
    State.notes[name] = { want = old and old.want, avoid = old and old.avoid, at = old and old.at,
                    zone = id, zoneAt = GetTime(), from = sender,
                    pos = old and old.pos, posAt = old and old.posAt }
    return
  end
  if kind ~= "want" and kind ~= "not" and kind ~= "any" then return end
  State.notes[name] = { want = kind == "want" and id or nil, avoid = kind == "not" and id or nil, at = GetTime(),
                  zone = old and old.zone, zoneAt = old and old.zoneAt, from = sender,
                  pos = old and old.pos, posAt = old and old.posAt }
  if State.hosting then
    local late = State.requestedAt[name] and GetTime() - State.requestedAt[name] < NOTE_TTL
    H.log("note", name, text, late and "after the chat line" or nil)
  end
end

-- How long a guest stays: someone who leaves within seconds believes the move holds after
-- leaving; the phase API could not tell who was moved (beta 26 Sep 2026: 4 of 4 guests read
-- "same shard" at the join and 5 s later).
State.guestSince = {}           -- [fullName] = GetTime() of the join, while in our group

-- An invite from while we State.hosted can be accepted long after (160 s on 11 Oct 2026). Accepted
-- with Host off by then, it is undone: no Xius Layer Swap group with Host off (Adam, 11 Oct 2026).
function H.onRoster()
  local members = H.groupMembers()
  if not members then return end
  local names, present, now = {}, {}, GetTime()
  for _, name in ipairs(members) do
    names[#names + 1] = name
    present[name] = true
    if not State.hosting and State.hosted[name] and not State.came[name] and State.lastInvite[name] and now - State.lastInvite[name] <= LATE_ACCEPT
       and not H.inCombatSafe() and H.plainTrue(UnitIsGroupLeader, "player") then
      State.invitePending[name], State.hosted[name] = nil, nil
      local ok, err = pcall((C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit, name)
      H.log("kick", name, ok and "called" or tostring(err), "accepted with Host off")
      H.say(name .. " accepted an invite from before Host was turned off - removed from the group.")
    elseif State.invitePending[name] then
      State.invitePending[name], State.came[name] = nil, true
      State.stats.joined = State.stats.joined + 1
      State.guestSince[name] = now
      Host.joinedOn[name] = State.current
      H.log("joined", name, string.format("%.1f s after the invite", now - (State.lastInvite[name] or now)))
    end
  end
  for name, since in pairs(State.guestSince) do
    if not present[name] then
      State.guestSince[name] = nil
      Host.lastLeft = { name = name, at = now }
      H.log("guestLeft", name, string.format("%d s after joining", math.floor(now - since + 0.5)))
    end
  end
  H.log("roster", table.concat(names, ", "), #members)
  UI.refresh()
end

-- The players Xius Layer Swap invited, out of the group. Returns how many.
-- Only in a group we lead: in another host's group (our own State.swap) the leader may be someone we
-- once invited, and a guest removed is forgotten, so the next Host off does not try again.
function H.removeHosted(why)
  if H.inCombatSafe() then return 0 end
  local members = H.groupMembers() or {}
  if #members == 0 or not H.plainTrue(UnitIsGroupLeader, "player") then return 0 end
  local n = 0
  for _, name in ipairs(members) do
    if State.hosted[name] then
      local ok, err = pcall((C_PartyInfo and C_PartyInfo.UninviteUnit) or UninviteUnit, name)
      H.log("kick", name, ok and "called" or tostring(err), why)
      State.hosted[name], State.came[name], State.invitePending[name] = nil, nil, nil
      n = n + 1
    end
  end
  return n
end

function H.kickHosted()
  local n = H.removeHosted("/xlayer kick")
  H.say(n == 0 and "nobody to remove." or ("removed " .. n .. " hosted player(s)."))
end

-- 1.14.7: Host is on at every login, and the player's off lasts until the logout (Adam, 8 Nov 2026:
-- the requests by hidden whisper reach only Xius Layer Swap users, so every one of them who hosts is a way
-- out for the next asker). The off is kept across a /reload, which is no logout. While it is off, the
-- UI.panel's status line says why it is on - in the panel, not in chat (Adam, 8 Nov 2026).
-- 1.14.25 (Adam, 15 Nov 2026, the final rule): a player's own ask turns Host on and holds it on while the ask runs and
-- for 4 min after a State.swap that worked (Host.LOCK_FOR, never added up); a player who had Host off gets it off again by
-- itself afterwards (Host.release). 1.14.22 State.held it 8 min and needed Host on to ask; 1.14.23 left it free.
function H.setHosting(on)
  State.hosting = on
  XiusLayerDB.hosting = on and true or false
  H.log("hosting", State.hosting and "on" or "off")
  if not on then
    local n = H.removeHosted("host off")
    if n > 0 then H.say("Host off: removed " .. n .. (n == 1 and " player" or " players") .. " Xius Layer Swap invited.") end
  end
  -- only ever reached from a slash command or a click, so a hardware event is behind it:
  -- the one place a channel can be joined
  Send.joins()
  Layer.syncOptions()
  UI.refresh()
end

-- ---------------------------------------------------------------------------------------
-- which layer is this?
--
-- The game has no layer API. A creature's GUID is Creature-0-[server]-[map]-[zoneUID]-[npc]-
-- [spawn], and server + zoneUID change when the world is refreshed (measured 19 Sep 2026:
-- three different pairs in Elwynn in one evening, and one of them State.came back unchanged).
-- Pets carry the pair of the place they were summoned, so only creatures are read, and a
-- layer is only believed when two different creatures agree.

State.layers = {}               -- [id] = { id, n, letter, zone, first, last }; kept in SavedVariables, times are time()
State.layerCount = 0
-- The entry a reading belongs to: a layer already known in this zone keeps its first id.
function Layer.canon(id)
  if not FOREVER or id == nil or State.layers[id] then return id end
  local zone = Layer.zone()
  for other, l in pairs(State.layers) do
    if l.zone == zone and Layer.key(other) == Layer.key(id) then return other end
  end
  return id
end
State.votes, State.votedGuid = {}, {}
State.evictAt = nil

State.swap = nil -- the running request: { at, from, inviter, joinedAt }
State.swapGroup = false
State.leftInfo = nil
-- In the beta, leaving the host's group undid the State.swap (19 and 24 Sep 2026). On live Forever the new
-- layer stays (9 Nov 2026 10:55 and 11:48, 10 Nov 13:10), so from 1.14.14 Xius Layer Swap leaves the group of a
-- Xius Layer Swap host by itself Layer.LEAVE_AFTER seconds after the move is confirmed, and the host is free for
-- the next player. A group joined on an invite sent by hand (no reply to our ask) is left to the player.
State.notice, State.noticeUntil = nil, nil
State.held = nil -- { host, from, to } after a State.swap, while in the host's group
-- whole seconds until the host's group is left, for the panel's line
function Layer.leaveIn(now) return math.max(1, math.ceil(((State.held and State.held.leaveAt) or now) - now)) end

function H.layerLabel(id)
  local l = id and (State.layers[id] or State.layers[Layer.canon(id)])
  if not l then return "Unknown layer" end
  if l.nwb and not FOREVER then return "Layer " .. l.nwb end
  return "Layer " .. l.letter
end

-- A layer we have stood on for a while takes NWB's number: NWB itself records nothing for
-- 180 s after a group join, and needs a moment after a move. The number belongs to one layer
-- of the zone at a time (NWB renumbers when it learns a new layer).
State.currentSince, State.joinedGroupAt = 0, -1000
State.lastShardAt = -1000
function H.noteNwb()
  local n = H.nwbLayer()
  local l = n and State.current and State.layers[State.current]
  if not l or l.nwb == n then return end
  local now = GetTime()
  if now - State.currentSince < 20 or now - State.joinedGroupAt < 180 then return end
  for id, other in pairs(State.layers) do
    if not Layer.same(id, State.current) and other.nwb == n and other.zone == l.zone then other.nwb = nil end
  end
  l.nwb = n
end

function H.letterFor(n)
  if n <= 26 then return string.char(64 + n) end
  return tostring(n)
end

function H.forgetSightings()
  State.votes, State.votedGuid = {}, {}
end

-- 9 Nov 2026, live, 11:48: 0.3 s after the game moved the player, the nameplates still State.held creatures of
-- the layer just left, and a scan read them as the player's layer - "Layer C" for 17 s, and no
-- "swapped". The creatures in view when the game moves a player whose layer was known are the old
-- layer's: they do not count for STALE_FOR seconds (a creature of the new layer has another GUID).
Layer.STALE_FOR = 10
-- 1.14.27: how many units of the layer just left are still in view 1, 2 and 3 s after a transfer - logged once, to learn
-- whether Layer.STALE_FOR can be shorter (survivors mean the player was not moved)
Layer.SHARD_QUIET = 3
function Layer.markShard()
  local guids = {}
  for guid in pairs(State.votedGuid) do guids[guid] = true end
  local plates = Layer.NAMEPLATE_UNITS
  for i = 1, 40 do
    local guid = H.unitGUIDSafe(plates[i])
    if guid then guids[guid] = true end
  end
  local gT = H.unitGUIDSafe("target")
  if gT then guids[gT] = true end
  local gM = H.unitGUIDSafe("mouseover")
  if gM then guids[gM] = true end
  Layer.shardSeen = guids
end
function Layer.markStale(secs)
  if not State.current then return end
  local guids = {}
  for guid in pairs(State.votedGuid) do guids[guid] = true end
  local function add(unit)
    local guid = H.unitGUIDSafe(unit)
    if guid then guids[guid] = true end
  end
  for i = 1, 40 do add("nameplate" .. i) end
  add("target")
  add("mouseover")
  Layer.stale = { untilAt = GetTime() + (secs or Layer.STALE_FOR), guid = guids }
  return true
end

function H.setNotice(text, seconds)
  State.notice, State.noticeUntil = text, GetTime() + (seconds or 30)
end

-- Safe auto-leave helper: guards against combat lockdown, instances, raids, and non-State.swap groups.
-- If triggered during combat lockdown, defers until PLAYER_REGEN_ENABLED while still in State.swapGroup.
function Layer.safeAutoLeave(reason)
  if not State.swapGroup then return false, "not a swap group" end
  if not IsInGroup() then return false, "not in a group" end
  if type(IsInRaid) == "function" and IsInRaid() then return false, "in a raid" end
  if type(IsInInstance) == "function" then
    local okI, inside = pcall(IsInInstance)
    if okI and inside then return false, "in an instance" end
  end
  if H.inCombatSafe() then
    ns.EnsureServices()
    local why = reason or "autoLeave"
    if Svc.combat and Svc.combat.Defer then
      Svc.combat:Defer("XiusLayerAutoLeave", function()
        if State.swapGroup and Layer.autoLeave() then
          Layer.safeAutoLeave(why)
        end
      end)
    else
      Layer.leaveAfterCombat = why
    end
    H.log("autoLeave", "deferred", "in combat")
    return false, "in combat"
  end
  Layer.leaveAfterCombat = nil
  local ok, err = pcall(H.leaveParty)
  return ok, err
end

-- Hard fallback timer (~9 s after joining a Layer Swap host group): ensures we still leave cleanly
-- even if no nearby NPCs or shard transfer events confirm the new layer ID.
function Layer.scheduleAutoLeaveFallback(joined)
  if not (joined and joined.joinedAt and joined.inviter) then return end
  C_Timer.After(Layer.FALLBACK_LEAVE, function()
    if State.swap ~= joined or not State.swapGroup or not Layer.autoLeave() then return end
    if State.held then return end
    if Who.borderAt and Who.borderAt >= joined.joinedAt - 1 then return end
    joined.leftEarly = true
    H.log("autoLeave", joined.inviter, "fallback", string.format("%.1f s after joining (no layer read)", GetTime() - joined.joinedAt))
    Layer.safeAutoLeave("fallback")
  end)
end

-- The host's group of a State.swap that worked is left Layer.LEAVE_AFTER seconds from now (Auto leave): after the move, and
-- (1.14.22) when Auto leave is ticked again - or the options page reset - while the player stays in such a group. Only
-- this very group: left by hand and in the next host's group by then, that group has its own wait; Auto leave
-- unticked meanwhile takes h.auto away (the options page).
-- 1.14.27 (Adam, 17 Nov 2026): after a State.swap the wait counts from the join (joinedAt) - a layer read later than
-- Layer.LEAVE_AFTER after the join leaves the group at once. Ticked again or reset: the full wait from now.
function Layer.leaveSoon(h, now, joinedAt)
  if not h then return end
  local wait = Layer.LEAVE_AFTER
  if joinedAt then wait = math.max(0.2, joinedAt + Layer.LEAVE_AFTER - now) end
  h.auto, h.manual, h.leaveAt = true, nil, now + wait
  local at = h.leaveAt   -- a wait started again (Auto leave unticked and ticked) cancels the one before
  C_Timer.After(wait, function()
    if State.swapGroup and State.held == h and h.auto and h.leaveAt == at and Layer.autoLeave() and IsInGroup() then
      Layer.safeAutoLeave("moved")
    end
  end)
end

-- 1.14.27: the game moved us (SHARD_TRANSFER in the host's group) but the new layer is not read by Layer.LEAVE_AFTER
-- after the join: the group of a Layer Swap host is left all the same (Auto leave), and the verdict follows on the
-- layer read after the group ended (Layer.keep). A verdict that State.came first has its own wait (Layer.leaveSoon).
function Layer.leaveAfterTransfer()
  local s = State.swap
  if not (Layer.autoLeave() and State.swapGroup and s and s.joinedAt and s.inviter) then return end
  C_Timer.After(math.max(0.2, s.joinedAt + Layer.LEAVE_AFTER - GetTime()), function()
    -- not after a zone border crossed in the group: that fires the transfer too, and is no move
    if State.swap == s and State.swapGroup and Layer.autoLeave() and IsInGroup() and not (Who.borderAt and Who.borderAt >= s.joinedAt - 1) then
      s.leftEarly = true
      H.log("autoLeave", s.inviter, "unread", string.format("%.1f s after joining, the new layer not read yet", GetTime() - s.joinedAt))
      Layer.safeAutoLeave("transferUnread")
    end
  end)
end

-- The request worked: say so, and hand the host their group back. copy (1.14.15): the creatures read after
-- the world UI.refresh carry the number we asked from and another second part than at the join (Layer.copied) -
-- another layer under the same number, so the entry and its letter stay and only the verdict changes.
function Layer.worked(id, now, copy)
  -- the copy line names the whole ids read, so a second such move does not read "from 7086-7 to 7086-7"
  H.log("swapped", copy and State.swap.rawFrom or State.swap.from, copy or id, string.format("%.1f s after joining%s%s", now - State.swap.joinedAt,
    State.swap.want and (", asked for " .. State.swap.want) or "", copy and ", same number" or ""))
  Host.recordFromLayer(State.swap.from)
  -- not for a move within the number (copy): our layer and the one left look the same, so "its layer" tells nothing
  if not copy then Who.avoidHost(State.swap.inviter, id, Who.MOVER_FOR) end
  -- "did not move you" may have been said moments before (creatures that disagreed): the host did move us
  if State.swap.sameLogged and State.swap.inviter then Layer.forgive(State.swap.inviter) end
  -- any Layer Swap host group (whether matched via addon whisper/comm or accepted from a host invite)
  local byHost = State.swapGroup and State.swap.inviter ~= nil
  -- Auto leave off (the options page): the group is the player's to leave, and the lines say why it is not left
  local auto = byHost and Layer.autoLeave()
  local manual = byHost and not auto
  local tail = auto and " - the layer stays."   -- the count-down to leaving is the panel's and the mini bar's, not chat's (1.14.25)
    or manual and " - Auto leave is off, so you stay in the group until you leave it."
    or " - you can leave the group, the layer stays."
  if copy then
    -- a layer asked for by name was not reached: the entry asked from never is the one wanted
    local missed = State.swap.want and not Layer.same(State.swap.want, id)
    H.say("the game moved you to another layer that Xius Layer Swap cannot tell from the one you left, so the panel still says " .. H.layerLabel(id)
      .. (missed and (" - it is not the " .. H.layerLabel(State.swap.want) .. " you asked for") or "")
      .. tail)
    State.notice = nil
    if missed then H.setNotice("Moved to another " .. H.layerLabel(id) .. ", not " .. H.layerLabel(State.swap.want) .. ".", 60) end
  elseif State.swap.want and not Layer.same(State.swap.want, id) then
    -- a host who invites by hand may stand anywhere
    H.say("you are now on " .. H.layerLabel(id) .. " - not the " .. H.layerLabel(State.swap.want) .. " you asked for.")
    H.setNotice("You are on " .. H.layerLabel(id) .. ", not " .. H.layerLabel(State.swap.want) .. ".", 60)
  elseif FOREVER then
    H.say("you are now on " .. H.layerLabel(id) .. tail)
    State.notice = nil   -- a warning about an earlier invite must not hide the line that says the State.swap worked
  else
    -- Classic keeps the new layer after the group is left; AutoLayer asks its guests to leave
    H.say("you are now on " .. H.layerLabel(id) .. " - you can leave the group.")
    H.setNotice("On " .. H.layerLabel(id) .. " now - you can leave the group.", 60)
  end
  local joinedAt = State.swap.joinedAt
  if FOREVER or auto then State.held = { host = State.swap.inviter, from = State.swap.from, to = id, auto = auto or nil, manual = manual or nil, copy = copy and true or nil } end
  State.swap = nil
  if auto then
    H.log("autoLeave", State.held.host, copy or id, "moved")
    Layer.leaveSoon(State.held, now, joinedAt)
  end
end

-- 1.14.15 (live, 11 Nov 2026 00:04: a join, the world refreshed, and every creature read 7086-8 where it had
-- been 7086-7 - the game had moved the player; Xius Layer Swap said nothing, the letter stayed, and 1.14.14 would
-- have said "did not move you" had the host's group lasted 12 s). Within one login the
-- second part of an id is the same for every creature of one layer and keeps its value, so after a world
-- UI.refresh in a host's group, two creatures that agree on another second part than at the join are another
-- layer under the same number - three of the last five where one of them still carries the old id. Only the
-- player's own readings are compared this way, in the zone of the join and with no zone border in between
-- (State.swap.rawFrom is dropped at a border); between players the number alone counts, as before.
function Layer.agreed(raw, rawFrom)
  if raw == rawFrom or not Layer.same(raw, rawFrom) then return false end
  local new, old = 0, 0
  for _, v in ipairs(State.votes) do
    if v == raw then new = new + 1 elseif v == rawFrom then old = old + 1 end
  end
  return new >= 2 and (old == 0 or new >= 3)
end
function Layer.copied(raw)
  local s = State.swap
  if not FOREVER or not s or not s.joinedAt or not s.transferAt or not s.rawFrom or State.current == nil then return end
  if not Layer.same(State.current, s.from) or Layer.zone() ~= s.zoneFrom then return end
  if not Layer.agreed(raw, s.rawFrom) then return end
  -- an entry of an earlier login may carry this very id (its letter differs): then it is a State.swap like any other
  Layer.worked(State.current, GetTime(), State.current == s.from and raw or nil)
  UI.refresh()
end

-- The host's group ended before two creatures of the new layer were read (live, 11 Nov 2026 00:04: they were
-- read 0.14 s before the host disbanded, and in three of seven joins the group ended first). The world
-- UI.refresh State.came in that group, so the same comparison holds for Layer.AFTER_FOR seconds after it: said and
-- logged, nothing else - there is no group left to leave. Layer.keep is called where such a group ends
-- without a verdict; a new world UI.refresh, a zone border or the next host's group ends the wait.
Layer.AFTER_FOR = 30
function Layer.keep()
  local s = State.swap
  -- not after 'did not move you' was said on the readings since the UI.refresh (s.refreshed): that verdict stands
  if FOREVER and s and s.joinedAt and s.transferAt and s.rawFrom and not s.refreshed then
    Layer.pending = { rawFrom = s.rawFrom, from = s.from, zoneFrom = s.zoneFrom, transferAt = s.transferAt, joinedAt = s.joinedAt, want = s.want,
      inviter = s.inviter, leftEarly = s.leftEarly }
  end
end
function Layer.copiedAfter(raw)
  local p = Layer.pending
  if not p then return end
  if (State.swap and State.swap.joinedAt) or GetTime() - p.transferAt > Layer.AFTER_FOR then Layer.pending = nil return end
  if State.current == nil or State.current ~= p.from or Layer.zone() ~= p.zoneFrom then return end
  -- two creatures on the id of before, once the units of the layer left are out of doubt: not moved - the
  -- wait ends without a word
  if raw == p.rawFrom and GetTime() - p.transferAt >= Layer.STALE_FOR then
    Layer.pending = nil
    if p.leftEarly then
      -- 1.14.27: the group was left at the transfer (Layer.leaveAfterTransfer), and the game had not moved us after all
      H.log("sameLayer", p.inviter, State.current, "left at the transfer, same layer")
      H.setNotice((p.inviter or "The host") .. " did not move you. Click Swap layer to ask again.", 30)
      UI.refresh()
    end
    return
  end
  if not Layer.agreed(raw, p.rawFrom) then return end
  Layer.pending = nil
  local missed = p.want and not Layer.same(p.want, State.current)
  H.log("swapped", p.rawFrom, raw, string.format("%.1f s after joining%s, same number, read after the group ended", GetTime() - p.joinedAt,
    p.want and (", asked for " .. p.want) or ""))
  Host.recordFromLayer(p.from)
  H.say("the game moved you to another layer that Xius Layer Swap cannot tell from the one you left, so the panel still says " .. H.layerLabel(State.current)
    .. (missed and (" - it is not the " .. H.layerLabel(p.want) .. " you asked for") or "") .. " - the layer stays.")
  -- the panel's line stays with a request that waits in the chat box and with a warning about the host inviting
  if not (Send.pending or (State.swap and State.swap.inviterSeen)) then
    H.setNotice(missed and ("Moved to another " .. H.layerLabel(State.current) .. ", not " .. H.layerLabel(p.want) .. ".")
      or ("Moved to another " .. H.layerLabel(State.current) .. " - it stays."), 30)
    Layer.told = State.notice   -- taken down again when the world changes within those 30 s
  end
  UI.refresh()
end

-- 1.14.27: a world transfer while we host - within Host.WATCH_FOR s of a guest's join, or of its leave - is watched
-- (the guest who joined last, else the one who left). Not in our own State.swap: there we are the guest.
function Host.watchMove(announced)
  Host.watch = nil
  if State.swap and State.swap.joinedAt then return end
  local now, who, how, when = GetTime(), nil, nil, nil
  if Who.borderAt and now - Who.borderAt < 5 then return end   -- a zone border fires the transfer too
  if IsInGroup() and UnitIsGroupLeader("player") then
    for name, since in pairs(State.guestSince) do
      if now - since <= Host.WATCH_FOR and (not when or since > when) then who, how, when = name, "join", since end
    end
  end
  local l = Host.lastLeft
  if l and now - l.at <= Host.WATCH_FOR and (not when or l.at > when) then who, how = l.name, "leave" end
  local from = who and State.current
  local zone = from and State.layers[from] and State.layers[from].zone
  if not (from and zone) then return end
  local fl = Host.fromLayer
  Host.watch = { guest = who, how = how, from = from, zone = zone, at = now, announced = announced,
    joined = State.guestSince[who] and (now - State.guestSince[who]) or nil,
    own = (fl and now - fl.at < 240) and fl or nil }
end
function Host.judgeMove(id, zone, now)
  local w = Host.watch
  if not w then return end
  Host.watch = nil
  if State.swap and State.swap.joinedAt then return end                            -- our own State.swap moved us
  if now - w.at > Host.JUDGE_FOR or zone ~= w.zone then return end   -- too late, or a zone border: proves nothing
  local own = w.own and string.format(", %d s after our own swap from %s", math.floor(w.at - w.own.at), tostring(w.own.layer))
    or ", no own swap in the last 4 min"
  local at = "at the guest's " .. w.how .. (w.joined and string.format(", %.1f s after it joined", w.joined) or "") .. own
  if w.announced then at = at .. ", a world refresh the game had announced" end
  if Layer.same(id, w.from) then H.log("hostStayed", w.guest, w.from, at); return end
  if not w.announced then Host.movedBy[w.guest] = now end   -- the game's own UI.refresh is no guest's doing
  -- read on one creature: should two others correct that layer, the guest is let off again (observe)
  Host.movedSingle = (not w.announced) and { guest = w.guest, layer = id } or nil
  H.log("hostMoved", w.guest, w.from .. " > " .. id, at, (w.own and Layer.same(id, w.own.layer)) and "back to the layer we left" or nil)
end

function H.setCurrent(id)
  if Layer.same(id, State.current) then return end
  Layer.single = nil   -- set again by observe when one creature read it
  Layer.raw = nil   -- the whole id two creatures agree on belongs to the layer left (observe sets it again)
  local now = GetTime()
  local l = State.layers[id]
  if not l then
    State.layerCount = State.layerCount + 1
    l = { id = id, n = State.layerCount, letter = H.letterFor(State.layerCount), first = time() }
    State.layers[id] = l
  end
  l.last, l.zone = time(), Layer.zone()
  local from = State.current
  State.current, State.currentSince = id, now
  -- 1.14.27: what read it, and how long after the last transfer, zone border or login
  local since, after = nil, nil
  for what, at in pairs({ transfer = State.lastShardAt, border = Who.borderAt or -1000, login = Layer.loginAt or -1000 }) do
    if at > -1000 and (not since or now - at < since) then since, after = now - at, what end
  end
  H.log("layer", id, l.letter, from, (Layer.readBy or "?") .. (since and string.format(", %.1f s after the %s", since, after) or ""))
  Host.judgeMove(id, l.zone, now)
  if Layer.flash then Layer.plates(now) end   -- the nameplates shown to read it go back in the same moment
  -- the border probe: the layer read after a zone border, against the one before it
  local cr = Who.crossing
  if cr and cr.from and now - cr.at <= Who.BORDER_FOR and cr.reads < Who.BORDER_READS and l.zone ~= cr.from
     and not (State.swap and State.swap.joinedAt) then
    cr.reads = cr.reads + 1
    H.log("border", cr.from .. " > " .. tostring(l.zone), cr.layer .. " > " .. id, Layer.same(id, cr.layer) and "same layer" or "other layer",
      string.format("%.0f s after", now - cr.at))
  end
  Who.here = { zone = l.zone, layer = id }
  -- the layer we asked from belongs to another zone: we walked on, the host did not move us (1.14.8) -
  -- the transfer event fires after every zone border too, so it proves nothing here
  local asked = State.swap and State.swap.from and State.layers[State.swap.from]
  local walked = asked and asked ~= l and asked.zone and l.zone and asked.zone ~= l.zone
  if State.swap and State.swap.joinedAt and State.swap.from and not Layer.same(State.swap.from, id) and not walked then
    Layer.worked(id, now)
  end
  -- 1.14.22: the host's group ended before the new layer was read (Layer.keep), and a layer of another number is read in
  -- the same zone within Layer.AFTER_FOR of the world UI.refresh in that group: the State.swap worked - said and logged as such
  -- (live, 14 Nov 2026: moved 0.7 s after the join, the group left 3 s after it). The same number is Layer.copiedAfter's;
  -- a UI.refresh or a zone border since has ended the wait (Layer.pending is cleared there).
  local kept = Layer.pending
  if kept and not (State.swap and State.swap.joinedAt) and now - kept.transferAt <= Layer.AFTER_FOR and kept.from
     and not Layer.same(kept.from, id) and l.zone == kept.zoneFrom then
    Layer.pending = nil
    local missed = kept.want and not Layer.same(kept.want, id)
    H.log("swapped", kept.from, id, string.format("%.1f s after joining%s, read after the group ended", now - kept.joinedAt,
      kept.want and (", asked for " .. kept.want) or ""))
    Host.recordFromLayer(kept.from)
    Who.avoidHost(kept.inviter, id, Who.MOVER_FOR)
    H.say("you are now on " .. H.layerLabel(id) .. (missed and (" - not the " .. H.layerLabel(kept.want) .. " you asked for.") or " - the layer stays."))
  end
  if State.leftInfo then
    -- what did leaving the host's group do to the layer?
    H.log("afterLeave", State.leftInfo.layer or "unknown", id, string.format("%.1f s after leaving", now - State.leftInfo.at))
    State.leftInfo = nil
  end
  UI.refresh()
end

function H.observe(unit)
  local okG, guid = pcall(UnitGUID, unit)
  if not okG or H.isSecret(guid) or type(guid) ~= "string" then return end
  -- Fast-reject non-Creature / non-Vehicle GUIDs ('C' = 67, 'V' = 86) before strsplit allocation
  local okB, b1 = pcall(string.byte, guid, 1)
  if not okB or H.isSecret(b1) or (b1 ~= 67 and b1 ~= 86) then return end
  local okS, kind, _, server, _, zoneUID = pcall(strsplit, "-", guid)
  if not okS or H.isSecret(kind) or H.isSecret(server) or H.isSecret(zoneUID) then return end
  if (kind ~= "Creature" and kind ~= "Vehicle") or not server or not zoneUID then return end
  -- a player's own summons (totems, guardians) are Creatures too, and carry the place they were made
  if type(UnitPlayerControlled) == "function" then
    local okP, pc = pcall(UnitPlayerControlled, unit)
    if okP and not H.isSecret(pc) and pc == true then return end
  end
  local stale = Layer.stale
  if stale and stale.untilAt and GetTime() < stale.untilAt and stale.guid[guid] then return end
  local id = server .. "-" .. zoneUID
  Layer.readBy = (string.find(unit, "^nameplate") and "nameplate" or unit) .. " " .. (Who.scanBy or "event")
  -- read after joining a host and still on our layer, each creature once (1.14.8): one already seen
  -- before the join counts too - still in view after it, the join did not move us
  if State.swap and State.swap.joinedAt and Layer.same(id, State.current) then
    State.swap.readGuid = State.swap.readGuid or {}
    if not State.swap.readGuid[guid] then
      State.swap.readGuid[guid] = true
      State.swap.fresh = (State.swap.fresh or 0) + 1
      if State.swap.fresh == Who.FRESH then UI.refresh() end
    end
  end
  local now = GetTime()
  local sinceShard = now - (tonumber(State.lastShardAt) or -1000)
  local staleFor = tonumber(Layer.STALE_FOR) or 10
  local shardQuiet = tonumber(Layer.SHARD_QUIET) or 3
  local borderQuiet = tonumber(Who.BORDER_QUIET) or 15
  local calm = (sinceShard >= staleFor or (sinceShard >= shardQuiet and not (Layer.shardSeen and Layer.shardSeen[guid])))
    and now - (tonumber(Who.borderAt) or -1000) >= borderQuiet
    and not (Layer.borderSeen and Layer.borderSeen[guid])
    and not (stale and stale.guid[guid])   -- nor one that was in view at the last transfer: it may be the layer left
  if State.votedGuid and State.votedGuid[guid] then
    -- seen before, while one creature was not enough yet (right after a transfer or a border): it is now
    if State.current == nil and calm then
      Layer.readBy = (Layer.readBy or "?") .. ", one creature"
      H.setCurrent(Layer.canon(id))
      Layer.single = true
    end
    return
  end
  State.votedGuid = State.votedGuid or {}
  State.votedGuid[guid] = true
  -- Cap GUID memory for long sessions / busy cities so the table cannot grow forever.
  -- Keep recent layer State.votes ? wiping them in a busy city can lock the wrong layer.
  local votedCount = 0
  for _ in pairs(State.votedGuid) do
    votedCount = votedCount + 1
  end
  if votedCount > 512 then
    State.votedGuid = { [guid] = true }
  end
  State.votes = State.votes or {}
  State.votes[#State.votes + 1] = id
  local voteCap = tonumber(VOTES) or tonumber(C.VOTES) or 5
  if #State.votes > voteCap then table.remove(State.votes, 1) end
  local count, exact = 0, 0
  for _, v in ipairs(State.votes) do
    if Layer.same(v, id) then count = count + 1 end
    if v == id then exact = exact + 1 end
  end
  -- 1.14.27 (Adam, 17 Nov 2026: "1 npc er nok"): one creature is enough while nothing is known, once the last transfer is
  -- Layer.STALE_FOR and the last zone border Who.BORDER_QUIET behind - the moments a lone creature may belong to the layer
  -- or the zone just left. Such a layer is provisional (Layer.single): two creatures of another layer correct it at once.
  if Layer.same(id, State.current) then
    State.layers[State.current].last = time()
    -- Adam, 17 Nov 2026: "1 npc er nok til at fort�lle hvilke layer, men den l�ser stadig efter nr 2 for at g�re sig sikker"
    if Layer.single and count >= 2 then
      Layer.single, Host.movedSingle = nil, nil
      H.log("layerSure", State.current, "a second creature agrees", string.format("%.1f s after the first", now - (State.currentSince or now)))
    end
  elseif count >= (State.current and (Layer.single and 2 or 3) or (calm and 1 or 2)) then
    -- Two creatures are enough while nothing is known (after a UI.refresh the sightings start
    -- from zero). Leaving a layer that is believed takes a majority of the last five: a
    -- pair of patrols that wandered in from the next zone must not flip it.
    local fixed = State.current and Layer.single and State.current
    if count == 1 then Layer.readBy = (Layer.readBy or "?") .. ", one creature" end
    H.setCurrent(Layer.canon(id))
    if fixed then
      H.log("layerFixed", fixed, State.current, "a layer read on one creature, corrected by two")
      local m = Host.movedSingle
      if m and Layer.same(m.layer, fixed) then
        Host.movedBy[m.guest] = nil
        H.log("hostMoved", m.guest, "taken back", "the layer it was judged on was read on one creature and corrected")
      end
      Host.movedSingle = nil
    end
    Layer.single = count == 1 or nil
  end
  -- 1.14.15: the whole id two creatures agree on, kept for the player's own readings within this login
  -- (Layer.copied); another whole id replaces it only with a majority of the last five
  if FOREVER and State.current and Layer.same(id, State.current) and exact >= ((Layer.raw and Layer.raw ~= id) and 3 or 2) then
    Layer.raw = id
    Layer.copied(id)
    Layer.copiedAfter(id)
  end
end

-- ---------------------------------------------------------------------------------------
-- asking for a State.swap. Always called from a click or a slash command: a channel message needs
-- a hardware event.

-- Swap / same-layer / host-TTL / lag constants live on ns.C (initialized above the local aliases).
-- The Swap button turns into Stop asking while a request waits; for the first second it does
-- nothing, so a double click on Swap layer cannot ask and stop in one go.
-- A stopped ask still counts for the cooldown, so Swap, Stop, Swap cannot post a line every two
-- seconds (beta 8 Oct 2026: three asks in four seconds from one player).
State.stopped = { at = -1000 }

-- Hosts who did not move us, by name: { at, layer, elsewhere }. The invite carries no layer, and
-- a host who invites by hand invites again (the same host twice in 4 min, beta 27 Sep 2026).
State.sameHosts = {}
-- 1.14.15: a host named as one that did not move us, and then the move showed (Layer.worked)
function Layer.forgive(name) State.sameHosts[name] = nil end

-- The game now and then stops the channel message even on a click (ADDON_ACTION_BLOCKED,
-- "UNKNOWN()": 2 of 7 asks in the beta, 25 Sep 2026). The event fires during the send, so
-- the ask can tell it went nowhere.
State.sendingAsk, State.askHeldBack = false, false

-- The ask's own ping (see requestSwap): no echo within LAG_AFTER seconds, or a later one, and
-- the panel says the game is slow with addon messages.
State.pingCount = 0

-- The note for an ask, into the layer channel. Not a protected call; the result is logged
-- so the beta shows whether addon messages reach the channel at all.
function H.sendNote(note, kind, channel)
  if not note then return nil end
  local res = Send.note(kind, channel, note)
  if res ~= nil then H.log("note", "sent", note, tostring(res)) end
  return res
end

-- Forever: our zone goes ahead of the layer note, so only a host in this zone answers.
function H.sendZone(kind, channel)
  local here = FOREVER and H.zoneOf("player")
  if here then H.sendNote("zone " .. here, kind, channel) end
end

-- 1.14: the asker's position goes first in the burst, as a note of its own. A host that skips
-- State.askers near it reads it (Near.check); every other host drops it. Sent first because a dropped
-- zone or layer note costs a 1.10 host nothing - the line carries both - while a missing
-- position makes that host skip the ask. The raw readings go to the log every time.
function Near.send(label, kind, channel)
  if not FOREVER then return end
  local ok, p, why = pcall(Near.read)
  if not ok then H.log("pos", "error", tostring(p)); return end
  if p then H.sendNote(p.kind .. " " .. p.ref .. " " .. p.x .. " " .. p.y, kind, channel)
  else H.log("pos", "unreadable", why) end
end

-- One ask in one place (kind = CHANNEL with its number, or GUILD), from a click. Returns true
-- when it went out; otherwise it says so (button = the label to click again) and returns false
-- plus the reason for the log.
function H.sendAsk(text, kind, channel, button)
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  State.sendingAsk, State.askHeldBack = true, false
  local ok, err = pcall(send, text, kind, nil, channel)
  State.sendingAsk = false
  if State.askHeldBack or not ok then
    -- button: the label to click again, or the command to type again ("/xlayer guild")
    local again = (string.sub(button, 1, 1) == "/" and "type " or "click ") .. button .. " again."
    local line = State.askHeldBack and ("The game held back your request - " .. again)
      or ("Your request did not go out - " .. again)
    H.setNotice(line, 15)
    H.say(line)
    return false, State.askHeldBack and "held back" or tostring(err)
  end
  return true
end

-- The State.layers seen in this zone within the hour, newest first, without the State.current one - the
-- ones that can be asked for. Layers not seen for an hour are dropped on the way.
function H.sortLayerByLast(a, b)
  return (tonumber(a.last) or 0) > (tonumber(b.last) or 0)
end

function H.layerTTL()
  return tonumber(LAYER_TTL) or tonumber(C.LAYER_TTL) or 3600
end

function H.seenInZone()
  local seen, today, zone = Layer.seenScratch, time(), Layer.zone() or ""
  local ttl = H.layerTTL()
  if wipe then wipe(seen) else for i = #seen, 1, -1 do seen[i] = nil end end
  for id, l in pairs(State.layers) do
    local lastAt = tonumber(l.last)
    if not lastAt or today - lastAt > ttl then
      if not Layer.same(id, State.current) then State.layers[id] = nil end
    elseif not Layer.same(id, State.current) and l.zone == zone then seen[#seen + 1] = l end
  end
  if #seen > 1 then table.sort(seen, H.sortLayerByLast) end
  return seen
end

-- 1.14.14: their ids, the newest SEEN_MAX, for an ask that wants a new layer only; and whether a layer is one of a list
function Layer.seen()
  local zone, today, list, ttl = Layer.zone() or "", time(), {}, H.layerTTL()
  for id, l in pairs(State.layers) do
    local lastAt = tonumber(l.last)
    if not Layer.same(id, State.current) and l.zone == zone and lastAt and today - lastAt <= ttl then
      list[#list + 1] = id
    end
  end
  table.sort(list, function(a, b)
    return (tonumber(State.layers[a].last) or 0) > (tonumber(State.layers[b].last) or 0)
  end)
  for i = #list, Layer.SEEN_MAX + 1, -1 do list[i] = nil end
  return list
end

function Layer.inList(id, list)
  if not id or type(list) ~= "table" then return false end
  for _, other in ipairs(list) do
    if Layer.same(id, other) then return true end
  end
  return false
end

-- The zone's name when no other layer has been seen in it within the hour: a 'same layer'
-- verdict there may mean the zone has only one layer right now, and no host can move anyone.
-- (Beta, 27 Sep 2026: four hosts in a row on the player's layer in Westfall, where one layer
-- was ever seen; in Elwynn Forest next door, with three, the move State.came.)
function H.onlyLayerHere()
  local zone = Layer.zone()
  if H.isSecret(zone) or type(zone) ~= "string" or zone == "" then return nil end
  local today, ttl = time(), H.layerTTL()
  for id, l in pairs(State.layers) do
    local lastAt = tonumber(l.last)
    if not Layer.same(id, State.current) and l.zone == zone and lastAt and today - lastAt <= ttl then
      return nil
    end
  end
  return zone
end

-- The host's zone, read from the group we joined: its map id, nil when the game does not say.
function H.hostZone(name)
  if not (FOREVER and name) then return nil end
  local units = Layer.PARTY_UNITS
  for i = 1, #units do
    local unit = units[i]
    if H.unitExistsSafe(unit) and H.fullName(unit) == name then return H.zoneOf(unit) end
  end
end

-- In the host's group, and the game did not move us: the host is on our layer - or, when the
-- group says so, in another zone, from where no host moves anyone (State.swap.elsewhere: its name).
function H.hostOnOurLayer(now)
  if not FOREVER then return false end   -- no transfer event on Classic: no way to tell
  local base = State.swap ~= nil and State.swap.joinedAt ~= nil and State.swapGroup and not State.held
  local yes = base and not State.swap.transferAt and now - State.swap.joinedAt >= SAME_LAYER_AFTER and (State.swap.fresh or 0) >= Who.FRESH
  -- 1.14.14: the game refreshed the world after the join, and the layer read since is the one we asked from.
  -- Not moved: said once the units of the layer left are out of doubt (Layer.STALE_FOR). 1.14.15: where the
  -- whole id at the join is known, two creatures read since must agree on that very id - the same number
  -- with another second part is another layer (Layer.copied), and creatures that disagree decide nothing.
  if base and not yes and State.swap.transferAt and State.current and State.swap.from and Layer.same(State.current, State.swap.from)
     and (not State.swap.rawFrom or Layer.raw == State.swap.rawFrom)
     and now - State.swap.transferAt >= Layer.STALE_FOR + 2 then
    yes, State.swap.refreshed = true, true
  end
  if yes and not State.swap.sameLogged then
    State.swap.sameLogged = true
    local here, there = H.zoneOf("player"), H.hostZone(State.swap.inviter)
    if here and there and there ~= here then
      State.swap.elsewhere = H.zoneName(there) or "another zone"
      H.log("otherZone", State.swap.inviter, State.current, "no transfer " .. SAME_LAYER_AFTER .. " s after joining", State.swap.elsewhere)
    else
      H.log("sameLayer", State.swap.inviter, State.current,
        State.swap.refreshed and "world refreshed, same layer" or ("no transfer " .. SAME_LAYER_AFTER .. " s after joining"),
        H.onlyLayerHere() and "the only layer seen in this zone" or nil)
      if State.swap.inviter and State.current then State.sameHosts[State.swap.inviter] = { at = now, layer = State.current }; Who.avoidHost(State.swap.inviter, State.current) end
    end
  end
  return yes
end

-- target: the id of the layer wanted, or nil for any layer but this one
-- via: the control that asked (button, row, menu, slash, again) - for the log
-- leaving: the player is on the way out of a group (Leave and ask again)
-- Returns "held" when the game State.stopped the message; the caller then says nothing more.
function H.askText(target, wantNumber, header, more)
  local text = "inv layer"
  if FOREVER then
    -- the route, in the line (1.10): our zone, and the layer named or the one we leave - and,
    -- since 1.14.2, where we stand on the zone map (Near.fraction; left out when unreadable)
    local zone = H.zoneOf("player")
    local fx, fy
    if zone then
      local ok, a, b = pcall(Near.fraction, zone)
      if ok and a then fx, fy = a, b end
    end
    return text .. " " .. H.routeText(zone, target, (not target) and State.current or nil, fx, fy, more)
  else
    -- Classic: the NWB numbers AutoLayer hosts read - all but ours, or the one picked
    local numbers = {}
    local wanted = wantNumber or (target and State.layers[target] and State.layers[target].nwb)
    if wanted then
      numbers = { wanted }
    elseif not target then
      local mine, count = H.nwbLayer(), H.nwbLayerCount()
      if mine and count then
        for n = 1, count do if n ~= mine then numbers[#numbers + 1] = n end end
      end
    end
    if #numbers > 0 then text = "inv layer " .. table.concat(numbers, ",") end
    if TBC and header then text = H.autoLayerHeader() .. " " .. text end
  end
  return text
end

-- How many players the layer channel holds, for the status line after an ask (Adam, 8 Oct 2026:
-- "how many does my click reach?"). Unmeasured on Forever: each source is logged at every ask.
-- The count includes the player. nil while unknown.
local channelCount

-- The layer channel's place in the game's channel list, and the member count listed there.
function H.layerDisplay()
  if type(GetNumDisplayChannels) ~= "function" or type(GetChannelDisplayInfo) ~= "function" then return nil end
  local okN, n = pcall(GetNumDisplayChannels)
  if not okN or H.isSecret(n) or type(n) ~= "number" then return nil end
  for i = 1, n do
    local ok, name, _, _, _, count = pcall(GetChannelDisplayInfo, i)
    if ok and not H.isSecret(name) and type(name) == "string" and string.lower(name) == LAYER_CHANNEL then
      return i, (not H.isSecret(count) and type(count) == "number") and count or nil
    end
  end
end

function H.readChannelCount(why)
  local i, count = H.layerDisplay()
  local members
  if type(GetNumChannelMembers) == "function" then
    local ok, m = pcall(GetNumChannelMembers, GetChannelName(LAYER_CHANNEL))
    members = ok and not H.isSecret(m) and type(m) == "number" and m or nil
  end
  H.log("channelCount", why, i or "not listed", count or "no count", members or "no member count")
  channelCount = count or members or channelCount
  -- asks the server for the channel's roster; the State.answer comes as CHANNEL_COUNT_UPDATE
  if i and type(SetSelectedDisplayChannel) == "function" then pcall(SetSelectedDisplayChannel, i) end
end

function H.onChannelCount(ev, index, count)
  local i = H.layerDisplay()
  if not i or H.isSecret(index) or index ~= i or H.isSecret(count) or type(count) ~= "number" then return end
  if count ~= channelCount then H.log("channelCount", ev, i, count) end
  channelCount = count
  UI.refresh()
end

-- ---------------------------------------------------------------------------------------
-- how the ask leaves the player (see the Send table at the top)

-- Does this realm let an addon post a chat line? Forever only: the Classic clients know the
-- function too, but there the lines go out, and nothing here changes for them.
function Send.restricted()
  if not FOREVER then return false end
  local f = C_ChatInfo and C_ChatInfo.AreOutgoingAddonChatMessagesRestricted
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f)
  return ok and not H.isSecret(v) and v == true
end

-- One note (addon message), through a gate per kind: the first State.answer the client gives decides
-- whether this kind is sent again this session. 4 (not that chat type) and 7 (no such channel)
-- close a kind - 7 only for a channel the game lists as joined, since a channel still joining
-- answers 7 too; every other State.answer leaves the gate as it is. nil when nothing was sent.
function Send.note(kind, channel, text)
  if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return nil end
  if kind == "CHANNEL" and (not channel or channel == 0) then return nil end
  if kind == "GUILD" and not IsInGuild() then return nil end
  if Send.comms[kind] == "refused" then return nil end
  local ok, res = pcall(C_ChatInfo.SendAddonMessage, NOTE_PREFIX, text, kind, channel)
  if not ok then return "error: " .. tostring(res) end
  if H.isSecret(res) then return "secret" end
  local state
  if res == 0 then state = "ok"
  elseif res == 4 then state = "refused"
  elseif res == 7 then state = (kind ~= "CHANNEL" or H.layerDisplay() ~= nil) and "refused" or nil end
  if state and Send.comms[kind] ~= state then
    Send.comms[kind] = state
    H.log("comms", kind, state, tostring(res))
  end
  return res
end

-- General's number: the client says it; else the first joined channel the game calls a zone
-- channel of kind 1. Never the name - it is translated.
function Send.generalId()
  local f = C_ChatInfo and C_ChatInfo.GetGeneralChannelLocalID
  if type(f) == "function" then
    local ok, id = pcall(f)
    if ok and not H.isSecret(id) and type(id) == "number" and id > 0 then return id end
  end
  local info = C_ChatInfo and C_ChatInfo.GetChannelInfoFromIdentifier
  if type(info) ~= "function" then return nil end
  local max = (Constants and Constants.ChatFrameConstants and Constants.ChatFrameConstants.MaxChatChannels) or 20
  for i = 1, max do
    local ok, id, name = pcall(GetChannelName, i)
    if ok and not H.isSecret(id) and type(id) == "number" and id > 0 and not H.isSecret(name) and type(name) == "string" then
      local okI, c = pcall(info, name)
      if okI and type(c) == "table" and not H.isSecret(c) and not H.isSecret(c.zoneChannelID) and c.zoneChannelID == 1 then return id end
    end
  end
end

-- The layer channel as the game sees it for us: "ok" (numbered, listed, open), "not joined",
-- "not listed" (a join the server has not completed), "closed" (a State.notice refused it this
-- session) or "disabled" (the game keeps the account on the channel without a voice - the state
-- a refused line leaves behind on the live realms, on every character of the account).
function Send.layerState()
  local id = GetChannelName(LAYER_CHANNEL)
  if H.isSecret(id) or type(id) ~= "number" or id == 0 then return "not joined", 0 end
  if Send.layerClosed then return "closed", id end
  if Send.layerDisabled() then return "disabled", id end
  if H.layerDisplay() == nil then return "not listed", id end
  return "ok", id
end

-- The game's own flag for a channel the account may not use (GetChannelList: id, name, disabled).
function Send.layerDisabled()
  return Send.channelDisabled(LAYER_CHANNEL)
end

function Send.channelDisabled(channel)
  if type(GetChannelList) ~= "function" then return false end
  local ok, list = pcall(function() return { GetChannelList() } end)
  if not ok or type(list) ~= "table" then return false end
  for i = 1, #list, 3 do
    local name, disabled = list[i + 1], list[i + 2]
    if not H.isSecret(name) and type(name) == "string" and string.lower(name) == string.lower(channel) then
      return not H.isSecret(disabled) and disabled == true
    end
  end
  return false
end

-- Where the line goes. 1.14.3: General - the zone's own channel, which nobody owns and the game
-- cannot close to one account the way it closed the layer channel to many on the live realms.
-- 1.14.4: the hub channel ahead of it whenever we sit in it (see Send.HUB); General when
-- the hub is not there for us, or when notHub asks for it (Ask in General). The layer channel only
-- when neither is, and only while it is usable. "hub"/"general"/"layer" and the number, or nothing.
function Send.target(notHub)
  local hub, hubId = Send.hubState()
  if hub == "ok" and not notHub and Send.HUB_ASKS then return "hub", hubId end
  local g = Send.generalId()
  if g then return "general", g end
  local state, id = Send.layerState()
  if state == "ok" then return "layer", id end
  return nil
end

-- Our zone as the hub's tables key it ("?" while the game does not say).
function Send.zoneKey()
  return tostring(H.zoneOf("player") or "?")
end

-- The place a request goes, in the panel's words.
function Send.placeName(where)
  if where == "hub" then return "the hub channel" end
  if where == "direct" then return "players across the realm, by hidden whisper" end
  if where == "general" then return "General" end
  if where == "guild" then return "your guild" end
  if where == "layer" then return "the layer channel" end
  return "nowhere - join General"
end

function Send.isHub(name)
  return not H.isSecret(name) and type(name) == "string" and string.lower(name) == string.lower(Send.HUB)
end

-- A channel by name in the game's own list (the Social window's): a join the server has not
-- completed is numbered but not listed (launch night, 5 Nov 2026).
function Send.listed(channel)
  if type(GetNumDisplayChannels) ~= "function" or type(GetChannelDisplayInfo) ~= "function" then return false end
  local okN, n = pcall(GetNumDisplayChannels)
  if not okN or H.isSecret(n) or type(n) ~= "number" then return false end
  for i = 1, n do
    local ok, name = pcall(GetChannelDisplayInfo, i)
    if ok and not H.isSecret(name) and type(name) == "string" and string.lower(name) == string.lower(channel) then return true end
  end
  return false
end

-- The hub as the game sees it for us, like the layer channel (Send.layerState), and its number.
function Send.hubState()
  local id = GetChannelName(Send.HUB)
  if H.isSecret(id) or type(id) ~= "number" then id = 0 end
  if Send.hubClosed then return "closed", id end
  if id == 0 then return "not joined", 0 end
  if Send.channelDisabled(Send.HUB) then return "disabled", id end
  if not Send.listed(Send.HUB) then return "not listed", id end
  return "ok", id
end

-- Out of every chat window: the addon reads the hub, nobody else.
function Send.hideHub()
  Send.hubHidden = true
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local frame = _G["ChatFrame" .. i]
    if type(frame) == "table" then
      if type(frame.RemoveChannel) == "function" then pcall(frame.RemoveChannel, frame, Send.HUB)
      elseif type(ChatFrame_RemoveChannel) == "function" then pcall(ChatFrame_RemoveChannel, frame, Send.HUB) end
    end
  end
end

-- The hub left by itself (Adam, 16 Nov 2026; a user on CurseForge: "creating channels named Xius Layer Swap ... even after
-- the addon was deleted"). 1.14.4 and 1.14.5 joined it for good, the game rejoins it at every login, and once the addon
-- is gone nothing hides it. No version since 1.14.6 uses it, so it is left: when the game reports the rejoin, and at a
-- click should the game want one for it. Only this one channel, nothing is sent. Not while the hub is in use (HUB_ASKS).
function Send.leaveHub()
  if Send.HUB_ASKS or type(LeaveChannelByName) ~= "function" then return end
  local id = GetChannelName(Send.HUB)
  if H.isSecret(id) or type(id) ~= "number" or id <= 0 then return end
  if Send.hubLeaveAt and GetTime() - Send.hubLeaveAt < 10 then return end
  Send.hubLeaveAt = GetTime()
  Send.hideHub()   -- first, so no chat window shows the game's line about it
  local ok, err = pcall(LeaveChannelByName, Send.HUB)
  H.log("hub", "leave", ok and "asked" or tostring(err))
end

-- The player's /leave of the hub, kept per character (XiusLayerDB is the account's: one alt's
-- automatic rejoin must not undo another's /leave).
function Send.left()
  local t = XiusLayerDB.hubLeft
  return type(t) == "table" and t[H.fullName("player")] == true
end

function Send.setLeft(on)
  if type(XiusLayerDB.hubLeft) ~= "table" then XiusLayerDB.hubLeft = {} end
  XiusLayerDB.hubLeft[H.fullName("player")] = on or nil
end

function Send.realmKey()
  local ok, r = pcall(GetRealmName)
  return (ok and not H.isSecret(r) and type(r) == "string" and r ~= "") and r or "?"
end

-- The realm's hub refused us: a password or a ban someone set holds a day, a refusal of our own
-- join or line an hour (1.14.5; the game's own rejoin refused with nothing of ours out marks
-- nothing, see Send.hubNotice). No click asks again meanwhile, so nobody meets the game's
-- password box at every session. The mark is the moment the hold ends.
function Send.realmRefused()
  local r = type(XiusLayerDB.hubRefused) == "table" and XiusLayerDB.hubRefused[Send.realmKey()]
  return type(r) == "number" and time() < r
end

function Send.refusedLeft()
  local r = XiusLayerDB.hubRefused[Send.realmKey()] - time()
  return r >= 3600 and (math.ceil(r / 3600) .. " h") or (math.ceil(r / 60) .. " min")
end

function Send.refused(hold)
  hold = hold or 86400
  if type(XiusLayerDB.hubRefused) ~= "table" then XiusLayerDB.hubRefused = {} end
  XiusLayerDB.hubRefused[Send.realmKey()] = time() + hold
  if not Send.refusedSaid then
    Send.refusedSaid = true
    H.say("the hub channel refused you on this realm - requests go to General " .. (hold >= 86400 and "for a day." or "for the next hour."))
  end
end

-- Into the hub, from a click (Send.joins): once a session, never after the player left it (a
-- /leave is the player's word) or the realm's hub refused us, and only where the realm refuses
-- addon chat.
function Send.joinHub()
  if not Send.HUB_ASKS or not Send.restricted() or Send.hubTried or Send.left() or Send.realmRefused() then return end
  local id = GetChannelName(Send.HUB)
  if not H.isSecret(id) and type(id) == "number" and id > 0 then
    if not Send.hubHidden then Send.hideHub() end
    return
  end
  Send.hubTried, Send.hubTriedAt = true, GetTime()
  local join = JoinPermanentChannel or JoinChannelByName
  if type(join) ~= "function" then return end
  local ok, err = pcall(join, Send.HUB)
  H.log("hub", "join", ok and "asked" or tostring(err))
end

-- The click that may join a channel (any Xius Layer Swap control). On a realm that refuses addon chat
-- the hub, never the layer channel: the game bars an account from that one after a refused line,
-- and a refused join shows the same red line (one of Adam's characters, 7 Nov 2026, at Host on).
-- Elsewhere the layer channel, for a host.
function Send.joins()
  Send.leaveHub()
  if Send.restricted() then Send.joinHub(); return end
  if State.hosting and GetChannelName(LAYER_CHANNEL) == 0 then pcall(JoinChannelByName, LAYER_CHANNEL) end
end

-- 1.14.4: an ask nobody answered is not sent again to the same place from the same zone within
-- REPEAT_WAIT - the same hosts heard it, and a second line only fills the channel. After an
-- invite (one that did not move us), from another zone or to another place it may go at once.
-- The seconds left, or nil.
function Send.repeatLeft(now, where)
  local l = where and Send.lastAt[where]
  if not (l and not l.invited and l.zone == Send.zoneKey()) then return nil end
  local left = Send.REPEAT_WAIT - (now - l.at)
  return left > 0 and left or nil
end

-- Our last ask in the hub from this zone went unanswered and is still within its repeat wait: the
-- next ask, from any control, goes to General - the hub had its chance - and to the hub after.
function Send.hubSpent(now)
  local l = Send.lastAt.hub
  return l ~= nil and not l.invited and l.zone == Send.zoneKey() and now - l.at >= Send.HUB_WAIT and now - l.at < Send.REPEAT_WAIT
end

-- Where a click's line goes (requestSwap), and where the panel says it goes. With both places
-- asked and unanswered, the hub, whose wait ends first.
function Send.place(now, via)
  return Send.target(via == "fallback" or (Send.hubSpent(now) and not Send.repeatLeft(now, "general")))
end

-- An ask in the hub no host has invited by HUB_WAIT: logged once, and the Swap button offers
-- General (Send.offerGeneral); with the panel closed, chat says it.
function Send.hubCheck(s)
  if State.swap ~= s or (s.inviter and not s.inviterSeen) or s.joinedAt or s.missed then return end
  s.missed = true
  local direct = s.where == "direct"
  H.log("ask", direct and "no invite from the zone's players" or "no invite from the hub", State.current, s.want, Send.HUB_WAIT .. " s")
  local pf = _G.XiusLayerPanel
  if not (type(pf) == "table" and pf:IsShown()) and Send.generalId() then
    H.say(direct and "no host on another layer has answered yet - Ask in General in the panel (/xlayer) puts the request in General too."
      or "no invite from the hub channel yet - Swap layer or /xlayer swap asks in General now.")
  end
  UI.refresh()
end

-- The hub's ask waits past HUB_WAIT without an invite, from the zone we still stand in, and
-- General is there to ask instead.
-- 1.14.6: never after an ask by hidden whisper - General holds only the asker's own layer (every
-- invite through it State.came from there), so it moves nobody (Adam, 8 Nov 2026: "General will not help").
function Send.offerGeneral(now)
  return State.swap ~= nil and State.swap.where == "hub" and not (State.swap.inviter and not State.swap.inviterSeen)
    and not State.swap.joinedAt and not Send.pending and now - State.swap.at >= Send.HUB_WAIT and now - State.swap.at <= SWAP_TTL and State.swap.zone == Send.zoneKey() and Send.generalId() ~= nil
end

-- The chat box back to the type it had before a hub line (Send.preSend): CHANNEL is sticky, so the
-- send leaves the box on the hub, where the player's next lines would vanish unseen. Only when
-- the send left it on the hub, and only to a type known from before.
function Send.restoreBox(box, prev)
  if H.inCombatSafe() then return end
  if type(box) ~= "table" or type(box.GetStickyType) ~= "function" or type(box.SetStickyType) ~= "function" then return end
  local ok, sticky = pcall(box.GetStickyType, box)
  local okT, target = pcall(box.GetChannelTarget, box)
  if not (ok and sticky == "CHANNEL" and okT and target == prev.hub) then return end
  if prev.sticky == "CHANNEL" and prev.channel == nil then return end
  pcall(box.SetStickyType, box, prev.sticky)
  if type(box.SetChatType) == "function" then pcall(box.SetChatType, box, prev.sticky) end
  if prev.sticky == "CHANNEL" and type(box.SetAttribute) == "function" then pcall(box.SetAttribute, box, "channelTarget", prev.channel) end
  if type(box.IsShown) == "function" and box:IsShown() and type(box.UpdateHeader) == "function" then pcall(box.UpdateHeader, box) end
  H.log("box", "back to", prev.sticky)
end

-- 1.14.4: other players' Xius Layer Swap requests stay out of the chat windows - the addon reads them
-- from the event, not from a window, so a host answers as before. Our own request in General still
-- shows; every line of the hub is hidden, as the hub is. true hides the line.
function Send.filterLine(_, _, msg, author, _, _, _, _, _, _, base)
  if Send.isHub(base) then return true end
  if H.isSecret(msg) or type(msg) ~= "string" then return false end
  -- our tag's own shape: "<LS>", or a zone number, "want" or "not" first ("<LSD>" or "<LS Raiders>"
  -- closing a line is somebody's guild)
  local body = string.match(msg, "<LS([^<>]*)>%s*$")
  if not body or not (body == "" or string.find(body, "^ %d") or string.find(body, "^ want %d") or string.find(body, "^ not %d")) then return false end
  if H.isSecret(author) or type(author) ~= "string" or author == "" then return true end
  return H.withRealm(author) ~= H.fullName("player")
end

function Send.filterNotice(_, _, _, _, _, _, _, _, _, _, base)
  return Send.isHub(base)
end

-- The chat edit box the line goes into.
function Send.editBox()
  local f = ChatFrameUtil and ChatFrameUtil.GetActiveWindow
  local box = type(f) == "function" and select(2, pcall(f)) or nil
  if type(box) ~= "table" then box = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox end
  if type(box) ~= "table" then box = _G.ChatFrame1EditBox end
  return type(box) == "table" and box or nil
end

function Send.boxText()
  local box = Send.editBox()
  if not (box and type(box.GetText) == "function") then return nil end
  local ok, s = pcall(box.GetText, box)
  if ok and not H.isSecret(s) and type(s) == "string" then return s end
  return nil
end

-- The line into the chat box, one frame later (a slash command runs inside the box's own send,
-- which empties the box right after; a frame later it is free). The State.invitePending line is remembered
-- until its own echo comes back (Send.echo) or the box has let go of it (Send.tick).
function Send.box(line, kind, channel, where, ask)
  local prefix = kind == "GUILD" and (SLASH_GUILD1 or "/g") or ("/" .. tostring(channel))
  local text = prefix .. " " .. line
  Send.count = Send.count + 1
  Send.pending = { id = Send.count, body = line, text = text, where = where, kind = kind, channel = channel,
                   from = ask.from, want = ask.want, via = ask.via, at = GetTime() }
  State.notice = nil   -- a State.notice from before the click must not stand in for the line's own instruction
  H.log("ask", "in the box", State.current, ask.want, (ask.via or "?") .. " " .. where)
  local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
  if type(open) ~= "function" then
    H.setNotice("Type this in chat: " .. text, 60)
    return
  end
  local id = Send.count
  C_Timer.After(0, function()
    if not (Send.pending and Send.pending.id == id) then return end
    -- the box OpenChat will use, as it stands before our line (Send.restoreBox)
    local chooser = ChatFrameUtil and ChatFrameUtil.ChooseBoxForSend
    if type(chooser) == "function" then
      local ok, box = pcall(chooser, DEFAULT_CHAT_FRAME)
      if ok and type(box) == "table" and type(box.GetAttribute) == "function" then
        local okA, target = pcall(box.GetAttribute, box, "channelTarget")
        Send.pending.box, Send.pending.prevChannel = box, (okA and not H.isSecret(target)) and target or nil
      end
    end
    pcall(open, text, DEFAULT_CHAT_FRAME)
  end)
  if not Send.ticker and C_Timer.NewTicker then Send.ticker = C_Timer.NewTicker(1, Send.tick) end
end

-- The line is dropped: nothing went out. The box is emptied only when it still holds our line.
function Send.drop(why, line)
  local p = Send.pending
  if not p then return end
  Send.pending = nil
  local s = Send.boxText()
  if s and string.find(s, p.body, 1, true) then
    local box = Send.editBox()
    if box and type(box.SetText) == "function" then pcall(box.SetText, box, "") end
  end
  H.log("ask", "dropped", State.current, p.want, why)
  if line then H.setNotice(line, 15) end
  UI.refresh()
end

-- Once a second while a line is State.invitePending: as long as the box holds it the player can still send
-- it, however long that takes; once it is gone (sent or Escape) the echo has ECHO_WAIT to come.
function Send.tick()
  local p = Send.pending
  if not p then
    if Send.ticker then Send.ticker:Cancel(); Send.ticker = nil end
    return
  end
  local now = GetTime()
  local s = Send.boxText()
  if s == nil then
    if now - p.at > Send.BOX_TTL then Send.drop("box unreadable", "Request not sent - click Swap layer and press Enter.") end
    return
  end
  if string.find(s, p.body, 1, true) then
    p.seen, p.goneAt = true, nil
    return
  end
  if not p.seen then
    if now - p.at >= 2 then Send.drop("never in the box", "Open the chat box, then click Swap layer again.") end
    return
  end
  p.goneAt = p.goneAt or now
  if now - p.goneAt >= Send.ECHO_WAIT then Send.drop("no echo", "Request not sent - click Swap layer and press Enter.") end
end

-- Blizzard's own hook just before the box sends: the Enter is noted (the log tells a line never
-- sent from one the realm refused), the box counts as having State.held the line (an Enter before the
-- ticker's first look must not read as "never in the box"), and a guild line's State.notes go ahead of it.
function Send.preSend(box)
  local p = Send.pending
  if not (p and box and type(box.GetText) == "function") then return end
  local ok, s = pcall(box.GetText, box)
  if ok and type(s) == "string" and string.find(s, p.body, 1, true) then
    p.enterAt, p.seen = GetTime(), true
    H.log("box", "enter", p.where)
    -- 1.14.4: the sticky type is still the one from before our line here (Blizzard sets it after the
    -- send): a frame later the box goes back to it
    if p.where == "hub" and type(box.GetStickyType) == "function" then
      local okS, sticky = pcall(box.GetStickyType, box)
      local prev = { sticky = (okS and not H.isSecret(sticky) and type(sticky) == "string") and sticky or "SAY",
                     channel = (p.box == box) and p.prevChannel or nil, hub = p.channel }
      C_Timer.After(0, function() Send.restoreBox(box, prev) end)
    end
  end
end

-- Our own line State.came back (onChat): the ask is out. A line that carries our tag starts the wait
-- even when nothing was State.invitePending any more (an Enter long after the click); a plain "inv layer" of
-- ours in the State.invitePending channel counts too. An ask already waiting is left alone.
function Send.echo(where, msg)
  local now = GetTime()
  local p = Send.pending
  local tag = H.routeTag(msg)
  if not (tag or (p and p.where == where)) then return end
  if not p and State.swap and not State.swap.joinedAt and now - State.swap.at <= SWAP_TTL then return end
  local from = p and p.from or State.current
  local want = p and p.want or (tag and tag.want) or nil
  State.swap = { at = now, from = from, want = want, channel = true }
  State.swap.where, State.swap.zone = where, Send.zoneKey()
  H.log("ask", "sent by you", State.current, want, where .. (tag and "" or " without the tag"))
  if where == "layer" then H.readChannelCount("ask") end
  Send.lastAt[where] = { zone = State.swap.zone, at = now }
  if where == "hub" then
    local s = State.swap
    C_Timer.After(Send.HUB_WAIT, function() Send.hubCheck(s) end)
  end
  Send.pending, State.notice = nil, nil
  UI.refresh()
end

-- The world moved or a group State.came while a line waited for its Enter: the line names a place
-- that is no longer ours, so it is dropped.
function Send.moved(line)
  if Send.pending then Send.drop("moved", line) end
  Who.moved(line)
end

-- What the server says about a channel (CHAT_MSG_CHANNEL_NOTICE and _USER). The layer channel
-- and General are the two that matter; each kind of State.notice is logged once per channel per
-- session, with a count, and never more than 20 kinds - the live client asks to join a zone
-- channel every 0.27 s and is refused each time.
function Send.notice(kind, channelName, zoneChannelID, index, base)
  if H.isSecret(kind) or type(kind) ~= "string" then return end
  local name = (not H.isSecret(base) and type(base) == "string" and base ~= "") and base
    or ((not H.isSecret(channelName) and type(channelName) == "string") and (string.gsub(channelName, "^%d+%.%s*", "")) or "")
  local layer = string.lower(name) == LAYER_CHANNEL
  local general = not H.isSecret(zoneChannelID) and zoneChannelID == 1
  local key = kind .. "|" .. string.lower(name)
  local e = Send.notices[key]
  if e then
    e.n = (e.n or 1) + 1
    e.c = e.n .. " times, last " .. date("%H:%M:%S")
  elseif Send.noticeCount < 20 then
    Send.noticeCount = Send.noticeCount + 1
    e = H.log("notice", kind, name ~= "" and name or "?", nil, (not H.isSecret(index) and index ~= nil) and tostring(index) or nil)
    if e then e.n = 1; Send.notices[key] = e end
  end
  if Send.isHub(name) then Send.hubNotice(kind); return end
  if not (layer or general) then return end
  local p = Send.pending
  if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then
    if layer then Send.layerClosed = nil; Send.comms.CHANNEL = nil end
  elseif kind == "YOU_LEFT" then
    if layer and p and p.where == "layer" then Send.drop("left the channel", "You left the layer channel - click Swap layer again.") end
  elseif kind == "NOT_ALLOWED_IN_CHANNEL" or kind == "MUTED" or kind == "NOT_MEMBER" or kind == "BANNED" or kind == "WRONG_PASSWORD" then
    if layer then
      Send.layerClosed = true
      if p and p.where == "layer" then
        local id = Send.generalId()
        if id then
          Send.box(p.body, "CHANNEL", id, "general", p)
          H.setNotice("The layer channel refused your line - it is set for General now, press Enter.", 20)
          UI.refresh()
        else
          Send.drop(kind, "The layer channel refused your line, and you are not in General - type /join general, then click Swap layer again.")
        end
      elseif Send.direct and State.swap and not State.swap.joinedAt and State.swap == Send.direct.swap and GetTime() - Send.direct.at < 5 then
        -- a line Xius Layer Swap sent itself was refused: nothing went out, so the wait it started ends,
        -- and the same line goes into the box for the player's own Enter
        State.swap = nil
        local direct = Send.direct
        Send.direct = nil
        H.log("ask", "refused by the realm", State.current, direct.want, kind)
        local id = Send.generalId()
        Send.box(direct.line, "CHANNEL", id or direct.channel, id and "general" or "layer", direct)
        H.setNotice("The game refused Xius Layer Swap's line - it is in the chat box now, press Enter.", 20)
        UI.refresh()
      end
    elseif general and p and p.where == "general" then
      Send.drop(kind, "This realm does not let you post the request here.")
    end
  elseif kind == "TRIAL_RESTRICTED" then
    if p then Send.drop(kind, "Your account cannot post in this channel (trial restriction).") end
  elseif kind == "THROTTLED" then
    if p then H.setNotice("The channel is throttled - wait a moment, then press Enter.", 15); UI.refresh() end
  end
end

-- What the server says about the hub (from Send.notice, logged there).
function Send.hubNotice(kind)
  local p = Send.pending
  if not Send.HUB_ASKS then
    -- read, never asked (1.14.6): the game's own rejoin at login stays out of the chat windows,
    -- nothing is said, and Send.notice has logged a refusal already
    if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then Send.hubClosed = nil; Send.hideHub(); Send.leaveHub()
    elseif Send.REFUSED[kind] then Send.hubClosed = true end
    return
  end
  if kind == "YOU_JOINED" or kind == "YOU_CHANGED" then
    local back = Send.left()
    Send.hubClosed, Send.refusedSaid = nil, nil
    Send.setLeft(nil)
    if type(XiusLayerDB.hubRefused) == "table" then XiusLayerDB.hubRefused[Send.realmKey()] = nil end
    Send.hideHub()
    if back then
      H.say("back in the hub channel: requests go there again.")
    elseif not XiusLayerDB.hubSaid then
      XiusLayerDB.hubSaid = true
      H.say("joined the hub channel, kept out of your chat windows: requests go there, so General stays free of them.")
    end
  elseif kind == "YOU_LEFT" then
    Send.setLeft(true)
    if p and p.where == "hub" then Send.drop("left the channel", "You left the hub channel - click Swap layer again.")
    else H.say("left the hub channel: requests go to General now. /join " .. Send.HUB .. " brings it back.") end
  elseif Send.REFUSED[kind] then
    Send.hubClosed = true
    local ours = (p and p.where == "hub") or (Send.hubTriedAt ~= nil and GetTime() - Send.hubTriedAt < 5)
    if kind == "BANNED" or kind == "WRONG_PASSWORD" then Send.refused()
    elseif ours then Send.refused(3600)
    else
      -- the game's own rejoin at login, refused (1.14.5): this session; the next login tries again
      H.log("hub", "refused at rejoin", kind)
      if not Send.refusedSaid then
        Send.refusedSaid = true
        H.say("the hub channel refused you - requests go to General until it lets you back in.")
      end
    end
    if p and p.where == "hub" then
      local id = Send.generalId()
      if id then
        Send.box(p.body, "CHANNEL", id, "general", p)
        H.setNotice("the hub channel refused your line - it is set for General now, press Enter.", 20)
        UI.refresh()
      else
        Send.drop(kind, "the hub channel refused your line, and you are not in General - type /join general, then click Swap layer again.")
      end
    end
  elseif kind == "TRIAL_RESTRICTED" then
    if p then Send.drop(kind, "Your account cannot post in this channel (trial restriction).") end
  elseif kind == "THROTTLED" then
    if p then H.setNotice("The channel is throttled - wait a moment, then press Enter.", 15); UI.refresh() end
  end
end

-- ---------------------------------------------------------------------------------------
-- 1.14.6: the ask without a channel (see the Who table at the top)

-- Does this client and realm offer the way? Forever, where the realm refuses addon chat, with the
-- player search and the addon whisper both there, and the whispers not refused this session.
function Who.can()
  if not (FOREVER and Send.restricted()) or Who.refused then return false end
  local f = C_FriendList
  return type(f) == "table" and type(f.SendWho) == "function" and type(f.GetNumWhoResults) == "function"
    and type(f.GetWhoInfo) == "function" and C_ChatInfo ~= nil and type(C_ChatInfo.SendAddonMessage) == "function"
end

-- The search's answers back to the chat, for the player's own /who - unless one of the game's who
-- lists is open and wants them. Only once our question is answered (Who.release): an State.answer that
-- comes after a stop or a timeout would otherwise land in the player's chat.
function Who.uiBack()
  local f = C_FriendList and C_FriendList.SetWhoToUi
  if type(f) ~= "function" then return end
  for _, name in ipairs({ "LFGWhoListFrame", "WhoFrame" }) do
    local frame = _G[name]
    if type(frame) == "table" and type(frame.IsVisible) == "function" and select(2, pcall(frame.IsVisible, frame)) == true then return end
  end
  pcall(f, false)
end

-- The game's own who lists that open their window on any who State.answer while the social system is off
-- (Forever's group finder, LFGWhoListMixin:UpdateWhoList; the old Friends window): out of the event
-- while our question is out, unless the player has that list open, and back after it.
Who.LISTS = { "LFGWhoListFrame", "FriendsFrame" }
function Who.hush()
  if H.inCombatSafe() then return end
  Who.muted = Who.muted or {}
  for _, name in ipairs(Who.LISTS) do
    local frame = _G[name]
    if type(frame) == "table" and not Who.muted[name] and type(frame.IsEventRegistered) == "function" and type(frame.UnregisterEvent) == "function" then
      local okR, reg = pcall(frame.IsEventRegistered, frame, "WHO_LIST_UPDATE")
      local okV, seen = pcall(frame.IsVisible, frame)
      if okR and reg == true and okV and seen ~= true and pcall(frame.UnregisterEvent, frame, "WHO_LIST_UPDATE") then Who.muted[name] = frame end
    end
  end
end

-- Our question is done with: answered, or given up LATE seconds after it went out.
function Who.release(p)
  if p and Who.inFlight ~= p then return end
  Who.inFlight = nil
  if not H.inCombatSafe() then
    for name, frame in pairs(Who.muted or {}) do
      pcall(frame.RegisterEvent, frame, "WHO_LIST_UPDATE")
      Who.muted[name] = nil
    end
  end
  Who.uiBack()
end

-- The search, from a click (the one moment the game answers an addon's /who): the players of the
-- zone, on every layer of the realm. Returns true when the game took the question; otherwise
-- false and why, and the click goes the old way.
-- What this click asks: our own zone, then the zone one level band at a time (BANDS slices), in
-- turn - only a host in our zone moves us. Without a zone name the level range of the realm.
-- The zone term of a search in the client's own language: the game's own who list builds it from WHO_TAG_ZONE,
-- which is not "z-" on every client (a user on CurseForge, 13 Nov 2026: on the Russian client it is Cyrillic,
-- and every search there found nobody).
function Who.zoneTerm(zone)
  local tag = WHO_TAG_ZONE
  if H.isSecret(tag) or type(tag) ~= "string" or tag == "" then tag = "z-" end
  return tag .. '"' .. zone .. '"'
end

function Who.filter(zone)
  local okM, m = pcall(GetMaxPlayerLevel)
  local max = okM and not H.isSecret(m) and tonumber(m) or nil
  if not max or max < 10 then max = 60 end
  Who.band = ((Who.band or -1) + 1) % (Who.BANDS + 1)
  local z = zone and Who.zoneTerm(zone) or nil
  if Who.band == 0 then return z or ("1-" .. max) end
  local size = math.ceil(max / Who.BANDS)
  local lo = (Who.band - 1) * size + 1
  local band = lo .. "-" .. math.min(max, lo + size - 1)
  return z and (z .. " " .. band) or band
end

-- The creatures around us, read for the layer (observe): the nameplates the game shows, the
-- target and the mouseover. After a join they tell whether it moved us (1.14.8).
function Who.scan(label, noMouse)
  Who.scanBy = label or "scan"
  local plates = Layer.NAMEPLATE_UNITS
  for i = 1, 40 do
    local unit = plates[i]
    if H.unitExistsSafe(unit) then H.observe(unit) end
  end
  H.observe("target")
  if not noMouse then H.observe("mouseover") end
  if H.plainTrue(IsInGroup) and not H.plainTrue(IsInRaid) then
    local party = Layer.PARTY_UNITS
    for i = 1, #party do
      local unit = party[i] .. "target"
      if H.unitExistsSafe(unit) then H.observe(unit) end
    end
  end
  Who.scanBy = nil
end

-- What this click asks: the players on our zone's map, then the map one class at a time (the
-- label is what the log shows); the zone by name where the map is unknown or the client refused it.
-- The zone's name goes along in the text, as the group finder's own list lets a player type one: a
-- server that ignored the map would still narrow the State.answer to the zone, as before the map.
function Who.query(zone, map)
  if map and not Who.noMap then
    Who.round = ((Who.round or -1) + 1) % (#Who.CLASSES + 1)
    local cls = Who.round > 0 and Who.CLASSES[Who.round] or nil
    return zone and Who.zoneTerm(zone) or "", { classIDs = cls and { cls } or {}, raceIDs = {}, uiMapIDs = { map } },
      "map " .. map .. (cls and (" class " .. cls) or "")
  end
  local f = Who.filter(zone)
  return f, nil, f
end

function Who.rescan(label)
  if GetTime() - (Who.borderAt or -1000) < Who.BORDER_QUIET then return end
  Who.scan(label or "rescan")
end

-- 1.14.27 (Adam, 17 Nov 2026: "hvordan ls detecter layer hurtigere og selvst�ndigt"; his logs: the layer unknown 17% of the
-- time, a median 25 s after a zone border and 19 s after a login): while the layer is unknown, the units already in
-- view - nameplates, target, mouseover - are read every Layer.POLL_EVERY s, not only when a new one appears. A border's
-- quiet time and the stale list after a transfer still hold (Who.rescan, observe). Nothing is sent; not in an instance.
Layer.POLL_EVERY = 1
Layer.POLL_FOR = 240
Layer.PLATES = { "nameplateShowEnemies", "nameplateShowFriendlyNPCs", "nameplateShowAll" }
Layer.FLASH_FOR, Layer.FLASH_EVERY = 3, 12
function Layer.selfRead() return XiusLayerDB.selfRead ~= false end
function Layer.cvar(name, value)
  local get, set = (C_CVar and C_CVar.GetCVar) or GetCVar, (C_CVar and C_CVar.SetCVar) or SetCVar
  if type(get) ~= "function" or type(set) ~= "function" then return nil end
  if value ~= nil then return pcall(set, name, value) end
  local ok, v = pcall(get, name)
  if not ok or H.isSecret(v) or v == nil then return nil end
  return tostring(v)
end
-- the settings back as they were: when the layer is read, the moment is over, the box is unticked, or at a login
-- 1.14.28 (Adam, 17 Nov 2026: "kun roder i indstillingen hvis den er skyld i at have efterladt den"): only the settings
-- Xius Layer Swap switched on itself are on the list, and one is put back only while it still stands at the 1 Xius Layer Swap set - a
-- setting the player changed meanwhile is the player's. now == nil (a logout or reload): at once, not after the moment.
function Layer.plates(now)
  local back = XiusLayerDB.platesBack
  if type(back) ~= "table" then return end
  local f = Layer.flash
  -- shown until the layer is read and a second creature has agreed, at most Layer.FLASH_FOR s
  -- 1.14.28 (Adam, 17 Nov 2026: "det skal ske samtidigt"): back the moment the layer is read - setCurrent calls here - and
  -- not after a second creature; that one is read from what comes into view by itself (Layer.single keeps the poll on)
  if now and f and State.current == nil and Layer.selfRead() and now - (f.at or 0) < Layer.FLASH_FOR then return end
  if H.inCombatSafe() then return end
  if type((C_CVar and C_CVar.SetCVar) or SetCVar) ~= "function" then return end   -- kept until it can be put back
  local t0 = type(debugprofilestop) == "function" and debugprofilestop() or nil
  for name, old in pairs(back) do
    if Layer.cvar(name) == "1" then Layer.cvar(name, old) end
  end
  XiusLayerDB.platesBack, Layer.flash = nil, nil
  H.log("plates", "back", State.current and "the layer read" or "no layer",
    (not now and "at logout") or (f and string.format("%.1f s shown", now - f.at)) or "left from before",
    t0 and string.format("%.1f ms", debugprofilestop() - t0) or nil)
  UI.refresh(); UI.refreshMini()
end
Layer.FLASH_LINE = "Reading your layer: nameplates shown for a moment."
-- 1.14.28 (Adam's log of 17 Nov 2026, 16:12-16:14: two minutes without a layer and without a blink, and nothing to say
-- why): the reason a blink is left out is logged, once per reason in each unknown stretch. Sent to no one.
function Layer.skip(why)
  if Layer.skipWhy == why then return end
  Layer.skipWhy = why
  H.log("plates", "left out", why)
end
function Layer.flashOn(now)
  if Layer.flash or XiusLayerDB.platesBack then return end
  if not Layer.selfRead() then return Layer.skip("the box is off") end
  if now - (Layer.flashLast or -1000) < Layer.FLASH_EVERY then return end
  if H.inCombatSafe() then return Layer.skip("in combat") end
  -- Adam, 17 Nov 2026: "samme i instance som dun pvp, Group finder, osv n�r Xius Layer Swap bliver irrelevant" - an instance is
  -- out already (Layer.poll); so is a listing in the group finder, and a group that is neither a State.swap's nor our own
  -- host group: there no State.swap is asked for and none is State.hosted, so the layer can wait for what comes into view
  if Host.listed() then return Layer.skip("listed in the group finder") end
  -- not on a flight path: it crosses zone borders all the way, and each would blink the plates below
  if type(UnitOnTaxi) == "function" then
    local okT, taxi = pcall(UnitOnTaxi, "player")
    if okT and taxi == true then return Layer.skip("on a flight path") end
  end
  local back, names, readable = {}, {}, 0
  for _, name in ipairs(Layer.PLATES) do
    local v = Layer.cvar(name)
    if v ~= nil then readable = readable + 1 end
    if v ~= nil and v ~= "1" then back[name], names[#names + 1] = v, name end
  end
  Layer.flashLast = now
  if #names == 0 then return Layer.skip(readable > 0 and "all nameplates are shown already" or "the nameplate settings cannot be read") end   -- what is in view is all there is
  XiusLayerDB.platesBack = back    -- kept before the first change, so nothing is lost should the game close
  local t0 = type(debugprofilestop) == "function" and debugprofilestop() or nil
  for _, name in ipairs(names) do Layer.cvar(name, "1") end
  local ms = t0 and (debugprofilestop() - t0) or nil
  local why = Layer.wanted and Layer.wanted.why or "?"
  Layer.flash = { at = now }
  Layer.skipWhy, Layer.wanted = nil, nil   -- once per need
  H.log("plates", "shown", table.concat(names, ", "), "for " .. why, ms and string.format("%.1f ms", ms) or nil)
  -- said once for good, so nobody has to search for what showed them; after that the panel and the mini bar say it
  if not XiusLayerDB.platesSaid then
    XiusLayerDB.platesSaid = true
    H.say("showed nameplates for a moment to read your layer, and put them back as they were. The box Read layer by itself in the options turns this off.")
  end
  if State.current ~= nil then Layer.plates(now) else UI.refresh(); UI.refreshMini() end   -- read while they were switched on: back at once
end
-- 1.14.29 (a user on CurseForge, 17 Nov 2026: stutter when groups form and end; Adam: "blink ikke tages i brug n�r g�st
-- swapper for b�de host og g�st", "byg det"): the nameplates are shown on demand only - Layer.want - when the layer is
-- needed: a request reaches a host that has not read its layer, the player's own request waits for the layer, or the
-- UI.panel is opened. Once per need, never in a group - a State.swap's or any other - and never because the game moved the
-- player: a transfer, a login or a zone border alone shows nothing. A need not met within Layer.WANT_FOR s is dropped.
Layer.WANT_FOR = 20   -- above Who.BORDER_QUIET, so a zone border's need is still open when its quiet time ends
function Layer.blink(now)
  local w = Layer.wanted
  if not w then return end
  if State.current ~= nil then Layer.wanted = nil; return end
  -- 1.14.30 (Adam's log of 17 Nov 2026, 18:17-18:21: the need of a zone border ran out in the air, and the layer stayed
  -- unread half a minute after the landing; "Ja, byg det"): a need State.held back by a flight path is kept until the landing
  -- and met there - one showing, once the last border's quiet time is over
  if type(UnitOnTaxi) == "function" then
    local okT, taxi = pcall(UnitOnTaxi, "player")
    if okT and taxi == true then w.at = now; return Layer.skip("on a flight path") end
  end
  if now - (w.at or 0) > Layer.WANT_FOR then Layer.wanted = nil; return end
  if IsInGroup() then Layer.wanted = nil; return Layer.skip("in a group") end
  if type(IsInInstance) == "function" then
    local okI, inside = pcall(IsInInstance)
    if okI and not H.isSecret(inside) and inside then return Layer.skip("in an instance") end
  end
  if now - (Who.borderAt or -1000) < Who.BORDER_QUIET then return end
  -- 1.14.31 (Adam's log of 17 Nov 2026, 21:51: the game sent a transfer 2 s after the login, the nameplates were shown
  -- right after it and stood 3 s without a layer - within Layer.STALE_FOR of a transfer one creature is not believed):
  -- the showing waits until that time is over, so the one creature it brings into view reads the layer
  if now - State.lastShardAt < Layer.SHARD_QUIET then return end   -- 1.14.31: 3 s, since a creature new in view is believed then
  Layer.flashOn(now)
end
function Layer.want(why)
  if State.current ~= nil then return end
  local now = GetTime()
  Layer.wanted = { why = why, at = now }
  Layer.pollFrom, Layer.pollOver = now, nil   -- and the units in view are read again every second
  Layer.blink(now)
end
function Layer.poll()
  local now = GetTime()
  Layer.plates(now)
  local p = XiusLayerPanel
  local open = p ~= nil and p:IsShown() == true
  if open and not Layer.wasOpen then Layer.want("the panel") end
  Layer.wasOpen = open
  if State.current ~= nil and not Layer.single then return end
  if now - (Layer.pollFrom or Layer.loginAt or 0) > Layer.POLL_FOR then
    if not Layer.pollOver then Layer.pollOver = true; H.log("layerPoll", "gave up", Layer.POLL_FOR .. " s without a layer") end
    return
  end
  local okI, inside = pcall(IsInInstance)
  if okI and inside then return Layer.skip("in an instance") end
  if now - (Who.borderAt or -1000) < Who.BORDER_QUIET then return end
  Who.scan("poll", true)
  Layer.blink(now)
end

function Who.ask(ask)
  local zone = Layer.zone()
  if H.isSecret(zone) or type(zone) ~= "string" or zone == "" then zone = nil end
  Who.count = (Who.count or 0) + 1
  local text, filters, label = Who.query(zone, H.zoneOf("player"))
  -- 1.14.14: an ask for new State.layers only names the State.layers seen in this zone (Layer.seen)
  for name, at in pairs(Who.sentTo) do
    if GetTime() - at > 60 then Who.sentTo[name] = nil end
  end
  local more = ask.fresh and not ask.want and Layer.seen() or nil
  if more and #more == 0 then more = nil end
  local p = { id = Who.count, from = ask.from, want = ask.want, via = ask.via, at = GetTime(), zone = Send.zoneKey(),
              zoneName = zone, line = H.askText(ask.want, nil, true, more), filter = label, sent = 0, rounds = 0, seen = more }
  p.slice = filters and (Who.round or 0) or (Who.band or 0)
  Who.pending, Who.inFlight = p, p
  Who.hush()
  if type(C_FriendList.SetWhoToUi) == "function" then pcall(C_FriendList.SetWhoToUi, true) end
  local origin = (Enum and Enum.SocialWhoOrigin and Enum.SocialWhoOrigin.Social) or 1
  local ok, err
  if filters then
    ok, err = pcall(C_FriendList.SendWho, text, origin, filters)
    if not ok then
      -- this client takes no map filter: the zone by name from now on
      Who.noMap = true
      H.log("who", "map filter refused", tostring(err))
      text, filters = Who.filter(zone), nil
      p.filter = text
    end
  end
  if not filters then ok, err = pcall(C_FriendList.SendWho, text, origin) end
  if not ok then
    Who.pending = nil
    Who.release(p)
    return false, "SendWho: " .. tostring(err)
  end
  C_Timer.After(Who.LATE, function() Who.release(p) end)
  Who.lastAt = p.at
  State.notice = nil
  H.log("who", "asked", p.filter, ask.via)
  C_Timer.After(Who.WAIT, function() Who.timeout(p) end)
  return true
end

-- No State.answer to the search within WAIT: nothing went out, and the click is free again.
function Who.timeout(p)
  if Who.pending ~= p or p.names then return end
  Who.pending = nil
  H.log("who", "no answer", p.filter, Who.WAIT .. " s")
  local line = "The search for players got no answer - click Swap layer again in a moment."
  H.setNotice(line, 15)
  H.say(line)
  UI.refresh()
end

-- Whether a click now can reach players the search did not show: its list was full, or it asked one class or level
-- band of a zone whose whole list was full.
function Who.more(p)
  if type(p) ~= "table" then return false end
  return p.full == true or (p.slice ~= nil and p.slice ~= 0 and Who.zoneFull[p.zone or "?"] == true)
end

-- 1.14.24 (Adam, 15 Nov 2026; a user on CurseForge "kept getting bounced between the same two guildies" - a guildmate that
-- answered as a host is in the book, so it is asked first, again and again - and a player does not want to be a bother
-- to their own guild): the player search does not ask the player's own guild first, the book's hosts among them.
-- 1.14.25 (Adam: "det skal bare ikke v�re f�rste prioritet"): the guild is asked LAST, not left out - after the others,
-- only when none of them invites (Who.guildLater), and at once when the search found nobody else. The who list names
-- every player's guild (fullGuildName, "Guild-Realm" for a guild of another realm); the player's own comes from
-- GetGuildInfo, which can still be empty a while after a login - then the guild is asked with everyone, as before.
Who.AVOID_FOR, Who.avoid = 20, {}
Who.MOVER_FOR = 600
function Who.avoidHost(name, layer, secs)
  if H.isSecret(name) or type(name) ~= "string" or not layer then return end
  local key, now = string.match(name, "^([^%-]+)") or name, GetTime()
  local untilAt, e = now + (secs or Who.AVOID_FOR), Who.avoid[key]
  if e and Layer.same(e.layer, layer) and e.untilAt > untilAt then untilAt = e.untilAt end
  Who.avoid[key] = { at = now, untilAt = untilAt, layer = layer }
end
function Who.avoided(name)
  if H.isSecret(name) or type(name) ~= "string" then return false end
  local key = string.match(name, "^([^%-]+)") or name
  local e = Who.avoid[key]
  if not e then return false end
  if not e.untilAt or GetTime() > e.untilAt then Who.avoid[key] = nil; return false end
  return State.current ~= nil and Layer.same(e.layer, State.current)
end

-- The game's State.answer (WHO_LIST_UPDATE): the names, without our own, and the first burst.
function Who.results()
  local q = Who.inFlight
  if not q then return end
  local p = Who.pending
  local mine = p == q and not p.names
  local okN, n, total = pcall(C_FriendList.GetNumWhoResults)
  if not okN or H.isSecret(n) or type(n) ~= "number" then n = 0 end
  if H.isSecret(total) or type(total) ~= "number" then total = n end
  local me, names, others, seen, unread, areas = H.fullName("player"), {}, {}, {}, 0, {}
  local avoided = 0
  for i = 1, (mine and math.min(n, Who.MAX) or 0) do
    local ok, info = pcall(C_FriendList.GetWhoInfo, i)
    local name = (ok and type(info) == "table" and not H.isSecret(info)) and info.fullName or nil
    if H.isSecret(name) or type(name) ~= "string" or name == "" then unread = unread + 1 end
    if not H.isSecret(name) and type(name) == "string" and name ~= "" and not seen[name] then
      seen[name] = true
      local short = FOREVER and string.match(name, "^([^%-]+)") or name
      if short ~= me and name ~= me then
        local area = info.area
        if not H.isSecret(area) and type(area) == "string" then areas[area] = (areas[area] or 0) + 1 end
        if Who.avoided(name) then
          avoided = avoided + 1
        elseif q.zoneName and not H.isSecret(area) and area == q.zoneName then names[#names + 1] = name
        else others[#others + 1] = name end
      end
    end
  end
  Who.release(q)
  if not mine then H.log("who", "late answer", q.filter, "dropped"); return end
  local here = #names
  for _, name in ipairs(others) do names[#names + 1] = name end
  local found = #names
  names = Who.fresh(names)
  local before = found - #names
  p.full, p.before = n >= Who.LIST_CAP, before
  if p.slice == 0 then Who.zoneFull[p.zone or "?"] = p.full end
  names = Who.known(names)
  p.names, p.total, p.queue = names, total, {}
  for i, name in ipairs(names) do p.queue[i] = name end
  H.log("who", #names .. (#names == 1 and " player" or " players"), "of " .. total, p.filter,
      "rows " .. n .. ", unreadable " .. unread .. ", in your zone " .. here .. (before > 0 and (", asked before " .. before) or "")
      .. (avoided > 0 and (", on your layer left out " .. avoided) or ""))
  local list = {}
  for area, k in pairs(areas) do list[#list + 1] = { area, k } end
  table.sort(list, function(a, b) return a[2] > b[2] or (a[2] == b[2] and a[1] < b[1]) end)
  local parts = {}
  for i = 1, math.min(#list, 4) do parts[i] = list[i][1] .. " " .. list[i][2] end
  if #parts > 0 then H.log("whoAreas", table.concat(parts, ", "), #list > 4 and ((#list - 4) .. " more") or nil) end
  if #names == 0 and before > 0 then
    Who.pending = nil
    H.log("ask", "everyone asked before", State.current, p.want, p.via)
    local line = Who.more(p) and "All this search found were asked before. Click again to ask more players."
      or ("Everyone here was asked within " .. math.floor(Who.ASKED_FOR / 3600) .. " h. Try later or a busier zone.")
    H.setNotice(line, 15)
    H.say(line)
    UI.refresh()
    return
  end
  if #names == 0 then
    Who.pending = nil
    H.log("ask", "nobody in the zone", State.current, p.want, p.via)
    local line = "The search found nobody else - try again in a moment."
    H.setNotice(line, 15)
    H.say(line)
    UI.refresh()
    return
  end
  Who.send(p)
end

-- The book: a Xius Layer Swap user who answered an ask of ours, by name without the realm.
function Who.remember(name, layer, zone, host)
  if not FOREVER or H.isSecret(name) or type(name) ~= "string" or name == "" then return end
  local book = XiusLayerDB.book
  if type(book) ~= "table" then book = {}; XiusLayerDB.book = book end
  local key = string.match(name, "^([^%-]+)") or name
  local e = book[key] or {}
  e.layer, e.zone, e.at, e.gone = layer or e.layer, zone or e.zone, time(), nil
  if host ~= nil then e.host = host and true or nil end
  book[key] = e
end

-- At login: entries older than BOOK_TTL go, and the newest BOOK_MAX stay.
function Who.prune()
  local book = XiusLayerDB.book
  if type(book) ~= "table" then return end
  local list = {}
  for key, e in pairs(book) do
    if type(e) ~= "table" or type(e.at) ~= "number" or time() - e.at > Who.BOOK_TTL then book[key] = nil
    else list[#list + 1] = key end
  end
  if #list > Who.BOOK_MAX then
    table.sort(list, function(a, b) return book[a].at > book[b].at end)
    for i = Who.BOOK_MAX + 1, #list do book[list[i]] = nil end
  end
end

-- 1.14.12: the players a search whispered, by the name it whispered (XiusLayerDB.asked[name] = time()). A player
-- asked in the last ASKED_FOR seconds who did not State.answer is not asked again: only a Xius Layer Swap user can
-- State.answer, and an State.answer puts the player in the book, which is always asked. Players told of Blizzard
-- silences (CurseForge, 10 Nov 2026), and one of our own sessions whispered 481 times in 7 minutes,
-- most of them the same players again. Kept under ASKED_MAX names, the newest.
function Who.pruneAsked()
  local asked = XiusLayerDB.asked
  if type(asked) ~= "table" then XiusLayerDB.asked = {}; return end
  local now, list = time(), {}
  for name, at in pairs(asked) do
    if type(at) ~= "number" or now - at >= Who.ASKED_FOR then asked[name] = nil else list[#list + 1] = name end
  end
  if #list > Who.ASKED_MAX then
    table.sort(list, function(a, b) return asked[a] > asked[b] end)
    for i = Who.ASKED_MAX + 1, #list do asked[list[i]] = nil end
  end
end

-- The search's names without the players asked lately who did not State.answer, in their order.
function Who.fresh(names)
  Who.pruneAsked()
  local asked = XiusLayerDB.asked
  local book = type(XiusLayerDB.book) == "table" and XiusLayerDB.book or {}
  local keep = {}
  for _, name in ipairs(names) do
    local e = book[string.match(name, "^([^%-]+)") or name]
    if e and type(e.gone) == "number" and time() - e.gone < Who.GONE_FOR then e = nil end   -- not found lately (Who.notPlaying)
    if not asked[name] or e then keep[#keep + 1] = name end
  end
  return keep
end

function Who.mark(name)
  if type(XiusLayerDB.asked) ~= "table" then XiusLayerDB.asked = {} end
  XiusLayerDB.asked[name] = time()
end

-- The search's names with the hosts from the book first, the rest in their order.
function Who.known(names)
  local book = type(XiusLayerDB.book) == "table" and XiusLayerDB.book or nil
  if not book then return names end
  local first, rest = {}, {}
  for _, name in ipairs(names) do
    local e = book[string.match(name, "^([^%-]+)") or name]
    if e and e.host and not (type(e.gone) == "number" and time() - e.gone < Who.GONE_FOR) then first[#first + 1] = name
    else rest[#rest + 1] = name end
  end
  if #first == 0 then return names end
  H.log("who", "known hosts first", #first)
  for _, name in ipairs(rest) do first[#first + 1] = name end
  return first
end

-- 1.14.14: "No player named 'X' is currently playing." - the game's own line for a whisper it could not deliver, in
-- the client's language (ERR_CHAT_PLAYER_NOT_FOUND_S). The name it carries when we whispered that player within
-- GONE_WAIT seconds, as we whispered it; nil for any other line or name (the player's own /w stays theirs).
function Who.notPlaying(text)
  local g = ERR_CHAT_PLAYER_NOT_FOUND_S
  if H.isSecret(text) or type(text) ~= "string" or H.isSecret(g) or type(g) ~= "string" then return nil end
  local pattern = "^" .. string.gsub(string.gsub(g, "[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"), "%%%%s", "(.+)") .. "$"
  local name = string.match(text, pattern)
  if not name then return nil end
  local now = GetTime()
  for sent, at in pairs(Who.sentTo) do
    if now - at <= Who.GONE_WAIT and (sent == name or (string.match(sent, "^([^%-]+)") or sent) == name) then return sent end
  end
  return nil
end

-- That line State.came for a player we whispered: logged. A stranger is not asked again for ASKED_FOR, like anyone who
-- did not State.answer; one in the book - asked at every click otherwise - is left alone for GONE_FOR, or until it
-- answers again (Who.remember).
function Who.gone(text)
  local name = Who.notPlaying(text)
  if not name then return end
  Who.gonePlayers = Who.gonePlayers or {}
  local now = GetTime()
  -- Drop stale gone markers so long sessions cannot grow this table unbounded.
  for n, t in pairs(Who.gonePlayers) do
    if type(t) ~= "number" or now - t > 300 then
      Who.gonePlayers[n] = nil
    end
  end
  if Who.gonePlayers[name] and now - Who.gonePlayers[name] < Who.GONE_WAIT then return end   -- once per whisper
  Who.gonePlayers[name] = now
  H.log("who", "not playing", name)
  if type(XiusLayerDB.asked) == "table" then XiusLayerDB.asked[name] = time() end
  local e = type(XiusLayerDB.book) == "table" and XiusLayerDB.book[string.match(name, "^([^%-]+)") or name]
  if type(e) == "table" then e.gone = time() end
end

-- The chat windows' filter: the line is ours to hide only for a name we whispered moments ago.
function Who.filterGone(_, _, text)
  if Who.notPlaying(text) then return true end
  return false
end

-- One burst of hidden whispers, BURST at a time and a second apart: the client throttles addon
-- messages (3) - a name it refused waits for the next round; any other refusal is counted and the
-- name dropped. The ask waits from the first whisper the client took (Who.out).
function Who.send(p)
  if Who.pending ~= p then return end
  p.rounds = p.rounds + 1
  local n = 0
  while #p.queue > 0 and n < Who.BURST do
    local name = p.queue[1]
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, NOTE_PREFIX, p.line, "WHISPER", name)
    if ok and not H.isSecret(res) and res == 3 then break end
    table.remove(p.queue, 1)
    n = n + 1
    if ok and not H.isSecret(res) and res == 0 then
      p.sent = p.sent + 1
      Who.mark(name)
      Who.sentTo[name] = GetTime()
      if not p.out then Who.out(p) end
    else
      p.failed = (p.failed or 0) + 1
      p.why = p.why or (ok and (H.isSecret(res) and "secret" or tostring(res)) or ("error: " .. tostring(res)))
    end
  end
  if State.swap and State.swap.who == p then State.swap.reach = p.sent end
  if #p.queue > 0 and p.rounds < Who.ROUNDS then
    C_Timer.After(Who.BURST_WAIT, function() Who.send(p) end)
    UI.refresh()
    return
  end
  Who.pending = nil
  Who.pruneAsked()
  H.log("who", "whispered " .. p.sent .. " of " .. #p.names, p.why and ("refused " .. p.failed .. ": " .. p.why) or nil,
      #p.queue > 0 and (#p.queue .. " left after " .. p.rounds .. " rounds") or nil)
  p.doneAt = GetTime()
  if p.sent > 0 then
    C_Timer.After(Who.ANYWAY_WAIT, function() Who.anyway() end)
    C_Timer.After(Who.ANYWAY_LATE, function() Who.anyway() end)
  end
  if p.sent == 0 and not p.why then
    H.log("ask", "whispers throttled", State.current, p.want, p.via)
    local line = "The game is holding back addon messages - click Swap layer again in a moment."
    H.setNotice(line, 15)
    H.say(line)
  elseif p.sent == 0 then
    Who.refused = p.why or "?"
    H.log("ask", "whispers refused", State.current, p.want, p.via)
    H.setNotice(Who.REFUSED_LINE, 20)
    H.say(Who.REFUSED_LINE)
  end
  UI.refresh()
end

-- The ask is out: the wait for an invite starts, as after a chat line's echo. After HUB_WAIT
-- without one the button offers General (Send.hubCheck, Send.offerGeneral).
function Who.out(p)
  p.out = true
  local now = GetTime()
  State.swap = { at = now, from = p.from, want = p.want, channel = true }
  State.swap.where, State.swap.zone, State.swap.who, State.swap.reach = "direct", p.zone, p, p.sent
  State.swap.seen = p.seen
  H.log("ask", "sent", State.current, p.want, (p.via or "?") .. " direct")
  State.notice = nil
  UI.refresh()
end

-- Stop asking during the search or the burst: nothing more goes out. Returns what was State.invitePending.
function Who.stop()
  local p = Who.pending
  if not p then return nil end
  Who.pending = nil
  return p
end

-- The world moved, or a group State.came, while the search or the burst ran: the rest is dropped - the
-- names were the old zone's.
function Who.moved(line)
  local p = Who.stop()
  if not p then return end
  if p.out then
    -- the ask is out already: only the rest of the burst is dropped
    H.log("who", "burst stopped", line and "moved" or "in a group", #p.queue .. " left")
  else
    H.log("ask", "dropped", State.current, p.want, "moved during the search")
    if line then H.setNotice(line, 15) end
  end
  UI.refresh()
end

-- A hidden whisper that is a request: the line a chat ask carries, "inv layer ..." (Who.send).
function Who.isAsk(text)
  return not H.isSecret(text) and type(text) == "string" and string.find(text, "^inv layer") ~= nil
end

-- The host's side: the asker's request by hidden whisper, answered like a line in the layer
-- channel - the zone and the layer from its tag, a "heard" back the same way, an invite from a
-- host on another layer in the zone. The sender as the game names it is kept for the replies.
function Who.onAsk(text, sender)
  if H.isSecret(sender) or type(sender) ~= "string" or sender == "" then return end
  local name = FOREVER and string.match(sender, "^([^%-]+)") or H.withRealm(sender)
  if not name or name == H.fullName("player") then return end
  Who.from[name] = sender
  H.onChat("direct", text, name)
end

-- For /xlayer status.
function Who.state()
  if Who.refused then return "refused by the game this session (" .. tostring(Who.refused) .. ")" end
  if Who.can() then return "ready: Swap layer searches players across the realm and asks each of them out of sight" end
  if not (FOREVER and Send.restricted()) then return "not needed on this realm" end
  return "no player search in this client - requests go to General"
end

function H.requestSwap(target, via, leaving, wantNumber)
  local now = GetTime()
  -- an unanswered request past its time is over; it must not hide what this click says
  if State.swap and not State.swap.joinedAt and now - State.swap.at > SWAP_TTL then State.swap = nil end
  local inst = Layer.instance()
  if inst and not leaving then
    -- before the group check: in a dungeon the player is in a group, and leaving it is not the State.answer
    local line = "No layers in " .. inst .. " - Swap layer works in the open world."
    H.setNotice(line, 10)
    H.say(line)
    UI.refresh()
    return "held"
  end
  if IsInGroup() and not leaving then
    H.setNotice("You are in a group. Leave it to swap layers.", 10)
  elseif (State.swap and now - State.swap.at < SWAP_COOLDOWN) or now - State.stopped.at < SWAP_COOLDOWN then
    return
  elseif (target and Layer.same(target, State.current)) or (wantNumber and wantNumber == H.nwbLayer()) then
    -- said straight out: an older ask still waiting would otherwise hide it
    local line = "You are already on " .. (target and H.layerLabel(target) or ("Layer " .. wantNumber)) .. "."
    H.setNotice(line, 10)
    H.say(line)
    UI.refresh()
    return "held"
  elseif FOREVER and not target and not State.current then
    -- the ask names the layer it leaves, so a host standing on it stays out; without it any
    -- host would invite, ours included (a user on CurseForge, 10 Oct 2026). Read first (1.9).
    local line = "Reading your layer first - target or mouse over an NPC, then ask."
    H.setNotice(line, 10)
    H.say(line)
    H.log("ask", "layer unknown", nil, nil, via)
    Layer.want("your request")
    UI.refresh()
    return "held"
  elseif Send.restricted() then
    -- 1.14.2: this realm does not let an addon post the line, so it goes into the chat box for
    -- the player's own Enter (Send.target says where). Nothing joins the layer channel here: on
    -- these realms the game bars a character from the channel after a line it refused (6 Nov
    -- 2026: three users, two of Adam's characters), and a join it refuses shows the same red
    -- line. 1.14.4: the click joins the hub channel instead (Send.joinHub); this ask goes
    -- where it can now, the next one can use it.
    Send.joinHub()
    -- 1.14.6: without a channel (Who.ask). The box, for General, only for Ask in General and where
    -- the game offers no player search or refused the whispers.
    if Who.refused then
      H.setNotice(Who.REFUSED_LINE, 15)
      H.say(Who.REFUSED_LINE)
      H.log("ask", "whispers refused before", State.current, target, via)
      UI.refresh()
      return "held"
    end
    if via ~= "fallback" and Who.can() then
      if Who.pending then
        local line = "Still searching for players - a moment."
        H.setNotice(line, 5)
        H.say(line)
        return "held"
      end
      if now - (Who.lastAt or -1000) < SWAP_COOLDOWN then return end
      if Send.pending then Send.drop("replaced") end
      local ok, why = Who.ask({ from = State.current, want = target, via = via,
                                fresh = not target and (via == "new" or XiusLayerDB.newOnly == true) })
      if ok then UI.refresh(); return "search" end
      H.log("who", "not asked", why, via)
      local line = "The player search did not start - try again in a moment."
      H.setNotice(line, 15)
      H.say(line)
      UI.refresh()
      return "held"
    end
    local where, id = Send.place(now, via)
    if not id then
      local line = "You are not in General or the layer channel - join General, then click again."
      H.setNotice(line, 15)
      H.say(line)
      H.log("ask", "no channel", State.current, target, via)
      UI.refresh()
      return "held"
    end
    local left = Send.repeatLeft(now, where)
    if left then
      local line = "No host answered your last request in " .. Send.placeName(where) .. " - ask again in " .. math.ceil(left) .. " s."
      H.setNotice(line, 10)
      H.say(line)
      H.log("ask", "not repeated", State.current, target, via .. " " .. where)
      UI.refresh()
      return "held"
    end
    Send.box(H.askText(target, wantNumber, true), "CHANNEL", id, where, { from = State.current, want = target, via = via })
    UI.refresh()
    return "box"
  else
    local channel = GetChannelName(LAYER_CHANNEL)
    if channel == 0 then
      pcall(JoinChannelByName, LAYER_CHANNEL)
      H.setNotice("Joined the layer channel. Click again to ask.", 15)
    else
      -- everyone reads "inv layer"; the note tells a Xius Layer Swap host which layer: the one named,
      -- or any but the State.current one, so a host on this very layer does not State.answer
      local note = (target and ("want " .. target)) or (State.current and ("not " .. State.current)) or "any"
      Near.send("ask", "CHANNEL", channel)
      H.sendZone("CHANNEL", channel)
      H.sendNote(note, "CHANNEL", channel)
      local line = H.askText(target, wantNumber, true)
      local sent, why = H.sendAsk(line, "CHANNEL", channel, "Swap layer")
      if not sent then
        -- nothing went out: nothing to wait for, and no cooldown before the next click
        H.log("ask", why, State.current, target, via)
        UI.refresh()
        return "held"
      end
      -- a ping of our own after the line: its echo says whether the game is passing addon
      -- messages on time right now (0.22-0.40 s until 8 Oct 2026, 68-139 s on 10 Oct). Only a
      -- ping the client took can be waited for (1.14.2: a refused one said "delaying" for ever).
      State.pingCount = State.pingCount + 1
      local ping = "ping " .. State.pingCount .. "-" .. math.floor(now)
      local res = H.sendNote(ping, "CHANNEL", channel)
      H.readChannelCount("ask")
      H.log("ask", "sent", State.current, target, via)
      State.swap = { at = now, from = State.current, want = target, channel = true }
      State.swap.where = "layer"
      if res == 0 then State.swap.ping, State.swap.pingAt, State.swap.echoAt = ping, now, nil
      else State.swap.ping, State.swap.pingAt, State.swap.echoAt = nil, nil, nil end
      -- the line Xius Layer Swap sent itself, for the realm's State.answer (Send.notice). Forever only: the
      -- Classic realms let the line out, and a channel State.notice there changes nothing
      if FOREVER then
        Send.direct = { at = now, line = line, channel = channel, swap = State.swap, from = State.current, want = target, via = via }
      end
      State.notice = nil
    end
  end
  UI.refresh()
end

-- A request that is still waiting for its invite (asked, not yet in a group, within its time).
function H.waitingAsk(now)
  return State.swap ~= nil and not State.swap.joinedAt and now - State.swap.at <= SWAP_TTL
end
State.ownAskWaiting = function() return H.waitingAsk(GetTime()) end

function Host.recordFromLayer(from)
  local z = type(from) == "string" and State.layers[from] and State.layers[from].zone
  if type(from) == "string" and from ~= "unknown" then Host.fromLayer = { layer = from, at = GetTime(), zone = z } end
end
-- Host on but unable to invite now: the Host button turns grey and reads PAUSED, the panel's line and the mini bar say why.
function Host.pauseWhy()
  if not State.hosting or Host.askBusy() or State.swapGroup or State.held then return nil end
  if Host.listed() then return "in the group finder" end
  if H.plainTrue(IsInInstance) then return "in an instance" end
  local members = H.groupMembers()
  if not members then return "in a group" end
  for _, name in ipairs(members) do
    if not State.hosted[name] then return "in a group" end
  end
  if #members > 0 and not UnitIsGroupLeader("player") then return "in a group" end
  if Host.paused() then return "in combat" end
  if Host.refreshing and Host.refreshing() then return "for the world refresh" end
  if Host.left(GetTime()) then return "for a break" end
  return nil
end
-- the host's group ended after the world UI.refresh in it and before the new layer was read (Layer.pending): the State.swap's
-- verdict is still open until it falls, the whole id of before is read back, or Layer.AFTER_FOR has passed
function Layer.verdictOpen()
  local p = Layer.pending
  return p ~= nil and Layer.raw ~= p.rawFrom and GetTime() - p.transferAt <= Layer.AFTER_FOR
end
-- the player's own ask under way: a search, a line waiting in the chat box, an ask waiting, or the host's group until its
-- verdict, also when the group ended first (Layer.verdictOpen)
function Host.askBusy()
  return State.ownAskWaiting() or (State.swapGroup and State.swap ~= nil) or Send.pending ~= nil or (Who.pending ~= nil and not Who.pending.out)
    or Layer.verdictOpen()
end

-- A host in our zone on our own layer heard the ask and cannot move us: counted once per host
-- for the ask that waits, so the panel can say why no invite comes.
-- What Xius Layer Swap users said about the ask that waits: [name] = { layer, zone, host, same }.
-- "same" comes from a host on our layer (1.4 on; such a host is State.hosting by definition), "heard"
-- from every Xius Layer Swap user (1.6 on).
function H.replyFrom(name)
  State.swap.replies = State.swap.replies or {}
  local r = State.swap.replies[name]
  if not r then r = {}; State.swap.replies[name] = r end
  return r
end

State.onSame = function(name)
  Who.remember(name, State.current, H.zoneOf("player") and tostring(H.zoneOf("player")) or nil, true)
  if not H.waitingAsk(GetTime()) then return end
  local r = H.replyFrom(name)
  if r.same then return end
  r.same, r.host = true, true
  H.log("sameReply", name, State.current)
  UI.refresh()
end

State.onHeard = function(name, layer, zone, host)
  Who.remember(name, layer, zone, host == true)
  if not H.waitingAsk(GetTime()) then return end
  local r = H.replyFrom(name)
  r.layer, r.zone, r.host = layer, zone, host or r.host
  H.log("heardReply", name, layer or "?", zone or "?", host and "hosting" or nil)
  if host and not layer then Who.anyway() end   -- a late reply from a host that has not read its layer
  Who.seenWarn(name)                            -- a reply that comes after its sender's invite
  UI.refresh()
end

State.onEcho = function(text)
  if not (State.swap and State.swap.ping == text and not State.swap.echoAt) then return end
  State.swap.echoAt = GetTime()
  H.log("echo", string.format("%.2f s", State.swap.echoAt - State.swap.pingAt))
  UI.refresh()
end

-- Our own pos note State.came back: the distance to where we stand now, through the same code a host
-- runs on an asker. About 0 yards proves the whole pipeline on one client (1.14).
Near.echo = function(text)
  local pKind, pRef, px, py = string.match(text, "^(pos%a?) (%d+) (%-?%d+) (%-?%d+)$")
  if not pKind or (pKind ~= "pos" and pKind ~= "posm") then return end
  local mine = Near.read(pKind == "posm" and "map" or "world")
  if not mine or mine.ref ~= pRef then H.log("spot", "self", "unreadable now"); return end
  H.log("spot", "self", math.floor(Near.between(mine, { x = tonumber(px), y = tonumber(py) }) + 0.5) .. " yards")
end

-- Our own line State.came back (1.14.2): the tag's map coordinates against where we stand now, through
-- the host's own arithmetic - about 0 yards proves the line's position on one client.
Near.echoLine = function(msg)
  local tag = H.routeTag(msg)
  if not (tag and tag.pos and tag.zone) then return end
  local mine = Near.read("map")
  if not mine or mine.ref ~= tostring(tag.zone) then H.log("spot", "self", "unreadable now", "line"); return end
  local w, h = Near.mapSize(tag.zone)
  if not w then return end
  H.log("spot", "self", math.floor(Near.between(mine, { x = tag.pos.x / 100 * w, y = tag.pos.y / 100 * h }) + 0.5) .. " yards", "line")
end

-- The game is slow with addon messages right now: the ask's ping took longer than LAG_AFTER to
-- come back, or has not come back by then.
function H.lagging(now)
  if not (State.swap and State.swap.pingAt) then return false end
  if State.swap.echoAt then return State.swap.echoAt - State.swap.pingAt > LAG_AFTER end
  return now - State.swap.pingAt > LAG_AFTER
end

-- The replies counted: all, State.hosting, on another layer in our zone, on our own layer. A layer id
-- belongs to one zone, so only replies from our zone are compared with our layer.
function H.heardCounts()
  local n, h, o, s, v = 0, 0, 0, 0, 0
  local here = H.zoneOf("player")
  here = here and tostring(here)
  for _, r in pairs(State.swap.replies or {}) do
    -- only a host in our zone moves us (8 Nov 2026 23:21); a layer id belongs to one zone
    local sameZone = here ~= nil and r.zone == here
    n = n + 1
    if r.host then h = h + 1 end
    if r.same or (sameZone and r.layer and State.current and Layer.same(r.layer, State.current)) then s = s + 1
    elseif r.host and sameZone and r.layer and State.current then
      -- 1.14.14: an ask for new State.layers only - a host on a layer we have seen is not one that can move us there
      if State.swap.seen and Layer.inList(r.layer, State.swap.seen) then v = v + 1 else o = o + 1 end
    end
  end
  return n, h, o, s, v
end

-- One line on what Xius Layer Swap users said, for the status line while the ask waits; "" until the
-- first reply.
function H.heardLine()
  local n, h, o, s, v = H.heardCounts()
  if n == 0 then return "" end
  local parts = { h > 0 and (h .. " hosting") or "none hosting" }
  if o > 0 then parts[#parts + 1] = o .. " can move you" end
  if State.swap.seen then
    if s + v > 0 then parts[#parts + 1] = (s + v) .. " not on a new layer" end
  elseif s > 0 then parts[#parts + 1] = s .. " on yours" end
  return n .. (n == 1 and " Xius Layer Swap user heard you: " or " Xius Layer Swap users heard you: ") .. table.concat(parts, ", ") .. "."
end

-- Stop asking: the wait ends here. A chat line cannot be taken back, so an invite already on
-- its way can still come - it is then the player's to decline, and it no longer counts as a State.swap.
function H.stopAsking(via)
  local now = GetTime()
  -- the search, or the burst still going (1.14.6): nothing more goes out
  local searched = Who.stop()
  if Send.pending then
    -- the line was never sent: no cooldown, and the box lets go of it
    H.log("ask", "stopped", State.current, Send.pending.want, via .. " in the box")
    Send.drop("stopped", "Stopped - the request was not sent.")
    return true
  end
  if not H.waitingAsk(now) then
    if not searched then return false end
    H.log("ask", "stopped", State.current, searched.want, via .. " in the search")
    H.setNotice("Stopped - the request was not sent.", 10)
    UI.refresh()
    return true
  end
  H.log("ask", "stopped", State.current, State.swap.want, via)
  State.stopped.at = State.swap.at
  State.swap = nil
  H.setNotice("Stopped asking. An invite already on its way can still come.", 10)
  UI.refresh()
  return true
end

-- One click: out of the host's group, and the same ask once more - the click is the
-- hardware event the chat line needs. The group is let go of here, so GROUP_LEFT does not
-- wipe the new ask.
function H.leaveAndAskAgain(via)
  local want = State.swap and State.swap.want
  if IsInGroup() then pcall(H.leaveParty) end
  H.log("left", State.current, "to ask again")
  State.leftInfo = { at = GetTime(), layer = State.current }
  State.swapGroup, State.swap = false, nil
  return H.requestSwap(want, via, true)
end

function H.leaveSwapGroup()
  if State.swapGroup and IsInGroup() then pcall(H.leaveParty) end
  Layer.keep()
  State.swap = nil
  UI.refresh()
end

function H.clock(seconds)
  seconds = math.max(0, math.floor(seconds))
  return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

-- The world UI.refresh (Blizzard's word for it): a countdown, then "any moment" - the move State.came
-- 14-15 s after the timer ran out (beta 19 Sep 2026), and Blizzard's toast says "Refreshing
-- your world at any time" then. Two minutes past it, without a move, the State.notice is dropped.
function H.refreshIn(now)
  if not State.evictAt then return nil end
  if State.evictAt > now then return H.clock(State.evictAt - now) end
  if now - State.evictAt < 120 then return "soon" end
end
-- 1.14.23 (SpeedLifer on CurseForge, 14 Nov 2026; Adam: in the next version): while the game counts down to a world
-- UI.refresh - the panel's "World UI.refresh in ...", the mini bar's "Refresh in ..." - a host invites nobody and answers no
-- ask as State.hosting (canInvite), as on its break: a guest let in now would go with the host when the world refreshes ("you
-- both transfer to a third layer" - unmeasured; each ask skipped is logged with it). Automatic, no box: Host stays on
-- and hosts again by itself after the UI.refresh, two minutes past the count-down without one, or when the game drops it.
-- Forever only - the Classic clients have no count-down. The time left, or "soon", while it pauses.
function Host.refreshing(now) return H.refreshIn(now or GetTime()) end

-- 1.14.13: a host in our zone that heard the ask but has not read its own layer ("?" in its reply) skips an ask
-- that names the layer we leave - it cannot rule out standing on it (10 Nov 2026: two of three Xius Layer Swap users in
-- Westfall, one of three hosts in Stormwind). When no invite State.came and no host known to stand on another layer
-- heard us - or one did and has not invited within ANYWAY_LATE - each such host is whispered once more, out of
-- sight, with the layer left out: its Xius Layer Swap then invites.
-- Never for a named layer, never before the burst is out and ANYWAY_WAIT has passed, never to a host that did not
-- move us in the last SAME_HOST_TTL. A host on our own layer is left after SAME_LAYER_LEAVE, as any host.
-- 1.14.14: an invite from a host on a layer the player has seen, while the ask was for new State.layers only (a host on
-- an older version reads only the layer we leave): said in the panel and in chat - declining stays the player's.
-- 1.14.25 (Adam, 15 Nov 2026, "Ja, byg advarslen"): also an invite from a host whose own reply named the player's layer
-- (an older Xius Layer Swap compares the whole id and invites all the same): accepting moves nobody - said in the panel only.
function Who.seenWarn(name)
  if not (State.swap and name and State.swap.inviter == name and not State.swap.joinedAt) then return end
  local r = State.swap.replies and State.swap.replies[name]
  if not (r and r.layer) then return end
  if State.current and Layer.same(r.layer, State.current) then
    State.swap.inviterSeen = true
    State.swap.warned = State.swap.warned or {}
    if State.swap.warned[name] then return end
    State.swap.warned[name] = true
    H.log("sameLayerInvite", name, r.layer, State.current)
    Who.avoidHost(name, State.current)
    H.setNotice(name .. " is on your layer - decline and wait.", 30)
    UI.refresh()
    return
  end
  if not (State.swap.seen and Layer.inList(r.layer, State.swap.seen)) then return end
  -- like a host known to stand on our own layer, it keeps the name only until another host invites
  State.swap.inviterSeen = true
  State.swap.warned = State.swap.warned or {}
  if State.swap.warned[name] then return end
  State.swap.warned[name] = true
  local label = H.layerLabel(Layer.canon(r.layer))
  H.log("seenLayerInvite", name, r.layer, label)
  H.say(name .. " is on " .. label .. ", which you have seen - decline to wait for a new layer.")
  H.setNotice(name .. " is on " .. label .. " - you have seen it. Decline to wait.", 30)
  UI.refresh()
end

function Who.anyway()
  if not (FOREVER and Send.restricted()) then return end
  local now = GetTime()
  if not (H.waitingAsk(now) and State.swap.where == "direct" and State.swap.who and State.swap.who.doneAt) then return end
  local since = now - State.swap.who.doneAt
  if since < Who.ANYWAY_WAIT or State.swap.inviter or State.swap.want then return end
  -- 1.14.31 (a user on CurseForge, 17 Nov 2026: Only new State.layers ticked, and still sent to the same layer; Adam: "byg nr 1
  -- punkt kun"): an ask for new State.layers only does not ask a host that has not read its layer once more - that host
  -- cannot tell whether it stands on a layer the asker has seen, and would invite blind
  if State.swap.seen then
    if not State.swap.anywayOff then State.swap.anywayOff = true; H.log("ask", "not asked anyway", State.current, nil, "only new State.layers") end
    return
  end
  -- a host known to stand on another layer gets ANYWAY_LATE to invite: it answers "hosting" even while it
  -- cannot invite (in a group of its own, its group full), and then nothing comes of it
  local _, _, other = H.heardCounts()
  if other > 0 and since < Who.ANYWAY_LATE then return end
  local here = H.zoneOf("player")
  if not here then return end
  local fx, fy
  local okF, a, b = pcall(Near.fraction, here)
  if okF and a then fx, fy = a, b end
  local line = "inv layer " .. H.routeText(here, nil, nil, fx, fy)
  local asked = false
  for name, r in pairs(State.swap.replies or {}) do
    local seen = State.sameHosts[name]
    local before = seen and State.current and Layer.same(seen.layer, State.current) and now - seen.at <= SAME_HOST_TTL
    if r.host and not r.layer and not r.same and not r.anyway and r.zone == tostring(here) and not before and not Who.avoided(name) then
      r.anyway = true
      local ok, res = pcall(C_ChatInfo.SendAddonMessage, NOTE_PREFIX, line, "WHISPER", Who.from[name] or name)
      Who.sentTo[Who.from[name] or name] = now
      H.log("ask", "asked anyway", State.current, name, "layer unknown, " .. ((not ok and "error") or (H.isSecret(res) and "secret") or tostring(res)))
      State.swap.anyway = { name = name, at = now }
      asked = true
    end
  end
  if asked then UI.refresh() end
end

-- The one status line under the buttons.
function H.statusLine()
  local now = GetTime()
  if Layer.flash and not (State.swap and State.swap.inviter and not State.swap.joinedAt) then return Layer.FLASH_LINE end
  if Layer.instance() and not State.swap and not State.swapGroup and not Send.pending and not (Who.pending and not Who.pending.out)
     and not (State.notice and now < (State.noticeUntil or 0)) then
    return "Swap layer works in the open world."
  end
  if Send.pending then
    -- a State.notice set for the line that waits (a refusal, a throttle) says why; else the line itself
    if State.notice and now < (State.noticeUntil or 0) then return State.notice end
    return Send.PENDING_TEXT
  end
  if Who.pending and not Who.pending.out then return "Searching for players..." end
  if State.swap then
    if State.swap.joinedAt then
      local host = State.swap.inviter or "a host"
      if H.hostOnOurLayer(now) then
        if State.swap.elsewhere then return host .. " in " .. State.swap.elsewhere .. " did not move you." end
        if State.swap.refreshed then return host .. " did not move you. Leave and ask again." end
        -- two lines in the panel: the chat line names the zone
        if H.onlyLayerHere() then return "Host on your layer - the only one seen here. Try a busier zone." end
        return host .. " is on your layer. Leave and ask again."
      end
      if not State.current then return "In " .. host .. "'s group. Mouse over an NPC to read the layer." end
      if not State.swap.transferAt and now - State.swap.joinedAt >= SAME_LAYER_AFTER and (State.swap.fresh or 0) < Who.FRESH then
        return "In " .. host .. "'s group - mouse over an NPC to check."
      end
      return "In " .. host .. "'s group, still on " .. H.layerLabel(State.current) .. ". (" .. H.clock(now - State.swap.joinedAt) .. ")"
    elseif State.swap.inviter and not State.swap.inviterSeen then
      return State.swap.inviter .. " invited you. Accept to swap."
    elseif State.swap.inviterSeen and State.notice and now < (State.noticeUntil or 0) then
      return State.notice
    elseif now - State.swap.at > SWAP_TTL then
      if State.swap.want then return "No host on " .. H.layerLabel(State.swap.want) .. " answered. Swap layer asks for any other." end
      local n, h, other, same, known = H.heardCounts()
      if State.swap.seen and known > 0 and other == 0 then
        return "No host on a new layer answered. Click a layer in the list to go back to one."
      end
      local more = State.swap.where == "direct" and Who.more(State.swap.who)
      local sent = State.swap.reach or 0
      if same > 0 then
        if more then return "No host on another layer yet; " .. same .. " here " .. (same == 1 and "is" or "are") .. " on yours. Click again to ask more." end
        return "No host on another layer answered; " .. same .. " here " .. (same == 1 and "is" or "are") .. " on yours. Try a busier zone."
      end
      if n > 0 and h == 0 then
        if more then return n .. (n == 1 and " Xius Layer Swap user" or " Xius Layer Swap users") .. " heard you, none hosts. Click again to ask more players." end
        return n .. (n == 1 and " Xius Layer Swap user" or " Xius Layer Swap users") .. " heard you, but none of them hosts. Try again in a moment."
      end
      if n > 0 and other == 0 then
        if more then return "No host on another layer heard you. Click again to ask more players here." end
        return "No host on another layer heard you. Try again in a moment."
      end
      if State.swap.where == "direct" and n == 0 and sent > 0 then
        if sent == 1 and not more then return "The player asked does not run Xius Layer Swap yet - try later." end
        if more then return "None of the " .. sent .. " asked runs Xius Layer Swap. Click again to ask more players here." end
        return "Everyone in this zone has been asked. Try later or a busier zone."
      end
      if more then return "No host on another layer answered. Click again to ask more players here." end
      return "No host answered. Try again in a moment."
    end
    -- the request waits: the bottom line says it (askLine); this one carries what Xius Layer Swap
    -- users said about it, if anything (Adam, 8 Oct 2026) - or that the game is slow (1.10)
    if Send.offerGeneral(now) then return "No invite from the hub channel yet - Ask in General puts the request in General too." end
    if H.lagging(now) then return "The game is delaying addon messages right now - an invite may come late." end
    if State.swap.anyway and now - State.swap.anyway.at < 15 then
      return State.swap.anyway.name .. " does not know its layer yet - asking it anyway."
    end
    return H.heardLine()
  end
  if State.notice and now < (State.noticeUntil or 0) then return State.notice end
  if State.held and State.swapGroup then
    -- on live the new layer stays after the group is left (9 Nov 2026, 10:55 and 11:48)
    if State.held.copy then
      -- 1.14.15: moved to another layer that carries the same number - the letter cannot tell them apart
      return "Moved to another " .. H.layerLabel(State.current or State.held.to) .. ". " ..
        (State.held.auto and ("Leaving " .. (State.held.host or "the host") .. "'s group in " .. Layer.leaveIn(now) .. " s.")
          or State.held.manual and "Auto leave is off - the group is yours to leave." or "You can leave - it stays.")
    end
    if State.held.auto then
      return "On " .. H.layerLabel(State.current or State.held.to) .. " - leaving " .. (State.held.host or "the host") .. "'s group in " .. Layer.leaveIn(now) .. " s."
    end
    return "On " .. H.layerLabel(State.current or State.held.to) .. " in " .. (State.held.host or "the host") ..
      (State.held.manual and "'s group. Auto leave is off - the group is yours to leave." or "'s group. You can leave - it stays.")
  end
  if State.hosting then
    local pause = Host.left(now)
    if pause then
      return "Host pauses: " .. Host.CAP .. " invites in " .. (Host.WINDOW / 60) .. " min. It invites again in " .. math.ceil(pause / 60) .. " min."
    end
    if Host.paused() then return "Host pauses in combat - it invites again after the fight." end
    if Host.listed() then return "Host pauses while you are in the group finder." end
    if Host.refreshing(now) then return "Host pauses for the world refresh - it invites again after it." end
  end
  if FOREVER and not State.current then return "Swap layer asks once your layer is read, so a host on it skips you." end
  if FOREVER and Send.restricted() then
    if Who.can() then return State.hosting and "Host ON moves your guests to your layer." or "Ready to swap layers." end
    if Who.refused then return Who.REFUSED_LINE end
    local where = Send.place(now)
    local left = Send.repeatLeft(now, where)
    if left then return "No host answered your last request - you can ask again in " .. math.ceil(left) .. " s." end
    if where == "hub" then return "Swap layer asks in the hub channel for an invite from a host in your zone." end
    if where == "general" and Send.hubSpent(now) then return "No invite from the hub channel - Swap layer asks in General now." end
    if where == "general" and Send.HUB_ASKS then return "Swap layer asks in General until the hub channel is open to you." end
    if where == "general" then return "Swap layer asks in General for an invite from a host in your zone." end
    if where == nil then return "Join General to ask for an invite." end
  end
  return "Swap layer asks a host in the layer channel for an invite."
end

-- The request that waits, in one line: how many it reached - the others in the layer channel,
-- when the game says - and for how long; hosts on our own layer who said so are added. The
-- UI.panel's bottom line carries it while the request waits (Adam, 8 Oct 2026).
function H.askLine(now)
  local others = State.swap.channel and channelCount and math.max(channelCount - 1, 0) or nil
  -- where it went is said too (Adam, 8 Oct 2026)
  local reach
  if State.swap.where == "general" then
    reach = "General"
  elseif State.swap.where == "hub" then
    reach = "the hub channel"
  elseif State.swap.where == "direct" then
    local n = State.swap.reach or 0
    -- 1.14.20: and the players the search found that were asked before, so a low count does not look like a fault
    local before = type(State.swap.who) == "table" and State.swap.who.before or 0
    reach = n .. (n == 1 and " player" or " players") .. (before > 0 and (", " .. before .. " asked before") or "")
  elseif others == 0 then
    reach = "nobody else in the layer channel"
  elseif others then
    reach = others .. (others == 1 and " player" or " players") .. " in the layer channel"
  else
    reach = "the layer channel"
  end
  -- by hidden whisper the count is the players the request went to, not the ones who heard it (Adam,
  -- 8 Nov 2026, read "48 players" as 48 who heard him): "Sent to" says so
  if State.swap.where == "direct" and State.swap.channel then
    return "|cff40ff40Sent to|r " .. reach .. (State.swap.want and (", for " .. H.layerLabel(State.swap.want)) or "") .. " (" .. H.clock(now - State.swap.at) .. ")"
  end
  local line = "|cff40ff40Asked for inv|r" .. (State.swap.want and (" on " .. H.layerLabel(State.swap.want)) or "")
    .. ": " .. reach .. " (" .. H.clock(now - State.swap.at) .. ")"
  return line
end

-- A request out and nobody has invited yet.
function H.askWaiting(now)
  return H.waitingAsk(now) and not (State.swap.inviter and not State.swap.inviterSeen)
end

-- After an ask from a slash command or the menu (the panel may be closed): the line for chat.
function H.sayStatus()
  local now = GetTime()
  if Send.pending then
    H.say((State.notice and now < (State.noticeUntil or 0)) and State.notice or "your request is in the chat box - press Enter to send it, Escape to drop it.")
    return
  end
  H.say(H.askWaiting(now) and H.askLine(now) or H.statusLine())
end

-- ---------------------------------------------------------------------------------------

-- events

State.onEnterWorld = nil

local f = CreateFrame("Frame")
-- Zone / regen / nameplate / shard scanning lives in Scanner.lua (ZoneBus, CombatGate, scan frame).
for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT",
                      "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER", "CHAT_MSG_GUILD", "CHAT_MSG_SYSTEM", "UI_ERROR_MESSAGE",
                      "GROUP_ROSTER_UPDATE", "GROUP_JOINED", "GROUP_LEFT", "PARTY_INVITE_REQUEST",
                      "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED", "CHAT_MSG_ADDON",
                      "CHANNEL_COUNT_UPDATE", "CHANNEL_ROSTER_UPDATE", "WHO_LIST_UPDATE",
                      "CHAT_MSG_CHANNEL_NOTICE", "CHAT_MSG_CHANNEL_NOTICE_USER", "CHANNEL_PASSWORD_REQUEST" }) do
  pcall(f.RegisterEvent, f, ev)
end
if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, NOTE_PREFIX) end
-- 1.14.2: the chat box tells, just before it sends, that the player pressed Enter on our line
if type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function" then
  pcall(EventRegistry.RegisterCallback, EventRegistry, "ChatFrame.OnEditBoxPreSendText", function(_, box) Send.preSend(box) end, ADDON)
end
-- 1.14.4: other players' requests and the hub channel stay out of the chat windows (Send.filterLine)
if FOREVER then
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if type(add) == "function" then
    pcall(add, "CHAT_MSG_CHANNEL", Send.filterLine)
    pcall(add, "CHAT_MSG_CHANNEL_NOTICE", Send.filterNotice)
    pcall(add, "CHAT_MSG_CHANNEL_NOTICE_USER", Send.filterNotice)
    pcall(add, "CHAT_MSG_SYSTEM", Who.filterGone)   -- 1.14.14: the game's line for a whisper of ours it could not deliver
  end
end

f:SetScript("OnEvent", function(_, ev, a1, a2, a3, a4, _, _, zoneChannelID, a8, channelBaseName)
  if ev == "CHAT_MSG_CHANNEL" then
    local where
    if not H.isSecret(channelBaseName) and type(channelBaseName) == "string"
       and string.lower(channelBaseName) == LAYER_CHANNEL then
      where = "layer"
    elseif Send.isHub(channelBaseName) then
      where = "hub"
    elseif not H.isSecret(zoneChannelID) and zoneChannelID == 1 then
      where = "general"
    end
    if where then H.onChat(where, a1, a2) end
  elseif ev == "CHAT_MSG_CHANNEL_NOTICE" or ev == "CHAT_MSG_CHANNEL_NOTICE_USER" then
    Send.notice(a1, a4, zoneChannelID, a8, channelBaseName)
  elseif ev == "CHANNEL_PASSWORD_REQUEST" then
    -- someone set a password on the hub: our join asked for it; the game's box for it is closed
    -- (now and a frame later, whichever handler runs first) and the realm's hub left alone
    if Send.isHub(a1) then
      Send.hubClosed = true
      if Send.HUB_ASKS then Send.refused() end
      H.log("hub", "password asked")
      pcall(StaticPopup_Hide, "CHAT_CHANNEL_PASSWORD", a1)
      C_Timer.After(0, function() pcall(StaticPopup_Hide, "CHAT_CHANNEL_PASSWORD", a1) end)
    end
  elseif ev == "CHAT_MSG_WHISPER" then
    H.onChat("whisper", a1, a2)
  elseif ev == "CHAT_MSG_GUILD" then
    H.onChat("guild", a1, a2)
  elseif ev == "CHAT_MSG_ADDON" then
    -- prefix, text, chat type, sender; a request by hidden whisper (1.14.6) goes to the host's side
    if not H.isSecret(a1) and a1 == NOTE_PREFIX then
      if not H.isSecret(a3) and a3 == "WHISPER" and Who.isAsk(a2) then Who.onAsk(a2, a4) else H.onNote(a2, a4) end
    end
  elseif ev == "WHO_LIST_UPDATE" then
    Who.results()
  elseif ev == "CHAT_MSG_SYSTEM" or ev == "UI_ERROR_MESSAGE" then
    local text = (ev == "UI_ERROR_MESSAGE") and a2 or a1
    if not H.isSecret(text) and type(text) == "string" then
      if ev == "CHAT_MSG_SYSTEM" and FOREVER then Who.gone(text) end
      if GetTime() <= State.watchUntil then H.log(ev == "UI_ERROR_MESSAGE" and "error" or "system", text) end
      -- our invite never counted - another host's got there first, or the asker sat in a group
      -- already - so the asker's next ask is ours to State.answer. Read at any time: on 10 Oct 2026
      -- the game's reply to an invite State.came later than the few seconds logged above.
      local why = H.refusal(text)
      if why then
        for name in pairs(State.invitePending) do
          if string.find(text, name, 1, true) then
            State.invitePending[name], State.lastInvite[name] = nil, nil
            H.log("freed", name, why)
          end
        end
      end
    end
  elseif ev == "CHANNEL_COUNT_UPDATE" or ev == "CHANNEL_ROSTER_UPDATE" then
    H.onChannelCount(ev, a1, a2)
  elseif ev == "GROUP_ROSTER_UPDATE" then
    if State.swap and State.swap.inviter and not State.swap.joinedAt and not State.swap.rosterJoinQueued
       and IsInGroup() and not IsInRaid() and not UnitIsGroupLeader("player")
       and GetTime() - State.swap.at <= SWAP_TTL then
      local s = State.swap
      s.rosterJoinQueued = true
      C_Timer.After(0.5, function()
        if State.swap == s and not s.joinedAt and IsInGroup() and not IsInRaid() and not UnitIsGroupLeader("player") then
          s.joinedAt, State.swapGroup = GetTime(), true
          s.rawFrom = (State.current ~= nil and State.current == s.from) and Layer.raw or nil
          s.zoneFrom = Layer.zone()
          Who.scan("rosterJoin")
          Layer.scheduleAutoLeaveFallback(s)
          UI.refresh()
        end
      end)
    end
    H.onRoster()
  elseif ev == "PARTY_INVITE_REQUEST" then
    local now = GetTime()
    local name = not H.isSecret(a1) and type(a1) == "string" and a1 or nil
    local seen = name and State.sameHosts[name]
    if seen and not (State.current and Layer.same(seen.layer, State.current) and now - seen.at <= SAME_HOST_TTL) then seen = nil end
    local mins = seen and math.floor((now - seen.at) / 60)
    local ago = mins and (mins < 1 and "a moment ago" or (mins .. " min ago"))
    if seen then H.warnInvite(name, seen, ago) end
    if name and H.waitingAsk(now) then
      -- several hosts may State.answer one ask (1.14.2: no State.claims where the State.notes do not travel): the
      -- first keeps the name, the others are only logged, and the group's leader corrects it
      -- a host known to stand on our layer (seen) keeps the name only until another host invites,
      -- and counts as no State.answer below: the hub's wait and Ask in General go on (1.14.5)
      if State.swap.inviter and not (State.swap.inviterSeen and not seen) then
        H.log("invited", name, "also", string.format("%.1f s after asking", now - State.swap.at))
      else
        State.swap.inviter, State.swap.inviterSeen = name, seen and true or nil
        H.log("invited", name, string.format("%.1f s after asking", now - State.swap.at), seen and "known same-layer host" or nil)
      end
      if not seen then
        -- answered: a new ask may go at once from the place that answered (Send.repeatLeft)
        local l = State.swap.where and Send.lastAt[State.swap.where]
        if l then l.invited = true end
        if Send.pending and Send.pending.via == "fallback" then Send.drop("invited") end
        -- answered: the rest of the burst would only ask more hosts for an invite already here
        if Who.pending and Who.pending.out and State.swap.who == Who.pending then
          local w = Who.stop()
          H.log("who", "burst stopped", "invited", #w.queue .. " left")
        end
      end
      Who.seenWarn(name)
      UI.refresh()
    end
  elseif ev == "GROUP_JOINED" then
    State.joinedGroupAt = GetTime()
    if not FOREVER then H.forgetSightings() end   -- no transfer event on Classic to do it
    -- only a group someone invited us into is a host's group: a group we formed by
    -- inviting others is our own, and they State.came to our layer (beta, 24 Sep 2026)
    if State.swap and State.swap.inviter and not State.swap.joinedAt and GetTime() - State.swap.at <= SWAP_TTL then
      State.swap.joinedAt, State.swapGroup = GetTime(), true
      State.watchUntil = GetTime() + 20               -- "Party converted to Raid", who else joins ...
      H.log("joinedHost", State.swap.inviter, State.current)
      Layer.pending = nil   -- 1.14.15: the next host's group ends the wait of the one before (Layer.copiedAfter)
      -- 1.14.15: the whole id read before the join (Layer.copied) - only where we still stand on the layer
      -- asked from; an ask made in one zone and joined in the next has nothing to compare
      State.swap.rawFrom = (State.current ~= nil and State.current == State.swap.from) and Layer.raw or nil
      State.swap.zoneFrom = Layer.zone()
      -- the creatures around us, read now and a little later: they tell whether the join moved us
      Who.scan("join")
      C_Timer.After(1, function()
        if State.swapGroup then Who.scan("join") end
      end)
      C_Timer.After(2.5, function()
        if State.swapGroup then
          Who.scan("join")
          if State.current == nil and Layer.selfRead() then
            Layer.flashOn(GetTime())
          end
        end
      end)
      -- the panel may be closed: say it in chat once, if the game did not move us
      local joined = State.swap
      Layer.scheduleAutoLeaveFallback(joined)
      Send.moved(nil)
      C_Timer.After(SAME_LAYER_AFTER + 0.2, function()
        -- the group's leader is the host we joined, whatever invite was the first to arrive
        for i = 1, PARTY_MAX - 1 do
          local unit = "party" .. i
          if UnitExists(unit) and UnitIsGroupLeader(unit) then
            local leader = H.fullName(unit)
            if leader and leader ~= joined.inviter then
              H.log("inviter", joined.inviter, "corrected to " .. leader)
              -- the State.swap may have worked already (setCurrent): the host named for the stay follows too
              if State.held and State.held.host == joined.inviter then State.held.host = leader end
              joined.inviter = leader
            end
            break
          end
        end
        H.log("hostZone", joined.inviter, H.hostZone(joined.inviter) or "unknown", H.zoneOf("player") or "unknown",
          joined.transferAt and "moved" or "not moved")
        -- out of the group by itself once the creatures read since the join still show our layer
        -- (Who.FRESH), never before SAME_LAYER_LEAVE, in case the move is only late (1.10); tried
        -- every 2 s for JUDGE_FOR. A host in another zone gets the same time (1.14.8): the game
        -- moves a guest from any zone, and the 1.10-1.14.7 rule that left such a host at once had
        -- only the transfer event to go on.
        local function judge()
          if State.swap ~= joined then return end
          Who.scan()
          local now = GetTime()
          if now - joined.joinedAt >= SAME_LAYER_LEAVE and H.hostOnOurLayer(now) then H.autoLeave(joined)
          elseif now - joined.joinedAt < Who.JUDGE_FOR then C_Timer.After(2, judge) end
        end
        judge()
      end)
      UI.refresh()
    elseif FOREVER then
      -- any other group (the group finder, a friend): who leads it, where, and did the game move
      -- us? (Adam, 8 Oct 2026: a group-finder group moved him to another layer.) Logged only.
      Send.moved("You are in a group - the request was not sent.")
      local at = State.joinedGroupAt
      C_Timer.After(SAME_LAYER_AFTER + 0.2, function()
        for i = 1, PARTY_MAX - 1 do
          local unit = "party" .. i
          if UnitExists(unit) and UnitIsGroupLeader(unit) then
            H.log("groupZone", H.fullName(unit), H.zoneOf(unit) or "unknown", H.zoneOf("player") or "unknown",
              State.lastShardAt > at and "moved" or "not moved")
            break
          end
        end
      end)
    end
  elseif ev == "GROUP_LEFT" then
    H.onRoster()                                  -- a host's last guest leaving ends the group
    Layer.leaveAfterCombat = nil
    if State.swapGroup then
      State.swapGroup = false
      State.leftInfo = { at = GetTime(), layer = State.current }
      H.log("left", State.current)
      Layer.keep()   -- 1.14.15: the world refreshed in this group and it ended before a verdict (Layer.copiedAfter)
      if State.swap then State.swap = nil end
      if State.held then
        State.held = nil
        -- (the line that asked a Host-off player to host after a State.swap is gone since 1.14.22)
        H.setNotice("You left the group - you stay on your new layer.", 30)
      end
      UI.refresh()
    end
  elseif ev == "PLAYER_LOGOUT" then
    Layer.plates()   -- nameplates shown right now go back before the game saves the settings
  elseif ev == "ADDON_ACTION_FORBIDDEN" or ev == "ADDON_ACTION_BLOCKED" then
    if a1 == ADDON then
      H.log("blocked", ev, a2)
      if State.sendingAsk then
        State.askHeldBack = true    -- a State.swap ask: requestSwap says it in plain words
      else
        H.say("the game blocked " .. tostring(a2) .. " - that action needs a click on this client.")
      end
    end
  elseif ev == "PLAYER_LOGIN" then
    -- One session per log. The log is read from disk after a /reload, so the session that
    -- was just written is kept one more round instead of being wiped by this login.
    XiusLayerDB.previous = { session = XiusLayerDB.session, log = XiusLayerDB.log }
    XiusLayerDB.log = {}
    XiusLayerDB.session = { started = date("%Y-%m-%d %H:%M:%S"), version = "1.14.31", me = H.fullName("player"), toc = TOC, restricted = Send.restricted(),
                            search = Who.can() }
    -- The State.layers seen survive a /reload and a relog; an hour without a sighting drops one.
    local saved = type(XiusLayerDB.layers) == "table" and XiusLayerDB.layers or {}
    local layerTTL = H.layerTTL()
    local nowUnix = time()
    State.layers, State.layerCount = {}, 0
    for id, l in pairs(saved) do
      local lastAt = type(l) == "table" and tonumber(l.last) or nil
      local layerN = type(l) == "table" and tonumber(l.n) or nil
      if lastAt and layerN and nowUnix - lastAt <= layerTTL then
        State.layers[id] = l
        if layerN > State.layerCount then State.layerCount = layerN end
      end
    end
    if FOREVER then
      -- one entry per layer and zone: variants saved by 1.14.10 or older are merged, the latest kept
      local keep = {}
      for id, l in pairs(State.layers) do
        local k = tostring(l.zone) .. "|" .. tostring(Layer.key(id))
        local lastAt = tonumber(l.last)
        local kept = keep[k] and State.layers[keep[k]]
        local keptLast = kept and tonumber(kept.last)
        if not keep[k] or (lastAt and keptLast and lastAt > keptLast) or (lastAt and not keptLast) then
          keep[k] = id
        end
      end
      for id, l in pairs(State.layers) do
        if keep[tostring(l.zone) .. "|" .. tostring(Layer.key(id))] ~= id then State.layers[id] = nil end
      end
    end
    XiusLayerDB.layers = State.layers
    Who.prune()
    Who.pruneAsked()
    XiusLayerDB.census, XiusLayerDB.guildLast = nil, nil
    XiusLayerDB.hostAtLogin, XiusLayerDB.hostSaid = nil, nil
    XiusLayerDB.townPlates, XiusLayerDB.townPlatesBack = nil, nil
    XiusLayerDB.hostForced, XiusLayerDB.hostForcedSwap, XiusLayerDB.hostLockUntil, XiusLayerDB.hostLockWho = nil, nil, nil, nil
    XiusLayerDB.minimap = nil
    Layer.loginAt = GetTime()
    Layer.wanted = { why = "the login", at = Layer.loginAt }
    if not Layer.poller and C_Timer.NewTicker then Layer.poller = C_Timer.NewTicker(Layer.POLL_EVERY, Layer.poll) end
    C_Timer.After(20, Send.leaveHub)
    State.hosting = XiusLayerDB.hosting == true
    H.log("hosting", State.hosting and "on" or "off", "at login")
    UI.mini = UI.mini or H.buildMini()
    if not (type(XiusLayerDB.mini) == "table" and XiusLayerDB.mini.hidden) then UI.mini:Show() end
    if H.setupOptions then H.setupOptions() end
    UI.refresh()
  end
end)

-- The first PLAYER_ENTERING_WORLD of a session says whether it is a login or a /reload; the
-- login line is said here. A real login turns Host on (1.14.7); a /reload keeps what was set.
State.entered = false
State.onEnterWorld = function(isLogin, isReload)
  if State.entered then return end
  State.entered = true
  if State.hosting then
    H.say("type /xlayer to open the panel. Hosting is ON - the Host button or /xlayer host turns it off.")
  else
    H.say("type /xlayer to open the panel. Hosting is OFF - the Host button or /xlayer host turns it on.")
  end
  if State.hosting then
    -- a channel can only be joined from a click; the game rejoins it by itself once joined. On a
    -- realm that refuses addon chat that is the hub channel, never the layer channel.
    C_Timer.After(10, function()
      if not State.hosting then return end
      if Send.restricted() then
        if Send.HUB_ASKS and GetChannelName(Send.HUB) == 0 and not Send.left() and not Send.realmRefused() then
          H.say("hosting hears General, guild chat and whispers - open the panel (/xlayer) once to hear the hub channel too, where requests go now.")
        end
      elseif GetChannelName(LAYER_CHANNEL) == 0 then
        H.say("hosting hears General, guild chat and whispers - open the panel (/xlayer) once to hear the layer channel too.")
      end
    end)
  end
  UI.refresh()
end

-- ---------------------------------------------------------------------------------------
