--!nocheck
-- Titan Hunter Fluent v4.0
-- Optimised NPC registry + consent-based player test roster.
-- NPC snap-and-hit is restricted to TitanHunterTestNPC.
-- Player snap-and-hit requires target opt-in plus an authorised server test operator.

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    warn("[TitanHunter] LocalPlayer unavailable.")
    return
end

local VERSION = "4.0.0"
local MONITOR_TAG = "Titan"
local TEST_NPC_TAG = "TitanHunterTestNPC"
local REMOTE_NAME = "TitanHunterTestRF"
local FLUENT_URL = "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua"

local GlobalEnv = _G
pcall(function()
    if type(getgenv) == "function" then
        GlobalEnv = getgenv()
    end
end)

if type(GlobalEnv.TitanHunterCleanup) == "function" then
    pcall(GlobalEnv.TitanHunterCleanup)
end

local function loadFluent()
    if type(GlobalEnv.Fluent) == "table"
        and type(GlobalEnv.Fluent.CreateWindow) == "function" then
        return GlobalEnv.Fluent
    end
    if type(loadstring) ~= "function" then
        error("loadstring unavailable. Use a client runtime that supports the Fluent bootstrap, or bundle Fluent as a ModuleScript.")
    end

    local ok, source = pcall(function()
        return game:HttpGet(FLUENT_URL)
    end)
    if not ok or type(source) ~= "string" or #source == 0 then
        error("Fluent download failed: " .. tostring(source))
    end

    local compileOk, chunk = pcall(loadstring, source)
    if not compileOk or type(chunk) ~= "function" then
        error("Fluent compilation failed: " .. tostring(chunk))
    end

    local runOk, library = pcall(chunk)
    if not runOk or type(library) ~= "table" or type(library.CreateWindow) ~= "function" then
        error("Fluent initialisation failed: " .. tostring(library))
    end
    return library
end

local fluentOk, fluentResult = pcall(loadFluent)
if not fluentOk then
    warn("[TitanHunter] " .. tostring(fluentResult))
    return
end
local Fluent = fluentResult

local CONFIG = {
    AutoRefresh = true,
    ScanInterval = 4,
    MaxTrackedNPCs = 100,
    ShowInactive = true,
    AutoSelectNearest = false,
    ESPEnabled = false,
    ESPLabels = true,
    ESPMode = "Tracked NPCs",
    ESPRange = 900,
    MaxVisuals = 12,
    SortMode = "Nearest",
    AutoSnapAttack = false,
    AutoActionInterval = 2,
    AutoPlayerSnapAttack = false,
    PlayerAutoActionInterval = 2.2,
}

local alive = true
local scanBusy = false
local scanRequested = true
local lastError = "none"
local scanCount = 0
local taggedEntryCount = 0
local lastScanAt = 0
local lastScanDuration = 0
local lastActionAt = 0
local lastActionMessage = "Test service not checked."
local serverAuthorized = false
local serverEnabled = false
local maxSnapDistance = 120
local searchQuery = ""
local selectedModel = nil
local selectedPlayer = nil
local nextAutoPlayerActionAt = 0
local modelSessionIds = setmetatable({}, { __mode = "k" })
local nextModelSessionId = 0

local candidates = {}
local records = {}
local recordsByModel = {}
local metadataCache = setmetatable({}, { __mode = "k" })
local visuals = {}
local connections = {}
local playerCharacterSet = setmetatable({}, { __mode = "k" })
local playerLabels = {}
local playerLabelToObject = {}

local visualFolder = Instance.new("Folder")
visualFolder.Name = "TitanHunter_v4_LocalVisuals"
visualFolder.Parent = Workspace

local function connect(signal, callback)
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

local function registerPlayerCharacter(player, character)
    if character then
        playerCharacterSet[character] = true
    end
end

for _, player in ipairs(Players:GetPlayers()) do
    registerPlayerCharacter(player, player.Character)
    connect(player.CharacterAdded, function(character)
        registerPlayerCharacter(player, character)
        scanRequested = true
    end)
    connect(player.CharacterRemoving, function(character)
        playerCharacterSet[character] = nil
    end)
end

connect(Players.PlayerAdded, function(player)
    connect(player.CharacterAdded, function(character)
        registerPlayerCharacter(player, character)
        scanRequested = true
    end)
    connect(player.CharacterRemoving, function(character)
        playerCharacterSet[character] = nil
    end)
    if player.Character then
        registerPlayerCharacter(player, player.Character)
    end
end)

local function isPlayerCharacterOrDescendant(instance)
    local node = instance
    while node and node ~= Workspace do
        if playerCharacterSet[node] then
            return true
        end
        node = node.Parent
    end
    if instance:IsA("Model") and Players:GetPlayerFromCharacter(instance) then
        return true
    end
    return false
end

local function resolveModel(instance)
    if not instance then return nil end
    if instance:IsA("Model") then return instance end
    return instance:FindFirstAncestorOfClass("Model")
end

local function isMonitoredModel(model)
    return CollectionService:HasTag(model, MONITOR_TAG)
        or CollectionService:HasTag(model, TEST_NPC_TAG)
end

local function addCandidate(instance)
    local model = resolveModel(instance)
    if not model or not model:IsDescendantOf(Workspace) then return end
    if isPlayerCharacterOrDescendant(model) then return end
    if isMonitoredModel(model) then
        candidates[model] = true
        scanRequested = true
    end
end

local function removeCandidate(instance)
    local model = resolveModel(instance)
    if not model then return end
    if not isMonitoredModel(model) then
        candidates[model] = nil
        recordsByModel[model] = nil
        metadataCache[model] = nil
        if selectedModel == model then selectedModel = nil end
        local visual = visuals[model]
        if visual then
            if visual.Highlight then visual.Highlight:Destroy() end
            if visual.Billboard then visual.Billboard:Destroy() end
            visuals[model] = nil
        end
    end
    scanRequested = true
end

local function findHumanoid(model)
    return model:FindFirstChildOfClass("Humanoid")
        or model:FindFirstChildWhichIsA("Humanoid", true)
end

local function findRoot(model)
    local root = model:FindFirstChild("HumanoidRootPart", true)
    if root and root:IsA("BasePart") then return root end
    if model.PrimaryPart then return model.PrimaryPart end
    local torso = model:FindFirstChild("UpperTorso", true)
        or model:FindFirstChild("Torso", true)
    if torso and torso:IsA("BasePart") then return torso end
    return model:FindFirstChildWhichIsA("BasePart", true)
end

local function findNape(model)
    local nape = model:FindFirstChild("NapeHitbox", true)
        or model:FindFirstChild("Nape", true)
    if nape and nape:IsA("BasePart") then return nape end
    return nil
end

local function getModelSessionId(model)
    local id = modelSessionIds[model]
    if id then return id end
    nextModelSessionId += 1
    modelSessionIds[model] = nextModelSessionId
    return nextModelSessionId
end

local function validCachedPart(part, model)
    return part ~= nil and part.Parent ~= nil and part:IsDescendantOf(model)
end

local function getMetadata(model)
    local now = os.clock()
    local cached = metadataCache[model]
    if cached then
        local rootValid = validCachedPart(cached.Root, model)
        local humanoidValid = cached.Humanoid
            and cached.Humanoid.Parent
            and cached.Humanoid:IsDescendantOf(model)
        local freshFor = (rootValid and humanoidValid) and 8 or 1.5
        if now - cached.ResolvedAt < freshFor then
            return cached
        end
    end

    local metadata = {
        Humanoid = findHumanoid(model),
        Root = findRoot(model),
        Nape = findNape(model),
        ResolvedAt = now,
    }
    metadataCache[model] = metadata
    return metadata
end

local function getLocalRoot()
    local character = LocalPlayer.Character
    if not character then return nil end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
        return nil
    end
    return root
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

local function getForm(model)
    return tostring(model:GetAttribute("ShifterType")
        or model:GetAttribute("TitanForm")
        or "Pure")
end

local function makeRecord(model, localRoot)
    if not model.Parent or not model:IsDescendantOf(Workspace)
        or isPlayerCharacterOrDescendant(model) or not isMonitoredModel(model) then
        return nil
    end

    local meta = getMetadata(model)
    local root = meta.Root
    if not validCachedPart(root, model) then return nil end

    local humanoid = meta.Humanoid
    local health = (humanoid and humanoid.Health)
        or tonumber(model:GetAttribute("Health"))
        or 0
    local maxHealth = (humanoid and humanoid.MaxHealth)
        or tonumber(model:GetAttribute("MaxHealth"))
        or math.max(health, 1)
    local distance = localRoot and (root.Position - localRoot.Position).Magnitude or math.huge

    return {
        Model = model,
        SessionId = getModelSessionId(model),
        Name = model.Name,
        Form = getForm(model),
        Status = getStatus(model, humanoid),
        Humanoid = humanoid,
        Root = root,
        Nape = meta.Nape,
        Health = math.max(0, health),
        MaxHealth = math.max(1, maxHealth),
        HealthPercent = math.clamp((maxHealth > 0 and health / maxHealth or 0) * 100, 0, 100),
        Distance = distance,
        IsTestNPC = CollectionService:HasTag(model, TEST_NPC_TAG),
    }
end

local function isVisibleRecord(record)
    if not CONFIG.ShowInactive and (
        record.Status == "DEAD"
        or record.Status == "TRANSFORMING"
        or record.Status == "CRYSTAL"
        or record.Status == "NO HUMANOID"
    ) then
        return false
    end

    if searchQuery ~= "" then
        local haystack = string.lower(record.Name .. " " .. record.Form .. " " .. record.Status)
        if not string.find(haystack, searchQuery, 1, true) then return false end
    end
    return true
end

local function sortRecords()
    table.sort(records, function(a, b)
        if CONFIG.SortMode == "Lowest HP" and a.HealthPercent ~= b.HealthPercent then
            return a.HealthPercent < b.HealthPercent
        elseif CONFIG.SortMode == "Highest HP" and a.HealthPercent ~= b.HealthPercent then
            return a.HealthPercent > b.HealthPercent
        elseif CONFIG.SortMode == "Name" then
            return string.lower(a.Name) < string.lower(b.Name)
        end
        return a.Distance < b.Distance
    end)
end

local function clearVisual(model)
    local visual = visuals[model]
    if not visual then return end
    if visual.Highlight then visual.Highlight:Destroy() end
    if visual.Billboard then visual.Billboard:Destroy() end
    visuals[model] = nil
end

local function clearAllVisuals()
    for model in pairs(visuals) do clearVisual(model) end
end

local function createVisual(model, root)
    local highlight = Instance.new("Highlight")
    highlight.Name = "TitanHunter_v4_Highlight"
    highlight.Adornee = model
    highlight.DepthMode = Enum.HighlightDepthMode.Occluded
    highlight.FillColor = Color3.fromRGB(228, 143, 78)
    highlight.OutlineColor = Color3.fromRGB(255, 220, 170)
    highlight.FillTransparency = 0.9
    highlight.OutlineTransparency = 0.15
    highlight.Parent = visualFolder

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "TitanHunter_v4_Label"
    billboard.Adornee = root
    billboard.Size = UDim2.fromOffset(200, 42)
    billboard.StudsOffset = Vector3.new(0, 4, 0)
    billboard.AlwaysOnTop = true
    billboard.LightInfluence = 0
    billboard.MaxDistance = CONFIG.ESPRange
    billboard.Parent = visualFolder

    local label = Instance.new("TextLabel")
    label.Name = "Info"
    label.BackgroundTransparency = 1
    label.Size = UDim2.fromScale(1, 1)
    label.Font = Enum.Font.GothamSemibold
    label.TextSize = 11
    label.TextColor3 = Color3.new(1, 1, 1)
    label.TextStrokeTransparency = 0.25
    label.TextWrapped = true
    label.Parent = billboard

    visuals[model] = { Highlight = highlight, Billboard = billboard, Label = label }
    return visuals[model]
end

local function getSelectedRecord()
    return selectedModel and recordsByModel[selectedModel] or nil
end

local function getNearestRecord()
    local nearest
    for _, record in ipairs(records) do
        if not nearest or record.Distance < nearest.Distance then nearest = record end
    end
    return nearest
end

local function updateDistancesAndHealth()
    local localRoot = getLocalRoot()
    local filtered = {}
    local newByModel = {}

    for _, record in ipairs(records) do
        local model = record.Model
        if model.Parent and model:IsDescendantOf(Workspace)
            and validCachedPart(record.Root, model) and isMonitoredModel(model) then
            record.Distance = localRoot and (record.Root.Position - localRoot.Position).Magnitude or math.huge
            if record.Humanoid and record.Humanoid.Parent then
                record.Health = math.max(0, record.Humanoid.Health)
                record.MaxHealth = math.max(1, record.Humanoid.MaxHealth)
                record.HealthPercent = math.clamp(record.Health / record.MaxHealth * 100, 0, 100)
                record.Status = getStatus(model, record.Humanoid)
            end
            table.insert(filtered, record)
            newByModel[model] = record
        else
            clearVisual(model)
        end
    end

    records = filtered
    recordsByModel = newByModel
    if selectedModel and not recordsByModel[selectedModel] then selectedModel = nil end
end

local function scanNow()
    if scanBusy or not alive then return end
    scanBusy = true
    local started = os.clock()

    local ok, err = xpcall(function()
        local localRoot = getLocalRoot()
        local nextRecords = {}
        local nextByModel = {}
        local seen = 0

        for model in pairs(candidates) do
            if not model.Parent or not model:IsDescendantOf(Workspace) or not isMonitoredModel(model) then
                candidates[model] = nil
            elseif not isPlayerCharacterOrDescendant(model) then
                local record = makeRecord(model, localRoot)
                if record then
                    table.insert(nextRecords, record)
                    nextByModel[model] = record
                end
            end

            seen += 1
            if seen % 30 == 0 then
                task.wait()
            end
        end

        records = nextRecords
        recordsByModel = nextByModel
        taggedEntryCount = seen

        table.sort(records, function(a, b) return a.Distance < b.Distance end)
        while #records > CONFIG.MaxTrackedNPCs do
            local removed = table.remove(records)
            recordsByModel[removed.Model] = nil
            clearVisual(removed.Model)
        end
        sortRecords()

        if selectedModel and not recordsByModel[selectedModel] then selectedModel = nil end
        if CONFIG.AutoSelectNearest and not selectedModel then
            local nearest = getNearestRecord()
            selectedModel = nearest and nearest.Model or nil
        end

        scanCount += 1
        lastScanAt = os.clock()
        lastError = "none"
    end, debug.traceback)

    lastScanDuration = os.clock() - started
    if not ok then
        lastError = tostring(err)
        warn("[TitanHunter] Scan failed: " .. lastError)
    end
    scanBusy = false
end

local function updateVisuals()
    if not CONFIG.ESPEnabled then
        clearAllVisuals()
        return
    end

    local permitted = {}
    local count = 0
    for _, record in ipairs(records) do
        if count >= CONFIG.MaxVisuals then break end
        if record.Distance <= CONFIG.ESPRange then
            permitted[record.Model] = true
            count += 1
        end
    end

    for model in pairs(visuals) do
        if not permitted[model] then clearVisual(model) end
    end

    for _, record in ipairs(records) do
        if permitted[record.Model] then
            local visual = visuals[record.Model]
            if not visual then visual = createVisual(record.Model, record.Root) end
            visual.Highlight.Adornee = record.Model
            visual.Highlight.FillColor = record.Model == selectedModel
                and Color3.fromRGB(65, 205, 170)
                or Color3.fromRGB(228, 143, 78)
            visual.Billboard.Enabled = CONFIG.ESPLabels
            visual.Billboard.Adornee = record.Root
            visual.Billboard.MaxDistance = CONFIG.ESPRange
            visual.Label.Text = string.format(
                "%s  •  %s\n%.0f%% HP  |  %.0f studs",
                record.Name,
                record.IsTestNPC and "TEST NPC" or record.Form,
                record.HealthPercent,
                record.Distance
            )
        end
    end
end

local function getPlayerRecords()
    local localRoot = getLocalRoot()
    local output = {}
    local labelMap = {}

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LocalPlayer and player:GetAttribute("TH_PvPTestOptIn") == true then
            local character = player.Character
            local humanoid = character and character:FindFirstChildOfClass("Humanoid")
            local root = character and character:FindFirstChild("HumanoidRootPart")
            local distance = (localRoot and root and root:IsA("BasePart"))
                and (root.Position - localRoot.Position).Magnitude or math.huge
            local label = string.format("%s (@%s) [%d]", player.DisplayName, player.Name, player.UserId % 10000)
            table.insert(output, label)
            labelMap[label] = player
        end
    end

    table.sort(output)
    playerLabelToObject = labelMap
    return output
end

local function getSelectedPlayerText()
    local player = selectedPlayer
    if not player or player.Parent ~= Players
        or player:GetAttribute("TH_PvPTestOptIn") ~= true then
        return "No opted-in PvP test participant selected.\nPlayers appear only while their own PvP test opt-in is enabled."
    end

    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local localRoot = getLocalRoot()
    local distance = (root and localRoot and root:IsA("BasePart"))
        and (root.Position - localRoot.Position).Magnitude or math.huge

    return table.concat({
        "OPTED-IN PvP TEST PARTICIPANT",
        "Display: " .. player.DisplayName,
        "Username: @" .. player.Name,
        "UserId: " .. tostring(player.UserId),
        "State: " .. (humanoid and (humanoid.Health > 0 and "ALIVE" or "DEAD") or "NO CHARACTER"),
        humanoid and string.format("Health: %.0f / %.0f", humanoid.Health, humanoid.MaxHealth) or "Health: unavailable",
        "Distance: " .. (distance < math.huge and string.format("%.1f studs", distance) or "unknown"),
        "",
        "Test actions require target opt-in, an authorised operator, and server test mode.",
    }, "\n")
end

local function getSelectedNpcText()
    local record = getSelectedRecord()
    if not record then
        return "No NPC selected.\nTag NPC models with Titan or TitanHunterTestNPC."
    end

    return table.concat({
        "SELECTED NPC",
        "Name: " .. record.Name,
        "Form: " .. record.Form,
        "State: " .. record.Status,
        string.format("Health: %.0f / %.0f (%.1f%%)", record.Health, record.MaxHealth, record.HealthPercent),
        string.format("Distance: %.1f studs", record.Distance),
        "Nape part: " .. (record.Nape and "found" or "not found"),
        "Test automation: " .. (record.IsTestNPC and "SERVER ENABLED" or "MONITOR ONLY"),
        "Position: " .. tostring(record.Root.Position),
    }, "\n")
end

local function getDashboardText()
    local active, dead, other = 0, 0, 0
    for _, record in ipairs(records) do
        if record.Status == "ACTIVE" then active += 1
        elseif record.Status == "DEAD" then dead += 1
        else other += 1 end
    end
    local nearest = getNearestRecord()
    return table.concat({
        "TITAN HUNTER v" .. VERSION,
        "Tracked NPCs: " .. tostring(#records) .. " / " .. tostring(CONFIG.MaxTrackedNPCs),
        string.format("Active: %d  |  Dead: %d  |  Other: %d", active, dead, other),
        "Nearest: " .. (nearest and (nearest.Name .. string.format(" • %.1f studs", nearest.Distance)) or "none"),
        "Selected: " .. (getSelectedRecord() and getSelectedRecord().Name or "none"),
        "Server test service: " .. (serverAuthorized and "AUTHORISED" or (serverEnabled and "LOCKED" or "DISABLED")),
        "Last scan: " .. (lastScanAt > 0 and string.format("%.1fs ago", os.clock() - lastScanAt) or "not run"),
    }, "\n")
end

local function getMovementText()
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if not humanoid or not root or not root:IsA("BasePart") then
        return "Local character is not ready."
    end

    local velocity = root.AssemblyLinearVelocity
    return table.concat({
        "LOCAL MOVEMENT TELEMETRY",
        string.format("Health: %.0f / %.0f", humanoid.Health, humanoid.MaxHealth),
        string.format("WalkSpeed: %.1f", humanoid.WalkSpeed),
        string.format("Horizontal speed: %.1f studs/s", Vector3.new(velocity.X, 0, velocity.Z).Magnitude),
        "Humanoid state: " .. humanoid:GetState().Name,
        "Position: " .. tostring(root.Position),
        "",
        "Read-only. No movement or physics properties are modified.",
    }, "\n")
end

local function getPing()
    local ok, value = pcall(function()
        return Stats.Network.ServerStatsItem["Data Ping"]:GetValueString()
    end)
    return ok and tostring(value) or "unavailable"
end

local function getDiagnosticsText()
    local visualCount = 0
    for _ in pairs(visuals) do visualCount += 1 end
    return table.concat({
        "RUNTIME DIAGNOSTICS",
        "Version: " .. VERSION,
        "PlaceId: " .. tostring(game.PlaceId),
        "Tag registry entries: " .. tostring(taggedEntryCount),
        "Tracked records: " .. tostring(#records),
        "Active local overlays: " .. tostring(visualCount),
        "Scan count: " .. tostring(scanCount),
        string.format("Last scan duration: %.4f s", lastScanDuration),
        "Network ping: " .. getPing(),
        "Test service authorised: " .. tostring(serverAuthorized),
        "Last action: " .. lastActionMessage,
        "Last error: " .. lastError,
        "",
        "Discovery is event-driven; full registry refresh is throttled.",
    }, "\n")
end

local function notify(title, message)
    pcall(function()
        Fluent:Notify({ Title = title, Content = message, Duration = 4 })
    end)
end

local function focusNpc()
    local record = getSelectedRecord()
    local camera = Workspace.CurrentCamera
    if not record or not camera then
        notify("Titan Hunter", "Select an NPC first.")
        return
    end
    camera.CameraSubject = record.Humanoid or record.Root
end

local function focusPlayer()
    local player = selectedPlayer
    if not player or player.Parent ~= Players
        or player:GetAttribute("TH_TestParticipant") ~= true then
        notify("Titan Hunter", "Select an opted-in test participant.")
        return
    end
    local camera = Workspace.CurrentCamera
    local character = player.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    local root = character and character:FindFirstChild("HumanoidRootPart")
    if camera and (humanoid or root) then
        camera.CameraSubject = humanoid or root
    else
        notify("Titan Hunter", "The selected participant has no active character.")
    end
end

local function resetCamera()
    local camera = Workspace.CurrentCamera
    local character = LocalPlayer.Character
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if camera and humanoid then camera.CameraSubject = humanoid end
end

local function callTestService(action, target)
    local remote = game:GetService("ReplicatedStorage"):FindFirstChild(REMOTE_NAME)
    if not remote or not remote:IsA("RemoteFunction") then
        lastActionMessage = "Missing TitanHunterTestRF. Install the server Script."
        notify("Test service unavailable", lastActionMessage)
        return false
    end
    if not serverEnabled or not serverAuthorized then
        lastActionMessage = "Server test mode is disabled or this account is not authorised."
        notify("Test action blocked", lastActionMessage)
        return false
    end

    local ok, accepted, message = pcall(function()
        return remote:InvokeServer(action, target)
    end)
    if not ok then
        lastActionMessage = "Remote request failed: " .. tostring(accepted)
        notify("Test request failed", lastActionMessage)
        return false
    end

    lastActionMessage = tostring(message or (accepted and "Accepted." or "Rejected."))
    if accepted then
        notify("NPC test action", lastActionMessage)
        return true
    end
    notify("NPC test action rejected", lastActionMessage)
    return false
end

local function setOwnPlayerTestOptIn(enabled)
    local remote = game:GetService("ReplicatedStorage"):FindFirstChild(REMOTE_NAME)
    if not remote or not remote:IsA("RemoteFunction") then
        notify("Test service unavailable", "Install TitanHunterTestService.server.lua first.")
        return false
    end
    if enabled and not serverEnabled then
        notify("PvP test disabled", "The experience owner must enable TitanHunterTestMode in the private test server.")
        return false
    end

    local ok, accepted, message = pcall(function()
        return remote:InvokeServer("SetPlayerOptIn", enabled == true)
    end)
    if not ok or not accepted then
        notify("Opt-in update rejected", tostring(message or accepted or "Server request failed."))
        return false
    end
    notify("PvP test opt-in", tostring(message))
    return true
end

local function snapAndHitSelected()
    local record = getSelectedRecord()
    if not record then
        notify("Titan Hunter", "Select an NPC first.")
        return
    end
    if not record.IsTestNPC then
        notify("Monitor-only NPC", "Snap-and-hit requires the server tag TitanHunterTestNPC.")
        return
    end
    callTestService("SnapAndAttack", record.Model)
end

local function snapAndHitSelectedPlayer()
    local player = selectedPlayer
    if not player or player.Parent ~= Players
        or player:GetAttribute("TH_PvPTestOptIn") ~= true then
        notify("PvP test blocked", "Select a player who has enabled PvP test opt-in.")
        return
    end
    callTestService("SnapAndHitPlayer", player)
end

-- Seed the registry once. Future additions/removals are handled by tag signals.
for _, instance in ipairs(CollectionService:GetTagged(MONITOR_TAG)) do addCandidate(instance) end
for _, instance in ipairs(CollectionService:GetTagged(TEST_NPC_TAG)) do addCandidate(instance) end

connect(CollectionService:GetInstanceAddedSignal(MONITOR_TAG), addCandidate)
connect(CollectionService:GetInstanceRemovedSignal(MONITOR_TAG), removeCandidate)
connect(CollectionService:GetInstanceAddedSignal(TEST_NPC_TAG), addCandidate)
connect(CollectionService:GetInstanceRemovedSignal(TEST_NPC_TAG), removeCandidate)

local targetDropdown
local playerDropdown
local dashboardParagraph
local npcParagraph
local playerParagraph
local movementParagraph
local diagnosticsParagraph

local windowWidth = UserInputService.TouchEnabled and 540 or 590
local windowHeight = UserInputService.TouchEnabled and 470 or 520
local windowOk, Window = pcall(function()
    return Fluent:CreateWindow({
        Title = "TITAN HUNTER",
        SubTitle = "FLUENT TEST CONSOLE  •  " .. VERSION,
        TabWidth = UserInputService.TouchEnabled and 112 or 145,
        Size = UDim2.fromOffset(windowWidth, windowHeight),
        Acrylic = false,
        Theme = "Dark",
        MinimizeKey = Enum.KeyCode.RightControl,
    })
end)

if not windowOk or not Window then
    visualFolder:Destroy()
    warn("[TitanHunter] Fluent window creation failed: " .. tostring(Window))
    return
end

local Tabs = {
    Dashboard = Window:AddTab({ Title = "Dashboard", Icon = "layout-dashboard" }),
    NPCs = Window:AddTab({ Title = "NPC Titans", Icon = "target" }),
    Players = Window:AddTab({ Title = "Test Players", Icon = "users" }),
    Visuals = Window:AddTab({ Title = "Visuals", Icon = "scan-eye" }),
    Settings = Window:AddTab({ Title = "Settings", Icon = "settings" }),
    Diagnostics = Window:AddTab({ Title = "Diagnostics", Icon = "activity" }),
}

dashboardParagraph = Tabs.Dashboard:AddParagraph({
    Title = "Live overview",
    Content = "Initialising registry...",
})

Tabs.Dashboard:AddButton({
    Title = "Refresh NPC registry",
    Description = "Run a throttled refresh of tagged models.",
    Callback = function() scanRequested = true end,
})

Tabs.Dashboard:AddButton({
    Title = "Select nearest NPC",
    Description = "Selects the nearest tracked Titan.",
    Callback = function()
        local nearest = getNearestRecord()
        if nearest then
            selectedModel = nearest.Model
            if npcParagraph then npcParagraph:SetDesc(getSelectedNpcText()) end
        else
            notify("Titan Hunter", "No tracked NPC found.")
        end
    end,
})

Tabs.Dashboard:AddButton({
    Title = "Reset camera",
    Description = "Return the camera to your character.",
    Callback = resetCamera,
})

npcParagraph = Tabs.NPCs:AddParagraph({
    Title = "Selected NPC details",
    Content = "No NPC selected.",
})

targetDropdown = Tabs.NPCs:AddDropdown("TitanHunterV4Target", {
    Title = "NPC / Titan selector",
    Description = "Titan = monitor only. TitanHunterTestNPC = server-authorised test target.",
    Values = {},
    Multi = false,
    Default = nil,
})

local targetLabelToModel = {}
targetDropdown:OnChanged(function(value)
    selectedModel = value and targetLabelToModel[value] or nil
    if npcParagraph then npcParagraph:SetDesc(getSelectedNpcText()) end
    updateVisuals()
end)

Tabs.NPCs:AddInput("TitanHunterV4Search", {
    Title = "Search NPCs",
    Placeholder = "Name, form, state...",
    Default = "",
    Numeric = false,
    Finished = false,
    Callback = function(value)
        searchQuery = string.lower(tostring(value or ""))
    end,
})

Tabs.NPCs:AddDropdown("TitanHunterV4Sort", {
    Title = "Sort order",
    Values = { "Nearest", "Lowest HP", "Highest HP", "Name" },
    Multi = false,
    Default = "Nearest",
    Callback = function(value)
        CONFIG.SortMode = value or "Nearest"
        sortRecords()
    end,
})

Tabs.NPCs:AddToggle("TitanHunterV4Inactive", {
    Title = "Include inactive NPCs",
    Default = true,
    Callback = function(value)
        CONFIG.ShowInactive = value
    end,
})

Tabs.NPCs:AddToggle("TitanHunterV4AutoSelect", {
    Title = "Auto-select nearest when empty",
    Default = false,
    Callback = function(value)
        CONFIG.AutoSelectNearest = value
        scanRequested = true
    end,
})

Tabs.NPCs:AddButton({
    Title = "Focus selected NPC",
    Description = "Changes only the local camera subject.",
    Callback = focusNpc,
})

Tabs.NPCs:AddButton({
    Title = "Snap to nape + test hit",
    Description = "Server-side reposition and damage; requires an authorised TitanHunterTestNPC.",
    Callback = snapAndHitSelected,
})

Tabs.NPCs:AddToggle("TitanHunterV4AutoSnap", {
    Title = "Auto snap + nape hit (test NPC only)",
    Description = "Automatically requests the server-validated test action for the selected test NPC.",
    Default = false,
    Callback = function(value)
        if value and not serverAuthorized then
            CONFIG.AutoSnapAttack = false
            notify("Test action locked", "Enable the server test mode and authorise this tester first.")
            return
        end
        CONFIG.AutoSnapAttack = value
        lastActionAt = 0
    end,
})

Tabs.Players:AddParagraph({
    Title = "Consent-based PvP test",
    Content = "Only players who enabled their own PvP test opt-in are listed. An authorised operator can test-hit opted-in players while server test mode is enabled.",
})

playerParagraph = Tabs.Players:AddParagraph({
    Title = "Selected participant",
    Content = "No opted-in test participant selected.",
})

Tabs.Players:AddToggle("TitanHunterV4OwnOptIn", {
    Title = "Allow other authorised testers to test-hit me",
    Description = "Your character appears in their target list only while this is enabled.",
    Default = LocalPlayer:GetAttribute("TH_PvPTestOptIn") == true,
    Callback = function(value)
        setOwnPlayerTestOptIn(value)
    end,
})

playerDropdown = Tabs.Players:AddDropdown("TitanHunterV4Player", {
    Title = "Opted-in player targets",
    Description = "Targets must opt in themselves. The server rechecks opt-in before and after repositioning.",
    Values = {},
    Multi = false,
    Default = nil,
})

playerDropdown:OnChanged(function(value)
    selectedPlayer = value and playerLabelToObject[value] or nil
    if playerParagraph then playerParagraph:SetDesc(getSelectedPlayerText()) end
end)

Tabs.Players:AddButton({
    Title = "Focus selected participant",
    Description = "Local camera focus.",
    Callback = focusPlayer,
})

Tabs.Players:AddButton({
    Title = "Snap behind + test hit",
    Description = "Server action; selected player must be opted in and operator must be authorised.",
    Callback = snapAndHitSelectedPlayer,
})

Tabs.Players:AddToggle("TitanHunterV4AutoPlayer", {
    Title = "Auto snap + test-hit opted-in player",
    Description = "Only operates on the selected player while their opt-in remains enabled.",
    Default = false,
    Callback = function(value)
        if value and not serverAuthorized then
            CONFIG.AutoPlayerSnapAttack = false
            notify("Test action locked", "Only an authorised tester can run PvP test actions.")
            return
        end
        CONFIG.AutoPlayerSnapAttack = value
        nextAutoPlayerActionAt = 0
    end,
})

Tabs.Players:AddButton({
    Title = "Reset camera",
    Callback = resetCamera,
})

Tabs.Visuals:AddToggle("TitanHunterV4ESP", {
    Title = "NPC Titan Highlight",
    Description = "Local visual overlay for tracked NPCs only.",
    Default = false,
    Callback = function(value)
        CONFIG.ESPEnabled = value
        updateVisuals()
    end,
})

Tabs.Visuals:AddToggle("TitanHunterV4Labels", {
    Title = "NPC labels",
    Default = true,
    Callback = function(value)
        CONFIG.ESPLabels = value
        updateVisuals()
    end,
})

Tabs.Visuals:AddSlider("TitanHunterV4Range", {
    Title = "ESP maximum distance",
    Default = 900,
    Min = 100,
    Max = 2000,
    Rounding = 0,
    Callback = function(value)
        CONFIG.ESPRange = value
        updateVisuals()
    end,
})

Tabs.Visuals:AddSlider("TitanHunterV4MaxVisuals", {
    Title = "Maximum simultaneous overlays",
    Description = "Lower values reduce mobile rendering overhead.",
    Default = 12,
    Min = 4,
    Max = 30,
    Rounding = 0,
    Callback = function(value)
        CONFIG.MaxVisuals = value
        updateVisuals()
    end,
})

movementParagraph = Tabs.Settings:AddParagraph({
    Title = "Movement telemetry",
    Content = "Waiting for character...",
})

Tabs.Settings:AddToggle("TitanHunterV4Refresh", {
    Title = "Automatic registry refresh",
    Default = true,
    Callback = function(value)
        CONFIG.AutoRefresh = value
        if value then scanRequested = true end
    end,
})

Tabs.Settings:AddSlider("TitanHunterV4Interval", {
    Title = "Registry refresh interval",
    Description = "Higher intervals reduce CPU usage. Tag events are still processed immediately.",
    Default = 4,
    Min = 2.5,
    Max = 12,
    Rounding = 1,
    Callback = function(value)
        CONFIG.ScanInterval = value
    end,
})

Tabs.Settings:AddSlider("TitanHunterV4Cap", {
    Title = "Maximum tracked NPCs",
    Default = 100,
    Min = 20,
    Max = 200,
    Rounding = 0,
    Callback = function(value)
        CONFIG.MaxTrackedNPCs = value
        scanRequested = true
    end,
})

Tabs.Settings:AddDropdown("TitanHunterV4Theme", {
    Title = "Interface theme",
    Values = Fluent.Themes or { "Dark", "Darker", "Light", "Aqua", "Amethyst", "Rose" },
    Multi = false,
    Default = Fluent.Theme or "Dark",
    Callback = function(value)
        if value then Fluent:SetTheme(value) end
    end,
})

diagnosticsParagraph = Tabs.Diagnostics:AddParagraph({
    Title = "Runtime status",
    Content = "Initialising...",
})

Tabs.Diagnostics:AddButton({
    Title = "Refresh diagnostics",
    Callback = function()
        diagnosticsParagraph:SetDesc(getDiagnosticsText())
    end,
})

local function cleanup()
    if not alive then return end
    alive = false

    for _, connection in ipairs(connections) do
        if connection.Connected then connection:Disconnect() end
    end
    table.clear(connections)

    clearAllVisuals()
    if visualFolder.Parent then visualFolder:Destroy() end
    resetCamera()

    pcall(function()
        Window:Destroy()
    end)
    if GlobalEnv.TitanHunterCleanup == cleanup then
        GlobalEnv.TitanHunterCleanup = nil
    end
end

Tabs.Diagnostics:AddButton({
    Title = "Unload Titan Hunter",
    Description = "Disconnects events and removes local UI/ESP objects.",
    Callback = cleanup,
})

GlobalEnv.TitanHunterCleanup = cleanup

-- Query the server once. The server owns the allowlist and test-mode switch.
local remote = game:GetService("ReplicatedStorage"):WaitForChild(REMOTE_NAME, 10)
if remote and remote:IsA("RemoteFunction") then
    local statusOk, status = pcall(function()
        return remote:InvokeServer("Status")
    end)
    if statusOk and type(status) == "table" then
        serverEnabled = status.Enabled == true
        serverAuthorized = status.Authorized == true
        maxSnapDistance = tonumber(status.MaxSnapDistance) or maxSnapDistance
        lastActionMessage = tostring(status.Message or "Server status received.")
    else
        lastActionMessage = "Could not read server authorisation status."
    end
else
    lastActionMessage = "Server service missing. Install TitanHunterTestService.server.lua."
end

if UserInputService.TouchEnabled then
    pcall(function() Window:Maximize(true) end)
end

Window:SelectTab(1)
notify("Titan Hunter v" .. VERSION, "Optimised registry loaded. Player targets are observation-only.")

local nextScanAt = 0
local nextReconcileAt = 0
local nextSortAt = 0
local nextMetricAt = 0
local nextVisualAt = 0
local nextUiAt = 0
local nextPlayerRosterAt = 0
local nextAutoActionAt = 0
local lastTargetLabels = ""
local lastPlayerLabels = ""

scanRequested = true
task.spawn(function()
    while alive do
        local now = os.clock()

        -- Low-frequency reconciliation catches tagged models reparented back into Workspace
        -- without adding another expensive GetTagged pass to every registry refresh.
        if now >= nextReconcileAt then
            for _, instance in ipairs(CollectionService:GetTagged(MONITOR_TAG)) do
                addCandidate(instance)
            end
            for _, instance in ipairs(CollectionService:GetTagged(TEST_NPC_TAG)) do
                addCandidate(instance)
            end
            nextReconcileAt = now + 20
        end

        if scanRequested or (CONFIG.AutoRefresh and now >= nextScanAt) then
            scanRequested = false
            scanNow()
            nextScanAt = os.clock() + CONFIG.ScanInterval
        end

        if now >= nextMetricAt then
            updateDistancesAndHealth()
            if now >= nextSortAt then
                sortRecords()
                nextSortAt = now + 1.25
            end
            nextMetricAt = now + 0.5
        end

        if now >= nextVisualAt then
            updateVisuals()
            nextVisualAt = now + 0.8
        end

        if now >= nextPlayerRosterAt then
            local labels = getPlayerRecords()
            local signature = table.concat(labels, "\n")
            if signature ~= lastPlayerLabels and playerDropdown then
                lastPlayerLabels = signature
                playerDropdown:SetValues(labels)
                if selectedPlayer and (
                    selectedPlayer.Parent ~= Players
                    or selectedPlayer:GetAttribute("TH_PvPTestOptIn") ~= true
                ) then
                    selectedPlayer = nil
                    playerDropdown:SetValue(nil)
                end
            end
            nextPlayerRosterAt = now + 1.5
        end

        if now >= nextUiAt then
            if dashboardParagraph then dashboardParagraph:SetDesc(getDashboardText()) end
            if npcParagraph then npcParagraph:SetDesc(getSelectedNpcText()) end
            if playerParagraph then playerParagraph:SetDesc(getSelectedPlayerText()) end
            if movementParagraph then movementParagraph:SetDesc(getMovementText()) end
            if diagnosticsParagraph then diagnosticsParagraph:SetDesc(getDiagnosticsText()) end

            local labels = {}
            local labelToModel = {}
            local selectedLabel = nil
            for _, record in ipairs(records) do
                if isVisibleRecord(record) then
                    local label = string.format("T%03d  |  %s  |  %s%s",
                        record.SessionId,
                        record.Name,
                        record.Form,
                        record.IsTestNPC and "  [TEST]" or "")
                    table.insert(labels, label)
                    labelToModel[label] = record.Model
                    if record.Model == selectedModel then selectedLabel = label end
                end
            end
            local signature = table.concat(labels, "\n")
            if signature ~= lastTargetLabels and targetDropdown then
                lastTargetLabels = signature
                targetDropdown:SetValues(labels)
            end
            targetLabelToModel = labelToModel
            if targetDropdown and selectedLabel and targetDropdown.Value ~= selectedLabel then
                targetDropdown:SetValue(selectedLabel)
            end

            nextUiAt = now + 1
        end

        if CONFIG.AutoSnapAttack and serverAuthorized and selectedModel and now >= nextAutoActionAt then
            local record = recordsByModel[selectedModel]
            if record and record.IsTestNPC and record.Distance <= maxSnapDistance then
                nextAutoActionAt = now + CONFIG.AutoActionInterval
                task.spawn(function()
                    callTestService("SnapAndAttack", record.Model)
                end)
            else
                nextAutoActionAt = now + 0.5
            end
        end

        if CONFIG.AutoPlayerSnapAttack and serverAuthorized and selectedPlayer
            and selectedPlayer.Parent == Players
            and selectedPlayer:GetAttribute("TH_PvPTestOptIn") == true
            and now >= nextAutoPlayerActionAt then
            nextAutoPlayerActionAt = now + CONFIG.PlayerAutoActionInterval
            task.spawn(function()
                callTestService("SnapAndHitPlayer", selectedPlayer)
            end)
        end

        task.wait(0.15)
    end
end)

print("[TitanHunter] Fluent v" .. VERSION .. " loaded.")
