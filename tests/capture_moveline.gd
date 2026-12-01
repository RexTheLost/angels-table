extends SceneTree
## The movement display: reach outline, path line with AP marks, "movement left" label.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/angels-table --script res://tests/capture_moveline.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_moveline"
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
	pc.cell = [5, 6]
	foe.cell = [16, 6]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	pc.ap = 4
	t._select(int(pc.id))
	t.hover_cell = Vector2i(11, 9)
	t._show_hover()
	ok(t.path_line.multimesh.instance_count > 0, "a path line to the cursor")
	ok(t.move_label.visible and "left" in t.move_label.text, "movement left above the cursor: " + t.move_label.text.replace("\n", " / "))
	ok(t.reach_outline.multimesh.instance_count > 0, "an outline around the reach")
	ok(t.ap_marks.multimesh.instance_count >= 1, "a mark where the first Move action ends")
	t.pitch = 0.95
	t.yaw = -0.5
	t.dist = 20.0
	t.cam_pivot.position = Vector3(9, 0, 8)
	t._update_camera()
	await shot("move_angled")
	t.pitch = 1.55
	t.yaw = 0.0
	t.dist = 22.0
	t._update_camera()
	await shot("move_top")
	t.hover_cell = Vector2i(23, 1)
	t._show_hover()
	ok(t.move_label.text == "out of reach", "out of reach")
	# the player's own style: a thick red line, round marks
	var ses = root.get_node("Session")
	var keep = ses.settings.get("move_style", null)
	ses.settings.move_style = {"line_color": "e04040", "line_width": 0.3, "mark_shape": "circle", "mark_color": "40e080", "mark_size": 0.5, "outline_alpha": 0.4}
	t._apply_move_style()
	t.hover_cell = Vector2i(11, 9)
	t._show_hover()
	ok((t.path_line.multimesh.mesh as BoxMesh).size.z > 0.29 and t.ap_marks.multimesh.mesh is CylinderMesh, "the style changes thickness and marker shape")
	t.pitch = 0.95
	t.yaw = -0.5
	t.dist = 20.0
	t._update_camera()
	await shot("move_styled")
	t._move_style_dialog()
	await shot("move_style_dialog")
	t._close_modal()
	if keep == null:
		ses.settings.erase("move_style")
	else:
		ses.settings.move_style = keep
	# report #4: a Large character can step up beside an enemy on its left / top side too
	# (the pointed square is any square the big token would cover, not only its top-left one)
	pc.size = "Large"
	pc.cell = [5, 6]
	foe.cell = [10, 6]
	pc.ap = 4
	t._rebuild_tokens()
	t._select(int(pc.id))
	await frames(2)
	ok(t.move_dest(Vector2i(9, 6)) == Vector2i(8, 6), "Large: pointing left of the enemy -> stands at 8,6 (got %s)" % t.move_dest(Vector2i(9, 6)))
	t.hover_cell = Vector2i(9, 6)
	t._show_hover()
	ok(t.path_line.multimesh.instance_count > 0, "Large: a path line to the square beside the enemy")
	t._left_click(Vector2i(9, 6))
	for i in 60:
		await process_frame
	ok(TableState.cell_of(pc) == Vector2i(8, 6), "Large: clicked beside the enemy and moved there (at %s)" % TableState.cell_of(pc))
	print("moveline capture: %d failed" % fails)
	quit()
