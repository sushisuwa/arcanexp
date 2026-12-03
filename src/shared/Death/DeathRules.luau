--!strict
--[[
	DeathRules: the death, downed and page-theft rules as pure functions (no
	Instances, no remotes), so they're unit-testable (tests/death/DeathRules.spec).
	DeathService feeds them the live state.

		DeathRules.livingSquadmates(me, wizards) -> number
		DeathRules.lethalOutcome(alreadyDowned, livingMates) -> "Down" | "Die"
		DeathRules.downedOutcome(now, endsAt, livingMates) -> "Stay" | "BleedOut" | "Alone"
		DeathRules.holdLongEnough(beganAt, now, required, slack) -> boolean
		DeathRules.splitOnDeath(items, soulboundUid?) -> (kept, dropped)
		DeathRules.pickTornSpell(loadout, roll) -> spellId?
		DeathRules.spendCharge(charges) -> (left, used up)
		DeathRules.canHurt(pvpEnabled, attackerIsWizard, victimIsWizard) -> boolean
		DeathRules.protectionLeft(endsAt, now) -> seconds
]]

local LootTypes = require(script.Parent.Parent.LootTypes)
local DeathTypes = require(script.Parent.Parent.DeathTypes)

type BagItem = LootTypes.BagItem
type WizardInfo = DeathTypes.WizardInfo

local DeathRules = {}

-- Squadmates of `me` who could still revive them: alive, standing, still in the raid.
function DeathRules.livingSquadmates(me: WizardInfo, wizards: { WizardInfo }): number
	if me.Squad == nil then
		return 0
	end
	local count = 0
	for _, other in wizards do
		if other.Id ~= me.Id and other.Squad == me.Squad and other.Alive and not other.Downed and other.Active then
			count += 1
		end
	end
	return count
end

-- DOC: in a squad, 0 HP downs you; solo players die. A downed wizard who takes
-- another lethal hit dies (no second down).
function DeathRules.lethalOutcome(alreadyDowned: boolean, livingMates: number): "Down" | "Die"
	if alreadyDowned or livingMates <= 0 then
		return "Die"
	end
	return "Down"
end

-- DOC: "If the timer runs out, or no squadmate is alive, you die."
function DeathRules.downedOutcome(now: number, endsAt: number, livingMates: number): "Stay" | "BleedOut" | "Alone"
	if now >= endsAt then
		return "BleedOut"
	end
	if livingMates <= 0 then
		return "Alone"
	end
	return "Stay"
end

-- The server re-checks every hold-F prompt: the hold has to have started and
-- lasted its full duration (less a little latency slack).
function DeathRules.holdLongEnough(beganAt: number?, now: number, required: number, slack: number): boolean
	if beganAt == nil then
		return required <= 0
	end
	return now - beganAt >= required - slack
end

-- DOC Death and risk: everything carried drops, except the one soulbound item.
-- Returns copies of the lists; the input isn't changed.
function DeathRules.splitOnDeath(items: { BagItem }, soulboundUid: number?): ({ BagItem }, { BagItem })
	local kept: { BagItem } = {}
	local dropped: { BagItem } = {}
	local keptOne = false
	for _, item in items do
		if soulboundUid ~= nil and item.Uid == soulboundUid and not keptOne then
			keptOne = true
			table.insert(kept, item)
		else
			table.insert(dropped, item)
		end
	end
	return kept, dropped
end

-- DOC: tear out one of the dead wizard's equipped spells, chosen at random.
-- `roll(n)` returns a whole number from 1 to n (Random:NextInteger(1, n)).
function DeathRules.pickTornSpell(loadout: { string }, roll: (number) -> number): string?
	local spells: { string } = {}
	for _, spellId in loadout do
		if spellId ~= "" and not table.find(spells, spellId) then
			table.insert(spells, spellId)
		end
	end
	if #spells == 0 then
		return nil
	end
	local index = math.clamp(roll(#spells), 1, #spells)
	return spells[index]
end

-- One page cast. Returns the charges left and whether the page is used up.
function DeathRules.spendCharge(charges: number?): (number, boolean)
	local left = math.max(0, (charges or 0) - 1)
	return left, left <= 0
end

-- PvE raids: wizards can't hurt wizards (enemies, the ruin and the collapse still can).
function DeathRules.canHurt(pvpEnabled: boolean, attackerIsWizard: boolean, victimIsWizard: boolean): boolean
	if pvpEnabled then
		return true
	end
	return not (attackerIsWizard and victimIsWizard)
end

function DeathRules.protectionLeft(endsAt: number?, now: number): number
	if endsAt == nil then
		return 0
	end
	return math.max(0, endsAt - now)
end

return DeathRules
