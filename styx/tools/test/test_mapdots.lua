local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

local function vector(x, y) return { x = x, y = y, GetXY = function(self) return self.x, self.y end } end
CreateVector2D = vector
Enum.UIMapType = { Cosmic = 0, World = 1, Continent = 2, Zone = 3 }
C_Map = {
    GetBestMapForUnit = function() return 1411 end,
    GetPlayerMapPosition = function() return vector(0.5, 0.25) end,
    GetMapInfo = function(id) return { mapID = id, name = id == 1411 and "Durotar" or "Kalimdor", mapType = id == 1411 and 3 or 2 } end,
    GetWorldPosFromMapPos = function(mapID, pos) return 1, vector(pos.x * 1000, pos.y * 1000) end,
    GetMapPosFromWorldPos = function(continent, world) return 1414, vector(world.x / 2000, world.y / 2000) end,
}
UnitInParty = function() return false end
UnitInRaid = function() return nil end
local canvas = env.mock({ _w = 1000, _h = 700 })
local GROUP_LEVEL = 2380
WorldMapFrame = env.mock({ _name = "WorldMapFrame", _shown = false })
WorldMapFrame.GetCanvas = function() return canvas end
WorldMapFrame.GetMapID = function() return WorldMapFrame.mapID or 1411 end
WorldMapFrame.OnMapChanged = function() end
WorldMapFrame.GetPinFrameLevelsManager = function()
    return { GetValidFrameLevel = function(_, kind) return kind == "PIN_FRAME_LEVEL_GROUP_MEMBER" and GROUP_LEVEL or 2000 end }
end

-- OpenMap: its stitched view shows past the map underneath, so canvas positions can leave 0..1
local openMapCallbacks = {}
OpenMapAPI = {
    stitched = false,
    IsStitched = function() return OpenMapAPI.stitched end,
    CanvasFromWorldPos = function(_, x, y) if OpenMapAPI.stitched then return x / 1000 + 0.5, y / 1000 end end,
    RegisterCallback = function(_, event, fn) openMapCallbacks[event] = fn end,
}

env.addons.GuildMapDots = { meta = { Title = "GuildMapDots" }, loaded = true }
env.load_toc(ADDONS, "styx")
env.load_toc(ADDONS, "styx_mapdots")
env.login({ "styx", "styx_mapdots" })

T.check("legacy GuildMapDots: disable prompt", env.popup and env.popup.which == "STYX_REPLACE_LEGACY" and env.popup.a == "GuildMapDots")
T.check("db defaults", styx_mapdotsDB.share == true and styx_mapdotsDB.show == true and styx_mapdotsDB.dotSize == 12)

env.sent = {}
env.run(5)
local position
for _, m in ipairs(env.sent) do if m.prefix == "GMD1" then position = m end end
T.check("position broadcast (GMD1 format)", position and position.chat == "GUILD" and position.msg == "P|1411|5000|2500|MAGE", position and position.msg)

env.sent = { { prefix = "GMD1", msg = "P|1411|6000|3000|WARRIOR", chat = "GUILD" } }
env.deliver("Bob")

local page = styx:OpenPage("mapdots")
T.check("page builds", page ~= nil and page:IsShown())
local listed = page.list.data[1]
T.check("page lists Bob in Durotar", listed and listed.name == "Bob" and listed.class == "WARRIOR", listed and listed.name)

WorldMapFrame._shown = true
env.run(1.2)
local pin
for _, f in ipairs(env.frames) do
    if f._parent == canvas and f._shown then pin = f end
end
T.check("dot drawn on map", pin ~= nil and pin.name == "Bob")
local x, y = pin._points[#pin._points][4], pin._points[#pin._points][5]
T.check("dot at Bob's position", math.abs(x - 600) < 0.01 and math.abs(y + 210) < 0.01, tostring(x) .. "," .. tostring(y))
T.check("dot at the map's party-member level (above OpenMap's art)", pin._level == GROUP_LEVEL, pin._level)

SlashCmdList.STYXMAPDOTS("show")
env.run(1.2)
T.check("/gmd show hides dots", styx_mapdotsDB.show == false and not pin:IsShown())
SlashCmdList.STYXMAPDOTS("show")
SlashCmdList.STYXMAPDOTS("share")
T.check("/gmd share toggles sharing", styx_mapdotsDB.share == false)
env.sent = {}
env.run(5)
local stillSending = false
for _, m in ipairs(env.sent) do if m.prefix == "GMD1" then stillSending = true end end
T.check("no broadcast while sharing is off", not stillSending)

WorldMapFrame.mapID = 1414
env.run(1.2)
T.check("dot also on continent map", pin:IsShown())

local function dot_of(name)
    for _, f in ipairs(env.frames) do
        if f._parent == canvas and f._shown and f.name == name then return f end
    end
end
WorldMapFrame.mapID = 1411
OpenMapAPI.stitched = true
env.sent = { { prefix = "GMD1", msg = "P|1413|9000|4000|DRUID", chat = "GUILD" } }
env.deliver("Carl")
env.run(1.2)
local carl = dot_of("Carl")
T.check("OpenMap: member in the next zone shows on the stitched map", carl ~= nil)
local cx, cy = carl._points[#carl._points][4], carl._points[#carl._points][5]
T.check("OpenMap: placed where OpenMap puts it, past the map underneath", math.abs(cx - 1400) < 0.01 and math.abs(cy + 280) < 0.01, cx .. "," .. cy)

local framesBefore = #env.frames
InCombatLockdown = function() return true end
env.sent = { { prefix = "GMD1", msg = "P|1411|2000|2000|PRIEST", chat = "GUILD" } }
env.deliver("Dana")
env.run(1.2)
local made
for i = framesBefore + 1, #env.frames do if env.frames[i]._parent == canvas then made = env.frames[i] end end
T.check("in combat: a new dot's frame level is left alone", made ~= nil and made._level == nil, made and made._level)
InCombatLockdown = function() return false end
env.run(1.2)
T.check("after combat: it's lifted to the party-member level", made._level == GROUP_LEVEL, made._level)

canvas._scale = 2
openMapCallbacks.OpenMap_ViewChanged("OpenMap_ViewChanged", 0.5, 0.5, 2)
T.check("OpenMap zoom: dots resize right away", made._w == 6, made._w)
canvas._scale = 8
openMapCallbacks.OpenMap_ViewChanged("OpenMap_ViewChanged", 0.5, 0.5, 8)
local topLeft
for _, point in ipairs(made.dot._points) do if point[1] == "TOPLEFT" then topLeft = point end end
local inner = made._w - 2 * (topLeft and topLeft[2] or math.huge)
T.check("fully zoomed in: the colored dot still fills its border", inner > 0 and math.abs(inner / made._w - 0.75) < 0.001, inner)
canvas._scale = 1
OpenMapAPI.stitched = false
openMapCallbacks.OpenMap_StitchedChanged("OpenMap_StitchedChanged", false)
T.check("OpenMap off again: the next zone's member is gone", dot_of("Carl") == nil)

env.run(20)
page:RefreshList()
T.check("stale members expire", #page.list.data == 0, #page.list.data)

env.player.surname = "Surname"
SlashCmdList.STYXMAPDOTS("share")
env.sent = {}
env.run(5)
env.deliver("Me Surname")
page:RefreshList()
T.check("Forever surname: our own echo is not a guild member", #page.list.data == 0, #page.list.data)
env.sent = { { prefix = "GMD1", msg = "P|1411|6000|3000|WARRIOR", chat = "GUILD" } }
env.deliver("Bob Builder")
env.run(13)
local whispers = 0
for _, m in ipairs(env.sent) do if m.chat == "WHISPER" then whispers = whispers + 1 end end
T.check("rank may speak in guild chat: guild broadcasts only, no whispers", whispers == 0, whispers)

env.player.canSpeak = false
env.sent = { { prefix = "GMD1", msg = "P|1411|6000|3000|WARRIOR", chat = "GUILD" } }
env.deliver("Bob Builder")
env.run(4.5)
local guildSends, targets = 0, {}
for _, m in ipairs(env.sent) do
    if m.chat == "GUILD" then guildSends = guildSends + 1 end
    if m.chat == "WHISPER" then targets[#targets + 1] = m.target end
end
T.check("rank can't speak in guild chat: whispers members seen lately instead",
    guildSends == 0 and #targets == 1 and targets[1] == "Bob Builder-MyRealm", guildSends .. " / " .. table.concat(targets, ","))
env.player.canSpeak, env.player.surname = nil, nil

env.check_layout(T)
T.done()
