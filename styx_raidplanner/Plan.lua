local ADDON_NAME, ns = ...
local styx = styx
local L = styx.L

local GROUP_SIZE = MEMBERS_PER_RAID_GROUP or 5
local TEAMS = { [10] = 2, [20] = 1 }

ns.GROUP_SIZE = GROUP_SIZE
ns.MODES = { 10, 20 }

-- plan is the guild-wide document, signed by updated (GetServerTime) and by (officer name); mode and
-- onlineOnly are local view settings. plan.teams[mode][team][slot] = { name, class, spec } (no name =
-- placeholder), slot = (group - 1) * GROUP_SIZE + position.
local defaults = {
    mode = 10,
    onlineOnly = false,
    plan = { updated = 0, teams = { [10] = { {}, {} }, [20] = { {} } } },
}

local Plan = {}
ns.Plan = Plan

local function migrate(saved)
    if type(saved) == "table" and type(saved.teams) == "table" and saved.plan == nil then
        saved.plan = { updated = 0, teams = saved.teams }
        saved.teams = nil
    end
end

function Plan:Init()
    migrate(styx_raidplannerDB)
    self.db = styx:InitDB("styx_raidplannerDB", defaults)
    if not TEAMS[self.db.mode] then self.db.mode = defaults.mode end
end

function Plan:CanEdit()
    return styx.Guild:IsSelfOfficer() and true or false
end

function Plan:Changed()
    if ns.Refresh then ns.Refresh() end
end

function Plan:Edited()
    local plan = self.db.plan
    plan.updated, plan.by = GetServerTime(), UnitName("player")
    ns.Sync:Edited()
    self:Changed()
end

function Plan:Replace(plan)
    self.db.plan = plan
    self:Changed()
end

function Plan:Mode()
    return self.db.mode
end

function Plan:SetMode(mode)
    if not TEAMS[mode] then return end
    self.db.mode = mode
    self:Changed()
end

function Plan:NumTeams(mode)
    return TEAMS[mode or self.db.mode]
end

function Plan:MaxTeams()
    local most = 0
    for _, mode in ipairs(ns.MODES) do most = math.max(most, TEAMS[mode]) end
    return most
end

function Plan:NumGroups(mode)
    return (mode or self.db.mode) / GROUP_SIZE
end

function Plan:TeamSize(mode)
    return mode or self.db.mode
end

function Plan:TeamLabel(team)
    if self:NumTeams() == 1 then return L["Team"] end
    return string.format(L["Team %d"], team)
end

function Plan:Team(team, mode)
    mode = mode or self.db.mode
    local teams = self.db.plan.teams
    teams[mode] = teams[mode] or {}
    teams[mode][team] = teams[mode][team] or {}
    return teams[mode][team]
end

function Plan:Get(team, slot)
    return self:Team(team)[slot]
end

function Plan:Count(team)
    local count = 0
    for slot = 1, self:TeamSize() do
        if self:Get(team, slot) then count = count + 1 end
    end
    return count
end

function Plan:Find(name)
    for team = 1, self:NumTeams() do
        for slot = 1, self:TeamSize() do
            local entry = self:Get(team, slot)
            if entry and entry.name == name then return team, slot end
        end
    end
end

function Plan:FirstEmpty()
    for team = 1, self:NumTeams() do
        for slot = 1, self:TeamSize() do
            if not self:Get(team, slot) then return team, slot end
        end
    end
end

function Plan:Remove(team, slot)
    if not self:CanEdit() then return end
    self:Team(team)[slot] = nil
    self:Edited()
end

function Plan:Clear(team)
    if not self:CanEdit() then return end
    wipe(self:Team(team))
    self:Edited()
end

function Plan:Move(fromTeam, fromSlot, toTeam, toSlot)
    if not self:CanEdit() or (fromTeam == toTeam and fromSlot == toSlot) then return end
    local from, to = self:Team(fromTeam), self:Team(toTeam)
    from[fromSlot], to[toSlot] = to[toSlot], from[fromSlot]
    self:Edited()
end

function Plan:PlaceMember(name, class, team, slot)
    if not self:CanEdit() then return end
    local oldTeam, oldSlot = self:Find(name)
    if oldTeam then return self:Move(oldTeam, oldSlot, team, slot) end
    local previous = self:Get(team, slot)
    local spec = ns.SpecFromUser(class, styx.Guild.users[name])
    if not spec and previous and previous.class == class then spec = previous.spec end
    self:Team(team)[slot] = { name = name, class = class, spec = spec }
    self:Edited()
end

function Plan:PlaceSpec(class, spec, team, slot)
    if not self:CanEdit() then return end
    self:Team(team)[slot] = { class = class, spec = spec }
    self:Edited()
end

function Plan:SetSpec(team, slot, spec)
    local entry = self:Get(team, slot)
    if not entry or not self:CanEdit() then return end
    entry.spec = spec
    self:Edited()
end

function Plan:AddMember(name, class)
    if not self:CanEdit() or self:Find(name) then return end
    local team, slot = self:FirstEmpty()
    if not team then return styx:Print(L["All slots are full."]) end
    self:PlaceMember(name, class, team, slot)
end

function Plan:AddSpec(class, spec)
    if not self:CanEdit() then return end
    local team, slot = self:FirstEmpty()
    if not team then return styx:Print(L["All slots are full."]) end
    self:PlaceSpec(class, spec, team, slot)
end

function Plan:Drop(payload, team, slot)
    if payload.kind == "member" then
        self:PlaceMember(payload.name, payload.class, team, slot)
    elseif payload.kind == "spec" then
        self:PlaceSpec(payload.class, payload.spec, team, slot)
    elseif payload.kind == "slot" then
        self:Move(payload.team, payload.index, team, slot)
    end
end

function Plan:ApplyUserSpec(name)
    local info = styx.Guild.users[name]
    if not info or not self:CanEdit() then return end
    local changed = false
    for _, mode in ipairs(ns.MODES) do
        for team = 1, self:NumTeams(mode) do
            for _, entry in pairs(self:Team(team, mode)) do
                if entry.name == name and not entry.spec then
                    entry.spec = ns.SpecFromUser(entry.class, info)
                    changed = changed or entry.spec ~= nil
                end
            end
        end
    end
    if changed then self:Edited() end
end

function ns.Provides(entry, aura)
    local rule = entry and aura.by[entry.class]
    if rule == true then return true end
    if type(rule) == "table" and entry.spec then
        for _, spec in ipairs(rule) do
            if spec == entry.spec then return true end
        end
    end
    return false
end

function Plan:Providers(aura, team)
    local list = {}
    for slot = 1, self:TeamSize() do
        local entry = self:Get(team, slot)
        if ns.Provides(entry, aura) then list[#list + 1] = entry end
    end
    return list
end

function Plan:Covers(aura, team)
    return #self:Providers(aura, team) > 0
end

styx:On("ADDON_LOADED", function(name)
    if name == ADDON_NAME then Plan:Init() end
end)
