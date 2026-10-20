local styx = styx
local L = styx.L
local Inspect = styx.Inspect

local MENU_TAGS = {
    "MENU_UNIT_PLAYER", "MENU_UNIT_PARTY", "MENU_UNIT_RAID_PLAYER", "MENU_UNIT_RAID", "MENU_UNIT_FRIEND",
    "MENU_UNIT_GUILD", "MENU_UNIT_COMMUNITIES_GUILD_MEMBER",
}

local function plain_string(value)
    if type(value) ~= "string" or styx.IsSecret(value) or value == "" then return nil end
    return value
end

local function menu_target(context)
    if type(context) ~= "table" then return nil end
    local unit = plain_string(context.unit)
    local fromUnit = unit and Inspect.UnitShortName(unit)
    if fromUnit then return fromUnit, unit end
    local name, server = plain_string(context.name), plain_string(context.server)
    if not name then return nil end
    if server and not name:find("-", 1, true) then name = name .. "-" .. server end
    return styx.ShortName(name)
end

local function add_entry(_, root, context)
    if type(root) ~= "table" or type(root.CreateButton) ~= "function" then return end
    local name, unit = menu_target(context)
    if not name or styx.IsSelf(name) then return end
    if not (unit or styx.Guild:Get(name) or styx.Guild.users[name]) then return end
    if type(root.CreateDivider) == "function" then root:CreateDivider() end
    root:CreateButton(L["Inspect (styx)"], function() Inspect:Open(name, unit) end)
end

if Menu and type(Menu.ModifyMenu) == "function" then
    for _, tag in ipairs(MENU_TAGS) do pcall(Menu.ModifyMenu, tag, add_entry) end
end
