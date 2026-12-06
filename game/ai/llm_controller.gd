class_name LlmController
extends "res://ai/controller.gd"
## Spec §8/§10 LLM player: one single-shot call per decision.
## observation -> prompt -> backend chat (async, streamed) -> reasoning capture ->
## tool calls (native or fallback parsers) -> §5 validation (max 12) -> decision.
##
## Config keys (match config controller dict, §6):
##   backend: ollama | llama_server | mlx | openai_compat | remote_api
##   model, base_url, api_key_env (remote), provider ("anthropic"|"openai", remote_api)
##   max_think_ms (default 20000): abort the call after this; commands = []
##   temperature, max_tokens, num_ctx (ollama), think (ollama: true/false/"low"...),
##   native_tools (force true/false), default_wait_ticks (appended when model sends no wait)

const _Prompt = preload("res://ai/prompt.gd")
const _Tools = preload("res://ai/tools.gd")
const _Reasoning = preload("res://ai/reasoning.gd")
const _Repair = preload("res://ai/repair.gd")

var client: RefCounted
var notes = _Prompt.Notes.new()
var max_think_ms: int = 20000
var _probe: Dictionary = {}
var _system_hash: String = ""
## Set true while a call is in flight; abort() makes the current call stop.
var busy: bool = false
var _abort_requested := false


func _init(p_player: int = 0, p_config: Dictionary = {}, p_faction: String = "", p_client: RefCounted = null) -> void:
	super(p_player, p_config, p_faction)
	client = p_client
	max_think_ms = int(p_config.get("max_think_ms", 20000))


func describe() -> String:
	return "%s:%s" % [client.backend if client else "?", client.model if client else "?"]


func prompt_meta() -> Dictionary:
	return {"backend": client.backend if client else "", "model": client.model if client else "",
		"system_hash": _system_hash, "native_tools": client.native_tools if client else false}


func prepare() -> Dictionary:
	_probe = await client.probe()
	return _probe


## Spec §15: runner calls cancel() on max_think_ms; aborts the in-flight HTTP request.
func cancel() -> void:
	_abort_requested = true


func abort() -> void:
	cancel()


func build_messages(obs: Dictionary, ctx: Dictionary) -> Array:
	var sys := _Prompt.system_prompt(faction if faction != "" else String(obs.get("faction", "hackers")), client.native_tools, client.hybrid_prompt)
	_system_hash = str(sys.hash())
	return [{"role": "system", "content": sys},
		{"role": "user", "content": _Prompt.user_message(obs, ctx, notes.get_all())}]


func decide(obs: Dictionary, ctx: Dictionary) -> Dictionary:
	if faction == "":
		faction = String(obs.get("faction", ""))
	if _probe.is_empty():
		await prepare()
	busy = true
	_abort_requested = false
	var t0 := Time.get_ticks_msec()
	var tools: Array = _Tools.openai_tools()
	var attempts := 0
	var res: Dictionary = {}
	var messages: Array = []
	while true:
		attempts += 1
		messages = build_messages(obs, ctx)
		var remaining: int = max_think_ms - (Time.get_ticks_msec() - t0)
		res = await client.chat(messages, tools, {
			"max_ms": max(remaining, 1),
			"on_thinking": func(t: String) -> void: thinking_partial.emit(player, t),
			"should_abort": func() -> bool: return _abort_requested,
		})
		# Capability mismatch discovered at call time: rebuild prompt and retry once.
		if not res.ok and attempts < 2 and String(res.error) in ["tools_unsupported", "thinking_unsupported"]:
			continue
		break
	busy = false
	var latency: int = Time.get_ticks_msec() - t0
	var timed_out: bool = bool(res.get("timed_out", false)) or latency >= max_think_ms
	var ex := _Reasoning.extract(String(res.get("thinking", "")), String(res.get("content", "")), res.get("tool_calls", []))
	var map: Dictionary = obs.get("map", {})
	var calls: Array = ex.calls
	var repairs: Array = []
	if bool(config.get("repair", true)):
		calls = []
		for c in ex.calls:
			var rp := _Repair.repair(c, obs)
			calls.append(rp.call)
			repairs.append_array(rp.repairs)
	var batch := _Tools.validate_batch(calls, int(map.get("w", 64)), int(map.get("h", 64)))
	var commands: Array = batch.commands
	if timed_out or res.get("aborted", false):
		# Spec §8: max_think_ms aborts a call (cost = max, commands = []).
		commands = []
		latency = max(latency, max_think_ms) if timed_out else latency
	else:
		var dw := int(config.get("default_wait_ticks", 0))
		if dw > 0 and not commands.any(func(c): return c.tool == "wait"):
			commands.append({"tool": "wait", "ticks": clampi(dw, 1, 200)})
	if ex.thinking == "" and not batch.notes.is_empty():
		ex.thinking = "(note) " + String(batch.notes.back())
	var note_text: String = batch.notes.back() if not batch.notes.is_empty() else _Prompt.summarize(ex.thinking, commands)
	notes.push(int(obs.get("tick", ctx.get("tick", 0))), note_text)
	var tokens: Dictionary = res.get("tokens", {})
	var raw := {
		"backend": client.backend, "model": client.model, "ok": res.get("ok", false),
		"error": res.get("error", ""), "timed_out": timed_out, "aborted": res.get("aborted", false),
		"parser": ex.parser, "native_tools": client.native_tools,
		"content": String(res.get("content", "")).substr(0, 4000),
		"tool_calls_raw": ex.calls, "rejected": batch.rejected, "dropped": batch.dropped,
		"notes": batch.notes, "repairs": repairs, "first_token_ms": res.get("first_token_ms", -1), "attempts": attempts,
	}
	var d := make_decision(commands, ex.thinking, latency, tokens, raw)
	# Spec §15: exact prompt for HALO export.
	var pm := prompt_meta()
	pm["system_prompt"] = String(messages[0].content) if not messages.is_empty() else ""
	pm["user_prompt"] = String(messages[1].content) if messages.size() > 1 else ""
	pm["tools_hash"] = str(JSON.stringify(tools).hash())
	d["prompt_meta"] = pm
	decision_made.emit(player, d)
	return d
