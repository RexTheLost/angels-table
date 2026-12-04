extends SceneTree
## Presentation clips of character creation, with a drawn mouse pointer that glides to each
## control and presses it (real button presses / list picks, not values set behind the scenes).
## Record with Godot's Movie Maker on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --write-movie <out.avi> --fixed-fps 30
##       --script res://tests/present_creator.gd -- <shots_dir> <segment> [--sheetmaker]
## Segments: title, race, stats, breakthroughs, classes, proficiencies, skills, equipment, review, sheetmaker.
## Each segment saves stills of its best moments in <shots_dir>.

var out_dir := "D:/AI/scratch/tmp/present"
var segment := "race"
var ui
var b: CharacterBuilder
var pointer: Node2D
var shot_n := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	if args.size() > 1:
		segment = args[1]
	DirAccess.make_dir_recursive_absolute(out_dir)
	_run.call_deferred()
	# safety: a clip that goes wrong never runs on forever
	create_timer(90.0).timeout.connect(func(): print("present: timed out"); quit(1))


# ---------------------------------------------------------------- pointer

func _pointer_node() -> Node2D:
	var n := Node2D.new()
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(0, 26), Vector2(6.5, 20), Vector2(11, 30),
		Vector2(15, 28), Vector2(10.5, 18.5), Vector2(19, 18.5)])
	var shade := Polygon2D.new()
	shade.polygon = pts
	shade.color = Color(0, 0, 0, 0.3)
	shade.position = Vector2(2, 3)
	n.add_child(shade)
	var fill := Polygon2D.new()
	fill.polygon = pts
	fill.color = Color(0.08, 0.06, 0.05)
	n.add_child(fill)
	var edge := Line2D.new()
	var closed := pts.duplicate()
	closed.append(pts[0])
	edge.points = closed
	edge.width = 1.6
	edge.default_color = Color(1, 0.97, 0.9)
	n.add_child(edge)
	return n


func _make_pointer() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 120
	root.add_child(layer)
	pointer = _pointer_node()
	layer.add_child(pointer)
	pointer.position = Vector2(800, 600)


## An open dropdown list is its own window drawn over everything: while it is open a second
## pointer is drawn inside it so the pointer stays visible over the list.
var pop_pointer: Node2D
var pop_win: Window


func _pointer_into(win: Window) -> void:
	_pointer_out()
	var layer := CanvasLayer.new()
	layer.layer = 120
	win.add_child(layer)
	pop_pointer = _pointer_node()
	layer.add_child(pop_pointer)
	pop_win = win
	pop_pointer.position = mouse - Vector2(win.position)


func _pointer_out() -> void:
	if pop_pointer and is_instance_valid(pop_pointer):
		pop_pointer.get_parent().queue_free()
	pop_pointer = null
	pop_win = null


func hold(sec: float) -> void:
	for i in int(sec * 30.0):
		await process_frame


var mouse := Vector2(800, 600)


## Real mouse input: every frame of a glide is an InputEventMouseMotion pushed into the window,
## so hovers, open dropdown lists and pressed states are drawn by the game itself.
func glide_to(p: Vector2, sec := 0.55) -> void:
	var from := mouse
	var n := maxi(1, int(sec * 30.0))
	for i in n:
		var k := float(i + 1) / n
		k = k * k * (3.0 - 2.0 * k)
		var to := from.lerp(p, k)
		var ev := InputEventMouseMotion.new()
		ev.position = to
		ev.global_position = to
		ev.relative = to - mouse
		mouse = to
		pointer.position = to
		if pop_pointer and is_instance_valid(pop_pointer) and is_instance_valid(pop_win) and pop_win.visible:
			pop_pointer.position = to - Vector2(pop_win.position)
			var local := ev.duplicate() as InputEventMouseMotion
			local.position = to - Vector2(pop_win.position)
			local.global_position = local.position
			pop_win.push_input(local)
			if pop_win is PopupMenu:       # light the row under the pointer, as a real hover does
				var pm := pop_win as PopupMenu
				var row := (float(pm.size.y) - 16.0) / maxf(1.0, pm.item_count)
				var idx := int(floor((local.position.y - 8.0) / row))
				if idx >= 0 and idx < pm.item_count and local.position.x > 0 and local.position.x < pm.size.x:
					pm.set_focused_item(idx)
		else:
			root.push_input(ev)
		await process_frame


func _button_ev(pressed: bool, idx := MOUSE_BUTTON_LEFT) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = idx
	ev.pressed = pressed
	ev.position = mouse
	ev.global_position = mouse
	if idx == MOUSE_BUTTON_LEFT:
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	root.push_input(ev)


func pulse() -> void:
	# a click: the button goes down (the game shows it pressed), a ring spreads, then it comes up
	var ring := Line2D.new()
	var circle := PackedVector2Array()
	for i in 25:
		circle.append(Vector2.from_angle(TAU * i / 24.0) * 6.0)
	ring.points = circle
	ring.width = 2.5
	ring.default_color = Color(0.85, 0.6, 0.15, 0.9)
	ring.position = pointer.position
	pointer.get_parent().add_child(ring)
	pointer.get_parent().move_child(ring, 0)
	var tw := create_tween().set_parallel()
	tw.tween_property(ring, "scale", Vector2(3.2, 3.2), 0.35)
	tw.tween_property(ring, "modulate:a", 0.0, 0.35)
	tw.finished.connect(ring.queue_free)
	_button_ev(true)
	await hold(0.12)
	_button_ev(false)
	await hold(0.1)


func wheel(down: bool, ticks := 1) -> void:
	for i in ticks:
		_button_ev(true, MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP)
		_button_ev(false, MOUSE_BUTTON_WHEEL_DOWN if down else MOUSE_BUTTON_WHEEL_UP)
		await hold(0.06)


## Scroll the page with the wheel (pointer over the page) until the control is fully in view.
func _visible_ctrl(c: Control) -> void:
	var sc: ScrollContainer = null
	var p := c.get_parent()
	while p:
		if p is ScrollContainer:
			sc = p
			break
		p = p.get_parent()
	if sc == null:
		return
	var area := sc.get_global_rect()
	var guard := 0
	while guard < 80:
		var r := c.get_global_rect()
		if r.position.y >= area.position.y + 4 and r.end.y <= area.end.y - 4:
			break
		if not area.has_point(mouse):
			await glide_to(Vector2(area.get_center().x, area.get_center().y), 0.35)
		var before := sc.scroll_vertical
		await wheel(r.end.y > area.end.y - 4)
		if sc.scroll_vertical == before:
			break
		guard += 1
	await hold(0.15)


func centre(c: Control) -> Vector2:
	var p := c.get_global_rect().get_center()
	var w := c.get_viewport()
	if w is Window and w != root:
		p += Vector2((w as Window).position)
	return p


func controls(kind: String) -> Array:
	return ui.find_children("*", kind, true, false).filter(func(x): return (x as Control).is_visible_in_tree() and not x.is_queued_for_deletion())


func button(text: String) -> Button:
	for c in controls("Button"):
		if str((c as Button).text).strip_edges() == text:
			return c
	for c in controls("Button"):
		if str((c as Button).text).strip_edges().begins_with(text):
			return c
	for c in controls("Button"):      # the step list: "•  2. Stats", "✓  3. Breakthroughs"
		if str((c as Button).text).contains(text):
			return c
	push_warning("no button " + text)
	return null


func click(c: Control, after := 0.9) -> void:
	if c == null:
		return
	await _visible_ctrl(c)
	await glide_to(centre(c))
	await hold(0.15)
	await pulse()
	await hold(after)


## The n-th visible checkbox labelled `text` (looked up fresh: a tick rebuilds the page).
func checkbox(text: String, nth := 0) -> CheckBox:
	var found := controls("CheckBox").filter(func(c): return str((c as CheckBox).text).strip_edges() == text and not (c as CheckBox).button_pressed)
	if nth < found.size():
		return found[nth]
	if not found.is_empty():
		return found[0]
	push_warning("no checkbox " + text)
	return null


func _in(win: Node, kind: String, text: String) -> Control:
	for c in win.find_children("*", kind, true, false):
		if str(c.text).begins_with(text):
			return c
	push_warning("no %s %s" % [kind, text])
	return null


func option_with(item: String) -> OptionButton:
	for c in controls("OptionButton"):
		var o := c as OptionButton
		for i in o.item_count:
			if o.get_item_text(i).begins_with(item):
				return o
	push_warning("no option " + item)
	return null


## Open the dropdown with a real click, move down its open list to the item, click it.
func choose(item: String, after := 0.9) -> void:
	var o := option_with(item)
	if o == null:
		return
	var want := -1
	for i in o.item_count:
		if o.get_item_text(i).begins_with(item):
			want = i
			break
	await _visible_ctrl(o)
	await glide_to(centre(o))
	await hold(0.15)
	await pulse()
	await hold(0.5)
	var pop := o.get_popup()
	if pop.visible:
		_pointer_into(pop)
		var top := float(pop.position.y)
		var h := float(pop.size.y)
		var pad := 8.0
		var row := (h - 2.0 * pad) / maxf(1.0, pop.item_count)
		var target := Vector2(float(pop.position.x) + minf(160.0, pop.size.x * 0.3), top + pad + row * (want + 0.4))
		# glide down the list (the items light up under the pointer)
		await glide_to(target, 0.25 + 0.06 * absi(want - maxi(0, o.selected)))
		await hold(0.4)
		await pulse()
		await hold(0.2)
	_pointer_out()
	# a hit rebuilds the page (the old dropdown is gone); a miss: make the choice so the clip goes on
	if is_instance_valid(o) and o.is_inside_tree() and o.selected != want:
		if is_instance_valid(pop) and pop.visible:
			pop.hide()
		o.select(want)
		o.item_selected.emit(want)
	await hold(after)


## Click into the field and type with real key presses.
func type_into(e: LineEdit, text: String, after := 0.8) -> void:
	await glide_to(centre(e))
	await pulse()
	if not e.has_focus():
		e.grab_focus()
	for ch in text:
		var ev := InputEventKey.new()
		ev.pressed = true
		ev.unicode = ch.unicode_at(0)
		ev.keycode = OS.find_keycode_from_string(ch.to_upper()) if ch != " " else KEY_SPACE
		root.push_input(ev)
		var up := ev.duplicate()
		up.pressed = false
		root.push_input(up)
		await hold(0.08)
	await hold(after)


func clear_field(e: LineEdit) -> void:
	await glide_to(centre(e), 0.4)
	await pulse()
	e.grab_focus()
	var sel := InputEventKey.new()
	sel.pressed = true
	sel.keycode = KEY_A
	sel.ctrl_pressed = true
	root.push_input(sel)
	var bs := InputEventKey.new()
	bs.pressed = true
	bs.keycode = KEY_BACKSPACE
	root.push_input(bs)
	await hold(0.3)


## Click the n-th SpinBox's up arrow until it reads `value` (looked up again after every click:
## a change rebuilds the page).
func spin_to(n: int, value: int, after := 0.5) -> void:
	var sp: Array = controls("SpinBox")
	if n >= sp.size():
		return
	await _visible_ctrl(sp[n])
	sp = controls("SpinBox")
	var r: Rect2 = (sp[n] as Control).get_global_rect()
	await glide_to(Vector2(r.end.x - 8, r.position.y + r.size.y * 0.27), 0.45)
	var guard := 0
	while guard < 20:
		sp = controls("SpinBox")
		if n >= sp.size() or int((sp[n] as SpinBox).value) >= value:
			break
		await pulse()
		await hold(0.1)
		guard += 1
	await hold(after)


func pick_list(list: ItemList, text: String, after := 1.0) -> void:
	for i in list.item_count:
		if list.get_item_text(i).begins_with(text):
			var r := list.get_item_rect(i)
			var area := list.get_global_rect()
			var p := area.position + r.get_center() - Vector2(0, list.get_v_scroll_bar().value)
			if p.y > area.end.y - 10 or p.y < area.position.y + 10:
				await glide_to(area.get_center(), 0.4)
				var guard := 0
				while guard < 60:
					p = area.position + r.get_center() - Vector2(0, list.get_v_scroll_bar().value)
					if p.y < area.end.y - 14 and p.y > area.position.y + 14:
						break
					await wheel(p.y > area.end.y - 14)
					guard += 1
			await glide_to(p)
			await hold(0.15)
			await pulse()
			if is_instance_valid(list) and list.is_inside_tree() and (list.get_selected_items().is_empty() or list.get_selected_items()[0] != i):
				list.select(i)
				list.item_selected.emit(i)
			await hold(after)
			return
	push_warning("no list item " + text)


func still(name: String) -> void:
	await hold(0.1)
	shot_n += 1
	var img := root.get_texture().get_image()
	img.resize(1280, 720, Image.INTERPOLATE_LANCZOS)
	img.save_png("%s/%s.png" % [out_dir, name])


func step(name: String) -> void:
	var n: int = ui.STEPS.find(name)
	await click(button("%d. %s" % [n + 1, name]), 0.8)


# ---------------------------------------------------------------- the character (Rhea, a demon maid-adventurer)

func prefill(upto: String) -> void:
	# everything before the step being shown, done instantly
	var order: Array = ui.STEPS
	var k := order.find(upto)
	b.name = "Rhea Unvale"
	if k > 0:
		b.set_race("demon")
		b.clan = "un"
		b.race_skill = "Magic"
	if k > 1:
		b.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
		b.sub = {"fitness": 2, "cunning": 1, "reason": 5, "awareness": 4, "presence": 3}
	if k > 2:
		b.add_breakthrough(b.rd.find("breakthroughs", "name", "Rich Parents").breakthroughId)
	if k > 3:
		var maid := b.free_class_id()
		b.set_class_steps(maid, 3)
		b.class_entry(maid).skills = {"Negotiation": 5}
		b.set_class_steps("adventurer", 5)
		var adv := b.class_entry("adventurer")
		adv.req_ok = true
		adv.skills = {"Stealth": 3, "Perception": 2}
		adv.heart = "awareness"
	if k > 4:
		b.demon_bonus = "weapon"
		b.set_prof_choice("race", 0, ["Light Swords"])
		var key := "ab:" + str(b.class_data("adventurer").keyAbility)
		b.set_prof_choice(key, 0, ["Polearms"])
		b.set_prof_choice(key, 1, ["Pistol"])
		b.set_prof_choice(key, 2, ["Light Armor"])
	if k > 5:
		b.free_skills = {"Perception": 4, "Athletics": 2}
	if k > 6:
		b.items = {b.rd.find("items", "name", "Armor (Light)").itemId: 1,
			b.rd.find("items", "name", "Light Sword (One-Handed)").itemId: 1,
			b.rd.find("items", "name", "Healing Potion").itemId: 2}
	ui.selected_class = "adventurer" if k > 3 else ""
	ui._show_step(maxi(0, k - 1) if k > 0 else 0)


func _run() -> void:
	var sm := OS.get_cmdline_user_args().has("--sheetmaker") or segment == "sheetmaker"
	if segment == "title":
		# the title screen, then a real click on Characters into the creator
		var menu: Control = load("res://ui/menu/menu.tscn").instantiate()
		root.add_child(menu)
		current_scene = menu
		ui = menu
		_make_pointer()
		mouse = Vector2(1250, 760)
		pointer.position = mouse
		await hold(1.8)
		var chars := button("Characters")
		await glide_to(centre(chars), 1.0)
		await hold(0.6)
		await still("00_title")
		await pulse()
		for i in 30:
			await process_frame
			if current_scene != menu and current_scene != null:
				break
		ui = current_scene
		await hold(1.5)
		await still("00_creator_open")
		await glide_to(centre(button("Demon")), 0.9)
		await hold(1.2)
		quit(0)
		return
	if sm:
		root.get_node("Session").sheet_maker = true
		var menu: Control = load("res://ui/menu/menu.tscn").instantiate()
		root.add_child(menu)
		for i in 10:
			await process_frame
		for n in root.find_children("*", "Control", true, false):
			if n.get_script() and str(n.get_script().resource_path).ends_with("creator.gd"):
				ui = n
	else:
		ui = load("res://ui/creator/creator.tscn").instantiate()
		root.add_child(ui)
	_make_pointer()
	await hold(0.3)
	b = ui.b
	match segment:
		"race":
			prefill("Race")
			ui._show_step(0)
			await hold(1.0)
			await click(button("Fae"), 1.4)
			await choose("Gnome", 1.6)
			await still("01_race_fae_gnome")
			await click(button("Demon"), 1.2)
			await choose("Un —", 1.2)
			await choose("Magic", 1.4)
			await still("01_race_demon")
			await hold(0.8)
		"stats":
			prefill("Stats")
			await step("Stats")
			# main stats 5/4/4/3, then sub stats 2/1/5/4/3: the point-buy buttons, row by row
			# (each click rebuilds the page, so the rows are looked up again every time)
			var want := [5, 4, 4, 3, 2, 1, 5, 4, 3]
			for i in want.size():
				var rows := {}
				for c in controls("Button"):
					var t := str((c as Button).text).strip_edges()
					if t.is_valid_int() and int(t) <= 5:
						var y := int(c.get_global_rect().position.y)
						if not rows.has(y):
							rows[y] = {}
						rows[y][int(t)] = c
				var ys := rows.keys()
				ys.sort()
				if i < ys.size() and rows[ys[i]].has(want[i]):
					await click(rows[ys[i]][want[i]], 0.35)
			await hold(0.8)
			await still("02_stats")
			await hold(0.6)
		"breakthroughs":
			prefill("Breakthroughs")
			await step("Breakthroughs")
			await hold(0.6)
			var search: LineEdit = controls("LineEdit")[0]
			await type_into(search, "rich")
			await click(button("Take"), 1.2)
			await still("03_breakthroughs")
			await hold(0.6)
		"classes":
			prefill("Classes")
			await step("Classes")
			await pick_list(controls("ItemList")[0], "Maid", 1.0)
			await spin_to(0, 3, 1.0)
			await still("04_classes_maid")
			await pick_list(controls("ItemList")[0], "Adventurer", 1.0)
			await spin_to(0, 5, 1.0)
			await still("04_classes_adventurer")
			await hold(0.6)
		"proficiencies":
			prefill("Proficiencies")
			await step("Proficiencies")
			await choose("Proficiency in one common weapon group", 1.0)
			# tick the boxes: the race's weapon group, then the class's picks
			await click(checkbox("Light Swords", 0), 0.6)
			await click(checkbox("Polearms", 1), 0.5)
			await click(checkbox("Pistol", 0), 0.5)
			await click(checkbox("Light Armor", 0), 0.9)
			await still("05_proficiencies")
			await hold(0.6)
		"skills":
			prefill("Skills")
			await step("Skills")
			await spin_to(5, 4, 0.4)
			await spin_to(0, 2, 0.6)
			await still("06_skills")
			await hold(0.6)
		"equipment":
			prefill("Equipment")
			await step("Equipment")
			for it in ["light sword", "armor (light", "healing potion"]:
				var search: LineEdit = controls("LineEdit")[0]
				if search.text != "":
					await clear_field(search)
					search = controls("LineEdit")[0]
				await type_into(search, it)
				await click(button("+"), 1.0)
			await still("07_equipment")
			await hold(0.6)
		"review":
			prefill("Review")
			await step("Review")
			await hold(1.5)
			await still("08_review")
			await glide_to(Vector2(900, 520), 0.5)
			for i in 14:
				await wheel(true)
				await hold(0.12)
			await hold(0.8)
			await still("08_review_sheet")
		"sheetmaker":
			prefill("Review")
			await hold(1.0)
			await still("09_sheetmaker_window")
			await step("Review")
			await hold(0.8)
			await click(button("Print sheet (PDF)"), 0.6)
			var dlg: Window = null
			for w in ui.find_children("*", "AcceptDialog", true, false):
				if (w as Window).visible:
					dlg = w
			if dlg:
				_pointer_into(dlg)
				await hold(0.6)
				await click(_in(dlg, "CheckBox", "Ink-saving"), 0.7)
				await click(_in(dlg, "CheckBox", "Parchment"), 0.7)
				await click(_in(dlg, "CheckBox", "A4"), 0.6)
				await click(_in(dlg, "CheckBox", "US Letter"), 0.6)
				await still("09_print_options")
				await click(dlg.get_ok_button(), 0.4)
				_pointer_out()
				await hold(0.6)
				var fd: Window = null
				for w in ui.find_children("*", "FileDialog", true, false):
					if (w as Window).visible:
						fd = w
				if fd:
					_pointer_into(fd)
					await hold(1.4)
					await still("09_save_dialog")
					await glide_to(centre(fd.get_cancel_button()), 0.6)
					await hold(0.4)
					fd.hide()            # (not saving here: that would open the PDF on the desktop)
					fd.queue_free()
					_pointer_out()
			# the sheet itself: the same drawing the PDF uses, saved as page images + the PDF
			ui.print_opts = {"style": "parchment", "long": true, "paper": "letter"}
			var sp := SheetPages.new("parchment", true, "letter")
			var pages: Array = await sp.render(ui, SheetPages.sheet_data(b, ui.keep))
			for i in pages.size():
				(pages[i] as Image).save_png("%s/10_sheet_page%d.png" % [out_dir, i + 1])
			var blank: Array = await SheetPages.new("parchment", false, "letter").render(ui, SheetPages.sheet_data(null, ui.keep))
			if not blank.is_empty():
				(blank[0] as Image).save_png("%s/10_blank_sheet.png" % out_dir)
			await ui.print_pdf(out_dir + "/rhea-unvale.pdf", false, false)
			await hold(1.0)
	quit(0)
