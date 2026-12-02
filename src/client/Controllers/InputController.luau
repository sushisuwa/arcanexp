--!strict
-- Turns PC key presses into game actions. Other controllers listen to these
-- signals instead of reading keys themselves, so rebinding (and mobile
-- controls, post-MVP) only touches this file and Config/Controls.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Controls = require(ReplicatedStorage.Shared.Config.Controls)
local Signal = require(ReplicatedStorage.Shared.Signal)

local InputController = {
	Priority = -10, -- before controllers that connect to its signals
	CastSlot = Signal.new() :: Signal.Signal<number>,
	Interact = Signal.new() :: Signal.Signal<boolean>, -- true on press, false on release (hold F)
	ToggleBag = Signal.new() :: Signal.Signal<>,
}

function InputController:Start()
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if gameProcessed then
			return -- typing in chat, clicking a GUI button, etc.
		end
		local slot = table.find(Controls.CastKeys, input.KeyCode)
		if slot then
			InputController.CastSlot:Fire(slot)
		elseif input.KeyCode == Controls.Interact then
			InputController.Interact:Fire(true)
		elseif input.KeyCode == Controls.ToggleBag then
			InputController.ToggleBag:Fire()
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.KeyCode == Controls.Interact then
			InputController.Interact:Fire(false)
		end
	end)
end

return InputController
