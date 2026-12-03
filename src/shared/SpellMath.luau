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

-- Frost Lance's chill. A chill is a speed multiplier until a time. A new chill on an
-- already chilled target keeps the stronger slow and the later end; it never stacks
-- into a bigger slow.
export type Chill = { Mult: number, Until: number }

function SpellMath.addChill(current: Chill?, mult: number, duration: number, now: number): Chill
	local mult01 = math.clamp(mult, 0, 1)
	if current and current.Until > now then
		return { Mult = math.min(current.Mult, mult01), Until = math.max(current.Until, now + duration) }
	end
	return { Mult = mult01, Until = now + duration }
end

-- The speed multiplier a chill gives at `now` (1 once it has worn off).
function SpellMath.chillFactor(chill: Chill?, now: number): number
	if chill and chill.Until > now then
		return chill.Mult
	end
	return 1
end

return SpellMath
