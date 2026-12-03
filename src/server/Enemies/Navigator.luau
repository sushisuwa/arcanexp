--!strict
--[[
	Navigator: gets an enemy from where it is to a goal with PathfindingService
	(DOC: "They path with PathfindingService inside the current room and its
	neighbours").

	Each call to Navigator.nextPoint returns the point the enemy should head for
	right now. It walks straight when nothing is in the way, recomputes the path
	when the goal moves, and cuts the path at the first waypoint outside the
	rooms the enemy may enter (`allowed`), so it never leaves its leash.
]]

local PathfindingService = game:GetService("PathfindingService")
local Workspace = game:GetService("Workspace")

local EnemyTypes = require(game:GetService("ReplicatedStorage").Shared.EnemyTypes)

type MoveDef = EnemyTypes.MoveDef

export type Navigator = {
	Move: MoveDef,
	Path: Path,
	Waypoints: { Vector3 },
	Index: number,
	Goal: Vector3?,
	ComputedAt: number,
	Allowed: (Vector3) -> boolean,
	Params: RaycastParams,
}

local Navigator = {}

local REACHED = 2.5 -- studs (flat) that count as reaching a waypoint
local DIRECT_MAX = 40 -- only walk straight to goals closer than this

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function Navigator.new(move: MoveDef, allowed: (Vector3) -> boolean, exclude: { Instance }): Navigator
	local path = PathfindingService:CreatePath({
		AgentRadius = move.AgentRadius,
		AgentHeight = move.AgentHeight,
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = 4,
	})
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	return {
		Move = move,
		Path = path,
		Waypoints = {},
		Index = 1,
		Goal = nil,
		ComputedAt = -math.huge,
		Allowed = allowed,
		Params = params,
	}
end

function Navigator.setExclude(nav: Navigator, exclude: { Instance })
	nav.Params.FilterDescendantsInstances = exclude
end

-- Is the straight line from `from` to `to` (floor-level points) clear for a body
-- of AgentRadius? Checked just above the floor and at chest height so crates and
-- low walls count.
function Navigator.clearLine(nav: Navigator, from: Vector3, to: Vector3): boolean
	local offset = flat(to - from)
	if offset.Magnitude < 0.5 then
		return true
	end
	local radius = math.max(0.5, nav.Move.AgentRadius - 0.5)
	for _, height in { radius + 0.4, 3.5 } do
		local start = Vector3.new(from.X, from.Y + height, from.Z)
		if Workspace:Spherecast(start, radius, offset, nav.Params) then
			return false
		end
	end
	return true
end

local function compute(nav: Navigator, from: Vector3, goal: Vector3, now: number)
	nav.Goal = goal
	nav.ComputedAt = now
	nav.Waypoints = {}
	nav.Index = 1
	local ok = pcall(function()
		nav.Path:ComputeAsync(from, goal)
	end)
	if not ok or nav.Path.Status ~= Enum.PathStatus.Success then
		return
	end
	for i, waypoint in nav.Path:GetWaypoints() do
		if i == 1 then
			continue -- the start point
		end
		if not nav.Allowed(waypoint.Position) then
			break -- the leash: stop at the edge of the allowed rooms
		end
		table.insert(nav.Waypoints, waypoint.Position)
	end
end

-- Where to head now on the way to `goal`. All points are floor level (feet).
-- Nil = stay put.
-- May yield while a path is computed.
function Navigator.nextPoint(nav: Navigator, from: Vector3, goal: Vector3, now: number): Vector3?
	if not nav.Allowed(goal) then
		-- The goal is outside the leash: go as far as the path allows.
		local last = nav.Waypoints[#nav.Waypoints]
		if nav.Goal == nil or (flat(goal - nav.Goal)).Magnitude > nav.Move.RepathDistance or now - nav.ComputedAt > nav.Move.RepathInterval * 2 then
			compute(nav, from, goal, now)
			last = nav.Waypoints[#nav.Waypoints]
		end
		if not last then
			return nil
		end
	elseif flat(goal - from).Magnitude <= DIRECT_MAX and Navigator.clearLine(nav, from, goal) then
		nav.Waypoints = {}
		nav.Goal = nil
		return goal
	else
		local moved = nav.Goal == nil or flat(goal - nav.Goal).Magnitude > nav.Move.RepathDistance
		local stale = now - nav.ComputedAt > nav.Move.RepathInterval
		if (moved and now - nav.ComputedAt > 0.25) or (stale and nav.Goal ~= nil and flat(goal - nav.Goal).Magnitude > 1) or (#nav.Waypoints == 0 and now - nav.ComputedAt > 0.5) then
			compute(nav, from, goal, now)
		end
	end

	while nav.Index <= #nav.Waypoints and flat(nav.Waypoints[nav.Index] - from).Magnitude < REACHED do
		nav.Index += 1
	end
	local point = nav.Waypoints[nav.Index]
	if point then
		return point
	end
	-- Path finished or failed: walk straight if that's allowed and clear enough.
	if nav.Allowed(goal) and flat(goal - from).Magnitude > REACHED then
		return goal
	end
	return nil
end

function Navigator.reset(nav: Navigator)
	nav.Waypoints = {}
	nav.Index = 1
	nav.Goal = nil
	nav.ComputedAt = -math.huge
end

return Navigator
