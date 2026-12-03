--!strict
-- Frost Lance: the first spell past the MVP four, learned only at the Research Desk.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Harness = require(script.Parent.Parent.ruin.Harness)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local TowerConfig = require(ReplicatedStorage.Shared.Config.Tower)
local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local StashRules = require(ReplicatedStorage.Shared.Tower.StashRules)
local LootRoller = require(ReplicatedStorage.Shared.Loot.LootRoller)
local SeededRandom = require(ReplicatedStorage.Shared.SeededRandom)

local cases: { Harness.Case } = {
	{
		name = "Frost Lance is a projectile that chills",
		run = function(t)
			local def = SpellsConfig.get("FrostLance")
			t.expect(def ~= nil, "defined")
			local spell = def :: any
			t.equal(spell.Kind, "Projectile")
			t.expect(spell.Projectile.DirectDamage > 0, "it hurts")
			t.expect(spell.Projectile.Chill ~= nil, "it chills")
			t.expect(spell.Projectile.Chill.SpeedMult > 0 and spell.Projectile.Chill.SpeedMult < 1, "a slow, not a stop")
			t.expect(spell.Projectile.Explosion == nil, "no blast")
		end,
	},
	{
		name = "new wizards don't know it; the Research Desk can teach it",
		run = function(t)
			t.expect(not table.find(TowerConfig.StarterSpells, "FrostLance"), "not a starter spell")
			t.expect(not table.find(SpellsConfig.DefaultLoadout, "FrostLance"), "not in the default slots")
			local data = StashRules.newProfile()
			t.expect(not table.find(data.KnownSpells, "FrostLance"), "unknown at first")
			t.expect(table.find(StashRules.learnable(data), "FrostLance") ~= nil, "learnable")
		end,
	},
	{
		name = "studying a Frost Lance page teaches it and fills an empty slot",
		run = function(t)
			local data = StashRules.newProfile()
			data.Aether = TowerConfig.Research.PageAetherCost
			data.Spells[2] = ""
			table.insert(data.Stash, { Id = 1, Kind = "SpellPage", Count = 1, SpellId = "FrostLance" } :: any)
			local ok = StashRules.studyPage(data, 1)
			t.expect(ok, "studied")
			t.expect(table.find(data.KnownSpells, "FrostLance") ~= nil, "known")
			t.equal(data.Spells[2], "FrostLance")
			t.equal(data.Aether, 0)
			t.equal(#StashRules.learnable(data), 0)
		end,
	},
	{
		name = "Libraries can drop Frost Lance pages",
		run = function(t)
			local rng = SeededRandom.new(5)
			local seen = false
			for _ = 1, 400 do
				local page = LootRoller.rollSpot(rng, "Library", "Outer")
				if page and page.Kind == "SpellPage" and page.SpellId == "FrostLance" then
					seen = true
					break
				end
			end
			t.expect(seen, "a Frost Lance page in 400 Library rolls")
		end,
	},
	{
		name = "a chill slows until it wears off",
		run = function(t)
			local chill = SpellMath.addChill(nil, 0.5, 3, 10)
			t.equal(SpellMath.chillFactor(chill, 10), 0.5)
			t.equal(SpellMath.chillFactor(chill, 12.9), 0.5)
			t.equal(SpellMath.chillFactor(chill, 13), 1)
			t.equal(SpellMath.chillFactor(nil, 0), 1)
		end,
	},
	{
		name = "a second hit refreshes the chill but doesn't stack the slow",
		run = function(t)
			local first = SpellMath.addChill(nil, 0.5, 3, 0)
			local second = SpellMath.addChill(first, 0.5, 3, 2)
			t.equal(second.Mult, 0.5)
			t.equal(second.Until, 5)
			local weaker = SpellMath.addChill(second, 0.8, 1, 3)
			t.equal(weaker.Mult, 0.5)
			t.equal(weaker.Until, 5)
			local afterwards = SpellMath.addChill(second, 0.8, 1, 6)
			t.equal(afterwards.Mult, 0.8)
			t.equal(afterwards.Until, 7)
		end,
	},
}

return cases
