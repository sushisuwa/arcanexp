--!strict
--[[
	EnemyRigs: greybox models for the ruin's enemies, built in code in the
	classic Roblox look (design decision). Hand-built models can replace these
	later: only this file changes, as long as each model keeps a Humanoid, a
	HumanoidRootPart and the named parts listed below.

		EnemyRigs.armor(def, cframe)  -> Rig  R6 knight: Motor6D joints (so Fireball ragdolls it), a sword,
		                                      glowing eyes ("Eye" parts) and the "Right Shoulder" motor for swings
		EnemyRigs.wisp(def, cframe)   -> Rig  anchored floating orb ("Head") with a light and sparkles
		EnemyRigs.mimic(def, cframe)  -> Rig  a relic chest on stubby legs; the lid ("Head") is a Weld so the
		                                      mouth can open, with teeth, a tongue and red eyes
	The Mimic's disguise is not built here: it's the real relic chest from Loot/Pickups,
	so it looks exactly like one (DOC).
]]

local EnemyTypes = require(game:GetService("ReplicatedStorage").Shared.EnemyTypes)

type EnemyDef = EnemyTypes.EnemyDef

export type Rig = {
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Eyes: { BasePart },
	Shoulder: Motor6D?, -- Armor: swings the sword arm
	ShoulderC0: CFrame?,
	Lid: Weld?, -- Mimic: opens the mouth
	LidC0: CFrame?,
}

local EnemyRigs = {}

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A decoration glued to `to`: no collision, no mass, so it never changes how the body moves.
local function decor(model: Model, to: BasePart, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material): Part
	local p = part(model, name, size, cframe, color, material)
	p.CanCollide = false
	p.CanQuery = true -- spells still hit it
	p.CanTouch = false
	p.Massless = true
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = to
	weld.Part1 = p
	weld.Parent = p
	return p
end

local function motor(name: string, part0: BasePart, part1: BasePart, c0: CFrame, c1: CFrame): Motor6D
	local m = Instance.new("Motor6D")
	m.Name = name
	m.Part0 = part0
	m.Part1 = part1
	m.C0 = c0
	m.C1 = c1
	m.Parent = part0
	-- Pose part1 now so decorations welded to it land in the right place.
	part1.CFrame = part0.CFrame * c0 * c1:Inverse()
	return m
end

local function humanoid(model: Model, def: EnemyDef, rigType: Enum.HumanoidRigType, hipHeight: number): Humanoid
	local h = Instance.new("Humanoid")
	h.RigType = rigType
	if rigType == Enum.HumanoidRigType.R15 then
		h.HipHeight = hipHeight
	end
	h.DisplayName = def.DisplayName
	h.MaxHealth = def.MaxHealth
	h.Health = def.MaxHealth
	h.WalkSpeed = def.Move.WalkSpeed
	h.BreakJointsOnDeath = false -- bodies ragdoll or fade instead of falling apart
	h.RequiresNeck = false
	h.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer
	h.NameDisplayDistance = 60
	h.HealthDisplayDistance = 60
	h.HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged
	h:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
	h:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
	h:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	local animator = Instance.new("Animator")
	animator.Parent = h
	h.Parent = model
	return h
end

local function tagModel(model: Model, def: EnemyDef)
	model.Name = def.Kind
	model:SetAttribute("Enemy", true)
	model:SetAttribute("EnemyKind", def.Kind)
	if def.RagdollImmune then
		model:SetAttribute("RagdollImmune", true)
	end
end

-- Standard R6 joint frames.
local R6 = {
	Root = CFrame.new(0, 0, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	NeckC0 = CFrame.new(0, 1, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	NeckC1 = CFrame.new(0, -0.5, 0, -1, 0, 0, 0, 0, 1, 0, 1, 0),
	RShoulderC0 = CFrame.new(1, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	RShoulderC1 = CFrame.new(-0.5, 0.5, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	LShoulderC0 = CFrame.new(-1, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
	LShoulderC1 = CFrame.new(0.5, 0.5, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
	RHipC0 = CFrame.new(1, -1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	RHipC1 = CFrame.new(0.5, 1, 0, 0, 0, 1, 0, 1, 0, -1, 0, 0),
	LHipC0 = CFrame.new(-1, -1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
	LHipC1 = CFrame.new(-0.5, 1, 0, 0, 0, -1, 0, 1, 0, 1, 0, 0),
}

-- `cframe` is where the HumanoidRootPart goes (3 studs above the floor for R6).
function EnemyRigs.armor(def: EnemyDef, cframe: CFrame): Rig
	local model = Instance.new("Model")
	tagModel(model, def)
	local steel = def.Color
	local dark = steel:Lerp(Color3.new(0, 0, 0), 0.45)
	local metal = Enum.Material.Metal

	local root = part(model, "HumanoidRootPart", Vector3.new(2, 2, 1), cframe, steel, Enum.Material.SmoothPlastic)
	root.Transparency = 1
	root.CanCollide = false
	local torso = part(model, "Torso", Vector3.new(2, 2, 1), cframe, steel, metal)
	local head = part(model, "Head", Vector3.new(2, 1, 1), cframe, steel, metal)
	local headMesh = Instance.new("SpecialMesh")
	headMesh.MeshType = Enum.MeshType.Head
	headMesh.Scale = Vector3.new(1.25, 1.25, 1.25)
	headMesh.Parent = head
	local rightArm = part(model, "Right Arm", Vector3.new(1, 2, 1), cframe, steel, metal)
	local leftArm = part(model, "Left Arm", Vector3.new(1, 2, 1), cframe, steel, metal)
	local rightLeg = part(model, "Right Leg", Vector3.new(1, 2, 1), cframe, dark, metal)
	local leftLeg = part(model, "Left Leg", Vector3.new(1, 2, 1), cframe, dark, metal)
	for _, limb in { rightArm, leftArm, rightLeg, leftLeg } do
		limb.CanCollide = false
	end

	motor("RootJoint", root, torso, R6.Root, R6.Root)
	motor("Neck", torso, head, R6.NeckC0, R6.NeckC1)
	local shoulder = motor("Right Shoulder", torso, rightArm, R6.RShoulderC0, R6.RShoulderC1)
	motor("Left Shoulder", torso, leftArm, R6.LShoulderC0, R6.LShoulderC1)
	motor("Right Hip", torso, rightLeg, R6.RHipC0, R6.RHipC1)
	motor("Left Hip", torso, leftLeg, R6.LHipC0, R6.LHipC1)

	-- Helmet: dark visor slit with two glowing eyes, and a crest.
	local h = head.CFrame
	decor(model, head, "Visor", Vector3.new(1.3, 0.3, 0.2), h * CFrame.new(0, 0.05, -0.6), Color3.fromRGB(15, 15, 20), Enum.Material.SmoothPlastic)
	local eyes: { BasePart } = {}
	for _, x in { -0.3, 0.3 } do
		local eye = decor(model, head, "Eye", Vector3.new(0.22, 0.14, 0.1), h * CFrame.new(x, 0.05, -0.74), def.AccentColor, Enum.Material.Neon)
		table.insert(eyes, eye)
	end
	decor(model, head, "Crest", Vector3.new(0.25, 0.6, 1.4), h * CFrame.new(0, 0.85, 0.05), Color3.fromRGB(140, 30, 40), Enum.Material.Fabric)
	-- Breastplate and pauldrons.
	local t = torso.CFrame
	decor(model, torso, "Breastplate", Vector3.new(1.7, 1.4, 0.25), t * CFrame.new(0, 0.2, -0.55), steel:Lerp(Color3.new(1, 1, 1), 0.15), metal)
	decor(model, torso, "Belt", Vector3.new(2.05, 0.3, 1.05), t * CFrame.new(0, -0.8, 0), Color3.fromRGB(70, 50, 35), Enum.Material.Fabric)
	decor(model, rightArm, "Pauldron", Vector3.new(1.3, 0.5, 1.3), rightArm.CFrame * CFrame.new(0.1, 0.85, 0), dark, metal)
	decor(model, leftArm, "Pauldron", Vector3.new(1.3, 0.5, 1.3), leftArm.CFrame * CFrame.new(-0.1, 0.85, 0), dark, metal)
	-- Sword in the right hand, pointing forward.
	local hand = rightArm.CFrame * CFrame.new(0, -1.1, 0)
	decor(model, rightArm, "Hilt", Vector3.new(0.3, 0.3, 1), hand * CFrame.new(0, 0, 0.1), Color3.fromRGB(70, 50, 35), Enum.Material.Wood)
	decor(model, rightArm, "Guard", Vector3.new(1.4, 0.25, 0.25), hand * CFrame.new(0, 0, -0.45), Color3.fromRGB(180, 150, 70), metal)
	decor(model, rightArm, "Blade", Vector3.new(0.2, 0.45, 4.2), hand * CFrame.new(0, 0, -2.65), Color3.fromRGB(200, 205, 215), metal)
	-- Faint inner glow: the armour is animated by magic.
	local light = Instance.new("PointLight")
	light.Name = "EyeLight"
	light.Color = def.AccentColor
	light.Range = 6
	light.Brightness = 1
	light.Parent = head

	model.PrimaryPart = root
	local hum = humanoid(model, def, Enum.HumanoidRigType.R6, 0)
	return {
		Model = model,
		Humanoid = hum,
		Root = root,
		Eyes = eyes,
		Shoulder = shoulder,
		ShoulderC0 = R6.RShoulderC0,
		Lid = nil,
		LidC0 = nil,
	}
end

-- `cframe` is the orb's centre.
function EnemyRigs.wisp(def: EnemyDef, cframe: CFrame): Rig
	local model = Instance.new("Model")
	tagModel(model, def)

	local root = part(model, "HumanoidRootPart", Vector3.new(1, 1, 1), cframe, def.Color, Enum.Material.SmoothPlastic)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	-- Only the root is anchored; EnemyService moves it and the welded orb follows.
	local orb = decor(model, root, "Head", Vector3.new(2.4, 2.4, 2.4), cframe, def.Color, Enum.Material.Neon)
	orb.Shape = Enum.PartType.Ball
	orb.Transparency = 0.35
	orb.CastShadow = false
	local core = decor(model, root, "Core", Vector3.new(1, 1, 1), cframe, def.AccentColor, Enum.Material.Neon)
	core.Shape = Enum.PartType.Ball
	core.CastShadow = false
	local eyes: { BasePart } = { core }

	local light = Instance.new("PointLight")
	light.Color = def.Color
	light.Range = 14
	light.Brightness = 2
	light.Parent = orb
	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Name = "Sparkles"
	sparkles.Color = ColorSequence.new(def.Color, def.AccentColor)
	sparkles.LightEmission = 1
	sparkles.LightInfluence = 0
	sparkles.Lifetime = NumberRange.new(0.6, 1.2)
	sparkles.Rate = 18
	sparkles.Speed = NumberRange.new(0.5, 1.5)
	sparkles.SpreadAngle = Vector2.new(180, 180)
	sparkles.Acceleration = Vector3.new(0, -1.5, 0)
	sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
	sparkles.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.1), NumberSequenceKeypoint.new(1, 1) })
	sparkles.Parent = orb

	model.PrimaryPart = root
	local hum = humanoid(model, def, Enum.HumanoidRigType.R15, 0)
	hum:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	hum:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	return { Model = model, Humanoid = hum, Root = root, Eyes = eyes, Shoulder = nil, ShoulderC0 = nil, Lid = nil, LidC0 = nil }
end

local MIMIC_BODY = Vector3.new(3.6, 1.8, 2.4)
local MIMIC_LID = Vector3.new(3.7, 0.8, 2.5)
local MIMIC_LEG = 1.2

-- `cframe` is the body's centre (legs below it reach the floor).
function EnemyRigs.mimic(def: EnemyDef, cframe: CFrame): Rig
	local model = Instance.new("Model")
	tagModel(model, def)
	local wood = def.Color
	local band = Color3.fromRGB(214, 170, 72) -- the relic chest's band colour
	local teeth = Color3.fromRGB(235, 230, 210)

	local root = part(model, "HumanoidRootPart", MIMIC_BODY, cframe, wood, Enum.Material.WoodPlanks)
	root.CanCollide = true
	decor(model, root, "Band", Vector3.new(MIMIC_BODY.X + 0.05, 0.25, MIMIC_BODY.Z + 0.05), cframe * CFrame.new(0, 0.55, 0), band, Enum.Material.Metal)
	-- Lower teeth along the front edge, a tongue inside.
	for i = -3, 3 do
		decor(model, root, "Tooth", Vector3.new(0.3, 0.45, 0.2), cframe * CFrame.new(i * 0.5, MIMIC_BODY.Y / 2 + 0.2, -MIMIC_BODY.Z / 2 + 0.15), teeth, Enum.Material.SmoothPlastic)
	end
	decor(model, root, "Tongue", Vector3.new(1.2, 0.2, 1.6), cframe * CFrame.new(0, MIMIC_BODY.Y / 2 + 0.05, 0.1), Color3.fromRGB(170, 40, 60), Enum.Material.SmoothPlastic)
	-- Stubby legs.
	for _, x in { -1.3, 1.3 } do
		for _, z in { -0.8, 0.8 } do
			decor(
				model,
				root,
				"Leg",
				Vector3.new(0.6, MIMIC_LEG, 0.6),
				cframe * CFrame.new(x, -MIMIC_BODY.Y / 2 - MIMIC_LEG / 2, z),
				wood:Lerp(Color3.new(0, 0, 0), 0.4),
				Enum.Material.Wood
			)
		end
	end

	-- The lid hinges at the back-top edge of the body.
	local hingeOnBody = CFrame.new(0, MIMIC_BODY.Y / 2, MIMIC_BODY.Z / 2)
	local hingeOnLid = CFrame.new(0, -MIMIC_LID.Y / 2, MIMIC_LID.Z / 2)
	local lid = part(model, "Head", MIMIC_LID, cframe * hingeOnBody * hingeOnLid:Inverse(), wood:Lerp(Color3.new(0, 0, 0), 0.15), Enum.Material.WoodPlanks)
	lid.CanCollide = false
	lid.Massless = true
	local lidWeld = Instance.new("Weld")
	lidWeld.Name = "LidHinge"
	lidWeld.Part0 = root
	lidWeld.Part1 = lid
	lidWeld.C0 = hingeOnBody
	lidWeld.C1 = hingeOnLid
	lidWeld.Parent = lid
	local l = lid.CFrame
	decor(model, lid, "Band", Vector3.new(MIMIC_LID.X + 0.05, 0.25, MIMIC_LID.Z + 0.05), l * CFrame.new(0, -0.2, 0), band, Enum.Material.Metal)
	for i = -3, 3 do
		decor(model, lid, "Tooth", Vector3.new(0.3, 0.45, 0.2), l * CFrame.new(i * 0.5 + 0.25, -MIMIC_LID.Y / 2 - 0.15, -MIMIC_LID.Z / 2 + 0.15), teeth, Enum.Material.SmoothPlastic)
	end
	local eyes: { BasePart } = {}
	for _, x in { -0.7, 0.7 } do
		local eye = decor(model, lid, "Eye", Vector3.new(0.45, 0.3, 0.1), l * CFrame.new(x, 0.15, -MIMIC_LID.Z / 2 - 0.03), def.AccentColor, Enum.Material.Neon)
		table.insert(eyes, eye)
	end
	local light = Instance.new("PointLight")
	light.Color = def.AccentColor
	light.Range = 7
	light.Brightness = 1.2
	light.Parent = lid

	model.PrimaryPart = root
	local hum = humanoid(model, def, Enum.HumanoidRigType.R15, MIMIC_LEG)
	return {
		Model = model,
		Humanoid = hum,
		Root = root,
		Eyes = eyes,
		Shoulder = nil,
		ShoulderC0 = nil,
		Lid = lidWeld,
		LidC0 = hingeOnBody,
	}
end

-- Height of each rig's root above the floor it stands on.
EnemyRigs.RootHeight = {
	AnimatedArmor = 3,
	ArcaneWisp = 0, -- the Wisp adds its HoverHeight
	Mimic = MIMIC_LEG + MIMIC_BODY.Y / 2,
} :: { [string]: number }

return EnemyRigs
