--!strict
--[[
	ItemInfo: one place for an item's display name, colour and description, so the
	bag, loot bags, result cards, pickups and the Tower panels all agree.

		ItemInfo.name(item)        -> "Rare Relic", "Page: Fireball", "Rare Ember Core"
		ItemInfo.color(item)       -> Color3 (rarity colour for relics, the gem colour for gear)
		ItemInfo.rarityColor(item) -> Color3? (relics and gear)
		ItemInfo.describe(item)    -> one or two lines of detail
]]

local Shared = script.Parent.Parent
local ItemsConfig = require(Shared.Config.Items)
local RelicsConfig = require(Shared.Config.Relics)
local SpellsConfig = require(Shared.Config.Spells)
local LootTypes = require(Shared.LootTypes)
local GearStats = require(script.Parent.GearStats)

type BagItem = LootTypes.BagItem

local ItemInfo = {}

function ItemInfo.rarityColor(item: BagItem): Color3?
	if (item.Kind == "Relic" or item.Kind == "StaffCore" or item.Kind == "Trinket") and item.Rarity then
		local def = RelicsConfig.rarity(item.Rarity)
		return if def then def.Color else nil
	end
	return nil
end

function ItemInfo.name(item: BagItem): string
	if item.Kind == "Relic" then
		return `{item.Rarity or "Unknown"} Relic`
	elseif item.Kind == "SpellPage" then
		local spell = if item.SpellId then SpellsConfig.get(item.SpellId) else nil
		return `Page: {if spell then spell.DisplayName else "?"}`
	elseif item.Kind == "StaffCore" or item.Kind == "Trinket" then
		local gear = if item.ItemId then ItemsConfig.gear(item.ItemId) else nil
		local def = ItemsConfig.get(item.Kind)
		local name = if gear then gear.DisplayName elseif def then def.DisplayName else item.Kind
		return if item.Rarity then `{item.Rarity} {name}` else name
	end
	local def = ItemsConfig.get(item.Kind)
	return if def then def.DisplayName else item.Kind
end

function ItemInfo.color(item: BagItem): Color3
	if (item.Kind == "StaffCore" or item.Kind == "Trinket") and item.ItemId then
		local gear = ItemsConfig.gear(item.ItemId)
		if gear then
			return gear.Color
		end
	end
	local rarity = ItemInfo.rarityColor(item)
	if rarity then
		return rarity
	end
	local def = ItemsConfig.get(item.Kind)
	return if def then def.Color else Color3.new(1, 1, 1)
end

function ItemInfo.describe(item: BagItem): string
	local def = ItemsConfig.get(item.Kind)
	local text = if def then def.Description else ""
	if item.Kind == "StaffCore" or item.Kind == "Trinket" then
		local bonus = GearStats.bonusText(item)
		if bonus ~= "" then
			text = `{bonus}. {text}`
		end
	elseif item.Kind == "SpellPage" and item.Charges then
		text = `{item.Charges} charges. {text}`
	elseif item.Kind == "Relic" and item.Rarity then
		local rarity = RelicsConfig.rarity(item.Rarity)
		if rarity then
			text = `+{rarity.Resonance * item.Count} Resonance while carried. {text}`
		end
	end
	return text
end

return ItemInfo
