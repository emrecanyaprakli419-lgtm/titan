--!nonstrict
-- Titan Hunter | Fluent client monitor
-- Read-only entity monitor for the Titan game.
-- Client-side only: no combat remotes, attacks, teleportation, or physics changes.
--
-- Runtime:
--   This version loads Fluent using the documented GitHub release loader.
--   It therefore expects a client environment that exposes loadstring + game:HttpGet.
--   A normal Roblox LocalScript cannot dynamically execute downloaded Lua source.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    warn("[TitanHunter] LocalPlayer is unavailable. This must run on the client.")
    return
end

--=============================================================================
-- Fluent bootstrap
--=============================================================================

local FLUENT_URL = "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua"

if type(loadstring) ~= "function" then
    warn("[TitanHunter] loadstring is unavailable in this runtime.")
    return
end

local httpOk, fluentSource = pcall(function()
    return game:HttpGet(FLUENT_URL)
end)
if not httpOk or type(fluentSource) ~= "string" or #fluentSource == 0 then
    warn("[TitanHunter] Fluent download failed: " .. tostring(fluentSource))
    return
end

local compileOk, fluentChunk = pcall(loadstring, fluentSource)
if not compileOk or type(fluentChunk) ~= "function" then
    warn("[TitanHunter] Fluent compile failed: " .. tostring(fluentChunk))
    return
end

local fluentOk, Fluent = pcall(fluentChunk)
if not fluentOk or type(Fluent) ~= "table" or type(Fluent.CreateWindow) ~= "function" then
    warn("[TitanHunter] Fluent failed to initialise: " .. tostring(Fluent))
    return
end

--=============================================================================
-- Configuration and runtime state
--=============================================================================

local CONFIG = {
    ScanInterval = 0.75,
    MaxTrackedEntities = 300,
    ESPEnabled = false,
    ShowLabels = true,
    ShowNPCs = true,
    ShowPlayerTitans = true,
    ESPMaxDistance = 1200,
    NPCColor = Color3.fromRGB(255, 166, 74),
    PlayerColor = Color3.fromRGB(70, 220, 235),
}

local alive = true
local scanRequested = true
local scanCount = 0
local lastScanAt = 0
local lastError = ""
local searchText = ""
local selectedKey = nil
local nextSessionId = 0

local idByModel = setmetatable({}, { __mode = "k" })
local records = {}
local recordsByKey = {}
local targetLabelToKey = {}
local playerLabelToKey = {}
local connections = {}
local visuals = {}
local watchedCharacters = setmetatable({}, { __mode = "k" })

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
    table.insert(connections, connection)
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
    end
    if model:GetAttribute("Transforming") == true then
        return "TRANSFORMING"
    end
    if model:GetAttribute("InCrystal") == true then
        return "CRYSTAL"
    end
    if model:GetAttribute("Invincible") == true then
        return "INVINCIBLE"
    end
    if humanoid then
        return "ACTIVE"
    end
    return "NO HUMANOID"
end

local function makeRecord(model, owner)
    if not model or not model:IsDescendantOf(Workspace) then
        return nil
    end

    local humanoid = findHumanoid(model)
    local root = findRoot(model)
    if not root then
        return nil
    end

    local entityType = (owner or model:GetAttribute("PlayerTitan") == true) and "PLAYER" or "NPC"
    local sessionId = getSessionId(model)
    local key = owner and ("PLAYER:" .. tostring(owner.UserId)) or ("NPC:" .. tostring(sessionId))
    local form = model:GetAttribute("ShifterType")
        or model:GetAttribute("TitanForm")
        or "Pure"

    local health = humanoid and humanoid.Health or tonumber(model:GetAttribute("Health")) or 0
    local maxHealth = humanoid and humanoid.MaxHealth
        or tonumber(model:GetAttribute("MaxHealth"))
        or math.max(health, 1)

    local localRoot = getLocalRoot()
    local distance = localRoot and (root.Position - localRoot.Position).Magnitude or math.huge
    local nape = model:FindFirstChild("Nape", true)

    return {
        Key = key,
        Model = model,
        Owner = owner,
        DisplayName = owner and owner.DisplayName or model.Name,
        Username = owner and owner.Name or nil,
        EntityType = entityType,
        Form = tostring(form),
        Humanoid = humanoid,
        Root = root,
        Nape = nape,
        HasNape = nape ~= nil,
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

-- The game archive confirms NPC Titans use CollectionService tag "Titan".
-- Player transformations are Character models with PlayerTitan = true.
local function collectCandidates()
    local candidates = {}

    local ok, tagged = pcall(function()
        return CollectionService:GetTagged("Titan")
    end)
    if ok and type(tagged) == "table" then
        for _, instance in ipairs(tagged) do
            local model = findModel(instance)
            if model then
                local owner = Players:GetPlayerFromCharacter(model)
                if owner then
                    if model:GetAttribute("PlayerTitan") == true then
                        candidates[model] = owner
                    end
                else
                    candidates[model] = false
                end
            end
        end
    end

    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        if character and character:GetAttribute("PlayerTitan") == true then
            candidates[character] = player
        end
    end

    return candidates
end

local function scanNow()
    local nextRecords = {}
    local nextByKey = {}
    local candidates = collectCandidates()

    for model, ownerValue in pairs(candidates) do
        local owner = ownerValue
        if ownerValue == false then
            owner = nil
        end
        local ok, record = pcall(makeRecord, model, owner)
        if ok and record then
            table.insert(nextRecords, record)
            nextByKey[record.Key] = record
        elseif not ok then
            lastError = tostring(record)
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

local function getSelectedRecord()
    return selectedKey and recordsByKey[selectedKey] or nil
end

local function formatDistance(distance)
    if distance == math.huge then
        return "unknown"
    end
    return string.format("%.0f studs", distance)
end

local function makeTargetLabel(record)
    return string.format(
        "%s | %s | %s | #%d",
        record.EntityType,
        record.DisplayName,
        formatDistance(record.Distance),
        record.SessionId
    )
end

local function matchesSearch(record)
    if searchText == "" then
        return true
    end
    local needle = string.lower(searchText)
    local haystack = string.lower(table.concat({
        record.DisplayName,
        record.Username or "",
        record.EntityType,
        record.Form,
        record.Status,
    }, " "))
    return string.find(haystack, needle, 1, true) ~= nil
end

--=============================================================================
-- Fluent window
--=============================================================================

local camera = Workspace.CurrentCamera
local viewport = camera and camera.ViewportSize or Vector2.new(900, 650)
local isNarrow = viewport.X < 600 or UserInputService.TouchEnabled
local windowWidth = math.clamp(viewport.X - 20, 320, 620)
local windowHeight = math.clamp(viewport.Y - 80, 380, 560)
local tabWidth = isNarrow and 112 or 145

local Window = Fluent:CreateWindow({
    Title = "TITAN HUNTER",
    SubTitle = "CLIENT ENTITY MONITOR",
    TabWidth = tabWidth,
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

local dashboardInfo = Tabs.Dashboard:AddParagraph({
    Title = "Live overview",
    Content = "Starting entity scan...",
})

local selectedInfo = Tabs.Titans:AddParagraph({
    Title = "Selected titan",
    Content = "Choose an entity from the dropdown below.",
})

local playerInfo = Tabs.Players:AddParagraph({
    Title = "Player titan details",
    Content = "PlayerTitan characters will appear here when detected.",
})

local diagnosticsInfo = Tabs.Diagnostics:AddParagraph({
    Title = "Runtime diagnostics",
    Content = "Initialising...",
})

local targetDropdown = Tabs.Titans:AddDropdown("TitanTarget", {
    Title = "Entity selector",
    Description = "Sorted by distance. The list refreshes automatically.",
    Values = {},
    Multi = false,
    Default = nil,
    AllowNull = true,
})

targetDropdown:OnChanged(function(value)
    selectedKey = value and targetLabelToKey[value] or nil
end)

local playerDropdown = Tabs.Players:AddDropdown("PlayerTitanTarget", {
    Title = "Player titan selector",
    Description = "Only player characters with PlayerTitan = true.",
    Values = {},
    Multi = false,
    Default = nil,
    AllowNull = true,
})

playerDropdown:OnChanged(function(value)
    selectedKey = value and playerLabelToKey[value] or nil
end)

Tabs.Titans:AddInput("TargetSearch", {
    Title = "Search entities",
    Description = "Filter by player name, titan form, type, or state.",
    Default = "",
    Placeholder = "e.g. Pure, Female, ACTIVE...",
    Numeric = false,
    Finished = false,
    Callback = function(value)
        searchText = tostring(value or "")
        scanRequested = true
    end,
})

Tabs.Dashboard:AddButton({
    Title = "Scan now",
    Description = "Refresh the local titan registry immediately.",
    Callback = function()
        scanRequested = true
        Fluent:Notify({
            Title = "Titan Hunter",
            Content = "Scan requested.",
            Duration = 2,
        })
    end,
})

Tabs.Dashboard:AddButton({
    Title = "Clear selected target",
    Description = "Remove the current selection without affecting the game.",
    Callback = function()
        selectedKey = nil
        targetDropdown:SetValue(nil)
        playerDropdown:SetValue(nil)
    end,
})

Tabs.Visuals:AddParagraph({
    Title = "Local visual overlay",
    Content = "Highlights and labels are created locally for your client only. They do not modify server state.",
})

Tabs.Visuals:AddToggle("ESPEnabled", {
    Title = "Enable titan highlights",
    Default = CONFIG.ESPEnabled,
    Callback = function(value)
        CONFIG.ESPEnabled = value == true
        scanRequested = true
    end,
})

Tabs.Visuals:AddToggle("ShowLabels", {
    Title = "Show name / distance labels",
    Default = CONFIG.ShowLabels,
    Callback = function(value)
        CONFIG.ShowLabels = value == true
        scanRequested = true
    end,
})

Tabs.Visuals:AddToggle("ShowNPCs", {
    Title = "Show NPC titans",
    Default = CONFIG.ShowNPCs,
    Callback = function(value)
        CONFIG.ShowNPCs = value == true
        scanRequested = true
    end,
})

Tabs.Visuals:AddToggle("ShowPlayerTitans", {
    Title = "Show player titans",
    Default = CONFIG.ShowPlayerTitans,
    Callback = function(value)
        CONFIG.ShowPlayerTitans = value == true
        scanRequested = true
    end,
})

Tabs.Visuals:AddSlider("ESPMaxDistance", {
    Title = "Maximum overlay distance",
    Description = "Entities farther away will not receive a local overlay.",
    Default = CONFIG.ESPMaxDistance,
    Min = 100,
    Max = 3000,
    Rounding = 0,
    Callback = function(value)
        CONFIG.ESPMaxDistance = tonumber(value) or 1200
        scanRequested = true
    end,
})

local npcColorPicker = Tabs.Visuals:AddColorpicker("NPCColor", {
    Title = "NPC highlight color",
    Default = CONFIG.NPCColor,
})
npcColorPicker:OnChanged(function()
    CONFIG.NPCColor = npcColorPicker.Value
    scanRequested = true
end)

local playerColorPicker = Tabs.Visuals:AddColorpicker("PlayerTitanColor", {
    Title = "Player titan highlight color",
    Default = CONFIG.PlayerColor,
})
playerColorPicker:OnChanged(function()
    CONFIG.PlayerColor = playerColorPicker.Value
    scanRequested = true
end)

Tabs.Settings:AddSlider("ScanInterval", {
    Title = "Scan interval",
    Description = "Lower values update more frequently and use more client resources.",
    Default = CONFIG.ScanInterval,
    Min = 0.25,
    Max = 3,
    Rounding = 2,
    Callback = function(value)
        CONFIG.ScanInterval = math.clamp(tonumber(value) or 0.75, 0.25, 3)
    end,
})

Tabs.Settings:AddDropdown("InterfaceTheme", {
    Title = "Interface theme",
    Description = "Change the Fluent interface theme.",
    Values = Fluent.Themes,
    Default = Fluent.Theme,
    Callback = function(value)
        Fluent:SetTheme(value)
    end,
})

Tabs.Diagnostics:AddButton({
    Title = "Run diagnostics",
    Description = "Check titan tags, player forms, and current client state.",
    Callback = function()
        scanRequested = true
        local taggedCount = 0
        local tagOk, tagged = pcall(function()
            return CollectionService:GetTagged("Titan")
        end)
        if tagOk and type(tagged) == "table" then
            taggedCount = #tagged
        end

        local playerTitanCount = 0
        for _, player in ipairs(Players:GetPlayers()) do
            local character = player.Character
            if character and character:GetAttribute("PlayerTitan") == true then
                playerTitanCount = playerTitanCount + 1
            end
        end

        diagnosticsInfo:SetDesc(string.format(
            "Client: OK\nStudio restriction: removed\nTitan tag source: %d tagged instance(s)\nPlayerTitan characters: %d\nTracked entities: %d\nScans completed: %d\nLast error: %s",
            taggedCount,
            playerTitanCount,
            #records,
            scanCount,
            lastError ~= "" and lastError or "none"
        ))
    end,
})

--=============================================================================
-- Entity details, dropdown refresh, and local ESP
--=============================================================================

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
        "Nape part: " .. (record.HasNape and "detected" or "not replicated / not found"),
        "State: " .. record.Status,
    }, "\n")
end

local function refreshDropdowns()
    local targetValues = {}
    local playerValues = {}
    local nextTargetMap = {}
    local nextPlayerMap = {}
    local selectedTargetLabel = nil
    local selectedPlayerLabel = nil

    for _, record in ipairs(records) do
        if matchesSearch(record) then
            local label = makeTargetLabel(record)
            if record.EntityType == "PLAYER" then
                table.insert(playerValues, label)
                nextPlayerMap[label] = record.Key
            else
                table.insert(targetValues, label)
                nextTargetMap[label] = record.Key
            end

            if record.Key == selectedKey then
                if record.EntityType == "PLAYER" then
                    selectedPlayerLabel = label
                else
                    selectedTargetLabel = label
                end
            end
        end
    end

    targetLabelToKey = nextTargetMap
    playerLabelToKey = nextPlayerMap

    targetDropdown:SetValues(targetValues)
    playerDropdown:SetValues(playerValues)

    targetDropdown:SetValue(selectedTargetLabel)
    playerDropdown:SetValue(selectedPlayerLabel)
end

local function destroyVisual(model)
    local visual = visuals[model]
    if not visual then
        return
    end

    if visual.Highlight then
        visual.Highlight:Destroy()
    end
    if visual.Billboard then
        visual.Billboard:Destroy()
    end
    visuals[model] = nil
end

local function createVisual(record)
    local model = record.Model
    local highlight = Instance.new("Highlight")
    highlight.Name = "TitanHunterHighlight"
    highlight.Adornee = model
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillTransparency = 0.84
    highlight.OutlineTransparency = 0.08
    highlight.Parent = overlayFolder

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "TitanHunterLabel"
    billboard.Adornee = record.Root
    billboard.AlwaysOnTop = true
    billboard.LightInfluence = 0
    billboard.MaxDistance = CONFIG.ESPMaxDistance
    billboard.Size = UDim2.fromOffset(190, 42)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
    billboard.Enabled = CONFIG.ShowLabels
    billboard.Parent = overlayFolder

    local label = Instance.new("TextLabel")
    label.Name = "Text"
    label.BackgroundColor3 = Color3.fromRGB(14, 18, 24)
    label.BackgroundTransparency = 0.18
    label.BorderSizePixel = 0
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 12
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.TextStrokeTransparency = 0.65
    label.TextWrapped = true
    label.Parent = billboard

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = label

    visuals[model] = {
        Highlight = highlight,
        Billboard = billboard,
        Label = label,
    }
end

local function updateVisuals()
    local activeModels = {}

    if CONFIG.ESPEnabled then
        for _, record in ipairs(records) do
            local allowedType = (record.EntityType == "NPC" and CONFIG.ShowNPCs)
                or (record.EntityType == "PLAYER" and CONFIG.ShowPlayerTitans)
            local inRange = record.Distance <= CONFIG.ESPMaxDistance

            if allowedType and inRange and record.Model and record.Model.Parent then
                activeModels[record.Model] = true
                local visual = visuals[record.Model]
                if not visual then
                    createVisual(record)
                    visual = visuals[record.Model]
                end

                local color = record.EntityType == "PLAYER" and CONFIG.PlayerColor or CONFIG.NPCColor
                visual.Highlight.FillColor = color
                visual.Highlight.OutlineColor = color
                visual.Billboard.Adornee = record.Root
                visual.Billboard.MaxDistance = CONFIG.ESPMaxDistance
                visual.Billboard.Enabled = CONFIG.ShowLabels
                visual.Label.Text = string.format(
                    "%s  |  %s\n%s  |  %.0f%% HP  |  %s",
                    record.EntityType,
                    record.DisplayName,
                    record.Form,
                    record.HealthPercent,
                    formatDistance(record.Distance)
                )
            end
        end
    end

    for model in pairs(visuals) do
        if not activeModels[model] then
            destroyVisual(model)
        end
    end
end

local function updateUI()
    local npcCount = 0
    local playerCount = 0
    local activeCount = 0
    local deadCount = 0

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

    local selected = getSelectedRecord()
    local nearest = records[1]
    dashboardInfo:SetDesc(string.format(
        "Tracked entities: %d\nNPC titans: %d | Player titans: %d\nActive: %d | Dead: %d\nScans completed: %d\nLast scan: %.2fs ago\nNearest: %s",
        #records,
        npcCount,
        playerCount,
        activeCount,
        deadCount,
        scanCount,
        lastScanAt > 0 and (os.clock() - lastScanAt) or 0,
        nearest and (nearest.DisplayName .. " - " .. formatDistance(nearest.Distance)) or "none"
    ))

    selectedInfo:SetDesc(buildRecordDetails(selected))
    if selected and selected.EntityType == "PLAYER" then
        playerInfo:SetDesc(buildRecordDetails(selected))
    else
        playerInfo:SetDesc("Select a player titan to inspect its form, health, distance, and state.")
    end

    refreshDropdowns()
    updateVisuals()
end

--=============================================================================
-- Attribute / tag event watchers
--=============================================================================

local function watchCharacter(character)
    if not character or watchedCharacters[character] then
        return
    end
    watchedCharacters[character] = true

    for _, attributeName in ipairs({
        "PlayerTitan",
        "ShifterType",
        "TitanForm",
        "Dead",
        "Transforming",
        "InCrystal",
        "Invincible",
    }) do
        safeConnect(character:GetAttributeChangedSignal(attributeName), function()
            scanRequested = true
        end)
    end

    scanRequested = true
end

local function watchPlayer(player)
    if player.Character then
        watchCharacter(player.Character)
    end
    safeConnect(player.CharacterAdded, function(character)
        watchCharacter(character)
    end)
end

safeConnect(CollectionService:GetInstanceAddedSignal("Titan"), function()
    scanRequested = true
end)

safeConnect(CollectionService:GetInstanceRemovedSignal("Titan"), function()
    scanRequested = true
end)

safeConnect(Players.PlayerAdded, function(player)
    watchPlayer(player)
end)

safeConnect(Players.PlayerRemoving, function()
    scanRequested = true
end)

for _, player in ipairs(Players:GetPlayers()) do
    watchPlayer(player)
end

-- LocalPlayer is already covered by the Players:GetPlayers() watcher above.

--=============================================================================
-- Cleanup and main update loop
--=============================================================================

local function cleanup()
    if not alive then
        return
    end
    alive = false

    for _, connection in ipairs(connections) do
        if connection and connection.Connected then
            connection:Disconnect()
        end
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
    Description = "Disconnect events and remove all client-only overlays.",
    Callback = function()
        cleanup()
        Fluent:Destroy()
    end,
})

Fluent:Notify({
    Title = "Titan Hunter",
    Content = "Fluent client monitor loaded.",
    SubContent = "Studio-only guard removed.",
    Duration = 5,
})

local initialOk, initialError = xpcall(scanNow, debug.traceback)
if initialOk then
    updateUI()
else
    lastError = tostring(initialError)
    diagnosticsInfo:SetDesc("Initial scan failed:\n" .. lastError)
end

-- One bounded polling loop; no per-frame entity scan is created.
task.spawn(function()
    while alive and not Fluent.Unloaded do
        local now = os.clock()
        if scanRequested or (now - lastScanAt) >= CONFIG.ScanInterval then
            scanRequested = false
            local ok, err = xpcall(scanNow, debug.traceback)
            if ok then
                updateUI()
            else
                lastError = tostring(err)
                warn("[TitanHunter] Scan failed: " .. lastError)
                diagnosticsInfo:SetDesc("Scan error:\n" .. lastError)
            end
        end
        task.wait(0.1)
    end

    cleanup()
end)

print("[TitanHunter] Fluent client monitor initialised.")
