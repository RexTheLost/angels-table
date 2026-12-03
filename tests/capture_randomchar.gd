extends SceneTree
## Creator: "Random character" builds a complete character for each role, and an established
## character (earned EXP / IP / Clim) gets more classes and spends the extra Clim on gear.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_randomchar.gd

var fails := 0
const OUT := "D:/AI/scratch/tmp/at_randomchar"


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1400, 900)
	DirAccess.make_dir_recursive_absolute(OUT)
	_run.call_deferred()


func _run() -> void:
	var cr: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(cr)
	await frames(4)
	ok(cr.find_child("RandomChar", true, false) != null, "Random character button")
	ok(cr.find_child("Established", true, false) != null, "Established character row on the Race step")
	for role in AutoBuilder.ROLES:
		cr.make_random(role, "", 42)
		await frames(1)
		ok(cr.b.is_complete(), "%s: %s is complete (%s)" % [role, cr.b.name, str(cr.b.all_errors().values().filter(func(e): return not e.is_empty()))])
	var new_classes: int = cr.b.classes.size()
	cr.b.awards = {"exp": 2000, "ip": 2, "clim": 5000, "items": {}}
	cr.make_random("fighter", "human", 7)
	await frames(2)
	ok(cr.b.is_complete(), "established fighter is complete")
	ok(cr.b.classes.size() >= 3, "established: more classes (%d)" % cr.b.classes.size())
	ok(cr.b.clim_budget() == 8000, "earned Clim counts for gear (budget %d)" % cr.b.clim_budget())
	ok(cr.b.build().clim == cr.b.clim_left(), "leftover Clim goes on the sheet once")
	ok("Earned EXP left" in cr.budget_label.text, "the budget bar shows the earned EXP")
	root.get_texture().get_image().save_png(OUT + "/review.png")
	cr._show_step(0)
	await frames(3)
	root.get_texture().get_image().save_png(OUT + "/race.png")
	print("randomchar capture: %d failed" % fails)
	quit()
