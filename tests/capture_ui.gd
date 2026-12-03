extends SceneTree
## Parchment look (0.23): the main menu at desktop and phone sizes, with controller focus.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_ui.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_ui"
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
	var m: Control = load("res://ui/menu/menu.tscn").instantiate()
	root.add_child(m)
	await frames(4)
	var labels := []
	for b in m.find_children("*", "Button", true, false):
		labels.append(b.text)
	ok(labels.has("Play online") and labels.has("Open the table") and labels.has("Characters"), "menu buttons (%s)" % ", ".join(labels))
	ok(root.gui_get_focus_owner() is Button, "menu: first button has focus")
	await shot("menu_desktop")
	root.size = Vector2i(1280, 720)
	await shot("menu_720")
	root.size = Vector2i(2340, 1080)
	await shot("menu_phone")
	root.size = Vector2i(1600, 900)
	m.queue_free()
	for scr in [["lobby", "res://ui/lobby/lobby.tscn"], ["campaigns", "res://ui/campaign/campaign_menu.tscn"]]:
		var s: Control = load(scr[1]).instantiate()
		root.add_child(s)
		await frames(4)
		ok(s.find_children("*", "Button", true, false).size() >= 2, "%s has buttons" % scr[0])
		await shot(scr[0])
		s.queue_free()
		await frames(2)
	print("ui test: %d failed" % fails)
	quit(1 if fails else 0)
