--!strict
--[[
	SeededRandom: deterministic pseudo-random numbers in pure Luau (mulberry32).

	DEVIATION (small, flagged): the design doc says "Random.new(seed)". This module is
	used instead so one seed gives exactly the same ruin in Studio, on a live server,
	on a client (for a minimap later) and in offline tests, whatever the engine's
	Random implementation does. The API mirrors Random (NextInteger, NextNumber,
	Shuffle), so swapping back is a small change if we ever want to.

	Usage:
		local rng = SeededRandom.new(12345)
		rng:NextInteger(1, 6)
		rng:NextNumber()            -- [0, 1)
		rng:Chance(0.25)
		rng:Shuffle(list)
		rng:WeightedPick({ { value = "A", weight = 3 }, { value = "B", weight = 1 } })
		SeededRandom.derive(seed, salt) -- a new, independent seed from (seed, salt)
]]

local TWO_32 = 4294967296

-- 32-bit integer multiply (like JS Math.imul) without losing precision in doubles.
local function imul(a: number, b: number): number
	local aHi = a // 65536
	local aLo = a % 65536
	local bHi = b // 65536
	local bLo = b % 65536
	local cross = (aHi * bLo + aLo * bHi) % 65536
	return (aLo * bLo + cross * 65536) % TWO_32
end

local function toUInt32(n: number): number
	return math.floor(n) % TWO_32
end

local SeededRandom = {}
SeededRandom.__index = SeededRandom

type SeededRandomData = {
	Seed: number,
	_state: number,
}

export type SeededRandom = typeof(setmetatable({} :: SeededRandomData, SeededRandom))

export type WeightedEntry<T> = { value: T, weight: number }

function SeededRandom.new(seed: number): SeededRandom
	assert(type(seed) == "number" and seed == seed, "SeededRandom.new expects a number seed")
	local self: SeededRandomData = {
		Seed = seed,
		_state = toUInt32(seed),
	}
	return setmetatable(self, SeededRandom)
end

-- Mixes (seed, salt) into a new seed (murmur3 finalizer). Use it to give each
-- system its own stream, so e.g. the collapse order doesn't change when the
-- generator needs another attempt.
function SeededRandom.derive(seed: number, salt: number): number
	local h = (toUInt32(seed) + imul(toUInt32(salt), 0x9E3779B9)) % TWO_32
	h = bit32.bxor(h, bit32.rshift(h, 16))
	h = imul(h, 0x85EBCA6B)
	h = bit32.bxor(h, bit32.rshift(h, 13))
	h = imul(h, 0xC2B2AE35)
	h = bit32.bxor(h, bit32.rshift(h, 16))
	return h
end

-- Next raw 32-bit value in [0, 2^32).
function SeededRandom.NextUInt32(self: SeededRandom): number
	local s = (self._state + 0x6D2B79F5) % TWO_32
	self._state = s
	local t = imul(bit32.bxor(s, bit32.rshift(s, 15)), bit32.bor(s, 1))
	t = bit32.bxor(t, (t + imul(bit32.bxor(t, bit32.rshift(t, 7)), bit32.bor(t, 61))) % TWO_32)
	return bit32.bxor(t, bit32.rshift(t, 14))
end

-- Float in [min, max). Defaults to [0, 1).
function SeededRandom.NextNumber(self: SeededRandom, min: number?, max: number?): number
	local u = self:NextUInt32() / TWO_32
	local lo = min or 0
	local hi = max or 1
	return lo + u * (hi - lo)
end

-- Integer in [min, max], inclusive at both ends.
function SeededRandom.NextInteger(self: SeededRandom, min: number, max: number): number
	assert(max >= min, "NextInteger: max must be >= min")
	local u = self:NextUInt32() / TWO_32
	return min + math.floor(u * (max - min + 1))
end

-- True with probability p. Always consumes one value, so streams stay aligned.
function SeededRandom.Chance(self: SeededRandom, p: number): boolean
	return self:NextNumber() < p
end

-- In-place Fisher-Yates shuffle.
function SeededRandom.Shuffle<T>(self: SeededRandom, list: { T }): ()
	for i = #list, 2, -1 do
		local j = self:NextInteger(1, i)
		list[i], list[j] = list[j], list[i]
	end
end

function SeededRandom.Pick<T>(self: SeededRandom, list: { T }): T
	assert(#list > 0, "Pick: list is empty")
	return list[self:NextInteger(1, #list)]
end

-- Picks a value by weight. Takes an ordered array (never a dictionary) so the
-- result can't depend on table iteration order. Returns nil if all weights are 0.
function SeededRandom.WeightedPick<T>(self: SeededRandom, entries: { WeightedEntry<T> }): T?
	local total = 0
	for _, entry in entries do
		total += math.max(0, entry.weight)
	end
	if total <= 0 then
		return nil
	end
	local roll = self:NextNumber() * total
	for _, entry in entries do
		local w = math.max(0, entry.weight)
		if roll < w then
			return entry.value
		end
		roll -= w
	end
	-- Floating point edge: fall back to the last positive entry.
	for i = #entries, 1, -1 do
		if entries[i].weight > 0 then
			return entries[i].value
		end
	end
	return nil
end

return SeededRandom
