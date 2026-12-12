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

local function GetAccentColor()
    local _, classToken = UnitClass("player")
    if classToken and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classToken] then
        local c = RAID_CLASS_COLORS[classToken]
        return c.r, c.g, c.b
    end
    return 0.25, 0.85, 0.55
end

local TAG_COLORS = {
    ACTIVE = "|cff44ddff",
    QUEST  = "|cffffd100",
    ITEM   = "|cff44ff44",
    MOB    = "|cffff8844",
    CUSTOM = "|cffcc88ff",
    PRESET = "|cff00ff88",
    FAV    = "|cffffd100",
}

local ICON_SNIPER = 132222
local ICON_SKULL  = 137009
local ICON_STAR   = 137002
local ICON_BOOK   = 133738

local currentMode = "ALL"
local currentResults = {}
local expandedKeys = {}
local headerRowPool = {}
local subRowPool = {}
local activeCheckboxes = {} -- { cb = CheckButton, mobName = string }
local watchRows = {}
local tabButtons = {}

local flashTimer = 0
local flashMobName = nil
local bannerTimer = 0
local uiTickAccum = 0
local searchDebounceTimer = nil

local mainFrame, searchBox, searchPlaceholder, favSearchBtn, resultsScroll, resultsContent, watchScroll, watchContent, watchHeader, alertBanner, previewCard, copyFrame
local UpdateTabVisuals
local lastBtnModelKey = nil
local activeResultModelRows = {} -- { frame = row, model = PlayerModel, fallback = Texture, npcID = number, topY = number, botY = number }
local activeWatchModelRows = {}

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

--------------------------------------------------------------------------------
-- 3D Creature / Player Portrait Helper
--------------------------------------------------------------------------------
local function ApplyPortraitModel(model, fallbackTex, npcID, unit, zoom, camScale)
    if not model then return end
    zoom = (zoom ~= nil) and zoom or 0.85

    if NS.SafeUnitExists and NS.SafeUnitExists(unit) then
        model:Show()
        pcall(model.ClearModel, model)
        local ok = pcall(model.SetUnit, model, unit)
        if ok then
            pcall(model.SetPortraitZoom, model, zoom)
            if camScale then pcall(model.SetCamDistanceScale, model, camScale) end
            if fallbackTex then fallbackTex:Hide() end
            return true
        end
    end

    if npcID and type(npcID) == "number" and npcID > 0 then
        model:Show()
        pcall(model.ClearModel, model)
        local ok = pcall(model.SetCreature, model, npcID)
        if ok then
            pcall(model.SetPortraitZoom, model, zoom)
            if camScale then pcall(model.SetCamDistanceScale, model, camScale) end
            if fallbackTex then fallbackTex:Hide() end
            return true
        end
    end

    model:Hide()
    if fallbackTex then fallbackTex:Show() end
    return false
end

--------------------------------------------------------------------------------
-- Hover 3D Model Preview Card
--------------------------------------------------------------------------------
local function CreatePreviewCard()
    local p = CreateFrame("Frame", "MobSniperPreviewCard", UIParent, "BackdropTemplate")
    p:SetSize(244, 296)
    p:SetFrameStrata("DIALOG")
    SetFlatBackdrop(p, BG_MAIN, BORDER_SOFT)

    local accent = p:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", p, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", p, "TOPRIGHT", -1, -1)
    local r, g, b = GetAccentColor()
    accent:SetColorTexture(r, g, b, 1)

    local m = CreateFrame("PlayerModel", nil, p)
    m:SetSize(224, 236)
    m:SetPoint("TOP", p, "TOP", 0, -10)
    p.model = m

    local label = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    label:SetPoint("BOTTOMLEFT", p, "BOTTOMLEFT", 8, 10)
    label:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -8, 10)
    label:SetJustifyH("CENTER")
    label:SetWordWrap(true)
    p.label = label

    p.facing = 0
    local TWO_PI = math.pi * 2

    m:SetScript("OnModelLoaded", function(self)
        p.facing = 0
        pcall(self.SetFacing, self, 0)
    end)

    p:SetScript("OnUpdate", function(self, elapsed)
        self.facing = (self.facing + elapsed * 0.85) % TWO_PI
        pcall(self.model.SetFacing, self.model, self.facing)
    end)

    p:Hide()
    previewCard = p
end

local function ShowMobPreview(mobName, npcID)
    if not previewCard or not mainFrame then return end
    npcID = npcID or (NS.DB and NS.DB.GetMobNPCID(mobName))
    if not npcID then
        previewCard:Hide()
        return
    end
    previewCard:ClearAllPoints()
    previewCard:SetPoint("TOPLEFT", mainFrame, "TOPRIGHT", 6, 0)
    previewCard.label:SetText(mobName .. (NS.DB and NS.DB.GetMobRankTag(mobName) or ""))
    previewCard.facing = 0
    previewCard:Show()
    ApplyPortraitModel(previewCard.model, nil, npcID, nil, 0, 1.25)
    pcall(previewCard.model.SetFacing, previewCard.model, 0)
end

local function HideMobPreview()
    if previewCard then
        previewCard:Hide()
    end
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
    b:SetSize(360, 56)
    b:SetPoint("TOP", UIParent, "TOP", 0, -140)
    b:SetFrameStrata("HIGH")
    SetFlatBackdrop(b, { 0.04, 0.11, 0.06, 0.95 }, SPOT_GREEN)

    local bar = b:CreateTexture(nil, "OVERLAY")
    bar:SetWidth(3)
    bar:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 1, 1)
    bar:SetColorTexture(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1)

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
    b.title:SetPoint("TOPLEFT", skull, "TOPRIGHT", 10, 3)
    b.title:SetPoint("RIGHT", b, "RIGHT", -12, 0)
    b.title:SetJustifyH("LEFT")
    b.title:SetWordWrap(false)

    b.hint = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.hint:SetPoint("BOTTOMLEFT", skull, "BOTTOMRIGHT", 10, -2)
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

function NS.ShowAlertBanner(mobName, npcID, unit)
    if not alertBanner then return end
    alertBanner.title:SetText("|cff22ff77FOUND:|r |cffffffff" .. tostring(mobName) .. "|r")
    alertBanner:SetAlpha(1)
    bannerTimer = 3.5
    alertBanner:Show()
    local resolvedID = npcID or (NS.DB and NS.DB.GetMobNPCID(mobName))
    ApplyPortraitModel(alertBanner.model, alertBanner.skull, resolvedID, unit, 0.85)
end

--------------------------------------------------------------------------------
-- Floating Minimized Secure Target Button (Flat Ellesmere style)
--------------------------------------------------------------------------------
local function UpdateButtonPortrait(mobName, npcID, unit)
    local btn = NS.targetBtn
    if not btn or not btn.model then return end

    local resolvedID = npcID or (mobName and NS.DB and NS.DB.GetMobNPCID(mobName))
    local liveUnit = (NS.SafeUnitExists and NS.SafeUnitExists(unit)) and unit or nil
    local key = tostring(liveUnit or "") .. ":" .. tostring(resolvedID or "")

    if key == ":" then
        if lastBtnModelKey ~= nil then
            lastBtnModelKey = nil
            btn.model:Hide()
            btn.icon:Show()
        end
        return
    end

    if key ~= lastBtnModelKey then
        lastBtnModelKey = key
        ApplyPortraitModel(btn.model, btn.icon, resolvedID, liveUnit, 0.85)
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
        btn.icon:SetTexture(ICON_SKULL)
        btn.status:SetText("|cff22ff77SPOTTED! CLICK TO TARGET|r")
        btn.mobText:SetText("|cffffffff" .. mobName .. "|r")
        btn.hint:SetText(nearby and "|cff88ffaaMarked nearby - click or tap key|r" or "|cffffe066Alert triggered - click to target|r")
        btn:SetBackdropColor(0.04, 0.13, 0.07, 0.95)
        btn:SetBackdropBorderColor(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1.0)
        btn.accentBar:SetColorTexture(SPOT_GREEN[1], SPOT_GREEN[2], SPOT_GREEN[3], 1)
        UpdateButtonPortrait(mobName, last and last.npcID, last and last.unit)
        return
    end

    btn.icon:SetTexture(ICON_SNIPER)
    btn:SetBackdropColor(BG_MAIN[1], BG_MAIN[2], BG_MAIN[3], BG_MAIN[4])
    btn.accentBar:SetColorTexture(ar, ag, ab, 1)

    if count == 0 then
        btn.status:SetText("|cffccccccMobSniper|r")
        btn.mobText:SetText("|cff888888No mobs watched|r")
        btn.hint:SetText("|cff777777Right-click to search quests/mobs|r")
        btn:SetBackdropBorderColor(BORDER_DIM[1], BORDER_DIM[2], BORDER_DIM[3], 1)
        UpdateButtonPortrait(nil, nil, nil)
        return
    end

    local scanTag = MobSniperDB.autoScan and "|cff22ff77SCAN|r " or "|cff888888OFF|r "
    btn.status:SetText(string.format("%s|cffcccccc•|r |cffffd100SNIPE (%d)|r", scanTag, count))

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
            GameTooltip:AddLine("Last Spotted: " .. NS.lastSpottedMob.name .. " (" .. FormatAgo(NS.lastSpottedMob.time) .. ")", 0.2, 1, 0.4)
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
            end
        end
    end)

    if MobSniperDB.showButton then
        btn:Show()
    else
        btn:Hide()
    end

    NS.targetBtn = btn
    NS.UpdateButtonVisuals()
end

--------------------------------------------------------------------------------
-- Search Results & Watch List Rendering
--------------------------------------------------------------------------------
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

    sub.label = sub:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sub.label:SetPoint("LEFT", sub.icon, "RIGHT", 7, 0)
    sub.label:SetPoint("RIGHT", sub, "RIGHT", -8, 0)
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
    local searchMode = (currentMode == "SAVED") and "ALL" or currentMode
    if NS.IsFavoriteSearch(q, searchMode) then
        favSearchBtn:SetText("|cffffd100*|r")
        favSearchBtn:SetSelected(true)
    else
        favSearchBtn:SetText("|cffaaaaaa*|r")
        favSearchBtn:SetSelected(false)
    end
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
                ApplyPortraitModel(entry.model, entry.fallback, entry.npcID, nil, 0.85)
            end
        else
            entry.model:Hide()
            if entry.fallback then entry.fallback:Show() end
        end
    end
end

local function RenderResults()
    if not resultsContent then return end

    wipe(activeCheckboxes)
    wipe(activeResultModelRows)
    local yOffset = 0
    local headerIdx = 0
    local subIdx = 0

    for _, item in ipairs(currentResults) do
        headerIdx = headerIdx + 1
        local row = GetHeaderRow(headerIdx)
        local rowKey = (item.kind or "") .. ":" .. (item.title or "")
        local isMulti = (item.kind == "ACTIVE" or item.kind == "QUEST" or item.kind == "ITEM" or item.kind == "PRESET")
        local isFav = (item.kind == "FAV")
        local isPreset = (item.kind == "PRESET")
        local isExpanded = isMulti and expandedKeys[rowKey]

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", resultsContent, "TOPLEFT", 0, -yOffset)

        local tagColor = TAG_COLORS[item.kind] or "|cffffffff"
        row.model:Hide()
        row.model._loadedNPCID = nil
        row.icon:Show()
        row.icon:SetTexture(item.icon or ICON_SNIPER)
        row.title:SetText(string.format("%s[%s]|r %s", tagColor, item.tag, item.title))
        row.sub:SetText(item.subtitle or "")

        row.delBtn:Hide()
        row.addBtn:Show()
        row.setBtn:Show()
        row.setBtn:ClearAllPoints()
        row.setBtn:SetPoint("RIGHT", row, "RIGHT", -5, 0)
        row.addBtn:ClearAllPoints()
        row.addBtn:SetPoint("RIGHT", row, "RIGHT", -46, 0)

        if isFav then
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
                searchBox:SetText(item.favQuery or "")
                NS.RefreshCurrentView()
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
            row.expandBtn:Show()
            row.directCB:Hide()
            row.expandBtn:SetText(isExpanded and "v" or ">")

            local function ToggleExpand()
                expandedKeys[rowKey] = not expandedKeys[rowKey]
                RenderResults()
            end
            row.expandBtn:SetScript("OnClick", ToggleExpand)
            row.clickArea:SetScript("OnClick", ToggleExpand)
            row.clickArea:SetScript("OnEnter", function()
                row:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                HideMobPreview()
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
            else
                row.addBtn:SetSize(40, 22)
                row.addBtn:SetText("+All")
                row.setBtn:SetText("Set")
                row.addBtn:SetScript("OnClick", function()
                    local added = NS.AddMobs(item.mobs, false)
                    if added > 0 then
                        NS.Print(string.format("Added %d mob(s) from %s.", added, item.title))
                    end
                end)
                row.setBtn:SetScript("OnClick", function()
                    local added = NS.AddMobs(item.mobs, true)
                    NS.Print(string.format("Set watch list to %d mob(s) from %s.", added, item.title))
                end)
            end
        else
            row.expandBtn:Hide()
            row.directCB:Show()
            row.addBtn:SetSize(40, 22)
            row.addBtn:SetText("+")
            row.setBtn:SetText("Set")
            local singleMob = item.mobs and item.mobs[1] or item.title
            local singleID = item.npcID or (NS.DB and NS.DB.GetMobNPCID(singleMob))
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
                NS.ToggleMob(singleMob)
            end)
            activeCheckboxes[#activeCheckboxes + 1] = { cb = row.directCB, mobName = singleMob }
            row.clickArea:SetScript("OnClick", function()
                NS.ToggleMob(singleMob)
            end)
            row.clickArea:SetScript("OnEnter", function()
                row:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                ShowMobPreview(singleMob, item.npcID)
            end)
            row.clickArea:SetScript("OnLeave", function()
                row:SetBackdropColor(BG_ROW[1], BG_ROW[2], BG_ROW[3], BG_ROW[4])
                HideMobPreview()
            end)
            row.addBtn:SetScript("OnClick", function()
                local added = NS.AddMobs(item.mobs, false)
                if added > 0 then
                    NS.Print(string.format("Added %d mob(s) from %s.", added, item.title))
                end
            end)
            row.setBtn:SetScript("OnClick", function()
                local added = NS.AddMobs(item.mobs, true)
                NS.Print(string.format("Set watch list to %d mob(s) from %s.", added, item.title))
            end)
        end

        row:Show()
        yOffset = yOffset + 46

        if isExpanded and type(item.mobs) == "table" then
            for _, mobName in ipairs(item.mobs) do
                subIdx = subIdx + 1
                local sub = GetSubRow(subIdx)
                sub:ClearAllPoints()
                sub:SetPoint("TOPLEFT", resultsContent, "TOPLEFT", 12, -yOffset)
                sub.model:Hide()
                sub.model._loadedNPCID = nil
                sub.icon:Show()
                sub.icon:SetTexture(NS.DB.GetMobIcon(mobName))
                local subID = NS.DB and NS.DB.GetMobNPCID(mobName)
                if subID then
                    activeResultModelRows[#activeResultModelRows + 1] = {
                        model = sub.model,
                        fallback = sub.icon,
                        npcID = subID,
                        topY = yOffset,
                        botY = yOffset + 30,
                    }
                end
                sub.label:SetText(mobName .. NS.DB.GetMobRankTag(mobName))
                sub.cb:SetChecked(NS.IsWatchedMob(mobName))
                sub.cb:SetScript("OnClick", function()
                    NS.ToggleMob(mobName)
                end)
                sub:EnableMouse(true)
                sub:SetScript("OnEnter", function()
                    sub:SetBackdropColor(BG_ROW_HL[1], BG_ROW_HL[2], BG_ROW_HL[3], BG_ROW_HL[4])
                    ShowMobPreview(mobName, subID)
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
    local query = searchBox:GetText() or ""
    if searchPlaceholder then
        if query == "" then searchPlaceholder:Show() else searchPlaceholder:Hide() end
    end
    UpdateFavStarButton()
    if currentMode == "SAVED" then
        if NS.DB and NS.DB.CancelSearch then NS.DB.CancelSearch() end
        currentResults = BuildSavedResults()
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

            row.icon = row:CreateTexture(nil, "OVERLAY")
            row.icon:SetSize(20, 20)
            row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
            row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

            row.model = CreateFrame("PlayerModel", nil, row)
            row.model:SetSize(24, 24)
            row.model:SetPoint("LEFT", row, "LEFT", 0, 0)
            row.model:Hide()

            row.label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.label:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.label:SetPoint("RIGHT", row, "RIGHT", -60, 0)
            row.label:SetJustifyH("LEFT")
            row.label:SetWordWrap(false)

            row.del = CreateFlatButton(row, 18, 18, "x")
            row.del:SetPoint("RIGHT", row, "RIGHT", 0, 0)

            row.down = CreateFlatButton(row, 18, 18, "v")
            row.down:SetPoint("RIGHT", row.del, "LEFT", -2, 0)

            row.up = CreateFlatButton(row, 18, 18, "^")
            row.up:SetPoint("RIGHT", row.down, "LEFT", -2, 0)

            watchRows[i] = row
        end

        local topY = (i - 1) * rowHeight
        row:SetPoint("TOPLEFT", watchContent, "TOPLEFT", 0, -topY)
        row.model:Hide()
        row.model._loadedNPCID = nil
        row.icon:Show()
        row.icon:SetTexture(NS.DB.GetMobIcon(mobName))
        local wID = NS.DB and NS.DB.GetMobNPCID(mobName)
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
        row:SetScript("OnEnter", function()
            ShowMobPreview(mobName, wID)
        end)
        row:SetScript("OnLeave", HideMobPreview)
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
end

UpdateTabVisuals = function()
    for mode, btn in pairs(tabButtons) do
        btn:SetSelected(mode == currentMode)
    end
end

local function CreateOptionCheckbox(parent, label, dbKey, onChange)
    local cb = CreateFlatCheckbox(parent, 16)
    cb:SetChecked(MobSniperDB[dbKey])

    local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", cb, "RIGHT", 6, 0)
    text:SetText(label)

    cb:SetScript("OnClick", function(self)
        local nextVal = not self:GetChecked()
        self:SetChecked(nextVal)
        MobSniperDB[dbKey] = nextVal
        if onChange then onChange(nextVal) end
    end)

    return cb
end

--------------------------------------------------------------------------------
-- Main Search & Config Window (EllesmereUI Flat Style)
--------------------------------------------------------------------------------
local function CreateMainFrame()
    local f = CreateFrame("Frame", "MobSniperMainFrame", UIParent, "BackdropTemplate")
    f:SetSize(780, 580)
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

    local closeBtn = CreateFlatButton(f, 22, 22, "x")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- Flat Search Bar
    local searchWrap = CreateFrame("Frame", nil, f, "BackdropTemplate")
    searchWrap:SetSize(574, 26)
    searchWrap:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -38)
    SetFlatBackdrop(searchWrap, BG_INPUT, BORDER_SOFT)

    searchBox = CreateFrame("EditBox", "MobSniperSearchBox", searchWrap)
    searchBox:SetPoint("TOPLEFT", searchWrap, "TOPLEFT", 8, 0)
    searchBox:SetPoint("BOTTOMRIGHT", searchWrap, "BOTTOMRIGHT", -6, 0)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetAutoFocus(false)

    searchPlaceholder = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchPlaceholder:SetPoint("LEFT", searchBox, "LEFT", 2, 0)
    searchPlaceholder:SetText("Type quest name, drop item, or mob/player name (auto-searches)...")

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
        local searchMode = (currentMode == "SAVED") and "ALL" or currentMode
        NS.ToggleFavoriteSearch(searchBox:GetText() or "", searchMode)
        UpdateFavStarButton()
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
        { key = "ALL",    label = "All",       w = 50 },
        { key = "ACTIVE", label = "My Quests", w = 82 },
        { key = "QUEST",  label = "Quest",     w = 62 },
        { key = "ITEM",   label = "Drop Item", w = 78 },
        { key = "MOB",    label = "Mob Name",  w = 78 },
        { key = "SAVED",  label = "|cffffd100Saved *|r", w = 74 },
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

    local tipText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    tipText:SetPoint("LEFT", prevTab, "RIGHT", 12, 0)
    tipText:SetText("Click '>' on a quest/drop to pick mobs")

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

    -- Bottom options row 1
    local cbScan = CreateOptionCheckbox(f, "Auto-Scan (0.5s)", "autoScan", function()
        NS.RestartScanner()
        NS.UpdateButtonVisuals()
    end)
    cbScan:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 42)

    local cbSound = CreateOptionCheckbox(f, "Single Bell", "soundAlert")
    cbSound:SetPoint("LEFT", cbScan, "RIGHT", 165, 0)

    local cbSkull = CreateOptionCheckbox(f, "Auto Skull Mark", "autoSkull", function()
        NS.UpdateSecureButton()
    end)
    cbSkull:SetPoint("LEFT", cbSound, "RIGHT", 135, 0)

    local cbDead = CreateOptionCheckbox(f, "Skip Dead", "skipDead", function()
        NS.UpdateSecureButton()
    end)
    cbDead:SetPoint("LEFT", cbSkull, "RIGHT", 155, 0)

    -- Bottom options row 2
    local cbBell = CreateOptionCheckbox(f, "Party Bell (Sync)", "partyBell")
    cbBell:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 16)

    local cbPing = CreateOptionCheckbox(f, "Party Ping", "partyPing", function()
        NS.UpdateSecureButton()
    end)
    cbPing:SetPoint("LEFT", cbBell, "RIGHT", 165, 0)

    local cbParty = CreateOptionCheckbox(f, "Party Chat", "partyAnnounce")
    cbParty:SetPoint("LEFT", cbPing, "RIGHT", 135, 0)

    local cbBtn = CreateOptionCheckbox(f, "Show Button", "showButton", function(checked)
        if NS.targetBtn then
            if checked then NS.targetBtn:Show() else NS.targetBtn:Hide() end
        end
    end)
    cbBtn:SetPoint("LEFT", cbParty, "RIGHT", 155, 0)

    f:SetScript("OnShow", function()
        NS.RefreshWatchListUI()
        RunSearch()
    end)

    f:SetScript("OnHide", HideMobPreview)
    f:Hide()
    mainFrame = f
end

--------------------------------------------------------------------------------
-- Flat Copy-Name Popup + Native Context Menu Integration (Menu.ModifyMenu)
--------------------------------------------------------------------------------
local function CreateCopyFrame()
    local c = CreateFrame("Frame", "MobSniperCopyFrame", UIParent, "BackdropTemplate")
    c:SetSize(330, 88)
    c:SetPoint("CENTER", UIParent, "CENTER", 0, 110)
    c:SetFrameStrata("DIALOG")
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
    boxWrap:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -12, 14)
    SetFlatBackdrop(boxWrap, BG_INPUT, BORDER_SOFT)

    local eb = CreateFrame("EditBox", "MobSniperCopyEditBox", boxWrap)
    eb:SetPoint("TOPLEFT", boxWrap, "TOPLEFT", 8, 0)
    eb:SetPoint("BOTTOMRIGHT", boxWrap, "BOTTOMRIGHT", -8, 0)
    eb:SetFontObject("GameFontHighlight")
    eb:SetAutoFocus(false)
    eb:SetScript("OnEscapePressed", function() c:Hide() end)
    eb:SetScript("OnEnterPressed", function() c:Hide() end)
    c.editBox = eb

    c:Hide()
    copyFrame = c
end

function NS.ShowCopyName(name)
    if not copyFrame or name == nil then return end
    local isSecret = issecretvalue and issecretvalue(name)
    if not isSecret then
        if type(name) ~= "string" or name == "" then return end
    end
    local ok = pcall(copyFrame.editBox.SetText, copyFrame.editBox, name)
    if not ok then return end
    copyFrame:Show()
    copyFrame.editBox:SetFocus()
    copyFrame.editBox:HighlightText()
end

local function ResolveContextUnit(ownerRegion, contextData, tag)
    if contextData and type(contextData.unit) == "string" and contextData.unit ~= "" then
        return contextData.unit
    end
    if ownerRegion and type(ownerRegion.unit) == "string" and ownerRegion.unit ~= "" then
        return ownerRegion.unit
    end
    if tag == "MENU_UNIT_TARGET" then return "target"
    elseif tag == "MENU_UNIT_FOCUS" then return "focus"
    elseif tag == "MENU_UNIT_SELF" then return "player"
    elseif tag == "MENU_UNIT_PET" then return "pet"
    end
    return nil
end

local function ExtractContextName(ownerRegion, contextData, tag)
    local unit = ResolveContextUnit(ownerRegion, contextData, tag)
    if unit and NS.SafeUnitExists and NS.SafeUnitExists(unit) and NS.GetBestUnitName then
        local best = NS.GetBestUnitName(unit)
        if best then return best, best, unit end
    end

    local ctxName = contextData and contextData.name
    if ctxName ~= nil then
        if issecretvalue and issecretvalue(ctxName) then
            return nil, ctxName, unit
        end
        if type(ctxName) == "string" and ctxName ~= "" then
            return ctxName, ctxName, unit
        end
    end

    if unit and UnitExists and UnitName then
        local okEx, exists = pcall(UnitExists, unit)
        if okEx and exists then
            local okName, rawName = pcall(UnitName, unit)
            if okName and rawName ~= nil then
                if issecretvalue and issecretvalue(rawName) then
                    return nil, rawName, unit
                elseif type(rawName) == "string" and rawName ~= "" then
                    return rawName, rawName, unit
                end
            end
        end
    end

    return nil, nil, unit
end

function NS.OpenForQuest(questID, questTitle)
    if not mainFrame then return end
    local title = questTitle
    if (not title or title == "") and questID and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        title = C_QuestLog.GetTitleForQuestID(questID)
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
            break
        end
    end
    RenderResults()
end

local function ExtractQuestFromContext(ownerRegion, contextData)
    local questID = (contextData and (contextData.questID or contextData.id))
        or (ownerRegion and (ownerRegion.questID or ownerRegion.id))
    local title = contextData and contextData.title
    if (not title or title == "") and questID and C_QuestLog and C_QuestLog.GetTitleForQuestID then
        title = C_QuestLog.GetTitleForQuestID(questID)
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
                    local mobs = NS.DB.GetMobsForQuestID(qID)
                    if mobs and #mobs > 0 then
                        local added = NS.AddMobs(mobs, false)
                        NS.Print("Added " .. added .. " mob(s) to target pool from |cffffd100" .. (qName or "Quest") .. "|r.")
                    else
                        NS.OpenForQuest(qID, qName)
                    end
                end }
                menu[#menu + 1] = { text = "|cff00ff88Set as Target Pool|r", func = function()
                    local mobs = NS.DB.GetMobsForQuestID(qID)
                    if mobs and #mobs > 0 then
                        local added = NS.AddMobs(mobs, true)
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
                        local mobs = NS.DB.GetMobsForQuestID(qID)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, false)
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
                        local mobs = NS.DB.GetMobsForQuestID(qID)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, true)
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

local function RegisterContextMenus()
    if Menu and Menu.ModifyMenu then
        local menuTags = {
            "MENU_UNIT_TARGET",
            "MENU_UNIT_ENEMY_PLAYER",
            "MENU_UNIT_PLAYER",
            "MENU_UNIT_PARTY",
            "MENU_UNIT_RAID",
            "MENU_UNIT_RAID_PLAYER",
            "MENU_UNIT_FOCUS",
            "MENU_UNIT_SELF",
            "MENU_UNIT_FRIEND",
            "MENU_UNIT_BOSS",
            "MENU_UNIT_PET",
            "MENU_UNIT_OTHERPET",
            "MENU_UNIT_OTHERBATTLEPET",
            "MENU_UNIT_BATTLEPET",
            "MENU_UNIT_VEHICLE",
            "MENU_UNIT_ARENAENEMY",
        }

        local seenTags = {}
        for _, tag in ipairs(menuTags) do
            seenTags[tag] = true
        end

        -- Also hook any additional UnitPopup menu tags registered by the client
        if UnitPopupManager and type(UnitPopupManager.menus) == "table" then
            for which in pairs(UnitPopupManager.menus) do
                if type(which) == "string" and which ~= "" then
                    local tag = "MENU_UNIT_" .. which
                    if not seenTags[tag] then
                        seenTags[tag] = true
                        menuTags[#menuTags + 1] = tag
                    end
                end
            end
        end

        for _, tag in ipairs(menuTags) do
            Menu.ModifyMenu(tag, function(ownerRegion, rootDescription, contextData)
                local plainName, rawName, unit = ExtractContextName(ownerRegion, contextData, tag)
                if not plainName and rawName == nil then return end

                rootDescription:CreateDivider()
                rootDescription:CreateTitle("MobSniper")
                rootDescription:CreateButton("Copy Name", function()
                    local targetName = plainName or rawName
                    if not plainName and unit and NS.GetBestUnitName then
                        targetName = NS.GetBestUnitName(unit) or rawName
                    end
                    NS.ShowCopyName(targetName)
                end)

                if plainName then
                    local isWatched = NS.IsWatchedMob(plainName)
                    local watchLabel = isWatched and "Remove from MobSniper" or "Add to MobSniper"
                    rootDescription:CreateButton(watchLabel, function()
                        NS.ToggleMob(plainName)
                    end)
                end
            end)
        end

        -- Blizzard Quest Objective Tracker & Quest Log right-click menus
        local questMenuTags = {
            "MENU_QUEST_OBJECTIVE_TRACKER",
            "MENU_QUEST_MAP_LOG_QUEST",
        }
        for _, tag in ipairs(questMenuTags) do
            Menu.ModifyMenu(tag, function(ownerRegion, rootDescription, contextData)
                local qID, qTitle = ExtractQuestFromContext(ownerRegion, contextData)
                if not qID and not qTitle then return end

                rootDescription:CreateDivider()
                rootDescription:CreateTitle("MobSniper")
                rootDescription:CreateButton("Open in MobSniper", function()
                    NS.OpenForQuest(qID, qTitle)
                end)
                if qID and NS.DB then
                    rootDescription:CreateButton("Add Quest Mobs to Pool", function()
                        local mobs = NS.DB.GetMobsForQuestID(qID)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, false)
                            NS.Print("Added " .. added .. " mob(s) to target pool from |cffffd100" .. (qTitle or "Quest") .. "|r.")
                        else
                            NS.OpenForQuest(qID, qTitle)
                        end
                    end)
                    rootDescription:CreateButton("Set as Target Pool", function()
                        local mobs = NS.DB.GetMobsForQuestID(qID)
                        if mobs and #mobs > 0 then
                            local added = NS.AddMobs(mobs, true)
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
