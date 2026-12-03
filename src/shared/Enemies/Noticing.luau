--!strict
--[[
	Noticing: who an enemy can see, and where it's allowed to go.
	Pure functions, so the rules can be unit-tested (tests/enemies).

	DOC: "Enemies notice a player within 30 studs with line of sight, or within
	the Resonance range for that player's tier":
	  Dim      30 studs, line of sight
	  Glowing  60 studs, line of sight
	  Blazing  anywhere in the room the player is in, and from adjacent rooms
	           (no line of sight needed), plus 60 studs with line of sight

		Noticing.canNotice(input) -> boolean
		Noticing.roomDistance(layout, cellA, cellB) -> number  (the Sanctum's 4 cells count as one room)
		Noticing.withinLeash(layout, homeCell, cell, leashRooms) -> boolean
]]

local Shared = script.Parent.Parent
local LootTypes = require(Shared.LootTypes)
local RuinTypes = require(Shared.RuinTypes)
local RuinGrid = require(Shared.Ruin.RuinGrid)

type TierDef = LootTypes.TierDef
type Layout = RuinTypes.Layout

export type NoticeInput = {
	Distance: number, -- studs between the enemy and the player
	LineOfSight: boolean,
	Tier: TierDef, -- the player's Resonance tier
	RoomDistance: number?, -- rooms between them; nil when either is outside the ruin grid
}

local Noticing = {}

function Noticing.canNotice(input: NoticeInput): boolean
	local radius = input.Tier.NoticeRoomRadius
	if radius ~= nil and input.RoomDistance ~= nil and input.RoomDistance <= radius then
		return true -- Blazing: the room rule ignores walls
	end
	return input.LineOfSight and input.Distance <= input.Tier.NoticeRange
end

-- Farthest distance at which `canNotice` can pass on range alone, so the server
-- can skip line-of-sight raycasts for players that are too far anyway.
function Noticing.maxLineOfSightRange(tiers: { TierDef }): number
	local best = 0
	for _, tier in tiers do
		best = math.max(best, tier.NoticeRange)
	end
	return best
end

local function roomCells(layout: Layout, index: number): { number }
	local cell = layout.cells[index]
	if cell and cell.ring == "Sanctum" then
		return layout.sanctum
	end
	return { index }
end

-- Rooms between two cells (grid steps). Two cells of the Sanctum are the same room.
function Noticing.roomDistance(layout: Layout, a: number, b: number): number
	local best = math.huge
	for _, ca in roomCells(layout, a) do
		for _, cb in roomCells(layout, b) do
			best = math.min(best, RuinGrid.distance(ca, cb, layout.gridSize))
		end
	end
	return best
end

-- DOC: enemies "never leave the room they spawned in by more than one cell".
function Noticing.withinLeash(layout: Layout, home: number, cell: number, leashRooms: number): boolean
	return Noticing.roomDistance(layout, home, cell) <= leashRooms
end

return Noticing
