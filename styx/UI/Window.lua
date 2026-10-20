local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local SIDEBAR_WIDTH = 236
local TOPBAR_HEIGHT = 56
local NAV_HEIGHT    = 34
local SECTION_GAP   = 26
local BODY_GAP      = 24
local MIN_WIDTH, MIN_HEIGHT = 860, 540

local window
local built = {}
local navItems, navHeaders = {}, {}

local function save_geometry()
    local point, _, relativePoint, x, y = window:GetPoint()
    local geometry = styx.db.window
    geometry.point, geometry.relativePoint, geometry.x, geometry.y = point, relativePoint, x, y
    geometry.width, geometry.height = window:GetSize()
end

local function make_draggable(frame)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function() window:StartMoving() end)
    frame:SetScript("OnDragStop", function()
        window:StopMovingOrSizing()
        save_geometry()
    end)
end

----------------------------------------------------------------------------------------------------
-- Navigation
----------------------------------------------------------------------------------------------------
local function create_nav_item(parent, def)
    local item = CreateFrame("Button", nil, parent)
    item:SetHeight(NAV_HEIGHT)
    item.def = def
    item.hover = UI.Fill(item, { 1, 1, 1, 0.04 })
    item.hover:Hide()
    item.dot = UI.Circle(item, 5, C.accent)
    item.dot:SetPoint("LEFT", 10, 0)
    item.dot:Hide()
    item.icon = UI.Icon(item, def.icon or "circle-help", 18, C.muted)
    item.icon:SetPoint("LEFT", 24, 0)
    item.label = UI.Text(item, def.title, 14, "medium", C.text)
    item.label:SetPoint("LEFT", item.icon, "RIGHT", 12, 0)
    item:SetScript("OnEnter", function(self) self.hover:Show() end)
    item:SetScript("OnLeave", function(self) self.hover:Hide() end)
    item:SetScript("OnClick", function(self) styx:OpenPage(self.def.key) end)
    return item
end

local function highlight_nav()
    for _, item in ipairs(navItems) do
        local active = item.def.key == styx.db.lastPage
        item.dot:SetShown(active)
        item.icon:SetVertexColor(unpack(active and C.accent or C.muted))
        item.label:SetTextColor(unpack(active and C.accent or C.text))
    end
end

local function layout_nav(filter)
    filter = (filter or ""):lower()
    local y, footerY, section = 0, 0, false
    for _, header in pairs(navHeaders) do header:Hide() end
    for _, item in ipairs(navItems) do
        local def = item.def
        local match = filter == "" or def.title:lower():find(filter, 1, true) ~= nil
        item:SetShown(match)
        item:ClearAllPoints()
        if match and def.bottom then
            item:SetPoint("BOTTOMLEFT", window.footer, "BOTTOMLEFT", 0, footerY + 28)
            item:SetPoint("BOTTOMRIGHT", window.footer, "BOTTOMRIGHT", 0, footerY + 28)
            footerY = footerY + NAV_HEIGHT
        elseif match then
            if def.section ~= section and def.section then
                local header = navHeaders[def.section]
                if not header then
                    header = UI.Text(window.nav, def.section:upper(), 11, "semibold", C.faint)
                    navHeaders[def.section] = header
                end
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", window.nav, "TOPLEFT", 24, -(y + 10))
                header:Show()
                y = y + SECTION_GAP
            end
            section = def.section
            item:SetPoint("TOPLEFT", window.nav, "TOPLEFT", 0, -y)
            item:SetPoint("TOPRIGHT", window.nav, "TOPRIGHT", 0, -y)
            y = y + NAV_HEIGHT
        end
    end
end

local function rebuild_nav()
    for _, item in ipairs(navItems) do item:Hide() end
    wipe(navItems)
    for _, def in ipairs(styx.pageList) do
        navItems[#navItems + 1] = create_nav_item(def.bottom and window.footer or window.nav, def)
    end
    layout_nav(window.search:GetText())
    highlight_nav()
end

----------------------------------------------------------------------------------------------------
-- Pages: header (breadcrumb, title, description) and a body; optional tabs inside the body.
----------------------------------------------------------------------------------------------------
local function build_page(def)
    local page = CreateFrame("Frame", nil, window.body)
    page:SetAllPoints()
    page:Hide()
    page.def = def

    page.breadcrumb = UI.Text(page, "styx  /  " .. def.title, 12, "regular", C.muted)
    page.breadcrumb:SetPoint("TOPLEFT", 32, -18)
    page.title = UI.Text(page, def.title, 26, "semibold")
    page.title:SetPoint("TOPLEFT", page.breadcrumb, "BOTTOMLEFT", 0, -6)
    page.description = UI.Text(page, def.description or "", 13, "regular", C.muted)
    page.description:SetPoint("TOPLEFT", page.title, "BOTTOMLEFT", 0, -6)
    page.description:SetPoint("RIGHT", page, "RIGHT", -260, 0)
    page.description:SetWordWrap(true)
    page.actions = CreateFrame("Frame", nil, page)
    page.actions:SetPoint("TOPRIGHT", -32, -34)
    page.actions:SetSize(240, 32)

    page.body = CreateFrame("Frame", nil, page)
    page.body:SetPoint("TOPLEFT", page.description, "BOTTOMLEFT", 0, -BODY_GAP)
    page.body:SetPoint("BOTTOMRIGHT", -24, 20)

    -- tabs = { { key, text, build(frame), onShow(frame) } }; tab frames are built on first select.
    function page:SetTabs(tabs)
        local frames = {}
        self.tabFrames = frames
        self.tabs = UI.Tabs(self.body, tabs, function(key)
            for _, tab in ipairs(tabs) do
                local frame = frames[tab.key]
                if tab.key == key and not frame then
                    frame = CreateFrame("Frame", nil, self.body)
                    frame:SetPoint("TOPLEFT", 0, -46)
                    frame:SetPoint("BOTTOMRIGHT")
                    frames[tab.key] = frame
                    tab.build(frame)
                end
                if frame then frame:SetShown(tab.key == key) end
                if tab.key == key and tab.onShow then tab.onShow(frame) end
            end
        end)
        self.tabs:SetPoint("TOPLEFT")
        self.tabs:SetPoint("TOPRIGHT")
        self.tabs:Select(tabs[1].key)
    end

    def.build(page)
    return page
end

----------------------------------------------------------------------------------------------------
-- Window
----------------------------------------------------------------------------------------------------
local function build_window()
    local geometry = styx.db.window
    window = CreateFrame("Frame", "styxWindow", UIParent)
    window:SetSize(geometry.width, geometry.height)
    window:SetPoint(geometry.point or "CENTER", UIParent, geometry.relativePoint or "CENTER", geometry.x or 0, geometry.y or 0)
    window:SetFrameStrata("MEDIUM")
    window:SetToplevel(true)
    window:SetClampedToScreen(true)
    window:SetMovable(true)
    window:SetResizable(true)
    window:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT)
    window:EnableMouse(true)
    window:SetScale(styx.db.scale)
    UI.Fill(window, C.window)
    UI.Border(window)
    tinsert(UISpecialFrames, "styxWindow")

    local sidebar = CreateFrame("Frame", nil, window)
    sidebar:SetPoint("TOPLEFT")
    sidebar:SetPoint("BOTTOMLEFT")
    sidebar:SetWidth(SIDEBAR_WIDTH)
    UI.Fill(sidebar, C.sidebar)
    local divider = sidebar:CreateTexture(nil, "BORDER")
    divider:SetColorTexture(unpack(C.border))
    divider:SetPoint("TOPRIGHT")
    divider:SetPoint("BOTTOMRIGHT")
    PixelUtil.SetWidth(divider, 1)

    local brand = CreateFrame("Frame", nil, sidebar)
    brand:SetPoint("TOPLEFT", 14, -12)
    brand:SetSize(SIDEBAR_WIDTH - 28, 56)
    make_draggable(brand)
    local logo = brand:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(UI.LOGO)
    logo:SetSize(52, 52)
    logo:SetPoint("LEFT")
    local name = UI.Text(brand, "styx", 26, "semibold")
    name:SetPoint("TOPLEFT", logo, "TOPRIGHT", 12, -3)
    local tagline = UI.Text(brand, L["Guild Addon"], 12, "medium", C.accent)
    tagline:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, 1)

    window.search = UI.Input(sidebar, L["Search"], function(text) layout_nav(text) end, SIDEBAR_WIDTH - 28, 30, "search")
    window.search:SetPoint("TOPLEFT", 14, -82)

    window.nav = CreateFrame("Frame", nil, sidebar)
    window.nav:SetPoint("TOPLEFT", 0, -124)
    window.nav:SetPoint("BOTTOMRIGHT", 0, 120)
    window.footer = CreateFrame("Frame", nil, sidebar)
    window.footer:SetPoint("BOTTOMLEFT")
    window.footer:SetPoint("BOTTOMRIGHT")
    window.footer:SetHeight(120)
    local version = UI.Text(window.footer, styx.VersionText(styx.version), 11, "regular", C.faint)
    version:SetPoint("BOTTOMLEFT", 16, 10)

    local main = CreateFrame("Frame", nil, window)
    main:SetPoint("TOPLEFT", SIDEBAR_WIDTH, 0)
    main:SetPoint("BOTTOMRIGHT")
    local top = CreateFrame("Frame", nil, main)
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(TOPBAR_HEIGHT)
    make_draggable(top)
    local line = top:CreateTexture(nil, "BORDER")
    line:SetColorTexture(unpack(C.border))
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    PixelUtil.SetHeight(line, 1)
    local close = UI.IconButton(top, "x", 16, function() window:Hide() end, L["Close"])
    close:SetPoint("RIGHT", -12, 0)

    window.body = CreateFrame("Frame", nil, main)
    window.body:SetPoint("TOPLEFT", 0, -TOPBAR_HEIGHT)
    window.body:SetPoint("BOTTOMRIGHT")

    local grip = CreateFrame("Button", nil, window)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        window:StopMovingOrSizing()
        save_geometry()
    end)

    rebuild_nav()
    styx.RegisterCallback(window, "PAGE_REGISTERED", rebuild_nav)
end

function styx:OpenPage(key)
    if not window then build_window() end
    local def = self.pages[key] or self.pages.home
    if not built[def.key] then built[def.key] = build_page(def) end
    for builtKey, page in pairs(built) do page:SetShown(builtKey == def.key) end
    self.db.lastPage = def.key
    highlight_nav()
    window:Show()
    if def.onShow then def.onShow(built[def.key]) end
    return built[def.key]
end

function styx:ToggleWindow()
    if window and window:IsShown() then
        window:Hide()
    else
        self:OpenPage(self.db.lastPage)
    end
end

function styx:GetPage(key)
    return built[key]
end

function styx:GetWindow()
    return window
end

function styx:ResetWindow()
    local geometry = self.db.window
    geometry.point, geometry.relativePoint, geometry.x, geometry.y = nil, nil, nil, nil
    geometry.width, geometry.height = self.defaults.window.width, self.defaults.window.height
    if window then
        window:ClearAllPoints()
        window:SetPoint("CENTER")
        window:SetSize(geometry.width, geometry.height)
    end
end

function styx:SetScale(scale)
    self.db.scale = scale
    if window then window:SetScale(scale) end
end
