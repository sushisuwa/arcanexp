--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Harness)
local Shared = ReplicatedStorage.Shared
local Raid = require(Shared.Config.Raid)
local UnravelingSchedule = require(Shared.Ruin.UnravelingSchedule)

local cases: { Harness.Case } = {
	{
		name = "matches the design doc timings",
		run = function(t)
			local schedule = UnravelingSchedule.build(42, Raid)
			t.equal(schedule.duration, 720, "raid length")
			local collapses, warnings = {}, {}
			local portal, ruinCollapse = nil, nil
			for _, event in schedule.events do
				if event.kind == "WingCollapse" then
					table.insert(collapses, event.time)
				elseif event.kind == "WingWarning" then
					table.insert(warnings, event.time)
				elseif event.kind == "FinalPortalOpen" then
					portal = event.time
				elseif event.kind == "RuinCollapse" then
					ruinCollapse = event.time
				end
			end
			local expected = { 270, 360, 450, 540 } -- 4:30, 6:00, 7:30, 9:00
			t.equal(#collapses, 4, "wing collapses")
			for i, time in expected do
				t.equal(collapses[i], time, `collapse {i}`)
				t.equal(warnings[i], time - 30, `warning {i}`)
			end
			t.equal(portal, 600, "final portal at 10:00")
			t.equal(ruinCollapse, 720, "everything collapses at 12:00")
		end,
	},
	{
		name = "each wing collapses exactly once, in a seeded random order",
		run = function(t)
			local orders: { [string]: boolean } = {}
			local distinct = 0
			for seed = 1, 200 do
				local schedule = UnravelingSchedule.build(seed, Raid)
				local seen: { [string]: boolean } = {}
				for _, wing in schedule.wingOrder do
					t.expect(not seen[wing], `seed {seed}: {wing} twice`)
					seen[wing] = true
				end
				t.equal(#schedule.wingOrder, 4, `seed {seed}: wing count`)
				local key = table.concat(schedule.wingOrder :: { any }, ",")
				if not orders[key] then
					orders[key] = true
					distinct += 1
				end
				local again = UnravelingSchedule.build(seed, Raid)
				t.equal(table.concat(again.wingOrder :: { any }, ","), key, `seed {seed}: order not deterministic`)
			end
			t.expect(distinct >= 20, `only {distinct} of 24 possible orders seen`)
		end,
	},
	{
		name = "events are sorted by time",
		run = function(t)
			for seed = 1, 50 do
				local schedule = UnravelingSchedule.build(seed, Raid)
				for i = 2, #schedule.events do
					t.expect(schedule.events[i - 1].time <= schedule.events[i].time, `seed {seed}: unsorted`)
				end
			end
		end,
	},
	{
		name = "stateAt follows the timeline",
		run = function(t)
			local schedule = UnravelingSchedule.build(7, Raid)
			local first = schedule.wingOrder[1]
			local last = schedule.wingOrder[4]

			local s = UnravelingSchedule.stateAt(schedule, 239)
			t.equal(s.wings[first], "Stable", "3:59 first wing")
			s = UnravelingSchedule.stateAt(schedule, 240)
			t.equal(s.wings[first], "Warning", "4:00 first wing")
			s = UnravelingSchedule.stateAt(schedule, 270)
			t.equal(s.wings[first], "Collapsed", "4:30 first wing")
			t.equal(s.wings[last], "Stable", "4:30 last wing")
			s = UnravelingSchedule.stateAt(schedule, 540)
			for _, wing in schedule.wingOrder do
				t.equal(s.wings[wing], "Collapsed", `9:00 {wing}`)
			end
			t.equal(s.finalPortalOpen, false, "portal before 10:00")
			s = UnravelingSchedule.stateAt(schedule, 600)
			t.equal(s.finalPortalOpen, true, "portal at 10:00")
			t.equal(s.ruin, "Stable", "inner ruin at 10:00")
			s = UnravelingSchedule.stateAt(schedule, 720)
			t.equal(s.ruin, "Collapsed", "inner ruin at 12:00")
		end,
	},
	{
		name = "nextEvent finds the next collapse",
		run = function(t)
			local schedule = UnravelingSchedule.build(3, Raid)
			local nextCollapse = UnravelingSchedule.nextEvent(schedule, 300, function(event)
				return event.kind == "WingCollapse"
			end)
			t.expect(nextCollapse ~= nil, "a collapse after 5:00")
			t.equal((nextCollapse :: any).time, 360, "next collapse at 6:00")
			t.equal((nextCollapse :: any).wing, schedule.wingOrder[2], "second wing")
			t.equal(UnravelingSchedule.nextEvent(schedule, 720), nil, "nothing after 12:00")
		end,
	},
}

return cases
