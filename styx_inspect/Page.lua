local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local Inspect = styx.Inspect

local ROW_HEIGHT   = 34
local LEVEL_COLUMN = 230
local GEAR_COLUMN  = 400
local SEARCH_WIDTH = 260
local SEPARATOR    = "  ·  "

local function level_text(member)
    local user = styx.Guild.users[member.name]
    local text = member.level and string.format(L["Level %s"], tostring(member.level)) or ""
    if user and type(user.specName) == "string" then text = text .. SEPARATOR .. user.specName end
    return text
end

local function gear_text(name)
    local data = Inspect:Get(name)
    local level = data and Inspect.FormatLevel(data.ilvl)
    if not level then return "" end
    local text = string.format(L["%s ilvl"], level)
    local stamp = Inspect.FormatStamp(data.time)
    return stamp and (text .. SEPARATOR .. stamp) or text
end

local function create_row(list)
    local row = CreateFrame("Button", nil, list)
    row.bg = UI.Fill(row, { 1, 1, 1, 0.02 })
    row.hover = UI.Fill(row, { 1, 1, 1, 0.04 }, "BORDER")
    row.hover:Hide()
    row.icon = UI.ClassIcon(row, nil, 18)
    row.icon:SetPoint("LEFT", 8, 0)
    row.status = UI.Circle(row, 7)
    row.status:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
    row.name = UI.Text(row, "", 13, "medium")
    row.name:SetPoint("LEFT", row.status, "RIGHT", 8, 0)
    row.badge = UI.Text(row, "styx", 11, "semibold", C.accent)
    row.badge:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.level = UI.Text(row, "", 12, "regular", C.muted)
    row.level:SetPoint("LEFT", LEVEL_COLUMN, 0)
    row.gear = UI.Text(row, "", 12, "regular", C.muted)
    row.gear:SetPoint("LEFT", GEAR_COLUMN, 0)
    row.arrow = UI.Icon(row, "chevron-right", 14, C.faint)
    row.arrow:SetPoint("RIGHT", -10, 0)
    row:SetScript("OnEnter", function(self) self.hover:Show() end)
    row:SetScript("OnLeave", function(self) self.hover:Hide() end)
    row:SetScript("OnClick", function(self) Inspect:Open(self.member.name) end)
    return row
end

local function update_row(row, member, index)
    row.member = member
    row.bg:SetShown(index % 2 == 0)
    UI.SetClassIcon(row.icon, member.class)
    row.status:SetVertexColor(unpack(member.online and C.good or C.faint))
    row.name:SetText(styx.ColoredName(member.name, member.class))
    row.badge:SetShown(styx.Guild.users[member.name] ~= nil)
    row.level:SetText(level_text(member))
    row.gear:SetText(gear_text(member.name))
end

local function summary()
    local total, online, users = 0, 0, 0
    for name, member in pairs(styx.Guild.members) do
        total = total + 1
        if member.online then online = online + 1 end
        if styx.Guild.users[name] then users = users + 1 end
    end
    return string.format(L["%d members, %d online, %d use styx"], total, online, users)
end

local function empty_text(query)
    if not IsInGuild() then return L["You are not in a guild."] end
    if query ~= "" then return L["No guild members match your search."] end
    return L["Loading the guild roster..."]
end

local function build(page)
    local body = page.body
    page.search = UI.Input(body, L["Search guild members"], function() page:Refresh() end, SEARCH_WIDTH, 30, "search")
    page.search:SetPoint("TOPLEFT")
    page.summary = UI.Text(body, "", 12, "regular", C.muted)
    page.summary:SetPoint("LEFT", page.search, "RIGHT", 14, 0)

    local panel = UI.Panel(body, C.panel)
    panel:SetPoint("TOPLEFT", 0, -44)
    panel:SetPoint("BOTTOMRIGHT")
    page.list = UI.List(panel, ROW_HEIGHT, create_row, update_row)
    page.list:SetPoint("TOPLEFT", 1, -1)
    page.list:SetPoint("BOTTOMRIGHT", -1, 1)
    page.empty = UI.Message(panel, "")

    page.target = UI.Button(page.actions, L["Inspect Target"], "primary", function() Inspect:OpenUnit("target") end, 140, 32)
    page.target:SetPoint("RIGHT")

    function page:Refresh()
        local query = self.search:GetText():lower()
        local members = styx.Guild:List(function(member)
            return query == "" or member.name:lower():find(query, 1, true) ~= nil
        end)
        self.list:SetData(members)
        self.summary:SetText(summary())
        self.empty:SetText(empty_text(query))
        self.empty:SetShown(#members == 0)
    end

    styx.RegisterCallback(page, "GUILD_ROSTER", function() page:Refresh() end)
    styx.RegisterCallback(page, "USERS_CHANGED", function() page:Refresh() end)
    styx.RegisterCallback(page, "INSPECT_UPDATED", function() page:Refresh() end)
end

styx:RegisterPage({
    module = true,
    key = "inspect",
    title = L["Inspect"],
    icon = "shirt",
    section = "Guild",
    order = 40,
    description = L["See what any guild member is wearing in a character window, even when they are far away."],
    build = build,
    onShow = function(page) page:Refresh() end,
})

local function resolve_name(input)
    local name = styx.ShortName(strtrim(input or ""))
    if not name or name == "" then return nil end
    if styx.Guild:Get(name) then return name end
    local lower = name:lower()
    for known in pairs(styx.Guild.members) do
        if known:lower() == lower then return known end
    end
    local character, realm = name:match("^([^%-]+)(.*)$")
    if not character then return name end
    return character:sub(1, 1):upper() .. character:sub(2):lower() .. realm
end

styx:RegisterCommand("inspect", function(rest)
    local name = resolve_name(rest)
    if name then
        Inspect:Open(name)
    else
        Inspect:OpenUnit("target")
    end
end, L["inspect a player"])
