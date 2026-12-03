--!strict
--[[
	Ornament: decorative borders for the UI, drawn from GUI primitives (no images), in the
	look Theme.luau picks.

	- Ornament.panel(frame, opts): framed panel. Outer dark edge, an inner metal border,
	  and corner pieces (gold diamonds, iron rivets or rune brackets).
	- Ornament.button(button, kind): bevelled button with a metal edge.
	- Ornament.bar(track): framed health/mana/progress track with end caps.
	- Ornament.divider(parent): a thin rule with a centre ornament under headers.
	- Ornament.slot(frame) / Ornament.badge / Ornament.spellIcon: ability slots.
	- Ornament.title(label) / Ornament.body(label) / Ornament.bold(label): theme fonts.

	Decorations live in a Folder named "Ornament" inside the frame. GuiObjects inside a
	Folder are drawn but ignored by UIListLayout/UIGridLayout, so decorating a frame with a
	layout doesn't push its content around. The overlay undoes the frame's UIPadding so
	borders sit on the real edge.
]]

local Theme = require(script.Parent.Theme)

local Ornament = {}

local C = Theme.Colors
local P = Theme.Preset

local OVERLAY_Z = 30

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

local function gradient3(a: Color3, b: Color3, c: Color3, rotation: number, parent: Instance): UIGradient
	return new("UIGradient", {
		Name = "Metal",
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, a),
			ColorSequenceKeypoint.new(0.5, b),
			ColorSequenceKeypoint.new(1, c),
		}),
		Rotation = rotation,
	}, parent)
end

local function metal(parent: Instance, rotation: number): UIGradient
	return gradient3(C.AccentLight, C.Accent, C.AccentDark, rotation, parent)
end

-- A top-lit shading gradient. It multiplies BackgroundColor3, so code that recolours a
-- frame later (rarity, danger, selected) still works.
local function shade(frame: GuiObject, strength: number?)
	if frame:FindFirstChild("Shade") then
		return
	end
	local low = 1 - (strength or 0.45)
	new("UIGradient", {
		Name = "Shade",
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.new(low, low, low)),
		Rotation = 90,
	}, frame)
end

local function setCorner(frame: GuiObject, radius: number)
	local c = frame:FindFirstChildOfClass("UICorner")
	if not c then
		c = new("UICorner", {}, frame)
	end
	(c :: UICorner).CornerRadius = UDim.new(0, radius)
end

local function outerStroke(frame: GuiObject): UIStroke
	local stroke = frame:FindFirstChildOfClass("UIStroke")
	if not stroke then
		stroke = new("UIStroke", { Name = "Edge" }, frame)
	end
	local s = stroke :: UIStroke
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	return s
end

-- The Folder + Frame that holds a frame's decorations, sized to the frame's full edge.
local function overlay(frame: GuiObject, z: number?): Frame
	local folder = frame:FindFirstChild("Ornament")
	if not folder then
		folder = new("Folder", { Name = "Ornament" }, frame)
	end
	local existing = (folder :: Folder):FindFirstChild("Overlay")
	if existing then
		return existing :: Frame
	end
	local o: Frame = new("Frame", {
		Name = "Overlay",
		BackgroundTransparency = 1,
		ZIndex = z or OVERLAY_Z,
		Active = false,
	}, folder)
	local function fit()
		local pad = frame:FindFirstChildOfClass("UIPadding")
		local l = if pad then pad.PaddingLeft.Offset else 0
		local r = if pad then pad.PaddingRight.Offset else 0
		local t = if pad then pad.PaddingTop.Offset else 0
		local b = if pad then pad.PaddingBottom.Offset else 0
		o.Position = UDim2.fromOffset(-l, -t)
		o.Size = UDim2.new(1, l + r, 1, t + b)
	end
	fit()
	frame.ChildAdded:Connect(function(child)
		if child:IsA("UIPadding") then
			fit()
		end
	end)
	return o
end

local function diamond(parent: Instance, size: number, position: UDim2, z: number, color: Color3?): Frame
	local d: Frame = new("Frame", {
		Name = "Diamond",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = UDim2.fromOffset(size, size),
		Rotation = 45,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = z,
	}, parent)
	new("UIStroke", { Color = C.Edge, Thickness = if size >= 8 then 1.5 else 1 }, d)
	if color then
		d.BackgroundColor3 = color
	else
		metal(d, 90)
	end
	return d
end

local function rivet(parent: Instance, size: number, position: UDim2, anchor: Vector2, z: number): Frame
	local r: Frame = new("Frame", {
		Name = "Rivet",
		AnchorPoint = anchor,
		Position = position,
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = z,
	}, parent)
	new("UICorner", { CornerRadius = UDim.new(1, 0) }, r)
	new("UIStroke", { Color = C.Edge, Thickness = 1 }, r)
	gradient3(Color3.fromRGB(225, 220, 205), Color3.fromRGB(135, 130, 120), Color3.fromRGB(60, 58, 54), 60, r)
	return r
end

local CORNERS = { Vector2.new(0, 0), Vector2.new(1, 0), Vector2.new(0, 1), Vector2.new(1, 1) }

local function cornerPieces(o: Frame, inset: number, small: boolean, z: number)
	for _, c in CORNERS do
		local sx = if c.X == 0 then 1 else -1
		local sy = if c.Y == 0 then 1 else -1
		if P.Corner == "Diamond" then
			diamond(o, if small then 7 else 11, UDim2.new(c.X, sx * inset, c.Y, sy * inset), z)
		elseif P.Corner == "Rivet" then
			local size = if small then 6 else 9
			rivet(o, size, UDim2.new(c.X, sx * (inset - 2), c.Y, sy * (inset - 2)), c, z)
		else
			local len = if small then 8 else 16
			local x = sx * (inset - 2)
			local y = sy * (inset - 2)
			new("Frame", { Name = "Bracket", AnchorPoint = c, Position = UDim2.new(c.X, x, c.Y, y), Size = UDim2.fromOffset(len, 2), BackgroundColor3 = C.AccentLight, BorderSizePixel = 0, ZIndex = z }, o)
			new("Frame", { Name = "Bracket", AnchorPoint = c, Position = UDim2.new(c.X, x, c.Y, y), Size = UDim2.fromOffset(2, len), BackgroundColor3 = C.AccentLight, BorderSizePixel = 0, ZIndex = z }, o)
			if not small then
				local reach = len + 5
				new("Frame", { Name = "Rune", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(c.X, x + sx * reach, c.Y, y + sy), Size = UDim2.fromOffset(4, 4), Rotation = 45, BackgroundColor3 = C.Accent, BorderSizePixel = 0, ZIndex = z }, o)
				new("Frame", { Name = "Rune", AnchorPoint = Vector2.new(0.5, 0.5), Position = UDim2.new(c.X, x + sx, c.Y, y + sy * reach), Size = UDim2.fromOffset(4, 4), Rotation = 45, BackgroundColor3 = C.Accent, BorderSizePixel = 0, ZIndex = z }, o)
			end
		end
	end
end

export type PanelOptions = {
	Small: boolean?, -- thinner border and smaller corner pieces (chips, rows, item slots)
	Inset: number?, -- how far in the inner border sits (default 5, small 3)
	KeepStroke: boolean?, -- leave the frame's own UIStroke alone (rarity/selection edges)
	KeepFill: boolean?, -- don't add the shading gradient
	Corners: boolean?, -- corner pieces (default true)
	Radius: number?, -- override the outer corner radius
	ZIndex: number?,
}

-- Frames a panel. Returns the overlay frame that holds the decorations.
function Ornament.panel(frame: GuiObject, opts: PanelOptions?): Frame
	local o = opts or {}
	local small = o.Small == true
	local inset = o.Inset or (if small then 3 else 5)
	local radius = o.Radius or (if small then math.max(P.Radius - 2, 2) else P.Radius)
	setCorner(frame, radius)
	if not o.KeepFill then
		shade(frame, if small then 0.35 else 0.45)
	end
	if not o.KeepStroke then
		local s = outerStroke(frame)
		if P.Corner == "Rivet" then
			s.Color = Color3.new(1, 1, 1)
			s.Thickness = if small then 3 else 4
			if not s:FindFirstChild("Metal") then
				metal(s, 90)
			end
		else
			s.Color = C.Edge
			s.Thickness = 2
		end
	end
	local ov = overlay(frame, o.ZIndex)
	local z = ov.ZIndex
	local inner: Frame = new("Frame", {
		Name = "Border",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(inset, inset),
		Size = UDim2.new(1, -inset * 2, 1, -inset * 2),
		ZIndex = z,
	}, ov)
	new("UICorner", { CornerRadius = UDim.new(0, math.max(radius - inset + 2, 0)) }, inner)
	if P.Corner == "Diamond" then
		local s = new("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = if small then 1.5 else 2 }, inner)
		metal(s, 45)
	elseif P.Corner == "Rivet" then
		new("UIStroke", { Color = C.Edge, Thickness = 1.5, Transparency = 0.2 }, inner)
	else
		new("UIStroke", { Color = C.Accent, Thickness = 1, Transparency = 0.45 }, inner)
	end
	if o.Corners ~= false then
		cornerPieces(ov, inset, small, z + 1)
	end
	return ov
end

export type ButtonKind = "Primary" | "Danger" | "Plain"

-- A bevelled button with a metal edge. Kind sets the starting colour; code may recolour
-- BackgroundColor3 later and the bevel follows.
function Ornament.button(button: GuiObject, kind: ButtonKind?)
	local k = kind or "Primary"
	button.BackgroundColor3 = if k == "Danger" then C.Danger elseif k == "Plain" then C.Slot else C.Button
	button.BorderSizePixel = 0
	setCorner(button, math.max(P.Radius - 2, 2))
	shade(button, 0.4)
	local s = outerStroke(button)
	if P.Corner == "Bracket" then
		s.Color = C.Accent
		s.Thickness = 1
		s.Transparency = 0.2
	else
		s.Color = Color3.new(1, 1, 1)
		s.Thickness = if P.Corner == "Rivet" then 2 else 1.5
		if not s:FindFirstChild("Metal") then
			metal(s, 45)
		end
	end
	if button:IsA("TextButton") or button:IsA("TextLabel") then
		(button :: any).FontFace = Theme.Fonts.Bold
		;(button :: any).TextColor3 = C.Text
	end
end

-- Frames a bar's track (health, mana, channel, revive timers) with end caps.
function Ornament.bar(track: GuiObject)
	setCorner(track, if P.Corner == "Rivet" then 1 else 3)
	local s = outerStroke(track)
	if P.Corner == "Bracket" then
		s.Color = C.Accent
		s.Thickness = 1
		s.Transparency = 0.3
	else
		s.Color = Color3.new(1, 1, 1)
		s.Thickness = if P.Corner == "Rivet" then 3 else 1.5
		if not s:FindFirstChild("Metal") then
			metal(s, 90)
		end
	end
	local ov = overlay(track)
	local z = ov.ZIndex
	if P.Corner == "Diamond" then
		diamond(ov, 10, UDim2.new(0, 0, 0.5, 0), z)
		diamond(ov, 10, UDim2.new(1, 0, 0.5, 0), z)
	elseif P.Corner == "Bracket" then
		new("Frame", { Name = "Cap", AnchorPoint = Vector2.new(1, 0.5), Position = UDim2.new(0, -4, 0.5, 0), Size = UDim2.fromOffset(10, 2), BackgroundColor3 = C.AccentLight, BorderSizePixel = 0, ZIndex = z }, ov)
		new("Frame", { Name = "Cap", AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.new(1, 4, 0.5, 0), Size = UDim2.fromOffset(10, 2), BackgroundColor3 = C.AccentLight, BorderSizePixel = 0, ZIndex = z }, ov)
	end
end

-- Shading for a bar's fill, so it reads as a lit glass tube rather than a flat block.
function Ornament.fill(fill: GuiObject)
	shade(fill, 0.5)
end

-- A thin rule with a centre ornament. Returns a 12px-tall transparent frame that works
-- in a UIListLayout (set LayoutOrder) or placed by hand.
function Ornament.divider(parent: Instance, width: UDim?): Frame
	local holder: Frame = new("Frame", {
		Name = "Divider",
		BackgroundTransparency = 1,
		Size = UDim2.new(width or UDim.new(1, 0), UDim.new(0, 12)),
	}, parent)
	local line: Frame = new("Frame", {
		Name = "Line",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.9, 0, 0, if P.Corner == "Rivet" then 1 else 2),
		BackgroundColor3 = C.Accent,
		BorderSizePixel = 0,
	}, holder)
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, line)
	if P.Corner == "Rivet" then
		rivet(holder, 7, UDim2.fromScale(0.5, 0.5), Vector2.new(0.5, 0.5), 2)
	else
		diamond(holder, 8, UDim2.fromScale(0.5, 0.5), 2)
		diamond(holder, 4, UDim2.new(0.5, -14, 0.5, 0), 2)
		diamond(holder, 4, UDim2.new(0.5, 14, 0.5, 0), 2)
	end
	return holder
end

-- An ability slot frame: a small framed square, or a rune ring for the Runebound look.
function Ornament.slot(frame: GuiObject): Frame
	if P.SlotShape == "Ring" then
		setCorner(frame, 0)
		;(frame:FindFirstChildOfClass("UICorner") :: UICorner).CornerRadius = UDim.new(1, 0)
		shade(frame, 0.6)
		local s = outerStroke(frame)
		s.Color = C.Accent
		s.Thickness = 2
		local ov = overlay(frame)
		local z = ov.ZIndex
		local ring: Frame = new("Frame", {
			Name = "Ring",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -12, 1, -12),
			BackgroundTransparency = 1,
			ZIndex = z,
		}, ov)
		new("UICorner", { CornerRadius = UDim.new(1, 0) }, ring)
		new("UIStroke", { Color = C.Accent, Thickness = 1, Transparency = 0.4 }, ring)
		for k = 0, 7 do
			local a = k * math.pi / 4
			local size = if k % 2 == 0 then 5 else 3
			new("Frame", {
				Name = "Rune",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5 + math.sin(a) * 0.45, 0, 0.5 - math.cos(a) * 0.45, 0),
				Size = UDim2.fromOffset(size, size),
				Rotation = 45,
				BackgroundColor3 = C.AccentLight,
				BorderSizePixel = 0,
				ZIndex = z,
			}, ov)
		end
		return ov
	end
	frame.BackgroundColor3 = C.Slot
	return Ornament.panel(frame, { Small = true, Inset = 3 })
end

-- A key badge (the "1".."4" on ability slots). Returns its label.
function Ornament.badge(parent: Instance, value: string, position: UDim2, z: number?): TextLabel
	local zi = z or OVERLAY_Z + 5
	if P.Corner == "Rivet" then
		local b = rivet(parent, 18, position, Vector2.new(0.5, 0.5), zi)
		b.Name = "Badge"
		local g = b:FindFirstChild("Metal")
		if g then
			g:Destroy()
		end
		gradient3(Color3.fromRGB(110, 108, 102), Color3.fromRGB(70, 68, 64), Color3.fromRGB(40, 38, 36), 90, b)
	else
		local d = diamond(parent, 16, position, zi, C.Inset)
		d.Name = "Badge"
		local s = d:FindFirstChildOfClass("UIStroke")
		if s then
			s.Color = C.Accent
		end
	end
	local label: TextLabel = new("TextLabel", {
		Name = "Key",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = position,
		Size = UDim2.fromOffset(18, 18),
		FontFace = Theme.Fonts.Bold,
		Text = value,
		TextSize = 12,
		TextColor3 = C.AccentLight,
		ZIndex = zi + 1,
	}, parent)
	return label
end

-- A spell's icon tile: a gem in the spell's colour with its glyph or image.
-- Returns the tile; tile.Glyph is a TextLabel and tile.Picture an ImageLabel (one hidden).
function Ornament.spellIcon(parent: Instance, size: number, z: number?): Frame
	local zi = z or 4
	local tile: Frame = new("Frame", {
		Name = "Icon",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		ZIndex = zi,
	}, parent)
	new("UICorner", { CornerRadius = if P.SlotShape == "Ring" then UDim.new(1, 0) else UDim.new(0, 4) }, tile)
	new("UIGradient", { Name = "Gem", Rotation = 135 }, tile)
	new("TextLabel", {
		Name = "Glyph",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		FontFace = Theme.Fonts.Bold,
		TextSize = math.floor(size * 0.65),
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.4,
		ZIndex = zi + 1,
	}, tile)
	new("ImageLabel", {
		Name = "Picture",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		ZIndex = zi + 1,
	}, tile)
	tile.Visible = false
	return tile
end

-- Points a spell icon tile at a spell (or hides it with nil).
function Ornament.setSpellIcon(tile: Frame, spellId: string?, displayName: string?, color: Color3?)
	if not spellId then
		tile.Visible = false
		return
	end
	tile.Visible = true
	local base = color or C.Accent
	local gem = tile:FindFirstChild("Gem") :: UIGradient
	gem.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, base:Lerp(Color3.new(1, 1, 1), 0.35)),
		ColorSequenceKeypoint.new(0.5, base),
		ColorSequenceKeypoint.new(1, base:Lerp(Color3.new(0, 0, 0), 0.6)),
	})
	local icon = Theme.spellIcon(spellId, displayName)
	local glyph = tile:FindFirstChild("Glyph") :: TextLabel
	local picture = tile:FindFirstChild("Picture") :: ImageLabel
	glyph.Visible = icon.Glyph ~= nil
	glyph.Text = icon.Glyph or ""
	glyph.TextStrokeColor3 = base:Lerp(Color3.new(0, 0, 0), 0.5)
	picture.Visible = icon.Image ~= nil
	picture.Image = icon.Image or ""
	local scale = icon.ImageScale or 1
	picture.Size = UDim2.fromScale(scale, scale)
end

function Ornament.title(label: TextLabel | TextButton, color: Color3?)
	label.FontFace = Theme.Fonts.Title
	label.TextColor3 = color or C.Title
end

function Ornament.body(label: TextLabel | TextButton)
	label.FontFace = Theme.Fonts.Body
end

function Ornament.bold(label: TextLabel | TextButton)
	label.FontFace = Theme.Fonts.Bold
end

return Ornament
