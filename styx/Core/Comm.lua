local styx = styx

local AceComm       = LibStub("AceComm-3.0")
local AceSerializer = LibStub("AceSerializer-3.0")
local LibDeflate    = LibStub("LibDeflate")

local PREFIX = "STYX"

local Comm = { handlers = {} }
styx.Comm = Comm
AceComm:Embed(Comm)

-- Every message is { k = kind, p = payload }, serialized, deflated and made addon-channel safe.
-- Handlers get (payload, senderShortName, channel); messages from yourself are dropped.
function Comm:On(kind, handler)
    self.handlers[kind] = handler
end

function Comm:Send(kind, payload, channel, target, priority)
    if channel == "GUILD" and not IsInGuild() then return false end
    local serialized = AceSerializer:Serialize({ k = kind, p = payload })
    local encoded = LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(serialized))
    self:SendCommMessage(PREFIX, encoded, channel, target, priority or "NORMAL")
    return true
end

function Comm:Whisper(target, kind, payload, priority)
    return self:Send(kind, payload, "WHISPER", target, priority)
end

function Comm:OnCommReceived(prefix, message, channel, sender)
    if prefix ~= PREFIX or styx.IsSecret(message) or styx.IsSecret(sender) then return end
    if styx.IsSelf(sender) then return end
    local decoded = LibDeflate:DecodeForWoWAddonChannel(message)
    local inflated = decoded and LibDeflate:DecompressDeflate(decoded)
    if not inflated then return end
    local ok, data = AceSerializer:Deserialize(inflated)
    if not ok or type(data) ~= "table" then return end
    local handler = self.handlers[data.k]
    if handler then handler(data.p, styx.ShortName(sender), channel) end
end

Comm:RegisterComm(PREFIX, "OnCommReceived")
