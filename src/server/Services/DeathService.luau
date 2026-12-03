--!strict
--[[
	DeathService: death, PvP and page theft (design doc: Death and risk, PvP and
	spellbook theft; milestone 7). The pieces live in Server/Death:

	- Downed: in a squad, 0 HP downs you for 20 s; a squadmate holds F for 4 s to
	  revive you with 30 HP. Solo wizards die at 0 HP.
	- Bodies: a dead wizard leaves their body and a loot bag holding everything
	  they lost (DOC: everything carried except one soulbound item: the bag, plus
	  the equipped staff core and trinket unless soulbound at the Loadout Wardrobe). Anyone can open the bag; anyone can hold F on the body for 3 s to
	  tear out a random equipped spell as a 3-charge Spell Page, once per body.
	- SpellPages: Use on a page readies it; key 5 casts it in the raid.
	- SpawnProtection: 15 s of invulnerability on entering the ruin, ended early by casting.
	- PvE raids are MatchService's raid mode; Damage refuses wizard-on-wizard hits.

	Public API:
		DeathService:GetBodies() -> list          -- Studio debug
		DeathService:GetDowned() -> list          -- Studio debug
		DeathService:ForceRevive(character) -> boolean
		DeathService:Protect(player)              -- start spawn protection
		DeathService:SetStandInBag(model, items)  -- Studio: what a stand-in wizard drops
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local LootTypes = require(Shared.LootTypes)
local DeathConfig = require(Shared.Config.Death)
local DeathRules = require(Shared.Death.DeathRules)

local DeathFolder = script.Parent.Parent.Death
local Wizards = require(DeathFolder.Wizards)
local Downed = require(DeathFolder.Downed)
local Bodies = require(DeathFolder.Bodies)
local SpawnProtection = require(DeathFolder.SpawnProtection)
local SpellPages = require(DeathFolder.SpellPages)
local RaidGear = require(script.Parent.Parent.Tower.RaidGear)

local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)
local RuinService = require(script.Parent.RuinService)
local MatchService = require(script.Parent.MatchService)

type BagItem = LootTypes.BagItem

local DeathService = {
	Priority = 45, -- after MatchService (40): spawn protection hooks its RaidStarted
}

-- LootService empties the bag on death and fires BagLost; the body picks them up.
local pendingLost: { [Player]: { BagItem } } = {}
local standInBags: { [Model]: { BagItem } } = {}
-- Characters whose death was handled. Humanoid.Died can fire more than once for
-- one death (ragdolling moves the Humanoid from Dead to Physics and back).
local fallen: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any

local function facingOf(model: Model): Vector3
	local root = Wizards.rootOf(model)
	if not root then
		return Vector3.new(0, 0, -1)
	end
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
end

-- A wizard (player or stand-in) died: drop their body and bag.
local function onWizardDied(character: Model, player: Player?)
	local torso = Wizards.torsoOf(character)
	if not torso then
		return
	end
	local loadout = Wizards.loadoutOf(character)
	local owner = Wizards.nameOf(character)
	-- Let LootService's own Died handler empty the bag first.
	task.wait(0.05)
	local items: { BagItem }
	if player then
		items = pendingLost[player] or {}
		pendingLost[player] = nil
	else
		items = standInBags[character] or {}
		standInBags[character] = nil
	end
	-- DOC: everything carried drops except the one soulbound item. The bag never holds
	-- the soulbound item; the equipped core and trinket drop unless soulbound (RaidGear).
	local _kept, dropped = DeathRules.splitOnDeath(items, nil)
	if player then
		local _gearKept, gearDropped = RaidGear.lose(player)
		for _, item in gearDropped do
			table.insert(dropped, item)
		end
	end
	Bodies.drop({
		Model = character,
		Point = torso.Position,
		Facing = facingOf(character),
		Owner = owner,
		OwnerUserId = if player then player.UserId else nil,
		Loadout = loadout,
		Items = dropped,
	})
end

local function watchCharacter(character: Model, player: Player?)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end
	humanoid.Died:Connect(function()
		if fallen[character] then
			return
		end
		fallen[character] = true
		if not player then
			-- Stand-ins go limp like players do (CombatService ragdolls players on death).
			CombatService:KnockDown(character)
		end
		onWizardDied(character, player)
	end)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		SpawnProtection.forget(player)
		player:SetAttribute("SpawnProtectedUntil", nil)
		watchCharacter(character, player)
	end)
	player.CharacterRemoving:Connect(function(character: Model)
		Bodies.preserve(character)
	end)
	if player.Character then
		task.spawn(watchCharacter, player.Character, player)
	end
end

-- DOC: leaving mid-raid counts as death. The bag drops where they stood.
local function onPlayerRemoving(player: Player)
	local character = player.Character
	local wasRaiding = player:GetAttribute("InRaid") == true
	local alive = character ~= nil and Wizards.isAlive(character)
	local torso = if character then Wizards.torsoOf(character) else nil
	local point = if torso then torso.Position else nil
	local facing = if character then facingOf(character) else Vector3.new(0, 0, -1)
	local owner = player.DisplayName
	local loadout = CombatService:GetLoadout(player)
	task.defer(function()
		task.wait(0.05)
		local items = pendingLost[player] or {}
		pendingLost[player] = nil
		if wasRaiding then
			-- Leaving counts as death: the gear that wasn't soulbound goes in the bag too.
			local _gearKept, gearDropped = RaidGear.lose(player)
			for _, item in gearDropped do
				table.insert(items, item)
			end
		end
		if DeathConfig.Body.DropBagOnLeave and wasRaiding and alive and point and #items > 0 then
			Bodies.drop({
				Model = nil,
				Point = point,
				Facing = facing,
				Owner = owner,
				OwnerUserId = player.UserId,
				Loadout = loadout,
				Items = items,
			})
		end
		Bodies.forgetPlayer(player)
		SpellPages.forget(player)
		SpawnProtection.forget(player)
	end)
end

-- Studio stand-in wizards (DebugService "spawnWizard").
local function onStandIn(instance: Instance)
	if instance:IsA("Model") then
		task.spawn(watchCharacter, instance, nil)
	end
end

-- Service lifecycle ---------------------------------------------------------------------

function DeathService:Init()
	Bodies.init()
	SpellPages.init()
	CombatService:SetDownHandler(Downed.tryDown)
	CombatService:SetPageSource({ Get = SpellPages.get, Spend = SpellPages.spend })
	LootService.BagLost:Connect(function(player: Player, items: { BagItem })
		-- A repeat Died event empties an already empty bag: keep the real list.
		if #items > 0 or pendingLost[player] == nil then
			pendingLost[player] = items
		end
	end)
	-- DOC: spawn protection starts when you enter the ruin; casting ends it.
	MatchService.RaidStarted:Connect(function(_round: number, _seed: number, raiders: { Player })
		for _, player in raiders do
			SpawnProtection.start(player)
		end
	end)
	CombatService.SpellCast:Connect(function(player: Player)
		if SpawnProtection.isProtected(player) then
			SpawnProtection.stop(player, "Cast")
		end
	end)
	MatchService.RaidEnded:Connect(function()
		for _, player in Players:GetPlayers() do
			SpawnProtection.stop(player, "Cleared")
		end
	end)
	RuinService.WingCollapsed:Connect(function()
		Bodies.purge()
	end)
	RuinService.RuinCollapsed:Connect(function()
		Bodies.purge()
	end)
end

function DeathService:Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	CollectionService:GetInstanceAddedSignal(Wizards.StandInTag):Connect(onStandIn)
	for _, instance in CollectionService:GetTagged(Wizards.StandInTag) do
		onStandIn(instance)
	end

	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < DeathConfig.Downed.CheckInterval then
			return
		end
		elapsed = 0
		Downed.step()
		Bodies.step()
		Bodies.purge()
	end)
end

-- Public API / Studio debug ---------------------------------------------------------------

function DeathService:GetBodies()
	return Bodies.list()
end

function DeathService:GetDowned()
	return Downed.list()
end

function DeathService:ForceRevive(character: Model): boolean
	return Downed.forceRevive(character)
end

function DeathService:Protect(player: Player)
	SpawnProtection.start(player)
end

function DeathService:SetStandInBag(model: Model, items: { BagItem })
	standInBags[model] = items
end

function DeathService:ClearBodies()
	Bodies.clearAll()
end

return DeathService
