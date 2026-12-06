class_name Mats
extends RefCounted
## Cached procedural materials. Keeps the material count small (batching) and
## gives one place to swap in textured materials when assets arrive.

static var _cache: Dictionary = {}
static var fog_materials: Array[ShaderMaterial] = []

const NEON_SHADER := preload("res://render/shaders/neon.gdshader")

static func metal(c: Color, rough: float = 0.4, metallic: float = 0.85) -> StandardMaterial3D:
	var key := "metal%s%.2f%.2f" % [c.to_html(), rough, metallic]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = rough
		m.metallic = metallic
		m.metallic_specular = 0.6
		_cache[key] = m
	return _cache[key]

static func matte(c: Color, rough: float = 0.8) -> StandardMaterial3D:
	return metal(c, rough, 0.0)

static func glow(c: Color, energy: float = 2.0) -> StandardMaterial3D:
	var key := "glow%s%.2f" % [c.to_html(), energy]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(c.r * energy, c.g * energy, c.b * energy)
		_cache[key] = m
	return _cache[key]

## Lit surface that also emits (screens, visors, sign boxes)
static func emissive(c: Color, energy: float = 1.5, base: Color = Color(0.05, 0.05, 0.06)) -> StandardMaterial3D:
	var key := "emis%s%.2f%s" % [c.to_html(), energy, base.to_html()]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = base
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = energy
		m.roughness = 0.3
		_cache[key] = m
	return _cache[key]

## Additive, unshaded, billboard-able: projectiles, flashes, sparks.
static func additive(c: Color, billboard: bool = false, tex: Texture2D = null) -> StandardMaterial3D:
	var key := "add%s%s%s" % [c.to_html(), billboard, tex]
	if not _cache.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = c
		m.no_depth_test = false
		m.disable_receive_shadows = true
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.vertex_color_use_as_albedo = true
		if tex:
			m.albedo_texture = tex
		if billboard:
			m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
			m.billboard_keep_scale = true
		_cache[key] = m
	return _cache[key]

## Per-instance additive (we animate its alpha) — not cached.
static func additive_unique(c: Color, billboard: bool = true) -> StandardMaterial3D:
	var m: StandardMaterial3D = additive(c, billboard).duplicate()
	return m

static func neon(c: Color, intensity: float = 2.5, flicker: float = 0.0, seed: float = 0.0, fog: bool = false) -> ShaderMaterial:
	var key := "neon%s%.2f%.2f%.1f%s" % [c.to_html(), intensity, flicker, seed, fog]
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = NEON_SHADER
		m.set_shader_parameter("color", c)
		m.set_shader_parameter("intensity", intensity)
		m.set_shader_parameter("flicker", flicker)
		m.set_shader_parameter("seed", seed)
		m.set_shader_parameter("fog_enabled", 1.0 if fog else 0.0)
		if fog:
			fog_materials.append(m)
		_cache[key] = m
	return _cache[key]

const RIM_SHADER := preload("res://render/shaders/rim.gdshader")

## Team-coloured fresnel outline, used as GeometryInstance3D.material_overlay on units.
static func rim(c: Color, intensity: float = 2.2) -> ShaderMaterial:
	var key := "rim%s%.2f" % [c.to_html(), intensity]
	if not _cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = RIM_SHADER
		m.set_shader_parameter("color", c)
		m.set_shader_parameter("intensity", intensity)
		_cache[key] = m
	return _cache[key]

static func soft_dot_texture() -> Texture2D:
	if not _cache.has("_softdot"):
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		g.add_point(0.25, Color(1, 1, 1, 0.75))
		var t := GradientTexture2D.new()
		t.gradient = g
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(0.5, 0.0)
		t.width = 64
		t.height = 64
		_cache["_softdot"] = t
	return _cache["_softdot"]

static func clear() -> void:
	fog_materials.clear()
