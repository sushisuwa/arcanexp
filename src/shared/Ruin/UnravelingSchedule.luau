--!strict
--[[
	The Unraveling as pure data: seed + raid config -> timed events. The server runs
	it (Server/Ruin/Unraveling), the client rebuilds the same schedule from the seed
	for the HUD, and tests check it without running the game.

	Design doc: 12-minute raid. The outer ring's 4 wings collapse in random order at
	4:30, 6:00, 7:30 and 9:00, each after a 30-second warning. The final portal opens
	in the Sanctum at 10:00. At 12:00 the rest collapses.
	GUESS: the final 12:00 collapse also gets a 30-second warning (RuinWarning).
]]

local RuinTypes = require(script.Parent.Parent.RuinTypes)
local SeededRandom = require(script.Parent.Parent.SeededRandom)
local RuinGrid = require(script.Parent.RuinGrid)

type Schedule = RuinTypes.UnravelingSchedule
type Event = RuinTypes.UnravelingEvent
type RaidConfig = RuinTypes.RaidConfig
type Wing = RuinTypes.Wing
type WingState = RuinTypes.WingState

-- Separate random stream from the generator, so regeneration attempts don't change the order.
local UNRAVEL_SALT = 0x0C011A95

local KIND_ORDER: { [string]: number } = {
	WingWarning = 1,
	WingCollapse = 2,
	FinalPortalOpen = 3,
	RuinWarning = 4,
	RuinCollapse = 5,
}

local UnravelingSchedule = {}

function UnravelingSchedule.build(seed: number, raid: RaidConfig?): Schedule
	local cfg: RaidConfig = raid or require(script.Parent.Parent.Config.Raid)
	local rng = SeededRandom.new(SeededRandom.derive(seed, UNRAVEL_SALT))

	local order: { Wing } = table.clone(RuinGrid.WINGS)
	rng:Shuffle(order)

	local events: { Event } = {}
	for i, wing in order do
		local collapseAt = cfg.FirstWingCollapse + (i - 1) * cfg.WingCollapseInterval
		table.insert(events, { time = collapseAt - cfg.WarningLead, kind = "WingWarning", wing = wing })
		table.insert(events, { time = collapseAt, kind = "WingCollapse", wing = wing })
	end
	table.insert(events, { time = cfg.FinalPortalTime, kind = "FinalPortalOpen" })
	table.insert(events, { time = cfg.Duration - cfg.WarningLead, kind = "RuinWarning" })
	table.insert(events, { time = cfg.Duration, kind = "RuinCollapse" })

	table.sort(events, function(a: Event, b: Event): boolean
		if a.time ~= b.time then
			return a.time < b.time
		end
		return KIND_ORDER[a.kind] < KIND_ORDER[b.kind]
	end)

	return {
		seed = seed,
		duration = cfg.Duration,
		wingOrder = order,
		events = events,
	}
end

-- State of every wing, the inner ruin and the final portal at raid time t (seconds).
function UnravelingSchedule.stateAt(schedule: Schedule, t: number): RuinTypes.UnravelingState
	local wings: { [string]: WingState } = { North = "Stable", East = "Stable", South = "Stable", West = "Stable" }
	local ruin: WingState = "Stable"
	local portal = false
	for _, event in schedule.events do
		if event.time > t then
			break
		end
		if event.kind == "WingWarning" and event.wing then
			wings[event.wing] = "Warning"
		elseif event.kind == "WingCollapse" and event.wing then
			wings[event.wing] = "Collapsed"
		elseif event.kind == "FinalPortalOpen" then
			portal = true
		elseif event.kind == "RuinWarning" then
			ruin = "Warning"
		elseif event.kind == "RuinCollapse" then
			ruin = "Collapsed"
		end
	end
	return { wings = wings, ruin = ruin, finalPortalOpen = portal }
end

-- The first event strictly after t, if any. Pass a filter to skip kinds.
function UnravelingSchedule.nextEvent(schedule: Schedule, t: number, filter: ((Event) -> boolean)?): Event?
	for _, event in schedule.events do
		if event.time > t and (filter == nil or filter(event)) then
			return event
		end
	end
	return nil
end

function UnravelingSchedule.describe(event: Event): string
	if event.kind == "WingWarning" then
		return `{event.wing} wing is unravelling`
	elseif event.kind == "WingCollapse" then
		return `{event.wing} wing collapses`
	elseif event.kind == "FinalPortalOpen" then
		return "Final portal opens in the Sanctum"
	elseif event.kind == "RuinWarning" then
		return "The whole ruin is unravelling"
	end
	return "The ruin collapses"
end

return UnravelingSchedule
