--!strict
-- Types for death, the downed state, bodies and page theft (milestone 7).

local LootTypes = require(script.Parent.LootTypes)

export type RaidMode = "PvP" | "PvE"

-- One wizard as the death rules see it. Pure data, so the rules are unit-testable.
export type WizardInfo = {
	Id: string, -- any unique key (a UserId, or a debug dummy's name)
	Squad: string?,
	Alive: boolean,
	Downed: boolean,
	Active: boolean, -- still in the raid (not extracted, not in the Tower)
}

-- S->viewer "BodyLoot": the contents of a dead wizard's loot bag.
export type BodyLootKind = "Open" | "Update" | "Close"
export type BodyLootPayload = {
	Kind: BodyLootKind,
	BodyId: number,
	Title: string?, -- "Jalen's bag"
	Items: { LootTypes.BagItem }?,
}

-- C->S "BodyAction": (action, bodyId, index?)
export type BodyActionKind = "Take" | "TakeAll" | "Close"

-- S->owner "DeathNotice": one-line toasts about downs, revives, tears and pages.
export type DeathNoticeKind =
	"Downed"
	| "MateDowned"
	| "Revived"
	| "RevivedMate"
	| "BledOut"
	| "TornPage"
	| "PageDropped"
	| "PageReady"
	| "PageSpent"
	| "BagFull"
	| "NothingToTear"
	| "ProtectionEnded"
export type DeathNoticePayload = {
	Kind: DeathNoticeKind,
	Name: string?, -- the other wizard involved
	SpellId: string?,
	Charges: number?,
}

return {}
