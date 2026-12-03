--!strict
-- Per-wizard casting state: mana, cooldowns, loadout and the cast rate limiter.
-- Pure functions that take `now` explicitly, so they're unit-testable without
-- running the game (tests/combat/WizardState.spec.luau).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)

type SpellDef = Types.SpellDef
type CastRejectReason = Types.CastRejectReason

export type WizardState = {
	Mana: number,
	MaxMana: number,
	LastCastAt: number, -- -inf until the first cast, so regen runs from spawn
	Cooldowns: { [string]: number }, -- spellId -> time it's ready again
	Loadout: { string }, -- slot index -> spellId ("" = empty slot)
	Tokens: number, -- rate-limit bucket
	TokensUpdatedAt: number,
	-- Gear (milestone 8): multipliers from a staff core / trinket. 1 = none.
	RegenMult: number,
	CooldownMult: number,
}

local WizardState = {}

function WizardState.new(now: number, loadout: { string }?): WizardState
	local slots: { string } = {}
	local source = loadout or SpellsConfig.DefaultLoadout
	for i = 1, SpellsConfig.SlotCount do
		slots[i] = source[i] or ""
	end
	return {
		Mana = SpellsConfig.Mana.Max,
		MaxMana = SpellsConfig.Mana.Max,
		LastCastAt = -math.huge,
		Cooldowns = {},
		Loadout = slots,
		Tokens = SpellsConfig.Casting.RequestBurst,
		TokensUpdatedAt = now,
		RegenMult = 1,
		CooldownMult = 1,
	}
end

-- Regenerates mana. Regen only counts time that falls after the post-cast delay,
-- so a long frame that straddles the delay boundary doesn't over-regen.
function WizardState.tick(state: WizardState, now: number, dt: number)
	if state.Mana >= state.MaxMana then
		return
	end
	local regenStart = state.LastCastAt + SpellsConfig.Mana.RegenDelay
	if now <= regenStart then
		return
	end
	local regenTime = math.min(dt, now - regenStart)
	state.Mana = math.min(state.MaxMana, state.Mana + SpellsConfig.Mana.RegenPerSecond * state.RegenMult * regenTime)
end

-- Token bucket: refills MaxRequestsPerSecond tokens per second up to RequestBurst.
-- Returns false when the player is sending cast requests too fast.
function WizardState.takeRequestToken(state: WizardState, now: number): boolean
	local casting = SpellsConfig.Casting
	local elapsed = math.max(0, now - state.TokensUpdatedAt)
	state.Tokens = math.min(casting.RequestBurst, state.Tokens + elapsed * casting.MaxRequestsPerSecond)
	state.TokensUpdatedAt = now
	if state.Tokens < 1 then
		return false
	end
	state.Tokens -= 1
	return true
end

function WizardState.spellInSlot(state: WizardState, slot: number): SpellDef?
	local spellId = state.Loadout[slot]
	if spellId == nil or spellId == "" then
		return nil
	end
	return SpellsConfig.get(spellId)
end

-- Mana and cooldown checks only. Alive/ragdoll checks need the character and
-- live in CombatService.
function WizardState.canCast(state: WizardState, def: SpellDef, now: number): (boolean, CastRejectReason?)
	local readyAt = state.Cooldowns[def.Id]
	if readyAt and now < readyAt - SpellsConfig.Casting.CooldownGrace then
		return false, "Cooldown"
	end
	if state.Mana < def.ManaCost then
		return false, "NoMana"
	end
	return true, nil
end

function WizardState.commitCast(state: WizardState, def: SpellDef, now: number)
	state.Mana -= def.ManaCost
	state.LastCastAt = now
	state.Cooldowns[def.Id] = now + def.Cooldown * state.CooldownMult
end

-- Spell Pages (milestone 7) keep their own cooldown key, so a page and the same
-- spell in a slot don't block each other (Config/Death.Pages.OwnCooldown).
function WizardState.pageCooldownKey(spellId: string): string
	return `Page_{spellId}`
end

-- A page cast: no mana (its charges are the cost), only its cooldown.
function WizardState.canCastPage(state: WizardState, def: SpellDef, now: number, key: string): (boolean, CastRejectReason?)
	local readyAt = state.Cooldowns[key]
	if readyAt and now < readyAt - SpellsConfig.Casting.CooldownGrace then
		return false, "Cooldown"
	end
	return true, nil
end

function WizardState.commitPageCast(state: WizardState, def: SpellDef, now: number, key: string)
	state.Cooldowns[key] = now + def.Cooldown
end

function WizardState.restoreMana(state: WizardState, amount: number)
	state.Mana = math.clamp(state.Mana + amount, 0, state.MaxMana)
end

-- Gear bonuses (milestone 8). Mana above the new max is trimmed.
function WizardState.setGear(state: WizardState, maxManaBonus: number, regenMult: number, cooldownMult: number)
	state.MaxMana = SpellsConfig.Mana.Max + maxManaBonus
	state.Mana = math.min(state.Mana, state.MaxMana)
	state.RegenMult = regenMult
	state.CooldownMult = cooldownMult
end

function WizardState.setLoadout(state: WizardState, loadout: { string })
	for i = 1, SpellsConfig.SlotCount do
		local spellId = loadout[i]
		state.Loadout[i] = if spellId and SpellsConfig.get(spellId) then spellId else ""
	end
end

return WizardState
