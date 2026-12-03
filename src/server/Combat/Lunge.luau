--!strict
-- Frost Lance's thrust (Kind "Lunge"). Melee, not a projectile: at the cast, a lance
-- of ice reaches Reach studs from the staff along the aim, and every character on
-- that line is hit at once (up to MaxTargets). Walls and other solid parts stop it.
--
-- The caster's forward lunge is movement, so the caster's own client plays it
-- (SpellController); this file only decides the hits.
--
--   Lunge.strike(def, source, origin, direction) -> (tip, { Model })
--     tip: where the lance ended (a wall, or full reach); the models it hit.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Damage = require(script.Parent.Damage)
local Chill = require(script.Parent.Chill)

type LungeDef = Types.LungeDef
type DamageSource = Types.DamageSource

local Lunge = {}

function Lunge.strike(def: LungeDef, source: DamageSource, origin: Vector3, direction: Vector3): (Vector3, { Model })
	local unit = if direction.Magnitude > 1e-3 then direction.Unit else Vector3.new(0, 0, -1)
	local ignore: { Instance } = {}
	if source.AttackerCharacter then
		table.insert(ignore, source.AttackerCharacter)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude

	-- Start the sweep a little behind the staff: a spherecast misses whatever already
	-- overlaps its start, and an enemy pressed up against you must still be hit.
	local back = def.HitRadius + 1
	local start = origin - unit * back
	local length = def.Reach + back

	local hits: { Model } = {}
	local tip = origin + unit * def.Reach
	-- Each pass finds the nearest thing on the line. A character is struck and left
	-- out of the next pass, so the lance carries on through it; anything else stops it.
	for _ = 1, def.MaxTargets + 1 do
		params.FilterDescendantsInstances = ignore
		local result = workspace:Spherecast(start, def.HitRadius, unit * length, params)
		if not result then
			break
		end
		local character = Damage.characterFromPart(result.Instance)
		if not character then
			-- The sphere stops one radius short of the surface; put the tip on it.
			tip = start + unit * math.clamp(result.Distance + def.HitRadius, back, length)
			break
		end
		table.insert(ignore, character)
		if #hits >= def.MaxTargets then
			break
		end
		table.insert(hits, character)
		local dealt = Damage.apply(character, def.Damage, source)
		-- The chill lands only with damage: a Ward that soaks it all, spawn
		-- protection or a PvE raid's truce stop the slow too (GUESS).
		if def.Chill and dealt > 0 then
			Chill.apply(character, def.Chill)
		end
	end
	return tip, hits
end

return Lunge
