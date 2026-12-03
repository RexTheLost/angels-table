extends SceneTree
## Edge cases round 6 (2026-12-03) on the real table: Twinfang's dual wield, Greenhorn's improvised
## polearm, Lupa's wolf (Topple Prey; Evasive Maneuver leaves the wolf, Canter takes it along),
## Tusk's boar (Trample size limit, Boar Charge) and Drake's wyvern Breath Weapon.
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_round6.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_round6"
var fails := 0
var t: Node3D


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


func pc(id: String, cell: Array) -> Dictionary:
	var p: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/%s.json" % id))
	p.cell = cell
	return p


func foe(cell: Array, size := "Medium") -> Dictionary:
	var f: Dictionary = t.add_monster("acolyte")
	f.cell = cell
	f.size = size
	f.hp = 200
	f.max_hp = 200
	return f


func turn_of(p: Dictionary) -> void:
	# make it p's turn with full AP (the capture skips the turns in between)
	var order: Array = t.state.combat.order
	t.state.combat.turn = order.find(int(p.id))
	p.ap = 4


func log_since(n: int) -> String:
	var out := ""
	for i in range(n, t.state.roll_log.size()):
		out += str(t.state.roll_log[i].text) + "\n"
	return out


func _run() -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	t.auto_party = true
	t.auto_enemies = true
	var twin := pc("twinfang", [2, 2])
	var green := pc("greenhorn", [2, 4])
	var lupa := pc("lupa", [6, 6])
	var tusk := pc("tusk", [2, 8])
	var drake := pc("drake", [11, 2])
	# mounts: bring each and climb on (before the foes take the squares)
	for pair in [[lupa, "wolf"], [tusk, "boar"], [drake, "wyvern"]]:
		var m: Dictionary = t.bring_mount(pair[0], pair[1])
		t.mount_up(pair[0], m, false)
		print("%s mount %s at %s, rider %s" % [pair[0].name, m.get("name", "-"), m.get("cell", []), pair[0].get("cell", [])])
	await frames(3)
	ok(not t.state.mount_of(lupa).is_empty() and not t.state.mount_of(tusk).is_empty() and not t.state.mount_of(drake).is_empty(), "Lupa, Tusk and Drake are mounted")
	var tc0 := TableState.cell_of(tusk)
	var dc0 := TableState.cell_of(drake)
	var lc0 := TableState.cell_of(lupa)
	var f1 := foe([3, 2])
	var f2 := foe([lc0.x + 2, lc0.y + 2])
	var f3 := foe([tc0.x + 2, tc0.y])
	var big := foe([tc0.x + 4, tc0.y], "Large")
	var f4 := foe([dc0.x, dc0.y + 3])
	var f5 := foe([dc0.x + 1, dc0.y + 4])
	t._rebuild_tokens()
	await frames(2)
	# 74: Greenhorn's polearm is improvised
	var gws: Array = t.cmb().profile(green).weapons
	var pole: Array = gws.filter(func(w): return str(w.name).begins_with("Polearm"))
	ok(pole.size() == 1 and bool(pole[0].get("improvised", false)), "Greenhorn's polearm counts as improvised (%s)" % (pole[0].name if pole.size() > 0 else "none"))
	t.start_combat([], int(twin.id))
	await frames(3)
	t.begin_round()
	await frames(3)
	var c: Combat = t.cmb()
	# 73: Twinfang - a Light attack with the axe, then the light sword for 0 AP
	turn_of(twin)
	var ws: Array = c.profile(twin).weapons
	t.weapon_choice[int(twin.id)] = ws.find(ws.filter(func(w): return str(w.name).begins_with("Axe"))[0])
	var n0: int = t.state.roll_log.size()
	await t.attack(twin, f1, "light")
	await frames(3)
	var lg := log_since(n0)
	ok(lg.contains("dual wields") and lg.contains("Light Sword"), "Twinfang follows up with the light sword (dual wield)")
	ok(int(twin.ap) == 3, "the follow-up cost 0 AP (AP %d)" % int(twin.ap))
	t._select(int(twin.id))
	await shot("1_dual_wield")
	# Lupa's wolf: Topple Prey with Tusk... an ally next to the target
	turn_of(lupa)
	t._select(int(lupa.id))
	await frames(3)
	n0 = t.state.roll_log.size()
	await t.mount_special(lupa, "topple", int(f2.id))
	lg = log_since(n0)
	ok(lg.contains("Topple Prey") and int(lupa.ap) == 2, "Topple Prey: 2 AP (AP %d)" % int(lupa.ap))
	ok(t.mount_special_why(lupa, "topple") == "once per round", "Topple Prey only once a round")
	await shot("2_topple_prey")
	# Evasive Maneuver (no 'Must be mounted'): Lupa moves alone, the wolf stays
	var wolf: Dictionary = t.state.mount_of(lupa)
	var wolf_at := TableState.cell_of(wolf)
	lupa.free_move = {"feet": 5, "sidestep": true, "teleport": false, "riders": false, "from": "Evasive Maneuver"}
	t.move_mode = "free"
	t._recompute_reach()
	var dest := Vector2i(-1, -1)
	for cl in t.reach:
		if not t.state.cells_of(wolf).has(cl) and int(t.reach[cl].cost) > 0:
			dest = cl
			break
	ok(dest.x >= 0, "Evasive Maneuver: a square to step to (%d in reach)" % t.reach.size())
	if dest.x >= 0:
		await t._move_selected(BattleMap.path_to(t.reach, dest))
	await frames(3)
	ok(t.state.mount_of(lupa).is_empty() and TableState.cell_of(wolf) == wolf_at, "Evasive Maneuver: Lupa steps off, the wolf stays")
	# Canter (Must be mounted): back on, the wolf moves too
	lupa.cell = [wolf_at.x, wolf_at.y]
	lupa.mount = int(wolf.id)
	wolf.rider = int(lupa.id)
	t._after_mount_change()
	lupa.free_move = {"feet": 10, "sidestep": true, "teleport": false, "riders": true, "from": "Canter"}
	t.move_mode = "free"
	t._select(int(lupa.id))
	await frames(2)
	t._recompute_reach()
	var start := TableState.cell_of(lupa)
	var goal := Vector2i(-1, -1)
	for cl in t.reach:
		if int(t.reach[cl].cost) >= 10:
			goal = cl
			break
	if goal.x >= 0:
		await t._move_selected(BattleMap.path_to(t.reach, goal))
	await frames(3)
	ok(not t.state.mount_of(lupa).is_empty() and TableState.cell_of(wolf) == TableState.cell_of(lupa) and TableState.cell_of(lupa) != start, "Canter: the wolf moves with Lupa")
	await shot("3_canter")
	# Tusk's boar: Trample into the Medium acolyte (Boar Charge), stopped by the Large one
	turn_of(tusk)
	c.add_condition(tusk, "trample", 0, {}, int(tusk.id))
	t._select(int(tusk.id))
	t.move_mode = "move"
	t._recompute_reach()
	await frames(2)
	n0 = t.state.roll_log.size()
	var hp3 := int(f3.hp)
	var tc := TableState.cell_of(tusk)
	var path: Array[Vector2i] = []
	for i in 6:
		path.append(tc + Vector2i(i, 0))
	ok(not t.reach.has(TableState.cell_of(big)), "the Large acolyte blocks the trample (not in reach)")
	for i in range(path.size() - 1, 0, -1):
		if t.reach.has(path[i]):
			path = path.slice(0, i + 1)
			break
	await t._move_selected(path)
	await frames(3)
	lg = log_since(n0)
	ok(lg.contains("tramples") and int(f3.hp) < hp3, "Boar Charge: the boar tramples the Medium acolyte")
	ok(TableState.cell_of(tusk).x < TableState.cell_of(big).x, "Tusk stops before the Large acolyte")
	t._select(int(tusk.id))
	await shot("4_boar_trample")
	# Drake's wyvern: Breath Weapon (frost) at two acolytes in a 30 ft cone
	turn_of(drake)
	var wy: Dictionary = t.state.mount_of(drake)
	wy.wyrm = "frost"
	t._select(int(drake.id))
	await frames(2)
	n0 = t.state.roll_log.size()
	var h4 := int(f4.hp)
	var h5 := int(f5.hp)
	await t.mount_special(drake, "breath", int(f4.id))
	lg = log_since(n0)
	ok(lg.contains("Breath Weapon (Frost)") and int(drake.ap) == 3, "Breath Weapon: frost, 1 AP")
	ok(lg.contains(str(f4.name)) and lg.contains(str(f5.name)), "both acolytes in the cone are attacked")
	print("hp f4 %d->%d f5 %d->%d
%s" % [h4, int(f4.hp), h5, int(f5.hp), lg])
	t._select(int(drake.id))
	await shot("5_breath_weapon")
	print("round6 capture: %d failed" % fails)
	quit()
