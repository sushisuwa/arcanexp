--!strict
--[[
	Bodies: what a dead wizard leaves in the ruin (design doc: Death and risk,
	PvP and spellbook theft).

	- The loot bag: a satchel beside the body holding everything they lost.
	  Anyone can open it (F) and take items into their own bag ("BodyLoot" /
	  "BodyAction"). It crumbles away once it's empty.
	- The spellbook: hold F on the body for 3 s to tear out one of the dead
	  wizard's equipped spells at random, as a Spell Page with 3 charges. Each
	  body can be torn once.
	- The body itself: the dead character, frozen in place. When the player
	  respawns in the Tower, a copy replaces it (BodyModel.preserve), so the
	  body stays until the ruin collapses.

	Bodies and bags are parented into the room they lie in, so a wing collapse
	takes them down with it and the ruin's teardown clears them.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local LootTypes = require(ReplicatedStorage.Shared.LootTypes)
local DeathTypes = require(ReplicatedStorage.Shared.DeathTypes)
local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)
local Bag = require(ReplicatedStorage.Shared.Loot.Bag)

local Services = script.Parent.Parent.Services
local LootService = require(Services.LootService)
local RuinService = require(Services.RuinService)
local Wizards = require(script.Parent.Wizards)
local BodyModel = require(script.Parent.BodyModel)
local Holds = require(script.Parent.Holds)
local Notify = require(script.Parent.Notify)

type BagItem = LootTypes.BagItem

export type Body = {
	Id: number,
	Owner: string,
	OwnerUserId: number?,
	Model: Model?, -- the body (nil: a leaver's bag with no body)
	Loadout: { string },
	Items: { BagItem },
	Torn: boolean,
	Satchel: Model?,
	BagPending: boolean, -- the bag hasn't landed yet
	TearPrompt: ProximityPrompt?,
	TearHold: Holds.Tracker?,
	Viewers: { [Player]: boolean },
	Point: Vector3, -- where it fell
}

local Bodies = {}

local bodies: { [number]: Body } = {}
local nextId = 0
local lastAction: { [Player]: number } = {}
local lootRemote: RemoteEvent
local fallbackFolder: Folder
local rng = Random.new()

-- Helpers ---------------------------------------------------------------------------

local function roomModelAt(position: Vector3): Instance?
	local cell = RuinService:GetCellAt(position)
	local ruin = RuinService:GetRuinModel()
	if not (cell and ruin) then
		return nil
	end
	local rooms = ruin:FindFirstChild("Rooms")
	return if rooms then rooms:FindFirstChild(`Room_{cell.x}_{cell.y}`) else nil
end

-- Bodies only stay in a standing part of the ruin.
local function keepable(position: Vector3): boolean
	return RuinService:GetCellAt(position) ~= nil and not RuinService:IsInCollapsedArea(position)
end

local function floorBelow(from: Vector3, ignore: { Instance }): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Raycast(from + Vector3.new(0, 2, 0), Vector3.new(0, -12, 0), params)
	return if hit then hit.Position else from - Vector3.new(0, 3, 0)
end

local function standingWizard(player: Player): (Model?, BasePart?)
	local character = player.Character
	if not (character and Wizards.isAlive(character)) then
		return nil, nil
	end
	if character:GetAttribute("Downed") == true or character:GetAttribute("Ragdolled") == true then
		return nil, nil
	end
	return character, Wizards.rootOf(character)
end

local function inReach(root: BasePart, point: Vector3): boolean
	return (root.Position - point).Magnitude <= DeathConfig.Body.PromptDistance + DeathConfig.Body.DistanceSlack + 3
end

local function rateLimited(player: Player): boolean
	local t = os.clock()
	if t - (lastAction[player] or -math.huge) < DeathConfig.Body.ActionInterval then
		return true
	end
	lastAction[player] = t
	return false
end

local function copies(items: { BagItem }): { BagItem }
	local list: { BagItem } = {}
	for _, item in items do
		table.insert(list, Bag.copyItem(item))
	end
	return list
end

local function bagTitle(body: Body): string
	return `{body.Owner}'s bag`
end

local function describeBag(body: Body): string
	local n = #body.Items
	return `{bagTitle(body)} ({n} item{if n == 1 then "" else "s"})`
end

-- Loot bag ----------------------------------------------------------------------------

local function send(player: Player, payload: DeathTypes.BodyLootPayload)
	if player.Parent then
		lootRemote:FireClient(player, payload)
	end
end

local function closeFor(body: Body, player: Player)
	body.Viewers[player] = nil
	send(player, { Kind = "Close", BodyId = body.Id })
end

local function removeSatchel(body: Body)
	local satchel = body.Satchel
	if not satchel then
		return
	end
	body.Satchel = nil
	for viewer in body.Viewers do
		closeFor(body, viewer)
	end
	if satchel.Parent then
		BodyModel.puff(satchel:GetPivot().Position, satchel.Parent)
	end
	satchel:Destroy()
end

local function pushContents(body: Body)
	if #body.Items == 0 then
		removeSatchel(body)
		return
	end
	local satchel = body.Satchel
	if satchel then
		local prompt = satchel:FindFirstChild("OpenBag", true)
		if prompt and prompt:IsA("ProximityPrompt") then
			prompt.ObjectText = describeBag(body)
		end
	end
	for viewer in body.Viewers do
		send(viewer, { Kind = "Update", BodyId = body.Id, Title = bagTitle(body), Items = copies(body.Items) })
	end
end

local function openBag(body: Body, player: Player)
	local satchel = body.Satchel
	local _, root = standingWizard(player)
	if not (satchel and root and inReach(root, satchel:GetPivot().Position)) then
		return
	end
	-- One open bag at a time.
	for _, other in bodies do
		if other ~= body and other.Viewers[player] then
			other.Viewers[player] = nil
		end
	end
	body.Viewers[player] = true
	send(player, { Kind = "Open", BodyId = body.Id, Title = bagTitle(body), Items = copies(body.Items) })
end

local function buildSatchel(body: Body, facing: Vector3)
	if #body.Items == 0 or body.Satchel or not keepable(body.Point) then
		return
	end
	local ignore: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	if body.Model then
		table.insert(ignore, body.Model)
	end
	local right = facing:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then
		right = Vector3.xAxis
	end
	local offset = DeathConfig.Body.BagOffset
	local beside = body.Point + right.Unit * offset.X - facing * offset.Z
	local floor = floorBelow(beside, ignore)
	local satchel, prompt = BodyModel.satchel(floor, facing, body.Items)
	prompt.ObjectText = describeBag(body)
	prompt.Triggered:Connect(function(player: Player)
		if bodies[body.Id] == body and not rateLimited(player) then
			openBag(body, player)
		end
	end)
	satchel.Parent = roomModelAt(floor) or fallbackFolder
	body.Satchel = satchel
end

-- Taking items -----------------------------------------------------------------------

local function takeOne(body: Body, player: Player, index: number): boolean
	local item = body.Items[index]
	if not item then
		return false
	end
	local added = LootService:GiveItem(player, item)
	if added <= 0 then
		Notify.send(player, { Kind = "BagFull" })
		return false
	end
	if added < item.Count then
		item.Count -= added -- the rest stays in the dead wizard's bag
	else
		table.remove(body.Items, index)
	end
	return true
end

local function onBodyAction(player: Player, action: unknown, bodyId: unknown, index: unknown)
	if type(bodyId) ~= "number" then
		return
	end
	local body = bodies[bodyId]
	if not body then
		return
	end
	if action == "Close" then
		body.Viewers[player] = nil
		return
	end
	if (action ~= "Take" and action ~= "TakeAll") or rateLimited(player) then
		return
	end
	local satchel = body.Satchel
	local _, root = standingWizard(player)
	if not (body.Viewers[player] and satchel and root) then
		return
	end
	if not inReach(root, satchel:GetPivot().Position) then
		closeFor(body, player)
		return
	end
	if action == "Take" then
		if type(index) ~= "number" or index ~= math.floor(index) or index < 1 or index > #body.Items then
			return
		end
		takeOne(body, player, index)
	else
		local i = 1
		while i <= #body.Items do
			local before = #body.Items
			local took = takeOne(body, player, i)
			if not took then
				break -- bag full: stop, leave the rest
			end
			if #body.Items == before then
				i += 1 -- only part of a stack fit
			end
		end
	end
	pushContents(body)
end

-- Tearing a page ------------------------------------------------------------------------

local function tearPage(body: Body, player: Player)
	local model = body.Model
	local character, root = standingWizard(player)
	local torso = if model then Wizards.torsoOf(model) else nil
	if body.Torn or not (character and root and torso) then
		return
	end
	if not inReach(root, torso.Position) then
		return
	end
	local spellId = DeathRules.pickTornSpell(body.Loadout, function(n: number): number
		return rng:NextInteger(1, n)
	end)
	if not spellId then
		Notify.send(player, { Kind = "NothingToTear", Name = body.Owner })
		return
	end
	body.Torn = true
	if model then
		model:SetAttribute("Torn", true)
	end
	if body.TearPrompt then
		body.TearPrompt.Enabled = false
	end
	BodyModel.paperBurst(torso)

	local page: BagItem = {
		Uid = 0,
		Kind = "SpellPage",
		Count = 1,
		SpellId = spellId,
		Charges = ItemsConfig.SpellPageCharges,
	}
	if LootService:GiveItem(player, page) > 0 then
		Notify.send(player, { Kind = "TornPage", Name = body.Owner, SpellId = spellId, Charges = page.Charges })
	else
		-- Bag full: the page flutters to the floor at your feet.
		LootService:SpawnLoot(page, floorBelow(root.Position, { character }))
		Notify.send(player, { Kind = "PageDropped", Name = body.Owner, SpellId = spellId })
	end
	print(`[DeathService] {player.Name} tore a {spellId} page from {body.Owner}'s spellbook`)
end

local function attachTearPrompt(body: Body)
	local model = body.Model
	if not model or body.Torn or #body.Loadout == 0 then
		return
	end
	local torso = Wizards.torsoOf(model)
	if not torso then
		return
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "TearPromptAnchor"
	anchor.Parent = torso
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TearPage"
	prompt.ActionText = "Tear a page"
	prompt.ObjectText = `{body.Owner}'s spellbook`
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.HoldDuration = DeathConfig.Tear.Hold
	prompt.MaxActivationDistance = DeathConfig.Body.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = anchor
	local hold = Holds.track(prompt)
	prompt.Triggered:Connect(function(player: Player)
		if bodies[body.Id] ~= body or body.TearPrompt ~= prompt then
			return
		end
		if Holds.consume(hold, player) then
			tearPage(body, player)
		end
	end)
	body.TearPrompt = prompt
	body.TearHold = hold
end

local function addNameplate(body: Body)
	local model = body.Model
	local torso = if model then Wizards.torsoOf(model) else nil
	if torso and not torso:FindFirstChild("BodyPlate") then
		BodyModel.nameplate(torso, body.Owner)
	end
end

-- Public API ------------------------------------------------------------------------------

export type DropParams = {
	Model: Model?, -- the dead character (nil: a leaver's bag only)
	Point: Vector3,
	Facing: Vector3,
	Owner: string,
	OwnerUserId: number?,
	Loadout: { string },
	Items: { BagItem },
}

-- A wizard died (or left) here: leave their body and loot bag. Returns the body,
-- or nil if they fell somewhere nothing stays (a collapsed wing, outside the ruin).
function Bodies.drop(params: DropParams): Body?
	if not keepable(params.Point) then
		return nil
	end
	nextId += 1
	local body: Body = {
		Id = nextId,
		Owner = params.Owner,
		OwnerUserId = params.OwnerUserId,
		Model = params.Model,
		Loadout = params.Loadout,
		Items = copies(params.Items),
		Torn = false,
		Satchel = nil,
		BagPending = true,
		TearPrompt = nil,
		TearHold = nil,
		Viewers = {},
		Point = params.Point,
	}
	bodies[body.Id] = body
	if body.Model then
		body.Model:SetAttribute("BodyId", body.Id)
		attachTearPrompt(body)
		addNameplate(body)
	end
	-- The bag lands once the body has stopped tumbling.
	task.delay(if body.Model then 1 else 0, function()
		body.BagPending = false
		if bodies[body.Id] ~= body then
			return
		end
		local point = body.Point
		local torso = if body.Model then Wizards.torsoOf(body.Model) else nil
		if torso and torso.Parent then
			point = torso.Position
			body.Point = point
		end
		buildSatchel(body, params.Facing)
	end)
	print(`[DeathService] {body.Owner} fell: bag of {#body.Items} item(s), spellbook {table.concat(body.Loadout, "/")}`)
	return body
end

-- The player is respawning: swap their character for a frozen copy so the
-- body stays in the ruin.
function Bodies.preserve(character: Model)
	for _, body in bodies do
		if body.Model ~= character then
			continue
		end
		local torso = Wizards.torsoOf(character)
		if not (torso and keepable(torso.Position)) then
			body.Model = nil
			body.TearPrompt = nil
			return
		end
		local copy = BodyModel.preserve(character)
		body.Model = copy
		body.TearPrompt = nil
		if copy then
			copy:SetAttribute("BodyId", body.Id)
			copy:SetAttribute("Torn", body.Torn or nil)
			copy.Parent = roomModelAt(torso.Position) or fallbackFolder
			attachTearPrompt(body)
			addNameplate(body)
		end
		return
	end
end

-- Forget bodies whose ruin is gone; collapsed rooms drop their bodies with them.
function Bodies.purge()
	for id, body in bodies do
		local modelGone = body.Model == nil or not body.Model:IsDescendantOf(Workspace)
		local satchelGone = not body.BagPending and (body.Satchel == nil or not body.Satchel:IsDescendantOf(Workspace))
		local fallen = RuinService:IsInCollapsedArea(body.Point) or RuinService:GetCellAt(body.Point) == nil
		if (modelGone and satchelGone) or fallen then
			for viewer in body.Viewers do
				closeFor(body, viewer)
			end
			bodies[id] = nil
		end
	end
end

-- Viewers who walked away or died stop seeing the bag.
function Bodies.step()
	for _, body in bodies do
		local satchel = body.Satchel
		for viewer in body.Viewers do
			local _, root = standingWizard(viewer)
			if not (satchel and root and inReach(root, satchel:GetPivot().Position)) then
				closeFor(body, viewer)
			end
		end
	end
end

function Bodies.clearAll()
	for _, body in bodies do
		for viewer in body.Viewers do
			closeFor(body, viewer)
		end
		if body.Satchel then
			body.Satchel:Destroy()
		end
		if body.Model and not Players:GetPlayerFromCharacter(body.Model) then
			body.Model:Destroy()
		end
	end
	table.clear(bodies)
	fallbackFolder:ClearAllChildren()
end

function Bodies.forgetPlayer(player: Player)
	lastAction[player] = nil
	for _, body in bodies do
		body.Viewers[player] = nil
	end
end

function Bodies.list(): { { Id: number, Owner: string, Items: number, Torn: boolean, HasBody: boolean, HasBag: boolean } }
	local list = {}
	for id, body in bodies do
		table.insert(list, {
			Id = id,
			Owner = body.Owner,
			Items = #body.Items,
			Torn = body.Torn,
			HasBody = body.Model ~= nil,
			HasBag = body.Satchel ~= nil,
		})
	end
	return list
end

function Bodies.get(id: number): Body?
	return bodies[id]
end

function Bodies.init()
	lootRemote = Net.event("BodyLoot")
	fallbackFolder = Instance.new("Folder")
	fallbackFolder.Name = "WizardBodies"
	fallbackFolder.Parent = Workspace
	Net.event("BodyAction").OnServerEvent:Connect(onBodyAction)
end

return Bodies
