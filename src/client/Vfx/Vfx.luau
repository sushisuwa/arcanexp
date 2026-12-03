--!strict
-- Client-only cosmetic effects: projectiles in flight, impacts, the Fireball
-- blast, Blink and Ward. Nothing here affects gameplay: the server owns every
-- hit, and these parts never collide with or block anything that matters.
--
-- Look (Config/Visuals): a glowing core inside a softer shell, a light-emitting
-- trail, particles (sparkles for arcane, fire/smoke/embers for fire) and a
-- PointLight that lights the walls as the spell flies past.

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local SpellsConfig = require(ReplicatedStorage.Shared.Config.Spells)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local Visuals = require(ReplicatedStorage.Shared.Config.Visuals)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local Particles = require(script.Parent.Particles)

type SpellDef = Types.SpellDef

type Visual = {
	Ball: BasePart, -- the moving root; everything else is welded to it
	Spell: SpellDef,
	Origin: Vector3,
	Velocity: Vector3,
	StartClock: number, -- os.clock() at age 0
	Stopped: boolean, -- hit a wall locally; waiting for the server's verdict
	ServerId: number?,
	LastPosition: Vector3,
	HitNormal: Vector3?,
	Retired: boolean,
}

local Tex = Visuals.Textures
local SV = Visuals.Spells
local WHITE = Color3.new(1, 1, 1)

local Vfx = {}

-- Fired whenever a wizard casts, so their staff can flash and their body can
-- play a cast pose: (casterUserId, colour, spellId, aim direction for projectiles).
Vfx.Cast = Signal.new() :: Signal.Signal<number, Color3, string, Vector3?>

local folder = Instance.new("Folder")
folder.Name = "ClientVfx"
folder.Parent = workspace

local predicted: { [number]: Visual } = {} -- by castId (my own casts)
local byServerId: { [number]: Visual } = {}
local MAX_ORPHAN_AGE = 0.75 -- seconds a stopped/expired ball waits for the server

local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude

local function styleOf(spell: SpellDef): Visuals.ProjectileStyle
	return Visuals.ProjectileStyles[spell.Id] or "Arcane"
end

local function characterOf(userId: number): Model?
	local caster = Players:GetPlayerByUserId(userId)
	return if caster then caster.Character else nil
end

local function weld(part: BasePart, to: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = to
	w.Part1 = part
	w.Parent = part
end

-- Finds the floor under a point (ignoring effects and characters' own parts).
local function floorBelow(position: Vector3, depth: number): RaycastResult?
	raycastParams.FilterDescendantsInstances = { folder }
	return workspace:Raycast(position + Vector3.new(0, 0.5, 0), Vector3.new(0, -depth, 0), raycastParams)
end

---------------------------------------------------------------------------
-- Projectiles in flight
---------------------------------------------------------------------------

local function makeTrail(root: BasePart, width: number, color0: Color3, color1: Color3, lifetime: number)
	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, width / 2, 0)
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -width / 2, 0)
	a1.Parent = root
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.FaceCamera = true
	trail.Lifetime = lifetime
	trail.LightEmission = 1
	trail.Color = ColorSequence.new(color0, color1)
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	trail.Parent = root
	return trail
end

local function makeArcane(spell: SpellDef): BasePart
	local color = spell.Vfx.Color
	local size = spell.Vfx.Size
	local core = Particles.part(Enum.PartType.Ball, Vector3.one * size * 0.6, CFrame.identity, color:Lerp(WHITE, 0.6), nil, folder)
	core.Name = spell.Id
	local shell = Particles.part(Enum.PartType.Ball, Vector3.one * size * 1.25, CFrame.identity, color, nil, folder)
	shell.Transparency = 0.55
	shell.Anchored = false
	shell.Massless = true
	weld(shell, core)
	shell.Parent = core
	makeTrail(core, size * 0.9, color:Lerp(WHITE, 0.3), color, SV.TrailLifetime.Arcane)
	local center = Instance.new("Attachment")
	center.Parent = core
	Particles.emitter(center, {
		Texture = Tex.Spark,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.7), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.2, 0.4),
		Speed = NumberRange.new(1, 3),
		Rate = 60,
		LightEmission = 1,
		RotSpeed = NumberRange.new(-180, 180),
	})
	return core
end

-- Where the Frost Lance's tip strikes: a pale burst plus little ice chips.
local function frostImpact(position: Vector3, normal: Vector3?)
	local F = SV.Frost
	Vfx.impact(position, F.Ice, 1, normal)
	local out = if normal and normal.Magnitude > 1e-3 then normal.Unit else Vector3.yAxis
	for _ = 1, F.ImpactChips do
		local dir = (out + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 1.6).Unit
		local size = Vector3.one * (0.12 + math.random() * 0.18)
		local spin = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
		local chip = Particles.part(Enum.PartType.Block, size, CFrame.new(position) * spin, F.Ice, Enum.Material.Glass, folder)
		chip.Transparency = 0.1
		local travel = 1.5 + math.random() * 2
		Particles.fadeOut(chip, 0.45, {
			CFrame = CFrame.new(position + dir * travel - Vector3.new(0, 0.6, 0)) * spin * CFrame.Angles(2, 1, 0),
			Transparency = 1,
		})
	end
end

-- Fireball: no solid ball and no trail beam. A small, faint white-hot heart inside
-- a flickering head of flame, with tongues of fire peeling off behind it in world
-- space (so they stream back as it flies and curl upward), smoke and embers. The light flickers (see fireLights below).
local function makeFire(spell: SpellDef): BasePart
	local size = spell.Vfx.Size
	local F = SV.Flames
	local core = Particles.part(Enum.PartType.Ball, Vector3.one * size * F.HeartScale, CFrame.identity, SV.FireCore, nil, folder)
	core.Name = spell.Id
	core.Transparency = F.HeartTransparency
	local center = Instance.new("Attachment")
	center.Parent = core
	local flameColors = ColorSequence.new({
		ColorSequenceKeypoint.new(0, SV.FireCore),
		ColorSequenceKeypoint.new(0.12, SV.FireCore),
		ColorSequenceKeypoint.new(0.35, SV.FireOuter),
		ColorSequenceKeypoint.new(0.7, SV.FireDeep),
		ColorSequenceKeypoint.new(1, SV.Smoke),
	})
	local head = Particles.emitter(center, { -- the burning head, locked to the ball
		Texture = Tex.Fire,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, SV.FireCore),
			ColorSequenceKeypoint.new(0.5, SV.FireOuter),
			ColorSequenceKeypoint.new(1, SV.FireDeep),
		}),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, size * 0.9),
			NumberSequenceKeypoint.new(0.4, size * 1.3),
			NumberSequenceKeypoint.new(1, size * 0.5),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.2, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(0.2, 0.35),
		Speed = NumberRange.new(0.5, 2),
		Rate = F.HeadRate,
		LightEmission = 1,
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-220, 220),
		LockedToPart = true,
		ZOffset = 0.5,
	})
	head.Squash = NumberSequence.new(F.Stretch * 0.5)
	local tongues = Particles.emitter(center, { -- flames peeling off behind it
		Texture = Tex.Fire,
		Color = flameColors,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, size * 0.8),
			NumberSequenceKeypoint.new(0.3, size * 1.0),
			NumberSequenceKeypoint.new(1, size * 0.15),
		}),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(0.15, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(F.TongueLifetime * 0.6, F.TongueLifetime),
		Speed = NumberRange.new(2, 5),
		SpreadAngle = Vector2.new(30, 30),
		EmissionDirection = Enum.NormalId.Back,
		Rate = F.TongueRate,
		Drag = 3,
		Acceleration = Vector3.new(0, F.Rise, 0),
		LightEmission = 1,
		Rotation = NumberRange.new(-20, 20),
		RotSpeed = NumberRange.new(-90, 90),
	})
	tongues.Squash = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, F.Stretch),
	})
	if F.FireObject then -- Roblox's own fire adds a rising, licking silhouette
		local fire = Instance.new("Fire")
		fire.Size = math.max(2, size * 1.4)
		fire.Heat = F.FireObjectHeat
		fire.Color = SV.FireOuter
		fire.SecondaryColor = SV.FireDeep
		fire.Parent = core
	end
	Particles.emitter(center, { -- smoke left hanging behind it
		Texture = Tex.Smoke,
		Color = SV.Smoke,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.6), NumberSequenceKeypoint.new(1, size * 1.8) }),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.2, 0.55),
			NumberSequenceKeypoint.new(1, 1),
		}),
		Lifetime = NumberRange.new(0.7, 1.1),
		Speed = NumberRange.new(0.3, 1),
		Rate = 30,
		Acceleration = Vector3.new(0, 3, 0),
		RotSpeed = NumberRange.new(-40, 40),
		LightInfluence = 1,
	})
	Particles.emitter(center, { -- embers
		Texture = Tex.Spark,
		Color = SV.FireOuter:Lerp(WHITE, 0.3),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(2, 6),
		Rate = 35,
		Acceleration = Vector3.new(0, 4, 0),
		Drag = 1.5,
		LightEmission = 1,
	})
	return core
end

-- Fireball lights flicker like a real flame.
local fireLights: { [PointLight]: number } = {}

local function makeBall(spell: SpellDef): BasePart
	local core = if styleOf(spell) == "Fire" then makeFire(spell) else makeArcane(spell)
	local light = Instance.new("PointLight")
	light.Color = if styleOf(spell) == "Fire" then SV.FireOuter else spell.Vfx.Color
	light.Range = spell.Vfx.Size * SV.LightRangePerStud
	light.Brightness = 2.5
	light.Parent = core
	if styleOf(spell) == "Fire" then
		fireLights[light] = math.random() * 100
	end
	return core
end

local function placeBall(visual: Visual, position: Vector3)
	local dir = visual.Velocity
	if dir.Magnitude > 1e-3 then
		visual.Ball.CFrame = CFrame.lookAt(position, position + dir)
	else
		visual.Ball.CFrame = CFrame.new(position)
	end
end

-- Lets the trail and particles finish fading instead of popping out.
local function retire(ball: BasePart)
	for _, d in ball:GetDescendants() do
		if d:IsA("ParticleEmitter") or d:IsA("Trail") then
			d.Enabled = false
		elseif d:IsA("PointLight") then
			d.Enabled = false
			fireLights[d] = nil
		elseif d:IsA("Fire") then
			d.Enabled = false
		elseif d:IsA("BasePart") then
			d.Transparency = 1
		end
	end
	ball.Transparency = 1
	Debris:AddItem(ball, 1.2)
end

---------------------------------------------------------------------------
-- Impacts
---------------------------------------------------------------------------

-- An expanding, fading sphere. Used for impacts, explosions and blink flashes.
function Vfx.burst(position: Vector3, color: Color3, diameter: number, duration: number?)
	local time = duration or 0.35
	local flash = Particles.part(Enum.PartType.Ball, Vector3.one * math.max(0.5, diameter * 0.2), CFrame.new(position), color, nil, folder)
	flash.Transparency = 0.2
	Particles.fadeOut(flash, time, { Size = Vector3.one * diameter, Transparency = 1 })
end

-- A flat ring that grows and fades, lying in the plane facing `normal`.
function Vfx.ring(position: Vector3, normal: Vector3, color: Color3, diameter: number, duration: number)
	local cf = Particles.ringCFrame(position, normal)
	local ring = Particles.part(Enum.PartType.Cylinder, Vector3.new(0.15, diameter * 0.2, diameter * 0.2), cf, color, nil, folder)
	ring.Transparency = 0.15
	Particles.fadeOut(ring, duration, { Size = Vector3.new(0.05, diameter, diameter), Transparency = 1 })
end

-- Small hit: flash, sparks, a ring on the surface and a pop of light.
function Vfx.impact(position: Vector3, color: Color3, scale: number, normal: Vector3?)
	Vfx.burst(position, color:Lerp(WHITE, 0.4), scale * 2.5, 0.15)
	Vfx.ring(position + (normal or Vector3.zero) * 0.1, normal or (workspace.CurrentCamera.CFrame.Position - position), color, scale * 4, 0.3)
	Particles.burst(position, SV.ImpactSparks, {
		Texture = Tex.Spark,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.6), color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, scale * 0.8), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.25, 0.45),
		Speed = NumberRange.new(8, 18),
		Drag = 5,
		LightEmission = 1,
	})
	Particles.flash(position + (normal or Vector3.zero), color, scale * 10, 3, 0.3)
end

-- Fireball blast: fire, smoke, embers, a ground shockwave, scorch mark and debris.
function Vfx.explosion(position: Vector3, radius: number)
	local E = SV.Explosion
	Vfx.burst(position, SV.FireCore, radius * 1.4, 0.25)
	Vfx.burst(position, SV.FireOuter, radius * 2, 0.45)
	Particles.burst(position, E.FireParticles, {
		Texture = Tex.Fire,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, SV.FireCore),
			ColorSequenceKeypoint.new(0.35, SV.FireOuter),
			ColorSequenceKeypoint.new(1, SV.FireDeep),
		}),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, radius * 0.45), NumberSequenceKeypoint.new(1, radius * 0.1) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(radius * 1.2, radius * 2.4),
		Drag = 4,
		LightEmission = 0.9,
		RotSpeed = NumberRange.new(-150, 150),
	})
	Particles.burst(position, E.SmokeParticles, {
		Texture = Tex.Smoke,
		Color = SV.Smoke,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, radius * 0.4), NumberSequenceKeypoint.new(1, radius * 0.9) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 1) }),
		Lifetime = NumberRange.new(1.4, 2.4),
		Speed = NumberRange.new(4, 10),
		Drag = 1.5,
		Acceleration = Vector3.new(0, 4, 0),
		RotSpeed = NumberRange.new(-30, 30),
		LightInfluence = 1,
	})
	Particles.burst(position, E.Embers, {
		Texture = Tex.Spark,
		Color = SV.FireOuter:Lerp(WHITE, 0.4),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.6, 1.2),
		Speed = NumberRange.new(20, 40),
		Drag = 1,
		Acceleration = Vector3.new(0, -40, 0),
		LightEmission = 1,
	})
	Particles.flash(position, SV.FireOuter, radius * 3, 8, 0.7)

	local floor = floorBelow(position, radius + 2)
	if floor then
		local ground = floor.Position + floor.Normal * 0.06
		Vfx.ring(ground, floor.Normal, SV.FireOuter, radius * 2.2, 0.45)
		local scorch = Particles.part(
			Enum.PartType.Cylinder,
			Vector3.new(0.05, radius * 1.1, radius * 1.1),
			Particles.ringCFrame(ground, floor.Normal),
			Color3.fromRGB(20, 16, 14),
			Enum.Material.SmoothPlastic,
			folder
		)
		scorch.Transparency = 0.3
		task.delay(1, function()
			Particles.fadeOut(scorch, E.ScorchSeconds, { Transparency = 1 }, Enum.EasingStyle.Linear)
		end)
		-- A few chunks of stone kicked up from the floor.
		local rng = Random.new()
		for _ = 1, E.Debris do
			local s = rng:NextNumber(0.4, 0.9)
			local chunk = Instance.new("Part")
			chunk.Size = Vector3.new(s, s * 0.8, s)
			chunk.CFrame = CFrame.new(ground + Vector3.new(0, 0.6, 0))
				* CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0)
			chunk.Color = if floor.Instance:IsA("BasePart") then floor.Instance.Color else Color3.fromRGB(80, 76, 84)
			chunk.Material = Enum.Material.Slate
			chunk.CanQuery = false
			chunk.CanTouch = false
			chunk.Massless = true
			chunk.Parent = folder
			local out = Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1))
			out = if out.Magnitude > 1e-3 then out.Unit else Vector3.xAxis
			chunk.AssemblyLinearVelocity = out * rng:NextNumber(12, 24) + Vector3.new(0, rng:NextNumber(18, 30), 0)
			chunk.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-10, 10), rng:NextNumber(-10, 10), rng:NextNumber(-10, 10))
			task.delay(1.2, function()
				if chunk.Parent then
					chunk.CanCollide = false
					Particles.fadeOut(chunk, 0.6, { Transparency = 1 })
				end
			end)
		end
	end
end

local function impact(visual: Visual, position: Vector3, exploded: boolean)
	local spell = visual.Spell
	local projectile = spell.Projectile
	local explosion = if projectile then projectile.Explosion else nil
	if exploded and explosion then
		Vfx.explosion(position, explosion.Radius)
	elseif styleOf(spell) == "Fire" then
		Vfx.impact(position, SV.FireOuter, spell.Vfx.Size, visual.HitNormal)
	else
		Vfx.impact(position, spell.Vfx.Color, spell.Vfx.Size, visual.HitNormal)
	end
end

local function destroyVisual(visual: Visual)
	if visual.Retired then
		return
	end
	visual.Retired = true
	retire(visual.Ball)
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
-- announce = false when the cast animation already started (wind-up spells).
function Vfx.predictProjectile(castId: number, spell: SpellDef, origin: Vector3, direction: Vector3, announce: boolean?)
	local projectile = spell.Projectile
	if not projectile then
		return
	end
	local ball = makeBall(spell)
	local visual: Visual = {
		Ball = ball,
		Spell = spell,
		Origin = origin,
		Velocity = direction * projectile.Speed,
		StartClock = os.clock(),
		Stopped = false,
		ServerId = nil,
		LastPosition = origin,
		HitNormal = nil,
		Retired = false,
	}
	placeBall(visual, origin)
	predicted[castId] = visual
	Vfx.castFlash(origin, spell)
	if announce ~= false then
		Vfx.Cast:Fire(Players.LocalPlayer.UserId, spell.Vfx.Color, spell.Id, direction)
	end
end

-- A little puff at the cast point (the staff tip area).
function Vfx.castFlash(position: Vector3, spell: SpellDef)
	local color = if styleOf(spell) == "Fire" then SV.FireOuter else spell.Vfx.Color
	Vfx.burst(position, color:Lerp(WHITE, 0.3), spell.Vfx.Size * 2.2, 0.15)
	Particles.burst(position, 8, {
		Texture = Tex.Spark,
		Color = color,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.15, 0.3),
		Speed = NumberRange.new(4, 9),
		Drag = 6,
		LightEmission = 1,
	})
end

-- The server refused my cast: take the predicted ball back, and show me again
-- if it was a Blink that hid me.
function Vfx.cancelPredicted(castId: number)
	local visual = predicted[castId]
	if visual then
		destroyVisual(visual)
	end
	local me = Players.LocalPlayer.Character
	if me then
		Vfx.reappear(me)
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
	local visual: Visual = {
		Ball = makeBall(spell),
		Spell = spell,
		Origin = payload.Origin,
		Velocity = payload.Velocity,
		StartClock = os.clock() - age,
		Stopped = false,
		ServerId = payload.Id,
		LastPosition = start,
		HitNormal = nil,
		Retired = false,
	}
	placeBall(visual, start)
	byServerId[payload.Id] = visual
	if age < 0.3 then
		Vfx.castFlash(payload.Origin, spell)
	end
	-- Wind-up spells announced the cast when it started (SpellEffect).
	if payload.CasterUserId ~= 0 and (spell.CastDelay or 0) <= 0 then
		local aim = if payload.Velocity.Magnitude > 1e-3 then payload.Velocity.Unit else nil
		Vfx.Cast:Fire(payload.CasterUserId, spell.Vfx.Color, spell.Id, aim)
	end
end

function Vfx.onProjectileEnded(payload: Types.ProjectileEndedPayload)
	local visual = byServerId[payload.Id]
	if visual then
		if not visual.HitNormal then
			-- Find the surface it hit so the ring lies flat on it.
			local dir = visual.Velocity
			if dir.Magnitude > 1e-3 then
				raycastParams.FilterDescendantsInstances = { folder }
				local back = payload.Position - dir.Unit * 2
				local hit = workspace:Raycast(back, dir.Unit * 4, raycastParams)
				visual.HitNormal = if hit then hit.Normal else nil
			end
		end
		impact(visual, payload.Position, payload.Exploded)
		destroyVisual(visual)
	elseif payload.Exploded then
		-- Never saw the spawn (e.g. joined mid-flight); still show the blast.
		local fireball = SpellsConfig.get("Fireball")
		local explosion = if fireball and fireball.Projectile then fireball.Projectile.Explosion else nil
		Vfx.explosion(payload.Position, if explosion then explosion.Radius else 10)
	end
end

---------------------------------------------------------------------------
-- Blink
---------------------------------------------------------------------------

-- A rune circle on the floor under `position`: an outer ring, an inner ring and
-- a spinning four-point star, all fading out.
function Vfx.runeCircle(position: Vector3, color: Color3, diameter: number, duration: number)
	local floor = floorBelow(position, 8)
	local ground = if floor then floor.Position + Vector3.new(0, 0.08, 0) else position - Vector3.new(0, 3, 0)
	local flat = Particles.ringCFrame(ground, Vector3.yAxis)
	local outer = Particles.part(Enum.PartType.Cylinder, Vector3.new(0.06, diameter * 0.6, diameter * 0.6), flat, color, nil, folder)
	outer.Transparency = 0.2
	Particles.fadeOut(outer, duration, { Size = Vector3.new(0.06, diameter, diameter), Transparency = 1 })
	-- The dark disc on top turns the outer cylinder into a ring.
	local hole = Particles.part(
		Enum.PartType.Cylinder,
		Vector3.new(0.08, diameter * 0.5, diameter * 0.5),
		flat * CFrame.new(0.01, 0, 0),
		Color3.fromRGB(20, 14, 30),
		Enum.Material.SmoothPlastic,
		folder
	)
	hole.Transparency = 0.25
	Particles.fadeOut(hole, duration, { Size = Vector3.new(0.08, diameter * 0.86, diameter * 0.86), Transparency = 1 })
	for i = 0, 1 do
		local star = Particles.part(
			Enum.PartType.Block,
			Vector3.new(diameter * 0.42, 0.1, diameter * 0.42),
			CFrame.new(ground + Vector3.new(0, 0.03, 0)) * CFrame.Angles(0, math.rad(45 * i), 0),
			color:Lerp(WHITE, 0.3),
			nil,
			folder
		)
		star.Transparency = 0.45
		Particles.fadeOut(star, duration, {
			CFrame = star.CFrame * CFrame.Angles(0, math.rad(90), 0),
			Size = Vector3.new(diameter * 0.6, 0.1, diameter * 0.6),
			Transparency = 1,
		})
	end
end

-- A translucent after-image of the character left behind where they blinked from.
local function afterImage(character: Model, at: Vector3, color: Color3)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	local base = CFrame.new(at) * root.CFrame.Rotation
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") and d ~= root and d.Transparency < 0.9 and d.Name ~= "WardBubble" then
			local ghost = Particles.part(Enum.PartType.Block, d.Size, base * root.CFrame:ToObjectSpace(d.CFrame), color, nil, folder)
			if d:IsA("Part") then
				ghost.Shape = d.Shape
			end
			ghost.Transparency = 0.45
			Particles.fadeOut(ghost, SV.BlinkGhostSeconds, { Transparency = 1, Size = d.Size * 1.15 })
		end
	end
end

-- Vanishing: a character hidden on this client only (body, gear, glows), for Blink.
type Vanish = {
	Started: number,
	Until: number,
	Modifiers: { [Instance]: number }, -- LocalTransparencyModifier before hiding
	Toggled: { [Instance]: boolean }, -- Enabled before hiding (emitters, lights, highlights...)
}
local vanished: { [Model]: Vanish } = {}

local function hidesByEnabled(d: Instance): boolean
	return d:IsA("ParticleEmitter")
		or d:IsA("Light")
		or d:IsA("Highlight")
		or d:IsA("Beam")
		or d:IsA("Trail")
		or d:IsA("BillboardGui")
		or d:IsA("Fire")
end

-- Re-applied every frame, so parts added meanwhile (or anything resetting the
-- modifier, like Roblox's camera) stay hidden.
local function applyVanish(character: Model, v: Vanish)
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			if v.Modifiers[d] == nil then
				v.Modifiers[d] = d.LocalTransparencyModifier
			end
			d.LocalTransparencyModifier = 1
		elseif hidesByEnabled(d) then
			local any = d :: any
			if v.Toggled[d] == nil then
				v.Toggled[d] = any.Enabled
			end
			any.Enabled = false
		end
	end
end

local function endVanish(character: Model)
	local v = vanished[character]
	if not v then
		return
	end
	vanished[character] = nil
	for d, modifier in v.Modifiers do
		if d.Parent then
			(d :: any).LocalTransparencyModifier = modifier
		end
	end
	for d, enabled in v.Toggled do
		if d.Parent then
			(d :: any).Enabled = enabled
		end
	end
end

-- Hide `character` here for `seconds` (extends an ongoing vanish).
function Vfx.vanish(character: Model, seconds: number)
	local clock = os.clock()
	local v = vanished[character]
	if v then
		v.Until = math.max(v.Until, clock + seconds)
	else
		v = { Started = clock, Until = clock + seconds, Modifiers = {}, Toggled = {} }
		vanished[character] = v
	end
	applyVanish(character, v)
end

-- When the vanish started (os.clock), or nil if the character isn't hidden.
function Vfx.vanishStarted(character: Model): number?
	local v = vanished[character]
	return if v then v.Started else nil
end

-- Show the character again at `clock` (os.clock), or right away.
function Vfx.reappear(character: Model, clock: number?)
	local v = vanished[character]
	if not v then
		return
	end
	if clock and clock > os.clock() then
		v.Until = clock
	else
		endVanish(character)
	end
end

-- My own Blink, the moment I cast it: gone until the server's answer (or BlinkVanishMax).
function Vfx.blinkVanishLocal(character: Model)
	Vfx.vanish(character, SV.BlinkVanishMax)
end

-- The server confirmed a Blink: keep the caster hidden for the rest of
-- BlinkVanishSeconds and return when (os.clock) they reappear.
function Vfx.blinkHide(character: Model?): number
	local clock = os.clock()
	local reveal = clock + SV.BlinkVanishSeconds
	if character then
		local started = Vfx.vanishStarted(character)
		if started then
			-- Already hidden since my cast: count from then, but show the arrival.
			reveal = math.max(started + SV.BlinkVanishSeconds, clock + 0.05)
		end
		Vfx.vanish(character, reveal - clock)
		Vfx.reappear(character, reveal)
	end
	return reveal
end

function Vfx.blinkDepart(position: Vector3, color: Color3, character: Model?)
	if character then
		afterImage(character, position, color)
	end
	Vfx.runeCircle(position, color, 7, 0.6)
	Particles.burst(position, 20, {
		Texture = Tex.Spark,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.7), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(3, 8),
		Drag = 3,
		LightEmission = 1,
	})
end

-- A streak of light along the jump, with sparkles scattered along it.
function Vfx.blinkTravel(from: Vector3, to: Vector3, color: Color3)
	local length = (to - from).Magnitude
	if length < 0.1 then
		return
	end
	local a0 = Particles.anchorAt(from, 0.6)
	local a1 = Particles.anchorAt(to, 0.6)
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Color = ColorSequence.new(color:Lerp(WHITE, 0.4), color)
	beam.Width0 = 2.2
	beam.Width1 = 1.2
	beam.Segments = 1
	beam.Parent = a0
	local started = os.clock()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local t = (os.clock() - started) / 0.45
		if t >= 1 or not beam.Parent then
			connection:Disconnect()
			beam:Destroy()
			return
		end
		beam.Transparency = NumberSequence.new(t, math.min(1, t + 0.3))
		beam.Width0 = 2.2 * (1 - t)
		beam.Width1 = 1.2 * (1 - t)
	end)
	local steps = math.clamp(math.floor(length / 2.5), 2, 10)
	for i = 0, steps do
		Particles.burst(from:Lerp(to, i / steps), 2, {
			Texture = Tex.Spark,
			Color = color,
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 0) }),
			Lifetime = NumberRange.new(0.3, 0.6),
			Speed = NumberRange.new(0.5, 2),
			LightEmission = 1,
		})
	end
end

function Vfx.blinkArrive(position: Vector3, color: Color3)
	Vfx.burst(position, color:Lerp(WHITE, 0.3), 6, 0.3)
	Vfx.runeCircle(position, color, 8, 0.7)
	Particles.burst(position - Vector3.new(0, 2, 0), 26, {
		Texture = Tex.Spark,
		Color = ColorSequence.new(color:Lerp(WHITE, 0.5), color),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.8), NumberSequenceKeypoint.new(1, 0) }),
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(6, 12),
		SpreadAngle = Vector2.new(35, 35),
		EmissionDirection = Enum.NormalId.Top,
		Drag = 3,
		LightEmission = 1,
	})
	Particles.flash(position, color, 18, 3, 0.4)
end

---------------------------------------------------------------------------
-- Ward (the bubble itself is decorated by WardVfxController)
---------------------------------------------------------------------------

function Vfx.wardCast(position: Vector3, color: Color3)
	Vfx.burst(position, color, 9, 0.3)
	Vfx.runeCircle(position, color, 10, 0.8)
	Particles.flash(position, color, 16, 2, 0.5)
end

-- The ward breaking: glass-like shards flying outward.
function Vfx.wardShatter(position: Vector3, color: Color3, radius: number)
	local rng = Random.new()
	for _ = 1, 14 do
		local dir = rng:NextUnitVector()
		local shard = Particles.part(
			Enum.PartType.Block,
			Vector3.new(rng:NextNumber(0.4, 0.9), rng:NextNumber(0.6, 1.4), 0.1),
			CFrame.lookAt(position + dir * radius, position + dir * (radius + 1)),
			color:Lerp(WHITE, 0.3),
			nil,
			folder
		)
		shard.Transparency = 0.3
		Particles.fadeOut(shard, 0.5, {
			CFrame = shard.CFrame * CFrame.new(0, 0, -rng:NextNumber(3, 6)) * CFrame.Angles(rng:NextNumber(-2, 2), rng:NextNumber(-2, 2), 0),
			Transparency = 1,
		})
	end
	Vfx.burst(position, color, radius * 2.6, 0.3)
end

---------------------------------------------------------------------------
-- Stepping projectiles
---------------------------------------------------------------------------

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
			placeBall(visual, hit.Position)
			visual.LastPosition = hit.Position
			visual.HitNormal = hit.Normal
			visual.Stopped = true
			visual.StartClock = os.clock()
			return
		end
	end
	placeBall(visual, position)
	visual.LastPosition = position
	if (position - visual.Origin).Magnitude > projectile.MaxRange + 5 then
		visual.Stopped = true
		visual.StartClock = os.clock()
		task.delay(MAX_ORPHAN_AGE, function()
			if not visual.Retired then
				destroyVisual(visual)
			end
		end)
	end
end

RunService.RenderStepped:Connect(function()
	local clock = os.clock()
	for model, v in vanished do
		if clock >= v.Until or not model.Parent then
			endVanish(model)
		else
			applyVanish(model, v)
		end
	end
	local character = Players.LocalPlayer.Character
	for _, visual in predicted do
		stepVisual(visual, character)
	end
	for _, visual in byServerId do
		stepVisual(visual, character)
	end
	local t = os.clock() * SV.Flames.FlickerSpeed
	for light, seed in fireLights do
		if light.Parent == nil then
			fireLights[light] = nil
		else
			light.Brightness = 2.5 + 1.4 * math.noise(t, seed)
		end
	end
end)

---------------------------------------------------------------------------
-- Frost Lance (a melee thrust, no projectile)
---------------------------------------------------------------------------

local function characterOfPart(part: Instance): Model?
	local model = part:FindFirstAncestorWhichIsA("Model")
	while model do
		if model:FindFirstChildOfClass("Humanoid") then
			return model
		end
		model = model:FindFirstAncestorWhichIsA("Model")
	end
	return nil
end

-- Where my own lance will stop, so it can be drawn before the server answers: the
-- same line as the server's (Combat/Lunge), passing through characters, stopped by
-- anything else. Returns the tip and whether a wall stopped it.
function Vfx.lanceTip(caster: Model?, origin: Vector3, direction: Vector3, def: Types.LungeDef): (Vector3, boolean)
	local unit = direction.Unit
	local ignore: { Instance } = { folder }
	if caster then
		table.insert(ignore, caster)
	end
	local back = def.HitRadius + 1
	local start = origin - unit * back
	for _ = 1, 8 do
		raycastParams.FilterDescendantsInstances = ignore
		local result = workspace:Spherecast(start, def.HitRadius, unit * (def.Reach + back), raycastParams)
		if not result then
			break
		end
		local character = characterOfPart(result.Instance)
		if not character then
			return start + unit * math.clamp(result.Distance + def.HitRadius, back, def.Reach + back), true
		end
		table.insert(ignore, character)
	end
	return origin + unit * def.Reach, false
end

-- The lance: a long shaft of ice from the caster's staff crystal to `tip`. It shoots
-- out, stays in the wizard's hands while they lunge (the back end follows the staff,
-- the point stays where it struck), then shatters into falling chips.
function Vfx.frostLance(spell: SpellDef, caster: Model?, from: Vector3, tip: Vector3, hitWall: boolean)
	local F = SV.Frost
	local total = tip - from
	if total.Magnitude < 0.5 then
		return
	end
	local unit = total.Unit
	local crystal = if caster then caster:FindFirstChild("StaffCrystal", true) else nil
	local function base(): Vector3
		if crystal and crystal:IsA("BasePart") and crystal.Parent then
			-- Start at the crystal, but never behind where the lance first left.
			local p = crystal.Position
			return if (tip - p):Dot(unit) > 0.5 then p else from
		end
		return from
	end

	local W = F.Width
	local twist = CFrame.Angles(0, 0, math.rad(45)) -- diamond cross-section
	local model = Instance.new("Model")
	model.Name = "FrostLance"
	local function piece(size: Vector3, color: Color3, material: Enum.Material, transparency: number): BasePart
		local part = Particles.part(Enum.PartType.Block, size, CFrame.new(from), color, material, model)
		part.Transparency = transparency
		if material == Enum.Material.Glass then
			part.Reflectance = 0.15
		end
		return part
	end
	local shaft = piece(Vector3.new(W, W, 1), F.Ice, Enum.Material.Glass, 0.2)
	local heart = piece(Vector3.new(W * 0.45, W * 0.45, 1), F.Deep, Enum.Material.Neon, 0.2)
	-- The point: two tapering diamonds, the thinner one reaching further.
	local point1 = piece(Vector3.new(W * 0.8, W * 0.8, F.TipLength * 0.6), F.Ice, Enum.Material.Glass, 0.15)
	local point2 = piece(Vector3.new(W * 0.45, W * 0.45, F.TipLength), WHITE, Enum.Material.Glass, 0.1)
	-- Frost spikes jutting off the shaft, kept at fixed distances back from the tip.
	type Spike = { Part: BasePart, Back: number, Turn: CFrame }
	local spikes: { Spike } = {}
	local length0 = total.Magnitude
	local d = F.TipLength + F.SpikeEvery * 0.6
	while d < length0 - 1 do
		local size = 0.5 + math.random() * 0.7
		local part = piece(Vector3.new(W * 0.45, W * 0.45, size), F.Ice, Enum.Material.Glass, 0.2)
		local around = math.random() * math.pi * 2
		local turn = CFrame.Angles(0, 0, around) * CFrame.new(0, W * 0.5, 0) * CFrame.Angles(math.rad(-35), 0, 0)
			* CFrame.new(0, 0, size * 0.35) * twist
		table.insert(spikes, { Part = part, Back = d + (math.random() - 0.5) * 0.8, Turn = turn })
		d += F.SpikeEvery * (0.7 + math.random() * 0.6)
	end
	local light = Instance.new("PointLight")
	light.Color = F.Ice
	light.Range = 10
	light.Brightness = 2.5
	light.Shadows = false
	light.Parent = point2
	model.Parent = folder

	local started = os.clock()
	local grown = false
	local connection: RBXScriptConnection
	local function place(reach: number)
		local b = base()
		local line = tip - b
		local full = line.Magnitude
		if full < 0.2 then
			return
		end
		local dir = line.Unit
		local length = math.min(reach, full)
		local tipNow = b + dir * length
		local frame = CFrame.lookAt(b, tipNow)
		local shaftLength = math.max(0.1, length - F.TipLength * 0.5)
		shaft.Size = Vector3.new(W, W, shaftLength)
		shaft.CFrame = frame * CFrame.new(0, 0, -shaftLength / 2) * twist
		heart.Size = Vector3.new(W * 0.45, W * 0.45, shaftLength)
		heart.CFrame = shaft.CFrame
		local tipFrame = CFrame.lookAt(tipNow, tipNow + dir)
		point1.CFrame = tipFrame * CFrame.new(0, 0, F.TipLength * 0.45) * twist
		point2.CFrame = tipFrame * CFrame.new(0, 0, F.TipLength * 0.5) * twist
		for _, spike in spikes do
			local along = full - spike.Back -- distance from the base
			local show = along > 0.3 and along < length - F.TipLength * 0.5
			spike.Part.Transparency = if show then 0.2 else 1
			spike.Part.CFrame = frame * CFrame.new(0, 0, -along) * spike.Turn
		end
	end
	place(0.1)

	local function shatter()
		local b = base()
		local line = tip - b
		local length = line.Magnitude
		local chips = math.floor(length * F.ShatterChipsPerStud)
		for _ = 1, chips do
			local at = b + line * math.random()
			local size = Vector3.one * (0.12 + math.random() * 0.22)
			local spin = CFrame.Angles(math.random() * 6, math.random() * 6, math.random() * 6)
			local chip = Particles.part(Enum.PartType.Block, size, CFrame.new(at) * spin, F.Ice, Enum.Material.Glass, folder)
			chip.Transparency = 0.15
			local drift = Vector3.new(math.random() - 0.5, -1.5 - math.random() * 1.5, math.random() - 0.5)
			Particles.fadeOut(chip, F.ShatterSeconds + math.random() * 0.2, {
				CFrame = CFrame.new(at + drift) * spin * CFrame.Angles(2, 1, 0),
				Transparency = 1,
			})
		end
		for i = 0, 4 do
			Particles.burst(b + line * (i / 4), 3, {
				Texture = Tex.Glow,
				Color = ColorSequence.new(WHITE, F.Ice),
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 2.2) }),
				Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) }),
				Lifetime = NumberRange.new(0.3, 0.5),
				Speed = NumberRange.new(0.5, 2),
				LightEmission = 0.5,
			})
		end
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") then
				Particles.fadeOut(part, F.ShatterSeconds * 0.5, { Transparency = 1 })
			end
		end
		light:Destroy()
		Debris:AddItem(model, F.ShatterSeconds)
	end

	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if t >= F.GrowSeconds + F.HoldSeconds then
			connection:Disconnect()
			shatter()
			return
		end
		local grow = math.clamp(t / F.GrowSeconds, 0, 1)
		place(math.max(0.1, grow * (tip - base()).Magnitude))
		if grow >= 1 and not grown then
			grown = true
			if hitWall then
				frostImpact(tip, -unit)
			else
				Particles.burst(tip, 6, {
					Texture = Tex.Spark,
					Color = ColorSequence.new(WHITE, F.Ice),
					Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 0) }),
					Lifetime = NumberRange.new(0.2, 0.4),
					Speed = NumberRange.new(3, 7),
					Drag = 4,
					LightEmission = 1,
				})
			end
		end
	end)
	Vfx.castFlash(from, spell)
end

-- Kept for older callers: a straight streak between two points.
function Vfx.streak(from: Vector3, to: Vector3, color: Color3)
	Vfx.blinkTravel(from, to, color)
end

function Vfx.characterOf(userId: number): Model?
	return characterOf(userId)
end

return Vfx
