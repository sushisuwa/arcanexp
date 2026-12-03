--!strict
--[[
	StashRules: saved progress as pure data (design doc: Tower hub and progression,
	Death and risk). No Instances and no remotes, so every rule is unit-tested
	(tests/tower/StashRules.spec). PlayerData owns the real profiles; TowerService
	calls these and then saves.

	Every mutating rule returns (ok, message): message is a one-line toast either way.

		StashRules.newProfile() / reconcile(data)
		StashRules.toView(entry) -> BagItem              -- what a client may see (no identity)
		StashRules.addEntry(list, entry, capacity?) -> boolean
		StashRules.commitExtracted(data, items, identityFor) -> summary
		StashRules.identifyCost(entry) -> number?
		StashRules.identify(data, id) -> (ok, message, result?)
		StashRules.studyPage(data, id) / research(data, spellId) / learnable(data)
		StashRules.equip(data, id) / unequip(data, slot) / soulbind(data, slot)
		StashRules.pack(data, id) / unpack(data, id) / cycleSpell(data, slot) / discard(data, id)
		StashRules.takeForRaid(data) -> RaidKit           -- what goes into the ruin
		StashRules.returnGear(data, gear)                 -- after an extraction
]]

local Shared = script.Parent.Parent
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local SpellsConfig = require(Shared.Config.Spells)
local TowerConfig = require(Shared.Config.Tower)
local LootTypes = require(Shared.LootTypes)
local TowerTypes = require(Shared.TowerTypes)
local ItemInfo = require(script.Parent.ItemInfo)

type BagItem = LootTypes.BagItem
type RelicIdentity = LootTypes.RelicIdentity
type StashEntry = TowerTypes.StashEntry
type ProfileData = TowerTypes.ProfileData
type GearSlot = TowerTypes.GearSlot

export type CommitSummary = {
	Stacks: number, -- stash entries added or topped up
	Aether: number, -- from Aether Shards
	Over: number, -- how far past StashSlots the stash now is (0 = fits)
}

export type IdentifyResult = {
	Relic: BagItem,
	IdentityKind: LootTypes.RelicIdentityKind,
	Aether: number, -- Aether gained (Aether and Cursed relics), 0 otherwise
	Cost: number,
	Item: BagItem?, -- what it became (a core, a trinket, notes); nil when it was sold
}

export type RaidGearEntry = { Slot: GearSlot, Entry: StashEntry, Soulbound: boolean }
export type RaidKit = {
	Gear: { RaidGearEntry }, -- equipped core and trinket (the soulbound one stays saved)
	Pack: { StashEntry }, -- consumables going into the bag
	Kit: boolean, -- true = the Apprentice Kit (nothing else was taken)
}

local StashRules = {}

local function maxStack(kind: string): number
	local def = ItemsConfig.get(kind)
	return if def then def.MaxStack else 1
end

local function copyEntry(entry: StashEntry): StashEntry
	return {
		Id = entry.Id,
		Kind = entry.Kind,
		Count = entry.Count,
		Rarity = entry.Rarity,
		SpellId = entry.SpellId,
		Charges = entry.Charges,
		ItemId = entry.ItemId,
		Identity = entry.Identity,
	}
end

local function canMerge(a: StashEntry, b: StashEntry): boolean
	return a.Kind == b.Kind
		and maxStack(a.Kind) > 1
		and a.Rarity == b.Rarity
		and a.SpellId == b.SpellId
		and a.Charges == b.Charges
		and a.ItemId == b.ItemId
		and a.Identity == nil
		and b.Identity == nil
end

-- Profiles ------------------------------------------------------------------------------

function StashRules.newProfile(): ProfileData
	return {
		Version = TowerConfig.Data.Version,
		Aether = 0,
		KnownSpells = table.clone(TowerConfig.StarterSpells),
		Spells = table.clone(SpellsConfig.DefaultLoadout),
		Stash = {},
		Pack = {},
		Core = nil,
		Trinket = nil,
		Soulbound = "",
		NextItemId = 1,
		Stats = { Raids = 0, Extractions = 0, Deaths = 0, Identified = 0 },
	}
end

-- Repairs anything missing or invalid (old saves, removed spells), in place.
function StashRules.reconcile(data: ProfileData)
	local fresh = StashRules.newProfile()
	for key, value in fresh :: any do
		if (data :: any)[key] == nil and key ~= "Core" and key ~= "Trinket" then
			(data :: any)[key] = value
		end
	end
	for key, value in fresh.Stats :: any do
		if (data.Stats :: any)[key] == nil then
			(data.Stats :: any)[key] = value
		end
	end
	-- Starter spells are always known; unknown ids (a removed spell) are dropped.
	local known: { string } = {}
	for _, id in TowerConfig.StarterSpells do
		table.insert(known, id)
	end
	for _, id in data.KnownSpells do
		if SpellsConfig.get(id) and not table.find(known, id) then
			table.insert(known, id)
		end
	end
	data.KnownSpells = known
	-- Four slots of known spells, no repeats.
	local spells: { string } = {}
	for i = 1, SpellsConfig.SlotCount do
		local id = data.Spells[i]
		if id and table.find(known, id) and not table.find(spells, id) then
			spells[i] = id
		else
			spells[i] = ""
		end
	end
	for i = 1, SpellsConfig.SlotCount do
		if spells[i] == "" then
			for _, id in known do
				if not table.find(spells, id) then
					spells[i] = id
					break
				end
			end
		end
	end
	data.Spells = spells
	if data.Soulbound ~= "Core" and data.Soulbound ~= "Trinket" then
		data.Soulbound = ""
	end
	-- Ids must stay unique.
	local highest = 0
	local function see(entry: StashEntry?)
		if entry then
			highest = math.max(highest, entry.Id)
		end
	end
	for _, entry in data.Stash do
		see(entry)
	end
	for _, entry in data.Pack do
		see(entry)
	end
	see(data.Core)
	see(data.Trinket)
	data.NextItemId = math.max(data.NextItemId, highest + 1)
	data.Version = TowerConfig.Data.Version
end

local function nextId(data: ProfileData): number
	local id = data.NextItemId
	data.NextItemId += 1
	return id
end

-- Views ------------------------------------------------------------------------------------

function StashRules.toView(entry: StashEntry): BagItem
	return {
		Uid = entry.Id,
		Kind = entry.Kind,
		Count = entry.Count,
		Rarity = entry.Rarity,
		SpellId = entry.SpellId,
		Charges = entry.Charges,
		ItemId = entry.ItemId,
	}
end

function StashRules.find(list: { StashEntry }, id: number): (number?, StashEntry?)
	for i, entry in list do
		if entry.Id == id then
			return i, entry
		end
	end
	return nil, nil
end

function StashRules.isFull(data: ProfileData): boolean
	return #data.Stash >= TowerConfig.StashSlots
end

-- Adds an entry, topping up matching stacks first. With a capacity, refuses to
-- open a new slot past it (returns false and adds nothing new). The entry may be
-- changed (its Count drops as it merges).
function StashRules.addEntry(list: { StashEntry }, entry: StashEntry, capacity: number?): boolean
	local cap = maxStack(entry.Kind)
	for _, existing in list do
		if entry.Count <= 0 then
			break
		end
		if canMerge(existing, entry) and existing.Count < cap then
			local moved = math.min(cap - existing.Count, entry.Count)
			existing.Count += moved
			entry.Count -= moved
		end
	end
	if entry.Count <= 0 then
		return true
	end
	if capacity and #list >= capacity then
		return false
	end
	table.insert(list, entry)
	return true
end

-- Extraction ---------------------------------------------------------------------------------

-- Commits a raid bag to the stash (DOC: "Only items carried at the moment of
-- extraction move to your stash"). Aether Shards become Aether. `identityFor`
-- returns a relic's hidden identity (rolled at pickup).
function StashRules.commitExtracted(data: ProfileData, items: { BagItem }, identityFor: (BagItem) -> RelicIdentity): CommitSummary
	local summary: CommitSummary = { Stacks = 0, Aether = 0, Over = 0 }
	for _, item in items do
		if item.Count <= 0 then
			continue
		end
		if item.Kind == "AetherShards" then
			local value = item.Count * TowerConfig.ShardValue
			data.Aether += value
			summary.Aether += value
			continue
		end
		local entry: StashEntry = {
			Id = nextId(data),
			Kind = item.Kind,
			Count = item.Count,
			Rarity = item.Rarity,
			SpellId = item.SpellId,
			Charges = item.Charges,
			ItemId = item.ItemId,
			Identity = if item.Kind == "Relic" then identityFor(item) else nil,
		}
		local capacity = if TowerConfig.AllowOverflowOnExtract then nil else TowerConfig.StashSlots
		if StashRules.addEntry(data.Stash, entry, capacity) then
			summary.Stacks += 1
		end
	end
	summary.Over = math.max(0, #data.Stash - TowerConfig.StashSlots)
	return summary
end

-- Identify Altar ------------------------------------------------------------------------------

function StashRules.identifyCost(entry: StashEntry): number?
	if entry.Kind ~= "Relic" or not entry.Rarity then
		return nil
	end
	return RelicsConfig.IdentifyCost[entry.Rarity]
end

-- DOC: "Reveal a relic's identity; costs Aether by rarity." GUESS: the relic turns into
-- what it really is on the spot: Aether (and Cursed) relics sell for their value,
-- cores and trinkets become gear, research relics become Research Notes.
function StashRules.identify(data: ProfileData, id: number): (boolean, string, IdentifyResult?)
	local index, entry = StashRules.find(data.Stash, id)
	if not (index and entry) then
		return false, "That relic isn't in your stash.", nil
	end
	local cost = StashRules.identifyCost(entry)
	local identity = entry.Identity
	if not cost or not identity then
		return false, "Only relics can be identified.", nil
	end
	if data.Aether < cost then
		return false, `Identifying costs {cost} Aether (you have {data.Aether}).`, nil
	end
	data.Aether -= cost
	data.Stats.Identified += 1
	local relic = StashRules.toView(entry)
	local result: IdentifyResult = { Relic = relic, IdentityKind = identity.Kind, Aether = 0, Cost = cost, Item = nil }

	if identity.Kind == "StaffCore" or identity.Kind == "Trinket" then
		local ids = ItemsConfig.gearIds(identity.Kind)
		entry.Kind = identity.Kind
		entry.ItemId = if identity.ItemId and ItemsConfig.gear(identity.ItemId) then identity.ItemId else ids[1]
		entry.Identity = nil
		result.Item = StashRules.toView(entry)
		return true, `It's a {ItemInfo.name(result.Item :: BagItem)}!`, result
	end

	table.remove(data.Stash, index)
	if identity.Kind == "Research" then
		local notes: StashEntry = {
			Id = nextId(data),
			Kind = "ResearchNotes",
			Count = ItemsConfig.ResearchNotesByRarity[entry.Rarity or "Common"] or 1,
		}
		local view = StashRules.toView(notes)
		StashRules.addEntry(data.Stash, notes, nil) -- the relic's slot was just freed
		result.Item = view
		return true, `Research Notes x{view.Count} for the Research Desk.`, result
	end

	data.Aether += identity.AetherValue
	result.Aether = identity.AetherValue
	if identity.Kind == "Cursed" then
		return true, `Cursed! It crumbles into {identity.AetherValue} Aether.`, result
	end
	return true, `Worth {identity.AetherValue} Aether.`, result
end

-- Research Desk ---------------------------------------------------------------------------------

local function sortedSpellIds(): { string }
	local ids: { string } = {}
	for id in SpellsConfig.Definitions do
		table.insert(ids, id)
	end
	table.sort(ids)
	return ids
end

-- Spells this wizard could still learn.
function StashRules.learnable(data: ProfileData): { string }
	local list: { string } = {}
	for _, id in sortedSpellIds() do
		if not table.find(data.KnownSpells, id) then
			table.insert(list, id)
		end
	end
	return list
end

function StashRules.notes(data: ProfileData): number
	local total = 0
	for _, entry in data.Stash do
		if entry.Kind == "ResearchNotes" then
			total += entry.Count
		end
	end
	return total
end

local function spellName(id: string): string
	local def = SpellsConfig.get(id)
	return if def then def.DisplayName else id
end

local function learn(data: ProfileData, spellId: string)
	table.insert(data.KnownSpells, spellId)
	-- Fill an empty slot with it, if there is one.
	for i = 1, SpellsConfig.SlotCount do
		if data.Spells[i] == nil or data.Spells[i] == "" then
			data.Spells[i] = spellId
			break
		end
	end
end

-- DOC: learn a spell permanently from a Spell Page plus Aether. The page is used up.
function StashRules.studyPage(data: ProfileData, id: number): (boolean, string)
	local index, entry = StashRules.find(data.Stash, id)
	if not (index and entry) or entry.Kind ~= "SpellPage" or not entry.SpellId then
		return false, "Pick a Spell Page from your stash."
	end
	local spellId = entry.SpellId :: string
	if not SpellsConfig.get(spellId) then
		return false, "This page's spell no longer exists."
	end
	if table.find(data.KnownSpells, spellId) then
		return false, `You already know {spellName(spellId)}.`
	end
	local cost = TowerConfig.Research.PageAetherCost
	if data.Aether < cost then
		return false, `Studying costs {cost} Aether (you have {data.Aether}).`
	end
	data.Aether -= cost
	table.remove(data.Stash, index)
	learn(data, spellId)
	return true, `You learned {spellName(spellId)}!`
end

-- DOC: ... "or from research materials". Spends NotesCost Research Notes.
function StashRules.research(data: ProfileData, spellId: string): (boolean, string)
	if not SpellsConfig.get(spellId) then
		return false, "Unknown spell."
	end
	if table.find(data.KnownSpells, spellId) then
		return false, `You already know {spellName(spellId)}.`
	end
	local cost = TowerConfig.Research.NotesCost
	local have = StashRules.notes(data)
	if have < cost then
		return false, `Learning {spellName(spellId)} takes {cost} Research Notes (you have {have}).`
	end
	local left = cost
	for i = #data.Stash, 1, -1 do
		local entry = data.Stash[i]
		if left > 0 and entry.Kind == "ResearchNotes" then
			local take = math.min(left, entry.Count)
			entry.Count -= take
			left -= take
			if entry.Count <= 0 then
				table.remove(data.Stash, i)
			end
		end
	end
	learn(data, spellId)
	return true, `You learned {spellName(spellId)}!`
end

-- Loadout Wardrobe ------------------------------------------------------------------------------

local function slotFor(kind: string): GearSlot?
	if kind == "StaffCore" then
		return "Core"
	elseif kind == "Trinket" then
		return "Trinket"
	end
	return nil
end

-- Sets a staff core or trinket from the stash; whatever was in that slot goes back.
function StashRules.equip(data: ProfileData, id: number): (boolean, string)
	local index, entry = StashRules.find(data.Stash, id)
	if not (index and entry) then
		return false, "That item isn't in your stash."
	end
	local slot = slotFor(entry.Kind)
	if not slot then
		return false, "Only staff cores and trinkets can be equipped."
	end
	table.remove(data.Stash, index)
	local previous = if slot == "Core" then data.Core else data.Trinket
	if previous then
		table.insert(data.Stash, previous)
	end
	if slot == "Core" then
		data.Core = entry
	else
		data.Trinket = entry
	end
	return true, `Equipped {ItemInfo.name(StashRules.toView(entry))}.`
end

function StashRules.unequip(data: ProfileData, slot: string): (boolean, string)
	local entry = if slot == "Core" then data.Core elseif slot == "Trinket" then data.Trinket else nil
	if not entry then
		return false, "Nothing is equipped there."
	end
	if StashRules.isFull(data) then
		return false, "Your stash is full."
	end
	if slot == "Core" then
		data.Core = nil
	else
		data.Trinket = nil
	end
	if data.Soulbound == slot then
		data.Soulbound = ""
	end
	table.insert(data.Stash, entry)
	return true, `{ItemInfo.name(StashRules.toView(entry))} is back in your stash.`
end

-- DOC: one soulbound item, kept on death. GUESS: it's one of your two equipped
-- items (the core or the trinket); "" unbinds.
function StashRules.soulbind(data: ProfileData, slot: string): (boolean, string)
	if slot == "" then
		data.Soulbound = ""
		return true, "Nothing is soulbound. Everything you take in is at risk."
	end
	local entry = if slot == "Core" then data.Core elseif slot == "Trinket" then data.Trinket else nil
	if not entry then
		return false, "Equip something there first."
	end
	data.Soulbound = slot
	return true, `{ItemInfo.name(StashRules.toView(entry))} is soulbound: you keep it if you die.`
end

function StashRules.canPack(kind: string): boolean
	return table.find(TowerConfig.Pack.Kinds, kind) ~= nil
end

-- Moves a consumable stack into the pack you take into the next raid.
function StashRules.pack(data: ProfileData, id: number): (boolean, string)
	local index, entry = StashRules.find(data.Stash, id)
	if not (index and entry) then
		return false, "That item isn't in your stash."
	end
	if not StashRules.canPack(entry.Kind) then
		return false, "Only potions, draughts, Spell Pages and Rift Scrolls go in your pack."
	end
	if #data.Pack >= TowerConfig.Pack.Slots then
		return false, `Your pack holds {TowerConfig.Pack.Slots} stacks.`
	end
	table.remove(data.Stash, index)
	table.insert(data.Pack, entry)
	return true, `{ItemInfo.name(StashRules.toView(entry))} goes into the next raid.`
end

function StashRules.unpack(data: ProfileData, id: number): (boolean, string)
	local index, entry = StashRules.find(data.Pack, id)
	if not (index and entry) then
		return false, "That item isn't in your pack."
	end
	if StashRules.isFull(data) then
		return false, "Your stash is full."
	end
	table.remove(data.Pack, index)
	StashRules.addEntry(data.Stash, entry, nil)
	return true, `{ItemInfo.name(StashRules.toView(entry))} is back in your stash.`
end

-- DOC: "Pick 4 known spells". Moves the next known spell into a slot, swapping it
-- with the slot that had it, so the four stay different.
function StashRules.cycleSpell(data: ProfileData, slot: number): (boolean, string)
	if slot ~= math.floor(slot) or slot < 1 or slot > SpellsConfig.SlotCount then
		return false, "No such slot."
	end
	local known = data.KnownSpells
	if #known == 0 then
		return false, "You know no spells."
	end
	local current = data.Spells[slot] or ""
	local at = table.find(known, current) or 0
	local nextSpell = known[(at % #known) + 1]
	if nextSpell == current then
		return false, "You know no other spell for this slot."
	end
	local other = table.find(data.Spells, nextSpell)
	if other then
		data.Spells[other] = current
	end
	data.Spells[slot] = nextSpell
	return true, `Slot {slot}: {spellName(nextSpell)}.`
end

function StashRules.discard(data: ProfileData, id: number): (boolean, string)
	local index, entry = StashRules.find(data.Stash, id)
	if not (index and entry) then
		return false, "That item isn't in your stash."
	end
	table.remove(data.Stash, index)
	return true, `Discarded {ItemInfo.name(StashRules.toView(entry))}.`
end

-- Raids ---------------------------------------------------------------------------------------------

-- What a wizard takes into the ruin. The pack leaves the profile (it's in the bag
-- now) and so does any equipped item that isn't soulbound: if the server goes down
-- mid-raid it counts as a death, never a duplicate (DOC: leaving counts as death).
function StashRules.takeForRaid(data: ProfileData): RaidKit
	local kit: RaidKit = { Gear = {}, Pack = {}, Kit = false }
	for _, slot in { "Core", "Trinket" } :: { GearSlot } do
		local entry = if slot == "Core" then data.Core else data.Trinket
		if entry then
			local soulbound = data.Soulbound == slot
			table.insert(kit.Gear, { Slot = slot, Entry = copyEntry(entry), Soulbound = soulbound })
			if not soulbound then
				if slot == "Core" then
					data.Core = nil
				else
					data.Trinket = nil
				end
			end
		end
	end
	for _, entry in data.Pack do
		table.insert(kit.Pack, entry)
	end
	table.clear(data.Pack)
	kit.Kit = #kit.Gear == 0 and #kit.Pack == 0
	return kit
end

-- Extracted: equipped gear goes back into its slot (or the stash if the slot was filled meanwhile).
function StashRules.returnGear(data: ProfileData, gear: { RaidGearEntry })
	for _, g in gear do
		if g.Soulbound then
			continue -- never left the profile
		end
		local current = if g.Slot == "Core" then data.Core else data.Trinket
		if current == nil then
			if g.Slot == "Core" then
				data.Core = g.Entry
			else
				data.Trinket = g.Entry
			end
		else
			StashRules.addEntry(data.Stash, g.Entry, nil)
		end
	end
end

-- The view the owner's client gets.
function StashRules.view(data: ProfileData?, inRaid: boolean): TowerTypes.TowerView
	local view: TowerTypes.TowerView = {
		Loaded = data ~= nil,
		Aether = 0,
		KnownSpells = {},
		Spells = {},
		Stash = {},
		StashSlots = TowerConfig.StashSlots,
		Pack = {},
		PackSlots = TowerConfig.Pack.Slots,
		Core = nil,
		Trinket = nil,
		Soulbound = "",
		InRaid = inRaid,
		Stats = { Raids = 0, Extractions = 0, Deaths = 0, Identified = 0 },
	}
	if not data then
		return view
	end
	view.Aether = data.Aether
	view.KnownSpells = table.clone(data.KnownSpells)
	view.Spells = table.clone(data.Spells)
	for _, entry in data.Stash do
		table.insert(view.Stash, StashRules.toView(entry))
	end
	for _, entry in data.Pack do
		table.insert(view.Pack, StashRules.toView(entry))
	end
	view.Core = if data.Core then StashRules.toView(data.Core) else nil
	view.Trinket = if data.Trinket then StashRules.toView(data.Trinket) else nil
	view.Soulbound = data.Soulbound
	view.Stats = table.clone(data.Stats)
	return view
end

return StashRules
