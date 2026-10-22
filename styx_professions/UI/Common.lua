local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local Widgets = {}
ns.Widgets = Widgets

local STRIPE = { 1, 1, 1, 0.02 }
local HOVER  = { 1, 1, 1, 0.04 }

function Widgets.Row(list, frame)
    local row = CreateFrame("Button", nil, list)
    row.frame = frame
    row.stripe = UI.Fill(row, STRIPE)
    row.hover = UI.Fill(row, HOVER)
    row.hover:Hide()
    row:SetScript("OnEnter", function(self) self.hover:Show() end)
    row:SetScript("OnLeave", function(self) self.hover:Hide() end)
    return row
end

function Widgets.Icon(parent, size)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(size, size)
    texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    return texture
end

function Widgets.Header(parent, text)
    return UI.Text(parent, text, 11, "semibold", C.accent)
end

function Widgets.Line(parent, y)
    local line = parent:CreateTexture(nil, "BORDER")
    line:SetColorTexture(unpack(C.border))
    line:SetPoint("TOPLEFT", 0, y)
    line:SetPoint("TOPRIGHT", 0, y)
    PixelUtil.SetHeight(line, 1)
    return line
end

function Widgets.AddMember(row, twoLines)
    row.icon = UI.ClassIcon(row, nil, 18)
    row.icon:SetPoint("LEFT", 10, 0)
    row.status = UI.Circle(row, 7)
    row.status:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
    row.name = UI.Text(row, "", 13, "medium")
    if not twoLines then
        row.name:SetPoint("LEFT", row.status, "RIGHT", 8, 0)
        return
    end
    row.name:SetPoint("BOTTOMLEFT", row.status, "RIGHT", 8, 1)
    row.detail = UI.Text(row, "", 11, "regular", C.muted)
    row.detail:SetPoint("TOPLEFT", row.status, "RIGHT", 8, -3)
end

function Widgets.SetMember(row, m)
    UI.SetClassIcon(row.icon, m.class)
    row.status:SetVertexColor(unpack(m.online and C.good or C.faint))
    row.name:SetText(styx.ColoredName(m.name, m.class))
end

function Widgets.Bar(parent, width)
    local bar = parent:CreateTexture(nil, "ARTWORK")
    bar:SetColorTexture(unpack(C.track))
    bar:SetSize(width, 3)
    bar.width = width
    bar.fill = parent:CreateTexture(nil, "OVERLAY")
    bar.fill:SetColorTexture(unpack(C.accent))
    bar.fill:SetHeight(3)
    bar.fill:SetPoint("LEFT", bar, "LEFT")
    return bar
end

function Widgets.SetBar(bar, value, max)
    local ratio = (max and max > 0) and math.min(1, (value or 0) / max) or 0
    bar.fill:SetShown(ratio > 0)
    bar.fill:SetWidth(math.max(1, bar.width * ratio))
end

function Widgets.WhisperButton(row)
    local button = UI.Button(row, L["Whisper"], nil, function() Widgets.Whisper(row.item.name) end, 72, 24)
    button:SetPoint("RIGHT", -10, 0)
    return button
end

function Widgets.SetWhisper(button, m)
    button:SetShown(m.name ~= ns.MyName())
    button:SetEnabled(m.online)
end

function Widgets.Whisper(name)
    local member = styx.Guild:Get(name)
    local send = (ChatFrameUtil and ChatFrameUtil.SendTell) or ChatFrame_SendTell
    if send then send(member and member.full or name, DEFAULT_CHAT_FRAME) end
end

function Widgets.TrackCheckbox(parent, text, get, set)
    local checkbox = UI.Checkbox(parent, text, get, set)
    checkbox:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L["Shows the materials in your objective tracker with how many you have, for one craft."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    checkbox:HookScript("OnLeave", function() GameTooltip:Hide() end)
    return checkbox
end

function Widgets.Share()
    if ns.Sync:ShareNow() then
        styx:Print(L["Shared your professions with the guild."])
    else
        styx:Print(L["You just shared, try again in a few seconds."])
    end
end
