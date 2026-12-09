class_name EntityVisual
extends Node3D
## One sim entity drawn in 3D: a CC0 model if art_manifest.json maps "model.unit.<type>[.<faction>]"
## / "model.building.<type>[.<faction>]" / "model.resource.<type>" (#16, see Models), else the
## procedural neon-steampunk primitives (also the fallback when a model file is missing).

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
var _lit := true                # building glow parts on (off while under construction / remembered)
var _anim: AnimationPlayer      # skinned model (units): idle / move / work / attack clips
var _clips := {}                # role -> animation name
## GL Compatibility re-skins every animated character each frame (transform feedback, ~0.4 ms
## per character on Apple GL): there the rigid Mini Characters become per-bone static parts.
static var _rim_cache := {}     # manifest `rim` variants of the team rim material
static var _rigid_anim := RenderingServer.get_current_rendering_method() == "gl_compatibility"
var _glow_surfs: Array = []     # [[MeshInstance3D, surface, glow material]] team/emit model surfaces
var _stride := 0.0              # tiles covered by one walk-clip cycle (manifest), 0 = fixed rate
var _shot_clip := false         # the attack clip is one shot's recoil, restarted by on_fire
var _legs: Array = []           # walker leg nodes (manifest `legs`), swung in code while moving
var _leg_spec := {}
var _leg_phase := 0.0
var _leg_amp := 0.0
var _muzzle: Variant = null     # Vector3 in _turret space (model "Muzzle" marker), else null

## Carried brass: an orange crate on top of the pack, energy ~1 so it reads as orange, not white.
const CARRY_COL := Color(1.0, 0.45, 0.1)
const CARRY_ENERGY := 1.15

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
			if not _build_unit_model():
				if not (Art.use_unit_sprites and _build_unit_sprite()):
					_build_unit()
		"building":
			if not _build_building_model():
				_build_building()
			_build_scaffold()
		_:
			if not _build_resource_model():
				if not _build_resource_sprite():
					_build_resource()
	if kind == "unit" and Look.on("discs"):
		# look (#49): the contact-shadow quad grounds the unit, so its parts skip the moon
		# shadow pass (about 450 draws in the stress replay)
		for gi in find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_build_ring()
	if _ring:
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
		var c := int(e.get("carrying", 0))
		_carry.visible = c > 0
		if c > 0:
			_carry.scale = Vector3.ONE * lerpf(0.7, 1.0, clampf(c / 10.0, 0.0, 1.0))
	if kind == "building" and _scaffold:
		var p := float(e.get("progress", 1.0))
		_scaffold.visible = p < 1.0
		_model_root.scale = Vector3(1, clampf(0.15 + 0.85 * p, 0.15, 1.0), 1)
		var lit := p >= 0.9
		if lit != _lit:
			_lit = lit
			_apply_glow()
		var bp := _scaffold.get_node_or_null("buildplane")
		if bp:
			bp.position.y = 0.1 + height * clampf(0.15 + 0.85 * p, 0.15, 1.0)
	if kind == "resource":
		var amt := float(e.get("amount", 3000))
		if has_meta("sprite"):
			var stages: Array = get_meta("stages")
			if stages.size() > 1:
				var i := clampi(int((1.0 - clampf(amt / 3000.0, 0.0, 1.0)) * stages.size()), 0, stages.size() - 1)
				(get_meta("sprite") as Sprite3D).texture = Mats.tex(Art.res(stages[i]))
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
		if _anim:
			_animate(st)
		elif _body:
			var bob := 0.0
			var moving := _prev.distance_squared_to(_cur) > 0.0001
			if moving and (st == "moving" or st == "gathering"):
				bob = abs(sin(_t * (14.0 if type != "tank" else 6.0))) * (0.05 if type != "tank" else 0.02)
			_body.position.y = bob
			if type == "worker":
				var nod := 0.0
				if st == "building":
					nod = sin(_t * 10.0) * 0.15           # hammering
				elif st == "gathering" and not moving and int(data.get("carrying", 0)) == 0:
					nod = sin(_t * 6.0) * 0.12            # mining
				_body.rotation.z = nod
		if not _legs.is_empty():
			_walk_legs(delta)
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

func _process(delta: float) -> void:
	if _spin and not last_known:
		_spin.rotation.y += delta * 0.8

## Code-driven walk of a rigid-legged unit: the legs swing in opposite phase about their hips
## at a rate set by the real speed (capped), and settle when it stops.
func _walk_legs(delta: float) -> void:
	var speed := _prev.distance_to(_cur) * Sim.TICKS_PER_SEC
	var moving := speed > 0.05
	var rate := minf(speed / maxf(float(_leg_spec.get("stride", 1.0)), 0.01), float(_leg_spec.get("max_rate", 2.4)))
	_leg_amp = move_toward(_leg_amp, 1.0 if moving else 0.0, delta * 6.0)
	if moving:
		_leg_phase = fmod(_leg_phase + rate * TAU * delta, TAU)
	var a := deg_to_rad(float(_leg_spec.get("swing", 25.0))) * _leg_amp
	for i in _legs.size():
		var leg: Node3D = _legs[i]
		leg.rotation.z = sin(_leg_phase + PI * i) * a
	if _body:
		_body.position.y = absf(cos(_leg_phase)) * 0.035 * _leg_amp

func on_fire() -> void:
	_recoil = 1.0
	if _anim and _shot_clip and _clips.has("attack"):
		_anim.stop()
		_anim.speed_scale = 1.0
		_anim.play(_clips.attack)

func muzzle_world() -> Vector3:
	match type:
		"tank":
			if _turret and _muzzle is Vector3:
				return _turret.to_global(_muzzle)
			if _turret:
				var fwd := _turret.global_transform.basis.x.normalized()
				return _turret.global_position + Vector3(0, 0.17 * _body.scale.y, 0) + fwd * footprint * 0.85
			return global_position + Vector3(0, height * 0.6, 0) + Vector3(cos(_facing), 0, sin(_facing)) * footprint * 0.8
		"infantry":
			var fwd2 := _model_root.global_transform.basis.x.normalized()
			return global_position + Vector3(0, height * 0.55, 0) + fwd2 * footprint * 0.62
		_: return global_position + Vector3(0, height * 0.45, 0)

func set_last_known(v: bool) -> void:
	if v == last_known:
		return
	last_known = v
	_apply_glow()

## Glow parts (trim, signs, lit doors, lights) show only on a finished, currently seen
## building: remembered buildings and construction sites read as dark structure.
func _apply_glow() -> void:
	var on := _lit and not last_known
	for c in _model_root.find_children("*", "MeshInstance3D", true, false):
		if c.has_meta("glow"):
			c.visible = on
	for l in _model_root.find_children("*", "OmniLight3D", true, false):
		l.visible = on
	for gs in _glow_surfs:
		(gs[0] as MeshInstance3D).set_surface_override_material(gs[1], gs[2] if on else _dim_glow())

func _dim_glow() -> Material:
	return Mats.metal(Color(_team.r, _team.g, _team.b) * 0.22, 0.5, 0.3)

# --------------------------------------------------------------- helpers
## Rough size of a part relative to the unit body: its AABB volume in _body space.
func _part_volume(mi: MeshInstance3D) -> float:
	var sz := mi.get_aabb().size
	var n: Node = mi
	while n != _body and n is Node3D:
		sz *= (n as Node3D).scale.abs()
		n = n.get_parent()
	return maxf(sz.x, 0.01) * maxf(sz.y, 0.01) * maxf(sz.z, 0.01)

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
	sp.texture = Mats.tex(tex)   # compat-equivalent colours on Metal (#25)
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
	_team_base(footprint)
	if type == "worker":
		_carry = _box(_body, Vector3(0.2, 0.16, 0.2), Mats.glow(CARRY_COL, CARRY_ENERGY), Vector3(-0.18, 0.18, 0), true)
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
	if Look.on("discs"):
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.75, 1.75)
		_mesh(_model_root, pm, Mats.unit_base(Art.AMBER, 0.55, 0.5), Vector3(0, 0.03, 0), Vector3.ZERO, true)
		return true
	_cyl(_model_root, 0.5, 0.55, 0.02, Mats.additive(Color(1.0, 0.6, 0.2, 0.08)), Vector3(0, 0.02, 0), Vector3.ZERO, 16, true)
	_torus(_model_root, 0.5, 0.55, Mats.glow(Art.AMBER, 1.6), Vector3(0, 0.03, 0))
	return true

# --------------------------------------------------------------- CC0 models (#16)
## Default unit footprints (selection ring / team base) when the manifest gives none.
const MODEL_FOOTPRINT := {"worker": 0.95, "infantry": 1.0, "tank": 1.9}

## Unit from a manifest model: skinned character (workers, infantry) or vehicle + turret (tanks).
func _build_unit_model() -> bool:
	var e := Models.first(["model.unit.%s.%s" % [type, faction], "model.unit." + type])
	if e.is_empty():
		return false
	var h := float(e.get("height", 1.0))
	var m := Models.placed(str(e.path), h, 0.0, float(e.get("yaw", 0.0)), bool(e.get("center", true)))
	if m == null:
		return false
	if _rigid_anim:
		Models.rigidify(m)
	_body = Node3D.new()
	_model_root.add_child(_body)
	_body.add_child(m)
	_glow_surfs = Models.paint(m, e, _team)
	height = h
	footprint = float(e.get("footprint", MODEL_FOOTPRINT.get(type, 1.0)))
	if e.get("turret") is Dictionary and e.turret.has("node"):
		# turret = a named node of the unit's own scene: it moves under a pivot at its origin,
		# so the code-driven yaw / recoil / bob act on it like on a separate turret model
		var tn := m.find_child(str(e.turret.node), true, false) as Node3D
		if tn:
			var txf := m.transform * Models._rel(tn, m)
			_turret = Node3D.new()
			_turret.position = txf.origin
			_body.add_child(_turret)
			var mz := m.find_child("Muzzle", true, false) as Node3D
			if mz:
				_muzzle = (m.transform * Models._rel(mz, m)).origin - txf.origin
			tn.get_parent().remove_child(tn)
			_turret.add_child(tn)
			tn.transform = Transform3D(txf.basis, Vector3.ZERO)
	elif e.get("turret") is Dictionary:
		var t: Dictionary = e.turret
		_turret = Node3D.new()
		_turret.position = Models.v3(t.get("pos"), Vector3(0, 0.5, 0)) * h
		_body.add_child(_turret)
		var tm := Models.placed(str(t.path), 0.0, float(t.get("size", 0.5)) * footprint, float(t.get("yaw", 0.0)))
		if tm:
			_turret.add_child(tm)
			_glow_surfs.append_array(Models.paint(tm, e, _team))
		height = maxf(height, _turret.position.y + float(t.get("height", 0.3)) * h)
	if e.get("legs") is Dictionary:
		_leg_spec = e.legs
		for ln in _leg_spec.get("nodes", []):
			var leg := m.find_child(str(ln), true, false) as Node3D
			if leg:
				_legs.append(leg)
	if e.get("hand") is Dictionary:
		_hold(m, e.hand)
	var aps := m.find_children("*", "AnimationPlayer", true, false)
	if aps.size() > 0 and e.get("anims") is Dictionary:
		_anim = aps[0]
		for role in e.anims:
			var nm := str(e.anims[role])
			if _anim.has_animation(nm):
				_clips[role] = nm
				var once: bool = str(role) == "attack" and bool(e.get("shot_clip", false))
				_anim.get_animation(nm).loop_mode = Animation.LOOP_NONE if once else Animation.LOOP_LINEAR
		_stride = float(e.get("stride", 0.0))
		_shot_clip = bool(e.get("shot_clip", false))
		if _clips.has("idle"):
			_anim.play(_clips.idle)
			_anim.seek(fmod(id * 0.37, _anim.current_animation_length))   # not in lockstep
	if type == "worker":
		var cp := Models.v3(e.get("carry"), Vector3(-0.25, 0.8, 0)) * h
		_carry = _box(_body, Vector3(0.26, 0.2, 0.26), Mats.glow(CARRY_COL, CARRY_ENERGY), cp, true)
	_model_shading(true, e.get("rim", {}))
	_team_base(footprint)
	return true

## Prop (weapon) held by a skeleton bone.
func _hold(m: Node3D, hd: Dictionary) -> void:
	var sks := m.find_children("*", "Skeleton3D", true, false)
	if sks.is_empty():
		return
	var sk: Skeleton3D = sks[0]
	if sk.find_bone(str(hd.get("bone", ""))) < 0:
		return
	var ba := BoneAttachment3D.new()
	ba.bone_name = str(hd.bone)
	sk.add_child(ba)
	var prop := Models.placed(str(hd.path), 0.0, float(hd.get("size", 0.3)), 0.0)
	if prop:
		var r := Models.v3(hd.get("rot"))
		prop.rotation_degrees = r
		prop.position = Models.v3(hd.get("pos"))
		ba.add_child(prop)

## Team rim + shadow budget (#18) on model meshes: only the larger parts cast shadows.
## `spec` (manifest `rim`: {intensity, power, base}) narrows or weakens the rim for models
## that carry their own colours and team trim.
func _model_shading(rim: bool, spec: Variant = null) -> void:
	# lighter than the primitives' 0.7: big character heads read as solid team blobs otherwise
	var rim_col := Color(0.0, 0.55, 1.0) if _team.b > _team.r else _team
	var rim_mat := Mats.rim(rim_col, 0.4)
	if spec is Dictionary and not spec.is_empty():
		var key := "%s%s" % [rim_col.to_html(), JSON.stringify(spec)]
		if not _rim_cache.has(key):
			var rm: ShaderMaterial = Mats.rim(rim_col, float(spec.get("intensity", 0.4))).duplicate()
			if spec.has("power"):
				rm.set_shader_parameter("power", float(spec.power))
			if spec.has("base"):
				rm.set_shader_parameter("base", float(spec.base))
			_rim_cache[key] = rm
		rim_mat = _rim_cache[key]
	var parts: Array = []
	var biggest := 0.0
	for c in _body.find_children("*", "MeshInstance3D", true, false):
		if c.has_meta("glow") or c == _carry:
			continue
		var mi: MeshInstance3D = c
		var sz := mi.get_aabb().size * mi.global_transform.basis.get_scale() if mi.is_inside_tree() else mi.get_aabb().size
		var vol := maxf(sz.x, 0.01) * maxf(sz.y, 0.01) * maxf(sz.z, 0.01)
		parts.append([mi, vol])
		biggest = maxf(biggest, vol)
	for pv in parts:
		var mi: MeshInstance3D = pv[0]
		if rim and not _glow_only(mi):
			mi.material_overlay = rim_mat
		if float(pv[1]) / maxf(biggest, 1e-6) < 0.2:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## True when every surface of the mesh is a team / emissive one (it glows by itself: no rim).
func _glow_only(mi: MeshInstance3D) -> bool:
	var n := 0
	for g in _glow_surfs:
		if g[0] == mi:
			n += 1
	return mi.mesh != null and n > 0 and n >= mi.mesh.get_surface_count()

## Pick the clip for the sim state: walk while moving, work while mining / building,
## shoot while attacking, else idle.
func _animate(st: String) -> void:
	var moving := _prev.distance_squared_to(_cur) > 0.0001
	var role := "idle"
	if moving and _clips.has("move"):
		role = "move"
	elif (st == "building" or (st == "gathering" and int(data.get("carrying", 0)) == 0)) and _clips.has("work"):
		role = "work"
	elif st == "attacking" and _clips.has("attack"):
		role = "attack"
	var clip: String = _clips.get(role, _clips.get("idle", ""))
	# a one-shot clip that has ended keeps its last pose: compare with the assigned clip
	var now := _anim.assigned_animation if role == "attack" and _shot_clip else _anim.current_animation
	if clip != "" and now != clip:
		_anim.play(clip, 0.15)
	if role == "move" and _stride > 0.0:
		# step rate follows the real speed (tiles/s over tiles per cycle), so feet do not slide
		var speed := _prev.distance_to(_cur) * Sim.TICKS_PER_SEC
		_anim.speed_scale = clampf(speed / _stride * _anim.current_animation_length, 0.5, 2.2)
	elif not (role == "attack" and _shot_clip):
		_anim.speed_scale = 1.0

## Building from a manifest model + optional parts, on the procedural plinth with team trim.
func _build_building_model() -> bool:
	var e := Models.first(["model.building.%s.%s" % [type, faction], "model.building." + type])
	if e.is_empty():
		return false
	var s := footprint
	var m := Models.placed(str(e.path), 0.0, float(e.get("fit", 0.8)) * s, float(e.get("yaw", 0.0)), bool(e.get("center", true)))
	if m == null:
		return false
	_body = _model_root
	var concrete := Mats.matte(Color(0.3, 0.29, 0.32), 0.85)
	_box(_model_root, Vector3(s * 0.98, 0.16, s * 0.98), concrete, Vector3(0, 0.08, 0))
	_trim(0.17, s * 0.98, s * 0.98, Mats.glow(_team, 1.5 if Look.on("discs") else 2.6), 0.045 if Look.on("discs") else 0.06)
	m.position = Models.v3(e.get("pos")) * s + Vector3(0, 0.16, 0)
	_model_root.add_child(m)
	_glow_surfs = Models.paint(m, e, _team)
	if e.has("windows"):
		_kit_windows(m, e)
	for pd in e.get("parts", []):
		var pm := Models.placed(str(pd.path), 0.0, float(pd.get("size", 0.25)) * s, float(pd.get("yaw", 0.0)))
		if pm:
			pm.position = Models.v3(pd.get("pos")) * s + Vector3(0, 0.16, 0)
			_model_root.add_child(pm)
			_glow_surfs.append_array(Models.paint(pm, e, _team))
	var b := Models.bounds(_model_root)
	height = float(e.height) + 0.16 if e.has("height") else b.end.y
	for v in e.get("vents", []):
		vents.append(Models.v3(v) * s)
	for vn in m.find_children("Vent*", "Node3D", true, false):   # marker nodes baked into the model
		vents.append(Models._rel(vn, _model_root).origin)
	if type == "hq":
		var l := OmniLight3D.new()
		l.light_color = _team
		l.light_energy = 1.2
		l.omni_range = 7.0
		l.position = Vector3(0, minf(height * 0.6, 2.5), 0)
		_model_root.add_child(l)
		if Look.on("signs"):
			# painted name plate over the street-side door (look-dev #49): the Hackers squat
			# a telegraph exchange, the Suits trade as Brass & Sons
			var sm := Mats.sign_mat(4 if faction == "hackers" else 2, 0.0, 0.0)
			if sm != null:
				var tex: Texture2D = sm.get_shader_parameter("tex")
				var q := QuadMesh.new()
				q.size = Vector2(s * 0.62, s * 0.62 * tex.get_height() / float(tex.get_width()))
				var smi := _mesh(_model_root, q, sm, Vector3(0, 0.75, s * 0.5 + 0.12), Vector3(-0.45, 0, 0), true)
				smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# shadow budget: small parts don't cast
	var biggest := 0.0
	var vols := {}
	for c in _model_root.find_children("*", "MeshInstance3D", true, false):
		if c.has_meta("glow"):
			continue
		var sz: Vector3 = (c as MeshInstance3D).get_aabb().size * (c as Node3D).global_transform.basis.get_scale()
		vols[c] = sz.x * sz.y * sz.z
		biggest = maxf(biggest, vols[c])
	for c in vols:
		if vols[c] / maxf(biggest, 1e-6) < 0.05:
			(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return true

## City Kit tower as a faction building (Suits HQ): night material with team-lit windows.
func _kit_windows(m: Node3D, e: Dictionary) -> void:
	var w: Dictionary = e.windows
	var tint := Color(_team.r, _team.g, _team.b, float(w.get("tint", 0.85)))
	for c in m.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		var km := Models.kit_material(mi.mesh.surface_get_material(0), float(w.get("seed", 5.0)), tint)
		km.set_shader_parameter("fog_enabled", 0.0)
		km.set_shader_parameter("window_density", float(w.get("density", 0.6)))
		km.set_shader_parameter("window_energy", float(w.get("energy", 1.4)))
		km.set_shader_parameter("wall_k", float(w.get("wall_k", 0.45)))
		mi.material_override = km

## Brass node from a manifest model (rock + glowing ore), amber ring like the sprite path.
func _build_resource_model() -> bool:
	var e := Models.entry("model.resource." + type)
	if e.is_empty():
		return false
	var m := Models.placed(str(e.path), 0.0, float(e.get("fit", 1.1)), float((id * 137) % 360), bool(e.get("center", true)))
	if m == null:
		return false
	height = 0.9
	footprint = 1.2
	_body = _model_root
	_model_root.add_child(m)
	_glow_surfs = Models.paint(m, e, _team)
	height = maxf(0.5, Models.bounds(_model_root).end.y)
	for c in m.find_children("*", "MeshInstance3D", true, false):
		(c as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if Look.on("discs"):
		var pm := PlaneMesh.new()
		pm.size = Vector2(1.75, 1.75)
		_mesh(_model_root, pm, Mats.unit_base(Art.AMBER, 0.55, 0.5), Vector3(0, 0.03, 0), Vector3.ZERO, true)
		return true
	_cyl(_model_root, 0.5, 0.55, 0.02, Mats.additive(Color(1.0, 0.6, 0.2, 0.08)), Vector3(0, 0.02, 0), Vector3.ZERO, 16, true)
	_torus(_model_root, 0.5, 0.55, Mats.glow(Art.AMBER, 1.6), Vector3(0, 0.03, 0))
	return true

# --------------------------------------------------------------- units
## Visual scale per unit type (sim radius is ~0.3 tiles; models are drawn ~2x for readability).
## Workers are drawn smaller than soldiers so the two read apart at default zoom (#16).
const UNIT_SCALE := {"worker": 1.35, "infantry": 1.75, "tank": 1.4}

## Procedural 3D units: distinct silhouettes (short worker with pack, tall rifleman, wide tank
## with a rotating turret), team-coloured fresnel outline + neon ground ring.
func _build_unit() -> void:
	_body = Node3D.new()
	_model_root.add_child(_body)
	var hack := faction == "hackers"
	var brass := Mats.metal(Art.BRASS, 0.35, 0.9)
	var brass_d := Mats.metal(Art.BRASS_DARK, 0.4, 0.85)
	var dark := Mats.metal(Color(0.22, 0.23, 0.27), 0.5, 0.6)
	# Hackers: deep saturated teal so cyan light/rim reads as colour, not washed-out white
	var cloth := Mats.matte(Color(0.03, 0.13, 0.19), 0.55) if hack else Mats.matte(Color(0.26, 0.25, 0.28))
	var team_glow := Mats.glow(_team, 2.6)
	var acc := Mats.glow(Art.faction_accent(faction), 2.2)
	match type:
		"worker":
			height = 0.75
			footprint = 0.7
			if hack:
				_cyl(_body, 0.05, 0.06, 0.16, dark, Vector3(0.0, 0.08, 0.08))
				_cyl(_body, 0.05, 0.06, 0.16, dark, Vector3(0.0, 0.08, -0.08))
				_cyl(_body, 0.15, 0.18, 0.3, cloth, Vector3(0, 0.3, 0))
				_sphere(_body, 0.12, cloth, Vector3(0.02, 0.54, 0))
				_box(_body, Vector3(0.05, 0.05, 0.18), team_glow, Vector3(0.12, 0.55, 0), true)
				_box(_body, Vector3(0.2, 0.28, 0.26), brass, Vector3(-0.19, 0.36, 0))           # pack
				_cyl(_body, 0.03, 0.03, 0.12, team_glow, Vector3(-0.19, 0.44, 0.15), Vector3.ZERO, 8, true)  # team light, off the cargo spot
				_box(_body, Vector3(0.3, 0.05, 0.05), brass, Vector3(0.2, 0.3, 0.12))            # wrench arm
				_box(_body, Vector3(0.06, 0.1, 0.1), brass_d, Vector3(0.36, 0.3, 0.12))
			else:
				_box(_body, Vector3(0.36, 0.1, 0.08), dark, Vector3(0, 0.05, 0.12))             # treads
				_box(_body, Vector3(0.36, 0.1, 0.08), dark, Vector3(0, 0.05, -0.12))
				_box(_body, Vector3(0.3, 0.3, 0.3), brass, Vector3(0, 0.27, 0))                # torso: light brass reads on dark streets
				_box(_body, Vector3(0.31, 0.05, 0.31), team_glow, Vector3(0, 0.33, 0), true)   # team chest band
				_box(_body, Vector3(0.2, 0.14, 0.22), brass_d, Vector3(0.02, 0.5, 0))
				_box(_body, Vector3(0.04, 0.05, 0.18), team_glow, Vector3(0.12, 0.51, 0), true)
				_box(_body, Vector3(0.22, 0.16, 0.06), dark, Vector3(0.04, 0.22, 0.2))          # briefcase
				_cyl(_body, 0.015, 0.015, 0.22, brass, Vector3(-0.06, 0.66, 0))
				_sphere(_body, 0.035, acc, Vector3(-0.06, 0.78, 0), true)
			_carry = _box(_body, Vector3(0.26, 0.2, 0.26), Mats.glow(CARRY_COL, CARRY_ENERGY), Vector3(-0.2, 0.72, 0), true)
		"infantry":
			height = 1.1
			footprint = 0.75
			var r := 0.13 if hack else 0.16
			_cyl(_body, 0.05, 0.06, 0.3, dark, Vector3(0, 0.15, 0.07))
			_cyl(_body, 0.05, 0.06, 0.3, dark, Vector3(0, 0.15, -0.07))
			_cyl(_body, r, r * 0.8, 0.4, cloth, Vector3(0, 0.5, 0))
			if hack:
				_cyl(_body, 0.02, 0.14, 0.26, cloth, Vector3(0, 0.83, 0))                   # hood
				_cyl(_body, r * 1.04, r * 1.0, 0.05, team_glow, Vector3(0, 0.56, 0), Vector3.ZERO, 12, true)  # chest band
				_box(_body, Vector3(0.04, 0.04, 0.16), team_glow, Vector3(0.1, 0.79, 0), true)
				_box(_body, Vector3(0.03, 0.34, 0.03), team_glow, Vector3(-0.13, 0.5, 0), true) # spine light
				_box(_body, Vector3(0.6, 0.06, 0.06), dark, Vector3(0.25, 0.58, 0.11))       # rifle
				_box(_body, Vector3(0.42, 0.025, 0.025), acc, Vector3(0.28, 0.62, 0.11), true)
			else:
				_sphere(_body, 0.13, brass, Vector3(0, 0.82, 0))                            # helmet
				_box(_body, Vector3(0.06, 0.045, 0.2), team_glow, Vector3(0.11, 0.82, 0), true)
				_box(_body, Vector3(0.24, 0.1, 0.46), brass, Vector3(0, 0.7, 0))             # pauldrons
				_box(_body, Vector3(0.64, 0.08, 0.08), dark, Vector3(0.26, 0.56, 0.14))      # rifle
				_cyl(_body, 0.05, 0.05, 0.16, brass, Vector3(0.06, 0.56, 0.14), Vector3(0, 0, PI / 2))
				_box(_body, Vector3(0.14, 0.03, 0.03), acc, Vector3(0.5, 0.58, 0.14), true)
				_box(_body, Vector3(0.04, 0.3, 0.3), dark, Vector3(-0.15, 0.5, 0))           # back plate
		"tank":
			_turret = Node3D.new()
			if hack:
				height = 1.0
				footprint = 1.2
				_box(_body, Vector3(1.1, 0.28, 0.72), Mats.metal(Color(0.42, 0.28, 0.16), 0.6, 0.5), Vector3(0, 0.32, 0))
				_box(_body, Vector3(0.4, 0.18, 0.6), Mats.metal(Color(0.35, 0.24, 0.14), 0.6, 0.5), Vector3(0.45, 0.28, 0))
				for wx in [-0.38, 0.0, 0.38]:
					for wz in [-0.4, 0.4]:
						_cyl(_body, 0.16, 0.16, 0.1, dark, Vector3(wx, 0.16, wz), Vector3(PI / 2, 0, 0))
				_box(_body, Vector3(1.08, 0.035, 0.035), team_glow, Vector3(0, 0.47, 0.37), true)
				_box(_body, Vector3(1.08, 0.035, 0.035), team_glow, Vector3(0, 0.47, -0.37), true)
				_cyl(_body, 0.05, 0.07, 0.45, brass, Vector3(-0.48, 0.66, 0.24))             # exhaust
				_turret.position = Vector3(0.0, 0.47, 0)
				_body.add_child(_turret)
				_cyl(_turret, 0.22, 0.27, 0.2, brass, Vector3(0, 0.08, 0))
				_cyl(_turret, 0.05, 0.13, 0.34, dark, Vector3(-0.05, 0.34, 0))              # tesla coil
				_torus(_turret, 0.1, 0.14, Mats.glow(Art.LIME, 2.2), Vector3(-0.05, 0.36, 0))
				_sphere(_turret, 0.11, Mats.glow(Art.LIME, 2.6), Vector3(-0.05, 0.56, 0), true)
				_cyl(_turret, 0.05, 0.05, 0.7, dark, Vector3(0.42, 0.1, 0), Vector3(0, 0, PI / 2))
				_sphere(_turret, 0.06, acc, Vector3(0.78, 0.1, 0), true)
			else:
				height = 1.15
				footprint = 1.4
				_box(_body, Vector3(1.4, 0.42, 0.9), brass, Vector3(0, 0.4, 0))
				_box(_body, Vector3(0.3, 0.3, 0.86), brass_d, Vector3(0.7, 0.36, 0))
				_box(_body, Vector3(1.5, 0.26, 0.24), dark, Vector3(0, 0.15, 0.48))           # treads
				_box(_body, Vector3(1.5, 0.26, 0.24), dark, Vector3(0, 0.15, -0.48))
				_box(_body, Vector3(1.42, 0.045, 0.045), team_glow, Vector3(0, 0.62, 0.46), true)
				_box(_body, Vector3(1.42, 0.045, 0.045), team_glow, Vector3(0, 0.62, -0.46), true)
				_cyl(_body, 0.08, 0.1, 0.55, dark, Vector3(-0.55, 0.85, 0.28))               # chimney
				_cyl(_body, 0.08, 0.1, 0.55, dark, Vector3(-0.55, 0.85, -0.28))
				_turret.position = Vector3(0.05, 0.62, 0)
				_body.add_child(_turret)
				_box(_turret, Vector3(0.66, 0.3, 0.6), brass_d, Vector3(0, 0.15, 0))
				_box(_turret, Vector3(0.3, 0.12, 0.4), brass, Vector3(-0.1, 0.35, 0))
				_cyl(_turret, 0.075, 0.075, 1.0, dark, Vector3(0.78, 0.17, 0), Vector3(0, 0, PI / 2))
				_cyl(_turret, 0.11, 0.11, 0.14, brass, Vector3(1.26, 0.17, 0), Vector3(0, 0, PI / 2))
				_box(_turret, Vector3(0.05, 0.08, 0.34), team_glow, Vector3(0.34, 0.24, 0), true)
		_:
			height = 0.6
			_sphere(_body, 0.25, team_glow, Vector3(0, 0.3, 0), true)
	var sc := float(UNIT_SCALE.get(type, 1.5))
	_body.scale = Vector3.ONE * sc
	height *= sc
	footprint *= sc
	# team outline (fresnel rim) on every solid part
	# cyan has both G and B near 1, so additive light blooms it toward white: rim with a deeper cyan
	var rim := Mats.rim(Color(0.0, 0.55, 1.0) if _team.b > _team.r else _team, 0.7)
	# #18: each rim overlay and each shadow caster is an extra draw per part. Tiny details
	# (straps, lenses, barrels) get neither; only the major parts cast the unit's shadow.
	var solids: Array = []
	var biggest := 0.0
	for mi in _body.find_children("*", "MeshInstance3D", true, false):
		if not mi.has_meta("glow"):
			var vol := _part_volume(mi as MeshInstance3D)
			solids.append([mi, vol])
			biggest = maxf(biggest, vol)
	for e in solids:
		var mi: MeshInstance3D = e[0]
		var rel: float = e[1] / maxf(biggest, 1e-6)
		if rel >= 0.04:
			mi.material_overlay = rim
		if rel < 0.25:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_team_base(footprint)

## Neon ring + soft team-coloured pool under a unit.
func _team_base(fp: float) -> void:
	if Look.on("discs"):
		# one quad: contact shadow + thin team ring (#49); the glowing disc hid the unit
		var pm := PlaneMesh.new()
		pm.size = Vector2(fp * 1.36, fp * 1.36)
		var base := _mesh(_model_root, pm, Mats.unit_base(_team), Vector3(0, 0.03, 0), Vector3.ZERO, true)
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		return
	var ring := _torus(_model_root, fp * 0.42, fp * 0.42 + 0.06, Mats.glow(_team, 2.2), Vector3(0, 0.03, 0))
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var under := _cyl(_model_root, fp * 0.52, fp * 0.52, 0.01, Mats.additive(Color(_team.r, _team.g, _team.b, 0.16)), Vector3(0, 0.015, 0), Vector3.ZERO, 20, true)
	under.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# --------------------------------------------------------------- buildings
## Local positions (in _model_root space) of steam vents; WorldView puffs steam from them.
var vents: Array = []
var _spin: Node3D

## Team neon outline around a w x d rectangle at height y.
func _trim(y: float, w: float, d: float, mat: Material, t := 0.05) -> void:
	_box(_model_root, Vector3(w, t, t), mat, Vector3(0, y, d * 0.5), true)
	_box(_model_root, Vector3(w, t, t), mat, Vector3(0, y, -d * 0.5), true)
	_box(_model_root, Vector3(t, t, d), mat, Vector3(w * 0.5, y, 0), true)
	_box(_model_root, Vector3(t, t, d), mat, Vector3(-w * 0.5, y, 0), true)

## Brass pipe run with flanges, along x at (y, z).
func _pipe(x0: float, x1: float, y: float, z: float, r: float, mat: Material) -> void:
	_cyl(_model_root, r, r, absf(x1 - x0), mat, Vector3((x0 + x1) * 0.5, y, z), Vector3(0, 0, PI / 2), 8)
	for x in [x0, (x0 + x1) * 0.5, x1]:
		_cyl(_model_root, r * 1.5, r * 1.5, 0.05, mat, Vector3(x, y, z), Vector3(0, 0, PI / 2), 8)

func _stack(pos: Vector3, r: float, h: float, mat: Material, cap: Material) -> void:
	_cyl(_model_root, r * 0.85, r, h, mat, pos + Vector3(0, h * 0.5, 0), Vector3.ZERO, 10)
	_cyl(_model_root, r * 1.15, r * 1.15, 0.08, cap, pos + Vector3(0, h, 0), Vector3.ZERO, 10)
	vents.append(pos + Vector3(0, h + 0.1, 0))

## Distinct silhouettes: HQ = tall tower, barracks = low arched hall + banner,
## factory = sawtooth works with chimneys and crane. Team neon trim on base + roofline.
func _build_building() -> void:
	_body = _model_root
	var s := footprint
	var hack := faction == "hackers"
	var brass := Mats.metal(Art.BRASS, 0.3, 0.9)
	var brass_d := Mats.metal(Art.BRASS_DARK, 0.4, 0.85)
	var iron := Mats.metal(Color(0.24, 0.25, 0.29), 0.5, 0.6)
	var concrete := Mats.matte(Color(0.3, 0.29, 0.32), 0.85)
	var wall := Mats.metal(Color(0.4, 0.29, 0.2), 0.75, 0.35) if hack else Mats.matte(Color(0.42, 0.42, 0.48), 0.45)
	var roof := Mats.metal(Color(0.2, 0.21, 0.25), 0.6, 0.5)
	var glass := Mats.windows(_team)   # dark glass + team-lit windows, not a solid team slab (#33)
	var team_glow := Mats.glow(_team, 2.6)
	var acc := Mats.glow(Art.faction_accent(faction), 2.2)
	# plinth / footprint pad with neon edge
	_box(_model_root, Vector3(s * 0.98, 0.16, s * 0.98), concrete, Vector3(0, 0.08, 0))
	_trim(0.17, s * 0.98, s * 0.98, Mats.glow(_team, 1.5) if Look.on("discs") else team_glow, 0.045 if Look.on("discs") else 0.06)
	match type:
		"hq":
			if hack:
				height = 3.6
				_box(_model_root, Vector3(s * 0.78, 1.3, s * 0.78), wall, Vector3(0, 0.81, 0))
				_trim(1.47, s * 0.78, s * 0.78, team_glow)
				_box(_model_root, Vector3(s * 0.46, 1.5, s * 0.46), iron, Vector3(0, 2.2, 0))       # server spire
				for side in [-1, 1]:
					_box(_model_root, Vector3(0.05, 1.3, s * 0.3), glass, Vector3(side * s * 0.235, 2.2, 0), true)
					_box(_model_root, Vector3(s * 0.3, 1.3, 0.05), glass, Vector3(0, 2.2, side * s * 0.235), true)
				_box(_model_root, Vector3(s * 0.5, 0.1, s * 0.5), brass, Vector3(0, 2.98, 0))
				_cyl(_model_root, 0.05, 0.1, 1.5, brass, Vector3(0.35, 3.7, 0.35))              # mast
				_sphere(_model_root, 0.11, acc, Vector3(0.35, 4.48, 0.35), true)
				_cyl(_model_root, 0.6, 0.06, 0.2, brass_d, Vector3(-0.45, 3.35, -0.35), Vector3(0.7, 0, 0.5))  # dish
				_spin = Node3D.new()
				_spin.position = Vector3(0, 3.25, 0)
				_model_root.add_child(_spin)
				var holo := _torus(_spin, 0.75, 0.82, team_glow, Vector3.ZERO, Vector3(0.35, 0, 0))
				holo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_sign(Vector3(0, 1.0, s * 0.395), Vector2(1.6, 0.42), acc)
				_pipe(-s * 0.38, s * 0.38, 0.45, s * 0.41, 0.07, brass)
				_stack(Vector3(-s * 0.3, 1.47, s * 0.28), 0.12, 0.6, brass, iron)
				_stack(Vector3(s * 0.3, 1.47, -s * 0.28), 0.1, 0.5, brass, iron)
			else:
				height = 4.8
				_box(_model_root, Vector3(s * 0.86, 0.8, s * 0.86), brass_d, Vector3(0, 0.56, 0))
				_trim(0.97, s * 0.86, s * 0.86, team_glow)
				_box(_model_root, Vector3(s * 0.56, 3.0, s * 0.56), glass, Vector3(0, 2.45, 0))
				for y in [1.4, 2.1, 2.8, 3.5]:
					_box(_model_root, Vector3(s * 0.59, 0.08, s * 0.59), brass, Vector3(0, y, 0))
				for cx in [-1, 1]:
					for cz in [-1, 1]:
						_box(_model_root, Vector3(0.06, 3.0, 0.06), team_glow, Vector3(cx * s * 0.285, 2.45, cz * s * 0.285), true)
				_box(_model_root, Vector3(s * 0.38, 0.6, s * 0.38), brass, Vector3(0, 4.2, 0))
				_trim(4.5, s * 0.38, s * 0.38, team_glow)
				_cyl(_model_root, 0.02, 0.08, 1.0, brass, Vector3(0, 5.0, 0))
				_sphere(_model_root, 0.09, Mats.glow(Color(1, 0.15, 0.1), 3.0), Vector3(0, 5.5, 0), true)
				_sign(Vector3(0, 0.62, s * 0.435), Vector2(2.0, 0.34), Mats.glow(Art.AMBER, 2.4))
				_pipe(-s * 0.4, s * 0.4, 0.3, -s * 0.44, 0.08, brass)
				_stack(Vector3(-s * 0.33, 0.97, -s * 0.3), 0.12, 0.7, brass, iron)
			var l := OmniLight3D.new()
			l.light_color = _team
			l.light_energy = 1.2
			l.omni_range = 7.0
			l.position = Vector3(0, 2.5, 0)
			_model_root.add_child(l)
		"barracks":
			height = 1.9
			_box(_model_root, Vector3(s * 0.86, 0.9, s * 0.72), wall, Vector3(0, 0.61, 0))
			var arch := _cyl(_model_root, s * 0.36, s * 0.36, s * 0.86, roof, Vector3(0, 1.06, 0), Vector3(0, 0, PI / 2), 14)
			arch.scale = Vector3(1, 1, 0.55)
			_trim(1.07, s * 0.86, s * 0.72, team_glow)
			# big lit door + banner pole
			_box(_model_root, Vector3(1.1, 0.7, 0.05), Mats.emissive(_team, 1.4), Vector3(0, 0.52, s * 0.365), true)
			_cyl(_model_root, 0.03, 0.03, 1.8, brass, Vector3(s * 0.38, 1.05, s * 0.3))
			_box(_model_root, Vector3(0.5, 0.32, 0.03), team_glow, Vector3(s * 0.38 - 0.27, 1.75, s * 0.3), true)
			if hack:
				_box(_model_root, Vector3(0.5, 0.3, 0.5), iron, Vector3(-0.5, 1.4, -0.25))     # rooftop rig
				_cyl(_model_root, 0.18, 0.18, 0.05, Mats.glow(Art.LIME, 1.6), Vector3(-0.5, 1.57, -0.25), Vector3.ZERO, 12, true)
				_sign(Vector3(-0.75, 0.95, s * 0.365), Vector2(0.6, 0.25), acc)
			else:
				for x in [-0.75, 0.75]:
					_cyl(_model_root, 0.09, 0.09, 0.9, brass, Vector3(x, 0.61, s * 0.37))
				_sign(Vector3(0, 1.0, s * 0.37), Vector2(1.1, 0.2), Mats.glow(Art.AMBER, 2.2))
			_pipe(-s * 0.42, s * 0.42, 0.35, -s * 0.37, 0.06, brass)
			_stack(Vector3(-s * 0.3, 1.06, -s * 0.22), 0.1, 0.55, brass, iron)
		"factory":
			height = 2.6
			_box(_model_root, Vector3(s * 0.9, 1.1, s * 0.82), wall, Vector3(0, 0.71, 0))
			_trim(1.27, s * 0.9, s * 0.82, team_glow)
			for i in 3:
				var z := -s * 0.27 + i * s * 0.27
				var tooth := _box(_model_root, Vector3(s * 0.9, 0.06, s * 0.3), roof, Vector3(0, 1.42, z))
				tooth.rotation.x = -0.5
				_box(_model_root, Vector3(s * 0.88, 0.26, 0.03), Mats.emissive(Art.AMBER, 1.4), Vector3(0, 1.42, z - s * 0.13), true)
			_box(_model_root, Vector3(1.3, 0.85, 0.05), Mats.emissive(Color(1.0, 0.45, 0.1), 2.0), Vector3(0, 0.6, s * 0.415), true)
			_box(_model_root, Vector3(1.4, 0.06, 0.06), team_glow, Vector3(0, 1.06, s * 0.42), true)
			_stack(Vector3(s * 0.3, 1.27, -s * 0.28), 0.17, 1.5, brass, iron)
			_stack(Vector3(s * 0.08, 1.27, -s * 0.3), 0.14, 1.15, brass, iron)
			# gantry crane
			_box(_model_root, Vector3(0.08, 1.7, 0.08), brass_d, Vector3(-s * 0.42, 0.95, s * 0.36))
			_box(_model_root, Vector3(0.08, 1.7, 0.08), brass_d, Vector3(-s * 0.42, 0.95, -s * 0.36))
			_box(_model_root, Vector3(0.1, 0.1, s * 0.8), brass, Vector3(-s * 0.42, 1.8, 0))
			_box(_model_root, Vector3(0.03, 0.5, 0.03), iron, Vector3(-s * 0.42, 1.5, 0.1))
			var gear := _cyl(_model_root, 0.42, 0.42, 0.08, brass, Vector3(s * 0.455, 0.8, 0.2), Vector3(0, 0, PI / 2), 10)
			gear.name = "gear"
			_pipe(-s * 0.4, s * 0.4, 0.35, s * 0.42, 0.06, brass)
			if hack:
				_sign(Vector3(-0.85, 1.0, s * 0.415), Vector2(0.55, 0.22), acc)
		_:
			height = 1.5
			_box(_model_root, Vector3(s * 0.8, 1.2, s * 0.8), wall, Vector3(0, 0.7, 0))

## Construction scaffold (amber neon wireframe); the model rises with progress.
func _build_scaffold() -> void:
	var s := footprint
	_scaffold = Node3D.new()
	add_child(_scaffold)
	# team-coloured corner posts (whose site), amber rails at energy ~1.2 so they don't bloom white
	var wire := Mats.glow(Art.AMBER, 1.2)
	var post := Mats.glow(_team, 1.4)
	for cx in [-1, 1]:
		for cz in [-1, 1]:
			_box(_scaffold, Vector3(0.08, height, 0.08), post, Vector3(cx * s * 0.47, height * 0.5, cz * s * 0.47), true)
	for y in [height * 0.33, height * 0.66, height]:
		_box(_scaffold, Vector3(s * 0.94, 0.04, 0.04), wire, Vector3(0, y, s * 0.47), true)
		_box(_scaffold, Vector3(s * 0.94, 0.04, 0.04), wire, Vector3(0, y, -s * 0.47), true)
		_box(_scaffold, Vector3(0.04, 0.04, s * 0.94), wire, Vector3(s * 0.47, y, 0), true)
		_box(_scaffold, Vector3(0.04, 0.04, s * 0.94), wire, Vector3(-s * 0.47, y, 0), true)
	# build line: a thin frame at the current build height (a full plane washed the site white)
	var bp := Node3D.new()
	bp.name = "buildplane"
	bp.position = Vector3(0, 0.1, 0)
	_scaffold.add_child(bp)
	var edge := Mats.glow(Art.AMBER, 1.3)
	for sz in [1, -1]:
		_box(bp, Vector3(s * 0.94, 0.05, 0.05), edge, Vector3(0, 0, sz * s * 0.47), true)
		_box(bp, Vector3(0.05, 0.05, s * 0.94), edge, Vector3(sz * s * 0.47, 0, 0), true)
	_box(bp, Vector3(s * 0.94, 0.02, s * 0.94), Mats.additive(Color(1.0, 0.6, 0.2, 0.08)), Vector3.ZERO, true)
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
	# selection ring sits well outside the team ring (units) / plinth (buildings) so it reads
	var rr := footprint * (0.66 if kind == "unit" else 0.62)
	_ring = _torus(self, rr, rr + (0.1 if kind == "unit" else 0.14), Mats.glow(c, 3.2), Vector3(0, 0.06, 0))
	_ring.scale = Vector3.ONE
	_ring.visible = false

func set_ring_color(c: Color) -> void:
	if _ring:
		_ring.material_override = Mats.glow(c, 3.2)
