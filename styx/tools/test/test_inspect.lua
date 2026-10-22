local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

----------------------------------------------------------------------------------------------------
-- Client mocks
----------------------------------------------------------------------------------------------------
local SLOT_IDS = {
    HeadSlot = 1, NeckSlot = 2, ShoulderSlot = 3, ShirtSlot = 4, ChestSlot = 5, WaistSlot = 6, LegsSlot = 7,
    FeetSlot = 8, WristSlot = 9, HandsSlot = 10, Finger0Slot = 11, Finger1Slot = 12, Trinket0Slot = 13,
    Trinket1Slot = 14, BackSlot = 15, MainHandSlot = 16, SecondaryHandSlot = 17, TabardSlot = 19,
}

local ITEMS = {
    [16921] = { "Halo of Transcendence", 66, 4 },
    [18814] = { "Choker of the Fire Lord", 78, 4 },
    [16924] = { "Pauldrons of Transcendence", 66, 4 },
    [16923] = { "Robes of Transcendence", 66, 4 },
    [6795]  = { "White Swashbuckler's Shirt", 1, 1 },
    [12345] = { "Gauntlets Not Yet Cached" },
    [17063] = { "Band of Accuria", 78, 4 },
    [18608] = { "Benediction", 75, 5 },
    [19367] = { "Dragon's Touch", 70, 4 },
    [12927] = { "Truestrike Shoulders", 63, 3 },
    [11122] = { "Carrot on a Stick", 24, 2 },
    [13361] = { "Skullforge Reaver", 63, 3 },
    [13362] = { "Letter of Introduction", 1, 1 },
}
local QUALITY = { { 1, 1, 1 }, { 0.12, 1, 0 }, { 0, 0.44, 0.87 }, { 0.64, 0.21, 0.93 }, { 1, 0.5, 0 } }

local function item_link(id)
    return string.format("|cffa335ee|Hitem:%d::::::::60:::::::::|h[%s]|h|r", id, ITEMS[id][1])
end

local function item_id(link)
    return tonumber(link:match("item:(%d+)"))
end

local gear = {
    player = {
        [1] = item_link(16921), [2] = item_link(18814), [3] = item_link(16924), [4] = item_link(6795),
        [5] = item_link(16923), [10] = item_link(12345), [11] = item_link(17063), [16] = item_link(18608),
        [18] = item_link(19367),
    },
    target = { [3] = item_link(12927), [13] = item_link(11122), [16] = item_link(13361) },
}
local loadingIds = { target = {} }

GetInventorySlotInfo = function(name)
    local id = SLOT_IDS[name]
    if not id then error("Invalid inventory slot " .. tostring(name)) end
    return id, "Interface\\PaperDoll\\UI-PaperDoll-Slot-" .. name
end
INVSLOT_RANGED = 18
HEADSLOT, TABARDSLOT, TRINKET0SLOT, TRINKET0SLOT_UNIQUE = "Head", "Tabard", "Trinket", "Trinket 1"
C_PaperDollInfo = {
    GetInventorySlotInfoForInvSlot = function() return "RangedSlot", "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged" end,
    GetInspectItemLevel = function(unit) return unit == "target" and 58 or 0 end,
}
GetInventoryItemLink = function(unit, slot) return gear[unit] and gear[unit][slot] end
GetInventoryItemID = function(unit, slot)
    local link = GetInventoryItemLink(unit, slot)
    return (link and item_id(link)) or (loadingIds[unit] and loadingIds[unit][slot])
end
GetAverageItemLevel = function() return 61.25, 60.5, 60.5 end
GetGuildInfo = function(unit) if unit == "player" then return "styx", "Officer", 1 end end
C_Item = {
    GetItemInfoInstant = function(link)
        local id = item_id(link)
        return id, "Armor", "Cloth", "INVTYPE_HEAD", 1000 + id
    end,
    GetDetailedItemLevelInfo = function(link) return ITEMS[item_id(link)][2] end,
    GetItemQualityByID = function(link) return ITEMS[item_id(link)][3] end,
    GetItemQualityColor = function(quality) return QUALITY[quality][1], QUALITY[quality][2], QUALITY[quality][3], "ffffffff" end,
}
LOCALIZED_CLASS_NAMES_MALE = { MAGE = "Mage", WARRIOR = "Warrior", PRIEST = "Priest", ROGUE = "Rogue" }

local units = {}
local base = { UnitName = UnitName, UnitClass = UnitClass, UnitLevel = UnitLevel, UnitGUID = UnitGUID }
UnitName = function(unit) if units[unit] then return units[unit].name end return base.UnitName(unit) end
UnitClass = function(unit) if units[unit] then return units[unit].className, units[unit].class end return base.UnitClass(unit) end
UnitLevel = function(unit) if units[unit] then return units[unit].level end return base.UnitLevel(unit) end
UnitGUID = function(unit) if units[unit] then return units[unit].guid end return base.UnitGUID(unit) end
UnitRace = function(unit) if units[unit] then return units[unit].race, units[unit].race, 3 end return "Gnome", "Gnome", 7 end
UnitExists = function(unit) return unit == "player" or units[unit] ~= nil end
UnitIsPlayer = UnitExists
UnitIsVisible = function(unit) return units[unit] ~= nil and units[unit].visible or false end
CanInspect = function(unit) return units[unit] ~= nil end
CheckInteractDistance = function(unit) return units[unit] ~= nil and units[unit].near or false end
GetInspectSpecialization = function(unit) return units[unit] and units[unit].spec or 0 end
GetSpecializationInfoByID = function(id) if id == 71 then return 71, "Arms" end end

local notified, cleared = {}, 0
NotifyInspect = function(unit) notified[#notified + 1] = unit end
ClearInspectPlayer = function() cleared = cleared + 1 end

local linked, tooltipLink
HandleModifiedItemClick = function(link) linked = link return true end
GameTooltip.SetHyperlink = function(_, link) tooltipLink = link end

local menus = {}
Menu = { ModifyMenu = function(tag, callback) menus[tag] = callback return {} end }

local CID = { name = "Cid", class = "WARRIOR", className = "Warrior", level = 58, guid = "Player-1-00000C1D",
    race = "Dwarf", spec = 71, visible = true, near = true }

----------------------------------------------------------------------------------------------------
-- Load
----------------------------------------------------------------------------------------------------
env.roster = {
    { name = "Bob", class = "WARRIOR", level = 60, rank = "Officer" },
    { name = "Ann", class = "PRIEST", level = 58, online = false },
    { name = "Dan", class = "ROGUE", level = 60 },
    { name = "Me", class = "MAGE", level = 60 },
}
env.load_toc(ADDONS, "styx")
env.load_toc(ADDONS, "styx_inspect")
env.login({ "styx", "styx_inspect" })
env.fire("GUILD_ROSTER_UPDATE")
env.run(8)
env.sent = {}

local Inspect = styx.Inspect
local outbox = {}
local send = styx.Comm.Send
styx.Comm.Send = function(self, kind, payload, channel, target, priority)
    outbox[#outbox + 1] = { kind = kind, payload = payload, channel = channel, target = target }
    return send(self, kind, payload, channel, target, priority)
end

local function last_sent(kind)
    for i = #outbox, 1, -1 do
        if outbox[i].kind == kind then return outbox[i] end
    end
end

local function count_sent(kind)
    local count = 0
    for _, message in ipairs(outbox) do
        if message.kind == kind then count = count + 1 end
    end
    return count
end

local function to(name)
    return function(message) return message.target == name end
end

local function slot(id)
    for _, entry in ipairs(Inspect.slots) do
        if entry.id == id then return entry end
    end
end

local TIMEOUT_TEXT = "no reply — they may be offline or not using styx"

----------------------------------------------------------------------------------------------------
-- Setup
----------------------------------------------------------------------------------------------------
T.check("saved variables ready", type(styx_inspectDB) == "table" and Inspect.db == styx_inspectDB and type(styx_inspectDB.cache) == "table")
local def = styx.pages.inspect
T.check("page registered as a Guild module", def and def.module and def.section == "Guild" and def.icon == "shirt" and def.order == 40)
T.check("19 character slots", #Inspect.slots == 19, #Inspect.slots)
T.check("slot ids and empty art from GetInventorySlotInfo", slot(1).key == "HeadSlot" and slot(1).texture == "Interface\\PaperDoll\\UI-PaperDoll-Slot-HeadSlot" and slot(4).key == "ShirtSlot")
T.check("failed slot lookup falls back to INVSLOT_ and C_PaperDollInfo art", slot(18) and slot(18).key == "RangedSlot" and slot(18).texture == "Interface\\PaperDoll\\UI-PaperDoll-Slot-Ranged")
T.check("localized slot labels", slot(1).label == "Head" and slot(13).label == "Trinket 1" and slot(19).label == "Tabard")

local mine = Inspect:Collect()
T.check("collect reads my gear and character", mine.items[1] == gear.player[1] and mine.items[19] == nil and mine.ilvl == 60.5
    and mine.class == "MAGE" and mine.race == "Gnome" and mine.spec == 63 and mine.specName == "Fire" and mine.rank == "Officer"
    and type(mine.time) == "number")

----------------------------------------------------------------------------------------------------
-- styx round trip with Bob
----------------------------------------------------------------------------------------------------
styx.Guild.users.Bob = { class = "WARRIOR", level = 60, specName = "Arms", v = "1.0.0", modules = { "inspect" } }
styx.callbacks:Fire("USERS_CHANGED", "Bob")

Inspect:Open("Bob")
local frame = styxInspectFrame
local request = last_sent("inspect.request")
T.check("request whispered to Bob", request and request.channel == "WHISPER" and request.target == "Bob")
T.check("window opens in loading state", frame and frame:IsShown() and frame.player == "Bob" and frame.loading
    and frame.status:GetText() == "Asking Bob for their gear...", frame and frame.status:GetText())
T.check("header uses roster info while loading", frame.title:GetText():find("Bob", 1, true) ~= nil and frame.info:GetText() == "Level 60 Warrior", frame.info:GetText())
T.check("class art instead of a model without a unit", frame.art:IsShown() and not frame.model:IsShown() and frame.art.name:GetText():find("Bob", 1, true) ~= nil)
local special = false
for _, name in ipairs(UISpecialFrames) do special = special or name == "styxInspectFrame" end
T.check("window closes with escape", special)

env.run(1)
env.deliver("Bob", to("Bob"))
local reply = last_sent("inspect.reply")
T.check("request from Bob answered by whisper with my gear", reply and reply.channel == "WHISPER" and reply.target == "Bob"
    and reply.payload.items[1] == gear.player[1] and reply.payload.items[16] == gear.player[16] and reply.payload.ilvl == 60.5
    and reply.payload.level == 60 and reply.payload.class == "MAGE" and reply.payload.race == "Gnome" and reply.payload.sex == 2
    and reply.payload.spec == 63 and reply.payload.specName == "Fire" and reply.payload.rank == "Officer" and type(reply.payload.time) == "number")

env.run(3)
env.deliver("Bob", to("Bob"))
local cached = styx_inspectDB.cache.Bob
T.check("reply from Bob cached", cached and cached.items[16] == gear.player[16] and cached.ilvl == 60.5 and cached.class == "MAGE")

local head, shirt, hands, tabard = frame.slots[1], frame.slots[4], frame.slots[10], frame.slots[19]
T.check("slots show item icons", head.link == gear.player[1] and head.icon:GetTexture() == 1000 + 16921 and frame.slots[18].link == gear.player[18])
T.check("item level per slot", head.level:GetText() == "66" and frame.slots[16].level:GetText() == "75", head.level:GetText())
T.check("quality colored borders", head.borderEdges[1]._ccolor == "0.64,0.21,0.93" and frame.slots[16].borderEdges[1]._ccolor == "1.00,0.50,0.00")
T.check("shirt has no item level", shirt.icon:GetTexture() == 1000 + 6795 and shirt.level:GetText() == "")
T.check("empty slot shows its slot art", tabard.link == nil and tabard.icon:GetTexture() == "Interface\\PaperDoll\\UI-PaperDoll-Slot-TabardSlot" and tabard.level:GetText() == "")
T.check("uncached item shows icon without level", hands.icon:GetTexture() == 1000 + 12345 and hands.level:GetText() == "")
T.check("header item level and as-of time", frame.itemLevel:GetText() == "60.5" and frame.stamp:GetText():find("^as of %d%d:%d%d$") ~= nil, frame.stamp:GetText())
T.check("header level, race and class", frame.info:GetText() == "Level 60 Gnome Mage", frame.info:GetText())
T.check("header spec and rank", frame.extra:GetText() == "Fire  ·  Officer", frame.extra:GetText())
T.check("status idle after the reply", not frame.loading and frame.status:GetText() == "Shift-click an item to link it in chat.")

ITEMS[12345][2], ITEMS[12345][3] = 62, 3
env.fire("GET_ITEM_INFO_RECEIVED", 12345, true)
env.run(0.5)
T.check("re-renders when item info arrives", hands.level:GetText() == "62" and hands.borderEdges[1]._ccolor == "0.00,0.44,0.87")

head:GetScript("OnEnter")(head)
T.check("item tooltip on hover", tooltipLink == gear.player[1])
tabard:GetScript("OnEnter")(tabard)
T.check("empty slot tooltip names the slot", GameTooltip:GetText() == "Tabard")
head:Click()
T.check("click links the item through HandleModifiedItemClick", linked == gear.player[1])
frame:GetScript("OnDragStop")(frame)
T.check("window position saved", styx_inspectDB.window.point == "CENTER")

local requestHandler = styx.Comm.handlers["inspect.request"]
local replies = count_sent("inspect.reply")
requestHandler({}, "Eve")
requestHandler({}, "Eve")
T.check("repeat requests within the cooldown are ignored", count_sent("inspect.reply") == replies + 1)

local replyHandler = styx.Comm.handlers["inspect.reply"]
replyHandler("garbage", "Eve")
replyHandler({ items = { [1] = "not a link", [2] = gear.player[2] }, ilvl = "high", level = 60, time = 9e9,
    rank = string.rep("x", 500), spec = 0 / 0, sex = math.huge }, "Zed")
local zed = styx_inspectDB.cache.Zed
T.check("malformed replies are dropped or sanitized", styx_inspectDB.cache.Eve == nil and zed and zed.items[1] == nil
    and zed.items[2] == gear.player[2] and zed.ilvl == nil and zed.level == 60 and zed.time <= time()
    and zed.rank == nil and zed.spec == nil and zed.sex == nil)
replyHandler({ items = {}, time = 0 / 0 }, "Zed")
T.check("a NaN timestamp still formats", Inspect.FormatStamp(styx_inspectDB.cache.Zed.time) ~= nil)
env.run(3)
env.sent = {}

----------------------------------------------------------------------------------------------------
-- Timeouts, offline members, cached views, yourself
----------------------------------------------------------------------------------------------------
Inspect:Open("Dan")
T.check("online member without known styx is still asked", last_sent("inspect.request").target == "Dan" and frame.loading)
env.run(6)
local ask = last_sent("inspect.ask")
T.check("no reply: the guild is asked for a copy", ask and ask.channel == "GUILD" and ask.payload.name == "Dan" and ask.payload.time == 0
    and frame.status:GetText() == "Asking the guild for Dan's latest gear...", frame.status:GetText())
env.run(6)
T.check("timeout message when nobody has a copy either", frame.status:GetText() == TIMEOUT_TEXT and Inspect:State("Dan") == "failed", frame.status:GetText())

local requests = count_sent("inspect.request")
Inspect:Open("Ann")
T.check("offline member is not whispered, the guild is asked instead", count_sent("inspect.request") == requests
    and last_sent("inspect.ask").payload.name == "Ann" and frame.loading)
env.run(6)
T.check("offline once nobody has a copy", frame.status:GetText() == "offline", frame.status:GetText())

Inspect:Open("Bob")
T.check("cached gear shown while asking again", frame.slots[1].link == gear.player[1] and frame.loading and frame.stamp:GetText() ~= "")
env.run(6)
T.check("the guild is asked for anything newer than my copy", last_sent("inspect.ask").payload.time == styx_inspectDB.cache.Bob.time)
env.run(6)
T.check("cached gear kept after a timeout", frame.slots[1].link == gear.player[1] and frame.status:GetText() == TIMEOUT_TEXT)
env.sent = {}

----------------------------------------------------------------------------------------------------
-- Copies shared by other guild members
----------------------------------------------------------------------------------------------------
local askHandler, shareHandler = styx.Comm.handlers["inspect.ask"], styx.Comm.handlers["inspect.share"]
local annGear = { items = { [3] = gear.target[3], [16] = gear.target[16] }, level = 58, class = "PRIEST", time = time() - 600 }
Inspect:Open("Ann")
shareHandler({ name = "Ann", data = annGear }, "Bob")
T.check("a copy shared by Bob fills the window", styx_inspectDB.cache.Ann and styx_inspectDB.cache.Ann.time == annGear.time
    and frame.slots[16].link == gear.target[16] and not frame.loading and frame.stamp:GetText() ~= "", frame.status:GetText())
shareHandler({ name = "Ann", data = { items = { [1] = gear.player[1] }, time = annGear.time - 60 } }, "Dan")
shareHandler({ name = "Ann", data = { items = { [1] = gear.player[1] } } }, "Dan")
T.check("older or undated copies are ignored", styx_inspectDB.cache.Ann.items[1] == nil and styx_inspectDB.cache.Ann.time == annGear.time)

local shares = count_sent("inspect.share")
askHandler({ name = "Ann", time = 0 }, "Eve")
env.run(2.5)
local shared = last_sent("inspect.share")
T.check("my newer copy is shared on the guild channel", count_sent("inspect.share") == shares + 1 and shared.channel == "GUILD"
    and shared.payload.name == "Ann" and shared.payload.data.time == annGear.time and shared.payload.data.items[16] == gear.target[16])
askHandler({ name = "Ann", time = annGear.time }, "Eve")
env.run(2.5)
T.check("no answer when the asker's copy is as new", count_sent("inspect.share") == shares + 1)
askHandler({ name = "Ann", time = 0 }, "Eve")
shareHandler({ name = "Ann", data = annGear }, "Dan")
env.run(2.5)
T.check("someone else answering first keeps me quiet", count_sent("inspect.share") == shares + 1)
askHandler({ name = "Me", time = 0 }, "Eve")
env.run(2.5)
shared = last_sent("inspect.share")
T.check("asked about myself: I answer with my current gear", count_sent("inspect.share") == shares + 2 and shared.payload.name == "Me"
    and shared.payload.data.items[1] == gear.player[1])
askHandler({ name = "Nobody", time = 0 }, "Eve")
askHandler({ name = string.rep("x", 99), time = 0 }, "Eve")
askHandler({ name = "Ann", time = 0 / 0 }, "Eve")
askHandler("garbage", "Eve")
env.run(2.5)
T.check("unknown players and malformed asks get no answer", count_sent("inspect.share") == shares + 2)
env.sent = {}

requests = count_sent("inspect.request")
Inspect:Open("Me")
T.check("inspecting yourself needs no request", count_sent("inspect.request") == requests and styx_inspectDB.cache.Me
    and styx_inspectDB.cache.Me.items[1] == gear.player[1] and frame.slots[1].link == gear.player[1])

----------------------------------------------------------------------------------------------------
-- In-range inspect for a player without styx
----------------------------------------------------------------------------------------------------
units.target = CID
loadingIds.target[17] = 13362
Inspect:OpenUnit("target")
T.check("target without styx uses NotifyInspect", notified[#notified] == "target" and frame.player == "Cid" and Inspect:State("Cid") == "pending")
T.check("inspect loading text", frame.status:GetText() == "Inspecting Cid...", frame.status:GetText())
T.check("3D model for a visible unit", frame.model:IsShown() and not frame.art:IsShown())
env.fire("INSPECT_READY", "Player-1-00000C1D")
T.check("waits while an item link is still loading", Inspect:State("Cid") == "pending" and cleared == 0)
gear.target[17], loadingIds.target[17] = item_link(13362), nil
env.run(1)
local cid = styx_inspectDB.cache.Cid
T.check("inspect result cached", cid and cid.items[16] == gear.target[16] and cid.items[17] == gear.target[17] and cid.ilvl == 58
    and cid.level == 58 and cid.class == "WARRIOR" and cid.race == "Dwarf" and cid.spec == 71 and cid.specName == "Arms")
T.check("inspect cleared afterwards", cleared == 1)
T.check("window shows the inspected gear", frame.slots[16].link == gear.target[16] and frame.itemLevel:GetText() == "58" and frame.info:GetText() == "Level 58 Dwarf Warrior")

local SECRET = setmetatable({}, { __tostring = function() return "secret" end })
local isSecret = styx.IsSecret
styx.IsSecret = function(value) return value == SECRET end
CID.level = SECRET
Inspect:Request("Cid", "target")
env.fire("INSPECT_READY", "Player-1-00000C1D")
T.check("secret unit values are skipped", styx_inspectDB.cache.Cid.level == nil and styx_inspectDB.cache.Cid.items[16] == gear.target[16])
CID.name = SECRET
Inspect:OpenUnit("target")
T.check("secret target name is never used", env.printed[#env.printed]:find("Target a player", 1, true) ~= nil)
styx.IsSecret = isSecret
CID.name, CID.level = "Cid", 58

CID.near = false
Inspect:OpenUnit("target")
T.check("out of range target without styx: the guild is asked", frame.status:GetText() == "Asking the guild for Cid's latest gear...", frame.status:GetText())
env.run(6)
T.check("then it says why", frame.status:GetText() == "not in inspect range and not using styx", frame.status:GetText())
CID.near = true
units.target = nil
Inspect:OpenUnit("target")
T.check("no player target prints a hint", env.printed[#env.printed]:find("Target a player", 1, true) ~= nil)
units.target = CID

----------------------------------------------------------------------------------------------------
-- Page
----------------------------------------------------------------------------------------------------
local page = styx:OpenPage("inspect")
T.check("inspect page builds", page and page:IsShown() and page.list ~= nil and page.target ~= nil)
T.check("members listed online first", #page.list.data == 4 and page.list.data[1].online and not page.list.data[4].online)
T.check("summary counts", page.summary:GetText() == "4 members, 3 online, 1 use styx", page.summary:GetText())
page.search:SetText("bo")
local row = page.list.rows[1]
T.check("search filters the list", #page.list.data == 1 and page.list.data[1].name == "Bob")
T.check("row marks styx users and shows cached item level", row.badge:IsShown() and row.name:GetText():find("Bob", 1, true) ~= nil
    and row.gear:GetText():find("60.5 ilvl", 1, true) ~= nil, row.gear:GetText())
T.check("row shows level and spec", row.level:GetText() == "Level 60  ·  Arms", row.level:GetText())
page.search:SetText("dan")
T.check("non styx members are not marked", page.list.data[1].name == "Dan" and not page.list.rows[1].badge:IsShown())
page.search:SetText("zzz")
T.check("empty search state", #page.list.data == 0 and page.empty:IsShown() and page.empty:GetText() == "No guild members match your search.")
page.search:SetText("bo")
page.list.rows[1]:Click()
T.check("clicking a member opens the window", frame:IsShown() and frame.player == "Bob" and last_sent("inspect.request").target == "Bob")
page.search:SetText("")
env.run(11)

local inspections = #notified
page.target:Click()
T.check("Inspect Target uses the in-range API without styx", #notified == inspections + 1 and frame.player == "Cid")
env.fire("INSPECT_READY", "Player-1-00000C1D")
units.target = { name = "Bob", class = "WARRIOR", className = "Warrior", level = 60, guid = "Player-1-00000B0B", race = "Orc", visible = true, near = true }
requests = count_sent("inspect.request")
page.target:Click()
T.check("Inspect Target asks styx users over styx", count_sent("inspect.request") == requests + 1 and last_sent("inspect.request").target == "Bob"
    and #notified == inspections + 1 and frame.model:IsShown())
units.target = CID
env.run(11)

----------------------------------------------------------------------------------------------------
-- Slash command and unit menus
----------------------------------------------------------------------------------------------------
requests = count_sent("inspect.request")
SlashCmdList.STYX("inspect Bob")
T.check("/styx inspect Bob", frame:IsShown() and frame.player == "Bob" and count_sent("inspect.request") == requests + 1)
env.run(11)
SlashCmdList.STYX("inspect bob")
T.check("/styx inspect matches names without case", frame.player == "Bob" and count_sent("inspect.request") == requests + 2)
inspections = #notified
SlashCmdList.STYX("inspect")
T.check("/styx inspect without a name inspects the target", frame.player == "Cid" and #notified == inspections + 1)
env.fire("INSPECT_READY", "Player-1-00000C1D")

local function menu_root()
    local root = { buttons = {} }
    function root:CreateDivider() self.divided = true end
    function root:CreateButton(text, callback) self.buttons[#self.buttons + 1] = { text = text, callback = callback } end
    return root
end
T.check("unit menus registered", menus.MENU_UNIT_PLAYER and menus.MENU_UNIT_PARTY and menus.MENU_UNIT_RAID_PLAYER
    and menus.MENU_UNIT_FRIEND and menus.MENU_UNIT_COMMUNITIES_GUILD_MEMBER and true)
local root = menu_root()
menus.MENU_UNIT_PLAYER(nil, root, { unit = "target", name = "Cid" })
T.check("menu entry for an inspectable unit", root.divided and root.buttons[1] and root.buttons[1].text == "Inspect (styx)")
frame:Hide()
root.buttons[1].callback()
T.check("menu entry opens the window", frame:IsShown() and frame.player == "Cid")
local guildRoot = menu_root()
menus.MENU_UNIT_COMMUNITIES_GUILD_MEMBER(nil, guildRoot, { name = "Dan-MyRealm" })
T.check("menu entry for a guild member without a unit", guildRoot.buttons[1] ~= nil)
guildRoot.buttons[1].callback()
T.check("guild menu entry inspects that member", frame.player == "Dan")
local strangerRoot, selfRoot = menu_root(), menu_root()
menus.MENU_UNIT_FRIEND(nil, strangerRoot, { name = "Zed" })
menus.MENU_UNIT_FRIEND(nil, selfRoot, { name = "Me" })
T.check("no menu entry for strangers or yourself", #strangerRoot.buttons == 0 and #selfRoot.buttons == 0)
menus.MENU_UNIT_FRIEND(nil, nil, nil)
menus.MENU_UNIT_FRIEND(nil, menu_root(), "not a table")
T.check("menu callback tolerates missing data", true)

T.check("no errors reported", #env.errors == 0, env.errors[1])
env.check_layout(T)
T.done()
