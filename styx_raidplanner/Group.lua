local _, ns = ...
local styx = styx
local L = styx.L

local InviteUnit = (C_PartyInfo and C_PartyInfo.InviteUnit) or InviteUnit
local ConvertToRaid = (C_PartyInfo and C_PartyInfo.ConvertToRaid) or ConvertToRaid

local PARTY_SIZE     = (MAX_PARTY_MEMBERS or 4) + 1
local INVITE_TIMEOUT = 120

local Group = { queue = {} }
ns.Group = Group

local function flag(value)
    if styx.IsSecret(value) then return false end
    return value and true or false
end

local function is_leader()
    return flag(UnitIsGroupLeader("player"))
end

local function can_invite()
    if not IsInGroup() then return true end
    return is_leader() or (IsInRaid() and flag(UnitIsGroupAssistant and UnitIsGroupAssistant("player")))
end

local function in_group(name)
    return flag(UnitInParty and UnitInParty(name)) or flag(UnitInRaid and UnitInRaid(name))
end

local function invite_names(team)
    local names = {}
    for slot = 1, ns.Plan:TeamSize() do
        local entry = ns.Plan:Get(team, slot)
        if entry and entry.name and not styx.IsSelf(entry.name) and not in_group(entry.name) then
            local member = styx.Guild:Get(entry.name)
            names[#names + 1] = member and member.full or entry.name
        end
    end
    return names
end

function Group:InviteTeam(team)
    if not ns.Plan:CanEdit() then return end
    local names = invite_names(team)
    if #names == 0 then return styx:Print(L["Nobody to invite."]) end
    if not can_invite() then return styx:Print(L["You need to be the group leader to invite."]) end
    wipe(self.queue)
    self.converted = false
    local members = math.max(GetNumGroupMembers(), 1)
    local room = (IsInRaid() or members + #names <= PARTY_SIZE) and #names or PARTY_SIZE - members
    for index, name in ipairs(names) do
        if index <= room then InviteUnit(name) else self.queue[#self.queue + 1] = name end
    end
    styx:Print(string.format(L["Inviting %d players."], #names))
    if #self.queue > 0 then
        self.started = GetTime()
        self:Continue()
    end
end

function Group:Continue()
    if #self.queue == 0 then return end
    if GetTime() - self.started > INVITE_TIMEOUT then return wipe(self.queue) end
    if IsInRaid() then
        for _, name in ipairs(self.queue) do InviteUnit(name) end
        wipe(self.queue)
    elseif not self.converted and GetNumGroupMembers() > 1 and is_leader() then
        self.converted = true
        ConvertToRaid()
    end
end

local function raid_roster()
    local roster = {}
    for index = 1, GetNumGroupMembers() do
        local name, _, subgroup = GetRaidRosterInfo(index)
        local short = styx.ShortName(name)
        if short and not styx.IsSecret(subgroup) and subgroup then
            roster[#roster + 1] = { index = index, name = short, group = subgroup }
        end
    end
    return roster
end

local function planned_groups(team)
    local planned = {}
    for slot = 1, ns.Plan:TeamSize() do
        local entry = ns.Plan:Get(team, slot)
        if entry and entry.name then planned[entry.name] = math.ceil(slot / ns.GROUP_SIZE) end
    end
    return planned
end

-- Moves needed to put every planned raid member into its planned subgroup, worked out on a copy of the
-- roster: a full target group is solved by swapping with a member who does not belong there.
local function sort_moves(roster, planned)
    local counts, moves = {}, {}
    for _, member in ipairs(roster) do counts[member.group] = (counts[member.group] or 0) + 1 end
    local moved = true
    while moved do
        moved = false
        for _, member in ipairs(roster) do
            local target = planned[member.name]
            if target and member.group ~= target then
                if (counts[target] or 0) < ns.GROUP_SIZE then
                    moves[#moves + 1] = { member.index, target }
                    counts[member.group] = counts[member.group] - 1
                    counts[target] = (counts[target] or 0) + 1
                    member.group, moved = target, true
                else
                    for _, other in ipairs(roster) do
                        if other.group == target and planned[other.name] ~= target then
                            moves[#moves + 1] = { member.index, other.index, swap = true }
                            other.group, member.group, moved = member.group, target, true
                            break
                        end
                    end
                end
            end
        end
    end
    return moves
end

function Group:SortTeam(team)
    if not ns.Plan:CanEdit() then return end
    if InCombatLockdown() then return styx:Print(L["Can't sort groups in combat."]) end
    if not IsInRaid() then return styx:Print(L["You are not in a raid."]) end
    if not (is_leader() or flag(UnitIsGroupAssistant and UnitIsGroupAssistant("player"))) then
        return styx:Print(L["You need to be raid leader or assistant to sort groups."])
    end
    local moves = sort_moves(raid_roster(), planned_groups(team))
    for _, move in ipairs(moves) do
        if move.swap then SwapRaidSubgroup(move[1], move[2]) else SetRaidSubgroup(move[1], move[2]) end
    end
    styx:Print(#moves > 0 and string.format(L["Moved %d players."], #moves) or L["Groups are already sorted."])
end

styx:On("GROUP_ROSTER_UPDATE", function() Group:Continue() end)
