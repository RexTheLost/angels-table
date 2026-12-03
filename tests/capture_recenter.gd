extends SceneTree
## The table camera stays where the player put it: no sliding back after a turn-strip focus (no
## controller in use), and redrawing the map (a door opening) doesn't recentre it.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_recenter.gd

var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.cell = [3, 3]
	t._rebuild_tokens()
	t.pad_active = false
	t._focus_token(int(pc.id))          # e.g. a click on the turn strip, or the start of a turn
	await frames(2)
	var away := Vector3(18, 0, 12)
	t.cam_pivot.position = away          # the player pans somewhere else
	await frames(30)
	ok(t.cam_pivot.position.distance_to(away) < 0.01, "no sliding back to the focused token (%s)" % str(t.cam_pivot.position))
	t._rebuild_map()                     # a door opens, ground is painted...
	await frames(2)
	ok(t.cam_pivot.position.distance_to(away) < 0.01, "a map redraw keeps the view (%s)" % str(t.cam_pivot.position))
	t.pad_active = true                  # with a controller the camera follows its cursor
	await frames(30)
	ok(t.cam_pivot.position.distance_to(away) > 1.0, "controller in use: the camera follows the cursor")
	t.pad_active = false
	var m2 := BattleMap.new(30, 20)      # another map: centred on it
	t.state.map = m2
	t._rebuild_map()
	await frames(2)
	ok(t.cam_pivot.position.distance_to(Vector3(15, 0, 10)) < 0.01, "a new map is centred")
	print("recenter capture: %d failed" % fails)
	quit()
