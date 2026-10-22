local _, ns = ...
local styx = styx
local L = styx.L

local Craft = {}
ns.Craft = Craft

local CHECK_DELAY = 0.5

-- Orders you craft: once your bags hold the materials, a popup offers a Craft button (once per session), and again
-- whenever you open that profession. C_TradeSkillUI.CraftRecipe has no addon restrictions but only crafts while the
-- profession is open, so Craft first opens it at the recipe (C_TradeSkillUI.OpenRecipe) and the next click crafts.
local offered, prompted, counted = {}, {}, {}
local checkQueued

-- Crafts still to make (crafted items already in your bags count) and how many crafts your materials allow.
local function counts(order)
    local missing = order.qty
    if order.item then
        local yield = ns.Orders:Yield(order.recipe)
        local have = ns.Call(C_Item and C_Item.GetItemCount, order.item) or 0
        missing = math.ceil(math.max(0, order.qty * yield - have) / yield)
    end
    local possible
    for _, need in ipairs(ns.Orders:Needs(order.reagents or ns.Orders:Reagents(order.recipe), 1)) do
        possible = math.min(possible or math.huge, math.floor(need.have / need.count))
    end
    return missing, possible or 0
end

function Craft:Count(order)
    if not ns.Orders:IsCrafter(order) then return 0 end
    local missing, possible = counts(order)
    return math.min(missing, possible)
end

-- Your bags hold the materials for every craft the order still needs.
function Craft:Ready(order)
    if not ns.Orders:IsCrafter(order) then return false end
    local missing, possible = counts(order)
    return missing > 0 and possible >= missing
end

function Craft:Label(order)
    local count = self:Count(order)
    return count > 1 and string.format(L["Craft x%d"], count) or L["Craft"]
end

-- True once per session per order, when it's ready: the caller shows the Craft button.
function Craft:Offer(order)
    local key = ns.Orders:Key(order)
    if offered[key] or not self:Ready(order) then return false end
    offered[key] = true
    return true
end

-- From a button click: crafts when the order's profession is open, otherwise opens it at the recipe.
function Craft:Start(order)
    local count = self:Count(order)
    if count == 0 then return nil end
    if ns.Scan:OpenProfession() == order.prof then
        ns.TradeSkill("CraftRecipe", order.recipe, count)
        return "craft"
    end
    ns.TradeSkill("OpenRecipe", order.recipe)
    return "open"
end

local function popup(order, chat)
    local O = ns.Orders
    if chat then styx:Print(string.format(L["You have the materials for %s (order from %s). /styx orders"], O:Link(order), order.from)) end
    if not (ns.db.orderPopups and ns.Toast) then return end
    ns.Toast:Push({ order = order, title = string.format(L["Ready to craft: %s"], O:Title(order)), buttons = "craft",
        text = string.format(L["for %s"], order.from) .. "  ·  " .. O:Terms(order), sound = SOUNDKIT and SOUNDKIT.TELL_MESSAGE })
end

-- Popups for orders that became craftable; the UI refreshes when what you can craft changed (Craft / Done button).
function Craft:Check()
    if not ns.db then return end
    local open, changed = ns.Scan:OpenProfession(), false
    for key, order in pairs(ns.db.orders) do
        local count = self:Count(order)
        if count ~= (counted[key] or 0) then changed = true end
        counted[key] = count > 0 and count or nil
        if open and open == order.prof and not prompted[key] and count > 0 then
            prompted[key], offered[key] = true, true
            popup(order)
        elseif self:Offer(order) then
            popup(order, true)
        end
    end
    if changed then ns.Changed() end
end

local function queue_check()
    if checkQueued then return end
    checkQueued = true
    C_Timer.After(CHECK_DELAY, function()
        checkQueued = false
        Craft:Check()
    end)
end

styx:On("BAG_UPDATE_DELAYED", queue_check)
styx:On("TRADE_SKILL_SHOW", queue_check)
styx:On("TRADE_SKILL_LIST_UPDATE", queue_check)
styx:On("TRADE_SKILL_CLOSE", function() wipe(prompted) end)
styx.RegisterCallback("styx_professions.craft", "PROFESSIONS_CHANGED", queue_check)
