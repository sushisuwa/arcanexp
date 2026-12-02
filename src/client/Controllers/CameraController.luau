--!strict
-- Over-the-shoulder third-person camera (design doc + Jalen's answer: over the
-- shoulder, not top-down). The mouse is locked to the centre and steers yaw and
-- pitch; the character turns to face where the camera looks, so the crosshair
-- is always "forward". Spells aim at whatever is under the crosshair.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Controls = require(ReplicatedStorage.Shared.Config.Controls)

local player = Players.LocalPlayer
local settings = Controls.Camera

local CameraController = {
	Priority = 0,
}

local yaw = 0
local pitch = 0
local mouseFree = false
local lastCharacter: Model? = nil

local function getCharacterParts(): (Model?, BasePart?, Humanoid?)
	local character = player.Character
	if not character then
		return nil, nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return character,
		if root and root:IsA("BasePart") then root else nil,
		humanoid
end

local function onNewCharacter(root: BasePart)
	-- Start looking the way the character faces.
	local look = root.CFrame.LookVector
	yaw = math.atan2(-look.X, -look.Z)
	pitch = 0
end

local function update()
	local camera = workspace.CurrentCamera
	local character, root, humanoid = getCharacterParts()
	if not (camera and character and root and humanoid) then
		return
	end
	if character ~= lastCharacter then
		lastCharacter = character
		onNewCharacter(root)
	end

	camera.CameraType = Enum.CameraType.Scriptable
	camera.FieldOfView = settings.FieldOfView

	if mouseFree then
		UserInputService.MouseBehavior = Enum.MouseBehavior.Default
		UserInputService.MouseIconEnabled = true
	else
		UserInputService.MouseBehavior = Enum.MouseBehavior.LockCenter
		UserInputService.MouseIconEnabled = false
		local delta = UserInputService:GetMouseDelta()
		yaw -= delta.X * settings.MouseSensitivity
		pitch = math.clamp(pitch - delta.Y * settings.MouseSensitivity, settings.MinPitch, settings.MaxPitch)
	end

	local rotation = CFrame.Angles(0, yaw, 0) * CFrame.Angles(pitch, 0, 0)
	local focus = root.Position + Vector3.new(0, settings.FocusHeight, 0)
	local desired = (CFrame.new(focus) * rotation * CFrame.new(settings.ShoulderOffset + Vector3.new(0, 0, settings.Distance))).Position

	-- Keep the camera out of walls: pull it in along the line from the focus.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local offset = desired - focus
	local hit = workspace:Spherecast(focus, 0.4, offset, params)
	local position = desired
	if hit then
		position = focus + offset.Unit * math.max(0.5, hit.Distance - settings.CollisionPadding)
	end
	camera.CFrame = CFrame.new(position) * rotation

	-- Face the camera's heading while alive and on your feet.
	local alive = humanoid.Health > 0
	local ragdolled = character:GetAttribute("Ragdolled") == true
	humanoid.AutoRotate = not alive or ragdolled
	if alive and not ragdolled then
		root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, yaw, 0)
	end
end

-- The point under the crosshair, ignoring your own body and anything between
-- the camera and your character (so a wall behind you can't eat the shot).
function CameraController:GetAimPoint(): Vector3
	local camera = workspace.CurrentCamera
	local viewport = camera.ViewportSize
	local ray = camera:ViewportPointToRay(viewport.X / 2, viewport.Y / 2)
	local character, root = getCharacterParts()

	local skip = 0
	if root then
		skip = math.max(0, (root.Position - ray.Origin):Dot(ray.Direction))
	end
	local origin = ray.Origin + ray.Direction * skip

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if character then { character } else {}
	local result = workspace:Raycast(origin, ray.Direction * settings.AimRayLength, params)
	return if result then result.Position else origin + ray.Direction * settings.AimRayLength
end

-- Frees the mouse for menus (bag, tower UI) and locks it again for aiming.
function CameraController:SetMouseFree(free: boolean)
	mouseFree = free
end

-- Points the camera (and so the crosshair) at a heading. Used by playtest
-- scripts and, later, by cutscenes/spawn facing.
function CameraController:SetYawPitch(newYaw: number, newPitch: number)
	yaw = newYaw
	pitch = math.clamp(newPitch, settings.MinPitch, settings.MaxPitch)
end

function CameraController:Start()
	RunService:BindToRenderStep("ArcaneOverShoulderCamera", Enum.RenderPriority.Camera.Value + 1, update)
end

return CameraController
