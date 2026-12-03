# ArcaneXP (Arcane Extraction)

PvPvE wizard extraction game for Roblox. Luau (`--!strict`), built from files with Rojo.
The design doc is the build spec; milestones follow its "MVP build order".

## Setup

1. Install [Rokit](https://github.com/rojo-rbx/rokit), then run `rokit install` here (installs Rojo, Wally, StyLua, Selene).
2. `wally install` (no packages yet; ProfileStore arrives with persistence).
3. `rojo serve`, then connect from the Rojo plugin in Roblox Studio and press Play.

## Layout

| Folder | Becomes in Studio |
| --- | --- |
| `src/shared` | `ReplicatedStorage.Shared` (Config, Types, Net, Signal) |
| `src/server` | `ServerScriptService.Server` (Services + helpers) |
| `src/client` | `StarterPlayer.StarterPlayerScripts.Client` (Controllers + helpers) |
| `src/character` | `StarterCharacterScripts` (empty `Health` script: no passive regen) |
| `tests` | `ServerStorage.Tests` |

## Conventions

- `Server/init.server.luau` requires every ModuleScript directly under `Services/` and calls
  `Init()` then `Start()` in ascending `Priority` (default 0). `Client/init.client.luau` does the same for `Controllers/`.
  Add a service or controller by dropping a file in; no bootstrap edits.
- Every RemoteEvent is declared in `Shared/Net.luau`. Validate every argument on the server.
- Every tuning number lives in `Shared/Config/*`. Values the design doc doesn't give are marked `GUESS`.

## Playtesting in Studio

Studio's command bar runs with its own copies of modules, so it can't touch live game state directly.
In Studio only, two BindableFunctions drive the real thing:

- `ServerScriptService.ArcaneServerDebug:Invoke("damage", character, amount)` and
  `:Invoke("npcCast", npcModel, "Fireball", aimPoint)` (an NPC fires a projectile spell).
- `Players.LocalPlayer.PlayerScripts.ArcaneDebug:Invoke("aimAt", Vector3)`, `:Invoke("cast", slot)`, `:Invoke("aimPoint")`.
- Loot: `ArcaneServerDebug:Invoke("give", player, "Relic", "Rare")`, `("bag", player)`, `("emptyBag", player)`,
  `("aura", model, "Blazing")`; client `ArcaneDebug:Invoke("toggleBag")`, `("bagAction", "Drop", slot)`, `("bag")`.

- Enemies: `ArcaneServerDebug:Invoke("spawnEnemy", "AnimatedArmor", floorPoint)` (or `"ArcaneWisp"`, `"Mimic"`),
  `("enemies")`, `("clearEnemies")`.
- Round loop: `ArcaneServerDebug:Invoke("startRaid", 6)` (everyone in, x6 speed), `("match")`, `("endRaid")`,
  `("extract", player, "Waystone")`, `("stash", player)`, `("queue", player, true)`.

Tests: `require(game.ServerStorage.Tests.ruin.RunRuinTests)()`, `require(game.ServerStorage.Tests.loot.RunLootTests)()`,
`require(game.ServerStorage.Tests.enemies.RunEnemyTests)()` and `require(game.ServerStorage.Tests.extraction.RunExtractionTests)()`.
More detail: `docs/ruin.md`, `docs/loot.md`, `docs/enemies.md`, `docs/extraction.md`.

On Play you spawn in the Tower; press F at the Raid Portal to queue (see `docs/extraction.md`).

Both are created only when `RunService:IsStudio()` is true.
