--!strict
--[[
	ChannelRules: the extraction channel rules as pure functions, so they can be
	unit-tested without a running game (design doc: Extraction > Channel rules).

	- Moving more than 2 studs, casting, or being ragdolled cancels the channel;
	  taking damage alone doesn't.
	- Also cancelled (GUESS, the doc doesn't list them): dying, being downed, the
	  exit being lost to a collapse, standing in a collapsed room, the raid ending.
]]

local MatchTypes = require(script.Parent.Parent.MatchTypes)

type CancelReason = MatchTypes.CancelReason

export type ChannelCheck = {
	alive: boolean,
	downed: boolean,
	ragdolled: boolean,
	castSinceStart: boolean,
	moved: number, -- studs from where the channel started
	exitValid: boolean, -- the Waystone still stands / the final portal is open / raid running
	inCollapsedArea: boolean,
	raidRunning: boolean,
}

export type RulesConfig = {
	MoveCancelDistance: number,
	MoveSlack: number,
}

local ChannelRules = {}

-- Returns why the channel must stop, or nil if it may continue. Order matters
-- only for which reason is reported when several apply.
function ChannelRules.cancelReason(check: ChannelCheck, cfg: RulesConfig): CancelReason?
	if not check.alive then
		return "Died"
	end
	if not check.raidRunning then
		return "RaidOver"
	end
	if check.inCollapsedArea then
		return "Collapsed"
	end
	if not check.exitValid then
		return "ExitLost"
	end
	if check.downed then
		return "Downed"
	end
	if check.ragdolled then
		return "Ragdolled"
	end
	if check.castSinceStart then
		return "Cast"
	end
	if check.moved > cfg.MoveCancelDistance + cfg.MoveSlack then
		return "Moved"
	end
	return nil
end

-- 0..1 progress of a channel.
function ChannelRules.progress(startedAt: number, now: number, duration: number): number
	if duration <= 0 then
		return 1
	end
	return math.clamp((now - startedAt) / duration, 0, 1)
end

function ChannelRules.isComplete(startedAt: number, now: number, duration: number): boolean
	return now - startedAt >= duration
end

-- Squadmates within `radius` of the portal extract with the channeller.
-- `squads` maps a player key to their squad id; returns the keys that go along.
function ChannelRules.squadmatesInRange<K>(
	channeller: K,
	portal: Vector3,
	radius: number,
	positions: { [K]: Vector3 },
	squads: { [K]: string }
): { K }
	local squad = squads[channeller]
	local list: { K } = {}
	if squad == nil then
		return list
	end
	for key, position in positions do
		if key ~= channeller and squads[key] == squad and (position - portal).Magnitude <= radius then
			table.insert(list, key)
		end
	end
	return list
end

local REASON_TEXT: { [string]: string } = {
	Moved = "you moved",
	Cast = "you cast a spell",
	Ragdolled = "you were knocked down",
	Died = "you died",
	Downed = "you were downed",
	ExitLost = "the exit collapsed",
	Collapsed = "the room collapsed",
	RaidOver = "the raid ended",
}

function ChannelRules.describeReason(reason: CancelReason): string
	return REASON_TEXT[reason] or reason
end

return ChannelRules
