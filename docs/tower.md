# Persistence and the Tower (milestone 8)

Design doc sections: **Tower hub and progression**, **Death and risk**, **Technical architecture**
(PlayerDataService, TowerService, TowerUIController; ProfileStore). Done when: extracted items survive
leaving and rejoining, and dying loses exactly what the Death and risk table says.

Every number lives in `Shared/Config/Tower.luau` (and the gear in `Shared/Config/Items.luau`);
DOC = from the design doc, GUESS = tune me.

## Saved data

Each player has one ProfileStore profile (`ArcaneXP_PlayerData_v1`, key `Player_<UserId>`), session-locked,
saved on extraction, on every Tower transaction and on leave, plus ProfileStore's autosave. It holds:

| Field | What |
| --- | --- |
| `Aether` | The currency. Extracted Aether Shards turn into it (GUESS: 1 shard = 1 Aether, no stash slot). |
| `Stash` | Up to 40 stacks (DOC). Relics keep their hidden identity here, server-side only. |
| `KnownSpells`, `Spells` | Spells learned, and the 4 in your slots. |
| `Core`, `Trinket`, `Soulbound` | Equipped staff core and trinket, and which one is soulbound. |
| `Pack` | Up to 4 consumable stacks going into the next raid. |
| `Stats` | Raids, extractions, deaths, relics identified. |

The client only ever sees a view of this (`StashRules.view`): no relic identities.

ProfileStore comes from Wally (`wally install` puts it in `ServerPackages/`). In Studio it saves for real
only when the place is published with Studio API access on; otherwise ProfileStore uses its own mock store,
which lasts until the playtest stops. Without the package, profiles live in server memory.

## The stations

The four stations stand around the hall, facing the middle; press **F** at one to open its panel.

| Station | What you do |
| --- | --- |
| **Stash Chest** | See everything stashed, your stats; equip gear, pack consumables, discard (click twice). |
| **Identify Altar** | Pay Aether by rarity (DOC: 5 / 15 / 40 / 100) to reveal a relic. A reveal card shows what it was. |
| **Research Desk** | Learn a spell from a Spell Page plus 60 Aether (GUESS), or from 8 Research Notes (GUESS). |
| **Loadout Wardrobe** | Click a spell slot to cycle it through your known spells; equip a staff core and a trinket; soulbind one; pack potions. |

**Identification** (GUESS: the relic turns into what it is on the spot):

- *Aether* relics sell for their value; *Cursed* ones crumble into 1-3 Aether.
- *Staff core* and *trinket* relics become that gear, as strong as the relic was rare (Common x0.5,
  Uncommon x1, Rare x1.5, Legendary x2).
- *Research* relics become Research Notes (1 / 2 / 4 / 8 by rarity).

**Staff cores** (DOC examples, at Uncommon): Ember Core +10% spell damage, Sapphire Core +15 max mana,
Quicksilver Core -10% cooldowns. **Trinkets** (GUESS): Mender's Charm +10 max health, Wellspring Locket
+15% mana regen, Strider's Anklet +6% move speed. Your core shows as a gem in a brass setting on your staff.

**Spells.** Every new wizard knows all four MVP spells (DOC). Jalen chose (2026-12-03) to add
**Frost Lance** next, learnable only here: study a Frost Lance Spell Page (Libraries drop them) for 60
Aether, or spend 8 Research Notes. It's a melee thrust, not a projectile (Jalen, 2026-12-03): the wizard
lunges forward 10 studs with the staff stretched out along the aim, and a lance of ice reaches 40 studs
from the staff. Everyone on that line is hit at once (up to 3; walls stop it). GUESS: 20 mana, 2.5 s
cooldown, 16 damage. It slows whoever it hits to half speed for 3 s. Another hit refreshes the slow; it never stacks. A Ward that
soaks the whole hit, spawn protection or a PvE raid's truce stops the slow too. Chilled wizards and enemies
turn icy blue and shed frost. Code: `Config/Spells` (FrostLance), `Server/Combat/Lunge.luau`, `Server/Combat/Chill.luau`,
`SpellMath.addChill`, `Client/Controllers/ChillVfxController.luau`; tests in `tests/spells`.

## Going in, coming back

| Moment | What happens |
| --- | --- |
| Raid starts | Your pack goes into your bag; your core and trinket go in with you and their bonuses apply. With no gear and an empty pack you get the **Apprentice Kit** (DOC: plain staff, 1 Mana Potion). |
| You extract | The bag goes to the stash (shards to Aether); your core and trinket go back on. |
| You die | The bag and any gear that isn't soulbound drop in your loot bag; the result card lists them. The soulbound item, the stash, Aether and spells are kept. |
| You leave mid-raid | Counts as death (DOC): the same things are lost. |

So nothing is duplicated if a server goes down mid-raid, the pack and the non-soulbound gear leave the
profile when the raid starts; the soulbound item never does.

## Guesses

- **Soulbound** is one of your two equipped items (core or trinket), picked at the wardrobe.
- **Pack**: 4 stacks of Mana Potions, Healing Draughts, Spell Pages or Rift Scrolls (DOC says potions).
- **Apprentice Kit** only when you'd otherwise take nothing, so it can't be farmed next to a full loadout.
- **Overflow**: extracting never destroys loot; the stash can go past 40 and shows as over capacity.
- **Studying a page** costs 60 Aether; learning from notes costs 8 notes; identifying sells Aether relics at once.
- **Gear in the Tower** does nothing; bonuses apply only in a raid.
- **The Raid Portal** waits until your data has loaded.

## Code

| File | What |
| --- | --- |
| `Shared/Config/Tower.luau` | All the Tower and save numbers, station positions. |
| `Shared/TowerTypes.luau` | Profile, view and payload types. |
| `Shared/Tower/StashRules.luau` | Pure rules: stash, extraction commit, identify, research, loadout, raid entry. Unit-tested. |
| `Shared/Tower/GearStats.luau` | What cores and trinkets add up to. Unit-tested. |
| `Shared/Tower/ItemInfo.luau` | Item names, colours and descriptions for every UI. |
| `Server/Data/PlayerData.luau` | ProfileStore profiles (or the memory fallback). |
| `Server/Services/PlayerDataService.luau` | Load on join, release on leave (Priority -10). |
| `Server/Services/TowerService.luau` | Stations, actions, raid entry/extraction/death (Priority 50). |
| `Server/Tower/Stations.luau` | The four station models and prompts. |
| `Server/Tower/RaidGear.luau` | The core and trinket a wizard took into the current raid. |
| `Server/Combat/Modifiers.luau` | Gear bonuses that combat reads. |
| `Client/Controllers/TowerUIController.luau` | The station panels, the identify reveal and the Aether chip. |

Changes to earlier code: `StashStore` writes to the profile; `DeathService` drops raid gear; `MatchService`
lists lost gear and waits for data before queueing; `CombatService`/`WizardState`/`Damage` apply gear
bonuses and the saved spell loadout; `LootService:GiveItem(silent)` and `NewUid`; new item kinds
`StaffCore`, `Trinket`, `ResearchNotes` (`BagItem.ItemId`); `GearController` shows the core.

Net: `TowerState` (S->owner), `TowerAction` (C->S).

## Testing

Unit tests: `require(game.ServerStorage.Tests.tower.RunTowerTests)()` and
`require(game.ServerStorage.Tests.spells.RunSpellTests)()` (Frost Lance).

Studio hooks: `ArcaneServerDebug:Invoke("profile", player)`, `("rejoin", player)` (save, release, load
again), `("stashAdd", player, kind, opts)`, `("aether", player, n)`, `("forgetSpell", player, id)`,
`("resetProfile", player)`, `("toStation", player, station)`, `("tower", player, action, a)`;
client `ArcaneDebug:Invoke("towerView")`, `("towerOpen", station)`, `("towerSelect", stashId)`.
