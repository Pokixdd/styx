local _, ns = ...
local styx = styx

local Blizzard = {}
ns.Blizzard = Blizzard

local READ_DELAY = 1
local readTimer

local function plain(value)
    if not styx.IsSecret(value) then return value end
end

-- Members without styx, from the Blizzard guild profession list (skill levels only, never saved):
-- ns.blizzard[name] = { class, profs = { [skillLine] = { name, icon, skill } } }
function Blizzard:Read()
    if not (GetNumGuildTradeSkill and GetGuildTradeSkillInfo) then return end
    local data, header = {}, nil
    for i = 1, ns.Call(GetNumGuildTradeSkill) or 0 do
        local skillID, _, icon, headerName, _, _, _, playerName, fullName, _, _, _, skill, class = GetGuildTradeSkillInfo(i)
        local id = ns.Int(plain(skillID))
        if headerName then
            header = id and { id = id, name = plain(headerName), icon = plain(icon) }
        elseif header then
            local name = styx.ShortName(fullName or playerName)
            if name then
                local record = data[name] or { class = plain(class), profs = {} }
                record.profs[header.id] = { name = header.name, icon = header.icon, skill = ns.Int(plain(skill)) or 0 }
                data[name] = record
            end
        end
    end
    local changed = next(data) ~= nil or next(ns.blizzard) ~= nil
    ns.blizzard = data
    if changed then ns.Changed() end
end

function Blizzard:Refresh()
    if readTimer then return end
    readTimer = C_Timer.NewTimer(READ_DELAY, function()
        readTimer = nil
        Blizzard:Read()
    end)
end

styx.RegisterCallback("styx_professions.blizzard", "GUILD_ROSTER", function() Blizzard:Refresh() end)

if C_EventUtils and C_EventUtils.IsEventValid and C_EventUtils.IsEventValid("GUILD_TRADESKILL_UPDATE") then
    styx:On("GUILD_TRADESKILL_UPDATE", function() Blizzard:Refresh() end)
end
