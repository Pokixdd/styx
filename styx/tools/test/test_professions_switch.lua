local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

local ENGINEERING, FIRST_AID = 202, 129
local ENGINEERING_RECIPES = { 3918, 3919, 3920 }
local FIRST_AID_RECIPES = { 3275, 3276 }
local UNKNOWN_RECIPE = 99999

env.now = 1700000000
env.roster = {
    { name = "Me", class = "PRIEST", level = 58 },
    { name = "Bob", class = "WARRIOR", level = 60 },
}
local window = { prof = ENGINEERING, ids = ENGINEERING_RECIPES }
local recipeLine = {}
for _, id in ipairs(ENGINEERING_RECIPES) do recipeLine[id] = ENGINEERING end
for _, id in ipairs(FIRST_AID_RECIPES) do recipeLine[id] = FIRST_AID end

C_Spell = { GetSpellInfo = function(id) return { name = "Recipe " .. id, iconID = 1 } end }
GetProfessions = function() return 1, nil, nil, nil, nil, 2 end
GetProfessionInfo = function(index)
    if index == 1 then return "Engineering", 136243, 58, 150, 0, 0, ENGINEERING, 0 end
    if index == 2 then return "First Aid", 135966, 44, 75, 0, 0, FIRST_AID, 0 end
end
C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionID = window.prof, professionName = window.prof == ENGINEERING and "Engineering" or "First Aid" } end,
    GetAllRecipeIDs = function() return window.ids end,
    GetRecipeInfo = function(id) return { recipeID = id, learned = true } end,
    IsTradeSkillReady = function() return true end,
    IsTradeSkillLinked = function() return false end,
    IsTradeSkillGuild = function() return false end,
    IsNPCCrafting = function() return false end,
    GetTradeSkillLineForRecipe = function(id) if recipeLine[id] then return recipeLine[id] + 2300, "Classic", recipeLine[id] end end,
}
GetNumSkillLines = function() return 0 end

env.load_toc(ADDONS, "styx")
env.load_toc(ADDONS, "styx_professions")
env.login({ "styx", "styx_professions" })
env.run(12)
local P = styx.Professions
local own = P.Own()

local function same(a, b)
    if not a or #a ~= #b then return false end
    for i = 1, #b do if a[i] ~= b[i] then return false end end
    return true
end

env.fire("TRADE_SKILL_SHOW")
env.run(1)
T.check("Engineering recipes scanned", same(own.profs[ENGINEERING].recipes, ENGINEERING_RECIPES))

window.prof = FIRST_AID
env.fire("TRADE_SKILL_SHOW")
env.fire("TRADE_SKILL_LIST_UPDATE")
env.run(1)
T.check("switching to First Aid: old Engineering list not saved under First Aid",
    not same(own.profs[FIRST_AID].recipes, ENGINEERING_RECIPES), table.concat(own.profs[FIRST_AID].recipes or {}, ","))

window.ids = FIRST_AID_RECIPES
env.fire("TRADE_SKILL_LIST_UPDATE")
env.run(1)
T.check("First Aid list stored once it loads", same(own.profs[FIRST_AID].recipes, FIRST_AID_RECIPES))
T.check("Engineering list untouched", same(own.profs[ENGINEERING].recipes, ENGINEERING_RECIPES))

own.profs[FIRST_AID].recipes = { 3918, 3919, 3920 }
local oldRev = own.profs[FIRST_AID].rev
P.Scan.validated = nil
P.Scan:Validate()
T.check("login cleanup removes another profession's recipes from my data", #own.profs[FIRST_AID].recipes == 0)
T.check("cleaned list gets a new version so it is shared again", own.profs[FIRST_AID].rev ~= oldRev)

local bob = P.Member("Bob", true)
bob.rev = 1
bob.profs = { [ENGINEERING] = { name = "Engineering", skill = 100, max = 150, rev = 5 }, [FIRST_AID] = { name = "First Aid", skill = 75, max = 75, rev = 5 } }
styx.Comm.handlers["prof.recipes"]({ id = FIRST_AID, r = 6, list = { 3275, 3918, 3919 } }, "Bob", "WHISPER")
T.check("received list filtered (Engineering recipes dropped from First Aid)", same(bob.profs[FIRST_AID].recipes, { 3275 }), table.concat(bob.profs[FIRST_AID].recipes or {}, ","))

bob.profs[ENGINEERING].recipes = { UNKNOWN_RECIPE }
bob.profs[FIRST_AID].recipes = { UNKNOWN_RECIPE }
local results = P.Query:Recipes({ text = "" })
local knowers
for _, result in ipairs(results) do if result.id == UNKNOWN_RECIPE then knowers = result.knowers end end
T.check("each member listed once per recipe", knowers and #knowers == 1 and knowers[1].name == "Bob", knowers and #knowers)

T.done()
