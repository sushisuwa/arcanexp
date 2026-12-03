--!strict
--[[
	Mimic (DOC): 80 HP, lunge bite for 25 damage. "Looks exactly like a relic
	chest until a player is within 6 studs or tries to open it."

	While dormant the Mimic is not in the world at all: what players see is a
	real relic chest built by Loot/Pickups, with the same "Pick up / Relic Chest"
	prompt, so nothing about it gives it away. Pressing F on it, or stepping
	within 6 studs, swaps the chest for the Mimic's body facing that player.
	Noticing rules (Resonance range and so on) don't apply while it's disguised.

	After it loses its target and gets home it hides again (RedisguiseAfter).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage.Shared
local ItemsConfig = require(Shared.Config.Items)
local LootTypes = require(Shared.LootTypes)
local StateMachine = require(Shared.Enemies.EnemyStateMachine)

local Pickups = require(script.Parent.Parent.Loot.Pickups)
local Ragdoll = require(script.Parent.Parent.Combat.Ragdoll)
local Chill = require(script.Parent.Parent.Combat.Chill)
local EnemyRigs = require(script.Parent.EnemyRigs)
local Enemy = require(script.Parent.Enemy)

type Enemy = Enemy.Enemy
type BagItem = LootTypes.BagItem

local Mimic = {}

local FAKE_LOOT_ID_BASE = 1000000

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function setMouth(enemy: Enemy, degrees: number, time: number)
	local lid, base = enemy.Rig.Lid, enemy.Rig.LidC0
	if not (lid and base) then
		return
	end
	local goal = base * CFrame.Angles(math.rad(degrees), 0, 0)
	if time <= 0 then
		lid.C0 = goal
	else
		TweenService:Create(lid, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { C0 = goal }):Play()
	end
end

local function aliveRoot(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
		return root
	end
	return nil
end

-- The disguise: a real relic chest from Loot/Pickups, same model, same prompt.
local function disguise(enemy: Enemy)
	local item: BagItem = { Uid = 0, Kind = "Relic", Count = 1, Rarity = enemy.Rarity or "Common" }
	local yaw: number = enemy.Data.Yaw or 0
	local model, prompt = Pickups.build(item, enemy.Home, yaw)
	-- Same attributes LootService puts on real loot.
	model:SetAttribute("LootId", FAKE_LOOT_ID_BASE + enemy.Id)
	model:SetAttribute("Kind", "Relic")
	prompt.Triggered:Connect(function(player: Player)
		-- DOC: trying to open it wakes it. Same range check as a real pickup.
		local root = aliveRoot(player)
		if not root or enemy.Brain.State ~= "Dormant" then
			return
		end
		local reach = ItemsConfig.Pickup.PromptDistance + ItemsConfig.Pickup.DistanceSlack
		if (root.Position - model:GetPivot().Position).Magnitude <= reach then
			enemy.Data.RevealedBy = player
		end
	end)
	model.Parent = enemy.Context.RoomModelAt(enemy.Home + Vector3.new(0, 1, 0)) or enemy.Folder
	enemy.Data.Disguise = model
	enemy.Data.RevealedBy = nil
	enemy.Model.Parent = nil -- the body waits out of the world
end

local function reveal(enemy: Enemy)
	local chest: Model? = enemy.Data.Disguise
	enemy.Data.Disguise = nil
	if chest then
		chest:Destroy()
	end
	local target = Enemy.target(enemy)
	local height = EnemyRigs.RootHeight.Mimic
	local position = enemy.Home + Vector3.new(0, height, 0)
	local look = if target then flat(target.Position - position) else Vector3.zero
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	enemy.Model:PivotTo(CFrame.lookAt(position, position + look.Unit))
	enemy.Model.Parent = enemy.Folder
	Ragdoll.prepare(enemy.Model)
	Enemy.claimPhysics(enemy)
	-- Springs up with its mouth open.
	setMouth(enemy, 55, 0.15)
	enemy.Humanoid.Jump = true
	task.delay(0.5, setMouth, enemy, 20, 0.2)
end

local function interrupted(enemy: Enemy): boolean
	return not enemy.Alive or enemy.Model:GetAttribute("Ragdolled") == true
end

local function lunge(enemy: Enemy)
	local def = enemy.Def.Lunge
	local target = Enemy.target(enemy)
	if not (def and target) then
		return
	end
	local humanoid = enemy.Humanoid
	Enemy.stop(enemy)
	Enemy.face(enemy, target.Position)
	enemy.Model:SetAttribute("WindingUp", true)
	setMouth(enemy, 70, def.WindUp * 0.8) -- the tell: jaws wide open
	local started = os.clock()
	while os.clock() - started < def.WindUp do
		if interrupted(enemy) then
			enemy.Model:SetAttribute("WindingUp", nil)
			return
		end
		local current = Enemy.target(enemy)
		if current then
			Enemy.face(enemy, current.Position)
		end
		task.wait(0.05)
	end
	enemy.Model:SetAttribute("WindingUp", nil)

	local victim = Enemy.target(enemy)
	if not victim or interrupted(enemy) then
		return
	end
	local from = enemy.Root.Position
	local offset = flat(victim.Position - from)
	local direction = if offset.Magnitude > 0.1 then offset.Unit else enemy.Root.CFrame.LookVector
	humanoid.WalkSpeed = def.Speed * Chill.factor(enemy.Model) -- a chilled Mimic lunges slower too
	humanoid:MoveTo(from + direction * (offset.Magnitude + 4))
	humanoid.Jump = true
	local bitten = false
	local lungeStart = os.clock()
	while os.clock() - lungeStart < def.Duration and not interrupted(enemy) do
		task.wait()
		local current = Enemy.target(enemy)
		if not bitten and current and (current.Position - enemy.Root.Position).Magnitude <= def.BiteRange then
			bitten = true
			setMouth(enemy, 0, 0.08) -- chomp
			enemy.Context.ApplyDamage(current.Character, def.Damage, Enemy.source(enemy))
		end
	end
	humanoid.WalkSpeed = enemy.Def.Move.WalkSpeed
	Enemy.stop(enemy)
	if not bitten then
		setMouth(enemy, 0, 0.12)
	end
	task.wait(def.Recovery)
	if enemy.Alive then
		setMouth(enemy, 20, 0.2)
	end
end

function Mimic.setup(enemy: Enemy)
	enemy.Data.Yaw = enemy.Rng:NextNumber(0, 2 * math.pi)
	if enemy.Brain.State == "Dormant" then
		disguise(enemy)
	else
		enemy.Model.Parent = enemy.Folder
		Ragdoll.prepare(enemy.Model)
		Enemy.claimPhysics(enemy)
	end
end

function Mimic.position(enemy: Enemy): Vector3
	if enemy.Data.Disguise then
		return enemy.Home
	end
	return enemy.Root.Position - Vector3.new(0, EnemyRigs.RootHeight.Mimic, 0)
end

function Mimic.stateChanged(enemy: Enemy, from: string, to: string)
	if from == "Dormant" and to ~= "Dormant" then
		reveal(enemy)
	end
	enemy.Data.IdleSince = if to == "Idle" then os.clock() else nil
end

function Mimic.act(enemy: Enemy, now: number)
	local state = enemy.Brain.State
	local def = enemy.Def
	if state == "Dormant" then
		return
	elseif state == "Idle" then
		-- Walk all the way back onto its spot (returnHome stops within a few
		-- studs), since the chest reappears exactly there.
		local offHome = flat(Enemy.feet(enemy) - enemy.Home).Magnitude
		if offHome > 1 then
			Enemy.moveTo(enemy, enemy.Home, def.Move.ReturnSpeed, now)
		else
			Enemy.stop(enemy)
		end
		local lungeDef = def.Lunge
		local idleSince: number? = enemy.Data.IdleSince
		local home = offHome <= 1.5
		if lungeDef and idleSince and home and now - idleSince >= lungeDef.RedisguiseAfter then
			-- Nobody close enough to see it change back.
			for _, target in enemy.Context.Targets() do
				if (target.Feet - enemy.Home).Magnitude <= lungeDef.RevealDistance * 2 then
					return
				end
			end
			Enemy.forceState(enemy, "Dormant")
			disguise(enemy)
		end
		return
	end

	-- Revealed and hunting: the jaws chatter.
	if state ~= "Attack" and now - (enemy.Data.LastChatter or 0) > 0.22 then
		enemy.Data.LastChatter = now
		enemy.Data.ChatterOpen = not enemy.Data.ChatterOpen
		setMouth(enemy, if enemy.Data.ChatterOpen then 32 else 8, 0.12)
	end
	if state == "Alert" then
		Enemy.stop(enemy)
		local target = Enemy.target(enemy)
		if target then
			Enemy.face(enemy, target.Position)
		end
	elseif state == "Chase" then
		local goal = enemy.LastKnown
		if goal then
			Enemy.moveTo(enemy, goal, def.Move.WalkSpeed, now)
		else
			Enemy.stop(enemy)
		end
	elseif state == "Attack" then
		lunge(enemy)
		StateMachine.finishAttack(enemy.Brain)
	end
end

function Mimic.died(enemy: Enemy)
	for _, eye in enemy.Rig.Eyes do
		eye.Color = Color3.fromRGB(30, 20, 20)
	end
	setMouth(enemy, 80, 0.3)
	Ragdoll.apply(enemy.Model, 0, nil, true)
end

function Mimic.removed(enemy: Enemy)
	local chest: Model? = enemy.Data.Disguise
	if chest then
		chest:Destroy()
	end
end

return Mimic
