--!strict
-- Pure grid math shared by the generator, the validator, the server and the client.
--
-- Cells are numbered y * size + x + 1 (row-major, 1-based). Row 0 is the north edge.
-- In the world the grid is centred on the ruin origin: north is -Z, east is +X.

local RuinTypes = require(script.Parent.Parent.RuinTypes)

type Ring = RuinTypes.Ring
type Wing = RuinTypes.Wing

local RuinGrid = {}

RuinGrid.N = 1
RuinGrid.E = 2
RuinGrid.S = 3
RuinGrid.W = 4
RuinGrid.DX = { 0, 1, 0, -1 }
RuinGrid.DY = { -1, 0, 1, 0 }
RuinGrid.DIRECTION_NAMES = { "N", "E", "S", "W" }

local WINGS: { Wing } = { "North", "East", "South", "West" }
RuinGrid.WINGS = WINGS

function RuinGrid.index(x: number, y: number, size: number): number
	return y * size + x + 1
end

function RuinGrid.coords(index: number, size: number): (number, number)
	local i = index - 1
	return i % size, i // size
end

function RuinGrid.inBounds(x: number, y: number, size: number): boolean
	return x >= 0 and y >= 0 and x < size and y < size
end

function RuinGrid.opposite(dir: number): number
	return ((dir + 1) % 4) + 1
end

function RuinGrid.neighborIndex(index: number, dir: number, size: number): number?
	local x, y = RuinGrid.coords(index, size)
	local nx, ny = x + RuinGrid.DX[dir], y + RuinGrid.DY[dir]
	if RuinGrid.inBounds(nx, ny, size) then
		return RuinGrid.index(nx, ny, size)
	end
	return nil
end

-- 0 for the outer ring, 1 for the next ring in, and so on.
function RuinGrid.ringDepth(x: number, y: number, size: number): number
	return math.min(x, y, size - 1 - x, size - 1 - y)
end

-- For a 6x6 grid: depth 0 = Outer (20 cells), depth 1 = Middle (12), depth 2 = Sanctum (central 2x2).
function RuinGrid.ringOf(x: number, y: number, size: number): Ring
	local depth = RuinGrid.ringDepth(x, y, size)
	if depth == 0 then
		return "Outer"
	elseif depth >= size // 2 - 1 then
		return "Sanctum"
	end
	return "Middle"
end

function RuinGrid.isCorner(x: number, y: number, size: number): boolean
	return (x == 0 or x == size - 1) and (y == 0 or y == size - 1)
end

--[[
	Splits the outer ring into 4 equal wings as a pinwheel, so each wing gets one
	corner (GUESS: the design doc doesn't say who owns the corners):

		N N N N N E
		W . . . . E
		W . . . . E
		W . . . . E
		W . . . . E
		W S S S S S
]]
function RuinGrid.wingOf(x: number, y: number, size: number): Wing?
	if RuinGrid.ringDepth(x, y, size) ~= 0 then
		return nil
	end
	if y == 0 and x < size - 1 then
		return "North"
	elseif x == size - 1 and y < size - 1 then
		return "East"
	elseif y == size - 1 and x > 0 then
		return "South"
	end
	return "West"
end

-- Grid (Manhattan) distance between two cells, in rooms.
function RuinGrid.distance(a: number, b: number, size: number): number
	local ax, ay = RuinGrid.coords(a, size)
	local bx, by = RuinGrid.coords(b, size)
	return math.abs(ax - bx) + math.abs(ay - by)
end

-- Offset of a cell's centre from the grid centre, in studs: (east, south).
function RuinGrid.cellCenterOffset(x: number, y: number, size: number, cellSize: number): (number, number)
	local half = (size - 1) / 2
	return (x - half) * cellSize, (y - half) * cellSize
end

-- Which cell a point is over, given its offset from the grid centre in studs. Nil if outside.
function RuinGrid.cellIndexAtOffset(dx: number, dz: number, size: number, cellSize: number): number?
	local extent = size * cellSize / 2
	local x = math.floor((dx + extent) / cellSize)
	local y = math.floor((dz + extent) / cellSize)
	if RuinGrid.inBounds(x, y, size) then
		return RuinGrid.index(x, y, size)
	end
	return nil
end

return RuinGrid
