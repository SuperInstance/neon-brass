class_name SimFactory
extends RefCounted
## Late-bound construction of other lanes' classes so the UI works before they land.
## Real files are preferred; ui/dev/ stand-ins are used only when they are missing.

const SIM_PATH := "res://sim/sim.gd"
const FAKE_SIM_PATH := "res://ui/dev/fake_sim.gd"
const DEV_BOT_PATH := "res://ui/dev/dev_bot.gd"
const CATALOG_PATH := "res://ai/model_catalog.gd"
const DEFAULT_MAP := "res://data/maps/district_one.json"

static func using_fake_sim() -> bool:
	return not ResourceLoader.exists(SIM_PATH)

static func create_sim(config: Dictionary) -> Object:
	var path := SIM_PATH if not using_fake_sim() else FAKE_SIM_PATH
	if path == FAKE_SIM_PATH:
		push_warning("[ui] res://sim/sim.gd missing - using ui/dev/fake_sim.gd")
	var script: GDScript = load(path)
	return script.new(config)

## Map JSON for rendering. Prefers the file named in config; falls back to the
## fake sim's procedural map (exposed as `map_data`).
static func load_map(config: Dictionary, sim: Object) -> Dictionary:
	var p := str(config.get("map", DEFAULT_MAP))
	if FileAccess.file_exists(p):
		var d = JSON.parse_string(FileAccess.get_file_as_string(p))
		if d is Dictionary:
			return d
	if sim and "map_data" in sim:
		return sim.map_data
	return {"name": "empty", "width": 64, "height": 64, "tiles": [], "starts": [{"x": 8, "y": 8}, {"x": 55, "y": 55}], "resources": []}

## Controller per §6 controller config. Returns null for humans.
## Tries the AI lane's files first, in order; falls back to the dev bot.
static func create_controller(cfg: Dictionary, player: int) -> Object:
	var t := str(cfg.get("type", "scripted"))
	if t == "human":
		return null
	var c: Object = null
	# 1) a factory the AI lane may provide
	for fp in ["res://ai/controller_factory.gd", "res://ai/controllers.gd"]:
		if c == null and ResourceLoader.exists(fp):
			var f: GDScript = load(fp)
			for m in f.get_script_method_list():
				if m.name in ["create", "make", "create_controller"]:
					var is_static: bool = (int(m.flags) & METHOD_FLAG_STATIC) != 0
					c = f.call(m.name, cfg, player) if is_static else f.new().call(m.name, cfg, player)
					break
	# 2) well-known per-type scripts
	if c == null:
		var cands: Array = []
		match t:
			"scripted": cands = ["res://ai/scripted_bot.gd", "res://ai/scripted_controller.gd", "res://ai/bot.gd"]
			"llm": cands = ["res://ai/llm_controller.gd", "res://ai/llm_bot.gd"]
			"remote_api": cands = ["res://ai/remote_controller.gd", "res://ai/llm_controller.gd"]
		for cp in cands:
			if ResourceLoader.exists(cp):
				var s: GDScript = load(cp)
				c = _try_new(s, cfg, player)
				if c:
					break
	if c == null:
		c = load(DEV_BOT_PATH).new(player, str(cfg.get("level", "normal")))
		if t != "scripted":
			c.set_meta("fallback_note", "%s controller not available yet (AI lane) - running dev bot" % t)
	if "player" in c:
		c.player = player
	return c

static func _try_new(s: GDScript, cfg: Dictionary, player: int) -> Object:
	# Accept _init(), _init(cfg), _init(cfg, player), _init(player, cfg)
	var argc := 0
	for m in s.get_script_method_list():
		if m.name == "_init":
			argc = m.args.size()
	match argc:
		0:
			var o: Object = s.new()
			if o.has_method("configure"):
				o.configure(cfg)
			elif o.has_method("setup"):
				o.setup(cfg)
			return o
		1: return s.new(cfg)
		_: return s.new(cfg, player)

## Model catalog entries for the picker: [{id, label, backend, model, ...}]
static func model_catalog() -> Array:
	if ResourceLoader.exists(CATALOG_PATH):
		var s: GDScript = load(CATALOG_PATH)
		var src: Variant = null
		for m in s.get_script_method_list():
			if m.name in ["entries", "list_models", "models", "catalog", "all", "list"]:
				src = s.call(m.name) if (int(m.flags) & METHOD_FLAG_STATIC) != 0 else s.new().call(m.name)
				break
		if src == null:
			var consts := s.get_script_constant_map()
			for k in ["MODELS", "CATALOG", "ENTRIES"]:
				if consts.has(k):
					src = consts[k]
					break
		if src is Array and not src.is_empty():
			var out: Array = []
			for e in src:
				if e is Dictionary:
					out.append(e)
				elif e is String:
					out.append({"id": e, "label": e, "backend": "ollama", "model": e})
			return out
	# stub until the AI lane lands
	return [
		{"id": "qwen2.5-7b-ollama", "label": "Qwen2.5 7B Instruct (Ollama)", "backend": "ollama", "model": "qwen2.5:7b-instruct", "base_url": "http://127.0.0.1:11434"},
		{"id": "gemma3-4b-ollama", "label": "Gemma 3 4B (Ollama)", "backend": "ollama", "model": "gemma3:4b", "base_url": "http://127.0.0.1:11434"},
		{"id": "llama-server-local", "label": "llama-server (local GGUF)", "backend": "llama_server", "model": "local", "base_url": "http://127.0.0.1:8080"},
		{"id": "mlx-local", "label": "MLX server (local)", "backend": "mlx", "model": "local", "base_url": "http://127.0.0.1:8081"},
	]

## A city map for decorative backdrops (menu): the real default map if present,
## else the dev fake sim's procedural district.
static func backdrop_map() -> Dictionary:
	if FileAccess.file_exists(DEFAULT_MAP):
		var d = JSON.parse_string(FileAccess.get_file_as_string(DEFAULT_MAP))
		if d is Dictionary and d.has("tiles"):
			return d
	return load(FAKE_SIM_PATH).new({}).map_data
