--!strict
--[[
	Resonance: turns a Resonance total into a tier (design doc: Resonance tiers).
	Pure and shared, so the server (aura, enemies), the client (HUD) and the
	tests all agree on the thresholds in Config/Relics.

		Resonance.tierFor(7)          -> TierDef (Glowing)
		Resonance.nextTier(7)         -> TierDef? (Blazing), nil at the top
]]

local RelicsConfig = require(script.Parent.Parent.Config.Relics)
local LootTypes = require(script.Parent.Parent.LootTypes)

type TierDef = LootTypes.TierDef

local Resonance = {}

function Resonance.tierFor(resonance: number, tiers: { TierDef }?): TierDef
	local list = tiers or RelicsConfig.Tiers
	local best = list[1]
	for _, tier in list do
		if resonance >= tier.MinResonance and tier.MinResonance >= best.MinResonance then
			best = tier
		end
	end
	return best
end

function Resonance.nextTier(resonance: number, tiers: { TierDef }?): TierDef?
	local list = tiers or RelicsConfig.Tiers
	local found: TierDef? = nil
	for _, tier in list do
		if tier.MinResonance > resonance and (found == nil or tier.MinResonance < found.MinResonance) then
			found = tier
		end
	end
	return found
end

return Resonance
