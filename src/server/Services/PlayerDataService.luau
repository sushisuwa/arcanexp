--!strict
--[[
	PlayerDataService: loads each player's saved profile when they join and saves
	and releases it when they leave (design doc: PlayerDataService, ProfileStore
	load/save, stash, known spells; milestone 8). The data itself lives in
	Server/Data/PlayerData; TowerService is what changes it.

	Player attribute DataLoaded: false while loading, true once the profile is in.
	The Raid Portal waits for it, so nobody raids without somewhere to extract to.

	Public API:
		PlayerDataService:Get(player) -> ProfileData?
		PlayerDataService:Rejoin(player)   -- Studio: save + release + load again, like leaving and rejoining
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local PlayerData = require(script.Parent.Parent.Data.PlayerData)

local PlayerDataService = {
	Priority = -10, -- before everything that reads saved data
}

local function onPlayerAdded(player: Player)
	player:SetAttribute("DataLoaded", false)
	local ok, data = pcall(PlayerData.load, player)
	if not ok then
		warn(`[PlayerDataService] loading {player.Name} failed: {data}`)
		data = nil
	end
	if data == nil then
		if player.Parent ~= nil then
			if RunService:IsStudio() then
				warn(`[PlayerDataService] {player.Name}'s profile didn't load`)
			else
				player:Kick("Couldn't load your wizard's saved data. Please rejoin.")
			end
		end
		return
	end
	player:SetAttribute("DataLoaded", true)
	player:SetAttribute("StashCount", #data.Stash)
	print(`[PlayerDataService] {player.Name} loaded ({PlayerData.backend()}): {#data.Stash} stash stack(s), {data.Aether} Aether, {#data.KnownSpells} spells known`)
end

function PlayerDataService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		-- Let other services finish their own leave handling (dropping the bag) first.
		task.defer(PlayerData.release, player)
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

function PlayerDataService:Get(player: Player)
	return PlayerData.get(player)
end

-- Studio playtests: the same save-and-release a real leave does, then a fresh load
-- from the store, so "survives leaving and rejoining" can be checked with one client.
function PlayerDataService:Rejoin(player: Player): boolean
	PlayerData.release(player, true)
	onPlayerAdded(player)
	return PlayerData.get(player) ~= nil
end

return PlayerDataService
