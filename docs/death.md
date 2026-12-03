# Death, PvP and page theft (milestone 7)

Design doc sections: **Death and risk**, **PvP and spellbook theft**, and the open-question
answers (death rule confirmed; "Allow for PvE"). Done when: killing a player drops their bag,
and a torn page can be cast in-raid.

Every number lives in `Shared/Config/Death.luau` (DOC = from the design doc, GUESS = tune me).

## What happens at 0 HP

| Situation | Result |
| --- | --- |
| Solo, or no squadmate left standing in the raid | You die. |
| A squadmate is alive, standing and still in the raid | You're **downed** for 20 s (DOC). |
| Hit again while downed | Damage past your downed HP (25, GUESS) finishes you. |
| A squadmate holds F on you for 4 s | Revived with 30 HP (DOC). |
| The 20 s run out, or your last standing squadmate dies or leaves | You die (DOC). |
| The Unraveling collapse | Kills outright, downed or not. |

While downed your body is limp (ragdoll), you can't cast, loot, channel or open bags, and enemies
ignore you. Your screen shows the bleed-out timer; everyone near you sees a "DOWNED" bar.
Only your squad sees the Revive prompt.

Squads: MatchService still makes every wizard their own squad (`Config/Match.SquadsFromParties`
is off), so in normal play everyone dies at 0 HP until parties become squads. Studio's stand-in
wizard (below) can join your squad to test downs and revives.

## Death drops

DOC: dying loses everything carried except one soulbound item. Everything in the bag drops, and so do
the staff core and trinket you took in, unless one of them is soulbound at the Loadout Wardrobe
(milestone 8, `docs/tower.md`). The stash, Aether and known spells are never at risk.

A dead wizard leaves:

- **Their body**, frozen where it fell, with a "FALLEN" name plate. When the player respawns in the
  Tower, the server swaps their character for a frozen copy, so the body stays in the ruin.
- **A loot bag** (a leather satchel) beside it, holding everything they lost. It glints with the
  colour of its best relic. **Anyone** can press F to open it and Take items (or Take all) into
  their own bag; partial stacks stay behind if your bag is full. It crumbles away once empty.
- Bodies and bags are parented into their room, so a wing collapse takes them down with it.
- Leaving mid-raid counts as death (DOC): the leaver's bag drops where they stood (no body).
- Deaths inside a collapsing wing or outside the ruin leave nothing.

## Tearing a page

Hold F on a dead wizard's body for 3 s to tear out one of their equipped spells at random. You get a
**Spell Page** with 3 charges (DOC). Each body can be torn once. If your bag is full the page falls at
your feet as a pickup.

## Casting Spell Pages

- Every Spell Page in your bag can be cast in the raid. The first page you carry is readied
  automatically; press **Use** (the button reads "Ready (key 5)") on another page to ready that one.
- **Key 5** casts the readied page at the crosshair. GUESS: it costs no mana (the charges are the cost)
  and has its own cooldown, separate from the same spell in your slots.
- Each cast uses a charge; the page crumbles after its last charge. Extract with a page to study it in
  the Tower's Research Desk (milestone 8).
- The readied page shows as a chip at the top right: spell name, charges and its cooldown.

## Spawn protection

15 s of invulnerability after entering the ruin, ended early the moment you cast (DOC). Shown as the
classic Roblox force-field sparkle and a countdown chip. Damage checks the character attribute
`SpawnProtected`; the collapse still kills.

## PvE raids

Jalen's answer: allow PvE. The Tower has a **Raid Mode lectern** beside the Raid Portal. Pressing F
switches the next raid between **PvP** (default) and **PvE**; the plate above the book shows which.
GUESS: one raid runs at a time, so the mode is per raid, and anyone in the Tower can switch it before
the raid starts. In a PvE raid wizards can't hurt (or knock back) each other; enemies and the
collapse still can. Bodies, loot bags and page tearing work the same.

## Code

| File | What |
| --- | --- |
| `Shared/Config/Death.luau` | All the numbers. |
| `Shared/DeathTypes.luau` | Payload and rule types. |
| `Shared/Death/DeathRules.luau` | Pure rules (down or die, bleed-out, holds, drops, tear pick, charges, PvE). Unit-tested. |
| `Server/Services/DeathService.luau` | Wires it together (Priority 45, after MatchService). |
| `Server/Death/Downed.luau` | Downed state, revive prompt, bleed-out. |
| `Server/Death/Bodies.luau` | Bodies, loot bags, taking items, tearing pages. |
| `Server/Death/BodyModel.luau` | The satchel, frozen body copy, name plate, paper burst. |
| `Server/Death/SpellPages.luau` | The readied page and its charges (CombatService's slot 5). |
| `Server/Death/SpawnProtection.luau` | The 15 s protection. |
| `Server/Death/Wizards.luau`, `Holds.luau`, `Notify.luau` | Helpers. |
| `Client/Controllers/DeathController.luau` | Downed screen, downed bars, revive prompt filter, chips, toasts. |
| `Client/Controllers/BodyLootController.luau` | The loot bag panel. |

Changes to earlier milestones' code:

- `Combat/Damage`: a down handler for lethal hits, the `SpawnProtected` attribute, PvE, and
  squads for stand-in wizards.
- `Combat/Ragdoll`: downed bodies don't get up on their own; `Ragdoll.release` for revives.
- `CombatService` / `WizardState`: slot 5 casts the readied page (own cooldown, no mana).
- `LootService:UseCharge`; Spell Pages are now usable (Use readies them).
- `MatchService` / `Lobby`: raid mode and the lectern.
- `SpellController`, `InputController`, `Config/Controls`: key 5.
- `BagController:Toast` for other controllers' notices.

Net: `BodyLoot` (S->viewer), `BodyAction` (C->S), `DeathNotice` (S->owner).

## Testing

Unit tests: `require(game.ServerStorage.Tests.death.RunDeathTests)()`.

Studio hooks (DebugService / DebugController):

- `ArcaneServerDebug:Invoke("spawnWizard", floorPoint, squadOf, items?)`: a stand-in second wizard.
  `squadOf` = a Player to join their squad (to test downs and revives), or a string such as
  `"rival"` for an enemy. `items` is what it drops when it dies.
- `("bodies")`, `("downed")`, `("revive", character)`, `("protect", player)`, `("raidMode", "PvE")`,
  `("squad", player, id)`.
- Client: `ArcaneDebug:Invoke("holdPrompt", prompt, seconds?)` holds F on a prompt;
  `("bodyAction", "Take" | "TakeAll" | "Close", index?)`; `("bodyLoot")`; `("cast", 5)` casts the page.
