local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local LEFT_WIDTH  = 160
local RIGHT_WIDTH = 220
local COLUMN_GAP  = 14

local function build_mode_tabs(parent)
    local tabs = {}
    for _, mode in ipairs(ns.MODES) do
        tabs[#tabs + 1] = { key = mode, text = string.format(L["%d-man"], mode) }
    end
    local bar = UI.Tabs(parent, tabs, function(mode) ns.Plan:SetMode(mode) end)
    local width = 1
    for _, button in ipairs(bar.buttons) do width = width + button:GetWidth() - 1 end
    bar:SetWidth(width)
    bar:SetPoint("RIGHT")
    bar:Select(ns.Plan:Mode())
    return bar
end

local function status_text()
    local plan, editable = ns.Plan.db.plan, ns.Plan:CanEdit()
    if plan.updated == 0 or not plan.by then
        return editable and L["Not shared yet. Your next change is sent to the guild."]
            or L["View only · no plan from an officer yet"]
    end
    local member = styx.Guild:Get(plan.by)
    local by = member and styx.ColoredName(plan.by, member.class) or plan.by
    local when = date("%Y-%m-%d %H:%M", plan.updated)
    return string.format(editable and L["Updated %s by %s"] or L["View only · updated %s by %s"], when, by)
end

local function place_center(page, editable)
    page.center:ClearAllPoints()
    if editable then
        page.center:SetPoint("TOPLEFT", page.left, "TOPRIGHT", COLUMN_GAP, 0)
    else
        page.center:SetPoint("TOPLEFT", page.body, "TOPLEFT")
    end
    page.center:SetPoint("BOTTOMRIGHT", page.right, "BOTTOMLEFT", -COLUMN_GAP, 0)
end

local function apply_access(page)
    local editable = ns.Plan:CanEdit()
    if page.editable == editable then return end
    page.editable = editable
    page.left:SetShown(editable)
    place_center(page, editable)
    ns.Teams:SetEditable(editable)
    if not editable then ns.Drag:Cancel() end
end

local function build(page)
    ns.page = page
    page.left = CreateFrame("Frame", nil, page.body)
    page.left:SetPoint("TOPLEFT")
    page.left:SetPoint("BOTTOMLEFT")
    page.left:SetWidth(LEFT_WIDTH)
    page.right = UI.Panel(page.body, C.panel)
    page.right:SetPoint("TOPRIGHT")
    page.right:SetPoint("BOTTOMRIGHT")
    page.right:SetWidth(RIGHT_WIDTH)
    page.center = CreateFrame("Frame", nil, page.body)

    ns.Roster:Build(page.left)
    ns.Teams:Build(page.center)
    ns.Auras:Build(page.right)
    page.modeTabs = build_mode_tabs(page.actions)
    apply_access(page)
end

function ns.Refresh()
    local page = ns.page
    if not page or not page:IsVisible() then return end
    apply_access(page)
    page.description:SetText(status_text())
    ns.Teams:Refresh()
    ns.Auras:Refresh()
    ns.Roster:RefreshRows()
end

styx:RegisterPage({
    module = true,
    key = "raid",
    title = L["Raid Planner"],
    icon = "swords",
    section = "Raid",
    order = 50,
    description = L["Drag guild members or specs into groups, see which buffs and debuffs a team covers and invite it."],
    build = build,
    onShow = function()
        ns.Roster:Refresh()
        ns.Refresh()
    end,
})

styx.RegisterCallback("styx_raidplanner", "GUILD_ROSTER", function()
    if not (ns.page and ns.page:IsVisible()) then return end
    ns.Roster:Refresh()
    ns.Refresh()
end)

styx.RegisterCallback("styx_raidplanner", "USERS_CHANGED", function(_, sender)
    if ns.Plan.db and sender then ns.Plan:ApplyUserSpec(sender) end
    ns.Refresh()
end)
