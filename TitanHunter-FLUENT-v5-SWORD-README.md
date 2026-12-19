# Titan Hunter Fluent v5 — Existing Sword Pipeline

NPC-only client helper for the Titan Hunter project.

## What it does

- Keeps the Fluent dashboard, Titan registry, ESP, settings, and diagnostics from v4.
- Lists Roblox `Tool` instances found in the local Character and Backpack.
- Lets the operator select the sword Tool explicitly, or auto-detect a Tool with a sword-like name.
- Provides manual sword activation, “Snap behind + swing sword”, and Auto Hit for the selected NPC Titan.
- Uses the selected Tool's standard `Tool:Activate()` entry point. It does not create damage values, call the old TitanHunter test RemoteFunction, fire combat remotes, or call `Humanoid:TakeDamage()`.
- Player characters are excluded from combat targeting.

## NPC requirements

The target must be a Model in Workspace with either the `Titan` or `TitanHunterTestNPC` CollectionService tag, a living Humanoid, a root part, and a BasePart named `Nape` or `NapeHitbox`.

The model's root part can be `HumanoidRootPart`, `PrimaryPart`, `Torso`, or `UpperTorso`.

## Sword requirements and important limitation

The weapon must be a Roblox `Tool` inside the local Character or Backpack. Its existing implementation must respond to the standard Tool activation event (normally `Tool.Activated`) and run the game's own animation, hitbox, and server-validated damage path.

`Tool:Activate()` is a standard activation trigger, not a way to invoke an arbitrary private ModuleScript function. If the game's sword uses a custom input handler or a different internal entry point instead of `Tool.Activated`, this client will equip and activate the Tool but the actual sword attack may not start. The private sword/combat source is not present in this repository, so no custom entry point is guessed.

The snap is a client-side character pivot. A server-authoritative movement controller or anti-teleport validation in the experience may correct or reject it. It is not a server-side teleport.

## Fluent bootstrap

This loader requires a client runtime that exposes both `loadstring` and `game:HttpGet`:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/emrecanyaprakli419-lgtm/titan/main/TitanHunter-FLUENT-v5-SWORD.client.lua"))()
```

A normal Roblox Studio LocalScript does not support dynamically downloading and executing Lua source. For a standard Studio test, place Fluent in the experience as a ModuleScript and adapt the bootstrap to `require` that local ModuleScript.

## Combat controls

1. Select the NPC Titan in the **NPC Titans** tab.
2. In **Combat**, select the correct sword Tool, or leave it on auto-detect.
3. Use **Snap behind + swing sword** for one action.
4. Enable **Auto Hit (snap + sword)** to repeat the same action. The interval slider controls the delay between activations; the weapon's own cooldown still applies.

Use a nearby NPC test dummy first. Check the Tool's own cooldown, hitbox placement, attack animation, and server damage validation in Studio.

## Validation

This version was statically checked for balanced delimiters, NPC target gates, absence of direct damage calls, and absence of direct RemoteEvent/RemoteFunction calls. It has not been executed in Roblox Studio or tested against the live weapon controller.