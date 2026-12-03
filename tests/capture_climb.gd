extends SceneTree
## The Climb move (0.24): climbing onto a wall at half speed, the GM's DC prompt, the Athletics
## check, a failed climb down where the GM picks a fall, a failed climb up that stops at the foot,
## and the per-map wall height. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_climb.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_climb"
var fails := 0


class FixedDice extends Dice:
	var v := 20

	func d20() -> int:
		rolled.emit(20, v)
		return v


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(4)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


## Start a move without waiting, answer each prompt in turn, then wait for it to finish.
func climb(t: Node3D, pc: Dictionary, to: Vector2i, answers: Array) -> void:
	t._recompute_reach()
	var path: Array[Vector2i] = BattleMap.path_to(t.reach, to)
	t._move_token(pc, path, t.reach, "climb", false)
	for a in answers:
		await frames(4)
		if t.modal == null:
			ok(false, "a prompt was up for answer " + str(a))
			break
		t.choice_made.emit(str(a))
	for i in 120:
		if not t.moving:
			break
		await frames(1)
	await frames(2)


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var m: BattleMap = t.state.map
	var wall := Vector2i(10, 4)
	ok(m.terrain(wall) == BattleMap.T.WALL, "the demo map has a wall at 10,4")
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.cell = [10, 5]
	t._rebuild_tokens()
	var fd := FixedDice.new()
	t.dice = fd
	t.combat = null
	t.start_combat([], int(pc.id))
	await frames(2)
	t.begin_round()
	await frames(2)
	var c: Combat = t.cmb()
	ok(c.is_current(pc), "the climber's turn")
	t._select(int(pc.id))
	await frames(2)

	# walking: the wall blocks; climbing: the wall top is reachable at half speed
	t.move_mode = "move"
	t._recompute_reach()
	ok(not t.reach.has(wall), "walking can't go onto the wall")
	t.move_mode = "climb"
	t._recompute_reach()
	ok(t.reach.has(wall), "Climb reaches the wall top")
	ok(int(t.reach.get(wall, {}).get("cost", 0)) == 10, "climbing up 10 ft costs double (10 ft for one square): %s" % str(t.reach.get(wall, {}).get("cost")))
	var names := []
	for b in t.find_children("*", "OptionButton", true, false):
		for i in (b as OptionButton).item_count:
			names.append((b as OptionButton).get_item_text(i))
	ok(names.any(func(x): return str(x).begins_with("Climb")), "the Move list has Climb")

	# success: up onto the wall
	fd.v = 20
	var ap0 := int(pc.ap)
	await climb(t, pc, wall, ["15"])
	ok(TableState.cell_of(pc) == wall, "climbed onto the wall (DC 15, rolled 20)")
	ok(t.state.height_of(pc) == 10, "standing 10 ft up on the wall: %d" % t.state.height_of(pc))
	ok(int(pc.ap) == ap0 - 1, "one Move action paid (%d -> %d)" % [ap0, int(pc.ap)])
	var node: Node3D = t.token_nodes[int(pc.id)]
	ok(node.position.y > 1.0, "the token stands on top of the wall block (y %.2f)" % node.position.y)
	await shot("1_on_wall")

	# along the top: same height, normal cost
	t._recompute_reach()
	ok(int(t.reach.get(Vector2i(11, 4), {}).get("cost", 0)) == 5, "walking along the wall top costs 5 ft")

	# failed climb down, the GM picks a fall: lands below and takes fall damage
	fd.v = 1
	var hp0 := int(pc.hp)
	pc.ap = 4
	await climb(t, pc, Vector2i(10, 3), ["15", "fall"])
	ok(TableState.cell_of(pc) == Vector2i(10, 3), "fell down beside the wall")
	ok(int(pc.hp) < hp0, "the fall hurt (%d -> %d)" % [hp0, int(pc.hp)])

	# failed climb up, the GM says stop: stays at the foot
	pc.ap = 4
	await climb(t, pc, wall, ["20", "stop"])
	ok(TableState.cell_of(pc) == Vector2i(10, 3), "stopped at the foot of the wall")
	ok(int(pc.ap) == 3, "the AP for the try is spent (%d)" % int(pc.ap))

	# walking down off raised ground still jumps (fall damage); Climb down is safe
	fd.v = 20
	pc.ap = 4
	await climb(t, pc, wall, ["10"])
	ok(TableState.cell_of(pc) == wall, "back on the wall")
	var hp1 := int(pc.hp)
	pc.ap = 4
	await climb(t, pc, Vector2i(10, 5), ["10"])
	ok(TableState.cell_of(pc) == Vector2i(10, 5) and int(pc.hp) == hp1, "climbing down with a pass: no fall damage")

	# the wall height is the map's, and it is saved
	m.wall_ft = 20
	ok(t.state.height_at(wall) == 20, "a 20 ft wall")
	var m2 := BattleMap.from_dict(m.to_dict())
	ok(m2.wall_ft == 20, "wall height saved with the map")
	t._recompute_reach()
	ok(int(t.reach.get(wall, {}).get("cost", 0)) == 10, "climbing up a 20 ft wall: still one half-speed step")

	print("climb capture: %d failed" % fails)
	quit()
