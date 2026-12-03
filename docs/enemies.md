# Enemies (milestone 5)

## Where things are

| File | What it does |
| --- | --- |
| `src/shared/EnemyTypes.luau` | Enemy kinds, states, brain/senses and config types |
| `src/shared/Config/Enemies.luau` | Every enemy number, spawn tables by room type, the Wisp's bolt, shared behaviour timings |
| `src/shared/Enemies/Noticing.luau` | The noticing rule (30 studs + sight, or the Resonance tier range), room distance, the leash |
| `src/shared/Enemies/EnemyStateMachine.luau` | The doc's state machine as pure functions over a brain |
| `src/server/Enemies/Enemy.luau` | One enemy: sensing, the brain loop, movement, the "!" / "?" bubble, death and drops |
| `src/server/Enemies/Navigator.luau` | PathfindingService paths, cut at the edge of the leash; walks straight when nothing is in the way |
| `src/server/Enemies/EnemyRigs.luau` | Greybox models: R6 knight, floating orb, chest on legs |
| `src/server/Enemies/Armor.luau`, `Wisp.luau`, `Mimic.luau` | Each kind's movement and attack |
| `src/server/Services/EnemyService.luau` | Spawns enemies on every new ruin, keeps the player snapshot, public API |
| `tests/enemies/` | Specs and runner |

## How it works

- **Spawning.** When RuinService builds a ruin, every `EnemySpot` marker gets an enemy from its room type's
  table (`Enemies.RoomSpawns`): Libraries get a Wisp, Chambers, Corridors and the Sanctum a mix of Armor and
  Wisps. Every `MimicSpot` (Vaults, 25% chance) gets a Mimic disguised as a relic chest. Rolls are seeded from
  the ruin seed; the seed log line lists what spawned.
- **State machine** (doc): Idle, Alert ("!" over its head), Chase, Attack, and back to Idle ("?") once the
  target has been lost for 6 seconds. Two extra states: Dormant (a disguised Mimic) and Flee (a Wisp that
  was just hit). Getting hurt by a player counts as noticing them.
- **Noticing** (doc): 30 studs with line of sight, or the player's Resonance tier range from
  `LootService:GetTier`: Glowing 60 studs with sight, Blazing anywhere in the player's room or the rooms
  next to it, through walls. The Sanctum's four cells count as one room. Once chasing, an enemy keeps
  tracking a target it can still see within 90 studs.
- **Leash** (doc): enemies path with PathfindingService and never go more than one room (grid step) from the
  room they spawned in. Paths are cut at the first waypoint outside that area, and a player standing outside
  it counts as lost. Enemies spawned outside the ruin (Studio tests) are leashed to 72 studs instead.
- **Animated Armor**: 120 HP, slow (10 studs/s). The 1.5 s wind-up raises the sword and turns the eyes red;
  the swing deals 20 if you're still within 8 studs and in front of it. Fireball ragdolls it like a player.
- **Arcane Wisp**: 30 HP, floats 6 studs up, holds 25 studs from its target and fires a real server
  projectile (8 damage, every 1.2 s, needs line of sight). Walls and Ward stop the bolt. When hit it flees
  for 1.5 s, then comes back. Fireball hurts it but can't knock it down.
- **Mimic**: 80 HP. While dormant only a real relic chest (built by `Loot/Pickups`, same "Pick up / Relic
  Chest" prompt) is in the world, so nothing gives it away. It wakes when a player comes within 6 studs,
  presses F on it, or shoots it; then it chases and lunges (0.5 s jaws-open tell, 25 damage bite). Noticing
  rules don't apply while it's disguised. After giving up and getting home it turns back into a chest.
- **Drops** (doc): Aether Shards on death (Armor 3-5, Wisp 1-2, Mimic 8-12); a Mimic has a 50% chance to
  drop a relic, of the rarity it was pretending to be. Drops go through `LootService:SpawnLoot`.
- **Collapse.** An enemy standing in a collapsed room is removed with it (no drops).
- **Damage** goes through `CombatService:ApplyDamage` with `Kind = "Enemy"`, so wards and spawn protection
  apply. Enemies never hurt each other (`Damage.isFriendly`).

## Testing

- Unit tests: in the Studio command bar, `require(game.ServerStorage.Tests.enemies.RunEnemyTests)()`.
- Playtest hooks (Studio only):
  `ArcaneServerDebug:Invoke("spawnEnemy", "AnimatedArmor" | "ArcaneWisp" | "Mimic", floorPoint, facing?)`,
  `("enemies")` (id, kind, state, health, position, target for each), `("clearEnemies")`.
- Each enemy model carries `EnemyKind`, `EnemyState` and (during a wind-up) `WindingUp` attributes.

## Guesses and small deviations

Everything the doc doesn't pin down is marked `GUESS` in `Config/Enemies.luau`. The notable ones:

- **Speeds**: Armor 10, Wisp 14, Mimic 14 studs/s (players walk at 16).
- **Ranges**: Armor swings within 6 studs and hits within 8; Wisp fires within 40; Mimic lunges from 11 studs
  and bites within 5.
- **Spawn mix**: Chambers 60/40 Armor/Wisp, Corridors and the Sanctum 50/50 and 60/40.
- **"Adjacent rooms"** for Blazing means the four grid neighbours, through walls; the leash uses the same
  distance.
- **Alert pause** of 0.7 s before chasing, and enemies react to being hurt.
- **Mimic re-disguise** after 8 s idle at home with nobody within 12 studs.
- **"!" / "?" bubble** is hidden by walls (not drawn on top), so it never gives away an enemy behind a wall.
- **Wisp** is immune to Fireball's knockdown (it floats), flees for 1.5 s, 20 studs.
- **Animations**: the Armor uses Roblox's default R6 idle and walk; the Mimic's mouth and the Armor's swing
  are moved in code. Placeholder until the polish milestone.
