# Loot and Resonance (milestone 4)

## Where things are

| File | What it does |
| --- | --- |
| `src/shared/LootTypes.luau` | Bag item, notice, tier and config types |
| `src/shared/Config/Items.luau` | Item kinds and stack sizes, the 8-slot bag, loot tables by room type, pickup rules |
| `src/shared/Config/Relics.luau` | Rarity weights and Resonance, the three tiers and their auras, hidden relic identities |
| `src/shared/Loot/Bag.luau` | The bag as pure data: add (stacking), remove, Resonance total, snapshot |
| `src/shared/Loot/Resonance.luau` | Resonance total to tier, and the next tier |
| `src/shared/Loot/LootRoller.luau` | Seeded rolls: what a loot spot holds, relic rarity, relic identity |
| `src/server/Loot/Pickups.luau` | Greybox loot models and their F prompts |
| `src/server/Services/LootService.luau` | Spawns loot on every new ruin, owns the bags, pickups, Use/Drop, the server half of the aura |
| `src/client/Controllers/BagController.luau` | Resonance badge, tier banner, pickup toasts, the Tab bag panel |
| `src/client/Controllers/AuraController.luau` | Draws each glowing character's Highlight for this viewer |
| `tests/loot/` | Specs and runner |

## How it works

- **Spawning.** When RuinService builds a ruin, every `LootSpot` marker gets one item rolled from its room
  type's table (`Items.RoomLoot`): Vaults hold relics, Libraries hold Spell Pages, Chambers a mix,
  Corridors rarely anything. Rolls are seeded from the ruin seed, so a seed always places the same loot.
  The seed log line lists what spawned.
- **Rarity** uses the doc's 60/28/10/2 weights, rolled once in the outer ring, best of 2 in the middle ring
  and best of 3 in the Sanctum (Vaults add one more roll). Relics sit in identical closed chests, so rarity
  shows only once you pick one up.
- **Pickup.** F on a pickup (a ProximityPrompt bound to `Controls.Interact`). The server checks the player
  is alive, not ragdolled or downed, within range, not rate limited, and that the room hasn't collapsed.
  Stacks top up first; if the bag can only take part of a pile of shards, the rest stays on the floor.
- **Bag.** 8 slots, server memory only. The owner gets copies through `BagChanged`. Tab opens the panel
  (and frees the mouse): Use works on Mana Potions and Healing Draughts, Drop puts the stack back on the
  floor in front of you.
- **Identity.** A relic's real identity (Aether / staff core / trinket / research / cursed, plus its value)
  is rolled on the server at pickup and kept out of every payload. `LootService:GetRelicIdentity(uid)` is
  for the Tower altar in milestone 8.
- **Resonance.** Sum of carried relics' Resonance (1/2/4/8). 0-4 Dim, 5-11 Glowing, 12+ Blazing. The tier is
  replicated as `ResonanceTier` on the player and the character. The server adds particles and a light;
  each client draws the Highlight, so Blazing shows through walls only to viewers within 120 studs.
  Glowing never shows through walls.
- **For enemies (milestone 5):** `LootService:GetTier(player)` returns `NoticeRange` (30 / 60) and, for
  Blazing, `NoticeRoomRadius = 1` (your room and the rooms next to it).

## Testing

- Unit tests: in the Studio command bar, `require(game.ServerStorage.Tests.loot.RunLootTests)()`.
  `Resonance.spec` is the milestone's "done when" check: relics walk the tiers up and down at 5 and 12.
- Playtest hooks (Studio only): `ArcaneServerDebug:Invoke("give", player, "Relic", "Rare")`,
  `("bag", player)`, `("emptyBag", player)`, `("aura", model, "Blazing")`; and on the client
  `ArcaneDebug:Invoke("toggleBag")`, `("bagAction", "Drop", slot)`, `("bag")`, `("aura", model)`.

## Guesses and small deviations

Everything the doc doesn't pin down is marked `GUESS` in the config. The notable ones:

- **Loot table weights per room type** and shard pile sizes (2-6 outer, 4-10 middle, 8-16 Sanctum).
- **Rarity "toward the Sanctum"** as best-of-N rolls (1 / 2 / 3, +1 in Vaults).
- **Relics look the same until picked up** (closed chest), reading "rarity is visible on pickup" literally.
  Mimics can copy this chest in milestone 5.
- **Pickup is instant** (no hold) within 8 studs. Hold-F is left for channels, revives and page tearing.
- **Spell Pages and Rift Scrolls can't be used yet.** Casting pages from the bag comes with page theft
  (milestone 7), Rift Scrolls with extraction (milestone 6).
- **Death empties the bag.** Dropping it as a loot bag on the body is milestone 7.
- **Tab hides Roblox's player list**, since the list also opens on Tab. It also keeps the raid roster secret.
- **Cursed relic chance 6%**, identity weights and Aether values per rarity.
