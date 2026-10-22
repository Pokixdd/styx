local ADDON_NAME = ...
local styx = styx
local L = styx.L

local REPLY_TIMEOUT      = 5
local ANSWER_COOLDOWN    = 2
local READ_RETRIES       = 3
local READ_RETRY_DELAY   = 0.5
local INSPECT_DISTANCE   = 1
local MAX_LINK_LENGTH    = 512
local MAX_TEXT_LENGTH    = 64
local MAX_NAME_LENGTH    = 48
local SHARE_MIN          = 0.5
local SHARE_MAX          = 2
local EMPTY_SLOT_TEXTURE = "Interface\\PaperDoll\\UI-Backpack-EmptySlot"

local FAIL_TIMEOUT        = L["no reply — they may be offline or not using styx"]
local FAIL_INSPECT        = L["no inspect data — they may be out of range"]
local FAIL_RANGE          = L["not in inspect range and not using styx"]
local FAIL_OFFLINE        = L["offline"]
local FAIL_OFFLINE_CACHED = L["offline — showing the last gear seen"]

-- Character-sheet slots: GetInventorySlotInfo name, INVSLOT_ constant if that fails, column, cosmetic (no item level).
local LAYOUT = {
    { "HeadSlot", "INVSLOT_HEAD", "left" },
    { "NeckSlot", "INVSLOT_NECK", "left" },
    { "ShoulderSlot", "INVSLOT_SHOULDER", "left" },
    { "BackSlot", "INVSLOT_BACK", "left" },
    { "ChestSlot", "INVSLOT_CHEST", "left" },
    { "ShirtSlot", "INVSLOT_BODY", "left", true },
    { "TabardSlot", "INVSLOT_TABARD", "left", true },
    { "WristSlot", "INVSLOT_WRIST", "left" },
    { "HandsSlot", "INVSLOT_HAND", "right" },
    { "WaistSlot", "INVSLOT_WAIST", "right" },
    { "LegsSlot", "INVSLOT_LEGS", "right" },
    { "FeetSlot", "INVSLOT_FEET", "right" },
    { "Finger0Slot", "INVSLOT_FINGER1", "right" },
    { "Finger1Slot", "INVSLOT_FINGER2", "right" },
    { "Trinket0Slot", "INVSLOT_TRINKET1", "right" },
    { "Trinket1Slot", "INVSLOT_TRINKET2", "right" },
    { "MainHandSlot", "INVSLOT_MAINHAND", "bottom" },
    { "SecondaryHandSlot", "INVSLOT_OFFHAND", "bottom" },
    { "RangedSlot", "INVSLOT_RANGED", "bottom" },
}

-- inspect.request payload: {}
-- inspect.reply payload: { items = { [invSlot] = itemLink }, ilvl, level, class, className, race, raceFile, sex,
--     spec, specName, rank, time = GetServerTime() when the gear was read }
-- inspect.ask (GUILD) payload: { name, time = the asker's copy or 0 }: members with a newer copy of that gear answer
-- inspect.share (GUILD) payload: { name, data = an inspect.reply payload }: the first answer silences the others
local FIELDS = {
    ilvl = "number", level = "number", sex = "number", spec = "number", time = "number",
    class = "string", className = "string", race = "string", raceFile = "string", specName = "string", rank = "string",
}

local FIXED_UNITS = { "target", "focus", "mouseover" }

local Inspect = { slots = {}, pending = {}, failed = {}, db = { cache = {}, window = {} } }
styx.Inspect = Inspect

local server_time = GetServerTime or time
local query
local answered, shares = {}, {}

----------------------------------------------------------------------------------------------------
-- Slots
----------------------------------------------------------------------------------------------------
local function slot_texture(id, texture)
    if texture then return texture end
    local info = C_PaperDollInfo and C_PaperDollInfo.GetInventorySlotInfoForInvSlot
    if info then
        local ok, _, fallback = pcall(info, id)
        if ok and fallback then return fallback end
    end
    return EMPTY_SLOT_TEXTURE
end

local function resolve_slot(key, constant, column, cosmetic)
    local ok, id, texture = pcall(GetInventorySlotInfo, key)
    if not ok then id, texture = nil, nil end
    id = id or _G[constant]
    if not id then return nil end
    local upper = key:upper()
    return {
        key = key, id = id, column = column, cosmetic = cosmetic,
        texture = slot_texture(id, texture),
        label = _G[upper .. "_UNIQUE"] or _G[upper] or key,
    }
end

for _, entry in ipairs(LAYOUT) do
    local slot = resolve_slot(unpack(entry))
    if slot then Inspect.slots[#Inspect.slots + 1] = slot end
end

----------------------------------------------------------------------------------------------------
-- Units
----------------------------------------------------------------------------------------------------
local function readable(value)
    if value == nil or styx.IsSecret(value) then return nil end
    return value
end

local function positive(value)
    value = readable(value)
    if type(value) == "number" and value > 0 then return value end
end

function Inspect.UnitShortName(unit)
    if not readable(UnitExists(unit)) or not readable(UnitIsPlayer(unit)) then return nil end
    local name, realm = UnitName(unit)
    name, realm = readable(name), readable(realm)
    if not name or name == "" then return nil end
    if realm and realm ~= "" then name = name .. "-" .. realm end
    return styx.ShortName(name)
end

function Inspect:FindUnit(name)
    if styx.IsSelf(name) then return "player" end
    for _, unit in ipairs(FIXED_UNITS) do
        if self.UnitShortName(unit) == name then return unit end
    end
    local prefix = IsInRaid() and "raid" or "party"
    for i = 1, GetNumGroupMembers() do
        if self.UnitShortName(prefix .. i) == name then return prefix .. i end
    end
end

local function can_inspect(unit)
    if not (CanInspect and readable(CanInspect(unit))) then return false end
    if CheckInteractDistance and not InCombatLockdown() then
        local near = CheckInteractDistance(unit, INSPECT_DISTANCE)
        if not styx.IsSecret(near) and not near then return false end
    end
    return true
end

local function user_inspecting()
    if InspectFrame and InspectFrame:IsShown() then return true end
    return PlayerSpellsFrame and PlayerSpellsFrame.IsInspecting and PlayerSpellsFrame:IsInspecting() or false
end

----------------------------------------------------------------------------------------------------
-- Reading gear
----------------------------------------------------------------------------------------------------
local function read_identity(unit)
    local className, class = UnitClass(unit)
    local race, raceFile = UnitRace(unit)
    local data = {
        level = positive(UnitLevel(unit)),
        class = readable(class),
        className = readable(className),
        race = readable(race),
        raceFile = readable(raceFile),
        sex = readable(UnitSex(unit)),
        time = server_time(),
    }
    if GetGuildInfo then
        local _, rank = GetGuildInfo(unit)
        data.rank = readable(rank)
    end
    return data
end

local function read_items(unit)
    local items, missing = {}, false
    for _, slot in ipairs(Inspect.slots) do
        local link = readable(GetInventoryItemLink(unit, slot.id))
        if link then
            items[slot.id] = link
        elseif GetInventoryItemID and readable(GetInventoryItemID(unit, slot.id)) then
            missing = true
        end
    end
    return items, missing
end

local function read_unit(unit)
    local data = read_identity(unit)
    local items, missing = read_items(unit)
    data.items = items
    local inspectLevel = C_PaperDollInfo and C_PaperDollInfo.GetInspectItemLevel
    data.ilvl = inspectLevel and positive(inspectLevel(unit))
    local spec = GetInspectSpecialization and positive(GetInspectSpecialization(unit))
    if spec and GetSpecializationInfoByID then
        local _, specName = GetSpecializationInfoByID(spec, data.sex)
        data.spec, data.specName = spec, readable(specName)
    end
    return data, missing
end

function Inspect:Collect()
    local data = read_identity("player")
    data.items = read_items("player")
    local average, equipped = GetAverageItemLevel()
    data.ilvl = positive(equipped) or positive(average)
    local specIndex = GetSpecialization and GetSpecialization()
    if specIndex then
        local spec, specName = GetSpecializationInfo(specIndex)
        data.spec, data.specName = readable(spec), readable(specName)
    end
    return data
end

local function valid_field(value, kind)
    if type(value) ~= kind then return false end
    if kind == "number" then return value == value and math.abs(value) < math.huge end
    return #value <= MAX_TEXT_LENGTH
end

local function sanitize(payload)
    if type(payload) ~= "table" or type(payload.items) ~= "table" then return nil end
    local data = { items = {} }
    for field, kind in pairs(FIELDS) do
        if valid_field(payload[field], kind) then data[field] = payload[field] end
    end
    for _, slot in ipairs(Inspect.slots) do
        local link = payload.items[slot.id]
        if type(link) == "string" and #link <= MAX_LINK_LENGTH and link:find("|Hitem:%d") then
            data.items[slot.id] = link
        end
    end
    data.time = math.max(0, math.min(data.time or server_time(), server_time()))
    return data
end

local function clean_name(value)
    if type(value) ~= "string" or value == "" or #value > MAX_NAME_LENGTH or value:find("[%c|]") then return nil end
    return value
end

----------------------------------------------------------------------------------------------------
-- Results
----------------------------------------------------------------------------------------------------
local function changed(name)
    styx.callbacks:Fire("INSPECT_UPDATED", name)
end

local function finish(name)
    local pending = Inspect.pending[name]
    if pending then pending.timer:Cancel() end
    Inspect.pending[name] = nil
end

local function start(name, how, onTimeout)
    Inspect.failed[name] = nil
    Inspect.pending[name] = { route = how, timer = C_Timer.NewTimer(REPLY_TIMEOUT, onTimeout) }
    changed(name)
end

function Inspect:Get(name)
    return self.db.cache[name]
end

function Inspect:State(name)
    local pending = self.pending[name]
    if pending then return "pending", pending.route end
    if self.failed[name] then return "failed", self.failed[name] end
end

function Inspect:Store(name, data)
    finish(name)
    self.failed[name] = nil
    self.db.cache[name] = data
    changed(name)
end

function Inspect:Fail(name, message)
    finish(name)
    self.failed[name] = message
    changed(name)
end

----------------------------------------------------------------------------------------------------
-- Requests
----------------------------------------------------------------------------------------------------
local function has_module(info)
    if type(info.modules) ~= "table" then return true end
    for _, key in ipairs(info.modules) do
        if key == "inspect" then return true end
    end
    return false
end

local function route(name, unit)
    local member, user = styx.Guild:Get(name), styx.Guild.users[name]
    if member and not member.online then
        return nil, Inspect:Get(name) and FAIL_OFFLINE_CACHED or FAIL_OFFLINE
    end
    if user and has_module(user) then return "styx" end
    if unit and can_inspect(unit) then return "unit" end
    if member and not user then return "styx" end
    return nil, FAIL_RANGE
end

local function end_query()
    query = nil
    if ClearInspectPlayer and not user_inspecting() then ClearInspectPlayer() end
end

local function read_query(current)
    if query ~= current then return end
    if readable(UnitGUID(current.unit)) ~= current.guid then
        end_query()
        Inspect:AskGuild(current.name, FAIL_INSPECT)
        return
    end
    local data, missing = read_unit(current.unit)
    if missing and current.tries < READ_RETRIES then
        current.tries = current.tries + 1
        C_Timer.After(READ_RETRY_DELAY, function() read_query(current) end)
        return
    end
    end_query()
    Inspect:Store(current.name, data)
end

function Inspect:Ask(name)
    start(name, "styx", function() Inspect:AskGuild(name, FAIL_TIMEOUT) end)
    styx.Comm:Whisper(name, "inspect.request", {})
end

-- No fresh gear from the player themselves: guild members holding a newer copy share it.
function Inspect:AskGuild(name, reason)
    local cached = self:Get(name)
    start(name, "guild", function() Inspect:Fail(name, reason) end)
    if not styx.Comm:Send("inspect.ask", { name = name, time = cached and cached.time or 0 }, "GUILD") then
        self:Fail(name, reason)
    end
end

function Inspect:InspectUnit(name, unit)
    local guid = readable(UnitGUID(unit))
    if not guid then
        self:AskGuild(name, FAIL_RANGE)
        return
    end
    local current = { name = name, unit = unit, guid = guid, tries = 0 }
    query = current
    start(name, "unit", function()
        if query == current then end_query() end
        Inspect:AskGuild(name, FAIL_INSPECT)
    end)
    NotifyInspect(unit)
end

function Inspect:Request(name, unit)
    if not name or self.pending[name] then return end
    if styx.IsSelf(name) then
        self:Store(name, self:Collect())
        return
    end
    unit = unit or self:FindUnit(name)
    local how, reason = route(name, unit)
    if how == "styx" then
        self:Ask(name)
    elseif how == "unit" then
        self:InspectUnit(name, unit)
    else
        self:AskGuild(name, reason)
    end
end

----------------------------------------------------------------------------------------------------
-- Formatting
----------------------------------------------------------------------------------------------------
function Inspect.FormatLevel(value)
    if type(value) ~= "number" then return nil end
    return (string.format("%.1f", value):gsub("%.0$", ""))
end

function Inspect.FormatStamp(stamp)
    if type(stamp) ~= "number" then return nil end
    local today = date("%Y-%m-%d", stamp) == date("%Y-%m-%d", server_time())
    return string.format(L["as of %s"], date(today and "%H:%M" or "%d %b %H:%M", stamp))
end

----------------------------------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------------------------------
styx.Comm:On("inspect.request", function(_, sender)
    if not sender then return end
    local now = GetTime()
    if answered[sender] and now - answered[sender] < ANSWER_COOLDOWN then return end
    answered[sender] = now
    styx.Comm:Whisper(sender, "inspect.reply", Inspect:Collect())
end)

styx.Comm:On("inspect.reply", function(payload, sender)
    local data = sender and sanitize(payload)
    if data then Inspect:Store(sender, data) end
end)

styx.Comm:On("inspect.ask", function(payload, sender)
    local name = type(payload) == "table" and clean_name(payload.name)
    if not (name and sender) or not valid_field(payload.time, "number") or shares[name] then return end
    local data = styx.IsSelf(name) and Inspect:Collect() or Inspect:Get(name)
    if not (data and valid_field(data.time, "number") and data.time > payload.time) then return end
    local delay = SHARE_MIN + math.random() * (SHARE_MAX - SHARE_MIN)
    shares[name] = { time = data.time, timer = C_Timer.NewTimer(delay, function()
        shares[name] = nil
        styx.Comm:Send("inspect.share", { name = name, data = data }, "GUILD", nil, "BULK")
    end) }
end)

styx.Comm:On("inspect.share", function(payload)
    local name = type(payload) == "table" and clean_name(payload.name)
    local shared = name and type(payload.data) == "table" and valid_field(payload.data.time, "number") and payload.data
    local data = shared and sanitize(shared)
    if not data then return end
    local share = shares[name]
    if share and share.time <= data.time then
        share.timer:Cancel()
        shares[name] = nil
    end
    local cached = Inspect:Get(name)
    if styx.IsSelf(name) or (cached and valid_field(cached.time, "number") and cached.time >= data.time) then return end
    Inspect:Store(name, data)
end)

styx:On("INSPECT_READY", function(guid)
    if not query or query.reading or styx.IsSecret(guid) or guid ~= query.guid then return end
    query.reading = true
    read_query(query)
end)

styx:On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    Inspect.db = styx:InitDB("styx_inspectDB", { cache = {}, window = {} })
end)
