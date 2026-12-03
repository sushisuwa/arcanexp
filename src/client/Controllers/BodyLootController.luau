--!strict
--[[
	BodyLootController: the panel for a dead wizard's loot bag (design doc: "Anyone
	can open it and take items into their own bag").

	F on a satchel asks the server to open it; the server sends the contents
	("BodyLoot") and this shows them with Take / Take all. Every take is a
	request: the server checks reach and bag space and sends the new contents.
	The mouse is freed while the panel is open.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local LootTypes = require(Shared.LootTypes)
local DeathTypes = require(Shared.DeathTypes)
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local BagController = require(script.Parent.BagController)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)

type BagItem = LootTypes.BagItem

local player = Players.LocalPlayer

local BodyLootController = {
	Priority = 26,
}

local COLORS = {
	Panel = Color3.fromRGB(18, 16, 26),
	Row = Color3.fromRGB(34, 30, 46),
	Edge = Color3.fromRGB(110, 80, 60),
	Text = Color3.fromRGB(235, 230, 245),
	Dim = Color3.fromRGB(160, 154, 180),
	Button = Color3.fromRGB(70, 60, 110),
	Take = Color3.fromRGB(70, 110, 70),
}

local ROW_HEIGHT = 34

local actionRemote: RemoteEvent
local panel: Frame
local title: TextLabel
local list: ScrollingFrame
local openBodyId: number? = nil
local items: { BagItem } = {}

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

local function button(parent: Instance, value: string, color: Color3?): TextButton
	local b = Instance.new("TextButton")
	b.Name = `{string.gsub(value, " ", "")}Button`
	b.AutoButtonColor = true
	b.BackgroundColor3 = color or COLORS.Button
	b.Font = Enum.Font.GothamBold
	b.TextColor3 = COLORS.Text
	b.TextSize = 13
	b.Text = value
	b.Parent = parent
	corner(b, 6)
	return b
end

local function itemColor(item: BagItem): Color3
	if item.Kind == "Relic" and item.Rarity then
		local rarity = RelicsConfig.rarity(item.Rarity)
		if rarity then
			return rarity.Color
		end
	end
	local def = ItemsConfig.get(item.Kind)
	return if def then def.Color else COLORS.Text
end

local function setOpen(open: boolean)
	if panel.Visible == open then
		return
	end
	panel.Visible = open
	if open and BagController:IsOpen() then
		BagController:SetOpen(false) -- one panel at a time on a narrow screen
	end
	-- Keep the mouse free if the bag panel is (still) open.
	CameraController:SetMouseFree(open or BagController:IsOpen())
end

local function close(tellServer: boolean)
	if tellServer and openBodyId then
		actionRemote:FireServer("Close", openBodyId)
	end
	openBodyId = nil
	setOpen(false)
end

local function render()
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for index, item in items do
		local row = Instance.new("Frame")
		row.Name = `Row{index}`
		row.LayoutOrder = index
		row.Size = UDim2.new(1, -6, 0, ROW_HEIGHT)
		row.BackgroundColor3 = COLORS.Row
		row.Parent = list
		corner(row, 6)
		local swatch = Instance.new("Frame")
		swatch.Name = "Swatch"
		swatch.Position = UDim2.fromOffset(8, 10)
		swatch.Size = UDim2.fromOffset(14, 14)
		swatch.BackgroundColor3 = itemColor(item)
		swatch.Parent = row
		corner(swatch, 3)
		local name = text(row, BagController.itemName(item), 13)
		name.Name = "ItemName"
		name.Position = UDim2.fromOffset(30, 0)
		name.Size = UDim2.new(1, -110, 1, 0)
		name.TextTruncate = Enum.TextTruncate.AtEnd
		local extra = if item.Count > 1 then `x{item.Count}` elseif item.Kind == "SpellPage" and item.Charges then `{item.Charges} ch` else ""
		local count = text(row, extra, 12, Enum.Font.Gotham)
		count.Name = "Count"
		count.TextColor3 = COLORS.Dim
		count.TextXAlignment = Enum.TextXAlignment.Right
		count.Position = UDim2.new(1, -112, 0, 0)
		count.Size = UDim2.new(0, 40, 1, 0)
		local take = button(row, "Take", COLORS.Take)
		take.AnchorPoint = Vector2.new(1, 0.5)
		take.Position = UDim2.new(1, -6, 0.5, 0)
		take.Size = UDim2.fromOffset(60, 24)
		take.Activated:Connect(function()
			if openBodyId then
				actionRemote:FireServer("Take", openBodyId, index)
			end
		end)
	end
	list.CanvasSize = UDim2.fromOffset(0, #items * (ROW_HEIGHT + 4))
end

local function onBodyLoot(payload: DeathTypes.BodyLootPayload)
	if payload.Kind == "Close" then
		if openBodyId == payload.BodyId then
			close(false)
		end
		return
	end
	if payload.Kind == "Update" and openBodyId ~= payload.BodyId then
		return
	end
	openBodyId = payload.BodyId
	items = payload.Items or {}
	title.Text = string.upper(payload.Title or "Loot bag")
	render()
	setOpen(true)
end

local function build(gui: ScreenGui)
	panel = Instance.new("Frame")
	panel.Name = "BodyLootPanel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.45)
	panel.Size = UDim2.new(1, -16, 0, 300)
	panel.BackgroundColor3 = COLORS.Panel
	panel.BackgroundTransparency = 0.08
	panel.Visible = false
	panel.Parent = gui
	corner(panel, 10)
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(420, 300)
	limit.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.Edge
	stroke.Thickness = 2
	stroke.Parent = panel
	local pad = Instance.new("UIPadding")
	pad.PaddingLeft = UDim.new(0, 12)
	pad.PaddingRight = UDim.new(0, 12)
	pad.PaddingTop = UDim.new(0, 10)
	pad.PaddingBottom = UDim.new(0, 10)
	pad.Parent = panel

	title = text(panel, "", 16)
	title.Name = "Title"
	local hint = text(panel, "Take what fits in your bag", 11, Enum.Font.Gotham)
	hint.Position = UDim2.fromOffset(0, 22)
	hint.TextColor3 = COLORS.Dim

	list = Instance.new("ScrollingFrame")
	list.Name = "Items"
	list.Position = UDim2.fromOffset(0, 44)
	list.Size = UDim2.new(1, 0, 1, -86)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.CanvasSize = UDim2.new()
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 4)
	layout.Parent = list

	local takeAll = button(panel, "Take all", COLORS.Take)
	takeAll.AnchorPoint = Vector2.new(0, 1)
	takeAll.Position = UDim2.new(0, 0, 1, 0)
	takeAll.Size = UDim2.new(0.5, -4, 0, 32)
	takeAll.Activated:Connect(function()
		if openBodyId then
			actionRemote:FireServer("TakeAll", openBodyId)
		end
	end)
	local closeButton = button(panel, "Close")
	closeButton.AnchorPoint = Vector2.new(1, 1)
	closeButton.Position = UDim2.new(1, 0, 1, 0)
	closeButton.Size = UDim2.new(0.5, -4, 0, 32)
	closeButton.Activated:Connect(function()
		close(true)
	end)
end

function BodyLootController:IsOpen(): boolean
	return openBodyId ~= nil
end

-- Studio playtests (DebugController).
function BodyLootController:GetOpen(): (number?, { BagItem })
	return openBodyId, items
end

function BodyLootController:Request(action: DeathTypes.BodyActionKind, index: number?)
	if openBodyId then
		actionRemote:FireServer(action, openBodyId, index)
		if action == "Close" then
			close(false)
		end
	end
end

function BodyLootController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "BodyLootHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 6
	gui.Parent = player:WaitForChild("PlayerGui")
	build(gui)
	actionRemote = Net.event("BodyAction")
	Net.event("BodyLoot").OnClientEvent:Connect(onBodyLoot)
	-- Tab (the bag key) also closes the loot panel.
	InputController.ToggleBag:Connect(function()
		if openBodyId then
			close(true)
		end
	end)
	player.CharacterAdded:Connect(function()
		close(false)
	end)
end

return BodyLootController
