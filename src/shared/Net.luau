--!strict
-- The one place every RemoteEvent is defined (design doc: Technical architecture).
-- The server creates them under this module at startup; clients wait for them.
--
-- To add a remote: append its name to REMOTE_EVENTS (re-read this file first,
-- other threads edit it too), then call Net.event("Name") where you need it.
-- Every server handler must validate its arguments: clients can send anything.

local RunService = game:GetService("RunService")

local REMOTE_EVENTS: { string } = {
	-- Spellcasting (CombatService / SpellController)
	"CastSpell", -- C->S (slot: number, aimPoint: Vector3, castId: number)
	"CastResult", -- S->C caster only (Types.CastResultPayload)
	"ProjectileSpawned", -- S->all (Types.ProjectileSpawnedPayload)
	"ProjectileEnded", -- S->all (Types.ProjectileEndedPayload)
	"SpellEffect", -- S->all (Types.SpellEffectPayload): blink, ward, explosions

	-- Loot and Resonance (LootService / BagController)
	"BagChanged", -- S->owner (LootTypes.BagChangedPayload)
	"BagAction", -- C->S (action: "Use" | "Drop" | "Sync", slot: number?)

	-- Extraction and the round loop (ExtractionService, MatchService / ExtractionController, MatchController)
	"ChannelEvent", -- S->owner (MatchTypes.ChannelEventPayload)
	"RaidResult", -- S->owner (MatchTypes.RaidResultPayload): your run just ended
	"RoundResults", -- S->all (MatchTypes.RoundResultsPayload): everyone's runs, at round end

	-- Death, PvP and page theft (DeathService / DeathController, BodyLootController)
	"BodyLoot", -- S->viewer (DeathTypes.BodyLootPayload): a dead wizard's loot bag
	"BodyAction", -- C->S (action: "Take" | "TakeAll" | "Close", bodyId: number, index: number?)
	"DeathNotice", -- S->owner (DeathTypes.DeathNoticePayload): downs, revives, torn pages

	-- Persistence and the Tower (TowerService / TowerUIController)
	"TowerState", -- S->owner (TowerTypes.TowerStatePayload): stash, loadout, Aether; opens a station panel
	"TowerAction", -- C->S (action: TowerTypes.TowerActionKind, a: any?, b: any?)
}

local FOLDER_NAME = "Remotes"
local WAIT_TIMEOUT = 30

local Net = {}

local folder: Folder

if RunService:IsServer() then
	local existing = script:FindFirstChild(FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = FOLDER_NAME
		folder.Parent = script
	end
	for _, name in REMOTE_EVENTS do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
else
	local found = script:WaitForChild(FOLDER_NAME, WAIT_TIMEOUT)
	assert(found and found:IsA("Folder"), "[Net] Remotes folder never appeared; is the server running?")
	folder = found
end

function Net.event(name: string): RemoteEvent
	assert(table.find(REMOTE_EVENTS, name), `[Net] unknown remote "{name}"; add it to REMOTE_EVENTS`)
	local remote = if RunService:IsServer() then folder:FindFirstChild(name) else folder:WaitForChild(name, WAIT_TIMEOUT)
	assert(remote and remote:IsA("RemoteEvent"), `[Net] remote "{name}" missing`)
	return remote
end

return Net
