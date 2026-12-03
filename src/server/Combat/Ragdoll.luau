--!strict
-- Knockback ragdoll (design doc: "Knockback applies an impulse on the server and
-- switches the target's Humanoid to a ragdoll state for its duration").
--
-- How it works:
--   * Each Motor6D (except the root joint) gets a BallSocketConstraint built from
--     its C0/C1. Ragdolling disables the motors and enables the sockets.
--   * The server takes network ownership of the body while it's ragdolled, so
--     the knockback impulse and the flight are server-authoritative. Ownership
--     goes back to the player when they stand up.
--   * The character's "Ragdolled" attribute tells the owning client to put its
--     Humanoid into the Physics state (RagdollController), and tells
--     CombatService to refuse casts.
-- Works for player characters and NPCs (enemies milestone) alike.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)

-- A rig joint: a classic Motor6D, or the AnimationConstraint that Roblox's newer
-- avatar joints use in its place (Studio's characters have no Motor6Ds at all).
type Joint = {
	Motor: Motor6D | AnimationConstraint,
	Socket: BallSocketConstraint,
}

type Rig = {
	Joints: { Joint },
	SavedCollide: { [BasePart]: boolean },
}

local Ragdoll = {}

-- GUESS: studs/s backwards push that topples a body going limp in place.
local TOPPLE_SPEED = 14

local rigs: { [Model]: Rig } = {}
local tokens: { [Model]: number } = {}

local function getHumanoid(character: Model): Humanoid?
	return character:FindFirstChildOfClass("Humanoid")
end

local function getRoot(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isAccessoryPart(part: BasePart): boolean
	return part:FindFirstAncestorOfClass("Accessory") ~= nil
end

local function buildRig(character: Model): Rig
	local limits = SpellsConfig.Ragdoll
	local joints: { Joint } = {}
	for _, descendant in character:GetDescendants() do
		if not descendant:IsA("Motor6D") then
			continue
		end
		local part0, part1 = descendant.Part0, descendant.Part1
		if not (part0 and part1) then
			continue
		end
		-- Keep the root joint so HumanoidRootPart stays with the torso.
		if part0.Name == "HumanoidRootPart" or part1.Name == "HumanoidRootPart" then
			continue
		end
		local a0 = Instance.new("Attachment")
		a0.Name = "RagdollAttachment0"
		a0.CFrame = descendant.C0
		a0.Parent = part0
		local a1 = Instance.new("Attachment")
		a1.Name = "RagdollAttachment1"
		a1.CFrame = descendant.C1
		a1.Parent = part1

		local socket = Instance.new("BallSocketConstraint")
		socket.Name = "RagdollSocket"
		socket.Attachment0 = a0
		socket.Attachment1 = a1
		socket.LimitsEnabled = true
		socket.UpperAngle = limits.UpperAngle
		socket.TwistLimitsEnabled = true
		socket.TwistLowerAngle = limits.TwistLowerAngle
		socket.TwistUpperAngle = limits.TwistUpperAngle
		socket.Enabled = false
		socket.Parent = descendant.Parent

		-- Neighbouring limbs overlap at the joints; don't let them fight.
		local noCollide = Instance.new("NoCollisionConstraint")
		noCollide.Name = "RagdollNoCollide"
		noCollide.Part0 = part0
		noCollide.Part1 = part1
		noCollide.Parent = descendant.Parent

		table.insert(joints, { Motor = descendant, Socket = socket })
	end

	-- Newer avatars join their limbs with AnimationConstraints instead. Their
	-- attachments already sit at the joint, so the socket reuses them.
	for _, descendant in character:GetDescendants() do
		if not descendant:IsA("AnimationConstraint") then
			continue
		end
		local a0, a1 = descendant.Attachment0, descendant.Attachment1
		local part0 = if a0 then a0.Parent else nil
		local part1 = if a1 then a1.Parent else nil
		if not (a0 and a1 and part0 and part1 and part0:IsA("BasePart") and part1:IsA("BasePart")) then
			continue
		end
		if part0.Name == "HumanoidRootPart" or part1.Name == "HumanoidRootPart" then
			continue
		end
		local socket = Instance.new("BallSocketConstraint")
		socket.Name = "RagdollSocket"
		socket.Attachment0 = a0
		socket.Attachment1 = a1
		socket.LimitsEnabled = true
		socket.UpperAngle = limits.UpperAngle
		socket.TwistLimitsEnabled = true
		socket.TwistLowerAngle = limits.TwistLowerAngle
		socket.TwistUpperAngle = limits.TwistUpperAngle
		socket.Enabled = false
		socket.Parent = part1

		local noCollide = Instance.new("NoCollisionConstraint")
		noCollide.Name = "RagdollNoCollide"
		noCollide.Part0 = part0
		noCollide.Part1 = part1
		noCollide.Parent = part1

		table.insert(joints, { Motor = descendant, Socket = socket })
	end

	local rig: Rig = { Joints = joints, SavedCollide = {} }
	rigs[character] = rig
	character.Destroying:Connect(function()
		rigs[character] = nil
		tokens[character] = nil
	end)
	return rig
end

local function setOwnership(character: Model, owner: Player?)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") and not descendant.Anchored then
			pcall(function()
				if descendant:CanSetNetworkOwnership() then
					descendant:SetNetworkOwner(owner)
				end
			end)
		end
	end
end

-- Call once per character when it spawns. Prevents the Humanoid from dying
-- when the neck motor is disabled, and keeps joints intact on death so the
-- body can ragdoll instead of falling apart.
function Ragdoll.prepare(character: Model)
	local humanoid = getHumanoid(character)
	if humanoid then
		humanoid.RequiresNeck = false
		humanoid.BreakJointsOnDeath = false
	end
	if not rigs[character] then
		buildRig(character)
	end
end

function Ragdoll.isRagdolled(character: Model): boolean
	return character:GetAttribute("Ragdolled") == true
end

local function standUp(character: Model, token: number)
	if tokens[character] ~= token then
		return -- a newer ragdoll extended this one
	end
	local humanoid = getHumanoid(character)
	local rig = rigs[character]
	local root = getRoot(character)
	if not (humanoid and rig and root) or humanoid.Health <= 0 or not character.Parent then
		return -- dead bodies stay limp
	end
	if character:GetAttribute("Downed") == true then
		return -- downed wizards stay down until revived (Ragdoll.release)
	end

	for _, joint in rig.Joints do
		joint.Socket.Enabled = false
		joint.Motor.Enabled = true
	end
	for part, collide in rig.SavedCollide do
		if part.Parent then
			part.CanCollide = collide
		end
	end
	table.clear(rig.SavedCollide)

	-- Stand upright, facing the way the body was facing.
	local look = root.CFrame.LookVector
	local flatLook = Vector3.new(look.X, 0, look.Z)
	if flatLook.Magnitude < 1e-3 then
		flatLook = Vector3.new(0, 0, -1)
	end
	local position = root.Position + Vector3.new(0, SpellsConfig.Ragdoll.GetUpHeight, 0)
	root.CFrame = CFrame.lookAt(position, position + flatLook.Unit)
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero

	humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	character:SetAttribute("Ragdolled", nil)

	local player = Players:GetPlayerFromCharacter(character)
	if player then
		setOwnership(character, player)
	else
		for _, descendant in character:GetDescendants() do
			if descendant:IsA("BasePart") and not descendant.Anchored then
				pcall(function()
					descendant:SetNetworkOwnershipAuto()
				end)
			end
		end
	end
end

-- Ragdolls `character` for `duration` seconds and throws it with `velocity`
-- (studs/s). Ragdolling an already-ragdolled body extends it. Pass
-- `permanent = true` for death ragdolls.
function Ragdoll.apply(character: Model, duration: number, velocity: Vector3?, permanent: boolean?)
	local humanoid = getHumanoid(character)
	if not humanoid then
		return
	end
	-- Floating enemies (the Arcane Wisp) take the blast's damage but can't be knocked down.
	if character:GetAttribute("RagdollImmune") == true then
		return
	end
	local rig = rigs[character] or buildRig(character)

	local token = (tokens[character] or 0) + 1
	tokens[character] = token

	if not Ragdoll.isRagdolled(character) then
		-- Bodies that never went through prepare() (e.g. NPCs) would die when
		-- the neck motor is disabled.
		humanoid.RequiresNeck = false
		humanoid.BreakJointsOnDeath = false
		character:SetAttribute("Ragdolled", true)
		for _, joint in rig.Joints do
			joint.Motor.Enabled = false
			joint.Socket.Enabled = true
		end
		for _, descendant in character:GetDescendants() do
			if descendant:IsA("BasePart") and not isAccessoryPart(descendant) and rig.SavedCollide[descendant] == nil then
				rig.SavedCollide[descendant] = descendant.CanCollide
				-- Limbs collide so the body lands on the floor. The root overlaps
				-- the torso, and letting it collide would fling the body.
				descendant.CanCollide = descendant.Name ~= "HumanoidRootPart"
			end
		end
		setOwnership(character, nil)
		humanoid:ChangeState(Enum.HumanoidStateType.Physics)
		if permanent then
			-- A limp body with nothing pushing it can stay balanced on its feet.
			-- Tip the upper body backwards so the dead and the downed fall over.
			local root = getRoot(character)
			local back = if root then -root.CFrame.LookVector else Vector3.zero
			for _, name in { "UpperTorso", "Torso", "Head" } do
				local part = character:FindFirstChild(name)
				if part and part:IsA("BasePart") and not part.Anchored then
					part.AssemblyLinearVelocity += back * TOPPLE_SPEED
				end
			end
		end
	end

	if velocity then
		local seen: { [BasePart]: boolean } = {}
		for _, descendant in character:GetDescendants() do
			if descendant:IsA("BasePart") and not descendant.Anchored then
				local assemblyRoot = descendant.AssemblyRootPart
				if assemblyRoot and not seen[assemblyRoot] then
					seen[assemblyRoot] = true
					assemblyRoot.AssemblyLinearVelocity += velocity
				end
			end
		end
	end

	if not permanent then
		task.delay(duration, standUp, character, token)
	end
end

-- Stands a ragdolled body up now, cancelling any pending get-up (a revive).
-- Clear the "Downed" attribute first, or the body stays down.
function Ragdoll.release(character: Model)
	if not Ragdoll.isRagdolled(character) then
		return
	end
	local token = (tokens[character] or 0) + 1
	tokens[character] = token
	standUp(character, token)
end

return Ragdoll
