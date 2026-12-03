--!strict
-- Art direction numbers: spell effects, wizard gear, room dressing and ruin lighting.
-- Direction (Jalen, 2026-12-03): keep the Roblox look, but with more detail than greybox.
-- Chunky part-built shapes, readable silhouettes, layered trim, particles and warm
-- torchlight against cool arcane glow. Nothing in this file changes gameplay.

local Visuals = {}

-- Built-in particle textures that ship with every Roblox client (no uploads needed).
-- Swap for uploaded asset ids later if the art gets custom textures.
Visuals.Textures = {
	Spark = "rbxasset://textures/particles/sparkles_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
	Glow = "rbxasset://textures/particles/forcefield_glow_main.dds",
	Embers = "rbxasset://textures/particles/fire_sparks_main.dds",
}

-- How each projectile looks in flight. Style picks the code path in Client/Vfx;
-- spells not listed use "Arcane" with their Config/Spells colour.
export type ProjectileStyle = "Arcane" | "Fire"
Visuals.ProjectileStyles = {
	ArcaneBolt = "Arcane",
	Fireball = "Fire",
	WispBolt = "Arcane",
} :: { [string]: ProjectileStyle }

Visuals.Spells = {
	TrailLifetime = { Arcane = 0.18 },
	LightRangePerStud = 7, -- projectile PointLight range per stud of ball size
	ImpactSparks = 14,
	Explosion = {
		FireParticles = 40,
		SmokeParticles = 16,
		Embers = 30,
		Debris = 6, -- little stone chunks thrown out (client-only)
		ScorchSeconds = 6,
	},
	BlinkGhostSeconds = 0.5,
	-- Jalen 2026-12-03: the wizard vanishes for a split second during Blink, then
	-- reappears at the destination with the arrival burst.
	BlinkVanishSeconds = 0.2,
	BlinkVanishMax = 0.8, -- the caster reappears by then even if the server never answers
	-- Frost Lance (a melee thrust, Config/Spells): a long lance of ice shoots out of the
	-- staff crystal to the tip, stays in the wizard's hands for the lunge, then shatters.
	Frost = {
		Width = 0.45, -- studs, the shaft's thickness (a diamond cross-section)
		TipLength = 2.4, -- studs, the sharpened point at the far end
		GrowSeconds = 0.08, -- the lance shoots out from the staff
		HoldSeconds = 0.22, -- stays out while the wizard lunges
		ShatterSeconds = 0.3, -- breaks into chips and fades
		Ice = Color3.fromRGB(190, 240, 255),
		Deep = Color3.fromRGB(80, 170, 235),
		SpikeEvery = 3.5, -- studs between the frost spikes along the shaft
		ShatterChipsPerStud = 0.6, -- ice chips shed along the shaft when it breaks
		ImpactChips = 8, -- little ice chips thrown out where the tip hits
	},
	-- A chilled character (Frost Lance's slow): an icy tint and falling frost.
	Chilled = {
		Fill = Color3.fromRGB(150, 220, 255),
		FillTransparency = 0.65,
		Outline = Color3.fromRGB(225, 250, 255),
		OutlineTransparency = 0.35,
		FlakeRate = 18,
	},
	FireCore = Color3.fromRGB(255, 230, 150),
	FireOuter = Color3.fromRGB(255, 120, 30),
	FireDeep = Color3.fromRGB(150, 30, 10),
	Smoke = Color3.fromRGB(40, 36, 38),
	-- Fireball in flight: real-looking flames instead of a glowing ball.
	Flames = {
		HeartScale = 0.25, -- white-hot centre, as a fraction of the spell size
		HeartTransparency = 0.6, -- mostly hidden by the flames (a solid core read as an orb)
		HeadRate = 160, -- flame particles per second around the head
		TongueRate = 260, -- flames peeling off behind it per second
		TongueLifetime = 0.5,
		Rise = 7, -- studs/s^2 the trailing flames curl upward
		Stretch = -0.6, -- ParticleEmitter Squash: negative makes flames tall and thin
		FireObject = true, -- also add Roblox's built-in Fire
		FireObjectHeat = 6,
		FlickerSpeed = 9,
	},
}

-- Staff and robe added to every character on every client (cosmetic only).
Visuals.Gear = {
	Enabled = true,
	StaffLength = 5.6,
	-- How the staff sits in the hand, degrees {X, Y, Z}. WizardAnimController uses it
	-- too, to point the staff at the target.
	StaffTilt = { -25, 0, -20 },
	StaffWood = Color3.fromRGB(86, 56, 36),
	Brass = Color3.fromRGB(205, 160, 70),
	GripWrap = Color3.fromRGB(110, 30, 40),
	DefaultCrystal = Color3.fromRGB(170, 120, 255),
	-- Robe colours, picked per player by UserId so a squad reads as different wizards.
	RobePalette = {
		Color3.fromRGB(58, 40, 110), -- deep violet
		Color3.fromRGB(30, 52, 108), -- midnight blue
		Color3.fromRGB(112, 30, 42), -- crimson
		Color3.fromRGB(30, 82, 62), -- forest
		Color3.fromRGB(60, 60, 70), -- ash grey
	},
	Leather = Color3.fromRGB(78, 50, 34),
}

-- Room dressing (server, built with the ruin). Accent glow colour per ring.
Visuals.Rooms = {
	RingAccent = {
		Outer = Color3.fromRGB(90, 200, 220),
		Middle = Color3.fromRGB(160, 110, 255),
		Sanctum = Color3.fromRGB(230, 90, 255),
	} :: { [string]: Color3 },
	BannerColor = {
		Outer = Color3.fromRGB(36, 50, 96),
		Middle = Color3.fromRGB(104, 28, 40),
		Sanctum = Color3.fromRGB(78, 28, 108),
	} :: { [string]: Color3 },
	TrimDarken = 0.72, -- skirting/cornice colour = wall colour * this
	CeilingDarken = 0.5,
	BeamWood = Color3.fromRGB(62, 44, 32),
	IronColor = Color3.fromRGB(46, 44, 48),
	TorchLight = Color3.fromRGB(255, 176, 110),
	TorchRange = 20,
	TorchBrightness = 1.2,
	TorchHeight = 10,
	BrazierRange = 28,
	BrazierBrightness = 1.8,
	-- Extra dressing per template id (studs from room centre, like Config/Rooms props).
	-- Keep these off doorways (the x = 0 and z = 0 lanes) and loot/enemy spots.
	-- Library shelves: rows of book spines on the face toward the room.
	Bookshelf = {
		Rows = 4,
		BookWidth = { 0.45, 0.9 },
		GapChance = 0.08,
		LeanChance = 0.12,
	},
	Templates = {
		Chamber_Pillars = {
			Braziers = { { 17, 17 }, { -17, -17 } },
			RuneCircle = 7, -- radius
			Candles = { { 18, -18 }, { -18, 18 } },
		},
		Vault_Pedestals = {
			Braziers = { { 17, 17 }, { -17, -17 } },
			Candles = { { -17, 17 } },
		},
		Waystone_Circle = {
			RuneCircle = 9,
		},
	} :: { [string]: { Braziers: { { number } }?, RuneCircle: number?, Candles: { { number } }? } },
}

-- Ruin lighting, applied on the client while the camera is down in the ruin.
Visuals.RuinLighting = {
	Lighting = {
		Ambient = Color3.fromRGB(70, 68, 96),
		OutdoorAmbient = Color3.fromRGB(80, 76, 108),
		Brightness = 0.6,
		EnvironmentDiffuseScale = 0.25,
		EnvironmentSpecularScale = 0.5,
		ExposureCompensation = 0.25,
	},
	Atmosphere = {
		Density = 0.32,
		Offset = 0.05,
		Color = Color3.fromRGB(96, 84, 124),
		Decay = Color3.fromRGB(52, 44, 70),
		Glare = 0,
		Haze = 1.2,
	},
	ColorCorrection = {
		Brightness = 0.02,
		Contrast = 0.1,
		Saturation = 0.05,
		TintColor = Color3.fromRGB(244, 244, 255),
	},
	Bloom = {
		Intensity = 0.7,
		Size = 26,
		Threshold = 1.3,
	},
	FadeSeconds = 1.2,
	-- The camera counts as "in the ruin" below this height above the ruin floor.
	CeilingMargin = 30,
}

-- Code-driven wizard animation (client, WizardAnimController). Poses are joint
-- rotations in degrees {pitch X, yaw Y, roll Z} layered on top of Roblox's own
-- walk/idle animations, so no animation assets need uploading.
-- Signs (R15): +X on a shoulder raises the arm forward, +X on Waist leans back,
-- +Y on Waist turns the right shoulder forward. Big multi-axis shoulder poses (Coil,
-- Sling) were solved for hand and crystal positions in Studio, not hand-picked.
-- R6 rigs only get the shoulder pitch.
export type JointAngles = { number }
export type Pose = { [string]: JointAngles }
-- Aim = true points the staff along the cast's aim direction: the shoulder is solved
-- each frame, with the elbow and wrist from Animations.AimGrip.
export type PoseStep = { Pose: string, Delay: number, In: number, Hold: number, Out: number, Aim: boolean? }
Visuals.Animations = {
	Enabled = true,
	-- Always on: the elbow bent a little to carry the staff. The wrist tips the staff
	-- forward a little more than the elbow lifts it, so the crystal stays below the
	-- crosshair (a bigger bend lifts it right onto it; checked in Studio).
	Hold = { RElbow = { 16, 0, 0 }, RWrist = { -26, 0, 0 } } :: Pose,
	Poses = {
		Lance = { -- Frost Lance: lunge in, staff stretched all the way out along the aim (aimed)
			Waist = { -16, 28, 0 }, -- lean into it, right shoulder forward
			Neck = { 10, -24, 0 }, -- keep the eyes on the target
			LShoulder = { -45, 0, -20 }, -- free arm thrown back for balance
			LElbow = { 20, 0, 0 },
			RHip = { 40, 0, 0 }, -- front leg reaching forward
			RKnee = { -35, 0, 0 },
			LHip = { -30, 0, 0 }, -- back leg pushing off
			LKnee = { -15, 0, 0 },
		},
		Thrust = { -- Arcane Bolt: jab the staff at the target (the arm is aimed, see AimGrip)
			RShoulder = { 80, 0, -10 },
			RElbow = { 5, 0, 0 },
			RWrist = { -45, 0, 0 },
			Waist = { -4, 18, 0 },
			Neck = { 0, -12, 0 },
		},
		Coil = { -- Fireball, part 1: staff brought across to the left shoulder, body turned
			RShoulder = { 160, 80, -80 },
			RElbow = { 50, 0, 0 },
			RWrist = { -90, 0, -20 },
			LShoulder = { -20, 0, -10 },
			Waist = { 2, 32, 0 },
			Neck = { 0, -24, 0 },
		},
		Sling = { -- Fireball, part 2: wide backhand sweep out to the right, slinging the fire
			RShoulder = { 140, 120, -80 },
			RElbow = { 0, 0, 0 },
			RWrist = { -90, 0, -40 },
			LShoulder = { 25, 0, -25 },
			Waist = { -4, -28, 0 },
			Neck = { 4, 18, 0 },
		},
		Dash = { -- Blink: lean into the jump, arms swept back
			RShoulder = { -40, 0, 8 },
			LShoulder = { -40, 0, -8 },
			Waist = { -22, 0, 0 },
			Neck = { 14, 0, 0 },
		},
		Guard = { -- Ward: staff and free hand raised in front
			RShoulder = { 120, 0, -25 },
			RElbow = { 30, 0, 0 },
			RWrist = { -40, 0, 0 },
			LShoulder = { 110, 0, 25 },
			LElbow = { 40, 0, 0 },
			Waist = { 6, 0, 0 },
			Neck = { 8, 0, 0 },
		},
		Flinch = { -- taking damage
			RShoulder = { -15, 0, 6 },
			LShoulder = { -15, 0, -6 },
			Waist = { 12, 0, 0 },
			Neck = { -10, 0, 0 },
		},
	} :: { [string]: Pose },
	-- Which poses each spell plays, and when (seconds).
	Casts = {
		ArcaneBolt = { { Pose = "Thrust", Aim = true, Delay = 0, In = 0.06, Hold = 0.14, Out = 0.25 } },
		-- A backhand: coil to the left shoulder, then sweep across. The fire leaves as the
		-- staff passes the front (Config/Spells Fireball.CastDelay), so retime both together.
		Fireball = {
			{ Pose = "Coil", Delay = 0, In = 0.22, Hold = 0.1, Out = 0.2 },
			{ Pose = "Sling", Delay = 0.3, In = 0.16, Hold = 0.15, Out = 0.4 },
		},
		-- The staff stretched out along the aim through the whole lunge (Config/Spells
		-- FrostLance.Lunge.DashTime), then a slower recovery.
		FrostLance = { { Pose = "Lance", Aim = true, Delay = 0, In = 0.07, Hold = 0.28, Out = 0.35 } },
		-- Held past BlinkVanishSeconds so the wizard reappears mid-lunge.
		Blink = { { Pose = "Dash", Delay = 0, In = 0.05, Hold = 0.3, Out = 0.3 } },
		Ward = { { Pose = "Guard", Delay = 0, In = 0.12, Hold = 0.45, Out = 0.35 } },
	} :: { [string]: { PoseStep } },
	Flinch = { Pose = "Flinch", Delay = 0, In = 0.05, Hold = 0.05, Out = 0.25 } :: PoseStep,
	-- Elbow and wrist while aiming (Aim = true steps). The wrist cocks the staff so it
	-- runs out past the fist toward the target with the arm extended.
	AimGrip = { RElbow = { 0, 0, 0 }, RWrist = { -135, 0, 0 } } :: Pose,
}

return Visuals
