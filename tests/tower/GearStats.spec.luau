--!strict
-- Staff cores and trinkets (design doc: "+10% spell damage, +15 max mana or -10% cooldowns").
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local GearStats = require(ReplicatedStorage.Shared.Tower.GearStats)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)

local function gear(kind: LootTypes.ItemKind, itemId: string, rarity: LootTypes.Rarity): LootTypes.BagItem
	return { Uid = 1, Kind = kind, Count = 1, ItemId = itemId, Rarity = rarity }
end

local cases: { Harness.Case } = {
	{
		name = "the doc's three example cores at Uncommon",
		run = function(t)
			t.equal(GearStats.bonusText(gear("StaffCore", "EmberCore", "Uncommon")), "+10% spell damage")
			t.equal(GearStats.bonusText(gear("StaffCore", "SapphireCore", "Uncommon")), "+15 max mana")
			t.equal(GearStats.bonusText(gear("StaffCore", "QuicksilverCore", "Uncommon")), "-10% cooldowns")
		end,
	},
	{
		name = "rarer gear is stronger",
		run = function(t)
			t.equal(GearStats.amount(gear("StaffCore", "EmberCore", "Rare")), 0.15)
			t.equal(GearStats.amount(gear("StaffCore", "EmberCore", "Legendary")), 0.2)
			t.equal(GearStats.amount(gear("StaffCore", "SapphireCore", "Common")), 8)
		end,
	},
	{
		name = "a core and a trinket add up",
		run = function(t)
			local mods = GearStats.compute({
				gear("StaffCore", "EmberCore", "Rare"),
				gear("Trinket", "MendersCharm", "Uncommon"),
			})
			t.expect(math.abs(mods.SpellDamage - 1.15) < 1e-9, "+15% spell damage")
			t.equal(mods.MaxHealthBonus, 10)
			t.equal(mods.CooldownMult, 1)
			t.equal(mods.WalkSpeedMult, 1)
		end,
	},
	{
		name = "no gear changes nothing",
		run = function(t)
			local mods = GearStats.compute({})
			t.equal(mods.SpellDamage, 1)
			t.equal(mods.MaxManaBonus, 0)
			t.equal(mods.CooldownMult, 1)
			t.equal(mods.ManaRegenMult, 1)
		end,
	},
	{
		name = "every identity roll for gear names a real core or trinket",
		run = function(t)
			for _, id in ItemsConfig.gearIds("StaffCore") do
				t.expect(ItemsConfig.StaffCores[id] ~= nil, id)
			end
			t.equal(#ItemsConfig.gearIds("Trinket"), 3)
		end,
	},
}

return cases
