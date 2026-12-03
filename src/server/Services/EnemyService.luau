--!strict
--[[
	EnemyService: NPC spawning and state machines (design doc: Enemies; milestone 5).

	- When RuinService builds a ruin, every EnemySpot marker gets an enemy rolled
	  from its room type's table (Config/Enemies.RoomSpawns) and every MimicSpot
	  gets a Mimic disguised as a relic chest. Rolls are seeded from the ruin seed.
	- Each enemy runs the DOC state machine (Shared/Enemies/EnemyStateMachine):
	  Idle -> Alert -> Chase -> Attack, back to Idle after losing its target for 6 s.
	- Noticing (Shared/Enemies/Noticing): 30 studs with line of sight, or the
	  player's Resonance tier range (LootService:GetTier): Glowing 60 studs,
	  Blazing their room and the adjacent rooms.
	- Enemies path with PathfindingService and never go more than one room from
	  the room they spawned in. They die with their room when it collapses.
	- On death they drop Aether Shards (and Mimics may drop a relic) through
	  LootService:SpawnLoot.

	Public API:
		EnemyService:SpawnEnemy(kind, floorPoint, options?) -> Model
		    options: { Facing: Vector3?, Rarity: string?, Dormant: boolean? }
		EnemyService:GetEnemies() -> { EnemyInfo }
		EnemyService:ClearEnemies()
	Signals:
		EnemySpawned(model, kind), EnemyKilled(model, kind, killer: Player?)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Signal = require(Shared.Signal)
local SeededRandom = require(Shared.SeededRandom)
local EnemyTypes = require(Shared.EnemyTypes)
local LootTypes = require(Shared.LootTypes)
local RuinTypes = require(Shared.RuinTypes)
local EnemiesConfig = require(Shared.Config.Enemies)
local LootRoller = require(Shared.Loot.LootRoller)

local Server = script.Parent.Parent
local Projectiles = require(Server.Combat.Projectiles)
local Enemy = require(Server.Enemies.Enemy)
local Armor = require(Server.Enemies.Armor)
local Wisp = require(Server.Enemies.Wisp)
local Mimic = require(Server.Enemies.Mimic)
local RuinService = require(script.Parent.RuinService)
local CombatService = require(script.Parent.CombatService)
local LootService = require(script.Parent.LootService)

type Enemy = Enemy.Enemy
type Target = Enemy.Target
type EnemyKind = EnemyTypes.EnemyKind
type Rarity = LootTypes.Rarity

export type EnemyInfo = {
	Id: number,
	Kind: EnemyKind,
	State: string,
	Health: number,
	Position: Vector3,
	Home: Vector3,
	HomeCell: number?,
	Target: string?,
	Model: Model,
}

export type SpawnOptions = {
	Facing: Vector3?,
	Rarity: Rarity?,
	Dormant: boolean?, -- Mimics only; default true
}

-- Mixed with the ruin seed so enemy rolls don't share a stream with generation or loot.
local ENEMY_SALT = 5000

local BEHAVIOURS: { [EnemyKind]: Enemy.Behaviour } = {
	AnimatedArmor = Armor :: any,
	ArcaneWisp = Wisp :: any,
	Mimic = Mimic :: any,
}

local EnemyService = {
	Priority = 30, -- after RuinService (10) and LootService (20)
	EnemySpawned = Signal.new() :: Signal.Signal<Model, EnemyKind>,
	EnemyKilled = Signal.new() :: Signal.Signal<Model, EnemyKind, Player?>,
}

local enemies: { [number]: Enemy } = {}
local byModel: { [Model]: Enemy } = {}
local targets: { Target } = {}
local targetByPlayer: { [Player]: Target } = {}
local exclude: { Instance } = {}
local debugFolder: Folder
local ruinFolder: Folder? = nil
local spawnedFor: Model? = nil
local debugSeed = Random.new():NextInteger(1, 2 ^ 31 - 1)

-- Players as enemies see them -------------------------------------------------------

local function refreshTargets()
	table.clear(targets)
	table.clear(targetByPlayer)
	table.clear(exclude)
	table.insert(exclude, debugFolder)
	if ruinFolder then
		table.insert(exclude, ruinFolder)
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if not character then
			continue
		end
		table.insert(exclude, character)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local root = character:FindFirstChild("HumanoidRootPart")
		if not (humanoid and humanoid.Health > 0 and root and root:IsA("BasePart")) then
			continue
		end
		if character:GetAttribute("Downed") == true then
			continue -- milestone 7: downed wizards aren't hunted
		end
		local position = root.Position
		local cell = RuinService:GetCellAt(position)
		local target: Target = {
			Player = player,
			Character = character,
			Root = root,
			Position = position,
			Feet = position - Vector3.new(0, 3, 0),
			Aim = position + Vector3.new(0, 0.5, 0),
			Cell = if cell then cell.index else nil,
			Tier = LootService:GetTier(player),
		}
		table.insert(targets, target)
		targetByPlayer[player] = target
	end
	-- Mimic disguises aren't characters, so they'd block sight: leave them in, like any chest.
end

local function roomModelAt(position: Vector3): Instance?
	local cell = RuinService:GetCellAt(position)
	local ruin = RuinService:GetRuinModel()
	if not (cell and ruin) then
		return nil
	end
	local rooms = ruin:FindFirstChild("Rooms")
	return if rooms then rooms:FindFirstChild(`Room_{cell.x}_{cell.y}`) else nil
end

local context: Enemy.Context
context = {
	Targets = function(): { Target }
		return targets
	end,
	TargetOf = function(player: Player): Target?
		return targetByPlayer[player]
	end,
	Layout = function(): RuinTypes.Layout?
		return RuinService:GetLayout()
	end,
	CellAt = function(position: Vector3): number?
		local cell = RuinService:GetCellAt(position)
		return if cell then cell.index else nil
	end,
	IsCollapsed = function(position: Vector3): boolean
		return RuinService:IsInCollapsedArea(position)
	end,
	Exclude = function(): { Instance }
		return exclude
	end,
	RoomModelAt = roomModelAt,
	SpawnDrop = function(item: LootTypes.BagItem, floorPoint: Vector3)
		LootService:SpawnLoot(item, floorPoint)
	end,
	ApplyDamage = function(character: Model, amount: number, source): number
		return CombatService:ApplyDamage(character, amount, source)
	end,
	FireProjectile = function(spell, source, origin: Vector3, direction: Vector3)
		Projectiles.spawn(spell, source, origin, direction, 0)
	end,
	OnDied = function(enemy: Enemy)
		local killer = enemy.LastAttacker
		print(`[EnemyService] {enemy.Def.DisplayName} #{enemy.Id} died{if killer then ` (killed by {killer.Name})` else ""}`)
		EnemyService.EnemyKilled:Fire(enemy.Model, enemy.Kind, killer)
	end,
	OnRemoved = function(enemy: Enemy)
		enemies[enemy.Id] = nil
		byModel[enemy.Model] = nil
	end,
}

-- Spawning ----------------------------------------------------------------------------

local function spawn(kind: EnemyKind, floorPoint: Vector3, folder: Instance, seed: number, options: SpawnOptions?): Enemy
	local behaviour = BEHAVIOURS[kind]
	assert(behaviour, `[EnemyService] no behaviour for {kind}`)
	local cell = RuinService:GetCellAt(floorPoint + Vector3.new(0, 1, 0))
	local enemy = Enemy.new({
		Kind = kind,
		Home = floorPoint,
		Facing = if options then options.Facing else nil,
		HomeCell = if cell then cell.index else nil,
		Folder = folder,
		Seed = seed,
		Rarity = if options then options.Rarity else nil,
		Context = context,
		Behaviour = behaviour,
	})
	if kind == "Mimic" and options and options.Dormant == false then
		enemy.Brain.State = "Idle"
		enemy.Model:SetAttribute("EnemyState", "Idle")
	end
	enemies[enemy.Id] = enemy
	byModel[enemy.Model] = enemy
	Enemy.start(enemy)
	EnemyService.EnemySpawned:Fire(enemy.Model, kind)
	return enemy
end

local function removeIn(folder: Instance)
	for _, enemy in enemies do
		if enemy.Folder == folder then
			Enemy.remove(enemy)
		end
	end
end

local function spawnRuinEnemies(layout: RuinTypes.Layout)
	local ruin = RuinService:GetRuinModel()
	if not ruin or ruin == spawnedFor then
		return
	end
	spawnedFor = ruin
	local folder = Instance.new("Folder")
	folder.Name = "Enemies"
	folder.Parent = ruin
	ruinFolder = folder
	folder.Destroying:Connect(function()
		removeIn(folder)
		if ruinFolder == folder then
			ruinFolder = nil
		end
	end)
	refreshTargets()

	local rooms = ruin:FindFirstChild("Rooms")
	if not rooms then
		return
	end
	local counts: { [string]: number } = {}
	local total = 0
	for _, room in rooms:GetChildren() do
		local floor = room:FindFirstChild("Floor")
		local cellIndex = room:GetAttribute("CellIndex")
		local roomType = room:GetAttribute("RoomType")
		local ring = room:GetAttribute("Ring")
		if not (floor and type(cellIndex) == "number" and type(roomType) == "string" and type(ring) == "string") then
			continue
		end
		local rng = SeededRandom.new(SeededRandom.derive(layout.seed, ENEMY_SALT + cellIndex))
		-- Children in a fixed order so a seed always places the same enemies.
		local markers: { Attachment } = {}
		for _, marker in floor:GetChildren() do
			if marker:IsA("Attachment") and (marker.Name == "EnemySpot" or marker.Name == "MimicSpot") then
				table.insert(markers, marker)
			end
		end
		table.sort(markers, function(a: Attachment, b: Attachment): boolean
			local pa, pb = a.WorldPosition, b.WorldPosition
			if pa.X ~= pb.X then
				return pa.X < pb.X
			end
			return pa.Z < pb.Z
		end)
		for _, marker in markers do
			local kind: EnemyKind?
			local options: SpawnOptions = {}
			if marker.Name == "MimicSpot" then
				kind = "Mimic"
				options.Rarity = LootRoller.rollRarity(rng, LootRoller.rarityRollsFor(roomType, ring))
			else
				local spawnTable = EnemiesConfig.RoomSpawns[roomType]
				kind = if spawnTable then rng:WeightedPick(spawnTable) else nil
			end
			if not kind then
				continue
			end
			local angle = rng:NextNumber(0, 2 * math.pi)
			options.Facing = Vector3.new(math.cos(angle), 0, math.sin(angle))
			spawn(kind, marker.WorldPosition, folder, rng:NextUInt32(), options)
			total += 1
			counts[kind] = (counts[kind] or 0) + 1
		end
	end
	local parts: { string } = {}
	for kind, n in counts do
		table.insert(parts, `{n} {kind}`)
	end
	table.sort(parts)
	print(`[EnemyService] Seed {layout.seed}: spawned {total} enemies ({table.concat(parts, ", ")})`)
end

-- Service lifecycle ---------------------------------------------------------------------

function EnemyService:Init()
	debugFolder = Instance.new("Folder")
	debugFolder.Name = "DebugEnemies"
	debugFolder.Parent = Workspace
	-- Connect in Init: RuinService's Studio loop can build a ruin as soon as it starts.
	RuinService.RuinBuilt:Connect(spawnRuinEnemies)
end

function EnemyService:Start()
	CombatService.Damaged:Connect(function(victim: Model, _dealt: number, source)
		local enemy = byModel[victim]
		if enemy then
			Enemy.onHit(enemy, source.Attacker)
		end
	end)
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed >= EnemiesConfig.Behaviour.SenseInterval then
			elapsed = 0
			refreshTargets()
		end
	end)
	refreshTargets()
	local layout = RuinService:GetLayout()
	if layout then
		spawnRuinEnemies(layout)
	end
end

-- Public API ------------------------------------------------------------------------------

-- Spawns one enemy standing on `floorPoint`. Inside the ruin it's leashed to the
-- room under it; elsewhere (Studio tests) to Config.Enemies.Behaviour.LeashStuds.
function EnemyService:SpawnEnemy(kind: EnemyKind, floorPoint: Vector3, options: SpawnOptions?): Model
	local inRuin = ruinFolder ~= nil and RuinService:GetCellAt(floorPoint + Vector3.new(0, 1, 0)) ~= nil
	local folder: Instance = if inRuin and ruinFolder then ruinFolder else debugFolder
	debugSeed += 1
	local enemy = spawn(kind, floorPoint, folder, debugSeed, options)
	return enemy.Model
end

function EnemyService:GetEnemies(): { EnemyInfo }
	local list: { EnemyInfo } = {}
	for id, enemy in enemies do
		local target = enemy.Brain.Target
		table.insert(list, {
			Id = id,
			Kind = enemy.Kind,
			State = enemy.Brain.State,
			Health = enemy.Humanoid.Health,
			Position = Enemy.feet(enemy),
			Home = enemy.Home,
			HomeCell = enemy.HomeCell,
			Target = if typeof(target) == "Instance" then target.Name else nil,
			Model = enemy.Model,
		})
	end
	table.sort(list, function(a: EnemyInfo, b: EnemyInfo): boolean
		return a.Id < b.Id
	end)
	return list
end

function EnemyService:ClearEnemies()
	for _, enemy in enemies do
		Enemy.remove(enemy)
	end
end

return EnemyService
