extends SceneTree
## The mouse wheel over a menu / panel never zooms the table camera; over the open map it does.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_wheel.gd

var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func wheel_at(pos: Vector2, up := true) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	root.push_input(mm)
	await frames(3)
	for pressed in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
		mb.pressed = pressed
		mb.position = pos
		mb.global_position = pos
		root.push_input(mb)
	await frames(3)


func _initialize() -> void:
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	t._rebuild_tokens()
	t._select(int(pc.id))
	t.open_drawer("rolls")
	await frames(6)
	# over the Rolls drawer (its log and dice buttons)
	var d0: float = t.dist
	var dr: Rect2 = t.drawer.get_global_rect()
	await wheel_at(dr.get_center())
	await wheel_at(Vector2(dr.get_center().x, dr.end.y - 30), false)
	ok(is_equal_approx(t.dist, d0), "wheel over the Rolls drawer: no zoom (%.2f -> %.2f)" % [d0, t.dist])
	# over the token panel on the right
	var rp: Rect2 = t.right_panel.get_global_rect()
	ok(t.right_panel.visible, "token panel open")
	await wheel_at(rp.get_center())
	await wheel_at(Vector2(rp.get_center().x, rp.end.y - 20), false)
	ok(is_equal_approx(t.dist, d0), "wheel over the token panel: no zoom (%.2f)" % t.dist)
	# over the toolbar
	await wheel_at(Vector2(30, 300))
	ok(is_equal_approx(t.dist, d0), "wheel over the toolbar: no zoom (%.2f)" % t.dist)
	# over the open map: zooms
	var mid := Vector2((dr.end.x + rp.position.x) * 0.5, 500)
	await wheel_at(mid)
	ok(t.dist < d0, "wheel over the open map zooms in (%.2f -> %.2f)" % [d0, t.dist])
	print("wheel capture: %d failed" % fails)
	quit()
