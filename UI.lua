local addonName, NS = ...

--------------------------------------------------------------------------------
-- EllesmereUI-Friendly Flat Modern Theme
--------------------------------------------------------------------------------
local FLAT_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Buttons\\WHITE8x8",
    edgeSize = 1,
}

local SUBROW_BACKDROP = {
    bgFile = "Interface\\Buttons\\WHITE8x8",
}

local BG_MAIN   = { 0.055, 0.060, 0.075, 0.95 }
local BG_PANEL  = { 0.040, 0.044, 0.056, 0.92 }
local BG_ROW    = { 0.085, 0.092, 0.112, 0.92 }
local BG_ROW_HL = { 0.125, 0.135, 0.165, 0.96 }
local BG_SUB    = { 0.065, 0.070, 0.088, 0.92 }
local BG_BTN    = { 0.120, 0.128, 0.155, 1.00 }
local BG_BTN_HL = { 0.180, 0.195, 0.235, 1.00 }
local BG_INPUT  = { 0.035, 0.038, 0.050, 1.00 }

local BORDER_DIM  = { 0.18, 0.19, 0.24, 1.0 }
local BORDER_SOFT = { 0.26, 0.28, 0.34, 1.0 }
local SPOT_GREEN  = { 0.15, 0.95, 0.45, 1.0 }
local WARN_AMBER  = { 1.00, 0.58, 0.15, 1.0 }

local RAID_MARK_NAMES = { "Star", "Circle", "Diamond", "Triangle", "Moon", "Square", "Cross", "Skull" }
local function GetRaidMarkTexture(idx)
    if type(idx) == "number" and idx >= 1 and idx <= 8 then
        return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. tostring(math.floor(idx))
    end
    return nil
end

local function GetAccentColor()
    local _, classToken = UnitClass("player")
    if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        return c.r, c.g, c.b
    end
    return 0.25, 0.85, 0.55
end

local TAG_COLORS = {
    ACTIVE   = "|cff44ddff",
    QUEST    = "|cffffd100",
    ITEM     = "|cff44ff44",
    MOB      = "|cffff8844",
    OBJECT   = "|cff44ffcc",
    CUSTOM   = "|cffcc88ff",
    PRESET   = "|cff00ff88",
    FAV      = "|cffffd100",
    RECENT   = "|cff22ff77",
    RECENT_O = "|cff44ffcc",
    RECENT_W = "|cff66ccff",
}

local ICON_SNIPER = 132222
local ICON_SKULL  = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local ICON_STAR   = 137002
local ICON_BOOK   = 133738
local ICON_OBJECT = 132594

local currentMode = "ALL"
local currentResults = {}
local expandedKeys = {}
local collapsedQuestAreas = {}
local questAreaRowPool = {}
local questAreaSearchKey
local headerRowPool = {}
local subRowPool = {}
local activeCheckboxes = {} -- { cb = CheckButton, mobName = string }
local watchRows = {}
local tabButtons = {}
local optionCheckboxes = {} -- [dbKey] = CheckButton

local flashTimer = 0
local flashMobName = nil
local bannerTimer = 0
local uiTickAccum = 0
local searchDebounceTimer = nil

local mainFrame, searchBox, searchPlaceholder, searchClearBtn, favSearchBtn, resultsScroll, resultsContent, playerFilterPanel, watchScroll, watchContent, watchHeader, watchPlayerBox, alertBanner, previewCard, copyFrame, effectEditorFrame, effectRadarFrame, clearRecentBtn, tipText, mapToggleBtn, objGlowBtn, objPinBtn, effectRadarBtn

local CLASS_ICON_TEXTURE = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local PLAYER_CLASSES = {
    { file = "WARRIOR", name = "Warrior", hex = "|cffc79c6e", r = 0.78, g = 0.61, b = 0.43, tc = { 0.00, 0.25, 0.00, 0.25 } },
    { file = "PALADIN", name = "Paladin", hex = "|cfff58cba", r = 0.96, g = 0.55, b = 0.73, tc = { 0.00, 0.25, 0.50, 0.75 } },
    { file = "HUNTER",  name = "Hunter",  hex = "|cffabd473", r = 0.67, g = 0.83, b = 0.45, tc = { 0.00, 0.25, 0.25, 0.50 } },
    { file = "ROGUE",   name = "Rogue",   hex = "|cfffff569", r = 1.00, g = 0.96, b = 0.41, tc = { 0.496, 0.742, 0.00, 0.25 } },
    { file = "PRIEST",  name = "Priest",  hex = "|cffffffff", r = 1.00, g = 1.00, b = 1.00, tc = { 0.496, 0.742, 0.25, 0.50 } },
    { file = "SHAMAN",  name = "Shaman",  hex = "|cff0070de", r = 0.00, g = 0.44, b = 0.87, tc = { 0.25, 0.496, 0.25, 0.50 } },
    { file = "MAGE",    name = "Mage",    hex = "|cff69ccf0", r = 0.41, g = 0.80, b = 0.94, tc = { 0.25, 0.496, 0.00, 0.25 } },
    { file = "WARLOCK", name = "Warlock", hex = "|cff9482c9", r = 0.58, g = 0.51, b = 0.79, tc = { 0.742, 0.988, 0.25, 0.50 } },
    { file = "DRUID",   name = "Druid",   hex = "|cffff7d0a", r = 1.00, g = 0.49, b = 0.04, tc = { 0.742, 0.988, 0.00, 0.25 } },
}
local PLAYER_CLASS_BY_FILE = {}
for _, c in ipairs(PLAYER_CLASSES) do PLAYER_CLASS_BY_FILE[c.file] = c end

local function ApplyClassIcon(tex, classFile)
    if not tex or not classFile then return false end
    local tc = (CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[classFile]) or (PLAYER_CLASS_BY_FILE[classFile] and PLAYER_CLASS_BY_FILE[classFile].tc)
    if not tc then return false end
    tex:SetTexture(CLASS_ICON_TEXTURE)
    tex:SetTexCoord(tc[1] + 0.015, tc[2] - 0.015, tc[3] + 0.015, tc[4] - 0.015)
    return true
end
local UpdateTabVisuals
local lastBtnModelKey = nil
local lastBtnLoadTime = 0
local lastBtnRetryCount = 0
local activeResultModelRows = {} -- { frame = row, model = PlayerModel, fallback = Texture, npcID = number, topY = number, botY = number }
local activeWatchModelRows = {}

-- Side panel (3D Model + Live Zone Spawn Map) state
local sideState = {
    mode = "WATCH",   -- WATCH, MOB, or ITEM
    locked = false,   -- when true, hovering other rows won't overwrite the inspected mob
    mobName = nil,
    npcID = nil,
    objectID = nil,
    isObject = false,
    zones = {},       -- list of { uiMapID, zoneName, entries = {...}, spawnTotal = n }
    zoneIdx = 1,
}

--------------------------------------------------------------------------------
-- Flat Widget Helpers (EllesmereUI / ElvUI compatible)
--------------------------------------------------------------------------------
local function SetFlatBackdrop(frame, bg, border)
    frame:SetBackdrop(FLAT_BACKDROP)
    frame:SetBackdropColor(bg[1], bg[2], bg[3], bg[4] or 1)
    frame:SetBackdropBorderColor(border[1], border[2], border[3], border[4] or 1)
end

local function CreateFlatButton(parent, width, height, text)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    SetFlatBackdrop(btn, BG_BTN, BORDER_SOFT)

    local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fs:SetText(text or "")
    btn.text = fs

    function btn:SetText(t)
        self.text:SetText(t or "")
    end

    btn.isSelected = false
    function btn:SetSelected(selected)
        self.isSelected = selected and true or false
        local r, g, b = GetAccentColor()
        if self.isSelected then
            self:SetBackdropColor(r * 0.22, g * 0.22, b * 0.22, 1)
            self:SetBackdropBorderColor(r, g, b, 1)
        else
            self:SetBackdropColor(BG_BTN[1], BG_BTN[2], BG_BTN[3], BG_BTN[4])
            self:SetBackdropBorderColor(BORDER_SOFT[1], BORDER_SOFT[2], BORDER_SOFT[3], BORDER_SOFT[4])
        end
    end

    btn:SetScript("OnEnter", function(self)
        local r, g, b = GetAccentColor()
        if not self.isSelected then
            self:SetBackdropColor(BG_BTN_HL[1], BG_BTN_HL[2], BG_BTN_HL[3], BG_BTN_HL[4])
            self:SetBackdropBorderColor(r, g, b, 0.85)
        end
    end)

    btn:SetScript("OnLeave", function(self)
        self:SetSelected(self.isSelected)
    end)

    return btn
end

local function CreateFlatCheckbox(parent, size)
    size = size or 16
    local cb = CreateFrame("Button", nil, parent, "BackdropTemplate")
    cb:SetSize(size, size)
    SetFlatBackdrop(cb, BG_INPUT, BORDER_SOFT)

    local fill = cb:CreateTexture(nil, "OVERLAY")
    fill:SetPoint("TOPLEFT", cb, "TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", -3, 3)
    local r, g, b = GetAccentColor()
    fill:SetColorTexture(r, g, b, 1)
    fill:Hide()
    cb.fill = fill
    cb.checked = false

    function cb:SetChecked(val)
        self.checked = val and true or false
        if self.checked then
            local cr, cg, cbCol = GetAccentColor()
            self.fill:SetColorTexture(cr, cg, cbCol, 1)
            self.fill:Show()
            self:SetBackdropBorderColor(cr, cg, cbCol, 0.9)
        else
            self.fill:Hide()
            self:SetBackdropBorderColor(BORDER_SOFT[1], BORDER_SOFT[2], BORDER_SOFT[3], BORDER_SOFT[4])
        end
    end

    function cb:GetChecked()
        return self.checked
    end

    cb:SetScript("OnEnter", function(self)
        local cr, cg, cbCol = GetAccentColor()
        self:SetBackdropBorderColor(cr, cg, cbCol, 1)
    end)

    cb:SetScript("OnLeave", function(self)
        self:SetChecked(self.checked)
    end)

    return cb
end

--------------------------------------------------------------------------------
-- Save Watch List Popup
--------------------------------------------------------------------------------
StaticPopupDialogs["MOBSNIPER_SAVE_LIST"] = {
    text = "Enter a name for this Target Watch List:",
    button1 = "Save",
    button2 = "Cancel",
    hasEditBox = true,
    maxLetters = 40,
    OnShow = function(self)
        local eb = self.EditBox or self.editBox
        if eb then
            local list = NS.GetWatchList()
            local defName = (list and list[1]) and (list[1] .. " List") or "My Target List"
            eb:SetText(defName)
            eb:HighlightText()
            eb:SetFocus()
        end
    end,
    OnAccept = function(self)
        local eb = self.EditBox or self.editBox
        local name = eb and eb:GetText() or ""
        if NS.SaveWatchListPreset(name) and NS.RefreshCurrentView then
            NS.RefreshCurrentView()
        end
    end,
    EditBoxOnEnterPressed = function(self)
        local parent = self:GetParent()
        local name = self:GetText() or ""
        if NS.SaveWatchListPreset(name) and NS.RefreshCurrentView then
            NS.RefreshCurrentView()
        end
        parent:Hide()
    end,
    EditBoxOnEscapePressed = function(self)
        self:GetParent():Hide()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

StaticPopupDialogs["MOBSNIPER_SAVE_PLAYER_PRESET"] = {
    text = "Enter a name for this Player Radar preset:",
    button1 = "Save",
    button2 = "Cancel",
    hasEditBox = true,
    maxLetters = 40,
    OnShow = function(self)
        local eb = self.EditBox or self.editBox
        if eb then
            local defName = (NS.GetPlayerFilterSummary and NS.GetPlayerFilterSummary()) or "Player Radar"
            if #defName > 36 then defName = "Player Radar" end
            eb:SetText(defName)
            eb:HighlightText()
            eb:SetFocus()
        end
    end,
    OnAccept = function(self)
        local eb = self.EditBox or self.editBox
        local name = eb and eb:GetText() or ""
        if NS.SavePlayerFilterPreset and NS.SavePlayerFilterPreset(name) and NS.RefreshCurrentView then
            NS.RefreshCurrentView()
        end
    end,
    EditBoxOnEnterPressed = function(self)
        local parent = self:GetParent()
        local name = self:GetText() or ""
        if NS.SavePlayerFilterPreset and NS.SavePlayerFilterPreset(name) and NS.RefreshCurrentView then
            NS.RefreshCurrentView()
        end
        parent:Hide()
    end,
    EditBoxOnEscapePressed = function(self)
        self:GetParent():Hide()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

--------------------------------------------------------------------------------
-- 3D Creature / Player Portrait Helper (handles async OnModelLoaded & hidden->shown reloads)
--------------------------------------------------------------------------------
local function ApplyModelCamera(model)
    if not model then return end
    if model._msZoom ~= nil then
        pcall(model.SetPortraitZoom, model, model._msZoom)
    end
    if model._msCamScale ~= nil then
        pcall(model.SetCamDistanceScale, model, model._msCamScale)
    end
    if model._msPosY ~= nil or model._msPosZ ~= nil then
        pcall(model.SetPosition, model, 0, model._msPosY or 0, model._msPosZ or 0)
    end
    if model._msFacing ~= nil then
        pcall(model.SetFacing, model, model._msFacing)
    end
end

local function EnsureModelLoadedHook(model)
    if not model or model._msHooked then return end
    model._msHooked = true
    model:HookScript("OnModelLoaded", function(self)
        self._msLoaded = true
        ApplyModelCamera(self)
        if self._msFallback then
            self._msFallback:Hide()
        end
    end)
end

local function ApplyPortraitModel(model, fallbackTex, npcID, unit, zoom, camScale, facing)
    if not model then return false end
    zoom = (zoom ~= nil) and zoom or 0.70

    local hasUnit = NS.SafeUnitExists and NS.SafeUnitExists(unit)
        and not (NS.IsUnitIdentitySecret and NS.IsUnitIdentitySecret(unit))
    local hasNPC = (type(npcID) == "number" and npcID > 0)
    if not hasUnit and not hasNPC then
        model._msLoadSeq = (model._msLoadSeq or 0) + 1
        model._msLoaded = false
        model._msFallback = nil
        model:Hide()
        if fallbackTex then fallbackTex:Show() end
        return false
    end

    EnsureModelLoadedHook(model)
    model._msLoadSeq = (model._msLoadSeq or 0) + 1
    local seq = model._msLoadSeq
    model._msLoaded = false
    model._msZoom = zoom
    model._msCamScale = camScale
    model._msFacing = facing
    model._msFallback = fallbackTex

    local wasVisible = model:IsVisible()
    model:Show()
    -- Keep fallback visible until OnModelLoaded confirms the 3D asset is ready (prevents blank squares)
    if fallbackTex then fallbackTex:Show() end

    local function checkLoaded()
        local okId, fileID = pcall(model.GetModelFileID, model)
        if okId and not (issecretvalue and issecretvalue(fileID)) and type(fileID) == "number" and fileID > 0 then
            model._msLoaded = true
            ApplyModelCamera(model)
            if fallbackTex then fallbackTex:Hide() end
            return true
        end
        return false
    end

    local function loadNow(isRetry)
        if model._msLoadSeq ~= seq or not model:IsShown() then return end
        if isRetry and (model._msLoaded or checkLoaded()) then return end
        pcall(model.ClearModel, model)
        local ok = false
        if hasUnit and NS.SafeUnitExists and NS.SafeUnitExists(unit)
            and not (NS.IsUnitIdentitySecret and NS.IsUnitIdentitySecret(unit)) then
            ok = pcall(model.SetUnit, model, unit)
        end
        if not ok and hasNPC then
            ok = pcall(model.SetCreature, model, npcID)
        end
        if ok then
            ApplyModelCamera(model)
            -- If model was already cached in GPU memory, GetModelFileID returns non-nil immediately
            if not checkLoaded() and not isRetry and C_Timer and C_Timer.After then
                -- Right after /reload, WoW's PlayerModel viewport may ignore the very first SetCreature call
                C_Timer.After(0.55, function() loadNow(true) end)
            end
        else
            model:Hide()
            if fallbackTex then fallbackTex:Show() end
        end
    end

    if wasVisible or not (C_Timer and C_Timer.After) then
        loadNow(false)
    else
        -- Defer 1 frame when transitioning hidden -> visible so PlayerModel viewport rect is finalized
        C_Timer.After(0, function() loadNow(false) end)
    end
    return true
end

--------------------------------------------------------------------------------
-- Docked Interactive Side Panel: Interactive 3D Model + Live Zone Spawn Map
--------------------------------------------------------------------------------
local PREVIEW_DEFAULT_FACING = 0
local PREVIEW_DEFAULT_CAM = 1.25
local PREVIEW_MIN_CAM = 0.55 -- ~2.3x zoomed in
local PREVIEW_MAX_CAM = 2.40 -- ~0.5x zoomed out
local PREVIEW_MAX_PAN_Y = 1.6
local PREVIEW_MAX_PAN_Z = 2.4

local function UpdatePreviewModelUI(card)
    if not card then return end
    local cam = card.camScale or PREVIEW_DEFAULT_CAM
    local ratio = PREVIEW_DEFAULT_CAM / cam
    if card.modelZoomLabel then
        card.modelZoomLabel:SetText(string.format("%.1fx", ratio))
    end
end

local function SetPreviewModelView(card, facing, camScale, posY, posZ)
    if not card or not card.model then return end
    local TWO_PI = math.pi * 2
    if facing ~= nil then
        card.facing = facing % TWO_PI
        card.model._msFacing = card.facing
        pcall(card.model.SetFacing, card.model, card.facing)
    end
    if camScale ~= nil then
        card.camScale = math.max(PREVIEW_MIN_CAM, math.min(PREVIEW_MAX_CAM, camScale))
        card.model._msCamScale = card.camScale
        pcall(card.model.SetCamDistanceScale, card.model, card.camScale)
    end
    if posY ~= nil or posZ ~= nil then
        if posY ~= nil then
            card.posY = math.max(-PREVIEW_MAX_PAN_Y, math.min(PREVIEW_MAX_PAN_Y, posY))
        end
        if posZ ~= nil then
            card.posZ = math.max(-PREVIEW_MAX_PAN_Z, math.min(PREVIEW_MAX_PAN_Z, posZ))
        end
        card.model._msPosY = card.posY or 0
        card.model._msPosZ = card.posZ or 0
        pcall(card.model.SetPosition, card.model, 0, card.model._msPosY, card.model._msPosZ)
    end
    UpdatePreviewModelUI(card)
end

local function RenderSidePanelState()
    if not previewCard or not mainFrame then return end
    if not mainFrame:IsShown() or not MobSniperDB or not MobSniperDB.showSidePanel then
        previewCard:Hide()
        return
    end

    previewCard:ClearAllPoints()
    previewCard:SetPoint("TOPLEFT", mainFrame, "TOPRIGHT", 6, 0)
    previewCard:Show()

    local zones = sideState.zones or {}
    if #zones == 0 then
        sideState.zoneIdx = 1
    elseif sideState.zoneIdx < 1 then
        sideState.zoneIdx = #zones
    elseif sideState.zoneIdx > #zones then
        sideState.zoneIdx = 1
    end

    local curZone = zones[sideState.zoneIdx]

    -- Top 3D preview header & model
    if sideState.mode == "MOB" and sideState.mobName then
        local hex = (NS.GetMobColorHex and NS.GetMobColorHex(sideState.mobName)) or "|cffffffff"
        local tag = sideState.isSpot and " |cff66ccff[Location]|r"
            or (sideState.isObject and " |cff44ffcc[Object]|r" or (NS.DB and NS.DB.GetMobRankTag(sideState.mobName) or ""))
        local lockTag = sideState.locked and " |cff88ffaa[Pinned View]|r" or ""
        previewCard.label:SetText(hex .. sideState.mobName .. "|r" .. tag .. lockTag)
        local npcID = (not sideState.isObject and not sideState.isSpot) and (sideState.npcID or (NS.DB and NS.DB.GetMobNPCID(sideState.mobName))) or nil
        local liveUnit = (not sideState.isObject and not sideState.isSpot and (not npcID or npcID <= 0) and NS.FindLiveUnitForName)
            and NS.FindLiveUnitForName(sideState.mobName) or nil
        local modelKey = (npcID and npcID > 0) and npcID or (liveUnit and ("unit:" .. string.lower(sideState.mobName))) or nil
        if modelKey then
            previewCard.noModelText:Hide()
            if previewCard.modelOverlay then previewCard.modelOverlay:Show() end
            if previewCard._lastModelID ~= modelKey or not previewCard.model:IsShown() then
                previewCard._lastModelID = modelKey
                previewCard.facing = PREVIEW_DEFAULT_FACING
                previewCard.camScale = PREVIEW_DEFAULT_CAM
                previewCard.posY = 0
                previewCard.posZ = 0
                previewCard.model._msPosY = 0
                previewCard.model._msPosZ = 0
                ApplyPortraitModel(previewCard.model, nil, npcID, liveUnit, 0, PREVIEW_DEFAULT_CAM, PREVIEW_DEFAULT_FACING)
                UpdatePreviewModelUI(previewCard)
            end
        else
            previewCard._lastModelID = nil
            previewCard.model:Hide()
            if previewCard.modelOverlay then previewCard.modelOverlay:Hide() end
            if sideState.isSpot then
                previewCard.noModelText:SetText("|cff66ccffQuest Location|r\n\nClick Pin Nearest or any marker\nbelow to drop a 3D Waypoint Pin!")
            elseif sideState.isObject then
                previewCard.noModelText:SetText("|cff44ffccGround Object / Cache|r\n\nHover in-world to trigger Radar\n& auto-drop a 3D Waypoint Pin!\n\nClick any square below to pin.")
            else
                previewCard.noModelText:SetText("Custom / player target\n(3D model loads when nearby or targeted)")
            end
            previewCard.noModelText:Show()
        end
    elseif sideState.mode == "ITEM" and sideState.item then
        previewCard.label:SetText((sideState.item.title or "Item") .. (sideState.locked and " |cff88ffaa[Pinned View]|r" or ""))
        previewCard._lastModelID = nil
        previewCard.model:Hide()
        if previewCard.modelOverlay then previewCard.modelOverlay:Hide() end
        local count = type(sideState.item.sources) == "table" and #sideState.item.sources or 0
        previewCard.noModelText:SetText(string.format("%d %s source%s", count, sideState.item._vendorOnly and "vendor" or "drop", count == 1 and "" or "s"))
        previewCard.noModelText:Show()
    else
        local watchList = NS.GetWatchList()
        local count = watchList and #watchList or 0
        local leadMob = (NS.lastSpottedMob and NS.IsWatchedMob(NS.lastSpottedMob.name) and NS.lastSpottedMob.name)
            or (watchList and watchList[1])
        previewCard.label:SetText(string.format("|cff00ff88Watch List Map|r |cffaaaaaa(%d mob%s)|r", count, count == 1 and "" or "s"))
        local leadID = leadMob and (NS.DB and NS.DB.GetMobNPCID(leadMob))
        local leadUnit = (leadMob and (not leadID or leadID <= 0) and NS.FindLiveUnitForName)
            and NS.FindLiveUnitForName(leadMob) or nil
        local leadKey = (leadID and leadID > 0) and leadID or (leadUnit and ("unit:" .. string.lower(leadMob))) or nil
        if leadKey then
            previewCard.noModelText:Hide()
            if previewCard.modelOverlay then previewCard.modelOverlay:Show() end
            if previewCard._lastModelID ~= leadKey or not previewCard.model:IsShown() then
                previewCard._lastModelID = leadKey
                previewCard.facing = PREVIEW_DEFAULT_FACING
                previewCard.camScale = PREVIEW_DEFAULT_CAM
                previewCard.posY = 0
                previewCard.posZ = 0
                previewCard.model._msPosY = 0
                previewCard.model._msPosZ = 0
                ApplyPortraitModel(previewCard.model, nil, leadID, leadUnit, 0, PREVIEW_DEFAULT_CAM, PREVIEW_DEFAULT_FACING)
                UpdatePreviewModelUI(previewCard)
            end
        else
            previewCard._lastModelID = nil
            previewCard.model:Hide()
            if previewCard.modelOverlay then previewCard.modelOverlay:Hide() end
            previewCard.noModelText:SetText(count == 0 and "Add mobs or hover any result\nto see 3D model & spawn map" or "Hover a mob to inspect 3D model")
            previewCard.noModelText:Show()
        end
    end

    -- Zone switcher bar
    if curZone then
        local zTitle = curZone.zoneName or "Unknown Zone"
        if #zones > 1 then
            zTitle = string.format("%s (%d/%d)", zTitle, sideState.zoneIdx, #zones)
            previewCard.prevZoneBtn:SetAlpha(1)
            previewCard.nextZoneBtn:SetAlpha(1)
        else
            previewCard.prevZoneBtn:SetAlpha(0.35)
            previewCard.nextZoneBtn:SetAlpha(0.35)
        end
        previewCard.zoneLabel:SetText(zTitle)
    else
        previewCard.zoneLabel:SetText("No spawn zones")
        previewCard.prevZoneBtn:SetAlpha(0.35)
        previewCard.nextZoneBtn:SetAlpha(0.35)
    end

    -- Use the same zoomable preview for outdoor maps and dungeon floors.
    if previewCard.miniMap then
        if curZone and (curZone.uiMapID or curZone.dungeon) then
            local pinLabel = (sideState.mode == "MOB" and sideState.mobName) or "MobSniper Watch List"
            local empty = curZone.dungeon and "Floor artwork unavailable" or "No map coordinates"
            previewCard.miniMap:RenderMap(curZone.uiMapID, curZone.entries, empty, pinLabel, curZone.dungeon ~= nil, curZone.floor, curZone.zoneOnly)
        else
            local msg
            if sideState.loading then
                msg = sideState.mode == "WATCH" and "Loading Watch List maps…" or "Loading source maps…"
            elseif sideState.mode == "ITEM" then
                msg = "No location recorded for these item sources"
            elseif sideState.mode == "MOB" then
                msg = "No location recorded for this target"
            else
                msg = #NS.GetWatchList() > 0 and "No spawn locations recorded for these targets" or "Add targets to see their spawn locations"
            end
            previewCard.miniMap:RenderMap(nil, nil, msg)
        end
    end

    -- Spawn summary line (Zone name, spawn count, nearest coords + yard distance)
    if curZone and curZone.dungeon then
        local dungeon = curZone.dungeon
        local detail = curZone.floor and string.format(" • Floor %d/%d", curZone.floorIndex, curZone.floorCount) or ""
        local targetZone = zones[sideState.targetFloor]
        local note = curZone.hint
        if not note then
            if curZone.spawnTotal > 0 then
                note = string.format("%d target marker%s on this floor", curZone.spawnTotal, curZone.spawnTotal == 1 and "" or "s")
            elseif targetZone and targetZone ~= curZone and targetZone.dungeon == dungeon then
                note = "Target floor: " .. (targetZone.zoneName or "Unknown")
            elseif dungeon.note then
                note = dungeon.note
            else
                local entTxt = NS.Dungeons and NS.Dungeons.GetEntranceText and NS.Dungeons.GetEntranceText(dungeon)
                note = entTxt and ("Dungeon-wide target • " .. entTxt) or "Dungeon-wide target (no room pin recorded)"
            end
        end
        previewCard.infoLabel:SetText((dungeon.name or "Dungeon") .. detail .. "\n" .. note)
    elseif curZone then
        if curZone.zoneOnly and (curZone.spawnTotal or 0) == 0 then
            previewCard.infoLabel:SetText(string.format("|cffdddddd%s|r • Zone-wide\n|cff888888No exact coordinates recorded in DB|r", curZone.zoneName or "Zone"))
        elseif sideState.mode == "MOB" and sideState.mobName then
            local pMap, px, py
            if NS.DB and NS.DB.GetPlayerMapCoords then
                pMap, px, py = NS.DB.GetPlayerMapCoords()
            end
            local data = NS.DB and (NS.DB.GetSpawnData and NS.DB.GetSpawnData(sideState.mobName, sideState.npcID, sideState.objectID, sideState.exact) or NS.DB.GetMobSpawnData(sideState.mobName, sideState.npcID))
            local nearest = data and NS.DB.FindNearestSpawn(data, pMap, px, py)
            local nearTxt = "Click map to pin"
            if nearest then
                local ydTxt = nearest.yards and string.format(" (~%d yds)", nearest.yards) or ""
                nearTxt = string.format("Nearest: %.1f, %.1f%s", nearest.x, nearest.y, ydTxt)
            end
            local unitNoun = sideState.isSpot and ((curZone.spawnTotal == 1) and "location" or "locations") or ((curZone.spawnTotal == 1) and "spawn" or "spawns")
            previewCard.infoLabel:SetText(string.format("|cffdddddd%s|r • %d %s\n|cff44ddff%s|r", curZone.zoneName or "Zone", curZone.spawnTotal or 0, unitNoun, nearTxt))
        else
            local nMobs = curZone.entries and #curZone.entries or 0
            previewCard.infoLabel:SetText(string.format("|cffdddddd%s|r • %d target%s (%d spawns)\n|cff888888Scroll: Zoom • Drag: Pan • Click: Pin|r", curZone.zoneName or "Zone", nMobs, nMobs == 1 and "" or "s", curZone.spawnTotal or 0))
        end
    else
        previewCard.infoLabel:SetText("|cff888888Hover a mob or object • Click map to pin|r")
    end

    if previewCard.openMapBtn then
        previewCard.openMapBtn:SetText(curZone and curZone.dungeon and "Target Floor" or "World Map")
        previewCard.openMapBtn:SetShown((curZone and curZone.dungeon and sideState.targetFloor ~= nil)
            or (not (curZone and curZone.dungeon) and sideState.mode ~= "ITEM"))
    end

    if NS.RefreshPinButtons then NS.RefreshPinButtons() end
end

function NS.RefreshPinButtons()
    if previewCard and previewCard.pinNearestBtn then
        previewCard.pinNearestBtn:SetShown(sideState.mode ~= "ITEM")
        local isPinnedHere = NS.Map and (
            (sideState.mode == "MOB" and sideState.mobName and NS.Map.IsMobPinned and NS.Map.IsMobPinned(sideState.mobName))
            or (sideState.mode ~= "MOB" and NS.Map.HasActiveWaypoint and NS.Map.HasActiveWaypoint())
        )
        previewCard.pinNearestBtn:SetSelected(isPinnedHere)
        previewCard.pinNearestBtn:SetText(isPinnedHere and "Unpin" or "Pin Nearest")
    end
    for _, row in ipairs(watchRows) do
        if row and row:IsShown() and row.pin and row.pin._mobName then
            local p = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(row.pin._mobName)
            row.pin:SetSelected(p)
        end
    end
    for _, row in ipairs(headerRowPool) do
        if row and row:IsShown() and row.pinBtn and row.pinBtn:IsShown() and row.pinBtn._mobName then
            local p = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(row.pinBtn._mobName)
            row.pinBtn:SetSelected(p)
            row.pinBtn:SetText(p and "Unp" or "Pin")
        end
    end
    for _, sub in ipairs(subRowPool) do
        if sub and sub:IsShown() and sub.pinBtn and sub.pinBtn:IsShown() and sub.pinBtn._mobName then
            local p = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(sub.pinBtn._mobName)
            sub.pinBtn:SetSelected(p)
            sub.pinBtn:SetText(p and "Unp" or "Pin")
        end
    end
end

local function ResolvePreviewTarget(mobName, npcID, objectID, isObject, exact, isSpot)
    if type(mobName) ~= "string" or mobName == "" then return nil, nil, false, nil, false, exact end
    if not npcID and not objectID and not exact and NS.GetWatchedTargetMeta then
        local meta = NS.GetWatchedTargetMeta(mobName)
        if meta then
            if meta.spotKey then
                objectID = meta.spotKey
                isSpot = true
                exact = true
            elseif meta.exactObject and (meta.objectIDs or meta.objectID) then
                objectID = meta.objectIDs or meta.objectID
                isObject = true
                exact = true
            end
        end
    end
    local resolvedIsSpot = isSpot or (type(objectID) == "string" and string.sub(objectID, 1, 5) == "spot:")
        or (not npcID and not objectID and NS.IsLocationSpot and NS.IsLocationSpot(mobName))
    local resolvedIsObj = (not resolvedIsSpot) and (isObject or objectID ~= nil or (not npcID and NS.IsObjectTarget and NS.IsObjectTarget(mobName)))
    npcID = (not resolvedIsObj and not resolvedIsSpot) and (npcID or (NS.DB and NS.DB.GetMobNPCID and NS.DB.GetMobNPCID(mobName))) or nil
    objectID = objectID or (resolvedIsObj and NS.DB and NS.DB.GetObjectIDByName and NS.DB.GetObjectIDByName(mobName)) or nil
    local data = NS.DB and NS.DB.GetSpawnData and NS.DB.GetSpawnData(mobName, npcID, objectID, exact) or nil
    resolvedIsSpot = resolvedIsSpot or (data and data.isSpot == true) or false
    resolvedIsObj = (not resolvedIsSpot) and (resolvedIsObj or (data and data.isObject == true) or false)
    return npcID, objectID, resolvedIsObj, data, resolvedIsSpot, exact
end

local function BuildPreviewZones(mobName, npcID, objectID, isObject, data, dungeonOnly)
    local zones = {}
    local dungeons, mapped = {}, {}
    if NS.Dungeons and NS.Dungeons.GetTargetLocations then
        dungeons, mapped = NS.Dungeons.GetTargetLocations(mobName, data, objectID, npcID)
    end
    local r, g, b = NS.GetMobColor(mobName)
    local function AddZone(uiMapID, name, dungeon)
        local zone = { uiMapID = uiMapID, zoneName = name, dungeon = dungeon, entries = {}, spawnTotal = 0 }
        zones[#zones + 1] = zone
        return zone
    end
    local function AddSpawns(zone, dataZone)
        if not dataZone.hasCoords then return end
        zone.entries[#zone.entries + 1] = {
            mobName = mobName, npcID = npcID, objectID = objectID,
            r = r, g = g, b = b, isObject = isObject,
            spawns = dataZone.spawns, waypoints = dataZone.waypoints,
        }
        zone.spawnTotal = zone.spawnTotal + #dataZone.spawns
    end
    for _, zone in ipairs(data and data.zones or {}) do
        if not dungeonOnly and not mapped[zone] and zone.uiMapID > 0 and (zone.hasCoords or zone.zoneOnly) then
            local z = AddZone(zone.uiMapID, zone.zoneName)
            z.zoneOnly = zone.zoneOnly
            AddSpawns(z, zone)
        end
    end
    for _, dungeon in ipairs(dungeons) do
        local floors = (NS.Dungeons and NS.Dungeons.GetPreviewFloors and NS.Dungeons.GetPreviewFloors(dungeon)) or {}
        local represented = {}
        local spots = dungeon.spots or (dungeon.spot and { dungeon.spot } or {})
        if #floors == 0 then AddZone(nil, dungeon.name, dungeon) end
        for i, floor in ipairs(floors) do
            local title = #floors > 1 and (floor.name or ("Floor " .. i)) or dungeon.name
            local zone = AddZone(floor.uiMapID, title, dungeon)
            zone.floor, zone.floorIndex, zone.floorCount = floor, i, #floors
            for _, source in ipairs(data and data.zones or {}) do
                if mapped[source] == dungeon and floor.uiMapID and source.uiMapID == floor.uiMapID then
                    AddSpawns(zone, source)
                    represented[source] = true
                end
            end
            local mappedSpawns = zone.spawnTotal > 0
            local fIdx = floor.index or i
            for _, spot in ipairs(spots) do
                local matchesFloor = (spot.uiMapID and floor.uiMapID and spot.uiMapID == floor.uiMapID)
                    or (not spot.uiMapID and fIdx and spot.floor and fIdx == spot.floor)
                if matchesFloor then
                    zone.target = true
                    if not mappedSpawns then zone.hint = spot.hint end
                    if not mappedSpawns and spot.x and spot.y then
                        zone.entries[#zone.entries + 1] = {
                            mobName = mobName, npcID = npcID, objectID = objectID, r = r, g = g, b = b,
                            isObject = isObject, spawns = { { spot.x * 100, spot.y * 100 } },
                            previewOnly = true, hint = spot.hint,
                        }
                        zone.spawnTotal = zone.spawnTotal + 1
                    end
                end
            end
        end
        -- Preserve exact Questie spawns when the journal artwork uses a different set of floors.
        for _, source in ipairs(data and data.zones or {}) do
            if mapped[source] == dungeon and source.hasCoords and source.uiMapID > 0 and not represented[source] then
                local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(source.uiMapID)
                local mapType = Enum and Enum.UIMapType
                if info and mapType and (info.mapType == mapType.Dungeon or info.mapType == mapType.Micro) then
                    AddSpawns(AddZone(source.uiMapID, source.zoneName, dungeon), source)
                end
            end
        end
    end
    return zones
end

local function SelectPreviewZone()
    sideState.zoneIdx, sideState.targetFloor = 1, nil
    local pMap = NS.DB and NS.DB.GetPlayerMapCoords and NS.DB.GetPlayerMapCoords()
    -- Keep floor order while choosing the player's current map, real outdoor spawns, or the known target dungeon floor.
    local selectedScore = -1
    for i, zone in ipairs(sideState.zones) do
        local currentMap = pMap and pMap == zone.uiMapID
        local isRealOutdoor = (not zone.dungeon) and (zone.spawnTotal or 0) > 0
        local hasFloorArt = (zone.floor ~= nil) or (zone.uiMapID ~= nil and zone.uiMapID > 0)
        local score = currentMap and 6
            or isRealOutdoor and 5
            or zone.target and 4
            or (zone.spawnTotal or 0) > 0 and 3
            or (zone.dungeon and hasFloorArt) and 2
            or (not zone.dungeon and hasFloorArt) and 2
            or zone.dungeon and 1 or 0
        local previousTarget = sideState.zones[sideState.targetFloor]
        if zone.dungeon and (zone.target or (zone.spawnTotal or 0) > 0) and (not previousTarget or (zone.target and not previousTarget.target)) then
            sideState.targetFloor = i
        end
        if score > selectedScore then sideState.zoneIdx, selectedScore = i, score end
    end
end

local function MergePreviewZones(zones, byMap, sourceZones)
    for _, zone in ipairs(sourceZones) do
        local key = (zone.floor and zone.floor.key) or zone.uiMapID or zone.zoneName or ("zone:" .. tostring(#zones + 1))
        local existing = byMap[key]
        if existing then
            for _, entry in ipairs(zone.entries) do existing.entries[#existing.entries + 1] = entry end
            existing.spawnTotal = existing.spawnTotal + zone.spawnTotal
            existing.target = existing.target or zone.target
            -- Each marker describes its own landmark in a combined view.
            existing.hint = nil
        else
            byMap[key] = zone
            zones[#zones + 1] = zone
        end
    end
end

local function LoadCombinedPreview(sources, addSource, deferFirstBatch)
    local after = C_Timer and C_Timer.After
    local zones, byMap, index = {}, {}, 1
    local function BuildBatch()
        if sideState.previewJob ~= BuildBatch or not mainFrame or not mainFrame:IsShown() or not MobSniperDB or not MobSniperDB.showSidePanel then return end
        local last = after and math.min(index + 7, #sources) or #sources
        local start = after and debugprofilestop and debugprofilestop()
        for i = index, last do
            MergePreviewZones(zones, byMap, addSource(sources[i]))
            index = i + 1
            if start and debugprofilestop() - start >= 6 then break end
        end
        if index <= #sources then
            after(0, BuildBatch)
        else
            sideState.zones, sideState.loading, sideState.previewJob = zones, false, nil
            SelectPreviewZone()
            RenderSidePanelState()
        end
    end

    sideState.zones, sideState.loading, sideState.previewJob = {}, #sources > 0, BuildBatch
    SelectPreviewZone()
    RenderSidePanelState()
    if after and deferFirstBatch and #sources > 0 then
        after(0, BuildBatch)
    else
        BuildBatch()
    end
end

local function ShowWatchListMap()
    sideState.mode = "WATCH"
    sideState.locked = false
    sideState.mobName, sideState.npcID, sideState.objectID = nil, nil, nil
    sideState.item = nil
    sideState.isObject, sideState.isSpot, sideState.exact = false, false, false
    LoadCombinedPreview(NS.GetWatchList(), function(name)
        local npcID, objectID, isObject, data = ResolvePreviewTarget(name)
        return BuildPreviewZones(name, npcID, objectID, isObject, data)
    end, true)
end

NS.RefreshSideMap = function()
    if not mainFrame or not mainFrame:IsShown() then return end
    if sideState.mode == "WATCH" then
        ShowWatchListMap()
    else
        RenderSidePanelState()
    end
end

local function ShowMobPreview(mobName, npcID, objectID, isObject, forceLock, dungeonOnly, exact, isSpot)
    if not previewCard or not mainFrame or not mobName or mobName == "" then return end
    if not MobSniperDB or (not MobSniperDB.showSidePanel and not dungeonOnly) then return end
    if sideState.locked and not forceLock then return end

    local data, resolvedExact
    npcID, objectID, isObject, data, isSpot, resolvedExact = ResolvePreviewTarget(mobName, npcID, objectID, isObject, exact, isSpot)
    local zones = BuildPreviewZones(mobName, npcID, objectID, isObject, data, dungeonOnly)
    if dungeonOnly then
        if #zones == 0 then return false end
        MobSniperDB.showSidePanel = true
        if NS.RefreshOptionCheckboxes then NS.RefreshOptionCheckboxes() end
        mainFrame:Show()
    end
    sideState.mode = "MOB"
    if forceLock ~= nil then sideState.locked = forceLock end
    sideState.item, sideState.loading, sideState.previewJob = nil, false, nil
    sideState.mobName, sideState.npcID, sideState.objectID, sideState.isObject = mobName, npcID, objectID, isObject
    sideState.isSpot, sideState.exact = isSpot, resolvedExact
    sideState.zones = zones
    SelectPreviewZone()
    RenderSidePanelState()
    return true
end

local function ShowItemPreview(item, toggleLock)
    if not previewCard or not mainFrame or not MobSniperDB or not MobSniperDB.showSidePanel then return end
    if (sideState.locked and not toggleLock) or not item or type(item.sources) ~= "table" then return end
    if sideState.item == item then
        if toggleLock then
            sideState.locked = not sideState.locked
            RenderSidePanelState()
        end
        return
    end
    sideState.mode, sideState.item = "ITEM", item
    sideState.locked = toggleLock == true
    sideState.mobName, sideState.npcID, sideState.objectID = nil, nil, nil
    local combinedSources = {}
    for _, source in ipairs(item.sources) do
        combinedSources[#combinedSources + 1] = source
    end
    if type(item.title) == "string" and item.title ~= "" then
        combinedSources[#combinedSources + 1] = { name = item.title, _itemFallback = true }
    end
    LoadCombinedPreview(combinedSources, function(source)
        if source._itemFallback then
            return BuildPreviewZones(source.name, nil, nil, true, nil, true)
        end
        local npcID, objectID, isObject, data = ResolvePreviewTarget(source.name, source.npcID, source.objectID, nil, true)
        return BuildPreviewZones(source.name, npcID, objectID, isObject, data)
    end)
end

function NS.ShowDungeonPreview(mobName, npcID, objectID, exact)
    return ShowMobPreview(mobName, npcID, objectID, nil, true, true, exact)
end

local function HideMobPreview()
    -- Keep side panel docked & interactive while mainFrame is open; only hide when mainFrame closes
    if previewCard and (not mainFrame or not mainFrame:IsShown()) then
        previewCard:Hide()
    end
end

local function CreatePreviewCard()
    local p = CreateFrame("Frame", "MobSniperPreviewCard", mainFrame, "BackdropTemplate")
    p:SetSize(280, 580)
    p:SetFrameStrata("DIALOG")
    SetFlatBackdrop(p, BG_MAIN, BORDER_SOFT)

    local accent = p:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -1)
    local r, g, b = GetAccentColor()
    accent:SetColorTexture(r, g, b, 1)

    local label = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("TOPLEFT", p, "TOPLEFT", 10, -10)
    label:SetPoint("TOPRIGHT", p, "TOPRIGHT", -10, -10)
    label:SetJustifyH("CENTER")
    label:SetWordWrap(false)
    p.label = label

    local modelWrap = CreateFrame("Frame", nil, p, "BackdropTemplate")
    modelWrap:SetSize(258, 224)
    modelWrap:SetPoint("TOP", p, "TOP", 0, -30)
    SetFlatBackdrop(modelWrap, BG_PANEL, BORDER_DIM)

    local m = CreateFrame("PlayerModel", nil, modelWrap)
    m:SetPoint("TOPLEFT", modelWrap, "TOPLEFT", 4, -4)
    m:SetPoint("BOTTOMRIGHT", modelWrap, "BOTTOMRIGHT", -4, 4)
    m:EnableMouse(true)
    m:EnableMouseWheel(true)
    p.model = m

    -- Sleek overlay controls rendered above the 3D PlayerModel canvas
    local modelOverlay = CreateFrame("Frame", nil, modelWrap)
    modelOverlay:SetAllPoints(modelWrap)
    modelOverlay:SetFrameLevel(m:GetFrameLevel() + 6)
    modelOverlay:EnableMouse(false)
    p.modelOverlay = modelOverlay

    local mZoomBadge = CreateFrame("Frame", nil, modelOverlay, "BackdropTemplate")
    mZoomBadge:SetSize(40, 16)
    mZoomBadge:SetPoint("TOPLEFT", modelOverlay, "TOPLEFT", 6, -6)
    SetFlatBackdrop(mZoomBadge, { 0.04, 0.045, 0.06, 0.80 }, BORDER_DIM)
    local mZoomTxt = mZoomBadge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mZoomTxt:SetPoint("CENTER")
    mZoomTxt:SetText("1.0x")
    p.modelZoomLabel = mZoomTxt

    local mHint = modelOverlay:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    mHint:SetPoint("BOTTOMLEFT", modelOverlay, "BOTTOMLEFT", 7, 6)
    mHint:SetText("L-Drag: Spin • R-Drag: Move")
    mHint:SetAlpha(0.75)

    local mResetBtn = CreateFlatButton(modelOverlay, 24, 16, "1x")
    mResetBtn:SetPoint("BOTTOMRIGHT", modelOverlay, "BOTTOMRIGHT", -6, 5)
    mResetBtn:SetScript("OnClick", function()
        SetPreviewModelView(p, PREVIEW_DEFAULT_FACING, PREVIEW_DEFAULT_CAM, 0, 0)
    end)

    local mZoomOutBtn = CreateFlatButton(modelOverlay, 16, 16, "-")
    mZoomOutBtn:SetPoint("RIGHT", mResetBtn, "LEFT", -2, 0)
    mZoomOutBtn:SetScript("OnClick", function()
        SetPreviewModelView(p, nil, (p.camScale or PREVIEW_DEFAULT_CAM) * 1.15)
    end)

    local mZoomInBtn = CreateFlatButton(modelOverlay, 16, 16, "+")
    mZoomInBtn:SetPoint("RIGHT", mZoomOutBtn, "LEFT", -2, 0)
    mZoomInBtn:SetScript("OnClick", function()
        SetPreviewModelView(p, nil, (p.camScale or PREVIEW_DEFAULT_CAM) / 1.15)
    end)

    local noModel = modelWrap:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noModel:SetPoint("CENTER", modelWrap, "CENTER", 0, 0)
    noModel:SetWidth(236)
    noModel:SetJustifyH("CENTER")
    noModel:Hide()
    p.noModelText = noModel

    -- Section divider & Zone navigation bar
    local mapTitle = p:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    mapTitle:SetPoint("TOPLEFT", modelWrap, "BOTTOMLEFT", 0, -10)
    mapTitle:SetText("|cff00ff88Spawn Locations|r")

    local prevZoneBtn = CreateFlatButton(p, 20, 18, "<")
    prevZoneBtn:SetPoint("TOPLEFT", mapTitle, "BOTTOMLEFT", 0, -5)
    prevZoneBtn:SetScript("OnClick", function()
        if #sideState.zones > 1 then
            sideState.zoneIdx = sideState.zoneIdx - 1
            RenderSidePanelState()
        end
    end)
    p.prevZoneBtn = prevZoneBtn

    local nextZoneBtn = CreateFlatButton(p, 20, 18, ">")
    nextZoneBtn:SetPoint("TOPRIGHT", modelWrap, "BOTTOMRIGHT", 0, -28)
    nextZoneBtn:SetScript("OnClick", function()
        if #sideState.zones > 1 then
            sideState.zoneIdx = sideState.zoneIdx + 1
            RenderSidePanelState()
        end
    end)
    p.nextZoneBtn = nextZoneBtn

    local zoneLabel = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    zoneLabel:SetPoint("LEFT", prevZoneBtn, "RIGHT", 4, 0)
    zoneLabel:SetPoint("RIGHT", nextZoneBtn, "LEFT", -4, 0)
    zoneLabel:SetJustifyH("CENTER")
    zoneLabel:SetWordWrap(false)
    p.zoneLabel = zoneLabel

    -- Live Blizzard Zone Mini-Map (exact 3:2 WoW map aspect ratio: 258 x 172)
    if NS.Map and NS.Map.CreateMiniMapWidget then
        local miniMap = NS.Map.CreateMiniMapWidget(p, 258, 172)
        miniMap:SetPoint("TOPLEFT", prevZoneBtn, "BOTTOMLEFT", 0, -6)
        p.miniMap = miniMap
    end

    local infoLabel = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    infoLabel:SetPoint("TOPLEFT", p.miniMap or prevZoneBtn, "BOTTOMLEFT", 0, -8)
    infoLabel:SetPoint("TOPRIGHT", p.miniMap or nextZoneBtn, "BOTTOMRIGHT", 0, -8)
    infoLabel:SetJustifyH("CENTER")
    infoLabel:SetWordWrap(true)
    p.infoLabel = infoLabel

    -- Bottom action buttons: Pin Nearest / Unpin | World Map | Watch Map
    local pinNearestBtn = CreateFlatButton(p, 84, 24, "Pin Nearest")
    pinNearestBtn:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 11, 14)
    pinNearestBtn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pinNearestBtn:SetScript("OnClick", function(_, button)
        if not NS.Map then return end
        local isPinnedHere = (sideState.mode == "MOB" and sideState.mobName and NS.Map.IsMobPinned and NS.Map.IsMobPinned(sideState.mobName))
            or (sideState.mode ~= "MOB" and NS.Map.HasActiveWaypoint and NS.Map.HasActiveWaypoint())
        if button == "RightButton" then
            if NS.Map.HasActiveWaypoint and NS.Map.HasActiveWaypoint() then
                NS.Map.ClearWaypoint()
                return
            end
        elseif isPinnedHere then
            NS.Map.ClearWaypoint()
            return
        end
        if sideState.mode == "MOB" and sideState.mobName then
            NS.Map.PinNearestForMob(sideState.mobName, sideState.npcID, sideState.objectID, sideState.exact)
        else
            local curZone = sideState.zones[sideState.zoneIdx]
            NS.Map.PinNearestFromWatchList(curZone and curZone.uiMapID)
        end
    end)
    pinNearestBtn:HookScript("OnEnter", function(selfBtn)
        local isPinnedHere = NS.Map and (
            (sideState.mode == "MOB" and sideState.mobName and NS.Map.IsMobPinned and NS.Map.IsMobPinned(sideState.mobName))
            or (sideState.mode ~= "MOB" and NS.Map.HasActiveWaypoint and NS.Map.HasActiveWaypoint())
        )
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        if isPinnedHere then
            GameTooltip:AddLine("Unpin 3D Waypoint", 1, 0.65, 0.25)
            GameTooltip:AddLine("Left-Click: Clear the active 3D waypoint pin.", 1, 1, 1)
        else
            GameTooltip:AddLine("Pin Nearest Spawn", 0.15, 0.95, 0.45)
            GameTooltip:AddLine("Left-Click: Drop a 3D waypoint to the closest spawn.", 1, 1, 1)
            if NS.Map and NS.Map.HasActiveWaypoint and NS.Map.HasActiveWaypoint() then
                GameTooltip:AddLine("Right-Click: Clear current 3D waypoint.", 0.85, 0.85, 0.85)
            end
        end
        GameTooltip:Show()
    end)
    pinNearestBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    p.pinNearestBtn = pinNearestBtn

    local openMapBtn = CreateFlatButton(p, 84, 24, "World Map")
    openMapBtn:SetPoint("LEFT", pinNearestBtn, "RIGHT", 3, 0)
    openMapBtn:SetScript("OnClick", function()
        if not NS.Map then return end
        local curZone = sideState.zones[sideState.zoneIdx]
        if curZone and curZone.dungeon then
            if sideState.targetFloor then
                if sideState.zoneIdx == sideState.targetFloor then
                    if p.miniMap then p.miniMap:FocusOnSpawns() end
                else
                    sideState.zoneIdx = sideState.targetFloor
                    RenderSidePanelState()
                end
            end
            return
        end
        local zMapID = curZone and curZone.uiMapID
        local viewX, viewY
        -- Only pass mini-map camera center if the user explicitly zoomed in (never pass default 1.0x center 50,50!)
        if p.miniMap and p.miniMap.zoom and p.miniMap.zoom > 1.05 and p.miniMap.GetViewCenterCoords then
            viewX, viewY = p.miniMap:GetViewCenterCoords()
        end
        NS.Map.OpenWorldMapToMob(sideState.mobName, sideState.npcID, zMapID, sideState.objectID, viewX, viewY, sideState.exact)
    end)
    openMapBtn:HookScript("OnEnter", function(selfBtn)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        local curZone = sideState.zones[sideState.zoneIdx]
        if curZone and curZone.dungeon then
            GameTooltip:AddLine("Target Floor", 0.25, 0.85, 1.0)
            GameTooltip:AddLine("Jump to the target's floor in this preview.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("Open World Map", 0.25, 0.85, 1.0)
            GameTooltip:AddLine("Opens and zooms the World Map (or glides OpenMap) onto these spawns.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    openMapBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    p.openMapBtn = openMapBtn

    local watchMapBtn = CreateFlatButton(p, 84, 24, "Watch Map")
    watchMapBtn:SetPoint("LEFT", openMapBtn, "RIGHT", 3, 0)
    watchMapBtn:SetScript("OnClick", function()
        ShowWatchListMap()
    end)
    watchMapBtn:HookScript("OnEnter", function(selfBtn)
        GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
        GameTooltip:AddLine("Show All Watched Mobs", 0.15, 0.95, 0.45)
        GameTooltip:AddLine("Unlocks single-mob preview and displays all mobs in your Watch List together on one map.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    watchMapBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    p.facing = PREVIEW_DEFAULT_FACING
    p.camScale = PREVIEW_DEFAULT_CAM
    p.posY = 0
    p.posZ = 0
    p._draggingModel = false
    p._panningModel = false
    p._panMoved = false
    p._dragStartX = 0
    p._dragStartY = 0
    p._dragStartFacing = PREVIEW_DEFAULT_FACING
    p._dragStartPosY = 0
    p._dragStartPosZ = 0

    -- Left-drag: rotate 360°; Right-drag: pan vertically (Y/Z) & horizontally; quick Right-click: reset view
    m:SetScript("OnMouseDown", function(self, button)
        local cx, cy = 0, 0
        if GetCursorPosition then cx, cy = GetCursorPosition() end
        if button == "LeftButton" then
            p._draggingModel = true
            p._dragStartX = cx
            p._dragStartFacing = p.facing or PREVIEW_DEFAULT_FACING
        elseif button == "RightButton" then
            p._panningModel = true
            p._panMoved = false
            p._dragStartX = cx
            p._dragStartY = cy
            p._dragStartPosY = p.posY or 0
            p._dragStartPosZ = p.posZ or 0
        end
    end)

    m:SetScript("OnMouseUp", function(self, button)
        if button == "LeftButton" then
            p._draggingModel = false
        elseif button == "RightButton" then
            local wasMoved = p._panMoved
            p._panningModel = false
            p._panMoved = false
            if not wasMoved then
                SetPreviewModelView(p, PREVIEW_DEFAULT_FACING, PREVIEW_DEFAULT_CAM, 0, 0)
            end
        end
    end)

    m:SetScript("OnMouseWheel", function(self, delta)
        if not delta or delta == 0 then return end
        local cur = p.camScale or PREVIEW_DEFAULT_CAM
        local nextCam = (delta > 0) and (cur / 1.12) or (cur * 1.12)
        SetPreviewModelView(p, nil, nextCam)
    end)

    -- WoW wipes a PlayerModel's 3D scene when its parent hides; reset cache so reopening reloads cleanly
    p:SetScript("OnHide", function(self)
        self._draggingModel = false
        self._panningModel = false
        self._panMoved = false
        self._lastModelID = nil
    end)

    p:SetScript("OnUpdate", function(self)
        if not self._draggingModel and not self._panningModel then return end
        if not (self.model and self.model:IsShown()) then
            self._draggingModel = false
            self._panningModel = false
            return
        end
        if self._draggingModel and IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then
            self._draggingModel = false
        end
        if self._panningModel and IsMouseButtonDown and not IsMouseButtonDown("RightButton") then
            self._panningModel = false
        end
        if not self._draggingModel and not self._panningModel then return end

        if GetCursorPosition then
            local cx, cy = GetCursorPosition()
            local effScale = (self.model.GetEffectiveScale and self.model:GetEffectiveScale()) or 1
            if effScale <= 0 then effScale = 1 end
            local dx = (cx - self._dragStartX) / effScale
            local dy = (cy - self._dragStartY) / effScale
            if self._draggingModel then
                SetPreviewModelView(self, self._dragStartFacing + dx * 0.016, nil)
            end
            if self._panningModel then
                if math.abs(dx) > 3 or math.abs(dy) > 3 then
                    self._panMoved = true
                end
                local panSpeed = 0.0065 * (self.camScale or PREVIEW_DEFAULT_CAM)
                SetPreviewModelView(self, nil, nil, self._dragStartPosY + dx * panSpeed, self._dragStartPosZ + dy * panSpeed)
            end
        end
    end)

    p:Hide()
    previewCard = p
end

--------------------------------------------------------------------------------
-- Position Helpers
--------------------------------------------------------------------------------
local function SavePos(frame, dbKey)
    local point, _, relPoint, x, y = frame:GetPoint(1)
    if point then
        MobSniperDB[dbKey] = {
            point = point,
            relPoint = relPoint,
            x = math.floor(x + 0.5),
            y = math.floor(y + 0.5),
        }
    end
end

local function RestorePos(frame, dbKey, defX, defY)
    frame:ClearAllPoints()
    local pos = MobSniperDB[dbKey]
    if pos and pos.point then
        frame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x or 0, pos.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", defX, defY)
    end
end

local function FormatAgo(timestamp)
    local diff = math.max(0, math.floor(GetTime() - timestamp))
    if diff < 60 then
        return diff .. "s ago"
    end
    return math.floor(diff / 60) .. "m ago"
end

--------------------------------------------------------------------------------
-- On-Screen Alert Banner (Flat Ellesmere style)
--------------------------------------------------------------------------------
local function CreateAlertBanner()
    local b = CreateFrame("Frame", "MobSniperAlertBanner", UIParent, "BackdropTemplate")
    b:SetSize(400, 58)
    b:SetPoint("TOP", UIParent, "TOP", 0, -140)
    b:SetFrameStrata("HIGH")
    SetFlatBackdrop(b, { 0.04, 0.11, 0.06, 0.95 }, SPOT_GREEN)

    local bar = b:CreateTexture(nil, "OVERLAY")
    bar:SetWidth(3)
    bar:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    bar:SetColorTexture(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1)
    b.bar = bar

    local skull = b:CreateTexture(nil, "OVERLAY")
    skull:SetSize(38, 38)
    skull:SetPoint("LEFT", b, "LEFT", 12, 0)
    skull:SetTexture(ICON_SKULL)
    b.skull = skull

    local model = CreateFrame("PlayerModel", nil, b)
    model:SetSize(44, 44)
    model:SetPoint("LEFT", b, "LEFT", 10, 0)
    model:Hide()
    b.model = model

    b.title = b:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    b.title:SetPoint("TOPLEFT", skull, "TOPRIGHT", 10, 2)
    b.title:SetPoint("RIGHT", b, "RIGHT", -12, 0)
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)

    b.hint = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.hint:SetPoint("BOTTOMLEFT", skull, "BOTTOMRIGHT", 10, 2)
    b.hint:SetPoint("RIGHT", b, "RIGHT", -12, 0)
    b.hint:SetJustifyH("LEFT")
    b.hint:SetWordWrap(false)
    b.hint:SetText("|cffbbbbbbClick SNIPE or press keybind to target & ping|r")

    b:SetScript("OnUpdate", function(self, elapsed)
        if bannerTimer > 0 then
            bannerTimer = bannerTimer - elapsed
            if bannerTimer <= 0.6 and bannerTimer > 0 then
                self:SetAlpha(bannerTimer / 0.6)
            elseif bannerTimer <= 0 then
                bannerTimer = 0
                self:Hide()
                self:SetAlpha(1)
            end
        end
    end)

    b:Hide()
    alertBanner = b
end

function NS.HideAlertBanner()
    bannerTimer = 0
    if alertBanner then
        alertBanner:Hide()
    end
end

function NS.ShowAlertBanner(mobName, npcID, unit, isObject, customHint, classFile, raidMark)
    if not alertBanner then return end
    if MobSniperDB and MobSniperDB.showBanner == false then
        alertBanner:Hide()
        return
    end
    alertBanner:SetAlpha(1)
    bannerTimer = 3.5
    alertBanner:Show()
    if isObject then
        alertBanner:SetBackdropColor(0.04, 0.11, 0.06, 0.95)
        alertBanner:SetBackdropBorderColor(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1)
        if alertBanner.bar then alertBanner.bar:SetColorTexture(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1) end
        alertBanner.title:SetText("|cff44ffccOBJECT:|r |cffffffff" .. tostring(mobName) .. "|r")
        alertBanner.hint:SetText("|cffbbbbbb3D ground waypoint pinned — look for glowing outline|r")
        alertBanner.skull:SetTexture(ICON_OBJECT)
        alertBanner.skull:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        alertBanner.model:Hide()
        alertBanner.skull:Show()
    else
        local isWarn = (not classFile) and (
            (NS.HasMobEffects and NS.HasMobEffects(mobName))
            or (type(customHint) == "string" and (customHint:find("WARNING:", 1, true) ~= nil or customHint:find("! |r", 1, true) ~= nil))
        )
        if isWarn then
            alertBanner:SetBackdropColor(0.14, 0.08, 0.03, 0.96)
            alertBanner:SetBackdropBorderColor(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1)
            if alertBanner.bar then alertBanner.bar:SetColorTexture(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1) end
            alertBanner.title:SetText("|cffff9933WARNING:|r |cffffffff" .. tostring(mobName) .. "|r")
        else
            alertBanner:SetBackdropColor(0.04, 0.11, 0.06, 0.95)
            alertBanner:SetBackdropBorderColor(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1)
            if alertBanner.bar then alertBanner.bar:SetColorTexture(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1) end
            alertBanner.title:SetText("|cff22ff77FOUND:|r |cffffffff" .. tostring(mobName) .. "|r")
        end
        alertBanner.hint:SetText(customHint or "|cffbbbbbbClick SNIPE or press keybind to target & ping|r")
        local markTex = GetRaidMarkTexture(raidMark or (NS.GetMobRaidMark and NS.GetMobRaidMark(mobName)))
        if classFile and ApplyClassIcon(alertBanner.skull, classFile) then
            -- Class icon applied
        else
            alertBanner.skull:SetTexture(markTex or ICON_SKULL)
            alertBanner.skull:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        local resolvedID = npcID or (NS.DB and NS.DB.GetMobNPCID(mobName))
        ApplyPortraitModel(alertBanner.model, alertBanner.skull, resolvedID, unit, 0.70, 1.05)
    end
end

--------------------------------------------------------------------------------
-- Floating Minimized Secure Target Button (Flat Ellesmere style)
--------------------------------------------------------------------------------
local function UpdateButtonPortrait(mobName, npcID, unit)
    local btn = NS.targetBtn
    if not btn or not btn.model then return end

    if mobName and NS.IsObjectTarget and NS.IsObjectTarget(mobName) then
        lastBtnModelKey = nil
        lastBtnRetryCount = 0
        btn.model._msLoaded = false
        btn.model:Hide()
        btn.icon:SetTexture(ICON_OBJECT)
        btn.icon:Show()
        return
    end

    local resolvedID = npcID or (mobName and NS.DB and NS.DB.GetMobNPCID(mobName))
    if mobName and resolvedID and NS.DB and NS.DB.RememberMobNPCID then
        NS.DB.RememberMobNPCID(mobName, resolvedID)
    end
    local liveUnit = (NS.SafeUnitExists and NS.SafeUnitExists(unit)) and unit or nil
    local key = tostring(liveUnit or "") .. ":" .. tostring(resolvedID or "")

    if key == ":" then
        if lastBtnModelKey ~= nil then
            lastBtnModelKey = nil
            lastBtnRetryCount = 0
            btn.model._msLoaded = false
            btn.model:Hide()
            btn.icon:Show()
        end
        return
    end

    local now = GetTime and GetTime() or 0
    local needsReload = (key ~= lastBtnModelKey) or (not btn.model:IsShown())
    if not needsReload and not btn.model._msLoaded and btn.icon:IsShown() and (now - lastBtnLoadTime) >= 1.2 and lastBtnRetryCount < 6 then
        needsReload = true
        lastBtnRetryCount = lastBtnRetryCount + 1
    elseif key ~= lastBtnModelKey then
        lastBtnRetryCount = 0
    end

    if needsReload then
        lastBtnModelKey = key
        lastBtnLoadTime = now
        ApplyPortraitModel(btn.model, btn.icon, resolvedID, liveUnit, 0.70, 1.05)
    end
end

function NS.UpdateButtonVisuals()
    local btn = NS.targetBtn
    if not btn then return end

    local list = NS.GetWatchList()
    local count = #list
    local nearby = NS.currentNearbyMob
    local last = NS.lastSpottedMob
    local ar, ag, ab = GetAccentColor()

    if nearby or (flashTimer > 0 and flashMobName) then
        local mobName = nearby or flashMobName
        local isPlayerSpotted = (last and last.isPlayer and last.name == mobName)
        local fxColored = (
            (NS.FormatAllMobEffects and NS.FormatAllMobEffects(mobName, true, isPlayerSpotted and true or false))
            or (NS.FormatMobEffects and NS.FormatMobEffects(mobName, true, isPlayerSpotted and true or false))
            or (last and last.name == mobName and last.effects and ("|cffffdd88" .. last.effects .. "|r"))
        ) or nil
        local mobMarkTex = GetRaidMarkTexture((NS.GetMobRaidMark and NS.GetMobRaidMark(mobName, isPlayerSpotted and true or false)) or (last and last.name == mobName and last.raidMark)) or nil
        if last and last.isPlayer and last.classFile and ApplyClassIcon(btn.icon, last.classFile) then
            -- Class icon applied cleanly
        else
            btn.icon:SetTexture(mobMarkTex or ICON_SKULL)
            btn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        if fxColored and fxColored ~= "" then
            btn.status:SetText("|cffff9933WARNING! CLICK TO MARK & WARN|r")
            btn.mobText:SetText("|cffffffff" .. mobName .. "|r")
            btn.hint:SetText("|cffff9933! |r" .. fxColored)
            btn:SetBackdropColor(0.14, 0.08, 0.03, 0.96)
            btn:SetBackdropBorderColor(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1.0)
            btn.accentBar:SetColorTexture(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1)
        else
            btn.status:SetText("|cff22ff77SPOTTED! CLICK TO TARGET|r")
            btn.mobText:SetText("|cffffffff" .. mobName .. "|r")
            if isPlayerSpotted then
                local clsInfo = last.classFile and PLAYER_CLASS_BY_FILE[last.classFile]
                local cHex = clsInfo and clsInfo.hex or "|cffffffff"
                local lvlTxt = (last.level == -1) and "??" or tostring(last.level or "?")
                local facStr = ""
                if last.faction then
                    local fHex = (last.engFaction == "Horde") and "|cffff4d4d" or (last.engFaction == "Alliance" and "|cff4da6ff" or "|cffdddddd")
                    facStr = " • " .. fHex .. last.faction .. "|r"
                end
                if last.relation then
                    local rHex = (last.relation == "Enemy") and "|cffff5555" or "|cff44ff88"
                    facStr = facStr .. " (" .. rHex .. last.relation .. "|r)"
                end
                btn.hint:SetText(string.format("%sLv %s %s|r%s", cHex, lvlTxt, last.className or "Player", facStr))
            else
                btn.hint:SetText(nearby and "|cff88ffaaMarked nearby - click or tap key|r" or "|cffffe066Alert triggered - click to target|r")
            end
            btn:SetBackdropColor(0.04, 0.13, 0.07, 0.95)
            btn:SetBackdropBorderColor(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1.0)
            btn.accentBar:SetColorTexture(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1)
        end
        UpdateButtonPortrait(mobName, last and last.npcID, last and last.unit)
        return
    end

    btn.icon:SetTexture(ICON_SNIPER)
    btn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn:SetBackdropColor(BG_MAIN[1], BG_MAIN[2], BG_MAIN[3], BG_MAIN[4])
    btn.accentBar:SetColorTexture(ar, ag, ab, 1)

    if count == 0 then
        if NS.IsPlayerFilterActive and NS.IsPlayerFilterActive() then
            local singleClass = nil
            for _, entry in ipairs(NS.GetActivePlayerRules and NS.GetActivePlayerRules() or {}) do
                for k, v in pairs(entry.rule and entry.rule.classes or {}) do
                    if v then
                        if singleClass and singleClass ~= k then singleClass = false; break else singleClass = k end
                    end
                end
                if singleClass == false then break end
            end
            if singleClass and singleClass ~= false then
                ApplyClassIcon(btn.icon, singleClass)
            end
            local scanTag = MobSniperDB.autoScan and "|cff22ff77SCAN|r " or "|cff888888OFF|r "
            btn.status:SetText(scanTag .. "|cffcccccc•|r |cff69ccf0PLAYERS|r")
            btn.mobText:SetText("|cffffffff" .. (NS.GetPlayerFilterSummary and NS.GetPlayerFilterSummary() or "Player Radar") .. "|r")
            btn.hint:SetText("|cff888888Scanning nearby  •  Right-click: menu|r")
            btn:SetBackdropBorderColor(0.41, 0.80, 0.94, 0.85)
            UpdateButtonPortrait(nil, nil, nil)
            return
        end
        if NS.IsEffectRadarActive and NS.IsEffectRadarActive() then
            local er = NS.GetEffectRadar and NS.GetEffectRadar()
            local rmTex = GetRaidMarkTexture(er and er.raidMark or 8)
            btn.icon:SetTexture(rmTex or ICON_SKULL)
            btn.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            local scanTag = MobSniperDB.autoScan and "|cff22ff77SCAN|r " or "|cff888888OFF|r "
            btn.status:SetText(scanTag .. "|cffcccccc•|r |cffff9933EFFECT RADAR|r")
            btn.mobText:SetText("|cffffdd88" .. (NS.GetEffectRadarSummary and NS.GetEffectRadarSummary() or "Effects") .. "|r")
            btn.hint:SetText("|cff888888Auto-scanning nearby mobs  •  Right-click: menu|r")
            btn:SetBackdropBorderColor(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 0.85)
            btn.accentBar:SetColorTexture(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1)
            UpdateButtonPortrait(nil, nil, nil)
            return
        end
        btn.status:SetText("|cffccccccMobSniper|r")
        btn.mobText:SetText("|cff888888No mobs watched|r")
        btn.hint:SetText("|cff777777Right-click to search quests/mobs|r")
        btn:SetBackdropBorderColor(BORDER_DIM[1], BORDER_DIM[2], BORDER_DIM[3], 1)
        UpdateButtonPortrait(nil, nil, nil)
        return
    end

    local scanTag = MobSniperDB.autoScan and "|cff22ff77SCAN|r " or "|cff888888OFF|r "
    local plyTag = (NS.IsPlayerFilterActive and NS.IsPlayerFilterActive()) and " |cff69ccf0+PLY|r" or ""
    local fxTag = (NS.IsEffectRadarActive and NS.IsEffectRadarActive()) and " |cffff9933+FX|r" or ""
    btn.status:SetText(string.format("%s|cffcccccc•|r |cffffd100SNIPE (%d)|r%s%s", scanTag, count, plyTag, fxTag))

    if last and last.name and NS.IsWatchedMob(last.name) then
        local who = last.source and (" (" .. last.source .. ")") or ""
        btn.mobText:SetText("|cffffe066Last: " .. last.name .. who .. "|r")
        btn.hint:SetText("|cff999999Seen " .. FormatAgo(last.time) .. "  •  Right-click: menu|r")
        btn:SetBackdropBorderColor(ar, ag, ab, 0.85)
        UpdateButtonPortrait(last.name, last.npcID, nil)
    else
        local preview = list[1]
        if count > 1 then
            preview = preview .. " (+" .. (count - 1) .. ")"
        end
        btn.mobText:SetText("|cffffffff" .. preview .. "|r")
        btn.hint:SetText("|cff888888Left-click: target  •  Right-click: menu|r")
        btn:SetBackdropBorderColor(BORDER_SOFT[1], BORDER_SOFT[2], BORDER_SOFT[3], 1)
        UpdateButtonPortrait(list[1], nil, nil)
    end
end

function NS.FlashTargetButton(mobName, npcID, unit)
    flashMobName = mobName
    flashTimer = 5.0
    lastBtnModelKey = nil
    NS.UpdateButtonVisuals()
    UpdateButtonPortrait(mobName, npcID, unit)
end

local function CreateTargetButton()
    local btn = CreateFrame("Button", "MobSniperTargetBtn", UIParent, "SecureActionButtonTemplate, BackdropTemplate")
    btn:SetSize(256, 56)
    SetFlatBackdrop(btn, BG_MAIN, BORDER_SOFT)
    btn:SetClampedToScreen(true)
    btn:SetMovable(true)
    btn:EnableMouse(true)
    btn:RegisterForDrag("LeftButton")

    RestorePos(btn, "buttonPos", 0, -160)

    local accentBar = btn:CreateTexture(nil, "OVERLAY")
    accentBar:SetWidth(3)
    accentBar:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    accentBar:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 1, 1)
    local ar, ag, ab = GetAccentColor()
    accentBar:SetColorTexture(ar, ag, ab, 1)
    btn.accentBar = accentBar

    local icon = btn:CreateTexture(nil, "OVERLAY")
    icon:SetSize(38, 38)
    icon:SetPoint("LEFT", btn, "LEFT", 10, 0)
    icon:SetTexture(ICON_SNIPER)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.icon = icon

    local model = CreateFrame("PlayerModel", nil, btn)
    model:SetSize(42, 42)
    model:SetPoint("LEFT", btn, "LEFT", 8, 0)
    model:Hide()
    btn.model = model

    local status = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    status:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 3)
    status:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
    status:SetJustifyH("LEFT")
    status:SetWordWrap(false)
    btn.status = status

    local mobText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    mobText:SetPoint("LEFT", icon, "RIGHT", 8, 0)
    mobText:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
    mobText:SetJustifyH("LEFT")
    mobText:SetWordWrap(false)
    btn.mobText = mobText

    local hint = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, -3)
    hint:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    btn.hint = hint

    btn:SetScript("OnDragStart", function(self)
        if not InCombatLockdown() then
            self._isDragging = true
            self:StartMoving()
        end
    end)

    btn:SetScript("OnDragStop", function(self)
        if self._isDragging and not InCombatLockdown() then
            self._isDragging = false
            self:StopMovingOrSizing()
            SavePos(self, "buttonPos")
        end
    end)

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("MobSniper (WoW: Forever)", 0, 1, 0.5)
        GameTooltip:AddLine("Left-Click: Target & Ping next living mob", 1, 1, 1)
        GameTooltip:AddLine("Right-Click: Open search & quest picker", 0.85, 0.85, 0.85)
        GameTooltip:AddLine("Drag: Move button", 0.85, 0.85, 0.85)
        local key = GetBindingKey("CLICK MobSniperTargetBtn:LeftButton")
        if key then
            GameTooltip:AddLine("Keybind: " .. key, 1, 0.82, 0)
        else
            GameTooltip:AddLine("Tip: Bind a key in Key Bindings -> AddOns -> MobSniper", 0.6, 0.8, 1)
        end
        if NS.lastSpottedMob then
            GameTooltip:AddLine(" ")
            local detail = ""
            if NS.lastSpottedMob.isPlayer then
                local lvlTxt = (NS.lastSpottedMob.level == -1) and "??" or tostring(NS.lastSpottedMob.level or "?")
                local extra = {}
                extra[#extra + 1] = "Lv " .. lvlTxt .. " " .. (NS.lastSpottedMob.className or "Player")
                if NS.lastSpottedMob.faction then extra[#extra + 1] = NS.lastSpottedMob.faction end
                if NS.lastSpottedMob.relation then extra[#extra + 1] = NS.lastSpottedMob.relation end
                detail = " - " .. table.concat(extra, ", ")
            end
            GameTooltip:AddLine("Last Spotted: " .. NS.lastSpottedMob.name .. detail .. " (" .. FormatAgo(NS.lastSpottedMob.time) .. ")", 0.2, 1, 0.4)
        end
        local list = NS.GetWatchList()
        if #list > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Watching (" .. #list .. "):", 1, 0.82, 0)
            for i = 1, math.min(#list, 12) do
                GameTooltip:AddLine(" - " .. list[i], 1, 1, 1)
            end
            if #list > 12 then
                GameTooltip:AddLine(" ... +" .. (#list - 12) .. " more", 0.7, 0.7, 0.7)
            end
        end
        if NS.IsPlayerFilterActive and NS.IsPlayerFilterActive() then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Player Radar: |cff22ff77ACTIVE|r", 0.41, 0.80, 0.94)
            local rules = NS.GetActivePlayerRules and NS.GetActivePlayerRules() or {}
            for _, entry in ipairs(rules) do
                GameTooltip:AddLine(" - " .. (NS.FormatPlayerRule and NS.FormatPlayerRule(entry.rule) or ""), 1, 1, 1)
            end
        end
        local mobPlateWarn = NS.GetMobNameplateWarning and NS.GetMobNameplateWarning()
        if mobPlateWarn then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("! " .. mobPlateWarn, 1, 0.75, 0.2, true)
        end
        GameTooltip:Show()
    end)

    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)

    btn:SetScript("OnUpdate", function(self, elapsed)
        if flashTimer > 0 then
            flashTimer = flashTimer - elapsed
            if flashTimer <= 0 then
                flashTimer = 0
                flashMobName = nil
                NS.UpdateButtonVisuals()
            end
        end
        uiTickAccum = uiTickAccum + elapsed
        if uiTickAccum >= 1.0 then
            uiTickAccum = 0
            if NS.lastSpottedMob and not NS.currentNearbyMob and flashTimer <= 0 then
                NS.UpdateButtonVisuals()
            elseif not NS.currentNearbyMob and flashTimer <= 0 and self.icon and self.icon:IsShown() and self.model and not self.model._msLoaded and lastBtnRetryCount < 6 then
                local list = NS.GetWatchList and NS.GetWatchList()
                if list and #list > 0 and not (NS.IsObjectTarget and NS.IsObjectTarget(list[1])) then
                    NS.UpdateButtonVisuals()
                end
            end
        end
    end)

    btn:HookScript("PostClick", function(self, button)
        if self._isDragging then return end
        if button == "RightButton" then
            C_Timer.After(0, NS.ToggleMainFrame)
        elseif button == "LeftButton" and NS.OnSnipePingClick then
            NS.OnSnipePingClick()
        end
    end)

    btn:SetScript("OnHide", function()
        lastBtnModelKey = nil
        lastBtnRetryCount = 0
        if btn.model then btn.model._msLoaded = false end
    end)

    btn:SetScript("OnShow", function()
        lastBtnModelKey = nil
        lastBtnRetryCount = 0
        if btn.model then btn.model._msLoaded = false end
        NS.UpdateButtonVisuals()
    end)

    if MobSniperDB.showButton then
        btn:Show()
    else
        btn:Hide()
    end

    NS.targetBtn = btn
    NS.UpdateButtonVisuals()
    -- Retry portrait if 3D viewport or QuestieDB wasn't ready on frame 0 of PLAYER_LOGIN
    if C_Timer and C_Timer.After then
        C_Timer.After(2.5, function()
            if not (btn.model and btn.model._msLoaded) then
                lastBtnModelKey = nil
                NS.UpdateButtonVisuals()
            end
        end)
    end
end

--------------------------------------------------------------------------------
-- Search Results & Watch List Rendering
--------------------------------------------------------------------------------
local function GetQuestAreaRow(idx)
    local row = questAreaRowPool[idx]
    if row then return row end

    row = CreateFlatButton(resultsContent, 468, 24)
    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.count:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    row.text:ClearAllPoints()
    row.text:SetPoint("LEFT", row, "LEFT", 9, 0)
    row.text:SetPoint("RIGHT", row.count, "LEFT", -10, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.text:SetTextColor(GetAccentColor())

    questAreaRowPool[idx] = row
    return row
end

local function GetHeaderRow(idx)
    local row = headerRowPool[idx]
    if row then return row end

    row = CreateFrame("Frame", nil, resultsContent, "BackdropTemplate")
    row:SetSize(468, 44)
    SetFlatBackdrop(row, BG_ROW, BORDER_DIM)

    row.expandBtn = CreateFlatButton(row, 20, 20, ">")
    row.expandBtn:SetPoint("LEFT", row, "LEFT", 6, 0)

    row.directCB = CreateFlatCheckbox(row, 16)
    row.directCB:SetPoint("LEFT", row, "LEFT", 8, 0)

    row.clickArea = CreateFrame("Button", nil, row)
    row.clickArea:SetPoint("TOPLEFT", row, "TOPLEFT", 28, -2)
    row.clickArea:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -92, 2)

    row.icon = row:CreateTexture(nil, "OVERLAY")
    row.icon:SetSize(28, 28)
    row.icon:SetPoint("LEFT", row, "LEFT", 32, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    row.model = CreateFrame("PlayerModel", nil, row)
    row.model:SetSize(32, 32)
    row.model:SetPoint("LEFT", row, "LEFT", 30, 0)
    row.model:Hide()

    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 8, 0)
    row.title:SetPoint("RIGHT", row, "RIGHT", -94, 0)
    row.title:SetJustifyH("LEFT")
    row.title:SetWordWrap(false)

    row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.sub:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 8, 0)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -94, 0)
    row.sub:SetJustifyH("LEFT")
    row.sub:SetWordWrap(false)

    row.addBtn = CreateFlatButton(row, 40, 22, "+All")
    row.addBtn:SetPoint("RIGHT", row, "RIGHT", -46, 0)

    row.setBtn = CreateFlatButton(row, 38, 22, "Set")
    row.setBtn:SetPoint("RIGHT", row, "RIGHT", -5, 0)

    row.pinBtn = CreateFlatButton(row, 28, 22, "Pin")
    row.pinBtn:SetPoint("RIGHT", row.addBtn, "LEFT", -4, 0)
    row.pinBtn:Hide()

    row.delBtn = CreateFlatButton(row, 22, 22, "x")
    row.delBtn:SetPoint("RIGHT", row, "RIGHT", -5, 0)
    row.delBtn:Hide()

    headerRowPool[idx] = row
    return row
end

local function GetSubRow(idx)
    local sub = subRowPool[idx]
    if sub then return sub end

    sub = CreateFrame("Frame", nil, resultsContent, "BackdropTemplate")
    sub:SetSize(454, 30)
    sub:SetBackdrop(SUBROW_BACKDROP)
    sub:SetBackdropColor(BG_SUB[1], BG_SUB[2], BG_SUB[3], BG_SUB[4])

    sub.cb = CreateFlatCheckbox(sub, 16)
    sub.cb:SetPoint("LEFT", sub, "LEFT", 10, 0)

    sub.icon = sub:CreateTexture(nil, "OVERLAY")
    sub.icon:SetSize(22, 22)
    sub.icon:SetPoint("LEFT", sub.cb, "RIGHT", 6, 0)
    sub.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

    sub.model = CreateFrame("PlayerModel", nil, sub)
    sub.model:SetSize(26, 26)
    sub.model:SetPoint("LEFT", sub.cb, "RIGHT", 4, 0)
    sub.model:Hide()

    sub.pinBtn = CreateFlatButton(sub, 30, 19, "Pin")
    sub.pinBtn:SetPoint("RIGHT", sub, "RIGHT", -6, 0)

    sub.label = sub:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub.label:SetPoint("LEFT", sub.icon, "RIGHT", 7, 0)
    sub.label:SetPoint("RIGHT", sub.pinBtn, "LEFT", -6, 0)
    sub.label:SetJustifyH("LEFT")
    sub.label:SetWordWrap(false)

    subRowPool[idx] = sub
    return sub
end

function NS.RefreshResultCheckboxes()
    for _, entry in ipairs(activeCheckboxes) do
        entry.cb:SetChecked(NS.IsWatchedMob(entry.mobName))
    end
end

local function UpdateFavStarButton()
    if not favSearchBtn or not searchBox then return end
    local q = searchBox:GetText() or ""
    local searchMode = (currentMode == "SAVED" or currentMode == "RECENT") and "ALL" or currentMode
    if NS.IsFavoriteSearch(q, searchMode) then
        favSearchBtn:SetText("|cffffd100*|r")
        favSearchBtn:SetSelected(true)
    else
        favSearchBtn:SetText("|cffaaaaaa*|r")
        favSearchBtn:SetSelected(false)
    end
end

local function FormatEpochAgo(ts)
    if type(ts) ~= "number" or ts <= 0 then return "" end
    local now = time and time() or math.floor(GetTime and GetTime() or 0)
    local diff = math.max(0, now - ts)
    if diff < 60 then return diff .. "s ago"
    elseif diff < 3600 then return math.floor(diff / 60) .. "m ago"
    elseif diff < 86400 then return math.floor(diff / 3600) .. "h ago"
    end
    return math.floor(diff / 86400) .. "d ago"
end

local function BuildRecentResults(filterLower)
    local items = {}
    local list = NS.GetRecentSnipes and NS.GetRecentSnipes() or {}
    local hasFilter = (filterLower ~= nil and filterLower ~= "")

    for idx, rec in ipairs(list) do
        local name = rec.name or ""
        local zone = rec.zone or ""
        local match = not hasFilter
            or string.find(string.lower(name), filterLower, 1, true)
            or string.find(string.lower(zone), filterLower, 1, true)
        if match and name ~= "" then
            local parts = {}
            if zone ~= "" then
                if rec.x and rec.y then
                    parts[#parts + 1] = string.format("%s (%.1f, %.1f)", zone, rec.x, rec.y)
                else
                    parts[#parts + 1] = zone
                end
            end
            local ago = FormatEpochAgo(rec.time)
            if ago ~= "" then parts[#parts + 1] = ago end
            if rec.kind == "spotted" and (rec.count or 0) > 1 then
                parts[#parts + 1] = "Spotted " .. rec.count .. "x"
            end
            if rec.source then
                parts[#parts + 1] = "via " .. rec.source
            end

            local isSpotted = (rec.kind == "spotted")
            local isObj = (rec.kind == "object") or rec.isObject
            local kindKey = isObj and "RECENT_O" or (isSpotted and "RECENT" or "RECENT_W")
            local tagTxt = isObj and "Object" or (isSpotted and "Spotted" or "Recent")
            items[#items + 1] = {
                kind = kindKey,
                tag = tagTxt,
                title = name,
                subtitle = (#parts > 0) and table.concat(parts, " • ") or (isObj and "Ground object / cache" or "Recently tracked mob"),
                mobs = { name },
                npcID = rec.npcID,
                isObject = isObj and true or false,
                recentIdx = idx,
                spotUiMapID = rec.uiMapID,
                spotX = rec.x,
                spotY = rec.y,
                icon = isObj and ICON_OBJECT or ((NS.DB and NS.DB.GetMobIcon(name)) or ICON_SNIPER),
            }
        end
    end

    return items
end

local function BuildSavedResults()
    local items = {}

    local presets = NS.GetSavedLists()
    for idx, preset in ipairs(presets) do
        local mobs = preset.mobs or {}
        local sub
        if #mobs <= 3 then
            sub = table.concat(mobs, ", ")
        else
            sub = table.concat({ mobs[1], mobs[2], mobs[3] }, ", ") .. " (+" .. (#mobs - 3) .. " more)"
        end
        items[#items + 1] = {
            kind = "PRESET",
            tag = "List",
            title = string.format("%s (%d)", preset.name or "Saved List", #mobs),
            subtitle = sub,
            mobs = mobs,
            presetIdx = idx,
            icon = ICON_BOOK,
        }
    end

    local playerPresets = NS.GetSavedPlayerPresets and NS.GetSavedPlayerPresets() or {}
    for idx, preset in ipairs(playerPresets) do
        local rules = type(preset.rules) == "table" and preset.rules or {}
        local parts, firstClass = {}, nil
        for _, r in ipairs(rules) do
            if NS.FormatPlayerRule then parts[#parts + 1] = NS.FormatPlayerRule(r) end
            if not firstClass and type(r.classes) == "table" then
                for _, cls in ipairs(PLAYER_CLASSES) do
                    if r.classes[cls.file] then firstClass = cls.file; break end
                end
            end
        end
        items[#items + 1] = {
            kind = "PLAYER_PRESET",
            tag = "Players",
            title = string.format("%s (%d)", preset.name or "Player Radar", #rules),
            subtitle = #parts > 0 and table.concat(parts, "  •  ") or "Player Radar preset",
            playerPresetIdx = idx,
            firstClass = firstClass,
            icon = ICON_SNIPER,
        }
    end

    local favs = NS.GetFavoriteSearches()
    for idx, fav in ipairs(favs) do
        items[#items + 1] = {
            kind = "FAV",
            tag = "Fav",
            title = fav.query or "",
            subtitle = "Favorite search (" .. (fav.mode or "ALL") .. ") — click Run to search",
            favQuery = fav.query,
            favMode = fav.mode or "ALL",
            favIdx = idx,
            icon = ICON_STAR,
        }
    end

    return items
end

local function UpdateScrollModels(scrollFrame, modelRows)
    if not scrollFrame then return end
    local offset = scrollFrame:GetVerticalScroll() or 0
    local viewH = scrollFrame:GetHeight() or 400
    local visTop = offset
    local visBot = offset + viewH

    for _, entry in ipairs(modelRows) do
        local inView = entry.npcID and (entry.topY >= visTop - 2) and (entry.botY <= visBot + 2)
        if inView then
            if entry.model._loadedNPCID ~= entry.npcID or not entry.model:IsShown() then
                entry.model._loadedNPCID = entry.npcID
                ApplyPortraitModel(entry.model, entry.fallback, entry.npcID, nil, 0.70, 1.05)
            end
        else
            entry.model:Hide()
            if entry.fallback then entry.fallback:Show() end
        end
    end
end

local RenderResults

local function RenderResultRows(items, yOffset, headerIdx, subIdx, inset)
    for _, item in ipairs(items) do
        headerIdx = headerIdx + 1
        local row = GetHeaderRow(headerIdx)
        local rowKey = (item.kind or "") .. ":" .. (item.title or "")
        local isMulti = (item.kind == "ACTIVE" or item.kind == "QUEST" or item.kind == "ITEM" or item.kind == "PRESET")
        local isFav = (item.kind == "FAV")
        local isPreset = (item.kind == "PRESET")
        local isPlayerPreset = (item.kind == "PLAYER_PRESET")
        local isItem = item.kind == "ITEM"
        local isExpanded = isMulti and expandedKeys[rowKey]

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", resultsContent, "TOPLEFT", inset, -yOffset)
        row:SetWidth(468 - inset)

        local tagColor = (isPlayerPreset and "|cff69ccf0") or TAG_COLORS[item.kind] or "|cffffffff"
        row.model:Hide()
        row.model._loadedNPCID = nil
        row.icon:Show()
        if isPlayerPreset and item.firstClass and ApplyClassIcon(row.icon, item.firstClass) then
            -- Class icon applied cleanly
        else
            row.icon:SetTexture(item.icon or ICON_SNIPER)
            row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
        end
        row.title:SetText(string.format("%s[%s]|r %s", tagColor, item.tag, item.title))
        row.sub:SetText(item.subtitle or "")

        row.delBtn:Hide()
        row.pinBtn:Hide()
        row.addBtn:Show()
        row.setBtn:Show()
        row.setBtn:ClearAllPoints()
        row.setBtn:SetPoint("RIGHT", row, "RIGHT", -5, 0)
        row.addBtn:ClearAllPoints()
        row.addBtn:SetPoint("RIGHT", row, "RIGHT", -46, 0)
        row.clickArea:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -92, 2)
        if isItem then
            row.clickArea:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        else
            row.clickArea:RegisterForClicks("LeftButtonUp")
        end
        row.title:SetPoint("RIGHT", row, "RIGHT", -94, 0)
        row.sub:SetPoint("RIGHT", row, "RIGHT", -94, 0)

        if isPlayerPreset then
            row.expandBtn:Hide()
            row.directCB:Hide()
            row.delBtn:Show()
            row.setBtn:SetText("Load")
            row.setBtn:ClearAllPoints()
            row.setBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -4, 0)
            row.addBtn:SetText("+")
            row.addBtn:SetSize(24, 22)
            row.addBtn:ClearAllPoints()
            row.addBtn:SetPoint("RIGHT", row.setBtn, "LEFT", -4, 0)

            local function LoadPreset(merge)
                if NS.LoadPlayerFilterPreset then
                    NS.LoadPlayerFilterPreset(item.playerPresetIdx, merge)
                end
                if playerFilterPanel and playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
            end
            row.addBtn:SetScript("OnClick", function() LoadPreset(true) end)
            row.setBtn:SetScript("OnClick", function() LoadPreset(false) end)
            row.clickArea:SetScript("OnClick", function()
                LoadPreset(false)
                currentMode = "PLAYERS"
                UpdateTabVisuals()
                if NS.RefreshCurrentView then NS.RefreshCurrentView() end
            end)
            row.clickArea:SetScript("OnEnter", function()
                row:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                HideMobPreview()
            end)
            row.clickArea:SetScript("OnLeave", function()
                row:SetBackdropColor(BG_ROW[1], BG_ROW[2], BG_ROW[3], BG_ROW[4])
                HideMobPreview()
            end)
            row.delBtn:SetScript("OnClick", function()
                if NS.DeletePlayerFilterPreset then NS.DeletePlayerFilterPreset(item.playerPresetIdx) end
                NS.RefreshCurrentView()
            end)
        elseif isFav then
            row.expandBtn:Hide()
            row.directCB:Hide()
            row.addBtn:Hide()
            row.delBtn:Show()
            row.setBtn:SetText("Run")
            row.setBtn:ClearAllPoints()
            row.setBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -4, 0)

            local function RunFav()
                currentMode = item.favMode or "ALL"
                if currentMode == "SAVED" then currentMode = "ALL" end
                UpdateTabVisuals()
                if currentMode ~= "PLAYERS" and searchBox then
                    searchBox:SetText(item.favQuery or "")
                end
                if NS.RefreshCurrentView then NS.RefreshCurrentView() end
            end
            row.setBtn:SetScript("OnClick", RunFav)
            row.clickArea:SetScript("OnClick", RunFav)
            row.clickArea:SetScript("OnEnter", function()
                row:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                HideMobPreview()
            end)
            row.clickArea:SetScript("OnLeave", function()
                row:SetBackdropColor(BG_ROW[1], BG_ROW[2], BG_ROW[3], BG_ROW[4])
                HideMobPreview()
            end)
            row.delBtn:SetScript("OnClick", function()
                NS.RemoveFavoriteSearch(item.favIdx)
                NS.RefreshCurrentView()
            end)
        elseif isMulti then
            local hasMobs = type(item.mobs) == "table" and #item.mobs > 0
            row.directCB:Hide()
            if hasMobs or isPreset then
                row.expandBtn:Show()
                row.expandBtn:SetText(isExpanded and "v" or ">")

                local function ToggleExpand()
                    expandedKeys[rowKey] = not expandedKeys[rowKey]
                    RenderResults()
                end
                row.expandBtn:SetScript("OnClick", ToggleExpand)
                row.clickArea:SetScript("OnClick", function(_, button)
                    if isItem and button == "RightButton" then
                        ShowItemPreview(item, true)
                    else
                        ToggleExpand()
                    end
                end)
            else
                row.expandBtn:Hide()
                row.clickArea:SetScript("OnClick", nil)
            end
            row.clickArea:SetScript("OnEnter", function()
                row:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                if isItem then ShowItemPreview(item) else HideMobPreview() end
            end)
            row.clickArea:SetScript("OnLeave", function()
                row:SetBackdropColor(BG_ROW[1], BG_ROW[2], BG_ROW[3], BG_ROW[4])
                HideMobPreview()
            end)

            if isPreset then
                row.delBtn:Show()
                row.setBtn:SetText("Load")
                row.setBtn:ClearAllPoints()
                row.setBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -4, 0)
                row.addBtn:SetText("+")
                row.addBtn:SetSize(24, 22)
                row.addBtn:ClearAllPoints()
                row.addBtn:SetPoint("RIGHT", row.setBtn, "LEFT", -4, 0)

                row.addBtn:SetScript("OnClick", function()
                    NS.LoadWatchListPreset(item.presetIdx, true)
                end)
                row.setBtn:SetScript("OnClick", function()
                    NS.LoadWatchListPreset(item.presetIdx, false)
                end)
                row.delBtn:SetScript("OnClick", function()
                    NS.DeleteWatchListPreset(item.presetIdx)
                    NS.RefreshCurrentView()
                end)
            elseif hasMobs then
                row.addBtn:SetSize(40, 22)
                row.addBtn:SetText("+All")
                row.setBtn:SetText("Set")
                row.addBtn:SetScript("OnClick", function()
                    local added = NS.AddMobs(item.mobs, false, nil, item)
                    if added > 0 then
                        NS.Print(string.format("Added %d mob(s) from %s.", added, item.title))
                    end
                end)
                row.setBtn:SetScript("OnClick", function()
                    local added = NS.AddMobs(item.mobs, true, nil, item)
                    NS.Print(string.format("Set watch list to %d mob(s) from %s.", added, item.title))
                end)
            else
                row.addBtn:Hide()
                row.setBtn:Hide()
            end
        else
            local isRecent = (item.kind == "RECENT" or item.kind == "RECENT_W" or item.kind == "RECENT_O")
            local isObjItem = (item.kind == "OBJECT" or item.isObject) and true or false
            row.expandBtn:Hide()
            row.directCB:Show()
            local singleMob = item.mobs and item.mobs[1] or item.title
            local singleID = (not isObjItem) and (item.npcID or (NS.DB and NS.DB.GetMobNPCID(singleMob))) or nil
            local singleObjID = item.objectID

            if isRecent then
                row.delBtn:Show()
                row.delBtn:SetScript("OnClick", function()
                    NS.RemoveRecentSnipe(item.recentIdx)
                    NS.RefreshCurrentView()
                end)
                row.setBtn:SetSize(34, 22)
                row.setBtn:SetText("Set")
                row.setBtn:ClearAllPoints()
                row.setBtn:SetPoint("RIGHT", row.delBtn, "LEFT", -3, 0)

                row.addBtn:SetSize(24, 22)
                row.addBtn:SetText("+")
                row.addBtn:ClearAllPoints()
                row.addBtn:SetPoint("RIGHT", row.setBtn, "LEFT", -3, 0)

                row.pinBtn:Show()
                row.pinBtn:ClearAllPoints()
                row.pinBtn:SetPoint("RIGHT", row.addBtn, "LEFT", -3, 0)
                row.clickArea:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -124, 2)
                row.title:SetPoint("RIGHT", row, "RIGHT", -124, 0)
                row.sub:SetPoint("RIGHT", row, "RIGHT", -124, 0)
            else
                row.addBtn:SetSize(26, 22)
                row.addBtn:SetText("+")
                row.setBtn:SetSize(36, 22)
                row.setBtn:SetText("Set")
                row.setBtn:ClearAllPoints()
                row.setBtn:SetPoint("RIGHT", row, "RIGHT", -5, 0)
                row.addBtn:ClearAllPoints()
                row.addBtn:SetPoint("RIGHT", row.setBtn, "LEFT", -3, 0)
                row.pinBtn:Show()
                row.pinBtn:ClearAllPoints()
                row.pinBtn:SetPoint("RIGHT", row.addBtn, "LEFT", -3, 0)
                row.clickArea:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -104, 2)
                row.title:SetPoint("RIGHT", row, "RIGHT", -104, 0)
                row.sub:SetPoint("RIGHT", row, "RIGHT", -104, 0)
            end

            row.pinBtn._mobName = singleMob
            local singlePinned = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(singleMob)
            row.pinBtn:SetSelected(singlePinned)
            row.pinBtn:SetText(singlePinned and "Unp" or "Pin")
            row.pinBtn:SetScript("OnClick", function()
                if not NS.Map then return end
                if NS.Map.IsMobPinned and NS.Map.IsMobPinned(singleMob) then
                    NS.Map.ClearWaypoint()
                elseif item.spotUiMapID and item.spotX and item.spotY then
                    NS.Map.SetWaypoint(item.spotUiMapID, item.spotX, item.spotY, singleMob)
                else
                    NS.Map.PinNearestForMob(singleMob, singleID, singleObjID)
                end
            end)

            if singleID then
                activeResultModelRows[#activeResultModelRows + 1] = {
                    model = row.model,
                    fallback = row.icon,
                    npcID = singleID,
                    topY = yOffset,
                    botY = yOffset + 44,
                }
            end
            row.directCB:SetChecked(NS.IsWatchedMob(singleMob))
            row.directCB:SetScript("OnClick", function()
                NS.ToggleMob(singleMob, isObjItem)
            end)
            activeCheckboxes[#activeCheckboxes + 1] = { cb = row.directCB, mobName = singleMob }
            row.clickArea:SetScript("OnClick", function()
                NS.ToggleMob(singleMob, isObjItem)
            end)
            row.clickArea:SetScript("OnEnter", function()
                row:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                ShowMobPreview(singleMob, singleID, singleObjID, isObjItem)
            end)
            row.clickArea:SetScript("OnLeave", function()
                row:SetBackdropColor(BG_ROW[1], BG_ROW[2], BG_ROW[3], BG_ROW[4])
                HideMobPreview()
            end)
            row.addBtn:SetScript("OnClick", function()
                local added = NS.AddMobs(item.mobs, false, isObjItem)
                if added > 0 then
                    NS.Print(string.format("Added %d target(s) from %s.", added, item.title))
                end
            end)
            row.setBtn:SetScript("OnClick", function()
                local added = NS.AddMobs(item.mobs, true, isObjItem)
                NS.Print(string.format("Set watch list to %d target(s) from %s.", added, item.title))
            end)
        end

        row:Show()
        yOffset = yOffset + 46

        if isExpanded and type(item.mobs) == "table" then
            for _, source in ipairs(item.sources or item.mobs) do
                local typed = type(source) == "table"
                local mobName = typed and source.name or source
                subIdx = subIdx + 1
                local sub = GetSubRow(subIdx)
                sub:ClearAllPoints()
                sub:SetPoint("TOPLEFT", resultsContent, "TOPLEFT", 12 + inset, -yOffset)
                sub:SetWidth(454 - inset)
                sub.model:Hide()
                sub.model._loadedNPCID = nil
                sub.icon:Show()
                local subSpotKey = typed and source.spotKey or nil
                local subIsSpot = (typed and source.isSpot == true) or (subSpotKey ~= nil)
                local subObjID = (not subIsSpot) and typed and (source.objectIDs or source.objectID) or nil
                local subIsObj = (not subIsSpot) and (subObjID ~= nil or (typed and source.isObject == true) or (not (typed and source.npcID) and NS.IsObjectTarget(mobName)))
                local subID = (not subIsObj and not subIsSpot) and ((typed and source.npcID) or NS.DB.GetMobNPCID(mobName)) or nil
                if subIsSpot and NS.DB.GetLocationIcon then
                    sub.icon:SetTexture(NS.DB.GetLocationIcon())
                elseif subIsObj and NS.DB.GetObjectIcon then
                    sub.icon:SetTexture(NS.DB.GetObjectIcon())
                else
                    sub.icon:SetTexture(NS.DB.GetMobIcon(mobName))
                end
                if subID then
                    activeResultModelRows[#activeResultModelRows + 1] = {
                        model = sub.model,
                        fallback = sub.icon,
                        npcID = subID,
                        topY = yOffset,
                        botY = yOffset + 30,
                    }
                end
                local displayName = (typed and source.displayLabel) or mobName
                local subTag = subIsSpot and " |cff66ccff[Location]|r"
                    or (subIsObj and " |cff44ffcc[Object]|r" or NS.DB.GetMobRankTag(mobName))
                sub.label:SetText(displayName .. subTag)
                sub.cb:SetChecked(NS.IsWatchedMob(mobName))
                sub.cb:SetScript("OnClick", function()
                    NS.ToggleMob(mobName, subIsObj, item, typed and source or nil)
                end)
                sub.pinBtn._mobName = mobName
                local subPinned = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(mobName)
                sub.pinBtn:SetSelected(subPinned)
                sub.pinBtn:SetText(subPinned and "Unp" or "Pin")
                sub.pinBtn:SetScript("OnClick", function()
                    if not NS.Map then return end
                    if NS.Map.IsMobPinned and NS.Map.IsMobPinned(mobName) then
                        NS.Map.ClearWaypoint()
                    else
                        NS.Map.PinNearestForMob(mobName, subID, subSpotKey or subObjID, typed)
                    end
                end)
                sub:EnableMouse(true)
                sub:SetScript("OnEnter", function()
                    sub:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                    ShowMobPreview(mobName, subID, subSpotKey or subObjID, subIsObj, nil, nil, typed, subIsSpot)
                end)
                sub:SetScript("OnLeave", function()
                    sub:SetBackdropColor(BG_SUB[1], BG_SUB[2], BG_SUB[3], BG_SUB[4])
                    HideMobPreview()
                end)
                activeCheckboxes[#activeCheckboxes + 1] = { cb = sub.cb, mobName = mobName }
                sub:Show()
                yOffset = yOffset + 31
            end
            yOffset = yOffset + 4
        end
    end
    return yOffset, headerIdx, subIdx
end

local function GroupResultsByQuestArea(results)
    local sections, byArea = {}, {}
    for _, item in ipairs(results) do
        local area = item.area
        local section
        if area then
            section = byArea[area]
            if not section then
                section = { area = area, items = {} }
                byArea[area] = section
                sections[#sections + 1] = section
            end
        else
            section = sections[#sections]
            if not section or section.area then
                section = { items = {} }
                sections[#sections + 1] = section
            end
        end
        section.items[#section.items + 1] = item
    end
    return sections
end

RenderResults = function()
    if not resultsContent then return end

    wipe(activeCheckboxes)
    wipe(activeResultModelRows)
    local yOffset, headerIdx, subIdx, areaIdx = 0, 0, 0, 0
    for _, section in ipairs(GroupResultsByQuestArea(currentResults)) do
        local area = section.area
        local collapsed = area and collapsedQuestAreas[area]
        if area then
            areaIdx = areaIdx + 1
            local row = GetQuestAreaRow(areaIdx)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", resultsContent, "TOPLEFT", 0, -yOffset)
            row:SetText((collapsed and ">  " or "v  ") .. area)
            row.count:SetText(string.format("%d quest%s", #section.items, #section.items == 1 and "" or "s"))
            row:SetScript("OnClick", function()
                collapsedQuestAreas[area] = not collapsedQuestAreas[area]
                RenderResults()
            end)
            row:Show()
            yOffset = yOffset + 27
        end
        if not collapsed then
            yOffset, headerIdx, subIdx = RenderResultRows(section.items, yOffset, headerIdx, subIdx, area and 8 or 0)
        end
    end

    for i = areaIdx + 1, #questAreaRowPool do
        questAreaRowPool[i]:Hide()
    end
    for i = headerIdx + 1, #headerRowPool do
        headerRowPool[i].model:Hide()
        headerRowPool[i]:Hide()
    end
    for i = subIdx + 1, #subRowPool do
        subRowPool[i].model:Hide()
        subRowPool[i]:Hide()
    end

    resultsContent:SetHeight(math.max(1, yOffset))
    UpdateScrollModels(resultsScroll, activeResultModelRows)
end

local function RunSearch()
    if not searchBox then return end
    if mainFrame and mainFrame.statusText and NS.DB then
        mainFrame.statusText:SetText(NS.DB.HasQuestie() and "|cff44ff44Questie DB Active|r" or "|cffffaa00Quest Log + Manual Mode|r")
    end
    local query = searchBox:GetText() or ""
    local areaSearchKey = currentMode .. ":" .. string.lower(query:match("^%s*(.-)%s*$"))
    if areaSearchKey ~= questAreaSearchKey then
        questAreaSearchKey = areaSearchKey
        wipe(collapsedQuestAreas)
    end
    if searchPlaceholder then
        if currentMode == "ACTIVE" or currentMode == "QUEST" then
            searchPlaceholder:SetText("Search quests by name or area...")
        else
            searchPlaceholder:SetText("Search by quest, area, drop, mob, or object...")
        end
        if query == "" then searchPlaceholder:Show() else searchPlaceholder:Hide() end
    end
    if searchClearBtn then
        if query == "" then searchClearBtn:Hide() else searchClearBtn:Show() end
    end
    UpdateFavStarButton()
    if clearRecentBtn and tipText then
        if currentMode == "RECENT" then
            clearRecentBtn:Show()
            tipText:Hide()
        else
            clearRecentBtn:Hide()
            tipText:Show()
        end
    end
    if playerFilterPanel and resultsScroll then
        if currentMode == "PLAYERS" then
            resultsScroll:Hide()
            playerFilterPanel:Show()
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
            return
        else
            playerFilterPanel:Hide()
            resultsScroll:Show()
        end
    end
    if currentMode == "SAVED" then
        if NS.DB and NS.DB.CancelSearch then NS.DB.CancelSearch() end
        currentResults = BuildSavedResults()
        RenderResults()
    elseif currentMode == "RECENT" then
        if NS.DB and NS.DB.CancelSearch then NS.DB.CancelSearch() end
        local qLower = string.lower((query or ""):match("^%s*(.-)%s*$"))
        currentResults = BuildRecentResults(qLower)
        RenderResults()
    elseif NS.DB and NS.DB.SearchAsync then
        NS.DB.SearchAsync(query, currentMode, function(results)
            currentResults = results
            RenderResults()
        end)
    else
        currentResults = NS.DB.Search(query, currentMode)
        RenderResults()
    end
end
NS.RefreshCurrentView = RunSearch
NS.OnNameIndexReadyUI = function()
    if not mainFrame or not mainFrame:IsShown() then return end
    if currentMode == "ACTIVE" or (currentMode == "ALL" and searchBox and (searchBox:GetText() or "") == "") then
        RunSearch()
    end
end
NS.OnRecentSnipesUpdated = function()
    if mainFrame and mainFrame:IsShown() and currentMode == "RECENT" then
        RunSearch()
    end
end

local function ScheduleAutoSearch()
    if searchDebounceTimer then
        searchDebounceTimer:Cancel()
        searchDebounceTimer = nil
    end
    if C_Timer and C_Timer.NewTimer then
        searchDebounceTimer = C_Timer.NewTimer(0.22, function()
            searchDebounceTimer = nil
            RunSearch()
        end)
    else
        RunSearch()
    end
end

function NS.RefreshWatchListUI()
    if not watchContent then return end

    local list = NS.GetWatchList()
    if watchHeader then
        watchHeader:SetText(string.format("Watch List (%d)", #list))
    end

    wipe(activeWatchModelRows)
    local rowHeight = 28
    for i, mobName in ipairs(list) do
        local row = watchRows[i]
        if not row then
            row = CreateFrame("Frame", nil, watchContent)
            row:SetSize(214, rowHeight)

            row.colorBar = row:CreateTexture(nil, "OVERLAY")
            row.colorBar:SetSize(3, rowHeight - 6)
            row.colorBar:SetPoint("LEFT", row, "LEFT", 0, 0)

            row.icon = row:CreateTexture(nil, "OVERLAY")
            row.icon:SetSize(20, 20)
            row.icon:SetPoint("LEFT", row.colorBar, "RIGHT", 4, 0)
            row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

            row.model = CreateFrame("PlayerModel", nil, row)
            row.model:SetSize(24, 24)
            row.model:SetPoint("LEFT", row.colorBar, "RIGHT", 2, 0)
            row.model:Hide()

            row.del = CreateFlatButton(row, 18, 18, "x")
            row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)

            row.down = CreateFlatButton(row, 18, 18, "v")
            row.down:SetPoint("RIGHT", row.del, "LEFT", -2, 0)

            row.up = CreateFlatButton(row, 18, 18, "^")
            row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)

            row.pin = CreateFlatButton(row, 18, 18, "P")
            row.pin:SetPoint("RIGHT", row.up, "LEFT", -2, 0)
            row.pin:HookScript("OnEnter", function(self)
                local mn = self._mobName or "mob"
                local isPinned = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(mn)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                if isPinned then
                    GameTooltip:AddLine("Unpin 3D Waypoint", 1, 0.65, 0.25)
                    GameTooltip:AddLine("Removes the active 3D waypoint for " .. mn .. ".", 1, 1, 1)
                else
                    GameTooltip:AddLine("Pin Nearest Spawn", 0.2, 1, 0.5)
                    GameTooltip:AddLine("Drops a 3D waypoint to the closest " .. mn .. " spawn.", 1, 1, 1)
                end
                GameTooltip:Show()
            end)
            row.pin:HookScript("OnLeave", function() GameTooltip:Hide() end)

            row.fx = CreateFlatButton(row, 18, 18, "!")
            row.fx:SetPoint("RIGHT", row.pin, "LEFT", -2, 0)
            row.fx:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            row.fxIcon = row.fx:CreateTexture(nil, "OVERLAY")
            row.fxIcon:SetSize(13, 13)
            row.fxIcon:SetPoint("CENTER", 0, 0)
            row.fxIcon:Hide()
            row.fx:HookScript("OnEnter", function(self)
                local mn = self._mobName or "mob"
                local fxInfo = NS.GetMobEffectInfo and NS.GetMobEffectInfo(mn)
                local fxColored = NS.FormatMobEffects and NS.FormatMobEffects(mn, true)
                local rm = NS.GetMobRaidMark and NS.GetMobRaidMark(mn)
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:AddLine("Mob Effects & Party Warning", 1, 0.65, 0.2)
                if fxColored and fxColored ~= "" then
                    GameTooltip:AddLine("Effects: " .. fxColored, 1, 1, 1, true)
                else
                    GameTooltip:AddLine("No debuff/skill tags set yet.", 0.75, 0.75, 0.75)
                end
                if fxInfo then
                    local scope = (fxInfo.applyMobs ~= false and fxInfo.applyPlayers == true) and "Mobs & Players"
                        or (fxInfo.applyPlayers == true and "Players only" or "Mobs only")
                    GameTooltip:AddLine("Applies to: " .. scope, 0.75, 0.85, 0.95)
                end
                if rm and RAID_MARK_NAMES[rm] then
                    GameTooltip:AddLine("Raid Mark: " .. RAID_MARK_NAMES[rm], 1, 0.85, 0.3)
                end
                GameTooltip:AddLine("Left-click: Edit debuff/skill tags & raid mark", 0.75, 0.9, 1)
                GameTooltip:AddLine("Right-click: Warn party now", 0.3, 1, 0.55)
                GameTooltip:Show()
            end)
            row.fx:HookScript("OnLeave", function() GameTooltip:Hide() end)

            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
            row.label:SetPoint("RIGHT", row.fx, "LEFT", -4, 0)
            row.label:SetJustifyH("LEFT")
            row.label:SetWordWrap(false)

            watchRows[i] = row
        end

        local topY = (i - 1) * rowHeight
        row:SetPoint("TOPLEFT", watchContent, "TOPLEFT", 0, -topY)
        local mr, mg, mb = 0.2, 0.9, 1.0
        if NS.GetMobColor then
            mr, mg, mb = NS.GetMobColor(mobName)
        end
        row.colorBar:SetColorTexture(mr, mg, mb, 1)
        row.model:Hide()
        row.model._loadedNPCID = nil
        row.icon:Show()
        local wMeta = NS.GetWatchedTargetMeta and NS.GetWatchedTargetMeta(mobName) or nil
        local wIsSpot = (wMeta and wMeta.isSpot == true) or (NS.IsLocationSpot and NS.IsLocationSpot(mobName)) or false
        local wIsObj = (not wIsSpot) and NS.IsObjectTarget and NS.IsObjectTarget(mobName) or false
        local wObjID = (wMeta and wMeta.spotKey) or (wMeta and wMeta.exactObject and (wMeta.objectIDs or wMeta.objectID)) or nil
        local wExact = (wObjID ~= nil)
        local wID = (not wIsObj and not wIsSpot) and ((wMeta and wMeta.npcID) or (NS.DB and NS.DB.GetMobNPCID(mobName))) or nil
        if wIsSpot and NS.DB.GetLocationIcon then
            row.icon:SetTexture(NS.DB.GetLocationIcon())
        elseif wIsObj and NS.DB.GetObjectIcon then
            row.icon:SetTexture(NS.DB.GetObjectIcon())
        else
            row.icon:SetTexture(NS.DB.GetMobIcon(mobName))
        end
        if wID then
            activeWatchModelRows[#activeWatchModelRows + 1] = {
                model = row.model,
                fallback = row.icon,
                npcID = wID,
                topY = topY,
                botY = topY + rowHeight,
            }
        end
        row.label:SetText(mobName)
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            ShowMobPreview(mobName, wID, wObjID, wIsObj, nil, nil, wExact, wIsSpot)
            local objectID = (not wIsSpot) and (wObjID or (wIsObj and NS.DB and NS.DB.GetObjectIDByName and NS.DB.GetObjectIDByName(mobName))) or nil
            local spawnData = NS.DB and NS.DB.GetSpawnData and NS.DB.GetSpawnData(mobName, wID, wObjID or objectID, wExact) or nil
            local dungeons = (not wIsSpot and NS.Dungeons and NS.Dungeons.GetTargetLocations and NS.Dungeons.GetTargetLocations(mobName, spawnData, objectID, wID)) or {}
            local sources = {}
            for id, title in pairs((NS.GetWatchQuestSources and NS.GetWatchQuestSources(mobName)) or {}) do sources[id] = title end
            for _, dungeon in ipairs(dungeons) do
                for id, title in pairs(dungeon.quests or {}) do sources[id] = sources[id] or title end
            end
            local quests = NS.DB and NS.DB.GetActiveQuestProgressForTarget and NS.DB.GetActiveQuestProgressForTarget(mobName, wID, type(objectID) == "number" and objectID or nil, sources) or {}
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(mobName .. (wIsSpot and " |cff66ccff[Location]|r" or (wIsObj and " |cff44ffcc[Object]|r" or "")), mr, mg, mb)
            if not wIsSpot and not wIsObj then
                local fxColored = NS.FormatMobEffects and NS.FormatMobEffects(mobName, true)
                local rm = NS.GetMobRaidMark and NS.GetMobRaidMark(mobName)
                if fxColored and fxColored ~= "" then
                    GameTooltip:AddLine("Effects: " .. fxColored, 1, 0.72, 0.25, true)
                end
                if rm and RAID_MARK_NAMES[rm] then
                    GameTooltip:AddLine("Raid Mark: " .. RAID_MARK_NAMES[rm], 1, 0.85, 0.35)
                end
            end
            local canOpenDungeon = false
            for idx = 1, math.min(#dungeons, 3) do
                local dungeon = dungeons[idx]
                local previewFloors = (NS.Dungeons and NS.Dungeons.GetPreviewFloors and NS.Dungeons.GetPreviewFloors(dungeon)) or {}
                canOpenDungeon = canOpenDungeon or #previewFloors > 0
                local location = dungeon.name or "Dungeon"
                if type(dungeon.levels) == "string" then location = location .. "  (Lv " .. dungeon.levels .. ")" end
                if dungeon.multipleTargetFloors then
                    location = location .. "  • Multiple target floors"
                elseif dungeon.spot then
                    location = location .. "  • " .. (dungeon.spotFloorName or ("Floor " .. tostring(dungeon.spot.floor or "?")))
                end
                GameTooltip:AddLine("Dungeon: " .. location, 0.45, 0.84, 1)
                local hintText = (dungeon.spot and dungeon.spot.hint) or dungeon.note
                if hintText then
                    GameTooltip:AddLine(hintText, 0.9, 0.78, 0.52, true)
                end
            end
            if NS.Map and NS.Map.AddQuestProgressLines then
                NS.Map.AddQuestProgressLines(GameTooltip, quests, true)
            end
            if canOpenDungeon then
                GameTooltip:AddLine("Right-click: lock dungeon preview", 0.7, 0.7, 0.7)
            end
            GameTooltip:Show()
        end)
        row:SetScript("OnMouseUp", function(_, button)
            if button == "RightButton" then
                if not wIsSpot and NS.ShowDungeonPreview(mobName, wID, wObjID, wExact) then GameTooltip:Hide() end
                return
            end
            if button ~= "LeftButton" then return end
            if sideState.locked and sideState.mobName == mobName then
                ShowWatchListMap()
            else
                ShowMobPreview(mobName, wID, wObjID, wIsObj, true, nil, wExact, wIsSpot)
            end
        end)
        row:SetScript("OnLeave", function(self)
            if GameTooltip:IsOwned(self) then GameTooltip:Hide() end
            HideMobPreview()
        end)
        row.pin._mobName = mobName
        local wPinned = NS.Map and NS.Map.IsMobPinned and NS.Map.IsMobPinned(mobName)
        row.pin:SetSelected(wPinned)
        row.pin:SetScript("OnClick", function()
            if not NS.Map then return end
            if NS.Map.IsMobPinned and NS.Map.IsMobPinned(mobName) then
                NS.Map.ClearWaypoint()
            else
                NS.Map.PinNearestForMob(mobName, wID, wObjID, wExact)
            end
        end)
        if row.fx then
            row.fx._mobName = mobName
            if wIsObj or wIsSpot then
                row.fx:Hide()
                row.label:ClearAllPoints()
                row.label:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
                row.label:SetPoint("RIGHT", row.pin, "LEFT", -4, 0)
            else
                row.fx:Show()
                row.label:ClearAllPoints()
                row.label:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
                row.label:SetPoint("RIGHT", row.fx, "LEFT", -4, 0)
                local hasFx = NS.HasMobEffects and NS.HasMobEffects(mobName)
                local rm = NS.GetMobRaidMark and NS.GetMobRaidMark(mobName)
                local rmTex = GetRaidMarkTexture(rm)
                row.fx:SetSelected(hasFx and true or false)
                if rmTex then
                    row.fx:SetText("")
                    row.fxIcon:SetTexture(rmTex)
                    row.fxIcon:Show()
                else
                    row.fxIcon:Hide()
                    row.fx:SetText(hasFx and "|cffff9933!|r" or "|cff888888!|r")
                end
                row.fx:SetScript("OnClick", function(_, button)
                    if button == "RightButton" then
                        if NS.AnnounceMobEffects then NS.AnnounceMobEffects(mobName) end
                    elseif NS.OpenMobEffectEditor then
                        NS.OpenMobEffectEditor(mobName)
                    end
                end)
            end
        end
        row.up:SetAlpha(i > 1 and 1 or 0.35)
        row.down:SetAlpha(i < #list and 1 or 0.35)
        row.up:SetScript("OnClick", function()
            NS.MoveMob(i, -1)
        end)
        row.down:SetScript("OnClick", function()
            NS.MoveMob(i, 1)
        end)
        row.del:SetScript("OnClick", function()
            NS.RemoveMob(mobName)
        end)
        row:Show()
    end

    for i = #list + 1, #watchRows do
        watchRows[i].model:Hide()
        watchRows[i]:Hide()
    end

    watchContent:SetHeight(math.max(1, #list * rowHeight))
    UpdateScrollModels(watchScroll, activeWatchModelRows)
    if watchPlayerBox and watchPlayerBox.Refresh then
        watchPlayerBox.Refresh()
    end
    if tabButtons and tabButtons["PLAYERS"] then
        local active = NS.IsPlayerFilterActive and NS.IsPlayerFilterActive()
        tabButtons["PLAYERS"]:SetText(active and "|cff22ff77*|r |cff69ccf0Players|r" or "|cff69ccf0Players|r")
    end
    if effectRadarBtn then
        local fxActive = NS.IsEffectRadarActive and NS.IsEffectRadarActive() or false
        effectRadarBtn:SetSelected(fxActive)
        effectRadarBtn:SetText(fxActive and "|cff22ff77*|r |cffff9933Effects|r" or "|cffff9933! Effects|r")
    end
    -- If Watch List just resolved npcIDs (e.g. right after /reload), sync the floating minibar portrait too
    if NS.targetBtn and NS.targetBtn.icon and NS.targetBtn.icon:IsShown() and NS.targetBtn.model and not NS.targetBtn.model._msLoaded and #list > 0 then
        NS.UpdateButtonVisuals()
    end
end

UpdateTabVisuals = function()
    for mode, btn in pairs(tabButtons) do
        btn:SetSelected(mode == currentMode)
    end
end

local function CreateOptionCheckbox(parent, label, dbKey, onChange, tipTitle, tipDesc)
    local cb = CreateFlatCheckbox(parent, 16)
    cb:SetChecked(MobSniperDB[dbKey])

    local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", cb, "RIGHT", 6, 0)
    text:SetText(label)
    cb.label = text

    -- Extend hover & click area over the label text so hovering or clicking the words works naturally
    local labelW = (text.GetStringWidth and text:GetStringWidth()) or 84
    if labelW < 60 then labelW = 84 end
    if cb.SetHitRectInsets then
        cb:SetHitRectInsets(0, -(labelW + 10), -3, -3)
    end

    cb:SetScript("OnClick", function(self)
        local nextVal = not self:GetChecked()
        self:SetChecked(nextVal)
        MobSniperDB[dbKey] = nextVal
        if onChange then onChange(nextVal) end
    end)

    if tipTitle or tipDesc then
        cb:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tipTitle or label, 0.15, 0.95, 0.45)
            if tipDesc then
                GameTooltip:AddLine(tipDesc, 1, 1, 1, true)
            end
            GameTooltip:AddLine("Status: " .. (self:GetChecked() and "|cff22ff77ON|r" or "|cff999999OFF|r"), 0.75, 0.75, 0.75)
            GameTooltip:Show()
        end)
        cb:HookScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end

    optionCheckboxes[dbKey] = cb
    return cb
end

function NS.RefreshOptionCheckboxes()
    for dbKey, cb in pairs(optionCheckboxes) do
        cb:SetChecked(MobSniperDB[dbKey])
    end
    if mapToggleBtn then
        mapToggleBtn:SetSelected(MobSniperDB.showSidePanel)
    end
    if objGlowBtn then
        objGlowBtn:SetSelected(MobSniperDB.objectGlow)
    end
    if objPinBtn then
        objPinBtn:SetSelected(MobSniperDB.autoPinObjects)
    end
end

--------------------------------------------------------------------------------
-- Main Search & Config Window (EllesmereUI Flat Style)
--------------------------------------------------------------------------------
local function CreateMainFrame()
    local f = CreateFrame("Frame", "MobSniperMainFrame", UIParent, "BackdropTemplate")
    f:SetSize(780, 580)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    SetFlatBackdrop(f, BG_MAIN, BORDER_SOFT)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePos(self, "framePos")
    end)

    RestorePos(f, "framePos", 0, 40)
    table.insert(UISpecialFrames, "MobSniperMainFrame")

    -- Top class-colored 2px accent strip
    local topAccent = f:CreateTexture(nil, "OVERLAY")
    topAccent:SetHeight(2)
    topAccent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    topAccent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    local ar, ag, ab = GetAccentColor()
    topAccent:SetColorTexture(ar, ag, ab, 1)

    -- Header
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("|cff00ff88MobSniper|r |cff888888• WoW: Forever|r")

    local statusText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    statusText:SetPoint("LEFT", title, "RIGHT", 10, 0)
    statusText:SetText(NS.DB.HasQuestie() and "|cff44ff44Questie DB Active|r" or "|cffffaa00Quest Log + Manual Mode|r")
    f.statusText = statusText

    local closeBtn = CreateFlatButton(f, 22, 22, "x")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    mapToggleBtn = CreateFlatButton(f, 76, 22, "Spawn Map")
    mapToggleBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    mapToggleBtn:SetSelected(MobSniperDB.showSidePanel)
    mapToggleBtn:SetScript("OnClick", function(self)
        MobSniperDB.showSidePanel = not MobSniperDB.showSidePanel
        self:SetSelected(MobSniperDB.showSidePanel)
        if optionCheckboxes.showSidePanel then
            optionCheckboxes.showSidePanel:SetChecked(MobSniperDB.showSidePanel)
        end
        if MobSniperDB.showSidePanel then
            ShowWatchListMap()
        elseif previewCard then
            previewCard:Hide()
        end
    end)
    mapToggleBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("3D Model & Spawn Map Side Panel", 0.15, 0.95, 0.45)
        GameTooltip:AddLine("Shows or hides the docked side panel with the interactive 3D mob viewer and zoomable spawn map.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    mapToggleBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    objGlowBtn = CreateFlatButton(f, 68, 22, "Obj Glow")
    objGlowBtn:SetPoint("RIGHT", mapToggleBtn, "LEFT", -4, 0)
    objGlowBtn:SetSelected(MobSniperDB.objectGlow)
    objGlowBtn:SetScript("OnClick", function(self)
        MobSniperDB.objectGlow = not MobSniperDB.objectGlow
        self:SetSelected(MobSniperDB.objectGlow)
        if NS.ApplyObjectGlowCVars then
            NS.ApplyObjectGlowCVars(MobSniperDB.objectGlow, false)
        end
    end)
    objGlowBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Ground Object Glow & Soft-Target Icon", 0.25, 1, 0.8)
        GameTooltip:AddLine("Enables Blizzard's native glowing outline (Outline Mode) + floating interact icon over nearby caches, chests, herbs, and quest objects.", 1, 1, 1, true)
        GameTooltip:AddLine("Click again to restore your previous CVar settings.", 0.75, 0.75, 0.75)
        GameTooltip:Show()
    end)
    objGlowBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    objPinBtn = CreateFlatButton(f, 64, 22, "Auto-Pin")
    objPinBtn:SetPoint("RIGHT", objGlowBtn, "LEFT", -4, 0)
    objPinBtn:SetSelected(MobSniperDB.autoPinObjects)
    objPinBtn:SetScript("OnClick", function(self)
        MobSniperDB.autoPinObjects = not MobSniperDB.autoPinObjects
        self:SetSelected(MobSniperDB.autoPinObjects)
        NS.Print("Ground Object Auto-Pin " .. (MobSniperDB.autoPinObjects and "|cff22ff77ON|r (drops a 3D waypoint pin when hovered/located)." or "|cffaaaaaaOFF|r."))
    end)
    objPinBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Ground Object Radar + Auto 3D Pin", 0.25, 1, 0.8)
        GameTooltip:AddLine("When your mouse sweeps over a watched cache, chest, herb, or quest object, rings the bell, flashes the banner, and drops a 3D SuperTrack waypoint pin right on it.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    objPinBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local leftHeaderAnchor = objPinBtn
    if issecretvalue then
        local targetBtn = CreateFlatButton(f, 56, 22, "Target")
        targetBtn:SetPoint("RIGHT", objPinBtn, "LEFT", -4, 0)
        targetBtn:SetScript("OnClick", function() NS.OpenTargetActions() end)
        targetBtn:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
            GameTooltip:AddLine("Current Target", 0.25, 1, 0.8)
            GameTooltip:AddLine("Copy the name or update the Watch List.", 1, 1, 1)
            GameTooltip:Show()
        end)
        targetBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
        leftHeaderAnchor = targetBtn
    end

    effectRadarBtn = CreateFlatButton(f, 68, 22, "|cffff9933! Effects|r")
    effectRadarBtn:SetPoint("RIGHT", leftHeaderAnchor, "LEFT", -4, 0)
    local fxInitActive = NS.IsEffectRadarActive and NS.IsEffectRadarActive() or false
    effectRadarBtn:SetSelected(fxInitActive)
    effectRadarBtn:SetText(fxInitActive and "|cff22ff77*|r |cffff9933Effects|r" or "|cffff9933! Effects|r")
    effectRadarBtn:SetScript("OnClick", function()
        if NS.OpenEffectRadar then
            NS.OpenEffectRadar()
        end
    end)
    effectRadarBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Effect Radar (Auto-Scan Dangerous Mobs)", 1, 0.65, 0.2)
        GameTooltip:AddLine("Check debuffs/skills (Silence, Nature Lock, Fear, Polymorph, etc.) to automatically scan nearby mobs, alert you, mark them, and warn your party — no mob names needed!", 1, 1, 1, true)
        if NS.IsEffectRadarActive and NS.IsEffectRadarActive() then
            GameTooltip:AddLine("Active: " .. (NS.GetEffectRadarSummary and NS.GetEffectRadarSummary() or ""), 0.2, 1, 0.5, true)
        end
        GameTooltip:Show()
    end)
    effectRadarBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    -- Flat Search Bar
    local searchWrap = CreateFrame("Frame", nil, f, "BackdropTemplate")
    searchWrap:SetSize(574, 26)
    searchWrap:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -38)
    SetFlatBackdrop(searchWrap, BG_INPUT, BORDER_SOFT)

    searchBox = CreateFrame("EditBox", "MobSniperSearchBox", searchWrap)
    searchBox:SetPoint("TOPLEFT", searchWrap, "TOPLEFT", 8, 0)
    searchBox:SetPoint("BOTTOMRIGHT", searchWrap, "BOTTOMRIGHT", -26, 0)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetAutoFocus(false)

    searchPlaceholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPlaceholder:SetPoint("LEFT", searchBox, "LEFT", 2, 0)

    searchClearBtn = CreateFrame("Button", nil, searchWrap)
    searchClearBtn:SetSize(20, 20)
    searchClearBtn:SetPoint("RIGHT", searchWrap, "RIGHT", -3, 0)
    searchClearBtn.text = searchClearBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    searchClearBtn.text:SetPoint("CENTER", 0, 0)
    searchClearBtn.text:SetText("|cff888888x|r")
    searchClearBtn:Hide()
    searchClearBtn:SetScript("OnEnter", function(self)
        self.text:SetText("|cffffffffx|r")
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Clear search", 1, 1, 1)
        GameTooltip:Show()
    end)
    searchClearBtn:SetScript("OnLeave", function(self)
        self.text:SetText("|cff888888x|r")
        GameTooltip:Hide()
    end)
    searchClearBtn:SetScript("OnClick", function()
        searchBox:SetText("")
        searchBox:ClearFocus()
        RunSearch()
    end)

    searchBox:SetScript("OnEditFocusGained", function()
        local r, g, b = GetAccentColor()
        searchWrap:SetBackdropBorderColor(r, g, b, 1)
    end)
    searchBox:SetScript("OnEditFocusLost", function()
        searchWrap:SetBackdropBorderColor(BORDER_SOFT[1], BORDER_SOFT[2], BORDER_SOFT[3], 1)
    end)
    searchBox:SetScript("OnTextChanged", function(self, userInput)
        local txt = self:GetText() or ""
        if txt == "" then searchPlaceholder:Show() else searchPlaceholder:Hide() end
        if searchClearBtn then
            if txt == "" then searchClearBtn:Hide() else searchClearBtn:Show() end
        end
        if userInput then
            if currentMode == "SAVED" and txt ~= "" then
                currentMode = "ALL"
                UpdateTabVisuals()
            end
            ScheduleAutoSearch()
        end
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        RunSearch()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    favSearchBtn = CreateFlatButton(f, 28, 26, "|cffaaaaaa*|r")
    favSearchBtn:SetPoint("LEFT", searchWrap, "RIGHT", 6, 0)
    favSearchBtn:SetScript("OnClick", function()
        local searchMode = (currentMode == "SAVED" or currentMode == "RECENT") and "ALL" or currentMode
        NS.ToggleFavoriteSearch(searchBox:GetText() or "", searchMode)
        UpdateFavStarButton()
        if playerFilterPanel and resultsScroll then
        if currentMode == "PLAYERS" then
            resultsScroll:Hide()
            playerFilterPanel:Show()
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
            return
        else
            playerFilterPanel:Hide()
            resultsScroll:Show()
        end
    end
    if currentMode == "SAVED" then RunSearch() end
    end)
    favSearchBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Favorite This Search", 1, 0.82, 0)
        GameTooltip:AddLine("Save or remove the current search term in your Saved tab.", 1, 1, 1)
        GameTooltip:Show()
    end)
    favSearchBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local searchBtn = CreateFlatButton(f, 72, 26, "Search")
    searchBtn:SetPoint("LEFT", favSearchBtn, "RIGHT", 6, 0)
    searchBtn:SetScript("OnClick", RunSearch)

    local clearSearchBtn = CreateFlatButton(f, 62, 26, "Clear")
    clearSearchBtn:SetPoint("LEFT", searchBtn, "RIGHT", 6, 0)
    clearSearchBtn:SetScript("OnClick", function()
        searchBox:SetText("")
        RunSearch()
    end)

    -- Mode filter tabs
    local modes = {
        { key = "ALL",     label = "All",       w = 34 },
        { key = "ACTIVE",  label = "My Quests", w = 68 },
        { key = "QUEST",   label = "Quest",     w = 46 },
        { key = "ITEM",    label = "Drop",      w = 42 },
        { key = "MOB",     label = "Mob",       w = 40 },
        { key = "OBJECT",  label = "|cff44ffccObject|r", w = 50 },
        { key = "PLAYERS", label = "|cff69ccf0Players|r", w = 54 },
        { key = "RECENT",  label = "|cff22ff77Recent|r", w = 50 },
        { key = "SAVED",   label = "|cffffd100Saved *|r", w = 58 },
    }
    local prevTab
    for _, m in ipairs(modes) do
        local tb = CreateFlatButton(f, m.w, 22, m.label)
        if not prevTab then
            tb:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -72)
        else
            tb:SetPoint("LEFT", prevTab, "RIGHT", 4, 0)
        end
        tb:SetScript("OnClick", function()
            currentMode = m.key
            UpdateTabVisuals()
            RunSearch()
        end)
        tabButtons[m.key] = tb
        prevTab = tb
    end
    UpdateTabVisuals()

    tipText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tipText:SetPoint("LEFT", prevTab, "RIGHT", 10, 0)
    tipText:SetText("Hover mob for 3D + Spawn Map")

    clearRecentBtn = CreateFlatButton(f, 92, 22, "Clear History")
    clearRecentBtn:SetPoint("LEFT", prevTab, "RIGHT", 10, 0)
    clearRecentBtn:SetScript("OnClick", function()
        NS.ClearRecentSnipes()
        RunSearch()
    end)
    clearRecentBtn:Hide()

    -- Left results panel
    local resultsPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    resultsPanel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -100)
    resultsPanel:SetSize(500, 404)
    SetFlatBackdrop(resultsPanel, BG_PANEL, BORDER_DIM)

    resultsScroll = CreateFrame("ScrollFrame", "MobSniperResultsScroll", resultsPanel, "UIPanelScrollFrameTemplate")
    resultsScroll:SetPoint("TOPLEFT", resultsPanel, "TOPLEFT", 6, -6)
    resultsScroll:SetPoint("BOTTOMRIGHT", resultsPanel, "BOTTOMRIGHT", -26, 6)
    resultsScroll:HookScript("OnVerticalScroll", function()
        UpdateScrollModels(resultsScroll, activeResultModelRows)
    end)

    resultsContent = CreateFrame("Frame", nil, resultsScroll)
    resultsContent:SetSize(468, 1)
    resultsScroll:SetScrollChild(resultsContent)

    -- Players Radar Filter Panel (shown when Players tab is selected)
    playerFilterPanel = CreateFrame("Frame", nil, resultsPanel)
    playerFilterPanel:SetPoint("TOPLEFT", resultsPanel, "TOPLEFT", 12, -10)
    playerFilterPanel:SetPoint("BOTTOMRIGHT", resultsPanel, "BOTTOMRIGHT", -12, 10)
    playerFilterPanel:Hide()

    local pfEnableCB = CreateFlatCheckbox(playerFilterPanel, 16)
    pfEnableCB:SetPoint("TOPLEFT", playerFilterPanel, "TOPLEFT", 0, -2)
    local pfEnableLbl = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pfEnableLbl:SetPoint("LEFT", pfEnableCB, "RIGHT", 6, 0)
    pfEnableLbl:SetText("Enable Player Class & Level Radar")
    pfEnableCB:SetScript("OnClick", function(self)
        local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
        if not pf then return end
        pf.enabled = not pf.enabled
        self:SetChecked(pf.enabled)
        if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
        if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
    end)

    local pfStatus = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    pfStatus:SetPoint("TOPRIGHT", playerFilterPanel, "TOPRIGHT", 0, -5)
    pfStatus:SetJustifyH("RIGHT")

    local pfClassHdr = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pfClassHdr:SetPoint("TOPLEFT", pfEnableCB, "BOTTOMLEFT", 0, -14)
    pfClassHdr:SetText("|cffddddddTarget Classes|r")

    local pfAllBtn = CreateFlatButton(playerFilterPanel, 42, 20, "All")
    pfAllBtn:SetPoint("RIGHT", playerFilterPanel, "RIGHT", -48, 0)
    pfAllBtn:SetPoint("TOP", pfClassHdr, "TOP", 0, 3)

    local pfNoneBtn = CreateFlatButton(playerFilterPanel, 44, 20, "None")
    pfNoneBtn:SetPoint("LEFT", pfAllBtn, "RIGHT", 4, 0)

    local pfClearSkipBtn = CreateFlatButton(playerFilterPanel, 92, 20, "|cffffaa44Skipped (0)|r")
    pfClearSkipBtn:SetPoint("RIGHT", pfAllBtn, "LEFT", -6, 0)
    pfClearSkipBtn:SetPoint("TOP", pfClassHdr, "TOP", 0, 3)
    pfClearSkipBtn:Hide()
    pfClearSkipBtn:SetScript("OnClick", function()
        if NS.ClearIgnoredPlayers then NS.ClearIgnoredPlayers() end
    end)
    pfClearSkipBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Clear Skipped Players", 1, 0.72, 0.2)
        local skipped = NS.GetIgnoredPlayers and NS.GetIgnoredPlayers() or {}
        for i = 1, math.min(#skipped, 10) do
            GameTooltip:AddLine(" - " .. skipped[i], 1, 1, 1)
        end
        GameTooltip:AddLine("Click to clear all skipped players.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    pfClearSkipBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local pfClassBtns = {}
    for idx, cls in ipairs(PLAYER_CLASSES) do
        local col = (idx - 1) % 3
        local rowIdx = math.floor((idx - 1) / 3)
        local cb = CreateFlatButton(playerFilterPanel, 152, 30, "")
        cb:SetPoint("TOPLEFT", pfClassHdr, "BOTTOMLEFT", col * 160, -8 - rowIdx * 36)

        local icon = cb:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", cb, "LEFT", 7, 0)
        ApplyClassIcon(icon, cls.file)
        cb.classIcon = icon

        cb.text:ClearAllPoints()
        cb.text:SetPoint("LEFT", icon, "RIGHT", 7, 0)
        cb.text:SetPoint("RIGHT", cb, "RIGHT", -6, 0)
        cb.text:SetJustifyH("LEFT")
        cb.text:SetText(cls.hex .. cls.name .. "|r")

        cb:SetScript("OnClick", function()
            local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
            if not pf then return end
            pf.classes[cls.file] = not pf.classes[cls.file]
            if pf.classes[cls.file] then
                pf.enabled = true
            end
            if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
        end)
        pfClassBtns[cls.file] = cb
    end

    pfAllBtn:SetScript("OnClick", function()
        local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
        if not pf then return end
        for _, cls in ipairs(PLAYER_CLASSES) do pf.classes[cls.file] = true end
        pf.enabled = true
        if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
        if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
    end)
    pfNoneBtn:SetScript("OnClick", function()
        local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
        if not pf then return end
        wipe(pf.classes)
        if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
        if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
    end)

    local pfLevelHdr = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pfLevelHdr:SetPoint("TOPLEFT", pfClassHdr, "BOTTOMLEFT", 0, -124)
    pfLevelHdr:SetText("|cffddddddLevel Filter|r")

    local minLbl = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    minLbl:SetPoint("TOPLEFT", pfLevelHdr, "BOTTOMLEFT", 0, -11)
    minLbl:SetText("Min Lv:")

    local minWrap = CreateFrame("Frame", nil, playerFilterPanel, "BackdropTemplate")
    minWrap:SetSize(44, 24)
    minWrap:SetPoint("LEFT", minLbl, "RIGHT", 6, 0)
    SetFlatBackdrop(minWrap, BG_INPUT, BORDER_SOFT)
    local minBox = CreateFrame("EditBox", nil, minWrap)
    minBox:SetAllPoints(minWrap)
    minBox:SetFontObject("GameFontHighlightSmall")
    minBox:SetJustifyH("CENTER")
    minBox:SetNumeric(true)
    minBox:SetMaxLetters(2)
    minBox:SetAutoFocus(false)

    local maxLbl = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    maxLbl:SetPoint("LEFT", minWrap, "RIGHT", 10, 0)
    maxLbl:SetText("Max Lv:")

    local maxWrap = CreateFrame("Frame", nil, playerFilterPanel, "BackdropTemplate")
    maxWrap:SetSize(44, 24)
    maxWrap:SetPoint("LEFT", maxLbl, "RIGHT", 6, 0)
    SetFlatBackdrop(maxWrap, BG_INPUT, BORDER_SOFT)
    local maxBox = CreateFrame("EditBox", nil, maxWrap)
    maxBox:SetAllPoints(maxWrap)
    maxBox:SetFontObject("GameFontHighlightSmall")
    maxBox:SetJustifyH("CENTER")
    maxBox:SetNumeric(true)
    maxBox:SetMaxLetters(2)
    maxBox:SetAutoFocus(false)

    local function CommitLevels()
        local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
        if not pf then return end
        local lo = math.max(1, math.min(60, tonumber(minBox:GetText()) or 1))
        local hi = math.max(lo, math.min(60, tonumber(maxBox:GetText()) or 60))
        pf.minLevel, pf.maxLevel = lo, hi
        if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
        if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
    end
    minBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); CommitLevels() end)
    minBox:SetScript("OnEditFocusLost", CommitLevels)
    maxBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); CommitLevels() end)
    maxBox:SetScript("OnEditFocusLost", CommitLevels)

    local lvlPresets = {
        { label = "Any", lo = 1, hi = 60, w = 38 },
        { label = "20+", lo = 20, hi = 60, w = 38 },
        { label = "40+", lo = 40, hi = 60, w = 38 },
        { label = "50+", lo = 50, hi = 60, w = 38 },
        { label = "60",  lo = 60, hi = 60, w = 34 },
    }
    local pfPresetBtns = {}
    local prevPreset = maxWrap
    for _, pr in ipairs(lvlPresets) do
        local pb = CreateFlatButton(playerFilterPanel, pr.w, 24, pr.label)
        pb:SetPoint("LEFT", prevPreset, "RIGHT", prevPreset == maxWrap and 12 or 4, 0)
        pb:SetScript("OnClick", function()
            local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
            if not pf then return end
            pf.minLevel, pf.maxLevel = pr.lo, pr.hi
            if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
        end)
        pfPresetBtns[#pfPresetBtns + 1] = { btn = pb, lo = pr.lo, hi = pr.hi }
        prevPreset = pb
    end

    local pfFacHdr = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pfFacHdr:SetPoint("TOPLEFT", minLbl, "BOTTOMLEFT", 0, -22)
    pfFacHdr:SetText("|cffddddddPlayer Side|r")

    local facOpts = {
        { key = "ALL",      label = "All Players", w = 96 },
        { key = "FRIENDLY", label = "|cff44ff88Friendly|r", w = 86 },
        { key = "ENEMY",    label = "|cffff5555Enemy|r", w = 80 },
    }
    local pfFacBtns = {}
    local prevFac
    for _, fo in ipairs(facOpts) do
        local fb = CreateFlatButton(playerFilterPanel, fo.w, 24, fo.label)
        if not prevFac then
            fb:SetPoint("TOPLEFT", pfFacHdr, "BOTTOMLEFT", 0, -8)
        else
            fb:SetPoint("LEFT", prevFac, "RIGHT", 6, 0)
        end
        fb:SetScript("OnClick", function()
            local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
            if not pf then return end
            pf.faction = fo.key
            if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
        end)
        pfFacBtns[fo.key] = fb
        prevFac = fb
    end

    local addComboBtn = CreateFlatButton(playerFilterPanel, 108, 24, "|cff22ff77+ Add Combo|r")
    addComboBtn:SetPoint("RIGHT", playerFilterPanel, "RIGHT", 0, 0)
    addComboBtn:SetPoint("TOP", pfFacBtns["ALL"], "TOP", 0, 0)
    addComboBtn:SetScript("OnClick", function()
        CommitLevels()
        if NS.AddPlayerFilterRule and NS.AddPlayerFilterRule() then
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
        end
    end)
    addComboBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Add Combination", 0.2, 1, 0.5)
        GameTooltip:AddLine("Locks this Class + Level + Side combo into your active list so you can add another different combo (e.g. Friendly Mage 40+ AND Enemy Rogue 50+).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    addComboBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local pfRulesHdr = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    pfRulesHdr:SetPoint("TOPLEFT", pfFacHdr, "BOTTOMLEFT", 0, -40)
    pfRulesHdr:SetText("|cffddddddSaved Combos (0)|r")

    local savePlayerPresetBtn = CreateFlatButton(playerFilterPanel, 88, 20, "Save Preset")
    savePlayerPresetBtn:SetPoint("RIGHT", playerFilterPanel, "RIGHT", 0, 0)
    savePlayerPresetBtn:SetPoint("TOP", pfRulesHdr, "TOP", 0, 3)
    savePlayerPresetBtn:SetScript("OnClick", function()
        CommitLevels()
        if not (NS.GetActivePlayerRules and #NS.GetActivePlayerRules() > 0) then
            NS.Print("Select at least one class or combo before saving a Player Radar preset.")
            return
        end
        StaticPopup_Show("MOBSNIPER_SAVE_PLAYER_PRESET")
    end)
    savePlayerPresetBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Save Player Radar Preset", 0.41, 0.80, 0.94)
        GameTooltip:AddLine("Saves all your active class/level combos into the Saved * tab so you can switch configs in 1 click.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    savePlayerPresetBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local friendlyPlatesBtn = CreateFlatButton(playerFilterPanel, 128, 20, "Friendly Plates: OFF")
    friendlyPlatesBtn:SetPoint("RIGHT", savePlayerPresetBtn, "LEFT", -6, 0)
    friendlyPlatesBtn:SetPoint("TOP", pfRulesHdr, "TOP", 0, 3)
    friendlyPlatesBtn:SetScript("OnClick", function()
        if InCombatLockdown and InCombatLockdown() then
            NS.Print("Leave combat to toggle Friendly Nameplates.")
            return
        end
        local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
        local setCVar = (C_CVar and C_CVar.SetCVar) or SetCVar
        if getCVar and setCVar then
            local on = tostring(getCVar("nameplateShowFriends")) == "1"
            pcall(setCVar, "nameplateShowFriends", on and "0" or "1")
            if not on and NS.BoostNameplateDistance then NS.BoostNameplateDistance() end
            if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
        end
    end)
    friendlyPlatesBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Toggle Friendly Nameplates (Shift+V)", 0.2, 1, 0.5)
        GameTooltip:AddLine("WoW only lets addons auto-detect nearby friendly players hands-free when Friendly Nameplates are ON. Also boosts nameplate distance to max.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    friendlyPlatesBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local pfRuleRows = {}
    for rIdx = 1, 4 do
        local rr = CreateFrame("Frame", nil, playerFilterPanel, "BackdropTemplate")
        rr:SetHeight(24)
        rr:SetPoint("TOPLEFT", pfRulesHdr, "BOTTOMLEFT", 0, -6 - (rIdx - 1) * 26)
        rr:SetPoint("RIGHT", playerFilterPanel, "RIGHT", 0, 0)
        SetFlatBackdrop(rr, BG_ROW, BORDER_DIM)

        rr.icons = {}
        for icIdx = 1, 4 do
            local ic = rr:CreateTexture(nil, "ARTWORK")
            ic:SetSize(16, 16)
            ic:SetPoint("LEFT", rr, "LEFT", 6 + (icIdx - 1) * 18, 0)
            ic:Hide()
            rr.icons[icIdx] = ic
        end

        rr.label = rr:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        rr.label:SetPoint("LEFT", rr, "LEFT", 82, 0)
        rr.label:SetPoint("RIGHT", rr, "RIGHT", -28, 0)
        rr.label:SetJustifyH("LEFT")
        rr.label:SetWordWrap(false)

        rr.del = CreateFlatButton(rr, 18, 18, "x")
        rr.del:SetPoint("RIGHT", rr, "RIGHT", -4, 0)
        rr:Hide()
        pfRuleRows[rIdx] = rr
    end

    local pfHelp = playerFilterPanel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    pfHelp:SetPoint("TOPLEFT", pfRulesHdr, "BOTTOMLEFT", 0, -8)
    pfHelp:SetPoint("RIGHT", playerFilterPanel, "RIGHT", 0, 0)
    pfHelp:SetJustifyH("LEFT")
    pfHelp:SetWordWrap(true)
    pfHelp:SetText("Tip: Pick classes, level & side above — it scans live immediately, or click '+ Add Combo' to stack multiple combinations at once (e.g. Friendly Mage 40+ AND Enemy Rogue 50+).")

    playerFilterPanel.Refresh = function()
        local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
        if not pf then return end
        pfEnableCB:SetChecked(pf.enabled and true or false)
        if NS.IsPlayerFilterActive and NS.IsPlayerFilterActive() then
            pfStatus:SetText("|cff22ff77ACTIVE:|r " .. (NS.GetPlayerFilterSummary and NS.GetPlayerFilterSummary() or ""))
        else
            pfStatus:SetText("|cff888888Inactive|r")
        end
        local anyPicked = false
        for _, cls in ipairs(PLAYER_CLASSES) do
            local btn = pfClassBtns[cls.file]
            if btn then
                local on = pf.classes[cls.file] and true or false
                if on then anyPicked = true end
                btn:SetSelected(on)
                btn.classIcon:SetAlpha(on and 1.0 or 0.45)
            end
        end
        addComboBtn:SetAlpha(anyPicked and 1.0 or 0.45)
        local getCVar = (C_CVar and C_CVar.GetCVar) or GetCVar
        if getCVar and friendlyPlatesBtn then
            local fOn = tostring(getCVar("nameplateShowFriends")) == "1"
            local warn = NS.NeedsFriendlyNameplates and NS.NeedsFriendlyNameplates()
            if fOn then
                friendlyPlatesBtn:SetText("|cff22ff77Friendly Plates: ON|r")
                friendlyPlatesBtn:SetSelected(true)
            elseif warn then
                friendlyPlatesBtn:SetText("|cffffbb33! Friendly Plates: OFF|r")
                friendlyPlatesBtn:SetSelected(false)
                friendlyPlatesBtn:SetBackdropBorderColor(1.0, 0.72, 0.15, 0.95)
            else
                friendlyPlatesBtn:SetText("|cffaaaaaaFriendly Plates: OFF|r")
                friendlyPlatesBtn:SetSelected(false)
            end
        end
        if not minBox:HasFocus() then minBox:SetText(tostring(pf.minLevel or 1)) end
        if not maxBox:HasFocus() then maxBox:SetText(tostring(pf.maxLevel or 60)) end
        for _, pr in ipairs(pfPresetBtns) do
            pr.btn:SetSelected(pf.minLevel == pr.lo and pf.maxLevel == pr.hi)
        end
        for k, fb in pairs(pfFacBtns) do
            fb:SetSelected((pf.faction or "ALL") == k)
        end
        if pfClearSkipBtn then
            local skipped = NS.GetIgnoredPlayers and NS.GetIgnoredPlayers() or {}
            if #skipped > 0 then
                pfClearSkipBtn:SetText(string.format("|cffffaa44Skipped (%d)|r", #skipped))
                pfClearSkipBtn:Show()
            else
                pfClearSkipBtn:Hide()
            end
        end
        local rules = type(pf.rules) == "table" and pf.rules or {}
        if #rules > #pfRuleRows then
            pfRulesHdr:SetText(string.format("|cffddddddSaved Combos (%d — showing %d)|r", #rules, #pfRuleRows))
        else
            pfRulesHdr:SetText(string.format("|cffddddddSaved Combos (%d)|r", #rules))
        end
        if #rules == 0 then
            pfHelp:Show()
            for _, rr in ipairs(pfRuleRows) do rr:Hide() end
        else
            pfHelp:Hide()
            for rIdx, rr in ipairs(pfRuleRows) do
                local rule = rules[rIdx]
                if rule then
                    local icCount = 0
                    for _, cls in ipairs(PLAYER_CLASSES) do
                        if rule.classes and rule.classes[cls.file] and icCount < #rr.icons then
                            icCount = icCount + 1
                            ApplyClassIcon(rr.icons[icCount], cls.file)
                            rr.icons[icCount]:Show()
                        end
                    end
                    for j = icCount + 1, #rr.icons do rr.icons[j]:Hide() end
                    rr.label:ClearAllPoints()
                    rr.label:SetPoint("LEFT", rr, "LEFT", 10 + icCount * 18, 0)
                    rr.label:SetPoint("RIGHT", rr, "RIGHT", -28, 0)
                    rr.label:SetText(NS.FormatPlayerRule and NS.FormatPlayerRule(rule) or "")
                    rr.del:SetScript("OnClick", function()
                        if NS.RemovePlayerFilterRule then NS.RemovePlayerFilterRule(rIdx) end
                        if playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
                    end)
                    rr:Show()
                else
                    rr:Hide()
                end
            end
        end
    end

    NS.RefreshPlayerFilterUI = function()
        if playerFilterPanel and playerFilterPanel.Refresh then
            playerFilterPanel.Refresh()
        end
    end

    -- Right watch list panel
    local watchPanel = CreateFrame("Frame", nil, f, "BackdropTemplate")
    watchPanel:SetPoint("TOPLEFT", resultsPanel, "TOPRIGHT", 8, 0)
    watchPanel:SetSize(244, 404)
    SetFlatBackdrop(watchPanel, BG_PANEL, BORDER_DIM)

    watchHeader = watchPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    watchHeader:SetPoint("TOPLEFT", watchPanel, "TOPLEFT", 8, -9)
    watchHeader:SetText("Watch List (0)")

    local clearWatchBtn = CreateFlatButton(watchPanel, 48, 19, "Clear")
    clearWatchBtn:SetPoint("TOPRIGHT", watchPanel, "TOPRIGHT", -6, -6)
    clearWatchBtn:SetScript("OnClick", NS.ClearWatchList)

    local saveWatchBtn = CreateFlatButton(watchPanel, 48, 19, "Save")
    saveWatchBtn:SetPoint("RIGHT", clearWatchBtn, "LEFT", -4, 0)
    saveWatchBtn:SetScript("OnClick", function()
        if #NS.GetWatchList() == 0 then
            if NS.IsPlayerFilterActive and NS.IsPlayerFilterActive() then
                StaticPopup_Show("MOBSNIPER_SAVE_PLAYER_PRESET")
                return
            end
            NS.Print("Add at least one mob to your Watch List before saving.")
            return
        end
        StaticPopup_Show("MOBSNIPER_SAVE_LIST")
    end)

    watchScroll = CreateFrame("ScrollFrame", "MobSniperWatchScroll", watchPanel, "UIPanelScrollFrameTemplate")
    watchScroll:SetPoint("TOPLEFT", watchPanel, "TOPLEFT", 6, -30)
    watchScroll:SetPoint("BOTTOMRIGHT", watchPanel, "BOTTOMRIGHT", -24, 6)
    watchScroll:HookScript("OnVerticalScroll", function()
        UpdateScrollModels(watchScroll, activeWatchModelRows)
    end)

    watchContent = CreateFrame("Frame", nil, watchScroll)
    watchContent:SetSize(214, 1)
    watchScroll:SetScrollChild(watchContent)

    -- Docked bottom Player Radar indicator inside Watch List panel (visible whenever Player Radar is active)
    watchPlayerBox = CreateFrame("Button", nil, watchPanel, "BackdropTemplate")
    watchPlayerBox:SetPoint("BOTTOMLEFT", watchPanel, "BOTTOMLEFT", 6, 6)
    watchPlayerBox:SetPoint("BOTTOMRIGHT", watchPanel, "BOTTOMRIGHT", -6, 6)
    watchPlayerBox:SetHeight(66)
    SetFlatBackdrop(watchPlayerBox, { 0.05, 0.09, 0.13, 0.95 }, { 0.25, 0.65, 0.85, 0.85 })
    watchPlayerBox:Hide()

    local wpTitle = watchPlayerBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    wpTitle:SetPoint("TOPLEFT", watchPlayerBox, "TOPLEFT", 8, -7)
    wpTitle:SetText("|cff22ff77*|r |cff69ccf0Player Radar|r")

    local wpOffBtn = CreateFlatButton(watchPlayerBox, 18, 18, "x")
    wpOffBtn:SetPoint("TOPRIGHT", watchPlayerBox, "TOPRIGHT", -5, -5)
    wpOffBtn:SetScript("OnClick", function()
        local pf = NS.GetPlayerFilter and NS.GetPlayerFilter()
        if pf then
            pf.enabled = false
            if NS.NotifyPlayerFilterChanged then NS.NotifyPlayerFilterChanged() end
            if playerFilterPanel and playerFilterPanel.Refresh then playerFilterPanel.Refresh() end
        end
    end)
    wpOffBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Disable Player Radar", 1, 0.6, 0.2)
        GameTooltip:Show()
    end)
    wpOffBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    local wpIcons = {}
    for i = 1, #PLAYER_CLASSES do
        local ic = watchPlayerBox:CreateTexture(nil, "ARTWORK")
        ic:SetSize(18, 18)
        ic:SetPoint("TOPLEFT", watchPlayerBox, "TOPLEFT", 8 + (i - 1) * 21, -24)
        ic:Hide()
        wpIcons[i] = ic
    end

    local wpSummary = watchPlayerBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    wpSummary:SetPoint("BOTTOMLEFT", watchPlayerBox, "BOTTOMLEFT", 8, 6)
    wpSummary:SetPoint("BOTTOMRIGHT", watchPlayerBox, "BOTTOMRIGHT", -8, 6)
    wpSummary:SetJustifyH("LEFT")
    wpSummary:SetWordWrap(false)

    watchPlayerBox:SetScript("OnClick", function()
        currentMode = "PLAYERS"
        UpdateTabVisuals()
        RunSearch()
    end)
    watchPlayerBox:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(0.41, 0.80, 0.94, 1)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine("Player Class & Level Radar (Active)", 0.41, 0.80, 0.94)
        for _, entry in ipairs(NS.GetActivePlayerRules and NS.GetActivePlayerRules() or {}) do
            GameTooltip:AddLine(" • " .. (NS.FormatPlayerRule and NS.FormatPlayerRule(entry.rule) or ""), 1, 1, 1)
        end
        if NS.NeedsFriendlyNameplates and NS.NeedsFriendlyNameplates() then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("! Friendly Nameplates are OFF", 1, 0.75, 0.2)
            GameTooltip:AddLine("Press Shift+V or enable in Players tab for hands-free friendly detection.", 1, 0.9, 0.6, true)
        end
        GameTooltip:AddLine("Click to edit combos • Click 'x' to disable", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    watchPlayerBox:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.25, 0.65, 0.85, 0.85)
        GameTooltip:Hide()
    end)

    watchPlayerBox.Refresh = function()
        local active = NS.IsPlayerFilterActive and NS.IsPlayerFilterActive()
        watchScroll:ClearAllPoints()
        watchScroll:SetPoint("TOPLEFT", watchPanel, "TOPLEFT", 6, -30)
        if active then
            watchScroll:SetPoint("BOTTOMRIGHT", watchPanel, "BOTTOMRIGHT", -24, 78)
            local warn = NS.NeedsFriendlyNameplates and NS.NeedsFriendlyNameplates()
            wpTitle:SetText(warn and "|cff22ff77*|r |cff69ccf0Player Radar|r |cffffbb33(! Shift+V)|r" or "|cff22ff77*|r |cff69ccf0Player Radar|r")
            local activeClasses = {}
            for _, entry in ipairs(NS.GetActivePlayerRules and NS.GetActivePlayerRules() or {}) do
                for k, v in pairs(entry.rule and entry.rule.classes or {}) do
                    if v then activeClasses[k] = true end
                end
            end
            local idx = 0
            for _, cls in ipairs(PLAYER_CLASSES) do
                if activeClasses[cls.file] then
                    idx = idx + 1
                    ApplyClassIcon(wpIcons[idx], cls.file)
                    wpIcons[idx]:Show()
                end
            end
            for i = idx + 1, #wpIcons do wpIcons[i]:Hide() end
            wpSummary:SetText("|cffdddddd" .. (NS.GetPlayerFilterSummary and NS.GetPlayerFilterSummary() or "") .. "|r")
            watchPlayerBox:Show()
        else
            watchScroll:SetPoint("BOTTOMRIGHT", watchPanel, "BOTTOMRIGHT", -24, 6)
            watchPlayerBox:Hide()
        end
    end
    watchPlayerBox.Refresh()

    -- Bottom options row 1 (Detection, Alerts & Map — evenly aligned 6-column grid with full hover tooltips)
    local COL_W = 126
    local cbScan = CreateOptionCheckbox(f, "Auto-Scan", "autoScan", function()
        NS.RestartScanner()
        NS.UpdateButtonVisuals()
    end, "Auto-Scan Nearby Mobs", "Checks nearby nameplates, mouseover, and group targets every 0.5s to detect mobs on your Watch List.")
    cbScan:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 42)

    local cbBanner = CreateOptionCheckbox(f, "Alert Popup", "showBanner", function(checked)
        if not checked and NS.HideAlertBanner then NS.HideAlertBanner() end
    end, "On-Screen FOUND Alert Popup", "Shows the green 'FOUND: <Mob>' visual banner near the top-center of your screen when a watched target is spotted. Uncheck to turn this visual off.")
    cbBanner:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 1, 42)

    local cbSound = CreateOptionCheckbox(f, "Alert Sound", "soundAlert", nil,
        "Spotted Sound Chime", "Plays a chime sound once per mob when a watched target or ground object is detected nearby.")
    cbSound:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 2, 42)

    local cbSkull = CreateOptionCheckbox(f, "Skull Mark", "autoSkull", function()
        NS.UpdateSecureButton()
    end, "Auto-Mark Target with Skull", "Automatically puts a Skull raid icon on the mob when you click the Snipe bar or press your Snipe keybind.")
    cbSkull:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 3, 42)

    local cbDead = CreateOptionCheckbox(f, "Skip Dead", "skipDead", function()
        NS.UpdateSecureButton()
    end, "Skip Dead Mobs", "Ignores dead corpses when targeting via the Snipe bar or keybind so it only targets living mobs.")
    cbDead:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 4, 42)

    local cbMapPins = CreateOptionCheckbox(f, "Map Pins", "showMapPins", function()
        if NS.Map and NS.Map.RefreshPins then NS.Map.RefreshPins() end
        if OpenMapAPI and OpenMapAPI.RefreshMenuToggles then pcall(OpenMapAPI.RefreshMenuToggles) end
    end, "World Map & Minimap Pins", "Shows recorded Watch List spawns on the World Map and Minimap. Dungeon floor hints are shown in Spawn Locations.")
    cbMapPins:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 5, 42)

    -- Bottom options row 2 (Party Sharing & Floating UI)
    local cbBell = CreateOptionCheckbox(f, "Party Sync", "partyBell", nil,
        "Sync Alerts to Party (On Ping)", "Silently alerts party/raid members who also have MobSniper installed when YOU click Snipe or press your keybind to ping a watched mob (never fires on passive scan).")
    cbBell:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 16)

    local cbPing = CreateOptionCheckbox(f, "3D Ping", "partyPing", function()
        NS.UpdateSecureButton()
    end, "3D World Ping on Target", "Drops Blizzard's native 3D World Ping onto the mob when you click the Snipe bar or press your Snipe keybind so your group sees its location.")
    cbPing:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 1, 16)

    local cbParty = CreateOptionCheckbox(f, "Party Chat", "partyAnnounce", nil,
        "Announce in Group Chat", "Click Snipe to call out a watched target in group chat. If the game blocks addon chat, press Enter to send the draft. During combat, use /ms announce to open a draft.")
    cbParty:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 2, 16)

    local cbBtn = CreateOptionCheckbox(f, "Snipe Bar", "showButton", function()
        if NS.UpdateButtonVisibility then
            NS.UpdateButtonVisibility()
        end
    end, "Floating Snipe Bar", "Shows or hides the movable floating SNIPE target bar on your screen.")
    cbBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 3, 16)

    local cbSide = CreateOptionCheckbox(f, "3D/Map Side", "showSidePanel", function(checked)
        if mapToggleBtn then mapToggleBtn:SetSelected(checked) end
        if checked then
            ShowWatchListMap()
        elseif previewCard then
            previewCard:Hide()
        end
    end, "3D Model & Spawn Map Side Panel", "Shows or hides the docked side panel with the interactive 3D creature preview and zoomable zone spawn map.")
    cbSide:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16 + COL_W * 4, 16)

    f:SetScript("OnShow", function(self)
        if self.statusText and NS.DB then
            self.statusText:SetText(NS.DB.HasQuestie() and "|cff44ff44Questie DB Active|r" or "|cffffaa00Quest Log + Manual Mode|r")
        end
        NS.RefreshWatchListUI()
        RunSearch()
        if MobSniperDB.showSidePanel then
            ShowWatchListMap()
        elseif previewCard then
            previewCard:Hide()
        end
    end)
    mapToggleBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("3D Model & Spawn Map Side Panel", 0.15, 0.95, 0.45)
        GameTooltip:AddLine("Shows or hides the docked side panel with the interactive 3D mob viewer and zoomable spawn map.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    mapToggleBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)

    f:SetScript("OnHide", function()
        if previewCard then previewCard:Hide() end
    end)
    f:Hide()
    mainFrame = f
end

--------------------------------------------------------------------------------
-- Target actions and native quest menus
--------------------------------------------------------------------------------
local function CreateCopyFrame()
    local c = CreateFrame("Frame", "MobSniperCopyFrame", UIParent, "BackdropTemplate")
    c:SetSize(330, 88)
    c:SetPoint("CENTER", UIParent, "CENTER", 0, 110)
    c:SetFrameStrata("DIALOG")
    c:SetToplevel(true)
    SetFlatBackdrop(c, BG_MAIN, BORDER_SOFT)
    c:SetMovable(true)
    c:EnableMouse(true)
    c:RegisterForDrag("LeftButton")
    c:SetScript("OnDragStart", c.StartMoving)
    c:SetScript("OnDragStop", c.StopMovingOrSizing)
    table.insert(UISpecialFrames, "MobSniperCopyFrame")

    local accent = c:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", c, "TOPRIGHT", -1, -1)
    local ar, ag, ab = GetAccentColor()
    accent:SetColorTexture(ar, ag, ab, 1)

    local title = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -10)
    title:SetText("|cff00ff88Copy Name|r |cffaaaaaa(Press Ctrl+C, then Esc)|r")

    local close = CreateFlatButton(c, 20, 20, "x")
    close:SetPoint("TOPRIGHT", c, "TOPRIGHT", -8, -7)
    close:SetScript("OnClick", function() c:Hide() end)

    local boxWrap = CreateFrame("Frame", nil, c, "BackdropTemplate")
    boxWrap:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -34)
    boxWrap:SetSize(306, 29)
    SetFlatBackdrop(boxWrap, BG_INPUT, BORDER_SOFT)

    local eb = CreateFrame("EditBox", "MobSniperCopyEditBox", boxWrap)
    eb:SetPoint("TOPLEFT", boxWrap, "TOPLEFT", 8, 0)
    eb:SetPoint("BOTTOMRIGHT", boxWrap, "BOTTOMRIGHT", -8, 0)
    eb:SetFontObject("GameFontHighlight")
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() c:Hide() end)
    eb:SetScript("OnEnterPressed", function() c:Hide() end)
    c.editBox = eb

    local watchBtn = CreateFlatButton(c, 154, 22, "Add to Watch List")
    watchBtn:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -12, 9)
    watchBtn:SetScript("OnClick", function()
        local name = c.targetName
        c:Hide()
        if name then NS.ToggleMob(name) end
    end)
    c.watchBtn = watchBtn

    local fxBtn = CreateFlatButton(c, 144, 22, "|cffff9933Effects / Warn|r")
    fxBtn:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 12, 9)
    fxBtn:SetScript("OnClick", function()
        local name = c.targetName
        c:Hide()
        if name and NS.OpenMobEffectEditor then NS.OpenMobEffectEditor(name) end
    end)
    c.fxBtn = fxBtn

    c:SetScript("OnHide", function(self) self.targetName = nil end)

    c:Hide()
    copyFrame = c
end

local function ShowCopyName(name, showWatchAction)
    if not copyFrame then return end
    copyFrame:SetHeight(showWatchAction and 104 or 78)
    copyFrame.targetName = showWatchAction and name or nil
    copyFrame.watchBtn:SetShown(showWatchAction)
    if copyFrame.fxBtn then copyFrame.fxBtn:SetShown(showWatchAction) end
    if showWatchAction then
        copyFrame.watchBtn:SetText(NS.IsWatchedMob(name) and "Remove from Watch List" or "Add to Watch List")
    end
    copyFrame.editBox:SetText(name)
    copyFrame:Show()
    copyFrame.editBox:SetFocus()
    copyFrame.editBox:HighlightText()
end

--------------------------------------------------------------------------------
-- Mob Debuff / Skill Effect Editor & Party Warning Popup
--------------------------------------------------------------------------------
local function CreateEffectEditorFrame()
    local f = CreateFrame("Frame", "MobSniperEffectEditor", UIParent, "BackdropTemplate")
    f:SetSize(382, 404)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    SetFlatBackdrop(f, BG_MAIN, BORDER_SOFT)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    table.insert(UISpecialFrames, "MobSniperEffectEditor")

    local accent = f:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    accent:SetColorTexture(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("|cffff9933Mob Effects & Party Warning|r")

    local closeBtn = CreateFlatButton(f, 20, 20, "x")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local mobWrap = CreateFrame("Frame", nil, f, "BackdropTemplate")
    mobWrap:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -34)
    mobWrap:SetSize(354, 24)
    SetFlatBackdrop(mobWrap, BG_INPUT, BORDER_SOFT)

    local mobBox = CreateFrame("EditBox", "MobSniperEffectMobBox", mobWrap)
    mobBox:SetPoint("TOPLEFT", mobWrap, "TOPLEFT", 7, 0)
    mobBox:SetPoint("BOTTOMRIGHT", mobWrap, "BOTTOMRIGHT", -7, 0)
    mobBox:SetFontObject("GameFontHighlight")
    mobBox:SetAutoFocus(false)
    mobBox:SetMaxLetters(80)
    mobBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    mobBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.mobBox = mobBox

    local mobPlaceholder = mobBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    mobPlaceholder:SetPoint("LEFT", mobBox, "LEFT", 2, 0)
    mobPlaceholder:SetText("Type mob name (e.g. Diseased Ghoul)...")
    mobBox:SetScript("OnTextChanged", function(self)
        local txt = (self:GetText() or ""):match("^%s*(.-)%s*$")
        f._mobName = (txt ~= "") and txt or nil
        if txt == "" then mobPlaceholder:Show() else mobPlaceholder:Hide() end
    end)

    local fxHeader = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fxHeader:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -64)
    fxHeader:SetText("Select debuffs / dangerous skills this mob casts:")

    f._selectedEffects = {}
    f._selectedMark = nil
    f._presetBtns = {}

    local presets = NS.MOB_EFFECT_PRESETS or {}
    local cols = 3
    local btnW, btnH = 114, 21
    local gapX, gapY = 6, 4
    local startY = -80

    local function RefreshPresetVisuals()
        for _, entry in ipairs(f._presetBtns) do
            local on = f._selectedEffects[entry.lower] == true
            entry.btn:SetSelected(on)
            entry.btn:SetText(on and (entry.preset.hex .. entry.preset.label .. "|r") or ("|cffcccccc" .. entry.preset.label .. "|r"))
        end
    end

    for idx, preset in ipairs(presets) do
        local col = (idx - 1) % cols
        local row = math.floor((idx - 1) / cols)
        local b = CreateFlatButton(f, btnW, btnH, preset.label)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + col * (btnW + gapX), startY - row * (btnH + gapY))
        local low = string.lower(preset.label)
        b:SetScript("OnClick", function()
            if f._selectedEffects[low] then
                f._selectedEffects[low] = nil
            else
                f._selectedEffects[low] = true
            end
            RefreshPresetVisuals()
        end)
        f._presetBtns[#f._presetBtns + 1] = { btn = b, preset = preset, lower = low }
    end

    local gridRows = math.ceil(#presets / cols)
    local noteLabelY = startY - gridRows * (btnH + gapY) - 8

    local noteLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    noteLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, noteLabelY)
    noteLabel:SetText("Custom effect / callout note (optional):")

    local noteWrap = CreateFrame("Frame", nil, f, "BackdropTemplate")
    noteWrap:SetPoint("TOPLEFT", f, "TOPLEFT", 14, noteLabelY - 15)
    noteWrap:SetSize(354, 24)
    SetFlatBackdrop(noteWrap, BG_INPUT, BORDER_SOFT)

    local noteBox = CreateFrame("EditBox", "MobSniperEffectNoteBox", noteWrap)
    noteBox:SetPoint("TOPLEFT", noteWrap, "TOPLEFT", 7, 0)
    noteBox:SetPoint("BOTTOMRIGHT", noteWrap, "BOTTOMRIGHT", -7, 0)
    noteBox:SetFontObject("GameFontHighlightSmall")
    noteBox:SetAutoFocus(false)
    noteBox:SetMaxLetters(90)
    noteBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    noteBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.noteBox = noteBox

    local notePlaceholder = noteBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    notePlaceholder:SetPoint("LEFT", noteBox, "LEFT", 2, 0)
    notePlaceholder:SetText("e.g. Nature Lock, Kick Heal, AoE Silence...")
    noteBox:SetScript("OnTextChanged", function(self)
        if (self:GetText() or "") == "" then notePlaceholder:Show() else notePlaceholder:Hide() end
    end)

    local markY = noteLabelY - 48
    local markLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    markLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, markY)
    markLabel:SetText("Raid Mark:")

    f._markBtns = {}
    local function RefreshMarkVisuals()
        if f._autoMarkBtn then
            f._autoMarkBtn:SetSelected(f._selectedMark == nil)
        end
        for mIdx, mb in ipairs(f._markBtns) do
            mb:SetSelected(f._selectedMark == mIdx)
        end
    end

    local autoMarkBtn = CreateFlatButton(f, 44, 22, "Auto")
    autoMarkBtn:SetPoint("LEFT", markLabel, "RIGHT", 8, 0)
    autoMarkBtn:SetScript("OnClick", function()
        f._selectedMark = nil
        RefreshMarkVisuals()
    end)
    autoMarkBtn:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Default Raid Mark (Skull)", 1, 0.85, 0.3)
        GameTooltip:AddLine("Uses your default Skull Mark setting when sniping this mob.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    autoMarkBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f._autoMarkBtn = autoMarkBtn

    for mIdx = 1, 8 do
        local mb = CreateFlatButton(f, 24, 22, "")
        mb:SetPoint("LEFT", autoMarkBtn, "RIGHT", 4 + (mIdx - 1) * 28, 0)
        local tex = mb:CreateTexture(nil, "OVERLAY")
        tex:SetSize(15, 15)
        tex:SetPoint("CENTER", 0, 0)
        tex:SetTexture(GetRaidMarkTexture(mIdx))
        mb:SetScript("OnClick", function()
            if f._selectedMark == mIdx then
                f._selectedMark = nil
            else
                f._selectedMark = mIdx
            end
            RefreshMarkVisuals()
        end)
        mb:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Mark with " .. (RAID_MARK_NAMES[mIdx] or ("Icon " .. mIdx)), 1, 0.85, 0.3)
            GameTooltip:Show()
        end)
        mb:HookScript("OnLeave", function() GameTooltip:Hide() end)
        f._markBtns[mIdx] = mb
    end

    local scopeLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    scopeLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, markY - 26)
    scopeLabel:SetText("Apply to:")

    local mobsCB = CreateFlatCheckbox(f, 16)
    mobsCB:SetPoint("LEFT", scopeLabel, "RIGHT", 10, 0)
    local mobsCBLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mobsCBLabel:SetPoint("LEFT", mobsCB, "RIGHT", 5, 0)
    mobsCBLabel:SetText("Mobs (NPCs)")
    f.mobsCB = mobsCB

    local playersCB = CreateFlatCheckbox(f, 16)
    playersCB:SetPoint("LEFT", mobsCBLabel, "RIGHT", 18, 0)
    local playersCBLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    playersCBLabel:SetPoint("LEFT", playersCB, "RIGHT", 5, 0)
    playersCBLabel:SetText("Players")
    f.playersCB = playersCB

    local watchCB = CreateFlatCheckbox(f, 16)
    watchCB:SetPoint("TOPLEFT", f, "TOPLEFT", 14, markY - 48)
    local watchCBLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    watchCBLabel:SetPoint("LEFT", watchCB, "RIGHT", 6, 0)
    watchCBLabel:SetText("Keep on Watch List (auto-scan & alert when spotted)")
    f.watchCB = watchCB

    local function CommitEditor()
        local name = (f.mobBox and f.mobBox:GetText() or f._mobName or ""):match("^%s*(.-)%s*$")
        if not name or name == "" then
            NS.Print("Type a mob name first.")
            if f.mobBox then f.mobBox:SetFocus() end
            return nil
        end
        f._mobName = name
        local list = {}
        for _, entry in ipairs(f._presetBtns) do
            if f._selectedEffects[entry.lower] then
                list[#list + 1] = entry.preset.label
            end
        end
        for _, extra in ipairs(f._extraEffects or {}) do
            list[#list + 1] = extra
        end
        local noteTxt = (f.noteBox:GetText() or ""):match("^%s*(.-)%s*$")
        local forMobs = f.mobsCB:GetChecked() and true or false
        local forPlayers = f.playersCB:GetChecked() and true or false
        if not forMobs and not forPlayers then
            forMobs = true
            f.mobsCB:SetChecked(true)
        end
        if NS.SetMobEffects then
            NS.SetMobEffects(name, list, f._selectedMark, noteTxt, false, forMobs, forPlayers)
        end
        if f.watchCB:GetChecked() and not NS.IsWatchedMob(name) then
            NS.AddMob(name, true)
        end
        return name
    end

    local clearBtn = CreateFlatButton(f, 64, 24, "Clear")
    clearBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
    clearBtn:SetScript("OnClick", function()
        if f._mobName and NS.ClearMobEffects then
            NS.ClearMobEffects(f._mobName, false)
        end
        wipe(f._selectedEffects)
        f._extraEffects = {}
        f._selectedMark = nil
        f.noteBox:SetText("")
        RefreshPresetVisuals()
        RefreshMarkVisuals()
    end)

    local warnBtn = CreateFlatButton(f, 144, 24, "|cffff9933Save & Warn Party|r")
    warnBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    warnBtn:SetScript("OnClick", function()
        local name = CommitEditor()
        f:Hide()
        if name and NS.AnnounceMobEffects then
            NS.AnnounceMobEffects(name)
        end
    end)

    local saveBtn = CreateFlatButton(f, 76, 24, "Save")
    saveBtn:SetPoint("RIGHT", warnBtn, "LEFT", -6, 0)
    saveBtn:SetScript("OnClick", function()
        CommitEditor()
        f:Hide()
    end)

    f._refreshVisuals = function()
        RefreshPresetVisuals()
        RefreshMarkVisuals()
    end

    f:Hide()
    effectEditorFrame = f
end

--------------------------------------------------------------------------------
-- Effect Radar Popup (Auto-Scan Nearby Mobs by Debuff / Skill — No Typing!)
--------------------------------------------------------------------------------
local function CreateEffectRadarFrame()
    local f = CreateFrame("Frame", "MobSniperEffectRadar", UIParent, "BackdropTemplate")
    f:SetSize(392, 376)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 50)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    SetFlatBackdrop(f, BG_MAIN, BORDER_SOFT)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    table.insert(UISpecialFrames, "MobSniperEffectRadar")

    local accent = f:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", f, "TOPRIGHT", -1, -1)
    accent:SetColorTexture(WARN_AMBER[1], WARN_AMBER[2], WARN_AMBER[3], 1)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("|cffff9933Effect Radar|r |cff888888• Auto-Scan Nearby Mobs|r")

    local closeTop = CreateFlatButton(f, 20, 20, "x")
    closeTop:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
    closeTop:SetScript("OnClick", function() f:Hide() end)

    local enableCB = CreateFlatCheckbox(f, 16)
    enableCB:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -34)
    local enableLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    enableLabel:SetPoint("LEFT", enableCB, "RIGHT", 6, 0)
    enableLabel:SetText("|cff22ff77Enable Effect Radar|r")
    f.enableCB = enableCB

    local mobsCB = CreateFlatCheckbox(f, 16)
    mobsCB:SetPoint("LEFT", enableLabel, "RIGHT", 18, 0)
    local mobsLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    mobsLabel:SetPoint("LEFT", mobsCB, "RIGHT", 5, 0)
    mobsLabel:SetText("Mobs")
    f.mobsCB = mobsCB

    local playersCB = CreateFlatCheckbox(f, 16)
    playersCB:SetPoint("LEFT", mobsLabel, "RIGHT", 14, 0)
    local playersLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    playersLabel:SetPoint("LEFT", playersCB, "RIGHT", 5, 0)
    playersLabel:SetText("Players")
    f.playersCB = playersCB

    local fxHeader = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    fxHeader:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -58)
    fxHeader:SetText("Auto-detect & warn on nearby mobs that cast:")

    f._presetBtns = {}
    local presets = NS.MOB_EFFECT_PRESETS or {}
    local cols = 3
    local btnW, btnH = 118, 21
    local gapX, gapY = 5, 4
    local startY = -74

    local function RefreshRadarUI()
        local er = NS.GetEffectRadar and NS.GetEffectRadar()
        if not er then return end
        f.enableCB:SetChecked(er.enabled == true)
        f.mobsCB:SetChecked(er.applyMobs ~= false)
        f.playersCB:SetChecked(er.applyPlayers == true)
        f.autoLearnCB:SetChecked(er.autoLearn ~= false)
        for _, entry in ipairs(f._presetBtns) do
            local on = er.effects and er.effects[entry.lower] == true
            entry.btn:SetSelected(on)
            entry.btn:SetText(on and (entry.preset.hex .. entry.preset.label .. "|r") or ("|cffcccccc" .. entry.preset.label .. "|r"))
        end
        for mIdx, mb in ipairs(f._markBtns) do
            mb:SetSelected((er.raidMark or 8) == mIdx)
        end
    end

    enableCB:SetScript("OnClick", function(self)
        local er = NS.GetEffectRadar and NS.GetEffectRadar()
        if not er then return end
        er.enabled = not er.enabled
        RefreshRadarUI()
        if NS.NotifyEffectRadarChanged then NS.NotifyEffectRadarChanged() end
    end)

    mobsCB:SetScript("OnClick", function()
        local er = NS.GetEffectRadar and NS.GetEffectRadar()
        if not er then return end
        er.applyMobs = not (er.applyMobs ~= false)
        if not er.applyMobs and not er.applyPlayers then er.applyMobs = true end
        RefreshRadarUI()
        if NS.NotifyEffectRadarChanged then NS.NotifyEffectRadarChanged() end
    end)

    playersCB:SetScript("OnClick", function()
        local er = NS.GetEffectRadar and NS.GetEffectRadar()
        if not er then return end
        er.applyPlayers = not (er.applyPlayers == true)
        if not er.applyMobs and not er.applyPlayers then er.applyMobs = true end
        RefreshRadarUI()
        if NS.NotifyEffectRadarChanged then NS.NotifyEffectRadarChanged() end
    end)

    for idx, preset in ipairs(presets) do
        local col = (idx - 1) % cols
        local row = math.floor((idx - 1) / cols)
        local b = CreateFlatButton(f, btnW, btnH, preset.label)
        b:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + col * (btnW + gapX), startY - row * (btnH + gapY))
        local low = string.lower(preset.label)
        b:SetScript("OnClick", function()
            local er = NS.GetEffectRadar and NS.GetEffectRadar()
            if not er then return end
            if type(er.effects) ~= "table" then er.effects = {} end
            if er.effects[low] then
                er.effects[low] = nil
            else
                er.effects[low] = true
                er.enabled = true
            end
            RefreshRadarUI()
            if NS.NotifyEffectRadarChanged then NS.NotifyEffectRadarChanged() end
        end)
        f._presetBtns[#f._presetBtns + 1] = { btn = b, preset = preset, lower = low }
    end

    local markY = -240
    local markLabel = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    markLabel:SetPoint("TOPLEFT", f, "TOPLEFT", 14, markY)
    markLabel:SetText("Raid Mark:")

    f._markBtns = {}
    for mIdx = 1, 8 do
        local mb = CreateFlatButton(f, 24, 22, "")
        mb:SetPoint("LEFT", markLabel, "RIGHT", 10 + (mIdx - 1) * 28, 0)
        local tex = mb:CreateTexture(nil, "OVERLAY")
        tex:SetSize(15, 15)
        tex:SetPoint("CENTER", 0, 0)
        tex:SetTexture(GetRaidMarkTexture(mIdx))
        mb:SetScript("OnClick", function()
            local er = NS.GetEffectRadar and NS.GetEffectRadar()
            if not er then return end
            er.raidMark = mIdx
            RefreshRadarUI()
            if NS.NotifyEffectRadarChanged then NS.NotifyEffectRadarChanged() end
        end)
        mb:HookScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine("Mark radar threats with " .. (RAID_MARK_NAMES[mIdx] or ("Icon " .. mIdx)), 1, 0.85, 0.3)
            GameTooltip:Show()
        end)
        mb:HookScript("OnLeave", function() GameTooltip:Hide() end)
        f._markBtns[mIdx] = mb
    end

    local autoLearnCB = CreateFlatCheckbox(f, 16)
    autoLearnCB:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -270)
    local autoLearnLabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    autoLearnLabel:SetPoint("LEFT", autoLearnCB, "RIGHT", 6, 0)
    autoLearnLabel:SetText("Auto-learn mob skills when they cast (custom mobs too)")
    autoLearnCB:SetScript("OnClick", function()
        local er = NS.GetEffectRadar and NS.GetEffectRadar()
        if not er then return end
        er.autoLearn = not (er.autoLearn ~= false)
        RefreshRadarUI()
    end)
    f.autoLearnCB = autoLearnCB

    local infoTxt = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    infoTxt:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -296)
    infoTxt:SetPoint("RIGHT", f, "RIGHT", -14, 0)
    infoTxt:SetJustifyH("LEFT")
    infoTxt:SetText("When a matching mob enters range: amber WARNING alert + SNIPE bar. Click SNIPE (or keybind) to mark, ping & warn party!")

    local customBtn = CreateFlatButton(f, 134, 24, "Tag Specific Mob...")
    customBtn:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 12)
    customBtn:SetScript("OnClick", function()
        f:Hide()
        local tName = NS.GetBestUnitName and NS.GetBestUnitName("target") or ""
        if NS.OpenMobEffectEditor then NS.OpenMobEffectEditor(tName) end
    end)

    local closeBtn = CreateFlatButton(f, 64, 24, "Close")
    closeBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 12)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local clearBtn = CreateFlatButton(f, 72, 24, "Clear All")
    clearBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    clearBtn:SetScript("OnClick", function()
        local er = NS.GetEffectRadar and NS.GetEffectRadar()
        if not er then return end
        wipe(er.effects)
        er.enabled = false
        RefreshRadarUI()
        if NS.NotifyEffectRadarChanged then NS.NotifyEffectRadarChanged() end
    end)

    f.Refresh = RefreshRadarUI
    f:Hide()
    effectRadarFrame = f
end

function NS.OpenEffectRadar()
    if not effectRadarFrame then return end
    if effectRadarFrame.Refresh then effectRadarFrame.Refresh() end
    effectRadarFrame:Show()
end

function NS.OpenMobEffectEditor(mobName, defaultForPlayer)
    if not effectEditorFrame then return end
    mobName = (type(mobName) == "string") and mobName:match("^%s*(.-)%s*$") or ""

    local f = effectEditorFrame
    f._mobName = (mobName ~= "") and mobName or nil
    if f.mobBox then
        f.mobBox:SetText(mobName)
    end

    wipe(f._selectedEffects)
    f._extraEffects = {}
    local presetLookup = {}
    for _, entry in ipairs(f._presetBtns) do
        presetLookup[entry.lower] = true
    end

    local info = (mobName ~= "" and NS.GetMobEffectInfo) and NS.GetMobEffectInfo(mobName) or nil
    if info and type(info.effects) == "table" then
        for _, label in ipairs(info.effects) do
            if type(label) == "string" and label ~= "" then
                local low = string.lower(label)
                if presetLookup[low] then
                    f._selectedEffects[low] = true
                else
                    f._extraEffects[#f._extraEffects + 1] = label
                end
            end
        end
    end
    f._selectedMark = (info and type(info.raidMark) == "number") and info.raidMark or nil
    f.noteBox:SetText((info and info.note) or "")
    if info then
        f.mobsCB:SetChecked(info.applyMobs ~= false)
        f.playersCB:SetChecked(info.applyPlayers == true)
    elseif defaultForPlayer then
        f.mobsCB:SetChecked(false)
        f.playersCB:SetChecked(true)
    else
        f.mobsCB:SetChecked(true)
        f.playersCB:SetChecked(false)
    end
    f.watchCB:SetChecked(true)
    f._refreshVisuals()
    f:Show()
    if mobName == "" and f.mobBox then
        f.mobBox:SetFocus()
    end
end

function NS.OpenTargetActions()
    local name = NS.GetBestUnitName("target")
    if not name then
        NS.Print("Select a target with a name available to addons.")
        return
    end
    ShowCopyName(name, true)
end

local function IsSecretVal(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

local function CanAccessTable(t)
    if type(t) ~= "table" or IsSecretVal(t) then return false end
    if issecrettable and issecrettable(t) then return false end
    if canaccesstable and not canaccesstable(t) then return false end
    return true
end

local function IsGamepadUIEnabled()
    return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() and true or false
end

-- Never mutate Blizzard unit context menus inside combat, Gamepad UI, instances, or
-- active addon-restriction states: Blizzard menus with secret title text (such as enemy
-- NPCs in dungeons) crash LayoutFrame:Layout -> GetUnscaledFrameRect on secret frameLeft
-- if tainted by injected menu descriptions.
local MENU_RESTRICTION_KINDS = { "Combat", "Encounter", "ChallengeMode", "PvPMatch", "Map" }
local function IsRestrictedUnitMenuContext()
    if InCombatLockdown and InCombatLockdown() then return true end
    if IsGamepadUIEnabled() then return true end
    if IsInInstance then
        local okI, inInstance, instanceType = pcall(IsInInstance)
        if not okI or IsSecretVal(inInstance) or IsSecretVal(instanceType) then
            return true
        end
        if inInstance and instanceType ~= "none" and instanceType ~= "neighborhood" and instanceType ~= "interior" then
            return true
        end
    end
    local restrictedActions = C_RestrictedActions
    local restrictionTypes = Enum and Enum.AddOnRestrictionType
    if restrictedActions and restrictionTypes then
        local inactiveState = (Enum.AddOnRestrictionState and Enum.AddOnRestrictionState.Inactive) or 0
        for _, kind in ipairs(MENU_RESTRICTION_KINDS) do
            local rType = restrictionTypes[kind]
            if rType ~= nil then
                if restrictedActions.IsAddOnRestrictionActive then
                    local okA, active = pcall(restrictedActions.IsAddOnRestrictionActive, rType)
                    if not okA or IsSecretVal(active) or active == true then
                        return true
                    end
                elseif restrictedActions.GetAddOnRestrictionState then
                    local okS, state = pcall(restrictedActions.GetAddOnRestrictionState, rType)
                    if not okS or IsSecretVal(state) or state ~= inactiveState then
                        return true
                    end
                end
            end
        end
    end
    return false
end

local function SafeMenuString(v)
    if IsSecretVal(v) then return nil end
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

local function HasSecretContextData(contextData)
    if contextData == nil then return false end
    if not CanAccessTable(contextData) then return true end
    if IsSecretVal(contextData.unit)
        or IsSecretVal(contextData.name)
        or IsSecretVal(contextData.server)
        or IsSecretVal(contextData.surname)
        or IsSecretVal(contextData.guid) then
        return true
    end
    return false
end

local function ResolveContextUnit(ownerRegion, contextData, tag)
    if contextData and CanAccessTable(contextData) then
        local ctxUnit = SafeMenuString(contextData.unit)
        if ctxUnit then return ctxUnit end
    end
    if ownerRegion and not IsSecretVal(ownerRegion) then
        local okU, ownerUnit = pcall(function()
            if ownerRegion.IsForbidden and ownerRegion:IsForbidden() then return nil end
            if ownerRegion.unit ~= nil then return ownerRegion.unit end
            if ownerRegion.GetUnit then return ownerRegion:GetUnit() end
            if ownerRegion.GetAttribute then return ownerRegion:GetAttribute("unit") end
            return nil
        end)
        if okU then
            local safeUnit = SafeMenuString(ownerUnit)
            if safeUnit then return safeUnit end
        end
    end
    if tag == "MENU_UNIT_TARGET"
        or tag == "MENU_UNIT_ENEMY_NPC"
        or tag == "MENU_UNIT_NEUTRAL_NPC"
        or tag == "MENU_UNIT_FRIENDLY_NPC"
        or tag == "MENU_UNIT_NPC"
        or tag == "MENU_UNIT_TARGET_NPC" then
        return "target"
    elseif tag == "MENU_UNIT_FOCUS" then
        return "focus"
    end
    return nil
end

local function HasSecretUnitInfo(unit)
    if not unit then return false end
    if NS.IsUnitIdentitySecret and NS.IsUnitIdentitySecret(unit) then
        return true
    end
    if UnitExists then
        local okE, exists = pcall(UnitExists, unit)
        if not okE or IsSecretVal(exists) then return true end
        if not exists then return false end
    end
    if UnitName then
        local okN, rawName, rawSecond = pcall(UnitName, unit)
        if not okN or IsSecretVal(rawName) or IsSecretVal(rawSecond) then return true end
    end
    if UnitGUID then
        local okG, guid = pcall(UnitGUID, unit)
        if not okG or IsSecretVal(guid) then return true end
    end
    if UnitIsPlayer then
        local okP, isPlayer = pcall(UnitIsPlayer, unit)
        if not okP or IsSecretVal(isPlayer) then return true end
    end
    return false
end

local function ExtractContextName(ownerRegion, contextData, tag)
    if HasSecretContextData(contextData) then return nil end

    local unit = ResolveContextUnit(ownerRegion, contextData, tag)
    if unit then
        if HasSecretUnitInfo(unit) then return nil end
        if NS.SafeUnitExists and NS.SafeUnitExists(unit) and NS.GetBestUnitName then
            local best = SafeMenuString(NS.GetBestUnitName(unit))
            if best then return best end
        end
    end

    if contextData and CanAccessTable(contextData) then
        local ctxName = SafeMenuString(contextData.name)
        if ctxName then
            local ctxSurname = SafeMenuString(contextData.surname)
            if ctxSurname and not string.find(ctxName, " ", 1, true) then
                return ctxName .. " " .. ctxSurname
            end
            return ctxName
        end
    end
    return nil
end

function NS.OpenForQuest(questID, questTitle)
    if not mainFrame then return end
    local title = SafeMenuString(questTitle)
    if (not title or title == "") and questID and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local okT, rawTitle = pcall(C_QuestLog.GetTitleForQuestID, questID)
        if okT then title = SafeMenuString(rawTitle) end
    end
    currentMode = "ACTIVE"
    UpdateTabVisuals()
    mainFrame:Show()
    if searchBox then
        searchBox:SetText(title or "")
    end
    RunSearch()
    -- Auto-expand the matching quest row so the user can check/uncheck mobs immediately
    for _, item in ipairs(currentResults) do
        if (questID and item.questID == questID) or (title and item.title and string.find(string.lower(item.title), string.lower(title), 1, true)) then
            local rowKey = (item.kind or "") .. ":" .. (item.title or "")
            expandedKeys[rowKey] = true
            if item.area then collapsedQuestAreas[item.area] = nil end
            break
        end
    end
    RenderResults()
end

local function ExtractQuestFromContext(ownerRegion, contextData)
    local questID = nil
    local title = nil
    if contextData and CanAccessTable(contextData) then
        local rawID = contextData.questID or contextData.id
        if not IsSecretVal(rawID) and type(rawID) == "number" and rawID > 0 then
            questID = rawID
        end
        title = SafeMenuString(contextData.title)
    end
    if not questID and ownerRegion and not IsSecretVal(ownerRegion) then
        local okID, rawID = pcall(function()
            if ownerRegion.IsForbidden and ownerRegion:IsForbidden() then return nil end
            return ownerRegion.questID or ownerRegion.id
        end)
        if okID and not IsSecretVal(rawID) and type(rawID) == "number" and rawID > 0 then
            questID = rawID
        end
    end
    if not title and questID and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local okT, qTitle = pcall(C_QuestLog.GetTitleForQuestID, questID)
        if okT then title = SafeMenuString(qTitle) end
    end
    return questID, title
end

local function HookQuestieTrackerMenu()
    if not QuestieLoader or not QuestieLoader.ImportModule then return end
    local ok, TrackerMenu = pcall(QuestieLoader.ImportModule, QuestieLoader, "TrackerMenu")
    if not ok or not TrackerMenu or type(TrackerMenu.GetMenuForQuest) ~= "function" then return end
    if TrackerMenu._mobSniperHooked then return end
    TrackerMenu._mobSniperHooked = true

    local origGetMenu = TrackerMenu.GetMenuForQuest
    TrackerMenu.GetMenuForQuest = function(self, quest, ...)
        local menu = origGetMenu(self, quest, ...)
        if type(menu) == "table" and quest then
            local qID = quest.Id or quest.questID
            local qName = quest.name or quest.title
            menu[#menu + 1] = { text = "|cff00ff88Open in MobSniper|r", func = function()
                NS.OpenForQuest(qID, qName)
            end }
            if qID and NS.DB then
                menu[#menu + 1] = { text = "|cff00ff88Add Quest Mobs to Pool|r", func = function()
                    local mobs = NS.DB.GetMobsForQuestID(qID, true)
                    if mobs and #mobs > 0 then
                        local added = NS.AddMobs(mobs, false, nil, { questID = qID, questTitle = qName })
                        NS.Print("Added " .. added .. " mob(s) to target pool from |cffffd100" .. (qName or "Quest") .. "|r.")
                    else
                        NS.OpenForQuest(qID, qName)
                    end
                end }
                menu[#menu + 1] = { text = "|cff00ff88Set as Target Pool|r", func = function()
                    local mobs = NS.DB.GetMobsForQuestID(qID, true)
                    if mobs and #mobs > 0 then
                        local added = NS.AddMobs(mobs, true, nil, { questID = qID, questTitle = qName })
                        NS.Print("Set target pool to " .. added .. " mob(s) for |cffffd100" .. (qName or "Quest") .. "|r.")
                    else
                        NS.OpenForQuest(qID, qName)
                    end
                end }
            end
        end
        return menu
    end
end

local function HookEllesmereQuestMenu()
    if not EllesmereUI or type(EllesmereUI.ShowContextMenu) ~= "function" then return end
    if EllesmereUI._mobSniperContextHooked then return end
    EllesmereUI._mobSniperContextHooked = true

    local origShow = EllesmereUI.ShowContextMenu
    EllesmereUI.ShowContextMenu = function(owner, items, opts, ...)
        if owner and owner.kind == "quest" and owner.id and type(items) == "table" then
            local qID = owner.id
            local qTitle = (C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(qID))
                or (items[1] and items[1].text) or "Quest"
            items[#items + 1] = "---"
            items[#items + 1] = {
                text = "|cff00ff88Open in MobSniper|r",
                noLoc = true,
                onClick = function()
                    NS.OpenForQuest(qID, qTitle)
                end,
            }
            if NS.DB then
                items[#items + 1] = {
                    text = "|cff00ff88Add Quest Mobs to Pool|r",
                    noLoc = true,
                    onClick = function()
                        local mobs = NS.DB.GetMobsForQuestID(qID, true)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, false, nil, { questID = qID, questTitle = qTitle })
                            NS.Print("Added " .. added .. " mob(s) to target pool from |cffffd100" .. qTitle .. "|r.")
                        else
                            NS.OpenForQuest(qID, qTitle)
                        end
                    end,
                }
                items[#items + 1] = {
                    text = "|cff00ff88Set as Target Pool|r",
                    noLoc = true,
                    onClick = function()
                        local mobs = NS.DB.GetMobsForQuestID(qID, true)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, true, nil, { questID = qID, questTitle = qTitle })
                            NS.Print("Set target pool to " .. added .. " mob(s) for |cffffd100" .. qTitle .. "|r.")
                        else
                            NS.OpenForQuest(qID, qTitle)
                        end
                    end,
                }
            end
        end
        return origShow(owner, items, opts, ...)
    end
end

local modifiedMenuRoots = setmetatable({}, { __mode = "k" })

local function RegisterLegacyUnitMenus()
    local menuTags = {
        "MENU_UNIT_TARGET",
        "MENU_UNIT_ENEMY_NPC",
        "MENU_UNIT_NEUTRAL_NPC",
        "MENU_UNIT_FRIENDLY_NPC",
        "MENU_UNIT_NPC",
        "MENU_UNIT_TARGET_NPC",
        "MENU_UNIT_OTHER",
        "MENU_UNIT_ENEMY_PLAYER",
        "MENU_UNIT_PLAYER",
        "MENU_UNIT_PARTY",
        "MENU_UNIT_RAID",
        "MENU_UNIT_RAID_PLAYER",
        "MENU_UNIT_FOCUS",
        "MENU_UNIT_FRIEND",
    }

    local seenTags = {}
    local function RegisterUnitTag(tag)
        if type(tag) ~= "string" or tag == "" or seenTags[tag] then return end
        seenTags[tag] = true
        Menu.ModifyMenu(tag, function(ownerRegion, rootDescription, contextData)
            if IsRestrictedUnitMenuContext() then return end
            if not rootDescription or IsSecretVal(rootDescription) or (issecrettable and issecrettable(rootDescription)) or modifiedMenuRoots[rootDescription] then return end

            local ok, name = pcall(ExtractContextName, ownerRegion, contextData, tag)
            if not ok or not name then return end

            modifiedMenuRoots[rootDescription] = true
            rootDescription:CreateDivider()
            rootDescription:CreateTitle("MobSniper")
            rootDescription:CreateButton("Copy Name", function()
                ShowCopyName(name, false)
            end)
            local label = NS.IsWatchedMob(name) and "Remove from MobSniper" or "Add to MobSniper"
            rootDescription:CreateButton(label, function()
                NS.ToggleMob(name)
            end)
            local ctxUnit = ResolveContextUnit(ownerRegion, contextData, tag)
            local isFriendlyPlayerTag = (tag == "MENU_UNIT_PARTY" or tag == "MENU_UNIT_RAID" or tag == "MENU_UNIT_RAID_PLAYER" or tag == "MENU_UNIT_FRIEND")
            local isPlayerCtx = isFriendlyPlayerTag or tag == "MENU_UNIT_ENEMY_PLAYER" or tag == "MENU_UNIT_PLAYER"
            if not isPlayerCtx and ctxUnit and NS.SafeUnitExists and NS.SafeUnitExists(ctxUnit) then
                local okP, uIsP = pcall(UnitIsPlayer, ctxUnit)
                if okP and not IsSecretVal(uIsP) and uIsP then
                    isPlayerCtx = true
                end
            end
            if (not isFriendlyPlayerTag) or (NS.HasMobEffects and NS.HasMobEffects(name, true)) then
                local fxBtnLabel = isPlayerCtx and "Set Player Effects / Debuffs..." or "Set Mob Effects / Debuffs..."
                rootDescription:CreateButton(fxBtnLabel, function()
                    if NS.OpenMobEffectEditor then NS.OpenMobEffectEditor(name, isPlayerCtx) end
                end)
                if NS.HasMobEffects and NS.HasMobEffects(name, isPlayerCtx) then
                    local fxShort = NS.FormatMobEffects and NS.FormatMobEffects(name, false, isPlayerCtx) or "Marked"
                    if #fxShort > 28 then fxShort = fxShort:sub(1, 25) .. "..." end
                    rootDescription:CreateButton("Warn Party (" .. fxShort .. ")", function()
                        if NS.AnnounceMobEffects then NS.AnnounceMobEffects(name) end
                    end)
                end
            end
            if (NS.IsPlayerFilterActive and NS.IsPlayerFilterActive()) or (NS.IsPlayerIgnored and NS.IsPlayerIgnored(name)) then
                local skipped = NS.IsPlayerIgnored and NS.IsPlayerIgnored(name)
                rootDescription:CreateButton(skipped and "Unskip in Player Radar" or "Skip in Player Radar", function()
                    if skipped then
                        if NS.UnignorePlayer then NS.UnignorePlayer(name) end
                    else
                        if NS.IgnorePlayer then NS.IgnorePlayer(name) end
                    end
                end)
            end
        end)
    end

    for _, tag in ipairs(menuTags) do
        RegisterUnitTag(tag)
    end
end

local function RegisterContextMenus()
    if Menu and Menu.ModifyMenu then
        -- On WoW: Forever / secret-value clients (issecretvalue ~= nil), registering
        -- Menu.ModifyMenu on MENU_UNIT_* taints Blizzard's Menu LayoutFrame and causes
        -- unit right-click menu items (Invite, Focus, etc.) to stack on top of each other.
        if not issecretvalue then
            RegisterLegacyUnitMenus()
        end
        -- Blizzard Quest Objective Tracker & Quest Log right-click menus
        local questMenuTags = {
            "MENU_QUEST_OBJECTIVE_TRACKER",
            "MENU_QUEST_MAP_LOG_QUEST",
        }
        for _, tag in ipairs(questMenuTags) do
            Menu.ModifyMenu(tag, function(ownerRegion, rootDescription, contextData)
                if InCombatLockdown and InCombatLockdown() then return end
                if IsGamepadUIEnabled() then return end
                if not rootDescription or IsSecretVal(rootDescription) or (issecrettable and issecrettable(rootDescription)) or modifiedMenuRoots[rootDescription] then return end

                local ok, qID, qTitle = pcall(ExtractQuestFromContext, ownerRegion, contextData)
                if not ok or (not qID and not qTitle) then return end

                modifiedMenuRoots[rootDescription] = true
                rootDescription:CreateDivider()
                rootDescription:CreateTitle("MobSniper")
                rootDescription:CreateButton("Open in MobSniper", function()
                    NS.OpenForQuest(qID, qTitle)
                end)
                if qID and NS.DB then
                    rootDescription:CreateButton("Add Quest Mobs to Pool", function()
                        local mobs = NS.DB.GetMobsForQuestID(qID, true)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, false, nil, { questID = qID, questTitle = qTitle })
                            NS.Print("Added " .. added .. " mob(s) to target pool from |cffffd100" .. (qTitle or "Quest") .. "|r.")
                        else
                            NS.OpenForQuest(qID, qTitle)
                        end
                    end)
                    rootDescription:CreateButton("Set as Target Pool", function()
                        local mobs = NS.DB.GetMobsForQuestID(qID, true)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, true, nil, { questID = qID, questTitle = qTitle })
                            NS.Print("Set target pool to " .. added .. " mob(s) for |cffffd100" .. (qTitle or "Quest") .. "|r.")
                        else
                            NS.OpenForQuest(qID, qTitle)
                        end
                    end)
                end
            end)
        end
    end

    HookQuestieTrackerMenu()
    HookEllesmereQuestMenu()
end

function NS.CreateUI()
    CreateAlertBanner()
    CreateTargetButton()
    CreateMainFrame()
    CreatePreviewCard()
    CreateCopyFrame()
    CreateEffectEditorFrame()
    CreateEffectRadarFrame()
    RegisterContextMenus()
end

function NS.ToggleMainFrame()
    if not mainFrame then return end
    if mainFrame:IsShown() then
        mainFrame:Hide()
    else
        mainFrame:Show()
    end
end

function NS.OpenWithSearch(text)
    if not mainFrame then return end
    mainFrame:Show()
    if searchBox then
        searchBox:SetText(text or "")
        RunSearch()
    end
end

function NS.OnQuestLogUpdate()
    if mainFrame and mainFrame:IsShown() and (currentMode == "ACTIVE" or (searchBox and searchBox:GetText() == "")) then
        RunSearch()
    end
end

function NS.ResetPositions()
    MobSniperDB.buttonPos = { point = "CENTER", relPoint = "CENTER", x = 0, y = -160 }
    MobSniperDB.framePos = { point = "CENTER", relPoint = "CENTER", x = 0, y = 40 }
    if NS.targetBtn and not InCombatLockdown() then
        RestorePos(NS.targetBtn, "buttonPos", 0, -160)
    end
    if mainFrame then
        RestorePos(mainFrame, "framePos", 0, 40)
    end
    NS.Print("Window and button positions reset.")
end
