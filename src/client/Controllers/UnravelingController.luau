--!strict
--[[
	UnravelingController: a small stopgap HUD for the collapse timer until
	HUDController owns the full HUD.

	- Top-centre raid timer (time left until 12:00).
	- Status line: active collapse warnings, otherwise the final portal countdown.
	- While you stand in a room that's about to collapse: red screen edge pulse and
	  camera rumble.

	Reads only the Ruin model's attributes (set by the server) and rebuilds the same
	schedule from the seed, so it needs no remotes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

ReplicatedStorage:WaitForChild("Shared")
local RuinTypes = require(ReplicatedStorage.Shared.RuinTypes)
local RaidConfig = require(ReplicatedStorage.Shared.Config.Raid)
local RuinGrid = require(ReplicatedStorage.Shared.Ruin.RuinGrid)
local UnravelingSchedule = require(ReplicatedStorage.Shared.Ruin.UnravelingSchedule)
local Theme = require(ReplicatedStorage.Shared.UI.Theme)
local Ornament = require(ReplicatedStorage.Shared.UI.Ornament)

type Schedule = RuinTypes.UnravelingSchedule

local DANGER_COLOR = Color3.fromRGB(255, 70, 60)
local CALM_COLOR = Theme.Colors.Title

local UnravelingController = {
	Priority = 50,
}

local gui: ScreenGui? = nil
local timerLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local vignette: Frame? = nil
local cachedSeed: number? = nil
local cachedSchedule: Schedule? = nil

local function formatTime(seconds: number): string
	local s = math.max(0, math.ceil(seconds))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function makeLabel(name: string, y: number, height: number, textSize: number, parent: Instance): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.AnchorPoint = Vector2.new(0.5, 0)
	label.Position = UDim2.new(0.5, 0, 0, y)
	label.Size = UDim2.new(0, 420, 0, height)
	label.BackgroundTransparency = 1
	label.FontFace = Theme.Fonts.Bold
	label.TextSize = textSize
	label.TextColor3 = CALM_COLOR
	label.TextStrokeTransparency = 0.4
	label.Text = ""
	label.Parent = parent
	return label
end

local function getSchedule(ruin: Instance): Schedule?
	local seed = ruin:GetAttribute("UnravelSeed")
	if type(seed) ~= "number" then
		return nil
	end
	if seed ~= cachedSeed then
		cachedSeed = seed
		cachedSchedule = UnravelingSchedule.build(seed, RaidConfig)
	end
	return cachedSchedule
end

-- Is the local character standing in a room that's currently warned?
local function inWarnedRoom(ruin: Instance): boolean
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false
	end
	local size = ruin:GetAttribute("GridSize")
	local cellSize = ruin:GetAttribute("CellSize")
	local ox, oz = ruin:GetAttribute("OriginX"), ruin:GetAttribute("OriginZ")
	if type(size) ~= "number" or type(cellSize) ~= "number" or type(ox) ~= "number" or type(oz) ~= "number" then
		return false
	end
	local index = RuinGrid.cellIndexAtOffset(root.Position.X - ox, root.Position.Z - oz, size, cellSize)
	if not index then
		return false
	end
	if ruin:GetAttribute("RuinState") == "Warning" then
		return true
	end
	local x, y = RuinGrid.coords(index, size)
	local wing = RuinGrid.wingOf(x, y, size)
	return wing ~= nil and ruin:GetAttribute(`Wing_{wing}`) == "Warning"
end

function UnravelingController.Init(_self: any)
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")

	local screen = Instance.new("ScreenGui")
	screen.Name = "UnravelingHUD"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.Enabled = false

	local edge = Instance.new("Frame")
	edge.Name = "Vignette"
	-- The stroke is drawn outside the frame, so inset the frame by its thickness.
	edge.Position = UDim2.fromOffset(28, 28)
	edge.Size = UDim2.new(1, -56, 1, -56)
	edge.BackgroundTransparency = 1
	edge.BorderSizePixel = 0
	local stroke = Instance.new("UIStroke")
	stroke.Color = DANGER_COLOR
	stroke.Thickness = 28
	stroke.Transparency = 1
	stroke.Parent = edge
	edge.Parent = screen

	-- The raid clock sits on a small framed plaque.
	local plaque = Instance.new("Frame")
	plaque.Name = "TimerPlaque"
	plaque.AnchorPoint = Vector2.new(0.5, 0)
	plaque.Position = UDim2.new(0.5, 0, 0, 42)
	plaque.Size = UDim2.fromOffset(128, 44)
	plaque.BackgroundColor3 = Theme.Colors.Panel
	plaque.BackgroundTransparency = 0.12
	plaque.Parent = screen
	Ornament.panel(plaque, { Small = true })
	timerLabel = makeLabel("Timer", 44, 40, 30, screen)
	timerLabel.FontFace = Theme.Fonts.Title
	timerLabel.ZIndex = 2
	statusLabel = makeLabel("Status", 90, 24, 16, screen)
	vignette = edge
	screen.Parent = playerGui
	gui = screen
end

function UnravelingController.Start(_self: any)
	RunService:BindToRenderStep("ArcaneUnravelingHUD", Enum.RenderPriority.Camera.Value + 1, function()
		local screen, timer, status, edge = gui, timerLabel, statusLabel, vignette
		if not (screen and timer and status and edge) then
			return
		end
		local ruin = Workspace:FindFirstChild("Ruin")
		local start = ruin and ruin:GetAttribute("RaidStartServerTime")
		local schedule = ruin and getSchedule(ruin)
		-- Wizards waiting in the Tower see MatchController's banner instead.
		local inRaid = Players.LocalPlayer:GetAttribute("InRaid") ~= false
		if not (ruin and type(start) == "number" and schedule and inRaid) then
			screen.Enabled = false
			return
		end
		screen.Enabled = true

		local scaleAttr = ruin:GetAttribute("TimeScale")
		local scale = if type(scaleAttr) == "number" then scaleAttr else 1
		local t = (Workspace:GetServerTimeNow() - start) * scale
		timer.Text = formatTime(schedule.duration - t)

		-- Status: a collapse inside its warning window beats the portal countdown.
		local nextCollapse = UnravelingSchedule.nextEvent(schedule, t, function(event)
			return event.kind == "WingCollapse" or event.kind == "RuinCollapse"
		end)
		local warning = nextCollapse ~= nil and nextCollapse.time - t <= RaidConfig.WarningLead
		if nextCollapse and warning then
			status.Text = `{UnravelingSchedule.describe(nextCollapse)} in {formatTime(nextCollapse.time - t)}`
			status.TextColor3 = DANGER_COLOR
		elseif t < RaidConfig.FinalPortalTime then
			status.Text = `Final portal opens in {formatTime(RaidConfig.FinalPortalTime - t)}`
			status.TextColor3 = CALM_COLOR
		elseif t < schedule.duration then
			status.Text = "Final portal is open in the Sanctum"
			status.TextColor3 = Color3.fromRGB(200, 150, 255)
		else
			status.Text = "The ruin has collapsed"
			status.TextColor3 = DANGER_COLOR
		end
		timer.TextColor3 = if warning then DANGER_COLOR else CALM_COLOR

		-- Danger feedback while standing in a warned room.
		local stroke = edge:FindFirstChildOfClass("UIStroke")
		if inWarnedRoom(ruin) then
			local pulse = 0.5 + 0.5 * math.sin(os.clock() * 6)
			if stroke then
				stroke.Transparency = 0.35 + 0.4 * pulse
			end
			local camera = Workspace.CurrentCamera
			local s = RaidConfig.RumbleIntensity
			camera.CFrame *= CFrame.Angles((math.random() - 0.5) * 2 * s, (math.random() - 0.5) * 2 * s, 0)
		elseif stroke then
			stroke.Transparency = 1
		end
	end)
end

return UnravelingController
