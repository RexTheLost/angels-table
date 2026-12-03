extends SceneTree
## Random maps: every kind builds, has props, mostly connects, and the same seed gives the same map;
## the editor's Build / Reroll / Keep / Cancel flow. A top-down shot of each kind.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_mapgen.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_mapgen"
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
	print("shot ", name)


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


## Share of open squares in the biggest connected open region.
func connected_share(m: BattleMap) -> float:
	var seen := {}
	var best := 0
	var total := 0
	for y in m.height:
		for x in m.width:
			var c := Vector2i(x, y)
			if m.terrain(c) in BattleMap.BLOCKING or m.terrain(c) == BattleMap.T.WATER:
				continue
			total += 1
			if seen.has(c):
				continue
			var n := 0
			var stack := [c]
			seen[c] = true
			while not stack.is_empty():
				var cur: Vector2i = stack.pop_back()
				n += 1
				for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
					var nx: Vector2i = cur + d
					if m.in_bounds(nx) and not seen.has(nx):
						var tv := m.terrain(nx)
						if tv == BattleMap.T.DOOR or tv == BattleMap.T.DOOR_OPEN or not (tv in BattleMap.BLOCKING or tv == BattleMap.T.WATER):
							seen[nx] = true
							stack.append(nx)
			best = maxi(best, n)
	return float(best) / maxf(total, 1)


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var cat: Array = t.prop_catalog()
	for kind in MapGen.KINDS:
		var t0 := Time.get_ticks_msec()
		var m := MapGen.build(kind, 40, 30, 0.5, 7, cat)
		var ms := Time.get_ticks_msec() - t0
		var open := 0
		for y in m.height:
			for x in m.width:
				if not (m.terrain(Vector2i(x, y)) in BattleMap.BLOCKING):
					open += 1
		var share := connected_share(m)
		ok(m.props.size() >= 5 and open > 300 and share > 0.6 and ms < 3000, "%s: %d props, %d open squares, %.0f%% connected, %d ms" % [kind, m.props.size(), open, share * 100, ms])
		var again := MapGen.build(kind, 40, 30, 0.5, 7, cat)
		ok(JSON.stringify(again.to_dict()) == JSON.stringify(m.to_dict()), "%s: the same seed builds the same map" % kind)
		t.state.map = m
		t._rebuild_map()
		t.pitch = 1.5
		t.yaw = 0.0
		t.dist = 34.0
		t.cam_pivot.position = Vector3(20, 0, 15)
		t._update_camera()
		await shot("kind_" + kind)
	var sparse := MapGen.build("forest", 40, 30, 0.0, 3, cat)
	var crowded := MapGen.build("forest", 40, 30, 1.0, 3, cat)
	ok(crowded.props.size() > sparse.props.size() * 2, "density: crowded forest has many more props (%d vs %d)" % [crowded.props.size(), sparse.props.size()])
	var big := MapGen.build("dungeon", 100, 100, 0.5, 11, cat)
	ok(big.width == 100 and big.props.size() > 20, "a 100 x 100 dungeon (%d props)" % big.props.size())
	# the editor flow
	t.state.map = BattleMap.new(20, 14)
	t._rebuild_map()
	var pc: Dictionary = t.add_monster("acolyte", "party")
	t.paint_btn.button_pressed = true
	await frames(2)
	var ed: MapEditor = t.editor
	ed.clear_history()
	ed.gen_kind = "village"
	ed.gen_size = Vector2i(36, 26)
	ed.generate(42)
	ok(t.state.map.width == 36 and t.state.map.props.size() > 5 and not ed._gen_before.is_empty(), "Build random map: a 36 x 26 village")
	var first := JSON.stringify(t.state.map.to_dict())
	ed.generate(43)
	ok(JSON.stringify(t.state.map.to_dict()) != first, "Reroll gives a different map")
	var cell := TableState.cell_of(t.state.token(int(pc.id)))
	ok(t.state.map.in_bounds(cell) and t.state.map.fits(cell, 1), "the token is moved to a free square on the new map")
	ed.cancel_generated()
	ok(t.state.map.width == 20 and ed._gen_before.is_empty(), "Cancel puts the old map back")
	ed.generate(44)
	ed.keep_generated()
	ok(t.state.map.width == 36 and ed.undo_stack.size() == 1, "Keep: the new map stays, one undo step")
	ed.undo()
	ok(t.state.map.width == 20, "undo after Keep brings the old map back")
	ed.redo()
	await frames(2)
	for hc in ed.body.get_children():
		if hc is Label and (hc as Label).text == "Random map":
			(ed.panel.get_child(0).get_child(1) as ScrollContainer).scroll_vertical = int((hc as Control).position.y) - 10
	ed.generate(45)
	await frames(2)
	for hc in ed.body.get_children():
		if hc is Label and (hc as Label).text == "Random map":
			(ed.panel.get_child(0).get_child(1) as ScrollContainer).scroll_vertical = int((hc as Control).position.y) - 10
	t.pitch = 1.1
	t.yaw = 0.0
	t.dist = 30.0
	t.cam_pivot.position = Vector3(18, 0, 14)
	t._update_camera()
	await shot("editor_random")
	ed.cancel_generated()
	print("mapgen capture: %d failed" % fails)
	quit()
