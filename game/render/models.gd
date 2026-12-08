class_name Models
extends RefCounted
## 3D model loading for EntityVisual / WorldView (#16). Reads "model.*" ids from
## art_manifest.json (CC0 Kenney packs under assets/models/, see ASSETS.md). Every lookup
## returns {} / null when a model is missing so callers keep the procedural primitives.
##
## Entry fields (all optional except path):
##   path         glTF scene (.glb)
##   height       target height in tiles (units), or
##   fit          largest footprint side as a fraction of the entity footprint (buildings)
##   yaw          degrees about +Y applied after load; EntityVisual models face +X
##   recolor      {material name: "#rrggbb"} faction palette for the pack's flat materials
##   team         [material names] replaced by the owner's team colour (glowing trim)
##   team_glow    {material name: energy} dark glass lit in the team colour
##   emit         {material name: ["#rrggbb", energy]} fixed-colour glowing surfaces
##   parts        [{path, pos: [x, y, z] in footprint units, yaw, size (fraction of footprint)}]
##   anims        {idle, move, work, attack: animation names} (skinned characters)
##   carry        [x, y, z] carried-brass crate, as fractions of the unit height
##   hand         {path, bone, pos, rot, size} prop held in a bone (infantry weapon)
##   turret       {path, pos: [x, y, z] in height units, yaw, size} rotating tank turret

static var enabled := true
static var _mesh_cache := {}

static func entry(id: String) -> Dictionary:
	if not enabled:
		return {}
	var e := Art.entry(id)
	if e.is_empty() or Art.path(id) == "":
		return {}
	return e

## First id in `ids` with a loadable model ({} if none).
static func first(ids: Array) -> Dictionary:
	for id in ids:
		var e := entry(id)
		if not e.is_empty():
			return e
	return {}

static func scene(p: String) -> Node3D:
	if p == "" or not ResourceLoader.exists(p):
		return null
	var ps := Art.res(p) as PackedScene
	return ps.instantiate() as Node3D if ps else null

## Bounds of every mesh under `n`, in n's local space.
static func bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first_box := true
	var inv := n.global_transform.affine_inverse() if n.is_inside_tree() else Transform3D.IDENTITY
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		var xf := _rel(mi, n) if not n.is_inside_tree() else inv * mi.global_transform
		var b: AABB = xf * mi.get_aabb()
		box = b if first_box else box.merge(b)
		first_box = false
	return box

static func _rel(c: Node3D, root: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = c
	while n != root and n is Node3D:
		xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf

## Load `p`, centre its footprint on the origin with the base at y = 0, scale it so its height
## is `height` (if > 0) or its largest footprint side is `fit_size`, then rotate by `yaw_deg`.
## Returns a holder node (scale/yaw live on the holder, the instance keeps its own transform).
static func placed(p: String, height: float, fit_size: float, yaw_deg: float = 0.0) -> Node3D:
	var inst := scene(p)
	if inst == null:
		return null
	var holder := Node3D.new()
	holder.name = p.get_file().get_basename()
	holder.add_child(inst)
	var b := bounds(inst)
	var s := 1.0
	if height > 0.0:
		s = height / maxf(b.size.y, 0.01)
	elif fit_size > 0.0:
		s = fit_size / maxf(maxf(b.size.x, b.size.z), 0.01)
	var c := b.get_center()
	inst.position -= Vector3(c.x, b.position.y, c.z)
	holder.scale = Vector3.ONE * s
	holder.rotation.y = deg_to_rad(yaw_deg)
	return holder

## Faction palette (`recolor`), glowing surfaces (`emit`: {name: ["#rrggbb", energy]}) and team
## colour (`team`) on the pack's named materials, from a manifest entry. Returns
## [[MeshInstance3D, surface, glow material], ...] for the team/emit surfaces so EntityVisual can
## dim them on construction sites and remembered buildings.
static func paint(n: Node3D, e: Dictionary, team: Color) -> Array:
	var recolor: Dictionary = e.get("recolor", {})
	var emit: Dictionary = e.get("emit", {})
	var team_names: Array = e.get("team", [])
	var team_energy := float(e.get("team_energy", 1.3))
	var team_glow: Dictionary = e.get("team_glow", {})   # {name: energy}: team-tinted glass
	var glow: Array = []
	for c in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var m := mi.mesh.surface_get_material(i)
			var nm := m.resource_name if m else ""
			var mat: Material = null
			if nm in team_names:
				mat = Mats.emissive(team, team_energy, Color(team.r, team.g, team.b) * 0.35)
				glow.append([mi, i, mat])
			elif team_glow.has(nm):
				mat = Mats.emissive(team, float(team_glow[nm]), Color(0.02, 0.03, 0.05))
				glow.append([mi, i, mat])
			elif emit.has(nm):
				var es: Array = emit[nm]
				var ec := Color(str(es[0]))
				mat = Mats.emissive(ec, float(es[1]) if es.size() > 1 else 1.3, ec * 0.4)
				glow.append([mi, i, mat])
			elif recolor.has(nm):
				var spec = recolor[nm]
				var col := Color(str(spec[0] if spec is Array else spec))
				var rough := float(spec[1]) if spec is Array and spec.size() > 1 else 0.45
				var metal := float(spec[2]) if spec is Array and spec.size() > 2 else 0.6
				mat = Mats.metal(col, rough, metal)
			if mat:
				mi.set_surface_override_material(i, mat)
	return glow

const KIT_SHADER := preload("res://render/kit/kit_night.gdshader")
const KIT_FADE_SHADER := preload("res://render/kit/kit_night_fade.gdshader")
static var _kit_cache := {}

## Night material for a City Kit mesh (see kit/kit_night.gdshaderinc), sampling the pack
## colormap of `src` (the mesh's own material). `tint.a` > 0 recolours the lit windows.
static func kit_material(src: Material, seed: float, tint: Color = Color(0, 0, 0, 0), fade := false) -> ShaderMaterial:
	var tex: Texture2D = (src as BaseMaterial3D).albedo_texture if src is BaseMaterial3D else null
	var key := "%s|%.1f|%s|%s" % [tex.resource_path if tex else "-", seed, tint.to_html(), fade]
	if not _kit_cache.has(key):
		var m := ShaderMaterial.new()
		m.shader = KIT_FADE_SHADER if fade else KIT_SHADER
		if tex:
			m.set_shader_parameter("colormap", tex)
		m.set_shader_parameter("seed", seed)
		m.set_shader_parameter("tint", tint)
		_kit_cache[key] = m
	return _kit_cache[key]

## First mesh of a single-mesh scene (city kit buildings) with its transform, cached.
## Returns [Mesh, Transform3D, AABB] or [] if missing.
static func mesh_of(p: String) -> Array:
	if _mesh_cache.has(p):
		return _mesh_cache[p]
	var out: Array = []
	var inst := scene(p)
	if inst:
		var mis := inst.find_children("*", "MeshInstance3D", true, false)
		if mis.size() > 0:
			var mi: MeshInstance3D = mis[0]
			var xf := _rel(mi, inst)
			out = [mi.mesh, xf, xf * mi.get_aabb()]
		inst.free()
	_mesh_cache[p] = out
	return out

static func v3(a: Variant, fallback := Vector3.ZERO) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return fallback
