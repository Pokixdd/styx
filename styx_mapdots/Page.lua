local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local MapDots = ns.MapDots

local ROW_HEIGHT    = 30
local LIST_REFRESH  = 1

local function map_name(mapID)
    local info = mapID and C_Map.GetMapInfo(mapID)
    return info and info.name or ""
end

local function create_row(list)
    local row = CreateFrame("Frame", nil, list)
    row.bg = UI.Fill(row, { 1, 1, 1, 0.02 })
    row.icon = UI.ClassIcon(row, nil, 18)
    row.icon:SetPoint("LEFT", 8, 0)
    row.name = UI.Text(row, "", 13, "medium")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
    row.zone = UI.Text(row, "", 12, "regular", C.muted)
    row.zone:SetPoint("LEFT", 200, 0)
    row.age = UI.Text(row, "", 12, "regular", C.faint)
    row.age:SetPoint("RIGHT", -12, 0)
    return row
end

local function update_row(row, member, index)
    row.bg:SetShown(index % 2 == 0)
    UI.SetClassIcon(row.icon, member.class)
    row.name:SetText(styx.ColoredName(member.name, member.class))
    row.zone:SetText(map_name(member.mapID))
    row.age:SetText(string.format(L["%ds ago"], member.age))
end

styx:RegisterPage({
    module = true,
    key = "mapdots",
    title = L["Map Dots"],
    icon = "map-pinned",
    section = "Guild",
    order = 20,
    description = L["Share your position with the guild and see guild members as class-colored dots on the world map."],
    build = function(page)
        local db = MapDots:DB()
        local top = CreateFrame("Frame", nil, page.body)
        top:SetPoint("TOPLEFT")
        top:SetPoint("TOPRIGHT")
        local settings = UI.SettingsList(top)
        settings:Toggle(L["Share my position"], function() return db.share end, function(value) MapDots:SetShare(value) end,
            L["Guild members with styx Map Dots or GuildMapDots see you on their map."])
        settings:Toggle(L["Show guild dots"], function() return db.show end, function(value) MapDots:SetShow(value) end,
            L["Party and raid members are left out, the game already shows them."])
        settings:Slider(L["Dot size"], 8, 24, 1, function() return db.dotSize end, function(value)
            db.dotSize = value
            MapDots:RefreshPins()
        end)
        page.settings = settings

        local header = UI.Text(page.body, L["ON THE MAP"], 11, "semibold", C.accent)
        header:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 4, -24)
        page.count = UI.Text(page.body, "", 12, "regular", C.muted)
        page.count:SetPoint("LEFT", header, "RIGHT", 12, 0)
        local panel = UI.Panel(page.body, C.panel)
        panel:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -46)
        panel:SetPoint("BOTTOMRIGHT")
        page.list = UI.List(panel, ROW_HEIGHT, create_row, update_row)
        page.list:SetPoint("TOPLEFT", 1, -1)
        page.list:SetPoint("BOTTOMRIGHT", -1, 1)
        page.empty = UI.Message(panel, L["Nobody on the map right now."])

        function page:RefreshList()
            local members = MapDots:List()
            self.list:SetData(members)
            self.count:SetText(string.format(L["%d guild members"], #members))
            self.empty:SetShown(#members == 0)
        end
        local elapsed = 0
        page:SetScript("OnUpdate", function(self, delta)
            elapsed = elapsed + delta
            if elapsed < LIST_REFRESH then return end
            elapsed = 0
            self:RefreshList()
        end)
    end,
    onShow = function(page)
        page.settings:Refresh()
        page:RefreshList()
    end,
})
