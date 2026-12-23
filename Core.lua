local addonName, NS = ...

BINDING_HEADER_MOBSNIPER = "MobSniper"
_G["BINDING_NAME_CLICK MobSniperTargetBtn:LeftButton"] = "Target Watched Mob"

local DEFAULTS = {
    dbVersion = 5,
    watchList = {},       -- ordered array of mob / ground object / location names
    watchedObjects = {},  -- [lowerName] = true for ground objects (excluded from /tar macro)
    watchedTargets = {},  -- [lowerName] = { isObject?, isSpot?, spotKey?, questID?, npcID?, objectID?, objectIDs?, exactObject? }
    watchQuests = {},     -- [lowerName][questID] = title of the quest used to add the target
    npcIDs = {},          -- [lowerName] = npcID persistent cache so 3D portraits load instantly after /reload
    favoriteSearches = {}, -- array of { query = string, mode = string }
    savedLists = {},      -- array of { name = string, mobs = { ... } }
    savedPlayerPresets = {}, -- array of { name = string, rules = { { classes, minLevel, maxLevel, faction }, ... } }
    recentSnipes = {},    -- array of { name, npcID, time, kind, zone, uiMapID, x, y, source, count }
    autoScan = true,      -- periodically scan nameplates, tooltips & group targets
    scanInterval = 0.5,   -- seconds
    showBanner = true,    -- show green on-screen FOUND alert banner when a watched target is spotted
    soundAlert = true,
    autoSkull = true,
    partyAnnounce = true,
    partyPing = true,
    partyBell = true,
    skipDead = true,
    showButton = true,
    showMapPins = true,   -- show Watch List spawn pins & patrol paths on World Map & Minimap
    showSidePanel = true, -- show interactive 3D + Live Zone Map side panel next to MobSniper
    objectRadar = true,   -- detect watched ground objects/caches/herbs via world tooltip & soft-target
    autoPinObjects = true, -- auto-drop native 3D SuperTrack waypoint when a watched ground object is located
    objectGlow = true,    -- enable Blizzard Soft-Target Interact Icon + Outline Mode glow for ground objects
    savedCVars = nil,     -- stores user's previous CVar values for clean restore when objectGlow is toggled off
    buttonPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -160 },
    framePos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 },
}

local OBJECT_GLOW_CVARS = {
    SoftTargetInteract = "3",
    SoftTargetIconGameObject = "1",
    SoftTargetIconInteract = "1",
    Outline = "2",
    graphicsOutlineMode = "2",
}

local MAX_RECENT_SNIPES = 40

-- High-contrast per-mob color palette for Watch List dots, World Map pins, Minimap pins & Patrol routes
local MOB_PALETTE = {
    { 0.18, 0.90, 1.00 }, -- Cyan
    { 1.00, 0.72, 0.16 }, -- Amber
    { 1.00, 0.34, 0.78 }, -- Magenta
    { 0.30, 0.98, 0.45 }, -- Emerald
    { 1.00, 0.42, 0.32 }, -- Coral
    { 0.66, 0.48, 1.00 }, -- Violet
    { 1.00, 0.92, 0.25 }, -- Gold
    { 0.26, 0.76, 1.00 }, -- Sky
    { 0.55, 1.00, 0.72 }, -- Mint
    { 1.00, 0.60, 0.48 }, -- Peach
}
NS.MOB_PALETTE = MOB_PALETTE

function NS.GetMobColor(mobName)
    if type(mobName) ~= "string" or mobName == "" then
        return MOB_PALETTE[1][1], MOB_PALETTE[1][2], MOB_PALETTE[1][3]
    end
    local lower = string.lower(mobName)
    -- Use Watch List position first so watched mobs always get distinct, non-colliding colors
    if MobSniperDB and type(MobSniperDB.watchList) == "table" then
        for i, name in ipairs(MobSniperDB.watchList) do
            if string.lower(name) == lower then
                local c = MOB_PALETTE[((i - 1) % #MOB_PALETTE) + 1]
                return c[1], c[2], c[3]
            end
        end
    end
    -- Stable hash fallback for non-watched mobs
    local h = 0
    for i = 1, #lower do
        h = (h * 31 + string.byte(lower, i)) % 997
    end
    local c = MOB_PALETTE[(h % #MOB_PALETTE) + 1]
    return c[1], c[2], c[3]
end

function NS.GetMobColorHex(mobName)
    local r, g, b = NS.GetMobColor(mobName)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local ADDON_PREFIX = "MobSniper"
local SOUND_BELL_ID = (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081 -- Soft smooth whisper chime
local ALERT_COOLDOWN = 45
local SECRET_ALERT_COOLDOWN = 6
local ANNOUNCE_COOLDOWN = 30
local MAX_MACRO_LEN = 255

local watchLookup = {}
local watchNPCIDLookup = {}
local activeNameplates = {}
local activeSpottedTokens = {}
local alertedGUIDs = {}
local announcedGUIDs = {}
local syncedGUIDs = {}
local alertedObjectSpots = {}
local pendingMacroUpdate = false
local pendingClickRegUpdate = false
local pendingVisibilityUpdate = false
local pendingNameplateBoost = false
local pendingObjectGlowApply = nil
local scanTicker = nil
local pendingCallout
local unreadableCalloutAt

NS.currentNearbyMob = nil   -- mob currently visible alive on a nameplate/target/group target
NS.currentNearbyIsPlayer = false
NS.currentNearbyPlayers = {} -- array of { name = fullName, shortName = shortName } currently visible
NS.lastSpottedMob = nil     -- { name = string, shortName = string, time = number, source = string }

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff00ff88[MobSniper]|r " .. tostring(msg))
end
NS.Print = Print

local function GetGroupChatChannel()
    if not IsInGroup() then return nil end
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        return "INSTANCE_CHAT"
    end
    return IsInRaid() and "RAID" or "PARTY"
end

local function IsChatLocked()
    return C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown()
end

local function SafeSendChat(msg, channel)
    if IsChatLocked() then return false end
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    if not send then return false end
    local ok, result = pcall(send, msg, channel)
    return ok and result ~= false
end

local function OpenCalloutDraft(msg, channel)
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    local getActive = (ChatFrameUtil and ChatFrameUtil.GetActiveWindow) or ChatEdit_GetActiveWindow
    if not open or (getActive and getActive()) then return false end
    local slash = _G["SLASH_" .. channel .. "1"]
        or (channel == "INSTANCE_CHAT" and "/i" or channel == "RAID" and "/raid" or "/party")
    return pcall(open, slash .. " " .. msg)
end

local function SafeSendAddonMsg(payload, channel)
    if C_ChatInfo and C_ChatInfo.SendAddonMessage and not IsChatLocked() then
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
    if (MobSniperDB.dbVersion or 2) < 3 then
        if MobSniperDB.showMapPins == nil then MobSniperDB.showMapPins = true end
        if MobSniperDB.showSidePanel == nil then MobSniperDB.showSidePanel = true end
        if type(MobSniperDB.recentSnipes) ~= "table" then MobSniperDB.recentSnipes = {} end
        MobSniperDB.dbVersion = 3
    end
    if (MobSniperDB.dbVersion or 3) < 4 then
        if type(MobSniperDB.watchedObjects) ~= "table" then MobSniperDB.watchedObjects = {} end
        if MobSniperDB.objectRadar == nil then MobSniperDB.objectRadar = true end
        if MobSniperDB.autoPinObjects == nil then MobSniperDB.autoPinObjects = true end
        if MobSniperDB.objectGlow == nil then MobSniperDB.objectGlow = true end
        MobSniperDB.dbVersion = 4
    end
    if (MobSniperDB.dbVersion or 4) < 5 then
        MobSniperDB.partyAnnounce = true
        MobSniperDB.dbVersion = 5
    end
    if type(MobSniperDB.npcIDs) ~= "table" then
        MobSniperDB.npcIDs = {}
    end
    if type(MobSniperDB.watchQuests) ~= "table" then MobSniperDB.watchQuests = {} end
    if type(MobSniperDB.savedPlayerPresets) ~= "table" then MobSniperDB.savedPlayerPresets = {} end
    if type(MobSniperDB.playerFilter) ~= "table" then
        MobSniperDB.playerFilter = { enabled = false, classes = {}, minLevel = 1, maxLevel = 60, faction = "ALL", rules = {} }
    else
        if type(MobSniperDB.playerFilter.classes) ~= "table" then MobSniperDB.playerFilter.classes = {} end
        if type(MobSniperDB.playerFilter.minLevel) ~= "number" then MobSniperDB.playerFilter.minLevel = 1 end
        if type(MobSniperDB.playerFilter.maxLevel) ~= "number" then MobSniperDB.playerFilter.maxLevel = 60 end
        if type(MobSniperDB.playerFilter.faction) ~= "string" then MobSniperDB.playerFilter.faction = "ALL" end
        if type(MobSniperDB.playerFilter.rules) ~= "table" then MobSniperDB.playerFilter.rules = {} end
    end
    if MobSniperDB.showBanner == nil then
        MobSniperDB.showBanner = true
    end
end

local function SafeGetCVar(name)
    if C_CVar and C_CVar.GetCVar then
        local ok, v = pcall(C_CVar.GetCVar, name)
        if ok then return v end
    elseif GetCVar then
        local ok, v = pcall(GetCVar, name)
        if ok then return v end
    end
    return nil
end

local function SafeSetCVar(name, val)
    if C_CVar and C_CVar.SetCVar then
        pcall(C_CVar.SetCVar, name, tostring(val))
    elseif SetCVar then
        pcall(SetCVar, name, tostring(val))
    end
end

function NS.ApplyObjectGlowCVars(enable, silent)
    if not MobSniperDB then return end
    if InCombatLockdown and InCombatLockdown() then
        pendingObjectGlowApply = enable and true or false
        if not silent then
            Print("Object Glow change queued — will apply as soon as you leave combat.")
        end
        return
    end
    pendingObjectGlowApply = nil
    if enable then
        if type(MobSniperDB.savedCVars) ~= "table" then
            local saved = {}
            for k in pairs(OBJECT_GLOW_CVARS) do
                local prev = SafeGetCVar(k)
                if prev ~= nil then
                    saved[k] = prev
                end
            end
            MobSniperDB.savedCVars = saved
        end
        for k, v in pairs(OBJECT_GLOW_CVARS) do
            SafeSetCVar(k, v)
        end
        if not silent then
            Print("Object Glow |cff22ff77ON|r (Soft-Target interact icon + Outline Mode enabled for caches & ground objects).")
        end
    else
        if type(MobSniperDB.savedCVars) == "table" then
            for k, prev in pairs(MobSniperDB.savedCVars) do
                SafeSetCVar(k, prev)
            end
            MobSniperDB.savedCVars = nil
        end
        if not silent then
            Print("Object Glow |cffaaaaaaOFF|r (restored your previous Outline & Soft-Target settings).")
        end
    end
end

function NS.GetWatchedTargetMeta(name)
    if type(name) ~= "string" or name == "" then return nil end
    if not MobSniperDB or type(MobSniperDB.watchedTargets) ~= "table" then return nil end
    return MobSniperDB.watchedTargets[string.lower(name)]
end

function NS.IsLocationSpot(name)
    if type(name) ~= "string" or name == "" then return false end
    local lower = string.lower(name)
    if MobSniperDB and type(MobSniperDB.watchedTargets) == "table" then
        local meta = MobSniperDB.watchedTargets[lower]
        if meta and meta.isSpot then return true end
    end
    if NS.DB and NS.DB.IsKnownSpotName and NS.DB.IsKnownSpotName(name) then
        return true
    end
    return false
end

function NS.IsObjectTarget(name)
    if type(name) ~= "string" or name == "" then return false end
    if NS.IsLocationSpot(name) then return false end
    local lower = string.lower(name)
    if MobSniperDB and type(MobSniperDB.watchedTargets) == "table" then
        local meta = MobSniperDB.watchedTargets[lower]
        if meta then
            if meta.isObject == true then return true end
            if meta.isObject == false then return false end
        end
    end
    if MobSniperDB and type(MobSniperDB.watchedObjects) == "table" and MobSniperDB.watchedObjects[lower] then
        return true
    end
    if NS.DB and NS.DB.IsKnownObjectName and NS.DB.IsKnownObjectName(name) then
        return true
    end
    return false
end

local function IndexMobNPCIDs(name, lower)
    if type(name) ~= "string" or name == "" then return end
    if NS.IsObjectTarget(name) or NS.IsLocationSpot(name) then return end
    lower = lower or string.lower(name)
    local meta = MobSniperDB and type(MobSniperDB.watchedTargets) == "table" and MobSniperDB.watchedTargets[lower]
    if meta and type(meta.npcID) == "number" and meta.npcID > 0 then
        watchNPCIDLookup[meta.npcID] = name
    end
    if MobSniperDB and type(MobSniperDB.npcIDs) == "table" then
        local savedID = MobSniperDB.npcIDs[lower]
        if type(savedID) == "number" and savedID > 0 then
            watchNPCIDLookup[savedID] = name
        end
    end
    if NS.DB and NS.DB.GetMobNPCIDs then
        local ids = NS.DB.GetMobNPCIDs(name)
        if type(ids) == "table" then
            for _, id in ipairs(ids) do
                if type(id) == "number" and id > 0 then
                    watchNPCIDLookup[id] = name
                end
            end
        end
    elseif NS.DB and NS.DB.GetMobNPCID then
        local id = NS.DB.GetMobNPCID(name)
        if type(id) == "number" and id > 0 then
            watchNPCIDLookup[id] = name
        end
    end
end

local function RebuildLookup()
    wipe(watchLookup)
    wipe(watchNPCIDLookup)
    for _, name in ipairs(MobSniperDB.watchList) do
        local lower = string.lower(name)
        watchLookup[lower] = name
        IndexMobNPCIDs(name, lower)
    end
end

local function IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v)
end
NS.IsSecret = IsSecret

local function IsUnitIdentitySecret(unit)
    if not unit or IsSecret(unit) or type(unit) ~= "string" or unit == "" then
        return true
    end
    if C_Secrets and C_Secrets.ShouldUnitIdentityBeSecret then
        local ok, hidden = pcall(C_Secrets.ShouldUnitIdentityBeSecret, unit)
        if not ok or IsSecret(hidden) or hidden == true then
            return true
        end
    end
    return false
end
NS.IsUnitIdentitySecret = IsUnitIdentitySecret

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

local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_DISPLAY = {
    WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue",
    PRIEST = "Priest", SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid",
}
local CLASS_HEX = {
    WARRIOR = "|cffc79c6e", PALADIN = "|cfff58cba", HUNTER = "|cffabd473", ROGUE = "|cfffff569",
    PRIEST = "|cffffffff", SHAMAN = "|cff0070de", MAGE = "|cff69ccf0", WARLOCK = "|cff9482c9", DRUID = "|cffff7d0a",
}

function NS.GetPlayerFilter()
    if not MobSniperDB then return nil end
    if type(MobSniperDB.savedPlayerPresets) ~= "table" then MobSniperDB.savedPlayerPresets = {} end
    if type(MobSniperDB.playerFilter) ~= "table" then
        MobSniperDB.playerFilter = { enabled = false, classes = {}, minLevel = 1, maxLevel = 60, faction = "ALL", rules = {} }
    end
    if type(MobSniperDB.playerFilter.classes) ~= "table" then MobSniperDB.playerFilter.classes = {} end
    if type(MobSniperDB.playerFilter.rules) ~= "table" then MobSniperDB.playerFilter.rules = {} end
    return MobSniperDB.playerFilter
end

local function HasAnyClass(classes)
    if type(classes) ~= "table" then return false end
    for _, v in pairs(classes) do
        if v then return true end
    end
    return false
end

function NS.FormatPlayerRule(rule)
    if type(rule) ~= "table" or type(rule.classes) ~= "table" then return "" end
    local picked = {}
    for _, c in ipairs(CLASS_ORDER) do
        if rule.classes[c] then picked[#picked + 1] = CLASS_DISPLAY[c] or c end
    end
    if #picked == 0 then return "No classes" end
    local clsStr = #picked <= 2 and table.concat(picked, ", ") or (#picked == #CLASS_ORDER and "All Classes" or (#picked .. " classes"))
    local minL = math.max(1, math.min(60, math.floor(tonumber(rule.minLevel) or 1)))
    local maxL = math.max(minL, math.min(60, math.floor(tonumber(rule.maxLevel) or 60)))
    local lvlStr = (minL == 1 and maxL == 60) and "Any Lv"
        or (maxL == 60 and ("Lv " .. minL .. "+"))
        or (minL == maxL and ("Lv " .. minL))
        or ("Lv " .. minL .. "-" .. maxL)
    local facStr = rule.faction == "FRIENDLY" and ", Friendly" or (rule.faction == "ENEMY" and ", Enemy" or "")
    return clsStr .. " (" .. lvlStr .. facStr .. ")"
end

function NS.GetActivePlayerRules()
    local pf = NS.GetPlayerFilter()
    if not pf then return {} end
    local out = {}
    for i, r in ipairs(pf.rules) do
        if HasAnyClass(r.classes) then
            out[#out + 1] = { rule = r, savedIdx = i }
        end
    end
    if HasAnyClass(pf.classes) then
        out[#out + 1] = { rule = pf, savedIdx = nil }
    end
    return out
end

function NS.AddPlayerFilterRule()
    local pf = NS.GetPlayerFilter()
    if not pf or not HasAnyClass(pf.classes) then
        Print("Select at least one class first before adding a combo.")
        return false
    end
    local copyClasses = {}
    for k, v in pairs(pf.classes) do
        if v then copyClasses[k] = true end
    end
    local minL = math.max(1, math.min(60, math.floor(tonumber(pf.minLevel) or 1)))
    local maxL = math.max(minL, math.min(60, math.floor(tonumber(pf.maxLevel) or 60)))
    local newRule = {
        classes = copyClasses,
        minLevel = minL,
        maxLevel = maxL,
        faction = pf.faction or "ALL",
    }
    table.insert(pf.rules, newRule)
    pf.enabled = true
    wipe(pf.classes)
    NS.NotifyPlayerFilterChanged()
    Print("Added combo: |cff69ccf0" .. NS.FormatPlayerRule(newRule) .. "|r")
    return true
end

function NS.RemovePlayerFilterRule(idx)
    local pf = NS.GetPlayerFilter()
    if not pf or not idx or not pf.rules[idx] then return end
    table.remove(pf.rules, idx)
    NS.NotifyPlayerFilterChanged()
end

function NS.GetSavedPlayerPresets()
    if not MobSniperDB then return {} end
    if type(MobSniperDB.savedPlayerPresets) ~= "table" then MobSniperDB.savedPlayerPresets = {} end
    return MobSniperDB.savedPlayerPresets
end

function NS.SavePlayerFilterPreset(name)
    if type(name) ~= "string" then return false end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then return false end
    local active = NS.GetActivePlayerRules()
    if #active == 0 then
        Print("Select at least one class or combo before saving a Player Radar preset.")
        return false
    end
    local rulesCopy = {}
    for _, entry in ipairs(active) do
        local clsCopy = {}
        for k, v in pairs(entry.rule.classes or {}) do
            if v then clsCopy[k] = true end
        end
        rulesCopy[#rulesCopy + 1] = {
            classes = clsCopy,
            minLevel = math.max(1, math.min(60, math.floor(tonumber(entry.rule.minLevel) or 1))),
            maxLevel = math.max(1, math.min(60, math.floor(tonumber(entry.rule.maxLevel) or 60))),
            faction = entry.rule.faction or "ALL",
        }
    end
    local presets = NS.GetSavedPlayerPresets()
    local lower = string.lower(name)
    for _, p in ipairs(presets) do
        if p.name and string.lower(p.name) == lower then
            p.rules = rulesCopy
            Print("Updated Player Radar preset: |cff69ccf0" .. name .. "|r (" .. #rulesCopy .. " combo" .. (#rulesCopy == 1 and "" or "s") .. ")")
            return true
        end
    end
    table.insert(presets, 1, { name = name, rules = rulesCopy })
    Print("Saved Player Radar preset: |cff69ccf0" .. name .. "|r (" .. #rulesCopy .. " combo" .. (#rulesCopy == 1 and "" or "s") .. ")")
    return true
end

function NS.LoadPlayerFilterPreset(idx, merge)
    local presets = NS.GetSavedPlayerPresets()
    local preset = presets[idx]
    if not preset or type(preset.rules) ~= "table" then return false end
    local pf = NS.GetPlayerFilter()
    if not pf then return false end
    if not merge then
        wipe(pf.rules)
        wipe(pf.classes)
    end
    for _, r in ipairs(preset.rules) do
        local clsCopy = {}
        for k, v in pairs(r.classes or {}) do
            if v then clsCopy[k] = true end
        end
        table.insert(pf.rules, {
            classes = clsCopy,
            minLevel = tonumber(r.minLevel) or 1,
            maxLevel = tonumber(r.maxLevel) or 60,
            faction = r.faction or "ALL",
        })
    end
    pf.enabled = true
    NS.NotifyPlayerFilterChanged()
    Print((merge and "Merged" or "Loaded") .. " Player Radar preset: |cff69ccf0" .. (preset.name or "Preset") .. "|r")
    return true
end

function NS.DeletePlayerFilterPreset(idx)
    local presets = NS.GetSavedPlayerPresets()
    if presets[idx] then
        local name = presets[idx].name or "Preset"
        table.remove(presets, idx)
        Print("Deleted Player Radar preset: " .. name)
    end
end

function NS.IsPlayerFilterActive()
    local pf = NS.GetPlayerFilter()
    if not pf or not pf.enabled then return false end
    return #NS.GetActivePlayerRules() > 0
end

function NS.GetPlayerFilterSummary()
    local active = NS.GetActivePlayerRules()
    if #active == 0 then return "No classes selected" end
    if #active == 1 then return NS.FormatPlayerRule(active[1].rule) end
    return string.format("%d combos (%s + %d more)", #active, NS.FormatPlayerRule(active[1].rule), #active - 1)
end

function NS.HasTargetableWatchedMob()
    if not MobSniperDB or type(MobSniperDB.watchList) ~= "table" then return false end
    for _, m in ipairs(MobSniperDB.watchList) do
        if not NS.IsObjectTarget(m) and not NS.IsLocationSpot(m) then
            return true
        end
    end
    return false
end

function NS.BoostNameplateDistance()
    if InCombatLockdown and InCombatLockdown() then
        pendingNameplateBoost = true
        return
    end
    pendingNameplateBoost = false
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    local setCVar = (C_CVar and C_CVar.SetCVar) or SetCVar
    if not getCVar or not setCVar then return end
    -- WoW: Forever caps nameplateMaxDistance at 45; values above 45 actually shorten plate range.
    local cur = tonumber(getCVar("nameplateMaxDistance")) or 0
    if cur ~= 45 then
        pcall(setCVar, "nameplateMaxDistance", "45")
    end
end

function NS.GetMobNameplateWarning()
    if not MobSniperDB or not MobSniperDB.autoScan or not NS.HasTargetableWatchedMob() then
        return nil
    end
    local showEnemies = SafeGetCVar("nameplateShowEnemies")
    if showEnemies ~= nil and tostring(showEnemies) == "0" then
        return "Enemy Nameplates are OFF — press V (or run /ms plates) for hands-free mob alerts.", "enemies"
    end
    local showAll = SafeGetCVar("nameplateShowAll")
    if showAll ~= nil and tostring(showAll) == "0" then
        return "Always Show Nameplates is OFF — out-of-combat mobs won't auto-alert until hovered (run /ms plates).", "all"
    end
    local showMinus = SafeGetCVar("nameplateShowEnemyMinus")
    if showMinus ~= nil and tostring(showMinus) == "0" then
        return "Minor Enemy Nameplates are OFF — some minor mobs won't auto-alert until hovered (run /ms plates).", "minus"
    end
    return nil
end

local lastMobPlateWarnAt = 0
local lastMobPlateWarnKind = nil
local function WarnMobNameplatesIfNeeded()
    local msg, kind = NS.GetMobNameplateWarning()
    if not msg then return end
    local now = GetTime and GetTime() or 0
    if lastMobPlateWarnKind == kind and lastMobPlateWarnAt > 0 and (now - lastMobPlateWarnAt) < 120 then return end
    lastMobPlateWarnAt = now
    lastMobPlateWarnKind = kind
    Print("|cffffbb33Tip:|r " .. msg)
end

function NS.EnableOptimalMobNameplates()
    if InCombatLockdown and InCombatLockdown() then
        Print("Leave combat first to update Nameplate settings.")
        return false
    end
    SafeSetCVar("nameplateShowEnemies", "1")
    SafeSetCVar("nameplateShowAll", "1")
    SafeSetCVar("nameplateShowEnemyMinus", "1")
    SafeSetCVar("nameplateMaxDistance", "45")
    lastMobPlateWarnAt = 0
    lastMobPlateWarnKind = nil
    Print("Optimal mob nameplates enabled (|cff22ff77Enemies ON|r, |cff22ff77Always Show ON|r, |cff22ff77Minor ON|r, |cff22ff7745 yd max|r).")
    if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
    if NS.ScanNearbyUnits then NS.ScanNearbyUnits() end
    return true
end

function NS.NeedsFriendlyNameplates()
    if not (NS.IsPlayerFilterActive and NS.IsPlayerFilterActive()) then return false end
    local wantsFriendly = false
    for _, entry in ipairs(NS.GetActivePlayerRules()) do
        local fac = entry.rule and entry.rule.faction or "ALL"
        if fac == "ALL" or fac == "FRIENDLY" then
            wantsFriendly = true
            break
        end
    end
    if not wantsFriendly then return false end
    local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
    if not getCVar then return false end
    return tostring(getCVar("nameplateShowFriends")) ~= "1"
end

local lastFriendlyPlateWarnAt = 0
local function WarnFriendlyPlatesIfNeeded()
    if not NS.NeedsFriendlyNameplates() then return end
    local now = GetTime and GetTime() or 0
    if lastFriendlyPlateWarnAt > 0 and (now - lastFriendlyPlateWarnAt) < 60 then return end
    lastFriendlyPlateWarnAt = now
    Print("|cffffbb33Tip:|r Friendly Nameplates are OFF — press |cffffd100Shift+V|r (or click |cffffd100Friendly Plates|r in the Players tab) for hands-free friendly player detection.")
end

local ignoredPlayers = {} -- [lowerName] = displayName (session ignore list for Player Radar)

function NS.IsPlayerIgnored(name)
    name = SafeString(name)
    if not name or name == "" then return false end
    local low = string.lower(name)
    if ignoredPlayers[low] then return true end
    local shortLow = low:match("^([^%s%-]+)")
    if shortLow and ignoredPlayers[shortLow] then return true end
    return false
end

function NS.GetIgnoredPlayers()
    local out, seen = {}, {}
    for _, disp in pairs(ignoredPlayers) do
        if not seen[disp] then
            seen[disp] = true
            out[#out + 1] = disp
        end
    end
    table.sort(out)
    return out
end

function NS.IgnorePlayer(name)
    name = SafeString(name)
    if not name or name == "" then
        local tFull = NS.GetBestUnitName and NS.GetBestUnitName("target")
        if tFull and SafeBool(UnitIsPlayer and UnitIsPlayer("target"), false) then
            name = tFull
        elseif NS.lastSpottedMob and NS.lastSpottedMob.isPlayer and NS.lastSpottedMob.name then
            name = NS.lastSpottedMob.name
        end
    end
    if not name or name == "" then
        Print("Target a player (or spot one first) to skip them.")
        return false
    end
    local low = string.lower(name)
    ignoredPlayers[low] = name
    local shortLow = low:match("^([^%s%-]+)")
    if shortLow and shortLow ~= low then ignoredPlayers[shortLow] = name end

    if NS.currentNearbyMob and NS.IsPlayerIgnored(NS.currentNearbyMob) then
        NS.currentNearbyMob = nil
        NS.currentNearbyIsPlayer = false
    end
    if type(NS.currentNearbyPlayers) == "table" then
        for i = #NS.currentNearbyPlayers, 1, -1 do
            local p = NS.currentNearbyPlayers[i]
            if p and ((p.name and NS.IsPlayerIgnored(p.name)) or (p.shortName and NS.IsPlayerIgnored(p.shortName))) then
                table.remove(NS.currentNearbyPlayers, i)
            end
        end
    end
    if NS.lastSpottedMob and NS.lastSpottedMob.isPlayer and NS.IsPlayerIgnored(NS.lastSpottedMob.name) then
        NS.lastSpottedMob = nil
    end
    NS.UpdateSecureButton()
    if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
    if NS.RefreshPlayerFilterUI then NS.RefreshPlayerFilterUI() end
    Print("Skipped |cffffd100" .. name .. "|r — won't alert or target again this session.")
    return true
end

function NS.UnignorePlayer(name)
    name = SafeString(name)
    if not name or name == "" then return end
    local low = string.lower(name)
    ignoredPlayers[low] = nil
    local shortLow = low:match("^([^%s%-]+)")
    if shortLow then ignoredPlayers[shortLow] = nil end
    if NS.RefreshPlayerFilterUI then NS.RefreshPlayerFilterUI() end
    Print("Unskipped |cffffd100" .. name .. "|r.")
end

function NS.ClearIgnoredPlayers()
    wipe(ignoredPlayers)
    if NS.RefreshPlayerFilterUI then NS.RefreshPlayerFilterUI() end
    Print("Cleared skipped players list.")
end

function NS.NotifyPlayerFilterChanged()
    if NS.IsPlayerFilterActive and NS.IsPlayerFilterActive() then
        NS.BoostNameplateDistance()
        WarnFriendlyPlatesIfNeeded()
    end
    NS.UpdateSecureButton()
    if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
    if NS.RefreshWatchListUI then NS.RefreshWatchListUI() end
    if NS.ScanNearbyUnits then NS.ScanNearbyUnits() end
end

function NS.BuildMacroText()
    local list = MobSniperDB.watchList
    local hasWatch = type(list) == "table" and #list > 0
    local playerFilterActive = NS.IsPlayerFilterActive()
    local spotted = NS.currentNearbyMob or (NS.lastSpottedMob and NS.lastSpottedMob.name)
    local hasNearbyPlayers = playerFilterActive and type(NS.currentNearbyPlayers) == "table" and #NS.currentNearbyPlayers > 0
    local lastSpottedIsPlayer = playerFilterActive and NS.lastSpottedMob and NS.lastSpottedMob.isPlayer and NS.lastSpottedMob.name and not NS.IsPlayerIgnored(NS.lastSpottedMob.name)
    local spottedIsPlayer = playerFilterActive and (
        (NS.currentNearbyMob and NS.currentNearbyIsPlayer and not NS.IsPlayerIgnored(NS.currentNearbyMob))
        or (lastSpottedIsPlayer and NS.lastSpottedMob.name == spotted)
    )
    if not hasWatch and not spottedIsPlayer and not hasNearbyPlayers and not lastSpottedIsPlayer then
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

    -- Prioritize whatever was spotted first (watched mob OR matched player(s)), then follow Watch List order.
    -- For players, include both full name (e.g. FirstName Surname) and short name fallback so /tar always resolves.
    -- Skip ground objects (WoW engine cannot /tar GameObjects) so they never waste macro budget.
    local ordered = {}
    local seenTarget = {}
    local function AddTarget(tName)
        if not tName or tName == "" then return end
        local low = string.lower(tName)
        if seenTarget[low] then return end
        seenTarget[low] = true
        ordered[#ordered + 1] = tName
    end
    local function AddPlayerTarget(fullName, shortName)
        if fullName and fullName ~= "" and not NS.IsPlayerIgnored(fullName) then
            AddTarget(fullName)
        end
        if shortName and shortName ~= "" and shortName ~= fullName and not NS.IsPlayerIgnored(shortName) then
            AddTarget(shortName)
        end
    end

    if spotted and spotted ~= "" and not spottedIsPlayer and NS.IsWatchedMob(spotted) and not NS.IsObjectTarget(spotted) and not NS.IsLocationSpot(spotted) then
        AddTarget(watchLookup[string.lower(spotted)] or spotted)
    end
    if playerFilterActive then
        if hasNearbyPlayers then
            for _, p in ipairs(NS.currentNearbyPlayers) do
                AddPlayerTarget(p.name, p.shortName)
            end
        end
        if lastSpottedIsPlayer then
            AddPlayerTarget(NS.lastSpottedMob.name, NS.lastSpottedMob.shortName)
        end
    end
    if hasWatch then
        for _, mobName in ipairs(list) do
            if not NS.IsObjectTarget(mobName) and not NS.IsLocationSpot(mobName) then
                AddTarget(mobName)
            end
        end
    end

    if #ordered == 0 then
        return ""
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
        if NS.UpdateButtonVisuals then
            NS.UpdateButtonVisuals()
        end
        return
    end

    pendingMacroUpdate = false
    local macroText = NS.BuildMacroText()
    btn:SetAttribute("useOnKeyDown", false)
    btn:SetAttribute("type1", "macro")
    btn:SetAttribute("macrotext1", macroText)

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

function NS.UpdateButtonVisibility()
    local btn = NS.targetBtn
    if not btn or not MobSniperDB then return end
    if InCombatLockdown and InCombatLockdown() then
        pendingVisibilityUpdate = true
        return
    end
    pendingVisibilityUpdate = false
    if MobSniperDB.showButton then
        btn:Show()
    else
        btn:Hide()
    end
end

local function NotifyWatchListChanged()
    local playerFilterActive = NS.IsPlayerFilterActive and NS.IsPlayerFilterActive()
    if NS.lastSpottedMob and not (NS.lastSpottedMob.isPlayer and playerFilterActive) and not NS.IsWatchedMob(NS.lastSpottedMob.name) then
        NS.lastSpottedMob = nil
    end
    if NS.currentNearbyMob and not (NS.currentNearbyIsPlayer and playerFilterActive) and not NS.IsWatchedMob(NS.currentNearbyMob) then
        NS.currentNearbyMob = nil
        NS.currentNearbyIsPlayer = false
    end
    if MobSniperDB and MobSniperDB.autoScan and NS.HasTargetableWatchedMob() then
        NS.BoostNameplateDistance()
        WarnMobNameplatesIfNeeded()
    end
    NS.UpdateSecureButton()
    if NS.RefreshWatchListUI then NS.RefreshWatchListUI() end
    if NS.RefreshResultCheckboxes then NS.RefreshResultCheckboxes() end
    if NS.Map and NS.Map.RefreshPins then NS.Map.RefreshPins() end
    if NS.RefreshSideMap then NS.RefreshSideMap() end
    if NS.ScanNearbyUnits then NS.ScanNearbyUnits() end
end

--------------------------------------------------------------------------------
-- Recent Snipes History (Spotted + Recently Watched Mobs)
--------------------------------------------------------------------------------
function NS.GetRecentSnipes()
    if not MobSniperDB or type(MobSniperDB.recentSnipes) ~= "table" then
        return {}
    end
    return MobSniperDB.recentSnipes
end

function NS.RecordRecentSnipe(mobName, opts)
    if not MobSniperDB then return end
    if type(MobSniperDB.recentSnipes) ~= "table" then
        MobSniperDB.recentSnipes = {}
    end
    mobName = SafeString(mobName)
    if not mobName or mobName == "" then return end

    opts = opts or {}
    local lower = string.lower(mobName)
    local nowEpoch = time and time() or math.floor(GetTime and GetTime() or 0)
    local list = MobSniperDB.recentSnipes
    local existingIdx, existing = nil, nil
    for i, entry in ipairs(list) do
        if type(entry.name) == "string" and string.lower(entry.name) == lower then
            existingIdx = i
            existing = entry
            break
        end
    end

    local uiMapID, px, py = opts.uiMapID, opts.x, opts.y
    local isLiveSpot = (opts.kind == "spotted" or opts.kind == "object")
    if not uiMapID and isLiveSpot and NS.DB and NS.DB.GetPlayerMapCoords then
        uiMapID, px, py = NS.DB.GetPlayerMapCoords()
    end
    local zoneName = opts.zone
    if not zoneName and uiMapID and NS.DB and NS.DB.GetZoneName then
        zoneName = NS.DB.GetZoneName(uiMapID)
    elseif not zoneName and GetRealZoneText then
        zoneName = SafeString(GetRealZoneText())
    end

    local npcID = opts.npcID or (existing and existing.npcID) or (not opts.isObject and NS.DB and NS.DB.GetMobNPCID(mobName))
    if npcID and not opts.isObject and NS.DB and NS.DB.RememberMobNPCID then
        NS.DB.RememberMobNPCID(mobName, npcID)
    end

    local entry
    if existing then
        table.remove(list, existingIdx)
        entry = existing
        entry.name = mobName
        entry.npcID = npcID or entry.npcID
        entry.isObject = opts.isObject or entry.isObject
        entry.time = nowEpoch
        if isLiveSpot then
            entry.kind = opts.kind
            entry.count = (entry.count or 0) + 1
            if zoneName and zoneName ~= "" then entry.zone = zoneName end
            if uiMapID then entry.uiMapID = uiMapID end
            if px and py then
                entry.x = math.floor(px * 10 + 0.5) / 10
                entry.y = math.floor(py * 10 + 0.5) / 10
            end
            entry.source = opts.source or nil
        elseif not entry.kind then
            entry.kind = opts.kind or "watched"
            if zoneName and zoneName ~= "" and not entry.zone then entry.zone = zoneName end
        end
    else
        entry = {
            name = mobName,
            npcID = npcID,
            isObject = opts.isObject and true or nil,
            time = nowEpoch,
            kind = opts.kind or "watched",
            zone = zoneName,
            uiMapID = uiMapID,
            x = (px and py) and (math.floor(px * 10 + 0.5) / 10) or nil,
            y = (px and py) and (math.floor(py * 10 + 0.5) / 10) or nil,
            source = opts.source or nil,
            count = isLiveSpot and 1 or 0,
        }
    end

    table.insert(list, 1, entry)
    while #list > MAX_RECENT_SNIPES do
        table.remove(list)
    end

    if NS.OnRecentSnipesUpdated then
        NS.OnRecentSnipesUpdated()
    end
end

function NS.RemoveRecentSnipe(idx)
    if MobSniperDB and type(MobSniperDB.recentSnipes) == "table" and MobSniperDB.recentSnipes[idx] then
        table.remove(MobSniperDB.recentSnipes, idx)
    end
end

function NS.ClearRecentSnipes()
    if MobSniperDB and type(MobSniperDB.recentSnipes) == "table" then
        wipe(MobSniperDB.recentSnipes)
        Print("Recent snipes history cleared.")
    end
end

local function RememberWatchQuest(lower, quest)
    local questID = quest and quest.questID
    if type(questID) ~= "number" or questID <= 0 or type(lower) ~= "string" then return end
    if not MobSniperDB then return end
    if type(MobSniperDB.watchQuests) ~= "table" then MobSniperDB.watchQuests = {} end
    if type(MobSniperDB.savedPlayerPresets) ~= "table" then MobSniperDB.savedPlayerPresets = {} end
    if type(MobSniperDB.playerFilter) ~= "table" then
        MobSniperDB.playerFilter = { enabled = false, classes = {}, minLevel = 1, maxLevel = 60, faction = "ALL", rules = {} }
    else
        if type(MobSniperDB.playerFilter.classes) ~= "table" then MobSniperDB.playerFilter.classes = {} end
        if type(MobSniperDB.playerFilter.minLevel) ~= "number" then MobSniperDB.playerFilter.minLevel = 1 end
        if type(MobSniperDB.playerFilter.maxLevel) ~= "number" then MobSniperDB.playerFilter.maxLevel = 60 end
        if type(MobSniperDB.playerFilter.faction) ~= "string" then MobSniperDB.playerFilter.faction = "ALL" end
        if type(MobSniperDB.playerFilter.rules) ~= "table" then MobSniperDB.playerFilter.rules = {} end
    end
    local sources = MobSniperDB.watchQuests[lower] or {}
    sources[questID] = quest.questTitle or quest.title or sources[questID] or ("Quest #" .. questID)
    MobSniperDB.watchQuests[lower] = sources
end

function NS.GetWatchQuestSources(name)
    if type(name) ~= "string" or not MobSniperDB or type(MobSniperDB.watchQuests) ~= "table" then return nil end
    return MobSniperDB.watchQuests[string.lower(name)]
end

local function RememberWatchTargetMeta(lower, source, isObject, quest)
    if not MobSniperDB or type(lower) ~= "string" or lower == "" then return end
    if type(MobSniperDB.watchedTargets) ~= "table" then MobSniperDB.watchedTargets = {} end
    if type(MobSniperDB.watchedObjects) ~= "table" then MobSniperDB.watchedObjects = {} end

    if type(source) == "table" then
        if source.isSpot or source.spotKey then
            MobSniperDB.watchedObjects[lower] = nil
            MobSniperDB.watchedTargets[lower] = {
                isSpot = true,
                spotKey = source.spotKey,
                questID = source.questID or (quest and quest.questID) or nil,
            }
            return
        end
        local srcIsObj = source.isObject or source.objectID ~= nil or source.objectIDs ~= nil
        if srcIsObj then
            MobSniperDB.watchedObjects[lower] = true
            local incomingIDs = {}
            if type(source.objectIDs) == "table" then
                for _, oid in ipairs(source.objectIDs) do
                    if type(oid) == "number" and oid > 0 then incomingIDs[#incomingIDs + 1] = oid end
                end
            elseif type(source.objectID) == "number" and source.objectID > 0 then
                incomingIDs[1] = source.objectID
            end
            local existing = MobSniperDB.watchedTargets[lower]
            if #incomingIDs > 0 then
                local merged, seen = {}, {}
                if existing and existing.exactObject then
                    if type(existing.objectIDs) == "table" then
                        for _, oid in ipairs(existing.objectIDs) do
                            if not seen[oid] then seen[oid] = true; merged[#merged + 1] = oid end
                        end
                    elseif type(existing.objectID) == "number" and not seen[existing.objectID] then
                        seen[existing.objectID] = true; merged[#merged + 1] = existing.objectID
                    end
                end
                for _, oid in ipairs(incomingIDs) do
                    if not seen[oid] then seen[oid] = true; merged[#merged + 1] = oid end
                end
                MobSniperDB.watchedTargets[lower] = {
                    isObject = true,
                    exactObject = true,
                    objectID = merged[1],
                    objectIDs = (#merged > 1) and merged or nil,
                }
            else
                MobSniperDB.watchedTargets[lower] = { isObject = true }
            end
            return
        end
        -- Explicit non-object mob/NPC source
        MobSniperDB.watchedObjects[lower] = nil
        MobSniperDB.watchedTargets[lower] = {
            isObject = false,
            npcID = (type(source.npcID) == "number" and source.npcID > 0) and source.npcID or nil,
        }
        return
    end

    if isObject then
        MobSniperDB.watchedObjects[lower] = true
        -- Adding generically from Object tab clears quest-scoped exactObject restriction
        if MobSniperDB.watchedTargets[lower] and MobSniperDB.watchedTargets[lower].exactObject then
            MobSniperDB.watchedTargets[lower] = { isObject = true }
        end
    end
end

function NS.AddMob(name, silent, isObject, quest, source)
    if type(name) ~= "string" then return false end
    name = name:match("^%s*(.-)%s*$")
    if name == "" then return false end

    local lower = string.lower(name)
    RememberWatchQuest(lower, quest)
    RememberWatchTargetMeta(lower, source, isObject, quest)
    if watchLookup[lower] then
        return false
    end

    local isSpot = (type(source) == "table" and (source.isSpot or source.spotKey ~= nil)) or false
    if not isSpot then
        local explicitMob = (type(source) == "table" and not source.isObject and not source.objectID and not source.objectIDs)
        if isObject or (not explicitMob and NS.DB and NS.DB.IsKnownObjectName and NS.DB.IsKnownObjectName(name)) then
            MobSniperDB.watchedObjects[lower] = true
        end
    end

    table.insert(MobSniperDB.watchList, name)
    watchLookup[lower] = name
    IndexMobNPCIDs(name, lower)
    NS.RecordRecentSnipe(name, { kind = "watched", isObject = MobSniperDB.watchedObjects[lower] })
    NotifyWatchListChanged()
    if not silent then
        Print("Added: |cffffd100" .. name .. "|r")
    end
    return true
end

function NS.ToggleMob(name, isObject, quest, source)
    if NS.IsWatchedMob(name) then
        NS.RemoveMob(name)
        return false
    else
        NS.AddMob(name, true, isObject, quest, source)
        return true
    end
end

function NS.AddMobs(mobs, replaceExisting, isObject, quest)
    if type(mobs) ~= "table" or #mobs == 0 then return 0 end
    if replaceExisting then
        wipe(MobSniperDB.watchList)
        wipe(watchLookup)
        wipe(watchNPCIDLookup)
        wipe(activeSpottedTokens)
        if type(MobSniperDB.watchQuests) == "table" then
            wipe(MobSniperDB.watchQuests)
        end
        if type(MobSniperDB.watchedObjects) == "table" then
            wipe(MobSniperDB.watchedObjects)
        end
        if type(MobSniperDB.watchedTargets) == "table" then
            wipe(MobSniperDB.watchedTargets)
        end
    end
    local sourceByLower = nil
    if type(quest) == "table" and type(quest.sources) == "table" then
        sourceByLower = {}
        for _, src in ipairs(quest.sources) do
            if type(src) == "table" and type(src.name) == "string" and src.name ~= "" then
                local sl = string.lower(src.name)
                if not sourceByLower[sl] then
                    sourceByLower[sl] = src
                end
            end
        end
    end
    local added = 0
    for _, name in ipairs(mobs) do
        if type(name) == "string" then
            name = name:match("^%s*(.-)%s*$")
            local lower = string.lower(name)
            if name ~= "" then
                local src = sourceByLower and sourceByLower[lower] or nil
                local targetIsObj = (src and (src.isObject or src.objectID ~= nil or src.objectIDs ~= nil)) or (isObject == true)
                local targetIsSpot = (src and (src.isSpot or src.spotKey ~= nil)) or false
                RememberWatchQuest(lower, quest)
                RememberWatchTargetMeta(lower, src, targetIsObj, quest)
                if not watchLookup[lower] then
                    if not targetIsSpot then
                        local explicitMob = (src ~= nil and not targetIsObj)
                        if targetIsObj or (not explicitMob and NS.DB and NS.DB.IsKnownObjectName and NS.DB.IsKnownObjectName(name)) then
                            MobSniperDB.watchedObjects[lower] = true
                        end
                    end
                    table.insert(MobSniperDB.watchList, name)
                    watchLookup[lower] = name
                    IndexMobNPCIDs(name, lower)
                    NS.RecordRecentSnipe(name, { kind = "watched", isObject = MobSniperDB.watchedObjects[lower] })
                    added = added + 1
                end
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
    if type(MobSniperDB.watchedObjects) == "table" then
        MobSniperDB.watchedObjects[lower] = nil
    end
    if type(MobSniperDB.watchedTargets) == "table" then
        MobSniperDB.watchedTargets[lower] = nil
    end
    if type(MobSniperDB.watchQuests) == "table" then
        MobSniperDB.watchQuests[lower] = nil
    end
    for tok, spottedLower in pairs(activeSpottedTokens) do
        if spottedLower == lower then
            activeSpottedTokens[tok] = nil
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
    wipe(watchNPCIDLookup)
    wipe(MobSniperDB.watchQuests)
    if type(MobSniperDB.watchedObjects) == "table" then
        wipe(MobSniperDB.watchedObjects)
    end
    if type(MobSniperDB.watchedTargets) == "table" then
        wipe(MobSniperDB.watchedTargets)
    end
    wipe(alertedGUIDs)
    wipe(activeSpottedTokens)
    wipe(announcedGUIDs)
    wipe(alertedObjectSpots)
    NS.currentNearbyMob = nil
    NS.currentNearbyIsPlayer = false
    wipe(NS.currentNearbyPlayers)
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

    local copy, quests = {}, {}
    for _, m in ipairs(MobSniperDB.watchList) do
        copy[#copy + 1] = m
        local sources = NS.GetWatchQuestSources(m)
        if sources then
            local lower = string.lower(m)
            quests[lower] = {}
            for id, title in pairs(sources) do quests[lower][id] = title end
        end
    end

    local lower = string.lower(name)
    for _, preset in ipairs(MobSniperDB.savedLists) do
        if string.lower(preset.name or "") == lower then
            preset.name = name
            preset.mobs = copy
            preset.quests = quests
            Print("Updated saved list: |cffffd100" .. name .. "|r (" .. #copy .. " mobs)")
            return true
        end
    end

    table.insert(MobSniperDB.savedLists, 1, { name = name, mobs = copy, quests = quests })
    Print("Saved Watch List: |cffffd100" .. name .. "|r (" .. #copy .. " mobs)")
    return true
end

function NS.LoadWatchListPreset(idx, append)
    local preset = MobSniperDB.savedLists[idx]
    if not preset or type(preset.mobs) ~= "table" then return end
    local added = NS.AddMobs(preset.mobs, not append)
    for lower, sources in pairs(preset.quests or {}) do
        if watchLookup[lower] then
            for id, title in pairs(sources) do RememberWatchQuest(lower, { questID = id, questTitle = title }) end
        end
    end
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
    if not unit or IsSecret(unit) then return nil end
    if SafeBool(UnitExists(unit), nil) == false then return nil end
    local rawName, rawSecond = UnitName(unit)
    local name = SafeString(rawName)
    if not name or name == "" then return nil end
    if SafeBool(UnitIsPlayer(unit), false) then
        -- WoW: Forever returns First Name, Surname as the two return values of UnitName(unit).
        local surname = SafeString(rawSecond)
        if surname and surname ~= "" then
            return name .. " " .. surname
        end
        if GetUnitName then
            local full = SafeString(GetUnitName(unit, true))
            if full and #full > #name and string.sub(full, 1, #name + 1) == (name .. " ") then
                return full
            end
        end
        if UnitPVPName then
            local pvpName = SafeString(UnitPVPName(unit))
            if pvpName and #pvpName > #name and string.sub(pvpName, 1, #name + 1) == (name .. " ") then
                return pvpName
            end
        end
    end
    return name
end
NS.GetBestUnitName = GetBestUnitName

local LIVE_UNIT_TOKENS = { "target", "mouseover", "focus", "targettarget", "softenemy", "softfriend", "softinteract", "player", "pet" }
for i = 1, 4 do LIVE_UNIT_TOKENS[#LIVE_UNIT_TOKENS + 1] = "party" .. i end
for i = 1, 40 do LIVE_UNIT_TOKENS[#LIVE_UNIT_TOKENS + 1] = "nameplate" .. i end
for i = 1, 40 do LIVE_UNIT_TOKENS[#LIVE_UNIT_TOKENS + 1] = "raid" .. i end

function NS.FindLiveUnitForName(targetName)
    targetName = SafeString(targetName)
    if not targetName or targetName == "" then return nil end
    local want = string.lower(targetName)
    local checked = {}
    local function MatchesToken(u)
        if not u or checked[u] then return false end
        checked[u] = true
        if SafeUnitExists(u) then
            local full = GetBestUnitName(u)
            if full and string.lower(full) == want then
                return true
            end
            local short = SafeString(UnitName(u))
            if short and string.lower(short) == want then
                return true
            end
        end
        return false
    end
    for u in pairs(activeNameplates) do
        if MatchesToken(u) then return u end
    end
    for _, u in ipairs(LIVE_UNIT_TOKENS) do
        if MatchesToken(u) then return u end
    end
    return nil
end

local function MatchesSingleRule(unit, rule, classFile, lvl)
    if not rule or type(rule.classes) ~= "table" or not rule.classes[classFile] then return false end
    if rule.faction == "FRIENDLY" and UnitIsFriend then
        if not SafeBool(UnitIsFriend("player", unit), false) then return false end
    elseif rule.faction == "ENEMY" and UnitIsEnemy then
        if not SafeBool(UnitIsEnemy("player", unit), false) then return false end
    end
    local minL = tonumber(rule.minLevel) or 1
    local maxL = tonumber(rule.maxLevel) or 60
    if lvl == -1 then
        if maxL < 60 then return false end
    else
        if lvl < minL or lvl > maxL then return false end
    end
    return true
end

local function MatchesPlayerFilter(unit)
    if not NS.IsPlayerFilterActive() then return false end
    if not UnitIsPlayer or not UnitClass then return false end
    if not SafeBool(UnitIsPlayer(unit), false) then return false end
    -- Guard against self-matching even when UnitIsUnit(unit, "player") returns a secret value
    local uGuid = SafeString(UnitGUID(unit))
    local pGuid = SafeString(UnitGUID("player"))
    if uGuid and pGuid and uGuid == pGuid then return false end
    local classDisplay, classFile = UnitClass(unit)
    classFile = SafeString(classFile)
    if not classFile then return false end
    local lvl = UnitLevel and UnitLevel(unit)
    if IsSecret(lvl) or type(lvl) ~= "number" then return false end

    for _, entry in ipairs(NS.GetActivePlayerRules()) do
        if MatchesSingleRule(unit, entry.rule, classFile, lvl) then
            return true, SafeString(classDisplay) or CLASS_DISPLAY[classFile] or classFile, classFile, lvl
        end
    end
    return false
end

local function GetPlayerFactionInfo(unit)
    local engFac, locFac
    if UnitFactionGroup then
        engFac, locFac = UnitFactionGroup(unit)
        engFac = SafeString(engFac)
        locFac = SafeString(locFac)
    end
    local factionName = locFac or engFac
    local relation = nil
    if UnitIsEnemy and SafeBool(UnitIsEnemy("player", unit), false) then
        relation = "Enemy"
    elseif UnitIsFriend and SafeBool(UnitIsFriend("player", unit), false) then
        relation = "Friendly"
    end
    return factionName, engFac, relation
end

local function FormatFactionTag(factionName, engFac, relation, colored)
    local parts = {}
    if factionName and factionName ~= "" then
        if colored then
            local fHex = (engFac == "Horde") and "|cffff4d4d" or (engFac == "Alliance" and "|cff4da6ff" or "|cffdddddd")
            parts[#parts + 1] = fHex .. factionName .. "|r"
        else
            parts[#parts + 1] = factionName
        end
    end
    if relation then
        if colored then
            local rHex = (relation == "Enemy") and "|cffff5555" or "|cff44ff88"
            parts[#parts + 1] = rHex .. relation .. "|r"
        else
            parts[#parts + 1] = relation
        end
    end
    return table.concat(parts, colored and " |cff888888•|r " or ", ")
end

local function IsNameplateToken(unit)
    return type(unit) == "string" and string.sub(unit, 1, 9) == "nameplate"
end

local function IsUnknownUnitName(name)
    if not name or name == "" then return true end
    if name == "Unknown" then return true end
    if UNKNOWNOBJECT and name == UNKNOWNOBJECT then return true end
    return false
end

local function HasOtherActiveSpottedPlate(lowerName, excludeUnit)
    for tok, spottedLower in pairs(activeSpottedTokens) do
        if tok ~= excludeUnit and spottedLower == lowerName then
            if SafeBool(UnitExists(tok), nil) ~= false then
                return true
            else
                activeSpottedTokens[tok] = nil
                activeNameplates[tok] = nil
            end
        end
    end
    return false
end

local function CheckUnit(unit)
    if not MobSniperDB then return nil end
    if not unit or IsSecret(unit) or type(unit) ~= "string" then return nil end
    if unit == "player" then return nil end
    local hasWatch = #MobSniperDB.watchList > 0
    local hasPlayerFilter = NS.IsPlayerFilterActive()
    if not hasWatch and not hasPlayerFilter then return nil end
    if SafeBool(UnitExists(unit), nil) == false then return nil end
    -- Fail open (false) when UnitIsDead or UnitIsUnit returns a secret value in WoW: Forever,
    -- otherwise combat/instance secret booleans silently drop living watched mobs.
    if SafeBool(UnitIsDead(unit), false) or SafeBool(UnitIsUnit(unit, "player"), false) then return nil end

    local fullName = GetBestUnitName(unit)
    local shortName = SafeString(UnitName(unit))
    if IsUnknownUnitName(fullName) then fullName = nil end
    if IsUnknownUnitName(shortName) then shortName = nil end
    local realGuid = SafeString(UnitGUID(unit))
    local guidNpcID = ExtractNPCIDFromGUID(realGuid)

    local matchedName, isPlayerMatch, pClassDisplay, pClassFile, pLevel
    if hasWatch and fullName and NS.IsWatchedMob(fullName) then
        matchedName = fullName
    elseif hasWatch and shortName and NS.IsWatchedMob(shortName) then
        matchedName = fullName or shortName
    elseif hasWatch and guidNpcID and watchNPCIDLookup[guidNpcID] then
        -- Catches newly spawned/streamed mobs whose UnitName is briefly "Unknown" on NAME_PLATE_UNIT_ADDED
        matchedName = watchNPCIDLookup[guidNpcID]
    elseif hasPlayerFilter then
        local candName = fullName or shortName
        if candName and not NS.IsPlayerIgnored(candName) then
            local okP, cDisp, cFile, lvl = MatchesPlayerFilter(unit)
            if okP then
                matchedName = candName
                isPlayerMatch, pClassDisplay, pClassFile, pLevel = true, cDisp, cFile, lvl
            end
        end
    end
    if not matchedName then return nil end
    local name = matchedName

    local pFaction, pEngFac, pRelation
    if isPlayerMatch then
        pFaction, pEngFac, pRelation = GetPlayerFactionInfo(unit)
    end

    local npcID = (not isPlayerMatch) and (guidNpcID or (NS.DB and NS.DB.GetMobNPCID(name))) or nil
    local now = GetTime()

    local prevSpotted = NS.lastSpottedMob and NS.lastSpottedMob.name
    NS.lastSpottedMob = {
        name = name, shortName = shortName, time = now, npcID = npcID, unit = unit,
        isPlayer = isPlayerMatch, classFile = pClassFile, className = pClassDisplay, level = pLevel,
        faction = pFaction, engFaction = pEngFac, relation = pRelation,
    }
    if prevSpotted ~= name then
        NS.UpdateSecureButton()
    end

    -- Local alert (single bell + button flash + on-screen banner) with per-mob cooldown.
    -- Note: SetRaidTarget and /ping are protected hardware-event actions in WoW: Forever,
    -- so Skull marking runs inside the secure click macro (/tm 8) and /ping runs via the player macro.
    local shouldAlert = false
    local alertKey = realGuid
    if realGuid then
        shouldAlert = (not alertedGUIDs[realGuid]) or ((now - alertedGUIDs[realGuid]) > ALERT_COOLDOWN)
    else
        local lowerName = string.lower(name)
        alertKey = "secret:" .. lowerName
        local isPlate = IsNameplateToken(unit)
        local alreadySamePlate = isPlate and (activeSpottedTokens[unit] == lowerName)
        local lastAt = alertedGUIDs[alertKey]
        if isPlate then
            activeSpottedTokens[unit] = lowerName
        end
        if not alreadySamePlate then
            if not lastAt then
                shouldAlert = true
            elseif not HasOtherActiveSpottedPlate(lowerName, isPlate and unit or nil) and (now - lastAt) > SECRET_ALERT_COOLDOWN then
                shouldAlert = true
            elseif (now - lastAt) > ALERT_COOLDOWN then
                shouldAlert = true
            end
        end
    end

    if shouldAlert then
        alertedGUIDs[alertKey] = now
        local uiMapID, px, py
        if NS.DB and NS.DB.GetPlayerMapCoords then
            local okC, m, x, y = pcall(NS.DB.GetPlayerMapCoords)
            if okC then uiMapID, px, py = m, x, y end
        end
        NS.lastSpottedMob.uiMapID = uiMapID
        NS.lastSpottedMob.x = px
        NS.lastSpottedMob.y = py

        -- Fire audible & visual alerts before secondary history/map refreshes so no UI/map hook error can swallow an alert.
        if MobSniperDB.soundAlert then
            PlayBell()
        end
        local playerSubHint = nil
        if isPlayerMatch then
            local lvlTxt = (pLevel == -1) and "??" or tostring(pLevel or "?")
            local cHex = CLASS_HEX[pClassFile] or "|cffffffff"
            local detailStr = string.format("Lv %s %s", lvlTxt, pClassDisplay or "Player")
            local facColored = FormatFactionTag(pFaction, pEngFac, pRelation, true)
            local facSuffix = (facColored ~= "") and (" (" .. facColored .. ")") or ""
            local coordStr = (px and py) and string.format(" (%.1f, %.1f)", px, py) or ""
            Print(string.format("Found %s%s|r — %s%s|r%s%s", cHex, name, cHex, detailStr, facSuffix, coordStr))
            playerSubHint = string.format("%s%s|r%s |cffbbbbbb• Click SNIPE|r", cHex, detailStr, (facColored ~= "") and (" |cff888888•|r " .. facColored) or "")
        end
        if NS.FlashTargetButton then
            pcall(NS.FlashTargetButton, name, npcID, unit)
        end
        if MobSniperDB.showBanner ~= false and NS.ShowAlertBanner then
            pcall(NS.ShowAlertBanner, name, npcID, unit, false, playerSubHint, pClassFile)
        end
        pcall(NS.RecordRecentSnipe, name, { kind = "spotted", npcID = npcID, uiMapID = uiMapID, x = px, y = py })
        if NS.Map and NS.Map.RefreshPins then
            pcall(NS.Map.RefreshPins)
        end
    end

    return name, isPlayerMatch, shortName
end

local function GetSingleTargetableWatchedMob()
    local singleMob = nil
    for _, m in ipairs((MobSniperDB and MobSniperDB.watchList) or {}) do
        if not NS.IsObjectTarget(m) and not NS.IsLocationSpot(m) then
            if singleMob then return nil end
            singleMob = m
        end
    end
    return singleMob
end

local function GetWatchedTargetName()
    local fullName = GetBestUnitName("target")
    local rawName = UnitName("target")
    local shortName = SafeString(rawName)
    if IsUnknownUnitName(fullName) then fullName = nil end
    if IsUnknownUnitName(shortName) then shortName = nil end
    if fullName and NS.IsWatchedMob(fullName) then
        return fullName
    elseif shortName and NS.IsWatchedMob(shortName) then
        return fullName or shortName
    end
    local guidNpcID = ExtractNPCIDFromGUID(SafeString(UnitGUID("target")))
    if guidNpcID and watchNPCIDLookup[guidNpcID] then
        return watchNPCIDLookup[guidNpcID]
    end
    local candName = fullName or shortName
    if candName and not NS.IsPlayerIgnored(candName) then
        local okP, cDisp, _, lvl = MatchesPlayerFilter("target")
        if okP then
            local lvlTxt = (lvl == -1) and "??" or tostring(lvl or "?")
            local pFac, pEng, pRel = GetPlayerFactionInfo("target")
            local facPlain = FormatFactionTag(pFac, pEng, pRel, false)
            local facPart = (facPlain ~= "") and (", " .. facPlain) or ""
            return string.format("%s (Lv %s %s%s)", candName, lvlTxt, cDisp or "Player", facPart)
        end
    end
    return nil, IsSecret(rawName)
end

local function BuildCallout(name)
    local _, cx, cy
    if NS.DB and NS.DB.GetPlayerMapCoords then
        local okC, _, x, y = pcall(NS.DB.GetPlayerMapCoords)
        if okC then cx, cy = x, y end
    end
    local coordStr = (cx and cy) and string.format(" (%.1f, %.1f)", cx, cy) or ""
    return string.format("[MobSniper] {rt8} %s%s", tostring(name or ""), coordStr)
end

-- Runs on the Snipe button or its keybind, never from the passive scanner.
function NS.OnSnipePingClick()
    if not MobSniperDB or (not MobSniperDB.partyBell and not MobSniperDB.partyAnnounce) then return end
    local channel = GetGroupChatChannel()
    if not channel then return end
    local exists = SafeBool(UnitExists("target"), nil)
    if exists == false then return end

    local now = GetTime()
    local name, restrictedName
    if exists then name, restrictedName = GetWatchedTargetName() end
    if not name and (exists == nil or restrictedName) then
        -- Inside instances, Blizzard can hide UnitName("target") even out of combat.
        -- Prefer a single targetable watched mob, or the live nearby mob prioritized by BuildMacroText().
        name = GetSingleTargetableWatchedMob()
        if not name and NS.currentNearbyMob and not NS.currentNearbyIsPlayer
            and NS.IsWatchedMob(NS.currentNearbyMob)
            and not NS.IsObjectTarget(NS.currentNearbyMob)
            and not NS.IsLocationSpot(NS.currentNearbyMob) then
            name = NS.currentNearbyMob
        end
    end
    if not name then
        if MobSniperDB.partyAnnounce and (exists == nil or restrictedName)
            and (not unreadableCalloutAt or now - unreadableCalloutAt > ANNOUNCE_COOLDOWN) then
            unreadableCalloutAt = now
            Print("The target name is restricted. Use /ms announce <target name> to draft a callout.")
        end
        return
    end

    local dead = false
    if MobSniperDB.skipDead then dead = SafeBool(UnitIsDead("target"), nil) end
    if dead then return end
    local guid = SafeString(UnitGUID("target")) or name

    -- Ring party/raid members who also have MobSniper (with per-mob cooldown so rapid key taps don't spam)
    if dead == false and MobSniperDB.partyBell and not IsChatLocked() then
        if not syncedGUIDs[guid] or (now - syncedGUIDs[guid]) > ANNOUNCE_COOLDOWN then
            syncedGUIDs[guid] = now
            SafeSendAddonMsg("MARK|" .. name .. "|" .. guid, channel)
        end
    end

    if MobSniperDB.partyAnnounce and (not announcedGUIDs[guid] or now - announcedGUIDs[guid] > ANNOUNCE_COOLDOWN) then
        announcedGUIDs[guid] = now
        local msg = BuildCallout(name)
        if dead == false and SafeSendChat(msg, channel) then
            pendingCallout = nil
        elseif not InCombatLockdown() and OpenCalloutDraft(msg, channel) then
            pendingCallout = nil
            Print("Callout ready. Press Enter to send.")
        else
            pendingCallout = msg
            Print("Callout ready. Use /ms announce to open the draft.")
        end
    end
end

local function DraftGroupCallout(name)
    local msg = pendingCallout
    if type(name) == "string" and name ~= "" then
        msg = BuildCallout(name)
    elseif not msg and SafeUnitExists("target") then
        local target = GetWatchedTargetName()
        if target then msg = BuildCallout(target) end
    end
    if not msg then
        local fallbackName = GetSingleTargetableWatchedMob()
            or (NS.currentNearbyMob and not NS.IsObjectTarget(NS.currentNearbyMob) and not NS.IsLocationSpot(NS.currentNearbyMob) and NS.currentNearbyMob)
        if fallbackName then
            msg = BuildCallout(fallbackName)
        end
    end
    if not msg then
        Print("Use /ms announce <target name> to draft a callout.")
        return
    end

    -- Wait for the game to close the edit box that submitted /ms announce.
    local function openDraft()
        local channel = GetGroupChatChannel()
        if not channel then
            Print("Join a group to announce a target.")
        elseif OpenCalloutDraft(msg, channel) then
            pendingCallout = nil
        else
            Print("Close the current chat draft and try /ms announce again.")
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, openDraft)
    else
        openDraft()
    end
end

--------------------------------------------------------------------------------
-- Ground Object / Cache / Gather Node Tooltip Radar + Auto 3D Ground Pin
--------------------------------------------------------------------------------
local function StripColorCodes(s)
    if type(s) ~= "string" then return nil end
    s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
    return (s ~= "") and s or nil
end

local function OnGroundObjectSpotted(objName)
    if not MobSniperDB or not objName or objName == "" then return end
    local lower = string.lower(objName)
    local canonical = watchLookup[lower] or objName
    local now = GetTime()

    local uiMapID, px, py
    if NS.DB and NS.DB.GetPlayerMapCoords then
        uiMapID, px, py = NS.DB.GetPlayerMapCoords()
    end
    local pinX, pinY = px, py

    -- Snap pin to nearest known QuestieDB spawn within 3.5 map units if available
    if uiMapID and px and py and NS.DB and NS.DB.FindNearestSpawn then
        local oData = (NS.DB.GetSpawnData and NS.DB.GetSpawnData(canonical)) or (NS.DB.GetObjectSpawnData and NS.DB.GetObjectSpawnData(canonical))
        if oData then
            local near = NS.DB.FindNearestSpawn(oData, uiMapID, px, py)
            if near and near.sameZone and near.dist and near.dist <= 3.5 then
                pinX, pinY = near.x, near.y
            end
        end
    end

    -- Per-spot cooldown (~15s in same ~1-unit cell so hovering the same node doesn't spam)
    local spotKey = lower .. ":" .. tostring(uiMapID or 0) .. ":" .. tostring(pinX and math.floor(pinX) or 0) .. ":" .. tostring(pinY and math.floor(pinY) or 0)
    if alertedObjectSpots[spotKey] and (now - alertedObjectSpots[spotKey]) < 15 then
        return
    end
    alertedObjectSpots[spotKey] = now

    NS.lastSpottedMob = { name = canonical, time = now, uiMapID = uiMapID, x = pinX, y = pinY, isObject = true }
    NS.RecordRecentSnipe(canonical, { kind = "object", isObject = true, uiMapID = uiMapID, x = pinX, y = pinY })

    if MobSniperDB.soundAlert then
        PlayBell()
    end
    if NS.FlashTargetButton then
        NS.FlashTargetButton(canonical, nil, nil)
    end
    if MobSniperDB.showBanner ~= false and NS.ShowAlertBanner then
        NS.ShowAlertBanner(canonical, nil, nil, true)
    end

    -- Drop native 3D SuperTrack ground waypoint pin directly where located!
    if MobSniperDB.autoPinObjects and uiMapID and pinX and pinY and NS.Map and NS.Map.SetWaypoint then
        NS.Map.SetWaypoint(uiMapID, pinX, pinY, canonical)
    end

    if NS.Map and NS.Map.RefreshPins then
        NS.Map.RefreshPins()
    end
end

local function IsUnitLikeTooltip()
    if GameTooltip and GameTooltip.GetUnit then
        local ok, uName, uToken = pcall(GameTooltip.GetUnit, GameTooltip)
        if ok and (uName ~= nil or uToken ~= nil) then
            return true
        end
    end
    -- Fading unit/corpse tooltips retain "Level XX", "Corpse", etc. on line 2/3 even after mouseover clears
    for i = 2, 3 do
        local fs = _G["GameTooltipTextLeft" .. i]
        if fs and fs.GetText then
            local okT, raw = pcall(fs.GetText, fs)
            local txt = okT and SafeString(raw) or nil
            if txt and (txt:find("Level ", 1, true) or txt:find("Corpse", 1, true) or txt:find("Boss", 1, true)) then
                return true
            end
        end
    end
    return false
end

function NS.CheckWorldTooltipObject()
    if not MobSniperDB or not MobSniperDB.objectRadar or #MobSniperDB.watchList == 0 then return end
    if not GameTooltip or (GameTooltip.IsForbidden and GameTooltip:IsForbidden()) or not GameTooltip:IsShown() then return end
    -- Skip units & fading unit/corpse tooltips (mobs are handled by CheckUnit)
    if SafeUnitExists("mouseover") or IsUnitLikeTooltip() then return end
    -- Only inspect world-space tooltips (ignore hovers over addon/UI buttons)
    local okO, owner = false, nil
    if GameTooltip.GetOwner then
        okO, owner = pcall(GameTooltip.GetOwner, GameTooltip)
    end
    if not okO or IsSecret(owner) then return end
    if owner and owner ~= UIParent and owner ~= WorldFrame then
        return
    end

    local line1 = nil
    if GameTooltipTextLeft1 and GameTooltipTextLeft1.GetText then
        local okL, raw = pcall(GameTooltipTextLeft1.GetText, GameTooltipTextLeft1)
        if okL then line1 = SafeString(raw) end
    end
    local clean = StripColorCodes(line1)
    if not clean or not NS.IsWatchedMob(clean) then return end

    -- Strictly require watched target to be a ground object (never trigger [Object] on mobs/NPCs/players)
    if not NS.IsObjectTarget(clean) then
        return
    end

    OnGroundObjectSpotted(clean)
end

local tooltipRadarHooked = false
local function HookGroundTooltipRadar()
    if tooltipRadarHooked or not GameTooltip or not GameTooltip.HookScript then return end
    tooltipRadarHooked = true
    GameTooltip:HookScript("OnShow", function()
        pcall(NS.CheckWorldTooltipObject)
    end)
end

local function GetPlateUnitToken(plate)
    if not plate then return nil end
    if plate.IsForbidden then
        local okF, isForb = pcall(plate.IsForbidden, plate)
        if not okF or isForb then return nil end
    end
    local okT, tok = pcall(function()
        if plate.namePlateUnitToken ~= nil then
            return plate.namePlateUnitToken
        end
        local uf = plate.UnitFrame
        if uf then
            if uf.IsForbidden then
                local okUF, ufForb = pcall(uf.IsForbidden, uf)
                if not okUF or ufForb then return nil end
            end
            return uf.unit or uf.displayedUnit
        end
        return nil
    end)
    if not okT then return nil end
    return SafeString(tok)
end

local function SeedActiveNameplates()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then return end
    local okP, plates = pcall(C_NamePlate.GetNamePlates, false)
    if not okP or type(plates) ~= "table" then
        okP, plates = pcall(C_NamePlate.GetNamePlates)
    end
    if okP and type(plates) == "table" then
        for i = 1, #plates do
            local unitToken = GetPlateUnitToken(plates[i])
            if unitToken then
                activeNameplates[unitToken] = true
            end
        end
    end
end

-- Periodically scans all visible nameplates, mouseover, target, focus, soft targets, group targets, and world tooltip objects
function NS.ScanNearbyUnits()
    if not MobSniperDB or not MobSniperDB.autoScan then return end
    if #MobSniperDB.watchList == 0 and not NS.IsPlayerFilterActive() then
        if NS.currentNearbyMob ~= nil or #NS.currentNearbyPlayers > 0 then
            NS.currentNearbyMob = nil
            NS.currentNearbyIsPlayer = false
            wipe(NS.currentNearbyPlayers)
            NS.UpdateSecureButton()
            if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
        end
        return
    end

    -- Check world tooltip for hovered ground objects / caches / herbs / ore veins (isolated so tooltip quirks never abort unit scan)
    pcall(NS.CheckWorldTooltipObject)

    local foundName, foundIsPlayer = nil, false
    local nearbyPlayers = {}
    local seenPlayer = {}
    local function ScanToken(unitToken)
        local ok, n, isP, sName = pcall(CheckUnit, unitToken)
        if not ok or not n then return end
        if not foundName then
            foundName = n
            foundIsPlayer = isP and true or false
        end
        if isP then
            local low = string.lower(n)
            if not seenPlayer[low] then
                seenPlayer[low] = true
                nearbyPlayers[#nearbyPlayers + 1] = { name = n, shortName = sName }
            end
        end
    end

    ScanToken("target")
    ScanToken("mouseover")
    ScanToken("focus")
    ScanToken("targettarget")
    ScanToken("focustarget")
    ScanToken("softinteract")
    ScanToken("softenemy")
    ScanToken("softfriend")
    if SafeUnitExists("pet") then
        ScanToken("pettarget")
    end

    -- 1. Seed any pre-existing non-forbidden nameplates (e.g. already on screen before /reload)
    SeedActiveNameplates()

    -- 2. Scan all event-tracked active nameplate tokens (works past nameplate40, works with forbidden plates & custom plate addons)
    local checkedPlates = {}
    for unitToken in pairs(activeNameplates) do
        if SafeBool(UnitExists(unitToken), nil) == false then
            activeNameplates[unitToken] = nil
            activeSpottedTokens[unitToken] = nil
        else
            checkedPlates[unitToken] = true
            ScanToken(unitToken)
        end
    end

    -- 3. Fallback sweep for nameplate1..40 in case a nameplate existed before event registration
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if not checkedPlates[unit] and SafeBool(UnitExists(unit), nil) ~= false then
            activeNameplates[unit] = true
            checkedPlates[unit] = true
            ScanToken(unit)
        end
    end

    if IsInRaid() then
        for i = 1, GetNumGroupMembers() do
            ScanToken("raid" .. i .. "target")
        end
    elseif IsInGroup() then
        for i = 1, 4 do
            ScanToken("party" .. i .. "target")
            ScanToken("party" .. i .. "pettarget")
        end
    end

    local playersChanged = (#nearbyPlayers ~= #NS.currentNearbyPlayers)
    if not playersChanged then
        for i = 1, #nearbyPlayers do
            if not NS.currentNearbyPlayers[i] or NS.currentNearbyPlayers[i].name ~= nearbyPlayers[i].name then
                playersChanged = true
                break
            end
        end
    end

    if NS.currentNearbyMob ~= foundName or NS.currentNearbyIsPlayer ~= foundIsPlayer or playersChanged then
        NS.currentNearbyMob = foundName
        NS.currentNearbyIsPlayer = foundIsPlayer
        NS.currentNearbyPlayers = nearbyPlayers
        NS.UpdateSecureButton()
    end
end

function NS.RestartScanner()
    if scanTicker then
        scanTicker:Cancel()
        scanTicker = nil
    end
    if MobSniperDB.autoScan and C_Timer and C_Timer.NewTicker then
        if NS.HasTargetableWatchedMob() or NS.IsPlayerFilterActive() then
            NS.BoostNameplateDistance()
            WarnMobNameplatesIfNeeded()
        end
        local interval = tonumber(MobSniperDB.scanInterval) or 0.5
        if interval < 0.2 then interval = 0.2 end
        scanTicker = C_Timer.NewTicker(interval, NS.ScanNearbyUnits)
    end
end

-- Event driver
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("PLAYER_TARGET_CHANGED")
eventFrame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
eventFrame:RegisterEvent("NAME_PLATE_UNIT_ADDED")
eventFrame:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
eventFrame:RegisterEvent("UNIT_NAME_UPDATE")
eventFrame:RegisterEvent("UNIT_TARGET")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("GROUP_ROSTER_UPDATE")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("CVAR_UPDATE")
eventFrame:RegisterEvent("CHAT_MSG_ADDON")
pcall(eventFrame.RegisterEvent, eventFrame, "FORBIDDEN_NAME_PLATE_UNIT_ADDED")
pcall(eventFrame.RegisterEvent, eventFrame, "FORBIDDEN_NAME_PLATE_UNIT_REMOVED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_SOFT_INTERACT_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_SOFT_ENEMY_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_SOFT_FRIEND_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "USER_WAYPOINT_UPDATED")

local questSyncTimer = nil
function NS.OnSpawnNameIndexReady()
    if not MobSniperDB then return end
    if NS.DB and NS.DB.InvalidateQuestTargetsMetaCache then
        NS.DB.InvalidateQuestTargetsMetaCache()
    end
    if NS.OnNameIndexReadyUI then
        NS.OnNameIndexReadyUI()
    end
    if #NS.GetWatchList() == 0 then return end
    RebuildLookup()
    if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
    if NS.RefreshWatchListUI then NS.RefreshWatchListUI() end
    if NS.RefreshSideMap then NS.RefreshSideMap() end
    if NS.Map and NS.Map.RefreshPins then
        if C_Timer and C_Timer.After then C_Timer.After(0, NS.Map.RefreshPins) else NS.Map.RefreshPins() end
    end
end

local function BroadcastQuestProgress()
    questSyncTimer = nil
    local channel = GetGroupChatChannel()
    if not channel or IsChatLocked() or not NS.DB or not NS.DB.GetLocalQuestProgressForSync then return end
    local rows = NS.DB.GetLocalQuestProgressForSync()
    for i = 1, math.min(#rows, 25) do
        local r = rows[i]
        SafeSendAddonMsg("QP|" .. tostring(r.questID) .. "|" .. r.packed, channel)
    end
end

local function ScheduleQuestProgressSync(delay)
    if not (IsInGroup and IsInGroup()) then return end
    if questSyncTimer then
        questSyncTimer:Cancel()
        questSyncTimer = nil
    end
    if C_Timer and C_Timer.NewTimer then
        questSyncTimer = C_Timer.NewTimer(delay or 1.5, BroadcastQuestProgress)
    else
        BroadcastQuestProgress()
    end
end

local function HandleLiveUnitEvent(unitToken)
    if not unitToken or IsSecret(unitToken) then return false end
    local ok, n, isP, sName = pcall(CheckUnit, unitToken)
    if not ok or not n then return false end
    NS.currentNearbyMob = n
    NS.currentNearbyIsPlayer = isP and true or false
    if isP then
        local low = string.lower(n)
        local exists = false
        for _, p in ipairs(NS.currentNearbyPlayers) do
            if p.name and string.lower(p.name) == low then exists = true; break end
        end
        if not exists then
            table.insert(NS.currentNearbyPlayers, 1, { name = n, shortName = sName })
        end
    end
    NS.UpdateSecureButton()
    if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
    return true
end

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
        local myFullName = GetBestUnitName("player")
        local shortSender = sender and sender:match("^([^%-]+)") or sender
        if not msg or not shortSender then return end
        if (myName and shortSender == myName) or (myFullName and shortSender == myFullName) then return end
        local kind, mobName, guid = strsplit("|", msg or "")
        if kind == "MARK" and mobName and mobName ~= "" then
            local key = (guid and guid ~= "") and guid or mobName
            local now = GetTime()
            if not alertedGUIDs[key] or (now - alertedGUIDs[key]) > ALERT_COOLDOWN then
                alertedGUIDs[key] = now
                local npcID = ExtractNPCIDFromGUID(guid) or (NS.DB and NS.DB.GetMobNPCID(mobName))
                NS.lastSpottedMob = { name = mobName, time = now, source = shortSender, npcID = npcID }
                if MobSniperDB.soundAlert then
                    PlayBell()
                end
                if NS.FlashTargetButton then
                    pcall(NS.FlashTargetButton, mobName, npcID, nil)
                end
                if MobSniperDB.showBanner ~= false and NS.ShowAlertBanner then
                    pcall(NS.ShowAlertBanner, mobName .. " (" .. (shortSender or "Party") .. ")", npcID, nil)
                end
                pcall(NS.RecordRecentSnipe, mobName, { kind = "spotted", npcID = npcID, source = shortSender })
            end
        elseif kind == "QP" and mobName and guid and NS.DB and NS.DB.RecordTeammateQuestProgress then
            local qid = tonumber(mobName)
            if qid and qid > 0 then
                local objMap = {}
                for idxStr, fStr, rStr in string.gmatch(guid, "(%d+):(%d+)/(%d+)") do
                    local oi = tonumber(idxStr)
                    if oi then
                        objMap[oi] = { fulfilled = tonumber(fStr) or 0, required = tonumber(rStr) or 1 }
                    end
                end
                if next(objMap) then
                    NS.DB.RecordTeammateQuestProgress(shortSender, qid, objMap)
                end
            end
        elseif kind == "QREQ" then
            ScheduleQuestProgressSync(0.6)
        end
    elseif event == "PLAYER_LOGIN" then
        if NS.CreateUI then
            NS.CreateUI()
        end
        NS.UpdateButtonClickRegistration()
        NS.UpdateSecureButton()
        NS.RestartScanner()
        HookGroundTooltipRadar()
        if MobSniperDB.objectGlow then
            NS.ApplyObjectGlowCVars(true, true)
        end
        SeedActiveNameplates()
        if MobSniperDB.autoScan and (NS.HasTargetableWatchedMob() or (NS.IsPlayerFilterActive and NS.IsPlayerFilterActive())) then
            NS.BoostNameplateDistance()
            WarnMobNameplatesIfNeeded()
        end
        if NS.Map and NS.Map.Init then
            NS.Map.Init()
        end
        -- Poll until QuestieDB finishes async startup after /reload (can take 2-8s with heavy addons)
        -- and also nudge the floating minibar 3D portrait once the 3D viewport is live after PLAYER_LOGIN
        if C_Timer and C_Timer.After then
            C_Timer.After(0.6, function()
                if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
                if NS.ScanNearbyUnits then NS.ScanNearbyUnits() end
            end)
            local function WarmAfterLogin(attempt)
                local ready = NS.DB and NS.DB.HasQuestie and NS.DB.HasQuestie()
                if ready then
                    if NS.DB and NS.DB.WarmSpawnNameIndexes then
                        NS.DB.WarmSpawnNameIndexes()
                    end
                    RebuildLookup()
                    if NS.OnNameIndexReadyUI then NS.OnNameIndexReadyUI() end
                    if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
                    if NS.RefreshWatchListUI then NS.RefreshWatchListUI() end
                    if NS.Map and NS.Map.RefreshPins then NS.Map.RefreshPins() end
                    return
                end
                if attempt < 15 then
                    C_Timer.After(1.0, function() WarmAfterLogin(attempt + 1) end)
                end
            end
            C_Timer.After(0.9, function() WarmAfterLogin(1) end)
        end
        local qStatus = NS.DB.HasQuestie() and "|cff00ff00Questie DB linked|r" or "|cffffaa00Quest Log + Manual mode|r"
        Print("Loaded for WoW: Forever (" .. qStatus .. "). Type |cffffd100/mobsniper|r or |cffffd100/ms|r to open.")
    elseif event == "PLAYER_ENTERING_WORLD" then
        for u in pairs(activeNameplates) do
            if SafeBool(UnitExists(u), nil) == false then
                activeNameplates[u] = nil
                activeSpottedTokens[u] = nil
            end
        end
        SeedActiveNameplates()
        if MobSniperDB and MobSniperDB.autoScan and (NS.HasTargetableWatchedMob() or (NS.IsPlayerFilterActive and NS.IsPlayerFilterActive())) then
            NS.BoostNameplateDistance()
        end
        if NS.ScanNearbyUnits then
            NS.ScanNearbyUnits()
            if C_Timer and C_Timer.After then
                C_Timer.After(0.5, NS.ScanNearbyUnits)
            end
        end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if pendingMacroUpdate then
            NS.UpdateSecureButton()
        end
        if pendingClickRegUpdate then
            NS.UpdateButtonClickRegistration()
        end
        if pendingVisibilityUpdate then
            NS.UpdateButtonVisibility()
        end
        if pendingNameplateBoost then
            NS.BoostNameplateDistance()
        end
        if pendingObjectGlowApply ~= nil then
            local wantGlow = pendingObjectGlowApply
            pendingObjectGlowApply = nil
            NS.ApplyObjectGlowCVars(wantGlow, true)
        end
    elseif event == "NAME_PLATE_UNIT_ADDED" or event == "FORBIDDEN_NAME_PLATE_UNIT_ADDED" then
        local unitToken = SafeString(arg1)
        if unitToken then
            activeNameplates[unitToken] = true
            if not MobSniperDB or MobSniperDB.autoScan ~= false then
                HandleLiveUnitEvent(unitToken)
            end
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" or event == "FORBIDDEN_NAME_PLATE_UNIT_REMOVED" then
        local unitToken = SafeString(arg1)
        if unitToken then
            activeNameplates[unitToken] = nil
            activeSpottedTokens[unitToken] = nil
        end
    elseif event == "UNIT_NAME_UPDATE" then
        local unitToken = SafeString(arg1)
        if unitToken and (not MobSniperDB or MobSniperDB.autoScan ~= false) then
            local isPlate = IsNameplateToken(unitToken)
            if isPlate then
                activeNameplates[unitToken] = true
            end
            if isPlate or activeNameplates[unitToken] or unitToken == "target" or unitToken == "mouseover" or unitToken == "focus" or unitToken == "softenemy" or unitToken == "softfriend" or unitToken == "softinteract" then
                HandleLiveUnitEvent(unitToken)
            end
        end
    elseif event == "UNIT_TARGET" then
        local src = SafeString(arg1)
        if src and (not MobSniperDB or MobSniperDB.autoScan ~= false) then
            if src == "pet" or src == "target" or src == "focus" or string.sub(src, 1, 5) == "party" or string.sub(src, 1, 4) == "raid" then
                HandleLiveUnitEvent(src .. "target")
            end
        end
    elseif event == "PLAYER_TARGET_CHANGED" or event == "UPDATE_MOUSEOVER_UNIT" or event == "PLAYER_SOFT_INTERACT_CHANGED" or event == "PLAYER_SOFT_ENEMY_CHANGED" or event == "PLAYER_SOFT_FRIEND_CHANGED" then
        local unitToken = (event == "PLAYER_TARGET_CHANGED" and "target")
            or (event == "UPDATE_MOUSEOVER_UNIT" and "mouseover")
            or (event == "PLAYER_SOFT_ENEMY_CHANGED" and "softenemy")
            or (event == "PLAYER_SOFT_FRIEND_CHANGED" and "softfriend")
            or "softinteract"
        local matched = HandleLiveUnitEvent(unitToken)
        if not matched and event == "PLAYER_SOFT_INTERACT_CHANGED" then
            pcall(NS.CheckWorldTooltipObject)
        end
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        if NS.Map and NS.Map.RefreshPins then
            NS.Map.RefreshPins()
        end
        if NS.RefreshSideMap then
            NS.RefreshSideMap()
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        local channel = GetGroupChatChannel()
        if channel then
            SafeSendAddonMsg("QREQ", channel)
            ScheduleQuestProgressSync(1.2)
        else
            pendingCallout = nil
            if NS.DB and NS.DB.ClearTeammateQuestProgress then
                NS.DB.ClearTeammateQuestProgress()
            end
        end
    elseif event == "QUEST_LOG_UPDATE" then
        if NS.DB and NS.DB.InvalidateActiveQuestCache then
            NS.DB.InvalidateActiveQuestCache()
        end
        if NS.OnQuestLogUpdate then
            NS.OnQuestLogUpdate()
        end
        if IsInGroup and IsInGroup() then
            ScheduleQuestProgressSync(1.5)
        end
    elseif event == "USER_WAYPOINT_UPDATED" then
        if NS.Map and NS.Map.OnUserWaypointUpdated then
            NS.Map.OnUserWaypointUpdated()
        end
    elseif event == "CVAR_UPDATE" and arg1 == "ActionButtonUseKeyDown" then
        NS.UpdateButtonClickRegistration()
    elseif event == "CVAR_UPDATE" and (arg1 == "nameplateShowFriends" or arg1 == "nameplateShowEnemies" or arg1 == "nameplateShowAll" or arg1 == "nameplateShowEnemyMinus" or arg1 == "nameplateMaxDistance") then
        if NS.UpdateButtonVisuals then NS.UpdateButtonVisuals() end
        if NS.RefreshWatchListUI then NS.RefreshWatchListUI() end
        if NS.RefreshPlayerFilterUI then NS.RefreshPlayerFilterUI() end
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
    elseif cmd == "target" and rest == "" then
        if NS.OpenTargetActions then NS.OpenTargetActions() end
    elseif cmd == "announce" then
        DraftGroupCallout(rest)
    elseif cmd == "clear" then
        NS.ClearWatchList()
    elseif cmd == "show" then
        MobSniperDB.showButton = true
        NS.UpdateButtonVisibility()
        if NS.RefreshOptionCheckboxes then NS.RefreshOptionCheckboxes() end
    elseif cmd == "hide" then
        MobSniperDB.showButton = false
        NS.UpdateButtonVisibility()
        if NS.RefreshOptionCheckboxes then NS.RefreshOptionCheckboxes() end
    elseif cmd == "banner" then
        MobSniperDB.showBanner = not (MobSniperDB.showBanner ~= false)
        if NS.RefreshOptionCheckboxes then NS.RefreshOptionCheckboxes() end
        if not MobSniperDB.showBanner and NS.HideAlertBanner then NS.HideAlertBanner() end
        Print("On-screen FOUND alert popup " .. (MobSniperDB.showBanner and "|cff22ff77ON|r." or "|cffaaaaaaOFF|r."))
    elseif cmd == "reset" then
        if NS.ResetPositions then NS.ResetPositions() end
    elseif cmd == "pin" then
        if NS.Map then
            if rest ~= "" then
                NS.Map.PinNearestForMob(rest)
            else
                NS.Map.PinNearestFromWatchList()
            end
        end
    elseif cmd == "unpin" or cmd == "clearpin" then
        if NS.Map and NS.Map.ClearWaypoint then
            NS.Map.ClearWaypoint()
        end
    elseif cmd == "skip" then
        NS.IgnorePlayer(rest ~= "" and rest or nil)
    elseif cmd == "unskip" then
        if rest ~= "" then
            NS.UnignorePlayer(rest)
        else
            NS.ClearIgnoredPlayers()
        end
    elseif cmd == "map" then
        if NS.Map then
            if rest ~= "" then
                NS.Map.OpenWorldMapToMob(rest)
            else
                local list = NS.GetWatchList()
                NS.Map.OpenWorldMapToMob(list and list[1] or nil)
            end
        end
    elseif cmd == "plates" then
        NS.EnableOptimalMobNameplates()
    elseif cmd == "debug" then
        local m = NS.targetBtn and NS.targetBtn:GetAttribute("macrotext1") or ""
        local plateCount, npcIDCount = 0, 0
        for _ in pairs(activeNameplates) do plateCount = plateCount + 1 end
        for _ in pairs(watchNPCIDLookup) do npcIDCount = npcIDCount + 1 end
        Print(string.format(
            "autoScan=%s, ticker=%s, activePlates=%d, watchNPCIDs=%d, plates(enemies=%s all=%s minus=%s friends=%s dist=%s), soft(enemy=%s interact=%s)",
            tostring(MobSniperDB.autoScan), tostring(scanTicker ~= nil), plateCount, npcIDCount,
            tostring(SafeGetCVar("nameplateShowEnemies")), tostring(SafeGetCVar("nameplateShowAll")),
            tostring(SafeGetCVar("nameplateShowEnemyMinus")), tostring(SafeGetCVar("nameplateShowFriends")),
            tostring(SafeGetCVar("nameplateMaxDistance")),
            tostring(SafeGetCVar("SoftTargetEnemy")), tostring(SafeGetCVar("SoftTargetInteract"))
        ))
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
