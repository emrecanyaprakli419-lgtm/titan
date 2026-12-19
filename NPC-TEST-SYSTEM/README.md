# Titan Hunter — NPC-only test automation

This is a **normal Roblox Studio implementation**, not an executor or loadstring script. The system is deliberately restricted to NPC models that the server tags with `TitanHunterTestNPC`.

## Files

- `ServerScriptService/TitanHunterTestService.server.lua` — server authorization and server-validated nape test damage.
- `ServerScriptService/TitanHunterTelegraph.lua` — server ModuleScript API used by Titan AI to publish attack telegraphs.
- `StarterPlayer/StarterPlayerScripts/TitanHunter.client.lua` — mobile-friendly client controls, NPC selection, telegraph dodge, optional walking approach, and nape test requests.

## Studio installation

1. In `ServerScriptService`, create a **Script** named `TitanHunterTestService` and paste the contents of `TitanHunterTestService.server.lua`.
2. In `ServerScriptService`, create a **ModuleScript** named `TitanHunterTelegraph` and paste `TitanHunterTelegraph.lua`.
3. In `StarterPlayer > StarterPlayerScripts`, create a **LocalScript** named `TitanHunter` and paste `TitanHunter.client.lua`.
4. In Studio, tag each test Titan **Model** with the exact CollectionService tag `TitanHunterTestNPC`.
5. Add a BasePart named `NapeHitbox` beneath each tagged NPC model. Position it over the nape/neck weak point and set `CanQuery = true`.
6. Play-test from the experience owner account. For group-owned experiences, add approved tester UserIds to `TESTER_USER_IDS` in the server service.

The server creates `ReplicatedStorage.TitanHunterTestRF` automatically. It accepts a hit request only when the caller is authorized, the target is a server-tagged NPC, the player is alive, the nape is within 32 studs, an exact nape raycast succeeds, and the per-player cooldown has elapsed. The client cannot choose damage or attack a player character.

## Connect attack telegraphs to Titan AI

In the server-side Titan AI, require the module:

```lua
local ServerScriptService = game:GetService("ServerScriptService")
local TitanHunterTelegraph = require(ServerScriptService:WaitForChild("TitanHunterTelegraph"))
```

Immediately before an NPC attack becomes dangerous, publish its warning window:

```lua
TitanHunterTelegraph.Begin(titanModel, attackOrigin, attackForward, 22, 0.8)
```

When the attack is cancelled or its active window ends:

```lua
TitanHunterTelegraph.End(titanModel)
```

- `attackOrigin` is the world-space center of the attack danger zone.
- `attackForward` is the horizontal forward/travel direction of the attack.
- `22` is the danger radius in studs (the module clamps this to a safe configured range).
- `0.8` is the telegraph duration in seconds.

The client dodges laterally when the character is inside the published danger radius. The telegraph must start early enough for the dodge to complete; tune the radius and duration to the actual NPC attack.

## Controls

- **Auto target NPC:** selects the nearest tagged NPC with a valid `NapeHitbox`.
- **Auto dodge:** moves laterally during a tagged NPC's active telegraph.
- **Auto nape test attack:** sends a hit request only when in server range; damage and line of sight are checked on the server.
- **Auto approach:** ordinary Humanoid walking only. It does not fake ODM hooks, change physics, teleport, or bypass the game's movement system.
- **RightShift** or the on-screen button hides/shows the panel.

All automation toggles except target selection start OFF so movement or NPC damage does not begin unexpectedly.

## Integration boundary and validation

The existing game's ODM controller, production combat pipeline, and Titan AI source were not present in the repository when this package was prepared. This release therefore supplies a secure NPC test path and an explicit attack-telegraph interface; it does **not** claim to drive the existing ODM system or invoke the game's production combat pipeline. Actual ODM targeting/hooks require a deliberate adapter to the experience's real client/server movement modules.

The scripts have not been executed inside the user's Roblox place. Validate them in a private Studio test session. Do not tag live gameplay NPCs unless they are intended test targets.
