extends Node
# Entry point. UI lane owns this file; HARNESS lane provides runner/ entry points.
func _ready() -> void:
	print("Neon Brass skeleton")
	if "--headless" in OS.get_cmdline_args() or true:
		get_tree().quit()
