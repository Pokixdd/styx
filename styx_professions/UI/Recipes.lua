local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local RESULT_ROW    = 44
local KNOWER_ROW    = 36
local DETAIL_WIDTH  = 290
local HEADER_TOP    = 44
local PANEL_TOP     = 64
local DETAIL_TOP    = 60
local FOOTER_HEIGHT = 48
local MAX_NAMES     = 4
local ORDER_WIDTH   = 96
local ALL_PROFESSIONS, ALL_MEMBERS = 0, ""

local function hex(color)
    return string.format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

local function knower_names(knowers)
    local names = {}
    for i, m in ipairs(knowers) do
        if i > MAX_NAMES then
            names[#names + 1] = string.format(L["+%d more"], #knowers - MAX_NAMES)
            break
        end
        names[#names + 1] = m.online and styx.ColoredName(m.name, m.class) or (hex(C.faint) .. m.name .. "|r")
    end
    return table.concat(names, ", ")
end

local function find(results, id)
    for _, result in ipairs(results) do
        if result.id == id then return result end
    end
end

local function profession_options()
    local options = { { value = ALL_PROFESSIONS, text = L["All professions"] } }
    for _, prof in ipairs(ns.Query:Professions()) do
        if prof.withRecipes > 0 then options[#options + 1] = { value = prof.id, text = prof.name } end
    end
    return options
end

local function selected_profession(frame)
    return frame.filter.prof ~= ALL_PROFESSIONS and frame.filter.prof or nil
end

local function member_options(frame)
    local options = { { value = ALL_MEMBERS, text = L["All members"] } }
    for _, m in ipairs(ns.Query:RecipeMembers(selected_profession(frame))) do
        options[#options + 1] = { value = m.name, text = styx.ColoredName(m.name, m.class) }
    end
    return options
end

local function recipe_link(id)
    return ns.TradeSkill("GetRecipeLink", id) or ns.Call(C_Spell.GetSpellLink, id)
end

local function result_row_factory(frame)
    return function(list)
        local row = W.Row(list, frame)
        row.active = UI.Fill(row, C.accentSoft)
        row.icon = W.Icon(row, 26)
        row.icon:SetPoint("LEFT", 10, 0)
        row.count = UI.Text(row, "", 13, "semibold")
        row.count:SetPoint("RIGHT", -12, 0)
        row.users = UI.Icon(row, "users", 14, C.muted)
        row.users:SetPoint("RIGHT", row.count, "LEFT", -5, 0)
        row.name = UI.Text(row, "", 13, "medium")
        row.name:SetPoint("BOTTOMLEFT", row.icon, "RIGHT", 10, 1)
        row.name:SetPoint("BOTTOMRIGHT", row, "RIGHT", -60, 1)
        row.detail = UI.Text(row, "", 11, "regular", C.muted)
        row.detail:SetPoint("TOPLEFT", row.icon, "RIGHT", 10, -3)
        row.detail:SetPoint("TOPRIGHT", row, "RIGHT", -60, -3)
        row:SetScript("OnClick", function(self)
            if IsModifiedClick() and HandleModifiedItemClick(recipe_link(self.item.id)) then return end
            frame:Select(self.item.id)
        end)
        row:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetSpellByID(self.item.id)
            GameTooltip:Show()
        end)
        row:HookScript("OnLeave", function() GameTooltip:Hide() end)
        return row
    end
end

local function update_result_row(row, result, index)
    row.item = result
    row.stripe:SetShown(index % 2 == 0)
    row.active:SetShown(row.frame.selected == result.id)
    row.icon:SetTexture(result.icon)
    row.name:SetText(result.name)
    row.detail:SetText(result.profName .. "  ·  " .. knower_names(result.knowers))
    row.count:SetText(tostring(#result.knowers))
end

local function knower_row_factory(frame)
    return function(list)
        local row = W.Row(list, frame)
        W.AddMember(row)
        row.whisper = W.WhisperButton(row)
        row.skill = UI.Text(row, "", 12, "regular", C.muted)
        row.skill:SetPoint("RIGHT", row.whisper, "LEFT", -10, 0)
        row:SetScript("OnClick", function(self) frame:ShowMember(self.item.name, frame.current and frame.current.prof) end)
        return row
    end
end

local function update_knower_row(row, m, index)
    row.item = m
    row.stripe:SetShown(index % 2 == 0)
    W.SetMember(row, m)
    local current = row.frame.current
    local prof = current and m.record.profs[current.prof]
    row.skill:SetText(prof and tostring(prof.skill or 0) or "")
    W.SetWhisper(row.whisper, m)
end

local function orderable(result)
    for _, m in ipairs(result.knowers) do
        if m.name ~= ns.MyName() then return true end
    end
    return false
end

local function update_detail(frame)
    local current = frame.current
    frame.detailIcon:SetShown(current ~= nil)
    frame.order:SetShown(current ~= nil and orderable(current))
    frame.track:SetShown(current ~= nil and ns.Track:Available() and ns.Orders:Reagents(current.id) ~= nil)
    frame.track:Refresh()
    if current then frame.detailIcon:SetTexture(current.icon) end
    frame.detailName:SetText(current and current.name or L["No recipe selected"])
    frame.detailSub:SetText(current and current.profName or "")
    frame.knowers:SetData(current and current.knowers or {})
end

local function refresh(frame)
    if not frame.results then return end
    local results = ns.Query:Recipes({
        text = frame.filter.text,
        prof = selected_profession(frame),
        member = frame.filter.member ~= ALL_MEMBERS and frame.filter.member or nil,
    })
    if not find(results, frame.selected) then frame.selected = results[1] and results[1].id end
    frame.current = find(results, frame.selected)
    frame.count:SetText(string.format(L["%d RECIPES"], #results))
    frame.results:SetData(results)
    frame.empty:SetShown(#results == 0)
    frame.empty:SetText(#ns.Query:RecipeMembers() > 0 and L["No recipe matches your search."]
        or L["No recipes shared yet. They show up once members open their profession windows."])
    frame.profDrop:Refresh()
    frame.memberDrop:Refresh()
    update_detail(frame)
end

local function build_filters(frame)
    frame.search = UI.Input(frame, L["Search recipes"], function(text)
        frame.filter.text = strtrim(text or ""):lower()
        refresh(frame)
    end, 220, 28, "search")
    frame.search:SetPoint("TOPLEFT")
    frame.profDrop = UI.Dropdown(frame, profession_options,
        function() return frame.filter.prof end,
        function(value)
            frame.filter.prof, frame.filter.member = value, ALL_MEMBERS
            refresh(frame)
        end, 160)
    frame.profDrop:SetPoint("LEFT", frame.search, "RIGHT", 10, 0)
    frame.memberDrop = UI.Dropdown(frame, function() return member_options(frame) end,
        function() return frame.filter.member end,
        function(value)
            frame.filter.member = value
            refresh(frame)
        end, 160)
    frame.memberDrop:SetPoint("LEFT", frame.profDrop, "RIGHT", 10, 0)
end

local function build_detail(frame, results)
    local header = W.Header(frame, L["KNOWN BY"])
    header:SetPoint("TOPLEFT", results, "TOPRIGHT", 16, PANEL_TOP - HEADER_TOP)
    local detail = UI.Panel(frame, C.panel)
    detail:SetPoint("TOPLEFT", results, "TOPRIGHT", 12, 0)
    detail:SetPoint("BOTTOMRIGHT")
    frame.detailIcon = W.Icon(detail, 32)
    frame.detailIcon:SetPoint("TOPLEFT", 14, -14)
    frame.detailName = UI.Text(detail, "", 14, "semibold")
    frame.detailName:SetPoint("BOTTOMLEFT", frame.detailIcon, "RIGHT", 10, 1)
    frame.detailName:SetPoint("BOTTOMRIGHT", detail, "TOPRIGHT", -14, -29)
    frame.detailSub = UI.Text(detail, "", 12, "regular", C.muted)
    frame.detailSub:SetPoint("TOPLEFT", frame.detailIcon, "RIGHT", 10, -3)
    W.Line(detail, -DETAIL_TOP)

    local footer = CreateFrame("Frame", nil, detail)
    footer:SetPoint("BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    footer:SetHeight(FOOTER_HEIGHT)
    W.Line(footer, 0)
    frame.order = UI.Button(footer, L["Order"], "primary", function()
        if frame.current then ns.ShowNewOrder(frame.current.id) end
    end, ORDER_WIDTH, 28)
    frame.order:SetPoint("RIGHT", -12, 0)
    frame.track = W.TrackCheckbox(footer, L["Track recipe"],
        function() return frame.current ~= nil and ns.Track:IsTracked(frame.current.id) end,
        function(value) if frame.current then ns.Track:Set(frame.current.id, value) end end)
    frame.track:SetPoint("LEFT", 12, 0)

    frame.knowers = UI.List(detail, KNOWER_ROW, knower_row_factory(frame), update_knower_row)
    frame.knowers:SetPoint("TOPLEFT", 1, -(DETAIL_TOP + 1))
    frame.knowers:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 0)
end

local function build(frame)
    frame.filter = { text = "", prof = ALL_PROFESSIONS, member = ALL_MEMBERS }
    build_filters(frame)
    frame.count = W.Header(frame, "")
    frame.count:SetPoint("TOPLEFT", 4, -HEADER_TOP)
    local results = UI.Panel(frame, C.panel)
    results:SetPoint("TOPLEFT", 0, -PANEL_TOP)
    results:SetPoint("BOTTOMRIGHT", -(DETAIL_WIDTH + 12), 0)
    frame.results = UI.List(results, RESULT_ROW, result_row_factory(frame), update_result_row)
    frame.results:SetPoint("TOPLEFT", 1, -1)
    frame.results:SetPoint("BOTTOMRIGHT", -1, 1)
    frame.empty = UI.Message(results, "", 40)
    build_detail(frame, results)

    function frame:Select(id)
        self.selected = id
        refresh(self)
    end

    function frame:ShowMember(name, prof)
        self.filter.member = name or ALL_MEMBERS
        self.filter.prof = prof or ALL_PROFESSIONS
        self.filter.text = ""
        self.selected = nil
        self.search:SetText("")
        refresh(self)
    end
end

local function on_show(frame)
    local pending = ns.pendingRecipes
    ns.pendingRecipes = nil
    if pending then frame:ShowMember(pending.member, pending.prof) else refresh(frame) end
end

ns.tabs.recipes = { title = L["Recipes"], build = build, refresh = on_show }
