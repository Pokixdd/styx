local styx = styx
local UI = styx.UI
local L = styx.L

local EDGE_OFFSET = 5
local button

-- Button collectors (EllesmereUI's minimap group, bars) reparent the button; then it is theirs to place.
local function collected()
    return button:GetParent() ~= Minimap
end

local function update_position()
    if collected() then return end
    local angle = math.rad(styx.db.minimap.angle)
    local radius = Minimap:GetWidth() / 2 + EDGE_OFFSET
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function follow_cursor()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    styx.db.minimap.angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    update_position()
end

local function build_button()
    button = CreateFrame("Button", "styxMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetSize(24, 24)
    background:SetPoint("CENTER")
    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(UI.LOGO_SMALL)
    icon:SetSize(21, 21)
    icon:SetPoint("CENTER")
    icon:SetMask("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    button:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then styx:OpenPage("settings") else styx:ToggleWindow() end
    end)
    button:SetScript("OnDragStart", function(self)
        if not collected() then self:SetScript("OnUpdate", follow_cursor) end
    end)
    button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("styx")
        GameTooltip:AddLine(L["Left-click: open styx"], 1, 1, 1)
        GameTooltip:AddLine(L["Right-click: settings"], 1, 1, 1)
        GameTooltip:AddLine(L["Drag: move"], 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    update_position()
end

function styx:UpdateMinimapButton()
    if not button then build_button() end
    button:SetShown(not self.db.minimap.hide)
end

styx.RegisterCallback("styx.Minimap", "READY", function() styx:UpdateMinimapButton() end)
