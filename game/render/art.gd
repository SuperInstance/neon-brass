class_name Art
extends RefCounted
## Single point of contact between UI/render code and ASSETS lane files.
## Reads res://ui/art_manifest.json; every lookup returns "" / null when the
## asset is absent so callers fall back to procedural visuals or silence.

const MANIFEST := "res://ui/art_manifest.json"

# Neon palette (shared by render + UI)
const CYAN := Color(0.15, 0.95, 1.0)
const MAGENTA := Color(1.0, 0.22, 0.62)
const AMBER := Color(1.0, 0.68, 0.2)
const LIME := Color(0.55, 1.0, 0.25)
const VIOLET := Color(0.62, 0.35, 1.0)
const BRASS := Color(0.78, 0.58, 0.28)
const BRASS_DARK := Color(0.42, 0.3, 0.14)
const IRON := Color(0.16, 0.17, 0.2)
const NIGHT := Color(0.025, 0.03, 0.06)
const PANEL_BG := Color(0.04, 0.045, 0.07, 0.92)
const TEXT := Color(0.9, 0.93, 1.0)
const TEXT_DIM := Color(0.55, 0.6, 0.72)

static var _manifest: Dictionary = {}
static var _loaded := false
static var _cache: Dictionary = {}

static func manifest() -> Dictionary:
	if not _loaded:
		_loaded = true
		if FileAccess.file_exists(MANIFEST):
			var d = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
			if d is Dictionary:
				_manifest = d
	return _manifest

## Team colour per player slot (readable in mirror matchups); faction drives shape.
static func team_color(player: int) -> Color:
	match player:
		0: return CYAN
		1: return MAGENTA
	return AMBER

static func faction_accent(faction: String) -> Color:
	return LIME if faction == "hackers" else AMBER

static func _lookup(section: String, id: String, faction: String = "") -> Variant:
	var sec: Dictionary = manifest().get(section, {})
	if faction != "" and sec.has(id + "@" + faction):
		var v = sec[id + "@" + faction]
		if (v is String and v != "") or (v is Array and not v.is_empty()):
			return v
	return sec.get(id, null)

static func path(section: String, id: String, faction: String = "") -> String:
	var v = _lookup(section, id, faction)
	if v is String and v != "" and ResourceLoader.exists(v):
		return v
	return ""

static func paths(section: String, id: String) -> Array:
	var v = _lookup(section, id)
	var out: Array = []
	if v is String and v != "":
		v = [v]
	if v is Array:
		for p in v:
			if p is String and p != "" and ResourceLoader.exists(p):
				out.append(p)
	return out

static func load_res(section: String, id: String, faction: String = "") -> Resource:
	var p := path(section, id, faction)
	if p == "":
		return null
	if not _cache.has(p):
		_cache[p] = load(p)
	return _cache[p]

static func model(id: String, faction: String = "") -> PackedScene:
	var r := load_res("models", id, faction)
	return r as PackedScene

static func texture(id: String) -> Texture2D:
	return load_res("textures", id) as Texture2D

static func font(id: String) -> Font:
	return load_res("fonts", id) as Font
