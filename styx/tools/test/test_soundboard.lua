local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

local played = {}
local cvars = { Sound_EnableDialog = "1", Sound_DialogVolume = "1", cameraFov = "90", nameplateShowFriendlyPlayers = "1" }
local me = { x = 0, y = 0, facing = 0 }
local plates, behind = {}, false

PlaySoundFile = function(path, channel)
    played[#played + 1] = { path = path, channel = channel, volume = cvars.Sound_DialogVolume }
    return true
end
C_CVar = {
    GetCVar = function(k) return cvars[k] end,
    SetCVar = function(k, v) cvars[k] = tostring(v) end,
    GetCVarDefault = function() return "90" end,
    GetCVarBool = function(k) return cvars[k] == "1" end,
}
UnitPosition = function() return me.y, me.x, 0, 0 end
GetInstanceInfo = function() return nil, nil, nil, nil, nil, nil, nil, 0 end
GetPlayerFacing = function() return me.facing end
C_NamePlate = { GetNamePlates = function() return plates end }
C_NamePlateManager = { IsNamePlateUnitBehindCamera = function() return behind end }
UnitIsPlayer = function() return true end
GetUnitName = function(unit) for _, p in ipairs(plates) do if p.namePlateUnitToken == unit then return p.name end end end
WorldFrame._cx, WorldFrame._cy, WorldFrame._h = 960, 540, 1080
UnitInParty = function() return false end
UnitInRaid = function() return nil end
LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE = 1, 2
CopyTable = function(t) local c = {} for k, v in pairs(t) do c[k] = type(v) == "table" and CopyTable(v) or v end return c end
SoundboardDB = { global = { favourites = { pyro = "pyro" }, guild_range = 150, distance_volume = false } }

env.addons.xSoundboard = { meta = { Title = "Soundboard" }, loaded = true }
env.load_toc(ADDONS, "styx")
env.load_toc(ADDONS, "styx_soundboard")
env.login({ "styx", "styx_soundboard" })
local db = styx_soundboardDB.global

local function last_path() return played[#played] and played[#played].path or "nothing played" end
local function variant(path) return path and path:find("\\3d\\", 1, true) and tonumber(path:match("_(%d)%.ogg$")) end
local function drain() env.run(12) played = {} end
local function receive(message, from, channel)
    env.sent = { { prefix = "SOUNDBOARD", msg = message, chat = channel or "GUILD" } }
    env.deliver(from)
    env.run(0.2)
end
local function find(predicate) for _, f in ipairs(env.frames) do if predicate(f) then return f end end end

-- Migration and legacy addon
T.check("legacy xSoundboard: disable prompt", env.popup and env.popup.a == "xSoundboard")
T.check("favourites imported from xSoundboard", db.favourites.pyro == "pyro" and db.migrated_xsoundboard)
T.check("settings imported, old range ignored", db.distance_volume == false and db.guild_range == nil)
db.distance_volume = true
SoundboardDB.global.distance_volume = false
env.fire("PLAYER_LOGIN")
T.check("import runs only once", db.distance_volume == true)

-- styx page
local page = styx:OpenPage("soundboard")
T.check("styx page builds", page and page:IsShown())
local open = find(function(f) return f.label and f.label._text == "Open Sound List" end)
styxSoundboardFrame:Hide()
open:Click()
T.check("Open Sound List opens the sound window", styxSoundboardFrame:IsShown())

local home = styx:OpenPage("home")
env.tick(0.01)
local card = home.cards[1]
T.check("home shows a card per installed module", #home.cards == 1 and card:GetWidth() > 0 and #card._points > 0, #home.cards)
styx:OpenPage("soundboard")

-- Modern sound window
local frame = styxSoundboardFrame
T.check("sound window is styx-styled (no old backdrop)", frame._template == nil and frame._w >= 300 and frame._h >= 380, tostring(frame._template))
local list = find(function(f) return f.rows and f.SetData and f:GetParent() and f:GetParent():GetParent() == frame end)
list._h = 520
T.check("list shows every sound", list and #list.data == 263, list and #list.data)
local search = find(function(f) return f.placeholder and f.placeholder._text == "Sound suchen ..." end)
search:SetText("aron")
T.check("search filters by group", #list.data == 31, #list.data)
search:SetText("sheep")
T.check("search filters by name", #list.data == 1 and list.data[1] == "sheep", list.data[1])
env.sent = {}
search._scripts.OnEnterPressed(search)
local sent
for _, m in ipairs(env.sent) do if m.prefix == "SOUNDBOARD" then sent = m end end
T.check("Enter plays the first result", sent and sent.msg:match("^G1|sheep|"), sent and sent.msg)
search:SetText("")

local tabs = find(function(f) return f.buttons and f.Select and f:GetParent() == frame end)
tabs:Select("fav")
T.check("Favorit tab lists favourites only", #list.data == 1 and list.data[1] == "pyro", table.concat(list.data, ","))
db.favourites = {}
tabs:Select("fav")
local empty
for _, r in ipairs(env.regions) do if r._text == "Noch keine Favoriten. Rechtsklick auf einen Sound." then empty = r end end
T.check("empty favourites message", #list.data == 0 and empty and empty:IsShown())
tabs:Select("all")
list:Refresh()
local row = list.rows[1]
local key = row.key
row._scripts.OnClick(row, "RightButton")
list:Refresh()
T.check("right-click marks a favourite with a star", db.favourites[key] == key and list.rows[1].star:IsShown())
tabs:Select("fav")
T.check("favourite appears in the Favorit tab at once", #list.data == 1 and list.data[1] == key)
tabs:Select("all")
local colorChip = find(function(f) return f.label and f.label._text == "Coloring" and f.Refresh end)
local before = list.rows[2].name._color
colorChip:Click()
T.check("Coloring chip recolors names", db.coloring == true and list.rows[2].name._color ~= before)
colorChip:Click()
local chipsWidth = 2 * 8 + 2 * 12
for _, name in ipairs({ "Mute", "Gilde", "Coloring" }) do
    chipsWidth = chipsWidth + find(function(f) return f.label and f.label._text == name and f.Refresh end):GetWidth()
end
T.check("toolbar fits the minimum window width", chipsWidth <= 300, chipsWidth)
T.check("tab bar has a real width (valid frame)", tabs:GetWidth() > 100, tabs:GetWidth())
local function edge_to_edge(region)
    local left, right
    for _, point in ipairs(region._points) do
        if point[1] == "TOPLEFT" then left = true elseif point[1] == "TOPRIGHT" then right = true
        elseif point[1] == "RIGHT" or point[1] == "LEFT" then return false end
    end
    return left and right
end
local bar0 = find(function(f) return f._kind == "StatusBar" and f:GetParent() == frame end)
T.check("cooldown bar and search anchored edge to edge", edge_to_edge(bar0) and edge_to_edge(search))

SlashCmdList.SB("mute")
T.check("/sb mute sets mute", db.muted == true)
SlashCmdList.SB("unmute")

-- Cooldowns
drain()
env.sent = {}
SlashCmdList.SB("dead")
receive(env.sent[1].msg, "Me")
env.tick(0.3)
local bar = find(function(f) return f._kind == "StatusBar" and f:GetParent() == frame end)
T.check("cooldown bar starts on send", bar.text._text:match("^Cooldown: [78] s$"), bar.text._text)
search:SetText("dead")
env.tick(0.3)
local deadRow = list.rows[1]
T.check("played sound dimmed with seconds left", deadRow.key == "dead" and deadRow._alpha < 1 and deadRow.info._text:match("^%ds$"), deadRow.info._text)
env.sent = {}
SlashCmdList.SB("dead")
T.check("sending on cooldown is blocked", #env.sent == 0)
env.run(10)
list:Refresh()
T.check("cooldown ends", deadRow._alpha == 1 and deadRow.info._text == "aron" and bar.text._text == "Bereit", deadRow.info._text)
search:SetText("")

-- Range and 3D direction
drain()
receive("G1|boosted|0|0.0|120.0", "Cat")
T.check("guild sound from 120 yd ignored (range fixed at 100)", #played == 0)
drain()
receive("G1|alpha|0|30.0|0.0", "Bob")
T.check("sender on +x while facing north: links (3)", variant(last_path()) == 3, last_path())
drain()
receive("G1|abfall|0|0.0|-30.0", "Dan")
T.check("sender behind: hinten (5)", variant(last_path()) == 5, last_path())
drain()
me.facing = math.pi / 2
receive("G1|bullshit|0|30.0|0.0", "Eve")
T.check("turned toward the sender: vorne (1)", variant(last_path()) == 1, last_path())
me.facing = 0
drain()
plates = { { namePlateUnitToken = "nameplate1", name = "Fin", GetCenter = function() return 960 + 500, 600 end, GetEffectiveScale = function() return 1 end } }
receive("G1|leader|0|30.0|0.0", "Fin")
T.check("visible nameplate right of center: vorne rechts (8)", variant(last_path()) == 8, last_path())
plates = {}
drain()
receive("G1|point|0|2.0|0.0", "Gus")
T.check("sender within 3 yards: original file", last_path():find("\\sounds\\aron_point.ogg", 1, true) ~= nil, last_path())

-- Distance volume, live while moving
drain()
receive("G1|rogue|0|0.0|60.0", "Hal")
local start = tonumber(played[1] and played[1].volume)
me.y = 40
env.run(0.4)
T.check("60 yd starts at 50 %", start and math.abs(start - 0.5) < 0.01, start)
T.check("walking to 20 yd raises it to 90 % mid-sound", math.abs(tonumber(cvars.Sound_DialogVolume) - 0.9) < 0.01, cvars.Sound_DialogVolume)
env.run(10)
T.check("Dialog volume restored after the sound", tonumber(cvars.Sound_DialogVolume) == 1, cvars.Sound_DialogVolume)
me.y = 0

-- Chat suggestions
local box = ChatFrame1EditBox
GetCurrentKeyBoardFocus = function() return box end
box._text = "/sb py"
env.tick(0.05)
local popup
for _, f in ipairs(env.frames) do
    if f._kind == "Frame" and f._parent == UIParent and f._shown and f ~= frame and f._name == nil then popup = f end
end
local first
for _, f in ipairs(env.frames) do
    if f._parent == popup and f.name and f._shown and f.name._text ~= "" then first = first or f.name._text end
end
T.check("chat suggestions show for /sb py", popup ~= nil and first == "pyro", tostring(first))
T.check("suggestion popup is styx-styled", popup and popup._template == nil)
box._scripts.OnTabPressed(box)
T.check("Tab completes the suggestion", box._text == "/sb pyro", box._text)
GetCurrentKeyBoardFocus = function() return nil end
env.tick(0.05)
T.check("closing chat hides suggestions", popup and not popup:IsShown())

env.check_layout(T)
T.done()
