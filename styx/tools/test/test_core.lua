local HERE = arg[0]:match("^(.*)/[^/]+$") or "."
local ADDONS = HERE .. "/../../.."
local env = dofile(HERE .. "/wowenv.lua")
local T = dofile(HERE .. "/check.lua")

env.roster = {
    { name = "Bob", class = "WARRIOR", level = 60, rankIndex = 1 },
    { name = "Ann", class = "PRIEST", level = 58, online = false, rankIndex = 3 },
    { name = "Me", class = "MAGE", level = 60, rankIndex = 3 },
    { name = "Gil", class = "PALADIN", level = 60, online = false, rankIndex = 0 },
    { name = "Kai", class = "ROGUE", level = 60, online = false, rankIndex = 1 },
}
C_EventUtils = { IsEventValid = function(event) return event ~= "NOT_A_REAL_EVENT" end }
env.load_toc(ADDONS, "styx")
env.login({ "styx" })

T.check("saved variables ready", type(styxDB) == "table" and styx.db == styxDB)
T.check("unstamped git copy reports dev", styx.version == "dev" and styx.VersionText(styx.version) == "dev" and styx.VersionText("1.2.3") == "v1.2.3", styx.version)
T.check("minimap button created", styxMinimapButton ~= nil and styxMinimapButton:IsShown())

styx:ToggleWindow()
T.check("window opens on home", styxWindow and styxWindow:IsShown() and styx:GetPage("home") ~= nil)
local settings = styx:OpenPage("settings")
T.check("settings page builds", settings ~= nil and settings:IsShown())
T.check("home hidden after switching", not styx:GetPage("home"):IsShown())
styx:SetScale(1.1)
T.check("scale applied", styxWindow:GetScale() == 1.1 and styxDB.scale == 1.1)
styx:ToggleWindow()
T.check("toggle closes", not styxWindow:IsShown())
SlashCmdList.STYX("settings")
T.check("/styx settings opens page", styxWindow:IsShown() and styx:GetPage("settings"):IsShown())

env.fire("GUILD_ROSTER_UPDATE")
T.check("guild roster read", styx.Guild:Get("Bob") and styx.Guild:Get("Bob").class == "WARRIOR")
local list = styx.Guild:List()
T.check("roster sorted online first", list[1].online and not list[#list].online, list[#list].name)

env.sent = {}
env.run(8)
local hello = env.sent[1]
T.check("hello broadcast after login", hello and hello.chat == "GUILD", hello and hello.chat)
env.deliver("Bob")
env.run(2)
T.check("hello from Bob recorded", styx.Guild.users.Bob and styx.Guild.users.Bob.class == "MAGE")
local reply = env.sent[1]
T.check("whisper reply to Bob", reply and reply.chat == "WHISPER" and reply.target == "Bob", reply and (reply.chat .. " " .. tostring(reply.target)))
env.sent = {}

local got
styx.Comm:On("ping", function(payload, sender, channel) got = { payload = payload, sender = sender, channel = channel } end)
local big = {}
for i = 1, 400 do big[i] = "recipe" .. i end
styx.Comm:Send("ping", { text = "hello", list = big }, "GUILD")
env.run(12)
local chunks = #env.sent
env.deliver("Bob")
T.check("big comm round trip (" .. chunks .. " chunks, throttled)", got and got.payload.text == "hello" and #got.payload.list == 400 and got.sender == "Bob" and got.channel == "GUILD")
styx.Comm:Send("ping", { text = "self" }, "GUILD")
env.run(3)
got = nil
env.deliver("Me")
T.check("own messages ignored", got == nil)
env.player.surname = "Surname"
styx.Comm:Send("ping", { text = "self" }, "GUILD")
env.run(3)
env.deliver("Me Surname")
T.check("own messages ignored with a Forever surname", got == nil)
env.player.surname = nil
local home = styx:OpenPage("home")
T.check("home lists styx users", home.users.data[1] and home.users.data[1].name == "Bob")

local flyout = env.mock({ _name = "EllesmereFlyout" })
styxMinimapButton:SetParent(flyout)
styxMinimapButton._points = { { "TOPLEFT", flyout, "TOPLEFT", 4, -4 } }
styxMinimapButton._scripts.OnDragStart(styxMinimapButton)
T.check("collected minimap button ignores drag", styxMinimapButton._scripts.OnUpdate == nil)
styx:UpdateMinimapButton()
T.check("collected minimap button keeps collector position", styxMinimapButton._points[1][2] == flyout, tostring(styxMinimapButton._points[1][2]))
styxMinimapButton:SetParent(Minimap)
styxMinimapButton._scripts.OnDragStart(styxMinimapButton)
T.check("free minimap button still drags", styxMinimapButton._scripts.OnUpdate ~= nil)

local ok, registered = pcall(styx.On, styx, "NOT_A_REAL_EVENT", function() end)
T.check("unknown event skipped without error", ok and registered == false, tostring(registered))
T.check("known event registers", styx:On("BAG_UPDATE", function() end) == true)

local holder = env.CreateFrame("Frame")
local list = styx.UI.SettingsList(holder)
list:Header("Group")
local toggle = list:Toggle("Volume by distance", function() return true end, function() end, "Sounds from far away are quieter.")
local row = toggle:GetParent()
T.check("settings rows sized from their text", row._h == 59 and holder._h == 36 + 59, row._h .. " / " .. holder._h)
local labelRight
for _, point in ipairs(row.label._points) do if point[1] == "TOPRIGHT" then labelRight = point[4] end end
T.check("text ends next to the toggle, not 280px early", labelRight == -(40 + 24 + 4), tostring(labelRight))
row.description.GetStringHeight = function() return 32 end
holder._scripts.OnSizeChanged(holder, 400, holder._h)
env.tick(0.01)
T.check("narrow window: description wraps and the row grows", row._h == 75 and holder._h == 36 + 75, row._h .. " / " .. holder._h)

T.check("guild leader rank always counts as officer", styx.Guild:IsOfficer("Gil"))
T.check("unknown rank is not officer", not styx.Guild:IsOfficer("Ann"))
T.check("I am not an officer", not styx.Guild:IsOfficer("Me"))
env.sent = {}
styx.Comm.handlers.hello({ v = "1.0.0", class = "WARRIOR", officer = true }, "Bob", "WHISPER")
T.check("officer learned from Bob's hello", styx.Guild:IsOfficer("Bob"))
T.check("rank learned: offline Kai (same rank) is officer too", styx.Guild:IsOfficer("Kai"))
T.check("officer ranks saved", styxDB.officerRanks[1] == true and styxDB.officerRanks[3] == false)
IsGuildOfficer = function() return true end
T.check("own officer status from the API", styx.Guild:IsOfficer("Me") and styx.Guild:MyInfo().officer == true)
IsGuildOfficer = nil

env.check_layout(T)
T.done()
