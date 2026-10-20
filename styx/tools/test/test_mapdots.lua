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
WorldMapFrame = env.mock({ _name = "WorldMapFrame", _shown = false })
WorldMapFrame.GetCanvas = function() return canvas end
WorldMapFrame.GetMapID = function() return WorldMapFrame.mapID or 1411 end
WorldMapFrame.OnMapChanged = function() end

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

env.run(20)
page:RefreshList()
T.check("stale members expire", #page.list.data == 0, #page.list.data)

env.check_layout(T)
T.done()
