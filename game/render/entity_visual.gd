class_name EntityVisual
extends Node3D
## One sim entity drawn in 3D. Procedural neon-steampunk model per (type, faction),
## or an ASSETS model if art_manifest.json maps "unit.<type>" / "building.<type>".

var id: int = -1
var kind: String = ""
var type: String = ""
var owner_id: int = -1
var faction: String = ""
var data: Dictionary = {}
var footprint: float = 1.0      # tiles across (buildings) / radius*2 (units)
var height: float = 1.0         # for health bar placement
var selected := false
var last_known := false         # enemy building remembered under fog

var _prev := Vector3.ZERO
var _cur := Vector3.ZERO
var _facing := 0.0
var _turret: Node3D
var _body: Node3D
var _ring: MeshInstance3D
var _scaffold: Node3D
var _carry: MeshInstance3D
var _model_root: Node3D
var _t := 0.0
var _recoil := 0.0
var _team: Color
var _flash := 0.0
var _dim_mat: StandardMaterial3D

func setup(e: Dictionary, fac: String, fp: float) -> void:
	id = int(e.id)
	kind = str(e.kind)
	type = str(e.type)
	owner_id = int(e.get("owner", -1))
	faction = fac
	footprint = fp
	_team = Art.team_color(owner_id)
	_model_root = Node3D.new()
	add_child(_model_root)
	match kind:
		"unit":
			if not (Art.use_unit_sprites and _build_unit_sprite()):
				_build_unit()
		"building": _build_building()
		_:
			if not _build_resource_sprite():
				_build_resource()
	_build_ring()
	_cur = _to_world(e)
	_prev = _cur
	position = _cur
	update_from(e)

func _to_world(e: Dictionary) -> Vector3:
	return Vector3(float(e.x), 0.0, float(e.y))

func update_from(e: Dictionary) -> void:
	data = e
	_prev = position
	_cur = _to_world(e)
	if kind == "unit":
		_facing = float(e.get("facing", _facing))
	if _carry:
		_carry.visible = int(e.get("carrying", 0)) > 0
	if kind == "building" and _scaffold:
		var p := float(e.get("progress", 1.0))
		_scaffold.visible = p < 1.0
		_model_root.scale = Vector3(1, clampf(0.15 + 0.85 * p, 0.15, 1.0), 1)
	if kind == "resource":
		var amt := float(e.get("amount", 3000))
		if has_meta("sprite"):
			var stages: Array = get_meta("stages")
			if stages.size() > 1:
				var i := clampi(int((1.0 - clampf(amt / 3000.0, 0.0, 1.0)) * stages.size()), 0, stages.size() - 1)
				(get_meta("sprite") as Sprite3D).texture = Art.res(stages[i])
		else:
			var s := clampf(0.45 + amt / 4000.0, 0.45, 1.2)
			_model_root.scale = Vector3(s, s, s)

func interpolate(alpha: float, delta: float, target_pos: Variant) -> void:
	_t += delta
	position = _prev.lerp(_cur, clampf(alpha, 0.0, 1.0))
	if kind == "unit":
		var want := -_facing
		_model_root.rotation.y = lerp_angle(_model_root.rotation.y, want, minf(1.0, delta * 12.0))
		var st := str(data.get("state", "idle"))
		if _body:
			var bob := 0.0
			if st == "moving" or st == "gathering":
				bob = abs(sin(_t * (14.0 if type != "tank" else 6.0))) * (0.05 if type != "tank" else 0.02)
			_body.position.y = bob
		if _turret and target_pos is Vector3:
			var d: Vector3 = target_pos - global_position
			if d.length() > 0.1:
				var ang := atan2(-d.z, d.x) - _model_root.rotation.y
				_turret.rotation.y = lerp_angle(_turret.rotation.y, ang, minf(1.0, delta * 8.0))
		if _recoil > 0.0:
			_recoil = maxf(0.0, _recoil - delta * 5.0)
			if _body:
				_body.position.x = -_recoil * 0.12
	if _ring:
		_ring.visible = selected
		if selected:
			var s := 1.0 + sin(_t * 5.0) * 0.04
			_ring.scale = Vector3(s, 1, s)

func on_fire() -> void:
	_recoil = 1.0

func muzzle_world() -> Vector3:
	match type:
		"tank": return global_position + Vector3(0, 0.55, 0) + Vector3(cos(_facing), 0, sin(_facing)) * 0.9
		"infantry": return global_position + Vector3(0, 0.5, 0) + Vector3(cos(_facing), 0, sin(_facing)) * 0.35
		_: return global_position + Vector3(0, 0.35, 0)

func set_last_known(v: bool) -> void:
	if v == last_known:
		return
	last_known = v
	# Darken remembered buildings by hiding glow children
	for c in _model_root.find_children("*", "MeshInstance3D", true, false):
		if c.has_meta("glow"):
			c.visible = not v
	for l in _model_root.find_children("*", "OmniLight3D", true, false):
		l.visible = not v

# --------------------------------------------------------------- helpers
func _mesh(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, rot: Vector3 = Vector3.ZERO, glow: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.rotation = rot
	if glow:
		mi.set_meta("glow", true)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi

func _box(parent: Node3D, size: Vector3, mat: Material, pos: Vector3, glow := false) -> MeshInstance3D:
	var m := BoxMesh.new()
	m.size = size
	return _mesh(parent, m, mat, pos, Vector3.ZERO, glow)

func _cyl(parent: Node3D, r_top: float, r_bot: float, h: float, mat: Material, pos: Vector3, rot := Vector3.ZERO, sides := 12, glow := false) -> MeshInstance3D:
	var m := CylinderMesh.new()
	m.top_radius = r_top
	m.bottom_radius = r_bot
	m.height = h
	m.radial_segments = sides
	m.rings = 1
	return _mesh(parent, m, mat, pos, rot, glow)

func _sphere(parent: Node3D, r: float, mat: Material, pos: Vector3, glow := false) -> MeshInstance3D:
	var m := SphereMesh.new()
	m.radius = r
	m.height = r * 2.0
	m.radial_segments = 10
	m.rings = 6
	return _mesh(parent, m, mat, pos, Vector3.ZERO, glow)

func _torus(parent: Node3D, inner: float, outer: float, mat: Material, pos: Vector3, rot := Vector3.ZERO, glow := true) -> MeshInstance3D:
	var m := TorusMesh.new()
	m.inner_radius = inner
	m.outer_radius = outer
	m.rings = 24
	m.ring_segments = 6
	return _mesh(parent, m, mat, pos, rot, glow)

# --------------------------------------------------------------- ASSETS sprites
func _sprite(parent: Node3D, tex: Texture2D, scale_px: float, flat: bool, pivot: Vector2 = Vector2(0.5, 0.5), shaded: bool = true) -> Sprite3D:
	var sp := Sprite3D.new()
	sp.texture = tex
	sp.pixel_size = scale_px / 64.0
	sp.shaded = shaded
	sp.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
	sp.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if flat:
		sp.axis = Vector3.AXIS_Y
	else:
		sp.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	var sz := tex.get_size()
	sp.offset = Vector2((0.5 - pivot.x) * sz.x, (pivot.y - 0.5) * sz.y)
	sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(sp)
	return sp

## Units from ASSETS top-down sprites, lying on the street; lit by neon lights.
func _build_unit_sprite() -> bool:
	var base := "unit." + type
	var body_id := ""
	var turret_id := ""
	if type == "tank":
		body_id = Art.first(["unit.tank.%s.body" % faction, "unit.tank.body"])
		turret_id = Art.first(["unit.tank.%s.turret" % faction, "unit.tank.turret"])
	else:
		body_id = Art.first(["%s.%s" % [base, faction], base])
	if body_id == "" or Art.texture(body_id) == null:
		return false
	_body = Node3D.new()
	_model_root.add_child(_body)
	var be := Art.entry(body_id)
	var up_forward := str(be.get("forward", "right")) == "up"
	var holder := Node3D.new()
	holder.position.y = 0.06
	# Sprite3D on AXIS_Y: image +x -> world +x, image up -> world -z.
	if up_forward:
		holder.rotation.y = -PI / 2.0
	_body.add_child(holder)
	var body := _sprite(holder, Art.texture(body_id), float(be.get("scale", 0.6)) * (1.25 if type == "tank" else 1.75), true, Vector2(0.5, 0.5), false)
	body.modulate = Color(0.86, 0.88, 0.96)
	if turret_id != "" and Art.texture(turret_id):
		var te := Art.entry(turret_id)
		_turret = Node3D.new()
		_turret.position.y = 0.1
		_body.add_child(_turret)
		var th := Node3D.new()
		th.rotation.y = -PI / 2.0
		_turret.add_child(th)
		var pv: Array = te.get("pivot", [0.5, 0.5])
		var tsp := _sprite(th, Art.texture(turret_id), float(te.get("scale", 0.8)) * 1.25, true, Vector2(pv[0], pv[1]), false)
		tsp.modulate = Color(0.86, 0.88, 0.96)
	match type:
		"tank":
			height = 0.6
			footprint = 1.4
		"infantry":
			height = 0.5
			footprint = 0.85
		_:
			height = 0.45
			footprint = 0.75
	# neon team ring + soft team-coloured pool underneath (reads at any zoom)
	var team_glow := Mats.glow(_team, 3.2)
	_torus(_model_root, footprint * 0.4, footprint * 0.4 + 0.05, team_glow, Vector3(0, 0.03, 0))
	var under := _cyl(_model_root, footprint * 0.5, footprint * 0.5, 0.01, Mats.additive(Color(_team.r, _team.g, _team.b, 0.38)), Vector3(0, 0.015, 0), Vector3.ZERO, 20, true)
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if type == "worker":
		_carry = _sphere(_body, 0.09, Mats.glow(Art.AMBER, 1.8), Vector3(-0.18, 0.15, 0), true)
	return true

func _build_resource_sprite() -> bool:
	var id := "resource." + type
	var tex := Art.texture(id)
	if tex == null:
		return false
	height = 0.9
	footprint = 1.2
	_body = _model_root
	var e := Art.entry(id)
	var sp := _sprite(_model_root, tex, float(e.get("scale", 0.8)) * 1.3, false, Vector2(0.5, 0.92))
	sp.modulate = Color(1.25, 0.95, 0.55)
	set_meta("stages", Art.paths(id) if not e.has("stages") else e.stages)
	set_meta("sprite", sp)
	_cyl(_model_root, 0.5, 0.55, 0.02, Mats.additive(Color(1.0, 0.6, 0.2, 0.08)), Vector3(0, 0.02, 0), Vector3.ZERO, 16, true)
	_torus(_model_root, 0.5, 0.55, Mats.glow(Art.AMBER, 1.6), Vector3(0, 0.03, 0))
	return true

# --------------------------------------------------------------- units
func _build_unit() -> void:
	_body = Node3D.new()
	_model_root.add_child(_body)
	var hack := faction == "hackers"
	var brass := Mats.metal(Art.BRASS, 0.35, 0.9)
	var dark := Mats.metal(Art.IRON, 0.55, 0.6)
	var cloth := Mats.matte(Color(0.08, 0.09, 0.12) if hack else Color(0.13, 0.12, 0.14))
	var team_glow := Mats.glow(_team, 2.2)
	var acc := Mats.glow(Art.faction_accent(faction), 1.8)
	match type:
		"worker":
			height = 0.7
			_cyl(_body, 0.13, 0.17, 0.36, brass if not hack else dark, Vector3(0, 0.26, 0))
			_sphere(_body, 0.12, dark if hack else brass, Vector3(0, 0.52, 0))
			_box(_body, Vector3(0.05, 0.05, 0.2), team_glow, Vector3(0.1, 0.53, 0), true)
			_box(_body, Vector3(0.16, 0.22, 0.2), dark, Vector3(-0.15, 0.3, 0))  # pack
			_cyl(_body, 0.015, 0.015, 0.3, brass, Vector3(-0.17, 0.55, 0.06))   # antenna
			_sphere(_body, 0.03, acc, Vector3(-0.17, 0.71, 0.06), true)
			_cyl(_body, 0.05, 0.05, 0.12, dark, Vector3(0, 0.06, 0.08))
			_cyl(_body, 0.05, 0.05, 0.12, dark, Vector3(0, 0.06, -0.08))
			_carry = _box(_body, Vector3(0.18, 0.12, 0.16), Mats.glow(Art.AMBER, 1.6), Vector3(-0.16, 0.48, 0), true)
			footprint = 0.6
		"infantry":
			height = 0.95
			var r := 0.14 if hack else 0.18
			_cyl(_body, r, r * 0.85, 0.42, cloth, Vector3(0, 0.38, 0))
			_cyl(_body, r * 0.5, r * 0.6, 0.2, dark, Vector3(0, 0.1, 0.07))
			_cyl(_body, r * 0.5, r * 0.6, 0.2, dark, Vector3(0, 0.1, -0.07))
			if hack:
				var hood := _cyl(_body, 0.02, 0.13, 0.24, cloth, Vector3(0, 0.71, 0))
				hood.rotation.z = 0.0
				_box(_body, Vector3(0.04, 0.035, 0.16), team_glow, Vector3(0.1, 0.66, 0), true)
				_box(_body, Vector3(0.42, 0.05, 0.05), dark, Vector3(0.2, 0.47, 0.1))
				_box(_body, Vector3(0.3, 0.02, 0.02), acc, Vector3(0.22, 0.5, 0.1), true)
				_box(_body, Vector3(0.02, 0.3, 0.02), team_glow, Vector3(-0.15, 0.4, 0), true)
			else:
				_sphere(_body, 0.13, brass, Vector3(0, 0.7, 0))
				_box(_body, Vector3(0.06, 0.04, 0.2), team_glow, Vector3(0.11, 0.7, 0), true)
				_box(_body, Vector3(0.26, 0.1, 0.42), brass, Vector3(0, 0.58, 0))   # pauldrons
				_box(_body, Vector3(0.5, 0.08, 0.08), dark, Vector3(0.24, 0.45, 0.13))
				_cyl(_body, 0.05, 0.05, 0.14, brass, Vector3(0.05, 0.45, 0.13), Vector3(0, 0, PI / 2))
				_box(_body, Vector3(0.12, 0.03, 0.03), acc, Vector3(0.44, 0.47, 0.13), true)
			footprint = 0.7
		"tank":
			if hack:
				height = 0.9
				_box(_body, Vector3(1.1, 0.26, 0.7), Mats.metal(Color(0.3, 0.2, 0.12), 0.7, 0.5), Vector3(0, 0.3, 0))
				for wx in [-0.38, 0.0, 0.38]:
					for wz in [-0.38, 0.38]:
						_cyl(_body, 0.15, 0.15, 0.1, dark, Vector3(wx, 0.15, wz), Vector3(PI / 2, 0, 0))
				_box(_body, Vector3(1.05, 0.03, 0.03), team_glow, Vector3(0, 0.44, 0.36), true)
				_box(_body, Vector3(1.05, 0.03, 0.03), team_glow, Vector3(0, 0.44, -0.36), true)
				_cyl(_body, 0.05, 0.07, 0.4, brass, Vector3(-0.45, 0.6, 0.22))  # exhaust
				_turret = Node3D.new()
				_turret.position = Vector3(0.05, 0.45, 0)
				_body.add_child(_turret)
				_cyl(_turret, 0.2, 0.25, 0.18, brass, Vector3(0, 0.05, 0))
				_cyl(_turret, 0.04, 0.12, 0.32, dark, Vector3(0, 0.3, 0))      # tesla coil
				_sphere(_turret, 0.1, Mats.glow(Art.LIME, 2.0), Vector3(0, 0.5, 0), true)
				_cyl(_turret, 0.045, 0.045, 0.6, dark, Vector3(0.38, 0.1, 0), Vector3(0, 0, PI / 2))
				footprint = 1.3
			else:
				height = 1.05
				_box(_body, Vector3(1.4, 0.4, 0.95), brass, Vector3(0, 0.38, 0))
				_box(_body, Vector3(1.5, 0.22, 0.24), dark, Vector3(0, 0.14, 0.42))
				_box(_body, Vector3(1.5, 0.22, 0.24), dark, Vector3(0, 0.14, -0.42))
				_box(_body, Vector3(1.42, 0.04, 0.04), team_glow, Vector3(0, 0.55, 0.48), true)
				_box(_body, Vector3(1.42, 0.04, 0.04), team_glow, Vector3(0, 0.55, -0.48), true)
				_cyl(_body, 0.07, 0.09, 0.5, dark, Vector3(-0.55, 0.75, 0.3))   # chimney
				_turret = Node3D.new()
				_turret.position = Vector3(0.05, 0.6, 0)
				_body.add_child(_turret)
				_box(_turret, Vector3(0.6, 0.26, 0.55), Mats.metal(Art.BRASS_DARK, 0.4, 0.9), Vector3(0, 0.12, 0))
				_cyl(_turret, 0.07, 0.07, 0.9, dark, Vector3(0.7, 0.14, 0), Vector3(0, 0, PI / 2))
				_cyl(_turret, 0.1, 0.1, 0.12, brass, Vector3(1.12, 0.14, 0), Vector3(0, 0, PI / 2))
				_box(_turret, Vector3(0.05, 0.08, 0.3), team_glow, Vector3(0.3, 0.2, 0), true)
				footprint = 1.6
		_:
			height = 0.6
			_sphere(_body, 0.25, team_glow, Vector3(0, 0.3, 0), true)
	# team underglow decal
	var under := _cyl(_model_root, footprint * 0.35, footprint * 0.35, 0.01, Mats.additive(Color(_team.r, _team.g, _team.b, 0.18)), Vector3(0, 0.015, 0), Vector3.ZERO, 16, true)
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# --------------------------------------------------------------- buildings
func _build_building() -> void:
	_body = _model_root
	var s := footprint
	var hack := faction == "hackers"
	var brass := Mats.metal(Art.BRASS, 0.35, 0.9)
	var brass_d := Mats.metal(Art.BRASS_DARK, 0.45, 0.85)
	var dark := Mats.metal(Art.IRON, 0.6, 0.5)
	var concrete := Mats.matte(Color(0.12, 0.12, 0.14), 0.85)
	var glass := Mats.emissive(_team, 0.35, Color(0.03, 0.05, 0.08))
	var team_glow := Mats.glow(_team, 2.4)
	var acc := Mats.glow(Art.faction_accent(faction), 2.0)
	_box(_model_root, Vector3(s * 0.96, 0.18, s * 0.96), concrete, Vector3(0, 0.09, 0))
	_box(_model_root, Vector3(s * 0.98, 0.04, 0.04), team_glow, Vector3(0, 0.19, s * 0.48), true)
	_box(_model_root, Vector3(s * 0.98, 0.04, 0.04), team_glow, Vector3(0, 0.19, -s * 0.48), true)
	_box(_model_root, Vector3(0.04, 0.04, s * 0.98), team_glow, Vector3(s * 0.48, 0.19, 0), true)
	_box(_model_root, Vector3(0.04, 0.04, s * 0.98), team_glow, Vector3(-s * 0.48, 0.19, 0), true)
	match type:
		"hq":
			if hack:
				height = 3.2
				_box(_model_root, Vector3(s * 0.7, 1.2, s * 0.7), dark, Vector3(0, 0.8, 0))
				_box(_model_root, Vector3(s * 0.72, 0.1, s * 0.72), brass, Vector3(0, 1.45, 0))
				_box(_model_root, Vector3(s * 0.5, 0.7, s * 0.5), glass, Vector3(0, 1.85, 0))
				_cyl(_model_root, 0.05, 0.1, 1.6, brass, Vector3(0.3, 2.9, 0.3))     # mast
				var dish := _cyl(_model_root, 0.45, 0.05, 0.18, brass_d, Vector3(-0.4, 2.45, -0.3), Vector3(0.6, 0, 0.4))
				dish.name = "dish"
				_sphere(_model_root, 0.09, acc, Vector3(0.3, 3.75, 0.3), true)
				_torus(_model_root, 0.55, 0.62, team_glow, Vector3(0, 2.25, 0))
				for i in 4:
					var a := i * PI / 2 + PI / 4
					_cyl(_model_root, 0.03, 0.03, 1.1, Mats.glow(Art.LIME, 1.4), Vector3(cos(a) * s * 0.36, 0.75, sin(a) * s * 0.36), Vector3.ZERO, 6, true)
				_sign(Vector3(0, 1.2, s * 0.36), Vector2(1.3, 0.35), team_glow)
			else:
				height = 4.2
				_box(_model_root, Vector3(s * 0.8, 0.6, s * 0.8), brass_d, Vector3(0, 0.48, 0))
				_box(_model_root, Vector3(s * 0.55, 3.0, s * 0.55), glass, Vector3(0, 2.2, 0))
				for y in [1.0, 1.8, 2.6, 3.4]:
					_box(_model_root, Vector3(s * 0.58, 0.07, s * 0.58), brass, Vector3(0, y, 0))
				_box(_model_root, Vector3(s * 0.3, 0.5, s * 0.3), brass, Vector3(0, 3.95, 0))
				_cyl(_model_root, 0.02, 0.06, 0.8, brass, Vector3(0, 4.6, 0))
				_sphere(_model_root, 0.07, Mats.glow(Color(1, 0.15, 0.1), 3.0), Vector3(0, 5.0, 0), true)
				_box(_model_root, Vector3(0.05, 3.0, 0.05), team_glow, Vector3(s * 0.28, 2.2, s * 0.28), true)
				_box(_model_root, Vector3(0.05, 3.0, 0.05), team_glow, Vector3(-s * 0.28, 2.2, s * 0.28), true)
				_sign(Vector3(0, 0.6, s * 0.41), Vector2(1.6, 0.3), Mats.glow(Art.AMBER, 2.2))
			var l := OmniLight3D.new()
			l.light_color = _team
			l.light_energy = 2.0
			l.omni_range = 6.0
			l.position = Vector3(0, 2.5, 0)
			_model_root.add_child(l)
		"barracks":
			height = 1.8
			if hack:
				_box(_model_root, Vector3(s * 0.8, 1.0, s * 0.7), Mats.metal(Color(0.2, 0.16, 0.13), 0.8, 0.3), Vector3(0, 0.68, 0))
				_box(_model_root, Vector3(s * 0.84, 0.08, s * 0.74), dark, Vector3(0, 1.22, 0))
				_box(_model_root, Vector3(0.8, 0.6, 0.04), Mats.emissive(_team, 1.2), Vector3(0, 0.5, s * 0.36), true)
				_box(_model_root, Vector3(0.5, 0.3, 0.5), dark, Vector3(0.5, 1.4, -0.3))      # rooftop AC
				_cyl(_model_root, 0.18, 0.18, 0.05, Mats.glow(Art.LIME, 1.2), Vector3(0.5, 1.56, -0.3), Vector3.ZERO, 12, true)
				_sign(Vector3(-0.6, 1.05, s * 0.36), Vector2(0.6, 0.25), acc)
			else:
				_box(_model_root, Vector3(s * 0.85, 1.3, s * 0.75), Mats.matte(Color(0.2, 0.2, 0.23), 0.5), Vector3(0, 0.83, 0))
				_box(_model_root, Vector3(s * 0.87, 0.1, s * 0.77), brass, Vector3(0, 1.5, 0))
				_box(_model_root, Vector3(1.4, 0.7, 0.04), glass, Vector3(0, 0.55, s * 0.38))
				for x in [-0.8, 0.8]:
					_cyl(_model_root, 0.1, 0.1, 1.3, brass, Vector3(x, 0.83, s * 0.38))
				_sign(Vector3(0, 1.3, s * 0.38), Vector2(1.2, 0.2), Mats.glow(Art.AMBER, 2.0))
			_cyl(_model_root, 0.12, 0.15, 1.2, dark, Vector3(-s * 0.3, 1.8, -s * 0.25))
		"factory":
			height = 2.0
			var wallm := Mats.metal(Color(0.22, 0.18, 0.14), 0.7, 0.4) if hack else brass_d
			_box(_model_root, Vector3(s * 0.88, 1.2, s * 0.8), wallm, Vector3(0, 0.78, 0))
			for i in 3:
				var z := -s * 0.27 + i * s * 0.27
				var roof := _box(_model_root, Vector3(s * 0.88, 0.08, s * 0.3), dark, Vector3(0, 1.5, z))
				roof.rotation.x = -0.45
				_box(_model_root, Vector3(s * 0.86, 0.22, 0.03), Mats.emissive(Art.AMBER, 1.0), Vector3(0, 1.48, z - s * 0.12), true)
			_box(_model_root, Vector3(1.3, 0.8, 0.04), Mats.emissive(Color(1.0, 0.45, 0.1), 1.6), Vector3(0, 0.6, s * 0.405), true)
			_cyl(_model_root, 0.14, 0.18, 1.6, brass, Vector3(s * 0.32, 2.0, -s * 0.28))
			_cyl(_model_root, 0.14, 0.18, 1.3, brass, Vector3(s * 0.1, 1.85, -s * 0.3))
			var gear := _cyl(_model_root, 0.45, 0.45, 0.08, brass, Vector3(-s * 0.445, 1.0, 0.2), Vector3(0, 0, PI / 2), 10)
			gear.name = "gear"
			_box(_model_root, Vector3(0.04, 0.04, s * 0.8), team_glow, Vector3(s * 0.44, 1.38, 0), true)
		_:
			height = 1.5
			_box(_model_root, Vector3(s * 0.8, 1.2, s * 0.8), dark, Vector3(0, 0.7, 0))
	# construction scaffold (neon wireframe)
	_scaffold = Node3D.new()
	add_child(_scaffold)
	var wire := Mats.glow(Art.AMBER, 1.5)
	for cx in [-1, 1]:
		for cz in [-1, 1]:
			_box(_scaffold, Vector3(0.05, height, 0.05), wire, Vector3(cx * s * 0.45, height * 0.5, cz * s * 0.45), true)
	for y in [height * 0.33, height * 0.66, height]:
		_box(_scaffold, Vector3(s * 0.9, 0.04, 0.04), wire, Vector3(0, y, s * 0.45), true)
		_box(_scaffold, Vector3(s * 0.9, 0.04, 0.04), wire, Vector3(0, y, -s * 0.45), true)
		_box(_scaffold, Vector3(0.04, 0.04, s * 0.9), wire, Vector3(s * 0.45, y, 0), true)
		_box(_scaffold, Vector3(0.04, 0.04, s * 0.9), wire, Vector3(-s * 0.45, y, 0), true)
	_scaffold.visible = false

func _sign(pos: Vector3, size: Vector2, mat: Material) -> void:
	_box(_model_root, Vector3(size.x, size.y, 0.05), Mats.matte(Color(0.02, 0.02, 0.03)), pos)
	_box(_model_root, Vector3(size.x * 0.9, 0.035, 0.07), mat, pos + Vector3(0, size.y * 0.3, 0), true)
	_box(_model_root, Vector3(size.x * 0.9, 0.035, 0.07), mat, pos - Vector3(0, size.y * 0.3, 0), true)
	_box(_model_root, Vector3(size.x * 0.6, size.y * 0.25, 0.07), mat, pos, true)

# --------------------------------------------------------------- resources
func _build_resource() -> void:
	height = 0.9
	footprint = 1.2
	var brass := Mats.metal(Color(0.85, 0.62, 0.25), 0.25, 1.0)
	var glow := Mats.glow(Art.AMBER, 1.8)
	var rng := RandomNumberGenerator.new()
	rng.seed = id * 7919
	_body = _model_root
	for i in 6:
		var a := rng.randf() * TAU
		var r := rng.randf_range(0.0, 0.38)
		var h := rng.randf_range(0.25, 0.8)
		var c := _cyl(_model_root, rng.randf_range(0.06, 0.13), rng.randf_range(0.1, 0.18), h, brass, Vector3(cos(a) * r, h * 0.5, sin(a) * r), Vector3(rng.randf_range(-0.3, 0.3), 0, rng.randf_range(-0.3, 0.3)), 8)
		c.name = "pipe%d" % i
	var gear := _cyl(_model_root, 0.3, 0.3, 0.06, brass, Vector3(0.15, 0.25, -0.1), Vector3(1.2, 0.3, 0), 10)
	gear.name = "gear"
	_cyl(_model_root, 0.42, 0.5, 0.03, Mats.additive(Color(1.0, 0.6, 0.2, 0.25)), Vector3(0, 0.02, 0), Vector3.ZERO, 16, true)
	_sphere(_model_root, 0.08, glow, Vector3(-0.1, 0.55, 0.1), true)

func _build_ring() -> void:
	var c := Color(0.3, 1.0, 0.4)
	if owner_id < 0:
		c = Art.AMBER
	_ring = _torus(self, footprint * 0.48, footprint * 0.48 + 0.06, Mats.glow(c, 2.0), Vector3(0, 0.05, 0))
	_ring.scale = Vector3.ONE
	_ring.visible = false

func set_ring_color(c: Color) -> void:
	if _ring:
		_ring.material_override = Mats.glow(c, 2.0)
