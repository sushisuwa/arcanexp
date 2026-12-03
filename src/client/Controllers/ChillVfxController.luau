--!strict
--[[
	ChillVfxController: shows who Frost Lance has slowed, locally.

	The server tags a chilled wizard or enemy "Chilled" (Combat/Chill) for as long as
	the slow lasts. Here each client tints the model icy blue with a Highlight, lets
	frost flakes fall off it, and puffs a little frost when the chill starts and when
	it wears off. Cosmetic only.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Visuals = require(ReplicatedStorage.Shared.Config.Visuals)
local Particles = require(script.Parent.Parent.Vfx.Particles)

local TAG = "Chilled"
local WHITE = Color3.new(1, 1, 1)

local ChillVfxController = {
	Priority = 30,
}

type Dressing = { Highlight: Highlight, Emitter: ParticleEmitter?, Anchor: Attachment? }

local dressed: { [Instance]: Dressing } = {}

-- The part the frost falls from: the torso if it has one, else the root.
local function bodyPart(model: Model): BasePart?
	for _, name in { "UpperTorso", "Torso", "HumanoidRootPart" } do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			return part
		end
	end
	return model.PrimaryPart
end

local function puff(model: Model)
	local part = bodyPart(model)
	if not part then
		return
	end
	local C = Visuals.Spells.Chilled
	Particles.burst(part.Position, 14, {
		Texture = Visuals.Textures.Glow,
		Color = ColorSequence.new(WHITE, C.Fill),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2), NumberSequenceKeypoint.new(1, 2.6) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(3, 7),
		Drag = 4,
		LightEmission = 0.5,
	})
end

local function dress(instance: Instance)
	if dressed[instance] or not instance:IsA("Model") then
		return
	end
	local model = instance :: Model
	local C = Visuals.Spells.Chilled
	local highlight = Instance.new("Highlight")
	highlight.Name = "ChillTint"
	highlight.FillColor = C.Fill
	highlight.FillTransparency = C.FillTransparency
	highlight.OutlineColor = C.Outline
	highlight.OutlineTransparency = C.OutlineTransparency
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Adornee = model
	highlight.Parent = model
	local dressing: Dressing = { Highlight = highlight }
	local part = bodyPart(model)
	if part then
		local anchor = Instance.new("Attachment")
		anchor.Name = "ChillFrost"
		anchor.Parent = part
		dressing.Anchor = anchor
		dressing.Emitter = Particles.emitter(anchor, {
			Texture = Visuals.Textures.Spark,
			Color = ColorSequence.new(WHITE, C.Fill),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(0.6, 1.1),
			Speed = NumberRange.new(0.5, 1.5),
			Acceleration = Vector3.new(0, -5, 0),
			Rate = C.FlakeRate,
			LightEmission = 0.8,
			RotSpeed = NumberRange.new(-90, 90),
			Shape = Enum.ParticleEmitterShape.Box,
		})
	end
	dressed[instance] = dressing
	puff(model)
end

local function undress(instance: Instance)
	local dressing = dressed[instance]
	if not dressing then
		return
	end
	dressed[instance] = nil
	dressing.Highlight:Destroy()
	if dressing.Anchor then
		dressing.Anchor:Destroy()
	end
	if instance:IsA("Model") and instance.Parent then
		puff(instance)
	end
end

function ChillVfxController:Start()
	CollectionService:GetInstanceAddedSignal(TAG):Connect(dress)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(undress)
	for _, instance in CollectionService:GetTagged(TAG) do
		dress(instance)
	end
end

return ChillVfxController
