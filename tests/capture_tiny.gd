extends SceneTree
## Tiny creatures sharing squares (0.28.2). Rulebook, Creature Sizes: "Tiny: Doesn't occupy any
## space and can share the same space as an ally or enemy. No more than 4 tiny character can share
## the same space." Two pixies walk into an acolyte's square, shrink into its corners, fight from
## there, and clicks pick the right token. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_tiny.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_tiny"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(20)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func walk(t: Node3D, pc: Dictionary, to: Vector2i) -> void:
	t._select(int(pc.id))
	t._recompute_reach()
	var path: Array[Vector2i] = BattleMap.path_to(t.reach, to)
	ok(not path.is_empty(), "%s has a path to %s" % [pc.name, str(to)])
	t._move_token(pc, path, t.reach, "move", false)
	for i in 200:
		if not t.moving:
			break
		await frames(1)
	await frames(2)


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var a: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/thimble.json"))
	var b: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/patchwork.json"))
	var foe: Dictionary = t.add_monster("acolyte")
	ok(str(a.size) == "Tiny" and str(b.size) == "Tiny", "both pixies are Tiny tokens (%s, %s)" % [a.size, b.size])
	var spot := Vector2i(8, 8)
	for x in [a, b, foe]:
		x.erase("dead")
	foe.cell = [spot.x, spot.y]
	a.cell = [spot.x - 2, spot.y]
	b.cell = [spot.x - 2, spot.y + 2]
	t._rebuild_tokens()
	t.combat = null
	t.start_combat([], int(a.id))
	await frames(2)
	t.begin_round()
	await frames(2)
	var c: Combat = t.cmb()
	a.ap = 6
	b.ap = 6
	t._focus_token(int(a.id))
	t._recompute_reach()
	ok(t.reach.has(spot) and not bool(t.reach[spot].get("pass_only", false)), "Thimble may stop in the acolyte's square")
	await shot("1_reach_into_enemy")
	await walk(t, a, spot)
	ok(TableState.cell_of(a) == spot, "Thimble shares the acolyte's square")
	var na: Node3D = t.token_nodes[int(a.id)]
	var nf: Node3D = t.token_nodes[int(foe.id)]
	await frames(30)
	ok(na.scale.x < 0.6, "a sharing Tiny token shrinks (%.2f)" % na.scale.x)
	ok(Vector2(na.position.x, na.position.z).distance_to(Vector2(nf.position.x, nf.position.z)) > 0.3, "and sits in a corner, not on top of the acolyte")
	ok(bool(c.attack_check(a, foe, "light", c.profile(a).weapons[0]).ok), "Thimble can attack from inside the square: " + str(c.attack_check(a, foe, "light", c.profile(a).weapons[0]).why))
	await shot("2_sharing_enemy")

	t.gm_move = true      # the GM moves the others (not their turn in this test)
	await walk(t, b, spot)
	ok(TableState.cell_of(b) == spot, "Patchwork joins: 2 Tiny + 1 Medium on one square")
	await frames(30)
	var nb: Node3D = t.token_nodes[int(b.id)]
	na = t.token_nodes[int(a.id)]
	nf = t.token_nodes[int(foe.id)]
	ok(Vector2(na.position.x, na.position.z).distance_to(Vector2(nb.position.x, nb.position.z)) > 0.3, "the two pixies take different corners")
	# clicking: the token nearest the pointer on a shared square
	t.last_pick = Vector2(nf.position.x, nf.position.z)
	ok(int(t._token_here(spot).get("id", -1)) == int(foe.id), "a click in the middle picks the acolyte")
	t.last_pick = Vector2(nb.position.x, nb.position.z)
	ok(int(t._token_here(spot).get("id", -1)) == int(b.id), "a click on a corner picks that pixie")
	t._focus_token(int(foe.id))
	await shot("3_three_on_one_square")

	# the acolyte (Medium) may stop on a square that only a Tiny creature holds
	b.cell = [spot.x + 2, spot.y]
	t._rebuild_tokens()
	t._select(int(foe.id))
	t._recompute_reach()
	ok(t.reach.has(Vector2i(spot.x + 2, spot.y)) and not bool(t.reach[Vector2i(spot.x + 2, spot.y)].get("pass_only", false)), "a Medium creature may stop on a Tiny creature's square")
	print("tiny capture: %d failed" % fails)
	quit()
