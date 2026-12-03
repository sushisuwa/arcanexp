--!strict
-- Saved progress and the Tower stations (design doc: Tower hub and progression,
-- Death and risk). The milestone's "done when" is checked by the save round trip
-- and the death split cases.
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local StashRules = require(ReplicatedStorage.Shared.Tower.StashRules)
local TowerConfig = require(ReplicatedStorage.Shared.Config.Tower)
local RelicsConfig = require(ReplicatedStorage.Shared.Config.Relics)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)
local TowerTypes = require(ReplicatedStorage.Shared.TowerTypes)

type BagItem = LootTypes.BagItem
type ProfileData = TowerTypes.ProfileData

local function relicIdentity(kind: LootTypes.RelicIdentityKind, value: number, itemId: string?): (BagItem) -> LootTypes.RelicIdentity
	return function(item: BagItem)
		return { Kind = kind, Rarity = item.Rarity or "Common", AetherValue = value, ItemId = itemId }
	end
end

local function item(uid: number, kind: LootTypes.ItemKind, extra: { [string]: any }?): BagItem
	local i: any = { Uid = uid, Kind = kind, Count = 1 }
	for k, v in extra or {} do
		i[k] = v
	end
	return i
end

-- What a DataStore round trip does to the data: JSON out and back in.
local function roundTrip(data: ProfileData): ProfileData
	local copy = HttpService:JSONDecode(HttpService:JSONEncode(data)) :: ProfileData
	StashRules.reconcile(copy)
	return copy
end

local function countKind(data: ProfileData, kind: string): number
	local n = 0
	for _, entry in data.Stash do
		if entry.Kind == kind then
			n += entry.Count
		end
	end
	return n
end

local cases: { Harness.Case } = {
	{
		name = "the doc's numbers are in the config",
		run = function(t)
			t.equal(TowerConfig.StashSlots, 40, "40-slot stash")
			t.equal(RelicsConfig.IdentifyCost.Common, 5)
			t.equal(RelicsConfig.IdentifyCost.Uncommon, 15)
			t.equal(RelicsConfig.IdentifyCost.Rare, 40)
			t.equal(RelicsConfig.IdentifyCost.Legendary, 100)
			t.equal(#TowerConfig.StarterSpells, 4, "every new wizard knows all four")
			t.equal(TowerConfig.ApprenticeKit[1].Kind, "ManaPotion", "kit: 1 Mana Potion")
			t.equal(TowerConfig.ApprenticeKit[1].Count, 1)
		end,
	},
	{
		name = "a new profile knows the 4 starter spells and has them equipped",
		run = function(t)
			local data = StashRules.newProfile()
			t.equal(#data.KnownSpells, 4)
			t.equal(#data.Spells, 4)
			t.equal(#data.Stash, 0)
			t.equal(data.Aether, 0)
		end,
	},
	{
		name = "extracted items survive a save and load (done when)",
		run = function(t)
			local data = StashRules.newProfile()
			local bag = {
				item(1, "Relic", { Rarity = "Rare" }),
				item(2, "AetherShards", { Count = 30 }),
				item(3, "ManaPotion", { Count = 2 }),
				item(4, "SpellPage", { SpellId = "Fireball", Charges = 2 }),
			}
			local summary = StashRules.commitExtracted(data, bag, relicIdentity("StaffCore", 50, "EmberCore"))
			t.equal(summary.Aether, 30, "shards become Aether")
			t.equal(#data.Stash, 3, "relic, potions and page in the stash")
			local loaded = roundTrip(data)
			t.equal(loaded.Aether, 30)
			t.equal(#loaded.Stash, 3)
			t.equal(countKind(loaded, "ManaPotion"), 2)
			local relic = loaded.Stash[1]
			t.equal(relic.Kind, "Relic")
			t.equal(relic.Rarity, "Rare")
			t.expect(relic.Identity ~= nil and relic.Identity.Kind == "StaffCore", "the hidden identity is saved")
			t.equal(loaded.Stash[3].Charges, 2, "a page keeps its charges")
		end,
	},
	{
		name = "the client view never contains a relic's identity",
		run = function(t)
			local data = StashRules.newProfile()
			StashRules.commitExtracted(data, { item(1, "Relic", { Rarity = "Legendary" }) }, relicIdentity("Trinket", 10, "MendersCharm"))
			local view = StashRules.view(data, false)
			local encoded = HttpService:JSONEncode(view)
			t.expect(not string.find(encoded, "Identity"), "no Identity field")
			t.expect(not string.find(encoded, "MendersCharm"), "no hidden item id")
		end,
	},
	{
		name = "stacks merge in the stash; the stash can overflow on extraction",
		run = function(t)
			local data = StashRules.newProfile()
			StashRules.commitExtracted(data, { item(1, "ManaPotion", { Count = 2 }) }, relicIdentity("Aether", 1))
			StashRules.commitExtracted(data, { item(2, "ManaPotion", { Count = 2 }) }, relicIdentity("Aether", 1))
			t.equal(#data.Stash, 2, "3 + 1 (max stack 3)")
			t.equal(countKind(data, "ManaPotion"), 4)
			local many: { BagItem } = {}
			for i = 1, 45 do
				table.insert(many, item(10 + i, "Relic", { Rarity = "Common" }))
			end
			local summary = StashRules.commitExtracted(data, many, relicIdentity("Aether", 5))
			t.equal(#data.Stash, 47, "extracted loot is never destroyed")
			t.equal(summary.Over, 7)
		end,
	},
	{
		name = "identifying costs Aether by rarity and reveals what it is",
		run = function(t)
			local data = StashRules.newProfile()
			StashRules.commitExtracted(data, { item(1, "Relic", { Rarity = "Rare" }) }, relicIdentity("StaffCore", 50, "SapphireCore"))
			local id = data.Stash[1].Id
			local ok, message = StashRules.identify(data, id)
			t.expect(not ok, "can't afford it")
			t.expect(string.find(message, "40") ~= nil, "says the cost")
			data.Aether = 45
			local ok2, _, result = StashRules.identify(data, id)
			t.expect(ok2, "identified")
			t.equal(data.Aether, 5, "paid 40")
			t.equal(data.Stash[1].Kind, "StaffCore")
			t.equal(data.Stash[1].ItemId, "SapphireCore")
			t.equal(data.Stash[1].Identity, nil, "identity cleared once revealed")
			t.expect(result ~= nil and result.Item ~= nil and result.Item.Kind == "StaffCore")
		end,
	},
	{
		name = "Aether and cursed relics sell; research relics become notes",
		run = function(t)
			local data = StashRules.newProfile()
			data.Aether = 100
			StashRules.commitExtracted(data, { item(1, "Relic", { Rarity = "Common" }) }, relicIdentity("Aether", 9))
			StashRules.commitExtracted(data, { item(2, "Relic", { Rarity = "Common" }) }, relicIdentity("Cursed", 2))
			StashRules.commitExtracted(data, { item(3, "Relic", { Rarity = "Rare" }) }, relicIdentity("Research", 30))
			StashRules.identify(data, data.Stash[1].Id) -- Aether: -5 +9
			t.equal(data.Aether, 104)
			StashRules.identify(data, data.Stash[1].Id) -- Cursed: -5 +2
			t.equal(data.Aether, 101)
			StashRules.identify(data, data.Stash[1].Id) -- Research: -40
			t.equal(data.Aether, 61)
			t.equal(#data.Stash, 1)
			t.equal(data.Stash[1].Kind, "ResearchNotes")
			t.equal(data.Stash[1].Count, 4, "Rare research = 4 notes")
		end,
	},
	{
		name = "the Research Desk teaches from a page plus Aether, or from notes",
		run = function(t)
			local data = StashRules.newProfile()
			table.remove(data.KnownSpells, table.find(data.KnownSpells, "Blink"))
			data.Spells[table.find(data.Spells, "Blink") :: number] = ""
			StashRules.commitExtracted(data, { item(1, "SpellPage", { SpellId = "Blink", Charges = 3 }) }, relicIdentity("Aether", 1))
			local ok = StashRules.studyPage(data, data.Stash[1].Id)
			t.expect(not ok, "needs Aether")
			data.Aether = TowerConfig.Research.PageAetherCost
			local ok2 = StashRules.studyPage(data, data.Stash[1].Id)
			t.expect(ok2, "learned")
			t.expect(table.find(data.KnownSpells, "Blink") ~= nil, "Blink known")
			t.expect(table.find(data.Spells, "Blink") ~= nil, "and slotted into the empty slot")
			t.equal(#data.Stash, 0, "the page is used up")
			t.equal(data.Aether, 0)
			local again = StashRules.research(data, "Blink")
			t.expect(not again, "already known")

			table.remove(data.KnownSpells, table.find(data.KnownSpells, "Ward"))
			table.insert(data.Stash, { Id = 99, Kind = "ResearchNotes", Count = TowerConfig.Research.NotesCost + 1 })
			local ok3 = StashRules.research(data, "Ward")
			t.expect(ok3, "learned from notes")
			t.equal(countKind(data, "ResearchNotes"), 1, "notes spent")
		end,
	},
	{
		name = "the wardrobe cycles spells without repeats",
		run = function(t)
			local data = StashRules.newProfile()
			local before = table.clone(data.Spells)
			local ok = StashRules.cycleSpell(data, 1)
			t.expect(ok)
			local seen: { [string]: boolean } = {}
			for _, id in data.Spells do
				t.expect(not seen[id], "no repeats")
				seen[id] = true
			end
			t.expect(data.Spells[1] ~= before[1], "slot 1 changed")
		end,
	},
	{
		name = "equip, soulbind, unequip",
		run = function(t)
			local data = StashRules.newProfile()
			table.insert(data.Stash, { Id = 1, Kind = "StaffCore", Count = 1, Rarity = "Rare", ItemId = "EmberCore" })
			table.insert(data.Stash, { Id = 2, Kind = "Trinket", Count = 1, Rarity = "Uncommon", ItemId = "MendersCharm" })
			t.expect((StashRules.equip(data, 1)), "core")
			t.expect((StashRules.equip(data, 2)), "trinket")
			t.equal(#data.Stash, 0)
			t.expect(not (StashRules.soulbind(data, "Nope")), "bad slot")
			t.expect((StashRules.soulbind(data, "Trinket")))
			t.equal(data.Soulbound, "Trinket")
			t.expect((StashRules.unequip(data, "Trinket")))
			t.equal(data.Soulbound, "", "unequipping clears the binding")
			t.equal(#data.Stash, 1)
		end,
	},
	{
		name = "dying loses everything carried except the soulbound item (done when)",
		run = function(t)
			local data = StashRules.newProfile()
			data.Core = { Id = 1, Kind = "StaffCore", Count = 1, Rarity = "Rare", ItemId = "EmberCore" }
			data.Trinket = { Id = 2, Kind = "Trinket", Count = 1, Rarity = "Rare", ItemId = "MendersCharm" }
			data.Soulbound = "Trinket"
			table.insert(data.Pack, { Id = 3, Kind = "ManaPotion", Count = 2 })
			table.insert(data.Stash, { Id = 4, Kind = "HealingDraught", Count = 1 })
			data.Aether = 77
			local kit = StashRules.takeForRaid(data)
			t.equal(#kit.Gear, 2)
			t.equal(#kit.Pack, 1)
			t.expect(not kit.Kit)
			-- What the profile holds during the raid (a crash or leave = death): no core, no pack.
			t.equal(data.Core, nil, "the core is at risk, out of the profile")
			t.expect(data.Trinket ~= nil, "the soulbound trinket never leaves")
			t.equal(#data.Pack, 0)
			-- The death split over bag + gear (DeathRules, as DeathService does it).
			local carried = {
				item(10, "ManaPotion", { Count = 2 }),
				item(11, "Relic", { Rarity = "Legendary" }),
				item(12, "StaffCore", { Rarity = "Rare", ItemId = "EmberCore" }),
				item(13, "Trinket", { Rarity = "Rare", ItemId = "MendersCharm" }),
			}
			local kept, dropped = DeathRules.splitOnDeath(carried, 13)
			t.equal(#kept, 1)
			t.equal(kept[1].Kind, "Trinket")
			t.equal(#dropped, 3, "bag and core drop")
			-- Kept: stash, Aether, known spells.
			local loaded = roundTrip(data)
			t.equal(#loaded.Stash, 1, "stash untouched")
			t.equal(loaded.Aether, 77, "Aether untouched")
			t.equal(#loaded.KnownSpells, 4, "spells untouched")
			t.expect(loaded.Trinket ~= nil and loaded.Trinket.ItemId == "MendersCharm", "soulbound kept")
			t.equal(loaded.Core, nil, "core lost")
		end,
	},
	{
		name = "extracting brings the gear back",
		run = function(t)
			local data = StashRules.newProfile()
			data.Core = { Id = 1, Kind = "StaffCore", Count = 1, Rarity = "Rare", ItemId = "EmberCore" }
			local kit = StashRules.takeForRaid(data)
			t.equal(data.Core, nil)
			StashRules.returnGear(data, kit.Gear)
			t.expect(data.Core ~= nil and data.Core.ItemId == "EmberCore")
		end,
	},
	{
		name = "nothing taken in = the Apprentice Kit; the pack holds 4 consumable stacks",
		run = function(t)
			local data = StashRules.newProfile()
			t.expect(StashRules.takeForRaid(data).Kit, "empty loadout gets the kit")
			for i = 1, 5 do
				table.insert(data.Stash, { Id = i, Kind = "HealingDraught", Count = 1 })
			end
			table.insert(data.Stash, { Id = 9, Kind = "Relic", Count = 1, Rarity = "Common" })
			for i = 1, 4 do
				t.expect((StashRules.pack(data, i)))
			end
			t.expect(not (StashRules.pack(data, 5)), "pack full")
			t.expect(not (StashRules.pack(data, 9)), "relics don't go in")
			t.expect((StashRules.unpack(data, 2)))
			t.equal(#data.Pack, 3)
			t.expect(not StashRules.takeForRaid(data).Kit, "a packed draught means no kit")
		end,
	},
	{
		name = "reconcile repairs old or broken saves",
		run = function(t)
			local broken: any = { Aether = 5, KnownSpells = { "NotASpell" }, Spells = { "Fireball", "Fireball" }, Stash = { { Id = 40, Kind = "ManaPotion", Count = 1 } } }
			StashRules.reconcile(broken)
			t.equal(#broken.KnownSpells, 4, "starter spells restored, bad id dropped")
			t.equal(#broken.Spells, 4)
			local seen: { [string]: boolean } = {}
			for _, id in broken.Spells do
				t.expect(not seen[id], "no repeats")
				seen[id] = true
			end
			t.equal(broken.NextItemId, 41, "ids stay unique")
			t.equal(broken.Aether, 5)
		end,
	},
}

return cases
