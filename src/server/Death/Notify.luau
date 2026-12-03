--!strict
-- One-line notices to a single player (Net "DeathNotice"); the client shows them as toasts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = require(ReplicatedStorage.Shared.Net)
local DeathTypes = require(ReplicatedStorage.Shared.DeathTypes)

local remote = Net.event("DeathNotice")

local Notify = {}

function Notify.send(player: Player?, payload: DeathTypes.DeathNoticePayload)
	if player and player.Parent then
		remote:FireClient(player, payload)
	end
end

return Notify
