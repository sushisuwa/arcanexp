--!strict
--[[
	Stations: builds the Tower's four stations around the hall (design doc: Tower
	hub: Stash Chest, Identify Altar, Research Desk, Loadout Wardrobe; the Raid
	Portal is MatchService's). Built from parts in code like the rest of the Tower,
	in the same layered style as the ruin's dressing, so Studio art can replace a
	station later: TowerService only needs each station's prompt and floor point.

	Each station faces the middle of the hall (its local -Z), with a name plate on
	top and one F prompt in front.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local MatchConfig = require(Shared.Config.Match)
local TowerConfig = require(Shared.Config.Tower)
local Controls = require(Shared.Config.Controls)
local TowerTypes = require(Shared.TowerTypes)
local Theme = require(Shared.UI.Theme)

type StationId = TowerTypes.StationId

export type Station = {
	Id: StationId,
	Model: Model,
	Prompt: ProximityPrompt,
	Point: Vector3, -- floor point in front of the station (distance checks)
	Flash: (color: Color3?) -> (), -- a burst of light and sparks (altar reveal, learning)
}

local STONE = Color3.fromRGB(74, 70, 84)
local STONE_DARK = Color3.fromRGB(46, 43, 54)
local TRIM = Color3.fromRGB(150, 122, 78)
local WOOD = Color3.fromRGB(92, 60, 38)
local WOOD_DARK = Color3.fromRGB(62, 40, 26)
local IRON = Color3.fromRGB(58, 58, 64)
local GOLD = Color3.fromRGB(240, 196, 92)
local PARCHMENT = Color3.fromRGB(236, 224, 190)
local ARCANE = Color3.fromRGB(150, 95, 255)
local FIRE = Color3.fromRGB(255, 150, 70)
local UP = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder's X axis points up

local Stations = {}

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

-- Solid pieces players bump into (bodies of furniture); dressing stays non-colliding.
local function solid(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = part(parent, name, size, cframe, color, material, shape)
	p.CanCollide = true
	p.CanQuery = true
	return p
end

local function glow(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local p = part(parent, name, size, cframe, color, Enum.Material.Neon, shape)
	p.Transparency = transparency
	p.CastShadow = false
	return p
end

local function light(parent: BasePart, color: Color3, range: number, brightness: number): PointLight
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
	return l
end

local function sparkles(parent: BasePart, color: Color3, rate: number): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	e.Color = ColorSequence.new(color)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Rate = rate
	e.Lifetime = NumberRange.new(0.8, 1.6)
	e.Speed = NumberRange.new(0.5, 2)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Acceleration = Vector3.new(0, 1.5, 0)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	e.Parent = parent
	return e
end

local function candle(parent: Instance, at: CFrame, height: number)
	part(parent, "Candle", Vector3.new(height, 0.3, 0.3), at * CFrame.new(0, height / 2, 0) * UP, PARCHMENT, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	local flame = glow(parent, "Flame", Vector3.new(0.14, 0.3, 0.14), at * CFrame.new(0, height + 0.18, 0), FIRE, 0.1)
	light(flame, FIRE, 8, 0.9)
end

-- A name plate on two posts above the station, readable from the hall.
local function plate(parent: Instance, frame: CFrame, height: number, title: string)
	local board = part(parent, "NamePlate", Vector3.new(7, 1.5, 0.25), frame * CFrame.new(0, height, 0), STONE_DARK, Enum.Material.Slate)
	part(parent, "PlateTrim", Vector3.new(7.3, 0.2, 0.35), frame * CFrame.new(0, height + 0.8, 0), TRIM, Enum.Material.Limestone)
	part(parent, "PlateTrim", Vector3.new(7.3, 0.2, 0.35), frame * CFrame.new(0, height - 0.8, 0), TRIM, Enum.Material.Limestone)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.FontFace = Theme.Fonts.Title
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(240, 222, 170)
	label.TextStrokeColor3 = Color3.fromRGB(40, 20, 10)
	label.TextStrokeTransparency = 0.3
	label.Text = string.upper(title)
	label.Parent = gui
	gui.Parent = board
end

-- A round rug or rune circle on the floor in front of a station.
local function floorDisc(parent: Instance, frame: CFrame, radius: number, color: Color3, material: Enum.Material)
	part(parent, "Rug", Vector3.new(0.12, radius * 2, radius * 2), frame * CFrame.new(0, 0.06, -1) * UP, color, material, Enum.PartType.Cylinder)
end

-- Stations ------------------------------------------------------------------------------------

local function buildStash(model: Model, frame: CFrame): (BasePart, BasePart)
	floorDisc(model, frame, 5.5, Color3.fromRGB(110, 36, 40), Enum.Material.Fabric)
	solid(model, "Plinth", Vector3.new(7, 0.8, 4.4), frame * CFrame.new(0, 0.4, 0.6), STONE_DARK, Enum.Material.Slate)
	local body = solid(model, "Chest", Vector3.new(6, 2.6, 3.4), frame * CFrame.new(0, 2.1, 0.6), WOOD, Enum.Material.WoodPlanks)
	-- Iron bands, corner caps and a heavy lock.
	for _, x in { -2.2, 0, 2.2 } do
		part(model, "Band", Vector3.new(0.35, 2.7, 3.5), frame * CFrame.new(x, 2.1, 0.6), IRON, Enum.Material.Metal)
	end
	for _, x in { -3, 3 } do
		for _, z in { -1.1, 2.3 } do
			part(model, "Corner", Vector3.new(0.4, 2.8, 0.4), frame * CFrame.new(x, 2.1, z), IRON, Enum.Material.Metal)
		end
	end
	-- The lid stands open (hinged at the back), gold glowing inside.
	local hinge = frame * CFrame.new(0, 3.4, 2.3) * CFrame.Angles(math.rad(-70), 0, 0)
	part(model, "Lid", Vector3.new(6, 0.5, 3.4), hinge * CFrame.new(0, 0, -1.7), WOOD_DARK, Enum.Material.WoodPlanks)
	part(model, "LidBand", Vector3.new(6.1, 0.55, 0.35), hinge * CFrame.new(0, 0, -3.2), IRON, Enum.Material.Metal)
	local hoard = glow(model, "Hoard", Vector3.new(5.4, 0.3, 2.8), frame * CFrame.new(0, 3.3, 0.6), GOLD, 0.05)
	hoard.Material = Enum.Material.Neon
	for i = 1, 7 do
		local x = -2.2 + (i - 1) * 0.72
		part(model, "Coin", Vector3.new(0.12, 0.6, 0.6), frame * CFrame.new(x, 3.5 + (i % 2) * 0.12, 0.2 + (i % 3) * 0.5) * CFrame.Angles(math.rad(20 * i), 0, 0) * UP, GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	part(model, "Gem", Vector3.new(0.6, 0.6, 0.6), frame * CFrame.new(1.4, 3.6, 1), Color3.fromRGB(80, 220, 150), Enum.Material.Glass, Enum.PartType.Ball)
	part(model, "Gem", Vector3.new(0.5, 0.5, 0.5), frame * CFrame.new(-1.2, 3.55, 0.9), Color3.fromRGB(230, 70, 90), Enum.Material.Glass, Enum.PartType.Ball)
	part(model, "Lock", Vector3.new(0.8, 0.9, 0.3), frame * CFrame.new(0, 2.9, -1.2), GOLD, Enum.Material.Metal)
	light(hoard, GOLD, 12, 1.4)
	sparkles(hoard, GOLD, 4)
	-- Barrel and crates to one side, a lantern on the other.
	solid(model, "Barrel", Vector3.new(3, 2.2, 2.2), frame * CFrame.new(-4.8, 1.5, 1.4) * UP, WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
	for _, y in { 0.6, 2.4 } do
		part(model, "Hoop", Vector3.new(0.2, 2.3, 2.3), frame * CFrame.new(-4.8, y, 1.4) * UP, IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
	end
	solid(model, "Crate", Vector3.new(2.2, 2.2, 2.2), frame * CFrame.new(4.9, 1.1, 1.6) * CFrame.Angles(0, math.rad(12), 0), WOOD_DARK, Enum.Material.WoodPlanks)
	part(model, "Crate", Vector3.new(1.5, 1.5, 1.5), frame * CFrame.new(4.7, 2.95, 1.5) * CFrame.Angles(0, math.rad(-20), 0), WOOD, Enum.Material.WoodPlanks)
	part(model, "LanternPost", Vector3.new(0.3, 5.5, 0.3), frame * CFrame.new(-4.4, 2.75, -1.4), IRON, Enum.Material.Metal)
	local lantern = glow(model, "Lantern", Vector3.new(0.7, 0.9, 0.7), frame * CFrame.new(-4.4, 5.3, -1.4), FIRE, 0.25)
	light(lantern, FIRE, 14, 1.2)
	return body, hoard
end

local function buildAltar(model: Model, frame: CFrame): (BasePart, BasePart)
	-- Rune circle, two stone steps, the altar block with a carved slab on top.
	glow(model, "RuneCircle", Vector3.new(0.08, 11, 11), frame * CFrame.new(0, 0.05, -0.5) * UP, ARCANE, 0.6, Enum.PartType.Cylinder)
	part(model, "RuneInner", Vector3.new(0.1, 9.8, 9.8), frame * CFrame.new(0, 0.07, -0.5) * UP, STONE_DARK, Enum.Material.Marble, Enum.PartType.Cylinder)
	solid(model, "Step", Vector3.new(7, 0.6, 5.6), frame * CFrame.new(0, 0.3, 0.6), STONE_DARK, Enum.Material.Slate)
	solid(model, "Step", Vector3.new(5.6, 0.6, 4.2), frame * CFrame.new(0, 0.9, 0.6), STONE, Enum.Material.Slate)
	local body = solid(model, "Altar", Vector3.new(4.2, 2.6, 2.8), frame * CFrame.new(0, 2.5, 0.6), STONE, Enum.Material.Limestone)
	part(model, "Slab", Vector3.new(4.8, 0.5, 3.4), frame * CFrame.new(0, 4.05, 0.6), STONE_DARK, Enum.Material.Marble)
	part(model, "SlabTrim", Vector3.new(4.9, 0.15, 3.5), frame * CFrame.new(0, 3.75, 0.6), TRIM, Enum.Material.Limestone)
	glow(model, "Carving", Vector3.new(2.6, 1.2, 0.08), frame * CFrame.new(0, 2.5, -0.82), ARCANE, 0.35)
	-- A crystal orb floating over a gold cradle, bobbing slowly.
	part(model, "Cradle", Vector3.new(0.5, 1.6, 1.6), frame * CFrame.new(0, 4.5, 0.6) * UP, GOLD, Enum.Material.Metal, Enum.PartType.Cylinder)
	for i = 0, 2 do
		local a = i / 3 * math.pi * 2
		part(model, "Prong", Vector3.new(0.18, 1.1, 0.18), frame * CFrame.new(math.cos(a) * 0.65, 5.1, 0.6 + math.sin(a) * 0.65) * CFrame.Angles(math.sin(a) * 0.4, 0, -math.cos(a) * 0.4), GOLD, Enum.Material.Metal)
	end
	local orbAt = frame * CFrame.new(0, 6.3, 0.6)
	local orb = glow(model, "Orb", Vector3.new(1.6, 1.6, 1.6), orbAt, Color3.fromRGB(190, 160, 255), 0.15, Enum.PartType.Ball)
	part(model, "OrbShell", Vector3.new(1.9, 1.9, 1.9), orbAt, Color3.fromRGB(220, 210, 255), Enum.Material.Glass, Enum.PartType.Ball).Transparency = 0.6
	light(orb, ARCANE, 16, 1.8)
	sparkles(orb, Color3.fromRGB(200, 170, 255), 6)
	TweenService:Create(orb, TweenInfo.new(2.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		CFrame = orbAt * CFrame.new(0, 0.35, 0),
	}):Play()
	-- Standing candelabra at both front corners.
	for _, x in { -3.2, 3.2 } do
		part(model, "Stand", Vector3.new(0.25, 3.6, 0.25), frame * CFrame.new(x, 1.8, -1.4), IRON, Enum.Material.Metal)
		part(model, "Dish", Vector3.new(0.1, 0.8, 0.8), frame * CFrame.new(x, 3.62, -1.4) * UP, IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
		candle(model, frame * CFrame.new(x, 3.65, -1.4), 0.7)
	end
	return body, orb
end

local function buildDesk(model: Model, frame: CFrame): (BasePart, BasePart)
	floorDisc(model, frame, 5, Color3.fromRGB(40, 70, 90), Enum.Material.Fabric)
	-- Bookshelf behind the desk.
	solid(model, "Shelf", Vector3.new(7.5, 8, 1.4), frame * CFrame.new(0, 4, 3), WOOD_DARK, Enum.Material.Wood)
	local bookColors = {
		Color3.fromRGB(130, 40, 40),
		Color3.fromRGB(40, 70, 120),
		Color3.fromRGB(50, 100, 60),
		Color3.fromRGB(120, 90, 40),
		Color3.fromRGB(80, 50, 110),
	}
	for row = 0, 2 do
		local y = 1.4 + row * 2.4
		part(model, "ShelfBoard", Vector3.new(7.2, 0.25, 1.3), frame * CFrame.new(0, y - 0.15, 2.3), WOOD, Enum.Material.Wood)
		local x = -3.2
		local n = 0
		while x < 3.1 do
			n += 1
			local w = 0.3 + ((n * 7 + row * 3) % 4) * 0.08
			local h = 1.3 + ((n * 5 + row) % 3) * 0.25
			local lean = if (n + row) % 6 == 0 then math.rad(12) else 0
			part(model, "Book", Vector3.new(w, h, 0.95), frame * CFrame.new(x + w / 2, y + h / 2, 2.25) * CFrame.Angles(0, 0, lean), bookColors[((n + row) % #bookColors) + 1], Enum.Material.SmoothPlastic)
			x += w + 0.04
		end
	end
	-- The desk: top, legs, a drawer.
	local top = solid(model, "Desk", Vector3.new(6, 0.35, 2.8), frame * CFrame.new(0, 3, 0.2), WOOD, Enum.Material.WoodPlanks)
	for _, x in { -2.7, 2.7 } do
		for _, z in { -1, 1.4 } do
			solid(model, "Leg", Vector3.new(0.35, 2.8, 0.35), frame * CFrame.new(x, 1.4, z), WOOD_DARK, Enum.Material.Wood)
		end
	end
	part(model, "Drawer", Vector3.new(2.4, 0.6, 0.1), frame * CFrame.new(1.5, 2.55, -1.2), WOOD_DARK, Enum.Material.Wood)
	part(model, "Knob", Vector3.new(0.2, 0.2, 0.2), frame * CFrame.new(1.5, 2.55, -1.3), GOLD, Enum.Material.Metal, Enum.PartType.Ball)
	-- Open tome with a glowing rune, a stack of books, scrolls, ink and quill, a candle.
	local deskTop = frame * CFrame.new(0, 3.18, 0.2)
	part(model, "TomeCover", Vector3.new(2.6, 0.12, 1.8), deskTop * CFrame.new(-0.3, 0.06, -0.1), Color3.fromRGB(110, 40, 40), Enum.Material.Fabric)
	for _, side in { -1, 1 } do
		part(model, "TomePage", Vector3.new(1.2, 0.1, 1.65), deskTop * CFrame.new(-0.3 + side * 0.62, 0.17, -0.1) * CFrame.Angles(0, 0, math.rad(side * -5)), PARCHMENT, Enum.Material.SmoothPlastic)
	end
	local rune = glow(model, "TomeRune", Vector3.new(0.7, 0.04, 0.7), deskTop * CFrame.new(0.32, 0.25, -0.1), Color3.fromRGB(110, 200, 255), 0.2)
	light(rune, Color3.fromRGB(110, 200, 255), 8, 1)
	sparkles(rune, Color3.fromRGB(150, 220, 255), 3)
	for i = 0, 2 do
		part(model, "StackBook", Vector3.new(1.3 - i * 0.1, 0.32, 0.95), deskTop * CFrame.new(-2.3, 0.16 + i * 0.33, 0.6) * CFrame.Angles(0, math.rad(i * 9), 0), bookColors[i + 2], Enum.Material.SmoothPlastic)
	end
	part(model, "Scroll", Vector3.new(1.4, 0.35, 0.35), deskTop * CFrame.new(1.9, 0.18, 0.7) * CFrame.Angles(0, math.rad(25), 0), PARCHMENT, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	part(model, "Inkpot", Vector3.new(0.4, 0.45, 0.45), deskTop * CFrame.new(1.7, 0.2, -0.5) * UP, Color3.fromRGB(20, 20, 30), Enum.Material.Glass, Enum.PartType.Cylinder)
	part(model, "Quill", Vector3.new(0.08, 1.2, 0.25), deskTop * CFrame.new(1.8, 0.7, -0.45) * CFrame.Angles(0, 0, math.rad(-20)), Color3.fromRGB(240, 240, 235), Enum.Material.SmoothPlastic)
	candle(model, deskTop * CFrame.new(2.4, 0, 0.3), 0.8)
	-- Stool.
	solid(model, "Stool", Vector3.new(0.4, 1.6, 1.6), frame * CFrame.new(0, 1.7, -2) * UP, WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
	part(model, "StoolLeg", Vector3.new(1.5, 0.35, 0.35), frame * CFrame.new(0, 0.75, -2) * UP, WOOD_DARK, Enum.Material.Wood, Enum.PartType.Cylinder)
	return top, rune
end

local function buildWardrobe(model: Model, frame: CFrame): (BasePart, BasePart)
	floorDisc(model, frame, 5, Color3.fromRGB(70, 40, 90), Enum.Material.Fabric)
	-- The wardrobe: carcass, crown, feet, one door shut and one swung open.
	local body = solid(model, "Wardrobe", Vector3.new(5, 8.5, 2.6), frame * CFrame.new(0, 4.6, 1.6), WOOD_DARK, Enum.Material.Wood)
	part(model, "Crown", Vector3.new(5.6, 0.6, 3), frame * CFrame.new(0, 9.1, 1.6), WOOD, Enum.Material.Wood)
	part(model, "CrownTrim", Vector3.new(5.7, 0.2, 3.1), frame * CFrame.new(0, 8.75, 1.6), GOLD, Enum.Material.Metal)
	for _, x in { -2.2, 2.2 } do
		part(model, "Foot", Vector3.new(0.5, 0.35, 0.5), frame * CFrame.new(x, 0.18, 0.5), WOOD, Enum.Material.Wood)
	end
	part(model, "DoorShut", Vector3.new(2.45, 8, 0.2), frame * CFrame.new(1.25, 4.6, 0.2), WOOD, Enum.Material.WoodPlanks)
	part(model, "DoorPanel", Vector3.new(1.8, 3, 0.08), frame * CFrame.new(1.25, 6.2, 0.06), WOOD_DARK, Enum.Material.Wood)
	part(model, "DoorPanel", Vector3.new(1.8, 3, 0.08), frame * CFrame.new(1.25, 2.8, 0.06), WOOD_DARK, Enum.Material.Wood)
	part(model, "Handle", Vector3.new(0.15, 0.6, 0.15), frame * CFrame.new(0.3, 4.6, 0.02), GOLD, Enum.Material.Metal)
	local hinge = frame * CFrame.new(-2.5, 4.6, 0.2) * CFrame.Angles(0, math.rad(-105), 0)
	part(model, "DoorOpen", Vector3.new(2.45, 8, 0.2), hinge * CFrame.new(1.22, 0, 0), WOOD, Enum.Material.WoodPlanks)
	part(model, "Mirror", Vector3.new(1.6, 5, 0.06), hinge * CFrame.new(1.22, 0.4, 0.13), Color3.fromRGB(190, 210, 230), Enum.Material.Glass).Reflectance = 0.4
	-- Inside: a hanging robe and a glow.
	local inside = glow(model, "InnerGlow", Vector3.new(2.2, 7, 0.1), frame * CFrame.new(-1.25, 4.6, 2.85), ARCANE, 0.75)
	light(inside, ARCANE, 9, 0.8)
	part(model, "Rail", Vector3.new(2.3, 0.15, 0.15), frame * CFrame.new(-1.25, 7.8, 1.6), GOLD, Enum.Material.Metal)
	part(model, "Robe", Vector3.new(1.7, 4.2, 0.9), frame * CFrame.new(-1.25, 5.4, 1.6), Color3.fromRGB(60, 40, 120), Enum.Material.Fabric)
	part(model, "RobeTrim", Vector3.new(0.25, 4.2, 0.95), frame * CFrame.new(-1.25, 5.4, 1.58), GOLD, Enum.Material.Fabric)
	-- A staff rack beside it holding two staves.
	part(model, "Rack", Vector3.new(0.3, 4, 1.6), frame * CFrame.new(3.4, 2, 0.6), WOOD, Enum.Material.Wood)
	local crystals = { Color3.fromRGB(255, 120, 60), Color3.fromRGB(70, 140, 255) }
	for i, z in { 0.15, 1.05 } do
		part(model, "Staff", Vector3.new(6, 0.32, 0.32), frame * CFrame.new(3.65, 3, z) * CFrame.Angles(0, 0, math.rad(84)), WOOD, Enum.Material.Wood, Enum.PartType.Cylinder)
		local gem = glow(model, "StaffGem", Vector3.new(0.6, 0.6, 0.6), frame * CFrame.new(3.35, 6.05, z), crystals[i], 0.1, Enum.PartType.Ball)
		light(gem, crystals[i], 5, 0.8)
	end
	local tag = glow(model, "Sigil", Vector3.new(0.9, 0.9, 0.08), frame * CFrame.new(1.25, 8.1, 0.05), ARCANE, 0.3)
	return body, tag
end

local BUILDERS: { [StationId]: (Model, CFrame) -> (BasePart, BasePart) } = {
	Stash = buildStash,
	Altar = buildAltar,
	Desk = buildDesk,
	Wardrobe = buildWardrobe,
}

local ACTION_TEXT: { [StationId]: string } = {
	Stash = "Open stash",
	Altar = "Identify relics",
	Desk = "Study spells",
	Wardrobe = "Change loadout",
}

local PLATE_HEIGHT: { [StationId]: number } = {
	Stash = 7.2,
	Altar = 9,
	Desk = 9.3,
	Wardrobe = 10.6,
}

local function build(id: StationId, parent: Instance): Station
	local cfg = MatchConfig.Lobby
	local origin = Vector3.new(cfg.Origin[1], cfg.Origin[2], cfg.Origin[3])
	local floorY = origin.Y + 2 -- the hall floor's top (Lobby)
	local def = TowerConfig.Stations[id]
	local at = Vector3.new(origin.X + def.Offset[1], floorY + def.Offset[2], origin.Z + def.Offset[3])
	local frame = CFrame.lookAt(at, Vector3.new(origin.X, floorY, origin.Z))

	local model = Instance.new("Model")
	model.Name = `Station_{id}`
	model:SetAttribute("Station", id)
	model.Parent = parent
	local body, focus = BUILDERS[id](model, frame)
	model.PrimaryPart = body
	plate(model, frame * CFrame.new(0, 0, if id == "Wardrobe" then 0.25 elseif id == "Desk" then 2.2 else 1.2), PLATE_HEIGHT[id], def.Title)

	local front = frame * CFrame.new(0, 0, -3)
	local anchor = Instance.new("Attachment")
	anchor.Name = "StationPrompt"
	anchor.Parent = body
	anchor.WorldPosition = front.Position + Vector3.new(0, 3, 0)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "StationPrompt"
	prompt.ActionText = ACTION_TEXT[id]
	prompt.ObjectText = def.Title
	prompt.KeyboardKeyCode = Controls.Interact
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = TowerConfig.Interact.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	prompt.Parent = anchor

	local flashLight = light(focus, Color3.new(1, 1, 1), 22, 0)
	local burst = sparkles(focus, Color3.new(1, 1, 1), 0)
	burst.Speed = NumberRange.new(6, 14)
	burst.Lifetime = NumberRange.new(0.6, 1.2)
	burst.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	local function flash(color: Color3?)
		local c = color or Color3.fromRGB(220, 200, 255)
		flashLight.Color = c
		flashLight.Brightness = 6
		TweenService:Create(flashLight, TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
		burst.Color = ColorSequence.new(c:Lerp(Color3.new(1, 1, 1), 0.4), c)
		burst:Emit(40)
	end

	return { Id = id, Model = model, Prompt = prompt, Point = front.Position, Flash = flash }
end

-- Builds all four into `parent` (the Tower model).
function Stations.build(parent: Instance): { [StationId]: Station }
	local list: { [StationId]: Station } = {}
	for _, id in { "Stash", "Wardrobe", "Altar", "Desk" } :: { StationId } do
		list[id] = build(id, parent)
	end
	return list
end

return Stations
