--!strict
--[[
	RuinService: generates and builds the ruin, and runs the Unraveling.

	Public API (MatchService drives this from milestone 6):
		RuinService:BuildRuin(seed?) -> Layout       destroys any old ruin, builds a new one, logs the seed
		RuinService:StartUnraveling(timeScale?)      starts the 12-minute collapse timer
		RuinService:DestroyRuin()
		RuinService:TeleportPlayersToSpawns(players) round-robin across the 4 spawn rooms
		RuinService:GetLayout() / GetRuinModel() / GetRaidTime()
		RuinService:GetCellAt(position) -> Cell?
		RuinService:IsInCollapsedArea(position) -> boolean
		RuinService:GetSpawnCFrames() -> { { CFrame } }
		RuinService:GetActiveWaystones() -> { BasePart }
	Signals:
		RuinBuilt(layout), WingWarning(wing), WingCollapsed(wing), FinalPortalOpened(),
		RuinWarning(), RuinCollapsed()

	Collapse deaths go through CombatService:Kill(character) when that service exists,
	otherwise Humanoid.Health = 0.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local RuinTypes = require(Shared.RuinTypes)
local Signal = require(Shared.Signal)
local RoomsConfig = require(Shared.Config.Rooms)
local RaidConfig = require(Shared.Config.Raid)
local RuinGrid = require(Shared.Ruin.RuinGrid)
local RuinGenerator = require(Shared.Ruin.RuinGenerator)
local UnravelingSchedule = require(Shared.Ruin.UnravelingSchedule)

local RuinFolder = script.Parent.Parent.Ruin
local RoomBuilder = require(RuinFolder.RoomBuilder)
local Unraveling = require(RuinFolder.Unraveling)

type Layout = RuinTypes.Layout
type Cell = RuinTypes.Cell
type Wing = RuinTypes.Wing
type Event = RuinTypes.UnravelingEvent

-- How far above/below the floor still counts as "inside" a room (jumps, Blink, falling debris).
local INSIDE_BELOW = 20
local INSIDE_ABOVE_EXTRA = 30

local currentLayout: Layout? = nil
local currentBuilt: RoomBuilder.BuiltRuin? = nil
local currentUnraveling: Unraveling.Unraveling? = nil
local killLoop: RBXScriptConnection? = nil

local RuinService = {
	Priority = 10,

	RuinBuilt = Signal.new() :: Signal.Signal<Layout>,
	WingWarning = Signal.new() :: Signal.Signal<Wing>,
	WingCollapsed = Signal.new() :: Signal.Signal<Wing>,
	FinalPortalOpened = Signal.new() :: Signal.Signal<()>,
	RuinWarning = Signal.new() :: Signal.Signal<()>,
	RuinCollapsed = Signal.new() :: Signal.Signal<()>,
}

local function getCombatService(): any
	local module = script.Parent:FindFirstChild("CombatService")
	if module and module:IsA("ModuleScript") then
		local ok, service = pcall(require, module)
		if ok then
			return service
		end
	end
	return nil
end

local function killCharacter(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	local combat = getCombatService()
	if combat and type(combat.Kill) == "function" then
		local ok, err = pcall(combat.Kill, combat, character)
		if ok then
			return
		end
		warn(`[RuinService] CombatService:Kill failed, falling back: {err}`)
	end
	humanoid.Health = 0
end

local function killPlayersInCollapsedArea()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and root and root:IsA("BasePart") and RuinService:IsInCollapsedArea(root.Position) then
			killCharacter(character)
		end
	end
end

local function onUnravelingEvent(event: Event)
	if event.kind == "WingWarning" and event.wing then
		RuinService.WingWarning:Fire(event.wing)
	elseif event.kind == "WingCollapse" and event.wing then
		killPlayersInCollapsedArea()
		RuinService.WingCollapsed:Fire(event.wing)
	elseif event.kind == "FinalPortalOpen" then
		RuinService.FinalPortalOpened:Fire()
	elseif event.kind == "RuinWarning" then
		RuinService.RuinWarning:Fire()
	elseif event.kind == "RuinCollapse" then
		killPlayersInCollapsedArea()
		RuinService.RuinCollapsed:Fire()
	end
	print(`[RuinService] {string.format("%d:%02d", event.time // 60, event.time % 60)} {UnravelingSchedule.describe(event)}`)
end

function RuinService.GetLayout(_self: any): Layout?
	return currentLayout
end

function RuinService.GetRuinModel(_self: any): Model?
	return if currentBuilt then currentBuilt.model else nil
end

function RuinService.GetRaidTime(_self: any): number
	return if currentUnraveling then currentUnraveling:GetTime() else 0
end

function RuinService.GetCellAt(_self: any, position: Vector3): Cell?
	local layout, built = currentLayout, currentBuilt
	if not layout or not built then
		return nil
	end
	local offset = position - built.origin
	if offset.Y < -INSIDE_BELOW or offset.Y > RoomsConfig.WallHeight + INSIDE_ABOVE_EXTRA then
		return nil
	end
	local index = RuinGrid.cellIndexAtOffset(offset.X, offset.Z, layout.gridSize, RoomsConfig.CellSize)
	return if index then layout.cells[index] else nil
end

function RuinService.IsInCollapsedArea(self: any, position: Vector3): boolean
	local unraveling = currentUnraveling
	if not unraveling then
		return false
	end
	local cell = RuinService.GetCellAt(self, position)
	return cell ~= nil and unraveling:IsCellCollapsed(cell.index)
end

function RuinService.GetSpawnCFrames(_self: any): { { CFrame } }
	return if currentBuilt then currentBuilt.spawnCFrames else {}
end

function RuinService.GetActiveWaystones(_self: any): { BasePart }
	local list: { BasePart } = {}
	if currentBuilt then
		for _, part in currentBuilt.waystoneParts do
			if part:GetAttribute("Lost") ~= true then
				table.insert(list, part)
			end
		end
	end
	return list
end

function RuinService.DestroyRuin(_self: any)
	if currentUnraveling then
		currentUnraveling:Stop()
		currentUnraveling = nil
	end
	if killLoop then
		killLoop:Disconnect()
		killLoop = nil
	end
	if currentBuilt then
		currentBuilt.model:Destroy()
		currentBuilt = nil
	end
	currentLayout = nil
end

function RuinService.BuildRuin(self: any, seed: number?): Layout
	RuinService.DestroyRuin(self)
	local chosenSeed = seed or Random.new():NextInteger(1, 2 ^ 31 - 1)

	local t0 = os.clock()
	local layout = RuinGenerator.generate(chosenSeed, RoomsConfig)
	local t1 = os.clock()
	local o = RaidConfig.RuinOrigin
	local built = RoomBuilder.build(layout, RoomsConfig, Vector3.new(o[1], o[2], o[3]))
	built.model.Parent = Workspace
	local t2 = os.clock()

	currentLayout = layout
	currentBuilt = built
	print(
		string.format(
			"[RuinService] Ruin seed %d (attempt %d): generated in %.1f ms, built in %.1f ms\n%s",
			chosenSeed,
			layout.attempt,
			(t1 - t0) * 1000,
			(t2 - t1) * 1000,
			RuinGenerator.describe(layout)
		)
	)
	RuinService.RuinBuilt:Fire(layout)
	return layout
end

function RuinService.StartUnraveling(_self: any, timeScale: number?)
	local layout, built = currentLayout, currentBuilt
	assert(layout and built, "BuildRuin before StartUnraveling")
	assert(currentUnraveling == nil, "the Unraveling is already running")
	local schedule = UnravelingSchedule.build(layout.seed, RaidConfig)
	local unraveling = Unraveling.new(layout, built, schedule, RaidConfig, timeScale or 1, onUnravelingEvent)
	currentUnraveling = unraveling
	unraveling:Start()

	-- Anyone who walks or falls into a collapsed room dies too.
	local elapsed = 0
	killLoop = RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= RaidConfig.CollapseKillCheckInterval then
			elapsed = 0
			killPlayersInCollapsedArea()
		end
	end)
	local names: { string } = {}
	for _, wing in schedule.wingOrder do
		table.insert(names, wing)
	end
	local order = table.concat(names, ", ")
	print(`[RuinService] The Unraveling has begun (x{timeScale or 1} speed). Wing order: {order}`)
end

function RuinService.TeleportPlayersToSpawns(_self: any, players: { Player })
	local spawns = RuinService.GetSpawnCFrames(nil)
	if #spawns == 0 then
		return
	end
	for i, player in players do
		local room = spawns[((i - 1) % #spawns) + 1]
		local slot = room[(((i - 1) // #spawns) % #room) + 1]
		local character = player.Character
		if character then
			character:PivotTo(slot)
		end
	end
end

function RuinService.Init(_self: any) end

-- Studio-only test loop until MatchService exists: build, teleport, unravel, repeat.
local function debugRaidLoop()
	local placed: { [Player]: boolean } = {}
	local function placeLate(player: Player, character: Model)
		if placed[player] or not currentBuilt then
			return
		end
		character:WaitForChild("HumanoidRootPart", 5)
		task.wait()
		placed[player] = true
		RuinService.TeleportPlayersToSpawns(nil, { player })
	end
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character)
			placeLate(player, character)
		end)
		if player.Character then
			task.spawn(placeLate, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player)
		placed[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	while true do
		table.clear(placed)
		RuinService.BuildRuin(nil)
		local present = Players:GetPlayers()
		for _, player in present do
			if player.Character then
				placed[player] = true
			end
		end
		RuinService.TeleportPlayersToSpawns(nil, present)
		RuinService.StartUnraveling(nil, RaidConfig.DebugTimeScale)

		local thread = coroutine.running()
		RuinService.RuinCollapsed:Once(function()
			task.spawn(thread)
		end)
		coroutine.yield()

		if not RaidConfig.DebugLoop then
			break
		end
		task.wait(RaidConfig.DebugLoopDelay)
	end
end

function RuinService.Start(_self: any)
	if RunService:IsStudio() and RaidConfig.DebugAutoStartInStudio then
		task.spawn(debugRaidLoop)
	end
end

return RuinService
