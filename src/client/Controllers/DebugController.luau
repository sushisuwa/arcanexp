--!strict
-- Studio-only playtest hooks. Does nothing in a live game.
--
-- Studio's command bar and test tools run in a separate script context, so they
-- can't call controller methods directly. This exposes a BindableFunction they
-- can invoke instead:
--   PlayerScripts.ArcaneDebug:Invoke("aimAt", Vector3)  -- put the crosshair on a point
--   PlayerScripts.ArcaneDebug:Invoke("cast", slot)      -- same as pressing 1-4
--   PlayerScripts.ArcaneDebug:Invoke("aimPoint")        -- what the crosshair is on

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Controls = require(ReplicatedStorage.Shared.Config.Controls)
local CameraController = require(script.Parent.CameraController)
local SpellController = require(script.Parent.SpellController)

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
	bridge.OnInvoke = function(command: string, arg: any): any
		if command == "aimAt" and typeof(arg) == "Vector3" then
			aimAt(arg)
			return true
		elseif command == "cast" and type(arg) == "number" then
			SpellController:TryCast(arg)
			return true
		elseif command == "aimPoint" then
			return CameraController:GetAimPoint()
		end
		return false
	end
	bridge.Parent = Players.LocalPlayer:WaitForChild("PlayerScripts")
end

return DebugController
