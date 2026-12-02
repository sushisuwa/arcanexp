--!strict
-- The milestone 4 "done when": carrying relics changes the tier at the right thresholds.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local Bag = require(ReplicatedStorage.Shared.Loot.Bag)
local Resonance = require(ReplicatedStorage.Shared.Loot.Resonance)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)

local uid = 0
local function relic(rarity: LootTypes.Rarity): LootTypes.BagItem
	uid += 1
	return { Uid = uid, Kind = "Relic", Count = 1, Rarity = rarity }
end

local cases: { Harness.Case } = {
	{
		name = "thresholds: 0-4 Dim, 5-11 Glowing, 12+ Blazing",
		run = function(t)
			local expected = {
				[0] = "Dim", [1] = "Dim", [4] = "Dim",
				[5] = "Glowing", [8] = "Glowing", [11] = "Glowing",
				[12] = "Blazing", [20] = "Blazing", [64] = "Blazing",
			}
			for value, tier in expected do
				t.equal(Resonance.tierFor(value).Id, tier, `Resonance {value}`)
			end
		end,
	},
	{
		name = "next tier and its threshold",
		run = function(t)
			local a = Resonance.nextTier(0)
			local b = Resonance.nextTier(7)
			t.equal(a and a.Id, "Glowing")
			t.equal(a and a.MinResonance, 5)
			t.equal(b and b.Id, "Blazing")
			t.equal(b and b.MinResonance, 12)
			t.equal(Resonance.nextTier(12), nil)
		end,
	},
	{
		name = "picking up relics walks the tiers up, dropping walks them down",
		run = function(t)
			local bag = Bag.new(8)
			local function tier(): string
				return Resonance.tierFor(Bag.resonance(bag)).Id
			end
			t.equal(tier(), "Dim")
			for _ = 1, 4 do
				Bag.add(bag, relic("Common"), nil)
			end
			t.equal(Bag.resonance(bag), 4)
			t.equal(tier(), "Dim", "4 commons")
			Bag.add(bag, relic("Common"), nil)
			t.equal(tier(), "Glowing", "5th common")
			Bag.add(bag, relic("Uncommon"), nil)
			Bag.add(bag, relic("Uncommon"), nil)
			t.equal(Bag.resonance(bag), 9)
			t.equal(tier(), "Glowing")
			Bag.add(bag, relic("Rare"), nil)
			t.equal(Bag.resonance(bag), 13)
			t.equal(tier(), "Blazing", "rare tips it over 12")
			Bag.remove(bag, 8)
			t.equal(tier(), "Glowing", "dropped the rare")
			for slot = 1, 5 do
				Bag.remove(bag, slot)
			end
			t.equal(tier(), "Dim", "only the uncommons left (4)")
		end,
	},
	{
		name = "one Legendary plus one Rare is Blazing on its own",
		run = function(t)
			local bag = Bag.new(8)
			Bag.add(bag, relic("Legendary"), nil)
			t.equal(Resonance.tierFor(Bag.resonance(bag)).Id, "Glowing")
			Bag.add(bag, relic("Rare"), nil)
			t.equal(Resonance.tierFor(Bag.resonance(bag)).Id, "Blazing")
		end,
	},
}

return cases
