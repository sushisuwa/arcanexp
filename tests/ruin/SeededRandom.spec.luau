--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Harness)
local SeededRandom = require(ReplicatedStorage.Shared.SeededRandom)

local cases: { Harness.Case } = {
	{
		name = "matches reference mulberry32 output",
		run = function(t)
			-- Reference values from a separate mulberry32 implementation.
			local expected = {
				[1] = { 2693262067, 11749833, 2265367787, 4213581821, 4159151403 },
				[12345] = { 4207900869, 1317490944, 2079646450, 3513001552, 2187978186 },
			}
			for seed, values in expected do
				local rng = SeededRandom.new(seed)
				for i, value in values do
					t.equal(rng:NextUInt32(), value, `seed {seed} value {i}`)
				end
			end
		end,
	},
	{
		name = "NextInteger stays in range and hits both ends",
		run = function(t)
			local rng = SeededRandom.new(99)
			local sawMin, sawMax = false, false
			for _ = 1, 5000 do
				local n = rng:NextInteger(3, 7)
				t.expect(n >= 3 and n <= 7 and n == math.floor(n), `out of range: {n}`)
				sawMin = sawMin or n == 3
				sawMax = sawMax or n == 7
			end
			t.expect(sawMin and sawMax, "never hit an end of the range")
		end,
	},
	{
		name = "NextNumber is in [0, 1)",
		run = function(t)
			local rng = SeededRandom.new(5)
			for _ = 1, 5000 do
				local n = rng:NextNumber()
				t.expect(n >= 0 and n < 1, `out of range: {n}`)
			end
		end,
	},
	{
		name = "Shuffle keeps every element",
		run = function(t)
			local rng = SeededRandom.new(11)
			local list = { 1, 2, 3, 4, 5, 6, 7, 8 }
			rng:Shuffle(list)
			table.sort(list)
			for i = 1, 8 do
				t.equal(list[i], i, "element lost")
			end
		end,
	},
	{
		name = "WeightedPick never picks a zero weight",
		run = function(t)
			local rng = SeededRandom.new(3)
			local entries = { { value = "a", weight = 0 }, { value = "b", weight = 1 }, { value = "c", weight = 3 } }
			local counts: { [string]: number } = { a = 0, b = 0, c = 0 }
			for _ = 1, 4000 do
				local v = rng:WeightedPick(entries) :: string
				counts[v] += 1
			end
			t.equal(counts.a, 0, "zero-weight entry picked")
			t.expect(counts.c > counts.b * 2, "weights not respected")
		end,
	},
	{
		name = "derive gives independent streams",
		run = function(t)
			t.expect(SeededRandom.derive(1, 1) ~= SeededRandom.derive(1, 2), "salt ignored")
			t.expect(SeededRandom.derive(1, 1) ~= SeededRandom.derive(2, 1), "seed ignored")
			t.equal(SeededRandom.derive(123, 4), SeededRandom.derive(123, 4), "not deterministic")
		end,
	},
}

return cases
