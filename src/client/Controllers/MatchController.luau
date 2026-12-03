--!strict
--[[
	MatchController: the round loop on screen (design doc: Sessions and matchmaking).

	- Tower banner (top centre, whenever you're not in a raid): what the lobby is
	  doing: waiting, the queue countdown and how many are queued, a raid in
	  progress, or results.
	- Your result card, the moment your run ends ("RaidResult"): Extracted /
	  You died / Lost in the collapse, how and when, and what went to your stash
	  or was lost.
	- The round's results for everyone at the end ("RoundResults").

	Reads ReplicatedStorage.MatchState attributes and the two remotes.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local MatchTypes = require(Shared.MatchTypes)
local LootTypes = require(Shared.LootTypes)
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local ExtractionConfig = require(Shared.Config.Extraction)
local MatchConfig = require(Shared.Config.Match)
local RoundRules = require(Shared.Match.RoundRules)

type RaiderResult = MatchTypes.RaiderResult
type BagItem = LootTypes.BagItem

local player = Players.LocalPlayer

local COLORS = {
	Panel = Color3.fromRGB(18, 16, 26),
	Edge = Color3.fromRGB(96, 84, 130),
	Text = Color3.fromRGB(235, 230, 245),
	Dim = Color3.fromRGB(165, 158, 186),
	Extracted = Color3.fromRGB(130, 245, 180),
	Died = Color3.fromRGB(255, 96, 86),
	Collapse = Color3.fromRGB(255, 140, 70),
	Gold = Color3.fromRGB(240, 210, 130),
	Arcane = Color3.fromRGB(190, 150, 255),
}

local MatchController = {
	Priority = 55,
}

local bannerTitle: TextLabel? = nil
local bannerSub: TextLabel? = nil
local banner: Frame? = nil
local card: Frame? = nil
local personalEndsAt = 0
local MAX_ROUND_RESULTS_DELAY = 5 -- seconds the round results wait behind your own card
local cardToken = 0

local function formatTime(seconds: number): string
	local s = math.max(0, math.floor(seconds + 0.5))
	return string.format("%d:%02d", s // 60, s % 60)
end

local function outcomeColor(outcome: string): Color3
	if outcome == "Extracted" then
		return COLORS.Extracted
	elseif outcome == "LostInCollapse" then
		return COLORS.Collapse
	elseif outcome == "InRaid" then
		return COLORS.Dim
	end
	return COLORS.Died
end

local function itemText(item: BagItem): (string, Color3)
	local def = ItemsConfig.get(item.Kind)
	local name = if def then def.DisplayName else item.Kind
	local color = if def then def.Color else COLORS.Text
	if item.Kind == "Relic" and item.Rarity then
		local rarity = RelicsConfig.rarity(item.Rarity)
		name = `{item.Rarity} Relic`
		color = if rarity then rarity.Color else color
	elseif item.Kind == "SpellPage" and item.SpellId then
		name = `Spell Page: {item.SpellId}`
	end
	if item.Count > 1 then
		name ..= ` x{item.Count}`
	end
	return name, color
end

local function text(parent: Instance, name: string, value: string, size: number, color: Color3, height: number, font: Enum.Font?): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.Size = UDim2.new(1, 0, 0, height)
	l.BackgroundTransparency = 1
	l.Font = font or Enum.Font.GothamBold
	l.TextSize = size
	l.TextColor3 = color
	l.TextWrapped = true
	l.Text = value
	l.Parent = parent
	return l
end

local function panelFrame(name: string, parent: Instance, maxWidth: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(0.5, 0.45)
	frame.Size = UDim2.new(0.92, 0, 0, 0)
	frame.AutomaticSize = Enum.AutomaticSize.Y
	frame.BackgroundColor3 = COLORS.Panel
	frame.BackgroundTransparency = 0.08
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = frame
	local stroke = Instance.new("UIStroke")
	stroke.Color = COLORS.Edge
	stroke.Thickness = 2
	stroke.Parent = frame
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(maxWidth, math.huge)
	limit.Parent = frame
	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0, 14)
	pad.PaddingBottom = UDim.new(0, 14)
	pad.PaddingLeft = UDim.new(0, 14)
	pad.PaddingRight = UDim.new(0, 14)
	pad.Parent = frame
	local list = Instance.new("UIListLayout")
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 4)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	list.Parent = frame
	frame.Parent = parent
	return frame
end

local function order(instance: GuiObject, n: number)
	instance.LayoutOrder = n
end

local function closeCard()
	if card then
		card:Destroy()
		card = nil
	end
end

local function showFor(frame: Frame, seconds: number)
	cardToken += 1
	local token = cardToken
	task.delay(seconds, function()
		if cardToken == token and card == frame then
			closeCard()
		end
	end)
end

-- Your own run just ended.
local function onRaidResult(payload: MatchTypes.RaidResultPayload)
	if type(payload) ~= "table" or type(payload.Result) ~= "table" then
		return
	end
	local result = payload.Result
	closeCard()
	local screen = player.PlayerGui:FindFirstChild("MatchHUD")
	if not screen then
		return
	end
	local frame = panelFrame("ResultCard", screen, 380)
	local headline = if result.Outcome == "Extracted"
		then "EXTRACTED"
		elseif result.Outcome == "LostInCollapse" then "LOST IN THE COLLAPSE"
		else "YOU DIED"
	order(text(frame, "Headline", headline, 26, outcomeColor(result.Outcome), 32, Enum.Font.Fantasy), 1)

	local how: string
	if result.Outcome == "Extracted" then
		local def = result.Exit and ExtractionConfig.exit(result.Exit)
		local exitName = if def then def.DisplayName else "portal"
		how = `Through the {exitName}{if result.WithSquad then " with your squad" else ""} at {formatTime(result.RaidTime)}`
	else
		how = `At {formatTime(result.RaidTime)} of the raid`
	end
	order(text(frame, "How", how, 14, COLORS.Dim, 18, Enum.Font.Gotham), 2)

	local header = if result.Outcome == "Extracted"
		then (if #result.Items > 0 then "Sent to your stash" else "You carried nothing out")
		else (if #result.Items > 0 then "Lost" else "Your bag was empty")
	order(text(frame, "ItemsHeader", header, 15, COLORS.Gold, 22), 3)
	for i, item in result.Items do
		local name, color = itemText(item)
		order(text(frame, `Item{i}`, name, 14, color, 18, Enum.Font.GothamMedium), 3 + i)
	end
	if result.Resonance > 0 then
		order(text(frame, "Resonance", `Resonance carried: {result.Resonance}`, 13, COLORS.Arcane, 18, Enum.Font.Gotham), 20)
	end
	if result.Outcome == "Extracted" then
		order(text(frame, "Stash", `Stash: {payload.StashCount} item stack(s)`, 13, COLORS.Dim, 18, Enum.Font.Gotham), 21)
	end
	order(text(frame, "Back", "Back in the Tower. The next raid opens after this one ends.", 12, COLORS.Dim, 30, Enum.Font.Gotham), 22)
	card = frame
	personalEndsAt = os.clock() + MatchConfig.PersonalResultTime
	showFor(frame, MatchConfig.PersonalResultTime)
end

-- Everyone's runs, at the end of the round.
local function showRoundResults(payload: MatchTypes.RoundResultsPayload, seconds: number)
	closeCard()
	local screen = player.PlayerGui:FindFirstChild("MatchHUD")
	if not screen then
		return
	end
	local frame = panelFrame("RoundResults", screen, 420)
	order(text(frame, "Headline", `RAID {payload.Round} RESULTS`, 22, COLORS.Gold, 28, Enum.Font.Fantasy), 1)
	order(text(frame, "Sub", `Ruin {payload.Seed} · lasted {formatTime(payload.Duration)}`, 12, COLORS.Dim, 16, Enum.Font.Gotham), 2)
	for i, result in payload.Raiders do
		local row = Instance.new("Frame")
		row.Name = `Row{i}`
		row.Size = UDim2.new(1, 0, 0, 34)
		row.BackgroundColor3 = if result.UserId == player.UserId then Color3.fromRGB(44, 38, 64) else Color3.fromRGB(30, 27, 40)
		row.BorderSizePixel = 0
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 6)
		corner.Parent = row
		local name = text(row, "Name", result.Name, 14, COLORS.Text, 18)
		name.TextXAlignment = Enum.TextXAlignment.Left
		name.Position = UDim2.fromOffset(8, 1)
		name.Size = UDim2.new(1, -16, 0, 18)
		local detail = RoundRules.describeOutcome(result.Outcome)
		if result.Outcome == "Extracted" then
			local def = result.Exit and ExtractionConfig.exit(result.Exit)
			detail ..= ` · {if def then def.DisplayName else "portal"} · {#result.Items} item stack(s)`
		end
		detail ..= ` · {formatTime(result.RaidTime)}`
		local sub = text(row, "Outcome", detail, 12, outcomeColor(result.Outcome), 14, Enum.Font.Gotham)
		sub.TextXAlignment = Enum.TextXAlignment.Left
		sub.Position = UDim2.fromOffset(8, 18)
		sub.Size = UDim2.new(1, -16, 0, 14)
		row.LayoutOrder = 10 + i
		row.Parent = frame
	end
	order(text(frame, "Next", "Back to the Tower soon", 12, COLORS.Dim, 18, Enum.Font.Gotham), 100)
	card = frame
	showFor(frame, seconds)
end

local function onRoundResults(payload: MatchTypes.RoundResultsPayload)
	if type(payload) ~= "table" or type(payload.Raiders) ~= "table" then
		return
	end
	-- The last wizard out ends the round at once; let them read their own card first.
	local wait = math.min(personalEndsAt - os.clock(), MAX_ROUND_RESULTS_DELAY)
	if card and card.Name == "ResultCard" and wait > 0 then
		local token = cardToken
		task.delay(wait, function()
			if cardToken == token then
				showRoundResults(payload, math.max(payload.ShowFor - wait, 3))
			end
		end)
	else
		showRoundResults(payload, payload.ShowFor)
	end
end

local function updateBanner(state: Instance)
	local frame, titleLabel, sub = banner, bannerTitle, bannerSub
	if not (frame and titleLabel and sub) then
		return
	end
	if player:GetAttribute("InRaid") == true then
		frame.Visible = false
		return
	end
	frame.Visible = true
	local phase = state:GetAttribute("Phase")
	local endsAt = state:GetAttribute("PhaseEndsAt")
	local left = if type(endsAt) == "number" and endsAt > 0 then endsAt - Workspace:GetServerTimeNow() else 0
	local queued = state:GetAttribute("Queued")
	local max = state:GetAttribute("MaxRaidPlayers")
	local me = player:GetAttribute("Queued") == true
	if phase == "Queue" then
		titleLabel.Text = `Raid starts in {formatTime(left)}`
		titleLabel.TextColor3 = COLORS.Gold
		sub.Text = `{queued}/{max} wizards queued{if me then " · you're in" else " · use the Raid Portal to join"}`
	elseif phase == "Raid" then
		titleLabel.Text = `Raid in progress · {formatTime(left)}`
		titleLabel.TextColor3 = COLORS.Arcane
		local inside = state:GetAttribute("RaidersInside")
		sub.Text = `{inside} still inside{if me then " · you're queued for the next one" else " · the next raid opens after this one"}`
	elseif phase == "Results" then
		titleLabel.Text = "Raid over"
		titleLabel.TextColor3 = COLORS.Gold
		sub.Text = "The next raid opens in a moment"
	else
		titleLabel.Text = "The Tower"
		titleLabel.TextColor3 = COLORS.Text
		sub.Text = "Use the Raid Portal (F) to join the next raid"
	end
end

function MatchController.Init(_self: any)
	local screen = Instance.new("ScreenGui")
	screen.Name = "MatchHUD"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screen.DisplayOrder = 5

	local frame = Instance.new("Frame")
	frame.Name = "Banner"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, 44)
	frame.Size = UDim2.new(0.92, 0, 0, 52)
	frame.BackgroundColor3 = COLORS.Panel
	frame.BackgroundTransparency = 0.25
	frame.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = frame
	local limit = Instance.new("UISizeConstraint")
	limit.MaxSize = Vector2.new(420, 52)
	limit.Parent = frame
	local t = text(frame, "Title", "", 20, COLORS.Text, 26)
	t.Position = UDim2.fromOffset(0, 4)
	local s = text(frame, "Sub", "", 12, COLORS.Dim, 16, Enum.Font.Gotham)
	s.Position = UDim2.fromOffset(0, 30)
	frame.Parent = screen
	banner, bannerTitle, bannerSub = frame, t, s

	screen.Parent = player:WaitForChild("PlayerGui")
end

function MatchController.Start(_self: any)
	Net.event("RaidResult").OnClientEvent:Connect(onRaidResult)
	Net.event("RoundResults").OnClientEvent:Connect(onRoundResults)
	local state = ReplicatedStorage:WaitForChild("MatchState", 30)
	if not state then
		warn("[MatchController] MatchState never appeared")
		return
	end
	local elapsed = 0
	RunService.RenderStepped:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= 0.1 then
			elapsed = 0
			updateBanner(state)
		end
	end)
end

return MatchController
