local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local ROW_HEIGHT   = 24
local TABS_HEIGHT  = 42
local PALETTE_ROW  = 32
local PALETTE_ICON = 24

local Roster = { search = "" }
ns.Roster = Roster

local function matches(member)
    if ns.Plan.db.onlineOnly and not member.online then return false end
    return Roster.search == "" or member.name:lower():find(Roster.search, 1, true) ~= nil
end

local function member_payload(row)
    local member = row.member
    if not member then return nil end
    return {
        kind = "member", name = member.name, class = member.class,
        onClick = function() ns.Plan:AddMember(member.name, member.class) end,
    }
end

local function member_tooltip(row)
    local member = row.member
    if not member then return end
    local lines = {}
    if member.level then lines[#lines + 1] = { L["Level"] .. " " .. member.level .. "  " .. ns.ClassName(member.class) } end
    if member.zone and not styx.IsSecret(member.zone) then lines[#lines + 1] = { member.zone } end
    lines[#lines + 1] = { L["Drag into a group or click to add."], C.text }
    ns.ShowTooltip(row, styx.ColoredName(member.name, member.class), lines)
end

local function create_member_row(list)
    local row = CreateFrame("Button", nil, list)
    row.hover = UI.Fill(row, C.panelHover)
    row.hover:Hide()
    row.icon = UI.ClassIcon(row, nil, 16)
    row.icon:SetPoint("LEFT", 6, 0)
    row.status = UI.Circle(row, 6)
    row.status:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.placed = UI.Icon(row, "check", 12, C.accent)
    row.placed:SetPoint("RIGHT", -4, 0)
    row.name = UI.Text(row, "", 12, "medium")
    row.name:SetPoint("LEFT", row.status, "RIGHT", 6, 0)
    row.name:SetPoint("RIGHT", row.placed, "LEFT", -4, 0)
    ns.Drag:Source(row, member_payload)
    row:SetScript("OnEnter", function(self)
        self.hover:Show()
        member_tooltip(self)
    end)
    row:SetScript("OnLeave", function(self)
        self.hover:Hide()
        ns.HideTooltip()
    end)
    return row
end

local function update_member_row(row, member)
    row.member = member
    UI.SetClassIcon(row.icon, member.class)
    row.status:SetVertexColor(unpack(member.online and C.good or C.faint))
    row.name:SetText(styx.ColoredName(member.name, member.class))
    local placed = ns.Plan:Find(member.name) ~= nil
    row.placed:SetShown(placed)
    row:SetAlpha(placed and 0.5 or 1)
end

local function build_roster_tab(frame)
    local search = UI.Input(frame, L["Search"], function(text)
        Roster.search = strtrim(text):lower()
        Roster:Refresh()
    end, nil, 28, "search")
    search:SetPoint("TOPLEFT")
    search:SetPoint("TOPRIGHT")
    Roster.searchBox = search

    Roster.online = UI.Toggle(frame, function() return ns.Plan.db.onlineOnly end, function(value)
        ns.Plan.db.onlineOnly = value
        Roster:Refresh()
    end)
    Roster.online:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -10)
    local label = UI.Text(frame, L["Online only"], 12, "medium", C.muted)
    label:SetPoint("LEFT", Roster.online, "RIGHT", 8, 0)

    local panel = UI.Panel(frame, C.panel)
    panel:SetPoint("TOPLEFT", Roster.online, "BOTTOMLEFT", 0, -10)
    panel:SetPoint("BOTTOMRIGHT")
    Roster.list = UI.List(panel, ROW_HEIGHT, create_member_row, update_member_row)
    Roster.list:SetPoint("TOPLEFT", 1, -1)
    Roster.list:SetPoint("BOTTOMRIGHT", -1, 1)
    Roster.empty = UI.Message(panel, L["No guild members found."], 14, 12)
end

local function spec_payload(button)
    return {
        kind = "spec", class = button.class, spec = button.spec,
        onClick = function() ns.Plan:AddSpec(button.class, button.spec) end,
    }
end

local function create_palette_button(parent, class, spec)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(PALETTE_ICON, PALETTE_ICON)
    button.class, button.spec = class, spec
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    ns.SetEntryIcon(button.icon, class, spec)
    UI.Border(button)
    ns.Drag:Source(button, spec_payload)
    button:SetScript("OnEnter", function(self)
        UI.SetBorderColor(self, C.accent)
        ns.ShowTooltip(self, styx.ColoredName(ns.SpecLabel(class, spec), class),
            { { L["Drag into a group or click to add."], C.text } })
    end)
    button:SetScript("OnLeave", function(self)
        UI.SetBorderColor(self, C.border)
        ns.HideTooltip()
    end)
    return button
end

local function build_specs_tab(frame)
    local hint = UI.Text(frame, L["Add a placeholder without a player."], 12, "regular", C.muted)
    hint:SetPoint("TOPLEFT")
    hint:SetPoint("TOPRIGHT")
    hint:SetWordWrap(true)
    Roster.palette = {}
    local above = hint
    for _, class in ipairs(ns.Classes()) do
        local row = CreateFrame("Frame", nil, frame)
        row:SetHeight(PALETTE_ROW)
        row:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, above == hint and -8 or 0)
        row:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, above == hint and -8 or 0)
        above = row
        local previous = create_palette_button(row, class.file, nil)
        previous:SetPoint("LEFT")
        row.buttons = { previous }
        for _, spec in ipairs(ns.Specs(class.file)) do
            local button = create_palette_button(row, class.file, spec.key)
            button:SetPoint("LEFT", previous, "RIGHT", 4, 0)
            row.buttons[#row.buttons + 1] = button
            previous = button
        end
        local name = UI.Text(row, styx.ColoredName(class.name, class.file), 12, "medium")
        name:SetPoint("LEFT", previous, "RIGHT", 8, 0)
        name:SetPoint("RIGHT")
        Roster.palette[class.file] = row
    end
end

function Roster:Build(parent)
    local frames = {}
    for _, key in ipairs({ "roster", "specs" }) do
        local frame = CreateFrame("Frame", nil, parent)
        frame:SetPoint("TOPLEFT", 0, -TABS_HEIGHT)
        frame:SetPoint("BOTTOMRIGHT")
        frames[key] = frame
    end
    build_roster_tab(frames.roster)
    build_specs_tab(frames.specs)
    self.tabs = UI.Tabs(parent, { { key = "roster", text = L["Roster"] }, { key = "specs", text = L["Specs"] } }, function(key)
        for frameKey, frame in pairs(frames) do frame:SetShown(frameKey == key) end
    end)
    self.tabs:SetPoint("TOPLEFT")
    self.tabs:SetPoint("TOPRIGHT")
    self.tabs:Select("roster")
end

function Roster:Refresh()
    if not self.list then return end
    local data = styx.Guild:List(matches)
    self.empty:SetShown(#data == 0)
    self.list:SetData(data)
end

function Roster:RefreshRows()
    if self.list then self.list:Refresh() end
end
