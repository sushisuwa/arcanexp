--!strict
-- Studio-only playtest hooks. Does nothing in a live game.
--
-- Studio's command bar and test tools run in a separate script context, so they
-- can't call controller methods directly. This exposes a BindableFunction they
-- can invoke instead:
--   PlayerScripts.ArcaneDebug:Invoke("aimAt", Vector3)  -- put the crosshair on a point
--   PlayerScripts.ArcaneDebug:Invoke("cast", slot)      -- same as pressing 1-4
--   PlayerScripts.ArcaneDebug:Invoke("aimPoint")        -- what the crosshair is on
--   PlayerScripts.ArcaneDebug:Invoke("toggleBag")       -- same as pressing Tab
--   PlayerScripts.ArcaneDebug:Invoke("bagAction", "Use"|"Drop", slot)
--   PlayerScripts.ArcaneDebug:Invoke("bag")             -- { Resonance, Tier, Open, Slots } as this client sees it
--   PlayerScripts.ArcaneDebug:Invoke("aura", model)     -- { Enabled, DepthMode } of that model's Highlight here
--   PlayerScripts.ArcaneDebug:Invoke("holdPrompt", prompt, seconds?)  -- hold F on a ProximityPrompt
--   PlayerScripts.ArcaneDebug:Invoke("bodyAction", "Take"|"TakeAll"|"Close", index?)  -- the open loot bag
--   PlayerScripts.ArcaneDebug:Invoke("bodyLoot")        -- { BodyId, Items } of the open loot bag
--   PlayerScripts.ArcaneDebug:Invoke("towerView")       -- the Tower view (stash, loadout, Aether) as this client sees it
--   PlayerScripts.ArcaneDebug:Invoke("towerOpen", "Stash" | "Wardrobe" | "Altar" | "Desk" | nil)  -- open/close a panel
--   PlayerScripts.ArcaneDebug:Invoke("towerSelect", stashId)  -- select an item in the open panel

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Controls = require(ReplicatedStorage.Shared.Config.Controls)
local CameraController = require(script.Parent.CameraController)
local SpellController = require(script.Parent.SpellController)
local BagController = require(script.Parent.BagController)
local AuraController = require(script.Parent.AuraController)
local BodyLootController = require(script.Parent.BodyLootController)
local TowerUIController = require(script.Parent.TowerUIController)

local DebugController = {
	Priority = 100,
}

local function headingTo(from: Vector3, to: Vector3): (number, number)
	local d = to - from
	local flat = math.sqrt(d.X * d.X + d.Z * d.Z)
	return math.atan2(-d.X, -d.Z), math.atan2(d.Y, flat)
end

-- Solves for the yaw/pitch whose crosshair ray passes through `target`,
-- accounting for the shoulder offset (a few fixed-point iterations converge).
local function aimAt(target: Vector3)
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not (root and root:IsA("BasePart")) then
		return
	end
	local settings = Controls.Camera
	local focus = root.Position + Vector3.new(0, settings.FocusHeight, 0)
	local yaw, pitch = headingTo(focus, target)
	for _ = 1, 8 do
		local rotation = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
		local cameraPosition = (CFrame.new(focus) * rotation * CFrame.new(settings.ShoulderOffset + Vector3.new(0, 0, settings.Distance))).Position
		yaw, pitch = headingTo(cameraPosition, target)
	end
	CameraController:SetYawPitch(yaw, pitch)
end

function DebugController:Start()
	if not RunService:IsStudio() then
		return
	end
	local bridge = Instance.new("BindableFunction")
	bridge.Name = "ArcaneDebug"
	bridge.OnInvoke = function(command: string, arg: any, arg2: any): any
		if command == "toggleBag" then
			BagController:SetOpen(not BagController:IsOpen())
			return BagController:IsOpen()
		elseif command == "bagAction" and type(arg) == "string" then
			BagController:Request(arg :: any, if type(arg2) == "number" then arg2 else nil)
			return true
		elseif command == "bag" then
			local resonance, tier = BagController:GetResonance()
			return { Resonance = resonance, Tier = tier, Open = BagController:IsOpen(), Slots = BagController:GetSlots() }
		elseif command == "aura" and typeof(arg) == "Instance" and arg:IsA("Model") then
			local enabled, depth = AuraController:GetState(arg)
			return { Enabled = enabled, DepthMode = depth }
		elseif command == "aimAt" and typeof(arg) == "Vector3" then
			aimAt(arg)
			return true
		elseif command == "cast" and type(arg) == "number" then
			SpellController:TryCast(arg)
			return true
		elseif command == "aimPoint" then
			return CameraController:GetAimPoint()
		elseif command == "holdPrompt" and typeof(arg) == "Instance" and arg:IsA("ProximityPrompt") then
			-- Same as holding the prompt's key for `seconds` (default: its hold time + a little).
			local prompt = arg
			local seconds = if type(arg2) == "number" then arg2 else prompt.HoldDuration + 0.3
			prompt:InputHoldBegin()
			task.wait(seconds)
			prompt:InputHoldEnd()
			return true
		elseif command == "bodyAction" and type(arg) == "string" then
			BodyLootController:Request(arg :: any, if type(arg2) == "number" then arg2 else nil)
			return true
		elseif command == "bodyLoot" then
			local id, items = BodyLootController:GetOpen()
			return { BodyId = id, Items = items }
		elseif command == "towerView" then
			return TowerUIController:GetView()
		elseif command == "towerOpen" then
			TowerUIController:Open(if type(arg) == "string" then arg :: any else nil)
			return true
		elseif command == "towerSelect" then
			TowerUIController:Select(if type(arg) == "number" then arg else nil)
			return true
		end
		return false
	end
	bridge.Parent = Players.LocalPlayer:WaitForChild("PlayerScripts")
end

return DebugController
