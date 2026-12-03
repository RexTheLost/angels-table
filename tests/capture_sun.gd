extends SceneTree
## Vampire sunlight (0.28.2): the GM's Sunlight switch (GM tools > Map > Scene), Brother Vesper
## (Curse of Vampirism) burning at the start of his turn, the Parasol switch on his panel, and a
## rest giving the max HP back. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_sun.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_sun"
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


func find_check(n: Node, prefix: String) -> CheckButton:
	for b in n.find_children("*", "CheckButton", true, false):
		if str((b as CheckButton).text).begins_with(prefix):
			return b
	return null


func _run() -> void:
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var v: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://tests/edge_cases/vesper.json"))
	var foe: Dictionary = t.add_monster("acolyte")
	v.cell = [6, 6]
	foe.cell = [10, 6]
	t._rebuild_tokens()
	# the GM turns the sun on
	t.gm.toggle()
	t.gm.tab = "Map"
	t.gm.refresh()
	await frames(4)
	var sun := find_check(t.gm.panel, "Sunlight")
	ok(sun != null, "GM tools > Map has a Sunlight switch")
	if sun:
		sun.button_pressed = true
	ok(t.state.sun, "the switch turns the sun on")
	await shot("1_gm_sunlight")
	t.gm.toggle()
	t.combat = null
	t.start_combat([], int(v.id))
	await frames(2)
	var mhp := int(v.max_hp)
	t.begin_round()
	await frames(6)
	var c: Combat = t.cmb()
	ok(c.is_current(v), "Vesper's turn")
	ok(int(v.max_hp) == mhp - 10, "the sun took 10 max HP at the start of his turn (%d -> %d)" % [mhp, int(v.max_hp)])
	t._select(int(v.id))
	await frames(3)
	var ps := find_check(t.info_box, "Parasol")
	ok(ps != null, "a vampire's panel has the Parasol switch")
	await shot("2_burning_panel")
	if ps:
		ps.button_pressed = true
	ok(bool(v.get("parasol", false)), "the parasol is open")
	ok(not c.in_sunlight(v), "under the parasol he's out of the sun")
	await frames(3)
	await shot("3_parasol_open")
	ok(Combat.rest_sun(v) == 10 and int(v.max_hp) == mhp, "a rest gives the 10 max HP back")
	print("sun capture: %d failed" % fails)
	quit()
