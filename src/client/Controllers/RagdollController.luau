--!strict
-- Mirrors the server's "Ragdolled" attribute onto my own Humanoid's state.
-- The server builds the joints and owns the body's physics while ragdolled;
-- this keeps my client from trying to stand up mid-flight and makes it get up
-- cleanly when control returns.

local Players = game:GetService("Players")

local player = Players.LocalPlayer

local RagdollController = {
	Priority = 0,
}

local function bind(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end
	local function apply()
		if humanoid.Health <= 0 then
			return
		end
		if character:GetAttribute("Ragdolled") == true then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, false)
			humanoid:ChangeState(Enum.HumanoidStateType.Physics)
		else
			humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end
	character:GetAttributeChangedSignal("Ragdolled"):Connect(apply)
	if character:GetAttribute("Ragdolled") == true then
		apply()
	end
end

function RagdollController:Start()
	player.CharacterAdded:Connect(bind)
	if player.Character then
		task.spawn(bind, player.Character)
	end
end

return RagdollController
