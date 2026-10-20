local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local ROW_HEIGHT    = 20
local HEADER_HEIGHT = 28
local MARK_SIZE     = 14
local MARK_COLUMN   = 20
local PADDING       = 10
local HEADER_OFFSET = -4

local SECTIONS = {
    { key = "buffs", title = L["Buffs"] },
    { key = "debuffs", title = L["Debuffs"] },
}

local Auras = { rows = {}, headers = {} }
ns.Auras = Auras

local function providers_text(aura)
    local parts = {}
    for _, class in ipairs(ns.Classes()) do
        local rule = aura.by[class.file]
        if rule then
            local text = aura.pet and string.format(L["%s pet"], class.name) or class.name
            if type(rule) == "table" then
                local specs = {}
                for _, key in ipairs(rule) do
                    local spec = ns.Spec(class.file, key)
                    specs[#specs + 1] = spec and spec.name or key
                end
                text = text .. " (" .. table.concat(specs, ", ") .. ")"
            end
            parts[#parts + 1] = styx.ColoredName(text, class.file)
        end
    end
    return table.concat(parts, ", ")
end

local function team_line(aura, team)
    local names = {}
    for _, entry in ipairs(ns.Plan:Providers(aura, team)) do names[#names + 1] = ns.EntryLabel(entry) end
    local covered = #names > 0
    local text = ns.Plan:TeamLabel(team) .. ": " .. (covered and table.concat(names, ", ") or L["missing"])
    return { text, covered and C.text or C.bad }
end

local function show_aura_tooltip(row)
    local aura = row.aura
    local lines = { { providers_text(aura), C.text } }
    for team = 1, ns.Plan:NumTeams() do lines[#lines + 1] = team_line(aura, team) end
    ns.ShowTooltip(row, (ns.SpellInfo(aura.spell, aura.name)), lines)
end

local function set_mark(mark, covered)
    mark:SetTexture(styx.media .. "Icons\\" .. (covered and "check" or "x") .. ".tga")
    mark:SetVertexColor(unpack(covered and C.good or C.bad))
end

local function create_header(parent, title)
    local header = CreateFrame("Frame", nil, parent)
    header:SetHeight(HEADER_HEIGHT)
    header.label = UI.Text(header, title:upper(), 11, "semibold", C.accent)
    header.label:SetPoint("LEFT", 0, HEADER_OFFSET)
    header.columns = {}
    for team = 1, ns.Plan:MaxTeams() do
        header.columns[team] = UI.Text(header, string.format(L["T%d"], team), 11, "semibold", C.muted)
    end
    return header
end

local function create_row(parent, aura)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:EnableMouse(true)
    row.aura = aura
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT")
    row.marks = {}
    for team = 1, ns.Plan:MaxTeams() do row.marks[team] = UI.Icon(row, "check", MARK_SIZE, C.good) end
    row.name = UI.Text(row, "", 12)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row:SetScript("OnEnter", show_aura_tooltip)
    row:SetScript("OnLeave", ns.HideTooltip)
    return row
end

local function place_columns(frame, items, teams, y)
    for team, item in ipairs(items) do
        item:SetShown(team <= teams)
        item:ClearAllPoints()
        item:SetPoint("CENTER", frame, "RIGHT", -MARK_COLUMN / 2 - (teams - team) * MARK_COLUMN, y or 0)
    end
end

function Auras:Build(parent)
    local scroll = UI.Scroll(parent)
    scroll:SetPoint("TOPLEFT", PADDING, -4)
    scroll:SetPoint("BOTTOMRIGHT", -4, 4)
    local content, y = scroll.content, 0
    for _, section in ipairs(SECTIONS) do
        local header = create_header(content, section.title)
        header:SetPoint("TOPLEFT", 0, -y)
        header:SetPoint("TOPRIGHT", 0, -y)
        self.headers[#self.headers + 1] = header
        y = y + HEADER_HEIGHT
        for _, aura in ipairs(ns.AURAS[section.key]) do
            local row = create_row(content, aura)
            row:SetPoint("TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", 0, -y)
            self.rows[#self.rows + 1] = row
            y = y + ROW_HEIGHT
        end
    end
    content:SetHeight(y + PADDING)
    self.scroll = scroll
end

function Auras:Layout(teams)
    for _, header in ipairs(self.headers) do
        place_columns(header, header.columns, teams, HEADER_OFFSET)
        if teams == 1 then header.columns[1]:Hide() end
    end
    for _, row in ipairs(self.rows) do
        place_columns(row, row.marks, teams)
        row.name:SetPoint("RIGHT", row.marks[1], "LEFT", -4, 0)
    end
    self.teams = teams
end

function Auras:Refresh()
    local teams = ns.Plan:NumTeams()
    if self.teams ~= teams then self:Layout(teams) end
    for _, row in ipairs(self.rows) do
        local name, icon = ns.SpellInfo(row.aura.spell, row.aura.name)
        row.name:SetText(name)
        ns.SetSpellIcon(row.icon, icon)
        for team = 1, teams do set_mark(row.marks[team], ns.Plan:Covers(row.aura, team)) end
    end
end
