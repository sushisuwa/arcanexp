--!strict
--[[
	StashStore: where extracted items go (design doc: "On extraction: commit the
	raid bag to the stash, save player data").

	Milestone 6 kept the stash in server memory; milestone 8 writes it to the
	player's saved profile (PlayerData, ProfileStore) with the same API.
	Aether Shards become the Aether balance; relics keep their hidden identity
	(rolled at pickup) for the Tower's Identify Altar.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local LootTypes = require(Shared.LootTypes)
local SeededRandom = require(Shared.SeededRandom)
local LootRoller = require(Shared.Loot.LootRoller)
local StashRules = require(Shared.Tower.StashRules)

local PlayerData = require(script.Parent.Parent.Data.PlayerData)
local LootService = require(script.Parent.Parent.Services.LootService)

type BagItem = LootTypes.BagItem

local StashStore = {}

-- Relics taken from a loot bag lost their identity with the old owner; roll one now.
local fallbackRng = SeededRandom.new(Random.new():NextInteger(1, 2 ^ 31 - 1))

local function identityFor(item: BagItem): LootTypes.RelicIdentity
	return LootService:GetRelicIdentity(item.Uid) or LootRoller.rollIdentity(fallbackRng, item.Rarity or "Common")
end

-- Returns how many stacks the stash now holds.
function StashStore.commit(player: Player, items: { BagItem }): number
	local data = PlayerData.get(player)
	if not data then
		warn(`[StashStore] {player.Name}'s data isn't loaded; {#items} extracted stack(s) can't be saved`)
		return 0
	end
	local summary = StashRules.commitExtracted(data, items, identityFor)
	player:SetAttribute("StashCount", #data.Stash)
	PlayerData.save(player)
	PlayerData.changed(player)
	print(`[StashStore] {player.Name}: +{summary.Stacks} stack(s), +{summary.Aether} Aether -> stash {#data.Stash}, Aether {data.Aether}{if summary.Over > 0 then ` ({summary.Over} over capacity)` else ""}`)
	return #data.Stash
end

function StashStore.get(player: Player): { BagItem }
	local data = PlayerData.get(player)
	local list: { BagItem } = {}
	if data then
		for _, entry in data.Stash do
			table.insert(list, StashRules.toView(entry))
		end
	end
	return list
end

function StashStore.count(player: Player): number
	local data = PlayerData.get(player)
	return if data then #data.Stash else 0
end

return StashStore
