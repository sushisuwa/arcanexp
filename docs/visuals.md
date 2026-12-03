# Visuals (art direction pass)

Jalen's call (2026-12-03): keep the Roblox look, but with more detail than greybox in the
spells, the wizard's gear and the ruin. Direction: chunky part-built shapes with layered trim,
built-in particle textures, warm torchlight against cool arcane glow, and a dim, hazy ruin.
Every number lives in `Shared/Config/Visuals.luau`. Nothing here changes gameplay.

## Spells (client, `Client/Vfx`)

- `Vfx.luau`: projectiles are a bright core inside a translucent shell, with a light-emitting
  Trail, particles and a PointLight. Arcane Bolt (and the Wisp's bolt) sparkle; Fireball trails
  flames, smoke and embers. Impacts flash, throw sparks and leave a ring on the surface hit.
  The Fireball blast adds fire, smoke, embers, a ground shockwave, a scorch mark and a few stone
  chunks. Blink leaves an after-image, a rune circle at both ends and a fading beam. Ward casts
  draw a rune circle.
- `Particles.luau`: emitter, burst, flash and fade helpers.
- `Vfx.Cast` (a Signal) fires on every cast with the caster's UserId and the spell colour.
- `WardVfxController`: decorates the server's ForceField bubble on each client (surface sparkles,
  a rune ring at the feet, a ripple when it soaks a hit, shards when it breaks early).

## Wizard gear (client, `GearController`)

Built locally on every client for every character (R15 and R6), welded on, massless and
non-colliding. A staff in the right hand (held low and tipped forward so it never covers the
crosshair) whose crystal takes the colour of the last spell cast and flares on each cast, plus a
shoulder mantle, hood, cape with a brass hem and emblem, and a belt with a buckle, pouch and
spellbook. Robe colour is picked per player from `Gear.RobePalette`. Turn off with `Gear.Enabled`.

## Ruin (server, `Server/Ruin/RoomDressing.luau`)

`RoomBuilder` calls `RoomDressing.dress` for every room. Every room gets skirting, a cornice and
moulding, pilasters, corner columns, framed doorways with a glowing keystone rune (ring colour),
a ceiling with wooden beams, a darker floor border, two wall torches (Fire + PointLight) and a
banner on a solid wall. Props are dressed by kind: pillars get a plinth, base, neck and capital;
crates get welded iron bands; low walls get capstones. `Visuals.Rooms.Templates` adds extras per
template; so far only `Chamber_Pillars` (two braziers, a rune circle in the floor, candles).

Gameplay rules: dressing parts are CanCollide/CanQuery/CanTouch false, so they never block
shots, line of sight, pathing, pickups or Blink. The exceptions are the ceiling (spells aimed
up now stop on it), the corner columns and the brazier stands, which are solid like walls.
Everything sits inside the room Model, so the Unraveling tints and drops it with the room.

## Lighting (client, `LightingController`)

While the camera is in the ruin, Lighting tweens to `Visuals.RuinLighting`: dim violet ambient,
light haze (Atmosphere), a little contrast, and bloom so neon runes and spells glow. Above the
ruin (lobby/Tower) the place's own lighting is restored. The server's Lighting is never changed.

## Next

Dress the other templates (Library shelves of books, Vault pedestals and chests, Waystone
standing stones with runes, Sanctum hall), give enemies the same treatment, and tune the look
after Jalen's feedback.
