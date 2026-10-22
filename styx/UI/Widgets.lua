local styx = styx
local UI = styx.UI
local C = UI.colors

local ROW_HEIGHT       = 44
local ROW_PADDING      = 12
local DESCRIPTION_GAP  = 3
local CONTROL_GAP      = 24
local HEADER_HEIGHT    = 36
local SPACE_HEIGHT     = 12
local MENU_ROW_HEIGHT  = 24
local MENU_MAX_ROWS    = 12
local SCROLL_STEP      = 40

----------------------------------------------------------------------------------------------------
-- Buttons
----------------------------------------------------------------------------------------------------
function UI.Button(parent, text, style, onClick, width, height)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width or 120, height or 32)
    local primary = style == "primary"
    local normal, hover = primary and C.accent or C.panel, primary and C.accentHover or C.panelHover
    button.bg = UI.Fill(button, normal)
    if not primary then UI.Border(button) end
    button.label = UI.Text(button, text, 13, "medium", primary and C.white or C.text)
    button.label:SetPoint("CENTER")
    button:SetScript("OnEnter", function(self) if self:IsEnabled() then self.bg:SetColorTexture(unpack(hover)) end end)
    button:SetScript("OnLeave", function(self) self.bg:SetColorTexture(unpack(normal)) end)
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    button:SetScript("OnDisable", function(self) self:SetAlpha(0.4) end)
    function button:SetLabel(value) self.label:SetText(value) end
    return button
end

function UI.IconButton(parent, icon, size, onClick, tooltip)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(size + 12, size + 12)
    button.icon = UI.Icon(button, icon, size, C.muted)
    button.icon:SetPoint("CENTER")
    button:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(unpack(C.text))
        if tooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tooltip)
            GameTooltip:Show()
        end
    end)
    button:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(unpack(C.muted))
        GameTooltip:Hide()
    end)
    button:SetScript("OnClick", onClick)
    return button
end

----------------------------------------------------------------------------------------------------
-- Chip: compact on/off button for toolbars (lit when on)
----------------------------------------------------------------------------------------------------
function UI.Chip(parent, text, get, set)
    local chip = CreateFrame("Button", nil, parent)
    chip.bg = UI.Fill(chip, C.panel)
    UI.Border(chip)
    chip.label = UI.Text(chip, text, 12, "medium", C.muted)
    chip.label:SetPoint("CENTER")
    chip:SetSize(math.max(56, chip.label:GetStringWidth() + 24), 26)

    function chip:Refresh()
        local on = get() and true or false
        self.bg:SetColorTexture(unpack(on and C.accentSoft or C.panel))
        UI.SetBorderColor(self, on and C.accent or C.border)
        self.label:SetTextColor(unpack(on and C.text or C.muted))
    end
    chip:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
    end)
    chip:Refresh()
    return chip
end

----------------------------------------------------------------------------------------------------
-- Toggle switch
----------------------------------------------------------------------------------------------------
function UI.Toggle(parent, get, set)
    local toggle = CreateFrame("Button", nil, parent)
    toggle:SetSize(40, 22)
    local left, right = UI.Circle(toggle, 22, nil, "BACKGROUND"), UI.Circle(toggle, 22, nil, "BACKGROUND")
    left:SetPoint("LEFT")
    right:SetPoint("RIGHT")
    local middle = toggle:CreateTexture(nil, "BACKGROUND")
    middle:SetPoint("TOPLEFT", 11, 0)
    middle:SetPoint("BOTTOMRIGHT", -11, 0)
    local knob = UI.Circle(toggle, 16, C.white)
    local check = UI.Icon(toggle, "check", 12, C.white)
    check:SetPoint("LEFT", 7, 0)

    function toggle:Refresh()
        local on = get() and true or false
        local color = on and C.accent or C.track
        left:SetVertexColor(unpack(color))
        right:SetVertexColor(unpack(color))
        middle:SetColorTexture(unpack(color))
        knob:ClearAllPoints()
        knob:SetPoint(on and "RIGHT" or "LEFT", on and -3 or 3, 0)
        check:SetShown(on)
    end
    toggle:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
    end)
    toggle:Refresh()
    return toggle
end

----------------------------------------------------------------------------------------------------
-- Checkbox with its label (both clickable)
----------------------------------------------------------------------------------------------------
function UI.Checkbox(parent, text, get, set)
    local checkbox = CreateFrame("Button", nil, parent)
    checkbox.box = UI.Panel(checkbox, C.input)
    checkbox.box:SetSize(18, 18)
    checkbox.box:SetPoint("LEFT")
    checkbox.check = UI.Icon(checkbox.box, "check", 14, C.white)
    checkbox.check:SetPoint("CENTER")
    checkbox.label = UI.Text(checkbox, text, 13, "medium", C.text)
    checkbox.label:SetPoint("LEFT", checkbox.box, "RIGHT", 10, 0)
    checkbox:SetSize(checkbox.label:GetStringWidth() + 28, 22)

    function checkbox:Refresh()
        local on = get() and true or false
        self.box.bg:SetColorTexture(unpack(on and C.accent or C.input))
        UI.SetBorderColor(self.box, on and C.accent or C.border)
        self.check:SetShown(on)
    end
    checkbox:SetScript("OnClick", function(self)
        set(not get())
        self:Refresh()
    end)
    checkbox:SetScript("OnEnter", function(self) UI.SetBorderColor(self.box, C.accent) end)
    checkbox:SetScript("OnLeave", function(self) self:Refresh() end)
    checkbox:Refresh()
    return checkbox
end

----------------------------------------------------------------------------------------------------
-- Text input (also used as search box)
----------------------------------------------------------------------------------------------------
function UI.Input(parent, placeholder, onChange, width, height, icon)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetSize(width or 200, height or 28)
    box:SetAutoFocus(false)
    UI.Fill(box, C.input)
    UI.Border(box)
    box:SetFont(UI.fonts.regular, 13, "")
    box:SetTextColor(unpack(C.text))
    box:SetTextInsets(icon and 30 or 10, 8, 0, 0)
    if icon then
        box.icon = UI.Icon(box, icon, 14, C.muted)
        box.icon:SetPoint("LEFT", 10, 0)
    end
    box.placeholder = UI.Text(box, placeholder or "", 13, "regular", C.faint)
    box.placeholder:SetPoint("LEFT", icon and 30 or 10, 0)
    box:SetScript("OnTextChanged", function(self, userInput)
        self.placeholder:SetShown(self:GetText() == "")
        if onChange then onChange(self:GetText(), userInput) end
    end)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:SetScript("OnEditFocusGained", function(self) UI.SetBorderColor(self, C.accent) end)
    box:SetScript("OnEditFocusLost", function(self) UI.SetBorderColor(self, C.border) end)
    return box
end

----------------------------------------------------------------------------------------------------
-- Slider with value box
----------------------------------------------------------------------------------------------------
function UI.Slider(parent, minValue, maxValue, step, get, set, width, format)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width or 240, 24)
    local slider = CreateFrame("Slider", nil, holder)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(minValue, maxValue)
    slider:SetValueStep(step)
    slider:SetObeyStepOnDrag(true)
    slider:SetPoint("LEFT")
    slider:SetPoint("RIGHT", -66, 0)
    slider:SetHeight(16)
    slider:SetHitRectInsets(0, 0, -6, -6)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetColorTexture(unpack(C.track))
    track:SetHeight(4)
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    slider:SetThumbTexture(UI.CIRCLE)
    local thumb = slider:GetThumbTexture()
    thumb:SetSize(14, 14)
    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetColorTexture(unpack(C.accent))
    fill:SetHeight(4)
    fill:SetPoint("LEFT")
    fill:SetPoint("RIGHT", thumb, "CENTER")

    local function show(value)
        return format and format(value) or tostring(value)
    end
    local box = UI.Input(holder, nil, nil, 56, 24)
    box:SetPoint("RIGHT")
    box:SetJustifyH("CENTER")
    box:SetTextInsets(4, 4, 0, 0)
    box:SetScript("OnEnterPressed", function(self)
        local value = tonumber((self:GetText():gsub("[^%d%.%-]", "")))
        if value then
            value = math.min(maxValue, math.max(minValue, value))
            set(value)
        end
        self:ClearFocus()
        holder:Refresh()
    end)

    slider:SetScript("OnValueChanged", function(_, value, userInput)
        value = math.floor(value / step + 0.5) * step
        if userInput then set(value) end
        box:SetText(show(value))
    end)

    function holder:Refresh()
        slider:SetValue(get())
        box:SetText(show(get()))
    end
    holder:Refresh()
    return holder
end

----------------------------------------------------------------------------------------------------
-- Dropdown menu (one shared popup list)
----------------------------------------------------------------------------------------------------
local menu, blocker

local function close_menu()
    if menu then menu:Hide() end
    if blocker then blocker:Hide() end
end

local function build_menu()
    blocker = CreateFrame("Button", nil, UIParent)
    blocker:SetAllPoints(UIParent)
    blocker:SetFrameStrata("FULLSCREEN")
    blocker:SetScript("OnClick", close_menu)
    blocker:Hide()
    menu = UI.Panel(UIParent, C.panel)
    menu:SetFrameStrata("FULLSCREEN_DIALOG")
    menu:EnableMouseWheel(true)
    menu.rows, menu.offset = {}, 0
    menu:Hide()
end

local function render_menu()
    for i, row in ipairs(menu.rows) do
        local option = menu.options[menu.offset + i]
        row:SetShown(option ~= nil)
        if option then
            row.option = option
            row.label:SetText(option.text)
            row.label:SetTextColor(unpack(option.value == menu.current and C.accent or C.text))
        end
    end
end

function UI.OpenMenu(anchor, options, current, onPick)
    if not menu then build_menu() end
    menu.options, menu.current, menu.offset = options, current, 0
    local visible = math.min(#options, MENU_MAX_ROWS)
    for i = #menu.rows + 1, visible do
        local row = CreateFrame("Button", nil, menu)
        row:SetHeight(MENU_ROW_HEIGHT)
        row:SetPoint("TOPLEFT", 1, -1 - (i - 1) * MENU_ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", -1, -1 - (i - 1) * MENU_ROW_HEIGHT)
        row.hover = UI.Fill(row, C.panelHover)
        row.hover:Hide()
        row.label = UI.Text(row, "", 13)
        row.label:SetPoint("LEFT", 10, 0)
        row.label:SetPoint("RIGHT", -10, 0)
        row:SetScript("OnEnter", function(self) self.hover:Show() end)
        row:SetScript("OnLeave", function(self) self.hover:Hide() end)
        row:SetScript("OnClick", function(self)
            close_menu()
            menu.pick(self.option.value)
        end)
        menu.rows[i] = row
    end
    for i = visible + 1, #menu.rows do menu.rows[i]:Hide() end
    menu.pick = onPick
    menu:SetScript("OnMouseWheel", function(_, delta)
        menu.offset = math.max(0, math.min(#options - visible, menu.offset - delta))
        render_menu()
    end)
    menu:SetSize(math.max(anchor:GetWidth(), 140), visible * MENU_ROW_HEIGHT + 2)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    menu:SetClampedToScreen(true)
    render_menu()
    blocker:Show()
    menu:Show()
end

function UI.Dropdown(parent, options, get, set, width)
    local dropdown = CreateFrame("Button", nil, parent)
    dropdown:SetSize(width or 200, 28)
    dropdown.bg = UI.Fill(dropdown, C.input)
    UI.Border(dropdown)
    dropdown.text = UI.Text(dropdown, "", 13)
    dropdown.text:SetPoint("LEFT", 10, 0)
    dropdown.text:SetPoint("RIGHT", -28, 0)
    local arrow = UI.Icon(dropdown, "chevron-down", 14, C.muted)
    arrow:SetPoint("RIGHT", -9, 0)

    local function list()
        return type(options) == "function" and options() or options
    end
    function dropdown:Refresh()
        local value = get()
        self.text:SetText("")
        for _, option in ipairs(list()) do
            if option.value == value then self.text:SetText(option.text) end
        end
    end
    dropdown:SetScript("OnClick", function(self)
        UI.OpenMenu(self, list(), get(), function(value)
            set(value)
            self:Refresh()
        end)
    end)
    dropdown:SetScript("OnEnter", function(self) self.bg:SetColorTexture(unpack(C.panelHover)) end)
    dropdown:SetScript("OnLeave", function(self) self.bg:SetColorTexture(unpack(C.input)) end)
    dropdown:Refresh()
    return dropdown
end

----------------------------------------------------------------------------------------------------
-- Tabs
----------------------------------------------------------------------------------------------------
function UI.Tabs(parent, tabs, onSelect)
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(32)
    bar.buttons = {}
    local previous
    for _, tab in ipairs(tabs) do
        local button = CreateFrame("Button", nil, bar)
        button.key = tab.key
        button.bg = UI.Fill(button, C.panel)
        UI.Border(button)
        button.dot = UI.Circle(button, 5, C.accent)
        button.dot:SetPoint("LEFT", 12, 0)
        button.label = UI.Text(button, tab.text, 13, "medium", C.muted)
        button.label:SetPoint("LEFT", 24, 0)
        button:SetSize(math.max(80, button.label:GetStringWidth() + 40), 32)
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", -1, 0)
        else
            button:SetPoint("LEFT")
        end
        button:SetScript("OnClick", function() bar:Select(tab.key) end)
        button:SetScript("OnEnter", function(self) if bar.selected ~= self.key then self.label:SetTextColor(unpack(C.text)) end end)
        button:SetScript("OnLeave", function(self) if bar.selected ~= self.key then self.label:SetTextColor(unpack(C.muted)) end end)
        bar.buttons[#bar.buttons + 1] = button
        previous = button
    end
    local width = 0
    for _, button in ipairs(bar.buttons) do width = width + button:GetWidth() - 1 end
    bar:SetWidth(width + 1)

    function bar:Select(key)
        self.selected = key
        for _, button in ipairs(self.buttons) do
            local active = button.key == key
            button.dot:SetShown(active)
            button.label:SetTextColor(unpack(active and C.text or C.muted))
            button.bg:SetColorTexture(unpack(active and C.accentSoft or C.panel))
            UI.SetBorderColor(button, active and C.accent or C.border)
            button:SetFrameLevel(bar:GetFrameLevel() + (active and 2 or 1))
        end
        if onSelect then onSelect(key) end
    end
    return bar
end

----------------------------------------------------------------------------------------------------
-- Scroll area: sf.content is the scroll child; its width follows the frame.
----------------------------------------------------------------------------------------------------
function UI.Scroll(parent)
    local scroll = CreateFrame("ScrollFrame", nil, parent)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(1, 1)
    scroll:SetScrollChild(content)
    scroll.content = content
    scroll:EnableMouseWheel(true)

    local thumb = scroll:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(unpack(C.faint))
    thumb:SetWidth(4)

    local function update()
        local range, height = scroll:GetVerticalScrollRange(), scroll:GetHeight()
        thumb:SetShown(range > 0)
        if range > 0 then
            local size = math.max(24, height * height / (height + range))
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", 0, -(height - size) * scroll:GetVerticalScroll() / range)
        end
    end
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local value = self:GetVerticalScroll() - delta * SCROLL_STEP
        self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), value)))
        update()
    end)
    scroll:SetScript("OnScrollRangeChanged", update)
    scroll:SetScript("OnSizeChanged", function(self, width)
        content:SetWidth(width - 10)
        update()
    end)
    function scroll:ResetScroll()
        self:SetVerticalScroll(0)
        update()
    end
    return scroll
end

----------------------------------------------------------------------------------------------------
-- Virtual list: only visible rows exist. createRow(list) -> row, updateRow(row, item, index).
----------------------------------------------------------------------------------------------------
function UI.List(parent, rowHeight, createRow, updateRow)
    local list = CreateFrame("Frame", nil, parent)
    list.rows, list.data, list.offset = {}, {}, 0
    list:EnableMouseWheel(true)
    list:SetClipsChildren(true)

    local thumb = list:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(unpack(C.faint))
    thumb:SetWidth(4)

    local function visible()
        return math.max(1, math.floor(list:GetHeight() / rowHeight))
    end

    function list:Refresh()
        local count = visible()
        local maxOffset = math.max(0, #self.data - count)
        self.offset = math.min(self.offset, maxOffset)
        for i = 1, count do
            local row = self.rows[i]
            if not row then
                row = createRow(self)
                row:SetHeight(rowHeight)
                row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
                row:SetPoint("TOPRIGHT", -8, -(i - 1) * rowHeight)
                self.rows[i] = row
            end
            local item = self.data[self.offset + i]
            row:SetShown(item ~= nil)
            if item then updateRow(row, item, self.offset + i) end
        end
        for i = count + 1, #self.rows do self.rows[i]:Hide() end
        thumb:SetShown(maxOffset > 0)
        if maxOffset > 0 then
            local height = self:GetHeight()
            local size = math.max(24, height * count / #self.data)
            thumb:SetHeight(size)
            thumb:ClearAllPoints()
            thumb:SetPoint("TOPRIGHT", 0, -(height - size) * self.offset / maxOffset)
        end
    end

    function list:SetData(data)
        self.data = data
        self:Refresh()
    end

    list:SetScript("OnMouseWheel", function(self, delta)
        self.offset = math.max(0, self.offset - delta * 3)
        self:Refresh()
    end)
    list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
    return list
end

----------------------------------------------------------------------------------------------------
-- Settings rows: label (+ wrapping description) left, control right, separated by lines.
-- Rows take their height from their text and re-flow when the width changes.
----------------------------------------------------------------------------------------------------
function UI.SettingsList(parent)
    local settings = { parent = parent, rows = {}, controls = {} }

    local function row_height(row)
        if row.fixedHeight then return row.fixedHeight end
        local height = row.label:GetStringHeight()
        if row.description then height = height + DESCRIPTION_GAP + row.description:GetStringHeight() end
        return math.max(ROW_HEIGHT, height + 2 * ROW_PADDING)
    end

    function settings:Layout()
        local y = 0
        for _, row in ipairs(self.rows) do
            local height = row_height(row)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            row:SetHeight(height)
            y = y + height
        end
        parent:SetHeight(math.max(1, y))
    end

    local layoutQueued = false
    parent:HookScript("OnSizeChanged", function()
        if layoutQueued then return end
        layoutQueued = true
        C_Timer.After(0, function()
            layoutQueued = false
            settings:Layout()
        end)
    end)

    local function add_row(row, fixedHeight)
        row.fixedHeight = fixedHeight
        settings.rows[#settings.rows + 1] = row
        settings:Layout()
        return row
    end

    local function labeled_row(label, description)
        local row = CreateFrame("Frame", nil, parent)
        row.label = UI.Text(row, label, 14, "medium")
        row.label:SetPoint("TOPLEFT", 4, -ROW_PADDING)
        if description then
            row.description = UI.Text(row, description, 12, "regular", C.muted)
            row.description:SetPoint("TOPLEFT", row.label, "BOTTOMLEFT", 0, -DESCRIPTION_GAP)
            row.description:SetPoint("TOPRIGHT", row.label, "BOTTOMRIGHT", 0, -DESCRIPTION_GAP)
            row.description:SetWordWrap(true)
        end
        local line = row:CreateTexture(nil, "BORDER")
        line:SetColorTexture(unpack(C.border))
        line:SetPoint("BOTTOMLEFT")
        line:SetPoint("BOTTOMRIGHT")
        PixelUtil.SetHeight(line, 1)
        return row
    end

    local function place(row, control)
        control:SetParent(row)
        control:SetPoint("RIGHT", row, "RIGHT", -4, 0)
        row.label:SetPoint("TOPRIGHT", row, "TOPRIGHT", -(control:GetWidth() + CONTROL_GAP + 4), -ROW_PADDING)
        settings.controls[#settings.controls + 1] = control
        add_row(row)
        return control
    end

    function settings:Header(text)
        local row = CreateFrame("Frame", nil, parent)
        row.label = UI.Text(row, text:upper(), 11, "semibold", C.accent)
        row.label:SetPoint("BOTTOMLEFT", 4, 8)
        return add_row(row, HEADER_HEIGHT)
    end

    function settings:Toggle(label, get, set, description)
        return place(labeled_row(label, description), UI.Toggle(parent, get, set))
    end

    function settings:Slider(label, minValue, maxValue, step, get, set, format, description)
        return place(labeled_row(label, description), UI.Slider(parent, minValue, maxValue, step, get, set, 260, format))
    end

    function settings:Dropdown(label, options, get, set, description)
        return place(labeled_row(label, description), UI.Dropdown(parent, options, get, set, 220))
    end

    function settings:Button(label, text, onClick, description, style)
        return place(labeled_row(label, description), UI.Button(parent, text, style, onClick, 140, 28))
    end

    function settings:Space(height)
        add_row(CreateFrame("Frame", nil, parent), height or SPACE_HEIGHT)
    end

    function settings:Refresh()
        for _, control in ipairs(self.controls) do
            if control.Refresh then control:Refresh() end
        end
    end
    return settings
end
