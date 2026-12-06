class_name GameData
extends RefCounted
## UI-side view of unit/building content: display names, costs, footprints, what
## trains what. Reads SIM lane's res://data/units.json + buildings.json when they
## exist (tolerant of key names), else falls back to the spec §3 defaults.

const NAMES := {
	"hackers": {"hq": "Signal Den", "barracks": "Rig Shop", "factory": "Boiler Garage",
		"worker": "Tinker", "infantry": "Cutout", "tank": "Rattletrap"},
	"suits": {"hq": "Corporate Tower", "barracks": "Security Lobby", "factory": "Armour Works",
		"worker": "Clerk-Unit", "infantry": "Enforcer", "tank": "Brassback"},
}
const FALLBACK_UNITS := {
	"worker": {"cost": 50, "pop": 1, "time": 200},
	"infantry": {"cost": 90, "pop": 1, "time": 280},
	"tank": {"cost": 260, "pop": 3, "time": 520},
}
const FALLBACK_BUILDINGS := {
	"hq": {"cost": 400, "size": 3, "trains": ["worker"]},
	"barracks": {"cost": 150, "size": 3, "trains": ["infantry"]},
	"factory": {"cost": 250, "size": 3, "trains": ["tank"], "requires": "barracks"},
}
const BLURB := {
	"worker": "Gathers brass, builds structures.",
	"infantry": "Ranged trooper. Hackers' Cutouts can HIJACK enemy workers.",
	"tank": "Heavy steam-armour with splash damage.",
	"hq": "Command hub. Trains workers, accepts brass. Lose it, lose the match.",
	"barracks": "Trains infantry.",
	"factory": "Trains tanks. Requires a barracks.",
	"brass_node": "Brass deposit. Right-click with workers to gather.",
}

static var _units: Dictionary = {}
static var _buildings: Dictionary = {}
static var _loaded := false

static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_units = _read("res://data/units.json")
	_buildings = _read("res://data/buildings.json")

static func _read(p: String) -> Dictionary:
	if not FileAccess.file_exists(p):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(p))
	if d is Dictionary:
		# accept {"units": {...}} or {"worker": {...}} or [{id:..}]
		for k in ["units", "buildings", "types"]:
			if d.has(k):
				d = d[k]
				break
		if d is Array:
			var out := {}
			for e in d:
				if e is Dictionary and e.has("id"):
					out[str(e.id)] = e
			return out
		return d
	return {}

static func _faction_val(entry: Dictionary, key: String, faction: String, fallback: Variant) -> Variant:
	if entry.has(faction) and entry[faction] is Dictionary and entry[faction].has(key):
		return entry[faction][key]
	for fk in ["factions", "by_faction"]:
		if entry.has(fk) and entry[fk] is Dictionary and entry[fk].has(faction) and entry[fk][faction].has(key):
			return entry[fk][faction][key]
	return entry.get(key, fallback)

static func display_name(type: String, faction: String) -> String:
	return NAMES.get(faction, NAMES.hackers).get(type, type.capitalize().replace("_", " "))

static func cost(type: String, faction: String) -> int:
	_load()
	if _units.has(type):
		return int(_cost_of(_faction_val(_units[type], "cost", faction, FALLBACK_UNITS.get(type, {}).get("cost", 0))))
	if _buildings.has(type):
		return int(_cost_of(_faction_val(_buildings[type], "cost", faction, FALLBACK_BUILDINGS.get(type, {}).get("cost", 0))))
	if FALLBACK_UNITS.has(type):
		return FALLBACK_UNITS[type].cost
	return FALLBACK_BUILDINGS.get(type, {}).get("cost", 0)

static func _cost_of(v: Variant) -> int:
	if v is Dictionary:
		return int(v.get("brass", 0))
	return int(v)

static func footprint(type: String) -> int:
	_load()
	if _buildings.has(type):
		var b: Dictionary = _buildings[type]
		for k in ["size", "footprint", "w", "width"]:
			if b.has(k):
				var v = b[k]
				if v is Array:
					return int(v[0])
				if v is Dictionary:
					return int(v.get("w", v.get("x", 3)))
				return int(v)
	return int(FALLBACK_BUILDINGS.get(type, {}).get("size", 3))

static func trains(btype: String) -> Array:
	_load()
	if _buildings.has(btype):
		var t = _buildings[btype].get("trains", null)
		if t is Array:
			return t
		if t is String:
			return [t]
	return FALLBACK_BUILDINGS.get(btype, {}).get("trains", [])

static func requires(btype: String) -> String:
	_load()
	if _buildings.has(btype):
		var r = _buildings[btype].get("requires", "")
		if r is Array:
			return str(r[0]) if r.size() > 0 else ""
		return str(r) if r != null else ""
	return str(FALLBACK_BUILDINGS.get(btype, {}).get("requires", ""))

static func blurb(type: String) -> String:
	return BLURB.get(type, "")
