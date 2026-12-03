--!strict
--[[
	Bag: the raid bag as pure data (design doc: 8-slot bag, stacking rules).
	No Instances and no remotes, so it's unit-testable (tests/loot/Bag.spec).
	LootService owns one per player on the server; clients only ever get copies.

		local bag = Bag.new(8)
		local added = Bag.add(bag, item)      -- units that fit (0 = bag full); fills stacks first
		local taken = Bag.remove(bag, slot, n) -- removes n units (default: the whole stack)
		Bag.resonance(bag), Bag.usedSlots(bag), Bag.snapshot(bag), Bag.clear(bag)
]]

local ItemsConfig = require(script.Parent.Parent.Config.Items)
local RelicsConfig = require(script.Parent.Parent.Config.Relics)
local LootTypes = require(script.Parent.Parent.LootTypes)

type BagItem = LootTypes.BagItem
type BagSlots = LootTypes.BagSlots

export type Bag = {
	Slots: BagSlots,
}

local Bag = {}

local function maxStack(kind: string): number
	local def = ItemsConfig.get(kind)
	return if def then def.MaxStack else 1
end

-- Two stacks can merge only if they're the same kind and nothing distinguishes them.
local function canMerge(a: BagItem, b: BagItem): boolean
	return a.Kind == b.Kind
		and maxStack(a.Kind) > 1
		and a.Rarity == b.Rarity
		and a.SpellId == b.SpellId
		and a.Charges == b.Charges
		and a.ItemId == b.ItemId
end

function Bag.copyItem(item: BagItem): BagItem
	return {
		Uid = item.Uid,
		Kind = item.Kind,
		Count = item.Count,
		Rarity = item.Rarity,
		SpellId = item.SpellId,
		Charges = item.Charges,
		ItemId = item.ItemId,
	}
end

function Bag.new(size: number?): Bag
	local slots: BagSlots = {}
	for i = 1, size or ItemsConfig.BagSlots do
		slots[i] = false
	end
	return { Slots = slots }
end

function Bag.size(bag: Bag): number
	return #bag.Slots
end

function Bag.usedSlots(bag: Bag): number
	local used = 0
	for _, slot in bag.Slots do
		if slot then
			used += 1
		end
	end
	return used
end

function Bag.get(bag: Bag, slot: number): BagItem?
	local item = bag.Slots[slot]
	return if item then item else nil
end

-- How many units of `item` would fit right now.
function Bag.spaceFor(bag: Bag, item: BagItem): number
	local cap = maxStack(item.Kind)
	local space = 0
	for _, slot in bag.Slots do
		if not slot then
			space += cap
		elseif canMerge(slot, item) then
			space += math.max(0, cap - slot.Count)
		end
	end
	return space
end

-- Adds as much of `item` as fits: tops up matching stacks first, then fills
-- empty slots in order. `item` itself is not changed; the caller subtracts the
-- returned count from whatever is left in the world. The first new stack keeps
-- the item's Uid; if it has to spill into a second new slot, that stack gets a
-- Uid from `makeUid` (so every stack stays unique).
function Bag.add(bag: Bag, item: BagItem, makeUid: (() -> number)?): number
	local cap = maxStack(item.Kind)
	local remaining = item.Count
	if remaining <= 0 then
		return 0
	end
	for _, slot in bag.Slots do
		if remaining <= 0 then
			break
		end
		if slot and canMerge(slot, item) and slot.Count < cap then
			local moved = math.min(cap - slot.Count, remaining)
			slot.Count += moved
			remaining -= moved
		end
	end
	local usedOwnUid = false
	for i, slot in bag.Slots do
		if remaining <= 0 then
			break
		end
		if not slot then
			local moved = math.min(cap, remaining)
			local stack = Bag.copyItem(item)
			stack.Count = moved
			if usedOwnUid then
				stack.Uid = if makeUid then makeUid() else item.Uid
			end
			usedOwnUid = true
			bag.Slots[i] = stack
			remaining -= moved
		end
	end
	return item.Count - remaining
end

-- Removes `count` units (default: all) from a slot and returns them as a new
-- item, or nil if the slot is empty.
function Bag.remove(bag: Bag, slot: number, count: number?): BagItem?
	local item = bag.Slots[slot]
	if not item then
		return nil
	end
	local n = math.clamp(count or item.Count, 1, item.Count)
	local taken = Bag.copyItem(item)
	taken.Count = n
	item.Count -= n
	if item.Count <= 0 then
		bag.Slots[slot] = false
	end
	return taken
end

-- Empties the bag and returns everything that was in it.
function Bag.clear(bag: Bag): { BagItem }
	local items: { BagItem } = {}
	for i, slot in bag.Slots do
		if slot then
			table.insert(items, slot)
			bag.Slots[i] = false
		end
	end
	return items
end

-- Resonance one item adds while carried (DOC: only relics add Resonance).
function Bag.itemResonance(item: BagItem): number
	if item.Kind ~= "Relic" or not item.Rarity then
		return 0
	end
	local rarity = RelicsConfig.rarity(item.Rarity)
	return if rarity then rarity.Resonance * item.Count else 0
end

function Bag.resonance(bag: Bag): number
	local total = 0
	for _, slot in bag.Slots do
		if slot then
			total += Bag.itemResonance(slot)
		end
	end
	return total
end

-- A deep copy that's safe to send to a client.
function Bag.snapshot(bag: Bag): BagSlots
	local copy: BagSlots = {}
	for i, slot in bag.Slots do
		copy[i] = if slot then Bag.copyItem(slot) else false
	end
	return copy
end

return Bag
