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

# --- "Get model" (#29): AiModelDownloader.ensure() per slot, with progress and the free-space guard
## Installed state per catalog choice index: {status: checking|ready|missing|unavailable|
## downloading|error, msg, done, total, phase}. Downloads keep running if the slot switches model.
var _model_state := {}
var _backends := {}          # AiModelDownloader.detect_backends() result; empty while checking
var _overrides := {}         # choice index -> controller config from ensure() (llama-server port)
var _downloads := {}         # choice index -> AiModelDownloader while running
## Test hooks (ui/dev/model_get_check.gd): point at a mock Ollama, force the space guard.
var ollama_url_override := ""
var min_free_override := -1
## llama-server processes started from this screen; main.gd stops them on quit.
static var spawned_pids: Array = []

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
	_catalog = SimFactory.model_choices()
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
	_detect_backends()

func _exit_tree() -> void:
	for dl in _downloads.values():
		dl.cancel()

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
		model.add_item(str(e.label))
	model.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mb.add_child(model)
	v.add_child(mb)
	var gr := HBoxContainer.new()
	gr.add_theme_constant_override("separation", 10)
	var get_btn := UiTheme.button("Get model", func(): _on_get_pressed(i))
	get_btn.custom_minimum_size = Vector2(150, 34)
	gr.add_child(get_btn)
	var gv := VBoxContainer.new()
	gv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gv.add_theme_constant_override("separation", 2)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 12)
	bar.show_percentage = false
	bar.max_value = 1.0
	gv.add_child(bar)
	var gst := UiTheme.label("", 12, Art.TEXT_DIM)
	gst.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gv.add_child(gst)
	gr.add_child(gv)
	v.add_child(gr)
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
	slot = {"faction": fac, "ctrl": ctrl, "model": model, "model_box": mb, "note": note,
		"get_row": gr, "get_btn": get_btn, "bar": bar, "get_status": gst, "remote_box": rb, "remote_model": rm, "key_env": ke}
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
		s.get_row.visible = c.type == "llm" and s.model.selected >= 0 and s.model.selected < _catalog.size()
		s.note.text = ""
		if c.type == "llm" and s.model.selected >= 0 and s.model.selected < _catalog.size():
			s.note.text = str(_catalog[s.model.selected].note)
			_show_model_state(s, s.model.selected)
		if c.type == "human":
			humans += 1
	var w: PackedStringArray = []
	if humans == 2:
		w.append("Hotseat: both players share this screen. F4 passes the seat (the match pauses and the screen is hidden while you swap).")
	if humans == 0:
		w.append("No human: spectate mode (free camera, both thinking panels, F2 cycles vision).")
	for s in _slots:
		var c: Dictionary = CONTROLLERS[s.ctrl.selected][1]
		if c.type == "llm" and s.model.selected >= 0 and str(model_state(s.model.selected).status) in ["missing", "error"]:
			w.append("A Local LLM slot's model is not installed yet: press Get model (or ollama pull <tag> yourself).")
			break
	if not _downloads.is_empty():
		w.append("Downloading a model: START waits until it finishes or you cancel it.")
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
					base.merge(_catalog[s.model.selected].controller, true)
					if _overrides.has(s.model.selected):
						base.merge(_overrides[s.model.selected], true)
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
	if not _downloads.is_empty():
		_refresh()
		return
	start.emit(build_config())

# ------------------------------------------------------------------ Get model (#29)
func _downloader() -> AiModelDownloader:
	var dl := AiModelDownloader.new()
	if ollama_url_override != "":
		dl.ollama_url = ollama_url_override
	if min_free_override >= 0:
		dl.min_free_after = min_free_override
	return dl

func _detect_backends() -> void:
	_backends = {}
	_refresh()
	var r: Dictionary = await _downloader().detect_backends()
	if not is_inside_tree():
		return
	_backends = r
	_model_state.clear()
	_refresh()

func model_state(idx: int) -> Dictionary:
	if _model_state.has(idx):
		return _model_state[idx]
	return _compute_state(idx)

## Installed/missing/unavailable for one catalog choice, from the detected backends.
func _compute_state(idx: int) -> Dictionary:
	if idx < 0 or idx >= _catalog.size():
		return {"status": "unavailable", "msg": ""}
	var ch: Dictionary = _catalog[idx]
	var e: Dictionary = ch.get("entry", {})
	var gb := float(e.get("size_gb", 0))
	if _backends.is_empty():
		return {"status": "checking", "msg": "Checking installed models…"}
	if e.get("placeholder", false):
		return {"status": "unavailable", "msg": "Placeholder: this fine-tune is not published yet."}
	match str(ch.get("backend", "ollama")):
		"ollama":
			var ol: Dictionary = _backends.get("ollama", {})
			if not ol.get("running", false):
				return {"status": "unavailable", "msg": "Ollama is installed but not running: start the Ollama app or run `ollama serve`, then reopen this screen." if ol.get("installed", false) else "Ollama not found: install it from ollama.com, or pick a llama-server entry."}
			var tag := str(e.get("ollama", ""))
			for m in ol.get("models", []):
				if str(m) == tag or str(m) == tag + ":latest":
					return {"status": "ready", "msg": "Installed in Ollama (%s)." % tag}
			return {"status": "missing", "msg": "Not installed: %.1f GB download, %s free." % [gb, _free_text(AiModelDownloader.ollama_models_dir())]}
		"llama_server":
			var ls: Dictionary = _backends.get("llama_server", {})
			if not ls.get("installed", false):
				return {"status": "unavailable", "msg": "llama-server not found: install llama.cpp (brew install llama.cpp), or pick an Ollama entry."}
			if AiModelCatalog.new().is_downloaded(e):
				if _overrides.has(idx):
					return {"status": "ready", "msg": "Downloaded; llama-server running at %s." % _overrides[idx].base_url}
				return {"status": "missing", "msg": "Downloaded. Press Start server to launch llama-server with it.", "downloaded": true}
			return {"status": "missing", "msg": "Not downloaded: %.1f GB from Hugging Face, %s free." % [gb, _free_text(AiModelCatalog.MODELS_DIR)]}
	return {"status": "unavailable", "msg": ""}

func _free_text(path: String) -> String:
	var f := AiModelDownloader.free_bytes(path)
	return "%.1f GB" % (f / 1e9) if f >= 0 else "unknown space"

func _show_model_state(s: Dictionary, idx: int) -> void:
	var st := model_state(idx)
	var status := str(st.status)
	s.get_status.text = str(st.get("msg", ""))
	s.get_status.add_theme_color_override("font_color", {"ready": Art.LIME, "error": Color(1, 0.45, 0.45), "unavailable": Art.AMBER}.get(status, Art.TEXT_DIM))
	s.bar.visible = status == "downloading"
	if status == "downloading" and float(st.get("total", 0)) > 0:
		s.bar.value = float(st.done) / float(st.total)
	s.get_btn.visible = status in ["missing", "downloading", "error"]
	s.get_btn.disabled = false
	if status == "downloading":
		s.get_btn.text = "Cancel"
	elif st.get("downloaded", false):
		s.get_btn.text = "Start server"
	else:
		s.get_btn.text = "Retry" if status == "error" else "Get model"

func _on_get_pressed(slot_i: int) -> void:
	var s: Dictionary = _slots[slot_i]
	var idx: int = s.model.selected
	if idx < 0 or idx >= _catalog.size():
		return
	if _downloads.has(idx):
		_downloads[idx].cancel()
		return
	_get_model(idx)

## Runs AiModelDownloader.ensure() for one catalog choice (Ollama pull, or GGUF download +
## llama-server). The downloader refuses when the disk would drop under 2 GB free.
func _get_model(idx: int) -> void:
	var ch: Dictionary = _catalog[idx]
	var e: Dictionary = ch.entry
	var backend := str(ch.backend)
	var dl := _downloader()
	_downloads[idx] = dl
	_model_state[idx] = {"status": "downloading", "msg": "Starting…", "done": 0, "total": 0}
	dl.progress.connect(func(_id: String, done: int, total: int, phase: String) -> void:
		if not is_inside_tree():
			return
		var txt := phase if phase != "" else "downloading"
		if total > 0:
			txt = "%s  %.2f / %.2f GB  (%d%%)" % [txt, done / 1e9, total / 1e9, int(100.0 * done / total)]
		_model_state[idx] = {"status": "downloading", "msg": txt, "done": done, "total": total}
		_refresh())
	_refresh()
	var cfg: Dictionary
	if backend == "llama_server" and AiModelCatalog.new().is_downloaded(e):
		_model_state[idx].msg = "Starting llama-server…"
		_refresh()
		var sv: Dictionary = await dl.spawn_llama_server(AiModelCatalog.new().local_gguf_path(e))
		cfg = AiModelCatalog.new().controller_config(str(e.id), "llama_server", sv.base_url) if sv.ok else {"error": sv.error}
		if sv.ok:
			cfg["server_pid"] = sv.pid
	else:
		cfg = await dl.ensure(e, backend)
	spawned_pids.append_array(dl.spawned_pids)
	if not is_inside_tree():
		return
	_downloads.erase(idx)
	if cfg.has("error"):
		var err := str(cfg.error)
		if dl.cancelled:
			err = "Cancelled." + (" Partial files are kept so the next try resumes." if backend == "llama_server" else "")
		_model_state[idx] = {"status": "error", "msg": err}
	else:
		if backend == "llama_server":
			_overrides[idx] = cfg
			_model_state.erase(idx)
		else:
			var ol: Dictionary = _backends.get("ollama", {})
			if ol.has("models"):
				ol.models.append(str(e.get("ollama", "")))
			_model_state.erase(idx)
	_refresh()
