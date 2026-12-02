--!strict
-- Blink: teleport up to MaxDistance studs toward the crosshair, stopping short
-- of walls (design doc: "blocked by walls"). The path is a spherecast the width
-- of a body, so you can't blink through gaps narrower than yourself.
-- GUESS: the direction is fully 3D (you can blink up onto ledges); gravity takes
-- over on arrival.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type BlinkDef = Types.BlinkDef

local Blink = {}

local SKIN = 0.1 -- studs kept between the body and whatever blocked it

-- Returns the start and end positions of the root part.
function Blink.cast(character: Model, def: BlinkDef, aimPoint: Vector3): (Vector3, Vector3)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not (root and root:IsA("BasePart") and humanoid) then
		return Vector3.zero, Vector3.zero
	end
	local from = root.Position
	local offset = aimPoint - from
	local distance = math.min(offset.Magnitude, def.MaxDistance)
	if distance < 0.5 then
		return from, from
	end
	local direction = offset.Unit

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }

	local travel = distance
	local hit = workspace:Spherecast(from, def.ClearanceRadius, direction * distance, params)
	if hit then
		travel = math.max(0, hit.Distance - SKIN)
	end
	local destination = from + direction * travel

	-- Don't leave the legs inside the floor when blinking at a downward angle.
	local standHeight = humanoid.HipHeight + root.Size.Y / 2
	local floor = workspace:Raycast(destination, Vector3.new(0, -standHeight, 0), params)
	if floor then
		destination = Vector3.new(destination.X, floor.Position.Y + standHeight, destination.Z)
	end

	character:PivotTo(CFrame.new(destination) * root.CFrame.Rotation)
	root.AssemblyLinearVelocity = Vector3.zero
	return from, destination
end

return Blink
