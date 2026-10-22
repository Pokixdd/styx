local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local RESULT_ROW    = 44
local DETAIL_WIDTH  = 300
local HEADER_TOP    = 44
local PANEL_TOP     = 64
local DETAIL_TOP    = 60
local FOOTER_HEIGHT = 48
local FIELD_HEIGHT  = 40
local CHECK_HEIGHT  = 34
local REAGENT_ROW   = 22
local SECTION_GAP   = 12
local DROP_WIDTH    = 200
local MAX_NAMES     = 3
local PAD           = 14

local function hex(color)
    return string.format("|cff%02x%02x%02x", color[1] * 255, color[2] * 255, color[3] * 255)
end

local function crafter_names(result)
    local names, me, shown, total = {}, ns.MyName(), 0, 0
    for _, m in ipairs(result.knowers) do
        if m.name ~= me then
            total = total + 1
            if shown < MAX_NAMES then
                shown = shown + 1
                names[#names + 1] = m.online and styx.ColoredName(m.name, m.class) or (hex(C.faint) .. m.name .. "|r")
            end
        end
    end
    if total > shown then names[#names + 1] = string.format(L["+%d more"], total - shown) end
    return table.concat(names, ", ")
end

local function find(results, id)
    for _, result in ipairs(results) do
        if result.id == id then return result end
    end
end

local function set_message(frame, text, color)
    frame.message:SetText(text or "")
    frame.message:SetTextColor(unpack(color or C.muted))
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
        row:SetScript("OnClick", function(self) frame:Select(self.item.id) end)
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
    row.detail:SetText(result.profName .. "  ·  " .. crafter_names(result))
    row.count:SetText(tostring(result.online))
    row.count:SetTextColor(unpack(result.online > 0 and C.text or C.faint))
end

local function place(frame, region, height, gap)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", PAD, -frame.y)
    region:SetPoint("TOPRIGHT", -PAD, -frame.y)
    frame.y = frame.y + height + (gap or 0)
end

local function create_field(parent, label, placeholder, width, onChange)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(FIELD_HEIGHT)
    row.label = UI.Text(row, label, 13, "medium")
    row.label:SetPoint("LEFT")
    row.input = UI.Input(row, placeholder, onChange, width, 28)
    row.input:SetPoint("RIGHT")
    row.input:SetJustifyH("RIGHT")
    return row
end

local function create_reagent(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(REAGENT_ROW)
    row.icon = W.Icon(row, 16)
    row.icon:SetPoint("LEFT")
    row.count = UI.Text(row, "", 12, "medium")
    row.count:SetPoint("RIGHT")
    row.name = UI.Text(row, "", 12)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.count, "LEFT", -8, 0)
    return row
end

local function quantity(frame)
    return tonumber(frame.qty.input:GetText())
end

local function layout_reagents(frame, current)
    local content = frame.scroll.content
    local needs = ns.Orders:Needs(ns.Orders:Reagents(current.id), quantity(frame) or 1)
    frame.reagentHeader:SetShown(#needs > 0)
    frame.matsNote:SetShown(#needs > 0)
    if #needs > 0 then
        frame.y = frame.y + SECTION_GAP
        place(frame, frame.reagentHeader, 18)
        frame.matsNote:SetText(frame.mats and L["You mail these to the crafter."] or L["The crafter uses their own."])
        place(frame, frame.matsNote, 18, 4)
    end
    for i, need in ipairs(needs) do
        local row = frame.reagents[i] or create_reagent(content)
        frame.reagents[i] = row
        row.icon:SetTexture(ns.Orders:ItemIcon(need.item))
        row.name:SetText(ns.Orders:ItemName(need.item))
        row.count:SetText(string.format("%d / %d", need.have, need.count))
        local color = C.muted
        if frame.mats then color = need.have >= need.count and C.good or C.warn end
        row.count:SetTextColor(unpack(color))
        row:Show()
        place(frame, row, REAGENT_ROW)
    end
    for i = #needs + 1, #frame.reagents do frame.reagents[i]:Hide() end
    local track = frame.mats and #needs > 0 and ns.Track:Available()
    frame.trackCheck:SetShown(track)
    if track then
        frame.y = frame.y + SECTION_GAP
        place(frame, frame.trackCheck, CHECK_HEIGHT)
    end
end

local function update_detail(frame)
    local current = frame.current
    frame.detailIcon:SetShown(current ~= nil)
    frame.scroll:SetShown(current ~= nil)
    frame.post:SetEnabled(current ~= nil)
    if not current then
        frame.detailName:SetText(L["No recipe selected"])
        frame.detailSub:SetText("")
        return
    end
    frame.detailIcon:SetTexture(current.icon)
    frame.detailName:SetText(current.name)
    frame.detailSub:SetText(string.format(L["%s  ·  %d online"], current.profName, current.online))
    frame.y = PAD
    place(frame, frame.qty, FIELD_HEIGHT)
    place(frame, frame.matsCheck, CHECK_HEIGHT)
    place(frame, frame.tip, FIELD_HEIGHT)
    layout_reagents(frame, current)
    frame.scroll.content:SetHeight(frame.y + PAD)
end

local function refresh(frame)
    if not frame.results then return end
    local results = ns.Orders:Orderable(frame.text)
    if not find(results, frame.selected) then frame.selected = results[1] and results[1].id end
    frame.current = find(results, frame.selected)
    frame.count:SetText(string.format(L["%d RECIPES"], #results))
    frame.results:SetData(results)
    frame.empty:SetShown(#results == 0)
    if #results == 0 then
        frame.empty:SetText(#ns.Orders:Orderable("") > 0 and L["No recipe matches your search."]
            or L["Nothing to order yet. Recipes show up once guild members share their professions."])
    end
    frame.matsCheck:Refresh()
    frame.trackCheck:Refresh()
    update_detail(frame)
end

local function post(frame)
    local current = frame.current
    if not current then return set_message(frame, L["Pick a recipe first."], C.warn) end
    local tip = ns.Orders:ParseGold(frame.tip.input:GetText())
    if not tip then return set_message(frame, L["Enter the tip in gold, for example 2.5"], C.warn) end
    local order, why = ns.Orders:Create({ recipe = current.id, prof = current.prof, qty = quantity(frame),
        mats = frame.mats, tip = tip })
    if not order then return set_message(frame, why, C.warn) end
    if order.mats and order.reagents and ns.db.orderTrack then ns.Track:Start(order) end
    set_message(frame, "")
    styx:Print(string.format(L["Order posted: %s (%s)."], ns.Orders:Link(order), ns.Orders:Terms(order)))
    ns.ShowOrders(ns.Orders:Key(order))
end

local function set_dropped(frame, itemID)
    local drop = frame.drop
    drop.icon:SetShown(itemID ~= nil)
    drop.label:ClearAllPoints()
    if itemID then
        drop.icon:SetTexture(ns.Orders:ItemIcon(itemID))
        drop.label:SetPoint("LEFT", drop.icon, "RIGHT", 8, 0)
        drop.label:SetText(ns.Orders:ItemName(itemID))
        drop.label:SetTextColor(unpack(C.text))
    else
        drop.label:SetPoint("LEFT", 10, 0)
        drop.label:SetText(L["Drop an item here"])
        drop.label:SetTextColor(unpack(C.faint))
    end
    drop.label:SetPoint("RIGHT", -8, 0)
end

local function build_drop(frame)
    local drop = CreateFrame("Button", nil, frame)
    drop:SetSize(DROP_WIDTH, 28)
    UI.Fill(drop, C.input)
    UI.Border(drop)
    drop.icon = W.Icon(drop, 20)
    drop.icon:SetPoint("LEFT", 5, 0)
    drop.label = UI.Text(drop, "", 12)
    local function receive()
        local kind, itemID, link = GetCursorInfo()
        if kind ~= "item" then return end
        ClearCursor()
        frame:UseItem(itemID, link)
    end
    drop:SetScript("OnReceiveDrag", receive)
    drop:SetScript("OnClick", receive)
    drop:SetScript("OnEnter", function(self)
        UI.SetBorderColor(self, C.accent)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L["Drag an item from your bags here, or shift-click an item link while the search box is active."], 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    drop:SetScript("OnLeave", function(self)
        UI.SetBorderColor(self, C.border)
        GameTooltip:Hide()
    end)
    frame.drop = drop
    set_dropped(frame, nil)
    return drop
end

-- Shift-clicked item links land in the focused search box (Blizzard only fills chat and its own boxes).
local function hook_links(frame)
    if not (ChatFrameUtil and ChatFrameUtil.InsertLink) then return end
    hooksecurefunc(ChatFrameUtil, "InsertLink", function(text)
        if type(text) ~= "string" or styx.IsSecret(text) or not frame.search:HasFocus() then return end
        local itemID = tonumber(text:match("|Hitem:(%d+)"))
        if itemID then
            frame.search:ClearFocus()
            frame:UseItem(itemID, text)
        end
    end)
end

local function build_form(frame, detail)
    frame.scroll = UI.Scroll(detail)
    frame.scroll:SetPoint("TOPLEFT", 1, -(DETAIL_TOP + 1))
    frame.scroll:SetPoint("BOTTOMRIGHT", -1, FOOTER_HEIGHT + 1)
    local content = frame.scroll.content
    frame.qty = create_field(content, L["Quantity"], "1", 64, function() if frame.current then update_detail(frame) end end)
    frame.qty.input:SetText("1")
    frame.qty.input:SetNumeric(true)
    frame.qty.input:SetMaxLetters(2)
    frame.matsCheck = UI.Checkbox(content, L["I provide the materials"],
        function() return frame.mats end,
        function(value)
            frame.mats = value
            update_detail(frame)
        end)
    frame.tip = create_field(content, L["Tip (gold)"], "0", 90)
    frame.reagentHeader = W.Header(content, L["MATERIALS"])
    frame.matsNote = UI.Text(content, "", 11, "regular", C.muted)
    frame.reagents = {}
    frame.trackCheck = W.TrackCheckbox(content, L["Track materials"],
        function() return ns.db.orderTrack end,
        function(value) ns.db.orderTrack = value end)
end

local function build_footer(frame, detail)
    local footer = CreateFrame("Frame", nil, detail)
    footer:SetPoint("BOTTOMLEFT", 1, 1)
    footer:SetPoint("BOTTOMRIGHT", -1, 1)
    footer:SetHeight(FOOTER_HEIGHT)
    W.Line(footer, 0)
    frame.post = UI.Button(footer, L["Post order"], "primary", function() post(frame) end, 110, 28)
    frame.post:SetPoint("RIGHT", -12, 0)
    frame.message = UI.Text(footer, "", 11, "regular", C.muted)
    frame.message:SetPoint("LEFT", 12, 0)
    frame.message:SetPoint("RIGHT", frame.post, "LEFT", -8, 0)
    frame.message:SetWordWrap(true)
end

local function build_detail(frame, results)
    local header = W.Header(frame, L["NEW ORDER"])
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
    build_form(frame, detail)
    build_footer(frame, detail)
end

local function build(frame)
    frame.text, frame.mats = "", false
    frame.search = UI.Input(frame, L["Search recipes"], function(text)
        frame.text = strtrim(text or ""):lower()
        refresh(frame)
    end, 220, 28, "search")
    frame.search:SetPoint("TOPLEFT")
    build_drop(frame):SetPoint("LEFT", frame.search, "RIGHT", 10, 0)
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
    hook_links(frame)

    function frame:Select(id)
        self.selected = id
        set_message(self, "")
        refresh(self)
    end

    function frame:UseItem(itemID, link)
        set_dropped(self, itemID)
        local matches = ns.Orders:RecipesForItem(itemID)
        if #matches == 0 then
            set_message(self, string.format(L["Nobody in your guild shared a recipe for %s."], link or ns.Orders:ItemName(itemID)), C.warn)
            return
        end
        self.search:SetText(matches[1].name)
        self:Select(matches[1].id)
    end

    function frame:ShowRecipe(id)
        self.search:SetText("")
        set_dropped(self, nil)
        self:Select(id)
    end
end

local function on_show(frame)
    local pending = ns.pendingNewOrder
    ns.pendingNewOrder = nil
    if pending then frame:ShowRecipe(pending) else refresh(frame) end
end

ns.tabs.request = { title = L["New Order"], build = build, refresh = on_show }
