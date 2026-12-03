--!strict
-- Combat HUD: health, ward, mana, the four spell slots with cooldowns, and the
-- crosshair. Frames, fonts and spell icons come from Shared/UI (Theme + Ornament).
-- Resonance tier and the bag live in BagController; the raid timer in UnravelingController.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local Theme = require(ReplicatedStorage.Shared.UI.Theme)
local Ornament = require(ReplicatedStorage.Shared.UI.Ornament)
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
	Track = Color3.fromRGB(10, 8, 14),
	Health = Color3.fromRGB(200, 55, 60),
	Ward = Color3.fromRGB(120, 200, 255),
	Mana = Color3.fromRGB(80, 110, 255),
	Text = Theme.Colors.Text,
	Fail = Color3.fromRGB(255, 70, 70),
}

type Bar = { Fill: Frame, Label: TextLabel }
type Slot = {
	Frame: Frame,
	Name: TextLabel,
	Icon: Frame,
	Shade: Frame,
	Timer: TextLabel,
	Stroke: UIStroke,
	SpellId: string?,
	FlashUntil: number,
}

local healthBar: Bar
-- The slot edge colour the theme gave it, restored after a flash.
local SLOT_EDGE = if Theme.Preset.SlotShape == "Ring" then Theme.Colors.Accent else Theme.Colors.Edge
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
	l.FontFace = Theme.Fonts.Bold
	l.TextColor3 = COLORS.Text
	l.TextSize = size
	l.Text = text
	l.Size = UDim2.fromScale(1, 1)
	l.Parent = parent
	return l
end

local function makeBar(parent: Instance, y: number, color: Color3): Bar
	local back = Instance.new("Frame")
	back.BackgroundColor3 = COLORS.Track
	back.BackgroundTransparency = 0.1
	back.Size = UDim2.new(1, -16, 0, 18)
	back.Position = UDim2.new(0, 8, 0, y)
	back.Parent = parent
	Ornament.bar(back)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.BackgroundColor3 = color
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(1, 1)
	fill.Parent = back
	corner(fill, 3)
	Ornament.fill(fill)
	local text = label(back, "", 13)
	text.ZIndex = 3
	text.TextStrokeTransparency = 0.5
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

local SLOT = 62 -- slot square in pixels
local SLOT_GAP = 10

local function buildSlots(gui: ScreenGui)
	local row = Instance.new("Frame")
	row.Name = "SpellSlots"
	row.AnchorPoint = Vector2.new(0.5, 1)
	row.Position = UDim2.new(0.5, 0, 1, -8)
	row.Size = UDim2.fromOffset(SpellsConfig.SlotCount * (SLOT + SLOT_GAP), SLOT + 26)
	row.BackgroundTransparency = 1
	row.Parent = gui
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, SLOT_GAP)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	-- Narrow windows shrink the row rather than clip the outer slots.
	local scale = Instance.new("UIScale")
	scale.Parent = row
	local camera = workspace.CurrentCamera :: Camera
	local function fit()
		scale.Scale = math.min(1, (camera.ViewportSize.X - 8) / row.Size.X.Offset)
	end
	fit()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fit)

	for i = 1, SpellsConfig.SlotCount do
		-- The holder carries the slot, its key badge and the name underneath.
		local holder = Instance.new("Frame")
		holder.Name = `Slot{i}`
		holder.LayoutOrder = i
		holder.Size = UDim2.fromOffset(SLOT, SLOT + 24)
		holder.BackgroundTransparency = 1
		holder.Parent = row

		local frame = Instance.new("Frame")
		frame.Name = "Frame"
		frame.Size = UDim2.fromOffset(SLOT, SLOT)
		frame.BackgroundColor3 = Theme.Colors.Slot
		frame.BackgroundTransparency = 0.05
		frame.ZIndex = 2
		frame.Parent = holder
		Ornament.slot(frame)
		-- The outer edge flashes red on a failed cast and turns mana-blue when unaffordable.
		local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke

		local icon = Ornament.spellIcon(frame, if Theme.Preset.SlotShape == "Ring" then SLOT - 26 else SLOT - 22, 4)

		local shade = Instance.new("Frame")
		shade.Name = "Cooldown"
		shade.BackgroundColor3 = Color3.new(0, 0, 0)
		shade.BackgroundTransparency = 0.35
		shade.BorderSizePixel = 0
		shade.AnchorPoint = Vector2.new(0, 1)
		shade.Position = UDim2.fromScale(0, 1)
		shade.Size = UDim2.fromScale(1, 0)
		shade.ZIndex = 7
		shade.Parent = icon
		corner(shade, if Theme.Preset.SlotShape == "Ring" then 999 else 4)

		local timer = label(frame, "", 20)
		timer.FontFace = Theme.Fonts.Title
		timer.TextStrokeTransparency = 0.2
		timer.ZIndex = 9

		local badgeAt = if Theme.Preset.SlotShape == "Ring" then UDim2.fromOffset(8, 8) else UDim2.fromOffset(3, 3)
		Ornament.badge(holder, tostring(i), badgeAt, 40)

		local name = label(holder, "", 11)
		name.Size = UDim2.new(1, 16, 0, 16)
		name.Position = UDim2.new(0, -8, 0, SLOT + 5)
		name.TextStrokeTransparency = 0.4
		name.ZIndex = 4

		slots[i] = { Frame = frame, Name = name, Icon = icon, Shade = shade, Timer = timer, Stroke = stroke, SpellId = nil, FlashUntil = 0 }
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
	bars.Position = UDim2.new(0.5, 0, 1, -104)
	bars.Size = UDim2.fromOffset(276, 46)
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
	local barScale = Instance.new("UIScale")
	barScale.Parent = bars
	local camera = workspace.CurrentCamera :: Camera
	local function fitBars()
		barScale.Scale = math.min(1, (camera.ViewportSize.X - 8) / bars.Size.X.Offset)
	end
	fitBars()
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(fitBars)

	buildSlots(gui)

	message = label(gui, "", 18)
	message.AnchorPoint = Vector2.new(0.5, 1)
	message.Position = UDim2.new(0.5, 0, 1, -158)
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
			if slot.SpellId ~= nil then
				slot.SpellId = nil
				Ornament.setSpellIcon(slot.Icon, nil)
			end
			slot.Name.Text = ""
			slot.Timer.Text = ""
			continue
		end
		if slot.SpellId ~= spell.Id then
			slot.SpellId = spell.Id
			Ornament.setSpellIcon(slot.Icon, spell.Id, spell.DisplayName, spell.Vfx.Color)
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
		slot.Icon.BackgroundTransparency = if affordable then 0.1 else 0.55
		if clock < slot.FlashUntil then
			slot.Stroke.Color = COLORS.Fail
		else
			slot.Stroke.Color = if affordable then SLOT_EDGE else COLORS.Mana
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
