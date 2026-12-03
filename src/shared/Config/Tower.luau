--!strict
-- Persistence and the Tower stations (design doc: Tower hub and progression,
-- Death and risk, Technical architecture; milestone 8).
-- Values from the design doc are marked DOC; everything else is a GUESS to tune.

local Tower = {}

-- Saved data (DOC: ProfileStore session-locks each profile; save on extraction,
-- on Tower transactions and on leave).
Tower.Data = {
	StoreName = "ArcaneXP_PlayerData_v1", -- the DataStore ProfileStore uses
	KeyPrefix = "Player_", -- key = KeyPrefix .. UserId
	Version = 1, -- bump and migrate in PlayerData when the shape changes
	-- GUESS: Studio without the ProfileStore package (no `wally install`) keeps
	-- data in server memory so playtests still work; live servers warn loudly.
	MemoryFallbackInStudio = true,
}

Tower.StashSlots = 40 -- DOC: 40-slot permanent storage
-- GUESS: extracting never destroys loot. Items that land past 40 stay, and the stash
-- shows as over capacity until you identify, equip or discard your way back under.
Tower.AllowOverflowOnExtract = true

-- DOC: "Every new wizard knows all four." Jalen (2026-12-03): Frost Lance comes next,
-- learnable only at the Research Desk.
Tower.StarterSpells = { "ArcaneBolt", "Fireball", "Blink", "Ward" } :: { string }

-- DOC: Identify Altar costs Aether by rarity (5 / 15 / 40 / 100). The numbers live in
-- Config/Relics.IdentifyCost next to the identity rolls.

-- DOC: "Learn a spell permanently from a Spell Page plus Aether, or from research materials."
Tower.Research = {
	PageAetherCost = 60, -- GUESS: Aether to study a Spell Page (the page is used up)
	NotesCost = 8, -- GUESS: Research Notes to learn a spell without a page
}

-- DOC: Loadout Wardrobe: "take potions from the stash". GUESS: Spell Pages and Rift
-- Scrolls can go back in too, up to PackSlots stacks; they enter the raid in your bag.
Tower.Pack = {
	Slots = 4, -- GUESS
	Kinds = { "ManaPotion", "HealingDraught", "SpellPage", "RiftScroll" } :: { string },
}

-- DOC: "The Apprentice Kit (plain staff, no core, 1 Mana Potion) is always free to take
-- into a raid." GUESS: you get it when you'd otherwise go in with nothing (no core,
-- no trinket, empty pack), so it can't be farmed alongside a full loadout.
Tower.ApprenticeKit = {
	{ Kind = "ManaPotion", Count = 1 },
} :: { { Kind: string, Count: number } }

-- GUESS: extracted Aether Shards turn into the Aether balance (1 shard = 1 Aether)
-- instead of taking stash slots.
Tower.ShardValue = 1

-- Interaction rules.
Tower.Interact = {
	PromptDistance = 9, -- GUESS: studs; each station's F prompt
	ActionDistance = 16, -- GUESS: a panel's buttons work while you stay this close
	MinInterval = 0.15, -- GUESS: seconds between Tower actions per player (rate limit)
}

-- Station placement in the Tower hall (offsets from Config/Match.Lobby.Origin, on the floor).
-- The hall: spawn pad at +Z, Raid Portal at -Z, mode lectern beside the portal.
Tower.Stations = {
	Stash = { Offset = { -27, 0, 15 }, Title = "Stash Chest" },
	Wardrobe = { Offset = { 27, 0, 15 }, Title = "Loadout Wardrobe" },
	Altar = { Offset = { 28, 0, -12 }, Title = "Identify Altar" },
	Desk = { Offset = { -28, 0, -12 }, Title = "Research Desk" },
} :: { [string]: { Offset: { number }, Title: string } }

return Tower
