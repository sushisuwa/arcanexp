--!strict
--[[
	LootRoller: what's in a loot spot, what rarity a relic is, and what a relic
	really is. Pure functions over a SeededRandom, so the same ruin seed always
	places the same loot and the odds can be unit-tested (tests/loot).

		LootRoller.rollSpot(rng, roomType, ring) -> BagItem (Uid 0; the server assigns one)
		LootRoller.rollRarity(rng, rolls)        -> Rarity, best of `rolls`
		LootRoller.rollIdentity(rng, rarity)     -> RelicIdentity (server-only)
]]

local Shared = script.Parent.Parent
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local SpellsConfig = require(Shared.Config.Spells)
local LootTypes = require(Shared.LootTypes)
local SeededRandom = require(Shared.SeededRandom)

type BagItem = LootTypes.BagItem
type Rarity = LootTypes.Rarity
type ItemKind = LootTypes.ItemKind
type RelicIdentity = LootTypes.RelicIdentity
type RelicIdentityKind = LootTypes.RelicIdentityKind
type SeededRandom = SeededRandom.SeededRandom

local LootRoller = {}

-- Sorted so a seed picks the same page whatever order the dictionary iterates in.
local spellIds: { string } = {}
for id in SpellsConfig.Definitions do
	table.insert(spellIds, id)
end
table.sort(spellIds)

local rarityWeights: { SeededRandom.WeightedEntry<number> } = {}
for i, def in RelicsConfig.Rarities do
	table.insert(rarityWeights, { value = i, weight = def.Weight })
end

-- Rolls rarity `rolls` times and keeps the rarest (design doc: weighted toward the Sanctum).
function LootRoller.rollRarity(rng: SeededRandom, rolls: number?): Rarity
	local best = 1
	for _ = 1, math.max(1, rolls or 1) do
		local index = rng:WeightedPick(rarityWeights) or 1
		best = math.max(best, index)
	end
	return RelicsConfig.Rarities[best].Id
end

function LootRoller.rarityRollsFor(roomType: string, ring: string): number
	return (RelicsConfig.RarityRolls[ring] or 1) + (RelicsConfig.RoomBonusRolls[roomType] or 0)
end

function LootRoller.makeItem(kind: ItemKind, count: number?): BagItem
	return { Uid = 0, Kind = kind, Count = count or 1 }
end

-- One loot spot's contents for a room. Returns nil for room types with no loot table.
function LootRoller.rollSpot(rng: SeededRandom, roomType: string, ring: string): BagItem?
	local tableForRoom = ItemsConfig.RoomLoot[roomType]
	if not tableForRoom then
		return nil
	end
	local kind = rng:WeightedPick(tableForRoom)
	if not kind then
		return nil
	end
	local item = LootRoller.makeItem(kind)
	if kind == "Relic" then
		item.Rarity = LootRoller.rollRarity(rng, LootRoller.rarityRollsFor(roomType, ring))
	elseif kind == "AetherShards" then
		local range = ItemsConfig.ShardAmounts[ring] or ItemsConfig.ShardAmounts.Outer
		item.Count = rng:NextInteger(range.min, range.max)
	elseif kind == "SpellPage" then
		item.SpellId = spellIds[rng:NextInteger(1, #spellIds)]
		item.Charges = ItemsConfig.SpellPageCharges
	end
	return item
end

-- What a relic really is (design doc: Identification). Rolled at pickup.
function LootRoller.rollIdentity(rng: SeededRandom, rarity: Rarity): RelicIdentity
	if rng:Chance(RelicsConfig.CursedChance) then
		local range = RelicsConfig.CursedAetherValue
		return { Kind = "Cursed", Rarity = rarity, AetherValue = rng:NextInteger(range.min, range.max) }
	end
	local weights = RelicsConfig.IdentityWeights[rarity]
	local kind: RelicIdentityKind = (if weights then rng:WeightedPick(weights) else nil) or "Aether"
	local range = RelicsConfig.AetherValue[rarity] or RelicsConfig.AetherValue.Common
	local identity: RelicIdentity = { Kind = kind, Rarity = rarity, AetherValue = rng:NextInteger(range.min, range.max) }
	-- Milestone 8: which staff core or trinket it is (rolled after the rest, so the
	-- earlier rolls in the stream are unchanged).
	if kind == "StaffCore" or kind == "Trinket" then
		local ids = ItemsConfig.gearIds(kind)
		identity.ItemId = ids[rng:NextInteger(1, #ids)]
	end
	return identity
end

return LootRoller
