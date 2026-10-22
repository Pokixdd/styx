local _, ns = ...
local styx = styx

-- A finished trade with the other side of an order counts like mail: the crafted item closes your order as received,
-- your materials count as sent, and what you crafted for the requester marks their order done.
-- The trade window's items are read while it's open; ERR_TRADE_COMPLETE (UI_INFO_MESSAGE) says the trade went through.
local trade

local function partner()
    local name = ns.Call(NameUtil and NameUtil.GetUnmodifiedUnitFullName, "NPC")
    if name and not styx.IsSecret(name) then return name end
end

local function player_item(slot)
    local _, _, count, _, _, _, _, itemID = GetTradePlayerItemInfo(slot)
    return itemID, count
end

local function target_item(slot)
    local _, _, count, _, _, _, itemID = GetTradeTargetItemInfo(slot)
    return itemID, count
end

local function read(item)
    local items = {}
    for slot = 1, MAX_TRADABLE_ITEMS do
        local itemID, count = item(slot)
        if itemID and itemID > 0 then items[itemID] = (items[itemID] or 0) + math.max(count or 1, 1) end
    end
    return items
end

local function snapshot()
    if not trade then return end
    trade.partner = trade.partner or partner()
    trade.gave, trade.got = read(player_item), read(target_item)
end

styx:On("TRADE_SHOW", function()
    trade = {}
    snapshot()
end)
styx:On("TRADE_PLAYER_ITEM_CHANGED", snapshot)
styx:On("TRADE_TARGET_ITEM_CHANGED", snapshot)
styx:On("TRADE_ACCEPT_UPDATE", snapshot)
styx:On("UI_INFO_MESSAGE", function(_, message)
    if not trade or styx.IsSecret(message) or message ~= ERR_TRADE_COMPLETE then return end
    local done = trade
    trade = nil
    if not (done.partner and ns.db) then return end
    ns.Orders:Sent(done.partner, done.gave)
    for itemID in pairs(done.got) do ns.Orders:Arrived(done.partner, itemID) end
end)
