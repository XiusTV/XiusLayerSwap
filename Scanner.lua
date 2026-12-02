local addonName, ns = ...

-- Xius Core is required: Core.lua already registered the explanatory slash command and stopped.
if ns.missingCore or not _G.XiusCore then return end

--[[
    Xius Layer Swap — Scanner (layer / zone detection)
    Forever 16001 / Retail. Uses XiusCore ZoneBus + CombatGate.
]]

local H = ns.H
local Layer = ns.Layer
local Near = ns.Near
local Send = ns.Send
local Who = ns.Who
local Host = ns.Host
local State = ns.State
local UI = ns.UI
local C = ns.C
local Svc = ns.Svc
local ADDON = ns.ADDON or addonName
local type, pairs, ipairs, pcall = type, pairs, ipairs, pcall
local tostring, tonumber = tostring, tonumber
local GetTime, CreateFrame, C_Timer = GetTime, CreateFrame, C_Timer
local string, math = string, math
local FOREVER = C.FOREVER
local TOC = C.TOC
local LAYER_CHANNEL = C.LAYER_CHANNEL
local PARTY_MAX = C.PARTY_MAX
local SAME_LAYER_AFTER = tonumber(C.SAME_LAYER_AFTER) or 5
local SAME_LAYER_LEAVE = tonumber(C.SAME_LAYER_LEAVE) or 15
local SAME_HOST_TTL = tonumber(C.SAME_HOST_TTL) or 600
local SWAP_TTL = tonumber(C.SWAP_TTL) or 120

ns.EnsureServices()

-- World / zone refresh shared by ZoneBus (replaces PEW + ZONE_CHANGED_NEW_AREA listeners).
function ns.OnZoneWorld(kind, isLogin, isReload)
  -- kind: "zone" | "world" | "login"
  Layer.pending = nil
  Layer.pollFrom, Layer.pollOver = GetTime(), nil
  Layer.flashLast, Layer.skipWhy = nil, nil
  if Layer.told and State.notice == Layer.told then State.notice = nil end
  Layer.told = nil
  H.forgetSightings()
  if kind == "zone" then
    local seen, plates = {}, Layer.NAMEPLATE_UNITS
    for i = 1, 40 do
      local g = H.unitGUIDSafe(plates[i])
      if g then seen[g] = true end
    end
    local gT = H.unitGUIDSafe("target")
    if gT then seen[gT] = true end
    local gM = H.unitGUIDSafe("mouseover")
    if gM then seen[gM] = true end
    Layer.borderSeen = seen
    if GetTime() - (Layer.loginAt or -1000) >= 10 then
      Who.borderAt = GetTime()
      Layer.wanted = { why = "the zone", at = Who.borderAt }
    end
    Host.watch = nil
    if State.swap and State.swap.joinedAt then State.swap.rawFrom = nil end
    if State.current and Who.here and Who.here.layer == State.current then
      Who.crossing = { from = Who.here.zone, layer = State.current, at = GetTime(), reads = 0 }
    end
    Send.moved("You moved - click Swap layer again.")
    if State.current then H.log("layer", "unknown", nil, State.current) end
    if State.swap and State.swap.joinedAt and State.swap.from == nil then State.swap.from = "unknown" end
    State.current, Layer.raw = nil, nil
  else
    -- world / login: rescan units after load
    C_Timer.After(2, Who.rescan)
    C_Timer.After(5, Who.rescan)
    C_Timer.After((Layer.STALE_FOR or 10) + 2, Who.rescan)
    if kind ~= "login" then
      Send.moved("You moved - click Swap layer again.")
      if State.current then H.log("layer", "unknown", nil, State.current) end
      if State.swap and State.swap.joinedAt and State.swap.from == nil then State.swap.from = "unknown" end
      State.current, Layer.raw = nil, nil
    elseif State.current == nil then
      -- keep current on soft PEW when already known; still allow login bootstrap
    else
      -- login/reload with known layer: leave State.current
    end
    if kind == "login" and State.onEnterWorld then
      State.onEnterWorld(isLogin and true or false, isReload and true or false)
    end
  end
  if UI.refresh then UI.refresh() end
end

-- One-shot login/reload bootstrap (PEW args). ZoneBus does not pass isLogin/isReload.
local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
local hasZoneBus = Svc.zone and XiusCore and XiusCore.RegisterCallback
if not hasZoneBus then
  boot:RegisterEvent("ZONE_CHANGED_NEW_AREA")
end
boot:SetScript("OnEvent", function(self, ev, isLogin, isReload)
  if ev == "PLAYER_ENTERING_WORLD" then
    if State.bootedWorld then return end
    State.bootedWorld = true
    self:UnregisterEvent("PLAYER_ENTERING_WORLD")
    ns.OnZoneWorld("login", isLogin, isReload)
  elseif ev == "ZONE_CHANGED_NEW_AREA" and State.bootedWorld then
    ns.OnZoneWorld("zone")
  end
end)

-- ZoneBus: coalesced ZONE_CHANGED_NEW_AREA / later PEW (after first login bootstrap).
if hasZoneBus then
  XiusCore:RegisterCallback("XIUS_ZONE_UPDATED", ns, function(_, snap)
    if not State.bootedWorld then
      return
    end
    ns.OnZoneWorld("zone")
  end)
end

-- Creature / shard scanners (layer detection input)
local scan = CreateFrame("Frame")
for _, ev in ipairs({
  "NAME_PLATE_UNIT_ADDED", "PLAYER_TARGET_CHANGED", "UNIT_TARGET", "UPDATE_MOUSEOVER_UNIT",
  "SHARD_TRANSFER_IMMINENT", "SHARD_TRANSFER", "SHARD_TRANSFER_CANCELLED",
}) do
  pcall(scan.RegisterEvent, scan, ev)
end

scan:SetScript("OnEvent", function(_, ev, a1, a2)
  if ev == "NAME_PLATE_UNIT_ADDED" then
    if not H.isSecret(a1) and type(a1) == "string" and GetTime() - (Who.borderAt or -1000) >= (Who.BORDER_QUIET or 15) then
      H.observe(a1)
    end
  elseif ev == "PLAYER_TARGET_CHANGED" then
    H.observe("target")
  elseif ev == "UNIT_TARGET" then
    if not H.isSecret(a1) and type(a1) == "string" then
      if a1 == "player" then H.observe("target")
      elseif string.sub(a1, 1, 5) == "party" then H.observe(a1 .. "target") end
    end
  elseif ev == "UPDATE_MOUSEOVER_UNIT" then
    H.observe("mouseover")
  elseif ev == "SHARD_TRANSFER_IMMINENT" then
    local okEv, left = false, nil
    if type(GetEvictionTimeRemaining) == "function" then
      okEv, left = pcall(GetEvictionTimeRemaining)
    end
    left = (okEv and not H.isSecret(left) and type(left) == "number") and left or nil
    State.evictAt = left and (GetTime() + left) or nil
    H.log("shard", ev, left, H.plainTrue(IsInGroup) and "in a group" or "alone")
    if UI.refresh then UI.refresh() end
  elseif ev == "SHARD_TRANSFER_CANCELLED" then
    local ok, left = false, nil
    if type(GetEvictionTimeRemaining) == "function" then ok, left = pcall(GetEvictionTimeRemaining) end
    if not ok or H.isSecret(left) or type(left) ~= "number" or left <= 0 then left = nil end
    State.evictAt = left and (GetTime() + left) or nil
    H.log("shard", ev, left and math.floor(left + 0.5) or nil, IsInGroup() and "in a group" or "alone")
    if UI.refresh then UI.refresh() end
  elseif ev == "SHARD_TRANSFER" then
    local announced = State.evictAt ~= nil
    State.evictAt, State.lastShardAt = nil, GetTime()
    if State.lastShardAt - (Layer.loginAt or -1000) < 10 then Layer.wanted = { why = "the login", at = State.lastShardAt } end
    H.log("shard", ev)
    H.forgetSightings()
    Host.watchMove(announced)
    Layer.markShard()
    Layer.markStale()
    if State.swap and State.swap.joinedAt and not State.swap.transferAt then
      State.swap.transferAt = GetTime()
      H.log("transfer", string.format("%.1f s after joining", State.swap.transferAt - State.swap.joinedAt))
      if State.swap.sameLogged and State.swap.inviter then State.sameHosts[State.swap.inviter] = nil end
      Layer.leaveAfterTransfer()
    end
    Layer.pending = nil
    Layer.pollFrom, Layer.pollOver = GetTime(), nil
    Layer.flashLast, Layer.skipWhy = nil, nil
    C_Timer.After(2, Who.rescan)
    C_Timer.After(5, Who.rescan)
    C_Timer.After((Layer.STALE_FOR or 10) + 2, Who.rescan)
    Send.moved("You moved - click Swap layer again.")
    if State.current then H.log("layer", "unknown", nil, State.current) end
    if State.swap and State.swap.joinedAt and State.swap.from == nil then State.swap.from = "unknown" end
    State.current, Layer.raw = nil, nil
    if UI.refresh then UI.refresh() end
  end
end)

-- CombatGate already queues Layer.safeAutoLeave; keep a fallback REGEN path if CombatGate missing.
if not (Svc.combat and Svc.combat.Defer) then
  local regen = CreateFrame("Frame")
  regen:RegisterEvent("PLAYER_REGEN_ENABLED")
  regen:SetScript("OnEvent", function()
    if Layer.leaveAfterCombat then
      local reason = Layer.leaveAfterCombat
      Layer.leaveAfterCombat = nil
      if State.swapGroup and Layer.autoLeave() then
        Layer.safeAutoLeave(reason)
      end
    end
  end)
end