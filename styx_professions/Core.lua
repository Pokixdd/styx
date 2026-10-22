local ADDON_NAME, ns = ...
local styx = styx
local L = styx.L

styx.Professions = ns

ns.LOCKPICKING = 633
ns.UNKNOWN_ICON = QUESTION_MARK_ICON or "Interface\\Icons\\INV_Misc_QuestionMark"
ns.tabs = {}
ns.blizzard = {}

local CHANGE_DELAY = 0.2
local PRUNE_AGE    = 90 * 24 * 60 * 60

-- styx_professionsDB.members[name] (your own characters included):
-- { class, rev, updated, lock, lockMax,
--   profs = { [skillLine] = { name, icon, skill, max, rev, count, recipes = { spellID, ... }, recipesRev, scanned } } }
-- rev: data version (a timestamp). profs[id].rev: latest recipe list version the owner announced,
-- recipesRev: version of the list stored here, count: announced recipe count. updated/scanned: time().
local defaults = {
    members = {},
    lockLevel = 1,
    orders = {},
    orderPopups = true,
    orderTrack = true,
    tracked = {},
}

local professionNames, professionIcons, recipeInfo = {}, {}, {}
local changeQueued = false

local function try(ok, ...)
    if ok then return ... end
end

local function text(value)
    if type(value) == "string" and value ~= "" then return value end
end

function ns.Call(fn, ...)
    if type(fn) == "function" then return try(pcall(fn, ...)) end
end

function ns.TradeSkill(method, ...)
    return ns.Call(C_TradeSkillUI and C_TradeSkillUI[method], ...)
end

-- A recipe is foreign to a profession when the game files it under another of that member's professions
-- (e.g. a list read while the window was still switching from Engineering to First Aid).
function ns.ForeignRecipe(recipeID, profID, profs)
    local line, _, parent = ns.TradeSkill("GetTradeSkillLineForRecipe", recipeID)
    if not line then
        local info = ns.TradeSkill("GetProfessionInfoByRecipeID", recipeID)
        if type(info) == "table" then line, parent = info.professionID, info.parentProfessionID end
    end
    if line == profID or parent == profID then return false end
    return (line ~= nil and profs[line] ~= nil) or (parent ~= nil and profs[parent] ~= nil)
end

function ns.WithoutForeign(list, profID, profs)
    local kept = {}
    for _, recipeID in ipairs(list) do
        if not ns.ForeignRecipe(recipeID, profID, profs) then kept[#kept + 1] = recipeID end
    end
    return kept
end

function ns.Int(value)
    value = tonumber(value)
    if value and value == value and value >= 0 and value < 2 ^ 31 then return math.floor(value) end
end

function ns.NextRev(old)
    return math.max(time(), (old or 0) + 1)
end

function ns.MyName()
    return UnitName("player")
end

function ns.SameName(a, b)
    return type(a) == "string" and type(b) == "string" and strtrim(a):lower() == strtrim(b):lower()
end

function ns.Member(name, create)
    local record = ns.db.members[name]
    if not record and create then
        record = { profs = {} }
        ns.db.members[name] = record
    end
    return record
end

function ns.Own()
    return ns.Member(ns.MyName(), true)
end

function ns.ProfessionName(id, fallback)
    local name = professionNames[id]
    if name == nil then
        local info = ns.TradeSkill("GetProfessionInfoBySkillLineID", id)
        name = text(ns.TradeSkill("GetTradeSkillDisplayName", id)) or text(info and info.professionName) or false
        professionNames[id] = name
    end
    return name or text(fallback) or string.format(L["Profession %d"], id)
end

function ns.ProfessionIcon(id, fallback)
    local icon = professionIcons[id]
    if icon == nil then
        icon = ns.TradeSkill("GetTradeSkillTexture", id) or false
        professionIcons[id] = icon
    end
    return icon or fallback or ns.UNKNOWN_ICON
end

local PICK_LOCK_SPELL = 1804

function ns.LockpickingIcon()
    local spellIcon = C_Spell and C_Spell.GetSpellTexture and ns.Call(C_Spell.GetSpellTexture, PICK_LOCK_SPELL)
    return ns.ProfessionIcon(ns.LOCKPICKING, spellIcon)
end

function ns.LockpickingName()
    return ns.ProfessionName(ns.LOCKPICKING, L["Lockpicking"])
end

function ns.RecipeInfo(id)
    local info = recipeInfo[id]
    if info then return info end
    local spell = ns.Call(C_Spell and C_Spell.GetSpellInfo, id)
    if type(spell) == "table" and text(spell.name) then
        info = { name = spell.name, icon = spell.iconID or ns.UNKNOWN_ICON, search = spell.name:lower() }
        recipeInfo[id] = info
        return info
    end
    local name = string.format(L["Recipe %d"], id)
    return { name = name, icon = ns.UNKNOWN_ICON, search = name:lower() }
end

function ns.Ago(stamp)
    if not stamp then return L["never"] end
    local seconds = time() - stamp
    if seconds < 60 then return L["just now"] end
    local span = text(SecondsToTime and SecondsToTime(seconds, true, false, 1))
    return string.format(L["%s ago"], span or string.format(L["%d min"], math.floor(seconds / 60)))
end

function ns.Changed()
    if changeQueued then return end
    changeQueued = true
    C_Timer.After(CHANGE_DELAY, function()
        changeQueued = false
        styx.callbacks:Fire("PROFESSIONS_CHANGED")
    end)
end

local function prune(members)
    local cutoff, me = time() - PRUNE_AGE, ns.MyName()
    for name, record in pairs(members) do
        local broken = type(record) ~= "table" or type(record.profs) ~= "table"
        if broken or (name ~= me and (tonumber(record.updated) or 0) < cutoff) then members[name] = nil end
    end
end

styx:On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    ns.db = styx:InitDB("styx_professionsDB", defaults)
    prune(ns.db.members)
end)
