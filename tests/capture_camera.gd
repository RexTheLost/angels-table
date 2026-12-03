extends SceneTree
## Camera mouse controls (2026-12-03): the wheel zooms toward the mouse (the square under the
## cursor stays under it) and a double-click glides the view to that square.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_camera.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_camera"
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


func wheel(t: Node3D, pos: Vector2, up: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	ev.pressed = true
	ev.position = pos
	t._unhandled_input(ev)


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var p: Dictionary = t.add_monster("acolyte", "party")
	p.cell = [4, 4]
	t._rebuild_tokens()
	await frames(3)
	await shot("1_start")
	# a point off-centre: zoom in and out there, the square under it stays put
	var pos := Vector2(1100, 600)
	var under: Vector2i = t._mouse_cell(pos)
	var pick0: Vector2 = t.last_pick
	var d0: float = t.dist
	for i in 5:
		wheel(t, pos, true)
	await frames(2)
	t._mouse_cell(pos)
	var pick1: Vector2 = t.last_pick
	ok(t.dist < d0, "the wheel zooms in (%.1f -> %.1f)" % [d0, t.dist])
	ok(pick1.distance_to(pick0) < 0.05 and t._mouse_cell(pos) == under, "zooming in: the ground under the mouse stays under it (%s -> %s)" % [pick0, pick1])
	await shot("2_zoomed_in_at_mouse")
	for i in 3:
		wheel(t, pos, false)
	await frames(2)
	t._mouse_cell(pos)
	ok(t.last_pick.distance_to(pick0) < 0.05, "zooming out: still the same spot (%s)" % t.last_pick)
	# double-click a square: the view glides there
	var target := Vector2i(10, 3)
	var spos: Vector2 = t.cam.unproject_position(t.map_root.global_transform * Vector3(target.x + 0.5, 0, target.y + 0.5))
	ok(t._mouse_cell(spos) == target, "found the square on screen (%s at %s)" % [target, spos])
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.double_click = true
	ev.position = spos
	t._unhandled_input(ev)
	await create_timer(0.5).timeout
	await frames(2)
	var centre: Vector2i = t._mouse_cell(Vector2(root.size) / 2.0)
	ok(centre == target, "double-click: the square is now in the middle of the view (%s)" % centre)
	await shot("3_double_click_centred")
	print("camera capture: %d failed" % fails)
	quit()
