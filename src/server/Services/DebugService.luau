--!strict
-- Studio-only playtest hooks. Does nothing in a live game.
--
-- Studio's command bar runs in a separate script context with its own copies
-- of modules, so it can't reach CombatService's live state directly. This
-- exposes a BindableFunction it can invoke instead:
--   ServerScriptService.ArcaneServerDebug:Invoke("damage", character, amount)
--   ServerScriptService.ArcaneServerDebug:Invoke("npcCast", npcModel, spellId, aimPoint)
--     (fires a projectile spell from an NPC, e.g. a dummy fireballing the player)

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Types = require(ReplicatedStorage.Shared.Types)
local Projectiles = require(script.Parent.Parent.Combat.Projectiles)
local CombatService = require(script.Parent.CombatService)

local DebugService = {
	Priority = 100,
}

function DebugService:Start()
	if not RunService:IsStudio() then
		return
	end
	local bridge = Instance.new("BindableFunction")
	bridge.Name = "ArcaneServerDebug"
	bridge.OnInvoke = function(command: string, a: any, b: any, c: any): any
		if command == "damage" and typeof(a) == "Instance" and a:IsA("Model") and type(b) == "number" then
			return CombatService:ApplyDamage(a, b, { Kind = "Script" })
		elseif command == "npcCast" and typeof(a) == "Instance" and a:IsA("Model") and type(b) == "string" and typeof(c) == "Vector3" then
			local spell = SpellsConfig.get(b)
			local root = a:FindFirstChild("HumanoidRootPart")
			if not (spell and spell.Projectile and root and root:IsA("BasePart")) then
				return false
			end
			local origin = SpellMath.castOrigin(root.CFrame, SpellsConfig.Casting.CastOffset)
			local direction = SpellMath.aimDirection(origin, c, (c - root.Position))
			local source: Types.DamageSource = { AttackerCharacter = a, SpellId = spell.Id, Kind = "Enemy" }
			Projectiles.spawn(spell, source, origin, direction, 0)
			return true
		end
		return false
	end
	bridge.Parent = ServerScriptService
end

return DebugService
