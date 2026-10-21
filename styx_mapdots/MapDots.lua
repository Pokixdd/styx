local ADDON_NAME, ns = ...
local styx = styx
local L = styx.L

-- Same prefix and message format as the standalone GuildMapDots addon, so both see each other.
local PREFIX        = "GMD1"
local SEND_INTERVAL = 4
local EXPIRE_AFTER  = 15
local REFRESH_EVERY = 1
local TEST_DOT_LIFE = 45
local TEST_DOT_SHIFT = 0.01
local POSITION_SCALE = 10000
local CIRCLE        = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local FALLBACK_DOT  = { r = 0.2, g = 1, b = 0.4 }
local PIN_LEVEL     = "PIN_FRAME_LEVEL_GROUP_MEMBER"
local BORDER        = 1.5

local defaults = { share = true, show = true, dotSize = 12 }

local MapDots = { members = {}, stats = { sent = 0, recv = 0, recvSelf = 0, whispers = 0, skip = "-" } }
ns.MapDots = MapDots
local pins = {}
local db

local function get_my_position()
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return end
    local position = C_Map.GetPlayerMapPosition(mapID, "player")
    if not position then return end
    local x, y = position:GetXY()
    if not x or (x == 0 and y == 0) then return end
    return mapID, x, y
end

function MapDots:Broadcast()
    local stats = self.stats
    if not db.share then stats.skip = L["sharing is off"] return end
    if not IsInGuild() then stats.skip = L["not in a guild"] return end
    local mapID, x, y = get_my_position()
    if not mapID then stats.skip = L["no map position here"] return end
    stats.skip = "-"
    local _, class = UnitClass("player")
    local message = string.format("P|%d|%d|%d|%s", mapID, x * POSITION_SCALE + 0.5, y * POSITION_SCALE + 0.5, class or "")
    C_ChatInfo.SendAddonMessage(PREFIX, message, "GUILD")
    stats.sent = stats.sent + 1

    -- Guild ranks without "Guild Chat Speak" never echo our guild messages back: whisper known members instead.
    if stats.sent >= 3 and stats.recvSelf == 0 then
        local now = GetTime()
        for _, member in pairs(self.members) do
            if member.sender and now - member.t <= EXPIRE_AFTER then
                C_ChatInfo.SendAddonMessage(PREFIX, message, "WHISPER", member.sender)
                stats.whispers = stats.whispers + 1
            end
        end
    end
end

-- x, y on the viewed map, or nil when the member is not on it (continent/world maps convert via world coordinates).
local function resolve_position(member, viewedMap)
    if member.mapID == viewedMap then return member.x, member.y end
    local info = C_Map.GetMapInfo(viewedMap)
    if not info or not info.mapType or info.mapType > Enum.UIMapType.Continent then return end
    if not (member.continent and member.world) then return end
    local _, position = C_Map.GetMapPosFromWorldPos(member.continent, member.world, viewedMap)
    if not position then return end
    local x, y = position:GetXY()
    if not x or x < 0 or x > 1 or y < 0 or y > 1 then return end
    return x, y
end

-- OpenMap's stitched map also shows the zones around the map underneath, so place members anywhere on it.
local function stitched_position(member)
    local openMap = OpenMapAPI
    if not (openMap and openMap.CanvasFromWorldPos and openMap.IsStitched()) then return end
    if not (member.continent and member.world) then return end
    return openMap.CanvasFromWorldPos(member.continent, member.world:GetXY())
end

local function get_pin(index)
    local pin = pins[index]
    if pin then return pin end
    pin = CreateFrame("Frame", nil, WorldMapFrame:GetCanvas())
    pin:EnableMouse(true)
    pin.border = pin:CreateTexture(nil, "BACKGROUND")
    pin.border:SetAllPoints()
    pin.border:SetTexture(CIRCLE)
    pin.border:SetVertexColor(0, 0, 0, 0.9)
    pin.dot = pin:CreateTexture(nil, "ARTWORK")
    pin.dot:SetTexture(CIRCLE)
    pin:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.name, styx.ClassColor(self.class))
        GameTooltip:AddLine(L["Guild member"], 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    pins[index] = pin
    return pin
end

local function is_grouped(name)
    return UnitInParty(name) or UnitInRaid(name)
end

function MapDots:Prune()
    local now = GetTime()
    for name, member in pairs(self.members) do
        if now - member.t > EXPIRE_AFTER then self.members[name] = nil end
    end
end

function MapDots:RefreshPins()
    if not WorldMapFrame or not WorldMapFrame:IsShown() then return end
    self:Prune()
    local canvas = WorldMapFrame:GetCanvas()
    local viewedMap = WorldMapFrame:GetMapID()
    local width, height = canvas:GetWidth(), canvas:GetHeight()
    local scale = canvas:GetScale()
    if not scale or scale <= 0 then scale = 1 end
    -- Pins live in the canvas's zoomed space: both the dot and its border shrink as the map zooms in.
    local size, inset = db.dotSize / scale, BORDER / scale
    -- The map's own level for party members sits above all map art, OpenMap's stitched art included. Frame level
    -- changes on the map are blocked in combat (see OpenMap's Compat.lua), so pins made then are lifted after it.
    local levels = WorldMapFrame:GetPinFrameLevelsManager()
    local level = levels and not InCombatLockdown() and levels:GetValidFrameLevel(PIN_LEVEL)
    local count = 0
    if db.show then
        for name, member in pairs(self.members) do
            if not styx.IsSelf(name) and not is_grouped(name) then
                local x, y = stitched_position(member)
                if not x then x, y = resolve_position(member, viewedMap) end
                if x then
                    count = count + 1
                    local pin = get_pin(count)
                    if level and pin:GetFrameLevel() ~= level then pin:SetFrameLevel(level) end
                    pin.name, pin.class = name, member.class
                    pin:SetSize(size, size)
                    pin.dot:SetPoint("TOPLEFT", inset, -inset)
                    pin.dot:SetPoint("BOTTOMRIGHT", -inset, inset)
                    pin:ClearAllPoints()
                    pin:SetPoint("CENTER", canvas, "TOPLEFT", x * width, -y * height)
                    local color = RAID_CLASS_COLORS[member.class or ""] or FALLBACK_DOT
                    pin.dot:SetVertexColor(color.r, color.g, color.b, 1)
                    pin:Show()
                end
            end
        end
    end
    for i = count + 1, #pins do pins[i]:Hide() end
end

function MapDots:Store(name, sender, mapID, x, y, class, lifetime)
    local continent, world = C_Map.GetWorldPosFromMapPos(mapID, CreateVector2D(x, y))
    self.members[name] = {
        name = name, mapID = mapID, x = x, y = y, continent = continent, world = world,
        sender = sender, class = class, t = GetTime() + (lifetime or 0),
    }
    styx.callbacks:Fire("MAPDOTS_CHANGED")
end

function MapDots:AddTestDot()
    local mapID, x, y = get_my_position()
    if not mapID then
        styx:Print(L["No map position available here."])
        return false
    end
    local _, class = UnitClass("player")
    self:Store(L["Test Dot"], nil, mapID, x + TEST_DOT_SHIFT, y + TEST_DOT_SHIFT, class, TEST_DOT_LIFE)
    self:RefreshPins()
    return true
end

-- Members currently tracked, newest first: { name, class, mapID, age }
function MapDots:List()
    self:Prune()
    local list, now = {}, GetTime()
    for name, member in pairs(self.members) do
        list[#list + 1] = { name = name, class = member.class, mapID = member.mapID, age = math.max(0, now - member.t) }
    end
    table.sort(list, function(a, b) return a.age < b.age end)
    return list
end

function MapDots:SetShare(value)
    db.share = value
end

function MapDots:SetShow(value)
    db.show = value
    self:RefreshPins()
end

function MapDots:DB()
    return db
end

local function on_message(prefix, message, channel, sender)
    if prefix ~= PREFIX or styx.IsSecret(message) or styx.IsSecret(sender) then return end
    if channel ~= "GUILD" and channel ~= "WHISPER" then return end
    local name = styx.ShortName(sender)
    if not name then return end
    if styx.IsSelf(sender) then
        MapDots.stats.recvSelf = MapDots.stats.recvSelf + 1
        return
    end
    MapDots.stats.recv = MapDots.stats.recv + 1
    local tag, mapID, x, y, class = strsplit("|", message)
    mapID, x, y = tonumber(mapID), tonumber(x), tonumber(y)
    if tag ~= "P" or not (mapID and x and y) then return end
    MapDots:Store(name, sender, mapID, x / POSITION_SCALE, y / POSITION_SCALE, class)
end

local ticker = CreateFrame("Frame")
local sinceSend, sinceRefresh = 0, 0
ticker:SetScript("OnUpdate", function(_, elapsed)
    if not db then return end
    sinceSend, sinceRefresh = sinceSend + elapsed, sinceRefresh + elapsed
    if sinceRefresh >= REFRESH_EVERY then
        sinceRefresh = 0
        MapDots:RefreshPins()
    end
    if sinceSend >= SEND_INTERVAL then
        sinceSend = 0
        MapDots:Broadcast()
    end
end)

styx:On("ADDON_LOADED", function(name)
    if name ~= ADDON_NAME then return end
    db = styx:InitDB("styx_mapdotsDB", defaults)
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    hooksecurefunc(WorldMapFrame, "OnMapChanged", function() MapDots:RefreshPins() end)
    WorldMapFrame:HookScript("OnShow", function() MapDots:RefreshPins() end)
end)
styx:On("PLAYER_LOGIN", function()
    local openMap = OpenMapAPI
    if not (openMap and openMap.RegisterCallback) then return end
    local function refresh() MapDots:RefreshPins() end
    openMap.RegisterCallback(MapDots, "OpenMap_ViewChanged", refresh)
    openMap.RegisterCallback(MapDots, "OpenMap_StitchedChanged", refresh)
end)
styx:On("CHAT_MSG_ADDON", on_message)

styx:ReplaceLegacyAddon("GuildMapDots", L["Map Dots"])

SLASH_STYXMAPDOTS1 = "/gmd"
SlashCmdList.STYXMAPDOTS = function(input)
    local command = strtrim(input or ""):lower()
    if command == "share" then
        MapDots:SetShare(not db.share)
        styx:Print(L["Sharing your position: "] .. (db.share and L["on"] or L["off"]))
    elseif command == "show" then
        MapDots:SetShow(not db.show)
        styx:Print(L["Showing guild dots: "] .. (db.show and L["on"] or L["off"]))
    elseif command == "test" then
        if MapDots:AddTestDot() then styx:Print(L["Test dot added next to you for a minute. Open the map."]) end
    else
        styx:OpenPage("mapdots")
    end
end
