class_name UiTheme
extends RefCounted
## Neon/brass UI theme built in code (font from art_manifest "fonts.ui" if present).

static var _theme: Theme

static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	var f := Art.font("font.display", 500)
	if f:
		t.default_font = f
	t.default_font_size = 14
	t.set_color("font_color", "Label", Art.TEXT)
	t.set_color("font_color", "Button", Art.TEXT)
	t.set_color("font_hover_color", "Button", Color(1, 1, 1))
	t.set_color("font_pressed_color", "Button", Art.CYAN)
	t.set_color("font_disabled_color", "Button", Color(0.4, 0.42, 0.5))
	t.set_stylebox("normal", "Button", box(Color(0.07, 0.08, 0.12, 0.95), Art.BRASS_DARK, 1, 4))
	t.set_stylebox("hover", "Button", box(Color(0.1, 0.12, 0.18, 0.95), Art.CYAN, 1, 4))
	t.set_stylebox("pressed", "Button", box(Color(0.05, 0.15, 0.2, 0.95), Art.CYAN, 2, 4))
	t.set_stylebox("disabled", "Button", box(Color(0.05, 0.05, 0.07, 0.9), Color(0.2, 0.2, 0.25), 1, 4))
	t.set_stylebox("focus", "Button", box(Color(0, 0, 0, 0), Art.CYAN, 1, 4))
	t.set_stylebox("panel", "Panel", panel())
	t.set_stylebox("panel", "PanelContainer", panel())
	t.set_stylebox("normal", "OptionButton", box(Color(0.07, 0.08, 0.12, 0.95), Art.BRASS_DARK, 1, 4))
	t.set_stylebox("hover", "OptionButton", box(Color(0.1, 0.12, 0.18, 0.95), Art.CYAN, 1, 4))
	t.set_stylebox("pressed", "OptionButton", box(Color(0.05, 0.15, 0.2, 0.95), Art.CYAN, 1, 4))
	t.set_stylebox("normal", "LineEdit", box(Color(0.03, 0.035, 0.06, 0.95), Art.BRASS_DARK, 1, 3))
	t.set_stylebox("focus", "LineEdit", box(Color(0.03, 0.035, 0.06, 0.95), Art.CYAN, 1, 3))
	t.set_stylebox("normal", "RichTextLabel", StyleBoxEmpty.new())
	t.set_stylebox("panel", "PopupMenu", box(Color(0.05, 0.06, 0.09, 0.98), Art.CYAN, 1, 3))
	t.set_stylebox("panel", "TooltipPanel", box(Color(0.03, 0.035, 0.06, 0.97), Art.BRASS, 1, 3))
	t.set_color("font_color", "TooltipLabel", Art.TEXT)
	t.set_stylebox("grabber_area", "HSlider", box(Art.CYAN * 0.6, Art.CYAN, 0, 2))
	t.set_stylebox("slider", "HSlider", box(Color(0.1, 0.1, 0.15), Art.BRASS_DARK, 1, 2))
	t.set_color("font_color", "CheckBox", Art.TEXT)
	_theme = t
	return t

static func box(bg: Color, border: Color, bw: int = 1, radius: int = 4, pad: float = 6.0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(bw)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad + 2
	s.content_margin_right = pad + 2
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s

static func panel(accent: Color = Art.BRASS_DARK) -> StyleBoxFlat:
	var s := box(Art.PANEL_BG, accent, 1, 6, 8)
	s.shadow_color = Color(0, 0, 0, 0.5)
	s.shadow_size = 6
	return s

static func label(text: String, size: int = 15, color: Color = Art.TEXT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l

static func neon_label(text: String, size: int, color: Color) -> Label:
	var l := label(text, size, color.lightened(0.35))
	l.add_theme_color_override("font_shadow_color", Color(color.r, color.g, color.b, 0.7))
	l.add_theme_constant_override("shadow_offset_x", 0)
	l.add_theme_constant_override("shadow_offset_y", 0)
	l.add_theme_constant_override("shadow_outline_size", 10)
	var tf := Art.font("font.display_alt")
	if tf:
		l.add_theme_font_override("font", tf)
	return l

static func button(text: String, cb: Callable, tooltip: String = "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tooltip
	b.focus_mode = Control.FOCUS_NONE
	if cb.is_valid():
		b.pressed.connect(cb)
	b.pressed.connect(func(): AudioManager.ui("ui.click"))
	return b

static var _cursor_id := ""

## Set the arrow cursor from an ASSETS cursor id (ui.cursor.*); falls back to default.
static func set_cursor(id: String) -> void:
	if id == _cursor_id:
		return
	_cursor_id = id
	var tex := Art.texture(id)
	if tex == null:
		tex = Art.texture("ui.cursor.default")
		id = "ui.cursor.default"
	if tex == null:
		Input.set_custom_mouse_cursor(null)
		return
	var hs: Array = Art.entry(id).get("hotspot", [0, 0])
	Input.set_custom_mouse_cursor(tex, Input.CURSOR_ARROW, Vector2(hs[0], hs[1]))
