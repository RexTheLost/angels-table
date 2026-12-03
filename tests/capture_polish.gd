extends SceneTree
## Screenshots of the 0.20 screens for a UI pass: GM tools Rest, Shop and Map (light / ground / cold),
## and a dark scene from the GM's view and the players' view.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_polish.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_polish"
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
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var tmp := ProjectSettings.globalize_path("res://saves/polish-test-character.json")
	DirAccess.copy_absolute(src, tmp)
	var pc: Dictionary = t.add_character_file(tmp)
	t.adjust_character(pc, 0, 0, 800, {"military-ration": 2, "medical-kit": 1})
	var foe: Dictionary = t.add_monster("acolyte")
	var foe2: Dictionary = t.add_monster("acolyte")
	pc.cell = [5, 5]
	foe.cell = [9, 5]
	foe2.cell = [19, 12]
	t._rebuild_tokens()
	var gm: GmTools = t.gm
	gm.toggle()
	await frames(3)
	for tab in ["Rest", "Shop", "Map"]:
		gm.tab = tab
		gm.refresh()
		await shot("gm_" + tab.to_lower())
	gm.toggle()
	# a dark scene: the GM sees everything, players only what the party can see
	t.state.light = "dark"
	t.cmb().add_condition(foe, "glowing", 30)
	t._rebuild_tokens()
	t._select(int(pc.id))
	await shot("dark_gm")
	t.player_view = true
	t._rebuild_fog()
	t._rebuild_tokens()
	await shot("dark_players")
	ok(t.state.hidden_from_players(foe2) and not t.state.hidden_from_players(foe), "dark: the unlit enemy is hidden from players, the glowing one isn't")
	DirAccess.remove_absolute(tmp)
	print("polish capture: %d failed" % fails)
	quit()
