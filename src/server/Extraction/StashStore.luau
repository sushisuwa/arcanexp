--!strict
--[[
	StashStore: where extracted items go (design doc: "commit the raid bag to the stash").

	Milestone 6 keeps the stash in server memory, keyed by UserId, so it survives
	dying and new rounds but not leaving the server. Milestone 8 replaces this
	module's body with ProfileStore (PlayerDataService) and keeps the same API.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LootTypes = require(ReplicatedStorage.Shared.LootTypes)
local Bag = require(ReplicatedStorage.Shared.Loot.Bag)

type BagItem = LootTypes.BagItem

local StashStore = {}

local stashes: { [number]: { BagItem } } = {}

function StashStore.commit(player: Player, items: { BagItem }): number
	local stash = stashes[player.UserId]
	if not stash then
		stash = {}
		stashes[player.UserId] = stash
	end
	for _, item in items do
		table.insert(stash, Bag.copyItem(item))
	end
	player:SetAttribute("StashCount", #stash)
	return #stash
end

function StashStore.get(player: Player): { BagItem }
	local list: { BagItem } = {}
	for _, item in stashes[player.UserId] or {} do
		table.insert(list, Bag.copyItem(item))
	end
	return list
end

function StashStore.count(player: Player): number
	local stash = stashes[player.UserId]
	return if stash then #stash else 0
end

return StashStore
