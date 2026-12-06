extends SceneTree
## Dev: render the world with the fake sim, run some ticks of scripted combat,
## save a screenshot. godot --path game -s res://ui/dev/render_test.gd -- --out=/tmp/x.png

var world: WorldView
var sim
var frames := 0
var out := "user://render_test.png"
var focus := Vector2(10, 10)
var dist := 22.0
var nofog := false
var shot_frame := 90

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--focus="):
			var p := a.substr(8).split(",")
			focus = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("--frame="):
			shot_frame = int(a.substr(8))
		elif a == "--nofog":
			nofog = true
		elif a.begins_with("--dist="):
			dist = float(a.substr(7))
	sim = load("res://ui/dev/fake_sim.gd").new({"seed": 7, "players": [{"faction": "hackers"}, {"faction": "suits"}]})
	# spawn armies near the middle for a fight
	for i in 6:
		sim._spawn("unit", 0, "infantry", 26.0 + i * 0.7, 26.0 + (i % 2), {})
		sim._spawn("unit", 1, "infantry", 33.0 + i * 0.7, 31.0 + (i % 2), {})
	sim._spawn("unit", 0, "tank", 25.0, 28.5, {})
	sim._spawn("unit", 1, "tank", 35.0, 33.0, {})
	sim._spawn("building", 0, "barracks", 13.5, 9.5, {})
	sim._spawn("building", 0, "factory", 9.5, 14.5, {"progress": 0.5})
	var ids: Array = []
	for e in sim.view(-1).entities:
		if e.kind == "unit" and e.type != "worker":
			sim.submit(e.owner, {"tool": "attack_move", "units": [e.id], "x": 30.0, "y": 30.0})
	for e in sim.view(-1).entities:
		if e.type == "worker" and e.owner == 0:
			sim.submit(0, {"tool": "gather", "units": [e.id], "node": 1})
	world = WorldView.new()
	root.add_child(world)
	world.setup(sim.map_data, ["hackers", "suits"], 0, not nofog)
	world.cam.dist = dist
	world.cam.focus(focus)

func _process(delta: float) -> bool:
	frames += 1
	for i in 3:
		sim.step()
	world.sync(sim.view(0))
	world.play_events(sim.events_since(sim.tick - 3))
	world.alpha = 1.0
	if frames == shot_frame:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(out)
		print("saved ", out, " tick=", sim.tick)
		return true
	return false
