class_name Settings
extends RefCounted
## Tiny persisted settings (user://settings.cfg): audio volumes, render toggles.

const PATH := "user://settings.cfg"
static var _cfg: ConfigFile

static func _c() -> ConfigFile:
	if _cfg == null:
		_cfg = ConfigFile.new()
		_cfg.load(PATH)
	return _cfg

static func get_value(section: String, key: String, default: Variant) -> Variant:
	return _c().get_value(section, key, default)

static func save_value(section: String, key: String, value: Variant) -> void:
	_c().set_value(section, key, value)
	_c().save(PATH)

## Apply persisted settings at startup.
static func apply() -> void:
	for bus in ["Master", "Music", "SFX", "Ambience"]:
		if _c().has_section_key("audio", bus):
			AudioManager.set_volume(bus, float(_c().get_value("audio", bus)))
	Art.use_unit_sprites = bool(get_value("render", "unit_sprites_v2", false))
