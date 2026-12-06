class_name AudioManager
extends Node
## Global audio: Music / SFX / Ambience buses, playlists (menu/battle/victory/defeat),
## spec §4 event -> sfx mapping, UI sounds. Assets come from art_manifest.json
## ("music", "sfx", "ambience" sections); a missing asset is a silent no-op.
## Self-installing singleton (no project.godot autoload needed): call
## AudioManager.install(root) once, then use the static helpers anywhere.

const BUSES := ["Music", "SFX", "Ambience"]
const POOL := 16
## Short aliases -> manifest ids ("%s" = faction of the local player)
const ALIAS := {
	"ui.click": "sfx.ui.click", "ui.error": "sfx.ui.error", "ui.hover": "sfx.ui.hover",
	"ui.open": "sfx.ui.open", "ui.close": "sfx.ui.close", "ui.confirm": "sfx.ui.confirm", "ui.select": "sfx.ui.select",
	"ack.select": "voice.%s.select", "ack.move": "voice.%s.move", "ack.attack": "voice.%s.attack",
}

## Faction of the local player, for voice lines.
static var faction := "hackers"

static var _inst: AudioManager

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _playlist: Array = []
var _playlist_name := ""
var _track := 0
var _pool: Array[AudioStreamPlayer] = []
var _amb: Dictionary = {}
var _last_play: Dictionary = {}
var _rng := RandomNumberGenerator.new()

static func install(root: Node) -> void:
	if _inst and is_instance_valid(_inst):
		return
	_inst = AudioManager.new()
	_inst.name = "AudioManager"
	root.add_child.call_deferred(_inst)

static func is_live() -> bool:
	return _inst != null and is_instance_valid(_inst) and _inst.is_inside_tree()

func _ready() -> void:
	for b in BUSES:
		if AudioServer.get_bus_index(b) == -1:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, b)
			AudioServer.set_bus_send(i, "Master")
	_music_a = _player("Music")
	_music_b = _player("Music")
	_music_a.finished.connect(_next_track)
	_music_b.finished.connect(_next_track)
	for i in POOL:
		_pool.append(_player("SFX"))
	set_volume("Music", 0.6)
	set_volume("Ambience", 0.5)

func _player(bus: String) -> AudioStreamPlayer:
	var p := AudioStreamPlayer.new()
	p.bus = bus
	add_child(p)
	return p

static func _load_stream(path: String) -> AudioStream:
	var r = load(path)
	return r as AudioStream

# ------------------------------------------------------------------ static API
static func music(playlist: String) -> void:
	if is_live():
		_inst._play_list(playlist)

static func stop_music() -> void:
	if is_live():
		_inst._music_a.stop()
		_inst._music_b.stop()
		_inst._playlist_name = ""

static func sfx(id: String, volume_db: float = 0.0, pitch_var: float = 0.08) -> void:
	if is_live():
		var full: String = ALIAS.get(id, id)
		if "%s" in full:
			full = full % faction
		_inst._play_sfx(full, volume_db, pitch_var)

static func ui(id: String) -> void:
	sfx(id, -4.0, 0.0)

static func ambience(ids: Array) -> void:
	if is_live():
		_inst._set_ambience(ids)

static func set_volume(bus: String, linear: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i >= 0:
		AudioServer.set_bus_volume_db(i, linear_to_db(maxf(linear, 0.0001)))
		AudioServer.set_bus_mute(i, linear <= 0.001)

static func get_volume(bus: String) -> float:
	var i := AudioServer.get_bus_index(bus)
	return db_to_linear(AudioServer.get_bus_volume_db(i)) if i >= 0 else 1.0

## Map §4 sim events to sounds; quieter with distance from the camera focus.
## factions: per-player faction names (for faction-flavoured weapons).
static func on_events(events: Array, listener: Vector2, factions: Array = [], hear_radius: float = 26.0) -> void:
	if not is_live():
		return
	for ev in events:
		var id := event_sfx(ev, factions)
		if id == "":
			continue
		var t := str(ev.get("type", ""))
		var d := listener.distance_to(Vector2(float(ev.get("x", 0)), float(ev.get("y", 0))))
		if d > hear_radius and t != "hq_destroyed" and t != "alert":
			continue
		var vol := -18.0 * clampf(d / hear_radius, 0.0, 1.0)
		if t in ["gather", "deposit", "hit"]:
			vol -= 8.0
		_inst._play_sfx(id, vol, 0.1)

static func event_sfx(ev: Dictionary, factions: Array) -> String:
	var t := str(ev.get("type", ""))
	var ut := str(ev.get("unit_type", ""))
	var owner := int(ev.get("owner", -1))
	var fac: String = factions[owner] if owner >= 0 and owner < factions.size() else "suits"
	match t:
		"shot":
			match ut:
				"tank": return "sfx.emp" if fac == "hackers" else "sfx.cannon"
				"worker": return ""
				_: return "sfx.laser" if fac == "hackers" else "sfx.gunfire"
		"hit": return "sfx.cannon_hit" if ut == "tank" else "sfx.hit_metal"
		"death":
			if ut in ["hq", "barracks", "factory", "tank"]:
				return "sfx.explosion_big"
			return "sfx.explosion"
		"build_start": return "sfx.construction"
		"build_done": return "sfx.build_done"
		"train_done": return "sfx.train_done"
		"gather": return "sfx.gather"
		"deposit": return "sfx.deposit"
		"ability": return "sfx.hijack"
		"hq_destroyed": return "sfx.alarm"
		"alert": return "sfx.alert_under_attack"
	return ""

# ------------------------------------------------------------------ internals
func _play_list(name: String) -> void:
	if name == _playlist_name:
		return
	_playlist_name = name
	_playlist = Art.paths("music." + name)
	_track = 0
	if _playlist.is_empty():
		_music_a.stop()
		return
	if name != "victory" and name != "defeat":
		_playlist.shuffle()
	_start_track()

func _start_track() -> void:
	if _playlist.is_empty():
		return
	var s := _load_stream(_playlist[_track % _playlist.size()])
	if s == null:
		return
	_music_a.stream = s
	_music_a.volume_db = -30.0
	_music_a.play()
	create_tween().tween_property(_music_a, "volume_db", 0.0, 1.5)

func _next_track() -> void:
	if _playlist.is_empty() or not bool(Art.entry("music." + _playlist_name).get("loop", true)):
		return
	_track += 1
	_start_track()

func _play_sfx(id: String, volume_db: float, pitch_var: float) -> void:
	var paths := Art.paths(id)
	if paths.is_empty():
		return
	var now := Time.get_ticks_msec()
	var lp: Array = _last_play.get(id, [])
	lp = lp.filter(func(t): return now - t < 120)
	if lp.size() >= 4:
		return
	lp.append(now)
	_last_play[id] = lp
	var s := _load_stream(paths[_rng.randi() % paths.size()])
	if s == null:
		return
	var best: AudioStreamPlayer = null
	for p in _pool:
		if not p.playing:
			best = p
			break
	if best == null:
		best = _pool[_rng.randi() % _pool.size()]
	best.stream = s
	best.volume_db = volume_db
	best.pitch_scale = 1.0 + _rng.randf_range(-pitch_var, pitch_var)
	best.play()

func _set_ambience(ids: Array) -> void:
	for k in _amb.keys():
		if not k in ids:
			_amb[k].queue_free()
			_amb.erase(k)
	for id in ids:
		if _amb.has(id):
			continue
		var paths := Art.paths("ambience." + id)
		if paths.is_empty():
			continue
		var s := _load_stream(paths[_rng.randi() % paths.size()])
		if s == null:
			continue
		var p := _player("Ambience")
		p.stream = s
		p.play()
		p.finished.connect(p.play)
		_amb[id] = p
