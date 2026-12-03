--!strict
-- Who counts as a wizard for the death rules, and who their living squadmates are.
--
-- A wizard is a player's character, or (Studio playtests only) a stand-in model
-- tagged "StandInWizard" with the "Wizard" attribute, which DebugService spawns so
-- one person in Studio can down, revive, kill and rob a second wizard.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DeathTypes = require(ReplicatedStorage.Shared.DeathTypes)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)

local Services = script.Parent.Parent.Services
local CombatService = require(Services.CombatService)
local RuinService = require(Services.RuinService)

type WizardInfo = DeathTypes.WizardInfo

local Wizards = {}

-- A stable id per model for DeathRules (models aren't strings).
local ids: { [Model]: string } = setmetatable({}, { __mode = "k" }) :: any
local nextId = 0
local function idOf(model: Model): string
	local id = ids[model]
	if not id then
		nextId += 1
		id = `wizard{nextId}`
		ids[model] = id
	end
	return id
end

Wizards.StandInTag = "StandInWizard"

function Wizards.playerOf(model: Model): Player?
	return Players:GetPlayerFromCharacter(model)
end

function Wizards.nameOf(model: Model): string
	local player = Players:GetPlayerFromCharacter(model)
	if player then
		return player.DisplayName
	end
	local name = model:GetAttribute("DisplayName")
	return if type(name) == "string" then name else model.Name
end

function Wizards.rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The torso part: where the revive and tear-page prompts sit.
function Wizards.torsoOf(model: Model): BasePart?
	local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
	if torso and torso:IsA("BasePart") then
		return torso
	end
	return Wizards.rootOf(model)
end

function Wizards.isAlive(model: Model): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil
		and humanoid.Health > 0
		and humanoid:GetState() ~= Enum.HumanoidStateType.Dead
		and model.Parent ~= nil
end

-- Still in the raid: a raider (MatchService's "InRaid"), or anyone standing in
-- the ruin when no round is running (Studio). Stand-ins are always in.
function Wizards.isActive(model: Model): boolean
	local player = Players:GetPlayerFromCharacter(model)
	if not player then
		return model:GetAttribute("Wizard") == true
	end
	if player:GetAttribute("InRaid") == true then
		return true
	end
	local root = Wizards.rootOf(model)
	return root ~= nil and RuinService:GetCellAt(root.Position) ~= nil
end

function Wizards.all(): { Model }
	local list: { Model } = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			table.insert(list, character)
		end
	end
	for _, instance in CollectionService:GetTagged(Wizards.StandInTag) do
		if instance:IsA("Model") and instance:IsDescendantOf(workspace) then
			table.insert(list, instance)
		end
	end
	return list
end

function Wizards.info(model: Model): WizardInfo
	return {
		Id = idOf(model),
		Squad = CombatService:SquadOf(model),
		Alive = Wizards.isAlive(model),
		Downed = model:GetAttribute("Downed") == true,
		Active = Wizards.isActive(model),
	}
end

function Wizards.livingSquadmates(model: Model): number
	local infos: { WizardInfo } = {}
	for _, other in Wizards.all() do
		table.insert(infos, Wizards.info(other))
	end
	return DeathRules.livingSquadmates(Wizards.info(model), infos)
end

-- Every wizard who shares `model`'s squad (for "your squadmate is down" notices).
function Wizards.squadPlayers(model: Model): { Player }
	local squad = CombatService:SquadOf(model)
	local list: { Player } = {}
	if squad == nil then
		return list
	end
	for _, player in Players:GetPlayers() do
		if player.Character ~= model and player:GetAttribute("SquadId") == squad then
			table.insert(list, player)
		end
	end
	return list
end

-- The 4 spells a wizard has equipped right now ("" = empty slot).
function Wizards.loadoutOf(model: Model): { string }
	local player = Players:GetPlayerFromCharacter(model)
	if player then
		return CombatService:GetLoadout(player)
	end
	local loadout: { string } = {}
	local raw = model:GetAttribute("Loadout")
	if type(raw) == "string" then
		for spellId in string.gmatch(raw, "[^,]+") do
			if SpellsConfig.get(spellId) then
				table.insert(loadout, spellId)
			end
		end
	end
	return loadout
end

return Wizards
