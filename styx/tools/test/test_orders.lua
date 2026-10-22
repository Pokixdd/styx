local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

local TAILORING, ALCHEMY = 197, 171
local BOLT, SHIRT, MINOR, LESSER = 2963, 3915, 2330, 2337
local LINEN_BOLT, PEACEBLOOM, SILVERLEAF, VIAL, THREAD, POTION = 2996, 2447, 765, 3371, 2320, 118
local ME, BOB, ANN, CID, ZED = "Me Xdd", "Bob Smith", "Ann Lee", "Cid Moe", "Zed Out"
local DAY = 24 * 60 * 60

env.now = 1700000000
env.player.name, env.player.surname, env.player.class = "Me", "Xdd", "MAGE"
env.roster = {
    { name = ME, class = "MAGE" },
    { name = BOB, class = "PRIEST" },
    { name = ANN, class = "DRUID" },
    { name = CID, class = "ROGUE", online = false },
}

styx_professionsDB = {
    members = {
        Me = { class = "MAGE", rev = 1, updated = env.now, profs = {
            [TAILORING] = { name = "Tailoring", skill = 120, max = 150, recipes = { BOLT, SHIRT }, rev = 1, recipesRev = 1, count = 2 },
        } },
        [BOB] = { class = "PRIEST", rev = 5, updated = env.now - 100, profs = {
            [ALCHEMY] = { name = "Alchemy", skill = 150, max = 225, recipes = { MINOR, LESSER }, rev = 5, recipesRev = 5, count = 2 },
        } },
        [ANN] = { class = "DRUID", rev = 5, updated = env.now - 100, profs = {
            [ALCHEMY] = { name = "Alchemy", skill = 80, max = 150, recipes = { MINOR }, rev = 5, recipesRev = 5, count = 1 },
        } },
    },
}

GetServerTime = function() return math.floor(env.now) end
COPPER_PER_GOLD = 10000
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
IsInGroup = function(category) return env.inGroup == true and category ~= LE_PARTY_CATEGORY_INSTANCE end
UnitInParty = function(name) return env.party ~= nil and env.party[name] == true end
UnitInRaid = function() return nil end
UnitIsConnected = function() return true end
InCombatLockdown = function() return env.combat == true end
SOUNDKIT = { UI_PROFESSIONS_NEW_RECIPE_LEARNED_TOAST = 73919, TELL_MESSAGE = 3081 }
PlaySound = function(id) env.sound = id end
IsModifiedClick = function() return env.shift == true end
HandleModifiedItemClick = function(link) env.linked = link return link ~= nil end
Enum.CraftingReagentType = { Basic = 1, Finishing = 2 }

local spells = { [BOLT] = "Bolt of Linen Cloth", [SHIRT] = "Brown Linen Shirt", [MINOR] = "Minor Healing Potion",
    [LESSER] = "Lesser Healing Potion" }
C_Spell = { GetSpellInfo = function(id) if spells[id] then return { name = spells[id], iconID = 130000 + id } end end }

local items = {
    [LINEN_BOLT] = "Bolt of Linen Cloth", [4344] = "Brown Linen Shirt", [POTION] = "Minor Healing Potion",
    [858] = "Lesser Healing Potion", [PEACEBLOOM] = "Peacebloom", [SILVERLEAF] = "Silverleaf", [VIAL] = "Empty Vial",
    [THREAD] = "Coarse Thread",
}
local bags = { [0] = {}, [1] = {} }
local function bag_count(itemID)
    local count = 0
    for _, slots in pairs(bags) do
        for _, item in pairs(slots) do if item.itemID == itemID then count = count + item.stackCount end end
    end
    return count
end
C_Item = {
    GetItemInfo = function(id)
        if items[id] then return items[id], "|cffffffff|Hitem:" .. id .. "::|h[" .. items[id] .. "]|h|r", 1, 1, 1, "", "", 20, "", 200000 + id end
    end,
    GetItemNameByID = function(id) return items[id] end,
    GetItemIconByID = function(id) return 200000 + id end,
    GetItemCount = bag_count,
    RequestLoadItemDataByID = function(id) env.requested = id end,
}

local schematics = {
    [MINOR] = { output = POTION, reagents = { { PEACEBLOOM, 1 }, { SILVERLEAF, 1 }, { VIAL, 1 } } },
    [LESSER] = { output = 858, reagents = { { POTION, 1 }, { SILVERLEAF, 1 } } },
    [SHIRT] = { output = 4344, reagents = { { LINEN_BOLT, 3 }, { THREAD, 1 } } },
    [BOLT] = { output = LINEN_BOLT, reagents = { { 2589, 2 } } },
}
C_TradeSkillUI = {
    GetRecipeSchematic = function(id)
        local schematic = schematics[id]
        if not schematic then error("no schematic for " .. tostring(id)) end
        local slots = {}
        for i, reagent in ipairs(schematic.reagents) do
            slots[i] = { reagents = { { itemID = reagent[1] } }, quantityRequired = reagent[2], reagentType = 1, required = true }
        end
        slots[#slots + 1] = { reagents = { { itemID = 9999 } }, quantityRequired = 1, reagentType = 2, required = false }
        return { recipeID = id, outputItemID = schematic.output, reagentSlotSchematics = slots, quantityMin = 1 }
    end,
    GetRecipeLink = function(id) return "|Henchant:" .. id .. "|h" end,
    GetTradeSkillDisplayName = function(id) return ({ [TAILORING] = "Tailoring", [ALCHEMY] = "Alchemy" })[id] end,
}
local tracked = {}
C_TradeSkillUI.IsRecipeTracked = function(id, isRecraft) return not isRecraft and tracked[id] == true end
C_TradeSkillUI.SetRecipeTracked = function(id, on, isRecraft)
    if isRecraft or env.refuseTrack then return end
    tracked[id] = on or nil
    env.fire("TRACKED_RECIPE_UPDATE", id, on)
end
GetProfessions = function() return 1 end
GetProfessionInfo = function(i) if i == 1 then return "Tailoring", 136249, 120, 150, 0, 0, TAILORING, 0 end end
GetNumSkillLines = function() return 0 end

-- Mailbox: bags, cursor, attachment slots
ATTACHMENTS_MAX_SEND = 12
BACKPACK_CONTAINER, NUM_BAG_SLOTS, NUM_TOTAL_EQUIPPED_BAG_SLOTS = 0, 4, 5
local attached, cursor = {}, nil
C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and 16 or 0 end,
    GetContainerItemInfo = function(bag, slot)
        local item = bags[bag] and bags[bag][slot]
        if item then return { itemID = item.itemID, stackCount = item.stackCount, isLocked = item.locked == true, isBound = item.bound == true } end
    end,
    PickupContainerItem = function(bag, slot)
        local item = bags[bag][slot]
        cursor = { itemID = item.itemID, count = item.stackCount, bag = bag, slot = slot }
    end,
    SplitContainerItem = function(bag, slot, amount)
        local item = bags[bag][slot]
        cursor = { itemID = item.itemID, count = amount, bag = bag, slot = slot, split = true }
    end,
}
ClearCursor = function() cursor = nil end
CursorHasItem = function() return cursor ~= nil end
GetCursorInfo = function() if cursor then return "item", cursor.itemID, "|Hitem:" .. cursor.itemID .. "::|h" end end
ClickSendMailItemButton = function(index)
    if not cursor or attached[index] or (cursor.split and env.noSplit) then return end
    if bags[cursor.bag] and bags[cursor.bag][cursor.slot] then bags[cursor.bag][cursor.slot].locked = true end
    attached[index] = cursor
    cursor = nil
end
HasSendMailItem = function(index) return attached[index] ~= nil end
GetSendMailItem = function(index) local a = attached[index] if a then return items[a.itemID], a.itemID, 1, a.count, 1 end end
SendMail = function(recipient, subject) env.mailed = { recipient = recipient, subject = subject } end
ATTACHMENTS_MAX_RECEIVE = 16
local inbox = {}
GetInboxNumItems = function() return #inbox end
GetInboxHeaderInfo = function(index)
    local mail = inbox[index]
    if mail then return nil, nil, mail.sender, "", 0, 0, 30, #mail.items end
end
GetInboxItem = function(index, slot)
    local itemID = inbox[index] and inbox[index].items[slot]
    if itemID then return items[itemID], itemID, 1, 1, 1, true end
end
-- Profession window and trade window
local openProfession
C_TradeSkillUI.GetBaseProfessionInfo = function() if openProfession then return { professionID = openProfession } end end
C_TradeSkillUI.OpenRecipe = function(id) env.openedRecipe = id end
C_TradeSkillUI.CraftRecipe = function(id, count) env.crafted = { id = id, count = count } end
MAX_TRADABLE_ITEMS, ERR_TRADE_COMPLETE = 6, "Trade complete."
local tradeGive, tradeGet = {}, {}
GetTradePlayerItemInfo = function(slot)
    local item = tradeGive[slot]
    if item then return items[item.itemID], 1, item.count, 1, nil, false, false, item.itemID end
    return nil, nil, 0, nil, nil, false, false, 0
end
GetTradeTargetItemInfo = function(slot)
    local item = tradeGet[slot]
    if item then return items[item.itemID], 1, item.count, 1, true, nil, item.itemID end
    return nil, nil, 0, nil, nil, nil, 0
end
NameUtil.GetUnmodifiedUnitFullName = function(unit) if unit == "NPC" then return env.tradePartner end end
MailFrame = env.mock({ _name = "MailFrame" })
SendMailFrame = env.mock({ _name = "SendMailFrame" })
SendMailNameEditBox = env.mock({ _name = "SendMailNameEditBox" })
SendMailSubjectEditBox = env.mock({ _name = "SendMailSubjectEditBox" })
ChatFrameUtil = { SendTell = function(name) env.tell = name end, InsertLink = function() return false end }

----------------------------------------------------------------------------------------------------
-- Addon channel helpers (same wire format as styx.Comm)
----------------------------------------------------------------------------------------------------
local commPrefix = "STYX"

local function encode(kind, payload)
    local serialized = LibStub("AceSerializer-3.0"):Serialize({ k = kind, p = payload })
    local LibDeflate = LibStub("LibDeflate")
    return LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(serialized))
end

local function send_as(name, kind, payload, channel)
    local text, parts = encode(kind, payload), {}
    if #text <= 255 then
        parts[1] = text:match("^[\001-\009]") and ("\004" .. text) or text
    else
        for i = 1, #text, 254 do
            local control = i == 1 and "\001" or (i + 254 > #text and "\003" or "\002")
            parts[#parts + 1] = control .. text:sub(i, i + 253)
        end
    end
    for _, part in ipairs(parts) do
        env.fire("CHAT_MSG_ADDON", commPrefix, part, channel, name .. "-" .. env.player.realm, env.player.name, "", 0, "", 0)
    end
end

local function decode(text)
    local LibDeflate = LibStub("LibDeflate")
    local decoded = LibDeflate:DecodeForWoWAddonChannel(text)
    local inflated = decoded and LibDeflate:DecompressDeflate(decoded)
    local ok, data = LibStub("AceSerializer-3.0"):Deserialize(inflated or "")
    return ok and data
end

local function sent_messages()
    local out, buffers = {}, {}
    for _, m in ipairs(env.sent) do
        local key = m.chat .. ":" .. tostring(m.target)
        local control, rest = m.msg:match("^([\001-\004])(.*)$")
        local text
        if control == "\001" then
            buffers[key] = rest
        elseif control == "\002" then
            buffers[key] = (buffers[key] or "") .. rest
        elseif control == "\003" then
            text, buffers[key] = (buffers[key] or "") .. rest, nil
        else
            text = control == "\004" and rest or m.msg
        end
        local data = text and decode(text)
        if data then out[#out + 1] = { kind = data.k, payload = data.p, chat = m.chat, target = m.target, size = #m.msg, parts = control } end
    end
    return out
end

local function find_sent(kind, chat, target)
    for _, m in ipairs(sent_messages()) do
        if m.kind == kind and (not chat or m.chat == chat) and (not target or m.target == target) then return m end
    end
end

local function count_sent(kind, chat)
    local count = 0
    for _, m in ipairs(sent_messages()) do
        if m.kind == kind and (not chat or m.chat == chat) then count = count + 1 end
    end
    return count
end

local function printed(text)
    for i = #env.printed, 1, -1 do
        if env.printed[i]:find(text, 1, true) then return env.printed[i] end
    end
end

local function step(name, fn)
    local ok, err = pcall(fn)
    if not ok then T.check(name .. " runs without errors", false, err) end
    return ok
end

local function whisper(name)
    return name .. "-" .. env.player.realm
end

----------------------------------------------------------------------------------------------------
env.load_toc(ADDONS, "styx")
local ns = env.load_toc(ADDONS, "styx_professions")
env.login({ "styx", "styx_professions" })
env.fire("GUILD_ROSTER_UPDATE")
local O, db = ns.Orders, styx_professionsDB

local function clear_toasts()
    wipe(ns.Toast.queue)
    ns.Toast:Next()
end

T.check("orders api and saved data ready", O ~= nil and type(db.orders) == "table" and db.orderPopups == true)

env.sent = {}
env.run(11)
local hello = find_sent("ord.list", "GUILD")
T.check("login shares own orders and asks the guild (empty list)", hello and #hello.payload.o == 0 and not hello.payload.reply)

local orderable = O:Orderable("")
T.check("orderable recipes come from what guild members know", #orderable == 2 and orderable[1].name == "Lesser Healing Potion"
    and orderable[2].id == MINOR and orderable[2].crafters == 2 and orderable[2].online == 2, #orderable)
T.check("an item finds the recipe that makes it", O:RecipesForItem(POTION)[1] and O:RecipesForItem(POTION)[1].id == MINOR)

----------------------------------------------------------------------------------------------------
-- Requester: post, channels, size
----------------------------------------------------------------------------------------------------
env.sent = {}
local mine = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 3, mats = true, tip = 25000 })
local put = find_sent("ord.put", "GUILD")
T.check("order stored as open with output item and basic reagents only", mine and mine.status == "open" and mine.from == ME
    and mine.item == POTION and table.concat(mine.reagents, ",") == table.concat({ PEACEBLOOM, 1, SILVERLEAF, 1, VIAL, 1 }, ","))
T.check("new order announced to the guild", put and put.payload.r == MINOR and put.payload.p == ALCHEMY and put.payload.q == 3
    and put.payload.m == true and put.payload.t == 25000 and put.payload.s == "open" and put.payload.v == 1)
T.check("order fits one addon message (" .. (put and put.size or 0) .. " bytes)", put and put.size <= 255 and put.parts == nil
    and #env.sent == 1)
T.check("bad quantity, tip and recipe are refused", O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 0 }) == nil
    and O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 99 }) == nil
    and O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 1, tip = -5 }) == nil and O:Create({ prof = ALCHEMY, qty = 1 }) == nil)
T.check("gold input parsed to copper", O:ParseGold("2.5") == 25000 and O:ParseGold("2,5") == 25000 and O:ParseGold("") == 0
    and O:ParseGold("lots") == nil and O:ParseGold("-1") == nil and O:ParseGold("nan") == nil)

env.sent, env.inGroup = {}, true
local grouped = O:Create({ recipe = LESSER, prof = ALCHEMY, qty = 1 })
T.check("in a group the order also goes to the party", find_sent("ord.put", "GUILD") ~= nil and find_sent("ord.put", "PARTY") ~= nil)
env.inGroup = false

env.sent, env.player.canSpeak = {}, false
styx.Guild.users[BOB], styx.Guild.users[CID] = { v = "dev" }, { v = "dev" }
O:Publish(grouped)
T.check("rank without guild chat whispers online styx users instead", find_sent("ord.put", "GUILD") == nil
    and count_sent("ord.put", "WHISPER") == 1 and find_sent("ord.put", "WHISPER", whisper(BOB)) ~= nil)
env.player.canSpeak = true

----------------------------------------------------------------------------------------------------
-- Requester: crafters answer
----------------------------------------------------------------------------------------------------
env.sent = {}
send_as(BOB, "ord.act", { id = mine.id, a = "accept" }, "WHISPER")
env.run(1)
local accepted = find_sent("ord.put", "GUILD")
T.check("first accept wins and is broadcast", mine.status == "accepted" and mine.crafter == BOB and accepted
    and accepted.payload.c == BOB and accepted.payload.v == 2)
T.check("requester told in chat and by popup", printed("Bob Smith accepted your order") ~= nil
    and ns.Toast:Current() and ns.Toast:Current().buttons == "view")
clear_toasts()

env.sent = {}
send_as(ANN, "ord.act", { id = mine.id, a = "accept" }, "WHISPER")
env.run(1)
local late = find_sent("ord.put", "WHISPER", whisper(ANN))
T.check("late accept gets the current state back", mine.crafter == BOB and late and late.payload.c == BOB and late.payload.s == "accepted")

env.sent = {}
send_as(BOB, "ord.act", { id = mine.id, a = "decline" }, "WHISPER")
env.run(1)
T.check("crafter giving the order back reopens it", mine.status == "open" and mine.crafter == nil and mine.declined[BOB] == true
    and find_sent("ord.put", "GUILD").payload.s == "open" and printed("Bob Smith gave your order back") ~= nil)
send_as(ANN, "ord.act", { id = mine.id, a = "accept" }, "WHISPER")
send_as(CID, "ord.act", { id = mine.id, a = "done" }, "WHISPER")
env.run(1)
T.check("another crafter takes it, strangers can't finish it", mine.status == "accepted" and mine.crafter == ANN)
local quick = O:Create({ recipe = LESSER, prof = ALCHEMY, qty = 1 })
send_as(BOB, "ord.act", { id = quick.id, a = "accept" }, "WHISPER")
env.run(1)
env.sent = {}
T.check("received closes an accepted order", O:MarkReceived(quick) and quick.status == "done" and quick.received ~= nil
    and find_sent("ord.put", "GUILD").payload.s == "done" and quick.log[#quick.log].e == "received"
    and quick.log[#quick.log].who == BOB)
O:Remove(quick)
clear_toasts()

----------------------------------------------------------------------------------------------------
-- Crafter: incoming orders
----------------------------------------------------------------------------------------------------
local shirt = { id = 170000000000, r = SHIRT, p = TAILORING, i = 4344, q = 1, m = true, t = 5000, s = "open", v = 1, at = math.floor(env.now) - 60 }
env.sent, env.sound = {}, nil
send_as(ANN, "ord.put", shirt, "GUILD")
env.run(1)
local cached = db.orders[ANN .. "#" .. shirt.id]
T.check("order for a recipe you know is cached and announced", cached and cached.status == "open" and O:Rank(cached) == 1
    and printed("Ann Lee wants") ~= nil and env.sound == SOUNDKIT.UI_PROFESSIONS_NEW_RECIPE_LEARNED_TOAST)
local toast = ns.Toast:Frame()
T.check("popup offers accept and decline", ns.Toast:Current() and ns.Toast:Current().buttons == "respond"
    and toast.primary.label:GetText() == "Accept" and toast.secondary:IsShown())
step("accept from the popup", function() toast.primary:Click() end)
local act = find_sent("ord.act", "WHISPER", whisper(ANN))
T.check("accept whispers the requester with your reagent list", act and act.payload.a == "accept" and act.payload.id == shirt.id
    and act.payload.rg and act.payload.rg[1] == LINEN_BOLT and O:Pending(cached))

shirt.s, shirt.c, shirt.v = "accepted", ME, 2
send_as(ANN, "ord.put", shirt, "GUILD")
env.run(1)
cached = db.orders[ANN .. "#" .. shirt.id]
T.check("requester's confirmation makes you the crafter", cached.status == "accepted" and cached.crafter == ME and O:Rank(cached) == 2
    and printed("Ann Lee confirmed: you craft") ~= nil)
clear_toasts()
env.sent = {}
T.check("done goes to the requester", O:Done(cached) and find_sent("ord.act", "WHISPER", whisper(ANN)).payload.a == "done")
shirt.s, shirt.v = "done", 3
send_as(ANN, "ord.put", shirt, "GUILD")
send_as(ANN, "ord.put", { id = shirt.id, r = SHIRT, p = TAILORING, q = 1, s = "open", v = 2, at = shirt.at }, "GUILD")
env.run(1)
T.check("older revisions are ignored", db.orders[ANN .. "#" .. shirt.id].status == "done")
local confirmed = { id = 170000000800, r = BOLT, p = TAILORING, q = 1, s = "accepted", c = ME, v = 2, at = math.floor(env.now) }
send_as(ANN, "ord.put", confirmed, "GUILD")
confirmed.s, confirmed.v = "done", 3
send_as(ANN, "ord.put", confirmed, "GUILD")
env.run(1)
T.check("requester confirming the item tells the crafter", printed("Ann Lee received") ~= nil)
clear_toasts()

env.sent = {}
local before = #env.printed
send_as(BOB, "ord.put", { id = 170000000100, r = LESSER, p = ALCHEMY, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
T.check("orders you can't craft are listed but not announced", db.orders[BOB .. "#170000000100"] ~= nil and #env.printed == before
    and ns.Toast:Current() == nil)

ns.Own().profs[ALCHEMY] = { name = "Alchemy", skill = 1, max = 75 }
send_as(BOB, "ord.put", { id = 170000000200, r = MINOR, p = ALCHEMY, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
T.check("profession without scanned recipes still announces, with a hint", ns.Toast:Current()
    and ns.Toast:Current().text:find("check your recipes", 1, true) ~= nil)
ns.Own().profs[ALCHEMY] = nil
clear_toasts()

send_as(BOB, "ord.put", { id = 170000000300, r = BOLT, p = TAILORING, q = 2, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
env.sent = {}
step("decline from the popup", function() ns.Toast:Frame().secondary:Click() end)
local bolt = db.orders[BOB .. "#170000000300"]
T.check("decline hides it from you and tells the requester", bolt.declined[ME] == true and O:Rank(bolt) == 4
    and find_sent("ord.act", "WHISPER", whisper(BOB)).payload.a == "decline")

local orderCount = 0
for _ in pairs(db.orders) do orderCount = orderCount + 1 end
local junk = {
    { id = -1, r = MINOR, p = ALCHEMY, q = 1, s = "open", v = 1, at = math.floor(env.now) },
    { id = 5, r = MINOR, p = ALCHEMY, q = 1, s = "lost", v = 1, at = math.floor(env.now) },
    { id = 6, r = MINOR, p = ALCHEMY, q = 99, s = "open", v = 1, at = math.floor(env.now) },
    { id = 7, r = MINOR, p = ALCHEMY, q = 1, t = "lots", s = "open", v = 1, at = math.floor(env.now) },
    { id = 8, r = MINOR, p = ALCHEMY, q = 1, s = "accepted", c = "a|cff", v = 1, at = math.floor(env.now) },
    { id = 9, r = MINOR, p = ALCHEMY, q = 1, s = "open", v = 1, at = math.floor(env.now) + 7200 },
    "not a table",
}
for _, wire in ipairs(junk) do send_as(BOB, "ord.put", wire, "GUILD") end
send_as(ZED, "ord.put", { id = 10, r = MINOR, p = ALCHEMY, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
local afterJunk = 0
for _ in pairs(db.orders) do afterJunk = afterJunk + 1 end
T.check("broken orders and strangers ignored", afterJunk == orderCount, afterJunk - orderCount)
env.party = { [ZED] = true }
send_as(ZED, "ord.put", { id = 11, r = BOLT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "PARTY")
env.run(1)
T.check("group members outside the guild can post", db.orders[ZED .. "#11"] ~= nil)
local roster = styx.Guild.members
styx.Guild.members = {}
send_as(BOB, "ord.put", { id = 12, r = BOLT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "WHISPER")
send_as(ZED, "ord.put", { id = 13, r = BOLT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "WHISPER")
env.run(1)
T.check("without a guild roster only group members are trusted", db.orders[BOB .. "#12"] == nil and db.orders[ZED .. "#13"] ~= nil)
styx.Guild.members = roster
env.party = nil
clear_toasts()

----------------------------------------------------------------------------------------------------
-- Snapshots
----------------------------------------------------------------------------------------------------
send_as(ANN, "ord.put", { id = 170000000050, r = LESSER, p = ALCHEMY, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
env.sent = {}
local fresh = { id = 170000000400, r = SHIRT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) }
send_as(ANN, "ord.list", { o = { fresh } }, "GUILD")
env.run(1)
local reply = find_sent("ord.list", "WHISPER", whisper(ANN))
T.check("list replaces what you cached from the sender, orders you crafted stay", db.orders[ANN .. "#170000000050"] == nil
    and db.orders[ANN .. "#" .. shirt.id] ~= nil and db.orders[ANN .. "#" .. fresh.id] ~= nil)
T.check("list answered with your own orders", reply and reply.payload.reply == true and #reply.payload.o == 2)
env.sent = {}
send_as(ANN, "ord.list", { o = { fresh } }, "GUILD")
env.run(1)
T.check("answers throttled", find_sent("ord.list", "WHISPER") == nil)
clear_toasts()
send_as(BOB, "ord.list", { reply = true, o = {
    { id = 170000000500, r = SHIRT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) },
    { id = 170000000501, r = BOLT, p = TAILORING, q = 4, s = "open", v = 1, at = math.floor(env.now) },
} }, "WHISPER")
env.run(1)
T.check("several new orders in one list make one popup", ns.Toast:Current() and #ns.Toast.queue == 0
    and ns.Toast:Current().title:find("2 open craft orders", 1, true) ~= nil and db.orders[BOB .. "#170000000300"] == nil)
clear_toasts()

env.combat = true
send_as(ANN, "ord.put", { id = 170000000600, r = BOLT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
T.check("no popup in combat", ns.Toast:Current() == nil and printed("Ann Lee wants") ~= nil)
env.combat = false
env.fire("PLAYER_REGEN_ENABLED")
T.check("popup shows after combat", ns.Toast:Current() ~= nil)
clear_toasts()
db.orderPopups = false
send_as(ANN, "ord.put", { id = 170000000700, r = BOLT, p = TAILORING, q = 1, s = "open", v = 1, at = math.floor(env.now) }, "GUILD")
env.run(1)
T.check("popups can be turned off", ns.Toast:Current() == nil)
db.orderPopups = true

----------------------------------------------------------------------------------------------------
-- Mailbox helper
----------------------------------------------------------------------------------------------------
bags[0] = {
    { itemID = PEACEBLOOM, stackCount = 2 }, { itemID = PEACEBLOOM, stackCount = 5 }, { itemID = SILVERLEAF, stackCount = 3 },
    { itemID = VIAL, stackCount = 1 }, { itemID = VIAL, stackCount = 1, bound = true },
}
attached[1] = { itemID = 12345, count = 1 }
env.fire("MAIL_SHOW")
local panel = ns.Mail:Panel()
T.check("mailbox panel lists your accepted orders with mats", panel and panel:IsShown() and panel.rows[1]:IsShown()
    and panel.rows[1].order == mine)
local point, relativeTo, relativePoint = panel:GetPoint()
T.check("panel sits at the mailbox's bottom right, clear of buttons other addons put top right", point == "BOTTOMLEFT"
    and relativeTo == MailFrame and relativePoint == "BOTTOMRIGHT")
step("fill the mail", function() panel.rows[1].fill:Click() end)
local function slot_text(index)
    local a = attached[index]
    return a and (a.itemID .. "x" .. a.count .. (a.split and "s" or "")) or "-"
end
T.check("recipient and subject filled", SendMailNameEditBox:GetText() == ANN
    and SendMailSubjectEditBox:GetText() == "styx order: Minor Healing Potion x3")
T.check("materials attached, split where needed, bound items skipped",
    slot_text(2) == PEACEBLOOM .. "x3s" and slot_text(3) == SILVERLEAF .. "x3" and slot_text(4) == VIAL .. "x1" and slot_text(5) == "-",
    slot_text(2) .. " " .. slot_text(3) .. " " .. slot_text(4) .. " " .. slot_text(5))
T.check("missing materials reported", panel.status:GetText():find("2x Empty Vial", 1, true) ~= nil, panel.status:GetText())
T.check("nothing sent by styx", env.mailed == nil)
step("fill again", function() panel.rows[1].fill:Click() end)
T.check("second fill adds nothing twice", slot_text(5) == "-" and slot_text(6) == "-")

step("fill with a client that refuses split stacks", function()
    for index = 2, ATTACHMENTS_MAX_SEND do attached[index] = nil end
    for _, item in pairs(bags[0]) do item.locked = nil end
    env.noSplit = true
    panel.rows[1].fill:Click()
    env.noSplit = nil
end)
T.check("refused attachments are named, not called missing", slot_text(2) == SILVERLEAF .. "x3" and cursor == nil
    and panel.status:GetText():find("Attach yourself: 3x Peacebloom", 1, true) ~= nil
    and panel.status:GetText():find("Not in your bags: 2x Empty Vial", 1, true) ~= nil, panel.status:GetText())

env.sent = {}
SendMail(ANN, SendMailSubjectEditBox:GetText(), "")
env.fire("MAIL_SEND_SUCCESS")
env.run(1)
T.check("sent mail marks the materials as mailed", mine.matsSent == true and find_sent("ord.put", "GUILD").payload.ms == true
    and printed("Materials for") ~= nil)
T.check("panel hides when nothing is left to mail", not panel:IsShown())
local waiting = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 1, mats = true })
env.run(1)
T.check("open order with mats waits in the panel, fill disabled", panel:IsShown() and panel.rows[1].order == waiting
    and panel.rows[1].detail:GetText() == "waiting for a crafter" and not panel.rows[1].fill:IsEnabled())
T.check("no recipient, no fill", ns.Mail:Fill(waiting) == nil)
O:Cancel(waiting)
O:Remove(waiting)

----------------------------------------------------------------------------------------------------
-- UI
----------------------------------------------------------------------------------------------------
local page
step("open the orders tab", function()
    page = styx:OpenPage("professions")
    page.tabs:Select("orders")
end)
local board = page and page.tabFrames.orders
T.check("orders tab lists orders you can take first", board and board.list.data[1] and O:Rank(board.list.data[1]) == 1)
step("select your accepted order", function() board:Select(O:Key(mine)) end)
T.check("accepted order offers received and cancel", board.current == mine and board.primary:IsShown()
    and board.primary.label:GetText() == "Received" and board.secondary.label:GetText() == "Cancel order")
T.check("detail shows status and terms", board.info.status.value:GetText() == "Accepted by Ann Lee"
    and board.info.materials.value:GetText() == "provided, sent")
local function log_text(i) return board.logRows[i] and board.logRows[i]:IsShown() and board.logRows[i].text:GetText() end
T.check("history lists every step", log_text(1) == "Posted" and log_text(2) == "Accepted by Bob Smith"
    and log_text(3) == "Bob Smith gave it back" and log_text(4) == "Accepted by Ann Lee"
    and log_text(5) == "Materials sent to Ann Lee" and board.logRows[5].date:GetText() ~= "", tostring(log_text(5)))
env.sent = {}
step("cancel it", function() board.secondary:Click() end)
T.check("cancel is broadcast", mine.status == "cancelled" and find_sent("ord.put", "GUILD").payload.s == "cancelled")
T.check("cancelled while the crafter has your materials: owed", O:Owed(mine) == ANN and O:Rank(mine) == 3
    and board.current == mine and board.info.status.value:GetText() == "Mats owed"
    and board.hint:GetText():find("never delivered", 1, true) ~= nil and board.primary.label:GetText() == "Received"
    and board.secondary.label:GetText() == "Remove" and board.whisper.target == ANN)
inbox = { { sender = CID, items = { POTION } }, { sender = ANN, items = { 4344, POTION } } }
env.fire("MAIL_INBOX_UPDATE")
env.run(1)
T.check("crafted item in your mailbox marks the order received", mine.received ~= nil and O:Owed(mine) == nil
    and mine.log[#mine.log].e == "received" and mine.log[#mine.log].who == ANN and printed("Ann Lee sent you") ~= nil)
inbox = {}
step("find it in the history", function()
    board.filter = "history"
    board:Select(O:Key(mine))
end)
T.check("received order moves to the history", board.current == mine and board.info.status.value:GetText() == "Received"
    and not board.primary:IsShown() and board.secondary.label:GetText() == "Remove")
step("remove it", function() board.secondary:Click() end)
T.check("closed order removed", db.orders[O:Key(mine)] == nil)
step("filter your orders", function()
    board.filterDrop:Click()
    for _, frame in ipairs(env.frames) do
        if frame.option and frame.option.value == "mine" and frame:IsShown() then
            frame:Click()
            break
        end
    end
end)
T.check("filter shows only your orders", board.filter == "mine" and #board.list.data == 1 and board.list.data[1] == grouped)
step("history filter", function()
    board.filterDrop:Click()
    for _, frame in ipairs(env.frames) do
        if frame.option and frame.option.value == "history" and frame:IsShown() then
            frame:Click()
            break
        end
    end
end)
local historyOk, crafted = #board.list.data > 0, db.orders[ANN .. "#" .. shirt.id]
local hasCrafted = false
for _, order in ipairs(board.list.data) do
    historyOk = historyOk and not O:IsActive(order) and O:Involved(order)
    hasCrafted = hasCrafted or order == crafted
end
T.check("history lists closed orders you posted or crafted", board.filter == "history" and historyOk and hasCrafted)

local request
step("new order button", function()
    board.new:Click()
    request = page.tabFrames.request
end)
T.check("new order tab opens", page.tabs.selected == "request" and request ~= nil)
step("search and fill the form", function()
    request.search:SetText("lesser")
    request.qty.input:SetText("2")
    request.tip.input:SetText("1.5")
    request.matsCheck:Click()
end)
T.check("search finds the recipe and shows its materials", request.current and request.current.id == LESSER
    and request.reagents[1]:IsShown() and request.reagents[1].count:GetText() == "0 / 2")
T.check("providing the materials offers tracking them, on by default", request.trackCheck:IsShown()
    and request.trackCheck.check:IsShown())
step("bad tip", function()
    request.tip.input:SetText("lots")
    request.post:Click()
end)
T.check("bad tip is refused with a message", request.message:GetText():find("tip", 1, true) ~= nil)
env.sent = {}
step("post", function()
    request.tip.input:SetText("1.5")
    request.post:Click()
end)
local posted = find_sent("ord.put", "GUILD")
T.check("post sends the order and shows it", posted and posted.payload.r == LESSER and posted.payload.q == 2
    and posted.payload.t == 15000 and posted.payload.m == true and page.tabs.selected == "orders"
    and board.current and board.current.recipe == LESSER)
local postedLesser = board.current
T.check("posting with materials tracks the recipe in the objective tracker", tracked[LESSER] == true
    and db.tracked[ME][LESSER] == true)

step("drop an item", function()
    page.tabs:Select("request")
    cursor = { itemID = POTION }
    request.drop:GetScript("OnReceiveDrag")(request.drop)
end)
T.check("dropped item picks the recipe that makes it", cursor == nil and request.current and request.current.id == MINOR
    and request.search:GetText() == "Minor Healing Potion")
step("drop an item nobody makes", function()
    cursor = { itemID = VIAL }
    request.drop:GetScript("OnClick")(request.drop)
end)
T.check("unknown item explained", request.message:GetText():find("Nobody in your guild", 1, true) ~= nil)
step("shift-click a link into the search box", function()
    request.search.HasFocus = function() return true end
    ChatFrameUtil.InsertLink("|cffffffff|Hitem:858::|h[Lesser Healing Potion]|h|r")
    request.search.HasFocus = nil
end)
T.check("linked item selects its recipe", request.current and request.current.id == LESSER)

step("order button in the recipes tab", function()
    page.tabs:Select("recipes")
    local recipes = page.tabFrames.recipes
    recipes:ShowMember(nil, nil)
    recipes.search:SetText("minor")
    recipes.order:Click()
end)
T.check("recipes tab hands the recipe to the new order tab", page.tabs.selected == "request" and request.current.id == MINOR)

step("crafter view in the board", function()
    page.tabs:Select("orders")
    board.filter = "all"
    board:Select(ANN .. "#" .. fresh.id)
end)
T.check("someone else's open order offers accept and decline", board.current and board.primary:IsShown()
    and board.primary.label:GetText() == "Accept" and board.secondary.label:GetText() == "Decline" and board.whisper:IsShown())
env.sent = {}
step("accept from the board", function() board.primary:Click() end)
T.check("board accept whispers the requester", find_sent("ord.act", "WHISPER", whisper(ANN)) ~= nil and O:Pending(board.current)
    and board.list.data[1] and board.primary:IsEnabled() == false)
step("whisper the requester", function() board.whisper:Click() end)
T.check("whisper opens a tell", env.tell == whisper(ANN))

step("/styx orders", function()
    page.tabs:Select("mydata")
    SlashCmdList.STYX("orders")
end)
T.check("/styx orders opens the orders tab", page.tabs.selected == "orders")

----------------------------------------------------------------------------------------------------
-- Objective tracker
----------------------------------------------------------------------------------------------------
step("show the posted order", function() board:Select(O:Key(postedLesser)) end)
T.check("order detail offers tracking while you still need the materials", board.current == postedLesser
    and board.track:IsShown() and board.track.check:IsShown())
step("untick tracking", function() board.track:Click() end)
T.check("unticking untracks the recipe and styx lets go of it", tracked[LESSER] == nil and db.tracked[ME][LESSER] == nil
    and not board.track.check:IsShown())
step("tick it again", function() board.track:Click() end)
T.check("ticking tracks it again", tracked[LESSER] == true and db.tracked[ME][LESSER] == true)
send_as(BOB, "ord.act", { id = postedLesser.id, a = "accept" }, "WHISPER")
env.run(1)
T.check("still tracked while the crafter waits for the materials", postedLesser.crafter == BOB and tracked[LESSER] == true)
O:MarkMailed(postedLesser)
env.run(1)
T.check("mailing the materials untracks the recipe", tracked[LESSER] == nil and db.tracked[ME][LESSER] == nil
    and board.current == postedLesser and not board.track:IsShown())
clear_toasts()

tracked[MINOR] = true
local selfTracked = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 1, mats = true })
ns.Track:Start(selfTracked)
O:Cancel(selfTracked)
env.run(1)
T.check("a recipe you track yourself stays tracked when the order closes", tracked[MINOR] == true
    and db.tracked[ME][MINOR] == nil)
O:Remove(selfTracked)
tracked[MINOR] = nil

local cancelled = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 2, mats = true })
ns.Track:Start(cancelled)
local again = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 1, mats = true })
ns.Track:Start(again)
O:Cancel(cancelled)
env.run(1)
T.check("two orders for one recipe: tracked until both have their materials", tracked[MINOR] == true
    and db.tracked[ME][MINOR] == true)
O:Cancel(again)
env.run(1)
T.check("cancelling the last one untracks it", tracked[MINOR] == nil and db.tracked[ME][MINOR] == nil)
O:Remove(cancelled)
O:Remove(again)

local ownMats = { id = 170000000900, r = SHIRT, p = TAILORING, q = 1, s = "accepted", c = ME, v = 2, at = math.floor(env.now) }
send_as(ANN, "ord.put", ownMats, "GUILD")
env.run(1)
step("show an order you craft with your own materials", function() board:Select(ANN .. "#" .. ownMats.id) end)
T.check("crafting with your own materials offers tracking", board.current and board.current.id == ownMats.id
    and board.track:IsShown() and not board.track.check:IsShown())
step("track it", function() board.track:Click() end)
T.check("crafter tracks the recipe", tracked[SHIRT] == true and db.tracked[ME][SHIRT] == true)
ownMats.s, ownMats.v = "done", 3
send_as(ANN, "ord.put", ownMats, "GUILD")
env.run(1)
T.check("finished order untracks it", tracked[SHIRT] == nil and db.tracked[ME][SHIRT] == nil)
clear_toasts()

local recipes
step("track a recipe you can't craft from the recipes tab", function()
    page.tabs:Select("recipes")
    recipes = page.tabFrames.recipes
    recipes:ShowMember(nil, nil)
    recipes.search:SetText("minor")
    recipes.track:Click()
end)
env.run(1)
T.check("recipes tab tracks it and styx leaves it to you", recipes.current.id == MINOR and recipes.track:IsShown()
    and recipes.track.check:IsShown() and tracked[MINOR] == true and db.tracked[ME][MINOR] == nil)
step("game refuses", function()
    env.refuseTrack = true
    recipes.search:SetText("lesser")
    recipes.track:Click()
    env.refuseTrack = nil
end)
env.run(2)
T.check("refused tracking is reported", tracked[LESSER] == nil
    and printed("The game didn't let styx track Lesser Healing Potion.") ~= nil)
step("track in combat", function()
    env.combat = true
    recipes.track:Click()
end)
T.check("in combat the change waits, the checkbox shows it already", tracked[LESSER] == nil and recipes.track.check:IsShown())
step("combat ends", function()
    env.combat = false
    env.fire("PLAYER_REGEN_ENABLED")
end)
T.check("tracked once combat ends", tracked[LESSER] == true)
step("untrack both", function()
    recipes.track:Click()
    recipes.search:SetText("minor")
    recipes.track:Click()
    page.tabs:Select("orders")
end)
T.check("recipes tab untracks them", tracked[MINOR] == nil and tracked[LESSER] == nil)

----------------------------------------------------------------------------------------------------
-- Crafting
----------------------------------------------------------------------------------------------------
clear_toasts()
bags[1] = { { itemID = LINEN_BOLT, stackCount = 6 }, { itemID = THREAD, stackCount = 2 } }
local craftWire = { id = 170000001000, r = SHIRT, p = TAILORING, i = 4344, q = 2, s = "open", v = 1, at = math.floor(env.now) }
send_as(ANN, "ord.put", craftWire, "GUILD")
env.run(1)
local craftKey = ANN .. "#" .. craftWire.id
clear_toasts()
O:Accept(db.orders[craftKey])
craftWire.s, craftWire.c, craftWire.v, craftWire.rg = "accepted", ME, 2, { LINEN_BOLT, 3, THREAD, 1 }
send_as(ANN, "ord.put", craftWire, "GUILD")
env.run(1)
local craftOrder = db.orders[craftKey]
T.check("confirmation offers to craft when your bags hold the materials", ns.Toast:Current()
    and ns.Toast:Current().buttons == "craft" and ns.Toast:Frame().primary.label:GetText() == "Craft x2"
    and ns.Toast:Frame().primary:IsEnabled())
env.openedRecipe, env.crafted = nil, nil
step("craft from the popup, profession closed", function() ns.Toast:Frame().primary:Click() end)
T.check("craft opens the profession at the recipe first", env.openedRecipe == SHIRT and env.crafted == nil)
openProfession = TAILORING
env.fire("TRADE_SKILL_SHOW")
env.run(1)
T.check("opening the profession offers the craft again", ns.Toast:Current() and ns.Toast:Current().buttons == "craft"
    and ns.Toast:Current().title == "Ready to craft: Brown Linen Shirt x2")
step("craft from the popup, profession open", function() ns.Toast:Frame().primary:Click() end)
T.check("craft crafts every missing one", env.crafted and env.crafted.id == SHIRT and env.crafted.count == 2)
env.fire("BAG_UPDATE_DELAYED")
env.run(1)
T.check("no second popup for the same order", ns.Toast:Current() == nil)

step("show the order you craft", function()
    page.tabs:Select("orders")
    board.filter = "all"
    board:Select(craftKey)
end)
T.check("the order offers Craft while you have the materials", board.current == craftOrder
    and board.primary.label:GetText() == "Craft x2" and board.primary:IsEnabled())
env.crafted = nil
step("craft from the order", function() board.primary:Click() end)
T.check("the order's craft button crafts", env.crafted and env.crafted.count == 2)
env.fire("MAIL_SHOW")
local function mail_row(order)
    for _, row in ipairs(panel.rows) do
        if row:IsShown() and row.order == order then return row end
    end
end
local craftRow = mail_row(craftOrder)
T.check("mailbox lists what you craft, not crafted yet", craftRow and craftRow.detail:GetText() == "for Ann Lee  ·  craft it first"
    and not craftRow.fill:IsEnabled())
bags[1] = { { itemID = 4344, stackCount = 2 }, { itemID = LINEN_BOLT, stackCount = 1 } }
env.fire("BAG_UPDATE_DELAYED")
env.run(1)
T.check("once crafted the order offers Done and says how it ends", board.current == craftOrder and board.primary.label:GetText() == "Done"
    and board.hint:GetText():find("mail or trade it to Ann Lee", 1, true) ~= nil, board.hint:GetText())
env.fire("TRADE_SKILL_CLOSE")
openProfession = nil

----------------------------------------------------------------------------------------------------
-- Mail and trades confirm orders
----------------------------------------------------------------------------------------------------
wipe(attached)
env.fire("MAIL_SHOW")
craftRow = mail_row(craftOrder)
T.check("crafted items can be mailed", craftRow and craftRow.detail:GetText() == "for Ann Lee" and craftRow.fill:IsEnabled())
step("fill the mail to the requester", function() craftRow.fill:Click() end)
T.check("mail filled with the requester and what you crafted", SendMailNameEditBox:GetText() == ANN
    and slot_text(1) == "4344x2" and slot_text(2) == "-", slot_text(1))
env.sent = {}
SendMail(ANN, SendMailSubjectEditBox:GetText(), "")
env.fire("MAIL_SEND_SUCCESS")
env.run(1)
local doneAct = find_sent("ord.act", "WHISPER", whisper(ANN))
T.check("mailing what you crafted marks the order done", craftOrder.delivered ~= nil and doneAct and doneAct.payload.a == "done"
    and doneAct.payload.id == craftWire.id and craftOrder.log[#craftOrder.log].e == "delivered"
    and printed("sent to Ann Lee: order done") ~= nil)
T.check("delivered orders leave the mailbox panel", mail_row(craftOrder) == nil)
step("delivered order", function() board:Select(craftKey) end)
T.check("the order shows who has it", board.info.status.value:GetText() == "Sent to Ann Lee")
craftWire.s, craftWire.v = "done", 3
send_as(ANN, "ord.put", craftWire, "GUILD")
env.run(1)
T.check("requester's done closes it without another popup", db.orders[craftKey].status == "done" and ns.Toast:Current() == nil)

local offline = { id = 170000001100, r = BOLT, p = TAILORING, i = LINEN_BOLT, q = 1, s = "accepted", c = ME, v = 2, at = math.floor(env.now) }
send_as(CID, "ord.put", offline, "GUILD")
env.run(1)
wipe(attached)
attached[1] = { itemID = LINEN_BOLT, count = 1 }
env.sent = {}
SendMail(CID, "here you go", "")
env.fire("MAIL_SEND_SUCCESS")
env.run(1)
local offlineOrder = db.orders[CID .. "#" .. offline.id]
T.check("a mail you wrote yourself counts too, offline requesters hear it later", offlineOrder.delivered ~= nil
    and find_sent("ord.act") == nil and printed("styx tells them once they're online") ~= nil)
send_as(CID, "ord.list", { o = { offline } }, "GUILD")
env.run(1)
local late = find_sent("ord.act", "WHISPER", whisper(CID))
T.check("done goes out once the requester is back", late and late.payload.a == "done" and late.payload.id == offline.id)
wipe(attached)

local function trade(partner, give, get, complete)
    env.tradePartner = partner
    tradeGive, tradeGet = give, get
    env.fire("TRADE_SHOW")
    env.fire("TRADE_PLAYER_ITEM_CHANGED", 1)
    env.fire("TRADE_ACCEPT_UPDATE", 1, 1)
    if complete then env.fire("UI_INFO_MESSAGE", 0, ERR_TRADE_COMPLETE) end
    env.fire("TRADE_CLOSED")
    tradeGive, tradeGet = {}, {}
    env.run(1)
end

local bobWire = { id = 170000001200, r = BOLT, p = TAILORING, i = LINEN_BOLT, q = 1, s = "accepted", c = ME, v = 2, at = math.floor(env.now) }
send_as(BOB, "ord.put", bobWire, "GUILD")
env.run(1)
local bobOrder = db.orders[BOB .. "#" .. bobWire.id]
env.sent = {}
trade(BOB, { { itemID = LINEN_BOLT, count = 1 } }, {}, false)
T.check("a cancelled trade changes nothing", bobOrder.delivered == nil and find_sent("ord.act") == nil)
trade(ANN, { { itemID = LINEN_BOLT, count = 1 } }, {}, true)
T.check("trading the item to someone else changes nothing", bobOrder.delivered == nil and find_sent("ord.act") == nil)
trade(BOB, { { itemID = LINEN_BOLT, count = 1 } }, {}, true)
local tradedDone = find_sent("ord.act", "WHISPER", whisper(BOB))
T.check("trading what you crafted to the requester marks it done", bobOrder.delivered ~= nil and tradedDone
    and tradedDone.payload.a == "done")
clear_toasts()

local traded = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 1, mats = true })
send_as(BOB, "ord.act", { id = traded.id, a = "accept" }, "WHISPER")
env.run(1)
trade(BOB, { { itemID = SILVERLEAF, count = 1 } }, {}, true)
T.check("trading your materials to the crafter counts as sent", traded.matsSent == true
    and printed("Materials for") ~= nil and traded.log[#traded.log].e == "mailed")
trade(BOB, {}, { { itemID = POTION, count = 1 } }, true)
T.check("getting the item in a trade closes your order", traded.received ~= nil and traded.status == "done"
    and printed("Bob Smith sent you") ~= nil)
clear_toasts()

----------------------------------------------------------------------------------------------------
-- Upkeep
----------------------------------------------------------------------------------------------------
local old = O:Create({ recipe = LESSER, prof = ALCHEMY, qty = 1 })
old.created = env.now - 8 * DAY
local theirs = db.orders[ANN .. "#" .. fresh.id]
theirs.created = env.now - 8 * DAY
O:Prune()
T.check("orders expire after a week", old.status == "expired" and theirs.status == "expired" and O:Rank(old) == 5)
env.now = env.now + 4 * DAY
O:Prune()
T.check("others' closed orders pruned after a few days, yours stay as history", db.orders[O:Key(old)] ~= nil
    and db.orders[ANN .. "#" .. fresh.id] == nil)
local owed = O:Create({ recipe = MINOR, prof = ALCHEMY, qty = 1, mats = true })
send_as(BOB, "ord.act", { id = owed.id, a = "accept" }, "WHISPER")
env.run(1)
O:MarkMailed(owed)
O:Cancel(owed)
env.now = env.now + 91 * DAY
O:Prune()
T.check("history ends after 90 days, owed materials stay", db.orders[O:Key(old)] == nil and db.orders[O:Key(owed)] ~= nil
    and O:Owed(owed) == BOB)

env.check_layout(T)
T.check("no errors reported", #env.errors == 0, env.errors[1])
T.done()
