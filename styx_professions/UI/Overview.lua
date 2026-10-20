local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local PROF_ROW    = 40
local MEMBER_ROW  = 44
local LEFT_WIDTH  = 220
local HEADER_GAP  = 20
local BAR_WIDTH   = 90
local DETAIL_TOP  = 60

local function find(list, id)
    for _, item in ipairs(list) do
        if item.id == id then return item end
    end
end

local function can_whisper(m)
    return m.online and m.name ~= ns.MyName()
end

local function member_detail(m)
    if m.blizzard then return L["Blizzard guild data, skill only"] end
    if m.lockpicking then
        local updated = string.format(L["updated %s"], ns.Ago(m.updated))
        return can_whisper(m) and (updated .. "  ·  " .. L["click to whisper"]) or updated
    end
    local recipes
    if m.recipes > 0 then
        recipes = string.format(L["%d recipes"], m.recipes)
    elseif m.count > 0 then
        recipes = string.format(L["%d recipes, syncing"], m.count)
    else
        recipes = L["no recipes shared"]
    end
    return recipes .. "  ·  " .. string.format(L["updated %s"], ns.Ago(m.updated))
end

local function prof_row_factory(frame)
    return function(list)
        local row = W.Row(list, frame)
        row.stripe:Hide()
        row.active = UI.Fill(row, C.accentSoft)
        row.marker = row:CreateTexture(nil, "ARTWORK")
        row.marker:SetColorTexture(unpack(C.accent))
        row.marker:SetPoint("TOPLEFT")
        row.marker:SetPoint("BOTTOMLEFT")
        row.marker:SetWidth(2)
        row.icon = W.Icon(row, 22)
        row.icon:SetPoint("LEFT", 12, 0)
        row.count = UI.Text(row, "", 12, "medium", C.muted)
        row.count:SetPoint("RIGHT", -12, 0)
        row.name = UI.Text(row, "", 13, "medium")
        row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
        row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
        row:SetScript("OnClick", function(self) frame:Select(self.item.id) end)
        return row
    end
end

local function update_prof_row(row, prof)
    row.item = prof
    local active = row.frame.selected == prof.id
    row.active:SetShown(active)
    row.marker:SetShown(active)
    row.icon:SetTexture(prof.icon)
    row.name:SetText(prof.name)
    row.name:SetTextColor(unpack(active and C.accent or C.text))
    row.count:SetText(tostring(prof.count))
end

local function member_row_factory(frame)
    return function(list)
        local row = W.Row(list, frame)
        W.AddMember(row, true)
        row.chevron = UI.Icon(row, "chevron-right", 14, C.faint)
        row.chevron:SetPoint("RIGHT", -10, 0)
        row.skill = UI.Text(row, "", 13, "semibold")
        row.skill:SetPoint("BOTTOMRIGHT", row, "RIGHT", -32, 1)
        row.bar = W.Bar(row, BAR_WIDTH)
        row.bar:SetPoint("TOPRIGHT", row, "RIGHT", -32, -6)
        row.detail:SetPoint("TOPRIGHT", row, "RIGHT", -(BAR_WIDTH + 44), -3)
        row:SetScript("OnClick", function(self)
            if self.item.lockpicking then
                if can_whisper(self.item) then W.Whisper(self.item.name) end
            elseif self.item.recipes > 0 then
                ns.ShowRecipes(self.item.name, frame.selected)
            end
        end)
        return row
    end
end

local function update_member_row(row, m, index)
    row.item = m
    row.stripe:SetShown(index % 2 == 0)
    W.SetMember(row, m)
    row.skill:SetText((m.max and m.max > 0) and string.format("%d / %d", m.skill, m.max) or tostring(m.skill))
    W.SetBar(row.bar, m.skill, m.max)
    row.detail:SetText(member_detail(m))
    row.chevron:SetShown(m.recipes > 0)
end

local function refresh(frame)
    local profs = ns.Query:Professions()
    if not find(profs, frame.selected) then frame.selected = profs[1] and profs[1].id end
    local current = find(profs, frame.selected)
    frame.profs:SetData(profs)
    frame.empty:SetShown(current == nil)
    frame.icon:SetShown(current ~= nil)
    if current then frame.icon:SetTexture(current.icon) end
    frame.title:SetText(current and current.name or "")
    frame.sub:SetText(current and string.format(L["%d members  ·  %d online"], current.count, current.online) or "")
    frame.members:SetData(current and ns.Query:ProfessionMembers(current.id) or {})
end

local function build(frame)
    local profHeader = W.Header(frame, L["PROFESSIONS"])
    profHeader:SetPoint("TOPLEFT", 4, 0)
    local left = UI.Panel(frame, C.panel)
    left:SetPoint("TOPLEFT", 0, -HEADER_GAP)
    left:SetPoint("BOTTOMLEFT")
    left:SetWidth(LEFT_WIDTH)
    frame.profs = UI.List(left, PROF_ROW, prof_row_factory(frame), update_prof_row)
    frame.profs:SetPoint("TOPLEFT", 1, -1)
    frame.profs:SetPoint("BOTTOMRIGHT", -1, 1)

    local membersHeader = W.Header(frame, L["MEMBERS"])
    membersHeader:SetPoint("TOPLEFT", left, "TOPRIGHT", 16, HEADER_GAP)
    local right = UI.Panel(frame, C.panel)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
    right:SetPoint("BOTTOMRIGHT")
    frame.icon = W.Icon(right, 32)
    frame.icon:SetPoint("TOPLEFT", 14, -14)
    frame.title = UI.Text(right, "", 16, "semibold")
    frame.title:SetPoint("BOTTOMLEFT", frame.icon, "RIGHT", 12, 1)
    frame.sub = UI.Text(right, "", 12, "regular", C.muted)
    frame.sub:SetPoint("TOPLEFT", frame.icon, "RIGHT", 12, -3)
    W.Line(right, -DETAIL_TOP)
    frame.members = UI.List(right, MEMBER_ROW, member_row_factory(frame), update_member_row)
    frame.members:SetPoint("TOPLEFT", 1, -(DETAIL_TOP + 1))
    frame.members:SetPoint("BOTTOMRIGHT", -1, 1)
    frame.empty = UI.Message(right, L["No profession data yet. Guild members share theirs when they run styx."])

    function frame:Select(id)
        self.selected = id
        refresh(self)
    end
end

ns.tabs.overview = { title = L["Overview"], build = build, refresh = refresh }
