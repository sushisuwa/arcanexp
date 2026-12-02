--!strict
-- Area blasts (Fireball). Damages every valid character in the radius, ragdolls
-- and throws them, and scatters loose unanchored props (design doc: "Loose props
-- in rooms (crates, books, rubble) are unanchored so explosions scatter them").

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Damage = require(script.Parent.Damage)
local Ragdoll = require(script.Parent.Ragdoll)
local Ward = require(script.Parent.Ward)

type ExplosionDef = Types.ExplosionDef
type DamageSource = Types.DamageSource

local Explosion = {}

local function rootOf(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function allCharacters(): { Instance }
	local list: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	return list
end

-- True when nothing solid sits between the blast and the target's root.
-- Other bodies don't shield you; only the world does.
local function hasLineOfSight(center: Vector3, target: Model, targetRoot: BasePart): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude = allCharacters()
	table.insert(exclude, target)
	params.FilterDescendantsInstances = exclude
	return workspace:Raycast(center, targetRoot.Position - center, params) == nil
end

local function knockbackVelocity(center: Vector3, position: Vector3, def: ExplosionDef, speed: number): Vector3
	local away = position - center
	local flat = Vector3.new(away.X, 0, away.Z)
	local direction = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.zero
	return direction * speed + Vector3.new(0, def.KnockbackUpward, 0)
end

function Explosion.detonate(center: Vector3, def: ExplosionDef, source: DamageSource)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {}
	local parts = workspace:GetPartBoundsInRadius(center, def.Radius, params)

	local characters: { [Model]: boolean } = {}
	local props: { [BasePart]: boolean } = {}
	for _, part in parts do
		local character = Damage.characterFromPart(part)
		if character then
			characters[character] = true
		elseif not part.Anchored then
			local assemblyRoot = part.AssemblyRootPart
			if assemblyRoot and not assemblyRoot.Anchored then
				props[assemblyRoot] = true
			end
		end
	end

	for character in characters do
		local root = rootOf(character)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not (root and humanoid) or humanoid.Health <= 0 then
			continue
		end
		if (root.Position - center).Magnitude > def.Radius + root.Size.Magnitude then
			continue -- a limb poked in, but the body is outside the blast
		end
		if def.RequiresLineOfSight and not hasLineOfSight(center, character, root) then
			continue
		end

		local isCaster = character == source.AttackerCharacter
		if isCaster then
			if def.HitsCaster and not Ward.blocksKnockback(character) then
				Ragdoll.apply(character, def.RagdollDuration, knockbackVelocity(center, root.Position, def, def.KnockbackSpeed))
			end
			continue
		end
		if not Damage.canDamage(character, source) then
			continue -- squadmates and protected players are untouched
		end

		-- Check the ward before damage, because damage can pop it.
		local shielded = Ward.blocksKnockback(character)
		Damage.apply(character, def.Damage, source)
		if not shielded and humanoid.Health > 0 then
			Ragdoll.apply(character, def.RagdollDuration, knockbackVelocity(center, root.Position, def, def.KnockbackSpeed))
		end
	end

	for prop in props do
		pcall(function()
			if prop:CanSetNetworkOwnership() then
				prop:SetNetworkOwner(nil)
			end
		end)
		prop.AssemblyLinearVelocity += knockbackVelocity(center, prop.Position, def, def.PropImpulse)
	end
end

return Explosion
