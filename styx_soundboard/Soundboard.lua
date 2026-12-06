--[[
    styx Soundboard - WoW: Forever (Interface 16001) / Mainline-API
    ------------------------------------------------------------
    /sb <sound>        Gruppe/Raid/Instanz -> alle in der Gruppe hoeren es.
                       Solo + in einer Gilde -> Gilde mit Reichweitenpruefung.
    /sbg <sound>       Immer ueber die Gilde, nur Gildenmitglieder in der Naehe hoeren es.
    Gildenchat "!sb <sound>"  Wie /sbg (der Client des Absenders sendet die Position mit).
    /sb help           Alle Befehle
]]

local ADDON_NAME, name_space = ...
local sound_dict = name_space.sound_dict

local addon_message_prefix = "SOUNDBOARD"
local GUILD_PROTO          = "G1"      -- Format: G1|sound|instanceID|x|y  (Gilde, mit Reichweite)
local GROUP_PROTO          = "P1"      -- Format: P1|sound|instanceID|x|y  (Gruppe/Raid, ohne Reichweite)
local GUILD_CHAT_TRIGGER   = "!sb"     -- Gildenchat-Befehl
local GUILD_RANGE          = 100       -- Yards, fest

local player_cooldown  = {}
local sound_cooldown   = {}
local own_sent_at      = nil
local own_chat_type    = nil
local muted            = false
local statusBar        = nil
local mainFrame        = nil
local db               = nil
local stop_sounds      -- forward (Lautstaerke-Abschnitt)
local run_diagnose     -- forward (/sb test)
local run_direction_test
local chat_choice

local issecret = issecretvalue or function() return false end

----------------------------UTIL----------------------------

local debug = false
local function dbg_print(msg)
    if debug then print("|cff88ccff[SB-Debug]|r " .. tostring(msg)) end
end

local function sb_print(msg)
    print("|cffffcc00[Soundboard]|r " .. tostring(msg))
end

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function normalize_query(text)
    return (trim((text or ""):lower()):gsub("%s+", "-"))
end

local function short_name(full)
    if not full or issecret(full) then return nil end
    if Ambiguate then return Ambiguate(full, "none") end
    return (full:match("^([^%-]+)")) or full
end

local function is_self(sender)
    local me = styx.PlayerName()
    local s = short_name(sender)
    return s ~= nil and (s == me or sender == me)
end

-- Spielerposition in Welt-Koordinaten (Yards). Liefert nil in Instanzen
-- (dort sperrt Blizzard die Position) oder wenn der Wert "secret" ist.
local function get_player_position()
    if not UnitPosition then return nil end
    local ok, y, x, _, instanceID = pcall(UnitPosition, "player")
    if not ok or y == nil or x == nil then return nil end
    if issecret(y) or issecret(x) or issecret(instanceID) then return nil end
    return x, y, instanceID
end

local function get_instance_id()
    local id = select(8, GetInstanceInfo())
    if id == nil or issecret(id) then return -1 end
    return id
end

local function is_group_member(sender)
    local s = short_name(sender)
    if not s then return false end
    return (UnitInParty and UnitInParty(s)) or (UnitInRaid and UnitInRaid(s) ~= nil) or false
end

local function get_cvar(name)
    if C_CVar and C_CVar.GetCVar then return C_CVar.GetCVar(name) end
    return GetCVar(name)
end

local function set_cvar(name, value)
    local f = (C_CVar and C_CVar.SetCVar) or SetCVar
    return pcall(f, name, tostring(value))
end

----------------------------DB (ohne Ace, kompatibel zum alten AceDB-Format)----------------------------
local defaults = {
    coloring = false,
    muted = false,
    guild_enabled = true,  -- Gilden-Sounds empfangen
    distance_volume = true, -- Lautstaerke abhaengig von der Entfernung
    distance_curve = "realistic", -- "realistic" (gleiche dB-Schritte) oder "smooth" (gleiche Prozentpunkte)
    position = { point = "CENTER", relativeTo = "UIParent", relativePoint = "CENTER", xOffset = 0, yOffset = 0 },
    size = { height = 460, width = 340 },
    favourites = {}
}

local function apply_defaults(target, source)
    for k, v in pairs(source) do
        if type(v) == "table" then
            if type(target[k]) ~= "table" then target[k] = {} end
            apply_defaults(target[k], v)
        elseif target[k] == nil then
            target[k] = v
        end
    end
end

local MIGRATED_KEYS = { "favourites", "coloring", "muted", "guild_enabled", "distance_volume", "position", "size" }

local function init_db()
    styx_soundboardDB = styx_soundboardDB or {}
    styx_soundboardDB.global = styx_soundboardDB.global or {}
    apply_defaults(styx_soundboardDB.global, defaults)
    db = styx_soundboardDB.global
    db.guild_range, db.settings_version = nil, nil
    muted = db.muted
end

-- Einmalig: Einstellungen und Favoriten aus dem alten xSoundboard (SoundboardDB) uebernehmen.
local function migrate_xsoundboard()
    local old = type(SoundboardDB) == "table" and SoundboardDB.global
    if db.migrated_xsoundboard or type(old) ~= "table" then return end
    for _, key in ipairs(MIGRATED_KEYS) do
        if old[key] ~= nil then db[key] = type(old[key]) == "table" and CopyTable(old[key]) or old[key] end
    end
    db.migrated_xsoundboard = true
    muted = db.muted
end

----------------------------SEND----------------------------
local function get_cooldown(chat_type)
    if debug then return 0 end
    if chat_type == "RAID" then
        return 30
    elseif chat_type == "WHISPER" then
        return 0
    end
    return 7.5
end

local function send_addon_message(msg, chat_type, target)
    local ok, res = pcall(C_ChatInfo.SendAddonMessage, addon_message_prefix, msg, chat_type, target)
    if not ok then
        sb_print("Senden fehlgeschlagen: " .. tostring(res))
        return false
    end
    -- Mainline liefert ein Enum (0 = Success), aeltere Clients true/false
    if res == false or (type(res) == "number" and res ~= 0) then
        sb_print("Senden gerade nicht moeglich (Code " .. tostring(res) ..
            "). In Instanzen/Kampf blockiert Blizzard Addon-Nachrichten zeitweise.")
        return false
    end
    return true
end

local function set_own_cooldown(chat_type)
    own_sent_at, own_chat_type = GetTime(), chat_type
end

local function send_chat_type()
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid() then return "RAID" end
    if IsInGroup(LE_PARTY_CATEGORY_HOME) then return "PARTY" end
    if IsInGuild() then return "GUILD" end
    return "WHISPER"
end

local function own_remaining()
    if not own_sent_at then return 0, 0 end
    local total = get_cooldown(own_chat_type)
    return math.max(0, total - (GetTime() - own_sent_at)), total
end

local function sound_remaining(key, cooldown)
    local start = sound_cooldown[key]
    if not start then return 0 end
    return math.max(0, cooldown - (GetTime() - start))
end

local function cooldown_blocked(key, chat_type)
    local own = own_remaining()
    local left = sound_remaining(key, get_cooldown(chat_type))
    if own > 0 then
        sb_print(string.format("Noch %d s Cooldown.", math.ceil(own)))
    elseif left > 0 then
        sb_print(string.format("'%s' ist noch %d s auf Cooldown.", key, math.ceil(left)))
    end
    return own > 0 or left > 0
end

local sound_keys = {}
for key in pairs(sound_dict) do sound_keys[#sound_keys + 1] = key end
table.sort(sound_keys)

local function sound_matches(key, query)
    return query == "" or key:find(query, 1, true) ~= nil or (sound_dict[key].group or ""):find(query, 1, true) ~= nil
end

-- Treffer nach Rang: exakt, Namensanfang, Wortanfang, irgendwo im Namen, Gruppe.
local function find_sounds(query, limit)
    local ranks = { {}, {}, {}, {}, {} }
    for _, key in ipairs(sound_keys) do
        local rank = (key == query and 1) or (key:sub(1, #query) == query and 2)
            or (("-" .. key):find("-" .. query, 1, true) and 3) or (key:find(query, 1, true) and 4)
            or ((sound_dict[key].group or ""):find(query, 1, true) and 5)
        if rank then table.insert(ranks[rank], key) end
    end
    local result = {}
    for _, list in ipairs(ranks) do
        for _, key in ipairs(list) do
            if #result == limit then return result end
            result[#result + 1] = key
        end
    end
    return result
end

local function normalize_sound(sound)
    local query = normalize_query(sound)
    local best = query ~= "" and find_sounds(query, 1)[1]
    if best then return best end
    return nil, query
end

-- Nachricht mit eigener Position (in Instanzen ohne Koordinaten)
local function build_payload(proto, key)
    local x, y, instanceID = get_player_position()
    if x then
        return string.format("%s|%s|%d|%.1f|%.1f", proto, key, instanceID or -1, x, y)
    end
    return string.format("%s|%s|%d||", proto, key, get_instance_id())
end

-- Gilde + Reichweite
local function send_guild(sound)
    if muted then dbg_print("muted, sende nicht"); return end
    local key, raw = normalize_sound(sound)
    if not key then sb_print("Unbekannter Sound: '" .. tostring(raw) .. "'"); return end
    if not IsInGuild() then sb_print("Du bist in keiner Gilde."); return end
    if cooldown_blocked(key, "GUILD") then return end

    local payload = build_payload(GUILD_PROTO, key)
    dbg_print("sende " .. payload .. " in GUILD")
    if send_addon_message(payload, "GUILD") then set_own_cooldown("GUILD") end
end

-- Standard: Gruppe/Raid/Instanz, solo -> Gilde (Reichweite) oder nur fuer dich
local function send_default(sound)
    if muted then dbg_print("muted, sende nicht"); return end
    local key, raw = normalize_sound(sound)
    if not key then sb_print("Unbekannter Sound: '" .. tostring(raw) .. "' (Liste: /sb show)"); return end

    local chat_type = send_chat_type()
    if chat_type == "GUILD" then return send_guild(key) end
    if cooldown_blocked(key, chat_type) then return end

    dbg_print("sende " .. key .. " in " .. chat_type)
    local sent
    if chat_type == "WHISPER" then
        sent = send_addon_message(key, chat_type, styx.PlayerName())
    else
        -- Gruppe/Raid: mit Position, damit die Lautstaerke nach Entfernung abgestuft wird
        sent = send_addon_message(build_payload(GROUP_PROTO, key), chat_type)
    end
    if sent then set_own_cooldown(chat_type) end
end

----------------------------SLASH----------------------------
local function toggle_frame()
    if not mainFrame then return end
    if mainFrame:IsShown() then mainFrame:Hide() else mainFrame:Show() end
end

local function print_help()
    sb_print("Befehle:")
    print("  /sb <sound> - Sound abspielen (Gruppe/Raid; solo: Gilde in Reichweite)")
    print("  /sbg <sound> - Sound an Gildenmitglieder in der Naehe")
    print("  Gildenchat: " .. GUILD_CHAT_TRIGGER .. " <sound> - wie /sbg")
    print("  /sb show | reset | resetfav | mute | unmute")
    print("  /sb guild on|off - Gilden-Sounds empfangen (aktuell: " .. (db.guild_enabled and "an" or "aus") .. ")")
    print("  /sb volume on|off - Lautstaerke nach Entfernung (aktuell: " .. (db.distance_volume and "an" or "aus") .. ")")
    print("  /sb 3d [sound] - Sound einmal im Kreis um dich herum abspielen (Richtungstest)")
    print("  Im Chat reicht ein Teil des Namens: Vorschlaege erscheinen, Tab waehlt, Enter spielt.")
    print("  /sb test [sound] - Diagnose + Sound lokal mit 20 % abspielen")
    print("  /sb pos | debug - Position anzeigen / Debug-Ausgaben umschalten")
end

local updateMuteButtons -- wird im UI gesetzt
local refresh_favourites

local function set_muted(value)
    muted, db.muted = value, value
    if value then stop_sounds() end
    if updateMuteButtons then updateMuteButtons() end
end

local function set_volume(value)
    db.volume = value
    styx.callbacks:Fire("SOUNDBOARD_VOLUME")
end

SLASH_SB1 = "/sb"
SLASH_SB2 = "/soundboard"
SlashCmdList["SB"] = function(input)
    input = trim(input or "")
    local cmd, rest = input:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "help" then
        print_help()
    elseif cmd == "show" then
        toggle_frame()
    elseif cmd == "reset" then
        if mainFrame then
            mainFrame:SetSize(defaults.size.width, defaults.size.height)
            mainFrame:ClearAllPoints()
            mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        end
    elseif cmd == "resetfav" then
        wipe(db.favourites)
        if refresh_favourites then refresh_favourites() end
        sb_print("Favoriten zurueckgesetzt.")
    elseif cmd == "mute" then
        set_muted(true)
        sb_print("Stumm.")
    elseif cmd == "unmute" then
        set_muted(false)
        sb_print("Ton an.")
    elseif cmd == "guild" then
        local v = rest:lower()
        if v == "on" then db.guild_enabled = true
        elseif v == "off" then db.guild_enabled = false
        else db.guild_enabled = not db.guild_enabled end
        sb_print("Gilden-Sounds empfangen: " .. (db.guild_enabled and "an" or "aus"))
    elseif cmd == "g" or cmd == "guild-send" then
        send_guild(rest)
    elseif cmd == "volume" or cmd == "vol" then
        local v = rest:lower()
        if v == "on" then db.distance_volume = true
        elseif v == "off" then db.distance_volume = false
        else db.distance_volume = not db.distance_volume end
        sb_print("Lautstaerke nach Entfernung: " .. (db.distance_volume and "an" or "aus"))
    elseif cmd == "3d" then
        run_direction_test((rest:gsub("^[Tt][Ee][Ss][Tt]%s*", "")))
    elseif cmd == "test" then
        run_diagnose(rest)
    elseif cmd == "pos" then
        local x, y, inst = get_player_position()
        if x then
            sb_print(string.format("Position: x=%.1f y=%.1f instanceID=%s", x, y, tostring(inst)))
        else
            sb_print("Keine Position verfuegbar (Instanz oder gesperrt). instanceID=" .. tostring(get_instance_id()))
        end
    elseif cmd == "debug" then
        debug = not debug
        sb_print("Debug: " .. (debug and "an" or "aus"))
    else
        send_default(chat_choice(input) or input)
    end
end

SLASH_SBG1 = "/sbg"
SlashCmdList["SBG"] = function(input) send_guild(chat_choice(input) or input) end

_G["soundboard_call"] = SlashCmdList["SB"]

----------------------------QUEUE----------------------------
local List = {}
function List.new() return { first = 0, last = -1 } end
function List.pushright(list, value)
    local last = list.last + 1
    list.last = last
    list[last] = value
end
function List.popleft(list)
    local first = list.first
    if first > list.last then return nil end
    local value = list[first]
    list[first] = nil
    list.first = first + 1
    return value
end
local sound_queue = List.new()

----------------------------RICHTUNG (3D)----------------------------
-- Varianten aus tools/make_3d_sounds.py: sounds\3d\<name>_<n>.ogg, n = 1..8 ->
-- (n-1)*45 Grad gegen den Uhrzeigersinn von vorne. Winkel hier ebenso: Bogenmass, links = positiv.
local DIRECTIONS         = 8
local SECTOR             = 2 * math.pi / DIRECTIONS
local MIN_DIR_DIST       = 3
local FOV_ASPECT         = 4 / 3
local FOV_CVAR           = "cameraFov"
local FRIEND_PLATES_CVAR = "nameplateShowFriendlyPlayers"
local DIRECTION_NAMES    = {
    "vorne", "vorne links", "links", "hinten links", "hinten", "hinten rechts", "rechts", "vorne rechts",
}

local function variant_path(path, n)
    return (path:gsub("([^\\]+)%.ogg$", "3d\\%1_" .. n .. ".ogg"))
end

local function play_file(path, variant, channel)
    if variant then
        local will_play, handle = PlaySoundFile(variant_path(path, variant), channel)
        if will_play then return will_play, handle end
    end
    return PlaySoundFile(path, channel)
end

local function sound_source(sender, inst, sx, sy)
    if is_self(sender) then return nil end
    return { name = sender, inst = tonumber(inst), x = tonumber(sx), y = tonumber(sy) }
end

local function find_nameplate(sender)
    local name = short_name(sender)
    if not name or not (C_NamePlate and C_NamePlate.GetNamePlates) then return nil end
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
        local unit = plate.namePlateUnitToken
        if unit and UnitIsPlayer(unit) and short_name(GetUnitName(unit, true)) == name then
            return plate, unit
        end
    end
end

-- Winkel zur Kamera aus der Bildschirmposition der Namensplakette; cameraFov gilt fuer ein 4:3-Bild.
local function nameplate_angle(sender)
    local plate, unit = find_nameplate(sender)
    if not plate then return nil end
    local mgr = C_NamePlateManager
    if mgr and mgr.IsNamePlateUnitBehindCamera and mgr.IsNamePlateUnitBehindCamera(unit) then return nil end
    local px, cx = plate:GetCenter(), WorldFrame:GetCenter()
    if not px or not cx then return nil end
    local scale = WorldFrame:GetEffectiveScale()
    local fov = math.rad(tonumber(get_cvar(FOV_CVAR)) or tonumber(C_CVar.GetCVarDefault(FOV_CVAR)))
    local focal = WorldFrame:GetHeight() * scale * FOV_ASPECT / 2 / math.tan(fov / 2)
    return -math.atan((px * plate:GetEffectiveScale() - cx * scale) / focal)
end

local function facing_angle(src)
    local myX, myY, myInstance = get_player_position()
    local facing = GetPlayerFacing and GetPlayerFacing()
    if not myX or src.inst ~= myInstance or not facing or issecret(facing) then return nil end
    return math.atan2(src.x - myX, src.y - myY) - facing
end

local function distance_to(src)
    if not (src and src.x and src.y) then return nil end
    local myX, myY, myInstance = get_player_position()
    if not myX or src.inst ~= myInstance then return nil end
    return math.sqrt((src.x - myX) ^ 2 + (src.y - myY) ^ 2)
end

local function pick_variant(src)
    if not (src and src.x and src.y) then return nil end
    local dist = distance_to(src)
    if dist and dist < MIN_DIR_DIST then return nil end
    local method, ok, angle = "Kamera", pcall(nameplate_angle, src.name)
    if not ok or not angle then method, angle = "Blickrichtung", facing_angle(src) end
    if not angle then return nil end
    local n = math.floor(angle % (2 * math.pi) / SECTOR + 0.5) % DIRECTIONS + 1
    dbg_print("Richtung (" .. method .. "): " .. DIRECTION_NAMES[n])
    return n
end

run_direction_test = function(rest)
    local key, raw = normalize_sound(rest ~= "" and rest or "pyro")
    if not key then sb_print("Unbekannter Sound: '" .. tostring(raw) .. "'"); return end
    sb_print("Spiele '" .. key .. "' einmal im Kreis: " .. table.concat(DIRECTION_NAMES, ", "))
    for n = 1, DIRECTIONS do
        List.pushright(sound_queue, { sound = key, volume = 1, variant = n })
    end
end

----------------------------LAUTSTAERKE----------------------------
-- Alle Sounds laufen ueber den Kanal "Dialog". Solange einer laeuft, steht die Dialog-Lautstaerke auf der
-- Soundboard-Lautstaerke (mit "Lautstaerke nach Entfernung" abgestuft und live nachgefuehrt), danach kommt
-- der eigene Wert zurueck. Der wird nur gemerkt, wenn gerade nichts uebersteuert ist, und liegt in der DB,
-- damit Logout bzw. der naechste Login ihn zuruecksetzen. Aendert der Spieler Dialog selbst, gilt sein Wert.
-- Ist "Dialog" deaktiviert -> Master, ungeregelt.
-- Abstufung von 0 Yards (100 %) bis 100+ Yards (1 % der Soundboard-Lautstaerke), waehlbar:
--   realistic: pro Yard derselbe Faktor (gleiche dB-Schritte, so hoert das Ohr) 20 = 40 %, 40 = 16 %, 60 = 6 %, 80 = 2.5 %
--   smooth:    pro Yard dieselben Prozentpunkte                                 20 = 80 %, 40 = 60 %, 60 = 41 %, 80 = 21 %
local VOL_MIN_DIST = GUILD_RANGE
local VOL_NEAR, VOL_MIN = 1, 0.01
local VOLUME_CVAR, ENABLE_CVAR, SOUND_CHANNEL = "Sound_DialogVolume", "Sound_EnableDialog", "Dialog"
local VOLUME_TOLERANCE = 0.01 -- relativ: 1 % Abweichung ist unhoerbar, auch bei sehr leisen Werten
local END_SLACK        = 1.2 -- die Dauer in sounds.lua ist abgerundet, die echte Laenge bis zu 1 s laenger
local HANDLE_SLACK     = 3   -- Notbremse, falls IsPlaying nie false meldet
local LIVE_INTERVAL    = 0.2
local IsPlaying = C_Sound and C_Sound.IsPlaying

local playing = {} -- laufende Soundboard-Sounds: { handle, started, duration, seen }
local live_src, live_factor, live_next = nil, 1, 0
local volume_warned = false

local function volume_for_distance(dist)
    if not dist then return VOL_NEAR end
    local t = math.min(dist / VOL_MIN_DIST, 1)
    if db.distance_curve == "smooth" then return VOL_NEAR + (VOL_MIN - VOL_NEAR) * t end
    return VOL_NEAR * (VOL_MIN / VOL_NEAR) ^ t
end

local function dialog_volume()
    return tonumber(get_cvar(VOLUME_CVAR))
end

local function changed_by_user()
    local now, applied = dialog_volume(), db.applied_dialog_volume
    return applied ~= nil and now ~= nil and math.abs(now - applied) > applied * VOLUME_TOLERANCE
end

local function restore_volume()
    if not (db and db.saved_dialog_volume) then return end
    if not changed_by_user() then
        set_cvar(VOLUME_CVAR, db.saved_dialog_volume)
        dbg_print("Dialog-Lautstaerke zurueckgesetzt auf " .. tostring(db.saved_dialog_volume))
    end
    db.saved_dialog_volume, db.applied_dialog_volume = nil, nil
end

local function target_volume()
    if not db.distance_volume then return db.volume end
    local dist = distance_to(live_src)
    return db.volume * (dist and volume_for_distance(dist) or live_factor)
end

local function apply_volume(target)
    local now = dialog_volume()
    if now and math.abs(now - target) > target * VOLUME_TOLERANCE then
        set_cvar(VOLUME_CVAR, string.format("%.5f", target))
        now = dialog_volume()
        dbg_print(string.format("Dialog-Lautstaerke %.4f (gelesen %s)", target, tostring(now)))
        if not volume_warned and (not now or math.abs(now - target) > target * VOLUME_TOLERANCE) then
            volume_warned = true
            sb_print("Hinweis: Die Dialog-Lautstaerke liess sich nicht aendern (Soll " ..
                string.format("%.4f", target) .. ", Ist " .. tostring(now) .. "). Sound laeuft mit deiner Dialog-Lautstaerke.")
        end
    end
    db.applied_dialog_volume = now
end

local function begin_override(factor, src)
    if db.saved_dialog_volume == nil or changed_by_user() then
        db.saved_dialog_volume, db.applied_dialog_volume = dialog_volume(), nil
    end
    if db.saved_dialog_volume == nil then return end
    live_src, live_factor = src, factor
    apply_volume(target_volume())
end

-- Ende per Sound-Handle, aber nur, wenn es vorher schon "spielt" gemeldet hat; sonst nach der Dauer.
local function sound_finished(sound, now)
    if sound.handle and IsPlaying then
        if IsPlaying(sound.handle) then
            sound.seen = true
        elseif sound.seen then
            return true
        end
    end
    return now >= sound.started + sound.duration + (sound.seen and HANDLE_SLACK or END_SLACK)
end

local function check_playing()
    local now = GetTime()
    for i = #playing, 1, -1 do
        if sound_finished(playing[i], now) then table.remove(playing, i) end
    end
    if #playing == 0 then restore_volume() end
end

-- Der Timer setzt auch dann zurueck, wenn OnUpdate ausfaellt.
local function track(handle, duration)
    local sound = { handle = handle, started = GetTime(), duration = duration or 2 }
    playing[#playing + 1] = sound
    C_Timer.After(sound.duration + ((handle and IsPlaying) and HANDLE_SLACK or END_SLACK), check_playing)
end

stop_sounds = function()
    for _, sound in ipairs(playing) do
        if sound.handle then StopSound(sound.handle) end
    end
    wipe(playing)
    restore_volume()
end

-- Spielt einen Sound mit Lautstaerke-Faktor 0..1 (Entfernung) ab.
local function play_with_volume(path, factor, duration, variant, src)
    if db.volume <= 0 then return end
    -- "Dialog" deaktiviert -> Fallback auf Master (ungeregelt), sonst hoert man nichts
    local channel = get_cvar(ENABLE_CVAR) == "0" and "Master" or SOUND_CHANNEL
    if channel == SOUND_CHANNEL then begin_override(factor, src) end
    local ok, will_play, handle = pcall(play_file, path, variant, channel)
    if ok and will_play then track(handle, duration) end
    check_playing()
    if not ok then geterrorhandler()(will_play) end
end

local function update_volume()
    if not db or GetTime() < live_next then return end
    live_next = GetTime() + LIVE_INTERVAL
    check_playing()
    if db.saved_dialog_volume == nil then return end
    if changed_by_user() then
        dbg_print("Dialog-Lautstaerke von Hand geaendert, bleibt so")
        db.saved_dialog_volume, db.applied_dialog_volume = nil, nil
        return
    end
    apply_volume(target_volume())
end

run_diagnose = function(rest)
    local x, y, inst = get_player_position()
    sb_print("Diagnose:")
    local meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    print("  Version: " .. tostring(meta and meta(ADDON_NAME, "Version") or "?"))
    print("  Position: " .. (x and string.format("x=%.1f y=%.1f instanceID=%s", x, y, tostring(inst)) or "NICHT verfuegbar -> keine Abstufung moeglich"))
    print("  Gruppe: " .. (IsInGroup() and "ja (/sb geht an die Gruppe)" or "nein (/sb geht an die Gilde)"))
    print("  Dialog aktiviert: " .. tostring(get_cvar(ENABLE_CVAR)) .. ", Dialog-Lautstaerke: " .. tostring(get_cvar(VOLUME_CVAR)) ..
        ", Soundboard-Lautstaerke: " .. FormatPercentage(db.volume, true))
    print("  Lautstaerke nach Entfernung: " .. (db.distance_volume and "an" or "aus") .. ", Reichweite: " .. GUILD_RANGE)
    local facing = GetPlayerFacing and GetPlayerFacing()
    print("  Richtung: Blickrichtung " ..
        ((facing and not issecret(facing)) and string.format("%.2f", facing) or "NICHT verfuegbar") ..
        ", Namensplaketten freundlicher Spieler: " .. (get_cvar(FRIEND_PLATES_CVAR) == "1" and "an" or "aus (nur Blickrichtung)"))
    local key = normalize_sound(rest ~= "" and rest or "pyro")
    if key then
        print("  Spiele '" .. key .. "' lokal mit 10 % ab - muss deutlich leiser sein als normal.")
        List.pushright(sound_queue, { sound = key, volume = 0.1 })
    end
end

----------------------------RECEIVE----------------------------
local function is_on_cooldown(key, list, cooldown)
    if list[key] == nil then return false end
    return GetTime() - list[key] < cooldown
end

-- Darf ein Gilden-Sound bei mir abgespielt werden?
-- Rueckgabe: in_range, distanz (nil = unbekannt -> volle Lautstaerke)
local function guild_sound_in_range(sender, instanceID, x, y)
    if is_self(sender) then return true, 0 end
    if not db.guild_enabled then return false end

    local myX, myY, myInstance = get_player_position()
    if x and y and myX then
        if instanceID ~= myInstance then
            dbg_print("andere Zone/Kontinent")
            return false
        end
        local dist = math.sqrt((x - myX) ^ 2 + (y - myY) ^ 2)
        dbg_print(string.format("Distanz zu %s: %.1f Yards (max %d)", tostring(sender), dist, GUILD_RANGE))
        return dist <= GUILD_RANGE, dist
    end

    -- Fallback (Instanz, keine Koordinaten): gleiche Instanz UND in meiner Gruppe
    if instanceID ~= nil and instanceID == get_instance_id() and is_group_member(sender) then
        dbg_print("Fallback: gleiche Instanz + Gruppe")
        return true
    end
    return false
end

local function enqueue(sound, sender, chat_type, volume, src)
    local cooldown = get_cooldown(chat_type)
    if is_on_cooldown(sender, player_cooldown, cooldown) then dbg_print("Absender auf Cooldown"); return end
    if is_on_cooldown(sound, sound_cooldown, cooldown) then dbg_print("Sound auf Cooldown"); return end

    player_cooldown[sender] = GetTime()
    sound_cooldown[sound] = GetTime()
    dbg_print("Queue: " .. sound)
    List.pushright(sound_queue, { sound = sound, volume = volume or 1, src = src })
end

local function on_addon_message(prefix, message, chat_type, sender)
    if prefix ~= addon_message_prefix then return end
    if issecret(message) or issecret(sender) or issecret(chat_type) then return end
    dbg_print("empfangen '" .. message .. "' von " .. sender .. " (" .. chat_type .. ")")

    local proto, sound, inst, sx, sy = strsplit("|", message)
    if proto == GUILD_PROTO then
        sound = sound and sound:lower()
        if not sound or not sound_dict[sound] then return end
        local in_range, dist = guild_sound_in_range(sender, tonumber(inst), tonumber(sx), tonumber(sy))
        if not in_range then
            dbg_print("ausser Reichweite: " .. sound)
            return
        end
        local src = sound_source(sender, inst, sx, sy)
        -- eigenen Namen fuer die Cooldown-Leiste normalisieren
        if is_self(sender) then sender = "player" end
        local volume = volume_for_distance(dist)
        dbg_print(string.format("Gilde: Lautstaerke %d %%%s", math.floor(volume * 100 + 0.5),
            dist and "" or " (keine Distanz bekannt)"))
        enqueue(sound, sender, "GUILD", volume, src)
        return
    end

    if proto == GROUP_PROTO then
        sound = sound and sound:lower()
        if not sound or not sound_dict[sound] then return end
        if chat_type == "GUILD" or chat_type == "OFFICER" then return end
        local volume = 1
        local src = sound_source(sender, inst, sx, sy)
        if not is_self(sender) then
            local x, y, inst_n = tonumber(sx), tonumber(sy), tonumber(inst)
            local myX, myY, myInstance = get_player_position()
            if x and y and myX and inst_n == myInstance then
                local dist = math.sqrt((x - myX) ^ 2 + (y - myY) ^ 2)
                volume = volume_for_distance(dist)
                dbg_print(string.format("Gruppe: Distanz %.1f Yards -> %d %%", dist, math.floor(volume * 100 + 0.5)))
            else
                dbg_print("Gruppe: keine Positionsdaten (Instanz?) -> volle Lautstaerke")
            end
        else
            sender = "player"
        end
        enqueue(sound, sender, chat_type, volume, src)
        return
    end

    -- klassisches Format (Whisper / alte Versionen)
    if is_self(sender) then sender = "player" end
    local key = message:lower()
    if not sound_dict[key] then return end
    if chat_type == "GUILD" or chat_type == "OFFICER" then return end -- Gilde nur mit Positionsdaten
    enqueue(key, sender, chat_type)
end

-- Gildenchat-Befehl: "!sb <sound>". Nur die EIGENE Nachricht wird ausgewertet;
-- der eigene Client verschickt dann die Addon-Nachricht mit Position.
local function on_guild_chat(text, sender)
    if issecret(text) or issecret(sender) then return end -- Chat-Lockdown (Kampf/Instanz)
    if not is_self(sender) then return end
    local arg = text:match("^%s*" .. GUILD_CHAT_TRIGGER:gsub("%p", "%%%0") .. "%s+(.+)$")
    if not arg then return end
    send_guild(arg)
end

local recvFrame = CreateFrame("Frame")
recvFrame:RegisterEvent("ADDON_LOADED")
recvFrame:RegisterEvent("PLAYER_LOGIN")
recvFrame:RegisterEvent("PLAYER_LOGOUT")
recvFrame:RegisterEvent("CHAT_MSG_ADDON")
recvFrame:RegisterEvent("CHAT_MSG_GUILD")

local createMenu, setup_chat_suggestions -- forward

recvFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "CHAT_MSG_ADDON" then
        on_addon_message(...)
    elseif event == "CHAT_MSG_GUILD" then
        local text, sender = ...
        on_guild_chat(text, sender)
    elseif event == "ADDON_LOADED" then
        if ... == ADDON_NAME then init_db() end
    elseif event == "PLAYER_LOGIN" then
        if not db then init_db() end
        migrate_xsoundboard()
        restore_volume() -- falls beim letzten Mal waehrend eines Sounds abgestuerzt
        db.volume = db.volume or dialog_volume() or tonumber(C_CVar.GetCVarDefault(VOLUME_CVAR))
        C_ChatInfo.RegisterAddonMessagePrefix(addon_message_prefix)
        local ok, err = pcall(createMenu)
        if not ok then sb_print("UI-Fehler: " .. tostring(err)) end
        local ok2, err2 = pcall(setup_chat_suggestions)
        if not ok2 then sb_print("Chat-Vorschlaege nicht verfuegbar: " .. tostring(err2)) end
    elseif event == "PLAYER_LOGOUT" then
        if db and mainFrame then
            local point, _, relativePoint, x, y = mainFrame:GetPoint()
            if point then
                db.position.point, db.position.relativeTo = point, "UIParent"
                db.position.relativePoint, db.position.xOffset, db.position.yOffset = relativePoint, x, y
            end
            db.size.width, db.size.height = mainFrame:GetSize()
        end
        if db then db.muted = muted end
        restore_volume()
    end
end)

----------------------------PLAYBACK----------------------------
local everyFrame = CreateFrame("Frame")
everyFrame:SetScript("OnUpdate", function()
    update_volume()
    if sound_queue.first > sound_queue.last or #playing > 0 then return end

    local entry = List.popleft(sound_queue)
    local sound_file = entry and sound_dict[entry.sound]
    if not sound_file then return end
    dbg_print("spiele " .. entry.sound)
    if not muted then
        local dist = distance_to(entry.src)
        play_with_volume(sound_file.path, dist and volume_for_distance(dist) or entry.volume, sound_file.duration,
            entry.variant or pick_variant(entry.src), entry.src)
    end
end)

--------------------------UI-----------------------------------
local UI = styx.UI
local C = UI.colors

local group_colors = {
    { 0.55, 0.7, 1 }, { 0.55, 1, 0.55 }, { 1, 0.65, 0.3 }, { 0.3, 0.9, 1 },
    { 0.8, 0.6, 1 }, { 1, 0.55, 0.8 }, { 1, 0.45, 0.45 }, { 0.85, 0.75, 0.55 },
}
local FAVOURITE_COLOR   = { 1, 0.82, 0.25, 1 }
local MIN_WIDTH, MIN_HEIGHT = 300, 380
local MAX_WIDTH, MAX_HEIGHT = 800, 1000
local HEADER_HEIGHT     = 44
local ROW_HEIGHT        = 26
local SIDE              = 12
local GAP               = 10
local CHIP_GAP          = 8
local CHIP_HEIGHT       = 26
local VOLUME_HEIGHT     = 24
local TABS_HEIGHT       = 32
local COOLDOWN_REFRESH  = 0.2
local COOLDOWN_ALPHA    = 0.45
local group_color_index = {}
local sorted_keys       = {}

local function compare(a, b)
    local sa, sb = sound_dict[a], sound_dict[b]
    if sa.group ~= sb.group then return sa.group < sb.group end
    return sa.path < sb.path
end

local function build_sorted_keys()
    wipe(sorted_keys)
    for k in pairs(sound_dict) do sorted_keys[#sorted_keys + 1] = k end
    table.sort(sorted_keys, compare)
    local groups = 0
    for _, k in ipairs(sorted_keys) do
        local group = sound_dict[k].group
        if not group_color_index[group] then
            group_color_index[group] = groups % #group_colors + 1
            groups = groups + 1
        end
    end
end

local function name_color(key)
    if db.favourites[key] then return FAVOURITE_COLOR end
    if db.coloring then return group_colors[group_color_index[sound_dict[key].group]] end
    return C.text
end

local function show_tooltip(owner, title, ...)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(title)
    for i = 1, select("#", ...) do GameTooltip:AddLine(select(i, ...), 1, 1, 1, true) end
    GameTooltip:Show()
end

local function create_row(list)
    local row = CreateFrame("Button", nil, list)
    row.hover = UI.Fill(row, C.panelHover)
    row.hover:Hide()
    row.star = UI.Icon(row, "star", 12, FAVOURITE_COLOR)
    row.star:SetPoint("LEFT", 8, 0)
    row.info = UI.Text(row, "", 11, "regular", C.muted)
    row.info:SetPoint("RIGHT", -8, 0)
    row.name = UI.Text(row, "", 13, "medium")
    row.name:SetPoint("LEFT", 26, 0)
    row.name:SetPoint("RIGHT", row.info, "LEFT", -8, 0)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" then
            db.favourites[self.key] = not db.favourites[self.key] and self.key or nil
            refresh_favourites()
        elseif IsShiftKeyDown() then
            send_guild(self.key)
        else
            send_default(self.key)
        end
    end)
    row:SetScript("OnEnter", function(self)
        self.hover:Show()
        show_tooltip(self, self.key, "Linksklick: abspielen (Gruppe)", "Shift+Linksklick: Gilde in der Naehe",
            "Rechtsklick: Favorit an/aus")
    end)
    row:SetScript("OnLeave", function(self)
        self.hover:Hide()
        GameTooltip:Hide()
    end)
    return row
end

local function update_row(row, key)
    local left = sound_remaining(key, get_cooldown(send_chat_type()))
    row.key = key
    row.star:SetShown(db.favourites[key] ~= nil)
    row.name:SetText(key)
    row.name:SetTextColor(unpack(name_color(key)))
    if left > 0 then
        row.info:SetText(string.format("%ds", math.ceil(left)))
        row.info:SetTextColor(unpack(C.warn))
    else
        row.info:SetText(sound_dict[key].group)
        row.info:SetTextColor(unpack(C.muted))
    end
    row:SetAlpha(left > 0 and COOLDOWN_ALPHA or 1)
end

local function toolbar_chip(parent, label, get, set, tooltip, ...)
    local chip = UI.Chip(parent, label, get, set)
    local lines = { ... }
    chip:SetScript("OnEnter", function(self) show_tooltip(self, tooltip, unpack(lines)) end)
    chip:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return chip
end

local function refresh_cooldown_bar()
    local left, total = own_remaining()
    if left > 0 then
        statusBar:SetMinMaxValues(0, total)
        statusBar:SetValue(left)
    else
        statusBar:SetMinMaxValues(0, 1)
        statusBar:SetValue(1)
    end
    local label = left > 0 and string.format("Cooldown: %d s", math.ceil(left)) or "Bereit"
    if statusBar.label ~= label then
        statusBar.label = label
        statusBar.text:SetText(label)
        statusBar:SetStatusBarColor(unpack(left > 0 and C.warn or C.good))
    end
end

local function save_geometry(frame)
    local point, _, relativePoint, x, y = frame:GetPoint()
    if point then
        db.position.point, db.position.relativeTo = point, "UIParent"
        db.position.relativePoint, db.position.xOffset, db.position.yOffset = relativePoint, x, y
    end
    db.size.width, db.size.height = frame:GetSize()
end

function createMenu()
    if mainFrame then return end
    build_sorted_keys()
    local frame = CreateFrame("Frame", "styxSoundboardFrame", UIParent)
    mainFrame = frame
    _G["SOUNDBOARD_FRAME"] = frame
    frame:SetSize(math.max(db.size.width, MIN_WIDTH), math.max(db.size.height, MIN_HEIGHT))
    frame:SetPoint(db.position.point, UIParent, db.position.relativePoint, db.position.xOffset, db.position.yOffset)
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:SetResizeBounds(MIN_WIDTH, MIN_HEIGHT, MAX_WIDTH, MAX_HEIGHT)
    frame:EnableMouse(true)
    UI.Fill(frame, C.window)
    UI.Border(frame)
    tinsert(UISpecialFrames, "styxSoundboardFrame") -- ESC schliesst das Fenster

    local header = CreateFrame("Frame", nil, frame)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT")
    header:SetHeight(HEADER_HEIGHT)
    header:EnableMouse(true)
    header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() frame:StartMoving() end)
    header:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        save_geometry(frame)
    end)
    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetTexture(UI.LOGO_SMALL)
    logo:SetSize(22, 22)
    logo:SetPoint("LEFT", SIDE, 0)
    local title = UI.Text(header, "Soundboard", 15, "semibold")
    title:SetPoint("LEFT", logo, "RIGHT", 10, 0)
    local close = UI.IconButton(header, "x", 14, function() frame:Hide() end)
    close:SetPoint("RIGHT", -6, 0)
    local line = header:CreateTexture(nil, "BORDER")
    line:SetColorTexture(unpack(C.border))
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    PixelUtil.SetHeight(line, 1)

    local muteChip = toolbar_chip(frame, "Mute", function() return muted end, set_muted,
        "Mute", "Keine Sounds abspielen oder senden.")
    muteChip:SetPoint("TOPLEFT", header, "BOTTOMLEFT", SIDE, -GAP)
    local guildChip = toolbar_chip(frame, "Gilde", function() return db.guild_enabled end,
        function(value) db.guild_enabled = value end,
        "Gilden-Sounds empfangen", "Reichweite: " .. GUILD_RANGE .. " Yards")
    guildChip:SetPoint("LEFT", muteChip, "RIGHT", CHIP_GAP, 0)
    local colorChip = toolbar_chip(frame, "Coloring", function() return db.coloring end, function(value)
        db.coloring = value
        refresh_favourites()
    end, "Sounds nach Gruppe einfaerben", "Jede Person/Gruppe bekommt eine eigene Farbe. Favoriten bleiben gelb.")
    colorChip:SetPoint("LEFT", guildChip, "RIGHT", CHIP_GAP, 0)
    updateMuteButtons = function() muteChip:Refresh() end

    local volumeRow = CreateFrame("Frame", nil, frame)
    volumeRow:SetPoint("TOPLEFT", header, "BOTTOMLEFT", SIDE, -(GAP * 2 + CHIP_HEIGHT))
    volumeRow:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -SIDE, -(GAP * 2 + CHIP_HEIGHT))
    volumeRow:SetHeight(VOLUME_HEIGHT)
    local speaker = CreateFrame("Frame", nil, volumeRow)
    speaker:SetSize(16, 16)
    speaker:SetPoint("LEFT")
    speaker:EnableMouse(true)
    UI.Icon(speaker, "volume-2", 16):SetAllPoints()
    speaker:SetScript("OnEnter", function(self)
        show_tooltip(self, "Lautstaerke", "Wie laut Soundboard-Sounds fuer dich spielen.",
            "Gleiche Einstellung wie im styx-Fenster unter Soundboard.")
    end)
    speaker:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local volume = UI.Slider(volumeRow, 0, 100, 5, function() return db.volume * 100 end,
        function(value) set_volume(value / 100) end, nil, function(value) return FormatPercentage(value / 100, true) end)
    volume:SetPoint("LEFT", speaker, "RIGHT", 10, 0)
    volume:SetPoint("RIGHT")
    styx.RegisterCallback(volume, "SOUNDBOARD_VOLUME", function() volume:Refresh() end)

    local query, favouritesOnly = "", false
    local panel, list, empty
    local function refresh_list(resetScroll)
        local data = {}
        for _, key in ipairs(sorted_keys) do
            if (not favouritesOnly or db.favourites[key]) and sound_matches(key, query) then data[#data + 1] = key end
        end
        if resetScroll then list.offset = 0 end
        list:SetData(data)
        empty:SetText(favouritesOnly and query == "" and "Noch keine Favoriten. Rechtsklick auf einen Sound."
            or "Kein Sound gefunden.")
        empty:SetShown(#data == 0)
    end
    refresh_favourites = function() refresh_list(false) end

    local tabs = UI.Tabs(frame, { { key = "all", text = "All" }, { key = "fav", text = "Favorit" } }, function(key)
        favouritesOnly = key == "fav"
        if list then refresh_list(true) end
    end)
    tabs:SetPoint("TOPLEFT", header, "BOTTOMLEFT", SIDE, -(GAP * 3 + CHIP_HEIGHT + VOLUME_HEIGHT))

    statusBar = CreateFrame("StatusBar", nil, frame)
    statusBar:SetPoint("TOPLEFT", tabs, "BOTTOMLEFT", 0, -GAP)
    statusBar:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", -SIDE, -(GAP * 4 + CHIP_HEIGHT + VOLUME_HEIGHT + TABS_HEIGHT))
    statusBar:SetHeight(18)
    statusBar:SetStatusBarTexture("Interface\\Buttons\\WHITE8X8")
    UI.Fill(statusBar, C.track)
    statusBar.text = UI.Text(statusBar, "", 11, "semibold", C.white)
    statusBar.text:SetPoint("CENTER")

    local search = UI.Input(frame, "Sound suchen ...", function(text)
        query = normalize_query(text)
        refresh_list(true)
    end, nil, 30, "search")
    search:SetPoint("TOPLEFT", statusBar, "BOTTOMLEFT", 0, -GAP)
    search:SetPoint("TOPRIGHT", statusBar, "BOTTOMRIGHT", 0, -GAP)
    search:SetScript("OnEnterPressed", function(self)
        if query ~= "" and list.data[1] then send_default(list.data[1]) end
        self:ClearFocus()
    end)

    panel = UI.Panel(frame, C.panel)
    panel:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -GAP)
    panel:SetPoint("BOTTOMRIGHT", -SIDE, SIDE + 8)
    list = UI.List(panel, ROW_HEIGHT, create_row, update_row)
    list:SetPoint("TOPLEFT", 1, -1)
    list:SetPoint("BOTTOMRIGHT", -1, 1)
    empty = UI.Message(panel, "")

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        save_geometry(frame)
    end)

    tabs:Select("all")
    local nextRefresh = 0
    frame:SetScript("OnUpdate", function()
        refresh_cooldown_bar()
        if GetTime() < nextRefresh then return end
        nextRefresh = GetTime() + COOLDOWN_REFRESH
        list:Refresh()
    end)
    frame:Hide()
end

----------------------------CHAT-VORSCHLAEGE (/sb, /sbg)----------------------------
-- Blizzards Chat-Eingabe wird nur gelesen (Polling) und nur bei Tab bzw. Klick beschrieben, nie im
-- Chat-Lockdown: Addon-Code mitten im Chat-Ablauf "tainted" ihn, dann verschluckt Blizzard in
-- Bosskampf/M+/PvP Nachrichten. Enter spielt den markierten Vorschlag (siehe chat_choice).
local SUGGESTION_ROWS   = 8
local SUGGESTION_HEIGHT = 16
local SUGGESTION_WIDTH  = 280
local suggest = { rows = {}, matches = {}, index = 1, boxes = {} }

local function chat_restricted()
    local cvar_bool = (C_CVar and C_CVar.GetCVarBool) or GetCVarBool
    return (cvar_bool and cvar_bool("addonChatRestrictionsForced"))
        or (C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown())
        or (C_ChallengeMode and C_ChallengeMode.IsChallengeModeActive and C_ChallengeMode.IsChallengeModeActive())
end

local function favourite_keys()
    local keys = {}
    for k in pairs(db.favourites) do if sound_dict[k] then keys[#keys + 1] = k end end
    table.sort(keys)
    return { unpack(keys, 1, math.min(#keys, SUGGESTION_ROWS)) }
end

local function suggest_render()
    local cooldown = get_cooldown(send_chat_type())
    for i, row in ipairs(suggest.rows) do
        local key = suggest.matches[i]
        row:SetShown(key ~= nil)
        if key then
            local left = sound_remaining(key, cooldown)
            row.name:SetText(key)
            row.name:SetAlpha(left > 0 and COOLDOWN_ALPHA or 1)
            row.info:SetText(left > 0 and string.format("%ds", math.ceil(left)) or sound_dict[key].group)
            row.selected:SetShown(i == suggest.index)
        end
    end
    local frame = suggest.frame
    frame:SetHeight(#suggest.matches * SUGGESTION_HEIGHT + 28)
    frame:ClearAllPoints()
    frame:SetPoint("BOTTOMLEFT", suggest.box, "TOPLEFT", 0, 4)
    frame:Show()
end

local function suggest_hide()
    suggest.frame:Hide()
    suggest.query = nil
end

local function suggest_apply()
    local key = suggest.matches[suggest.index]
    if key and not chat_restricted() then
        suggest.planted = suggest.cmd .. " " .. key
        suggest.box:SetText(suggest.planted)
    end
    suggest_render()
end

local function suggest_poll()
    local box = GetCurrentKeyBoardFocus()
    local text = suggest.boxes[box] and box:GetText()
    if type(text) ~= "string" or issecret(text) then
        if suggest.frame:IsShown() then suggest_hide() end
        suggest.box, suggest.text = nil, nil
        return
    end
    if box == suggest.box and text == suggest.text then return end
    suggest.box, suggest.text = box, text
    if text == suggest.planted then return end
    suggest.planted, suggest.tabbed = nil, false
    local cmd, query = text:match("^(/[Ss][Bb][Gg]?)%s+(.*)$")
    if not cmd then return suggest_hide() end
    query = normalize_query(query)
    local matches = query == "" and favourite_keys() or find_sounds(query, SUGGESTION_ROWS)
    if #matches == 0 then return suggest_hide() end
    suggest.cmd, suggest.query, suggest.matches, suggest.index = cmd:lower(), query, matches, 1
    suggest_render()
end

local function suggest_on_tab(box)
    if box ~= suggest.box or not suggest.frame:IsShown() then return end
    if suggest.tabbed then
        suggest.index = (suggest.index - 1 + (IsShiftKeyDown() and -1 or 1)) % #suggest.matches + 1
    end
    suggest.tabbed = true
    suggest_apply()
end

chat_choice = function(input)
    local key = suggest.query and suggest.matches[suggest.index]
    if key and normalize_query(input) == suggest.query then return key end
end

setup_chat_suggestions = function()
    local frame = CreateFrame("Frame", nil, UIParent)
    frame:SetFrameStrata("TOOLTIP")
    frame:SetClampedToScreen(true)
    frame:SetWidth(SUGGESTION_WIDTH)
    UI.Fill(frame, C.panel)
    UI.Border(frame)
    frame:Hide()
    suggest.frame = frame

    for i = 1, SUGGESTION_ROWS do
        local row = CreateFrame("Button", nil, frame)
        row:SetSize(SUGGESTION_WIDTH - 12, SUGGESTION_HEIGHT)
        row:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -6 - (i - 1) * SUGGESTION_HEIGHT)
        row.hover = UI.Fill(row, C.panelHover)
        row.hover:Hide()
        row.selected = UI.Fill(row, C.accentSoft, "BORDER")
        row.name = UI.Text(row, "", 13, "medium")
        row.name:SetPoint("LEFT", 6, 0)
        row.info = UI.Text(row, "", 11, "regular", C.muted)
        row.info:SetPoint("RIGHT", -6, 0)
        row:SetScript("OnEnter", function(self) self.hover:Show() end)
        row:SetScript("OnLeave", function(self) self.hover:Hide() end)
        row:SetScript("OnClick", function()
            suggest.index, suggest.tabbed = i, true
            suggest_apply()
        end)
        suggest.rows[i] = row
    end
    local hint = UI.Text(frame, "", 11, "regular", C.faint)
    hint:SetPoint("BOTTOMLEFT", 10, 7)
    hint:SetText("Tab: auswaehlen / naechster    Enter: abspielen")

    for i = 1, NUM_CHAT_WINDOWS do
        local box = _G["ChatFrame" .. i .. "EditBox"]
        if box then
            suggest.boxes[box] = true
            box:HookScript("OnTabPressed", suggest_on_tab)
        end
    end
    CreateFrame("Frame"):SetScript("OnUpdate", suggest_poll)
end

----------------------------SEITE (styx)----------------------------
name_space.api = {
    db = function() return db end,
    guild_range = GUILD_RANGE,
    far_volume = VOL_MIN,
    is_muted = function() return muted end,
    set_muted = set_muted,
    set_volume = set_volume,
    set_distance_volume = function(value) db.distance_volume = value end,
    toggle_frame = function() toggle_frame() end,
}
