--!strict
--[[
	RuinGenerator: seed + config -> ruin layout. Pure (no Instances), so it runs the
	same on the server, a client and in unit tests.

	Steps (design doc, "The Ruin"):
	  1. Seeded RNG. Each attempt uses SeededRandom.derive(seed, attempt), so any ruin
	     can be reproduced from its seed alone.
	  2. Sanctum = the central 2x2. One Spawn room per map edge (never a corner).
	     Carve a main path from each spawn inward to the Sanctum.
	  3. Place 3 Waystones (>= 2 rooms from every spawn and each other, at least one
	     in the middle ring so one survives every wing collapse).
	  4. Fill the remaining cells with weighted room types and templates.
	  5. Open extra doorways at random (loops), then connect any closed-off room.
	  6. Roll loot and enemy markers by room type, best-of-N in the middle ring.
	  7. Validate (flood fill from every spawn + all Waystone rules). On failure,
	     regenerate with the next attempt.
]]

local RuinTypes = require(script.Parent.Parent.RuinTypes)
local SeededRandom = require(script.Parent.Parent.SeededRandom)
local RuinGrid = require(script.Parent.RuinGrid)
local RuinValidator = require(script.Parent.RuinValidator)

type Cell = RuinTypes.Cell
type Layout = RuinTypes.Layout
type RoomType = RuinTypes.RoomType
type RoomsConfig = RuinTypes.RoomsConfig
type CountRange = RuinTypes.CountRange
type Wing = RuinTypes.Wing
type Rng = SeededRandom.SeededRandom

local RuinGenerator = {}

local SPAWN_EDGES: { Wing } = { "North", "East", "South", "West" }

local function newCells(size: number): { Cell }
	local cells: { Cell } = {}
	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local cell: Cell = {
				index = RuinGrid.index(x, y, size),
				x = x,
				y = y,
				ring = RuinGrid.ringOf(x, y, size),
				wing = RuinGrid.wingOf(x, y, size),
				roomType = "Chamber",
				templateId = "",
				doors = { false, false, false, false },
				onMainPath = false,
				spawnEdge = nil,
				lootSpots = 0,
				enemySpots = 0,
				hasMimic = false,
			}
			table.insert(cells, cell)
		end
	end
	return cells
end

local function openDoor(cells: { Cell }, index: number, dir: number, size: number)
	local n = RuinGrid.neighborIndex(index, dir, size)
	assert(n, "door leads off the grid")
	cells[index].doors[dir] = true
	cells[n].doors[RuinGrid.opposite(dir)] = true
end

local function edgeCell(wing: Wing, t: number, size: number): (number, number)
	if wing == "North" then
		return t, 0
	elseif wing == "East" then
		return size - 1, t
	elseif wing == "South" then
		return t, size - 1
	end
	return 0, t
end

local function rollBest(rng: Rng, range: CountRange, rolls: number): number
	local best = range.min
	for _ = 1, math.max(1, rolls) do
		best = math.max(best, rng:NextInteger(range.min, range.max))
	end
	return best
end

local function tryGenerate(seed: number, attempt: number, rng: Rng, cfg: RoomsConfig): (Layout?, string?)
	local size = cfg.GridSize
	local cells = newCells(size)
	local assigned: { [number]: boolean } = {}

	local templatesByType: { [string]: { string } } = {}
	for _, template in cfg.Templates do
		local list = templatesByType[template.roomType]
		if not list then
			list = {}
			templatesByType[template.roomType] = list
		end
		table.insert(list, template.id)
	end

	-- Sanctum: the central 2x2, one open room.
	local sanctum: { number } = {}
	for _, cell in cells do
		if cell.ring == "Sanctum" then
			cell.roomType = "Sanctum"
			assigned[cell.index] = true
			table.insert(sanctum, cell.index)
		end
	end
	for _, index in sanctum do
		for dir = 1, 4 do
			local n = RuinGrid.neighborIndex(index, dir, size)
			if n and cells[n].ring == "Sanctum" then
				openDoor(cells, index, dir, size)
			end
		end
	end

	-- Spawns: one per edge, away from corners and from each other.
	local spawns: { number } = {}
	for _, wing in SPAWN_EDGES do
		local options: { number } = {}
		for t = 1, size - 2 do
			table.insert(options, t)
		end
		rng:Shuffle(options)
		local placed = false
		for _, t in options do
			local x, y = edgeCell(wing, t, size)
			local index = RuinGrid.index(x, y, size)
			local farEnough = true
			for _, other in spawns do
				if RuinGrid.distance(index, other, size) < cfg.MinSpawnDistance then
					farEnough = false
					break
				end
			end
			if farEnough then
				local cell = cells[index]
				cell.roomType = "Spawn"
				cell.spawnEdge = wing
				cell.onMainPath = true
				assigned[index] = true
				table.insert(spawns, index)
				placed = true
				break
			end
		end
		if not placed then
			return nil, `could not place the {wing} spawn`
		end
	end

	-- Main paths: from each spawn, step inward (sometimes sideways) until the Sanctum.
	local function distanceToSanctum(index: number): number
		local best = math.huge
		for _, s in sanctum do
			best = math.min(best, RuinGrid.distance(index, s, size))
		end
		return best
	end
	for _, spawnIndex in spawns do
		local current = spawnIndex
		local visited: { [number]: boolean } = { [current] = true }
		local steps = 0
		while cells[current].ring ~= "Sanctum" do
			steps += 1
			if steps > size * size then
				return nil, "main path got stuck"
			end
			local d = distanceToSanctum(current)
			local closer: { number } = {}
			local sideways: { number } = {}
			for dir = 1, 4 do
				local n = RuinGrid.neighborIndex(current, dir, size)
				if n and not visited[n] and cells[n].roomType ~= "Spawn" then
					local nd = distanceToSanctum(n)
					if nd < d then
						table.insert(closer, dir)
					elseif nd == d then
						table.insert(sideways, dir)
					end
				end
			end
			local dir: number
			if #sideways > 0 and rng:Chance(cfg.PathWanderChance) then
				dir = rng:Pick(sideways)
			elseif #closer > 0 then
				dir = rng:Pick(closer)
			elseif #sideways > 0 then
				dir = rng:Pick(sideways)
			else
				return nil, "main path got stuck"
			end
			openDoor(cells, current, dir, size)
			current = RuinGrid.neighborIndex(current, dir, size) :: number
			visited[current] = true
			cells[current].onMainPath = true
		end
	end

	-- Waystones.
	local waystones: { number } = {}
	local perWing: { [string]: number } = {}
	local function canPlaceWaystone(index: number): boolean
		if assigned[index] then
			return false
		end
		for _, s in spawns do
			if RuinGrid.distance(index, s, size) < cfg.MinWaystoneDistance then
				return false
			end
		end
		for _, w in waystones do
			if RuinGrid.distance(index, w, size) < cfg.MinWaystoneDistance then
				return false
			end
		end
		local wing = cells[index].wing
		if wing and (perWing[wing] or 0) >= cfg.MaxWaystonesPerWing then
			return false
		end
		return true
	end
	local function placeWaystone(index: number)
		local cell = cells[index]
		cell.roomType = "Waystone"
		assigned[index] = true
		table.insert(waystones, index)
		if cell.wing then
			perWing[cell.wing] = (perWing[cell.wing] or 0) + 1
		end
	end

	local middleCandidates: { number } = {}
	local allCandidates: { number } = {}
	for _, cell in cells do
		if not assigned[cell.index] then
			table.insert(allCandidates, cell.index)
			if cell.ring == "Middle" then
				table.insert(middleCandidates, cell.index)
			end
		end
	end
	rng:Shuffle(middleCandidates)
	local middlePlaced = 0
	for _, index in middleCandidates do
		if middlePlaced >= cfg.MinMiddleRingWaystones or #waystones >= cfg.WaystoneCount then
			break
		end
		if canPlaceWaystone(index) then
			placeWaystone(index)
			middlePlaced += 1
		end
	end
	rng:Shuffle(allCandidates)
	for _, index in allCandidates do
		if #waystones >= cfg.WaystoneCount then
			break
		end
		if canPlaceWaystone(index) then
			placeWaystone(index)
		end
	end
	if #waystones < cfg.WaystoneCount or middlePlaced < cfg.MinMiddleRingWaystones then
		return nil, "could not place every Waystone"
	end

	-- Fill the rest with weighted room types.
	local typeCount: { [string]: number } = {}
	for _, cell in cells do
		if not assigned[cell.index] then
			local weights: { RuinTypes.WeightedRoomType }? = cfg.TypeWeights[cell.ring]
			if not weights then
				return nil, `no room type weights for the {cell.ring} ring`
			end
			local allowed: { RuinTypes.WeightedRoomType } = {}
			for _, entry in weights do
				local max: number? = cfg.MaxPerRuin[entry.value]
				if max == nil or (typeCount[entry.value] or 0) < max then
					table.insert(allowed, entry)
				end
			end
			local roomType = rng:WeightedPick(allowed)
			if roomType == nil then
				return nil, `no room type available for the {cell.ring} ring`
			end
			cell.roomType = roomType
			typeCount[roomType] = (typeCount[roomType] or 0) + 1
			assigned[cell.index] = true
		end
	end

	-- Templates.
	for _, cell in cells do
		local options = templatesByType[cell.roomType]
		if not options or #options == 0 then
			return nil, `no template for room type {cell.roomType}`
		end
		cell.templateId = rng:Pick(options)
	end

	-- Extra doorways (each wall considered once: east and south sides).
	for _, cell in cells do
		for _, dir in { RuinGrid.E, RuinGrid.S } do
			local n = RuinGrid.neighborIndex(cell.index, dir, size)
			if n and not cell.doors[dir] and rng:Chance(cfg.ExtraDoorChance) then
				openDoor(cells, cell.index, dir, size)
			end
		end
	end

	-- Connect any room the paths and extra doors left closed off.
	while true do
		local reached = RuinValidator.floodFill(cells, spawns[1], size)
		local frontier: { { number } } = {}
		for _, cell in cells do
			if reached[cell.index] then
				for dir = 1, 4 do
					local n = RuinGrid.neighborIndex(cell.index, dir, size)
					if n and not reached[n] then
						table.insert(frontier, { cell.index, dir })
					end
				end
			end
		end
		if #frontier == 0 then
			break
		end
		local pick = rng:Pick(frontier)
		openDoor(cells, pick[1], pick[2], size)
	end

	-- Contents (loot and enemy spawn markers). The Sanctum's go on its anchor cell.
	local anchor = sanctum[1]
	for _, cell in cells do
		if cell.roomType ~= "Sanctum" or cell.index == anchor then
			local contents = cfg.Contents[cell.roomType]
			if contents then
				local rolls = cfg.RingRolls[cell.ring] or 1
				cell.enemySpots = rollBest(rng, contents.enemies, rolls)
				if rng:Chance(contents.lootChance) then
					cell.lootSpots = rollBest(rng, contents.loot, rolls)
				end
				cell.hasMimic = rng:Chance(contents.mimicChance)
			end
		end
	end

	local layout: Layout = {
		seed = seed,
		attempt = attempt,
		gridSize = size,
		cells = cells,
		spawns = spawns,
		waystones = waystones,
		sanctum = sanctum,
	}
	return layout, nil
end

-- Generates a valid layout for this seed. Errors only if every attempt fails.
function RuinGenerator.generate(seed: number, config: RoomsConfig?): Layout
	assert(type(seed) == "number" and seed == math.floor(seed), "RuinGenerator.generate expects an integer seed")
	local cfg: RoomsConfig = config or require(script.Parent.Parent.Config.Rooms)
	assert(cfg.GridSize >= 6 and cfg.GridSize % 2 == 0, "GridSize must be even and at least 6")

	local lastError = "no attempts made"
	for attempt = 1, cfg.MaxAttempts do
		local rng = SeededRandom.new(SeededRandom.derive(seed, attempt))
		local layout, err = tryGenerate(seed, attempt, rng, cfg)
		if layout then
			local ok, reason = RuinValidator.validate(layout, cfg)
			if ok then
				return layout
			end
			lastError = reason or "validation failed"
		else
			lastError = err or "generation failed"
		end
	end
	error(`RuinGenerator: seed {seed} failed after {cfg.MaxAttempts} attempts: {lastError}`)
end

local TYPE_LETTERS: { [string]: string } = {
	Spawn = "P",
	Corridor = "c",
	Chamber = "C",
	Library = "L",
	Vault = "V",
	Waystone = "W",
	Sanctum = "#",
}

-- ASCII map for logs. P spawn, c corridor, C chamber, L library, V vault, W waystone, # Sanctum.
function RuinGenerator.describe(layout: Layout): string
	local size = layout.gridSize
	local lines: { string } = {}
	for y = 0, size - 1 do
		local top = {}
		local mid = {}
		for x = 0, size - 1 do
			local cell = layout.cells[RuinGrid.index(x, y, size)]
			table.insert(top, if cell.doors[RuinGrid.N] then "+   " else "+---")
			table.insert(mid, (if cell.doors[RuinGrid.W] then " " else "|") .. " " .. TYPE_LETTERS[cell.roomType] .. " ")
		end
		table.insert(top, "+")
		table.insert(mid, "|")
		table.insert(lines, table.concat(top))
		table.insert(lines, table.concat(mid))
	end
	table.insert(lines, string.rep("+---", size) .. "+")
	return table.concat(lines, "\n")
end

-- A string that changes if anything about the layout changes. Used for determinism tests.
function RuinGenerator.fingerprint(layout: Layout): string
	local parts: { string } = { tostring(layout.attempt) }
	for _, cell in layout.cells do
		local doors = 0
		for dir = 1, 4 do
			if cell.doors[dir] then
				doors += 2 ^ (dir - 1)
			end
		end
		table.insert(
			parts,
			`{cell.roomType}:{cell.templateId}:{doors}:{cell.lootSpots}:{cell.enemySpots}:{if cell.hasMimic then 1 else 0}`
		)
	end
	return table.concat(parts, "|")
end

return RuinGenerator
