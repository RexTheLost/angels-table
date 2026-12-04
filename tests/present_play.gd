extends "res://tests/present_creator.gd"
## Presentation clips of play, with the same drawn pointer and real mouse / key input as
## present_creator.gd. The GM's table runs hidden in the same process (through the live relay);
## the clip shows the player's screen.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --write-movie <out.avi> --fixed-fps 30
##       --script res://tests/present_play.gd -- <shots_dir> <segment>
## Segments: join (menu -> Play online -> room code + character -> the table), loadchar (the GM
## adds a premade character from its file), round (one round of a fight as the player).
## Prints "CLIP_START <frame>" where the clip begins (the set-up before it is cut off).

var host: Node3D
var client: Node3D
var session: Node


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		segment = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()
	create_timer(240.0).timeout.connect(func(): print("present: timed out"); quit(1))


func clip_start() -> void:
	print("CLIP_START %d" % Engine.get_process_frames())


func until(cond: Callable, secs := 20.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


## Screen point of a map square on the given table.
func cell_screen(t: Node3D, c: Vector2i) -> Vector2:
	return t.cam.unproject_position(t.map_root.global_transform * Vector3(c.x + 0.5, 0, c.y + 0.5))


func click_cell(t: Node3D, c: Vector2i, after := 0.6) -> void:
	await glide_to(cell_screen(t, c), 0.7)
	await hold(0.25)
	await pulse()
	await hold(after)


func view(t: Node3D, c: Vector2i, dist := 17.0) -> void:
	t.pitch = 0.92
	t.yaw = -0.35
	t.dist = dist
	t.cam_pivot.global_position = t.map_root.global_transform * Vector3(c.x + 0.5, 0, c.y + 0.5)
	t._update_camera()


func _hide(t: Node3D) -> void:
	t.visible = false
	t.ui.visible = false
	# the hidden GM table shares the window: it must not take the player's clicks too
	t.set_process_unhandled_input(false)
	t.set_process_input(false)


## The GM: a hidden table hosting a room, with a forest map and two enemies.
func make_host() -> bool:
	session.mode = "host"
	session.code = ""
	host = load("res://ui/table/table.tscn").instantiate()
	root.add_child(host)
	if not await until(func(): return host.net.link.open, 30.0):
		push_warning("room didn't open")
		return false
	host.state.map = MapGen.build("forest", 30, 22, 0.45, 12, host.prop_catalog())
	host._rebuild_map()
	var a: Dictionary = host.add_monster("hobgoblin-fighter")
	var b2: Dictionary = host.add_monster("acolyte")
	var ca: Vector2i = host.state.free_cell_near(Vector2i(17, 11))
	a.cell = [ca.x, ca.y]
	var cb: Vector2i = host.state.free_cell_near(Vector2i(19, 13))
	b2.cell = [cb.x, cb.y]
	host._rebuild_tokens()
	host._select(-1)
	_hide(host)
	return true


## The player's table joins by code with Rhea (done behind the scenes for the round clip).
func join_quietly() -> void:
	session.mode = "join"
	session.code = host.net.link.code
	session.sheet_path = ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	client = load("res://ui/table/table.tscn").instantiate()
	root.add_child(client)
	current_scene = client
	await until(func(): return not client.my_tokens.is_empty(), 30.0)
	client.cam.make_current()


func pc_cell_host() -> Vector2i:
	for t in host.state.tokens:
		if str(t.kind) == "pc":
			return TableState.cell_of(t)
	return Vector2i(5, 11)


func _run() -> void:
	session = root.get_node("Session")
	_make_pointer()
	pointer.visible = false
	match segment:
		"join":
			if not await make_host():
				quit(1)
				return
			var menu: Control = load("res://ui/menu/menu.tscn").instantiate()
			root.add_child(menu)
			current_scene = menu
			ui = menu
			mouse = Vector2(1250, 760)
			pointer.position = mouse
			await hold(0.3)
			clip_start()
			pointer.visible = true
			await hold(1.2)
			var po := button("Play online")
			await glide_to(centre(po), 0.9)
			await hold(0.5)
			await pulse()
			await until(func(): return current_scene != menu and current_scene != null, 5.0)
			ui = current_scene
			await hold(1.2)
			await still("20_lobby")
			var code_edit: LineEdit = ui.code_edit
			await clear_field(code_edit)
			await type_into(code_edit, str(host.net.link.code), 0.5)
			await choose("Bring Rhea", 0.8)
			await still("21_lobby_filled")
			await click(button("Join"), 0.2)
			await until(func(): return current_scene != ui and current_scene != null, 5.0)
			client = current_scene
			ui = client.ui
			client.cam.make_current()
			await until(func(): return not client.my_tokens.is_empty(), 30.0)
			await hold(0.4)
			var pc: Dictionary = client.state.token(int(client.my_tokens[0]))
			client.centre_on(TableState.cell_of(pc))
			await hold(1.8)
			await still("22_joined")
			await glide_to(cell_screen(client, TableState.cell_of(pc)), 0.8)
			await pulse()
			await hold(2.0)
			await still("23_joined_selected")
			await hold(0.6)
		"loadchar":
			# the GM's own table (offline), a village map, then Tokens -> Character… -> the file
			session.mode = ""
			host = load("res://ui/table/table.tscn").instantiate()
			root.add_child(host)
			current_scene = host
			await hold(0.2)
			host.state.map = MapGen.build("village", 30, 22, 0.5, 5, host.prop_catalog())
			host._rebuild_map()
			view(host, Vector2i(8, 11), 19.0)
			ui = host.ui
			mouse = Vector2(900, 600)
			pointer.position = mouse
			await hold(0.5)
			clip_start()
			pointer.visible = true
			await hold(1.0)
			await click(button("Tokens"), 0.8)
			await click(button("Character…"), 1.0)
			var fd: FileDialog = null
			for w in host.find_children("*", "FileDialog", true, false):
				if (w as Window).visible:
					fd = w
			if fd:
				_pointer_into(fd)
				await hold(0.6)
				await still("24_load_dialog")
				await pick_file(fd, "rhea-unvale.json")
				await hold(0.5)
				var ok_b: Button = fd.get_ok_button()
				await glide_to(centre(ok_b), 0.6)
				await hold(0.2)
				_pointer_out()
				await pulse()
				await hold(0.3)
				if is_instance_valid(fd) and fd.visible:
					fd.file_selected.emit(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
			await hold(1.6)
			await still("25_char_loaded")
			await glide_to(Vector2(1000, 520), 0.8)
			await hold(1.5)
		"round":
			if not await make_host():
				quit(1)
				return
			await join_quietly()
			var pid := int(client.my_tokens[0])
			var hp_tok: Dictionary = host.state.token(pid)
			hp_tok.cell = [12, 11]
			var foe: Dictionary = {}
			for t in host.state.tokens:
				if str(t.get("monster", "")) == "hobgoblin-fighter":
					foe = t
			host._rebuild_tokens()
			host.start_combat([], pid)
			host.begin_round()
			await until(func(): return client.cmb().active() and client.cmb().current_id() == pid, 15.0)
			ui = client.ui
			view(client, Vector2i(15, 11), 15.0)
			client.close_drawer()
			# her Light Sword in hand (not the bow)
			var ws: Array = client.cmb().profile(client.state.token(pid)).weapons
			for i in ws.size():
				if "Sword" in str(ws[i].get("name", "")):
					client.weapon_choice[pid] = i
					host.weapon_choice[pid] = i
			client._select(pid)
			mouse = Vector2(1100, 700)
			pointer.position = mouse
			await hold(4.0)      # the initiative dice settle
			await hold(0.5)
			clip_start()
			pointer.visible = true
			await hold(1.0)
			# select Rhea, see her reach, walk up to the hobgoblin
			await click_cell(client, TableState.cell_of(client.state.token(pid)), 1.0)
			await still("26_round_reach")
			var fc := TableState.cell_of(client.state.token(int(foe.id)))
			var dest := Vector2i(-1, -1)
			var best := 999
			for c in client.reach:
				var d: int = maxi(absi(c.x - fc.x), absi(c.y - fc.y))
				if d == 1 and client.state.token_at(c).is_empty() and int(client.reach[c].cost) < best:
					best = int(client.reach[c].cost)
					dest = c
			if dest.x >= 0:
				await click_cell(client, dest, 0.3)
				await until(func(): return TableState.cell_of(client.state.token(pid)) == dest and not client.moving, 10.0)
			await until(func(): return not host.moving and not host.busy and not client.moving, 10.0)
			await hold(0.8)
			# a Light attack: the button, then the target
			for i in 2:
				await until(func(): return not host.moving and not host.busy and host.modal == null, 10.0)
				client._select(pid)
				await hold(0.3)
				var lb := action_button("Light (")
				if lb == null or lb.disabled or int(client.state.token(pid).ap) < 1:
					break
				var ap0 := int(client.state.token(pid).ap)
				await click(lb, 0.5)
				await click_cell(client, TableState.cell_of(client.state.token(int(foe.id))), 0.2)
				await until(func(): return int(client.state.token(pid).ap) < ap0, 10.0)
				await hold(2.6)
				if i == 0:
					await still("27_round_attack")
				if not client.cmb().alive(client.state.token(int(foe.id))):
					break
			# hand over: End my turn
			await until(func(): return not host.moving and not host.busy and host.modal == null, 10.0)
			client._select(pid)
			await hold(0.5)
			await click(button("End my turn"), 0.5)
			await until(func(): return host.cmb().current_id() != pid, 10.0)
			# the GM's enemies act (the game picks); the player answers the Dodge / Block question
			var guard := 0
			while host.cmb().active() and host.cmb().current_id() != pid and guard < 4:
				guard += 1
				var t: Dictionary = host.state.token(int(host.cmb().current_id()))
				var opts: Array = host.ai_gm.enemy_options(t)
				var pick := 0
				for k in opts.size():
					if int(opts[k].get("target", -1)) == pid and str(opts[k].get("kind", "")) == "light":
						pick = k
						break
				var done := [false]
				var go := func():
					await host.ai_gm.do_enemy(t, opts[pick])
					done[0] = true
				go.call()
				while not done[0]:
					if client.modal != null and is_instance_valid(client.modal):
						await hold(0.9)
						await still("28_round_dodge")
						var dodge: Button = null
						for bb in client.modal.find_children("*", "Button", true, false):
							if str(bb.text).begins_with("Dodge"):
								dodge = bb
						if dodge:
							await click(dodge, 0.3)
						if client.modal != null and is_instance_valid(client.modal):
							client.choice_made.emit("dodge")
						await hold(0.3)
					await process_frame
				await hold(1.0)
			await until(func(): return host.cmb().current_id() == pid, 10.0)
			await hold(1.0)
			client._select(pid)
			await hold(1.6)
			await still("29_round_two")
			await hold(0.8)
	if host and host.net:
		host.net.link.close()
	if client and client.net:
		client.net.link.close()
	quit(0)


## Click a file in the dialog's list (a Tree or an ItemList, whichever this Godot uses).
func pick_file(fd: FileDialog, file: String) -> void:
	for tr in fd.find_children("*", "Tree", true, false):
		var it: TreeItem = (tr as Tree).get_root()
		while it:
			if it.get_text(0) == file:
				var r: Rect2 = (tr as Tree).get_item_area_rect(it)
				var p: Vector2 = (tr as Tree).get_global_rect().position + r.get_center() + Vector2(fd.position)
				await glide_to(p, 0.7)
				await hold(0.2)
				await pulse()
				it.select(0)
				return
			it = it.get_next_in_tree()
	for il in fd.find_children("*", "ItemList", true, false):
		var l := il as ItemList
		for i in l.item_count:
			if l.get_item_text(i) == file:
				var p: Vector2 = l.get_global_rect().position + l.get_item_rect(i).get_center() + Vector2(fd.position)
				await glide_to(p, 0.7)
				await hold(0.2)
				await pulse()
				if l.get_selected_items().is_empty():
					l.select(i)
					l.item_selected.emit(i)
				return
	push_warning("no file " + file)


## A plain button (not a dropdown) whose text starts with `text`.
func action_button(text: String) -> Button:
	for c in controls("Button"):
		if not (c is OptionButton) and not (c is MenuButton) and str((c as Button).text).strip_edges().begins_with(text):
			return c
	push_warning("no action button " + text)
	return null
