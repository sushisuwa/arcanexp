--!strict
--[[
	LootService: loot spawns, raid bags, pickup, Resonance and the aura
	(design doc: Loot and Resonance; milestone 4).

	- When RuinService builds a ruin, every LootSpot marker gets an item rolled
	  from its room type's loot table (Config/Items.RoomLoot). Rolls are seeded
	  from the ruin seed, so a seed always places the same loot.
	- Each player has an 8-slot bag that exists only here, in server memory
	  (DOC build rule 4). The owner's client gets copies through Net "BagChanged".
	- F on a pickup (ProximityPrompt) puts it in the bag after server checks:
	  alive, not ragdolled/downed, in range, rate limit, room not collapsed.
	- A relic's rarity is shown on pickup; its real identity is rolled here at
	  pickup and never sent to clients (revealed by the Tower altar, milestone 8).
	- Resonance = sum of carried relics' Resonance -> tier (Config/Relics.Tiers).
	  The tier is replicated as the "ResonanceTier" attribute on the player and
	  the character; the server adds particles + light, and each client draws
	  the Highlight (so Blazing can show through walls only within 120 studs).

	Public API:
		LootService:GetBag(player) -> BagSlots (copy)
		LootService:GetResonance(player) -> number
		LootService:GetTier(player) -> TierDef          -- enemies use NoticeRange / NoticeRoomRadius
		LootService:GiveItem(player, item, silent?) -> number added
		LootService:NewUid() -> number
		LootService:TakeAll(player) -> { BagItem }      -- extraction / death drops (milestones 6-7)
		LootService:RemoveItem(player, uid) -> BagItem? -- e.g. a Rift Scroll consumed by its channel
		LootService:UseCharge(player, uid) -> number?   -- a Spell Page cast; returns charges left (milestone 7)
		LootService:RegisterUseHandler(kind, handler)   -- items whose Use another service runs (Rift Scroll)
		LootService:GetRelicIdentity(uid) -> RelicIdentity?
		LootService:SpawnLoot(item, floorPoint) -> Model -- enemy drops (milestone 5)
	Signals:
		BagChanged(player, slots), TierChanged(player, tierId, resonance),
		BagLost(player, items)   -- the bag was emptied by death or leaving (raid results)
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Net = require(Shared.Net)
local Signal = require(Shared.Signal)
local SeededRandom = require(Shared.SeededRandom)
local LootTypes = require(Shared.LootTypes)
local RuinTypes = require(Shared.RuinTypes)
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local Bag = require(Shared.Loot.Bag)
local LootRoller = require(Shared.Loot.LootRoller)
local Resonance = require(Shared.Loot.Resonance)

local Pickups = require(script.Parent.Parent.Loot.Pickups)
local RuinService = require(script.Parent.RuinService)
local CombatService = require(script.Parent.CombatService)

type BagItem = LootTypes.BagItem
type BagSlots = LootTypes.BagSlots
type BagNotice = LootTypes.BagNotice
type TierDef = LootTypes.TierDef
type TierId = LootTypes.TierId
type RelicIdentity = LootTypes.RelicIdentity
type Bag = Bag.Bag

type PickupRecord = {
	Id: number,
	Item: BagItem,
	Model: Model,
	Prompt: ProximityPrompt,
}

-- Mixed with the ruin seed so loot rolls don't share a stream with generation.
local LOOT_SALT = 4000
-- The tag clients watch to draw Resonance Highlights (AuraController).
local AURA_TAG = "ResonanceAura"

local LootService = {
	Priority = 20, -- after RuinService (10)
	AuraTag = AURA_TAG,
	BagChanged = Signal.new() :: Signal.Signal<Player, BagSlots>,
	TierChanged = Signal.new() :: Signal.Signal<Player, TierId, number>,
	BagLost = Signal.new() :: Signal.Signal<Player, { BagItem }>,
}

-- A use handler decides what Use does for an item kind: "Consume" removes one now,
-- "Keep" leaves it in the bag (the handler may remove it later), "Reject" shows "can't use".
export type UseResult = "Consume" | "Keep" | "Reject"
export type UseHandler = (player: Player, character: Model, item: BagItem) -> UseResult
local useHandlers: { [string]: UseHandler } = {}

local bags: { [Player]: Bag } = {}
local tiers: { [Player]: TierId } = {}
local lastAction: { [Player]: number } = {}
local identities: { [number]: RelicIdentity } = {}
local pickups: { [number]: PickupRecord } = {}
local nextUid = 0
local nextPickupId = 0
local lootSpawnedFor: Model? = nil
-- Identities are rolled at pickup, so they don't need to be reproducible.
local identityRng = SeededRandom.new(Random.new():NextInteger(1, 2 ^ 31 - 1))

local bagChangedRemote: RemoteEvent
local looseFolder: Folder

local function newUid(): number
	nextUid += 1
	return nextUid
end

local function getBag(player: Player): Bag
	local bag = bags[player]
	if not bag then
		bag = Bag.new(ItemsConfig.BagSlots)
		bags[player] = bag
	end
	return bag
end

local function aliveCharacter(player: Player): (Model?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (humanoid and humanoid.Health > 0 and root and root:IsA("BasePart")) then
		return nil, nil
	end
	return character, root
end

local function rateLimited(player: Player): boolean
	local t = os.clock()
	if t - (lastAction[player] or -math.huge) < ItemsConfig.Pickup.MinInterval then
		return true
	end
	lastAction[player] = t
	return false
end

-- Aura ------------------------------------------------------------------------

-- Server half of the aura: particles and a light on the root part (everyone
-- sees them). The Highlight is drawn per viewer by the client.
local function applyAura(model: Model, tier: TierDef)
	model:SetAttribute("ResonanceTier", tier.Id)
	if not CollectionService:HasTag(model, AURA_TAG) then
		CollectionService:AddTag(model, AURA_TAG)
	end
	local root = model:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local emitter = root:FindFirstChild("ResonanceParticles")
	if not (emitter and emitter:IsA("ParticleEmitter")) then
		local new = Instance.new("ParticleEmitter")
		new.Name = "ResonanceParticles"
		new.LightEmission = 1
		new.LightInfluence = 0
		new.Lifetime = NumberRange.new(0.8, 1.4)
		new.Speed = NumberRange.new(0.5, 2)
		new.SpreadAngle = Vector2.new(180, 180)
		new.Acceleration = Vector3.new(0, 2.5, 0)
		new.Shape = Enum.ParticleEmitterShape.Box
		new.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
		new.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		})
		new.Parent = root
		emitter = new
	end
	local light = root:FindFirstChild("ResonanceLight")
	if not (light and light:IsA("PointLight")) then
		local new = Instance.new("PointLight")
		new.Name = "ResonanceLight"
		new.Shadows = false
		new.Parent = root
		light = new
	end
	local e = emitter :: ParticleEmitter
	local l = light :: PointLight
	local aura = tier.Aura
	if aura then
		e.Color = ColorSequence.new(aura.ParticleColor)
		e.Rate = aura.ParticleRate
		e.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, aura.ParticleSize),
			NumberSequenceKeypoint.new(1, 0),
		})
		e.Enabled = true
		l.Color = aura.HighlightColor
		l.Range = aura.LightRange
		l.Brightness = aura.LightBrightness
		l.Enabled = true
	else
		e.Enabled = false
		l.Enabled = false
	end
end

-- Replication -------------------------------------------------------------------

local function pushBag(player: Player, notice: BagNotice?)
	local bag = getBag(player)
	local resonance = Bag.resonance(bag)
	local tier = Resonance.tierFor(resonance)
	player:SetAttribute("Resonance", resonance)
	player:SetAttribute("ResonanceTier", tier.Id)
	player:SetAttribute("BagUsed", Bag.usedSlots(bag))

	local character = player.Character
	if character then
		applyAura(character, tier)
	end
	local previous = tiers[player]
	tiers[player] = tier.Id

	local slots = Bag.snapshot(bag)
	local payload: LootTypes.BagChangedPayload = {
		Slots = slots,
		Resonance = resonance,
		Tier = tier.Id,
		Notice = notice,
	}
	bagChangedRemote:FireClient(player, payload)
	LootService.BagChanged:Fire(player, slots)
	if previous ~= tier.Id then
		LootService.TierChanged:Fire(player, tier.Id, resonance)
		if previous ~= nil then
			print(`[LootService] {player.Name}: Resonance {resonance}, {previous} -> {tier.Id}`)
		end
	end
end

-- World pickups -------------------------------------------------------------------

local function removePickup(id: number, destroy: boolean)
	local record = pickups[id]
	if not record then
		return
	end
	pickups[id] = nil
	record.Prompt.Enabled = false
	if destroy then
		record.Model:Destroy()
	end
end

local function onPickupTriggered(player: Player, id: number)
	local record = pickups[id]
	if not record or rateLimited(player) then
		return
	end
	local character, root = aliveCharacter(player)
	if not (character and root) then
		return
	end
	if character:GetAttribute("Ragdolled") == true or character:GetAttribute("Downed") == true then
		return
	end
	local where = record.Model:GetPivot().Position
	if (root.Position - where).Magnitude > ItemsConfig.Pickup.PromptDistance + ItemsConfig.Pickup.DistanceSlack then
		return
	end
	if RuinService:IsInCollapsedArea(where) then
		removePickup(id, false)
		return
	end

	local bag = getBag(player)
	local item = record.Item
	local added = Bag.add(bag, item, newUid)
	if added <= 0 then
		pushBag(player, { Kind = "BagFull", Item = Bag.copyItem(item) })
		return
	end
	if item.Kind == "Relic" and item.Rarity and not identities[item.Uid] then
		identities[item.Uid] = LootRoller.rollIdentity(identityRng, item.Rarity)
	end

	local got = Bag.copyItem(item)
	got.Count = added
	if added < item.Count then
		item.Count -= added -- partial pickup: the rest stays on the floor
		record.Prompt.ObjectText = Pickups.describe(item)
	else
		removePickup(id, true)
	end
	pushBag(player, { Kind = "PickedUp", Item = got, Count = added })
end

local function spawnPickup(item: BagItem, floorPoint: Vector3, parent: Instance, yaw: number): Model
	if item.Uid == 0 then
		item.Uid = newUid()
	end
	nextPickupId += 1
	local id = nextPickupId
	local model, prompt = Pickups.build(item, floorPoint, yaw)
	model:SetAttribute("LootId", id)
	model:SetAttribute("Kind", item.Kind)
	pickups[id] = { Id = id, Item = item, Model = model, Prompt = prompt }
	prompt.Triggered:Connect(function(player: Player)
		onPickupTriggered(player, id)
	end)
	model.Parent = parent
	return model
end

-- Forget pickups whose models are gone (old ruins, collapsed rooms).
local function purgeDeadPickups()
	for id, record in pickups do
		if not record.Model:IsDescendantOf(Workspace) then
			pickups[id] = nil
		end
	end
end

local function spawnRuinLoot(layout: RuinTypes.Layout)
	local ruin = RuinService:GetRuinModel()
	if not ruin or ruin == lootSpawnedFor then
		return
	end
	lootSpawnedFor = ruin
	purgeDeadPickups()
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
		local rng = SeededRandom.new(SeededRandom.derive(layout.seed, LOOT_SALT + cellIndex))
		for _, marker in floor:GetChildren() do
			if not (marker:IsA("Attachment") and marker.Name == "LootSpot") then
				continue
			end
			local item = LootRoller.rollSpot(rng, roomType, ring)
			if not item then
				continue
			end
			local yaw = rng:NextNumber(0, 2 * math.pi)
			spawnPickup(item, marker.WorldPosition, room, yaw)
			total += 1
			local key = if item.Kind == "Relic" then `{item.Rarity} Relic` else item.Kind
			counts[key] = (counts[key] or 0) + 1
		end
	end

	local parts: { string } = {}
	for key, n in counts do
		table.insert(parts, `{n} {key}`)
	end
	table.sort(parts)
	print(`[LootService] Seed {layout.seed}: spawned {total} loot ({table.concat(parts, ", ")})`)
end

-- A dropped item lands on whatever floor is under the spot in front of you.
local function dropPoint(character: Model, root: BasePart): Vector3
	local forward = root.CFrame.LookVector * ItemsConfig.Pickup.DropForward
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	-- Don't drop through a wall: stop short of anything in front of you.
	local blocked = Workspace:Raycast(root.Position, forward, params)
	local above = if blocked then blocked.Position - forward.Unit * 1 else root.Position + forward
	local down = Workspace:Raycast(above, Vector3.new(0, -20, 0), params)
	return if down then down.Position else root.Position - Vector3.new(0, 3, 0)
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

-- Bag actions -----------------------------------------------------------------------

local function useItem(player: Player, character: Model, item: BagItem): UseResult
	local handler = useHandlers[item.Kind]
	if handler then
		local ok, result = pcall(handler, player, character, Bag.copyItem(item))
		if not ok then
			warn(`[LootService] use handler for {item.Kind} failed: {result}`)
			return "Reject"
		end
		return result
	end
	if item.Kind == "ManaPotion" then
		CombatService:RestoreMana(player)
		return "Consume"
	elseif item.Kind == "HealingDraught" then
		CombatService:HealOverTime(character)
		return "Consume"
	end
	return "Reject"
end

local function onBagAction(player: Player, action: unknown, slot: unknown)
	if action == "Sync" then
		pushBag(player, nil)
		return
	end
	if rateLimited(player) then
		return
	end
	if
		(action ~= "Use" and action ~= "Drop")
		or type(slot) ~= "number"
		or slot ~= math.floor(slot)
		or slot < 1
		or slot > ItemsConfig.BagSlots
	then
		return
	end
	local character, root = aliveCharacter(player)
	if not (character and root) or character:GetAttribute("Downed") == true then
		return
	end
	local bag = getBag(player)
	local item = Bag.get(bag, slot)
	if not item then
		return
	end

	if action == "Use" then
		local def = ItemsConfig.get(item.Kind)
		if not (def and def.Usable) then
			pushBag(player, { Kind = "CantUse", Item = Bag.copyItem(item) })
			return
		end
		local result = useItem(player, character, item)
		if result == "Consume" then
			local used = Bag.remove(bag, slot, 1)
			pushBag(player, { Kind = "Used", Item = used, Count = 1 })
		elseif result == "Reject" then
			pushBag(player, { Kind = "CantUse", Item = Bag.copyItem(item) })
		end
	else
		local dropped = Bag.remove(bag, slot)
		if not dropped then
			return
		end
		local point = dropPoint(character, root)
		local parent = roomModelAt(point) or looseFolder
		local yaw = math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z)
		spawnPickup(dropped, point, parent, yaw)
		pushBag(player, { Kind = "Dropped", Item = Bag.copyItem(dropped), Count = dropped.Count })
	end
end

-- Players ---------------------------------------------------------------------------

local function forgetIdentities(items: { BagItem })
	for _, item in items do
		identities[item.Uid] = nil
	end
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end
	character:WaitForChild("HumanoidRootPart", 10)
	pushBag(player, nil)
	humanoid.Died:Connect(function()
		if not ItemsConfig.ClearBagOnDeath then
			return
		end
		local lost = Bag.clear(getBag(player))
		LootService.BagLost:Fire(player, lost)
		forgetIdentities(lost)
		if #lost > 0 then
			pushBag(player, { Kind = "Lost", Count = #lost })
		end
	end)
end

local function onPlayerAdded(player: Player)
	getBag(player)
	player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

-- Service lifecycle -------------------------------------------------------------------

function LootService:Init()
	bagChangedRemote = Net.event("BagChanged")
	looseFolder = Instance.new("Folder")
	looseFolder.Name = "LooseLoot"
	looseFolder.Parent = Workspace
	-- Connect in Init: RuinService's Studio loop can build a ruin as soon as it starts.
	RuinService.RuinBuilt:Connect(spawnRuinLoot)
	RuinService.WingCollapsed:Connect(function()
		for id, record in pickups do
			if RuinService:IsInCollapsedArea(record.Model:GetPivot().Position) then
				removePickup(id, false) -- the model falls with its room
			end
		end
	end)
	RuinService.RuinCollapsed:Connect(function()
		for id in pickups do
			removePickup(id, false)
		end
	end)
end

function LootService:Start()
	Net.event("BagAction").OnServerEvent:Connect(onBagAction)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player: Player)
		local bag = bags[player]
		if bag then
			local lost = Bag.clear(bag)
			LootService.BagLost:Fire(player, lost)
			forgetIdentities(lost) -- DOC: leaving mid-raid counts as death
		end
		bags[player] = nil
		tiers[player] = nil
		lastAction[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	local layout = RuinService:GetLayout()
	if layout then
		spawnRuinLoot(layout)
	end
end

-- Public API --------------------------------------------------------------------------

function LootService:GetBag(player: Player): BagSlots
	return Bag.snapshot(getBag(player))
end

function LootService:GetResonance(player: Player): number
	return Bag.resonance(getBag(player))
end

function LootService:GetTier(player: Player): TierDef
	return Resonance.tierFor(Bag.resonance(getBag(player)))
end

-- `silent` skips the pickup toast (the Tower filling your bag at raid start).
function LootService:GiveItem(player: Player, item: BagItem, silent: boolean?): number
	local copy = Bag.copyItem(item)
	if copy.Uid == 0 then
		copy.Uid = newUid()
	end
	local added = Bag.add(getBag(player), copy, newUid)
	if added > 0 then
		if copy.Kind == "Relic" and copy.Rarity and not identities[copy.Uid] then
			identities[copy.Uid] = LootRoller.rollIdentity(identityRng, copy.Rarity)
		end
		local got = Bag.copyItem(copy)
		got.Count = added
		pushBag(player, if silent then nil else { Kind = "PickedUp", Item = got, Count = added })
	end
	return added
end

-- A fresh server-unique item uid (TowerService gives raid gear one).
function LootService:NewUid(): number
	return newUid()
end

function LootService:TakeAll(player: Player): { BagItem }
	local items = Bag.clear(getBag(player))
	pushBag(player, nil)
	return items
end

function LootService:RemoveItem(player: Player, uid: number): BagItem?
	local bag = getBag(player)
	for slot, item in bag.Slots do
		if item and item.Uid == uid then
			local removed = Bag.remove(bag, slot)
			pushBag(player, if removed then { Kind = "Used", Item = Bag.copyItem(removed), Count = removed.Count } else nil)
			return removed
		end
	end
	return nil
end

-- Takes one charge off a Spell Page (milestone 7: pages are cast from the bag).
-- At 0 charges the page crumbles. Returns the charges left, or nil if the page is gone.
function LootService:UseCharge(player: Player, uid: number): number?
	local bag = getBag(player)
	for slot, item in bag.Slots do
		if item and item.Uid == uid then
			local left = math.max(0, (item.Charges or 0) - 1)
			if left <= 0 then
				local removed = Bag.remove(bag, slot)
				pushBag(player, if removed then { Kind = "Used", Item = Bag.copyItem(removed), Count = 1 } else nil)
			else
				item.Charges = left
				pushBag(player, nil)
			end
			return left
		end
	end
	return nil
end

function LootService:RegisterUseHandler(kind: string, handler: UseHandler)
	useHandlers[kind] = handler
end

function LootService:GetRelicIdentity(uid: number): RelicIdentity?
	return identities[uid]
end

function LootService:SpawnLoot(item: BagItem, floorPoint: Vector3): Model
	local parent = roomModelAt(floorPoint) or looseFolder
	return spawnPickup(Bag.copyItem(item), floorPoint, parent, 0)
end

-- Studio playtests (DebugService): put the server-side aura on any model, e.g. a
-- dummy, so the through-walls rule can be checked with one client.
function LootService:DebugSetAura(model: Model, tierId: string)
	local tier = RelicsConfig.tier(tierId)
	if tier then
		applyAura(model, tier)
	end
end

return LootService
