--!strict
-- The DOC state machine: Idle -> Alert -> Chase -> Attack -> back to Idle when
-- the target is lost for 6 seconds; Mimics stay hidden until revealed; Wisps flee when hit.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local Shared = ReplicatedStorage.Shared
local EnemyTypes = require(Shared.EnemyTypes)
local EnemiesConfig = require(Shared.Config.Enemies)
local StateMachine = require(Shared.Enemies.EnemyStateMachine)

type Senses = EnemyTypes.Senses

local Behaviour = EnemiesConfig.Behaviour
local PLAYER = "player-1" -- stands in for a Player
local OTHER = "player-2"

local function def(kind: string): EnemyTypes.EnemyDef
	local d = EnemiesConfig.get(kind)
	assert(d, kind)
	return d
end

local function senses(now: number, fields: { [string]: any }?): Senses
	local s: Senses = {
		Now = now,
		Noticed = nil,
		TargetSensed = true,
		TargetInLeash = true,
		TargetAlive = true,
		InAttackRange = false,
		Revealed = nil,
	}
	if fields then
		for key, value in fields do
			(s :: any)[key] = value
		end
	end
	return s
end

-- Drives an Armor brain from Idle to Chase on PLAYER at time `t`.
local function chasing(t0: number): (EnemyTypes.Brain, EnemyTypes.EnemyDef)
	local armor = def("AnimatedArmor")
	local brain = StateMachine.newBrain(t0)
	StateMachine.step(brain, armor, senses(t0, { Noticed = PLAYER }), Behaviour)
	StateMachine.step(brain, armor, senses(t0 + Behaviour.AlertDuration), Behaviour)
	return brain, armor
end

local cases: { Harness.Case } = {
	{
		name = "Idle -> Alert when it notices a player, -> Chase after the alert pause",
		run = function(t)
			local armor = def("AnimatedArmor")
			local brain = StateMachine.newBrain(0)
			t.equal(brain.State, "Idle")
			StateMachine.step(brain, armor, senses(0.1), Behaviour)
			t.equal(brain.State, "Idle", "nobody noticed")
			StateMachine.step(brain, armor, senses(0.2, { Noticed = PLAYER }), Behaviour)
			t.equal(brain.State, "Alert")
			t.equal(brain.Target, PLAYER)
			StateMachine.step(brain, armor, senses(0.2 + Behaviour.AlertDuration * 0.5), Behaviour)
			t.equal(brain.State, "Alert", "still pausing")
			StateMachine.step(brain, armor, senses(0.2 + Behaviour.AlertDuration), Behaviour)
			t.equal(brain.State, "Chase")
		end,
	},
	{
		name = "Chase -> Attack in range; a committed swing ends only when the attack code says so",
		run = function(t)
			local brain, armor = chasing(0)
			StateMachine.step(brain, armor, senses(2, { InAttackRange = true }), Behaviour)
			t.equal(brain.State, "Attack")
			StateMachine.step(brain, armor, senses(2.5, { InAttackRange = false }), Behaviour)
			t.equal(brain.State, "Attack", "a swing isn't cancelled by the target stepping back")
			StateMachine.finishAttack(brain)
			StateMachine.step(brain, armor, senses(3.5), Behaviour)
			t.equal(brain.State, "Chase")
		end,
	},
	{
		name = "back to Idle only after the target is lost for 6 seconds",
		run = function(t)
			local brain, armor = chasing(0)
			local lostAt = 1
			StateMachine.step(brain, armor, senses(lostAt), Behaviour) -- last seen here
			local lost = { TargetSensed = false }
			StateMachine.step(brain, armor, senses(lostAt + 3, lost), Behaviour)
			t.equal(brain.State, "Chase", "3 s")
			StateMachine.step(brain, armor, senses(lostAt + 5.9, lost), Behaviour)
			t.equal(brain.State, "Chase", "5.9 s")
			StateMachine.step(brain, armor, senses(lostAt + 6, lost), Behaviour)
			t.equal(Behaviour.LoseTargetAfter, 6, "DOC value")
			t.equal(brain.State, "Idle", "6 s")
			t.equal(brain.Target, nil)
		end,
	},
	{
		name = "seeing the target again resets the 6-second timer",
		run = function(t)
			local brain, armor = chasing(0)
			local lost = { TargetSensed = false }
			StateMachine.step(brain, armor, senses(4, lost), Behaviour)
			StateMachine.step(brain, armor, senses(5, {}), Behaviour) -- seen again
			StateMachine.step(brain, armor, senses(10.9, lost), Behaviour)
			t.equal(brain.State, "Chase")
		end,
	},
	{
		name = "a target outside the leash counts as lost",
		run = function(t)
			local brain, armor = chasing(0)
			local outside = { TargetInLeash = false }
			StateMachine.step(brain, armor, senses(1, outside), Behaviour)
			StateMachine.step(brain, armor, senses(1 + 6, outside), Behaviour)
			t.equal(brain.State, "Idle")
		end,
	},
	{
		name = "a dead target ends the hunt at once",
		run = function(t)
			local brain, armor = chasing(0)
			StateMachine.step(brain, armor, senses(1, { TargetAlive = false }), Behaviour)
			t.equal(brain.State, "Idle")
		end,
	},
	{
		name = "Mimic: stays disguised whatever it notices, reveals on Revealed",
		run = function(t)
			local mimic = def("Mimic")
			local brain = StateMachine.newBrain(0, true)
			t.equal(brain.State, "Dormant")
			StateMachine.step(brain, mimic, senses(1, { Noticed = PLAYER, InAttackRange = true }), Behaviour)
			t.equal(brain.State, "Dormant", "noticing rules don't wake it")
			StateMachine.step(brain, mimic, senses(2, { Revealed = OTHER }), Behaviour)
			t.equal(brain.State, "Alert")
			t.equal(brain.Target, OTHER, "it goes for whoever woke it")
			t.equal(mimic.Lunge and mimic.Lunge.RevealDistance, 6, "DOC: 6 studs")
		end,
	},
	{
		name = "Mimic: being shot while disguised wakes it",
		run = function(t)
			local mimic = def("Mimic")
			local brain = StateMachine.newBrain(0, true)
			StateMachine.onHit(brain, mimic, PLAYER, 1, Behaviour)
			t.equal(brain.State, "Alert")
			t.equal(brain.Target, PLAYER)
		end,
	},
	{
		name = "Wisp: flees when hit, then comes back for the attacker",
		run = function(t)
			local wisp = def("ArcaneWisp")
			local brain = StateMachine.newBrain(0)
			StateMachine.onHit(brain, wisp, PLAYER, 1, Behaviour)
			t.equal(brain.State, "Flee")
			t.equal(brain.FleeFrom, PLAYER)
			local flee = (wisp.Ranged :: any).FleeDuration
			StateMachine.step(brain, wisp, senses(1 + flee * 0.5), Behaviour)
			t.equal(brain.State, "Flee")
			StateMachine.step(brain, wisp, senses(1 + flee), Behaviour)
			t.equal(brain.State, "Chase")
			t.equal(brain.Target, PLAYER)
		end,
	},
	{
		name = "Wisp: shoots while in range and in sight, chases again when it isn't",
		run = function(t)
			local wisp = def("ArcaneWisp")
			local brain = StateMachine.newBrain(0)
			StateMachine.step(brain, wisp, senses(0, { Noticed = PLAYER }), Behaviour)
			StateMachine.step(brain, wisp, senses(1), Behaviour)
			t.equal(brain.State, "Chase")
			StateMachine.step(brain, wisp, senses(1.1, { InAttackRange = true }), Behaviour)
			t.equal(brain.State, "Attack")
			StateMachine.step(brain, wisp, senses(1.2, { InAttackRange = true }), Behaviour)
			t.equal(brain.State, "Attack", "keeps shooting")
			StateMachine.step(brain, wisp, senses(1.3, { InAttackRange = false }), Behaviour)
			t.equal(brain.State, "Chase")
		end,
	},
	{
		name = "Armor: getting hit while idle makes it notice the attacker",
		run = function(t)
			local armor = def("AnimatedArmor")
			local brain = StateMachine.newBrain(0)
			StateMachine.onHit(brain, armor, PLAYER, 1, Behaviour)
			t.equal(brain.State, "Alert")
			t.equal(brain.Target, PLAYER)
		end,
	},
	{
		name = "dead enemies never change state",
		run = function(t)
			local armor = def("AnimatedArmor")
			local brain = StateMachine.newBrain(0)
			StateMachine.kill(brain, 1)
			StateMachine.step(brain, armor, senses(2, { Noticed = PLAYER }), Behaviour)
			StateMachine.onHit(brain, armor, PLAYER, 3, Behaviour)
			t.equal(brain.State, "Dead")
		end,
	},
	{
		name = "config matches the design doc",
		run = function(t)
			local armor, wisp, mimic = def("AnimatedArmor"), def("ArcaneWisp"), def("Mimic")
			t.equal(armor.MaxHealth, 120)
			t.equal(armor.Melee and armor.Melee.Damage, 20)
			t.equal(armor.Melee and armor.Melee.WindUp, 1.5)
			t.equal(wisp.MaxHealth, 30)
			t.equal(wisp.Ranged and wisp.Ranged.Spell.Projectile and wisp.Ranged.Spell.Projectile.DirectDamage, 8)
			t.equal(wisp.Ranged and wisp.Ranged.Interval, 1.2)
			t.equal(wisp.Ranged and wisp.Ranged.KeepDistance, 25)
			t.equal(mimic.MaxHealth, 80)
			t.equal(mimic.Lunge and mimic.Lunge.Damage, 25)
			t.equal(armor.ShardDrop.min, 3)
			t.equal(armor.ShardDrop.max, 5)
			t.equal(wisp.ShardDrop.min, 1)
			t.equal(wisp.ShardDrop.max, 2)
			t.equal(mimic.ShardDrop.min, 8)
			t.equal(mimic.ShardDrop.max, 12)
			t.equal(mimic.RelicDropChance, 0.5)
			t.equal(Behaviour.LeashRooms, 1)
		end,
	},
}

return cases
