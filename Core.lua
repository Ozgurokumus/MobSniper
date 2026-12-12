local addonName, NS = ...

BINDING_HEADER_MOBSNIPER = "MobSniper"
_G["BINDING_NAME_CLICK MobSniperTargetBtn:LeftButton"] = "Target Watched Mob"

local DEFAULTS = {
    dbVersion = 2,
    watchList = {},       -- ordered array of mob names
    favoriteSearches = {}, -- array of { query = string, mode = string }
    savedLists = {},      -- array of { name = string, mobs = { ... } }
    autoScan = true,      -- periodically scan nameplates & group targets
    scanInterval = 0.5,   -- seconds
    soundAlert = true,
    autoSkull = true,
    partyAnnounce = false,
    partyPing = true,
    partyBell = true,
    skipDead = true,
    showButton = true,
    buttonPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -160 },
    framePos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 },
}

local ADDON_PREFIX = "MobSniper"
local SOUND_BELL_ID = (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081 -- Soft smooth whisper chime
local ALERT_COOLDOWN = 45
local ANNOUNCE_COOLDOWN = 120
local MAX_MACRO_LEN = 255

local watchLookup = {}
local alertedGUIDs = {}
local announcedGUIDs = {}
local pendingMacroUpdate = false
local pendingClickRegUpdate = false
local scanTicker = nil

NS.currentNearbyMob = nil   -- mob currently visible alive on a nameplate/target/group target
NS.lastSpottedMob = nil     -- { name = string, time = number, source = string }

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff88[MobSniper]|r " .. tostring(msg))
end
NS.Print = Print

local function SafeSendChat(msg, channel)
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
        pcall(C_ChatInfo.SendChatMessage, msg, channel)
    elseif SendChatMessage then
        pcall(SendChatMessage, msg, channel)
    end
end

local function SafeSendAddonMsg(payload, channel)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        pcall(C_ChatInfo.SendAddonMessage, ADDON_PREFIX, payload, channel)
    end
end

local function PlayBell()
    pcall(PlaySound, SOUND_BELL_ID, "SFX")
end

local function InitDB()
    if type(MobSniperDB) ~= "table" then
        MobSniperDB = {}
    end
    for k, v in pairs(DEFAULTS) do
        if MobSniperDB[k] == nil then
            if type(v) == "table" then
                local copy = {}
                for tk, tv in pairs(v) do copy[tk] = tv end
                MobSniperDB[k] = copy
            else
                MobSniperDB[k] = v
            end
        end
    end
    -- Migrate v1 installs where partyPing defaulted to false
    if (MobSniperDB.dbVersion or 1) < 2 then
        MobSniperDB.partyPing = true
        MobSniperDB.partyBell = true
        MobSniperDB.dbVersion = 2
    end
end

local function RebuildLookup()
    wipe(watchLookup)
    for _, name in ipairs(MobSniperDB.watchList) do
        watchLookup[string.lower(name)] = name
    end
end

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end

local function SafeBool(v, defaultIfSecret)
    if IsSecret(v) then
        return defaultIfSecret
    end
    return v and true or false
end

local function SafeString(v)
    if IsSecret(v) or type(v) ~= "string" then
        return nil
    end
    return v
end

local function SafeUnitExists(unit)
    if not unit or IsSecret(unit) then return false end
    return SafeBool(UnitExists(unit), false)
end
NS.SafeUnitExists = SafeUnitExists

function NS.IsWatchedMob(name)
    name = SafeString(name)
    if not name or name == "" then return false end
    local ok, lower = pcall(string.lower, name)
    if not ok or not lower then return false end
    return watchLookup[lower] ~= nil
end

function NS.GetWatchList()
    return MobSniperDB.watchList
end

function NS.BuildMacroText()
    local list = MobSniperDB.watchList
    if not list or #list == 0 then
        return ""
    end

    local skipDead = MobSniperDB.skipDead
    local suffix = ""
    if skipDead then
        suffix = "\n/cleartarget [dead]"
    end
    if MobSniperDB.autoSkull or MobSniperDB.partyPing then
        suffix = suffix .. (skipDead and "\n/stopmacro [noexists]" or "\n/stopmacro [noexists][dead]")
        -- Put Skull FIRST so a "Can't ping this." never blocks Skull marking
        if MobSniperDB.autoSkull then
            suffix = suffix .. "\n/tm 8"
        end
        if MobSniperDB.partyPing then
            suffix = suffix .. "\n/ping [@target] warning"
        end
    end

    -- Prioritize whatever was spotted first (if still in Watch List), then follow Watch List order
    local ordered = {}
    local spotted = NS.currentNearbyMob or (NS.lastSpottedMob and NS.lastSpottedMob.name)
    local spottedLower = (spotted and NS.IsWatchedMob(spotted)) and string.lower(spotted) or nil
    if spottedLower then
        ordered[#ordered + 1] = watchLookup[spottedLower]
    end
    for _, mobName in ipairs(list) do
        if not spottedLower or string.lower(mobName) ~= spottedLower then
            ordered[#ordered + 1] = mobName
        end
    end

    local lines = { "/cleartarget" }
    local totalLen = #lines[1]
    local budget = MAX_MACRO_LEN - #suffix

    for i, mobName in ipairs(ordered) do
        local cmd
        if i == 1 then
            cmd = "/tar " .. mobName
        elseif skipDead then
            cmd = "/tar [noexists][dead] " .. mobName
        else
            cmd = "/tar [noexists] " .. mobName
        end

        if totalLen + 1 + #cmd > budget then
            break
        end
        lines[#lines + 1] = cmd
        totalLen = totalLen + 1 + #cmd
    end

    return table.concat(lines, "\n") .. suffix
end

-- Creates or updates a real Blizzard /macro that clicks MobSniperTargetBtn and fires /ping
-- (Blizzard allows /ping in player macros without ADDON_ACTION_FORBIDDEN)
function NS.CreateOrPickupPingMacro()
    if InCombatLockdown() then
        Print("Leave combat first to create the Ping macro.")
        return
    end
    local macroName = "MobSniper"
    local macroBody = "/click MobSniperTargetBtn\n/stopmacro [noexists][dead]\n/ping [@target] warning"
    local idx = GetMacroIndexByName(macroName)
    if idx and idx > 0 then
        EditMacro(idx, macroName, 132222, macroBody)
    else
        local numGlobal = GetNumMacros()
        if numGlobal and numGlobal >= 120 then
            Print("Your General Macros tab is full. Free 1 slot and try again.")
            return
        end
        CreateMacro(macroName, 132222, macroBody, false)
    end
    PickupMacro(macroName)
    Print("Picked up |cffffd100MobSniper|r macro — drop it on your action bar for 1-key Target + Skull + Party Ping!")
end

function NS.UpdateSecureButton()
    local btn = NS.targetBtn
    if not btn then return end

    if InCombatLockdown() then
        pendingMacroUpdate = true
        return
    end

    pendingMacroUpdate = false
    local macroText = NS.BuildMacroText()
    btn:SetAttribute("useOnKeyDown", false)
    btn:SetAttribute("type1", "macro")
    btn:SetAttribute("macrotext1", macroText)
    btn:SetAttribute("type2", "macro")
    btn:SetAttribute("macrotext2", "/ms")

    if NS.UpdateButtonVisuals then
        NS.UpdateButtonVisuals()
    end
end

function NS.UpdateButtonClickRegistration()
    local btn = NS.targetBtn
    if not btn then return end
    if InCombatLockdown() then
        pendingClickRegUpdate = true
        return
    end
    pendingClickRegUpdate = false
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
end

local function NotifyWatchListChanged()
    if NS.lastSpottedMob and not NS.IsWatchedMob(NS.lastSpottedMob.name) then
        NS.lastSpottedMob = nil
    end
    if NS.currentNearbyMob and not NS.IsWatchedMob(NS.currentNearbyMob) then
        NS.currentNearbyMob = nil
    end
    NS.UpdateSecureButton()
    if NS.RefreshWatchListUI then NS.RefreshWatchListUI() end
    if NS.RefreshResultCheckboxes then NS.RefreshResultCheckboxes() end
end

function NS.AddMob(name, silent)
    if type(name) ~= "string" then return false end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then return false end

    local lower = string.lower(name)
    if watchLookup[lower] then
        return false
    end

    table.insert(MobSniperDB.watchList, name)
    watchLookup[lower] = name
    NotifyWatchListChanged()
    if not silent then
        Print("Added: |cffffd100" .. name .. "|r")
    end
    return true
end

function NS.ToggleMob(name)
    if NS.IsWatchedMob(name) then
        NS.RemoveMob(name)
        return false
    else
        NS.AddMob(name, true)
        return true
    end
end

function NS.AddMobs(mobs, replaceExisting)
    if type(mobs) ~= "table" or #mobs == 0 then return 0 end
    if replaceExisting then
        wipe(MobSniperDB.watchList)
        wipe(watchLookup)
    end
    local added = 0
    for _, name in ipairs(mobs) do
        if type(name) == "string" then
            name = name:match("^%s*(.-)%s*$")
            local lower = string.lower(name)
            if name ~= "" and not watchLookup[lower] then
                table.insert(MobSniperDB.watchList, name)
                watchLookup[lower] = name
                added = added + 1
            end
        end
    end
    NotifyWatchListChanged()
    return added
end

function NS.RemoveMob(name)
    if type(name) ~= "string" then return end
    local lower = string.lower(name)
    for i = #MobSniperDB.watchList, 1, -1 do
        if string.lower(MobSniperDB.watchList[i]) == lower then
            table.remove(MobSniperDB.watchList, i)
            break
        end
    end
    RebuildLookup()
    NotifyWatchListChanged()
end

function NS.MoveMob(index, delta)
    local list = MobSniperDB.watchList
    local newIndex = index + delta
    if index < 1 or index > #list or newIndex < 1 or newIndex > #list then
        return
    end
    list[index], list[newIndex] = list[newIndex], list[index]
    NotifyWatchListChanged()
end

function NS.ClearWatchList()
    wipe(MobSniperDB.watchList)
    wipe(watchLookup)
    wipe(alertedGUIDs)
    wipe(announcedGUIDs)
    NS.currentNearbyMob = nil
    NS.lastSpottedMob = nil
    NotifyWatchListChanged()
    Print("Watch list cleared.")
end

--------------------------------------------------------------------------------
-- Favorite Searches & Saved Target Watch Lists
--------------------------------------------------------------------------------
function NS.GetFavoriteSearches()
    return MobSniperDB.favoriteSearches
end

function NS.IsFavoriteSearch(query, mode)
    query = (query or ""):match("^%s*(.-)%s*$")
    mode = mode or "ALL"
    if query == "" then return false end
    local qLower = string.lower(query)
    for _, fav in ipairs(MobSniperDB.favoriteSearches) do
        if string.lower(fav.query or "") == qLower and (fav.mode or "ALL") == mode then
            return true
        end
    end
    return false
end

function NS.ToggleFavoriteSearch(query, mode)
    query = (query or ""):match("^%s*(.-)%s*$")
    mode = mode or "ALL"
    if query == "" then
        Print("Type a search term first to favorite it.")
        return false
    end
    local qLower = string.lower(query)
    for i, fav in ipairs(MobSniperDB.favoriteSearches) do
        if string.lower(fav.query or "") == qLower and (fav.mode or "ALL") == mode then
            table.remove(MobSniperDB.favoriteSearches, i)
            Print("Removed favorite search: |cffffd100" .. query .. "|r")
            return false
        end
    end
    table.insert(MobSniperDB.favoriteSearches, 1, { query = query, mode = mode })
    Print("Saved favorite search: |cffffd100" .. query .. "|r")
    return true
end

function NS.RemoveFavoriteSearch(idx)
    if MobSniperDB.favoriteSearches[idx] then
        table.remove(MobSniperDB.favoriteSearches, idx)
    end
end

function NS.GetSavedLists()
    return MobSniperDB.savedLists
end

function NS.SaveWatchListPreset(name)
    name = (name or ""):match("^%s*(.-)%s*$")
    if name == "" then return false end
    if #MobSniperDB.watchList == 0 then
        Print("Your Watch List is empty — add at least one mob before saving.")
        return false
    end

    local copy = {}
    for _, m in ipairs(MobSniperDB.watchList) do
        copy[#copy + 1] = m
    end

    local lower = string.lower(name)
    for _, preset in ipairs(MobSniperDB.savedLists) do
        if string.lower(preset.name or "") == lower then
            preset.name = name
            preset.mobs = copy
            Print("Updated saved list: |cffffd100" .. name .. "|r (" .. #copy .. " mobs)")
            return true
        end
    end

    table.insert(MobSniperDB.savedLists, 1, { name = name, mobs = copy })
    Print("Saved Watch List: |cffffd100" .. name .. "|r (" .. #copy .. " mobs)")
    return true
end

function NS.LoadWatchListPreset(idx, append)
    local preset = MobSniperDB.savedLists[idx]
    if not preset or type(preset.mobs) ~= "table" then return end
    local added = NS.AddMobs(preset.mobs, not append)
    if append then
        Print("Added " .. added .. " mob(s) from |cffffd100" .. preset.name .. "|r.")
    else
        Print("Loaded Watch List: |cffffd100" .. preset.name .. "|r (" .. #preset.mobs .. " mobs).")
    end
end

function NS.DeleteWatchListPreset(idx)
    local preset = MobSniperDB.savedLists[idx]
    if preset then
        local n = preset.name or "List"
        table.remove(MobSniperDB.savedLists, idx)
        Print("Deleted saved list: |cffffd100" .. n .. "|r")
    end
end

local function ExtractNPCIDFromGUID(guid)
    guid = SafeString(guid)
    if not guid then return nil end
    local unitType, _, _, _, _, npcID = strsplit("-", guid)
    if (unitType == "Creature" or unitType == "Vehicle") and npcID then
        return tonumber(npcID)
    end
    return nil
end

local function GetBestUnitName(unit)
    if not SafeUnitExists(unit) then return nil end
    local name = SafeString(UnitName(unit))
    if not name or name == "" then return nil end
    if SafeBool(UnitIsPlayer(unit), false) and UnitPVPName then
        local pvpName = SafeString(UnitPVPName(unit))
        if pvpName and #pvpName > #name then
            -- WoW: Forever First + Last name (e.g. "Kimej La" when UnitName is "Kimej")
            if string.sub(pvpName, 1, #name + 1) == (name .. " ") then
                return pvpName
            end
        end
    end
    return name
end
NS.GetBestUnitName = GetBestUnitName

local function CheckUnit(unit)
    if not MobSniperDB or #MobSniperDB.watchList == 0 then return nil end
    if not SafeUnitExists(unit) then return nil end
    if SafeBool(UnitIsDead(unit), true) or SafeBool(UnitIsUnit(unit, "player"), true) then return nil end

    local fullName = GetBestUnitName(unit)
    local shortName = SafeString(UnitName(unit))
    local matchedName
    if fullName and NS.IsWatchedMob(fullName) then
        matchedName = fullName
    elseif shortName and NS.IsWatchedMob(shortName) then
        matchedName = fullName or shortName
    else
        return nil
    end
    local name = matchedName

    local guid = SafeString(UnitGUID(unit)) or name
    local npcID = ExtractNPCIDFromGUID(guid) or (NS.DB and NS.DB.GetMobNPCID(name))
    local now = GetTime()

    local prevSpotted = NS.lastSpottedMob and NS.lastSpottedMob.name
    NS.lastSpottedMob = { name = name, time = now, npcID = npcID, unit = unit }
    if prevSpotted ~= name then
        NS.UpdateSecureButton()
    end

    -- Local alert (single bell + button flash + on-screen banner) with per-mob cooldown
    -- Note: SetRaidTarget and /ping are protected hardware-event actions in WoW: Forever,
    -- so Skull marking runs inside the secure click macro (/tm 8) and /ping runs via the player macro.
    if not alertedGUIDs[guid] or (now - alertedGUIDs[guid]) > ALERT_COOLDOWN then
        alertedGUIDs[guid] = now
        if MobSniperDB.soundAlert then
            PlayBell()
        end
        if NS.FlashTargetButton then
            NS.FlashTargetButton(name, npcID, unit)
        end
        if NS.ShowAlertBanner then
            NS.ShowAlertBanner(name, npcID, unit)
        end
        -- Ring a single bell for all party/raid members who also have MobSniper
        if MobSniperDB.partyBell and IsInGroup() then
            local channel = IsInRaid() and "RAID" or "PARTY"
            SafeSendAddonMsg("MARK|" .. name .. "|" .. guid, channel)
        end
    end

    -- Optional party callout with per-mob anti-spam cooldown
    if MobSniperDB.partyAnnounce and IsInGroup() then
        if not announcedGUIDs[guid] or (now - announcedGUIDs[guid]) > ANNOUNCE_COOLDOWN then
            announcedGUIDs[guid] = now
            local channel = IsInRaid() and "RAID" or "PARTY"
            SafeSendChat("Found " .. name .. "!", channel)
        end
    end

    return name
end

-- Periodically scans all visible nameplates, mouseover, target, focus, and group targets
function NS.ScanNearbyUnits()
    if not MobSniperDB or not MobSniperDB.autoScan then return end
    if #MobSniperDB.watchList == 0 then
        if NS.currentNearbyMob ~= nil then
            NS.currentNearbyMob = nil
            if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
        end
        return
    end

    local foundName = CheckUnit("target")
        or CheckUnit("mouseover")
        or CheckUnit("focus")

    if C_NamePlate and C_NamePlate.GetNamePlates then
        local plates = C_NamePlate.GetNamePlates()
        if plates then
            for i = 1, #plates do
                local unitToken = SafeString(plates[i].namePlateUnitToken)
                if unitToken then
                    local n = CheckUnit(unitToken)
                    if n and not foundName then foundName = n end
                end
            end
        end
    else
        for i = 1, 40 do
            local unit = "nameplate" .. i
            if SafeUnitExists(unit) then
                local n = CheckUnit(unit)
                if n and not foundName then foundName = n end
            end
        end
    end

    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            local n = CheckUnit("raid" .. i .. "target")
            if n and not foundName then foundName = n end
        end
    elseif IsInGroup() then
        for i = 1, 4 do
            local n = CheckUnit("party" .. i .. "target")
            if n and not foundName then foundName = n end
        end
    end

    if NS.currentNearbyMob ~= foundName then
        NS.currentNearbyMob = foundName
        NS.UpdateSecureButton()
    end
end

function NS.RestartScanner()
    if scanTicker then
        scanTicker:Cancel()
        scanTicker = nil
    end
    if MobSniperDB.autoScan and C_Timer and C_Timer.NewTicker then
        local interval = tonumber(MobSniperDB.scanInterval) or 0.5
        if interval < 0.2 then interval = 0.2 end
        scanTicker = C_Timer.NewTicker(interval, NS.ScanNearbyUnits)
    end
end

-- Event driver
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
eventFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("CVAR_UPDATE")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")

eventFrame:SetScript("OnEvent", function(self, event, arg1, arg2, arg3, arg4)
    if event == "ADDON_LOADED" and arg1 == addonName then
        InitDB()
        RebuildLookup()
        if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
            pcall(C_ChatInfo.RegisterAddonMessagePrefix, ADDON_PREFIX)
        end
    elseif event == "CHAT_MSG_ADDON" and arg1 == ADDON_PREFIX then
        local msg = SafeString(arg2)
        local sender = SafeString(arg4)
        local myName = SafeString(UnitName("player"))
        local shortSender = sender and sender:match("^([^%-]+)") or sender
        if not msg or (myName and shortSender == myName) then return end
        local kind, mobName, guid = strsplit("|", msg or "")
        if kind == "MARK" and mobName and mobName ~= "" then
            local key = guid or mobName
            local now = GetTime()
            if not alertedGUIDs[key] or (now - alertedGUIDs[key]) > ALERT_COOLDOWN then
                alertedGUIDs[key] = now
                local npcID = ExtractNPCIDFromGUID(guid) or (NS.DB and NS.DB.GetMobNPCID(mobName))
                NS.lastSpottedMob = { name = mobName, time = now, source = shortSender, npcID = npcID }
                if MobSniperDB.soundAlert then
                    PlayBell()
                end
                if NS.FlashTargetButton then
                    NS.FlashTargetButton(mobName, npcID, nil)
                end
                if NS.ShowAlertBanner then
                    NS.ShowAlertBanner(mobName .. " (" .. (shortSender or "Party") .. ")", npcID, nil)
                end
            end
        end
    elseif event == "PLAYER_LOGIN" then
        if NS.CreateUI then
            NS.CreateUI()
        end
        NS.UpdateButtonClickRegistration()
        NS.UpdateSecureButton()
        NS.RestartScanner()
        local qStatus = NS.DB.HasQuestie() and "|cff00ff00Questie DB linked|r" or "|cffffaa00Quest Log + Manual mode|r"
        Print("Loaded for WoW: Forever (" .. qStatus .. "). Type |cffffd100/mobsniper|r or |cffffd100/ms|r to open.")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingMacroUpdate then
            NS.UpdateSecureButton()
        end
        if pendingClickRegUpdate then
            NS.UpdateButtonClickRegistration()
        end
    elseif event == "PLAYER_TARGET_CHANGED" then
        local n = CheckUnit("target")
        if n then
            NS.currentNearbyMob = n
            if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
        end
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        local n = CheckUnit("mouseover")
        if n then
            NS.currentNearbyMob = n
            if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        local n = CheckUnit(arg1)
        if n then
            NS.currentNearbyMob = n
            if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
        end
    elseif event == "QUEST_LOG_UPDATE" then
        if NS.OnQuestLogUpdate then
            NS.OnQuestLogUpdate()
        end
    elseif event == "CVAR_UPDATE" and arg1 == "ActionButtonUseKeyDown" then
        NS.UpdateButtonClickRegistration()
    end
end)

-- Slash commands
SLASH_MOBSNIPER1 = "/mobsniper"
SLASH_MOBSNIPER2 = "/ms"
SlashCmdList["MOBSNIPER"] = function(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, rest = msg:match("^(%S+)%s*(.*)$")
    cmd = cmd and string.lower(cmd) or ""

    if cmd == "" then
        if NS.ToggleMainFrame then NS.ToggleMainFrame() end
    elseif cmd == "add" and rest ~= "" then
        NS.AddMob(rest)
    elseif cmd == "clear" then
        NS.ClearWatchList()
    elseif cmd == "show" then
        MobSniperDB.showButton = true
        if NS.targetBtn then NS.targetBtn:Show() end
    elseif cmd == "hide" then
        MobSniperDB.showButton = false
        if NS.targetBtn then NS.targetBtn:Hide() end
    elseif cmd == "reset" then
        if NS.ResetPositions then NS.ResetPositions() end
    elseif cmd == "debug" then
        local m = NS.targetBtn and NS.targetBtn:GetAttribute("macrotext1") or ""
        Print("partyPing=" .. tostring(MobSniperDB.partyPing) .. ", autoSkull=" .. tostring(MobSniperDB.autoSkull) .. ", len=" .. #m .. "/" .. MAX_MACRO_LEN .. ", /tm=" .. tostring(SLASH_TARGET_MARKER1 ~= nil))
        Print("macrotext1:\n" .. (m ~= "" and m or "<nil>"))
    else
        if NS.OpenWithSearch then
            NS.OpenWithSearch(msg)
        elseif NS.ToggleMainFrame then
            NS.ToggleMainFrame()
        end
    end
end
