--!strict
-- PC controls and camera feel (design doc: Controls (PC)).
-- WASD and Space are Roblox's default movement/jump and aren't rebound here.

local Controls = {}

-- DOC: keys 1-4 cast the spell in that slot at the crosshair.
Controls.CastKeys = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
} :: { Enum.KeyCode }

-- GUESS (milestone 7): key 5 casts the Spell Page readied in your bag.
Controls.PageCastKey = Enum.KeyCode.Five

Controls.Interact = Enum.KeyCode.F -- DOC: loot, revive, channel (later milestones)
Controls.ToggleBag = Enum.KeyCode.Tab -- DOC: bag (milestone 4)

-- Over-the-shoulder camera. All GUESS values, tune by feel.
Controls.Camera = {
	ShoulderOffset = Vector3.new(2.25, 0.6, 0), -- right, up from the focus point
	Distance = 9, -- studs behind the focus point
	FocusHeight = 1.8, -- studs above HumanoidRootPart
	FieldOfView = 70,
	MouseSensitivity = 0.0035, -- radians per pixel of mouse movement
	MinPitch = math.rad(-70),
	MaxPitch = math.rad(70),
	CollisionPadding = 0.5, -- studs kept between the camera and walls
	AimRayLength = 1000, -- studs the crosshair ray reaches
}

return Controls
