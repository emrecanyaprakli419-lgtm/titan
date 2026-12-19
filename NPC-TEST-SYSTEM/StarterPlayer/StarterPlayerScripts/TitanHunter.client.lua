--!strict
-- Titan Hunter | NPC-only test controller
-- Install as a LocalScript in StarterPlayer > StarterPlayerScripts.
-- This is NOT an executor/loadstring script. It uses a server-authorized RemoteFunction.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local LOCAL_PLAYER = Players.LocalPlayer
local NPC_TAG = "TitanHunterTestNPC"
local REMOTE_NAME = "TitanHunterTestRF"
local ATTACK_RANGE_FALLBACK = 30
local TARGET_SCAN_INTERVAL = 0.15
local ATTACK_INTERVAL = 0.9
local APPROACH_MAX_DISTANCE = 115
local DODGE_PADDING = 11

local Config = {
    AutoTarget = true,
    AutoDodge = false,
    AutoNapeAttack = false,
    AutoApproach = false,
}

local alive = true
local authorized = false
local authorizationMessage = "Checking server authorization..."
local maxNapeDistance = ATTACK_RANGE_FALLBACK
local currentTarget: {Model: Model, Nape: BasePart, Humanoid: Humanoid, Distance: number}? = nil
local lastAttackAt = 0
local attackPending = false
local lastActionMessage = "Waiting for NPC test service."
local scanAccumulator = 0
local uiAccumulator = 0
local wasDodgeMoving = false
local lastDodgeDirection = Vector3.zero

local function getCharacterParts(): (Model?, Humanoid?, BasePart?)
    local character = LOCAL_PLAYER.Character
    if not character then
        return nil, nil, nil
    end
    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
        return nil, nil, nil
    end
    return character, humanoid, root
end

local function getNape(model: Model): BasePart?
    local instance = model:FindFirstChild("NapeHitbox", true)
    if instance and instance:IsA("BasePart") then
        return instance
    end
    return nil
end

local function scanTargets()
    local _, _, root = getCharacterParts()
    if not root then
        currentTarget = nil
        return
    end

    local closest: {Model: Model, Nape: BasePart, Humanoid: Humanoid, Distance: number}? = nil
    local closestDistance = math.huge

    for _, instance in ipairs(CollectionService:GetTagged(NPC_TAG)) do
        if instance:IsA("Model") and instance:IsDescendantOf(Workspace) then
            local model = instance :: Model
            local humanoid = model:FindFirstChildOfClass("Humanoid")
            local nape = getNape(model)
            if humanoid and humanoid.Health > 0 and nape then
                local distance = (nape.Position - root.Position).Magnitude
                if distance < closestDistance then
                    closestDistance = distance
                    closest = {
                        Model = model,
                        Nape = nape,
                        Humanoid = humanoid,
                        Distance = distance,
                    }
                end
            end
        end
    end

    currentTarget = if Config.AutoTarget then closest else nil
end

local function isThreatening(npc: Model, root: BasePart): (boolean, Vector3?)
    if npc:GetAttribute("TH_AttackActive") ~= true then
        return false, nil
    end

    local expiresAt = npc:GetAttribute("TH_AttackExpiresAt")
    local origin = npc:GetAttribute("TH_AttackOrigin")
    local direction = npc:GetAttribute("TH_AttackDirection")
    local radius = npc:GetAttribute("TH_AttackRadius")

    if typeof(expiresAt) ~= "number" or expiresAt <= Workspace:GetServerTimeNow() then
        return false, nil
    end
    if typeof(origin) ~= "Vector3" or typeof(radius) ~= "number" then
        return false, nil
    end

    local offset = root.Position - origin
    local horizontalOffset = Vector3.new(offset.X, 0, offset.Z)
    local dangerDistance = horizontalOffset.Magnitude
    if dangerDistance > math.clamp(radius, 4, 120) + DODGE_PADDING then
        return false, nil
    end

    local forward = Vector3.zero
    if typeof(direction) == "Vector3" then
        forward = Vector3.new(direction.X, 0, direction.Z)
    end

    local away = horizontalOffset
    if away.Magnitude < 0.05 then
        away = -forward
    end
    if away.Magnitude < 0.05 then
        away = Vector3.new(1, 0, 0)
    end

    -- Prefer a lateral dodge relative to the attack direction.
    if forward.Magnitude > 0.05 then
        local flatForward = forward.Unit
        local side = Vector3.new(-flatForward.Z, 0, flatForward.X)
        local otherSide = -side

        local character = LOCAL_PLAYER.Character
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = if character then { character } else {}
        params.IgnoreWater = true

        local sideHit = Workspace:Raycast(root.Position, side * 13, params)
        local otherHit = Workspace:Raycast(root.Position, otherSide * 13, params)
        if sideHit and not otherHit then
            return true, otherSide
        elseif otherHit and not sideHit then
            return true, side
        elseif sideHit and otherHit then
            return true, away.Unit
        end

        -- Choose the side that moves farther away from the NPC attack origin.
        local scoreSide = (root.Position + side * 10 - origin).Magnitude
        local scoreOther = (root.Position + otherSide * 10 - origin).Magnitude
        return true, if scoreSide >= scoreOther then side else otherSide
    end

    return true, away.Unit
end

local function getDodgeDirection(root: BasePart): Vector3?
    local bestDirection: Vector3? = nil
    local bestThreatDistance = math.huge

    for _, instance in ipairs(CollectionService:GetTagged(NPC_TAG)) do
        if instance:IsA("Model") and instance:IsDescendantOf(Workspace) then
            local threatening, direction = isThreatening(instance :: Model, root)
            if threatening and direction then
                local origin = instance:GetAttribute("TH_AttackOrigin")
                local distance = if typeof(origin) == "Vector3"
                    then (root.Position - origin).Magnitude
                    else math.huge
                if distance < bestThreatDistance then
                    bestThreatDistance = distance
                    bestDirection = direction
                end
            end
        end
    end

    return bestDirection
end

-- Build a small, dependency-free mobile-friendly control panel.
local playerGui = LOCAL_PLAYER:WaitForChild("PlayerGui")
local previousGui = playerGui:FindFirstChild("TitanHunterTestGui")
if previousGui then
    previousGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "TitanHunterTestGui"
screenGui.ResetOnSpawn = false
screenGui.DisplayOrder = 50
screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
screenGui.Parent = playerGui

local panel = Instance.new("Frame")
panel.Name = "Panel"
panel.AnchorPoint = Vector2.new(0, 0.5)
panel.Position = UDim2.new(0, 12, 0.5, 0)
local initialViewport = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize.X or 360
local responsiveWidth = math.clamp(initialViewport - 24, 280, 310)
panel.Size = UDim2.fromOffset(responsiveWidth, 366)
panel.BackgroundColor3 = Color3.fromRGB(17, 21, 29)
panel.BorderSizePixel = 0
panel.Parent = screenGui

local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 12)
panelCorner.Parent = panel

local panelStroke = Instance.new("UIStroke")
panelStroke.Color = Color3.fromRGB(65, 78, 98)
panelStroke.Thickness = 1
panelStroke.Transparency = 0.2
panelStroke.Parent = panel

local header = Instance.new("TextLabel")
header.Name = "Header"
header.Position = UDim2.fromOffset(14, 8)
header.Size = UDim2.new(1, -56, 0, 34)
header.BackgroundTransparency = 1
header.Font = Enum.Font.GothamBold
header.Text = "TITAN HUNTER  /  TEST"
header.TextColor3 = Color3.fromRGB(235, 241, 250)
header.TextSize = 14
header.TextXAlignment = Enum.TextXAlignment.Left
header.Parent = panel

local closeButton = Instance.new("TextButton")
closeButton.Name = "Close"
closeButton.Position = UDim2.new(1, -40, 0, 8)
closeButton.Size = UDim2.fromOffset(28, 28)
closeButton.BackgroundColor3 = Color3.fromRGB(42, 49, 62)
closeButton.BorderSizePixel = 0
closeButton.Font = Enum.Font.GothamBold
closeButton.Text = "×"
closeButton.TextColor3 = Color3.fromRGB(240, 244, 250)
closeButton.TextSize = 20
closeButton.Parent = panel
Instance.new("UICorner", closeButton).CornerRadius = UDim.new(0, 8)

local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "Status"
statusLabel.Position = UDim2.fromOffset(14, 48)
statusLabel.Size = UDim2.new(1, -28, 0, 42)
statusLabel.BackgroundColor3 = Color3.fromRGB(27, 34, 45)
statusLabel.BorderSizePixel = 0
statusLabel.Font = Enum.Font.Gotham
statusLabel.Text = "Connecting to server test service..."
statusLabel.TextColor3 = Color3.fromRGB(190, 202, 220)
statusLabel.TextSize = 11
statusLabel.TextWrapped = true
statusLabel.TextXAlignment = Enum.TextXAlignment.Left
statusLabel.Parent = panel
Instance.new("UICorner", statusLabel).CornerRadius = UDim.new(0, 8)

local targetLabel = Instance.new("TextLabel")
targetLabel.Name = "Target"
targetLabel.Position = UDim2.fromOffset(14, 98)
targetLabel.Size = UDim2.new(1, -28, 0, 38)
targetLabel.BackgroundTransparency = 1
targetLabel.Font = Enum.Font.GothamMedium
targetLabel.Text = "TARGET: none"
targetLabel.TextColor3 = Color3.fromRGB(225, 231, 240)
targetLabel.TextSize = 12
targetLabel.TextXAlignment = Enum.TextXAlignment.Left
targetLabel.TextWrapped = true
targetLabel.Parent = panel

local function createToggle(label: string, key: string, y: number)
    local button = Instance.new("TextButton")
    button.Name = key
    button.Position = UDim2.fromOffset(14, y)
    button.Size = UDim2.new(1, -28, 0, 42)
    button.BackgroundColor3 = Color3.fromRGB(31, 39, 52)
    button.BorderSizePixel = 0
    button.Font = Enum.Font.GothamSemibold
    button.TextSize = 12
    button.TextXAlignment = Enum.TextXAlignment.Left
    button.TextColor3 = Color3.fromRGB(220, 228, 240)
    button.Parent = panel
    Instance.new("UICorner", button).CornerRadius = UDim.new(0, 8)

    local padding = Instance.new("UIPadding")
    padding.PaddingLeft = UDim.new(0, 12)
    padding.Parent = button

    local function refresh()
        local enabled = (Config :: any)[key] == true
        button.Text = (enabled and "●  " or "○  ") .. label .. (enabled and "  |  ON" or "  |  OFF")
        button.BackgroundColor3 = enabled
            and Color3.fromRGB(34, 78, 75)
            or Color3.fromRGB(31, 39, 52)
    end

    button.Activated:Connect(function()
        if not authorized then
            lastActionMessage = "Server authorization is required."
            return
        end
        (Config :: any)[key] = not (Config :: any)[key]
        refresh()
    end)

    refresh()
    return button
end

createToggle("Auto target NPC", "AutoTarget", 144)
createToggle("Auto dodge telegraphed attacks", "AutoDodge", 192)
createToggle("Auto nape test attack", "AutoNapeAttack", 240)
createToggle("Auto approach (walking only)", "AutoApproach", 288)

local footer = Instance.new("TextLabel")
footer.Position = UDim2.fromOffset(14, 338)
footer.Size = UDim2.new(1, -28, 0, 20)
footer.BackgroundTransparency = 1
footer.Font = Enum.Font.Gotham
footer.Text = "NPC ONLY  •  RightShift: show/hide"
footer.TextColor3 = Color3.fromRGB(128, 145, 167)
footer.TextSize = 9
footer.TextXAlignment = Enum.TextXAlignment.Left
footer.Parent = panel

local openButton = Instance.new("TextButton")
openButton.Name = "OpenButton"
openButton.AnchorPoint = Vector2.new(0, 0.5)
openButton.Position = UDim2.new(0, 12, 0.5, 0)
openButton.Size = UDim2.fromOffset(48, 48)
openButton.BackgroundColor3 = Color3.fromRGB(30, 94, 88)
openButton.BorderSizePixel = 0
openButton.Font = Enum.Font.GothamBold
openButton.Text = "TH"
openButton.TextColor3 = Color3.new(1, 1, 1)
openButton.TextSize = 15
openButton.Visible = false
openButton.Parent = screenGui
Instance.new("UICorner", openButton).CornerRadius = UDim.new(0, 14)

local function setPanelVisible(visible: boolean)
    panel.Visible = visible
    openButton.Visible = not visible
end

closeButton.Activated:Connect(function()
    setPanelVisible(false)
end)
openButton.Activated:Connect(function()
    setPanelVisible(true)
end)

UserInputService.InputBegan:Connect(function(input, processed)
    if processed then return end
    if input.KeyCode == Enum.KeyCode.RightShift then
        setPanelVisible(not panel.Visible)
    end
end)

local targetHighlight = Instance.new("Highlight")
targetHighlight.Name = "TitanHunterTargetHighlight"
targetHighlight.DepthMode = Enum.HighlightDepthMode.Occluded
targetHighlight.FillColor = Color3.fromRGB(255, 166, 72)
targetHighlight.OutlineColor = Color3.fromRGB(255, 222, 164)
targetHighlight.FillTransparency = 0.92
targetHighlight.OutlineTransparency = 0.12
targetHighlight.Enabled = false
targetHighlight.Parent = Workspace

local remoteInstance = ReplicatedStorage:WaitForChild(REMOTE_NAME, 10)
local testRemote: RemoteFunction? = if remoteInstance and remoteInstance:IsA("RemoteFunction")
    then remoteInstance :: RemoteFunction
    else nil

if not testRemote then
    authorizationMessage = "Missing server service. Install TitanHunterTestService.server.lua."
    lastActionMessage = authorizationMessage
else
    local ok, result = pcall(function()
        return (testRemote :: RemoteFunction):InvokeServer("Status")
    end)
    if ok and type(result) == "table" then
        authorized = result.Authorized == true
        authorizationMessage = tostring(result.Message or "Server response received.")
        if typeof(result.MaxNapeDistance) == "number" then
            maxNapeDistance = math.clamp(result.MaxNapeDistance, 5, 100)
        end
    else
        authorizationMessage = "Could not query the server test service."
    end
end

local function updateStatus()
    if not authorized then
        statusLabel.Text = "LOCKED  •  " .. authorizationMessage
        statusLabel.TextColor3 = Color3.fromRGB(255, 174, 120)
    else
        statusLabel.Text = "AUTHORIZED NPC TEST  •  " .. lastActionMessage
        statusLabel.TextColor3 = Color3.fromRGB(143, 226, 190)
    end

    if currentTarget then
        targetLabel.Text = string.format(
            "TARGET: %s  |  %.1f studs  |  HP %.0f%%",
            currentTarget.Model.Name,
            currentTarget.Distance,
            currentTarget.Humanoid.MaxHealth > 0
                and (currentTarget.Humanoid.Health / currentTarget.Humanoid.MaxHealth * 100)
                or 0
        )
    else
        targetLabel.Text = "TARGET: none  |  Tag NPCs with TitanHunterTestNPC"
    end
end

local function requestNapeAttack(target: Model)
    if not testRemote or attackPending then return end
    attackPending = true
    lastAttackAt = os.clock()

    task.spawn(function()
        local ok, accepted, message = pcall(function()
            return (testRemote :: RemoteFunction):InvokeServer("AttackNape", target)
        end)

        if ok then
            lastActionMessage = tostring(message or (accepted and "Nape hit accepted." or "Nape hit rejected."))
        else
            lastActionMessage = "Server request failed: " .. tostring(accepted)
        end
        attackPending = false
    end)
end

local heartbeatConnection = RunService.Heartbeat:Connect(function(deltaTime)
    if not alive then return end

    scanAccumulator += deltaTime
    uiAccumulator += deltaTime
    if scanAccumulator < TARGET_SCAN_INTERVAL then
        return
    end
    scanAccumulator = 0

    local character, humanoid, root = getCharacterParts()
    if not character or not humanoid or not root then
        currentTarget = nil
        targetHighlight.Enabled = false
        return
    end

    scanTargets()

    if currentTarget then
        targetHighlight.Adornee = currentTarget.Model
        targetHighlight.Enabled = true
    else
        targetHighlight.Adornee = nil
        targetHighlight.Enabled = false
    end

    local dodgeDirection = if Config.AutoDodge and authorized
        then getDodgeDirection(root)
        else nil

    if dodgeDirection then
        lastDodgeDirection = dodgeDirection.Unit
        humanoid:Move(lastDodgeDirection, false)
        wasDodgeMoving = true
    elseif currentTarget and Config.AutoApproach and authorized
        and currentTarget.Distance > maxNapeDistance - 2
        and currentTarget.Distance <= APPROACH_MAX_DISTANCE then
        local offset = currentTarget.Nape.Position - root.Position
        local flat = Vector3.new(offset.X, 0, offset.Z)
        if flat.Magnitude > 0.1 then
            humanoid:Move(flat.Unit, false)
            wasDodgeMoving = true
        end
    elseif wasDodgeMoving then
        humanoid:Move(Vector3.zero, false)
        wasDodgeMoving = false
    end

    if Config.AutoNapeAttack and authorized and currentTarget
        and currentTarget.Distance <= maxNapeDistance
        and os.clock() - lastAttackAt >= ATTACK_INTERVAL then
        requestNapeAttack(currentTarget.Model)
    end

    if uiAccumulator >= 0.22 then
        uiAccumulator = 0
        updateStatus()
    end
end)

local function cleanup()
    if not alive then return end
    alive = false
    if heartbeatConnection.Connected then
        heartbeatConnection:Disconnect()
    end
    local _, humanoid = getCharacterParts()
    if humanoid and wasDodgeMoving then
        humanoid:Move(Vector3.zero, false)
    end
    if targetHighlight then
        targetHighlight:Destroy()
    end
    if screenGui then
        screenGui:Destroy()
    end
end

LOCAL_PLAYER.CharacterRemoving:Connect(function()
    wasDodgeMoving = false
end)

script.Destroying:Connect(cleanup)
updateStatus()
print("[TitanHunter] NPC-only test controller ready. RightShift toggles the panel.")
