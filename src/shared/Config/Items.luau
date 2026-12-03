--!strict
-- Loot items, the raid bag, what spawns in each room type, and pickup rules
-- (design doc: Loot and Resonance). Relic rarity and Resonance live in Config/Relics.
-- Values from the design doc are marked DOC; everything else is a GUESS to tune.

local LootTypes = require(script.Parent.Parent.LootTypes)

type ItemDef = LootTypes.ItemDef
type ItemKind = LootTypes.ItemKind
type Weighted<T> = LootTypes.Weighted<T>
type Range = LootTypes.Range
type GearDef = LootTypes.GearDef

local Items = {}

Items.BagSlots = 8 -- DOC: an 8-slot bag

-- DOC: every item takes 1 slot. MaxStack 1 = doesn't stack.
Items.Definitions = {
	Relic = {
		Kind = "Relic",
		DisplayName = "Relic",
		MaxStack = 1, -- DOC
		Usable = false,
		Color = Color3.fromRGB(214, 170, 72),
		Description = "Unidentified until extracted. Adds Resonance while carried.",
	},
	SpellPage = {
		Kind = "SpellPage",
		DisplayName = "Spell Page",
		MaxStack = 1, -- DOC
		Usable = true, -- DOC: castable from the bag. Use readies it; key 5 casts it (DeathService)
		Color = Color3.fromRGB(236, 224, 190),
		Description = "A spell with 3 charges. Use readies it, then press 5 to cast. Extract it to study in the Tower.",
	},
	AetherShards = {
		Kind = "AetherShards",
		DisplayName = "Aether Shards",
		MaxStack = 50, -- DOC
		Usable = false,
		Color = Color3.fromRGB(110, 230, 255),
		Description = "Currency.",
	},
	ManaPotion = {
		Kind = "ManaPotion",
		DisplayName = "Mana Potion",
		MaxStack = 3, -- DOC
		Usable = true,
		Color = Color3.fromRGB(70, 110, 255),
		Description = "Restores 50 mana.",
	},
	HealingDraught = {
		Kind = "HealingDraught",
		DisplayName = "Healing Draught",
		MaxStack = 3, -- DOC
		Usable = true,
		Color = Color3.fromRGB(220, 60, 70),
		Description = "Restores 40 HP over 4 s.",
	},
	RiftScroll = {
		Kind = "RiftScroll",
		DisplayName = "Rift Scroll",
		MaxStack = 1, -- DOC
		Usable = true, -- Use from the bag starts a 15 s channel (ExtractionService)
		Color = Color3.fromRGB(190, 90, 255),
		Description = "Rare. Opens a personal extraction portal anywhere.",
	},
	-- Milestone 8: an identified relic turns into one of these at the Tower's altar.
	StaffCore = {
		Kind = "StaffCore",
		DisplayName = "Staff Core",
		MaxStack = 1,
		Usable = false,
		Color = Color3.fromRGB(255, 120, 90),
		Description = "Set it in your staff at the Loadout Wardrobe for one bonus. Lost if you die with it, unless soulbound.",
	},
	Trinket = {
		Kind = "Trinket",
		DisplayName = "Trinket",
		MaxStack = 1,
		Usable = false,
		Color = Color3.fromRGB(240, 200, 110),
		Description = "Wear it from the Loadout Wardrobe for a small passive. Lost if you die with it, unless soulbound.",
	},
	ResearchNotes = {
		Kind = "ResearchNotes",
		DisplayName = "Research Notes",
		MaxStack = 99, -- GUESS: notes pile up as one stack
		Usable = false,
		Color = Color3.fromRGB(150, 210, 170),
		Description = "Spend them at the Research Desk to learn a spell.",
	},
} :: { [ItemKind]: ItemDef }

-- Display order in tooltips and docs.
Items.Kinds = {
	"Relic",
	"SpellPage",
	"AetherShards",
	"ManaPotion",
	"HealingDraught",
	"RiftScroll",
	"StaffCore",
	"Trinket",
	"ResearchNotes",
} :: { ItemKind }

-- Staff cores (DOC: "Each staff core gives one bonus (for example +10% spell damage,
-- +15 max mana or -10% cooldowns), defined in Config/Items"). Amount is the bonus
-- at Uncommon; GearRarityScale scales it by the relic's rarity.
Items.StaffCores = {
	EmberCore = {
		Id = "EmberCore",
		Kind = "StaffCore",
		DisplayName = "Ember Core",
		Stat = "SpellDamage",
		Amount = 0.10, -- DOC: +10% spell damage
		Color = Color3.fromRGB(255, 120, 60),
		Blurb = "spell damage",
	},
	SapphireCore = {
		Id = "SapphireCore",
		Kind = "StaffCore",
		DisplayName = "Sapphire Core",
		Stat = "MaxMana",
		Amount = 15, -- DOC: +15 max mana
		Color = Color3.fromRGB(70, 140, 255),
		Blurb = "max mana",
	},
	QuicksilverCore = {
		Id = "QuicksilverCore",
		Kind = "StaffCore",
		DisplayName = "Quicksilver Core",
		Stat = "Cooldown",
		Amount = 0.10, -- DOC: -10% cooldowns
		Color = Color3.fromRGB(200, 225, 235),
		Blurb = "shorter cooldowns",
	},
} :: { [string]: GearDef }

-- Trinkets (DOC: "a small passive"). All GUESSES.
Items.Trinkets = {
	MendersCharm = {
		Id = "MendersCharm",
		Kind = "Trinket",
		DisplayName = "Mender's Charm",
		Stat = "MaxHealth",
		Amount = 10, -- GUESS: +10 max HP
		Color = Color3.fromRGB(235, 90, 100),
		Blurb = "max health",
	},
	WellspringLocket = {
		Id = "WellspringLocket",
		Kind = "Trinket",
		DisplayName = "Wellspring Locket",
		Stat = "ManaRegen",
		Amount = 0.15, -- GUESS: +15% mana regen
		Color = Color3.fromRGB(90, 200, 255),
		Blurb = "mana regen",
	},
	StriderAnklet = {
		Id = "StriderAnklet",
		Kind = "Trinket",
		DisplayName = "Strider's Anklet",
		Stat = "WalkSpeed",
		Amount = 0.06, -- GUESS: +6% move speed
		Color = Color3.fromRGB(170, 235, 140),
		Blurb = "move speed",
	},
} :: { [string]: GearDef }

-- GUESS: "collecting better staff cores": rarer relics give stronger gear.
Items.GearRarityScale = { Common = 0.5, Uncommon = 1, Rare = 1.5, Legendary = 2 } :: { [string]: number }

-- GUESS: Research Notes from an identified research relic, by rarity.
Items.ResearchNotesByRarity = { Common = 1, Uncommon = 2, Rare = 4, Legendary = 8 } :: { [string]: number }

-- What each LootSpot holds, by room type (design doc: Room types).
-- Room types with no entry (Spawn, Waystone) never get loot spots anyway.
Items.RoomLoot = {
	Corridor = { -- DOC: "rare loot" (the generator gives corridors a loot spot only 15% of the time)
		{ value = "AetherShards", weight = 45 }, -- GUESS weights
		{ value = "ManaPotion", weight = 20 },
		{ value = "HealingDraught", weight = 20 },
		{ value = "Relic", weight = 15 },
	},
	Chamber = { -- DOC: standard fight-and-loot room
		{ value = "Relic", weight = 40 }, -- GUESS weights
		{ value = "AetherShards", weight = 28 },
		{ value = "ManaPotion", weight = 12 },
		{ value = "HealingDraught", weight = 12 },
		{ value = "SpellPage", weight = 6 },
		{ value = "RiftScroll", weight = 2 }, -- DOC: rare
	},
	Library = { -- DOC: Spell Pages
		{ value = "SpellPage", weight = 100 },
	},
	Vault = { -- DOC: 2-3 relics
		{ value = "Relic", weight = 100 },
	},
	Sanctum = { -- DOC: best loot
		{ value = "Relic", weight = 72 }, -- GUESS weights
		{ value = "AetherShards", weight = 10 },
		{ value = "SpellPage", weight = 10 },
		{ value = "RiftScroll", weight = 8 },
	},
} :: { [string]: { Weighted<ItemKind> } }

-- Aether Shards per pile, by ring (GUESS). Weighted toward the Sanctum like everything else.
Items.ShardAmounts = {
	Outer = { min = 2, max = 6 },
	Middle = { min = 4, max = 10 },
	Sanctum = { min = 8, max = 16 },
} :: { [string]: Range }

Items.SpellPageCharges = 3 -- DOC

-- Pickup and bag rules.
Items.Pickup = {
	PromptDistance = 8, -- GUESS: studs; the F prompt shows and works inside this range
	HoldDuration = 0, -- GUESS: instant grab (channels and revives are the hold-F actions)
	DistanceSlack = 4, -- GUESS: extra studs the server forgives for latency
	MinInterval = 0.15, -- GUESS: seconds between pickups/bag actions per player (rate limit)
	DropForward = 3, -- GUESS: studs in front of you a dropped item lands
}

-- DOC: dying loses everything in the bag. LootService empties it on death and
-- fires BagLost; DeathService drops those items as a loot bag beside the body.
Items.ClearBagOnDeath = true

function Items.get(kind: string): ItemDef?
	return (Items.Definitions :: any)[kind]
end

-- A staff core or trinket by id (either table).
function Items.gear(itemId: string): GearDef?
	return Items.StaffCores[itemId] or Items.Trinkets[itemId]
end

-- Sorted ids, so seeded rolls pick the same gear whatever order tables iterate in.
function Items.gearIds(kind: "StaffCore" | "Trinket"): { string }
	local ids: { string } = {}
	for id in (if kind == "StaffCore" then Items.StaffCores else Items.Trinkets) do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

return Items
