extends SceneTree
## Dev motion test for the character and walker clips (#49): a small staged scene on the open
## test map, drawn by the real WorldView with the sim stepping at 20 ticks/s, for recording.
##   godot --resolution 960x540 --path game --write-movie /abs/out.avi --fixed-fps 30 \
##       -s res://assets/tools/blender/nb_motion.gd -- --scene=duel|workers|cutouts|tanks [--player=0|1]
##       [--dist=6] [--seconds=10] [--follow=<i>] [--look-off=models]
## duel     two infantry per side stand (idle), walk at each other, then shoot
## workers  the player's starting workers stand, then gather: walk, work, carry back
## cutouts  two Hackers infantry and a worker walk from the lit HQ street into the dark
## tanks    one tank per side drives a loop, then they meet and fire
## Uses the sim's debug spawn helper and normal commands; nothing here is gameplay.

const TPS := 20.0

var world: WorldView
var sim
var scene := "duel"
var player := 0
var dist := 6.0
var seconds := 10.0
var frames := 0
var acc := 0.0
var focus := Vector2(16, 16)
var follow: Array = []        # unit ids the camera can follow
var follow_i := -1            # --follow=<index into them>: keep that unit centred
var script_cmds: Array = []   # [tick, player, command]

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			scene = a.substr(8)
		elif a.begins_with("--player="):
			player = int(a.substr(9))
		elif a.begins_with("--dist="):
			dist = float(a.substr(7))
		elif a.begins_with("--follow="):
			follow_i = int(a.substr(9))
		elif a.begins_with("--seconds="):
			seconds = float(a.substr(10))
	sim = Sim.new({"seed": 7, "map": "test_small", "players": [{"faction": "hackers"}, {"faction": "suits"}]})
	match scene:
		"duel":
			var a: Array = []
			var b: Array = []
			for i in 2:
				a.append(sim.debug_spawn(0, "infantry", 4.0, 16.0 + i * 1.6))
				b.append(sim.debug_spawn(1, "infantry", 13.0, 16.0 + i * 1.6))
			script_cmds = [[30, 0, {"tool": "attack_move", "units": a, "x": 9.5, "y": 17.0}],
				[30, 1, {"tool": "attack_move", "units": b, "x": 7.5, "y": 17.0}]]
			focus = Vector2(8.5, 17)
			follow = a + b
		"cutouts":
			var c0: int = sim.debug_spawn(0, "infantry", 8.6, 9.2)
			var c1: int = sim.debug_spawn(0, "infantry", 9.8, 9.6)
			var w0: int = sim.debug_spawn(0, "worker", 9.2, 10.4)
			script_cmds = [[40, 0, {"tool": "move", "units": [c0, c1, w0], "x": 8.5, "y": 18.0}]]
			focus = Vector2(9, 10)
			follow = [c0, c1, w0]
		"tanks":
			var t0: int = sim.debug_spawn(0, "tank", 4.0, 15.0)
			var t1: int = sim.debug_spawn(1, "tank", 13.0, 19.0)
			script_cmds = [[20, 0, {"tool": "move", "units": [t0], "x": 8.5, "y": 15.0}],
				[20, 1, {"tool": "move", "units": [t1], "x": 8.5, "y": 19.0}],
				[90, 0, {"tool": "move", "units": [t0], "x": 5.0, "y": 19.0}],
				[90, 1, {"tool": "move", "units": [t1], "x": 12.0, "y": 15.0}],
				[160, 0, {"tool": "attack_move", "units": [t0], "x": 8.5, "y": 17.0}],
				[160, 1, {"tool": "attack_move", "units": [t1], "x": 8.5, "y": 17.0}]]
			focus = Vector2(8.5, 17)
			follow = [t0, t1]
		_:
			var v: Dictionary = sim.view(-1)
			var workers: Array = []
			var nodes: Array = []
			var c := Vector2.ZERO
			for e in v.get("entities", []):
				if str(e.get("type", "")) == "worker" and int(e.get("owner", -1)) == player:
					workers.append(int(e.id))
					c += Vector2(float(e.x), float(e.y))
				elif str(e.get("type", "")) == "brass_node":
					nodes.append(e)
			c /= maxf(workers.size(), 1.0)
			var best: Dictionary = {}
			for n in nodes:
				if best.is_empty() or Vector2(float(n.x), float(n.y)).distance_to(c) < Vector2(float(best.x), float(best.y)).distance_to(c):
					best = n
			script_cmds = [[30, player, {"tool": "gather", "units": workers, "node": int(best.id)}]]
			focus = (c + Vector2(float(best.x), float(best.y))) * 0.5
			follow = workers
			print("workers ", workers, " node ", best.id, " focus ", focus)
	world = WorldView.new()
	root.add_child(world)
	world.setup(sim._map_data, ["hackers", "suits"], 0, false)
	world.cam.dist = dist
	world.cam._target_dist = dist
	world.cam.focus(focus)
	world.sync(sim.view(-1))

func _process(delta: float) -> bool:
	frames += 1
	acc += delta * TPS
	while acc >= 1.0:
		acc -= 1.0
		for sc in script_cmds:
			if int(sc[0]) == sim.tick:
				var r: Dictionary = sim.submit(int(sc[1]), sc[2])
				if not r.get("ok", false):
					print("command refused: ", r)
		sim.step()
		world.play_events(sim.events_since(sim.tick - 1))
		world.sync(sim.view(-1))
	world.alpha = acc
	if follow_i >= 0 and follow_i < follow.size():
		var ev: EntityVisual = world.visuals.get(follow[follow_i])
		if ev and is_instance_valid(ev):
			world.cam.focus(Vector2(ev.position.x, ev.position.z))
	return frames >= int(seconds * 30.0)
