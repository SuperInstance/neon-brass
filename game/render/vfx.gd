class_name Vfx
extends Node3D
## Combat and feedback effects: neon bolts, muzzle flashes, sparks, explosions,
## shockwaves, pulses, hijack arcs. Everything additive + short-lived.

signal shake(amount: float)

const MAX_LIGHTS := 6
var _lights_live := 0
var _quad: QuadMesh
var _spark_mesh: QuadMesh
var quality := 1.0     # lower at high sim speeds to keep fps

func _ready() -> void:
	_quad = QuadMesh.new()
	_quad.size = Vector2(1, 1)
	_spark_mesh = QuadMesh.new()
	_spark_mesh.size = Vector2(0.06, 0.06)

class Fx extends Node3D:
	var life := 0.3
	var age := 0.0
	var on_update: Callable
	var on_done: Callable
	func _process(delta: float) -> void:
		age += delta
		var k := clampf(age / life, 0.0, 1.0)
		if on_update.is_valid():
			on_update.call(self, k, delta)
		if age >= life:
			if on_done.is_valid():
				on_done.call(self)
			queue_free()

func _fx(pos: Vector3, life: float) -> Fx:
	var f := Fx.new()
	f.life = life
	add_child(f)
	f.global_position = pos
	return f

func _billboard(parent: Node3D, color: Color, size: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = _quad
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_texture = Mats.soft_dot_texture()
	m.albedo_color = color
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.billboard_keep_scale = true
	m.disable_receive_shadows = true
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3.ONE * size
	parent.add_child(mi)
	return mi

func _flash_light(parent: Node3D, color: Color, energy: float, rng: float) -> OmniLight3D:
	if _lights_live >= MAX_LIGHTS:
		return null
	var l := OmniLight3D.new()
	l.light_color = color
	l.light_energy = energy
	l.omni_range = rng
	l.shadow_enabled = false
	parent.add_child(l)
	_lights_live += 1
	l.tree_exiting.connect(func(): _lights_live -= 1)
	return l

# ------------------------------------------------------------------ bolts
## Projectile from a to b. style: "laser" | "shell" | "tesla" | "spark"
func bolt(a: Vector3, b: Vector3, color: Color, style: String = "laser") -> void:
	var dist := a.distance_to(b)
	var speed := 38.0 if style == "laser" else (22.0 if style == "shell" else 30.0)
	var f := _fx(a, maxf(0.05, dist / speed))
	var core := MeshInstance3D.new()
	var box := BoxMesh.new()
	var thick := 0.05 if style == "laser" else (0.14 if style == "shell" else 0.08)
	var length := 0.7 if style == "laser" else (0.35 if style == "shell" else 0.5)
	box.size = Vector3(length, thick, thick)
	core.mesh = box
	var hot := color.lerp(Color.WHITE, 0.55)
	core.material_override = Mats.glow(hot, 2.5)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(core)
	var halo := _billboard(f, Color(color.r, color.g, color.b, 0.9), 0.55 if style != "shell" else 0.9)
	var dir := (b - a).normalized()
	if dir.length() > 0.01:
		core.look_at_from_position(Vector3.ZERO, dir if absf(dir.y) < 0.99 else Vector3.FORWARD, Vector3.UP)
		core.rotate_object_local(Vector3.UP, PI / 2)
	var arc := 0.0 if style != "shell" else minf(2.0, dist * 0.18)
	f.on_update = func(n: Fx, k: float, _d: float) -> void:
		var p := a.lerp(b, k)
		p.y += sin(k * PI) * arc
		n.global_position = p
		halo.scale = Vector3.ONE * (0.5 + 0.1 * sin(k * 30.0))
	f.on_done = func(_n: Fx) -> void:
		impact(b, color, 0.6 if style != "shell" else 1.0)

func muzzle(pos: Vector3, color: Color, size: float = 0.5) -> void:
	var f := _fx(pos, 0.09)
	var b := _billboard(f, color.lerp(Color.WHITE, 0.4), size)
	var l := _flash_light(f, color, 2.5 * size, 3.0 + size * 2.0)
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		b.scale = Vector3.ONE * size * (1.0 + k * 0.8)
		var m: StandardMaterial3D = b.material_override
		m.albedo_color.a = 1.0 - k
		if l:
			l.light_energy = 2.5 * size * (1.0 - k)

func impact(pos: Vector3, color: Color, size: float = 0.6) -> void:
	sparks(pos, color, int(8 * size * quality) + 2, 3.5 * size)
	var f := _fx(pos, 0.15)
	var b := _billboard(f, color.lerp(Color.WHITE, 0.3), size * 0.8)
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		b.scale = Vector3.ONE * size * (0.6 + k)
		var m: StandardMaterial3D = b.material_override
		m.albedo_color.a = 1.0 - k

func sparks(pos: Vector3, color: Color, amount: int, vel: float) -> void:
	if amount <= 0:
		return
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.emitting = false
	p.amount = maxi(1, amount)
	p.lifetime = 0.45
	p.explosiveness = 1.0
	p.mesh = _spark_mesh
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = Mats.soft_dot_texture()
	p.material_override = m
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = vel * 0.4
	p.initial_velocity_max = vel
	p.gravity = Vector3(0, -9.0, 0)
	p.scale_amount_min = 0.8
	p.scale_amount_max = 2.0
	var g := Gradient.new()
	g.set_color(0, color.lerp(Color.WHITE, 0.6) * 2.0)
	g.set_color(1, Color(color.r, color.g, color.b, 0.0))
	p.color_ramp = g
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.2).timeout.connect(p.queue_free)

## Billboard flipbook from ASSETS frames (e.g. vfx.fireball); no-op if absent.
func flipbook(id: String, pos: Vector3, size: float, life: float, additive := true, tint := Color.WHITE) -> void:
	var frames := Art.frame_textures(id)
	if frames.is_empty():
		return
	var f := _fx(pos, life)
	var sp := Sprite3D.new()
	sp.texture = frames[0]
	sp.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	sp.shaded = false
	sp.modulate = tint
	sp.pixel_size = size / float(maxi(1, frames[0].get_width()))
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISABLED if additive else SpriteBase3D.ALPHA_CUT_DISCARD
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(sp)
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		sp.texture = frames[mini(frames.size() - 1, int(k * frames.size()))]
		sp.modulate.a = tint.a * (1.0 - maxf(0.0, k - 0.7) / 0.3)

## Burn mark left on the street; fades slowly.
func scorch(pos: Vector3, size: float) -> void:
	var texs := Art.textures("vfx.scorch")
	if texs.is_empty():
		return
	var f := _fx(pos + Vector3(0, 0.02, 0), 18.0)
	var sp := Sprite3D.new()
	sp.texture = texs[randi() % texs.size()]
	sp.axis = Vector3.AXIS_Y
	sp.shaded = true
	sp.modulate = Color(0.05, 0.04, 0.05, 0.85)
	sp.pixel_size = size * 1.6 / float(maxi(1, sp.texture.get_width()))
	sp.rotation.y = randf() * TAU
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(sp)
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		sp.modulate.a = 0.85 * (1.0 - maxf(0.0, k - 0.6) / 0.4)

# ------------------------------------------------------------------ explosions
func explosion(pos: Vector3, size: float = 1.0, tint: Color = Color(1.0, 0.55, 0.15)) -> void:
	var f := _fx(pos + Vector3(0, 0.3 * size, 0), 0.7 + size * 0.25)
	var fire := _billboard(f, Color(1.0, 0.75, 0.35, 1.0), size)
	var core := _billboard(f, Color(1.0, 0.95, 0.8, 1.0), size * 0.5)
	var neon := _billboard(f, Color(tint.r, tint.g, tint.b, 0.8), size * 1.4)
	var l := _flash_light(f, Color(1.0, 0.6, 0.25), 5.0 * size, 5.0 + 4.0 * size)
	# shockwave ring
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.9
	tm.outer_radius = 1.0
	tm.rings = 24
	tm.ring_segments = 4
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(tint.r, tint.g, tint.b, 1.0)
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(ring)
	ring.position = Vector3(0, -0.25 * size, 0)
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		var e := 1.0 - pow(1.0 - k, 3.0)
		fire.scale = Vector3.ONE * size * (0.8 + e * 2.0)
		core.scale = Vector3.ONE * size * (0.5 + e) * (1.0 - k)
		neon.scale = Vector3.ONE * size * (1.0 + e * 2.6)
		(fire.material_override as StandardMaterial3D).albedo_color = Color(1.0, lerpf(0.75, 0.25, k), lerpf(0.35, 0.05, k), 1.0 - k)
		(core.material_override as StandardMaterial3D).albedo_color.a = 1.0 - k
		(neon.material_override as StandardMaterial3D).albedo_color.a = 0.6 * (1.0 - k)
		var rs := 0.2 + e * 1.8 * size
		ring.scale = Vector3(rs, 0.25, rs)
		rm.albedo_color.a = (1.0 - k) * (1.0 - k) * 0.7
		if l:
			l.light_energy = 5.0 * size * (1.0 - k) * (1.0 - k)
	flipbook("vfx.fireball", pos + Vector3(0, 0.5 * size, 0), 1.8 * size, 0.6 + 0.2 * size, false, Color(1, 1, 1, 0.95))
	scorch(pos, size)
	sparks(pos + Vector3(0, 0.3, 0), Color(1.0, 0.6, 0.2), int(28 * size * quality) + 4, 6.0 * size)
	sparks(pos + Vector3(0, 0.3, 0), tint, int(10 * size * quality) + 2, 4.0 * size)
	smoke(pos, size)
	shake.emit(0.25 * size)

func smoke(pos: Vector3, size: float = 1.0) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = int(10 * quality) + 2
	p.lifetime = 2.2
	p.explosiveness = 0.9
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9) * size
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = Mats.soft_dot_texture()
	var smoke_tex := Art.texture("vfx.smoke_soft")
	if smoke_tex:
		m.albedo_texture = smoke_tex
	p.material_override = m
	p.direction = Vector3.UP
	p.spread = 40.0
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.6
	p.gravity = Vector3(0.3, 0.4, 0)
	p.damping_min = 0.5
	p.damping_max = 1.0
	p.scale_amount_min = 1.0
	p.scale_amount_max = 2.2
	var sc := Curve.new()
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = sc
	var g := Gradient.new()
	g.set_color(0, Color(0.25, 0.22, 0.24, 0.55))
	g.set_color(1, Color(0.1, 0.1, 0.14, 0.0))
	p.color_ramp = g
	add_child(p)
	p.global_position = pos + Vector3(0, 0.4, 0)
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.3).timeout.connect(p.queue_free)

# ------------------------------------------------------------------ feedback
func pulse(pos: Vector3, color: Color, radius: float = 1.0, life: float = 0.5) -> void:
	var f := _fx(pos + Vector3(0, 0.06, 0), life)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.92
	tm.outer_radius = 1.0
	tm.rings = 32
	tm.ring_segments = 4
	ring.mesh = tm
	var rm := StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = color
	ring.material_override = rm
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(ring)
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		ring.scale = Vector3(1, 0.3, 1) * radius * (0.3 + k * 0.9)
		rm.albedo_color.a = 1.0 - k

## Command acknowledgement marker on the ground (move/attack/rally)
func click_marker(pos: Vector3, color: Color) -> void:
	pulse(pos, color, 0.6, 0.35)
	pulse(pos, color, 0.35, 0.25)

func arc(a: Vector3, b: Vector3, color: Color, life: float = 0.45) -> void:
	var f := _fx(Vector3.ZERO, life)
	var mi := MeshInstance3D.new()
	var im := ImmediateMesh.new()
	mi.mesh = im
	mi.material_override = Mats.glow(color, 3.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.add_child(mi)
	f.global_position = Vector3.ZERO
	f.on_update = func(_n: Fx, k: float, _d: float) -> void:
		im.clear_surfaces()
		if k > 0.95:
			return
		im.surface_begin(Mesh.PRIMITIVE_LINES)
		var prev := a
		var segs := 9
		for i in range(1, segs + 1):
			var t := float(i) / segs
			var p := a.lerp(b, t)
			if i < segs:
				p += Vector3(randf_range(-0.25, 0.25), randf_range(0.0, 0.35), randf_range(-0.25, 0.25))
			im.surface_add_vertex(prev)
			im.surface_add_vertex(p)
			prev = p
		im.surface_end()
	sparks(b + Vector3(0, 0.4, 0), color, 10, 2.5)

## Rising steam/drift puffs at a point (one-shot burst)
func steam_burst(pos: Vector3, amount: int = 8) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = amount
	p.lifetime = 1.6
	p.explosiveness = 0.7
	var q := QuadMesh.new()
	q.size = Vector2(0.6, 0.6)
	p.mesh = q
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = Mats.soft_dot_texture()
	p.material_override = m
	p.direction = Vector3.UP
	p.spread = 25.0
	p.initial_velocity_min = 1.0
	p.initial_velocity_max = 2.0
	p.gravity = Vector3(0, 0.2, 0)
	var g := Gradient.new()
	g.set_color(0, Color(0.8, 0.85, 0.9, 0.35))
	g.set_color(1, Color(0.6, 0.65, 0.75, 0.0))
	p.color_ramp = g
	add_child(p)
	p.global_position = pos
	p.emitting = true
	get_tree().create_timer(p.lifetime + 0.3).timeout.connect(p.queue_free)
