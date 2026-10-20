local _, ns = ...
local styx = styx
local UI = styx.UI
local L = styx.L
local api = ns.api

styx:RegisterPage({
    module = true,
    key = "soundboard",
    title = L["Soundboard"],
    icon = "music",
    section = "Guild",
    order = 10,
    description = L["Play sounds for your group, raid or nearby guild members with /sb. Each sound comes from where its player stands."],
    build = function(page)
        local open = UI.Button(page.actions, L["Open Sound List"], "primary", function() api.toggle_frame() end, 160, 32)
        open:SetPoint("RIGHT")
        local scroll = UI.Scroll(page.body)
        scroll:SetAllPoints()
        local settings = UI.SettingsList(scroll.content)
        local db = api.db()

        settings:Header(L["Playback"])
        settings:Toggle(L["Mute"], api.is_muted, api.set_muted, L["Stops playing and sending sounds."])
        settings:Toggle(L["Volume by distance"], function() return db.distance_volume end, api.set_distance_volume,
            L["Sounds from far away are quieter. Uses your Dialog volume as the soundboard volume."])

        settings:Header(L["Guild"])
        settings:Toggle(L["Hear guild sounds"], function() return db.guild_enabled end,
            function(value) db.guild_enabled = value end,
            string.format(L["Guild members within %d yards can play sounds for you with /sbg."], api.guild_range))

        page.settings = settings
    end,
    onShow = function(page)
        page.settings:Refresh()
    end,
})

styx:ReplaceLegacyAddon("xSoundboard", L["Soundboard"])
