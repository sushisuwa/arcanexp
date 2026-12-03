--!strict
-- Death, downed and page-theft rules (design doc: Death and risk, PvP and spellbook theft).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)
local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local DeathTypes = require(ReplicatedStorage.Shared.DeathTypes)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)

type WizardInfo = DeathTypes.WizardInfo
type BagItem = LootTypes.BagItem

local function wizard(id: string, squad: string?, overrides: { [string]: any }?): WizardInfo
	local info: WizardInfo = { Id = id, Squad = squad, Alive = true, Downed = false, Active = true }
	if overrides then
		for key, value in overrides do
			(info :: any)[key] = value
		end
	end
	return info
end

local function item(uid: number, kind: LootTypes.ItemKind): BagItem
	return { Uid = uid, Kind = kind, Count = 1 }
end

local cases: { Harness.Case } = {
	{
		name = "the doc's numbers are in Config/Death",
		run = function(t)
			t.equal(DeathConfig.Downed.Duration, 20, "downed for 20 s")
			t.equal(DeathConfig.Downed.ReviveHold, 4, "hold F 4 s to revive")
			t.equal(DeathConfig.Downed.ReviveHealth, 30, "back up with 30 HP")
			t.equal(DeathConfig.Tear.Hold, 3, "hold F 3 s to tear a page")
			t.equal(DeathConfig.SpawnProtection.Duration, 15, "15 s spawn protection")
			t.equal(DeathConfig.SoulboundSlots, 1, "one soulbound item")
		end,
	},
	{
		name = "solo wizards die at 0 HP; squads go down",
		run = function(t)
			t.equal(DeathRules.lethalOutcome(false, 0), "Die", "solo")
			t.equal(DeathRules.lethalOutcome(false, 1), "Down", "one mate standing")
			t.equal(DeathRules.lethalOutcome(false, 2), "Down", "two mates standing")
		end,
	},
	{
		name = "a downed wizard who is hit again dies (no second down)",
		run = function(t)
			t.equal(DeathRules.lethalOutcome(true, 2), "Die")
		end,
	},
	{
		name = "only standing squadmates still in the raid count",
		run = function(t)
			local me = wizard("me", "A")
			local others = {
				me,
				wizard("mate", "A"),
				wizard("downedMate", "A", { Downed = true }),
				wizard("deadMate", "A", { Alive = false }),
				wizard("extractedMate", "A", { Active = false }),
				wizard("rival", "B"),
			}
			t.equal(DeathRules.livingSquadmates(me, others), 1)
			t.equal(DeathRules.livingSquadmates(wizard("loner", nil), others), 0, "no squad")
			t.equal(DeathRules.livingSquadmates(wizard("rival", "B"), others), 0, "rival is alone")
		end,
	},
	{
		name = "downed: bleed out at 20 s, or die as soon as nobody can revive",
		run = function(t)
			t.equal(DeathRules.downedOutcome(10, 20, 1), "Stay")
			t.equal(DeathRules.downedOutcome(20, 20, 1), "BleedOut")
			t.equal(DeathRules.downedOutcome(25, 20, 1), "BleedOut")
			t.equal(DeathRules.downedOutcome(10, 20, 0), "Alone")
		end,
	},
	{
		name = "holds must last their full duration (minus latency slack)",
		run = function(t)
			local slack = DeathConfig.HoldSlack
			t.equal(DeathRules.holdLongEnough(100, 104, 4, slack), true, "full 4 s")
			t.equal(DeathRules.holdLongEnough(100, 104 - slack + 0.01, 4, slack), true, "within slack")
			t.equal(DeathRules.holdLongEnough(100, 102, 4, slack), false, "let go halfway")
			t.equal(DeathRules.holdLongEnough(nil, 104, 4, slack), false, "never started holding")
			t.equal(DeathRules.holdLongEnough(nil, 0, 0, slack), true, "no hold needed")
		end,
	},
	{
		name = "death drops everything carried",
		run = function(t)
			local bag = { item(1, "Relic"), item(2, "SpellPage"), item(3, "ManaPotion") }
			local kept, dropped = DeathRules.splitOnDeath(bag, nil)
			t.equal(#kept, 0, "nothing kept")
			t.equal(#dropped, 3, "all dropped")
			t.equal(#bag, 3, "input untouched")
		end,
	},
	{
		name = "the one soulbound item is kept",
		run = function(t)
			local bag = { item(1, "Relic"), item(2, "SpellPage"), item(3, "ManaPotion") }
			local kept, dropped = DeathRules.splitOnDeath(bag, 2)
			t.equal(#kept, 1)
			t.equal(kept[1].Uid, 2)
			t.equal(#dropped, 2)
		end,
	},
	{
		name = "tearing picks one of the equipped spells, skipping empty slots",
		run = function(t)
			local loadout = { "ArcaneBolt", "", "Blink", "Ward" }
			local seen: { [string]: boolean } = {}
			for i = 1, 3 do
				local spell = DeathRules.pickTornSpell(loadout, function(n: number): number
					t.equal(n, 3, "three real spells")
					return i
				end)
				t.expect(spell ~= nil and spell ~= "", "got a spell")
				seen[spell :: string] = true
			end
			t.expect(seen.ArcaneBolt and seen.Blink and seen.Ward, "every equipped spell can come out")
		end,
	},
	{
		name = "an empty spellbook gives nothing to tear",
		run = function(t)
			t.equal(DeathRules.pickTornSpell({ "", "", "", "" }, function(n)
				return n
			end), nil)
		end,
	},
	{
		name = "a page has 3 charges and crumbles after the third cast",
		run = function(t)
			local left, gone = DeathRules.spendCharge(3)
			t.equal(left, 2)
			t.equal(gone, false)
			left, gone = DeathRules.spendCharge(left)
			left, gone = DeathRules.spendCharge(left)
			t.equal(left, 0)
			t.equal(gone, true)
		end,
	},
	{
		name = "PvE raids stop wizard-on-wizard damage only",
		run = function(t)
			t.equal(DeathRules.canHurt(true, true, true), true, "PvP: wizards fight")
			t.equal(DeathRules.canHurt(false, true, true), false, "PvE: no wizard fights")
			t.equal(DeathRules.canHurt(false, false, true), true, "PvE: enemies still hurt wizards")
			t.equal(DeathRules.canHurt(false, true, false), true, "PvE: wizards still hurt enemies")
		end,
	},
	{
		name = "spawn protection counts down to zero",
		run = function(t)
			t.equal(DeathRules.protectionLeft(115, 100), 15)
			t.equal(DeathRules.protectionLeft(115, 120), 0)
			t.equal(DeathRules.protectionLeft(nil, 100), 0)
		end,
	},
}

return cases
