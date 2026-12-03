--!strict
--[[
	ExitFx: what an extraction looks like (server side, so every player sees it).

	- beam(): the light beam that rises from an exit while someone channels it
	  (DOC: visible to every player within 150 studs), drawn through walls and the
	  ruin's ceiling with a Highlight. Tagged "ExtractionBeam";
	  each client hides beams farther than 150 studs from its own character
	  (ExtractionController), so the server never has to pick viewers.
	- portal(): the rift that stays open 3 s after a channel completes.
	- flash(): the burst on a wizard who extracts.
]]

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local ExtractionConfig = require(ReplicatedStorage.Shared.Config.Extraction)

local BEAM_TAG = "ExtractionBeam"
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- a Cylinder's axis is X; turn it to Y

local ExitFx = {
	BeamTag = BEAM_TAG,
}

local function part(name: string, shape: Enum.PartType, size: Vector3, cframe: CFrame, color: Color3, transparency: number, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = Enum.Material.Neon
	p.Transparency = transparency
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function motes(parent: BasePart, color: Color3, rate: number, speed: NumberRange, lifetime: NumberRange, size: number): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Name = "Motes"
	e.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Rate = rate
	e.Speed = speed
	e.Lifetime = lifetime
	e.SpreadAngle = Vector2.new(12, 12)
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size),
		NumberSequenceKeypoint.new(1, 0),
	})
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Parent = parent
	return e
end

-- A column of light from `floorPoint` up into the sky.
function ExitFx.beam(floorPoint: Vector3, color: Color3, exitKind: string): Model
	local cfg = ExtractionConfig.Beam
	local model = Instance.new("Model")
	model.Name = "ExtractionBeam"
	model:SetAttribute("BaseX", floorPoint.X)
	model:SetAttribute("BaseY", floorPoint.Y)
	model:SetAttribute("BaseZ", floorPoint.Z)
	model:SetAttribute("Exit", exitKind)

	local mid = CFrame.new(floorPoint + Vector3.new(0, cfg.Height / 2, 0)) * UPRIGHT
	local core = part("Core", Enum.PartType.Cylinder, Vector3.new(cfg.Height, cfg.Width, cfg.Width), mid, Color3.new(1, 1, 1):Lerp(color, 0.35), 0.15, model)
	part("Glow", Enum.PartType.Cylinder, Vector3.new(cfg.Height, cfg.GlowWidth, cfg.GlowWidth), mid, color, 0.78, model)
	local ring = part(
		"BaseRing",
		Enum.PartType.Cylinder,
		Vector3.new(0.2, cfg.GlowWidth + 4, cfg.GlowWidth + 4),
		CFrame.new(floorPoint + Vector3.new(0, 0.15, 0)) * UPRIGHT,
		color,
		0.35,
		model
	)
	model.PrimaryPart = core

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = cfg.LightRange
	light.Brightness = 3
	light.Shadows = false
	light.Parent = ring

	-- Motes rise up the beam from its base.
	local emitterPart = part("Emitter", Enum.PartType.Block, Vector3.new(cfg.GlowWidth, 0.2, cfg.GlowWidth), CFrame.new(floorPoint + Vector3.new(0, 0.5, 0)), color, 1, model)
	local rising = motes(emitterPart, color, 30, NumberRange.new(14, 22), NumberRange.new(2, 3.5), 0.7)
	rising.EmissionDirection = Enum.NormalId.Top
	rising.Shape = Enum.ParticleEmitterShape.Box

	-- A slow pulse so it reads as alive from far away.
	local pulse = TweenService:Create(core, TweenInfo.new(0.8, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Transparency = 0.4,
	})
	pulse:Play()

	-- The ruin has a ceiling and walls, so the beam also draws through them (like the
	-- Blazing aura). Clients switch this off for beams more than 150 studs away.
	local through = Instance.new("Highlight")
	through.Name = "ThroughWalls"
	through.Adornee = model
	through.FillColor = color
	through.FillTransparency = 0.55
	through.OutlineTransparency = 1
	through.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	through.Parent = model

	CollectionService:AddTag(model, BEAM_TAG)
	return model
end

-- A rift standing on the floor point, facing `facing` (any horizontal direction).
function ExitFx.portal(floorPoint: Vector3, color: Color3, facing: Vector3?, lifetime: number): Model
	local model = Instance.new("Model")
	model.Name = "ExtractionPortal"
	local look = if facing and facing.Magnitude > 0.01 then Vector3.new(facing.X, 0, facing.Z).Unit else Vector3.zAxis
	local center = floorPoint + Vector3.new(0, 6, 0)
	-- A Cylinder's flat faces point along X; face the disc along `look`.
	local frame = CFrame.lookAt(center, center + look) * CFrame.Angles(0, math.rad(90), 0)
	local disc = part("Rift", Enum.PartType.Cylinder, Vector3.new(0.3, 0.5, 0.5), frame, color, 0.2, model)
	local rim = part("Rim", Enum.PartType.Cylinder, Vector3.new(0.2, 0.6, 0.6), frame, Color3.new(1, 1, 1), 0.5, model)
	local swirl = motes(disc, color, 60, NumberRange.new(2, 5), NumberRange.new(0.6, 1.2), 0.6)
	swirl.SpreadAngle = Vector2.new(180, 180)
	swirl.RotSpeed = NumberRange.new(-200, 200)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 24
	light.Brightness = 4
	light.Parent = disc

	local open = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
	TweenService:Create(disc, open, { Size = Vector3.new(0.3, 11, 11) }):Play()
	TweenService:Create(rim, open, { Size = Vector3.new(0.2, 12.5, 12.5) }):Play()
	task.delay(math.max(0, lifetime - 0.3), function()
		if disc.Parent then
			local close = TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			TweenService:Create(disc, close, { Size = Vector3.new(0.3, 0.2, 0.2), Transparency = 1 }):Play()
			TweenService:Create(rim, close, { Size = Vector3.new(0.2, 0.2, 0.2), Transparency = 1 }):Play()
		end
	end)
	Debris:AddItem(model, lifetime + 0.1)
	return model
end

-- A quick burst of light where a wizard leaves the ruin.
function ExitFx.flash(position: Vector3, color: Color3, parent: Instance)
	local orb = part("ExtractFlash", Enum.PartType.Ball, Vector3.new(2, 2, 2), CFrame.new(position), color, 0.1, parent)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 30
	light.Brightness = 6
	light.Parent = orb
	TweenService:Create(orb, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(14, 14, 14),
		Transparency = 1,
	}):Play()
	TweenService:Create(light, TweenInfo.new(0.6), { Brightness = 0 }):Play()
	Debris:AddItem(orb, 0.7)
end

return ExitFx
