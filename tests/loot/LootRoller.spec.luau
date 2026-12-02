--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local LootRoller = require(ReplicatedStorage.Shared.Loot.LootRoller)
local SeededRandom = require(ReplicatedStorage.Shared.SeededRandom)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items)

local ROLLS = 20000

local cases: { Harness.Case } = {
	{
		name = "single rarity rolls match the doc's 60/28/10/2 weights",
		run = function(t)
			local rng = SeededRandom.new(7)
			local counts: { [string]: number } = { Common = 0, Uncommon = 0, Rare = 0, Legendary = 0 }
			for _ = 1, ROLLS do
				local r = LootRoller.rollRarity(rng, 1)
				counts[r] += 1
			end
			local expected = { Common = 0.60, Uncommon = 0.28, Rare = 0.10, Legendary = 0.02 }
			for rarity, p in expected do
				local got = counts[rarity] / ROLLS
				t.expect(math.abs(got - p) < 0.015, `{rarity}: expected ~{p}, got {got}`)
			end
		end,
	},
	{
		name = "rarity is weighted toward the Sanctum",
		run = function(t)
			local function rareShare(ring: string): number
				local rng = SeededRandom.new(11)
				local rare = 0
				for _ = 1, ROLLS do
					local r = LootRoller.rollRarity(rng, LootRoller.rarityRollsFor("Chamber", ring))
					if r == "Rare" or r == "Legendary" then
						rare += 1
					end
				end
				return rare / ROLLS
			end
			local outer, middle, sanctum = rareShare("Outer"), rareShare("Middle"), rareShare("Sanctum")
			t.expect(outer < middle and middle < sanctum, `outer {outer} < middle {middle} < sanctum {sanctum}`)
		end,
	},
	{
		name = "room types roll only what their loot table allows",
		run = function(t)
			local rng = SeededRandom.new(3)
			for roomType, entries in ItemsConfig.RoomLoot do
				local allowed: { [string]: boolean } = {}
				for _, entry in entries do
					allowed[entry.value] = true
				end
				for _ = 1, 500 do
					local item = LootRoller.rollSpot(rng, roomType, "Middle")
					t.expect(item and allowed[item.Kind], `{roomType} rolled {item and item.Kind}`)
				end
			end
			t.equal(LootRoller.rollSpot(rng, "Spawn", "Outer"), nil, "spawn rooms have no loot")
			t.equal(LootRoller.rollSpot(rng, "Waystone", "Outer"), nil, "waystone rooms have no loot")
		end,
	},
	{
		name = "Vaults hold relics and Libraries hold spell pages with 3 charges",
		run = function(t)
			local rng = SeededRandom.new(5)
			for _ = 1, 200 do
				local vault = LootRoller.rollSpot(rng, "Vault", "Outer")
				t.equal(vault and vault.Kind, "Relic")
				t.expect(vault and vault.Rarity, "relic has a rarity")
				local page = LootRoller.rollSpot(rng, "Library", "Outer")
				t.equal(page and page.Kind, "SpellPage")
				t.expect(page and page.SpellId, "page has a spell")
				t.equal(page and page.Charges, 3)
			end
		end,
	},
	{
		name = "the same seed places the same loot",
		run = function(t)
			local a, b = SeededRandom.new(424242), SeededRandom.new(424242)
			for _ = 1, 200 do
				local x = LootRoller.rollSpot(a, "Chamber", "Middle")
				local y = LootRoller.rollSpot(b, "Chamber", "Middle")
				t.expect(x and y, "both rolled")
				if x and y then
					t.equal(x.Kind, y.Kind)
					t.equal(x.Count, y.Count)
					t.equal(x.Rarity, y.Rarity)
					t.equal(x.SpellId, y.SpellId)
				end
			end
		end,
	},
	{
		name = "identities: valid kinds, some cursed, values in range",
		run = function(t)
			local rng = SeededRandom.new(9)
			local cursed = 0
			for _ = 1, 5000 do
				local id = LootRoller.rollIdentity(rng, "Rare")
				t.expect(id.AetherValue > 0, "has value")
				if id.Kind == "Cursed" then
					cursed += 1
				end
			end
			t.expect(cursed > 150 and cursed < 450, `~6% cursed, got {cursed}`)
		end,
	},
}

return cases
