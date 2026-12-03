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
	TrailLifetime = { Arcane = 0.18, Fire = 0.3 },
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
	FireCore = Color3.fromRGB(255, 230, 150),
	FireOuter = Color3.fromRGB(255, 120, 30),
	FireDeep = Color3.fromRGB(150, 30, 10),
	Smoke = Color3.fromRGB(40, 36, 38),
}

-- Staff and robe added to every character on every client (cosmetic only).
Visuals.Gear = {
	Enabled = true,
	StaffLength = 5.6,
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
	Templates = {
		Chamber_Pillars = {
			Braziers = { { 17, 17 }, { -17, -17 } },
			RuneCircle = 7, -- radius
			Candles = { { 18, -18 }, { -18, 18 } },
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

return Visuals
