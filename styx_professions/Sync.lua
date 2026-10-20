local _, ns = ...
local styx = styx

local Sync = {}
ns.Sync = Sync

local PROTOCOL     = 1
local LOGIN_DELAY  = 8
local SUMMARY_GAP  = 60
local MANUAL_GAP   = 10
local REPLY_GAP    = 30
local REQUEST_GAP  = 120
local SERVE_WINDOW = 2
local SERVE_GAP    = 30
local GUILD_FANOUT = 2
local MAX_RECIPES  = 3000

-- prof.sum      GUILD at login and after changes (WHISPER with reply = true as an answer to a GUILD one):
--               { v, rev, class, lock, lockMax, reply, p = { { id, n, i, s, m, r, c }, ... } }
--               id skill line, n/i name/icon fallback, s/m skill/max, r recipe list version, c recipe count
-- prof.req      WHISPER: { ids = { skillLine, ... } } asks for the full recipe lists
-- prof.recipes  WHISPER, or GUILD when several members asked at once, BULK: { id, r, list = { spellID, ... } }
local lastSent, queueTimer, serveTimer = 0, nil, nil
local replied, requested, served, serveQueue = {}, {}, {}, {}

local function from_guild(sender)
    return next(styx.Guild.members) == nil or styx.Guild:Get(sender) ~= nil
end

local function recent(times, key, gap)
    return times[key] ~= nil and GetTime() - times[key] < gap
end

function Sync:Summary()
    local own = ns.Own()
    if not own.rev then ns.Scan:Skills() end
    local list = {}
    for id, prof in pairs(own.profs) do
        list[#list + 1] = {
            id = id, n = prof.name, i = prof.icon, s = prof.skill, m = prof.max,
            r = prof.rev, c = prof.recipes and #prof.recipes or 0,
        }
    end
    return { v = PROTOCOL, rev = own.rev, class = own.class, lock = own.lock, lockMax = own.lockMax, p = list }
end

function Sync:Broadcast()
    if queueTimer then
        queueTimer:Cancel()
        queueTimer = nil
    end
    lastSent = GetTime()
    if styx.Comm:Send("prof.sum", self:Summary(), "GUILD") then
        ns.lastShared = time()
        ns.Changed()
    end
end

function Sync:Queue()
    if queueTimer then return end
    queueTimer = C_Timer.NewTimer(math.max(1, lastSent + SUMMARY_GAP - GetTime()), function()
        queueTimer = nil
        Sync:Broadcast()
    end)
end

function Sync:ShareNow()
    if GetTime() - lastSent < MANUAL_GAP then return false end
    ns.Scan:Skills()
    self:Broadcast()
    return true
end

function Sync:Reply(sender)
    if recent(replied, sender, REPLY_GAP) then return end
    replied[sender] = GetTime()
    local summary = self:Summary()
    summary.reply = true
    styx.Comm:Whisper(sender, "prof.sum", summary)
end

function Sync:Request(sender, ids)
    local list = {}
    for _, id in ipairs(ids) do
        local key = sender .. ":" .. id
        if not recent(requested, key, REQUEST_GAP) then
            requested[key] = GetTime()
            list[#list + 1] = id
        end
    end
    if #list > 0 then styx.Comm:Whisper(sender, "prof.req", { ids = list }) end
end

function Sync:Serve()
    local profs, now = ns.Own().profs, GetTime()
    for id, names in pairs(serveQueue) do
        local prof = profs[id]
        if prof and prof.recipes then
            local payload, count = { id = id, r = prof.rev, list = prof.recipes }, 0
            for name in pairs(names) do
                served[name .. ":" .. id] = now
                count = count + 1
            end
            if count >= GUILD_FANOUT then
                styx.Comm:Send("prof.recipes", payload, "GUILD", nil, "BULK")
            else
                for name in pairs(names) do styx.Comm:Whisper(name, "prof.recipes", payload, "BULK") end
            end
        end
    end
    wipe(serveQueue)
end

local function read_profession(prof, entry)
    prof.name = type(entry.n) == "string" and entry.n or prof.name
    prof.icon = (type(entry.i) == "number" or type(entry.i) == "string") and entry.i or prof.icon
    prof.skill, prof.max = ns.Int(entry.s) or 0, ns.Int(entry.m) or 0
    prof.rev, prof.count = ns.Int(entry.r), ns.Int(entry.c) or 0
    if prof.count == 0 then
        prof.recipes, prof.recipesRev = nil, prof.rev
        return false
    end
    return prof.recipesRev ~= prof.rev
end

local function on_summary(payload, sender, channel)
    if type(payload) ~= "table" or type(payload.p) ~= "table" or not from_guild(sender) then return end
    local record = ns.Member(sender, true)
    record.class = type(payload.class) == "string" and payload.class or record.class
    record.rev, record.updated = ns.Int(payload.rev), time()
    record.lock, record.lockMax = ns.Int(payload.lock), ns.Int(payload.lockMax)
    local seen, wanted = {}, {}
    for _, entry in ipairs(payload.p) do
        local id = type(entry) == "table" and ns.Int(entry.id)
        if id then
            seen[id] = true
            record.profs[id] = record.profs[id] or {}
            if read_profession(record.profs[id], entry) then wanted[#wanted + 1] = id end
        end
    end
    for id in pairs(record.profs) do
        if not seen[id] then record.profs[id] = nil end
    end
    Sync:Request(sender, wanted)
    if channel == "GUILD" and not payload.reply then Sync:Reply(sender) end
    ns.Changed()
end

local function on_request(payload, sender)
    if type(payload) ~= "table" or type(payload.ids) ~= "table" or not from_guild(sender) then return end
    local profs = ns.Own().profs
    for _, id in ipairs(payload.ids) do
        id = ns.Int(id)
        local prof = id and profs[id]
        if prof and prof.recipes and not recent(served, sender .. ":" .. id, SERVE_GAP) then
            serveQueue[id] = serveQueue[id] or {}
            serveQueue[id][sender] = true
        end
    end
    if next(serveQueue) and not serveTimer then
        serveTimer = C_Timer.NewTimer(SERVE_WINDOW, function()
            serveTimer = nil
            Sync:Serve()
        end)
    end
end

local function clean_list(list)
    local out, seen = {}, {}
    for i, value in ipairs(list) do
        if i > MAX_RECIPES then break end
        value = ns.Int(value)
        if value and not seen[value] then
            seen[value] = true
            out[#out + 1] = value
        end
    end
    table.sort(out)
    return out
end

local function on_recipes(payload, sender)
    local id = type(payload) == "table" and ns.Int(payload.id)
    if not id or type(payload.list) ~= "table" or not from_guild(sender) then return end
    local record = ns.Member(sender, true)
    local prof = record.profs[id]
    if not prof then
        if record.rev then return end
        prof = {}
        record.profs[id] = prof
    end
    prof.recipes = ns.WithoutForeign(clean_list(payload.list), id, record.profs)
    prof.recipesRev = ns.Int(payload.r)
    if prof.recipesRev and (not prof.rev or prof.recipesRev > prof.rev) then prof.rev = prof.recipesRev end
    prof.count, prof.scanned = #prof.recipes, time()
    record.updated = record.updated or time()
    requested[sender .. ":" .. id] = nil
    ns.Changed()
end

styx.Comm:On("prof.sum", on_summary)
styx.Comm:On("prof.req", on_request)
styx.Comm:On("prof.recipes", on_recipes)

styx.RegisterCallback("styx_professions.sync", "READY", function()
    C_Timer.After(LOGIN_DELAY, function()
        ns.Scan:Skills()
        ns.Scan:Validate()
        Sync:Broadcast()
    end)
end)
