local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local HEADER_HEIGHT     = 34
local BOX_PADDING       = 6
local BOX_TITLE         = 18
local SLOT_HEIGHT       = 22
local SLOT_GAP          = 2
local COLUMN_GAP        = 10
local ROW_GAP           = 10
local TEAM_GAP          = 14
local SPEC_LABEL_MIN    = 190
local PLACEHOLDER_ALPHA = 0.7
local BOX_HEIGHT        = BOX_PADDING * 2 + BOX_TITLE + ns.GROUP_SIZE * (SLOT_HEIGHT + SLOT_GAP) - SLOT_GAP

local Teams = { blocks = {} }
ns.Teams = Teams

StaticPopupDialogs["styx_raidplanner_clear"] = {
    text = L["Clear all slots of %s?"],
    button1 = L["Clear"],
    button2 = L["Cancel"],
    OnAccept = function(_, team) ns.Plan:Clear(team) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function open_spec_menu(slot)
    local entry = ns.Plan:Get(slot.team, slot.index)
    if not entry then return end
    local options = { { value = "", text = L["No spec"] } }
    for _, spec in ipairs(ns.Specs(entry.class)) do
        options[#options + 1] = { value = spec.key, text = spec.name }
    end
    UI.OpenMenu(slot, options, entry.spec or "", function(value)
        ns.Plan:SetSpec(slot.team, slot.index, value ~= "" and value or nil)
    end)
end

local function slot_payload(slot)
    local entry = ns.Plan:Get(slot.team, slot.index)
    if not entry then return nil end
    return {
        kind = "slot", team = slot.team, index = slot.index, name = entry.name, class = entry.class, spec = entry.spec,
        onClick = function() open_spec_menu(slot) end,
    }
end

local function slot_tooltip(slot)
    local entry = ns.Plan:Get(slot.team, slot.index)
    if not entry then return end
    local lines = { { ns.SpecLabel(entry.class, entry.spec), C.text } }
    if not entry.name then lines[#lines + 1] = { L["Placeholder without a player"] } end
    if ns.Plan:CanEdit() then
        lines[#lines + 1] = { L["Click: change spec"] }
        lines[#lines + 1] = { L["Drag: move or swap"] }
        lines[#lines + 1] = { L["Right-click: remove"] }
    end
    ns.ShowTooltip(slot, ns.EntryLabel(entry), lines)
end

local function fit_slot(slot, width)
    local wide = width >= SPEC_LABEL_MIN
    slot.spec:SetShown(wide)
    slot.name:SetPoint("RIGHT", wide and slot.spec or slot, wide and "LEFT" or "RIGHT", -6, 0)
end

local function create_slot(parent, team, index)
    local slot = CreateFrame("Button", nil, parent)
    slot.team, slot.index = team, index
    slot:SetHeight(SLOT_HEIGHT)
    slot.bg = UI.Fill(slot, C.input)
    UI.Border(slot)
    slot.icon = slot:CreateTexture(nil, "ARTWORK")
    slot.icon:SetSize(16, 16)
    slot.icon:SetPoint("LEFT", 4, 0)
    slot.spec = UI.Text(slot, "", 11, "regular", C.muted)
    slot.spec:SetPoint("RIGHT", -6, 0)
    slot.name = UI.Text(slot, "", 12, "medium")
    slot.name:SetPoint("LEFT", slot.icon, "RIGHT", 6, 0)
    slot.empty = UI.Text(slot, L["Empty"], 11, "regular", C.faint)
    slot.empty:SetPoint("LEFT", 8, 0)
    fit_slot(slot, 0)

    function slot:SetDropTarget(active)
        UI.SetBorderColor(self, active and C.accent or C.border)
    end
    ns.Drag:Source(slot, slot_payload, function(self) ns.Plan:Remove(self.team, self.index) end)
    ns.Drag:AddTarget(slot)
    slot:SetScript("OnSizeChanged", fit_slot)
    slot:SetScript("OnEnter", function(self)
        self.bg:SetColorTexture(unpack(C.panelHover))
        slot_tooltip(self)
    end)
    slot:SetScript("OnLeave", function(self)
        self.bg:SetColorTexture(unpack(C.input))
        ns.HideTooltip()
    end)
    return slot
end

local function refresh_slot(slot)
    local entry = ns.Plan:Get(slot.team, slot.index)
    slot.icon:SetShown(entry ~= nil)
    slot.name:SetShown(entry ~= nil)
    slot.empty:SetShown(entry == nil)
    if not entry then
        slot.spec:SetText("")
        return
    end
    ns.SetEntryIcon(slot.icon, entry.class, entry.spec)
    slot.name:SetText(ns.EntryLabel(entry))
    slot.name:SetAlpha(entry.name and 1 or PLACEHOLDER_ALPHA)
    local spec = ns.Spec(entry.class, entry.spec)
    slot.spec:SetText(spec and spec.name or L["No spec"])
    slot.spec:SetTextColor(unpack(spec and C.muted or C.faint))
end

local function create_group_box(block, team, group)
    local box = UI.Panel(block, C.panel)
    box:SetHeight(BOX_HEIGHT)
    box.title = UI.Text(box, string.format(L["Group %d"], group), 12, "semibold", C.muted)
    box.title:SetPoint("TOPLEFT", BOX_PADDING + 2, -BOX_PADDING - 2)
    box.slots = {}
    for position = 1, ns.GROUP_SIZE do
        local slot = create_slot(box, team, (group - 1) * ns.GROUP_SIZE + position)
        local y = -BOX_PADDING - BOX_TITLE - (position - 1) * (SLOT_HEIGHT + SLOT_GAP)
        slot:SetPoint("TOPLEFT", BOX_PADDING, y)
        slot:SetPoint("TOPRIGHT", -BOX_PADDING, y)
        box.slots[position] = slot
    end
    return box
end

local function create_block(parent, team, groups)
    local block = CreateFrame("Frame", nil, parent)
    block.team = team
    block.title = UI.Text(block, "", 15, "semibold")
    block.title:SetPoint("TOPLEFT", 2, -8)
    block.count = UI.Text(block, "", 12, "regular", C.muted)
    block.count:SetPoint("LEFT", block.title, "RIGHT", 8, 0)
    block.clear = UI.IconButton(block, "trash-2", 14, function()
        local popup = StaticPopup_Show("styx_raidplanner_clear", ns.Plan:TeamLabel(team))
        if popup then popup.data = team end
    end, L["Clear team"])
    block.clear:SetPoint("TOPRIGHT", 0, -2)
    block.sort = UI.IconButton(block, "refresh-cw", 14, function() ns.Group:SortTeam(team) end, L["Sort Groups"])
    block.sort:SetPoint("RIGHT", block.clear, "LEFT", -2, 0)
    block.invite = UI.Button(block, L["Invite Team"], "primary", function() ns.Group:InviteTeam(team) end, 100, 26)
    block.invite:SetPoint("RIGHT", block.sort, "LEFT", -6, 0)
    block.boxes = {}
    for group = 1, groups do block.boxes[group] = create_group_box(block, team, group) end
    return block
end

local function place_box(block, box, group)
    local column, row = (group - 1) % 2, math.floor((group - 1) / 2)
    local y = -HEADER_HEIGHT - row * (BOX_HEIGHT + ROW_GAP)
    box:ClearAllPoints()
    if column == 0 then
        box:SetPoint("TOPLEFT", block, "TOPLEFT", 0, y)
        box:SetPoint("TOPRIGHT", block, "TOP", -COLUMN_GAP / 2, y)
    else
        box:SetPoint("TOPLEFT", block, "TOP", COLUMN_GAP / 2, y)
        box:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, y)
    end
end

local function max_groups(team)
    local most = 0
    for _, mode in ipairs(ns.MODES) do
        if team <= ns.Plan:NumTeams(mode) then most = math.max(most, ns.Plan:NumGroups(mode)) end
    end
    return most
end

function Teams:Build(parent)
    self.scroll = UI.Scroll(parent)
    self.scroll:SetAllPoints()
    for team = 1, ns.Plan:MaxTeams() do
        self.blocks[team] = create_block(self.scroll.content, team, max_groups(team))
    end
end

function Teams:SetEditable(editable)
    for _, block in ipairs(self.blocks) do
        block.invite:SetShown(editable)
        block.sort:SetShown(editable)
        block.clear:SetShown(editable)
    end
end

function Teams:Layout()
    local teams, groups = ns.Plan:NumTeams(), ns.Plan:NumGroups()
    local rows = math.ceil(groups / 2)
    local y = 0
    for team, block in ipairs(self.blocks) do
        block:SetShown(team <= teams)
        if team <= teams then
            block:ClearAllPoints()
            block:SetPoint("TOPLEFT", self.scroll.content, "TOPLEFT", 0, -y)
            block:SetPoint("TOPRIGHT", self.scroll.content, "TOPRIGHT", 0, -y)
            block:SetHeight(HEADER_HEIGHT + rows * BOX_HEIGHT + (rows - 1) * ROW_GAP)
            for group, box in ipairs(block.boxes) do
                box:SetShown(group <= groups)
                if group <= groups then place_box(block, box, group) end
            end
            y = y + block:GetHeight() + TEAM_GAP
        end
    end
    self.scroll.content:SetHeight(y - TEAM_GAP)
    self.mode = ns.Plan:Mode()
end

function Teams:Refresh()
    if self.mode ~= ns.Plan:Mode() then self:Layout() end
    local size = ns.Plan:TeamSize()
    for team, block in ipairs(self.blocks) do
        if block:IsShown() then
            block.title:SetText(ns.Plan:TeamLabel(team))
            block.count:SetText(ns.Plan:Count(team) .. "/" .. size)
            for _, box in ipairs(block.boxes) do
                if box:IsShown() then
                    for _, slot in ipairs(box.slots) do refresh_slot(slot) end
                end
            end
        end
    end
end
