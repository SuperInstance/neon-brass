class_name MatchDriver
extends Node
## Rendered match loop used by GameScreen. Delegates to the HARNESS lane's
## MatchRunner (runner/match_runner.gd: spec §8 scheduling, traces, replays) via
## Runner.prepare_match(); MatchRunner.advance_realtime() steps Sim at 20 Hz * speed.
## If the runner is unavailable it falls back to a minimal built-in loop (same rules,
## no traces) so the UI stays separable. GameScreen only listens to the signals.

signal ticked(tick: int)
signal events(evts: Array)
signal decision(player: int, result: Dictionary)
signal thinking_started(player: int, tick: int)
signal human_result(cmd: Dictionary, result: Dictionary)
signal game_over(winner: int)

const TICK_HZ := 20.0
const TICK_MS := 50
const MAX_STEPS_PER_FRAME := 60
const MAX_COMMANDS := 12
const RUNNER_PATH := "res://runner/runner.gd"

var sim: Object
var runner: Object = null           # MatchRunner when available
var config: Dictionary
var speed := 1.0
var paused := false
var alpha := 0.0                    # interpolation fraction for rendering
var time_mode := "realtime"
var obs_cache: Array = [{}, {}]
var finished := false
var error := ""

# built-in fallback loop state
var controllers: Array = [null, null]
var ready_tick: Array = [0, 0]
var busy: Array = [false, false]
var last_cost: Array = [{"ms": 0, "ticks": 0}, {"ms": 0, "ticks": 0}]
var _acc := 0.0
var _last_event_tick := 0
var _last_obs_tick := -1
var _advancing := false

# replay playback state
var replay_mode := false
var replay_info: Dictionary = {}
var _actions: Array = []
var _ai := 0
var _thoughts: Array = []
var _ti := 0

## args: CLI user args to pass to Runner.prepare_match (overrides); config: §6 dict.
func start(p_config: Dictionary, args: PackedStringArray = PackedStringArray(["--ui"])) -> void:
	config = p_config.duplicate(true)
	config["time_mode"] = "realtime"   # rendered play is realtime; speed scales the clock
	config["headless"] = false
	speed = float(config.get("speed", 1.0))
	time_mode = "realtime"
	if ResourceLoader.exists(RUNNER_PATH):
		var R: GDScript = load(RUNNER_PATH)
		var r: Dictionary = R.prepare_match(args, config)
		if r.get("runner") != null:
			runner = r.runner
			sim = runner.sim
			config = runner.config
			speed = float(runner.speed)
			runner.decision_started.connect(func(p, t): thinking_started.emit(p, t))
			runner.decision_made.connect(func(p, info): decision.emit(p, info))
		else:
			error = str(r.get("error", "runner setup failed"))
			push_warning("[ui] Runner.prepare_match failed: %s - using built-in loop" % error)
	if runner == null:
		sim = SimFactory.create_sim(config)
		var players: Array = config.get("players", [])
		for p in 2:
			var cfg: Dictionary = players[p].get("controller", {"type": "scripted"}) if p < players.size() else {"type": "scripted"}
			controllers[p] = SimFactory.create_controller(cfg, p)
	_last_event_tick = int(sim.tick)
	_refresh_obs()

## Rendered replay (spec §13): rebuild Sim(config), re-submit actions at their tick.
func start_replay(path: String) -> void:
	replay_mode = true
	var p := path
	if not p.begins_with("res://") and not p.begins_with("user://") and not p.is_absolute_path():
		var root := OS.get_environment("NB_OUT_ROOT")
		if root == "":
			root = ProjectSettings.globalize_path("res://").path_join("..").simplify_path()
		p = root.path_join(p)
	var d = JSON.parse_string(FileAccess.get_file_as_string(p)) if FileAccess.file_exists(p) else null
	if not (d is Dictionary):
		error = "cannot read replay " + p
		push_error(error)
		d = {"config": MatchSetup.quick_config("hackers", "suits", {"type": "scripted"}, {"type": "scripted"}), "actions": []}
	replay_info = d
	config = d.get("config", {})
	speed = 1.0
	if ResourceLoader.exists("res://runner/factory.gd"):
		sim = load("res://runner/factory.gd").make_sim(config)
	else:
		sim = SimFactory.create_sim(config)
	_actions = d.get("actions", [])
	var side := p.replace(".replay.json", ".thinking.jsonl")
	if FileAccess.file_exists(side):
		for line in FileAccess.get_file_as_string(side).split("\n"):
			var j = JSON.parse_string(line) if line.strip_edges() != "" else null
			if j is Dictionary:
				_thoughts.append(j)
		_thoughts.sort_custom(func(a, b): return int(a.get("tick", 0)) < int(b.get("tick", 0)))
	_last_event_tick = int(sim.tick)
	_refresh_obs()

func _replay_process(delta: float) -> void:
	_acc += delta * TICK_HZ * speed
	var steps := 0
	var canon: Variant = load("res://runner/rutil.gd") if ResourceLoader.exists("res://runner/rutil.gd") else null
	var end_tick := int(replay_info.get("ticks", 1 << 30))
	while _acc >= 1.0 and steps < MAX_STEPS_PER_FRAME:
		_acc -= 1.0
		steps += 1
		var t := int(sim.tick)
		while _ai < _actions.size() and int(_actions[_ai].get("tick", 0)) <= t:
			var a: Dictionary = _actions[_ai]
			var cmd: Dictionary = a.get("cmd", {})
			if canon:
				cmd = canon.canon_cmd(cmd)
			sim.submit(int(a.get("player", 0)), cmd, -1)
			_ai += 1
		while _ti < _thoughts.size() and int(_thoughts[_ti].get("tick", 0)) <= t:
			var th: Dictionary = _thoughts[_ti]
			decision.emit(int(th.get("player", 0)), {"tick": int(th.get("tick", 0)), "apply_tick": int(th.get("apply_tick", 0)),
				"thinking": str(th.get("thinking", "")), "commands": th.get("commands", []), "latency_ms": int(th.get("latency_ms", 0)),
				"cost_ticks": int(th.get("apply_tick", th.get("tick", 0))) - int(th.get("tick", 0))})
			_ti += 1
		sim.step()
		if int(sim.winner()) != -1 or int(sim.tick) >= end_tick:
			finished = true
			_after_steps()
			var w := int(sim.winner())
			game_over.emit(w if w != -1 else int(replay_info.get("winner", 2)))
			return
	if steps >= MAX_STEPS_PER_FRAME:
		_acc = minf(_acc, 2.0)
	alpha = clampf(_acc, 0.0, 1.0)
	if steps > 0:
		_after_steps()

## true / false / null (unknown) — final state hash vs the recorded one.
func replay_hash_matches() -> Variant:
	var want := str(replay_info.get("final_hash_hex", ""))
	if want == "" or not ResourceLoader.exists("res://runner/rutil.gd"):
		return null
	return load("res://runner/rutil.gd").hex64(int(sim.state_hash())) == want

func using_runner() -> bool:
	return runner != null

func is_human(p: int) -> bool:
	if p < 0 or p > 1 or replay_mode:
		return false
	if runner:
		return not bool(runner.agents[p].get("is_ai", true))
	return controllers[p] == null

func set_speed(s: float) -> void:
	speed = clampf(s, 0.25, 16.0)
	if runner:
		runner.speed = speed

func toggle_pause() -> void:
	paused = not paused

## Human UI action -> Sim.submit (same §5 tool schema as AIs); traced by the runner.
func submit_human(player: int, cmd: Dictionary) -> Dictionary:
	if finished:
		return {"ok": false, "error": "match_over"}
	var r: Dictionary = runner.submit_human(player, cmd) if runner else sim.submit(player, cmd)
	human_result.emit(cmd, r)
	return r

## Stop the match early (quit/surrender): writes trace end + replay when using the runner.
func end_match() -> void:
	if runner and not runner.finished:
		runner.finish()
	finished = true

func _process(delta: float) -> void:
	if sim == null or finished or paused:
		return
	var t0 := int(sim.tick)
	if replay_mode:
		_replay_process(delta)
		return
	if runner:
		if _advancing:
			return
		_advancing = true
		runner.speed = speed
		await runner.advance_realtime(delta)
		_advancing = false
		if not is_instance_valid(self):
			return
		alpha = clampf(float(runner._rt_accum) / TICK_MS, 0.0, 1.0)
		if int(sim.tick) != t0:
			_after_steps()
		if runner.is_over() and not finished:
			finished = true
			runner.finish()
			var w := int(sim.winner())
			game_over.emit(w if w != -1 else 2)
		return
	_builtin_process(delta)

func _after_steps() -> void:
	ticked.emit(int(sim.tick))
	if int(sim.tick) - _last_obs_tick >= 5:
		_refresh_obs()
	var evs: Array = sim.events_since(_last_event_tick)
	_last_event_tick = int(sim.tick)
	if not evs.is_empty():
		events.emit(evs)

func _refresh_obs() -> void:
	_last_obs_tick = int(sim.tick)
	for p in 2:
		obs_cache[p] = sim.observe(p)

# ------------------------------------------------------------------ built-in fallback loop
func _builtin_process(delta: float) -> void:
	_acc += delta * TICK_HZ * speed
	var steps := 0
	while _acc >= 1.0 and steps < MAX_STEPS_PER_FRAME:
		_acc -= 1.0
		steps += 1
		_schedule_agents()
		sim.step()
		var w := int(sim.winner())
		if w != -1 or int(sim.tick) >= int(config.get("max_ticks", 72000)):
			finished = true
			_after_steps()
			game_over.emit(w if w != -1 else 2)
			return
	if steps >= MAX_STEPS_PER_FRAME:
		_acc = minf(_acc, 2.0)
	alpha = clampf(_acc, 0.0, 1.0)
	if steps > 0:
		_after_steps()

func _schedule_agents() -> void:
	var t := int(sim.tick)
	for p in 2:
		if controllers[p] == null or busy[p] or t < ready_tick[p]:
			continue
		_run_decision(p, t)

func _run_decision(p: int, t: int) -> void:
	busy[p] = true
	thinking_started.emit(p, t)
	var obs: Dictionary = sim.observe(p)
	obs["last_decision"] = {"cost_ticks": last_cost[p].ticks, "cost_ms": last_cost[p].ms, "thinking_tokens": 0}
	var ctx := {"tick": t, "last_cost": last_cost[p], "time_mode": time_mode, "player": p}
	var t0 := Time.get_ticks_msec()
	var res: Variant = await controllers[p].decide(obs, ctx)
	if not is_instance_valid(self) or sim == null:
		return
	if not (res is Dictionary):
		res = {"commands": [], "thinking": "(controller returned nothing)"}
	var latency := int(res.get("latency_ms", Time.get_ticks_msec() - t0))
	var cost := int(ceil(latency * 1.0 / TICK_MS))
	var apply_tick := maxi(t + cost, int(sim.tick))
	var wait := 0
	var results: Array = []
	var sent := 0
	for c in res.get("commands", []):
		if not (c is Dictionary):
			continue
		var tool := str(c.get("tool", ""))
		if tool == "wait":
			wait = maxi(wait, clampi(int(c.get("ticks", 1)), 1, 200))
			results.append({"ok": true, "local": true})
		elif tool == "note":
			results.append({"ok": true, "local": true})
		elif sent >= MAX_COMMANDS:
			results.append({"ok": false, "error": "dropped_over_limit"})
		else:
			sent += 1
			results.append(sim.submit(p, c, apply_tick + 1 if apply_tick <= int(sim.tick) else apply_tick))
	ready_tick[p] = maxi(maxi(apply_tick, t + 1) + wait, int(sim.tick) + 1)
	last_cost[p] = {"ms": latency, "ticks": cost}
	busy[p] = false
	decision.emit(p, {"tick": t, "apply_tick": apply_tick, "thinking": str(res.get("thinking", "")),
		"commands": res.get("commands", []), "results": results, "latency_ms": latency, "cost_ticks": cost})
