--!strict
-- Ruin generation and room template tuning. Values the design doc doesn't give are marked GUESS.

local RuinTypes = require(script.Parent.Parent.RuinTypes)

local Rooms: RuinTypes.RoomsConfig = {
	-- Grid (design doc: 6x6 grid of 48x48-stud rooms, Sanctum is the central 2x2)
	GridSize = 6,
	CellSize = 48,
	WallHeight = 24, -- GUESS
	WallThickness = 4, -- GUESS: each room builds half of a shared wall
	DoorWidth = 12, -- GUESS
	DoorHeight = 14, -- GUESS
	FloorThickness = 2,

	-- Generation rules
	MaxAttempts = 50, -- regenerate (new derived seed) up to this many times before erroring
	MinSpawnDistance = 3, -- GUESS: grid steps between spawn rooms so squads don't start next door
	WaystoneCount = 3, -- design doc
	MinWaystoneDistance = 2, -- design doc "at least 2 rooms apart"; GUESS: read as grid (Manhattan) distance >= 2
	MinMiddleRingWaystones = 1, -- design doc: at least one survives every wing collapse
	MaxWaystonesPerWing = 1, -- GUESS: so one wing collapse can't take out two exits at once
	PathWanderChance = 0.3, -- GUESS: chance a main path steps sideways instead of inward
	ExtraDoorChance = 0.35, -- GUESS: chance each remaining wall gets a doorway (creates loops)

	-- Room type weights by ring. Middle ring leans toward Vaults and Libraries.
	TypeWeights = {
		Outer = { -- GUESS
			{ value = "Corridor", weight = 35 },
			{ value = "Chamber", weight = 45 },
			{ value = "Library", weight = 12 },
			{ value = "Vault", weight = 8 },
		},
		Middle = { -- GUESS
			{ value = "Corridor", weight = 15 },
			{ value = "Chamber", weight = 40 },
			{ value = "Library", weight = 20 },
			{ value = "Vault", weight = 25 },
		},
	},
	MaxPerRuin = {
		Vault = 3, -- GUESS
		Library = 4, -- GUESS
	},

	-- "Weighted toward the Sanctum": contents are rolled N times and the best roll kept.
	RingRolls = {
		Outer = 1,
		Middle = 2, -- GUESS
		Sanctum = 1,
	},

	-- Contents per room type (counts of loot and enemy spawn markers; actual spawning is milestones 4 and 5)
	Contents = {
		Spawn = { enemies = { min = 0, max = 0 }, loot = { min = 0, max = 0 }, lootChance = 0, mimicChance = 0 },
		Corridor = { enemies = { min = 0, max = 1 }, loot = { min = 1, max = 1 }, lootChance = 0.15, mimicChance = 0 }, -- lootChance GUESS ("rare loot")
		Chamber = { enemies = { min = 1, max = 3 }, loot = { min = 1, max = 2 }, lootChance = 1, mimicChance = 0 },
		Library = { enemies = { min = 1, max = 1 }, loot = { min = 1, max = 2 }, lootChance = 1, mimicChance = 0 }, -- loot count GUESS (Spell Pages)
		Vault = { enemies = { min = 0, max = 0 }, loot = { min = 2, max = 3 }, lootChance = 1, mimicChance = 0.25 }, -- mimicChance GUESS
		Waystone = { enemies = { min = 0, max = 0 }, loot = { min = 0, max = 0 }, lootChance = 0, mimicChance = 0 },
		Sanctum = { enemies = { min = 2, max = 4 }, loot = { min = 4, max = 6 }, lootChance = 1, mimicChance = 0 }, -- GUESS ("best loot")
	},

	-- Greybox templates. Prop x/z are studs from the room centre; doorways are the
	-- 12-stud gaps at the middle of each wall, so props stay off the x = 0 and z = 0 lines.
	Templates = {
		{
			id = "Spawn_Barricades",
			roomType = "Spawn",
			floorColor = { 96, 100, 92 },
			floorMaterial = "Cobblestone",
			props = {
				{ kind = "LowWall", x = -13, z = -13, size = { 10, 4, 2 }, loose = false },
				{ kind = "LowWall", x = 13, z = 13, size = { 10, 4, 2 }, loose = false },
			},
		},
		{
			id = "Corridor_Plain",
			roomType = "Corridor",
			floorColor = { 78, 76, 82 },
			floorMaterial = "Slate",
			props = {
				{ kind = "Rubble", x = -15, z = 16, size = { 3, 2, 3 }, loose = true },
				{ kind = "Rubble", x = 17, z = -14, size = { 2, 2, 2 }, loose = true },
			},
		},
		{
			id = "Corridor_Arches",
			roomType = "Corridor",
			floorColor = { 74, 72, 80 },
			floorMaterial = "Slate",
			props = {
				{ kind = "Pillar", x = -16, z = -16, size = { 3, 24, 3 }, loose = false },
				{ kind = "Pillar", x = 16, z = -16, size = { 3, 24, 3 }, loose = false },
				{ kind = "Pillar", x = -16, z = 16, size = { 3, 24, 3 }, loose = false },
				{ kind = "Pillar", x = 16, z = 16, size = { 3, 24, 3 }, loose = false },
			},
		},
		{
			id = "Chamber_Pillars",
			roomType = "Chamber",
			floorColor = { 86, 82, 90 },
			floorMaterial = "Cobblestone",
			props = {
				{ kind = "Pillar", x = -12, z = -12, size = { 4, 20, 4 }, loose = false },
				{ kind = "Pillar", x = 12, z = -12, size = { 4, 20, 4 }, loose = false },
				{ kind = "Pillar", x = -12, z = 12, size = { 4, 20, 4 }, loose = false },
				{ kind = "Pillar", x = 12, z = 12, size = { 4, 20, 4 }, loose = false },
				{ kind = "Crate", x = 6, z = -17, size = { 4, 4, 4 }, loose = true, color = { 110, 84, 58 }, material = "WoodPlanks" },
				{ kind = "Crate", x = -18, z = 6, size = { 4, 4, 4 }, loose = true, color = { 110, 84, 58 }, material = "WoodPlanks" },
			},
		},
		{
			id = "Chamber_Collapsed",
			roomType = "Chamber",
			floorColor = { 80, 76, 84 },
			floorMaterial = "Cobblestone",
			props = {
				{ kind = "RubblePile", x = -12, z = 10, size = { 10, 6, 8 }, loose = false },
				{ kind = "BrokenPillar", x = 14, z = -12, size = { 4, 10, 4 }, loose = false },
				{ kind = "Rubble", x = 9, z = 14, size = { 3, 2, 2 }, loose = true },
				{ kind = "Rubble", x = -16, z = -14, size = { 2, 2, 3 }, loose = true },
				{ kind = "Rubble", x = 17, z = 7, size = { 2, 2, 2 }, loose = true },
			},
		},
		{
			id = "Library_Stacks",
			roomType = "Library",
			floorColor = { 92, 72, 56 },
			floorMaterial = "WoodPlanks",
			props = {
				{ kind = "Bookshelf", x = -14, z = -16, size = { 12, 12, 2 }, loose = false, color = { 84, 58, 40 }, material = "Wood" },
				{ kind = "Bookshelf", x = 14, z = -16, size = { 12, 12, 2 }, loose = false, color = { 84, 58, 40 }, material = "Wood" },
				{ kind = "Bookshelf", x = -14, z = 16, size = { 12, 12, 2 }, loose = false, color = { 84, 58, 40 }, material = "Wood" },
				{ kind = "Bookshelf", x = 14, z = 16, size = { 12, 12, 2 }, loose = false, color = { 84, 58, 40 }, material = "Wood" },
				{ kind = "ReadingTable", x = 0, z = 0, size = { 8, 3, 4 }, loose = false, color = { 96, 68, 46 }, material = "Wood" },
				{ kind = "Book", x = -10, z = -13, size = { 1, 1.5, 1 }, loose = true, color = { 120, 40, 40 }, material = "SmoothPlastic" },
				{ kind = "Book", x = 11, z = 13, size = { 1, 1.5, 1 }, loose = true, color = { 40, 60, 120 }, material = "SmoothPlastic" },
			},
		},
		{
			id = "Vault_Pedestals",
			roomType = "Vault",
			floorColor = { 96, 84, 52 },
			floorMaterial = "Marble",
			props = {
				{ kind = "Pedestal", x = -10, z = -10, size = { 3, 4, 3 }, loose = false, color = { 150, 130, 80 } },
				{ kind = "Pedestal", x = 10, z = -10, size = { 3, 4, 3 }, loose = false, color = { 150, 130, 80 } },
				{ kind = "Pedestal", x = 10, z = 10, size = { 3, 4, 3 }, loose = false, color = { 150, 130, 80 } },
			},
		},
		{
			id = "Waystone_Circle",
			roomType = "Waystone",
			floorColor = { 64, 80, 96 },
			floorMaterial = "Slate",
			props = {
				{ kind = "StandingStone", x = -12, z = -12, size = { 3, 7, 3 }, loose = false },
				{ kind = "StandingStone", x = 12, z = -12, size = { 3, 7, 3 }, loose = false },
				{ kind = "StandingStone", x = -12, z = 12, size = { 3, 7, 3 }, loose = false },
				{ kind = "StandingStone", x = 12, z = 12, size = { 3, 7, 3 }, loose = false },
			},
		},
		{
			id = "Sanctum_Hall",
			roomType = "Sanctum",
			floorColor = { 58, 44, 74 },
			floorMaterial = "Marble",
			props = {}, -- the Sanctum's props are SanctumProps, placed around its centre
		},
	},

	WallColors = {
		Outer = { 88, 84, 92 },
		Middle = { 70, 64, 80 },
		Sanctum = { 60, 46, 78 },
	},
	WallMaterial = "Slate",

	LootSpotOffsets = { { -16, -6 }, { 16, 6 }, { -6, 12 }, { 6, -12 }, { -19, 8 }, { 19, -8 } },
	EnemySpotOffsets = { { -8, 4 }, { 8, -4 }, { 4, 8 }, { -4, -8 } },
	PlayerSpawnOffsets = { { -6, -6 }, { 6, -6 }, { -6, 6 }, { 6, 6 } },

	-- The Sanctum is 96x96; these are studs from its centre.
	SanctumLootOffsets = { { -20, -20 }, { 20, -20 }, { -20, 20 }, { 20, 20 }, { 0, -32 }, { 0, 32 } },
	SanctumEnemyOffsets = { { -32, 0 }, { 32, 0 }, { 0, -16 }, { 0, 16 } },
	SanctumProps = {
		{ kind = "Dais", x = 0, z = 0, size = { 24, 1.5, 24 }, loose = false, color = { 80, 60, 104 }, material = "Marble" },
		{ kind = "Pillar", x = -30, z = -30, size = { 6, 28, 6 }, loose = false },
		{ kind = "Pillar", x = 30, z = -30, size = { 6, 28, 6 }, loose = false },
		{ kind = "Pillar", x = -30, z = 30, size = { 6, 28, 6 }, loose = false },
		{ kind = "Pillar", x = 30, z = 30, size = { 6, 28, 6 }, loose = false },
	},
}

return Rooms
