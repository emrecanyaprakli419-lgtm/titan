--!strict
-- Titan Hunter Test Service
-- Install as a Script in ServerScriptService.
-- This service can damage ONLY server-tagged NPCs named TitanHunterTestNPC.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local NPC_TAG = "TitanHunterTestNPC"
local REMOTE_NAME = "TitanHunterTestRF"
local DAMAGE_PER_HIT = 35
local MAX_NAPE_DISTANCE = 32
local SERVER_COOLDOWN = 0.8

-- Add tester UserIds here for group-owned experiences.
-- For user-owned experiences, the experience creator is authorized automatically.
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

local lastAttackAt: {[number]: number} = {}

local function isAuthorized(player: Player): boolean
    if TESTER_USER_IDS[player.UserId] then
        return true
    end
    return game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId
end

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
        return nil, nil, nil, "Target is not an approved test NPC."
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
        return nil, nil, nil, "NapeHitbox.CanQuery must be enabled for server line-of-sight checks."
    end
    return target, humanoid, nape, nil
end

local function hasLineOfSight(character: Model, nape: BasePart, origin: Vector3, destination: Vector3): boolean
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { character }
    params.IgnoreWater = true

    local result = Workspace:Raycast(origin, destination - origin, params)
    -- Accept only a direct raycast contact with the actual nape hitbox.
    return result ~= nil and result.Instance == nape
end

remote.OnServerInvoke = function(player: Player, action: any, target: any)
    if action == "Status" then
        local authorized = isAuthorized(player)
        return {
            Authorized = authorized,
            Message = authorized
                and "Authorized NPC test session."
                or "Not authorized. Ask the experience owner to add your UserId to TESTER_USER_IDS.",
            NpcTag = NPC_TAG,
            MaxNapeDistance = MAX_NAPE_DISTANCE,
        }
    end

    if action ~= "AttackNape" then
        return false, "Unknown action."
    end
    if not isAuthorized(player) then
        return false, "Not authorized for NPC test automation."
    end

    local now = os.clock()
    local previous = lastAttackAt[player.UserId] or 0
    if now - previous < SERVER_COOLDOWN then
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

    local distance = (nape.Position - root.Position).Magnitude
    if distance > MAX_NAPE_DISTANCE then
        return false, "Nape is out of test range."
    end
    if not hasLineOfSight(character, nape, root.Position, nape.Position) then
        return false, "Nape is obstructed."
    end

    lastAttackAt[player.UserId] = now
    npcHumanoid:TakeDamage(DAMAGE_PER_HIT)
    return true, ("NPC nape test hit accepted (%d damage)."):format(DAMAGE_PER_HIT)
end

Players.PlayerRemoving:Connect(function(player)
    lastAttackAt[player.UserId] = nil
end)

print("[TitanHunter] Server test service ready. Only tagged NPCs can be hit.")
