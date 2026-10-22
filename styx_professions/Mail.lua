local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local Mail = {}
ns.Mail = Mail

local PANEL_WIDTH = 290
local HEADER      = 50
local ROW_HEIGHT  = 44
local FOOTER      = 40
local MAX_ROWS    = 4
local NAME_INSET  = 98

local panel, lastFill, pendingSend

local function recipient(order)
    if ns.Orders:IsMine(order) then return order.crafter end
    return order.from
end

-- What there is to mail: materials for your active orders, and what you craft for others (not sent yet).
-- Orders with a recipient first.
function Mail:Orders()
    local list, O = {}, ns.Orders
    for _, order in pairs(ns.db.orders) do
        if O:IsActive(order) and (O:IsMine(order) and order.mats and not order.matsSent or O:IsCrafter(order) and not order.delivered) then
            list[#list + 1] = order
        end
    end
    table.sort(list, function(a, b)
        if (recipient(a) ~= nil) ~= (recipient(b) ~= nil) then return recipient(a) ~= nil end
        return a.created > b.created
    end)
    return list
end

-- What the mail carries: the materials of your order, or the items you crafted for someone.
-- Second value: why styx can't attach them itself.
local function contents(order)
    if ns.Orders:IsMine(order) then
        local reagents = order.reagents or ns.Orders:Reagents(order.recipe)
        return ns.Orders:Needs(reagents, order.qty),
            reagents == nil and L["styx doesn't know the materials: attach them yourself, then click Send."] or nil
    end
    if not order.item then return {}, L["styx doesn't know the crafted item: attach it yourself, then click Send."] end
    return { { item = order.item, count = order.qty * ns.Orders:Yield(order.recipe) } }
end

local function stacks(itemID)
    local list = {}
    for bag = BACKPACK_CONTAINER, NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == itemID and not info.isLocked and not info.isBound then
                list[#list + 1] = { bag = bag, slot = slot, count = info.stackCount }
            end
        end
    end
    table.sort(list, function(a, b) return a.count > b.count end)
    return list
end

local function attachments()
    local counts, free = {}, {}
    for index = 1, ATTACHMENTS_MAX_SEND do
        if HasSendMailItem(index) then
            local _, itemID, _, count = GetSendMailItem(index)
            if itemID then counts[itemID] = (counts[itemID] or 0) + (count or 1) end
        else
            free[#free + 1] = index
        end
    end
    return counts, free
end

local function attach(stack, amount, index)
    ClearCursor()
    if amount < stack.count then
        C_Container.SplitContainerItem(stack.bag, stack.slot, amount)
    else
        C_Container.PickupContainerItem(stack.bag, stack.slot)
    end
    ClickSendMailItemButton(index)
    if CursorHasItem() then
        ClearCursor()
        return false
    end
    return true
end

-- Fills in To and Subject and attaches the materials (or what you crafted) from your bags; what is already attached
-- counts. Only edit boxes and item APIs are touched, never SendMail: the player clicks Blizzard's Send button.
function Mail:Fill(order)
    local to = recipient(order)
    if not (SendMailFrame and SendMailFrame:IsShown() and to) then return nil end
    SendMailNameEditBox:SetText(to)
    SendMailSubjectEditBox:SetText(ns.Orders:Subject(order))
    lastFill = { key = ns.Orders:Key(order), recipient = to }
    local needs, unknown = contents(order)
    local result = { attached = 0, missing = {}, failed = {}, unknown = unknown }
    local counts, free = attachments()
    for _, need in ipairs(needs) do
        local remaining = need.count - (counts[need.item] or 0)
        for _, stack in ipairs(stacks(need.item)) do
            if remaining <= 0 then break end
            if #free == 0 then
                result.full = true
                break
            end
            local amount = math.min(stack.count, remaining)
            if attach(stack, amount, free[1]) then
                table.remove(free, 1)
                result.attached = result.attached + 1
            else
                result.failed[#result.failed + 1] = { item = need.item, count = amount }
            end
            remaining = remaining - amount
        end
        if remaining > 0 then result.missing[#result.missing + 1] = { item = need.item, count = remaining } end
    end
    return result
end

local function item_list(list)
    local parts = {}
    for _, entry in ipairs(list) do parts[#parts + 1] = string.format("%dx %s", entry.count, ns.Orders:ItemName(entry.item)) end
    return table.concat(parts, ", ")
end

local function report(result)
    if not result then return L["Open the Send Mail tab first."], C.warn end
    if result.unknown then return result.unknown, C.warn end
    local problems = {}
    if #result.missing > 0 then problems[#problems + 1] = string.format(L["Not in your bags: %s."], item_list(result.missing)) end
    if #result.failed > 0 then problems[#problems + 1] = string.format(L["Attach yourself: %s."], item_list(result.failed)) end
    if result.full then problems[#problems + 1] = L["No free attachment slot left."] end
    if #problems > 0 then return table.concat(problems, " "), C.warn end
    return L["Ready: check the mail, then click Send."], C.good
end

function Mail:Click(order)
    local text, color = report(self:Fill(order))
    panel.status:SetText(text)
    panel.status:SetTextColor(unpack(color))
end

local function create_row(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row.icon = W.Icon(row, 26)
    row.icon:SetPoint("LEFT", 12, 0)
    row.fill = UI.Button(row, L["Fill mail"], "primary", function() Mail:Click(row.order) end, 78, 24)
    row.fill:SetPoint("RIGHT", -12, 0)
    row.name = UI.Text(row, "", 13, "medium")
    row.name:SetPoint("BOTTOMLEFT", row.icon, "RIGHT", 10, 1)
    row.name:SetPoint("BOTTOMRIGHT", row, "RIGHT", -NAME_INSET, 1)
    row.detail = UI.Text(row, "", 11, "regular", C.muted)
    row.detail:SetPoint("TOPLEFT", row.icon, "RIGHT", 10, -3)
    row.detail:SetPoint("TOPRIGHT", row, "RIGHT", -NAME_INSET, -3)
    return row
end

local function update_row(row, order)
    row.order = order
    local _, icon = ns.Orders:Display(order)
    row.icon:SetTexture(icon)
    row.name:SetText(ns.Orders:Title(order))
    if ns.Orders:IsMine(order) then
        row.detail:SetText(order.crafter and string.format(L["materials to %s"], order.crafter) or L["waiting for a crafter"])
        row.fill:SetEnabled(order.crafter ~= nil)
        return
    end
    local crafted = not order.item or (ns.Call(C_Item and C_Item.GetItemCount, order.item) or 0) > 0
    row.detail:SetText(string.format(crafted and L["for %s"] or L["for %s  ·  craft it first"], order.from))
    row.fill:SetEnabled(crafted)
end

local function build()
    panel = UI.Panel(SendMailFrame, C.window)
    panel:SetPoint("BOTTOMLEFT", MailFrame, "BOTTOMRIGHT", 4, 0)
    panel:SetSize(PANEL_WIDTH, HEADER + FOOTER)
    local title = UI.Text(panel, "styx  ·  " .. L["craft orders"], 13, "semibold")
    title:SetPoint("TOPLEFT", 12, -12)
    local hint = UI.Text(panel, L["styx fills in the mail, you click Send."], 11, "regular", C.muted)
    hint:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -3)
    panel.status = UI.Text(panel, "", 11, "regular", C.muted)
    panel.status:SetPoint("BOTTOMLEFT", 12, 14)
    panel.status:SetPoint("BOTTOMRIGHT", -12, 14)
    panel.status:SetWordWrap(true)
    panel.rows = {}
end

function Mail:Refresh()
    if not (SendMailFrame and MailFrame) then return end
    local orders = self:Orders()
    if #orders == 0 and not panel then return end
    if not panel then build() end
    local count = math.min(#orders, MAX_ROWS)
    for i = 1, count do
        local row = panel.rows[i] or create_row(panel)
        panel.rows[i] = row
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -(HEADER + (i - 1) * ROW_HEIGHT))
        row:SetPoint("TOPRIGHT", 0, -(HEADER + (i - 1) * ROW_HEIGHT))
        update_row(row, orders[i])
        row:Show()
    end
    for i = count + 1, #panel.rows do panel.rows[i]:Hide() end
    panel:SetHeight(HEADER + count * ROW_HEIGHT + FOOTER)
    panel:SetShown(count > 0)
end

function Mail:Panel()
    return panel
end

-- A crafted item in your inbox from the crafter of one of your orders closes it as received.
local function scan_inbox()
    if not ns.Orders:Awaiting() then return end
    for index = 1, GetInboxNumItems() do
        local _, _, sender, _, _, _, _, itemCount = GetInboxHeaderInfo(index)
        local from = styx.ShortName(sender)
        if from and (itemCount or 0) > 0 then
            for slot = 1, ATTACHMENTS_MAX_RECEIVE do
                local _, itemID = GetInboxItem(index, slot)
                if itemID then ns.Orders:Arrived(from, itemID) end
            end
        end
    end
end

if SendMail then
    hooksecurefunc("SendMail", function(to)
        local filled = lastFill and ns.SameName(styx.ShortName(to), lastFill.recipient) and lastFill.key or nil
        pendingSend = { recipient = to, items = (attachments()), filled = filled }
    end)
end

styx:On("MAIL_SHOW", function()
    if panel then panel.status:SetText("") end
    Mail:Refresh()
end)
styx:On("MAIL_INBOX_UPDATE", scan_inbox)
styx:On("MAIL_CLOSED", function() lastFill, pendingSend = nil, nil end)
styx:On("MAIL_FAILED", function() pendingSend = nil end)
styx:On("MAIL_SEND_SUCCESS", function()
    local sent = pendingSend
    pendingSend, lastFill = nil, nil
    if sent then ns.Orders:Sent(styx.ShortName(sent.recipient), sent.items, sent.filled) end
end)

local function refresh_open()
    if MailFrame and MailFrame:IsShown() then Mail:Refresh() end
end

styx:On("BAG_UPDATE_DELAYED", refresh_open)
styx.RegisterCallback("styx_professions.mail", "PROFESSIONS_CHANGED", refresh_open)
