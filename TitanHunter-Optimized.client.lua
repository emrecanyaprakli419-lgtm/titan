--!strict
-- Titan Hunter | lightweight, read-only client monitor
-- No combat remotes, attacks, teleportation, or physics changes.
-- Requires a client runtime that supports loadstring and game:HttpGet.
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local LocalPlayer = Players.LocalPlayer
if not LocalPlayer then return end

local FLUENT_URL = "https://github.com/dawid-scripts/Fluent/releases/latest/download/main.lua"
local function loadFluent()
    local source = game:HttpGet(FLUENT_URL)
    local chunk = loadstring(source)
    assert(chunk, "Fluent source could not be compiled")
    return chunk()
end
local ok, Fluent = pcall(loadFluent)
if not ok or type(Fluent) ~= "table" or type(Fluent.CreateWindow) ~= "function" then
    warn("[TitanHunter] Fluent failed to load:", Fluent)
    return
end

local Config = {
    ScanInterval = 5,
    MaxTargets = 80,
    MaxVisuals = 10,
    MaxDistance = 700,
    ESP = false,
    NPCs = true,
    PlayerTitans = true,
}
local alive = true
local records = {}
local visuals = {}
local playerGui = LocalPlayer:WaitForChild("PlayerGui")
local previous = playerGui:FindFirstChild("TitanHunterOverlay")
if previous then previous:Destroy() end
local overlay = Instance.new("Folder")
overlay.Name = "TitanHunterOverlay"
overlay.Parent = playerGui

local function getRoot(model: Model): BasePart?
    local root = model:FindFirstChild("HumanoidRootPart", true)
    if root and root:IsA("BasePart") then return root end
    if model.PrimaryPart then return model.PrimaryPart end
    return model:FindFirstChildWhichIsA("BasePart", true)
end

local function getHumanoid(model: Model): Humanoid?
    return model:FindFirstChildOfClass("Humanoid")
        or model:FindFirstChildWhichIsA("Humanoid", true)
end

local function removeVisual(model: Model)
    local visual = visuals[model]
    if not visual then return end
    visual.Highlight:Destroy()
    visual.Billboard:Destroy()
    visuals[model] = nil
end

local function cleanup()
    if not alive then return end
    alive = false
    for model in pairs(visuals) do removeVisual(model) end
    if overlay.Parent then overlay:Destroy() end
    Fluent:Destroy()
end

local function scan()
    table.clear(records)
    local character = LocalPlayer.Character
    local localRoot = character and character:FindFirstChild("HumanoidRootPart")
    if not localRoot or not localRoot:IsA("BasePart") then return end

    local seen = {}
    local function add(model: Model, owner: Player?)
        if #records >= Config.MaxTargets or seen[model] then return end
        if not model:IsDescendantOf(workspace) then return end
        seen[model] = true
        local isPlayerTitan = owner ~= nil
        if isPlayerTitan and model:GetAttribute("PlayerTitan") ~= true then return end
        if (isPlayerTitan and not Config.PlayerTitans) or (not isPlayerTitan and not Config.NPCs) then return end
        local root = getRoot(model)
        if not root then return end
        local humanoid = getHumanoid(model)
        local distance = (root.Position - localRoot.Position).Magnitude
        if distance > Config.MaxDistance then return end
        local health = 0
        if humanoid and humanoid.MaxHealth > 0 then
            health = math.clamp(math.floor(humanoid.Health / humanoid.MaxHealth * 100), 0, 100)
        end
        table.insert(records, {
            Model = model, Root = root, Owner = owner,
            Distance = distance, IsPlayer = isPlayerTitan, Health = health,
        })
    end

    for _, tagged in ipairs(CollectionService:GetTagged("Titan")) do
        local model = tagged:IsA("Model") and tagged or tagged:FindFirstAncestorOfClass("Model")
        if model then add(model, Players:GetPlayerFromCharacter(model)) end
        if #records >= Config.MaxTargets then break end
    end
    for _, player in ipairs(Players:GetPlayers()) do
        local char = player.Character
        if char and char:GetAttribute("PlayerTitan") == true then add(char, player) end
        if #records >= Config.MaxTargets then break end
    end
    table.sort(records, function(a, b) return a.Distance < b.Distance end)
end

local function createVisual(record)
    local highlight = Instance.new("Highlight")
    highlight.Name = "TitanHunterHighlight"
    highlight.Adornee = record.Model
    highlight.DepthMode = Enum.HighlightDepthMode.Occluded
    highlight.FillTransparency = 0.9
    highlight.OutlineTransparency = 0.15
    highlight.Parent = overlay

    local billboard = Instance.new("BillboardGui")
    billboard.Name = "TitanHunterLabel"
    billboard.Adornee = record.Root
    billboard.Size = UDim2.fromOffset(170, 34)
    billboard.StudsOffsetWorldSpace = Vector3.new(0, 6, 0)
    billboard.MaxDistance = Config.MaxDistance
    billboard.AlwaysOnTop = false
    billboard.Parent = overlay

    local label = Instance.new("TextLabel")
    label.Size = UDim2.fromScale(1, 1)
    label.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
    label.BackgroundTransparency = 0.2
    label.TextColor3 = Color3.new(1, 1, 1)
    label.TextStrokeTransparency = 0.7
    label.TextScaled = true
    label.TextWrapped = true
    label.Font = Enum.Font.GothamSemibold
    label.Parent = billboard
    visuals[record.Model] = { Highlight = highlight, Billboard = billboard, Label = label }
end

local function updateVisuals()
    if not Config.ESP then
        for model in pairs(visuals) do removeVisual(model) end
        return
    end
    local keep = {}
    for i = 1, math.min(#records, Config.MaxVisuals) do
        local record = records[i]
        keep[record.Model] = true
        local visual = visuals[record.Model]
        if not visual then
            createVisual(record)
            visual = visuals[record.Model]
        end
        local color = record.IsPlayer
            and Color3.fromRGB(70, 220, 235)
            or Color3.fromRGB(255, 166, 74)
        visual.Highlight.FillColor = color
        visual.Highlight.OutlineColor = color
        visual.Billboard.Adornee = record.Root
        visual.Billboard.MaxDistance = Config.MaxDistance
        visual.Label.Text = string.format("%s | %s | %d%% HP | %dm",
            record.IsPlayer and "PLAYER" or "NPC",
            record.Owner and record.Owner.Name or record.Model.Name,
            record.Health, math.floor(record.Distance))
    end
    for model in pairs(visuals) do
        if not keep[model] then removeVisual(model) end
    end
end

local function runScan()
    local okScan, err = pcall(scan)
    if not okScan then
        warn("[TitanHunter] Scan failed:", err)
        return
    end
    updateVisuals()
    local nearest = records[1]
    print(string.format("[TitanHunter] Tracked %d | Nearest: %s",
        #records, nearest and nearest.Model.Name or "none"))
end

local Window = Fluent:CreateWindow({
    Title = "Titan Hunter",
    SubTitle = "Lightweight Client Monitor",
    TabWidth = 145,
    Size = UDim2.fromOffset(520, 400),
    Acrylic = false,
    Theme = "Dark",
})
local Tabs = {
    Main = Window:AddTab({ Title = "Monitor", Icon = "eye" }),
    Settings = Window:AddTab({ Title = "Settings", Icon = "settings" }),
}
Tabs.Main:AddParagraph({
    Title = "Read-only monitor",
    Content = "Nearest titan details are printed to the client console. ESP is off by default and limited to 10 visuals.",
})
Tabs.Main:AddButton({
    Title = "Scan now",
    Description = "Run one immediate scan.",
    Callback = runScan,
})
Tabs.Main:AddButton({
    Title = "Unload",
    Description = "Disconnect the monitor and remove its local overlays.",
    Callback = cleanup,
})
Tabs.Settings:AddToggle("TitanHunterESP", {
    Title = "ESP overlay",
    Default = false,
    Callback = function(value)
        Config.ESP = value
        updateVisuals()
    end,
})
Tabs.Settings:AddToggle("TitanHunterNPCs", {
    Title = "NPC Titans",
    Default = true,
    Callback = function(value)
        Config.NPCs = value
        runScan()
    end,
})
Tabs.Settings:AddToggle("TitanHunterPlayerTitans", {
    Title = "Player Titans",
    Default = true,
    Callback = function(value)
        Config.PlayerTitans = value
        runScan()
    end,
})
Tabs.Settings:AddSlider("TitanHunterInterval", {
    Title = "Scan interval (seconds)",
    Default = 5,
    Min = 3,
    Max = 20,
    Rounding = 0,
    Callback = function(value)
        Config.ScanInterval = value
    end,
})
Tabs.Settings:AddSlider("TitanHunterDistance", {
    Title = "Maximum distance",
    Default = 700,
    Min = 100,
    Max = 1500,
    Rounding = 0,
    Callback = function(value)
        Config.MaxDistance = value
        for _, visual in pairs(visuals) do
            visual.Billboard.MaxDistance = value
        end
        runScan()
    end,
})

runScan()
task.spawn(function()
    while alive and not Fluent.Unloaded do
        task.wait(Config.ScanInterval)
        if alive then runScan() end
    end
    if alive then cleanup() end
end)
print("[TitanHunter] Lightweight client monitor initialized.")
