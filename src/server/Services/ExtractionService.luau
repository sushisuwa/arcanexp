--!strict
--[[
	ExtractionService: channels, beams, portals and committing bags to the stash
	(design doc: Extraction; milestone 6).

	Ways out:
	- Waystone: 3 per ruin, 10 s channel, unlimited uses, lost when its wing collapses.
	- Rift Scroll: Use it from the bag anywhere, 15 s channel, consumed when it completes.
	- Final portal: in the Sanctum from 10:00, 5 s channel.

	Channel rules (Shared/Extraction/ChannelRules): hold F on the exit's prompt to
	start; moving more than 2 studs, casting, or being ragdolled cancels; taking
	damage alone doesn't. While channelling, a beam rises from the exit (visible
	within 150 studs). When it completes, a portal stays open for 3 s and
	squadmates within 8 studs extract too.

	Only raiders (set by MatchService) can extract. Extracting takes the whole bag
	(LootService:TakeAll), commits it to the stash (StashStore), and fires
	Extracted; MatchService then shows results and returns the wizard to the Tower.

	Replicated state: player attributes ChannelExit, ChannelStartedAt (server
	time), ChannelDuration while channelling; Net "ChannelEvent" to the owner.

	Public API:
		ExtractionService:BeginRaid(players)          -- these players may extract
		ExtractionService:RemoveRaider(player)        -- died / left: cancel, no extraction
		ExtractionService:EndRaid()                   -- cancel everything (raid over)
		ExtractionService:IsRaider(player) -> boolean
		ExtractionService:IsChannelling(player) -> boolean
		ExtractionService:GetStash(player) -> { BagItem }
		ExtractionService:ForceExtract(player, exitKind)  -- Studio debug
	Signals:
		ChannelStarted(player, exitKind), ChannelCancelled(player, exitKind, reason),
		Extracted(player, exitKind, items, withSquad)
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
local ExtractionConfig = require(Shared.Config.Extraction)
local ChannelRules = require(Shared.Extraction.ChannelRules)

local ExtractionFolder = script.Parent.Parent.Extraction
local ExitFx = require(ExtractionFolder.ExitFx)
local StashStore = require(ExtractionFolder.StashStore)
local RuinService = require(script.Parent.RuinService)
local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)

type BagItem = LootTypes.BagItem
type ExitKind = MatchTypes.ExitKind
type CancelReason = MatchTypes.CancelReason
type ChannelEventPayload = MatchTypes.ChannelEventPayload

type Channel = {
	Player: Player,
	Exit: ExitKind,
	StartedAt: number, -- server time
	Duration: number,
	Anchor: Vector3, -- root position when it started (the 2-stud rule)
	ExitPoint: Vector3, -- floor point the beam and portal stand on
	Waystone: BasePart?,
	FinalPortal: BasePart?,
	ScrollUid: number?,
	Beam: Model,
}

type OpenPortal = {
	Owner: Player,
	Exit: ExitKind,
	Point: Vector3,
	Squad: string?,
	ClosesAt: number,
	Beam: Model,
}

local ExtractionService = {
	Priority = 35, -- after RuinService (10), LootService (20), EnemyService (30)
	ChannelStarted = Signal.new() :: Signal.Signal<Player, ExitKind>,
	ChannelCancelled = Signal.new() :: Signal.Signal<Player, ExitKind, CancelReason>,
	Extracted = Signal.new() :: Signal.Signal<Player, ExitKind, { BagItem }, boolean>,
}

local raiders: { [Player]: boolean } = {}
local channels: { [Player]: Channel } = {}
local portals: { OpenPortal } = {}
local raidRunning = false
local waystonePrompts: { [BasePart]: ProximityPrompt } = {}
local finalPrompt: ProximityPrompt? = nil
local finalPortalPart: BasePart? = nil
local fxFolder: Folder
local channelEventRemote: RemoteEvent

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isAlive(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

local function notify(player: Player, payload: ChannelEventPayload)
	if player.Parent then
		channelEventRemote:FireClient(player, payload)
	end
end

local function floorBelow(position: Vector3, ignore: { Instance }): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(position, Vector3.new(0, -12, 0), params)
	return if hit then hit.Position else position - Vector3.new(0, 3, 0)
end

local function clearAttributes(player: Player)
	player:SetAttribute("ChannelExit", nil)
	player:SetAttribute("ChannelStartedAt", nil)
	player:SetAttribute("ChannelDuration", nil)
end

local function exitValid(channel: Channel): boolean
	if channel.Exit == "Waystone" then
		local stone = channel.Waystone
		return stone ~= nil and stone:IsDescendantOf(Workspace) and stone:GetAttribute("Lost") ~= true
	elseif channel.Exit == "FinalPortal" then
		local portal = channel.FinalPortal
		return portal ~= nil and portal:IsDescendantOf(Workspace) and portal:GetAttribute("Open") == true
	end
	return true -- a Rift Scroll is wherever you are
end

local function cancel(player: Player, reason: CancelReason)
	local channel = channels[player]
	if not channel then
		return
	end
	channels[player] = nil
	channel.Beam:Destroy()
	clearAttributes(player)
	notify(player, { Kind = "Cancelled", Exit = channel.Exit, Reason = reason })
	ExtractionService.ChannelCancelled:Fire(player, channel.Exit, reason)
	print(`[ExtractionService] {player.Name}'s {channel.Exit} channel broke: {ChannelRules.describeReason(reason)}`)
end

-- Takes the bag, commits it to the stash and tells everyone. The wizard leaves the raid.
local function extract(player: Player, exit: ExitKind, withSquad: boolean)
	if not raiders[player] then
		return
	end
	raiders[player] = nil
	local own = channels[player]
	if own then
		channels[player] = nil
		own.Beam:Destroy()
	end
	clearAttributes(player)

	local items = LootService:TakeAll(player)
	local stashCount = StashStore.commit(player, items)
	local root = getRoot(player)
	local def = ExtractionConfig.exit(exit)
	if root and def then
		ExitFx.flash(root.Position, def.BeamColor, fxFolder)
	end
	notify(player, { Kind = "Extracted", Exit = exit })
	print(`[ExtractionService] {player.Name} extracted via {exit}{if withSquad then " (with squad)" else ""}: {#items} item stack(s), stash now {stashCount}`)
	ExtractionService.Extracted:Fire(player, exit, items, withSquad)
end

local function complete(player: Player, channel: Channel)
	if channel.Exit == "RiftScroll" and channel.ScrollUid then
		-- DOC: consumed on use. GUESS: only once the channel completes.
		if not LootService:RemoveItem(player, channel.ScrollUid) then
			cancel(player, "ExitLost") -- the scroll was dropped mid-channel
			return
		end
	end
	channels[player] = nil
	local def = ExtractionConfig.exit(channel.Exit)
	local color = if def then def.BeamColor else Color3.new(1, 1, 1)
	-- The portal opens around the channeller (the squad radius is measured from it).
	local root = getRoot(player)
	local character = player.Character
	local point = if root and character then floorBelow(root.Position, { character, fxFolder }) else channel.ExitPoint
	local facing = if root then root.CFrame.LookVector else nil
	local portal = ExitFx.portal(point, color, facing, ExtractionConfig.PortalOpenTime)
	portal.Parent = fxFolder
	notify(player, { Kind = "Completed", Exit = channel.Exit })
	-- The beam stays up while the portal is open.
	local squad = player:GetAttribute("SquadId")
	table.insert(portals, {
		Owner = player,
		Exit = channel.Exit,
		Point = point,
		Squad = if type(squad) == "string" then squad else nil,
		ClosesAt = os.clock() + ExtractionConfig.PortalOpenTime,
		Beam = channel.Beam,
	})
	extract(player, channel.Exit, false)
end

local function canStart(player: Player): (boolean, BasePart?)
	if not raidRunning or not raiders[player] or channels[player] then
		return false, nil
	end
	local character = player.Character
	local root = getRoot(player)
	if not (character and root and isAlive(player)) then
		return false, nil
	end
	if character:GetAttribute("Ragdolled") == true or character:GetAttribute("Downed") == true then
		return false, nil
	end
	if RuinService:IsInCollapsedArea(root.Position) then
		return false, nil
	end
	return true, root
end

local function startChannel(player: Player, exit: ExitKind, exitPoint: Vector3, extra: { Waystone: BasePart?, FinalPortal: BasePart?, ScrollUid: number? }): boolean
	local ok, root = canStart(player)
	local def = ExtractionConfig.exit(exit)
	if not (ok and root and def) then
		return false
	end
	local beam = ExitFx.beam(exitPoint, def.BeamColor, exit)
	beam.Parent = fxFolder
	local channel: Channel = {
		Player = player,
		Exit = exit,
		StartedAt = now(),
		Duration = def.Channel,
		Anchor = root.Position,
		ExitPoint = exitPoint,
		Waystone = extra.Waystone,
		FinalPortal = extra.FinalPortal,
		ScrollUid = extra.ScrollUid,
		Beam = beam,
	}
	channels[player] = channel
	player:SetAttribute("ChannelExit", exit)
	player:SetAttribute("ChannelStartedAt", channel.StartedAt)
	player:SetAttribute("ChannelDuration", channel.Duration)
	notify(player, { Kind = "Started", Exit = exit, Duration = channel.Duration, StartedAt = channel.StartedAt })
	ExtractionService.ChannelStarted:Fire(player, exit)
	print(`[ExtractionService] {player.Name} started a {def.Channel} s {exit} channel`)
	return true
end

-- Prompts --------------------------------------------------------------------------

local function makePrompt(parent: Instance, objectText: string, seconds: number): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "ExtractPrompt"
	prompt.ActionText = `Channel ({seconds} s)`
	prompt.ObjectText = objectText
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = ExtractionConfig.PromptHoldDuration
	prompt.MaxActivationDistance = ExtractionConfig.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
end

local function inPromptRange(player: Player, point: Vector3): boolean
	local root = getRoot(player)
	return root ~= nil and (root.Position - point).Magnitude <= ExtractionConfig.PromptDistance + 6
end

local function setupExits()
	table.clear(waystonePrompts)
	finalPrompt = nil
	finalPortalPart = nil
	local ruin = RuinService:GetRuinModel()
	if not ruin then
		return
	end
	for _, stone in RuinService:GetActiveWaystones() do
		local floorPoint = stone.Position - Vector3.new(0, stone.Size.Y / 2, 0)
		local anchor = Instance.new("Attachment")
		anchor.Name = "ExtractPromptAnchor"
		anchor.Parent = stone
		anchor.WorldPosition = floorPoint + Vector3.new(0, 3, 0)
		local prompt = makePrompt(anchor, "Waystone", ExtractionConfig.Exits.Waystone.Channel)
		prompt.Triggered:Connect(function(player: Player)
			if stone:GetAttribute("Lost") == true or not inPromptRange(player, floorPoint) then
				return
			end
			startChannel(player, "Waystone", floorPoint, { Waystone = stone })
		end)
		waystonePrompts[stone] = prompt
	end

	local portal = ruin:FindFirstChild("FinalPortal", true)
	if portal and portal:IsA("BasePart") then
		local room = portal.Parent
		local floor = room and room:FindFirstChild("Floor")
		local spot = floor and floor:FindFirstChild("FinalPortalSpot")
		local floorPoint = if spot and spot:IsA("Attachment") then spot.WorldPosition else portal.Position - Vector3.new(0, 9, 0)
		local anchor = Instance.new("Attachment")
		anchor.Name = "ExtractPromptAnchor"
		anchor.Parent = if floor and floor:IsA("BasePart") then floor else portal
		anchor.WorldPosition = floorPoint + Vector3.new(0, 3, 0)
		local prompt = makePrompt(anchor, "Final Portal", ExtractionConfig.Exits.FinalPortal.Channel)
		prompt.Enabled = portal:GetAttribute("Open") == true
		prompt.Triggered:Connect(function(player: Player)
			if portal:GetAttribute("Open") ~= true or not inPromptRange(player, floorPoint) then
				return
			end
			startChannel(player, "FinalPortal", floorPoint, { FinalPortal = portal })
		end)
		finalPrompt = prompt
		finalPortalPart = portal
	end
end

local function refreshPrompts()
	for stone, prompt in waystonePrompts do
		prompt.Enabled = stone:GetAttribute("Lost") ~= true and stone:IsDescendantOf(Workspace)
	end
	local prompt, portal = finalPrompt, finalPortalPart
	if prompt and portal then
		prompt.Enabled = portal:GetAttribute("Open") == true and portal:IsDescendantOf(Workspace)
	end
end

-- Rift Scroll: Use from the bag starts the channel where you stand.
local function onUseRiftScroll(player: Player, character: Model, item: BagItem): LootService.UseResult
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return "Reject"
	end
	local point = floorBelow(root.Position, { character, fxFolder })
	if startChannel(player, "RiftScroll", point, { ScrollUid = item.Uid }) then
		return "Keep" -- removed when the channel completes
	end
	return "Reject"
end

-- The loop -----------------------------------------------------------------------------

local function step()
	local t = now()
	for player, channel in channels do
		local character = player.Character
		local root = getRoot(player)
		local check: ChannelRules.ChannelCheck = {
			alive = player.Parent ~= nil and isAlive(player) and root ~= nil,
			downed = character ~= nil and character:GetAttribute("Downed") == true,
			ragdolled = character ~= nil and character:GetAttribute("Ragdolled") == true,
			castSinceStart = false, -- casts cancel immediately (SpellCast below)
			moved = if root then (root.Position - channel.Anchor).Magnitude else 0,
			exitValid = exitValid(channel),
			inCollapsedArea = root ~= nil and RuinService:IsInCollapsedArea(root.Position),
			raidRunning = raidRunning,
		}
		local reason = ChannelRules.cancelReason(check, ExtractionConfig)
		if reason then
			cancel(player, reason)
		elseif ChannelRules.isComplete(channel.StartedAt, t, channel.Duration) then
			complete(player, channel)
		end
	end

	-- Open portals take squadmates who step within 8 studs.
	local clock = os.clock()
	for i = #portals, 1, -1 do
		local portal = portals[i]
		if clock >= portal.ClosesAt or not raidRunning then
			portal.Beam:Destroy()
			table.remove(portals, i)
			continue
		end
		if portal.Squad == nil then
			continue
		end
		local positions: { [Player]: Vector3 } = {}
		local squads: { [Player]: string } = { [portal.Owner] = portal.Squad }
		for raider in raiders do
			local root = getRoot(raider)
			local squad = raider:GetAttribute("SquadId")
			if root and isAlive(raider) and type(squad) == "string" then
				positions[raider] = root.Position
				squads[raider] = squad
			end
		end
		for _, mate in ChannelRules.squadmatesInRange(portal.Owner, portal.Point, ExtractionConfig.SquadRadius, positions, squads) do
			extract(mate, portal.Exit, true)
		end
	end
end

-- Service lifecycle -------------------------------------------------------------------------

function ExtractionService:Init()
	channelEventRemote = Net.event("ChannelEvent")
	fxFolder = Instance.new("Folder")
	fxFolder.Name = "ExtractionFx"
	fxFolder.Parent = Workspace
	LootService:RegisterUseHandler("RiftScroll", onUseRiftScroll)
	RuinService.RuinBuilt:Connect(function()
		setupExits()
	end)
	RuinService.WingCollapsed:Connect(refreshPrompts)
	RuinService.FinalPortalOpened:Connect(refreshPrompts)
	RuinService.RuinCollapsed:Connect(refreshPrompts)
end

function ExtractionService:Start()
	CombatService.SpellCast:Connect(function(player: Player)
		if channels[player] then
			cancel(player, "Cast")
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		ExtractionService:RemoveRaider(player)
	end)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= ExtractionConfig.CheckInterval then
			elapsed = 0
			step()
		end
	end)
	if RuinService:GetRuinModel() then
		setupExits()
	end
end

-- Public API ---------------------------------------------------------------------------------

function ExtractionService:BeginRaid(players: { Player })
	table.clear(raiders)
	for _, player in players do
		raiders[player] = true
	end
	raidRunning = true
	refreshPrompts()
end

function ExtractionService:RemoveRaider(player: Player)
	if channels[player] then
		cancel(player, if player.Parent then "Died" else "RaidOver")
	end
	raiders[player] = nil
	clearAttributes(player)
end

function ExtractionService:EndRaid()
	raidRunning = false
	for player in channels do
		cancel(player, "RaidOver")
	end
	for _, portal in portals do
		portal.Beam:Destroy()
	end
	table.clear(portals)
	table.clear(raiders)
end

function ExtractionService:IsRaider(player: Player): boolean
	return raiders[player] == true
end

function ExtractionService:IsChannelling(player: Player): boolean
	return channels[player] ~= nil
end

function ExtractionService:GetStash(player: Player): { BagItem }
	return StashStore.get(player)
end

function ExtractionService:ForceExtract(player: Player, exit: ExitKind)
	extract(player, exit, false)
end

return ExtractionService
