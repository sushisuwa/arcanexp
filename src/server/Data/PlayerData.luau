--!strict
--[[
	PlayerData: each player's saved profile (design doc: ProfileStore session-locks
	each profile; save on extraction, on Tower transactions and on leave).

	Uses ProfileStore from Wally (ServerStorage.ServerPackages.ProfileStore). In
	Studio, ProfileStore saves for real when the place is published with API access
	turned on, and otherwise keeps profiles in its own mock store (lost when the
	playtest stops). Without the package at all (no `wally install`), profiles live
	in this server's memory and a warning says so.

		PlayerData.load(player) -> ProfileData?     -- yields; PlayerDataService calls it
		PlayerData.release(player)                  -- saves and ends the session
		PlayerData.get(player) -> ProfileData?      -- nil until loaded
		PlayerData.save(player)                     -- save now (after a transaction)
		PlayerData.backend() -> string              -- "ProfileStore" | "ProfileStore (mock)" | "Memory"
	Signals: Loaded(player, data), Changed(player)  -- Changed = someone edited the data
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage.Shared
local Signal = require(Shared.Signal)
local TowerConfig = require(Shared.Config.Tower)
local TowerTypes = require(Shared.TowerTypes)
local StashRules = require(Shared.Tower.StashRules)

type ProfileData = TowerTypes.ProfileData

local PlayerData = {
	Loaded = Signal.new() :: Signal.Signal<Player, ProfileData>,
	Changed = Signal.new() :: Signal.Signal<Player>,
}

-- ProfileStore's types are loose (any) on purpose: the package is optional.
local ProfileStore: any = nil
do
	local packages = ServerStorage:FindFirstChild("ServerPackages")
	local module = packages and packages:FindFirstChild("ProfileStore")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok then
			ProfileStore = result
		else
			warn(`[PlayerData] ProfileStore failed to load: {result}`)
		end
	end
end

local store: any = nil
if ProfileStore then
	store = ProfileStore.New(TowerConfig.Data.StoreName, StashRules.newProfile())
else
	local message = "[PlayerData] ProfileStore isn't installed (run `wally install`): saved data lives in server memory only"
	if RunService:IsStudio() and TowerConfig.Data.MemoryFallbackInStudio then
		print(message)
	else
		warn(message)
	end
end

local profiles: { [Player]: any } = {}
local datas: { [Player]: ProfileData } = {}
-- Memory fallback, keyed by UserId so a rejoin on the same server finds it again.
local memory: { [number]: ProfileData } = {}
-- Profiles this server is ending on purpose (leaving, Studio rejoin).
local releasing: { [any]: boolean } = {}

local function keyFor(player: Player): string
	return `{TowerConfig.Data.KeyPrefix}{player.UserId}`
end

function PlayerData.backend(): string
	if not store then
		return "Memory"
	end
	local state = ProfileStore.DataStoreState
	if state == "NoAccess" or state == "NoInternet" then
		return "ProfileStore (mock)"
	end
	return "ProfileStore"
end

function PlayerData.load(player: Player): ProfileData?
	if datas[player] then
		return datas[player]
	end
	local data: ProfileData
	if store then
		local profile = store:StartSessionAsync(keyFor(player), {
			Cancel = function()
				return player.Parent == nil
			end,
		})
		if profile == nil then
			return nil
		end
		profile:AddUserId(player.UserId) -- GDPR
		profile:Reconcile()
		if player.Parent == nil then
			profile:EndSession()
			return nil
		end
		profile.OnSessionEnd:Connect(function()
			if profiles[player] == profile then
				profiles[player] = nil
				datas[player] = nil
			end
			-- Another server took the profile (session steal): don't keep playing on stale data.
			if not releasing[profile] and player.Parent ~= nil then
				player:Kick("Your wizard was loaded somewhere else. Please rejoin.")
			end
			releasing[profile] = nil
		end)
		profiles[player] = profile
		data = profile.Data :: ProfileData
	else
		local saved = memory[player.UserId]
		if not saved then
			saved = StashRules.newProfile()
			memory[player.UserId] = saved
		end
		data = saved
	end
	StashRules.reconcile(data)
	datas[player] = data
	PlayerData.Loaded:Fire(player, data)
	return data
end

-- Saves and ends the session (DOC: save on leave). Yields until the session has
-- ended when `wait` is true (Studio rejoin tests).
function PlayerData.release(player: Player, wait: boolean?)
	local profile = profiles[player]
	profiles[player] = nil
	datas[player] = nil
	if profile and profile:IsActive() then
		local ended = false
		local connection = profile.OnSessionEnd:Connect(function()
			ended = true
		end)
		releasing[profile] = true
		profile:EndSession()
		if wait then
			local started = os.clock()
			while not ended and os.clock() - started < 15 do
				task.wait(0.1)
			end
		end
		connection:Disconnect()
	end
end

function PlayerData.get(player: Player): ProfileData?
	return datas[player]
end

-- DOC: save on extraction and on Tower transactions (ProfileStore also autosaves).
function PlayerData.save(player: Player)
	local profile = profiles[player]
	if profile and profile:IsActive() then
		profile:Save()
	end
end

-- Call after editing a player's data so their Tower view refreshes.
function PlayerData.changed(player: Player)
	PlayerData.Changed:Fire(player)
end

-- Studio debug: the raw saved table as it would be read back (a fresh copy).
function PlayerData.peekSaved(player: Player): ProfileData?
	if store then
		local ok, profile = pcall(function()
			return store:GetAsync(keyFor(player))
		end)
		return if ok and profile then profile.Data else nil
	end
	return memory[player.UserId]
end

return PlayerData
