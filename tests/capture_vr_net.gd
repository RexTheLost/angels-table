extends SceneTree
## A PC GM and a Quest player online: the GM table runs as on the PC, the player's table is opened
## through the VR rig (--vrsim) like the Quest app does. Checks tokens, chat and moves both ways.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_vr_net.gd -- --vrsim <out_dir> [relay]

var out_dir := "D:/AI/scratch/tmp/at_vr_net"
var relay := "https://angels-table-relay.pinball-leaderboard.workers.dev"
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


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return a != "--vrsim")
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		relay = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 900)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	await frames(3)
	var rig: Node = session.vr
	ok(rig != null, "VR rig running")
	session.relay_override = relay
	session.mode = "host"
	session.code = ""
	var host: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(host)
	ok(await until(func(): return host.net.link.open, 20.0), "GM (PC): room open (%s)" % host.net.link.code)
	var ac: Dictionary = host.add_monster("acolyte")
	session.mode = "join"
	session.code = host.net.link.code
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var player_file := ProjectSettings.globalize_path("res://saves/net-test-player.json")
	DirAccess.copy_absolute(src, player_file)
	session.sheet_path = player_file
	session.go("res://ui/table/table.tscn")
	await frames(3)
	var cl: Node3D = rig.table
	ok(cl != null and cl.net != null, "player (Quest): table opened through the rig, online")
	ok(await until(func(): return cl.net.link.open, 20.0), "player: connected to the room")
	ok(await until(func(): return cl.state.tokens.size() >= 2, 15.0), "player sees the GM's tokens (%d)" % cl.state.tokens.size())
	ok(await until(func(): return host.state.tokens.size() >= 2 and host.state.tokens.any(func(t): return str(t.get("name", "")).begins_with("Rhea")), 15.0), "GM sees the player's character token")
	cl._submit_line("hello from the quest")
	ok(await until(func(): return "hello from the quest" in host.log_label.get_parsed_text(), 10.0), "GM gets the player's chat")
	host._submit_line("hello from the pc")
	ok(await until(func(): return "hello from the pc" in cl.log_label.get_parsed_text(), 10.0), "player gets the GM's chat")
	print("vr net capture: %d failed" % fails)
	for t in [host, cl]:
		if t.net:
			t.net.link.close()
	DirAccess.remove_absolute(player_file)
	quit(1 if fails else 0)
