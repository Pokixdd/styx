local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

local ALCHEMY, HERBALISM, MINING, TAILORING, ENCHANTING, LOCKPICKING = 171, 182, 186, 197, 333, 633

env.now = 1700000000
env.player.class = "ROGUE"
env.roster = {
    { name = "Me", class = "ROGUE", level = 60 },
    { name = "Bob", class = "ROGUE", level = 60, zone = "Stranglethorn Vale" },
    { name = "Cid", class = "ROGUE", level = 52, online = false },
    { name = "Ann", class = "PRIEST", level = 58, online = false },
    { name = "Dee", class = "MAGE", level = 40 },
}

styx_professionsDB = {
    members = {
        Gone = { class = "WARRIOR", profs = {}, updated = 1600000000 },
        Eve = { class = "DRUID", updated = 1699990000, profs = { [ENCHANTING] = { name = "Enchanting", skill = 200, max = 225 } } },
    },
}

local spells = {
    [2330] = "Minor Healing Potion", [2332] = "Minor Rejuvenation Potion", [2335] = "Swiftness Potion",
    [2337] = "Lesser Healing Potion", [3170] = "Weak Troll's Blood Potion", [3171] = "Elixir of Wisdom",
    [7183] = "Elixir of Minor Defense",
}
C_Spell = { GetSpellInfo = function(id) if spells[id] then return { name = spells[id], iconID = 130000 + id } end end }

local professions = {
    { "Alchemy", 136240, 250, 300, 2, 0, ALCHEMY, 0 },
    { "Herbalism", 136246, 120, 150, 1, 0, HERBALISM, 0 },
}
GetProfessions = function() return 1, 2, nil, nil, nil end
GetProfessionInfo = function(index) if professions[index] then return unpack(professions[index]) end end

local ts = {
    ready = true, linked = false,
    ids = { 2330, 2332, 2335, 2337, 3170, 3171, 7183 },
    learned = { [2330] = true, [2332] = true, [2337] = true, [3170] = true, [7183] = true },
}
local displayNames = { [ALCHEMY] = "Alchemy", [HERBALISM] = "Herbalism", [TAILORING] = "Tailoring", [LOCKPICKING] = "Lockpicking" }
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionID = ALCHEMY, professionName = "Alchemy", skillLevel = 250, maxSkillLevel = 300 } end,
    GetChildProfessionInfo = function() return { professionID = 2485, professionName = "Classic Alchemy", parentProfessionID = ALCHEMY } end,
    GetAllRecipeIDs = function() return ts.ids end,
    GetRecipeInfo = function(id) return { recipeID = id, name = spells[id], learned = ts.learned[id] == true } end,
    IsTradeSkillReady = function() return ts.ready end,
    IsTradeSkillLinked = function() return ts.linked end,
    IsTradeSkillGuild = function() return false end,
    IsNPCCrafting = function() return false end,
    GetProfessionInfoBySkillLineID = function(id) return { professionID = id, professionName = "", skillLevel = 0, maxSkillLevel = 0 } end,
    GetTradeSkillDisplayName = function(id) return displayNames[id] end,
    GetTradeSkillLineForRecipe = function(id) if spells[id] then return 2485, "Classic Alchemy", ALCHEMY end end,
    GetRecipeLink = function(id) if spells[id] then return "|Henchant:" .. id .. "|h" end end,
}

local skills = {
    { name = "Class Skills", header = true },
    { name = "Subtlety", rank = 300, max = 300 },
    { name = "Secondary Skills", header = true, collapsed = true },
    { name = "Lockpicking", rank = 150, max = 300 },
}
local function visible_skills()
    local list, hidden = {}, false
    for _, skill in ipairs(skills) do
        if skill.header then
            hidden = skill.collapsed == true
            list[#list + 1] = skill
        elseif not hidden then
            list[#list + 1] = skill
        end
    end
    return list
end
GetNumSkillLines = function() return #visible_skills() end
GetSkillLineInfo = function(i)
    local skill = visible_skills()[i]
    if skill then return skill.name, skill.header == true, not skill.collapsed, skill.rank or 0, 0, 0, skill.max or 0 end
end
ExpandSkillHeader = function(index)
    env.expandedSkills = index
    for _, skill in ipairs(skills) do skill.collapsed = nil end
end

local guildSkills = {
    { TAILORING, false, 136249, "Tailoring" },
    { nil, nil, nil, nil, 0, 1, 1, "Dee", "Dee-MyRealm", "Mage", true, "Ironforge", 165, "MAGE" },
    { nil, nil, nil, nil, 0, 1, 1, "Bob", "Bob-MyRealm", "Rogue", true, "Booty Bay", 75, "ROGUE" },
}
GetNumGuildTradeSkill = function() return #guildSkills end
GetGuildTradeSkillInfo = function(i) if guildSkills[i] then return unpack(guildSkills[i], 1, 14) end end

ChatFrameUtil = { SendTell = function(name, frame) env.tell = { name = name, frame = frame } end }
IsModifiedClick = function() return env.shift == true end
HandleModifiedItemClick = function(link) env.linked = link return link ~= nil end

local function encode(kind, payload)
    local serialized = LibStub("AceSerializer-3.0"):Serialize({ k = kind, p = payload })
    local LibDeflate = LibStub("LibDeflate")
    return LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(serialized))
end

local commPrefix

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
    local out, kinds, buffers, parts = {}, {}, {}, {}
    for _, m in ipairs(env.sent) do
        local key = m.chat .. ":" .. tostring(m.target)
        parts[key] = parts[key] or {}
        table.insert(parts[key], m)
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
        if text then
            local data = decode(text)
            if data then
                out[#out + 1] = { kind = data.k, payload = data.p, chat = m.chat, target = m.target }
                for _, part in ipairs(parts[key]) do kinds[part] = data.k end
            end
            parts[key] = nil
        end
    end
    return out, kinds
end

local function find_sent(kind, chat, target)
    for _, m in ipairs((sent_messages())) do
        if m.kind == kind and (not chat or m.chat == chat) and (not target or m.target == target) then return m end
    end
end

local function count_sent(kind, chat)
    local count = 0
    for _, m in ipairs((sent_messages())) do
        if m.kind == kind and (not chat or m.chat == chat) then count = count + 1 end
    end
    return count
end

local function deliver_kind(from, kind)
    local _, kinds = sent_messages()
    env.deliver(from, function(m) return kinds[m] == kind end)
end

local function names(list)
    local out = {}
    for _, m in ipairs(list) do out[#out + 1] = m.name end
    return table.concat(out, ",")
end

local function has_prof(summary, id, skill, max, count)
    for _, p in ipairs(summary.p or {}) do
        if p.id == id then return p.s == skill and p.m == max and (count == nil or p.c == count) end
    end
    return false
end

local function step(name, fn)
    local ok, err = pcall(fn)
    if not ok then T.check(name .. " runs without errors", false, err) end
    return ok
end

env.load_toc(ADDONS, "styx")
local ns = env.load_toc(ADDONS, "styx_professions")
env.login({ "styx", "styx_professions" })
env.fire("GUILD_ROSTER_UPDATE")

T.check("saved variables ready", type(styx_professionsDB) == "table" and ns.db == styx_professionsDB)
T.check("module api exposed as styx.Professions", styx.Professions == ns)
T.check("stale cache entries pruned, recent kept", styx_professionsDB.members.Gone == nil and styx_professionsDB.members.Eve ~= nil)
local def = styx.pages.professions
T.check("page registered in the Guild section", def and def.module and def.section == "Guild" and def.order == 30 and def.icon == "hammer")

env.sent = {}
env.run(9)
local own = styx_professionsDB.members.Me
T.check("own professions scanned", own and own.profs[ALCHEMY] and own.profs[ALCHEMY].skill == 250
    and own.profs[ALCHEMY].max == 300 and own.profs[HERBALISM] and own.profs[HERBALISM].skill == 120)
T.check("lockpicking found under a collapsed skill header", own.lock == 150 and own.lockMax == 300 and env.expandedSkills == 0, own.lock)
local login = find_sent("prof.sum", "GUILD")
commPrefix = env.sent[1] and env.sent[1].prefix
T.check("summary broadcast to the guild after login", login and login.payload.lock == 150 and has_prof(login.payload, ALCHEMY, 250, 300, 0))

local alchemy = own.profs[ALCHEMY]
ts.ready = false
env.fire("TRADE_SKILL_SHOW")
env.run(1)
T.check("no recipe scan while the window is still loading", alchemy.recipes == nil)
ts.ready = true
env.fire("TRADE_SKILL_LIST_UPDATE")
env.run(1)
T.check("learned recipes scanned on TRADE_SKILL_LIST_UPDATE", alchemy.recipes and #alchemy.recipes == 5 and alchemy.rev ~= nil,
    alchemy.recipes and #alchemy.recipes)
local firstRev = alchemy.rev
ts.linked, ts.learned[3171] = true, true
env.fire("TRADE_SKILL_LIST_UPDATE")
env.run(1)
T.check("linked profession windows ignored", #alchemy.recipes == 5 and alchemy.rev == firstRev)
ts.linked = false
env.fire("TRADE_SKILL_CLOSE")
env.fire("NEW_RECIPE_LEARNED", 3171)
T.check("recipe learned with the window closed is added", #alchemy.recipes == 6 and alchemy.rev > firstRev)
local secondRev = alchemy.rev
env.fire("TRADE_SKILL_SHOW")
env.run(1)
T.check("TRADE_SKILL_SHOW rescans, same list keeps its version", #alchemy.recipes == 6 and alchemy.rev == secondRev and alchemy.scanned ~= nil)
local recipeReads, readRecipes = 0, C_TradeSkillUI.GetAllRecipeIDs
C_TradeSkillUI.GetAllRecipeIDs = function()
    recipeReads = recipeReads + 1
    return readRecipes()
end
env.fire("TRADE_SKILL_LIST_UPDATE")
env.run(1)
T.check("list updates while crafting skip the rescan", recipeReads == 0)
env.fire("NEW_RECIPE_LEARNED", 3171)
env.run(1)
T.check("recipe learned with the window open rescans", recipeReads == 1 and #alchemy.recipes == 6 and alchemy.rev == secondRev)
env.fire("TRADE_SKILL_CLOSE")

env.sent = {}
env.run(61)
local changed = find_sent("prof.sum", "GUILD")
T.check("changes re-broadcast once, throttled", changed and has_prof(changed.payload, ALCHEMY, 250, 300, 6) and count_sent("prof.sum", "GUILD") == 1)

local bob = { v = 1, rev = env.now, class = "ROGUE", lock = 210, lockMax = 300, p = {
    { id = ALCHEMY, n = "Alchemy", i = 136240, s = 200, m = 225, r = alchemy.rev, c = 6 },
    { id = MINING, n = "Mining", i = 136248, s = 150, m = 150, c = 0 },
} }
env.sent = {}
send_as("Bob", "prof.sum", bob, "GUILD")
env.run(1)
local cached = styx_professionsDB.members.Bob
T.check("summary from Bob cached with a timestamp", cached and cached.lock == 210 and cached.profs[ALCHEMY].skill == 200
    and cached.profs[MINING].skill == 150 and type(cached.updated) == "number")
local request = find_sent("prof.req", "WHISPER", "Bob")
T.check("Bob's newer recipes requested by whisper", request and #request.payload.ids == 1 and request.payload.ids[1] == ALCHEMY)
local reply = find_sent("prof.sum", "WHISPER", "Bob")
T.check("own summary whispered back to Bob", reply and reply.payload.reply == true and reply.payload.lock == 150)

deliver_kind("Bob", "prof.req")
env.run(4)
local served = find_sent("prof.recipes", "WHISPER", "Bob")
T.check("recipe list served to the requester (BULK whisper)", served and served.payload.id == ALCHEMY and #served.payload.list == 6)
deliver_kind("Bob", "prof.recipes")
env.run(1)
T.check("whisper reply round-trips into Bob's cache", cached.profs[ALCHEMY].recipes and #cached.profs[ALCHEMY].recipes == 6
    and cached.profs[ALCHEMY].recipesRev == alchemy.rev)

env.sent = {}
send_as("Bob", "prof.sum", bob, "GUILD")
env.run(1)
T.check("no request when the cached recipes are current", find_sent("prof.req") == nil)
bob.p[1].r = alchemy.rev + 100
send_as("Bob", "prof.sum", bob, "GUILD")
send_as("Bob", "prof.sum", bob, "GUILD")
env.run(1)
T.check("repeated recipe requests throttled", count_sent("prof.req") == 1, count_sent("prof.req"))

env.sent = {}
send_as("Ann", "prof.req", { ids = { ALCHEMY } }, "WHISPER")
send_as("Cid", "prof.req", { ids = { ALCHEMY } }, "WHISPER")
env.run(4)
T.check("several requests answered once on the guild channel", find_sent("prof.recipes", "GUILD") ~= nil and count_sent("prof.recipes") == 1)

local annRev = math.floor(env.now) - 5000
send_as("Ann", "prof.sum", { v = 1, rev = annRev, class = "PRIEST",
    p = { { id = ALCHEMY, n = "Alchemy", s = 180, m = 225, r = annRev, c = 2 } } }, "GUILD")
send_as("Ann", "prof.recipes", { id = ALCHEMY, r = annRev, list = { 2335, 2330, 2330, "junk" } }, "GUILD")
send_as("Cid", "prof.sum", { v = 1, rev = env.now, class = "ROGUE", lock = 120, lockMax = 300, p = {} }, "GUILD")
send_as("Zed", "prof.sum", { v = 1, rev = env.now, class = "ROGUE", lock = 300, p = {} }, "GUILD")
env.run(1)
local ann = styx_professionsDB.members.Ann
T.check("guild recipe broadcast cached and cleaned", ann and #ann.profs[ALCHEMY].recipes == 2 and ann.profs[ALCHEMY].recipesRev == annRev)
T.check("data from outside the guild ignored", styx_professionsDB.members.Zed == nil)

env.fire("GUILD_ROSTER_UPDATE")
env.run(2)
local tailors = ns.Query:ProfessionMembers(TAILORING)
T.check("Blizzard guild data adds members without styx", #tailors == 1 and tailors[1].name == "Dee" and tailors[1].blizzard
    and tailors[1].skill == 165, names(tailors))

local profs = ns.Query:Professions()
T.check("overview counts members per profession", profs[1].id == ALCHEMY and profs[1].count == 3 and profs[1].name == "Alchemy")
T.check("profession members sorted by skill", names(ns.Query:ProfessionMembers(ALCHEMY)) == "Me,Bob,Ann")
T.check("cached members outside the roster hidden", not names(ns.Query:Members()):find("Eve"))

local healing = ns.Query:Recipes({ text = "healing" })
T.check("recipe search finds both healing potions", #healing == 2 and healing[1].name == "Lesser Healing Potion"
    and healing[2].name == "Minor Healing Potion", names(healing))
T.check("search lists who knows it, online first", names(healing[2].knowers) == "Bob,Me,Ann", names(healing[2].knowers))
local swift = ns.Query:Recipes({ text = "swift" })
T.check("search finds a recipe only Ann knows", #swift == 1 and names(swift[1].knowers) == "Ann")
T.check("member filter lists all of one member's recipes", #ns.Query:Recipes({ text = "", prof = ALCHEMY, member = "Ann" }) == 2)

T.check("lockpickers sorted by skill", names(ns.Query:ProfessionMembers(LOCKPICKING)) == "Bob,Me,Cid", names(ns.Query:ProfessionMembers(LOCKPICKING)))

local page
step("professions page", function() page = styx:OpenPage("professions") end)
T.check("page opens on the overview tab", page and page:IsShown() and page.tabFrames and page.tabFrames.overview ~= nil)
local overview = page and page.tabFrames.overview
T.check("overview selects the biggest profession", overview and overview.profs.data[1].id == ALCHEMY and overview.selected == ALCHEMY
    and names(overview.members.data) == "Me,Bob,Ann")
T.check("header shows who shares", page and page.status:GetText() == "4 sharing  ·  2 online", page and page.status:GetText())
step("select another profession", function()
    overview.profs:SetHeight(400)
    overview.profs:Refresh()
    overview.profs.rows[2]:Click()
end)
T.check("profession list selects a profession", overview and overview.selected == overview.profs.data[2].id
    and #overview.members.data == overview.profs.data[2].count)
step("back to alchemy", function() overview:Select(ALCHEMY) end)

step("click a member in the overview", function()
    overview.members:SetHeight(400)
    overview.members:Refresh()
    overview.members.rows[3]:Click()
end)
local recipes = page and page.tabFrames.recipes
T.check("member click opens their recipes", recipes and recipes:IsShown() and recipes.filter.member == "Ann"
    and recipes.filter.prof == ALCHEMY and #recipes.results.data == 2)

step("recipe search box", function()
    recipes:ShowMember(nil, nil)
    recipes.search:SetText("healing")
end)
T.check("search box filters results", recipes and #recipes.results.data == 2 and recipes.current and recipes.current.name == "Lesser Healing Potion")
T.check("detail lists who knows the selected recipe", recipes and names(recipes.knowers.data) == "Bob,Me")
step("pick a profession in the dropdown", function()
    recipes.profDrop:Click()
    for _, frame in ipairs(env.frames) do
        if frame.option and frame.option.value == ALCHEMY and frame:IsShown() then
            frame:Click()
            break
        end
    end
end)
T.check("profession dropdown filters recipes", recipes and recipes.filter.prof == ALCHEMY and recipes.profDrop.text:GetText() == "Alchemy"
    and #recipes.results.data == 2)
local linkedRow
step("shift-click a recipe into chat", function()
    recipes.results:SetHeight(400)
    recipes.results:Refresh()
    linkedRow = recipes.results.rows[2]
    env.shift = true
    linkedRow:Click()
end)
T.check("shift-click puts the recipe link in chat, selection stays", linkedRow and env.linked == "|Henchant:" .. linkedRow.item.id .. "|h"
    and recipes.selected ~= linkedRow.item.id, tostring(env.linked))
step("shift-click a recipe the client has no recipe link for", function()
    local recipeLink = C_TradeSkillUI.GetRecipeLink
    C_TradeSkillUI.GetRecipeLink = function() end
    C_Spell.GetSpellLink = function(id) return "|Hspell:" .. id .. "|h" end
    linkedRow:Click()
    C_TradeSkillUI.GetRecipeLink, C_Spell.GetSpellLink, env.shift = recipeLink, nil, nil
end)
T.check("falls back to the spell link", linkedRow and env.linked == "|Hspell:" .. linkedRow.item.id .. "|h", tostring(env.linked))
step("plain click still selects", function() linkedRow:Click() end)
T.check("plain click selects the recipe", linkedRow and recipes.selected == linkedRow.item.id)
step("whisper from the recipe detail", function()
    recipes.knowers:SetHeight(200)
    recipes.knowers:Refresh()
    recipes.knowers.rows[1].whisper:Click()
end)
T.check("whisper button opens a tell", env.tell and env.tell.name == "Bob-MyRealm")
step("select a member in the recipe detail", function() recipes.knowers.rows[1]:Click() end)
T.check("selecting a member lists their recipes for that profession", recipes and recipes.filter.member == "Bob"
    and #recipes.results.data == 6 and recipes.profDrop.text:GetText() == "Alchemy")

local tabKeys = {}
for _, button in ipairs(page.tabs.buttons) do tabKeys[#tabKeys + 1] = button.key end
T.check("no Lockpicking tab anymore", table.concat(tabKeys, ",") == "overview,recipes,orders,request,mydata", table.concat(tabKeys, ","))
step("lockpicking in the overview list", function()
    page.tabs:Select("overview")
    overview:Select(LOCKPICKING)
end)
T.check("overview lists rogues by lockpicking skill", overview.selected == LOCKPICKING and names(overview.members.data) == "Bob,Me,Cid",
    names(overview.members.data))
env.tell = nil
step("click an online rogue", function()
    overview.members:Refresh()
    overview.members.rows[1]:Click()
end)
T.check("clicking an online rogue whispers them", env.tell and env.tell.name == "Bob-MyRealm")
env.tell = nil
step("click yourself and an offline rogue", function()
    overview.members.rows[2]:Click()
    overview.members.rows[3]:Click()
end)
T.check("no whisper to yourself or offline rogues", env.tell == nil)

local mine
step("my data tab", function()
    page.tabs:Select("mydata")
    mine = page.tabFrames.mydata
end)
T.check("my data lists professions with recipe counts", mine and mine.cards[1].name:GetText() == "Alchemy"
    and mine.cards[1].status:GetText():find("6 recipes", 1, true) ~= nil and mine.cards[2].name:GetText() == "Herbalism")
T.check("my data shows lockpicking", mine and mine.lockCard:IsShown() and mine.lockCard.skill:GetText() == "150 / 300")

send_as("Dee", "prof.sum", { v = 1, rev = env.now, class = "MAGE", p = {} }, "GUILD")
env.run(1)
T.check("open tab refreshes when data arrives", mine and mine.sharing.value:GetText() == "5  ·  3 online", mine and mine.sharing.value:GetText())

env.sent = {}
step("share now", function()
    env.run(11)
    mine.share:Click()
end)
T.check("share now broadcasts the summary", find_sent("prof.sum", "GUILD") ~= nil)
step("header share button right after", function() page.share:Click() end)
T.check("share spam throttled with a styx message", env.printed[#env.printed] == "|cff2f7bffstyx|r You just shared, try again in a few seconds.",
    env.printed[#env.printed])
step("reopen overview", function() page.tabs:Select("overview") end)
T.check("no errors reported", #env.errors == 0, env.errors[1])

local P = styx.Professions
local lockEntry
for _, prof in ipairs(P.Query:Professions()) do if prof.id == LOCKPICKING then lockEntry = prof end end
T.check("Lockpicking listed with the professions", lockEntry and lockEntry.count >= 2 and lockEntry.name ~= "", lockEntry and lockEntry.count)
local lockMembers = P.Query:ProfessionMembers(LOCKPICKING)
T.check("Lockpicking members sorted by skill", #lockMembers >= 2 and lockMembers[1].lockpicking
    and lockMembers[1].skill >= lockMembers[2].skill and lockMembers[1].recipes == 0, #lockMembers)

env.check_layout(T)
T.done()
