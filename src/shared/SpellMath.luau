--!strict
-- Pure spell geometry shared by server (authoritative) and client (cosmetic
-- prediction), so both agree on where a spell starts and how a projectile moves.

local SpellMath = {}

local GRAVITY_DIRECTION = Vector3.new(0, -1, 0)

-- Where a spell leaves the caster: an offset from the root part, on the right
-- shoulder side to line up with the over-the-shoulder camera.
function SpellMath.castOrigin(rootCFrame: CFrame, castOffset: Vector3): Vector3
	return rootCFrame:PointToWorldSpace(castOffset)
end

-- Unit direction from the cast origin to the aim point. If the aim point is
-- behind or almost on top of the origin (e.g. the crosshair is on a wall the
-- caster is hugging), fire straight ahead instead of backwards.
function SpellMath.aimDirection(origin: Vector3, aimPoint: Vector3, facing: Vector3): Vector3
	local offset = aimPoint - origin
	local flatFacing = Vector3.new(facing.X, 0, facing.Z)
	if flatFacing.Magnitude < 1e-3 then
		flatFacing = Vector3.new(0, 0, -1)
	end
	flatFacing = flatFacing.Unit
	if offset.Magnitude < 1 or offset.Unit:Dot(flatFacing) <= 0 then
		return flatFacing
	end
	return offset.Unit
end

-- Projectile position after `t` seconds of flight (constant gravity).
function SpellMath.projectilePosition(origin: Vector3, velocity: Vector3, gravity: number, t: number): Vector3
	return origin + velocity * t + GRAVITY_DIRECTION * (0.5 * gravity * t * t)
end

function SpellMath.projectileVelocity(velocity: Vector3, gravity: number, t: number): Vector3
	return velocity + GRAVITY_DIRECTION * (gravity * t)
end

-- Pulls an aim point inside maxDistance of `from`. Used to sanitise client input.
function SpellMath.clampAimPoint(from: Vector3, aimPoint: Vector3, maxDistance: number): Vector3
	local offset = aimPoint - from
	local distance = offset.Magnitude
	if distance <= maxDistance then
		return aimPoint
	end
	return from + offset.Unit * maxDistance
end

-- True when every component is a real, finite number (rejects NaN and inf
-- that an exploiter could send in a Vector3).
function SpellMath.isFiniteVector(v: Vector3): boolean
	for _, n in { v.X, v.Y, v.Z } do
		if n ~= n or n == math.huge or n == -math.huge then
			return false
		end
	end
	return true
end

return SpellMath
