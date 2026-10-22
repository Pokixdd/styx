local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local Inspect = styx.Inspect

local WIDTH             = 420
local PAD               = 16
local HEADER_HEIGHT     = 80
local HEADER_TEXT_WIDTH = 184
local FOOTER_HEIGHT     = 34
local SECTION_GAP       = 14
local SLOT_SIZE         = 38
local SLOT_GAP          = 6
local LEVEL_GAP         = 8
local MODEL_MARGIN      = 40
local WEAPON_STEP       = 90
local CLASS_ART_SIZE    = 88
local EMPTY_ALPHA       = 0.5
local SPIN_SPEED        = 5
local ROTATE_SPEED      = 0.012
local ITEM_RENDER_DELAY = 0.2
local FEMALE            = 3
local SEPARATOR         = "  ·  "
local PENDING_TEXT      = {
    unit = L["Inspecting %s..."],
    styx = L["Asking %s for their gear..."],
    guild = L["Asking the guild for %s's latest gear..."],
}

local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemLevel       = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local GetItemQuality     = C_Item and C_Item.GetItemQualityByID
local GetQualityColor    = (C_Item and C_Item.GetItemQualityColor) or GetItemQualityColor
local FALLBACK_ICON      = QUESTION_MARK_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"

local frame

local function set_icon(texture, name, color)
    texture:SetTexture(styx.media .. "Icons\\" .. name .. ".tga")
    texture:SetVertexColor(unpack(color))
end

local function join(separator, ...)
    local parts = {}
    for i = 1, select("#", ...) do
        local part = select(i, ...)
        if type(part) == "string" and part ~= "" then parts[#parts + 1] = part end
    end
    return table.concat(parts, separator)
end

----------------------------------------------------------------------------------------------------
-- Slots
----------------------------------------------------------------------------------------------------
local function quality_color(link)
    local quality = GetItemQuality and GetItemQuality(link)
    if quality and GetQualityColor then
        local r, g, b = GetQualityColor(quality)
        if r then return { r, g, b, 1 } end
    end
end

local function show_tooltip(button)
    GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
    if button.link then
        GameTooltip:SetHyperlink(button.link)
    else
        GameTooltip:SetText(button.slot.label)
    end
    GameTooltip:Show()
end

local function hide_tooltip()
    GameTooltip:Hide()
end

local function click_slot(button)
    if button.link and HandleModifiedItemClick then HandleModifiedItemClick(button.link) end
end

local function create_slot(parent, slot)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(SLOT_SIZE, SLOT_SIZE)
    button.slot = slot
    UI.Fill(button, C.input)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetPoint("TOPLEFT", 1, -1)
    button.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    UI.Border(button)
    button.level = UI.Text(button, "", 12, "semibold")
    if slot.column == "right" then
        button.level:SetPoint("RIGHT", button, "LEFT", -LEVEL_GAP, 0)
    else
        button.level:SetPoint("LEFT", button, "RIGHT", LEVEL_GAP, 0)
    end
    button:SetScript("OnEnter", show_tooltip)
    button:SetScript("OnLeave", hide_tooltip)
    button:SetScript("OnClick", click_slot)
    return button
end

local function paint_slot(button, link)
    button.link = link
    if not link then
        button.icon:SetTexture(button.slot.texture)
        button.icon:SetAlpha(EMPTY_ALPHA)
        UI.SetBorderColor(button, C.border)
        button.level:SetText("")
        return
    end
    local _, _, _, _, icon = GetItemInfoInstant(link)
    local color = quality_color(link)
    local level = not button.slot.cosmetic and GetItemLevel and GetItemLevel(link)
    button.icon:SetTexture(icon or FALLBACK_ICON)
    button.icon:SetAlpha(1)
    UI.SetBorderColor(button, color or C.border)
    button.level:SetText(level and tostring(level) or "")
    button.level:SetTextColor(unpack(color or C.text))
end

local function group_slots()
    local groups = { left = {}, right = {}, bottom = {} }
    for _, slot in ipairs(Inspect.slots) do
        local group = groups[slot.column]
        group[#group + 1] = slot
    end
    return groups
end

local function place_slot(button, column, index, top, columnHeight, count)
    if column == "left" then
        button:SetPoint("TOPLEFT", PAD, -(top + (index - 1) * (SLOT_SIZE + SLOT_GAP)))
    elseif column == "right" then
        button:SetPoint("TOPRIGHT", -PAD, -(top + (index - 1) * (SLOT_SIZE + SLOT_GAP)))
    else
        local first = (WIDTH - (count - 1) * WEAPON_STEP - SLOT_SIZE) / 2
        button:SetPoint("TOPLEFT", first + (index - 1) * WEAPON_STEP, -(top + columnHeight + SECTION_GAP))
    end
end

local function build_slots(f, top)
    local groups = group_slots()
    local rows = math.max(#groups.left, #groups.right)
    local columnHeight = rows * SLOT_SIZE + (rows - 1) * SLOT_GAP
    f.slots = {}
    for column, slots in pairs(groups) do
        for index, slot in ipairs(slots) do
            local button = create_slot(f, slot)
            place_slot(button, column, index, top, columnHeight, #slots)
            f.slots[slot.id] = button
        end
    end
    local bottom = top + columnHeight + (#groups.bottom > 0 and SECTION_GAP + SLOT_SIZE or 0)
    return bottom, columnHeight
end

----------------------------------------------------------------------------------------------------
-- Model or class art
----------------------------------------------------------------------------------------------------
local function rotate_model(model)
    if not model.dragX then return end
    local x = GetCursorPosition()
    model.facing = model.facing + (x - model.dragX) * ROTATE_SPEED
    model.dragX = x
    model:SetFacing(model.facing)
end

local function create_model(area)
    local model = CreateFrame("PlayerModel", nil, area)
    model:SetPoint("TOPLEFT", 1, -1)
    model:SetPoint("BOTTOMRIGHT", -1, 1)
    model.facing = 0
    model:EnableMouse(true)
    model:SetScript("OnMouseDown", function(self) self.dragX = GetCursorPosition() end)
    model:SetScript("OnMouseUp", function(self) self.dragX = nil end)
    model:SetScript("OnHide", function(self) self.dragX = nil end)
    model:SetScript("OnUpdate", rotate_model)
    return model
end

local function create_art(area)
    local art = CreateFrame("Frame", nil, area)
    art:SetAllPoints()
    art.icon = UI.ClassIcon(art, nil, CLASS_ART_SIZE)
    art.icon:SetPoint("CENTER", 0, 14)
    art.name = UI.Text(art, "", 15, "semibold")
    art.name:SetPoint("TOP", art.icon, "BOTTOM", 0, -12)
    return art
end

local function build_figure(f, top, height)
    local area = UI.Panel(f, C.input)
    area:SetPoint("TOPLEFT", PAD + SLOT_SIZE + MODEL_MARGIN, -top)
    area:SetPoint("TOPRIGHT", -(PAD + SLOT_SIZE + MODEL_MARGIN), -top)
    area:SetHeight(height)
    f.model = create_model(area)
    f.art = create_art(area)
end

local function draw_model(model, unit)
    model:Show()
    model.facing = 0
    model:SetFacing(0)
    if not unit then return false end
    local drawn = model:SetUnit(unit)
    if drawn ~= nil then return drawn and true or false end
    local visible = UnitIsVisible and UnitIsVisible(unit)
    return not styx.IsSecret(visible) and visible and true or false
end

local function show_figure(f, unit)
    local drawn = draw_model(f.model, unit)
    if not drawn then f.model:ClearModel() end
    f.model:SetShown(drawn)
    f.art:SetShown(not drawn)
end

----------------------------------------------------------------------------------------------------
-- Header and footer
----------------------------------------------------------------------------------------------------
local function build_header(f)
    f.classIcon = UI.ClassIcon(f, nil, 40)
    f.classIcon:SetPoint("TOPLEFT", PAD, -PAD)
    local close = UI.IconButton(f, "x", 16, function() f:Hide() end, L["Close"])
    close:SetPoint("TOPRIGHT", -8, -8)
    local refresh = UI.IconButton(f, "refresh-cw", 14, function() Inspect:Request(f.player) end, L["Refresh"])
    refresh:SetPoint("RIGHT", close, "LEFT")

    f.itemLevel = UI.Text(f, "", 20, "semibold")
    f.itemLevel:SetPoint("TOPRIGHT", refresh, "TOPLEFT", -6, -2)
    f.itemLevelLabel = UI.Text(f, L["item level"], 11, "regular", C.muted)
    f.itemLevelLabel:SetPoint("TOPRIGHT", f.itemLevel, "BOTTOMRIGHT", 0, -1)
    f.stamp = UI.Text(f, "", 11, "regular", C.faint)
    f.stamp:SetPoint("TOPRIGHT", f.itemLevelLabel, "BOTTOMRIGHT", 0, -2)

    f.title = UI.Text(f, "", 17, "semibold")
    f.title:SetPoint("TOPLEFT", f.classIcon, "TOPRIGHT", 12, 2)
    f.title:SetWidth(HEADER_TEXT_WIDTH)
    f.info = UI.Text(f, "", 12, "regular", C.muted)
    f.info:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -3)
    f.info:SetWidth(HEADER_TEXT_WIDTH)
    f.extra = UI.Text(f, "", 12, "regular", C.faint)
    f.extra:SetPoint("TOPLEFT", f.info, "BOTTOMLEFT", 0, -2)
    f.extra:SetWidth(HEADER_TEXT_WIDTH)

    local line = f:CreateTexture(nil, "BORDER")
    line:SetColorTexture(unpack(C.border))
    line:SetPoint("TOPLEFT", 0, -HEADER_HEIGHT)
    line:SetPoint("TOPRIGHT", 0, -HEADER_HEIGHT)
    PixelUtil.SetHeight(line, 1)
end

local function spin(f, elapsed)
    if not f.loading then return end
    f.spinAngle = (f.spinAngle or 0) - elapsed * SPIN_SPEED
    f.statusIcon:SetRotation(f.spinAngle)
end

local function build_footer(f)
    local footer = CreateFrame("Frame", nil, f)
    footer:SetPoint("BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT")
    footer:SetHeight(FOOTER_HEIGHT)
    local line = footer:CreateTexture(nil, "BORDER")
    line:SetColorTexture(unpack(C.border))
    line:SetPoint("TOPLEFT")
    line:SetPoint("TOPRIGHT")
    PixelUtil.SetHeight(line, 1)
    f.statusIcon = UI.Icon(footer, "info", 14, C.faint)
    f.statusIcon:SetPoint("LEFT", PAD, 0)
    f.status = UI.Text(footer, "", 12, "regular", C.muted)
    f.status:SetPoint("LEFT", f.statusIcon, "RIGHT", 8, 0)
    f.status:SetPoint("RIGHT", -PAD, 0)
    footer:SetScript("OnUpdate", function(_, elapsed) spin(f, elapsed) end)
end

----------------------------------------------------------------------------------------------------
-- Rendering
----------------------------------------------------------------------------------------------------
local function player_class(name, data)
    local member, user = styx.Guild:Get(name), styx.Guild.users[name]
    return (data and data.class) or (member and member.class) or (user and user.class)
end

local function class_name(class, data)
    local names = data.sex == FEMALE and LOCALIZED_CLASS_NAMES_FEMALE or LOCALIZED_CLASS_NAMES_MALE
    return (names and class and names[class]) or data.className
end

local function describe(name, data, class)
    local member, user = styx.Guild:Get(name), styx.Guild.users[name]
    local level = data.level or (member and member.level) or (user and user.level)
    local levelText = level and string.format(L["Level %s"], tostring(level))
    return join(" ", levelText, data.race, class_name(class, data))
end

local function details(name, data)
    local member, user = styx.Guild:Get(name), styx.Guild.users[name]
    return join(SEPARATOR, data.specName or (user and user.specName), data.rank or (member and member.rank))
end

local function render_status(f, name, data)
    local state, detail = Inspect:State(name)
    f.loading = state == "pending"
    f.statusIcon:SetRotation(0)
    if f.loading then
        set_icon(f.statusIcon, "refresh-cw", C.accent)
        f.status:SetText(string.format(PENDING_TEXT[detail] or PENDING_TEXT.styx, name))
        f.status:SetTextColor(unpack(C.muted))
    elseif state == "failed" then
        set_icon(f.statusIcon, "info", C.warn)
        f.status:SetText(detail)
        f.status:SetTextColor(unpack(C.warn))
    else
        set_icon(f.statusIcon, "info", C.faint)
        f.status:SetText(data and L["Shift-click an item to link it in chat."] or "")
        f.status:SetTextColor(unpack(C.faint))
    end
    f.statusIcon:SetShown(f.status:GetText() ~= "")
end

local function render()
    local f, name = frame, frame.player
    local data = Inspect:Get(name)
    local shown = data or {}
    local class = player_class(name, data)
    local colored = styx.ColoredName(name, class)
    f.title:SetText(colored)
    f.art.name:SetText(colored)
    UI.SetClassIcon(f.classIcon, class)
    UI.SetClassIcon(f.art.icon, class)
    f.info:SetText(describe(name, shown, class))
    f.extra:SetText(details(name, shown))
    local level = Inspect.FormatLevel(shown.ilvl)
    f.itemLevel:SetText(level or "")
    f.itemLevelLabel:SetShown(level ~= nil)
    f.stamp:SetText(Inspect.FormatStamp(shown.time) or "")
    local items = shown.items or {}
    for id, button in pairs(f.slots) do paint_slot(button, items[id]) end
    render_status(f, name, data)
end

local function render_soon()
    if frame.renderQueued then return end
    frame.renderQueued = true
    C_Timer.After(ITEM_RENDER_DELAY, function()
        frame.renderQueued = false
        if frame:IsShown() then render() end
    end)
end

----------------------------------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------------------------------
local function save_position(f)
    local point, _, relativePoint, x, y = f:GetPoint()
    local position = Inspect.db.window
    position.point, position.relativePoint, position.x, position.y = point, relativePoint, x, y
end

local function build()
    local position = Inspect.db.window
    frame = CreateFrame("Frame", "styxInspectFrame", UIParent)
    frame:SetPoint(position.point or "CENTER", UIParent, position.relativePoint or "CENTER", position.x or 0, position.y or 0)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        save_position(self)
    end)
    UI.Fill(frame, C.window)
    UI.Border(frame)
    tinsert(UISpecialFrames, "styxInspectFrame")

    build_header(frame)
    local top = HEADER_HEIGHT + SECTION_GAP
    local bottom, columnHeight = build_slots(frame, top)
    build_figure(frame, top, columnHeight)
    build_footer(frame)
    frame:SetSize(WIDTH, bottom + SECTION_GAP + FOOTER_HEIGHT)
    frame:SetScript("OnHide", function(self)
        self.loading = false
        self.model:ClearModel()
    end)
end

function Inspect:Open(name, unit)
    if not name then return end
    if not frame then build() end
    unit = unit or self:FindUnit(name)
    frame.player = name
    frame:SetScale(styx.db.scale)
    frame:Show()
    frame:Raise()
    show_figure(frame, unit)
    render()
    self:Request(name, unit)
end

function Inspect:OpenUnit(unit)
    local name = self.UnitShortName(unit)
    if not name then
        styx:Print(L["Target a player to inspect them."])
        return
    end
    self:Open(name, unit)
end

styx.RegisterCallback("styx_inspect.window", "INSPECT_UPDATED", function(_, name)
    if frame and frame:IsShown() and frame.player == name then render() end
end)

styx:On("GET_ITEM_INFO_RECEIVED", function()
    if frame and frame:IsShown() then render_soon() end
end)
