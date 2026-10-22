local _, ns = ...
local styx = styx

local Scan = {}
ns.Scan = Scan

local LOCKPICKING_NAMES = { "Lockpicking", "Schlossknacken" }
local SKILL_DELAY  = 2
local RECIPE_DELAY = 0.5

local windowOpen, expandedHeaders = false, false
local scannedID
local skillTimer, recipeTimer

local function read_professions()
    if not (GetProfessions and GetProfessionInfo) then return end
    local found = {}
    for _, index in pairs({ GetProfessions() }) do
        local name, icon, skill, max, _, _, line = GetProfessionInfo(index)
        if line and name then found[line] = { name = name, icon = icon, skill = skill or 0, max = max or 0 } end
    end
    return found
end

local function add_name(names, name)
    if type(name) == "string" and name ~= "" then names[name:lower()] = true end
end

local function lockpicking_names()
    local names = {}
    add_name(names, ns.TradeSkill("GetTradeSkillDisplayName", ns.LOCKPICKING))
    local info = ns.TradeSkill("GetProfessionInfoBySkillLineID", ns.LOCKPICKING)
    add_name(names, info and info.professionName)
    for _, name in ipairs(LOCKPICKING_NAMES) do add_name(names, name) end
    return names
end

local function lockpicking_by_id()
    local info = ns.TradeSkill("GetProfessionInfoBySkillLineID", ns.LOCKPICKING)
    local rank = type(info) == "table" and ns.Int(info.skillLevel)
    if rank and rank > 0 then return rank + (ns.Int(info.skillModifier) or 0), ns.Int(info.maxSkillLevel) end
    local line = ns.Call(C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID, ns.LOCKPICKING)
    rank = type(line) == "table" and ns.Int(line.rank)
    if rank and rank > 0 then return rank, ns.Int(line.maxRank) end
end

local function skill_lines()
    local api = C_SkillInfo
    if api and api.GetNumSkillLines and api.GetSkillLineInfo then
        return ns.Call(api.GetNumSkillLines) or 0, function(i) return ns.Call(api.GetSkillLineInfo, i) end
    end
    if GetNumSkillLines and GetSkillLineInfo then return GetNumSkillLines() or 0, GetSkillLineInfo end
    return 0
end

-- Skill line getters return either the classic list (name, isHeader, isExpanded, rank, temp, modifier, max)
-- or one table (C_SkillInfo style: name, isHeader, isExpanded, rank, maxRank, skillID).
local function read_line(getter, i)
    local name, isHeader, isExpanded, rank, _, modifier, max = getter(i)
    if type(name) == "table" then
        local line = name
        return line.name, line.isHeader, line.isExpanded ~= false, ns.Int(line.rank) or 0, ns.Int(line.maxRank), line.skillID
    end
    return name, isHeader, isExpanded, (ns.Int(rank) or 0) + (ns.Int(modifier) or 0), ns.Int(max)
end

local function find_lockpicking(names)
    local count, getter = skill_lines()
    local collapsed = false
    for i = 1, count do
        local name, isHeader, isExpanded, rank, max, id = read_line(getter, i)
        if isHeader then
            collapsed = collapsed or not isExpanded
        elseif id == ns.LOCKPICKING or (type(name) == "string" and names[name:lower()]) then
            return rank, max
        end
    end
    return nil, nil, collapsed
end

local function read_lockpicking()
    local rank, max = lockpicking_by_id()
    if rank then return rank, max end
    local names = lockpicking_names()
    local collapsed
    rank, max, collapsed = find_lockpicking(names)
    if not rank and collapsed and ExpandSkillHeader and not expandedHeaders then
        expandedHeaders = true
        ExpandSkillHeader(0)
        rank, max = find_lockpicking(names)
    end
    if rank and rank > 0 then return rank, max end
end

function Scan:Touch()
    local own = ns.Own()
    own.rev = ns.NextRev(own.rev)
    own.updated = time()
    ns.Changed()
    ns.Sync:Queue()
end

function Scan:Skills()
    local found = read_professions()
    if not found then return false end
    local own, changed = ns.Own(), false
    for id, info in pairs(found) do
        local prof = own.profs[id]
        if not prof then
            prof = {}
            own.profs[id] = prof
        end
        if prof.skill ~= info.skill or prof.max ~= info.max or prof.name ~= info.name then changed = true end
        prof.name, prof.icon, prof.skill, prof.max = info.name, info.icon, info.skill, info.max
    end
    for id in pairs(own.profs) do
        if not found[id] then
            own.profs[id] = nil
            changed = true
        end
    end
    local lock, lockMax = read_lockpicking()
    if lock ~= own.lock or lockMax ~= own.lockMax then changed = true end
    own.lock, own.lockMax = lock, lockMax
    own.class = select(2, UnitClass("player"))
    own.updated = time()
    if changed or not own.rev then self:Touch() end
    return changed
end

local function own_window()
    if ns.TradeSkill("IsTradeSkillLinked") or ns.TradeSkill("IsTradeSkillGuild") or ns.TradeSkill("IsNPCCrafting") then
        return false
    end
    local ready = C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillReady
    return not ready or ns.Call(ready) ~= false
end

local function match_profession(profs, info)
    if type(info) ~= "table" then return end
    if info.professionID and profs[info.professionID] then return info.professionID end
    if info.parentProfessionID and profs[info.parentProfessionID] then return info.parentProfessionID end
    for id, prof in pairs(profs) do
        if info.professionName and prof.name == info.professionName then return id end
    end
end

local function window_profession(profs)
    return match_profession(profs, ns.TradeSkill("GetBaseProfessionInfo"))
        or match_profession(profs, ns.TradeSkill("GetChildProfessionInfo"))
end

local function learned_recipes()
    local ids = ns.TradeSkill("GetAllRecipeIDs")
    if type(ids) ~= "table" or #ids == 0 then return end
    local learned = {}
    for _, id in ipairs(ids) do
        local info = ns.TradeSkill("GetRecipeInfo", id)
        if type(info) == "table" and info.learned then learned[#learned + 1] = id end
    end
    table.sort(learned)
    return learned
end

local function same_list(a, b)
    if not a or #a ~= #b then return false end
    for i = 1, #b do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local function store_recipes(prof, list)
    prof.recipes = list
    prof.rev = ns.NextRev(prof.rev)
    prof.recipesRev, prof.count = prof.rev, #list
    Scan:Touch()
end

function Scan:Recipes()
    if not windowOpen or not own_window() then return end
    local own = ns.Own()
    local id = window_profession(own.profs)
    if not id then
        self:Skills()
        id = window_profession(own.profs)
    end
    local learned = id and learned_recipes()
    if not learned then return end
    local kept = ns.WithoutForeign(learned, id, own.profs)
    if #kept == 0 and #learned > 0 then return end
    learned = kept
    scannedID = id
    local prof = own.profs[id]
    if #learned == 0 and prof.recipes and #prof.recipes > 0 then return end
    prof.scanned = time()
    if same_list(prof.recipes, learned) then
        ns.Changed()
        return
    end
    store_recipes(prof, learned)
end

-- The profession your own crafting window shows (nil when it's closed or shows someone else's).
function Scan:OpenProfession()
    if not windowOpen or not own_window() then return nil end
    return window_profession(ns.Own().profs)
end

-- Once per session: drop recipes that belong to another profession, then share the corrected lists.
function Scan:Validate()
    if self.validated then return end
    self.validated = true
    for name, record in pairs(ns.db.members) do
        for id, prof in pairs(record.profs or {}) do
            if prof.recipes then
                local kept = ns.WithoutForeign(prof.recipes, id, record.profs)
                if #kept ~= #prof.recipes then
                    if name == ns.MyName() then
                        store_recipes(prof, kept)
                    else
                        prof.recipes, prof.count = kept, #kept
                    end
                end
            end
        end
    end
    ns.Changed()
end

function Scan:AddRecipe(recipeID)
    recipeID = ns.Int(recipeID)
    if not recipeID then return end
    local line, _, parent = ns.TradeSkill("GetTradeSkillLineForRecipe", recipeID)
    local profs = ns.Own().profs
    local prof = (line and profs[line]) or (parent and profs[parent])
    if not (prof and prof.recipes) then return end
    local list = {}
    for _, id in ipairs(prof.recipes) do
        if id == recipeID then return end
        list[#list + 1] = id
    end
    list[#list + 1] = recipeID
    table.sort(list)
    store_recipes(prof, list)
end

local function queue_skills()
    if skillTimer then return end
    skillTimer = C_Timer.NewTimer(SKILL_DELAY, function()
        skillTimer = nil
        Scan:Skills()
    end)
end

local function queue_recipes()
    if recipeTimer then return end
    recipeTimer = C_Timer.NewTimer(RECIPE_DELAY, function()
        recipeTimer = nil
        Scan:Recipes()
    end)
end

styx:On("TRADE_SKILL_SHOW", function()
    windowOpen, scannedID = true, nil
    queue_recipes()
end)
styx:On("TRADE_SKILL_LIST_UPDATE", function()
    if windowOpen and (not scannedID or window_profession(ns.Own().profs) ~= scannedID) then queue_recipes() end
end)
styx:On("TRADE_SKILL_CLOSE", function()
    windowOpen, scannedID = false, nil
end)
styx:On("NEW_RECIPE_LEARNED", function(recipeID)
    if not windowOpen then return Scan:AddRecipe(recipeID) end
    scannedID = nil
    queue_recipes()
end)
styx:On("SKILL_LINES_CHANGED", queue_skills)
styx:On("LEARNED_SPELL_IN_SKILL_LINE", queue_skills)
