local ADDON_NAME = ...

styx = styx or {}
local styx = styx

local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local issecret = issecretvalue or function() return false end

styx.name     = ADDON_NAME
-- Release zips get the real version stamped into the toc; a copy straight from git says "dev".
local tocVersion = GetMetadata(ADDON_NAME, "Version")
styx.version  = (tocVersion and not tocVersion:find("@", 1, true)) and tocVersion or "dev"
styx.media    = "Interface\\AddOns\\styx\\Media\\"
styx.pages    = {}
styx.pageList = {}
styx.L        = setmetatable({}, { __index = function(_, key) return key end })
styx.callbacks = LibStub("CallbackHandler-1.0"):New(styx)
styx.IsSecret = issecret

local defaults = {
    scale = 1,
    minimap = { angle = 200, hide = false },
    window = { width = 1000, height = 640 },
    lastPage = "home",
    officerRanks = {},
}
styx.defaults = defaults

local function apply_defaults(target, source)
    for k, v in pairs(source) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then target[k] = {} end
            apply_defaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
    return target
end

function styx:InitDB(globalName, moduleDefaults)
    _G[globalName] = _G[globalName] or {}
    return apply_defaults(_G[globalName], moduleDefaults or {})
end

function styx:Print(msg)
    print("|cff2f7bffstyx|r " .. tostring(msg))
end

function styx.VersionText(version)
    if not version then return "" end
    return version == "dev" and "dev" or ("v" .. version)
end

function styx.ShortName(full)
    if not full or issecret(full) then return nil end
    return Ambiguate(full, "none")
end

-- WoW Forever names are "First Surname" (UnitName returns the surname second): others know you by the full name.
function styx.PlayerName()
    return NameUtil.GetFullNameWithoutRealm(UnitNameUnmodified("player"))
end

function styx.IsSelf(name)
    local short = styx.ShortName(name)
    return short ~= nil and short == styx.PlayerName()
end

function styx.ClassColor(class)
    local color = class and ((C_ClassColor and C_ClassColor.GetClassColor(class)) or RAID_CLASS_COLORS[class])
    if color then return color.r, color.g, color.b end
    return 0.8, 0.8, 0.8
end

function styx.ColoredName(name, class)
    local r, g, b = styx.ClassColor(class)
    return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, name)
end

----------------------------------------------------------------------------------------------------
-- Events
----------------------------------------------------------------------------------------------------
local eventFrame = CreateFrame("Frame")
local eventHandlers = {}
local IsEventValid = C_EventUtils and C_EventUtils.IsEventValid

function styx:On(event, handler)
    if IsEventValid and not IsEventValid(event) then return false end
    if not eventHandlers[event] then
        eventHandlers[event] = {}
        eventFrame:RegisterEvent(event)
    end
    table.insert(eventHandlers[event], handler)
    return true
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    for _, handler in ipairs(eventHandlers[event]) do handler(...) end
end)

----------------------------------------------------------------------------------------------------
-- Pages: core pages and modules register here; the window builds them on first open.
-- def = { key, title, icon, section, order, description, build(page), onShow(page), bottom }
----------------------------------------------------------------------------------------------------
function styx:RegisterPage(def)
    def.order = def.order or 100
    self.pages[def.key] = def
    table.insert(self.pageList, def)
    table.sort(self.pageList, function(a, b) return a.order < b.order end)
    self.callbacks:Fire("PAGE_REGISTERED", def)
end

----------------------------------------------------------------------------------------------------
-- Slash commands: /styx [page or command]
----------------------------------------------------------------------------------------------------
local commands = {}

function styx:RegisterCommand(name, handler, help)
    commands[name] = { handler = handler, help = help }
end

SLASH_STYX1 = "/styx"
SlashCmdList.STYX = function(input)
    local cmd, rest = strtrim(input or ""):match("^(%S*)%s*(.-)$")
    cmd = cmd:lower()
    if cmd == "" then
        styx:ToggleWindow()
    elseif commands[cmd] then
        commands[cmd].handler(rest)
    elseif styx.pages[cmd] then
        styx:OpenPage(cmd)
    else
        styx:Print("/styx - open the window")
        for key, page in pairs(styx.pages) do styx:Print("/styx " .. key .. " - " .. page.title) end
        for name, command in pairs(commands) do
            if command.help then styx:Print("/styx " .. name .. " - " .. command.help) end
        end
    end
end

----------------------------------------------------------------------------------------------------
-- Old standalone addons that a styx module replaces: offer to switch them off.
----------------------------------------------------------------------------------------------------
local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local DisableAddOn = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn

StaticPopupDialogs["STYX_REPLACE_LEGACY"] = {
    text = "%s is now part of styx (%s). Disable the old addon and reload?",
    button1 = "Disable & Reload",
    button2 = "Not now",
    OnAccept = function(_, data)
        DisableAddOn(data)
        ReloadUI()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

function styx:ReplaceLegacyAddon(oldAddon, moduleTitle)
    self:On("PLAYER_LOGIN", function()
        if IsLoaded(oldAddon) then
            local popup = StaticPopup_Show("STYX_REPLACE_LEGACY", oldAddon, moduleTitle)
            if popup then popup.data = oldAddon end
        end
    end)
end

----------------------------------------------------------------------------------------------------
-- Startup
----------------------------------------------------------------------------------------------------
styx:On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    styx.db = styx:InitDB("styxDB", defaults)
    styx.callbacks:Fire("DB_READY")
end)

styx:On("PLAYER_LOGIN", function()
    styx.callbacks:Fire("READY")
end)
