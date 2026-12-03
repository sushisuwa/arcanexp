# UI look (fonts and borders)

Jalen asked (2026-12-03) for a UI that doesn't look "vibe coded": a better font and
decorative borders on most panels and on the ability icons.

## Where it lives

- `src/shared/UI/Theme.luau`: fonts, colours and border style. `PRESET` picks one of
  three looks mocked in Studio:
  - `Gilded`: Fondamento headers, Merriweather body, plum panels, gold double
    frame with diamond corner studs, square ability slots.
  - `Stone`: Grenze Gotisch headers, Garamond-style body (Guru), grey stone panels with a
    bevelled edge and iron rivets.
  - `Runebound` (default, Jalen's pick 2026-12-03): Accanthis serif headers, Merriweather body, dark panels with violet
    corner brackets, round rune-ringed ability slots.
- `src/shared/UI/Ornament.luau`: draws the borders from GUI primitives (no uploaded
  images): `panel`, `button`, `bar`, `fill`, `divider`, `slot`, `badge`, `spellIcon`,
  `title`.

Only Roblox's built-in font families (`rbxasset://fonts/families/*.json`) are used, so
nothing needs uploading or moderation. Families like Cinzel or EB Garamond are not built
in. Most Unicode symbols render as boxes in Roblox fonts, so spell icons use the few that
work (ϟ ❄ ◈) or built-in particle textures (Fireball, Blink).

## Rules for new UI

- Use `Theme.Fonts.Title` for headers and big numbers, `Theme.Fonts.Bold` for labels and
  buttons, `Theme.Fonts.Body` for descriptions. Don't use `Enum.Font` directly.
- Frame a panel with `Ornament.panel(frame)` after adding its UIPadding. Use
  `{ Small = true }` for chips, rows and slots; `KeepStroke = true` when the outer edge
  carries meaning (rarity, tier, selection); `Corners = false` on small grid cells.
- Decorations go in a Folder named `Ornament` inside the frame. Layouts ignore GuiObjects
  inside a Folder, so framing a UIListLayout panel doesn't move its content.
- A frame can hold only one UIStroke. Code that recolours an edge should reuse the
  existing stroke (see `stroke()` in TowerUIController).
- Buttons: `Ornament.button(b, "Primary" | "Danger" | "Plain")`. The shading gradient
  multiplies `BackgroundColor3`, so recolouring a button later still works.
