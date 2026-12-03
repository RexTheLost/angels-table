extends SceneTree
## 3D dice: every die type tumbles onto the map and lands showing the value the rules rolled.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_dice.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_dice"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(3)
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
	await frames(5)
	var results := {}      # die -> value
	t.dice3d.settled.connect(func(d, v): results[d] = [int(d.get_meta("sides")), v, t.dice3d.shown_value(d), (d as Node3D).global_position])
	for round_i in 3:
		results.clear()
		for sides in [4, 6, 8, 10, 12, 20]:
			t._roll_as("Test", "1d%d" % sides)
		var t0 := Time.get_ticks_msec()
		while results.size() < 6 and Time.get_ticks_msec() - t0 < 12000:
			await process_frame
			if results.size() == 6 and round_i == 0:
				pass
		if round_i == 0:
			await shot("dice_landed")
			var ctr := Vector3.ZERO
			for d in results:
				ctr += results[d][3] as Vector3
			ctr /= maxf(results.size(), 1)
			var c := Camera3D.new()
			root.add_child(c)
			c.fov = 40
			c.global_position = ctr + Vector3(0, 3.2, 2.2)
			c.look_at(ctr)
			c.current = true
			await shot("dice_close")
			c.current = false
			t.cam.current = true
			c.queue_free()
		var good := 0
		var bad := []
		for d in results:
			var r: Array = results[d]
			if r[1] == r[2]:
				good += 1
			else:
				bad.append(r)
		ok(results.size() == 6 and bad.is_empty(), "round %d: all 6 dice landed on the rolled value (%d/6; wrong: %s)" % [round_i + 1, good, bad])
		await frames(30)
	# a check (2d10) spawns two dice
	var before: int = t.dice3d.live_dice().size()
	t.dice.roll(2, 10)
	await frames(2)
	ok(t.dice3d.live_dice().size() >= mini(before + 2, Dice3D.MAX_DICE), "a 2d10 check throws two dice")
	print("dice capture: %d failed" % fails)
	quit(1 if fails else 0)
