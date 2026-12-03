--!strict
-- Per-wizard stat modifiers from equipped gear (milestone 8: staff cores and
-- trinkets). TowerService sets them when a raid starts and clears them when the
-- run ends; Damage and CombatService read them. Defaults change nothing.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GearStats = require(ReplicatedStorage.Shared.Tower.GearStats)

export type Modifiers = GearStats.Modifiers

local Modifiers = {}

local byPlayer: { [Player]: Modifiers } = {}
local NONE = GearStats.none()

function Modifiers.get(player: Player): Modifiers
	return byPlayer[player] or NONE
end

function Modifiers.set(player: Player, mods: Modifiers?)
	byPlayer[player] = mods
end

-- Spell damage a player deals is multiplied by their staff core (DOC: +10% spell damage).
function Modifiers.spellDamage(player: Player?): number
	if not player then
		return 1
	end
	local mods = byPlayer[player]
	return if mods then mods.SpellDamage else 1
end

return Modifiers
