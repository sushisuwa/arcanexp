--!strict
--[[
	TowerService: the Tower's stations and everything a wizard keeps between raids
	(design doc: Tower hub and progression, Death and risk; milestone 8).

	Stations (Server/Tower/Stations), each with one F prompt:
	- Stash Chest: 40-slot storage; equip gear or pack consumables from it; discard.
	- Identify Altar: pay Aether by rarity (5 / 15 / 40 / 100) to reveal a relic.
	- Research Desk: learn a spell from a Spell Page plus Aether, or from Research Notes.
	- Loadout Wardrobe: pick the 4 spells, equip a staff core and a trinket, choose the
	  soulbound one, pack potions for the next raid.

	Raids:
	- RaidStarted: the pack goes into the bag, the equipped core and trinket go in with
	  you (their bonuses apply), and with nothing else you get the Apprentice Kit.
	- Extracted: the bag is already in the stash (StashStore); the gear goes back on.
	- Died or left: RaidGear drops the gear that isn't soulbound into the loot bag
	  (DeathService); the soulbound item never left the profile.

	Every change saves (DOC: save on Tower transactions). The owner's client gets the
	whole view through Net "TowerState"; actions come back through "TowerAction" and
	are checked: data loaded, not in a raid, standing at the right station, rate limit.

	Public API:
		TowerService:GetStations() -> { [StationId]: Station }
		TowerService:Act(player, action, a, b) -> (ok, message)  -- Studio debug drives actions directly
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local LootTypes = require(Shared.LootTypes)
local TowerTypes = require(Shared.TowerTypes)
local TowerConfig = require(Shared.Config.Tower)
local StashRules = require(Shared.Tower.StashRules)
local GearStats = require(Shared.Tower.GearStats)
local ItemInfo = require(Shared.Tower.ItemInfo)

local ServerRoot = script.Parent.Parent
local PlayerData = require(ServerRoot.Data.PlayerData)
local Stations = require(ServerRoot.Tower.Stations)
local RaidGear = require(ServerRoot.Tower.RaidGear)
local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)
local ExtractionService = require(script.Parent.ExtractionService)
local MatchService = require(script.Parent.MatchService)

type BagItem = LootTypes.BagItem
type StationId = TowerTypes.StationId
type TowerNotice = TowerTypes.TowerNotice
type ProfileData = TowerTypes.ProfileData

local TowerService = {
	Priority = 50, -- after MatchService (40) builds the Tower hall, and DeathService (45)
}

-- Which stations each action can be done from.
local STATIONS_FOR: { [string]: { StationId } } = {
	Identify = { "Altar" },
	Study = { "Desk" },
	Research = { "Desk" },
	Equip = { "Wardrobe", "Stash" },
	Unequip = { "Wardrobe", "Stash" },
	Soulbind = { "Wardrobe" },
	Pack = { "Wardrobe", "Stash" },
	Unpack = { "Wardrobe", "Stash" },
	CycleSpell = { "Wardrobe" },
	Discard = { "Stash" },
}

local stations: { [StationId]: Stations.Station } = {}
local lastAction: { [Player]: number } = {}
local towerStateRemote: RemoteEvent

-- Replication ------------------------------------------------------------------------------

local function inRaid(player: Player): boolean
	return player:GetAttribute("InRaid") == true
end

local function push(player: Player, notice: TowerNotice?, open: StationId?)
	if player.Parent == nil then
		return
	end
	local payload: TowerTypes.TowerStatePayload = {
		View = StashRules.view(PlayerData.get(player), inRaid(player)),
		Open = open,
		Notice = notice,
	}
	towerStateRemote:FireClient(player, payload)
end

-- The staff on your back shows your core (GearController reads these).
local function showGear(player: Player)
	local data = PlayerData.get(player)
	local core: BagItem? = nil
	for _, item in RaidGear.items(player) do
		if item.Kind == "StaffCore" then
			core = item
		end
	end
	if not core and data and data.Core then
		core = StashRules.toView(data.Core)
	end
	player:SetAttribute("StaffCore", if core then core.ItemId else nil)
	player:SetAttribute("StaffCoreRarity", if core then core.Rarity else nil)
end

local function applySpells(player: Player, data: ProfileData)
	CombatService:SetLoadout(player, data.Spells)
end

local function save(player: Player)
	PlayerData.save(player)
	local data = PlayerData.get(player)
	if data then
		player:SetAttribute("StashCount", #data.Stash)
	end
end

-- Actions --------------------------------------------------------------------------------------

local function nearStation(player: Player, ids: { StationId }): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false
	end
	for _, id in ids do
		local station = stations[id]
		if station and (root.Position - station.Point).Magnitude <= TowerConfig.Interact.ActionDistance then
			return true
		end
	end
	return false
end

local function asNumber(value: unknown): number?
	if type(value) == "number" and value == value and value == math.floor(value) and math.abs(value) < 2 ^ 31 then
		return value
	end
	return nil
end

local function asString(value: unknown): string?
	if type(value) == "string" and #value <= 40 then
		return value
	end
	return nil
end

-- Runs one action against the player's saved data. Returns (ok, message, notice extras).
local function run(player: Player, data: ProfileData, action: string, a: unknown): (boolean, string, TowerNotice?)
	if action == "Identify" then
		local id = asNumber(a)
		if not id then
			return false, "Pick a relic.", nil
		end
		local ok, message, result = StashRules.identify(data, id)
		if ok and result then
			local notice: TowerNotice = {
				Kind = "Identified",
				Text = message,
				Relic = result.Relic,
				Item = result.Item,
				IdentityKind = result.IdentityKind,
				Aether = result.Aether - result.Cost,
			}
			local altar = stations.Altar
			if altar then
				altar.Flash(if result.Item then ItemInfo.color(result.Item) else Color3.fromRGB(110, 230, 255))
			end
			print(`[TowerService] {player.Name} identified a {result.Relic.Rarity} relic for {result.Cost} Aether: {result.IdentityKind}{if result.Item then ` -> {ItemInfo.name(result.Item)}` else ` (+{result.Aether} Aether)`}`)
			return true, message, notice
		end
		return ok, message, nil
	elseif action == "Study" or action == "Research" then
		local ok, message
		if action == "Study" then
			local id = asNumber(a)
			if not id then
				return false, "Pick a Spell Page.", nil
			end
			ok, message = StashRules.studyPage(data, id)
		else
			local spellId = asString(a)
			if not spellId then
				return false, "Pick a spell.", nil
			end
			ok, message = StashRules.research(data, spellId)
		end
		if ok then
			applySpells(player, data)
			local desk = stations.Desk
			if desk then
				desk.Flash(Color3.fromRGB(110, 200, 255))
			end
			print(`[TowerService] {player.Name}: {message}`)
			return true, message, { Kind = "Learned", Text = message }
		end
		return false, message, nil
	elseif action == "Equip" then
		local id = asNumber(a)
		if not id then
			return false, "Pick a staff core or trinket.", nil
		end
		local ok, message = StashRules.equip(data, id)
		if ok then
			showGear(player)
		end
		return ok, message, if ok then { Kind = "Equipped", Text = message } else nil
	elseif action == "Unequip" then
		local slot = asString(a) or ""
		local ok, message = StashRules.unequip(data, slot)
		if ok then
			showGear(player)
		end
		return ok, message, if ok then { Kind = "Unequipped", Text = message } else nil
	elseif action == "Soulbind" then
		local ok, message = StashRules.soulbind(data, asString(a) or "")
		return ok, message, if ok then { Kind = "Soulbound", Text = message } else nil
	elseif action == "Pack" then
		local id = asNumber(a)
		if not id then
			return false, "Pick a potion.", nil
		end
		local ok, message = StashRules.pack(data, id)
		return ok, message, if ok then { Kind = "Packed", Text = message } else nil
	elseif action == "Unpack" then
		local id = asNumber(a)
		if not id then
			return false, "Pick an item in your pack.", nil
		end
		local ok, message = StashRules.unpack(data, id)
		return ok, message, if ok then { Kind = "Unpacked", Text = message } else nil
	elseif action == "CycleSpell" then
		local slot = asNumber(a)
		if not slot then
			return false, "No such slot.", nil
		end
		local ok, message = StashRules.cycleSpell(data, slot)
		if ok then
			applySpells(player, data)
		end
		return ok, message, if ok then { Kind = "Spells", Text = message } else nil
	elseif action == "Discard" then
		local id = asNumber(a)
		if not id then
			return false, "Pick an item.", nil
		end
		local ok, message = StashRules.discard(data, id)
		return ok, message, if ok then { Kind = "Discarded", Text = message } else nil
	end
	return false, "Unknown action.", nil
end

function TowerService.Act(_self: any, player: Player, action: unknown, a: unknown, _b: unknown): (boolean, string)
	if action == "Sync" then
		push(player, nil, nil)
		return true, ""
	end
	if type(action) ~= "string" or STATIONS_FOR[action] == nil then
		return false, "Unknown action."
	end
	local t = os.clock()
	if t - (lastAction[player] or -math.huge) < TowerConfig.Interact.MinInterval then
		return false, "Slow down."
	end
	lastAction[player] = t
	local data = PlayerData.get(player)
	local message: string
	local ok = false
	local notice: TowerNotice? = nil
	if not data then
		message = "Your saved data is still loading."
	elseif inRaid(player) then
		message = "Finish your raid first."
	elseif not nearStation(player, STATIONS_FOR[action]) then
		message = "Walk back to the station."
	else
		ok, message, notice = run(player, data, action, a)
	end
	if ok then
		save(player)
	end
	push(player, notice or { Kind = if ok then "Spells" else "Error", Text = message }, nil)
	return ok, message
end

-- Raids --------------------------------------------------------------------------------------

local function bagItemFrom(entry: TowerTypes.StashEntry): BagItem
	return {
		Uid = 0, -- LootService assigns one
		Kind = entry.Kind,
		Count = entry.Count,
		Rarity = entry.Rarity,
		SpellId = entry.SpellId,
		Charges = entry.Charges,
		ItemId = entry.ItemId,
	}
end

local function enterRaid(player: Player)
	local data = PlayerData.get(player)
	local packed: { string } = {}
	local kitGiven = false
	if data then
		local kit = StashRules.takeForRaid(data)
		RaidGear.begin(player, kit.Gear, function()
			return LootService:NewUid()
		end)
		for _, entry in kit.Pack do
			local item = bagItemFrom(entry)
			local added = LootService:GiveItem(player, item, true)
			if added < item.Count then
				warn(`[TowerService] {player.Name}'s bag couldn't hold all of their pack ({ItemInfo.name(item)})`)
			end
			table.insert(packed, ItemInfo.name(item) .. (if item.Count > 1 then ` x{item.Count}` else ""))
		end
		kitGiven = kit.Kit
		data.Stats.Raids += 1
	else
		RaidGear.begin(player, {}, function()
			return LootService:NewUid()
		end)
		kitGiven = true
	end
	if kitGiven then
		-- DOC: the Apprentice Kit (plain staff, no core, 1 Mana Potion) is always free.
		for _, item in TowerConfig.ApprenticeKit do
			LootService:GiveItem(player, { Uid = 0, Kind = item.Kind :: any, Count = item.Count }, true)
		end
	end
	CombatService:SetModifiers(player, GearStats.compute(RaidGear.items(player)))
	showGear(player)
	save(player)
	local gearNames: { string } = {}
	for _, item in RaidGear.items(player) do
		table.insert(gearNames, ItemInfo.name(item))
	end
	local text = if kitGiven
		then "Apprentice Kit: a plain staff and 1 Mana Potion."
		else `Taken in: {table.concat(gearNames, ", ")}{if #gearNames > 0 and #packed > 0 then ", " else ""}{table.concat(packed, ", ")}.`
	push(player, { Kind = "Kit", Text = text }, nil)
	print(`[TowerService] {player.Name} entered the raid: {text}`)
end

local function onExtracted(player: Player)
	local data = PlayerData.get(player)
	local gear = RaidGear.finish(player)
	if data then
		if gear then
			StashRules.returnGear(data, gear)
		end
		data.Stats.Extractions += 1
	end
	CombatService:SetModifiers(player, nil)
	showGear(player)
	save(player)
	push(player, { Kind = "Extracted", Text = "Your haul is in the stash." }, nil)
end

local function onGearLost(player: Player, kept: { BagItem }, dropped: { BagItem })
	local data = PlayerData.get(player)
	if data then
		data.Stats.Deaths += 1
	end
	CombatService:SetModifiers(player, nil)
	showGear(player)
	save(player)
	local lostNames: { string } = {}
	for _, item in dropped do
		table.insert(lostNames, ItemInfo.name(item))
	end
	local keptNames: { string } = {}
	for _, item in kept do
		table.insert(keptNames, ItemInfo.name(item))
	end
	-- LootService already says the bag was lost; this notice is only about the gear.
	local parts: { string } = {}
	if #lostNames > 0 then
		table.insert(parts, `Gear lost: {table.concat(lostNames, ", ")}.`)
	end
	if #keptNames > 0 then
		table.insert(parts, `Soulbound, kept: {table.concat(keptNames, ", ")}.`)
	end
	local text = table.concat(parts, " ")
	push(player, if text ~= "" then { Kind = "Lost", Text = text } else nil, nil)
	print(`[TowerService] {player.Name} died: {if text ~= "" then text else "no gear"}`)
end

-- Service lifecycle --------------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	player:GetAttributeChangedSignal("InRaid"):Connect(function()
		push(player, nil, nil)
	end)
	player.CharacterAdded:Connect(function()
		showGear(player)
	end)
	local data = PlayerData.get(player)
	if data then
		applySpells(player, data)
		showGear(player)
		push(player, nil, nil)
	end
end

function TowerService:Init()
	towerStateRemote = Net.event("TowerState")
	local hall = Workspace:FindFirstChild("Tower")
	if not hall then
		hall = Instance.new("Model")
		hall.Name = "Tower"
		hall.Parent = Workspace
	end
	stations = Stations.build(hall :: Instance)
	PlayerData.Loaded:Connect(function(player: Player, data: ProfileData)
		applySpells(player, data)
		showGear(player)
		push(player, nil, nil)
	end)
	PlayerData.Changed:Connect(function(player: Player)
		push(player, nil, nil)
	end)
	RaidGear.Lost:Connect(onGearLost)
end

function TowerService:Start()
	for id, station in stations do
		station.Prompt.Triggered:Connect(function(player: Player)
			if inRaid(player) then
				return
			end
			push(player, nil, id)
		end)
	end
	Net.event("TowerAction").OnServerEvent:Connect(function(player: Player, action: unknown, a: unknown, b: unknown)
		TowerService:Act(player, action, a, b)
	end)
	MatchService.RaidStarted:Connect(function(_round: number, _seed: number, raiders: { Player })
		for _, player in raiders do
			local ok, err = pcall(enterRaid, player)
			if not ok then
				warn(`[TowerService] {player.Name} entering the raid: {err}`)
			end
		end
	end)
	ExtractionService.Extracted:Connect(function(player: Player)
		onExtracted(player)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastAction[player] = nil
		task.delay(1, RaidGear.forget, player) -- after DeathService has dropped the gear
	end)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
end

-- Public API ------------------------------------------------------------------------------------------

function TowerService:GetStations()
	return stations
end

return TowerService
