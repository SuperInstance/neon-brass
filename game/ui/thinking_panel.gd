class_name ThinkingPanel
extends VBoxContainer
## Live view of AI reasoning: one collapsible card per AI player.
## Runner/driver API (signal-style, call from anywhere):
##   ThinkingPanel.push(player, {tick, thinking, commands, latency_ms, cost_ticks, results?})
##   ThinkingPanel.begin(player, tick)       # optional: show "thinking..." timer
## or get_tree().call_group("thinking_panel", "push", player, data).

static var _active: ThinkingPanel

var cards: Dictionary = {}   # player -> Card

static func push_global(player: int, data: Dictionary) -> void:
	if _active and is_instance_valid(_active):
		_active.push(player, data)

func _init() -> void:
	add_to_group("thinking_panel")
	add_theme_constant_override("separation", 8)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _enter_tree() -> void:
	_active = self

func add_player(player: int, title: String, subtitle: String) -> void:
	var c := Card.new(player, title, subtitle)
	cards[player] = c
	add_child(c)

func push(player: int, data: Dictionary) -> void:
	if cards.has(player):
		cards[player].push(data)

func begin(player: int, tick: int) -> void:
	if cards.has(player):
		cards[player].begin(tick)

func partial(player: int, text: String) -> void:
	if cards.has(player):
		cards[player].partial(text)

func set_collapsed_all(v: bool) -> void:
	for c in cards.values():
		c.set_collapsed(v)

func toggle_all() -> void:
	var any_open := false
	for c in cards.values():
		any_open = any_open or not c.collapsed
	set_collapsed_all(any_open)

class Card extends PanelContainer:
	var player: int
	var collapsed := false
	var _title: Label
	var _status: Label
	var _body: VBoxContainer
	var _text: RichTextLabel
	var _tools: RichTextLabel
	var _stats: Label
	var _toggle: Button
	var _full := ""
	var _shown := 0.0
	var _thinking := false
	var _since := 0
	var _since_tick := 0
	var _count := 0
	var _last_push_ms := -100000
	var _total_cost := 0
	var _total_ms := 0
	var _errors := 0   # consecutive failed LLM calls

	func _init(p: int, title: String, subtitle: String) -> void:
		player = p
		var col := Art.team_color(p)
		add_theme_stylebox_override("panel", UiTheme.panel(col.darkened(0.35)))
		# #28: the card must never grow past the side column; long lines wrap instead
		custom_minimum_size = Vector2(380, 0)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_STOP
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		add_child(v)
		var head := HBoxContainer.new()
		v.add_child(head)
		var dot := ColorRect.new()
		dot.color = col
		dot.custom_minimum_size = Vector2(10, 10)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(dot)
		_title = UiTheme.label(" " + title, 15, col.lightened(0.3))
		head.add_child(_title)
		var sub := UiTheme.label("  " + subtitle, 12, Art.TEXT_DIM)
		sub.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub.clip_text = true
		head.add_child(sub)
		_toggle = Button.new()
		_toggle.text = "–"
		_toggle.focus_mode = Control.FOCUS_NONE
		_toggle.custom_minimum_size = Vector2(26, 22)
		_toggle.pressed.connect(func(): set_collapsed(not collapsed))
		head.add_child(_toggle)
		_status = UiTheme.label("waiting for first decision", 12, Art.AMBER)
		_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(_status)
		_body = VBoxContainer.new()
		v.add_child(_body)
		_text = RichTextLabel.new()
		_text.bbcode_enabled = true
		_text.fit_content = false
		_text.scroll_following = true
		_text.custom_minimum_size = Vector2(0, 120)
		_text.add_theme_font_size_override("normal_font_size", 13)
		_text.add_theme_color_override("default_color", Color(0.82, 0.86, 0.95))
		var mf := Art.font("font.mono")
		if mf:
			_text.add_theme_font_override("normal_font", mf)
		_body.add_child(_text)
		_body.add_child(UiTheme.label("TOOL CALLS", 11, Art.TEXT_DIM))
		_tools = RichTextLabel.new()
		_tools.bbcode_enabled = true
		_tools.custom_minimum_size = Vector2(0, 64)
		_tools.add_theme_font_size_override("normal_font_size", 12)
		_tools.add_theme_color_override("default_color", Color(0.75, 0.8, 0.9))
		_body.add_child(_tools)
		_stats = UiTheme.label("", 11, Art.TEXT_DIM)
		_stats.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_body.add_child(_stats)

	func set_collapsed(v: bool) -> void:
		collapsed = v
		_body.visible = not v
		_toggle.text = "+" if v else "–"

	func begin(tick: int) -> void:
		_thinking = true
		_since = Time.get_ticks_msec()
		_since_tick = tick

	func push(d: Dictionary) -> void:
		_thinking = false
		_count += 1
		var cost := int(d.get("cost_ticks", 0))
		var ms := int(d.get("latency_ms", 0))
		_total_cost += cost
		_total_ms += ms
		var th := str(d.get("thinking", "")).strip_edges()
		var err := str(d.get("error", "")).strip_edges()
		_errors = _errors + 1 if err != "" else 0
		if th == "" and err != "":
			th = "[color=#f77]LLM call failed: %s[/color]" % explain_error(err).replace("[", "[lb]")
		elif th == "" and bool(d.get("timed_out", false)):
			th = "[color=#fc5]Timed out before the model answered (max think time); no commands this turn.[/color]"
		elif th == "":
			th = "[i](no reasoning text)[/i]"
		_full = "[color=#8892b0]tick %d[/color]  %s" % [int(d.get("tick", 0)), th.replace("[", "[lb]") if not (th.begins_with("[i]") or th.begins_with("[color=")) else th]
		_text.text = _full
		# typewriter only when decisions are far enough apart to read it (LLMs); fast
		# scripted bots / high game speeds show the text at once
		var now := Time.get_ticks_msec()
		var fast := now - _last_push_ms < 900
		_last_push_ms = now
		_shown = float(_text.get_total_character_count()) if fast else 0.0
		_text.visible_characters = -1 if fast else 0
		var lines: PackedStringArray = []
		var cmds: Array = d.get("commands", [])
		var results: Array = d.get("results", [])
		for i in cmds.size():
			var c = cmds[i]
			if not (c is Dictionary):
				continue
			var ok := true
			var cerr := ""
			var known := i < results.size() and results[i] is Dictionary
			if known:
				ok = bool(results[i].get("ok", true))
				cerr = str(results[i].get("error", ""))
			lines.append("%s [color=#%s]%s[/color] %s%s" % [
				("[color=#5f5]✓[/color]" if ok else "[color=#f55]✗[/color]") if known else "[color=#fc5]›[/color]",
				Art.CYAN.to_html(false) if ok else "ff7777",
				str(c.get("tool", "?")), _args(c),
				(" [color=#f77](%s)[/color]" % cerr) if cerr != "" else ""])
		if lines.is_empty():
			lines.append("[color=#8892b0](no commands)[/color]")
		_tools.text = "\n".join(lines.slice(maxi(0, lines.size() - 8)))
		var cost_col := "5f5" if cost < 10 else ("fc5" if cost < 60 else "f55")
		_status.text = "decided @ tick %d   cost %d ticks (%d ms)" % [int(d.get("tick", 0)), cost, ms]
		_status.add_theme_color_override("font_color", Color("#" + cost_col))
		if err != "":
			_status.text = "ERROR ×%d in a row: %s" % [_errors, explain_error(err)]
			_status.add_theme_color_override("font_color", Color("#f55"))
		_stats.text = "%d decisions · avg %.0f ms · total think cost %d ticks (%.1f s game time)" % [_count, float(_total_ms) / _count, _total_cost, _total_cost / 20.0]

	## Streaming reasoning (Controller.thinking_partial): full text so far.
	func partial(text: String) -> void:
		var th := text.strip_edges()
		if th == "":
			return
		if th.length() > 1800:
			th = "…" + th.substr(th.length() - 1800)
		_full = "[color=#8892b0]tick %d[/color]  [color=#fc5]…[/color] %s" % [_since_tick, th.replace("[", "[lb]")]
		_text.text = _full
		_shown = float(_text.get_total_character_count())
		_text.visible_characters = -1

	## Short, actionable text for an LLM client error (raw.error from LlmController).
	static func explain_error(err: String) -> String:
		var e := err.to_lower()
		if e.begins_with("missing_api_key"):
			return "no API key. Paste one in Match Setup, or set the key's env var before launching the game."
		if e.contains("http_401") or e.contains("authentication_error") or e.contains("invalid x-api-key"):
			return "API key rejected (401). Check the key in Match Setup."
		if e.contains("http_403") or e.contains("permission_error"):
			return "API key lacks access to this model (403)."
		if e.contains("http_404") or e.contains("not_found_error"):
			return "model not found (404). Check the model id."
		if e.contains("http_429") or e.contains("rate_limit"):
			return "rate limited (429); the next decision retries."
		if e.contains("http_529") or e.contains("overloaded"):
			return "API overloaded (529); the next decision retries."
		if e == "refusal":
			return "the model declined this turn."
		return err.substr(0, 220)

	func _args(c: Dictionary) -> String:
		var parts: PackedStringArray = []
		for k in c:
			if k == "tool":
				continue
			var v = c[k]
			if v is Array:
				v = "[lb]%s]" % ",".join(v.map(func(x): return str(x))) if v.size() <= 6 else "[lb]%d ids]" % v.size()
			elif v is float:
				v = "%.1f" % v
			parts.append("%s=%s" % [k, str(v)])
		return " ".join(parts)

	func _process(delta: float) -> void:
		if _thinking:
			var el := (Time.get_ticks_msec() - _since) / 1000.0
			_status.text = "thinking… %.1fs  (≈ %d ticks of game time)" % [el, int(ceil(el * 20.0))]
			_status.add_theme_color_override("font_color", Art.AMBER)
		var total := _text.get_total_character_count()
		if _text.visible_characters >= 0 and _shown < total:
			_shown = minf(total, _shown + delta * maxf(420.0, total * 2.5))
			_text.visible_characters = int(_shown)
			if int(_shown) >= total:
				_text.visible_characters = -1
