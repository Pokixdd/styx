local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

----------------------------------------------------------------------------------------------------
-- Extra mocks: classes and specs (Forever: one spec per class, named after the class; Druid gets
-- retail-like specs here to cover the API path), spells, party/raid APIs, cursor.
----------------------------------------------------------------------------------------------------
MEMBERS_PER_RAID_GROUP = 5
MAX_PARTY_MEMBERS = 4
MAX_RAID_MEMBERS = 40

local CLASSES = {
    [1] = { "Warrior", "WARRIOR" }, [2] = { "Paladin", "PALADIN" }, [3] = { "Hunter", "HUNTER" },
    [4] = { "Rogue", "ROGUE" }, [5] = { "Priest", "PRIEST" }, [7] = { "Shaman", "SHAMAN" },
    [8] = { "Mage", "MAGE" }, [9] = { "Warlock", "WARLOCK" }, [11] = { "Druid", "DRUID" },
}
local FOREVER_SPEC = { [1] = 1491, [2] = 1486, [3] = 1485, [4] = 1488, [5] = 1487, [7] = 1489, [8] = 1482, [9] = 1490 }
local DRUID_SPECS = { { 102, "Balance" }, { 103, "Feral" }, { 104, "Guardian" }, { 105, "Restoration" } }

LOCALIZED_CLASS_NAMES_MALE = {}
for _, class in pairs(CLASSES) do LOCALIZED_CLASS_NAMES_MALE[class[2]] = class[1] end
function GetNumClasses() return 11 end
function GetClassInfo(id)
    local class = CLASSES[id]
    if class then return class[1], class[2], id end
end
function GetNumSpecializationsForClassID(classID)
    if classID == 11 then return #DRUID_SPECS end
    return FOREVER_SPEC[classID] and 1 or 0
end
function GetSpecializationInfoForClassID(classID, index)
    if classID == 11 then
        local spec = DRUID_SPECS[index]
        if spec then return spec[1], spec[2], "", 700000 + spec[1], "DAMAGER" end
        return
    end
    if index == 1 and FOREVER_SPEC[classID] then
        return FOREVER_SPEC[classID], CLASSES[classID][1], "", 626000 + classID, "DAMAGER"
    end
end

local SPELL_NAMES = { [1038] = "Salvation" }
local ENCRYPTED = { [11723] = true }
C_Spell = {
    GetSpellInfo = function(id)
        if ENCRYPTED[id] then return nil end
        return { name = SPELL_NAMES[id] or ("Spell " .. id), iconID = 500000 + id }
    end,
    GetSpellTexture = function(id)
        if ENCRYPTED[id] then return nil end
        return 500000 + id
    end,
}

local invited, converted = {}, 0
C_PartyInfo = {
    InviteUnit = function(name) invited[#invited + 1] = name end,
    ConvertToRaid = function() converted = converted + 1 end,
}
local grouped = {}
function UnitInParty(name) return grouped[name] end
function UnitInRaid(name) return grouped[name] and 1 or nil end
function UnitIsGroupAssistant() return false end

local raid, raidMoves = {}, {}
function GetRaidRosterInfo(index)
    local member = raid[index]
    if member then return member.name, 0, member.group end
end
function SetRaidSubgroup(index, group)
    raidMoves[#raidMoves + 1] = "set"
    raid[index].group = group
end
function SwapRaidSubgroup(a, b)
    raidMoves[#raidMoves + 1] = "swap"
    raid[a].group, raid[b].group = raid[b].group, raid[a].group
end

local cursor = { 0, 0 }
function GetCursorPosition() return cursor[1], cursor[2] end

local officer = true
function IsGuildOfficer() return officer end
local serverNow = 1760000000
function GetServerTime() return serverNow end
local random = math.random

----------------------------------------------------------------------------------------------------
-- Load
----------------------------------------------------------------------------------------------------
env.roster = {
    { name = "Me", class = "MAGE", rankIndex = 1 },
    { name = "Hunt", class = "HUNTER" },
    { name = "Hunt2", class = "HUNTER" },
    { name = "Dru", class = "DRUID" },
    { name = "War", class = "WARRIOR" },
    { name = "Pala", class = "PALADIN" },
    { name = "Sham", class = "SHAMAN" },
    { name = "Prie", class = "PRIEST" },
    { name = "Rogu", class = "ROGUE" },
    { name = "Lock", class = "WARLOCK" },
    { name = "Mago", class = "MAGE" },
    { name = "Sleepy", class = "WARRIOR", online = false },
}
env.load_toc(ADDONS, "styx")

local fontStrings, tooltipTexts = {}, {}
local uiText = styx.UI.Text
styx.UI.Text = function(...)
    local fontString = uiText(...)
    fontStrings[#fontStrings + 1] = fontString
    return fontString
end
function GameTooltip:SetText(text) tooltipTexts[#tooltipTexts + 1] = text end
function GameTooltip:AddLine(text) tooltipTexts[#tooltipTexts + 1] = text end

local outbox = {}
local commSend = styx.Comm.Send
styx.Comm.Send = function(self, kind, payload, channel, target, priority)
    outbox[#outbox + 1] = { kind = kind, payload = payload, channel = channel, target = target, priority = priority }
    return commSend(self, kind, payload, channel, target, priority)
end
local function sent(kind)
    local list = {}
    for _, message in ipairs(outbox) do if message.kind == kind then list[#list + 1] = message end end
    return list
end

local ns = env.load_toc(ADDONS, "styx_raidplanner")
styx_raidplannerDB = { mode = 10, teams = { [10] = { { [3] = { name = "Legacy", class = "MAGE" } }, {} }, [20] = { {} } } }
env.login({ "styx", "styx_raidplanner" })
env.fire("GUILD_ROSTER_UPDATE")
local handlers = styx.Comm.handlers

local legacy = styx_raidplannerDB.plan
T.check("legacy local plan migrated into the shared document", legacy and legacy.updated == 0 and legacy.by == nil
    and legacy.teams[10][1][3].name == "Legacy" and styx_raidplannerDB.teams == nil)
env.run(16)
local versions = sent("raid.ver")
T.check("raid.ver sent to the guild ~15 s after login", #versions == 1 and versions[1].channel == "GUILD"
    and versions[1].payload.updated == 0)
handlers["raid.req"]({}, "Hunt", "WHISPER")
handlers["raid.ver"]({ updated = 0 }, "Hunt", "GUILD")
env.run(6)
T.check("legacy local plan (by = nil) is never broadcast", #sent("raid.plan") == 0)
legacy.teams[10][1][3] = nil

for _, list in pairs(ns.AURAS) do
    for _, aura in ipairs(list) do SPELL_NAMES[aura.spell] = SPELL_NAMES[aura.spell] or aura.name end
end
styx.Guild.users.Dru = { class = "DRUID", spec = 103, specName = "Feral" }
styx.Guild.users.Hunt = { class = "HUNTER", spec = 1485, specName = "Hunter" }
styx.Guild.users.War = { class = "WARRIOR", spec = 72, specName = "Fury" }

local Plan = ns.Plan
local function db_slot(team, slot, mode) return styx_raidplannerDB.plan.teams[mode or 10][team][slot] end
local function slot_frame(team, slot)
    local group = math.ceil(slot / 5)
    return ns.Teams.blocks[team].boxes[group].slots[(slot - 1) % 5 + 1]
end
local function aura_row(name)
    for _, row in ipairs(ns.Auras.rows) do if row.aura.name == name then return row end end
end
local GROUP_BUFF_TEXTS = { "no active group buffs", "group buffs", "provider's group" }
local function group_buff_text(text)
    if type(text) ~= "string" then return nil end
    for _, needle in ipairs(GROUP_BUFF_TEXTS) do
        if text:lower():find(needle, 1, true) then return text end
    end
end
local function shown_group_buff_text()
    for _, fontString in ipairs(fontStrings) do
        local hit = group_buff_text(fontString:GetText())
        if hit then return hit end
    end
    for _, list in ipairs({ tooltipTexts, env.printed }) do
        for _, text in ipairs(list) do
            if group_buff_text(text) then return text end
        end
    end
end
local function source_group_buff_text()
    for line in io.lines(ADDONS .. "/styx_raidplanner/styx_raidplanner.toc") do
        local file = line:match("^([%w_]+%.lua)")
        if file then
            local source = assert(io.open(ADDONS .. "/styx_raidplanner/" .. file, "r")):read("*a")
            if group_buff_text(source) then return file end
        end
    end
end
local function hover(frame) frame:GetScript("OnEnter")(frame) end
local function mark(name, team)
    local texture = aura_row(name).marks[team]
    return texture:IsShown() and (texture:GetTexture():match("check") and "check" or "x") or "hidden"
end

local function press(frame)
    cursor = { 0, 0 }
    frame:GetScript("OnMouseDown")(frame, "LeftButton")
end
local function release(frame) frame:GetScript("OnMouseUp")(frame, "LeftButton") end
local function click(frame)
    press(frame)
    release(frame)
end
local function right_click(frame) frame:GetScript("OnMouseUp")(frame, "RightButton") end
local function drag(from, to)
    press(from)
    to.IsMouseOver = function() return true end
    cursor = { 40, 30 }
    env.tick(0.05)
    release(from)
    to.IsMouseOver = nil
end

----------------------------------------------------------------------------------------------------
-- Page and layout
----------------------------------------------------------------------------------------------------
T.check("saved variables ready", Plan.db == styx_raidplannerDB and styx_raidplannerDB.mode == 10)
T.check("page registered as module", styx.pages.raid and styx.pages.raid.module == true and styx.pages.raid.section == "Raid")
local page = styx:OpenPage("raid")
T.check("page builds and shows", page ~= nil and page:IsShown() and ns.page == page)

local blocks = ns.Teams.blocks
T.check("10-man: two teams with two groups each", blocks[1]:IsShown() and blocks[2]:IsShown()
    and blocks[1].boxes[2]:IsShown() and not blocks[1].boxes[3]:IsShown() and blocks[2].boxes[2]:IsShown())
T.check("10-man: team titles", blocks[1].title:GetText() == "Team 1" and blocks[2].title:GetText() == "Team 2"
    and blocks[1].count:GetText() == "0/10", blocks[1].count:GetText())
T.check("10-man: buff list has two team columns", mark("Mark of the Wild", 1) == "x" and mark("Mark of the Wild", 2) == "x")
T.check("buff list: 22 buffs and 13 debuffs, no group buff section", #ns.Auras.rows == 35 and #ns.Auras.headers == 2
    and ns.Auras.headers[1].label:GetText() == "BUFFS" and ns.Auras.headers[2].label:GetText() == "DEBUFFS")
local scoped
for _, list in pairs(ns.AURAS) do
    for _, entry in ipairs(list) do scoped = scoped or entry.scope end
end
T.check("data table has no party scope left", scoped == nil, scoped)
T.check("group boxes hold only their five slots", blocks[1].boxes[1].buffs == nil and blocks[1].boxes[1].noBuffs == nil
    and #blocks[1].boxes[1].slots == 5 and #blocks[2].boxes[2].slots == 5)
T.check("no group buff text under empty groups", shown_group_buff_text() == nil, shown_group_buff_text())
T.check("spell names come from C_Spell", aura_row("Blessing of Salvation").name:GetText() == "Salvation")
local coe = aura_row("Curse of the Elements")
T.check("fallback name and icon when C_Spell has nothing", coe.name:GetText() == "Curse of the Elements"
    and coe.icon:GetTexture():match("QuestionMark") ~= nil)

page.modeTabs.buttons[2]:Click()
T.check("20-man: mode saved", styx_raidplannerDB.mode == 20)
T.check("20-man: one team with four groups", blocks[1]:IsShown() and not blocks[2]:IsShown()
    and blocks[1].boxes[4]:IsShown() and blocks[1].title:GetText() == "Team" and blocks[1].count:GetText() == "0/20")
T.check("20-man: one buff column", mark("Mark of the Wild", 1) == "x" and mark("Mark of the Wild", 2) == "hidden")
page.modeTabs.buttons[1]:Click()
T.check("back to 10-man", styx_raidplannerDB.mode == 10 and blocks[2]:IsShown() and not blocks[1].boxes[3]:IsShown())

----------------------------------------------------------------------------------------------------
-- Classes and specs
----------------------------------------------------------------------------------------------------
local classes = ns.Classes()
T.check("nine classes, sorted by name", #classes == 9 and classes[1].file == "DRUID" and classes[9].file == "WARRIOR")
local druid = ns.Specs("DRUID")
T.check("druid specs matched to the spec API by name", #druid == 3 and druid[2].name == "Feral" and druid[2].id == 103
    and druid[2].icon == 700103 and druid[3].id == 105)
local hunter = ns.Specs("HUNTER")
T.check("Forever spec API (one class spec): fallback names and spell icons", hunter[2].name == "Marksmanship"
    and hunter[2].id == nil and hunter[2].icon == 500000 + 1510)
T.check("palette: class icon plus three specs per class", #ns.Roster.palette.DRUID.buttons == 4
    and ns.Roster.palette.HUNTER.buttons[3].spec == "Marksmanship")

----------------------------------------------------------------------------------------------------
-- Roster, drag and drop
----------------------------------------------------------------------------------------------------
local list = ns.Roster.list
list:SetHeight(400)
ns.Roster:Refresh()
local function roster_row(name)
    for _, row in ipairs(list.rows) do
        if row:IsShown() and row.member and row.member.name == name then return row end
    end
end
T.check("roster lists the guild, online first", #list.data == 12 and list.data[12].name == "Sleepy")

drag(roster_row("Hunt"), slot_frame(1, 1))
local entry = db_slot(1, 1)
T.check("drag guild member into a slot", entry and entry.name == "Hunt" and entry.class == "HUNTER" and entry.spec == nil)
T.check("Forever-style user spec (class spec) leaves the spec open", entry and entry.spec == nil)
click(roster_row("Dru"))
T.check("click adds to the first empty slot, spec from the spec ID", db_slot(1, 2) and db_slot(1, 2).name == "Dru"
    and db_slot(1, 2).spec == "Feral")
click(roster_row("War"))
T.check("spec from the user's spec name", db_slot(1, 3) and db_slot(1, 3).spec == "Fury")
T.check("placed members are marked in the roster", roster_row("Hunt").placed:IsShown()
    and not roster_row("Pala").placed:IsShown())
T.check("slot shows the player", slot_frame(1, 1).name:GetText():match("Hunt") ~= nil and not slot_frame(1, 1).empty:IsShown())

drag(slot_frame(1, 1), slot_frame(1, 6))
T.check("move to an empty slot", db_slot(1, 1) == nil and db_slot(1, 6).name == "Hunt")
drag(slot_frame(1, 2), slot_frame(1, 6))
T.check("drop on a filled slot swaps", db_slot(1, 2).name == "Hunt" and db_slot(1, 6).name == "Dru")
drag(slot_frame(1, 6), slot_frame(2, 1))
T.check("move into the other team", db_slot(1, 6) == nil and db_slot(2, 1).name == "Dru")
drag(roster_row("Dru"), slot_frame(1, 7))
T.check("dragging a planned member again moves it, no duplicate", db_slot(2, 1) == nil and db_slot(1, 7).name == "Dru")
right_click(slot_frame(1, 3))
T.check("right-click removes", db_slot(1, 3) == nil and Plan:Find("War") == nil)

drag(ns.Roster.palette.HUNTER.buttons[3], slot_frame(2, 1))
T.check("drag spec icon adds a placeholder", db_slot(2, 1) and db_slot(2, 1).name == nil
    and db_slot(2, 1).class == "HUNTER" and db_slot(2, 1).spec == "Marksmanship")
drag(roster_row("Hunt2"), slot_frame(2, 1))
T.check("player dropped on a same-class placeholder keeps its spec", db_slot(2, 1).name == "Hunt2"
    and db_slot(2, 1).spec == "Marksmanship")
click(ns.Roster.palette.PRIEST.buttons[1])
T.check("click on a class icon adds a placeholder without spec", db_slot(1, 1) and db_slot(1, 1).class == "PRIEST"
    and db_slot(1, 1).spec == nil)

local menu
local openMenu = styx.UI.OpenMenu
styx.UI.OpenMenu = function(anchor, options, current, onPick)
    menu = { anchor = anchor, options = options, current = current, pick = onPick }
end
click(slot_frame(1, 7))
T.check("click on a slot opens the spec menu", menu and menu.anchor == slot_frame(1, 7) and #menu.options == 4
    and menu.options[1].text == "No spec" and menu.current == "Feral")
menu.pick("Restoration")
T.check("spec change saved", db_slot(1, 7).spec == "Restoration")
menu = nil
click(slot_frame(1, 3))
T.check("empty slot has no menu", menu == nil)
styx.UI.OpenMenu = openMenu

click(roster_row("Pala"))
T.check("player without styx info gets no spec", db_slot(1, 3) and db_slot(1, 3).name == "Pala" and db_slot(1, 3).spec == nil)
styx.Guild.users.Pala = { class = "PALADIN", spec = 1486, specName = "Retribution" }
styx.callbacks:Fire("USERS_CHANGED", "Pala")
T.check("spec filled in when the player's styx info arrives", db_slot(1, 3).spec == "Retribution")
styx.Guild.users.Pala.specName = "Holy"
styx.callbacks:Fire("USERS_CHANGED", "Pala")
T.check("a chosen spec is not overwritten", db_slot(1, 3).spec == "Retribution")

table.insert(env.roster, { name = "Newbie", class = "ROGUE" })
env.fire("GUILD_ROSTER_UPDATE")
T.check("roster refreshes on guild roster updates", #list.data == 13 and roster_row("Newbie") ~= nil)

ns.Roster.searchBox:SetText("hun")
T.check("search filters the roster", #list.data == 2 and list.data[1].name == "Hunt")
ns.Roster.searchBox:SetText("")
ns.Roster.online:Click()
T.check("online only hides offline members", styx_raidplannerDB.onlineOnly == true and #list.data == 12)
ns.Roster.online:Click()

----------------------------------------------------------------------------------------------------
-- Coverage
----------------------------------------------------------------------------------------------------
blocks[1].clear:Click()
T.check("clear asks first", env.popup and env.popup.which == "styx_raidplanner_clear" and env.popup.a == "Team 1"
    and db_slot(1, 2) ~= nil)
StaticPopupDialogs.styx_raidplanner_clear.OnAccept(nil, 1)
T.check("clear empties the team", next(styx_raidplannerDB.plan.teams[10][1]) == nil and db_slot(2, 1) ~= nil)
blocks[2].clear:Click()
StaticPopupDialogs.styx_raidplanner_clear.OnAccept(nil, 2)

Plan:PlaceSpec("HUNTER", "Marksmanship", 1, 1)
T.check("Marksmanship hunter in group 1: Trueshot Aura for the whole team", mark("Trueshot Aura", 1) == "check"
    and mark("Trueshot Aura", 2) == "x")
Plan:PlaceSpec("HUNTER", "Survival", 2, 6)
T.check("Survival hunter gives no Trueshot Aura", mark("Trueshot Aura", 2) == "x" and mark("Scorpid Sting", 2) == "check")

Plan:PlaceSpec("DRUID", "Feral", 1, 2)
T.check("Feral druid: Leader of the Pack for the whole team", mark("Leader of the Pack", 1) == "check"
    and mark("Leader of the Pack", 2) == "x")
T.check("Feral druid: Faerie Fire for its team only", mark("Faerie Fire", 1) == "check" and mark("Faerie Fire", 2) == "x"
    and mark("Demoralizing Roar", 1) == "check" and mark("Mark of the Wild", 1) == "check")
T.check("Feral druid: no Moonkin Form", mark("Moonkin Form", 1) == "x" and mark("Insect Swarm", 1) == "x")
Plan:PlaceSpec("DRUID", "Balance", 2, 7)
T.check("Balance druid in group 2: Moonkin Form for the whole team", mark("Moonkin Form", 2) == "check"
    and mark("Insect Swarm", 2) == "check" and mark("Leader of the Pack", 2) == "x")

Plan:PlaceSpec("PALADIN", "Holy", 1, 3)
T.check("Holy paladin: blessings but no Kings", mark("Blessing of Kings", 1) == "x" and mark("Blessing of Might", 1) == "check"
    and mark("Blessing of Salvation", 1) == "check" and mark("Vindication", 1) == "x")
Plan:PlaceSpec("PALADIN", nil, 1, 3)
T.check("paladin without spec: no Kings", mark("Blessing of Kings", 1) == "x")
Plan:PlaceSpec("PALADIN", "Protection", 2, 1)
T.check("Protection paladin gives Kings to its team", mark("Blessing of Kings", 2) == "check" and mark("Blessing of Kings", 1) == "x")

Plan:PlaceSpec("PRIEST", "Shadow", 1, 4)
T.check("Shadow priest: Fortitude, no Divine Spirit", mark("Power Word: Fortitude", 1) == "check"
    and mark("Divine Spirit", 1) == "x" and mark("Inspiration", 1) == "x")
Plan:SetSpec(1, 4, "Discipline")
T.check("Discipline priest: Divine Spirit, Power Infusion, Inspiration", mark("Divine Spirit", 1) == "check"
    and mark("Power Infusion", 1) == "check" and mark("Inspiration", 1) == "check")

Plan:PlaceSpec("SHAMAN", "Enhancement", 1, 7)
T.check("shaman in group 2: totems for the whole team", mark("Windfury Totem", 1) == "check"
    and mark("Strength of Earth Totem", 1) == "check" and mark("Grace of Air Totem", 1) == "check"
    and mark("Windfury Totem", 2) == "x")
Plan:PlaceSpec("WARRIOR", "Fury", 1, 10)
T.check("warrior: Battle Shout for the whole team", mark("Battle Shout", 1) == "check" and mark("Sunder Armor", 1) == "check")
hover(slot_frame(1, 1))
hover(aura_row("Trueshot Aura"))
hover(aura_row("Battle Shout"))
T.check("no group buff text with buffs planned (boxes, tooltips, chat)", shown_group_buff_text() == nil,
    shown_group_buff_text())
T.check("hunter pet debuffs", mark("Dust Cloud", 1) == "check" and mark("Demoralizing Screech", 1) == "check")

page.modeTabs.buttons[2]:Click()
T.check("20-man plan is separate", Plan:Count(1) == 0 and mark("Faerie Fire", 1) == "x")
Plan:PlaceSpec("HUNTER", "Marksmanship", 1, 16)
T.check("20-man: hunter in group 4 gives Trueshot Aura to the whole team", mark("Trueshot Aura", 1) == "check"
    and blocks[1].boxes[4].buffs == nil and shown_group_buff_text() == nil)
Plan:Clear(1)
page.modeTabs.buttons[1]:Click()
T.check("10-man plan kept after switching back", db_slot(1, 2).class == "DRUID" and Plan:Count(1) == 6 and Plan:Count(2) == 3)

----------------------------------------------------------------------------------------------------
-- Invite Team
----------------------------------------------------------------------------------------------------
Plan:Clear(1)
Plan:PlaceMember("Me", "MAGE", 1, 1)
for slot, name in ipairs({ "Hunt", "Dru", "War", "Pala", "Sham", "Prie", "Rogu" }) do
    Plan:PlaceMember(name, styx.Guild:Get(name).class, 1, slot + 1)
end
Plan:PlaceSpec("WARLOCK", nil, 1, 9)
env.inGroup, env.inRaid, env.groupSize = false, false, 0
blocks[1].invite:Click()
T.check("invites the first four, skips yourself and placeholders", #invited == 4 and invited[1] == "Hunt-MyRealm"
    and invited[4] == "Pala-MyRealm" and converted == 0, table.concat(invited, ","))
env.fire("GROUP_ROSTER_UPDATE")
T.check("no raid convert before anyone joined", converted == 0 and #invited == 4)
env.inGroup, env.groupSize = true, 2
env.fire("GROUP_ROSTER_UPDATE")
T.check("converts to raid after the first join", converted == 1 and #invited == 4)
env.groupSize = 3
env.fire("GROUP_ROSTER_UPDATE")
T.check("converts only once", converted == 1 and #invited == 4)
env.inRaid, env.groupSize = true, 4
env.fire("GROUP_ROSTER_UPDATE")
T.check("invites the rest once in a raid", #invited == 7 and invited[5] == "Sham-MyRealm" and invited[7] == "Rogu-MyRealm",
    table.concat(invited, ","))
env.fire("GROUP_ROSTER_UPDATE")
T.check("queue is done", #invited == 7)

invited, converted = {}, 0
env.inGroup, env.inRaid, env.groupSize = false, false, 0
Plan:Clear(2)
Plan:PlaceMember("Lock", "WARLOCK", 2, 1)
Plan:PlaceMember("Mago", "MAGE", 2, 2)
blocks[2].invite:Click()
T.check("small team: everyone at once, no raid", #invited == 2 and converted == 0)

invited = {}
env.inGroup, env.inRaid, env.groupSize = true, true, 3
grouped.Hunt, grouped.Dru = true, true
blocks[1].invite:Click()
T.check("in a raid: all at once, skips members already grouped", #invited == 5 and converted == 0
    and invited[1] == "War-MyRealm", table.concat(invited, ","))
grouped = {}

----------------------------------------------------------------------------------------------------
-- Sort Groups
----------------------------------------------------------------------------------------------------
raid = {
    { name = "Me", group = 1 }, { name = "Rogu-MyRealm", group = 1 }, { name = "Sham", group = 1 },
    { name = "Prie", group = 1 }, { name = "Stranger", group = 1 },
    { name = "Hunt", group = 2 }, { name = "Dru", group = 2 }, { name = "War", group = 2 },
    { name = "Pala", group = 2 }, { name = "Other", group = 2 },
}
env.groupSize = #raid
local function group_of(name)
    for _, member in ipairs(raid) do if styx.ShortName(member.name) == name then return member.group end end
end
local function sorted()
    local counts = {}
    for _, member in ipairs(raid) do counts[member.group] = (counts[member.group] or 0) + 1 end
    for group, count in pairs(counts) do if count > 5 then return false, "group " .. group .. " has " .. count end end
    for slot = 1, 10 do
        local planned = db_slot(1, slot)
        if planned and planned.name and group_of(planned.name) ~= math.ceil(slot / 5) then
            return false, planned.name .. " in group " .. tostring(group_of(planned.name))
        end
    end
    return true
end
T.check("raid starts unsorted", not sorted())
InCombatLockdown = function() return true end
blocks[1].sort:Click()
T.check("no sorting in combat", #raidMoves == 0)
InCombatLockdown = function() return false end
blocks[1].sort:Click()
local ok, why = sorted()
T.check("Sort Groups puts everyone in the planned group (" .. #raidMoves .. " moves)", ok, why)
local before = #raidMoves
blocks[1].sort:Click()
T.check("sorting again moves nobody", #raidMoves == before)

----------------------------------------------------------------------------------------------------
-- Officer editing and guild sync
----------------------------------------------------------------------------------------------------
table.insert(env.roster, { name = "Boss", class = "WARRIOR", rankIndex = 0, online = false })
table.insert(env.roster, { name = "Offi", class = "PRIEST", rankIndex = 1, online = false })
env.fire("GUILD_ROSTER_UPDATE")
local function me_rank(rankIndex)
    for _, member in ipairs(env.roster) do if member.name == "Me" then member.rankIndex = rankIndex end end
end
local function doc(updated, by, team1)
    return { updated = updated, by = by, teams = { [10] = { team1 or {}, {} }, [20] = { {} } } }
end
local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

env.run(10)
outbox = {}
serverNow = serverNow + 100
Plan:PlaceSpec("MAGE", "Frost", 1, 9)
env.run(1)
Plan:SetSpec(1, 9, "Fire")
env.run(2)
T.check("officer edit: nothing sent during the debounce", #sent("raid.plan") == 0)
env.run(2)
local plans = sent("raid.plan")
T.check("officer edit: broadcast once to the guild after the debounce", #plans == 1 and plans[1].channel == "GUILD"
    and plans[1].priority == "BULK" and plans[1].payload.by == "Me" and plans[1].payload.updated == serverNow)
T.check("officer header: Updated <date> by <name>", page.description:GetText():match("^Updated %d+%-%d+%-%d+ %d+:%d+ by ") ~= nil,
    page.description:GetText())
T.check("officer sees roster panel and edit buttons", page.left:IsShown() and blocks[1].invite:IsShown()
    and blocks[1].sort:IsShown() and blocks[1].clear:IsShown())

officer = false
me_rank(4)
env.fire("GUILD_ROSTER_UPDATE")
T.check("viewer: roster panel hidden, teams take its place", not page.left:IsShown()
    and page.center._points[1][2] == page.body and page.center._points[1][1] == "TOPLEFT")
T.check("viewer: no Invite, Sort or Clear", not blocks[1].invite:IsShown() and not blocks[1].sort:IsShown()
    and not blocks[1].clear:IsShown() and not blocks[2].invite:IsShown())
press(slot_frame(1, 9))
T.check("viewer: no drag", ns.Drag.payload == nil)
release(slot_frame(1, 9))
drag(slot_frame(1, 9), slot_frame(1, 3))
right_click(slot_frame(1, 9))
local opened
styx.UI.OpenMenu = function() opened = true end
click(slot_frame(1, 9))
styx.UI.OpenMenu = openMenu
T.check("viewer: no slot or spec menu, no removal, no move", not opened and db_slot(1, 9) and db_slot(1, 9).spec == "Fire"
    and db_slot(1, 3) ~= nil)
local updatedBefore = Plan.db.plan.updated
Plan:PlaceSpec("ROGUE", nil, 1, 9)
Plan:Clear(1)
invited = {}
ns.Group:InviteTeam(1)
T.check("viewer: plan and group actions refused", db_slot(1, 9).class == "MAGE" and Plan:Count(1) > 0 and #invited == 0
    and Plan.db.plan.updated == updatedBefore)
T.check("viewer header: View only · updated <date> by <name>",
    page.description:GetText():match("^View only · updated %d+%-%d+%-%d+ %d+:%d+ by ") ~= nil, page.description:GetText())
page.modeTabs.buttons[2]:Click()
T.check("viewer can still switch the 10/20 view", styx_raidplannerDB.mode == 20 and mark("Mark of the Wild", 1) == "x")
page.modeTabs.buttons[1]:Click()

handlers["raid.plan"](doc(serverNow + 50, "Boss", { [1] = { name = "Sham", class = "SHAMAN", spec = "Restoration" } }), "Boss", "GUILD")
T.check("viewer receives and shows an officer plan", db_slot(1, 1) and db_slot(1, 1).name == "Sham"
    and db_slot(1, 9) == nil and Plan.db.plan.by == "Boss" and slot_frame(1, 1).name:GetText():match("Sham") ~= nil
    and mark("Windfury Totem", 1) == "check")
T.check("viewer header names the officer", page.description:GetText():match("by .*Boss") ~= nil, page.description:GetText())
handlers["raid.plan"](doc(serverNow + 60, "Hunt", { [1] = { name = "Hunt", class = "HUNTER" } }), "Hunt", "GUILD")
T.check("plan signed by a non-officer is rejected", db_slot(1, 1).name == "Sham" and Plan.db.plan.by == "Boss")
handlers["raid.plan"](doc(serverNow + 40, "Boss", { [1] = { name = "War", class = "WARRIOR" } }), "Rogu", "GUILD")
T.check("older plan is rejected", db_slot(1, 1).name == "Sham" and Plan.db.plan.updated == serverNow + 50)
handlers["raid.plan"](doc(serverNow + 70, "Boss", { [2] = { name = "War", class = "WARRIOR", spec = "Fury" } }), "Rogu", "GUILD")
T.check("newer officer plan is accepted, also relayed by a member", db_slot(1, 1) == nil and db_slot(1, 2).name == "War"
    and Plan.db.plan.updated == serverNow + 70)
handlers["raid.plan"](doc(serverNow + 70, "Offi", { [3] = { name = "Prie", class = "PRIEST" } }), "Offi", "GUILD")
T.check("same timestamp: larger officer name wins", db_slot(1, 3) and db_slot(1, 3).name == "Prie" and Plan.db.plan.by == "Offi")
handlers["raid.plan"](doc(serverNow + 70, "Boss", { [4] = { name = "Rogu", class = "ROGUE" } }), "Boss", "GUILD")
T.check("same timestamp: smaller name loses", db_slot(1, 4) == nil and Plan.db.plan.by == "Offi")
handlers["raid.plan"]("junk", "Boss", "GUILD")
handlers["raid.plan"]({ updated = "soon", by = "Boss" }, "Boss", "GUILD")
handlers["raid.plan"](doc(serverNow + 99999, "Boss"), "Boss", "GUILD")
handlers["raid.plan"](doc(serverNow + 75.5, "Boss"), "Boss", "GUILD")
T.check("malformed, far-future and fractional timestamps are rejected", Plan.db.plan.by == "Offi"
    and Plan.db.plan.updated == serverNow + 70)
handlers["raid.plan"]({ updated = serverNow + 80, by = "Boss", teams = {
    [10] = {
        { [1] = { name = "Lock", class = "WARLOCK", spec = "Bogus" }, [2] = { name = "Dk", class = "DEATHKNIGHT" },
          [3] = { name = string.rep("a", 60), class = "MAGE" }, [4] = { name = "Lock", class = "WARLOCK" },
          [5] = { name = "Ev|cffil", class = "MAGE" }, [6] = "junk", [7] = { class = "PRIEST", spec = "Shadow", extra = "x" },
          [11] = { name = "Mago", class = "MAGE" } },
        {},
        { [1] = { name = "Third", class = "MAGE" } },
    },
    [15] = { { [1] = { name = "Odd", class = "MAGE" } } },
} }, "Boss", "GUILD")
local cleanTeam = Plan.db.plan.teams[10][1]
T.check("received plan is sanitized", Plan.db.plan.updated == serverNow + 80 and cleanTeam[1].name == "Lock"
    and cleanTeam[1].spec == nil and cleanTeam[2] == nil and cleanTeam[3] == nil and cleanTeam[4] == nil
    and cleanTeam[5] == nil and cleanTeam[6] == nil and cleanTeam[7].spec == "Shadow" and cleanTeam[7].extra == nil
    and cleanTeam[11] == nil and Plan.db.plan.teams[10][3] == nil and Plan.db.plan.teams[15] == nil)

math.random = function(low, high) return high == 5 and 3 or random(low, high) end
outbox = {}
handlers["raid.ver"]({ updated = serverNow + 10, by = "Boss" }, "Newbie", "GUILD")
env.run(2)
T.check("viewer with a newer plan waits a random 1-5 s", #sent("raid.plan") == 0)
env.run(2)
plans = sent("raid.plan")
T.check("viewer answers a login raid.ver on GUILD", #plans == 1 and plans[1].channel == "GUILD"
    and plans[1].priority == "BULK" and plans[1].payload.updated == serverNow + 80)
outbox = {}
handlers["raid.ver"]({ updated = serverNow + 10, by = "Boss" }, "Newbie", "GUILD")
env.run(1)
handlers["raid.plan"](copy(Plan.db.plan), "Rogu", "GUILD")
env.run(6)
T.check("stays silent when someone else answers first", #sent("raid.plan") == 0)
handlers["raid.ver"]({ updated = serverNow + 80, by = "Boss" }, "Newbie", "GUILD")
env.run(6)
T.check("no answer when the asker is up to date", #sent("raid.plan") == 0)
math.random = random

handlers["raid.req"]({}, "Newbie", "WHISPER")
plans = sent("raid.plan")
T.check("raid.req gets a whisper reply", #plans == 1 and plans[1].channel == "WHISPER" and plans[1].target == "Newbie-MyRealm"
    and plans[1].priority == "BULK")
handlers["raid.req"]({}, "Newbie", "WHISPER")
T.check("replies are throttled per requester", #sent("raid.plan") == 1)
handlers["raid.ver"]({ updated = serverNow + 500, by = "Boss" }, "Rogu", "GUILD")
local requests = sent("raid.req")
T.check("newer version elsewhere: whisper raid.req to that member", #requests == 1 and requests[1].channel == "WHISPER"
    and requests[1].target == "Rogu-MyRealm")
handlers["raid.ver"]({ updated = serverNow + 500, by = "Boss" }, "Rogu", "GUILD")
handlers["raid.ver"]({ updated = serverNow + 600, by = "Hunt" }, "Hunt", "GUILD")
T.check("requests throttled per sender, none for non-officer versions", #sent("raid.req") == 1)
env.run(31)
handlers["raid.ver"]({ updated = serverNow + 500, by = "Boss" }, "Rogu", "GUILD")
T.check("request allowed again after 30 s", #sent("raid.req") == 2)

officer = true
me_rank(1)
env.fire("GUILD_ROSTER_UPDATE")
T.check("promoted again: roster panel and buttons are back", page.left:IsShown() and blocks[1].invite:IsShown()
    and page.center._points[1][2] == page.left)
officer = false
styx.callbacks:Fire("USERS_CHANGED", "Hunt")
T.check("access re-checked on USERS_CHANGED", not page.left:IsShown())
officer = true
styx.callbacks:Fire("USERS_CHANGED", "Hunt")

outbox = {}
serverNow = serverNow + 1000
Plan:PlaceSpec("MAGE", "Arcane", 1, 10)
handlers["raid.plan"](doc(serverNow + 5, "Boss", { [1] = { name = "Lock", class = "WARLOCK" } }), "Boss", "GUILD")
env.run(5)
T.check("a newer officer plan cancels my stale broadcast", #sent("raid.plan") == 0 and Plan.db.plan.by == "Boss"
    and db_slot(1, 10) == nil)

T.check("no group buff text anywhere: UI, tooltips, chat, module source",
    shown_group_buff_text() == nil and source_group_buff_text() == nil, shown_group_buff_text() or source_group_buff_text())
T.check("no Lua errors reported", #env.errors == 0, env.errors[1])

env.check_layout(T)
T.done()
