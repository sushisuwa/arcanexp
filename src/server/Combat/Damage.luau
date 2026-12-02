--!strict
-- The single path all damage and healing goes through, so wards, spawn
-- protection and friendly fire are applied the same way for spells, enemies
-- and the environment. CombatService re-exports these for other services.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local Ward = require(script.Parent.Ward)

type DamageSource = Types.DamageSource

local Damage = {}

-- (victim character, damage that reached health, source)
Damage.Damaged = Signal.new() :: Signal.Signal<Model, number, DamageSource>
-- (victim character, source of the killing blow)
Damage.Killed = Signal.new() :: Signal.Signal<Model, DamageSource>

local function aliveHumanoid(character: Model): Humanoid?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead then
		return humanoid
	end
	return nil
end

-- The character Model a hit part belongs to (limbs, accessory handles...), or nil.
function Damage.characterFromPart(part: Instance): Model?
	local current = part.Parent
	while current and current ~= workspace do
		if current:IsA("Model") and current:FindFirstChildOfClass("Humanoid") then
			return current
		end
		current = current.Parent
	end
	return nil
end

-- Friendly fire is off within a squad (design doc). MatchService will set a
-- "SquadId" attribute on players when squads exist (milestone 6/7); until then
-- everyone is an enemy. NPCs never share a squad with players, and the ruin's
-- enemies (models with the "Enemy" attribute) never hurt each other.
function Damage.isFriendly(a: Model, b: Model): boolean
	if a:GetAttribute("Enemy") == true and b:GetAttribute("Enemy") == true then
		return true
	end
	local playerA = Players:GetPlayerFromCharacter(a)
	local playerB = Players:GetPlayerFromCharacter(b)
	if not (playerA and playerB) then
		return false
	end
	local squadA = playerA:GetAttribute("SquadId")
	return squadA ~= nil and squadA == playerB:GetAttribute("SquadId")
end

-- Can `source` hurt `victim` at all? Self, squadmates and protected players can't be hit.
function Damage.canDamage(victim: Model, source: DamageSource): boolean
	if victim:GetAttribute("Invulnerable") == true then
		return false -- spawn protection (milestone 7) sets this
	end
	local attacker = source.AttackerCharacter
	if attacker then
		if attacker == victim then
			return false
		end
		if Damage.isFriendly(attacker, victim) then
			return false
		end
	end
	return true
end

-- Deals `amount` damage. Wards soak it first. Returns damage that reached health.
function Damage.apply(victim: Model, amount: number, source: DamageSource): number
	if amount <= 0 then
		return 0
	end
	local humanoid = aliveHumanoid(victim)
	if not humanoid or not Damage.canDamage(victim, source) then
		return 0
	end
	local through = Ward.absorb(victim, amount)
	if through <= 0 then
		return 0
	end
	local before = humanoid.Health
	humanoid.Health = math.max(0, before - through)
	local dealt = before - humanoid.Health
	Damage.Damaged:Fire(victim, dealt, source)
	if humanoid.Health <= 0 then
		Damage.Killed:Fire(victim, source)
	end
	return dealt
end

-- Kills outright, ignoring wards and protection (Unraveling collapse, 12:00 wipe).
function Damage.kill(victim: Model, source: DamageSource?)
	local humanoid = aliveHumanoid(victim)
	if not humanoid then
		return
	end
	humanoid.Health = 0
	Damage.Killed:Fire(victim, source or { Kind = "Environment" })
end

-- Healing Draught: heals `total` over `duration` seconds in small ticks.
-- Stops early if the target dies.
function Damage.healOverTime(victim: Model, total: number?, duration: number?)
	local healTotal = total or SpellsConfig.Health.DraughtHeal
	local healDuration = duration or SpellsConfig.Health.DraughtDuration
	local tickRate = SpellsConfig.Health.DraughtTickRate
	local ticks = math.max(1, math.floor(healDuration / tickRate + 0.5))
	local perTick = healTotal / ticks
	task.spawn(function()
		for _ = 1, ticks do
			task.wait(tickRate)
			local humanoid = aliveHumanoid(victim)
			if not humanoid then
				return
			end
			humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + perTick)
		end
	end)
end

return Damage
