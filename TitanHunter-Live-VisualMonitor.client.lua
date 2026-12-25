--!nonstrict
-- Titan Hunter | Fluent client monitor (performance-optimized)
-- Read-only local monitor: no combat remotes, attacks, teleportation, or physics changes.
-- Install as a LocalScript in StarterPlayerScripts.
-- Put the Fluent library source in a ModuleScript named "Fluent" under ReplicatedStorage.

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    warn("[TitanHunter] LocalPlayer is unavailable. Install this as a LocalScript.")
    return
end

-- Access is restricted to the experience creator or explicitly listed developers.
-- For group-owned experiences, add trusted developer UserIds to this table.
local DEVELOPER_USER_IDS = {
    -- [123456789] = true,
}
local isExperienceOwner = game.CreatorType == Enum.CreatorType.User
    and LocalPlayer.UserId == game.CreatorId

-- For group-owned experiences, allow the group owner / top-rank developer.
local isGroupOwner = false
if game.CreatorType == Enum.CreatorType.Group then
    local rankOk, rank = pcall(function()
        return LocalPlayer:GetRankInGroup(game.CreatorId)
    end)
    isGroupOwner = rankOk and rank >= 254
end

if not isExperienceOwner and not isGroupOwner
    and DEVELOPER_USER_IDS[LocalPlayer.UserId] ~= true then
    warn("[TitanHunter] Developer monitor access denied. Add this UserId to DEVELOPER_USER_IDS if you are an authorised developer.")
    return
end

-- Fluent bootstrap supports both:
-- 1) Roblox-native LocalScript: ReplicatedStorage.Fluent ModuleScript.
-- 2) A permitted development runtime that executes this file with loadstring/HttpGet.
-- Standard Roblox LocalScripts cannot call loadstring or game:HttpGet.
local Fluent
local fluentModule = ReplicatedStorage:FindFirstChild("Fluent")

if fluentModule and fluentModule:IsA("ModuleScript") then
    local ok, result = pcall(require, fluentModule)
    if ok then
        Fluent = result
    else
        warn("[TitanHunter] ReplicatedStorage.Fluent failed to require: " .. tostring(result))
    end
end

if not Fluent then
    local compiler = loadstring
    if type(compiler) ~= "function" then
        warn("[TitanHunter] Fluent is not installed. Add a reviewed ModuleScript named 'Fluent' to ReplicatedStorage.")
        return
    end

    local fetched, source = pcall(function()
        return game:HttpGet("https://github.com/dawid-scripts/Fluent/releases/download/1.1.0/main.lua")
    end)
    if not fetched or type(source) ~= "string" or #source < 1000 then
        warn("[TitanHunter] Could not download Fluent 1.1.0: " .. tostring(source))
        return
    end

    local chunk, compileError = compiler(source)
    if not chunk then
        warn("[TitanHunter] Fluent compile failed: " .. tostring(compileError))
        return
    end

    local loaded, result = pcall(chunk)
    if loaded then
        Fluent = result
    else
        warn("[TitanHunter] Fluent runtime failed: " .. tostring(result))
        return
    end
end

if type(Fluent) ~= "table" or type(Fluent.CreateWindow) ~= "function" then
    warn("[TitanHunter] Fluent loaded, but CreateWindow is unavailable.")
    return
end

-- Conservative defaults: fewer scans, bounded candidate processing, ESP off.
local CONFIG = {
    ScanInterval = 5.0,
    RegistryRefreshInterval = 20.0,
    MaxTrackedEntities = 80,
    MaxCandidatesPerScan = 100,
    MaxVisuals = 12,
    ESPEnabled = false,
    ChamsThroughWalls = false,
    ShowLabels = true,
    ShowNPCs = true,
    ShowPlayerTitans = true,
    ESPMaxDistance = 750,
    NPCColor = Color3.fromRGB(255, 166, 74),
    PlayerColor = Color3.fromRGB(70, 220, 235),
}

local alive = true
local scanRequested = true
local forceScanRequested = false
local scanCount = 0
local lastScanAt = 0
local lastRegistryRefresh = 0
local lastError = "none"
local searchText = ""
local selectedKey = nil
local nextSessionId = 0

-- The registry is event-updated. GetTagged is not called every scan.
local candidates = {} -- [Model] = Player or false for NPC
local idByModel = setmetatable({}, { __mode = "k" })
local metaByModel = setmetatable({}, { __mode = "k" })
local watchedCharacters = setmetatable({}, { __mode = "k" })
local characterConnections = setmetatable({}, { __mode = "k" })
local globalConnections = {}
local visuals = {}

local records = {}
local recordsByKey = {}
local targetLabelToKey = {}
local playerLabelToKey = {}
local lastTargetSignature = nil
local lastPlayerSignature = nil
local lastTargetSelection = nil
local lastPlayerSelection = nil
local lastParagraphText = {}

local playerGui = LocalPlayer:WaitForChild("PlayerGui")
local oldOverlay = playerGui:FindFirstChild("TitanHunterOverlay")
if oldOverlay then
    oldOverlay:Destroy()
end

local overlayFolder = Instance.new("Folder")
overlayFolder.Name = "TitanHunterOverlay"
overlayFolder.Parent = playerGui

local function safeConnect(signal, callback)
    local connection = signal:Connect(function(...)
        local ok, err = xpcall(callback, debug.traceback, ...)
        if not ok then
            lastError = tostring(err)
            warn("[TitanHunter] Callback error: " .. lastError)
        end
    end)
    table.insert(globalConnections, connection)
    return connection
end

local function getSessionId(model)
    local existing = idByModel[model]
    if existing then
        return existing
    end
    nextSessionId = nextSessionId + 1
    idByModel[model] = nextSessionId
    return nextSessionId
end

local function findModel(instance)
    if not instance then
        return nil
    end
    if instance:IsA("Model") then
        return instance
    end
    return instance:FindFirstAncestorOfClass("Model")
end

local function registerTitanInstance(instance)
    local model = findModel(instance)
    if not model or not model:IsDescendantOf(Workspace) then
        return
    end

    local owner = Players:GetPlayerFromCharacter(model)
    if owner then
        if model:GetAttribute("PlayerTitan") == true then
            candidates[model] = owner
        else
            candidates[model] = nil
        end
    else
        candidates[model] = false
    end
end

local function registerPlayerCharacter(player, character)
    if not character then
        return
    end
    if character:GetAttribute("PlayerTitan") == true then
        candidates[character] = player
    else
        candidates[character] = nil
    end
end

local function unwatchCharacter(character)
    local scoped = characterConnections[character]
    if scoped then
        for _, connection in ipairs(scoped) do
            if connection.Connected then
                connection:Disconnect()
            end
        end
    end
    characterConnections[character] = nil
    watchedCharacters[character] = nil
    candidates[character] = nil
end

local function watchCharacter(player, character)
    if not character or watchedCharacters[character] then
        return
    end
    watchedCharacters[character] = true
    registerPlayerCharacter(player, character)

    local scoped = {}
    characterConnections[character] = scoped

    table.insert(scoped, character:GetAttributeChangedSignal("PlayerTitan"):Connect(function()
        registerPlayerCharacter(player, character)
        scanRequested = true
    end))

    for _, attributeName in ipairs({
        "ShifterType", "TitanForm", "Dead", "Transforming",
        "InCrystal", "Invincible", "Health", "MaxHealth",
        "HeightMeters", "Scale",
    }) do
        table.insert(scoped, character:GetAttributeChangedSignal(attributeName):Connect(function()
            scanRequested = true
        end))
    end
end

local function watchPlayer(player)
    if player.Character then
        watchCharacter(player, player.Character)
    end
    safeConnect(player.CharacterAdded, function(character)
        watchCharacter(player, character)
    end)
    safeConnect(player.CharacterRemoving, function(character)
        unwatchCharacter(character)
    end)
end

local function refreshCandidateRegistry()
    -- Prune removed models first.
    for model in pairs(candidates) do
        if not model.Parent or not model:IsDescendantOf(Workspace) then
            candidates[model] = nil
        end
    end

    local ok, tagged = pcall(function()
        return CollectionService:GetTagged("Titan")
    end)
    if ok and type(tagged) == "table" then
        for _, instance in ipairs(tagged) do
            registerTitanInstance(instance)
        end
    else
        lastError = "Could not read the Titan tag registry: " .. tostring(tagged)
    end

    for _, player in ipairs(Players:GetPlayers()) do
        if player.Character then
            registerPlayerCharacter(player, player.Character)
        end
    end

    lastRegistryRefresh = os.clock()
end

local function findHumanoid(model)
    return model:FindFirstChildOfClass("Humanoid")
        or model:FindFirstChildWhichIsA("Humanoid", true)
end

local function findRoot(model)
    local root = model:FindFirstChild("HumanoidRootPart", true)
    if root and root:IsA("BasePart") then
        return root
    end
    if model.PrimaryPart then
        return model.PrimaryPart
    end
    local torso = model:FindFirstChild("Torso", true)
        or model:FindFirstChild("UpperTorso", true)
    if torso and torso:IsA("BasePart") then
        return torso
    end
    return model:FindFirstChildWhichIsA("BasePart", true)
end

-- Recursive hierarchy searches happen only when a model first appears (or its cached
-- root disappears), not during every refresh cycle.
local function getModelMetadata(model)
    local now = os.clock()
    local cached = metaByModel[model]
    if cached then
        local rootValid = cached.Root and cached.Root.Parent and cached.Root:IsDescendantOf(model)
        local retryDue = (now - (cached.ResolvedAt or 0)) >= 5
        if rootValid or (not cached.Root and not retryDue) then
            local humanoidValid = not cached.Humanoid or cached.Humanoid.Parent ~= nil
            if humanoidValid then
                return cached
            end
        end
    end

    local metadata = {
        Humanoid = findHumanoid(model),
        Root = findRoot(model),
        Nape = model:FindFirstChild("Nape", true),
        ResolvedAt = now,
    }
    metaByModel[model] = metadata
    return metadata
end

local function getLocalRoot()
    local character = LocalPlayer.Character
    if not character then
        return nil
    end
    local root = character:FindFirstChild("HumanoidRootPart")
    return root and root:IsA("BasePart") and root or nil
end

local function getStatus(model, humanoid)
    if model:GetAttribute("Dead") == true or (humanoid and humanoid.Health <= 0) then
        return "DEAD"
    elseif model:GetAttribute("Transforming") == true then
        return "TRANSFORMING"
    elseif model:GetAttribute("InCrystal") == true then
        return "CRYSTAL"
    elseif model:GetAttribute("Invincible") == true then
        return "INVINCIBLE"
    elseif humanoid then
        return "ACTIVE"
    end
    return "NO HUMANOID"
end

local function makeRecord(model, owner, localRoot)
    if not model.Parent or not model:IsDescendantOf(Workspace) then
        return nil
    end

    local metadata = getModelMetadata(model)
    local root = metadata.Root
    if not root or not root.Parent then
        return nil
    end

    local humanoid = metadata.Humanoid
    local entityType = owner and "PLAYER" or "NPC"
    local sessionId = getSessionId(model)
    local key = owner and ("PLAYER:" .. tostring(owner.UserId)) or ("NPC:" .. tostring(sessionId))
    local health = humanoid and humanoid.Health or tonumber(model:GetAttribute("Health")) or 0
    local maxHealth = humanoid and humanoid.MaxHealth
        or tonumber(model:GetAttribute("MaxHealth"))
        or math.max(health, 1)
    local distance = math.huge
    if localRoot then
        distance = (root.Position - localRoot.Position).Magnitude
    end

    return {
        Key = key,
        Model = model,
        Owner = owner,
        DisplayName = owner and owner.DisplayName or model.Name,
        Username = owner and owner.Name or nil,
        EntityType = entityType,
        Form = tostring(model:GetAttribute("ShifterType") or model:GetAttribute("TitanForm") or "Pure"),
        Humanoid = humanoid,
        Root = root,
        HasNape = metadata.Nape ~= nil,
        Health = math.max(0, health),
        MaxHealth = math.max(1, maxHealth),
        HealthPercent = math.clamp((maxHealth > 0 and health / maxHealth or 0) * 100, 0, 100),
        Distance = distance,
        Status = getStatus(model, humanoid),
        HeightMeters = tonumber(model:GetAttribute("HeightMeters")),
        Scale = tonumber(model:GetAttribute("Scale")),
        SessionId = sessionId,
    }
end

local function scanNow()
    if (os.clock() - lastRegistryRefresh) >= CONFIG.RegistryRefreshInterval then
        refreshCandidateRegistry()
    end

    local nextRecords = {}
    local nextByKey = {}
    local localRoot = getLocalRoot()
    local examined = 0

    for model, ownerValue in pairs(candidates) do
        if examined >= CONFIG.MaxCandidatesPerScan then
            break
        end
        examined = examined + 1

        if not model.Parent or not model:IsDescendantOf(Workspace) then
            candidates[model] = nil
        else
            local owner = ownerValue
            if ownerValue == false then
                owner = nil
            end
            local ok, record = pcall(makeRecord, model, owner, localRoot)
            if ok and record then
                table.insert(nextRecords, record)
                nextByKey[record.Key] = record
            elseif not ok then
                lastError = tostring(record)
            end
        end
    end

    table.sort(nextRecords, function(a, b)
        if a.Distance == b.Distance then
            return a.EntityType < b.EntityType
        end
        return a.Distance < b.Distance
    end)

    while #nextRecords > CONFIG.MaxTrackedEntities do
        local removed = table.remove(nextRecords)
        nextByKey[removed.Key] = nil
    end

    records = nextRecords
    recordsByKey = nextByKey
    lastScanAt = os.clock()
    scanCount = scanCount + 1

    if selectedKey and not recordsByKey[selectedKey] then
        selectedKey = nil
    end
end

local function formatDistance(distance)
    return distance == math.huge and "unknown" or string.format("%.0f studs", distance)
end

local function stableLabel(record)
    return string.format("%s | %s | #%d", record.EntityType, record.DisplayName, record.SessionId)
end

local function matchesSearch(record)
    if searchText == "" then
        return true
    end
    local needle = string.lower(searchText)
    local haystack = string.lower(table.concat({
        record.DisplayName, record.Username or "", record.EntityType,
        record.Form, record.Status,
    }, " "))
    return string.find(haystack, needle, 1, true) ~= nil
end

-- Mobile-friendly but compact Fluent window.
local camera = Workspace.CurrentCamera
local viewport = camera and camera.ViewportSize or Vector2.new(900, 650)
local isNarrow = viewport.X < 600 or UserInputService.TouchEnabled
local windowWidth = math.clamp(viewport.X - 24, 320, 590)
local windowHeight = math.clamp(viewport.Y - 90, 370, 540)

local Window = Fluent:CreateWindow({
    Title = "TITAN HUNTER",
    SubTitle = "OPTIMIZED CLIENT MONITOR",
    TabWidth = isNarrow and 110 or 140,
    Size = UDim2.fromOffset(windowWidth, windowHeight),
    Acrylic = false,
    Theme = "Dark",
    MinimizeKey = Enum.KeyCode.RightControl,
})

local Tabs = {
    Dashboard = Window:AddTab({ Title = "Dashboard", Icon = "layout-dashboard" }),
    Titans = Window:AddTab({ Title = "Titans", Icon = "target" }),
    Players = Window:AddTab({ Title = "Players", Icon = "users" }),
    Visuals = Window:AddTab({ Title = "Visuals", Icon = "scan-eye" }),
    Settings = Window:AddTab({ Title = "Settings", Icon = "settings" }),
    Diagnostics = Window:AddTab({ Title = "Diagnostics", Icon = "activity" }),
}

-- Fluent does not guarantee a selected tab on every build; select the first explicitly.
pcall(function()
    Window:SelectTab(1)
end)

local dashboardInfo = Tabs.Dashboard:AddParagraph({ Title = "Live overview", Content = "Initialising..." })
local selectedInfo = Tabs.Titans:AddParagraph({ Title = "Selected titan", Content = "Select a titan below." })
local playerInfo = Tabs.Players:AddParagraph({ Title = "Player titan details", Content = "No player titan selected." })
local diagnosticsInfo = Tabs.Diagnostics:AddParagraph({ Title = "Runtime diagnostics", Content = "Initialising..." })

local targetDropdown = Tabs.Titans:AddDropdown("TitanTarget", {
    Title = "NPC titan selector",
    Description = "The list changes only when the entity registry changes.",
    Values = {}, Multi = false, Default = nil, AllowNull = true,
})
local playerDropdown = Tabs.Players:AddDropdown("PlayerTitanTarget", {
    Title = "Player titan selector",
    Description = "Player characters with PlayerTitan = true.",
    Values = {}, Multi = false, Default = nil, AllowNull = true,
})

targetDropdown:OnChanged(function(value)
    selectedKey = value and targetLabelToKey[value] or nil
    scanRequested = true
end)
playerDropdown:OnChanged(function(value)
    selectedKey = value and playerLabelToKey[value] or nil
    scanRequested = true
end)

Tabs.Titans:AddInput("TargetSearch", {
    Title = "Search entities",
    Description = "Filter by name, titan form, type, or state.",
    Default = "", Placeholder = "Pure, Female, ACTIVE...", Numeric = false, Finished = false,
    Callback = function(value)
        searchText = tostring(value or "")
        scanRequested = true
    end,
})

Tabs.Dashboard:AddButton({
    Title = "Scan now",
    Description = "Force one registry refresh.",
    Callback = function()
        forceScanRequested = true
        scanRequested = true
    end,
})
Tabs.Dashboard:AddButton({
    Title = "Clear selected target",
    Description = "Clear the local selection.",
    Callback = function()
        selectedKey = nil
        lastTargetSelection = nil
        lastPlayerSelection = nil
        targetDropdown:SetValue(nil)
        playerDropdown:SetValue(nil)
        scanRequested = true
    end,
})

Tabs.Visuals:AddParagraph({
    Title = "Local visual overlay",
    Content = "ESP is OFF by default and capped at 12 entities to reduce rendering overhead.",
})
Tabs.Visuals:AddToggle("ESPEnabled", {
    Title = "Enable titan highlights", Default = CONFIG.ESPEnabled,
    Callback = function(value)
        CONFIG.ESPEnabled = value == true
        scanRequested = true
    end,
})
Tabs.Visuals:AddToggle("ChamsThroughWalls", {
    Title = "Chams (visible through walls)",
    Description = "Developer-only visualisation for your own experience.",
    Default = CONFIG.ChamsThroughWalls,
    Callback = function(value)
        CONFIG.ChamsThroughWalls = value == true
        scanRequested = true
    end,
})
Tabs.Visuals:AddToggle("ShowLabels", {
    Title = "Show name / distance labels", Default = CONFIG.ShowLabels,
    Callback = function(value)
        CONFIG.ShowLabels = value == true
        scanRequested = true
    end,
})
Tabs.Visuals:AddToggle("ShowNPCs", {
    Title = "Show NPC titans", Default = CONFIG.ShowNPCs,
    Callback = function(value)
        CONFIG.ShowNPCs = value == true
        scanRequested = true
    end,
})
Tabs.Visuals:AddToggle("ShowPlayerTitans", {
    Title = "Show player titans", Default = CONFIG.ShowPlayerTitans,
    Callback = function(value)
        CONFIG.ShowPlayerTitans = value == true
        scanRequested = true
    end,
})
Tabs.Visuals:AddSlider("ESPMaxDistance", {
    Title = "Maximum overlay distance", Default = CONFIG.ESPMaxDistance,
    Min = 100, Max = 1500, Rounding = 0,
    Callback = function(value)
        CONFIG.ESPMaxDistance = tonumber(value) or 750
        scanRequested = true
    end,
})

local npcColorPicker = Tabs.Visuals:AddColorpicker("NPCColor", {
    Title = "NPC highlight color", Default = CONFIG.NPCColor,
})
npcColorPicker:OnChanged(function()
    CONFIG.NPCColor = npcColorPicker.Value
    scanRequested = true
end)
local playerColorPicker = Tabs.Visuals:AddColorpicker("PlayerTitanColor", {
    Title = "Player titan color", Default = CONFIG.PlayerColor,
})
playerColorPicker:OnChanged(function()
    CONFIG.PlayerColor = playerColorPicker.Value
    scanRequested = true
end)

Tabs.Settings:AddSlider("ScanInterval", {
    Title = "Scan interval (seconds)",
    Description = "Higher values reduce client workload. Default: 5 seconds.",
    Default = CONFIG.ScanInterval, Min = 3, Max = 12, Rounding = 1,
    Callback = function(value)
        CONFIG.ScanInterval = math.clamp(tonumber(value) or 5, 3, 12)
    end,
})
Tabs.Settings:AddDropdown("InterfaceTheme", {
    Title = "Interface theme", Values = Fluent.Themes, Default = Fluent.Theme,
    Callback = function(value)
        Fluent:SetTheme(value)
    end,
})

local function setParagraphIfChanged(paragraph, key, value)
    if lastParagraphText[key] ~= value then
        lastParagraphText[key] = value
        paragraph:SetDesc(value)
    end
end

local function buildRecordDetails(record)
    if not record then
        return "No titan selected. Select an entry from the list."
    end
    local ownerLine = record.Owner
        and (record.Owner.DisplayName .. " ( @" .. record.Owner.Name .. " )")
        or "NPC entity"
    local heightLine = record.HeightMeters and string.format("%.1f m", record.HeightMeters) or "unknown"
    local scaleLine = record.Scale and string.format("%.2fx", record.Scale) or "unknown"
    return table.concat({
        "Name: " .. record.DisplayName,
        "Category: " .. record.EntityType,
        "Form: " .. record.Form,
        "Owner: " .. ownerLine,
        string.format("Health: %.0f / %.0f (%.0f%%)", record.Health, record.MaxHealth, record.HealthPercent),
        "Distance: " .. formatDistance(record.Distance),
        "Height: " .. heightLine .. " | Scale: " .. scaleLine,
        "Nape part: " .. (record.HasNape and "detected" or "not found"),
        "State: " .. record.Status,
    }, "\n")
end

local function refreshDropdowns()
    local targetValues, playerValues = {}, {}
    local nextTargetMap, nextPlayerMap = {}, {}
    local selectedTargetLabel, selectedPlayerLabel = nil, nil

    for _, record in ipairs(records) do
        if matchesSearch(record) then
            local label = stableLabel(record)
            if record.EntityType == "PLAYER" then
                playerValues[#playerValues + 1] = label
                nextPlayerMap[label] = record.Key
                if record.Key == selectedKey then selectedPlayerLabel = label end
            else
                targetValues[#targetValues + 1] = label
                nextTargetMap[label] = record.Key
                if record.Key == selectedKey then selectedTargetLabel = label end
            end
        end
    end

    table.sort(targetValues)
    table.sort(playerValues)
    targetLabelToKey = nextTargetMap
    playerLabelToKey = nextPlayerMap

    local targetSignature = table.concat(targetValues, "\31")
    local playerSignature = table.concat(playerValues, "\31")
    if targetSignature ~= lastTargetSignature then
        lastTargetSignature = targetSignature
        targetDropdown:SetValues(targetValues)
    end
    if playerSignature ~= lastPlayerSignature then
        lastPlayerSignature = playerSignature
        playerDropdown:SetValues(playerValues)
    end

    if selectedTargetLabel ~= lastTargetSelection then
        lastTargetSelection = selectedTargetLabel
        targetDropdown:SetValue(selectedTargetLabel)
    end
    if selectedPlayerLabel ~= lastPlayerSelection then
        lastPlayerSelection = selectedPlayerLabel
        playerDropdown:SetValue(selectedPlayerLabel)
    end
end

local function destroyVisual(model)
    local visual = visuals[model]
    if not visual then return end
    if visual.Highlight then visual.Highlight:Destroy() end
    if visual.Billboard then visual.Billboard:Destroy() end
    visuals[model] = nil
end

local function createVisual(record)
    local highlight = Instance.new("Highlight")
    highlight.Name = "TitanHunterHighlight"
    highlight.Adornee = record.Model
    highlight.DepthMode = CONFIG.ChamsThroughWalls
        and Enum.HighlightDepthMode.AlwaysOnTop
        or Enum.HighlightDepthMode.Occluded
    highlight.FillTransparency = 0.88
    highlight.OutlineTransparency = 0.12
    highlight.Parent = overlayFolder

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "TitanHunterLabel"
    billboard.Adornee = record.Root
    billboard.AlwaysOnTop = true
    billboard.LightInfluence = 0
    billboard.MaxDistance = CONFIG.ESPMaxDistance
    billboard.Size = UDim2.fromOffset(180, 38)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
    billboard.Enabled = CONFIG.ShowLabels
    billboard.Parent = overlayFolder

    local label = Instance.new("TextLabel")
    label.Name = "Text"
    label.BackgroundColor3 = Color3.fromRGB(14, 18, 24)
    label.BackgroundTransparency = 0.2
    label.BorderSizePixel = 0
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 11
    label.TextColor3 = Color3.new(1, 1, 1)
    label.TextStrokeTransparency = 0.7
    label.TextWrapped = true
    label.Parent = billboard

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 5)
    corner.Parent = label

    visuals[record.Model] = { Highlight = highlight, Billboard = billboard, Label = label }
end

local function updateVisuals()
    if not CONFIG.ESPEnabled then
        for model in pairs(visuals) do
            destroyVisual(model)
        end
        return
    end

    local activeModels = {}
    local createdOrUpdated = 0
    for _, record in ipairs(records) do
        if createdOrUpdated >= CONFIG.MaxVisuals then
            break
        end

        local allowedType = (record.EntityType == "NPC" and CONFIG.ShowNPCs)
            or (record.EntityType == "PLAYER" and CONFIG.ShowPlayerTitans)
        if allowedType and record.Distance <= CONFIG.ESPMaxDistance
            and record.Model and record.Model.Parent then
            createdOrUpdated = createdOrUpdated + 1
            activeModels[record.Model] = true

            local visual = visuals[record.Model]
            if not visual then
                createVisual(record)
                visual = visuals[record.Model]
            end

            local color = record.EntityType == "PLAYER" and CONFIG.PlayerColor or CONFIG.NPCColor
            visual.Highlight.FillColor = color
            visual.Highlight.OutlineColor = color
            visual.Highlight.DepthMode = CONFIG.ChamsThroughWalls
                and Enum.HighlightDepthMode.AlwaysOnTop
                or Enum.HighlightDepthMode.Occluded
            visual.Billboard.Adornee = record.Root
            visual.Billboard.MaxDistance = CONFIG.ESPMaxDistance
            visual.Billboard.Enabled = CONFIG.ShowLabels
            visual.Label.Text = string.format(
                "%s | %s\n%s | %.0f%% HP | %s",
                record.EntityType, record.DisplayName, record.Form,
                record.HealthPercent, formatDistance(record.Distance)
            )
        end
    end

    for model in pairs(visuals) do
        if not activeModels[model] then
            destroyVisual(model)
        end
    end
end

local function updateUI()
    local npcCount, playerCount, activeCount, deadCount = 0, 0, 0, 0
    for _, record in ipairs(records) do
        if record.EntityType == "PLAYER" then
            playerCount = playerCount + 1
        else
            npcCount = npcCount + 1
        end
        if record.Status == "ACTIVE" then
            activeCount = activeCount + 1
        elseif record.Status == "DEAD" then
            deadCount = deadCount + 1
        end
    end

    local nearest = records[1]
    local dashboardText = string.format(
        "Tracked: %d / %d\nNPC: %d | Player titans: %d\nActive: %d | Dead: %d\nScans: %d\nScan interval: %.1fs\nNearest: %s",
        #records, CONFIG.MaxTrackedEntities, npcCount, playerCount,
        activeCount, deadCount, scanCount, CONFIG.ScanInterval,
        nearest and (nearest.DisplayName .. " - " .. formatDistance(nearest.Distance)) or "none"
    )
    setParagraphIfChanged(dashboardInfo, "dashboard", dashboardText)
    setParagraphIfChanged(selectedInfo, "selected", buildRecordDetails(selectedKey and recordsByKey[selectedKey] or nil))

    local selected = selectedKey and recordsByKey[selectedKey] or nil
    local playerText = selected and selected.EntityType == "PLAYER"
        and buildRecordDetails(selected)
        or "Select a player titan to inspect its form, health, distance, and state."
    setParagraphIfChanged(playerInfo, "player", playerText)

    refreshDropdowns()
    updateVisuals()
end

Tabs.Diagnostics:AddButton({
    Title = "Run diagnostics",
    Description = "Read the current local registry and scan statistics.",
    Callback = function()
        local taggedCount = 0
        local ok, tagged = pcall(function()
            return CollectionService:GetTagged("Titan")
        end)
        if ok and type(tagged) == "table" then taggedCount = #tagged end

        local playerTitanCount = 0
        for _, player in ipairs(Players:GetPlayers()) do
            if player.Character and player.Character:GetAttribute("PlayerTitan") == true then
                playerTitanCount = playerTitanCount + 1
            end
        end

        local diagnosticText = string.format(
            "Client: OK\nTagged instances: %d\nPlayerTitan characters: %d\nTracked entities: %d\nCandidates processed per scan: <= %d\nScans completed: %d\nLast error: %s",
            taggedCount, playerTitanCount, #records,
            CONFIG.MaxCandidatesPerScan, scanCount, lastError
        )
        setParagraphIfChanged(diagnosticsInfo, "diagnostics", diagnosticText)
        forceScanRequested = true
        scanRequested = true
    end,
})

local function cleanup()
    if not alive then return end
    alive = false

    for _, connection in ipairs(globalConnections) do
        if connection and connection.Connected then
            connection:Disconnect()
        end
    end
    for character, scoped in pairs(characterConnections) do
        for _, connection in ipairs(scoped) do
            if connection.Connected then connection:Disconnect() end
        end
        characterConnections[character] = nil
    end
    for model in pairs(visuals) do
        destroyVisual(model)
    end
    if overlayFolder and overlayFolder.Parent then
        overlayFolder:Destroy()
    end
end

Tabs.Diagnostics:AddButton({
    Title = "Unload Titan Hunter",
    Description = "Disconnect events and remove local overlays.",
    Callback = function()
        cleanup()
        Fluent:Destroy()
    end,
})

-- Registry events update a small table; the heavier scan/UI refresh remains throttled.
safeConnect(CollectionService:GetInstanceAddedSignal("Titan"), function(instance)
    registerTitanInstance(instance)
    scanRequested = true
end)
safeConnect(CollectionService:GetInstanceRemovedSignal("Titan"), function(instance)
    local model = findModel(instance)
    if model then
        local owner = Players:GetPlayerFromCharacter(model)
        if owner and model:GetAttribute("PlayerTitan") == true then
            candidates[model] = owner
        else
            candidates[model] = nil
        end
    end
    scanRequested = true
end)
safeConnect(Players.PlayerAdded, watchPlayer)
safeConnect(Players.PlayerRemoving, function(player)
    if player.Character then
        unwatchCharacter(player.Character)
    end
    scanRequested = true
end)

for _, player in ipairs(Players:GetPlayers()) do
    watchPlayer(player)
end
refreshCandidateRegistry()

Fluent:Notify({
    Title = "Titan Hunter",
    Content = "Optimized client monitor loaded.",
    SubContent = "Live client monitor | cached model parts | ESP off by default",
    Duration = 5,
})

local initialOk, initialError = xpcall(scanNow, debug.traceback)
if initialOk then
    updateUI()
else
    lastError = tostring(initialError)
    setParagraphIfChanged(diagnosticsInfo, "diagnostics", "Initial scan failed:\n" .. lastError)
end

-- No RenderStepped/Heartbeat loop. Poll at 2 Hz; scans occur at the configured interval.
task.spawn(function()
    while alive and not Fluent.Unloaded do
        local now = os.clock()
        local elapsed = now - lastScanAt
        local intervalDue = elapsed >= CONFIG.ScanInterval
        local manualDue = forceScanRequested and elapsed >= 0.5

        if (scanRequested and intervalDue) or intervalDue or manualDue then
            scanRequested = false
            forceScanRequested = false
            local ok, err = xpcall(scanNow, debug.traceback)
            if ok then
                updateUI()
            else
                lastError = tostring(err)
                warn("[TitanHunter] Scan failed: " .. lastError)
                setParagraphIfChanged(diagnosticsInfo, "diagnostics", "Scan failed:\n" .. lastError)
            end
        end
        task.wait(0.5)
    end
    cleanup()
end)

print("[TitanHunter] Optimized client monitor initialised.")
