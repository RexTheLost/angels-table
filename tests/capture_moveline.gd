extends SceneTree
## The movement display: reach outline, path line with AP marks, "movement left" label.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_moveline.gd -- <out_dir>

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
	ok(t.path_overlay.multimesh.instance_count == 4, "Large: the 4 squares it will stand on are marked")
	var seg: Transform3D = t.path_line.multimesh.get_instance_transform(t.path_line.multimesh.instance_count - 1)
	var mid := seg.origin
	ok(is_equal_approx(fposmod(mid.x, 1.0), 0.5) or is_equal_approx(fposmod(mid.x, 1.0), 0.0), "Large: line runs on square centres (last segment mid %s)" % mid)
	t.pitch = 1.55
	t.yaw = 0.0
	t.dist = 16.0
	t.cam_pivot.position = Vector3(8, 0, 7)
	t._update_camera()
	await shot("large_line")
	t._left_click(Vector2i(9, 6))
	for i in 60:
		await process_frame
	ok(TableState.cell_of(pc) == Vector2i(8, 6), "Large: clicked beside the enemy and moved there (at %s)" % TableState.cell_of(pc))

	# ---- Draw path: waypoints, drag, undo, danger marks, go
	pc.size = "Medium"
	pc.cell = [5, 6]
	foe.cell = [12, 6]
	pc.ap = 4
	t._rebuild_tokens()
	t._select(int(pc.id))
	await frames(2)
	t.manual_chk.button_pressed = true
	ok(t.manual_on and t.move_bar.visible, "Draw path switch on the move bar")
	ok(t._manual_click(Vector2i(5, 9)), "waypoint 1 (straight down)")
	ok(t.drawn.size() == 3 and t.drawn[-1] == Vector2i(5, 9), "path follows to the waypoint: %s" % [t.drawn])
	ok(t._manual_click(Vector2i(9, 9)), "waypoint 2 (along)")
	ok(t.drawn.size() == 7, "two waypoints: %d squares" % t.drawn.size())
	t.manual_undo()
	ok(t.drawn.size() == 3, "Undo step goes back to waypoint 1")
	# drag square by square, then back one
	for c in [Vector2i(6, 9), Vector2i(7, 9), Vector2i(8, 8), Vector2i(9, 7), Vector2i(10, 7), Vector2i(11, 7)]:
		t._manual_drag(c)
	t._manual_drag(Vector2i(10, 7))
	t._manual_drag_end()
	ok(t.drawn[-1] == Vector2i(10, 7) and t.drawn.size() == 8, "drag adds squares, dragging back removes one: %s" % [t.drawn])
	t.hover_cell = Vector2i(10, 7)
	t._show_hover()
	ok(t.path_line.multimesh.instance_count >= 8, "the drawn path shows as the line")
	ok(t.move_bar_btns[0].visible and "ft" in t.move_bar_label.text, "move bar shows Move and the cost: " + t.move_bar_label.text)
	# walking past the foe's reach: 11,7 is next to it (12,6); stepping back out provokes -> red mark
	t._manual_drag(Vector2i(11, 7))
	t._manual_drag(Vector2i(11, 8))
	t._manual_drag(Vector2i(10, 9))
	t._manual_drag_end()
	t.hover_cell = t.drawn[-1]
	t._show_hover()
	ok(t.danger_marks.multimesh.instance_count >= 1, "a red mark where leaving the foe's reach provokes (%d)" % t.danger_marks.multimesh.instance_count)
	await shot("manual_path")
	t.manual_clear()
	t._manual_click(Vector2i(5, 9))
	t._manual_click(Vector2i(8, 9))
	var end: Vector2i = t.drawn[-1]
	t._manual_click(end)      # click the last square again = go
	for i in 90:
		await process_frame
	ok(TableState.cell_of(pc) == Vector2i(8, 9) and t.drawn.is_empty(), "clicking the end again walks the drawn path (at %s)" % TableState.cell_of(pc))
	ok(int(pc.ap) == 4 - BattleMap.move_actions(30, t._token_speed(pc)), "AP paid for the drawn 30 ft (AP %d)" % int(pc.ap))
	# the GM's check of a drawn path from a player
	var bl: Dictionary = t.state.blockers_for(pc)
	var bad: Dictionary = t.state.map.check_path(Vector2i(8, 9), [Vector2i(10, 9)], 1, bl.enemies, bl.others)
	ok(not bad.ok and "skips" in bad.why, "a path that skips squares is refused: " + bad.why)
	var thru: Dictionary = t.state.map.check_path(Vector2i(11, 6), [Vector2i(12, 6)], 1, bl.enemies, bl.others)
	ok(not thru.ok and "enemy" in thru.why, "a path through the enemy is refused: " + thru.why)
	t.manual_chk.button_pressed = false
	print("moveline capture: %d failed" % fails)
	quit()
