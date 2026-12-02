--!strict
-- Relic rarity, Resonance tiers, auras and hidden relic identities
-- (design doc: Relic rarity and Resonance, Resonance tiers, Identification).
-- Values from the design doc are marked DOC; everything else is a GUESS to tune.

local LootTypes = require(script.Parent.Parent.LootTypes)

type RarityDef = LootTypes.RarityDef
type TierDef = LootTypes.TierDef
type Rarity = LootTypes.Rarity
type RelicIdentityKind = LootTypes.RelicIdentityKind
type Weighted<T> = LootTypes.Weighted<T>
type Range = LootTypes.Range

local Relics = {}

-- Lowest to highest. Order matters: "best of N rolls" keeps the highest index.
Relics.Rarities = {
	{ Id = "Common", Weight = 60, Resonance = 1, Color = Color3.fromRGB(200, 200, 205) }, -- DOC weight + Resonance
	{ Id = "Uncommon", Weight = 28, Resonance = 2, Color = Color3.fromRGB(90, 210, 110) }, -- DOC
	{ Id = "Rare", Weight = 10, Resonance = 4, Color = Color3.fromRGB(80, 150, 255) }, -- DOC
	{ Id = "Legendary", Weight = 2, Resonance = 8, Color = Color3.fromRGB(255, 170, 40) }, -- DOC
} :: { RarityDef }

-- "Weighted toward the Sanctum": rarity is rolled N times and the best roll kept.
-- Ring keys match RuinTypes.Ring; room keys add extra rolls on top.
Relics.RarityRolls = {
	Outer = 1, -- plain DOC weights
	Middle = 2, -- GUESS
	Sanctum = 3, -- GUESS
} :: { [string]: number }
Relics.RoomBonusRolls = {
	Vault = 1, -- GUESS: vaults are "high-value"
} :: { [string]: number }

-- DOC: Resonance tiers by the sum of carried relics' Resonance.
-- Ascending by MinResonance.
Relics.Tiers = {
	{
		Id = "Dim",
		DisplayName = "Dim",
		MinResonance = 0, -- DOC: 0-4
		Color = Color3.fromRGB(150, 150, 165),
		NoticeRange = 30, -- DOC: enemies notice within 30 studs with line of sight
		NoticeRoomRadius = nil,
		Aura = nil, -- DOC: no effect
		Hint = "Hidden",
	},
	{
		Id = "Glowing",
		DisplayName = "Glowing",
		MinResonance = 5, -- DOC: 5-11
		Color = Color3.fromRGB(190, 150, 255),
		NoticeRange = 60, -- DOC
		NoticeRoomRadius = nil,
		Aura = { -- DOC: faint aura
			HighlightColor = Color3.fromRGB(190, 150, 255),
			FillTransparency = 0.85, -- GUESS
			OutlineTransparency = 0.45, -- GUESS
			ThroughWallsRange = nil,
			ParticleColor = Color3.fromRGB(200, 160, 255),
			ParticleRate = 6, -- GUESS
			ParticleSize = 0.35,
			LightRange = 8,
			LightBrightness = 0.6,
		},
		Hint = "Enemies notice you from 60 studs",
	},
	{
		Id = "Blazing",
		DisplayName = "Blazing",
		MinResonance = 12, -- DOC: 12+
		Color = Color3.fromRGB(255, 170, 60),
		NoticeRange = 60, -- fallback outside the ruin grid; inside it NoticeRoomRadius wins
		NoticeRoomRadius = 1, -- DOC: anywhere in your room and the adjacent rooms
		Aura = { -- DOC: bright, visible through walls to all players within 120 studs
			HighlightColor = Color3.fromRGB(255, 180, 70),
			FillTransparency = 0.55, -- GUESS
			OutlineTransparency = 0,
			ThroughWallsRange = 120, -- DOC
			ParticleColor = Color3.fromRGB(255, 190, 90),
			ParticleRate = 30, -- GUESS
			ParticleSize = 0.6,
			LightRange = 16,
			LightBrightness = 2,
		},
		Hint = "Seen through walls within 120 studs",
	},
} :: { TierDef }

-- Hidden identity, rolled on the server at pickup (DOC). The Identify Altar
-- (milestone 8) reveals it; these weights are all GUESSES.
Relics.CursedChance = 0.06 -- DOC: "a small chance" of a Cursed relic
Relics.IdentityWeights = {
	Common = {
		{ value = "Aether", weight = 70 },
		{ value = "Research", weight = 20 },
		{ value = "Trinket", weight = 10 },
	},
	Uncommon = {
		{ value = "Aether", weight = 45 },
		{ value = "Research", weight = 25 },
		{ value = "Trinket", weight = 20 },
		{ value = "StaffCore", weight = 10 },
	},
	Rare = {
		{ value = "Aether", weight = 25 },
		{ value = "Research", weight = 25 },
		{ value = "Trinket", weight = 25 },
		{ value = "StaffCore", weight = 25 },
	},
	Legendary = {
		{ value = "Research", weight = 30 },
		{ value = "Trinket", weight = 30 },
		{ value = "StaffCore", weight = 40 },
	},
} :: { [string]: { Weighted<RelicIdentityKind> } }
Relics.AetherValue = { -- GUESS
	Common = { min = 4, max = 10 },
	Uncommon = { min = 12, max = 30 },
	Rare = { min = 35, max = 80 },
	Legendary = { min = 120, max = 250 },
} :: { [string]: Range }
Relics.CursedAetherValue = { min = 1, max = 3 } :: Range
Relics.IdentifyCost = { Common = 5, Uncommon = 15, Rare = 40, Legendary = 100 } :: { [string]: number } -- DOC (milestone 8)

function Relics.rarity(id: string): RarityDef?
	for _, def in Relics.Rarities do
		if def.Id == id then
			return def
		end
	end
	return nil
end

function Relics.tier(id: string): TierDef?
	for _, def in Relics.Tiers do
		if def.Id == id then
			return def
		end
	end
	return nil
end

return Relics
