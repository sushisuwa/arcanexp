--!strict
--[[
	DeathController: what the player sees of death, PvP and page theft (milestone 7).

	- Downed: a red screen with the bleed-out timer while you're down, and a
	  "DOWNED" timer over any downed wizard in view.
	- Revive prompts are only shown to the downed wizard's squad.
	- A column of chips at the top right: the raid mode (PvE raids), spawn
	  protection's countdown, and the Spell Page readied for key 5.
	- Notices from the server ("DeathNotice") as toasts.

	Everything here is cosmetic. The server decides who is down, protected or
	holding which page; this only reads attributes and tags.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local DeathTypes = require(Shared.DeathTypes)
local DeathConfig = require(Shared.Config.Death)
local SpellsConfig = require(Shared.Config.Spells)
local Theme = require(Shared.UI.Theme)
local Ornament = require(Shared.UI.Ornament)
local BagController = require(script.Parent.BagController)
local SpellController = require(script.Parent.SpellController)

local player = Players.LocalPlayer

local DeathController = {
	Priority = 25,
}

local COLORS = {
	Panel = Theme.Colors.Panel,
	Text = Theme.Colors.Text,
	Dim = Theme.Colors.Dim,
	Blood = Color3.fromRGB(200, 40, 50),
	Downed = Color3.fromRGB(255, 90, 90),
	Shield = Color3.fromRGB(140, 210, 255),
	PvE = Color3.fromRGB(150, 240, 170),
	Page = Color3.fromRGB(236, 224, 190),
	Good = Color3.fromRGB(150, 240, 170),
}

local DOWNED_TAG = "DownedWizard"
local PROMPT_TAG = "RevivePrompt"

-- GUI refs
local downedScreen: Frame
local downedTimer: TextLabel
local downedHint: TextLabel
local downedFill: Frame
local modeChip: Frame
local modeText: TextLabel
local protectChip: Frame
local protectText: TextLabel
local pageChip: Frame
local pageName: TextLabel
local pagePips: TextLabel
local pageStroke: UIStroke
local pageFlashUntil = 0

local billboards: { [Model]: BillboardGui } = {}

local function now(): number
	return workspace:GetServerTimeNow()
end

local function corner(parent: Instance, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function label(parent: Instance, value: string, size: number, font: Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.FontFace = font or Theme.Fonts.Bold
	l.TextColor3 = COLORS.Text
	l.TextSize = size
	l.Text = value
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Size = UDim2.new(1, 0, 0, size + 4)
	l.Parent = parent
	return l
end

local function spellName(spellId: unknown): string
	local spell = if type(spellId) == "string" then SpellsConfig.get(spellId) else nil
	return if spell then spell.DisplayName else "?"
end

-- Building -----------------------------------------------------------------------

local function buildDownedScreen(gui: ScreenGui)
	downedScreen = Instance.new("Frame")
	downedScreen.Name = "DownedScreen"
	downedScreen.Size = UDim2.fromScale(1, 1)
	downedScreen.BackgroundColor3 = COLORS.Blood
	downedScreen.BackgroundTransparency = 0.8
	downedScreen.Visible = false
	downedScreen.Parent = gui
	-- Darker edges, like the world closing in.
	local vignette = Instance.new("UIGradient")
	vignette.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 0.7),
		NumberSequenceKeypoint.new(0.7, 0.7),
		NumberSequenceKeypoint.new(1, 0),
	})
	vignette.Rotation = 90
	vignette.Parent = downedScreen

	local box = Instance.new("Frame")
	box.Name = "Box"
	box.AnchorPoint = Vector2.new(0.5, 0.5)
	box.Position = UDim2.fromScale(0.5, 0.36)
	box.Size = UDim2.new(1, -24, 0, 118)
	box.BackgroundColor3 = COLORS.Panel
	box.BackgroundTransparency = 0.08
	box.Parent = downedScreen
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(360, 118)
	limit.Parent = box
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.Downed
	stroke.Thickness = 2
	stroke.Parent = box
	Ornament.panel(box, { KeepStroke = true })

	local title = label(box, "Downed", 32, Theme.Fonts.Title)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextColor3 = COLORS.Downed
	title.Position = UDim2.fromOffset(0, 8)
	downedTimer = label(box, "", 16)
	downedTimer.TextXAlignment = Enum.TextXAlignment.Center
	downedTimer.Position = UDim2.fromOffset(0, 44)
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.new(0, 22, 0, 68)
	track.Size = UDim2.new(1, -44, 0, 8)
	track.BackgroundColor3 = Color3.fromRGB(50, 30, 36)
	track.Parent = box
	Ornament.bar(track)
	downedFill = Instance.new("Frame")
	downedFill.Name = "Fill"
	downedFill.Size = UDim2.fromScale(1, 1)
	downedFill.BackgroundColor3 = COLORS.Downed
	downedFill.Parent = track
	corner(downedFill, 3)
	Ornament.fill(downedFill)
	downedHint = label(box, "", 12, Theme.Fonts.Body)
	downedHint.TextXAlignment = Enum.TextXAlignment.Center
	downedHint.TextWrapped = true
	downedHint.TextColor3 = COLORS.Dim
	downedHint.Position = UDim2.new(0, 10, 0, 82)
	downedHint.Size = UDim2.new(1, -20, 0, 30)
end

local function chip(parent: Instance, name: string, order: number, color: Color3, height: number): (Frame, UIStroke)
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.LayoutOrder = order
	frame.Size = UDim2.fromOffset(124, height)
	frame.BackgroundColor3 = COLORS.Panel
	frame.BackgroundTransparency = 0.08
	frame.Visible = false
	frame.Parent = parent
	local stroke = Instance.new("UIStroke")
	stroke.Color = color
	stroke.Thickness = 2
	stroke.Parent = frame
	-- The outer edge keeps the chip's colour; the theme adds the inner frame.
	Ornament.panel(frame, { Small = true, KeepStroke = true, Corners = height >= 40 })
	return frame, stroke
end

local function buildChips(gui: ScreenGui)
	local column = Instance.new("Frame")
	column.Name = "DeathChips"
	column.AnchorPoint = Vector2.new(1, 0)
	column.Position = UDim2.new(1, -8, 0, 112)
	column.Size = UDim2.fromOffset(124, 200)
	column.BackgroundTransparency = 1
	column.Parent = gui
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.HorizontalAlignment = Enum.HorizontalAlignment.Right
	list.Padding = UDim.new(0, 6)
	list.Parent = column

	modeChip = chip(column, "ModeChip", 1, COLORS.PvE, 26)
	modeText = label(modeChip, "PvE RAID", 13)
	modeText.TextXAlignment = Enum.TextXAlignment.Center
	modeText.TextColor3 = COLORS.PvE
	modeText.Size = UDim2.fromScale(1, 1)

	protectChip = chip(column, "ProtectChip", 2, COLORS.Shield, 40)
	local protectTitle = label(protectChip, "SPAWN PROTECTION", 10)
	protectTitle.TextColor3 = COLORS.Shield
	protectTitle.Position = UDim2.fromOffset(8, 4)
	protectText = label(protectChip, "", 12, Theme.Fonts.Body)
	protectText.Position = UDim2.fromOffset(8, 19)
	protectText.Size = UDim2.new(1, -12, 0, 16)

	local stroke: UIStroke
	pageChip, stroke = chip(column, "PageChip", 3, COLORS.Page, 50)
	pageStroke = stroke
	local key = label(pageChip, "5", 12)
	key.Name = "Key"
	key.Position = UDim2.fromOffset(8, 3)
	key.Size = UDim2.fromOffset(16, 16)
	key.TextColor3 = COLORS.Dim
	local title = label(pageChip, "SPELL PAGE", 10)
	title.Position = UDim2.fromOffset(24, 4)
	title.TextColor3 = COLORS.Page
	pageName = label(pageChip, "", 14)
	pageName.Position = UDim2.fromOffset(8, 18)
	pageName.Size = UDim2.new(1, -12, 0, 16)
	pagePips = label(pageChip, "", 11, Theme.Fonts.Body)
	pagePips.Position = UDim2.fromOffset(8, 34)
	pagePips.Size = UDim2.new(1, -12, 0, 13)
	pagePips.TextColor3 = COLORS.Dim
end

-- Downed billboards over other wizards ---------------------------------------------------

local function torsoOf(model: Model): BasePart?
	local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart")
	return if torso and torso:IsA("BasePart") then torso else nil
end

local function addBillboard(instance: Instance)
	if not instance:IsA("Model") or instance == player.Character or billboards[instance] then
		return
	end
	local torso = torsoOf(instance)
	if not torso then
		return
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "DownedTimer"
	gui.Size = UDim2.fromOffset(110, 34)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
	gui.MaxDistance = 80
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.Adornee = torso
	local title = label(gui, "DOWNED", 14)
	title.Name = "Title"
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextColor3 = COLORS.Downed
	title.TextStrokeTransparency = 0.3
	title.Size = UDim2.new(1, 0, 0, 18)
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.new(0, 10, 0, 22)
	track.Size = UDim2.new(1, -20, 0, 6)
	track.BackgroundColor3 = Color3.fromRGB(40, 24, 28)
	track.Parent = gui
	corner(track, 3)
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = COLORS.Downed
	fill.Parent = track
	corner(fill, 3)
	gui.Parent = player:WaitForChild("PlayerGui")
	billboards[instance] = gui
end

local function removeBillboard(instance: Instance)
	if not instance:IsA("Model") then
		return
	end
	local gui = billboards[instance]
	if gui then
		gui:Destroy()
		billboards[instance] = nil
	end
end

-- Revive prompts: only for the downed wizard's squad, and never your own.
local function filterPrompt(instance: Instance)
	if not instance:IsA("ProximityPrompt") then
		return
	end
	local prompt = instance
	local function apply()
		local mine = player.Character ~= nil and prompt:IsDescendantOf(player.Character)
		local squad = prompt:GetAttribute("SquadId")
		prompt.Enabled = not mine and squad ~= nil and squad == player:GetAttribute("SquadId")
	end
	apply()
	prompt:GetAttributeChangedSignal("SquadId"):Connect(apply)
	player:GetAttributeChangedSignal("SquadId"):Connect(function()
		if prompt.Parent then
			apply()
		end
	end)
end

-- Notices ---------------------------------------------------------------------------------

local function onNotice(payload: DeathTypes.DeathNoticePayload)
	local kind = payload.Kind
	local name = payload.Name or "A wizard"
	local spell = spellName(payload.SpellId)
	if kind == "Downed" then
		BagController:Toast("You're down! Wait for a revive.", COLORS.Downed)
	elseif kind == "MateDowned" then
		BagController:Toast(`{name} is down: hold F to revive`, COLORS.Downed)
	elseif kind == "Revived" then
		BagController:Toast(if payload.Name then `{name} revived you` else "You're back up", COLORS.Good)
	elseif kind == "RevivedMate" then
		BagController:Toast(`You revived {name}`, COLORS.Good)
	elseif kind == "BledOut" then
		BagController:Toast("You bled out", COLORS.Downed)
	elseif kind == "TornPage" then
		BagController:Toast(`Tore out {spell}: press 5 to cast`, COLORS.Page)
	elseif kind == "PageDropped" then
		BagController:Toast(`Bag full: the {spell} page fell at your feet`, COLORS.Page)
	elseif kind == "PageReady" then
		BagController:Toast(`{spell} page ready: press 5`, COLORS.Page)
	elseif kind == "PageSpent" then
		BagController:Toast(`The {spell} page crumbles to dust`, COLORS.Dim)
	elseif kind == "BagFull" then
		BagController:Toast("Your bag is full", COLORS.Downed)
	elseif kind == "NothingToTear" then
		BagController:Toast(`{name}'s spellbook is empty`, COLORS.Dim)
	elseif kind == "ProtectionEnded" then
		BagController:Toast(if payload.Name == "Cast" then "Spawn protection ended: you cast" else "Spawn protection ended", COLORS.Shield)
	end
end

-- Per frame -------------------------------------------------------------------------------

local function update()
	local t = now()
	local character = player.Character

	-- Your own downed screen.
	local downed = character ~= nil and character:GetAttribute("Downed") == true
	downedScreen.Visible = downed
	if downed and character then
		local endsAt = character:GetAttribute("DownedEndsAt")
		local left = if type(endsAt) == "number" then math.max(0, endsAt - t) else 0
		downedTimer.Text = string.format("Bleeding out in %d s", math.ceil(left))
		downedFill.Size = UDim2.fromScale(math.clamp(left / DeathConfig.Downed.Duration, 0, 1), 1)
		downedHint.Text = "Hold on. A squadmate can hold F on you to revive you."
	end

	-- Raid mode (PvE raids only; the Tower lectern shows the next raid's mode).
	local matchState = ReplicatedStorage:FindFirstChild("MatchState")
	local mode = if matchState then matchState:GetAttribute("RaidMode") else nil
	modeChip.Visible = mode == "PvE" and player:GetAttribute("InRaid") == true

	-- Spawn protection.
	local protectedUntil = player:GetAttribute("SpawnProtectedUntil")
	local protectLeft = if type(protectedUntil) == "number" then protectedUntil - t else 0
	protectChip.Visible = protectLeft > 0
	if protectLeft > 0 then
		protectText.Text = string.format("%d s · casting ends it", math.ceil(protectLeft))
	end

	-- Readied Spell Page.
	local pageSpell = player:GetAttribute("PageSpell")
	pageChip.Visible = type(pageSpell) == "string"
	if type(pageSpell) == "string" then
		local charges = player:GetAttribute("PageCharges")
		local n = if type(charges) == "number" then charges else 0
		pageName.Text = spellName(pageSpell)
		local readyAt = SpellController:GetReadyAt(SpellController:CooldownKey(DeathConfig.Pages.Slot, pageSpell))
		local cooling = readyAt - t
		local pips = string.rep("●", n) .. string.rep("○", math.max(0, 3 - n))
		pagePips.Text = if cooling > 0 then string.format("%s  %.1f s", pips, cooling) else `{pips}  ready`
		pageStroke.Color = if os.clock() < pageFlashUntil then COLORS.Downed else COLORS.Page
	end

	-- Bleed-out bars over other downed wizards.
	for model, gui in billboards do
		local endsAt = model:GetAttribute("DownedEndsAt")
		local left = if type(endsAt) == "number" then math.max(0, endsAt - t) else 0
		local fill = gui:FindFirstChild("Fill", true)
		if fill and fill:IsA("Frame") then
			fill.Size = UDim2.fromScale(math.clamp(left / DeathConfig.Downed.Duration, 0, 1), 1)
		end
		local title = gui:FindFirstChild("Title")
		if title and title:IsA("TextLabel") then
			title.Text = string.format("DOWNED %d", math.ceil(left))
		end
	end
end

function DeathController:Start()
	local gui = Instance.new("ScreenGui")
	gui.Name = "DeathHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.DisplayOrder = 4 -- under the bag (5) so an open bag stays readable
	gui.Parent = player:WaitForChild("PlayerGui")
	buildDownedScreen(gui)
	buildChips(gui)

	Net.event("DeathNotice").OnClientEvent:Connect(onNotice)
	CollectionService:GetInstanceAddedSignal(DOWNED_TAG):Connect(addBillboard)
	CollectionService:GetInstanceRemovedSignal(DOWNED_TAG):Connect(removeBillboard)
	for _, instance in CollectionService:GetTagged(DOWNED_TAG) do
		addBillboard(instance)
	end
	CollectionService:GetInstanceAddedSignal(PROMPT_TAG):Connect(filterPrompt)
	for _, instance in CollectionService:GetTagged(PROMPT_TAG) do
		filterPrompt(instance)
	end
	SpellController.CastFailed:Connect(function(slot: number)
		if slot == DeathConfig.Pages.Slot then
			pageFlashUntil = os.clock() + 0.35
		end
	end)
	RunService.RenderStepped:Connect(update)
end

return DeathController
