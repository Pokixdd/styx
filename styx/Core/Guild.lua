local styx = styx

local Guild = { members = {}, users = {} }
styx.Guild = Guild

local ROSTER_INTERVAL = 60
local HELLO_DELAY     = 5
local HELLO_THROTTLE  = 10

function Guild:Refresh()
    wipe(self.members)
    if not IsInGuild() then return end
    for i = 1, GetNumGuildMembers() do
        local full, rank, rankIndex, level, _, zone, note, _, online, _, class = GetGuildRosterInfo(i)
        local name = styx.ShortName(full)
        if name then
            self.members[name] = {
                name = name, full = full, class = class, level = level, online = online,
                rank = rank, rankIndex = rankIndex, zone = zone, note = note,
            }
        end
    end
    self:LearnRanks()
    styx.callbacks:Fire("GUILD_ROSTER")
end

function Guild:IsSelfOfficer()
    return (IsGuildLeader and IsGuildLeader()) or (IsGuildOfficer and IsGuildOfficer())
        or (CanEditOfficerNote and CanEditOfficerNote()) or false
end

-- Officer ranks are learned from styx users' own reports (rank taken from the roster) and saved,
-- so data signed by officers who are offline can still be checked.
function Guild:LearnRanks()
    local ranks = styx.db.officerRanks
    local me = self.members[UnitName("player")]
    if me then ranks[me.rankIndex] = self:IsSelfOfficer() and true or false end
    for name, info in pairs(self.users) do
        local member = self.members[name]
        if member and info.officer ~= nil then ranks[member.rankIndex] = info.officer and true or false end
    end
end

function Guild:IsOfficer(name)
    if styx.IsSelf(name) then return self:IsSelfOfficer() and true or false end
    local member = self.members[name]
    if not member then return false end
    return member.rankIndex == 0 or styx.db.officerRanks[member.rankIndex] == true
end

function Guild:Get(name)
    return self.members[name]
end

-- Sorted member list: online first, then by name. filter(member) may drop entries.
function Guild:List(filter)
    local list = {}
    for _, member in pairs(self.members) do
        if not filter or filter(member) then list[#list + 1] = member end
    end
    table.sort(list, function(a, b)
        if a.online ~= b.online then return a.online end
        return a.name < b.name
    end)
    return list
end

function Guild:Request()
    if IsInGuild() then C_GuildInfo.GuildRoster() end
end

function Guild:MyInfo()
    local _, class = UnitClass("player")
    local info = { v = styx.version, class = class, level = UnitLevel("player"), modules = {},
        officer = self:IsSelfOfficer() and true or false }
    local specIndex = GetSpecialization and GetSpecialization()
    if specIndex then
        info.spec, info.specName = GetSpecializationInfo(specIndex)
    end
    for key, page in pairs(styx.pages) do
        if page.module then info.modules[#info.modules + 1] = key end
    end
    return info
end

local lastHello = 0
function Guild:SayHello()
    if GetTime() - lastHello < HELLO_THROTTLE then return end
    lastHello = GetTime()
    styx.Comm:Send("hello", self:MyInfo(), "GUILD")
end

styx.Comm:On("hello", function(info, sender, channel)
    if type(info) ~= "table" then return end
    info.seen = time()
    Guild.users[sender] = info
    Guild:LearnRanks()
    styx.callbacks:Fire("USERS_CHANGED", sender)
    if channel == "GUILD" and not info.reply then
        local mine = Guild:MyInfo()
        mine.reply = true
        styx.Comm:Whisper(sender, "hello", mine)
    end
end)

styx:On("GUILD_ROSTER_UPDATE", function() Guild:Refresh() end)
styx:On("PLAYER_GUILD_UPDATE", function() Guild:Request() end)
styx:On("PLAYER_SPECIALIZATION_CHANGED", function(unit) if unit == "player" then Guild:SayHello() end end)
styx:On("PLAYER_LEVEL_UP", function() C_Timer.After(1, function() Guild:SayHello() end) end)

styx.RegisterCallback("styx.Guild", "READY", function()
    Guild:Request()
    C_Timer.After(HELLO_DELAY, function() Guild:SayHello() end)
    C_Timer.NewTicker(ROSTER_INTERVAL, function() Guild:Request() end)
end)
