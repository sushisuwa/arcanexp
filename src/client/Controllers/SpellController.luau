--!strict
-- Sends cast requests and plays cosmetic VFX immediately for responsiveness
-- (design doc: "The client plays cosmetic VFX immediately"). The server stays
-- the authority: this file only predicts what the server will most likely
-- accept, and rolls back if it refuses.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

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

local function playLocalEffects(castId: number, spell: SpellDef, aimPoint: Vector3)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not (root and root:IsA("BasePart")) then
		return
	end
	if spell.Kind == "Projectile" then
		local origin = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
		local direction = SpellMath.aimDirection(origin, aimPoint, root.CFrame.LookVector)
		Vfx.predictProjectile(castId, spell, origin, direction)
	elseif spell.Kind == "Blink" then
		Vfx.blinkDepart(root.Position, spell.Vfx.Color, character)
		Vfx.Cast:Fire(player.UserId, spell.Vfx.Color)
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
		if not isMine then
			Vfx.blinkDepart(payload.From, spell.Vfx.Color, Vfx.characterOf(payload.CasterUserId))
			Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color)
		end
		Vfx.blinkTravel(payload.From, payload.To, spell.Vfx.Color)
		Vfx.blinkArrive(payload.To, spell.Vfx.Color)
	elseif spell.Kind == "Ward" and payload.To then
		Vfx.wardCast(payload.To, spell.Vfx.Color)
		Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color)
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
