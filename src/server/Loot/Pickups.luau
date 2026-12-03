--!strict
--[[
	Pickups: greybox models for loot lying in the world, each with an F prompt.

	Relics sit in a small closed chest, so every relic looks the same until you
	pick it up (DOC: rarity is visible on pickup). Mimics (Enemies/Mimic) use
	this chest. Other items are simple glowing shapes in their item colour.

	Hand-built models can replace these later: only this file changes.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Controls = require(Shared.Config.Controls)
local ItemsConfig = require(Shared.Config.Items)
local SpellsConfig = require(Shared.Config.Spells)
local LootTypes = require(Shared.LootTypes)
local ItemInfo = require(Shared.Tower.ItemInfo)

type BagItem = LootTypes.BagItem

local Pickups = {}

local function part(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function glow(parent: BasePart, color: Color3, range: number, brightness: number)
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Parent = parent
end

-- What the F prompt says about an item, e.g. "Aether Shards x6" or "Spell Page: Fireball".
function Pickups.describe(item: BagItem): string
	local def = ItemsConfig.get(item.Kind)
	local name = if def then def.DisplayName else item.Kind
	if item.Kind == "SpellPage" and item.SpellId then
		local spell = SpellsConfig.get(item.SpellId)
		name = `{name}: {if spell then spell.DisplayName else item.SpellId}`
	elseif item.Kind == "Relic" then
		name = "Relic Chest"
	elseif item.Kind == "StaffCore" or item.Kind == "Trinket" or item.Kind == "ResearchNotes" then
		name = ItemInfo.name(item)
	end
	if item.Count > 1 then
		name = `{name} x{item.Count}`
	end
	return name
end

-- Builds the model with its base resting on `floorPoint`. Returns the model and its prompt.
function Pickups.build(item: BagItem, floorPoint: Vector3, yaw: number): (Model, ProximityPrompt)
	local def = ItemsConfig.get(item.Kind)
	local color = if def then def.Color else Color3.new(1, 1, 1)
	local model = Instance.new("Model")
	model.Name = `Loot_{item.Kind}`
	local base = CFrame.new(floorPoint) * CFrame.Angles(0, yaw, 0)
	local root: BasePart

	if item.Kind == "Relic" then
		local wood = Color3.fromRGB(105, 72, 44)
		root = part(model, "Chest", Vector3.new(3, 1.6, 2), base * CFrame.new(0, 0.8, 0), wood, Enum.Material.WoodPlanks)
		root.CanCollide = true
		part(model, "Lid", Vector3.new(3.1, 0.7, 2.1), base * CFrame.new(0, 1.95, 0), wood:Lerp(Color3.new(0, 0, 0), 0.15), Enum.Material.WoodPlanks)
		part(model, "Band", Vector3.new(3.15, 0.25, 2.15), base * CFrame.new(0, 1.6, 0), color, Enum.Material.Metal)
		local lock = part(model, "Lock", Vector3.new(0.5, 0.6, 0.2), base * CFrame.new(0, 1.55, -1.1), color, Enum.Material.Neon)
		glow(lock, color, 7, 0.8)
	elseif item.Kind == "AetherShards" then
		root = part(model, "Shard", Vector3.new(0.7, 2.2, 0.7), base * CFrame.new(0, 1.1, 0) * CFrame.Angles(0, 0, math.rad(8)), color, Enum.Material.Neon)
		part(model, "Shard", Vector3.new(0.5, 1.4, 0.5), base * CFrame.new(0.6, 0.7, 0.3) * CFrame.Angles(0, 0, math.rad(-25)), color, Enum.Material.Neon)
		part(model, "Shard", Vector3.new(0.5, 1.2, 0.5), base * CFrame.new(-0.5, 0.6, -0.4) * CFrame.Angles(math.rad(20), 0, math.rad(15)), color, Enum.Material.Neon)
		glow(root, color, 8, 1)
	elseif item.Kind == "ManaPotion" or item.Kind == "HealingDraught" then
		root = part(model, "Bottle", Vector3.new(1.4, 1, 1), base * CFrame.new(0, 0.7, 0) * CFrame.Angles(0, 0, math.rad(90)), color, Enum.Material.Glass)
		root.Shape = Enum.PartType.Cylinder
		root.Transparency = 0.2
		local neck = part(model, "Neck", Vector3.new(0.6, 0.45, 0.45), base * CFrame.new(0, 1.7, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(200, 190, 170), Enum.Material.SmoothPlastic)
		neck.Shape = Enum.PartType.Cylinder
		glow(root, color, 6, 0.8)
	elseif item.Kind == "SpellPage" then
		root = part(model, "Page", Vector3.new(1.6, 0.08, 2.1), base * CFrame.new(0, 1.6, 0) * CFrame.Angles(math.rad(-20), 0, 0), color, Enum.Material.SmoothPlastic)
		local rune = part(model, "Rune", Vector3.new(0.8, 0.1, 0.8), root.CFrame * CFrame.new(0, 0.01, 0), Color3.fromRGB(90, 160, 255), Enum.Material.Neon)
		glow(rune, rune.Color, 7, 1)
	elseif item.Kind == "StaffCore" or item.Kind == "Trinket" then
		-- A gem on a little brass stand (cores) or a pendant on a chain (trinkets).
		local gem = ItemInfo.color(item)
		local brass = Color3.fromRGB(190, 150, 80)
		local stand = part(model, "Stand", Vector3.new(0.4, 1.2, 1.2), base * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.rad(90)), brass, Enum.Material.Metal)
		stand.Shape = Enum.PartType.Cylinder
		if item.Kind == "StaffCore" then
			root = part(model, "Core", Vector3.new(0.8, 1.3, 0.8), base * CFrame.new(0, 1.2, 0) * CFrame.Angles(0, math.rad(45), 0), gem, Enum.Material.Neon)
		else
			root = part(model, "Pendant", Vector3.new(0.9, 0.9, 0.25), base * CFrame.new(0, 1.1, 0), gem, Enum.Material.Neon)
			root.Shape = Enum.PartType.Ball
			part(model, "Chain", Vector3.new(0.08, 0.9, 0.08), base * CFrame.new(0, 1.8, 0), brass, Enum.Material.Metal)
		end
		glow(root, gem, 7, 1)
	elseif item.Kind == "ResearchNotes" then
		root = part(model, "Notes", Vector3.new(1.4, 0.4, 1.8), base * CFrame.new(0, 0.2, 0), Color3.fromRGB(90, 70, 50), Enum.Material.Fabric)
		local page = part(model, "Page", Vector3.new(1.2, 0.08, 1.6), base * CFrame.new(0, 0.44, 0), color, Enum.Material.SmoothPlastic)
		glow(page, color, 6, 0.7)
	else -- RiftScroll and anything new
		root = part(model, "Scroll", Vector3.new(2.2, 0.6, 0.6), base * CFrame.new(0, 0.5, 0), color, Enum.Material.Neon)
		root.Shape = Enum.PartType.Cylinder
		part(model, "Cap", Vector3.new(0.3, 0.8, 0.8), base * CFrame.new(1.15, 0.5, 0), Color3.fromRGB(80, 60, 40), Enum.Material.Wood).Shape = Enum.PartType.Cylinder
		part(model, "Cap", Vector3.new(0.3, 0.8, 0.8), base * CFrame.new(-1.15, 0.5, 0), Color3.fromRGB(80, 60, 40), Enum.Material.Wood).Shape = Enum.PartType.Cylinder
		glow(root, color, 8, 1.2)
	end
	model.PrimaryPart = root

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PickupPrompt"
	prompt.ActionText = "Pick up"
	prompt.ObjectText = Pickups.describe(item)
	prompt.KeyboardKeyCode = Controls.Interact
	prompt.HoldDuration = ItemsConfig.Pickup.HoldDuration
	prompt.MaxActivationDistance = ItemsConfig.Pickup.PromptDistance
	prompt.RequiresLineOfSight = false -- the chest lid would block it
	prompt.Parent = root

	return model, prompt
end

return Pickups
