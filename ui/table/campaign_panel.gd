class_name CampaignPanel
extends Node
## The campaign window on the table (step 9), opened with "Campaign" in the top bar.
## GM: Scenes, Session, Interlude, Log, Journal, Quests, Notes (private). Online players see Log,
## Journal (they write too), Quests and Interlude from the view the GM's game shares.
## The campaign itself (rules/campaign.gd) lives in Session.campaign on the GM's device only.

const GM_TABS := ["Scenes", "Session", "Interlude", "Log", "Journal", "Quests", "Notes"]
const PLAYER_TABS := ["Interlude", "Log", "Journal", "Quests"]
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
		if nt.has("sheet"):
			tb.characters[int(added.id)] = Character.from_dict(nt.sheet)
	for k in seats:
		seats[k].tokens = (seats[k].get("tokens", []) as Array).map(func(x): return remap.get(int(x), -1)).filter(func(x): return x >= 0)
	tb.state.seats = seats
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


## Filled in by the end-session wizard (step 9 C).
func end_session_wizard() -> void:
	var c := camp()
	var v: VBoxContainer = tb._open_modal("End session %d" % c.session)
	v.add_child(_t("What happened this session? (goes into the campaign log)"))
	var te := TextEdit.new()
	te.custom_minimum_size = Vector2(520, 120)
	te.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	v.add_child(te)
	var r := HBoxContainer.new()
	v.add_child(r)
	r.add_child(tb._button("End session", func():
		c.end_session(te.text.strip_edges())
		save_now()
		tb._close_modal()
		tb._log("[color=#e2b55a]Session %d ended.[/color]" % c.session)
		refresh()))
	r.add_child(tb._button("Cancel", tb._close_modal))


# ---------------------------------------------------------------- interlude (step 9 C)

func _interlude_tab() -> void:
	body.add_child(_t(_dim("Interludes come with the end-session wizard.")))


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
		"camp_journal_edit":
			if not c.edit_journal(str(m.get("eid", "")), str(m.get("text", "")).substr(0, 4000), key, false):
				tb.net.toast(peer, "You can only change your own journal entries.")
			c.save()
	refresh()
