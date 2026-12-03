--!strict
--[[
	MatchService: the round loop (design doc: Sessions and matchmaking; milestone 6).

	Lobby (the Tower) -> Queue (30 s countdown once someone uses the Raid Portal,
	or straight away at 12) -> Raid (build a ruin far below, teleport the queued
	wizards to its spawns, run the 12-minute Unraveling) -> Results -> Lobby.

	- Players who weren't queued, late joiners, the dead and the extracted all
	  wait in the Tower. No joining mid-raid.
	- A raid ends at the final collapse (12:00), or early once every raider has
	  extracted, died or left (Config/Match.EndRaidWhenEmpty).
	- Each raider gets their own result card the moment their run ends
	  ("RaidResult"), and everyone gets the round's results at the end ("RoundResults").

	Replicated state: ReplicatedStorage.MatchState attributes Phase, PhaseEndsAt
	(server time, 0 = none), Queued, MaxRaidPlayers, Round, RaidersInside, Seed,
	RaidMode ("PvP" | "PvE": the next raid's mode, or the running raid's);
	player attributes Queued, InRaid, SquadId.

	PvE option (milestone 7): the Tower's Raid Mode lectern switches the next raid
	between PvP and PvE before it starts. In a PvE raid wizards can't hurt each
	other (CombatService:SetPvPEnabled).

	Public API:
		MatchService:GetPhase() -> Phase
		MatchService:SetQueued(player, queued)
		MatchService:StartRaidNow(timeScale?)     -- Studio debug: skip the countdown
		MatchService:EndRaidNow()                 -- Studio debug: jump to results
		MatchService:GetState() -> table          -- Studio debug
		MatchService:SetRaidMode(mode) / GetRaidMode()
	Signals:
		PhaseChanged(phase), RaidStarted(round, seed, players), RaidEnded(round, results)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local LootTypes = require(Shared.LootTypes)
local MatchTypes = require(Shared.MatchTypes)
local MatchConfig = require(Shared.Config.Match)
local RaidConfig = require(Shared.Config.Raid)
local RoundRules = require(Shared.Match.RoundRules)
local DeathTypes = require(Shared.DeathTypes)
local Bag = require(Shared.Loot.Bag)

local MatchFolder = script.Parent.Parent.Match
local Lobby = require(MatchFolder.Lobby)
local Teleport = require(MatchFolder.Teleport)
local RuinService = require(script.Parent.RuinService)
local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)
local EnemyService = require(script.Parent.EnemyService)
local ExtractionService = require(script.Parent.ExtractionService)
local RaidGear = require(script.Parent.Parent.Tower.RaidGear)

type BagItem = LootTypes.BagItem
type Phase = MatchTypes.Phase
type ExitKind = MatchTypes.ExitKind
type RaiderResult = MatchTypes.RaiderResult
type RaidMode = DeathTypes.RaidMode

type Raid = {
	Round: number,
	Seed: number,
	Results: { [Player]: RaiderResult },
	Collapsed: boolean,
	ForceEnd: boolean,
	Connections: { RBXScriptConnection },
}

local MatchService = {
	Priority = 40, -- after ExtractionService (35)
	PhaseChanged = Signal.new() :: Signal.Signal<Phase>,
	RaidStarted = Signal.new() :: Signal.Signal<number, number, { Player }>,
	RaidEnded = Signal.new() :: Signal.Signal<number, { RaiderResult }>,
}

local phase: Phase = "Lobby"
local queue: { Player } = {}
local countdownEndsAt: number? = nil
local round = 0
local raid: Raid? = nil
local raidMode: RaidMode = MatchConfig.DefaultRaidMode
local lostBags: { [Player]: { BagItem } } = {}
local lobby: Lobby.BuiltLobby
local state: Folder
local raidResultRemote: RemoteEvent
local roundResultsRemote: RemoteEvent

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function setPhase(newPhase: Phase, endsAt: number?)
	phase = newPhase
	state:SetAttribute("Phase", newPhase)
	state:SetAttribute("PhaseEndsAt", endsAt or 0)
	MatchService.PhaseChanged:Fire(newPhase)
	print(`[MatchService] Phase: {newPhase}{if endsAt then string.format(" (%.0f s)", endsAt - now()) else ""}`)
end

local function aliveHumanoid(player: Player): Humanoid?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.Health > 0 then humanoid else nil
end

local function countInside(): number
	local n = 0
	if raid then
		for _, result in raid.Results do
			if result.Outcome == "InRaid" then
				n += 1
			end
		end
	end
	return n
end

local function publishQueue()
	for i = #queue, 1, -1 do
		if queue[i].Parent == nil then
			table.remove(queue, i)
		end
	end
	state:SetAttribute("Queued", #queue)
	state:SetAttribute("RaidersInside", countInside())
end

local function resonanceOf(items: { BagItem }): number
	local total = 0
	for _, item in items do
		total += Bag.itemResonance(item)
	end
	return total
end

local function lobbyCFrame(index: number): CFrame
	-- Spread returning wizards around the spawn pad so they don't stack.
	local angle = index * 2.4
	return lobby.spawnCFrame * CFrame.new(math.cos(angle) * 3, 0, math.sin(angle) * 3)
end

local function sendResult(player: Player, result: RaiderResult)
	if not (raid and player.Parent) then
		return
	end
	local payload: MatchTypes.RaidResultPayload = {
		Round = raid.Round,
		Result = result,
		StashCount = #ExtractionService:GetStash(player),
	}
	raidResultRemote:FireClient(player, payload)
end

-- A raider's run ended. Records it once; later calls are ignored.
local function finishRun(player: Player, outcome: MatchTypes.Outcome, items: { BagItem }, exit: ExitKind?, withSquad: boolean?)
	local current = raid
	local result = current and current.Results[player]
	if not (current and result and result.Outcome == "InRaid") then
		return
	end
	result.Outcome = outcome
	result.Exit = exit
	result.WithSquad = withSquad
	result.Items = items
	result.Resonance = resonanceOf(items)
	result.RaidTime = RuinService:GetRaidTime()
	player:SetAttribute("InRaid", false)
	if outcome ~= "Extracted" then
		ExtractionService:RemoveRaider(player)
	end
	publishQueue()
	print(`[MatchService] {player.Name}: {RoundRules.describeOutcome(outcome)} at {string.format("%d:%02d", result.RaidTime // 60, result.RaidTime % 60)}`)
	sendResult(player, result)
end

local function onRaiderDied(player: Player)
	local current = raid
	if not current then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local inCollapse = root ~= nil and root:IsA("BasePart") and RuinService:IsInCollapsedArea(root.Position)
	local outcome = RoundRules.deathOutcome(inCollapse, current.Collapsed)
	-- LootService empties the bag on the same Died event; give its BagLost a moment to land.
	task.wait(0.1)
	local lost = table.clone(lostBags[player] or {})
	lostBags[player] = nil
	-- Milestone 8: the staff core / trinket that wasn't soulbound is lost too.
	for _, item in RaidGear.lostItems(player) do
		table.insert(lost, item)
	end
	finishRun(player, outcome, lost, nil, nil)
end

local function watchRaider(player: Player, current: Raid)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		table.insert(current.Connections, humanoid.Died:Connect(function()
			onRaiderDied(player)
		end))
	end
end

local function prepare(player: Player)
	local humanoid = aliveHumanoid(player)
	if not humanoid then
		player:LoadCharacter()
		humanoid = aliveHumanoid(player)
	end
	if humanoid then
		humanoid.Health = humanoid.MaxHealth
	end
	CombatService:RestoreMana(player, 1000)
end

local function runRaid(timeScale: number?)
	if phase == "Raid" or phase == "Results" then
		return
	end
	countdownEndsAt = nil
	local going, waiting = RoundRules.pickRaiders(queue, MatchConfig.MaxRaidPlayers)
	queue = waiting
	for _, player in going do
		player:SetAttribute("Queued", false)
	end
	if #going == 0 then
		setPhase("Lobby")
		return
	end
	round += 1
	setPhase("Raid")

	-- Build the ruin far below the Tower.
	local layout = RuinService:BuildRuin(nil)
	local current: Raid = {
		Round = round,
		Seed = layout.seed,
		Results = {},
		Collapsed = false,
		ForceEnd = false,
		Connections = {},
	}
	raid = current
	state:SetAttribute("Round", round)
	state:SetAttribute("Seed", layout.seed)

	-- Teleport the queued wizards to the spawn rooms, round-robin.
	local spawns = RuinService:GetSpawnCFrames()
	local moves: { { player: Player, destination: CFrame } } = {}
	for i, player in going do
		prepare(player)
		local room = spawns[((i - 1) % #spawns) + 1]
		local slot = room[(((i - 1) // #spawns) % #room) + 1]
		table.insert(moves, { player = player, destination = slot })
		current.Results[player] = {
			UserId = player.UserId,
			Name = player.DisplayName,
			Outcome = "InRaid",
			Items = {},
			Resonance = 0,
			RaidTime = 0,
		}
		-- Every wizard is their own squad until parties arrive (Config/Match.SquadsFromParties).
		player:SetAttribute("SquadId", tostring(player.UserId))
		player:SetAttribute("InRaid", true)
		lostBags[player] = nil
	end
	Teleport.many(moves)
	for _, player in going do
		watchRaider(player, current)
	end

	local scale = if RunService:IsStudio() then (timeScale or RaidConfig.DebugTimeScale) else 1
	CombatService:SetPvPEnabled(raidMode == "PvP")
	ExtractionService:BeginRaid(going)
	RuinService:StartUnraveling(scale)
	setPhase("Raid", now() + RaidConfig.Duration / scale)
	publishQueue()
	MatchService.RaidStarted:Fire(round, layout.seed, going)
	print(`[MatchService] Round {round}: {#going} wizard(s) entered ruin {layout.seed} ({raidMode}, x{scale} speed)`)

	-- Wait for the final collapse, or for the ruin to empty.
	while not (current.ForceEnd or RoundRules.raidOver(countInside(), current.Collapsed, MatchConfig.EndRaidWhenEmpty)) do
		task.wait(0.25)
	end
	if current.Collapsed then
		task.wait(MatchConfig.CollapseGrace)
	end
	-- Anyone still inside when it ends is lost with the ruin (DOC: every wizard still inside dies).
	ExtractionService:EndRaid()
	for player, result in current.Results do
		if result.Outcome == "InRaid" then
			local lost = LootService:TakeAll(player)
			finishRun(player, "LostInCollapse", lost, nil, nil)
			local character = player.Character
			if character and aliveHumanoid(player) then
				CombatService:Kill(character)
			end
		end
	end
	for _, connection in current.Connections do
		connection:Disconnect()
	end

	-- Results for everyone.
	local list: { RaiderResult } = {}
	for _, result in current.Results do
		table.insert(list, result)
	end
	RoundRules.sortResults(list)
	local payload: MatchTypes.RoundResultsPayload = {
		Round = current.Round,
		Seed = current.Seed,
		Duration = RuinService:GetRaidTime(),
		Raiders = list,
		ShowFor = MatchConfig.ResultsDuration,
	}
	roundResultsRemote:FireAllClients(payload)
	MatchService.RaidEnded:Fire(current.Round, list)

	-- Nobody is inside any more: clear the ruin now so its clock stops (a raid that
	-- empties early would otherwise keep collapsing wings through the results).
	pcall(function()
		EnemyService:ClearEnemies()
	end)
	RuinService:DestroyRuin()

	setPhase("Results", now() + MatchConfig.ResultsDuration)
	task.wait(MatchConfig.ResultsDuration)

	-- Back to the Tower.
	raid = nil
	CombatService:SetPvPEnabled(true)
	for player in current.Results do
		if player.Parent then
			player:SetAttribute("InRaid", false)
		end
	end
	setPhase("Lobby")
	publishQueue()
	MatchService:_evaluate()
end

function MatchService._evaluate(_self: any)
	publishQueue()
	local left = if countdownEndsAt then countdownEndsAt - now() else nil
	local action = RoundRules.queueAction(phase, #queue, left, MatchConfig)
	if action == "StartCountdown" then
		countdownEndsAt = now() + MatchConfig.QueueCountdown
		setPhase("Queue", countdownEndsAt)
	elseif action == "CancelCountdown" then
		countdownEndsAt = nil
		setPhase("Lobby")
	elseif action == "StartRaid" then
		task.spawn(runRaid, nil)
	end
end

function MatchService.SetQueued(self: any, player: Player, queued: boolean)
	if not RoundRules.canQueue(phase) then
		return
	end
	local index = table.find(queue, player)
	if queued and not index then
		table.insert(queue, player)
	elseif not queued and index then
		table.remove(queue, index)
	end
	player:SetAttribute("Queued", queued)
	print(`[MatchService] {player.Name} {if queued then "joined" else "left"} the queue ({#queue} queued)`)
	MatchService._evaluate(self)
end

-- Players ----------------------------------------------------------------------------------

local function onPlayerAdded(player: Player)
	player:SetAttribute("Queued", false)
	player:SetAttribute("InRaid", false)
	player.RespawnLocation = lobby.spawn
end

local function onPlayerRemoving(player: Player)
	local index = table.find(queue, player)
	if index then
		table.remove(queue, index)
	end
	if raid and raid.Results[player] then
		finishRun(player, "Left", lostBags[player] or {}, nil, nil) -- DOC: leaving mid-raid counts as death
	end
	lostBags[player] = nil
	if phase == "Queue" then
		MatchService._evaluate(nil)
	end
end

-- Service lifecycle ------------------------------------------------------------------------------

function MatchService:Init()
	raidResultRemote = Net.event("RaidResult")
	roundResultsRemote = Net.event("RoundResults")
	state = Instance.new("Folder")
	state.Name = "MatchState"
	state:SetAttribute("Phase", phase)
	state:SetAttribute("PhaseEndsAt", 0)
	state:SetAttribute("Queued", 0)
	state:SetAttribute("MaxRaidPlayers", MatchConfig.MaxRaidPlayers)
	state:SetAttribute("Round", 0)
	state:SetAttribute("RaidersInside", 0)
	state.Parent = ReplicatedStorage

	lobby = Lobby.build()
	lobby.model.Parent = Workspace
	state:SetAttribute("RaidMode", raidMode)
	lobby.setModeText(raidMode)

	LootService.BagLost:Connect(function(player: Player, items: { BagItem })
		-- A repeat Died event (the ragdoll goes Dead -> Physics -> Dead) empties an already
		-- empty bag: keep the real list for the result card.
		if raid and raid.Results[player] and (#items > 0 or lostBags[player] == nil) then
			lostBags[player] = items
		end
	end)
	RuinService.RuinCollapsed:Connect(function()
		if raid then
			raid.Collapsed = true
		end
	end)
	ExtractionService.Extracted:Connect(function(player: Player, exit: ExitKind, items: { BagItem }, withSquad: boolean)
		local current = raid
		if not (current and current.Results[player]) then
			return
		end
		finishRun(player, "Extracted", items, exit, withSquad)
		task.wait(0.4) -- let the extraction flash play
		if player.Parent and raid == current then
			Teleport.character(player, lobbyCFrame(player.UserId % 7))
		end
	end)
end

function MatchService:Start()
	lobby.portalPrompt.Triggered:Connect(function(player: Player)
		if not RoundRules.canQueue(phase) then
			return
		end
		-- Milestone 8: no raiding before your saved data (your stash) has loaded.
		if player:GetAttribute("DataLoaded") == false then
			return
		end
		MatchService:SetQueued(player, not table.find(queue, player))
	end)
	lobby.modePrompt.Triggered:Connect(function(_player: Player)
		if RoundRules.canQueue(phase) then
			MatchService:SetRaidMode(if raidMode == "PvP" then "PvE" else "PvP")
		end
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
		-- Already spawned before the Tower existed (Studio Play): bring them to it.
		if player.Character then
			task.spawn(Teleport.character, player, lobbyCFrame(player.UserId % 7))
		end
	end
	setPhase("Lobby")

	-- The queue countdown.
	while true do
		task.wait(0.25)
		if phase == "Queue" then
			MatchService:_evaluate()
		end
	end
end

-- Debug / tests --------------------------------------------------------------------------------

function MatchService:GetPhase(): Phase
	return phase
end

-- The next raid's mode. Locked while a raid runs.
function MatchService:SetRaidMode(mode: RaidMode): boolean
	if (mode ~= "PvP" and mode ~= "PvE") or not RoundRules.canQueue(phase) then
		return false
	end
	raidMode = mode
	state:SetAttribute("RaidMode", mode)
	lobby.setModeText(mode)
	print(`[MatchService] Next raid: {mode}`)
	return true
end

function MatchService:GetRaidMode(): RaidMode
	return raidMode
end

function MatchService:StartRaidNow(timeScale: number?)
	if phase ~= "Lobby" and phase ~= "Queue" then
		return false
	end
	for _, player in Players:GetPlayers() do
		if not table.find(queue, player) then
			table.insert(queue, player)
		end
	end
	task.spawn(runRaid, timeScale)
	return true
end

function MatchService:EndRaidNow()
	if raid then
		raid.ForceEnd = true
		return true
	end
	return false
end

function MatchService:GetState(): { [string]: any }
	local results = {}
	if raid then
		for player, result in raid.Results do
			results[player.Name] = { Outcome = result.Outcome, Exit = result.Exit, Items = #result.Items }
		end
	end
	local queued = {}
	for _, player in queue do
		table.insert(queued, player.Name)
	end
	return {
		Phase = phase,
		Mode = raidMode,
		Round = round,
		Queue = queued,
		CountdownLeft = if countdownEndsAt then countdownEndsAt - now() else nil,
		RaidTime = RuinService:GetRaidTime(),
		Raiders = results,
	}
end

return MatchService
