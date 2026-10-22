local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local ROW_HEIGHT    = 44
local DETAIL_WIDTH  = 300
local HEADER_TOP    = 44
local PANEL_TOP     = 64
local DETAIL_TOP    = 60
local FOOTER_HEIGHT = 48
local INFO_HEIGHT   = 26
local REAGENT_ROW   = 22
local CHECK_HEIGHT  = 22
local LOG_ROW       = 20
local DATE_WIDTH    = 92
local SECTION_GAP   = 12
local TEXT_INSET    = 110
local WHISPER_WIDTH = 64
local PAD           = 14

local FILTERS = {
    { value = "all", text = L["All orders"] },
    { value = "foryou", text = L["For you"] },
    { value = "mine", text = L["Your orders"] },
    { value = "history", text = L["History"] },
}

local EMPTY = {
    all = L["No craft orders yet. Post one under New Order."],
    foryou = L["Nothing for you right now. Orders for recipes you know show up here."],
    mine = L["You have no orders. Post one under New Order."],
    history = L["Finished, cancelled and expired orders you posted or crafted show up here for 90 days."],
}

local EVENTS = {
    posted = L["Posted"],
    accepted = L["Accepted by %s"],
    mailed = L["Materials sent to %s"],
    released = L["%s gave it back"],
    delivered = L["Sent to %s"],
    done = L["Done by %s"],
    received = L["Received from %s"],
    cancelled = L["Cancelled"],
    expired = L["Expired"],
}

local INFO = {
    { key = "status", label = L["Status"] },
    { key = "from", label = L["Requested by"] },
    { key = "quantity", label = L["Quantity"] },
    { key = "materials", label = L["Materials"] },
    { key = "tip", label = L["Tip"] },
    { key = "posted", label = L["Posted"] },
}

local function find(orders, key)
    for _, order in ipairs(orders) do
        if ns.Orders:Key(order) == key then return order end
    end
end

local function status_text(order)
    local O = ns.Orders
    if order.received then return L["Received"], C.good end
    if O:Owed(order) then return L["Mats owed"], C.bad end
    if O:Expired(order) then return L["Expired"], C.faint end
    if order.status == "open" then
        if O:Pending(order) then return L["Waiting"], C.muted end
        if not O:IsMine(order) and O:DeclinedByMe(order) then return L["Declined"], C.faint end
        return L["Open"], C.accent
    end
    if order.status == "accepted" then
        if order.delivered then return L["Sent"], C.good end
        return L["Accepted"], C.warn
    end
    if order.status == "done" then return L["Done"], O:IsMine(order) and C.warn or C.good end
    return L["Cancelled"], C.faint
end

local function status_detail(order)
    local text, color = status_text(order)
    if order.delivered and order.status == "accepted" then return string.format(L["Sent to %s"], order.from), color end
    if order.crafter and (order.status == "accepted" or order.status == "done") then
        text = string.format(L["%s by %s"], text, order.crafter)
    end
    return text, color
end

local function row_detail(order)
    local O = ns.Orders
    local who = order.from
    local owed = O:Owed(order)
    if owed then
        who = string.format(L["%s has your materials"], owed)
    elseif O:IsMine(order) then
        who = order.crafter and string.format(L["you, for %s"], order.crafter) or L["your order"]
    end
    return who .. "  ·  " .. O:Terms(order)
end

local function mailed_at(order, who)
    for i = #(order.log or {}), 1, -1 do
        local entry = order.log[i]
        if entry.e == "mailed" and entry.who == who then return entry.t end
    end
end

local function declined_names(order)
    local names = {}
    for name in pairs(order.declined) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ", ")
end

local function closed_hint(order)
    local O = ns.Orders
    if not O:IsMine(order) or order.received then return "" end
    local owed = O:Owed(order)
    if owed then
        local at = mailed_at(order, owed)
        return string.format(L["%s got your materials on %s and never delivered. Whisper them, or press Received once you have the item."],
            owed, at and O:Date(at) or "?")
    end
    if order.status == "done" then
        return string.format(L["%s marked it done. styx ticks Received when the item shows up in your mailbox, or press Received."],
            order.crafter or "?")
    end
    return ""
end

local function crafter_hint(order)
    local online = ns.Orders:IsOnline(order.from)
    if order.delivered then
        local text = string.format(L["You sent it to %s."], order.from)
        if not online then text = text .. " " .. L["styx tells them it's done once they're online."] end
        return text
    end
    local text = string.format(online and L["Craft it, then mail or trade it to %s: styx marks the order done."]
        or L["Craft it and mail it to %s: styx tells them once they're back online."], order.from)
    if order.mats then text = text .. " " .. (order.matsSent and L["The materials were sent to you."] or L["The materials come by mail or trade."]) end
    return text
end

local function hint(order)
    local O = ns.Orders
    if not O:IsActive(order) then return closed_hint(order) end
    if O:IsMine(order) then
        if order.status == "open" then
            local text = L["Waiting for a crafter. Guild members who know the recipe were notified."]
            if order.mats then text = text .. " " .. L["Once someone accepts, the mailbox fills in the mail to them."] end
            local declined = declined_names(order)
            if declined ~= "" then text = text .. " " .. string.format(L["Declined by %s."], declined) end
            return text
        end
        if order.mats and not order.matsSent then
            return string.format(L["Open the Send Mail tab at a mailbox: styx fills in the mail to %s. Trading works too."], order.crafter)
        end
        return string.format(L["%s is crafting it. styx ticks Received when it comes by mail or trade."], order.crafter)
    end
    if O:IsCrafter(order) then return crafter_hint(order) end
    if not O:IsOnline(order.from) then return string.format(L["%s is offline. You can answer when they're back."], order.from) end
    if order.status == "open" then
        local craftable = O:Craftable(order)
        if craftable == "maybe" then return L["Open your profession window once so styx knows your recipes."] end
        if not craftable then return L["You don't know this recipe."] end
    end
    return ""
end

-- primary, secondary = { text, fn, enabled } or nil
local function actions(order)
    local O = ns.Orders
    if O:IsMine(order) then
        local received
        if not order.received and (order.crafter or O:Holder(order)) then
            received = { L["Received"], function() O:MarkReceived(order) end, true }
        end
        if O:IsActive(order) then return received, { L["Cancel order"], function() O:Cancel(order) end, true } end
        return received, { L["Remove"], function() O:Remove(order) end, true }
    end
    if not O:IsActive(order) then return nil, { L["Remove"], function() O:Remove(order) end, true } end
    local online = O:IsOnline(order.from)
    if order.status == "open" then
        return { L["Accept"], function() O:Accept(order) end, online and not O:Pending(order) },
            { L["Decline"], function() O:Decline(order) end, not O:DeclinedByMe(order) }
    end
    if order.crafter == styx.PlayerName() then
        local primary = { L["Done"], function() O:Done(order) end, online and not O:Pending(order) }
        if ns.Craft:Count(order) > 0 then primary = { ns.Craft:Label(order), function() ns.Craft:Start(order) end, true } end
        return primary, { L["Decline"], function() O:Decline(order) end, online }
    end
end

local function counterpart(order)
    if ns.Orders:IsMine(order) then return order.crafter or ns.Orders:Holder(order) end
    return order.from
end

local function row_factory(frame)
    return function(list)
        local row = W.Row(list, frame)
        row.active = UI.Fill(row, C.accentSoft)
        row.icon = W.Icon(row, 26)
        row.icon:SetPoint("LEFT", 10, 0)
        row.status = UI.Text(row, "", 12, "medium")
        row.status:SetPoint("RIGHT", -12, 0)
        row.name = UI.Text(row, "", 13, "medium")
        row.name:SetPoint("BOTTOMLEFT", row.icon, "RIGHT", 10, 1)
        row.name:SetPoint("BOTTOMRIGHT", row, "RIGHT", -TEXT_INSET, 1)
        row.detail = UI.Text(row, "", 11, "regular", C.muted)
        row.detail:SetPoint("TOPLEFT", row.icon, "RIGHT", 10, -3)
        row.detail:SetPoint("TOPRIGHT", row, "RIGHT", -TEXT_INSET, -3)
        row:SetScript("OnClick", function(self)
            local _, _, link = ns.Orders:Display(self.item)
            if IsModifiedClick() and HandleModifiedItemClick(link) then return end
            frame:Select(ns.Orders:Key(self.item))
        end)
        row:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.item.item then GameTooltip:SetItemByID(self.item.item) else GameTooltip:SetSpellByID(self.item.recipe) end
            GameTooltip:Show()
        end)
        row:HookScript("OnLeave", function() GameTooltip:Hide() end)
        return row
    end
end

local function update_row(row, order, index)
    row.item = order
    row.stripe:SetShown(index % 2 == 0)
    row.active:SetShown(row.frame.selected == ns.Orders:Key(order))
    local _, icon = ns.Orders:Display(order)
    row.icon:SetTexture(icon)
    row.name:SetText(ns.Orders:Title(order))
    row.detail:SetText(row_detail(order))
    local text, color = status_text(order)
    row.status:SetText(text)
    row.status:SetTextColor(unpack(color))
end

local function place(frame, region, height, gap)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", PAD, -frame.y)
    region:SetPoint("TOPRIGHT", -PAD, -frame.y)
    frame.y = frame.y + height + (gap or 0)
end

local function create_info(parent, label)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(INFO_HEIGHT)
    row.label = UI.Text(row, label, 12, "regular", C.muted)
    row.label:SetPoint("LEFT")
    row.value = UI.Text(row, "", 12, "medium")
    row.value:SetPoint("RIGHT")
    row.value:SetPoint("LEFT", row.label, "RIGHT", 12, 0)
    row.value:SetJustifyH("RIGHT")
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

local function create_log(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(LOG_ROW)
    row.date = UI.Text(row, "", 11, "regular", C.faint)
    row.date:SetPoint("LEFT")
    row.date:SetWidth(DATE_WIDTH)
    row.text = UI.Text(row, "", 12)
    row.text:SetPoint("LEFT", DATE_WIDTH, 0)
    row.text:SetPoint("RIGHT")
    return row
end

local function event_text(entry)
    local format = EVENTS[entry.e] or entry.e
    if not format:find("%s", 1, true) then return format end
    local who = entry.who == styx.PlayerName() and L["you"] or entry.who or "?"
    return string.format(format, who)
end

local function fill_log(frame, order)
    local content, log = frame.scroll.content, order.log or {}
    frame.logHeader:SetShown(#log > 0)
    if #log > 0 then
        frame.y = frame.y + SECTION_GAP
        place(frame, frame.logHeader, 18)
    end
    for i, entry in ipairs(log) do
        local row = frame.logRows[i] or create_log(content)
        frame.logRows[i] = row
        row.date:SetText(ns.Orders:Date(entry.t))
        row.text:SetText(event_text(entry))
        row:Show()
        place(frame, row, LOG_ROW)
    end
    for i = #log + 1, #frame.logRows do frame.logRows[i]:Hide() end
end

local function fill_info(frame, order)
    local O, values = ns.Orders, {}
    local status, color = status_detail(order)
    values.status = status
    values.from = O:IsMine(order) and L["you"] or order.from
    values.quantity = tostring(order.qty)
    if order.mats then
        values.materials = order.matsSent and L["provided, sent"] or L["provided by the requester"]
    else
        values.materials = L["from the crafter"]
    end
    values.tip = order.tip > 0 and O:Money(order.tip) or L["none"]
    values.posted = O:Ago(order.created)
    for _, info in ipairs(INFO) do
        local row = frame.info[info.key]
        row.value:SetText(values[info.key])
        row.value:SetTextColor(unpack(info.key == "status" and color or C.text))
        place(frame, row, INFO_HEIGHT)
    end
end

local function fill_reagents(frame, order)
    local content = frame.scroll.content
    local needs = ns.Orders:Needs(order.reagents or ns.Orders:Reagents(order.recipe), order.qty)
    frame.reagentHeader:SetShown(#needs > 0)
    if #needs > 0 then
        frame.y = frame.y + SECTION_GAP
        place(frame, frame.reagentHeader, 18)
    end
    for i, need in ipairs(needs) do
        local row = frame.reagents[i] or create_reagent(content)
        frame.reagents[i] = row
        row.icon:SetTexture(ns.Orders:ItemIcon(need.item))
        row.name:SetText(ns.Orders:ItemName(need.item))
        row.count:SetText(string.format("%d / %d", need.have, need.count))
        row.count:SetTextColor(unpack(need.have >= need.count and C.good or C.muted))
        row:Show()
        place(frame, row, REAGENT_ROW)
    end
    for i = #needs + 1, #frame.reagents do frame.reagents[i]:Hide() end
    local track = #needs > 0 and ns.Orders:NeedsMats(order) and ns.Track:Available()
    frame.track:SetShown(track)
    if track then
        frame.y = frame.y + SECTION_GAP
        place(frame, frame.track, CHECK_HEIGHT)
        frame.track:Refresh()
    end
end

local function set_button(button, spec)
    button:SetShown(spec ~= nil)
    if not spec then return end
    button:SetLabel(spec[1])
    button.action = spec[2]
    button:SetEnabled(spec[3] and true or false)
end

local function update_footer(frame, order)
    local primary, secondary = nil, nil
    if order then primary, secondary = actions(order) end
    set_button(frame.primary, primary)
    set_button(frame.secondary, secondary)
    frame.secondary:ClearAllPoints()
    if primary then
        frame.secondary:SetPoint("RIGHT", frame.primary, "LEFT", -8, 0)
    else
        frame.secondary:SetPoint("RIGHT", -12, 0)
    end
    local other = order and counterpart(order)
    frame.whisper:SetShown(other ~= nil)
    frame.whisper:SetEnabled(other ~= nil and ns.Orders:IsOnline(other))
    frame.whisper.target = other
end

local function update_detail(frame)
    local order = frame.current
    frame.detailIcon:SetShown(order ~= nil)
    for _, info in ipairs(INFO) do frame.info[info.key]:SetShown(order ~= nil) end
    frame.hint:SetShown(order ~= nil)
    update_footer(frame, order)
    if not order then
        frame.detailName:SetText(L["No order selected"])
        frame.detailSub:SetText("")
        frame.reagentHeader:Hide()
        frame.track:Hide()
        frame.logHeader:Hide()
        for _, row in ipairs(frame.reagents) do row:Hide() end
        for _, row in ipairs(frame.logRows) do row:Hide() end
        return
    end
    local _, icon = ns.Orders:Display(order)
    frame.detailIcon:SetTexture(icon)
    frame.detailName:SetText(ns.Orders:Title(order))
    frame.detailSub:SetText(ns.ProfessionName(order.prof))
    frame.y = PAD
    fill_info(frame, order)
    fill_reagents(frame, order)
    fill_log(frame, order)
    frame.hint:SetText(hint(order))
    frame.y = frame.y + SECTION_GAP
    place(frame, frame.hint, 0)
    frame.y = frame.y + frame.hint:GetStringHeight()
    frame.scroll.content:SetHeight(frame.y + PAD)
end

local function refresh(frame)
    if not frame.list then return end
    local orders = ns.Orders:List(frame.filter)
    if not find(orders, frame.selected) then frame.selected = orders[1] and ns.Orders:Key(orders[1]) end
    frame.current = find(orders, frame.selected)
    frame.count:SetText(string.format(L["%d ORDERS"], #orders))
    frame.list:SetData(orders)
    frame.empty:SetShown(#orders == 0)
    frame.empty:SetText(EMPTY[frame.filter])
    frame.filterDrop:Refresh()
    frame.popups:Refresh()
    update_detail(frame)
end

local function run(frame, button)
    if button.action then button.action() end
    refresh(frame)
end

local function build_toolbar(frame)
    frame.filterDrop = UI.Dropdown(frame, FILTERS,
        function() return frame.filter end,
        function(value)
            frame.filter, frame.selected = value, nil
            refresh(frame)
        end, 160)
    frame.filterDrop:SetPoint("TOPLEFT")
    frame.popups = UI.Chip(frame, L["Popups"],
        function() return ns.db.orderPopups end,
        function(value) ns.db.orderPopups = value end)
    frame.popups:SetPoint("LEFT", frame.filterDrop, "RIGHT", 10, 0)
    frame.new = UI.Button(frame, L["New order"], "primary", function() ns.ShowNewOrder() end, 110, 28)
    frame.new:SetPoint("TOPRIGHT")
end

local function build_detail(frame, list)
    local header = W.Header(frame, L["ORDER"])
    header:SetPoint("TOPLEFT", list, "TOPRIGHT", 16, PANEL_TOP - HEADER_TOP)
    local detail = UI.Panel(frame, C.panel)
    detail:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, 0)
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
    frame.primary = UI.Button(footer, "", "primary", nil, 96, 28)
    frame.primary:SetPoint("RIGHT", -12, 0)
    frame.primary:SetScript("OnClick", function(self) run(frame, self) end)
    frame.secondary = UI.Button(footer, "", nil, nil, 96, 28)
    frame.secondary:SetScript("OnClick", function(self) run(frame, self) end)
    frame.whisper = UI.Button(footer, L["Whisper"], nil, function(self) W.Whisper(self.target) end, WHISPER_WIDTH, 28)
    frame.whisper:SetPoint("LEFT", 12, 0)

    frame.scroll = UI.Scroll(detail)
    frame.scroll:SetPoint("TOPLEFT", 1, -(DETAIL_TOP + 1))
    frame.scroll:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 0)
    local content = frame.scroll.content
    frame.info = {}
    for _, info in ipairs(INFO) do frame.info[info.key] = create_info(content, info.label) end
    frame.reagentHeader = W.Header(content, L["MATERIALS"])
    frame.reagents = {}
    frame.track = W.TrackCheckbox(content, L["Track materials"],
        function() return frame.current ~= nil and ns.Track:IsTracked(frame.current.recipe) end,
        function(value) if frame.current then ns.Track:SetOrder(frame.current, value) end end)
    frame.logHeader = W.Header(content, L["HISTORY"])
    frame.logRows = {}
    frame.hint = UI.Text(content, "", 12, "regular", C.muted)
    frame.hint:SetWordWrap(true)
end

local function build(frame)
    frame.filter = "all"
    build_toolbar(frame)
    frame.count = W.Header(frame, "")
    frame.count:SetPoint("TOPLEFT", 4, -HEADER_TOP)
    local list = UI.Panel(frame, C.panel)
    list:SetPoint("TOPLEFT", 0, -PANEL_TOP)
    list:SetPoint("BOTTOMRIGHT", -(DETAIL_WIDTH + 12), 0)
    frame.list = UI.List(list, ROW_HEIGHT, row_factory(frame), update_row)
    frame.list:SetPoint("TOPLEFT", 1, -1)
    frame.list:SetPoint("BOTTOMRIGHT", -1, 1)
    frame.empty = UI.Message(list, "", 40)
    build_detail(frame, list)

    function frame:Select(key)
        self.selected = key
        refresh(self)
    end
end

local function on_show(frame)
    local pending = ns.pendingOrder
    ns.pendingOrder = nil
    if pending then
        local order = ns.db.orders[pending]
        frame.filter = (order and ns.Orders:Rank(order) == 5) and "history" or "all"
        frame.selected = pending
    end
    refresh(frame)
end

ns.tabs.orders = { title = L["Orders"], build = build, refresh = on_show }
