extends SceneTree
## Online play end to end: a GM table and a player table in one process, talking through a
## relay (start one locally first: cd relay; npx wrangler dev --port 8788).
## Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_net.gd -- <out_dir> [relay url]

var out_dir := "D:/AI/scratch/tmp/at_net"
var relay := "http://127.0.0.1:8788"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


## Wait up to `secs` for cond to be true.
func until(cond: Callable, secs := 10.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func show_only(t: Node3D) -> void:
	for n in [host, client]:
		if n:
			n.visible = n == t
			n.ui.visible = n == t
	t.cam.make_current()


func shot(name: String, t: Node3D) -> void:
	show_only(t)
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


var host: Node3D
var client: Node3D


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		relay = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	session.relay_override = relay
	session.mode = "host"
	session.code = ""
	host = load("res://ui/table/table.tscn").instantiate()
	root.add_child(host)
	ok(await until(func(): return host.net.link.open, 20.0), "GM: room open (%s)" % host.net.link.code)
	var code: String = host.net.link.code
	var ac: Dictionary = host.add_monster("acolyte")
	# the player joins with their character file
	session.mode = "join"
	session.code = code
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var player_file := ProjectSettings.globalize_path("res://saves/net-test-player.json")
	DirAccess.copy_absolute(src, player_file)
	session.sheet_path = player_file
	client = load("res://ui/table/table.tscn").instantiate()
	root.add_child(client)
	ok(await until(func(): return not client.my_tokens.is_empty(), 20.0), "player: joined and got their character")
	var pid: int = client.my_tokens[0]
	var hp_tok: Dictionary = host.state.token(pid)
	ok(not hp_tok.is_empty() and hp_tok.kind == "pc" and host.characters.has(pid), "GM: the player's character is on the table")
	ok(client.state.tokens.size() == host.state.tokens.size(), "player sees the same tokens")
	host.state.bg = Marshalls.raw_to_base64(Image.create(8, 8, false, Image.FORMAT_RGB8).save_jpg_to_buffer(0.8))
	ok(await until(func(): return client.net_bg == host.state.bg, 10.0), "player gets the GM's map image")
	ok(not client.state.to_dict().has("bg") or client.state.bg == "", "(sent apart from the snapshots)")
	await shot("1_player_joined", client)
	await shot("2_gm_view", host)

	# combat, the player goes first
	hp_tok.cell = [6, 7]
	ac.cell = [9, 7]
	host._rebuild_tokens()
	host.start_combat([], pid)
	host.begin_round()
	ok(await until(func(): return client.cmb().active() and client.cmb().current_id() == pid), "player sees the fight start on their turn")

	# move by intent
	client._select(pid)
	client.move_mode = "move"
	client._recompute_reach()
	var dest := Vector2i(8, 7)
	ok(client.reach.has(dest), "player sees their move range")
	client._move_selected(BattleMap.path_to(client.reach, dest))
	ok(await until(func(): return TableState.cell_of(host.state.token(pid)) == dest), "GM: the player's move happened")
	ok(await until(func(): return TableState.cell_of(client.state.token(pid)) == dest), "player: the move came back in the snapshot")

	# someone else's token is refused
	var log_n: int = client.state.roll_log.size()
	client.net.intent({"what": "move", "id": int(ac.id), "cell": [10, 7], "mode": "move"})
	await until(func(): return false, 1.0)
	ok(TableState.cell_of(host.state.token(int(ac.id))) == Vector2i(9, 7), "GM refuses moving someone else's token")

	# attack by intent (the acolyte reacts on its own)
	var ws: Array = client.cmb().profile(client.state.token(pid)).weapons
	for i in ws.size():
		if not ws[i].ranged:
			client.weapon_choice[pid] = i
			break
	var ap0 := int(host.state.token(pid).ap)
	client.attack(client.state.token(pid), client.state.token(int(ac.id)), "light")
	ok(await until(func(): return int(host.state.token(pid).ap) == ap0 - 1), "GM: the player's attack resolved (1 AP)")
	# the host rolled the attack: the same dice (with their values) land on the player's table
	ok(await until(func(): return client.dice3d.live_dice().any(func(d): return int(d.get_meta("sides")) == 20 and int(d.get_meta("value", 0)) > 0), 10.0), "player sees the host's dice land (d20 with its value)")

	# the acolyte attacks the player: the Dodge / Block question goes to the player's PC
	client._end_turn()
	ok(await until(func(): return host.cmb().current_id() == int(ac.id)), "player ended their turn")
	var done := [false]
	var run := func():
		await host.attack(host.state.token(int(ac.id)), host.state.token(pid), "light")
		done[0] = true
	run.call()
	ok(await until(func(): return client.modal != null, 10.0), "player gets the reaction prompt")
	await shot("3_player_prompt", client)
	client.choice_made.emit("dodge")
	ok(await until(func(): return done[0], 10.0), "GM: the attack resolved with the player's answer")
	var dodged: bool = host.state.roll_log.slice(-4).any(func(e): return "Dodges" in str(e.text))
	ok(dodged, "the player's Dodge was used")

	# hidden tokens never reach the player
	host.state.token(int(ac.id)).hidden = true
	ok(await until(func(): return client.state.token(int(ac.id)).is_empty()), "a hidden token is not sent to the player")
	host.state.token(int(ac.id)).hidden = false

	# the player drops and rejoins: same character
	client.net.link.close()
	ok(await until(func(): return host.net.peers.is_empty(), 10.0), "GM sees the player leave")
	client.queue_free()
	await frames(3)
	client = load("res://ui/table/table.tscn").instantiate()
	root.add_child(client)
	ok(await until(func(): return client.my_tokens.has(pid), 20.0), "rejoining gives the same character back")
	ok(host.state.tokens.filter(func(t): return t.kind == "pc").size() == 1, "no duplicate character on rejoin")

	# whispers: player -> GM and GM -> player, never in the shared log
	client._refresh_chat_to()
	client.chat_to.select(client.chat_to.get_item_index(1))
	client._submit_line("secret plan")
	ok(await until(func(): return host.whispers.any(func(e): return "secret plan" in str(e.text))), "the GM gets the player's whisper")
	ok(not host.state.roll_log.any(func(e): return "secret plan" in str(e.text)), "the whisper is not in the table log")
	var peer: int = host.net.peers.keys()[0]
	host.net.whisper(peer, "psst, a trap")
	ok(await until(func(): return client.whispers.any(func(e): return "psst" in str(e.text))), "the player gets the GM's whisper")
	await until(func(): return false, 0.6)
	ok(client.whispers.any(func(e): return "secret plan" in str(e.text)), "the player still sees their own whisper after snapshots")
	await shot("4b_whispers", client)

	# a trade between the player's character and the GM's character
	var gm_file := ProjectSettings.globalize_path("res://saves/net-test-gm.json")
	DirAccess.copy_absolute(src, gm_file)
	var gpc: Dictionary = host.add_character_file(gm_file)
	await until(func(): return not client.state.token(int(gpc.id)).is_empty())
	client.trade_open(pid, int(gpc.id))
	ok(await until(func(): return client.state.trades.size() == 1), "the player opened a trade and sees it")
	var tr_id := int(client.state.trades[0].id)
	var clim0: int = host.characters[pid].clim
	client.trade_offer(tr_id, pid, 100, {})
	ok(await until(func(): return int(host.state.trades[0].give[str(pid)].clim) == 100), "the player's offer reached the GM")
	await shot("4c_trade", client)
	host.trade_accept(tr_id, int(gpc.id), true)
	client.trade_accept(tr_id, pid, true)
	ok(await until(func(): return host.state.trades.is_empty()), "both accepted: trade done")
	ok(host.characters[pid].clim == clim0 - 100, "the player's character paid 100 Clim")
	var saved = JSON.parse_string(FileAccess.get_file_as_string(player_file))
	ok(await until(func(): return int(JSON.parse_string(FileAccess.get_file_as_string(player_file)).get("clim", 0)) == clim0 - 100), "the player's own sheet file was updated")
	DirAccess.remove_absolute(gm_file)

	# the GM drops and reopens the same room
	var key: String = host.net.link.key
	host.net.link.close()
	await until(func(): return false, 1.5)
	host.net.start_host(code, key)
	ok(await until(func(): return host.net.link.open, 15.0), "GM reopens the same room")
	ok(await until(func(): return host.net.peers.size() == 1, 15.0), "the player is still there after the GM's drop")
	await shot("4_after_rejoin", client)
	DirAccess.remove_absolute(player_file)
	# a relay that can't be reached: the player is told, nothing hangs
	var dead := NetLink.new()
	root.add_child(dead)
	dead.relay = "http://127.0.0.1:9"
	var why := [""]
	dead.ended.connect(func(r): why[0] = r)
	dead.join("ABCDEF")
	ok(await until(func(): return why[0] != "", 20.0) and "Couldn't connect" in str(why[0]) or "didn't answer" in str(why[0]), "an unreachable relay says so: %s" % why[0])
	dead.queue_free()
	print("net capture: %d failed" % fails)
	quit(1 if fails else 0)
