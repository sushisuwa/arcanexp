--!strict
--[[
	RoundRules: the round loop's decisions as pure functions (design doc:
	Sessions and matchmaking), so MatchService stays thin and these can be tested.

	Lobby -> Queue (30 s countdown once someone queues, or straight away at 12)
	-> Raid -> Results -> Lobby.
]]

local MatchTypes = require(script.Parent.Parent.MatchTypes)

type Phase = MatchTypes.Phase
type Outcome = MatchTypes.Outcome
type RaiderResult = MatchTypes.RaiderResult

export type QueueConfig = {
	MaxRaidPlayers: number,
	QueueCountdown: number,
	MinPlayersToStart: number,
}

export type QueueAction = "StartCountdown" | "CancelCountdown" | "StartRaid" | "Wait"

local RoundRules = {}

-- What the lobby should do given how many are queued and the countdown left
-- (nil while no countdown is running).
function RoundRules.queueAction(phase: Phase, queued: number, countdownLeft: number?, cfg: QueueConfig): QueueAction
	if phase ~= "Lobby" and phase ~= "Queue" then
		return "Wait"
	end
	if queued < cfg.MinPlayersToStart then
		return if phase == "Queue" then "CancelCountdown" else "Wait"
	end
	if queued >= cfg.MaxRaidPlayers then
		return "StartRaid" -- DOC: starts early at 12 players
	end
	if phase == "Lobby" then
		return "StartCountdown"
	end
	if countdownLeft ~= nil and countdownLeft <= 0 then
		return "StartRaid"
	end
	return "Wait"
end

-- Can a player join or leave the queue right now?
function RoundRules.canQueue(phase: Phase): boolean
	return phase == "Lobby" or phase == "Queue" -- DOC: no joining mid-raid
end

-- The first `max` queued players (in queue order) go in; the rest wait for the next round.
function RoundRules.pickRaiders<T>(queue: { T }, max: number): ({ T }, { T })
	local going: { T } = {}
	local waiting: { T } = {}
	for i, entry in queue do
		if i <= max then
			table.insert(going, entry)
		else
			table.insert(waiting, entry)
		end
	end
	return going, waiting
end

-- How a death in the raid is recorded.
function RoundRules.deathOutcome(inCollapsedArea: boolean, ruinCollapsed: boolean): Outcome
	return if inCollapsedArea or ruinCollapsed then "LostInCollapse" else "Died"
end

-- The raid ends at the final collapse, or early once nobody is left inside.
function RoundRules.raidOver(stillInside: number, ruinCollapsed: boolean, endWhenEmpty: boolean): boolean
	return ruinCollapsed or (endWhenEmpty and stillInside == 0)
end

local ORDER: { [string]: number } = { Extracted = 1, InRaid = 2, Died = 3, LostInCollapse = 4, Left = 5 }

-- Results order: extracted first (by most items, then earliest out), then the rest.
function RoundRules.sortResults(results: { RaiderResult })
	table.sort(results, function(a: RaiderResult, b: RaiderResult): boolean
		local oa, ob = ORDER[a.Outcome] or 9, ORDER[b.Outcome] or 9
		if oa ~= ob then
			return oa < ob
		end
		if #a.Items ~= #b.Items then
			return #a.Items > #b.Items
		end
		if a.RaidTime ~= b.RaidTime then
			return a.RaidTime < b.RaidTime
		end
		return a.Name < b.Name
	end)
end

local OUTCOME_TEXT: { [string]: string } = {
	InRaid = "Still inside",
	Extracted = "Extracted",
	Died = "Died",
	LostInCollapse = "Lost in the collapse",
	Left = "Left the raid",
}

function RoundRules.describeOutcome(outcome: Outcome): string
	return OUTCOME_TEXT[outcome] or outcome
end

return RoundRules
