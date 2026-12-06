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
        local volume = settings:Slider(L["Volume"], 0, 100, 5, function() return db.volume * 100 end,
            function(value) api.set_volume(value / 100) end,
            function(value) return FormatPercentage(value / 100, true) end,
            L["Separate from your Dialog volume: the game's Dialog channel is set to this only while a sound plays. If Dialog is turned off in the game's sound settings, sounds play at your Master volume instead."])
        styx.RegisterCallback(volume, "SOUNDBOARD_VOLUME", function() volume:Refresh() end)
        settings:Toggle(L["Volume by distance"], function() return db.distance_volume end, api.set_distance_volume,
            string.format(L["Sounds get quieter with distance, down to %s of your volume at %d yards and beyond."],
                FormatPercentage(api.far_volume, true), api.guild_range))
        settings:Dropdown(L["Distance fade"], {
            { value = "smooth", text = L["Smooth scaling"] },
            { value = "realistic", text = L["Realistic"] },
        }, function() return db.distance_curve end, function(value) db.distance_curve = value end,
            L["Smooth scaling: every yard takes off the same percentage points. Realistic: every yard sounds like the same step quieter, the way ears hear it."])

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
