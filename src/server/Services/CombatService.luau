--!strict
-- CombatService: cast validation, mana, cooldowns, health, projectiles, damage
-- and ragdoll (design doc: Spellcasting and combat).
--
-- Server authority: the client sends only (slot, aimPoint, castId). The server
-- checks rate limit, argument types, that the caster is alive / not ragdolled /
-- not downed, the slot, cooldown and mana, then resolves the spell.
--
-- Replicated state (read by the HUD, never trusted back from the client):
--   Player attributes:    Mana, MaxMana, Slot1..Slot4 (spell ids), CD_<SpellId> (server time ready)
--   Character attributes: Ragdolled, WardHP, WardExpiresAt
--
-- Public API for other services:
--   CombatService:ApplyDamage(character, amount, source) -> number dealt
--   CombatService:Kill(character, source?)
--   CombatService:HealOverTime(character, total?, duration?)   -- Healing Draught
--   CombatService:RestoreMana(player, amount?)                 -- Mana Potion
--   CombatService:Ragdoll(character, duration, velocity?)      -- enemies, traps
--   CombatService:IsRagdolled(character) -> boolean
--   CombatService:SetLoadout(player, { spellId })              -- TowerService (milestone 8)
--   CombatService:SetModifiers(player, mods?)                  -- gear bonuses (milestone 8)
--   CombatService:GetMana(player) -> number?
--   CombatService:GetLoadout(player) -> { spellId }
--   Milestone 7 (DeathService):
--   CombatService:SetDownHandler(handler)       -- lethal hits on wizards with a squadmate down them
--   CombatService:SetPvPEnabled(enabled)        -- PvE raids (MatchService)
--   CombatService:SetPageSource(source)         -- slot 5 casts the readied Spell Page
--   CombatService:KnockDown(character) / StandUp(character)  -- downed ragdoll and revive
--   CombatService:IsWizard(model), SquadOf(model), IsFriendly(a, b)
--   Signals: SpellCast(player, spellId), Damaged(character, amount, source), Killed(character, source)
--   (SpellCast is the hook for cancelling extraction channels and spawn protection.)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterPlayer = game:GetService("StarterPlayer")

local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local Types = require(ReplicatedStorage.Shared.Types)

local Combat = script.Parent.Parent.Combat
local Blink = require(Combat.Blink)
local Damage = require(Combat.Damage)
local Projectiles = require(Combat.Projectiles)
local Ragdoll = require(Combat.Ragdoll)
local Ward = require(Combat.Ward)
local WizardState = require(Combat.WizardState)
local Modifiers = require(Combat.Modifiers)
local Chill = require(Combat.Chill)
local Lunge = require(Combat.Lunge)

type SpellDef = Types.SpellDef
type DamageSource = Types.DamageSource
type CastRejectReason = Types.CastRejectReason
type WizardState = WizardState.WizardState

local MAX_CAST_ID = 2 ^ 31
local PAGE_SLOT = DeathConfig.Pages.Slot

-- Where slot 5's spell comes from: the caster's readied Spell Page (DeathService).
-- Get returns the page's spell id (nil = no page); Spend uses one charge after a cast.
export type PageSource = {
	Get: (player: Player) -> string?,
	Spend: (player: Player) -> (),
}
local pageSource: PageSource? = nil

local CombatService = {
	Priority = 0,
	SpellCast = Signal.new() :: Signal.Signal<Player, string>,
	Damaged = Damage.Damaged,
	Killed = Damage.Killed,
}

local states: { [Player]: WizardState } = {}
-- The saved spell loadout (TowerService), used for a wizard's first character.
local preferredLoadout: { [Player]: { string } } = {}
local lastManaPush: { [Player]: number } = {}

local castResultRemote: RemoteEvent
local spellEffectRemote: RemoteEvent

local function now(): number
	return workspace:GetServerTimeNow()
end

local function getRoot(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function getAliveHumanoid(character: Model?): Humanoid?
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 and humanoid:GetState() ~= Enum.HumanoidStateType.Dead then
		return humanoid
	end
	return nil
end

-- Replication ---------------------------------------------------------------

local function pushMana(player: Player, state: WizardState)
	-- Round so tiny regen steps don't each cost a replication.
	player:SetAttribute("Mana", math.floor(state.Mana * 10 + 0.5) / 10)
	player:SetAttribute("MaxMana", state.MaxMana)
	lastManaPush[player] = os.clock()
end

local function pushLoadout(player: Player, state: WizardState)
	for slot = 1, SpellsConfig.SlotCount do
		player:SetAttribute(`Slot{slot}`, state.Loadout[slot])
	end
end

local function pushCooldown(player: Player, spellId: string, readyAt: number)
	player:SetAttribute(`CD_{spellId}`, readyAt)
end

local function clearCooldowns(player: Player)
	for spellId in SpellsConfig.Definitions do
		player:SetAttribute(`CD_{spellId}`, nil)
		player:SetAttribute(`CD_{WizardState.pageCooldownKey(spellId)}`, nil)
	end
end

local function reject(player: Player, castId: number, reason: CastRejectReason)
	local payload: Types.CastResultPayload = { CastId = castId, Ok = false, Reason = reason }
	castResultRemote:FireClient(player, payload)
end

-- Characters ----------------------------------------------------------------

-- Walk speed = the base speed x the trinket bonus x Frost Lance's chill.
local function refreshWalkSpeed(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (character and humanoid and humanoid.Health > 0) then
		return
	end
	local base = StarterPlayer.CharacterWalkSpeed * Modifiers.get(player).WalkSpeedMult
	humanoid.WalkSpeed = base * Chill.factor(character)
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end
	humanoid.MaxHealth = SpellsConfig.Health.Max
	humanoid.Health = SpellsConfig.Health.Max
	Ragdoll.prepare(character)

	-- Fresh mana and cooldowns each life; the chosen loadout carries over.
	local previous = states[player]
	local state = WizardState.new(now(), if previous then previous.Loadout else preferredLoadout[player])
	states[player] = state
	pushMana(player, state)
	pushLoadout(player, state)
	clearCooldowns(player)

	humanoid.Died:Connect(function()
		Ward.clear(character)
		Chill.clear(character)
		Ragdoll.apply(character, 0, nil, true)
	end)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

-- Casting -------------------------------------------------------------------

-- Where the spell leaves the body. If the caster is hugging a wall the offset
-- point could be inside or behind it, so pull it back to the wall surface.
local function safeCastOrigin(character: Model, root: BasePart): Vector3
	local desired = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local offset = desired - root.Position
	local blocked = workspace:Raycast(root.Position, offset, params)
	if blocked then
		return blocked.Position - offset.Unit * 0.5
	end
	return desired
end

local function resolveSpell(player: Player, character: Model, root: BasePart, spell: SpellDef, aimPoint: Vector3, castId: number)
	local source: DamageSource = {
		Attacker = player,
		AttackerCharacter = character,
		SpellId = spell.Id,
		Kind = "Spell",
	}

	if spell.Kind == "Projectile" then
		local function launch(from: BasePart)
			local origin = safeCastOrigin(character, from)
			local direction = SpellMath.aimDirection(origin, aimPoint, from.CFrame.LookVector)
			Projectiles.spawn(spell, source, origin, direction, castId)
		end
		local delay = spell.CastDelay or 0
		if delay <= 0 then
			launch(root)
			return
		end
		-- Wind-up: everyone sees the cast animation start now, the spell leaves later.
		local payload: Types.SpellEffectPayload = { SpellId = spell.Id, CasterUserId = player.UserId, To = aimPoint }
		spellEffectRemote:FireAllClients(payload)
		task.delay(delay, function()
			local interrupted: CastRejectReason? = nil
			if player.Character ~= character or not getAliveHumanoid(character) then
				interrupted = "Dead"
			elseif Ragdoll.isRagdolled(character) then
				interrupted = "Ragdolled"
			elseif character:GetAttribute("Downed") == true then
				interrupted = "Downed"
			end
			local current = getRoot(character)
			if interrupted or not current then
				-- Mana and cooldown stay spent; tell the caster so it drops its predicted ball.
				reject(player, castId, interrupted or "Dead")
				return
			end
			launch(current)
		end)
	elseif spell.Kind == "Blink" then
		local blinkDef = spell.Blink
		if blinkDef then
			local from, to = Blink.cast(character, blinkDef, aimPoint)
			local payload: Types.SpellEffectPayload =
				{ SpellId = spell.Id, CasterUserId = player.UserId, From = from, To = to }
			spellEffectRemote:FireAllClients(payload)
		end
	elseif spell.Kind == "Lunge" then
		-- Frost Lance: the hits land now; the caster's client plays the lunge forward.
		local lungeDef = spell.Lunge
		if lungeDef then
			local origin = safeCastOrigin(character, root)
			local direction = SpellMath.aimDirection(origin, aimPoint, root.CFrame.LookVector)
			local tip = Lunge.strike(lungeDef, source, origin, direction)
			local payload: Types.SpellEffectPayload =
				{ SpellId = spell.Id, CasterUserId = player.UserId, From = origin, To = tip }
			spellEffectRemote:FireAllClients(payload)
		end
	elseif spell.Kind == "Ward" then
		Ward.raise(character, spell)
		local payload: Types.SpellEffectPayload =
			{ SpellId = spell.Id, CasterUserId = player.UserId, To = root.Position }
		spellEffectRemote:FireAllClients(payload)
	end
end

local function onCastRequest(player: Player, slot: unknown, aimPoint: unknown, castId: unknown)
	local state = states[player]
	if not state then
		return
	end
	-- castId is only used to reply; without a valid one, drop the request silently.
	if type(castId) ~= "number" or castId ~= math.floor(castId) or castId < 0 or castId > MAX_CAST_ID then
		return
	end
	local t = now()
	if not WizardState.takeRequestToken(state, t) then
		reject(player, castId, "RateLimited")
		return
	end
	if
		type(slot) ~= "number"
		or slot ~= math.floor(slot)
		or slot < 1
		or (slot > SpellsConfig.SlotCount and slot ~= PAGE_SLOT)
		or typeof(aimPoint) ~= "Vector3"
	then
		reject(player, castId, "BadRequest")
		return
	end
	local aim = aimPoint :: Vector3
	if not SpellMath.isFiniteVector(aim) then
		reject(player, castId, "BadRequest")
		return
	end

	local character = player.Character
	local humanoid = getAliveHumanoid(character)
	local root = if character then getRoot(character) else nil
	if not (character and humanoid and root) then
		reject(player, castId, "Dead")
		return
	end
	if Ragdoll.isRagdolled(character) then
		reject(player, castId, "Ragdolled")
		return
	end
	if character:GetAttribute("Downed") == true then
		reject(player, castId, "Downed") -- downed state arrives in milestone 7
		return
	end

	local fromPage = slot == PAGE_SLOT
	local spell: SpellDef?
	if fromPage then
		local spellId = if pageSource then pageSource.Get(player) else nil
		spell = if spellId then SpellsConfig.get(spellId) else nil
	else
		spell = WizardState.spellInSlot(state, slot)
	end
	if not spell then
		reject(player, castId, "EmptySlot")
		return
	end

	if fromPage then
		-- A Spell Page: its charges pay for it (Config/Death.Pages).
		local key = if DeathConfig.Pages.OwnCooldown then WizardState.pageCooldownKey(spell.Id) else spell.Id
		local ok, reason = WizardState.canCastPage(state, spell, t, key)
		if ok and DeathConfig.Pages.UsesMana and state.Mana < spell.ManaCost then
			ok, reason = false, "NoMana"
		end
		if not ok then
			reject(player, castId, reason or "BadRequest")
			return
		end
		WizardState.commitPageCast(state, spell, t, key)
		if DeathConfig.Pages.UsesMana then
			WizardState.restoreMana(state, -spell.ManaCost)
			pushMana(player, state)
		end
		pushCooldown(player, key, state.Cooldowns[key])
		if pageSource then
			pageSource.Spend(player)
		end
	else
		local ok, reason = WizardState.canCast(state, spell, t)
		if not ok then
			reject(player, castId, reason or "BadRequest")
			return
		end
		WizardState.commitCast(state, spell, t)
		pushMana(player, state)
		pushCooldown(player, spell.Id, state.Cooldowns[spell.Id])
	end

	aim = SpellMath.clampAimPoint(root.Position, aim, SpellsConfig.Casting.MaxAimDistance)
	resolveSpell(player, character, root, spell, aim, castId)
	CombatService.SpellCast:Fire(player, spell.Id)
end

local function onHeartbeat(dt: number)
	local t = now()
	local interval = SpellsConfig.Casting.ManaReplicationInterval
	local clock = os.clock()
	for player, state in states do
		local before = state.Mana
		WizardState.tick(state, t, dt)
		if state.Mana ~= before then
			local reachedMax = state.Mana >= state.MaxMana
			if reachedMax or clock - (lastManaPush[player] or 0) >= interval then
				pushMana(player, state)
			end
		end
	end
end

-- Service lifecycle ---------------------------------------------------------

function CombatService:Init()
	castResultRemote = Net.event("CastResult")
	spellEffectRemote = Net.event("SpellEffect")
end

function CombatService:Start()
	Projectiles.start()
	Net.event("CastSpell").OnServerEvent:Connect(onCastRequest)
	RunService.Heartbeat:Connect(onHeartbeat)
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
		lastManaPush[player] = nil
		preferredLoadout[player] = nil
		Modifiers.set(player, nil)
	end)
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Chill.Changed:Connect(function(model: Model)
		local player = Players:GetPlayerFromCharacter(model)
		if player then
			refreshWalkSpeed(player)
		end
	end)
end

-- Public API ----------------------------------------------------------------

function CombatService:ApplyDamage(character: Model, amount: number, source: DamageSource?): number
	return Damage.apply(character, amount, source or { Kind = "Script" })
end

function CombatService:Kill(character: Model, source: DamageSource?)
	Damage.kill(character, source)
end

function CombatService:HealOverTime(character: Model, total: number?, duration: number?)
	Damage.healOverTime(character, total, duration)
end

function CombatService:RestoreMana(player: Player, amount: number?)
	local state = states[player]
	if state then
		WizardState.restoreMana(state, amount or SpellsConfig.Mana.PotionRestore)
		pushMana(player, state)
	end
end

function CombatService:Ragdoll(character: Model, duration: number, velocity: Vector3?)
	if Ward.blocksKnockback(character) then
		return
	end
	Ragdoll.apply(character, duration, velocity)
end

function CombatService:IsRagdolled(character: Model): boolean
	return Ragdoll.isRagdolled(character)
end

function CombatService:SetLoadout(player: Player, loadout: { string })
	preferredLoadout[player] = table.clone(loadout)
	local state = states[player]
	if state then
		WizardState.setLoadout(state, loadout)
		pushLoadout(player, state)
	end
end

-- Gear bonuses (milestone 8: staff core and trinket). nil clears them. Max health
-- and walk speed go on the current character; mana, regen and cooldowns on the caster.
function CombatService:SetModifiers(player: Player, mods: Modifiers.Modifiers?)
	Modifiers.set(player, mods)
	local m = Modifiers.get(player)
	local state = states[player]
	if state then
		WizardState.setGear(state, m.MaxManaBonus, m.ManaRegenMult, m.CooldownMult)
		pushMana(player, state)
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		local maxHealth = SpellsConfig.Health.Max + m.MaxHealthBonus
		local wasFull = humanoid.Health >= humanoid.MaxHealth
		humanoid.MaxHealth = maxHealth
		humanoid.Health = if wasFull then maxHealth else math.min(humanoid.Health, maxHealth)
		refreshWalkSpeed(player)
	end
end

function CombatService:GetMana(player: Player): number?
	local state = states[player]
	return if state then state.Mana else nil
end

-- The spells in a wizard's 4 slots right now ("" = empty slot).
function CombatService:GetLoadout(player: Player): { string }
	local state = states[player]
	if state then
		return table.clone(state.Loadout)
	end
	local loadout: { string } = {}
	for slot = 1, SpellsConfig.SlotCount do
		loadout[slot] = SpellsConfig.DefaultLoadout[slot] or ""
	end
	return loadout
end

-- Milestone 7 hooks ----------------------------------------------------------

function CombatService:SetDownHandler(handler: Damage.DownHandler?)
	Damage.setDownHandler(handler)
end

function CombatService:SetPvPEnabled(enabled: boolean)
	Damage.setPvPEnabled(enabled)
end

function CombatService:IsPvPEnabled(): boolean
	return Damage.isPvPEnabled()
end

function CombatService:SetPageSource(source: PageSource?)
	pageSource = source
end

-- Downed: the body goes limp until StandUp (wards don't stop it).
function CombatService:KnockDown(character: Model)
	Ward.clear(character)
	Ragdoll.apply(character, 0, nil, true)
end

function CombatService:StandUp(character: Model)
	Ragdoll.release(character)
end

function CombatService:IsWizard(model: Model): boolean
	return Damage.isWizard(model)
end

function CombatService:SquadOf(model: Model): string?
	return Damage.squadOf(model)
end

function CombatService:IsFriendly(a: Model, b: Model): boolean
	return Damage.isFriendly(a, b)
end

return CombatService
