--!strict
-- Every spellcasting number lives here (design doc: "kept in Config/Spells for tuning").
-- Values from the design doc are marked DOC. Values the doc doesn't give are
-- marked GUESS: they're starting points to tune in playtests.

local Types = require(script.Parent.Parent.Types)

type SpellDef = Types.SpellDef

local Spells = {}

Spells.SlotCount = 4 -- DOC: 4 equipped spell slots

-- DOC: every new wizard knows all four MVP spells and starts with them in the slots.
-- Their saved loadout (TowerService) replaces this. Frost Lance must be learned.
Spells.DefaultLoadout = { "ArcaneBolt", "Fireball", "Blink", "Ward" } :: { string }

Spells.Mana = {
	Max = 100, -- DOC
	RegenPerSecond = 8, -- DOC
	RegenDelay = 1.5, -- DOC: seconds without casting before regen starts
	PotionRestore = 50, -- DOC: Mana Potion
}

Spells.Health = {
	Max = 100, -- DOC
	-- DOC: no passive regen during a raid (see src/character/Health.server.luau)
	DraughtHeal = 40, -- DOC: Healing Draught total
	DraughtDuration = 4, -- DOC: seconds
	DraughtTickRate = 0.25, -- GUESS: seconds between heal ticks
}

Spells.Casting = {
	-- Server-side request validation (design doc build rule 2).
	MaxRequestsPerSecond = 10, -- GUESS: token-bucket refill rate per player
	RequestBurst = 6, -- GUESS: token-bucket size
	MaxAimDistance = 600, -- GUESS: aim points farther than this are pulled in
	CooldownGrace = 0.1, -- GUESS: seconds of latency jitter forgiven on cooldown checks
	-- Where spells leave the caster, relative to HumanoidRootPart (right, up, back).
	-- Right-hand side to match the over-the-shoulder camera.
	CastOffset = Vector3.new(1.2, 1.2, -1.5), -- GUESS
	ManaReplicationInterval = 0.1, -- GUESS: seconds between mana attribute pushes
}

Spells.Ragdoll = {
	-- GUESS: joint limits for the ragdoll ball sockets (degrees)
	UpperAngle = 60,
	TwistLowerAngle = -45,
	TwistUpperAngle = 45,
	GetUpHeight = 2, -- GUESS: studs the root is lifted when standing back up
}

Spells.Definitions = {
	ArcaneBolt = {
		Id = "ArcaneBolt",
		DisplayName = "Arcane Bolt",
		Kind = "Projectile",
		ManaCost = 8, -- DOC
		Cooldown = 0.4, -- DOC
		Projectile = {
			Speed = 180, -- GUESS: "fast"
			MaxRange = 300, -- GUESS
			HitRadius = 0.6, -- GUESS
			Gravity = 0, -- GUESS
			DirectDamage = 12, -- DOC
			ExplodeOnExpire = false,
			Explosion = nil,
		},
		Vfx = { Color = Color3.fromRGB(170, 120, 255), Size = 0.8 },
	},

	Fireball = {
		Id = "Fireball",
		DisplayName = "Fireball",
		Kind = "Projectile",
		ManaCost = 30, -- DOC
		Cooldown = 4, -- DOC
		-- Jalen 2026-12-03: launch when the backhand swing passes the front
		-- (Visuals.Animations.Casts.Fireball), slowing the spell a little.
		CastDelay = 0.38,
		Projectile = {
			Speed = 70, -- GUESS: "slow"
			MaxRange = 200, -- GUESS
			HitRadius = 1.2, -- GUESS
			Gravity = 0, -- GUESS: straight line, no arc
			DirectDamage = 0, -- the blast does the damage, so a direct hit isn't counted twice
			ExplodeOnExpire = true, -- GUESS: explodes at max range instead of fizzling
			Explosion = {
				Radius = 10, -- DOC
				Damage = 30, -- DOC (GUESS: no falloff, full damage anywhere in the radius)
				KnockbackSpeed = 35, -- GUESS: "strong knockback"; ~20-25 studs of flight+slide on a flat floor (playtested)
				KnockbackUpward = 25, -- GUESS
				PropImpulse = 50, -- GUESS: loose crates/books/rubble
				RagdollDuration = 1.5, -- DOC
				RequiresLineOfSight = true, -- GUESS: walls shield you
				HitsCaster = false, -- GUESS: no self-knockback (rocket jumps off). Self-damage is never dealt.
			},
		},
		Vfx = { Color = Color3.fromRGB(255, 120, 30), Size = 2.2 },
	},

	-- Jalen (2026-12-03): the first spell past the MVP four, learnable only at the
	-- Tower's Research Desk (a Spell Page plus Aether, or Research Notes). Jalen
	-- (2026-12-03, later): a melee spell, not a projectile. The wizard lunges forward
	-- with the staff stretched out like a real lance, and the ice reaches a long way.
	-- The doc gives no numbers, so all of these are GUESS.
	FrostLance = {
		Id = "FrostLance",
		DisplayName = "Frost Lance",
		Kind = "Lunge",
		ManaCost = 20, -- GUESS: between Bolt (8) and Fireball (30)
		Cooldown = 2.5, -- GUESS
		Lunge = {
			Reach = 40, -- GUESS: "a large distance away", far past arm's length
			HitRadius = 1.2, -- GUESS: a little forgiving, since it lands instantly
			Damage = 16, -- GUESS: a bit more than a Bolt, far less than a Fireball
			MaxTargets = 3, -- GUESS: pierces a short line of enemies
			DashDistance = 10, -- GUESS: half a Blink
			DashTime = 0.2, -- GUESS
			Chill = {
				SpeedMult = 0.5, -- GUESS: half speed
				Duration = 3, -- GUESS: seconds; another hit refreshes it, it doesn't stack
			},
		},
		Vfx = { Color = Color3.fromRGB(140, 220, 255), Size = 1 },
	},

	Blink = {
		Id = "Blink",
		DisplayName = "Blink",
		Kind = "Blink",
		ManaCost = 25, -- DOC
		Cooldown = 6, -- DOC
		Blink = {
			MaxDistance = 20, -- DOC
			ClearanceRadius = 1.5, -- GUESS: keeps the body from ending inside a wall
		},
		Vfx = { Color = Color3.fromRGB(120, 220, 255), Size = 1 },
	},

	Ward = {
		Id = "Ward",
		DisplayName = "Ward",
		Kind = "Ward",
		ManaCost = 35, -- DOC
		Cooldown = 10, -- DOC
		Ward = {
			Absorb = 50, -- DOC
			Duration = 4, -- DOC
			BubbleRadius = 4, -- GUESS: visual only
			BlocksKnockback = true, -- GUESS: a held Ward stops Fireball's ragdoll
		},
		Vfx = { Color = Color3.fromRGB(120, 200, 255), Size = 1 },
	},
} :: { [string]: SpellDef }

function Spells.get(spellId: string): SpellDef?
	return Spells.Definitions[spellId]
end

return Spells
