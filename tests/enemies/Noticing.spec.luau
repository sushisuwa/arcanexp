--!strict
-- Noticing rules (design doc: Enemies + Resonance tiers).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local Shared = ReplicatedStorage.Shared
local Noticing = require(Shared.Enemies.Noticing)
local RelicsConfig = require(Shared.Config.Relics)
local Rooms = require(Shared.Config.Rooms)
local RuinGenerator = require(Shared.Ruin.RuinGenerator)
local RuinGrid = require(Shared.Ruin.RuinGrid)

local function tier(id: string)
	local def = RelicsConfig.tier(id)
	assert(def, id)
	return def
end

local function notices(tierId: string, distance: number, los: boolean, rooms: number?): boolean
	return Noticing.canNotice({ Distance = distance, LineOfSight = los, Tier = tier(tierId), RoomDistance = rooms })
end

local cases: { Harness.Case } = {
	{
		name = "Dim: 30 studs, only with line of sight",
		run = function(t)
			t.equal(notices("Dim", 29, true, 0), true, "29 studs in sight")
			t.equal(notices("Dim", 31, true, 0), false, "31 studs in sight")
			t.equal(notices("Dim", 10, false, 0), false, "10 studs behind a wall, same room")
		end,
	},
	{
		name = "Glowing: 60 studs instead of 30, still needs line of sight",
		run = function(t)
			t.equal(notices("Glowing", 59, true, 1), true, "59 studs in sight")
			t.equal(notices("Glowing", 61, true, 1), false, "61 studs in sight")
			t.equal(notices("Glowing", 20, false, 0), false, "20 studs behind a wall")
		end,
	},
	{
		name = "Blazing: anywhere in your room or the adjacent rooms, through walls",
		run = function(t)
			t.equal(notices("Blazing", 40, false, 0), true, "same room, no sight")
			t.equal(notices("Blazing", 70, false, 1), true, "adjacent room, no sight")
			t.equal(notices("Blazing", 80, false, 2), false, "two rooms away, no sight")
			t.equal(notices("Blazing", 50, true, 2), true, "two rooms away but 50 studs in sight")
			t.equal(notices("Blazing", 50, false, nil), false, "outside the grid falls back to range + sight")
			t.equal(notices("Blazing", 50, true, nil), true, "outside the grid, 50 studs in sight")
		end,
	},
	{
		name = "room distance: grid steps, and the Sanctum's four cells are one room",
		run = function(t)
			local layout = RuinGenerator.generate(12345, Rooms)
			local size = layout.gridSize
			local a = RuinGrid.index(0, 0, size)
			local b = RuinGrid.index(1, 0, size)
			local c = RuinGrid.index(2, 1, size)
			t.equal(Noticing.roomDistance(layout, a, a), 0)
			t.equal(Noticing.roomDistance(layout, a, b), 1)
			t.equal(Noticing.roomDistance(layout, a, c), 3)
			local s = layout.sanctum
			t.equal(#s, 4, "Sanctum cells")
			for _, x in s do
				for _, y in s do
					t.equal(Noticing.roomDistance(layout, x, y), 0, "two Sanctum cells")
				end
			end
			-- A cell touching any Sanctum cell is adjacent to the whole Sanctum.
			local sx, sy = RuinGrid.coords(s[1], size)
			local north = RuinGrid.index(sx, sy - 1, size)
			for _, x in s do
				t.equal(Noticing.roomDistance(layout, north, x), 1, "north of the Sanctum")
			end
		end,
	},
	{
		name = "leash: the spawn room and one room around it",
		run = function(t)
			local layout = RuinGenerator.generate(777, Rooms)
			local size = layout.gridSize
			local home = RuinGrid.index(0, 2, size)
			t.equal(Noticing.withinLeash(layout, home, home, 1), true, "home")
			t.equal(Noticing.withinLeash(layout, home, RuinGrid.index(1, 2, size), 1), true, "east neighbour")
			t.equal(Noticing.withinLeash(layout, home, RuinGrid.index(1, 3, size), 1), false, "diagonal")
			t.equal(Noticing.withinLeash(layout, home, RuinGrid.index(2, 2, size), 1), false, "two east")
		end,
	},
}

return cases
