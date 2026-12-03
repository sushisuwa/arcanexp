--!strict
-- Server-authoritative projectiles. No physical parts: each projectile is a
-- position stepped every Heartbeat with a spherecast, so hits can't be faked
-- by clients and nothing replicates per frame. Clients draw their own balls
-- from the ProjectileSpawned / ProjectileEnded events (Client/Vfx).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)
local SpellMath = require(ReplicatedStorage.Shared.SpellMath)
local Types = require(ReplicatedStorage.Shared.Types)
local Damage = require(script.Parent.Damage)
local Explosion = require(script.Parent.Explosion)
local Chill = require(script.Parent.Chill)

type SpellDef = Types.SpellDef
type ProjectileDef = Types.ProjectileDef
type DamageSource = Types.DamageSource

type Projectile = {
	Id: number,
	Spell: SpellDef,
	Def: ProjectileDef,
	Source: DamageSource,
	Origin: Vector3,
	Velocity: Vector3,
	Position: Vector3,
	Age: number,
	Params: RaycastParams,
}

local Projectiles = {}

local active: { [number]: Projectile } = {}
local nextId = 0
local started = false

local spawnedRemote: RemoteEvent
local endedRemote: RemoteEvent

local function finish(projectile: Projectile, position: Vector3, direction: Vector3)
	active[projectile.Id] = nil
	local explosion = projectile.Def.Explosion
	if explosion then
		-- Pull the blast centre slightly back from the wall so line-of-sight
		-- rays don't start inside the surface that was hit.
		local center = position - direction * 0.5
		Explosion.detonate(center, explosion, projectile.Source)
	end
	local payload: Types.ProjectileEndedPayload = {
		Id = projectile.Id,
		Position = position,
		Exploded = explosion ~= nil,
	}
	endedRemote:FireAllClients(payload)
end

local function step(projectile: Projectile, dt: number)
	local def = projectile.Def
	local nextAge = projectile.Age + dt
	local nextPosition = SpellMath.projectilePosition(projectile.Origin, projectile.Velocity, def.Gravity, nextAge)
	local travel = nextPosition - projectile.Position
	if travel.Magnitude < 1e-4 then
		projectile.Age = nextAge
		return
	end

	local result = workspace:Spherecast(projectile.Position, def.HitRadius, travel, projectile.Params)
	if result then
		local hitPosition = projectile.Position + travel.Unit * result.Distance
		local character = Damage.characterFromPart(result.Instance)
		if character and def.DirectDamage > 0 then
			local dealt = Damage.apply(character, def.DirectDamage, projectile.Source)
			-- Frost Lance slows only on a hit that lands: a Ward that soaks it all,
			-- spawn protection or a PvE raid's truce stop the chill too (GUESS).
			if def.Chill and dealt > 0 then
				Chill.apply(character, def.Chill)
			end
		end
		finish(projectile, hitPosition, travel.Unit)
		return
	end

	projectile.Age = nextAge
	projectile.Position = nextPosition
	if (nextPosition - projectile.Origin).Magnitude >= def.MaxRange then
		if def.ExplodeOnExpire then
			finish(projectile, nextPosition, travel.Unit)
		else
			-- Fizzle: end it without an explosion even if the spell has one.
			active[projectile.Id] = nil
			local payload: Types.ProjectileEndedPayload = { Id = projectile.Id, Position = nextPosition, Exploded = false }
			endedRemote:FireAllClients(payload)
		end
	end
end

function Projectiles.start()
	if started then
		return
	end
	started = true
	spawnedRemote = Net.event("ProjectileSpawned")
	endedRemote = Net.event("ProjectileEnded")
	RunService.Heartbeat:Connect(function(dt: number)
		for _, projectile in active do
			step(projectile, dt)
		end
	end)
end

-- Launches `spell` from `origin` along unit `direction`.
function Projectiles.spawn(spell: SpellDef, source: DamageSource, origin: Vector3, direction: Vector3, castId: number)
	local def = spell.Projectile
	assert(def, `[Projectiles] {spell.Id} has no Projectile config`)
	nextId += 1

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if source.AttackerCharacter then { source.AttackerCharacter } else {}

	local velocity = direction * def.Speed
	local projectile: Projectile = {
		Id = nextId,
		Spell = spell,
		Def = def,
		Source = source,
		Origin = origin,
		Velocity = velocity,
		Position = origin,
		Age = 0,
		Params = params,
	}
	active[nextId] = projectile

	local payload: Types.ProjectileSpawnedPayload = {
		Id = nextId,
		SpellId = spell.Id,
		CasterUserId = if source.Attacker then source.Attacker.UserId else 0,
		CastId = castId,
		Origin = origin,
		Velocity = velocity,
		SpawnTime = workspace:GetServerTimeNow(),
	}
	spawnedRemote:FireAllClients(payload)
end

-- Removes projectiles fired by a player who left, so they can't hit after the
-- attacker is gone (their source would point at a destroyed character).
Players.PlayerRemoving:Connect(function(player: Player)
	for id, projectile in active do
		if projectile.Source.Attacker == player then
			active[id] = nil
		end
	end
end)

return Projectiles
