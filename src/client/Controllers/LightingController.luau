--!strict
--[[
	LightingController: switches to the ruin's moody lighting while the camera is
	down in the ruin, and back to the place's own lighting above it (lobby/Tower).

	Ruin look (Config/Visuals RuinLighting): dim violet ambient so torches and
	spell light do the work, a light haze for depth down long corridors, a touch
	of contrast/saturation, and bloom so neon runes and spells glow.
	Client-only; the server's Lighting is never changed.
]]

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Visuals = require(ReplicatedStorage.Shared.Config.Visuals)
local RaidConfig = require(ReplicatedStorage.Shared.Config.Raid)
local RoomsConfig = require(ReplicatedStorage.Shared.Config.Rooms)

local L = Visuals.RuinLighting
local CHECK_INTERVAL = 0.25

local LightingController = {
	Priority = 5,
}

type Snapshot = { [Instance]: { [string]: any } }

local inRuin = false
local saved: Snapshot = {}
local created: { Instance } = {}

local function effect(className: string, name: string): Instance
	local existing = Lighting:FindFirstChildOfClass(className)
	if existing then
		return existing
	end
	local made = Instance.new(className)
	made.Name = name
	made.Parent = Lighting
	table.insert(created, made)
	return made
end

-- Target values per instance for the ruin look.
local function targets(): { [Instance]: { [string]: any } }
	local atmosphere = effect("Atmosphere", "RuinAtmosphere")
	local correction = effect("ColorCorrectionEffect", "RuinColorCorrection")
	local bloom = effect("BloomEffect", "RuinBloom")
	return {
		[Lighting] = L.Lighting,
		[atmosphere] = L.Atmosphere,
		[correction] = L.ColorCorrection,
		[bloom] = L.Bloom,
	}
end

local function enter()
	inRuin = true
	saved = {}
	local info = TweenInfo.new(L.FadeSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	for instance, goal in targets() do
		local before: { [string]: any } = {}
		for key in goal do
			before[key] = (instance :: any)[key]
		end
		saved[instance] = before
		TweenService:Create(instance, info, goal):Play()
	end
end

local function leave()
	inRuin = false
	local info = TweenInfo.new(L.FadeSeconds, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
	for instance, before in saved do
		if instance.Parent or instance == Lighting then
			TweenService:Create(instance, info, before):Play()
		end
	end
	saved = {}
	local made = created
	created = {}
	task.delay(L.FadeSeconds, function()
		if inRuin then
			-- Went straight back in; keep using them.
			for _, instance in made do
				table.insert(created, instance)
			end
			return
		end
		for _, instance in made do
			instance:Destroy()
		end
	end)
end

function LightingController:Start()
	local ruinTop = RaidConfig.RuinOrigin[2] + RoomsConfig.WallHeight + L.CeilingMargin
	task.spawn(function()
		while true do
			local camera = workspace.CurrentCamera
			local below = camera ~= nil and camera.CFrame.Position.Y < ruinTop
			if below and not inRuin then
				enter()
			elseif not below and inRuin then
				leave()
			end
			task.wait(CHECK_INTERVAL)
		end
	end)
end

return LightingController
