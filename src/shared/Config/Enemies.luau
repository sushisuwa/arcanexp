--!strict
-- Enemy tuning (design doc: Enemies). Values from the design doc are marked DOC;
-- everything else is a GUESS to tune in playtests.

local EnemyTypes = require(script.Parent.Parent.EnemyTypes)
local Types = require(script.Parent.Parent.Types)

type EnemyDef = EnemyTypes.EnemyDef
type EnemyKind = EnemyTypes.EnemyKind
type Weighted<T> = EnemyTypes.Weighted<T>

local Enemies = {}

-- The Wisp's bolt. Not a player spell: it lives here so it can never end up in
-- a loadout. Projectiles and the client VFX resolve it through Enemies.spell().
local WispBolt: Types.SpellDef = {
	Id = "WispBolt",
	DisplayName = "Wisp Bolt",
	Kind = "Projectile",
	ManaCost = 0,
	Cooldown = 0,
	Projectile = {
		Speed = 75, -- GUESS: slower than Arcane Bolt (180) so it can be dodged
		MaxRange = 120, -- GUESS
		HitRadius = 0.6, -- GUESS
		Gravity = 0,
		DirectDamage = 8, -- DOC
		ExplodeOnExpire = false,
		Explosion = nil,
	},
	Vfx = { Color = Color3.fromRGB(90, 230, 255), Size = 0.9 },
}

Enemies.Spells = {
	WispBolt = WispBolt,
} :: { [string]: Types.SpellDef }

Enemies.Definitions = {
	AnimatedArmor = {
		Kind = "AnimatedArmor",
		DisplayName = "Animated Armor",
		MaxHealth = 120, -- DOC
		CommittedAttack = true,
		Move = {
			WalkSpeed = 10, -- GUESS: DOC "slow" (players walk at 16)
			ReturnSpeed = 7, -- GUESS
			AgentRadius = 2, -- GUESS
			AgentHeight = 5,
			RepathInterval = 0.6, -- GUESS
			RepathDistance = 4, -- GUESS
			HoverHeight = nil,
		},
		Melee = {
			Damage = 20, -- DOC
			Range = 6, -- GUESS
			HitRange = 8, -- GUESS: you can step back out of the swing during the wind-up
			HitArc = 0.2, -- GUESS: roughly the front 160 degrees
			WindUp = 1.5, -- DOC
			Recovery = 0.8, -- GUESS
		},
		Ranged = nil,
		Lunge = nil,
		RagdollImmune = false, -- DOC: can be knocked down by Fireball
		ShardDrop = { min = 3, max = 5 }, -- DOC
		RelicDropChance = 0,
		Color = Color3.fromRGB(120, 124, 134),
		AccentColor = Color3.fromRGB(90, 200, 255),
	},

	ArcaneWisp = {
		Kind = "ArcaneWisp",
		DisplayName = "Arcane Wisp",
		MaxHealth = 30, -- DOC
		CommittedAttack = false,
		Move = {
			WalkSpeed = 14, -- GUESS
			ReturnSpeed = 8, -- GUESS
			AgentRadius = 1.5, -- GUESS
			AgentHeight = 4,
			RepathInterval = 0.8, -- GUESS
			RepathDistance = 6, -- GUESS
			HoverHeight = 6, -- GUESS: DOC "floats"
		},
		Melee = nil,
		Ranged = {
			Spell = WispBolt, -- DOC: ranged bolt, 8 damage
			Interval = 1.2, -- DOC: every 1.2 s
			FireRange = 40, -- GUESS
			KeepDistance = 25, -- DOC: keeps 25 studs away
			DistanceSlack = 4, -- GUESS
			FleeDuration = 1.5, -- GUESS: DOC "flees when hit"
			FleeDistance = 20, -- GUESS
			FleeSpeed = 24, -- GUESS
		},
		Lunge = nil,
		RagdollImmune = true, -- GUESS: it floats, so Fireball hurts it but can't knock it down
		ShardDrop = { min = 1, max = 2 }, -- DOC
		RelicDropChance = 0,
		Color = Color3.fromRGB(120, 220, 255),
		AccentColor = Color3.fromRGB(230, 250, 255),
	},

	Mimic = {
		Kind = "Mimic",
		DisplayName = "Mimic",
		MaxHealth = 80, -- DOC
		CommittedAttack = true,
		Move = {
			WalkSpeed = 14, -- GUESS
			ReturnSpeed = 8, -- GUESS
			AgentRadius = 2, -- GUESS
			AgentHeight = 4,
			RepathInterval = 0.5, -- GUESS
			RepathDistance = 4, -- GUESS
			HoverHeight = nil,
		},
		Melee = nil,
		Ranged = nil,
		Lunge = {
			Damage = 25, -- DOC: lunge bite
			Range = 11, -- GUESS
			WindUp = 0.5, -- GUESS: short tell so the bite can be dodged
			Speed = 40, -- GUESS
			Duration = 0.5, -- GUESS
			BiteRange = 5, -- GUESS
			Recovery = 1, -- GUESS
			RevealDistance = 6, -- DOC: reveals when a player is within 6 studs (or tries to open it)
			RedisguiseAfter = 8, -- GUESS: once it gives up and gets home, it hides again
		},
		RagdollImmune = false, -- GUESS: Fireball can flip it
		ShardDrop = { min = 8, max = 12 }, -- DOC
		RelicDropChance = 0.5, -- DOC
		Color = Color3.fromRGB(105, 72, 44), -- same wood as the relic chest
		AccentColor = Color3.fromRGB(255, 60, 60),
	},
} :: { [EnemyKind]: EnemyDef }

-- Shared by every enemy.
Enemies.Behaviour = {
	LoseTargetAfter = 6, -- DOC: back to Idle when the target is lost for 6 seconds
	AlertDuration = 0.7, -- GUESS: the "!" pause before it starts chasing
	ChaseSightRange = 90, -- GUESS: once chasing, it keeps tracking a target it can see this far
	LeashRooms = 1, -- DOC: never more than one room from the room it spawned in
	LeashStuds = 72, -- GUESS: leash for enemies spawned outside the ruin grid (debug spawns)
	AggroOnHit = true, -- GUESS: being hurt by a player counts as noticing them
	ThinkInterval = 0.15, -- GUESS: seconds between brain ticks
	SenseInterval = 0.1, -- GUESS: seconds between refreshes of where every player is
	HomeTolerance = 4, -- GUESS: studs from home that count as "home" when idle
	CorpseLifetime = 4, -- GUESS: seconds a dead Armor/Mimic lies there before fading
	EyeHeight = 1.5, -- studs above the root used for line-of-sight checks
}

-- What spawns at each EnemySpot, by room type (DOC: Library = 1 Wisp; the rest GUESS).
-- Vaults have no EnemySpots; their Mimic comes from the MimicSpot marker.
Enemies.RoomSpawns = {
	Corridor = {
		{ value = "AnimatedArmor", weight = 50 },
		{ value = "ArcaneWisp", weight = 50 },
	},
	Chamber = {
		{ value = "AnimatedArmor", weight = 60 },
		{ value = "ArcaneWisp", weight = 40 },
	},
	Library = {
		{ value = "ArcaneWisp", weight = 100 }, -- DOC
	},
	Sanctum = {
		{ value = "AnimatedArmor", weight = 60 },
		{ value = "ArcaneWisp", weight = 40 },
	},
} :: { [string]: { Weighted<EnemyKind> } }

-- Default R6 animations (Roblox's own, usable in any game). Purely cosmetic;
-- if one fails to load the Armor just glides.
Enemies.Animations = {
	Idle = "rbxassetid://180435571",
	Walk = "rbxassetid://180426354",
}

function Enemies.get(kind: string): EnemyDef?
	return (Enemies.Definitions :: any)[kind]
end

function Enemies.spell(spellId: string): Types.SpellDef?
	return Enemies.Spells[spellId]
end

return Enemies
