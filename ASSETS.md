# Third-party assets

Every file under `game/assets/` comes from a third party. None of it was made by us, and none of it is AI-generated. Only these licences are used: CC0, CC-BY, CC-BY-SA, MIT, Apache-2.0, and OFL for fonts. Each pack keeps its original licence/readme file next to its files. Each licence was checked on the asset's own download page (date checked: 2026-12-06).

Logical ids → files: `game/ui/art_manifest.json`. Check it with:
`godot --headless --path game -s res://assets/tools/check_manifest.gd`

## Credits text (shown verbatim on the in-game credits screen)

<!-- CREDITS-BEGIN -->
```
NEON BRASS — THIRD-PARTY ASSETS

Graphics
  Kenney (www.kenney.nl) — Sci-fi RTS, Top-down Shooter, Top-down Tanks Remastered,
  Particle Pack, Smoke Particles, UI Pack (Sci-Fi), Cursor Pack, Game Icons — CC0 1.0
  Particle Pack filter templates: Indigo Ray, Craig Nisbet, Zoltan Erdokovy, Heliagon,
  ThreeDee, Killst4r and Tim2501

Fonts
  Orbitron — Matt McInerney & The Orbitron Project Authors — SIL Open Font License 1.1
  Audiowide — Brian J. Bonislawsky (Astigmatic) — SIL Open Font License 1.1
  Share Tech Mono — Carrois Type Design, Ralph du Carrois — SIL Open Font License 1.1
  Kenney Future — Kenney (www.kenney.nl) — CC0 1.0

Sound effects
  Kenney (www.kenney.nl) — Sci-fi Sounds, Impact Sounds, Interface Sounds, UI Audio,
  Digital Audio, Voiceover Pack — CC0 1.0

Music
  Kenney (www.kenney.nl) — Music Jingles — CC0 1.0

Thank you to every artist who shares their work under open licences.
```
<!-- CREDITS-END -->

## Asset log

Paths are relative to `game/assets/`. One row per pack directory; every file in that directory comes from that pack and keeps its original file name.

| File path | Source URL | Author | Licence + licence URL | Attribution text | Notes |
|---|---|---|---|---|---|
| `units/kenney_scifi_rts/scifiUnit_*.png` (48) | https://kenney.nl/assets/sci-fi-rts | Kenney Vleugels (Kenney.nl) | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | "Sci-fi RTS by Kenney (kenney.nl), CC0" (optional) | 128 px Retina PNGs. Fixed 3/4 view, so they can't rotate. Kept as alternative units and icons. `License.txt` is included. |
| `buildings/kenney_scifi_rts/scifiStructure_*.png` (16) | https://kenney.nl/assets/sci-fi-rts | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | as above | HQ, barracks, factory, depot, turret, lamp, antenna. |
| `props/kenney_scifi_rts/scifiEnvironment_*.png` (20) | https://kenney.nl/assets/sci-fi-rts | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | as above | Orange ore rocks (05–07) are used as the brass nodes. |
| `units/kenney_topdown_shooter/*.png` (48) | https://kenney.nl/assets/top-down-shooter | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | "Top-down Shooter by Kenney (kenney.nl), CC0" (optional) | 8 characters × 6 poses. They face +X. Zombie dropped. |
| `terrain/kenney_topdown_shooter/tile_*.png` (127) | https://kenney.nl/assets/top-down-shooter | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | as above | Curated urban subset (asphalt, road markings, concrete, brick, grass, dirt, water, rooftops, debris) of 524 tiles. 64×64. |
| `units/kenney_topdown_tanks/*.png` | https://kenney.nl/assets/top-down-tanks-remastered | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | "Top-down Tanks Remastered by Kenney (kenney.nl), CC0" (optional) | Tank bodies and separate barrels (turrets), plus track decals. They face −Y. |
| `vfx/kenney_topdown_tanks/*.png` | https://kenney.nl/assets/top-down-tanks-remastered | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | as above | 5-frame explosion and smoke flipbooks, muzzle shots, bullets, oil spills. |
| `props/kenney_topdown_tanks/*.png` | https://kenney.nl/assets/top-down-tanks-remastered | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | as above | Crates, barrels, sandbags, barricades, fences, wires. |
| `vfx/kenney_particle_pack/*.png` (47) | https://kenney.nl/assets/particle-pack | Kenney Vleugels; filter templates by Indigo Ray, Craig Nisbet, Zoltan Erdokovy, Heliagon, ThreeDee, Killst4r, Tim2501 (per pack licence file) | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | 512 px greyscale-on-alpha particles: sparks, glow, flare, rings, muzzle, smoke, scorch, tracer, fire. The transparent variants were kept. |
| `vfx/kenney_smoke_particles/*.png` (36) | https://kenney.nl/assets/smoke-particles | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | 9 frames each of explosion, flash, white puff (steam) and black smoke. "Fart" set dropped. |
| `ui/kenney_ui_scifi/{grey,green,yellow,extra}/*.png` | https://kenney.nl/assets/ui-pack-sci-fi | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | Panels, buttons, bars and crosshairs. Green = Hackers, yellow = Suits, grey = neutral. Blue and red dropped. |
| `ui/kenney_cursors/*.png` (32) | https://kenney.nl/assets/cursor-pack | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | Outline 32 px cursors: pointer, target, hand, build, gather, edge-scroll, busy, forbidden. |
| `ui/kenney_game_icons/*.png` | https://kenney.nl/assets/game-icons | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | White 1x icon set (menu, media, settings, warning). |
| `fonts/kenney_fonts/Kenney Future*.ttf` | https://kenney.nl/assets/ui-pack-sci-fi (bundled font) | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | UI font that matches the panels. |
| `fonts/orbitron/Orbitron-wght.ttf` | https://github.com/google/fonts/tree/main/ofl/orbitron (upstream https://github.com/theleagueof/orbitron) | Matt McInerney / The Orbitron Project Authors | SIL OFL 1.1 — https://openfontlicense.org | "Orbitron, Copyright 2018 The Orbitron Project Authors, SIL OFL 1.1" | Display font. A variable font (wght 400–900). The file was renamed from `Orbitron[wght].ttf`; the font data is unmodified. `OFL.txt` is included. |
| `fonts/audiowide/Audiowide-Regular.ttf` | https://github.com/google/fonts/tree/main/ofl/audiowide | Brian J. Bonislawsky DBA Astigmatic (AOETI) | SIL OFL 1.1 — https://openfontlicense.org | "Audiowide, Copyright (c) 2012 Astigmatic, SIL OFL 1.1" | Alternative display font for titles and the logo. `OFL.txt` is included. |
| `fonts/sharetechmono/ShareTechMono-Regular.ttf` | https://github.com/google/fonts/tree/main/ofl/sharetechmono | Carrois Type Design, Ralph du Carrois | SIL OFL 1.1 — https://openfontlicense.org | "Share Tech Mono, Copyright (c) 2012 Carrois Type Design, SIL OFL 1.1" | Mono font for the thinking panel and logs. `OFL.txt` is included. |
| `audio/sfx/kenney_scifi_sounds/*.ogg` | https://kenney.nl/assets/sci-fi-sounds | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | "Sci-fi Sounds by Kenney (kenney.nl), CC0" (optional) | Explosions, engines, metal impacts, thrusters (used as the steam placeholder), computer noise. A subset was kept. |
| `audio/sfx/kenney_impact_sounds/*.ogg` | https://kenney.nl/assets/impact-sounds | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | Construction (mining/metal), hits, footsteps. A subset was kept. |
| `audio/sfx/kenney_interface_sounds/*.ogg` | https://kenney.nl/assets/interface-sounds | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | UI confirm, error, select and glitch sounds. A subset was kept. |
| `audio/sfx/kenney_ui_audio/*.ogg` | https://kenney.nl/assets/ui-audio | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | UI click, rollover and switch sounds. |
| `audio/sfx/kenney_digital_audio/*.ogg` | https://kenney.nl/assets/digital-audio | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | Power-ups (build/train done) and zaps (EMP). |
| `audio/sfx/kenney_voiceover/{male,female}/*.ogg` | https://kenney.nl/assets/voiceover-pack | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | Unit acknowledgements and the announcer. Female voice = Hackers, male = Suits. |
| `audio/music/kenney_music_jingles/*.ogg` | https://kenney.nl/assets/music-jingles | Kenney Vleugels | CC0 1.0 — https://creativecommons.org/publicdomain/zero/1.0/ | optional | Victory and defeat stingers. |

`game/assets/tools/check_manifest.gd` is our own code (a validator), not an asset.

## Rejected sources

| Source | Reason |
|---|---|
| (filled in as vetting proceeds) | |
