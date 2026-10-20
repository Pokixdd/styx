local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors

local THRESHOLD = 4

local Drag = { targets = {} }
ns.Drag = Drag

local proxy

local function build_proxy()
    proxy = UI.Panel(UIParent, C.panelHover, C.accent)
    proxy:SetFrameStrata("TOOLTIP")
    proxy:SetSize(160, 26)
    proxy:EnableMouse(false)
    proxy.icon = proxy:CreateTexture(nil, "ARTWORK")
    proxy.icon:SetSize(18, 18)
    proxy.icon:SetPoint("LEFT", 4, 0)
    proxy.label = UI.Text(proxy, "", 12, "medium")
    proxy.label:SetPoint("LEFT", proxy.icon, "RIGHT", 6, 0)
    proxy.label:SetPoint("RIGHT", -6, 0)
    proxy:SetScript("OnUpdate", function() Drag:Update() end)
    proxy:Hide()
end

local function follow_cursor(x, y)
    local scale = proxy:GetEffectiveScale()
    proxy:ClearAllPoints()
    proxy:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x / scale, y / scale)
end

function Drag:AddTarget(frame)
    self.targets[#self.targets + 1] = frame
end

function Drag:Target()
    for _, frame in ipairs(self.targets) do
        if frame:IsVisible() and frame:IsMouseOver() then return frame end
    end
end

function Drag:Highlight(target)
    if self.highlighted == target then return end
    if self.highlighted then self.highlighted:SetDropTarget(false) end
    if target then target:SetDropTarget(true) end
    self.highlighted = target
end

-- payload: { kind = "member" | "spec" | "slot", name, class, spec, team, index, onClick }
function Drag:Press(payload)
    if not proxy then build_proxy() end
    self.payload, self.dragging = payload, false
    self.x, self.y = GetCursorPosition()
    follow_cursor(self.x, self.y)
    proxy:SetAlpha(0)
    proxy:Show()
end

function Drag:Begin()
    local payload = self.payload
    self.dragging = true
    ns.HideTooltip()
    ns.SetEntryIcon(proxy.icon, payload.class, payload.spec)
    proxy.label:SetText(payload.name and ns.EntryLabel(payload)
        or styx.ColoredName(ns.SpecLabel(payload.class, payload.spec), payload.class))
    proxy:SetAlpha(1)
end

function Drag:Update()
    if not self.payload then return proxy:Hide() end
    if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then return self:Release() end
    local x, y = GetCursorPosition()
    if not self.dragging then
        if math.abs(x - self.x) + math.abs(y - self.y) < THRESHOLD then return end
        self:Begin()
    end
    follow_cursor(x, y)
    self:Highlight(self:Target())
end

function Drag:Cancel()
    if not self.payload then return end
    self.payload, self.dragging = nil, false
    proxy:Hide()
    self:Highlight(nil)
end

function Drag:Release()
    local payload, dragging = self.payload, self.dragging
    if not payload then return end
    self:Cancel()
    if dragging then
        local target = self:Target()
        if target then ns.Plan:Drop(payload, target.team, target.index) end
    elseif payload.onClick then
        payload.onClick()
    end
end

function Drag:Source(frame, payloadFor, onRightClick)
    frame:EnableMouse(true)
    frame:SetScript("OnMouseDown", function(source, button)
        if button ~= "LeftButton" or not ns.Plan:CanEdit() then return end
        local payload = payloadFor(source)
        if payload then self:Press(payload) end
    end)
    frame:SetScript("OnMouseUp", function(source, button)
        if button == "LeftButton" then
            self:Release()
        elseif button == "RightButton" and onRightClick and ns.Plan:CanEdit() then
            onRightClick(source)
        end
    end)
end
