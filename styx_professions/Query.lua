local _, ns = ...
local styx = styx

local Query = {}
ns.Query = Query

local function by_online_then_name(a, b)
    if a.online ~= b.online then return a.online end
    return a.name < b.name
end

local function in_roster(name)
    return next(styx.Guild.members) == nil or styx.Guild:Get(name) ~= nil
end

local function recipe_count(prof)
    return prof.recipes and #prof.recipes or 0
end

local function entry(name, record, blizzard)
    local member = styx.Guild:Get(name)
    return {
        name = name,
        class = member and member.class or record.class,
        online = name == ns.MyName() or (member and member.online) or false,
        level = member and member.level,
        zone = member and member.zone,
        record = record,
        blizzard = blizzard,
    }
end

function Query:Members()
    local list = {}
    for name, record in pairs(ns.db.members) do
        if in_roster(name) then list[#list + 1] = entry(name, record, false) end
    end
    for name, record in pairs(ns.blizzard) do
        if not ns.db.members[name] and in_roster(name) then list[#list + 1] = entry(name, record, true) end
    end
    return list
end

function Query:Sharing()
    local count, online = 0, 0
    for _, m in ipairs(self:Members()) do
        if not m.blizzard then
            count = count + 1
            if m.online then online = online + 1 end
        end
    end
    return count, online
end

function Query:Professions()
    local byID, list = {}, {}
    for _, m in ipairs(self:Members()) do
        for id, prof in pairs(m.record.profs) do
            local p = byID[id]
            if not p then
                p = { id = id, name = ns.ProfessionName(id, prof.name), icon = ns.ProfessionIcon(id, prof.icon),
                    count = 0, online = 0, withRecipes = 0 }
                byID[id] = p
                list[#list + 1] = p
            end
            p.count = p.count + 1
            if m.online then p.online = p.online + 1 end
            if recipe_count(prof) > 0 then p.withRecipes = p.withRecipes + 1 end
        end
        local lock = m.record.lock
        if lock and lock > 0 then
            local p = byID[ns.LOCKPICKING]
            if not p then
                p = { id = ns.LOCKPICKING, name = ns.LockpickingName(), icon = ns.LockpickingIcon(),
                    count = 0, online = 0, withRecipes = 0 }
                byID[ns.LOCKPICKING] = p
                list[#list + 1] = p
            end
            p.count = p.count + 1
            if m.online then p.online = p.online + 1 end
        end
    end
    table.sort(list, function(a, b)
        if a.count ~= b.count then return a.count > b.count end
        return a.name < b.name
    end)
    return list
end

function Query:ProfessionMembers(id)
    local list = {}
    for _, m in ipairs(self:Members()) do
        local prof, lock = m.record.profs[id], m.record.lock
        if id == ns.LOCKPICKING then
            if lock and lock > 0 then
                m.skill, m.max, m.lockpicking = lock, m.record.lockMax, true
                m.recipes, m.count, m.updated = 0, 0, m.record.updated
                list[#list + 1] = m
            end
        elseif prof then
            m.skill, m.max, m.lockpicking = prof.skill or 0, prof.max, false
            m.recipes, m.count, m.updated = recipe_count(prof), prof.count or 0, m.record.updated
            list[#list + 1] = m
        end
    end
    table.sort(list, function(a, b)
        if a.skill ~= b.skill then return a.skill > b.skill end
        return by_online_then_name(a, b)
    end)
    return list
end

local function new_result(recipeID, profID, prof, text)
    local info = ns.RecipeInfo(recipeID)
    if text ~= "" and not info.search:find(text, 1, true) then return false end
    return { id = recipeID, name = info.name, icon = info.icon, prof = profID,
        profName = ns.ProfessionName(profID, prof.name), knowers = {}, known = {} }
end

-- filter = { text = lowercase search, prof = skillLine or nil, member = name or nil }
function Query:Recipes(filter)
    local text, results, seen = filter.text or "", {}, {}
    for _, m in ipairs(self:Members()) do
        if not filter.member or filter.member == m.name then
            for id, prof in pairs(m.record.profs) do
                if prof.recipes and (not filter.prof or filter.prof == id) then
                    for _, recipeID in ipairs(prof.recipes) do
                        local result = seen[recipeID]
                        if result == nil then
                            result = new_result(recipeID, id, prof, text)
                            seen[recipeID] = result
                            if result then results[#results + 1] = result end
                        end
                        if result and not result.known[m.name] then
                            result.known[m.name] = true
                            result.knowers[#result.knowers + 1] = m
                        end
                    end
                end
            end
        end
    end
    for _, result in ipairs(results) do table.sort(result.knowers, by_online_then_name) end
    table.sort(results, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return results
end

function Query:RecipeMembers(profID)
    local list = {}
    for _, m in ipairs(self:Members()) do
        for id, prof in pairs(m.record.profs) do
            if recipe_count(prof) > 0 and (not profID or profID == id) then
                list[#list + 1] = m
                break
            end
        end
    end
    table.sort(list, by_online_then_name)
    return list
end
