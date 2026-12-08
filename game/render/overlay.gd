class_name WorldOverlay
extends Control
## 2D layer over the 3D world: health/progress bars, selection box, rally lines,
## cursor mode hint. Pure drawing; state is pushed in by GameScreen.

var world: WorldView
var selection: Array = []
var drag_rect := Rect2()
var dragging := false
var mode_hint := ""
var show_all_bars := false
var local_player := 0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)

func _process(_d: float) -> void:
	queue_redraw()

func _draw() -> void:
	if world == null or world.cam == null:
		return
	var pt := Perf.t0()
	_draw_inner()
	Perf.add("overlay", pt)

func _draw_inner() -> void:
	var sel := {}
	for i in selection:
		sel[i] = true
	for id in world.visuals:
		var v: EntityVisual = world.visuals[id]
		if v.kind == "resource" and not sel.has(id):
			continue
		var hp := int(v.data.get("hp", 0))
		var mhp := maxi(1, int(v.data.get("max_hp", 1)))
		var prog := float(v.data.get("progress", 1.0))
		var show: bool = sel.has(id) or hp < mhp or show_all_bars or id == world.hovered_id or prog < 1.0
		if not show or v.last_known:
			continue
		var sp = world.screen_pos(id, 0.25)
		if sp == null:
			continue
		var zoom := clampf(22.0 / world.cam.dist, 0.6, 1.6)
		var w := (22.0 if v.kind == "unit" else 56.0) * zoom * (1.4 if v.type == "tank" else 1.0)
		var h := 2.5 * zoom + 1.0
		var r := Rect2(sp - Vector2(w * 0.5, 0), Vector2(w, h))
		if v.kind == "resource":
			var amt := float(v.data.get("amount", 0))
			draw_rect(r.grow(1), Color(0, 0, 0, 0.8))
			draw_rect(Rect2(r.position, Vector2(w * clampf(amt / 4000.0, 0, 1), h)), Art.AMBER)
			continue
		var f := clampf(float(hp) / mhp, 0.0, 1.0)
		var col := Color(0.3, 1.0, 0.45).lerp(Color(1.0, 0.85, 0.2), 1.0 - f) if f > 0.5 else Color(1.0, 0.85, 0.2).lerp(Color(1.0, 0.2, 0.2), 1.0 - f * 2.0)
		if v.owner_id != local_player and local_player >= 0:
			col = Color(1.0, 0.3, 0.35)
		elif local_player < 0:
			col = Art.team_color(v.owner_id).lightened(0.2)
		draw_rect(r.grow(1), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(r.position, Vector2(w * f, h)), col)
		if v.kind == "building" and prog < 1.0:
			var pr := Rect2(r.position + Vector2(0, h + 2), Vector2(w, h))
			draw_rect(pr.grow(1), Color(0, 0, 0, 0.85))
			draw_rect(Rect2(pr.position, Vector2(w * prog, h)), Art.AMBER)
		elif v.kind == "building":
			var q: Array = v.data.get("queue", [])
			if not q.is_empty() and q[0] is Dictionary and q[0].has("left_ticks"):
				pass
		if v.kind == "unit" and int(v.data.get("carrying", 0)) > 0:
			draw_circle(r.position + Vector2(w + 5, h * 0.5), 2.5 * zoom, Art.AMBER)
	# rally lines for selected own buildings
	for id in selection:
		var v: EntityVisual = world.visuals.get(id)
		if v == null or v.kind != "building":
			continue
		var rl = v.data.get("rally", null)
		if rl is Dictionary and rl.has("x"):
			var a := world.cam.camera.unproject_position(v.global_position + Vector3(0, 0.3, 0))
			var b := world.cam.camera.unproject_position(Vector3(float(rl.x), 0.05, float(rl.y)))
			draw_dashed_line(a, b, Color(0.3, 1.0, 0.45, 0.8), 2.0, 8.0)
			draw_circle(b, 5.0, Color(0.3, 1.0, 0.45, 0.9))
	if dragging and drag_rect.size.length() > 4.0:
		var rr := drag_rect.abs()
		draw_rect(rr, Color(0.3, 1.0, 0.6, 0.08))
		draw_rect(rr, Color(0.3, 1.0, 0.6, 0.9), false, 1.5)
	if mode_hint != "":
		var mp := get_local_mouse_position()
		var font := get_theme_default_font()
		draw_string_outline(font, mp + Vector2(18, 30), mode_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, UiTheme.FS_BODY, 5, Color(0, 0, 0, 0.9))
		draw_string(font, mp + Vector2(18, 30), mode_hint, HORIZONTAL_ALIGNMENT_LEFT, -1, UiTheme.FS_BODY, Art.AMBER)
