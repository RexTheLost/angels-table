extends SceneTree
## Quest VR in --vrsim: menu screen, table panels, laser clicks on panels and squares, grabbing a
## token, the VR keyboard, throwing a die from the tray, two-hand map zoom, wrist buttons,
## dialogs in front of you, passthrough. Saves screenshots from the head and two outside angles.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_vr.gd -- --vrsim <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_vr"
var fails := 0
var rig: VrRig


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func until(cond: Callable, secs := 8.0) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 > secs * 1000:
			return false
		await process_frame
	return true


func shot(name: String) -> void:
	await frames(4)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


## Head view plus two outside views (behind-high overview, side).
func shots3(name: String) -> void:
	await shot(name + "_head")
	var head: Camera3D = rig.head
	for v in [["over", Vector3(0, 2.4, 1.6), Vector3(0, 0.8, -0.7)], ["side", Vector3(2.2, 1.4, -0.5), Vector3(0, 0.9, -0.5)]]:
		var c := Camera3D.new()
		c.fov = 70
		root.add_child(c)
		c.global_position = v[1]
		c.look_at(v[2])
		c.current = true
		await shot("%s_%s" % [name, v[0]])
		c.queue_free()
	head.current = true
	await frames(2)


## Points a hand's laser at a world point (hand stays where it is).
func aim(side: String, at: Vector3, from := Vector3.INF) -> void:
	var h: Node3D = rig.hands[side]
	if from != Vector3.INF:
		h.global_position = from
	h.global_transform = Transform3D(Basis.looking_at(at - h.global_position, Vector3.UP), h.global_position)


func panel_point(p: VrPanel, px: Vector2) -> Vector3:
	var uv := (px - p.crop.position) / p.crop.size
	var sz := p.size_m()
	return p.global_transform * Vector3((uv.x - 0.5) * sz.x, (0.5 - uv.y) * sz.y, 0)


## The VrPanel showing a Control, and the control's centre pixel.
func panel_for(c: Control) -> VrPanel:
	var px := c.get_global_rect().get_center()
	for k in rig.panels:
		var p: VrPanel = rig.panels[k]
		if p.visible and p.crop.has_point(px):
			if p.modal:
				return p
	for k in rig.panels:
		var p: VrPanel = rig.panels[k]
		if p.visible and p.crop.has_point(px):
			return p
	return null


func press(side: String, b: String, on: bool) -> void:
	var st: Dictionary = rig._sim_in[side].duplicate()
	st[b] = on
	rig.sim_input(side, st)


func click(side: String, at: Vector3) -> void:
	aim(side, at)
	await frames(2)
	var tg: Dictionary = rig._target[side]
	print("   click target: ", tg.get("kind", "none"), " ", tg.get("cell", ""), " ", (tg.panel as VrPanel).key if tg.has("panel") else "")
	press(side, "trigger", true)
	await frames(2)
	press(side, "trigger", false)
	await frames(3)


func click_control(c: Control, side := "right") -> bool:
	var p := panel_for(c)
	if p == null:
		return false
	await click(side, panel_point(p, c.get_global_rect().get_center()))
	return true


func cell_world(t: Node3D, c: Vector2i) -> Vector3:
	return t.map_root.global_transform * Vector3(c.x + 0.5, 0, c.y + 0.5)


func find_button(n: Node, text: String) -> Button:
	for b in n.find_children("*", "Button", true, false):
		if (b as Button).text == text and (b as Button).is_visible_in_tree():
			return b
	return null


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return a != "--vrsim")
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1600, 1000)
	_run.call_deferred()


func _run() -> void:
	var session: Node = root.get_node("Session")
	session.settings.erase("vr")
	await frames(3)
	rig = session.vr
	ok(rig != null and rig.sim, "--vrsim starts the VR rig")
	if rig == null:
		quit(1)
		return
	rig.relayout()
	session.go("res://ui/menu/menu.tscn")
	await frames(6)
	ok(rig.panels.has("screen"), "the main menu shows as one big screen")
	await shot("1_menu")
	var open := find_button(rig.scene, "Open the table")
	ok(open != null and await click_control(open), "laser at 'Open the table'")
	ok(await until(func(): return rig.table != null), "trigger click opened the table")
	var t: Node3D = rig.table
	await frames(6)
	var kinds := {}
	for k in rig.panels:
		kinds[k] = (rig.panels[k] as VrPanel).crop
	ok(rig.panels.size() >= 3, "the table UI shows as separate panels (%d: %s)" % [rig.panels.size(), kinds.keys()])
	ok(absf(t.map_root.global_position.y - (VrRoom.TABLE_TOP.y + 0.004)) < 0.01 and rig.map_scale < 0.08, "the map sits on the table as miniatures (scale %.3f)" % rig.map_scale)
	var a: Dictionary = t.add_monster("acolyte", "party")
	t.add_monster("drake")
	await frames(4)
	await shots3("2_table")

	# laser: select a token, then move it to a square
	var start := TableState.cell_of(a)
	rig.hands.right.global_position = Vector3(0.2, 1.0, -0.15)
	await click("right", cell_world(t, start))
	ok(t.selected == int(a.id), "trigger on a token selects it")
	var dest := Vector2i(-1, -1)
	for c in t.reach:
		if c != start and (c - start).length() >= 2 and t.state.token_at(c).is_empty():
			dest = c
			break
	await click("right", cell_world(t, dest))
	await until(func(): return not t.moving, 5.0)
	ok(TableState.cell_of(t.state.token(int(a.id))) == dest, "trigger on a highlighted square moves it (%s -> %s)" % [start, dest])

	# grip: pick the token up and drop it on another square
	start = dest
	t._select(int(a.id))
	await frames(2)
	var dest2 := Vector2i(-1, -1)
	for c in t.reach:
		if c != start and (c - start).length() >= 2 and t.state.token_at(c).is_empty():
			dest2 = c
			break
	aim("right", cell_world(t, start))
	await frames(2)
	press("right", "grip", true)
	await frames(2)
	ok(rig._grab.has("right") and rig._grab.right.kind == "token", "grip on a token picks it up")
	aim("right", cell_world(t, dest2))
	await frames(3)
	await shot("3_token_held")
	press("right", "grip", false)
	await frames(2)
	await until(func(): return not t.moving, 5.0)
	print("   held token drop: node at ", (t.token_nodes[int(a.id)] as Node3D).global_position, " selected ", t.selected)
	ok(TableState.cell_of(t.state.token(int(a.id))) == dest2, "dropping it on a square moves it there (%s)" % dest2)

	# panels: GM tools button in the top bar
	var gmb: Button = t.ui.get_child(0).find_child("GmButton", true, false)
	print("   GmButton rect ", gmb.get_global_rect())
	for k in rig.panels:
		print("   panel ", k, " crop ", rig.panels[k].crop, " at ", rig.panels[k].global_position)
	ok(await click_control(gmb), "laser on the top bar's GM tools")
	await frames(4)
	ok(t.gm.panel != null and t.gm.panel.visible and panel_for(t.gm.panel) != null, "GM tools opened as their own panel")
	await shots3("4_gm_tools")
	t.gm.toggle()
	await frames(3)

	# keyboard: open the Rolls drawer, click the roll box, type 1d6, Enter
	t.open_drawer("rolls")
	await frames(4)
	ok(await click_control(t.roll_input), "laser on the roll box")
	await frames(3)
	ok(rig.keyboard.visible, "the VR keyboard pops up for a text box")
	await shot("5_keyboard")
	for ch in ["1", "d", "6"]:
		var kb := find_button(rig.kb_ui, ch)
		await click("right", panel_point(rig.keyboard, kb.get_global_rect().get_center()))
	await click("right", panel_point(rig.keyboard, find_button(rig.kb_ui, "Enter").get_global_rect().get_center()))
	await frames(3)
	ok("rolled 1d6" in t.log_label.get_parsed_text(), "typing 1d6 + Enter on the VR keyboard rolls it")
	rig.ui_vp.gui_release_focus()
	await frames(3)

	# dice tray: grab a handful one die after another (d6, d6, d20), then throw them as one roll
	var landed := []      # [instance id, value, face, tag text, tag above]
	t.dice3d.settled.connect(func(d, v):
		var tg: Label3D = d.get_node_or_null("Result")
		landed.append([d.get_instance_id(), v, t.dice3d.shown_value(d), tg.text if tg else "", tg != null and tg.global_position.y > d.global_position.y]))
	var first6: RigidBody3D = rig._tray_slots.get(6)
	ok(first6 != null, "the dice tray has a d6")
	rig.hands.right.global_position = first6.global_position + Vector3(0, 0.12, 0.15)
	aim("right", first6.global_position)
	await frames(8)      # hold still (the jump into place would read as a swing)
	press("right", "grip", true)
	await frames(2)
	press("right", "grip", false)      # a gentle release: it stays in the hand
	await frames(3)
	ok(rig._held_dice().size() == 1, "grip on a d6 takes it; letting go gently keeps it in the hand")
	var second6: RigidBody3D = rig._tray_slots.get(6)
	ok(second6 != null and second6 != first6, "the tray refills so you can take another d6")
	await click("right", second6.global_position)
	var d20: RigidBody3D = rig._tray_slots.get(20)
	await click("right", d20.global_position)
	ok(rig._held_dice().size() == 3, "trigger at more dice adds them to the handful (3)")
	await shot("6a_handful")
	press("right", "grip", true)
	await frames(2)
	for i in 6:
		rig.hands.right.global_position += Vector3(0, 0.01, -0.03)
		await frames(1)
	press("right", "grip", false)
	await frames(2)
	ok(rig._held_dice().is_empty(), "a swing and let go throws the whole handful")
	var ids := [first6.get_instance_id(), second6.get_instance_id(), d20.get_instance_id()]
	ok(await until(func(): return ids.all(func(id): return landed.any(func(x): return x[0] == id)), 12.0), "all three land")
	var rows: Array = landed.filter(func(x): return ids.has(x[0]))
	ok(rows.size() == 3 and rows.all(func(x): return x[1] == x[2]), "each shows its rolled value (%s)" % str(rows.map(func(x): return [x[1], x[2]])))
	ok("rolled 1d20+2d6" in t.log_label.get_parsed_text() or "rolled 2d6+1d20" in t.log_label.get_parsed_text(), "logged as one roll")
	ok(rows.size() == 3 and rows.all(func(x): return x[3] == str(x[1]) and x[4]), "each landed die shows its number above it")
	await shots3("6_dice_thrown")
	# A tosses what you hold; B puts it back
	await click("right", rig._tray_slots.get(4).global_position)
	rig.sim_input("right", {"ax_button": true})
	await frames(2)
	rig.sim_input("right", {})
	await frames(2)
	ok(rig._held_dice().is_empty() and "rolled 1d4" in t.log_label.get_parsed_text(), "A tosses the dice in your hand")
	await click("right", rig._tray_slots.get(8).global_position)
	rig.sim_input("right", {"by_button": true})
	await frames(2)
	rig.sim_input("right", {})
	await frames(2)
	ok(rig._held_dice().is_empty() and not "rolled 1d8" in t.log_label.get_parsed_text(), "B puts them back without rolling")

	# two hands: grab empty air over the map and pull apart
	var s0: float = rig.map_scale
	var mc := cell_world(t, Vector2i(1, 1))
	rig.hands.left.global_position = Vector3(-0.15, 1.0, -0.2)
	rig.hands.right.global_position = Vector3(0.15, 1.0, -0.2)
	aim("left", cell_world(t, Vector2i(t.state.map.width / 2 - 3, t.state.map.height - 2)))
	aim("right", cell_world(t, Vector2i(t.state.map.width / 2 + 3, t.state.map.height - 2)))
	await frames(2)
	press("left", "grip", true)
	press("right", "grip", true)
	await frames(2)
	print("   two-hand grab: ", rig._grab.get("left", {}).get("kind", "-"), " / ", rig._grab.get("right", {}).get("kind", "-"))
	rig.hands.left.global_position += Vector3(-0.15, 0, 0)
	rig.hands.right.global_position += Vector3(0.15, 0, 0)
	await frames(3)
	press("left", "grip", false)
	press("right", "grip", false)
	await frames(2)
	ok(rig.map_scale > s0 * 1.8, "two-hand grab pulled apart zooms the map (%.3f -> %.3f)" % [s0, rig.map_scale])

	# the map stays on the table; the left stick walks you around it; right stick snap-turns
	ok(absf(t.map_root.global_position.y - (VrRoom.TABLE_TOP.y + 0.004)) < 0.01, "the zoomed map still lies on the table")
	var o0: Vector3 = rig.origin.global_position
	rig.sim_input("left", {"stick": Vector2(0, 1)})
	await frames(20)
	rig.sim_input("left", {})
	await frames(2)
	var moved: Vector3 = rig.origin.global_position - o0
	ok(moved.length() > 0.1 and absf(moved.y) < 0.001, "left stick walks you (%.2f m)" % moved.length())
	var yaw0: float = rig.origin.global_rotation.y
	aim("right", rig.hands.right.global_position + Vector3(0, -1, 0.3))     # not at a panel
	await frames(2)
	rig.sim_input("right", {"stick": Vector2(1, 0)})
	await frames(3)
	rig.sim_input("right", {})
	await frames(2)
	ok(absf(absf(angle_difference(yaw0, rig.origin.global_rotation.y)) - deg_to_rad(30)) < 0.01, "right stick snap-turns 30 degrees")
	rig.origin.global_transform = Transform3D()
	await frames(2)
	# one-hand grip on the map doesn't drag it off the table
	var mc0: Vector3 = rig.map_center
	rig.hands.right.global_position = Vector3(0.15, 1.0, -0.2)
	aim("right", cell_world(t, Vector2i(1, 1)))
	await frames(2)
	press("right", "grip", true)
	await frames(2)
	rig.hands.right.global_position += Vector3(0, 0.3, 0.2)
	await frames(3)
	press("right", "grip", false)
	await frames(2)
	ok(rig.map_center.distance_to(mc0) < 0.001, "a one-hand grip doesn't move the map")

	# wrist: Life size, then Tabletop
	rig.hands.left.global_transform = Transform3D(Basis(Vector3.RIGHT, deg_to_rad(30)), Vector3(-0.15, 0.95, -0.25))
	rig.hands.right.global_position = Vector3(0.15, 1.05, -0.1)
	await frames(2)
	await shot("7_wrist")
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.life.get_global_rect().get_center()))
	ok(is_equal_approx(rig.map_scale, VrRig.LIFE), "wrist 'Life size' puts you among life-size tokens")
	await frames(3)
	await shots3("8_life_size")
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.tabletop.get_global_rect().get_center()))
	ok(rig.map_scale < 0.08, "wrist 'Tabletop' brings the miniatures back")
	# smooth turning: switch it on and set the speed with the slider
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.turn.get_global_rect().get_center()))
	ok(rig.turn_mode == "smooth", "wrist switches to smooth turning")
	var sl: HSlider = rig.wrist_ui.speed
	var sr: Rect2 = sl.get_global_rect()
	await click("right", panel_point(rig.wrist, Vector2(sr.position.x + sr.size.x * 0.9, sr.get_center().y)))
	print("   slider rect ", sr, " value ", sl.value, " editable ", sl.editable)
	ok(rig.turn_speed > 180.0, "the speed slider sets the turn speed (%d deg/s)" % int(rig.turn_speed))
	await shot("7b_wrist_turn")
	var y0: float = rig.origin.global_rotation.y
	var spd: float = rig.turn_speed
	aim("right", rig.hands.right.global_position + Vector3(0, -1, 0.3))
	await frames(2)
	var t0 := Time.get_ticks_msec()
	rig.sim_input("right", {"stick": Vector2(1, 0)})
	await frames(30)
	rig.sim_input("right", {})
	var secs := (Time.get_ticks_msec() - t0) / 1000.0
	await frames(2)
	var turned := absf(angle_difference(y0, rig.origin.global_rotation.y))
	ok(turned > deg_to_rad(spd) * secs * 0.5 and turned < deg_to_rad(spd) * secs * 1.5 + 0.1, "the right stick turns smoothly at that speed (%.0f deg in %.2f s)" % [rad_to_deg(turned), secs])
	rig.origin.global_transform = Transform3D()
	rig.turn_mode = "snap"
	await frames(2)

	# a dialog opens in front of you
	t._start_combat_dialog()
	await frames(4)
	var modal_p: VrPanel = null
	for k in rig.panels:
		if (rig.panels[k] as VrPanel).modal:
			modal_p = rig.panels[k]
	var fwd: Vector3 = -rig.head.global_transform.basis.z
	ok(modal_p != null and (modal_p.global_position - rig.head.global_position).normalized().dot(fwd) > 0.7, "a dialog appears in front of you")
	await shot("9_dialog")
	t._close_modal()
	await frames(3)

	# table screens layout, passthrough
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.layout.get_global_rect().get_center()))
	ok(rig.layout == "screens", "wrist switches to table screens")
	await frames(3)
	await shots3("10_screens")
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.room.get_global_rect().get_center()))
	ok(rig.passthrough and not rig.room.walls.visible, "wrist switches to passthrough (room hidden)")
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.room.get_global_rect().get_center()))
	await click("right", panel_point(rig.wrist, rig.wrist_ui.buttons.layout.get_global_rect().get_center()))
	session.settings.erase("vr")
	session.save_settings()
	print("vr capture: %d failed" % fails)
	quit(1 if fails else 0)
