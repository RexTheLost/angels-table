extends Control
## Quick Play (AI GM): pick the run's options and the party, then straight to the table. The game
## builds the run (rules/quick_run.gd) and the AI GM runs it. Play here, or host it online so
## friends join with the room code (they bring their own character).

const CREATOR := preload("res://ui/creator/creator.gd")
const MAX_PARTY := 6

var rd: RulesData
var opts := {"length": "oneshot", "focus": "mix", "difficulty": "normal", "wipe": "mercy", "tone": "heroic", "level": "new"}
var party: Array = []          # [{"sheet": {...}, "from": "pregen" | "random" | "file"}]
var party_box: VBoxContainer
var msg: Label
var ai_box: VBoxContainer
var llm: LlmClient
var online := false


func _ready() -> void:
	theme = UiTheme.parchment(18)
	rd = RulesData.open()
	llm = LlmClient.new()
	add_child(llm)
	var saved = Session.settings.get("quick", {})
	if typeof(saved) == TYPE_DICTIONARY:
		for k in opts:
			if saved.has(k):
				opts[k] = str(saved[k])
	var v := UiTheme.screen(self, "Quick Play", "perspective-dice-six-faces-random", 980)
	var sub := Label.new()
	sub.text = "Jump into a game the AI GM runs. The game builds the adventure: places, maps and fights sized to your party."
	sub.theme_type_variation = "Subtitle"
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 560
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	sc.add_child(body)
	# ---- the run
	body.add_child(_head("The run"))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	body.add_child(grid)
	_choice(grid, "Length", "length", QuickRun.LENGTH, {"endless": "Endless campaign (coming next)"})
	_choice(grid, "Focus", "focus", QuickRun.FOCUS)
	var diffs := {}
	for k in QuickRun.DIFFICULTY:
		diffs[k] = QuickRun.DIFFICULTY[k].label
	_choice(grid, "Difficulty", "difficulty", diffs, {"adaptive": "Adaptive (coming next)"})
	_choice(grid, "If the party falls", "wipe", QuickRun.WIPE)
	var tones := {}
	for k in AiGm.TONES:
		tones[k] = str(k).capitalize()
	_choice(grid, "Tone", "tone", tones)
	var lv := {}
	for k in Pregens.LEVELS:
		lv[k] = Pregens.LEVELS[k].label
	_choice(grid, "Power level", "level", lv)
	# ---- the party
	body.add_child(_head("The party"))
	var hint := Label.new()
	hint.text = "Up to %d characters at this device. Playing online? Friends who join bring their own." % MAX_PARTY
	hint.theme_type_variation = "Hint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(hint)
	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 10)
	body.add_child(add_row)
	var pg := UiTheme.button("Ready-made hero", "swordman", _pregen_picker)
	pg.name = "AddPregen"
	add_row.add_child(pg)
	var rn := UiTheme.button("Random hero", "perspective-dice-six-faces-random", _random_picker)
	rn.name = "AddRandom"
	add_row.add_child(rn)
	add_row.add_child(UiTheme.button("My character", "scroll-unfurled", _file_picker))
	party_box = VBoxContainer.new()
	party_box.name = "Party"
	body.add_child(party_box)
	# ---- the AI GM
	body.add_child(_head("The AI GM"))
	ai_box = VBoxContainer.new()
	body.add_child(ai_box)
	_fill_ai()
	# ---- start
	msg = Label.new()
	msg.theme_type_variation = "Error"
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(msg)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	row.add_child(UiTheme.button("Back", "return-arrow", func(): Session.go("res://ui/menu/menu.tscn")))
	var go := UiTheme.button("Play here", "round-table", func(): start(false))
	go.name = "PlayHere"
	row.add_child(go)
	row.add_child(UiTheme.button("Host online", "globe", func(): start(true)))
	_fill_party()
	pg.grab_focus.call_deferred()


func _head(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.theme_type_variation = "HeaderMedium"
	l.add_theme_font_override("font", UiTheme.font("Cinzel", 600))
	l.add_theme_font_size_override("font_size", 22)
	return l


func _choice(grid: GridContainer, label: String, key: String, items: Dictionary, disabled := {}) -> OptionButton:
	var l := Label.new()
	l.text = label
	grid.add_child(l)
	var o := OptionButton.new()
	o.name = "Opt_" + key
	o.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for k in items:
		o.add_item(str(items[k]))
		o.set_item_metadata(o.item_count - 1, k)
		if str(k) == str(opts[key]):
			o.select(o.item_count - 1)
	for k in disabled:
		o.add_item(str(disabled[k]))
		o.set_item_metadata(o.item_count - 1, k)
		o.set_item_disabled(o.item_count - 1, true)
	o.item_selected.connect(func(i):
		opts[key] = str(o.get_item_metadata(i))
		_save_opts()
		if key == "level":
			_rebuild_party())
	grid.add_child(o)
	return o


func _save_opts() -> void:
	Session.settings.quick = opts.duplicate()
	Session.save_settings()


# ---------------------------------------------------------------- party

func _fill_party() -> void:
	for c in party_box.get_children():
		c.queue_free()
	if party.is_empty():
		var l := Label.new()
		l.text = "No one yet: add a ready-made hero, a random one or your own character."
		l.theme_type_variation = "Hint"
		party_box.add_child(l)
	for i in party.size():
		var p: Dictionary = party[i]
		var sh: Dictionary = p.sheet
		var row := PanelContainer.new()
		row.theme_type_variation = "Row"
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		row.add_child(h)
		var l := Label.new()
		var ch := Character.from_dict(sh)
		l.text = "%s   ·   %s   ·   HP %d   ·   Spirit Core %d" % [ch.name, str(p.get("desc", "")), ch.max_hp(), int(sh.get("spirit_core", 0))]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		h.add_child(l)
		var idx := i
		h.add_child(UiTheme.button("Remove", "cross-mark", func():
			party.remove_at(idx)
			_fill_party()))
		party_box.add_child(row)


## The power level changed: pregens and random heroes are rebuilt at the new EXP (own sheets stay).
func _rebuild_party() -> void:
	for p in party:
		if str(p.from) == "pregen":
			p.sheet = AutoBuilder.sheet(Pregens.make(rd, int(p.index), Pregens.extra_for(str(opts.level))))
		elif str(p.from) == "random":
			p.sheet = AutoBuilder.sheet(AutoBuilder.make(rd, str(p.role), int(p.seed), str(p.race), str(p.sheet.name), Pregens.extra_for(str(opts.level))))
	_fill_party()


func _full() -> bool:
	if party.size() >= MAX_PARTY:
		msg.text = "The party is full (%d)." % MAX_PARTY
		return true
	return false


func add_pregen(i: int) -> void:
	if _full():
		return
	var info: Dictionary = Pregens.all()[i]
	var b := Pregens.make(rd, i, Pregens.extra_for(str(opts.level)))
	party.append({"sheet": AutoBuilder.sheet(b), "from": "pregen", "index": i,
		"desc": "%s %s" % [str(b.race().get("name", "")), AutoBuilder.ROLES[info.role].label.to_lower()]})
	msg.text = ""
	_fill_party()


func add_random(role: String, race := "", seed_value := -1) -> void:
	if _full():
		return
	if seed_value < 0:
		seed_value = randi()
	var b := AutoBuilder.make(rd, role, seed_value, race, "", Pregens.extra_for(str(opts.level)))
	var taken: Array = party.map(func(p): return str(p.sheet.get("name", "")))
	if taken.has(b.name):
		b.name = AutoBuilder.name_not_in(taken, seed_value)
	party.append({"sheet": AutoBuilder.sheet(b), "from": "random", "role": role, "race": race, "seed": seed_value,
		"desc": "%s %s" % [str(b.race().get("name", "")), AutoBuilder.ROLES[role].label.to_lower()]})
	msg.text = ""
	_fill_party()


func _popup(title: String) -> Array:
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.5)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var p := PanelContainer.new()
	p.custom_minimum_size = Vector2(860, 0)
	center.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(_head(title))
	return [shade, v]


func _pregen_picker() -> void:
	var pv := _popup("Ready-made heroes")
	var shade: Control = pv[0]
	var v: VBoxContainer = pv[1]
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 460
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	var g := GridContainer.new()
	g.name = "Pregens"
	g.columns = 2
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	sc.add_child(g)
	var races := {}
	for r in rd.get_list("primary_races"):
		races[str(r.primaryRaceId)] = str(r.name)
	var first: Button = null
	var all := Pregens.all()
	for i in all.size():
		var p: Dictionary = all[i]
		var b := Button.new()
		b.text = "%s\n%s %s: %s" % [p.name, races.get(p.race, p.race), AutoBuilder.ROLES[p.role].label.to_lower(), p.blurb]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.custom_minimum_size = Vector2(400, 64)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var idx := i
		b.pressed.connect(func():
			shade.queue_free()
			add_pregen(idx))
		g.add_child(b)
		if first == null:
			first = b
	v.add_child(UiTheme.button("Cancel", "return-arrow", shade.queue_free))
	first.grab_focus.call_deferred()


func _random_picker() -> void:
	var pv := _popup("Random hero")
	var shade: Control = pv[0]
	var v: VBoxContainer = pv[1]
	var l := Label.new()
	l.text = "Pick a role; the race, stats, classes, skills and gear are rolled for you at the run's power level."
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(l)
	var ra := OptionButton.new()
	ra.add_item("Any race")
	ra.set_item_metadata(0, "")
	for r in rd.get_list("primary_races"):
		ra.add_item(str(r.name))
		ra.set_item_metadata(ra.item_count - 1, str(r.primaryRaceId))
	v.add_child(ra)
	var g := GridContainer.new()
	g.columns = 4
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	var first: Button = null
	for k in AutoBuilder.ROLES:
		var b := Button.new()
		b.text = AutoBuilder.ROLES[k].label
		b.custom_minimum_size = Vector2(190, 48)
		var role: String = k
		b.pressed.connect(func():
			var race := str(ra.get_item_metadata(ra.selected))
			shade.queue_free()
			add_random(role, race))
		g.add_child(b)
		if first == null:
			first = b
	v.add_child(UiTheme.button("Cancel", "return-arrow", shade.queue_free))
	first.grab_focus.call_deferred()


func _file_picker() -> void:
	if _full():
		return
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.current_dir = CREATOR.save_dir()
	fd.filters = PackedStringArray(["*.json ; Character"])
	fd.size = Vector2i(800, 500)
	fd.file_selected.connect(func(path):
		fd.queue_free()
		add_file(path))
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func add_file(path: String) -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY or str(d.get("name", "")) == "":
		msg.text = "That isn't a character file."
		return
	var ch := Character.from_dict(d)
	party.append({"sheet": d, "from": "file", "desc": "your character"})
	msg.text = "" if bool(d.get("complete", true)) else "%s is a draft: some creation steps aren't finished." % ch.name
	_fill_party()


# ---------------------------------------------------------------- AI GM settings

## The run's AI GM: remembered between runs (Session.settings.quick_ai; API keys stay in the
## device's key store like the campaign AI GM settings).
func ai_cfg() -> Dictionary:
	var cf = Session.settings.get("quick_ai", {})
	if typeof(cf) != TYPE_DICTIONARY or cf.is_empty():
		cf = {"provider": "ollama", "url": LlmClient.default_url("ollama"), "model": ""}
		Session.settings.quick_ai = cf
	return cf


func _save_ai() -> void:
	Session.save_settings()


func _fill_ai() -> void:
	for c in ai_box.get_children():
		c.queue_free()
	var cf := ai_cfg()
	var hint := Label.new()
	hint.text = "Bring your own model: Ollama on this PC, or an API with your own key. It stays on this device."
	hint.theme_type_variation = "Hint"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ai_box.add_child(hint)
	var po := OptionButton.new()
	po.name = "Provider"
	var provs := ["ollama", "openai", "anthropic", "scripted"]
	for p in ["Ollama (your own PC)", "OpenAI-compatible API (OpenRouter, Groq, LM Studio...)", "Anthropic API", "No AI: scripted GM (built in, no model needed)"]:
		po.add_item(p)
	po.select(maxi(0, provs.find(str(cf.get("provider", "ollama")))))
	po.item_selected.connect(func(i):
		cf.provider = provs[i]
		cf.url = LlmClient.default_url(provs[i]) if provs[i] != "scripted" else ""
		cf.model = ""
		_save_ai()
		_fill_ai())
	ai_box.add_child(po)
	var hc := CheckBox.new()
	hc.name = "AiHeroes"
	hc.text = "Watch mode: the AI plays the heroes too"
	hc.tooltip_text = "Nobody needs to touch anything: the AI takes the heroes' turns and rolls their checks while the GM side plays the enemies."
	hc.button_pressed = bool(cf.get("heroes", false))
	hc.toggled.connect(func(on): cf.heroes = on; _save_ai())
	ai_box.add_child(hc)
	if str(cf.get("provider", "")) == "scripted":
		var sl := Label.new()
		sl.name = "ScriptedNote"
		sl.text = "The scripted GM runs the run from the game's own plan: set scenes, hooks, obstacles and checks, the planned fights and the ending, with enemies played by simple rules. No typing needed, nothing to install. Less surprising than a real model."
		sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		ai_box.add_child(sl)
		return
	var ur := HBoxContainer.new()
	ai_box.add_child(ur)
	var ul := Label.new()
	ul.text = "Address "
	ur.add_child(ul)
	var ue := LineEdit.new()
	ue.text = str(cf.get("url", ""))
	ue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ue.text_changed.connect(func(x): cf.url = x.strip_edges(); _save_ai())
	ur.add_child(ue)
	if str(cf.get("provider", "ollama")) != "ollama":
		var kr := HBoxContainer.new()
		ai_box.add_child(kr)
		var kl := Label.new()
		kl.text = "API key "
		kr.add_child(kl)
		var ke := LineEdit.new()
		ke.secret = true
		ke.placeholder_text = "stored only on this device"
		ke.text = AiDirector.key_for(str(cf.provider))
		ke.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var prov := str(cf.provider)
		ke.text_changed.connect(func(x): AiDirector.set_key(prov, x))
		kr.add_child(ke)
	var mr := HBoxContainer.new()
	mr.add_theme_constant_override("separation", 8)
	ai_box.add_child(mr)
	var ml := Label.new()
	ml.text = "Model "
	mr.add_child(ml)
	var me := LineEdit.new()
	me.name = "Model"
	me.text = str(cf.get("model", ""))
	me.placeholder_text = "e.g. gemma4:e2b"
	me.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	me.text_changed.connect(func(x): cf.model = x.strip_edges(); _save_ai())
	mr.add_child(me)
	var models_box := HFlowContainer.new()
	var res := Label.new()
	res.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	mr.add_child(UiTheme.button("Find models", "magnifying-glass", func():
		llm.configure(cf, AiDirector.key_for(str(cf.provider)))
		for ch in models_box.get_children():
			ch.queue_free()
		res.text = "Looking..."
		var names: Array = await llm.list_models()
		res.text = "" if not names.is_empty() else "No models found at that address (is it running? the right key?)."
		for n in names.slice(0, 40):
			var nm := str(n)
			var b := Button.new()
			b.text = nm
			b.pressed.connect(func(): cf.model = nm; me.text = nm; _save_ai())
			models_box.add_child(b)))
	mr.add_child(UiTheme.button("Test", "quill-ink", func():
		llm.configure(cf, AiDirector.key_for(str(cf.provider)))
		res.text = "Asking the model..."
		var r2: Dictionary = await llm.chat([{"role": "user", "content": 'Reply with the JSON {"ok": true}'}], true, 30)
		res.text = ("It answers. Ready to play." if r2.ok else str(r2.error))))
	ai_box.add_child(models_box)
	ai_box.add_child(res)


# ---------------------------------------------------------------- start

## Builds the run, saves it as a campaign and opens the table (here, or hosted online).
func start(host: bool, root := "") -> Campaign:
	if party.is_empty() and not host:
		msg.text = "Add at least one hero to the party (or host online and let friends bring theirs)."
		return null
	var cf := ai_cfg()
	if str(cf.get("provider", "")) != "scripted" and str(cf.get("model", "")).strip_edges() == "":
		_no_model_dialog(host)
		return null
	_save_opts()
	var sheets := party.map(func(p): return p.sheet)
	var catalog = JSON.parse_string(FileAccess.get_file_as_string("res://data/props.json"))
	var plan := QuickRun.plan(rd, sheets if not sheets.is_empty() else [{"spirit_core": 1000}], opts, randi())
	var c := QuickRun.create_campaign(plan, catalog if catalog is Array else [], {"provider": cf.provider, "url": cf.url, "model": cf.model, "heroes": bool(cf.get("heroes", false))}, root)
	Session.campaign = c
	Session.quick_party = sheets
	if host:
		Session.mode = "host"
		Session.code = ""
		Session.resume_key = ""
	else:
		Session.mode = ""
		Session.code = ""
	Session.go("res://ui/table/table.tscn")
	return c


## Start pressed with no model: set one up, or play with the scripted GM.
func _no_model_dialog(host: bool) -> void:
	var pop := ConfirmationDialog.new()
	pop.name = "NoModel"
	pop.title = "No model set up"
	pop.dialog_text = "The AI GM needs a model (Ollama on this PC, or an API with your key).
Or play now with the built-in scripted GM: no model needed."
	pop.ok_button_text = "Play with the scripted GM"
	pop.cancel_button_text = "Set one up"
	add_child(pop)
	pop.confirmed.connect(func():
		pop.queue_free()
		use_scripted()
		start(host))
	pop.canceled.connect(func():
		pop.queue_free()
		msg.text = "Pick a model below (Find models), then start."
		var me := ai_box.find_child("Model", true, false)
		if me:
			me.grab_focus())
	pop.popup_centered()


func use_scripted() -> void:
	var cf := ai_cfg()
	cf.provider = "scripted"
	cf.url = ""
	cf.model = ""
	_save_ai()
	_fill_ai()
