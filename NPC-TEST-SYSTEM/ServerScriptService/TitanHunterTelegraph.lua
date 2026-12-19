--!strict
-- Titan Hunter Telegraph API
-- Install as a ModuleScript named TitanHunterTelegraph in ServerScriptService.
-- Require it from the server-side Titan AI when an NPC attack begins/ends.

local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")

local NPC_TAG = "TitanHunterTestNPC"
local Telegraph = {}

local function assertServerTestNpc(npc: Model)
    assert(RunService:IsServer(), "TitanHunterTelegraph must only be used by the server.")
    assert(typeof(npc) == "Instance" and npc:IsA("Model"), "npc must be a Model.")
    assert(npc:IsDescendantOf(workspace), "npc must be in Workspace.")
    assert(CollectionService:HasTag(npc, NPC_TAG), "npc must have the TitanHunterTestNPC tag.")
end

-- direction is the attack's forward/travel direction; radius is the danger-zone radius.
function Telegraph.Begin(npc: Model, origin: Vector3, direction: Vector3, radius: number, duration: number)
    assertServerTestNpc(npc)
    assert(typeof(origin) == "Vector3", "origin must be a Vector3.")
    assert(typeof(direction) == "Vector3", "direction must be a Vector3.")

    local safeRadius = math.clamp(radius, 4, 120)
    local safeDuration = math.clamp(duration, 0.15, 5)
    local flatDirection = Vector3.new(direction.X, 0, direction.Z)
    if flatDirection.Magnitude < 0.001 then
        local look = npc:GetPivot().LookVector
        flatDirection = Vector3.new(look.X, 0, look.Z)
    end
    if flatDirection.Magnitude < 0.001 then
        flatDirection = Vector3.new(0, 0, -1)
    end

    npc:SetAttribute("TH_AttackOrigin", origin)
    npc:SetAttribute("TH_AttackDirection", flatDirection.Unit)
    npc:SetAttribute("TH_AttackRadius", safeRadius)
    npc:SetAttribute("TH_AttackExpiresAt", workspace:GetServerTimeNow() + safeDuration)
    npc:SetAttribute("TH_AttackActive", true)
end

function Telegraph.End(npc: Model)
    assertServerTestNpc(npc)
    npc:SetAttribute("TH_AttackActive", false)
    npc:SetAttribute("TH_AttackExpiresAt", 0)
end

return Telegraph
