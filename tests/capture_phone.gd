extends SceneTree
## The Android player app, tried on the PC: phone layout (1067x600 base on a 2340x1080 screen),
## the player menus, and finger touches on the table while joined to a GM over the live relay.
## Run on the hidden desktop (note --phone):
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/angels-table --script res://tests/capture_phone.gd -- --phone <out_dir> [relay]

var out_dir := "D:/AI/scratch/tmp/at_phone"
var relay := "https://angels-table-relay.pinball-leaderboard.workers.dev"
var fails := 0
var host: Node3D
var client: Node3D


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


## A finger: press / move / release at a screen position (window pixels).
func touch(i: int, pos: Vector2, pressed: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = pos
	e.pressed = pressed
	Input.parse_input_event(e)
	await frames(2)


func drag(i: int, pos: Vector2, rel: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = i
	e.position = pos
	e.relative = rel
	Input.parse_input_event(e)
	await frames(1)


func tap(pos: Vector2) -> void:
	await touch(0, pos, true)
	await touch(0, pos, false)


## Layout coordinates of the centre of a map cell, for the table `t`.
func cell_px(t: Node3D, c: Vector2i) -> Vector2:
	var world: Vector3 = t.map_root.global_transform * Vector3(c.x + 0.5, 0, c.y + 0.5)
	# unproject gives layout coordinates (the 1067x600 phone base); fingers arrive in window pixels
	return w(t.cam.unproject_position(world))


## Layout coordinates -> window pixels.
func w(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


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
	# menus
	var menu: Control = load("res://ui/menu/menu.tscn").instantiate()
	root.add_child(menu)
	await frames(4)
	var labels := []
	for b in menu.find_children("*", "Button", true, false):
		labels.append(b.text)
	ok(labels.has("Join a game") and not labels.has("Open the table"), "player menu: create + join, no offline table (%s)" % ", ".join(labels))
	await shot("1_menu")
	menu.queue_free()
	var lobby: Control = load("res://ui/lobby/lobby.tscn").instantiate()
	root.add_child(lobby)
	await frames(4)
	var hosting := lobby.find_children("*", "Button", true, false).any(func(b): return "Host" in b.text)
	ok(not hosting, "lobby: no hosting on the phone")
	await shot("2_lobby")
	lobby.queue_free()
	var cr: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(cr)
	await frames(4)
	await shot("3_creator")
	cr._show_step(1)
	await frames(4)
	await shot("3b_creator_stats")
	cr.queue_free()
	await frames(2)

	# a GM table on this PC, and the phone joins it
	session.mode = "host"
	session.code = ""
	host = load("res://ui/table/table.tscn").instantiate()
	root.add_child(host)
	ok(await until(func(): return host.net.link.open, 20.0), "GM table open")
	host.visible = false
	host.ui.visible = false
	host.set_process_unhandled_input(false)   # one PC plays both: only the phone gets the fingers
	host.set_process_input(false)
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var file := ProjectSettings.globalize_path("res://saves/phone-test.json")
	DirAccess.copy_absolute(src, file)
	session.mode = "join"
	session.code = host.net.link.code
	session.sheet_path = file
	client = load("res://ui/table/table.tscn").instantiate()
	root.add_child(client)
	client.cam.make_current()
	ok(await until(func(): return not client.my_tokens.is_empty(), 20.0), "phone joined with its character")
	var pid: int = client.my_tokens[0]
	await frames(5)
	await shot("4_phone_table")

	# tap my token: selected
	client._select(-1)
	var my_cell := TableState.cell_of(client.state.token(pid))
	print("tap at ", cell_px(client, my_cell), " cell ", my_cell, " -> ", client._mouse_cell(cell_px(client, my_cell)))
	await tap(cell_px(client, my_cell))
	var mm := InputEventMouseMotion.new()
	mm.position = cell_px(client, my_cell)
	Input.parse_input_event(mm)
	await frames(2)
	print("hovered control: ", root.gui_get_hovered_control(), " path ", root.gui_get_hovered_control().get_path() if root.gui_get_hovered_control() else "")
	if client.selected != pid:
		var e := InputEventScreenTouch.new()
		e.position = cell_px(client, my_cell)
		e.pressed = true
		client._unhandled_input(e)
		e = e.duplicate()
		e.pressed = false
		client._unhandled_input(e)
		print("direct call selected: ", client.selected)
	ok(client.selected == pid, "tap selects my token (selected %d)" % client.selected)
	# tap a square once: preview only; again: move
	var dest := my_cell + Vector2i(2, 0)
	await until(func(): return client.reach.has(dest), 3.0)
	await tap(cell_px(client, dest))
	ok(TableState.cell_of(host.state.token(pid)) == my_cell and client.hover_cell == dest, "first tap on a square only previews the move")
	await shot("5_tap_preview")
	await tap(cell_px(client, dest))
	ok(await until(func(): return TableState.cell_of(host.state.token(pid)) == dest), "second tap moves (GM saw it)")
	# one finger drags the view, two fingers pinch
	var p0: Vector3 = client.cam_pivot.position
	await touch(0, w(Vector2(560, 300)), true)
	for i in 10:
		await drag(0, w(Vector2(560 + i * 10, 300)), root.get_final_transform().basis_xform(Vector2(10, 0)))
	await touch(0, w(Vector2(660, 300)), false)
	ok(client.cam_pivot.position.distance_to(p0) > 0.5, "one-finger drag pans the camera")
	ok(TableState.cell_of(host.state.token(pid)) == dest, "a drag doesn't move the token")
	var d0: float = client.dist
	await touch(0, w(Vector2(480, 300)), true)
	await touch(1, w(Vector2(620, 300)), true)
	for i in 8:
		await drag(1, w(Vector2(620 + i * 12, 300)), root.get_final_transform().basis_xform(Vector2(12, 0)))
	await touch(1, w(Vector2(716, 300)), false)
	await touch(0, w(Vector2(480, 300)), false)
	ok(client.dist < d0, "pinching out zooms in")
	await shot("6_after_touch")
	client._toggle_panels()
	await frames(3)
	ok(not client.info_box.is_visible_in_tree(), "Panels hides the side panels")
	await shot("7_panels_hidden")
	client._toggle_panels()
	DirAccess.remove_absolute(file)
	print("phone capture: %d failed" % fails)
	quit(1 if fails else 0)
