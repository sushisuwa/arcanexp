--!strict
--[[
	Theme: the look shared by every panel, card, bar and ability slot.

	Three presets were mocked in Studio for Jalen (2026-12-03):
	- "Gilded"   Gilded Tome: Fondamento headers, Merriweather body, plum panels with
	             gold double frames and diamond corner studs.
	- "Stone"    Carved Stone: Grenze Gotisch headers, Garamond-style body, grey stone
	             panels with bevelled edges and iron rivets.
	- "Runebound" Runebound: classic serif caps headers, Merriweather body, dark panels
	             with violet corner brackets and round rune-ringed ability slots.

	Change PRESET to switch the whole game's UI. Only Roblox's built-in font families are
	used (rbxasset://fonts/families/*), so nothing needs uploading or moderation.
	Ornament.luau draws the borders from these numbers.
]]

export type CornerStyle = "Diamond" | "Rivet" | "Bracket"
export type SlotShape = "Square" | "Ring"
export type PresetId = "Gilded" | "Stone" | "Runebound"

export type Fonts = {
	Title: Font, -- headers, big numbers, card titles
	Body: Font, -- descriptions and hints
	Bold: Font, -- labels, buttons, values
}

export type Colors = {
	Panel: Color3, -- main panel fill
	Inset: Color3, -- sections and wells inside a panel
	Slot: Color3, -- item and spell slots
	Edge: Color3, -- dark outer edge around frames
	Accent: Color3, -- the border metal (gold, stone, rune light)
	AccentLight: Color3,
	AccentDark: Color3,
	Title: Color3, -- header text
	Text: Color3,
	Dim: Color3,
	Button: Color3,
	Danger: Color3,
	Rivet: Color3, -- studs, rivets and badges
}

export type Preset = {
	Name: string,
	Fonts: Fonts,
	Colors: Colors,
	Corner: CornerStyle,
	Radius: number, -- outer corner radius in pixels
	SlotShape: SlotShape,
}

local PRESET: PresetId = "Runebound"

local function family(name: string, weight: Enum.FontWeight?): Font
	return Font.new(`rbxasset://fonts/families/{name}.json`, weight or Enum.FontWeight.Regular)
end

local PRESETS: { [PresetId]: Preset } = {
	Gilded = {
		Name = "Gilded Tome",
		Fonts = {
			Title = family("Fondamento"),
			Body = family("Merriweather"),
			Bold = family("Merriweather", Enum.FontWeight.Bold),
		},
		Colors = {
			Panel = Color3.fromRGB(38, 28, 50),
			Inset = Color3.fromRGB(24, 18, 32),
			Slot = Color3.fromRGB(30, 22, 40),
			Edge = Color3.fromRGB(12, 8, 16),
			Accent = Color3.fromRGB(214, 174, 96),
			AccentLight = Color3.fromRGB(255, 232, 170),
			AccentDark = Color3.fromRGB(140, 100, 45),
			Title = Color3.fromRGB(255, 226, 160),
			Text = Color3.fromRGB(240, 230, 212),
			Dim = Color3.fromRGB(180, 166, 150),
			Button = Color3.fromRGB(104, 64, 40),
			Danger = Color3.fromRGB(116, 38, 40),
			Rivet = Color3.fromRGB(214, 174, 96),
		},
		Corner = "Diamond",
		Radius = 6,
		SlotShape = "Square",
	},
	Stone = {
		Name = "Carved Stone",
		Fonts = {
			Title = family("GrenzeGotisch", Enum.FontWeight.SemiBold),
			Body = family("Guru"),
			Bold = family("Guru", Enum.FontWeight.Bold),
		},
		Colors = {
			Panel = Color3.fromRGB(52, 52, 56),
			Inset = Color3.fromRGB(34, 34, 38),
			Slot = Color3.fromRGB(40, 40, 44),
			Edge = Color3.fromRGB(18, 18, 20),
			Accent = Color3.fromRGB(150, 146, 136),
			AccentLight = Color3.fromRGB(205, 200, 188),
			AccentDark = Color3.fromRGB(70, 68, 64),
			Title = Color3.fromRGB(226, 220, 204),
			Text = Color3.fromRGB(232, 226, 212),
			Dim = Color3.fromRGB(170, 164, 152),
			Button = Color3.fromRGB(70, 70, 76),
			Danger = Color3.fromRGB(110, 44, 44),
			Rivet = Color3.fromRGB(160, 154, 142),
		},
		Corner = "Rivet",
		Radius = 2,
		SlotShape = "Square",
	},
	Runebound = {
		Name = "Runebound",
		Fonts = {
			Title = family("AccanthisADFStd", Enum.FontWeight.Bold),
			Body = family("Merriweather"),
			Bold = family("Merriweather", Enum.FontWeight.Bold),
		},
		Colors = {
			Panel = Color3.fromRGB(18, 18, 34),
			Inset = Color3.fromRGB(12, 12, 24),
			Slot = Color3.fromRGB(16, 16, 30),
			Edge = Color3.fromRGB(6, 6, 14),
			Accent = Color3.fromRGB(168, 130, 255),
			AccentLight = Color3.fromRGB(225, 205, 255),
			AccentDark = Color3.fromRGB(90, 60, 170),
			Title = Color3.fromRGB(225, 210, 255),
			Text = Color3.fromRGB(226, 222, 245),
			Dim = Color3.fromRGB(156, 152, 186),
			Button = Color3.fromRGB(56, 40, 120),
			Danger = Color3.fromRGB(110, 36, 60),
			Rivet = Color3.fromRGB(168, 130, 255),
		},
		Corner = "Bracket",
		Radius = 4,
		SlotShape = "Ring",
	},
}

-- What each spell's slot icon shows. Roblox fonts only carry a few symbols, so some
-- icons use built-in particle textures instead. Unknown spells show their initial.
export type SpellIcon = { Glyph: string?, Image: string?, ImageScale: number? }
local SPELL_ICONS: { [string]: SpellIcon } = {
	ArcaneBolt = { Glyph = "ϟ" },
	Fireball = { Image = "rbxasset://textures/particles/explosion01_core_main.dds", ImageScale = 1.5 },
	FrostLance = { Glyph = "❄" },
	Blink = { Image = "rbxasset://textures/particles/sparkles_main.dds", ImageScale = 1.3 },
	Ward = { Glyph = "◈" },
}

local active = PRESETS[PRESET]

local Theme = {
	PresetId = PRESET,
	Preset = active,
	Fonts = active.Fonts,
	Colors = active.Colors,
	Presets = PRESETS,
}

function Theme.spellIcon(spellId: string, displayName: string?): SpellIcon
	return SPELL_ICONS[spellId] or { Glyph = string.sub(displayName or spellId, 1, 1) }
end

return Theme
