extends SceneTree
## The AI GM on Quest (--vrsim): a campaign table in VR, the Story tab as a floating panel, the
## action typed on the VR keyboard, the AI's narration and check, the check rolled with the laser.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_vr_ai.gd -- --vrsim <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_vr_ai"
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
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-vrai")
	var c := Campaign.create("VR AI Test", test_root)
	c.start_session()
	c.settings.ai = {"enabled": true, "mode": "full", "tone": "heroic", "provider": "script", "url": "", "model": "x", "outline": "", "enemies": false}
	session.campaign = c
	session.mode = ""
	session.go("res://ui/table/table.tscn")
	await frames(6)
	var t: Node3D = rig.table
	ok(t != null, "campaign table opens in VR")
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var pc_path := ProjectSettings.globalize_path("res://saves/test-vrai-rhea.json")
	DirAccess.copy_absolute(src, pc_path)
	var pc: Dictionary = t.add_character_file(pc_path)
	t.ai_gm.llm.scripted = ['{"narration": "A raven lands on the table and stares at Rhea.", "actions": [{"type": "check", "who": "Rhea", "skill": "Insight", "dc": 15}]}']
	# open Campaign > Story with the laser
	rig.hands.right.global_position = Vector3(0.2, 1.0, -0.15)
	await frames(4)
	var cb: Button = t.ui.get_child(0).find_child("CampaignButton", true, false)
	ok(cb != null and await click_control(cb), "laser on the top bar's Campaign button")
	await frames(4)
	t.camp_ui.tab = "Story"
	t.camp_ui.refresh()
	await frames(4)
	var edit: LineEdit = null
	for e in t.camp_ui.body.find_children("*", "LineEdit", true, false):
		edit = e
	ok(edit != null and panel_for(edit) != null, "the Story tab shows as a VR panel with the action box")
	ok(await click_control(edit), "laser on the action box")
	await frames(3)
	ok(rig.keyboard.visible, "the VR keyboard pops up")
	for ch in ["l", "o", "o", "k"]:
		var kb := find_button(rig.kb_ui, ch)
		await click("right", panel_point(rig.keyboard, kb.get_global_rect().get_center()))
	await shots_one("1_typing")
	await click("right", panel_point(rig.keyboard, find_button(rig.kb_ui, "Enter").get_global_rect().get_center()))
	ok(await until(func(): return "A raven lands" in t.log_label.get_parsed_text(), 10.0), "typed in VR, declared, and the AI GM answered")
	ok(t.ai_gm.llm.calls.size() == 1 and "look" in str(t.ai_gm.llm.calls[0][-1].content), "the VR-typed action reached the model")
	await frames(4)
	t.camp_ui.refresh()
	await frames(4)
	var roll := find_button(t.camp_ui.body, "Roll")
	ok(roll != null and await click_control(roll), "laser on Roll for the check it asked for")
	ok(await until(func(): return "Insight check" in t.log_label.get_parsed_text(), 5.0), "the Insight check is rolled")
	await shots_one("2_after_roll")
	session.campaign = null
	DirAccess.remove_absolute(pc_path)
	print("vr ai capture: %d failed" % fails)
	quit(1 if fails else 0)


func shots_one(name: String) -> void:
	await shot(name)
