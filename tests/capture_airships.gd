extends SceneTree
## Airships (step 12): a Falcon-model Aerial Staff set up from official parts, flown (65 ft, line
## movement, turn rating, shield), a Strafe run at a target, firing a fixed weapon, the Aerial Mode
## limit on normal attacks, the shield soaking damage; a big airship's shield and crash.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_airships.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_airships"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func shot(name: String) -> void:
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args())
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(4)
	t.auto_party = true
	t.auto_enemies = true
	var nm := BattleMap.new(30, 16)
	nm.name = "Sky"
	t.state.map = nm
	t._rebuild_map()
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc_path := ProjectSettings.globalize_path("res://saves/test-air-rhea.json")
	DirAccess.copy_absolute(src, pc_path)
	var pc: Dictionary = t.add_character_file(pc_path)
	pc.cell = [2, 8]
	t.adjust_character(pc, 0, 0, 0, {"aerial-staff--custom-model-": 1})
	var parts := ["Sorthern Arc Buster Cannon", "Blaze Rifle", "Magic Rocket Pods", "Sorthen Shield Projector", "Afterburner", "Stock Model Engine"]
	t.staff_config(pc, "aerial-staff--custom-model-", {"model": "Falcon Model", "parts": parts})
	ok(str(t.sheet_of(pc).get("staffs", {}).get("aerial-staff--custom-model-", {}).get("model", "")) == "Falcon Model", "the staff's set-up is kept on the sheet")
	t._select(int(pc.id))
	await frames(2)
	t._staff_config_dialog(pc, "aerial-staff--custom-model-")
	await frames(3)
	await shot("1_staff_setup")
	t._close_modal()
	t.staff_fly(pc, "aerial-staff--custom-model-")
	ok(pc.has("staff") and t._token_speed(pc) == 65 and int(pc.staff.shield_left) == 25, "flying the Falcon: 65 ft, shield 25")
	var foe: Dictionary = t.add_monster("acolyte")
	foe.cell = [22, 8]
	t._rebuild_tokens()
	t.start_combat()
	t.begin_round()
	await frames(3)
	# Rhea's turn: line up on the acolyte and fly straight at it
	while int(t.cmb().current_id()) != int(pc.id) and t.in_combat():
		t._end_turn()
		await frames(2)
	pc.ap = 4
	t.staff_target(pc, int(foe.id))
	t._select(int(pc.id))
	await frames(3)
	var straight := true
	var st := TableState.cell_of(pc)
	for c in t.reach:
		var d: Vector2i = c - st
		if not (d.x == 0 or d.y == 0 or absi(d.x) == absi(d.y)):
			straight = false
	ok(straight, "line movement on the staff")
	await shot("2_staff_reach")
	t._left_click(Vector2i(12, 8))
	await until(func(): return not t.moving, 5.0)
	ok(int(pc.staff.strafe) >= 50, "flying 50 ft at the target builds Strafe %d" % int(pc.staff.strafe))
	# the basic attack is refused in Aerial Mode; the Buster Cannon fires
	ok(not t.cmb().attack_check(pc, foe, "light", t._weapon_of(pc)).ok, "Aerial Mode: no normal attacks")
	pc.ap = 4
	await t.staff_fire(pc, "Sorthern Arc Buster Cannon", foe)
	await until(func(): return not t.busy, 10.0)
	ok(int(pc.staff.ammo["Sorthern Arc Buster Cannon"]) == 1 and int(pc.staff.strafe) == 0, "fired: 1 shell left, Strafe back to 0")
	ok("fires the Sorthern Arc Buster Cannon" in t.log_label.get_parsed_text(), "logged")
	await shot("3_fired")
	# the staff's shield soaks damage first
	var hp0 := int(pc.hp)
	t.cmb().apply_damage(pc, 10)
	ok(int(pc.staff.shield_left) == 15 and int(pc.hp) == hp0, "10 damage goes to the shield (25 -> 15)")
	t.cmb().apply_damage(pc, 20)
	ok(int(pc.staff.shield_left) == 0 and int(pc.hp) == hp0 - 5, "then the rest to Rhea")
	# a big airship (GM's numbers)
	var ship: Dictionary = t.add_airship("Black Gull", "enemy", 50, 20, "Gargantuan")
	t.cmb().apply_damage(ship, 30)
	ok(int(ship.shield) == 0 and int(ship.hp) == 40, "airship: shield first (20), then HP")
	t.cmb().apply_damage(ship, 45)
	ok(bool(ship.get("dead", false)), "at 0 HP it crashes")
	t._rebuild_tokens()
	await shot("4_airship")
	DirAccess.remove_absolute(pc_path)
	print("airships capture: %d failed" % fails)
	quit(1 if fails else 0)
