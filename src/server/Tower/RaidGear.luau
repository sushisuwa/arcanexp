--!strict
--[[
	RaidGear: the staff core and trinket a wizard took into the current raid
	(design doc: Death and risk: "Equipped staff core and trinket: Lost and dropped,
	unless soulbound"). Kept in server memory only for the raid.

	TowerService fills it when a raid starts; DeathService asks what drops when the
	wizard dies; MatchService lists the loss on the result card; TowerService puts
	the gear back after an extraction.

		RaidGear.begin(player, gear, makeUid)
		RaidGear.items(player) -> { BagItem }       -- everything equipped right now
		RaidGear.lose(player) -> (kept, dropped)    -- on death/leave (DeathService); once per raid
		RaidGear.lostItems(player) -> { BagItem }   -- what the last death cost (result card)
		RaidGear.finish(player) -> { RaidGearEntry }? -- extracted: hand the gear back
	Signal: Lost(player, kept, dropped)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Signal = require(Shared.Signal)
local LootTypes = require(Shared.LootTypes)
local StashRules = require(Shared.Tower.StashRules)
local DeathRules = require(Shared.Death.DeathRules)

type BagItem = LootTypes.BagItem
type RaidGearEntry = StashRules.RaidGearEntry

type Record = {
	Gear: { RaidGearEntry },
	Items: { BagItem },
	SoulboundUid: number?,
}

local RaidGear = {
	Lost = Signal.new() :: Signal.Signal<Player, { BagItem }, { BagItem }>,
}

local records: { [Player]: Record } = {}
local lost: { [Player]: { kept: { BagItem }, dropped: { BagItem } } } = {}

function RaidGear.begin(player: Player, gear: { RaidGearEntry }, makeUid: () -> number)
	local record: Record = { Gear = gear, Items = {}, SoulboundUid = nil }
	for _, g in gear do
		local item: BagItem = {
			Uid = makeUid(),
			Kind = g.Entry.Kind,
			Count = g.Entry.Count,
			Rarity = g.Entry.Rarity,
			ItemId = g.Entry.ItemId,
		}
		table.insert(record.Items, item)
		if g.Soulbound then
			record.SoulboundUid = item.Uid
		end
	end
	records[player] = record
	lost[player] = nil
end

function RaidGear.items(player: Player): { BagItem }
	local record = records[player]
	return if record then table.clone(record.Items) else {}
end

function RaidGear.has(player: Player): boolean
	return records[player] ~= nil
end

-- DOC: everything carried is lost except the one soulbound item. Gear only here; the
-- caller adds the bag. Only the first call after a raid starts returns anything.
function RaidGear.lose(player: Player): ({ BagItem }, { BagItem })
	local record = records[player]
	records[player] = nil
	if not record then
		return {}, {}
	end
	local kept, dropped = DeathRules.splitOnDeath(record.Items, record.SoulboundUid)
	lost[player] = { kept = kept, dropped = dropped }
	RaidGear.Lost:Fire(player, kept, dropped)
	return kept, dropped
end

function RaidGear.lostItems(player: Player): { BagItem }
	local done = lost[player]
	return if done then done.dropped else {}
end

-- Extracted: the gear goes home.
function RaidGear.finish(player: Player): { RaidGearEntry }?
	local record = records[player]
	records[player] = nil
	return if record then record.Gear else nil
end

function RaidGear.forget(player: Player)
	records[player] = nil
	lost[player] = nil
end

return RaidGear
