class_name AiPrompt
extends RefCounted
## Spec §8/§9/§10 prompt building: system prompt (with the think-time rule),
## observation -> user message, and rolling notes (last 3 decisions).

const _Tools = preload("res://ai/tools.gd")
const _Rules = preload("res://ai/game_rules.gd")

## Verbatim from spec §8 (authoritative).
const THINK_TIME_RULE := "The game keeps running while you think. Each second of thinking = 20 ticks that your units act without new orders. Think briefly when under pressure."

const FACTION_BLURB := {
	"hackers": "You lead the HACKERS: cheap, fast, fragile units. Your infantry (Cutouts) can use_ability 'hijack' to convert an enemy worker in range (long cooldown). Your tanks (Rattletraps) are fast, fragile and slow enemies with EMP shots. Win with speed, harassment and numbers.",
	"suits": "You lead the CORPORATE SUITS: expensive, tough, armoured units and a stronger economy (your workers carry more brass). Your infantry (Enforcers) are sturdy; your tanks (Brassbacks) are slow and heavily armoured. Win with economy and overwhelming armour.",
}

const NOTES_KEPT := 3


## System prompt. `native_tools` = the backend accepts an OpenAI `tools` list.
static func system_prompt(faction: String, native_tools: bool = true, text_protocol: bool = false) -> String:
	var lines := PackedStringArray()
	lines.append("You are the AI commander in NEON BRASS, a 1v1 real-time strategy game set in a steampunk city lit by neon. Hackers fight Corporate Suits.")
	lines.append(FACTION_BLURB.get(faction, FACTION_BLURB.hackers))
	lines.append("")
	lines.append("RULES")
	lines.append("- Win by destroying the enemy hq. Map is 64x64 tiles; coordinates are tiles (x right, y down).")
	lines.append("- One resource: brass, mined by workers from brass_node entities and returned to your hq.")
	lines.append("- hq trains worker; barracks trains infantry; factory trains tank. Workers build barracks/factory.")
	lines.append("- " + _Rules.rules_text(faction))
	lines.append("- Fog of war: you only see enemies near your units/buildings. known_enemy_buildings are last-known positions.")
	lines.append("- " + THINK_TIME_RULE)
	lines.append("")
	lines.append("HOW TO ACT")
	lines.append("- Each turn you get a JSON observation. Start with ONE short sentence of reasoning (spectators read it), then make tool calls (at most %d per turn). Use only ids that appear in the observation." % _Tools.MAX_COMMANDS)
	lines.append("- available.train lists, per building id, the unit types it can train right now; available.build lists buildable structures.")
	lines.append("- available.build_spots gives valid top-left x,y for a building of that size (\"3x3\"); build there. Workers train at the hq, infantry at a barracks.")
	lines.append("- Keep workers gathering (summary.idle_workers), keep buildings producing (summary.idle_buildings), expand the army, defend the hq, then attack_move toward the enemy hq.")
	lines.append("- Use wait(ticks) to be called again later; use note(text) to leave a short plan for your next turn.")
	lines.append("- Your last decision's cost is in last_decision (cost_ticks/cost_ms): keep reasoning short.")
	if not native_tools or text_protocol:
		lines.append("")
		lines.append("TOOLS" if not native_tools else "TOOLS (if you cannot call tools natively, use the text format below)")
		lines.append(_Tools.tool_list_text())
		lines.append("")
		lines.append("OUTPUT FORMAT: first at most 2 short sentences of reasoning, then one block per command exactly like:")
		lines.append("<tool_call>{\"name\": \"gather\", \"arguments\": {\"units\": [21, 22], \"node\": 55}}</tool_call>")
		lines.append("Output nothing after the last </tool_call>.")
	return "\n".join(lines)


## Compact observation -> user message. `notes` = Array[String] newest last.
static func user_message(obs: Dictionary, ctx: Dictionary, notes: Array) -> String:
	var lines := PackedStringArray()
	var tick: int = int(obs.get("tick", ctx.get("tick", 0)))
	lines.append("Tick %d (%s)." % [tick, String(obs.get("clock", _clock(tick)))])
	var ld: Dictionary = obs.get("last_decision", {})
	var lc: Dictionary = ctx.get("last_cost", {})
	var c_ms: int = int(ld.get("cost_ms", lc.get("ms", 0)))
	var c_ticks: int = int(ld.get("cost_ticks", lc.get("ticks", 0)))
	if c_ms > 0 or c_ticks > 0:
		lines.append("Your last decision took %d ms = %d ticks of game time during which your units had no new orders." % [c_ms, c_ticks])
	if not notes.is_empty():
		lines.append("Your notes from recent turns (oldest first):")
		for n in notes:
			lines.append("- " + String(n))
	lines.append("Observation:")
	lines.append(JSON.stringify(compact_obs(obs)))
	lines.append("Issue your commands now.")
	return "\n".join(lines)


## Prompt-side compaction (lossless for decisions): drops default-valued fields
## (max_hp when hp is full, target -1, carrying 0, empty orders/queues) and
## last_decision (stated in prose). Ids and positions are never removed.
static func compact_obs(obs: Dictionary) -> Dictionary:
	var o: Dictionary = obs.duplicate(true)
	o.erase("last_decision")
	var own: Dictionary = o.get("own", {})
	var strip := func(e: Dictionary) -> void:
		if e.has("max_hp") and e.get("hp") == e.max_hp:
			e.erase("max_hp")
		if int(e.get("target", 0)) == -1:
			e.erase("target")
		if int(e.get("carrying", 1)) == 0:
			e.erase("carrying")
		if String(e.get("orders", "x")) == "" or String(e.get("orders", "")) == String(e.get("state", "-")).trim_suffix("ing"):
			e.erase("orders")
		if typeof(e.get("queue", null)) == TYPE_ARRAY and e.queue.is_empty():
			e.erase("queue")
		if e.get("done", false) == true:
			e.erase("done")
	for k in ["units", "buildings"]:
		for e in own.get(k, []):
			strip.call(e)
	if typeof(own.get("hq")) == TYPE_DICTIONARY:
		strip.call(own.hq)
	for e in o.get("visible_enemies", []):
		strip.call(e)
	if typeof(o.get("events")) == TYPE_ARRAY and o.events.is_empty():
		o.erase("events")
	return o


static func _clock(tick: int) -> String:
	var s := tick / 20
	return "%02d:%02d" % [s / 60, s % 60]


## One-line summary of a decision for the rolling notes when the model gave no note.
static func summarize(thinking: String, commands: Array) -> String:
	var t := thinking.strip_edges().replace("\n", " ")
	var re := RegEx.create_from_string("\\s+")
	t = re.sub(t, " ", true)
	if t.length() > 140:
		t = "…" + t.substr(t.length() - 139)
	var tools := PackedStringArray()
	for c in commands:
		if typeof(c) == TYPE_DICTIONARY and c.has("tool"):
			tools.append(String(c.tool))
	var s := ("did: " + ",".join(tools)) if not tools.is_empty() else "did: nothing"
	return (s + (" | " + t if t != "" else "")).substr(0, _Tools.NOTE_MAX_CHARS)


## Rolling note memory (per controller).
class Notes:
	var items: Array = []

	func push(tick: int, text: String) -> void:
		items.append("t%d: %s" % [tick, text.substr(0, 200)])
		while items.size() > NOTES_KEPT:
			items.pop_front()

	func get_all() -> Array:
		return items.duplicate()
