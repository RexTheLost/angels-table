extends SceneTree
## The map editor on the real table: a 60 x 40 map, a walled room (rectangle outline), a filled
## rectangle of difficult ground, a line of wall, a 3x3 water brush, start squares, a door, resize,
## save to the library and load it back, tokens onto the start squares.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/angels-table --script res://tests/capture_editor.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_editor"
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


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.erase("character")
	var foe: Dictionary = t.add_monster("acolyte")
	# a big blank map
	t.state.map = BattleMap.new(60, 40)
	t.state.map.name = "Editor Test Keep"
	t._rebuild_map()
	t._rebuild_tokens()
	ok(t.state.map.width == 60, "a 60 x 40 map")
	var big := BattleMap.new(100, 100)
	var t0 := Time.get_ticks_msec()
	var r := big.reachable(Vector2i(50, 50), 400)
	ok(Time.get_ticks_msec() - t0 < 1500 and r.size() > 5000, "pathfinding on 100 x 100 is quick (%d ms, %d squares)" % [Time.get_ticks_msec() - t0, r.size()])
	t.paint_btn.button_pressed = true
	await frames(2)
	var ed: MapEditor = t.editor
	ok(ed.is_open(), "Paint opens the map editor")
	# a walled room
	ed.tool = "box"
	ed._select("terrain", BattleMap.T.WALL)
	t._paint(Vector2i(10, 8), false)
	t._paint(Vector2i(24, 18), true)
	ed.release(Vector2i(24, 18))
	ok(t.state.map.terrain(Vector2i(10, 8)) == BattleMap.T.WALL and t.state.map.terrain(Vector2i(24, 13)) == BattleMap.T.WALL and t.state.map.terrain(Vector2i(17, 13)) == BattleMap.T.FLOOR, "rectangle outline: a walled room, empty inside")
	ed._select("terrain", BattleMap.T.DOOR)
	ed.tool = "brush"
	ed.size = 1
	t._paint(Vector2i(17, 18), false)
	ok(t.state.map.terrain(Vector2i(17, 18)) == BattleMap.T.DOOR, "a door in the wall")
	# filled rectangle of difficult ground, by two clicks (no drag)
	ed.tool = "rect"
	ed._select("terrain", BattleMap.T.DIFFICULT)
	t._paint(Vector2i(30, 5), false)
	t._paint(Vector2i(36, 10), false)
	ok(t.state.map.terrain(Vector2i(33, 7)) == BattleMap.T.DIFFICULT, "filled rectangle by two clicks")
	# a line of wall
	ed.tool = "line"
	ed._select("terrain", BattleMap.T.WALL)
	t._paint(Vector2i(40, 20), false)
	t._paint(Vector2i(55, 30), true)
	ed.release(Vector2i(55, 30))
	ok(t.state.map.terrain(Vector2i(40, 20)) == BattleMap.T.WALL and t.state.map.terrain(Vector2i(55, 30)) == BattleMap.T.WALL, "a diagonal line of wall")
	# 3x3 water brush
	ed.tool = "brush"
	ed.size = 3
	ed._select("terrain", BattleMap.T.WATER)
	t._paint(Vector2i(5, 30), false)
	ok(t.state.map.terrain(Vector2i(4, 29)) == BattleMap.T.WATER and t.state.map.terrain(Vector2i(6, 31)) == BattleMap.T.WATER, "3x3 brush")
	# start squares
	ed.size = 1
	ed._select("start", "party")
	t._paint(Vector2i(15, 12), false)
	ed._select("start", "enemy")
	t._paint(Vector2i(45, 10), false)
	ok((t.state.map.starts.party as Array).size() == 1 and (t.state.map.starts.enemy as Array).size() == 1, "party and enemy start squares")
	# ground textures: a grass field, a cobbled street, a marble floor in the room, lava
	ed.tool = "rect"
	for g in [[1, Vector2i(0, 20), Vector2i(30, 39)], [8, Vector2i(26, 0), Vector2i(29, 39)], [13, Vector2i(11, 9), Vector2i(23, 17)], [15, Vector2i(48, 32), Vector2i(58, 38)], [14, Vector2i(30, 12), Vector2i(45, 18)]]:
		ed._select("ground", g[0])
		t._paint(g[1], false)
		t._paint(g[2], false)
	ok(t.state.map.ground_at(Vector2i(17, 13)) == 13, "a marble floor in the room")
	# wall looks: brick over the room's walls, then a new stone-block wall, and cliff pillars
	ed.tool = "rect"
	ed._select("wall", 1)
	t._paint(Vector2i(10, 8), false)
	t._paint(Vector2i(24, 18), false)
	ok(t.state.map.wall_at(Vector2i(10, 8)) == 1 and t.state.map.wall_at(Vector2i(24, 13)) == 1, "brick wall look painted over the room")
	ed._select("wall", 3)
	ed.tool = "line"
	ed._select("terrain", BattleMap.T.WALL)
	t._paint(Vector2i(2, 2), false)
	t._paint(Vector2i(2, 15), false)
	ok(t.state.map.terrain(Vector2i(2, 8)) == BattleMap.T.WALL and t.state.map.wall_at(Vector2i(2, 8)) == 3, "new walls get the chosen look (stone blocks)")
	ed._select("wall", 4)
	ed.tool = "brush"
	ed.size = 1
	ed._select("terrain", BattleMap.T.HIGH_COVER)
	for pc2 in [Vector2i(14, 11), Vector2i(20, 11), Vector2i(14, 15), Vector2i(20, 15)]:
		t._paint(pc2, false)
	ed._select("wall", 7)
	ed.tool = "line"
	ed._select("terrain", BattleMap.T.WALL)
	t._paint(Vector2i(4, 2), false)
	t._paint(Vector2i(4, 15), false)
	ok(t.state.map.wall_at(Vector2i(4, 5)) == 7, "walls can wear a ground texture too (grass hedge)")
	ok(BattleMap.from_dict(t.state.map.to_dict()).wall_at(Vector2i(2, 8)) == 3, "wall looks survive save / load")
	ed.refresh()
	t.pitch = 1.55
	t.yaw = 0.0
	t.dist = 55.0
	t.cam_pivot.position = Vector3(30, 0, 20)
	t._update_camera()
	await shot("editor_top")
	t.paint_btn.button_pressed = false
	t.pitch = 0.9
	t.yaw = -0.6
	t.dist = 18.0
	t.cam_pivot.position = Vector3(22, 0, 18)
	t._update_camera()
	await shot("editor_close")
	t.pitch = 0.5
	t.yaw = 0.5
	t.dist = 12.0
	t.cam_pivot.position = Vector3(12, 0, 14)
	t._update_camera()
	await shot("editor_walls")
	t.paint_btn.button_pressed = true
	# resize: 10 more on the left, 5 cut at the bottom
	t.resize_map(10, 0, 0, -5)
	ok(t.state.map.width == 70 and t.state.map.height == 35 and t.state.map.terrain(Vector2i(20, 8)) == BattleMap.T.WALL, "resize keeps the painting in place")
	# library
	var path := ed.save_map("Editor Test Keep")
	ok(FileAccess.file_exists(path), "saved to the map library")
	t.state.map = BattleMap.new(20, 14)
	t._rebuild_map()
	ed.load_map(path)
	ok(t.state.map.width == 70 and t.state.map.terrain(Vector2i(27, 18)) == BattleMap.T.DOOR, "loaded back from the library")
	ed.place_on_starts()
	ok(TableState.cell_of(pc) == Vector2i(25, 12) and TableState.cell_of(foe) == Vector2i(55, 10), "tokens onto the start squares")
	await shot("editor_loaded")
	DirAccess.remove_absolute(path)
	t.paint_btn.button_pressed = false
	print("editor capture: %d failed" % fails)
	quit()
