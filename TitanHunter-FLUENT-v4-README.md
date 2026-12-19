# Titan Hunter Fluent v4.0

A performance-focused client monitor for a Roblox experience you own, paired with a server-authorised NPC-only test action.

## Files

- Client console: [TitanHunter-FLUENT-v4.client.lua](./TitanHunter-FLUENT-v4.client.lua)
- Server test service: [NPC-TEST-SYSTEM/ServerScriptService/TitanHunterTestService.server.lua](./NPC-TEST-SYSTEM/ServerScriptService/TitanHunterTestService.server.lua)

## Client loader

Run this only in a client environment that supports both `loadstring` and `game:HttpGet`:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/emrecanyaprakli419-lgtm/titan/main/TitanHunter-FLUENT-v4.client.lua"))()
```

A normal Roblox LocalScript does not support this bootstrap. For a standard Studio installation, bundle Fluent as a ModuleScript in the experience and replace the bootstrap with a local `require`.

## Server installation

1. Put `TitanHunterTestService.server.lua` in `ServerScriptService` as a normal Script.
2. In the server Script, add your own trusted tester UserIds to `TESTER_USER_IDS`. The user who owns a user-owned experience is authorised automatically.
3. Keep the service disabled by default. In a private Studio/test server, enable it explicitly with:

   ```lua
   workspace:SetAttribute("TitanHunterTestMode", true)
   ```

4. Turn the test service off after testing:

   ```lua
   workspace:SetAttribute("TitanHunterTestMode", false)
   ```

The service also accepts the same attribute on `game`, but setting it on `Workspace` is the documented setup. The server additionally fails closed unless it is running in Studio or a Roblox private/reserved server; setting the attribute in a public server does not enable the test actions.

## NPC contract

For the monitor:
- Add the CollectionService tag `Titan` to an NPC Model, or use the dedicated test tag below.
- The model should contain a Humanoid and a root part (HumanoidRootPart, PrimaryPart, Torso, or UpperTorso).

For server-authorised snap-and-hit:
- Add the CollectionService tag `TitanHunterTestNPC` directly to the NPC Model.
- The model must contain a live Humanoid and a BasePart named `NapeHitbox`.
- Set `NapeHitbox.CanQuery = true`.

The test tag is deliberately separate from the ordinary `Titan` monitor tag. A model tagged only `Titan` is monitor-only and cannot receive test damage.

## Consent-based player test roster

1. Enable the server test mode in a private Studio/test server.
2. Each player who agrees to be a test target enables **Allow other authorised testers to test-hit me** in the Players tab.
3. Only opted-in players appear in the target dropdown.
4. Only the experience creator / a UserId in `TESTER_USER_IDS` can use **Snap behind + test hit** or the automatic player test toggle.
5. The target can disable opt-in at any time. The server checks opt-in before repositioning and again before applying damage. Disabling the global test mode clears all opt-ins.

The server-side opt-in attribute is `TH_PvPTestOptIn`. Player test actions use an isolated `Humanoid:TakeDamage(10)` test hit; they are not connected to the production weapon / combat pipeline. A player character is still rejected as an NPC target.

## Performance changes

- NPC discovery is seeded once, then maintained with CollectionService tag-added / tag-removed signals.
- Full metadata resolution is cached instead of repeatedly running recursive searches.
- Registry refresh defaults to 4 seconds and yields between batches.
- Distance/health snapshots update every 0.5 seconds using cached references.
- ESP refresh defaults to 0.8 seconds and is capped at 12 models.
- UI and player-roster updates are throttled to reduce repeated Fluent redraws.
- Player character exclusion uses a weak character registry instead of iterating through every player for each NPC.

## Important behaviour and limits

- Auto snap-and-hit works only for models tagged `TitanHunterTestNPC`.
- The client sends a target model only. The server validates authorisation, test-mode state, target tag, Humanoid, nape hitbox, distance, obstruction, cooldown, and post-snap line of sight.
- The server computes the snap destination from the NPC's server-side nape and pivot. Client-supplied positions are never accepted.
- The server applies 35 test damage only to the tagged NPC Humanoid.
- Player test hits are a separate path and require the target's explicit `TH_PvPTestOptIn` attribute plus an authorised tester. The player test damage is 10 per accepted hit.
- Keep the test mode disabled in public gameplay. Use a private Studio/test server and a small tester allowlist. Player test mode is opt-in and the target may revoke it at any time.
- The client and server files received static review only; they have not been executed in your Roblox place. Validate the tag names, hitbox placement, collision setup, and Fluent UI behaviour in Studio before using them.

## Known integration point

This is a test harness, not a replacement for the game's ODM/combat controller. If you want the test hit to use your production Titan damage pipeline instead of the isolated test damage value, the server service must be wired into that server-side combat module. Do not call client-owned combat remotes to award test damage.
