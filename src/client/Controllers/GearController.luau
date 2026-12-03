--!strict
--[[
	GearController: gives every wizard a staff and robe pieces, built locally from
	parts on each client (cosmetic only, nothing replicates and nothing collides).

	- Staff in the right hand: wooden shaft, wrapped grip, brass bands and a
	  three-pronged head holding a glowing crystal. The crystal takes the colour of
	  the last spell its owner cast and flares on every cast (Vfx.Cast).
	- Robe pieces sized to the avatar's torso: shoulder mantle, folded hood, a cape
	  down the back with a brass hem and emblem, and a belt with a buckle, a pouch
	  and a little spellbook. Robe colour is picked per player (Config/Visuals Gear).

	Works on R15 and R6 rigs. Turn it off with Config/Visuals Gear.Enabled.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Visuals = require(ReplicatedStorage.Shared.Config.Visuals)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items)
local Particles = require(script.Parent.Parent.Vfx.Particles)
local Vfx = require(script.Parent.Parent.Vfx.Vfx)

local G = Visuals.Gear
local WHITE = Color3.new(1, 1, 1)
local UP = CFrame.Angles(0, 0, math.rad(90)) -- turns a cylinder's X axis to point up

local GearController = {
	Priority = 30,
}

type Gear = {
	Model: Model,
	Crystal: BasePart,
	Light: PointLight,
	Sparks: ParticleEmitter,
	CoreGem: BasePart,
	CoreSetting: BasePart,
}

local gearByUserId: { [number]: Gear } = {}
local showCore: (p: Player) -> ()

local function gearPart(
	parent: Instance,
	name: string,
	shape: Enum.PartType,
	size: Vector3,
	color: Color3,
	material: Enum.Material,
	attachTo: BasePart,
	offset: CFrame
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Size = size
	part.Color = color
	part.Material = material
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = attachTo.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = attachTo
	weld.Part1 = part
	weld.C0 = offset
	weld.Parent = part
	part.Parent = parent
	return part
end

local function cylinder(parent: Instance, name: string, length: number, diameter: number, color: Color3, material: Enum.Material, attachTo: BasePart, at: CFrame): Part
	return gearPart(parent, name, Enum.PartType.Cylinder, Vector3.new(length, diameter, diameter), color, material, attachTo, at * UP)
end

local function robeColor(userId: number): Color3
	local palette = G.RobePalette
	return palette[(math.abs(userId) % #palette) + 1]
end

local function buildStaff(model: Model, hand: BasePart, isR15: boolean): (BasePart, PointLight, ParticleEmitter, BasePart, BasePart)
	local length = G.StaffLength
	local below = 3.1 -- studs of staff under the hand
	-- Grip: the staff runs along the hand's Y axis, held low and tipped forward
	-- and outward so its head stays clear of the crosshair in the
	-- over-the-shoulder camera (playtested in Studio).
	local tilt = CFrame.Angles(math.rad(G.StaffTilt[1]), math.rad(G.StaffTilt[2]), math.rad(G.StaffTilt[3]))
	local grip = if isR15 then CFrame.new(0, -0.05, -0.05) * tilt else CFrame.new(0, -0.9, -0.1) * tilt
	local function at(y: number): CFrame
		return grip * CFrame.new(0, y, 0)
	end
	local top = length - below
	cylinder(model, "StaffShaft", length, 0.32, G.StaffWood, Enum.Material.Wood, hand, at(top - length / 2))
	cylinder(model, "StaffGrip", 1.1, 0.42, G.GripWrap, Enum.Material.Fabric, hand, at(0))
	cylinder(model, "StaffFerrule", 0.35, 0.4, G.Brass, Enum.Material.Metal, hand, at(-below + 0.17))
	cylinder(model, "StaffBand", 0.22, 0.42, G.Brass, Enum.Material.Metal, hand, at(top - 1.2))
	cylinder(model, "StaffCollar", 0.4, 0.62, G.Brass, Enum.Material.Metal, hand, at(top - 0.2))
	-- Three prongs curling up around the crystal.
	for i = 0, 2 do
		local angle = math.rad(120 * i)
		gearPart(
			model,
			"StaffProng",
			Enum.PartType.Block,
			Vector3.new(0.16, 1.3, 0.16),
			G.Brass,
			Enum.Material.Metal,
			hand,
			at(top + 0.5) * CFrame.Angles(0, angle, 0) * CFrame.new(0.38, 0, 0) * CFrame.Angles(0, 0, math.rad(-14))
		)
	end
	local crystal = gearPart(
		model,
		"StaffCrystal",
		Enum.PartType.Block,
		Vector3.new(0.5, 0.9, 0.5),
		G.DefaultCrystal,
		Enum.Material.Neon,
		hand,
		at(top + 0.6) * CFrame.Angles(0, math.rad(45), 0)
	)
	-- Milestone 8: the equipped staff core sits in a brass setting below the head,
	-- glowing in the core's colour (hidden with no core: the Apprentice's plain staff).
	local setting = cylinder(model, "StaffCoreSetting", 0.5, 0.58, G.Brass, Enum.Material.Metal, hand, at(top - 0.75))
	local coreGem = gearPart(
		model,
		"StaffCoreGem",
		Enum.PartType.Block,
		Vector3.new(0.34, 0.5, 0.34),
		G.DefaultCrystal,
		Enum.Material.Neon,
		hand,
		at(top - 0.75) * CFrame.new(0, 0, -0.3) * CFrame.Angles(0, math.rad(45), 0)
	)
	local light = Instance.new("PointLight")
	light.Color = G.DefaultCrystal
	light.Range = 8
	light.Brightness = 1.2
	light.Parent = crystal
	local attachment = Instance.new("Attachment")
	attachment.Parent = crystal
	local sparks = Particles.emitter(attachment, {
		Texture = Visuals.Textures.Spark,
		Color = G.DefaultCrystal,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(0.3, 1),
		Rate = 4,
		LightEmission = 1,
	})
	return crystal, light, sparks, coreGem, setting
end

local function buildRobe(model: Model, character: Model, root: BasePart, humanoid: Humanoid, userId: number)
	local isR15 = humanoid.RigType == Enum.HumanoidRigType.R15
	local torso = character:FindFirstChild(if isR15 then "UpperTorso" else "Torso")
	local waist = character:FindFirstChild(if isR15 then "LowerTorso" else "Torso")
	if not (torso and torso:IsA("BasePart") and waist and waist:IsA("BasePart")) then
		return
	end
	local robe = robeColor(userId)
	local dark = robe:Lerp(Color3.new(0, 0, 0), 0.3)
	local size = torso.Size
	local top = size.Y / 2

	-- Shoulder mantle and the folded hood behind the neck.
	gearPart(model, "Mantle", Enum.PartType.Block, Vector3.new(size.X * 1.12, 0.38, size.Z * 1.3), robe, Enum.Material.Fabric, torso, CFrame.new(0, top - 0.1, 0))
	gearPart(model, "MantleTrim", Enum.PartType.Block, Vector3.new(size.X * 1.14, 0.12, size.Z * 1.32), G.Brass, Enum.Material.Metal, torso, CFrame.new(0, top - 0.32, 0))
	gearPart(model, "Hood", Enum.PartType.Block, Vector3.new(size.X * 0.55, 0.6, 0.5), dark, Enum.Material.Fabric, torso, CFrame.new(0, top + 0.12, size.Z / 2 + 0.2))
	gearPart(model, "Clasp", Enum.PartType.Block, Vector3.new(0.32, 0.32, 0.12), G.Brass, Enum.Material.Metal, torso, CFrame.new(0, top - 0.3, -size.Z * 0.66) * CFrame.Angles(0, 0, math.rad(45)))

	-- Cape: from the shoulders to just above the floor, hanging a little off the back.
	local torsoY = root.CFrame:ToObjectSpace(torso.CFrame).Y
	local floorBelowRoot = if isR15 then humanoid.HipHeight + root.Size.Y / 2 else root.Size.Y / 2 + 2
	local capeLength = math.max(2, torsoY + top + floorBelowRoot - 0.6)
	local capeWidth = size.X * 0.92
	local hang = CFrame.new(0, top - 0.2, size.Z / 2 + 0.12) * CFrame.Angles(math.rad(5), 0, 0)
	gearPart(model, "Cape", Enum.PartType.Block, Vector3.new(capeWidth, capeLength, 0.12), robe, Enum.Material.Fabric, torso, hang * CFrame.new(0, -capeLength / 2, 0))
	gearPart(model, "CapeHem", Enum.PartType.Block, Vector3.new(capeWidth + 0.02, 0.26, 0.14), G.Brass, Enum.Material.Metal, torso, hang * CFrame.new(0, -capeLength + 0.2, 0))
	gearPart(model, "CapeEmblem", Enum.PartType.Block, Vector3.new(0.6, 0.6, 0.14), G.Brass, Enum.Material.Metal, torso, hang * CFrame.new(0, -capeLength * 0.3, 0.02) * CFrame.Angles(0, 0, math.rad(45)))

	-- Belt with buckle, pouch and spellbook.
	local wsize = waist.Size
	local beltY = if isR15 then 0.05 else -wsize.Y / 2 + 0.35
	gearPart(model, "Belt", Enum.PartType.Block, Vector3.new(wsize.X * 1.06, 0.32, wsize.Z * 1.14), G.Leather, Enum.Material.Leather, waist, CFrame.new(0, beltY, 0))
	gearPart(model, "Buckle", Enum.PartType.Block, Vector3.new(0.42, 0.38, 0.1), G.Brass, Enum.Material.Metal, waist, CFrame.new(0, beltY, -wsize.Z * 0.6))
	gearPart(model, "Pouch", Enum.PartType.Block, Vector3.new(0.5, 0.5, 0.32), G.Leather, Enum.Material.Leather, waist, CFrame.new(wsize.X * 0.56, beltY - 0.3, wsize.Z * 0.15))
	gearPart(model, "Spellbook", Enum.PartType.Block, Vector3.new(0.24, 0.72, 0.56), dark, Enum.Material.Fabric, waist, CFrame.new(-wsize.X * 0.6, beltY - 0.3, 0))
	gearPart(model, "SpellbookClasp", Enum.PartType.Block, Vector3.new(0.26, 0.16, 0.16), G.Brass, Enum.Material.Metal, waist, CFrame.new(-wsize.X * 0.6, beltY - 0.3, -0.2))
end

-- The player attribute StaffCore (TowerService) names the equipped core.
showCore = function(p: Player)
	local gear = gearByUserId[p.UserId]
	if not gear then
		return
	end
	local coreId = p:GetAttribute("StaffCore")
	local def = if type(coreId) == "string" then ItemsConfig.gear(coreId) else nil
	gear.CoreGem.Transparency = if def then 0 else 1
	gear.CoreSetting.Transparency = if def then 0 else 1
	if def then
		gear.CoreGem.Color = def.Color
	end
end

local function equip(p: Player, character: Model)
	local old = gearByUserId[p.UserId]
	if old then
		old.Model:Destroy()
		gearByUserId[p.UserId] = nil
	end
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not (humanoid and humanoid:IsA("Humanoid") and root and root:IsA("BasePart")) then
		return
	end
	local isR15 = humanoid.RigType == Enum.HumanoidRigType.R15
	local hand = character:WaitForChild(if isR15 then "RightHand" else "Right Arm", 10)
	if not (hand and hand:IsA("BasePart")) or character.Parent == nil then
		return
	end
	-- Let avatar scaling settle before measuring the torso.
	task.wait(0.2)
	local model = Instance.new("Model")
	model.Name = "WizardGear"
	local crystal, light, sparks, coreGem, setting = buildStaff(model, hand, isR15)
	buildRobe(model, character, root, humanoid, p.UserId)
	model.Parent = character
	gearByUserId[p.UserId] = { Model = model, Crystal = crystal, Light = light, Sparks = sparks, CoreGem = coreGem, CoreSetting = setting }
	showCore(p)
end

-- The caster's staff crystal takes the spell's colour and flares.
local function onCast(userId: number, color: Color3, _spellId: string)
	local gear = gearByUserId[userId]
	if not (gear and gear.Model.Parent) then
		return
	end
	gear.Crystal.Color = color
	gear.Sparks.Color = ColorSequence.new(color:Lerp(WHITE, 0.4), color)
	gear.Light.Color = color
	gear.Light.Brightness = 6
	gear.Light.Range = 14
	TweenService:Create(gear.Light, TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 1.2, Range = 8 }):Play()
	gear.Sparks:Emit(10)
end

local function watchPlayer(p: Player)
	p.CharacterAdded:Connect(function(character)
		equip(p, character)
	end)
	p:GetAttributeChangedSignal("StaffCore"):Connect(function()
		showCore(p)
	end)
	if p.Character then
		task.spawn(equip, p, p.Character)
	end
end

function GearController:Start()
	if not G.Enabled then
		return
	end
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	Players.PlayerRemoving:Connect(function(p)
		gearByUserId[p.UserId] = nil
	end)
	Vfx.Cast:Connect(onCast)
end

return GearController
