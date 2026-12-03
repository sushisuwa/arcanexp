--!strict
-- Types for the round loop and extraction (milestone 6).

local LootTypes = require(script.Parent.LootTypes)

export type Phase = "Lobby" | "Queue" | "Raid" | "Results"

-- How a raider's run ended. "InRaid" while it hasn't yet.
export type Outcome = "InRaid" | "Extracted" | "Died" | "LostInCollapse" | "Left"

export type ExitKind = "Waystone" | "RiftScroll" | "FinalPortal"

-- Why a channel stopped early.
export type CancelReason = "Moved" | "Cast" | "Ragdolled" | "Died" | "Downed" | "ExitLost" | "Collapsed" | "RaidOver"

export type ExitDef = {
	Kind: ExitKind,
	DisplayName: string,
	Channel: number, -- seconds of channelling
	BeamColor: Color3,
}

export type ChannelEventKind = "Started" | "Cancelled" | "Completed" | "Extracted"

-- S->owner "ChannelEvent"
export type ChannelEventPayload = {
	Kind: ChannelEventKind,
	Exit: ExitKind,
	Duration: number?, -- Started: seconds
	StartedAt: number?, -- Started: server time
	Reason: CancelReason?, -- Cancelled
}

export type RaiderResult = {
	UserId: number,
	Name: string,
	Outcome: Outcome,
	Exit: ExitKind?, -- Extracted only
	WithSquad: boolean?, -- extracted through a squadmate's portal
	Items: { LootTypes.BagItem }, -- what went to the stash, or what was lost
	Resonance: number, -- carried at the end of the run
	RaidTime: number, -- raid-clock seconds when the run ended
}

-- S->owner "RaidResult" (your own run, sent the moment it ends)
export type RaidResultPayload = {
	Round: number,
	Result: RaiderResult,
	StashCount: number, -- items in your stash after this run
}

-- S->all "RoundResults" (everyone's runs, sent when the round ends)
export type RoundResultsPayload = {
	Round: number,
	Seed: number,
	Duration: number, -- raid-clock seconds the round lasted
	Raiders: { RaiderResult },
	ShowFor: number, -- seconds until everyone is back in the Tower
}

return {}
