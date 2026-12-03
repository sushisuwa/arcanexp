--!strict
-- Moves a character between the Tower and the ruin safely. StreamingEnabled is on,
-- so the destination is streamed in first and the character is held still for a
-- moment; otherwise it can land before the floor exists and fall through.

local Teleport = {}

local HOLD_TIME = 0.5

function Teleport.character(player: Player, destination: CFrame): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (character and root and root:IsA("BasePart")) then
		return false
	end
	pcall(function()
		player:RequestStreamAroundAsync(destination.Position, 5)
	end)
	if not root.Parent then
		return false
	end
	root.Anchored = true
	character:PivotTo(destination)
	root.AssemblyLinearVelocity = Vector3.zero
	task.wait(HOLD_TIME)
	if root.Parent then
		root.Anchored = false
	end
	return true
end

-- Teleports several players at once and returns when all have landed.
function Teleport.many(moves: { { player: Player, destination: CFrame } })
	local pending = #moves
	for _, move in moves do
		task.spawn(function()
			pcall(Teleport.character, move.player, move.destination)
			pending -= 1
		end)
	end
	local deadline = os.clock() + 10
	while pending > 0 and os.clock() < deadline do
		task.wait()
	end
end

return Teleport
