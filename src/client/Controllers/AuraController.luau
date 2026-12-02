--!strict
--[[
	AuraController: draws the Resonance Highlight on every glowing character
	(design doc: "The aura is a Highlight plus particles on the character").

	The server sets the "ResonanceTier" attribute and tags the model; it also adds
	the particles and light, which everyone sees. The Highlight is drawn here, per
	viewer, because the Blazing rule depends on who is looking: it shows through
	walls only to players within 120 studs (Config/Relics Aura.ThroughWallsRange).
	Your own aura never draws through walls on your own screen.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RelicsConfig = require(ReplicatedStorage.Shared.Config.Relics)

local AURA_TAG = "ResonanceAura" -- matches LootService.AuraTag
local UPDATE_INTERVAL = 0.2 -- seconds between through-walls distance checks

local player = Players.LocalPlayer

local AuraController = {
	Priority = 25,
}

type Entry = {
	Model: Model,
	Highlight: Highlight,
	AttributeConnection: RBXScriptConnection,
}

local entries: { [Model]: Entry } = {}

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function viewerPosition(): Vector3?
	local character = player.Character
	local root = if character then rootOf(character) else nil
	if root then
		return root.Position
	end
	local camera = workspace.CurrentCamera
	return if camera then camera.CFrame.Position else nil
end

local function refresh(entry: Entry, viewer: Vector3?)
	local tierId = entry.Model:GetAttribute("ResonanceTier")
	local tier = if type(tierId) == "string" then RelicsConfig.tier(tierId) else nil
	local aura = if tier then tier.Aura else nil
	local highlight = entry.Highlight
	if not aura then
		highlight.Enabled = false
		return
	end
	highlight.FillColor = aura.HighlightColor
	highlight.OutlineColor = aura.HighlightColor
	highlight.FillTransparency = aura.FillTransparency
	highlight.OutlineTransparency = aura.OutlineTransparency

	local throughWalls = false
	local range = aura.ThroughWallsRange
	local root = rootOf(entry.Model)
	if range and viewer and root and entry.Model ~= player.Character then
		throughWalls = (root.Position - viewer).Magnitude <= range
	end
	highlight.DepthMode = if throughWalls then Enum.HighlightDepthMode.AlwaysOnTop else Enum.HighlightDepthMode.Occluded
	highlight.Enabled = true
end

local function track(instance: Instance)
	if not instance:IsA("Model") or entries[instance] then
		return
	end
	local model = instance
	local highlight = Instance.new("Highlight")
	highlight.Name = "ResonanceHighlight"
	highlight.Adornee = model
	highlight.Enabled = false
	highlight.Parent = model
	local entry: Entry = {
		Model = model,
		Highlight = highlight,
		AttributeConnection = model:GetAttributeChangedSignal("ResonanceTier"):Connect(function()
			local current = entries[model]
			if current then
				refresh(current, viewerPosition())
			end
		end),
	}
	entries[model] = entry
	refresh(entry, viewerPosition())
end

local function untrack(instance: Instance)
	if not instance:IsA("Model") then
		return
	end
	local entry = entries[instance]
	if entry then
		entries[instance] = nil
		entry.AttributeConnection:Disconnect()
		entry.Highlight:Destroy()
	end
end

-- For playtests: is the Highlight on `model` currently drawn through walls?
function AuraController:GetState(model: Model): (boolean, string?)
	local entry = entries[model]
	if not entry then
		return false, nil
	end
	return entry.Highlight.Enabled, entry.Highlight.DepthMode.Name
end

function AuraController:Start()
	CollectionService:GetInstanceAddedSignal(AURA_TAG):Connect(track)
	CollectionService:GetInstanceRemovedSignal(AURA_TAG):Connect(untrack)
	for _, instance in CollectionService:GetTagged(AURA_TAG) do
		track(instance)
	end
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < UPDATE_INTERVAL then
			return
		end
		elapsed = 0
		local viewer = viewerPosition()
		for model, entry in entries do
			if model.Parent == nil then
				untrack(model)
			else
				refresh(entry, viewer)
			end
		end
	end)
end

return AuraController
