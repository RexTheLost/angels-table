extends SceneTree
## Simulated controller test: feeds joypad events through Input to the table, the wizard and the
## menu, checks the results and screenshots the table with the controller hints.
## Run on the hidden desktop:  python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_pad.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_pad"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func press(button: int) -> void:
	var e := InputEventJoypadButton.new()
	e.button_index = button
	e.pressed = true
	Input.parse_input_event(e)
	await process_frame
	var r := InputEventJoypadButton.new()
	r.button_index = button
	r.pressed = false
	Input.parse_input_event(r)
	await process_frame


func axis(a: int, v: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.axis = a
	e.axis_value = v
	Input.parse_input_event(e)


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	# ---------------- table
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc_path := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	if FileAccess.file_exists(pc_path):
		t.add_character_file(pc_path)
	t.add_monster("acolyte")
	t._select(-1)
	await press(JOY_BUTTON_RIGHT_SHOULDER)
	ok(t.selected == int(t.state.tokens[0].id), "RB selects the first token")
	ok(t.pad_active, "controller mode on")
	var start: Vector2i = t.hover_cell
	ok(start == TableState.cell_of(t.state.tokens[0]), "cursor jumps to the selected token")
	await press(JOY_BUTTON_DPAD_RIGHT)
	await press(JOY_BUTTON_DPAD_RIGHT)
	var moved: Vector2i = t.hover_cell - start
	ok(absi(moved.x) + absi(moved.y) == 2, "two D-pad presses = two squares (%s)" % moved)
	await press(JOY_BUTTON_A)
	await frames(60)
	ok(TableState.cell_of(t.state.token(t.selected)) == t.hover_cell, "A moves the token to the cursor")
	var before: Vector2 = t.pad_cursor
	axis(JOY_AXIS_LEFT_X, 1.0)
	await frames(30)
	axis(JOY_AXIS_LEFT_X, 0.0)
	await frames(2)
	ok(t.pad_cursor.distance_to(before) > 1.5, "left stick moves the cursor (%.1f squares)" % t.pad_cursor.distance_to(before))
	var yaw0: float = t.yaw
	axis(JOY_AXIS_RIGHT_X, 1.0)
	await frames(20)
	axis(JOY_AXIS_RIGHT_X, 0.0)
	await frames(2)
	ok(absf(t.yaw - yaw0) > 0.3, "right stick turns the camera")
	var d0: float = t.dist
	axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await frames(20)
	axis(JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await frames(2)
	ok(t.dist < d0, "RT zooms in")
	await press(JOY_BUTTON_Y)
	ok(t.pitch > 1.3, "Y switches to top view")
	await press(JOY_BUTTON_Y)
	ok(t.pitch < 1.3, "Y switches back to angled")
	await press(JOY_BUTTON_BACK)
	ok(t.painting, "View turns painting on")
	var terr0: int = t.paint_terrain
	await press(JOY_BUTTON_RIGHT_SHOULDER)
	ok(t.paint_terrain != terr0, "RB changes terrain while painting")
	await press(JOY_BUTTON_DPAD_UP)
	var pc_cell: Vector2i = t.hover_cell
	await press(JOY_BUTTON_A)
	ok(t.state.map.terrain(pc_cell) == t.paint_terrain or not t.state.token_at(pc_cell).is_empty(), "A paints the square")
	await press(JOY_BUTTON_B)
	ok(not t.painting, "B stops painting")
	await press(JOY_BUTTON_START)
	ok(t.pad_panel and root.gui_get_focus_owner() != null, "Menu moves focus into the side panel")
	await frames(4)
	root.get_texture().get_image().save_png("%s/pad_table_panel.png" % out_dir)
	await press(JOY_BUTTON_B)
	ok(not t.pad_panel and root.gui_get_focus_owner() == null, "B returns to the map")
	await press(JOY_BUTTON_LEFT_SHOULDER)
	await frames(6)
	root.get_texture().get_image().save_png("%s/pad_table_map.png" % out_dir)
	t.queue_free()
	await frames(3)

	# ---------------- wizard
	var c: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(c)
	await frames(3)
	axis(JOY_AXIS_LEFT_Y, 0.8)
	await frames(2)
	axis(JOY_AXIS_LEFT_Y, 0.0)
	await frames(2)
	ok(c.pad_active and root.gui_get_focus_owner() != null, "wizard: controller focuses a control")
	await press(JOY_BUTTON_RIGHT_SHOULDER)
	await frames(3)
	ok(c.step == 1, "wizard: RB = next step")
	var f1 := root.gui_get_focus_owner()
	ok(f1 != null and c.content.is_ancestor_of(f1), "wizard: focus lands in the new step")
	await press(JOY_BUTTON_DPAD_DOWN)
	await frames(2)
	ok(root.gui_get_focus_owner() != f1, "wizard: D-pad down moves focus")
	await press(JOY_BUTTON_A)
	await frames(3)
	var b: CharacterBuilder = c.b
	var any_stat := false
	for k in b.main:
		if int(b.main[k]) != 0:
			any_stat = true
	for k in b.sub:
		if int(b.sub[k]) != 0:
			any_stat = true
	ok(any_stat, "wizard: A presses the focused stat button")
	await press(JOY_BUTTON_B)
	ok(root.gui_get_focus_owner() == c.step_buttons[c.step], "wizard: B jumps to the step list")
	# number box: Classes step, select Adventurer, focus the steps box, D-pad right
	c.selected_class = "adventurer"
	c._show_step(3)
	await frames(4)
	var spin: SpinBox = null
	for n in c._focusables(c.content):
		if n is LineEdit and n.get_parent() is SpinBox:
			spin = n.get_parent()
			break
	if spin:
		spin.get_line_edit().grab_focus()
		await press(JOY_BUTTON_DPAD_RIGHT)
		await frames(4)
		ok(b.class_entry("adventurer").get("steps", 0) == 1, "wizard: D-pad right raises a number box (class steps 0 -> 1)")
	else:
		ok(false, "wizard: found the class steps box")
	await press(JOY_BUTTON_LEFT_SHOULDER)
	await frames(3)
	ok(c.step == 2, "wizard: LB = previous step")
	c.scroll.scroll_vertical = 0
	axis(JOY_AXIS_RIGHT_Y, 1.0)
	await frames(20)
	axis(JOY_AXIS_RIGHT_Y, 0.0)
	await frames(2)
	ok(c.scroll.scroll_vertical > 100, "wizard: right stick scrolls the page (%d px)" % c.scroll.scroll_vertical)
	c.queue_free()
	await frames(3)

	# ---------------- menu
	var m: Control = load("res://ui/menu/menu.tscn").instantiate()
	root.add_child(m)
	await frames(3)
	ok(root.gui_get_focus_owner() is Button, "menu: first button has focus")
	await frames(2)
	root.get_texture().get_image().save_png("%s/pad_menu.png" % out_dir)

	print("controller test: %d failed" % fails)
	quit(1 if fails else 0)
