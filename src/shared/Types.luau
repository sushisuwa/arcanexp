--!strict
-- Shared combat type definitions. Ruin types live in Shared/RuinTypes.luau.

-- How the server resolves a spell. New spells reuse a kind and add config, so
-- most post-MVP spells (Frost Lance, Chain Lightning...) only need a new kind
-- when their behaviour is genuinely new. Frost Lance is a Lunge (a melee thrust).
export type SpellKind = "Projectile" | "Blink" | "Ward" | "Lunge"

export type ExplosionDef = {
	Radius: number, -- studs
	Damage: number, -- applied to every valid target inside Radius
	KnockbackSpeed: number, -- studs/s velocity given to ragdolled bodies
	KnockbackUpward: number, -- extra upward studs/s so bodies lift off the floor
	PropImpulse: number, -- studs/s velocity given to loose unanchored props
	RagdollDuration: number, -- seconds
	RequiresLineOfSight: boolean, -- walls shield targets from the blast
	HitsCaster: boolean, -- does the caster's own blast knock them back? (never damages them)
}

export type ProjectileDef = {
	Speed: number, -- studs/s
	MaxRange: number, -- studs before it expires
	HitRadius: number, -- spherecast radius, studs
	Gravity: number, -- studs/s^2 downward (0 = straight line)
	DirectDamage: number, -- damage to a character the projectile touches
	ExplodeOnExpire: boolean, -- explode at max range instead of fizzling
	Explosion: ExplosionDef?,
}

export type ChillDef = {
	SpeedMult: number, -- move speed multiplier while chilled (0.5 = half speed)
	Duration: number, -- seconds; a new hit refreshes it
}

-- A melee thrust (Frost Lance): the caster lunges forward and a lance of ice
-- reaches out along the aim. No projectile: everything on the line is hit at once.
export type LungeDef = {
	Reach: number, -- studs from the staff to the lance's tip
	HitRadius: number, -- thickness of the line that hits, studs (spherecast radius)
	Damage: number, -- to each character the lance passes through
	MaxTargets: number, -- characters one thrust can pierce
	DashDistance: number, -- studs the caster lunges forward (the caster's client moves them)
	DashTime: number, -- seconds the lunge takes
	Chill: ChillDef?, -- slows whoever it hits
}

export type BlinkDef = {
	MaxDistance: number, -- studs
	ClearanceRadius: number, -- spherecast radius used to stop short of walls
}

export type WardDef = {
	Absorb: number, -- damage the bubble soaks up
	Duration: number, -- seconds
	BubbleRadius: number, -- visual size, studs
	BlocksKnockback: boolean, -- while the bubble holds, knockback/ragdoll is ignored
}

export type SpellVfx = {
	Color: Color3,
	Size: number, -- projectile ball diameter, studs
}

export type SpellDef = {
	Id: string,
	DisplayName: string,
	Kind: SpellKind,
	ManaCost: number,
	Cooldown: number, -- seconds
	-- Projectiles only: seconds between the cast and the launch, so the spell leaves
	-- the staff when the cast animation releases it. Mana and cooldown are spent at
	-- the cast; being killed, ragdolled or downed in between cancels the launch.
	CastDelay: number?,
	Projectile: ProjectileDef?,
	Blink: BlinkDef?,
	Ward: WardDef?,
	Lunge: LungeDef?,
	Vfx: SpellVfx,
}

-- Why the server refused a cast. Sent back to the caster so the client can
-- undo its predicted cooldown and VFX.
export type CastRejectReason =
	"BadRequest"
	| "RateLimited"
	| "Dead"
	| "Ragdolled"
	| "Downed"
	| "EmptySlot"
	| "Cooldown"
	| "NoMana"

-- Payloads the server sends to clients. Field names are kept short-ish because
-- these go out every cast.
export type ProjectileSpawnedPayload = {
	Id: number, -- server projectile id
	SpellId: string,
	CasterUserId: number,
	CastId: number, -- the caster's own request id, so their client can match its predicted ball
	Origin: Vector3,
	Velocity: Vector3,
	SpawnTime: number, -- workspace:GetServerTimeNow() when it was spawned
}

export type ProjectileEndedPayload = {
	Id: number,
	Position: Vector3,
	Exploded: boolean,
}

export type SpellEffectPayload = {
	SpellId: string,
	CasterUserId: number,
	From: Vector3?,
	To: Vector3?,
}

export type CastResultPayload = {
	CastId: number,
	Ok: boolean,
	Reason: CastRejectReason?,
}

-- Who dealt damage. Players and NPCs (enemies milestone) both deal damage.
export type DamageSource = {
	Attacker: Player?, -- nil for environment / NPC damage
	AttackerCharacter: Model?,
	SpellId: string?,
	Kind: "Spell" | "Enemy" | "Environment" | "Script",
}

-- A ModuleScript must return exactly one non-nil value.
return {}
