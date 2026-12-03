--!strict
-- Sends cast requests and plays cosmetic VFX immediately for responsiveness
-- (design doc: "The client plays cosmetic VFX immediately"). The server stays
-- the authority: this file only predicts what the server will most likely
-- accept, and rolls back if it refuses.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local Types = require(ReplicatedStorage.Shared.Types)

local Client = script.Parent.Parent
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local Vfx = require(Client.Vfx.Vfx)

type SpellDef = Types.SpellDef
type CastRejectReason = Types.CastRejectReason

local player = Players.LocalPlayer

-- Slot 5 casts the readied Spell Page from the bag (milestone 7).
local PAGE_SLOT = DeathConfig.Pages.Slot

local SpellController = {
	Priority = 0,
	-- (slot, reason) when a cast is refused locally or by the server; the HUD flashes the slot.
	CastFailed = Signal.new() :: Signal.Signal<number, CastRejectReason>,
}

local nextCastId = 0
local pending: { [number]: { Slot: number, SpellId: string, Key: string } } = {}
local predictedReadyAt: { [string]: number } = {}

local castRemote: RemoteEvent

local function now(): number
	return workspace:GetServerTimeNow()
end

function SpellController:GetSpellInSlot(slot: number): SpellDef?
	local spellId = player:GetAttribute(if slot == PAGE_SLOT then "PageSpell" else `Slot{slot}`)
	if type(spellId) ~= "string" or spellId == "" then
		return nil
	end
	return SpellsConfig.get(spellId)
end

-- The cooldown a cast from `slot` waits on: pages keep their own (Config/Death.Pages).
function SpellController:CooldownKey(slot: number, spellId: string): string
	if slot == PAGE_SLOT and DeathConfig.Pages.OwnCooldown then
		return `Page_{spellId}`
	end
	return spellId
end

-- Server time when the spell (or a cooldown key from CooldownKey) is ready,
-- including my own not-yet-confirmed cast.
function SpellController:GetReadyAt(spellId: string): number
	local server = player:GetAttribute(`CD_{spellId}`)
	local serverReady = if type(server) == "number" then server else 0
	return math.max(serverReady, predictedReadyAt[spellId] or 0)
end

function SpellController:GetMana(): (number, number)
	local mana = player:GetAttribute("Mana")
	local maxMana = player:GetAttribute("MaxMana")
	return if type(mana) == "number" then mana else 0, if type(maxMana) == "number" then maxMana else SpellsConfig.Mana.Max
end

local function localReject(slot: number): CastRejectReason?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not (character and humanoid) or humanoid.Health <= 0 then
		return "Dead"
	end
	if character:GetAttribute("Ragdolled") == true then
		return "Ragdolled"
	end
	if character:GetAttribute("Downed") == true then
		return "Downed"
	end
	local spell = SpellController:GetSpellInSlot(slot)
	if not spell then
		return "EmptySlot"
	end
	if now() < SpellController:GetReadyAt(SpellController:CooldownKey(slot, spell.Id)) then
		return "Cooldown"
	end
	if slot == PAGE_SLOT and not DeathConfig.Pages.UsesMana then
		return nil -- the page's charges pay for it
	end
	local mana = SpellController:GetMana()
	if mana < spell.ManaCost then
		return "NoMana"
	end
	return nil
end

-- Frost Lance's lunge: push my own character forward along the aim (flattened, so
-- it never launches me into the air) for DashTime. My client owns my character's
-- physics, so this is also what everyone else sees. Walls stop it as usual.
local function lungeDash(character: Model, root: BasePart, direction: Vector3, def: Types.LungeDef)
	local flat = Vector3.new(direction.X, 0, direction.Z)
	if flat.Magnitude < 1e-3 or def.DashDistance <= 0 or def.DashTime <= 0 then
		return
	end
	flat = flat.Unit
	local attachment = Instance.new("Attachment")
	attachment.Name = "LungeAttachment"
	attachment.Parent = root
	local push = Instance.new("LinearVelocity")
	push.Name = "LungePush"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VelocityConstraintMode = Enum.VelocityConstraintMode.Line -- only along the lunge; gravity still works
	push.LineDirection = flat
	push.LineVelocity = def.DashDistance / def.DashTime
	push.MaxForce = root.AssemblyMass * 4000
	push.Parent = root
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.Heartbeat:Connect(function()
		local stop = os.clock() - started >= def.DashTime
			or root.Parent == nil
			or character:GetAttribute("Ragdolled") == true
			or character:GetAttribute("Downed") == true
		if not stop then
			return
		end
		connection:Disconnect()
		push:Destroy()
		attachment:Destroy()
		if root.Parent then
			-- Plant the feet: drop the lunge speed so it doesn't slide on.
			local v = root.AssemblyLinearVelocity
			root.AssemblyLinearVelocity = Vector3.new(v.X * 0.2, v.Y, v.Z * 0.2)
		end
	end)
end

local function playLocalEffects(castId: number, spell: SpellDef, aimPoint: Vector3)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not (root and root:IsA("BasePart")) then
		return
	end
	if spell.Kind == "Projectile" then
		local function launch(from: BasePart, announce: boolean)
			local origin = SpellMath.castOrigin(from.CFrame, SpellsConfig.Casting.CastOffset)
			local direction = SpellMath.aimDirection(origin, aimPoint, from.CFrame.LookVector)
			Vfx.predictProjectile(castId, spell, origin, direction, announce)
		end
		local delay = spell.CastDelay or 0
		if delay <= 0 then
			launch(root, true)
			return
		end
		-- Wind-up (Config/Spells CastDelay): animate now, launch the ball when the
		-- server will, unless the cast was refused or interrupted meanwhile.
		local origin = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
		Vfx.Cast:Fire(player.UserId, spell.Vfx.Color, spell.Id, SpellMath.aimDirection(origin, aimPoint, root.CFrame.LookVector))
		task.delay(delay, function()
			local body = player.Character
			local humanoid = if body then body:FindFirstChildOfClass("Humanoid") else nil
			local current = if body then body:FindFirstChild("HumanoidRootPart") else nil
			if
				not body
				or not pending[castId]
				or body ~= character
				or not humanoid
				or humanoid.Health <= 0
				or body:GetAttribute("Ragdolled") == true
				or body:GetAttribute("Downed") == true
				or not (current and current:IsA("BasePart"))
			then
				return
			end
			launch(current :: BasePart, false)
		end)
	elseif spell.Kind == "Lunge" and spell.Lunge then
		-- Frost Lance: the staff stretches out, the ice reaches its tip, and I lunge.
		local origin = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
		local direction = SpellMath.aimDirection(origin, aimPoint, root.CFrame.LookVector)
		Vfx.Cast:Fire(player.UserId, spell.Vfx.Color, spell.Id, direction)
		local tip, hitWall = Vfx.lanceTip(character, origin, direction, spell.Lunge)
		Vfx.frostLance(spell, character, origin, tip, hitWall)
		lungeDash(character :: Model, root, direction, spell.Lunge)
	elseif spell.Kind == "Blink" then
		Vfx.blinkDepart(root.Position, spell.Vfx.Color, character)
		Vfx.blinkVanishLocal(character)
		Vfx.Cast:Fire(player.UserId, spell.Vfx.Color, spell.Id)
	end
	-- Ward: the server's bubble appears on everyone's screen, nothing to predict.
end

local function tryCast(slot: number)
	local reason = localReject(slot)
	local spell = SpellController:GetSpellInSlot(slot)
	if reason or not spell then
		SpellController.CastFailed:Fire(slot, reason or "EmptySlot")
		return
	end
	nextCastId += 1
	local castId = nextCastId
	local aimPoint = CameraController:GetAimPoint()

	local key = SpellController:CooldownKey(slot, spell.Id)
	pending[castId] = { Slot = slot, SpellId = spell.Id, Key = key }
	predictedReadyAt[key] = now() + spell.Cooldown
	castRemote:FireServer(slot, aimPoint, castId)
	playLocalEffects(castId, spell, aimPoint)

	-- Forget the pending entry once the server has surely answered or accepted.
	task.delay(3, function()
		pending[castId] = nil
	end)
end

local function onCastResult(payload: Types.CastResultPayload)
	if payload.Ok then
		return
	end
	local cast = pending[payload.CastId]
	pending[payload.CastId] = nil
	Vfx.cancelPredicted(payload.CastId)
	if cast then
		predictedReadyAt[cast.Key] = nil -- trust the server's cooldown attribute again
		SpellController.CastFailed:Fire(cast.Slot, payload.Reason or "BadRequest")
	end
end

local function onSpellEffect(payload: Types.SpellEffectPayload)
	local spell = SpellsConfig.get(payload.SpellId)
	if not spell then
		return
	end
	local isMine = payload.CasterUserId == player.UserId
	if spell.Kind == "Blink" and payload.From and payload.To then
		local caster = if isMine then player.Character else Vfx.characterOf(payload.CasterUserId)
		if not isMine then
			Vfx.blinkDepart(payload.From, spell.Vfx.Color, caster)
			Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color, spell.Id)
		end
		Vfx.blinkTravel(payload.From, payload.To, spell.Vfx.Color)
		-- The caster vanishes for a split second and reappears with the arrival burst.
		local to, color = payload.To, spell.Vfx.Color
		local reveal = Vfx.blinkHide(caster)
		task.delay(math.max(0, reveal - os.clock()), function()
			Vfx.blinkArrive(to, color)
		end)
	elseif spell.Kind == "Ward" and payload.To then
		Vfx.wardCast(payload.To, spell.Vfx.Color)
		Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color, spell.Id)
	elseif spell.Kind == "Lunge" and payload.From and payload.To and not isMine then
		-- Someone else's Frost Lance (mine was drawn when I cast it).
		local caster = Vfx.characterOf(payload.CasterUserId)
		local line = payload.To - payload.From
		local reach = if spell.Lunge then spell.Lunge.Reach else line.Magnitude
		Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color, spell.Id, if line.Magnitude > 1e-3 then line.Unit else nil)
		Vfx.frostLance(spell, caster, payload.From, payload.To, line.Magnitude < reach - 0.5)
	elseif spell.Kind == "Projectile" and payload.To and not isMine then
		-- Someone else started a wind-up (CastDelay); their ball arrives later.
		local caster = Vfx.characterOf(payload.CasterUserId)
		local root = if caster then caster:FindFirstChild("HumanoidRootPart") else nil
		local aim = if root and root:IsA("BasePart") then payload.To - root.Position else nil
		Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color, spell.Id, if aim and aim.Magnitude > 1e-3 then aim.Unit else nil)
	end
end

-- Same as pressing the slot's key. Used by playtest scripts.
function SpellController:TryCast(slot: number)
	tryCast(slot)
end

function SpellController:Init()
	castRemote = Net.event("CastSpell")
end

function SpellController:Start()
	InputController.CastSlot:Connect(tryCast)
	Net.event("CastResult").OnClientEvent:Connect(onCastResult)
	Net.event("ProjectileSpawned").OnClientEvent:Connect(function(payload: Types.ProjectileSpawnedPayload)
		Vfx.onProjectileSpawned(payload, payload.CasterUserId == player.UserId)
	end)
	Net.event("ProjectileEnded").OnClientEvent:Connect(Vfx.onProjectileEnded)
	Net.event("SpellEffect").OnClientEvent:Connect(onSpellEffect)
end

return SpellController
