--!strict
-- Studio-only playtest hooks. Does nothing in a live game.
--
-- Studio's command bar runs in a separate script context with its own copies
-- of modules, so it can't reach CombatService's live state directly. This
-- exposes a BindableFunction it can invoke instead:
--   ServerScriptService.ArcaneServerDebug:Invoke("damage", character, amount)
--   ServerScriptService.ArcaneServerDebug:Invoke("npcCast", npcModel, spellId, aimPoint)
--     (fires a projectile spell from an NPC, e.g. a dummy fireballing the player)
--   ServerScriptService.ArcaneServerDebug:Invoke("give", player, kind, rarityOrCount)
--     (puts an item straight in the bag, e.g. "Relic", "Rare" or "AetherShards", 20)
--   ServerScriptService.ArcaneServerDebug:Invoke("bag", player)    -> { Slots, Resonance, Tier }
--   ServerScriptService.ArcaneServerDebug:Invoke("emptyBag", player)
--   ServerScriptService.ArcaneServerDebug:Invoke("aura", model, tierId)
--     (puts the Resonance aura on any model, e.g. a dummy behind a wall)
--   ServerScriptService.ArcaneServerDebug:Invoke("spawnEnemy", kind, floorPoint, facing?)
--     (kind = "AnimatedArmor" | "ArcaneWisp" | "Mimic"; returns the model)
--   ServerScriptService.ArcaneServerDebug:Invoke("enemies")       -> { EnemyInfo } (state, target, health...)
--   ServerScriptService.ArcaneServerDebug:Invoke("clearEnemies")
--   ServerScriptService.ArcaneServerDebug:Invoke("match")          -> MatchService:GetState()
--   ServerScriptService.ArcaneServerDebug:Invoke("queue", player, true|false)
--   ServerScriptService.ArcaneServerDebug:Invoke("startRaid", timeScale?)  (queues everyone, skips the countdown)
--   ServerScriptService.ArcaneServerDebug:Invoke("endRaid")        (jump to results)
--   ServerScriptService.ArcaneServerDebug:Invoke("extract", player, exitKind)  (force an extraction)
--   ServerScriptService.ArcaneServerDebug:Invoke("stash", player)  -> { BagItem }
--   ServerScriptService.ArcaneServerDebug:Invoke("raidTime")      -> raid-clock seconds
-- Death, PvP and page theft (milestone 7):
--   ServerScriptService.ArcaneServerDebug:Invoke("spawnWizard", floorPoint, squadOf, items?)
--     (a stand-in second wizard; squadOf = a Player to join their squad, or a squad
--      id string such as "rival"; items = { BagItem } it drops when it dies)
--   ServerScriptService.ArcaneServerDebug:Invoke("bodies")        -> bodies and their bags
--   ServerScriptService.ArcaneServerDebug:Invoke("downed")        -> who is down and for how long
--   ServerScriptService.ArcaneServerDebug:Invoke("revive", character)
--   ServerScriptService.ArcaneServerDebug:Invoke("protect", player)  (spawn protection now)
--   ServerScriptService.ArcaneServerDebug:Invoke("raidMode", "PvP" | "PvE")
--   ServerScriptService.ArcaneServerDebug:Invoke("squad", player, squadId)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local Projectiles = require(script.Parent.Parent.Combat.Projectiles)
local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)
local EnemyService = require(script.Parent.EnemyService)
local MatchService = require(script.Parent.MatchService)
local ExtractionService = require(script.Parent.ExtractionService)
local RuinService = require(script.Parent.RuinService)
local DeathService = require(script.Parent.DeathService)

local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")

-- A stand-in for a second player: an R15 wizard the death rules treat like one.
local function spawnStandIn(floorPoint: Vector3, squadOf: any, items: any): Model?
	local description = Instance.new("HumanoidDescription")
	local skin = Color3.fromRGB(234, 184, 146)
	description.HeadColor = skin
	description.LeftArmColor = skin
	description.RightArmColor = skin
	description.TorsoColor = Color3.fromRGB(60, 40, 110)
	description.LeftLegColor = Color3.fromRGB(40, 30, 60)
	description.RightLegColor = Color3.fromRGB(40, 30, 60)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not (ok and model) then
		warn(`[Debug] couldn't build a stand-in wizard: {model}`)
		return nil
	end
	local squad = if typeof(squadOf) == "Instance" and squadOf:IsA("Player") then squadOf:GetAttribute("SquadId") else squadOf
	local rival = squad == nil or (typeof(squadOf) ~= "Instance")
	model.Name = if rival then "Rival Wizard" else "Squadmate"
	model:SetAttribute("Wizard", true)
	model:SetAttribute("DisplayName", model.Name)
	model:SetAttribute("SquadId", if type(squad) == "string" then squad else "rival")
	model:SetAttribute("Loadout", table.concat(SpellsConfig.DefaultLoadout, ","))
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.MaxHealth = SpellsConfig.Health.Max
		humanoid.Health = SpellsConfig.Health.Max
		humanoid.RequiresNeck = false
		humanoid.BreakJointsOnDeath = false
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	end
	model:PivotTo(CFrame.new(floorPoint + Vector3.new(0, 3, 0)))
	model.Parent = workspace
	if type(items) == "table" then
		DeathService:SetStandInBag(model, items)
	end
	CollectionService:AddTag(model, "StandInWizard")
	return model
end

local DebugService = {
	Priority = 100,
}

function DebugService:Start()
	if not RunService:IsStudio() then
		return
	end
	local bridge = Instance.new("BindableFunction")
	bridge.Name = "ArcaneServerDebug"
	bridge.OnInvoke = function(command: string, a: any, b: any, c: any): any
		local isPlayer = typeof(a) == "Instance" and a:IsA("Player")
		if command == "give" and isPlayer and type(b) == "string" then
			local item: any = { Uid = 0, Kind = b, Count = if type(c) == "number" then c else 1 }
			if b == "Relic" then
				item.Rarity = if type(c) == "string" then c else "Common"
				item.Count = 1
			elseif b == "SpellPage" then
				item.SpellId = if type(c) == "string" then c else "Fireball"
				item.Charges = 3
				item.Count = 1
			end
			return LootService:GiveItem(a, item)
		elseif command == "bag" and isPlayer then
			local tier = LootService:GetTier(a)
			return { Slots = LootService:GetBag(a), Resonance = LootService:GetResonance(a), Tier = tier.Id }
		elseif command == "emptyBag" and isPlayer then
			return #LootService:TakeAll(a)
		elseif command == "aura" and typeof(a) == "Instance" and a:IsA("Model") and type(b) == "string" then
			LootService:DebugSetAura(a, b)
			return true
		elseif command == "spawnEnemy" and type(a) == "string" and typeof(b) == "Vector3" then
			return EnemyService:SpawnEnemy(a :: any, b, { Facing = if typeof(c) == "Vector3" then c else nil })
		elseif command == "enemies" then
			return EnemyService:GetEnemies()
		elseif command == "clearEnemies" then
			EnemyService:ClearEnemies()
			return true
		elseif command == "match" then
			return MatchService:GetState()
		elseif command == "queue" and isPlayer then
			MatchService:SetQueued(a, b ~= false)
			return true
		elseif command == "startRaid" then
			return MatchService:StartRaidNow(if type(a) == "number" then a else nil)
		elseif command == "endRaid" then
			return MatchService:EndRaidNow()
		elseif command == "extract" and isPlayer and type(b) == "string" then
			ExtractionService:ForceExtract(a, b :: any)
			return true
		elseif command == "stash" and isPlayer then
			return ExtractionService:GetStash(a)
		elseif command == "raidTime" then
			return RuinService:GetRaidTime()
		elseif command == "spawnWizard" and typeof(a) == "Vector3" then
			return spawnStandIn(a, b, c)
		elseif command == "bodies" then
			return DeathService:GetBodies()
		elseif command == "downed" then
			return DeathService:GetDowned()
		elseif command == "revive" and typeof(a) == "Instance" and a:IsA("Model") then
			return DeathService:ForceRevive(a)
		elseif command == "protect" and isPlayer then
			DeathService:Protect(a)
			return true
		elseif command == "raidMode" and type(a) == "string" then
			return MatchService:SetRaidMode(a :: any)
		elseif command == "squad" and isPlayer and type(b) == "string" then
			a:SetAttribute("SquadId", b)
			return true
		elseif command == "damage" and typeof(a) == "Instance" and a:IsA("Model") and type(b) == "number" then
			return CombatService:ApplyDamage(a, b, { Kind = "Script" })
		elseif command == "npcCast" and typeof(a) == "Instance" and a:IsA("Model") and type(b) == "string" and typeof(c) == "Vector3" then
			local spell = SpellsConfig.get(b)
			local root = a:FindFirstChild("HumanoidRootPart")
			if not (spell and spell.Projectile and root and root:IsA("BasePart")) then
				return false
			end
			local origin = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
			local direction = SpellMath.aimDirection(origin, c, (c - root.Position))
			local source: Types.DamageSource = { AttackerCharacter = a, SpellId = spell.Id, Kind = "Enemy" }
			Projectiles.spawn(spell, source, origin, direction, 0)
			return true
		end
		return false
	end
	bridge.Parent = ServerScriptService
end

return DebugService
