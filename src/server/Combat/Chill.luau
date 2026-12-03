--!strict
-- Frost Lance's slow. A chilled wizard or enemy moves at a fraction of its speed for
-- a few seconds (Config/Spells FrostLance.Projectile.Chill). The rules (the stronger
-- slow wins, a new hit refreshes the time, no stacking) live in Shared/SpellMath.
--
-- Walking enemies read Chill.factor when they move (Enemy.moveTo). Wizards' WalkSpeed
-- is set by CombatService, which listens to Changed. The "Chilled" tag tells clients
-- to draw frost on the model (ChillVfxController).
--
--   Chill.apply(model, def)       -- slow it (refreshes an existing chill)
--   Chill.factor(model) -> number  -- 1 when not chilled
--   Chill.clear(model)
--   Chill.Changed(model)           -- started, refreshed or worn off

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Signal = require(ReplicatedStorage.Shared.Signal)
local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local Types = require(ReplicatedStorage.Shared.Types)

type ChillDef = Types.ChillDef

local TAG = "Chilled"

local Chill = {}

Chill.Changed = Signal.new() :: Signal.Signal<Model>

local chilled: { [Model]: SpellMath.Chill } = {}
local started = false

local function now(): number
	return os.clock()
end

local function wearOff(model: Model)
	chilled[model] = nil
	CollectionService:RemoveTag(model, TAG)
	Chill.Changed:Fire(model)
end

local function start()
	if started then
		return
	end
	started = true
	RunService.Heartbeat:Connect(function()
		local t = now()
		for model, chill in chilled do
			if chill.Until <= t or model.Parent == nil then
				wearOff(model)
			end
		end
	end)
end

function Chill.apply(model: Model, def: ChillDef)
	start()
	chilled[model] = SpellMath.addChill(chilled[model], def.SpeedMult, def.Duration, now())
	CollectionService:AddTag(model, TAG)
	Chill.Changed:Fire(model)
end

function Chill.factor(model: Model): number
	return SpellMath.chillFactor(chilled[model], now())
end

function Chill.clear(model: Model)
	if chilled[model] then
		wearOff(model)
	end
end

return Chill
