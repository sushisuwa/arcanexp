--!strict
-- Type definitions for the ruin's enemies (milestone 5).
-- Combat types live in Shared/Types.luau, loot types in Shared/LootTypes.luau.

local Types = require(script.Parent.Types)

export type EnemyKind = "AnimatedArmor" | "ArcaneWisp" | "Mimic"

-- DOC: Idle -> Alert (noticed a player) -> Chase -> Attack -> back to Idle when
-- the target is lost for 6 seconds. Two additions:
--   Dormant: a Mimic still disguised as a relic chest.
--   Flee:    a Wisp that was just hit ("flees when hit").
export type EnemyState = "Dormant" | "Idle" | "Alert" | "Chase" | "Attack" | "Flee" | "Dead"

-- The enemy's memory, advanced by Shared/Enemies/EnemyStateMachine.
-- `Target` is whatever the server uses to name a target (a Player); the state
-- machine only stores it, so it stays pure and unit-testable.
export type Brain = {
	State: EnemyState,
	StateSince: number, -- time the current state started
	Target: any?,
	LastSeenAt: number, -- last time the target was sensed
	AttackDone: boolean, -- set by the attack code when a committed attack has finished
	FleeFrom: any?, -- who hit the Wisp
}

-- What the enemy senses this tick. Built by the server from the world.
export type Senses = {
	Now: number,
	Noticed: any?, -- the best target that passes the noticing rules right now (nil = none)
	TargetSensed: boolean, -- the current target is still noticeable / in sight
	TargetInLeash: boolean, -- the current target stands inside the enemy's allowed rooms
	TargetAlive: boolean,
	InAttackRange: boolean, -- close enough (and, for ranged enemies, in sight) to attack
	Revealed: any?, -- Mimic only: who triggered the reveal (stepped close / tried to open it)
}

export type DropRange = { min: number, max: number }

-- Movement and pathfinding settings for one enemy kind.
export type MoveDef = {
	WalkSpeed: number, -- studs/s while chasing
	ReturnSpeed: number, -- studs/s walking home after losing a target
	AgentRadius: number, -- PathfindingService agent size
	AgentHeight: number,
	RepathInterval: number, -- seconds between path recomputes while the goal moves
	RepathDistance: number, -- recompute early when the goal moved this many studs
	HoverHeight: number?, -- floaters only: studs above the floor
}

export type MeleeDef = {
	Damage: number,
	Range: number, -- start the attack within this many studs
	HitRange: number, -- the strike lands if the target is still within this many studs
	HitArc: number, -- dot product: how far in front the target must be (0 = 180 degrees, 1 = dead ahead)
	WindUp: number, -- seconds of telegraph before the strike
	Recovery: number, -- seconds after the strike before it moves again
}

export type RangedDef = {
	Spell: Types.SpellDef, -- the projectile it fires (Kind = "Projectile")
	Interval: number, -- seconds between shots
	FireRange: number, -- fires only within this many studs, with line of sight
	KeepDistance: number, -- tries to hover this far from the target
	DistanceSlack: number, -- doesn't reposition while within KeepDistance +- this
	FleeDuration: number, -- seconds it flees after being hit
	FleeDistance: number, -- how far it tries to get from the attacker
	FleeSpeed: number,
}

export type LungeDef = {
	Damage: number,
	Range: number, -- starts the lunge within this many studs
	WindUp: number,
	Speed: number, -- studs/s during the lunge
	Duration: number, -- seconds the lunge lasts
	BiteRange: number, -- the bite lands if the target is within this many studs during the lunge
	Recovery: number,
	RevealDistance: number, -- DOC: a disguised Mimic wakes when a player is within this many studs
	RedisguiseAfter: number, -- seconds idle at home before it turns back into a chest
}

export type EnemyDef = {
	Kind: EnemyKind,
	DisplayName: string,
	MaxHealth: number,
	CommittedAttack: boolean, -- true: an attack plays out to the end; false: attacks while in range (ranged)
	Move: MoveDef,
	Melee: MeleeDef?,
	Ranged: RangedDef?,
	Lunge: LungeDef?,
	RagdollImmune: boolean, -- Fireball damages it but doesn't knock it down (floaters)
	ShardDrop: DropRange, -- DOC: Aether Shards dropped on death
	RelicDropChance: number, -- DOC: Mimics 50%
	Color: Color3, -- main body colour
	AccentColor: Color3, -- eyes, core, glow
}

export type Weighted<T> = { value: T, weight: number }

return {}
