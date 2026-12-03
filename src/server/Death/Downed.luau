--!strict
--[[
	Downed: the downed state and reviving (design doc: Death and risk > Downed state).

	- A lethal hit on a wizard who has a squadmate still standing in the raid
	  knocks them down instead (Damage calls Downed.tryDown). Solo wizards die.
	- Downed: the body goes limp (ragdoll), health drops to DownedHealth, and a
	  20 s bleed-out timer runs. Downed wizards can't cast, loot or channel, and
	  enemies ignore them. Another lethal hit finishes them.
	- A squadmate holds F on the body for 4 s to revive them with 30 HP.
	- They die when the timer runs out, or as soon as no squadmate is left standing.

	Replicated: character attributes Downed, DownedEndsAt (server time) and the
	"DownedWizard" tag (clients draw the bleed-out timer). The revive prompt is
	tagged "RevivePrompt" with a SquadId attribute; clients only show it to that squad.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)
local Types = require(ReplicatedStorage.Shared.Types)

local Services = script.Parent.Parent.Services
local CombatService = require(Services.CombatService)
local Wizards = require(script.Parent.Wizards)
local Holds = require(script.Parent.Holds)
local Notify = require(script.Parent.Notify)

type DamageSource = Types.DamageSource

type Entry = {
	Character: Model,
	EndsAt: number,
	Source: DamageSource,
	Prompt: ProximityPrompt,
	Hold: Holds.Tracker,
	Connections: { RBXScriptConnection },
}

local DOWNED_TAG = "DownedWizard"
local PROMPT_TAG = "RevivePrompt"

local Downed = {
	Tag = DOWNED_TAG,
	PromptTag = PROMPT_TAG,
}

local entries: { [Model]: Entry } = {}

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function cleanup(entry: Entry)
	if entries[entry.Character] ~= entry then
		return
	end
	entries[entry.Character] = nil
	for _, connection in entry.Connections do
		connection:Disconnect()
	end
	entry.Prompt:Destroy()
	if entry.Character.Parent then
		CollectionService:RemoveTag(entry.Character, DOWNED_TAG)
	end
end

local function canRevive(reviver: Model?, entry: Entry): boolean
	if not (reviver and Wizards.isAlive(reviver)) then
		return false
	end
	if reviver:GetAttribute("Downed") == true or reviver:GetAttribute("Ragdolled") == true then
		return false
	end
	if not CombatService:IsFriendly(reviver, entry.Character) then
		return false -- only squadmates can revive (DOC)
	end
	local a, b = Wizards.rootOf(reviver), Wizards.torsoOf(entry.Character)
	if not (a and b) then
		return false
	end
	return (a.Position - b.Position).Magnitude <= DeathConfig.Downed.PromptDistance + DeathConfig.Body.DistanceSlack
end

local function revive(entry: Entry, by: Player?)
	local character = entry.Character
	cleanup(entry)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (humanoid and humanoid.Health > 0) then
		return
	end
	character:SetAttribute("Downed", nil)
	character:SetAttribute("DownedEndsAt", nil)
	humanoid.Health = math.min(humanoid.MaxHealth, DeathConfig.Downed.ReviveHealth)
	CombatService:StandUp(character)
	local name = Wizards.nameOf(character)
	print(`[DeathService] {name} was revived{if by then ` by {by.DisplayName}` else ""}`)
	Notify.send(Wizards.playerOf(character), { Kind = "Revived", Name = if by then by.DisplayName else nil })
	Notify.send(by, { Kind = "RevivedMate", Name = name })
end

local function buildPrompt(character: Model): ProximityPrompt
	local torso = Wizards.torsoOf(character)
	local anchor = Instance.new("Attachment")
	anchor.Name = "RevivePromptAnchor"
	anchor.Parent = torso
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Revive"
	prompt.ActionText = "Revive"
	prompt.ObjectText = Wizards.nameOf(character)
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = DeathConfig.Downed.ReviveHold
	prompt.MaxActivationDistance = DeathConfig.Downed.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("SquadId", CombatService:SquadOf(character))
	CollectionService:AddTag(prompt, PROMPT_TAG)
	prompt.Parent = anchor
	-- The prompt goes when the downed state ends.
	prompt.Destroying:Connect(function()
		if anchor.Parent then
			anchor:Destroy()
		end
	end)
	return prompt
end

local function enter(character: Model, source: DamageSource)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	humanoid.Health = DeathConfig.Downed.DownedHealth
	local endsAt = now() + DeathConfig.Downed.Duration
	character:SetAttribute("Downed", true)
	character:SetAttribute("DownedEndsAt", endsAt)
	CollectionService:AddTag(character, DOWNED_TAG)
	CombatService:KnockDown(character)

	local prompt = buildPrompt(character)
	local entry: Entry = {
		Character = character,
		EndsAt = endsAt,
		Source = source,
		Prompt = prompt,
		Hold = Holds.track(prompt),
		Connections = {},
	}
	entries[character] = entry
	table.insert(entry.Connections, prompt.Triggered:Connect(function(player: Player)
		if entries[character] ~= entry then
			return
		end
		if not Holds.consume(entry.Hold, player) then
			return
		end
		if canRevive(player.Character, entry) then
			revive(entry, player)
		end
	end))
	table.insert(entry.Connections, humanoid.Died:Connect(function()
		cleanup(entry)
	end))

	local name = Wizards.nameOf(character)
	print(`[DeathService] {name} is down ({DeathConfig.Downed.Duration} s to revive)`)
	Notify.send(Wizards.playerOf(character), { Kind = "Downed" })
	for _, mate in Wizards.squadPlayers(character) do
		Notify.send(mate, { Kind = "MateDowned", Name = name })
	end
end

-- Damage's down handler: true if `victim` went down instead of dying.
function Downed.tryDown(victim: Model, source: DamageSource): boolean
	if not CombatService:IsWizard(victim) or not Wizards.isActive(victim) then
		return false
	end
	local outcome = DeathRules.lethalOutcome(victim:GetAttribute("Downed") == true, Wizards.livingSquadmates(victim))
	if outcome ~= "Down" then
		return false
	end
	enter(victim, source)
	return true
end

-- Bleed-out and "no squadmate left" checks (DeathService runs this every CheckInterval).
function Downed.step()
	local t = now()
	for character, entry in entries do
		if not Wizards.isAlive(character) then
			cleanup(entry)
			continue
		end
		local outcome = DeathRules.downedOutcome(t, entry.EndsAt, Wizards.livingSquadmates(character))
		if outcome ~= "Stay" then
			cleanup(entry)
			print(`[DeathService] {Wizards.nameOf(character)} {if outcome == "BleedOut" then "bled out" else "died: no squadmate left standing"}`)
			Notify.send(Wizards.playerOf(character), { Kind = "BledOut" })
			CombatService:Kill(character, entry.Source)
		end
	end
end

function Downed.isDowned(character: Model): boolean
	return entries[character] ~= nil
end

-- Studio debug: revive without a squadmate holding F.
function Downed.forceRevive(character: Model): boolean
	local entry = entries[character]
	if not entry then
		return false
	end
	revive(entry, nil)
	return true
end

function Downed.list(): { { Name: string, Left: number } }
	local list = {}
	local t = now()
	for character, entry in entries do
		table.insert(list, { Name = Wizards.nameOf(character), Left = entry.EndsAt - t })
	end
	return list
end

return Downed
