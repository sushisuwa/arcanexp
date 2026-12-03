# Extraction and the round loop (milestone 6)

Done when (design doc): a full 12-minute round runs start to finish with wings collapsing on schedule.

## Where things are

| File | What it does |
| --- | --- |
| `src/shared/Config/Extraction.luau` | Exit channel times, the 2-stud rule, portal time, squad radius, beam range |
| `src/shared/Config/Match.luau` | Queue countdown, max raiders, results timing, Tower placement |
| `src/shared/MatchTypes.luau` | Phases, outcomes, exits, remote payloads |
| `src/shared/Extraction/ChannelRules.luau` | Cancel rules, progress, who goes through a squad portal (pure) |
| `src/shared/Match/RoundRules.luau` | Queue decisions, raid-over check, results order (pure) |
| `src/server/Services/ExtractionService.luau` | Prompts on exits, channels, beams, portals, bag to stash |
| `src/server/Services/MatchService.luau` | Lobby -> Queue -> Raid -> Results -> Lobby |
| `src/server/Extraction/ExitFx.luau` | Beam, portal and extraction flash |
| `src/server/Extraction/StashStore.luau` | In-memory stash until milestone 8's ProfileStore |
| `src/server/Match/Lobby.luau` | The Tower hall: spawn pad and the Raid Portal |
| `src/server/Match/Teleport.luau` | Streaming-safe teleports between the Tower and the ruin |
| `src/client/Controllers/MatchController.luau` | Tower banner, your result card, round results |
| `src/client/Controllers/ExtractionController.luau` | Channel bar, break/complete messages, beam range |
| `tests/extraction/` | Specs and runner |

## How a round goes

1. **Lobby.** Everyone spawns in the Tower (above the ruin). Press F at the Raid Portal to join or leave the queue.
2. **Queue.** The first wizard to queue starts a 30-second countdown; 12 queued starts it at once. If everyone leaves, it cancels.
3. **Raid.** A fresh ruin is generated 200 studs below, queued wizards are teleported to the four spawn rooms (round-robin), and the 12-minute Unraveling starts. Wings collapse at 4:30, 6:00, 7:30 and 9:00 with 30 s warnings; the final portal opens at 10:00; everything collapses at 12:00.
4. **Getting out.** Hold F at a Waystone (10 s), at the final portal from 10:00 (5 s), or Use a Rift Scroll from the bag (15 s, anywhere). Stand still: moving more than 2 studs, casting or being ragdolled breaks the channel; taking damage doesn't. A beam rises from the exit while you channel. When it completes, a portal stays open for 3 s and squadmates within 8 studs come with you. Your whole bag goes to your stash and you're back in the Tower with a result card.
5. **Results.** The raid ends at 12:00, or as soon as nobody is left inside. Everyone sees the round's results for 12 s, the ruin is cleared, and the Tower opens the queue again.

Dying in the raid sends you back to the Tower with a "You died" or "Lost in the collapse" card listing what you lost.

## Testing in Studio

- Tests: `require(game.ServerStorage.Tests.extraction.RunExtractionTests)()`.
- `ArcaneServerDebug:Invoke("startRaid", 6)` queues everyone and starts a raid at x6 speed (a 2-minute round). Without a number it uses `Config.Raid.DebugTimeScale`.
- `("match")` returns the phase, queue, raid clock and each raider's outcome; `("endRaid")` jumps to results;
  `("extract", player, "Waystone")` forces an extraction; `("stash", player)` lists the stash; `("queue", player, true)`.
- To test the ruin alone like milestone 2, set `Config.Raid.DebugAutoStartInStudio = true` and remove MatchService.

## Guesses

Everything the doc doesn't pin down is marked `GUESS` in the configs. The notable ones:

- **"Hold F at the exit to start"** is a 0.5 s hold on the prompt; after that you don't keep holding, you stand still.
- **Rift Scroll** is consumed when its channel completes, not when it starts, so a broken channel keeps the scroll.
- **Other things that break a channel**: dying, being downed (milestone 7), the Waystone's wing collapsing, standing in a collapsed room, the raid ending.
- **The portal** opens around the channeller, and the 8-stud squad radius is measured from there.
- **Squads**: every wizard is a solo squad for now (`SquadId` attribute = their UserId, the same attribute combat uses for friendly fire). Grouping Roblox parties is left for when squads matter (milestone 7's downed/revive).
- **The raid ends early when empty** (`EndRaidWhenEmpty`), so nobody waits on an empty ruin until 12:00.
- **Stash** lives in server memory (survives dying and new rounds, not leaving the server) until milestone 8.
- **Results** show for 12 s; your own card for 8 s.
- **The Tower** is a placeholder round hall at the world origin with a spawn pad and the Raid Portal; milestone 8 adds the stations.
- **Health and mana** are refilled when you enter a raid.
