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
local npcNameCache = {}        -- [npcID]   = name or false
local npcLowerCache = {}       -- [npcID]   = lowerName
local objectNameCache = {}     -- [objID]   = name or false
local objectLowerCache = {}    -- [objID]   = lowerName
local objectOwnerCache = {}    -- [objectID] = { mobName, ... }
local mobSpawnCache = {}       -- [lowerMobName] = spawnData
local objectSpawnCache = {}    -- [lowerObjName] = spawnData
local zoneNPCsCache = nil      -- [zoneID] = { npcID, ... }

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
    if objectIDByName[lower] then
        return objectIDByName[lower]
    end
    local qdb = GetQuestieDB()
    if qdb and type(qdb.ObjectPointers) == "table" and qdb.QueryObjectSingle then
        local startMs = GetTimeMs()
        local checked = 0
        for objID in pairs(qdb.ObjectPointers) do
            local lowerName = objectLowerCache[objID]
            if lowerName == nil then
                local cached = objectNameCache[objID]
                if cached == nil then
                    local name = SafeQuery(qdb.QueryObjectSingle, objID, "name")
                    if type(name) == "string" and name ~= "" then
                        objectNameCache[objID] = name
                        lowerName = string.lower(name)
                        objectLowerCache[objID] = lowerName
                        if not objectIDByName[lowerName] then
                            objectIDByName[lowerName] = objID
                        end
                    else
                        objectNameCache[objID] = false
                    end
                end
            end
            if lowerName == lower then
                objectIDByName[lower] = objID
                return objID
            end
            checked = checked + 1
            if checked % 250 == 0 and (GetTimeMs() - startMs) >= 8 then
                break
            end
        end
    end
    return nil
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
        if type(savedID) == "number" and savedID > 0 then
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
    -- Lazy lookup in QuestieDB if not cached yet (time-bounded to never stall a frame)
    local qdb = GetQuestieDB()
    if qdb and type(qdb.NPCPointers) == "table" then
        local startMs = GetTimeMs()
        local checked = 0
        for npcID in pairs(qdb.NPCPointers) do
            local lowerName = npcLowerCache[npcID]
            if lowerName == nil then
                local cached = npcNameCache[npcID]
                if cached == nil then
                    local name = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                    if type(name) == "string" then
                        npcNameCache[npcID] = name
                        lowerName = string.lower(name)
                        npcLowerCache[npcID] = lowerName
                        if not mobIDByName[lowerName] then
                            mobIDByName[lowerName] = npcID
                        end
                    else
                        npcNameCache[npcID] = false
                    end
                end
            end
            if lowerName == lower then
                PersistMobNPCID(lower, npcID)
                if mobRankByName[lower] == nil then
                    local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank")
                    if type(rank) == "number" then mobRankByName[lower] = rank end
                end
                return npcID
            end
            checked = checked + 1
            if checked % 200 == 0 and (GetTimeMs() - startMs) >= 8 then
                break
            end
        end
    end
    return nil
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
    if not okM or type(uiMapID) ~= "number" or uiMapID <= 0 then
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

local function CollectNPCIDsByName(qdb, lowerName, primaryID)
    local ids = {}
    local seen = {}
    if type(primaryID) == "number" and primaryID > 0 then
        ids[#ids + 1] = primaryID
        seen[primaryID] = true
    end
    -- Include any already-cached duplicate-named NPC IDs, or scan briefly if primaryID is missing
    if type(qdb.NPCPointers) == "table" then
        if #ids == 0 then
            local resolved = DB.GetMobNPCID(lowerName)
            if resolved and not seen[resolved] then
                ids[#ids + 1] = resolved
                seen[resolved] = true
            end
        end
        for npcID, cachedLower in pairs(npcLowerCache) do
            if cachedLower == lowerName and not seen[npcID] then
                ids[#ids + 1] = npcID
                seen[npcID] = true
            end
        end
    end
    return ids
end

function DB.GetMobSpawnData(mobName, npcID)
    if type(mobName) ~= "string" or mobName == "" then return nil end
    local lower = string.lower(mobName)
    local cached = mobSpawnCache[lower]
    if cached ~= nil then
        return cached or nil
    end

    local qdb = GetQuestieDB()
    if not qdb then return nil end

    local resolvedID = npcID or DB.GetMobNPCID(mobName)
    local npcIDs = CollectNPCIDsByName(qdb, lower, resolvedID)
    if #npcIDs == 0 then
        return nil
    end

    local byUiMap = {}
    local zoneList = {}
    local totalSpawns = 0
    local bestID = npcIDs[1]
    local bestRank = -1

    for _, id in ipairs(npcIDs) do
        local r = SafeQuery(qdb.QueryNPCSingle, id, "rank") or 0
        if r > bestRank then
            bestRank = r
            bestID = id
        end

        local spawns = SafeQuery(qdb.QueryNPCSingle, id, "spawns")
        if type(spawns) == "table" then
            for areaID, pts in pairs(spawns) do
                if type(areaID) == "number" and areaID > 0 and type(pts) == "table" then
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
        end

        local waypoints = SafeQuery(qdb.QueryNPCSingle, id, "waypoints")
        if type(waypoints) == "table" then
            for areaID, routes in pairs(waypoints) do
                if type(areaID) == "number" and areaID > 0 and type(routes) == "table" then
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
                            _seenPt = {},
                        }
                        byUiMap[zKey] = zEntry
                        zoneList[#zoneList + 1] = zEntry
                    end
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
    mobSpawnCache[lower] = data
    return data
end

function DB.GetObjectSpawnData(objName, objectID)
    if type(objName) ~= "string" or objName == "" then return nil end
    local lower = string.lower(objName)
    local cached = objectSpawnCache[lower]
    if cached ~= nil then
        return cached or nil
    end

    local qdb = GetQuestieDB()
    if not qdb or not qdb.QueryObjectSingle then return nil end

    local ids = {}
    local seenID = {}
    if type(objectID) == "number" and objectID > 0 then
        ids[#ids + 1] = objectID
        seenID[objectID] = true
        objectIDByName[lower] = objectIDByName[lower] or objectID
    end
    if #ids == 0 then
        local resolved = DB.GetObjectIDByName(objName)
        if resolved and not seenID[resolved] then
            ids[#ids + 1] = resolved
            seenID[resolved] = true
        end
    end
    -- Include all cached duplicate-named object IDs (e.g. multiple Solid Chest / Rich Thorium Vein IDs)
    for objID, cachedLower in pairs(objectLowerCache) do
        if cachedLower == lower and not seenID[objID] then
            ids[#ids + 1] = objID
            seenID[objID] = true
        end
    end
    if #ids == 0 then
        return nil
    end

    local byUiMap = {}
    local zoneList = {}
    local totalSpawns = 0

    for _, id in ipairs(ids) do
        local spawns = SafeQuery(qdb.QueryObjectSingle, id, "spawns")
        if type(spawns) == "table" then
            for areaID, pts in pairs(spawns) do
                if type(areaID) == "number" and areaID > 0 and type(pts) == "table" then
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
    objectSpawnCache[lower] = data
    return data
end

-- Unified spawn lookup: resolves NPC spawns first, falling back to Ground Object spawns
function DB.GetSpawnData(name, npcID, objectID)
    if type(name) ~= "string" or name == "" then return nil end
    if objectID and objectID > 0 then
        return DB.GetObjectSpawnData(name, objectID)
    end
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

function DB.WarmWatchListNPCIDs(watchList)
    if type(watchList) ~= "table" or #watchList == 0 then return end
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.NPCPointers) ~= "table" then return end

    local needed = {}
    local remaining = 0
    for _, name in ipairs(watchList) do
        if type(name) == "string" and name ~= "" then
            local lower = string.lower(name)
            if not mobIDByName[lower] and not (objectIDByName[lower] and not mobIDByName[lower]) then
                needed[lower] = true
                remaining = remaining + 1
            end
        end
    end
    if remaining == 0 then return end

    -- Single fast pass over NPCPointers to resolve every watched mob's npcID + rank
    for npcID in pairs(qdb.NPCPointers) do
        local lowerName = npcLowerCache[npcID]
        if lowerName == nil then
            local cached = npcNameCache[npcID]
            if cached == nil then
                local nName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                if type(nName) == "string" and nName ~= "" then
                    npcNameCache[npcID] = nName
                    lowerName = string.lower(nName)
                    npcLowerCache[npcID] = lowerName
                    if not mobIDByName[lowerName] then
                        mobIDByName[lowerName] = npcID
                    end
                else
                    npcNameCache[npcID] = false
                end
            end
        end
        if lowerName and needed[lowerName] then
            local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
            local prevRank = mobRankByName[lowerName]
            if not mobIDByName[lowerName] or prevRank == nil or rank > prevRank then
                PersistMobNPCID(lowerName, npcID)
                mobRankByName[lowerName] = rank
            elseif mobIDByName[lowerName] then
                PersistMobNPCID(lowerName, mobIDByName[lowerName])
            end
            needed[lowerName] = nil
            remaining = remaining - 1
            if remaining <= 0 then
                return
            end
        end
    end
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
    local npcName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
    if type(npcName) == "string" and npcName ~= "" then
        local lower = string.lower(npcName)
        if not mobIDByName[lower] then
            mobIDByName[lower] = npcID
        end
        if mobRankByName[lower] == nil then
            local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank")
            if type(rank) == "number" then
                mobRankByName[lower] = rank
            end
        end
        AddUnique(list, seen, npcName)
    end
end

local function CollectItemNPCs(qdb, itemID, mobs, seen, visitedItems, depth, outObjects, seenObjects)
    if not itemID or visitedItems[itemID] or depth > 4 then return end
    visitedItems[itemID] = true

    local npcDrops = SafeQuery(qdb.QueryItemSingle, itemID, "npcDrops")
    if type(npcDrops) == "table" then
        for _, npcID in ipairs(npcDrops) do
            RecordNPCName(qdb, npcID, mobs, seen)
        end
    end

    if outObjects then
        local objectDrops = SafeQuery(qdb.QueryItemSingle, itemID, "objectDrops")
        if type(objectDrops) == "table" then
            for _, objID in ipairs(objectDrops) do
                if objID and not seenObjects[objID] then
                    seenObjects[objID] = true
                    outObjects[#outObjects + 1] = objID
                end
            end
        end
    end

    -- Container items (clams, bags, lockboxes, etc.) that can contain this item
    local itemDrops = SafeQuery(qdb.QueryItemSingle, itemID, "itemDrops")
    if type(itemDrops) == "table" then
        for _, containerItemID in ipairs(itemDrops) do
            CollectItemNPCs(qdb, containerItemID, mobs, seen, visitedItems, depth + 1, outObjects, seenObjects)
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
    local lowerName = npcLowerCache[npcID]
    if lowerName ~= nil then
        return lowerName
    end
    local cachedName = npcNameCache[npcID]
    if cachedName == false then
        return nil
    end
    local nName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
    if type(nName) == "string" and nName ~= "" then
        npcNameCache[npcID] = nName
        lowerName = string.lower(nName)
        npcLowerCache[npcID] = lowerName
        if not mobIDByName[lowerName] then
            mobIDByName[lowerName] = npcID
        end
        return lowerName
    end
    npcNameCache[npcID] = false
    return nil
end

local function IsWordMatchInText(haystackLower, needleLower)
    local startIdx = 1
    local nLen = #needleLower
    while true do
        local s, e = string.find(haystackLower, needleLower, startIdx, true)
        if not s then return false end
        local before = (s > 1) and string.sub(haystackLower, s - 1, s - 1) or " "
        local after = (e < #haystackLower) and string.sub(haystackLower, e + 1, e + 1) or " "
        if not before:match("[%a]") and not after:match("[%a]") then
            return true
        end
        startIdx = s + nLen
    end
end

local function AddOwnerCandidate(raw, out, seen)
    if type(raw) ~= "string" then return end
    local owner = raw:gsub("^the%s+", ""):gsub("[%.,!%?:;]+$", ""):match("^%s*(.-)%s*$")
    if #owner >= 3 and not seen[owner] then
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

    local objName = qdb.QueryObjectSingle and SafeQuery(qdb.QueryObjectSingle, objectID, "name")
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

    -- Method A: Possessive / "of <Name>" owner match (e.g. "Araj's Phylactery" -> "Araj the Summoner")
    if #owners > 0 then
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
                    if matched then
                        local friendly = SafeQuery(qdb.QueryNPCSingle, npcID, "friendlyToFaction")
                        if IsHostileOrNeutralToPlayer(friendly) then
                            RecordNPCName(qdb, npcID, found, foundSeen)
                        end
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
                        local friendly = SafeQuery(qdb.QueryNPCSingle, npcID, "friendlyToFaction")
                        local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
                        if IsHostileOrNeutralToPlayer(friendly) and rank >= 1 then
                            RecordNPCName(qdb, npcID, found, foundSeen)
                        end
                    end
                end
                checked = checked + 1
                if checked % 250 == 0 and (GetTimeMs() - startMs) >= 8 then
                    break
                end
            end
        end
    end

    -- Method B: Exact / co-located spawn coordinate match for boss-spawned or mob-guarded objects
    -- (Handles objects whose name does NOT contain the boss's name, e.g. summoned chests/coffers/shrines)
    -- Restricted to focused objects (<= 5 spawn points) with valid world coords so scattered crates/herbs never match.
    if #found == 0 and totalValidCoords > 0 and totalValidCoords <= 5 and #candidateNPCs > 0 then
        local exactMatches, exactSeen = {}, {}
        local eliteNearMatches, eliteNearSeen = {}, {}

        for _, npcID in ipairs(candidateNPCs) do
            local friendly = SafeQuery(qdb.QueryNPCSingle, npcID, "friendlyToFaction")
            if IsHostileOrNeutralToPlayer(friendly) then
                local npcSpawns = SafeQuery(qdb.QueryNPCSingle, npcID, "spawns")
                if type(npcSpawns) == "table" then
                    local minDistSq = nil
                    for zID, objPts in pairs(validCoordsByZone) do
                        local npcPts = npcSpawns[zID]
                        if type(npcPts) == "table" then
                            for _, npt in ipairs(npcPts) do
                                local nx, ny = type(npt) == "table" and npt[1], type(npt) == "table" and npt[2]
                                if type(nx) == "number" and type(ny) == "number" and nx >= 0 and ny >= 0 then
                                    for _, opt in ipairs(objPts) do
                                        local dx = nx - opt[1]
                                        local dy = ny - opt[2]
                                        local dSq = dx * dx + dy * dy
                                        if not minDistSq or dSq < minDistSq then
                                            minDistSq = dSq
                                        end
                                    end
                                end
                            end
                        end
                    end

                    if minDistSq then
                        if minDistSq <= 0.04 then
                            -- Exact same spawn coordinate (<= 0.2 map units)
                            RecordNPCName(qdb, npcID, exactMatches, exactSeen)
                        elseif minDistSq <= 1.0 then
                            -- Co-located Elite / Rare / Boss (<= 1.0 map unit)
                            local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
                            if rank >= 1 then
                                RecordNPCName(qdb, npcID, eliteNearMatches, eliteNearSeen)
                            end
                        end
                    end
                end
            end
        end

        local chosen = (#exactMatches > 0) and exactMatches or eliteNearMatches
        for _, m in ipairs(chosen) do
            AddUnique(found, foundSeen, m)
        end
    end

    objectOwnerCache[cacheKey] = found
    for _, m in ipairs(found) do
        AddUnique(mobs, seen, m)
    end
end

function DB.GetMobsForItemID(itemID, fallbackZoneID)
    local qdb = GetQuestieDB()
    if not qdb or not itemID then return {}, false end

    local mobs, seen, visitedItems = {}, {}, {}
    local candidateObjects, seenObjects = {}, {}
    CollectItemNPCs(qdb, itemID, mobs, seen, visitedItems, 0, candidateObjects, seenObjects)

    -- Boss-spawned / mob-guarded object drops (including containers inside objects)
    if #mobs == 0 and #candidateObjects > 0 then
        local itemName = itemNameCache[itemID]
        if itemName == nil then
            itemName = SafeQuery(qdb.QueryItemSingle, itemID, "name")
        end
        for _, objectID in ipairs(candidateObjects) do
            ResolveObjectOwnerMobs(qdb, objectID, itemName, mobs, seen, fallbackZoneID)
        end
    end

    local isVendorOnly = false
    if #mobs == 0 then
        local vendors = SafeQuery(qdb.QueryItemSingle, itemID, "vendors")
        if type(vendors) == "table" then
            for _, npcID in ipairs(vendors) do
                RecordNPCName(qdb, npcID, mobs, seen)
            end
            if #mobs > 0 then
                isVendorOnly = true
            end
        end
    end

    table.sort(mobs)
    return mobs, isVendorOnly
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

local function BuildCompletionFilter(activeObjs)
    if type(activeObjs) ~= "table" or #activeObjs == 0 then
        return nil
    end
    local finishedSubjects = {}
    local unfinishedSubjects = {}
    local hasFinished = false
    local hasUnfinished = false

    for idx, o in ipairs(activeObjs) do
        local subj = ExtractObjectiveSubject(o.desc)
        if o.finished then
            hasFinished = true
            if subj then finishedSubjects[subj] = true end
        else
            hasUnfinished = true
            if subj then unfinishedSubjects[subj] = true end
        end
    end

    if not hasFinished then
        return nil
    end

    local function matchesSet(set, text)
        if type(text) ~= "string" or text == "" then return false end
        local lower = string.lower(text):gsub("%s+[Ss]lain$", ""):match("^%s*(.-)%s*$")
        if not lower or lower == "" then return false end
        if set[lower] then return true end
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

function DB.GetMobsForQuestID(questID, onlyIncomplete, preloadedObjs)
    local qdb = GetQuestieDB()
    if not qdb or not questID then return {}, "none" end

    local completionFilter = nil
    if onlyIncomplete then
        local activeObjs = preloadedObjs or GetActiveObjectivesForQuestID(questID)
        completionFilter = BuildCompletionFilter(activeObjs)
    end

    local mobs, seen = {}, {}
    local vendorMobs, vendorSeen = {}, {}
    local questZoneID = SafeQuery(qdb.QueryQuestSingle, questID, "zoneOrSort")
    if type(questZoneID) ~= "number" or questZoneID <= 0 then
        questZoneID = nil
    end

    local function collectItemForQuest(itemID)
        local itemMobs, isVendorOnly = DB.GetMobsForItemID(itemID, questZoneID)
        if isVendorOnly then
            for _, m in ipairs(itemMobs) do
                AddUnique(vendorMobs, vendorSeen, m)
            end
        else
            for _, m in ipairs(itemMobs) do
                AddUnique(mobs, seen, m)
            end
        end
    end

    local objectives = SafeQuery(qdb.QueryQuestSingle, questID, "objectives")

    if not (completionFilter and completionFilter.allFinished) then
        if type(objectives) == "table" then
            -- [1] Creature kill objectives: { {npcID, text}, ... }
            if type(objectives[1]) == "table" then
                for _, obj in ipairs(objectives[1]) do
                    if type(obj) == "table" and obj[1] then
                        local npcName = SafeQuery(qdb.QueryNPCSingle, obj[1], "name")
                        if not (completionFilter and completionFilter.IsFinished(npcName, obj[2])) then
                            RecordNPCName(qdb, obj[1], mobs, seen)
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
                            collectItemForQuest(obj[1])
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
                                        RecordNPCName(qdb, npcID, mobs, seen)
                                        addedAny = true
                                    end
                                end
                            end
                            if not addedAny and type(obj[2]) == "number" then
                                RecordNPCName(qdb, obj[2], mobs, seen)
                            end
                        end
                    end
                end
            end

            -- [6] Spell objectives: { {spellID, text, itemSourceID}, ... }
            if type(objectives[6]) == "table" then
                for _, obj in ipairs(objectives[6]) do
                    if type(obj) == "table" and obj[3] then
                        local itemName = SafeQuery(qdb.QueryItemSingle, obj[3], "name")
                        if not (completionFilter and completionFilter.IsFinished(obj[2], itemName)) then
                            collectItemForQuest(obj[3])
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
                    collectItemForQuest(itemID)
                end
            end
        end

        local extraObjectives = SafeQuery(qdb.QueryQuestSingle, questID, "extraObjectives")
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
                                        RecordNPCName(qdb, ref[2], mobs, seen)
                                    end
                                elseif ref[1] == "item" and ref[2] then
                                    local itemName = SafeQuery(qdb.QueryItemSingle, ref[2], "name")
                                    if not (completionFilter and completionFilter.IsFinished(itemName, nil)) then
                                        collectItemForQuest(ref[2])
                                    end
                                elseif ref[1] == "object" and ref[2] then
                                    local objName = qdb.QueryObjectSingle and SafeQuery(qdb.QueryObjectSingle, ref[2], "name")
                                    if not (completionFilter and completionFilter.IsFinished(objName, extraObj[3])) then
                                        ResolveObjectOwnerMobs(qdb, ref[2], extraObj[3], mobs, seen, questZoneID)
                                    end
                                elseif ref[1] == "killcredit" then
                                    if type(ref[2]) == "table" then
                                        for _, npcID in ipairs(ref[2]) do
                                            local npcName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
                                            if not (completionFilter and completionFilter.IsFinished(npcName, nil)) then
                                                RecordNPCName(qdb, npcID, mobs, seen)
                                            end
                                        end
                                    elseif type(ref[2]) == "number" then
                                        RecordNPCName(qdb, ref[2], mobs, seen)
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        -- [2] Direct object objectives (e.g. interact/destroy boss-spawned or guarded object)
        if #mobs == 0 and type(objectives) == "table" and type(objectives[2]) == "table" then
            for _, obj in ipairs(objectives[2]) do
                if type(obj) == "table" and obj[1] then
                    local objName = qdb.QueryObjectSingle and SafeQuery(qdb.QueryObjectSingle, obj[1], "name")
                    if not (completionFilter and completionFilter.IsFinished(objName, obj[2])) then
                        ResolveObjectOwnerMobs(qdb, obj[1], obj[2], mobs, seen, questZoneID)
                    end
                end
            end
        end

        -- Fallback: scan quest objectivesText for exact full names of hostile/neutral NPCs in the quest's zone
        if #mobs == 0 and questZoneID then
            local objTexts = SafeQuery(qdb.QueryQuestSingle, questID, "objectivesText")
            if type(objTexts) == "table" and #objTexts > 0 then
                local combined = string.lower(table.concat(objTexts, " "))
                local zIndex = EnsureZoneNPCsIndex(qdb)
                local zoneNPCs = zIndex[questZoneID]
                if zoneNPCs then
                    for _, npcID in ipairs(zoneNPCs) do
                        local lowerName = GetCachedNPCLower(qdb, npcID)
                        if lowerName and #lowerName >= 5 and IsWordMatchInText(combined, lowerName) then
                            local friendly = SafeQuery(qdb.QueryNPCSingle, npcID, "friendlyToFaction")
                            if IsHostileOrNeutralToPlayer(friendly) and not (completionFilter and completionFilter.IsFinished(lowerName, nil)) then
                                RecordNPCName(qdb, npcID, mobs, seen)
                            end
                        end
                    end
                end
            end
        end

        if #mobs > 0 then
            table.sort(mobs)
            return mobs, "mobs"
        end

        -- Vendor-only quest items (e.g. Frost Oil, Rhapsody Malt)
        if #vendorMobs > 0 then
            table.sort(vendorMobs)
            return vendorMobs, "vendor"
        end
    end

    -- Ground objects fallback for pure object/gather quests (e.g. A Plague Upon Thee -> Plagueland Termites, Barov Family Fortune -> Deeds)
    if not (completionFilter and completionFilter.allFinished) and qdb.QueryObjectSingle then
        local objNames, objSeen = {}, {}
        local function addObjectID(objID)
            if not objID then return end
            local oName = objectNameCache[objID]
            if oName == nil then
                oName = SafeQuery(qdb.QueryObjectSingle, objID, "name")
                if type(oName) == "string" and oName ~= "" then
                    objectNameCache[objID] = oName
                    local ol = string.lower(oName)
                    objectLowerCache[objID] = ol
                    if not objectIDByName[ol] then
                        objectIDByName[ol] = objID
                    end
                else
                    objectNameCache[objID] = false
                    oName = false
                end
            end
            if type(oName) == "string" and oName ~= "" then
                if not (completionFilter and completionFilter.IsFinished(oName, nil)) then
                    AddUnique(objNames, objSeen, oName)
                end
            end
        end

        if type(objectives) == "table" then
            if type(objectives[2]) == "table" then
                for _, obj in ipairs(objectives[2]) do
                    if type(obj) == "table" and obj[1] then
                        if not (completionFilter and completionFilter.IsFinished(obj[2], nil)) then
                            addObjectID(obj[1])
                        end
                    end
                end
            end
            if type(objectives[3]) == "table" then
                for _, obj in ipairs(objectives[3]) do
                    if type(obj) == "table" and obj[1] then
                        local itemName = itemNameCache[obj[1]]
                        if itemName == nil then
                            itemName = SafeQuery(qdb.QueryItemSingle, obj[1], "name")
                        end
                        if not (completionFilter and completionFilter.IsFinished(itemName, obj[2])) then
                            local objDrops = SafeQuery(qdb.QueryItemSingle, obj[1], "objectDrops")
                            if type(objDrops) == "table" then
                                for _, oid in ipairs(objDrops) do
                                    addObjectID(oid)
                                end
                            end
                        end
                    end
                end
            end
        end

        if #objNames > 0 then
            table.sort(objNames)
            return objNames, "objects"
        end
    end

    -- Fallback for completed quests (turn-in NPC) or pure non-combat quests (talk-to, delivery, find-NPC, item-started):
    local startedBy = SafeQuery(qdb.QueryQuestSingle, questID, "startedBy")
    if not (completionFilter and completionFilter.allFinished) then
        -- 1) Mobs dropping quest-starting items (startedBy[3])
        if type(startedBy) == "table" and type(startedBy[3]) == "table" then
            for _, itemID in ipairs(startedBy[3]) do
                local itemMobs = DB.GetMobsForItemID(itemID, questZoneID)
                for _, m in ipairs(itemMobs) do
                    AddUnique(mobs, seen, m)
                end
            end
        end
        if #mobs > 0 then
            table.sort(mobs)
            return mobs, "startItem"
        end
    end

    -- Turn-in / quest-giver NPCs when quest is ready to turn in OR has no unresolved item/object objectives
    local isAllFinished = (completionFilter and completionFilter.allFinished)
    local hasUnresolvedItemOrObject = (not isAllFinished) and type(objectives) == "table"
        and ((type(objectives[2]) == "table" and #objectives[2] > 0)
            or (type(objectives[3]) == "table" and #objectives[3] > 0))
    if not hasUnresolvedItemOrObject then
        -- 2) Turn-in NPCs (finishedBy[1])
        local finishedBy = SafeQuery(qdb.QueryQuestSingle, questID, "finishedBy")
        if type(finishedBy) == "table" and type(finishedBy[1]) == "table" then
            for _, npcID in ipairs(finishedBy[1]) do
                RecordNPCName(qdb, npcID, mobs, seen)
            end
        end
        if #mobs > 0 then
            table.sort(mobs)
            return mobs, isAllFinished and "turnin" or "npc"
        end

        -- 3) Quest-giver NPCs (startedBy[1])
        if not isAllFinished and type(startedBy) == "table" and type(startedBy[1]) == "table" then
            for _, npcID in ipairs(startedBy[1]) do
                RecordNPCName(qdb, npcID, mobs, seen)
            end
        end
        if #mobs > 0 then
            table.sort(mobs)
            return mobs, "npc"
        end
    end

    return mobs, "none"
end

local function ExtractMonsterNameFromObjective(desc)
    if type(desc) ~= "string" then return nil end
    -- Modern format: "0/8 Gorishi Stinger slain" or Classic format: "Gorishi Stinger slain: 0/8"
    local name = desc:match("^%d+/%d+%s+(.-)%s+[Ss]lain$")
    if name and name ~= "" then return name end

    name = desc:match("^(.-)%s+[Ss]lain:%s*%d+/%d+")
    if name and name ~= "" then return name end

    name = desc:match("^(.-):%s*%d+/%d+")
    if name and name ~= "" then return name end

    name = desc:match("^%d+/%d+%s+(.+)$")
    if name and name ~= "" then return name end

    return nil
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
                    objectives = objs,
                }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local numEntries = GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local title, level, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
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
        local sourceKind = "none"

        if q.questID and q.questID > 0 and qdb then
            local qMobs, qKind = DB.GetMobsForQuestID(q.questID, true, q.objectives)
            sourceKind = qKind or "none"
            for _, m in ipairs(qMobs) do
                AddUnique(mobs, seen, m)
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
                        AddUnique(mobs, seen, mName)
                        sourceKind = "mobs"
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
        end

        local hasFilter = (filterLower ~= nil and filterLower ~= "")
        if matchesFilter and (#mobs > 0 or hasFilter) then
            table.sort(mobs)
            local prefix = ""
            if sourceKind == "turnin" then
                prefix = "Ready to turn in: "
            elseif sourceKind == "objects" then
                prefix = "Ground Object: "
            elseif sourceKind == "npc" then
                prefix = "Quest NPC: "
            elseif sourceKind == "startItem" then
                prefix = "Quest Item Drop: "
            elseif sourceKind == "vendor" then
                prefix = "Vendor: "
            end
            local subtitle
            if #mobs == 0 then
                subtitle = "No linked NPCs in Questie DB (object-only quest — search mob name directly)"
            elseif #mobs <= 4 then
                subtitle = prefix .. table.concat(mobs, ", ")
            else
                subtitle = prefix .. table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
            end

            results[#results + 1] = {
                kind = "ACTIVE",
                tag = "Quest Log",
                title = string.format("[%d] %s", q.level or 0, q.title),
                subtitle = subtitle,
                mobs = mobs,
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
    local members = {} -- [shortName] = colorHex
    if not (IsInGroup and IsInGroup()) then return members end

    local myName = UnitName and UnitName("player")
    if type(myName) == "string" then
        myName = myName:match("^([^%-]+)") or myName
    else
        myName = nil
    end

    local function addUnit(u)
        if UnitExists and UnitExists(u) then
            local okN, n = pcall(UnitName, u)
            if okN and type(n) == "string" and n ~= "" then
                local short = n:match("^([^%-]+)") or n
                if short ~= myName then
                    local color = "|cffaaccee"
                    if UnitClass then
                        local okC, _, token = pcall(UnitClass, u)
                        if okC and token then
                            color = GetClassColorHex(token) or color
                        end
                    end
                    members[short] = color
                end
            end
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
                    local oName = SafeQuery(qdb.QueryObjectSingle, obj[1], "name")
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
                            local oName = SafeQuery(qdb.QueryObjectSingle, oid, "name")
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

    questTargetsMetaCache[questID] = meta
    return meta
end

function DB.GetActiveQuestProgressForTarget(targetName, npcID, objectID)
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
    if type(myName) == "string" then myName = myName:match("^([^%-]+)") or myName else myName = nil end
    local qc = inGroup and GetQuestieComms() or nil
    local qp = inGroup and GetQuestiePlayer() or nil

    local function isTeammate(playerName)
        if type(playerName) ~= "string" or playerName == "" then return false, nil end
        local short = playerName:match("^([^%-]+)") or playerName
        if myName and short == myName then return false, nil end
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
        local matched = false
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
                allFinished = allDone,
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
                    local mobs, sourceKind = DB.GetMobsForQuestID(questID)
                    local level = SafeQuery(qdb.QueryQuestSingle, questID, "questLevel") or 0
                    local prefix = ""
                    if sourceKind == "objects" then
                        prefix = "Ground Object: "
                    elseif sourceKind == "npc" then
                        prefix = "Quest NPC: "
                    elseif sourceKind == "startItem" then
                        prefix = "Quest Item Drop: "
                    elseif sourceKind == "vendor" then
                        prefix = "Vendor: "
                    end
                    local subtitle
                    if #mobs == 0 then
                        subtitle = "No linked NPCs in Questie DB (object-only quest)"
                    elseif #mobs <= 4 then
                        subtitle = prefix .. table.concat(mobs, ", ")
                    else
                        subtitle = prefix .. table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
                    end

                    buckets[tier][#buckets[tier] + 1] = {
                        kind = "QUEST",
                        tag = "Quest",
                        title = string.format("[%d] %s", level, name),
                        subtitle = subtitle,
                        mobs = mobs,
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

        local name = itemNameCache[itemID]
        local lowerName = itemLowerCache[itemID]
        if name == nil then
            local iName = SafeQuery(qdb.QueryItemSingle, itemID, "name")
            if type(iName) == "string" then
                name = iName
                lowerName = string.lower(iName)
                itemNameCache[itemID] = name
                itemLowerCache[itemID] = lowerName
            else
                itemNameCache[itemID] = false
                name = false
            end
        end

        if name and lowerName then
            local tier = GetMatchTier(lowerName, queryLower)
            if tier then
                local existing = seenItemRows[lowerName]
                if existing then
                    -- Merge mobs from duplicate-named item IDs so none are missed (prefer real drops over vendors)
                    local mobs, isVendorOnly = DB.GetMobsForItemID(itemID)
                    if #mobs > 0 then
                        local changed = false
                        if existing._vendorOnly and not isVendorOnly then
                            existing._vendorOnly = false
                            existing.tag = "Drop"
                            existing.mobs = {}
                            for _, m in ipairs(mobs) do
                                existing.mobs[#existing.mobs + 1] = m
                            end
                            changed = true
                        elseif not (not existing._vendorOnly and isVendorOnly) then
                            local seen = {}
                            for _, m in ipairs(existing.mobs) do seen[m] = true end
                            for _, m in ipairs(mobs) do
                                if not seen[m] then
                                    seen[m] = true
                                    existing.mobs[#existing.mobs + 1] = m
                                    changed = true
                                end
                            end
                        end
                        if changed then
                            table.sort(existing.mobs)
                            local prefix = existing._vendorOnly and "Sold by: " or "Drops from: "
                            if #existing.mobs <= 4 then
                                existing.subtitle = prefix .. table.concat(existing.mobs, ", ")
                            else
                                existing.subtitle = prefix .. table.concat({ existing.mobs[1], existing.mobs[2], existing.mobs[3] }, ", ") .. " (+" .. (#existing.mobs - 3) .. " more)"
                            end
                        end
                    end
                elseif tier == 1 or (tier == 2 and #buckets[2] < limit) or (tier == 3 and #buckets[3] < limit) then
                    local mobs, isVendorOnly = DB.GetMobsForItemID(itemID)
                    if #mobs > 0 then
                        local prefix = isVendorOnly and "Sold by: " or "Drops from: "
                        local subtitle
                        if #mobs <= 4 then
                            subtitle = prefix .. table.concat(mobs, ", ")
                        else
                            subtitle = prefix .. table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
                        end

                        local row = {
                            kind = "ITEM",
                            tag = isVendorOnly and "Vendor" or "Drop",
                            title = name,
                            subtitle = subtitle,
                            mobs = mobs,
                            itemID = itemID,
                            icon = DB.GetItemIcon(itemID),
                            _vendorOnly = isVendorOnly,
                        }
                        seenItemRows[lowerName] = row
                        buckets[tier][#buckets[tier] + 1] = row
                    end
                end
            end
        end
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

        local name = npcNameCache[npcID]
        local lowerName = npcLowerCache[npcID]
        if name == nil then
            local nName = SafeQuery(qdb.QueryNPCSingle, npcID, "name")
            if type(nName) == "string" then
                name = nName
                lowerName = string.lower(nName)
                npcNameCache[npcID] = name
                npcLowerCache[npcID] = lowerName
            else
                npcNameCache[npcID] = false
                name = false
            end
        end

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

        local name = objectNameCache[objID]
        local lowerName = objectLowerCache[objID]
        if name == nil then
            local oName = SafeQuery(qdb.QueryObjectSingle, objID, "name")
            if type(oName) == "string" and oName ~= "" then
                name = oName
                lowerName = string.lower(oName)
                objectNameCache[objID] = name
                objectLowerCache[objID] = lowerName
                if not objectIDByName[lowerName] then
                    objectIDByName[lowerName] = objID
                end
            else
                objectNameCache[objID] = false
                name = false
            end
        end

        if name and lowerName then
            local tier = GetMatchTier(lowerName, queryLower)
            local existing = tier and seenRows[lowerName]
            if existing then
                -- Keep accumulating duplicate object IDs (objectLowerCache already recorded above)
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
                if spawnCount > 0 then
                    local uiMap = firstZone and DB.AreaIdToUiMapId(firstZone)
                    local zName = firstZone and DB.GetZoneName(uiMap, firstZone)
                    local sub = zName
                        and string.format("Ground Object • %s (%d spawns)", zName, spawnCount)
                        or string.format("Ground Object • %d spawn point(s)", spawnCount)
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
