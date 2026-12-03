--!strict
-- Client-only cosmetic effects: projectile balls, impact bursts, blink trails.
-- Placeholder greybox VFX (glowing neon parts); real particles come in the
-- playtest/polish milestone. Nothing here affects gameplay.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local Types = require(ReplicatedStorage.Shared.Types)

type SpellDef = Types.SpellDef

type Visual = {
	Ball: BasePart,
	Spell: SpellDef,
	Origin: Vector3,
	Velocity: Vector3,
	StartClock: number, -- os.clock() at age 0
	Stopped: boolean, -- hit a wall locally; waiting for the server's verdict
	ServerId: number?,
	LastPosition: Vector3,
}

local Vfx = {}

local folder = Instance.new("Folder")
folder.Name = "ClientVfx"
folder.Parent = workspace

local predicted: { [number]: Visual } = {} -- by castId (my own casts)
local byServerId: { [number]: Visual } = {}
local MAX_ORPHAN_AGE = 0.75 -- seconds a stopped/expired ball waits for the server

local function makeBall(spell: SpellDef): BasePart
	local ball = Instance.new("Part")
	ball.Name = spell.Id
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * spell.Vfx.Size
	ball.Material = Enum.Material.Neon
	ball.Color = spell.Vfx.Color
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanQuery = false
	ball.CanTouch = false
	ball.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = spell.Vfx.Color
	light.Range = spell.Vfx.Size * 6
	light.Brightness = 2
	light.Parent = ball
	ball.Parent = folder
	return ball
end

-- An expanding, fading sphere. Used for impacts, explosions and blink flashes.
function Vfx.burst(position: Vector3, color: Color3, diameter: number, duration: number?)
	local time = duration or 0.35
	local flash = Instance.new("Part")
	flash.Shape = Enum.PartType.Ball
	flash.Size = Vector3.one * math.max(0.5, diameter * 0.2)
	flash.Position = position
	flash.Material = Enum.Material.Neon
	flash.Color = color
	flash.Transparency = 0.2
	flash.Anchored = true
	flash.CanCollide = false
	flash.CanQuery = false
	flash.CanTouch = false
	flash.CastShadow = false
	flash.Parent = folder
	local tween = TweenService:Create(
		flash,
		TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * diameter, Transparency = 1 }
	)
	tween:Play()
	tween.Completed:Once(function()
		flash:Destroy()
	end)
end

-- A thin fading streak between two points (blink trail).
function Vfx.streak(from: Vector3, to: Vector3, color: Color3)
	local length = (to - from).Magnitude
	if length < 0.1 then
		return
	end
	local beam = Instance.new("Part")
	beam.Size = Vector3.new(0.4, 0.4, length)
	beam.CFrame = CFrame.lookAt((from + to) / 2, to)
	beam.Material = Enum.Material.Neon
	beam.Color = color
	beam.Transparency = 0.3
	beam.Anchored = true
	beam.CanCollide = false
	beam.CanQuery = false
	beam.CanTouch = false
	beam.CastShadow = false
	beam.Parent = folder
	local tween = TweenService:Create(beam, TweenInfo.new(0.4), { Transparency = 1, Size = Vector3.new(0.05, 0.05, length) })
	tween:Play()
	tween.Completed:Once(function()
		beam:Destroy()
	end)
end

local function impact(visual: Visual, position: Vector3, exploded: boolean)
	local spell = visual.Spell
	local projectile = spell.Projectile
	local explosion = if projectile then projectile.Explosion else nil
	if exploded and explosion then
		Vfx.burst(position, spell.Vfx.Color, explosion.Radius * 2, 0.5)
	else
		Vfx.burst(position, spell.Vfx.Color, spell.Vfx.Size * 3, 0.2)
	end
end

local function destroyVisual(visual: Visual)
	visual.Ball:Destroy()
	if visual.ServerId then
		byServerId[visual.ServerId] = nil
	end
	for castId, other in predicted do
		if other == visual then
			predicted[castId] = nil
		end
	end
end

-- My own cast: show the ball immediately, before the server has answered.
function Vfx.predictProjectile(castId: number, spell: SpellDef, origin: Vector3, direction: Vector3)
	local projectile = spell.Projectile
	if not projectile then
		return
	end
	local ball = makeBall(spell)
	ball.Position = origin
	predicted[castId] = {
		Ball = ball,
		Spell = spell,
		Origin = origin,
		Velocity = direction * projectile.Speed,
		StartClock = os.clock(),
		Stopped = false,
		ServerId = nil,
		LastPosition = origin,
	}
end

-- The server refused my cast: take the predicted ball back.
function Vfx.cancelPredicted(castId: number)
	local visual = predicted[castId]
	if visual then
		destroyVisual(visual)
	end
end

function Vfx.onProjectileSpawned(payload: Types.ProjectileSpawnedPayload, isMine: boolean)
	if isMine then
		local visual = predicted[payload.CastId]
		if visual then
			-- Keep the already-flying predicted ball; just link it to the server id.
			predicted[payload.CastId] = nil
			visual.ServerId = payload.Id
			byServerId[payload.Id] = visual
			return
		end
	end
	-- Enemy projectiles (the Wisp's bolt) aren't player spells; they live in Config/Enemies.
	local spell = SpellsConfig.get(payload.SpellId) or EnemiesConfig.spell(payload.SpellId)
	local projectileDef = if spell then spell.Projectile else nil
	if not (spell and projectileDef) then
		return
	end
	local age = math.max(0, workspace:GetServerTimeNow() - payload.SpawnTime)
	local start = SpellMath.projectilePosition(payload.Origin, payload.Velocity, projectileDef.Gravity, age)
	local ball = makeBall(spell)
	ball.Position = start
	byServerId[payload.Id] = {
		Ball = ball,
		Spell = spell,
		Origin = payload.Origin,
		Velocity = payload.Velocity,
		StartClock = os.clock() - age,
		Stopped = false,
		ServerId = payload.Id,
		LastPosition = start,
	}
end

function Vfx.onProjectileEnded(payload: Types.ProjectileEndedPayload)
	local visual = byServerId[payload.Id]
	if visual then
		impact(visual, payload.Position, payload.Exploded)
		destroyVisual(visual)
	elseif payload.Exploded then
		-- Never saw the spawn (e.g. joined mid-flight); still show the blast.
		local fireball = SpellsConfig.get("Fireball")
		if fireball then
			Vfx.burst(payload.Position, fireball.Vfx.Color, 20, 0.5)
		end
	end
end

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude

-- Bodies don't stop the local ball; only the server decides character hits.
local function isCharacterPart(part: Instance): boolean
	local model = part:FindFirstAncestorWhichIsA("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return true
		end
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return false
end

local function stepVisual(visual: Visual, playerCharacter: Model?)
	if visual.Stopped then
		if os.clock() - visual.StartClock > 10 then
			destroyVisual(visual) -- safety net if the server's end event never comes
		end
		return
	end
	local projectile = visual.Spell.Projectile
	if not projectile then
		return
	end
	local age = os.clock() - visual.StartClock
	local position = SpellMath.projectilePosition(visual.Origin, visual.Velocity, projectile.Gravity, age)
	local previous = visual.LastPosition
	-- Stop at walls locally so a ball never visibly passes through geometry
	-- while the server's hit event is on its way.
	local travel = position - previous
	if age > 0 and travel.Magnitude > 1e-3 then
		raycastParams.FilterDescendantsInstances = if playerCharacter then { folder, playerCharacter } else { folder }
		local hit = workspace:Raycast(previous, travel, raycastParams)
		if hit and not isCharacterPart(hit.Instance) then
			visual.Ball.Position = hit.Position
			visual.LastPosition = hit.Position
			visual.Stopped = true
			visual.StartClock = os.clock()
			return
		end
	end
	visual.Ball.Position = position
	visual.LastPosition = position
	if (position - visual.Origin).Magnitude > projectile.MaxRange + 5 then
		visual.Stopped = true
		visual.StartClock = os.clock()
		task.delay(MAX_ORPHAN_AGE, function()
			if visual.Ball.Parent then
				destroyVisual(visual)
			end
		end)
	end
end

RunService.RenderStepped:Connect(function()
	local character = game:GetService("Players").LocalPlayer.Character
	for _, visual in predicted do
		stepVisual(visual, character)
	end
	for _, visual in byServerId do
		stepVisual(visual, character)
	end
end)

return Vfx
