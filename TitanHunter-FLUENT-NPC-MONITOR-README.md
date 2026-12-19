# Titan Hunter — Fluent NPC Monitor v3

A client-side, read-only NPC Titan monitor for the experience owner/developer.

## Loadstring

Run this from a client runtime that supports `loadstring` and `game:HttpGet`:

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/emrecanyaprakli419-lgtm/titan/main/TitanHunter-FLUENT-NPC-MONITOR.client.lua"))()
```

The client script downloads the official Fluent release during startup. The Fluent API usage follows the project's current example: `CreateWindow`, `AddTab`, `AddToggle`, `AddDropdown`, `AddSlider`, and callback handlers.

## Game data contract

The monitor follows the supplied Titan game archive:

- NPC Titan discovery: `CollectionService:GetTagged("Titan")`
- Form: `ShifterType`, falling back to `TitanForm`, then `Pure`
- State: `Dead`, `Transforming`, `InCrystal`, and `Invincible`
- Health: Humanoid health, with replicated `Health` / `MaxHealth` attributes as fallback
- Root: `HumanoidRootPart`, then `PrimaryPart`, `Torso`, or `UpperTorso`
- Optional weak-point presence indicator: descendant named `Nape`

Player character models are excluded even if a tagged descendant is encountered. Only tagged NPC Titan models are displayed.

## Included tabs and features

- **Dashboard:** registry summary, manual scan, nearest-NPC selection, camera reset, proximity notifications.
- **NPC Titans:** target dropdown, name/form/state search, sorting, inactive-state filter, auto-select nearest NPC, selected-NPC details, local camera focus.
- **Visuals:** NPC-only Highlight ESP, name/form/health/distance labels, all-NPC or selected-only mode, range and visual-count limits.
- **Movement:** read-only health, WalkSpeed, jump settings, Humanoid state, movement direction, velocity, and position.
- **Settings:** automatic refresh, scan interval, registry cap, Fluent theme.
- **Diagnostics:** scan duration/count, tracked/visible counts, ping when exposed by the client, and last error.

## Boundaries and installation notes

- This monitor is read-only. It does not fire gameplay remotes, invoke attacks, use weapons, teleport, change CFrame, or write character physics.
- All ESP objects are created locally and removed on unload.
- The tracker is capped by nearest distance before applying the selected display sort, so choosing Name/HP sorting does not remove nearby NPCs from the tracked set.
- The loader requires a client runtime that supports `loadstring` and `game:HttpGet`. A normal Roblox LocalScript cannot execute this loadstring bootstrap. For a standard Studio LocalScript, Fluent must be bundled into the experience as a ModuleScript and the bootstrap replaced with a local `require`.
- The source was statically reviewed. It has not been executed inside the Roblox experience; verify the UI and the tag/attribute contract in a private Studio test session.
