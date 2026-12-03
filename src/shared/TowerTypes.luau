--!strict
-- Types for saved player data and the Tower stations (milestone 8).

local LootTypes = require(script.Parent.LootTypes)

type BagItem = LootTypes.BagItem

export type StationId = "Stash" | "Wardrobe" | "Altar" | "Desk"
export type GearSlot = "Core" | "Trinket"

-- One item in saved data (the stash, the pack, an equipped slot). Identity is a
-- relic's hidden identity; it stays on the server and is never sent to a client.
export type StashEntry = {
	Id: number, -- unique within this profile
	Kind: LootTypes.ItemKind,
	Count: number,
	Rarity: LootTypes.Rarity?,
	SpellId: string?,
	Charges: number?,
	ItemId: string?,
	Identity: LootTypes.RelicIdentity?,
}

-- Profile.Data. Plain tables only (ProfileStore rule: no Instances, no userdata).
export type ProfileData = {
	Version: number,
	Aether: number,
	KnownSpells: { string },
	Spells: { string }, -- the 4 equipped spell slots
	Stash: { StashEntry },
	Pack: { StashEntry }, -- consumables going into the next raid
	Core: StashEntry?, -- equipped staff core
	Trinket: StashEntry?, -- equipped trinket
	Soulbound: string, -- "Core" | "Trinket" | "" (nothing)
	NextItemId: number,
	Stats: { Raids: number, Extractions: number, Deaths: number, Identified: number },
}

-- What the owner's client sees (Net "TowerState"). Items are BagItem copies whose
-- Uid is the stash entry Id. No relic identities.
export type TowerView = {
	Loaded: boolean,
	Aether: number,
	KnownSpells: { string },
	Spells: { string },
	Stash: { BagItem },
	StashSlots: number,
	Pack: { BagItem },
	PackSlots: number,
	Core: BagItem?,
	Trinket: BagItem?,
	Soulbound: string,
	InRaid: boolean, -- loadout is locked while you're in a raid
	Stats: { Raids: number, Extractions: number, Deaths: number, Identified: number },
}

export type TowerNoticeKind =
	"Identified"
	| "Learned"
	| "Equipped"
	| "Unequipped"
	| "Soulbound"
	| "Packed"
	| "Unpacked"
	| "Discarded"
	| "Spells"
	| "Extracted"
	| "Lost"
	| "Kit"
	| "Error"

export type TowerNotice = {
	Kind: TowerNoticeKind,
	Text: string, -- one line for a toast
	Item: BagItem?, -- Identified: what the relic became (nil when it sold for Aether)
	Relic: BagItem?, -- Identified: the relic as it was
	IdentityKind: LootTypes.RelicIdentityKind?,
	Aether: number?, -- Aether gained or spent
}

export type TowerStatePayload = {
	View: TowerView,
	Open: StationId?, -- open this station's panel
	Notice: TowerNotice?,
}

-- C->S "TowerAction": (action, a, b)
export type TowerActionKind =
	"Sync"
	| "Identify" -- a = stash id
	| "Study" -- a = stash id of a Spell Page
	| "Research" -- a = spell id
	| "Equip" -- a = stash id
	| "Unequip" -- a = "Core" | "Trinket"
	| "Soulbind" -- a = "Core" | "Trinket" | ""
	| "Pack" -- a = stash id
	| "Unpack" -- a = pack entry id
	| "CycleSpell" -- a = slot 1-4
	| "Discard" -- a = stash id

return {}
