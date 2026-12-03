--!strict
-- Raid timing (the Unraveling) and ruin placement. Values the design doc doesn't give are marked GUESS.

local RuinTypes = require(script.Parent.Parent.RuinTypes)

local Raid: RuinTypes.RaidConfig = {
	-- The Unraveling (design doc). Times are seconds from raid start.
	Duration = 12 * 60, -- 12:00, everything left collapses
	FirstWingCollapse = 4 * 60 + 30, -- 4:30
	WingCollapseInterval = 90, -- then 6:00, 7:30, 9:00
	WarningLead = 30, -- cracks, rumble and red tint 30 s before each collapse
	FinalPortalTime = 10 * 60, -- 10:00, the final portal opens in the Sanctum

	RuinOrigin = { 0, -200, 0 }, -- GUESS: "far below the Tower"; the grid's centre at floor level
	CollapseKillCheckInterval = 0.25, -- seconds between "is anyone standing in a collapsed room" checks
	DebrisLifetime = 8, -- seconds collapsed rooms keep falling before they're removed
	WarningTint = { 200, 40, 40 },
	WarningTintAlpha = 0.45, -- how far walls and floors are tinted toward WarningTint
	CracksPerRoom = 4,
	RumbleIntensity = 0.006, -- radians of camera shake while you stand in a warned area

	-- Studio testing only (ignored on live servers).
	-- MatchService runs the real round loop now. Turn this on (and MatchService off) only to
	-- test the ruin alone: build a ruin, teleport players in and start the timer on Play.
	DebugAutoStartInStudio = false,
	DebugTimeScale = 1, -- raids started in Studio run this fast, e.g. 20 = a 12-minute raid in 36 seconds
	DebugLoop = true, -- build a fresh ruin after the last one collapses
	DebugLoopDelay = 10,
}

return Raid
