extends SceneTree
## Quest VR in --vrsim: the 0.21 map look on the tabletop and at life size - ground textures, wall
## looks, props from several themes (tinted too), the movement line, and the map editor panel.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_vr_props.gd -- --vrsim <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_vr_props"
var fails := 0
var rig: VrRig


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 8.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func shot(name: String) -> void:
	await frames(4)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])
	print("shot ", name)


## Head view plus two outside views (behind-high overview, side).
func shots3(name: String) -> void:
	await shot(name + "_head")
	var head: Camera3D = rig.head
	for v in [["over", Vector3(0, 2.4, 1.6), Vector3(0, 0.8, -0.7)], ["side", Vector3(1.6, 1.3, -0.4), Vector3(0, 0.85, -0.6)]]:
		var c := Camera3D.new()
		c.fov = 60
		root.add_child(c)
		c.global_position = v[1]
		c.look_at(v[2])
		c.current = true
		await shot("%s_%s" % [name, v[0]])
		c.queue_free()
	head.current = true
	await frames(2)


func find_button(n: Node, text: String) -> Button:
	for b in n.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return a != "--vrsim")
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 1000)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	session.settings.erase("vr")
	await frames(3)
	rig = session.vr
	ok(rig != null and rig.sim, "--vrsim starts the VR rig")
	if rig == null:
		quit(1)
		return
	rig.relayout()
	session.go("res://ui/table/table.tscn")
	ok(await until(func(): return rig.table != null), "table open in VR")
	var t: Node3D = rig.table
	await frames(6)
	# a small courtyard: cobbles, a brick-walled room with a marble floor, grass with trees, props
	var m := BattleMap.new(22, 16)
	m.name = "VR Courtyard"
	for y in m.height:
		for x in m.width:
			m.set_ground(Vector2i(x, y), 8)      # cobbles
	for y in range(3, 11):
		for x in range(3, 12):
			var edge := x == 3 or x == 11 or y == 3 or y == 10
			if edge:
				m.set_terrain(Vector2i(x, y), BattleMap.T.WALL)
				m.set_wall(Vector2i(x, y), 1)
			else:
				m.set_ground(Vector2i(x, y), 13)
	m.set_terrain(Vector2i(7, 10), BattleMap.T.DOOR)
	for y in range(0, 16):
		for x in range(14, 22):
			m.set_ground(Vector2i(x, y), 1)
	m.add_prop("nature/tree_oak", Vector2i(16, 3), 2, "high", 0.4)
	m.add_prop("nature/tree_pineTallA", Vector2i(19, 6), 2, "high", 1.2)
	m.add_prop("nature/plant_bushLarge", Vector2i(15, 9), 1, "difficult", 2.0)
	m.add_prop("poly/angel_statue", Vector2i(7, 6), 2, "high", 0.0, "angelic")
	m.add_prop("poly/toxic_barrel", Vector2i(5, 5), 1, "low", 0.3, "toxic")
	m.add_prop("dungeon/chest", Vector2i(9, 8), 1, "low", 3.0)
	m.add_prop("town/cart", Vector2i(13, 13), 2, "high", 0.8)
	m.add_prop("pirate/cannon", Vector2i(18, 12), 1, "low", 2.5)
	m.add_prop("poly/demon_a", Vector2i(1, 13), 1, "high", 0.5, "hellish")
	t.state.map = m
	t._rebuild_map()
	var a: Dictionary = t.add_monster("acolyte", "party")
	a.cell = [7, 12]
	t.add_monster("drake")
	t._rebuild_tokens()
	await frames(6)
	ok(t.prop_nodes.size() == 9 and t.props_root.get_parent() == t.map_root, "9 props on the VR table, inside the map (they scale with it)")
	await shots3("1_table")
	# the movement line from the token in VR
	t.selected = int(a.id)
	t._recompute_reach()
	t.hover_cell = Vector2i(12, 13)
	t._show_hover()
	await frames(3)
	ok(t.path_line != null and t.path_line.visible and t.path_line.multimesh.instance_count > 0, "movement line shows in VR")
	await shots3("2_moveline")
	# life size: stand in the courtyard
	rig.life_size()
	await frames(10)
	ok(rig.map_scale > 0.5, "life size (scale %.2f)" % rig.map_scale)
	await shot("3_life_head")
	# the map editor panel in VR
	t.paint_btn.button_pressed = true
	await frames(6)
	ok(t.editor.is_open(), "map editor opens in VR")
	var vis := false
	for k in rig.panels:
		var p: VrPanel = rig.panels[k]
		if p.visible and p.crop.intersects(t.editor.panel.get_global_rect()):
			vis = true
	ok(vis, "the editor shows on a VR panel")
	await shot("4_editor_head")
	print("vr props capture: %d failed" % fails)
	quit()
