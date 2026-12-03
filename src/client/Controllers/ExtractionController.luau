--!strict
--[[
	ExtractionController: what a channelling wizard sees (design doc: Extraction).

	- A channel bar under the crosshair while you channel, counting down to the portal.
	- A short message when a channel breaks ("Channel broken: you moved") or completes.
	- Beams: every client hides extraction beams farther than 150 studs from its own
	  character (DOC: the beam is visible to every player within 150 studs).

	Reads the ChannelExit / ChannelStartedAt / ChannelDuration player attributes
	and the "ChannelEvent" remote; it never decides anything about the channel.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local MatchTypes = require(Shared.MatchTypes)
local ExtractionConfig = require(Shared.Config.Extraction)
local ChannelRules = require(Shared.Extraction.ChannelRules)

local player = Players.LocalPlayer

local BEAM_TAG = "ExtractionBeam"
local COLORS = {
	Panel = Color3.fromRGB(18, 16, 26),
	Edge = Color3.fromRGB(80, 72, 106),
	Text = Color3.fromRGB(235, 230, 245),
	Dim = Color3.fromRGB(170, 164, 190),
	Fail = Color3.fromRGB(255, 90, 80),
	Good = Color3.fromRGB(140, 255, 190),
}

local ExtractionController = {
	Priority = 56,
}

local panel: Frame? = nil
local title: TextLabel? = nil
local hint: TextLabel? = nil
local fill: Frame? = nil
local toastLabel: TextLabel? = nil
local toastUntil = 0
local beamTimer = 0

local function label(name: string, parent: Instance, size: UDim2, position: UDim2, textSize: number, color: Color3): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Size = size
	l.Position = position
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextSize = textSize
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.5
	l.Text = ""
	l.Parent = parent
	return l
end

local function toast(text: string, color: Color3, seconds: number)
	local l = toastLabel
	if not l then
		return
	end
	l.Text = text
	l.TextColor3 = color
	l.Visible = true
	toastUntil = os.clock() + seconds
end

local function exitName(kind: string): string
	local def = ExtractionConfig.exit(kind)
	return if def then def.DisplayName else kind
end

local function onChannelEvent(payload: MatchTypes.ChannelEventPayload)
	if type(payload) ~= "table" then
		return
	end
	if payload.Kind == "Cancelled" and payload.Reason then
		toast(`Channel broken: {ChannelRules.describeReason(payload.Reason)}`, COLORS.Fail, 2.5)
	elseif payload.Kind == "Completed" then
		toast("The portal opens!", COLORS.Good, 2)
	elseif payload.Kind == "Extracted" then
		toast(`Extracted through the {exitName(payload.Exit)}`, COLORS.Good, 3)
	end
end

-- Hide beams out of range on this client only.
local function updateBeams()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local here = if root and root:IsA("BasePart") then root.Position else Workspace.CurrentCamera.CFrame.Position
	for _, beam in CollectionService:GetTagged(BEAM_TAG) do
		local x, y, z = beam:GetAttribute("BaseX"), beam:GetAttribute("BaseY"), beam:GetAttribute("BaseZ")
		if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
			continue
		end
		local visible = (Vector3.new(x, y, z) - here).Magnitude <= ExtractionConfig.BeamVisibleRange
		for _, d in beam:GetDescendants() do
			if d:IsA("BasePart") then
				d.LocalTransparencyModifier = if visible then 0 else 1
			elseif d:IsA("ParticleEmitter") or d:IsA("Light") or d:IsA("Highlight") then
				d.Enabled = visible
			end
		end
	end
end

function ExtractionController.Init(_self: any)
	local screen = Instance.new("ScreenGui")
	screen.Name = "ExtractionHUD"
	screen.ResetOnSpawn = false
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.IgnoreGuiInset = true

	local frame = Instance.new("Frame")
	frame.Name = "Channel"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0.5, 54)
	frame.Size = UDim2.new(0.8, 0, 0, 58)
	frame.BackgroundColor3 = COLORS.Panel
	frame.BackgroundTransparency = 0.2
	frame.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.Edge
	stroke.Thickness = 1.5
	stroke.Parent = frame
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(320, 58)
	limit.Parent = frame
	frame.Parent = screen

	title = label("Title", frame, UDim2.new(1, -16, 0, 20), UDim2.fromOffset(8, 5), 16, COLORS.Text)
	hint = label("Hint", frame, UDim2.new(1, -16, 0, 14), UDim2.fromOffset(8, 24), 12, COLORS.Dim)
	hint.Text = "Stand still. Casting or moving breaks it."
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.new(0, 8, 1, -14)
	track.Size = UDim2.new(1, -16, 0, 8)
	track.BackgroundColor3 = Color3.fromRGB(40, 36, 56)
	track.BorderSizePixel = 0
	track.Parent = frame
	local bar = Instance.new("Frame")
	bar.Name = "Fill"
	bar.Size = UDim2.fromScale(0, 1)
	bar.BorderSizePixel = 0
	bar.BackgroundColor3 = Color3.new(1, 1, 1)
	bar.Parent = track
	fill = bar
	panel = frame

	local t = label("Toast", screen, UDim2.new(1, -20, 0, 24), UDim2.new(0, 10, 0.5, 118), 17, COLORS.Text)
	t.TextWrapped = true
	t.Visible = false
	toastLabel = t

	screen.Parent = player:WaitForChild("PlayerGui")
end

function ExtractionController.Start(_self: any)
	Net.event("ChannelEvent").OnClientEvent:Connect(onChannelEvent)
	RunService.RenderStepped:Connect(function(dt: number)
		local frame, titleLabel, bar = panel, title, fill
		if not (frame and titleLabel and bar) then
			return
		end
		local exit = player:GetAttribute("ChannelExit")
		local started = player:GetAttribute("ChannelStartedAt")
		local duration = player:GetAttribute("ChannelDuration")
		if type(exit) == "string" and type(started) == "number" and type(duration) == "number" then
			local t = Workspace:GetServerTimeNow()
			local progress = ChannelRules.progress(started, t, duration)
			local def = ExtractionConfig.exit(exit)
			local left = math.max(0, duration - (t - started))
			titleLabel.Text = string.format("Channelling the %s  %.1f s", exitName(exit), left)
			bar.Size = UDim2.fromScale(progress, 1)
			bar.BackgroundColor3 = if def then def.BeamColor else Color3.new(1, 1, 1)
			frame.Visible = true
		else
			frame.Visible = false
		end

		if toastLabel and toastLabel.Visible and os.clock() > toastUntil then
			toastLabel.Visible = false
		end

		beamTimer += dt
		if beamTimer >= 0.2 then
			beamTimer = 0
			updateBeams()
		end
	end)
end

return ExtractionController
