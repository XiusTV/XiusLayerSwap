local addonName, ns = ...

-- Xius Core is required: Core.lua already registered the explanatory slash command and stopped.
if ns.missingCore or not _G.XiusCore then return end

--[[
    Xius Layer Swap — UI (panel & status bar)
    Forever 16001 / Retail API.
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
local tostring, tonumber, print = tostring, tonumber, print
local GetTime, CreateFrame, C_Timer = GetTime, CreateFrame, C_Timer
local string, math, table = string, math, table
local FOREVER = C.FOREVER
local TOC = C.TOC
local LAYER_CHANNEL = C.LAYER_CHANNEL
local PARTY_MAX = C.PARTY_MAX
local PANEL_W = tonumber(C.PANEL_W) or 280
local PAD = tonumber(C.PAD) or 12
local ROWS = tonumber(C.ROWS) or 5
local STOP_AFTER = tonumber(C.STOP_AFTER) or 1
local SWAP_COOLDOWN = tonumber(C.SWAP_COOLDOWN) or 1
local NOTE_PREFIX = C.NOTE_PREFIX
local strtrim = strtrim
local SWAP_TTL = tonumber(C.SWAP_TTL) or 120

-- UI.panel (PANEL_W / PAD / ROWS already set on ns.C in Core.lua)

UI.panel = nil
-- A button's label stays inside the button: one wider than the button drops to the small font
-- (Adam's screenshot, 26 Sep 2026: "Leave and ask again" ran past both edges).
function H.setButtonText(button, text)
  button:SetNormalFontObject("GameFontNormal")
  button:SetHighlightFontObject("GameFontHighlight")
  button:SetDisabledFontObject("GameFontDisable")
  button:SetText(text)
  local fs = button:GetFontString()
  if type(fs) ~= "table" or type(fs.GetStringWidth) ~= "function" then return end
  if (fs:GetStringWidth() or 0) > button:GetWidth() - 14 then
    button:SetNormalFontObject("GameFontNormalSmall")
    button:SetHighlightFontObject("GameFontHighlightSmall")
    button:SetDisabledFontObject("GameFontDisableSmall")
  end
end

function H.agoText(seconds)
  if seconds < 60 then return "just now" end
  local mins = math.floor(seconds / 60)
  if mins < 60 then return mins .. "m ago" end
  return math.floor(mins / 60) .. "h ago"
end

function H.doSwapAction()
  Send.joins()
  local now = GetTime()
  if State.swapGroup and H.hostOnOurLayer(now) then H.leaveAndAskAgain("again")
  elseif State.swapGroup then H.leaveSwapGroup()
  elseif Send.pending then H.stopAsking("button")
  elseif Who.pending and not Who.pending.out then
    if now - Who.pending.at >= STOP_AFTER then H.stopAsking("button") end
  elseif Send.offerGeneral(now) then
    local want = State.swap.want
    Send.hubCheck(State.swap)
    H.requestSwap(want, "fallback")
  elseif H.waitingAsk(now) and State.swap.channel then
    if now - State.swap.at >= STOP_AFTER then H.stopAsking("button") end
  else H.requestSwap(nil, "button") end
end

function H.getSwapButtonState(now, inst)
  if State.swapGroup and H.hostOnOurLayer(now) then
    return "Leave & Ask Again", "Again", true
  elseif State.swapGroup then
    return "Leave Group", "Leave", true
  elseif Send.pending then
    return "Drop Request", "Drop", true
  elseif Send.offerGeneral(now) then
    return "Ask in General", "Gen", true
  elseif Who.pending and not Who.pending.out then
    return "Stop Asking", "Stop", now - Who.pending.at >= STOP_AFTER
  elseif H.waitingAsk(now) and State.swap.channel then
    return "Stop Asking", "Stop", now - State.swap.at >= STOP_AFTER
  elseif inst then
    return "Swap Layer", "Swap", false
  elseif FOREVER and not State.current then
    return "Reading Layer...", "Swap", false
  else
    local ready = not ((State.swap and now - State.swap.at < SWAP_COOLDOWN) or now - State.stopped.at < SWAP_COOLDOWN
        or now - (Who.lastAt or -1000) < SWAP_COOLDOWN)
      and not (Send.restricted() and not Who.can() and Send.repeatLeft(now, (Send.place(now))))
    return "Swap Layer", "Swap", ready
  end
end

function H.createXiusCheckbox(parent, name)
  local box
  local templates = { "SettingsCheckboxTemplate", "UICheckButtonTemplate" }
  for i = 1, #templates do
    local created
    local ok = pcall(function()
      created = CreateFrame("CheckButton", name, parent, templates[i])
    end)
    if ok and created then
      box = created
      break
    end
  end
  if not box then
    box = CreateFrame("CheckButton", name, parent)
  end
  box:SetSize(22, 22)
  if box.Text then box.Text:Hide() end
  return box
end

function Layer.openSettings()
  if H.inCombatSafe() then H.say("the options open after combat."); return end
  local core = _G.XiusCore
  if _G.XiusCoreSettingsLib and _G.XiusCoreSettingsLib.Open then
    _G.XiusCoreSettingsLib:Open("LayerSwap")
  elseif core and core.OpenPage then
    core:OpenPage("LayerSwap")
  end
end

function Layer.createSettingsButton(parent, tooltipAnchor, size, iconSize)
  local btn = CreateFrame("Button", nil, parent)
  btn:SetSize(size or 20, size or 20)
  local hl = btn:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(btn)
  hl:SetColorTexture(0.95, 0.78, 0.28, 0.14)
  local icon = btn:CreateTexture(nil, "ARTWORK")
  icon:SetSize(iconSize or 14, iconSize or 14)
  icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
  icon:SetTexture("Interface\\Buttons\\UI-OptionsButton")
  icon:SetVertexColor(0.75, 0.72, 0.65, 1)
  btn.icon = icon
  btn:SetScript("OnEnter", function(self)
    icon:SetVertexColor(1, 0.82, 0, 1)
    if GameTooltip then
      GameTooltip:SetOwner(self, tooltipAnchor or "ANCHOR_RIGHT")
      GameTooltip:SetText("Layer Swap Settings")
      GameTooltip:AddLine("Open Xius Core settings for Layer Swap.", 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  btn:SetScript("OnLeave", function()
    icon:SetVertexColor(0.75, 0.72, 0.65, 1)
    if GameTooltip then GameTooltip:Hide() end
  end)
  btn:SetScript("OnClick", Layer.openSettings)
  return btn
end

function H.buildPanel()
  local p = CreateFrame("Frame", "XiusLayerPanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  p:SetWidth(PANEL_W)
  p:SetPoint("CENTER", UIParent, "CENTER", 320, 120)
  p:SetFrameStrata("MEDIUM")
  p:SetClampedToScreen(true)
  p:SetMovable(true)
  p:EnableMouse(true)
  p:RegisterForDrag("LeftButton")
  p:SetScript("OnDragStart", p.StartMoving)
  p:SetScript("OnDragStop", p.StopMovingOrSizing)

  if p.SetBackdrop then
    p:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Buttons\\WHITE8X8",
      edgeSize = 1,
      insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
  else
    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(p)
    p.bg = bg
  end

  -- XiusCore Header: gold title + Xius close button + 1px gold bottom divider
  p.title = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  p.title:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -9)
  p.title:SetTextColor(1, 0.82, 0)
  p.title:SetText("Xius Layer Swap")

  local close = CreateFrame("Button", nil, p)
  close:SetSize(20, 20)
  close:SetPoint("TOPRIGHT", p, "TOPRIGHT", -7, -6)
  local closeHL = close:CreateTexture(nil, "HIGHLIGHT")
  closeHL:SetAllPoints(close)
  closeHL:SetColorTexture(0.95, 0.78, 0.28, 0.14)
  local closeText = close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  closeText:SetPoint("CENTER", close, "CENTER", 0, 0)
  closeText:SetText("X")
  closeText:SetTextColor(0.75, 0.72, 0.65)
  close:SetScript("OnEnter", function() closeText:SetTextColor(1, 0.82, 0) end)
  close:SetScript("OnLeave", function() closeText:SetTextColor(0.75, 0.72, 0.65) end)
  close:SetScript("OnClick", function() p:Hide() end)
  p.closeButton = close

  local settingsBtn = Layer.createSettingsButton(p, "ANCHOR_RIGHT", 20, 14)
  settingsBtn:SetPoint("RIGHT", close, "LEFT", -4, 0)
  p.settingsButton = settingsBtn

  local headerLine = p:CreateTexture(nil, "ARTWORK")
  headerLine:SetHeight(1)
  headerLine:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -29)
  headerLine:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -29)
  headerLine:SetColorTexture(0.40, 0.32, 0.14, 0.70)
  p.headerLine = headerLine

  -- Top Status Strip: subtle dark XiusCore card with active layer on left & Mini Bar checkbox on right
  local strip = CreateFrame("Frame", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
  strip:SetPoint("TOPLEFT", p, "TOPLEFT", PAD, -37)
  strip:SetPoint("TOPRIGHT", p, "TOPRIGHT", -PAD, -37)
  if strip.SetBackdrop then
    strip:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Buttons\\WHITE8X8",
      edgeSize = 1,
      insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    strip:SetBackdropColor(0.03, 0.03, 0.045, 0.75)
    strip:SetBackdropBorderColor(0.40, 0.32, 0.14, 0.50)
  end
  p.statusStrip = strip

  p.miniCheck = H.createXiusCheckbox(strip, "XiusLayerPanelMiniCheck")
  p.miniCheck:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -6, -10)
  p.miniCheck:SetScript("OnClick", function() UI.toggleMini(); UI.refresh() end)
  p.miniCheck:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Mini Bar")
    GameTooltip:AddLine("Show or hide the compact floating layer bar.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  p.miniCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)

  p.miniCheckLabel = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.miniCheckLabel:SetPoint("RIGHT", p.miniCheck, "LEFT", -4, 0)
  p.miniCheckLabel:SetTextColor(0.86, 0.86, 0.88)
  p.miniCheckLabel:SetText("Mini Bar")

  p.layer = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  p.layer:SetPoint("TOPLEFT", strip, "TOPLEFT", 9, -7)
  p.layer:SetPoint("RIGHT", p.miniCheckLabel, "LEFT", -6, 0)
  p.layer:SetJustifyH("LEFT")
  p.layer:SetWordWrap(false)

  p.detail = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.detail:SetPoint("TOPLEFT", strip, "TOPLEFT", 9, -25)
  p.detail:SetPoint("RIGHT", p.miniCheckLabel, "LEFT", -6, 0)
  p.detail:SetJustifyH("LEFT")
  p.detail:SetWordWrap(false)
  p.detail:SetTextColor(0.68, 0.70, 0.76)

  p.evict = strip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  p.evict:SetPoint("TOPLEFT", strip, "TOPLEFT", 9, -40)
  p.evict:SetPoint("TOPRIGHT", strip, "TOPRIGHT", -9, -40)
  p.evict:SetJustifyH("LEFT")
  p.evict:SetWordWrap(false)
  p.evict:SetTextColor(1, 0.65, 0.2)

  -- Primary Action Bar: XiusUISettingsLib UIPanelButtonTemplate buttons
  local buttonW = math.floor((PANEL_W - PAD * 2 - 8) / 2)
  p.swapButton = CreateFrame("Button", "XiusLayerPanelSwapButton", p, "UIPanelButtonTemplate")
  p.swapButton:SetSize(buttonW, 22)
  p.swapButton:SetScript("OnClick", H.doSwapAction)

  p.hostButton = CreateFrame("Button", "XiusLayerPanelHostButton", p, "UIPanelButtonTemplate")
  p.hostButton:SetSize(buttonW, 22)
  p.hostButton:SetScript("OnClick", function() Send.joins(); H.setHosting(not State.hosting) end)

  -- Zone Layers Section Header (matches XiusUISettingsLib:AddSection)
  p.h2 = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  p.h2:SetJustifyH("LEFT")
  p.h2:SetWordWrap(false)
  local hFont, _, hFlags = p.h2:GetFont()
  if hFont then p.h2:SetFont(hFont, 11, hFlags or "") end
  p.h2:SetTextColor(0.95, 0.78, 0.28)
  p.h2:SetText("ZONE LAYERS")
  p.h2H = math.ceil(p.h2:GetLineHeight() or 12)
  p.h2:SetHeight(p.h2H)

  p.h2Line = p:CreateTexture(nil, "ARTWORK")
  p.h2Line:SetHeight(1)
  p.h2Line:SetColorTexture(0.40, 0.32, 0.14, 0.55)

  -- Subtle dark row container matching XiusCore
  local seenBox = CreateFrame("Frame", nil, p, BackdropTemplateMixin and "BackdropTemplate" or nil)
  if seenBox.SetBackdrop then
    seenBox:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Buttons\\WHITE8X8",
      edgeSize = 1,
      insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    seenBox:SetBackdropColor(0.03, 0.03, 0.045, 0.72)
    seenBox:SetBackdropBorderColor(0.40, 0.32, 0.14, 0.45)
  end
  p.seenBox = seenBox

  p.rowH = 22
  p.rows = {}
  for i = 1, ROWS do
    local ry = -4 - (i - 1) * p.rowH
    local rowFrame = CreateFrame("Frame", nil, seenBox)
    rowFrame:SetPoint("TOPLEFT", seenBox, "TOPLEFT", 4, ry)
    rowFrame:SetPoint("TOPRIGHT", seenBox, "TOPRIGHT", -4, ry)
    rowFrame:SetHeight(p.rowH)

    local stripe = rowFrame:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints(rowFrame)
    if i % 2 == 0 then
      stripe:SetColorTexture(1, 1, 1, 0.025)
    else
      stripe:SetColorTexture(0, 0, 0, 0)
    end

    local joinBtn = CreateFrame("Button", nil, rowFrame, "UIPanelButtonTemplate")
    joinBtn:SetSize(46, 18)
    joinBtn:SetPoint("RIGHT", rowFrame, "RIGHT", -2, 0)
    joinBtn:SetNormalFontObject("GameFontNormalSmall")
    joinBtn:SetHighlightFontObject("GameFontHighlightSmall")
    joinBtn:SetDisabledFontObject("GameFontDisableSmall")
    joinBtn:SetText("Join")
    joinBtn:SetScript("OnClick", function(self) if self.id then Send.joins(); H.requestSwap(self.id, "row") end end)
    joinBtn:SetScript("OnEnter", function(self)
      if not self.id then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Join " .. H.layerLabel(self.id))
      GameTooltip:AddLine("Request an invite from a host on this layer.", 1, 1, 1, true)
      GameTooltip:Show()
    end)
    joinBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    local left = rowFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    left:SetPoint("LEFT", rowFrame, "LEFT", 4, 0)
    left:SetPoint("RIGHT", joinBtn, "LEFT", -6, 0)
    left:SetJustifyH("LEFT")
    left:SetJustifyV("MIDDLE")
    left:SetWordWrap(false)

    p.rows[i] = { frame = rowFrame, left = left, join = joinBtn }
  end

  -- Concise single-line footer status text
  p.status = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.status:SetJustifyH("LEFT")
  p.status:SetJustifyV("MIDDLE")
  p.status:SetWordWrap(false)
  p.status:SetTextColor(0.58, 0.61, 0.68)
  if p.status.SetMaxLines then p.status:SetMaxLines(1) end
  p.statusH = math.ceil(p.status:GetLineHeight() or 12) + 2
  p.status:SetHeight(p.statusH)

  p.layout = function(self, hasEvict, visibleRows)
    if self._evict == hasEvict and self._rows == visibleRows then return end
    self._evict, self._rows = hasEvict, visibleRows
    if self:IsShown() then
      local l, t = self:GetLeft(), self:GetTop()
      if l and t then
        self:ClearAllPoints()
        self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, t)
      end
    end
    local stripH = hasEvict and 56 or 42
    self.statusStrip:SetHeight(stripH)
    self.evict:SetShown(hasEvict)
    local curY = -37 - stripH - 8

    self.swapButton:ClearAllPoints()
    self.swapButton:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, curY)
    self.hostButton:ClearAllPoints()
    self.hostButton:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, curY)
    curY = curY - 22 - 10

    self.h2:ClearAllPoints()
    self.h2:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, curY)
    self.h2:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, curY)
    curY = curY - self.h2H - 3

    self.h2Line:ClearAllPoints()
    self.h2Line:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, curY)
    self.h2Line:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, curY)
    curY = curY - 6

    local boxH = visibleRows * self.rowH + 8
    self.seenBox:ClearAllPoints()
    self.seenBox:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, curY)
    self.seenBox:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, curY)
    self.seenBox:SetHeight(boxH)
    curY = curY - boxH - 6

    self.status:ClearAllPoints()
    self.status:SetPoint("TOPLEFT", self, "TOPLEFT", PAD, curY)
    self.status:SetPoint("TOPRIGHT", self, "TOPRIGHT", -PAD, curY)
    curY = curY - self.statusH - 9

    self:SetHeight(-curY)
  end
  p:layout(false, 1)

  Layer.applyPanelBackground(p)
  Layer.applyPanelEdges(p)

  p:SetScript("OnShow", function(self)
    UI.refresh()
    self.ticker = self.ticker or C_Timer.NewTicker(1, UI.refresh)
  end)
  p:SetScript("OnHide", function(self)
    if self.ticker then self.ticker:Cancel(); self.ticker = nil end
    if self.raised then self.raised = nil; self:SetFrameStrata("MEDIUM") end
  end)
  if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "XiusLayerPanel" end
  p:Hide()
  return p
end

-- 1.14.22: the options page's boxes follow a switch made elsewhere while the page is open - /xlayer mini, /xlayer host, a
-- right-click on the bar, the minimap menu; its sliders are left alone, so a drag is never moved under the mouse
function Layer.syncOptions()
  local coreOpts = (_G.XiusCore)
  if coreOpts and coreOpts.options and coreOpts.options.Refresh and coreOpts.options.frame and coreOpts.options.frame:IsShown() and coreOpts.options.page == "LayerSwap" then
    coreOpts.options:Refresh()
  end
end

UI.refresh = function()
  H.noteNwb()
  UI.refreshMini()
  local p = UI.panel
  if not p or not p:IsShown() then return end
  local now = GetTime()
  local zone = Layer.zone() or ""
  local inst = Layer.instance()
  if inst then
    p.layer:SetText("|cffffffff" .. inst .. "|r")
    p.detail:SetText("Instance - no layers")
  elseif State.current then
    p.layer:SetText("|cffffd100" .. H.layerLabel(State.current) .. "|r")
    p.detail:SetText((zone ~= "" and (zone .. " - ") or "") .. State.current)
  else
    p.layer:SetText("|cff9d9d9dScanning...|r")
    p.detail:SetText("Target or mouse over an NPC")
  end
  local r = H.refreshIn(now)
  p.evict:SetText(r == "soon" and "World refresh any moment now." or (r and ("World refresh in " .. r .. ".")) or "")
  p.miniCheck:SetChecked(UI.mini and UI.mini:IsShown() and true or false)

  local seen, today = H.seenInZone(), time()
  local visibleRows = math.max(1, math.min(#seen, ROWS))
  p:layout(r ~= nil, visibleRows)
  local asking = State.swap and not State.swap.joinedAt and now - (State.swap.at or 0) <= SWAP_TTL and State.swap.want
  for i, row in ipairs(p.rows) do
    local l = seen[i]
    local show = i <= visibleRows
    row.frame:SetShown(show)
    if show then
      if l then
        local isAsking = asking == l.id
        row.left:SetText("|cffffd100" .. H.layerLabel(l.id) .. "|r  |cff9d9d9d-  " .. H.agoText(today - (l.last or today)) .. "|r")
        row.join.id = l.id
        row.join:SetText(isAsking and "..." or "Join")
        row.join:SetEnabled(not isAsking)
        row.join:Show()
      else
        row.left:SetText("|cff7a7e88No other layers seen in this zone yet.|r")
        row.join.id = nil
        row.join:Hide()
      end
    else
      row.join.id = nil
    end
  end

  local swapText, _, swapEnabled = H.getSwapButtonState(now, inst)
  H.setButtonText(p.swapButton, swapText)
  p.swapButton:SetEnabled(swapEnabled)

  local paused = Host.pauseWhy() ~= nil
  if paused then
    H.setButtonText(p.hostButton, "Host: Paused")
  elseif State.hosting then
    H.setButtonText(p.hostButton, "Stop Hosting")
  else
    H.setButtonText(p.hostButton, "Host Layer")
  end
  p.hostButton:SetEnabled(true)

  -- Concise single-line footer status
  if H.askWaiting(now) then
    p.status:SetText(H.askLine(now))
  elseif (State.notice and now < (State.noticeUntil or 0)) or State.swapGroup or Send.pending or (Who.pending and not Who.pending.out) then
    p.status:SetText(H.statusLine())
  elseif State.hosting then
    p.status:SetText(string.format("|cff40ff40Hosting|r - %d asked, %d invited, %d joined", State.stats.askers, State.stats.invites, State.stats.joined))
  elseif State.stats.askers > 0 then
    p.status:SetText(string.format("Idle - %d asked, %d invited, %d joined", State.stats.askers, State.stats.invites, State.stats.joined))
  else
    p.status:SetText("Ready to swap or host layers.")
  end
end

-- A click on any Xius Layer Swap control is the hardware event the layer channel needs: a host who
-- never joined it (the default host) joins it here.
function H.joinLayerChannel()
  Send.joins()
end

function H.togglePanel()
  H.joinLayerChannel()
  UI.panel = UI.panel or H.buildPanel()
  if UI.panel:IsShown() then UI.panel:Hide() else UI.panel:Show() end
end

-- ---------------------------------------------------------------------------------------
-- the layer menu: the Xius Layer Swap logo on the UI.mini line drops a list of the State.layers that can be
-- asked for - "any other layer" first, then the ones seen in this zone, then this one, greyed.

local MENU_W, MENU_ROW, MENU_LAYERS = 230, 18, 6
local menu

function H.closeMenu()
  if menu then menu:Hide() end
end

function H.buildMenu()
  local f = CreateFrame("Frame", "XiusLayerMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetFrameStrata("DIALOG")
  f:SetClampedToScreen(true)
  f:SetWidth(MENU_W)
  if f.SetBackdrop then
    f:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = false,
      edgeSize = 10,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    f:SetBackdropColor(0.05, 0.055, 0.07, 0.95)
    f:SetBackdropBorderColor(0.55, 0.44, 0.22, 0.9)
  end
  f.items = {}
  if type(UISpecialFrames) == "table" then UISpecialFrames[#UISpecialFrames + 1] = "XiusLayerMenu" end
  f:Hide()
  return f
end

function H.menuItem(i)
  local b = menu.items[i]
  if b then return b end
  b = CreateFrame("Button", nil, menu)
  b:SetHeight(MENU_ROW)
  b:SetPoint("TOPLEFT", menu, "TOPLEFT", 4, -4 - (i - 1) * MENU_ROW)
  b:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -4, -4 - (i - 1) * MENU_ROW)
  local lit = b:CreateTexture(nil, "HIGHLIGHT")
  lit:SetAllPoints(b)
  lit:SetColorTexture(1, 1, 1, 0.1)
  -- both texts are bound on both sides: the name stops before the age
  b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.label:SetPoint("LEFT", b, "LEFT", 6, 0)
  b.label:SetPoint("RIGHT", b, "RIGHT", -64, 0)
  b.label:SetJustifyH("LEFT")
  b.label:SetWordWrap(false)
  b.age = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  b.age:SetPoint("RIGHT", b, "RIGHT", -6, 0)
  b.age:SetWidth(56)
  b.age:SetJustifyH("RIGHT")
  b.age:SetWordWrap(false)
  b:SetScript("OnClick", function(self)
    if not self.enabled then return end
    -- nil = any layer but this one; the panel may be closed, so the status goes to chat.
    -- The ask goes out before the menu closes: nothing runs between the click and the send.
    local result = H.requestSwap(self.id, "menu")
    H.closeMenu()
    if result ~= "held" then H.sayStatus() end
  end)
  menu.items[i] = b
  return b
end

function H.openMenu(anchor)
  menu = menu or H.buildMenu()
  local rows = { { text = State.current and "Any other layer" or "Any layer", enabled = true } }
  local seen = H.seenInZone()
  for i = 1, math.min(#seen, MENU_LAYERS) do
    local l = seen[i]
    rows[#rows + 1] = { text = H.layerLabel(l.id) .. "  -  " .. l.id, age = H.agoText(time() - l.last), id = l.id, enabled = true }
  end
  if #seen == 0 then rows[#rows + 1] = { text = "Layers you have stood on appear here.", enabled = false } end
  if State.current then rows[#rows + 1] = { text = H.layerLabel(State.current) .. "  -  you are here", enabled = false } end
  for i, r in ipairs(rows) do
    local b = H.menuItem(i)
    b.id, b.enabled = r.id, r.enabled
    b:EnableMouse(r.enabled)            -- a greyed row neither lights up nor clicks
    b.label:SetText(r.text)
    local shade = r.enabled and 1 or 0.55
    b.label:SetTextColor(shade, shade, shade)
    b.age:SetText(r.age or "")
    b:Show()
  end
  for i = #rows + 1, #menu.items do menu.items[i]:Hide() end
  menu:SetHeight(#rows * MENU_ROW + 8)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  menu:Show()
end

function H.toggleMenu(anchor)
  if menu and menu:IsShown() then menu:Hide() else H.openMenu(anchor) end
end

-- ---------------------------------------------------------------------------------------
-- the mini bar: stays on screen with the layer on its first line and one status on its second. Two lines and
-- no red dot from 1.14.17 (Adam, 12 Nov 2026; two users on CurseForge read the pulsing red LIVE dot as an
-- error): the logo wears the state - gold while State.hosting, grey with Host off, green while a request runs or a
-- host's group is State.held. A click anywhere on the bar - the logo too - opens the panel, where Host is switched
-- (Adam, 12 Nov 2026: Host is not to go off on a click on the logo); a right-click on the logo drops the layer
-- menu, drag moves the bar, Shift + right-click or /xlayer mini hides it (1.14.29: a plain right-click no longer does).
local MINI_GOLD, MINI_GREY, MINI_GREEN, MINI_AMBER = "|cffe5b24c", "|cff8a8a8a", "|cff60e070", "|cffffb040"

-- The state ("swap", "on", "off") and the second line: a request under way first, then the world UI.refresh the
-- game announced, then Host.
function H.miniStatus(now)
  local state, line = State.hosting and "on" or "off", nil
  if State.swap and State.swap.joinedAt then
    state, line = "swap", MINI_GREEN .. "In the host's group|r"
  elseif State.swap and now - (State.swap.at or 0) <= SWAP_TTL then
    local n = H.heardCounts()
    state, line = "swap", MINI_GREEN .. (n > 0 and ("Asking, " .. n .. " heard") or "Asking") .. "|r"
  elseif State.held and State.swapGroup then
    state = "swap"
    line = MINI_GREEN .. (State.held.auto and ("Leaving in " .. Layer.leaveIn(now) .. " s") or "In the host's group") .. "|r"
  elseif Layer.instance() then
    -- no State.layers in an instance; the logo keeps the colours Host gives it (Adam, 12 Nov 2026)
    line = MINI_GREY .. "No layers here|r"
  end
  if not line and Layer.flash then line = MINI_AMBER .. "Reading layer|r" end
  if not line then
    local r = H.refreshIn(now)
    if r then line = MINI_AMBER .. "Refresh " .. (r == "soon" and "soon" or ("in " .. r)) .. "|r" end
  end
  if not line and Host.pauseWhy() then
    line = MINI_AMBER .. "Paused|r"
  end
  if not line then
    if State.hosting then
      line = MINI_GOLD .. "Hosting|r"
    else
      line = MINI_GREY .. "Host off|r"
    end
  end
  return state, line
end

-- Compact single-row horizontal XiusCore micro-bar:
-- [Layer 48 | Swap | Host | Gear]
UI.refreshMini = function()
  if not UI.mini or not UI.mini:IsShown() then return end
  local now = GetTime()
  local inst = Layer.instance()
  local label = inst and "Instance" or (State.current and H.layerLabel(State.current)) or "Scanning..."
  local _, swapShort, swapEnabled = H.getSwapButtonState(now, inst)
  local paused = Host.pauseWhy() ~= nil
  local hostShort = (paused and "|cffffd100Wait|r") or (State.hosting and "|cff40ff40Host|r") or "|cff9d9d9dHost|r"

  if UI.mini.lastLabel == label and UI.mini.lastSwap == swapShort
     and UI.mini.lastSwapEn == swapEnabled and UI.mini.lastHost == hostShort then
    return
  end
  UI.mini.lastLabel, UI.mini.lastSwap, UI.mini.lastSwapEn, UI.mini.lastHost =
    label, swapShort, swapEnabled, hostShort

  if inst then
    UI.mini.text:SetText("|cffffffffInstance|r")
  elseif State.current then
    UI.mini.text:SetText("|cffffd100" .. label .. "|r")
  else
    UI.mini.text:SetText("|cff9d9d9dScanning...|r")
  end

  UI.mini.swapBtn:SetText(swapShort)
  UI.mini.swapBtn:SetEnabled(swapEnabled)
  UI.mini.hostBtn:SetText(hostShort)

  local textW = math.max(48, math.ceil(UI.mini.text:GetStringWidth() or 48))
  UI.mini.text:SetWidth(textW)
  UI.mini:SetWidth(158 + textW)
end

function H.saveMini()
  local point, _, _, x, y = UI.mini:GetPoint()
  XiusLayerDB.mini = { point = point, x = x, y = y, hidden = not UI.mini:IsShown() }
end

local MINI_BACKGROUND = 85
function H.miniBackground()
  local v = XiusLayerDB.miniBackground
  if type(v) ~= "number" or v ~= v then return MINI_BACKGROUND end
  return math.max(0, math.min(100, math.floor(v + 0.5)))
end

function H.applyMiniBackground()
  if UI.mini and UI.mini.SetBackdropColor then
    UI.mini:SetBackdropColor(0.06, 0.06, 0.08, H.miniBackground() / 100)
  elseif UI.mini and UI.mini.bg then
    UI.mini.bg:SetColorTexture(0.06, 0.06, 0.08, H.miniBackground() / 100)
  end
end

Layer.PANEL_BACKGROUND = 88
function Layer.panelBackground()
  local v = XiusLayerDB.panelBackground
  if type(v) ~= "number" or v ~= v then return Layer.PANEL_BACKGROUND end
  return math.max(0, math.min(100, math.floor(v + 0.5)))
end
function Layer.applyPanelBackground(target)
  local p = target or UI.panel
  if not p then return end
  local alpha = Layer.panelBackground() / 100
  if p.SetBackdropColor then
    p:SetBackdropColor(0.06, 0.06, 0.08, alpha)
  elseif p.bg then
    p.bg:SetColorTexture(0.06, 0.06, 0.08, alpha)
  end
end
function Layer.panelEdges() return XiusLayerDB.panelEdges ~= false end
function Layer.applyPanelEdges(target)
  local p = target or UI.panel
  if not p then return end
  if p.SetBackdropBorderColor then
    if Layer.panelEdges() then
      p:SetBackdropBorderColor(0.45, 0.35, 0.16, 0.95)
    else
      p:SetBackdropBorderColor(0, 0, 0, 0)
    end
  end
end

function H.buildMini()
  local m = CreateFrame("Button", "XiusLayerMini", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  m:SetSize(206, 28)
  m:SetFrameStrata("MEDIUM")
  m:SetClampedToScreen(true)
  m:SetMovable(true)
  m:RegisterForDrag("LeftButton")
  m:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  local pos = XiusLayerDB.mini
  if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" and type(pos.point) == "string" then
    m:SetPoint(pos.point, UIParent, pos.point, pos.x, pos.y)
  else
    m:SetPoint("TOP", UIParent, "TOP", 0, -120)
  end
  if m.SetBackdrop then
    m:SetBackdrop({
      bgFile = "Interface\\Buttons\\WHITE8X8",
      edgeFile = "Interface\\Buttons\\WHITE8X8",
      edgeSize = 1,
      insets = { left = 1, right = 1, top = 1, bottom = 1 },
    })
    m:SetBackdropColor(0.06, 0.06, 0.08, H.miniBackground() / 100)
    m:SetBackdropBorderColor(0.45, 0.35, 0.16, 0.95)
  else
    local bg = m:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(m)
    bg:SetColorTexture(0.06, 0.06, 0.08, H.miniBackground() / 100)
    m.bg = bg
  end

  m.text = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  m.text:SetPoint("LEFT", m, "LEFT", 8, 0)
  m.text:SetJustifyH("LEFT")
  m.text:SetWordWrap(false)

  local div1 = m:CreateTexture(nil, "ARTWORK")
  div1:SetSize(1, 16)
  div1:SetPoint("LEFT", m.text, "RIGHT", 6, 0)
  div1:SetColorTexture(0.40, 0.32, 0.14, 0.65)
  m.div1 = div1

  m.swapBtn = CreateFrame("Button", "XiusLayerMiniSwapButton", m, "UIPanelButtonTemplate")
  m.swapBtn:SetSize(46, 18)
  m.swapBtn:SetPoint("LEFT", div1, "RIGHT", 5, 0)
  m.swapBtn:SetNormalFontObject("GameFontNormalSmall")
  m.swapBtn:SetHighlightFontObject("GameFontHighlightSmall")
  m.swapBtn:SetDisabledFontObject("GameFontDisableSmall")
  m.swapBtn:SetText("Swap")
  m.swapBtn:SetScript("OnClick", H.doSwapAction)
  m.swapBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Swap Layer")
    GameTooltip:AddLine("Request an invite to another layer.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  m.swapBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local div2 = m:CreateTexture(nil, "ARTWORK")
  div2:SetSize(1, 16)
  div2:SetPoint("LEFT", m.swapBtn, "RIGHT", 5, 0)
  div2:SetColorTexture(0.40, 0.32, 0.14, 0.65)
  m.div2 = div2

  m.hostBtn = CreateFrame("Button", "XiusLayerMiniHostButton", m, "UIPanelButtonTemplate")
  m.hostBtn:SetSize(44, 18)
  m.hostBtn:SetPoint("LEFT", div2, "RIGHT", 5, 0)
  m.hostBtn:SetNormalFontObject("GameFontNormalSmall")
  m.hostBtn:SetHighlightFontObject("GameFontHighlightSmall")
  m.hostBtn:SetDisabledFontObject("GameFontDisableSmall")
  m.hostBtn:SetText("Host")
  m.hostBtn:SetScript("OnClick", function() Send.joins(); H.setHosting(not State.hosting) end)
  m.hostBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Toggle Hosting")
    GameTooltip:AddLine("Click to enable or disable hosting layer swaps for others.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  m.hostBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local div3 = m:CreateTexture(nil, "ARTWORK")
  div3:SetSize(1, 16)
  div3:SetPoint("LEFT", m.hostBtn, "RIGHT", 5, 0)
  div3:SetColorTexture(0.40, 0.32, 0.14, 0.65)
  m.div3 = div3

  m.settingsBtn = Layer.createSettingsButton(m, "ANCHOR_TOP", 18, 13)
  m.settingsBtn:SetPoint("LEFT", div3, "RIGHT", 5, 0)

  m:SetScript("OnDragStart", function(self) self.moved = true; self:StartMoving() end)
  m:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); H.saveMini() end)
  m:SetScript("OnClick", function(self, button)
    if self.moved then self.moved = nil; return end
    if button == "RightButton" then
      if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
        UI.toggleMini()
        H.say("the mini bar is hidden - enable Mini Bar in the panel (/xlayer) or /xlayer mini to bring it back.")
        UI.refresh()
        return
      end
      Send.joins()
      H.setHosting(not State.hosting)
      return
    end
    H.closeMenu()
    H.togglePanel()
  end)
  m:SetScript("OnShow", function(self)
    UI.refreshMini()
    self.ticker = self.ticker or C_Timer.NewTicker(1, UI.refreshMini)
  end)
  m:SetScript("OnHide", function(self)
    if self.ticker then self.ticker:Cancel(); self.ticker = nil end
    H.closeMenu()
  end)
  m:Hide()
  return m
end

UI.toggleMini = function()
  UI.mini = UI.mini or H.buildMini()
  if UI.mini:IsShown() then UI.mini:Hide() else UI.mini:Show() end
  H.saveMini()
  Layer.syncOptions()
end

-- ---------------------------------------------------------------------------------------
-- settings: registered with Xius Core (/xius)

do
  local function miniShown() return UI.mini ~= nil and UI.mini:IsShown() end
  local function panelShown() return UI.panel ~= nil and UI.panel:IsShown() end

  -- Register settings API with Xius Core (/xius)
  function H.setupOptions()
    _G.XiusLayerSwap = {
      isForever = function() return FOREVER end,
      isHosting = function() return State.hosting end,
      setHosting = function(on) if (on and true or false) ~= State.hosting then H.setHosting(on and true or false) end end,
      getCombatPause = Host.combatPause,
      setCombatPause = function(on)
        XiusLayerDB.combatPause = on and true or false
        H.log("combatPause", on and "on" or "off")
        UI.refresh()
      end,
      getSkipNear = Near.on,
      setSkipNear = function(on)
        XiusLayerDB.skipNear = on and true or false
        H.log("near", on and "on" or "off")
      end,
      getSkipNearYards = Near.yards,
      setSkipNearYards = function(value)
        local n = math.max(Near.MIN, math.min(Near.MAX, math.floor((value or Near.DEFAULT) / 10 + 0.5) * 10))
        if n ~= Near.yards() then XiusLayerDB.skipNearYards = n end
      end,
      getNewOnly = function() return XiusLayerDB.newOnly == true end,
      setNewOnly = function(on)
        XiusLayerDB.newOnly = on and true or false
        H.log("newOnly", on and "on" or "off")
      end,
      getAutoLeave = Layer.autoLeave,
      setAutoLeave = function(on)
        XiusLayerDB.autoLeave = on and true or false
        H.log("autoLeaveOption", on and "on" or "off")
        if not on then
          Layer.leaveAfterCombat = nil
          if State.held and State.held.auto then State.held.auto, State.held.manual = nil, true end
        elseif on and State.held and State.held.manual and State.swapGroup then
          H.log("autoLeave", State.held.host, State.held.to, "ticked")
          Layer.leaveSoon(State.held, GetTime())
        end
      end,
      getSelfRead = Layer.selfRead,
      setSelfRead = function(on)
        if on then XiusLayerDB.selfRead = nil else XiusLayerDB.selfRead = false end
        H.log("selfRead", on and "on" or "off")
        Layer.plates(GetTime())
      end,
      getMiniShown = miniShown,
      setMiniShown = function(on) if (on and true or false) ~= miniShown() then UI.toggleMini() end end,
      getPanelEdges = Layer.panelEdges,
      setPanelEdges = function(on)
        if on then XiusLayerDB.panelEdges = nil else XiusLayerDB.panelEdges = false end
        H.log("panelEdges", on and "on" or "off")
        Layer.applyPanelEdges()
      end,
      getPanelBackground = Layer.panelBackground,
      setPanelBackground = function(value)
        local pct = math.max(0, math.min(100, math.floor((value or Layer.PANEL_BACKGROUND) + 0.5)))
        if pct ~= Layer.panelBackground() then
          XiusLayerDB.panelBackground = pct
          Layer.applyPanelBackground()
        end
      end,
      getMiniBackground = H.miniBackground,
      setMiniBackground = function(value)
        local pct = math.max(0, math.min(100, math.floor((value or MINI_BACKGROUND) + 0.5)))
        if pct ~= H.miniBackground() then
          XiusLayerDB.miniBackground = pct
          H.applyMiniBackground()
        end
      end,
      togglePanel = H.togglePanel,
      openPanel = function()
        if not panelShown() then H.togglePanel() end
        if UI.panel then UI.panel:Raise() end
      end,
      resetDefaults = function()
        XiusLayerDB.hostForced, XiusLayerDB.hostForcedSwap = nil, nil
        if State.hosting then H.setHosting(false) end
        if XiusLayerDB.newOnly == true then H.log("newOnly", "off") end
        if Near.on() then H.log("near", "off") end
        if not Layer.autoLeave() then H.log("autoLeaveOption", "on") end
        if Host.combatPause() then H.log("combatPause", "off") end
        XiusLayerDB.combatPause = nil
        XiusLayerDB.guildLast = nil
        XiusLayerDB.newOnly, XiusLayerDB.skipNear, XiusLayerDB.skipNearYards, XiusLayerDB.miniBackground = nil, nil, nil, nil
        XiusLayerDB.autoLeave = nil
        if not Layer.selfRead() then H.log("selfRead", "on") end
        XiusLayerDB.selfRead = nil
        if State.held and State.held.manual and State.swapGroup then
          H.log("autoLeave", State.held.host, State.held.to, "reset")
          Layer.leaveSoon(State.held, GetTime())
        end
        XiusLayerDB.miniOneLine = nil
        H.applyMiniBackground()
        XiusLayerDB.panelBackground = nil
        Layer.applyPanelBackground()
        if not Layer.panelEdges() then H.log("panelEdges", "on") end
        XiusLayerDB.panelEdges = nil
        Layer.applyPanelEdges()
        if not miniShown() then UI.toggleMini() end
        H.log("options", "reset")
        UI.refresh()
      end,
    }
    local core = _G.XiusCore
    if core then
      core._installed = core._installed or {}
      core._installed.LayerSwap = true
      if core.RegisterModule then
        core:RegisterModule("LayerSwap", { id = "LayerSwap", label = "Layer Swap", installed = true })
      end
      UI.panel = UI.panel or H.buildPanel()
      if core.RegisterMover then
        if UI.panel then
          core:RegisterMover("LayerSwapPanel", UI.panel, "Layer Swap Panel", function(unlocked)
            if UI.panel and UI.panel.SetBackdropBorderColor then
              if unlocked then
                UI.panel:SetBackdropBorderColor(1.0, 0.82, 0.0, 1)
              else
                Layer.applyPanelEdges()
              end
            end
          end)
        end
        if UI.mini then
          core:RegisterMover("LayerSwapMini", UI.mini, "Layer Swap Mini Bar", function(unlocked)
            if UI.mini and UI.mini.SetBackdropBorderColor then
              if unlocked then
                UI.mini:SetBackdropBorderColor(1.0, 0.82, 0.0, 1)
              else
                UI.mini:SetBackdropBorderColor(0.45, 0.35, 0.16, 0.95)
              end
            end
          end)
        end
      end
      if core.RefreshSidebar then
        core:RefreshSidebar()
      end
    end
  end
end

-- ---------------------------------------------------------------------------------------
-- after a host who did not move us (1.9)

-- In the group of a host on our layer, or in another zone, nothing changes until the player
-- leaves (a user on CurseForge, 10 Oct 2026: "I don't want to keep leaving party and requesting
-- again"). Xius Layer Swap leaves by itself, and names that host if it invites again. The ask
-- itself is the player's click: the game blocks the channel line without one, while leaving the
-- group works without (both measured 10 Oct 2026: ADDON_ACTION_BLOCKED on the line, "You leave
-- the group." on the leave). So the panel opens with Swap layer ready, one click away.
function H.autoLeave(joined)
  if not FOREVER then return end
  local host = joined.inviter or "The host"
  if joined.inviter and State.current then
    State.sameHosts[joined.inviter] = { at = GetTime(), layer = State.current, elsewhere = joined.elsewhere }
  end
  local only = not joined.elsewhere and H.onlyLayerHere()
  H.log("autoLeave", joined.inviter, State.current,
    joined.elsewhere and ("in " .. joined.elsewhere) or (joined.refreshed and "world refreshed, same layer") or "on our layer",
    only and "the only layer seen in this zone" or nil)
  local leftOk = Layer.safeAutoLeave("sameLayer")
  if leftOk then
    State.leftInfo = { at = GetTime(), layer = State.current }
    State.swapGroup, State.swap = false, nil
    C_Timer.After(2, function() H.log("leftCheck", IsInGroup() and "still in a group" or "out") end)
  end
  local line, chat
  if joined.elsewhere then
    line = host .. " was in " .. joined.elsewhere .. ". Click Swap layer again."
    chat = host .. " was in " .. joined.elsewhere .. " and did not move you. Xius Layer Swap left the group - click Swap layer in the panel to ask again."
  elseif joined.refreshed then
    line = host .. " did not move you. Click Swap layer to ask again."
    chat = host .. " did not move you: the game refreshed the world, and you are on the same layer. Xius Layer Swap left the group - click Swap layer in the panel to ask again."
  elseif only then
    line = host .. " was on your layer, the only one seen here."
    chat = host .. " was on your layer, so nothing changed. Only one layer has been seen in " .. only
      .. " - it may have just one right now, so try a busier zone. Xius Layer Swap left the group."
  else
    line = host .. " was on your layer. Click Swap layer to ask again."
    chat = host .. " was on your layer, so nothing changed. Xius Layer Swap left the group - click Swap layer in the panel to ask again."
  end
  H.setNotice(line, 60)
  H.say(chat)
  UI.panel = UI.panel or H.buildPanel()
  if not UI.panel:IsShown() then UI.panel:Show() end
  UI.refresh()
end

-- An invite from a host who did not move us: said, never declined - the invite is the player's
-- (1.10; 1.9 declined it while an ask waited, and a declined invite was itself reported to change
-- the layer, forever-bugs #33). The UI.panel and chat name the host and where it was.
function H.warnInvite(name, seen, ago)
  local where = seen.elsewhere and ("was in " .. seen.elsewhere) or "was on your layer"
  H.log("sameHostAgain", name, State.current, seen.elsewhere or "same layer", ago)
  H.say(name .. " " .. where .. " " .. ago .. " - decline and wait for another host.")
  H.setNotice(name .. " " .. where .. " " .. ago .. ". Decline and wait for another host.", 30)
  UI.refresh()
end

-- ---------------------------------------------------------------------------------------

-- slash

function H.status()
  H.say(string.format("you are on %s%s. Hosting is %s: %d request(s) seen, %d invite(s) sent, %d joined, %d skipped.",
    H.layerLabel(State.current), State.current and (" (" .. State.current .. ")") or "", State.hosting and "ON" or "OFF",
    State.stats.requests, State.stats.invites, State.stats.joined, State.stats.skipped))
  if State.hosting then
    local ok, why = H.canInvite()
    H.say(ok and "ready to invite." or ("not inviting right now: " .. why .. "."))
    if Near.on() then H.say("skipping askers within " .. Near.yards() .. " yards of you.") end
    if Host.combatPause() then H.say("pausing while you are in combat (Pause hosting in combat).") end
    if not Send.restricted() and GetChannelName(LAYER_CHANNEL) == 0 then H.say("you are not in the '" .. LAYER_CHANNEL .. "' channel - type /join " .. LAYER_CHANNEL) end
  end
  if FOREVER then
    local r = Send.restricted()
    H.say("addon chat: " .. (r and "restricted on this realm - Swap layer puts your request in the chat box for your own Enter" or "allowed - Swap layer sends the request itself"))
    local c = Send.comms.CHANNEL
    H.say("hidden notes in the layer channel: " .. (c == "refused" and "refused by the game" or c == "ok" and "working" or (r and "not used" or "untried")))
    local state, id = Send.layerState()
    local said = { ["ok"] = "joined as " .. tostring(id) .. ", listed by the game", ["not joined"] = "not joined",
                   ["not listed"] = "number " .. tostring(id) .. ", not listed by the game yet",
                   closed = "closed to you here", disabled = "disabled for your account by the game" }
    H.say("layer channel: " .. (said[state] or state) .. (r and " - used only when the hub channel and General are not there" or ""))
    if r then
      local hs, hid = Send.hubState()
      local hsaid = { ok = "joined as " .. tostring(hid) .. ", kept out of your chat windows",
                      ["not joined"] = Send.left() and ("you left it - /join " .. Send.HUB .. " brings it back")
                        or (Send.realmRefused() and ("it refused you on this realm - Xius Layer Swap asks again in " .. Send.refusedLeft()))
                        or (Send.hubTried and "asked to join this session - the server has not let you in")
                        or "not joined yet - a click on Xius Layer Swap joins it",
                      ["not listed"] = "number " .. tostring(hid) .. ", not listed by the game yet",
                      closed = "closed to you here", disabled = "disabled for your account by the game" }
      if Send.HUB_ASKS then H.say("Xius Layer Swap channel: " .. (hsaid[hs] or hs))
      else H.say("Xius Layer Swap channel: " .. (hs == "ok" and "joined - read for requests from older versions, never asked" or "not used")) end
      H.say("hidden whispers: " .. Who.state())
      H.say("requests go to: " .. (Who.refused and "refused on this realm" or Send.placeName(Who.can() and "direct" or (Send.place(GetTime())))))
    end
    if Send.pending then
      H.say("request: in the chat box for " .. math.floor(GetTime() - Send.pending.at) .. " s - press Enter to send it, Escape to drop it")
    elseif Who.pending and not Who.pending.out then
      H.say("request: searching for players for " .. math.floor(GetTime() - Who.pending.at) .. " s")
    elseif H.waitingAsk(GetTime()) then
      H.say("request: out since " .. H.clock(GetTime() - State.swap.at) .. " ago to " .. Send.placeName(State.swap.where or "layer"))
    end
  end
end

SLASH_XIUSLAYER1 = "/xlayer"
-- Legacy aliases stay bound silently so old macros keep working.
SLASH_XIUSLAYER2 = "/xls"
SLASH_XIUSLAYER3 = "/xiuslayer"
SLASH_XIUSLAYER4 = "/ls"
SlashCmdList["XIUSLAYER"] = function(msg)
  msg = string.lower(strtrim(H.readableString(msg) or ""))
  if msg == "" then
    H.togglePanel()
  elseif msg == "config" or msg == "options" or msg == "settings" then
    if Layer.openSettings then Layer.openSettings() else H.togglePanel() end
  elseif msg == "host" or msg == "on" or msg == "off" then
    if msg == "host" then H.setHosting(not State.hosting) else H.setHosting(msg == "on") end
    H.status()
  elseif msg == "swap" then
    if H.requestSwap(nil, "slash") ~= "held" then H.sayStatus() end
  elseif msg == "swap new" then
    if H.requestSwap(nil, FOREVER and "new" or "slash") ~= "held" then H.sayStatus() end
  elseif msg == "stop" then
    if H.stopAsking("slash") then H.sayStatus() else H.say("you are not asking for a swap right now.") end
  elseif not FOREVER and msg:match("^swap%s+%d+$") then
    -- /xlayer swap 2 (Classic): NWB's layer 2 - AutoLayer hosts on it answer even if we never stood there
    local n, zone, target = tonumber(msg:match("^swap%s+(%d+)$")), Layer.zone()
    for id, l in pairs(State.layers) do
      if l.nwb == n and l.zone == zone then target = id end
    end
    if H.requestSwap(target, "slash", false, n) ~= "held" then H.sayStatus() end
  elseif msg:match("^swap%s+%a$") then
    -- /xlayer swap B: the letter the panel shows, in this zone
    local letter, zone, target = string.upper(msg:match("^swap%s+(%a)$")), Layer.zone()
    for id, l in pairs(State.layers) do
      if l.letter == letter and l.zone == zone then target = id end
    end
    if target then
      if H.requestSwap(target, "slash") ~= "held" then H.sayStatus() end
    else H.say("no Layer " .. letter .. " seen in this zone - the panel lists the ones you can ask for.") end
  elseif msg == "kick" then
    H.kickHosted()
  elseif msg == "status" then
    H.status()
  elseif msg == "mini" then
    UI.toggleMini()
  else
    H.say("/xlayer - open the panel   |   /xlayer mini - show or hide the mini bar   |   /xlayer swap - ask for any other layer   |   /xlayer swap B - ask for Layer B"
      .. (FOREVER and "   |   /xlayer swap new - ask for a layer you have not seen" or "")
      .. "   |   /xlayer stop - stop asking   |   /xlayer host - start or stop hosting   |   /xlayer kick - remove hosted players   |   /xlayer status")
  end
end
