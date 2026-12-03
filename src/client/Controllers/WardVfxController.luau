--!strict
--[[
	WardVfxController: dresses up the Ward bubble on every character, locally.

	The server makes a plain ForceField sphere named "WardBubble" (Combat/Ward).
	Here each client adds sparkles that crawl over its surface, a glowing rune
	ring at the wearer's feet, a ripple whenever it soaks up a hit (WardHP drops)
	and a shatter when it breaks early. Cosmetic only.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local Visuals = require(ReplicatedStorage.Shared.Config.Visuals)
local Particles = require(script.Parent.Parent.Vfx.Particles)
local Vfx = require(script.Parent.Parent.Vfx.Vfx)

local WHITE = Color3.new(1, 1, 1)

local WardVfxController = {
	Priority = 30,
}

local function wardColor(): Color3
	local ward = SpellsConfig.get("Ward")
	return if ward then ward.Vfx.Color else Color3.fromRGB(120, 200, 255)
end

local function attachPart(part: BasePart, to: BasePart, offset: CFrame)
	part.Anchored = false
	part.Massless = true
	part.CFrame = to.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = to
	weld.Part1 = part
	weld.C0 = offset
	weld.Parent = part
	part.Parent = to
end

local function decorate(character: Model, bubble: BasePart)
	local color = wardColor()
	local radius = bubble.Size.X / 2

	Particles.emitter(bubble, {
		Texture = Visuals.Textures.Spark,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(0.3, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.6, 1.1),
		Speed = NumberRange.new(0.2, 0.6),
		Rate = 18,
		LightEmission = 1,
		Shape = Enum.ParticleEmitterShape.Sphere,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface,
		LockedToPart = true,
	})

	-- Rune ring at the feet: a glowing ring with a dark centre, plus a light.
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	local drop = if humanoid and root and root:IsA("BasePart") then humanoid.HipHeight + root.Size.Y / 2 else 3
	local flat = CFrame.new(0, -drop + 0.08, 0) * CFrame.Angles(0, 0, math.rad(90))
	local ring = Particles.part(Enum.PartType.Cylinder, Vector3.new(0.06, radius * 2, radius * 2), CFrame.identity, color, nil, workspace)
	ring.Name = "WardRing"
	ring.Transparency = 0.35
	attachPart(ring, bubble, flat)
	local inner = Particles.part(
		Enum.PartType.Cylinder,
		Vector3.new(0.08, radius * 1.7, radius * 1.7),
		CFrame.identity,
		Color3.fromRGB(16, 22, 34),
		Enum.Material.SmoothPlastic,
		workspace
	)
	inner.Name = "WardRingInner"
	inner.Transparency = 0.4
	attachPart(inner, bubble, flat * CFrame.new(0.01, 0, 0))
	for i = 0, 3 do
		local glyph = Particles.part(Enum.PartType.Block, Vector3.new(0.6, 0.1, 0.6), CFrame.identity, color:Lerp(WHITE, 0.3), nil, workspace)
		glyph.Name = "WardGlyph"
		local angle = math.rad(90 * i + 45)
		attachPart(
			glyph,
			bubble,
			CFrame.new(0, -drop + 0.1, 0)
				* CFrame.Angles(0, angle, 0)
				* CFrame.new(radius * 0.92, 0, 0)
				* CFrame.Angles(0, math.rad(45), 0)
		)
	end
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = radius * 4
	light.Brightness = 1.2
	light.Parent = bubble

	-- Ripple when it soaks damage; shatter if it breaks before its time is up.
	-- Remember the expiry time: the server may clear the attributes before the
	-- bubble's removal reaches us.
	local expiresAt = character:GetAttribute("WardExpiresAt")
	local expiryConnection = character:GetAttributeChangedSignal("WardExpiresAt"):Connect(function()
		local value = character:GetAttribute("WardExpiresAt")
		if type(value) == "number" then
			expiresAt = value
		end
	end)
	local lastHp = character:GetAttribute("WardHP")
	local hpConnection = character:GetAttributeChangedSignal("WardHP"):Connect(function()
		local hp = character:GetAttribute("WardHP")
		if type(hp) == "number" and type(lastHp) == "number" and hp < lastHp and bubble.Parent then
			local ripple = Particles.part(Enum.PartType.Ball, bubble.Size * 1.02, bubble.CFrame, color:Lerp(WHITE, 0.4), nil, workspace)
			ripple.Transparency = 0.4
			Particles.fadeOut(ripple, 0.3, { Size = bubble.Size * 1.2, Transparency = 1 })
		end
		if hp ~= nil then
			lastHp = hp
		end
	end)
	bubble.AncestryChanged:Connect(function(_, parent)
		if parent then
			return
		end
		hpConnection:Disconnect()
		expiryConnection:Disconnect()
		local early = type(expiresAt) == "number" and workspace:GetServerTimeNow() < expiresAt - 0.25
		local position = bubble.Position
		if early and type(lastHp) == "number" and lastHp > 0 then
			-- WardHP was cleared; if it ran out before expiring, it shattered.
			Vfx.wardShatter(position, color, radius)
		else
			Vfx.burst(position, color, radius * 2.2, 0.35)
		end
	end)
end

local function watchCharacter(character: Model)
	local function check(child: Instance)
		if child.Name == "WardBubble" and child:IsA("BasePart") then
			-- Wait a frame so the weld and attributes have replicated too.
			task.defer(function()
				if child.Parent then
					decorate(character, child)
				end
			end)
		end
	end
	for _, child in character:GetChildren() do
		check(child)
	end
	character.ChildAdded:Connect(check)
end

local function watchPlayer(p: Player)
	if p.Character then
		watchCharacter(p.Character)
	end
	p.CharacterAdded:Connect(watchCharacter)
end

function WardVfxController:Start()
	for _, p in Players:GetPlayers() do
		watchPlayer(p)
	end
	Players.PlayerAdded:Connect(watchPlayer)
end

return WardVfxController
