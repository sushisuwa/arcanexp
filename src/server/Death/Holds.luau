--!strict
-- Server-side check for hold-F prompts (revive 4 s, tear a page 3 s). The client
-- runs the hold bar, so the server records when each player's hold began and
-- refuses a Triggered that came too soon (DeathRules.holdLongEnough).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DeathConfig = require(ReplicatedStorage.Shared.Config.Death)
local DeathRules = require(ReplicatedStorage.Shared.Death.DeathRules)

export type Tracker = {
	Began: { [Player]: number },
	Required: number,
}

local Holds = {}

function Holds.track(prompt: ProximityPrompt): Tracker
	local tracker: Tracker = { Began = {}, Required = prompt.HoldDuration }
	prompt.PromptButtonHoldBegan:Connect(function(player: Player)
		tracker.Began[player] = os.clock()
	end)
	return tracker
end

-- True (once) if `player` held the prompt long enough for this Triggered.
function Holds.consume(tracker: Tracker, player: Player): boolean
	local began = tracker.Began[player]
	tracker.Began[player] = nil
	return DeathRules.holdLongEnough(began, os.clock(), tracker.Required, DeathConfig.HoldSlack)
end

return Holds
