--!strict
-- TitanHunter Live Developer Monitor v2
-- Install as a LocalScript in StarterPlayer > StarterPlayerScripts.
-- Read-only visual diagnostics. No combat, movement, teleport, or remote calls.

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
if not player then return end

-- Add trusted developer UserIds here for group-owned experiences.
local DEVELOPER_USER_IDS: {[number]: boolean} = {
    -- [123456789] = true,
}

local isUserOwner = game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId
local isGroupOwner = false
if game.CreatorType == Enum.CreatorType.Group then
    local ok, rank = pcall(function()
        return player:GetRankInGroup(game.CreatorId)
    end)
    isGroupOwner = ok and rank >= 254
end
if not isUserOwner and not isGroupOwner and not DEVELOPER_USER_IDS[player.UserId] then
    warn("[TitanHunter] Access denied: this panel is restricted to authorised developers.")
    return
end

local gui = Instance.new("ScreenGui")
gui.Name = "TitanHunterDeveloperMonitor"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = false
gui.DisplayOrder = 50
gui.Parent = player:WaitForChild("PlayerGui")

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.Size = UDim2.fromOffset(310, 260)
panel.Position = UDim2.new(0, 18, 0.5, -130)
panel.BackgroundColor3 = Color3.fromRGB(20, 24, 32)
panel.BorderSizePixel = 0
panel.Parent = gui
Instance.new("UICorner", panel).CornerRadius = UDim.new(0, 10)

local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(65, 110, 150)
stroke.Thickness = 1
stroke.Parent = panel

local title = Instance.new("TextLabel")
title.Size = UDim2.new(1, -48, 0, 38)
title.Position = UDim2.fromOffset(12, 4)
title.BackgroundTransparency = 1
title.Text = "TITAN HUNTER  /  LIVE MONITOR"
title.TextColor3 = Color3.fromRGB(230, 240, 255)
title.Font = Enum.Font.GothamBold
title.TextSize = 13
title.TextXAlignment = Enum.TextXAlignment.Left
title.Parent = panel

local close = Instance.new("TextButton")
close.Size = UDim2.fromOffset(30, 28)
close.Position = UDim2.new(1, -38, 0, 7)
close.BackgroundColor3 = Color3.fromRGB(130, 48, 55)
close.Text = "X"
close.TextColor3 = Color3.new(1,1,1)
close.Font = Enum.Font.GothamBold
close.TextSize = 13
close.Parent = panel
Instance.new("UICorner", close).CornerRadius = UDim.new(0, 6)

local status = Instance.new("TextLabel")
status.Size = UDim2.new(1, -24, 0, 38)
status.Position = UDim2.fromOffset(12, 43)
status.BackgroundTransparency = 1
status.Text = "Initialising titan registry..."
status.TextColor3 = Color3.fromRGB(180, 195, 210)
status.Font = Enum.Font.Gotham
status.TextSize = 12
status.TextWrapped = true
status.TextXAlignment = Enum.TextXAlignment.Left
status.Parent = panel

local function makeButton(text: string, y: number): TextButton
    local b = Instance.new("TextButton")
    b.Size = UDim2.new(1, -24, 0, 34)
    b.Position = UDim2.fromOffset(12, y)
    b.BackgroundColor3 = Color3.fromRGB(42, 52, 67)
    b.TextColor3 = Color3.fromRGB(235, 242, 250)
    b.Font = Enum.Font.GothamSemibold
    b.TextSize = 12
    b.Text = text
    b.AutoButtonColor = true
    b.Parent = panel
    Instance.new("UICorner", b).CornerRadius = UDim.new(0, 6)
    return b
end

local espButton = makeButton("ESP: OFF", 91)
local npcButton = makeButton("NPC TITANS: ON", 132)
local playerButton = makeButton("PLAYER TITANS: ON", 173)
local refreshButton = makeButton("REFRESH SCAN", 214)

local espEnabled = false
local showNPCs = true
local showPlayers = true
local alive = true
local highlights: {[Model]: Highlight} = {}
local labels: {[Model]: BillboardGui} = {}
local connections: {RBXScriptConnection} = {}

local function isPlayerTitan(model: Model): boolean
    return Players:GetPlayerFromCharacter(model) ~= nil
        and model:GetAttribute("PlayerTitan") == true
end

local function getRoot(model: Model): BasePart?
    local root = model:FindFirstChild("HumanoidRootPart", true)
    if root and root:IsA("BasePart") then return root end
    if model.PrimaryPart then return model.PrimaryPart end
    return model:FindFirstChildWhichIsA("BasePart", true)
end

local function clearModel(model: Model)
    local h = highlights[model]
    if h then h:Destroy(); highlights[model] = nil end
    local label = labels[model]
    if label then label:Destroy(); labels[model] = nil end
end

local function makeLabel(model: Model, root: BasePart)
    local bb = Instance.new("BillboardGui")
    bb.Name = "TitanHunterLabel"
    bb.Adornee = root
    bb.Size = UDim2.fromOffset(190, 42)
    bb.StudsOffsetWorldSpace = Vector3.new(0, 6, 0)
    bb.MaxDistance = 650
    bb.AlwaysOnTop = true
    bb.Parent = gui

    local text = Instance.new("TextLabel")
    text.Size = UDim2.fromScale(1, 1)
    text.BackgroundColor3 = Color3.fromRGB(12, 16, 22)
    text.BackgroundTransparency = 0.2
    text.TextColor3 = Color3.fromRGB(240, 245, 255)
    text.TextStrokeTransparency = 0.65
    text.Font = Enum.Font.GothamSemibold
    text.TextSize = 11
    text.TextWrapped = true
    text.Parent = bb
    Instance.new("UICorner", text).CornerRadius = UDim.new(0, 5)
    labels[model] = bb
    return text
end

local function refresh()
    if not alive then return end
    local character = player.Character
    local localRoot = character and character:FindFirstChild("HumanoidRootPart")
    local found = 0
    local seen: {[Model]: boolean} = {}

    for _, tagged in ipairs(CollectionService:GetTagged("Titan")) do
        local model = tagged:IsA("Model") and tagged or tagged:FindFirstAncestorOfClass("Model")
        if model and model:IsDescendantOf(Workspace) then
            local ownerTitan = isPlayerTitan(model)
            local allowed = (ownerTitan and showPlayers) or (not ownerTitan and showNPCs)
            local root = getRoot(model)
            if allowed and root then
                seen[model] = true
                found += 1
                if espEnabled then
                    local h = highlights[model]
                    if not h then
                        h = Instance.new("Highlight")
                        h.Name = "TitanHunterHighlight"
                        h.Adornee = model
                        h.DepthMode = Enum.HighlightDepthMode.Occluded
                        h.FillTransparency = 0.82
                        h.OutlineTransparency = 0.08
                        h.Parent = gui
                        highlights[model] = h
                    end
                    local color = ownerTitan and Color3.fromRGB(65, 205, 235) or Color3.fromRGB(255, 170, 75)
                    h.FillColor = color
                    h.OutlineColor = color

                    local textLabel = labels[model] and labels[model]:FindFirstChildOfClass("TextLabel")
                    if not textLabel then textLabel = makeLabel(model, root) end
                    labels[model].Adornee = root
                    local humanoid = model:FindFirstChildOfClass("Humanoid")
                    local hp = humanoid and string.format("%.0f%%", humanoid.Health / math.max(humanoid.MaxHealth, 1) * 100) or "HP n/a"
                    local distance = localRoot and (root.Position - (localRoot :: BasePart).Position).Magnitude or 0
                    textLabel.Text = string.format("%s  |  %s\n%s  |  %.0f studs", ownerTitan and "PLAYER" or "NPC", model.Name, hp, distance)
                else
                    clearModel(model)
                end
            end
        end
    end

    for model in pairs(highlights) do
        if not seen[model] then clearModel(model) end
    end
    for model in pairs(labels) do
        if not seen[model] then clearModel(model) end
    end
    status.Text = string.format("Registry scan complete\nTagged Titan models: %d  |  ESP: %s", found, espEnabled and "ON" or "OFF")
end

espButton.Activated:Connect(function()
    espEnabled = not espEnabled
    espButton.Text = "ESP: " .. (espEnabled and "ON" or "OFF")
    refresh()
end)
npcButton.Activated:Connect(function()
    showNPCs = not showNPCs
    npcButton.Text = "NPC TITANS: " .. (showNPCs and "ON" or "OFF")
    refresh()
end)
playerButton.Activated:Connect(function()
    showPlayers = not showPlayers
    playerButton.Text = "PLAYER TITANS: " .. (showPlayers and "ON" or "OFF")
    refresh()
end)
refreshButton.Activated:Connect(refresh)
close.Activated:Connect(function()
    alive = false
    for model in pairs(highlights) do clearModel(model) end
    gui:Destroy()
end)

-- Drag support for mouse and touch.
local dragging = false
local dragStart: Vector2? = nil
local startPosition: UDim2? = nil
title.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = true
        dragStart = input.Position
        startPosition = panel.Position
    end
end)
UserInputService.InputChanged:Connect(function(input)
    if dragging and dragStart and startPosition
        and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
        local delta = input.Position - dragStart
        panel.Position = UDim2.new(startPosition.X.Scale, startPosition.X.Offset + delta.X,
            startPosition.Y.Scale, startPosition.Y.Offset + delta.Y)
    end
end)
UserInputService.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        dragging = false
    end
end)

table.insert(connections, CollectionService:GetInstanceAddedSignal("Titan"):Connect(refresh))
table.insert(connections, CollectionService:GetInstanceRemovedSignal("Titan"):Connect(refresh))
task.spawn(function()
    while alive and gui.Parent do
        refresh()
        task.wait(3)
    end
end)

refresh()
print("[TitanHunter] Live Developer Monitor v2 loaded.")
