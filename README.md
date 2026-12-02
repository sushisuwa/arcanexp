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
