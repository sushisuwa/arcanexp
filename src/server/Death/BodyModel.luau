--!strict
--[[
	BodyModel: the things a dead wizard leaves behind, built from parts in the
	same layered style as the room dressing (docs/visuals.md).

	- BodyModel.preserve(character) -> Model?  a frozen copy of a dead character,
	  so the body stays after the player respawns in the Tower.
	- BodyModel.satchel(floorPoint, facing, items) -> (Model, ProximityPrompt)
	  a leather loot bag with a brass buckle, a glint of whatever is inside, and
	  the "Open" prompt.
	- BodyModel.nameplate(body, name)  a small "fallen wizard" plate over the body.
	- BodyModel.paperBurst(part)       torn-page scraps when a page is torn out.
	- BodyModel.puff(point)            dust when an emptied bag crumbles away.
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items)
local RelicsConfig = require(ReplicatedStorage.Shared.Config.Relics)
local Theme = require(ReplicatedStorage.Shared.UI.Theme)

type BagItem = LootTypes.BagItem

local LEATHER = Color3.fromRGB(104, 68, 42)
local LEATHER_DARK = Color3.fromRGB(70, 44, 28)
local BRASS = Color3.fromRGB(196, 158, 82)
local PAPER = Color3.fromRGB(236, 224, 190)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90))

local BodyModel = {}

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- The most valuable thing in the bag decides the glint colour.
local function glintColor(items: { BagItem }): Color3?
	local best: Color3? = nil
	local bestWeight = math.huge
	for _, item in items do
		if item.Kind == "Relic" and item.Rarity then
			local rarity = RelicsConfig.rarity(item.Rarity)
			if rarity and rarity.Weight < bestWeight then
				bestWeight = rarity.Weight
				best = rarity.Color
			end
		end
	end
	if best then
		return best
	end
	local first = items[1]
	local def = if first then ItemsConfig.get(first.Kind) else nil
	return if def then def.Color else nil
end

-- Copies a dead character into a frozen body: no scripts, no prompts, no aura,
-- no tags or attributes, every part anchored where it lay.
function BodyModel.preserve(character: Model): Model?
	character.Archivable = true
	local ok, result = pcall(function()
		return character:Clone()
	end)
	if not (ok and result) then
		warn(`[DeathService] couldn't copy {character.Name}'s body: {result}`)
		return nil
	end
	local body = result :: Model
	local doomed: { Instance } = {}
	for _, d in body:GetDescendants() do
		for _, tag in CollectionService:GetTags(d) do
			CollectionService:RemoveTag(d, tag)
		end
		if
			d:IsA("Script")
			or d:IsA("LocalScript")
			or d:IsA("ModuleScript")
			or d:IsA("ProximityPrompt")
			or d:IsA("ForceField")
			or d:IsA("BillboardGui")
			or d:IsA("Sound")
			or d.Name == "ResonanceParticles"
			or d.Name == "ResonanceLight"
			or d.Name == "RevivePromptAnchor"
		then
			table.insert(doomed, d)
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
			d.AssemblyLinearVelocity = Vector3.zero
		end
	end
	for _, d in doomed do
		d:Destroy()
	end
	for _, tag in CollectionService:GetTags(body) do
		CollectionService:RemoveTag(body, tag)
	end
	for name in body:GetAttributes() do
		body:SetAttribute(name, nil)
	end
	local humanoid = body:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
		humanoid.BreakJointsOnDeath = false
		humanoid.EvaluateStateMachine = false
	end
	body.Name = `{character.Name}'s body`
	return body
end

-- A leather satchel lying on its side next to the body.
function BodyModel.satchel(floorPoint: Vector3, facing: Vector3, items: { BagItem }): (Model, ProximityPrompt)
	local model = Instance.new("Model")
	model.Name = "LootBag"
	local flat = Vector3.new(facing.X, 0, facing.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.new(0, 0, -1)
	end
	-- Slightly tipped over, as if it fell off the wizard's shoulder.
	local base = CFrame.lookAt(floorPoint, floorPoint + flat.Unit) * CFrame.Angles(0, math.rad(25), math.rad(-12))

	local pouch = part(model, "Pouch", Vector3.new(1.9, 1.35, 1.1), base * CFrame.new(0, 0.7, 0), LEATHER, Enum.Material.Fabric)
	part(model, "PouchBottom", Vector3.new(1.1, 1.9, 1.9), base * CFrame.new(0, 0.12, 0) * UPRIGHT, LEATHER_DARK, Enum.Material.Fabric, Enum.PartType.Cylinder)
	part(model, "Flap", Vector3.new(2.0, 0.18, 1.2), base * CFrame.new(0, 1.42, -0.1) * CFrame.Angles(math.rad(-14), 0, 0), LEATHER_DARK, Enum.Material.Fabric)
	part(model, "FlapLip", Vector3.new(1.4, 0.55, 0.16), base * CFrame.new(0, 1.15, -0.66), LEATHER_DARK, Enum.Material.Fabric)
	part(model, "Buckle", Vector3.new(0.42, 0.34, 0.12), base * CFrame.new(0, 1.05, -0.76), BRASS, Enum.Material.Metal)
	part(model, "BuckleTongue", Vector3.new(0.08, 0.3, 0.14), base * CFrame.new(0, 1.05, -0.78), LEATHER_DARK, Enum.Material.Metal)
	-- The shoulder strap trails across the floor.
	for i = 0, 3 do
		part(model, "Strap", Vector3.new(0.32, 0.08, 0.9), base * CFrame.new(1.05 + i * 0.55, 0.06, 0.2 + math.sin(i) * 0.3) * CFrame.Angles(0, math.rad(70 + i * 12), 0), LEATHER_DARK, Enum.Material.Fabric)
	end
	part(model, "StrapRing", Vector3.new(0.12, 0.34, 0.34), base * CFrame.new(0.98, 0.9, 0) * UPRIGHT, BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
	-- Side pocket with a stitched seam.
	part(model, "Pocket", Vector3.new(0.18, 0.7, 0.7), base * CFrame.new(-1.0, 0.6, 0), LEATHER, Enum.Material.Fabric)
	part(model, "Seam", Vector3.new(0.05, 0.05, 0.72), base * CFrame.new(-1.1, 0.95, 0), PAPER, Enum.Material.Fabric)

	-- A glint of what's inside, peeking out from under the flap.
	local color = glintColor(items)
	if color then
		local glint = part(model, "Glint", Vector3.new(0.38, 0.38, 0.38), base * CFrame.new(0.45, 1.25, -0.55) * CFrame.Angles(math.rad(35), math.rad(45), 0), color, Enum.Material.Neon)
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 9
		light.Brightness = 1.4
		light.Shadows = false
		light.Parent = glint
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		sparkle.Color = ColorSequence.new(color)
		sparkle.LightEmission = 1
		sparkle.LightInfluence = 0
		sparkle.Rate = 3
		sparkle.Lifetime = NumberRange.new(0.6, 1.1)
		sparkle.Speed = NumberRange.new(0.3, 0.8)
		sparkle.SpreadAngle = Vector2.new(60, 60)
		sparkle.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) })
		sparkle.Parent = glint
	end

	model.PrimaryPart = pouch
	local anchor = Instance.new("Attachment")
	anchor.Name = "PromptAnchor"
	anchor.Position = Vector3.new(0, 0.9, 0)
	anchor.Parent = pouch
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "OpenBag"
	prompt.ActionText = "Open bag"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = DeathConfig.Body.PromptDistance
	prompt.RequiresLineOfSight = false
	-- The body's "Tear a page" prompt also uses F and is usually closer; by default
	-- only the nearest F prompt shows, which would hide the bag. Always show it.
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow
	prompt.Parent = anchor
	return model, prompt
end

function BodyModel.nameplate(adornee: BasePart, name: string): BillboardGui
	local gui = Instance.new("BillboardGui")
	gui.Name = "BodyPlate"
	gui.Size = UDim2.fromOffset(150, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 2.6, 0)
	gui.MaxDistance = 45
	gui.AlwaysOnTop = false -- AlwaysOnTop billboards don't draw in some Studio builds
	gui.LightInfluence = 0
	gui.Adornee = adornee
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.BackgroundTransparency = 1
	title.Size = UDim2.new(1, 0, 0.6, 0)
	title.FontFace = Theme.Fonts.Title
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(235, 225, 245)
	title.TextStrokeTransparency = 0.3
	title.Text = name
	title.Parent = gui
	local sub = Instance.new("TextLabel")
	sub.Name = "Sub"
	sub.BackgroundTransparency = 1
	sub.Position = UDim2.fromScale(0, 0.6)
	sub.Size = UDim2.new(1, 0, 0.4, 0)
	sub.FontFace = Theme.Fonts.Bold
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(200, 120, 120)
	sub.TextStrokeTransparency = 0.4
	sub.Text = "FALLEN"
	sub.Parent = gui
	gui.Parent = adornee
	return gui
end

-- Scraps of paper flutter out when a page is torn from a body's spellbook.
function BodyModel.paperBurst(at: BasePart)
	local attachment = Instance.new("Attachment")
	attachment.Name = "TearBurst"
	attachment.Parent = at
	local scraps = Instance.new("ParticleEmitter")
	scraps.Color = ColorSequence.new(PAPER, Color3.fromRGB(210, 190, 150))
	scraps.LightInfluence = 0.6
	scraps.Lifetime = NumberRange.new(1.2, 2)
	scraps.Speed = NumberRange.new(4, 9)
	scraps.SpreadAngle = Vector2.new(70, 70)
	scraps.EmissionDirection = Enum.NormalId.Top
	scraps.Acceleration = Vector3.new(0, -9, 0)
	scraps.Drag = 2.5
	scraps.Rotation = NumberRange.new(0, 360)
	scraps.RotSpeed = NumberRange.new(-260, 260)
	scraps.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.32), NumberSequenceKeypoint.new(1, 0.22) })
	scraps.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.8, 0), NumberSequenceKeypoint.new(1, 1) })
	scraps.Enabled = false
	scraps.Parent = attachment
	local glow = Instance.new("ParticleEmitter")
	glow.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	glow.Color = ColorSequence.new(Color3.fromRGB(190, 150, 255))
	glow.LightEmission = 1
	glow.LightInfluence = 0
	glow.Lifetime = NumberRange.new(0.5, 0.9)
	glow.Speed = NumberRange.new(2, 5)
	glow.SpreadAngle = Vector2.new(180, 180)
	glow.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) })
	glow.Enabled = false
	glow.Parent = attachment
	scraps:Emit(26)
	glow:Emit(14)
	Debris:AddItem(attachment, 3)
end

function BodyModel.puff(point: Vector3, parent: Instance)
	local holder = part(parent, "BagPuff", Vector3.new(0.2, 0.2, 0.2), CFrame.new(point + Vector3.new(0, 0.6, 0)), LEATHER, Enum.Material.Fabric)
	holder.Transparency = 1
	local dust = Instance.new("ParticleEmitter")
	dust.Texture = "rbxasset://textures/particles/smoke_main.dds"
	dust.Color = ColorSequence.new(Color3.fromRGB(150, 130, 110))
	dust.Lifetime = NumberRange.new(0.6, 1.1)
	dust.Speed = NumberRange.new(1, 3)
	dust.SpreadAngle = Vector2.new(180, 40)
	dust.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1.6) })
	dust.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) })
	dust.Enabled = false
	dust.Parent = holder
	dust:Emit(12)
	Debris:AddItem(holder, 2)
end

return BodyModel
