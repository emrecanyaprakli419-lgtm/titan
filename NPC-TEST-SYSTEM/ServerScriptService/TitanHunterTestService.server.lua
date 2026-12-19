--!strict
-- Titan Hunter Test Service v3
-- Install as a Script in ServerScriptService.
-- Server-authoritative test actions for tagged NPCs and explicitly opted-in test players.
-- PvP tests require: server test mode ON, an authorised tester, and target opt-in.
-- Player characters are never accepted as NPC targets.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local NPC_TAG = "TitanHunterTestNPC"
local REMOTE_NAME = "TitanHunterTestRF"
local TEST_MODE_ATTRIBUTE = "TitanHunterTestMode"
local PLAYER_TEST_ATTRIBUTE = "TH_TestParticipant"
local PLAYER_OPT_IN_ATTRIBUTE = "TH_PvPTestOptIn"

local NPC_DAMAGE_PER_HIT = 35
local PLAYER_TEST_DAMAGE = 10
local MAX_NAPE_DISTANCE = 32
local MAX_SNAP_DISTANCE = 120
local MAX_PLAYER_SNAP_DISTANCE = 120
local PLAYER_HIT_RANGE = 12
local SNAP_STANDOFF = 6
local SERVER_COOLDOWN = 1.1
local REQUEST_THROTTLE = 0.2
local SNAP_BOX_SIZE = Vector3.new(4, 6, 4)

-- Add trusted attacker/tester UserIds here. A user-owned experience creator is authorised automatically.
local TESTER_USER_IDS: {[number]: boolean} = {
    -- [123456789] = true,
}

local remoteInstance = ReplicatedStorage:FindFirstChild(REMOTE_NAME)
if remoteInstance and not remoteInstance:IsA("RemoteFunction") then
    error(("[TitanHunter] %s exists but is not a RemoteFunction"):format(REMOTE_NAME))
end

local remote: RemoteFunction
if remoteInstance then
    remote = remoteInstance :: RemoteFunction
else
    remote = Instance.new("RemoteFunction")
    remote.Name = REMOTE_NAME
    remote.Parent = ReplicatedStorage
end

local lastActionAt: {[number]: number} = {}
local lastRequestAt: {[number]: number} = {}
local lastOptInChangeAt: {[number]: number} = {}

local function testModeEnabled(): boolean
    -- Fail closed outside Studio and private/reserved servers, even if an attribute is set by mistake.
    local privateTestEnvironment = RunService:IsStudio() or game.PrivateServerId ~= ""
    if not privateTestEnvironment then return false end

    return Workspace:GetAttribute(TEST_MODE_ATTRIBUTE) == true
        or game:GetAttribute(TEST_MODE_ATTRIBUTE) == true
end

local function isAuthorized(player: Player): boolean
    if TESTER_USER_IDS[player.UserId] then
        return true
    end
    return game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId
end

local function updateParticipantAttribute(player: Player)
    local enabled = testModeEnabled()
    player:SetAttribute(PLAYER_TEST_ATTRIBUTE, enabled and isAuthorized(player))
    if not enabled or player:GetAttribute(PLAYER_OPT_IN_ATTRIBUTE) == nil then
        player:SetAttribute(PLAYER_OPT_IN_ATTRIBUTE, false)
    end
end

for _, player in ipairs(Players:GetPlayers()) do
    updateParticipantAttribute(player)
end

Players.PlayerAdded:Connect(updateParticipantAttribute)
Workspace:GetAttributeChangedSignal(TEST_MODE_ATTRIBUTE):Connect(function()
    for _, player in ipairs(Players:GetPlayers()) do
        updateParticipantAttribute(player)
    end
end)
game:GetAttributeChangedSignal(TEST_MODE_ATTRIBUTE):Connect(function()
    for _, player in ipairs(Players:GetPlayers()) do
        updateParticipantAttribute(player)
    end
end)

local function getLivingCharacter(player: Player): (Model?, Humanoid?, BasePart?)
    local character = player.Character
    if not character then return nil, nil, nil end

    local humanoid = character:FindFirstChildOfClass("Humanoid")
    local root = character:FindFirstChild("HumanoidRootPart")
    if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
        return nil, nil, nil
    end
    return character, humanoid, root
end

local function getNapeHitbox(target: Model): BasePart?
    local candidate = target:FindFirstChild("NapeHitbox", true)
    if candidate and candidate:IsA("BasePart") then return candidate end
    return nil
end

local function validateNpc(target: any): (Model?, Humanoid?, BasePart?, string?)
    if typeof(target) ~= "Instance" or not target:IsA("Model") then
        return nil, nil, nil, "Target must be a Model."
    end
    if not target:IsDescendantOf(Workspace) then
        return nil, nil, nil, "Target is not in Workspace."
    end
    if Players:GetPlayerFromCharacter(target) then
        return nil, nil, nil, "Player characters are not valid NPC targets."
    end
    if not CollectionService:HasTag(target, NPC_TAG) then
        return nil, nil, nil, "Target is not an approved TitanHunterTestNPC."
    end

    local humanoid = target:FindFirstChildOfClass("Humanoid")
    if not humanoid or humanoid.Health <= 0 then
        return nil, nil, nil, "NPC is not alive."
    end

    local nape = getNapeHitbox(target)
    if not nape then
        return nil, nil, nil, "NPC is missing a BasePart named NapeHitbox."
    end
    if not nape.CanQuery then
        return nil, nil, nil, "NapeHitbox.CanQuery must be enabled."
    end

    return target, humanoid, nape, nil
end

local function hasLineOfSightToPart(character: Model, targetPart: BasePart): boolean
    local root = character:FindFirstChild("HumanoidRootPart")
    if not root or not root:IsA("BasePart") then return false end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    params.IgnoreWater = true

    local result = Workspace:Raycast(root.Position, targetPart.Position - root.Position, params)
    return result ~= nil and result.Instance == targetPart
end

local function hasLineOfSightToCharacter(attackerCharacter: Model, targetCharacter: Model): boolean
    local attackerRoot = attackerCharacter:FindFirstChild("HumanoidRootPart")
    local targetRoot = targetCharacter:FindFirstChild("HumanoidRootPart")
    if not attackerRoot or not attackerRoot:IsA("BasePart")
        or not targetRoot or not targetRoot:IsA("BasePart") then
        return false
    end

    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { attackerCharacter }
    params.IgnoreWater = true

    local result = Workspace:Raycast(attackerRoot.Position, targetRoot.Position - attackerRoot.Position, params)
    return result ~= nil and result.Instance:IsDescendantOf(targetCharacter)
end

local function isRequestThrottled(player: Player): boolean
    local now = os.clock()
    local previous = lastRequestAt[player.UserId] or 0
    if now - previous < REQUEST_THROTTLE then return true end
    lastRequestAt[player.UserId] = now
    return false
end

local function canPerformAction(player: Player): (boolean, string?)
    if not testModeEnabled() then return false, "TitanHunterTestMode is disabled." end
    if not isAuthorized(player) then return false, "Not authorised as a test operator." end
    if isRequestThrottled(player) then return false, "Request throttled." end
    if os.clock() - (lastActionAt[player.UserId] or 0) < SERVER_COOLDOWN then
        return false, "Server cooldown."
    end
    return true, nil
end

local function attackNpcNape(player: Player, target: any): (boolean, string)
    local allowed, reason = canPerformAction(player)
    if not allowed then return false, reason or "Action blocked." end

    local character, _, root = getLivingCharacter(player)
    if not character or not root then return false, "Your character is not ready." end

    local npc, npcHumanoid, nape, validationError = validateNpc(target)
    if not npc or not npcHumanoid or not nape then
        return false, validationError or "Invalid NPC target."
    end

    if (nape.Position - root.Position).Magnitude > MAX_NAPE_DISTANCE then
        return false, "Nape is out of test range."
    end
    if not hasLineOfSightToPart(character, nape) then
        return false, "Nape is obstructed."
    end

    lastActionAt[player.UserId] = os.clock()
    npcHumanoid:TakeDamage(NPC_DAMAGE_PER_HIT)
    return true, ("NPC nape test hit accepted (%d damage)."):format(NPC_DAMAGE_PER_HIT)
end

local function snapAndAttackNpc(player: Player, target: any): (boolean, string)
    local allowed, reason = canPerformAction(player)
    if not allowed then return false, reason or "Action blocked." end

    local character, _, root = getLivingCharacter(player)
    if not character or not root then return false, "Your character is not ready." end

    local npc, npcHumanoid, nape, validationError = validateNpc(target)
    if not npc or not npcHumanoid or not nape then
        return false, validationError or "Invalid NPC target."
    end

    local initialDistance = (nape.Position - root.Position).Magnitude
    if initialDistance > MAX_SNAP_DISTANCE then
        return false, ("NPC is too far away (%.1f / %d studs)."):format(initialDistance, MAX_SNAP_DISTANCE)
    end

    -- Destination is computed from server-owned NPC geometry; no client position is accepted.
    local pivot = npc:GetPivot()
    local outward = nape.Position - pivot.Position
    local flatOutward = Vector3.new(outward.X, 0, outward.Z)
    if flatOutward.Magnitude < 0.05 then
        local look = pivot.LookVector
        flatOutward = Vector3.new(-look.X, 0, -look.Z)
    end
    if flatOutward.Magnitude < 0.05 then flatOutward = Vector3.new(0, 0, 1) end

    local destination = nape.Position + flatOutward.Unit * SNAP_STANDOFF + Vector3.new(0, 1.5, 0)
    local destinationCFrame = CFrame.lookAt(destination, nape.Position)

    local overlapParams = OverlapParams.new()
    overlapParams.FilterType = Enum.RaycastFilterType.Exclude
    overlapParams.FilterDescendantsInstances = { character, npc }
    overlapParams.MaxParts = 12
    if #Workspace:GetPartBoundsInBox(destinationCFrame, SNAP_BOX_SIZE, overlapParams) > 0 then
        return false, "Nape approach point is obstructed; snap cancelled."
    end

    local originalPivot = character:GetPivot()
    local snapOk, snapError = pcall(function()
        character:PivotTo(destinationCFrame)
    end)
    if not snapOk then return false, "Server reposition failed: " .. tostring(snapError) end

    RunService.Heartbeat:Wait()

    local validNpc, validHumanoid, validNape = validateNpc(target)
    local newCharacter, _, newRoot = getLivingCharacter(player)
    if not validNpc or not validHumanoid or not validNape or not newCharacter or not newRoot then
        if character.Parent then character:PivotTo(originalPivot) end
        return false, "Target or character changed during test action."
    end

    if (validNape.Position - newRoot.Position).Magnitude > MAX_NAPE_DISTANCE
        or not hasLineOfSightToPart(newCharacter, validNape) then
        if character.Parent then character:PivotTo(originalPivot) end
        return false, "Post-snap nape validation failed; original position restored."
    end

    lastActionAt[player.UserId] = os.clock()
    validHumanoid:TakeDamage(NPC_DAMAGE_PER_HIT)
    return true, ("NPC snap-and-hit accepted (%d damage)."):format(NPC_DAMAGE_PER_HIT)
end

local function setPlayerOptIn(player: Player, requestedValue: any): (boolean, string)
    if typeof(requestedValue) ~= "boolean" then
        return false, "Opt-in value must be boolean."
    end
    if requestedValue and not testModeEnabled() then
        return false, "PvP test mode is disabled."
    end
    if requestedValue then
        local now = os.clock()
        local previous = lastOptInChangeAt[player.UserId] or 0
        if now - previous < 0.5 then
            return false, "Opt-in changes are rate-limited."
        end
        lastOptInChangeAt[player.UserId] = now
    end

    player:SetAttribute(PLAYER_OPT_IN_ATTRIBUTE, requestedValue)
    return true, requestedValue
        and "You opted in to PvP test hits. You can turn this off at any time."
        or "PvP test opt-in disabled."
end

local function snapAndHitPlayer(operator: Player, target: any): (boolean, string)
    local allowed, reason = canPerformAction(operator)
    if not allowed then return false, reason or "Action blocked." end

    if typeof(target) ~= "Instance" or not target:IsA("Player") then
        return false, "Target must be a Player."
    end
    local targetPlayer = target :: Player
    if targetPlayer.Parent ~= Players or targetPlayer == operator then
        return false, "Invalid player test target."
    end
    if targetPlayer:GetAttribute(PLAYER_OPT_IN_ATTRIBUTE) ~= true then
        return false, "Target has not opted in to PvP testing."
    end

    local attackerCharacter = operator.Character
    local attackerHumanoid = attackerCharacter and attackerCharacter:FindFirstChildOfClass("Humanoid")
    local attackerRoot = attackerCharacter and attackerCharacter:FindFirstChild("HumanoidRootPart")
    if not attackerCharacter or not attackerHumanoid or attackerHumanoid.Health <= 0
        or not attackerRoot or not attackerRoot:IsA("BasePart") then
        return false, "Your character is not ready."
    end

    local targetCharacter = targetPlayer.Character
    local targetHumanoid = targetCharacter and targetCharacter:FindFirstChildOfClass("Humanoid")
    local targetRoot = targetCharacter and targetCharacter:FindFirstChild("HumanoidRootPart")
    if not targetCharacter or not targetHumanoid or targetHumanoid.Health <= 0
        or not targetRoot or not targetRoot:IsA("BasePart") then
        return false, "Opted-in player has no living character."
    end

    local initialDistance = (targetRoot.Position - attackerRoot.Position).Magnitude
    if initialDistance > MAX_PLAYER_SNAP_DISTANCE then
        return false, ("Player is too far away (%.1f / %d studs)."):format(initialDistance, MAX_PLAYER_SNAP_DISTANCE)
    end

    -- Behind the target is derived from the target's replicated facing direction.
    local backward = -targetRoot.CFrame.LookVector
    local flatBackward = Vector3.new(backward.X, 0, backward.Z)
    if flatBackward.Magnitude < 0.05 then flatBackward = Vector3.new(0, 0, 1) end
    local destination = targetRoot.Position + flatBackward.Unit * SNAP_STANDOFF + Vector3.new(0, 0.5, 0)
    local destinationCFrame = CFrame.lookAt(destination, targetRoot.Position)

    local overlapParams = OverlapParams.new()
    overlapParams.FilterType = Enum.RaycastFilterType.Exclude
    overlapParams.FilterDescendantsInstances = { attackerCharacter, targetCharacter }
    overlapParams.MaxParts = 12
    if #Workspace:GetPartBoundsInBox(destinationCFrame, SNAP_BOX_SIZE, overlapParams) > 0 then
        return false, "Player approach point is obstructed; snap cancelled."
    end

    local originalPivot = attackerCharacter:GetPivot()
    local snapOk, snapError = pcall(function()
        attackerCharacter:PivotTo(destinationCFrame)
    end)
    if not snapOk then return false, "Server reposition failed: " .. tostring(snapError) end

    RunService.Heartbeat:Wait()

    local currentTargetCharacter = targetPlayer.Character
    local currentTargetHumanoid = currentTargetCharacter
        and currentTargetCharacter:FindFirstChildOfClass("Humanoid")
    local currentTargetRoot = currentTargetCharacter
        and currentTargetCharacter:FindFirstChild("HumanoidRootPart")
    local currentAttackerCharacter = operator.Character
    local currentAttackerRoot = currentAttackerCharacter
        and currentAttackerCharacter:FindFirstChild("HumanoidRootPart")

    local targetStillOptedIn = targetPlayer.Parent == Players
        and targetPlayer:GetAttribute(PLAYER_OPT_IN_ATTRIBUTE) == true
        and currentTargetCharacter == targetCharacter
        and currentTargetHumanoid == targetHumanoid
        and currentTargetRoot == targetRoot

    if not targetStillOptedIn or not currentAttackerCharacter
        or not currentAttackerRoot or not currentAttackerRoot:IsA("BasePart")
        or not currentTargetRoot or not currentTargetRoot:IsA("BasePart")
        or not currentTargetHumanoid or currentTargetHumanoid.Health <= 0 then
        if attackerCharacter.Parent then attackerCharacter:PivotTo(originalPivot) end
        return false, "Player opt-in or character changed; original position restored."
    end

    if (currentTargetRoot.Position - currentAttackerRoot.Position).Magnitude > PLAYER_HIT_RANGE
        or not hasLineOfSightToCharacter(currentAttackerCharacter, currentTargetCharacter) then
        if attackerCharacter.Parent then attackerCharacter:PivotTo(originalPivot) end
        return false, "Post-snap PvP validation failed; original position restored."
    end

    lastActionAt[operator.UserId] = os.clock()
    currentTargetHumanoid:TakeDamage(PLAYER_TEST_DAMAGE)
    return true, ("Opt-in PvP test hit accepted (%d test damage)."):format(PLAYER_TEST_DAMAGE)
end

remote.OnServerInvoke = function(player: Player, action: any, target: any)
    if action == "Status" then
        local enabled = testModeEnabled()
        local authorized = enabled and isAuthorized(player)
        updateParticipantAttribute(player)
        return {
            Enabled = enabled,
            Authorized = authorized,
            Message = not enabled
                and "Set Workspace attribute TitanHunterTestMode = true to enable the private test service."
                or (authorized
                    and "Authorised test operator."
                    or "Not authorised. Add your UserId to TESTER_USER_IDS."),
            NpcTag = NPC_TAG,
            MaxNapeDistance = MAX_NAPE_DISTANCE,
            MaxSnapDistance = MAX_SNAP_DISTANCE,
            MaxPlayerSnapDistance = MAX_PLAYER_SNAP_DISTANCE,
            PlayerRosterAttribute = PLAYER_OPT_IN_ATTRIBUTE,
            PlayerTestDamage = PLAYER_TEST_DAMAGE,
        }
    elseif action == "SetPlayerOptIn" then
        return setPlayerOptIn(player, target)
    elseif action == "AttackNape" then
        return attackNpcNape(player, target)
    elseif action == "SnapAndAttack" then
        return snapAndAttackNpc(player, target)
    elseif action == "SnapAndHitPlayer" then
        return snapAndHitPlayer(player, target)
    end

    return false, "Unknown action."
end

Players.PlayerRemoving:Connect(function(player)
    lastActionAt[player.UserId] = nil
    lastRequestAt[player.UserId] = nil
    lastOptInChangeAt[player.UserId] = nil
end)

print("[TitanHunter] Test service v3 ready. NPC testing and opt-in PvP testing are server-authoritative.")
