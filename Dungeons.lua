local _, NS = ...
local Dungeons = {}
NS.Dungeons = Dungeons

local LOWER_SPIRE = "Lower Blackrock Spire"
local SPIRE_FLOORS = { "Tazz'Alor", "Skitterweb Tunnels", "Hordemar City", "Hall of Blackhand", "Halycon's Lair", "Chamber of Battle" }
local SPIRE_JOURNAL_ORDER = { 4, 3, 2, 1, 5, 6 }
-- Blizzard's floor texture IDs, indexed in map tile order. The six lower floors use the same sequence.
local SPIRE_TILE_OFFSETS = { 0, 4, 5, 6, 7, 8, 9, 10, 11, 1, 2, 3 }
-- The Final Tablets (4788): the tablets are in these bosses' rooms, with no exact Questie pin.
-- Legacy floor and boss anchors are documented in openmap-world/openmap's Forever DungeonBosses data.
local TABLET_QUEST = { [4788] = "The Final Tablets" }
local FIFTH_TABLET = { journalFloor = 3, floor = 2, x = 0.5533, y = 0.6926, landmark = "Shadow Hunter Vosh'gajin", relation = "behind", quests = TABLET_QUEST }
local SIXTH_TABLET = { journalFloor = 4, floor = 1, x = 0.5246, y = 0.5451, landmark = "War Master Voone", relation = "behind", quests = TABLET_QUEST }
-- Spire Spiders and egg sacs are found in the spider tunnels. Mark the boss room as an area reference.
local SKITTERWEB = { journalFloor = 3, floor = 2, x = 0.6207, y = 0.7414, landmark = "Mother Smolderweb", relation = "near" }
-- Bijou's Belongings (4982 / 5001): spawns in one of several spots in Hordemar City (bottom floor, orc/troll rooms).
local BIJOU_BELONGINGS = {
    journalFloor = 2, floor = 3, x = 0.3866, y = 0.5906,
    landmark = "Highlord Omokk", relation = "in Hordemar City (orc/troll rooms) near",
    quests = { [4982] = "Bijou's Belongings", [5001] = "Bijou's Belongings" },
}
local SPIRE_OBJECTS = {
    [175324] = BIJOU_BELONGINGS,
    [175325] = BIJOU_BELONGINGS,
    [175326] = BIJOU_BELONGINGS,
    [175327] = BIJOU_BELONGINGS,
    [175949] = FIFTH_TABLET,
    [175950] = SIXTH_TABLET,
    [175588] = SKITTERWEB,
    [175606] = SKITTERWEB,
}
local SPIRE_NPCS = {
    [10374] = SKITTERWEB,
    [10375] = SKITTERWEB,
}
local SPIRE_TARGET_NAMES = {
    ["bijousbelongings"] = BIJOU_BELONGINGS,
    ["fifthmosharutablet"] = FIFTH_TABLET,
    ["sixthmosharutablet"] = SIXTH_TABLET,
    ["spirespider"] = SKITTERWEB,
    ["spirespiderling"] = SKITTERWEB,
}

-- Explicit QuestieDB areaID -> ForeverDungeonJournal page overrides (handles "The ..." and renamed instances).
local AREA_TO_JOURNAL = {
    [1477] = "Sunken Temple",
    [16544] = "City of Dalaran",
    [16550] = "The Drowned City",
    [16554] = "Blackmaw Hold",
    [16611] = "Ruins of Lordaeron",
    [16620] = "Alcaz Prison",
    [16667] = "Shaper's Terrace",
    [16732] = "Excavation Site: Wetlands",
    [16842] = "Krol'dok Stronghold",
    [16919] = "Hall of Thanes",
}

-- QuestieDB multi-wing sub-areaIDs -> specific FDJ wing.
local WING_AREA_TO_JOURNAL = {
    [10001] = "Stratholme: Undead",
    [10008] = "Scarlet Monastery: Library",
    [10009] = "Scarlet Monastery: Armory",
    [10010] = "Scarlet Monastery: Cathedral",
    [10022] = "Dire Maul: North",
    [10023] = "Dire Maul: West",
    [10024] = "Dire Maul: West",
    [10025] = "Dire Maul: West",
    [10026] = "Dire Maul: East",
    [10027] = "Dire Maul: East",
}

local function MakeTileGrid(baseID)
    return {
        baseID, baseID + 4, baseID + 5, baseID + 6,
        baseID + 7, baseID + 8, baseID + 9, baseID + 10,
        baseID + 11, baseID + 1, baseID + 2, baseID + 3,
    }
end

-- Classic Raid fallback metadata (used when FDJ has no page for a raid or C_EncounterJournal omits Classic bosses).
-- Coordinates are normalized 0..1 on Blizzard's Classic instance UiMapIDs.
local CLASSIC_RAIDS = {
    [1977] = {
        name = "Zul'Gurub",
        levels = "60 Raid",
        entrances = { { 33, 53.89, 17.6 } },
        floors = {
            { uiMapID = 233, name = "Zul'Gurub", fileIDs = MakeTileGrid(515607) },
        },
        bosses = {
            { npcID = 14517, name = "High Priestess Jeklik", uiMapID = 233, x = 0.390, y = 0.730 },
            { npcID = 14507, name = "High Priest Venoxis", uiMapID = 233, x = 0.510, y = 0.537 },
            { npcID = 14510, name = "High Priestess Mar'li", uiMapID = 233, x = 0.470, y = 0.770 },
            { npcID = 11382, name = "Bloodlord Mandokir", uiMapID = 233, x = 0.605, y = 0.799 },
            { npcID = 14988, name = "Ohgan", uiMapID = 233, x = 0.605, y = 0.799, hint = "Companion of Bloodlord Mandokir" },
            { npcID = 15082, name = "Gri'lek", uiMapID = 233, x = 0.597, y = 0.460, hint = "Summoned at Edge of Madness" },
            { npcID = 15083, name = "Hazza'rah", uiMapID = 233, x = 0.597, y = 0.460, hint = "Summoned at Edge of Madness" },
            { npcID = 15084, name = "Renataki", uiMapID = 233, x = 0.597, y = 0.460, hint = "Summoned at Edge of Madness" },
            { npcID = 15085, name = "Wushoolay", uiMapID = 233, x = 0.597, y = 0.460, hint = "Summoned at Edge of Madness" },
            { npcID = 15114, name = "Gahz'ranka", uiMapID = 233, x = 0.535, y = 0.320, hint = "Fished up at Pagle's Pointe (Mudskunk Lure)" },
            { npcID = 14509, name = "High Priest Thekal", uiMapID = 233, x = 0.620, y = 0.340 },
            { npcID = 14515, name = "High Priestess Arlokk", uiMapID = 233, x = 0.476, y = 0.204 },
            { npcID = 11380, name = "Jin'do the Hexxer", uiMapID = 233, x = 0.316, y = 0.245 },
            { npcID = 14834, name = "Hakkar", uiMapID = 233, x = 0.499, y = 0.394 },
        },
    },
    [2717] = {
        name = "Molten Core",
        levels = "60 Raid",
        entrances = { { 51, 34.8, 85.3 }, { 46, 29.4, 38.3 } },
        floors = {
            { uiMapID = 232, name = "Molten Core", fileIDs = MakeTileGrid(448058) },
        },
        bosses = {
            { npcID = 12118, name = "Lucifron", uiMapID = 232, x = 0.659, y = 0.375 },
            { npcID = 11982, name = "Magmadar", uiMapID = 232, x = 0.694, y = 0.237 },
            { npcID = 12259, name = "Gehennas", uiMapID = 232, x = 0.331, y = 0.485 },
            { npcID = 12057, name = "Garr", uiMapID = 232, x = 0.315, y = 0.690 },
            { npcID = 12264, name = "Shazzrah", uiMapID = 232, x = 0.558, y = 0.853 },
            { npcID = 12056, name = "Baron Geddon", uiMapID = 232, x = 0.524, y = 0.776 },
            { npcID = 12098, name = "Sulfuron Harbinger", uiMapID = 232, x = 0.828, y = 0.826 },
            { npcID = 11988, name = "Golemagg the Incinerator", uiMapID = 232, x = 0.689, y = 0.576 },
            { npcID = 12018, name = "Majordomo Executus", uiMapID = 232, x = 0.842, y = 0.653 },
            { npcID = 11502, name = "Ragnaros", uiMapID = 232, x = 0.562, y = 0.534 },
        },
    },
    [2677] = {
        name = "Blackwing Lair",
        levels = "60 Raid",
        entrances = { { 51, 34.8, 85.3 }, { 46, 29.4, 38.3 } },
        floors = {
            { uiMapID = 287, name = "Dragonmaw Garrison", fileIDs = MakeTileGrid(447770) },
            { uiMapID = 288, name = "Halls of Strife", fileIDs = MakeTileGrid(447782) },
            { uiMapID = 289, name = "Crimson Laboratories", fileIDs = MakeTileGrid(447794) },
            { uiMapID = 290, name = "Nefarian's Lair", fileIDs = MakeTileGrid(447806) },
        },
        bosses = {
            { npcID = 12435, name = "Razorgore the Untamed", uiMapID = 287, x = 0.419, y = 0.602 },
            { npcID = 13020, name = "Vaelastrasz the Corrupt", uiMapID = 287, x = 0.333, y = 0.275 },
            { npcID = 12017, name = "Broodlord Lashlayer", uiMapID = 288, x = 0.560, y = 0.780 },
            { npcID = 11983, name = "Firemaw", uiMapID = 289, x = 0.501, y = 0.616 },
            { npcID = 14601, name = "Ebonroc", uiMapID = 289, x = 0.462, y = 0.427 },
            { npcID = 11981, name = "Flamegor", uiMapID = 289, x = 0.348, y = 0.209 },
            { npcID = 14020, name = "Chromaggus", uiMapID = 290, x = 0.355, y = 0.371 },
            { npcID = 11583, name = "Nefarian", uiMapID = 290, x = 0.704, y = 0.725 },
            { npcID = 10162, name = "Lord Victor Nefarius", uiMapID = 290, x = 0.704, y = 0.725, hint = "Starts the Nefarian encounter" },
        },
    },
    [3429] = {
        name = "Ruins of Ahn'Qiraj",
        levels = "60 Raid",
        entrances = { { 1377, 28.6, 92.3 } },
        floors = {
            { uiMapID = 247, name = "Ruins of Ahn'Qiraj", fileIDs = MakeTileGrid(449748) },
        },
        bosses = {
            { npcID = 15348, name = "Kurinnaxx", uiMapID = 247, x = 0.564, y = 0.357 },
            { npcID = 15341, name = "General Rajaxx", uiMapID = 247, x = 0.584, y = 0.491 },
            { npcID = 15340, name = "Moam", uiMapID = 247, x = 0.698, y = 0.620 },
            { npcID = 15370, name = "Buru the Gorger", uiMapID = 247, x = 0.617, y = 0.905 },
            { npcID = 15369, name = "Ayamiss the Hunter", uiMapID = 247, x = 0.329, y = 0.361 },
            { npcID = 15339, name = "Ossirian the Unscarred", uiMapID = 247, x = 0.429, y = 0.696 },
        },
    },
    [3428] = {
        name = "Temple of Ahn'Qiraj",
        levels = "60 Raid",
        entrances = { { 1377, 28.6, 92.3 } },
        floors = {
            { uiMapID = 319, name = "The Hive Undergrounds", fileIDs = MakeTileGrid(450110) },
            { uiMapID = 320, name = "The Temple Gates", fileIDs = MakeTileGrid(450122) },
            { uiMapID = 321, name = "Vault of C'Thun", fileIDs = MakeTileGrid(450134) },
        },
        bosses = {
            { npcID = 15263, name = "The Prophet Skeram", uiMapID = 319, x = 0.621, y = 0.224 },
            { npcID = 15511, name = "Lord Kri", uiMapID = 319, x = 0.722, y = 0.179, hint = "Silithid Royalty" },
            { npcID = 15543, name = "Princess Yauj", uiMapID = 319, x = 0.722, y = 0.179, hint = "Silithid Royalty" },
            { npcID = 15544, name = "Vem", uiMapID = 319, x = 0.722, y = 0.179, hint = "Silithid Royalty" },
            { npcID = 15516, name = "Battleguard Sartura", uiMapID = 319, x = 0.446, y = 0.336 },
            { npcID = 15510, name = "Fankriss the Unyielding", uiMapID = 319, x = 0.435, y = 0.504 },
            { npcID = 15299, name = "Viscidus", uiMapID = 319, x = 0.285, y = 0.497 },
            { npcID = 15509, name = "Princess Huhuran", uiMapID = 319, x = 0.302, y = 0.819 },
            { npcID = 15517, name = "Ouro", uiMapID = 319, x = 0.605, y = 0.697 },
            { npcID = 15275, name = "Emperor Vek'nilash", uiMapID = 320, x = 0.458, y = 0.522, hint = "Twin Emperors" },
            { npcID = 15276, name = "Emperor Vek'lor", uiMapID = 320, x = 0.458, y = 0.522, hint = "Twin Emperors" },
            { npcID = 15727, name = "C'Thun", uiMapID = 321, x = 0.571, y = 0.625 },
            { npcID = 15589, name = "Eye of C'Thun", uiMapID = 321, x = 0.571, y = 0.625, hint = "Phase 1 of C'Thun" },
        },
    },
    [3456] = {
        name = "Naxxramas",
        levels = "60 Raid",
        entrances = { { 139, 34.25, 19.45 } },
        floors = {
            { uiMapID = 162, name = "The Construct Quarter" },
            { uiMapID = 163, name = "The Arachnid Quarter" },
            { uiMapID = 164, name = "The Military Quarter" },
            { uiMapID = 165, name = "The Plague Quarter" },
            { uiMapID = 166, name = "The Lower Necropolis" },
            { uiMapID = 167, name = "The Upper Necropolis" },
        },
        bosses = {
            { npcID = 16028, name = "Patchwerk", uiMapID = 162, x = 0.616, y = 0.523 },
            { npcID = 15931, name = "Grobbulus", uiMapID = 162, x = 0.459, y = 0.439 },
            { npcID = 15932, name = "Gluth", uiMapID = 162, x = 0.539, y = 0.417 },
            { npcID = 15928, name = "Thaddius", uiMapID = 162, x = 0.265, y = 0.146 },
            { npcID = 15929, name = "Stalagg", uiMapID = 162, x = 0.265, y = 0.146, hint = "Thaddius encounter" },
            { npcID = 15930, name = "Feugen", uiMapID = 162, x = 0.265, y = 0.146, hint = "Thaddius encounter" },
            { npcID = 15956, name = "Anub'Rekhan", uiMapID = 163, x = 0.306, y = 0.466 },
            { npcID = 15953, name = "Grand Widow Faerlina", uiMapID = 163, x = 0.440, y = 0.359 },
            { npcID = 15952, name = "Maexxna", uiMapID = 163, x = 0.685, y = 0.152 },
            { npcID = 16061, name = "Instructor Razuvious", uiMapID = 164, x = 0.674, y = 0.595 },
            { npcID = 16060, name = "Gothik the Harvester", uiMapID = 164, x = 0.427, y = 0.454 },
            { npcID = 16062, name = "Highlord Mograine", uiMapID = 164, x = 0.302, y = 0.766, hint = "The Four Horsemen" },
            { npcID = 16063, name = "Sir Zeliek", uiMapID = 164, x = 0.302, y = 0.766, hint = "The Four Horsemen" },
            { npcID = 16064, name = "Thane Korth'azz", uiMapID = 164, x = 0.302, y = 0.766, hint = "The Four Horsemen" },
            { npcID = 16065, name = "Lady Blaumeux", uiMapID = 164, x = 0.302, y = 0.766, hint = "The Four Horsemen" },
            { npcID = 15954, name = "Noth the Plaguebringer", uiMapID = 165, x = 0.347, y = 0.562 },
            { npcID = 15936, name = "Heigan the Unclean", uiMapID = 165, x = 0.498, y = 0.454 },
            { npcID = 16011, name = "Loatheb", uiMapID = 165, x = 0.757, y = 0.282 },
            { npcID = 15989, name = "Sapphiron", uiMapID = 167, x = 0.565, y = 0.671 },
            { npcID = 15990, name = "Kel'Thuzad", uiMapID = 167, x = 0.366, y = 0.224 },
        },
    },
}

local classicRaidByNPC, classicRaidByName, classicRaidByKey = {}, {}, {}
for areaID, raid in pairs(CLASSIC_RAIDS) do
    raid.areaID = areaID
    local rKey = string.lower(raid.name):gsub("[%s%p]", "")
    classicRaidByKey[rKey] = raid
    for _, b in ipairs(raid.bosses) do
        local entry = { raid = raid, boss = b }
        if b.npcID then classicRaidByNPC[b.npcID] = entry end
        if b.name then classicRaidByName[string.lower(b.name)] = entry end
    end
end

local function Read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    if ok and not (issecretvalue and issecretvalue(value)) then return value end
end

local function IsMapID(id)
    return type(id) == "number" and id > 0
end

local function GetMapInfo(id)
    if IsMapID(id) then return Read(C_Map and C_Map.GetMapInfo, id) end
end

local function IsNativeDungeon(info)
    local dungeonType = Enum and Enum.UIMapType and Enum.UIMapType.Dungeon
    return info and dungeonType and info.mapType == dungeonType
end

local function GetNativeFloors(id, isDungeonArea)
    local info = GetMapInfo(id)
    if not info then return {} end
    local group = Read(C_Map and C_Map.GetMapGroupID, id)
    local members = group and Read(C_Map and C_Map.GetMapGroupMembersInfo, group)
    local floors = {}
    -- Verified dungeon areas may use Micro or Zone mapTypes (e.g., outdoor instances like Zul'Gurub or AQ20).
    local microType = Enum and Enum.UIMapType and Enum.UIMapType.Micro
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone
    if not IsNativeDungeon(info) and not (isDungeonArea and ((microType and info.mapType == microType) or (zoneType and info.mapType == zoneType))) then
        return floors
    end
    for _, member in ipairs(type(members) == "table" and members or {}) do
        if IsMapID(member.mapID) then
            floors[#floors + 1] = { uiMapID = member.mapID, name = member.name, order = member.relativeHeightIndex or 0 }
        end
    end
    if #floors == 0 then
        return { { uiMapID = id, name = info.name, order = 0, index = 1, key = "native:" .. id } }
    end
    table.sort(floors, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.uiMapID < b.uiMapID
    end)
    for i, floor in ipairs(floors) do
        floor.index = i
        floor.key = "native:" .. floor.uiMapID
    end
    return floors
end

local function JournalNameKey(name)
    return type(name) == "string" and string.lower(name):gsub("[%s%p]", "") or nil
end

local function JournalBaseNameKey(name)
    if type(name) ~= "string" then return nil end
    local stripped = name:gsub("^[Tt][Hh][Ee]%s+", "")
    return JournalNameKey(stripped)
end

local function RegisterKeyVariants(tbl, name, value, allowConflictFalse)
    for _, key in ipairs({ JournalNameKey(name), JournalBaseNameKey(name) }) do
        if key and key ~= "" then
            if allowConflictFalse then
                if tbl[key] ~= value then tbl[key] = tbl[key] == nil and value or false end
            elseif tbl[key] == nil then
                tbl[key] = value
            end
        end
    end
end

local function LookupJournalName(names, name)
    if not names or type(name) ~= "string" then return nil end
    local k1 = JournalNameKey(name)
    if k1 and names[k1] then return names[k1] end
    local k2 = JournalBaseNameKey(name)
    if k2 and names[k2] then return names[k2] end
    return nil
end

local ejEncountersCache = {}
local function GetNativeEncounterPins(uiMapID)
    if not IsMapID(uiMapID) then return nil end
    local cached = ejEncountersCache[uiMapID]
    if cached ~= nil then return cached or nil end
    if not C_EncounterJournal or type(C_EncounterJournal.GetEncountersOnMap) ~= "function" then
        ejEncountersCache[uiMapID] = false
        return nil
    end
    local pins = Read(C_EncounterJournal.GetEncountersOnMap, uiMapID)
    if type(pins) ~= "table" or #pins == 0 then
        ejEncountersCache[uiMapID] = false
        return nil
    end
    local byName = {}
    for _, pin in ipairs(pins) do
        local eid = pin and pin.encounterID
        local x, y = pin and pin.mapX, pin and pin.mapY
        if type(eid) == "number" and eid > 0 and type(x) == "number" and type(y) == "number" and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            local encName = Read(EJ_GetEncounterInfo, eid)
            if type(encName) == "string" and encName ~= "" then
                byName[string.lower(encName)] = { uiMapID = uiMapID, x = x, y = y, name = encName }
            end
            if type(EJ_GetCreatureInfo) == "function" then
                for ci = 1, 8 do
                    local okC, _, cName = pcall(EJ_GetCreatureInfo, ci, eid)
                    if not okC or (issecretvalue and issecretvalue(cName)) or type(cName) ~= "string" or cName == "" then break end
                    byName[string.lower(cName)] = byName[string.lower(cName)] or { uiMapID = uiMapID, x = x, y = y, name = cName }
                end
            end
        end
    end
    ejEncountersCache[uiMapID] = next(byName) and byName or false
    return ejEncountersCache[uiMapID] or nil
end

local nativeMapsByName
local function FindNativeMap(name)
    local dungeonType = Enum and Enum.UIMapType and Enum.UIMapType.Dungeon
    if not nativeMapsByName and dungeonType then
        local maps = Read(C_Map and C_Map.GetMapChildrenInfo, 947, dungeonType, true)
        if type(maps) == "table" and #maps > 0 then
            nativeMapsByName = {}
            for _, map in ipairs(maps) do
                local key = JournalNameKey(map.name)
                if key and IsMapID(map.mapID) then
                    local prior = nativeMapsByName[key]
                    -- Identical floor labels can be shared by entirely different instances.
                    if prior == nil then nativeMapsByName[key] = map.mapID
                    elseif prior ~= map.mapID then nativeMapsByName[key] = false end
                end
            end
        end
    end
    return nativeMapsByName and nativeMapsByName[JournalNameKey(name)] or nil
end

local journalMaps, journalPins, journalDBRef, journalRunLogRef, journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks, journalTrashWings, journalTrashNPCWings, journalQuestsByItem

local function NormalizeItemKey(name)
    if type(name) ~= "string" or name == "" then return nil end
    local low = string.lower(name):match("^%s*(.-)%s*$")
    if not low or low == "" then return nil end
    return low:gsub("%s+fragment$", ""):gsub("%s+shard$", ""):gsub("%s+cluster$", "")
end

-- Approximate multi-point room areas for Classic dungeon trash families (QuestieDB stores no interior coordinates).
-- Coordinates use ForeverDungeonJournal's exact floor/normalized (0..1) map space.
local DUNGEON_TRASH_ZONES = {
    ["Stratholme: Living"] = {
        { patterns = { "crimson", "scarlet" }, hint = "Scarlet Bastion (Crusaders' Square -> Hall of Lights)",
            pts = { {1, 0.36, 0.37}, {1, 0.30, 0.41}, {1, 0.17, 0.48}, {1, 0.25, 0.62}, {1, 0.27, 0.74}, {1, 0.21, 0.80} } },
        { patterns = { "banshee" }, hint = "Festival Lane & Crusaders' Square outskirts",
            pts = { {1, 0.62, 0.45}, {1, 0.60, 0.34}, {1, 0.48, 0.36} } },
        { patterns = { "ghoul", "skeletal", "skeleton", "plague", "gargoyle", "rockwing", "spectral", "ghostly", "citizen", "ravener", "fleshflayer", "mindless", "eye of naxxramas" },
            hint = "Main Gate streets & Festival Lane",
            pts = { {1, 0.62, 0.76}, {1, 0.58, 0.56}, {1, 0.61, 0.35}, {1, 0.70, 0.24} } },
    },
    ["Stratholme: Undead"] = {
        { patterns = { "banshee" }, hint = "Baroness Anastari's Ziggurat & Gauntlet",
            pts = { {1, 0.74, 0.47}, {1, 0.67, 0.48}, {1, 0.66, 0.66} } },
        { patterns = { "thuzadin", "black guard", "acolyte", "necromancer", "shadowcaster" },
            hint = "Ziggurats (Anastari / Nerub'enkan / Maleki)",
            pts = { {1, 0.74, 0.47}, {1, 0.58, 0.46}, {1, 0.67, 0.23} } },
        { patterns = { "crypt" }, hint = "Nerub'enkan's Ziggurat & Service Gate streets",
            pts = { {1, 0.57, 0.46}, {1, 0.63, 0.55}, {1, 0.62, 0.72} } },
        { patterns = { "bile", "venom", "patchwork", "abomination", "slaughter" },
            hint = "Slaughter Square (before Baron Rivendare)",
            pts = { {1, 0.46, 0.20}, {1, 0.52, 0.20}, {1, 0.42, 0.20} } },
        { patterns = { "ghoul", "gargoyle", "rockwing", "skeletal", "skeleton", "plague", "spectral", "ravener", "fleshflayer", "undead", "eye of naxxramas" },
            hint = "Service Gate streets & Elders' Square",
            pts = { {1, 0.66, 0.78}, {1, 0.65, 0.52}, {1, 0.58, 0.24} } },
    },
    ["Scholomance"] = {
        { patterns = { "ghoul", "diseased", "plague", "neophyte", "acolyte", "summoner", "adept", "necromancer", "dark shade", "spectral" },
            hint = "Reliquary, Viewing Room & Great Ossuary (Floors 2-3)",
            pts = { {2, 0.48, 0.55}, {2, 0.68, 0.52}, {2, 0.46, 0.65}, {3, 0.50, 0.35} } },
        { patterns = { "risen", "bone", "skeletal", "skeleton", "construct", "reanimated", "rattlegore" },
            hint = "The Great Ossuary & Chamber of Summoning (Floors 2-3)",
            pts = { {3, 0.36, 0.60}, {3, 0.52, 0.24}, {2, 0.49, 0.28} } },
        { patterns = { "student", "scholar", "darkmaster", "barov", "whelp", "dragon", "unstable" },
            hint = "Viewing Room & Headmaster's Study (Floors 2 & 4)",
            pts = { {2, 0.46, 0.65}, {4, 0.68, 0.30}, {4, 0.42, 0.85} } },
    },
    ["Dire Maul: East"] = {
        { patterns = { "lasher", "whip", "phase", "fel lash", "warpwood", "treant" },
            hint = "Conservatory & Warpwood Quarter",
            pts = { {1, 0.35, 0.45}, {1, 0.58, 0.45}, {2, 0.55, 0.55} } },
        { patterns = { "wildspawn", "satyr", "imp", "death lash" },
            hint = "Conservatory & Shrine of Eldretharr",
            pts = { {1, 0.45, 0.48}, {2, 0.57, 0.72}, {2, 0.56, 0.34} } },
    },
    ["Dire Maul: West"] = {
        { patterns = { "treant", "petrified", "ironbark", "protector", "tendris" },
            hint = "Capital Gardens (Floor 1)",
            pts = { {1, 0.34, 0.54}, {1, 0.55, 0.52}, {1, 0.24, 0.72} } },
        { patterns = { "eldreth", "shen'dralar", "ghost", "spectre", "spirit", "phantasm", "apparition" },
            hint = "Court of the Highborne (Floor 2)",
            pts = { {2, 0.34, 0.45}, {2, 0.33, 0.22} } },
        { patterns = { "arcane", "mana", "residual", "monstrosity", "aberration", "nether" },
            hint = "Prison of Immol'thar (Floor 3)",
            pts = { {3, 0.35, 0.57}, {3, 0.50, 0.38} } },
    },
    ["Dire Maul: North"] = {
        { patterns = { "gordok", "ogre", "mastiff", "hyena", "bug" },
            hint = "Gordok Commons courtyard & halls",
            pts = { {1, 0.65, 0.72}, {1, 0.49, 0.76}, {1, 0.30, 0.54}, {1, 0.31, 0.28} } },
    },
    ["Lower Blackrock Spire"] = {
        { patterns = { "spirestone" }, hint = "Hordemar City (Ogre area, Floor 2)",
            pts = { {2, 0.48, 0.58}, {2, 0.37, 0.59} } },
        { patterns = { "smolderthorn" }, hint = "Tazz'Alor (Troll area, Floors 3-4)",
            pts = { {3, 0.55, 0.69}, {4, 0.52, 0.56} } },
        { patterns = { "spire spider" }, hint = "Skitterweb Tunnels (Floor 3)",
            pts = { {3, 0.63, 0.73}, {3, 0.66, 0.71} } },
        { patterns = { "bloodaxe", "worg" }, hint = "The Storehouse & Halycon's Lair (Floors 5-6)",
            pts = { {5, 0.52, 0.84}, {5, 0.39, 0.82}, {6, 0.46, 0.60} } },
        { patterns = { "firebrand" }, hint = "Hordemar City & Upper LBRS (Floors 1-2)",
            pts = { {1, 0.48, 0.48}, {2, 0.52, 0.55} } },
    },
    ["Upper Blackrock Spire"] = {
        { patterns = { "rage talon", "dragonspawn", "chromatic", "rookery", "whelp", "blackhand", "scarshield" },
            hint = "Hall of Binding, Rookery & Hall of Blackhand",
            pts = { {1, 0.22, 0.41}, {1, 0.45, 0.44}, {1, 0.61, 0.42}, {1, 0.52, 0.70} } },
    },
    ["Blackrock Depths"] = {
        { patterns = { "guzzler", "grim", "patron", "brawler" }, hint = "The Grim Guzzler tavern (Floor 2)",
            pts = { {2, 0.49, 0.60} } },
        { patterns = { "anvilrage", "shadowforge", "twilight", "fireguard", "molten", "doomforge", "weapon technician", "dark iron", "arena", "bloodhound" },
            hint = "Detention Block & Shadowforge City (Floors 1-2)",
            pts = { {1, 0.50, 0.70}, {1, 0.55, 0.40}, {2, 0.42, 0.74}, {2, 0.54, 0.48} } },
    },
    ["Scarlet Monastery: Graveyard"] = {
        { patterns = { "scarlet", "torturer", "sentry", "scryer" }, hint = "Torture Chambers (East wing)",
            pts = { {1, 0.76, 0.70}, {1, 0.72, 0.60} } },
        { patterns = { "spirit", "dead", "phantasm", "haunting", "anguished", "unfettered", "ghoul", "skeleton" },
            hint = "Graveyard & Crypts (West wing)",
            pts = { {1, 0.48, 0.58}, {1, 0.28, 0.57} } },
    },
    ["Scarlet Monastery: Library"] = {
        { patterns = { "scarlet", "hound", "monk", "chaplain" }, hint = "Library Cloister & Gallery of Treasures",
            pts = { {1, 0.30, 0.80}, {1, 0.55, 0.78}, {1, 0.80, 0.74} } },
    },
    ["Scarlet Monastery: Armory"] = {
        { patterns = { "scarlet", "myrmidon", "defender" }, hint = "Armory Halls & Hall of Champions",
            pts = { {1, 0.61, 0.72}, {1, 0.68, 0.42}, {1, 0.78, 0.16} } },
    },
    ["Scarlet Monastery: Cathedral"] = {
        { patterns = { "scarlet", "myrmidon", "defender", "chaplain", "monk" }, hint = "Cathedral Courtyard & Chapel",
            pts = { {1, 0.56, 0.66}, {1, 0.51, 0.44}, {1, 0.49, 0.24} } },
    },
    ["Zul'Farrak"] = {
        { patterns = { "sandfury", "zul'farrak", "scarab", "basilisk", "hydra" }, hint = "Zul'Farrak Plaza & Pyramid",
            pts = { {1, 0.56, 0.55}, {1, 0.44, 0.30}, {1, 0.32, 0.24} } },
    },
    ["Sunken Temple"] = {
        { patterns = { "atal'ai", "hakkar", "mummified", "troll", "ooze" }, hint = "Hall of Masks & Pit of Refuse",
            pts = { {1, 0.50, 0.45}, {1, 0.28, 0.45}, {1, 0.72, 0.45} } },
        { patterns = { "whelp", "wyrmkin", "scalebane", "drake", "dragon" }, hint = "Lair of the Chosen (Dragonkin ring)",
            pts = { {1, 0.50, 0.38}, {1, 0.50, 0.84}, {1, 0.65, 0.85} } },
    },
    ["Maraudon"] = {
        { patterns = { "noxious", "spewed", "lasher", "vine", "dryad", "celebras", "satyr" }, hint = "Wicked Grotto & Foulspore Cavern (Floor 1)",
            pts = { {1, 0.36, 0.20}, {1, 0.26, 0.45}, {1, 0.35, 0.72} } },
        { patterns = { "subterranean", "primordial", "rock", "elemental", "cavern", "hydra", "snapjaw" }, hint = "Earth Song Falls (Floor 2)",
            pts = { {2, 0.38, 0.48}, {2, 0.44, 0.72}, {2, 0.28, 0.78} } },
    },
    ["Uldaman"] = {
        { patterns = { "stonevault", "trogg", "shadowforge", "earthen", "golem", "basilisk", "scorpid" }, hint = "Hall of the Crafters & Digsite (Floor 1)",
            pts = { {1, 0.55, 0.74}, {1, 0.42, 0.52}, {1, 0.26, 0.32} } },
    },
    ["Razorfen Downs"] = {
        { patterns = { "death's head", "splinterbone", "withered", "tomb", "frozen", "skeletal" }, hint = "The Murder Pens & Mound",
            pts = { {1, 0.48, 0.32}, {1, 0.72, 0.44}, {1, 0.42, 0.60} } },
    },
    ["Shadowfang Keep"] = {
        { patterns = { "worgen", "bleak", "haunted", "shadowfang", "lupine", "son of arugal", "slavering" }, hint = "Courtyard & Keep Halls (Floors 1-2)",
            pts = { {1, 0.48, 0.64}, {1, 0.30, 0.54}, {2, 0.60, 0.66} } },
    },
    ["The Deadmines"] = {
        { patterns = { "defias", "goblin", "miner", "pirate", "squallshaper", "blackguard" }, hint = "Mast Room, Foundry & Ironclad Cove (Floors 1-2)",
            pts = { {1, 0.44, 0.68}, {2, 0.28, 0.66}, {2, 0.58, 0.36} } },
    },
    ["Wailing Caverns"] = {
        { patterns = { "druid of the fang", "deviate", "ectoplasm", "nightmare" }, hint = "Wailing Caverns Tunnels",
            pts = { {1, 0.32, 0.42}, {1, 0.58, 0.55}, {1, 0.78, 0.42} } },
    },
    ["Blackfathom Deeps"] = {
        { patterns = { "blackfathom", "twilight", "aku'mai", "blindlight", "fallenroot" }, hint = "Pool of Ask'ar & Moonshrine Ruins (Floors 1-2)",
            pts = { {1, 0.34, 0.52}, {2, 0.46, 0.74}, {2, 0.74, 0.84} } },
    },
    ["Ragefire Chasm"] = {
        { patterns = { "searing blade", "ragefire", "molten", "earthborer" }, hint = "Ragefire Chasm Caverns",
            pts = { {1, 0.54, 0.42}, {1, 0.40, 0.64}, {1, 0.38, 0.82} } },
    },
    ["The Stockade"] = {
        { patterns = { "defias" }, hint = "Stockade Cell Blocks",
            pts = { {1, 0.50, 0.46}, {1, 0.32, 0.38}, {1, 0.72, 0.42} } },
    },
}

local function MatchDungeonTrashZone(journalName, lowerName)
    local rules = journalName and lowerName and DUNGEON_TRASH_ZONES[journalName]
    if not rules then return nil end
    for _, rule in ipairs(rules) do
        for _, pat in ipairs(rule.patterns) do
            if string.find(lowerName, pat, 1, true) then
                return rule
            end
        end
    end
    return nil
end

local function GetJournalIndex(journal)
    if not journal or type(journal.DUNGEON_MAPS) ~= "table" then return nil, nil end
    if journalMaps == journal.DUNGEON_MAPS and journalPins == journal.MAP_QUEST_PINS
        and journalDBRef == journal.DB and journalRunLogRef == journal.RunLogWingTrash then
        return journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks, journalTrashWings, journalTrashNPCWings, journalQuestsByItem
    end
    journalMaps, journalPins, journalDBRef, journalRunLogRef = journal.DUNGEON_MAPS, journal.MAP_QUEST_PINS, journal.DB, journal.RunLogWingTrash
    journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks, journalTrashWings, journalTrashNPCWings, journalQuestsByItem = {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}

    local function IndexTarget(index, key, dungeon, point, quests)
        if key == nil or key == "" then return end
        local targets = index[key] or {}
        local entry = targets[dungeon]
        if not entry then
            entry = { spots = {}, quests = {}, seen = {} }
            targets[dungeon] = entry
        end
        local coord = string.format("%d:%.5f:%.5f:%d:%d", point.floor, point.x, point.y, point.npcID or 0, point.objectID or 0)
        if not entry.seen[coord] then
            entry.seen[coord] = true
            entry.spots[#entry.spots + 1] = point
        end
        for _, quest in ipairs(quests or {}) do
            if type(quest.id) == "number" and quest.id > 0 and type(quest.name) == "string" then
                entry.quests[quest.id] = quest.name
            end
        end
        index[key] = targets
    end

    local function AddTarget(name, dungeon, spot, quests, npcID, objectID)
        local x, y = spot.x, spot.y
        if not journalMaps[dungeon] or type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 1 or y < 0 or y > 1 then return end
        local point = { floor = spot.floor or 1, x = x, y = y, npcID = tonumber(npcID), objectID = tonumber(objectID) }
        IndexTarget(journalTargets, type(name) == "string" and string.lower(name) or nil, dungeon, point, quests)
        IndexTarget(journalNPCs, point.npcID, dungeon, point, quests)
        IndexTarget(journalObjects, point.objectID, dungeon, point, quests)
    end

    for name, map in pairs(journalMaps) do
        RegisterKeyVariants(journalNames, name, name, false)
        local localized = Read(journal.LocalizeDungeonName, name)
        if localized then RegisterKeyVariants(journalNames, localized, name, false) end
        local family = name:match("^(.-):") or name:match("^Lower (.+)$") or name:match("^Upper (.+)$")
        local familyKey = JournalNameKey(family)
        if familyKey then
            local members = journalWings[familyKey] or {}
            members[#members + 1] = name
            journalWings[familyKey] = members
        end
        local bossDescs = {}
        local dbBossByName = {}
        local dbRecord = type(journal.DB) == "table" and journal.DB[name]
        local function IndexTrashWingName(rawName, wingName)
            if type(rawName) ~= "string" or #rawName < 4 then return end
            local cLow = string.lower(rawName)
            local set = journalTrashWings[cLow] or {}
            set[wingName] = true
            journalTrashWings[cLow] = set
        end
        local function IndexTrashLootTable(lootList, wingName)
            if type(lootList) ~= "table" then return end
            for _, row in ipairs(lootList) do
                local src = type(row) == "table" and row[5]
                if type(src) == "string" and src ~= "" then
                    for part in src:gmatch("[^/]+") do
                        local clean = part:match("^%s*(.-)%s*$")
                        IndexTrashWingName(clean, wingName)
                    end
                end
            end
        end
        if type(dbRecord) == "table" and type(dbRecord.bosses) == "table" then
            for _, b in ipairs(dbRecord.bosses) do
                if type(b) == "table" and type(b.name) == "string" then
                    local bLow = string.lower(b.name)
                    dbBossByName[bLow] = b
                    local dLower = (type(b.description) == "string" and b.description ~= "") and string.lower(b.description) or nil
                    if dLower then bossDescs[bLow] = dLower end
                    for _, alias in ipairs(type(b.aliases) == "table" and b.aliases or {}) do
                        if type(alias) == "string" and alias ~= "" then
                            local aLow = string.lower(alias)
                            dbBossByName[aLow] = dbBossByName[aLow] or b
                            if dLower then bossDescs[aLow] = dLower end
                        end
                    end
                    if b.trash or type(b.loot) == "table" then
                        IndexTrashLootTable(b.loot, name)
                    end
                end
            end
        end
        if type(dbRecord) == "table" and type(dbRecord.loot) == "table" then
            IndexTrashLootTable(dbRecord.loot, name)
        end
        local lmList = {}
        local function AddLandmark(lmName, spot, isTurnin)
            if type(lmName) ~= "string" or #lmName < 4 then return end
            local x, y = spot.x, spot.y
            if type(x) ~= "number" or type(y) ~= "number" or x < 0 or x > 1 or y < 0 or y > 1 then return end
            local lower = string.lower(lmName)
            local desc = bossDescs[lower]
            local roomPrefix = desc and desc:match("^([^:]+):") or nil
            lmList[#lmList + 1] = {
                name = lmName,
                lower = lower,
                desc = desc,
                roomPrefix = roomPrefix,
                floor = spot.floor or 1,
                x = x,
                y = y,
                isTurnin = isTurnin == true,
            }
        end
        for _, boss in ipairs(map.bosses or {}) do
            local dbBoss = type(boss.name) == "string" and dbBossByName[string.lower(boss.name)] or nil
            local bossNpcID = boss.npcID or (dbBoss and dbBoss.npcID)
            AddTarget(boss.name, name, boss, nil, bossNpcID)
            AddLandmark(boss.name, boss, false)
            if dbBoss and type(dbBoss.aliases) == "table" then
                for _, alias in ipairs(dbBoss.aliases) do
                    if type(alias) == "string" and alias ~= "" and alias ~= boss.name then
                        AddTarget(alias, name, boss, nil, bossNpcID)
                    end
                end
            end
            local locBoss = Read(journal.LocalizeBossName, boss.name)
            if locBoss and locBoss ~= boss.name then
                AddTarget(locBoss, name, boss, nil, bossNpcID)
                AddLandmark(locBoss, boss, false)
            end
        end
        for _, spot in ipairs(map.turnins or {}) do
            local tName = spot.npc or spot.name
            AddTarget(tName, name, spot, nil, spot.npcID)
            AddLandmark(tName, spot, true)
        end
        if #lmList > 0 then
            table.sort(lmList, function(a, b) return #a.lower > #b.lower end)
            journalLandmarks[name] = lmList
        end
    end
    for _, members in pairs(journalWings) do table.sort(members) end
    local aliases = {}
    for name, list in pairs(journal.DUNGEON_SEARCH_ALIASES or {}) do
        if journalMaps[name] then
            for _, alias in ipairs(list) do
                RegisterKeyVariants(aliases, alias, name, true)
            end
        end
    end
    for key, name in pairs(aliases) do
        if not journalNames[key] and name then journalNames[key] = name end
    end
    for name, pins in pairs(journalPins or {}) do
        for _, pin in ipairs(pins) do
            for _, spot in ipairs(pin.spots or {}) do
                -- Use the named target, never a quest's unrelated pickup or hand-in pin.
                AddTarget(spot.name or spot.npc, name, pin, spot.quests, spot.npcID, spot.objectID)
                for _, q in ipairs(spot.quests or {}) do
                    if type(q.itemName) == "string" and q.itemName ~= "" then
                        AddTarget(q.itemName, name, pin, { q }, nil, nil)
                    end
                end
            end
        end
    end
    for dungeonName, record in pairs(type(journal.DB) == "table" and journal.DB or {}) do
        if type(record) == "table" and type(record.quests) == "table" then
            local qList = {}
            for _, q in ipairs(record.quests) do
                if type(q) == "table" then
                    local noteStr = (type(q.note) == "string" and q.note ~= "" and q.note) or nil
                    local objStr = (type(q.objective) == "string" and q.objective ~= "" and q.objective) or nil
                    local pickupStr = (type(q.pickup) == "string" and q.pickup ~= "" and q.pickup) or nil
                    local turninStr = (type(q.turnin) == "string" and q.turnin ~= "" and q.turnin) or nil
                    local info = {
                        dungeon = dungeonName,
                        id = tonumber(q.id),
                        name = type(q.name) == "string" and q.name or nil,
                        note = noteStr or objStr,
                        primaryText = string.lower((noteStr or "") .. " " .. (objStr or "")),
                        secondaryText = string.lower((pickupStr or "") .. " " .. (turninStr or "")),
                    }
                    qList[#qList + 1] = info
                    if info.id and info.id > 0 then
                        journalQuestsByID[info.id] = journalQuestsByID[info.id] or info
                    end
                    if info.name then
                        local qKey = string.lower(info.name)
                        local byDungeon = journalQuestsByName[qKey] or {}
                        -- Prefer an entry that has an explicit note over one with only objective text.
                        if not byDungeon[dungeonName] or noteStr then
                            byDungeon[dungeonName] = info
                        end
                        journalQuestsByName[qKey] = byDungeon
                    end
                    local function IndexReqItem(itemRow)
                        local iName = type(itemRow) == "table" and itemRow[2]
                        if type(iName) ~= "string" or iName == "" then return end
                        for _, iKey in ipairs({ string.lower(iName), NormalizeItemKey(iName) }) do
                            if iKey and iKey ~= "" then
                                local byD = journalQuestsByItem[iKey] or {}
                                if not byD[dungeonName] or noteStr then
                                    byD[dungeonName] = info
                                end
                                journalQuestsByItem[iKey] = byD
                            end
                        end
                    end
                    if type(q.requiredItem) == "table" then IndexReqItem(q.requiredItem) end
                    for _, ri in ipairs(type(q.requiredItems) == "table" and q.requiredItems or {}) do
                        IndexReqItem(ri)
                    end
                end
            end
            if #qList > 0 then
                journalQuestsByDungeon[dungeonName] = qList
            end
        end
    end
    -- Index FDJ RunLogWingTrash & RunLogSharedWings (exact wing-to-trash NPC ID & name mappings!)
    if type(journal.RunLogWingTrash) == "table" then
        for wingName, npcMap in pairs(journal.RunLogWingTrash) do
            if journalMaps[wingName] and type(npcMap) == "table" then
                for nID, nName in pairs(npcMap) do
                    if type(nID) == "number" and nID > 0 then
                        local nSet = journalTrashNPCWings[nID] or {}
                        nSet[wingName] = true
                        journalTrashNPCWings[nID] = nSet
                    end
                    if type(nName) == "string" and #nName >= 4 then
                        local cLow = string.lower(nName)
                        local sSet = journalTrashWings[cLow] or {}
                        sSet[wingName] = true
                        journalTrashWings[cLow] = sSet
                    end
                end
            end
        end
    end
    if type(journal.RunLogSharedWings) == "table" then
        local sharedNames = type(journal.RunLogSharedTrash) == "table" and journal.RunLogSharedTrash or {}
        for mapID, byNPC in pairs(journal.RunLogSharedWings) do
            if type(byNPC) == "table" then
                local nameMap = type(sharedNames[mapID]) == "table" and sharedNames[mapID] or {}
                for nID, wingList in pairs(byNPC) do
                    if type(wingList) == "table" then
                        for _, wingName in ipairs(wingList) do
                            if journalMaps[wingName] then
                                if type(nID) == "number" and nID > 0 then
                                    local nSet = journalTrashNPCWings[nID] or {}
                                    nSet[wingName] = true
                                    journalTrashNPCWings[nID] = nSet
                                end
                                local nName = nameMap[nID]
                                if type(nName) == "string" and #nName >= 4 then
                                    local cLow = string.lower(nName)
                                    local sSet = journalTrashWings[cLow] or {}
                                    sSet[wingName] = true
                                    journalTrashWings[cLow] = sSet
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks, journalTrashWings, journalTrashNPCWings, journalQuestsByItem
end

local LANDMARK_STOPWORDS = {
    ["the"] = true, ["and"] = true, ["for"] = true, ["with"] = true, ["from"] = true, ["that"] = true, ["this"] = true,
    ["into"] = true, ["near"] = true, ["area"] = true, ["find"] = true, ["kill"] = true, ["slay"] = true, ["your"] = true,
    ["them"] = true, ["then"] = true, ["when"] = true, ["after"] = true, ["before"] = true, ["floor"] = true, ["room"] = true,
    ["rooms"] = true, ["lower"] = true, ["upper"] = true, ["dungeon"] = true, ["quest"] = true, ["return"] = true,
    ["bring"] = true, ["travel"] = true, ["inside"] = true, ["supplied"] = true, ["around"] = true, ["several"] = true,
    ["places"] = true, ["beyond"] = true, ["early"] = true, ["their"] = true, ["there"] = true, ["where"] = true,
    ["which"] = true, ["have"] = true, ["will"] = true, ["been"] = true, ["through"] = true, ["take"] = true,
    ["ground"] = true, ["lies"] = true, ["optional"] = true, ["introductory"] = true, ["awarded"] = true, ["starts"] = true,
    ["boss"] = true, ["drop"] = true, ["drops"] = true, ["loot"] = true, ["item"] = true, ["chest"] = true, ["table"] = true,
    ["behind"] = true, ["front"] = true, ["left"] = true, ["right"] = true, ["next"] = true, ["also"] = true, ["only"] = true,
    ["must"] = true, ["first"] = true, ["second"] = true, ["third"] = true, ["last"] = true, ["once"] = true, ["dead"] = true,
    ["open"] = true, ["door"] = true, ["gate"] = true, ["locked"] = true, ["need"] = true, ["needs"] = true, ["pick"] = true,
    ["click"] = true, ["talk"] = true, ["speak"] = true, ["turn"] = true, ["hand"] = true, ["back"] = true, ["here"] = true,
}

local function FindLandmarkInText(landmarks, text)
    if type(landmarks) ~= "table" or type(text) ~= "string" or text == "" then return nil end
    for _, lm in ipairs(landmarks) do
        if string.find(text, lm.lower, 1, true) then
            return lm
        end
    end
    return nil
end

local function FindLandmarkByKeywords(landmarks, targetName, questText)
    if type(landmarks) ~= "table" then return nil end
    local weights = {}
    local function AddWords(str, weight)
        if type(str) ~= "string" then return end
        for word in string.gmatch(string.lower(str), "[%a']+") do
            local clean = word:gsub("^'+", ""):gsub("'+$", "")
            if #clean >= 4 and not LANDMARK_STOPWORDS[clean] then
                if not weights[clean] or weight > weights[clean] then
                    weights[clean] = weight
                end
            end
        end
    end
    AddWords(targetName, 2)
    AddWords(questText, 1)
    if not next(weights) then return nil end

    local best, bestScore, bestMatches = nil, 0, 0
    for _, lm in ipairs(landmarks) do
        local score = 0
        for word, w in pairs(weights) do
            if lm.lower and #word >= 5 and string.find(lm.lower, word, 1, true) then
                score = score + math.max(w, 2)
            elseif lm.roomPrefix and #word >= 5 and string.find(lm.roomPrefix, word, 1, true) then
                -- Exact room/wing label before ":" in FDJ boss description (e.g. "The Rookery:", "Hall of Binding:")
                score = score + math.max(w, 2)
            elseif lm.desc and string.find(lm.desc, word, 1, true) then
                score = score + w
            end
        end
        if score > bestScore then
            best, bestScore, bestMatches = lm, score, 1
        elseif score > 0 and score == bestScore then
            bestMatches = bestMatches + 1
        end
    end
    if bestScore >= 2 or (bestScore == 1 and bestMatches == 1) then return best end
    return nil
end

function Dungeons.GetTargetLocations(name, spawnData, objectID, npcID)
    if spawnData and spawnData.isSpot then
        return {}, {}
    end
    local journal = _G.ForeverDungeonJournal_NS
    local names, targets, npcs, objects, wings, questsByID, questsByName, questsByDungeon, landmarksByDungeon, trashWings, trashNPCWings, questsByItem = GetJournalIndex(journal)
    if type(objectID) == "string" then objectID = nil end
    objectID = objectID or (spawnData and spawnData.objectID)
    npcID = npcID or (spawnData and spawnData.npcID)
    local objIDList, objIDSet = nil, nil
    if type(objectID) == "table" then
        objIDList, objIDSet = {}, {}
        for _, oid in ipairs(objectID) do
            if type(oid) == "number" and oid > 0 and not objIDSet[oid] then
                objIDSet[oid] = true
                objIDList[#objIDList + 1] = oid
            end
        end
        if #objIDList == 0 then objIDList, objIDSet = nil, nil end
    elseif type(objectID) == "number" and objectID > 0 then
        objIDList, objIDSet = { objectID }, { [objectID] = true }
    end
    local primaryObjID = objIDList and objIDList[1] or nil
    local lowerName = type(name) == "string" and string.lower(name) or nil
    local normItemName = NormalizeItemKey(name)
    local candidates = nil
    if objects and objIDList then
        for _, oid in ipairs(objIDList) do
            if objects[oid] then candidates = objects[oid]; break end
        end
    end
    candidates = candidates or (not objIDList and npcs and npcs[npcID])
        or (lowerName and targets and targets[lowerName]) or {}
    local questWingNotes = {}
    local function AddQuestWing(qInfo)
        if not qInfo or not qInfo.dungeon then return end
        local existing = questWingNotes[qInfo.dungeon]
        if not existing or (qInfo.note and not existing.note) then
            questWingNotes[qInfo.dungeon] = qInfo
        end
    end
    if questsByID and NS.GetWatchQuestSources and type(name) == "string" then
        for qid in pairs(NS.GetWatchQuestSources(name) or {}) do
            AddQuestWing(questsByID[qid])
        end
    end
    if questsByID and NS.DB and NS.DB.GetActiveQuestProgressForTarget and type(name) == "string" then
        local active = NS.DB.GetActiveQuestProgressForTarget(name, npcID, primaryObjID)
        for _, q in ipairs(type(active) == "table" and active or {}) do
            if q.questID then AddQuestWing(questsByID[q.questID]) end
        end
    end
    if questsByName and lowerName and questsByName[lowerName] then
        for _, qInfo in pairs(questsByName[lowerName]) do
            AddQuestWing(qInfo)
        end
    end
    if questsByItem then
        for _, iKey in ipairs({ lowerName, normItemName }) do
            if iKey and questsByItem[iKey] then
                for _, qInfo in pairs(questsByItem[iKey]) do
                    AddQuestWing(qInfo)
                end
            end
        end
    end
    local hasOutdoorSpawns = false
    for _, zone in ipairs(spawnData and spawnData.zones or {}) do
        local info = GetMapInfo(zone.uiMapID)
        local d = NS.DB and NS.DB.GetDungeonArea and NS.DB.GetDungeonArea(zone.areaID)
        if not IsNativeDungeon(info) and zone.hasCoords and zone.uiMapID and zone.uiMapID > 0
            and (not d or (info and info.mapType == (Enum and Enum.UIMapType and Enum.UIMapType.Zone))) then
            hasOutdoorSpawns = true
            break
        end
    end
    if questsByDungeon and lowerName and #lowerName >= 5 and not next(questWingNotes) and not hasOutdoorSpawns then
        -- Match targets mentioned directly inside a dungeon quest's objective/note/pickup/turnin text.
        local candidatePages = {}
        for _, zone in ipairs(spawnData and spawnData.zones or {}) do
            local d = NS.DB and NS.DB.GetDungeonArea and NS.DB.GetDungeonArea(zone.areaID)
            local mappedJournal = (d and (WING_AREA_TO_JOURNAL[d.sourceAreaID] or AREA_TO_JOURNAL[d.areaID]))
                or LookupJournalName(names, d and (d.journalName or d.name) or zone.zoneName)
            if mappedJournal then candidatePages[mappedJournal] = true end
            local dName = d and (d.journalName or d.name) or zone.zoneName
            local aKey = JournalNameKey(dName)
            if aKey and wings and wings[aKey] then
                for _, p in ipairs(wings[aKey]) do candidatePages[p] = true end
            end
        end
        local hasCandidates = next(candidatePages) ~= nil
        for dungeonName, qList in pairs(questsByDungeon) do
            if not hasCandidates or candidatePages[dungeonName] then
                for _, qInfo in ipairs(qList) do
                    if string.find(qInfo.primaryText, lowerName, 1, true)
                        or string.find(qInfo.secondaryText, lowerName, 1, true)
                        or (normItemName and #normItemName >= 5 and string.find(qInfo.primaryText, normItemName, 1, true)) then
                        AddQuestWing(qInfo)
                        break
                    end
                end
            end
        end
    end
    local function MatchesID(spot)
        return (not objIDSet or (not spot.npcID and (not spot.objectID or objIDSet[spot.objectID])))
            and (not npcID or (not spot.objectID and (not spot.npcID or spot.npcID == npcID)))
    end
    local knownSpots = {}
    for page, match in pairs(candidates) do
        for _, spot in ipairs(match.spots) do
            if MatchesID(spot) then
                knownSpots[page] = match
                break
            end
        end
    end
    local raidMatch = (not objIDList) and ((npcID and classicRaidByNPC[npcID]) or (lowerName and classicRaidByName[lowerName])) or nil
    local spireRoom = nil
    if objIDList then
        for _, oid in ipairs(objIDList) do
            if SPIRE_OBJECTS[oid] then spireRoom = SPIRE_OBJECTS[oid]; break end
        end
    end
    spireRoom = spireRoom or SPIRE_NPCS[npcID]
        or (not objIDList and not npcID and SPIRE_TARGET_NAMES[JournalNameKey(name)])
    local locations, byName, mappedZones = {}, {}, {}

    local function BuildRaidFloors(raid)
        local out = {}
        for i, rf in ipairs(raid.floors or {}) do
            local info = GetMapInfo(rf.uiMapID)
            out[i] = {
                key = "raid:" .. (rf.uiMapID or i),
                name = rf.name or (info and info.name) or ("Floor " .. i),
                index = i,
                uiMapID = rf.uiMapID,
                art = rf.fileIDs and { fileIDs = rf.fileIDs } or nil,
            }
        end
        return out
    end

    local function AttachNativeEncounterSpot(location)
        if location.spot or objectID or not lowerName then return end
        local checkFloors = location.floors or {}
        for i, floor in ipairs(checkFloors) do
            local ejPins = floor.uiMapID and GetNativeEncounterPins(floor.uiMapID)
            local pin = ejPins and ejPins[lowerName]
            if pin then
                location.spot = { floor = floor.index or i, uiMapID = floor.uiMapID, x = pin.x, y = pin.y }
                location.spotFloorName = floor.name or ("Floor " .. i)
                return
            end
        end
    end

    local function Add(dungeon, journalName)
        local key = journalName or dungeon.name
        if not key then return nil end
        local existing = byName[key]
        if existing then return existing end
        dungeon.journalName = journalName
        local journalMap = journal and journalName and journalMaps and journalMaps[journalName]
        if journalName then dungeon.name = Read(journal and journal.LocalizeDungeonName, journalName) or journalName end
        dungeon.name = dungeon.name or journalName or "Unknown Dungeon"
        if journalMap then
            dungeon.journalFloors = journalMap.floors
            dungeon.entranceSpot = journalMap.entrance
            local record = journal.DB and journal.DB[journalName]
            dungeon.levels = record and record.level
            local match = knownSpots[journalName]
            local floors = {}
            for _, spot in ipairs(match and match.spots or {}) do
                local floor = journalMap.floors and journalMap.floors[spot.floor]
                if floor and MatchesID(spot) then
                    dungeon.spots = dungeon.spots or {}
                    dungeon.spots[#dungeon.spots + 1] = spot
                    if dungeon.spot == nil then
                        dungeon.spot = spot
                        dungeon.spotFloorName = floor.label
                    end
                    floors[spot.floor] = true
                end
            end
            if dungeon.spot then dungeon.quests = match.quests end
            local first = next(floors)
            dungeon.multipleTargetFloors = first ~= nil and next(floors, first) ~= nil
        end
        local classicRaid = (dungeon.areaID and CLASSIC_RAIDS[dungeon.areaID]) or classicRaidByKey[JournalNameKey(dungeon.name)]
        if classicRaid and not journalMap then
            dungeon.levels = dungeon.levels or classicRaid.levels
            dungeon.entrances = dungeon.entrances or classicRaid.entrances
            if not dungeon.floors or #dungeon.floors == 0 then
                dungeon.floors = BuildRaidFloors(classicRaid)
            else
                -- Attach Blizzard FileDataID tile fallbacks onto native floors when available.
                local byMap = {}
                for _, rf in ipairs(classicRaid.floors or {}) do
                    if rf.uiMapID and rf.fileIDs then byMap[rf.uiMapID] = rf.fileIDs end
                end
                for _, fl in ipairs(dungeon.floors) do
                    if fl.uiMapID and byMap[fl.uiMapID] and not fl.art then
                        fl.art = { fileIDs = byMap[fl.uiMapID] }
                    end
                end
            end
            if raidMatch and raidMatch.raid == classicRaid and not dungeon.spot then
                local b = raidMatch.boss
                local fIdx = 1
                for idx, fl in ipairs(dungeon.floors or {}) do
                    if fl.uiMapID == b.uiMapID then fIdx = fl.index or idx; break end
                end
                dungeon.spot = { floor = fIdx, uiMapID = b.uiMapID, x = b.x, y = b.y, hint = b.hint }
                local fl = dungeon.floors and dungeon.floors[fIdx]
                dungeon.spotFloorName = (fl and fl.name) or classicRaid.name
            end
        end
        if journalName == LOWER_SPIRE and spireRoom and not dungeon.spot then
            local landmark = targets and targets[string.lower(spireRoom.landmark)]
            landmark = landmark and landmark[LOWER_SPIRE]
            landmark = landmark and #landmark.spots == 1 and landmark.spots[1]
            local landmarkName = Read(journal and journal.LocalizeBossName, spireRoom.landmark) or spireRoom.landmark
            local spot = { hint = "Approximate: " .. spireRoom.relation .. " " .. landmarkName }
            if dungeon.journalFloors and #dungeon.journalFloors > 0 then
                spot.floor = spireRoom.journalFloor
                if landmark then
                    spot.floor, spot.x, spot.y = landmark.floor, landmark.x, landmark.y
                end
            else
                spot.floor, spot.x, spot.y = spireRoom.floor, spireRoom.x, spireRoom.y
            end
            dungeon.spot = spot
            local art = dungeon.journalFloors and dungeon.journalFloors[spot.floor]
            dungeon.spotFloorName = art and art.label or SPIRE_FLOORS[spireRoom.floor]
            dungeon.quests = spireRoom.quests
        end
        local qNote = journalName and questWingNotes[journalName]
        if qNote then
            if qNote.note and not dungeon.note then dungeon.note = qNote.note end
            if qNote.id and qNote.name then
                dungeon.quests = dungeon.quests or {}
                dungeon.quests[qNote.id] = dungeon.quests[qNote.id] or qNote.name
            end
        end
        if not dungeon.spot and not dungeon.spots and journalName and lowerName then
            local trashRule = MatchDungeonTrashZone(journalName, lowerName)
            if trashRule and type(trashRule.pts) == "table" and #trashRule.pts > 0 then
                local spots = {}
                local floorSet = {}
                for _, pt in ipairs(trashRule.pts) do
                    local flIdx = pt[1] or 1
                    spots[#spots + 1] = {
                        floor = flIdx,
                        x = pt[2],
                        y = pt[3],
                        hint = "Approximate area: " .. trashRule.hint,
                    }
                    floorSet[flIdx] = true
                end
                dungeon.spots = spots
                dungeon.spot = spots[1]
                local art = dungeon.journalFloors and dungeon.journalFloors[spots[1].floor]
                dungeon.spotFloorName = art and art.label or ("Floor " .. spots[1].floor)
                local firstFl = next(floorSet)
                dungeon.multipleTargetFloors = firstFl ~= nil and next(floorSet, firstFl) ~= nil
            end
        end
        if not dungeon.spot and landmarksByDungeon and landmarksByDungeon[journalName] then
            local lm = (qNote and (FindLandmarkInText(landmarksByDungeon[journalName], qNote.primaryText)
                or FindLandmarkInText(landmarksByDungeon[journalName], qNote.secondaryText)))
                or FindLandmarkByKeywords(landmarksByDungeon[journalName], name, qNote and qNote.primaryText)
            if lm then
                dungeon.spot = {
                    floor = lm.floor,
                    x = lm.x,
                    y = lm.y,
                    hint = (qNote and qNote.note) and ("Near " .. lm.name .. " — " .. qNote.note) or ("Approximate: near " .. lm.name),
                }
                local art = dungeon.journalFloors and dungeon.journalFloors[lm.floor]
                dungeon.spotFloorName = art and art.label or ("Floor " .. lm.floor)
            end
        end
        byName[key] = dungeon
        locations[#locations + 1] = dungeon
        return dungeon
    end

    local trashWingSet = nil
    if npcID and trashNPCWings and trashNPCWings[npcID] then
        trashWingSet = trashNPCWings[npcID]
    elseif lowerName and trashWings and trashWings[lowerName] then
        trashWingSet = trashWings[lowerName]
    end

    for _, zone in ipairs(spawnData and spawnData.zones or {}) do
        local info = GetMapInfo(zone.uiMapID)
        local dungeon = NS.DB and NS.DB.GetDungeonArea and NS.DB.GetDungeonArea(zone.areaID)
        -- Never hijack outdoor Battlegrounds/zones that already have real (x, y) coordinates on a Zone map.
        local isRealOutdoorZone = zone.hasCoords and info and not IsNativeDungeon(info) and (zone.uiMapID or 0) > 0
        if not isRealOutdoorZone and (dungeon or IsNativeDungeon(info)) then
            dungeon = dungeon or { name = (info and info.name) or zone.zoneName or "Unknown Dungeon" }
            local floors = GetNativeFloors(zone.uiMapID, dungeon.areaID ~= nil)
            if #floors == 0 then floors = GetNativeFloors(dungeon.uiMapID, dungeon.areaID ~= nil) end
            local areaKey = JournalNameKey(dungeon.journalName or dungeon.name)
            local pages = wings and (wings[areaKey] or wings[JournalBaseNameKey(dungeon.journalName or dungeon.name)])
            local explicitWing = dungeon.sourceAreaID and WING_AREA_TO_JOURNAL[dungeon.sourceAreaID]
            local explicitPage = dungeon.areaID and AREA_TO_JOURNAL[dungeon.areaID]
            local journalName = (explicitWing and journalMaps and journalMaps[explicitWing] and explicitWing)
                or (explicitPage and journalMaps and journalMaps[explicitPage] and explicitPage)
                or LookupJournalName(names, dungeon.journalName)
                or LookupJournalName(names, dungeon.name)
            if areaKey == "blackrockspire" and spireRoom then
                journalName, pages = LOWER_SPIRE, nil
            end
            local hasKnownWing = (explicitWing ~= nil and journalName == explicitWing)
            if pages and not hasKnownWing then
                local matchedTrashPages = {}
                for _, page in ipairs(pages) do
                    local inWing = knownSpots[page] or questWingNotes[page] or (trashWingSet and trashWingSet[page])
                        or (not trashWingSet and MatchDungeonTrashZone(page, lowerName))
                    if inWing then
                        matchedTrashPages[page] = true
                        if not hasKnownWing then
                            journalName, hasKnownWing = page, true
                        end
                    end
                end
                if hasKnownWing and not trashWingSet and next(matchedTrashPages) then
                    trashWingSet = matchedTrashPages
                end
                journalName = journalName or pages[1]
            end
            if areaKey == "blackrockspire" then journalName = journalName or LOWER_SPIRE end
            if #floors == 0 then floors = GetNativeFloors(FindNativeMap(dungeon.name), dungeon.areaID ~= nil) end
            if #floors > 0 then dungeon.floors = floors end
            local location = Add(dungeon, journalName)
            if location then
                if not location.floors or #floors > #location.floors then location.floors = floors end
                AttachNativeEncounterSpot(location)
                mappedZones[zone] = location
            end
            if pages and not hasKnownWing then
                for _, page in ipairs(pages) do
                    if page ~= journalName then Add({ name = page, entrances = dungeon.entrances }, page) end
                end
            elseif pages and trashWingSet then
                for _, page in ipairs(pages) do
                    if page ~= journalName and trashWingSet[page] then
                        Add({ name = page, entrances = dungeon.entrances }, page)
                    end
                end
            end
        end
    end
    for journalName in pairs(knownSpots) do
        Add({ name = journalName, floors = GetNativeFloors(FindNativeMap(journalName), true) }, journalName)
    end
    if raidMatch then
        local r = raidMatch.raid
        local loc = Add({ areaID = r.areaID, name = r.name, levels = r.levels, entrances = r.entrances }, nil)
        if loc then AttachNativeEncounterSpot(loc) end
    end
    if #locations == 0 and not hasOutdoorSpawns then
        for journalName in pairs(questWingNotes) do
            Add({ name = journalName, floors = GetNativeFloors(FindNativeMap(journalName), true) }, journalName)
        end
    end
    if spireRoom then Add({ name = LOWER_SPIRE }, LOWER_SPIRE) end

    table.sort(locations, function(a, b) return (a.name or "") < (b.name or "") end)
    return locations, mappedZones
end

function Dungeons.GetPreviewFloors(dungeon)
    local floors = {}
    if type(dungeon) ~= "table" then return floors end
    local keyPrefix = dungeon.journalName or dungeon.name or "dungeon"
    for i, art in ipairs(dungeon.journalFloors or {}) do
        floors[i] = {
            key = keyPrefix .. ":" .. i,
            name = art.label or (dungeon.journalName == LOWER_SPIRE and SPIRE_FLOORS[SPIRE_JOURNAL_ORDER[i]]) or ("Floor " .. i),
            index = i,
            -- A custom image can differ from the native map projection, even if it has a UI map ID.
            uiMapID = not art.texture and not art.composite and art.uiMapID or nil,
            art = art,
        }
    end
    if #floors > 0 then return floors end
    if dungeon.journalName == LOWER_SPIRE then
        for i, name in ipairs(SPIRE_FLOORS) do
            local tiles = {}
            for j, offset in ipairs(SPIRE_TILE_OFFSETS) do tiles[j] = 447662 + (i - 1) * 12 + offset end
            floors[i] = { key = LOWER_SPIRE .. ":" .. i, name = name, index = i, art = { fileIDs = tiles } }
        end
        return floors
    end
    return dungeon.floors or floors
end

function Dungeons.GetEntrance(dungeon)
    if type(dungeon) ~= "table" or not NS.DB or not NS.DB.AreaIdToUiMapId then return nil end
    local mapID, px, py = NS.DB.GetPlayerMapCoords and NS.DB.GetPlayerMapCoords()
    local best, bestDistance
    for _, entrance in ipairs(dungeon.entrances or {}) do
        local id = NS.DB.AreaIdToUiMapId(entrance[1])
        local x, y = entrance[2], entrance[3]
        if IsMapID(id) and type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 and x <= 100 and y <= 100 then
            local distance = math.huge
            if id == mapID and px and py then distance = (x - px)^2 + (y - py)^2 end
            if not best or distance < bestDistance then
                best, bestDistance = { uiMapID = id, areaID = entrance[1], x = x, y = y }, distance
            end
        end
    end
    return best
end

function Dungeons.GetEntranceText(dungeon)
    local ent = Dungeons.GetEntrance(dungeon)
    if not ent then return nil end
    local zName = NS.DB and NS.DB.GetZoneName and NS.DB.GetZoneName(ent.uiMapID, ent.areaID) or "World Map"
    return string.format("Entrance: %s (%.1f, %.1f)", zName, ent.x, ent.y)
end

-- Known dungeon/raid boss names (Classic + Forever) for cross-zone quest objectivesText resolution
-- when a quest has negative zoneOrSort (class quests) or sends players into another dungeon.
local ICONIC_DUNGEON_BOSSES = {
    { name = "Darkmaster Gandling", npcID = 1853 },
    { name = "Death Knight Darkreaver", npcID = 14516 },
    { name = "Baron Rivendare", npcID = 10440 },
    { name = "Grand Crusader Dathrohan", npcID = 10812 },
    { name = "Balnazzar", npcID = 10813 },
    { name = "General Drakkisath", npcID = 10363 },
    { name = "Overlord Wyrmthalak", npcID = 9568 },
    { name = "Emperor Dagran Thaurissan", npcID = 9019 },
    { name = "Emperor Thaurissan", npcID = 9019 },
    { name = "Alzzin the Wildshaper", npcID = 11492 },
    { name = "Prince Tortheldrin", npcID = 11486 },
    { name = "King Gordok", npcID = 11501 },
    { name = "Tendris Warpwood", npcID = 11489 },
    { name = "Lethtendris", npcID = 14327 },
    { name = "Shade of Eranikus", npcID = 5709 },
    { name = "Varrox Bleakhoof", npcID = 247234 },
    { name = "Nanaya", npcID = 261809 },
}

local function IsBossWordMatch(haystackLower, needleLower)
    local s, e = string.find(haystackLower, needleLower, 1, true)
    while s do
        local before = (s > 1) and string.sub(haystackLower, s - 1, s - 1) or " "
        local after = (e < #haystackLower) and string.sub(haystackLower, e + 1, e + 1) or " "
        if not before:match("[%a]") and not after:match("[%a]") then
            return true
        end
        s, e = string.find(haystackLower, needleLower, s + #needleLower, true)
    end
    return false
end

local bossTextPoolCache = nil
local bossTextPoolJournalRef = nil
function Dungeons.FindBossesInText(lowerText)
    if type(lowerText) ~= "string" or #lowerText < 5 then return {} end
    local journal = _G.ForeverDungeonJournal_NS
    local jdb = journal and type(journal.DB) == "table" and journal.DB or nil
    if not bossTextPoolCache or bossTextPoolJournalRef ~= jdb then
        bossTextPoolJournalRef = jdb
        bossTextPoolCache = {}
        local seen = {}
        local function addBoss(name, npcID)
            if type(name) ~= "string" or #name < 6 then return end
            local low = string.lower(name)
            if seen[low] then
                if npcID and not seen[low].npcID then seen[low].npcID = npcID end
                return
            end
            local entry = { name = name, lower = low, npcID = (type(npcID) == "number" and npcID > 0) and npcID or nil }
            seen[low] = entry
            bossTextPoolCache[#bossTextPoolCache + 1] = entry
        end
        for _, b in ipairs(ICONIC_DUNGEON_BOSSES) do
            addBoss(b.name, b.npcID)
        end
        for _, raid in pairs(CLASSIC_RAIDS) do
            for _, b in ipairs(raid.bosses or {}) do
                addBoss(b.name, b.npcID)
            end
        end
        if jdb then
            for _, record in pairs(jdb) do
                if type(record) == "table" and type(record.bosses) == "table" then
                    for _, b in ipairs(record.bosses) do
                        if type(b) == "table" and not b.trash and type(b.name) == "string" then
                            local nid = tonumber(b.npcId or b.npcID or b.id)
                            addBoss(b.name, nid)
                        end
                    end
                end
            end
        end
    end

    local matched = {}
    for _, b in ipairs(bossTextPoolCache) do
        if IsBossWordMatch(lowerText, b.lower) then
            matched[#matched + 1] = b
        end
    end
    return matched
end

