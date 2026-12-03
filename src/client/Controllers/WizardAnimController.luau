--!strict
--[[
	WizardAnimController: code-driven wizard animation, layered on top of Roblox's
	own walk/idle animations on every client, for every character. No animation
	assets are uploaded; poses live in Config/Visuals Animations.

	- Hold: always on. The right arm is bent to carry the staff. It blends with
	  the walk/idle cycle (added on top), so the arm still swings a little.
	- Casts: each spell plays one or more poses (Arcane Bolt thrusts the staff,
	  Fireball winds up and hurls, Blink lunges, Ward raises a guard). A cast pose
	  takes over the joints it names while it plays, so a thrust reads cleanly even
	  mid-run, then eases back. Triggered by Vfx.Cast, which fires for every
	  wizard's casts on every client.
	- Flinch: a short recoil added on top whenever the character loses health.

	How it works: every RunService.Stepped (after the Animator has posed the rig,
	before rendering) each joint's Transform (Motor6D or AnimationConstraint)
	gets our rotation applied.
	The Animator rewrites Transform every frame for joints it animates; for joints
	it leaves alone it doesn't, so we remember what we wrote last frame and start
	from the untouched value to avoid compounding.

	Ragdolled (character attribute "Ragdolled") and dead characters are left to
	physics. R6 rigs only get the shoulder pitch. Turn off with Animations.Enabled.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Visuals = require(ReplicatedStorage.Shared.Config.Visuals)
local Vfx = require(script.Parent.Parent.Vfx.Vfx)

local A = Visuals.Animations

type Pose = Visuals.Pose
type PoseStep = Visuals.PoseStep

local WizardAnimController = {
	Priority = 35,
}

-- Joint name in Config/Visuals -> where to find its Motor6D on each rig.
local R15_JOINTS: { [string]: { string } } = {
	RShoulder = { "RightUpperArm", "RightShoulder" },
	RElbow = { "RightLowerArm", "RightElbow" },
	RWrist = { "RightHand", "RightWrist" },
	LShoulder = { "LeftUpperArm", "LeftShoulder" },
	LElbow = { "LeftLowerArm", "LeftElbow" },
	Waist = { "UpperTorso", "Waist" },
	Neck = { "Head", "Neck" },
}
local R6_JOINTS: { [string]: { string } } = {
	RShoulder = { "Torso", "Right Shoulder" },
	LShoulder = { "Torso", "Left Shoulder" },
}

-- Classic rigs use Motor6D; newer avatars come with AnimationConstraint joints.
-- Both expose Transform, which is all this needs.
type JointInstance = Motor6D | AnimationConstraint

type Joint = {
	Motor: JointInstance,
	LastApplied: CFrame?, -- what we wrote last frame
	LastBase: CFrame, -- the Animator's value we built it from
}

type Layer = {
	Step: PoseStep,
	Started: number,
	Additive: boolean, -- flinch adds on top; casts take over their joints
}

type Rig = {
	Character: Model,
	Humanoid: Humanoid,
	IsR6: boolean,
	Joints: { [string]: Joint },
	Layers: { Layer },
	LastHealth: number,
	Connections: { RBXScriptConnection },
}

local rigsByUserId: { [number]: Rig } = {}
local rotationCache: { [string]: { [Pose]: { [string]: CFrame } } } = { R6 = {}, R15 = {} }

local function rotationFor(rig: Rig, name: string, angles: { number }): CFrame
	local x, y, z = math.rad(angles[1] or 0), math.rad(angles[2] or 0), math.rad(angles[3] or 0)
	if rig.IsR6 then
		-- R6 shoulders hinge about their Z axis; the left one is mirrored.
		return CFrame.Angles(0, 0, if name == "LShoulder" then -x else x)
	end
	return CFrame.Angles(x, y, z)
end

-- Rotations per joint for a pose, built once per rig type.
local function poseRotations(rig: Rig, pose: Pose): { [string]: CFrame }
	local cache = rotationCache[if rig.IsR6 then "R6" else "R15"]
	local out = cache[pose]
	if not out then
		out = {}
		for name, angles in pose do
			out[name] = rotationFor(rig, name, angles)
		end
		cache[pose] = out
	end
	return out
end

local function ease(alpha: number): number
	return 0.5 - 0.5 * math.cos(math.pi * math.clamp(alpha, 0, 1))
end

-- Weight of a layer at time `t` since it started, or nil once it's over.
local function weightOf(step: PoseStep, t: number): number?
	t -= step.Delay
	if t < 0 then
		return 0
	end
	if t < step.In then
		return ease(t / step.In)
	end
	t -= step.In
	if t < step.Hold then
		return 1
	end
	t -= step.Hold
	if t < step.Out then
		return 1 - ease(t / step.Out)
	end
	return nil
end

local function release(rig: Rig)
	-- Hand every joint back untouched, e.g. when ragdolled or removed.
	for _, joint in rig.Joints do
		if joint.LastApplied and joint.Motor.Transform == joint.LastApplied then
			(joint.Motor :: any).Transform = joint.LastBase
		end
		joint.LastApplied = nil
	end
end

local function untrack(userId: number)
	local rig = rigsByUserId[userId]
	if not rig then
		return
	end
	rigsByUserId[userId] = nil
	for _, c in rig.Connections do
		c:Disconnect()
	end
	if rig.Character.Parent then
		release(rig)
	end
end

local function findJoints(character: Model, map: { [string]: { string } }): { [string]: Joint }
	local joints: { [string]: Joint } = {}
	for name, path in map do
		local part = character:FindFirstChild(path[1])
		local motor = if part then part:FindFirstChild(path[2]) else nil
		if motor and (motor:IsA("Motor6D") or motor:IsA("AnimationConstraint")) then
			joints[name] = { Motor = motor :: any, LastApplied = nil, LastBase = (motor :: any).Transform }
		end
	end
	return joints
end

local function track(player: Player, character: Model)
	untrack(player.UserId)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) or player.Character ~= character then
		return
	end
	local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6
	if isR6 then
		character:WaitForChild("Torso", 5)
	else
		character:WaitForChild("UpperTorso", 5)
		character:WaitForChild("RightHand", 5)
		character:WaitForChild("Head", 5)
	end
	if player.Character ~= character then
		return
	end
	local rig: Rig = {
		Character = character,
		Humanoid = humanoid,
		IsR6 = isR6,
		Joints = findJoints(character, if isR6 then R6_JOINTS else R15_JOINTS),
		Layers = {},
		LastHealth = humanoid.Health,
		Connections = {},
	}
	table.insert(
		rig.Connections,
		humanoid.HealthChanged:Connect(function(health: number)
			if health < rig.LastHealth - 0.5 and health > 0 then
				table.insert(rig.Layers, { Step = A.Flinch, Started = os.clock(), Additive = true })
			end
			rig.LastHealth = health
		end)
	)
	table.insert(
		rig.Connections,
		character.DescendantAdded:Connect(function(d: Instance)
			-- Joints rebuilt after a ragdoll come back as new instances.
			if d:IsA("Motor6D") or d:IsA("AnimationConstraint") then
				task.defer(function()
					if rigsByUserId[player.UserId] == rig then
						rig.Joints = findJoints(character, if isR6 then R6_JOINTS else R15_JOINTS)
					end
				end)
			end
		end)
	)
	rigsByUserId[player.UserId] = rig
end

local function onCast(userId: number, _color: Color3, spellId: string)
	local rig = rigsByUserId[userId]
	local steps = A.Casts[spellId]
	if not (rig and steps) then
		return
	end
	-- A new cast replaces any cast still playing (flinches stay).
	local kept: { Layer } = {}
	for _, layer in rig.Layers do
		if layer.Additive then
			table.insert(kept, layer)
		end
	end
	local now = os.clock()
	for _, step in steps do
		table.insert(kept, { Step = step, Started = now, Additive = false })
	end
	rig.Layers = kept
end

local function stepRig(rig: Rig, now: number)
	local character = rig.Character
	if character:GetAttribute("Ragdolled") == true or rig.Humanoid.Health <= 0 then
		release(rig)
		rig.Layers = {}
		return
	end

	-- Work out each layer's weight this frame, dropping finished ones.
	local active: { { Rotations: { [string]: CFrame }, Weight: number, Additive: boolean } } = {}
	local kept: { Layer } = {}
	for _, layer in rig.Layers do
		local w = weightOf(layer.Step, now - layer.Started)
		if w then
			table.insert(kept, layer)
			local pose = A.Poses[layer.Step.Pose]
			if pose and w > 0 then
				table.insert(active, { Rotations = poseRotations(rig, pose), Weight = w, Additive = layer.Additive })
			end
		end
	end
	rig.Layers = kept
	local hold = poseRotations(rig, A.Hold)

	for name, joint in rig.Joints do
		local motor = joint.Motor
		if motor.Parent == nil then
			continue
		end
		local current = motor.Transform
		local base = if joint.LastApplied and current == joint.LastApplied then joint.LastBase else current
		-- Hold is added on top of the walk cycle.
		local result = base * (hold[name] or CFrame.identity)
		-- Cast poses take over the joints they name, blending by weight.
		for _, layer in active do
			local rotation = layer.Rotations[name]
			if rotation and not layer.Additive then
				result = result:Lerp(CFrame.new(base.Position) * rotation, layer.Weight)
			end
		end
		-- Flinches are added on top of everything.
		for _, layer in active do
			local rotation = layer.Rotations[name]
			if rotation and layer.Additive then
				result = result * CFrame.identity:Lerp(rotation, layer.Weight)
			end
		end
		joint.LastBase = base
		if result ~= base then
			(motor :: any).Transform = result
			joint.LastApplied = result
		else
			joint.LastApplied = nil
		end
	end
end

function WizardAnimController:Start()
	if not A.Enabled then
		return
	end
	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character: Model)
			track(player, character)
		end)
		player.CharacterRemoving:Connect(function()
			untrack(player.UserId)
		end)
		if player.Character then
			task.spawn(track, player, player.Character)
		end
	end
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
	Players.PlayerRemoving:Connect(function(player: Player)
		untrack(player.UserId)
	end)

	Vfx.Cast:Connect(onCast)

	RunService.Stepped:Connect(function()
		local now = os.clock()
		for userId, rig in rigsByUserId do
			if rig.Character.Parent == nil then
				untrack(userId)
			else
				stepRig(rig, now)
			end
		end
	end)
end

return WizardAnimController
