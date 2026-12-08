class_name Look
extends RefCounted
## Look-dev switches (#49): the Hollowcore-inspired pass on value, light, ink outlines, post,
## ground detail and battle marks. Everything is presentation-only and applies on the
## Metal/Vulkan renderers (Mats.rd); the gl_compatibility fallback keeps the old look.
##
## A/B: `-- --look-off=<a,b|all>` after the game flags, or Settings > "render"/"lookdev" =
## false for the whole pass. Features:
##   value     dark neutral street, dimmer cool moon / ambient, darker haze, glow threshold
##   lightmap  CPU-baked light + occlusion texture (signs, lamps, brass nodes, buildings)
##   ink       depth-edge ink outlines
##   inkfx     run ink + mist as a compositor effect (compute pass after the scene pass);
##             off = the older depth-reading full-screen quad
##   mist      low height mist tinted by the light texture (same pass)
##   grade     lift / gain / saturation folded into the colour-correction LUT
##   vignette  screen-edge darkening      grain   luma-weighted film grain
##   discs     small team rings + contact shadows instead of the glowing team discs
##   detail    ground macro variation, light-catching puddles, brass manholes / grates
##   marks     persistent scorch / crack decals      debris   capped debris pool
##   signs     painted street signs (from the concept art) instead of plain neon boxes
const FEATURES := ["value", "lightmap", "ink", "inkfx", "mist", "grade", "vignette", "grain", "discs", "detail", "marks", "debris", "signs"]

static var _state := {}
static var _ready := false

static func _init_state() -> void:
	_ready = true
	var master := Mats.rd and bool(Settings.get_value("render", "lookdev", true))
	for f in FEATURES:
		_state[f] = master
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--look-off="):
			for f in a.trim_prefix("--look-off=").split(","):
				if f == "all":
					for k in FEATURES:
						_state[k] = false
				else:
					_state[f] = false

static func on(feature: String) -> bool:
	if not _ready:
		_init_state()
	return bool(_state.get(feature, false))

## 1.0 / 0.0 for shader uniforms.
static func k(feature: String) -> float:
	return 1.0 if on(feature) else 0.0

## Re-read settings and flags (Settings toggle, tests).
static func reload() -> void:
	_ready = false
