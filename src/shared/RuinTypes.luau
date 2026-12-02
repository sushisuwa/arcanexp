--!strict
-- Type definitions for the ruin: generator layout, Unraveling schedule and their config.

export type RoomType = "Spawn" | "Corridor" | "Chamber" | "Library" | "Vault" | "Waystone" | "Sanctum"
export type Ring = "Outer" | "Middle" | "Sanctum"
export type Wing = "North" | "East" | "South" | "West"

-- Grid coordinates: x grows east (+X in the world), y grows south (+Z in the world).
-- Directions are numbers so they can index arrays: 1 = N, 2 = E, 3 = S, 4 = W.
export type Direction = number

export type Cell = {
	index: number, -- y * gridSize + x + 1
	x: number, -- 0-based column
	y: number, -- 0-based row (0 = north edge)
	ring: Ring,
	wing: Wing?, -- set only for the outer ring
	roomType: RoomType,
	templateId: string,
	doors: { boolean }, -- [Direction] = doorway open on that side
	onMainPath: boolean, -- part of a carved spawn -> Sanctum path
	spawnEdge: Wing?, -- set only for Spawn rooms: which map edge it serves
	lootSpots: number,
	enemySpots: number,
	hasMimic: boolean,
}

export type Layout = {
	seed: number,
	attempt: number, -- which generation attempt passed validation (1 = first try)
	gridSize: number,
	cells: { Cell },
	spawns: { number }, -- cell indices, in edge order North, East, South, West
	waystones: { number }, -- cell indices
	sanctum: { number }, -- cell indices, lowest first (the first is the "anchor" cell)
}

-- Unraveling (collapse timer)
export type WingState = "Stable" | "Warning" | "Collapsed"
export type UnravelingEventKind = "WingWarning" | "WingCollapse" | "FinalPortalOpen" | "RuinWarning" | "RuinCollapse"

export type UnravelingEvent = {
	time: number, -- seconds since raid start
	kind: UnravelingEventKind,
	wing: Wing?,
}

export type UnravelingSchedule = {
	seed: number,
	duration: number,
	wingOrder: { Wing },
	events: { UnravelingEvent }, -- sorted by time
}

export type UnravelingState = {
	wings: { [string]: WingState },
	ruin: WingState,
	finalPortalOpen: boolean,
}

-- Config shapes. Vectors are plain arrays so config stays pure data.
export type Vec2 = { number } -- { x, z } in studs from the room centre
export type Vec3 = { number }
export type CountRange = { min: number, max: number }

export type RoomContents = {
	enemies: CountRange,
	loot: CountRange,
	lootChance: number, -- chance the room gets any loot at all
	mimicChance: number,
}

export type WeightedRoomType = { value: RoomType, weight: number }

export type PropDef = {
	kind: string, -- becomes the Part's name
	x: number,
	z: number,
	size: Vec3,
	loose: boolean, -- unanchored, so explosions scatter it
	y: number?, -- extra height above the floor
	color: Vec3?, -- RGB 0-255; defaults to the ring's wall colour
	material: string?, -- Enum.Material name; defaults to the wall material
}

export type RoomTemplate = {
	id: string,
	roomType: RoomType,
	floorColor: Vec3,
	floorMaterial: string,
	props: { PropDef },
}

export type RoomsConfig = {
	GridSize: number,
	CellSize: number,
	WallHeight: number,
	WallThickness: number,
	DoorWidth: number,
	DoorHeight: number,
	FloorThickness: number,

	MaxAttempts: number,
	MinSpawnDistance: number,
	WaystoneCount: number,
	MinWaystoneDistance: number,
	MinMiddleRingWaystones: number,
	MaxWaystonesPerWing: number,
	PathWanderChance: number,
	ExtraDoorChance: number,

	TypeWeights: { [string]: { WeightedRoomType } }, -- by Ring
	MaxPerRuin: { [string]: number }, -- by RoomType
	RingRolls: { [string]: number }, -- by Ring: best-of-N rolls for contents
	Contents: { [string]: RoomContents }, -- by RoomType
	Templates: { RoomTemplate },

	WallColors: { [string]: Vec3 }, -- by Ring
	WallMaterial: string,
	LootSpotOffsets: { Vec2 },
	EnemySpotOffsets: { Vec2 },
	PlayerSpawnOffsets: { Vec2 },
	SanctumLootOffsets: { Vec2 },
	SanctumEnemyOffsets: { Vec2 },
	SanctumProps: { PropDef },
}

export type RaidConfig = {
	Duration: number,
	FirstWingCollapse: number,
	WingCollapseInterval: number,
	WarningLead: number,
	FinalPortalTime: number,

	RuinOrigin: Vec3,
	CollapseKillCheckInterval: number,
	DebrisLifetime: number,
	WarningTint: Vec3,
	WarningTintAlpha: number,
	CracksPerRoom: number,
	RumbleIntensity: number,

	DebugAutoStartInStudio: boolean,
	DebugTimeScale: number,
	DebugLoop: boolean,
	DebugLoopDelay: number,
}

return {}
