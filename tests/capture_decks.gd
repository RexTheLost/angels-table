extends SceneTree
## Airship decks (2026-12-03) on the real table: a docked ship, a hero walking aboard with a normal
## move, the pilot's Steer row at the helm, the ship climbing with its crew, and the crash.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_decks.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_decks"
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


func button_named(t: Node3D, prefix: String) -> Button:
	for b in t.info_box.find_children("*", "Button", true, false):
		if str((b as Button).text).begins_with(prefix):
			return b
	return null


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var s: TableState = t.state
	var ship: Dictionary = t.add_airship("Black Gull", "party", 80, 20, "Gargantuan", 30, 10)
	ship.cell = [8, 4]
	ship.elev = 5
	ship.helm = [1, 1]
	var hero: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/vesper.json"))
	hero.cell = [6, 5]
	var foe: Dictionary = t.add_monster("acolyte")
	foe.cell = [10, 9]
	t._rebuild_tokens()
	await frames(3)
	# walk aboard with a normal move: the helm square (9,5)
	t._select(int(hero.id))
	await frames(3)
	var path: Array[Vector2i] = [Vector2i(6, 5), Vector2i(7, 5), Vector2i(8, 5), Vector2i(9, 5)]
	ok(t.reach.has(Vector2i(9, 5)), "the helm square is in reach")
	await t._move_selected(path)
	await frames(3)
	ok(TableState.deck_of(hero) == int(ship.id), "walked aboard the docked ship")
	t._select(int(hero.id))
	await frames(3)
	var steer := button_named(t, "Steer")
	ok(steer != null, "the pilot at the helm has the Steer row")
	await shot("1_at_the_helm")
	# steer: 20 ft south-east... east, climbing 25 ft
	t.steer_ship(hero, Vector2i(1, 0), 20, 25)
	await frames(3)
	ok(TableState.cell_of(ship) == Vector2i(12, 4) and int(ship.elev) == 30, "the ship moved 20 ft and climbed to 30 ft")
	ok(TableState.cell_of(hero) == Vector2i(13, 5), "the pilot went with it")
	ok(t.cmb().z_of(hero) == 30, "the pilot is 30 ft up")
	t._select(int(ship.id))
	await shot("2_ship_climbed")
	# crash
	for l in t.cmb().apply_damage(ship, 200):
		t._log(l)
	t._after_combat_change()
	t._rebuild_tokens()
	ok(bool(ship.get("dead", false)) and TableState.deck_of(hero) < 0, "the ship crashed and the pilot is on the ground")
	t._select(int(hero.id))
	await shot("3_crashed")
	print("decks capture: %d failed" % fails)
	quit()
