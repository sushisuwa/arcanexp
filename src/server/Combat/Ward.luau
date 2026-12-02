--!strict
-- Ward: a bubble shield that soaks up damage for a few seconds.
-- GUESS: the Ward is a personal damage shield (it absorbs damage dealt to the
-- caster) rather than a wall that physically stops other people's projectiles.
-- State is mirrored to character attributes so the HUD can show it:
--   WardHP (number), WardExpiresAt (server time)

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)

type WardDef = Types.WardDef
type SpellDef = Types.SpellDef

type ActiveWard = {
	Remaining: number,
	ExpiresAt: number,
	BlocksKnockback: boolean,
	Bubble: BasePart,
	Token: number,
}

local Ward = {}

local active: { [Model]: ActiveWard } = {}
local nextToken = 0

local function now(): number
	return workspace:GetServerTimeNow()
end

local function makeBubble(character: Model, def: WardDef, color: Color3): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return nil
	end
	local bubble = Instance.new("Part")
	bubble.Name = "WardBubble"
	bubble.Shape = Enum.PartType.Ball
	bubble.Size = Vector3.one * def.BubbleRadius * 2
	bubble.Material = Enum.Material.ForceField
	bubble.Color = color
	bubble.Transparency = 0.2
	bubble.CanCollide = false
	bubble.CanQuery = false -- spell raycasts pass through to the body inside
	bubble.CanTouch = false
	bubble.Massless = true
	bubble.CastShadow = false
	bubble.CFrame = root.CFrame
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = bubble
	weld.Parent = bubble
	bubble.Parent = character
	return bubble
end

local function publish(character: Model, ward: ActiveWard?)
	if ward then
		character:SetAttribute("WardHP", ward.Remaining)
		character:SetAttribute("WardExpiresAt", ward.ExpiresAt)
	else
		character:SetAttribute("WardHP", nil)
		character:SetAttribute("WardExpiresAt", nil)
	end
end

function Ward.clear(character: Model)
	local ward = active[character]
	if not ward then
		return
	end
	active[character] = nil
	ward.Bubble:Destroy()
	if character.Parent then
		publish(character, nil)
	end
end

-- Raises (or refreshes) the ward on a character.
function Ward.raise(character: Model, spell: SpellDef)
	local def = spell.Ward
	if not def then
		return
	end
	Ward.clear(character)
	local bubble = makeBubble(character, def, spell.Vfx.Color)
	if not bubble then
		return
	end
	nextToken += 1
	local token = nextToken
	local ward: ActiveWard = {
		Remaining = def.Absorb,
		ExpiresAt = now() + def.Duration,
		BlocksKnockback = def.BlocksKnockback,
		Bubble = bubble,
		Token = token,
	}
	active[character] = ward
	publish(character, ward)
	task.delay(def.Duration, function()
		local current = active[character]
		if current and current.Token == token then
			Ward.clear(character)
		end
	end)
end

function Ward.isActive(character: Model): boolean
	return active[character] ~= nil
end

function Ward.blocksKnockback(character: Model): boolean
	local ward = active[character]
	return ward ~= nil and ward.BlocksKnockback
end

-- Soaks up as much of `amount` as the ward has left. Returns the damage that
-- gets through. Pops the ward when it runs out.
function Ward.absorb(character: Model, amount: number): number
	local ward = active[character]
	if not ward or amount <= 0 then
		return amount
	end
	local soaked = math.min(ward.Remaining, amount)
	ward.Remaining -= soaked
	if ward.Remaining <= 0 then
		Ward.clear(character)
	else
		publish(character, ward)
	end
	return amount - soaked
end

return Ward
