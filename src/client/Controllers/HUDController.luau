--!strict
-- Combat HUD: health, ward, mana, the four spell slots with cooldowns, and the
-- crosshair. Built in code (greybox); art pass comes in the polish milestone.
-- Resonance tier and the bag live in BagController; the raid timer in UnravelingController.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local SpellController = require(script.Parent.SpellController)

type CastRejectReason = Types.CastRejectReason

local player = Players.LocalPlayer

local HUDController = {
	Priority = 10,
}

local REASON_TEXT: { [CastRejectReason]: string } = {
	NoMana = "Not enough mana",
	Cooldown = "Not ready",
	Ragdolled = "Knocked down",
	Dead = "Dead",
	Downed = "Downed",
	EmptySlot = "Empty slot",
	RateLimited = "Too fast",
	BadRequest = "Can't cast",
}

local COLORS = {
	Panel = Color3.fromRGB(18, 16, 26),
	Health = Color3.fromRGB(200, 55, 60),
	Ward = Color3.fromRGB(120, 200, 255),
	Mana = Color3.fromRGB(80, 110, 255),
	Text = Color3.fromRGB(235, 230, 245),
	Fail = Color3.fromRGB(255, 70, 70),
}

type Bar = { Fill: Frame, Label: TextLabel }
type Slot = {
	Frame: Frame,
	Name: TextLabel,
	Shade: Frame,
	Timer: TextLabel,
	Stroke: UIStroke,
	FlashUntil: number,
}

local healthBar: Bar
local manaBar: Bar
local wardFill: Frame
local slots: { Slot } = {}
local message: TextLabel
local messageUntil = 0

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, text: string, size: number): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBold
	l.TextColor3 = COLORS.Text
	l.TextSize = size
	l.Text = text
	l.Size = UDim2.fromScale(1, 1)
	l.Parent = parent
	return l
end

local function makeBar(parent: Instance, y: number, color: Color3): Bar
	local back = Instance.new("Frame")
	back.BackgroundColor3 = COLORS.Panel
	back.BackgroundTransparency = 0.2
	back.Size = UDim2.new(0, 260, 0, 20)
	back.Position = UDim2.new(0, 0, 0, y)
	back.Parent = parent
	corner(back, 4)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = back
	corner(fill, 4)
	local text = label(back, "", 14)
	text.ZIndex = 3
	return { Fill = fill, Label = text }
end

local function buildCrosshair(gui: ScreenGui)
	local center = Instance.new("Frame")
	center.Name = "Crosshair"
	center.AnchorPoint = Vector2.new(0.5, 0.5)
	center.Position = UDim2.fromScale(0.5, 0.5)
	center.Size = UDim2.fromOffset(4, 4)
	center.BackgroundColor3 = Color3.new(1, 1, 1)
	center.BorderSizePixel = 0
	center.Parent = gui
	corner(center, 2)
	for _, offset in { Vector2.new(0, -10), Vector2.new(0, 10), Vector2.new(-10, 0), Vector2.new(10, 0) } do
		local mark = Instance.new("Frame")
		mark.AnchorPoint = Vector2.new(0.5, 0.5)
		mark.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
		mark.Size = if offset.X == 0 then UDim2.fromOffset(2, 7) else UDim2.fromOffset(7, 2)
		mark.BackgroundColor3 = Color3.new(1, 1, 1)
		mark.BackgroundTransparency = 0.25
		mark.BorderSizePixel = 0
		mark.Parent = gui
	end
end

local function buildSlots(gui: ScreenGui)
	local row = Instance.new("Frame")
	row.Name = "SpellSlots"
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.Position = UDim2.new(0.5, 0, 1, -24)
	row.Size = UDim2.fromOffset(4 * 76, 72)
	row.BackgroundTransparency = 1
	row.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 8)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.Parent = row

	for i = 1, SpellsConfig.SlotCount do
		local frame = Instance.new("Frame")
		frame.Name = `Slot{i}`
		frame.LayoutOrder = i
		frame.Size = UDim2.fromOffset(68, 68)
		frame.BackgroundColor3 = COLORS.Panel
		frame.BackgroundTransparency = 0.15
		frame.ClipsDescendants = true
		frame.Parent = row
		corner(frame, 8)
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 2
		stroke.Color = Color3.fromRGB(90, 80, 120)
		stroke.Parent = frame

		local key = label(frame, tostring(i), 14)
		key.Size = UDim2.fromOffset(18, 18)
		key.Position = UDim2.fromOffset(4, 2)
		key.TextXAlignment = Enum.TextXAlignment.Left
		key.ZIndex = 4

		local name = label(frame, "", 11)
		name.TextWrapped = true
		name.Size = UDim2.new(1, -6, 0, 30)
		name.Position = UDim2.new(0, 3, 1, -34)
		name.ZIndex = 4

		local shade = Instance.new("Frame")
		shade.Name = "Cooldown"
		shade.BackgroundColor3 = Color3.new(0, 0, 0)
		shade.BackgroundTransparency = 0.35
		shade.BorderSizePixel = 0
		shade.AnchorPoint = Vector2.new(0, 1)
		shade.Position = UDim2.fromScale(0, 1)
		shade.Size = UDim2.fromScale(1, 0)
		shade.ZIndex = 2
		shade.Parent = frame

		local timer = label(frame, "", 20)
		timer.ZIndex = 5

		slots[i] = { Frame = frame, Name = name, Shade = shade, Timer = timer, Stroke = stroke, FlashUntil = 0 }
	end
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "CombatHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true -- so the crosshair sits on the true screen centre (camera aim ray)
	gui.Parent = player:WaitForChild("PlayerGui")

	buildCrosshair(gui)

	local bars = Instance.new("Frame")
	bars.Name = "Vitals"
	bars.BackgroundTransparency = 1
	-- Centred above the spell slots so nothing overlaps on narrow windows.
	bars.AnchorPoint = Vector2.new(0.5, 1)
	bars.Position = UDim2.new(0.5, 0, 1, -108)
	bars.Size = UDim2.fromOffset(260, 48)
	bars.Parent = gui
	healthBar = makeBar(bars, 0, COLORS.Health)
	wardFill = Instance.new("Frame")
	wardFill.Name = "Ward"
	wardFill.BackgroundColor3 = COLORS.Ward
	wardFill.BackgroundTransparency = 0.25
	wardFill.BorderSizePixel = 0
	wardFill.Size = UDim2.fromScale(0, 1)
	wardFill.ZIndex = 2
	wardFill.Parent = healthBar.Fill.Parent
	corner(wardFill, 4)
	manaBar = makeBar(bars, 26, COLORS.Mana)

	buildSlots(gui)

	message = label(gui, "", 18)
	message.AnchorPoint = Vector2.new(0.5, 1)
	message.Position = UDim2.new(0.5, 0, 1, -164)
	message.Size = UDim2.fromOffset(300, 24)
	message.TextColor3 = COLORS.Fail
	message.TextStrokeTransparency = 0.5
end

local function update()
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local health = if humanoid then humanoid.Health else 0
	local maxHealth = if humanoid then humanoid.MaxHealth else SpellsConfig.Health.Max
	healthBar.Fill.Size = UDim2.fromScale(math.clamp(health / maxHealth, 0, 1), 1)

	local wardHP = if character then character:GetAttribute("WardHP") else nil
	if type(wardHP) == "number" and wardHP > 0 then
		wardFill.Visible = true
		wardFill.Size = UDim2.fromScale(math.clamp(wardHP / maxHealth, 0, 1), 1)
		healthBar.Label.Text = `{math.ceil(health)} / {maxHealth}   +{math.ceil(wardHP)} ward`
	else
		wardFill.Visible = false
		healthBar.Label.Text = `{math.ceil(health)} / {maxHealth}`
	end

	local mana, maxMana = SpellController:GetMana()
	manaBar.Fill.Size = UDim2.fromScale(math.clamp(mana / maxMana, 0, 1), 1)
	manaBar.Label.Text = `{math.floor(mana)} / {maxMana}`

	local t = workspace:GetServerTimeNow()
	local clock = os.clock()
	for i, slot in slots do
		local spell = SpellController:GetSpellInSlot(i)
		if not spell then
			slot.Name.Text = ""
			slot.Shade.Size = UDim2.fromScale(1, 1)
			slot.Timer.Text = ""
			continue
		end
		slot.Name.Text = spell.DisplayName
		local remaining = SpellController:GetReadyAt(spell.Id) - t
		if remaining > 0 then
			slot.Shade.Size = UDim2.fromScale(1, math.clamp(remaining / spell.Cooldown, 0, 1))
			slot.Timer.Text = if remaining >= 1 then tostring(math.ceil(remaining)) else string.format("%.1f", remaining)
		else
			slot.Shade.Size = UDim2.fromScale(1, 0)
			slot.Timer.Text = ""
		end
		local affordable = mana >= spell.ManaCost
		slot.Name.TextColor3 = if affordable then COLORS.Text else Color3.fromRGB(120, 130, 200)
		if clock < slot.FlashUntil then
			slot.Stroke.Color = COLORS.Fail
		else
			slot.Stroke.Color = if affordable then Color3.fromRGB(90, 80, 120) else COLORS.Mana
		end
	end

	message.Visible = clock < messageUntil
end

function HUDController:Start()
	build()
	SpellController.CastFailed:Connect(function(slot: number, reason: CastRejectReason)
		local s = slots[slot]
		if s then
			s.FlashUntil = os.clock() + 0.35
		end
		message.Text = REASON_TEXT[reason] or "Can't cast"
		messageUntil = os.clock() + 1.2
	end)
	RunService.RenderStepped:Connect(update)
end

return HUDController
