--!strict
--[[
	TowerUIController: the Tower's station panels (design doc: TowerUIController;
	Tower hub and progression; milestone 8).

	Press F at a station and the server opens its panel ("TowerState" with Open):
	- Stash Chest: every stashed item; equip gear, pack consumables, discard.
	- Identify Altar: your relics and what identifying each costs; a reveal card shows
	  what it really was.
	- Research Desk: known spells, Research Notes, and learning from a page or notes.
	- Loadout Wardrobe: the 4 spell slots (click to cycle), staff core and trinket
	  slots with the soulbound toggle, and the pack for the next raid.

	The panel only shows what the server sent and only asks ("TowerAction"); it closes
	when you walk away. An Aether chip shows your balance while you're in the Tower.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local LootTypes = require(Shared.LootTypes)
local TowerTypes = require(Shared.TowerTypes)
local TowerConfig = require(Shared.Config.Tower)
local RelicsConfig = require(Shared.Config.Relics)
local SpellsConfig = require(Shared.Config.Spells)
local ItemInfo = require(Shared.Tower.ItemInfo)
local StashRules = require(Shared.Tower.StashRules)
local Theme = require(Shared.UI.Theme)
local Ornament = require(Shared.UI.Ornament)
local CameraController = require(script.Parent.CameraController)
local BagController = require(script.Parent.BagController)

type BagItem = LootTypes.BagItem
type StationId = TowerTypes.StationId
type TowerView = TowerTypes.TowerView

local player = Players.LocalPlayer

local TowerUIController = {
	Priority = 40,
}

local COLORS = {
	Panel = Theme.Colors.Panel,
	Section = Theme.Colors.Inset,
	Slot = Theme.Colors.Slot,
	SlotEdge = Theme.Colors.AccentDark,
	Selected = Color3.fromRGB(255, 250, 225),
	Text = Theme.Colors.Text,
	Dim = Theme.Colors.Dim,
	Good = Color3.fromRGB(140, 235, 160),
	Fail = Color3.fromRGB(255, 110, 110),
	Button = Theme.Colors.Button,
	Danger = Theme.Colors.Danger,
	Gold = Theme.Colors.Title,
	Aether = Color3.fromRGB(110, 230, 255),
	Soul = Color3.fromRGB(150, 220, 255),
}

local TITLES: { [StationId]: string } = {
	Stash = "Stash Chest",
	Altar = "Identify Altar",
	Desk = "Research Desk",
	Wardrobe = "Loadout Wardrobe",
}

local view: TowerView = StashRules.view(nil, false)
local openStation: StationId? = nil
local selectedId: number? = nil
local discardArmed: number? = nil
local towerAction: RemoteEvent

-- GUI refs
local gui: ScreenGui
local panel: Frame
local titleLabel: TextLabel
local aetherLabel: TextLabel
local statusLabel: TextLabel
local topSection: Frame
local grid: ScrollingFrame
local gridEmpty: TextLabel
local detailName: TextLabel
local detailText: TextLabel
local buttonA: TextButton
local buttonB: TextButton
local chip: Frame
local chipLabel: TextLabel
local reveal: Frame
local revealFrom: TextLabel
local revealTo: TextLabel
local revealBonus: TextLabel
local revealScale: UIScale

-- GUI helpers ----------------------------------------------------------------------------------

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

-- A coloured edge (rarity, spell, soulbound). Reuses a themed button's edge, dropping its
-- metal gradient, so a frame never ends up with two strokes.
local function stroke(parent: Instance, color: Color3, thickness: number): UIStroke
	local s = parent:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	local metal = s:FindFirstChild("Metal")
	if metal then
		metal:Destroy()
	end
	s.Name = "Edge"
	s.Transparency = 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Color = color
	s.Thickness = thickness
	s.Parent = parent
	return s
end

local function text(parent: Instance, value: string, size: number, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font or Theme.Fonts.Bold
	l.TextColor3 = COLORS.Text
	l.TextSize = size
	l.Text = value
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextWrapped = true
	l.Size = UDim2.new(1, 0, 0, size + 4)
	l.Parent = parent
	return l
end

local function button(parent: Instance, name: string, value: string): TextButton
	local b = Instance.new("TextButton")
	b.Name = name
	b.AutoButtonColor = true
	b.BackgroundColor3 = COLORS.Button
	b.FontFace = Theme.Fonts.Bold
	b.TextColor3 = COLORS.Text
	b.TextSize = 13
	b.TextWrapped = true
	b.Text = value
	b.Parent = parent
	Ornament.button(b)
	return b
end

local function clearChildren(parent: Instance)
	for _, child in parent:GetChildren() do
		if not (child:IsA("UIListLayout") or child:IsA("UIGridLayout") or child:IsA("UIPadding")) then
			child:Destroy()
		end
	end
end

local function spellName(id: string): string
	local def = SpellsConfig.get(id)
	return if def then def.DisplayName else (if id == "" then "Empty" else id)
end

local function spellColor(id: string): Color3
	local def = SpellsConfig.get(id)
	return if def then def.Vfx.Color else COLORS.Dim
end

local function act(action: TowerTypes.TowerActionKind, a: any?, b: any?)
	towerAction:FireServer(action, a, b)
end

-- Station logic -----------------------------------------------------------------------------------

local function itemsFor(station: StationId): { BagItem }
	local list: { BagItem } = {}
	for _, item in view.Stash do
		local show = false
		if station == "Stash" then
			show = true
		elseif station == "Altar" then
			show = item.Kind == "Relic"
		elseif station == "Desk" then
			show = item.Kind == "SpellPage" or item.Kind == "ResearchNotes"
		elseif station == "Wardrobe" then
			show = item.Kind == "StaffCore" or item.Kind == "Trinket" or StashRules.canPack(item.Kind)
		end
		if show then
			table.insert(list, item)
		end
	end
	return list
end

local function findStash(id: number?): BagItem?
	if not id then
		return nil
	end
	for _, item in view.Stash do
		if item.Uid == id then
			return item
		end
	end
	return nil
end

type ActionSpec = { Label: string, Action: TowerTypes.TowerActionKind, Danger: boolean? }

-- The buttons the selected item gets at this station.
local function actionsFor(station: StationId, item: BagItem): { ActionSpec }
	local list: { ActionSpec } = {}
	local gear = item.Kind == "StaffCore" or item.Kind == "Trinket"
	if station == "Altar" and item.Kind == "Relic" then
		local cost = RelicsConfig.IdentifyCost[item.Rarity or "Common"] or 0
		table.insert(list, { Label = `Identify ({cost} Aether)`, Action = "Identify" })
	elseif station == "Desk" and item.Kind == "SpellPage" then
		local known = item.SpellId ~= nil and table.find(view.KnownSpells, item.SpellId) ~= nil
		table.insert(list, { Label = if known then "Already known" else `Study ({TowerConfig.Research.PageAetherCost} Aether)`, Action = "Study" })
	elseif station == "Wardrobe" or station == "Stash" then
		if gear then
			table.insert(list, { Label = "Equip", Action = "Equip" })
		elseif StashRules.canPack(item.Kind) then
			table.insert(list, { Label = "Take into raid", Action = "Pack" })
		end
		if station == "Stash" then
			table.insert(list, { Label = if discardArmed == item.Uid then "Really discard?" else "Discard", Action = "Discard", Danger = true })
		end
	end
	return list
end

-- Top sections ------------------------------------------------------------------------------------

local function sectionLabel(parent: Instance, value: string, order: number): TextLabel
	local l = text(parent, value, 11)
	l.TextColor3 = COLORS.Dim
	l.LayoutOrder = order
	return l
end

local function row(parent: Instance, height: number, order: number): Frame
	local f = Instance.new("Frame")
	f.BackgroundTransparency = 1
	f.Size = UDim2.new(1, 0, 0, height)
	f.LayoutOrder = order
	f.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = f
	return f
end

local function gearBox(parent: Instance, slot: TowerTypes.GearSlot, item: BagItem?, order: number)
	local box = Instance.new("Frame")
	box.Name = `{slot}Slot`
	box.LayoutOrder = order
	box.Size = UDim2.new(0.5, -2, 1, 0)
	box.BackgroundColor3 = COLORS.Slot
	box.Parent = parent
	local soulbound = view.Soulbound == slot
	stroke(box, if soulbound then COLORS.Soul elseif item then ItemInfo.color(item) else COLORS.SlotEdge, if soulbound then 2.5 else 1.5)
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 6)
	pad.PaddingRight = UDim.new(0, 6)
	pad.PaddingTop = UDim.new(0, 4)
	pad.Parent = box
	Ornament.panel(box, { Small = true, KeepStroke = true, Corners = false })
	local caption = text(box, if slot == "Core" then "STAFF CORE" else "TRINKET", 9)
	caption.TextColor3 = COLORS.Dim
	local name = text(box, if item then ItemInfo.name(item) else "None", 11)
	name.Position = UDim2.fromOffset(0, 12)
	name.Size = UDim2.new(1, 0, 0, 26)
	name.TextColor3 = if item then ItemInfo.color(item) else COLORS.Dim
	local bonus = text(box, if item then ItemInfo.describe(item):match("^[^%.]+") or "" else "", 10, Theme.Fonts.Body)
	bonus.Position = UDim2.fromOffset(0, 37)
	bonus.TextColor3 = COLORS.Dim
	if item then
		local bind = button(box, "Soulbind", if soulbound then "Soulbound" else "Soulbind")
		bind.TextSize = 10
		bind.Position = UDim2.new(0, 0, 1, -24)
		bind.Size = UDim2.new(0.62, -2, 0, 20)
		bind.BackgroundColor3 = if soulbound then Color3.fromRGB(40, 90, 120) else COLORS.Button
		bind.Activated:Connect(function()
			act("Soulbind", if soulbound then "" else slot)
		end)
		local off = button(box, "Unequip", "Remove")
		off.TextSize = 10
		off.Position = UDim2.new(0.62, 2, 1, -24)
		off.Size = UDim2.new(0.38, -2, 0, 20)
		off.BackgroundColor3 = COLORS.Danger
		off.Activated:Connect(function()
			act("Unequip", slot)
		end)
	end
end

local function buildWardrobeTop()
	sectionLabel(topSection, "SPELLS  (click a slot to change it)", 1)
	local spells = row(topSection, 40, 2)
	for i = 1, SpellsConfig.SlotCount do
		local id = view.Spells[i] or ""
		local b = button(spells, `Spell{i}`, `{i}  {spellName(id)}`)
		b.LayoutOrder = i
		b.Size = UDim2.new(0.25, -3, 1, 0)
		b.TextSize = 11
		b.BackgroundColor3 = COLORS.Slot
		stroke(b, spellColor(id), 1.5)
		b.Activated:Connect(function()
			act("CycleSpell", i)
		end)
	end
	sectionLabel(topSection, "GEAR  (lost if you die, unless soulbound)", 3)
	local gearRow = row(topSection, 92, 4)
	gearBox(gearRow, "Core", view.Core, 1)
	gearBox(gearRow, "Trinket", view.Trinket, 2)
	sectionLabel(topSection, `PACK FOR THE NEXT RAID  {#view.Pack}/{view.PackSlots}  (click to return)`, 5)
	local packRow = row(topSection, 34, 6)
	for i = 1, view.PackSlots do
		local item = view.Pack[i]
		local b = button(packRow, `Pack{i}`, if item then ItemInfo.name(item) .. (if item.Count > 1 then ` x{item.Count}` else "") else "")
		b.LayoutOrder = i
		b.Size = UDim2.new(0.25, -3, 1, 0)
		b.TextSize = 10
		b.BackgroundColor3 = COLORS.Slot
		stroke(b, if item then ItemInfo.color(item) else COLORS.SlotEdge, 1)
		if item then
			b.Activated:Connect(function()
				act("Unpack", item.Uid)
			end)
		end
	end
	local nothing = view.Core == nil and view.Trinket == nil and #view.Pack == 0
	local hint = text(topSection, if nothing
		then "Taking nothing? You get the free Apprentice Kit: a plain staff and 1 Mana Potion."
		else "Pick gear or potions below to take them in.", 10, Theme.Fonts.Body)
	hint.Size = UDim2.new(1, 0, 0, 26)
	hint.TextColor3 = if nothing then COLORS.Gold else COLORS.Dim
	hint.LayoutOrder = 7
end

local function buildDeskTop()
	local known: { string } = {}
	for _, id in view.KnownSpells do
		table.insert(known, spellName(id))
	end
	sectionLabel(topSection, "KNOWN SPELLS", 1)
	local knownLabel = text(topSection, table.concat(known, ", "), 12)
	knownLabel.Size = UDim2.new(1, 0, 0, 30)
	knownLabel.LayoutOrder = 2
	local notes = 0
	for _, item in view.Stash do
		if item.Kind == "ResearchNotes" then
			notes += item.Count
		end
	end
	local learnable: { string } = {}
	local ids: { string } = {}
	for id in SpellsConfig.Definitions do
		table.insert(ids, id)
	end
	table.sort(ids)
	for _, id in ids do
		if not table.find(view.KnownSpells, id) then
			table.insert(learnable, id)
		end
	end
	sectionLabel(topSection, `RESEARCH NOTES: {notes}  (a spell costs {TowerConfig.Research.NotesCost})`, 3)
	if #learnable == 0 then
		local none = text(topSection, "You know every spell there is to learn. Study pages from rivals once new spells appear.", 11, Theme.Fonts.Body)
		none.Size = UDim2.new(1, 0, 0, 30)
		none.TextColor3 = COLORS.Dim
		none.LayoutOrder = 4
	else
		local learnRow = row(topSection, 34, 4)
		for i, id in learnable do
			if i > 3 then
				break
			end
			local b = button(learnRow, `Learn{id}`, `Learn {spellName(id)}`)
			b.LayoutOrder = i
			b.Size = UDim2.new(1 / 3, -3, 1, 0)
			b.TextSize = 11
			b.BackgroundColor3 = if notes >= TowerConfig.Research.NotesCost then COLORS.Button else COLORS.Slot
			b.Activated:Connect(function()
				act("Research", id)
			end)
		end
	end
	local hint = text(topSection, `Or study a Spell Page below for {TowerConfig.Research.PageAetherCost} Aether.`, 10, Theme.Fonts.Body)
	hint.TextColor3 = COLORS.Dim
	hint.LayoutOrder = 5
end

local function buildAltarTop()
	local costs = RelicsConfig.IdentifyCost
	local l = text(topSection, `Identifying costs Aether by rarity: Common {costs.Common}, Uncommon {costs.Uncommon}, Rare {costs.Rare}, Legendary {costs.Legendary}.`, 11, Theme.Fonts.Body)
	l.Size = UDim2.new(1, 0, 0, 30)
	l.TextColor3 = COLORS.Dim
	l.LayoutOrder = 1
	local l2 = text(topSection, "A relic may be Aether, a staff core, a trinket, research notes, or cursed.", 11, Theme.Fonts.Body)
	l2.Size = UDim2.new(1, 0, 0, 30)
	l2.TextColor3 = COLORS.Dim
	l2.LayoutOrder = 2
end

local function buildStashTop()
	local over = #view.Stash > view.StashSlots
	local l = text(topSection, `{#view.Stash}/{view.StashSlots} slots{if over then "  (over capacity: discard or use items)" else ""}`, 12)
	l.TextColor3 = if over then COLORS.Fail else COLORS.Text
	l.LayoutOrder = 1
	local s = view.Stats
	local l2 = text(topSection, `Raids {s.Raids}  ·  Extracted {s.Extractions}  ·  Died {s.Deaths}  ·  Identified {s.Identified}`, 11, Theme.Fonts.Body)
	l2.TextColor3 = COLORS.Dim
	l2.LayoutOrder = 2
end

-- Refresh ------------------------------------------------------------------------------------------

local refresh: () -> ()

local function refreshDetails()
	local station = openStation
	local item = findStash(selectedId)
	buttonA.Visible = false
	buttonB.Visible = false
	if not (station and item) then
		detailName.Text = if station and #itemsFor(station) == 0 then "" else "Select an item"
		detailName.TextColor3 = COLORS.Dim
		detailText.Text = ""
		return
	end
	detailName.Text = ItemInfo.name(item) .. (if item.Count > 1 then ` x{item.Count}` else "")
	detailName.TextColor3 = ItemInfo.color(item)
	detailText.Text = ItemInfo.describe(item)
	local specs = actionsFor(station, item)
	for i, spec in specs do
		local b = if i == 1 then buttonA else buttonB
		b.Visible = true
		b.Text = spec.Label
		b.BackgroundColor3 = if spec.Danger then COLORS.Danger else COLORS.Button
		b:SetAttribute("Action", spec.Action)
	end
	if #specs == 1 then
		buttonA.Size = UDim2.new(1, 0, 0, 30)
	else
		buttonA.Size = UDim2.new(0.5, -3, 0, 30)
	end
end

local function refreshGrid()
	local station = openStation
	clearChildren(grid)
	if not station then
		return
	end
	local list = itemsFor(station)
	gridEmpty.Visible = #list == 0
	gridEmpty.Text = if station == "Altar"
		then "No relics to identify. Extract with relics to bring them here."
		elseif station == "Desk" then "No Spell Pages or Research Notes in your stash."
		elseif station == "Wardrobe" then "No gear or potions in your stash."
		else "Your stash is empty. Extract with loot to fill it."
	for i, item in list do
		local b = Instance.new("TextButton")
		b.Name = `Item{i}`
		b.LayoutOrder = i
		b.Text = ""
		b.AutoButtonColor = true
		b.BackgroundColor3 = COLORS.Slot
		b.Parent = grid
		local edge = stroke(b, if selectedId == item.Uid then COLORS.Selected else (ItemInfo.rarityColor(item) or COLORS.SlotEdge), 2)
		edge.Thickness = if selectedId == item.Uid then 2.5 else 1.5
		Ornament.panel(b, { Small = true, KeepStroke = true, Corners = false })
		local swatch = Instance.new("Frame")
		swatch.Position = UDim2.fromOffset(6, 6)
		swatch.Size = UDim2.fromOffset(12, 12)
		swatch.BorderSizePixel = 0
		swatch.BackgroundColor3 = ItemInfo.color(item)
		swatch.Parent = b
		corner(swatch, 3)
		local name = text(b, ItemInfo.name(item), 9)
		name.TextXAlignment = Enum.TextXAlignment.Center
		name.TextYAlignment = Enum.TextYAlignment.Bottom
		name.Position = UDim2.new(0, 2, 1, -30)
		name.Size = UDim2.new(1, -4, 0, 28)
		if item.Count > 1 then
			local count = text(b, `x{item.Count}`, 11)
			count.TextXAlignment = Enum.TextXAlignment.Right
			count.Position = UDim2.fromOffset(0, 4)
			count.Size = UDim2.new(1, -6, 0, 14)
		end
		b.Activated:Connect(function()
			selectedId = if selectedId == item.Uid then nil else item.Uid
			if discardArmed ~= selectedId then
				discardArmed = nil
			end
			refresh()
		end)
	end
end

local function refreshTop()
	clearChildren(topSection)
	local station = openStation
	if station == "Wardrobe" then
		buildWardrobeTop()
	elseif station == "Desk" then
		buildDeskTop()
	elseif station == "Altar" then
		buildAltarTop()
	elseif station == "Stash" then
		buildStashTop()
	end
end

refresh = function()
	aetherLabel.Text = `{view.Aether} Aether`
	chipLabel.Text = `{view.Aether} Aether  ·  Stash {#view.Stash}/{view.StashSlots}`
	chip.Visible = view.Loaded and not view.InRaid and openStation == nil
	if not openStation then
		return
	end
	titleLabel.Text = TITLES[openStation :: StationId]
	if selectedId and not findStash(selectedId) then
		selectedId = nil
	end
	refreshTop()
	refreshGrid()
	refreshDetails()
end

local function setOpen(station: StationId?)
	openStation = station
	panel.Visible = station ~= nil
	CameraController:SetMouseFree(station ~= nil)
	selectedId = nil
	discardArmed = nil
	statusLabel.Text = ""
	refresh()
end

local function status(message: string, color: Color3)
	statusLabel.Text = message
	statusLabel.TextColor3 = color
end

-- Identify reveal --------------------------------------------------------------------------------------

local function showReveal(notice: TowerTypes.TowerNotice)
	local relic = notice.Relic
	if not relic then
		return
	end
	revealFrom.Text = `{string.upper(relic.Rarity or "")} RELIC`
	revealFrom.TextColor3 = ItemInfo.color(relic)
	local kind = notice.IdentityKind
	local item = notice.Item
	if item then
		revealTo.Text = if item.Kind == "ResearchNotes" then `Research Notes x{item.Count}` else ItemInfo.name(item)
		revealTo.TextColor3 = ItemInfo.color(item)
		revealBonus.Text = if item.Kind == "ResearchNotes"
			then "For learning spells at the Research Desk"
			else (ItemInfo.describe(item):match("^[^%.]+") or "")
	elseif kind == "Cursed" then
		revealTo.Text = "CURSED"
		revealTo.TextColor3 = Color3.fromRGB(200, 70, 120)
		revealBonus.Text = notice.Text
	else
		revealTo.Text = "Aether"
		revealTo.TextColor3 = COLORS.Aether
		revealBonus.Text = notice.Text
	end
	reveal.Visible = true
	revealScale.Scale = 0.4
	TweenService:Create(revealScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	local shownAt = os.clock()
	reveal:SetAttribute("ShownAt", shownAt)
	task.delay(3.2, function()
		if reveal:GetAttribute("ShownAt") == shownAt then
			reveal.Visible = false
		end
	end)
end

-- Building -------------------------------------------------------------------------------------------

local function buildPanel()
	panel = Instance.new("Frame")
	panel.Name = "TowerPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.new(1, -16, 1, -80)
	panel.BackgroundColor3 = COLORS.Panel
	panel.BackgroundTransparency = 0.03
	panel.Visible = false
	panel.Parent = gui
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(380, 600)
	limit.Parent = panel
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.Parent = panel
	Ornament.panel(panel)

	titleLabel = text(panel, "", 22, Theme.Fonts.Title)
	titleLabel.TextColor3 = COLORS.Gold
	titleLabel.Size = UDim2.new(1, -30, 0, 24)
	local rule = Ornament.divider(panel)
	rule.Position = UDim2.fromOffset(0, 24)
	local close = button(panel, "Close", "X")
	close.AnchorPoint = Vector2.new(1, 0)
	close.Position = UDim2.new(1, -6, 0, 1)
	close.Size = UDim2.fromOffset(24, 22)
	close.BackgroundColor3 = COLORS.Danger
	close.Activated:Connect(function()
		setOpen(nil)
	end)
	aetherLabel = text(panel, "", 13)
	aetherLabel.TextColor3 = COLORS.Aether
	aetherLabel.Position = UDim2.fromOffset(0, 38)
	statusLabel = text(panel, "", 11)
	statusLabel.Position = UDim2.fromOffset(0, 56)
	statusLabel.Size = UDim2.new(1, 0, 0, 28)
	statusLabel.TextYAlignment = Enum.TextYAlignment.Top

	-- The body scrolls as one column on short screens.
	local body = Instance.new("ScrollingFrame")
	body.Name = "Body"
	body.Position = UDim2.fromOffset(0, 86)
	body.Size = UDim2.new(1, 0, 1, -86)
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.ScrollBarThickness = 4
	body.CanvasSize = UDim2.new()
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.Parent = panel
	-- Room for the sections' outer edges, which the ScrollingFrame would clip.
	local bodyPad = Instance.new("UIPadding")
	bodyPad.PaddingTop = UDim.new(0, 3)
	bodyPad.PaddingLeft = UDim.new(0, 3)
	bodyPad.PaddingBottom = UDim.new(0, 3)
	bodyPad.Parent = body
	local bodyList = Instance.new("UIListLayout")
	bodyList.Padding = UDim.new(0, 6)
	bodyList.SortOrder = Enum.SortOrder.LayoutOrder
	bodyList.Parent = body

	topSection = Instance.new("Frame")
	topSection.Name = "Top"
	topSection.LayoutOrder = 1
	topSection.BackgroundColor3 = COLORS.Section
	topSection.Size = UDim2.new(1, -6, 0, 0)
	topSection.AutomaticSize = Enum.AutomaticSize.Y
	topSection.Parent = body
	local topPad = Instance.new("UIPadding")
	topPad.PaddingLeft = UDim.new(0, 8)
	topPad.PaddingRight = UDim.new(0, 8)
	topPad.PaddingTop = UDim.new(0, 7)
	topPad.PaddingBottom = UDim.new(0, 8)
	topPad.Parent = topSection
	Ornament.panel(topSection, { Small = true })
	local topList = Instance.new("UIListLayout")
	topList.Padding = UDim.new(0, 3)
	topList.SortOrder = Enum.SortOrder.LayoutOrder
	topList.Parent = topSection

	local gridHolder = Instance.new("Frame")
	gridHolder.Name = "GridHolder"
	gridHolder.LayoutOrder = 2
	gridHolder.BackgroundTransparency = 1
	gridHolder.Size = UDim2.new(1, -6, 0, 0)
	gridHolder.AutomaticSize = Enum.AutomaticSize.Y
	gridHolder.Parent = body
	grid = Instance.new("ScrollingFrame") -- a plain frame would do; kept scrollable for huge stashes
	grid.Name = "Items"
	grid.BackgroundTransparency = 1
	grid.BorderSizePixel = 0
	grid.ScrollingEnabled = false
	grid.ScrollBarThickness = 0
	grid.Size = UDim2.new(1, 0, 0, 0)
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.CanvasSize = UDim2.new()
	grid.Parent = gridHolder
	-- A ScrollingFrame clips its children, so leave room for the cells' outer edges.
	local gridPad = Instance.new("UIPadding")
	gridPad.PaddingTop = UDim.new(0, 3)
	gridPad.PaddingBottom = UDim.new(0, 3)
	gridPad.PaddingLeft = UDim.new(0, 3)
	gridPad.PaddingRight = UDim.new(0, 3)
	gridPad.Parent = grid
	local layout = Instance.new("UIGridLayout")
	layout.CellPadding = UDim2.fromOffset(5, 5)
	layout.CellSize = UDim2.new(0.25, -4, 0, 58)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid
	gridEmpty = text(gridHolder, "", 12, Theme.Fonts.Body)
	gridEmpty.TextColor3 = COLORS.Dim
	gridEmpty.Size = UDim2.new(1, 0, 0, 34)

	local details = Instance.new("Frame")
	details.Name = "Details"
	details.LayoutOrder = 3
	details.BackgroundColor3 = COLORS.Section
	details.Size = UDim2.new(1, -6, 0, 114)
	details.Parent = body
	local dPad = Instance.new("UIPadding")
	dPad.PaddingLeft = UDim.new(0, 8)
	dPad.PaddingRight = UDim.new(0, 8)
	dPad.PaddingTop = UDim.new(0, 7)
	dPad.Parent = details
	Ornament.panel(details, { Small = true })
	detailName = text(details, "", 14)
	detailText = text(details, "", 11, Theme.Fonts.Body)
	detailText.Position = UDim2.fromOffset(0, 19)
	detailText.Size = UDim2.new(1, 0, 0, 44)
	detailText.TextYAlignment = Enum.TextYAlignment.Top
	detailText.TextColor3 = COLORS.Dim
	buttonA = button(details, "ActionA", "")
	buttonA.Position = UDim2.fromOffset(0, 70)
	buttonA.Size = UDim2.new(0.5, -3, 0, 30)
	buttonB = button(details, "ActionB", "")
	buttonB.Position = UDim2.new(0.5, 3, 0, 70)
	buttonB.Size = UDim2.new(0.5, -3, 0, 30)
	for _, b in { buttonA, buttonB } do
		b.Activated:Connect(function()
			local action = b:GetAttribute("Action")
			local item = findStash(selectedId)
			if type(action) ~= "string" or not item then
				return
			end
			if action == "Discard" and discardArmed ~= item.Uid then
				discardArmed = item.Uid -- the second click discards
				refreshDetails()
				return
			end
			discardArmed = nil
			act(action :: any, item.Uid)
		end)
	end
end

local function buildChip()
	chip = Instance.new("Frame")
	chip.Name = "AetherChip"
	-- Top left, under the Resonance badge, so it never covers the banner in the middle.
	chip.Position = UDim2.fromOffset(10, 210)
	chip.Size = UDim2.fromOffset(170, 24)
	chip.BackgroundColor3 = COLORS.Panel
	chip.BackgroundTransparency = 0.08
	chip.Visible = false
	-- Its own layer under the other HUDs (DisplayOrder 3), so raid result cards cover it.
	local layer = Instance.new("ScreenGui")
	layer.Name = "AetherChipUI"
	layer.ResetOnSpawn = false
	layer.IgnoreGuiInset = true
	layer.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	layer.DisplayOrder = 3
	layer.Parent = gui.Parent
	chip.Parent = layer
	stroke(chip, COLORS.Aether, 1)
	Ornament.panel(chip, { Small = true, KeepStroke = true, Corners = false })
	chipLabel = text(chip, "", 11)
	chipLabel.TextColor3 = COLORS.Aether
	chipLabel.TextXAlignment = Enum.TextXAlignment.Center
	chipLabel.Size = UDim2.fromScale(1, 1)
end

local function buildReveal()
	reveal = Instance.new("Frame")
	reveal.Name = "IdentifyReveal"
	reveal.AnchorPoint = Vector2.new(0.5, 0.5)
	reveal.Position = UDim2.fromScale(0.5, 0.3)
	reveal.Size = UDim2.new(1, -30, 0, 120)
	reveal.BackgroundColor3 = COLORS.Panel
	reveal.BackgroundTransparency = 0.02
	reveal.Visible = false
	reveal.ZIndex = 10
	reveal.Parent = gui
	Ornament.panel(reveal)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(340, 120)
	limit.Parent = reveal
	revealScale = Instance.new("UIScale")
	revealScale.Parent = reveal
	revealFrom = text(reveal, "", 13)
	revealFrom.TextXAlignment = Enum.TextXAlignment.Center
	revealFrom.Position = UDim2.fromOffset(0, 10)
	revealFrom.ZIndex = 11
	local arrow = text(reveal, "is revealed as", 11, Theme.Fonts.Body)
	arrow.TextXAlignment = Enum.TextXAlignment.Center
	arrow.TextColor3 = COLORS.Dim
	arrow.Position = UDim2.fromOffset(0, 28)
	arrow.ZIndex = 11
	revealTo = text(reveal, "", 24, Theme.Fonts.Title)
	revealTo.TextXAlignment = Enum.TextXAlignment.Center
	revealTo.Position = UDim2.fromOffset(8, 46)
	revealTo.Size = UDim2.new(1, -16, 0, 28)
	-- Long names ("Legendary Wellspring Locket") shrink to fit instead of clipping.
	revealTo.TextWrapped = false
	revealTo.TextScaled = true
	local fit = Instance.new("UITextSizeConstraint")
	fit.MaxTextSize = 24
	fit.Parent = revealTo
	revealTo.TextStrokeTransparency = 0.5
	revealTo.ZIndex = 11
	revealBonus = text(reveal, "", 13)
	revealBonus.TextXAlignment = Enum.TextXAlignment.Center
	revealBonus.Position = UDim2.fromOffset(6, 80)
	revealBonus.Size = UDim2.new(1, -12, 0, 32)
	revealBonus.ZIndex = 11
end

-- Events ------------------------------------------------------------------------------------------------

local function onTowerState(payload: TowerTypes.TowerStatePayload)
	view = payload.View
	if view.InRaid and openStation then
		setOpen(nil)
	end
	if payload.Open then
		setOpen(payload.Open)
	else
		refresh()
	end
	local notice = payload.Notice
	if not notice or notice.Text == "" then
		return
	end
	local good = notice.Kind ~= "Error" and notice.Kind ~= "Lost"
	if openStation then
		status(notice.Text, if good then COLORS.Good else COLORS.Fail)
	end
	if notice.Kind == "Identified" then
		showReveal(notice)
	elseif notice.Kind == "Kit" or notice.Kind == "Lost" or notice.Kind == "Extracted" or (not openStation and notice.Kind ~= "Error") then
		BagController:Toast(notice.Text, if good then COLORS.Good else COLORS.Fail)
	end
end

-- Where a station stands, for the walk-away check.
local function stationPosition(id: StationId): Vector3?
	local hall = Workspace:FindFirstChild("Tower")
	local model = hall and hall:FindFirstChild(`Station_{id}`)
	return if model and model:IsA("Model") then model:GetPivot().Position else nil
end

function TowerUIController:Start()
	gui = Instance.new("ScreenGui")
	gui.Name = "TowerUI"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 8
	gui.Parent = player:WaitForChild("PlayerGui")
	buildPanel()
	buildChip()
	buildReveal()
	refresh()

	towerAction = Net.event("TowerAction")
	Net.event("TowerState").OnClientEvent:Connect(onTowerState)

	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < 0.25 or not openStation then
			return
		end
		elapsed = 0
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local at = stationPosition(openStation :: StationId)
		if root and root:IsA("BasePart") and at and (root.Position - at).Magnitude > TowerConfig.Interact.ActionDistance + 4 then
			setOpen(nil)
		end
	end)
	towerAction:FireServer("Sync")
end

-- Studio debug / tests --------------------------------------------------------------------------------

function TowerUIController:GetView(): TowerView
	return view
end

function TowerUIController:Open(station: StationId?)
	setOpen(station)
end

function TowerUIController:Select(id: number?)
	selectedId = id
	refresh()
end

return TowerUIController
