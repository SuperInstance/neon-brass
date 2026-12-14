# Art direction (#49)

What the look-dev pass settled on, for anyone adding content. The technical side (switches, shaders, cost) is in [rendering.md](rendering.md). Frames: `docs/screens/lookdev/`.

## The idea in one line

A steampunk city at night, drawn like an inked illustration: a near-black, almost colourless street; light only where something makes it; neon and team colour as the only saturated things on screen.

## Value rules

1. **The street is the darkest large shape.** Unlit asphalt sits around 5-10% display brightness, neutral (no violet or blue cast). Sidewalks are one step lighter, roofs one step darker than their walls.
2. **Light has a source.** Brightness on the ground comes from a lamp, a sign, a vent, a building, a brass node or an explosion. No ambient glow, no self-lit road paint or kerbs.
3. **Contact is dark.** Ground darkens against walls and under units; walls darken toward the street. Nothing floats.
   Status: started. Tiling asphalt and sett detail maps from `docs/concept/ground_road.jpg` / `ground_cobble.jpg` are in the ground shader; tram rails, painted decals and stains are still open.
4. **Three value bands.** Dark base (street, roofs, walls), mid (light pools, lit walls, unit bodies), bright (neon, windows, muzzle flashes, team rings). Bloom is reserved for the bright band.
   Status: done for seven lettered signs cut from `docs/concept/neon_signs.jpg` (Look feature `signs`). Shaped glyph signs are still open.
5. **Ink holds the shapes.** Every silhouette gets a thin dark line, so simple models read as drawn objects and stay legible on a dark ground.
   Status: two faction portraits are processed (`game/assets/ui/neon_brass_concept/`, manifest ids `ui.portrait.*`) but not wired into the HUD yet; unit cards are still open.

## Palette

| Role | Colour | Use |
|---|---|---|
| Street | neutral charcoal, `#262629` to `#2f3033` albedo | asphalt, setts; never tinted |
| Stone | warm grey `#3c3a39` | sidewalks, plinths |
| Brass | `#c7944a` / dark `#6b4d24` | manholes, grates, kerb strips, pipes, tanks, trims: the steampunk material, always metallic, never emissive |
| Iron | `#292b33` | lamp posts, grate slots, debris |
| Lamp light | warm `#ffcc94` | street lamps, city windows (amber `#ff943d` to `#ffcc80`), vents |
| Hackers | cyan `#26f2ff` | team rings, trims, pools, lasers |
| Suits | magenta `#ff389e` | team rings, trims, pools |
| Sign neon | cyan, magenta, orange, amber tubes; two unlit painted plates | painted street signs on facades, each with its own pool (plates get a dim warm one) |
| Haze / mist | deep teal `#1a2430` | distance fog, low mist |
| Fire | orange `#ff8c26` to white core | explosions, embers in fresh scorch marks |

Saturation budget: the base (street, walls, roofs, haze) stays under about 15% saturation; the grade removes colour from the darks and leaves the brights alone. If a new surface is both large and saturated, it is wrong.

## Faction identity

- **Hackers (cyan):** scavenged and improvised. Copper and patched brass, exposed cable, mismatched plates, antennas, CRT glow. Low, sprawling silhouettes; many small lights. Their light is cool and flickers. Units are light and fast-looking, with asymmetric kit.
- **Suits (magenta):** corporate and uniform. Dark glass, polished steel, clean brass inlay, logos, drones. Tall, symmetrical silhouettes; few, large, steady lights. Units are heavy, armoured, identical.
- **Team colour** is carried by the unit itself (rim light, painted panels, emissive accents) and by a thin ring on the ground. Faction is carried by shape and material. In mirror matches only the hue differs, so team colour must never be the only cue for what a thing is.
- **Neutral city:** grey-brown masonry, brass bands, amber windows. It never uses pure cyan or magenta at team-ring brightness.

## What code cannot fix: where new assets would add the most

Ordered by how much each would lift the frame. Each has one concept-art prompt for a later phase (only if image generation is approved for that step; generated assets must be logged in `ASSETS.md`).

1. **Bespoke unit models (worker, infantry, tank per faction).** The Kenney Mini Characters are cube-headed toys; ink and rim light make them readable, not characterful, and the two factions differ mainly by tint.
   Prompt: "Concept sheet, three-quarter top-down RTS view, steampunk-cyberpunk infantry unit, two factions side by side: a scavenger hacker in patched copper armour with cable bundles, antenna backpack and a cyan CRT visor; a corporate enforcer in polished dark steel plate with brass inlay and a single magenta visor strip. Chunky readable silhouette at 64 px tall, thick ink outlines, flat cel shading with two value steps, neutral dark background, front / side / top views, no text."

2. **Faction buildings (HQ, barracks, factory per faction).** Current buildings are kit sheds on a plinth with a neon outline; the roofs are large flat shapes that dominate the top-down view.
   Prompt: "Concept art, top-down three-quarter view of a steampunk factory building for an RTS at night, footprint 3x3 tiles, roof is the hero: riveted brass boiler domes, sawtooth skylights glowing amber, copper pipe runs, two smokestacks venting steam, a small magenta neon corporate logo on one wall, dark iron walls, thick ink outlines, painted grime, muted palette with brass and one neon accent, plain dark asphalt ground, no text."

3. **Painted ground set (asphalt, setts, tram rails, manholes, decals).** The procedural street is clean and varied but still reads as generated; hand-painted wear, tram rails, drain covers, road paint and oil stains would give it history.
   Prompt: "Seamless tileable top-down texture, wet night-city asphalt meeting worn granite setts, embedded brass tram rail, faded dashed amber lane paint, oil stains and tyre marks, hand-painted illustration style with visible brushwork and ink line accents, near-black neutral greys with dull brass, even flat lighting with no baked shadows or highlights, 1024x1024."

4. **Neon signage sprites.** Signs are plain glowing boxes. Shaped tube signs (gears, kettles, arrows, glyphs) would make each block distinct.
   Prompt: "Sprite sheet of twelve neon tube signs on pure black, steampunk night city: a gear, a steaming kettle, a pocket watch, a wrench, an eye, an arrow, a bottle, abstract glyph lettering; single-colour tubes in cyan, magenta, amber, violet and lime with soft glow, dark mounting brackets barely visible, front-on orthographic, evenly spaced grid, no real words."

5. **Faction portraits and unit cards (HUD).** The HUD has no faces; a portrait per faction (and per unit type) would carry the fiction the 3D view cannot at this scale.
   Prompt: "Two character portraits for a game HUD, bust framing, inked anime-influenced illustration with flat cel shading: a young hacker with welding goggles pushed up, copper-wire braids and a cyan screen glow on one cheek; a corporate security director in a high-collared dark suit with a brass lapel gear and magenta rim light. Dark teal background, strong rim light in the faction colour, square format, no text."

6. **Prop kit (street furniture).** Steam pipes, valve wheels, boilers, crates, parked steam cars, awnings: mid-scale objects between "street" and "building" so blocks stop looking empty.
   Prompt: "Prop sheet, three-quarter top-down view, steampunk street furniture for a night-city RTS: brass valve wheel on a standpipe, riveted boiler tank, stacked crates with stencil marks, gas street lamp, steam car, fire hydrant, pipe elbow bundle, market awning. Thick ink outlines, flat cel shading, muted iron and brass palette, each prop isolated on plain dark grey, consistent scale, no text."
