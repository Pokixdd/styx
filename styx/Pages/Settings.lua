local styx = styx
local UI = styx.UI
local L = styx.L

local GetNumAddOns = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
local GetAddOnInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
local GetEnableState = (C_AddOns and C_AddOns.GetAddOnEnableState) or GetAddOnEnableState
local EnableAddOn = (C_AddOns and C_AddOns.EnableAddOn) or EnableAddOn
local DisableAddOn = (C_AddOns and C_AddOns.DisableAddOn) or DisableAddOn
local GetMetadata = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata

local MODULE_PREFIX = "^styx_"

local function plain(text)
    return (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
end

local function styx_modules()
    local list = {}
    for i = 1, GetNumAddOns() do
        local name, title = GetAddOnInfo(i)
        if name:match(MODULE_PREFIX) then
            list[#list + 1] = { name = name, title = plain(title), notes = GetMetadata(name, "Notes") }
        end
    end
    table.sort(list, function(a, b) return a.title < b.title end)
    return list
end

styx:RegisterPage({
    key = "settings",
    title = L["Settings"],
    icon = "settings",
    order = 1000,
    bottom = true,
    description = L["Window, minimap button and which styx modules are turned on."],
    build = function(page)
        local scroll = UI.Scroll(page.body)
        scroll:SetAllPoints()
        local settings = UI.SettingsList(scroll.content)

        settings:Header(L["Window"])
        settings:Slider(L["Window scale"], 0.7, 1.3, 0.05,
            function() return styx.db.scale end,
            function(value) styx:SetScale(value) end,
            function(value) return string.format("%d%%", value * 100 + 0.5) end)
        settings:Button(L["Window position"], L["Reset"], function() styx:ResetWindow() end,
            L["Moves the window back to the middle of the screen."])

        settings:Header(L["Minimap"])
        settings:Toggle(L["Show minimap button"],
            function() return not styx.db.minimap.hide end,
            function(value)
                styx.db.minimap.hide = not value
                styx:UpdateMinimapButton()
            end)

        settings:Header(L["Modules"])
        for _, module in ipairs(styx_modules()) do
            settings:Toggle(module.title,
                function() return GetEnableState(module.name, UnitName("player")) > 0 end,
                function(value)
                    if value then EnableAddOn(module.name) else DisableAddOn(module.name) end
                    styx:Print(L["Type /reload to apply the module change."])
                end,
                module.notes)
        end
        page.settings = settings
    end,
    onShow = function(page)
        page.settings:Refresh()
    end,
})
