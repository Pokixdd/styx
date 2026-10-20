local _, ns = ...

-- Talent trees per class in talent tab order. name is the English fallback and the key that plans and
-- AURAS use. spell is a signature spell of the tree: its icon is used when the spec API has no matching
-- spec, which is the case on WoW Forever (one spec per class there).
ns.CLASS_SPECS = {
    DRUID   = { { name = "Balance", spell = 8921 }, { name = "Feral", spell = 5487 }, { name = "Restoration", spell = 5185 } },
    HUNTER  = { { name = "Beast Mastery", spell = 1515 }, { name = "Marksmanship", spell = 1510 }, { name = "Survival", spell = 1495 } },
    MAGE    = { { name = "Arcane", spell = 1459 }, { name = "Fire", spell = 133 }, { name = "Frost", spell = 116 } },
    PALADIN = { { name = "Holy", spell = 635 }, { name = "Protection", spell = 465 }, { name = "Retribution", spell = 7294 } },
    PRIEST  = { { name = "Discipline", spell = 1243 }, { name = "Holy", spell = 2054 }, { name = "Shadow", spell = 589 } },
    ROGUE   = { { name = "Assassination", spell = 2098 }, { name = "Combat", spell = 53 }, { name = "Subtlety", spell = 1784 } },
    SHAMAN  = { { name = "Elemental", spell = 403 }, { name = "Enhancement", spell = 324 }, { name = "Restoration", spell = 331 } },
    WARLOCK = { { name = "Affliction", spell = 6789 }, { name = "Demonology", spell = 5500 }, { name = "Destruction", spell = 5740 } },
    WARRIOR = { { name = "Arms", spell = 12294 }, { name = "Fury", spell = 23881 }, { name = "Protection", spell = 23922 } },
}

-- Buffs and debuffs the planner tracks; each one covers the whole team (WoW Forever made party buffs raid-wide).
-- spell: resolved through C_Spell (IDs checked against the WoW Forever 1.60.1 client data), name: English
-- fallback. by: CLASS = true for any spec, or a list of spec names.
ns.AURAS = {
    buffs = {
        { spell = 16176, name = "Ancestral Healing", by = { SHAMAN = { "Restoration" } } },
        { spell = 14892, name = "Inspiration", by = { PRIEST = { "Holy", "Discipline" } } },
        { spell = 1459, name = "Arcane Intellect", by = { MAGE = true } },
        { spell = 6673, name = "Battle Shout", by = { WARRIOR = true } },
        { spell = 20217, name = "Blessing of Kings", by = { PALADIN = { "Protection" } } },
        { spell = 19977, name = "Blessing of Light", by = { PALADIN = true } },
        { spell = 19740, name = "Blessing of Might", by = { PALADIN = true } },
        { spell = 1038, name = "Blessing of Salvation", by = { PALADIN = true } },
        { spell = 19742, name = "Blessing of Wisdom", by = { PALADIN = true } },
        { spell = 14752, name = "Divine Spirit", by = { PRIEST = { "Discipline" } } },
        { spell = 8227, name = "Flametongue Totem", by = { SHAMAN = true } },
        { spell = 8835, name = "Grace of Air Totem", by = { SHAMAN = true } },
        { spell = 29166, name = "Innervate", by = { DRUID = true } },
        { spell = 17007, name = "Leader of the Pack", by = { DRUID = { "Feral" } } },
        { spell = 1126, name = "Mark of the Wild", by = { DRUID = true } },
        { spell = 24858, name = "Moonkin Form", by = { DRUID = { "Balance" } } },
        { spell = 10060, name = "Power Infusion", by = { PRIEST = { "Discipline" } } },
        { spell = 1243, name = "Power Word: Fortitude", by = { PRIEST = true } },
        { spell = 976, name = "Shadow Protection", by = { PRIEST = true } },
        { spell = 8075, name = "Strength of Earth Totem", by = { SHAMAN = true } },
        { spell = 19506, name = "Trueshot Aura", by = { HUNTER = { "Marksmanship" } } },
        { spell = 8512, name = "Windfury Totem", by = { SHAMAN = true } },
    },
    debuffs = {
        { spell = 704, name = "Curse of Recklessness", by = { WARLOCK = true } },
        { spell = 770, name = "Faerie Fire", by = { DRUID = true } },
        { spell = 1265899, name = "Dust Cloud", by = { HUNTER = true }, pet = true },
        { spell = 11723, name = "Curse of the Elements", by = { WARLOCK = true } },
        { spell = 5570, name = "Insect Swarm", by = { DRUID = { "Balance", "Restoration" } } },
        { spell = 3043, name = "Scorpid Sting", by = { HUNTER = true } },
        { spell = 1160, name = "Demoralizing Shout", by = { WARRIOR = true } },
        { spell = 9452, name = "Vindication", by = { PALADIN = { "Retribution" } } },
        { spell = 99, name = "Demoralizing Roar", by = { DRUID = { "Feral" } } },
        { spell = 24423, name = "Demoralizing Screech", by = { HUNTER = true }, pet = true },
        { spell = 8647, name = "Expose Armor", by = { ROGUE = true } },
        { spell = 7386, name = "Sunder Armor", by = { WARRIOR = true } },
        { spell = 6343, name = "Thunder Clap", by = { WARRIOR = true } },
    },
}
