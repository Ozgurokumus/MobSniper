local addonName, NS = ...

local Abilities = {}
NS.Abilities = Abilities

-- Curated Classic / Vanilla WoW dungeon, raid & open-world mob skill/debuff database.
-- Keys are lowercase mob names; values are lists of canonical effect tags matching NS.MOB_EFFECT_PRESETS.
local BUILT_IN_MOBS = {
    -- Stratholme
    ["thuzadin shadowcaster"] = { "Silence", "Curse" },
    ["thuzadin necromancer"] = { "Fear", "Curse" },
    ["crimson battle mage"] = { "Polymorph", "Spell Lock" },
    ["crimson sorcerer"] = { "Polymorph", "Spell Lock" },
    ["crimson inquisitor"] = { "Silence", "Mana Burn" },
    ["crimson priest"] = { "Heal" },
    ["crimson monk"] = { "Stun", "Interrupt" },
    ["crimson defender"] = { "Stun", "Disarm" },
    ["crimson gallant"] = { "Heal", "Stun" },
    ["crimson guardsman"] = { "Disarm" },
    ["crimson rifleman"] = { "Root / Net" },
    ["shrieking banshee"] = { "Silence" },
    ["wailing banshee"] = { "Silence" },
    ["banshee"] = { "Silence" },
    ["skeletal guardian"] = { "Silence", "Fear" },
    ["black guard sentry"] = { "Disarm" },
    ["risen priest"] = { "Heal" },
    ["risen sorcerer"] = { "Polymorph", "Spell Lock" },
    ["risen battle mage"] = { "Polymorph", "Spell Lock" },
    ["risen inquisitor"] = { "Silence", "Mana Burn" },
    ["crypt beast"] = { "Poison", "Stun" },
    ["crypt crawler"] = { "Poison", "Root / Net" },
    ["ghoul ravener"] = { "Disease" },
    ["diseased ghoul"] = { "Disease" },
    ["plague ghoul"] = { "Disease" },
    ["venom belcher"] = { "Poison" },
    ["bile spewer"] = { "Disease", "Poison" },
    ["baroness anastari"] = { "Mind Control", "Silence" },
    ["maleki the pallid"] = { "Stun" },
    ["nerub'enkan"] = { "Root / Net", "Poison" },
    ["ramstein the gorger"] = { "Stun" },
    ["baron rivendare"] = { "Curse" },

    -- Scholomance
    ["scholomance adept"] = { "Polymorph", "Spell Lock" },
    ["scholomance necromancer"] = { "Fear", "Curse" },
    ["scholomance dark summoner"] = { "Curse" },
    ["scholomance occultist"] = { "Mana Burn", "Silence" },
    ["scholomance necrolyte"] = { "Fear", "Curse" },
    ["scholomance acolyte"] = { "Heal", "Fear" },
    ["scholomance handler"] = { "Enrage" },
    ["spectral researcher"] = { "Silence", "Mana Burn" },
    ["spectral tutor"] = { "Silence", "Mana Burn" },
    ["spectral teacher"] = { "Silence", "Mana Burn" },
    ["spectral projection"] = { "Silence" },
    ["dark shade"] = { "Silence" },
    ["blighted surge"] = { "Disease" },
    ["plagued hatchling"] = { "Disease" },
    ["risen aberration"] = { "Magic" },
    ["lady illucia barov"] = { "Fear", "Silence", "Curse" },
    ["instructor malicia"] = { "Heal" },
    ["darkmaster gandling"] = { "Curse" },
    ["rattlegore"] = { "Stun", "Disarm" },
    ["jandice barov"] = { "Curse" },

    -- Blackrock Depths
    ["shadowforge senator"] = { "Heal", "Silence" },
    ["anvilrage medic"] = { "Heal" },
    ["anvilrage officer"] = { "Heal", "Stun" },
    ["anvilrage marshal"] = { "Heal" },
    ["anvilrage reservist"] = { "Disarm" },
    ["anvilrage footman"] = { "Disarm" },
    ["anvilrage warden"] = { "Disarm", "Stun" },
    ["twilight emissary"] = { "Fear", "Heal" },
    ["twilight bodyguard"] = { "Stun" },
    ["doomforge arcanasmith"] = { "Polymorph", "Spell Lock" },
    ["weapon technician"] = { "Stun" },
    ["high interrogator gerstahn"] = { "Mana Burn", "Fear" },
    ["pyromancer loregrain"] = { "Heal" },
    ["general angerforge"] = { "Disarm", "Enrage" },
    ["emperor dagran thaurissan"] = { "Stun" },
    ["princess moira bronzebeard"] = { "Heal" },
    ["ambassador flamelash"] = { "Enrage" },

    -- LBRS / UBRS
    ["scarshield spellbinder"] = { "Polymorph", "Spell Lock", "Mana Burn" },
    ["scarshield warlock"] = { "Fear", "Curse" },
    ["scarshield quartermaster"] = { "Disarm" },
    ["blackhand dreadweaver"] = { "Curse", "Fear" },
    ["blackhand incarcerator"] = { "Root / Net", "Stun" },
    ["blackhand veteran"] = { "Disarm" },
    ["blackhand assassin"] = { "Poison", "Stun" },
    ["blackhand elite"] = { "Disarm", "Stun" },
    ["smolderthorn mystic"] = { "Heal", "Polymorph" },
    ["smolderthorn witch doctor"] = { "Polymorph", "Heal" },
    ["smolderthorn shadow hunter"] = { "Polymorph", "Silence" },
    ["smolderthorn shadow priest"] = { "Fear", "Heal" },
    ["spirestone mystic"] = { "Heal" },
    ["spirestone battle mage"] = { "Polymorph", "Spell Lock" },
    ["spirestone warlord"] = { "Enrage", "Stun" },
    ["spirestone ogre magus"] = { "Polymorph", "Enrage" },
    ["bloodaxe summoner"] = { "Fear" },
    ["bloodaxe warmonger"] = { "Disarm", "Enrage" },
    ["shadow hunter vosh'gajin"] = { "Polymorph", "Curse" },
    ["general drakkisath"] = { "Stun" },

    -- Dire Maul (East / West / North)
    ["gordok mage-lord"] = { "Polymorph", "Spell Lock" },
    ["gordok warlock"] = { "Fear", "Curse" },
    ["gordok captain"] = { "Stun", "Disarm" },
    ["gordok reaver"] = { "Disarm" },
    ["gordok bushwacker"] = { "Root / Net" },
    ["eldreth spirit"] = { "Silence" },
    ["eldreth apparition"] = { "Fear", "Silence" },
    ["eldreth sorcerer"] = { "Polymorph", "Spell Lock" },
    ["eldreth phantasm"] = { "Mana Burn" },
    ["eldreth seether"] = { "Enrage" },
    ["shen'dralar spirit"] = { "Silence" },
    ["arcane aberration"] = { "Mana Burn", "Magic" },
    ["mana remnant"] = { "Mana Burn" },
    ["warpwood stomper"] = { "Stun" },
    ["whip lasher"] = { "Root / Net", "Poison" },
    ["death lash"] = { "Poison", "Root / Net" },
    ["wildspawn trickster"] = { "Poison", "Stun" },
    ["wildspawn betrayer"] = { "Poison", "Disarm" },
    ["wildspawn felsworn"] = { "Curse", "Fear" },
    ["wildspawn hellcaller"] = { "Fear", "Curse" },
    ["wildspawn shadowstalker"] = { "Stun", "Poison" },
    ["alzzin the wildshaper"] = { "Disarm", "Stun", "Poison" },
    ["prince tortheldrin"] = { "Spell Lock", "Interrupt" },
    ["king gordok"] = { "Stun" },
    ["cho'rush the observer"] = { "Heal", "Polymorph", "Fear" },

    -- Sunken Temple
    ["atal'ai witch doctor"] = { "Polymorph", "Heal" },
    ["atal'ai priest"] = { "Heal" },
    ["atal'ai high priest"] = { "Heal", "Fear" },
    ["atal'ai deathwalker"] = { "Fear", "Curse" },
    ["atal'ai corpse eater"] = { "Disease" },
    ["hakkari frostwing"] = { "Stun" },
    ["dreamscythe"] = { "Sleep", "Poison" },
    ["weaver"] = { "Sleep", "Poison" },
    ["morphaz"] = { "Sleep", "Poison" },
    ["hazzas"] = { "Sleep", "Poison" },
    ["jammal'an the prophet"] = { "Polymorph", "Heal" },
    ["shade of eranikus"] = { "Sleep" },

    -- Maraudon
    ["noxxion"] = { "Poison" },
    ["celebras the cursed"] = { "Root / Net", "Poison" },
    ["landslide"] = { "Stun" },
    ["princess theradras"] = { "Fear", "Stun" },
    ["primordial behemoth"] = { "Stun" },
    ["cavern lurker"] = { "Poison", "Root / Net" },
    ["creeping sludge"] = { "Poison" },
    ["spewed larva"] = { "Disease" },
    ["putridus satyr"] = { "Curse", "Fear" },
    ["putridus trickster"] = { "Poison", "Stun" },
    ["shadowshard rumbler"] = { "Stun" },
    ["celebrian dryad"] = { "Root / Net", "Magic" },

    -- Zul'Farrak
    ["sandfury witch doctor"] = { "Polymorph", "Heal" },
    ["sandfury shadowcaster"] = { "Fear", "Curse" },
    ["sandfury blood drinker"] = { "Disease" },
    ["sandfury soul eater"] = { "Curse" },
    ["sul'lithuz broodling"] = { "Poison" },
    ["antu'sul"] = { "Heal", "Stun" },
    ["witch doctor zum'rah"] = { "Heal", "Polymorph" },
    ["shadowpriest sezz'ziz"] = { "Heal", "Fear", "Polymorph" },
    ["chief ukorz sandscalp"] = { "Enrage" },

    -- Scarlet Monastery
    ["scarlet adept"] = { "Heal" },
    ["scarlet chaplain"] = { "Heal" },
    ["scarlet cleric"] = { "Heal" },
    ["scarlet abbot"] = { "Heal" },
    ["scarlet diviner"] = { "Curse", "Sleep" },
    ["scarlet evoker"] = { "Spell Lock" },
    ["scarlet wizard"] = { "Polymorph" },
    ["scarlet sorcerer"] = { "Polymorph", "Spell Lock" },
    ["scarlet myrmidon"] = { "Enrage" },
    ["scarlet centurion"] = { "Disarm" },
    ["scarlet defender"] = { "Disarm", "Stun" },
    ["scarlet monk"] = { "Stun" },
    ["arcanist doan"] = { "Silence", "Polymorph" },
    ["herod"] = { "Enrage" },
    ["high inquisitor whitemane"] = { "Sleep", "Heal" },
    ["scarlet commander mograine"] = { "Stun" },

    -- Razorfen Kraul / Downs, Uldaman, Gnomeregan, Lower Dungeons
    ["death's head necromancer"] = { "Disease", "Curse" },
    ["death's head cultist"] = { "Fear", "Curse" },
    ["death's head acolyte"] = { "Heal", "Silence" },
    ["razorfen geomancer"] = { "Root / Net" },
    ["charlga razorflank"] = { "Root / Net", "Mana Burn" },
    ["amnennar the coldbringer"] = { "Fear" },
    ["tuten'kash"] = { "Curse", "Root / Net" },
    ["mordresh fire eye"] = { "Heal" },
    ["shadowforge geomancer"] = { "Root / Net" },
    ["stonevault geomancer"] = { "Root / Net" },
    ["earthen custodian"] = { "Stun" },
    ["dark iron agent"] = { "Polymorph", "Silence" },
    ["leprous assistant"] = { "Disease" },
    ["defias evoker"] = { "Heal", "Fear" },
    ["defias enchanter"] = { "Sleep", "Polymorph" },
    ["druid of the fang"] = { "Sleep", "Heal", "Nature Lock" },
    ["archmage arugal"] = { "Mind Control" },
    ["twilight elementalist"] = { "Sleep", "Root / Net" },

    -- Classic Raids (MC, BWL, ZG, AQ20, AQ40, Naxx)
    ["lucifron"] = { "Curse", "Mind Control" },
    ["magmadar"] = { "Fear", "Enrage" },
    ["gehennas"] = { "Curse" },
    ["shazzrah"] = { "Spell Lock", "Interrupt", "Magic" },
    ["sulfuron harbinger"] = { "Heal", "Silence" },
    ["flamewaker priest"] = { "Heal" },
    ["ancient core hound"] = { "Fear", "Stun", "Disease", "Poison" },
    ["blackwing spellbinder"] = { "Polymorph", "Spell Lock" },
    ["blackwing warlock"] = { "Fear", "Curse" },
    ["blackwing technician"] = { "Stun" },
    ["death talon wyrmkin"] = { "Sleep", "Polymorph" },
    ["nefarian"] = { "Fear" },
    ["hakkari priest"] = { "Heal", "Fear" },
    ["hakkari shadowcaster"] = { "Fear", "Mana Burn" },
    ["high priestess jeklik"] = { "Silence", "Fear", "Heal" },
    ["high priestess mar'li"] = { "Poison", "Stun" },
    ["high priest venoxis"] = { "Poison", "Heal" },
    ["jin'do the hexxer"] = { "Polymorph", "Curse" },
    ["hakkar"] = { "Mind Control", "Poison" },
    ["anubisath defender"] = { "Stun", "Fear" },
    ["anubisath sentinel"] = { "Mana Burn", "Silence" },
    ["anubisath warder"] = { "Silence", "Fear", "Root / Net" },
    ["qiraji mindslayer"] = { "Mind Control", "Mana Burn", "Fear" },
    ["qiraji brainwasher"] = { "Mind Control", "Mana Burn" },
    ["qiraji champion"] = { "Fear", "Stun" },
    ["obsidian eradicator"] = { "Mana Burn" },
    ["deathknight cavalier"] = { "Disarm" },
    ["necro knight"] = { "Silence", "Fear", "Polymorph" },
    ["loatheb"] = { "Curse", "Poison" },
    ["kel'thuzad"] = { "Mind Control" },

    -- Notable Open-World Mobs
    ["scarlet spellbinder"] = { "Polymorph", "Spell Lock" },
    ["scarlet archmage"] = { "Polymorph", "Spell Lock" },
    ["scarlet enchanter"] = { "Silence", "Sleep" },
    ["twilight keeper mayna"] = { "Silence", "Fear" },
    ["twilight prophet"] = { "Fear", "Heal" },
    ["twilight geolord"] = { "Root / Net", "Stun" },
    ["jadefire hellcaller"] = { "Fear", "Curse" },
    ["jadefire trickster"] = { "Poison", "Stun" },
    ["jadefire betrayer"] = { "Poison", "Disarm" },
    ["jadefire satyr"] = { "Curse" },
    ["winterfall shaman"] = { "Heal", "Nature Lock" },
    ["winterfall totemic"] = { "Heal", "Root / Net" },
    ["vilebranch witch doctor"] = { "Polymorph", "Heal" },
    ["vilebranch shadowcaster"] = { "Fear", "Curse" },
    ["spitelash siren"] = { "Silence", "Sleep", "Heal" },
    ["hatecrest siren"] = { "Silence", "Sleep", "Heal" },
    ["bloodwash siren"] = { "Silence", "Sleep" },
    ["windfury matriarch"] = { "Silence", "Heal" },
    ["bloodfeather matriarch"] = { "Silence", "Heal" },
    ["dustwind storm witch"] = { "Silence", "Nature Lock" },
    ["hive'ashi stinger"] = { "Poison", "Silence" },
    ["hive'zora wasp"] = { "Poison", "Stun" },
    ["hive'regal spitfire"] = { "Poison", "Silence" },
}

-- Archetype patterns for unlisted / WoW: Forever custom mobs.
-- Kept focused on clear caster/debuff archetypes to minimize false positives.
local MOB_NAME_PATTERNS = {
    { pattern = "banshee",      effects = { "Silence" } },
    { pattern = "silencer",     effects = { "Silence" } },
    { pattern = "spellbreaker", effects = { "Silence", "Spell Lock" } },
    { pattern = "spellbinder",  effects = { "Polymorph", "Spell Lock" } },
    { pattern = "inquisitor",   effects = { "Silence", "Mana Burn" } },
    { pattern = "siren",        effects = { "Silence", "Sleep" } },
    { pattern = "witch doctor", effects = { "Polymorph", "Heal" } },
    { pattern = "shadowpriest", effects = { "Fear", "Heal" } },
    { pattern = "shadow priest",effects = { "Fear", "Heal" } },
    { pattern = "mindslayer",   effects = { "Mind Control", "Mana Burn" } },
    { pattern = "brainwasher",  effects = { "Mind Control", "Mana Burn" } },
    { pattern = "necromancer",  effects = { "Fear", "Curse" } },
    { pattern = "necrolyte",    effects = { "Fear", "Curse" } },
    { pattern = "hellcaller",   effects = { "Fear", "Curse" } },
    { pattern = "warlock",      effects = { "Fear", "Curse" } },
    { pattern = "shadowcaster", effects = { "Fear", "Curse" } },
    { pattern = "battle mage",  effects = { "Polymorph", "Spell Lock" } },
    { pattern = "sorcerer",     effects = { "Polymorph", "Spell Lock" } },
    { pattern = "archmage",     effects = { "Polymorph", "Spell Lock" } },
    { pattern = "geomancer",    effects = { "Root / Net" } },
    { pattern = "cleric",       effects = { "Heal" } },
    { pattern = "medic",        effects = { "Heal" } },
    { pattern = "mender",       effects = { "Heal" } },
    { pattern = "healer",       effects = { "Heal" } },
    { pattern = "diseased",     effects = { "Disease" } },
    { pattern = "plagued",      effects = { "Disease" } },
    { pattern = "blighted",     effects = { "Disease" } },
    { pattern = "leprous",      effects = { "Disease" } },
    { pattern = "venom",        effects = { "Poison" } },
    { pattern = "viper",        effects = { "Poison" } },
}

-- Live spell-name patterns for auto-learning abilities whenever any mob casts/channels a skill.
local SPELL_EFFECT_PATTERNS = {
    { pattern = "silence",            effect = "Silence" },
    { pattern = "banshee wail",       effect = "Silence" },
    { pattern = "sonic burst",        effect = "Silence" },
    { pattern = "choking",            effect = "Silence" },
    { pattern = "muffle",             effect = "Silence" },
    { pattern = "strangulate",        effect = "Silence" },
    { pattern = "garrote",            effect = "Silence" },

    { pattern = "nature lock",        effect = "Nature Lock" },
    { pattern = "earth shock",        effect = "Nature Lock" },
    { pattern = "wind shear",         effect = "Nature Lock" },
    { pattern = "solar beam",         effect = "Nature Lock" },

    { pattern = "counterspell",       effect = "Spell Lock" },
    { pattern = "spell lock",         effect = "Spell Lock" },
    { pattern = "arcane torrent",     effect = "Spell Lock" },
    { pattern = "kick",               effect = "Interrupt" },
    { pattern = "pummel",             effect = "Interrupt" },
    { pattern = "shield bash",        effect = "Interrupt" },

    { pattern = "fear",               effect = "Fear" },
    { pattern = "psychic scream",     effect = "Fear" },
    { pattern = "bellowing roar",     effect = "Fear" },
    { pattern = "intimidating shout", effect = "Fear" },
    { pattern = "terrifying",         effect = "Fear" },
    { pattern = "howl of terror",     effect = "Fear" },
    { pattern = "panic",              effect = "Fear" },

    { pattern = "polymorph",          effect = "Polymorph" },
    { pattern = "hex",                effect = "Polymorph" },
    { pattern = "sheep",              effect = "Polymorph" },

    { pattern = "mind control",       effect = "Mind Control" },
    { pattern = "dominate mind",      effect = "Mind Control" },
    { pattern = "possess",            effect = "Mind Control" },
    { pattern = "charm",              effect = "Mind Control" },

    { pattern = "sleep",              effect = "Sleep" },
    { pattern = "hibernate",          effect = "Sleep" },
    { pattern = "slumber",            effect = "Sleep" },

    { pattern = "stun",               effect = "Stun" },
    { pattern = "hammer of justice",  effect = "Stun" },
    { pattern = "war stomp",          effect = "Stun" },
    { pattern = "concussion blow",    effect = "Stun" },
    { pattern = "kidney shot",        effect = "Stun" },
    { pattern = "cheap shot",         effect = "Stun" },
    { pattern = "bash",               effect = "Stun" },
    { pattern = "ice tomb",           effect = "Stun" },

    { pattern = "disarm",             effect = "Disarm" },

    { pattern = "entangling roots",   effect = "Root / Net" },
    { pattern = "web",                effect = "Root / Net" },
    { pattern = "net",                effect = "Root / Net" },
    { pattern = "frost nova",         effect = "Root / Net" },
    { pattern = "ensnare",            effect = "Root / Net" },

    { pattern = "mana burn",          effect = "Mana Burn" },
    { pattern = "drain mana",         effect = "Mana Burn" },
    { pattern = "viper sting",        effect = "Mana Burn" },

    { pattern = "heal",               effect = "Heal" },
    { pattern = "renew",              effect = "Heal" },
    { pattern = "rejuvenation",       effect = "Heal" },
    { pattern = "regrowth",           effect = "Heal" },
    { pattern = "holy light",         effect = "Heal" },

    { pattern = "enrage",             effect = "Enrage" },
    { pattern = "frenzy",             effect = "Enrage" },
    { pattern = "bloodlust",          effect = "Enrage" },

    { pattern = "poison",             effect = "Poison" },
    { pattern = "venom",              effect = "Poison" },
    { pattern = "curse",              effect = "Curse" },
    { pattern = "disease",            effect = "Disease" },
    { pattern = "plague",             effect = "Disease" },
    { pattern = "dispel",             effect = "Magic" },
    { pattern = "purge",              effect = "Magic" },
}

local builtInCache = {}

function Abilities.GetBuiltInEffects(mobName)
    if type(mobName) ~= "string" or mobName == "" then return nil end
    local lower = string.lower(mobName)
    local cached = builtInCache[lower]
    if cached ~= nil then
        return cached or nil
    end

    local exact = BUILT_IN_MOBS[lower]
    if exact then
        builtInCache[lower] = exact
        return exact
    end

    local matched = nil
    local seen = nil
    for _, entry in ipairs(MOB_NAME_PATTERNS) do
        if string.find(lower, entry.pattern, 1, true) then
            matched = matched or {}
            seen = seen or {}
            for _, eff in ipairs(entry.effects) do
                if not seen[eff] then
                    seen[eff] = true
                    matched[#matched + 1] = eff
                end
            end
        end
    end

    builtInCache[lower] = matched or false
    return matched
end

function Abilities.ClassifySpellName(spellName)
    if type(spellName) ~= "string" or spellName == "" then return nil end
    local lower = string.lower(spellName)
    local matched = nil
    local seen = nil
    for _, entry in ipairs(SPELL_EFFECT_PATTERNS) do
        if string.find(lower, entry.pattern, 1, true) then
            matched = matched or {}
            seen = seen or {}
            if not seen[entry.effect] then
                seen[entry.effect] = true
                matched[#matched + 1] = entry.effect
            end
        end
    end
    return matched
end
