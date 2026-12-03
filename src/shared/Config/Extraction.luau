--!strict
-- Extraction (design doc: Extraction). DOC = from the design doc; GUESS = tune me.

local MatchTypes = require(script.Parent.Parent.MatchTypes)

type ExitDef = MatchTypes.ExitDef

local Extraction = {}

Extraction.Exits = {
	Waystone = {
		Kind = "Waystone",
		DisplayName = "Waystone",
		Channel = 10, -- DOC
		BeamColor = Color3.fromRGB(110, 220, 255),
	},
	RiftScroll = {
		Kind = "RiftScroll",
		DisplayName = "Rift Scroll",
		Channel = 15, -- DOC
		BeamColor = Color3.fromRGB(200, 110, 255),
	},
	FinalPortal = {
		Kind = "FinalPortal",
		DisplayName = "Final Portal",
		Channel = 5, -- DOC
		BeamColor = Color3.fromRGB(255, 200, 120),
	},
} :: { [string]: ExitDef }

Extraction.MoveCancelDistance = 2 -- DOC: moving more than 2 studs cancels the channel
Extraction.PortalOpenTime = 3 -- DOC: the portal stays open 3 s after the channel completes
Extraction.SquadRadius = 8 -- DOC: squadmates within 8 studs extract with you
Extraction.BeamVisibleRange = 150 -- DOC: the beam is visible to every player within 150 studs

-- GUESS: "Hold F at the exit to start" = hold F briefly on the prompt; after that you
-- don't need to keep holding, you just stand still until the channel completes.
Extraction.PromptHoldDuration = 0.5
Extraction.PromptDistance = 10 -- studs from the Waystone / portal spot
Extraction.MoveSlack = 0.35 -- GUESS: studs forgiven for physics jitter on top of the 2
Extraction.CheckInterval = 0.1 -- seconds between cancel checks
-- GUESS: a cancelled Rift Scroll channel keeps the scroll; it is consumed when the channel completes.
Extraction.ScrollConsumedOnCancel = false

Extraction.Beam = {
	Height = 320, -- GUESS: studs; the ruin's walls are 24, so this clears everything
	Width = 3,
	GlowWidth = 9,
	LightRange = 40,
}

function Extraction.exit(kind: string): ExitDef?
	return Extraction.Exits[kind]
end

return Extraction
