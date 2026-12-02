--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local Bag = require(ReplicatedStorage.Shared.Loot.Bag)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)

type BagItem = LootTypes.BagItem

local uid = 100
local function makeUid(): number
	uid += 1
	return uid
end

local function relic(rarity: LootTypes.Rarity): BagItem
	return { Uid = makeUid(), Kind = "Relic", Count = 1, Rarity = rarity }
end

local function shards(n: number): BagItem
	return { Uid = makeUid(), Kind = "AetherShards", Count = n }
end

local cases: { Harness.Case } = {
	{
		name = "a new bag has 8 empty slots",
		run = function(t)
			local bag = Bag.new()
			t.equal(Bag.size(bag), 8)
			t.equal(Bag.usedSlots(bag), 0)
			t.equal(Bag.resonance(bag), 0)
		end,
	},
	{
		name = "relics never stack and the 9th doesn't fit",
		run = function(t)
			local bag = Bag.new(8)
			for i = 1, 8 do
				t.equal(Bag.add(bag, relic("Common"), makeUid), 1, `relic {i}`)
			end
			t.equal(Bag.usedSlots(bag), 8)
			t.equal(Bag.add(bag, relic("Common"), makeUid), 0, "bag full")
			t.equal(Bag.resonance(bag), 8)
		end,
	},
	{
		name = "shards stack up to 50 and spill into a new slot",
		run = function(t)
			local bag = Bag.new(8)
			t.equal(Bag.add(bag, shards(30), makeUid), 30)
			t.equal(Bag.add(bag, shards(30), makeUid), 30)
			t.equal(Bag.usedSlots(bag), 2)
			local first = Bag.get(bag, 1)
			local second = Bag.get(bag, 2)
			t.equal(first and first.Count, 50)
			t.equal(second and second.Count, 10)
			t.expect(first and second and first.Uid ~= second.Uid, "split stacks get their own Uid")
		end,
	},
	{
		name = "potions stack to 3; a full bag takes only what fits",
		run = function(t)
			local bag = Bag.new(2)
			t.equal(Bag.add(bag, { Uid = makeUid(), Kind = "ManaPotion", Count = 2 }, makeUid), 2)
			t.equal(Bag.add(bag, relic("Rare"), makeUid), 1)
			t.equal(Bag.add(bag, { Uid = makeUid(), Kind = "ManaPotion", Count = 3 }, makeUid), 1, "tops up to 3")
			t.equal(Bag.add(bag, shards(5), makeUid), 0, "no slot left")
		end,
	},
	{
		name = "different spell pages don't merge",
		run = function(t)
			local bag = Bag.new(8)
			Bag.add(bag, { Uid = makeUid(), Kind = "SpellPage", Count = 1, SpellId = "Fireball", Charges = 3 }, makeUid)
			Bag.add(bag, { Uid = makeUid(), Kind = "SpellPage", Count = 1, SpellId = "Blink", Charges = 3 }, makeUid)
			t.equal(Bag.usedSlots(bag), 2)
		end,
	},
	{
		name = "remove takes part of a stack or the whole slot",
		run = function(t)
			local bag = Bag.new(8)
			Bag.add(bag, { Uid = makeUid(), Kind = "HealingDraught", Count = 3 }, makeUid)
			local one = Bag.remove(bag, 1, 1)
			t.equal(one and one.Count, 1)
			local rest = Bag.remove(bag, 1)
			t.equal(rest and rest.Count, 2)
			t.equal(Bag.get(bag, 1), nil)
			t.equal(Bag.remove(bag, 1), nil)
		end,
	},
	{
		name = "Resonance sums carried relics by rarity (1/2/4/8)",
		run = function(t)
			local bag = Bag.new(8)
			Bag.add(bag, relic("Common"), makeUid)
			Bag.add(bag, relic("Uncommon"), makeUid)
			Bag.add(bag, relic("Rare"), makeUid)
			Bag.add(bag, relic("Legendary"), makeUid)
			Bag.add(bag, shards(40), makeUid)
			t.equal(Bag.resonance(bag), 15)
			Bag.remove(bag, 4) -- the Legendary
			t.equal(Bag.resonance(bag), 7)
		end,
	},
	{
		name = "snapshot is a copy",
		run = function(t)
			local bag = Bag.new(8)
			Bag.add(bag, shards(5), makeUid)
			local snap = Bag.snapshot(bag)
			local first = snap[1]
			t.expect(first, "slot 1 copied")
			if first then
				first.Count = 99
			end
			local live = Bag.get(bag, 1)
			t.equal(live and live.Count, 5)
			t.equal(snap[2], false)
		end,
	},
	{
		name = "clear empties the bag and returns everything",
		run = function(t)
			local bag = Bag.new(8)
			Bag.add(bag, relic("Rare"), makeUid)
			Bag.add(bag, shards(3), makeUid)
			local items = Bag.clear(bag)
			t.equal(#items, 2)
			t.equal(Bag.usedSlots(bag), 0)
			t.equal(Bag.resonance(bag), 0)
		end,
	},
}

return cases
