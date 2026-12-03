--!strict
-- Type definitions for loot, the raid bag and Resonance (milestone 4).
-- Combat types live in Shared/Types.luau, ruin types in Shared/RuinTypes.luau.

export type ItemKind =
	"Relic"
	| "SpellPage"
	| "AetherShards"
	| "ManaPotion"
	| "HealingDraught"
	| "RiftScroll"
	-- Milestone 8: what identified relics become (Tower Identify Altar).
	| "StaffCore"
	| "Trinket"
	| "ResearchNotes"
export type Rarity = "Common" | "Uncommon" | "Rare" | "Legendary"
export type TierId = "Dim" | "Glowing" | "Blazing"

-- One stack in the bag (or lying in the world). This is exactly what the owner's
-- client sees: a relic's real identity is never in here (see RelicIdentity).
export type BagItem = {
	Uid: number, -- unique per server; ties a relic to its hidden identity
	Kind: ItemKind,
	Count: number,
	Rarity: Rarity?, -- relics only
	SpellId: string?, -- spell pages only
	Charges: number?, -- spell pages only
	ItemId: string?, -- staff cores and trinkets: which one (Config/Items.StaffCores / Trinkets)
}

-- What a relic really is. Rolled on the server at pickup and never sent to the
-- client until the Tower's Identify Altar reveals it (milestone 8).
export type RelicIdentityKind = "Aether" | "StaffCore" | "Trinket" | "Research" | "Cursed"
export type RelicIdentity = {
	Kind: RelicIdentityKind,
	Rarity: Rarity,
	AetherValue: number, -- what it sells for (Cursed relics are worth little)
	ItemId: string?, -- StaffCore / Trinket: which one (milestone 8)
}

-- Bag slots are an array of BagSlotCount entries; false is an empty slot.
export type BagSlots = { BagItem | false }

-- Sent to the bag's owner whenever it changes (Net "BagChanged").
export type BagNoticeKind = "PickedUp" | "BagFull" | "Used" | "Dropped" | "Lost" | "CantUse"
export type BagNotice = {
	Kind: BagNoticeKind,
	Item: BagItem?, -- the item (or the part of a stack) the notice is about
	Count: number?,
}
export type BagChangedPayload = {
	Slots: BagSlots,
	Resonance: number,
	Tier: TierId,
	Notice: BagNotice?,
}

-- Client -> server bag requests (Net "BagAction").
export type BagActionKind = "Use" | "Drop" | "Sync"

-- Config shapes --------------------------------------------------------------

export type Weighted<T> = { value: T, weight: number }
export type Range = { min: number, max: number }

export type ItemDef = {
	Kind: ItemKind,
	DisplayName: string,
	MaxStack: number,
	Usable: boolean, -- can be used from the bag in a raid (potions)
	Color: Color3, -- greybox colour in the world and the bag icon
	Description: string,
}

-- Staff cores and trinkets (design doc: "Each staff core gives one bonus ...,
-- defined in Config/Items"; trinkets give "a small passive").
export type GearStat = "SpellDamage" | "MaxMana" | "Cooldown" | "ManaRegen" | "MaxHealth" | "WalkSpeed"
export type GearDef = {
	Id: string,
	Kind: "StaffCore" | "Trinket",
	DisplayName: string,
	Stat: GearStat,
	Amount: number, -- at Uncommon; scaled by Config/Items.GearRarityScale
	Color: Color3,
	Blurb: string,
}

export type RarityDef = {
	Id: Rarity,
	Weight: number, -- drop weight
	Resonance: number,
	Color: Color3,
}

export type AuraDef = {
	HighlightColor: Color3,
	FillTransparency: number,
	OutlineTransparency: number,
	ThroughWallsRange: number?, -- nil = never through walls; otherwise studs from the viewer
	ParticleColor: Color3,
	ParticleRate: number,
	ParticleSize: number,
	LightRange: number,
	LightBrightness: number,
}

export type TierDef = {
	Id: TierId,
	DisplayName: string,
	MinResonance: number,
	Color: Color3,
	-- Enemy noticing (milestone 5). Enemies notice you within NoticeRange studs,
	-- or, when NoticeRoomRadius is set, from anywhere within that many rooms
	-- (0 = your room, 1 = your room and the rooms next to it).
	NoticeRange: number,
	NoticeRoomRadius: number?,
	Aura: AuraDef?, -- nil = no aura
	Hint: string, -- one line for the HUD
}

return {}
