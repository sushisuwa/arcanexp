--!strict
-- The single path all damage and healing goes through, so wards, spawn
-- protection and friendly fire are applied the same way for spells, enemies
-- and the environment. CombatService re-exports these for other services.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Signal)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)
local Ward = require(script.Parent.Ward)
local Modifiers = require(script.Parent.Modifiers)

type DamageSource = Types.DamageSource

-- Called when a hit would take a victim to 0 HP. Return true if the victim was
-- downed instead of killed (DeathService sets their health); false lets them die.
export type DownHandler = (victim: Model, source: DamageSource) -> boolean

local Damage = {}

local downHandler: DownHandler? = nil
local pvpEnabled = true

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

-- A wizard is a player's character, or (Studio playtests only) a stand-in model
-- with the "Wizard" attribute that DebugService spawns as a second player.
function Damage.isWizard(model: Model): boolean
	return Players:GetPlayerFromCharacter(model) ~= nil or model:GetAttribute("Wizard") == true
end

-- A wizard's squad: the player's "SquadId" attribute (MatchService sets it), or
-- the stand-in model's own "SquadId" attribute.
function Damage.squadOf(model: Model): string?
	local player = Players:GetPlayerFromCharacter(model)
	local squad = if player then player:GetAttribute("SquadId") else model:GetAttribute("SquadId")
	return if type(squad) == "string" then squad else nil
end

-- Friendly fire is off within a squad (design doc). NPCs never share a squad
-- with players, and the ruin's enemies (models with the "Enemy" attribute)
-- never hurt each other.
function Damage.isFriendly(a: Model, b: Model): boolean
	if a:GetAttribute("Enemy") == true and b:GetAttribute("Enemy") == true then
		return true
	end
	if not (Damage.isWizard(a) and Damage.isWizard(b)) then
		return false
	end
	local squadA = Damage.squadOf(a)
	return squadA ~= nil and squadA == Damage.squadOf(b)
end

-- Can `source` hurt `victim` at all? Self, squadmates and protected wizards
-- can't be hit, and in a PvE raid wizards can't hurt each other.
function Damage.canDamage(victim: Model, source: DamageSource): boolean
	if victim:GetAttribute("Invulnerable") == true then
		return false -- Studio playtests use this to keep a test wizard alive
	end
	if victim:GetAttribute("SpawnProtected") == true then
		return false -- DOC: 15 s of spawn protection (DeathService)
	end
	local attacker = source.AttackerCharacter
	if attacker then
		if attacker == victim then
			return false
		end
		if Damage.isFriendly(attacker, victim) then
			return false
		end
		if not DeathRules.canHurt(pvpEnabled, Damage.isWizard(attacker), Damage.isWizard(victim)) then
			return false
		end
	end
	return true
end

-- DeathService decides whether a lethal hit downs a wizard instead (milestone 7).
function Damage.setDownHandler(handler: DownHandler?)
	downHandler = handler
end

-- MatchService turns PvP off for PvE raids.
function Damage.setPvPEnabled(enabled: boolean)
	pvpEnabled = enabled
end

function Damage.isPvPEnabled(): boolean
	return pvpEnabled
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
	if source.Kind == "Spell" then
		amount *= Modifiers.spellDamage(source.Attacker) -- staff core (milestone 8)
	end
	local through = Ward.absorb(victim, amount)
	if through <= 0 then
		return 0
	end
	local before = humanoid.Health
	if before - through <= 0 and downHandler and victim:GetAttribute("Downed") ~= true then
		-- A lethal hit on a wizard with a squadmate standing knocks them down instead.
		local ok, downed = pcall(downHandler, victim, source)
		if not ok then
			warn(`[Damage] down handler failed: {downed}`)
		elseif downed then
			Damage.Damaged:Fire(victim, before, source)
			return before
		end
	end
	humanoid.Health = math.max(0, before - through)
	local dealt = before - humanoid.Health
	Damage.Damaged:Fire(victim, dealt, source)
	if humanoid.Health <= 0 then
		Damage.Killed:Fire(victim, source)
	end
	return dealt
end

-- Kills outright, ignoring wards, protection and the downed state (Unraveling
-- collapse, 12:00 wipe, bleeding out).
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
