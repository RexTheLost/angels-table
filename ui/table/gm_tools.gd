class_name GmTools
extends Node
## The GM window on the table (step 7): encounter builder over the bestiary, a "make an enemy"
## generator from the rulebook tables, skill-encounter events, group checks, awards (EXP / IP /
## Clim / items written into the character sheets) and fog of war / player view.
## Opened with the "GM tools" button in the top bar. Lives beside table.gd; `tb` is the table.

const TABS := ["Encounter", "Make enemy", "Events", "Checks", "Awards", "Map"]

var tb: Node3D
var panel: PanelContainer
var body: VBoxContainer
var tab := "Encounter"
var scroll: ScrollContainer
# encounter builder
var q := ""
var f_danger := ""
var f_rank := ""
var plan := {}          # monsterId -> count
var place_side := "enemy"
# make enemy
var me := {"name": "Bandit", "rank": "grunt", "hp": 2, "style": "Balanced", "kind": "Humanoid", "count": 1}
# events form
var ev_form := {"name": "Cave Collapse", "hp": 5, "hazard": 3, "dc": 15, "initiative": 0,
	"on_turn": "", "fail": "", "crit_fail": "Reduce the Hazard Counter by 1.", "description": "", "auto_hazard": true}
# checks / awards
var chk_skill := "Perception"
var chk_dc := 15
var picked := {}        # token id -> bool (checks and awards)
var aw := {"exp": 100, "ip": 0, "clim": 0}
var aw_items := {}      # itemId -> qty
var aw_q := ""


func _init(table: Node3D) -> void:
	tb = table


func is_open() -> bool:
	return panel != null and panel.visible


func toggle() -> void:
	if panel == null:
		_build()
	panel.visible = not panel.visible
	if panel.visible:
		refresh()
		var first: Control = tb._first_focusable(body)
		if first and tb.pad_active:
			first.grab_focus()


func _build() -> void:
	var root: Control = tb.ui.get_child(0)
	panel = tb._panel(root)
	var sb := (panel.get_theme_stylebox("panel") as StyleBoxFlat).duplicate()
	sb.bg_color.a = 0.98
	panel.add_theme_stylebox_override("panel", sb)
	panel.offset_left = 306
	panel.offset_top = 52
	panel.offset_right = 900
	panel.offset_bottom = -280
	panel.anchor_bottom = 1
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var h: Label = tb._heading("GM tools")
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(h)
	top.add_child(tb._button("Close", toggle))
	var tabs := HFlowContainer.new()
	v.add_child(tabs)
	for t in TABS:
		var b: Button = tb._button(t, func(): tab = t; refresh())
		b.set_meta("tab", t)
		tabs.add_child(b)
	panel.set_meta("tabs", tabs)
	scroll = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	v.add_child(scroll)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	scroll.add_child(body)
	panel.visible = false


func refresh() -> void:
	if panel == null or not panel.visible:
		return
	for b in (panel.get_meta("tabs") as Control).get_children():
		(b as Button).button_pressed = false
		b.modulate = Color(1, 1, 1) if b.get_meta("tab") == tab else Color(1, 1, 1, 0.6)
	for c in body.get_children():
		c.queue_free()
	match tab:
		"Encounter":
			_encounter_tab()
		"Make enemy":
			_make_enemy_tab()
		"Events":
			_events_tab()
		"Checks":
			_checks_tab()
		"Awards":
			_awards_tab()
		"Map":
			_map_tab()


func _t(bb: String) -> RichTextLabel:
	var r: RichTextLabel = tb._rich(bb)
	body.add_child(r)
	return r


func _dim(s: String) -> String:
	return "[color=#9aa0b4]%s[/color]" % s


func _party() -> Array:
	return tb.state.tokens.filter(func(t): return t.side == "party" and t.get("kind", "") == "pc" and not bool(t.get("dead", false)))


func _party_info() -> Array:
	var out := []
	for t in _party():
		var ch: Character = tb.characters.get(int(t.id))
		out.append({"sc": ch.spirit_core if ch else 800, "name": t.name})
	return out


func _spin(lo: int, hi: int, val: int, prefix: String, cb: Callable) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.value = val
	s.prefix = prefix
	s.value_changed.connect(cb)
	return s


func _option(items: Array, current: String, cb: Callable) -> OptionButton:
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
		if str(it) == current:
			o.select(o.item_count - 1)
	o.item_selected.connect(func(i): cb.call(str(items[i])))
	return o


func _line(text: String, placeholder: String, cb: Callable) -> LineEdit:
	var l := LineEdit.new()
	l.text = text
	l.placeholder_text = placeholder
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.text_changed.connect(cb)
	return l


func _row() -> HBoxContainer:
	var r := HBoxContainer.new()
	r.add_theme_constant_override("separation", 6)
	body.add_child(r)
	return r


# ================================================================ encounter builder

func _encounter_tab() -> void:
	var info := _party_info()
	var on_map := []
	for t in tb.state.tokens:
		if t.side == "enemy" and not bool(t.get("dead", false)):
			on_map.append({"rank": tb.cmb().profile(t).rank, "count": 1})
	var r := Encounter.rate(info, on_map)
	_t("Party: [b]%d[/b] character%s, average Spirit Core [b]%d[/b] → danger level [b]%s[/b]." % [r.party, "" if r.party == 1 else "s", r.avg_sc, r.danger])
	_t(_dim("Rulebook: 1 player = 1 heroic = 4 grunts; a boss = 4 players. Danger F 800-2000 SC, E 2000-3000, D 3000-4000, C 4000-5000."))
	_t("On the map now: enemies worth [b]%.2f[/b] players → [b]%s[/b]." % [r.weight, r.label])
	var fr := _row()
	var search := _line(q, "Search the bestiary…", func(s): q = s; _refresh_list())
	fr.add_child(search)
	fr.add_child(_option(["Any danger", "F", "E", "D", "C", "B", "EX"], f_danger if f_danger != "" else "Any danger", func(s): f_danger = "" if s == "Any danger" else s; refresh()))
	fr.add_child(_option(["Any rank", "grunt", "heroic", "boss"], f_rank if f_rank != "" else "Any rank", func(s): f_rank = "" if s == "Any rank" else s; refresh()))
	var list := VBoxContainer.new()
	list.name = "List"
	body.add_child(list)
	_fill_list(list)
	# the plan
	if not plan.is_empty():
		body.add_child(tb._heading("Planned encounter"))
		var ens := []
		for id in plan:
			var m: Dictionary = tb.rd.find("monsters", "monsterId", id)
			ens.append({"rank": Encounter.rank_of(m), "count": int(plan[id])})
			var pr := _row()
			var l: RichTextLabel = tb._rich("%d× [b]%s[/b] %s" % [int(plan[id]), m.name, _dim("(%s, %s)" % [Encounter.rank_of(m), m.dangerLevel])])
			pr.add_child(l)
			pr.add_child(tb._button(" − ", func(): _plan_add(id, -1)))
			pr.add_child(tb._button(" + ", func(): _plan_add(id, 1)))
		var pr2 := Encounter.rate(info, ens)
		_t("Plan: worth [b]%.2f[/b] players against %d → [b]%s[/b]." % [pr2.weight, pr2.party, pr2.label])
		var br := _row()
		br.add_child(_option(["enemy", "neutral", "party"], place_side, func(s): place_side = s))
		br.add_child(tb._button("Place on the map", _place_plan))
		br.add_child(tb._button("Clear plan", func(): plan.clear(); refresh()))


func _refresh_list() -> void:
	var list := body.get_node_or_null("List")
	if list:
		for c in list.get_children():
			c.queue_free()
		_fill_list(list)


func _fill_list(list: VBoxContainer) -> void:
	var n := 0
	for m in tb.rd.get_list("monsters"):
		if q != "" and not q.to_lower() in (str(m.name) + " " + str(m.type)).to_lower():
			continue
		if f_danger != "" and Encounter.danger_letter(m) != f_danger:
			continue
		if f_rank != "" and Encounter.rank_of(m) != f_rank:
			continue
		n += 1
		if n > 40:
			list.add_child(tb._rich(_dim("…more: narrow the search.")))
			break
		var row := HBoxContainer.new()
		list.add_child(row)
		var l: RichTextLabel = tb._rich("[b]%s[/b] %s" % [m.name, _dim("%s · %s · %s HP" % [m.type, m.dangerLevel, m.hp])])
		row.add_child(l)
		var id: String = m.monsterId
		row.add_child(tb._button("Info", _monster_card.bind(m)))
		row.add_child(tb._button("+ Plan", func(): _plan_add(id, 1)))


func _plan_add(id: String, d: int) -> void:
	plan[id] = int(plan.get(id, 0)) + d
	if int(plan[id]) <= 0:
		plan.erase(id)
	refresh()


func _place_plan() -> void:
	for id in plan:
		for i in int(plan[id]):
			tb.add_monster(id, place_side)
	tb._log("[b]GM[/b] places the planned encounter.")
	plan.clear()
	refresh()


func _monster_card(m: Dictionary) -> void:
	var v: VBoxContainer = tb._open_modal(str(m.name))
	var lines := ["%s · danger %s · %s HP · %s mana · AP %s · RP %s · Speed %s" % [m.type, m.dangerLevel, m.hp, m.mana, m.ap, m.rp, m.movementSpeed],
		"Power %s  Focus %s  Agility %s  Toughness %s   Evasion / Dodge %s   Guard / Block %s   Initiative %s" % [m.power, m.focus, m.agility, m.toughness, m.evasion, m.guard, m.initiative],
		"Light: %s   Heavy: %s" % [m.lightAttack, m.heavyAttack]]
	for pair in [["activeActions", "action"], ["abilities", "ability"]]:
		var lst: Dictionary = tb.rd.by_index(str(m.get(pair[0], "")))
		for i in range(1, 7):
			var ref := str(lst.get("%s%d" % [pair[1], i], ""))
			if ref != "":
				var cd := Abilities.card(tb.rd.by_index(ref))
				lines.append("[b]%s[/b] %s — %s" % [cd.name, _dim(tb._cost_text(cd)), tb._short_text(str(cd.text), 260)])
	if str(m.get("strategy_text", "")) != "":
		lines.append(_dim("Strategy: " + tb._short_text(str(m.strategy_text), 400)))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(620, 380)
	v.add_child(sc)
	var r: RichTextLabel = tb._rich("\n".join(lines))
	r.custom_minimum_size.x = 600
	sc.add_child(r)
	var b: Button = tb._button("Close", tb._close_modal)
	v.add_child(b)
	b.grab_focus.call_deferred()


# ================================================================ make an enemy

func _make_enemy_tab() -> void:
	var info := _party_info()
	var r := Encounter.rate(info, [])
	_t(_dim("Built from the rulebook's Making Enemies tables. Main stats: grunt 13, heroic 18, boss 23, +1 per 800 SC of the party above 800 (now %d)." % r.avg_sc))
	var a := _row()
	a.add_child(_line(str(me.name), "Name", func(s): me.name = s))
	a.add_child(_line(str(me.kind), "Kind (Humanoid, Beast…)", func(s): me.kind = s))
	var b := _row()
	b.add_child(_option(["grunt", "heroic", "boss"], str(me.rank), func(s): me.rank = s; refresh()))
	b.add_child(_option(Encounter.LEVELS, Encounter.LEVELS[int(me.hp)], func(s): me.hp = Encounter.LEVELS.find(s); refresh()))
	b.add_child(_option(Encounter.STYLES.keys(), str(me.style), func(s): me.style = s; refresh()))
	var m := Encounter.make_enemy(str(me.name), str(me.rank), int(me.hp), int(r.avg_sc), str(me.style), str(me.kind))
	_t("[b]%s[/b] — %s, %s HP, AP %s, RP %s\nPower %s  Focus %s  Agility %s  Toughness %s   Evasion / Dodge %s   Guard / Block %s\nLight %s   Heavy %s" % [
		m.name, m.type, m.hp, m.ap, m.rp, m.power, m.focus, m.agility, m.toughness, m.evasion, m.guard, m.lightAttack, m.heavyAttack])
	var c := _row()
	c.add_child(_spin(1, 12, int(me.count), "Count ", func(v): me.count = int(v)))
	c.add_child(tb._button("Place on the map", func():
		for i in int(me.count):
			tb.add_custom_enemy(m)
		refresh()))
	c.add_child(tb._button("Save to my bestiary", func():
		DirAccess.make_dir_recursive_absolute(_my_dir())
		var f := FileAccess.open(_my_dir().path_join(str(m.name).to_lower().replace(" ", "-") + ".json"), FileAccess.WRITE)
		f.store_string(JSON.stringify(m, "\t"))
		f.close()
		tb._log("[b]GM[/b] saved %s to the custom bestiary." % m.name)
		refresh()))
	var saved := DirAccess.get_files_at(_my_dir()) if DirAccess.dir_exists_absolute(_my_dir()) else PackedStringArray()
	if not saved.is_empty():
		body.add_child(tb._heading("My bestiary"))
		for fn in saved:
			if not fn.ends_with(".json"):
				continue
			var d = JSON.parse_string(FileAccess.get_file_as_string(_my_dir().path_join(fn)))
			if typeof(d) != TYPE_DICTIONARY:
				continue
			var row := _row()
			row.add_child(tb._rich("[b]%s[/b] %s" % [d.get("name", fn), _dim("%s · %s HP" % [d.get("type", ""), d.get("hp", "?")])]))
			row.add_child(tb._button("Place", func(): tb.add_custom_enemy(d)))


static func _my_dir() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("monsters")
	return ProjectSettings.globalize_path("res://saves/monsters")


# ================================================================ skill-encounter events

func _events_tab() -> void:
	var c: Combat = tb.cmb()
	_t(_dim("Events take turns in the initiative order. A Skill Check (or Skill Engage, 2 AP in combat) that meets the DC deals 1 damage; each skill can be used once per character per event. The hazard counter drops at the end of the event's turn; at 0 the event fails."))
	for ev in tb.state.events:
		var state_txt := " [color=#7fcf8a]cleared[/color]" if ev.cleared else (" [color=#ee7a6e]failed[/color]" if ev.failed else "")
		_t("[b]%s[/b]%s — HP %d / %d · hazard %d / %d · DC %d · initiative %d" % [ev.name, state_txt, int(ev.hp), int(ev.max_hp), int(ev.hazard), int(ev.max_hazard), int(ev.dc), int(ev.initiative)])
		for k in ["description", "on_turn", "fail", "crit_fail"]:
			if str(ev.get(k, "")) != "":
				_t(_dim("%s: %s" % [{"description": "Description", "on_turn": "On turn", "fail": "Fail", "crit_fail": "On player crit fail"}[k], ev[k]]))
		var row := _row()
		row.add_child(tb._button("HP −1", func(): _ev_log(c.damage_event(ev, 1))))
		row.add_child(tb._button("HP +1", func(): ev.hp = mini(int(ev.max_hp), int(ev.hp) + 1); ev.cleared = false; refresh()))
		row.add_child(tb._button("Hazard −1", func(): _ev_log(c.change_hazard(ev, -1))))
		row.add_child(tb._button("Hazard +1", func(): ev.hazard = int(ev.hazard) + 1; ev.failed = false; refresh()))
		row.add_child(tb._button("Remove", func():
			tb.state.events.erase(ev)
			if c.active():
				(tb.state.combat.order as Array).erase(c.event_order_id(ev))
			tb._after_combat_change()
			refresh()))
	body.add_child(tb._heading("New event"))
	var a := _row()
	a.add_child(_line(str(ev_form.name), "Name", func(s): ev_form.name = s))
	var b := _row()
	b.add_child(_spin(1, 99, int(ev_form.hp), "HP ", func(v): ev_form.hp = int(v)))
	b.add_child(_spin(1, 99, int(ev_form.hazard), "Hazard ", func(v): ev_form.hazard = int(v)))
	b.add_child(_spin(1, 60, int(ev_form.dc), "DC ", func(v): ev_form.dc = int(v)))
	b.add_child(_spin(0, 99, int(ev_form.initiative), "Init ", func(v): ev_form.initiative = int(v)))
	for k in [["description", "Description"], ["on_turn", "On turn (e.g. a rock falls: Hit 16, 2d8, Full Pierce)"], ["fail", "Fail (hazard reaches 0)"], ["crit_fail", "On player crit fail"]]:
		var r := _row()
		r.add_child(_line(str(ev_form[k[0]]), k[1], func(s): ev_form[k[0]] = s))
	var cb := CheckBox.new()
	cb.text = "Hazard counter drops by 1 at the end of each event turn"
	cb.button_pressed = bool(ev_form.auto_hazard)
	cb.toggled.connect(func(on): ev_form.auto_hazard = on)
	body.add_child(cb)
	var d := _row()
	d.add_child(tb._button("Add event", func():
		var ev := c.add_event(ev_form)
		tb._log("[b]GM[/b] adds the event [b]%s[/b] (HP %d, hazard %d, DC %d)." % [ev.name, int(ev.hp), int(ev.hazard), int(ev.dc)])
		tb._after_combat_change()
		refresh()))
	if not c.active():
		d.add_child(tb._button("Start skill encounter", func():
			tb.start_combat([], -1, "skill")
			refresh()))


func _ev_log(lines: Array) -> void:
	for l in lines:
		tb._log(l)
	tb._after_combat_change()
	refresh()


# ================================================================ group checks

func _pick_list(default_on := true) -> void:
	var row := HFlowContainer.new()
	body.add_child(row)
	for t in _party():
		if not picked.has(int(t.id)):
			picked[int(t.id)] = default_on
		var cb := CheckBox.new()
		cb.text = str(t.name)
		cb.button_pressed = bool(picked[int(t.id)])
		cb.toggled.connect(func(on): picked[int(t.id)] = on)
		row.add_child(cb)
	if _party().is_empty():
		_t(_dim("No player characters on the table."))


func _checks_tab() -> void:
	_t(_dim("Call for a check: every ticked character rolls d20 + skill against your DC."))
	var r := _row()
	r.add_child(_option(RulesConst.SKILLS.keys(), chk_skill, func(s): chk_skill = s))
	r.add_child(_spin(0, 60, chk_dc, "DC ", func(v): chk_dc = int(v)))
	_pick_list()
	var b := _row()
	b.add_child(tb._button("Roll the check", _group_check))
	b.add_child(tb._button("Roll saves (DC = Potency)", _group_save))


func _group_check() -> void:
	var ok := 0
	var n := 0
	tb._log("[b]GM[/b] calls for %s (DC %d):" % [chk_skill, chk_dc])
	for t in _party():
		if not picked.get(int(t.id), false):
			continue
		n += 1
		var bonus: int = tb.cmb().skill_bonus(t, chk_skill)
		var d: int = tb.dice.d20()
		var pass_: bool = d + bonus >= chk_dc
		if pass_:
			ok += 1
		tb._log("   %s: d20 [%d] %+d = [b]%d[/b] %s" % [t.name, d, bonus, d + bonus, tb._mark(pass_)])
	tb._log("   %d of %d succeed." % [ok, n])


func _group_save() -> void:
	tb._log("[b]GM[/b] calls for saves vs Potency %d:" % chk_dc)
	for t in _party():
		if picked.get(int(t.id), false):
			tb._log(tb.cmb().save_roll(t, chk_dc).text)


# ================================================================ awards

func _awards_tab() -> void:
	_t(_dim("Written into each ticked character's sheet (also kept when the sheet is reopened in the wizard). Spend it in the wizard or, later, in the campaign's interlude screen."))
	var r := _row()
	r.add_child(_spin(0, 100000, int(aw.exp), "EXP ", func(v): aw.exp = int(v)))
	r.add_child(_spin(0, 99, int(aw.ip), "IP ", func(v): aw.ip = int(v)))
	r.add_child(_spin(0, 10000000, int(aw.clim), "Clim ", func(v): aw.clim = int(v)))
	var ir := _row()
	ir.add_child(_line(aw_q, "Loot: search items…", func(s): aw_q = s; refresh_keep_focus()))
	if aw_q.length() >= 2:
		var n := 0
		for it in tb.rd.get_list("items"):
			if not aw_q.to_lower() in str(it.name).to_lower():
				continue
			n += 1
			if n > 8:
				break
			var row := _row()
			row.add_child(tb._rich("%s %s" % [it.name, _dim(str(it.cost))]))
			var id: String = it.itemId
			row.add_child(tb._button("+ Loot", func(): aw_items[id] = int(aw_items.get(id, 0)) + 1; refresh()))
	for id in aw_items:
		var row2 := _row()
		row2.add_child(tb._rich("Loot: %d× %s" % [int(aw_items[id]), tb.rd.find("items", "itemId", id).get("name", id)]))
		row2.add_child(tb._button("×", func(): aw_items.erase(id); refresh()))
	_pick_list()
	body.add_child(tb._button("Give to each ticked character", _give))


func refresh_keep_focus() -> void:
	refresh()


func _give() -> void:
	for t in _party():
		if not picked.get(int(t.id), false):
			continue
		var path := str(t.get("character", ""))
		if path == "" or not FileAccess.file_exists(path):
			tb._log("[color=#ee7a6e]%s has no sheet file.[/color]" % t.name)
			continue
		var out := Encounter.award(tb.rd, path, int(aw.exp), int(aw.ip), int(aw.clim), aw_items)
		if out.is_empty():
			continue
		tb.characters[int(t.id)] = Character.from_dict(out)
		var loot := ", ".join(aw_items.keys().map(func(k): return "%d× %s" % [int(aw_items[k]), tb.rd.find("items", "itemId", k).get("name", k)]))
		tb._log("[b]GM[/b] awards %s: %d EXP, %d IP, %d Clim%s. (Unspent EXP now %d.)" % [t.name, int(aw.exp), int(aw.ip), int(aw.clim),
			(", " + loot) if loot != "" else "", int(out.get("exp_unspent", 0))])
	aw_items.clear()
	refresh()


# ================================================================ fog of war

func _map_tab() -> void:
	_t(_dim("Fog hides squares from the players' view (multiplayer, step 8). In your view fog is shaded; tokens under fog or marked hidden are hidden from players."))
	var r := _row()
	r.add_child(tb._button("Paint fog", func(): tb.set_paint_brush(BattleMap.NAMES.size())))
	r.add_child(tb._button("Erase fog", func(): tb.set_paint_brush(BattleMap.NAMES.size() + 1)))
	var r2 := _row()
	r2.add_child(tb._button("Fog everything", func():
		for y in tb.state.map.height:
			for x in tb.state.map.width:
				tb.state.set_fog(Vector2i(x, y), true)
		tb._rebuild_fog()))
	r2.add_child(tb._button("Clear all fog", func():
		tb.state.fog.clear()
		tb._rebuild_fog()))
	var pv := CheckButton.new()
	pv.text = "Player view (see what the players see)"
	pv.button_pressed = tb.player_view
	pv.toggled.connect(func(on):
		tb.player_view = on
		tb._rebuild_fog()
		tb._rebuild_tokens())
	body.add_child(pv)
	if tb.selected >= 0:
		var t: Dictionary = tb.state.token(tb.selected)
		var hc := CheckBox.new()
		hc.text = "%s hidden from players" % t.name
		hc.button_pressed = bool(t.get("hidden", false))
		hc.toggled.connect(func(on):
			t.hidden = on
			tb._rebuild_tokens())
		body.add_child(hc)
	else:
		_t(_dim("Select a token to hide it from the players."))
