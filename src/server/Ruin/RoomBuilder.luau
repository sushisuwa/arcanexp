--!strict
--[[
	RoomBuilder: turns a generated layout into greybox parts.

	Each room is a Model "Room_x_y" with a Floor, half-thickness walls on all four
	sides (two neighbours' halves make one full wall, so a wall survives when the
	room behind it collapses), doorways where the layout has doors, template props,
	and Attachment markers on the Floor for later milestones:
	  LootSpot, MimicSpot, EnemySpot, PlayerSpawn, WaystoneSpot.

	RoomDressing then adds the detail layer (trim, ceiling, torches, banners,
	dressed props); see RoomDressing.luau and Config/Visuals.

	Hand-built Studio models can replace the greybox later: only this file changes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local RuinTypes = require(Shared.RuinTypes)
local SeededRandom = require(Shared.SeededRandom)
local RuinGrid = require(Shared.Ruin.RuinGrid)
local RoomDressing = require(script.Parent.RoomDressing)

type Layout = RuinTypes.Layout
type Cell = RuinTypes.Cell
type RoomsConfig = RuinTypes.RoomsConfig
type PropDef = RuinTypes.PropDef
type Vec2 = RuinTypes.Vec2
type Vec3 = RuinTypes.Vec3

export type BuiltRuin = {
	model: Model,
	rooms: { [number]: Model }, -- by cell index
	spawnCFrames: { { CFrame } }, -- one list per spawn room, in layout.spawns order
	waystoneParts: { BasePart },
	finalPortal: BasePart,
	origin: Vector3,
	sanctumCenter: Vector3,
}

local MARKER_SALT = 1000
local DRESSING_SALT = 2000

local RoomBuilder = {}

local function rgb(c: Vec3): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local materialCache: { [string]: Enum.Material } = {}
local function material(name: string): Enum.Material
	local cached = materialCache[name]
	if cached then
		return cached
	end
	local ok, result = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	local value: Enum.Material = if ok and typeof(result) == "EnumItem" then result else Enum.Material.SmoothPlastic
	materialCache[name] = value
	return value
end

local function makePart(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	mat: Enum.Material,
	parent: Instance,
	anchored: boolean
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = mat
	part.Anchored = anchored
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function buildWall(
	room: Model,
	center: Vector3,
	dir: number,
	hasDoor: boolean,
	cfg: RoomsConfig,
	color: Color3,
	mat: Enum.Material
)
	local cellSize = cfg.CellSize
	local height = cfg.WallHeight
	local t = cfg.WallThickness / 2
	local alongX = dir == RuinGrid.N or dir == RuinGrid.S
	-- East/west walls are shortened so they don't overlap the north/south walls at corners.
	local length = if alongX then cellSize else cellSize - 2 * t
	local normal = Vector3.new(RuinGrid.DX[dir], 0, RuinGrid.DY[dir])
	local axis = if alongX then Vector3.xAxis else Vector3.zAxis
	local base = center + normal * (cellSize / 2 - t / 2)

	local function piece(name: string, offsetAlong: number, bottom: number, len: number, h: number)
		local size = if alongX then Vector3.new(len, h, t) else Vector3.new(t, h, len)
		local pos = base + axis * offsetAlong + Vector3.new(0, bottom + h / 2, 0)
		makePart(name, size, CFrame.new(pos), color, mat, room, true)
	end

	if not hasDoor then
		piece("Wall", 0, 0, length, height)
		return
	end
	local door = cfg.DoorWidth
	local segment = (length - door) / 2
	local offset = door / 2 + segment / 2
	piece("Wall", offset, 0, segment, height)
	piece("Wall", -offset, 0, segment, height)
	local lintel = height - cfg.DoorHeight
	if lintel > 0 then
		piece("Lintel", 0, cfg.DoorHeight, door, lintel)
	end
end

local function buildProps(parent: Instance, props: { PropDef }, center: Vector3, wallColor: Color3, wallMat: Enum.Material)
	for _, prop in props do
		local size = Vector3.new(prop.size[1], prop.size[2], prop.size[3])
		local pos = center + Vector3.new(prop.x, (prop.y or 0) + size.Y / 2, prop.z)
		local color = if prop.color then rgb(prop.color) else wallColor
		local mat = if prop.material then material(prop.material) else wallMat
		makePart(prop.kind, size, CFrame.new(pos), color, mat, parent, not prop.loose)
	end
end

local function addMarker(floor: BasePart, name: string, worldPos: Vector3): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.Parent = floor
	attachment.WorldPosition = worldPos
	return attachment
end

local function addMarkers(floor: BasePart, name: string, count: number, offsets: { Vec2 }, center: Vector3, rng: SeededRandom.SeededRandom): { Vec2 }
	local pool = table.clone(offsets)
	rng:Shuffle(pool)
	for i = 1, math.min(count, #pool) do
		addMarker(floor, name, center + Vector3.new(pool[i][1], 0, pool[i][2]))
	end
	-- Return what's left so a second marker type doesn't reuse a spot.
	local rest: { Vec2 } = {}
	for i = count + 1, #pool do
		table.insert(rest, pool[i])
	end
	return rest
end

function RoomBuilder.build(layout: Layout, cfg: RoomsConfig, origin: Vector3): BuiltRuin
	local size = layout.gridSize
	local cellSize = cfg.CellSize

	local templates: { [string]: RuinTypes.RoomTemplate } = {}
	for _, template in cfg.Templates do
		templates[template.id] = template
	end

	local model = Instance.new("Model")
	model.Name = "Ruin"
	model:SetAttribute("Seed", layout.seed)
	model:SetAttribute("Attempt", layout.attempt)
	model:SetAttribute("GridSize", size)
	model:SetAttribute("CellSize", cellSize)
	model:SetAttribute("OriginX", origin.X)
	model:SetAttribute("OriginY", origin.Y)
	model:SetAttribute("OriginZ", origin.Z)

	local roomsFolder = Instance.new("Folder")
	roomsFolder.Name = "Rooms"
	roomsFolder.Parent = model

	local function cellCenter(cell: Cell): Vector3
		local ox, oz = RuinGrid.cellCenterOffset(cell.x, cell.y, size, cellSize)
		return origin + Vector3.new(ox, 0, oz)
	end

	local sanctumCenter = Vector3.zero
	for _, index in layout.sanctum do
		sanctumCenter += cellCenter(layout.cells[index])
	end
	sanctumCenter /= #layout.sanctum

	local rooms: { [number]: Model } = {}
	local spawnCFramesByCell: { [number]: { CFrame } } = {}
	local waystoneParts: { BasePart } = {}
	local finalPortal: Part? = nil

	for _, cell in layout.cells do
		local template = templates[cell.templateId]
		assert(template, `unknown template {cell.templateId}`)
		local center = cellCenter(cell)
		local wallColor = rgb(cfg.WallColors[cell.ring])
		local wallMat = material(cfg.WallMaterial)

		local room = Instance.new("Model")
		room.Name = `Room_{cell.x}_{cell.y}`
		room:SetAttribute("CellIndex", cell.index)
		room:SetAttribute("X", cell.x)
		room:SetAttribute("Y", cell.y)
		room:SetAttribute("RoomType", cell.roomType)
		room:SetAttribute("Ring", cell.ring)
		room:SetAttribute("Wing", cell.wing)
		room:SetAttribute("TemplateId", cell.templateId)

		local floor = makePart(
			"Floor",
			Vector3.new(cellSize, cfg.FloorThickness, cellSize),
			CFrame.new(center - Vector3.new(0, cfg.FloorThickness / 2, 0)),
			rgb(template.floorColor),
			material(template.floorMaterial),
			room,
			true
		)
		room.PrimaryPart = floor

		local walls: { RoomDressing.WallKind } = {}
		for dir = 1, 4 do
			local n = RuinGrid.neighborIndex(cell.index, dir, size)
			local internalSanctum = n ~= nil and cell.ring == "Sanctum" and layout.cells[n].ring == "Sanctum"
			if internalSanctum then
				walls[dir] = "none"
			else
				buildWall(room, center, dir, cell.doors[dir], cfg, wallColor, wallMat)
				walls[dir] = if cell.doors[dir] then "door" else "solid"
			end
		end

		local props = Instance.new("Folder")
		props.Name = "Props"
		props.Parent = room
		buildProps(props, template.props, center, wallColor, wallMat)

		local rng = SeededRandom.new(SeededRandom.derive(layout.seed, MARKER_SALT + cell.index))
		local isSanctumAnchor = cell.roomType == "Sanctum" and cell.index == layout.sanctum[1]
		local markerCenter = if isSanctumAnchor then sanctumCenter else center
		local lootOffsets = if isSanctumAnchor then cfg.SanctumLootOffsets else cfg.LootSpotOffsets
		local enemyOffsets = if isSanctumAnchor then cfg.SanctumEnemyOffsets else cfg.EnemySpotOffsets
		local remaining = addMarkers(floor, "LootSpot", cell.lootSpots, lootOffsets, markerCenter, rng)
		if cell.hasMimic then
			addMarkers(floor, "MimicSpot", 1, remaining, markerCenter, rng)
		end
		addMarkers(floor, "EnemySpot", cell.enemySpots, enemyOffsets, markerCenter, rng)

		if cell.roomType == "Spawn" then
			local list: { CFrame } = {}
			for _, offset in cfg.PlayerSpawnOffsets do
				local pos = center + Vector3.new(offset[1], 0, offset[2])
				addMarker(floor, "PlayerSpawn", pos)
				local stand = pos + Vector3.new(0, 3, 0)
				table.insert(list, CFrame.lookAt(stand, Vector3.new(origin.X, stand.Y, origin.Z)))
			end
			spawnCFramesByCell[cell.index] = list
		elseif cell.roomType == "Waystone" then
			local pillar = makePart(
				"Waystone",
				Vector3.new(4, 10, 4),
				CFrame.new(center + Vector3.new(0, 5, 0)),
				Color3.fromRGB(70, 78, 90),
				Enum.Material.Slate,
				room,
				true
			)
			pillar:SetAttribute("Waystone", true)
			pillar:SetAttribute("Lost", false)
			pillar:SetAttribute("CellIndex", cell.index)
			local crystal = makePart(
				"WaystoneCrystal",
				Vector3.new(2, 3, 2),
				CFrame.new(center + Vector3.new(0, 11.5, 0)) * CFrame.Angles(0, math.rad(45), 0),
				Color3.fromRGB(90, 220, 255),
				Enum.Material.Neon,
				room,
				true
			)
			crystal.CanCollide = false
			local light = Instance.new("PointLight")
			light.Color = crystal.Color
			light.Range = 18
			light.Brightness = 1.5
			light.Parent = crystal
			addMarker(floor, "WaystoneSpot", center)
			table.insert(waystoneParts, pillar)
		elseif isSanctumAnchor then
			buildProps(props, cfg.SanctumProps, sanctumCenter, wallColor, wallMat)
			local portal = makePart(
				"FinalPortal",
				Vector3.new(1, 14, 14),
				CFrame.new(sanctumCenter + Vector3.new(0, 9, 0)) * CFrame.Angles(0, math.rad(90), 0),
				Color3.fromRGB(170, 90, 255),
				Enum.Material.Neon,
				room,
				true
			)
			portal.Shape = Enum.PartType.Cylinder
			portal.Transparency = 1
			portal.CanCollide = false
			portal.CanQuery = false
			portal:SetAttribute("Open", false)
			local light = Instance.new("PointLight")
			light.Color = portal.Color
			light.Range = 40
			light.Brightness = 3
			light.Enabled = false
			light.Parent = portal
			addMarker(floor, "FinalPortalSpot", sanctumCenter)
			finalPortal = portal
		end

		RoomDressing.dress({
			room = room,
			center = center,
			cell = cell,
			cfg = cfg,
			walls = walls,
			wallColor = wallColor,
			wallMaterial = wallMat,
			floorColor = floor.Color,
			rng = SeededRandom.new(SeededRandom.derive(layout.seed, DRESSING_SALT + cell.index)),
		})

		room.Parent = roomsFolder
		rooms[cell.index] = room
	end

	local spawnCFrames: { { CFrame } } = {}
	for _, index in layout.spawns do
		table.insert(spawnCFrames, spawnCFramesByCell[index])
	end

	assert(finalPortal, "the Sanctum anchor room was not built")
	return {
		model = model,
		rooms = rooms,
		spawnCFrames = spawnCFrames,
		waystoneParts = waystoneParts,
		finalPortal = finalPortal,
		origin = origin,
		sanctumCenter = sanctumCenter,
	}
end

return RoomBuilder
