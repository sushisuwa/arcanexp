--!strict
-- The round loop (design doc: Sessions and matchmaking). DOC = from the design doc; GUESS = tune me.
-- Raid timing itself (12 minutes, wing collapses) lives in Config/Raid.

local Match = {}

Match.MaxRaidPlayers = 12 -- DOC: up to 12 wizards; the queue starts early when it's full
Match.QueueCountdown = 30 -- DOC: 30 s after the first wizard queues
Match.MinPlayersToStart = 1 -- GUESS: solo raids allowed (PvE option)
Match.ResultsDuration = 12 -- GUESS: seconds the round results stay up before the next lobby
Match.PersonalResultTime = 8 -- GUESS: seconds your own result card shows after you extract or die
Match.CollapseGrace = 1 -- GUESS: seconds after 12:00 for collapse deaths to land before results
-- GUESS: end the raid as soon as every raider has extracted, died or left, instead of
-- running an empty ruin to 12:00.
Match.EndRaidWhenEmpty = true
Match.SquadsFromParties = false -- DOC wants Roblox parties as squads; every wizard is solo for now

-- Jalen (design doc answer): "Allow for PvE". The Tower's Raid Mode lectern switches
-- the next raid between PvP (wizards can attack each other) and PvE (only the ruin
-- and its enemies can hurt you). GUESS: one raid runs at a time, so the mode is
-- per raid, anyone in the Tower can switch it before the raid starts, and PvP is
-- the default.
Match.DefaultRaidMode = "PvP" :: "PvP" | "PvE"

-- The Tower (lobby). A placeholder hall until milestone 8 adds the stations.
Match.Lobby = {
	Origin = { 0, 0, 0 }, -- GUESS: floor centre; the ruin is 200 studs below
	Radius = 46, -- studs, the hall's floor
	SpawnOffset = { 0, 0, 14 }, -- from Origin; players face the Raid Portal
	PortalOffset = { 0, 0, -30 }, -- the Raid Portal arch
	PromptDistance = 12,
	ModeLecternOffset = { 13, 0, -22 }, -- GUESS: beside the Raid Portal
	ModePromptDistance = 8,
}

-- Studio playtests: raids started in Studio run at Config/Raid.DebugTimeScale.

return Match
