--!strict
-- Death, the downed state, bodies, page theft, spawn protection and the PvE
-- raid option (design doc: Death and risk, PvP and spellbook theft; milestone 7).
-- Values from the design doc are marked DOC; everything else is a GUESS to tune.

local Death = {}

-- DOC: "In a squad, reaching 0 HP knocks you down for 20 seconds instead of
-- killing you. A squadmate revives you by holding F for 4 seconds, and you
-- return with 30 HP. If the timer runs out, or no squadmate is alive, you die.
-- Solo players die at 0 HP."
Death.Downed = {
	Duration = 20, -- DOC: seconds before a downed wizard bleeds out
	ReviveHold = 4, -- DOC: seconds a squadmate holds F
	ReviveHealth = 30, -- DOC: HP you get back up with
	-- GUESS: a downed wizard has this much HP left; hits past it finish them off
	-- (one Fireball, or three Arcane Bolts).
	DownedHealth = 25,
	PromptDistance = 7, -- GUESS: studs; the revive prompt shows inside this range
	CheckInterval = 0.25, -- GUESS: seconds between bleed-out / squad checks
}

-- Bodies and the loot bag a dead wizard drops (DOC: "A killed wizard drops a bag
-- holding everything they lost. Anyone can open it and take items into their own bag.")
Death.Body = {
	PromptDistance = 8, -- GUESS: studs; open-bag and tear-page prompts
	DistanceSlack = 4, -- GUESS: extra studs the server forgives for latency
	ActionInterval = 0.15, -- GUESS: seconds between take requests per player (rate limit)
	BagOffset = Vector3.new(2.2, 0, 1.2), -- GUESS: where the satchel lands beside the body (right, up, back)
	-- GUESS: leaving mid-raid counts as death (DOC); leavers drop their bag where
	-- they stood, but there's no body to tear a page from.
	DropBagOnLeave = true,
}

-- DOC: "Hold F on a dead wizard's body for 3 seconds to tear out one of their 4
-- equipped spells, chosen at random. You get a Spell Page for that spell with 3
-- charges. Each body can be torn once."
Death.Tear = {
	Hold = 3, -- DOC: seconds
	-- Charges come from Config/Items.SpellPageCharges (DOC: 3).
}

-- Casting a Spell Page from the bag (DOC: "castable in-raid from the bag").
Death.Pages = {
	Slot = 5, -- GUESS: key 5 casts the readied page; keys 1-4 stay the equipped spells
	UsesMana = false, -- GUESS: the page's charges are the cost
	-- GUESS: a page has its own cooldown (the spell's usual one), separate from the
	-- same spell in your slots, so a stolen Fireball page is 3 extra Fireballs.
	OwnCooldown = true,
}

-- DOC: "15 seconds of invulnerability after entering, cancelled early if you cast."
Death.SpawnProtection = {
	Duration = 15, -- DOC
	ShowForceField = true, -- GUESS: the classic Roblox sparkle bubble while protected
}

-- DOC: "Soulbound slot (1 equipped item): Kept". The soulbound slot is chosen at the
-- Loadout Wardrobe (milestone 8); until then nothing is soulbound and everything
-- carried drops.
Death.SoulboundSlots = 1

-- Every ProximityPrompt hold is re-checked on the server: the hold must have
-- lasted at least its duration minus this much (latency).
Death.HoldSlack = 0.35 -- GUESS: seconds

return Death
