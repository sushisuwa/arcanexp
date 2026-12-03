# Visuals (art direction pass)

Jalen's call (2026-12-03): keep the Roblox look, but with more detail than greybox in the
spells, the wizard's gear and the ruin. Direction: chunky part-built shapes with layered trim,
built-in particle textures, warm torchlight against cool arcane glow, and a dim, hazy ruin.
Every number lives in `Shared/Config/Visuals.luau`. Nothing here changes gameplay.

## Spells (client, `Client/Vfx`)

- `Vfx.luau`: projectiles are a bright core inside a translucent shell, with a light-emitting
  Trail, particles and a PointLight. Arcane Bolt (and the Wisp's bolt) sparkle; the Fireball has
  no solid ball: a white-hot heart inside a flickering head of flame, with tongues of fire peeling
  off behind it in world space (they stream back and curl upward), Roblox's own Fire on top, smoke,
  embers and a flickering light (no trail beam, which read as a solid tube) (numbers in `Visuals.Spells.Flames`). Impacts flash, throw sparks and leave a ring on the surface hit.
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
crates get welded iron bands; low walls get capstones; bookshelves get boards, posts, a crown and
rows of mixed book spines (a few leaning, gilt bands on the tall ones); the reading table gets a
tabletop, an open book, a scroll and candles; vault pedestals get a stepped base, brass band and a
velvet cushion; standing stones get glowing runes on every face, a capstone and stones at the foot;
rubble piles get scattered chunks; the Sanctum dais gets a step, brass edging, a rune circle and
candles. `Visuals.Rooms.Templates` adds extras per template: `Chamber_Pillars` (two braziers, a
rune circle, candles), `Vault_Pedestals` (two braziers, candles) and `Waystone_Circle` (a rune
circle round the Waystone).

Gameplay rules: dressing parts are CanCollide/CanQuery/CanTouch false, so they never block
shots, line of sight, pathing, pickups or Blink. The exceptions are the ceiling (spells aimed
up now stop on it), the corner columns and the brazier stands, which are solid like walls.
Everything sits inside the room Model, so the Unraveling tints and drops it with the room.

## Animation (client, `WizardAnimController`)

Code-driven, no animation assets. Every Stepped, after Roblox's own walk/idle animation has posed
the rig, joint rotations from `Visuals.Animations` are applied to each Motor6D's Transform:

- Hold (always on): the right arm bent to carry the staff, added on top of the walk cycle.
- Casts: Arcane Bolt thrusts the staff straight at what it's aiming at (the shoulder is solved
  each frame from the cast's aim direction, with the elbow and wrist from `AimGrip`), Fireball is
  a backhand (staff brought across to the left shoulder, then swept wide to the right, slinging
  the fire), Blink lunges with the arms swept back, Ward raises the staff and free hand. A cast pose takes over the
  joints it names while it plays, then eases back. Triggered by `Vfx.Cast` (every wizard, every
  client), which now also carries the spell id and, for projectiles, the aim direction.
- Wind-up: a projectile spell with `CastDelay` (Config/Spells; Fireball 0.38 s) starts its
  animation at the cast and launches when the swing passes the front. The server spends mana and
  cooldown at the cast, tells other clients through `SpellEffect` so their animation starts too,
  and launches after the delay unless the caster died, ragdolled or went down (then the caster
  gets a `CastResult` refusal and drops its predicted ball). Retime `Casts.Fireball` and
  `CastDelay` together.
- Flinch: a short recoil added on top whenever the character loses health.

Ragdolled (`Ragdolled` attribute) and dead characters are left to physics. R6 rigs only get the
shoulder pitch. Turn off with `Animations.Enabled`.

## Lighting (client, `LightingController`)

While the camera is in the ruin, Lighting tweens to `Visuals.RuinLighting`: dim violet ambient,
light haze (Atmosphere), a little contrast, and bloom so neon runes and spells glow. Above the
ruin (lobby/Tower) the place's own lighting is restored. The server's Lighting is never changed.

## Next

Give enemies the same treatment, and tune the look after Jalen's feedback.
