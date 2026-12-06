class_name MatchDriver
extends Node
## In-UI match loop for rendered play/spectate: steps Sim at 20 Hz * speed with an
## accumulator and schedules AI controllers per spec §8 (realtime think-time rules).
## Kept separable from rendering: GameScreen only listens to signals. Once the
## HARNESS lane's runner exposes a rendered-mode API this can delegate to it.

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

var sim: Object
var config: Dictionary
var speed := 1.0
var paused := false
var alpha := 0.0                    # interpolation fraction for rendering
var time_mode := "realtime"
var controllers: Array = [null, null]
var ready_tick: Array = [0, 0]
var busy: Array = [false, false]
var last_cost: Array = [{"ms": 0, "ticks": 0}, {"ms": 0, "ticks": 0}]
var obs_cache: Array = [{}, {}]
var finished := false
var decisions_log: Array = []       # [{tick, player, thinking, commands, ...}] for local review

var _acc := 0.0
var _last_event_tick := 0
var _thinking_since: Array = [0, 0]

func start(p_config: Dictionary, p_sim: Object) -> void:
	config = p_config
	sim = p_sim
	speed = float(config.get("speed", 1.0))
	time_mode = str(config.get("time_mode", "realtime"))
	var players: Array = config.get("players", [])
	for p in 2:
		var cfg: Dictionary = players[p].get("controller", {"type": "scripted"}) if p < players.size() else {"type": "scripted"}
		controllers[p] = SimFactory.create_controller(cfg, p)
		if controllers[p] and controllers[p].has_meta("fallback_note"):
			push_warning(controllers[p].get_meta("fallback_note"))
	_last_event_tick = int(sim.tick)
	_refresh_obs()

func is_human(p: int) -> bool:
	return p >= 0 and p < 2 and controllers[p] == null

func set_speed(s: float) -> void:
	speed = clampf(s, 0.25, 16.0)

func toggle_pause() -> void:
	paused = not paused

func thinking_elapsed_ms(p: int) -> int:
	return Time.get_ticks_msec() - _thinking_since[p] if busy[p] else 0

## Human UI action -> Sim.submit (same tool schema as AIs).
func submit_human(player: int, cmd: Dictionary) -> Dictionary:
	if finished:
		return {"ok": false, "error": "match_over"}
	var r: Dictionary = sim.submit(player, cmd)
	human_result.emit(cmd, r)
	return r

func _process(delta: float) -> void:
	if sim == null or finished:
		return
	if paused:
		return
	# fast mode: sim waits for in-flight decisions (wall-clock irrelevant)
	if time_mode == "fast" and (busy[0] or busy[1]):
		return
	_acc += delta * TICK_HZ * speed
	var steps := 0
	while _acc >= 1.0 and steps < MAX_STEPS_PER_FRAME:
		_acc -= 1.0
		steps += 1
		_schedule_agents()
		sim.step()
		ticked.emit(int(sim.tick))
		if int(sim.tick) % 5 == 0:
			_refresh_obs()
		var w := int(sim.winner())
		if w != -1:
			finished = true
			_flush_events()
			game_over.emit(w)
			return
		if time_mode == "fast" and (busy[0] or busy[1]):
			_acc = 0.0
			break
	if steps >= MAX_STEPS_PER_FRAME:
		_acc = minf(_acc, 2.0)
	alpha = clampf(_acc, 0.0, 1.0)
	if steps > 0:
		_flush_events()

func _flush_events() -> void:
	var evs: Array = sim.events_since(_last_event_tick)
	_last_event_tick = int(sim.tick)
	if not evs.is_empty():
		events.emit(evs)

func _refresh_obs() -> void:
	for p in 2:
		obs_cache[p] = sim.observe(p)

func _schedule_agents() -> void:
	var t := int(sim.tick)
	for p in 2:
		if controllers[p] == null or busy[p] or t < ready_tick[p]:
			continue
		_run_decision(p, t)

func _run_decision(p: int, t: int) -> void:
	busy[p] = true
	_thinking_since[p] = Time.get_ticks_msec()
	thinking_started.emit(p, t)
	var obs: Dictionary = sim.observe(p)
	var ctx := {"tick": t, "last_cost": last_cost[p], "time_mode": time_mode}
	var t0 := Time.get_ticks_msec()
	var res: Variant = await controllers[p].decide(obs, ctx)
	if not is_instance_valid(self) or sim == null:
		return
	var wall := Time.get_ticks_msec() - t0
	if not (res is Dictionary):
		res = {"commands": [], "thinking": "(controller returned nothing)"}
	var latency := int(res.get("latency_ms", wall))
	var cost := 0
	match time_mode:
		"fixed": cost = int(config.get("fixed_latency_ticks", 0))
		_: cost = int(ceil(latency * 1.0 / TICK_MS))
	var max_ms := int(config.get("players", [{}, {}])[p].get("controller", {}).get("max_think_ms", 0)) if p < config.get("players", []).size() else 0
	var cmds: Array = res.get("commands", [])
	if max_ms > 0 and latency > max_ms:
		cost = int(ceil(max_ms * 1.0 / TICK_MS))
		cmds = []
	var apply_tick := t + cost
	if apply_tick <= int(sim.tick):
		apply_tick = int(sim.tick) + 1   # realtime: answer arrives "now"
	var wait := 0
	var results: Array = []
	var sent := 0
	for c in cmds:
		if not (c is Dictionary):
			continue
		var tool := str(c.get("tool", ""))
		if tool == "wait":
			wait = maxi(wait, clampi(int(c.get("ticks", 1)), 1, 200))
			results.append({"ok": true})
			continue
		if tool == "note":
			results.append({"ok": true})
			continue
		if sent >= MAX_COMMANDS:
			results.append({"ok": false, "error": "too_many_commands"})
			continue
		sent += 1
		results.append(sim.submit(p, c, apply_tick))
	ready_tick[p] = maxi(t + cost, t + 1) + wait
	ready_tick[p] = maxi(ready_tick[p], int(sim.tick) + 1)
	last_cost[p] = {"ms": latency, "ticks": cost}
	busy[p] = false
	var out := {
		"tick": t, "apply_tick": apply_tick, "thinking": str(res.get("thinking", "")),
		"commands": cmds, "results": results, "latency_ms": latency, "cost_ticks": cost,
		"tokens": res.get("tokens", {}),
	}
	if controllers[p].has_meta("fallback_note"):
		out.thinking = "[" + str(controllers[p].get_meta("fallback_note")) + "]\n" + out.thinking
	decisions_log.append({"player": p, "tick": t, "cost_ticks": cost})
	decision.emit(p, out)
