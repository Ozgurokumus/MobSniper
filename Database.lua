local addonName, NS = ...
local DB = {}
NS.DB = DB

local MAX_RESULTS_PER_CATEGORY = 25
local MAX_TOTAL_RESULTS = 45

local cachedQuestieDB = nil
local mobRankByName = {}
local mobIDByName = {}

-- Lazy name caches so repeated searches never re-deserialize QuestieDB
local questNameCache = {}      -- [questID] = name or false
local questLowerCache = {}     -- [questID] = lowerName
local itemNameCache = {}       -- [itemID]  = name or false
local itemLowerCache = {}      -- [itemID]  = lowerName
local npcNameCache = {}        -- [npcID]   = name or false
local npcLowerCache = {}       -- [npcID]   = lowerName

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
local ICON_MOB_BOSS     = 137009 -- Skull (Boss)
local ICON_MOB_CUSTOM   = 132222 -- Sniper Target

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
    local rank = mobRankByName[string.lower(mobName)]
    if rank ~= nil then
        return DB.GetIconForRank(rank)
    end
    return ICON_MOB_NORMAL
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

function DB.GetMobNPCID(mobName)
    if type(mobName) ~= "string" or mobName == "" then return nil end
    local lower = string.lower(mobName)
    if mobIDByName[lower] then
        return mobIDByName[lower]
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
                mobIDByName[lower] = npcID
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

function DB.HasQuestie()
    local qdb = GetQuestieDB()
    return qdb ~= nil and (qdb.QuestPointers ~= nil or qdb.NPCPointers ~= nil)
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

function DB.GetMobsForItemID(itemID)
    local qdb = GetQuestieDB()
    if not qdb or not itemID then return {} end

    local npcDrops = SafeQuery(qdb.QueryItemSingle, itemID, "npcDrops")
    if type(npcDrops) ~= "table" then return {} end

    local mobs, seen = {}, {}
    for _, npcID in ipairs(npcDrops) do
        RecordNPCName(qdb, npcID, mobs, seen)
    end
    table.sort(mobs)
    return mobs
end

function DB.GetMobsForQuestID(questID)
    local qdb = GetQuestieDB()
    if not qdb or not questID then return {} end

    local mobs, seen = {}, {}
    local objectives = SafeQuery(qdb.QueryQuestSingle, questID, "objectives")

    if type(objectives) == "table" then
        -- [1] Creature kill objectives: { {npcID, text}, ... }
        if type(objectives[1]) == "table" then
            for _, obj in ipairs(objectives[1]) do
                if type(obj) == "table" and obj[1] then
                    RecordNPCName(qdb, obj[1], mobs, seen)
                end
            end
        end

        -- [3] Item drop objectives: { {itemID, text}, ... }
        if type(objectives[3]) == "table" then
            for _, obj in ipairs(objectives[3]) do
                if type(obj) == "table" and obj[1] then
                    local itemMobs = DB.GetMobsForItemID(obj[1])
                    for _, m in ipairs(itemMobs) do
                        AddUnique(mobs, seen, m)
                    end
                end
            end
        end

        -- [5] Kill credit objectives: { { {npcID1, npcID2, ...}, rootID, text }, ... }
        if type(objectives[5]) == "table" then
            for _, obj in ipairs(objectives[5]) do
                if type(obj) == "table" and type(obj[1]) == "table" then
                    for _, npcID in ipairs(obj[1]) do
                        RecordNPCName(qdb, npcID, mobs, seen)
                    end
                end
            end
        end
    end

    local sourceItems = SafeQuery(qdb.QueryQuestSingle, questID, "requiredSourceItems")
    if type(sourceItems) == "table" then
        for _, itemID in ipairs(sourceItems) do
            local itemMobs = DB.GetMobsForItemID(itemID)
            for _, m in ipairs(itemMobs) do
                AddUnique(mobs, seen, m)
            end
        end
    end

    table.sort(mobs)
    return mobs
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

    return nil
end

-- Reads active quests using modern C_QuestLog (WoW: Forever 1.60.x) with Classic fallback
local function IterateQuestLog()
    local quests = {}

    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local numEntries = C_QuestLog.GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.title then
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
                    objectives = objs,
                }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        local numEntries = GetNumQuestLogEntries() or 0
        for i = 1, numEntries do
            local title, level, _, isHeader, _, _, _, questID = GetQuestLogTitle(i)
            if not isHeader and title then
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

    for _, q in ipairs(quests) do
        local matchesFilter = (not filterLower or filterLower == "")
            or string.find(string.lower(q.title), filterLower, 1, true)

        local mobs, seen = {}, {}

        if q.questID and q.questID > 0 and DB.HasQuestie() then
            local qMobs = DB.GetMobsForQuestID(q.questID)
            for _, m in ipairs(qMobs) do
                AddUnique(mobs, seen, m)
            end
        end

        for _, obj in ipairs(q.objectives) do
            if obj.desc then
                if not matchesFilter and filterLower and string.find(string.lower(obj.desc), filterLower, 1, true) then
                    matchesFilter = true
                end
                if obj.objType == "monster" then
                    local mName = ExtractMonsterNameFromObjective(obj.desc)
                    AddUnique(mobs, seen, mName)
                end
            end
        end

        if matchesFilter and #mobs > 0 then
            table.sort(mobs)
            local subtitle
            if #mobs <= 4 then
                subtitle = table.concat(mobs, ", ")
            else
                subtitle = table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
            end

            results[#results + 1] = {
                kind = "ACTIVE",
                tag = "Quest Log",
                title = string.format("[%d] %s", q.level or 0, q.title),
                subtitle = subtitle,
                mobs = mobs,
                questID = q.questID,
                icon = ICON_QUEST_ACTIVE,
            }
        end
    end

    return results
end

local function SearchQuestieQuests(queryLower, results, seenQuestIDs, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.QuestPointers) ~= "table" then return end

    local count = 0
    local checked = 0
    for questID in pairs(qdb.QuestPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then return end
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

            if name and lowerName and string.find(lowerName, queryLower, 1, true) then
                local mobs = DB.GetMobsForQuestID(questID)
                if #mobs > 0 then
                    local level = SafeQuery(qdb.QueryQuestSingle, questID, "questLevel") or 0
                    local subtitle
                    if #mobs <= 4 then
                        subtitle = table.concat(mobs, ", ")
                    else
                        subtitle = table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
                    end

                    results[#results + 1] = {
                        kind = "QUEST",
                        tag = "Quest",
                        title = string.format("[%d] %s", level, name),
                        subtitle = subtitle,
                        mobs = mobs,
                        questID = questID,
                        icon = ICON_QUEST_DB,
                    }
                    seenQuestIDs[questID] = true
                    count = count + 1
                    if count >= limit or #results >= MAX_TOTAL_RESULTS then
                        return
                    end
                end
            end
        end
    end
end

local function SearchQuestieItems(queryLower, results, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.ItemPointers) ~= "table" then return end

    local count = 0
    local checked = 0
    local seenItemNames = {}
    for itemID in pairs(qdb.ItemPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then return end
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

        if name and lowerName and not seenItemNames[name] and string.find(lowerName, queryLower, 1, true) then
            local mobs = DB.GetMobsForItemID(itemID)
            if #mobs > 0 then
                seenItemNames[name] = true
                local subtitle
                if #mobs <= 4 then
                    subtitle = "Drops from: " .. table.concat(mobs, ", ")
                else
                    subtitle = "Drops from: " .. table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
                end

                results[#results + 1] = {
                    kind = "ITEM",
                    tag = "Drop",
                    title = name,
                    subtitle = subtitle,
                    mobs = mobs,
                    itemID = itemID,
                    icon = DB.GetItemIcon(itemID),
                }
                count = count + 1
                if count >= limit or #results >= MAX_TOTAL_RESULTS then
                    return
                end
            end
        end
    end
end

local function SearchQuestieMobs(queryLower, results, limit, stepFn)
    local qdb = GetQuestieDB()
    if not qdb or type(qdb.NPCPointers) ~= "table" then return end

    local count = 0
    local checked = 0
    local seenNames = {}
    for npcID in pairs(qdb.NPCPointers) do
        checked = checked + 1
        if stepFn and checked % 150 == 0 then
            if stepFn() == false then return end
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

        if name and lowerName and not seenNames[name] and string.find(lowerName, queryLower, 1, true) then
            seenNames[name] = true
            local minLvl = SafeQuery(qdb.QueryNPCSingle, npcID, "minLevel")
            local maxLvl = SafeQuery(qdb.QueryNPCSingle, npcID, "maxLevel")
            local rank = SafeQuery(qdb.QueryNPCSingle, npcID, "rank") or 0
            mobRankByName[lowerName] = rank
            mobIDByName[lowerName] = npcID
            local lvlText = "NPC"
            if minLvl and maxLvl then
                lvlText = (minLvl == maxLvl) and ("Level " .. minLvl) or ("Level " .. minLvl .. "-" .. maxLvl)
            end
            if rank == 3 then lvlText = lvlText .. " • Boss"
            elseif rank == 2 then lvlText = lvlText .. " • Rare Elite"
            elseif rank == 4 then lvlText = lvlText .. " • Rare"
            elseif rank == 1 then lvlText = lvlText .. " • Elite"
            end

            results[#results + 1] = {
                kind = "MOB",
                tag = (rank == 3) and "Boss" or ((rank == 2 or rank == 4) and "Rare" or "Mob"),
                title = name,
                subtitle = lvlText,
                mobs = { name },
                npcID = npcID,
                icon = DB.GetIconForRank(rank),
            }
            count = count + 1
            if count >= limit or #results >= MAX_TOTAL_RESULTS then
                return
            end
        end
    end
end

local function SyncCustomRow(results, query, queryLower, mode)
    if not ((mode == "MOB" or mode == "ALL") and #query >= 2) then
        return
    end
    local exactFound = false
    local customIdx = nil
    for i, r in ipairs(results) do
        if r.kind == "CUSTOM" then
            customIdx = i
        elseif r.kind == "MOB" and string.lower(r.title) == queryLower then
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
            subtitle = "Add exact mob or player name manually",
            mobs = { query },
            icon = ICON_MOB_CUSTOM,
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

    local perCat = (mode == "ALL") and 12 or MAX_RESULTS_PER_CATEGORY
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
        local perCat = (mode == "ALL") and 12 or MAX_RESULTS_PER_CATEGORY
        if mode == "ALL" or mode == "QUEST" then
            SearchQuestieQuests(queryLower, results, seenQuestIDs, perCat, stopIfOverBudget)
        end
        if mode == "ALL" or mode == "ITEM" then
            SearchQuestieItems(queryLower, results, perCat, stopIfOverBudget)
        end
        if mode == "ALL" or mode == "MOB" then
            SearchQuestieMobs(queryLower, results, perCat, stopIfOverBudget)
        end
    end

    SyncCustomRow(results, query, queryLower, mode)
    return results
end
