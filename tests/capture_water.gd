extends SceneTree
## Water, depth and flight (2026-12-03): a lake with shallow edges and a 30 ft deep middle, a human
## diving with the Up/Down row on the panel, a flyer climbing over the water, and the 3D distance.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_water.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_water"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(6)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func height_row(t: Node3D) -> Array:
	for sb in t.info_box.find_children("*", "SpinBox", true, false):
		if str((sb as SpinBox).tooltip_text).begins_with("+ = up"):
			for b in sb.get_parent().get_children():
				if b is Button:
					return [sb, b]
	return []


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var m: BattleMap = t.state.map
	for x in range(5, 12):
		for y in range(2, 9):
			var edge := x == 5 or x == 11 or y == 2 or y == 8
			m.set_terrain(Vector2i(x, y), BattleMap.T.SHALLOW if edge else BattleMap.T.WATER)
	for x in range(7, 10):
		for y in range(4, 7):
			m.set_depth(Vector2i(x, y), 30)
	t._rebuild_map()
	var v: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/vesper.json"))
	var bird: Dictionary = t.add_monster("acolyte")
	bird.side = "party"
	bird.name = "Kite"
	bird.flying = true
	v.cell = [8, 5]
	bird.cell = [3, 5]
	t._rebuild_tokens()
	var c: Combat = t.cmb()
	ok(c.in_deep_water(v), "Vesper is in deep water")
	ok(c.max_depth(v) == 25, "30 ft deep: he can dive 25 ft (got %d)" % c.max_depth(v))
	t._select(int(v.id))
	await frames(3)
	var hr := height_row(t)
	ok(hr.size() == 2, "the panel has the Up/Down row in deep water")
	await shot("1_lake_swimmer")
	if hr.size() == 2:
		(hr[0] as SpinBox).value = -20
		await frames(2)
		ok(str((hr[1] as Button).text).begins_with("Down"), "the button reads Down")
		(hr[1] as Button).pressed.emit()
		await frames(3)
	ok(int(v.get("depth", 0)) == 20, "dived to 20 ft under (got %d)" % int(v.get("depth", 0)))
	await shot("2_dived")
	t._select(int(bird.id))
	await frames(3)
	hr = height_row(t)
	ok(hr.size() == 2, "a flyer has the Up/Down row too")
	if hr.size() == 2:
		(hr[0] as SpinBox).value = 30
		await frames(2)
		(hr[1] as Button).pressed.emit()
		await frames(3)
	ok(int(bird.get("elev", 0)) == 30, "Kite flew to 30 ft up")
	bird.cell = [8, 4]
	t._rebuild_tokens()
	await frames(3)
	ok(c.distance_ft(bird, v) == 50, "30 ft up vs 20 ft under, next to each other: 50 ft (got %d)" % c.distance_ft(bird, v))
	t._select(int(bird.id))
	await shot("3_flyer_over_diver")
	print("water capture: %d failed" % fails)
	quit()
