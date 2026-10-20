local _, ns = ...
local styx = styx
local UI = styx.UI
local C = UI.colors
local L = styx.L
local W = ns.Widgets

local CARD_HEIGHT   = 56
local CARD_GAP      = 8
local INFO_HEIGHT   = 44
local HEADER_HEIGHT = 24
local SECTION_GAP   = 22
local HINT_HEIGHT   = 76

local function create_card(parent)
    local card = UI.Panel(parent, C.panel)
    card:SetHeight(CARD_HEIGHT)
    card.icon = W.Icon(card, 30)
    card.icon:SetPoint("LEFT", 14, 0)
    card.skill = UI.Text(card, "", 14, "semibold")
    card.skill:SetPoint("RIGHT", -16, 0)
    card.name = UI.Text(card, "", 14, "medium")
    card.name:SetPoint("BOTTOMLEFT", card.icon, "RIGHT", 12, 1)
    card.status = UI.Text(card, "", 12, "regular", C.muted)
    card.status:SetPoint("TOPLEFT", card.icon, "RIGHT", 12, -3)
    card.status:SetPoint("TOPRIGHT", card, "RIGHT", -110, -3)
    return card
end

local function create_info(parent, label)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(INFO_HEIGHT)
    row.label = UI.Text(row, label, 14, "medium")
    row.label:SetPoint("LEFT", 4, 0)
    row.value = UI.Text(row, "", 13, "regular", C.muted)
    row.value:SetPoint("RIGHT", -4, 0)
    local line = row:CreateTexture(nil, "BORDER")
    line:SetColorTexture(unpack(C.border))
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    PixelUtil.SetHeight(line, 1)
    return row
end

local function create_hint(parent)
    local hint = UI.Panel(parent, C.panel)
    hint:SetHeight(HINT_HEIGHT)
    local icon = UI.Icon(hint, "info", 16, C.accent)
    icon:SetPoint("TOPLEFT", 14, -14)
    local text = UI.Text(hint, L["Only guild members who run styx can share. Open each of your profession windows once so styx can read your recipes; gathering skills have none. After that styx keeps your data up to date and shares changes on its own."], 12, "regular", C.muted)
    text:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, 0)
    text:SetPoint("TOPRIGHT", -14, -14)
    text:SetWordWrap(true)
    text:SetJustifyV("TOP")
    return hint
end

local function place(frame, region, height, gap)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", 0, -frame.y)
    region:SetPoint("TOPRIGHT", 0, -frame.y)
    frame.y = frame.y + height + (gap or 0)
end

local function sorted_professions(own)
    local list = {}
    for id, prof in pairs(own.profs) do
        list[#list + 1] = { id = id, prof = prof, name = ns.ProfessionName(id, prof.name) }
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list
end

local function fill_card(card, item)
    local prof = item.prof
    card.icon:SetTexture(ns.ProfessionIcon(item.id, prof.icon))
    card.name:SetText(item.name)
    card.skill:SetText(string.format("%d / %d", prof.skill or 0, prof.max or 0))
    if prof.recipes then
        card.status:SetText(string.format(L["%d recipes shared  ·  scanned %s"], #prof.recipes, ns.Ago(prof.scanned)))
        card.status:SetTextColor(unpack(C.muted))
    else
        card.status:SetText(L["Not scanned yet: open this profession's window once."])
        card.status:SetTextColor(unpack(C.warn))
    end
end

local function fill_lock(card, own)
    card.name:SetText(ns.LockpickingName())
    card.skill:SetText(own.lock and string.format("%d / %d", own.lock, own.lockMax or own.lock) or "")
    card.status:SetText(own.lock and L["Shared with your guild."] or L["No Lockpicking skill found on this character."])
    card.status:SetTextColor(unpack(own.lock and C.muted or C.warn))
end

local function layout_professions(frame, own)
    local content = frame.scroll.content
    local profs = sorted_professions(own)
    place(frame, frame.profHeader, HEADER_HEIGHT)
    for i, item in ipairs(profs) do
        frame.cards[i] = frame.cards[i] or create_card(content)
        frame.cards[i]:Show()
        fill_card(frame.cards[i], item)
        place(frame, frame.cards[i], CARD_HEIGHT, CARD_GAP)
    end
    for i = #profs + 1, #frame.cards do frame.cards[i]:Hide() end
    frame.noProfs:SetShown(#profs == 0)
    if #profs == 0 then place(frame, frame.noProfs, 20, CARD_GAP) end
end

local function layout_lockpicking(frame, own)
    local visible = own.lock ~= nil or own.class == "ROGUE"
    frame.lockHeader:SetShown(visible)
    frame.lockCard:SetShown(visible)
    if not visible then return end
    frame.y = frame.y + SECTION_GAP
    place(frame, frame.lockHeader, HEADER_HEIGHT)
    fill_lock(frame.lockCard, own)
    place(frame, frame.lockCard, CARD_HEIGHT, CARD_GAP)
end

local function layout_sharing(frame, own)
    frame.y = frame.y + SECTION_GAP
    place(frame, frame.shareHeader, HEADER_HEIGHT)
    frame.lastChange.value:SetText(own.rev and ns.Ago(own.rev) or L["never"])
    place(frame, frame.lastChange, INFO_HEIGHT)
    frame.lastShared.value:SetText(ns.lastShared and ns.Ago(ns.lastShared) or L["not yet"])
    place(frame, frame.lastShared, INFO_HEIGHT)
    local sharing, online = ns.Query:Sharing()
    frame.sharing.value:SetText(string.format(L["%d  ·  %d online"], sharing, online))
    place(frame, frame.sharing, INFO_HEIGHT)
    frame.y = frame.y + SECTION_GAP
    place(frame, frame.hint, HINT_HEIGHT)
end

local function refresh(frame)
    local own = ns.Own()
    frame.y = 0
    layout_professions(frame, own)
    layout_lockpicking(frame, own)
    layout_sharing(frame, own)
    frame.scroll.content:SetHeight(frame.y)
end

local function build(frame)
    frame.scroll = UI.Scroll(frame)
    frame.scroll:SetAllPoints()
    local content = frame.scroll.content
    frame.cards = {}
    frame.profHeader = W.Header(content, L["YOUR PROFESSIONS"])
    frame.noProfs = UI.Text(content, L["This character has no professions yet."], 13, "regular", C.muted)
    frame.lockHeader = W.Header(content, L["LOCKPICKING"])
    frame.lockCard = create_card(content)
    frame.lockCard.icon:SetTexture(styx.media .. "Icons\\lock.tga")
    frame.lockCard.icon:SetTexCoord(0, 1, 0, 1)
    frame.lockCard.icon:SetVertexColor(unpack(C.accent))
    frame.lockCard.icon:SetSize(22, 22)
    frame.shareHeader = W.Header(content, L["SHARING"])
    frame.lastChange = create_info(content, L["Last change to your data"])
    frame.lastShared = create_info(content, L["Last shared with the guild"])
    frame.share = UI.Button(frame.lastShared, L["Share now"], "primary", W.Share, 110, 28)
    frame.share:SetPoint("RIGHT", -4, 0)
    frame.lastShared.value:ClearAllPoints()
    frame.lastShared.value:SetPoint("RIGHT", frame.share, "LEFT", -12, 0)
    frame.sharing = create_info(content, L["Guild members sharing"])
    frame.hint = create_hint(content)
end

ns.tabs.mydata = { title = L["My Data"], build = build, refresh = refresh }
