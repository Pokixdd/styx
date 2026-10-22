local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local Toast = { queue = {} }
ns.Toast = Toast

local WIDTH, HEIGHT = 400, 112
local TOP_OFFSET    = 140
local TEXT_LEFT     = 64
local SHOW_TIME     = 20
local MAX_QUEUE     = 5
local BUTTON_WIDTH  = 86

local frame, hideTimer, waiting

local function stop_timer()
    if hideTimer then
        hideTimer:Cancel()
        hideTimer = nil
    end
end

local function start_timer()
    stop_timer()
    hideTimer = C_Timer.NewTimer(SHOW_TIME, function()
        hideTimer = nil
        Toast:Next()
    end)
end

local function view()
    local order = frame.entry.order
    Toast:Next()
    ns.ShowOrders(order and ns.Orders:Key(order))
end

local function accept()
    local order = frame.entry.order
    Toast:Next()
    if not ns.Orders:Accept(order) then
        styx:Print(string.format(L["Can't accept: %s is offline or the order is closed."], order.from))
    end
end

local function decline()
    local order = frame.entry.order
    Toast:Next()
    ns.Orders:Decline(order)
end

local function craft()
    local order = frame.entry.order
    Toast:Next()
    ns.Craft:Start(order)
end

local function build()
    frame = CreateFrame("Button", nil, UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    frame:SetPoint("TOP", 0, -TOP_OFFSET)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    UI.Fill(frame, C.window)
    UI.Border(frame)
    local marker = frame:CreateTexture(nil, "ARTWORK")
    marker:SetColorTexture(unpack(C.accent))
    marker:SetPoint("TOPLEFT")
    marker:SetPoint("BOTTOMLEFT")
    marker:SetWidth(2)
    frame.icon = W.Icon(frame, 36)
    frame.icon:SetPoint("TOPLEFT", 16, -16)
    frame.brand = UI.Text(frame, "styx  ·  " .. L["craft order"], 11, "semibold", C.accent)
    frame.brand:SetPoint("TOPLEFT", TEXT_LEFT, -14)
    frame.title = UI.Text(frame, "", 14, "semibold")
    frame.title:SetPoint("TOPLEFT", TEXT_LEFT, -31)
    frame.title:SetPoint("TOPRIGHT", -36, -31)
    frame.text = UI.Text(frame, "", 12, "regular", C.muted)
    frame.text:SetPoint("TOPLEFT", TEXT_LEFT, -54)
    frame.text:SetPoint("TOPRIGHT", -16, -54)
    frame.close = UI.IconButton(frame, "x", 14, function() Toast:Next() end, L["Close"])
    frame.close:SetPoint("TOPRIGHT", -6, -6)
    frame.primary = UI.Button(frame, "", "primary", nil, BUTTON_WIDTH, 26)
    frame.primary:SetPoint("BOTTOMRIGHT", -14, 14)
    frame.secondary = UI.Button(frame, L["Decline"], nil, decline, BUTTON_WIDTH, 26)
    frame.secondary:SetPoint("RIGHT", frame.primary, "LEFT", -8, 0)
    frame:SetScript("OnClick", view)
    frame:SetScript("OnEnter", stop_timer)
    frame:SetScript("OnLeave", start_timer)
    frame:Hide()
end

local function show(entry)
    if not frame then build() end
    frame.entry = entry
    local order = entry.order
    local icon = order and select(2, ns.Orders:Display(order))
    frame.icon:SetTexture(icon or UI.LOGO_SMALL)
    frame.title:SetText(entry.title)
    frame.text:SetText(entry.text or "")
    local respond = entry.buttons == "respond" and order ~= nil
    local crafting = entry.buttons == "craft" and order ~= nil
    frame.primary:SetLabel(respond and L["Accept"] or crafting and ns.Craft:Label(order) or L["View"])
    frame.primary:SetScript("OnClick", respond and accept or crafting and craft or view)
    frame.primary:SetEnabled((not respond or ns.Orders:IsOnline(order.from)) and (not crafting or ns.Craft:Count(order) > 0))
    frame.secondary:SetShown(respond)
    if entry.sound and PlaySound then PlaySound(entry.sound) end
    frame:Show()
    start_timer()
end

function Toast:Push(entry)
    if #self.queue >= MAX_QUEUE then table.remove(self.queue, 1) end
    self.queue[#self.queue + 1] = entry
    if not (frame and frame:IsShown()) and not waiting then self:Next() end
end

function Toast:Next()
    stop_timer()
    if frame then frame:Hide() end
    if #self.queue == 0 then return end
    if InCombatLockdown() then
        waiting = true
        return
    end
    show(table.remove(self.queue, 1))
end

function Toast:Current()
    return frame and frame:IsShown() and frame.entry or nil
end

function Toast:Frame()
    return frame
end

styx:On("PLAYER_REGEN_ENABLED", function()
    if not waiting then return end
    waiting = false
    Toast:Next()
end)
