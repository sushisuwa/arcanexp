--!strict
--[[
	SpellPages: casting Spell Pages in a raid (design doc: "A spell with 3
	charges; castable in-raid from the bag").

	- Each wizard has one readied page: the one they last pressed Use on in the
	  bag, or else the first page in the bag. Key 5 casts it at the crosshair
	  (CombatService handles it like slot 5, with the page's own cooldown and no
	  mana). Each cast takes a charge; at 0 the page crumbles.
	- Replicated as player attributes PageSpell, PageCharges, PageUid (nil = none).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LootTypes = require(ReplicatedStorage.Shared.LootTypes)

local Services = script.Parent.Parent.Services
local LootService = require(Services.LootService)
local Notify = require(script.Parent.Notify)

type BagItem = LootTypes.BagItem
type BagSlots = LootTypes.BagSlots

local SpellPages = {}

local readied: { [Player]: number } = {}

local function findPage(slots: BagSlots, uid: number?): BagItem?
	for _, item in slots do
		if item and item.Kind == "SpellPage" and item.SpellId and (uid == nil or item.Uid == uid) then
			return item
		end
	end
	return nil
end

local function refresh(player: Player, slots: BagSlots)
	local page = findPage(slots, readied[player])
	if not page then
		page = findPage(slots, nil)
	end
	readied[player] = if page then page.Uid else nil
	player:SetAttribute("PageSpell", if page then page.SpellId else nil)
	player:SetAttribute("PageCharges", if page then page.Charges else nil)
	player:SetAttribute("PageUid", if page then page.Uid else nil)
end

-- Use on a page in the bag readies it for key 5. It stays in the bag.
local function onUsePage(player: Player, _character: Model, item: BagItem): "Consume" | "Keep" | "Reject"
	if not item.SpellId or (item.Charges or 0) <= 0 then
		return "Reject"
	end
	readied[player] = item.Uid
	refresh(player, LootService:GetBag(player))
	Notify.send(player, { Kind = "PageReady", SpellId = item.SpellId, Charges = item.Charges })
	return "Keep"
end

-- CombatService's page source (slot 5).
function SpellPages.get(player: Player): string?
	local page = findPage(LootService:GetBag(player), readied[player])
	return if page and (page.Charges or 0) > 0 then page.SpellId else nil
end

function SpellPages.spend(player: Player)
	local uid = readied[player]
	if not uid then
		return
	end
	local page = findPage(LootService:GetBag(player), uid)
	local left = LootService:UseCharge(player, uid)
	if left == 0 and page then
		Notify.send(player, { Kind = "PageSpent", SpellId = page.SpellId })
	end
end

function SpellPages.forget(player: Player)
	readied[player] = nil
end

function SpellPages.init()
	LootService:RegisterUseHandler("SpellPage", onUsePage)
	LootService.BagChanged:Connect(refresh)
end

return SpellPages
