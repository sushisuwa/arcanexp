--!strict
--[[
	EnemyStateMachine: the DOC state machine, as pure functions over a Brain.

		Idle -> Alert (noticed a player) -> Chase -> Attack -> Chase ...
		any of Chase / Attack / Flee -> Idle when the target is lost for 6 s (or dies)
		Dormant (disguised Mimic) -> Alert when a player steps close or tries to open it
		Flee (Wisp): entered when hit, back to Chase after FleeDuration

	The server builds Senses from the world each tick and calls step(); the
	movement and attack code reads brain.State. Tests: tests/enemies.

		StateMachine.newBrain(now, dormant?) -> Brain
		StateMachine.step(brain, def, senses, behaviour) -> changed: boolean
		StateMachine.onHit(brain, def, attacker, now, behaviour) -> changed: boolean
		StateMachine.finishAttack(brain)
		StateMachine.kill(brain, now)
]]

local EnemyTypes = require(script.Parent.Parent.EnemyTypes)

type Brain = EnemyTypes.Brain
type Senses = EnemyTypes.Senses
type EnemyDef = EnemyTypes.EnemyDef
type EnemyState = EnemyTypes.EnemyState

export type Behaviour = {
	LoseTargetAfter: number,
	AlertDuration: number,
	AggroOnHit: boolean,
}

local StateMachine = {}

function StateMachine.newBrain(now: number, dormant: boolean?): Brain
	return {
		State = if dormant then "Dormant" else "Idle",
		StateSince = now,
		Target = nil,
		LastSeenAt = -math.huge,
		AttackDone = false,
		FleeFrom = nil,
	}
end

local function setState(brain: Brain, state: EnemyState, now: number)
	brain.State = state
	brain.StateSince = now
	if state == "Attack" then
		brain.AttackDone = false
	elseif state == "Idle" then
		brain.Target = nil
		brain.FleeFrom = nil
	end
end

local function acquire(brain: Brain, target: any, now: number)
	brain.Target = target
	brain.LastSeenAt = now
	setState(brain, "Alert", now)
end

function StateMachine.step(brain: Brain, def: EnemyDef, senses: Senses, behaviour: Behaviour): boolean
	local now = senses.Now
	local state = brain.State
	if state == "Dead" then
		return false
	end

	if state == "Dormant" then
		if senses.Revealed ~= nil then
			acquire(brain, senses.Revealed, now)
			return true
		end
		return false
	end

	if state == "Idle" then
		if senses.Noticed ~= nil then
			acquire(brain, senses.Noticed, now)
			return true
		end
		return false
	end

	-- Every state below has a target.
	if brain.Target == nil or not senses.TargetAlive then
		setState(brain, "Idle", now)
		return true
	end
	if senses.TargetSensed and senses.TargetInLeash then
		brain.LastSeenAt = now
	end

	if state == "Alert" then
		if now - brain.StateSince >= behaviour.AlertDuration then
			setState(brain, "Chase", now)
			return true
		end
		return false
	end

	if state == "Attack" and def.CommittedAttack then
		-- A swing or lunge always plays out; the attack code says when it's over.
		if brain.AttackDone then
			brain.AttackDone = false
			setState(brain, "Chase", now)
			return true
		end
		return false
	end

	if state == "Flee" then
		local fleeFor = if def.Ranged then def.Ranged.FleeDuration else 0
		if now - brain.StateSince >= fleeFor then
			brain.FleeFrom = nil
			setState(brain, "Chase", now)
			return true
		end
		return false
	end

	-- Chase, or a ranged enemy's Attack (it keeps shooting while it can).
	if now - brain.LastSeenAt >= behaviour.LoseTargetAfter then
		setState(brain, "Idle", now)
		return true
	end
	local canAttack = senses.InAttackRange and senses.TargetSensed and senses.TargetInLeash
	if state == "Chase" and canAttack then
		setState(brain, "Attack", now)
		return true
	elseif state == "Attack" and not canAttack then
		setState(brain, "Chase", now)
		return true
	end
	return false
end

-- Being hurt. `attacker` is the target id of whoever did it (nil for the environment).
function StateMachine.onHit(brain: Brain, def: EnemyDef, attacker: any?, now: number, behaviour: Behaviour): boolean
	local state = brain.State
	if state == "Dead" then
		return false
	end
	if state == "Dormant" then
		if attacker ~= nil then
			acquire(brain, attacker, now)
			return true
		end
		return false
	end
	if def.Ranged then
		-- DOC: the Wisp flees when hit. It still remembers who to come back for.
		if brain.Target == nil and attacker ~= nil then
			brain.Target = attacker
		end
		if attacker ~= nil and attacker == brain.Target then
			brain.LastSeenAt = now
		end
		brain.FleeFrom = attacker
		setState(brain, "Flee", now)
		return true
	end
	if state == "Idle" and attacker ~= nil and behaviour.AggroOnHit then
		acquire(brain, attacker, now)
		return true
	end
	if attacker ~= nil and attacker == brain.Target then
		brain.LastSeenAt = now
	end
	return false
end

function StateMachine.finishAttack(brain: Brain)
	brain.AttackDone = true
end

function StateMachine.kill(brain: Brain, now: number)
	setState(brain, "Dead", now)
end

return StateMachine
