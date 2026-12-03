extends SceneTree
## Swarm looks on monsters: nanites, fairy cloud, fairy + glitter, small slimes, slime jelly; count,
## colour and material; attack / hit / down; the GM splits a swarm into groups and merges them.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_swarm.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_swarm"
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
	root.get_node("Session").settings.minis = true
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	t.state.map = BattleMap.new(16, 10)
	t._rebuild_map()
	var looks := [["nanite", "", "", "Medium"], ["fairy_cloud", "", "", "Medium"], ["fairy_core", "", "", "Medium"],
		["slime_crowd", "", "", "Medium"], ["slime_jelly", "", "", "Large"], ["nanite", "ff5a3c", "gold", "Large"]]
	var toks := []
	for i in looks.size():
		var m: Dictionary = t.add_monster(["earth-slime", "astral-spider", "efreet", "fire-slime", "mana-slime", "alchemic-golem"][i])
		m.size = looks[i][3]
		m.cell = [1 + i * 2 + (1 if i >= 5 else 0), 4]
		var cfg := SwarmMini.defaults(looks[i][0])
		if looks[i][1] != "":
			cfg.color = looks[i][1]
			cfg.material = looks[i][2]
			cfg.count = 300
		m.swarm = cfg
		toks.append(m)
	t._rebuild_tokens()
	await frames(30)
	var drawn := 0
	for m in toks:
		var sw = t.token_nodes[int(m.id)].get_node_or_null("Mini")
		if sw is SwarmMini and (sw as SwarmMini).mm.instance_count == int(m.swarm.count):
			drawn += 1
	ok(drawn == toks.size(), "6 swarms drawn with their counts (%d)" % drawn)
	t.pitch = 0.65
	t.yaw = 0.0
	t.dist = 10.0
	t.cam_pivot.position = Vector3(7.5, 0, 4.5)
	t._update_camera()
	await shot("1_swarms")
	# moving: the agents stream after the token
	var nn: Node3D = t.token_nodes[int(toks[0].id)]
	var sw0: SwarmMini = nn.get_node("Mini")
	var tw := t.create_tween()
	tw.tween_property(nn, "position", nn.position + Vector3(0, 0, 3), 0.6)
	await frames(12)
	var spread := 0.0
	for ag in sw0.agents:
		spread = maxf(spread, ((ag.p as Vector3) - nn.global_position).length())
	ok(spread > 0.6, "moving: the swarm trails behind (spread %.2f)" % spread)
	await shot("2_stream")
	await tw.finished
	# attack, hit, down
	t.mini_attack(toks[1], toks[0])
	await frames(10)
	await shot("3_fairy_attack")
	toks[3].hp = int(toks[3].hp) - 3
	t._update_token_label(toks[3])
	ok((t.token_nodes[int(toks[3].id)].get_node("Mini") as SwarmMini).hit_t > 0.0, "losing HP scatters the swarm")
	toks[4].hp = 0
	t._update_token_label(toks[4])
	await frames(60)
	ok((t.token_nodes[int(toks[4].id)].get_node("Mini") as SwarmMini).down, "0 HP: the jelly settles")
	await shot("4_hit_down")
	# the swarm dialog
	t._select(int(toks[5].id))
	t.swarm_dialog(toks[5])
	await frames(40)
	await shot("5_swarm_dialog")
	t._close_modal()
	# split into 3 groups (GM sets HP + count), in a fight
	t.start_combat()
	await frames(10)
	var big: Dictionary = toks[5]
	var hp0 := int(big.hp)
	var made: Array = t.split_swarm(big, [[10, 120], [8, 100], [6, 80]])
	ok(made.size() == 2 and int(big.hp) == 10 and int(big.swarm.count) == 120 and int(made[0].hp) == 8 and int(made[1].swarm.count) == 80, "split into 3: HP 10 / 8 / 6, counts 120 / 100 / 80")
	ok(t.state.token(int(made[1].id)).get("swarm", {}).get("color", "") == "ff5a3c", "the groups keep the look")
	await frames(20)
	await shot("6_split")
	# merge two back
	var cand: Array = t.merge_candidates(big)
	ok(cand.size() >= 1, "merge: a group nearby (%d)" % cand.size())
	var other: Dictionary = cand[0]
	var hp_sum := int(big.hp) + int(other.hp)
	t.merge_swarm(big, other)
	ok(int(big.hp) == hp_sum and t.state.token(int(other.id)).is_empty(), "merged: HP added, the other group gone")
	print("swarm capture: %d failed (hp at start %d)" % [fails, hp0])
	quit()
