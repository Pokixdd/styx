local ADDON_NAME, ns = ...
local styx = styx
local L = styx.L

local Orders = {}
ns.Orders = Orders

local LOGIN_DELAY  = 10
local GROUP_DELAY  = 2
local REPLY_GAP    = 30
local PENDING_GAP  = 30
local ORDER_TTL    = 7 * 24 * 60 * 60
local CLOSED_TTL   = 3 * 24 * 60 * 60
local HISTORY_TTL  = 90 * 24 * 60 * 60
local MAX_FUTURE   = 60 * 60
local MAX_ACTIVE   = 10
local MAX_SHARED   = 30
local MAX_REAGENTS = 12
local MAX_NAME     = 48
local MAX_LOG      = 20
local MAX_ID       = 2 ^ 53
local MAX_INT      = 2 ^ 31 - 1

Orders.MAX_QUANTITY = 20

-- styx_professionsDB.orders[from .. "#" .. id]; the requester's copy is the truth, everyone else caches it:
-- { id, from, recipe, prof, item, qty, mats, tip, status, crafter, rev, created, updated, matsSent,
--   reagents = { itemID, count, ... } per craft, never sent: declined = { [name] = true }, received = time,
--   delivered = time (you crafted it and mailed or traded it to the requester),
--   log = { { t, e = posted|accepted|mailed|released|delivered|done|received|cancelled|expired, who }, ... } }
-- id: GetServerTime() * 100 + n. status: open -> accepted -> done, or cancelled / expired (7 days after created).
-- Kept: active orders, your orders whose materials a crafter still has, 90 days of orders you posted or crafted,
-- 3 days of everyone else's closed orders.
--
-- ord.put   requester -> GUILD and the group (whispers styx users when the rank can't speak in guild), on every change:
--           { id, r = recipe spellID, p = skill line, i = itemID, q = crafts, m = mats provided, t = tip copper,
--             s = status, c = crafter, v = rev, at = created, ms = mats mailed, rg = reagents }
-- ord.list  GUILD and the group at login / group join, WHISPER with reply = true as the answer, BULK:
--           { o = { order, ... }, reply } all of the sender's orders; replaces what receivers cached from them.
-- ord.act   crafter -> requester WHISPER: { id, a = "accept" | "decline" | "done", rg = reagents }
--           the requester decides and answers with ord.put.
local ACTIVE = { open = true, accepted = true }
local STATUS = { open = true, accepted = true, done = true, cancelled = true, expired = true }

local server_time = GetServerTime or time
local lastStamp, sequence = 0, 0
local replied = {}

local function order_key(from, id)
    return from .. "#" .. id
end

local function int(value, min, max)
    value = tonumber(value)
    if value and value == math.floor(value) and value >= min and value <= max then return value end
end

local function clean_name(value)
    if type(value) ~= "string" or value == "" or #value > MAX_NAME or value:find("[%c|]") then return nil end
    return value
end

local function clean_reagents(list)
    if type(list) ~= "table" or #list == 0 or #list % 2 ~= 0 or #list > MAX_REAGENTS * 2 then return nil end
    local out = {}
    for i = 1, #list do
        out[i] = int(list[i], 1, MAX_INT)
        if not out[i] then return nil end
    end
    return out
end

local function grouped(name)
    return ns.Call(UnitInParty, name) == true or ns.Call(UnitInRaid, name) ~= nil
end

local function trusted(sender)
    return styx.Guild:Get(sender) ~= nil or grouped(sender)
end

local function whisper_target(name)
    local member = styx.Guild:Get(name)
    return member and member.full or name
end

local function group_channel()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup(LE_PARTY_CATEGORY_HOME) then return "PARTY" end
end

function Orders:IsOnline(name)
    if not name then return false end
    local member = styx.Guild:Get(name)
    if member and member.online then return true end
    return grouped(name) and ns.Call(UnitIsConnected, name) ~= false
end

local function broadcast(kind, payload, priority)
    local sent = false
    if IsInGuild() then
        if C_GuildInfo.CanSpeakInGuildChat() then
            sent = styx.Comm:Send(kind, payload, "GUILD", nil, priority)
        else
            for name in pairs(styx.Guild.users) do
                if Orders:IsOnline(name) then sent = styx.Comm:Whisper(whisper_target(name), kind, payload, priority) or sent end
            end
        end
    end
    local channel = group_channel()
    if channel then sent = styx.Comm:Send(kind, payload, channel, nil, priority) or sent end
    return sent
end

local function pack(order)
    return {
        id = order.id, r = order.recipe, p = order.prof, i = order.item, q = order.qty, m = order.mats or nil,
        t = order.tip > 0 and order.tip or nil, s = order.status, c = order.crafter, v = order.rev, at = order.created,
        ms = order.matsSent or nil, rg = order.reagents,
    }
end

local function unpack_order(from, wire)
    if type(wire) ~= "table" then return nil end
    local order = {
        from = from, id = int(wire.id, 1, MAX_ID), recipe = int(wire.r, 1, MAX_INT), prof = int(wire.p, 1, MAX_INT),
        item = int(wire.i, 1, MAX_INT), qty = int(wire.q, 1, Orders.MAX_QUANTITY), mats = wire.m == true,
        tip = int(wire.t or 0, 0, MAX_INT), status = STATUS[wire.s] and wire.s or nil, crafter = clean_name(wire.c),
        rev = int(wire.v, 1, MAX_INT), created = int(wire.at, 1, server_time() + MAX_FUTURE), matsSent = wire.ms == true,
        reagents = clean_reagents(wire.rg),
    }
    if not (order.id and order.recipe and order.prof and order.qty and order.tip and order.status and order.rev
        and order.created) then return nil end
    if order.status == "open" then
        order.crafter = nil
    elseif (order.status == "accepted" or order.status == "done") and not order.crafter then
        return nil
    end
    return order
end

local function touch(order)
    order.rev = order.rev + 1
    order.updated = server_time()
end

local function add_log(order, event, who, at)
    order.log = order.log or {}
    table.insert(order.log, { t = at or server_time(), e = event, who = who })
    if #order.log > MAX_LOG then table.remove(order.log, 1) end
end

-- Someone else's order: what changed since the copy you had, as history entries.
local function log_changes(order, old)
    if not old then
        add_log(order, "posted", nil, order.created)
        if order.crafter then add_log(order, "accepted", order.crafter) end
        if order.matsSent then add_log(order, "mailed", order.crafter) end
        if not ACTIVE[order.status] then add_log(order, order.status, order.crafter) end
        return
    end
    if old.crafter and old.crafter ~= order.crafter then add_log(order, "released", old.crafter) end
    if order.crafter and order.crafter ~= old.crafter then add_log(order, "accepted", order.crafter) end
    if order.matsSent and not old.matsSent then add_log(order, "mailed", order.crafter) end
    if order.status ~= old.status and not ACTIVE[order.status] then add_log(order, order.status, order.crafter) end
end

local function store(order)
    local key = order_key(order.from, order.id)
    local old = ns.db.orders[key]
    if old and old.rev >= order.rev then return nil end
    order.declined = old and old.declined or {}
    order.log, order.received, order.delivered = old and old.log, old and old.received, old and old.delivered
    order.updated = server_time()
    log_changes(order, old)
    ns.db.orders[key] = order
    return order, old
end

----------------------------------------------------------------------------------------------------
-- Lookups
----------------------------------------------------------------------------------------------------
function Orders:Key(order)
    return order_key(order.from, order.id)
end

function Orders:IsMine(order)
    return order.from == styx.PlayerName()
end

function Orders:IsActive(order)
    return ACTIVE[order.status] == true and not self:Expired(order)
end

function Orders:Expired(order)
    if ACTIVE[order.status] and server_time() - order.created > ORDER_TTL then
        order.status, order.updated = "expired", server_time()
        add_log(order, "expired")
    end
    return order.status == "expired"
end

-- The crafter who has the materials you mailed and hasn't finished: mailed to them, no "done" from them since.
function Orders:Holder(order)
    if not self:IsMine(order) or order.received then return nil end
    local holder
    for _, entry in ipairs(order.log or {}) do
        if entry.e == "mailed" then
            holder = entry.who
        elseif entry.e == "done" and entry.who == holder then
            holder = nil
        end
    end
    return holder
end

-- Holder who is no longer working on the order (gave it back, it expired or you cancelled): they owe you.
function Orders:Owed(order)
    local holder = self:Holder(order)
    if holder and not (ACTIVE[order.status] and order.crafter == holder and not self:Expired(order)) then return holder end
end

function Orders:Involved(order)
    local me = styx.PlayerName()
    if self:IsMine(order) or order.crafter == me then return true end
    for _, entry in ipairs(order.log or {}) do
        if entry.who == me then return true end
    end
    return false
end

-- Your orders a crafter still has to deliver.
function Orders:Awaiting()
    for _, order in pairs(ns.db.orders) do
        if self:IsMine(order) and not order.received and (order.crafter or self:Holder(order)) then return true end
    end
    return false
end

-- Someone else's accepted order that you craft.
function Orders:IsCrafter(order)
    return order.status == "accepted" and order.crafter == styx.PlayerName() and self:IsActive(order)
end

-- You still have to get the materials: your order with materials not mailed yet, or one you craft with your own.
function Orders:NeedsMats(order)
    if not self:IsActive(order) then return false end
    if self:IsMine(order) then return order.mats and not order.matsSent end
    return not order.mats and self:IsCrafter(order)
end

function Orders:DeclinedByMe(order)
    return order.declined[styx.PlayerName()] == true
end

function Orders:Pending(order)
    return order.pending ~= nil and GetTime() - order.pending < PENDING_GAP
end

function Orders:Ago(stamp)
    return ns.Ago(stamp and (stamp + time() - server_time()))
end

function Orders:Date(stamp)
    return date(L["%d %b %H:%M"], stamp + time() - server_time())
end

local function contains(list, value)
    for _, entry in ipairs(list or {}) do
        if entry == value then return true end
    end
    return false
end

-- "known" when your scanned recipes (or the spellbook) have it, "maybe" when you have the profession
-- but never opened its window, nil when you can't craft it.
function Orders:Craftable(order)
    local prof = ns.Own().profs[order.prof]
    if prof and contains(prof.recipes, order.recipe) then return "known" end
    if ns.Call(C_SpellBook and C_SpellBook.IsSpellKnown, order.recipe) then return "known" end
    if prof and not prof.recipes then return "maybe" end
end

local products = {}

function Orders:Product(recipeID)
    local cached = products[recipeID]
    if cached ~= nil then return cached or nil end
    local schematic = ns.TradeSkill("GetRecipeSchematic", recipeID, false)
    local itemID = type(schematic) == "table" and ns.Int(schematic.outputItemID)
    if not itemID then
        local output = ns.TradeSkill("GetRecipeOutputItemData", recipeID)
        itemID = type(output) == "table" and ns.Int(output.itemID)
    end
    products[recipeID] = itemID or false
    return itemID or nil
end

-- Items one craft makes.
function Orders:Yield(recipeID)
    local schematic = ns.TradeSkill("GetRecipeSchematic", recipeID, false)
    local yield = type(schematic) == "table" and ns.Int(schematic.quantityMin)
    return yield and yield > 0 and yield or 1
end

function Orders:Reagents(recipeID)
    local schematic = ns.TradeSkill("GetRecipeSchematic", recipeID, false)
    if type(schematic) ~= "table" or type(schematic.reagentSlotSchematics) ~= "table" then return nil end
    local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
    local list = {}
    for _, slot in ipairs(schematic.reagentSlotSchematics) do
        local reagent = type(slot.reagents) == "table" and slot.reagents[1]
        local itemID, count = reagent and ns.Int(reagent.itemID), ns.Int(slot.quantityRequired)
        if itemID and count and count > 0 and slot.required ~= false and (not basic or slot.reagentType == basic) then
            list[#list + 1] = itemID
            list[#list + 1] = count
        end
    end
    return clean_reagents(list)
end

-- { { item, count, have }, ... } for qty crafts
function Orders:Needs(reagents, qty)
    local list = {}
    for i = 1, #(reagents or {}), 2 do
        local itemID = reagents[i]
        list[#list + 1] = { item = itemID, count = reagents[i + 1] * (qty or 1),
            have = ns.Call(C_Item and C_Item.GetItemCount, itemID) or 0 }
    end
    return list
end

local itemLoads = {}

local function load_item(itemID)
    if itemID and not itemLoads[itemID] then
        itemLoads[itemID] = "loading"
        ns.Call(C_Item and C_Item.RequestLoadItemDataByID, itemID)
    end
end

function Orders:ItemName(itemID)
    local name = ns.Call(C_Item and C_Item.GetItemNameByID, itemID)
    if not name then load_item(itemID) end
    return name or string.format(L["Item %d"], itemID)
end

function Orders:ItemIcon(itemID)
    return ns.Call(C_Item and C_Item.GetItemIconByID, itemID) or ns.UNKNOWN_ICON
end

function Orders:Display(order)
    local recipe = ns.RecipeInfo(order.recipe)
    if not order.item then return recipe.name, recipe.icon end
    local name, link, _, _, _, _, _, _, _, icon = ns.Call(C_Item and C_Item.GetItemInfo, order.item)
    if not name then load_item(order.item) end
    return name or recipe.name, icon or ns.Call(C_Item and C_Item.GetItemIconByID, order.item) or recipe.icon, link
end

function Orders:Title(order)
    local name = self:Display(order)
    return order.qty > 1 and string.format("%s x%d", name, order.qty) or name
end

function Orders:Link(order)
    local name, _, link = self:Display(order)
    link = link or ns.TradeSkill("GetRecipeLink", order.recipe) or name
    return order.qty > 1 and string.format("%s x%d", link, order.qty) or link
end

function Orders:Money(copper)
    return ns.Call(C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString, copper) or ns.Call(GetMoneyString, copper)
        or tostring(copper)
end

function Orders:Terms(order)
    local parts = { order.mats and L["mats provided"] or L["crafter's mats"] }
    if order.tip > 0 then parts[#parts + 1] = string.format(L["tip %s"], self:Money(order.tip)) end
    return table.concat(parts, "  ·  ")
end

function Orders:Subject(order)
    return string.format(L["styx order: %s"], self:Title(order))
end

-- Gold as typed ("2", "2.5", "2,5") to copper; nil when it isn't a number.
function Orders:ParseGold(text)
    text = strtrim(text or ""):gsub(",", ".")
    if text == "" then return 0 end
    local value = tonumber(text)
    if not value or value < 0 or value ~= value then return nil end
    return int(math.floor(value * COPPER_PER_GOLD + 0.5), 0, MAX_INT)
end

----------------------------------------------------------------------------------------------------
-- Lists for the UI
----------------------------------------------------------------------------------------------------
-- 1 you can take it, 2 you craft it, 3 your open orders and materials owed to you, 4 other open orders, 5 closed
function Orders:Rank(order)
    if not self:IsActive(order) then return self:Owed(order) and 3 or 5 end
    if self:IsMine(order) then return 3 end
    if order.status == "accepted" then return order.crafter == styx.PlayerName() and 2 or 4 end
    if self:DeclinedByMe(order) or not self:Craftable(order) then return 4 end
    return 1
end

local function keep(self, order, rank, filter)
    if filter == "history" then return not self:IsActive(order) and self:Involved(order) end
    if filter == "foryou" then return rank <= 2 end
    if filter == "mine" then return rank < 5 and self:IsMine(order) end
    return rank < 5
end

-- filter: "all" (active + owed), "foryou", "mine" or "history" (closed orders you posted or crafted, newest first)
function Orders:List(filter)
    local list, rank = {}, {}
    for _, order in pairs(ns.db.orders) do
        local r = self:Rank(order)
        if keep(self, order, r, filter) then
            rank[order] = filter == "history" and 0 or r
            list[#list + 1] = order
        end
    end
    table.sort(list, function(a, b)
        if rank[a] ~= rank[b] then return rank[a] < rank[b] end
        local ta, tb = filter == "history" and a.updated or a.created, filter == "history" and b.updated or b.created
        if ta ~= tb then return ta > tb end
        if a.from ~= b.from then return a.from < b.from end
        return a.id > b.id
    end)
    return list
end

function Orders:CountActive()
    local count = 0
    for _, order in pairs(ns.db.orders) do
        if self:IsMine(order) and self:IsActive(order) then count = count + 1 end
    end
    return count
end

-- Recipes someone else in the guild knows, from the professions data: Query:Recipes results + crafters/online.
function Orders:Orderable(text)
    local list, me = {}, ns.MyName()
    for _, result in ipairs(ns.Query:Recipes({ text = text or "" })) do
        local crafters, online = 0, 0
        for _, m in ipairs(result.knowers) do
            if m.name ~= me then
                crafters = crafters + 1
                if m.online then online = online + 1 end
            end
        end
        if crafters > 0 then
            result.crafters, result.online = crafters, online
            list[#list + 1] = result
        end
    end
    return list
end

function Orders:RecipesForItem(itemID)
    local name, found = ns.Call(C_Item and C_Item.GetItemNameByID, itemID), {}
    for _, result in ipairs(self:Orderable("")) do
        if self:Product(result.id) == itemID or (name and result.name == name) then found[#found + 1] = result end
    end
    return found
end

----------------------------------------------------------------------------------------------------
-- Notifications
----------------------------------------------------------------------------------------------------
local function notify(order, chat, title, text, buttons, sound)
    styx:Print(chat)
    if not ns.db.orderPopups or not ns.Toast then return end
    ns.Toast:Push({ order = order, title = title, text = text, buttons = buttons, sound = sound })
end

local function new_order_sound()
    return SOUNDKIT and SOUNDKIT.UI_PROFESSIONS_NEW_RECIPE_LEARNED_TOAST
end

local function status_sound()
    return SOUNDKIT and SOUNDKIT.TELL_MESSAGE
end

local function notify_new(order, craftable)
    local terms = Orders:Terms(order)
    if craftable == "maybe" then terms = terms .. "  ·  " .. L["check your recipes"] end
    notify(order, string.format(L["%s wants %s (%s). /styx orders"], order.from, Orders:Link(order), terms),
        string.format(L["%s wants %s"], order.from, Orders:Title(order)), terms, "respond", new_order_sound())
end

local function notify_many(orders)
    if #orders == 1 then return notify_new(orders[1], Orders:Craftable(orders[1])) end
    if #orders == 0 then return end
    local text = string.format(L["%d open craft orders you can make"], #orders)
    notify(nil, text .. ". /styx orders", text, L["Open styx to see them."], "view", new_order_sound())
end

local function notify_status(order, format, who, buttons)
    local chat = string.format(format, who, Orders:Link(order))
    notify(order, chat, string.format(format, who, Orders:Title(order)), Orders:Terms(order), buttons or "view", status_sound())
end

-- Crafter side: what a changed order means for you.
local function announce(order, old, batch)
    if Orders:IsMine(order) or Orders:Expired(order) then return end
    local me = styx.PlayerName()
    if order.status == "open" and not (old and old.status == "open") then
        local craftable = not Orders:DeclinedByMe(order) and Orders:Craftable(order)
        if craftable and batch then
            batch[#batch + 1] = order
        elseif craftable then
            notify_new(order, craftable)
        end
    elseif old and old.pending and order.status == "accepted" then
        if order.crafter == me then
            notify_status(order, L["%s confirmed: you craft %s."], order.from, ns.Craft:Offer(order) and "craft")
        else
            styx:Print(string.format(L["%s took %s first."], order.crafter, Orders:Link(order)))
        end
    elseif old and old.status == "accepted" and old.crafter == me then
        if order.status == "cancelled" then
            notify_status(order, L["%s cancelled %s."], order.from)
        elseif order.status == "done" and not old.pending then
            notify_status(order, L["%s received %s."], order.from)
        elseif order.matsSent and not old.matsSent then
            notify_status(order, L["%s sent you the materials for %s."], order.from)
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Requester actions
----------------------------------------------------------------------------------------------------
local function new_id(from)
    local stamp = server_time()
    if stamp == lastStamp then sequence = sequence + 1 else lastStamp, sequence = stamp, 0 end
    local id = stamp * 100 + sequence
    while ns.db.orders[order_key(from, id)] do id = id + 1 end
    return id
end

function Orders:Publish(order, actor)
    local payload = pack(order)
    broadcast("ord.put", payload)
    if actor and not styx.Guild:Get(actor) and not grouped(actor) then
        styx.Comm:Whisper(whisper_target(actor), "ord.put", payload)
    end
end

-- spec = { recipe, prof, item, qty, mats, tip, reagents }; returns the order, or nil and why not.
function Orders:Create(spec)
    local recipe, prof = int(spec.recipe, 1, MAX_INT), int(spec.prof, 1, MAX_INT)
    local qty, tip = int(spec.qty, 1, self.MAX_QUANTITY), int(spec.tip or 0, 0, MAX_INT)
    if not (recipe and prof) then return nil, L["Pick a recipe first."] end
    if not qty then return nil, string.format(L["Quantity must be 1 to %d."], self.MAX_QUANTITY) end
    if not tip then return nil, L["Enter the tip in gold, for example 2.5"] end
    if not IsInGuild() and not group_channel() then return nil, L["Join a guild or a group to post orders."] end
    if self:CountActive() >= MAX_ACTIVE then
        return nil, string.format(L["You can have %d open orders at a time."], MAX_ACTIVE)
    end
    local from, now = styx.PlayerName(), server_time()
    local order = {
        id = new_id(from), from = from, recipe = recipe, prof = prof, item = int(spec.item, 1, MAX_INT) or self:Product(recipe),
        qty = qty, mats = spec.mats == true, tip = tip, status = "open", rev = 1, created = now, updated = now,
        reagents = clean_reagents(spec.reagents) or self:Reagents(recipe), declined = {},
    }
    add_log(order, "posted", nil, now)
    ns.db.orders[self:Key(order)] = order
    self:Publish(order)
    ns.Changed()
    return order
end

function Orders:Cancel(order)
    if not (self:IsMine(order) and self:IsActive(order)) then return false end
    order.status = "cancelled"
    add_log(order, "cancelled")
    touch(order)
    self:Publish(order)
    ns.Changed()
    return true
end

function Orders:Remove(order)
    if self:IsActive(order) then return false end
    ns.db.orders[self:Key(order)] = nil
    ns.Changed()
    return true
end

function Orders:MarkMailed(order)
    if not (self:IsMine(order) and order.status == "accepted") or order.matsSent then return false end
    order.matsSent = true
    add_log(order, "mailed", order.crafter)
    touch(order)
    self:Publish(order)
    ns.Changed()
    return true
end

-- You have the crafted item (confirmed by you, or seen in your mailbox): an accepted order is done.
function Orders:MarkReceived(order, who)
    if not self:IsMine(order) or order.received then return false end
    order.received = server_time()
    add_log(order, "received", who or order.crafter or self:Holder(order))
    if order.status == "accepted" then
        order.status = "done"
        touch(order)
        self:Publish(order)
    end
    ns.Changed()
    return true
end

function Orders:Arrived(sender, itemID)
    for _, order in pairs(ns.db.orders) do
        if self:IsMine(order) and not order.received and order.item == itemID
            and (ns.SameName(order.crafter, sender) or ns.SameName(self:Holder(order), sender)) and self:MarkReceived(order, sender) then
            styx:Print(string.format(L["%s sent you %s."], sender, self:Link(order)))
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Crafter actions: a whisper to the requester, who has to be online to answer.
----------------------------------------------------------------------------------------------------
local function act(order, action, extra)
    local payload = extra or {}
    payload.id, payload.a = order.id, action
    return styx.Comm:Whisper(whisper_target(order.from), "ord.act", payload)
end

function Orders:Accept(order)
    if self:IsMine(order) or order.status ~= "open" or self:Expired(order) or not self:IsOnline(order.from) then
        return false
    end
    order.declined[styx.PlayerName()] = nil
    order.pending = GetTime()
    act(order, "accept", { rg = not order.reagents and self:Reagents(order.recipe) or nil })
    ns.Changed()
    return true
end

function Orders:Decline(order)
    if self:IsMine(order) or not self:IsActive(order) then return false end
    local crafting = order.status == "accepted" and order.crafter == styx.PlayerName()
    local online = self:IsOnline(order.from)
    if crafting and not online then return false end
    order.declined[styx.PlayerName()] = true
    order.pending = nil
    if online and (crafting or order.status == "open") then act(order, "decline") end
    ns.Changed()
    return true
end

function Orders:Done(order)
    if order.status ~= "accepted" or order.crafter ~= styx.PlayerName() or not self:IsOnline(order.from) then return false end
    order.pending = GetTime()
    act(order, "done")
    ns.Changed()
    return true
end

-- You mailed or traded what you crafted to the requester: done now, or once they're online again.
function Orders:Deliver(order)
    if not self:IsCrafter(order) or order.delivered then return false end
    order.delivered = server_time()
    add_log(order, "delivered", order.from)
    local told = self:Done(order)
    styx:Print(string.format(told and L["%s sent to %s: order done."] or L["%s sent to %s. styx tells them once they're online."],
        self:Link(order), order.from))
    ns.Changed()
    return true
end

----------------------------------------------------------------------------------------------------
-- Handovers: mail you sent and trades
----------------------------------------------------------------------------------------------------
local function has_reagent(items, reagents)
    for i = 1, #(reagents or {}), 2 do
        if items[reagents[i]] then return true end
    end
    return false
end

-- items = { [itemID] = count } you mailed or traded to recipient. Your accepted orders get "materials sent" when
-- their materials went to the crafter, orders you craft are delivered when their item went to the requester.
-- filled: key of the order the styx mail panel filled this mail for; only that order counts (even when styx doesn't
-- know its items and you attached them yourself).
function Orders:Sent(recipient, items, filled)
    for key, order in pairs(ns.db.orders) do
        if (not filled or key == filled) and order.status == "accepted" and self:IsActive(order) then
            if self:IsMine(order) and ns.SameName(order.crafter, recipient) and order.mats
                and (has_reagent(items, order.reagents) or filled and not order.reagents) and self:MarkMailed(order) then
                styx:Print(string.format(L["Materials for %s sent to %s."], self:Link(order), order.crafter))
            elseif self:IsCrafter(order) and ns.SameName(order.from, recipient) and (items[order.item] or filled and not order.item) then
                self:Deliver(order)
            end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Messages
----------------------------------------------------------------------------------------------------
function Orders:Snapshot()
    local mine = {}
    for _, order in pairs(ns.db.orders) do
        if self:IsMine(order) then mine[#mine + 1] = order end
    end
    table.sort(mine, function(a, b) return a.id > b.id end)
    local list = {}
    for i = 1, math.min(#mine, MAX_SHARED) do list[i] = pack(mine[i]) end
    return list
end

function Orders:Reply(sender)
    local list = self:Snapshot()
    if #list == 0 or (replied[sender] and GetTime() - replied[sender] < REPLY_GAP) then return end
    replied[sender] = GetTime()
    styx.Comm:Whisper(whisper_target(sender), "ord.list", { o = list, reply = true }, "BULK")
end

-- The requester is back online: the "done" you couldn't send when you delivered their order goes out now.
local function remind(sender)
    for _, order in pairs(ns.db.orders) do
        if order.from == sender and order.delivered and Orders:IsCrafter(order) and not Orders:Pending(order) then
            order.pending = GetTime()
            act(order, "done")
        end
    end
end

local function on_put(payload, sender)
    if not trusted(sender) then return end
    local order = unpack_order(sender, payload)
    if order then
        local stored, old = store(order)
        if stored then
            announce(stored, old)
            ns.Changed()
        end
    end
    remind(sender)
end

local function on_list(payload, sender, channel)
    if type(payload) ~= "table" or type(payload.o) ~= "table" or not trusted(sender) then return end
    local seen, batch = {}, {}
    for i, wire in ipairs(payload.o) do
        if i > MAX_SHARED then break end
        local order = unpack_order(sender, wire)
        if order then
            seen[order.id] = true
            local stored, old = store(order)
            if stored then announce(stored, old, batch) end
        end
    end
    for key, order in pairs(ns.db.orders) do
        if order.from == sender and not seen[order.id] and not Orders:Involved(order) then ns.db.orders[key] = nil end
    end
    notify_many(batch)
    remind(sender)
    if channel ~= "WHISPER" and not payload.reply then Orders:Reply(sender) end
    ns.Changed()
end

-- Requester side: a crafter answered one of your orders.
local function on_act(payload, sender)
    if type(payload) ~= "table" or not trusted(sender) then return end
    local id = int(payload.id, 1, MAX_ID)
    local order = id and ns.db.orders[order_key(styx.PlayerName(), id)]
    if not order then return end
    Orders:Expired(order)
    local action, changed, released = payload.a, false, false
    if action == "accept" and order.status == "open" then
        order.status, order.crafter = "accepted", sender
        order.declined[sender] = nil
        order.reagents = order.reagents or clean_reagents(payload.rg)
        add_log(order, "accepted", sender)
        changed = true
    elseif action == "decline" and ACTIVE[order.status] then
        released = order.status == "accepted" and order.crafter == sender
        if released then
            order.status, order.crafter, order.matsSent = "open", nil, nil
            add_log(order, "released", sender)
            changed = true
        end
        order.declined[sender] = true
    elseif action == "done" and order.status == "accepted" and order.crafter == sender then
        order.status, changed = "done", true
        add_log(order, "done", sender)
    else
        styx.Comm:Whisper(whisper_target(sender), "ord.put", pack(order))
        return
    end
    if changed then
        touch(order)
        Orders:Publish(order, sender)
    end
    if action == "accept" then
        notify_status(order, order.mats and L["%s accepted your order: %s. Open a mailbox to send the materials."]
            or L["%s accepted your order: %s."], sender)
    elseif action == "done" then
        notify_status(order, L["%s finished your order: %s."], sender)
    elseif released then
        notify_status(order, L["%s gave your order back: %s."], sender)
    else
        styx:Print(string.format(L["%s declined your order: %s."], sender, Orders:Link(order)))
    end
    ns.Changed()
end

styx.Comm:On("ord.put", on_put)
styx.Comm:On("ord.list", on_list)
styx.Comm:On("ord.act", on_act)

----------------------------------------------------------------------------------------------------
-- Upkeep
----------------------------------------------------------------------------------------------------
function Orders:Prune()
    local now = server_time()
    for key, order in pairs(ns.db.orders) do
        if type(order) ~= "table" or not STATUS[order.status] or type(order.created) ~= "number"
            or type(order.rev) ~= "number" then
            ns.db.orders[key] = nil
        else
            order.declined = type(order.declined) == "table" and order.declined or {}
            order.log = type(order.log) == "table" and order.log or nil
            order.pending = nil
            self:Expired(order)
            local age = now - (order.updated or order.created)
            if not (ACTIVE[order.status] or self:Owed(order) or age <= (self:Involved(order) and HISTORY_TTL or CLOSED_TTL)) then
                ns.db.orders[key] = nil
            end
        end
    end
end

function Orders:Share(channel)
    local payload = { o = self:Snapshot() }
    if channel then return styx.Comm:Send("ord.list", payload, channel, nil, "BULK") end
    return broadcast("ord.list", payload, "BULK")
end

styx:On("ADDON_LOADED", function(name)
    if name == ADDON_NAME then Orders:Prune() end
end)

styx.RegisterCallback("styx_professions.orders", "READY", function()
    C_Timer.After(LOGIN_DELAY, function()
        Orders:Prune()
        Orders:Share()
        ns.Changed()
    end)
end)

styx:On("ITEM_DATA_LOAD_RESULT", function(itemID)
    if itemLoads[itemID] ~= "loading" then return end
    itemLoads[itemID] = "done"
    ns.Changed()
end)

styx:On("GROUP_JOINED", function()
    C_Timer.After(GROUP_DELAY, function()
        local channel = group_channel()
        if channel then Orders:Share(channel) end
    end)
end)
