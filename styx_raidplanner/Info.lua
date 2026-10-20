local _, ns = ...
local styx = styx
local UI = styx.UI

local QUESTION_MARK = "Interface\\Icons\\INV_Misc_QuestionMark"
local ICON_CROP = { 0.08, 0.92, 0.08, 0.92 }

local classes, classByFile
local specCache, spellCache = {}, {}

function ns.SpellInfo(spellID, fallback)
    local cached = spellCache[spellID]
    if cached then return cached.name, cached.icon end
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(spellID)
    local icon = (info and info.iconID) or (C_Spell and C_Spell.GetSpellTexture and C_Spell.GetSpellTexture(spellID))
    if info and info.name then
        spellCache[spellID] = { name = info.name, icon = icon or QUESTION_MARK }
        return info.name, icon or QUESTION_MARK
    end
    return fallback, icon or QUESTION_MARK
end

local function same_name(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or a == "" or b == "" then return false end
    a, b = a:lower(), b:lower()
    return a == b or a:find(b, 1, true) == 1 or b:find(a, 1, true) == 1
end

local function load_classes()
    classes, classByFile = {}, {}
    for classID = 1, (GetNumClasses and GetNumClasses() or 0) do
        local name, file = GetClassInfo(classID)
        if file and ns.CLASS_SPECS[file] then
            classByFile[file] = { file = file, id = classID, name = name or file }
        end
    end
    for file in pairs(ns.CLASS_SPECS) do
        if not classByFile[file] then
            local name = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[file]
            classByFile[file] = { file = file, name = name or file }
        end
        classes[#classes + 1] = classByFile[file]
    end
    table.sort(classes, function(a, b) return a.name < b.name end)
end

function ns.Classes()
    if not classes then load_classes() end
    return classes
end

function ns.ClassName(file)
    if not classByFile then load_classes() end
    local class = classByFile[file]
    return class and class.name or file or ""
end

local function api_specs(classID)
    local list = {}
    if not (classID and GetNumSpecializationsForClassID and GetSpecializationInfoForClassID) then return list end
    for index = 1, GetNumSpecializationsForClassID(classID) or 0 do
        local id, name, _, icon = GetSpecializationInfoForClassID(classID, index)
        if id and name then list[#list + 1] = { id = id, name = name, icon = icon } end
    end
    return list
end

local function find_api_spec(list, name)
    for _, spec in ipairs(list) do
        if same_name(spec.name, name) then return spec end
    end
end

-- Specs of a class: { key, name, icon, id }. key is the English tree name from CLASS_SPECS; name, icon and id
-- come from the spec API when it knows a spec of that name, else from the fallback name and signature spell.
function ns.Specs(file)
    if specCache[file] then return specCache[file] end
    if not classByFile then load_classes() end
    local class = classByFile[file]
    local fromApi = api_specs(class and class.id)
    local list = {}
    for _, def in ipairs(ns.CLASS_SPECS[file] or {}) do
        local match = find_api_spec(fromApi, def.name)
        local _, icon = ns.SpellInfo(def.spell)
        list[#list + 1] = {
            key = def.name,
            id = match and match.id,
            name = match and match.name or def.name,
            icon = match and match.icon or icon,
        }
    end
    specCache[file] = list
    return list
end

function ns.Spec(file, key)
    if not key then return nil end
    for _, spec in ipairs(ns.Specs(file)) do
        if spec.key == key then return spec end
    end
end

function ns.SpecFromUser(file, info)
    if type(info) ~= "table" then return nil end
    for _, spec in ipairs(ns.Specs(file)) do
        if (spec.id and spec.id == info.spec) or same_name(info.specName, spec.key) or same_name(info.specName, spec.name) then
            return spec.key
        end
    end
end

function ns.SetSpellIcon(texture, icon)
    texture:SetTexture(icon)
    texture:SetTexCoord(unpack(ICON_CROP))
end

function ns.SetEntryIcon(texture, file, specKey)
    local spec = ns.Spec(file, specKey)
    if spec then
        ns.SetSpellIcon(texture, spec.icon)
    else
        UI.SetClassIcon(texture, file)
    end
end

function ns.EntryLabel(entry)
    return styx.ColoredName(entry.name or ns.ClassName(entry.class), entry.class)
end

function ns.SpecLabel(file, specKey)
    local spec = ns.Spec(file, specKey)
    local className = ns.ClassName(file)
    return spec and (spec.name .. " " .. className) or className
end

function ns.ShowTooltip(owner, title, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    for _, line in ipairs(lines or {}) do
        local color = line[2] or UI.colors.muted
        GameTooltip:AddLine(line[1], color[1], color[2], color[3], true)
    end
    GameTooltip:Show()
end

function ns.HideTooltip()
    GameTooltip:Hide()
end
