extends SceneTree
## The map editor on the real table: a 60 x 40 map, a walled room (rectangle outline), a filled
## rectangle of difficult ground, a line of wall, a 3x3 water brush, start squares, a door, resize,
## save to the library and load it back, tokens onto the start squares.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_editor.gd -- <out_dir>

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
	# props: a forest (rectangle of oaks), a crypt that blocks, tinted statues, toxic barrels
	var broken := []
	for pi in t.prop_catalog():
		var pn: Node3D = t._prop_node({"id": pi.id, "x": 0, "y": 0, "size": 1, "turn": 0.0})
		if pn == null:
			broken.append(pi.id)
		else:
			pn.free()
	ok(broken.is_empty(), "every catalog prop loads (%d; broken: %s)" % [t.prop_catalog().size(), broken])
	var ships: Array = ed.prop_matches("ship").map(func(p): return str(p.id))
	ok(ships.has("pirate/ship-pirate-large") and ships.has("poly/shipwreck") and ships.has("poly/sail_ship"), "search finds ships across themes (%d)" % ships.size())
	ok(ed.prop_matches("ocean chest").size() >= 1 and ed.prop_matches("zzzz").is_empty(), "search: words in any order, nothing for nonsense")
	ok(t.prop_catalog().size() > 140 and t.prop_themes().has("Angelic") and t.prop_themes().has("Toxic"), "prop catalog: %d props in %s" % [t.prop_catalog().size(), t.prop_themes()])
	ed.tool = "rect"
	ed.prop_size = 1
	ed._select("prop", "nature/tree_oak")
	t._paint(Vector2i(40, 2), false)
	t._paint(Vector2i(45, 5), false)
	ok(t.state.map.props.size() == 24 and t.state.map.terrain(Vector2i(42, 3)) == BattleMap.T.HIGH_COVER, "a forest: 24 oaks, each high cover (%d)" % t.state.map.props.size())
	ed.tool = "brush"
	ed.size = 1
	ed.prop_size = 3
	ed._select("prop", "grave/crypt-small")
	t._paint(Vector2i(34, 24), false)
	ok(t.state.map.terrain(Vector2i(33, 23)) == BattleMap.T.WALL and t.state.map.terrain(Vector2i(35, 25)) == BattleMap.T.WALL, "a 3x3 crypt blocks like a wall")
	ed.prop_size = 2
	ed.prop_rule = "none"
	ed.prop_tint = "angelic"
	ed._select("prop", "poly/angel_statue")
	t._paint(Vector2i(17, 13), false)
	ok(t.state.map.terrain(Vector2i(17, 13)) == BattleMap.T.FLOOR and not t.state.map.prop_at(Vector2i(17, 13)).is_empty(), "rule picked per prop: an angel statue that's looks only")
	# edit a placed prop: click it, then change size / rule / tint / turn
	ed._select("prop_edit", "")
	t._paint(Vector2i(17, 13), false)
	ok(ed.edit_cell == Vector2i(17, 13), "clicking a prop picks it for editing")
	var turn0: float = float(t.state.map.prop_at(Vector2i(17, 13)).turn)
	ed.change_edited({"turn": fposmod(turn0 + PI / 2, TAU)})
	ok(is_equal_approx(float(t.state.map.prop_at(Vector2i(17, 13)).turn), fposmod(turn0 + PI / 2, TAU)), "turn 90 degrees")
	ed.change_edited({"rule": "high"})
	ok(t.state.map.terrain(Vector2i(17, 13)) == BattleMap.T.HIGH_COVER, "rule changed: the statue is now high cover")
	ed.change_edited({"size": 3, "tint": ""})
	var ep: Dictionary = t.state.map.prop_at(Vector2i(17, 13))
	ok(int(ep.size) == 3 and str(ep.tint) == "" and t.state.map.terrain(Vector2i(16, 12)) == BattleMap.T.HIGH_COVER, "size 3, tint off")
	t.state.map.add_prop("dungeon/pot", Vector2i(19, 13), 1, "none", 0.0, "")
	ok(not ed.change_edited({"size": 5}) and int(t.state.map.prop_at(Vector2i(17, 13)).size) == 3, "a size that runs into another prop is refused and nothing changes")
	t.state.map.remove_prop(Vector2i(19, 13))
	ed.change_edited({"size": 2, "rule": "none", "tint": "angelic"})
	ok(t.state.map.terrain(Vector2i(16, 12)) == BattleMap.T.FLOOR, "back to looks only: the ground under it returns")
	ed.prop_size = 1
	ed.prop_rule = ""
	ed.prop_tint = "toxic"
	for bc in [Vector2i(12, 10), Vector2i(13, 10), Vector2i(12, 11)]:
		ed._select("prop", "poly/toxic_barrel")
		t._paint(bc, false)
	ed.prop_tint = "hellish"
	ed._select("prop", "poly/demon_a")
	t._paint(Vector2i(22, 16), false)
	ed.prop_tint = ""
	for th in [["poly/tree_lava", Vector2i(37, 28)], ["space/rock_crystalsLargeA", Vector2i(38, 24)], ["town/cart", Vector2i(31, 28)], ["dungeon/chest", Vector2i(21, 10)], ["poly/greek_temple", Vector2i(46, 14)]]:
		ed._select("prop", th[0])
		t._paint(th[1], false)
	ed.prop_size = 2
	var sx := 1
	for th in ["poly/pyramid", "poly/camel", "poly/cactus_q", "pirate/ship-pirate-medium", "poly/lighthouse", "poly/coral", "poly/shark", "poly/rowboat", "poly/cattail", "poly/mill", "poly/unicorn", "poly/chapel", "poly/gallows", "poly/spaceship_a"]:
		ed._select("prop", th)
		t._paint(Vector2i(sx, 33), false)
		sx += 2
	var before_n: int = t.state.map.props.size()
	ed._select("prop_erase", "")
	t._paint(Vector2i(34, 24), false)
	ok(t.state.map.props.size() == before_n - 1 and t.state.map.terrain(Vector2i(33, 23)) == BattleMap.T.FLOOR, "remove prop puts the ground back")
	ed.prop_size = 3
	ed._select("prop", "grave/crypt-small")
	t._paint(Vector2i(34, 24), false)
	ok(BattleMap.from_dict(JSON.parse_string(JSON.stringify(t.state.map.to_dict()))).props.size() == t.state.map.props.size(), "props survive save / load")
	ok(t.prop_nodes.size() == t.state.map.props.size(), "every prop has a model (%d / %d)" % [t.prop_nodes.size(), t.state.map.props.size()])
	t.state.set_fog(Vector2i(42, 3), true)
	t.player_view = true
	t._rebuild_fog()
	var hidden := 0
	for pn in t.prop_nodes:
		if not (pn[0] as Node3D).visible:
			hidden += 1
	ok(hidden == 1, "a prop under fog is hidden from players (%d hidden)" % hidden)
	t.player_view = false
	t.state.set_fog(Vector2i(42, 3), false)
	t._rebuild_fog()
	ed._select("prop_edit", "")
	t._paint(Vector2i(17, 13), false)
	await frames(2)
	var esc2: ScrollContainer = ed.panel.get_child(0).get_child(1)
	for hc in ed.body.get_children():
		if hc is Label and (hc as Label).text == "Props":
			esc2.scroll_vertical = int((hc as Control).position.y) - 10
	t.pitch = 0.7
	t.yaw = 0.0
	t.dist = 14.0
	t.cam_pivot.position = Vector3(17, 0, 13)
	t._update_camera()
	await shot("editor_prop_edit")
	ed.prop_size = 1
	# select / copy / paste: the walled room (with its marble floor, brick walls and props) copied
	var props_in_room := 0
	for pp in t.state.map.props:
		if Rect2i(10, 8, 15, 11).has_point(Vector2i(int(pp.x), int(pp.y))):
			props_in_room += 1
	ed._select("terrain", BattleMap.T.WALL)
	ed.tool = "select"
	t._paint(Vector2i(10, 8), false)
	t._paint(Vector2i(24, 18), true)
	ed.release(Vector2i(24, 18))
	ok(ed.area == Rect2i(10, 8, 15, 11), "select area by dragging (%s)" % ed.area)
	ed.copy_area()
	ok((ed.clipboard.props as Array).size() == props_in_room and props_in_room > 3, "copy takes the room's %d props" % props_in_room)
	var n0: int = t.state.map.props.size()
	ed.tool = "paste"
	t._paint(Vector2i(40, 22), false)
	var m2: BattleMap = t.state.map
	ok(m2.terrain(Vector2i(40, 22)) == BattleMap.T.WALL and m2.wall_at(Vector2i(40, 22)) == 1 and m2.ground_at(Vector2i(47, 27)) == 13, "paste: walls, brick look and marble floor land at the new spot")
	ok(m2.props.size() == n0 + props_in_room and m2.terrain(Vector2i(47, 27)) == m2.terrain(Vector2i(17, 13)), "paste: the props come too (%d -> %d)" % [n0, m2.props.size()])
	# move: cut the copy and put it down further left
	ed.tool = "select"
	t._paint(Vector2i(40, 22), false)
	t._paint(Vector2i(54, 32), false)
	ed.cut_area()
	ok(m2.terrain(Vector2i(40, 22)) == BattleMap.T.FLOOR and m2.ground_at(Vector2i(47, 27)) == 0 and m2.props.size() == n0 and ed.tool == "paste", "cut empties the area and switches to paste")
	t._paint(Vector2i(42, 23), false)
	ok(m2.terrain(Vector2i(42, 23)) == BattleMap.T.WALL and m2.props.size() == n0 + props_in_room, "moved: put down one square right and down")
	t.pitch = 1.2
	t.yaw = 0.0
	t.dist = 40.0
	t.cam_pivot.position = Vector3(34, 0, 22)
	t._update_camera()
	await shot("editor_copy")
	ed.tool = "select"
	t._paint(Vector2i(42, 23), false)
	t._paint(Vector2i(56, 33), false)
	ed.clear_area()
	ok(m2.terrain(Vector2i(42, 23)) == BattleMap.T.FLOOR and m2.props.size() == n0, "delete empties the area")
	# turn / flip the copy: an L of wall (3 wide, 2 tall) with a 1-square barrel at its corner
	for cc in [Vector2i(2, 36), Vector2i(3, 36), Vector2i(4, 36), Vector2i(2, 37)]:
		m2.set_terrain(cc, BattleMap.T.WALL)
	m2.add_prop("dungeon/barrel", Vector2i(4, 37), 1, "low", 0.0, "")
	ed.set_area(Vector2i(2, 36), Vector2i(4, 37))
	ed.copy_area()
	ed.transform_clipboard("turn")
	ok(int(ed.clipboard.w) == 2 and int(ed.clipboard.h) == 3, "turned: 3x2 becomes 2x3")
	ed.paste_at(Vector2i(8, 37))
	# turned clockwise: top row (2,36)(3,36)(4,36) -> right column x=9, y 34..36; (2,37) -> (8,34); barrel (4,37) -> (8,36)
	ok(m2.terrain(Vector2i(9, 37)) == BattleMap.T.WALL and m2.terrain(Vector2i(9, 39)) == BattleMap.T.WALL and m2.terrain(Vector2i(8, 37)) == BattleMap.T.WALL and str(m2.prop_at(Vector2i(8, 39)).get("id", "")) == "dungeon/barrel", "turned paste: walls and barrel in the turned spots")
	ed.transform_clipboard("flip_h")
	ed.paste_at(Vector2i(12, 37))
	ok(m2.terrain(Vector2i(12, 37)) == BattleMap.T.WALL and m2.terrain(Vector2i(13, 37)) == BattleMap.T.WALL and str(m2.prop_at(Vector2i(13, 39)).get("id", "")) == "dungeon/barrel", "flipped left-right")
	ed.transform_clipboard("flip_v")
	ed.paste_at(Vector2i(16, 37))
	ok(m2.terrain(Vector2i(16, 39)) == BattleMap.T.WALL and str(m2.prop_at(Vector2i(17, 37)).get("id", "")) == "dungeon/barrel", "flipped top-bottom")
	ed.transform_clipboard("turn")
	ed.transform_clipboard("turn")
	ed.transform_clipboard("turn")
	ed.transform_clipboard("turn")
	ok(int(ed.clipboard.w) == 2, "four turns come back round")
	# undo / redo: a brush stroke is one step; paste, delete and prop edits each one step
	ed.clear_history()
	ed.tool = "brush"
	ed.size = 1
	ed._select("terrain", BattleMap.T.WALL)
	t._paint(Vector2i(20, 37), false)
	for ux in range(21, 26):
		t._paint(Vector2i(ux, 37), true)
	ed.release(Vector2i(25, 37))
	ok(m2.terrain(Vector2i(23, 37)) == BattleMap.T.WALL and ed.undo_stack.size() == 1, "a 6-square brush stroke is one undo step (%d)" % ed.undo_stack.size())
	ed.undo()
	m2 = t.state.map
	ok(m2.terrain(Vector2i(20, 37)) == BattleMap.T.FLOOR and m2.terrain(Vector2i(25, 37)) == BattleMap.T.FLOOR, "undo takes the whole stroke back")
	ed.redo()
	m2 = t.state.map
	ok(m2.terrain(Vector2i(23, 37)) == BattleMap.T.WALL, "redo puts it back")
	var np0: int = m2.props.size()
	ed.paste_at(Vector2i(27, 37))
	ok(t.state.map.props.size() == np0 + 1, "paste (one more barrel)")
	ed.undo()
	ok(t.state.map.props.size() == np0 and t.state.map.prop_at(Vector2i(27, 37)).is_empty(), "undo the paste")
	ed._select("fog", "hide")
	t._paint(Vector2i(30, 37), false)
	ed.release(Vector2i(30, 37))
	ok(t.state.fogged(Vector2i(30, 37)), "fog painted")
	ed.undo()
	ok(not t.state.fogged(Vector2i(30, 37)), "undo fog too")
	var ctrlz := InputEventKey.new()
	ctrlz.keycode = KEY_Z
	ctrlz.ctrl_pressed = true
	ctrlz.pressed = true
	var depth: int = ed.undo_stack.size()
	t._unhandled_input(ctrlz)
	ok(ed.undo_stack.size() == depth - 1, "Ctrl+Z undoes")
	m2 = t.state.map
	ed._select("terrain", BattleMap.T.WALL)
	ed.tool = "paste"
	ed.refresh()
	await frames(2)
	(ed.panel.get_child(0).get_child(1) as ScrollContainer).scroll_vertical = 0
	t.pitch = 1.3
	t.yaw = 0.0
	t.dist = 16.0
	t.cam_pivot.position = Vector3(11, 0, 36)
	t._update_camera()
	await shot("editor_paste_panel")
	ed.area = Rect2i()
	ed.tool = "brush"
	ed.refresh()
	t.pitch = 1.55
	t.yaw = 0.0
	t.dist = 55.0
	t.cam_pivot.position = Vector3(30, 0, 20)
	t._update_camera()
	await shot("editor_top")
	ed.prop_theme = "Hellish"
	ed.prop_search = "skull"
	ed._select("prop", "poly/demon_a")
	await frames(2)
	var esc: ScrollContainer = ed.panel.get_child(0).get_child(1)
	for hc in ed.body.get_children():
		if hc is Label and (hc as Label).text == "Props":
			esc.scroll_vertical = int((hc as Control).position.y) - 10
	await shot("editor_props_panel")
	ed.prop_search = ""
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
	t.pitch = 0.6
	t.yaw = -0.3
	t.dist = 22.0
	t.cam_pivot.position = Vector3(36, 0, 20)
	t._update_camera()
	await shot("editor_props")
	t.pitch = 0.55
	t.yaw = 0.2
	t.dist = 10.0
	t.cam_pivot.position = Vector3(17, 0, 13)
	t._update_camera()
	await shot("editor_props_close")
	t.pitch = 0.55
	t.yaw = 0.0
	t.dist = 20.0
	t.cam_pivot.position = Vector3(15, 0, 31)
	t._update_camera()
	await shot("editor_props_new")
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
