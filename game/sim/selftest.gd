extends SceneTree
# Placeholder; replaced by the full self-test below once systems land.
const SimScript := preload("res://sim/sim.gd")

func _init() -> void:
	var s = SimScript.new({"seed": 1, "map": "res://data/maps/district_one.json"})
	var o: Dictionary = s.observe(0)
	print(JSON.stringify(o).length(), " ", o["own"]["units"].size())
	for i in 200:
		s.step()
	print("tick ", s.tick, " hash ", s.state_hash())
	quit(0)
