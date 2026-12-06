extends Node
## Entry point (spec §7). Headless/CLI matches and replay verification belong to the
## HARNESS lane's Runner; everything rendered (menu, play, spectate, rendered replay)
## is handled here.
##
## UI flags (after `--`):
##   (none)                    main menu
##   --play                    quick battle: human (P1 hackers) vs scripted suits
##   --spectate                AI vs AI (scripted vs scripted unless --p0/--p1 given)
##   --match=<cfg.json>        rendered match when the config has "headless": false
##   --replay=<replay.json>    rendered replay playback (thinking from the sidecar)
##   --seed= --p0= --p1= --f0= --f1= --speed=   overrides (same syntax as runner/cli.gd)
##   --ui-selftest[=<png>]    DEV: drive the UI with synthetic input, print pass/fail JSON
##   --screenshot=<png> [--shot-after=<sec>] [--cam=x,y[,dist]]  save a frame and quit (verification)

var _screen: Node
var _args: PackedStringArray
var _shot_path := ""
var _shot_after := 3.0
var _shot_t := 0.0
var _cam_override: Variant = null

func _ready() -> void:
	if Runner.run_from_args(OS.get_cmdline_user_args()):
		return
	_args = OS.get_cmdline_user_args()
	AudioManager.install(get_tree().root)
	Settings.apply()
	_set_cursor()
	get_window().title = "Neon Brass"
	var opts := _opts()
	if opts.has("screenshot"):
		_shot_path = str(opts.screenshot)
		_shot_after = float(opts.get("shot-after", 3.0))
	if opts.has("cam"):
		var p := str(opts.cam).split(",")
		_cam_override = [float(p[0]), float(p[1]), float(p[2]) if p.size() > 2 else -1.0]
	if opts.has("replay"):
		_start_replay(str(opts.replay))
	elif opts.has("match"):
		_start_match({}, _args)
	elif opts.has("spectate"):
		var c0: Dictionary = {"type": "scripted", "level": "normal"}
		var c1: Dictionary = {"type": "scripted", "level": "hard"}
		_start_match(MatchSetup.quick_config(str(opts.get("f0", "hackers")), str(opts.get("f1", "suits")), c0, c1), _args)
	elif opts.has("play"):
		_start_match(MatchSetup.quick_config(str(opts.get("f0", "hackers")), str(opts.get("f1", "suits"))), _args)
	else:
		_show_menu()
	if opts.has("ui-selftest"):
		var t: Node = load("res://ui/dev/ui_selftest.gd").new()
		if str(opts["ui-selftest"]) != "true":
			t.out_png = str(opts["ui-selftest"])
		add_child(t)

func _opts() -> Dictionary:
	var o := {}
	for a in _args:
		if not a.begins_with("--"):
			continue
		var body := a.substr(2)
		var eq := body.find("=")
		if eq < 0:
			o[body] = true
		else:
			o[body.substr(0, eq)] = body.substr(eq + 1)
	return o

func _set_cursor() -> void:
	var e := Art.entry("ui.cursor.default")
	var tex := Art.texture("ui.cursor.default")
	if tex:
		var hs: Array = e.get("hotspot", [0, 0])
		Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, Vector2(hs[0], hs[1]))

func _clear() -> void:
	if _screen:
		_screen.queue_free()
		_screen = null

func _show_menu() -> void:
	_clear()
	var m := MainMenu.new()
	m.start.connect(func(cfg): _start_match(cfg, PackedStringArray(["--ui"])))
	m.quit.connect(func(): get_tree().quit())
	add_child(m)
	_screen = m

func _start_match(cfg: Dictionary, args: PackedStringArray) -> void:
	_clear()
	var g := GameScreen.new()
	add_child(g)
	g.start(cfg, args)
	g.exit_requested.connect(func(to_menu): _show_menu() if to_menu else get_tree().quit())
	g.rematch_requested.connect(_rematch)
	_screen = g
	_apply_cam()

func _start_replay(path: String) -> void:
	_clear()
	var g := GameScreen.new()
	add_child(g)
	g.start_replay(path)
	g.exit_requested.connect(func(to_menu): _show_menu() if to_menu else get_tree().quit())
	_screen = g
	_apply_cam()

func _rematch(cfg: Dictionary) -> void:
	var c := cfg.duplicate(true)
	var fresh := MatchSetup.quick_config("hackers", "suits")
	c.erase("match_id")
	c["trace_path"] = fresh.trace_path
	c["replay_path"] = fresh.replay_path
	_start_match(c, PackedStringArray(["--ui"]))

func _apply_cam() -> void:
	if _cam_override == null or not (_screen is GameScreen):
		return
	var g := _screen as GameScreen
	g.world.cam.focus(Vector2(_cam_override[0], _cam_override[1]))
	if _cam_override[2] > 0:
		g.world.cam.dist = _cam_override[2]
		g.world.cam._target_dist = _cam_override[2]

func _process(delta: float) -> void:
	if _shot_path == "":
		return
	_shot_t += delta
	if _shot_t >= _shot_after:
		var img := get_viewport().get_texture().get_image()
		img.save_png(_shot_path)
		print("[ui] screenshot saved ", _shot_path)
		_shot_path = ""
		get_tree().quit()
