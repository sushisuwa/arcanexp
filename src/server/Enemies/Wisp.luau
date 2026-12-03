--!strict
--[[
	Arcane Wisp (DOC): 30 HP, ranged bolt for 8 damage every 1.2 s, floats,
	keeps 25 studs away, flees when hit.

	The Wisp has no physics: its root is anchored and moved every frame toward
	the point the brain picked (through Navigator, so it still uses doorways).
	Its bolt is a real server projectile (Combat/Projectiles), so Ward blocks
	it and walls stop it, exactly like a player's Arcane Bolt.
]]

local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Enemy = require(script.Parent.Enemy)

type Enemy = Enemy.Enemy

local Wisp = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function hoverY(enemy: Enemy): number
	return enemy.Home.Y + (enemy.Def.Move.HoverHeight or 0)
end

-- Pulls `desired` (a floor point) back from walls, measured from `from`.
local function clampToRoom(enemy: Enemy, from: Vector3, desired: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = enemy.Context.Exclude()
	local up = Vector3.new(0, 3, 0)
	local offset = flat(desired - from)
	if offset.Magnitude < 0.1 then
		return desired
	end
	local hit = Workspace:Raycast(from + up, offset, params)
	if hit then
		local back = math.max(0, (hit.Position - (from + up)).Magnitude - 3)
		return from + offset.Unit * back
	end
	return desired
end

local function fire(enemy: Enemy, now: number)
	local ranged = enemy.Def.Ranged
	local target = Enemy.target(enemy)
	if not (ranged and target) then
		return
	end
	local root = enemy.Root.Position
	local toward = target.Aim - root
	if toward.Magnitude < 0.5 then
		return
	end
	local origin = root + toward.Unit * 1.6
	enemy.Context.FireProjectile(ranged.Spell, Enemy.source(enemy), origin, (target.Aim - origin).Unit)
	enemy.Data.LastShot = now
	-- Flash the core as it fires.
	local core = enemy.Model:FindFirstChild("Core")
	if core and core:IsA("BasePart") then
		core.Size = Vector3.one * 1.6
		TweenService:Create(core, TweenInfo.new(0.25), { Size = Vector3.one }):Play()
	end
end

function Wisp.setup(enemy: Enemy)
	enemy.Data.Clock = enemy.Rng:NextNumber(0, 10) -- bob phase
	enemy.Data.LastShot = -math.huge
	enemy.Model.Parent = enemy.Folder
end

function Wisp.heartbeat(enemy: Enemy, dt: number)
	local root = enemy.Root
	local position = root.Position
	local y = hoverY(enemy)
	local x, z = position.X, position.Z
	local point: Vector3? = enemy.Data.MovePoint
	if point then
		local delta = Vector3.new(point.X - x, 0, point.Z - z)
		local distance = delta.Magnitude
		if distance > 0.05 then
			local step = math.min(distance, (enemy.Data.MoveSpeed or enemy.Def.Move.WalkSpeed) * dt)
			x += delta.X / distance * step
			z += delta.Z / distance * step
		end
	end
	enemy.Data.Clock += dt
	local bob = math.sin(enemy.Data.Clock * 2.2) * 0.6
	root.CFrame = CFrame.new(x, y + bob, z)
end

function Wisp.act(enemy: Enemy, now: number)
	local state = enemy.Brain.State
	local def = enemy.Def
	local ranged = def.Ranged
	if not ranged then
		return
	end
	local feet = Enemy.feet(enemy)

	if state == "Idle" then
		Enemy.returnHome(enemy, now)
		return
	elseif state == "Alert" then
		Enemy.stop(enemy)
		return
	elseif state == "Flee" then
		-- DOC: flees when hit. Away from whoever hit it, for a moment.
		local from: Vector3? = nil
		local fleeFrom = enemy.Brain.FleeFrom
		if typeof(fleeFrom) == "Instance" and fleeFrom:IsA("Player") then
			local attacker = enemy.Context.TargetOf(fleeFrom)
			from = if attacker then attacker.Feet else nil
		end
		local away = if from then flat(feet - from) else Vector3.zero
		if away.Magnitude < 0.1 then
			local angle = enemy.Rng:NextNumber(0, 2 * math.pi)
			away = Vector3.new(math.cos(angle), 0, math.sin(angle))
		end
		local desired = clampToRoom(enemy, feet, feet + away.Unit * ranged.FleeDistance)
		Enemy.moveTo(enemy, desired, ranged.FleeSpeed, now)
		return
	end

	local target = Enemy.target(enemy)
	if not target then
		Enemy.stop(enemy)
		return
	end
	if not enemy.Data.TargetSensed then
		-- Lost sight: drift to where it last saw them.
		local goal = enemy.LastKnown
		if goal then
			Enemy.moveTo(enemy, goal, def.Move.WalkSpeed, now)
		end
		return
	end

	-- DOC: keeps 25 studs away. Hold position inside the band, otherwise
	-- back off or close in along the line to the target.
	local offset = flat(feet - target.Feet)
	local distance = offset.Magnitude
	local inBand = math.abs(distance - ranged.KeepDistance) <= ranged.DistanceSlack
	if inBand and enemy.Data.TargetLOS then
		Enemy.stop(enemy)
	else
		local direction = if distance > 0.1 then offset.Unit else Vector3.new(1, 0, 0)
		local desired = clampToRoom(enemy, target.Feet, target.Feet + direction * ranged.KeepDistance)
		Enemy.moveTo(enemy, desired, def.Move.WalkSpeed, now)
	end

	if state == "Attack" and now - (enemy.Data.LastShot or -math.huge) >= ranged.Interval then
		fire(enemy, now)
	end
end

function Wisp.died(enemy: Enemy)
	enemy.Data.MovePoint = nil
	-- Pops: the orb swells and fades, the sparkles stop.
	for _, descendant in enemy.Model:GetDescendants() do
		if descendant:IsA("ParticleEmitter") then
			descendant.Enabled = false
		elseif descendant:IsA("PointLight") then
			TweenService:Create(descendant, TweenInfo.new(0.4), { Brightness = 0 }):Play()
		elseif descendant:IsA("BasePart") and descendant.Name ~= "HumanoidRootPart" then
			TweenService:Create(descendant, TweenInfo.new(0.4), { Size = descendant.Size * 2.2, Transparency = 1 }):Play()
		end
	end
end

return Wisp
