--!strict
-- Channel rules (design doc: Extraction > Channel rules).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local ChannelRules = require(ReplicatedStorage.Shared.Extraction.ChannelRules)
local ExtractionConfig = require(ReplicatedStorage.Shared.Config.Extraction)

local function calm(): ChannelRules.ChannelCheck
	return {
		alive = true,
		downed = false,
		ragdolled = false,
		castSinceStart = false,
		moved = 0,
		exitValid = true,
		inCollapsedArea = false,
		raidRunning = true,
	}
end

local cases: { Harness.Case } = {
	{
		name = "standing still keeps the channel going",
		run = function(t)
			t.equal(ChannelRules.cancelReason(calm(), ExtractionConfig), nil)
		end,
	},
	{
		name = "moving more than 2 studs cancels, 2 or less doesn't",
		run = function(t)
			local check = calm()
			check.moved = 2
			t.equal(ChannelRules.cancelReason(check, ExtractionConfig), nil, "2 studs")
			check.moved = 2 + ExtractionConfig.MoveSlack + 0.01
			t.equal(ChannelRules.cancelReason(check, ExtractionConfig), "Moved", "just over")
			check.moved = 8
			t.equal(ChannelRules.cancelReason(check, ExtractionConfig), "Moved", "8 studs")
		end,
	},
	{
		name = "casting cancels",
		run = function(t)
			local check = calm()
			check.castSinceStart = true
			t.equal(ChannelRules.cancelReason(check, ExtractionConfig), "Cast")
		end,
	},
	{
		name = "being ragdolled cancels",
		run = function(t)
			local check = calm()
			check.ragdolled = true
			t.equal(ChannelRules.cancelReason(check, ExtractionConfig), "Ragdolled")
		end,
	},
	{
		name = "taking damage alone doesn't cancel (damage isn't an input at all)",
		run = function(t)
			-- A hit that doesn't ragdoll or kill changes nothing the rules look at.
			local check = calm()
			t.equal(ChannelRules.cancelReason(check, ExtractionConfig), nil)
		end,
	},
	{
		name = "death, a lost exit, a collapsed room and the raid ending cancel",
		run = function(t)
			local a = calm()
			a.alive = false
			t.equal(ChannelRules.cancelReason(a, ExtractionConfig), "Died")
			local b = calm()
			b.exitValid = false
			t.equal(ChannelRules.cancelReason(b, ExtractionConfig), "ExitLost")
			local c = calm()
			c.inCollapsedArea = true
			t.equal(ChannelRules.cancelReason(c, ExtractionConfig), "Collapsed")
			local d = calm()
			d.raidRunning = false
			t.equal(ChannelRules.cancelReason(d, ExtractionConfig), "RaidOver")
		end,
	},
	{
		name = "channel lengths: Waystone 10 s, Rift Scroll 15 s, final portal 5 s",
		run = function(t)
			t.equal(ExtractionConfig.Exits.Waystone.Channel, 10)
			t.equal(ExtractionConfig.Exits.RiftScroll.Channel, 15)
			t.equal(ExtractionConfig.Exits.FinalPortal.Channel, 5)
		end,
	},
	{
		name = "progress and completion",
		run = function(t)
			t.equal(ChannelRules.progress(100, 105, 10), 0.5)
			t.equal(ChannelRules.progress(100, 99, 10), 0)
			t.equal(ChannelRules.progress(100, 130, 10), 1)
			t.expect(not ChannelRules.isComplete(100, 109.9, 10), "not yet at 9.9 s")
			t.expect(ChannelRules.isComplete(100, 110, 10), "done at 10 s")
		end,
	},
	{
		name = "only squadmates within 8 studs go along",
		run = function(t)
			local portal = Vector3.new(0, 0, 0)
			local positions = {
				me = Vector3.new(0, 0, 0),
				mate = Vector3.new(7.9, 0, 0),
				farMate = Vector3.new(8.5, 0, 0),
				stranger = Vector3.new(1, 0, 0),
			}
			local squads = { me = "A", mate = "A", farMate = "A", stranger = "B" }
			local going = ChannelRules.squadmatesInRange("me", portal, ExtractionConfig.SquadRadius, positions, squads)
			t.equal(#going, 1, "count")
			t.equal(going[1], "mate")
		end,
	},
}

return cases
