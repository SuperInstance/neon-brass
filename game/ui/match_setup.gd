class_name MatchSetup
extends Control
## Match setup: faction + controller per slot, model picker (AI lane catalog),
## seed/map/speed. Start builds the spec §6 config dict.

signal start(config: Dictionary)
signal back

const CONTROLLERS := [
	["Human", {"type": "human"}],
	["Scripted · easy", {"type": "scripted", "level": "easy"}],
	["Scripted · normal", {"type": "scripted", "level": "normal"}],
	["Scripted · hard", {"type": "scripted", "level": "hard"}],
	["Local LLM", {"type": "llm"}],
	["Remote API model", {"type": "remote_api"}],
]

var spectate_preset := false
var _slots: Array = []     # [{faction:OptionButton, ctrl:OptionButton, model:OptionButton, model_box, remote_box, remote_model:LineEdit, key_env:LineEdit}]
var _catalog: Array = []
var _seed: SpinBox
var _map: OptionButton
var _maps: Array = []
var _speed: OptionButton
var _warn: Label

static func quick_config(f0: String, f1: String, c0: Dictionary = {"type": "human"}, c1: Dictionary = {"type": "scripted", "level": "normal"}, seed: int = -1) -> Dictionary:
	var ts := Time.get_datetime_string_from_system().replace(":", "").replace("-", "").replace("T", "_")
	return {
		"seed": seed if seed >= 0 else randi() % 100000,
		"map": default_map(),
		"max_ticks": 72000,
		"players": [{"faction": f0, "controller": c0}, {"faction": f1, "controller": c1}],
		"time_mode": "realtime",
		"speed": 1.0,
		"fixed_latency_ticks": 0,
		"trace_path": "traces/ui/ui_%s.jsonl" % ts,
		"replay_path": "recordings/ui/ui_%s.replay.json" % ts,
		"headless": false,
	}

static func list_maps() -> Array:
	var out: Array = []
	var d := DirAccess.open("res://data/maps")
	if d:
		for f in d.get_files():
			if f.ends_with(".json"):
				out.append("res://data/maps/" + f)
	out.sort()
	return out

static func default_map() -> String:
	var maps := list_maps()
	if "res://data/maps/district_one.json" in maps or maps.is_empty():
		return "res://data/maps/district_one.json"
	return maps[0]

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_catalog = SimFactory.model_catalog()
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", UiTheme.panel(Art.CYAN.darkened(0.4)))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -560
	p.offset_right = 560
	p.offset_top = -330
	p.offset_bottom = 330
	add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(UiTheme.neon_label("SPECTATE: AI vs AI" if spectate_preset else "MATCH SETUP", 32, Art.CYAN))
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 20)
	v.add_child(slots)
	for i in 2:
		slots.add_child(_slot_card(i))
	var opts := HBoxContainer.new()
	opts.add_theme_constant_override("separation", 14)
	v.add_child(opts)
	opts.add_child(UiTheme.label("Seed", 14, Art.TEXT_DIM))
	_seed = SpinBox.new()
	_seed.max_value = 999999
	_seed.value = randi() % 10000
	opts.add_child(_seed)
	opts.add_child(UiTheme.label("   Map", 14, Art.TEXT_DIM))
	_map = OptionButton.new()
	_maps = list_maps()
	if _maps.is_empty():
		_maps = [default_map()]
	for m in _maps:
		_map.add_item(str(m).get_file().get_basename().replace("_", " ").capitalize())
	opts.add_child(_map)
	opts.add_child(UiTheme.label("   Speed", 14, Art.TEXT_DIM))
	_speed = OptionButton.new()
	for s in ["0.5x", "1x", "2x", "4x", "8x"]:
		_speed.add_item(s)
	_speed.select(1)
	opts.add_child(_speed)
	_warn = UiTheme.label("", 13, Art.AMBER)
	_warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_warn)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(spacer)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	v.add_child(row)
	var bk := UiTheme.button("‹ Back", func(): back.emit())
	bk.custom_minimum_size = Vector2(140, 44)
	row.add_child(bk)
	var sp2 := Control.new()
	sp2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp2)
	var go := UiTheme.button("START MATCH ›", func(): _start())
	go.custom_minimum_size = Vector2(240, 48)
	go.add_theme_font_size_override("font_size", 20)
	row.add_child(go)
	_refresh()

func _slot_card(i: int) -> Control:
	var col := Art.team_color(i)
	var pc := PanelContainer.new()
	pc.add_theme_stylebox_override("panel", UiTheme.panel(col.darkened(0.3)))
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.custom_minimum_size = Vector2(0, 300)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	pc.add_child(v)
	v.add_child(UiTheme.neon_label("PLAYER %d" % (i + 1), 22, col))
	var slot := {}
	var fh := HBoxContainer.new()
	fh.add_child(_lbl("Faction"))
	var fac := OptionButton.new()
	fac.add_item("Hackers — cheap, fast, hijack")
	fac.add_item("Corporate Suits — armour, income")
	fac.select(i)
	fac.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	fh.add_child(fac)
	v.add_child(fh)
	var ch := HBoxContainer.new()
	ch.add_child(_lbl("Controller"))
	var ctrl := OptionButton.new()
	for c in CONTROLLERS:
		ctrl.add_item(c[0])
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if spectate_preset:
		ctrl.select(2 if i == 0 else 4 if not _catalog.is_empty() else 3)
	else:
		ctrl.select(0 if i == 0 else 2)
	ch.add_child(ctrl)
	v.add_child(ch)
	var mb := HBoxContainer.new()
	mb.add_child(_lbl("Model"))
	var model := OptionButton.new()
	for e in _catalog:
		model.add_item(str(e.get("label", e.get("name", e.get("id", "?")))))
	model.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mb.add_child(model)
	v.add_child(mb)
	var note := UiTheme.label("", 12, Art.TEXT_DIM)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(note)
	var rb := VBoxContainer.new()
	var r1 := HBoxContainer.new()
	r1.add_child(_lbl("Model id"))
	var rm := LineEdit.new()
	rm.text = "claude-sonnet-5-5"
	rm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r1.add_child(rm)
	rb.add_child(r1)
	var r2 := HBoxContainer.new()
	r2.add_child(_lbl("Key env var"))
	var ke := LineEdit.new()
	ke.text = "ANTHROPIC_API_KEY"
	ke.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r2.add_child(ke)
	rb.add_child(r2)
	rb.add_child(UiTheme.label("The key is read from this environment variable; it is never written to configs.", 11, Art.TEXT_DIM))
	v.add_child(rb)
	slot = {"faction": fac, "ctrl": ctrl, "model": model, "model_box": mb, "note": note, "remote_box": rb, "remote_model": rm, "key_env": ke}
	ctrl.item_selected.connect(func(_i): _refresh())
	model.item_selected.connect(func(_i): _refresh())
	_slots.append(slot)
	return pc

func _lbl(t: String) -> Label:
	var l := UiTheme.label(t, 14, Art.TEXT_DIM)
	l.custom_minimum_size = Vector2(110, 0)
	return l

func _refresh() -> void:
	var humans := 0
	for s in _slots:
		var c: Dictionary = CONTROLLERS[s.ctrl.selected][1]
		s.model_box.visible = c.type == "llm"
		s.remote_box.visible = c.type == "remote_api"
		s.note.text = ""
		if c.type == "llm" and s.model.selected >= 0 and s.model.selected < _catalog.size():
			var e: Dictionary = _catalog[s.model.selected]
			s.note.text = "backend %s · %s%s" % [e.get("backend", "?"), e.get("model", e.get("id", "")), ("  ·  " + str(e.get("description", e.get("note", "")))) if e.has("description") or e.has("note") else ""]
		if c.type == "human":
			humans += 1
	var w: PackedStringArray = []
	if humans == 2:
		w.append("Two humans share one screen: only Player 1 can be controlled in this build.")
	if humans == 0:
		w.append("No human: spectate mode (free camera, both thinking panels, F2 cycles vision).")
	if not ResourceLoader.exists("res://ai/controller_factory.gd"):
		w.append("AI lane controllers not merged yet: LLM/remote slots run the dev bot.")
	_warn.text = "  ".join(w)

func build_config() -> Dictionary:
	var f: Array = []
	var c: Array = []
	for s in _slots:
		f.append("hackers" if s.faction.selected == 0 else "suits")
		var base: Dictionary = (CONTROLLERS[s.ctrl.selected][1] as Dictionary).duplicate()
		match str(base.type):
			"llm":
				if s.model.selected >= 0 and s.model.selected < _catalog.size():
					var e: Dictionary = _catalog[s.model.selected]
					for k in e:
						if k in ["label", "description", "note", "size_mb", "hf_repo", "files"]:
							continue
						base[k] = e[k]
					if e.has("id") and not base.has("model_id"):
						base["model_id"] = e.id
				base["think_ms_per_tick"] = 50
				base["max_think_ms"] = 20000
			"remote_api":
				base["model"] = s.remote_model.text.strip_edges()
				base["api_key_env"] = s.key_env.text.strip_edges()
				base["provider"] = "anthropic" if base.model.begins_with("claude") else "openai_compat"
				base["max_think_ms"] = 30000
		c.append(base)
	var cfg := quick_config(f[0], f[1], c[0], c[1], int(_seed.value))
	cfg["map"] = _maps[_map.selected] if _map.selected >= 0 and _map.selected < _maps.size() else default_map()
	cfg["speed"] = [0.5, 1.0, 2.0, 4.0, 8.0][_speed.selected]
	return cfg

func _start() -> void:
	start.emit(build_config())
