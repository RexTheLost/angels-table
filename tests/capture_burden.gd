extends SceneTree
## Over-burden on the table (2026-12-03): a character whose Burden goes over the limit (items
## gained in play) is Rooted - no move squares - and freed again once back within it.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_burden.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_burden"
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


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	t.auto_party = true
	t.auto_enemies = true
	var p: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/greenhorn.json"))
	p.cell = [3, 3]
	var f: Dictionary = t.add_monster("acolyte")
	f.cell = [10, 6]
	t._rebuild_tokens()
	await frames(2)
	t.start_combat([], int(p.id))
	await frames(3)
	t.begin_round()
	await frames(3)
	var c: Combat = t.cmb()
	var ch: Character = c.characters[int(p.id)]
	t.state.combat.turn = t.state.combat.order.find(int(p.id))
	p.ap = 4
	t._select(int(p.id))
	t.move_mode = "move"
	t._recompute_reach()
	await frames(2)
	ok(t.reach.size() > 1 and not c.has_cond(p, "root"), "Greenhorn can move (Burden %d / %d)" % [int(c.burden_of(p).carried), int(c.burden_of(p).limit)])
	# picks up six Two-Handed weapons: way over the limit
	var n0: int = t.state.roll_log.size()
	ch.items["heavy-blade--two-handed-"] = 6
	t._after_combat_change()
	await frames(3)
	var lg := ""
	for i in range(n0, t.state.roll_log.size()):
		lg += str(t.state.roll_log[i].text) + "\n"
	ok(c.has_cond(p, "root") and lg.contains("Rooted"), "over the limit: Rooted (%s)" % lg.strip_edges())
	t._recompute_reach()
	ok(t.reach.size() <= 1, "Rooted: no squares to move to (%d)" % t.reach.size())
	t._select(int(p.id))
	await shot("1_over_burden_rooted")
	ch.items.erase("heavy-blade--two-handed-")
	t._after_combat_change()
	await frames(3)
	t._recompute_reach()
	ok(not c.has_cond(p, "root") and t.reach.size() > 1, "dropped them: free to move again")
	await shot("2_back_within_limit")
	print("burden capture: %d failed" % fails)
	quit()
