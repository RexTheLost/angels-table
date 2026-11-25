class_name CampaignPanel
extends Node
## The campaign window on the table (step 9), opened with "Campaign" in the top bar.
## GM: Scenes, Session, Interlude, Log, Journal, Quests, Notes (private). Online players see Log,
## Journal (they write too), Quests and Interlude from the view the GM's game shares.
## The campaign itself (rules/campaign.gd) lives in Session.campaign on the GM's device only.

const GM_TABS := ["Scenes", "Session", "Interlude", "Spend", "Log", "Journal", "Quests", "Notes"]
const PLAYER_TABS := ["Interlude", "Spend", "Log", "Journal", "Quests"]
const AUTOSAVE := 20.0

var tb: Node3D
var panel: PanelContainer
var body: VBoxContainer
var tab := "Log"
var _save_t := 0.0
var _sent_hash := 0
var _edit_id := ""               # journal entry being edited
var _new_scene_name := "New scene"
var _summary := ""


func _init(table: Node3D) -> void:
	tb = table


func camp() -> Campaign:
	return Session.campaign if not tb.is_client() else null


func is_gm() -> bool:
	return not tb.is_client()


## Is there a campaign at this table (the GM's, or one shared with this player)?
func active() -> bool:
	return camp() != null or not tb.campaign_view.is_empty()


## The campaign as this screen may show it.
func view() -> Dictionary:
	if camp():
		var v := camp().public_view()
		v.notes = camp().notes
		return v
	return tb.campaign_view


func is_open() -> bool:
	return panel != null and panel.visible


func close() -> void:
	if is_open():
		panel.visible = false


func toggle() -> void:
	if panel == null:
		_build()
	panel.visible = not panel.visible
	if panel.visible:
		var tabs: Array = GM_TABS if is_gm() else PLAYER_TABS
		if not tabs.has(tab):
			tab = tabs[0]
		refresh()


## The table opened a campaign scene (GM / offline).
func after_open() -> void:
	var c := camp()
	if c == null:
		return
	tb._log("[color=#e2b55a]Campaign [b]%s[/b] — scene: %s.%s[/color]" % [c.name, str(c.scene(c.current_scene).get("name", "?")),
		(" Session %d." % c.session) if c.session > 0 else " Start a session from Campaign → Session."])


func save_now() -> void:
	var c := camp()
	if c == null:
		return
	c.save_scene(c.current_scene, tb.state.to_dict())
	c.save()


func _exit_tree() -> void:
	save_now()


func _process(delta: float) -> void:
	var c := camp()
	if c == null:
		return
	_save_t += delta
	if _save_t >= AUTOSAVE:
		_save_t = 0.0
		save_now()
	# online: share the campaign view with the players when it changes
	if tb.net and tb.net.role == "host" and tb.net.link.open and not tb.net.peers.is_empty():
		var v := c.public_view()
		var h := JSON.stringify(v).hash()
		if h != _sent_hash:
			_sent_hash = h
			for pid in tb.net.peers:
				tb.net.link.send(int(pid), {"k": "camp", "view": v})


## A player just joined: send the view straight away.
func send_to(peer: int) -> void:
	if camp():
		tb.net.link.send(peer, {"k": "camp", "view": camp().public_view()})


## The player's game got the GM's campaign view.
func got_view(v: Dictionary) -> void:
	var first: bool = tb.campaign_view.is_empty()
	tb.campaign_view = v
	var b: Control = tb.ui.get_child(0).find_child("CampaignButton", true, false)
	if b:
		b.visible = true
	if first:
		tb._log("[color=#e2b55a]This table is the campaign [b]%s[/b]. Campaign (top bar) has the log, journal, quests and interludes.[/color]" % str(v.get("name", "")))
	refresh()


# ================================================================ UI

func _build() -> void:
	var root: Control = tb.ui.get_child(0)
	panel = tb._panel(root)
	panel.anchor_bottom = 1
	if tb.touch_ui():
		panel.anchor_right = 1
		panel.offset_left = 6
		panel.offset_top = 52
		panel.offset_right = -306
		panel.offset_bottom = -6
	else:
		panel.offset_left = 306
		panel.offset_top = 52
		panel.offset_right = 900
		panel.offset_bottom = -280
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var h: Label = tb._heading("Campaign")
	h.name = "Title"
	h.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(h)
	top.add_child(tb._button("Close", toggle))
	var tabs := HFlowContainer.new()
	v.add_child(tabs)
	panel.set_meta("tabs", tabs)
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.follow_focus = true
	v.add_child(sc)
	body = VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	sc.add_child(body)
	panel.visible = false


func refresh() -> void:
	if panel == null or not panel.visible:
		return
	var tabs: HFlowContainer = panel.get_meta("tabs")
	for c in tabs.get_children():
		c.queue_free()
	for t in (GM_TABS if is_gm() else PLAYER_TABS):
		var b: Button = tb._button(t, func(): tab = t; refresh())
		b.modulate = Color(1, 1, 1) if t == tab else Color(1, 1, 1, 0.6)
		tabs.add_child(b)
	(panel.find_child("Title", true, false) as Label).text = "Campaign — %s" % str(view().get("name", ""))
	for c in body.get_children():
		c.queue_free()
	match tab:
		"Scenes":
			_scenes_tab()
		"Session":
			_session_tab()
		"Interlude":
			_interlude_tab()
		"Spend":
			_spend_tab()
		"Log":
			_log_tab()
		"Journal":
			_journal_tab()
		"Quests":
			_quests_tab()
		"Notes":
			_notes_tab()


func _t(bb: String) -> RichTextLabel:
	var r: RichTextLabel = tb._rich(bb)
	r.fit_content = true
	return r


func _row() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	body.add_child(h)
	return h


func _edit(text: String, placeholder: String, cb: Callable) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = placeholder
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.text_changed.connect(cb)
	return e


static func when(unix: int) -> String:
	if unix <= 0:
		return ""
	var d := Time.get_datetime_dict_from_unix_time(unix)
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]


func _dim(s: String) -> String:
	return "[color=#9aa0b4]%s[/color]" % s


# ---------------------------------------------------------------- scenes (GM)

func _scenes_tab() -> void:
	var c := camp()
	body.add_child(_t(_dim("Each scene is a map with its own tokens, terrain and fog. Switching saves this one; the party's tokens come along and every player follows.")))
	for s in c.scenes:
		var sid := str(s.id)
		var r := _row()
		var cur := sid == c.current_scene
		var l := Label.new()
		l.text = ("▶ " if cur else "   ") + str(s.name)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if cur:
			l.add_theme_color_override("font_color", Color("e2b55a"))
		r.add_child(l)
		if not cur:
			r.add_child(tb._button("Switch here", switch_scene.bind(sid)))
		var ren: Button = tb._button("Rename", func(): _rename_scene(sid))
		r.add_child(ren)
		if c.scenes.size() > 1:
			var del: Button = tb._button("Delete", func(): _delete_scene(sid))
			r.add_child(del)
	var r2 := _row()
	r2.add_child(_edit(_new_scene_name, "New scene's name", func(t): _new_scene_name = t))
	r2.add_child(tb._button("New empty scene", func(): _add_scene(false)))
	r2.add_child(tb._button("Copy this map", func(): _add_scene(true)))


func _add_scene(copy: bool) -> void:
	var c := camp()
	var title := _new_scene_name.strip_edges() if _new_scene_name.strip_edges() != "" else "New scene"
	var d := {}
	if copy:
		d = tb.state.to_dict().duplicate(true)
		d.tokens = (d.tokens as Array).filter(func(t): return str(t.get("kind", "")) != "pc")
		d.erase("seats")
		d.erase("log")
		d.map.name = title
	c.add_scene(title, d)
	c.add_log("scene", "New scene: %s" % title)
	c.save()
	refresh()


func _rename_scene(sid: String) -> void:
	var c := camp()
	var v: VBoxContainer = tb._open_modal("Rename scene")
	var e := LineEdit.new()
	e.text = str(c.scene(sid).get("name", ""))
	v.add_child(e)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("Rename", func():
		c.rename_scene(sid, e.text.strip_edges())
		c.save()
		tb._close_modal()
		refresh()))
	r.add_child(tb._button("Cancel", tb._close_modal))
	e.grab_focus.call_deferred()


func _delete_scene(sid: String) -> void:
	var c := camp()
	var ok: String = await tb._ask("Delete scene?", "Delete [b]%s[/b] and its map? This can't be undone." % str(c.scene(sid).get("name", "")),
		[{"id": "yes", "label": "Delete it"}, {"id": "no", "label": "Keep it"}])
	if ok != "yes":
		return
	var was_current := sid == c.current_scene
	if was_current:
		var other := ""
		for s in c.scenes:
			if str(s.id) != sid:
				other = str(s.id)
				break
		switch_scene(other)
	c.remove_scene(sid)
	c.save()
	refresh()


## Save this scene, open another; the party's tokens (and who controls them) come along.
func switch_scene(sid: String) -> void:
	var c := camp()
	if c == null or sid == c.current_scene or c.scene(sid).is_empty():
		return
	if tb.in_combat():
		tb._log("[color=#ee7a6e]End the fight before switching scenes.[/color]")
		return
	var here: Dictionary = tb.state.to_dict()
	var pcs: Array = (here.tokens as Array).filter(func(t): return str(t.get("kind", "")) == "pc")
	var seats: Dictionary = here.get("seats", {}).duplicate(true)
	# the scene keeps its own tokens but not the party (they travel)
	var saved := here.duplicate(true)
	saved.tokens = (saved.tokens as Array).filter(func(t): return str(t.get("kind", "")) != "pc")
	saved.seats = {}
	c.save_scene(c.current_scene, saved)
	var d := c.load_scene(sid)
	if d.is_empty():
		var st := TableState.new()
		st.map.name = str(c.scene(sid).name)
		d = st.to_dict()
	d.tokens = (d.get("tokens", []) as Array).filter(func(t): return str(t.get("kind", "")) != "pc")
	d.log = here.get("log", [])
	tb.apply_state_dict(d)
	# bring the party: new ids in this scene, seats remapped
	var remap := {}
	for t in pcs:
		var nt: Dictionary = t.duplicate(true)
		var old := int(nt.id)
		nt.erase("id")
		var n := BattleMap.size_cells(str(nt.get("size", "Medium")))
		var cell: Vector2i = tb.state.free_cell_near(Vector2i(3, tb.state.map.height / 2), n)
		nt.cell = [cell.x, cell.y]
		var added: Dictionary = tb.state.add_token(nt)
		remap[old] = int(added.id)
	for k in seats:
		seats[k].tokens = (seats[k].get("tokens", []) as Array).map(func(x): return remap.get(int(x), -1)).filter(func(x): return x >= 0)
	tb.state.seats = seats
	tb.reload_characters()      # the travelling characters under their new token ids
	tb._rebuild_tokens()
	tb._refresh_token_list()
	c.current_scene = sid
	c.add_log("scene", "The party moved to %s." % str(c.scene(sid).name))
	c.save()
	tb._log("[color=#e2b55a]Scene: [b]%s[/b][/color]" % str(c.scene(sid).name))
	if tb.vr:
		tb.vr.tabletop()
	refresh()


# ---------------------------------------------------------------- session (GM)

func _session_tab() -> void:
	var c := camp()
	if c.session == 0 or int(c.sessions[-1].get("ended", 0)) > 0:
		body.add_child(_t("No session running. %s" % _dim("Sessions so far: %d." % c.sessions.size())))
		body.add_child(tb._button("Start session %d" % (c.session + 1), func():
			c.start_session()
			_apply_rest()
			c.save()
			tb._log("[color=#e2b55a]Session %d started.[/color]" % c.session)
			refresh()))
	else:
		body.add_child(_t("[b]Session %d[/b] is running (started %s)." % [c.session, when(int(c.sessions[-1].started))]))
		body.add_child(tb._button("End session…", func(): end_session_wizard()))
	if not c.sessions.is_empty():
		body.add_child(tb._heading("Past sessions"))
		for i in range(c.sessions.size() - 1, -1, -1):
			var s: Dictionary = c.sessions[i]
			body.add_child(_t("[b]Session %d[/b] %s  %s" % [int(s.n), _dim(when(int(s.started))), str(s.get("summary", ""))]))


## Rest from the last interlude: the party's temporary HP / Mana wait for the first fight.
func _apply_rest() -> void:
	for t in party_tokens():
		var s: Dictionary = tb.sheet_of(t)
		if int(s.get("temp_hp", 0)) > 0 or int(s.get("temp_mana", 0)) > 0:
			t.rest_temp_hp = int(s.get("temp_hp", 0))
			t.rest_temp_mana = int(s.get("temp_mana", 0))
			s.temp_hp = 0
			s.temp_mana = 0
			tb.store_sheet(t, s)
			tb._log("[b]%s[/b] is well rested: +%d temporary HP / +%d Mana in the first fight." % [t.name, int(t.rest_temp_hp), int(t.rest_temp_mana)])


## The party at the table: character tokens.
func party_tokens() -> Array:
	return tb.state.tokens.filter(func(t): return str(t.get("kind", "")) == "pc")


func key_of_token(t: Dictionary) -> String:
	return Campaign.char_key(tb.sheet_of(t), str(t.get("owner", "")))


func token_of_key(key: String) -> Dictionary:
	for t in party_tokens():
		if key_of_token(t) == key:
			return t
	return {}


## End of session: summary, awards for the party, then the interlude's IP (rulebook guide).
func end_session_wizard() -> void:
	var c := camp()
	var v: VBoxContainer = tb._open_modal("End session %d" % c.session)
	v.add_child(_t("What happened this session? (goes into the campaign log)"))
	var te := TextEdit.new()
	te.custom_minimum_size = Vector2(540, 100)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(te)
	v.add_child(_t("[b]Awards[/b] for the ticked characters (written into their sheets):"))
	var picks := {}
	for t in party_tokens():
		var cb := CheckBox.new()
		cb.text = str(t.name)
		cb.button_pressed = true
		picks[int(t.id)] = cb
		v.add_child(cb)
	if picks.is_empty():
		v.add_child(_t(_dim("No characters on the table.")))
	var ar := HBoxContainer.new()
	v.add_child(ar)
	var exp_box := SpinBox.new()
	exp_box.max_value = 5000
	exp_box.step = 25
	exp_box.value = 100
	exp_box.prefix = "EXP"
	ar.add_child(exp_box)
	var clim_box := SpinBox.new()
	clim_box.max_value = 100000
	clim_box.step = 50
	clim_box.prefix = "Clim"
	ar.add_child(clim_box)
	v.add_child(_t("[b]Interlude[/b] before the next session:"))
	var ip_opt := OptionButton.new()
	for i in 4:
		ip_opt.add_item(["0 IP: no break (not much happened)", "1 IP: days (a short adventure)",
			"2 IP: weeks (a medium adventure)", "3 IP: months (a long adventure)"][i], i)
	ip_opt.select(1)
	v.add_child(ip_opt)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("End session", func():
		finish_session(te.text.strip_edges(), int(exp_box.value), int(clim_box.value), ip_opt.get_selected_id(),
			picks.keys().filter(func(id): return (picks[id] as CheckBox).button_pressed))
		tb._close_modal()))
	r.add_child(tb._button("Cancel", tb._close_modal))


## What the wizard does (tests call it directly).
func finish_session(summary: String, e: int, cl: int, ip: int, token_ids: Array) -> void:
	var c := camp()
	var names := []
	for id in token_ids:
		var t: Dictionary = tb.state.token(int(id))
		if (e > 0 or cl > 0) and tb.adjust_character(t, e, 0, cl, {}):
			names.append(str(t.name))
	c.end_session(summary)
	if not names.is_empty():
		c.add_log("award", "%s: +%d EXP%s." % [", ".join(names), e, (", +%d Clim" % cl) if cl > 0 else ""])
	if ip > 0:
		Interlude.start(c, ip, party_tokens().map(func(t): return {"key": key_of_token(t), "name": str(t.name)}))
	save_now()
	tb._log("[color=#e2b55a]Session %d ended.%s[/color]" % [c.session, (" Interlude: %d IP each (Campaign, Interlude tab)." % ip) if ip > 0 else ""])
	tab = "Interlude" if ip > 0 else "Session"
	refresh()


# ---------------------------------------------------------------- interlude

const MODE_TEXT := {"auto": "Auto: the app resolves every action",
	"approve": "Approve: clear-cut actions apply; judgment ones come to you",
	"tracking": "Tracking: actions are recorded; you apply the effects"}


func _interlude_tab() -> void:
	var v := view()
	var il: Dictionary = v.get("interlude", {})
	var c := camp()
	if c:
		var mr := _row()
		var ml := Label.new()
		ml.text = "Actions: "
		mr.add_child(ml)
		var mo := OptionButton.new()
		for i in Campaign.INTERLUDE_MODES.size():
			mo.add_item(MODE_TEXT[Campaign.INTERLUDE_MODES[i]], i)
		mo.select(maxi(0, Campaign.INTERLUDE_MODES.find(str(c.settings.get("interlude_mode", "approve")))))
		mo.item_selected.connect(func(i): c.settings.interlude_mode = Campaign.INTERLUDE_MODES[i]; c.save())
		mo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mr.add_child(mo)
	if not bool(il.get("active", false)):
		body.add_child(_t("No interlude running. %s" % _dim("The end-session wizard starts one, or start one here.")))
		if c:
			var r := _row()
			for ip in [1, 2, 3]:
				r.add_child(tb._button("Start: %d IP" % ip, func():
					Interlude.start(c, ip, party_tokens().map(func(t): return {"key": key_of_token(t), "name": str(t.name)}))
					c.save()
					refresh()))
		return
	body.add_child(_t("[b]Interlude[/b]: %d IP each this arc. Unspent IP is lost when it ends; the first errand is free." % int(il.get("ip", 0))))
	if c:
		var reqs: Array = (c.interlude.get("requests", []) as Array).filter(func(q): return str(q.status) == "waiting")
		if not reqs.is_empty():
			body.add_child(tb._heading("Waiting for you"))
		for q in reqs:
			body.add_child(_t("[b]%s[/b]: %s%s %s" % [str(q.name), str(Interlude.ACTIONS[q.action].name), Interlude._detail_text(q.detail),
				_dim(str(q.get("roll", "")))]))
			var rr := _row()
			var ans := LineEdit.new()
			ans.placeholder_text = "Your answer (what they find, the price, the item's properties...)"
			ans.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			rr.add_child(ans)
			var qid := str(q.id)
			rr.add_child(tb._button("Send", func():
				Interlude.answer(c, qid, ans.text.strip_edges() if ans.text.strip_edges() != "" else "Done.")
				c.save()
				refresh()))
	var chars: Dictionary = il.get("chars", {})
	for key in chars:
		var me: Dictionary = chars[key]
		body.add_child(tb._heading("%s: %d IP, %d errand%s left" % [str(me.name), int(me.ip), int(me.ep), "" if int(me.ep) == 1 else "s"]))
		for e in me.get("done", []):
			body.add_child(_t("  - " + str(e.get("result", e.get("name", "")))))
		var t := token_of_key(str(key))
		var mine: bool = c != null or (not t.is_empty() and tb.my_tokens.has(int(t.id)))
		if mine and (int(me.ip) > 0 or int(me.ep) > 0):
			body.add_child(tb._button("Choose an action for %s..." % str(me.name), action_dialog.bind(str(key))))
	if c:
		body.add_child(tb._button("End the interlude (next arc)", func():
			Interlude.finish(c)
			c.save()
			refresh()))


## Pick an interlude action, then its details.
func action_dialog(key: String) -> void:
	var t := token_of_key(key)
	var sheet: Dictionary = tb.sheet_of(t) if not t.is_empty() else {}
	var outer: VBoxContainer = tb._open_modal("Interlude action: %s" % str(sheet.get("name", key)))
	var sc := ScrollContainer.new()      # the list is taller than a phone screen
	sc.custom_minimum_size = Vector2(560, minf(560.0, tb.get_viewport().get_visible_rect().size.y - 200.0))
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(v)
	for id in Interlude.ORDER:
		var a: Dictionary = Interlude.ACTIONS[id]
		var chk: Dictionary = Interlude.can(camp(), key, id, sheet, tb.rd) if camp() else _client_can(key, id, sheet)
		var cost := ("%d IP" % int(a.ip)) if not bool(a.get("errand", false)) else "errand"
		var b: Button = tb._button("%s (%s): %s" % [a.name, cost, a.text], _action_details.bind(key, id))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.disabled = not bool(chk.ok)
		if b.disabled:
			b.text += "  [%s]" % str(chk.why)
		v.add_child(b)
	outer.add_child(tb._button("Cancel", tb._close_modal))


## Online player's own check (the GM's game checks again).
func _client_can(key: String, id: String, sheet: Dictionary) -> Dictionary:
	var me: Dictionary = tb.campaign_view.get("interlude", {}).get("chars", {}).get(key, {})
	var a: Dictionary = Interlude.ACTIONS[id]
	if me.is_empty():
		return {"ok": false, "why": "not in this interlude"}
	if bool(a.get("errand", false)):
		return {"ok": int(me.ep) > 0 or int(me.ip) > 0, "why": "no points left"}
	if id == "recover" and (sheet.get("injuries", []) as Array).is_empty():
		return {"ok": false, "why": "no injuries"}
	return {"ok": int(me.ip) >= int(a.ip), "why": "no IP left"}


func _action_details(key: String, id: String) -> void:
	var t := token_of_key(key)
	var sheet: Dictionary = tb.sheet_of(t) if not t.is_empty() else {}
	var a: Dictionary = Interlude.ACTIONS[id]
	var v: VBoxContainer = tb._open_modal(str(a.name))
	v.add_child(_t(str(a.text)))
	var detail := {}
	match id:
		"recover":
			_detail_opt(v, detail, "injury", "Injury ", sheet.get("injuries", []))
		"heal":
			var opts := []
			for o in party_tokens():
				if int(o.id) != int(t.get("id", -1)):
					for inj in o.get("injuries", []):
						opts.append("%s: %s" % [o.name, inj])
			if opts.is_empty():
				v.add_child(_t(_dim("Nobody else at the table has an injury.")))
			else:
				_detail_opt(v, detail, "pick", "Heal ", opts)
		"gather":
			_detail_opt(v, detail, "material", "Material ", Interlude.GATHER_MATERIALS)
		"research":
			_detail_text(v, detail, "topic", "Topic (e.g. the history of Westria)")
			_detail_opt(v, detail, "skill", "Skill ", RulesConst.SKILLS.keys())
		"investigate":
			_detail_text(v, detail, "topic", "Topic, person or organization")
		"appraise":
			_detail_text(v, detail, "items", "Which items (up to two)")
		"shop":
			_detail_text(v, detail, "items", "What you sell")
		"mentor":
			_detail_text(v, detail, "student", "Who you teach")
		"class_action":
			_detail_text(v, detail, "note", "Which ability, and what you do")
	var r2 := HBoxContainer.new()
	v.add_child(r2)
	r2.add_child(tb._button("Do it", func():
		tb._close_modal()
		do_action(key, id, detail)))
	r2.add_child(tb._button("Back", action_dialog.bind(key)))


func _detail_opt(v: Control, detail: Dictionary, field: String, label: String, items: Array) -> void:
	var r := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	r.add_child(l)
	var o := OptionButton.new()
	for it in items:
		o.add_item(str(it))
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail[field] = str(items[0]) if not items.is_empty() else ""
	o.item_selected.connect(func(i): detail[field] = str(items[i]))
	r.add_child(o)
	v.add_child(r)


func _detail_text(v: Control, detail: Dictionary, field: String, placeholder: String) -> void:
	var e := LineEdit.new()
	e.placeholder_text = placeholder
	e.text_changed.connect(func(x): detail[field] = x)
	v.add_child(e)


## Takes an interlude action (the GM's game runs it; a player's game asks the GM's game).
func do_action(key: String, id: String, detail: Dictionary, peer := 0) -> void:
	var c := camp()
	if c == null:
		tb.net.intent({"what": "camp_interlude", "key": key, "action": id, "detail": detail})
		return
	var t := token_of_key(key)
	if t.is_empty() or not Interlude.ACTIONS.has(id):
		return
	var sheet: Dictionary = tb.sheet_of(t)
	var chk := Interlude.can(c, key, id, sheet, tb.rd)
	if not chk.ok:
		if peer > 0:
			tb.net.toast(peer, "%s: %s" % [Interlude.ACTIONS[id].name, chk.why])
		return
	var target := {}
	var target_sheet := {}
	if id == "heal" and str(detail.get("pick", "")) != "":
		var parts := str(detail.pick).split(": ", true, 1)
		for o in party_tokens():
			if str(o.name) == parts[0]:
				target = o
				target_sheet = tb.sheet_of(o)
				detail.injury = parts[1] if parts.size() > 1 else ""
	var mode := str(c.settings.get("interlude_mode", "approve"))
	var res := Interlude.resolve(tb.rd, c, key, id, sheet, detail, tb.dice, mode, target_sheet)
	if not (res.sheet as Dictionary).is_empty():
		tb.store_sheet(t, res.sheet)
	if not target.is_empty() and not (res.target_sheet as Dictionary).is_empty():
		tb.store_sheet(target, res.target_sheet)
	tb._log("[color=#e2b55a][Interlude][/color] " + str(res.text))
	c.save()
	if id == "craft" and mode != "tracking":
		open_crafting(key)
	refresh()


## Crafting sessions (step 9 E).
func open_crafting(_key: String) -> void:
	pass


# ---------------------------------------------------------------- log

func _log_tab() -> void:
	var v := view()
	var lg: Array = v.get("log", [])
	if lg.is_empty():
		body.add_child(_t(_dim("Nothing has happened yet.")))
	var last_session := -1
	for i in range(lg.size() - 1, maxi(-1, lg.size() - 301), -1):
		var e: Dictionary = lg[i]
		var sn := int(e.get("session", 0))
		if sn != last_session:
			last_session = sn
			body.add_child(tb._heading("Session %d" % sn if sn > 0 else "Before the first session"))
		body.add_child(_t("%s  %s" % [_dim(when(int(e.get("at", 0)))), str(e.get("text", ""))]))


# ---------------------------------------------------------------- journal

var _journal_new := ""


func _journal_tab() -> void:
	var v := view()
	body.add_child(_t(_dim("Everyone at the table can read the journal. Write what your character saw, found or wants to remember.")))
	var te := TextEdit.new()
	te.custom_minimum_size.y = 90
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.text = _journal_new
	te.placeholder_text = "New journal entry…"
	te.text_changed.connect(func(): _journal_new = te.text)
	body.add_child(te)
	body.add_child(tb._button("Add to the journal", func():
		if _journal_new.strip_edges() == "":
			return
		journal_add(_journal_new.strip_edges())
		_journal_new = ""
		refresh()))
	var my_key := str(Session.settings.get("player_key", ""))
	var entries: Array = v.get("journal", [])
	for i in range(entries.size() - 1, -1, -1):
		var e: Dictionary = entries[i]
		var eid := str(e.id)
		var mine := is_gm() or str(e.get("author_key", "")) == my_key
		body.add_child(tb._heading("%s  —  %s" % [str(e.get("author", "?")), when(int(e.get("at", 0)))]))
		if _edit_id == eid:
			var ed := TextEdit.new()
			ed.custom_minimum_size.y = 90
			ed.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
			ed.text = str(e.text)
			body.add_child(ed)
			var r := _row()
			r.add_child(tb._button("Save", func(): journal_edit(eid, ed.text); _edit_id = ""; refresh()))
			r.add_child(tb._button("Cancel", func(): _edit_id = ""; refresh()))
		else:
			body.add_child(_t(str(e.text)))
			if mine:
				var r2 := _row()
				r2.add_child(tb._button("Edit", func(): _edit_id = eid; refresh()))
				r2.add_child(tb._button("Delete", func(): journal_edit(eid, ""); refresh()))


func _author() -> String:
	if is_gm():
		return "GM"
	var mine: Array = tb.my_tokens
	if not mine.is_empty():
		return str(tb.state.token(int(mine[0])).get("name", Session.player_name()))
	return Session.player_name()


func journal_add(text: String) -> void:
	if camp():
		camp().add_journal(_author(), str(Session.settings.get("player_key", "")), text)
		camp().save()
	else:
		tb.net.intent({"what": "camp_journal_add", "text": text, "author": _author()})


func journal_edit(eid: String, text: String) -> void:
	if camp():
		camp().edit_journal(eid, text, str(Session.settings.get("player_key", "")), true)
		camp().save()
	else:
		tb.net.intent({"what": "camp_journal_edit", "eid": eid, "text": text})


# ---------------------------------------------------------------- quests

var _quest_title := ""
var _quest_notes := ""


func _quests_tab() -> void:
	var v := view()
	var qs: Array = v.get("quests", [])
	if is_gm():
		var r := _row()
		r.add_child(_edit(_quest_title, "New quest or lead", func(t): _quest_title = t))
		r.add_child(tb._button("Add", func():
			if _quest_title.strip_edges() == "":
				return
			camp().add_quest(_quest_title.strip_edges(), _quest_notes.strip_edges())
			camp().save()
			_quest_title = ""
			_quest_notes = ""
			refresh()))
		body.add_child(_edit(_quest_notes, "Details (optional)", func(t): _quest_notes = t))
	if qs.is_empty():
		body.add_child(_t(_dim("No quests yet.")))
	for done in [false, true]:
		var some := qs.filter(func(q): return bool(q.get("done", false)) == done)
		if some.is_empty():
			continue
		body.add_child(tb._heading("Done" if done else "Open"))
		for q in some:
			var r2 := _row()
			if is_gm():
				var cb := CheckBox.new()
				cb.button_pressed = done
				var qid := str(q.id)
				cb.toggled.connect(func(on): camp().set_quest_done(qid, on); camp().save(); refresh())
				r2.add_child(cb)
			var l: RichTextLabel = _t(("[s]%s[/s]" if done else "[b]%s[/b]") % str(q.title) + (("  " + _dim(str(q.notes))) if str(q.get("notes", "")) != "" else ""))
			l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			r2.add_child(l)


# ---------------------------------------------------------------- notes (GM only)

var _note_new := ""


func _notes_tab() -> void:
	var c := camp()
	body.add_child(_t(_dim("Only you see these: secrets, NPCs, places, what the players don't know yet.")))
	var te := TextEdit.new()
	te.custom_minimum_size.y = 90
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	te.text = _note_new
	te.placeholder_text = "New note…"
	te.text_changed.connect(func(): _note_new = te.text)
	body.add_child(te)
	body.add_child(tb._button("Add note", func():
		if _note_new.strip_edges() == "":
			return
		c.add_note(_note_new.strip_edges())
		c.save()
		_note_new = ""
		refresh()))
	for i in range(c.notes.size() - 1, -1, -1):
		var n: Dictionary = c.notes[i]
		body.add_child(_t("%s  %s" % [_dim("Session %d · %s" % [int(n.get("session", 0)), when(int(n.get("at", 0)))]), str(n.text)]))


# ================================================================ online (GM side)

## A player's campaign intent (journal, interlude actions, spending, crafting).
func remote(peer: int, key: String, who: String, m: Dictionary) -> void:
	var c := camp()
	if c == null:
		return
	match str(m.get("what", "")):
		"camp_journal_add":
			var text := str(m.get("text", "")).strip_edges().substr(0, 4000)
			if text != "":
				c.add_journal(str(m.get("author", who)).substr(0, 60), key, text)
				c.save()
		"camp_interlude":
			var ckey := str(m.get("key", ""))
			var tk := token_of_key(ckey)
			var seat_tokens: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			if tk.is_empty() or not seat_tokens.has(int(tk.id)):
				tb.net.toast(peer, "That isn't your character.")
			else:
				do_action(ckey, str(m.get("action", "")), m.get("detail", {}) if typeof(m.get("detail")) == TYPE_DICTIONARY else {}, peer)
		"camp_spend":
			var st: Dictionary = tb.state.token(int(m.get("token", -1)))
			var seat_tok: Array = (tb.state.seats.get(key, {}).get("tokens", []) as Array).map(func(x): return int(x))
			if st.is_empty() or not seat_tok.has(int(st.id)) or typeof(m.get("creation")) != TYPE_DICTIONARY:
				tb.net.toast(peer, "That isn't your character.")
			else:
				var why := commit_purchase(st, m.creation)
				if why != "":
					tb.net.toast(peer, why)
		"camp_journal_edit":
			if not c.edit_journal(str(m.get("eid", "")), str(m.get("text", "")).substr(0, 4000), key, false):
				tb.net.toast(peer, "You can only change your own journal entries.")
			c.save()
	refresh()


# ================================================================ sheet clash (step 9 F)

## A player joined with `brought`. If the campaign keeps a different copy of that character, the
## GM sees what changed and picks which one to use. Returns the sheet to use.
func pick_sheet(player: String, owner_key: String, brought: Dictionary) -> Dictionary:
	var c := camp()
	if c == null:
		return brought
	var key := Campaign.char_key(brought, owner_key)
	var kept := c.sheet_of(key)
	if kept.is_empty():
		return brought
	var diff := Campaign.sheet_diff(kept, brought)
	if diff.is_empty():
		return brought
	var lines := ["[b]%s[/b] brought [b]%s[/b], and it differs from the campaign's copy:" % [player, str(brought.get("name", "?"))]]
	for d in diff:
		lines.append("  %s: campaign [b]%s[/b], theirs [b]%s[/b]" % [d.what, str(d.campaign) if str(d.campaign) != "" else "-", str(d.brought) if str(d.brought) != "" else "-"])
	var pick: String = await tb._ask("Which sheet?", "\n".join(lines), [
		{"id": "campaign", "label": "Use the campaign's copy (their file is updated to match)"},
		{"id": "theirs", "label": "Use the sheet they brought"}])
	c.add_log("sheet", "%s joined with %s; the GM used %s." % [player, str(brought.get("name", "?")),
		"the campaign's copy" if pick == "campaign" else "the sheet they brought"])
	return kept if pick == "campaign" else brought


# ================================================================ spending (step 9 D)

## New classes: only during an interlude (or at a table that isn't a campaign).
func new_class_allowed() -> bool:
	return bool(view().get("interlude", {}).get("active", false))


func _my_party() -> Array:
	if is_gm():
		return party_tokens()
	return party_tokens().filter(func(t): return tb.my_tokens.has(int(t.id)))


func _spend_tab() -> void:
	body.add_child(_t(_dim("Spend awarded EXP on class steps and breakthroughs at any rest. New classes are learned during an interlude (Learn Class gives the IP to unlock one). %s" %
		("An interlude is running: new classes are open." if new_class_allowed() else ""))))
	var mine := _my_party()
	if mine.is_empty():
		body.add_child(_t(_dim("No character of yours at the table.")))
	for t in mine:
		var sheet: Dictionary = tb.sheet_of(t)
		var ch := Character.from_dict(sheet)
		body.add_child(tb._heading("%s: %d EXP to spend, %d IP" % [ch.name, ch.exp_unspent, ch.ip]))
		if (sheet.get("creation", {}) as Dictionary).is_empty():
			body.add_child(_t(_dim("Made outside the creator: spend by hand.")))
			continue
		var b := CharacterBuilder.from_dict(sheet.creation, tb.rd)
		var r := _row()
		for c in b.classes:
			if int(c.steps) >= 8:
				continue
			var nm := str(b.class_data(c.id).get("name", c.id))
			var cid := str(c.id)
			var tid := int(t.id)
			var btn: Button = tb._button("%s step %d (100 EXP)" % [nm, int(c.steps) + 1], func(): quick_buy(tid, cid))
			btn.disabled = ch.exp_unspent < 100
			r.add_child(btn)
		body.add_child(tb._button("Level up %s: classes, breakthroughs, skill points..." % ch.name, open_levelup.bind(int(t.id))))


## Buys the next step of a class straight from the table. Steps that need choices (class skill
## points, heart, soul) send you to the level-up screen.
func quick_buy(token_id: int, class_id: String) -> void:
	var t: Dictionary = tb.state.token(token_id)
	var sheet: Dictionary = tb.sheet_of(t)
	var b := CharacterBuilder.from_dict(sheet.creation, tb.rd)
	b.set_class_steps(class_id, int(b.class_entry(class_id).steps) + 1)
	var r := LevelUp.apply(tb.rd, sheet, b.to_dict(), new_class_allowed())
	if not r.ok:
		tb._log("[color=#ee7a6e]%s — use Level up to make the choices this step needs.[/color]" % str(r.why))
		return
	send_purchase(t, b.to_dict())


## The level-up screen (the creator's spending steps) over the table.
func open_levelup(token_id: int) -> void:
	var t: Dictionary = tb.state.token(token_id)
	var sheet: Dictionary = tb.sheet_of(t)
	var cr: Control = load("res://ui/creator/creator.tscn").instantiate()
	cr.set_meta("vr_screen", true)      # Quest: one big screen, not cut into panels
	tb.ui.get_child(0).add_child(cr)
	cr.open_levelup(sheet, new_class_allowed(), func(out: Dictionary):
		cr.queue_free()
		if not out.is_empty():
			send_purchase(t, out.get("creation", {}))
		refresh())


## GM: apply; player: the GM's game checks and applies it.
func send_purchase(t: Dictionary, creation: Dictionary) -> void:
	if is_gm():
		var why := commit_purchase(t, creation)
		if why != "":
			tb._log("[color=#ee7a6e]%s[/color]" % why)
	else:
		tb.net.intent({"what": "camp_spend", "token": int(t.id), "creation": creation})
	refresh()


## Checks a purchase against the current sheet and saves it. Returns "" or why not.
func commit_purchase(t: Dictionary, creation: Dictionary) -> String:
	var before: Dictionary = tb.sheet_of(t)
	var r := LevelUp.apply(tb.rd, before, creation, new_class_allowed())
	if not r.ok:
		return str(r.why)
	var what := LevelUp.describe(tb.rd, before, r.sheet)
	if what == "":
		return ""
	tb.store_sheet(t, r.sheet)
	tb._log("[b]%s[/b] spends EXP: %s." % [t.name, what])
	if camp():
		camp().add_log("spend", "%s learned %s." % [t.name, what])
		camp().save()
	refresh()
	return ""
