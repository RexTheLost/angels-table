extends SceneTree
## The map editor's prop and texture credits window closes (Close button, and Esc).
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_credits.gd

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
	t.editor._credits()
	await frames(4)
	ok(t.modal != null, "credits open")
	var close: Button = t.modal.find_child("CloseCredits", true, false)
	ok(close != null, "credits have a Close button")
	if close:
		close.pressed.emit()
	await frames(3)
	ok(t.modal == null, "Close shuts the credits")
	t.editor._credits()
	await frames(4)
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.pressed = true
	root.push_input(esc)
	await frames(3)
	ok(t.modal == null, "Esc shuts the credits")
	print("credits capture: %d failed" % fails)
	quit()
