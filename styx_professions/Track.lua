local _, ns = ...
local styx = styx
local L = styx.L

local Track = {}
ns.Track = Track

local VERIFY_DELAY = 1

-- Blizzard's objective tracker lists tracked recipes with their materials and how many you have, for one craft.
-- C_TradeSkillUI.SetRecipeTracked takes recipes you don't know too (Blizzard's crafting order form does the same).
-- Changes wait for the end of combat: the tracker handles them in our (tainted) execution.
-- styx_professionsDB.tracked[character][recipeID]: styx tracked it for craft orders and untracks it once none of
-- your orders needs those materials from you anymore. Recipes you track yourself are left alone.
local queued = {}

function Track:Available()
    return C_TradeSkillUI ~= nil and C_TradeSkillUI.SetRecipeTracked ~= nil and C_TradeSkillUI.IsRecipeTracked ~= nil
end

local function tracked(recipeID)
    return ns.TradeSkill("IsRecipeTracked", recipeID, false) == true
end

function Track:IsTracked(recipeID)
    if queued[recipeID] ~= nil then return queued[recipeID] end
    return tracked(recipeID)
end

local function apply(recipeID, on)
    if tracked(recipeID) == on then return end
    ns.TradeSkill("SetRecipeTracked", recipeID, on, false)
    if not on or tracked(recipeID) then return end
    C_Timer.After(VERIFY_DELAY, function()
        if not tracked(recipeID) then
            styx:Print(string.format(L["The game didn't let styx track %s."], ns.RecipeInfo(recipeID).name))
        end
    end)
end

function Track:Set(recipeID, on)
    if not self:Available() then return end
    if InCombatLockdown() then
        queued[recipeID] = on
        return
    end
    queued[recipeID] = nil
    apply(recipeID, on)
end

local function owned()
    local me = styx.PlayerName()
    ns.db.tracked[me] = ns.db.tracked[me] or {}
    return ns.db.tracked[me]
end

function Track:Start(order)
    if not self:Available() or (self:IsTracked(order.recipe) and not owned()[order.recipe]) then return end
    owned()[order.recipe] = true
    self:Set(order.recipe, true)
end

function Track:SetOrder(order, on)
    if on then owned()[order.recipe] = true end
    self:Set(order.recipe, on)
end

function Track:Sync()
    if not (ns.db and self:Available()) then return end
    local wanted = {}
    for _, order in pairs(ns.db.orders) do
        if ns.Orders:NeedsMats(order) then wanted[order.recipe] = true end
    end
    local mine = owned()
    for recipeID in pairs(mine) do
        if not wanted[recipeID] then
            mine[recipeID] = nil
            self:Set(recipeID, false)
        end
    end
end

styx:On("TRACKED_RECIPE_UPDATE", function(recipeID, isTracked)
    if not ns.db then return end
    queued[recipeID] = nil
    if not isTracked then owned()[recipeID] = nil end
    ns.Changed()
end)

styx:On("PLAYER_REGEN_ENABLED", function()
    local list = queued
    queued = {}
    for recipeID, on in pairs(list) do apply(recipeID, on) end
end)

styx.RegisterCallback("styx_professions.track", "PROFESSIONS_CHANGED", function() Track:Sync() end)
