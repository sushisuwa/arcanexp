--!strict
-- Round loop rules (design doc: Sessions and matchmaking; The Unraveling).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local RoundRules = require(ReplicatedStorage.Shared.Match.RoundRules)
local MatchConfig = require(ReplicatedStorage.Shared.Config.Match)
local RaidConfig = require(ReplicatedStorage.Shared.Config.Raid)
local UnravelingSchedule = require(ReplicatedStorage.Shared.Ruin.UnravelingSchedule)

local cases: { Harness.Case } = {
	{
		name = "the first wizard to queue starts the 30 s countdown",
		run = function(t)
			t.equal(MatchConfig.QueueCountdown, 30)
			t.equal(RoundRules.queueAction("Lobby", 0, nil, MatchConfig), "Wait")
			t.equal(RoundRules.queueAction("Lobby", 1, nil, MatchConfig), "StartCountdown")
			t.equal(RoundRules.queueAction("Queue", 1, 12, MatchConfig), "Wait")
			t.equal(RoundRules.queueAction("Queue", 3, 0, MatchConfig), "StartRaid")
		end,
	},
	{
		name = "everyone leaving the queue cancels the countdown",
		run = function(t)
			t.equal(RoundRules.queueAction("Queue", 0, 10, MatchConfig), "CancelCountdown")
		end,
	},
	{
		name = "12 queued starts the raid early",
		run = function(t)
			t.equal(MatchConfig.MaxRaidPlayers, 12)
			t.equal(RoundRules.queueAction("Queue", 12, 25, MatchConfig), "StartRaid")
			t.equal(RoundRules.queueAction("Lobby", 12, nil, MatchConfig), "StartRaid")
		end,
	},
	{
		name = "no joining mid-raid or during results",
		run = function(t)
			t.expect(RoundRules.canQueue("Lobby"))
			t.expect(RoundRules.canQueue("Queue"))
			t.expect(not RoundRules.canQueue("Raid"))
			t.expect(not RoundRules.canQueue("Results"))
			t.equal(RoundRules.queueAction("Raid", 5, nil, MatchConfig), "Wait")
		end,
	},
	{
		name = "at most 12 go in; the rest wait for the next round",
		run = function(t)
			local queue = {}
			for i = 1, 15 do
				table.insert(queue, i)
			end
			local going, waiting = RoundRules.pickRaiders(queue, MatchConfig.MaxRaidPlayers)
			t.equal(#going, 12)
			t.equal(#waiting, 3)
			t.equal(going[1], 1, "queue order kept")
			t.equal(waiting[1], 13)
		end,
	},
	{
		name = "the raid ends at the final collapse or when it's empty",
		run = function(t)
			t.expect(RoundRules.raidOver(3, true, true), "collapse ends it")
			t.expect(RoundRules.raidOver(0, false, true), "empty ends it")
			t.expect(not RoundRules.raidOver(1, false, true), "someone inside")
			t.expect(not RoundRules.raidOver(0, false, false), "empty but waiting for 12:00")
		end,
	},
	{
		name = "deaths in collapsed rooms count as lost in the collapse",
		run = function(t)
			t.equal(RoundRules.deathOutcome(true, false), "LostInCollapse")
			t.equal(RoundRules.deathOutcome(false, true), "LostInCollapse")
			t.equal(RoundRules.deathOutcome(false, false), "Died")
		end,
	},
	{
		name = "results list extracted wizards first, most loot first",
		run = function(t)
			local results: { any } = {
				{ UserId = 1, Name = "a", Outcome = "Died", Items = {}, Resonance = 0, RaidTime = 100 },
				{ UserId = 2, Name = "b", Outcome = "Extracted", Items = { 1 }, Resonance = 1, RaidTime = 300 },
				{ UserId = 3, Name = "c", Outcome = "Extracted", Items = { 1, 2, 3 }, Resonance = 5, RaidTime = 500 },
				{ UserId = 4, Name = "d", Outcome = "LostInCollapse", Items = {}, Resonance = 0, RaidTime = 720 },
			}
			RoundRules.sortResults(results)
			t.equal(results[1].Name, "c")
			t.equal(results[2].Name, "b")
			t.equal(results[3].Name, "a")
			t.equal(results[4].Name, "d")
		end,
	},
	{
		name = "a 12-minute round: wings at 4:30/6:00/7:30/9:00, portal 10:00, end 12:00",
		run = function(t)
			local schedule = UnravelingSchedule.build(12345, RaidConfig)
			local collapses: { number } = {}
			local portal, final = nil, nil
			for _, event in schedule.events do
				if event.kind == "WingCollapse" then
					table.insert(collapses, event.time)
				elseif event.kind == "FinalPortalOpen" then
					portal = event.time
				elseif event.kind == "RuinCollapse" then
					final = event.time
				end
			end
			t.equal(#collapses, 4, "four wings")
			t.equal(collapses[1], 270)
			t.equal(collapses[2], 360)
			t.equal(collapses[3], 450)
			t.equal(collapses[4], 540)
			t.equal(portal, 600)
			t.equal(final, 720)
		end,
	},
}

return cases
