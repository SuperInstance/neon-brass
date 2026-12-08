# Rendering: renderer, look match, perf tooling (#25)

## Renderer

`project.godot` uses the **mobile** renderer (Metal on macOS, Vulkan elsewhere), with
`rendering_device/fallback_to_opengl3=true`: a machine without Metal/Vulkan starts on
gl_compatibility instead of failing, and gets exactly the old look (all look-match code
below is gated on `Mats.rd`). Force either for A/B with
`godot --rendering-method mobile|gl_compatibility --path game ...`.

Why: on an Apple M4 at 3200x1800 the #25 stress replay runs about 45 fps on
gl_compatibility (CPU/driver-bound, ~7 ms render CPU) and about 113 fps on mobile
(~0.8 ms render CPU), with full-resolution 3D.

## Look match (compat -> Metal/Vulkan)

The art was tuned on gl_compatibility. Measured against compat frames, compat:

1. writes its 3D output without the linear -> sRGB step (compat frame = mobile frame with an
   sRGB -> linear curve; per-pixel error 0.23 -> 0.03 once the curve is applied; same on
   native GL and ANGLE);
2. feeds StandardMaterial3D colours, `source_color` uniforms, 3D textures and the fog
   colour to lighting without sRGB -> linear conversion;
3. shades metals closer to diffuse.

On the RD renderers this is reproduced by:

| Where | What |
|---|---|
| `WorldView.compat_curve()` | 1D float colour-correction LUT (sRGB -> linear) on the Environment |
| `Mats.col(c)` | pre-encodes material colours (metal/matte/glow/emissive/additive/neon/rim, VFX, ghost, rain) |
| `Mats.tex(t)` | cached sRGB-re-encoded copy of a 3D/Sprite3D texture (brass nodes, VFX flipbooks) |
| `Mats.RD_METALLIC` | metallic x0.75 |
| `WorldView` env / apron | fog colour sRGB-encoded; off-map apron an unshaded navy (`APRON_RD`) |
| `Mats.adapt_model(root)` | all of the above for an instanced model scene's StandardMaterial3Ds |

**Rule for new 3D content:** build materials through `Mats`, wrap colours set in code in
`Mats.col()` and 3D textures in `Mats.tex()`, and call `Mats.adapt_model(node)` on an
instanced model (glTF) before showing it. 2D/UI is not affected (the LUT is 3D-only); pass
UI textures as they are. Custom shaders: vec3/vec4 uniforms *without* `source_color` and
values computed in the shader already match.

## 3D resolution and AA

`Settings` "3D resolution" Auto renders 3D at up to 3200 px wide on Metal/Vulkan (a 2x
Retina 1600x900 window is 1:1; larger windows are scaled) and 2144 px on compat. MSAA 4x
default. On mobile the stress replay is CPU-bound: 121 fps at 3D scale 0.67, 117 at 0.75,
112 at 1.0; MSAA off / 2x / 4x within noise.

## First-use hitches

`WorldView._prewarm()` spawns every effect and every unit/building look (both factions,
built / under construction / remembered) plus the faded-tower twins under the street on the
first frame after setup, then frees them 3 frames later, so shaders and pipelines compile
during load. `--no-prewarm` turns it off for A/B.

## Perf tooling

- Stress replay: see the header of `game/ui/dev/perf_run.gd`. Its JSON now reports
  `window`, `msaa`, `scale3d` and `hitch` (load frame, warm-up max, frames over 33/50/100 ms,
  eight worst frames with timestamps).
- Window size: `godot --resolution 3200x1800 --path game -- ... --perf=8` (physical pixels;
  `--perf` skips the HiDPI auto-fit).
- Cold shader cache: put `[rendering]\nshader_compiler/shader_cache/enabled=false` in a
  temporary `game/override.cfg` (do not commit it).
- Hitch run: `godot --resolution 3200x1800 --path game -- --spectate --speed=8 --perf=30`.
