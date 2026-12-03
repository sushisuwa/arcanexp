--!strict
-- Studio-only playtest hooks. Does nothing in a live game.
--
-- Studio's command bar runs in a separate script context with its own copies
-- of modules, so it can't reach CombatService's live state directly. This
-- exposes a BindableFunction it can invoke instead:
--   ServerScriptService.ArcaneServerDebug:Invoke("damage", character, amount)
--   ServerScriptService.ArcaneServerDebug:Invoke("npcCast", npcModel, spellId, aimPoint)
--     (casts a projectile or lunge spell from an NPC, e.g. a dummy fireballing the player;
--      a lunge returns how many it hit)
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
-- Persistence and the Tower (milestone 8):
--   ServerScriptService.ArcaneServerDebug:Invoke("profile", player)   -> { Backend, Data } (saved data, identities included)
--   ServerScriptService.ArcaneServerDebug:Invoke("rejoin", player)    (save + release + load again, like leaving and rejoining)
--   ServerScriptService.ArcaneServerDebug:Invoke("stashAdd", player, kind, opts?)
--     (opts = { Rarity, SpellId, ItemId, Count, Identity = "StaffCore" | "Trinket" | "Research" | "Aether" | "Cursed" })
--   ServerScriptService.ArcaneServerDebug:Invoke("aether", player, amount)    (sets the balance)
--   ServerScriptService.ArcaneServerDebug:Invoke("forgetSpell", player, spellId)
--   ServerScriptService.ArcaneServerDebug:Invoke("resetProfile", player)
--   ServerScriptService.ArcaneServerDebug:Invoke("toStation", player, "Stash" | "Wardrobe" | "Altar" | "Desk")
--   ServerScriptService.ArcaneServerDebug:Invoke("tower", player, action, a)  -> (ok, message), as if the client asked

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local Projectiles = require(script.Parent.Parent.Combat.Projectiles)
local Lunge = require(script.Parent.Parent.Combat.Lunge)
local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)
local EnemyService = require(script.Parent.EnemyService)
local MatchService = require(script.Parent.MatchService)
local ExtractionService = require(script.Parent.ExtractionService)
local RuinService = require(script.Parent.RuinService)
local DeathService = require(script.Parent.DeathService)
local TowerService = require(script.Parent.TowerService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local PlayerData = require(script.Parent.Parent.Data.PlayerData)
local StashRules = require(ReplicatedStorage.Shared.Tower.StashRules)
local LootRoller = require(ReplicatedStorage.Shared.Loot.LootRoller)
local SeededRandom = require(ReplicatedStorage.Shared.SeededRandom)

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
		elseif command == "profile" and isPlayer then
			return { Backend = PlayerData.backend(), Data = PlayerData.get(a) }
		elseif command == "rejoin" and isPlayer then
			return PlayerDataService:Rejoin(a)
		elseif command == "stashAdd" and isPlayer and type(b) == "string" then
			local data = PlayerData.get(a)
			if not data then
				return false
			end
			local opts = if type(c) == "table" then c else {}
			local entry: any = {
				Id = data.NextItemId,
				Kind = b,
				Count = opts.Count or 1,
				Rarity = opts.Rarity,
				SpellId = opts.SpellId,
				ItemId = opts.ItemId,
			}
			data.NextItemId += 1
			if b == "Relic" then
				entry.Rarity = entry.Rarity or "Rare"
				local identity = LootRoller.rollIdentity(SeededRandom.new(math.random(1, 2 ^ 30)), entry.Rarity)
				if type(opts.Identity) == "string" then
					identity.Kind = opts.Identity
					if (opts.Identity == "StaffCore" or opts.Identity == "Trinket") and not identity.ItemId then
						identity.ItemId = opts.ItemId or (if opts.Identity == "StaffCore" then "EmberCore" else "MendersCharm")
					end
				end
				if opts.ItemId then
					identity.ItemId = opts.ItemId
				end
				entry.ItemId = nil
				entry.Identity = identity
			elseif b == "SpellPage" then
				entry.SpellId = entry.SpellId or "Fireball"
				entry.Charges = 3
			elseif (b == "StaffCore" or b == "Trinket") then
				entry.Rarity = entry.Rarity or "Rare"
				entry.ItemId = entry.ItemId or (if b == "StaffCore" then "EmberCore" else "MendersCharm")
			end
			StashRules.addEntry(data.Stash, entry, nil)
			PlayerData.save(a)
			PlayerData.changed(a)
			return entry.Id
		elseif command == "aether" and isPlayer and type(b) == "number" then
			local data = PlayerData.get(a)
			if data then
				data.Aether = math.max(0, math.floor(b))
				PlayerData.save(a)
				PlayerData.changed(a)
				return data.Aether
			end
			return false
		elseif command == "forgetSpell" and isPlayer and type(b) == "string" then
			local data = PlayerData.get(a)
			local index = data and table.find(data.KnownSpells, b)
			if data and index then
				table.remove(data.KnownSpells, index)
				local slot = table.find(data.Spells, b)
				if slot then
					data.Spells[slot] = ""
				end
				CombatService:SetLoadout(a, data.Spells)
				PlayerData.save(a)
				PlayerData.changed(a)
				return true
			end
			return false
		elseif command == "resetProfile" and isPlayer then
			local data = PlayerData.get(a)
			if not data then
				return false
			end
			local fresh = StashRules.newProfile()
			for key in data :: any do
				(data :: any)[key] = nil
			end
			for key, value in fresh :: any do
				(data :: any)[key] = value
			end
			PlayerData.save(a)
			PlayerData.changed(a)
			return true
		elseif command == "toStation" and isPlayer and type(b) == "string" then
			local station = TowerService:GetStations()[b :: any]
			local character = a.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not (station and root and root:IsA("BasePart")) then
				return false
			end
			-- Stand a few studs out from the station's front, facing it.
			local target = station.Model:GetPivot().Position
			local away = station.Point - Vector3.new(target.X, station.Point.Y, target.Z)
			local at = station.Point + Vector3.new(0, 3, 0) + (if away.Magnitude > 0.1 then away.Unit * 3 else Vector3.zero)
			local model = character :: Model
			model:PivotTo(CFrame.lookAt(at, Vector3.new(target.X, at.Y, target.Z)))
			return true
		elseif command == "tower" and isPlayer and type(b) == "string" then
			return TowerService:Act(a, b, c, nil)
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
			if not (spell and (spell.Projectile or spell.Lunge) and root and root:IsA("BasePart")) then
				return false
			end
			local origin = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
			local direction = SpellMath.aimDirection(origin, c, (c - root.Position))
			local source: Types.DamageSource = { AttackerCharacter = a, SpellId = spell.Id, Kind = "Enemy" }
			if spell.Lunge then
				local _, hits = Lunge.strike(spell.Lunge, source, origin, direction)
				return #hits
			end
			Projectiles.spawn(spell, source, origin, direction, 0)
			return true
		end
		return false
	end
	bridge.Parent = ServerScriptService
end

return DebugService
