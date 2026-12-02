--!strict
-- Milestone 2 "done when": every rule holds for 1,000 seeds.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Harness)
local Shared = ReplicatedStorage.Shared
local Rooms = require(Shared.Config.Rooms)
local RuinGenerator = require(Shared.Ruin.RuinGenerator)
local RuinGrid = require(Shared.Ruin.RuinGrid)
local RuinValidator = require(Shared.Ruin.RuinValidator)

local SEED_COUNT = 1000
local EDGES = { "North", "East", "South", "West" }

local cases: { Harness.Case } = {
	{
		name = `{SEED_COUNT} seeds: every room reachable from every spawn, Waystone rules met`,
		run = function(t)
			local size = Rooms.GridSize
			local total = size * size
			local maxAttempt = 0
			for seed = 1, SEED_COUNT do
				local layout = RuinGenerator.generate(seed, Rooms)
				local label = `seed {seed}`
				maxAttempt = math.max(maxAttempt, layout.attempt)

				-- Independent validator pass (the generator already ran it once).
				local ok, reason = RuinValidator.validate(layout, Rooms)
				t.expect(ok, `{label}: {reason}`)

				-- Explicit reachability: a flood fill from each spawn reaches all 36 rooms.
				t.equal(#layout.spawns, 4, `{label}: spawn count`)
				for _, spawnIndex in layout.spawns do
					local _, count = RuinValidator.floodFill(layout.cells, spawnIndex, size)
					t.equal(count, total, `{label}: rooms reachable from spawn {spawnIndex}`)
				end

				-- One spawn per edge, never a corner.
				for i, spawnIndex in layout.spawns do
					local cell = layout.cells[spawnIndex]
					t.equal(cell.roomType, "Spawn", `{label}: spawn type`)
					t.equal(cell.spawnEdge, EDGES[i], `{label}: spawn edge`)
					t.expect(not RuinGrid.isCorner(cell.x, cell.y, size), `{label}: spawn in a corner`)
				end

				-- Sanctum is the central 2x2.
				t.equal(#layout.sanctum, 4, `{label}: Sanctum size`)
				for _, index in layout.sanctum do
					local cell = layout.cells[index]
					t.expect(cell.x >= 2 and cell.x <= 3 and cell.y >= 2 and cell.y <= 3, `{label}: Sanctum off-centre`)
					t.equal(cell.roomType, "Sanctum", `{label}: Sanctum type`)
				end

				-- Waystones: 3, >= 2 rooms from spawns and each other, >= 1 in the middle ring.
				t.equal(#layout.waystones, 3, `{label}: Waystone count`)
				local middle = 0
				for i, index in layout.waystones do
					local cell = layout.cells[index]
					t.equal(cell.roomType, "Waystone", `{label}: Waystone type`)
					if cell.ring == "Middle" then
						middle += 1
					end
					for _, spawnIndex in layout.spawns do
						t.expect(RuinGrid.distance(index, spawnIndex, size) >= 2, `{label}: Waystone next to a spawn`)
					end
					for j, other in layout.waystones do
						if i ~= j then
							t.expect(RuinGrid.distance(index, other, size) >= 2, `{label}: Waystones adjacent`)
						end
					end
				end
				t.expect(middle >= 1, `{label}: no middle-ring Waystone`)

				if seed % 100 == 0 then
					t.yield()
				end
			end
			print(`    worst case needed {maxAttempt} attempt(s)`)
		end,
	},
	{
		name = "same seed gives the same ruin",
		run = function(t)
			for seed = 1, 50 do
				local a = RuinGenerator.fingerprint(RuinGenerator.generate(seed, Rooms))
				local b = RuinGenerator.fingerprint(RuinGenerator.generate(seed, Rooms))
				t.equal(a, b, `seed {seed} is not deterministic`)
			end
		end,
	},
	{
		name = "different seeds give different ruins",
		run = function(t)
			local seen: { [string]: boolean } = {}
			local distinct = 0
			for seed = 1, 200 do
				local fp = RuinGenerator.fingerprint(RuinGenerator.generate(seed, Rooms))
				if not seen[fp] then
					seen[fp] = true
					distinct += 1
				end
			end
			t.equal(distinct, 200, "distinct layouts out of 200 seeds")
		end,
	},
	{
		name = "zero, negative and huge seeds work",
		run = function(t)
			for _, seed in { 0, -1, -987654321, 2 ^ 31 - 1, 2 ^ 40 + 7 } do
				local layout = RuinGenerator.generate(seed, Rooms)
				local ok, reason = RuinValidator.validate(layout, Rooms)
				t.expect(ok, `seed {seed}: {reason}`)
			end
		end,
	},
	{
		name = "the middle ring is richer and more dangerous than the outer ring",
		run = function(t)
			local sums = { Outer = { value = 0, rooms = 0 }, Middle = { value = 0, rooms = 0 } }
			for seed = 1, 300 do
				local layout = RuinGenerator.generate(seed, Rooms)
				for _, cell in layout.cells do
					if cell.roomType == "Chamber" and (cell.ring == "Outer" or cell.ring == "Middle") then
						local bucket = sums[cell.ring]
						bucket.value += cell.lootSpots + cell.enemySpots
						bucket.rooms += 1
					end
				end
			end
			local outer = sums.Outer.value / sums.Outer.rooms
			local middle = sums.Middle.value / sums.Middle.rooms
			print(string.format("    Chamber loot+enemies: outer %.2f, middle %.2f", outer, middle))
			t.expect(middle > outer, "middle ring should average more loot and enemies")
		end,
	},
	{
		name = "every room type appears across seeds, within MaxPerRuin",
		run = function(t)
			local seenTypes: { [string]: boolean } = {}
			for seed = 1, 200 do
				local layout = RuinGenerator.generate(seed, Rooms)
				local counts: { [string]: number } = {}
				for _, cell in layout.cells do
					seenTypes[cell.roomType] = true
					counts[cell.roomType] = (counts[cell.roomType] or 0) + 1
				end
				for roomType, max in Rooms.MaxPerRuin do
					t.expect((counts[roomType] or 0) <= max, `seed {seed}: too many {roomType} rooms`)
				end
			end
			for _, roomType in { "Spawn", "Corridor", "Chamber", "Library", "Vault", "Waystone", "Sanctum" } do
				t.expect(seenTypes[roomType], `{roomType} never generated`)
			end
		end,
	},
}

return cases
