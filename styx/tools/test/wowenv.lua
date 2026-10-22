-- Minimal fake WoW client for running addon code under LuaJIT (Lua 5.1, like WoW).
-- Frames are permissive mocks: unknown Method() calls are no-ops, unknown fields are nil.
local env = { frames = {}, regions = {}, events = {}, sent = {}, printed = {}, timers = {}, now = 1000, errors = {} }

local Mock = {}
local VERB = { "^Set", "^Get", "^Is", "^Enable", "^Disable", "^Register", "^Unregister", "^Clear", "^Start",
    "^Stop", "^Add", "^Lock", "^Unlock", "^Raise", "^Lower", "^Play", "^Refresh", "^Hook", "^Can", "^Has" }

local function is_method(key)
    if type(key) ~= "string" then return false end
    for _, pattern in ipairs(VERB) do if key:match(pattern) then return true end end
    return false
end

local function mock(props)
    local object = { _scripts = {}, _shown = true, _text = "", _alpha = 1, _w = 100, _h = 20, _points = {}, _events = {} }
    for k, v in pairs(props or {}) do object[k] = v end
    if props and props._w then object._wset = true end
    if props and props._h then object._hset = true end
    return setmetatable(object, { __index = function(_, key)
        if Mock[key] then return Mock[key] end
        if is_method(key) then return function() end end
    end })
end
env.mock = mock

Mock.SetScript = function(self, key, fn) self._scripts[key] = fn end
Mock.GetScript = function(self, key) return self._scripts[key] end
Mock.HookScript = function(self, key, fn)
    local old = self._scripts[key]
    self._scripts[key] = function(...) if old then old(...) end fn(...) end
end
Mock.Show = function(self) self._shown = true; if self._scripts.OnShow then self._scripts.OnShow(self) end end
Mock.Hide = function(self) local was = self._shown; self._shown = false; if was and self._scripts.OnHide then self._scripts.OnHide(self) end end
Mock.SetShown = function(self, v) if v then self:Show() else self:Hide() end end
Mock.IsShown = function(self) return self._shown end
Mock.IsVisible = function(self) return self._shown end
Mock.SetText = function(self, text)
    self._text = text
    if self._scripts.OnTextChanged then self._scripts.OnTextChanged(self, false) end
end
Mock.GetText = function(self) return self._text end
Mock.SetFormattedText = function(self, fmt, ...) self._text = string.format(fmt, ...) end
Mock.GetStringWidth = function(self) return #(self._text or "") * 7 end
Mock.GetStringHeight = function(self) return (self._text or "") ~= "" and 16 or 0 end
Mock.SetAlpha = function(self, a) self._alpha = a end
Mock.GetAlpha = function(self) return self._alpha end
Mock.SetSize = function(self, w, h) self._w, self._h, self._wset, self._hset = w, h, true, true end
Mock.SetWidth = function(self, w) self._w, self._wset = w, true end
Mock.SetHeight = function(self, h) self._h, self._hset = h, true end
Mock.SetAllPoints = function(self) self._all = true end
local function spans(frame, a, b)
    local hasA, hasB = false, false
    for _, point in ipairs(frame._points) do
        hasA = hasA or point[1]:find(a) ~= nil
        hasB = hasB or point[1]:find(b) ~= nil
    end
    return hasA and hasB
end
local function sized(frame, explicit, a, b)
    return frame._kind == "FontString" or frame._kind == "Texture" or explicit or frame._all or spans(frame, a, b)
end
local function valid_rect(frame)
    return sized(frame, frame._wset, "LEFT", "RIGHT") and sized(frame, frame._hset, "TOP", "BOTTOM")
end
Mock.GetWidth = function(self) return valid_rect(self) and self._w or 0 end
Mock.GetHeight = function(self) return valid_rect(self) and self._h or 0 end
Mock.GetSize = function(self) return self._w, self._h end
Mock.SetPoint = function(self, ...) table.insert(self._points, { ... }) end
Mock.GetPoint = function(self) local p = self._points[#self._points] if p then return unpack(p) end return "CENTER", nil, "CENTER", 0, 0 end
Mock.ClearAllPoints = function(self) self._points = {} end
Mock.GetCenter = function(self) return self._cx or 500, self._cy or 400 end
Mock.GetEffectiveScale = function() return 1 end
Mock.GetScale = function(self) return self._scale or 1 end
Mock.SetScale = function(self, s) self._scale = s end
Mock.GetParent = function(self) return self._parent end
Mock.SetParent = function(self, p) self._parent = p end
local function region(self, kind)
    local r = mock({ _parent = self, _kind = kind })
    env.regions[#env.regions + 1] = r
    return r
end
Mock.CreateTexture = function(self) return region(self, "Texture") end
Mock.CreateFontString = function(self) return region(self, "FontString") end
Mock.CreateMaskTexture = function(self) return mock({ _parent = self, _kind = "Texture" }) end
Mock.GetFontString = function(self) self._fs = self._fs or mock({ _kind = "FontString" }) return self._fs end
Mock.SetTextColor = function(self, r, g, b) self._color = string.format("%.2f,%.2f,%.2f", r, g, b) end
Mock.SetVertexColor = function(self, r, g, b) self._vcolor = string.format("%.2f,%.2f,%.2f", r, g, b) end
Mock.SetColorTexture = function(self, r, g, b, a) self._ccolor = string.format("%.2f,%.2f,%.2f", r, g, b) end
Mock.SetTexture = function(self, t) self._texture = t end
Mock.GetTexture = function(self) return self._texture end
Mock.RegisterEvent = function(self, event)
    self._events[event] = true
    env.events[event] = env.events[event] or {}
    env.events[event][self] = true
end
Mock.UnregisterEvent = function(self, event)
    self._events[event] = nil
    if env.events[event] then env.events[event][self] = nil end
end
Mock.UnregisterAllEvents = function(self) for e in pairs(self._events) do self:UnregisterEvent(e) end end
Mock.IsEventRegistered = function(self, e) return self._events[e] == true end
Mock.IsEnabled = function(self) return self._enabled ~= false end
Mock.Enable = function(self) self._enabled = true end
Mock.Disable = function(self) self._enabled = false end
Mock.SetEnabled = function(self, v) self._enabled = v and true or false end
Mock.SetMinMaxValues = function(self, a, b) self._min, self._max = a, b end
Mock.GetMinMaxValues = function(self) return self._min or 0, self._max or 1 end
Mock.SetValue = function(self, v)
    self._value = v
    if self._scripts.OnValueChanged then self._scripts.OnValueChanged(self, v, false) end
end
Mock.GetValue = function(self) return self._value or 0 end
Mock.GetThumbTexture = function(self) self._thumb = self._thumb or mock({ _kind = "Texture" }) return self._thumb end
Mock.GetVerticalScroll = function(self) return self._vscroll or 0 end
Mock.SetVerticalScroll = function(self, v) self._vscroll = v end
Mock.GetVerticalScrollRange = function(self) return self._vrange or 0 end
Mock.SetScrollChild = function(self, c) self._child = c end
Mock.GetName = function(self) return self._name end
Mock.GetFrameLevel = function(self) return self._level or 1 end
Mock.SetFrameLevel = function(self, l) self._level = l end
Mock.GetObjectType = function(self) return self._kind end
Mock.Click = function(self, button) if self._scripts.OnClick then self._scripts.OnClick(self, button or "LeftButton") end end
Mock.GetCursorPosition = function(self) return #(self._text or "") end
Mock.LockHighlight = function(self) self._locked = true end
Mock.UnlockHighlight = function(self) self._locked = false end
Mock.GetNumPoints = function(self) return #self._points end

function env.CreateFrame(kind, name, parent, template)
    local frame = mock({ _kind = kind, _name = name, _parent = parent, _template = template })
    env.frames[#env.frames + 1] = frame
    if name then _G[name] = frame end
    return frame
end

-- WoW does not draw a frame whose width or height cannot be resolved (and nothing anchored to it):
-- it needs an explicit size or anchors on both sides.
function env.unsized_frames()
    local bad = {}
    for _, frame in ipairs(env.frames) do
        if not frame._template and not frame._all and #frame._points > 0 then
            local left, right, top, bottom = false, false, false, false
            for _, point in ipairs(frame._points) do
                local name = point[1]
                left = left or name:find("LEFT") ~= nil
                right = right or name:find("RIGHT") ~= nil
                top = top or name:find("TOP") ~= nil
                bottom = bottom or name:find("BOTTOM") ~= nil
            end
            if not ((frame._wset or (left and right)) and (frame._hset or (top and bottom))) then
                bad[#bad + 1] = frame
            end
        end
    end
    return bad
end

function env.check_layout(T)
    local bad, where = env.unsized_frames(), {}
    for i = 1, math.min(#bad, 5) do
        local frame = bad[i]
        where[#where + 1] = string.format("%s %s points=%s", frame._kind, tostring(frame._name), (frame._points[1] or {})[1] or "?")
    end
    T.check("every frame has a size WoW can draw", #bad == 0, #bad .. ": " .. table.concat(where, " | "))
end

function env.fire(event, ...)
    local listeners = {}
    for frame in pairs(env.events[event] or {}) do listeners[#listeners + 1] = frame end
    for _, frame in ipairs(listeners) do
        if frame._scripts.OnEvent then frame._scripts.OnEvent(frame, event, ...) end
    end
end

function env.tick(dt)
    dt = dt or 0.05
    env.now = env.now + dt
    for i = #env.timers, 1, -1 do
        local timer = env.timers[i]
        if timer.at <= env.now then
            if timer.every then timer.at = env.now + timer.every else table.remove(env.timers, i) end
            timer.fn(timer)
        end
    end
    for _, frame in ipairs(env.frames) do
        if frame._scripts.OnUpdate and frame._shown then frame._scripts.OnUpdate(frame, dt) end
    end
end

function env.run(seconds, step)
    step = step or 0.1
    for _ = 1, math.floor(seconds / step) do env.tick(step) end
end

-- Game state the tests can change
env.player = { name = "Me", realm = "MyRealm", class = "MAGE", level = 60, spec = 63, specName = "Fire", guild = true }
env.roster = {}

local function install_globals()
    local G = _G
    G.CreateFrame = env.CreateFrame
    G.UIParent = mock({ _name = "UIParent", _w = 1920, _h = 1080 })
    G.WorldFrame = mock({ _name = "WorldFrame", _w = 1920, _h = 1080 })
    G.Minimap = mock({ _name = "Minimap", _w = 140, _h = 140 })
    G.GameTooltip = mock({ _name = "GameTooltip" })
    G.UISpecialFrames = {}
    G.SlashCmdList = {}
    G.GetFramerate = function() return 60 end
    G.StaticPopupDialogs = {}
    G.StaticPopup_Show = function(which, a, b) env.popup = { which = which, a = a, b = b } return mock() end
    G.PixelUtil = { SetHeight = function(r, h) r:SetHeight(h) end, SetWidth = function(r, w) r:SetWidth(w) end,
        SetPoint = function(r, ...) r:SetPoint(...) end, SetSize = function(r, w, h) r:SetSize(w, h) end }
    G.print = function(...)
        local parts = {}
        for i = 1, select("#", ...) do parts[#parts + 1] = tostring(select(i, ...)) end
        env.printed[#env.printed + 1] = table.concat(parts, " ")
    end
    G.geterrorhandler = function() return function(err) env.errors[#env.errors + 1] = err end end
    G.securecallfunction = function(fn, ...) return fn(...) end
    G.securecall = function(fn, ...) if type(fn) == "string" then fn = _G[fn] end return fn(...) end
    G.issecretvalue = nil
    G.hooksecurefunc = function(a, b, c)
        if type(a) == "table" then local old = a[b] a[b] = function(...) local r = { old(...) } c(...) return unpack(r) end
        else local old = G[a] G[a] = function(...) local r = { old(...) } b(...) return unpack(r) end end
    end
    G.GetTime = function() return env.now end
    G.time = function() return math.floor(env.now) end
    G.date = os.date
    G.debugprofilestop = function() return env.now * 1000 end
    G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
    G.tinsert, G.tremove = table.insert, table.remove
    G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
    G.strsplit = function(sep, s, limit)
        local out, pattern = {}, "([^" .. sep:gsub("%p", "%%%0") .. "]*)"
        for part in (s .. sep):gmatch(pattern .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
        return unpack(out)
    end
    G.strjoin = function(sep, ...) return table.concat({ ... }, sep) end
    G.strsub, G.strlen, G.strfind, G.strmatch, G.strlower, G.strupper, G.format, G.gsub, G.strbyte, G.strchar, G.strrep =
        string.sub, string.len, string.find, string.match, string.lower, string.upper, string.format, string.gsub,
        string.byte, string.char, string.rep
    G.max, G.min, G.floor, G.ceil, G.abs, G.random = math.max, math.min, math.floor, math.ceil, math.abs, math.random
    G.bit = G.bit or require("bit")
    G.Ambiguate = function(full) return (full:gsub("%-" .. env.player.realm .. "$", "")) end
    G.UnitName = function(unit) if unit == "player" then return env.player.name, env.player.surname end end
    G.UnitNameUnmodified = G.UnitName
    G.NameUtil = { GetFullNameWithoutRealm = function(firstName, surname)
        if firstName and firstName ~= "" and surname and surname ~= "" then return firstName .. " " .. surname end
        return firstName
    end }
    G.UnitClass = function(unit) if unit == "player" then return env.player.class, env.player.class end end
    G.UnitLevel = function(unit) if unit == "player" then return env.player.level end return 0 end
    G.UnitGUID = function(unit) if unit == "player" then return "Player-1-000001" end end
    G.UnitRace = function() return "Human", "Human", 1 end
    G.UnitSex = function() return 2 end
    G.GetRealmName = function() return env.player.realm end
    G.GetNormalizedRealmName = function() return env.player.realm end
    G.GetLocale = function() return "enUS" end
    G.GetSpecialization = function() return env.player.spec and 1 end
    G.GetSpecializationInfo = function() return env.player.spec, env.player.specName, "", 0, "DAMAGER" end
    G.IsInGuild = function() return env.player.guild end
    G.IsInGroup = function() return env.inGroup or false end
    G.IsInRaid = function() return env.inRaid or false end
    G.GetNumGroupMembers = function() return env.groupSize or 0 end
    G.UnitIsGroupLeader = function() return true end
    G.GetNumGuildMembers = function() return #env.roster end
    G.GetGuildRosterInfo = function(i)
        local m = env.roster[i]
        if not m then return end
        return m.name .. "-" .. env.player.realm, m.rank or "Member", m.rankIndex or 3, m.level or 60, m.class,
            m.zone or "Orgrimmar", m.note or "", "", m.online ~= false, 0, m.class
    end
    G.C_GuildInfo = {
        GuildRoster = function() env.rosterRequested = (env.rosterRequested or 0) + 1 end,
        CanSpeakInGuildChat = function() return env.player.canSpeak ~= false end,
    }
    G.C_ClassColor = { GetClassColor = function(class) local c = G.RAID_CLASS_COLORS[class] return c end }
    G.RAID_CLASS_COLORS = {}
    G.CLASS_ICON_TCOORDS = {}
    for _, class in ipairs({ "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }) do
        G.RAID_CLASS_COLORS[class] = { r = 0.5, g = 0.5, b = 0.5 }
        G.CLASS_ICON_TCOORDS[class] = { 0, 0.25, 0, 0.25 }
    end
    G.C_Timer = {
        After = function(delay, fn) table.insert(env.timers, { at = env.now + delay, fn = fn }) end,
        NewTicker = function(delay, fn) local t = { at = env.now + delay, every = delay, fn = fn, Cancel = function(self) self.at = math.huge end } table.insert(env.timers, t) return t end,
        NewTimer = function(delay, fn) local t = { at = env.now + delay, fn = fn, Cancel = function(self) self.at = math.huge end } table.insert(env.timers, t) return t end,
    }
    G.C_ChatInfo = {
        RegisterAddonMessagePrefix = function() return true end,
        IsAddonMessagePrefixRegistered = function() return true end,
        SendAddonMessage = function(prefix, msg, chat, target) table.insert(env.sent, { prefix = prefix, msg = msg, chat = chat, target = target }) return 0 end,
        InChatMessagingLockdown = function() return false end,
        GetNumActiveChannels = function() return 0 end,
    }
    G.SendAddonMessage = G.C_ChatInfo.SendAddonMessage
    G.Enum = { SendAddonMessageResult = { Success = 0, AddonMessageThrottle = 3 } }
    G.C_CVar = { GetCVar = function() return "1" end, SetCVar = function() end, GetCVarBool = function() return false end, GetCVarDefault = function() return "90" end }
    G.GetCVar = G.C_CVar.GetCVar
    env.addons = {}
    G.C_AddOns = {
        GetAddOnMetadata = function(name, field) local a = env.addons[name] return a and a.meta[field] end,
        IsAddOnLoaded = function(name) return env.addons[name] and env.addons[name].loaded or false end,
        GetNumAddOns = function() local n = 0 for _ in pairs(env.addons) do n = n + 1 end return n end,
        GetAddOnInfo = function(i)
            local names = {}
            for name in pairs(env.addons) do names[#names + 1] = name end
            table.sort(names)
            local a = env.addons[names[i]]
            return names[i], a and a.meta.Title
        end,
        GetAddOnEnableState = function(name) return (env.addons[name] and env.addons[name].enabled ~= false) and 2 or 0 end,
        EnableAddOn = function(name) if env.addons[name] then env.addons[name].enabled = true end end,
        DisableAddOn = function(name) if env.addons[name] then env.addons[name].enabled = false end end,
    }
    G.ReloadUI = function() env.reloaded = true end
    G.InCombatLockdown = function() return false end
    G.GetCursorPosition = function() return 0, 0 end
    G.IsShiftKeyDown = function() return false end
    G.IsControlKeyDown = function() return false end
    G.GetCurrentKeyBoardFocus = function() return nil end
    G.NUM_CHAT_WINDOWS = 1
    G.ChatFrame1EditBox = mock({ _name = "ChatFrame1EditBox" })
    G.DEFAULT_CHAT_FRAME = mock()
end

-- Loads every .lua/.xml listed in a .toc, like the client does.
local function load_xml(dir, file, ns, addon)
    local text = assert(io.open(dir .. "/" .. file, "r")):read("*a")
    local base = file:match("^(.*)[/\\]") or ""
    for tag, path in text:gmatch("<(%a+)%s+file=\"([^\"]+)\"") do
        local full = (base ~= "" and (base .. "/") or "") .. path:gsub("\\", "/")
        if tag == "Script" then
            env.load_lua(dir, full, ns, addon)
        elseif tag == "Include" then
            load_xml(dir, full, ns, addon)
        end
    end
end

function env.load_lua(dir, file, ns, addon)
    local chunk, err = loadfile(dir .. "/" .. file)
    if not chunk then error(err) end
    chunk(addon, ns)
end

function env.load_toc(addonsDir, addon)
    local dir = addonsDir .. "/" .. addon
    local toc = assert(io.open(dir .. "/" .. addon .. ".toc", "r"))
    local meta, files = {}, {}
    for line in toc:lines() do
        line = line:gsub("\r", "")
        local key, value = line:match("^##%s*([%w%-_]+):%s*(.-)%s*$")
        if key then
            meta[key] = value
        elseif line:match("%S") and not line:match("^#") then
            files[#files + 1] = line:gsub("\\", "/")
        end
    end
    toc:close()
    env.addons[addon] = { meta = meta, loaded = true, enabled = true }
    local ns = {}
    for _, file in ipairs(files) do
        if file:match("%.xml$") then load_xml(dir, file, ns, addon) else env.load_lua(dir, file, ns, addon) end
    end
    return ns
end

function env.login(addons)
    for _, addon in ipairs(addons) do env.fire("ADDON_LOADED", addon) end
    env.fire("PLAYER_LOGIN")
    env.fire("PLAYER_ENTERING_WORLD", true, false)
end

-- Delivers everything sent over the addon channel back as if `fromName` had sent it.
function env.deliver(fromName, filter)
    local queue = env.sent
    env.sent = {}
    for _, m in ipairs(queue) do
        if not filter or filter(m) then
            env.fire("CHAT_MSG_ADDON", m.prefix, m.msg, m.chat, fromName .. "-" .. env.player.realm, env.player.name, "", 0, "", 0)
        end
    end
    return #queue
end

install_globals()
return env
