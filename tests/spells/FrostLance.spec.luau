--!strict
-- Frost Lance: the first spell past the MVP four, learned only at the Research Desk.
-- A melee thrust: the wizard lunges and a lance of ice reaches far along the aim.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Harness = require(script.Parent.Parent.ruin.Harness)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local TowerConfig = require(ReplicatedStorage.Shared.Config.Tower)
local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local StashRules = require(ReplicatedStorage.Shared.Tower.StashRules)
local LootRoller = require(ReplicatedStorage.Shared.Loot.LootRoller)
local SeededRandom = require(ReplicatedStorage.Shared.SeededRandom)
local Lunge = require(ServerScriptService.Server.Combat.Lunge)
local Chill = require(ServerScriptService.Server.Combat.Chill)

-- A test range high above the map: dummies (a Humanoid and a body part) and walls.
local function dummy(parent: Instance, name: string, at: Vector3): Model
	local model = Instance.new("Model")
	model.Name = name
	local body = Instance.new("Part")
	body.Name = "HumanoidRootPart"
	body.Size = Vector3.new(2, 5, 1)
	body.Anchored = true
	body.CFrame = CFrame.new(at)
	body.Parent = model
	local humanoid = Instance.new("Humanoid")
	humanoid.Parent = model
	model.PrimaryPart = body
	model.Parent = parent
	return model
end

local function wall(parent: Instance, at: Vector3)
	local part = Instance.new("Part")
	part.Name = "Wall"
	part.Size = Vector3.new(10, 10, 1)
	part.Anchored = true
	part.CFrame = CFrame.new(at)
	part.Parent = parent
end

local function range(): Folder
	local folder = Instance.new("Folder")
	folder.Name = "FrostLanceTestRange"
	folder.Parent = workspace
	return folder
end

local ORIGIN = Vector3.new(0, 900, 0)
local FORWARD = Vector3.new(0, 0, -1)

local cases: { Harness.Case } = {
	{
		name = "Frost Lance is a melee lunge that chills, not a projectile",
		run = function(t)
			local def = SpellsConfig.get("FrostLance")
			t.expect(def ~= nil, "defined")
			local spell = def :: any
			t.equal(spell.Kind, "Lunge")
			t.expect(spell.Projectile == nil, "no projectile")
			local lunge = spell.Lunge
			t.expect(lunge.Damage > 0, "it hurts")
			t.expect(lunge.Reach >= 30, "it reaches a long way")
			t.expect(lunge.DashDistance > 0 and lunge.DashTime > 0, "the wizard lunges forward")
			t.expect(lunge.Chill ~= nil, "it chills")
			t.expect(lunge.Chill.SpeedMult > 0 and lunge.Chill.SpeedMult < 1, "a slow, not a stop")
		end,
	},
	{
		name = "the lance hits everyone on its line at once and stops at a wall",
		run = function(t)
			local folder = range()
			local near = dummy(folder, "Near", ORIGIN + FORWARD * 6)
			local far = dummy(folder, "Far", ORIGIN + FORWARD * 25)
			local beyond = dummy(folder, "Beyond", ORIGIN + FORWARD * 35)
			local aside = dummy(folder, "Aside", ORIGIN + FORWARD * 15 + Vector3.new(8, 0, 0))
			wall(folder, ORIGIN + FORWARD * 30)
			local def = { Reach = 40, HitRadius = 1, Damage = 5, MaxTargets = 3, DashDistance = 0, DashTime = 0.1, Chill = { SpeedMult = 0.5, Duration = 3 } }
			local ok, err = pcall(function()
				local tip, hits = Lunge.strike(def, { Kind = "Script" }, ORIGIN, FORWARD)
				t.equal(#hits, 2)
				t.expect(table.find(hits, near) ~= nil and table.find(hits, far) ~= nil, "both on the line")
				t.expect(table.find(hits, beyond) == nil, "the wall shields the one behind it")
				t.expect(table.find(hits, aside) == nil, "off the line is safe")
				t.expect(math.abs((tip - ORIGIN).Magnitude - 29.5) < 0.6, `tip at the wall ({(tip - ORIGIN).Magnitude})`)
				local humanoid = near:FindFirstChildOfClass("Humanoid") :: Humanoid
				t.equal(humanoid.Health, humanoid.MaxHealth - 5)
				t.equal(Chill.factor(near), 0.5)
				t.equal(Chill.factor(beyond), 1)
			end)
			for _, model in { near, far, beyond, aside } do
				Chill.clear(model)
			end
			folder:Destroy()
			t.expect(ok, tostring(err))
		end,
	},
	{
		name = "the lance reaches its full length in the open and pierces only MaxTargets",
		run = function(t)
			local folder = range()
			local first = dummy(folder, "First", ORIGIN + FORWARD * 4)
			local second = dummy(folder, "Second", ORIGIN + FORWARD * 12)
			local def = { Reach = 40, HitRadius = 1, Damage = 5, MaxTargets = 1, DashDistance = 0, DashTime = 0.1 }
			local ok, err = pcall(function()
				local tip, hits = Lunge.strike(def, { Kind = "Script" }, ORIGIN, FORWARD)
				t.equal(#hits, 1)
				t.equal(hits[1], first)
				t.expect((tip - (ORIGIN + FORWARD * 40)).Magnitude < 0.01, "full reach")
				local humanoid = second:FindFirstChildOfClass("Humanoid") :: Humanoid
				t.equal(humanoid.Health, humanoid.MaxHealth)
			end)
			folder:Destroy()
			t.expect(ok, tostring(err))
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
