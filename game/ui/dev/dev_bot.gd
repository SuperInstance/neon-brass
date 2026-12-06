extends RefCounted
## DEV-ONLY scripted opponent used by the in-UI driver until the AI lane's
## scripted bot lands. Implements the §8 Controller surface: decide(obs, ctx).
## Reads only §9 observation fields; emits §5 commands.

var player: int = 0
var level := "normal"
var _attack_wave := 6
var _rally_set := {}
var _scouted := false

func _init(p: int = 0, lvl: String = "normal") -> void:
	player = p
	level = lvl
	_attack_wave = {"easy": 8, "normal": 6, "hard": 5}.get(lvl, 6)

func decide(obs: Dictionary, ctx: Dictionary) -> Dictionary:
	var cmds: Array = []
	var notes: PackedStringArray = []
	var own: Dictionary = obs.get("own", {})
	var units: Array = own.get("units", [])
	var buildings: Array = own.get("buildings", [])
	var brass := int(obs.get("resources", {}).get("brass", 0))
	var pop := int(obs.get("resources", {}).get("pop", 0))
	var cap := int(obs.get("resources", {}).get("pop_cap", 40))
	var hq: Dictionary = own.get("hq", {})
	var workers := units.filter(func(u): return u.type == "worker")
	var army := units.filter(func(u): return u.type != "worker")
	var res: Array = obs.get("visible_resources", [])
	var enemies: Array = obs.get("visible_enemies", [])
	var have := {}
	for b in buildings:
		have[b.type] = have.get(b.type, 0) + 1
	# idle workers -> nearest brass
	var idle := workers.filter(func(u): return u.state == "idle")
	if not idle.is_empty() and not res.is_empty():
		for w in idle:
			var best = _nearest(w, res)
			cmds.append({"tool": "gather", "units": [w.id], "node": best.id})
		notes.append("%d idle workers back to brass." % idle.size())
	# economy
	if not hq.is_empty() and workers.size() < 12 and brass >= 50 and hq.get("queue", []).size() < 2 and pop < cap:
		cmds.append({"tool": "train", "building": hq.id, "unit": "worker", "count": 1})
		brass -= 50
		notes.append("More workers: %d/12." % workers.size())
	# tech
	if not have.has("barracks") and brass >= 150 and workers.size() >= 5 and not hq.is_empty():
		var w = workers[workers.size() - 1]
		var spot := _build_spot(hq, 1)
		cmds.append({"tool": "build", "unit": w.id, "building": "barracks", "x": spot.x, "y": spot.y})
		brass -= 150
		notes.append("Placing barracks at (%d,%d)." % [spot.x, spot.y])
	elif have.has("barracks") and not have.has("factory") and brass >= 250 and workers.size() >= 8 and not hq.is_empty():
		var w = workers[0]
		var spot := _build_spot(hq, 2)
		cmds.append({"tool": "build", "unit": w.id, "building": "factory", "x": spot.x, "y": spot.y})
		brass -= 250
		notes.append("Factory for heavy armour.")
	for b in buildings:
		if not b.get("done", true):
			continue
		var q: Array = b.get("queue", [])
		if b.type == "barracks" and q.size() < 2 and brass >= 90 and pop < cap:
			cmds.append({"tool": "train", "building": b.id, "unit": "infantry", "count": 1})
			brass -= 90
		elif b.type == "factory" and q.size() < 1 and brass >= 260 and pop < cap - 2:
			cmds.append({"tool": "train", "building": b.id, "unit": "tank", "count": 1})
			brass -= 260
		if b.type != "hq" and not _rally_set.has(b.id) and not hq.is_empty():
			_rally_set[b.id] = true
			var dir := 1.0 if float(hq.x) < 32 else -1.0
			cmds.append({"tool": "set_rally", "building": b.id, "x": float(hq.x) + dir * 7.0, "y": float(hq.y) + dir * 7.0})
	# army
	var threats := enemies.filter(func(e): return not hq.is_empty() and Vector2(e.x - hq.x, e.y - hq.y).length() < 14.0)
	if not threats.is_empty() and not army.is_empty():
		var t = threats[0]
		cmds.append({"tool": "attack_move", "units": army.map(func(u): return u.id), "x": float(t.x), "y": float(t.y)})
		notes.append("Threat near base at (%d,%d): defending with %d units." % [t.x, t.y, army.size()])
	elif army.size() >= _attack_wave:
		var target := _enemy_base_guess(obs, hq)
		var idle_army := army.filter(func(u): return u.state == "idle")
		if idle_army.size() >= _attack_wave / 2:
			cmds.append({"tool": "attack_move", "units": idle_army.map(func(u): return u.id), "x": target.x, "y": target.y})
			notes.append("Wave of %d pushing to (%d,%d)." % [idle_army.size(), target.x, target.y])
	if notes.is_empty():
		notes.append("Holding. %d brass, %d workers, %d army." % [brass, workers.size(), army.size()])
	cmds.append({"tool": "wait", "ticks": 10})
	return {"commands": cmds, "thinking": " ".join(notes), "latency_ms": 0}

func _nearest(u: Dictionary, list: Array) -> Dictionary:
	var best: Dictionary = list[0]
	var bd := 1e9
	for r in list:
		var d := Vector2(float(r.x) - float(u.x), float(r.y) - float(u.y)).length_squared()
		if d < bd:
			bd = d
			best = r
	return best

func _build_spot(hq: Dictionary, n: int) -> Vector2i:
	var dir := 1 if float(hq.x) < 32 else -1
	var offs := [Vector2i(5, -1), Vector2i(-1, 5), Vector2i(5, 4), Vector2i(4, 8)]
	var o: Vector2i = offs[(n - 1) % offs.size()]
	return Vector2i(int(hq.x) + o.x * dir - (2 if dir < 0 else 0), int(hq.y) + o.y * dir - (2 if dir < 0 else 0))

func _enemy_base_guess(obs: Dictionary, hq: Dictionary) -> Vector2:
	for b in obs.get("known_enemy_buildings", []):
		if b.type == "hq":
			return Vector2(b.x, b.y)
	var m: Dictionary = obs.get("map", {"w": 64, "h": 64})
	if hq.is_empty():
		return Vector2(32, 32)
	return Vector2(float(m.get("w", 64)) - float(hq.x), float(m.get("h", 64)) - float(hq.y))
