local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local TAB_ORDER = { "overview", "recipes", "orders", "request", "mydata" }
local page

local function refresh()
    if not (page and page:IsVisible()) then return end
    local sharing, online = ns.Query:Sharing()
    page.status:SetText(string.format(L["%d sharing  ·  %d online"], sharing, online))
    local key = page.tabs and page.tabs.selected
    local frame = key and page.tabFrames[key]
    if frame and frame:IsVisible() then ns.tabs[key].refresh(frame) end
end

function ns.ShowRecipes(member, prof)
    if not page then return end
    ns.pendingRecipes = { member = member, prof = prof }
    page.tabs:Select("recipes")
end

function ns.ShowOrders(key)
    ns.pendingOrder = key
    styx:OpenPage("professions")
    page.tabs:Select("orders")
end

function ns.ShowNewOrder(recipeID)
    ns.pendingNewOrder = recipeID
    styx:OpenPage("professions")
    page.tabs:Select("request")
end

local function build(p)
    page = p
    p.share = UI.IconButton(p.actions, "refresh-cw", 16, ns.Widgets.Share, L["Share your professions and ask the guild for theirs"])
    p.share:SetPoint("RIGHT")
    p.status = UI.Text(p.actions, "", 12, "regular", C.muted)
    p.status:SetPoint("RIGHT", p.share, "LEFT", -6, 0)
    local tabs = {}
    for _, key in ipairs(TAB_ORDER) do
        local tab = ns.tabs[key]
        local title = type(tab.title) == "function" and tab.title() or tab.title
        tabs[#tabs + 1] = { key = key, text = title, build = tab.build, onShow = tab.refresh }
    end
    p:SetTabs(tabs)
    styx.RegisterCallback("styx_professions.page", "PROFESSIONS_CHANGED", refresh)
    styx.RegisterCallback("styx_professions.page.roster", "GUILD_ROSTER", refresh)
end

styx:RegisterPage({
    module = true,
    key = "professions",
    title = L["Professions"],
    icon = "hammer",
    section = "Guild",
    order = 30,
    description = L["See every guild member's professions, skill levels and recipes, who can pick a lock, and order crafts from each other."],
    build = build,
    onShow = function()
        ns.Blizzard:Refresh()
        refresh()
    end,
})

styx:RegisterCommand("orders", function() ns.ShowOrders() end, L["craft orders"])
