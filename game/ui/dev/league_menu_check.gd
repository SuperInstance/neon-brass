extends SceneTree
## Headless check: the match setup lists the league bots after the base controllers and a
## selected league bot builds a scripted config carrying its variant name and tune.
##   godot --path game --headless -s res://ui/dev/league_menu_check.gd

func _init() -> void:
	await process_frame
	var ok := true
	var all := MatchSetup.controllers()
	print("controllers: %d (base %d)" % [all.size(), MatchSetup.CONTROLLERS.size()])
	var ms := MatchSetup.new()
	ms.spectate_preset = true
	root.add_child(ms)
	await process_frame
	var s: Dictionary = ms._slots[0]
	var ob: OptionButton = s.ctrl
	print("P1 items: %d (incl. separator)" % ob.item_count)
	for i in ob.item_count:
		print("  [%d] id=%d sep=%s %s" % [i, ob.get_item_id(i), ob.is_item_separator(i), ob.get_item_text(i)])
	# Base indices must not move (dev checks select Local LLM at 4).
	ok = ok and ob.get_item_id(4) == 4 and str(MatchSetup.controllers()[4][1].type) == "llm"
	# Pick League #1 for P1 and League #2 for P2 (AI vs AI).
	var first := MatchSetup.CONTROLLERS.size() + 1
	ob.select(first)
	ob.item_selected.emit(first)
	var ob2: OptionButton = ms._slots[1].ctrl
	ob2.select(first + 1)
	ob2.item_selected.emit(first + 1)
	await process_frame
	var cfg := ms.build_config()
	for p in 2:
		var c: Dictionary = cfg.players[p].controller
		print("P%d controller: type=%s level=%s variant=%s every=%s" % [p + 1, c.type, c.get("level"), c.get("variant"), c.get("tune", {}).get("every")])
		ok = ok and c.type == "scripted" and c.has("tune") and str(c.get("variant", "")).begins_with("z")
	print("P1 note: ", s.note.text)
	print("warn: ", ms._warn.text)
	var bot = AiFactory.create(cfg.players[0].controller, 0, "hackers")
	print("bot P.workers=%s first_wave=%s every=%s" % [bot.P.workers, bot.P.first_wave, bot.P.every])
	print("RESULT ", "OK" if ok else "FAIL")
	quit(0 if ok else 1)
