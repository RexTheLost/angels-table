extends SceneTree
## Layout audit: opens every screen and table panel (two window sizes) and reports
##   PANEL  two separate panels overlapping (one hides part of the other)
##   OVER   a control spilling outside its own panel (over whatever is next to it)
##   TEXT   text wider than its box (cut off, or drawn over its neighbours)
##   OFF    something outside the window
## Screenshots of every state go to out_dir. Ends with "layout audit: N problems".
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_layout_audit.gd

var out_dir := "D:/AI/scratch/tmp/at_layout"
var problems := 0
var seen := {}
var sizes := [Vector2i(1600, 900), Vector2i(1280, 720)]


func frames(n: int) -> void:
	for i in n:
		await process_frame


func rm_dir(d: String) -> void:
	if not DirAccess.dir_exists_absolute(d):
		return
	for sub in DirAccess.get_directories_at(d):
		rm_dir(d.path_join(sub))
	for f in DirAccess.get_files_at(d):
		DirAccess.remove_absolute(d.path_join(f))
	DirAccess.remove_absolute(d)


func _initialize() -> void:
	rm_dir(out_dir)
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = sizes[0]
	_run.call_deferred()


# ---------------------------------------------------------------- checks

func _name(c: Node) -> String:
	var parts: Array = []
	var n: Node = c
	for i in 4:
		if n == null or n == root:
			break
		var nm := str(n.name)
		if nm.begins_with("@"):
			nm = n.get_class()
		if n is Label or n is Button:
			nm += "\"%s\"" % str(n.text).left(28).replace("\n", " ")
		parts.push_front(nm)
		n = n.get_parent()
	return "/".join(parts)


func _shown(c: Control) -> bool:
	return c.is_visible_in_tree() and c.size.x > 1 and c.size.y > 1 and c.modulate.a > 0.05 and c.self_modulate.a > 0.05


## The rect the control can really be seen in: clipped by ScrollContainers / clip_contents above it.
func _clip_of(c: Control) -> Rect2:
	var r := root.get_visible_rect()
	var n: Node = c.get_parent()
	while n != null:
		if n is Control and ((n as Control).clip_contents or n is ScrollContainer):
			r = r.intersection((n as Control).get_global_rect())
		n = n.get_parent()
	return r


func _panel_of(c: Node) -> Control:
	var n: Node = c.get_parent()
	while n != null:
		if n is PanelContainer or n is Panel:
			return n
		if n is ScrollContainer:
			return n
		n = n.get_parent()
	return null


func _top_panels(all: Array) -> Array:
	var out: Array = []
	for c in all:
		if not (c is PanelContainer or c is Panel) or not _shown(c):
			continue
		var up: Node = c.get_parent()
		var nested := false
		while up != null:
			if up is PanelContainer or up is Panel:
				nested = true
				break
			up = up.get_parent()
		if not nested:
			out.append(c)
	return out


func _text_width(c: Control, text: String) -> float:
	var font: Font = c.get_theme_font("font")
	var fs: int = c.get_theme_font_size("font_size")
	var w := 0.0
	for line in text.split("\n"):
		w = maxf(w, font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	return w


func report(tag: String, kind: String, what: String) -> void:
	var key := kind + what
	if seen.has(key):
		return
	seen[key] = true
	problems += 1
	print("%-5s [%s] %s" % [kind, tag, what])


func audit(tag: String) -> void:
	await frames(4)
	root.get_texture().get_image().save_png("%s/%s_%d.png" % [out_dir, tag, root.size.x])
	var t := "%s@%d" % [tag, root.size.x]
	var vp := root.get_visible_rect().grow(1)
	var all: Array = root.find_children("*", "Control", true, false)
	var shade: Control = null
	for c in all:
		if c is ColorRect and c.get_anchor(SIDE_RIGHT) == 1.0 and c.get_global_rect().size.x >= root.size.x - 2 and _shown(c) and c.mouse_filter == Control.MOUSE_FILTER_STOP:
			shade = c
	# panels overlapping each other (with a modal open, only what's on the modal counts)
	var tops := _top_panels(all).filter(func(p): return shade == null or shade.is_ancestor_of(p))
	for i in tops.size():
		for j in range(i + 1, tops.size()):
			var a: Control = tops[i]
			var b: Control = tops[j]
			var ov := a.get_global_rect().intersection(b.get_global_rect())
			if ov.size.x > 3 and ov.size.y > 3:
				report(t, "PANEL", "%s  overlaps  %s  (%dx%d px)" % [_name(a), _name(b), ov.size.x, ov.size.y])
	# a scrollbar drawn over the list's own rows
	for sc in all:
		if not (sc is ScrollContainer) or not _shown(sc):
			continue
		var vb: VScrollBar = (sc as ScrollContainer).get_v_scroll_bar()
		if vb == null or not vb.visible:
			continue
		var vr := vb.get_global_rect()
		for c in sc.find_children("*", "Control", true, false):
			if (c is Button or c is PanelContainer or c is LineEdit or c is OptionButton) and _shown(c):
				var hit: Rect2 = c.get_global_rect().intersection(vr).intersection(_clip_of(c))
				if hit.size.x > 0.5 and hit.size.y > 2:
					report(t, "BAR", "%s's scrollbar covers %s (%dpx)" % [_name(sc), _name(c), hit.size.x])
					break
	for c in all:
		if not _shown(c) or (shade != null and not shade.is_ancestor_of(c) and c != shade):
			continue
		var r: Rect2 = c.get_global_rect()
		var vis := _clip_of(c)
		if not vis.intersects(r):
			continue        # scrolled out of view
		# off the window
		if not vp.encloses(r.intersection(vis).grow(-1)) and (c is Button or c is Label or c is LineEdit or c is PanelContainer):
			report(t, "OFF", "%s  at %s" % [_name(c), r])
		# spilling out of its own panel
		var p := _panel_of(c)
		if p != null and not (p is ScrollContainer) and (c is Button or c is Label or c is LineEdit or c is OptionButton or c is RichTextLabel):
			var pr := p.get_global_rect().grow(2)
			if not pr.encloses(r.intersection(vis)):
				report(t, "OVER", "%s  sticks out of  %s" % [_name(c), _name(p)])
		# text wider than its box
		if c is Label and (c as Label).autowrap_mode == TextServer.AUTOWRAP_OFF and str(c.text) != "":
			var tw := _text_width(c, c.text)
			if tw > r.size.x + 2:
				report(t, "TEXT", "%s  needs %d px, has %d" % [_name(c), tw, r.size.x])
		elif (c is Button) and str(c.text) != "" and not (c is OptionButton):
			var b := c as Button
			var need := _text_width(c, b.text) + (24.0 if b.icon else 0.0) + 8.0
			if need > r.size.x + 2 and b.autowrap_mode == TextServer.AUTOWRAP_OFF:
				report(t, "TEXT", "%s  needs %d px, has %d" % [_name(c), need, r.size.x])
		elif c is LineEdit and c.is_visible_in_tree():
			var le := c as LineEdit
			var shown_text := le.text if le.text != "" else le.placeholder_text
			var sb: StyleBox = le.get_theme_stylebox("normal")
			var room := r.size.x - (sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT) if sb else 8.0) - (24.0 if le.get_parent() is SpinBox else 0.0)
			if shown_text != "" and _text_width(le, shown_text) > room + 2:
				report(t, "TEXT", "%s  field text \"%s\" needs %d px, has %d" % [_name(c), shown_text.left(30), _text_width(le, shown_text), room])
		elif c is OptionButton and (c as OptionButton).selected >= 0:
			var ob := c as OptionButton
			var need2 := _text_width(c, ob.get_item_text(ob.selected)) + 40.0
			if need2 > r.size.x + 2:
				report(t, "TEXT", "%s  (option \"%s\") needs %d px, has %d" % [_name(c), ob.get_item_text(ob.selected).left(30), need2, r.size.x])


## Runs audit at every window size.
func both(tag: String) -> void:
	for s in sizes:
		root.size = s
		await frames(3)
		await audit(tag)
	root.size = sizes[0]
	await frames(2)


# ---------------------------------------------------------------- screens

func _run() -> void:
	var session: Node = root.get_node("Session")
	var keep_q = session.settings.get("quick")
	var keep_ai = session.settings.get("quick_ai")
	# menu screens
	for scr in [["menu", "res://ui/menu/menu.tscn"], ["lobby", "res://ui/lobby/lobby.tscn"],
			["campaigns", "res://ui/campaign/campaign_menu.tscn"], ["quickplay", "res://ui/quick/quick_play.tscn"]]:
		var s: Control = load(scr[1]).instantiate()
		root.add_child(s)
		await frames(4)
		if scr[0] == "quickplay":
			s.add_pregen(0)
			s.add_pregen(5)
			s.add_random("healer", "", 3)
			await both("quickplay_top")
			for sc in s.find_children("*", "ScrollContainer", true, false):
				sc.scroll_vertical = 100000
			for p in ["builtin", "fast", "best", "scripted"]:
				ModelSetup.apply_preset(s.ai_cfg(), p)
				s._fill_ai()
				await frames(3)
				for sc in s.find_children("*", "ScrollContainer", true, false):
					sc.scroll_vertical = 100000
				await both("quickplay_" + p)
		else:
			await both(scr[0])
		s.queue_free()
		await frames(2)
	# the title screen at phone size (1067 x 600), with the phone's "newest version / Reinstall"
	# line and with a long "update available" offer: nothing may run off the bottom
	root.size = Vector2i(1067, 600)
	await frames(2)
	for kind in ["reinstall", "offer"]:
		var m: Control = load("res://ui/menu/menu.tscn").instantiate()
		root.add_child(m)
		await frames(3)
		var l := Label.new()
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		var b := Button.new()
		if kind == "reinstall":
			var row := HBoxContainer.new()
			l.text = "You have the newest version (0.27.1)."
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			b.text = "Reinstall"
			b.custom_minimum_size = Vector2(130, 36)
			row.add_child(l)
			row.add_child(b)
			m.update_box.add_child(row)
		else:
			l.text = "Version 9.9.9 is available (you have 0.27.1).
A long line of notes about everything that changed in this update."
			l.custom_minimum_size.x = 480
			b.text = "Update now"
			b.custom_minimum_size = Vector2(0, 44)
			m.update_box.add_child(l)
			m.update_box.add_child(b)
		await frames(3)
		var sc: ScrollContainer = m.find_child("MenuScroll", true, false)
		for btn in m.find_children("*", "Button", true, false):
			var r: Rect2 = btn.get_global_rect()
			if r.end.y > sc.get_global_rect().end.y + 1 and sc.get_v_scroll_bar().max_value <= sc.size.y + 1:
				report("menu_phone_" + kind, "OFF", "%s below the screen and the menu can't scroll" % _name(btn))
		await audit("menu_phone_" + kind)
		sc.scroll_vertical = 100000
		await audit("menu_phone_%s_scrolled" % kind)
		m.queue_free()
		await frames(2)
	root.size = sizes[0]
	await frames(2)
	# character creator, every step
	var cr: Control = load("res://ui/creator/creator.tscn").instantiate()
	root.add_child(cr)
	await frames(4)
	for i in cr.STEPS.size():
		cr._show_step(i)
		await frames(3)
		await both("creator_%d_%s" % [i, str(cr.STEPS[i]).to_lower()])
	cr.queue_free()
	await frames(2)
	# the table with a campaign
	var test_root := ProjectSettings.globalize_path("res://saves/test-campaigns-layout")
	rm_dir(test_root)
	var c := Campaign.create("Layout test", test_root)
	session.campaign = c
	var t: Node3D = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(6)
	var src := ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json")
	var tmp := ProjectSettings.globalize_path("res://saves/layout-test-character.json")
	DirAccess.copy_absolute(src, tmp)
	var pc: Dictionary = t.add_character_file(tmp)
	var foe: Dictionary = t.add_monster("acolyte", "enemy")
	await frames(4)
	await both("table")
	for d in ["tokens", "combat", "rolls"]:
		t.open_drawer(d)
		await both("drawer_" + d)
	t.close_drawer()
	t._select(int(pc.id))
	await both("table_selected")
	t.gm.toggle()
	await both("gm_tools")
	t.gm.toggle()
	t.camp_ui.toggle()
	for tab in t.camp_ui.GM_TABS:
		t.camp_ui.tab = tab
		t.camp_ui.refresh()
		await both("campaign_" + str(tab).to_lower().replace(" ", "_"))
	t.camp_ui.close()
	t.paint_btn.button_pressed = true
	await both("map_editor")
	t.paint_btn.button_pressed = false
	t._move_style_dialog()
	await both("display_dialog")
	t._close_modal()
	t.start_combat()
	await frames(4)
	t.open_drawer("combat")
	await both("combat_drawer")
	t.close_drawer()
	await both("combat_table")
	t.quick_banner("Downtime", "Continue the adventure", func(): pass)
	t.camp_ui.tab = "Spend"
	t.camp_ui.toggle()
	await both("quick_bar_campaign")
	t.quick_banner("", "", Callable())
	DirAccess.remove_absolute(tmp)
	t.queue_free()
	session.campaign = null
	await frames(3)
	rm_dir(test_root)
	session.settings.quick_ai = keep_ai if keep_ai != null else {}
	if keep_q != null:
		session.settings.quick = keep_q
	else:
		session.settings.erase("quick")
	session.save_settings()
	print("layout audit: %d problems" % problems)
	quit()
