--!strict
--[[
	Lobby: builds the Tower, the shared hall players stand in between raids
	(design doc: Tower hub). Milestone 6 needs only somewhere to spawn and the
	Raid Portal to queue at; milestone 8 adds the Stash Chest, Identify Altar,
	Research Desk and Loadout Wardrobe around the same hall.

	Built in code like the ruin's rooms, so Studio art can replace it later
	without touching MatchService: it only needs the SpawnLocation, the portal
	prompt and the two CFrames returned here.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local MatchConfig = require(ReplicatedStorage.Shared.Config.Match)
local Theme = require(ReplicatedStorage.Shared.UI.Theme)

export type BuiltLobby = {
	model: Model,
	spawn: SpawnLocation,
	spawnCFrame: CFrame, -- where returning wizards are placed (facing the portal)
	portalPrompt: ProximityPrompt,
	portalCFrame: CFrame,
	modePrompt: ProximityPrompt, -- the Raid Mode lectern (PvP / PvE)
	setModeText: (mode: string) -> (),
}

local STONE = Color3.fromRGB(74, 70, 84)
local STONE_DARK = Color3.fromRGB(46, 43, 54)
local TRIM = Color3.fromRGB(150, 122, 78)
local ARCANE = Color3.fromRGB(150, 95, 255)
local FIRE = Color3.fromRGB(255, 150, 70)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90))

local Lobby = {}

local function block(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	mat: Enum.Material,
	parent: Instance,
	shape: Enum.PartType?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = mat
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then
		p.Shape = shape
	end
	p.Parent = parent
	return p
end

local function glow(name: string, size: Vector3, cframe: CFrame, color: Color3, transparency: number, parent: Instance, shape: Enum.PartType?): Part
	local p = block(name, size, cframe, color, Enum.Material.Neon, parent, shape)
	p.Transparency = transparency
	p.CanCollide = false
	p.CanQuery = false
	p.CastShadow = false
	return p
end

local function torch(parent: Instance, at: CFrame)
	local holder = block("Sconce", Vector3.new(0.8, 1.6, 0.8), at, TRIM, Enum.Material.Metal, parent)
	local flame = glow("Flame", Vector3.new(0.7, 1, 0.7), at * CFrame.new(0, 1.2, 0), FIRE, 0.15, parent)
	local fire = Instance.new("Fire")
	fire.Size = 2.5
	fire.Heat = 6
	fire.Color = FIRE
	fire.SecondaryColor = Color3.fromRGB(255, 220, 120)
	fire.Parent = flame
	local light = Instance.new("PointLight")
	light.Color = FIRE
	light.Range = 22
	light.Brightness = 1.6
	light.Shadows = true
	light.Parent = flame
	holder.CanCollide = false
end

local function sign(parent: BasePart, text: string): TextLabel
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front -- the face toward the hall (a lookAt frame looks along -Z)
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 30
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.FontFace = Theme.Fonts.Title
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(235, 215, 255)
	label.TextStrokeColor3 = Color3.fromRGB(40, 10, 70)
	label.TextStrokeTransparency = 0.2
	label.Text = text
	label.Parent = gui
	gui.Parent = parent
	return label
end

function Lobby.build(): BuiltLobby
	local cfg = MatchConfig.Lobby
	local origin = Vector3.new(cfg.Origin[1], cfg.Origin[2], cfg.Origin[3])
	local r = cfg.Radius

	local model = Instance.new("Model")
	model.Name = "Tower"

	-- Floor: a round dais with a darker rim and a glowing rune ring.
	local floorTop = origin.Y + 2
	block("Floor", Vector3.new(2, r * 2, r * 2), CFrame.new(origin + Vector3.new(0, 1, 0)) * UPRIGHT, STONE, Enum.Material.Slate, model, Enum.PartType.Cylinder)
	block("Rim", Vector3.new(1.6, r * 2 + 4, r * 2 + 4), CFrame.new(origin + Vector3.new(0, 0.6, 0)) * UPRIGHT, STONE_DARK, Enum.Material.Cobblestone, model, Enum.PartType.Cylinder)
	local center = Vector3.new(origin.X, floorTop, origin.Z)
	block("Inlay", Vector3.new(0.1, r * 1.1, r * 1.1), CFrame.new(center + Vector3.new(0, 0.05, 0)) * UPRIGHT, STONE_DARK, Enum.Material.Marble, model, Enum.PartType.Cylinder)
	glow("RuneRing", Vector3.new(0.1, r * 1.1 + 1.2, r * 1.1 + 1.2), CFrame.new(center + Vector3.new(0, 0.02, 0)) * UPRIGHT, ARCANE, 0.55, model, Enum.PartType.Cylinder)

	-- Central brazier.
	local brazierBase = CFrame.new(origin.X, floorTop, origin.Z)
	block("BrazierFoot", Vector3.new(3, 5, 5), brazierBase * CFrame.new(0, 1.5, 0) * UPRIGHT, STONE_DARK, Enum.Material.Slate, model, Enum.PartType.Cylinder)
	block("BrazierBowl", Vector3.new(1.2, 7, 7), brazierBase * CFrame.new(0, 3.4, 0) * UPRIGHT, TRIM, Enum.Material.Metal, model, Enum.PartType.Cylinder)
	local coals = glow("Coals", Vector3.new(0.4, 6, 6), brazierBase * CFrame.new(0, 4, 0) * UPRIGHT, ARCANE, 0.1, model, Enum.PartType.Cylinder)
	local flame = Instance.new("Fire")
	flame.Size = 7
	flame.Heat = 12
	flame.Color = ARCANE
	flame.SecondaryColor = Color3.fromRGB(90, 200, 255)
	flame.Parent = coals
	local brazierLight = Instance.new("PointLight")
	brazierLight.Color = ARCANE
	brazierLight.Range = 40
	brazierLight.Brightness = 2
	brazierLight.Parent = coals

	-- Ring of pillars with a low parapet between them so nobody walks off the edge.
	local pillars = 12
	for i = 0, pillars - 1 do
		local angle = (i + 0.5) / pillars * math.pi * 2
		local dir = Vector3.new(math.sin(angle), 0, math.cos(angle))
		local at = origin + dir * (r - 2.5)
		local base = CFrame.lookAt(Vector3.new(at.X, floorTop, at.Z), Vector3.new(origin.X, floorTop, origin.Z))
		block("PillarBase", Vector3.new(5, 2, 5), base * CFrame.new(0, 1, 0), STONE_DARK, Enum.Material.Slate, model)
		block("Pillar", Vector3.new(24, 3.6, 3.6), base * CFrame.new(0, 14, 0) * UPRIGHT, STONE, Enum.Material.Slate, model, Enum.PartType.Cylinder)
		block("Capital", Vector3.new(5, 2, 5), base * CFrame.new(0, 27, 0), TRIM, Enum.Material.Limestone, model)
		if i % 2 == 0 then
			torch(model, base * CFrame.new(0, 9, -2.4))
		end
	end
	local segments = 36
	for i = 0, segments - 1 do
		local angle = i / segments * math.pi * 2
		local dir = Vector3.new(math.sin(angle), 0, math.cos(angle))
		local at = origin + dir * (r + 0.5)
		local length = 2 * math.pi * (r + 0.5) / segments + 0.4
		local frame = CFrame.lookAt(Vector3.new(at.X, floorTop + 1.5, at.Z), Vector3.new(origin.X, floorTop + 1.5, origin.Z))
		block("Parapet", Vector3.new(length, 3, 1.6), frame, STONE_DARK, Enum.Material.Cobblestone, model)
		block("ParapetCap", Vector3.new(length, 0.4, 2), frame * CFrame.new(0, 1.7, 0), TRIM, Enum.Material.Limestone, model)
	end

	-- The Raid Portal: an arch with a swirling rift, facing the hall's centre.
	local portalOffset = Vector3.new(cfg.PortalOffset[1], cfg.PortalOffset[2], cfg.PortalOffset[3])
	local portalFloor = Vector3.new(origin.X + portalOffset.X, floorTop, origin.Z + portalOffset.Z)
	local portalFrame = CFrame.lookAt(portalFloor, Vector3.new(origin.X, floorTop, origin.Z))
	local arch = Instance.new("Model")
	arch.Name = "RaidPortal"
	arch.Parent = model
	local stepPart = block("Step", Vector3.new(20, 1, 9), portalFrame * CFrame.new(0, 0.5, 0), STONE_DARK, Enum.Material.Slate, arch)
	for _, side in { -1, 1 } do
		block("Jamb", Vector3.new(3, 18, 3), portalFrame * CFrame.new(side * 7.5, 10, 0), STONE, Enum.Material.Slate, arch)
		block("JambTrim", Vector3.new(3.4, 1, 3.4), portalFrame * CFrame.new(side * 7.5, 1.5, 0), TRIM, Enum.Material.Limestone, arch)
		torch(arch, portalFrame * CFrame.new(side * 7.5, 12, -1.9))
	end
	block("Lintel", Vector3.new(19, 3, 4), portalFrame * CFrame.new(0, 20.5, 0), STONE, Enum.Material.Slate, arch)
	block("Keystone", Vector3.new(3, 4, 4.4), portalFrame * CFrame.new(0, 21, 0), TRIM, Enum.Material.Limestone, arch)
	local plaque = block("Plaque", Vector3.new(10, 1.8, 0.2), portalFrame * CFrame.new(0, 20.5, -2.1), STONE_DARK, Enum.Material.Slate, arch)
	plaque.CanCollide = false
	sign(plaque, "RAID PORTAL")
	local riftFrame = portalFrame * CFrame.new(0, 9.5, 0) * CFrame.Angles(0, math.rad(90), 0)
	local rift = glow("Rift", Vector3.new(0.4, 12, 12), riftFrame, ARCANE, 0.25, arch, Enum.PartType.Cylinder)
	local swirl = Instance.new("ParticleEmitter")
	swirl.Color = ColorSequence.new(ARCANE, Color3.fromRGB(120, 220, 255))
	swirl.LightEmission = 1
	swirl.Rate = 40
	swirl.Lifetime = NumberRange.new(1, 1.6)
	swirl.Speed = NumberRange.new(1, 3)
	swirl.SpreadAngle = Vector2.new(180, 180)
	swirl.RotSpeed = NumberRange.new(-180, 180)
	swirl.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) })
	swirl.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	swirl.Parent = rift
	local riftLight = Instance.new("PointLight")
	riftLight.Color = ARCANE
	riftLight.Range = 26
	riftLight.Brightness = 2.5
	riftLight.Parent = rift
	TweenService:Create(rift, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Transparency = 0.45,
	}):Play()

	local promptAnchor = Instance.new("Attachment")
	promptAnchor.Name = "QueuePrompt"
	promptAnchor.Parent = stepPart
	promptAnchor.WorldPosition = portalFloor + portalFrame.LookVector * 4 + Vector3.new(0, 3, 0)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "JoinRaid"
	prompt.ActionText = "Join / leave the raid queue"
	prompt.ObjectText = "Raid Portal"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = cfg.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = promptAnchor

	-- Spawn: a rune pad facing the portal. Duration 0 = no spawn force field.
	local spawnOffset = Vector3.new(cfg.SpawnOffset[1], cfg.SpawnOffset[2], cfg.SpawnOffset[3])
	local spawnPos = Vector3.new(origin.X + spawnOffset.X, floorTop, origin.Z + spawnOffset.Z)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "TowerSpawn"
	spawn.Size = Vector3.new(8, 0.2, 8)
	spawn.CFrame = CFrame.new(spawnPos + Vector3.new(0, 0.1, 0))
	spawn.Anchored = true
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Transparency = 1 -- the round pad below is what players see
	spawn.CanCollide = false
	spawn.CanQuery = false
	local decal = spawn:FindFirstChildOfClass("Decal")
	if decal then
		decal:Destroy()
	end
	spawn.Parent = model
	glow("SpawnRunes", Vector3.new(0.3, 11, 11), CFrame.new(spawnPos + Vector3.new(0, 0.15, 0)) * UPRIGHT, ARCANE, 0.5, model, Enum.PartType.Cylinder)
	block("SpawnPad", Vector3.new(0.4, 10, 10), CFrame.new(spawnPos + Vector3.new(0, 0.2, 0)) * UPRIGHT, STONE_DARK, Enum.Material.Marble, model, Enum.PartType.Cylinder)

	-- The Raid Mode lectern beside the portal: an open book on a stone stand.
	-- Its prompt switches the next raid between PvP and PvE (MatchService).
	local lecternOffset = Vector3.new(cfg.ModeLecternOffset[1], cfg.ModeLecternOffset[2], cfg.ModeLecternOffset[3])
	local lecternFloor = Vector3.new(origin.X + lecternOffset.X, floorTop, origin.Z + lecternOffset.Z)
	local lecternFrame = CFrame.lookAt(lecternFloor, Vector3.new(origin.X, floorTop, origin.Z))
	local lectern = Instance.new("Model")
	lectern.Name = "RaidModeLectern"
	lectern.Parent = model
	block("Foot", Vector3.new(3, 0.6, 3), lecternFrame * CFrame.new(0, 0.3, 0), STONE_DARK, Enum.Material.Slate, lectern)
	block("Stem", Vector3.new(3.4, 1.2, 1.2), lecternFrame * CFrame.new(0, 2.3, 0) * UPRIGHT, STONE, Enum.Material.Slate, lectern, Enum.PartType.Cylinder)
	local desk = block("Desk", Vector3.new(3.2, 0.4, 2.4), lecternFrame * CFrame.new(0, 4.1, 0) * CFrame.Angles(math.rad(-25), 0, 0), TRIM, Enum.Material.Wood, lectern)
	local pageColor = Color3.fromRGB(236, 224, 190)
	for _, side in { -1, 1 } do
		block("Page", Vector3.new(1.35, 0.12, 1.9), desk.CFrame * CFrame.new(side * 0.72, 0.26, 0) * CFrame.Angles(0, 0, math.rad(side * -6)), pageColor, Enum.Material.SmoothPlastic, lectern)
	end
	block("Spine", Vector3.new(0.14, 0.2, 1.95), desk.CFrame * CFrame.new(0, 0.24, 0), Color3.fromRGB(110, 40, 40), Enum.Material.Fabric, lectern)
	local candle = block("Candle", Vector3.new(0.7, 0.35, 0.35), desk.CFrame * CFrame.new(1.4, 0.5, 0.9) * UPRIGHT, pageColor, Enum.Material.SmoothPlastic, lectern, Enum.PartType.Cylinder)
	local wick = Instance.new("Fire")
	wick.Size = 1
	wick.Heat = 2
	wick.Parent = candle
	local plate = block("ModePlate", Vector3.new(4.6, 1.4, 0.2), lecternFrame * CFrame.new(0, 6.2, 0.4), STONE_DARK, Enum.Material.Slate, lectern)
	plate.CanCollide = false
	local modeLabel = sign(plate, "")
	local modeAnchor = Instance.new("Attachment")
	modeAnchor.Name = "ModePrompt"
	modeAnchor.Parent = desk
	local modePrompt = Instance.new("ProximityPrompt")
	modePrompt.Name = "RaidMode"
	modePrompt.ActionText = "Switch raid mode"
	modePrompt.ObjectText = "Raid Mode"
	modePrompt.KeyboardKeyCode = Enum.KeyCode.F
	modePrompt.HoldDuration = 0
	modePrompt.MaxActivationDistance = cfg.ModePromptDistance
	modePrompt.RequiresLineOfSight = false
	modePrompt.Parent = modeAnchor
	local function setModeText(mode: string)
		local pvp = mode == "PvP"
		modeLabel.Text = if pvp then "NEXT RAID: PvP" else "NEXT RAID: PvE"
		modeLabel.TextColor3 = if pvp then Color3.fromRGB(255, 170, 150) else Color3.fromRGB(170, 255, 190)
		modePrompt.ObjectText = if pvp then "Raid Mode: PvP (wizards can fight)" else "Raid Mode: PvE (no wizard fights)"
	end

	local spawnCFrame = CFrame.lookAt(spawnPos + Vector3.new(0, 3.5, 0), Vector3.new(portalFloor.X, spawnPos.Y + 3.5, portalFloor.Z))
	return {
		model = model,
		spawn = spawn,
		spawnCFrame = spawnCFrame,
		portalPrompt = prompt,
		portalCFrame = portalFrame,
		modePrompt = modePrompt,
		setModeText = setModeText,
	}
end

return Lobby
