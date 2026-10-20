local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L

local CARD_HEIGHT  = 92
local CARD_GAP     = 12
local CARD_MIN     = 260
local MEMBER_ROW   = 30

local function module_pages()
    local list = {}
    for _, def in ipairs(styx.pageList) do
        if def.module then list[#list + 1] = def end
    end
    return list
end

local function create_card(parent, def)
    local card = CreateFrame("Button", nil, parent)
    card.bg = UI.Fill(card, C.panel)
    UI.Border(card)
    local icon = UI.Icon(card, def.icon or "circle-help", 22, C.accent)
    icon:SetPoint("TOPLEFT", 16, -16)
    local title = UI.Text(card, def.title, 15, "semibold")
    title:SetPoint("LEFT", icon, "RIGHT", 10, 0)
    local description = UI.Text(card, def.description or "", 12, "regular", C.muted)
    description:SetPoint("TOPLEFT", 16, -48)
    description:SetPoint("BOTTOMRIGHT", -16, 10)
    description:SetWordWrap(true)
    description:SetJustifyV("TOP")
    card:SetScript("OnEnter", function(self) self.bg:SetColorTexture(unpack(C.panelHover)) end)
    card:SetScript("OnLeave", function(self) self.bg:SetColorTexture(unpack(C.panel)) end)
    card:SetScript("OnClick", function() styx:OpenPage(def.key) end)
    return card
end

local function layout_cards(container, cards)
    local width = container:GetWidth()
    if width <= 0 then return end
    local columns = math.max(1, math.floor((width + CARD_GAP) / (CARD_MIN + CARD_GAP)))
    local cardWidth = (width - (columns - 1) * CARD_GAP) / columns
    for i, card in ipairs(cards) do
        local column, row = (i - 1) % columns, math.floor((i - 1) / columns)
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", column * (cardWidth + CARD_GAP), -row * (CARD_HEIGHT + CARD_GAP))
        card:SetSize(cardWidth, CARD_HEIGHT)
    end
    local rows = math.max(1, math.ceil(#cards / columns))
    container:SetHeight(rows * CARD_HEIGHT + (rows - 1) * CARD_GAP)
end

local function create_member_row(list)
    local row = CreateFrame("Frame", nil, list)
    row.bg = UI.Fill(row, { 1, 1, 1, 0.02 })
    row.icon = UI.ClassIcon(row, nil, 18)
    row.icon:SetPoint("LEFT", 8, 0)
    row.status = UI.Circle(row, 7)
    row.status:SetPoint("LEFT", row.icon, "RIGHT", 10, 0)
    row.name = UI.Text(row, "", 13, "medium")
    row.name:SetPoint("LEFT", row.status, "RIGHT", 8, 0)
    row.spec = UI.Text(row, "", 12, "regular", C.muted)
    row.spec:SetPoint("LEFT", 220, 0)
    row.version = UI.Text(row, "", 12, "regular", C.muted)
    row.version:SetPoint("LEFT", 400, 0)
    return row
end

local function update_member_row(row, user, index)
    row.bg:SetShown(index % 2 == 0)
    UI.SetClassIcon(row.icon, user.class)
    row.status:SetVertexColor(unpack(user.online and C.good or C.faint))
    row.name:SetText(styx.ColoredName(user.name, user.class))
    row.spec:SetText((user.level and (L["Level"] .. " " .. user.level) or "") .. (user.specName and ("  ·  " .. user.specName) or ""))
    row.version:SetText(user.version and ("styx " .. styx.VersionText(user.version)) or "")
end

local function styx_users()
    local list, online = {}, 0
    for name, info in pairs(styx.Guild.users) do
        local member = styx.Guild:Get(name)
        local isOnline = member and member.online or false
        if isOnline then online = online + 1 end
        list[#list + 1] = {
            name = name, class = info.class, level = info.level, specName = info.specName,
            version = info.v, online = isOnline,
        }
    end
    table.sort(list, function(a, b)
        if a.online ~= b.online then return a.online end
        return a.name < b.name
    end)
    return list, online
end

styx:RegisterPage({
    key = "home",
    title = L["Home"],
    icon = "house",
    order = 0,
    description = L["Everything styx in one window. Installed modules show up on the left."],
    build = function(page)
        local body = page.body
        local modulesHeader = UI.Text(body, L["MODULES"], 11, "semibold", C.accent)
        modulesHeader:SetPoint("TOPLEFT", 4, 0)
        local cards = CreateFrame("Frame", nil, body)
        cards:SetPoint("TOPLEFT", 0, -24)
        cards:SetPoint("TOPRIGHT", 0, -24)
        cards:SetHeight(CARD_HEIGHT)
        page.cards = {}
        for _, def in ipairs(module_pages()) do page.cards[#page.cards + 1] = create_card(cards, def) end
        local empty = UI.Message(cards, L["No modules installed yet."], 4)
        empty:SetShown(#page.cards == 0)
        cards:SetScript("OnSizeChanged", function(self) layout_cards(self, page.cards) end)
        page.cardArea = cards
        function page:LayoutCards()
            layout_cards(self.cardArea, self.cards)
            C_Timer.After(0, function() layout_cards(self.cardArea, self.cards) end)
        end
        page:LayoutCards()

        local usersHeader = UI.Text(body, L["IN YOUR GUILD"], 11, "semibold", C.accent)
        usersHeader:SetPoint("TOPLEFT", cards, "BOTTOMLEFT", 4, -28)
        page.summary = UI.Text(body, "", 12, "regular", C.muted)
        page.summary:SetPoint("LEFT", usersHeader, "RIGHT", 12, 0)
        local panel = UI.Panel(body, C.panel)
        panel:SetPoint("TOPLEFT", cards, "BOTTOMLEFT", 0, -50)
        panel:SetPoint("BOTTOMRIGHT")
        page.users = UI.List(panel, MEMBER_ROW, create_member_row, update_member_row)
        page.users:SetPoint("TOPLEFT", 1, -1)
        page.users:SetPoint("BOTTOMRIGHT", -1, 1)

        function page:RefreshUsers()
            local users, online = styx_users()
            self.summary:SetText(string.format(L["%d members use styx, %d online"], #users, online))
            self.users:SetData(users)
        end
        styx.RegisterCallback(page, "USERS_CHANGED", function() page:RefreshUsers() end)
        styx.RegisterCallback(page, "GUILD_ROSTER", function() page:RefreshUsers() end)
    end,
    onShow = function(page)
        page:LayoutCards()
        page:RefreshUsers()
    end,
})
