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
    -- Some verified instance floors are Micro maps. A map group by itself is not proof of a dungeon.
    local microType = Enum and Enum.UIMapType and Enum.UIMapType.Micro
    if not IsNativeDungeon(info) and not (isDungeonArea and microType and info.mapType == microType) then return floors end
    for _, member in ipairs(type(members) == "table" and members or {}) do
        if IsMapID(member.mapID) then
            floors[#floors + 1] = { uiMapID = member.mapID, name = member.name, order = member.relativeHeightIndex or 0 }
        end
    end
    if #floors == 0 then return { { uiMapID = id, name = info.name, order = 0 } } end
    table.sort(floors, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.uiMapID < b.uiMapID
    end)
    return floors
end

local function JournalNameKey(name)
    return type(name) == "string" and string.lower(name):gsub("[%s%p]", "") or nil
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

local journalMaps, journalPins, journalDBRef, journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks

local function GetJournalIndex(journal)
    if not journal or type(journal.DUNGEON_MAPS) ~= "table" then return nil, nil end
    if journalMaps == journal.DUNGEON_MAPS and journalPins == journal.MAP_QUEST_PINS and journalDBRef == journal.DB then
        return journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks
    end
    journalMaps, journalPins, journalDBRef = journal.DUNGEON_MAPS, journal.MAP_QUEST_PINS, journal.DB
    journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks = {}, {}, {}, {}, {}, {}, {}, {}, {}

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
        journalNames[JournalNameKey(name)] = name
        local localized = Read(journal.LocalizeDungeonName, name)
        if localized then journalNames[JournalNameKey(localized)] = name end
        local family = name:match("^(.-):") or name:match("^Lower (.+)$") or name:match("^Upper (.+)$")
        local familyKey = JournalNameKey(family)
        if familyKey then
            local members = journalWings[familyKey] or {}
            members[#members + 1] = name
            journalWings[familyKey] = members
        end
        local bossDescs = {}
        local dbRecord = type(journal.DB) == "table" and journal.DB[name]
        if type(dbRecord) == "table" and type(dbRecord.bosses) == "table" then
            for _, b in ipairs(dbRecord.bosses) do
                if type(b) == "table" and type(b.name) == "string" and type(b.description) == "string" and b.description ~= "" then
                    local dLower = string.lower(b.description)
                    bossDescs[string.lower(b.name)] = dLower
                    for _, alias in ipairs(type(b.aliases) == "table" and b.aliases or {}) do
                        if type(alias) == "string" then bossDescs[string.lower(alias)] = dLower end
                    end
                end
            end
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
            AddTarget(boss.name, name, boss, nil, boss.npcID)
            AddLandmark(boss.name, boss, false)
            local locBoss = Read(journal.LocalizeBossName, boss.name)
            if locBoss and locBoss ~= boss.name then
                AddTarget(locBoss, name, boss, nil, boss.npcID)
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
                local key = JournalNameKey(alias)
                if key and aliases[key] ~= name then aliases[key] = aliases[key] == nil and name or false end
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
                end
            end
            if #qList > 0 then
                journalQuestsByDungeon[dungeonName] = qList
            end
        end
    end
    return journalNames, journalTargets, journalNPCs, journalObjects, journalWings, journalQuestsByID, journalQuestsByName, journalQuestsByDungeon, journalLandmarks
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
        if lm.desc then
            local score = 0
            for word, w in pairs(weights) do
                if lm.roomPrefix and #word >= 5 and string.find(lm.roomPrefix, word, 1, true) then
                    -- Exact room/wing label before ":" in FDJ boss description (e.g. "The Rookery:", "Hall of Binding:")
                    score = score + math.max(w, 2)
                elseif string.find(lm.desc, word, 1, true) then
                    score = score + w
                end
            end
            if score > bestScore then
                best, bestScore, bestMatches = lm, score, 1
            elseif score > 0 and score == bestScore then
                bestMatches = bestMatches + 1
            end
        end
    end
    if bestScore >= 2 or (bestScore == 1 and bestMatches == 1) then return best end
    return nil
end

function Dungeons.GetTargetLocations(name, spawnData, objectID, npcID)
    local journal = _G.ForeverDungeonJournal_NS
    local names, targets, npcs, objects, wings, questsByID, questsByName, questsByDungeon, landmarksByDungeon = GetJournalIndex(journal)
    objectID = objectID or (spawnData and spawnData.objectID)
    npcID = npcID or (spawnData and spawnData.npcID)
    local lowerName = type(name) == "string" and string.lower(name) or nil
    local candidates = (objects and objects[objectID]) or (not objectID and npcs and npcs[npcID])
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
        local active = NS.DB.GetActiveQuestProgressForTarget(name, npcID, objectID)
        for _, q in ipairs(type(active) == "table" and active or {}) do
            if q.questID then AddQuestWing(questsByID[q.questID]) end
        end
    end
    if questsByName and lowerName and questsByName[lowerName] then
        for _, qInfo in pairs(questsByName[lowerName]) do
            AddQuestWing(qInfo)
        end
    end
    local hasOutdoorSpawns = false
    for _, zone in ipairs(spawnData and spawnData.zones or {}) do
        local info = GetMapInfo(zone.uiMapID)
        local d = NS.DB and NS.DB.GetDungeonArea and NS.DB.GetDungeonArea(zone.areaID)
        if not d and not IsNativeDungeon(info) and zone.hasCoords and zone.uiMapID and zone.uiMapID > 0 then
            hasOutdoorSpawns = true
            break
        end
    end
    if questsByDungeon and lowerName and #lowerName >= 5 and not next(questWingNotes) and not hasOutdoorSpawns then
        -- Match targets mentioned directly inside a dungeon quest's objective/note/pickup/turnin text.
        local candidatePages = {}
        for _, zone in ipairs(spawnData and spawnData.zones or {}) do
            local d = NS.DB and NS.DB.GetDungeonArea and NS.DB.GetDungeonArea(zone.areaID)
            local dName = d and (d.journalName or d.name) or zone.zoneName
            local aKey = JournalNameKey(dName)
            if aKey then
                if wings and wings[aKey] then
                    for _, p in ipairs(wings[aKey]) do candidatePages[p] = true end
                end
                local exactPage = names and names[aKey]
                if exactPage then candidatePages[exactPage] = true end
            end
        end
        local hasCandidates = next(candidatePages) ~= nil
        for dungeonName, qList in pairs(questsByDungeon) do
            if not hasCandidates or candidatePages[dungeonName] then
                for _, qInfo in ipairs(qList) do
                    if string.find(qInfo.primaryText, lowerName, 1, true)
                        or string.find(qInfo.secondaryText, lowerName, 1, true) then
                        AddQuestWing(qInfo)
                        break
                    end
                end
            end
        end
    end
    local function MatchesID(spot)
        return (not objectID or (not spot.npcID and (not spot.objectID or spot.objectID == objectID)))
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
    local spireRoom = SPIRE_OBJECTS[objectID] or SPIRE_NPCS[npcID]
        or (not objectID and not npcID and SPIRE_TARGET_NAMES[JournalNameKey(name)])
    local locations, byName, mappedZones = {}, {}, {}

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

    for _, zone in ipairs(spawnData and spawnData.zones or {}) do
        local info = GetMapInfo(zone.uiMapID)
        local dungeon = NS.DB and NS.DB.GetDungeonArea and NS.DB.GetDungeonArea(zone.areaID)
        if dungeon or IsNativeDungeon(info) then
            dungeon = dungeon or { name = (info and info.name) or zone.zoneName or "Unknown Dungeon" }
            local floors = GetNativeFloors(zone.uiMapID, dungeon.areaID ~= nil)
            if #floors == 0 then floors = GetNativeFloors(dungeon.uiMapID, dungeon.areaID ~= nil) end
            local areaKey = JournalNameKey(dungeon.journalName or dungeon.name)
            local pages = wings and wings[areaKey]
            local journalName = names and (names[areaKey] or names[JournalNameKey(dungeon.name)])
            if areaKey == "blackrockspire" and spireRoom then
                journalName, pages = LOWER_SPIRE, nil
            end
            local hasKnownWing = false
            if pages then
                for _, page in ipairs(pages) do
                    if knownSpots[page] or questWingNotes[page] then
                        journalName, hasKnownWing = page, true
                        break
                    end
                end
                journalName = journalName or pages[1]
            end
            if areaKey == "blackrockspire" then journalName = journalName or LOWER_SPIRE end
            local location = Add(dungeon, journalName)
            if location then
                if #floors == 0 then floors = GetNativeFloors(FindNativeMap(dungeon.name)) end
                if not location.floors or #floors > #location.floors then location.floors = floors end
                mappedZones[zone] = location
            end
            if pages and not hasKnownWing then
                for _, page in ipairs(pages) do
                    if page ~= journalName then Add({ name = page, entrances = dungeon.entrances }, page) end
                end
            end
        end
    end
    for journalName in pairs(knownSpots) do
        Add({ name = journalName, floors = GetNativeFloors(FindNativeMap(journalName)) }, journalName)
    end
    if #locations == 0 and not hasOutdoorSpawns then
        for journalName in pairs(questWingNotes) do
            Add({ name = journalName, floors = GetNativeFloors(FindNativeMap(journalName)) }, journalName)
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
                best, bestDistance = { uiMapID = id, x = x, y = y }, distance
            end
        end
    end
    return best
end

