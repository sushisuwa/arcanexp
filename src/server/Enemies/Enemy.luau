--!strict
--[[
	Enemy: one server-controlled NPC. Shared by every kind:

	  * a brain loop that senses players (Noticing), advances the state machine
	    (EnemyStateMachine) and hands the current state to the kind's behaviour
	    (Armor / Wisp / Mimic), which moves and attacks;
	  * movement through Navigator, kept inside the leash (DOC: never more than one
	    room from the room it spawned in);
	  * the "!" / "?" bubble when it notices or loses someone;
	  * death: Aether Shard drops (and the Mimic's relic), corpse, cleanup;
	  * dying with its room when the Unraveling collapses it.

	EnemyService creates enemies and gives them a Context (how to reach the rest
	of the game), so this file never requires a service.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local EnemyTypes = require(Shared.EnemyTypes)
local LootTypes = require(Shared.LootTypes)
local RuinTypes = require(Shared.RuinTypes)
local Types = require(Shared.Types)
local SeededRandom = require(Shared.SeededRandom)
local EnemiesConfig = require(Shared.Config.Enemies)
local Noticing = require(Shared.Enemies.Noticing)
local StateMachine = require(Shared.Enemies.EnemyStateMachine)
local LootRoller = require(Shared.Loot.LootRoller)

local EnemyRigs = require(script.Parent.EnemyRigs)
local Navigator = require(script.Parent.Navigator)
local Chill = require(script.Parent.Parent.Combat.Chill)

type EnemyDef = EnemyTypes.EnemyDef
type EnemyKind = EnemyTypes.EnemyKind
type EnemyState = EnemyTypes.EnemyState
type Brain = EnemyTypes.Brain
type Senses = EnemyTypes.Senses
type TierDef = LootTypes.TierDef
type BagItem = LootTypes.BagItem
type Rarity = LootTypes.Rarity
type Layout = RuinTypes.Layout
type DamageSource = Types.DamageSource
type SpellDef = Types.SpellDef

-- A player as enemies see them, refreshed by EnemyService a few times a second.
export type Target = {
	Player: Player,
	Character: Model,
	Root: BasePart,
	Position: Vector3, -- HumanoidRootPart
	Feet: Vector3, -- floor level under them
	Aim: Vector3, -- chest: where bolts and sight lines go
	Cell: number?, -- ruin cell index, nil outside the grid
	Tier: TierDef, -- Resonance tier
}

export type Context = {
	Targets: () -> { Target },
	TargetOf: (player: Player) -> Target?,
	Layout: () -> Layout?,
	CellAt: (position: Vector3) -> number?,
	IsCollapsed: (position: Vector3) -> boolean,
	Exclude: () -> { Instance }, -- bodies that never block sight (all characters and enemies)
	RoomModelAt: (position: Vector3) -> Instance?,
	SpawnDrop: (item: BagItem, floorPoint: Vector3) -> (),
	ApplyDamage: (character: Model, amount: number, source: DamageSource) -> number,
	FireProjectile: (spell: SpellDef, source: DamageSource, origin: Vector3, direction: Vector3) -> (),
	OnDied: (enemy: Enemy) -> (),
	OnRemoved: (enemy: Enemy) -> (),
}

export type Behaviour = {
	-- Called once after the model (or the Mimic's disguise) is in the world.
	setup: (enemy: Enemy) -> (),
	-- Called every brain tick with the current state. May yield (attacks).
	act: (enemy: Enemy, now: number) -> (),
	stateChanged: ((enemy: Enemy, from: EnemyState, to: EnemyState) -> ())?,
	-- Every Heartbeat (the Wisp's floating movement).
	heartbeat: ((enemy: Enemy, dt: number) -> ())?,
	-- Where the enemy is when its body isn't in the world (a disguised Mimic).
	position: ((enemy: Enemy) -> Vector3)?,
	died: ((enemy: Enemy) -> ())?,
	removed: ((enemy: Enemy) -> ())?,
}

export type Enemy = {
	Id: number,
	Kind: EnemyKind,
	Def: EnemyDef,
	Rig: EnemyRigs.Rig,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Brain: Brain,
	Home: Vector3, -- floor point it spawned on
	HomeCell: number?,
	Folder: Instance, -- where the body lives
	Nav: Navigator.Navigator,
	Alive: boolean,
	Removed: boolean,
	Context: Context,
	Behaviour: Behaviour,
	Rng: SeededRandom.SeededRandom,
	LastKnown: Vector3?, -- last floor point the target was sensed at
	LastAttacker: Player?,
	Rarity: Rarity?, -- Mimic: the relic it pretends to be (and may drop)
	Data: { [string]: any }, -- per-kind state
	Connections: { RBXScriptConnection },
	WasRagdolled: boolean,
}

local Enemy = {}

local Behaviour = EnemiesConfig.Behaviour
local nextId = 0

local function rootHeight(def: EnemyDef): number
	return (EnemyRigs.RootHeight[def.Kind] or 0) + (def.Move.HoverHeight or 0)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Position helpers --------------------------------------------------------------

-- Floor point under the enemy.
function Enemy.feet(enemy: Enemy): Vector3
	local custom = enemy.Behaviour.position
	if custom then
		return custom(enemy)
	end
	return enemy.Root.Position - Vector3.new(0, rootHeight(enemy.Def), 0)
end

function Enemy.eye(enemy: Enemy): Vector3
	local custom = enemy.Behaviour.position
	if custom then
		return custom(enemy) + Vector3.new(0, 2, 0)
	end
	return enemy.Root.Position + Vector3.new(0, Behaviour.EyeHeight, 0)
end

-- Inside the rooms this enemy may enter? (DOC: its spawn room and the rooms next to it.)
function Enemy.inLeash(enemy: Enemy, position: Vector3): boolean
	local layout = enemy.Context.Layout()
	local home = enemy.HomeCell
	if layout and home then
		local cell = enemy.Context.CellAt(position)
		return cell ~= nil and Noticing.withinLeash(layout, home, cell, Behaviour.LeashRooms)
	end
	return flat(position - enemy.Home).Magnitude <= Behaviour.LeashStuds
end

function Enemy.lineOfSight(enemy: Enemy, from: Vector3, to: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = enemy.Context.Exclude()
	return Workspace:Raycast(from, to - from, params) == nil
end

-- Movement ------------------------------------------------------------------------

-- Heads for `goal` (a floor point) at `speed`. Floaters set a move point the
-- behaviour's heartbeat follows; walkers use Humanoid:MoveTo.
function Enemy.moveTo(enemy: Enemy, goal: Vector3, speed: number, now: number)
	speed *= Chill.factor(enemy.Model) -- Frost Lance
	local point = Navigator.nextPoint(enemy.Nav, Enemy.feet(enemy), goal, now)
	if enemy.Def.Move.HoverHeight then
		enemy.Data.MovePoint = point
		enemy.Data.MoveSpeed = speed
		return
	end
	if point then
		enemy.Humanoid.WalkSpeed = speed
		enemy.Humanoid:MoveTo(point)
	else
		Enemy.stop(enemy)
	end
end

function Enemy.stop(enemy: Enemy)
	if enemy.Def.Move.HoverHeight then
		enemy.Data.MovePoint = nil
		return
	end
	if enemy.Humanoid.Parent then
		enemy.Humanoid:MoveTo(enemy.Root.Position)
	end
end

function Enemy.face(enemy: Enemy, point: Vector3)
	local root = enemy.Root
	local look = flat(point - root.Position)
	if look.Magnitude < 0.1 or enemy.Def.Move.HoverHeight then
		return
	end
	root.CFrame = CFrame.lookAt(root.Position, root.Position + look.Unit)
end

-- Idle: wander back to where it spawned.
function Enemy.returnHome(enemy: Enemy, now: number)
	if flat(Enemy.feet(enemy) - enemy.Home).Magnitude > Behaviour.HomeTolerance then
		Enemy.moveTo(enemy, enemy.Home, enemy.Def.Move.ReturnSpeed, now)
	else
		Enemy.stop(enemy)
	end
end

-- The current target, if they're still alive and in the raid.
function Enemy.target(enemy: Enemy): Target?
	local player = enemy.Brain.Target
	if typeof(player) == "Instance" and player:IsA("Player") then
		return enemy.Context.TargetOf(player)
	end
	return nil
end

function Enemy.source(enemy: Enemy): DamageSource
	return { Kind = "Enemy", AttackerCharacter = enemy.Model }
end

-- Bubble ("!" when it notices you, "?" when it gives up) -----------------------------

local function bubble(enemy: Enemy, text: string, color: Color3, duration: number)
	local head = enemy.Model:FindFirstChild("Head")
	local adornee: Instance = if head and head:IsA("BasePart") then head else enemy.Root
	local old = adornee:FindFirstChild("EnemyBubble")
	if old then
		old:Destroy()
	end
	local gui = Instance.new("BillboardGui")
	gui.Name = "EnemyBubble"
	gui.Size = UDim2.fromOffset(40, 40)
	gui.StudsOffsetWorldSpace = Vector3.new(0, 3.2, 0)
	-- Not AlwaysOnTop: walls hide it (no free wallhack), and AlwaysOnTop
	-- billboards didn't draw at all in Jalen's Studio playtests.
	gui.AlwaysOnTop = false
	gui.LightInfluence = 0
	gui.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = color
	label.TextStrokeTransparency = 0
	label.TextScaled = true
	label.Font = Enum.Font.GothamBlack
	label.Parent = gui
	gui.Parent = adornee
	task.delay(duration, function()
		if gui.Parent then
			TweenService:Create(label, TweenInfo.new(0.25), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
			task.wait(0.3)
			gui:Destroy()
		end
	end)
end

-- Senses --------------------------------------------------------------------------

local function noticeInput(enemy: Enemy, target: Target, myCell: number?, layout: Layout?, eye: Vector3): (boolean, boolean, number)
	local distance = (target.Position - Enemy.feet(enemy) - Vector3.new(0, 3, 0)).Magnitude
	local roomDistance: number? = nil
	if layout and myCell and target.Cell then
		roomDistance = Noticing.roomDistance(layout, myCell, target.Cell)
	end
	local maxRange = math.max(target.Tier.NoticeRange, Behaviour.ChaseSightRange)
	local los = distance <= maxRange and Enemy.lineOfSight(enemy, eye, target.Aim)
	local notices = Noticing.canNotice({
		Distance = distance,
		LineOfSight = los,
		Tier = target.Tier,
		RoomDistance = roomDistance,
	})
	return notices, los, distance
end

function Enemy.sense(enemy: Enemy, now: number): Senses
	local context = enemy.Context
	local layout = context.Layout()
	local feet = Enemy.feet(enemy)
	local eye = Enemy.eye(enemy)
	local myCell = context.CellAt(feet + Vector3.new(0, 1, 0))
	local dormant = enemy.Brain.State == "Dormant"
	local lunge = enemy.Def.Lunge

	local senses: Senses = {
		Now = now,
		Noticed = nil,
		TargetSensed = false,
		TargetInLeash = false,
		TargetAlive = false,
		InAttackRange = false,
		Revealed = nil,
	}

	if dormant then
		-- DOC: a Mimic reveals only when a player is within 6 studs or tries to open it.
		local pending = enemy.Data.RevealedBy
		if pending and context.TargetOf(pending) then
			senses.Revealed = pending
		elseif lunge then
			for _, target in context.Targets() do
				if (target.Feet - feet).Magnitude <= lunge.RevealDistance then
					senses.Revealed = target.Player
					break
				end
			end
		end
		return senses
	end

	local state = enemy.Brain.State
	if state == "Idle" then
		local best: Target? = nil
		local bestDistance = math.huge
		for _, target in context.Targets() do
			if not Enemy.inLeash(enemy, target.Feet) then
				continue -- it can't reach them, so it doesn't start a hunt
			end
			local notices, _, distance = noticeInput(enemy, target, myCell, layout, eye)
			if notices and distance < bestDistance then
				best, bestDistance = target, distance
			end
		end
		senses.Noticed = if best then best.Player else nil
		return senses
	end

	local target = Enemy.target(enemy)
	if not target then
		return senses
	end
	senses.TargetAlive = true
	local notices, los, distance = noticeInput(enemy, target, myCell, layout, eye)
	senses.TargetSensed = notices or (los and distance <= Behaviour.ChaseSightRange)
	senses.TargetInLeash = Enemy.inLeash(enemy, target.Feet)
	if senses.TargetSensed then
		enemy.LastKnown = target.Feet
	end
	enemy.Data.TargetSensed = senses.TargetSensed
	enemy.Data.TargetLOS = los

	local def = enemy.Def
	local flatDistance = flat(target.Feet - feet).Magnitude
	local dy = math.abs(target.Feet.Y - feet.Y)
	if def.Melee then
		senses.InAttackRange = flatDistance <= def.Melee.Range and dy < 5
	elseif def.Ranged then
		senses.InAttackRange = distance <= def.Ranged.FireRange and los
	elseif lunge then
		senses.InAttackRange = flatDistance <= lunge.Range and dy < 5 and los
	end
	return senses
end

-- Lifecycle -----------------------------------------------------------------------

local function setStateAttribute(enemy: Enemy)
	enemy.Model:SetAttribute("EnemyState", enemy.Brain.State)
end

local function onStateChanged(enemy: Enemy, from: EnemyState, to: EnemyState)
	setStateAttribute(enemy)
	if to == "Alert" then
		bubble(enemy, "!", Color3.fromRGB(255, 220, 60), Behaviour.AlertDuration + 0.4)
	elseif to == "Idle" and (from == "Chase" or from == "Attack" or from == "Flee") then
		bubble(enemy, "?", Color3.fromRGB(200, 200, 220), 1.2)
		Navigator.reset(enemy.Nav)
	end
	local hook = enemy.Behaviour.stateChanged
	if hook then
		hook(enemy, from, to)
	end
end

-- Applies the state machine result and tells the behaviour.
function Enemy.advance(enemy: Enemy, senses: Senses)
	local before = enemy.Brain.State
	StateMachine.step(enemy.Brain, enemy.Def, senses, Behaviour)
	if enemy.Brain.State ~= before then
		onStateChanged(enemy, before, enemy.Brain.State)
	end
end

-- Sets the state directly (the Mimic going back into disguise).
function Enemy.forceState(enemy: Enemy, state: EnemyState)
	local before = enemy.Brain.State
	enemy.Brain.State = state
	enemy.Brain.StateSince = os.clock()
	enemy.Brain.Target = nil
	if before ~= state then
		onStateChanged(enemy, before, state)
	end
end

-- Being hurt (EnemyService calls this from CombatService.Damaged).
function Enemy.onHit(enemy: Enemy, attacker: Player?)
	if not enemy.Alive then
		return
	end
	if attacker then
		enemy.LastAttacker = attacker
	end
	local before = enemy.Brain.State
	StateMachine.onHit(enemy.Brain, enemy.Def, attacker, os.clock(), Behaviour)
	if enemy.Brain.State ~= before then
		onStateChanged(enemy, before, enemy.Brain.State)
	end
end

local function floorBelow(enemy: Enemy, position: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = enemy.Context.Exclude()
	local hit = Workspace:Raycast(position + Vector3.new(0, 2, 0), Vector3.new(0, -40, 0), params)
	return if hit then hit.Position else enemy.Home
end

-- DOC: enemies drop Aether Shards (Armor 3-5, Wisp 1-2, Mimic 8-12); Mimics have
-- a 50% chance to drop a relic.
local function dropLoot(enemy: Enemy)
	local def = enemy.Def
	local center = Enemy.feet(enemy)
	local drops: { BagItem } = {}
	local shards = enemy.Rng:NextInteger(def.ShardDrop.min, def.ShardDrop.max)
	if shards > 0 then
		table.insert(drops, LootRoller.makeItem("AetherShards", shards))
	end
	if def.RelicDropChance > 0 and enemy.Rng:NextNumber() < def.RelicDropChance then
		local relic = LootRoller.makeItem("Relic", 1)
		relic.Rarity = enemy.Rarity or LootRoller.rollRarity(enemy.Rng, 1)
		table.insert(drops, relic)
	end
	for i, item in drops do
		local angle = (i - 1) * math.pi * 0.8
		local offset = if #drops > 1 then Vector3.new(math.cos(angle), 0, math.sin(angle)) * 1.8 else Vector3.zero
		local point = floorBelow(enemy, center + offset)
		local ok, err = pcall(enemy.Context.SpawnDrop, item, point)
		if not ok then
			warn(`[Enemy] drop failed: {err}`)
		end
	end
end

-- Removes the enemy for good (no drops). Used for collapses and ruin teardown.
function Enemy.remove(enemy: Enemy)
	if enemy.Removed then
		return
	end
	enemy.Removed = true
	enemy.Alive = false
	StateMachine.kill(enemy.Brain, os.clock())
	for _, connection in enemy.Connections do
		connection:Disconnect()
	end
	table.clear(enemy.Connections)
	local hook = enemy.Behaviour.removed
	if hook then
		pcall(hook, enemy)
	end
	enemy.Model:Destroy()
	enemy.Context.OnRemoved(enemy)
end

local function die(enemy: Enemy)
	if not enemy.Alive then
		return
	end
	enemy.Alive = false
	StateMachine.kill(enemy.Brain, os.clock())
	setStateAttribute(enemy)
	local hook = enemy.Behaviour.died
	if hook then
		pcall(hook, enemy)
	end
	if not enemy.Context.IsCollapsed(enemy.Root.Position) then
		dropLoot(enemy)
	end
	enemy.Context.OnDied(enemy)
	task.delay(Behaviour.CorpseLifetime, function()
		if enemy.Removed then
			return
		end
		for _, descendant in enemy.Model:GetDescendants() do
			if descendant:IsA("BasePart") then
				TweenService:Create(descendant, TweenInfo.new(0.6), { Transparency = 1 }):Play()
			end
		end
		task.wait(0.7)
		Enemy.remove(enemy)
	end)
end

local function tick(enemy: Enemy)
	local now = os.clock()
	local model = enemy.Model
	if model:GetAttribute("Ragdolled") == true then
		enemy.WasRagdolled = true
		return
	end
	if enemy.WasRagdolled then
		enemy.WasRagdolled = false
		Navigator.reset(enemy.Nav)
		Enemy.claimPhysics(enemy)
	end
	local position = Enemy.feet(enemy)
	if enemy.Context.IsCollapsed(position + Vector3.new(0, 1, 0)) or position.Y < enemy.Home.Y - 60 then
		Enemy.remove(enemy) -- fell with its room
		return
	end
	local senses = Enemy.sense(enemy, now)
	Enemy.advance(enemy, senses)
	enemy.Behaviour.act(enemy, now)
end

-- The server simulates enemy bodies (never a nearby player's client).
function Enemy.claimPhysics(enemy: Enemy)
	if enemy.Model.Parent == nil then
		return
	end
	for _, descendant in enemy.Model:GetDescendants() do
		if descendant:IsA("BasePart") and not descendant.Anchored then
			pcall(function()
				if descendant:CanSetNetworkOwnership() then
					descendant:SetNetworkOwner(nil)
				end
			end)
		end
	end
end

export type SpawnOptions = {
	Kind: EnemyKind,
	Home: Vector3, -- floor point
	Facing: Vector3?, -- look direction
	HomeCell: number?,
	Folder: Instance,
	Seed: number,
	Rarity: Rarity?,
	Context: Context,
	Behaviour: Behaviour,
}

function Enemy.new(options: SpawnOptions): Enemy
	local def = EnemiesConfig.get(options.Kind)
	assert(def, `[Enemy] unknown kind {options.Kind}`)
	nextId += 1
	local height = rootHeight(def)
	local look = options.Facing or Vector3.new(0, 0, -1)
	local rootPosition = options.Home + Vector3.new(0, height, 0)
	local cframe = CFrame.lookAt(rootPosition, rootPosition + flat(look))

	local rig: EnemyRigs.Rig
	if def.Kind == "AnimatedArmor" then
		rig = EnemyRigs.armor(def, cframe)
	elseif def.Kind == "ArcaneWisp" then
		rig = EnemyRigs.wisp(def, cframe)
	else
		rig = EnemyRigs.mimic(def, cframe)
	end
	rig.Model:SetAttribute("EnemyId", nextId)

	local enemy: Enemy
	local exclude = options.Context.Exclude()
	enemy = {
		Id = nextId,
		Kind = def.Kind,
		Def = def,
		Rig = rig,
		Model = rig.Model,
		Humanoid = rig.Humanoid,
		Root = rig.Root,
		Brain = StateMachine.newBrain(os.clock(), def.Lunge ~= nil),
		Home = options.Home,
		HomeCell = options.HomeCell,
		Folder = options.Folder,
		Nav = Navigator.new(def.Move, function(position: Vector3): boolean
			return Enemy.inLeash(enemy, position)
		end, exclude),
		Alive = true,
		Removed = false,
		Context = options.Context,
		Behaviour = options.Behaviour,
		Rng = SeededRandom.new(options.Seed),
		LastKnown = nil,
		LastAttacker = nil,
		Rarity = options.Rarity,
		Data = {},
		Connections = {},
		WasRagdolled = false,
	}
	setStateAttribute(enemy)
	table.insert(enemy.Connections, enemy.Humanoid.Died:Connect(function()
		die(enemy)
	end))
	return enemy
end

-- Puts the enemy in the world and starts its brain.
function Enemy.start(enemy: Enemy)
	enemy.Behaviour.setup(enemy)
	local heartbeat = enemy.Behaviour.heartbeat
	if heartbeat then
		table.insert(enemy.Connections, RunService.Heartbeat:Connect(function(dt: number)
			if enemy.Alive then
				heartbeat(enemy, dt)
			end
		end))
	end
	-- Stagger brains so 40 enemies don't all think on the same frame.
	local offset = enemy.Rng:NextNumber(0, Behaviour.ThinkInterval)
	task.spawn(function()
		task.wait(offset)
		local failures = 0
		while enemy.Alive do
			Navigator.setExclude(enemy.Nav, enemy.Context.Exclude())
			local ok, err = pcall(tick, enemy)
			if not ok then
				failures += 1
				if failures <= 3 then
					warn(`[Enemy] {enemy.Kind} #{enemy.Id} tick failed: {err}`)
				end
			end
			task.wait(Behaviour.ThinkInterval)
		end
	end)
end

return Enemy
