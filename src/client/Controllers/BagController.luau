--!strict
--[[
	BagController: the player's view of their raid bag and Resonance
	(design doc: "Show the player their own tier on the HUD so the risk is
	always visible"; Tab for the bag).

	- Resonance badge (top-left, always on): tier, Resonance total, progress to
	  the next tier, bag slots used.
	- Tier banner when the tier changes, and pickup toasts.
	- Tab opens the bag: 8 slots, item details, Use (potions) and Drop. The mouse
	  is freed while it's open.

	Everything shown comes from the server ("BagChanged"); the client only asks
	("BagAction") and never decides what's in the bag.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local LootTypes = require(Shared.LootTypes)
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local SpellsConfig = require(Shared.Config.Spells)
local Bag = require(Shared.Loot.Bag)
local Resonance = require(Shared.Loot.Resonance)
local InputController = require(script.Parent.InputController)
local CameraController = require(script.Parent.CameraController)

type BagItem = LootTypes.BagItem
type BagSlots = LootTypes.BagSlots
type BagNotice = LootTypes.BagNotice
type TierId = LootTypes.TierId

local player = Players.LocalPlayer

local BagController = {
	Priority = 20,
	Changed = Signal.new() :: Signal.Signal<BagSlots, number, TierId>,
}

local COLORS = {
	Panel = Color3.fromRGB(18, 16, 26),
	Slot = Color3.fromRGB(34, 30, 46),
	SlotEdge = Color3.fromRGB(80, 72, 106),
	Selected = Color3.fromRGB(240, 220, 140),
	Text = Color3.fromRGB(235, 230, 245),
	Dim = Color3.fromRGB(160, 154, 180),
	Fail = Color3.fromRGB(255, 80, 80),
	Button = Color3.fromRGB(70, 60, 110),
}

local slots: BagSlots = Bag.snapshot(Bag.new(ItemsConfig.BagSlots))
local resonance = 0
local tierId: TierId = "Dim"
local synced = false
local selected: number? = nil
local bagOpen = false
local bagAction: RemoteEvent

-- GUI refs
local badge: Frame
local badgeStroke: UIStroke
local tierLabel: TextLabel
local valueLabel: TextLabel
local meterFill: Frame
local bagLabel: TextLabel
local banner: Frame
local bannerTitle: TextLabel
local bannerHint: TextLabel
local bannerUntil = 0
local toastList: Frame
local panel: Frame
local panelTitle: TextLabel
local slotButtons: { TextButton } = {}
local detailName: TextLabel
local detailText: TextLabel
local useButton: TextButton
local dropButton: TextButton

-- Names ------------------------------------------------------------------------

local function rarityColor(item: BagItem): Color3?
	if item.Kind == "Relic" and item.Rarity then
		local def = RelicsConfig.rarity(item.Rarity)
		return if def then def.Color else nil
	end
	return nil
end

function BagController.itemName(item: BagItem): string
	if item.Kind == "Relic" then
		return `{item.Rarity or "Unknown"} Relic`
	elseif item.Kind == "SpellPage" then
		local spell = if item.SpellId then SpellsConfig.get(item.SpellId) else nil
		return `Page: {if spell then spell.DisplayName else "?"}`
	end
	local def = ItemsConfig.get(item.Kind)
	return if def then def.DisplayName else item.Kind
end

local function itemColor(item: BagItem): Color3
	local def = ItemsConfig.get(item.Kind)
	return rarityColor(item) or (if def then def.Color else COLORS.Text)
end

-- GUI helpers --------------------------------------------------------------------

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function text(parent: Instance, value: string, size: number, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = font or Enum.Font.GothamBold
	l.TextColor3 = COLORS.Text
	l.TextSize = size
	l.Text = value
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = UDim2.new(1, 0, 0, size + 4)
	l.Parent = parent
	return l
end

local function button(parent: Instance, value: string): TextButton
	local b = Instance.new("TextButton")
	b.Name = `{value}Button`
	b.AutoButtonColor = true
	b.BackgroundColor3 = COLORS.Button
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = COLORS.Text
	b.TextSize = 14
	b.Text = value
	b.Parent = parent
	corner(b, 6)
	return b
end

-- Badge, banner and toasts ---------------------------------------------------------

local function buildBadge(gui: ScreenGui)
	badge = Instance.new("Frame")
	badge.Name = "ResonanceBadge"
	badge.Position = UDim2.fromOffset(10, 118) -- under the raid timer and its status line
	badge.Size = UDim2.fromOffset(150, 86)
	badge.BackgroundColor3 = COLORS.Panel
	badge.BackgroundTransparency = 0.2
	badge.Parent = gui
	corner(badge, 8)
	badgeStroke = Instance.new("UIStroke")
	badgeStroke.Thickness = 2
	badgeStroke.Parent = badge
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 8)
	pad.PaddingRight = UDim.new(0, 8)
	pad.PaddingTop = UDim.new(0, 5)
	pad.Parent = badge
	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 1)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = badge

	local caption = text(badge, "RESONANCE", 10)
	caption.TextColor3 = COLORS.Dim
	caption.LayoutOrder = 1
	tierLabel = text(badge, "DIM", 20, Enum.Font.GothamBlack)
	tierLabel.LayoutOrder = 2
	valueLabel = text(badge, "0", 11, Enum.Font.Gotham)
	valueLabel.LayoutOrder = 3

	local meter = Instance.new("Frame")
	meter.Name = "Meter"
	meter.LayoutOrder = 4
	meter.Size = UDim2.new(1, 0, 0, 4)
	meter.BackgroundColor3 = Color3.fromRGB(50, 46, 64)
	meter.BorderSizePixel = 0
	meter.Parent = badge
	corner(meter, 2)
	meterFill = Instance.new("Frame")
	meterFill.Size = UDim2.fromScale(0, 1)
	meterFill.BorderSizePixel = 0
	meterFill.Parent = meter
	corner(meterFill, 2)

	bagLabel = text(badge, "Bag 0/8  [Tab]", 11, Enum.Font.Gotham)
	bagLabel.TextColor3 = COLORS.Dim
	bagLabel.LayoutOrder = 5
end

local function buildBanner(gui: ScreenGui)
	banner = Instance.new("Frame")
	banner.Name = "TierBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.fromScale(0.5, 0.32)
	banner.Size = UDim2.new(1, -20, 0, 60)
	banner.BackgroundTransparency = 1
	banner.Visible = false
	banner.Parent = gui
	bannerTitle = text(banner, "", 30, Enum.Font.GothamBlack)
	bannerTitle.TextXAlignment = Enum.TextXAlignment.Center
	bannerTitle.TextStrokeTransparency = 0.3
	bannerHint = text(banner, "", 14)
	bannerHint.TextXAlignment = Enum.TextXAlignment.Center
	bannerHint.Position = UDim2.fromOffset(0, 36)
	bannerHint.TextStrokeTransparency = 0.4
end

local function buildToasts(gui: ScreenGui)
	toastList = Instance.new("Frame")
	toastList.Name = "LootToasts"
	toastList.AnchorPoint = Vector2.new(0.5, 1)
	toastList.Position = UDim2.new(0.5, 0, 1, -192) -- above the HUD's cast-fail message
	toastList.Size = UDim2.new(1, -20, 0, 66)
	toastList.BackgroundTransparency = 1
	toastList.Parent = gui
	local list = Instance.new("UIListLayout")
	list.VerticalAlignment = Enum.VerticalAlignment.Bottom
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = toastList
end

local toastOrder = 0
local function toast(message: string, color: Color3)
	toastOrder += 1
	local l = text(toastList, message, 16)
	l.TextXAlignment = Enum.TextXAlignment.Center
	l.TextColor3 = color
	l.TextStrokeTransparency = 0.35
	l.LayoutOrder = toastOrder
	local children = toastList:GetChildren()
	local labels = 0
	for _, child in children do
		if child:IsA("TextLabel") then
			labels += 1
		end
	end
	if labels > 3 then
		local oldest: TextLabel? = nil
		for _, child in children do
			if child:IsA("TextLabel") and (oldest == nil or child.LayoutOrder < oldest.LayoutOrder) then
				oldest = child
			end
		end
		if oldest then
			oldest:Destroy()
		end
	end
	task.delay(2.6, function()
		if l.Parent then
			l:Destroy()
		end
	end)
end

local function showBanner(id: TierId)
	local tier = RelicsConfig.tier(id)
	if not tier then
		return
	end
	bannerTitle.Text = string.upper(tier.DisplayName)
	bannerTitle.TextColor3 = tier.Color
	bannerHint.Text = tier.Hint
	banner.Visible = true
	bannerUntil = os.clock() + 2.5
end

-- Bag panel -----------------------------------------------------------------------

local refreshPanel: () -> ()

local function setOpen(open: boolean)
	bagOpen = open
	panel.Visible = open
	CameraController:SetMouseFree(open)
	if not open then
		selected = nil
	end
	refreshPanel()
end

local function buildPanel(gui: ScreenGui)
	panel = Instance.new("Frame")
	panel.Name = "BagPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.new(1, -16, 0, 300)
	panel.BackgroundColor3 = COLORS.Panel
	panel.BackgroundTransparency = 0.08
	panel.Visible = false
	panel.Parent = gui
	corner(panel, 10)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(360, 300)
	limit.Parent = panel
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 10)
	pad.PaddingRight = UDim.new(0, 10)
	pad.PaddingTop = UDim.new(0, 8)
	pad.Parent = panel

	panelTitle = text(panel, "BAG", 16)
	local hint = text(panel, "Tab to close", 11, Enum.Font.Gotham)
	hint.TextXAlignment = Enum.TextXAlignment.Right
	hint.TextColor3 = COLORS.Dim
	hint.Position = UDim2.fromOffset(0, 3)

	local grid = Instance.new("Frame")
	grid.Name = "Slots"
	grid.Position = UDim2.fromOffset(0, 26)
	grid.Size = UDim2.new(1, 0, 0, 140)
	grid.BackgroundTransparency = 1
	grid.Parent = panel
	local layout = Instance.new("UIGridLayout")
	layout.CellPadding = UDim2.fromOffset(6, 6)
	layout.CellSize = UDim2.new(0.25, -5, 0, 66)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	for i = 1, ItemsConfig.BagSlots do
		local b = Instance.new("TextButton")
		b.Name = `Slot{i}`
		b.LayoutOrder = i
		b.Text = ""
		b.AutoButtonColor = true
		b.BackgroundColor3 = COLORS.Slot
		b.Parent = grid
		corner(b, 6)
		local stroke = Instance.new("UIStroke")
		stroke.Name = "Edge"
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 2
		stroke.Color = COLORS.SlotEdge
		stroke.Parent = b
		local swatch = Instance.new("Frame")
		swatch.Name = "Swatch"
		swatch.Position = UDim2.fromOffset(5, 5)
		swatch.Size = UDim2.fromOffset(14, 14)
		swatch.BorderSizePixel = 0
		swatch.Parent = b
		corner(swatch, 3)
		local name = text(b, "", 10)
		name.Name = "ItemName"
		name.TextWrapped = true
		name.TextXAlignment = Enum.TextXAlignment.Center
		name.TextYAlignment = Enum.TextYAlignment.Bottom
		name.Position = UDim2.new(0, 3, 1, -34)
		name.Size = UDim2.new(1, -6, 0, 30)
		local count = text(b, "", 12)
		count.Name = "Count"
		count.TextXAlignment = Enum.TextXAlignment.Right
		count.Position = UDim2.new(0, 0, 0, 3)
		count.Size = UDim2.new(1, -5, 0, 16)
		b.Activated:Connect(function()
			selected = if selected == i then nil else i
			refreshPanel()
		end)
		slotButtons[i] = b
	end

	local details = Instance.new("Frame")
	details.Name = "Details"
	details.Position = UDim2.fromOffset(0, 172)
	details.Size = UDim2.new(1, 0, 0, 120)
	details.BackgroundTransparency = 1
	details.Parent = panel
	detailName = text(details, "", 15)
	detailText = text(details, "", 12, Enum.Font.Gotham)
	detailText.Position = UDim2.fromOffset(0, 20)
	detailText.Size = UDim2.new(1, 0, 0, 44)
	detailText.TextWrapped = true
	detailText.TextYAlignment = Enum.TextYAlignment.Top
	detailText.TextColor3 = COLORS.Dim

	useButton = button(details, "Use")
	useButton.Position = UDim2.fromOffset(0, 72)
	useButton.Size = UDim2.new(0.5, -4, 0, 30)
	dropButton = button(details, "Drop")
	dropButton.Position = UDim2.new(0.5, 4, 0, 72)
	dropButton.Size = UDim2.new(0.5, -4, 0, 30)
	dropButton.BackgroundColor3 = Color3.fromRGB(110, 50, 60)
	useButton.Activated:Connect(function()
		if selected then
			bagAction:FireServer("Use", selected)
		end
	end)
	dropButton.Activated:Connect(function()
		if selected then
			bagAction:FireServer("Drop", selected)
		end
	end)
end

refreshPanel = function()
	local used = 0
	for i, b in slotButtons do
		local item = slots[i]
		local edge = b:FindFirstChild("Edge") :: UIStroke
		local swatch = b:FindFirstChild("Swatch") :: Frame
		local name = b:FindFirstChild("ItemName") :: TextLabel
		local count = b:FindFirstChild("Count") :: TextLabel
		if item then
			used += 1
			swatch.Visible = true
			swatch.BackgroundColor3 = itemColor(item)
			name.Text = BagController.itemName(item)
			count.Text = if item.Count > 1 then `x{item.Count}` else ""
			edge.Color = if selected == i then COLORS.Selected else (rarityColor(item) or COLORS.SlotEdge)
		else
			swatch.Visible = false
			name.Text = ""
			count.Text = ""
			edge.Color = if selected == i then COLORS.Selected else COLORS.SlotEdge
		end
	end
	panelTitle.Text = `BAG  {used}/{#slots}`

	local item = if selected then slots[selected] else nil
	if item then
		local def = ItemsConfig.get(item.Kind)
		detailName.Text = BagController.itemName(item) .. (if item.Count > 1 then ` x{item.Count}` else "")
		detailName.TextColor3 = itemColor(item)
		local lines = if def then def.Description else ""
		local adds = Bag.itemResonance(item)
		if adds > 0 then
			lines = `+{adds} Resonance. {lines}`
		end
		if item.Kind == "SpellPage" and item.Charges then
			lines = `{item.Charges} charges. {lines}`
		end
		detailText.Text = lines
		useButton.Visible = def ~= nil and def.Usable
		-- Spell Pages aren't used up: Use readies one for key 5 (milestone 7).
		useButton.Text = if item.Kind == "SpellPage" then "Ready (key 5)" else "Use"
		dropButton.Visible = true
	else
		detailName.Text = if used == 0 then "Empty" else "Select an item"
		detailName.TextColor3 = COLORS.Dim
		detailText.Text = ""
		useButton.Visible = false
		dropButton.Visible = false
	end
end

-- Updates ---------------------------------------------------------------------------

local function refreshBadge()
	local tier = Resonance.tierFor(resonance)
	local nextTier = Resonance.nextTier(resonance)
	tierLabel.Text = string.upper(tier.DisplayName)
	tierLabel.TextColor3 = tier.Color
	badgeStroke.Color = tier.Color
	meterFill.BackgroundColor3 = if nextTier then nextTier.Color else tier.Color
	if nextTier then
		valueLabel.Text = `{resonance}  ·  {nextTier.DisplayName} at {nextTier.MinResonance}`
		local span = nextTier.MinResonance - tier.MinResonance
		meterFill.Size = UDim2.fromScale(math.clamp((resonance - tier.MinResonance) / span, 0, 1), 1)
	else
		valueLabel.Text = `{resonance}  ·  max tier`
		meterFill.Size = UDim2.fromScale(1, 1)
	end
	bagLabel.Text = `Bag {Bag.usedSlots({ Slots = slots })}/{#slots}  [Tab]`
end

local function onNotice(notice: BagNotice)
	local item = notice.Item
	local name = if item then BagController.itemName(item) else "item"
	if notice.Kind == "PickedUp" and item then
		local adds = Bag.itemResonance(item)
		local message = if item.Count > 1 then `+{item.Count} {name}` else `+ {name}`
		if adds > 0 then
			message ..= `   +{adds} Resonance`
		end
		toast(message, itemColor(item))
	elseif notice.Kind == "BagFull" then
		toast("Bag full", COLORS.Fail)
	elseif notice.Kind == "Used" then
		toast(`Used {name}`, COLORS.Text)
	elseif notice.Kind == "Dropped" then
		toast(`Dropped {name}`, COLORS.Dim)
	elseif notice.Kind == "Lost" then
		toast("Your bag was lost", COLORS.Fail)
	elseif notice.Kind == "CantUse" then
		toast(`Can't use {name} here`, COLORS.Fail)
	end
end

local function onBagChanged(payload: LootTypes.BagChangedPayload)
	if type(payload) ~= "table" or type(payload.Slots) ~= "table" then
		return
	end
	local previousTier = tierId
	slots = payload.Slots
	resonance = payload.Resonance
	tierId = payload.Tier
	if selected and not slots[selected] then
		selected = nil
	end
	refreshBadge()
	refreshPanel()
	if payload.Notice then
		onNotice(payload.Notice)
	end
	if synced and previousTier ~= tierId then
		showBanner(tierId)
	end
	synced = true
	BagController.Changed:Fire(slots, resonance, tierId)
end

-- Public API -------------------------------------------------------------------------

function BagController:GetSlots(): BagSlots
	return slots
end

function BagController:GetResonance(): (number, TierId)
	return resonance, tierId
end

function BagController:IsOpen(): boolean
	return bagOpen
end

function BagController:SetOpen(open: boolean)
	setOpen(open)
end

-- Same as pressing the panel's buttons; used by playtest scripts.
-- A one-line toast above the HUD (other controllers use it for their notices).
function BagController:Toast(message: string, color: Color3?)
	if toastList then
		toast(message, color or COLORS.Text)
	end
end

function BagController:Request(action: LootTypes.BagActionKind, slot: number?)
	bagAction:FireServer(action, slot)
end

function BagController:Start()
	-- GUESS: Tab is the bag key (DOC), and Roblox's player list also opens on Tab.
	-- Hide the list: it would cover the bag, and in a raid it would also give away
	-- who else is in the ruin.
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.PlayerList, false)
	end)
	local gui = Instance.new("ScreenGui")
	gui.Name = "LootHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling -- children draw over their panels
	gui.DisplayOrder = 5
	gui.Parent = player:WaitForChild("PlayerGui")
	buildBadge(gui)
	buildBanner(gui)
	buildToasts(gui)
	buildPanel(gui)
	refreshBadge()
	refreshPanel()

	bagAction = Net.event("BagAction")
	Net.event("BagChanged").OnClientEvent:Connect(onBagChanged)
	InputController.ToggleBag:Connect(function()
		setOpen(not bagOpen)
	end)
	RunService.RenderStepped:Connect(function()
		if banner.Visible then
			local left = bannerUntil - os.clock()
			if left <= 0 then
				banner.Visible = false
			else
				local alpha = math.clamp(1 - left / 0.6, 0, 1) -- fade over the last 0.6 s
				bannerTitle.TextTransparency = alpha
				bannerHint.TextTransparency = alpha
				bannerTitle.TextStrokeTransparency = 0.3 + 0.7 * alpha
				bannerHint.TextStrokeTransparency = 0.4 + 0.6 * alpha
			end
		end
		-- Blazing makes the badge pulse so the risk can't be missed.
		if tierId == "Blazing" then
			badgeStroke.Thickness = 2 + 1.5 * (0.5 + 0.5 * math.sin(os.clock() * 6))
		else
			badgeStroke.Thickness = 2
		end
	end)
	bagAction:FireServer("Sync")
end

return BagController
