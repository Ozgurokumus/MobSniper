local addonName, NS = ...
local Map = {}
NS.Map = Map

local WHITE8X8 = "Interface\\Buttons\\WHITE8x8"
local CIRCLE_TEX = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local RING_TEX = "Interface\\Minimap\\Ping\\ping2"
local STAR_GLOW_TEX = "Interface\\Cooldown\\star4"

local FLAT_BACKDROP = {
    bgFile = WHITE8X8,
    edgeFile = WHITE8X8,
    edgeSize = 1,
}

-- Frame levels cleanly above Questie's World Map icons (which start around 2016)
local WORLD_LINE_LEVEL = 2180
local WORLD_PIN_LEVEL  = 2200
local WORLD_SPOT_LEVEL = 2215
local MINIMAP_TILE_YARDS = 1600 / 3 -- 533.3333 yards per WoW minimap tile

local mapWorldBoundsCache = {} -- [uiMapID] = { cont, northMax, westMax, northMin, westMin } or false
local openMapCallbackRegistered = false

local function GetMapWorldBounds(uiMapID)
    if type(uiMapID) ~= "number" or uiMapID <= 0 then return nil end
    local cached = mapWorldBoundsCache[uiMapID]
    if cached ~= nil then
        return cached or nil
    end
    if not C_Map or not C_Map.GetWorldPosFromMapPos or not CreateVector2D then
        return nil
    end
    local ok0, cont0, p0 = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(0, 0))
    local ok1, cont1, p1 = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(1, 1))
    if ok0 and ok1 and type(cont0) == "number" and cont0 == cont1 and p0 and p1 and p0.x and p0.y and p1.x and p1.y then
        if p0.x ~= p1.x and p0.y ~= p1.y then
            local b = {
                cont = cont0,
                northMax = p0.x,
                westMax = p0.y,
                northMin = p1.x,
                westMin = p1.y,
            }
            mapWorldBoundsCache[uiMapID] = b
            return b
        end
    end
    mapWorldBoundsCache[uiMapID] = false
    return nil
end

local function IsOpenMapStitched()
    return OpenMapAPI ~= nil and type(OpenMapAPI.IsStitched) == "function" and OpenMapAPI.IsStitched()
end

local worldDriver = nil
local worldOverlay = nil
local worldTogglePill = nil
local worldLegend = nil
local worldPinPool = {}
local worldLinePool = {}
local worldActivePins = 0
local worldActiveLines = 0
local worldSpotFrame = nil
local worldFocusBeacon = nil
local worldFocusTarget = nil -- { uiMapID, x, y, expires }

local worldDirty = true
local worldHadQuestie = false
local worldShownMapId = nil
local worldShownW = 0
local worldShownH = 0
local worldShownScale = 1
local worldShownMax = nil
local hiddenMobs = {} -- [lowerName] = true when toggled OFF in Zone Spawns legend
local activePinnedMobLower = nil
local activePinnedSpot = nil -- { uiMapID, x, y }
local lastTomTomUID = nil

local minimapPinPool = {}
local minimapActivePins = 0
local cachedHBDPins = nil
local hbdChecked = false
local RefreshMinimapPins

--------------------------------------------------------------------------------
-- Utilities: HBDPins, Clustering, and 3D SuperTrack Waypoints
--------------------------------------------------------------------------------
local function GetHBDPins()
    if hbdChecked then return cachedHBDPins end
    hbdChecked = true
    if LibStub then
        local ok, lib = pcall(LibStub, "HereBeDragons-Pins-2.0", true)
        if ok and lib then
            cachedHBDPins = lib
            return lib
        end
    end
    if QuestieLoader and QuestieLoader.ImportModule then
        local ok, lib = pcall(QuestieLoader.ImportModule, QuestieLoader, "HBDPins")
        if ok and lib and lib.AddMinimapIconMap then
            cachedHBDPins = lib
            return lib
        end
    end
    return nil
end

-- Collapses dense spawn points within `radius` map units into clean weighted clusters
local function ClusterSpawns(spawns, radius)
    if type(spawns) ~= "table" or #spawns == 0 then return {} end
    local rSq = (radius or 0.9) * (radius or 0.9)
    local clusters = {}
    for _, pt in ipairs(spawns) do
        local x, y = pt[1], pt[2]
        local merged = false
        for _, c in ipairs(clusters) do
            local dx = x - c.x
            local dy = y - c.y
            if (dx * dx + dy * dy) <= rSq then
                local n = c.count + 1
                c.x = (c.x * c.count + x) / n
                c.y = (c.y * c.count + y) / n
                c.count = n
                merged = true
                break
            end
        end
        if not merged then
            clusters[#clusters + 1] = { x = x, y = y, count = 1 }
        end
    end
    return clusters
end

function Map.HasActiveWaypoint()
    if C_Map and C_Map.HasUserWaypoint then
        local ok, has = pcall(C_Map.HasUserWaypoint)
        if ok and has then
            return true
        end
        if not lastTomTomUID then
            activePinnedMobLower = nil
            activePinnedSpot = nil
            return false
        end
    end
    return (activePinnedMobLower ~= nil) or (lastTomTomUID ~= nil)
end

function Map.IsMobPinned(mobName)
    if type(mobName) ~= "string" or mobName == "" then return false end
    if not activePinnedMobLower then return false end
    if string.lower(mobName) ~= activePinnedMobLower then return false end
    return Map.HasActiveWaypoint()
end

function Map.ClearWaypoint(silent)
    local hadAny = Map.HasActiveWaypoint() or (worldFocusTarget ~= nil)
    if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, false)
    end
    if C_Map and C_Map.ClearUserWaypoint then
        pcall(C_Map.ClearUserWaypoint)
    end
    if lastTomTomUID and TomTom and TomTom.RemoveWaypoint then
        pcall(TomTom.RemoveWaypoint, TomTom, lastTomTomUID)
    end
    lastTomTomUID = nil
    activePinnedMobLower = nil
    activePinnedSpot = nil
    worldFocusTarget = nil
    worldDirty = true
    if WorldMapFrame and WorldMapFrame:IsShown() then
        -- RedrawWorldMap runs on next frame or immediately via Map.RefreshPins
        Map.RefreshPins()
    end
    if NS.RefreshPinButtons then NS.RefreshPinButtons() end
    if not silent then
        if hadAny then
            NS.Print("Cleared 3D waypoint pin.")
        else
            NS.Print("No active 3D waypoint pin to clear.")
        end
    end
    return hadAny
end

local function CanSetNativeWaypoint(uiMapID)
    if not C_Map or not C_Map.SetUserWaypoint or not UiMapPoint or not UiMapPoint.CreateFromCoordinates then return false end
    if not C_Map.CanSetUserWaypointOnMap then return true end
    local ok, canSet = pcall(C_Map.CanSetUserWaypointOnMap, uiMapID)
    return ok and canSet == true
end

function Map.SetWaypoint(uiMapID, x, y, label, yards, destinationName)
    if type(uiMapID) ~= "number" or uiMapID <= 0 or type(x) ~= "number" or type(y) ~= "number" then
        return false
    end
    local zoneName = (NS.DB and NS.DB.GetZoneName) and NS.DB.GetZoneName(uiMapID) or ("Map " .. uiMapID)
    local setAny = false

    -- Compute yard distance automatically if player is in the same zone and caller didn't supply it
    if not yards and NS.DB and NS.DB.GetPlayerMapCoords and NS.DB.ComputeDistanceYards then
        local pMap, px, py = NS.DB.GetPlayerMapCoords()
        if pMap == uiMapID and px and py then
            yards = NS.DB.ComputeDistanceYards(uiMapID, px, py, x, y)
        end
    end

    -- Native Blizzard 3D SuperTrack pin (supported on WoW: Forever 1.60.x)
    if CanSetNativeWaypoint(uiMapID) then
        local okPoint, pt = pcall(UiMapPoint.CreateFromCoordinates, uiMapID, x / 100, y / 100)
        if okPoint and pt then
            local okSet, didSet = pcall(C_Map.SetUserWaypoint, pt)
            if okSet and didSet ~= false then
                setAny = true
                if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                    pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
                end
            end
        end
    end

    -- Optional TomTom arrow integration if installed (replace prior MobSniper pin so arrows don't pile up)
    if lastTomTomUID and TomTom and TomTom.RemoveWaypoint then
        pcall(TomTom.RemoveWaypoint, TomTom, lastTomTomUID)
        lastTomTomUID = nil
    end
    if TomTom and TomTom.AddWaypoint then
        local okTT, uid = pcall(TomTom.AddWaypoint, TomTom, uiMapID, x / 100, y / 100, {
            title = destinationName or label or "MobSniper Target",
            persistent = false,
            minimap = true,
            world = true,
        })
        if okTT then
            lastTomTomUID = uid
            setAny = true
        end
    end

    if setAny then
        activePinnedMobLower = (type(label) == "string" and label ~= "") and string.lower(label) or nil
        activePinnedSpot = { uiMapID = uiMapID, x = x, y = y }
        worldDirty = true
        if NS.RefreshPinButtons then NS.RefreshPinButtons() end
    end

    local displayName = destinationName or label
    local tag = displayName and ("|cffffd100" .. displayName .. "|r ") or ""
    local distTxt = yards and string.format(" |cffaaaaaa(~%d yds)|r", yards) or ""
    if setAny then
        NS.Print(string.format("Pinned %sin |cff44ddff%s|r (%.1f, %.1f)%s.", tag, zoneName, x, y, distTxt))
    else
        NS.Print(string.format("%sin |cff44ddff%s|r (%.1f, %.1f)%s.", tag, zoneName, x, y, distTxt))
    end
    return setAny
end

function Map.OnUserWaypointUpdated()
    if C_Map and C_Map.HasUserWaypoint then
        local ok, has = pcall(C_Map.HasUserWaypoint)
        if ok and not has and not lastTomTomUID then
            activePinnedMobLower = nil
            activePinnedSpot = nil
        end
    end
    worldDirty = true
    if NS.RefreshPinButtons then NS.RefreshPinButtons() end
end

function Map.PinNearestForMob(mobName, npcID, objectID, exact)
    if not NS.DB or not mobName then return false end
    local data = NS.DB.GetSpawnData(mobName, npcID, objectID, exact)
    local pMap, px, py = NS.DB.GetPlayerMapCoords()
    local nearest = data and NS.DB.FindNearestSpawn(data, pMap, px, py)
    local dungeons, dungeonZones, nearestDungeon
    if NS.Dungeons then dungeons, dungeonZones = NS.Dungeons.GetTargetLocations(mobName, data, objectID, npcID) end
    if nearest and dungeonZones then
        for zone, dungeon in pairs(dungeonZones) do
            if zone.areaID == nearest.areaID and zone.uiMapID == nearest.uiMapID then nearestDungeon = dungeon; break end
        end
    end
    if nearest and (not nearestDungeon or (nearest.sameZone and CanSetNativeWaypoint(nearest.uiMapID))) then
        return Map.SetWaypoint(nearest.uiMapID, nearest.x, nearest.y, mobName, nearest.yards)
    end

    if dungeons then
        local inInstance = IsInInstance and IsInInstance()
        for _, dungeon in ipairs(nearestDungeon and { nearestDungeon } or dungeons) do
            if not inInstance then
                local entrance = NS.Dungeons.GetEntrance(dungeon)
                if entrance and Map.SetWaypoint(entrance.uiMapID, entrance.x, entrance.y, mobName, nil, (dungeon.name or "Dungeon") .. " entrance") then return true end
            end
        end
        if #dungeons > 0 and NS.ShowDungeonPreview and NS.ShowDungeonPreview(mobName, npcID, objectID, exact) then return true end
    end
    if not data then
        NS.Print("No spawn coordinates found in Questie DB for |cffffd100" .. mobName .. "|r.")
    else
        NS.Print("No map coordinates available for |cffffd100" .. mobName .. "|r.")
    end
    return false
end

-- Finds and pins the absolute nearest spawn across ALL targets in the Watch List
function Map.PinNearestFromWatchList(preferredUiMapID)
    if not NS.DB or not NS.GetWatchList then return false end
    local watchList = NS.GetWatchList()
    if not watchList or #watchList == 0 then
        NS.Print("Your Watch List is empty — add mobs or objects first.")
        return false
    end

    local pMap, px, py = NS.DB.GetPlayerMapCoords()
    local targetMap = (type(preferredUiMapID) == "number" and preferredUiMapID > 0) and preferredUiMapID or pMap
    local bestSameZone = nil
    local bestAny = nil

    for _, name in ipairs(watchList) do
        local data = NS.DB.GetSpawnData and NS.DB.GetSpawnData(name) or NS.DB.GetMobSpawnData(name)
        if data then
            local near = NS.DB.FindNearestSpawn(data, targetMap, (targetMap == pMap) and px or nil, (targetMap == pMap) and py or nil)
            if near then
                near.mobName = name
                if near.sameZone then
                    if not bestSameZone or ((near.dist or 999999) < (bestSameZone.dist or 999999)) then
                        bestSameZone = near
                    end
                elseif not bestAny then
                    bestAny = near
                end
            end
        end
    end

    local chosen = bestSameZone or bestAny
    if not chosen then
        NS.Print("No spawn coordinates found for any target in your Watch List.")
        return false
    end
    return Map.SetWaypoint(chosen.uiMapID, chosen.x, chosen.y, chosen.mobName, chosen.yards)
end

local function ComputeSpawnFocus(zones, preferredUiMapID, pMap, px, py)
    if type(zones) ~= "table" or #zones == 0 then return nil end
    local chosenZone = nil
    if type(preferredUiMapID) == "number" and preferredUiMapID > 0 then
        for _, z in ipairs(zones) do
            if z.uiMapID == preferredUiMapID and z.hasCoords then
                chosenZone = z
                break
            end
        end
    end
    if not chosenZone and type(pMap) == "number" and pMap > 0 then
        for _, z in ipairs(zones) do
            if z.uiMapID == pMap and z.hasCoords then
                chosenZone = z
                break
            end
        end
    end
    if not chosenZone then
        for _, z in ipairs(zones) do
            if z.uiMapID and z.uiMapID > 0 and z.hasCoords then
                chosenZone = z
                break
            end
        end
    end
    if not chosenZone then return nil end

    local pts = (chosenZone.spawns and #chosenZone.spawns > 0) and chosenZone.spawns or (chosenZone.waypoints and chosenZone.waypoints[1]) or {}
    if #pts == 0 then return nil end

    local minX, maxX, minY, maxY = 100, 0, 100, 0
    local bestPt = pts[1]
    local bestDistSq = nil
    for _, pt in ipairs(pts) do
        local x, y = pt[1], pt[2]
        if x < minX then minX = x end
        if x > maxX then maxX = x end
        if y < minY then minY = y end
        if y > maxY then maxY = y end
        if chosenZone.uiMapID == pMap and type(px) == "number" and type(py) == "number" then
            local dx, dy = x - px, y - py
            local dSq = dx * dx + dy * dy
            if not bestDistSq or dSq < bestDistSq then
                bestDistSq = dSq
                bestPt = pt
            end
        end
    end

    local span = math.max(maxX - minX, maxY - minY)
    local fx, fy
    local beaconX, beaconY
    if bestDistSq then
        -- Focus on nearest spawn when player is in the same zone
        fx, fy = bestPt[1], bestPt[2]
        beaconX, beaconY = bestPt[1], bestPt[2]
    else
        fx, fy = (minX + maxX) * 0.5, (minY + maxY) * 0.5
        -- Only show the pulsing focus ring on a REAL spawn coordinate (never empty midpoint terrain!)
        if #pts == 1 then
            beaconX, beaconY = pts[1][1], pts[1][2]
        elseif span <= 14 then
            local nearPt, nearD = pts[1], nil
            for _, pt in ipairs(pts) do
                local dx, dy = pt[1] - fx, pt[2] - fy
                local d2 = dx * dx + dy * dy
                if not nearD or d2 < nearD then
                    nearD = d2
                    nearPt = pt
                end
            end
            beaconX, beaconY = nearPt[1], nearPt[2]
        end
    end
    -- Recommend tight zoom for single/clustered spawns, wider for zone-wide spawns
    local zoomFrac
    if span <= 8 then
        zoomFrac = 0.78
    elseif span <= 22 then
        zoomFrac = 0.55
    elseif span <= 45 then
        zoomFrac = 0.35
    else
        zoomFrac = 0.20
    end
    return chosenZone.uiMapID, fx, fy, zoomFrac, span, beaconX, beaconY
end

local function PanAndZoomWorldMap(uiMapID, normX, normY, zoomFrac, span)
    if not WorldMapFrame or not WorldMapFrame:IsShown() then return end

    -- Direct OpenMap integration: smoothly glides OpenMap's stitched Azeroth right into minimap terrain detail!
    if IsOpenMapStitched() and OpenMapAPI.WorldFromMap and OpenMapAPI.ShowWorld then
        local okW, u, v = pcall(OpenMapAPI.WorldFromMap, uiMapID, normX, normY)
        if okW and type(u) == "number" and type(v) == "number" then
            local omZoom = 26
            if span and span > 45 then
                omZoom = 10
            elseif span and span > 22 then
                omZoom = 16
            elseif span and span > 8 then
                omZoom = 22
            end
            local okShow, shown = pcall(OpenMapAPI.ShowWorld, u, v, omZoom)
            if okShow and shown then
                return
            end
        end
    end

    if WorldMapFrame.GetMapID and WorldMapFrame:GetMapID() ~= uiMapID then return end
    local sc = WorldMapFrame.ScrollContainer
    if not sc then return end

    local minScale = (sc.GetMinScale and sc:GetMinScale()) or 1
    local maxScale = (sc.GetMaxScale and sc:GetMaxScale()) or (minScale * 2.5)
    if maxScale <= minScale then maxScale = minScale * 2.0 end
    local frac = math.max(0.15, math.min(0.95, zoomFrac or 0.65))
    local targetScale = minScale + (maxScale - minScale) * frac

    local nx = math.max(0.02, math.min(0.98, normX or 0.5))
    local ny = math.max(0.02, math.min(0.98, normY or 0.5))

    if sc.InstantPanAndZoom then
        pcall(sc.InstantPanAndZoom, sc, targetScale, nx, ny)
    else
        if sc.SetZoomTarget then pcall(sc.SetZoomTarget, sc, targetScale) end
        if sc.SetPanTarget then pcall(sc.SetPanTarget, sc, nx, ny) end
    end
end

function Map.OpenWorldMapToMob(mobName, npcID, preferredUiMapID, objectID, focusX, focusY, exact)
    local targetMap = preferredUiMapID
    local fx, fy, zoomFrac, spawnSpan = focusX, focusY, 0.72, 6
    local beaconX, beaconY = nil, nil
    local pMap, px, py
    if NS.DB and NS.DB.GetPlayerMapCoords then
        pMap, px, py = NS.DB.GetPlayerMapCoords()
    end

    if NS.DB and mobName then
        local data = NS.DB.GetSpawnData and NS.DB.GetSpawnData(mobName, npcID, objectID, exact) or NS.DB.GetMobSpawnData(mobName, npcID, exact)
        if data and data.zones then
            local zMap, cx, cy, zf, sp, bx, by = ComputeSpawnFocus(data.zones, preferredUiMapID, pMap, px, py)
            if zMap then
                if targetMap and targetMap ~= zMap then
                    -- Provided preferredUiMapID did not match any spawn zone (e.g. player on another continent)
                    fx, fy = nil, nil
                end
                targetMap = zMap
                spawnSpan = sp or spawnSpan
                beaconX, beaconY = bx, by
                if not fx or not fy then
                    fx, fy = cx, cy
                    zoomFrac = zf
                end
            end
        end
        if not fx and NS.ShowDungeonPreview and NS.ShowDungeonPreview(mobName, npcID, objectID, exact) then
            return true
        end
    elseif NS.DB and NS.GetWatchList then
        -- Watch List mode: focus on nearest watched spawn in preferred/player zone
        local list = NS.GetWatchList()
        if list and #list > 0 then
            local allZones = {}
            for _, name in ipairs(list) do
                local data = NS.DB.GetSpawnData and NS.DB.GetSpawnData(name) or NS.DB.GetMobSpawnData(name)
                if data and data.zones then
                    for _, z in ipairs(data.zones) do
                        if z.uiMapID and z.uiMapID > 0 and z.hasCoords then
                            allZones[#allZones + 1] = z
                        end
                    end
                end
            end
            local zMap, cx, cy, zf, sp, bx, by = ComputeSpawnFocus(allZones, preferredUiMapID, pMap, px, py)
            if zMap then
                if targetMap and targetMap ~= zMap then
                    fx, fy = nil, nil
                end
                targetMap = zMap
                spawnSpan = sp or spawnSpan
                beaconX, beaconY = bx, by
                if not fx or not fy then
                    fx, fy = cx, cy
                    zoomFrac = zf
                end
            end
        end
    end

    if not WorldMapFrame then return end
    if not WorldMapFrame:IsShown() then
        if ToggleWorldMap then
            pcall(ToggleWorldMap)
        elseif ShowUIPanel then
            pcall(ShowUIPanel, WorldMapFrame)
        else
            WorldMapFrame:Show()
        end
    end
    -- Only call SetMapID when OpenMap isn't stitched (OpenMap manages its own stitched host map via ShowWorld)
    if targetMap and targetMap > 0 and WorldMapFrame.SetMapID and not IsOpenMapStitched() then
        pcall(WorldMapFrame.SetMapID, WorldMapFrame, targetMap)
    end

    -- Auto-zoom & pan World Map (or glide OpenMap!) directly onto the spawn point; only place the pulsing ring on a real spawn!
    if targetMap and targetMap > 0 and type(fx) == "number" and type(fy) == "number" then
        if type(beaconX) == "number" and type(beaconY) == "number" then
            worldFocusTarget = { uiMapID = targetMap, x = beaconX, y = beaconY, expires = (GetTime and GetTime() or 0) + 5.0 }
        else
            worldFocusTarget = nil
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.06, function()
                PanAndZoomWorldMap(targetMap, fx / 100, fy / 100, zoomFrac, spawnSpan)
                worldDirty = true
            end)
        else
            PanAndZoomWorldMap(targetMap, fx / 100, fy / 100, zoomFrac, spawnSpan)
        end
    end

    Map.RefreshPins()
end

--------------------------------------------------------------------------------
-- Soft, Distinct Sniper Target Reticle Helper (Crosshair + Soft Aura for Mobs,
-- Glowing Square for Objects — unmistakably distinct from round player markers)
--------------------------------------------------------------------------------
local function SetPinDisplaySize(pin, sz)
    if not pin or not sz then return end
    sz = math.max(0.15, sz)
    pin:SetSize(sz, sz)
    if pin.halo then
        pin.halo:SetSize(sz * 1.55, sz * 1.55)
    end
    if pin.tickHShadow then
        pin.tickHShadow:SetSize(sz * 1.20, sz * 0.22)
        pin.tickVShadow:SetSize(sz * 0.22, sz * 1.20)
    end
    if pin.tickH then
        pin.tickH:SetSize(sz * 1.10, sz * 0.13)
        pin.tickV:SetSize(sz * 0.13, sz * 1.10)
    end
    local isObj = pin._isObject
    if pin.shadow then
        local sh = isObj and (sz * 0.76) or (sz * 0.60)
        pin.shadow:SetSize(sh, sh)
    end
    if pin.fill then
        local fl = isObj and (sz * 0.56) or (sz * 0.44)
        pin.fill:SetSize(fl, fl)
    end
    if pin.core then
        local cr = isObj and (sz * 0.18) or (sz * 0.16)
        pin.core:SetSize(cr, cr)
    end
end

local function CreateSniperDotPin(parent, size)
    local btn = CreateFrame("Button", nil, parent)

    -- Soft feathered 4-point outer aura (additive glow, zero harsh black ring)
    local halo = btn:CreateTexture(nil, "BACKGROUND")
    halo:SetPoint("CENTER", btn, "CENTER", 0, 0)
    halo:SetTexture(STAR_GLOW_TEX)
    if halo.SetBlendMode then halo:SetBlendMode("ADD") end
    btn.halo = halo

    -- Subtle dark backing behind crosshair ticks for contrast over bright terrain
    local tickHShadow = btn:CreateTexture(nil, "BORDER")
    tickHShadow:SetPoint("CENTER", btn, "CENTER", 0, 0)
    tickHShadow:SetTexture(WHITE8X8)
    tickHShadow:SetVertexColor(0.04, 0.05, 0.08, 0.42)
    btn.tickHShadow = tickHShadow

    local tickVShadow = btn:CreateTexture(nil, "BORDER")
    tickVShadow:SetPoint("CENTER", btn, "CENTER", 0, 0)
    tickVShadow:SetTexture(WHITE8X8)
    tickVShadow:SetVertexColor(0.04, 0.05, 0.08, 0.42)
    btn.tickVShadow = tickVShadow

    -- Subtle soft rim around the center jewel
    local shadow = btn:CreateTexture(nil, "BORDER")
    shadow:SetPoint("CENTER", btn, "CENTER", 0, 0)
    shadow:SetTexture(CIRCLE_TEX)
    shadow:SetVertexColor(0.05, 0.06, 0.09, 0.58)
    btn.shadow = shadow

    -- Crisp hairline sniper crosshair ticks (+) — makes targets instantly distinct from round player dots
    local tickH = btn:CreateTexture(nil, "ARTWORK")
    tickH:SetPoint("CENTER", btn, "CENTER", 0, 0)
    tickH:SetTexture(WHITE8X8)
    btn.tickH = tickH

    local tickV = btn:CreateTexture(nil, "ARTWORK")
    tickV:SetPoint("CENTER", btn, "CENTER", 0, 0)
    tickV:SetTexture(WHITE8X8)
    btn.tickV = tickV

    -- Soft luminous center jewel
    local fill = btn:CreateTexture(nil, "ARTWORK", nil, 2)
    fill:SetPoint("CENTER", btn, "CENTER", 0, 0)
    fill:SetTexture(CIRCLE_TEX)
    btn.fill = fill

    -- Tiny pinpoint glint
    local core = btn:CreateTexture(nil, "OVERLAY")
    core:SetPoint("CENTER", btn, "CENTER", 0, 0)
    core:SetTexture(CIRCLE_TEX)
    core:SetVertexColor(1, 1, 1, 0.88)
    btn.core = core

    SetPinDisplaySize(btn, size or 11)
    return btn
end

local function SetPinStyle(pin, r, g, b, alpha, isObject)
    local a = alpha or 0.90
    pin._isObject = isObject and true or false
    pin._rgb = { r, g, b }
    pin._alpha = a
    local tex = isObject and WHITE8X8 or CIRCLE_TEX
    pin.shadow:SetTexture(tex)
    pin.fill:SetTexture(tex)
    pin.core:SetTexture(tex)
    if pin.halo then
        pin.halo:SetVertexColor(r, g, b, a * 0.18)
    end
    pin.fill:SetVertexColor(r, g, b, a * 0.85)
    pin.shadow:SetVertexColor(0.05, 0.06, 0.09, a * 0.52)
    pin.core:SetVertexColor(0.95, 0.96, 0.98, a * 0.42)
    if pin.tickH then
        if isObject then
            pin.tickH:Hide()
            pin.tickV:Hide()
            pin.tickHShadow:Hide()
            pin.tickVShadow:Hide()
        else
            pin.tickH:SetVertexColor(r, g, b, a * 0.72)
            pin.tickV:SetVertexColor(r, g, b, a * 0.72)
            pin.tickHShadow:SetVertexColor(0.04, 0.05, 0.08, a * 0.38)
            pin.tickVShadow:SetVertexColor(0.04, 0.05, 0.08, a * 0.38)
            pin.tickH:Show()
            pin.tickV:Show()
            pin.tickHShadow:Show()
            pin.tickVShadow:Show()
        end
    end
    if pin._baseSize then
        SetPinDisplaySize(pin, pin._baseSize)
    end
end

local function SetPinHovered(pin, hovered)
    if not pin then return end
    local base = pin._baseSize or 11
    SetPinDisplaySize(pin, hovered and (base * 1.30) or base)
    if pin.halo and pin._rgb then
        local c = pin._rgb
        local a = pin._alpha or 0.90
        pin.halo:SetVertexColor(c[1], c[2], c[3], hovered and (a * 0.42) or (a * 0.18))
    end
end

local function GetLocalPlayerNameTag()
    local myName = (NS.GetBestUnitName and NS.GetBestUnitName("player")) or (UnitName and UnitName("player")) or "You"
    if (issecretvalue and issecretvalue(myName)) or type(myName) ~= "string" or myName == "" then myName = "You" end
    local _, cls
    if UnitClass then _, cls = UnitClass("player") end
    if issecretvalue and issecretvalue(cls) then cls = nil end
    local hex = "|cff44ff88"
    if cls and RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls] then
        local c = RAID_CLASS_COLORS[cls]
        hex = string.format("|cff%02x%02x%02x", math.floor((c.r or 1) * 255), math.floor((c.g or 1) * 255), math.floor((c.b or 1) * 255))
    end
    return hex .. myName .. "|r"
end

function Map.AddQuestProgressLines(tooltip, quests, showStatus)
    if not quests or #quests == 0 then return end
    local limit = showStatus and 5 or 3
    local selfTag = nil
    for i = 1, math.min(#quests, limit) do
        local q = quests[i]
        local lvlPrefix = (q.level and q.level > 0) and string.format("[%d] ", q.level) or ""
        local tag = ""
        if q.isPartyOnly then
            tag = " |cff66ccff(Party)|r"
        elseif showStatus and q.status then
            local color = q.status == "Not in quest log" and "|cffaaaaaa" or (q.allFinished or q.status == "Turned in") and "|cff33ee66" or "|cff66ccff"
            tag = " " .. color .. "(" .. q.status .. ")|r"
        elseif q.allFinished then
            tag = " |cff33ee66(Complete)|r"
        end
        tooltip:AddLine(lvlPrefix .. (q.title or "Quest") .. tag, 1, 0.82, 0)
        local hasTeammates = q.teammates and #q.teammates > 0
        if hasTeammates and not selfTag then
            selfTag = GetLocalPlayerNameTag()
        end
        for _, obj in ipairs(q.objectives or {}) do
            local r, g, b = 0.92, 0.94, 0.96
            if obj.finished then r, g, b = 0.35, 0.92, 0.45 end
            if hasTeammates and tooltip.AddDoubleLine then
                tooltip:AddDoubleLine("  - " .. obj.text, selfTag, r, g, b, 1, 1, 1)
            else
                tooltip:AddLine("  - " .. obj.text, r, g, b)
            end
        end
        if hasTeammates then
            for j = 1, math.min(#q.teammates, 6) do
                local tm = q.teammates[j]
                local nameTag = (tm.color or "|cffaaccee") .. (tm.player or "Party") .. "|r"
                local progCol = tm.finished and "|cff55dd66" or "|cffffd888"
                local indent = q.isPartyOnly and "  - " or "    • "
                tooltip:AddDoubleLine(indent .. progCol .. (tm.text or "") .. "|r", nameTag,
                    0.85, 0.85, 0.85, 1, 1, 1)
            end
        end
    end
    if showStatus and #quests > limit then tooltip:AddLine(string.format("%d more linked quests", #quests - limit), 0.67, 0.67, 0.67) end
end

local function AppendQuestProgressToTooltip(tooltip, targetName, npcID, objectID)
    if not tooltip or not targetName or not NS.DB or not NS.DB.GetActiveQuestProgressForTarget then return end
    Map.AddQuestProgressLines(tooltip, NS.DB.GetActiveQuestProgressForTarget(targetName, npcID, objectID))
end

--------------------------------------------------------------------------------
-- World Map Overlay & Legend Bar
--------------------------------------------------------------------------------
local function AcquireWorldPin(idx)
    local pin = worldPinPool[idx]
    if pin then return pin end
    pin = CreateSniperDotPin(worldOverlay, 12)
    pin:SetFrameLevel(WORLD_PIN_LEVEL)
    pin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pin:SetScript("OnEnter", function(self)
        local d = self._data
        if not d then return end
        SetPinHovered(self, true)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local r, g, b = d.r, d.g, d.b
        local tag = d.isSpot and " |cff66ccff[Location]|r"
            or (d.isObject and " |cff44ffcc[Object]|r" or (NS.DB and NS.DB.GetMobRankTag(d.mobName) or ""))
        GameTooltip:AddLine(d.mobName .. tag, r, g, b)
        local distStr = ""
        if NS.DB and NS.DB.GetPlayerMapCoords and NS.DB.ComputeDistanceYards then
            local pMap, px, py = NS.DB.GetPlayerMapCoords()
            if pMap == d.uiMapID and px and py then
                local yds = NS.DB.ComputeDistanceYards(d.uiMapID, px, py, d.x, d.y)
                if yds then
                    distStr = string.format(" (~%d yds)", yds)
                end
            end
        end
        GameTooltip:AddLine(string.format("Coords: %.1f, %.1f%s", d.x, d.y, distStr), 1, 1, 1)
        if d.clusterCount and d.clusterCount > 1 then
            GameTooltip:AddLine(string.format("%d nearby spawn points (%d total in zone)", d.clusterCount, d.zoneTotal), 0.78, 0.85, 0.92)
        else
            GameTooltip:AddLine(string.format("%d spawn point(s) in zone", d.zoneTotal), 0.78, 0.85, 0.92)
        end
        AppendQuestProgressToTooltip(GameTooltip, d.mobName, d.npcID, d.objectID)
        GameTooltip:AddLine("Left-Click: Set 3D Waypoint", 0.2, 1, 0.5)
        GameTooltip:AddLine("Right-Click: Hide this mob on map", 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function(self)
        SetPinHovered(self, false)
        GameTooltip:Hide()
    end)
    pin:SetScript("OnClick", function(self, button)
        local d = self._data
        if not d then return end
        if button == "LeftButton" then
            if activePinnedSpot and Map.IsMobPinned(d.mobName)
                and activePinnedSpot.uiMapID == d.uiMapID
                and math.abs(activePinnedSpot.x - d.x) < 0.25
                and math.abs(activePinnedSpot.y - d.y) < 0.25 then
                Map.ClearWaypoint()
            else
                Map.SetWaypoint(d.uiMapID, d.x, d.y, d.mobName)
            end
        elseif button == "RightButton" then
            local lower = string.lower(d.mobName)
            hiddenMobs[lower] = true
            worldDirty = true
            RefreshMinimapPins()
        end
    end)
    worldPinPool[idx] = pin
    return pin
end

local function AcquireWorldLine(idx)
    local line = worldLinePool[idx]
    if line then return line end
    line = worldOverlay:CreateLine(nil, "ARTWORK")
    worldLinePool[idx] = line
    return line
end

local function HideAllWorldGraphics()
    for i = 1, worldActivePins do
        worldPinPool[i]:Hide()
    end
    worldActivePins = 0
    for i = 1, worldActiveLines do
        worldLinePool[i]:Hide()
    end
    worldActiveLines = 0
    if worldSpotFrame then
        worldSpotFrame:Hide()
    end
    if worldFocusBeacon then
        worldFocusBeacon:Hide()
    end
end

local function DrawDashedSegment(parent, acquireLineFn, x1, y1, x2, y2, dashLen, gapLen, thickness, r, g, b, alpha, maxDashes)
    local dx = x2 - x1
    local dy = y2 - y1
    local total = math.sqrt(dx * dx + dy * dy)
    if total < 0.5 then return end

    local step = dashLen + gapLen
    if total <= dashLen * 1.4 or step <= 0 then
        local line = acquireLineFn()
        line:SetColorTexture(r, g, b, alpha)
        line:SetThickness(thickness)
        line:SetStartPoint("TOPLEFT", parent, x1, -y1)
        line:SetEndPoint("TOPLEFT", parent, x2, -y2)
        line:Show()
        return
    end

    local ux, uy = dx / total, dy / total
    local dist = 0
    local drawn = 0
    local limit = maxDashes or 18
    while dist < total and drawn < limit do
        local segEnd = math.min(total, dist + dashLen)
        local line = acquireLineFn()
        line:SetColorTexture(r, g, b, alpha)
        line:SetThickness(thickness)
        line:SetStartPoint("TOPLEFT", parent, x1 + ux * dist, -(y1 + uy * dist))
        line:SetEndPoint("TOPLEFT", parent, x1 + ux * segEnd, -(y1 + uy * segEnd))
        line:Show()
        dist = dist + step
        drawn = drawn + 1
    end
end

local STRATA_RANK = {
    BACKGROUND = 1,
    LOW = 2,
    MEDIUM = 3,
    HIGH = 4,
    DIALOG = 5,
    FULLSCREEN = 6,
    FULLSCREEN_DIALOG = 7,
    TOOLTIP = 8,
}

local function ResolveWorldChromeStrata()
    local best = "HIGH"
    local bestRank = STRATA_RANK[best]
    if WorldMapFrame then
        if WorldMapFrame.GetFrameStrata then
            local s = WorldMapFrame:GetFrameStrata()
            if s and (STRATA_RANK[s] or 0) > bestRank then
                best = s
                bestRank = STRATA_RANK[s]
            end
        end
        local border = WorldMapFrame.BorderFrame
        if border and border.GetFrameStrata then
            local s = border:GetFrameStrata()
            if s and (STRATA_RANK[s] or 0) > bestRank then
                best = s
                bestRank = STRATA_RANK[s]
            end
        end
    end
    return best
end

local function LayoutWorldMapChrome()
    if not WorldMapFrame then return end
    local strata = ResolveWorldChromeStrata()
    local border = WorldMapFrame.BorderFrame
    local mapArea = WorldMapFrame.ScrollContainer or border or WorldMapFrame
    local scLevel = (WorldMapFrame.ScrollContainer and WorldMapFrame.ScrollContainer.GetFrameLevel)
        and WorldMapFrame.ScrollContainer:GetFrameLevel() or 0
    local borderLevel = (border and border.GetFrameLevel) and border:GetFrameLevel() or 0
    local isMax = WorldMapFrame.IsMaximized and WorldMapFrame:IsMaximized() or false

    if worldTogglePill then
        if worldTogglePill.SetFrameStrata then
            worldTogglePill:SetFrameStrata(strata)
        end
        if worldTogglePill.SetFrameLevel then
            worldTogglePill:SetFrameLevel(math.min(9960, math.max(2260, borderLevel + 50, scLevel + 9350)))
        end
        worldTogglePill:ClearAllPoints()
        if isMax then
            -- Full-screen: sit cleanly inside the top-right of the map canvas, clear of top bar / X
            worldTogglePill:SetPoint("TOPRIGHT", mapArea, "TOPRIGHT", -10, -10)
        else
            -- Windowed: sit cleanly ABOVE the top-right roof of the map window, never overlapping Search Quest Log / OpenMap / X
            local container = border or WorldMapFrame
            worldTogglePill:SetPoint("BOTTOMRIGHT", container, "TOPRIGHT", -4, 4)
        end
    end

    if worldLegend then
        if worldLegend.SetFrameStrata then
            worldLegend:SetFrameStrata(strata)
        end
        if worldLegend.SetFrameLevel then
            worldLegend:SetFrameLevel(math.min(9955, math.max(2250, scLevel + 9340)))
        end
        worldLegend:ClearAllPoints()
        if isMax and worldTogglePill then
            worldLegend:SetPoint("TOPRIGHT", worldTogglePill, "BOTTOMRIGHT", 0, -6)
        else
            -- Dock inside the map viewport's top-right (left of Quest Log / search boxes)
            worldLegend:SetPoint("TOPRIGHT", mapArea, "TOPRIGHT", -10, -44)
        end
    end
end

local function EnsureWorldTogglePill()
    if worldTogglePill or not WorldMapFrame then return end
    local pill = CreateFrame("Button", "MobSniperWorldMapToggle", WorldMapFrame, "BackdropTemplate")
    pill:SetSize(134, 22)
    if pill.SetClampedToScreen then pill:SetClampedToScreen(true) end
    pill:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    pill:SetBackdrop(FLAT_BACKDROP)
    pill:SetBackdropColor(0.055, 0.060, 0.075, 0.95)
    pill:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)

    local dot = pill:CreateTexture(nil, "OVERLAY")
    dot:SetSize(8, 8)
    dot:SetPoint("LEFT", pill, "LEFT", 7, 0)
    dot:SetTexture(CIRCLE_TEX)
    pill.dot = dot

    local fs = pill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", dot, "RIGHT", 6, 0)
    fs:SetPoint("RIGHT", pill, "RIGHT", -6, 0)
    fs:SetJustifyH("LEFT")
    pill.text = fs

    pill:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            if NS.ToggleMainFrame then NS.ToggleMainFrame() end
            return
        end
        if not MobSniperDB then return end
        local list = NS.GetWatchList and NS.GetWatchList()
        if not list or #list == 0 then
            if NS.ToggleMainFrame then NS.ToggleMainFrame() end
            return
        end
        MobSniperDB.showMapPins = not MobSniperDB.showMapPins
        Map.RefreshPins()
        if NS.RefreshOptionCheckboxes then NS.RefreshOptionCheckboxes() end
        if OpenMapAPI and OpenMapAPI.RefreshMenuToggles then
            pcall(OpenMapAPI.RefreshMenuToggles)
        end
    end)
    pill:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(0.15, 0.95, 0.45, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("MobSniper World Map Overlay", 0.15, 0.95, 0.45)
        GameTooltip:AddLine("Left-Click: Toggle spawn pins & patrol routes", 1, 1, 1)
        GameTooltip:AddLine("Right-Click: Open MobSniper window", 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end)
    pill:SetScript("OnLeave", function(self)
        if MobSniperDB and MobSniperDB.showMapPins then
            self:SetBackdropBorderColor(0.15, 0.95, 0.45, 0.75)
        else
            self:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
        end
        GameTooltip:Hide()
    end)

    pill:Hide()
    worldTogglePill = pill
    LayoutWorldMapChrome()
end

local function UpdateWorldTogglePill(watchCount)
    EnsureWorldTogglePill()
    if not worldTogglePill then return end
    if not WorldMapFrame or not WorldMapFrame:IsShown() then
        worldTogglePill:Hide()
        return
    end
    LayoutWorldMapChrome()
    local count = watchCount or 0
    local on = MobSniperDB and MobSniperDB.showMapPins
    if count == 0 then
        worldTogglePill.dot:SetVertexColor(0.45, 0.55, 0.65, 1)
        worldTogglePill.text:SetText("|cff00ff88MobSniper|r |cff888888(0)|r")
        worldTogglePill:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
    elseif on then
        worldTogglePill.dot:SetVertexColor(0.15, 0.95, 0.45, 1)
        worldTogglePill.text:SetText(string.format("|cff00ff88MobSniper|r: ON (%d)", count))
        worldTogglePill:SetBackdropBorderColor(0.15, 0.95, 0.45, 0.75)
    else
        worldTogglePill.dot:SetVertexColor(0.55, 0.55, 0.60, 1)
        worldTogglePill.text:SetText("|cffaaaaaaMobSniper: OFF|r")
        worldTogglePill:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
    end
    worldTogglePill:Show()
end

local function EnsureWorldLegend()
    if worldLegend or not WorldMapFrame then return end
    EnsureWorldTogglePill()
    local lg = CreateFrame("Frame", "MobSniperWorldMapLegend", WorldMapFrame, "BackdropTemplate")
    lg:SetWidth(252)
    lg:SetHeight(48)
    if lg.SetClampedToScreen then lg:SetClampedToScreen(true) end
    lg:SetBackdrop(FLAT_BACKDROP)
    lg:SetBackdropColor(0.055, 0.060, 0.075, 0.92)
    lg:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)

    local accent = lg:CreateTexture(nil, "OVERLAY")
    accent:SetHeight(2)
    accent:SetPoint("TOPLEFT", lg, "TOPLEFT", 1, -1)
    accent:SetPoint("TOPRIGHT", lg, "TOPRIGHT", -1, -1)
    accent:SetColorTexture(0.15, 0.95, 0.45, 1)

    local hdr = lg:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hdr:SetPoint("TOPLEFT", lg, "TOPLEFT", 8, -7)
    hdr:SetText("|cff00ff88Zone Spawns|r")
    lg.header = hdr

    -- Clean 1-click None / All toggle in header (per-mob Go & Pin buttons live directly on each mob row)
    local toggleAllBtn = CreateFrame("Button", nil, lg, "BackdropTemplate")
    toggleAllBtn:SetSize(44, 16)
    toggleAllBtn:SetPoint("TOPRIGHT", lg, "TOPRIGHT", -6, -5)
    toggleAllBtn:SetBackdrop(FLAT_BACKDROP)
    toggleAllBtn:SetBackdropColor(0.12, 0.13, 0.16, 1)
    toggleAllBtn:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
    local tfs = toggleAllBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tfs:SetPoint("CENTER")
    tfs:SetText("None")
    toggleAllBtn.text = tfs
    toggleAllBtn:SetScript("OnClick", function(self)
        local entries = lg._entries
        if not entries or #entries == 0 then return end
        local anyVisible = false
        for _, info in ipairs(entries) do
            if not hiddenMobs[string.lower(info.mobName)] then
                anyVisible = true
                break
            end
        end
        for _, info in ipairs(entries) do
            local lower = string.lower(info.mobName)
            if anyVisible then
                hiddenMobs[lower] = true
            else
                hiddenMobs[lower] = nil
            end
        end
        worldDirty = true
        RefreshMinimapPins()
    end)
    toggleAllBtn:SetScript("OnEnter", function(self)
        self:SetBackdropBorderColor(0.15, 0.95, 0.45, 1)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(self.text:GetText() == "None" and "Unselect All" or "Select All", 0.15, 0.95, 0.45)
        GameTooltip:AddLine("Quickly hide or show all mobs listed in this zone.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    toggleAllBtn:SetScript("OnLeave", function(self)
        self:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
        GameTooltip:Hide()
    end)
    lg.toggleAllBtn = toggleAllBtn

    lg.rows = {}
    lg:Hide()
    worldLegend = lg
    LayoutWorldMapChrome()
end

local function UpdateWorldLegend(entries, uiMapID)
    EnsureWorldLegend()
    if not worldLegend then return end
    if not MobSniperDB or not MobSniperDB.showMapPins or #entries == 0 then
        worldLegend:Hide()
        return
    end
    LayoutWorldMapChrome()
    worldLegend._entries = entries

    local anyVisible = false
    for _, info in ipairs(entries) do
        if not hiddenMobs[string.lower(info.mobName)] then
            anyVisible = true
            break
        end
    end
    if worldLegend.toggleAllBtn and worldLegend.toggleAllBtn.text then
        worldLegend.toggleAllBtn.text:SetText(anyVisible and "None" or "All")
    end

    local maxShow = math.min(#entries, 8)
    for i = 1, maxShow do
        local info = entries[i]
        local row = worldLegend.rows[i]
        if not row then
            row = CreateFrame("Button", nil, worldLegend)
            row:SetSize(240, 18)
            row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

            row.bg = row:CreateTexture(nil, "BACKGROUND")
            row.bg:SetAllPoints()
            row.bg:SetColorTexture(1, 1, 1, 0)

            row.dot = row:CreateTexture(nil, "OVERLAY")
            row.dot:SetSize(9, 9)
            row.dot:SetPoint("LEFT", row, "LEFT", 2, 0)
            row.dot:SetTexture(CIRCLE_TEX)

            local pinBtn = CreateFrame("Button", nil, row, "BackdropTemplate")
            pinBtn:SetSize(34, 15)
            pinBtn:SetPoint("RIGHT", row, "RIGHT", -1, 0)
            pinBtn:SetBackdrop(FLAT_BACKDROP)
            pinBtn:SetBackdropColor(0.11, 0.12, 0.15, 0.95)
            pinBtn:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
            local pinFs = pinBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            pinFs:SetPoint("CENTER")
            pinFs:SetText("Pin")
            pinBtn.text = pinFs
            pinBtn:SetScript("OnEnter", function(selfBtn)
                selfBtn:SetBackdropBorderColor(0.15, 0.95, 0.45, 1)
                local d = selfBtn._info
                if not d then return end
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                if Map.IsMobPinned(d.mobName) then
                    GameTooltip:AddLine("Unpin " .. d.mobName, 1, 0.65, 0.25)
                    GameTooltip:AddLine("Removes the active 3D waypoint pin.", 1, 1, 1)
                else
                    GameTooltip:AddLine("Pin Nearest " .. d.mobName, 0.15, 0.95, 0.45)
                    GameTooltip:AddLine("Drops a 3D waypoint to the closest spawn.", 1, 1, 1)
                end
                GameTooltip:Show()
            end)
            pinBtn:SetScript("OnLeave", function(selfBtn)
                local d = selfBtn._info
                if d and Map.IsMobPinned(d.mobName) then
                    selfBtn:SetBackdropBorderColor(0.15, 0.95, 0.45, 0.85)
                else
                    selfBtn:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
                end
                GameTooltip:Hide()
            end)
            pinBtn:SetScript("OnClick", function(selfBtn)
                local d = selfBtn._info
                if not d then return end
                if Map.IsMobPinned(d.mobName) then
                    Map.ClearWaypoint()
                else
                    Map.PinNearestForMob(d.mobName, d.npcID, d.objectID, d.exact)
                end
            end)
            row.pinBtn = pinBtn

            local goBtn = CreateFrame("Button", nil, row, "BackdropTemplate")
            goBtn:SetSize(24, 15)
            goBtn:SetPoint("RIGHT", pinBtn, "LEFT", -2, 0)
            goBtn:SetBackdrop(FLAT_BACKDROP)
            goBtn:SetBackdropColor(0.11, 0.12, 0.15, 0.95)
            goBtn:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
            local goFs = goBtn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            goFs:SetPoint("CENTER")
            goFs:SetText("Go")
            goBtn:SetScript("OnEnter", function(selfBtn)
                selfBtn:SetBackdropBorderColor(0.25, 0.85, 1.0, 1)
                local d = selfBtn._info
                if not d then return end
                GameTooltip:SetOwner(selfBtn, "ANCHOR_TOP")
                GameTooltip:AddLine("Focus " .. d.mobName, 0.25, 0.85, 1.0)
                GameTooltip:AddLine("Zooms & centers the World Map onto this mob's spawns.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            goBtn:SetScript("OnLeave", function(selfBtn)
                selfBtn:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
                GameTooltip:Hide()
            end)
            goBtn:SetScript("OnClick", function(selfBtn)
                local d = selfBtn._info
                if d then
                    hiddenMobs[string.lower(d.mobName)] = nil
                    worldDirty = true
                    Map.OpenWorldMapToMob(d.mobName, d.npcID, d.uiMapID or worldShownMapId, d.objectID, nil, nil, d.exact)
                end
            end)
            row.goBtn = goBtn

            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.text:SetPoint("LEFT", row.dot, "RIGHT", 6, 0)
            row.text:SetPoint("RIGHT", goBtn, "LEFT", -4, 0)
            row.text:SetJustifyH("LEFT")
            row.text:SetWordWrap(false)

            worldLegend.rows[i] = row
        end

        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", worldLegend, "TOPLEFT", 6, -24 - (i - 1) * 19)
        row.dot:SetTexture(info.isObject and WHITE8X8 or CIRCLE_TEX)
        local mobLower = string.lower(info.mobName)
        local isShown = not hiddenMobs[mobLower]
        row.dot:SetVertexColor(info.r, info.g, info.b, isShown and 1 or 0.35)
        row.text:SetAlpha(isShown and 1 or 0.40)
        row.bg:SetColorTexture(info.r, info.g, info.b, isShown and 0.12 or 0)
        row.text:SetText(string.format("%s |cff999999(%d)|r", info.mobName, info.spawnCount))
        row.pinBtn._info = info
        row.goBtn._info = info
        local isPinned = Map.IsMobPinned(info.mobName)
        if row.pinBtn.text then
            row.pinBtn.text:SetText(isPinned and "|cff22ff77Unpin|r" or "Pin")
        end
        if isPinned then
            row.pinBtn:SetBackdropBorderColor(0.15, 0.95, 0.45, 0.85)
        else
            row.pinBtn:SetBackdropBorderColor(0.26, 0.28, 0.34, 1)
        end
        row:SetScript("OnClick", function(_, btn)
            if btn == "RightButton" then
                if Map.IsMobPinned(info.mobName) then
                    Map.ClearWaypoint()
                else
                    Map.PinNearestForMob(info.mobName, info.npcID, info.objectID)
                end
            elseif IsShiftKeyDown and IsShiftKeyDown() then
                -- Shift+Left-Click: solo this mob (or show all if already soloed)
                local othersVisible = false
                for _, other in ipairs(entries) do
                    local ol = string.lower(other.mobName)
                    if ol ~= mobLower and not hiddenMobs[ol] then
                        othersVisible = true
                        break
                    end
                end
                if othersVisible or hiddenMobs[mobLower] then
                    for _, other in ipairs(entries) do
                        local ol = string.lower(other.mobName)
                        hiddenMobs[ol] = (ol ~= mobLower) and true or nil
                    end
                else
                    for _, other in ipairs(entries) do
                        hiddenMobs[string.lower(other.mobName)] = nil
                    end
                end
                worldDirty = true
                RefreshMinimapPins()
            else
                -- Left-Click: toggle this mob ON / OFF independently (allows unselecting all)
                if hiddenMobs[mobLower] then
                    hiddenMobs[mobLower] = nil
                else
                    hiddenMobs[mobLower] = true
                end
                worldDirty = true
                RefreshMinimapPins()
            end
        end)
        row:SetScript("OnEnter", function(self)
            self.bg:SetColorTexture(info.r, info.g, info.b, 0.24)
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:AddLine(info.mobName, info.r, info.g, info.b)
            AppendQuestProgressToTooltip(GameTooltip, info.mobName, info.npcID, info.objectID)
            GameTooltip:AddLine(hiddenMobs[mobLower] and "Left-Click: Show on map" or "Left-Click: Hide on map", 1, 1, 1)
            GameTooltip:AddLine("Shift+Left-Click: Solo this mob", 0.82, 0.82, 0.82)
            GameTooltip:AddLine(Map.IsMobPinned(info.mobName) and "Right-Click: Unpin 3D waypoint" or "Right-Click: Pin nearest 3D waypoint", 0.2, 1, 0.5)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", function(self)
            local shownNow = not hiddenMobs[mobLower]
            self.bg:SetColorTexture(info.r, info.g, info.b, shownNow and 0.12 or 0)
            GameTooltip:Hide()
        end)
        row:Show()
    end

    for i = maxShow + 1, #worldLegend.rows do
        worldLegend.rows[i]:Hide()
    end

    worldLegend:SetHeight(28 + maxShow * 19 + 4)
    worldLegend:Show()
end

local function GetWorldCanvasScale()
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    local scale = (sc and sc.GetCanvasScale) and sc:GetCanvasScale() or 1
    if worldOverlay and worldOverlay.GetEffectiveScale and sc and sc.GetEffectiveScale then
        local oEff = worldOverlay:GetEffectiveScale()
        local sEff = sc:GetEffectiveScale()
        if oEff and sEff and sEff > 0 then
            local ratio = oEff / sEff
            if ratio > 0.05 then scale = ratio end
        end
    end
    return (scale and scale > 0.05) and scale or 1
end

local function RedrawWorldMap()
    worldDirty = false
    HideAllWorldGraphics()

    local watchList = NS.GetWatchList()
    local watchCount = watchList and #watchList or 0
    UpdateWorldTogglePill(watchCount)

    if not WorldMapFrame or not WorldMapFrame:IsShown() or not worldOverlay then
        if worldLegend then worldLegend:Hide() end
        if worldTogglePill then worldTogglePill:Hide() end
        return
    end
    if not MobSniperDB or not MobSniperDB.showMapPins or not NS.DB or not NS.DB.HasQuestie() then
        if worldLegend then worldLegend:Hide() end
        return
    end

    local mapID = worldShownMapId or (WorldMapFrame.GetMapID and WorldMapFrame:GetMapID())
    local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
    local w = (worldShownW and worldShownW > 0) and worldShownW or (canvas and canvas:GetWidth() or 0)
    local h = (worldShownH and worldShownH > 0) and worldShownH or (canvas and canvas:GetHeight() or 0)
    local scale = GetWorldCanvasScale()
    worldShownScale = scale
    if not mapID or mapID <= 0 or w <= 0 or h <= 0 or watchCount == 0 then
        if worldLegend then worldLegend:Hide() end
        return
    end

    local isStitched = IsOpenMapStitched()
    local baseLineLevel = WORLD_LINE_LEVEL
    local basePinLevel = WORLD_PIN_LEVEL
    if isStitched and OpenMapAPI.ArtTopLevel then
        local okTop, artTop = pcall(OpenMapAPI.ArtTopLevel)
        if okTop and type(artTop) == "number" and artTop > 0 then
            baseLineLevel = math.max(WORLD_LINE_LEVEL, artTop + 20)
            basePinLevel = math.max(WORLD_PIN_LEVEL, artTop + 35)
        end
    end
    worldOverlay:SetFrameLevel(baseLineLevel)

    -- Projects (zoneMapID, x0..100, y0..100) into pixel coords on the current WorldMapFrame canvas
    local function ProjectToCanvas(zoneMapID, x, y)
        if zoneMapID == mapID then
            return (x / 100) * w, (y / 100) * h, true
        end
        if isStitched and OpenMapAPI.WorldFromMap and OpenMapAPI.MapFromWorld then
            local okW, u, v = pcall(OpenMapAPI.WorldFromMap, zoneMapID, x / 100, y / 100)
            if okW and u and v then
                local okM, cx, cy = pcall(OpenMapAPI.MapFromWorld, mapID, u, v)
                if okM and cx and cy and cx >= -0.8 and cx <= 1.8 and cy >= -0.8 and cy <= 1.8 then
                    return cx * w, cy * h, true
                end
            end
        end
        return nil, nil, false
    end

    local invScale = 1 / math.max(0.05, scale)
    -- Keep exact screen-pixel sizing across every zoom level (including OpenMap 10x-48x street zoom)
    local basePinSize = math.max(0.15, math.min(22, 11.5 * invScale))
    local lineThickness = math.max(0.12, math.min(2.6, 1.35 * invScale))
    local dashLen = math.max(0.4, 5.0 * invScale)
    local gapLen = math.max(0.3, 4.0 * invScale)
    local legendEntries = {}
    local seenLegendMob = {}

    local function nextWorldLine()
        worldActiveLines = worldActiveLines + 1
        return AcquireWorldLine(worldActiveLines)
    end

    for _, mobName in ipairs(watchList) do
        local data = NS.DB.GetSpawnData and NS.DB.GetSpawnData(mobName) or NS.DB.GetMobSpawnData(mobName)
        if data and data.zones then
            local isSpot = data.isSpot or (NS.IsLocationSpot and NS.IsLocationSpot(mobName))
            local isObj = (not isSpot) and (data.isObject or (NS.IsObjectTarget and NS.IsObjectTarget(mobName)))
            local r, g, b = NS.GetMobColor(mobName)
            for _, z in ipairs(data.zones) do
                if z.hasCoords and z.uiMapID and z.uiMapID > 0 and (z.uiMapID == mapID or isStitched) then
                    local zoneVisible = (z.uiMapID == mapID)
                    if not zoneVisible and z.centerX and z.centerY then
                        local _, _, okVis = ProjectToCanvas(z.uiMapID, z.centerX, z.centerY)
                        zoneVisible = okVis
                    end
                    if zoneVisible then
                        if not seenLegendMob[mobName] then
                            seenLegendMob[mobName] = true
                            local wMeta = NS.GetWatchedTargetMeta and NS.GetWatchedTargetMeta(mobName) or nil
                            local exactObj = (wMeta and (wMeta.spotKey ~= nil or wMeta.exactObject == true)) or false
                            local legendObjID = (wMeta and (wMeta.spotKey or (wMeta.exactObject and (wMeta.objectIDs or wMeta.objectID)))) or data.spotKey or data.objectID
                            legendEntries[#legendEntries + 1] = {
                                mobName = mobName,
                                npcID = data.npcID,
                                objectID = legendObjID,
                                exact = exactObj,
                                uiMapID = z.uiMapID,
                                isObject = isObj,
                                isSpot = isSpot,
                                r = r, g = g, b = b,
                                spawnCount = #z.spawns,
                            }
                        end

                        local isVisibleMob = not hiddenMobs[string.lower(mobName)]
                        if isVisibleMob then
                            -- Draw dashed patrol paths (waypoints) beneath pins
                            for _, route in ipairs(z.waypoints) do
                                for i = 1, #route - 1 do
                                    local p1, p2 = route[i], route[i + 1]
                                    local x1, y1, ok1 = ProjectToCanvas(z.uiMapID, p1[1], p1[2])
                                    local x2, y2, ok2 = ProjectToCanvas(z.uiMapID, p2[1], p2[2])
                                    if ok1 and ok2 then
                                        DrawDashedSegment(
                                            worldOverlay, nextWorldLine,
                                            x1, y1, x2, y2,
                                            dashLen, gapLen, lineThickness, r, g, b, 0.78, 18
                                        )
                                    end
                                end
                            end

                            -- Draw clustered spawn markers (circle for mobs, crisp square for ground objects)
                            local clusters = ClusterSpawns(z.spawns, 0.9)
                            for _, c in ipairs(clusters) do
                                local pxC, pyC, okP = ProjectToCanvas(z.uiMapID, c.x, c.y)
                                if okP then
                                    worldActivePins = worldActivePins + 1
                                    local pin = AcquireWorldPin(worldActivePins)
                                    pin:SetFrameLevel(basePinLevel)
                                    local pSize = (c.count > 1) and (basePinSize * 1.14) or basePinSize
                                    if isObj then pSize = pSize * 0.92 end
                                    pin._baseSize = pSize
                                    SetPinStyle(pin, r, g, b, 0.90, isObj)
                                    pin:ClearAllPoints()
                                    pin:SetPoint("CENTER", worldOverlay, "TOPLEFT", pxC, -pyC)
                                    pin._data = {
                                        mobName = mobName,
                                        npcID = data.npcID,
                                        objectID = data.spotKey or data.objectID,
                                        isObject = isObj,
                                        isSpot = isSpot,
                                        uiMapID = z.uiMapID,
                                        x = c.x,
                                        y = c.y,
                                        clusterCount = c.count,
                                        zoneTotal = #z.spawns,
                                        r = r, g = g, b = b,
                                    }
                                    pin:Show()
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Draw green "Last Spotted" ring if a watched mob was spotted on this map
    local last = NS.lastSpottedMob
    if last and last.uiMapID and last.x and last.y and NS.IsWatchedMob(last.name) then
        local sx, sy, okS = ProjectToCanvas(last.uiMapID, last.x, last.y)
        if okS then
            if not worldSpotFrame then
                local sf = CreateFrame("Frame", nil, worldOverlay)
                local ring = sf:CreateTexture(nil, "OVERLAY")
                ring:SetAllPoints()
                ring:SetTexture(RING_TEX)
                if ring.SetBlendMode then ring:SetBlendMode("ADD") end
                ring:SetVertexColor(0.20, 0.95, 0.52, 0.55)
                sf.ring = ring
                worldSpotFrame = sf
            end
            worldSpotFrame:SetFrameLevel(basePinLevel + 10)
            local sSize = math.max(0.4, math.min(32, 22 * invScale))
            worldSpotFrame:SetSize(sSize, sSize)
            worldSpotFrame:ClearAllPoints()
            worldSpotFrame:SetPoint("CENTER", worldOverlay, "TOPLEFT", sx, -sy)
            worldSpotFrame:Show()
        end
    end

    -- Draw focus beacon ring when jumped from MobSniper's "World Map" button
    local now = GetTime and GetTime() or 0
    if worldFocusTarget and worldFocusTarget.uiMapID and now <= (worldFocusTarget.expires or 0) then
        local bx, by, okB = ProjectToCanvas(worldFocusTarget.uiMapID, worldFocusTarget.x, worldFocusTarget.y)
        if okB then
            if not worldFocusBeacon then
                local fb = CreateFrame("Frame", nil, worldOverlay)
                local ring = fb:CreateTexture(nil, "OVERLAY")
                ring:SetAllPoints()
                ring:SetTexture(RING_TEX)
                if ring.SetBlendMode then ring:SetBlendMode("ADD") end
                ring:SetVertexColor(0.20, 0.88, 0.98, 0.68)
                fb.ring = ring
                fb:SetScript("OnUpdate", function(self)
                    if not worldFocusTarget then
                        self:Hide()
                        return
                    end
                    local t = GetTime and GetTime() or 0
                    local rem = (worldFocusTarget.expires or 0) - t
                    if rem <= 0 then
                        worldFocusTarget = nil
                        self:Hide()
                        return
                    end
                    local pulse = 0.85 + 0.30 * math.abs(math.sin(t * 5.0))
                    local sz = (self._baseSize or 26) * pulse
                    self:SetSize(sz, sz)
                    self:SetAlpha(math.min(1, rem))
                end)
                worldFocusBeacon = fb
            end
            worldFocusBeacon:SetFrameLevel(basePinLevel + 14)
            local bSize = math.max(0.5, math.min(40, 26 * invScale))
            worldFocusBeacon._baseSize = bSize
            worldFocusBeacon:SetSize(bSize, bSize)
            worldFocusBeacon:SetAlpha(1)
            worldFocusBeacon:ClearAllPoints()
            worldFocusBeacon:SetPoint("CENTER", worldOverlay, "TOPLEFT", bx, -by)
            worldFocusBeacon:Show()
        end
    end

    UpdateWorldLegend(legendEntries, mapID)
end

local function EnsureOpenMapIntegration()
    if openMapCallbackRegistered or not OpenMapAPI then return end
    openMapCallbackRegistered = true
    if OpenMapAPI.RegisterCallback then
        pcall(OpenMapAPI.RegisterCallback, Map, "OpenMap_StitchedChanged", function()
            worldDirty = true
        end)
        pcall(OpenMapAPI.RegisterCallback, Map, "OpenMap_ViewChanged", function()
            worldDirty = true
        end)
    end
    if OpenMapAPI.RegisterMenuToggle then
        pcall(OpenMapAPI.RegisterMenuToggle, "MobSniper", {
            id = "pins",
            label = "MobSniper Spawn Pins",
            icon = 132222,
            tab = "show",
            section = "MobSniper",
            get = function() return MobSniperDB and MobSniperDB.showMapPins end,
            set = function(v)
                if MobSniperDB then
                    MobSniperDB.showMapPins = v and true or false
                    Map.RefreshPins()
                    if NS.RefreshOptionCheckboxes then NS.RefreshOptionCheckboxes() end
                end
            end,
            onRightClick = function()
                if NS.ToggleMainFrame then NS.ToggleMainFrame() end
            end,
            rightClickTip = "Open MobSniper window",
        })
    end
end

local function InitWorldMapDriver()
    if worldDriver or not WorldMapFrame or not WorldMapFrame.GetCanvas then return end
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then return end

    worldOverlay = CreateFrame("Frame", "MobSniperWorldMapOverlay", canvas)
    worldOverlay:SetAllPoints(canvas)
    worldOverlay:SetFrameLevel(WORLD_LINE_LEVEL)

    worldDriver = CreateFrame("Frame", nil, canvas)
    worldDriver:SetScript("OnUpdate", function()
        if not WorldMapFrame:IsShown() then return end
        -- Auto-link the exact frame QuestieDB finishes its async initialization
        local hasQ = NS.DB and NS.DB.HasQuestie and NS.DB.HasQuestie()
        if hasQ and not worldHadQuestie then
            worldHadQuestie = true
            worldDirty = true
            RefreshMinimapPins()
        end
        local mapID = WorldMapFrame:GetMapID()
        local w, h = canvas:GetWidth(), canvas:GetHeight()
        local scale = GetWorldCanvasScale()
        local isMax = WorldMapFrame.IsMaximized and WorldMapFrame:IsMaximized() or false
        local scaleChanged = math.abs(scale - worldShownScale) / math.max(0.05, worldShownScale) > 0.04
        if worldDirty or isMax ~= worldShownMax or mapID ~= worldShownMapId or math.abs(w - worldShownW) > 0.5 or math.abs(h - worldShownH) > 0.5 or scaleChanged then
            worldShownMapId = mapID
            worldShownW = w
            worldShownH = h
            worldShownScale = scale
            worldShownMax = isMax
            RedrawWorldMap()
        end
    end)
    worldDriver:SetScript("OnShow", function()
        worldDirty = true
        RedrawWorldMap()
    end)
    worldDriver:SetScript("OnHide", function()
        if worldLegend then worldLegend:Hide() end
        if worldTogglePill then worldTogglePill:Hide() end
    end)
    if WorldMapFrame.HookScript then
        WorldMapFrame:HookScript("OnShow", function()
            worldDirty = true
            local list = NS.GetWatchList and NS.GetWatchList()
            UpdateWorldTogglePill(list and #list or 0)
            -- Re-sync strata & anchor on next frame after Blizzard/OpenMap finish laying out WorldMapFrame
            if C_Timer and C_Timer.After then
                C_Timer.After(0, function()
                    if WorldMapFrame and WorldMapFrame:IsShown() then
                        local cur = NS.GetWatchList and NS.GetWatchList()
                        UpdateWorldTogglePill(cur and #cur or 0)
                        if worldDirty then RedrawWorldMap() end
                    end
                end)
            end
        end)
        WorldMapFrame:HookScript("OnHide", function()
            if worldLegend then worldLegend:Hide() end
            if worldTogglePill then worldTogglePill:Hide() end
        end)
    end
    if hooksecurefunc then
        if WorldMapFrame.Maximize then
            hooksecurefunc(WorldMapFrame, "Maximize", function()
                LayoutWorldMapChrome()
                worldDirty = true
            end)
        end
        if WorldMapFrame.Minimize then
            hooksecurefunc(WorldMapFrame, "Minimize", function()
                LayoutWorldMapChrome()
                worldDirty = true
            end)
        end
    end

    EnsureOpenMapIntegration()
end

--------------------------------------------------------------------------------
-- Minimap Overlay (via HBDPins when available)
--------------------------------------------------------------------------------
local function AcquireMinimapPin(idx)
    local pin = minimapPinPool[idx]
    if pin then return pin end
    pin = CreateSniperDotPin(Minimap, 9.5)
    pin._baseSize = 9.5
    pin:SetScript("OnEnter", function(self)
        local d = self._data
        if not d then return end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:AddLine(d.mobName, d.r, d.g, d.b)
        GameTooltip:AddLine(string.format("Spawn: %.1f, %.1f", d.x, d.y), 1, 1, 1)
        AppendQuestProgressToTooltip(GameTooltip, d.mobName, d.npcID, d.objectID)
        GameTooltip:Show()
    end)
    pin:SetScript("OnLeave", function() GameTooltip:Hide() end)
    minimapPinPool[idx] = pin
    return pin
end

RefreshMinimapPins = function()
    local hbd = GetHBDPins()
    if not hbd then return end

    pcall(hbd.RemoveAllMinimapIcons, hbd, "MobSniper")
    for i = 1, minimapActivePins do
        minimapPinPool[i]:Hide()
    end
    minimapActivePins = 0

    if not MobSniperDB or not MobSniperDB.showMapPins or not NS.DB or not NS.DB.HasQuestie() then
        return
    end

    local watchList = NS.GetWatchList()
    if not watchList or #watchList == 0 then return end

    for _, mobName in ipairs(watchList) do
        if not hiddenMobs[string.lower(mobName)] then
            local data = NS.DB.GetSpawnData and NS.DB.GetSpawnData(mobName) or NS.DB.GetMobSpawnData(mobName)
            if data and data.zones then
                local r, g, b = NS.GetMobColor(mobName)
                local isObj = data.isObject or (NS.IsObjectTarget and NS.IsObjectTarget(mobName))
                for _, z in ipairs(data.zones) do
                    if z.uiMapID and z.uiMapID > 0 and z.hasCoords then
                        local clusters = ClusterSpawns(z.spawns, 2.0)
                        local cap = math.min(#clusters, 25)
                        for i = 1, cap do
                            local c = clusters[i]
                            minimapActivePins = minimapActivePins + 1
                            local pin = AcquireMinimapPin(minimapActivePins)
                            SetPinStyle(pin, r, g, b, 0.92, isObj)
                            pin._data = { mobName = mobName, npcID = data.npcID, objectID = data.objectID, x = c.x, y = c.y, r = r, g = g, b = b, isObject = isObj }
                            pcall(hbd.AddMinimapIconMap, hbd, "MobSniper", pin, z.uiMapID, c.x / 100, c.y / 100, false, false)
                        end
                    end
                end
            end
        end
    end
end

function Map.RefreshPins()
    InitWorldMapDriver()
    EnsureOpenMapIntegration()
    -- Drop stale hiddenMobs entries for mobs removed from Watch List
    for mobLower in pairs(hiddenMobs) do
        if not NS.IsWatchedMob(mobLower) then
            hiddenMobs[mobLower] = nil
        end
    end
    worldDirty = true
    if WorldMapFrame and WorldMapFrame:IsShown() then
        RedrawWorldMap()
    end
    RefreshMinimapPins()
end

function Map.Init()
    InitWorldMapDriver()
    -- Delayed refresh so QuestieDB has finished async startup after PLAYER_LOGIN
    if C_Timer and C_Timer.After then
        C_Timer.After(2.0, Map.RefreshPins)
        C_Timer.After(5.0, Map.RefreshPins)
    end
    Map.RefreshPins()
end

--------------------------------------------------------------------------------
-- Reusable OpenMaps-Style Interactive Zone Mini-Map Widget
-- Features: Mouse-wheel cursor-anchored zoom (1.0x - 4.5x), click-drag panning,
-- double-click zoom, right-click reset, Focus-on-spawn button, live cursor coords,
-- crisp Blizzard 1002x668 map art, dashed patrol paths & click-to-pin 3D waypoints.
--------------------------------------------------------------------------------
function Map.CreateMiniMapWidget(parent, width, height)
    local w = width or 258
    local h = height or 172
    local MIN_ZOOM = 1.0
    local MAX_ZOOM = 12.0

    local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    box:SetSize(w, h)
    box:SetBackdrop(FLAT_BACKDROP)
    box:SetBackdropColor(0.03, 0.035, 0.045, 1)
    box:SetBackdropBorderColor(0.24, 0.26, 0.32, 1)
    box:SetClipsChildren(true)
    box:EnableMouse(true)
    box:EnableMouseWheel(true)

    -- Zoomable & pannable inner canvas clipped by `box`
    local canvas = CreateFrame("Frame", nil, box)
    canvas:SetSize(w, h)
    canvas:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    box.canvas = canvas

    local artLayer = CreateFrame("Frame", nil, canvas)
    artLayer:SetAllPoints(canvas)
    box.artLayer = artLayer
    box.artTiles = {}

    -- High-detail WoW Minimap terrain overlay layer (trees, buildings, roads, walls, rivers — just like OpenMap!)
    local terrainLayer = CreateFrame("Frame", nil, canvas)
    terrainLayer:SetAllPoints(canvas)
    terrainLayer:SetFrameLevel(box:GetFrameLevel() + 2)
    box.terrainLayer = terrainLayer
    box.terrainTiles = {}
    box.activeTerrainTiles = 0

    local drawLayer = CreateFrame("Frame", nil, canvas)
    drawLayer:SetAllPoints(canvas)
    drawLayer:SetFrameLevel(box:GetFrameLevel() + 4)
    box.drawLayer = drawLayer
    box.pins = {}
    box.lines = {}
    box.activePins = 0
    box.activeLines = 0

    -- Camera state: zoom in [1.0, 12.0], terrainMode: "auto" | "sat" | "map"
    box.zoom = 1.0
    box.panX = 0.0
    box.panY = 0.0
    box.terrainMode = "auto"
    box._entries = nil
    box._artMeta = nil
    box._worldBounds = nil

    local emptyText = box:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    emptyText:SetPoint("CENTER", box, "CENTER", 0, 0)
    emptyText:SetWidth(w - 20)
    emptyText:SetJustifyH("CENTER")
    emptyText:SetText("No map coordinates available")
    emptyText:Hide()
    box.emptyText = emptyText

    -- Live player position marker (inside drawLayer, stays constant crisp size)
    local pDot = CreateFrame("Frame", nil, drawLayer)
    pDot:SetSize(10, 10)
    pDot:SetFrameLevel(drawLayer:GetFrameLevel() + 5)
    local pOuter = pDot:CreateTexture(nil, "BACKGROUND")
    pOuter:SetAllPoints()
    pOuter:SetTexture(CIRCLE_TEX)
    pOuter:SetVertexColor(0, 0, 0, 1)
    local pInner = pDot:CreateTexture(nil, "OVERLAY")
    pInner:SetPoint("TOPLEFT", pDot, "TOPLEFT", 1.5, -1.5)
    pInner:SetPoint("BOTTOMRIGHT", pDot, "BOTTOMRIGHT", -1.5, 1.5)
    pInner:SetTexture(CIRCLE_TEX)
    pInner:SetVertexColor(0.20, 1.00, 0.45, 1)
    pDot:Hide()
    box.playerDot = pDot

    -- HUD Overlay (stays fixed in box corners above canvas)
    local hud = CreateFrame("Frame", nil, box)
    hud:SetAllPoints(box)
    hud:SetFrameLevel(drawLayer:GetFrameLevel() + 8)

    local coordPill = CreateFrame("Frame", nil, hud, "BackdropTemplate")
    coordPill:SetSize(84, 16)
    coordPill:SetPoint("TOPLEFT", hud, "TOPLEFT", 4, -4)
    coordPill:SetBackdrop(FLAT_BACKDROP)
    coordPill:SetBackdropColor(0.03, 0.035, 0.05, 0.82)
    coordPill:SetBackdropBorderColor(0.20, 0.24, 0.30, 0.85)
    local coordText = coordPill:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    coordText:SetPoint("CENTER", coordPill, "CENTER", 0, 0)
    coordText:SetText("|cffaaaaaa1.0x|r")
    box.coordPill = coordPill
    box.coordText = coordText

    local function CreateMapHudBtn(btnW, text, tooltipTitle, tooltipDesc, onClick)
        local b = CreateFrame("Button", nil, hud, "BackdropTemplate")
        b:SetSize(btnW, 17)
        b:SetBackdrop(FLAT_BACKDROP)
        b:SetBackdropColor(0.05, 0.06, 0.08, 0.88)
        b:SetBackdropBorderColor(0.26, 0.30, 0.38, 0.95)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER", b, "CENTER", 0, 0)
        fs:SetText(text)
        b.text = fs
        b:SetScript("OnClick", onClick)
        b:SetScript("OnEnter", function(self)
            self:SetBackdropBorderColor(0.15, 0.95, 0.45, 1)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(tooltipTitle, 0.2, 1, 0.6)
            GameTooltip:AddLine(tooltipDesc, 1, 1, 1)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self)
            self:SetBackdropBorderColor(0.26, 0.30, 0.38, 0.95)
            GameTooltip:Hide()
        end)
        return b
    end

    local function ClampPan(z, px, py)
        local maxPan = math.max(0, 1 - (1 / z))
        return math.max(0, math.min(maxPan, px)), math.max(0, math.min(maxPan, py))
    end

    local function CursorToBoxUV(frame)
        if not GetCursorPosition or not frame.GetLeft or not frame.GetTop then return 0.5, 0.5, false end
        local cx, cy = GetCursorPosition()
        local eff = (frame.GetEffectiveScale and frame:GetEffectiveScale()) or 1
        cx, cy = cx / eff, cy / eff
        local left, top = frame:GetLeft(), frame:GetTop()
        if not left or not top then return 0.5, 0.5, false end
        local u = (cx - left) / w
        local v = (top - cy) / h
        return u, v, (u >= 0 and u <= 1 and v >= 0 and v <= 1)
    end

    local function UpdatePlayerDot()
        if not box:IsVisible() or not box.currentUiMapID or box.currentUiMapID <= 0 then
            pDot:Hide()
            return
        end
        local pMap, px, py
        if NS.DB and NS.DB.GetPlayerMapCoords then
            pMap, px, py = NS.DB.GetPlayerMapCoords()
        end
        if pMap == box.currentUiMapID and px and py and px >= 0 and px <= 100 and py >= 0 and py <= 100 then
            local cw, ch = w * box.zoom, h * box.zoom
            pDot:ClearAllPoints()
            pDot:SetPoint("CENTER", drawLayer, "TOPLEFT", (px / 100) * cw, -(py / 100) * ch)
            pDot:Show()
        else
            pDot:Hide()
        end
    end

    local function RedrawPatrolLines(cw, ch)
        for i = 1, box.activeLines do
            box.lines[i]:Hide()
        end
        box.activeLines = 0
        if not box._entries then return end

        local function nextMiniLine()
            box.activeLines = box.activeLines + 1
            local line = box.lines[box.activeLines]
            if not line then
                line = drawLayer:CreateLine(nil, "ARTWORK")
                box.lines[box.activeLines] = line
            end
            return line
        end

        for _, entry in ipairs(box._entries) do
            local r, g, b = entry.r or 0.2, entry.g or 0.9, entry.b or 1.0
            if type(entry.waypoints) == "table" then
                for _, route in ipairs(entry.waypoints) do
                    for i = 1, #route - 1 do
                        local p1, p2 = route[i], route[i + 1]
                        DrawDashedSegment(
                            drawLayer, nextMiniLine,
                            (p1[1] / 100) * cw, (p1[2] / 100) * ch,
                            (p2[1] / 100) * cw, (p2[2] / 100) * ch,
                            5.0, 3.2, 1.5, r, g, b, 0.85, 16
                        )
                    end
                end
            end
        end
    end

    local function UpdateTerrainTiles(cw, ch)
        for i = 1, box.activeTerrainTiles do
            box.terrainTiles[i]:Hide()
        end
        box.activeTerrainTiles = 0

        if box.terrainMode == "map" then return end
        local bounds = box._worldBounds
        local allTiles = NS.MinimapTiles
        if not bounds or not allTiles then return end
        local contTiles = allTiles[bounds.cont]
        if not contTiles then return end

        local alpha = 0
        if box.terrainMode == "sat" then
            alpha = 0.96
        else
            -- Smooth OpenMap-style blend: parchment overview -> crisp minimap terrain as you zoom in!
            if box.zoom <= 1.35 then
                return
            end
            alpha = math.min(0.95, (box.zoom - 1.35) / 1.45)
        end
        if alpha <= 0.02 then return end

        local viewSpan = 1 / box.zoom
        local wSpan = bounds.westMin - bounds.westMax
        local nSpan = bounds.northMin - bounds.northMax
        if wSpan == 0 or nSpan == 0 then return end

        local yW0 = bounds.westMax + box.panX * wSpan
        local yW1 = bounds.westMax + (box.panX + viewSpan) * wSpan
        local xN0 = bounds.northMax + box.panY * nSpan
        local xN1 = bounds.northMax + (box.panY + viewSpan) * nSpan

        local tx0 = math.floor(32 - math.max(yW0, yW1) / MINIMAP_TILE_YARDS)
        local tx1 = math.floor(32 - math.min(yW0, yW1) / MINIMAP_TILE_YARDS)
        local ty0 = math.floor(32 - math.max(xN0, xN1) / MINIMAP_TILE_YARDS)
        local ty1 = math.floor(32 - math.min(xN0, xN1) / MINIMAP_TILE_YARDS)

        -- Guard against absurd tile counts if zone bounds span a huge continent
        local totalNeeded = (tx1 - tx0 + 1) * (ty1 - ty0 + 1)
        if totalNeeded > 81 then return end

        for tx = tx0, tx1 do
            for ty = ty0, ty1 do
                local fid = contTiles[tx * 64 + ty]
                if fid then
                    local tileNorth0 = (32 - ty) * MINIMAP_TILE_YARDS
                    local tileNorth1 = (31 - ty) * MINIMAP_TILE_YARDS
                    local tileWest0 = (32 - tx) * MINIMAP_TILE_YARDS
                    local tileWest1 = (31 - tx) * MINIMAP_TILE_YARDS

                    local u0 = (tileWest0 - bounds.westMax) / wSpan
                    local u1 = (tileWest1 - bounds.westMax) / wSpan
                    local v0 = (tileNorth0 - bounds.northMax) / nSpan
                    local v1 = (tileNorth1 - bounds.northMax) / nSpan

                    local leftPx = math.min(u0, u1) * cw
                    local topPx = math.min(v0, v1) * ch
                    local tileW = math.abs(u1 - u0) * cw
                    local tileH = math.abs(v1 - v0) * ch

                    if tileW > 1 and tileH > 1 then
                        box.activeTerrainTiles = box.activeTerrainTiles + 1
                        local tTex = box.terrainTiles[box.activeTerrainTiles]
                        if not tTex then
                            tTex = terrainLayer:CreateTexture(nil, "ARTWORK")
                            box.terrainTiles[box.activeTerrainTiles] = tTex
                        end
                        tTex:SetTexture(fid)
                        tTex:SetAlpha(alpha)
                        tTex:ClearAllPoints()
                        tTex:SetPoint("TOPLEFT", terrainLayer, "TOPLEFT", leftPx, -topPx)
                        tTex:SetSize(tileW + 0.5, tileH + 0.5)
                        tTex:Show()
                    end
                end
            end
        end
    end

    local function ApplyCamera()
        box.zoom = math.max(MIN_ZOOM, math.min(MAX_ZOOM, box.zoom or 1.0))
        box.panX, box.panY = ClampPan(box.zoom, box.panX or 0, box.panY or 0)
        local cw = w * box.zoom
        local ch = h * box.zoom

        canvas:SetSize(cw, ch)
        canvas:ClearAllPoints()
        canvas:SetPoint("TOPLEFT", box, "TOPLEFT", -box.panX * cw, box.panY * ch)

        -- Refit Blizzard painted map tiles
        local meta = box._artMeta
        if meta then
            local scaleX = cw / meta.lw
            local scaleY = ch / meta.lh
            local idx = 0
            for r = 1, meta.rows do
                for c = 1, meta.cols do
                    idx = idx + 1
                    local tex = box.artTiles[idx]
                    if tex and tex:IsShown() then
                        tex:ClearAllPoints()
                        tex:SetPoint("TOPLEFT", artLayer, "TOPLEFT", (c - 1) * meta.tw * scaleX, -(r - 1) * meta.th * scaleY)
                        tex:SetSize(meta.tw * scaleX, meta.th * scaleY)
                    end
                end
            end
        end

        -- Overlay real WoW minimap terrain tiles (trees, buildings, roads, walls, rivers!)
        UpdateTerrainTiles(cw, ch)

        -- Reposition pins at constant crisp screen size
        for i = 1, box.activePins do
            local pin = box.pins[i]
            local d = pin and pin._data
            if pin and d and pin:IsShown() then
                pin:ClearAllPoints()
                pin:SetPoint("CENTER", drawLayer, "TOPLEFT", (d.x / 100) * cw, -(d.y / 100) * ch)
            end
        end

        RedrawPatrolLines(cw, ch)
        UpdatePlayerDot()

        if not box._isHovering then
            coordText:SetText(string.format("|cffaaaaaa%.1fx|r", box.zoom))
        end
    end

    function box:SetCamera(newZoom, centerNormX, centerNormY)
        local z = math.max(MIN_ZOOM, math.min(MAX_ZOOM, newZoom or 1.0))
        local cx = centerNormX or (self.panX + 0.5 / self.zoom)
        local cy = centerNormY or (self.panY + 0.5 / self.zoom)
        self.zoom = z
        self.panX, self.panY = ClampPan(z, cx - 0.5 / z, cy - 0.5 / z)
        ApplyCamera()
    end

    function box:ZoomAtUV(newZoom, u, v)
        local oldZ = self.zoom or 1.0
        local z = math.max(MIN_ZOOM, math.min(MAX_ZOOM, newZoom))
        u = math.max(0, math.min(1, u or 0.5))
        v = math.max(0, math.min(1, v or 0.5))
        local mx = self.panX + u / oldZ
        local my = self.panY + v / oldZ
        self.zoom = z
        self.panX, self.panY = ClampPan(z, mx - u / z, my - v / z)
        ApplyCamera()
    end

    function box:ResetZoom()
        self.zoom = 1.0
        self.panX = 0.0
        self.panY = 0.0
        ApplyCamera()
    end

    function box:FocusOnSpawns()
        if not self._entries or #self._entries == 0 then
            self:ResetZoom()
            return
        end
        local minX, maxX, minY, maxY = 100, 0, 100, 0
        local count = 0
        for _, entry in ipairs(self._entries) do
            if type(entry.spawns) == "table" then
                for _, pt in ipairs(entry.spawns) do
                    if pt[1] < minX then minX = pt[1] end
                    if pt[1] > maxX then maxX = pt[1] end
                    if pt[2] < minY then minY = pt[2] end
                    if pt[2] > maxY then maxY = pt[2] end
                    count = count + 1
                end
            end
        end
        if count == 0 then
            self:ResetZoom()
            return
        end
        local cx = (minX + maxX) * 0.5
        local cy = (minY + maxY) * 0.5
        local spanX = math.max(4, (maxX - minX) * 1.45)
        local spanY = math.max(4, (maxY - minY) * 1.45)
        local fitZoom = math.min(100 / spanX, 100 / spanY)
        -- Zoom deep enough (up to 6.0x) on tight spawns so real minimap terrain buildings/roads appear immediately!
        local targetZoom = math.max(2.2, math.min(6.0, fitZoom))
        self:SetCamera(targetZoom, cx / 100, cy / 100)
    end

    function box:GetViewCenterCoords()
        if not self.currentUiMapID or self.currentUiMapID <= 0 then return nil, nil end
        if self.zoom and self.zoom > 1.05 then
            return (self.panX + 0.5 / self.zoom) * 100, (self.panY + 0.5 / self.zoom) * 100
        end
        return nil, nil
    end

    -- HUD control buttons (bottom-right inside map): [+] [-] [Sat] [Focus] [1x]
    local resetBtn = CreateMapHudBtn(22, "1x", "Reset Zoom", "Return to full zone view (or Right-Click map)", function()
        box:ResetZoom()
    end)
    resetBtn:SetPoint("BOTTOMRIGHT", hud, "BOTTOMRIGHT", -4, 4)

    local focusBtn = CreateMapHudBtn(38, "Focus", "Focus Spawns", "Zoom directly onto spawn cluster with minimap terrain detail", function()
        box:FocusOnSpawns()
    end)
    focusBtn:SetPoint("RIGHT", resetBtn, "LEFT", -2, 0)

    local satBtn
    satBtn = CreateMapHudBtn(32, "Auto", "Terrain Detail Mode", "Cycles: Auto (minimap terrain on zoom) -> Sat (always terrain) -> Map (parchment)", function()
        if box.terrainMode == "auto" then
            box.terrainMode = "sat"
            satBtn.text:SetText("|cff22ff77Sat|r")
        elseif box.terrainMode == "sat" then
            box.terrainMode = "map"
            satBtn.text:SetText("|cffaaaaaaMap|r")
        else
            box.terrainMode = "auto"
            satBtn.text:SetText("Auto")
        end
        ApplyCamera()
    end)
    satBtn:SetPoint("RIGHT", focusBtn, "LEFT", -2, 0)

    local zoomOutBtn = CreateMapHudBtn(17, "-", "Zoom Out", "Zoom out (or scroll mouse wheel down)", function()
        box:ZoomAtUV(box.zoom / 1.45, 0.5, 0.5)
    end)
    zoomOutBtn:SetPoint("RIGHT", satBtn, "LEFT", -2, 0)

    local zoomInBtn = CreateMapHudBtn(17, "+", "Zoom In", "Zoom in up to 12x for minimap terrain detail (or scroll wheel up)", function()
        box:ZoomAtUV(box.zoom * 1.45, 0.5, 0.5)
    end)
    zoomInBtn:SetPoint("RIGHT", zoomOutBtn, "LEFT", -2, 0)

    -- Interactive drag-pan, click-to-pin, double-click zoom, right-click reset, scroll-wheel zoom
    local clickCatch = CreateFrame("Button", nil, box)
    clickCatch:SetAllPoints(box)
    clickCatch:SetFrameLevel(drawLayer:GetFrameLevel() + 1)
    clickCatch:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    clickCatch:EnableMouseWheel(true)

    local isDragging = false
    local dragMoved = false
    local dragStartX, dragStartY = 0, 0
    local dragStartPanX, dragStartPanY = 0, 0
    local lastClickTime = 0

    local function OnWheel(_, delta)
        if not delta or delta == 0 or not (box._artMeta or box.currentUiMapID) then return end
        local u, v = CursorToBoxUV(box)
        box:ZoomAtUV(box.zoom * 1.30^delta, u, v)
    end
    box:SetScript("OnMouseWheel", OnWheel)
    clickCatch:SetScript("OnMouseWheel", OnWheel)

    clickCatch:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" and (box._artMeta or box.currentUiMapID) then
            local cx, cy = GetCursorPosition()
            local eff = clickCatch:GetEffectiveScale() or 1
            dragStartX, dragStartY = cx / eff, cy / eff
            dragStartPanX, dragStartPanY = box.panX, box.panY
            isDragging = true
            dragMoved = false
        end
    end)

    clickCatch:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            box:ResetZoom()
            return
        end
        if button ~= "LeftButton" then return end
        local wasDrag = dragMoved
        isDragging = false
        dragMoved = false
        if wasDrag or not (box._artMeta or box.currentUiMapID) then return end

        local u, v, inside = CursorToBoxUV(box)
        if not inside then return end
        local now = GetTime and GetTime() or 0
        if (now - lastClickTime) < 0.30 then
            -- Double-click zooms in toward spot (or resets if already deeply zoomed)
            lastClickTime = 0
            if box.zoom >= 3.2 then
                box:ResetZoom()
            else
                box:ZoomAtUV(math.min(MAX_ZOOM, math.max(2.2, box.zoom * 1.6)), u, v)
            end
            return
        end
        lastClickTime = now

        -- Single click drops 3D SuperTrack waypoint at exact zoomed map coordinate
        local nx = (box.panX + u / box.zoom) * 100
        local ny = (box.panY + v / box.zoom) * 100
        if box.currentUiMapID and box.currentUiMapID > 0 and nx >= 0 and nx <= 100 and ny >= 0 and ny <= 100 then
            Map.SetWaypoint(box.currentUiMapID, nx, ny, box.currentLabel or "MobSniper Pin")
        end
    end)

    clickCatch:SetScript("OnEnter", function()
        box._isHovering = true
    end)
    clickCatch:SetScript("OnLeave", function()
        box._isHovering = false
        isDragging = false
        coordText:SetText(string.format("|cffaaaaaa%.1fx|r", box.zoom))
    end)

    local accum = 0
    box:SetScript("OnUpdate", function(_, elapsed)
        if isDragging then
            local cx, cy = GetCursorPosition()
            local eff = clickCatch:GetEffectiveScale() or 1
            cx, cy = cx / eff, cy / eff
            local dx = cx - dragStartX
            local dy = cy - dragStartY
            if not dragMoved and (math.abs(dx) >= 4 or math.abs(dy) >= 4) then
                dragMoved = true
            end
            if dragMoved and box.zoom > 1.0 then
                local cw = w * box.zoom
                local ch = h * box.zoom
                box.panX, box.panY = ClampPan(box.zoom, dragStartPanX - dx / cw, dragStartPanY + dy / ch)
                ApplyCamera()
            end
        end

        if box._isHovering and (box._artMeta or box.currentUiMapID) then
            local u, v, inside = CursorToBoxUV(box)
            if inside then
                local mx = (box.panX + u / box.zoom) * 100
                local my = (box.panY + v / box.zoom) * 100
                coordText:SetText(string.format("|cffdddddd%.1f, %.1f|r |cff888888%.1fx|r", mx, my, box.zoom))
            end
        end

        accum = accum + elapsed
        if accum >= 0.4 then
            accum = 0
            UpdatePlayerDot()
        end
    end)

    local function LoadArtTile(index, file, right, bottom)
        if not file then return false end
        local tex = box.artTiles[index]
        if not tex then
            tex = artLayer:CreateTexture(nil, "BACKGROUND")
            box.artTiles[index] = tex
        end
        if tex:SetTexture(file) == false then return false end
        tex:SetTexCoord(0, right or 1, 0, bottom or 1)
        tex:SetAlpha(0.92)
        tex:Show()
        return true
    end

    local function LoadTiledArt(textures, lw, lh, tw, th)
        if type(textures) ~= "table" or not lw or lw <= 0 or not lh or lh <= 0 or not tw or tw <= 0 or not th or th <= 0 then
            return false
        end
        local cols, rows = math.ceil(lw / tw), math.ceil(lh / th)
        local anyArt = false
        for i = 1, cols * rows do
            if LoadArtTile(i, textures[i]) then anyArt = true end
        end
        if not anyArt then return false end
        box._artMeta = { lw = lw, lh = lh, tw = tw, th = th, cols = cols, rows = rows }
        return true
    end

    function box:SetZoneArt(uiMapID, floor)
        local floorKey = floor and floor.key
        local mapChanged = self.currentUiMapID ~= uiMapID or self._floorKey ~= floorKey
        self._floorKey = floorKey
        self.currentUiMapID = uiMapID
        self._worldBounds = not self._isDungeon and GetMapWorldBounds(uiMapID) or nil
        for _, t in ipairs(self.artTiles) do
            t:Hide()
        end
        for i = 1, self.activeTerrainTiles do
            self.terrainTiles[i]:Hide()
        end
        self.activeTerrainTiles = 0
        self._artMeta = nil
        if mapChanged then
            self.zoom = 1.0
            self.panX = 0.0
            self.panY = 0.0
        end
        local art = floor and floor.art
        if art and art.texture and LoadArtTile(1, art.texture, art.texRight, art.texBottom) then
            self._artMeta = { lw = 1, lh = 1, tw = 1, th = 1, cols = 1, rows = 1 }
            return true
        end
        if uiMapID and uiMapID > 0 and C_Map and C_Map.GetMapArtLayers and C_Map.GetMapArtLayerTextures then
            local okL, layers = pcall(C_Map.GetMapArtLayers, uiMapID)
            local okT, textures = pcall(C_Map.GetMapArtLayerTextures, uiMapID, 1)
            local layer = okL and type(layers) == "table" and layers[1]
            if layer and okT and type(textures) == "table" and #textures > 0
                and LoadTiledArt(textures, layer.layerWidth or 1002, layer.layerHeight or 668, layer.tileWidth or 256, layer.tileHeight or 256) then
                return true
            end
        end
        if art and art.fileIDs then return LoadTiledArt(art.fileIDs, 1002, 668, 256, 256) end
        if art and type(art.tiles) == "table" then return LoadTiledArt(art.tiles, 1002, 668, 256, 256) end
        if art and type(art.tiles) == "string" then
            local paths = {}
            for i = 1, 12 do paths[i] = art.tiles .. i end
            return LoadTiledArt(paths, 1002, 668, 256, 256)
        end
        return false
    end

    function box:ClearOverlays()
        for i = 1, self.activePins do
            self.pins[i]:Hide()
        end
        self.activePins = 0
        for i = 1, self.activeLines do
            self.lines[i]:Hide()
        end
        self.activeLines = 0
        self.playerDot:Hide()
        self._entries = nil
    end

    -- `mobEntries` = array of { mobName, r, g, b, isObject, spawns = {{x,y},...}, waypoints = {{{x,y},...},...} }
    function box:RenderMap(uiMapID, mobEntries, emptyMessage, label, isDungeon, floor, allowEmptyArt)
        self:ClearOverlays()
        self.currentLabel = label
        self._isDungeon = isDungeon
        local hasArt = self:SetZoneArt(uiMapID, floor)
        satBtn:SetShown(not isDungeon)
        zoomOutBtn:ClearAllPoints()
        zoomOutBtn:SetPoint("RIGHT", isDungeon and focusBtn or satBtn, "LEFT", -2, 0)

        if (isDungeon and not hasArt) or (not hasArt and (not uiMapID or uiMapID <= 0))
            or not mobEntries or (#mobEntries == 0 and not isDungeon and not allowEmptyArt) then
            self._entries = nil
            self:ResetZoom()
            emptyText:SetText(emptyMessage or "No map coordinates available")
            emptyText:Show()
            return
        end

        emptyText:Hide()
        self._entries = mobEntries

        for _, entry in ipairs(mobEntries) do
            local r, g, b = entry.r or 0.2, entry.g or 0.9, entry.b or 1.0
            local clusters = ClusterSpawns(entry.spawns, 1.2)
            for _, c in ipairs(clusters) do
                self.activePins = self.activePins + 1
                local pin = self.pins[self.activePins]
                if not pin then
                    pin = CreateSniperDotPin(drawLayer, 8)
                    pin:SetFrameLevel(drawLayer:GetFrameLevel() + 3)
                    pin:EnableMouseWheel(true)
                    pin:SetScript("OnMouseWheel", OnWheel)
                    pin:SetScript("OnEnter", function(selfPin)
                        local d = selfPin._data
                        if not d then return end
                        SetPinHovered(selfPin, true)
                        GameTooltip:SetOwner(selfPin, "ANCHOR_RIGHT")
                        GameTooltip:AddLine(d.mobName, d.r, d.g, d.b)
                        if d.hint then
                            GameTooltip:AddLine(d.hint, 1, 0.81, 0.38, true)
                        elseif d.previewOnly then
                            GameTooltip:AddLine("Dungeon floor marker", 0.85, 0.9, 1)
                        else
                            GameTooltip:AddLine(string.format("%.1f, %.1f  (Click to pin 3D waypoint)", d.x, d.y), 1, 1, 1)
                        end
                        AppendQuestProgressToTooltip(GameTooltip, d.mobName, d.npcID, d.objectID)
                        GameTooltip:Show()
                    end)
                    pin:SetScript("OnLeave", function(selfPin)
                        SetPinHovered(selfPin, false)
                        GameTooltip:Hide()
                    end)
                    pin:SetScript("OnClick", function(selfPin)
                        local d = selfPin._data
                        if not d or d.previewOnly then return end
                        if activePinnedSpot and Map.IsMobPinned(d.mobName)
                            and activePinnedSpot.uiMapID == d.uiMapID
                            and math.abs(activePinnedSpot.x - d.x) < 0.25
                            and math.abs(activePinnedSpot.y - d.y) < 0.25 then
                            Map.ClearWaypoint()
                        else
                            Map.SetWaypoint(d.uiMapID, d.x, d.y, d.mobName)
                        end
                    end)
                    self.pins[self.activePins] = pin
                end
                local pSize = (c.count > 1) and 11 or 9.5
                pin._baseSize = pSize
                SetPinStyle(pin, r, g, b, 0.90, entry.isObject)
                pin._data = {
                    mobName = entry.mobName,
                    uiMapID = uiMapID,
                    x = c.x,
                    y = c.y,
                    r = r, g = g, b = b,
                    isObject = entry.isObject,
                    npcID = entry.npcID,
                    objectID = entry.objectID,
                    previewOnly = entry.previewOnly,
                    hint = entry.hint,
                }
                pin:Show()
            end
        end

        if not hasArt then
            emptyText:SetText("Dungeon / Interior (no world map art)")
            emptyText:Show()
        end
        ApplyCamera()
    end

    return box
end
