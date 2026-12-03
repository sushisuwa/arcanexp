--!strict
--[[
	Animated Armor (DOC): 120 HP, melee 20 damage after a 1.5 s wind-up, slow and
	tanky, can be knocked down by Fireball.

	The wind-up is the tell: the sword arm rises and the eyes turn red. The swing
	lands only if you're still in front of it and within HitRange, so stepping
	back (or Blinking away) during the wind-up dodges it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local EnemiesConfig = require(Shared.Config.Enemies)
local StateMachine = require(Shared.Enemies.EnemyStateMachine)

local Ragdoll = require(script.Parent.Parent.Combat.Ragdoll)
local Enemy = require(script.Parent.Enemy)

type Enemy = Enemy.Enemy

local Armor = {}

local WIND_UP_ANGLE = math.rad(165) -- sword arm raised overhead
local STRIKE_ANGLE = math.rad(70) -- chopped down in front
local ANGRY = Color3.fromRGB(255, 50, 40)

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function loadTrack(enemy: Enemy, name: string, id: string): AnimationTrack?
	local animator = enemy.Humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.Name = name
	animation.AnimationId = id
	local ok, track = pcall(function()
		return animator:LoadAnimation(animation)
	end)
	return if ok then track else nil
end

local function setEyes(enemy: Enemy, color: Color3)
	for _, eye in enemy.Rig.Eyes do
		eye.Color = color
	end
	local head = enemy.Model:FindFirstChild("Head")
	local light = head and head:FindFirstChild("EyeLight")
	if light and light:IsA("PointLight") then
		light.Color = color
		light.Brightness = if color == ANGRY then 3 else 1
	end
end

local function setArm(enemy: Enemy, angle: number, time: number)
	local shoulder, base = enemy.Rig.Shoulder, enemy.Rig.ShoulderC0
	if not (shoulder and base) then
		return
	end
	local goal = base * CFrame.Angles(0, 0, angle)
	if time <= 0 then
		shoulder.C0 = goal
	else
		TweenService:Create(shoulder, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { C0 = goal }):Play()
	end
end

local function animate(enemy: Enemy)
	local walk: AnimationTrack? = enemy.Data.Walk
	local idle: AnimationTrack? = enemy.Data.Idle
	if enemy.Data.Swinging then
		return
	end
	local speed = flat(enemy.Root.AssemblyLinearVelocity).Magnitude
	if speed > 1 then
		if walk and not walk.IsPlaying then
			walk:Play(0.2)
			if idle then
				idle:Stop(0.2)
			end
		end
		if walk then
			walk:AdjustSpeed(math.max(0.4, speed / 14))
		end
	elseif walk and walk.IsPlaying then
		walk:Stop(0.2)
		if idle then
			idle:Play(0.2)
		end
	elseif idle and not idle.IsPlaying then
		idle:Play(0.2)
	end
end

local function interrupted(enemy: Enemy): boolean
	return not enemy.Alive or enemy.Model:GetAttribute("Ragdolled") == true
end

local function endSwing(enemy: Enemy)
	enemy.Data.Swinging = false
	setArm(enemy, 0, 0.3)
	if enemy.Alive then
		setEyes(enemy, enemy.Def.AccentColor)
	end
end

local function swing(enemy: Enemy)
	local melee = enemy.Def.Melee
	local target = Enemy.target(enemy)
	if not (melee and target) then
		return
	end
	enemy.Data.Swinging = true
	local walk: AnimationTrack? = enemy.Data.Walk
	if walk then
		walk:Stop(0.1)
	end
	Enemy.stop(enemy)
	Enemy.face(enemy, target.Position)
	setEyes(enemy, ANGRY)
	setArm(enemy, WIND_UP_ANGLE, 0.5)
	enemy.Model:SetAttribute("WindingUp", true)

	local started = os.clock()
	while os.clock() - started < melee.WindUp do
		if interrupted(enemy) then
			enemy.Model:SetAttribute("WindingUp", nil)
			endSwing(enemy)
			return
		end
		-- It tracks you for most of the wind-up, then commits to the swing.
		local current = Enemy.target(enemy)
		if current and os.clock() - started < melee.WindUp * 0.7 then
			Enemy.face(enemy, current.Position)
		end
		task.wait(0.05)
	end
	enemy.Model:SetAttribute("WindingUp", nil)

	setArm(enemy, STRIKE_ANGLE, 0.12)
	task.wait(0.1)
	local victim = Enemy.target(enemy)
	if victim and not interrupted(enemy) then
		local offset = victim.Feet - Enemy.feet(enemy)
		local flatOffset = flat(offset)
		local inFront = flatOffset.Magnitude < 0.5 or enemy.Root.CFrame.LookVector:Dot(flatOffset.Unit) >= melee.HitArc
		if flatOffset.Magnitude <= melee.HitRange and math.abs(offset.Y) < 5 and inFront then
			enemy.Context.ApplyDamage(victim.Character, melee.Damage, Enemy.source(enemy))
		end
	end
	task.wait(melee.Recovery)
	endSwing(enemy)
end

function Armor.setup(enemy: Enemy)
	enemy.Model.Parent = enemy.Folder
	Ragdoll.prepare(enemy.Model)
	Enemy.claimPhysics(enemy)
	enemy.Data.Idle = loadTrack(enemy, "Idle", EnemiesConfig.Animations.Idle)
	enemy.Data.Walk = loadTrack(enemy, "Walk", EnemiesConfig.Animations.Walk)
	local idle: AnimationTrack? = enemy.Data.Idle
	if idle then
		idle.Looped = true
		idle:Play()
	end
	local walk: AnimationTrack? = enemy.Data.Walk
	if walk then
		walk.Looped = true
	end
end

function Armor.act(enemy: Enemy, now: number)
	local state = enemy.Brain.State
	local move = enemy.Def.Move
	if state == "Idle" then
		Enemy.returnHome(enemy, now)
	elseif state == "Alert" then
		Enemy.stop(enemy)
		local target = Enemy.target(enemy)
		if target then
			Enemy.face(enemy, target.Position)
		end
	elseif state == "Chase" then
		local goal = enemy.LastKnown
		local target = Enemy.target(enemy)
		local melee = enemy.Def.Melee
		if target and melee and flat(target.Feet - Enemy.feet(enemy)).Magnitude <= melee.Range - 2 then
			-- Close enough to swing: don't shove into the player between swings.
			Enemy.stop(enemy)
			Enemy.face(enemy, target.Position)
		elseif goal then
			Enemy.moveTo(enemy, goal, move.WalkSpeed, now)
		else
			Enemy.stop(enemy)
		end
	elseif state == "Attack" then
		swing(enemy)
		StateMachine.finishAttack(enemy.Brain)
	end
	animate(enemy)
end

function Armor.died(enemy: Enemy)
	enemy.Data.Swinging = true
	setEyes(enemy, Color3.fromRGB(30, 30, 35))
	local head = enemy.Model:FindFirstChild("Head")
	local light = head and head:FindFirstChild("EyeLight")
	if light and light:IsA("PointLight") then
		light.Enabled = false
	end
	for _, key in { "Walk", "Idle" } do
		local track: AnimationTrack? = enemy.Data[key]
		if track then
			track:Stop(0)
		end
	end
	-- The magic leaves it and it clatters to the floor.
	Ragdoll.apply(enemy.Model, 0, nil, true)
end

return Armor
