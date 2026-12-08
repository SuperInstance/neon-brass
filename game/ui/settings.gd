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
	var root := Engine.get_main_loop() as SceneTree
	if root:
		root.root.msaa_3d = clampi(int(get_value("render", "msaa", Viewport.MSAA_4X)), 0, 3) as Viewport.MSAA

## 3D render resolution (#33). "render_scale" 0 = auto: a window wider than AUTO_3D_WIDTH
## renders 3D at about that width and upscales it (the 2D UI stays at full resolution), so a
## 2x Retina window costs about what 2144x1206 does. Otherwise a fixed scale 0.5..1.0.
const AUTO_3D_WIDTH := 2144.0
const RENDER_SCALES := [0.0, 0.5, 0.67, 0.75, 1.0]

static func render_scale_for(window_width: int) -> float:
	var s := float(get_value("render", "render_scale", 0.0))
	if s <= 0.0:
		s = AUTO_3D_WIDTH / maxf(1.0, float(window_width))
	return clampf(s, 0.5, 1.0)

static func apply_render_scale() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var vp := tree.root
	vp.scaling_3d_scale = render_scale_for(vp.size.x)

## Settings-page row: 3D resolution (Auto / 50% / 67% / 75% / 100%). Built here so the
## settings page needs only one line for it.
static func render_scale_row() -> Control:
	var h := HBoxContainer.new()
	var l := UiTheme.label("3D resolution", 15)
	l.custom_minimum_size = Vector2(120, 0)
	h.add_child(l)
	var ob := OptionButton.new()
	var cur := float(get_value("render", "render_scale", 0.0))
	for i in RENDER_SCALES.size():
		var s: float = RENDER_SCALES[i]
		ob.add_item("Auto (sharp UI, faster 3D)" if s <= 0.0 else "%d%%" % roundi(s * 100.0))
		if absf(s - cur) < 0.01:
			ob.select(i)
	ob.tooltip_text = "Lower = faster on large or Retina windows. The interface stays sharp."
	ob.item_selected.connect(func(i): save_value("render", "render_scale", RENDER_SCALES[i]); apply_render_scale())
	h.add_child(ob)
	return h
