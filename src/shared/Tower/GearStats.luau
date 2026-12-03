--!strict
--[[
	GearStats: what an equipped staff core and trinket do (design doc: "Each staff
	core gives one bonus ... defined in Config/Items"; trinkets give "a small passive").
	Pure functions, unit-tested in tests/tower/GearStats.spec.

		GearStats.amount(item) -> number           -- the bonus after rarity scaling
		GearStats.bonusText(item) -> string        -- "+15% spell damage"
		GearStats.compute({ item }) -> Modifiers   -- everything a set of gear adds up to
]]

local Shared = script.Parent.Parent
local ItemsConfig = require(Shared.Config.Items)
local LootTypes = require(Shared.LootTypes)

type BagItem = LootTypes.BagItem

export type Modifiers = {
	SpellDamage: number, -- multiplier on spell damage dealt (1 = none)
	MaxManaBonus: number, -- added to max mana
	CooldownMult: number, -- multiplier on spell cooldowns (1 = none)
	ManaRegenMult: number, -- multiplier on mana regen
	MaxHealthBonus: number, -- added to max health
	WalkSpeedMult: number, -- multiplier on walk speed
}

local GearStats = {}

-- Stats shown as a percentage; the rest are flat numbers.
local PERCENT = { SpellDamage = true, Cooldown = true, ManaRegen = true, WalkSpeed = true }

function GearStats.none(): Modifiers
	return {
		SpellDamage = 1,
		MaxManaBonus = 0,
		CooldownMult = 1,
		ManaRegenMult = 1,
		MaxHealthBonus = 0,
		WalkSpeedMult = 1,
	}
end

function GearStats.amount(item: BagItem): number
	local def = if item.ItemId then ItemsConfig.gear(item.ItemId) else nil
	if not def then
		return 0
	end
	local scale = ItemsConfig.GearRarityScale[item.Rarity or "Uncommon"] or 1
	local value = def.Amount * scale
	if PERCENT[def.Stat] then
		return math.floor(value * 1000 + 0.5) / 1000 -- keep 0.15, not 0.15000000000000002
	end
	return math.floor(value + 0.5)
end

function GearStats.bonusText(item: BagItem): string
	local def = if item.ItemId then ItemsConfig.gear(item.ItemId) else nil
	if not def then
		return ""
	end
	local value = GearStats.amount(item)
	if def.Stat == "Cooldown" then
		return `-{math.floor(value * 100 + 0.5)}% cooldowns`
	elseif PERCENT[def.Stat] then
		return `+{math.floor(value * 100 + 0.5)}% {def.Blurb}`
	end
	return `+{value} {def.Blurb}`
end

-- Adds up a set of equipped gear. Bonuses of the same stat stack additively.
function GearStats.compute(items: { BagItem }): Modifiers
	local mods = GearStats.none()
	for _, item in items do
		local def = if item.ItemId then ItemsConfig.gear(item.ItemId) else nil
		if not def then
			continue
		end
		local value = GearStats.amount(item)
		if def.Stat == "SpellDamage" then
			mods.SpellDamage += value
		elseif def.Stat == "MaxMana" then
			mods.MaxManaBonus += value
		elseif def.Stat == "Cooldown" then
			mods.CooldownMult = math.max(0.5, mods.CooldownMult - value) -- GUESS floor: never below half
		elseif def.Stat == "ManaRegen" then
			mods.ManaRegenMult += value
		elseif def.Stat == "MaxHealth" then
			mods.MaxHealthBonus += value
		elseif def.Stat == "WalkSpeed" then
			mods.WalkSpeedMult += value
		end
	end
	return mods
end

return GearStats
