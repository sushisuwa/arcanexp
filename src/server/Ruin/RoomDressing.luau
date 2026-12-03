--!strict
--[[
	RoomDressing: the detail layer on top of RoomBuilder's greybox rooms.

	Every room gets a "shell": skirting and a cornice along its walls, pilasters,
	corner columns, framed doorways with a glowing keystone rune, a ceiling with
	wooden beams, a darker floor border, two wall torches and (on a solid wall)
	a banner in the ring's colour. Props are dressed by kind (pillars get a plinth
	and capital, crates get iron bands, low walls get capstones), and some
	templates get extras from Config/Visuals Rooms.Templates (braziers, a rune
	circle in the floor, candles).

	Gameplay rule: dressing never changes how the room plays. Everything here is
	CanCollide/CanQuery/CanTouch false (so it can't block shots, line of sight,
	pathing, pickups or Blink), except the ceiling, the corner columns and the
	brazier stands, which are solid like the walls they sit in. All of it lives
	inside the room Model, so the Unraveling tints and drops it with the room.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local RuinTypes = require(Shared.RuinTypes)
local SeededRandom = require(Shared.SeededRandom)
local RuinGrid = require(Shared.Ruin.RuinGrid)
local Visuals = require(Shared.Config.Visuals)

type Cell = RuinTypes.Cell
type RoomsConfig = RuinTypes.RoomsConfig

export type WallKind = "solid" | "door" | "none"

export type Context = {
	room: Model,
	center: Vector3, -- floor top at the room's centre
	cell: Cell,
	cfg: RoomsConfig,
	walls: { WallKind }, -- by direction (RuinGrid.N/E/S/W)
	wallColor: Color3,
	wallMaterial: Enum.Material,
	floorColor: Color3,
	rng: SeededRandom.SeededRandom,
}

local V = Visuals.Rooms
local BLACK = Color3.new(0, 0, 0)
local WHITE = Color3.new(1, 1, 1)
local FLAT = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder lying flat (axis up)

local RoomDressing = {}

local function darken(color: Color3, factor: number): Color3
	return color:Lerp(BLACK, 1 - factor)
end

local function lighten(color: Color3, amount: number): Color3
	return color:Lerp(WHITE, amount)
end

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, solid: boolean?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = solid == true
	p.CanQuery = solid == true
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function cylinder(parent: Instance, name: string, height: number, diameter: number, cframe: CFrame, color: Color3, material: Enum.Material, solid: boolean?): Part
	local p = part(parent, name, Vector3.new(height, diameter, diameter), cframe * FLAT, color, material, solid)
	p.Shape = Enum.PartType.Cylinder
	return p
end

local function fire(holder: BasePart, size: number, heat: number)
	local f = Instance.new("Fire")
	f.Size = size
	f.Heat = heat
	f.Color = Color3.fromRGB(255, 120, 40)
	f.SecondaryColor = Color3.fromRGB(255, 210, 110)
	f.Parent = holder
end

local function light(holder: BasePart, color: Color3, range: number, brightness: number, shadows: boolean)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = shadows
	l.Parent = holder
end

---------------------------------------------------------------------------
-- Wall frames
---------------------------------------------------------------------------

-- A CFrame on a wall's inner face at (along, height): X runs along the wall,
-- Y is up and Z points into the room.
local function wallFrame(ctx: Context, dir: number): CFrame
	local cfg = ctx.cfg
	local normal = Vector3.new(RuinGrid.DX[dir], 0, RuinGrid.DY[dir])
	local inward = -normal
	local face = ctx.center + normal * (cfg.CellSize / 2 - cfg.WallThickness / 2)
	local along = Vector3.yAxis:Cross(inward) -- right-handed: along x up = inward
	return CFrame.fromMatrix(face, along, Vector3.yAxis, inward)
end

-- A box on the wall: spans [a0, a1] along it, [y0, y1] up it, `depth` into the room.
local function onWall(parent: Instance, frame: CFrame, name: string, a0: number, a1: number, y0: number, y1: number, depth: number, color: Color3, material: Enum.Material, solid: boolean?): Part
	local size = Vector3.new(a1 - a0, y1 - y0, depth)
	return part(parent, name, size, frame * CFrame.new((a0 + a1) / 2, (y0 + y1) / 2, depth / 2), color, material, solid)
end

local function buildWallTrim(folder: Instance, ctx: Context, dir: number, kind: WallKind, trim: Color3, accent: Color3)
	local cfg = ctx.cfg
	local frame = wallFrame(ctx, dir)
	local half = cfg.CellSize / 2 - cfg.WallThickness / 2
	local door = cfg.DoorWidth / 2
	local height = cfg.WallHeight
	local stone = Enum.Material.Slate

	-- Skirting along the floor (broken by the doorway).
	if kind == "door" then
		onWall(folder, frame, "Skirting", -half, -door, 0, 1.4, 0.5, trim, stone)
		onWall(folder, frame, "Skirting", door, half, 0, 1.4, 0.5, trim, stone)
	else
		onWall(folder, frame, "Skirting", -half, half, 0, 1.4, 0.5, trim, stone)
	end
	-- Cornice and a thin moulding under it.
	onWall(folder, frame, "Cornice", -half, half, height - 1.2, height, 0.9, trim, stone)
	onWall(folder, frame, "Moulding", -half, half, height - 1.7, height - 1.2, 0.45, darken(trim, 0.85), stone)
	-- Pilasters (the torches hang on these).
	for _, a in { -14, 14 } do
		onWall(folder, frame, "Pilaster", a - 0.9, a + 0.9, 0, height - 1.2, 0.6, darken(ctx.wallColor, 0.88), ctx.wallMaterial)
	end
	if kind == "door" then
		local top = cfg.DoorHeight
		onWall(folder, frame, "DoorJamb", -door - 1.2, -door, 0, top, 0.9, trim, stone)
		onWall(folder, frame, "DoorJamb", door, door + 1.2, 0, top, 0.9, trim, stone)
		onWall(folder, frame, "DoorHeader", -door - 1.2, door + 1.2, top, top + 1.3, 1.0, trim, stone)
		onWall(folder, frame, "Keystone", -0.8, 0.8, top - 0.3, top + 1.9, 1.2, darken(trim, 0.9), stone)
		local rune = onWall(folder, frame, "KeystoneRune", -0.35, 0.35, top + 0.4, top + 1.1, 1.3, accent, Enum.Material.Neon)
		rune.CFrame *= CFrame.Angles(0, 0, math.rad(45))
	end
end

local function buildTorch(folder: Instance, ctx: Context, dir: number, along: number)
	local frame = wallFrame(ctx, dir)
	local y = V.TorchHeight
	local iron = V.IronColor
	onWall(folder, frame, "TorchBracket", along - 0.2, along + 0.2, y - 0.7, y - 0.3, 1.3, iron, Enum.Material.Metal)
	onWall(folder, frame, "TorchPlate", along - 0.4, along + 0.4, y - 1.2, y + 0.2, 0.7, iron, Enum.Material.Metal)
	local cupAt = frame * CFrame.new(along, y - 0.2, 1.4)
	cylinder(folder, "TorchCup", 0.6, 0.8, cupAt, iron, Enum.Material.Metal)
	cylinder(folder, "TorchStick", 0.8, 0.35, cupAt * CFrame.new(0, 0.4, 0), V.BeamWood, Enum.Material.Wood)
	local flame = part(folder, "TorchFlame", Vector3.new(0.4, 0.4, 0.4), cupAt * CFrame.new(0, 0.9, 0), WHITE, Enum.Material.SmoothPlastic)
	flame.Transparency = 1
	fire(flame, 1.8, 6)
	light(flame, V.TorchLight, V.TorchRange, V.TorchBrightness, false)
end

local function buildBanner(folder: Instance, ctx: Context, dir: number)
	local frame = wallFrame(ctx, dir)
	local ring = ctx.cell.ring
	local cloth = V.BannerColor[ring] or V.BannerColor.Outer
	local brass = Visuals.Gear.Brass
	local top = ctx.cfg.WallHeight - 3
	local length = 10
	cylinder(folder, "BannerRod", 5.8, 0.28, frame * CFrame.new(0, top + 0.2, 0.5) * CFrame.Angles(0, 0, math.rad(-90)), brass, Enum.Material.Metal)
	-- The cloth hangs 0.3 studs off the wall, in front of the rod's brackets.
	local cloth3 = frame * CFrame.new(0, 0, 0.3)
	onWall(folder, cloth3, "Banner", -2.5, 2.5, top - length, top, 0.15, cloth, Enum.Material.Fabric)
	onWall(folder, cloth3, "BannerHem", -2.5, 2.5, top - length, top - length + 0.35, 0.2, brass, Enum.Material.Metal)
	onWall(folder, cloth3, "BannerStripe", -2.5, 2.5, top - 1.4, top - 1.1, 0.2, brass, Enum.Material.Metal)
	local emblem = onWall(folder, cloth3, "BannerEmblem", -0.8, 0.8, top - 5.3, top - 3.7, 0.22, brass, Enum.Material.Metal)
	emblem.CFrame *= CFrame.Angles(0, 0, math.rad(45))
	local gem = onWall(folder, cloth3, "BannerGem", -0.3, 0.3, top - 4.8, top - 4.2, 0.3, V.RingAccent[ring] or WHITE, Enum.Material.Neon)
	gem.CFrame *= CFrame.Angles(0, 0, math.rad(45))
end

---------------------------------------------------------------------------
-- Room-wide pieces
---------------------------------------------------------------------------

local function buildShell(folder: Instance, ctx: Context)
	local cfg = ctx.cfg
	local center = ctx.center
	local half = cfg.CellSize / 2 - cfg.WallThickness / 2
	local trim = darken(ctx.wallColor, V.TrimDarken)
	local accent = V.RingAccent[ctx.cell.ring] or WHITE

	for dir = 1, 4 do
		local kind = ctx.walls[dir]
		if kind ~= "none" then
			buildWallTrim(folder, ctx, dir, kind, trim, accent)
		end
	end

	-- Corner columns, where at least one of the two walls meeting there exists.
	for _, corner in { { RuinGrid.N, RuinGrid.E }, { RuinGrid.E, RuinGrid.S }, { RuinGrid.S, RuinGrid.W }, { RuinGrid.W, RuinGrid.N } } do
		local a, b = corner[1], corner[2]
		if ctx.walls[a] ~= "none" or ctx.walls[b] ~= "none" then
			local x = (RuinGrid.DX[a] + RuinGrid.DX[b]) * (half - 1)
			local z = (RuinGrid.DY[a] + RuinGrid.DY[b]) * (half - 1)
			part(folder, "CornerColumn", Vector3.new(2, cfg.WallHeight, 2), CFrame.new(center + Vector3.new(x, cfg.WallHeight / 2, z)), trim, Enum.Material.Slate, true)
		end
	end

	-- Ceiling and beams. The ceiling is solid so spells aimed upward stop on it.
	local ceilingColor = darken(ctx.wallColor, V.CeilingDarken)
	part(folder, "Ceiling", Vector3.new(cfg.CellSize, 1.5, cfg.CellSize), CFrame.new(center + Vector3.new(0, cfg.WallHeight + 0.75, 0)), ceilingColor, Enum.Material.Slate, true)
	for _, z in { -12, 12 } do
		part(folder, "CeilingBeam", Vector3.new(cfg.CellSize, 1.3, 1.3), CFrame.new(center + Vector3.new(0, cfg.WallHeight - 0.65, z)), V.BeamWood, Enum.Material.Wood)
	end

	-- A darker border of floor tiles along the walls.
	local border = darken(ctx.floorColor, 0.75)
	for dir = 1, 4 do
		if ctx.walls[dir] ~= "none" then
			local frame = wallFrame(ctx, dir)
			local strip = part(folder, "FloorBorder", Vector3.new(half * 2, 0.1, 2), frame * CFrame.new(0, 0.05, 1.5), border, Enum.Material.Slate)
			strip.CastShadow = false
		end
	end

	-- Torches on one pair of opposite walls, staggered; a banner on a solid wall.
	local torchWalls = if ctx.rng:Chance(0.5) then { RuinGrid.N, RuinGrid.S } else { RuinGrid.E, RuinGrid.W }
	if ctx.walls[torchWalls[1]] == "none" and ctx.walls[torchWalls[2]] == "none" then
		torchWalls = if torchWalls[1] == RuinGrid.N then { RuinGrid.E, RuinGrid.W } else { RuinGrid.N, RuinGrid.S }
	end
	local side = if ctx.rng:Chance(0.5) then 14 else -14
	for i, dir in torchWalls do
		if ctx.walls[dir] ~= "none" then
			buildTorch(folder, ctx, dir, if i == 1 then side else -side)
		end
	end
	local solid: { number } = {}
	for dir = 1, 4 do
		if ctx.walls[dir] == "solid" then
			table.insert(solid, dir)
		end
	end
	if #solid > 0 then
		buildBanner(folder, ctx, ctx.rng:Pick(solid))
	end
end

---------------------------------------------------------------------------
-- Props, by kind
---------------------------------------------------------------------------

local buildRuneCircle: (folder: Instance, ctx: Context, radius: number, at: Vector3?) -> ()
local buildCandles: (folder: Instance, ctx: Context, x: number, z: number, at: Vector3?) -> ()

-- A frame at a prop's centre with -Z (LookVector) pointing at the room's middle,
-- so "front" is the face players see. X runs to the right along that face.
local function facingFrame(ctx: Context, prop: BasePart): CFrame
	local toCenter = ctx.center - prop.Position
	toCenter = Vector3.new(toCenter.X, 0, toCenter.Z)
	-- Snap to the nearest axis: props sit square to the walls.
	local dir = if math.abs(toCenter.X) > math.abs(toCenter.Z)
		then Vector3.new(math.sign(toCenter.X), 0, 0)
		else Vector3.new(0, 0, if toCenter.Z == 0 then 1 else math.sign(toCenter.Z))
	return CFrame.lookAt(prop.Position, prop.Position + dir)
end

local BOOK_COLORS = {
	Color3.fromRGB(120, 34, 38),
	Color3.fromRGB(38, 58, 112),
	Color3.fromRGB(36, 86, 58),
	Color3.fromRGB(112, 78, 40),
	Color3.fromRGB(70, 40, 90),
	Color3.fromRGB(150, 120, 70),
	Color3.fromRGB(60, 46, 38),
}

-- Shelves along the shelf's long face: boards, side posts, a crown and rows of
-- book spines in mixed colours, with gaps and the odd leaning book.
local function dressBookshelf(folder: Instance, ctx: Context, prop: BasePart)
	local s = prop.Size
	local width = math.max(s.X, s.Z)
	local depth = math.min(s.X, s.Z)
	local frame = facingFrame(ctx, prop)
	local wood = darken(prop.Color, 0.8)
	local edge = lighten(prop.Color, 0.08)
	local B = V.Bookshelf
	local bottom = -s.Y / 2
	part(folder, "ShelfCrown", Vector3.new(width + 0.8, 0.6, depth + 0.8), frame * CFrame.new(0, s.Y / 2 + 0.3, 0), wood, Enum.Material.Wood)
	part(folder, "ShelfPlinth", Vector3.new(width + 0.4, 0.7, depth + 0.4), frame * CFrame.new(0, bottom + 0.35, 0), wood, Enum.Material.Wood)
	for _, side in { -1, 1 } do
		part(folder, "ShelfPost", Vector3.new(0.5, s.Y, 0.35), frame * CFrame.new(side * (width / 2 - 0.25), 0, -(depth / 2 + 0.17)), edge, Enum.Material.Wood)
	end
	local gap = (s.Y - 1.6) / B.Rows
	local inner = width / 2 - 0.6
	for row = 0, B.Rows do
		local y = bottom + 0.8 + row * gap
		part(folder, "ShelfBoard", Vector3.new(width - 0.6, 0.25, 0.5), frame * CFrame.new(0, y, -(depth / 2 + 0.25)), edge, Enum.Material.Wood)
		if row == B.Rows then
			break
		end
		local x = -inner
		while x < inner - 0.3 do
			local w = ctx.rng:NextNumber(B.BookWidth[1], B.BookWidth[2])
			if ctx.rng:NextNumber() < B.GapChance then
				x += w * 1.5
				continue
			end
			w = math.min(w, inner - x)
			local h = gap * ctx.rng:NextNumber(0.62, 0.9)
			local color = BOOK_COLORS[ctx.rng:NextInteger(1, #BOOK_COLORS)]
			local lean = if ctx.rng:NextNumber() < B.LeanChance then math.rad(ctx.rng:NextNumber(-14, 14)) else 0
			local book = part(
				folder,
				"Book",
				Vector3.new(w * 0.92, h, 0.55),
				frame * CFrame.new(x + w / 2, y + 0.125 + h / 2, -(depth / 2 + 0.28)) * CFrame.Angles(0, 0, lean),
				color,
				Enum.Material.SmoothPlastic
			)
			book.CastShadow = false
			if h > gap * 0.75 then -- a gilt band on the taller spines
				local band = part(folder, "BookBand", Vector3.new(w * 0.94, 0.12, 0.57), book.CFrame * CFrame.new(0, h * 0.3, 0), Visuals.Gear.Brass, Enum.Material.Metal)
				band.CastShadow = false
			end
			x += w
		end
	end
end

-- A tabletop overhang, an open book with a ribbon, a scroll and candles.
local function dressReadingTable(folder: Instance, ctx: Context, prop: BasePart)
	local s = prop.Size
	local top = prop.Position + Vector3.new(0, s.Y / 2, 0)
	local wood = darken(prop.Color, 0.85)
	part(folder, "TableTop", Vector3.new(s.X + 0.8, 0.35, s.Z + 0.8), CFrame.new(top + Vector3.new(0, 0.17, 0)), wood, Enum.Material.Wood)
	part(folder, "TableSkirt", Vector3.new(s.X + 0.4, 0.5, s.Z + 0.4), CFrame.new(top - Vector3.new(0, 0.25, 0)), darken(prop.Color, 0.7), Enum.Material.Wood)
	local deskTop = top + Vector3.new(0, 0.35, 0)
	local paper = Color3.fromRGB(232, 220, 190)
	for _, side in { -1, 1 } do
		local page = part(folder, "OpenBookPage", Vector3.new(1.1, 0.08, 1.4), CFrame.new(deskTop + Vector3.new(side * 0.55, 0.1, 0)) * CFrame.Angles(0, 0, math.rad(side * 8)), paper, Enum.Material.SmoothPlastic)
		page.CastShadow = false
	end
	part(folder, "OpenBookCover", Vector3.new(2.4, 0.06, 1.55), CFrame.new(deskTop + Vector3.new(0, 0.03, 0)), Color3.fromRGB(110, 30, 36), Enum.Material.Fabric)
	part(folder, "OpenBookRibbon", Vector3.new(0.12, 0.04, 1.2), CFrame.new(deskTop + Vector3.new(0.1, 0.12, 0.9)), Color3.fromRGB(200, 160, 60), Enum.Material.Fabric)
	local scroll = cylinder(folder, "Scroll", 1.6, 0.35, CFrame.new(deskTop + Vector3.new(-2.6, 0.18, 0.8)) * CFrame.Angles(0, 0, math.rad(90)) * CFrame.Angles(0, math.rad(20), 0), paper, Enum.Material.SmoothPlastic)
	scroll.CastShadow = false
	buildCandles(folder, ctx, 2.8, -0.9, deskTop)
end

-- A stepped base, brass band, capstone and a velvet cushion on top.
local function dressPedestal(folder: Instance, prop: BasePart)
	local s = prop.Size
	local bottom = prop.Position - Vector3.new(0, s.Y / 2, 0)
	local top = prop.Position + Vector3.new(0, s.Y / 2, 0)
	local stone = darken(prop.Color, 0.75)
	part(folder, "PedestalBase", Vector3.new(s.X + 1.4, 0.6, s.Z + 1.4), CFrame.new(bottom + Vector3.new(0, 0.3, 0)), stone, Enum.Material.Marble)
	part(folder, "PedestalStep", Vector3.new(s.X + 0.7, 0.5, s.Z + 0.7), CFrame.new(bottom + Vector3.new(0, 0.85, 0)), prop.Color, Enum.Material.Marble)
	part(folder, "PedestalBand", Vector3.new(s.X + 0.15, 0.3, s.Z + 0.15), CFrame.new(prop.Position + Vector3.new(0, 0.4, 0)), Visuals.Gear.Brass, Enum.Material.Metal)
	part(folder, "PedestalCap", Vector3.new(s.X + 0.8, 0.45, s.Z + 0.8), CFrame.new(top + Vector3.new(0, 0.22, 0)), stone, Enum.Material.Marble)
	local cushion = part(folder, "PedestalCushion", Vector3.new(s.X - 0.4, 0.45, s.Z - 0.4), CFrame.new(top + Vector3.new(0, 0.66, 0)), Color3.fromRGB(120, 24, 40), Enum.Material.Fabric)
	cushion.CastShadow = false
	for _, corner in { Vector3.new(1, 0, 1), Vector3.new(-1, 0, 1), Vector3.new(1, 0, -1), Vector3.new(-1, 0, -1) } do
		local tassel = part(folder, "Tassel", Vector3.new(0.2, 0.4, 0.2), CFrame.new(top + Vector3.new(0, 0.5, 0) + corner * ((s.X - 0.4) / 2)), Visuals.Gear.Brass, Enum.Material.Fabric)
		tassel.CastShadow = false
	end
end

-- Glowing runes carved into every face, a rough capstone and stones at the foot.
local function dressStandingStone(folder: Instance, ctx: Context, prop: BasePart)
	local s = prop.Size
	local accent = V.RingAccent[ctx.cell.ring] or WHITE
	local stone = darken(prop.Color, 0.85)
	part(folder, "StoneCap", Vector3.new(s.X + 0.5, 0.8, s.Z + 0.3), prop.CFrame * CFrame.new(0, s.Y / 2 + 0.3, 0) * CFrame.Angles(math.rad(4), 0, math.rad(-6)), stone, Enum.Material.Rock)
	for i = 0, 3 do
		local face = CFrame.new(prop.Position) * CFrame.Angles(0, math.rad(90 * i), 0) * CFrame.new(0, 0, -(s.Z / 2 + 0.03))
		for j, y in { 1.6, 0.2, -1.3 } do
			local w = if j == 2 then 1.1 else 0.6
			local glyph = part(folder, "StoneRune", Vector3.new(w, 0.22, 0.06), face * CFrame.new(0, y, 0) * CFrame.Angles(0, 0, math.rad(if j == 2 then 0 else 45)), accent, Enum.Material.Neon)
			glyph.CastShadow = false
		end
		local stroke = part(folder, "StoneRune", Vector3.new(0.2, 2.6, 0.06), face * CFrame.new(0, 0.2, 0), accent, Enum.Material.Neon)
		stroke.Transparency = 0.3
		stroke.CastShadow = false
	end
	local foot = prop.Position - Vector3.new(0, s.Y / 2, 0)
	for _ = 1, 4 do
		local angle = ctx.rng:NextNumber(0, math.pi * 2)
		local r = s.X / 2 + ctx.rng:NextNumber(0.4, 1.2)
		local size = ctx.rng:NextNumber(0.6, 1.2)
		part(folder, "FootStone", Vector3.new(size, size * 0.6, size * 0.8), CFrame.new(foot + Vector3.new(math.cos(angle) * r, size * 0.3, math.sin(angle) * r)) * CFrame.Angles(0, angle, math.rad(ctx.rng:NextNumber(-15, 15))), stone, Enum.Material.Rock)
	end
	local glow = part(folder, "StoneGlow", Vector3.new(0.2, 0.2, 0.2), CFrame.new(prop.Position), accent, Enum.Material.SmoothPlastic)
	glow.Transparency = 1
	light(glow, accent, 10, 0.7, false)
end

-- Broken blocks and slabs scattered round the heap.
local function dressRubblePile(folder: Instance, ctx: Context, prop: BasePart)
	local s = prop.Size
	local foot = prop.Position - Vector3.new(0, s.Y / 2, 0)
	for i = 1, 8 do
		local angle = ctx.rng:NextNumber(0, math.pi * 2)
		local rx, rz = s.X / 2 * ctx.rng:NextNumber(0.6, 1.15), s.Z / 2 * ctx.rng:NextNumber(0.6, 1.15)
		local size = Vector3.new(ctx.rng:NextNumber(1, 2.6), ctx.rng:NextNumber(0.6, 1.6), ctx.rng:NextNumber(1, 2.2))
		local height = if i <= 3 then ctx.rng:NextNumber(s.Y * 0.4, s.Y * 0.9) else size.Y / 2
		part(
			folder,
			"RubbleChunk",
			size,
			CFrame.new(foot + Vector3.new(math.cos(angle) * rx, height, math.sin(angle) * rz))
				* CFrame.Angles(math.rad(ctx.rng:NextNumber(-25, 25)), angle, math.rad(ctx.rng:NextNumber(-25, 25))),
			darken(ctx.wallColor, ctx.rng:NextNumber(0.75, 1)),
			Enum.Material.Slate
		)
	end
end

-- The Sanctum dais: a lower step, a brass edge and a big rune circle on top.
local function dressDais(folder: Instance, ctx: Context, prop: BasePart)
	local s = prop.Size
	local bottom = prop.Position - Vector3.new(0, s.Y / 2, 0)
	local top = prop.Position + Vector3.new(0, s.Y / 2, 0)
	part(folder, "DaisStep", Vector3.new(s.X + 3, 0.6, s.Z + 3), CFrame.new(bottom + Vector3.new(0, 0.3, 0)), darken(prop.Color, 0.8), Enum.Material.Marble)
	for _, side in { -1, 1 } do
		part(folder, "DaisEdge", Vector3.new(s.X + 0.3, 0.3, 0.3), CFrame.new(top + Vector3.new(0, -0.1, side * s.Z / 2)), Visuals.Gear.Brass, Enum.Material.Metal)
		part(folder, "DaisEdge", Vector3.new(0.3, 0.3, s.Z + 0.3), CFrame.new(top + Vector3.new(side * s.X / 2, -0.1, 0)), Visuals.Gear.Brass, Enum.Material.Metal)
	end
	buildRuneCircle(folder, ctx, math.min(s.X, s.Z) * 0.4, top)
	for _, corner in { { 1, 1 }, { -1, 1 }, { 1, -1 }, { -1, -1 } } do
		buildCandles(folder, ctx, corner[1] * (s.X / 2 - 1.6), corner[2] * (s.Z / 2 - 1.6), top)
	end
end

local function dressPillar(folder: Instance, prop: BasePart, trim: Color3, ceiling: number, broken: boolean)
	local size = prop.Size
	local w = math.max(size.X, size.Z)
	local bottom = prop.Position - Vector3.new(0, size.Y / 2, 0)
	part(folder, "Plinth", Vector3.new(w + 1.4, 1.2, w + 1.4), CFrame.new(bottom + Vector3.new(0, 0.6, 0)), trim, Enum.Material.Slate)
	part(folder, "PillarBase", Vector3.new(w + 0.7, 0.5, w + 0.7), CFrame.new(bottom + Vector3.new(0, 1.45, 0)), lighten(trim, 0.12), Enum.Material.Slate)
	if broken then
		return
	end
	local top = math.min(size.Y, ceiling)
	part(folder, "Capital", Vector3.new(w + 1.4, 1.0, w + 1.4), CFrame.new(bottom + Vector3.new(0, top - 0.5, 0)), trim, Enum.Material.Slate)
	part(folder, "PillarNeck", Vector3.new(w + 0.7, 0.5, w + 0.7), CFrame.new(bottom + Vector3.new(0, top - 1.25, 0)), lighten(trim, 0.12), Enum.Material.Slate)
end

local function dressCrate(folder: Instance, prop: BasePart)
	-- Crates are loose (explosions scatter them), so the bands are welded on.
	local s = prop.Size
	for _, z in { -0.3, 0.3 } do
		local band = part(folder, "CrateBand", Vector3.new(s.X + 0.1, s.Y + 0.1, 0.3), prop.CFrame * CFrame.new(0, 0, s.Z * z), V.IronColor, Enum.Material.Metal)
		band.Anchored = prop.Anchored
		band.Massless = true
		band.Parent = prop
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = prop
		weld.Part1 = band
		weld.Parent = band
	end
end

local function dressProps(folder: Instance, ctx: Context)
	local props = ctx.room:FindFirstChild("Props")
	if not props then
		return
	end
	local trim = darken(ctx.wallColor, V.TrimDarken)
	for _, prop in props:GetChildren() do
		if not prop:IsA("BasePart") then
			continue
		end
		if prop.Name == "Pillar" then
			dressPillar(folder, prop, trim, ctx.cfg.WallHeight, false)
		elseif prop.Name == "BrokenPillar" then
			dressPillar(folder, prop, trim, ctx.cfg.WallHeight, true)
		elseif prop.Name == "Crate" then
			dressCrate(folder, prop)
		elseif prop.Name == "LowWall" then
			local s = prop.Size
			part(folder, "Capstone", Vector3.new(s.X + 0.6, 0.5, s.Z + 0.6), prop.CFrame * CFrame.new(0, s.Y / 2 + 0.2, 0), trim, Enum.Material.Slate)
		elseif prop.Name == "Bookshelf" then
			dressBookshelf(folder, ctx, prop)
		elseif prop.Name == "ReadingTable" then
			dressReadingTable(folder, ctx, prop)
		elseif prop.Name == "Pedestal" then
			dressPedestal(folder, prop)
		elseif prop.Name == "StandingStone" then
			dressStandingStone(folder, ctx, prop)
		elseif prop.Name == "RubblePile" then
			dressRubblePile(folder, ctx, prop)
		elseif prop.Name == "Dais" then
			dressDais(folder, ctx, prop)
		end
	end
end

---------------------------------------------------------------------------
-- Template extras
---------------------------------------------------------------------------

local function buildBrazier(folder: Instance, ctx: Context, x: number, z: number)
	local base = ctx.center + Vector3.new(x, 0, z)
	local iron = V.IronColor
	cylinder(folder, "BrazierFoot", 0.4, 2.2, CFrame.new(base + Vector3.new(0, 0.2, 0)), iron, Enum.Material.Metal, true)
	cylinder(folder, "BrazierStand", 2.8, 0.8, CFrame.new(base + Vector3.new(0, 1.8, 0)), iron, Enum.Material.Metal, true)
	cylinder(folder, "BrazierBowl", 0.9, 3.2, CFrame.new(base + Vector3.new(0, 3.5, 0)), iron, Enum.Material.Metal, true)
	cylinder(folder, "BrazierRim", 0.25, 3.5, CFrame.new(base + Vector3.new(0, 3.95, 0)), Visuals.Gear.Brass, Enum.Material.Metal)
	cylinder(folder, "BrazierCoals", 0.2, 2.7, CFrame.new(base + Vector3.new(0, 4.0, 0)), Color3.fromRGB(255, 110, 40), Enum.Material.Neon)
	local flame = part(folder, "BrazierFlame", Vector3.new(0.5, 0.5, 0.5), CFrame.new(base + Vector3.new(0, 4.6, 0)), WHITE, Enum.Material.SmoothPlastic)
	flame.Transparency = 1
	fire(flame, 4, 9)
	light(flame, V.TorchLight, V.BrazierRange, V.BrazierBrightness, true)
end

function buildRuneCircle(folder: Instance, ctx: Context, radius: number, at: Vector3?)
	local accent = V.RingAccent[ctx.cell.ring] or WHITE
	local at = at or ctx.center
	local function disc(name: string, diameter: number, height: number, color: Color3, material: Enum.Material, transparency: number)
		local d = cylinder(folder, name, 0.04, diameter, CFrame.new(at + Vector3.new(0, height, 0)), color, material)
		d.Transparency = transparency
		d.CastShadow = false
	end
	disc("RuneRing", radius * 2, 0.02, accent, Enum.Material.Neon, 0.35)
	disc("RuneFill", radius * 2 - 0.8, 0.05, darken(ctx.floorColor, 0.8), Enum.Material.Slate, 0)
	disc("RuneRingInner", radius * 1.25, 0.08, accent, Enum.Material.Neon, 0.45)
	disc("RuneFillInner", radius * 1.25 - 0.6, 0.11, darken(ctx.floorColor, 0.9), Enum.Material.Slate, 0)
	for i = 0, 7 do
		local angle = math.rad(45 * i)
		local r = radius * 0.81
		local size = if i % 2 == 0 then 0.9 else 0.5
		local glyph = part(
			folder,
			"RuneGlyph",
			Vector3.new(size, 0.06, size),
			CFrame.new(at + Vector3.new(math.cos(angle) * r, 0.1, math.sin(angle) * r)) * CFrame.Angles(0, -angle + math.rad(45), 0),
			accent,
			Enum.Material.Neon
		)
		glyph.Transparency = 0.25
		glyph.CastShadow = false
	end
	local core = part(folder, "RuneCore", Vector3.new(1.2, 0.08, 1.2), CFrame.new(at + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, math.rad(45), 0), accent, Enum.Material.Neon)
	core.Transparency = 0.3
	light(core, accent, radius * 2, 0.6, false)
end

function buildCandles(folder: Instance, ctx: Context, x: number, z: number, at: Vector3?)
	local base = (at or ctx.center) + Vector3.new(x, 0, z)
	local wax = Color3.fromRGB(236, 226, 200)
	local puddle = cylinder(folder, "WaxPuddle", 0.06, 2.2, CFrame.new(base + Vector3.new(0, 0.03, 0)), wax, Enum.Material.SmoothPlastic)
	puddle.CastShadow = false
	for i = 1, 4 do
		local h = ctx.rng:NextNumber(0.5, 1.3)
		local offset = Vector3.new(ctx.rng:NextNumber(-0.7, 0.7), 0, ctx.rng:NextNumber(-0.7, 0.7))
		cylinder(folder, "Candle", h, 0.32, CFrame.new(base + offset + Vector3.new(0, h / 2, 0)), wax, Enum.Material.SmoothPlastic)
		local flame = part(folder, "CandleFlame", Vector3.new(0.18, 0.3, 0.18), CFrame.new(base + offset + Vector3.new(0, h + 0.15, 0)), Color3.fromRGB(255, 190, 90), Enum.Material.Neon)
		flame.Shape = Enum.PartType.Ball
		flame.CastShadow = false
		if i == 1 then
			light(flame, V.TorchLight, 8, 0.8, false)
		end
	end
end

local function buildExtras(folder: Instance, ctx: Context, templateId: string)
	local extras = V.Templates[templateId]
	if not extras then
		return
	end
	for _, spot in extras.Braziers or {} do
		buildBrazier(folder, ctx, spot[1], spot[2])
	end
	if extras.RuneCircle then
		buildRuneCircle(folder, ctx, extras.RuneCircle)
	end
	for _, spot in extras.Candles or {} do
		buildCandles(folder, ctx, spot[1], spot[2])
	end
end

function RoomDressing.dress(ctx: Context)
	local folder = Instance.new("Folder")
	folder.Name = "Dressing"
	buildShell(folder, ctx)
	dressProps(folder, ctx)
	buildExtras(folder, ctx, ctx.cell.templateId)
	folder.Parent = ctx.room
end

return RoomDressing
