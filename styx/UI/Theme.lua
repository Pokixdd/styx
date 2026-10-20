local styx = styx

local UI = {}
styx.UI = UI

UI.colors = {
    window      = { 0.078, 0.086, 0.102, 0.98 },
    sidebar     = { 0.098, 0.106, 0.125, 1 },
    panel       = { 0.114, 0.125, 0.149, 1 },
    panelHover  = { 0.145, 0.157, 0.188, 1 },
    input       = { 0.09, 0.098, 0.118, 1 },
    border      = { 0.176, 0.192, 0.227, 1 },
    track       = { 0.24, 0.255, 0.29, 1 },
    text        = { 0.92, 0.93, 0.945, 1 },
    muted       = { 0.6, 0.63, 0.68, 1 },
    faint       = { 0.4, 0.42, 0.46, 1 },
    accent      = { 0.184, 0.482, 1, 1 },
    accentHover = { 0.29, 0.56, 1, 1 },
    accentSoft  = { 0.184, 0.482, 1, 0.14 },
    white       = { 1, 1, 1, 1 },
    good        = { 0.29, 0.87, 0.5, 1 },
    bad         = { 0.95, 0.36, 0.36, 1 },
    warn        = { 1, 0.76, 0.28, 1 },
}

UI.fonts = {
    regular  = styx.media .. "Fonts\\Poppins-Regular.ttf",
    medium   = styx.media .. "Fonts\\Poppins-Medium.ttf",
    semibold = styx.media .. "Fonts\\Poppins-SemiBold.ttf",
}

UI.CIRCLE = styx.media .. "Circle.tga"
UI.LOGO = styx.media .. "Logo.tga"
UI.LOGO_SMALL = styx.media .. "LogoSmall.tga"

function UI.Font(fontString, size, weight, color)
    fontString:SetFont(UI.fonts[weight or "regular"], size or 13, "")
    fontString:SetShadowOffset(0, 0)
    if color then fontString:SetTextColor(unpack(color)) end
end

function UI.Text(parent, text, size, weight, color, layer)
    local fontString = parent:CreateFontString(nil, layer or "OVERLAY")
    UI.Font(fontString, size, weight, color or UI.colors.text)
    fontString:SetJustifyH("LEFT")
    fontString:SetWordWrap(false)
    fontString:SetText(text or "")
    return fontString
end

local MESSAGE_PADDING = 24

-- Centered, wrapping text that stays inside its box (empty states). Vertically centered unless `top` is given.
function UI.Message(parent, text, top, size)
    local message = UI.Text(parent, text, size or 13, "regular", UI.colors.muted)
    message:SetWordWrap(true)
    message:SetJustifyH("CENTER")
    if top then
        message:SetPoint("TOPLEFT", MESSAGE_PADDING, -top)
        message:SetPoint("TOPRIGHT", -MESSAGE_PADDING, -top)
    else
        message:SetPoint("LEFT", MESSAGE_PADDING, 0)
        message:SetPoint("RIGHT", -MESSAGE_PADDING, 0)
    end
    return message
end

function UI.Fill(frame, color, layer)
    local texture = frame:CreateTexture(nil, layer or "BACKGROUND")
    texture:SetAllPoints()
    texture:SetColorTexture(unpack(color))
    return texture
end

function UI.Border(frame, color)
    local edges = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local edge = frame:CreateTexture(nil, "BORDER")
        edge:SetColorTexture(unpack(color or UI.colors.border))
        if side == "TOP" or side == "BOTTOM" then
            edge:SetPoint(side .. "LEFT")
            edge:SetPoint(side .. "RIGHT")
            PixelUtil.SetHeight(edge, 1)
        else
            edge:SetPoint("TOP" .. side)
            edge:SetPoint("BOTTOM" .. side)
            PixelUtil.SetWidth(edge, 1)
        end
        edges[#edges + 1] = edge
    end
    frame.borderEdges = edges
    return edges
end

function UI.SetBorderColor(frame, color)
    for _, edge in ipairs(frame.borderEdges or {}) do edge:SetColorTexture(unpack(color)) end
end

function UI.Panel(parent, color, borderColor)
    local frame = CreateFrame("Frame", nil, parent)
    frame.bg = UI.Fill(frame, color or UI.colors.panel)
    UI.Border(frame, borderColor)
    return frame
end

function UI.Icon(parent, name, size, color, layer)
    local texture = parent:CreateTexture(nil, layer or "ARTWORK")
    texture:SetTexture(styx.media .. "Icons\\" .. name .. ".tga")
    texture:SetSize(size, size)
    texture:SetVertexColor(unpack(color or UI.colors.muted))
    return texture
end

function UI.Circle(parent, size, color, layer)
    local texture = parent:CreateTexture(nil, layer or "ARTWORK")
    texture:SetTexture(UI.CIRCLE)
    texture:SetSize(size, size)
    texture:SetVertexColor(unpack(color or UI.colors.white))
    return texture
end

function UI.ClassIcon(parent, class, size)
    local texture = parent:CreateTexture(nil, "ARTWORK")
    texture:SetSize(size, size)
    UI.SetClassIcon(texture, class)
    return texture
end

function UI.SetClassIcon(texture, class)
    local coords = class and CLASS_ICON_TCOORDS[class]
    if coords then
        texture:SetTexture("Interface\\Glues\\CharacterCreate\\UI-CharacterCreate-Classes")
        texture:SetTexCoord(unpack(coords))
    else
        texture:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
        texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
end
