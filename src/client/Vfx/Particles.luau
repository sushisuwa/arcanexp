--!strict
-- Small helpers for client-side effects: particle emitters, one-shot bursts,
-- throwaway parts that fade out, and flashes of light. Cosmetic only.

local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local Particles = {}

export type EmitterProps = {
	Texture: string,
	Color: ColorSequence | Color3,
	Size: NumberSequence | number,
	Transparency: NumberSequence?,
	Lifetime: NumberRange,
	Speed: NumberRange?,
	Rate: number?,
	SpreadAngle: Vector2?,
	Drag: number?,
	Acceleration: Vector3?,
	LightEmission: number?,
	LightInfluence: number?,
	RotSpeed: NumberRange?,
	Rotation: NumberRange?,
	ZOffset: number?,
	LockedToPart: boolean?,
	Shape: Enum.ParticleEmitterShape?,
	ShapeStyle: Enum.ParticleEmitterShapeStyle?,
	EmissionDirection: Enum.NormalId?,
}

local function sequence(value: ColorSequence | Color3): ColorSequence
	if typeof(value) == "Color3" then
		return ColorSequence.new(value)
	end
	return value
end

local function numbers(value: NumberSequence | number): NumberSequence
	if type(value) == "number" then
		return NumberSequence.new(value)
	end
	return value
end

function Particles.emitter(parent: Instance, props: EmitterProps): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Texture = props.Texture
	e.Color = sequence(props.Color)
	e.Size = numbers(props.Size)
	e.Transparency = props.Transparency or NumberSequence.new(0)
	e.Lifetime = props.Lifetime
	e.Speed = props.Speed or NumberRange.new(0)
	e.Rate = props.Rate or 0
	e.SpreadAngle = props.SpreadAngle or Vector2.new(180, 180)
	e.Drag = props.Drag or 0
	e.Acceleration = props.Acceleration or Vector3.zero
	e.LightEmission = props.LightEmission or 0
	e.LightInfluence = props.LightInfluence or 0
	e.RotSpeed = props.RotSpeed or NumberRange.new(0)
	e.Rotation = props.Rotation or NumberRange.new(0, 360)
	e.ZOffset = props.ZOffset or 0
	e.LockedToPart = props.LockedToPart or false
	if props.Shape then
		e.Shape = props.Shape
	end
	if props.ShapeStyle then
		e.ShapeStyle = props.ShapeStyle
	end
	if props.EmissionDirection then
		e.EmissionDirection = props.EmissionDirection
	end
	e.Parent = parent
	return e
end

-- A free-standing attachment at a world position (parented to Terrain).
function Particles.anchorAt(position: Vector3, lifetime: number): Attachment
	local attachment = Instance.new("Attachment")
	attachment.WorldPosition = position
	attachment.Parent = workspace.Terrain
	Debris:AddItem(attachment, lifetime)
	return attachment
end

-- Emits `count` particles once at `position` and cleans up afterwards.
function Particles.burst(position: Vector3, count: number, props: EmitterProps)
	if count <= 0 then
		return
	end
	local attachment = Particles.anchorAt(position, props.Lifetime.Max + 0.2)
	local e = Particles.emitter(attachment, props)
	e.Enabled = false
	e:Emit(count)
end

-- A short-lived glowing light at a point that fades to nothing.
function Particles.flash(position: Vector3, color: Color3, range: number, brightness: number, duration: number)
	local attachment = Particles.anchorAt(position, duration + 0.1)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = false
	light.Parent = attachment
	TweenService:Create(light, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Brightness = 0 }):Play()
end

-- An anchored, non-colliding effect part.
function Particles.part(shape: Enum.PartType, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?, parent: Instance): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = material or Enum.Material.Neon
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Parent = parent
	return part
end

-- Tweens a part to `goal` and destroys it when done.
function Particles.fadeOut(part: BasePart, duration: number, goal: { [string]: any }, style: Enum.EasingStyle?)
	local tween =
		TweenService:Create(part, TweenInfo.new(duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	tween:Play()
	tween.Completed:Once(function()
		part:Destroy()
	end)
end

-- A flat ring (a thin cylinder) lying in the plane whose normal is `normal`.
function Particles.ringCFrame(position: Vector3, normal: Vector3): CFrame
	-- Cylinders run along their X axis, so point X along the normal.
	local n = if normal.Magnitude > 1e-3 then normal.Unit else Vector3.yAxis
	local helper = if math.abs(n.Y) > 0.9 then Vector3.xAxis else Vector3.yAxis
	local z = n:Cross(helper).Unit
	local y = z:Cross(n).Unit
	return CFrame.fromMatrix(position, n, y, z)
end

return Particles
