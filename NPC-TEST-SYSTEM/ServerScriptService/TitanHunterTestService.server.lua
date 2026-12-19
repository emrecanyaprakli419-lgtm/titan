--!strict
-- Titan Hunter Test Service v2
-- Install as a Script in ServerScriptService.
-- All movement and damage requests are validated on the server.
-- Combat actions are restricted to explicitly tagged NPC test models.
-- Player characters are NEVER valid damage/teleport targets.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

local NPC_TAG = "TitanHunterTestNPC"
local REMOTE_NAME = "TitanHunterTestRF"
local TEST_MODE_ATTRIBUTE = "TitanHunterTestMode"
local PLAYER_TEST_ATTRIBUTE = "TH_TestParticipant"

local DAMAGE_PER_HIT = 35
local MAX_NAPE_DISTANCE = 32
local MAX_SNAP_DISTANCE = 120
local SNAP_STANDOFF = 6
local SERVER_COOLDOWN = 1.1
local REQUEST_THROTTLE = 0.2
local SNAP_BOX_SIZE = Vector3.new(4, 6, 4)

-- Add trusted tester UserIds here. The experience creator is always trusted.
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

local function testModeEnabled(): boolean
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
    player:SetAttribute(PLAYER_TEST_ATTRIBUTE, testModeEnabled() and isAuthorized(player))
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

local function getNapeHitbox(target: Model): BasePart?
    local candidate = target:FindFirstChild("NapeHitbox", true)
    if candidate and candidate:IsA("BasePart") then
        return candidate
    end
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
        return nil, nil, nil, "Player characters are not valid targets."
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

local function hasLineOfSight(character: Model, nape: BasePart, origin: Vector3): boolean
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    params.IgnoreWater = true

    local result = Workspace:Raycast(origin, nape.Position - origin, params)
    return result ~= nil and result.Instance == nape
end

local function isRequestThrottled(player: Player): boolean
    local now = os.clock()
    local previous = lastRequestAt[player.UserId] or 0
    if now - previous < REQUEST_THROTTLE then
        return true
    end
    lastRequestAt[player.UserId] = now
    return false
end

local function isOnCooldown(player: Player): boolean
    return os.clock() - (lastActionAt[player.UserId] or 0) < SERVER_COOLDOWN
end

local function applyNapeHit(player: Player, target: any): (boolean, string)
    if not testModeEnabled() then
        return false, "TitanHunterTestMode is disabled."
    end
    if not isAuthorized(player) then
        return false, "Not authorized for NPC test automation."
    end
    if isRequestThrottled(player) then
        return false, "Request throttled."
    end
    if isOnCooldown(player) then
        return false, "Server cooldown."
    end

    local character, _, root = getLivingCharacter(player)
    if not character or not root then
        return false, "Your character is not ready."
    end

    local npc, npcHumanoid, nape, validationError = validateNpc(target)
    if not npc or not npcHumanoid or not nape then
        return false, validationError or "Invalid NPC target."
    end

    if (nape.Position - root.Position).Magnitude > MAX_NAPE_DISTANCE then
        return false, "Nape is out of test range."
    end
    if not hasLineOfSight(character, nape, root.Position) then
        return false, "Nape is obstructed."
    end

    lastActionAt[player.UserId] = os.clock()
    npcHumanoid:TakeDamage(DAMAGE_PER_HIT)
    return true, ("NPC nape test hit accepted (%d damage)."):format(DAMAGE_PER_HIT)
end

local function snapAndAttack(player: Player, target: any): (boolean, string)
    if not testModeEnabled() then
        return false, "TitanHunterTestMode is disabled."
    end
    if not isAuthorized(player) then
        return false, "Not authorized for NPC test automation."
    end
    if isRequestThrottled(player) then
        return false, "Request throttled."
    end
    if isOnCooldown(player) then
        return false, "Server cooldown."
    end

    local character, _, root = getLivingCharacter(player)
    if not character or not root then
        return false, "Your character is not ready."
    end

    local npc, npcHumanoid, nape, validationError = validateNpc(target)
    if not npc or not npcHumanoid or not nape then
        return false, validationError or "Invalid NPC target."
    end

    local initialDistance = (nape.Position - root.Position).Magnitude
    if initialDistance > MAX_SNAP_DISTANCE then
        return false, ("NPC is too far away (%.1f / %d studs)."):format(initialDistance, MAX_SNAP_DISTANCE)
    end

    -- The snap point is derived from the NPC's server-side nape location and pivot.
    -- It cannot be supplied by the client.
    local pivot = npc:GetPivot()
    local outward = nape.Position - pivot.Position
    local flatOutward = Vector3.new(outward.X, 0, outward.Z)
    if flatOutward.Magnitude < 0.05 then
        local look = pivot.LookVector
        flatOutward = Vector3.new(-look.X, 0, -look.Z)
    end
    if flatOutward.Magnitude < 0.05 then
        flatOutward = Vector3.new(0, 0, 1)
    end

    local destination = nape.Position + flatOutward.Unit * SNAP_STANDOFF + Vector3.new(0, 1.5, 0)
    local destinationCFrame = CFrame.lookAt(destination, nape.Position)

    local overlapParams = OverlapParams.new()
    overlapParams.FilterType = Enum.RaycastFilterType.Exclude
    overlapParams.FilterDescendantsInstances = { character, npc }
    overlapParams.MaxParts = 12

    local blockers = Workspace:GetPartBoundsInBox(destinationCFrame, SNAP_BOX_SIZE, overlapParams)
    if #blockers > 0 then
        return false, "Nape approach point is obstructed; snap cancelled."
    end

    local originalPivot = character:GetPivot()
    local snapOk, snapError = pcall(function()
        character:PivotTo(destinationCFrame)
    end)
    if not snapOk then
        return false, "Server reposition failed: " .. tostring(snapError)
    end

    RunService.Heartbeat:Wait()

    -- Revalidate the target after the reposition. If anything changed, restore the character.
    local stillValidNpc, stillValidHumanoid, stillValidNape = validateNpc(target)
    local newCharacter, _, newRoot = getLivingCharacter(player)
    if not stillValidNpc or not stillValidHumanoid or not stillValidNape or not newCharacter or not newRoot then
        if character.Parent then
            character:PivotTo(originalPivot)
        end
        return false, "Target or character changed during test action."
    end

    if (stillValidNape.Position - newRoot.Position).Magnitude > MAX_NAPE_DISTANCE
        or not hasLineOfSight(newCharacter, stillValidNape, newRoot.Position) then
        if character.Parent then
            character:PivotTo(originalPivot)
        end
        return false, "Post-snap nape validation failed; original position restored."
    end

    lastActionAt[player.UserId] = os.clock()
    stillValidHumanoid:TakeDamage(DAMAGE_PER_HIT)
    return true, ("NPC snap-and-hit accepted (%d damage)."):format(DAMAGE_PER_HIT)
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
                    and "Authorized NPC test session."
                    or "Not authorized. Add your UserId to TESTER_USER_IDS."),
            NpcTag = NPC_TAG,
            MaxNapeDistance = MAX_NAPE_DISTANCE,
            MaxSnapDistance = MAX_SNAP_DISTANCE,
            PlayerRosterAttribute = PLAYER_TEST_ATTRIBUTE,
        }
    end

    if action == "AttackNape" then
        return applyNapeHit(player, target)
    elseif action == "SnapAndAttack" then
        return snapAndAttack(player, target)
    end

    return false, "Unknown action."
end

Players.PlayerRemoving:Connect(function(player)
    lastActionAt[player.UserId] = nil
    lastRequestAt[player.UserId] = nil
end)

print("[TitanHunter] Test service v2 ready. Test mode must be explicitly enabled; NPCs only.")
