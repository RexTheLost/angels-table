extends SceneTree
## Phone-mode checks for: dropdowns that open on the release (a tap must not pick an item),
## long descriptions that expand on a tap, cut-off buttons that show their full text, and
## equipment dimmed when you lack the Clim.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_touchfix.gd -- --phone <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_touchfix"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func frames(n: int) -> void:
	for i in n:
		await process_frame


func shot(name: String) -> void:
	await frames(5)
	root.get_texture().get_image().save_png("%s/%s.png" % [out_dir, name])


func w(p: Vector2) -> Vector2:
	return root.get_final_transform() * p


## A finger tap the way Android sends it (Godot makes the mouse events from the touch).
func tap(p_layout: Vector2) -> void:
	var p := w(p_layout)
	for pressed in [true, false]:
		var t := InputEventScreenTouch.new()
		t.position = p
		t.pressed = pressed
		Input.parse_input_event(t)
		await frames(3)


func centre(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _initialize() -> void:
	var args: Array = Array(OS.get_cmdline_user_args()).filter(func(a): return a != "--phone")
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(2340, 1080)
	_run.call_deferred()


func _run() -> void:
	var cr: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(cr)
	await frames(4)
	var races: Array = cr.b.rd.get_list("primary_races")
	cr.b.set_race(races[1].primaryRaceId)   # Demon: a long description
	cr._rebuild()
	await frames(4)
	# a dropdown on the race page: one tap opens it and leaves the choice alone
	var opt: OptionButton = null
	for o in cr.content.find_children("*", "OptionButton", true, false):
		if o.is_visible_in_tree():
			opt = o
			break
	ok(opt != null, "race page has a dropdown")
	var before := opt.selected
	ok(opt.action_mode == BaseButton.ACTION_MODE_BUTTON_RELEASE, "dropdowns open on release")
	await tap(centre(opt))
	await frames(4)
	ok(opt.get_popup().visible, "a tap opens the list")
	ok(opt.selected == before, "the tap didn't pick an item (selected %d, was %d)" % [opt.selected, before])
	await shot("1_dropdown_open")
	# picking from the open list with a second tap works
	var pop := opt.get_popup()
	if pop.visible and pop.item_count > 1:
		var idx := 1 if before != 1 else 2
		var row_h := float(pop.size.y) / pop.item_count     # rows are even; margins are small
		var item_pos := Vector2(pop.position) + Vector2(pop.size.x * 0.4, row_h * (idx + 0.5))
		# popup coordinates are window pixels; tap() takes layout coordinates
		await tap(item_pos)
		await frames(4)
		print("picked ", opt.selected, " popup visible ", pop.visible)
		ok(not pop.visible and opt.selected == idx, "a second tap on an item picks it (%d)" % opt.selected)
	if pop.visible:
		pop.hide()

	# long description: cut, expands on tap
	var long_rt: RichTextLabel = null
	for r in cr.content.find_children("*", "RichTextLabel", true, false):
		if "tap for more" in r.text:
			long_rt = r
			break
	ok(long_rt != null, "a long description is cut with 'tap for more'")
	if long_rt:
		var h0 := long_rt.size.y
		await tap(centre(long_rt))
		await frames(4)
		ok(not "tap for more" in long_rt.text and long_rt.size.y > h0, "tapping it shows the full text (%d -> %d px)" % [h0, long_rt.size.y])
		await shot("2_description_open")

	# equipment: spend most of the Clim, expensive items dim
	cr._show_step(cr.STEPS.find("Equipment"))
	await frames(4)
	var pricey := ""
	for it in cr.b.rd.get_list("items"):
		var p := CharacterBuilder.leading_int(it.get("cost", ""))
		if p > 0 and p <= cr.b.clim_left() and p >= 1500 and cr.b.item_needs(it.itemId) == "":
			pricey = it.itemId
			break
	cr.b.items[pricey] = 1
	cr.item_filter = ""
	cr._rebuild()
	await frames(4)
	var dimmed := 0
	var dim_ok := true
	for r in cr.content.find_children("*", "RichTextLabel", true, false):
		if "Needs " in r.text and " Clim (" in r.text:
			dimmed += 1
			var card: Control = r.get_parent().get_parent()
			var plus: Button = null
			for bt in r.get_parent().find_children("*", "Button", false, false):
				if bt.text == " + ":
					plus = bt
			dim_ok = dim_ok and card.modulate.a < 0.9 and plus != null and plus.disabled
	for r in cr.content.find_children("*", "RichTextLabel", true, false):
		if " Clim (" in r.text:
			cr.scroll.scroll_vertical = int(r.get_global_rect().position.y - cr.content.get_global_rect().position.y) - 60
			break
	ok(dimmed > 0 and dim_ok, "items you can't afford are dimmed with + disabled (%d, %d Clim left)" % [dimmed, cr.b.clim_left()])
	await shot("3_equipment_clim")
	cr.queue_free()
	await frames(3)

	# 0.23: a button that would cut its text wraps it instead
	var b := Button.new()
	b.text = "A very long button label that cannot possibly fit in this narrow button"
	b.clip_text = true
	b.size = Vector2(160, 40)
	b.position = Vector2(100, 120)
	root.add_child(b)
	await frames(3)
	ok(not b.clip_text and b.autowrap_mode != TextServer.AUTOWRAP_OFF, "a cut-off button wraps its words instead")
	# a one-line status text ends in "…" and shows its whole text when tapped
	var l := Label.new()
	l.text = "A very long status line that cannot possibly fit in this narrow space at all"
	l.set_meta("one_line", true)
	l.clip_text = true
	l.mouse_filter = Control.MOUSE_FILTER_PASS
	l.size = Vector2(160, 30)
	l.position = Vector2(100, 300)
	root.add_child(l)
	await frames(3)
	await tap(Vector2(140, 315))
	await frames(4)
	var ht: HoverText = null
	for c in root.get_node("Session").get_children():
		if c is HoverText:
			ht = c
	ok(l.text_overrun_behavior == TextServer.OVERRUN_TRIM_ELLIPSIS and ht != null and ht._panel.visible and ht._label.text == l.text, "tapping a cut-off status line shows its full text")
	await shot("4_cut_button")
	print("touchfix capture: %d failed" % fails)
	quit(1 if fails else 0)
