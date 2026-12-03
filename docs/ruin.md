# The Ruin and the Unraveling (milestone 2 + collapse timer)

## Where things are

| File | What it does |
| --- | --- |
| `src/shared/SeededRandom.luau` | Deterministic RNG (mulberry32) used for everything seeded |
| `src/shared/RuinTypes.luau` | Layout, schedule and config types |
| `src/shared/Config/Rooms.luau` | Grid size, generation rules, room weights, contents, greybox templates |
| `src/shared/Config/Raid.luau` | Unraveling timings, ruin position, Studio debug switches |
| `src/shared/Ruin/RuinGrid.luau` | Grid math: rings, wings, distances, world position to cell |
| `src/shared/Ruin/RuinGenerator.luau` | Seed + config to layout (pure, testable) |
| `src/shared/Ruin/RuinValidator.luau` | Flood fill and every design-doc rule |
| `src/shared/Ruin/UnravelingSchedule.luau` | Seed + config to timed collapse events (pure) |
| `src/server/Ruin/RoomBuilder.luau` | Layout to greybox parts and markers |
| `src/server/Ruin/Unraveling.luau` | Runs the schedule: tint, cracks, collapse, final portal |
| `src/server/Services/RuinService.luau` | Public API, collapse deaths, Studio debug loop |
| `src/client/Controllers/UnravelingController.luau` | Stopgap timer HUD, red edge pulse and rumble |
| `tests/ruin/` | Specs and runner |

## Running it

- **Play in Studio**: MatchService runs the real round loop now (see `docs/extraction.md`). To test the ruin
  alone, set `Config.Raid.DebugAutoStartInStudio = true` (and remove MatchService); RuinService then builds a ruin
  at Y = -200, teleports everyone into the 4 spawn rooms and starts the 12-minute timer. Set
  `DebugTimeScale = 20` to watch a whole raid in 36 seconds. The seed and an ASCII map are
  printed to Output, so any ruin can be rebuilt with `RuinService:BuildRuin(seed)`.
- **Tests**: in the Studio command bar, `require(game.ServerStorage.Tests.ruin.RunRuinTests)()`.

ASCII map legend: `P` spawn, `c` corridor, `C` chamber, `L` library, `V` vault, `W` Waystone,
`#` Sanctum. A gap in a wall is a doorway.

## Guesses and small deviations

Everything the design doc doesn't pin down is marked `GUESS` in the config. The notable ones:

- **SeededRandom instead of `Random.new(seed)`**: a pure-Luau generator, so a seed produces the
  same ruin in Studio, on live servers, on clients and in tests. Same API shape as `Random`.
- **"At least 2 rooms apart"** is read as grid distance >= 2 (`MinWaystoneDistance`). Raise it to
  3 for "at least 2 rooms between".
- **At most 1 Waystone per wing** (`MaxWaystonesPerWing`), so one collapse never takes two exits.
- **Spawns at least 3 rooms apart** (`MinSpawnDistance`), so squads don't start next door.
- **Wing corners**: the outer ring is split as a pinwheel, 5 rooms per wing (see `RuinGrid.wingOf`).
- **Final 30-second warning** before the 12:00 collapse, like the wing warnings.
- **Contents**: Sanctum 4-6 loot and 2-4 enemies, Library 1-2 Spell Pages, Vault Mimic chance 25%,
  Corridor loot 15%. Middle-ring rooms roll contents twice and keep the better roll.
- **Room geometry**: 24-stud walls, 12x14-stud doorways, ruin centred at (0, -200, 0).
- **Rumble** is a client camera shake; there's no sound yet (no audio assets).
