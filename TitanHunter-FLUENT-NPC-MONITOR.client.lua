--!nocheck
-- Titan Hunter | Fluent NPC Monitor v3.0
-- Read-only client monitor for the user's own Roblox experience.
-- NPCs only: CollectionService tag "Titan". Player characters are excluded.
-- No gameplay remotes, attacks, weapon use, teleportation, or physics writes.

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")
local Stats = game:GetService("Stats")

local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then
    warn("[TitanHunter] LocalPlayer unavailable; this must run on the client.")
    return
end

local VERSION = "3.0.0"
local TITAN_TAG = "Titan"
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
        error("loadstring is unavailable. Use a client runtime that supports the Fluent bootstrap, or install Fluent as a ModuleScript in Studio.")
    end

    local httpOk, source = pcall(function()
        return game:HttpGet(FLUENT_URL)
    end)
    if not httpOk or type(source) ~= "string" or #source == 0 then
        error("Fluent download failed: " .. tostring(source))
    end

    local compileOk, chunk = pcall(loadstring, source)
    if not compileOk or type(chunk) ~= "function" then
        error("Fluent compilation failed: " .. tostring(chunk))
    end

    local runOk, library = pcall(chunk)
    if not runOk or type(library) ~= "table"
        or type(library.CreateWindow) ~= "function" then
        error("Fluent initialisation failed: " .. tostring(library))
    end

    return library
end

local FluentOk, FluentOrError = pcall(loadFluent)
if not FluentOk then
    warn("[TitanHunter] " .. tostring(FluentOrError))
    return
end
local Fluent = FluentOrError

local CONFIG = {
    AutoRefresh = true,
    ScanInterval = 1.25,
    MaxTrackedNPCs = 120,
    ShowInactive = true,
    AutoSelectNearest = false,
    ESPEnabled = false,
    ESPLabels = true,
    ESPMode = "All tagged NPCs",
    ESPRange = 1200,
    MaxVisuals = 30,
    ProximityAlerts = false,
    AlertDistance = 180,
    SortMode = "Nearest",
}

local alive = true
local scanRequested = true
local scanCount = 0
local lastScanAt = 0
local lastScanDuration = 0
local lastError = "none"
local taggedEntryCount = 0
local searchQuery = ""
local selectedModel = nil
local nextSessionId = 0
local nextAlertAt = 0

local records = {}
local recordsByModel = {}
local sessionIds = setmetatable({}, { __mode = "k" })
local metadataCache = setmetatable({}, { __mode = "k" })
local visuals = {}
local connections = {}

local visualFolder = Instance.new("Folder")
visualFolder.Name = "TitanHunter_LocalNPCVisuals"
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

local function getSessionId(model)
    local id = sessionIds[model]
    if id then
        return id
    end
    nextSessionId += 1
    sessionIds[model] = nextSessionId
    return nextSessionId
end

local function isPlayerCharacterOrDescendant(model)
    for _, player in ipairs(Players:GetPlayers()) do
        local character = player.Character
        if character and (model == character or model:IsDescendantOf(character)) then
            return true
        end
    end
    return false
end

local function resolveModel(instance)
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

local function findNape(model)
    local nape = model:FindFirstChild("Nape", true)
    if nape and nape:IsA("BasePart") then
        return nape
    end
    return nil
end

local function getMetadata(model)
    local cached = metadataCache[model]
    local now = os.clock()
    if cached then
        local rootValid = cached.Root
            and cached.Root.Parent
            and cached.Root:IsDescendantOf(model)
        local humanoidValid = cached.Humanoid
            and cached.Humanoid.Parent
            and cached.Humanoid:IsDescendantOf(model)
        local cacheFresh = now - (cached.ResolvedAt or 0) < 3
        if rootValid and humanoidValid and cacheFresh then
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

local function getLocalCharacter()
    local character = LocalPlayer.Character
    if not character then
        return nil, nil, nil
    end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
        return character, nil, nil
    end
    return character, humanoid, root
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
    return tostring(
        model:GetAttribute("ShifterType")
        or model:GetAttribute("TitanForm")
        or "Pure"
    )
end

local function makeRecord(model, localRoot)
    if not model or not model.Parent or not model:IsDescendantOf(Workspace) then
        return nil
    end
    if isPlayerCharacterOrDescendant(model) then
        return nil
    end

    local metadata = getMetadata(model)
    local root = metadata.Root
    if not root or not root.Parent then
        return nil
    end

    local humanoid = metadata.Humanoid
    local health = humanoid and humanoid.Health
        or tonumber(model:GetAttribute("Health"))
        or 0
    local maxHealth = humanoid and humanoid.MaxHealth
        or tonumber(model:GetAttribute("MaxHealth"))
        or math.max(health, 1)

    local distance = math.huge
    if localRoot then
        distance = (root.Position - localRoot.Position).Magnitude
    end

    local id = getSessionId(model)
    return {
        Key = "NPC:" .. tostring(id),
        SessionId = id,
        Model = model,
        DisplayName = model.Name,
        Form = getForm(model),
        Status = getStatus(model, humanoid),
        Humanoid = humanoid,
        Root = root,
        Nape = metadata.Nape,
        HasNape = metadata.Nape ~= nil,
        Health = math.max(0, health),
        MaxHealth = math.max(1, maxHealth),
        HealthPercent = math.clamp((maxHealth > 0 and health / maxHealth or 0) * 100, 0, 100),
        Distance = distance,
        HeightMeters = tonumber(model:GetAttribute("HeightMeters")),
        Scale = tonumber(model:GetAttribute("Scale")),
    }
end

local function compareRecords(a, b)
    if CONFIG.SortMode == "Lowest HP" then
        if a.HealthPercent == b.HealthPercent then
            return a.Distance < b.Distance
        end
        return a.HealthPercent < b.HealthPercent
    elseif CONFIG.SortMode == "Highest HP" then
        if a.HealthPercent == b.HealthPercent then
            return a.Distance < b.Distance
        end
        return a.HealthPercent > b.HealthPercent
    elseif CONFIG.SortMode == "Name" then
        return string.lower(a.DisplayName) < string.lower(b.DisplayName)
    end
    return a.Distance < b.Distance
end

local function isVisibleRecord(record)
    if not CONFIG.ShowInactive then
        if record.Status == "DEAD"
            or record.Status == "TRANSFORMING"
            or record.Status == "CRYSTAL"
            or record.Status == "NO HUMANOID" then
            return false
        end
    end

    if searchQuery ~= "" then
        local haystack = string.lower(table.concat({
            record.DisplayName,
            record.Form,
            record.Status,
            record.Key,
        }, " "))
        if not string.find(haystack, searchQuery, 1, true) then
            return false
        end
    end
    return true
end


local function getNearestRecord()
    local nearest = nil
    for _, record in ipairs(records) do
        if not nearest or record.Distance < nearest.Distance then
            nearest = record
        end
    end
    return nearest
end

local function getNearestVisibleRecord()
    local nearest = nil
    for _, record in ipairs(records) do
        if isVisibleRecord(record) and (not nearest or record.Distance < nearest.Distance) then
            nearest = record
        end
    end
    return nearest
end

local function formatDistance(distance)
    if distance == math.huge then
        return "unknown"
    end
    return string.format("%.1f studs", distance)
end

local function clearVisual(model)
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

local function clearAllVisuals()
    for model in pairs(visuals) do
        clearVisual(model)
    end
end

local function createVisual(model, root)
    local highlight = Instance.new("Highlight")
    highlight.Name = "TitanHunter_NPC_Highlight"
    highlight.Adornee = model
    highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
    highlight.FillColor = Color3.fromRGB(235, 137, 65)
    highlight.OutlineColor = Color3.fromRGB(255, 215, 160)
    highlight.FillTransparency = 0.88
    highlight.OutlineTransparency = 0.08
    highlight.Parent = visualFolder

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "TitanHunter_NPC_Label"
    billboard.Adornee = root
    billboard.Size = UDim2.fromOffset(220, 48)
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
    label.TextSize = 12
    label.TextColor3 = Color3.fromRGB(255, 255, 255)
    label.TextStrokeColor3 = Color3.fromRGB(10, 10, 10)
    label.TextStrokeTransparency = 0.22
    label.TextWrapped = true
    label.Parent = billboard

    visuals[model] = {
        Highlight = highlight,
        Billboard = billboard,
        Label = label,
    }
    return visuals[model]
end

local function updateVisuals()
    if not CONFIG.ESPEnabled then
        clearAllVisuals()
        return
    end

    local permitted = {}
    local shown = 0

    if CONFIG.ESPMode == "Selected NPC only" then
        if selectedModel and recordsByModel[selectedModel] then
            local record = recordsByModel[selectedModel]
            if record.Distance <= CONFIG.ESPRange then
                permitted[selectedModel] = true
            end
        end
    else
        for _, record in ipairs(records) do
            if shown >= CONFIG.MaxVisuals then
                break
            end
            if record.Distance <= CONFIG.ESPRange then
                permitted[record.Model] = true
                shown += 1
            end
        end
        if selectedModel and recordsByModel[selectedModel]
            and recordsByModel[selectedModel].Distance <= CONFIG.ESPRange then
            permitted[selectedModel] = true
        end
    end

    for model in pairs(visuals) do
        if not permitted[model] then
            clearVisual(model)
        end
    end

    for _, record in ipairs(records) do
        if permitted[record.Model] then
            local visual = visuals[record.Model]
            if not visual then
                visual = createVisual(record.Model, record.Root)
            end

            visual.Highlight.Adornee = record.Model
            visual.Highlight.FillColor = record.Model == selectedModel
                and Color3.fromRGB(65, 205, 170)
                or Color3.fromRGB(235, 137, 65)
            visual.Highlight.OutlineColor = record.Model == selectedModel
                and Color3.fromRGB(175, 255, 225)
                or Color3.fromRGB(255, 215, 160)

            visual.Billboard.Enabled = CONFIG.ESPLabels
            visual.Billboard.Adornee = record.Root
            visual.Billboard.MaxDistance = CONFIG.ESPRange
            visual.Label.Text = string.format(
                "%s  •  %s\n%s HP  |  %s",
                record.DisplayName,
                record.Form,
                tostring(math.floor(record.HealthPercent + 0.5)) .. "%",
                formatDistance(record.Distance)
            )
        end
    end
end

local function getSelectedRecord()
    return selectedModel and recordsByModel[selectedModel] or nil
end

local function buildTargetInfo()
    local record = getSelectedRecord()
    if not record then
        return "No NPC selected.\nChoose a tagged NPC Titan from the dropdown."
    end

    local heightText = record.HeightMeters
        and string.format("%.1f m", record.HeightMeters)
        or (record.Scale and string.format("scale %.2f", record.Scale) or "not replicated")

    return table.concat({
        "Name: " .. record.DisplayName,
        "Form: " .. record.Form,
        "State: " .. record.Status,
        string.format("Health: %.0f / %.0f (%.1f%%)", record.Health, record.MaxHealth, record.HealthPercent),
        "Distance: " .. formatDistance(record.Distance),
        "Height: " .. heightText,
        "Nape part: " .. (record.HasNape and "present" or "not found"),
        "Position: " .. tostring(record.Root.Position),
        "NPC session: " .. record.Key,
    }, "\n")
end

local function countStatuses()
    local counts = {
        ACTIVE = 0,
        DEAD = 0,
        TRANSFORMING = 0,
        CRYSTAL = 0,
        INVINCIBLE = 0,
        ["NO HUMANOID"] = 0,
    }
    for _, record in ipairs(records) do
        counts[record.Status] = (counts[record.Status] or 0) + 1
    end
    return counts
end

local function getDashboardText()
    local counts = countStatuses()
    local nearest = getNearestRecord()
    local selected = getSelectedRecord()
    return table.concat({
        "NPC TITAN OVERVIEW",
        "Tracked NPCs: " .. tostring(#records),
        "Active: " .. tostring(counts.ACTIVE or 0)
            .. "  |  Invincible: " .. tostring(counts.INVINCIBLE or 0),
        "Dead: " .. tostring(counts.DEAD or 0)
            .. "  |  Transforming: " .. tostring(counts.TRANSFORMING or 0),
        "In crystal: " .. tostring(counts.CRYSTAL or 0)
            .. "  |  Missing Humanoid: " .. tostring(counts["NO HUMANOID"] or 0),
        "Nearest: " .. (nearest and (nearest.DisplayName .. " • " .. formatDistance(nearest.Distance)) or "none"),
        "Selected: " .. (selected and selected.DisplayName or "none"),
        "Last scan: " .. (lastScanAt > 0 and string.format("%.1fs ago", os.clock() - lastScanAt) or "not run"),
        "Mode: local read-only NPC monitor",
    }, "\n")
end

local function getMovementText()
    local _, humanoid, root = getLocalCharacter()
    if not humanoid or not root then
        return "Local character is not ready."
    end

    local velocity = root.AssemblyLinearVelocity
    local horizontal = Vector3.new(velocity.X, 0, velocity.Z).Magnitude
    return table.concat({
        "LOCAL CHARACTER TELEMETRY",
        string.format("Health: %.0f / %.0f", humanoid.Health, humanoid.MaxHealth),
        string.format("WalkSpeed: %.2f", humanoid.WalkSpeed),
        string.format("JumpPower: %.2f  |  JumpHeight: %.2f", humanoid.JumpPower, humanoid.JumpHeight),
        string.format("Horizontal velocity: %.2f studs/s", horizontal),
        string.format("Total velocity: %.2f studs/s", velocity.Magnitude),
        string.format("MoveDirection magnitude: %.2f", humanoid.MoveDirection.Magnitude),
        "Humanoid state: " .. humanoid:GetState().Name,
        "Position: " .. tostring(root.Position),
        "",
        "This page is observational. It does not write WalkSpeed, velocity, CFrame, or other physics properties.",
    }, "\n")
end

local function getPingText()
    local ok, value = pcall(function()
        local item = Stats.Network.ServerStatsItem["Data Ping"]
        return item:GetValueString()
    end)
    return ok and tostring(value) or "unavailable"
end

local function getDiagnosticsText()
    return table.concat({
        "RUNTIME DIAGNOSTICS",
        "Version: " .. VERSION,
        "Fluent: " .. tostring(Fluent.Version or "loaded"),
        "PlaceId: " .. tostring(game.PlaceId),
        "Tagged entries seen: " .. tostring(taggedEntryCount),
        "NPC models tracked: " .. tostring(#records),
        "ESP models active: " .. tostring((function()
            local count = 0
            for _ in pairs(visuals) do count += 1 end
            return count
        end)()),
        "Scan count: " .. tostring(scanCount),
        string.format("Last scan duration: %.4f s", lastScanDuration),
        "Last scan time: " .. (lastScanAt > 0 and os.date("%H:%M:%S", os.time()) or "not run"),
        "Network ping: " .. getPingText(),
        "Last error: " .. lastError,
        "",
        "Source contract: CollectionService tag 'Titan'; ShifterType/TitanForm; Dead/Transforming/InCrystal/Invincible; optional Nape part.",
        "Player character models are excluded. This client does not send remotes or change game state.",
    }, "\n")
end

local function maybeNotifyNearby()
    if not CONFIG.ProximityAlerts then
        return
    end
    local nearest = nil
    for _, record in ipairs(records) do
        if record.Status ~= "DEAD"
            and record.Distance <= CONFIG.AlertDistance
            and (not nearest or record.Distance < nearest.Distance) then
            nearest = record
        end
    end
    if nearest and os.clock() >= nextAlertAt then
        nextAlertAt = os.clock() + 12
        pcall(function()
            Fluent:Notify({
                Title = "NPC Titan nearby",
                Content = nearest.DisplayName .. " • " .. formatDistance(nearest.Distance),
                Duration = 4,
            })
        end)
    end
end

local Window
local targetDropdown
local targetOptionToModel = {}
local dashboardParagraph
local selectedParagraph
local movementParagraph
local diagnosticsParagraph

local function scanNow()
    local startedAt = os.clock()
    local ok, err = xpcall(function()
        local tagged = CollectionService:GetTagged(TITAN_TAG)
        taggedEntryCount = #tagged

        local _, _, localRoot = getLocalCharacter()
        local nextRecords = {}
        local nextByModel = {}
        local seenModels = {}

        for index, instance in ipairs(tagged) do
            if index > 600 then
                break
            end

            local model = resolveModel(instance)
            if model and not seenModels[model] then
                seenModels[model] = true
                if model:IsDescendantOf(Workspace) and not isPlayerCharacterOrDescendant(model) then
                    local record = makeRecord(model, localRoot)
                    if record then
                        table.insert(nextRecords, record)
                        nextByModel[model] = record
                    end
                end
            end
        end

        -- Cap by proximity first so a different UI sort mode never drops nearby NPCs.
        table.sort(nextRecords, function(a, b)
            return a.Distance < b.Distance
        end)
        while #nextRecords > CONFIG.MaxTrackedNPCs do
            local removed = table.remove(nextRecords)
            nextByModel[removed.Model] = nil
        end
        table.sort(nextRecords, compareRecords)

        records = nextRecords
        recordsByModel = nextByModel

        if selectedModel and not recordsByModel[selectedModel] then
            selectedModel = nil
        end

        local visible = {}
        for _, record in ipairs(records) do
            if isVisibleRecord(record) then
                table.insert(visible, record)
            end
        end

        if CONFIG.AutoSelectNearest and (not selectedModel) then
            local nearestVisible = getNearestVisibleRecord()
            if nearestVisible then
                selectedModel = nearestVisible.Model
            end
        end

        local labels = {}
        local optionToModel = {}
        local labelByModel = {}
        for _, record in ipairs(visible) do
            local label = string.format("#%03d  |  %s  |  %s", record.SessionId, record.Form, record.DisplayName)
            table.insert(labels, label)
            optionToModel[label] = record.Model
            labelByModel[record.Model] = label
        end

        if targetDropdown then
            targetOptionToModel = optionToModel
            targetDropdown:SetValues(labels)

            local selectedLabel = selectedModel and labelByModel[selectedModel]
            if targetDropdown.Value ~= selectedLabel then
                targetDropdown:SetValue(selectedLabel)
            end
        end

        if dashboardParagraph then
            dashboardParagraph:SetDesc(getDashboardText())
        end
        if selectedParagraph then
            selectedParagraph:SetDesc(buildTargetInfo())
        end

        updateVisuals()
        maybeNotifyNearby()
        scanCount += 1
        lastScanAt = os.clock()
        lastError = "none"
    end, debug.traceback)

    lastScanDuration = os.clock() - startedAt
    if not ok then
        lastError = tostring(err)
        warn("[TitanHunter] Scan failed: " .. lastError)
    end
end

local function resetCamera()
    local camera = Workspace.CurrentCamera
    local _, humanoid = getLocalCharacter()
    if camera and humanoid then
        camera.CameraSubject = humanoid
    end
end

local function focusSelected()
    local record = getSelectedRecord()
    local camera = Workspace.CurrentCamera
    if not record or not camera then
        pcall(function()
            Fluent:Notify({
                Title = "Titan Hunter",
                Content = "Select a valid NPC Titan first.",
                Duration = 3,
            })
        end)
        return
    end

    camera.CameraSubject = record.Humanoid or record.Root
    pcall(function()
        Fluent:Notify({
            Title = "Camera focused",
            Content = record.DisplayName .. " • " .. formatDistance(record.Distance),
            Duration = 3,
        })
    end)
end

local windowWidth = UserInputService.TouchEnabled and 520 or 560
local windowHeight = UserInputService.TouchEnabled and 450 or 500

local uiOk, uiError = pcall(function()
    Window = Fluent:CreateWindow({
        Title = "TITAN HUNTER",
        SubTitle = "NPC MONITOR  •  " .. VERSION,
        TabWidth = UserInputService.TouchEnabled and 112 or 142,
        Size = UDim2.fromOffset(windowWidth, windowHeight),
        Acrylic = false,
        Theme = "Dark",
        MinimizeKey = Enum.KeyCode.RightControl,
    })
end)

if not uiOk or not Window then
    warn("[TitanHunter] Fluent window creation failed: " .. tostring(uiError))
    return
end

local Tabs = {
    Dashboard = Window:AddTab({ Title = "Dashboard", Icon = "layout-dashboard" }),
    Titans = Window:AddTab({ Title = "NPC Titans", Icon = "target" }),
    Visuals = Window:AddTab({ Title = "Visuals", Icon = "scan-eye" }),
    Movement = Window:AddTab({ Title = "Movement", Icon = "activity" }),
    Settings = Window:AddTab({ Title = "Settings", Icon = "settings" }),
    Diagnostics = Window:AddTab({ Title = "Diagnostics", Icon = "clipboard-list" }),
}

dashboardParagraph = Tabs.Dashboard:AddParagraph({
    Title = "Live overview",
    Content = "Scanning NPC Titan registry...",
})

Tabs.Dashboard:AddButton({
    Title = "Scan now",
    Description = "Refresh the NPC Titan registry immediately.",
    Callback = function()
        scanRequested = true
    end,
})

Tabs.Dashboard:AddButton({
    Title = "Select nearest NPC",
    Description = "Selects the nearest tagged NPC Titan; does not attack it.",
    Callback = function()
        local nearest = getNearestRecord()
        if nearest then
            selectedModel = nearest.Model
            scanRequested = true
        else
            Fluent:Notify({ Title = "Titan Hunter", Content = "No tagged NPC Titan found.", Duration = 3 })
        end
    end,
})

Tabs.Dashboard:AddButton({
    Title = "Reset camera",
    Description = "Return the local camera to your character.",
    Callback = resetCamera,
})

selectedParagraph = Tabs.Titans:AddParagraph({
    Title = "Selected NPC",
    Content = "No NPC selected.",
})

targetDropdown = Tabs.Titans:AddDropdown("TitanTarget", {
    Title = "NPC Titan selector",
    Description = "Only NPC models tagged with 'Titan' appear here. Player characters are excluded.",
    Values = {},
    Multi = false,
    Default = nil,
})

targetDropdown:OnChanged(function(value)
    selectedModel = value and targetOptionToModel[value] or nil
    if selectedParagraph then
        selectedParagraph:SetDesc(buildTargetInfo())
    end
    updateVisuals()
end)

Tabs.Titans:AddInput("TitanSearch", {
    Title = "Search NPCs",
    Description = "Search by name, form, state, or NPC session ID.",
    Default = "",
    Placeholder = "Pure, Female, ACTIVE...",
    Numeric = false,
    Finished = false,
    Callback = function(value)
        searchQuery = string.lower(tostring(value or ""))
        scanRequested = true
    end,
})

Tabs.Titans:AddDropdown("TitanSort", {
    Title = "Sort order",
    Values = { "Nearest", "Lowest HP", "Highest HP", "Name" },
    Multi = false,
    Default = "Nearest",
    Callback = function(value)
        CONFIG.SortMode = value or "Nearest"
        scanRequested = true
    end,
})

Tabs.Titans:AddToggle("ShowInactive", {
    Title = "Include inactive NPCs",
    Description = "Also list dead, transforming, crystal, and incomplete NPC models.",
    Default = true,
    Callback = function(value)
        CONFIG.ShowInactive = value
        scanRequested = true
    end,
})

Tabs.Titans:AddToggle("AutoSelectNearest", {
    Title = "Auto-select nearest NPC",
    Description = "Selects the nearest visible NPC when no target is selected.",
    Default = false,
    Callback = function(value)
        CONFIG.AutoSelectNearest = value
        scanRequested = true
    end,
})

Tabs.Titans:AddButton({
    Title = "Focus selected NPC",
    Description = "Changes only your local camera subject.",
    Callback = focusSelected,
})

Tabs.Titans:AddButton({
    Title = "Clear selection",
    Description = "Remove the current local NPC selection.",
    Callback = function()
        selectedModel = nil
        if targetDropdown then
            targetDropdown:SetValue(nil)
        end
        updateVisuals()
        if selectedParagraph then
            selectedParagraph:SetDesc(buildTargetInfo())
        end
    end,
})

Tabs.Visuals:AddToggle("ESPEnabled", {
    Title = "NPC Titan ESP",
    Description = "Local Highlight overlay for tagged NPC Titans only.",
    Default = false,
    Callback = function(value)
        CONFIG.ESPEnabled = value
        updateVisuals()
    end,
})

Tabs.Visuals:AddToggle("ESPLabels", {
    Title = "Name, form, health and distance labels",
    Description = "Displays a local label over each visible NPC Titan.",
    Default = true,
    Callback = function(value)
        CONFIG.ESPLabels = value
        updateVisuals()
    end,
})

Tabs.Visuals:AddDropdown("ESPMode", {
    Title = "ESP mode",
    Values = { "All tagged NPCs", "Selected NPC only" },
    Multi = false,
    Default = "All tagged NPCs",
    Callback = function(value)
        CONFIG.ESPMode = value or "All tagged NPCs"
        updateVisuals()
    end,
})

Tabs.Visuals:AddSlider("ESPRange", {
    Title = "ESP maximum distance",
    Description = "Maximum distance for local labels and highlights.",
    Default = 1200,
    Min = 100,
    Max = 2500,
    Rounding = 0,
    Callback = function(value)
        CONFIG.ESPRange = value
        updateVisuals()
    end,
})

Tabs.Visuals:AddSlider("MaxVisuals", {
    Title = "Maximum visible NPCs",
    Description = "Caps the number of simultaneous local overlays.",
    Default = 30,
    Min = 5,
    Max = 60,
    Rounding = 0,
    Callback = function(value)
        CONFIG.MaxVisuals = value
        updateVisuals()
    end,
})

Tabs.Dashboard:AddToggle("ProximityAlerts", {
    Title = "Nearby NPC notifications",
    Description = "Shows a notification when a non-dead NPC enters the alert radius.",
    Default = false,
    Callback = function(value)
        CONFIG.ProximityAlerts = value
    end,
})

Tabs.Dashboard:AddSlider("AlertDistance", {
    Title = "Notification radius",
    Default = 180,
    Min = 40,
    Max = 600,
    Rounding = 0,
    Callback = function(value)
        CONFIG.AlertDistance = value
    end,
})

movementParagraph = Tabs.Movement:AddParagraph({
    Title = "Movement telemetry",
    Content = "Waiting for local character...",
})

Tabs.Movement:AddParagraph({
    Title = "Read-only mode",
    Content = "This panel observes WalkSpeed, velocity, Humanoid state, health, and position. It does not modify character movement or physics.",
})

Tabs.Settings:AddToggle("AutoRefresh", {
    Title = "Automatic registry refresh",
    Description = "Refresh tagged NPCs periodically. Turn off to scan only when requested.",
    Default = true,
    Callback = function(value)
        CONFIG.AutoRefresh = value
        if value then
            scanRequested = true
        end
    end,
})

Tabs.Settings:AddSlider("ScanInterval", {
    Title = "Scan interval",
    Description = "Seconds between automatic NPC registry scans.",
    Default = 1.25,
    Min = 0.5,
    Max = 5,
    Rounding = 1,
    Callback = function(value)
        CONFIG.ScanInterval = value
    end,
})

Tabs.Settings:AddSlider("MaxTrackedNPCs", {
    Title = "Maximum tracked NPCs",
    Description = "Caps the local registry to keep scanning responsive.",
    Default = 120,
    Min = 20,
    Max = 300,
    Rounding = 0,
    Callback = function(value)
        CONFIG.MaxTrackedNPCs = value
        scanRequested = true
    end,
})

local themeValues = Fluent.Themes or { "Dark", "Darker", "Light", "Aqua", "Amethyst", "Rose" }
Tabs.Settings:AddDropdown("Theme", {
    Title = "Interface theme",
    Values = themeValues,
    Multi = false,
    Default = Fluent.Theme or "Dark",
    Callback = function(value)
        if value then
            Fluent:SetTheme(value)
        end
    end,
})

diagnosticsParagraph = Tabs.Diagnostics:AddParagraph({
    Title = "Runtime status",
    Content = "Initialising diagnostics...",
})

Tabs.Diagnostics:AddButton({
    Title = "Refresh diagnostics",
    Description = "Update runtime and scan information.",
    Callback = function()
        if diagnosticsParagraph then
            diagnosticsParagraph:SetDesc(getDiagnosticsText())
        end
    end,
})

local cleanup
cleanup = function()
    if not alive then
        return
    end
    alive = false

    for _, connection in ipairs(connections) do
        if connection.Connected then
            connection:Disconnect()
        end
    end
    table.clear(connections)

    clearAllVisuals()
    if visualFolder and visualFolder.Parent then
        visualFolder:Destroy()
    end

    resetCamera()

    pcall(function()
        if Window then
            Window:Destroy()
        end
    end)
    pcall(function()
        Fluent.Unloaded = true
        if type(Fluent.Destroy) == "function" then
            Fluent:Destroy()
        end
    end)

    if GlobalEnv.TitanHunterCleanup == cleanup then
        GlobalEnv.TitanHunterCleanup = nil
    end
end

Tabs.Diagnostics:AddButton({
    Title = "Unload Titan Hunter",
    Description = "Disconnect events and remove all local overlays.",
    Callback = cleanup,
})

GlobalEnv.TitanHunterCleanup = cleanup

connect(CollectionService:GetInstanceAddedSignal(TITAN_TAG), function()
    scanRequested = true
end)
connect(CollectionService:GetInstanceRemovedSignal(TITAN_TAG), function()
    scanRequested = true
end)

connect(LocalPlayer.CharacterAdded, function()
    scanRequested = true
    task.delay(0.5, resetCamera)
end)

if UserInputService.TouchEnabled then
    pcall(function()
        Window:Maximize(true)
    end)
end

Window:SelectTab(1)

pcall(function()
    Fluent:Notify({
        Title = "Titan Hunter",
        Content = "Fluent NPC monitor loaded. NPC-only, read-only mode.",
        Duration = 5,
    })
end)

scanNow()
local nextScanAt = os.clock() + CONFIG.ScanInterval
local nextTelemetryAt = 0

task.spawn(function()
    while alive and not Fluent.Unloaded do
        local now = os.clock()

        if scanRequested or (CONFIG.AutoRefresh and now >= nextScanAt) then
            scanRequested = false
            scanNow()
            nextScanAt = os.clock() + CONFIG.ScanInterval
        end

        if now >= nextTelemetryAt then
            nextTelemetryAt = now + 0.6
            if movementParagraph then
                movementParagraph:SetDesc(getMovementText())
            end
            if diagnosticsParagraph then
                diagnosticsParagraph:SetDesc(getDiagnosticsText())
            end
            if selectedParagraph then
                selectedParagraph:SetDesc(buildTargetInfo())
            end
        end

        if not Window or not Window.Root or not Window.Root.Parent then
            cleanup()
            break
        end

        task.wait(0.12)
    end
end)

print("[TitanHunter] Fluent NPC Monitor " .. VERSION .. " ready.")
