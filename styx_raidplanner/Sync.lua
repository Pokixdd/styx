local _, ns = ...
local styx = styx

local KIND_VERSION = "raid.ver"
local KIND_REQUEST = "raid.req"
local KIND_PLAN    = "raid.plan"

local BROADCAST_DELAY  = 3
local VERSION_DELAY    = 15
local ANSWER_MIN       = 1
local ANSWER_MAX       = 5
local REQUEST_THROTTLE = 30
local REPLY_THROTTLE   = 30
local MAX_FUTURE       = 3600
local MAX_NAME         = 48

local Sync = { requested = {}, replied = {} }
ns.Sync = Sync

local function cancel(timer)
    if timer then timer:Cancel() end
end

local function newer(a, b)
    if a.updated ~= b.updated then return a.updated > b.updated end
    return (a.by or "") > (b.by or "")
end

local function signed(plan)
    return plan.updated > 0 and type(plan.by) == "string" and styx.Guild:IsOfficer(plan.by)
end

local function whisper_target(name)
    local member = styx.Guild:Get(name)
    return member and member.full or name
end

local function throttled(list, name, interval)
    local last = list[name]
    if last and GetTime() - last < interval then return true end
    list[name] = GetTime()
    return false
end

local function clean_name(value)
    if type(value) ~= "string" or value == "" or #value > MAX_NAME or value:find("[%c|]") then return nil end
    return value
end

local function clean_entry(entry, seen)
    if type(entry) ~= "table" or type(entry.class) ~= "string" or not ns.CLASS_SPECS[entry.class] then return nil end
    local name = clean_name(entry.name)
    if (entry.name ~= nil and not name) or (name and seen[name]) then return nil end
    if name then seen[name] = true end
    return { name = name, class = entry.class, spec = ns.Spec(entry.class, entry.spec) and entry.spec or nil }
end

local function clean_teams(teams)
    local clean = {}
    for _, mode in ipairs(ns.MODES) do
        local source, seen = type(teams) == "table" and teams[mode], {}
        clean[mode] = {}
        for team = 1, ns.Plan:NumTeams(mode) do
            local slots = type(source) == "table" and source[team]
            clean[mode][team] = {}
            for slot = 1, ns.Plan:TeamSize(mode) do
                clean[mode][team][slot] = type(slots) == "table" and clean_entry(slots[slot], seen) or nil
            end
        end
    end
    return clean
end

-- A received plan rebuilt from known fields only: integer timestamp not in the future, a plain name,
-- known modes, team and slot ranges, known class files and spec names, each player once per mode.
local function sanitize(payload)
    if type(payload) ~= "table" then return nil end
    local updated, by = payload.updated, clean_name(payload.by)
    if type(updated) ~= "number" or updated <= 0 or updated ~= math.floor(updated) or not by then return nil end
    if updated > GetServerTime() + MAX_FUTURE then return nil end
    return { updated = updated, by = by, teams = clean_teams(payload.teams) }
end

function Sync:SendPlan(channel, target)
    local plan = ns.Plan.db.plan
    if not signed(plan) then return false end
    return styx.Comm:Send(KIND_PLAN, plan, channel, target, "BULK")
end

function Sync:Edited()
    cancel(self.broadcast)
    self.broadcast = C_Timer.NewTimer(BROADCAST_DELAY, function()
        self.broadcast = nil
        self:SendPlan("GUILD")
    end)
end

function Sync:AnnounceVersion()
    local plan = ns.Plan.db.plan
    styx.Comm:Send(KIND_VERSION, { updated = plan.updated, by = plan.by }, "GUILD")
end

function Sync:ScheduleAnswer()
    if self.answer then return end
    self.answer = C_Timer.NewTimer(math.random(ANSWER_MIN, ANSWER_MAX), function()
        self.answer = nil
        self:SendPlan("GUILD")
    end)
end

function Sync:OnVersion(payload, sender)
    if type(payload) ~= "table" or type(payload.updated) ~= "number" or not sender then return end
    local theirs = { updated = payload.updated, by = clean_name(payload.by) }
    local mine = ns.Plan.db.plan
    if newer(mine, theirs) then
        if signed(mine) then self:ScheduleAnswer() end
    elseif newer(theirs, mine) and theirs.by and styx.Guild:IsOfficer(theirs.by) then
        if not throttled(self.requested, sender, REQUEST_THROTTLE) then
            styx.Comm:Whisper(whisper_target(sender), KIND_REQUEST, {})
        end
    end
end

function Sync:OnRequest(sender)
    if not sender or not signed(ns.Plan.db.plan) or throttled(self.replied, sender, REPLY_THROTTLE) then return end
    self:SendPlan("WHISPER", whisper_target(sender))
end

function Sync:OnPlan(payload)
    local plan = sanitize(payload)
    if not plan or not styx.Guild:IsOfficer(plan.by) then return end
    local mine = ns.Plan.db.plan
    if plan.updated >= mine.updated then
        cancel(self.answer)
        self.answer = nil
    end
    if not newer(plan, mine) then return end
    cancel(self.broadcast)
    self.broadcast = nil
    ns.Plan:Replace(plan)
end

styx.Comm:On(KIND_VERSION, function(payload, sender) Sync:OnVersion(payload, sender) end)
styx.Comm:On(KIND_REQUEST, function(_, sender) Sync:OnRequest(sender) end)
styx.Comm:On(KIND_PLAN, function(payload) Sync:OnPlan(payload) end)

styx.RegisterCallback("styx_raidplanner", "READY", function()
    C_Timer.After(VERSION_DELAY, function() Sync:AnnounceVersion() end)
end)
