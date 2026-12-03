extends SceneTree
## The phone as GM: host a table over the live relay in the phone layout, top bar fits the screen,
## GM tools fill the space left of the side panel, every tab draws, and a finger paints the map.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_phone_host.gd -- --phone <out_dir> [relay]

var out_dir := "D:/AI/scratch/tmp/at_phone_host"
var relay := "https://angels-table-relay.pinball-leaderboard.workers.dev"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func shot(name: String) -> void:
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func w(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


func tap_layout(p: Vector2) -> void:
	for pressed in [true, false]:
		var e := InputEventScreenTouch.new()
		e.position = w(p)
		e.pressed = pressed
		Input.parse_input_event(e)
		await frames(3)


func cell_px(t: Node3D, c: Vector2i) -> Vector2:
	return w(t.cam.unproject_position(t.map_root.global_transform * Vector3(c.x + 0.5, 0, c.y + 0.5)))


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return a != "--phone")
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		relay = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(2340, 1080)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	session.relay_override = relay
	session.mode = "host"
	session.code = ""
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	ok(await until(func(): return t.net != null and t.net.link.open, 20.0), "phone hosts a room (%s)" % (t.net.link.code if t.net else "-"))
	await frames(10)
	await shot("1_host_table")
	# top bar: everything on screen
	var layout_w: float = root.get_visible_rect().size.x
	var bar: Control = (t.ui.get_child(0).find_child("TopStrip", true, false) as Control).get_child(0)
	var off := []
	for c in bar.get_children():
		if c is Control and (c as Control).visible and (c as Control).get_global_rect().end.x > layout_w + 1:
			off.append(c.text if "text" in c else c.name)
	ok(off.is_empty(), "top bar fits the phone (%.0f wide; off screen: %s)" % [bar.get_combined_minimum_size().x, off])
	# the folded Menu: a tap opens it, a tap on "Top view" turns the camera
	var more: MenuButton = t.ui.get_child(0).find_child("MenuButton", true, false)
	ok(more != null and more.get_popup().item_count == 10, "the toolbar's Menu (10 items on a phone, with Map image, Move display and Hide panels)")
	await tap_layout(more.get_global_rect().get_center())
	await frames(4)
	var pm := more.get_popup()
	ok(pm.visible, "a tap opens the Menu")
	var idx := -1
	for i in pm.item_count:
		if pm.get_item_text(i) == "Top view":
			idx = i
	var row_h := float(pm.size.y) / pm.item_count
	await tap_layout(Vector2(pm.position) + Vector2(pm.size.x * 0.4, row_h * (idx + 0.5)))
	await frames(4)
	ok(not pm.visible and absf(t.pitch - 1.55) < 0.01, "tapping Top view in the Menu works")
	t.pitch = 0.95
	t._update_camera()
	# GM tools
	t.gm.toggle()
	await frames(4)
	var pr: Rect2 = t.gm.panel.get_global_rect()
	ok(pr.size.x > 600 and pr.size.y > 450, "GM tools fill the phone (%s)" % pr.size)
	for tab in GmTools.TABS:
		t.gm.tab = tab
		t.gm.refresh()
		await frames(4)
		var wide: float = t.gm.body.get_combined_minimum_size().x
		ok(wide <= pr.size.x, "GM tab %s fits (%.0f / %.0f)" % [tab, wide, pr.size.x])
		await shot("2_gm_%s" % tab.to_lower().replace(" ", "_"))
	t.gm.toggle()
	await frames(3)
	# a finger paints walls
	t.set_paint_brush(BattleMap.NAMES.find("Wall") if BattleMap.NAMES.has("Wall") else 1)
	var brush: int = t.paint_terrain
	var a := Vector2i(11, 3)
	var b := Vector2i(15, 3)
	var e := InputEventScreenTouch.new()
	e.position = cell_px(t, a)
	e.pressed = true
	Input.parse_input_event(e)
	await frames(2)
	for i in 9:
		var d := InputEventScreenDrag.new()
		d.position = cell_px(t, a).lerp(cell_px(t, b), (i + 1) / 9.0)
		d.relative = (cell_px(t, b) - cell_px(t, a)) / 9.0
		Input.parse_input_event(d)
		await frames(1)
	e = e.duplicate()
	e.pressed = false
	e.position = cell_px(t, b)
	Input.parse_input_event(e)
	await frames(3)
	var painted := 0
	for x in range(11, 16):
		if t.state.map.terrain(Vector2i(x, 3)) == brush:
			painted += 1
	ok(painted == 5, "a finger drag paints a line (%d / 5 squares)" % painted)
	await shot("3_painted")
	t.paint_btn.button_pressed = false
	print("phone host capture: %d failed" % fails)
	quit(1 if fails else 0)
