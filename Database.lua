local addonName, NS = ...
local DB = {}
NS.DB = DB

local MAX_RESULTS_PER_CATEGORY = 50
local MAX_TOTAL_RESULTS = 80
local OTHER_QUESTS = "Other Quests"

local cachedQuestieDB = nil
local cachedZoneDB = nil
local mobRankByName = {}
local mobIDByName = {}
local objectIDByName = {}

-- Lazy name caches so repeated searches never re-deserialize QuestieDB
local questNameCache = {}      -- [questID] = name or false
local questLowerCache = {}     -- [questID] = lowerName
local questAreaByID = {}       -- [questID] = quest group name
local questAreaByZone = {}     -- [zoneOrSort] = quest group name
local itemNameCache = {}       -- [itemID]  = name or false
local itemLowerCache = {}      -- [itemID]  = lowerName
local objectOwnerCache = {}    -- [objectID] = { mobName, ... }
local mobSpawnCache = {}       -- [lowerMobName] = spawnData
local objectSpawnCache = {}    -- [lowerObjName] = spawnData
local questSpotByKey = {}      -- ["spot:qid:idx"] = spawnData
local questSpotByLower = {}    -- [lowerLabel] = spawnData
local zoneNPCsCache = nil      -- [zoneID] = { npcID, ... }
local npcIndex = {
    pointers = "NPCPointers", query = "QueryNPCSingle", names = {}, lowerNames = {}, idsByName = {},
    primaryIDs = mobIDByName, spawns = mobSpawnCache,
}
-- Upstream QuestieDB_Forever misnamed or internal-DND GameObject name corrections.
local OBJECT_NAME_OVERRIDES = {
    [176206] = "Davil's Libram",              -- QuestieDB_Forever mistakenly names 176206 "Chair" (actual in-game tooltip is "Davil's Libram")
    [148501] = "Corrupted Moonwell",          -- QuestieDB_Forever uses internal "(DND)" Spell Focus name
    [180673] = "High Chief Winterfall Cave",  -- QuestieDB_Forever uses internal Spell Focus name
}
local objectIndex = {
    pointers = "ObjectPointers", query = "QueryObjectSingle", names = {}, lowerNames = {}, idsByName = {},
    primaryIDs = objectIDByName, spawns = objectSpawnCache, nameOverrides = OBJECT_NAME_OVERRIDES,
}
local itemIndex = {
    pointers = "ItemPointers", query = "QueryItemSingle", names = itemNameCache, lowerNames = itemLowerCache,
    idsByName = {}, primaryIDs = {}, fuzzyNames = {}, pendingWatch = {},
}

local function NormalizeFuzzyItemKey(lower)
    if type(lower) ~= "string" or #lower < 10 or not string.find(lower, " ", 1, true) then
        return nil
    end
    local key = lower:gsub("[^%a%d]", ""):gsub("[aeiou]+", "a")
    return (#key >= 8) and key or nil
end

local function GetTimeMs()
    if debugprofilestop then
        return debugprofilestop()
    end
    return (GetTime and GetTime() or 0) * 1000
end

local function GetFrameBudgetMs()
    if InCombatLockdown and InCombatLockdown() then
        return 6
    end
    return 12
end

local function GetQuestieDB()
    if cachedQuestieDB then
        return cachedQuestieDB
    end
    if QuestieLoader and QuestieLoader.ImportModule then
        local ok, qdb = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieDB")
        if ok and qdb and qdb.QueryNPCSingle and qdb.QueryItemSingle and qdb.QueryQuestSingle then
            cachedQuestieDB = qdb
            return qdb
        end
    end
    return nil
end

local function SafeQuery(fn, ...)
    if not fn then return nil end
    local ok, res = pcall(fn, ...)
    if ok then
        return res
    end
    return nil
end

local function GetEntityName(qdb, index, id)
    local name = index.names[id]
    if name ~= nil then return name, index.lowerNames[id] end
    name = (index.nameOverrides and index.nameOverrides[id]) or SafeQuery(qdb[index.query], id, "name")
    if type(name) ~= "string" or name == "" then
        index.names[id] = false
        return false
    end

    local lower = string.lower(name)
    index.names[id], index.lowerNames[id] = name, lower
    local ids = index.idsByName[lower]
    if not ids then
        ids = {}
        index.idsByName[lower] = ids
    end
    ids[#ids + 1] = id
    if index == npcIndex then
        local curID = index.primaryIDs[lower]
        if not curID then
            index.primaryIDs[lower] = id
        elseif id ~= curID then
            -- Prefer Classic NPC IDs that have spawns/zoneID (and lower IDs) over unspawned SoD duplicates (200000+).
            local curZone = SafeQuery(qdb.QueryNPCSingle, curID, "zoneID") or 0
            local newZone = SafeQuery(qdb.QueryNPCSingle, id, "zoneID") or 0
            local curSpawns = SafeQuery(qdb.QueryNPCSingle, curID, "spawns")
            local newSpawns = SafeQuery(qdb.QueryNPCSingle, id, "spawns")
            local curHasLoc = (type(curZone) == "number" and curZone > 0) or (type(curSpawns) == "table" and next(curSpawns) ~= nil)
            local newHasLoc = (type(newZone) == "number" and newZone > 0) or (type(newSpawns) == "table" and next(newSpawns) ~= nil)
            if (newHasLoc and not curHasLoc) or (newHasLoc == curHasLoc and id < curID) then
                index.primaryIDs[lower] = id
            end
        end
    else
        index.primaryIDs[lower] = index.primaryIDs[lower] or id
    end
    -- A new same-name entry can add spawn points to the combined preview.
    if index.spawns then
        index.spawns[lower] = nil
    end
    if index == itemIndex then
        local fk = NormalizeFuzzyItemKey(lower)
        if fk then
            local prev = index.fuzzyNames[fk]
            if prev == nil then
                index.fuzzyNames[fk] = lower
            elseif prev ~= lower then
                index.fuzzyNames[fk] = false
            end
        end
        if index.pendingWatch and (index.pendingWatch[lower] or (fk and index.pendingWatch[fk])) then
            index.pendingWatch[lower] = nil
            if fk then index.pendingWatch[fk] = nil end
            if not index.pendingNotify and C_Timer and C_Timer.After and NS.OnSpawnNameIndexReady then
                index.pendingNotify = true
                C_Timer.After(0.05, function()
                    index.pendingNotify = false
                    if NS.OnSpawnNameIndexReady then NS.OnSpawnNameIndexReady() end
                end)
            end
        end
    end
    return name, lower
end

local function StartNameIndex(qdb, index)
    local pointers = qdb[index.pointers]
    if type(pointers) ~= "table" or not qdb[index.query] or index.source == pointers then return end
    index.source = pointers
    index.ready = false
    local iterate, state, cursor = pairs(pointers)
    local after = C_Timer and C_Timer.After
    local function BuildBatch(limit)
        if index.source ~= pointers then return end
        local deadline = GetTimeMs() + 3
        for _ = 1, limit do
            cursor = iterate(state, cursor)
            if cursor == nil then
                index.ready = true
                if after and NS.OnSpawnNameIndexReady then after(0, NS.OnSpawnNameIndexReady) end
                return
            end
            GetEntityName(qdb, index, cursor)
            if after and GetTimeMs() >= deadline then break end
        end
        if after then
            after(0, function() BuildBatch(200) end)
        end
    end
    -- Give small providers an immediate result, then share one cursor across all name lookups.
    BuildBatch(after and 32 or math.huge)
end

local function FindItemIDsByName(qdb, rawName)
    if not qdb or type(rawName) ~= "string" then return nil end
    local clean = rawName:match("^%s*(.-)%s*$")
    if not clean or clean == "" then return nil end
    local lower = string.lower(clean)

    -- 1) Fast O(1) exact/plural/fuzzy lookup in itemIndex
    local function lookupIndexed(key)
        local ids = key and itemIndex.idsByName[key]
        if type(ids) == "table" and #ids > 0 then return ids end
        return nil
    end

    local found = lookupIndexed(lower)
    if not found then
        if #lower > 4 and string.sub(lower, -3) == "ies" then
            found = lookupIndexed(string.sub(lower, 1, -4) .. "y")
        elseif #lower > 3 and string.sub(lower, -2) == "es" then
            found = lookupIndexed(string.sub(lower, 1, -3)) or lookupIndexed(string.sub(lower, 1, -2))
        elseif #lower > 3 and string.sub(lower, -1) == "s" then
            found = lookupIndexed(string.sub(lower, 1, -2))
        else
            found = lookupIndexed(lower .. "s") or lookupIndexed(lower .. "es")
        end
    end
    local fk = NormalizeFuzzyItemKey(lower)
    if not found and fk then
        local fuzzyLower = itemIndex.fuzzyNames[fk]
        if type(fuzzyLower) == "string" then
            found = lookupIndexed(fuzzyLower)
        end
    end
    if found then return found end

    -- 2) Instant client-cache lookup via GetItemInfo (zero wait if item is cached by WoW)
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local okI, _, link = pcall(getInfo, clean)
        if okI and not (issecretvalue and issecretvalue(link)) and type(link) == "string" then
            local idStr = link:match("item:(%d+)")
            local idNum = idStr and tonumber(idStr)
            if idNum and idNum > 0 then
                GetEntityName(qdb, itemIndex, idNum)
                return { idNum }
            end
        end
    end

    -- 3) Start async time-sliced itemIndex build and watch for this item so My Quests auto-refreshes when found
    if not itemIndex.ready then
        itemIndex.pendingWatch[lower] = true
        if fk then itemIndex.pendingWatch[fk] = true end
        StartNameIndex(qdb, itemIndex)
    end
    return nil
end

-- Verified numeric FileDataIDs (reliable on WoW: Forever 1.60.x modern client)
local ICON_QUEST_ACTIVE = 133738 -- Quest Book
local ICON_QUEST_DB     = 132049 -- Available Quest (!)
local ICON_ITEM_DEFAULT = 134400 -- Default item icon
local ICON_MOB_NORMAL   = 132222 -- Hunter Mark / Target
local ICON_MOB_ELITE    = 132147 -- Crossed Swords (Elite)
local ICON_MOB_RARE     = 137002 -- Gold Star (Rare)
local ICON_MOB_BOSS     = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8" -- Skull (Boss)
local ICON_MOB_CUSTOM   = 132222 -- Sniper Target
local ICON_OBJECT       = 132594 -- Chest / Ground Object / Cache
local ICON_LOCATION     = 134269 -- Map / Quest Location

function DB.GetObjectIcon()
    return ICON_OBJECT
end

function DB.GetLocationIcon()
    return ICON_LOCATION
end

function DB.IsKnownSpotName(name)
    if type(name) ~= "string" or name == "" then return false end
    return questSpotByLower[string.lower(name)] ~= nil
end

function DB.GetItemIcon(itemID)
    if not itemID then return ICON_ITEM_DEFAULT end
    local icon
    if C_Item and C_Item.GetItemIconByID then
        local ok, res = pcall(C_Item.GetItemIconByID, itemID)
        if ok and res then icon = res end
    elseif GetItemIcon then
        local ok, res = pcall(GetItemIcon, itemID)
        if ok and res then icon = res end
    end
    return icon or ICON_ITEM_DEFAULT
end

function DB.GetIconForRank(rank)
    if rank == 3 then
        return ICON_MOB_BOSS
    elseif rank == 2 or rank == 4 then
        return ICON_MOB_RARE
    elseif rank == 1 then
        return ICON_MOB_ELITE
    end
    return ICON_MOB_NORMAL
end

function DB.GetMobIcon(mobName)
    if not mobName then return ICON_MOB_NORMAL end
    local lower = string.lower(mobName)
    local rank = mobRankByName[lower]
    if rank ~= nil then
        return DB.GetIconForRank(rank)
    end
    if objectIDByName[lower] and not mobIDByName[lower] then
        return ICON_OBJECT
    end
    return ICON_MOB_NORMAL
end

function DB.IsKnownObjectName(name)
    if type(name) ~= "string" or name == "" then return false end
    local lower = string.lower(name)
    if objectIDByName[lower] and not mobIDByName[lower] then
        return true
    end
    return false
end

function DB.GetObjectIDByName(objName)
    if type(objName) ~= "string" or objName == "" then return nil end
    local lower = string.lower(objName)
    if not objectIDByName[lower] then
        local qdb = GetQuestieDB()
        if qdb then StartNameIndex(qdb, objectIndex) end
    end
    return objectIDByName[lower]
end

function DB.GetMobRankTag(mobName)
    if not mobName then return "" end
    local rank = mobRankByName[string.lower(mobName)]
    if rank == 3 then return " |cffff4444[Boss]|r"
    elseif rank == 2 then return " |cffcc88ff[Rare Elite]|r"
    elseif rank == 4 then return " |cffcc88ff[Rare]|r"
    elseif rank == 1 then return " |cffffd100[Elite]|r"
    end
    return ""
end

local function PersistMobNPCID(lower, npcID)
    if type(lower) == "string" and lower ~= "" and type(npcID) == "number" and npcID > 0 then
        mobIDByName[lower] = npcID
        if MobSniperDB and type(MobSniperDB.npcIDs) == "table" then
            MobSniperDB.npcIDs[lower] = npcID
        end
    end
end

function DB.RememberMobNPCID(mobName, npcID)
    if type(mobName) ~= "string" or mobName == "" or type(npcID) ~= "number" or npcID <= 0 then return end
    PersistMobNPCID(string.lower(mobName), npcID)
end

function DB.GetMobNPCID(mobName)
    if type(mobName) ~= "string" or mobName == "" then return nil end
    local lower = string.lower(mobName)
    if mobIDByName[lower] then
        return mobIDByName[lower]
    end
    if MobSniperDB and type(MobSniperDB.npcIDs) == "table" then
        local savedID = MobSniperDB.npcIDs[lower]
        if type(savedID) == "number" and savedID > 0 and (savedID < 200000 or not DB.HasQuestie()) then
            mobIDByName[lower] = savedID
            return savedID
        end
    end
    if MobSniperDB and type(MobSniperDB.recentSnipes) == "table" then
        for _, rec in ipairs(MobSniperDB.recentSnipes) do
            if rec and type(rec.name) == "string" and string.lower(rec.name) == lower and type(rec.npcID) == "number" and rec.npcID > 0 then
                PersistMobNPCID(lower, rec.npcID)
                return rec.npcID
            end
        end
    end
    local qdb = GetQuestieDB()
    if qdb then StartNameIndex(qdb, npcIndex) end
    return mobIDByName[lower]
end

function DB.GetMobNPCIDs(mobName)
    if type(mobName) ~= "string" or mobName == "" then return nil end
    local lower = string.lower(mobName)
    local out, seen = {}, {}
    local function addID(id)
        if type(id) == "number" and id > 0 and not seen[id] then
            seen[id] = true
            out[#out + 1] = id
        end
    end
    addID(DB.GetMobNPCID(mobName))
    local indexed = npcIndex and npcIndex.idsByName and npcIndex.idsByName[lower]
    if type(indexed) == "table" then
        for _, id in ipairs(indexed) do
            addID(id)
        end
    end
    return (#out > 0) and out or nil
end

local function GetZoneDB()
    if cachedZoneDB then
        return cachedZoneDB
    end
    if QuestieLoader and QuestieLoader.ImportModule then
        local ok, zdb = pcall(QuestieLoader.ImportModule, QuestieLoader, "ZoneDB")
        if ok and zdb and zdb.GetUiMapIdByAreaId then
            cachedZoneDB = zdb
            return zdb
        end
    end
    return nil
end

function DB.AreaIdToUiMapId(areaID)
    if type(areaID) ~= "number" or areaID <= 0 then return nil end
    local zdb = GetZoneDB()
    if zdb and zdb.GetUiMapIdByAreaId then
        local ok, uiMapID = pcall(zdb.GetUiMapIdByAreaId, zdb, areaID)
        if ok and type(uiMapID) == "number" and uiMapID > 0 then
            return uiMapID
        end
    end
    return nil
end

function DB.GetZoneName(uiMapID, areaID)
    if type(uiMapID) == "number" and uiMapID > 0 and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, uiMapID)
        if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
            return info.name
        end
    end
    if type(areaID) == "number" and areaID > 0 then
        local zdb = GetZoneDB()
        if zdb and zdb.GetLocalizedDungeonName then
            local ok, dName = pcall(zdb.GetLocalizedDungeonName, zdb, areaID)
            if ok and type(dName) == "string" and dName ~= "" then
                return dName
            end
        end
        if C_Map and C_Map.GetAreaInfo then
            local ok, aName = pcall(C_Map.GetAreaInfo, areaID)
            if ok and type(aName) == "string" and aName ~= "" then
                return aName
            end
        end
    end
    return "Unknown Zone"
end

function DB.GetDungeonArea(areaID)
    if type(areaID) ~= "number" or areaID <= 0 then return nil end
    local zoneDB = GetZoneDB()
    if not zoneDB then return nil end
    local name = SafeQuery(zoneDB.GetLocalizedDungeonName, zoneDB, areaID)
    if not name and not SafeQuery(zoneDB.IsDungeonZone, areaID) then return nil end
    local parent = SafeQuery(zoneDB.GetParentZoneId, zoneDB, areaID)
    local dungeons = SafeQuery(zoneDB.GetDungeons, zoneDB)
    local id = dungeons and parent and dungeons[parent] and parent or areaID
    local record = dungeons and dungeons[id]
    return {
        areaID = id,
        sourceAreaID = areaID,
        name = name or DB.GetZoneName(DB.AreaIdToUiMapId(id), id),
        journalName = record and record[1],
        entrances = SafeQuery(zoneDB.GetDungeonLocation, zoneDB, areaID),
        uiMapID = DB.AreaIdToUiMapId(id),
        sourceUiMapID = DB.AreaIdToUiMapId(areaID),
    }
end

local function GetQuestAreaName(qdb, questID)
    if not qdb or not questID then return OTHER_QUESTS end
    if questAreaByID[questID] then return questAreaByID[questID] end

    local areaID = SafeQuery(qdb.QueryQuestSingle, questID, "zoneOrSort")
    if type(areaID) ~= "number" then return OTHER_QUESTS end

    local name = questAreaByZone[areaID]
    if not name then
        if areaID > 0 then
            name = DB.GetZoneName(DB.AreaIdToUiMapId(areaID), areaID)
            if name == "Unknown Zone" then
                local zoneDB = GetZoneDB()
                name = zoneDB and SafeQuery(zoneDB.GetZoneName, areaID)
                if name == "Unknown Zone" then name = nil end
            end
        elseif areaID < 0 then
            local zoneDB = GetZoneDB()
            name = zoneDB and SafeQuery(zoneDB.GetCategoryName, areaID)
            if name == "Unknown Category" then name = nil end
        end
        if type(name) ~= "string" or name == "" then name = OTHER_QUESTS end
        questAreaByZone[areaID] = name
    end
    questAreaByID[questID] = name
    return name
end

function DB.GetPlayerMapCoords()
    if not C_Map or not C_Map.GetBestMapForUnit or not C_Map.GetPlayerMapPosition then
        return nil, nil, nil
    end
    local okM, uiMapID = pcall(C_Map.GetBestMapForUnit, "player")
    if not okM or (issecretvalue and issecretvalue(uiMapID)) or type(uiMapID) ~= "number" or uiMapID <= 0 then
        return nil, nil, nil
    end
    local okP, pos = pcall(C_Map.GetPlayerMapPosition, uiMapID, "player")
    if not okP or not pos or not pos.GetXY then
        return uiMapID, nil, nil
    end
    local okXY, px, py = pcall(pos.GetXY, pos)
    if not okXY or type(px) ~= "number" or type(py) ~= "number" then
        return uiMapID, nil, nil
    end
    if issecretvalue and (issecretvalue(px) or issecretvalue(py)) then
        return uiMapID, nil, nil
    end
    return uiMapID, px * 100, py * 100
end

local function CollectEntityIDs(index, lower, primaryID, exact)
    local ids = primaryID and { primaryID } or {}
    if not exact then
        for _, id in ipairs(index.idsByName[lower] or {}) do
            if id ~= primaryID then ids[#ids + 1] = id end
        end
    end
    return ids
end

-- Upstream QuestieDB area corrections for bosses/units with missing or wrong instance IDs.
local NPC_AREA_OVERRIDES = {
    [15114] = 1977, -- Gahz'ranka: Zul'Gurub (QuestieDB mistakenly lists Zul'Farrak 1176)
    [14988] = 1977, -- Ohgan: Zul'Gurub
    [15082] = 1977, -- Gri'lek: Zul'Gurub (Edge of Madness)
    [15083] = 1977, -- Hazza'rah: Zul'Gurub (Edge of Madness)
    [15084] = 1977, -- Renataki: Zul'Gurub (Edge of Madness)
    [15085] = 1977, -- Wushoolay: Zul'Gurub (Edge of Madness)
    [12018] = 2717, -- Majordomo Executus: Molten Core
    [15989] = 3456, -- Sapphiron: Naxxramas
    [15589] = 3428, -- Eye of C'Thun: Temple of Ahn'Qiraj
    [13378] = 2597, -- Frostwolf Shredder Unit: Alterac Valley
    [13416] = 2597, -- Stormpike Shredder Unit: Alterac Valley
    [13256] = 2597, -- Lokholar the Ice Lord: Alterac Valley
    [13419] = 2597, -- Ivus the Forest Lord: Alterac Valley
}

function DB.GetMobSpawnData(mobName, npcID, exact)
    if type(mobName) ~= "string" or mobName == "" then return nil end
    if type(npcID) ~= "number" or npcID <= 0 then npcID = nil end
    local lower = string.lower(mobName)
    local cacheKey = exact and npcID or lower
    local cached = mobSpawnCache[cacheKey]
    if cached ~= nil then
        return cached or nil
    end

    local qdb = GetQuestieDB()
    if not qdb then return nil end

    local resolvedID = npcID or DB.GetMobNPCID(mobName)
    local npcIDs = CollectEntityIDs(npcIndex, lower, resolvedID, exact)
    if #npcIDs == 0 then
        return nil
    end

    local byUiMap = {}
    local zoneList = {}
    local totalSpawns = 0
    local bestID = npcIDs[1]
    local bestRank = -1
    local bestHasLoc = false
    local fallbackZones = {}

    local function GetOrAddZone(areaID, zoneOnly)
        local uiMapID = DB.AreaIdToUiMapId(areaID) or 0
        local zKey = (uiMapID > 0) and ("m:" .. uiMapID) or ("a:" .. areaID)
        local zEntry = byUiMap[zKey]
        if not zEntry then
            zEntry = {
                areaID = areaID,
                uiMapID = uiMapID,
                zoneName = DB.GetZoneName(uiMapID, areaID),
                spawns = {},
                waypoints = {},
                zoneOnly = zoneOnly or nil,
                _seenPt = {},
            }
            byUiMap[zKey] = zEntry
            zoneList[#zoneList + 1] = zEntry
        end
        return zEntry
    end

    for _, id in ipairs(npcIDs) do
        local r = SafeQuery(qdb.QueryNPCSingle, id, "rank") or 0
        local overrideArea = NPC_AREA_OVERRIDES[id]
        local spawns = overrideArea and { [overrideArea] = {} } or SafeQuery(qdb.QueryNPCSingle, id, "spawns")
        local hasExplicit = type(spawns) == "table" and next(spawns) ~= nil
        local zCheck = SafeQuery(qdb.QueryNPCSingle, id, "zoneID")
        local hasLoc = hasExplicit or (type(zCheck) == "number" and zCheck > 0)
        if (hasLoc and not bestHasLoc)
            or (hasLoc == bestHasLoc and (r > bestRank or (r == bestRank and id < bestID))) then
            bestHasLoc = hasLoc
            bestRank = r
            bestID = id
        end
        if hasExplicit then
            for areaID, pts in pairs(spawns) do
                if type(areaID) == "number" and areaID > 0 and type(pts) == "table" then
                    local zEntry = GetOrAddZone(areaID, false)
                    for _, pt in ipairs(pts) do
                        local x = type(pt) == "table" and pt[1]
                        local y = type(pt) == "table" and pt[2]
                        if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 and x <= 100 and y <= 100 then
                            local pk = string.format("%.2f:%.2f", x, y)
                            if not zEntry._seenPt[pk] then
                                zEntry._seenPt[pk] = true
                                zEntry.spawns[#zEntry.spawns + 1] = { x, y }
                                totalSpawns = totalSpawns + 1
                            end
                        end
                    end
                end
            end
        end

        local waypoints = not overrideArea and SafeQuery(qdb.QueryNPCSingle, id, "waypoints") or nil
        if type(waypoints) == "table" and next(waypoints) ~= nil then
            hasExplicit = true
            for areaID, routes in pairs(waypoints) do
                if type(areaID) == "number" and areaID > 0 and type(routes) == "table" then
                    local zEntry = GetOrAddZone(areaID, false)
                    for _, route in ipairs(routes) do
                        if type(route) == "table" and #route >= 2 then
                            local cleanRoute = {}
                            for _, pt in ipairs(route) do
                                local x = type(pt) == "table" and pt[1]
                                local y = type(pt) == "table" and pt[2]
                                if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 and x <= 100 and y <= 100 then
                                    cleanRoute[#cleanRoute + 1] = { x, y }
                                end
                            end
                            if #cleanRoute >= 2 then
                                zEntry.waypoints[#zEntry.waypoints + 1] = cleanRoute
                            end
                        end
                    end
                end
            end
        end

        if not hasExplicit then
            local areaID = SafeQuery(qdb.QueryNPCSingle, id, "zoneID")
            if type(areaID) == "number" and areaID > 0 then
                fallbackZones[#fallbackZones + 1] = areaID
            end
        end
    end

    -- Only fall back to zoneID-only records when no matching NPC had explicit spawns/waypoints.
    -- Prevents unspawned SoD duplicate NPCs (e.g. Karazhan Crypts Diseased Ghoul 238206) from polluting real mobs.
    if #zoneList == 0 then
        for _, areaID in ipairs(fallbackZones) do
            if DB.GetDungeonArea(areaID) or (DB.AreaIdToUiMapId(areaID) or 0) > 0 then
                GetOrAddZone(areaID, true)
            end
        end
    end

    -- Compute centroid & clean internal dedupe table
    for _, zEntry in ipairs(zoneList) do
        zEntry._seenPt = nil
        zEntry.hasCoords = (#zEntry.spawns > 0)
        if #zEntry.spawns > 0 then
            local sx, sy = 0, 0
            for _, pt in ipairs(zEntry.spawns) do
                sx = sx + pt[1]
                sy = sy + pt[2]
            end
            zEntry.centerX = sx / #zEntry.spawns
            zEntry.centerY = sy / #zEntry.spawns
        elseif #zEntry.waypoints > 0 and #zEntry.waypoints[1] > 0 then
            zEntry.centerX = zEntry.waypoints[1][1][1]
            zEntry.centerY = zEntry.waypoints[1][1][2]
            zEntry.hasCoords = true
        end
    end

    table.sort(zoneList, function(a, b)
        if a.hasCoords ~= b.hasCoords then return a.hasCoords end
        if #a.spawns ~= #b.spawns then return #a.spawns > #b.spawns end
        return (a.zoneName or "") < (b.zoneName or "")
    end)

    local data = {
        mobName = mobName,
        npcID = bestID,
        rank = bestRank >= 0 and bestRank or 0,
        totalSpawns = totalSpawns,
        zones = zoneList,
    }
    if not exact and bestRank >= 0 then
        PersistMobNPCID(lower, bestID)
        mobRankByName[lower] = bestRank
    end
    mobSpawnCache[cacheKey] = data
    return data
end

local function RegisterQuestSpot(label, spotKey, questID, spawnList)
    if type(label) ~= "string" or label == "" or type(spotKey) ~= "string" or type(spawnList) ~= "table" then
        return nil
    end
    local existing = questSpotByKey[spotKey]
    if existing then
        questSpotByLower[string.lower(label)] = existing
        return existing
    end

    local byUiMap = {}
    local zoneList = {}
    local totalSpawns = 0
    for areaID, pts in pairs(spawnList) do
        local numArea = tonumber(areaID)
        if type(numArea) == "number" and numArea > 0 and type(pts) == "table" then
            local uiMapID = DB.AreaIdToUiMapId(numArea) or 0
            local zKey = (uiMapID > 0) and ("m:" .. uiMapID) or ("a:" .. numArea)
            local zEntry = byUiMap[zKey]
            if not zEntry then
                zEntry = {
                    areaID = numArea,
                    uiMapID = uiMapID,
                    zoneName = DB.GetZoneName(uiMapID, numArea),
                    spawns = {},
                    waypoints = {},
                    _seenPt = {},
                }
                byUiMap[zKey] = zEntry
                zoneList[#zoneList + 1] = zEntry
            end
            for _, pt in ipairs(pts) do
                local x = type(pt) == "table" and pt[1]
                local y = type(pt) == "table" and pt[2]
                if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 and x <= 100 and y <= 100 then
                    local pk = string.format("%.2f:%.2f", x, y)
                    if not zEntry._seenPt[pk] then
                        zEntry._seenPt[pk] = true
                        zEntry.spawns[#zEntry.spawns + 1] = { x, y }
                        totalSpawns = totalSpawns + 1
                    end
                end
            end
        end
    end

    if totalSpawns == 0 then return nil end

    for _, zEntry in ipairs(zoneList) do
        zEntry._seenPt = nil
        zEntry.hasCoords = (#zEntry.spawns > 0)
        if #zEntry.spawns > 0 then
            local sx, sy = 0, 0
            for _, pt in ipairs(zEntry.spawns) do
                sx = sx + pt[1]
                sy = sy + pt[2]
            end
            zEntry.centerX = sx / #zEntry.spawns
            zEntry.centerY = sy / #zEntry.spawns
        end
    end

    table.sort(zoneList, function(a, b)
        if a.hasCoords ~= b.hasCoords then return a.hasCoords end
        if #a.spawns ~= #b.spawns then return #a.spawns > #b.spawns end
        return (a.zoneName or "") < (b.zoneName or "")
    end)

    local data = {
        mobName = label,
        npcID = nil,
        objectID = nil,
        isObject = false,
        isSpot = true,
        spotKey = spotKey,
        questID = questID,
        rank = 0,
        totalSpawns = totalSpawns,
        zones = zoneList,
    }
    questSpotByKey[spotKey] = data
    questSpotByLower[string.lower(label)] = data
    return data
end

function DB.GetSpotSpawnData(spotKeyOrName)
    if type(spotKeyOrName) ~= "string" or spotKeyOrName == "" then return nil end
    local found = questSpotByKey[spotKeyOrName]
    if found then return found end
    local qidStr = spotKeyOrName:match("^spot:(%d+):")
    if qidStr then
        local qid = tonumber(qidStr)
        if qid and qid > 0 and DB.GetMobsForQuestID then
            DB.GetMobsForQuestID(qid, false)
            found = questSpotByKey[spotKeyOrName]
            if found then return found end
        end
    end
    return questSpotByLower[string.lower(spotKeyOrName)]
end

function DB.GetObjectSpawnData(objName, objectID, exact)
    if type(objName) ~= "string" or objName == "" then return nil end
    local lower = string.lower(objName)
    local idList = nil
    local cacheKey = lower
    if type(objectID) == "table" then
        local seenID = {}
        idList = {}
        for _, oid in ipairs(objectID) do
            if type(oid) == "number" and oid > 0 and not seenID[oid] then
                seenID[oid] = true
                idList[#idList + 1] = oid
            end
        end
        if exact and #idList > 0 then
            table.sort(idList)
            cacheKey = "ids:" .. table.concat(idList, ",")
        end
    elseif exact and type(objectID) == "number" and objectID > 0 then
        cacheKey = objectID
    end

    local cached = objectSpawnCache[cacheKey]
    if cached ~= nil then
        return cached or nil
    end

    local qdb = GetQuestieDB()
    if not qdb or not qdb.QueryObjectSingle then return nil end

    local ids
    if idList and #idList > 0 then
        ids = {}
        local seenID = {}
        for _, oid in ipairs(idList) do
            ids[#ids + 1] = oid
            seenID[oid] = true
        end
        objectIDByName[lower] = objectIDByName[lower] or ids[1]
        if not exact then
            for _, oid in ipairs(objectIndex.idsByName[lower] or {}) do
                if not seenID[oid] then
                    seenID[oid] = true
                    ids[#ids + 1] = oid
                end
            end
        end
    else
        local resolvedID = type(objectID) == "number" and objectID > 0 and objectID or DB.GetObjectIDByName(objName)
        if resolvedID then objectIDByName[lower] = objectIDByName[lower] or resolvedID end
        ids = CollectEntityIDs(objectIndex, lower, resolvedID, exact)
    end
    if #ids == 0 then
        return nil
    end

    local byUiMap = {}
    local zoneList = {}
    local totalSpawns = 0
    local fallbackZones = {}

    local function GetOrAddObjZone(areaID, zoneOnly)
        local uiMapID = DB.AreaIdToUiMapId(areaID) or 0
        local zKey = (uiMapID > 0) and ("m:" .. uiMapID) or ("a:" .. areaID)
        local zEntry = byUiMap[zKey]
        if not zEntry then
            zEntry = {
                areaID = areaID,
                uiMapID = uiMapID,
                zoneName = DB.GetZoneName(uiMapID, areaID),
                spawns = {},
                waypoints = {},
                zoneOnly = zoneOnly or nil,
                _seenPt = {},
            }
            byUiMap[zKey] = zEntry
            zoneList[#zoneList + 1] = zEntry
        end
        return zEntry
    end

    for _, id in ipairs(ids) do
        local spawns = SafeQuery(qdb.QueryObjectSingle, id, "spawns")
        if type(spawns) == "table" and next(spawns) ~= nil then
            for areaID, pts in pairs(spawns) do
                if type(areaID) == "number" and areaID > 0 and type(pts) == "table" then
                    local zEntry = GetOrAddObjZone(areaID, false)
                    for _, pt in ipairs(pts) do
                        local x = type(pt) == "table" and pt[1]
                        local y = type(pt) == "table" and pt[2]
                        if type(x) == "number" and type(y) == "number" and x >= 0 and y >= 0 and x <= 100 and y <= 100 then
                            local pk = string.format("%.2f:%.2f", x, y)
                            if not zEntry._seenPt[pk] then
                                zEntry._seenPt[pk] = true
                                zEntry.spawns[#zEntry.spawns + 1] = { x, y }
                                totalSpawns = totalSpawns + 1
                            end
                        end
                    end
                end
            end
        else
            local areaID = SafeQuery(qdb.QueryObjectSingle, id, "zoneID")
            if type(areaID) == "number" and areaID > 0 then
                fallbackZones[#fallbackZones + 1] = areaID
            end
        end
    end

    if #zoneList == 0 then
        for _, areaID in ipairs(fallbackZones) do
            if DB.GetDungeonArea(areaID) or (DB.AreaIdToUiMapId(areaID) or 0) > 0 then
                GetOrAddObjZone(areaID, true)
            end
        end
    end

    for _, zEntry in ipairs(zoneList) do
        zEntry._seenPt = nil
        zEntry.hasCoords = (#zEntry.spawns > 0)
        if #zEntry.spawns > 0 then
            local sx, sy = 0, 0
            for _, pt in ipairs(zEntry.spawns) do
                sx = sx + pt[1]
                sy = sy + pt[2]
            end
            zEntry.centerX = sx / #zEntry.spawns
            zEntry.centerY = sy / #zEntry.spawns
        end
    end

    table.sort(zoneList, function(a, b)
        if a.hasCoords ~= b.hasCoords then return a.hasCoords end
        if #a.spawns ~= #b.spawns then return #a.spawns > #b.spawns end
        return (a.zoneName or "") < (b.zoneName or "")
    end)

    local data = {
        mobName = objName,
        npcID = nil,
        objectID = ids[1],
        isObject = true,
        rank = 0,
        totalSpawns = totalSpawns,
        zones = zoneList,
    }
    objectSpawnCache[cacheKey] = data
    return data
end

-- Unified spawn lookup: resolves explicit spots/objects, watched quest-scoped targets, then NPC -> Object -> Spot
function DB.GetSpawnData(name, npcID, objectID, exact)
    if type(name) ~= "string" or name == "" then return nil end
    if type(objectID) == "string" and string.sub(objectID, 1, 5) == "spot:" then
        return DB.GetSpotSpawnData(objectID)
    end
    if not npcID and not objectID and not exact and NS.GetWatchedTargetMeta then
        local meta = NS.GetWatchedTargetMeta(name)
        if meta then
            if meta.spotKey then
                local sd = DB.GetSpotSpawnData(meta.spotKey)
                if sd then return sd end
            elseif meta.exactObject and (meta.objectIDs or meta.objectID) then
                local od = DB.GetObjectSpawnData(name, meta.objectIDs or meta.objectID, true)
                if od and #od.zones > 0 then return od end
            end
        end
    end
    if (type(objectID) == "number" and objectID > 0) or (type(objectID) == "table" and #objectID > 0) then
        return DB.GetObjectSpawnData(name, objectID, exact)
    end
    if exact and npcID then return DB.GetMobSpawnData(name, npcID, true) end
    local lower = string.lower(name)
    if objectIDByName[lower] and not mobIDByName[lower] then
        local od = DB.GetObjectSpawnData(name, objectIDByName[lower])
        if od and #od.zones > 0 then return od end
    end
    local md = DB.GetMobSpawnData(name, npcID)
    if md and #md.zones > 0 then
        return md
    end
    local od = DB.GetObjectSpawnData(name)
    if od and #od.zones > 0 then
        return od
    end
    local sd = DB.GetSpotSpawnData(name)
    if sd and #sd.zones > 0 then
        return sd
    end
    return md or od
end

function DB.ComputeDistanceYards(uiMapID, x1, y1, x2, y2)
    if type(x1) ~= "number" or type(y1) ~= "number" or type(x2) ~= "number" or type(y2) ~= "number" then
        return nil
    end
    local dx = (x2 - x1) / 100
    local dy = (y2 - y1) / 100
    if type(uiMapID) == "number" and uiMapID > 0 and C_Map and C_Map.GetMapWorldSize then
        local ok, mapW, mapH = pcall(C_Map.GetMapWorldSize, uiMapID)
        if ok and type(mapW) == "number" and type(mapH) == "number" and mapW > 0 and mapH > 0 then
            local wx = dx * mapW
            local wy = dy * mapH
            return math.floor(math.sqrt(wx * wx + wy * wy) + 0.5)
        end
    end
    return nil
end

function DB.FindNearestSpawn(spawnData, playerUiMapID, playerX, playerY)
    if not spawnData or type(spawnData.zones) ~= "table" or #spawnData.zones == 0 then
        return nil
    end

    -- Prefer spawns in the player's current zone if available
    if type(playerUiMapID) == "number" and playerUiMapID > 0 then
        for _, z in ipairs(spawnData.zones) do
            if z.uiMapID == playerUiMapID and z.hasCoords then
                local bestPt = nil
                local bestDistSq = nil
                local pts = (#z.spawns > 0) and z.spawns or (z.waypoints[1] or {})
                for _, pt in ipairs(pts) do
                    if type(playerX) == "number" and type(playerY) == "number" then
                        local dx = pt[1] - playerX
                        local dy = pt[2] - playerY
                        local dSq = dx * dx + dy * dy
                        if not bestDistSq or dSq < bestDistSq then
                            bestDistSq = dSq
                            bestPt = pt
                        end
                    elseif not bestPt then
                        bestPt = pt
                    end
                end
                if bestPt then
                    return {
                        uiMapID = z.uiMapID,
                        areaID = z.areaID,
                        zoneName = z.zoneName,
                        x = bestPt[1],
                        y = bestPt[2],
                        dist = bestDistSq and math.sqrt(bestDistSq) or nil,
                        yards = DB.ComputeDistanceYards(z.uiMapID, playerX, playerY, bestPt[1], bestPt[2]),
                        sameZone = true,
                    }
                end
            end
        end
    end

    -- Otherwise return the primary zone's spawn closest to its cluster centroid
    for _, z in ipairs(spawnData.zones) do
        if z.uiMapID and z.uiMapID > 0 and z.hasCoords then
            local pts = (#z.spawns > 0) and z.spawns or (z.waypoints[1] or {})
            local bestPt = pts[1]
            if #pts > 1 and z.centerX and z.centerY then
                local bestDistSq = nil
                for _, pt in ipairs(pts) do
                    local dx = pt[1] - z.centerX
                    local dy = pt[2] - z.centerY
                    local dSq = dx * dx + dy * dy
                    if not bestDistSq or dSq < bestDistSq then
                        bestDistSq = dSq
                        bestPt = pt
                    end
                end
            end
            if bestPt then
                return {
                    uiMapID = z.uiMapID,
                    areaID = z.areaID,
                    zoneName = z.zoneName,
                    x = bestPt[1],
                    y = bestPt[2],
                    dist = nil,
                    sameZone = false,
                }
            end
        end
    end

    return nil
end

function DB.WarmSpawnNameIndexes()
    local qdb = GetQuestieDB()
    if not qdb then return end
    StartNameIndex(qdb, npcIndex)
    StartNameIndex(qdb, objectIndex)
    StartNameIndex(qdb, itemIndex)
end

function DB.HasQuestie()
    local qdb = GetQuestieDB()
    return qdb ~= nil and (qdb.QuestPointers ~= nil or qdb.NPCPointers ~= nil or qdb.ItemPointers ~= nil or qdb.ObjectPointers ~= nil)
end

local function AddUnique(list, seen, value)
    if type(value) == "string" and value ~= "" and not seen[value] then
        seen[value] = true
        list[#list + 1] = value
    end
end

local function RecordNPCName(qdb, npcID, list, seen)
    local npcName, lower = GetEntityName(qdb, npcIndex, npcID)
    if npcName then
        if mobRankByName[lower] == nil then
            local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank")
            if type(rank) == "number" then
                mobRankByName[lower] = rank
            end
        end
        AddUnique(list, seen, npcName)
        return npcName
    end
end

local GENERIC_WORLD_CHEST_NAMES = {
    ["battered chest"] = true, ["solid chest"] = true, ["large battered chest"] = true,
    ["large solid chest"] = true, ["large iron bound chest"] = true, ["large mithril bound chest"] = true,
    ["iron bound chest"] = true, ["mithril bound chest"] = true, ["dented chest"] = true,
    ["alliance chest"] = true, ["horde chest"] = true, ["armor crate"] = true,
    ["hidden strongbox"] = true, ["waterlogged chest"] = true, ["tattered chest"] = true,
    ["primitive chest"] = true, ["worn chest"] = true, ["mossy footlocker"] = true,
    ["battered footlocker"] = true, ["dented footlocker"] = true, ["scarlet footlocker"] = true,
    ["waterlogged footlocker"] = true, ["blasting supplies"] = true,
}

local GENERIC_CONTAINER_PATTERNS = {
    "lockbox", "junkbox", "locked chest", "trunk", "heavy crate",
    "of spoils", "hoard of the black dragonflight",
    "oozing bag", "slimy bag", "scum covered bag",
    "picnic basket", "wrapped package", "rocket boots",
    "box of supplies", "cenarion circle cache",
}

local function IsGenericContainerName(lowerName)
    if type(lowerName) ~= "string" or lowerName == "" then return false end
    for _, pat in ipairs(GENERIC_CONTAINER_PATTERNS) do
        if string.find(lowerName, pat, 1, true) then
            return true
        end
    end
    return false
end

local function CollectItemNPCs(qdb, itemID, mobs, seen, visitedItems, depth, outObjects, seenObjects, npcSources)
    if not itemID or visitedItems[itemID] or depth > 4 then return end
    visitedItems[itemID] = true

    local hasDirectNPC = false
    local npcDrops = SafeQuery(qdb.QueryItemSingle, itemID, "npcDrops")
    if type(npcDrops) == "table" and #npcDrops > 0 then
        for _, npcID in ipairs(npcDrops) do
            local name = RecordNPCName(qdb, npcID, mobs, seen)
            if name then
                hasDirectNPC = true
                if npcSources then npcSources[npcID] = name end
            end
        end
    end

    local vendors = SafeQuery(qdb.QueryItemSingle, itemID, "vendors")
    local vendorCount = (type(vendors) == "table") and #vendors or 0
    local hasDirectVendor = vendorCount > 0

    local hasDirectObj = false
    if outObjects and not (hasDirectNPC and hasDirectVendor) and vendorCount < 20 then
        local objectDrops = SafeQuery(qdb.QueryItemSingle, itemID, "objectDrops")
        if type(objectDrops) == "table" then
            for _, objID in ipairs(objectDrops) do
                if objID and not seenObjects[objID] then
                    local oName, oLower = GetEntityName(qdb, objectIndex, objID)
                    if oName and oLower and not GENERIC_WORLD_CHEST_NAMES[oLower] then
                        seenObjects[objID] = true
                        outObjects[#outObjects + 1] = objID
                        hasDirectObj = true
                    end
                end
            end
        end
    end

    -- Container items (clams, satchels, necklaces): only recurse when item has no direct mob/object/vendor source,
    -- and never traverse generic world treasure/pickpocket containers (lockboxes, junkboxes, spoils, trunks, crates).
    if not hasDirectNPC and not hasDirectObj and not hasDirectVendor then
        local itemDrops = SafeQuery(qdb.QueryItemSingle, itemID, "itemDrops")
        if type(itemDrops) == "table" then
            for _, containerItemID in ipairs(itemDrops) do
                local cName = itemNameCache[containerItemID]
                if cName == nil then
                    local raw = SafeQuery(qdb.QueryItemSingle, containerItemID, "name")
                    if type(raw) == "string" then
                        cName = raw
                        itemNameCache[containerItemID] = raw
                        itemLowerCache[containerItemID] = string.lower(raw)
                    else
                        itemNameCache[containerItemID] = false
                        cName = false
                    end
                end
                local cLower = cName and (itemLowerCache[containerItemID] or string.lower(cName)) or nil
                if not IsGenericContainerName(cLower) then
                    CollectItemNPCs(qdb, containerItemID, mobs, seen, visitedItems, depth + 1, outObjects, seenObjects, npcSources)
                end
            end
        end
    end
end

local function EnsureZoneNPCsIndex(qdb)
    if zoneNPCsCache then return zoneNPCsCache end
    zoneNPCsCache = {}
    if not qdb or type(qdb.NPCPointers) ~= "table" then
        return zoneNPCsCache
    end
    local function addToZone(zID, npcID)
        if type(zID) ~= "number" or zID <= 0 then return end
        local list = zoneNPCsCache[zID]
        if not list then
            list = {}
            zoneNPCsCache[zID] = list
        end
        list[#list + 1] = npcID
    end
    for npcID in pairs(qdb.NPCPointers) do
        local zID = SafeQuery(qdb.QueryNPCSingle, npcID, "zoneID")
        if type(zID) == "number" and zID > 0 then
            addToZone(zID, npcID)
        else
            local spawns = SafeQuery(qdb.QueryNPCSingle, npcID, "spawns")
            if type(spawns) == "table" then
                for spawnZoneID in pairs(spawns) do
                    addToZone(spawnZoneID, npcID)
                end
            end
        end
    end
    return zoneNPCsCache
end

local function GetCachedNPCLower(qdb, npcID)
    return select(2, GetEntityName(qdb, npcIndex, npcID))
end

local function IsWordMatchInText(haystackLower, needleLower, allowPlural)
    local startIdx = 1
    local nLen = #needleLower
    while true do
        local s, e = string.find(haystackLower, needleLower, startIdx, true)
        if not s then return false end
        local before = (s > 1) and string.sub(haystackLower, s - 1, s - 1) or " "
        if not before:match("[%a]") then
            local after = (e < #haystackLower) and string.sub(haystackLower, e + 1, e + 1) or " "
            if not after:match("[%a]") then
                return true
            end
            if allowPlural and nLen >= 5 then
                if after == "s" then
                    local after2 = (e + 1 < #haystackLower) and string.sub(haystackLower, e + 2, e + 2) or " "
                    if not after2:match("[%a]") then return true end
                elseif after == "e" and string.sub(haystackLower, e + 2, e + 2) == "s" then
                    local after3 = (e + 2 < #haystackLower) and string.sub(haystackLower, e + 3, e + 3) or " "
                    if not after3:match("[%a]") then return true end
                end
            end
        end
        startIdx = s + nLen
    end
end

local GENERIC_OWNER_WORDS = {
    ["fallen"] = true, ["captain"] = true, ["witch doctor"] = true, ["smuggler"] = true,
    ["raider"] = true, ["apothecary"] = true, ["scarlet"] = true, ["defias"] = true,
    ["kurzen"] = true, ["kolkar"] = true, ["syndicate"] = true, ["shadow"] = true,
}

local function AddOwnerCandidate(raw, out, seen)
    if type(raw) ~= "string" then return end
    local owner = raw:gsub("^the%s+", ""):gsub("[%.,!%?:;]+$", ""):match("^%s*(.-)%s*$")
    if #owner >= 3 and not GENERIC_OWNER_WORDS[owner] and not seen[owner] then
        seen[owner] = true
        out[#out + 1] = owner
    end
end

local function ExtractPossessiveOwners(text, out, seen)
    if type(text) ~= "string" or text == "" then return end
    local lower = string.lower(text)

    -- Leading possessive: "Araj's Phylactery" -> "araj", "Baroness Anastari's Heirloom" -> "baroness anastari"
    local owner = lower:match("^(.-)'s%s")
    if owner then
        AddOwnerCandidate(owner, out, seen)
    else
        -- Trailing-s possessive: "Somnus' ..." -> "somnus"
        local sOwner = lower:match("^(.-s)'%s")
        if sOwner then
            AddOwnerCandidate(sOwner, out, seen)
        end
    end

    -- Mid-phrase possessive token: "Shard of Araj's Phylactery" -> "araj"
    for token in lower:gmatch("([%a][%a%-]+)'s%s") do
        AddOwnerCandidate(token, out, seen)
    end

    -- "X of <BossName>" (e.g. "Phylactery of Kel'Thuzad", "Head of Onyxia")
    local ofTail = lower:match("%sof%s+(.+)$")
    if ofTail then
        AddOwnerCandidate(ofTail, out, seen)
    end
end

local function NameMatchesOwner(lowerName, owner)
    if lowerName == owner then return true end
    local oLen = #owner
    local prefix = string.sub(lowerName, 1, oLen)
    if prefix == owner then
        local nextCh = string.sub(lowerName, oLen + 1, oLen + 1)
        if nextCh == " " or nextCh == "," or nextCh == "'" then
            return true
        end
    end
    if string.find(lowerName, " " .. owner .. " ", 1, true) then
        return true
    end
    if #lowerName > oLen and string.sub(lowerName, -(oLen + 1)) == (" " .. owner) then
        return true
    end
    return false
end

local function IsHostileOrNeutralToPlayer(friendlyToFaction)
    if not friendlyToFaction or friendlyToFaction == "" then
        return true
    end
    if friendlyToFaction == "AH" then
        return false
    end
    local pFaction = UnitFactionGroup and UnitFactionGroup("player")
    if issecretvalue and issecretvalue(pFaction) then pFaction = nil end
    if pFaction == "Alliance" and friendlyToFaction == "A" then
        return false
    end
    if pFaction == "Horde" and friendlyToFaction == "H" then
        return false
    end
    return true
end

local function ResolveObjectOwnerMobs(qdb, objectID, contextText, mobs, seen, fallbackZoneID)
    if not qdb or not objectID then return end

    local objName = qdb.QueryObjectSingle and (GetEntityName(qdb, objectIndex, objectID) or nil)
    local owners, ownerSeen = {}, {}
    ExtractPossessiveOwners(objName, owners, ownerSeen)
    ExtractPossessiveOwners(contextText, owners, ownerSeen)

    local cacheKey = tostring(objectID) .. ":" .. tostring(fallbackZoneID or 0) .. ":" .. table.concat(owners, "|")
    local cached = objectOwnerCache[cacheKey]
    if cached ~= nil then
        for _, m in ipairs(cached) do
            AddUnique(mobs, seen, m)
        end
        return
    end

    local found = {}
    local foundSeen = {}
    local objSpawns = qdb.QueryObjectSingle and SafeQuery(qdb.QueryObjectSingle, objectID, "spawns")
    local objZone = qdb.QueryObjectSingle and SafeQuery(qdb.QueryObjectSingle, objectID, "zoneID")

    local objZones = {}
    local objZoneList = {}
    local validCoordsByZone = {}
    local totalValidCoords = 0

    if type(objSpawns) == "table" then
        for zID, coords in pairs(objSpawns) do
            if type(zID) == "number" and zID > 0 then
                if not objZones[zID] then
                    objZones[zID] = true
                    objZoneList[#objZoneList + 1] = zID
                end
                if type(coords) == "table" then
                    for _, pt in ipairs(coords) do
                        local ox, oy = type(pt) == "table" and pt[1], type(pt) == "table" and pt[2]
                        if type(ox) == "number" and type(oy) == "number" and ox >= 0 and oy >= 0 then
                            local list = validCoordsByZone[zID]
                            if not list then
                                list = {}
                                validCoordsByZone[zID] = list
                            end
                            list[#list + 1] = { ox, oy }
                            totalValidCoords = totalValidCoords + 1
                        end
                    end
                end
            end
        end
    end
    if type(objZone) == "number" and objZone > 0 and not objZones[objZone] then
        objZones[objZone] = true
        objZoneList[#objZoneList + 1] = objZone
    end
    if type(fallbackZoneID) == "number" and fallbackZoneID > 0 and not objZones[fallbackZoneID] then
        objZones[fallbackZoneID] = true
        objZoneList[#objZoneList + 1] = fallbackZoneID
    end

    -- Gather candidate NPCs in the object's (or quest's) zone(s)
    local candidateNPCs = {}
    local seenNPC = {}
    if #objZoneList > 0 then
        local zIndex = EnsureZoneNPCsIndex(qdb)
        for _, zID in ipairs(objZoneList) do
            local list = zIndex[zID]
            if list then
                for _, npcID in ipairs(list) do
                    if not seenNPC[npcID] then
                        seenNPC[npcID] = true
                        candidateNPCs[#candidateNPCs + 1] = npcID
                    end
                end
            end
        end
    end

    -- Possessive / "of <Name>" owner match for genuine boss-spawned objects (e.g. "Araj's Phylactery" -> "Araj the Summoner").
    -- Deliberately strict so pure gathering/ground-object quests (chests, books, herbs, shrines) fall through to Ground Object Radar
    -- instead of being hijacked by random nearby patrol/trash mobs or friendly quest-givers.
    if #owners > 0 then
        local function IsUniqueBossOwner(npcID)
            local friendly = SafeQuery(qdb.QueryNPCSingle, npcID, "friendlyToFaction")
            if friendly and friendly ~= "" then return false end
            local npcSpawns = SafeQuery(qdb.QueryNPCSingle, npcID, "spawns")
            local npcValidCount = 0
            local minDistSq = nil
            if type(npcSpawns) == "table" then
                for zID, npts in pairs(npcSpawns) do
                    if type(npts) == "table" then
                        local objPts = validCoordsByZone[zID]
                        for _, npt in ipairs(npts) do
                            local nx, ny = type(npt) == "table" and npt[1], type(npt) == "table" and npt[2]
                            if type(nx) == "number" and type(ny) == "number" and nx >= 0 and ny >= 0 then
                                npcValidCount = npcValidCount + 1
                                if npcValidCount > 3 then return false end
                                if objPts then
                                    for _, opt in ipairs(objPts) do
                                        local dx, dy = nx - opt[1], ny - opt[2]
                                        local dSq = dx * dx + dy * dy
                                        if not minDistSq or dSq < minDistSq then minDistSq = dSq end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            -- When both object and NPC have outdoor coordinates, require tight co-location (<= 0.5 map units)
            if totalValidCoords > 0 and npcValidCount > 0 and (not minDistSq or minDistSq > 0.25) then
                return false
            end
            return true
        end

        local ownerMatches, ownerMatchSeen = {}, {}
        if #candidateNPCs > 0 then
            for _, npcID in ipairs(candidateNPCs) do
                local lowerName = GetCachedNPCLower(qdb, npcID)
                if lowerName then
                    local matched = false
                    for _, owner in ipairs(owners) do
                        if NameMatchesOwner(lowerName, owner) then
                            matched = true
                            break
                        end
                    end
                    if matched and IsUniqueBossOwner(npcID) then
                        RecordNPCName(qdb, npcID, ownerMatches, ownerMatchSeen)
                    end
                end
            end
        elseif type(qdb.NPCPointers) == "table" then
            -- Fallback when neither object nor quest has zone data (e.g. un-zoned dungeon bosses)
            local startMs = GetTimeMs()
            local checked = 0
            for npcID in pairs(qdb.NPCPointers) do
                local lowerName = GetCachedNPCLower(qdb, npcID)
                if lowerName then
                    local matched = false
                    for _, owner in ipairs(owners) do
                        if lowerName == owner or NameMatchesOwner(lowerName, owner) then
                            matched = true
                            break
                        end
                    end
                    if matched then
                        local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
                        if rank >= 1 and IsUniqueBossOwner(npcID) then
                            RecordNPCName(qdb, npcID, ownerMatches, ownerMatchSeen)
                        end
                    end
                end
                checked = checked + 1
                if checked % 250 == 0 and (GetTimeMs() - startMs) >= 8 then
                    break
                end
            end
        end

        -- Only accept focused unique boss owners (<= 2 matches); wider matches indicate a mob family/title, not a boss-spawned object.
        if #ownerMatches > 0 and #ownerMatches <= 2 then
            for _, m in ipairs(ownerMatches) do
                AddUnique(found, foundSeen, m)
            end
        end
    end

    objectOwnerCache[cacheKey] = found
    for _, m in ipairs(found) do
        AddUnique(mobs, seen, m)
    end
end

function DB.GetMobsForItemID(itemID, fallbackZoneID, includeSources)
    local qdb = GetQuestieDB()
    if not qdb or not itemID then return {}, false, {}, {} end

    local mobs, seen, visitedItems = {}, {}, {}
    local candidateObjects, seenObjects = {}, {}
    local npcSources = {}
    CollectItemNPCs(qdb, itemID, mobs, seen, visitedItems, 0, candidateObjects, seenObjects, npcSources)

    -- Boss-spawned / mob-guarded object drops (including containers inside objects)
    local ownedObjects = {}
    if #mobs == 0 and #candidateObjects > 0 then
        local itemName = itemNameCache[itemID]
        if itemName == nil then
            itemName = SafeQuery(qdb.QueryItemSingle, itemID, "name")
        end
        for _, objectID in ipairs(candidateObjects) do
            local ownerMobs, ownerSeen = {}, {}
            ResolveObjectOwnerMobs(qdb, objectID, itemName, ownerMobs, ownerSeen, fallbackZoneID)
            if #ownerMobs > 0 then
                ownedObjects[objectID] = true
                for _, m in ipairs(ownerMobs) do
                    AddUnique(mobs, seen, m)
                end
            end
        end
    end

    if #mobs == 0 then
        local journal = _G.ForeverDungeonJournal_NS
        local drop = SafeQuery(journal and journal.BossDropSource, itemID)
        if type(drop) == "table" then AddUnique(mobs, seen, drop.bossName) end
    end

    local nonOwnedObjects = {}
    for _, id in ipairs(candidateObjects) do
        if not ownedObjects[id] then
            nonOwnedObjects[#nonOwnedObjects + 1] = id
        end
    end

    local sources = {}
    if includeSources then
        for _, id in ipairs(candidateObjects) do
            local name = GetEntityName(qdb, objectIndex, id)
            if name then
                AddUnique(mobs, seen, name)
                sources[#sources + 1] = { name = name, objectID = id, isObject = true }
            end
        end
    end

    local isVendorOnly = false
    if #mobs == 0 and (includeSources or #nonOwnedObjects == 0) then
        local vendors = SafeQuery(qdb.QueryItemSingle, itemID, "vendors")
        if type(vendors) == "table" then
            for _, npcID in ipairs(vendors) do
                local name = RecordNPCName(qdb, npcID, mobs, seen)
                if name then npcSources[npcID] = name end
            end
            if #mobs > 0 then
                isVendorOnly = true
            end
        end
    end

    if includeSources then
        local covered = {}
        for id, name in pairs(npcSources) do
            covered[name] = true
            sources[#sources + 1] = { name = name, npcID = id }
        end
        for _, source in ipairs(sources) do covered[source.name] = true end
        for _, name in ipairs(mobs) do
            if not covered[name] then sources[#sources + 1] = { name = name } end
        end
        table.sort(mobs)
        return mobs, isVendorOnly, sources
    end

    table.sort(mobs)
    return mobs, isVendorOnly, npcSources, nonOwnedObjects
end

local function ExtractObjectiveSubject(desc)
    if type(desc) ~= "string" then return nil end
    local clean = desc:gsub("%s*%([Cc]omplete%)%s*$", ""):match("^%s*(.-)%s*$")
    if not clean or clean == "" then return nil end

    -- "0/2 Scarlet Medic slain" or "2/2 Scarlet Knight slain"
    local name = clean:match("^%d+/%d+%s+(.-)%s+[Ss]lain$")
    if name and name ~= "" then return string.lower(name) end

    -- "Scarlet Medic slain: 0/2"
    name = clean:match("^(.-)%s+[Ss]lain:%s*%d+/%d+")
    if name and name ~= "" then return string.lower(name) end

    -- "Skeletal Fragments: 0/15"
    name = clean:match("^(.-):%s*%d+/%d+")
    if name and name ~= "" then return string.lower(name) end

    -- "0/15 Skeletal Fragments"
    name = clean:match("^%d+/%d+%s+(.+)$")
    if name and name ~= "" then return string.lower(name) end

    return string.lower(clean)
end

local function GetActiveObjectivesForQuestID(questID)
    if not questID or questID <= 0 then return nil end
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        if C_QuestLog.IsOnQuest and not C_QuestLog.IsOnQuest(questID) then
            return nil
        end
        local rawObjs = C_QuestLog.GetQuestObjectives(questID)
        if type(rawObjs) == "table" and #rawObjs > 0 then
            local objs = {}
            for _, o in ipairs(rawObjs) do
                objs[#objs + 1] = {
                    desc = o.text,
                    objType = o.type,
                    finished = o.finished and true or false,
                }
            end
            return objs
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local numEntries = GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local _, _, _, isHeader, _, _, _, qID = GetQuestLogTitle(i)
            if not isHeader and qID == questID then
                local objs = {}
                local numObj = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0
                for j = 1, numObj do
                    local desc, objType, finished = GetQuestLogLeaderBoard(j, i)
                    if desc then
                        objs[#objs + 1] = {
                            desc = desc,
                            objType = objType,
                            finished = finished and true or false,
                        }
                    end
                end
                return (#objs > 0) and objs or nil
            end
        end
    end
    return nil
end

local OBJECTIVE_ACTION_VERBS = {
    "slain", "killed", "destroyed", "burned", "collected", "gathered",
    "explored", "activated", "opened", "cleansed", "lit", "extinguished",
    "inspected", "investigated", "discovered", "rescued", "freed",
    "unlocked", "planted", "placed", "examined", "searched", "found",
    "read", "taken", "stolen", "used", "ignited", "sabotaged",
    "disabled", "recovered", "completed", "complete",
}

local function StripTrailingObjectiveVerb(text)
    if type(text) ~= "string" or text == "" then return nil end
    local lower = string.lower(text)
    for _, verb in ipairs(OBJECTIVE_ACTION_VERBS) do
        local suffix = " " .. verb
        if #lower > #suffix and string.sub(lower, -#suffix) == suffix then
            return string.sub(text, 1, #text - #suffix)
        end
    end
    return nil
end

local function BuildCompletionFilter(activeObjs)
    if type(activeObjs) ~= "table" or #activeObjs == 0 then
        return nil
    end
    local finishedSubjects = {}
    local unfinishedSubjects = {}
    local hasFinished = false
    local hasUnfinished = false

    local function recordSubject(set, subj)
        if not subj or subj == "" then return end
        set[subj] = true
        local base = StripTrailingObjectiveVerb(subj)
        if base and base ~= "" then
            set[base] = true
        end
    end

    for idx, o in ipairs(activeObjs) do
        local subj = ExtractObjectiveSubject(o.desc)
        if o.finished then
            hasFinished = true
            recordSubject(finishedSubjects, subj)
        else
            hasUnfinished = true
            recordSubject(unfinishedSubjects, subj)
        end
    end

    if not hasFinished then
        return nil
    end

    local function matchesSet(set, text)
        if type(text) ~= "string" or text == "" then return false end
        local lower = string.lower(text):gsub("%s+[Ss]lain$", ""):match("^%s*(.-)%s*$")
        if not lower or lower == "" then return false end
        local base = StripTrailingObjectiveVerb(lower)
        if set[lower] or (base and set[base]) then return true end
        if set[lower .. "s"] or set[lower .. "es"] then return true end
        if #lower > 3 and string.sub(lower, -1) == "s" and set[string.sub(lower, 1, -2)] then
            return true
        end
        return false
    end

    return {
        allFinished = not hasUnfinished,
        rawObjs = activeObjs,
        IsFinished = function(nameA, nameB)
            if not hasUnfinished then
                return true
            end
            if matchesSet(unfinishedSubjects, nameA) or matchesSet(unfinishedSubjects, nameB) then
                return false
            end
            if matchesSet(finishedSubjects, nameA) or matchesSet(finishedSubjects, nameB) then
                return true
            end
            return false
        end,
    }
end

local function MakeObjectDisplayLabel(objName, itemLabel)
    if type(objName) ~= "string" or objName == "" or type(itemLabel) ~= "string" or itemLabel == "" then
        return nil
    end
    local oLow = string.lower(objName)
    local iLow = string.lower(itemLabel)
    if oLow == iLow or string.find(oLow, iLow, 1, true) or string.find(iLow, oLow, 1, true) then
        return nil
    end
    return objName .. " (" .. itemLabel .. ")"
end

local function FormatQuestSubtitle(sourceKind, mobs, sources, liveObjs)
    local prefix = ""
    if sourceKind == "turnin" then
        prefix = "Ready to turn in: "
    elseif sourceKind == "objects" then
        prefix = "Ground Object: "
    elseif sourceKind == "location" then
        prefix = "Location: "
    elseif sourceKind == "acquire" then
        prefix = "Acquire/Craft • Turn in: "
    elseif sourceKind == "npc" then
        prefix = "Quest NPC: "
    elseif sourceKind == "startItem" then
        prefix = "Quest Item Drop: "
    elseif sourceKind == "vendor" then
        prefix = "Vendor: "
    end

    local labels = {}
    if type(sources) == "table" and #sources > 0 then
        for _, s in ipairs(sources) do
            labels[#labels + 1] = s.displayLabel or s.name
        end
    elseif type(mobs) == "table" then
        labels = mobs
    end

    if #labels == 0 then
        if type(liveObjs) == "table" then
            for _, o in ipairs(liveObjs) do
                if o.desc and o.desc ~= "" and not o.finished then
                    return "Objective: " .. o.desc
                end
            end
        end
        return "No linked targets in Questie DB"
    elseif #labels <= 4 then
        return prefix .. table.concat(labels, ", ")
    else
        return prefix .. labels[1] .. ", " .. labels[2] .. ", " .. labels[3] .. " (+" .. (#labels - 3) .. " more)"
    end
end

local function ExtractMonsterNameFromObjective(desc)
    if type(desc) ~= "string" then return nil end
    local clean = desc:gsub("%s*%([Cc]omplete%)%s*$", ""):match("^%s*(.-)%s*$")
    if not clean or clean == "" then return nil end

    -- Modern format: "0/8 Gorishi Stinger slain" / "killed" / "defeated"
    local name = clean:match("^%d+/%d+%s+(.-)%s+[Ss]lain$")
        or clean:match("^%d+/%d+%s+(.-)%s+[Kk]illed$")
        or clean:match("^%d+/%d+%s+(.-)%s+[Dd]efeated$")
    if name and name ~= "" then return name end

    -- Classic format: "Gorishi Stinger slain: 0/8"
    name = clean:match("^(.-)%s+[Ss]lain:%s*%d+/%d+")
        or clean:match("^(.-)%s+[Kk]illed:%s*%d+/%d+")
        or clean:match("^(.-)%s+[Dd]efeated:%s*%d+/%d+")
    if name and name ~= "" then return name end

    -- "Headmaster's Records: 0/1"
    name = clean:match("^(.-):%s*%d+/%d+")
    if name and name ~= "" then return name end

    -- "0/1 Headmaster's Records"
    name = clean:match("^%d+/%d+%s+(.+)$")
    if name and name ~= "" then return name end

    -- Non-counter action phrasing: "Slay Darkmaster Gandling", "Collect Headmaster's Records"
    name = clean:match("^[Ss]lay%s+(.+)$")
        or clean:match("^[Kk]ill%s+(.+)$")
        or clean:match("^[Dd]efeat%s+(.+)$")
        or clean:match("^[Cc]ollect%s+(.+)$")
        or clean:match("^[Gg]ather%s+(.+)$")
        or clean:match("^[Rr]etrieve%s+(.+)$")
        or clean:match("^[Aa]cquire%s+(.+)$")
    if name and name ~= "" then
        name = name:gsub("[%.!]+$", ""):match("^%s*(.-)%s*$")
        if name and name ~= "" then return name end
    end

    return nil
end

function DB.GetMobsForQuestID(questID, onlyIncomplete, preloadedObjs, isReadyForTurnIn)
    local qdb = GetQuestieDB()
    if not qdb or not questID then return {}, "none", {} end

    local activeObjs = preloadedObjs or GetActiveObjectivesForQuestID(questID)
    local completionFilter = nil
    if onlyIncomplete then
        if isReadyForTurnIn == nil and C_QuestLog and C_QuestLog.ReadyForTurnIn then
            isReadyForTurnIn = (SafeQuery(C_QuestLog.ReadyForTurnIn, questID) == true)
        end
        if isReadyForTurnIn == true then
            completionFilter = {
                allFinished = true,
                rawObjs = activeObjs or {},
                IsFinished = function() return true end,
            }
        else
            completionFilter = BuildCompletionFilter(activeObjs)
        end
    end

    local isAllFinished = (completionFilter and completionFilter.allFinished) == true
    local questZoneID = SafeQuery(qdb.QueryQuestSingle, questID, "zoneOrSort")
    if type(questZoneID) ~= "number" or questZoneID <= 0 then
        questZoneID = nil
    end

    local mobSources, mobByLower = {}, {}
    local objSources, objByLower = {}, {}
    local vendorSources, vendorByLower = {}, {}

    local function addMobSource(name, npcID)
        if type(name) ~= "string" or name == "" then return end
        local lower = string.lower(name)
        local entry = mobByLower[lower]
        if entry then
            if npcID and not entry.npcID then entry.npcID = npcID end
            return
        end
        entry = { name = name, npcID = npcID }
        mobByLower[lower] = entry
        mobSources[#mobSources + 1] = entry
    end

    local function addMobID(npcID)
        local tmp, tmpSeen = {}, {}
        local name = RecordNPCName(qdb, npcID, tmp, tmpSeen)
        if name then addMobSource(name, npcID) end
    end

    local function addVendorSource(name, npcID)
        if type(name) ~= "string" or name == "" then return end
        local lower = string.lower(name)
        local entry = vendorByLower[lower]
        if entry then
            if npcID and not entry.npcID then entry.npcID = npcID end
            return
        end
        entry = { name = name, npcID = npcID }
        vendorByLower[lower] = entry
        vendorSources[#vendorSources + 1] = entry
    end

    local function addObjectID(objID, itemLabel, filterGenericChest, ignoreCompletion)
        if not objID or not qdb.QueryObjectSingle then return end
        local oName, oLower = GetEntityName(qdb, objectIndex, objID)
        if not oName or not oLower then return end
        if filterGenericChest and GENERIC_WORLD_CHEST_NAMES[oLower] then return end
        if not ignoreCompletion and completionFilter and completionFilter.IsFinished(oName, nil) then return end

        local entry = objByLower[oLower]
        if entry then
            if not entry._seenObjID[objID] then
                entry._seenObjID[objID] = true
                entry.objectIDs[#entry.objectIDs + 1] = objID
            end
            if not entry.displayLabel then
                entry.displayLabel = MakeObjectDisplayLabel(oName, itemLabel)
            end
            return
        end
        entry = {
            name = oName,
            objectID = objID,
            objectIDs = { objID },
            isObject = true,
            displayLabel = MakeObjectDisplayLabel(oName, itemLabel),
            _seenObjID = { [objID] = true },
        }
        objByLower[oLower] = entry
        objSources[#objSources + 1] = entry
    end

    local function addObjectWithOwnerCheck(objID, contextText, itemLabel, filterGenericChest)
        if not objID or not qdb.QueryObjectSingle then return end
        local oName, oLower = GetEntityName(qdb, objectIndex, objID)
        if not oName or not oLower then return end
        if filterGenericChest and GENERIC_WORLD_CHEST_NAMES[oLower] then return end
        local ownerMobs, ownerSeen = {}, {}
        ResolveObjectOwnerMobs(qdb, objID, contextText or itemLabel, ownerMobs, ownerSeen, questZoneID)
        if #ownerMobs > 0 then
            for _, m in ipairs(ownerMobs) do
                addMobSource(m, mobIDByName[string.lower(m)])
            end
        else
            addObjectID(objID, itemLabel, filterGenericChest)
        end
    end

    local function collectItemForQuest(itemID, itemLabel)
        local itemMobs, isVendorOnly, itemNpcSources, nonOwnedObjs = DB.GetMobsForItemID(itemID, questZoneID, false)
        local npcIDByLower = {}
        if type(itemNpcSources) == "table" then
            for id, n in pairs(itemNpcSources) do
                local low = string.lower(n)
                local prev = npcIDByLower[low]
                if not prev or id < prev then
                    npcIDByLower[low] = id
                end
            end
        end
        if isVendorOnly then
            for _, m in ipairs(itemMobs) do
                addVendorSource(m, npcIDByLower[string.lower(m)])
            end
        else
            for _, m in ipairs(itemMobs) do
                addMobSource(m, npcIDByLower[string.lower(m)])
            end
        end
        if type(nonOwnedObjs) == "table" then
            for _, oid in ipairs(nonOwnedObjs) do
                addObjectID(oid, itemLabel, true)
            end
        end
    end

    local function finalizeSources(list)
        local names, seenN, clean = {}, {}, {}
        for _, s in ipairs(list) do
            s._seenObjID = nil
            if s.objectIDs and #s.objectIDs == 1 then
                s.objectID = s.objectIDs[1]
                s.objectIDs = nil
            end
            clean[#clean + 1] = s
            AddUnique(names, seenN, s.name)
        end
        return names, clean
    end

    local objectives = SafeQuery(qdb.QueryQuestSingle, questID, "objectives")
    local extraObjectives = SafeQuery(qdb.QueryQuestSingle, questID, "extraObjectives")

    if not isAllFinished then
        if type(objectives) == "table" then
            -- [1] Creature kill objectives: { {npcID, text}, ... }
            if type(objectives[1]) == "table" then
                for _, obj in ipairs(objectives[1]) do
                    if type(obj) == "table" and obj[1] then
                        local npcName = SafeQuery(qdb.QueryNPCSingle, obj[1], "name")
                        if not (completionFilter and completionFilter.IsFinished(npcName, obj[2])) then
                            addMobID(obj[1])
                        end
                    end
                end
            end

            -- [2] Direct object objectives: { {objectID, text}, ... }
            if type(objectives[2]) == "table" then
                for _, obj in ipairs(objectives[2]) do
                    if type(obj) == "table" and obj[1] then
                        local objName = qdb.QueryObjectSingle and (GetEntityName(qdb, objectIndex, obj[1]) or nil)
                        if not (completionFilter and completionFilter.IsFinished(objName, obj[2])) then
                            addObjectWithOwnerCheck(obj[1], obj[2], nil, false)
                        end
                    end
                end
            end

            -- [3] Item drop objectives: { {itemID, text}, ... }
            if type(objectives[3]) == "table" then
                for _, obj in ipairs(objectives[3]) do
                    if type(obj) == "table" and obj[1] then
                        local itemName = itemNameCache[obj[1]]
                        if itemName == nil then
                            itemName = SafeQuery(qdb.QueryItemSingle, obj[1], "name")
                        end
                        if not (completionFilter and completionFilter.IsFinished(itemName, obj[2])) then
                            collectItemForQuest(obj[1], itemName)
                        end
                    end
                end
            end

            -- [5] Kill credit objectives: { { {npcID1, npcID2, ...}, rootID, text }, ... }
            if type(objectives[5]) == "table" then
                for _, obj in ipairs(objectives[5]) do
                    if type(obj) == "table" then
                        local rootName = type(obj[2]) == "number" and SafeQuery(qdb.QueryNPCSingle, obj[2], "name") or nil
                        if not (completionFilter and completionFilter.IsFinished(obj[3], rootName)) then
                            local addedAny = false
                            if type(obj[1]) == "table" then
                                for _, npcID in ipairs(obj[1]) do
                                    local npcName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                                    if not (completionFilter and completionFilter.IsFinished(npcName, nil)) then
                                        addMobID(npcID)
                                        addedAny = true
                                    end
                                end
                            end
                            if not addedAny and type(obj[2]) == "number" then
                                addMobID(obj[2])
                            end
                        end
                    end
                end
            end

            -- [6] Spell objectives: { {spellID, text, itemSourceID}, ... }
            if type(objectives[6]) == "table" then
                for _, obj in ipairs(objectives[6]) do
                    if type(obj) == "table" and obj[3] and obj[3] > 0 then
                        local itemName = SafeQuery(qdb.QueryItemSingle, obj[3], "name")
                        if not (completionFilter and completionFilter.IsFinished(obj[2], itemName)) then
                            collectItemForQuest(obj[3], itemName)
                        end
                    end
                end
            end
        end

        local sourceItems = SafeQuery(qdb.QueryQuestSingle, questID, "requiredSourceItems")
        if type(sourceItems) == "table" then
            for _, itemID in ipairs(sourceItems) do
                local itemName = SafeQuery(qdb.QueryItemSingle, itemID, "name")
                if not (completionFilter and completionFilter.IsFinished(itemName, nil)) then
                    collectItemForQuest(itemID, itemName)
                end
            end
        end

        if type(extraObjectives) == "table" then
            for _, extraObj in ipairs(extraObjectives) do
                if type(extraObj) == "table" and type(extraObj[5]) == "table" then
                    local skipExtra = false
                    if completionFilter then
                        local realIdx = extraObj[4]
                        if type(realIdx) == "number" and completionFilter.rawObjs[realIdx] and completionFilter.rawObjs[realIdx].finished then
                            skipExtra = true
                        elseif completionFilter.IsFinished(extraObj[3], nil) then
                            skipExtra = true
                        end
                    end
                    if not skipExtra then
                        for _, ref in ipairs(extraObj[5]) do
                            if type(ref) == "table" then
                                if ref[1] == "monster" and ref[2] then
                                    local npcName = SafeQuery(qdb.QueryNPCSingle, ref[2], "name")
                                    if not (completionFilter and completionFilter.IsFinished(npcName, nil)) then
                                        addMobID(ref[2])
                                    end
                                elseif ref[1] == "item" and ref[2] then
                                    local itemName = SafeQuery(qdb.QueryItemSingle, ref[2], "name")
                                    if not (completionFilter and completionFilter.IsFinished(itemName, nil)) then
                                        collectItemForQuest(ref[2], itemName)
                                    end
                                elseif ref[1] == "object" and ref[2] then
                                    local objName = qdb.QueryObjectSingle and (GetEntityName(qdb, objectIndex, ref[2]) or nil)
                                    if not (completionFilter and completionFilter.IsFinished(objName, extraObj[3])) then
                                        addObjectWithOwnerCheck(ref[2], extraObj[3], nil, false)
                                    end
                                elseif ref[1] == "killcredit" then
                                    if type(ref[2]) == "table" then
                                        for _, npcID in ipairs(ref[2]) do
                                            local npcName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                                            if not (completionFilter and completionFilter.IsFinished(npcName, nil)) then
                                                addMobID(npcID)
                                            end
                                        end
                                    elseif type(ref[2]) == "number" then
                                        addMobID(ref[2])
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Return combat targets, ground objects, or both (mixed)
        if #mobSources > 0 or #objSources > 0 then
            table.sort(mobSources, function(a, b) return a.name < b.name end)
            table.sort(objSources, function(a, b) return a.name < b.name end)
            if #mobSources > 0 and #objSources > 0 then
                local combined = {}
                for _, s in ipairs(mobSources) do combined[#combined + 1] = s end
                for _, s in ipairs(objSources) do combined[#combined + 1] = s end
                local names, clean = finalizeSources(combined)
                return names, "mixed", clean
            elseif #mobSources > 0 then
                local names, clean = finalizeSources(mobSources)
                return names, "mobs", clean
            else
                local names, clean = finalizeSources(objSources)
                return names, "objects", clean
            end
        end

        -- Vendor-only quest items (e.g. Frost Oil, Rhapsody Malt, Alterac Swiss)
        if #vendorSources > 0 then
            table.sort(vendorSources, function(a, b) return a.name < b.name end)
            local names, clean = finalizeSources(vendorSources)
            return names, "vendor", clean
        end

        -- Direct quest location coordinates: extraObjectives spawnList & triggerEnd (explore/escort/cleanse/fishing)
        local spotSources, spotSeen = {}, {}
        local spotIdx = 0
        local questName = questNameCache[questID]
        if questName == nil then
            questName = SafeQuery(qdb.QueryQuestSingle, questID, "name") or ("Quest #" .. tostring(questID))
        end

        local function tryRegisterSpot(labelText, spawnList)
            if type(spawnList) ~= "table" or next(spawnList) == nil then return end
            local label = (type(labelText) == "string" and labelText ~= "") and labelText or questName
            if type(label) ~= "string" or label == "" then return end
            local lower = string.lower(label)
            if spotSeen[lower] then return end
            spotIdx = spotIdx + 1
            local sKey = "spot:" .. tostring(questID) .. ":" .. tostring(spotIdx)
            local sd = RegisterQuestSpot(label, sKey, questID, spawnList)
            if sd then
                spotSeen[lower] = true
                spotSources[#spotSources + 1] = {
                    name = label,
                    isSpot = true,
                    spotKey = sKey,
                    questID = questID,
                }
            end
        end

        if type(extraObjectives) == "table" then
            for _, extraObj in ipairs(extraObjectives) do
                if type(extraObj) == "table" and type(extraObj[1]) == "table" and next(extraObj[1]) ~= nil then
                    local skipExtra = false
                    if completionFilter then
                        local realIdx = extraObj[4]
                        if type(realIdx) == "number" and completionFilter.rawObjs[realIdx] and completionFilter.rawObjs[realIdx].finished then
                            skipExtra = true
                        elseif completionFilter.IsFinished(extraObj[3], nil) then
                            skipExtra = true
                        end
                    end
                    if not skipExtra then
                        tryRegisterSpot(extraObj[3], extraObj[1])
                    end
                end
            end
        end

        local triggerEnd = SafeQuery(qdb.QueryQuestSingle, questID, "triggerEnd")
        if type(triggerEnd) == "table" and type(triggerEnd[2]) == "table" and next(triggerEnd[2]) ~= nil then
            if not (completionFilter and completionFilter.IsFinished(triggerEnd[1], nil)) then
                tryRegisterSpot(triggerEnd[1], triggerEnd[2])
            end
        end

        if #spotSources > 0 then
            local names, clean = finalizeSources(spotSources)
            return names, "location", clean
        end

        -- Live Quest Log objective fallback for new/custom WoW: Forever quests not yet in QuestieDB
        -- (e.g. "In Demand - Plague Records" -> "0/1 Headmaster's Records" -> Item 272023 -> Darkmaster Gandling)
        -- or quests in QuestieDB missing item/object objective links.
        if type(activeObjs) == "table" and #activeObjs > 0 then
            for _, lObj in ipairs(activeObjs) do
                if lObj and lObj.desc and (not onlyIncomplete or not lObj.finished) then
                    local subj = ExtractMonsterNameFromObjective(lObj.desc)
                    if subj and subj ~= "" then
                        if lObj.objType == "monster" then
                            addMobSource(subj, DB.GetMobNPCID(subj))
                        elseif lObj.objType == "object" then
                            local oName = StripTrailingObjectiveVerb(subj) or subj
                            local oLower = string.lower(oName)
                            local oIDs = objectIndex.idsByName[oLower]
                            if type(oIDs) == "table" and #oIDs > 0 then
                                for _, oid in ipairs(oIDs) do
                                    addObjectWithOwnerCheck(oid, lObj.desc, nil, false)
                                end
                            else
                                local oid = DB.GetObjectIDByName(oName)
                                if oid then
                                    addObjectWithOwnerCheck(oid, lObj.desc, nil, false)
                                else
                                    local entry = objByLower[oLower]
                                    if not entry then
                                        entry = { name = oName, isObject = true }
                                        objByLower[oLower] = entry
                                        objSources[#objSources + 1] = entry
                                    end
                                end
                            end
                        elseif lObj.objType == "item" or not lObj.objType then
                            local matchedItemIDs = FindItemIDsByName(qdb, subj)
                            local beforeMobs, beforeObjs, beforeVendors = #mobSources, #objSources, #vendorSources
                            if type(matchedItemIDs) == "table" then
                                for _, iid in ipairs(matchedItemIDs) do
                                    collectItemForQuest(iid, subj)
                                end
                            end
                            -- If no item drops resolved, check if the objective name directly matches a known world object or NPC
                            if #mobSources == beforeMobs and #objSources == beforeObjs and #vendorSources == beforeVendors then
                                local sLower = string.lower(subj)
                                local directOIDs = objectIndex.idsByName[sLower]
                                if type(directOIDs) == "table" and #directOIDs > 0 then
                                    for _, oid in ipairs(directOIDs) do
                                        addObjectWithOwnerCheck(oid, lObj.desc, subj, false)
                                    end
                                elseif npcIndex.idsByName[sLower] and #npcIndex.idsByName[sLower] > 0 then
                                    addMobID(npcIndex.idsByName[sLower][1])
                                end
                            end
                        end
                    end
                end
            end

            if #mobSources > 0 or #objSources > 0 then
                table.sort(mobSources, function(a, b) return a.name < b.name end)
                table.sort(objSources, function(a, b) return a.name < b.name end)
                if #mobSources > 0 and #objSources > 0 then
                    local combined = {}
                    for _, s in ipairs(mobSources) do combined[#combined + 1] = s end
                    for _, s in ipairs(objSources) do combined[#combined + 1] = s end
                    local names, clean = finalizeSources(combined)
                    return names, "mixed", clean
                elseif #mobSources > 0 then
                    local names, clean = finalizeSources(mobSources)
                    return names, "mobs", clean
                else
                    local names, clean = finalizeSources(objSources)
                    return names, "objects", clean
                end
            end
            if #vendorSources > 0 then
                table.sort(vendorSources, function(a, b) return a.name < b.name end)
                local names, clean = finalizeSources(vendorSources)
                return names, "vendor", clean
            end
        end

        -- Last-resort combat/object fallback: scan objectivesText for exact/plural names of hostile NPCs in the quest's zone,
        -- dungeon/raid bosses (works for negative zoneOrSort class quests & cross-zone dungeon quests), or known world objects,
        -- excluding quest-givers & turn-in NPCs so gathering/delivery quests are never hijacked.
        local objTexts = SafeQuery(qdb.QueryQuestSingle, questID, "objectivesText")
        if type(objTexts) == "table" and #objTexts > 0 then
            local excludedNPCs, excludedLower = {}, {}
            local sbCheck = SafeQuery(qdb.QueryQuestSingle, questID, "startedBy")
            local fbCheck = SafeQuery(qdb.QueryQuestSingle, questID, "finishedBy")
            if type(sbCheck) == "table" and type(sbCheck[1]) == "table" then
                for _, id in ipairs(sbCheck[1]) do
                    excludedNPCs[id] = true
                    local ln = GetCachedNPCLower(qdb, id)
                    if ln then excludedLower[ln] = true end
                end
            end
            if type(fbCheck) == "table" and type(fbCheck[1]) == "table" then
                for _, id in ipairs(fbCheck[1]) do
                    excludedNPCs[id] = true
                    local ln = GetCachedNPCLower(qdb, id)
                    if ln then excludedLower[ln] = true end
                end
            end
            local combined = string.lower(table.concat(objTexts, " "))

            if questZoneID then
                local zIndex = EnsureZoneNPCsIndex(qdb)
                local zoneNPCs = zIndex[questZoneID]
                if zoneNPCs then
                    for _, npcID in ipairs(zoneNPCs) do
                        if not excludedNPCs[npcID] then
                            local lowerName = GetCachedNPCLower(qdb, npcID)
                            if lowerName and #lowerName >= 5 and IsWordMatchInText(combined, lowerName, true) then
                                local friendly = SafeQuery(qdb.QueryNPCSingle, npcID, "friendlyToFaction")
                                if (not friendly or friendly == "") and not (completionFilter and completionFilter.IsFinished(lowerName, nil)) then
                                    addMobID(npcID)
                                end
                            end
                        end
                    end
                end
            end

            -- Cross-zone & class-quest boss match (e.g. Tendris Warpwood, Death Knight Darkreaver, Darkmaster Gandling)
            if #mobSources == 0 and NS.Dungeons and NS.Dungeons.FindBossesInText then
                local bossMatches = NS.Dungeons.FindBossesInText(combined)
                for _, b in ipairs(bossMatches) do
                    if b.name and not excludedLower[b.lower] and not (b.npcID and excludedNPCs[b.npcID])
                        and not (completionFilter and completionFilter.IsFinished(b.name, nil)) then
                        if b.npcID then
                            addMobID(b.npcID)
                        else
                            addMobSource(b.name, DB.GetMobNPCID(b.name))
                        end
                    end
                end
            end

            -- Known world-object mentions in objectivesText (e.g. "Peasant Woodpiles", "Gordok Tribute Chest")
            if #mobSources == 0 and #objSources == 0 and next(objectIndex.idsByName) ~= nil then
                for oLower, oIDs in pairs(objectIndex.idsByName) do
                    if #oLower >= 8 and not GENERIC_WORLD_CHEST_NAMES[oLower]
                        and string.find(oLower, " ", 1, true)
                        and IsWordMatchInText(combined, oLower, true)
                        and not (completionFilter and completionFilter.IsFinished(oLower, nil)) then
                        for _, oid in ipairs(oIDs) do
                            addObjectID(oid, nil, true)
                        end
                    end
                end
            end
        end

        if #mobSources > 0 or #objSources > 0 then
            table.sort(mobSources, function(a, b) return a.name < b.name end)
            table.sort(objSources, function(a, b) return a.name < b.name end)
            if #mobSources > 0 and #objSources > 0 then
                local combined = {}
                for _, s in ipairs(mobSources) do combined[#combined + 1] = s end
                for _, s in ipairs(objSources) do combined[#combined + 1] = s end
                local names, clean = finalizeSources(combined)
                return names, "mixed", clean
            elseif #mobSources > 0 then
                local names, clean = finalizeSources(mobSources)
                return names, "mobs", clean
            else
                local names, clean = finalizeSources(objSources)
                return names, "objects", clean
            end
        end
    end

    -- Fallback for completed quests (turn-in NPC/object), DB quest-start items, or pure non-combat/crafting quests:
    local startedBy = SafeQuery(qdb.QueryQuestSingle, questID, "startedBy")
    if not isAllFinished and not onlyIncomplete then
        -- 1) Mobs & ground objects dropping quest-starting items (startedBy[3]) — only in Quest DB browsing
        if type(startedBy) == "table" and type(startedBy[3]) == "table" then
            for _, itemID in ipairs(startedBy[3]) do
                local itemName = SafeQuery(qdb.QueryItemSingle, itemID, "name")
                collectItemForQuest(itemID, itemName)
            end
        end
        if #mobSources > 0 or #objSources > 0 then
            table.sort(mobSources, function(a, b) return a.name < b.name end)
            table.sort(objSources, function(a, b) return a.name < b.name end)
            local combined = {}
            for _, s in ipairs(mobSources) do combined[#combined + 1] = s end
            for _, s in ipairs(objSources) do combined[#combined + 1] = s end
            local names, clean = finalizeSources(combined)
            return names, "startItem", clean
        end
    end

    local hasUnresolvedObj = (not isAllFinished) and type(objectives) == "table"
        and ((type(objectives[1]) == "table" and #objectives[1] > 0)
            or (type(objectives[2]) == "table" and #objectives[2] > 0)
            or (type(objectives[3]) == "table" and #objectives[3] > 0)
            or (type(objectives[5]) == "table" and #objectives[5] > 0)
            or (type(objectives[6]) == "table" and #objectives[6] > 0))

    -- 2) Turn-in NPCs (finishedBy[1]) and Turn-in Objects (finishedBy[2])
    local finishedBy = SafeQuery(qdb.QueryQuestSingle, questID, "finishedBy")
    if type(finishedBy) == "table" then
        if type(finishedBy[1]) == "table" then
            for _, npcID in ipairs(finishedBy[1]) do
                addMobID(npcID)
            end
        end
        if type(finishedBy[2]) == "table" then
            for _, objID in ipairs(finishedBy[2]) do
                addObjectID(objID, nil, false, true)
            end
        end
    end
    if #mobSources > 0 or #objSources > 0 then
        table.sort(mobSources, function(a, b) return a.name < b.name end)
        table.sort(objSources, function(a, b) return a.name < b.name end)
        local combined = {}
        for _, s in ipairs(mobSources) do combined[#combined + 1] = s end
        for _, s in ipairs(objSources) do combined[#combined + 1] = s end
        local names, clean = finalizeSources(combined)
        local kind = isAllFinished and "turnin" or (hasUnresolvedObj and "acquire" or "npc")
        return names, kind, clean
    end

    -- 3) Quest-giver NPCs (startedBy[1]) and Quest-giver Objects (startedBy[2])
    if not isAllFinished and type(startedBy) == "table" then
        if type(startedBy[1]) == "table" then
            for _, npcID in ipairs(startedBy[1]) do
                addMobID(npcID)
            end
        end
        if type(startedBy[2]) == "table" then
            for _, objID in ipairs(startedBy[2]) do
                addObjectID(objID, nil, false, true)
            end
        end
        if #mobSources > 0 or #objSources > 0 then
            table.sort(mobSources, function(a, b) return a.name < b.name end)
            table.sort(objSources, function(a, b) return a.name < b.name end)
            local combined = {}
            for _, s in ipairs(mobSources) do combined[#combined + 1] = s end
            for _, s in ipairs(objSources) do combined[#combined + 1] = s end
            local names, clean = finalizeSources(combined)
            return names, hasUnresolvedObj and "acquire" or "npc", clean
        end
    end

    return {}, "none", {}
end

-- Reads active quests using modern C_QuestLog (WoW: Forever 1.60.x) with Classic fallback
local function IterateQuestLog()
    local quests = {}
    local area

    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local numEntries = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local info = C_QuestLog.GetInfo(i)
            if info and info.isHeader then
                area = info.title
            elseif info and info.title then
                local objs = {}
                if info.questID and C_QuestLog.GetQuestObjectives then
                    local rawObjs = C_QuestLog.GetQuestObjectives(info.questID)
                    if type(rawObjs) == "table" then
                        for _, o in ipairs(rawObjs) do
                            objs[#objs + 1] = {
                                desc = o.text,
                                objType = o.type,
                                finished = o.finished,
                            }
                        end
                    end
                end
                quests[#quests + 1] = {
                    title = info.title,
                    level = info.level or 0,
                    questID = info.questID,
                    area = area,
                    complete = (info.questID and SafeQuery(C_QuestLog.ReadyForTurnIn, info.questID)) == true,
                    objectives = objs,
                }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local numEntries = GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local title, level, _, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
            if isHeader then
                area = title
            elseif title then
                local objs = {}
                local numObj = GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0
                for j = 1, numObj do
                    local desc, objType, finished = GetQuestLogLeaderBoard(j, i)
                    if desc then
                        objs[#objs + 1] = {
                            desc = desc,
                            objType = objType,
                            finished = finished,
                        }
                    end
                end
                quests[#quests + 1] = {
                    title = title,
                    level = level or 0,
                    questID = questID,
                    area = area,
                    complete = isComplete == 1 or isComplete == true,
                    objectives = objs,
                }
            end
        end
    end

    return quests
end

function DB.GetActiveQuests(filterLower)
    local results = {}
    local quests = IterateQuestLog()
    local qdb = GetQuestieDB()

    for _, q in ipairs(quests) do
        local area = q.area or GetQuestAreaName(qdb, q.questID)
        local matchesFilter = (not filterLower or filterLower == "")
            or string.find(string.lower(q.title), filterLower, 1, true)
            or string.find(string.lower(area), filterLower, 1, true)

        local mobs, seen = {}, {}
        local sources, seenSourceKey = {}, {}
        local sourceKind = "none"

        if q.questID and q.questID > 0 and qdb then
            local qMobs, qKind, qSources = DB.GetMobsForQuestID(q.questID, true, q.objectives, q.complete)
            sourceKind = qKind or "none"
            if type(qSources) == "table" and #qSources > 0 then
                for _, src in ipairs(qSources) do
                    local sk = (src.isSpot and "s:" or (src.isObject and "o:" or "m:")) .. string.lower(src.name)
                    if not seenSourceKey[sk] then
                        seenSourceKey[sk] = true
                        sources[#sources + 1] = src
                    end
                    AddUnique(mobs, seen, src.name)
                end
            else
                for _, m in ipairs(qMobs) do
                    AddUnique(mobs, seen, m)
                end
            end
        end

        for _, obj in ipairs(q.objectives) do
            if obj.desc then
                if not matchesFilter and filterLower and string.find(string.lower(obj.desc), filterLower, 1, true) then
                    matchesFilter = true
                end
                if obj.objType == "monster" and not obj.finished then
                    local mName = ExtractMonsterNameFromObjective(obj.desc)
                    if mName then
                        local sk = "m:" .. string.lower(mName)
                        if not seen[mName] and not seenSourceKey[sk] then
                            AddUnique(mobs, seen, mName)
                            seenSourceKey[sk] = true
                            sources[#sources + 1] = { name = mName, npcID = DB.GetMobNPCID(mName) }
                            sourceKind = (sourceKind == "objects" or sourceKind == "mixed") and "mixed" or "mobs"
                        end
                    end
                end
            end
        end

        -- Fallback for brand-new custom quests with object objectives not yet in QuestieDB
        if #mobs == 0 and not q.complete then
            for _, obj in ipairs(q.objectives) do
                if obj.desc and obj.objType == "object" and not obj.finished then
                    local rawName = ExtractMonsterNameFromObjective(obj.desc)
                    if rawName and rawName ~= "" then
                        local oName = StripTrailingObjectiveVerb(rawName) or rawName
                        if oName ~= "" and not seen[oName] then
                            AddUnique(mobs, seen, oName)
                            sources[#sources + 1] = { name = oName, isObject = true }
                            sourceKind = "objects"
                        end
                    end
                end
            end
        end

        if not matchesFilter and filterLower and filterLower ~= "" then
            for _, m in ipairs(mobs) do
                if string.find(string.lower(m), filterLower, 1, true) then
                    matchesFilter = true
                    break
                end
            end
            if not matchesFilter then
                for _, s in ipairs(sources) do
                    if s.displayLabel and string.find(string.lower(s.displayLabel), filterLower, 1, true) then
                        matchesFilter = true
                        break
                    end
                end
            end
        end

        if matchesFilter then
            local subtitle = FormatQuestSubtitle(sourceKind, mobs, sources, q.objectives)
            results[#results + 1] = {
                kind = "ACTIVE",
                tag = "Quest Log",
                title = string.format("[%d] %s", q.level or 0, q.title),
                questTitle = q.title,
                subtitle = subtitle,
                mobs = mobs,
                sources = (#sources > 0) and sources or nil,
                sourceKind = sourceKind,
                questID = q.questID,
                area = area,
                icon = ICON_QUEST_ACTIVE,
            }
        end
    end

    return results
end

-- Fast cached lookup: active quests & live objective progress (yours + teammates via QuestieComms & MobSniper sync)
local questTargetsMetaCache = {} -- [questID] = { allTargets = { [lower]=true }, targetItems = { [lower]={ [itemLower]=true } }, targetCredits = { [lower]={ [txtLower]=true } } }
local activeQuestLogCache = nil
local activeQuestLogTime = 0
local teammateQuestProgress = {} -- [shortName] = { [questID] = { [objIdx] = { fulfilled = n, required = n } } }

local cachedQuestieComms = nil
local cachedQuestiePlayer = nil

local function GetQuestieComms()
    if cachedQuestieComms then return cachedQuestieComms end
    if QuestieLoader and QuestieLoader.ImportModule then
        local ok, mod = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestieComms")
        if ok and type(mod) == "table" then
            cachedQuestieComms = mod
            return mod
        end
    end
    return nil
end

local function GetQuestiePlayer()
    if cachedQuestiePlayer then return cachedQuestiePlayer end
    if QuestieLoader and QuestieLoader.ImportModule then
        local ok, mod = pcall(QuestieLoader.ImportModule, QuestieLoader, "QuestiePlayer")
        if ok and type(mod) == "table" then
            cachedQuestiePlayer = mod
            return mod
        end
    end
    return nil
end

function DB.InvalidateActiveQuestCache()
    activeQuestLogCache = nil
    activeQuestLogTime = 0
end

function DB.InvalidateQuestTargetsMetaCache()
    wipe(questTargetsMetaCache)
end

function DB.RecordTeammateQuestProgress(playerName, questID, objMap)
    if type(playerName) ~= "string" or playerName == "" then return end
    questID = tonumber(questID)
    if not questID or questID <= 0 or type(objMap) ~= "table" then return end
    local short = playerName:match("^([^%-]+)") or playerName
    teammateQuestProgress[short] = teammateQuestProgress[short] or {}
    teammateQuestProgress[short][questID] = objMap
end

function DB.ClearTeammateQuestProgress()
    wipe(teammateQuestProgress)
end

function DB.GetLocalQuestProgressForSync()
    local quests = IterateQuestLog()
    local out = {}
    for _, q in ipairs(quests) do
        if q.questID and q.questID > 0 and q.objectives and #q.objectives > 0 then
            local parts = {}
            for idx, obj in ipairs(q.objectives) do
                if obj.desc then
                    local f, r = obj.desc:match("(%d+)%s*/%s*(%d+)")
                    if f and r then
                        parts[#parts + 1] = string.format("%d:%d/%d", idx, tonumber(f) or 0, tonumber(r) or 1)
                    elseif obj.finished then
                        parts[#parts + 1] = string.format("%d:1/1", idx)
                    else
                        parts[#parts + 1] = string.format("%d:0/1", idx)
                    end
                end
            end
            if #parts > 0 then
                out[#out + 1] = { questID = q.questID, packed = table.concat(parts, ";") }
            end
        end
    end
    return out
end

local function GetClassColorHex(classToken)
    if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        return string.format("|cff%02x%02x%02x", math.floor((c.r or 1) * 255 + 0.5), math.floor((c.g or 1) * 255 + 0.5), math.floor((c.b or 1) * 255 + 0.5))
    end
    return nil
end

local function GetCurrentGroupMembers()
    local members = {} -- [name] = colorHex (stores both first name and Forever full name)
    if not (IsInGroup and IsInGroup()) then return members end

    local myName = UnitName and UnitName("player")
    if issecretvalue and issecretvalue(myName) then myName = nil end
    if type(myName) == "string" then
        myName = myName:match("^([^%-]+)") or myName
    else
        myName = nil
    end
    local myFullName = NS.GetBestUnitName and NS.GetBestUnitName("player") or nil

    local function addUnit(u)
        if not UnitExists then return end
        local okE, exists = pcall(UnitExists, u)
        if not okE or (issecretvalue and issecretvalue(exists)) or not exists then return end
        local okN, n = pcall(UnitName, u)
        if not okN or (issecretvalue and issecretvalue(n)) or type(n) ~= "string" or n == "" then return end
        local short = n:match("^([^%-]+)") or n
        local full = NS.GetBestUnitName and NS.GetBestUnitName(u) or nil
        if (myFullName and full and full == myFullName) or (myName and short == myName and (not full or full == myFullName)) then
            return
        end
        local color = "|cffaaccee"
        if UnitClass then
            local okC, _, token = pcall(UnitClass, u)
            if okC and token and not (issecretvalue and issecretvalue(token)) then
                color = GetClassColorHex(token) or color
            end
        end
        members[short] = color
        if full and full ~= "" and full ~= short then
            members[full] = color
        end
    end

    if IsInRaid and IsInRaid() then
        for i = 1, 40 do addUnit("raid" .. i) end
    else
        for i = 1, 4 do addUnit("party" .. i) end
    end
    return members
end

local function ResolveTeammateColor(shortName, groupMembers)
    if groupMembers and groupMembers[shortName] then
        return groupMembers[shortName]
    end
    local qp = GetQuestiePlayer()
    if qp and qp.GetPartyMemberByName then
        local ok, info = pcall(qp.GetPartyMemberByName, qp, shortName)
        if ok and info and info.colorHex then
            return "|c" .. info.colorHex
        end
    end
    local qc = GetQuestieComms()
    if qc and type(qc.remotePlayerClasses) == "table" and qc.remotePlayerClasses[shortName] then
        return GetClassColorHex(qc.remotePlayerClasses[shortName]) or "|cffaaccee"
    end
    return "|cffaaccee"
end

local function FormatRemoteObjectiveText(templateText, fulfilled, required, fallbackLabel)
    local hasNums = (type(fulfilled) == "number" and type(required) == "number" and required > 0)
    if type(templateText) == "string" and templateText ~= "" then
        if hasNums and templateText:find("%d+%s*/%s*%d+") then
            return (templateText:gsub("(%d+)%s*/%s*(%d+)", tostring(fulfilled) .. "/" .. tostring(required), 1))
        elseif hasNums then
            return string.format("%d/%d %s", fulfilled, required, templateText)
        end
        return templateText
    end
    if hasNums then
        if type(fallbackLabel) == "string" and fallbackLabel ~= "" then
            return string.format("%d/%d %s", fulfilled, required, fallbackLabel)
        end
        return string.format("%d/%d", fulfilled, required)
    end
    return fallbackLabel or ""
end

local function GetQuestTargetsMeta(questID)
    if not questID or questID <= 0 or not DB.HasQuestie() then return nil end
    local cached = questTargetsMetaCache[questID]
    if cached then return cached end

    local qdb = GetQuestieDB()
    if not qdb then return nil end

    local meta = {
        allTargets = {},
        targetItems = {},
        targetCredits = {},
    }

    local function linkTargetItem(tName, itemName)
        if type(tName) ~= "string" or tName == "" then return end
        local tl = string.lower(tName)
        meta.allTargets[tl] = true
        if type(itemName) == "string" and itemName ~= "" then
            local il = string.lower(itemName)
            meta.targetItems[tl] = meta.targetItems[tl] or {}
            meta.targetItems[tl][il] = true
        end
    end

    local function linkTargetCredit(tName, creditText)
        if type(tName) ~= "string" or tName == "" then return end
        local tl = string.lower(tName)
        meta.allTargets[tl] = true
        if type(creditText) == "string" and creditText ~= "" then
            local cl = string.lower(creditText)
            meta.targetCredits[tl] = meta.targetCredits[tl] or {}
            meta.targetCredits[tl][cl] = true
        end
    end

    -- Collect all resolved mobs/objects from full QuestieDB quest resolver (including object-drop bosses)
    local allMobs = DB.GetMobsForQuestID(questID, false)
    for _, m in ipairs(allMobs) do
        if type(m) == "string" and m ~= "" then
            meta.allTargets[string.lower(m)] = true
        end
    end

    local questZoneID = SafeQuery(qdb.QueryQuestSingle, questID, "zoneOrSort")
    if type(questZoneID) ~= "number" or questZoneID <= 0 then questZoneID = nil end
    local objectives = SafeQuery(qdb.QueryQuestSingle, questID, "objectives")
    if type(objectives) == "table" then
        -- [2] Object objectives
        if type(objectives[2]) == "table" and qdb.QueryObjectSingle then
            for _, obj in ipairs(objectives[2]) do
                if type(obj) == "table" and obj[1] then
                    local oName = GetEntityName(qdb, objectIndex, obj[1])
                    if type(oName) == "string" and oName ~= "" then
                        meta.allTargets[string.lower(oName)] = true
                    end
                end
            end
        end
        -- [3] Item drop objectives -> map each dropping mob/object to the specific item name
        if type(objectives[3]) == "table" then
            for _, obj in ipairs(objectives[3]) do
                if type(obj) == "table" and obj[1] then
                    local itemID = obj[1]
                    local itemName = itemNameCache[itemID]
                    if itemName == nil then
                        itemName = SafeQuery(qdb.QueryItemSingle, itemID, "name")
                    end
                    local itemMobs = DB.GetMobsForItemID(itemID, questZoneID)
                    for _, m in ipairs(itemMobs) do
                        linkTargetItem(m, itemName)
                    end
                    local objDrops = SafeQuery(qdb.QueryItemSingle, itemID, "objectDrops")
                    if type(objDrops) == "table" and qdb.QueryObjectSingle then
                        for _, oid in ipairs(objDrops) do
                            local oName = GetEntityName(qdb, objectIndex, oid)
                            if type(oName) == "string" and oName ~= "" then
                                linkTargetItem(oName, itemName)
                            end
                        end
                    end
                end
            end
        end
        -- [5] Kill credit objectives -> map each credit NPC to the objective text / root name
        if type(objectives[5]) == "table" then
            for _, obj in ipairs(objectives[5]) do
                if type(obj) == "table" then
                    local rootName = type(obj[2]) == "number" and SafeQuery(qdb.QueryNPCSingle, obj[2], "name") or nil
                    if type(obj[1]) == "table" then
                        for _, npcID in ipairs(obj[1]) do
                            local nName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                            if type(nName) == "string" and nName ~= "" then
                                linkTargetCredit(nName, obj[3] or rootName)
                                if rootName then linkTargetCredit(nName, rootName) end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Also include extraObjectives objects and finishedBy turn-in NPCs/objects so tooltips show active quests for them
    local extraObjs = SafeQuery(qdb.QueryQuestSingle, questID, "extraObjectives")
    if type(extraObjs) == "table" and qdb.QueryObjectSingle then
        for _, eo in ipairs(extraObjs) do
            if type(eo) == "table" and type(eo[5]) == "table" then
                for _, ref in ipairs(eo[5]) do
                    if type(ref) == "table" and ref[1] == "object" and ref[2] then
                        local oName = GetEntityName(qdb, objectIndex, ref[2])
                        if type(oName) == "string" and oName ~= "" then
                            meta.allTargets[string.lower(oName)] = true
                        end
                    end
                end
            end
        end
    end
    local finishedBy = SafeQuery(qdb.QueryQuestSingle, questID, "finishedBy")
    if type(finishedBy) == "table" then
        if type(finishedBy[1]) == "table" then
            for _, npcID in ipairs(finishedBy[1]) do
                local nName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                if type(nName) == "string" and nName ~= "" then
                    meta.allTargets[string.lower(nName)] = true
                end
            end
        end
        if type(finishedBy[2]) == "table" and qdb.QueryObjectSingle then
            for _, oid in ipairs(finishedBy[2]) do
                local oName = GetEntityName(qdb, objectIndex, oid)
                if type(oName) == "string" and oName ~= "" then
                    meta.allTargets[string.lower(oName)] = true
                end
            end
        end
    end

    questTargetsMetaCache[questID] = meta
    return meta
end

function DB.GetActiveQuestProgressForTarget(targetName, npcID, objectID, sources)
    if type(targetName) ~= "string" or targetName == "" then return {} end
    local lower = string.lower(targetName)

    local now = GetTime and GetTime() or 0
    if not activeQuestLogCache or (now - activeQuestLogTime) > 0.6 then
        activeQuestLogCache = IterateQuestLog()
        activeQuestLogTime = now
    end

    local inGroup = (IsInGroup and IsInGroup()) or false
    local groupMembers = inGroup and GetCurrentGroupMembers() or {}
    local myName = UnitName and UnitName("player")
    if issecretvalue and issecretvalue(myName) then myName = nil end
    if type(myName) == "string" then myName = myName:match("^([^%-]+)") or myName else myName = nil end
    local myFullName = NS.GetBestUnitName and NS.GetBestUnitName("player") or nil
    local myFirst = myName and myName:match("^([^%s]+)") or nil
    local qc = inGroup and GetQuestieComms() or nil
    local qp = inGroup and GetQuestiePlayer() or nil

    local function isTeammate(playerName)
        if type(playerName) ~= "string" or playerName == "" then return false, nil end
        local short = playerName:match("^([^%-]+)") or playerName
        if (myName and short == myName) or (myFullName and short == myFullName) then return false, nil end
        if myFirst and short:match("^([^%s]+)") == myFirst and myFullName and short == myFullName then return false, nil end
        if groupMembers[short] then return true, short end
        if qp and qp.GetPartyMemberByName then
            local ok, info = pcall(qp.GetPartyMemberByName, qp, short)
            if ok and info then return true, short end
        end
        return false, nil
    end

    local matches = {}
    local matchedQuestIDs = {}

    for _, q in ipairs(activeQuestLogCache) do
        local matched = sources and q.questID and sources[q.questID] ~= nil or false
        local meta = (q.questID and q.questID > 0) and GetQuestTargetsMeta(q.questID) or nil
        if meta and meta.allTargets[lower] then
            matched = true
        end

        -- Also check live objective text directly (works even without QuestieDB)
        local directObjs = {}
        local itemObjs = {}
        local creditObjs = {}
        local allObjs = {}
        local allDone = (#q.objectives > 0)

        local linkedItems = meta and meta.targetItems[lower] or nil
        local linkedCredits = meta and meta.targetCredits[lower] or nil

        for objIdx, obj in ipairs(q.objectives) do
            if obj.desc and obj.desc ~= "" then
                if not obj.finished then allDone = false end
                local dLower = string.lower(obj.desc)
                local entry = { idx = objIdx, text = obj.desc, finished = obj.finished and true or false }
                allObjs[#allObjs + 1] = entry

                local mFromObj = ExtractMonsterNameFromObjective(obj.desc)
                if (mFromObj and string.lower(mFromObj) == lower) or string.find(dLower, lower, 1, true) then
                    matched = true
                    directObjs[#directObjs + 1] = entry
                else
                    if linkedItems then
                        for itemLower in pairs(linkedItems) do
                            if string.find(dLower, itemLower, 1, true) then
                                itemObjs[#itemObjs + 1] = entry
                                break
                            end
                        end
                    end
                    if linkedCredits then
                        for credLower in pairs(linkedCredits) do
                            if string.find(dLower, credLower, 1, true) then
                                creditObjs[#creditObjs + 1] = entry
                                break
                            end
                        end
                    end
                end
            end
        end

        if matched then
            -- Prefer objectives specifically tied to this mob/item; fall back to all quest objectives (capped at 4)
            local chosen = {}
            local seenText = {}
            local function addList(src)
                for _, e in ipairs(src) do
                    if not seenText[e.text] then
                        seenText[e.text] = true
                        chosen[#chosen + 1] = e
                    end
                end
            end
            addList(directObjs)
            addList(itemObjs)
            addList(creditObjs)
            if #chosen == 0 then
                for i = 1, math.min(#allObjs, 4) do
                    chosen[#chosen + 1] = allObjs[i]
                end
            end

            -- Collect teammate progress for this quest (QuestieComms + MobSniper addon sync)
            local teammates = {}
            if inGroup and q.questID and q.questID > 0 then
                local mergedByPlayer = {} -- [shortName] = { [objIdx] = { fulfilled, required } }
                if qc and qc.GetQuest then
                    local okQ, remotePlayers = pcall(qc.GetQuest, qc, q.questID)
                    if okQ and type(remotePlayers) == "table" then
                        for pName, objData in pairs(remotePlayers) do
                            local okMember, short = isTeammate(pName)
                            if okMember and type(objData) == "table" then
                                mergedByPlayer[short] = mergedByPlayer[short] or {}
                                for oIdx, oVal in pairs(objData) do
                                    if type(oVal) == "table" then
                                        mergedByPlayer[short][oIdx] = {
                                            fulfilled = tonumber(oVal.fulfilled),
                                            required = tonumber(oVal.required),
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
                for pName, qMap in pairs(teammateQuestProgress) do
                    local okMember, short = isTeammate(pName)
                    if okMember and type(qMap) == "table" and type(qMap[q.questID]) == "table" then
                        mergedByPlayer[short] = mergedByPlayer[short] or {}
                        for oIdx, oVal in pairs(qMap[q.questID]) do
                            if not mergedByPlayer[short][oIdx] and type(oVal) == "table" then
                                mergedByPlayer[short][oIdx] = oVal
                            end
                        end
                    end
                end

                local sortedPlayers = {}
                for short in pairs(mergedByPlayer) do sortedPlayers[#sortedPlayers + 1] = short end
                table.sort(sortedPlayers)

                for _, short in ipairs(sortedPlayers) do
                    local color = ResolveTeammateColor(short, groupMembers)
                    local objData = mergedByPlayer[short]
                    local addedForPlayer = false
                    for _, ch in ipairs(chosen) do
                        local ro = ch.idx and objData[ch.idx]
                        if ro then
                            local f, r = ro.fulfilled, ro.required
                            local fin = (type(f) == "number" and type(r) == "number" and r > 0 and f >= r)
                            teammates[#teammates + 1] = {
                                player = short,
                                color = color,
                                text = FormatRemoteObjectiveText(ch.text, f, r, targetName),
                                finished = fin,
                            }
                            addedForPlayer = true
                        end
                    end
                    if not addedForPlayer then
                        for oIdx, ro in pairs(objData) do
                            local baseDesc = q.objectives[oIdx] and q.objectives[oIdx].desc
                            local f, r = ro.fulfilled, ro.required
                            local fin = (type(f) == "number" and type(r) == "number" and r > 0 and f >= r)
                            teammates[#teammates + 1] = {
                                player = short,
                                color = color,
                                text = FormatRemoteObjectiveText(baseDesc, f, r, targetName),
                                finished = fin,
                            }
                            break
                        end
                    end
                end
            end

            if q.questID and q.questID > 0 then
                matchedQuestIDs[q.questID] = true
            end
            matches[#matches + 1] = {
                questID = q.questID,
                title = q.title,
                level = q.level or 0,
                allFinished = q.complete or allDone,
                status = (q.complete or allDone) and "Ready to turn in" or "In progress",
                objectives = chosen,
                teammates = teammates,
            }
        end
    end

    -- Also detect quests ONLY teammates are on (e.g. you already turned it in and are helping a party member!)
    if inGroup then
        local partyOnly = {} -- [questID] = { title, level, teammates = {...}, seen = {} }
        local qdb = GetQuestieDB()

        local function ensurePartyQuest(qid)
            if not qid or qid <= 0 or matchedQuestIDs[qid] then return nil end
            if not partyOnly[qid] then
                local qName = qdb and SafeQuery(qdb.QueryQuestSingle, qid, "name") or ("Quest #" .. tostring(qid))
                local qLvl = qdb and SafeQuery(qdb.QueryQuestSingle, qid, "questLevel") or 0
                partyOnly[qid] = {
                    questID = qid,
                    title = qName,
                    level = type(qLvl) == "number" and qLvl or 0,
                    isPartyOnly = true,
                    allFinished = false,
                    objectives = {},
                    teammates = {},
                    seen = {},
                }
            end
            return partyOnly[qid]
        end

        -- Source A: QuestieComms entity tooltip keys ("m_<npcID>" / "o_<objectID>")
        if qc and qc.data and qc.data.KeyExists and qc.data.GetTooltip then
            local keys = {}
            local rNpc = npcID or DB.GetMobNPCID(targetName)
            if type(rNpc) == "number" and rNpc > 0 then keys[#keys + 1] = "m_" .. tostring(rNpc) end
            local rObj = objectID or (DB.IsKnownObjectName(targetName) and DB.GetObjectIDByName(targetName))
            if type(rObj) == "number" and rObj > 0 then keys[#keys + 1] = "o_" .. tostring(rObj) end

            for _, key in ipairs(keys) do
                local okEx, exists = pcall(qc.data.KeyExists, qc.data, key)
                if okEx and exists then
                    local okT, tipData = pcall(qc.data.GetTooltip, qc.data, key)
                    if okT and type(tipData) == "table" then
                        for qid, players in pairs(tipData) do
                            local pq = ensurePartyQuest(qid)
                            if pq and type(players) == "table" then
                                for pName, objs in pairs(players) do
                                    local okMember, short = isTeammate(pName)
                                    if okMember and type(objs) == "table" then
                                        local color = ResolveTeammateColor(short, groupMembers)
                                        for oIdx, row in pairs(objs) do
                                            if type(row) == "table" then
                                                local dedupKey = short .. ":" .. tostring(oIdx)
                                                if not pq.seen[dedupKey] then
                                                    pq.seen[dedupKey] = true
                                                    local f, r = tonumber(row.fulfilled), tonumber(row.required)
                                                    local fin = (f and r and r > 0 and f >= r) and true or false
                                                    local txt = FormatRemoteObjectiveText(row.nativeText, f, r, row.text or targetName)
                                                    pq.teammates[#pq.teammates + 1] = {
                                                        player = short,
                                                        color = color,
                                                        text = txt,
                                                        finished = fin,
                                                    }
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- Source B: MobSniper's own teammateQuestProgress sync for quests you don't have
        for pName, qMap in pairs(teammateQuestProgress) do
            local okMember, short = isTeammate(pName)
            if okMember and type(qMap) == "table" then
                local color = ResolveTeammateColor(short, groupMembers)
                for qid, objs in pairs(qMap) do
                    if not matchedQuestIDs[qid] then
                        local meta = GetQuestTargetsMeta(qid)
                        if meta and meta.allTargets[lower] then
                            local pq = ensurePartyQuest(qid)
                            if pq and type(objs) == "table" then
                                for oIdx, row in pairs(objs) do
                                    local dedupKey = short .. ":" .. tostring(oIdx)
                                    if not pq.seen[dedupKey] and type(row) == "table" then
                                        pq.seen[dedupKey] = true
                                        local f, r = tonumber(row.fulfilled), tonumber(row.required)
                                        local fin = (f and r and r > 0 and f >= r) and true or false
                                        pq.teammates[#pq.teammates + 1] = {
                                            player = short,
                                            color = color,
                                            text = FormatRemoteObjectiveText(nil, f, r, targetName),
                                            finished = fin,
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        for _, pq in pairs(partyOnly) do
            if #pq.teammates > 0 then
                pq.seen = nil
                matches[#matches + 1] = pq
            end
        end
    end

    if sources then
        for id, title in pairs(sources) do
            if not matchedQuestIDs[id] then
                local completed = SafeQuery(C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted or IsQuestFlaggedCompleted, id)
                local nativeTitle = SafeQuery(C_QuestLog and C_QuestLog.GetTitleForQuestID, id)
                matches[#matches + 1] = {
                    questID = id,
                    title = nativeTitle and nativeTitle ~= "" and nativeTitle or title,
                    status = completed == true and "Turned in" or "Not in quest log",
                }
            end
        end
    end
    return matches
end

local function GetMatchTier(lowerName, queryLower)
    if lowerName == queryLower then
        return 1
    end
    local qLen = #queryLower
    if string.sub(lowerName, 1, qLen) == queryLower then
        return 2
    end
    if string.find(lowerName, queryLower, 1, true) then
        return 3
    end
    return nil
end

local function AppendPrioritized(results, buckets, limit)
    local added = 0
    for _, list in ipairs(buckets) do
        for i = 1, #list do
            if added >= limit or #results >= MAX_TOTAL_RESULTS then
                return
            end
            results[#results + 1] = list[i]
            added = added + 1
        end
    end
end

local function SearchQuestieQuests(queryLower, results, seenQuestIDs, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.QuestPointers) ~= "table" then return end

    local buckets = { {}, {}, {}, {}, {}, {} }
    local checked = 0
    for questID in pairs(qdb.QuestPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then break end
        end

        if not seenQuestIDs[questID] then
            local name = questNameCache[questID]
            local lowerName = questLowerCache[questID]
            if name == nil then
                local qName = SafeQuery(qdb.QueryQuestSingle, questID, "name")
                if type(qName) == "string" then
                    name = qName
                    lowerName = string.lower(qName)
                    questNameCache[questID] = name
                    questLowerCache[questID] = lowerName
                else
                    questNameCache[questID] = false
                    name = false
                end
            end

            if name and lowerName then
                local area = GetQuestAreaName(qdb, questID)
                local titleTier = GetMatchTier(lowerName, queryLower)
                local areaTier = GetMatchTier(string.lower(area), queryLower)
                local tier
                if titleTier == 1 then
                    tier = 1
                elseif areaTier == 1 then
                    tier = 2
                elseif titleTier then
                    tier = 1 + titleTier
                elseif areaTier then
                    tier = 3 + areaTier
                end
                if tier and #buckets[tier] < limit then
                    local mobs, sourceKind, sources = DB.GetMobsForQuestID(questID)
                    local level = SafeQuery(qdb.QueryQuestSingle, questID, "questLevel") or 0
                    local subtitle = FormatQuestSubtitle(sourceKind, mobs, sources)

                    buckets[tier][#buckets[tier] + 1] = {
                        kind = "QUEST",
                        tag = "Quest",
                        title = string.format("[%d] %s", level, name),
                        questTitle = name,
                        subtitle = subtitle,
                        mobs = mobs,
                        sources = (#sources > 0) and sources or nil,
                        sourceKind = sourceKind,
                        questID = questID,
                        area = area,
                        icon = ICON_QUEST_DB,
                    }
                    seenQuestIDs[questID] = true
                    if #buckets[1] >= limit then
                        break
                    end
                end
            end
        end
    end

    AppendPrioritized(results, buckets, limit)
end

local function SearchQuestieItems(queryLower, results, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.ItemPointers) ~= "table" then return end

    local buckets = { {}, {}, {} }
    local checked = 0
    local seenItemRows = {}
    for itemID in pairs(qdb.ItemPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then break end
        end

        local name, lowerName = GetEntityName(qdb, itemIndex, itemID)

        if name and lowerName then
            local tier = GetMatchTier(lowerName, queryLower)
            local row = seenItemRows[lowerName]
            if tier and (row or tier == 1 or #buckets[tier] < limit) then
                local names, vendorOnly, sources = DB.GetMobsForItemID(itemID, nil, true)
                if #names > 0 then
                    if not row then
                        row = { kind = "ITEM", title = name, itemID = itemID, icon = DB.GetItemIcon(itemID), _vendorOnly = vendorOnly }
                        seenItemRows[lowerName] = row
                        buckets[tier][#buckets[tier] + 1] = row
                    end
                    if not row.mobs or (row._vendorOnly and not vendorOnly) then
                        row.mobs, row.sources, row._seenNames, row._seenSources = {}, {}, {}, {}
                        row._vendorOnly = vendorOnly
                    end
                    if row._vendorOnly == vendorOnly then
                        for _, sourceName in ipairs(names) do AddUnique(row.mobs, row._seenNames, sourceName) end
                        for _, source in ipairs(sources) do
                            local key = source.objectID and ("o:" .. source.objectID)
                                or source.npcID and ("n:" .. source.npcID) or ("name:" .. source.name)
                            if not row._seenSources[key] then
                                row._seenSources[key] = true
                                row.sources[#row.sources + 1] = source
                            end
                        end
                    end
                end
            end
        end
    end

    for _, row in pairs(seenItemRows) do
        table.sort(row.mobs)
        table.sort(row.sources, function(a, b)
            if a.name ~= b.name then return a.name < b.name end
            if (a.objectID ~= nil) ~= (b.objectID ~= nil) then return a.objectID == nil end
            return (a.npcID or a.objectID or 0) < (b.npcID or b.objectID or 0)
        end)
        row.tag = row._vendorOnly and "Vendor" or "Drop"
        local prefix = row._vendorOnly and "Sold by: " or "Drops from: "
        row.subtitle = prefix .. (#row.mobs <= 4 and table.concat(row.mobs, ", ")
            or (table.concat(row.mobs, ", ", 1, 3) .. " (+" .. (#row.mobs - 3) .. " more)"))
        row._seenNames, row._seenSources = nil, nil
    end
    AppendPrioritized(results, buckets, limit)
end

local function SearchQuestieMobs(queryLower, results, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.NPCPointers) ~= "table" then return end

    local buckets = { {}, {}, {} }
    local checked = 0
    local seenRows = {}
    for npcID in pairs(qdb.NPCPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then break end
        end

        local name, lowerName = GetEntityName(qdb, npcIndex, npcID)
        if name and lowerName then
            local tier = GetMatchTier(lowerName, queryLower)
            local existing = tier and seenRows[lowerName]
            if existing then
                -- Upgrade duplicate-named NPC row if this entry has higher rank or valid level (avoids Level 0 dummy NPCs)
                local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
                local maxLvl = SafeQuery(qdb.QueryNPCSingle, npcID, "maxLevel") or 0
                if rank > existing._rank or (rank == existing._rank and maxLvl > existing._maxLvl) then
                    local minLvl = SafeQuery(qdb.QueryNPCSingle, npcID, "minLevel")
                    local subName = SafeQuery(qdb.QueryNPCSingle, npcID, "subName")
                    mobRankByName[lowerName] = rank
                    mobIDByName[lowerName] = npcID
                    local lvlText = "NPC"
                    if minLvl and maxLvl and (minLvl > 0 or maxLvl > 0) then
                        lvlText = (minLvl == maxLvl) and ("Level " .. minLvl) or ("Level " .. minLvl .. "-" .. maxLvl)
                    end
                    if rank == 3 then lvlText = lvlText .. " • Boss"
                    elseif rank == 2 then lvlText = lvlText .. " • Rare Elite"
                    elseif rank == 4 then lvlText = lvlText .. " • Rare"
                    elseif rank == 1 then lvlText = lvlText .. " • Elite"
                    end
                    if type(subName) == "string" and subName ~= "" then
                        lvlText = lvlText .. " • <" .. subName .. ">"
                    end
                    existing.tag = (rank == 3) and "Boss" or ((rank == 2 or rank == 4) and "Rare" or "Mob")
                    existing.subtitle = lvlText
                    existing.npcID = npcID
                    existing.icon = DB.GetIconForRank(rank)
                    existing._rank = rank
                    existing._maxLvl = maxLvl
                end
            elseif tier and (tier == 1 or (tier == 2 and #buckets[2] < limit) or (tier == 3 and #buckets[3] < limit)) then
                local minLvl = SafeQuery(qdb.QueryNPCSingle, npcID, "minLevel")
                local maxLvl = SafeQuery(qdb.QueryNPCSingle, npcID, "maxLevel") or 0
                local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
                local subName = SafeQuery(qdb.QueryNPCSingle, npcID, "subName")
                mobRankByName[lowerName] = rank
                mobIDByName[lowerName] = npcID
                local lvlText = "NPC"
                if minLvl and maxLvl and (minLvl > 0 or maxLvl > 0) then
                    lvlText = (minLvl == maxLvl) and ("Level " .. minLvl) or ("Level " .. minLvl .. "-" .. maxLvl)
                end
                if rank == 3 then lvlText = lvlText .. " • Boss"
                elseif rank == 2 then lvlText = lvlText .. " • Rare Elite"
                elseif rank == 4 then lvlText = lvlText .. " • Rare"
                elseif rank == 1 then lvlText = lvlText .. " • Elite"
                end
                if type(subName) == "string" and subName ~= "" then
                    lvlText = lvlText .. " • <" .. subName .. ">"
                end

                local row = {
                    kind = "MOB",
                    tag = (rank == 3) and "Boss" or ((rank == 2 or rank == 4) and "Rare" or "Mob"),
                    title = name,
                    subtitle = lvlText,
                    mobs = { name },
                    npcID = npcID,
                    icon = DB.GetIconForRank(rank),
                    _rank = rank,
                    _maxLvl = maxLvl,
                }
                seenRows[lowerName] = row
                buckets[tier][#buckets[tier] + 1] = row
            end
        end
    end

    AppendPrioritized(results, buckets, limit)
end

local function SearchQuestieObjects(queryLower, results, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.ObjectPointers) ~= "table" or not qdb.QueryObjectSingle then return end

    local buckets = { {}, {}, {} }
    local checked = 0
    local seenRows = {}
    for objID in pairs(qdb.ObjectPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then break end
        end

        local name, lowerName = GetEntityName(qdb, objectIndex, objID)
        if name and lowerName then
            local tier = GetMatchTier(lowerName, queryLower)
            local existing = tier and seenRows[lowerName]
            if existing then
                -- Keep accumulating the spawn count across IDs that share this name.
                local spawns = SafeQuery(qdb.QueryObjectSingle, objID, "spawns")
                if type(spawns) == "table" then
                    for _, pts in pairs(spawns) do
                        if type(pts) == "table" then
                            existing._spawnCount = existing._spawnCount + #pts
                        end
                    end
                    if existing._spawnCount > 0 then
                        existing.subtitle = string.format("Ground Object • %d spawn point(s)", existing._spawnCount)
                    end
                end
            elseif tier and (tier == 1 or (tier == 2 and #buckets[2] < limit) or (tier == 3 and #buckets[3] < limit)) then
                local spawns = SafeQuery(qdb.QueryObjectSingle, objID, "spawns")
                local spawnCount = 0
                local firstZone = nil
                if type(spawns) == "table" then
                    for areaID, pts in pairs(spawns) do
                        if type(pts) == "table" and #pts > 0 then
                            spawnCount = spawnCount + #pts
                            if not firstZone then firstZone = areaID end
                        end
                    end
                end
                local fallbackZone = nil
                if spawnCount == 0 then
                    local zID = SafeQuery(qdb.QueryObjectSingle, objID, "zoneID")
                    if type(zID) == "number" and zID > 0 and (DB.GetDungeonArea(zID) or (DB.AreaIdToUiMapId(zID) or 0) > 0) then
                        fallbackZone = zID
                    end
                end
                if spawnCount > 0 or fallbackZone then
                    local zoneRef = firstZone or fallbackZone
                    local uiMap = zoneRef and DB.AreaIdToUiMapId(zoneRef)
                    local zName = zoneRef and DB.GetZoneName(uiMap, zoneRef)
                    local sub
                    if spawnCount > 0 then
                        sub = zName
                            and string.format("Ground Object • %s (%d spawns)", zName, spawnCount)
                            or string.format("Ground Object • %d spawn point(s)", spawnCount)
                    else
                        sub = zName
                            and string.format("Ground Object • %s (zone-wide)", zName)
                            or "Ground Object"
                    end
                    local row = {
                        kind = "OBJECT",
                        tag = "Object",
                        title = name,
                        subtitle = sub,
                        mobs = { name },
                        objectID = objID,
                        isObject = true,
                        icon = ICON_OBJECT,
                        _spawnCount = spawnCount,
                    }
                    seenRows[lowerName] = row
                    buckets[tier][#buckets[tier] + 1] = row
                end
            end
        end
    end

    AppendPrioritized(results, buckets, limit)
end

local function SyncCustomRow(results, query, queryLower, mode)
    if not ((mode == "MOB" or mode == "OBJECT" or mode == "ALL") and #query >= 2) then
        return
    end
    local exactFound = false
    local customIdx = nil
    for i, r in ipairs(results) do
        if r.kind == "CUSTOM" then
            customIdx = i
        elseif (r.kind == "MOB" or r.kind == "OBJECT") and string.lower(r.title) == queryLower then
            exactFound = true
        end
    end
    if exactFound and customIdx then
        table.remove(results, customIdx)
    elseif not exactFound and not customIdx then
        table.insert(results, 1, {
            kind = "CUSTOM",
            tag = "Custom",
            title = query,
            subtitle = (mode == "OBJECT") and "Add exact ground object / cache name to radar" or "Add exact mob, player, or ground object name manually",
            mobs = { query },
            isObject = (mode == "OBJECT"),
            icon = (mode == "OBJECT") and ICON_OBJECT or ICON_MOB_CUSTOM,
        })
    end
end

-- Async time-sliced search driver (prevents "script ran too long" on large Questie DBs)
local searchDriver = CreateFrame("Frame")
searchDriver:Hide()
local activeSearchCo = nil
local activeSearchId = 0
local activeSearchFrameStart = 0
local activeSearchBudgetMs = 12
local activeSearchResults = nil
local activeSearchQuery = ""
local activeSearchQueryLower = ""
local activeSearchMode = "ALL"
local activeSearchCallback = nil

function DB.CancelSearch()
    activeSearchId = activeSearchId + 1
    activeSearchCo = nil
    activeSearchCallback = nil
    searchDriver:Hide()
end

searchDriver:SetScript("OnUpdate", function()
    local co = activeSearchCo
    if not co then
        searchDriver:Hide()
        return
    end

    local runId = activeSearchId
    local prevCount = activeSearchResults and #activeSearchResults or 0
    activeSearchFrameStart = GetTimeMs()
    activeSearchBudgetMs = GetFrameBudgetMs()

    local ok = coroutine.resume(co)
    if runId ~= activeSearchId then
        return
    end

    local done = (not ok) or (coroutine.status(co) == "dead")
    if done then
        activeSearchCo = nil
        searchDriver:Hide()
    end

    if activeSearchResults then
        SyncCustomRow(activeSearchResults, activeSearchQuery, activeSearchQueryLower, activeSearchMode)
    end

    local cb = activeSearchCallback
    if done then
        activeSearchCallback = nil
    end

    if cb and (done or (activeSearchResults and #activeSearchResults ~= prevCount)) then
        cb(activeSearchResults or {}, done)
    end
end)

function DB.SearchAsync(rawQuery, mode, onResults)
    DB.CancelSearch()
    mode = mode or "ALL"
    local query = (rawQuery or ""):match("^%s*(.-)%s*$")
    local queryLower = string.lower(query)

    if mode == "ACTIVE" or query == "" then
        local res = DB.GetActiveQuests(mode == "ACTIVE" and queryLower or "")
        if onResults then onResults(res, true) end
        return res
    end

    local results = {}
    local seenQuestIDs = {}

    if mode == "ALL" or mode == "QUEST" then
        local active = DB.GetActiveQuests(queryLower)
        for _, r in ipairs(active) do
            results[#results + 1] = r
            if r.questID then
                seenQuestIDs[r.questID] = true
            end
        end
    end

    SyncCustomRow(results, query, queryLower, mode)

    local needsQuestie = (#query >= 2 and DB.HasQuestie())
    if not needsQuestie then
        if onResults then onResults(results, true) end
        return results
    end

    -- Emit immediate Quest Log + Custom results right away
    if onResults then onResults(results, false) end

    local perCat = (mode == "ALL") and 20 or MAX_RESULTS_PER_CATEGORY
    activeSearchResults = results
    activeSearchQuery = query
    activeSearchQueryLower = queryLower
    activeSearchMode = mode
    activeSearchCallback = onResults

    local function yieldIfOverBudget()
        if (GetTimeMs() - activeSearchFrameStart) >= activeSearchBudgetMs then
            coroutine.yield()
        end
        return true
    end

    activeSearchCo = coroutine.create(function()
        if mode == "ALL" or mode == "QUEST" then
            SearchQuestieQuests(queryLower, results, seenQuestIDs, perCat, yieldIfOverBudget)
        end
        if mode == "ALL" or mode == "ITEM" then
            SearchQuestieItems(queryLower, results, perCat, yieldIfOverBudget)
        end
        if mode == "ALL" or mode == "MOB" then
            SearchQuestieMobs(queryLower, results, perCat, yieldIfOverBudget)
        end
        if mode == "ALL" or mode == "OBJECT" then
            SearchQuestieObjects(queryLower, results, perCat, yieldIfOverBudget)
        end
    end)

    searchDriver:Show()
    return results
end

function DB.Search(rawQuery, mode)
    mode = mode or "ALL"
    local query = (rawQuery or ""):match("^%s*(.-)%s*$")
    local queryLower = string.lower(query)

    if mode == "ACTIVE" then
        return DB.GetActiveQuests(queryLower)
    end

    if query == "" then
        return DB.GetActiveQuests("")
    end

    local results = {}
    local seenQuestIDs = {}

    if mode == "ALL" or mode == "QUEST" then
        local active = DB.GetActiveQuests(queryLower)
        for _, r in ipairs(active) do
            results[#results + 1] = r
            if r.questID then
                seenQuestIDs[r.questID] = true
            end
        end
    end

    if #query >= 2 and DB.HasQuestie() then
        local startMs = GetTimeMs()
        local maxSyncMs = (InCombatLockdown and InCombatLockdown()) and 25 or 60
        local function stopIfOverBudget()
            return (GetTimeMs() - startMs) < maxSyncMs
        end
        local perCat = (mode == "ALL") and 20 or MAX_RESULTS_PER_CATEGORY
        if mode == "ALL" or mode == "QUEST" then
            SearchQuestieQuests(queryLower, results, seenQuestIDs, perCat, stopIfOverBudget)
        end
        if mode == "ALL" or mode == "ITEM" then
            SearchQuestieItems(queryLower, results, perCat, stopIfOverBudget)
        end
        if mode == "ALL" or mode == "MOB" then
            SearchQuestieMobs(queryLower, results, perCat, stopIfOverBudget)
        end
        if mode == "ALL" or mode == "OBJECT" then
            SearchQuestieObjects(queryLower, results, perCat, stopIfOverBudget)
        end
    end

    SyncCustomRow(results, query, queryLower, mode)
    return results
end
