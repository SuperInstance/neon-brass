extends SceneTree
## Dev viewer for the faction models (#49): both bases with every building, tanks and a
## brass node on the open test map, drawn by the real WorldView (look pass, ink, light map),
## no fight. See nb_motion.gd for moving scenes. The sim is only used to place entities; it never steps.
##   godot --resolution 1600x900 --path game -s res://assets/tools/blender/nb_showcase.gd -- \
##       --out=/abs/shot.png [--focus=8,8] [--dist=13] [--frame=60] [--look-off=models]
##       [--fight]   put an enemy tank in range of each tank pair and run the sim, to check
##                   turret aim, recoil and muzzle position
## Hackers stand around tile (8, 8), Suits around (24, 24).

var world: WorldView
var sim
var frames := 0
var out := "user://nb_showcase.png"
var focus := Vector2(8, 8)
var dist := 13.0
var shot_frame := 60
var fight := false

func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
		elif a.begins_with("--focus="):
			var p := a.substr(8).split(",")
			focus = Vector2(float(p[0]), float(p[1]))
		elif a.begins_with("--frame="):
			shot_frame = int(a.substr(8))
		elif a.begins_with("--dist="):
			dist = float(a.substr(7))
		elif a == "--fight":
			fight = true
	sim = Sim.new({"seed": 7, "map": "test_small", "players": [{"faction": "hackers"}, {"faction": "suits"}]})
	# DEV ONLY: private sim helpers to stage the scene (not gameplay)
	sim._spawn_building(0, "barracks", 10, 4, true)
	sim._spawn_building(0, "factory", 10, 8, true)
	sim._spawn_building(1, "barracks", 20, 24, true)
	sim._spawn_building(1, "factory", 20, 20, true)
	for i in 2:
		sim._spawn_unit(0, "tank", 5000 + i * 2400, 10600)
		sim._spawn_unit(1, "tank", 24600 + i * 2400, 29600)
		sim._spawn_unit(0, "infantry", 5200 + i * 1100, 12300)
		sim._spawn_unit(1, "infantry", 24800 + i * 1100, 22600)
	if fight:
		sim._spawn_unit(1, "tank", 9800, 13600)
		sim._spawn_unit(0, "tank", 22600, 31800)
	world = WorldView.new()
	root.add_child(world)
	world.setup(sim._map_data, ["hackers", "suits"], 0, false)
	world.cam.dist = dist
	world.cam._target_dist = dist
	world.cam.focus(focus)

func _process(_delta: float) -> bool:
	frames += 1
	if fight and frames > 20:
		sim.step()
		world.play_events(sim.events_since(sim.tick - 1))
	world.sync(sim.view(-1))
	world.alpha = 1.0
	if frames == shot_frame:
		var img := root.get_viewport().get_texture().get_image()
		img.save_png(out)
		print("saved ", out)
		return true
	return false
