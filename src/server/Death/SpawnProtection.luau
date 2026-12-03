--!strict
-- Spawn protection (design doc: "15 seconds of invulnerability after entering,
-- cancelled early if you cast"). Damage.canDamage refuses every hit on a
-- character with the "SpawnProtected" attribute; the collapse still kills.
--
-- Replicated: character attribute SpawnProtected, player attribute
-- SpawnProtectedUntil (server time) for the HUD countdown.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local Notify = require(script.Parent.Notify)

local SpawnProtection = {}

local tokens: { [Player]: number } = {}

function SpawnProtection.stop(player: Player, reason: "Cast" | "Expired" | "Cleared")
	if tokens[player] == nil then
		return
	end
	tokens[player] = nil
	player:SetAttribute("SpawnProtectedUntil", nil)
	local character = player.Character
	if character then
		character:SetAttribute("SpawnProtected", nil)
		local field = character:FindFirstChild("SpawnProtectionField")
		if field then
			field:Destroy()
		end
	end
	if reason ~= "Cleared" then
		Notify.send(player, { Kind = "ProtectionEnded", Name = reason })
	end
end

function SpawnProtection.start(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local token = (tokens[player] or 0) + 1
	tokens[player] = token
	local duration = DeathConfig.SpawnProtection.Duration
	character:SetAttribute("SpawnProtected", true)
	player:SetAttribute("SpawnProtectedUntil", Workspace:GetServerTimeNow() + duration)
	if DeathConfig.SpawnProtection.ShowForceField and not character:FindFirstChild("SpawnProtectionField") then
		-- Only the look: ArcaneXP damage ignores ForceFields (the attribute is what protects).
		local field = Instance.new("ForceField")
		field.Name = "SpawnProtectionField"
		field.Visible = true
		field.Parent = character
	end
	print(`[DeathService] {player.Name} is spawn-protected for {duration} s`)
	task.delay(duration, function()
		if tokens[player] == token then
			SpawnProtection.stop(player, "Expired")
		end
	end)
end

function SpawnProtection.isProtected(player: Player): boolean
	return tokens[player] ~= nil
end

function SpawnProtection.forget(player: Player)
	tokens[player] = nil
end

return SpawnProtection
