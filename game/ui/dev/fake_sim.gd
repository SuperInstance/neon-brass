extends RefCounted
## DEV-ONLY stand-in for res://sim/sim.gd (spec §2) so the UI lane can render
## and play before the SIM lane lands. Not deterministic-grade, not authoritative.
## SimFactory uses the real Sim automatically once res://sim/sim.gd exists.

const TICK_MS := 50
const W := 64
const H := 64

var tick: int = 0
var config: Dictionary
var map_data: Dictionary
var rng := RandomNumberGenerator.new()

var _ents: Dictionary = {}          # id -> dict
var _next_id: int = 1
var _queue: Array = []              # [{apply_tick, player, cmd}]
var _events: Array = []
var _log: Array = []
var _players: Array = []            # [{faction, brass, groups, cooldowns}]
var _winner: int = -1
var _vis: Array = [PackedByteArray(), PackedByteArray()]
var _exp: Array = [PackedByteArray(), PackedByteArray()]
var _stats: Array = []

const UNITS := {
	"worker":   {"hp": 40,  "speed": 0.11, "range": 0.9, "dmg": 3,  "cd": 20, "cost": 50,  "time": 200, "vision": 6, "pop": 1},
	"infantry": {"hp": 60,  "speed": 0.14, "range": 5.0, "dmg": 8,  "cd": 16, "cost": 90,  "time": 280, "vision": 8, "pop": 1},
	"tank":     {"hp": 320, "speed": 0.09, "range": 6.5, "dmg": 38, "cd": 44, "cost": 260, "time": 520, "vision": 9, "pop": 3},
}
const BUILDINGS := {
	"hq":       {"hp": 1500, "size": 3, "cost": 400, "time": 1200, "vision": 10, "trains": ["worker"]},
	"barracks": {"hp": 500,  "size": 3, "cost": 150, "time": 500,  "vision": 7,  "trains": ["infantry"]},
	"factory":  {"hp": 700,  "size": 3, "cost": 250, "time": 700,  "vision": 7,  "trains": ["tank"]},
}

func _init(cfg: Dictionary = {}) -> void:
	config = cfg
	rng.seed = int(cfg.get("seed", 1234))
	map_data = _load_map(str(cfg.get("map", "")))
	for p in 2:
		var faction := "hackers"
		var ps: Array = cfg.get("players", [])
		if p < ps.size():
			faction = str(ps[p].get("faction", "hackers" if p == 0 else "suits"))
		elif p == 1:
			faction = "suits"
		_players.append({"faction": faction, "brass": 500, "groups": {}, "pop": 0})
		_stats.append({"resources_gathered": 0, "units_built": 0, "units_lost": 0, "kills": 0, "buildings_built": 0, "hq_hp": 1500})
		_vis[p].resize(W * H)
		_exp[p].resize(W * H)
	for r in map_data.get("resources", []):
		_spawn("resource", -1, str(r.get("type", "brass_node")), float(r.x) + 0.5, float(r.y) + 0.5, {"amount": int(r.get("amount", 3000))})
	var starts: Array = map_data.get("starts", [])
	for p in 2:
		var s: Dictionary = starts[p]
		var hq := _spawn("building", p, "hq", float(s.x) + 1.5, float(s.y) + 1.5, {})
		hq.progress = 1.0
		var dir := 1.0 if p == 0 else -1.0
		for i in 4:
			_spawn("unit", p, "worker", float(s.x) + 1.5 + dir * (2.5 + (i % 2)), float(s.y) + 0.5 + i, {})
	_update_fog()

# ---------------------------------------------------------------- map
func _load_map(path: String) -> Dictionary:
	if path != "" and FileAccess.file_exists(path):
		var d = JSON.parse_string(FileAccess.get_file_as_string(path))
		if d is Dictionary:
			return d
	# procedural fallback: symmetric district with blocks and decoration
	var rows: Array = []
	for y in H:
		var row := ""
		for x in W:
			var c := "."
			var bx := x % 12
			var by := y % 12
			var inner := x > 3 and x < 60 and y > 3 and y < 60
			if inner and bx >= 5 and bx <= 6 and by >= 5 and by <= 6 and not _near_start(x, y):
				c = "#"
			elif inner and ((bx == 4 and by == 9) or (bx == 9 and by == 3)) and not _near_start(x, y):
				c = "~"
			row += c
		rows.append(row)
	return {
		"name": "dev_district", "width": W, "height": H,
		"starts": [{"x": 6, "y": 6}, {"x": 55, "y": 55}],
		"tiles": rows,
		"resources": [
			{"type": "brass_node", "x": 12, "y": 5, "amount": 3000},
			{"type": "brass_node", "x": 5, "y": 13, "amount": 3000},
			{"type": "brass_node", "x": 13, "y": 12, "amount": 3000},
			{"type": "brass_node", "x": 51, "y": 58, "amount": 3000},
			{"type": "brass_node", "x": 58, "y": 50, "amount": 3000},
			{"type": "brass_node", "x": 50, "y": 51, "amount": 3000},
			{"type": "brass_node", "x": 28, "y": 34, "amount": 4000},
			{"type": "brass_node", "x": 35, "y": 29, "amount": 4000},
		],
	}

func _near_start(x: int, y: int) -> bool:
	return (x < 18 and y < 18) or (x > 45 and y > 45)

func _blocked(x: float, y: float) -> bool:
	var tx := int(floor(x))
	var ty := int(floor(y))
	if tx < 0 or ty < 0 or tx >= W or ty >= H:
		return true
	return str(map_data.tiles[ty])[tx] == "#"

# ---------------------------------------------------------------- API
func step() -> void:
	tick += 1
	var due: Array = []
	var rest: Array = []
	for q in _queue:
		if q.apply_tick <= tick:
			due.append(q)
		else:
			rest.append(q)
	_queue = rest
	for q in due:
		_apply(q.player, q.cmd)
		_log.append({"tick": tick, "player": q.player, "cmd": q.cmd})
	var ids := _ents.keys()
	ids.sort()
	for id in ids:
		if not _ents.has(id):
			continue
		var e: Dictionary = _ents[id]
		match e.kind:
			"unit": _sim_unit(e)
			"building": _sim_building(e)
	if tick % 5 == 0:
		_update_fog()
	if tick % 40 == 0:
		_events = _events.filter(func(ev): return ev.tick > tick - 200)
	if _winner == -1 and tick >= int(config.get("max_ticks", 72000)):
		_winner = 2

func submit(player: int, cmd: Dictionary, apply_tick: int = -1) -> Dictionary:
	var tool := str(cmd.get("tool", ""))
	if not tool in ["move", "attack", "attack_move", "stop", "gather", "build", "train", "cancel", "set_rally", "use_ability", "group"]:
		return {"ok": false, "error": "bad_tool"}
	for uid in cmd.get("units", []):
		var e = _ents.get(int(uid))
		if e == null:
			return {"ok": false, "error": "no_such_entity"}
		if e.owner != player:
			return {"ok": false, "error": "not_owner"}
	if tool == "build":
		var b := str(cmd.get("building", ""))
		if not BUILDINGS.has(b) or b == "hq":
			return {"ok": false, "error": "bad_args"}
		if _players[player].brass < BUILDINGS[b].cost:
			return {"ok": false, "error": "cant_afford"}
		var sz: int = BUILDINGS[b].size
		for yy in range(int(cmd.y), int(cmd.y) + sz):
			for xx in range(int(cmd.x), int(cmd.x) + sz):
				if _blocked(xx + 0.5, yy + 0.5) or _occupied_by_building(xx, yy):
					return {"ok": false, "error": "bad_placement"}
		if b == "factory" and not _has_building(player, "barracks"):
			return {"ok": false, "error": "requires_building"}
	if tool == "train":
		var bld = _ents.get(int(cmd.get("building", -1)))
		if bld == null:
			return {"ok": false, "error": "no_such_entity"}
		if bld.owner != player:
			return {"ok": false, "error": "not_owner"}
		var u := str(cmd.get("unit", ""))
		if not u in BUILDINGS[bld.type].trains:
			return {"ok": false, "error": "bad_args"}
		if bld.queue.size() >= 5:
			return {"ok": false, "error": "queue_full"}
		if _players[player].brass < UNITS[u].cost:
			return {"ok": false, "error": "cant_afford"}
	if tool == "use_ability":
		if _players[player].faction != "hackers":
			return {"ok": false, "error": "no_ability"}
	if tool == "group":
		var slot := str(int(cmd.get("slot", 0)))
		if str(cmd.get("op", "")) == "recall":
			return {"ok": true, "units": _players[player].groups.get(slot, []).filter(func(i): return _ents.has(i))}
		_players[player].groups[slot] = cmd.get("units", []).duplicate()
		return {"ok": true}
	_queue.append({"apply_tick": tick + 1 if apply_tick < 0 else apply_tick, "player": player, "cmd": cmd.duplicate(true)})
	return {"ok": true}

func observe(player: int) -> Dictionary:
	var own_units: Array = []
	var own_b: Array = []
	var enemies: Array = []
	var res: Array = []
	var hq := {}
	for e in _ents.values():
		if e.owner == player:
			if e.kind == "unit":
				own_units.append({"id": e.id, "type": e.type, "x": snappedf(e.x, 0.1), "y": snappedf(e.y, 0.1), "hp": e.hp, "max_hp": e.max_hp, "state": e.state, "target": e.target})
			else:
				var bd := {"id": e.id, "type": e.type, "x": e.x, "y": e.y, "hp": e.hp, "max_hp": e.max_hp, "done": e.progress >= 1.0, "queue": e.queue.map(func(q): return q.unit)}
				if e.type == "hq":
					hq = bd
				own_b.append(bd)
		elif e.kind == "resource":
			if _is_visible(player, e.x, e.y):
				res.append({"id": e.id, "type": e.type, "x": e.x, "y": e.y, "amount": e.amount})
		elif _is_visible(player, e.x, e.y):
			enemies.append({"id": e.id, "type": e.type, "x": snappedf(e.x, 0.1), "y": snappedf(e.y, 0.1), "hp": e.hp, "max_hp": e.max_hp, "owner": e.owner})
	return {
		"tick": tick, "you": player, "faction": _players[player].faction,
		"resources": {"brass": _players[player].brass, "pop": _pop(player), "pop_cap": 40},
		"own": {"hq": hq, "buildings": own_b, "units": own_units},
		"visible_enemies": enemies, "visible_resources": res,
	}

func view(player: int) -> Dictionary:
	var out: Array = []
	for e in _ents.values():
		if player >= 0 and e.owner != player and e.kind == "unit" and not _is_visible(player, e.x, e.y):
			continue
		if player >= 0 and e.owner != player and e.owner >= 0 and e.kind == "building" and not _is_explored(player, e.x, e.y):
			continue
		out.append({
			"id": e.id, "owner": e.owner, "kind": e.kind, "type": e.type, "x": e.x, "y": e.y,
			"hp": e.hp, "max_hp": e.max_hp, "facing": e.facing, "state": e.state, "target": e.target,
			"progress": e.progress, "carrying": e.carrying,
			"queue": e.get("queue", []).map(func(q): return {"unit": q.unit, "left_ticks": q.left}),
			"amount": e.get("amount", 0),
			"rally": e.get("rally", {}),
		})
	if player < 0:
		var full := PackedByteArray()
		full.resize(W * H)
		full.fill(1)
		return {"entities": out, "visible": full, "explored": full}
	return {"entities": out, "visible": _vis[player], "explored": _exp[player]}

func events_since(t: int) -> Array:
	return _events.filter(func(ev): return ev.tick > t)

func winner() -> int:
	return _winner

func state_hash() -> int:
	return hash([tick, _ents.size()])

func action_log() -> Array:
	return _log

func stats() -> Dictionary:
	return {"0": _stats[0], "1": _stats[1]}

func resources(player: int) -> Dictionary:
	return {"brass": _players[player].brass, "pop": _pop(player), "pop_cap": 40}

# ---------------------------------------------------------------- internals
func _spawn(kind: String, owner: int, type: String, x: float, y: float, extra: Dictionary) -> Dictionary:
	var hp := 1
	if kind == "unit":
		hp = UNITS[type].hp
		if _players[owner].faction == "hackers":
			hp = int(hp * 0.8)
	elif kind == "building":
		hp = BUILDINGS[type].hp
	var e := {"id": _next_id, "kind": kind, "owner": owner, "type": type, "x": x, "y": y, "hp": hp, "max_hp": hp,
		"facing": 0.0, "state": "idle", "target": -1, "progress": 1.0, "carrying": 0, "queue": [], "cd": 0,
		"order": "", "tx": x, "ty": y, "node": -1, "builder_of": -1}
	e.merge(extra, true)
	_ents[_next_id] = e
	_next_id += 1
	return e

func _has_building(p: int, t: String) -> bool:
	for e in _ents.values():
		if e.owner == p and e.type == t and e.progress >= 1.0:
			return true
	return false

func _occupied_by_building(tx: int, ty: int) -> bool:
	for e in _ents.values():
		if e.kind == "building" or e.kind == "resource":
			var half := 1.5 if e.kind == "building" else 0.5
			if tx + 0.5 > e.x - half and tx + 0.5 < e.x + half and ty + 0.5 > e.y - half and ty + 0.5 < e.y + half:
				return true
	return false

func _pop(p: int) -> int:
	var n := 0
	for e in _ents.values():
		if e.owner == p and e.kind == "unit":
			n += UNITS[e.type].pop
		elif e.owner == p and e.kind == "building":
			for q in e.queue:
				n += UNITS[q.unit].pop
	return n

func _apply(p: int, cmd: Dictionary) -> void:
	var units: Array = cmd.get("units", [])
	match str(cmd.tool):
		"move", "attack_move":
			var n := 0
			for uid in units:
				var u = _ents.get(int(uid))
				if u == null:
					continue
				var off := _formation(n, units.size())
				u.order = cmd.tool
				u.tx = float(cmd.x) + off.x
				u.ty = float(cmd.y) + off.y
				u.target = -1
				u.state = "moving"
				n += 1
		"attack":
			for uid in units:
				var u = _ents.get(int(uid))
				if u:
					u.order = "attack"
					u.target = int(cmd.target)
		"stop":
			for uid in units:
				var u = _ents.get(int(uid))
				if u:
					u.order = ""
					u.state = "idle"
					u.target = -1
		"gather":
			for uid in units:
				var u = _ents.get(int(uid))
				if u and u.type == "worker":
					u.order = "gather"
					u.node = int(cmd.node)
					u.target = int(cmd.node)
		"build":
			var w = _ents.get(int(cmd.unit))
			var b := str(cmd.building)
			if w == null or _players[p].brass < BUILDINGS[b].cost:
				return
			_players[p].brass -= BUILDINGS[b].cost
			var sz: int = BUILDINGS[b].size
			var bld := _spawn("building", p, b, float(cmd.x) + sz * 0.5, float(cmd.y) + sz * 0.5, {})
			bld.progress = 0.0
			bld.hp = int(bld.max_hp * 0.1)
			bld.state = "constructing"
			w.order = "build"
			w.target = bld.id
			_ev("build_start", bld.x, bld.y, {"to": bld.id, "owner": p, "unit_type": b})
		"train":
			var bld = _ents.get(int(cmd.building))
			if bld == null:
				return
			for i in int(cmd.get("count", 1)):
				var u := str(cmd.unit)
				if bld.queue.size() >= 5 or _players[p].brass < UNITS[u].cost:
					break
				_players[p].brass -= UNITS[u].cost
				bld.queue.append({"unit": u, "left": UNITS[u].time})
		"cancel":
			var bld = _ents.get(int(cmd.building))
			var i := int(cmd.get("index", 0))
			if bld and i < bld.queue.size():
				_players[p].brass += UNITS[bld.queue[i].unit].cost
				bld.queue.remove_at(i)
		"set_rally":
			var bld = _ents.get(int(cmd.building))
			if bld:
				bld.rally = {"x": float(cmd.x), "y": float(cmd.y), "node": int(cmd.get("node", -1))}
		"use_ability":
			var u = _ents.get(int(cmd.unit))
			var t = _ents.get(int(cmd.get("target", -1)))
			if u and t and t.type == "worker" and t.owner != p:
				t.owner = p
				t.order = ""
				_ev("ability", t.x, t.y, {"from": u.id, "to": t.id, "owner": p, "unit_type": "hijack"})

func _formation(i: int, n: int) -> Vector2:
	if n <= 1:
		return Vector2.ZERO
	var cols := int(ceil(sqrt(n)))
	return Vector2((i % cols) - (cols - 1) * 0.5, (i / cols) - (cols - 1) * 0.5) * 0.9

func _move_toward(u: Dictionary, tx: float, ty: float, stop_at: float) -> bool:
	var d := Vector2(tx - u.x, ty - u.y)
	var dist := d.length()
	if dist <= stop_at:
		return true
	var sp: float = UNITS[u.type].speed
	if _players[u.owner].faction == "hackers":
		sp *= 1.2
	var stepv: Vector2 = d / dist * minf(sp, dist - stop_at)
	var nx: float = u.x + stepv.x
	var ny: float = u.y + stepv.y
	if _blocked(nx, ny):
		# naive slide
		if not _blocked(nx, u.y):
			ny = u.y
		elif not _blocked(u.x, ny):
			nx = u.x
		else:
			return true
	u.x = clampf(nx, 0.2, W - 0.2)
	u.y = clampf(ny, 0.2, H - 0.2)
	u.facing = atan2(stepv.y, stepv.x)
	return false

func _nearest_enemy(u: Dictionary, radius: float) -> Dictionary:
	var best := {}
	var bd := radius
	for e in _ents.values():
		if e.owner < 0 or e.owner == u.owner or e.kind == "resource":
			continue
		var d := Vector2(e.x - u.x, e.y - u.y).length()
		if d < bd:
			bd = d
			best = e
	return best

func _nearest_hq(u: Dictionary) -> Dictionary:
	var best := {}
	var bd := 1e9
	for e in _ents.values():
		if e.owner == u.owner and e.type == "hq":
			var d := Vector2(e.x - u.x, e.y - u.y).length()
			if d < bd:
				bd = d
				best = e
	return best

func _sim_unit(u: Dictionary) -> void:
	var st: Dictionary = UNITS[u.type]
	if u.cd > 0:
		u.cd -= 1
	match u.order:
		"move":
			if _move_toward(u, u.tx, u.ty, 0.1):
				u.order = ""
				u.state = "idle"
			else:
				u.state = "moving"
			return
		"attack":
			var t = _ents.get(u.target)
			if t == null:
				u.order = ""
				u.state = "idle"
				return
			_engage(u, t)
			return
		"gather":
			_gather(u)
			return
		"build":
			var b = _ents.get(u.target)
			if b == null or b.progress >= 1.0:
				u.order = ""
				u.state = "idle"
				return
			if _move_toward(u, b.x, b.y, 1.9):
				u.state = "building"
				b.progress = minf(1.0, b.progress + 1.0 / BUILDINGS[b.type].time)
				b.hp = mini(b.max_hp, b.hp + int(ceil(b.max_hp * 0.9 / BUILDINGS[b.type].time)))
				if b.progress >= 1.0:
					b.state = "idle"
					_stats[b.owner].buildings_built += 1
					_ev("build_done", b.x, b.y, {"to": b.id, "owner": b.owner, "unit_type": b.type})
			else:
				u.state = "moving"
			return
	# idle or attack-move: auto-acquire
	if u.type != "worker" or u.order == "attack_move":
		var foe := _nearest_enemy(u, float(st.range) + 3.0)
		if not foe.is_empty():
			_engage(u, foe)
			return
	if u.order == "attack_move":
		if _move_toward(u, u.tx, u.ty, 0.1):
			u.order = ""
			u.state = "idle"
		else:
			u.state = "moving"
		return
	u.state = "idle"
	u.target = -1

func _engage(u: Dictionary, t: Dictionary) -> void:
	var st: Dictionary = UNITS[u.type]
	u.target = t.id
	var reach: float = st.range + (1.4 if t.kind == "building" else 0.0)
	if _move_toward(u, t.x, t.y, reach):
		u.state = "attacking"
		u.facing = atan2(t.y - u.y, t.x - u.x)
		if u.cd <= 0:
			u.cd = st.cd
			_ev("shot", u.x, u.y, {"from": u.id, "to": t.id, "owner": u.owner, "unit_type": u.type})
			var dmg: int = st.dmg
			_damage(t, dmg, u)
			_ev("hit", t.x, t.y, {"from": u.id, "to": t.id, "owner": u.owner, "unit_type": u.type, "damage": dmg})
			if u.type == "tank":
				for e in _ents.values():
					if e.id != t.id and e.owner >= 0 and e.owner != u.owner and Vector2(e.x - t.x, e.y - t.y).length() < 1.2:
						_damage(e, dmg / 3, u)
	else:
		u.state = "moving"

func _damage(t: Dictionary, dmg: int, src: Dictionary) -> void:
	if not _ents.has(t.id):
		return
	t.hp -= dmg
	if t.owner >= 0 and t.kind == "building" and tick % 60 == 0:
		_ev("alert", t.x, t.y, {"owner": t.owner, "unit_type": "under_attack"})
	if t.hp <= 0:
		_ents.erase(t.id)
		_stats[t.owner].units_lost += 1
		_stats[src.owner].kills += 1
		_ev("death", t.x, t.y, {"to": t.id, "owner": t.owner, "unit_type": t.type})
		if t.type == "hq":
			_ev("hq_destroyed", t.x, t.y, {"to": t.id, "owner": t.owner, "unit_type": "hq"})
			_winner = 1 - t.owner

func _gather(u: Dictionary) -> void:
	var node = _ents.get(u.node)
	var cap := 10 if _players[u.owner].faction == "suits" else 8
	if u.carrying >= cap or node == null:
		if u.carrying == 0 and node == null:
			u.order = ""
			u.state = "idle"
			return
		var hq := _nearest_hq(u)
		if hq.is_empty():
			return
		u.target = hq.id
		if _move_toward(u, hq.x, hq.y, 1.9):
			_players[u.owner].brass += u.carrying
			_stats[u.owner].resources_gathered += u.carrying
			_ev("deposit", u.x, u.y, {"from": u.id, "owner": u.owner, "damage": u.carrying})
			u.carrying = 0
			u.target = u.node
		u.state = "gathering"
		return
	u.target = node.id
	u.state = "gathering"
	if _move_toward(u, node.x, node.y, 0.9):
		if tick % 12 == 0:
			u.carrying += 1
			node.amount -= 1
			if u.carrying == 1:
				_ev("gather", node.x, node.y, {"from": u.id, "to": node.id, "owner": u.owner})
			if node.amount <= 0:
				_ents.erase(node.id)

func _sim_building(b: Dictionary) -> void:
	if b.type == "hq":
		_stats[b.owner].hq_hp = b.hp
	if b.progress < 1.0 or b.queue.is_empty():
		if b.progress >= 1.0:
			b.state = "idle"
		return
	b.state = "training"
	b.queue[0].left -= 1
	if b.queue[0].left <= 0:
		var ut: String = b.queue[0].unit
		b.queue.remove_at(0)
		var ang := rng.randf() * TAU
		var u := _spawn("unit", b.owner, ut, b.x + cos(ang) * 2.2, b.y + sin(ang) * 2.2, {})
		_stats[b.owner].units_built += 1
		_ev("train_done", u.x, u.y, {"to": u.id, "owner": b.owner, "unit_type": ut})
		var r: Dictionary = b.get("rally", {})
		if not r.is_empty():
			if int(r.get("node", -1)) >= 0 and ut == "worker":
				u.order = "gather"
				u.node = int(r.node)
			else:
				u.order = "move"
				u.tx = float(r.x)
				u.ty = float(r.y)

func _ev(type: String, x: float, y: float, extra: Dictionary) -> void:
	var ev := {"tick": tick, "type": type, "x": x, "y": y}
	ev.merge(extra)
	_events.append(ev)

func _is_visible(p: int, x: float, y: float) -> bool:
	var tx := clampi(int(x), 0, W - 1)
	var ty := clampi(int(y), 0, H - 1)
	return _vis[p][ty * W + tx] != 0

func _is_explored(p: int, x: float, y: float) -> bool:
	var tx := clampi(int(x), 0, W - 1)
	var ty := clampi(int(y), 0, H - 1)
	return _exp[p][ty * W + tx] != 0

func _update_fog() -> void:
	for p in 2:
		_vis[p].fill(0)
	for e in _ents.values():
		if e.owner < 0:
			continue
		var r: int = UNITS[e.type].vision if e.kind == "unit" else BUILDINGS[e.type].vision
		var cx := int(e.x)
		var cy := int(e.y)
		for y in range(maxi(0, cy - r), mini(H, cy + r + 1)):
			for x in range(maxi(0, cx - r), mini(W, cx + r + 1)):
				if (x - cx) * (x - cx) + (y - cy) * (y - cy) <= r * r:
					_vis[e.owner][y * W + x] = 1
					_exp[e.owner][y * W + x] = 1
