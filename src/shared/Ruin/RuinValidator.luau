--!strict
-- Checks a generated layout against every rule in the design doc. Used by the
-- generator (regenerate on failure) and by the unit tests.

local RuinTypes = require(script.Parent.Parent.RuinTypes)
local RuinGrid = require(script.Parent.RuinGrid)

type Cell = RuinTypes.Cell
type Layout = RuinTypes.Layout
type RoomsConfig = RuinTypes.RoomsConfig

local RuinValidator = {}

-- Flood fill through open doorways. Returns the set of reached cell indices and its size.
function RuinValidator.floodFill(cells: { Cell }, start: number, size: number): ({ [number]: boolean }, number)
	local reached: { [number]: boolean } = { [start] = true }
	local count = 1
	local stack = { start }
	while #stack > 0 do
		local index = table.remove(stack) :: number
		local cell = cells[index]
		for dir = 1, 4 do
			if cell.doors[dir] then
				local n = RuinGrid.neighborIndex(index, dir, size)
				if n and not reached[n] then
					reached[n] = true
					count += 1
					table.insert(stack, n)
				end
			end
		end
	end
	return reached, count
end

local EXPECTED_SPAWN_EDGES = { "North", "East", "South", "West" }

-- Returns true, or false and the first broken rule.
function RuinValidator.validate(layout: Layout, cfg: RoomsConfig): (boolean, string?)
	local size = layout.gridSize
	local cells = layout.cells
	if size ~= cfg.GridSize then
		return false, "grid size does not match config"
	end
	if #cells ~= size * size then
		return false, `expected {size * size} cells, got {#cells}`
	end

	local templateType: { [string]: string } = {}
	for _, template in cfg.Templates do
		templateType[template.id] = template.roomType
	end

	local typeCount: { [string]: number } = {}
	for index, cell in cells do
		if cell.index ~= index then
			return false, `cell {index} has index {cell.index}`
		end
		local x, y = RuinGrid.coords(index, size)
		if cell.x ~= x or cell.y ~= y then
			return false, `cell {index} has wrong coordinates`
		end
		if cell.ring ~= RuinGrid.ringOf(x, y, size) then
			return false, `cell {index} has wrong ring`
		end
		if cell.wing ~= RuinGrid.wingOf(x, y, size) then
			return false, `cell {index} has wrong wing`
		end
		if templateType[cell.templateId] ~= cell.roomType then
			return false, `cell {index} ({cell.roomType}) uses template '{cell.templateId}'`
		end
		typeCount[cell.roomType] = (typeCount[cell.roomType] or 0) + 1

		-- Doors must be symmetric and stay on the grid.
		for dir = 1, 4 do
			local n = RuinGrid.neighborIndex(index, dir, size)
			if cell.doors[dir] then
				if not n then
					return false, `cell {index} has a door off the grid`
				end
				if not cells[n].doors[RuinGrid.opposite(dir)] then
					return false, `door between {index} and {n} is one-sided`
				end
			end
		end
	end

	-- Sanctum: exactly the central cells, all open to each other.
	local sanctumSet: { [number]: boolean } = {}
	for _, index in layout.sanctum do
		sanctumSet[index] = true
	end
	for _, cell in cells do
		local isSanctum = cell.ring == "Sanctum"
		if isSanctum ~= (cell.roomType == "Sanctum") or isSanctum ~= (sanctumSet[cell.index] == true) then
			return false, `cell {cell.index} disagrees about being the Sanctum`
		end
		if isSanctum then
			for dir = 1, 4 do
				local n = RuinGrid.neighborIndex(cell.index, dir, size)
				if n and cells[n].ring == "Sanctum" and not cell.doors[dir] then
					return false, "Sanctum cells must be one open room"
				end
			end
		end
	end
	if #layout.sanctum ~= 4 then
		return false, `Sanctum should be 2x2, has {#layout.sanctum} cells`
	end

	-- Spawns: one per map edge, never a corner.
	if #layout.spawns ~= #EXPECTED_SPAWN_EDGES or (typeCount.Spawn or 0) ~= #EXPECTED_SPAWN_EDGES then
		return false, "expected exactly 4 spawn rooms"
	end
	for i, index in layout.spawns do
		local cell = cells[index]
		if cell.roomType ~= "Spawn" or cell.ring ~= "Outer" or RuinGrid.isCorner(cell.x, cell.y, size) then
			return false, `spawn {i} is not an outer, non-corner Spawn room`
		end
		if cell.spawnEdge ~= EXPECTED_SPAWN_EDGES[i] or cell.wing ~= EXPECTED_SPAWN_EDGES[i] then
			return false, `spawn {i} is not on the {EXPECTED_SPAWN_EDGES[i]} edge`
		end
	end

	-- Reachability: every room from every spawn.
	for _, spawnIndex in layout.spawns do
		local _, count = RuinValidator.floodFill(cells, spawnIndex, size)
		if count ~= #cells then
			return false, `only {count}/{#cells} rooms reachable from spawn {spawnIndex}`
		end
	end

	-- Waystones.
	if #layout.waystones ~= cfg.WaystoneCount or (typeCount.Waystone or 0) ~= cfg.WaystoneCount then
		return false, `expected {cfg.WaystoneCount} Waystones`
	end
	local middleCount = 0
	local perWing: { [string]: number } = {}
	for i, index in layout.waystones do
		local cell = cells[index]
		if cell.roomType ~= "Waystone" then
			return false, `waystone {i} is a {cell.roomType} room`
		end
		if cell.ring == "Middle" then
			middleCount += 1
		end
		if cell.wing then
			perWing[cell.wing] = (perWing[cell.wing] or 0) + 1
			if perWing[cell.wing] > cfg.MaxWaystonesPerWing then
				return false, `too many Waystones in the {cell.wing} wing`
			end
		end
		for _, spawnIndex in layout.spawns do
			if RuinGrid.distance(index, spawnIndex, size) < cfg.MinWaystoneDistance then
				return false, `waystone {index} is too close to spawn {spawnIndex}`
			end
		end
		for j, other in layout.waystones do
			if j ~= i and RuinGrid.distance(index, other, size) < cfg.MinWaystoneDistance then
				return false, `waystones {index} and {other} are too close`
			end
		end
	end
	if middleCount < cfg.MinMiddleRingWaystones then
		return false, "no Waystone in the middle ring"
	end

	return true, nil
end

return RuinValidator
