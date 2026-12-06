extends RefCounted

const Prompt = preload("res://ai/prompt.gd")
const Fixtures = preload("res://ai/dev/fixtures.gd")


func run(t) -> bool:
	var sys := Prompt.system_prompt("suits", true)
	t.check(sys.contains(Prompt.THINK_TIME_RULE), "system prompt states think-time rule verbatim")
	t.check(sys.contains("CORPORATE SUITS"), "faction blurb")
	t.check(not sys.contains("<tool_call>"), "no text protocol when native tools")
	var sys2 := Prompt.system_prompt("hackers", false)
	t.check(sys2.contains("<tool_call>") and sys2.contains("attack_move("), "text protocol + tool list for non-native models")

	var obs: Dictionary = Fixtures.load_fixture("mid_game")
	var notes := Prompt.Notes.new()
	for i in 5:
		notes.push(i * 100, "note %d" % i)
	t.eq(notes.get_all().size(), 3, "keeps last 3 notes")
	t.check(notes.get_all()[0].contains("note 2"), "oldest kept is #2")
	var msg := Prompt.user_message(obs, {"tick": 3000, "last_cost": {"ms": 690, "ticks": 14}}, notes.get_all())
	t.check(msg.contains("690 ms = 14 ticks"), "last decision cost stated")
	t.check(msg.contains("note 4"), "notes included")
	var j := msg.substr(msg.find("{"), msg.rfind("}") - msg.find("{") + 1)
	t.check(JSON.parse_string(j) != null, "observation JSON embedded intact")
	# Size budget: spec asks for < ~3k tokens typical.
	t.check(msg.length() / 4 < 3000, "user message under ~3k tokens (%d chars)" % msg.length())
	var s := Prompt.summarize("Long reasoning " .repeat(40), [{"tool": "train"}, {"tool": "gather"}])
	t.check(s.begins_with("did: train,gather") and s.length() <= 200, "summary format")
	return true
