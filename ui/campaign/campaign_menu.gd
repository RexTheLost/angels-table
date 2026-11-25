extends Control
## "Campaigns": start a new campaign or open one, to play here (everyone at this device) or host
## it online (players join with the campaign's room code; it keeps the same code every session).

var list_box: VBoxContainer
var name_edit: LineEdit
var msg: Label


func _ready() -> void:
	theme = UiTheme.make(16)
	var bg := ColorRect.new()
	bg.color = Color("1b1d26")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	v.custom_minimum_size.x = 640
	center.add_child(v)
	var title := Label.new()
	title.text = "Campaigns"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color("e2b55a"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Label.new()
	sub.text = "You are the GM. The campaign keeps its maps, the party's sheets, the story log, quests and notes on this device."
	sub.add_theme_color_override("font_color", Color("9aa0b4"))
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(sub)
	var nr := HBoxContainer.new()
	v.add_child(nr)
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "New campaign's name"
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_submitted.connect(func(_t): _create())
	nr.add_child(name_edit)
	nr.add_child(_button("Start new campaign", _create))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size.y = 360
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	list_box = VBoxContainer.new()
	list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_box.add_theme_constant_override("separation", 8)
	sc.add_child(list_box)
	msg = Label.new()
	msg.add_theme_color_override("font_color", Color("ee7a6e"))
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(msg)
	var back := _button("Back", func(): Session.go("res://ui/menu/menu.tscn"))
	v.add_child(back)
	_fill()
	var first := list_box.find_children("*", "Button", true, false)
	if not first.is_empty():
		(first[0] as Button).grab_focus()
	else:
		name_edit.grab_focus()


func _button(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size.y = 44
	b.pressed.connect(cb)
	return b


func _fill() -> void:
	for c in list_box.get_children():
		c.queue_free()
	var all := Campaign.list_all()
	if all.is_empty():
		var l := Label.new()
		l.text = "No campaigns yet. Give one a name above and start it."
		l.add_theme_color_override("font_color", Color("9aa0b4"))
		list_box.add_child(l)
		return
	for c in all:
		var row := PanelContainer.new()
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		row.add_child(h)
		var l := Label.new()
		l.text = "%s   ·   %s" % [c.name, ("session %d" % int(c.sessions)) if int(c.sessions) > 0 else "not played yet"]
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.clip_text = true
		h.add_child(l)
		h.add_child(_button("Play here", _open.bind(str(c.dir), false)))
		h.add_child(_button("Host online", _open.bind(str(c.dir), true)))
		list_box.add_child(row)


func _create() -> void:
	var t := name_edit.text.strip_edges()
	if t == "":
		msg.text = "Give the campaign a name first."
		name_edit.grab_focus()
		return
	var c := Campaign.create(t)
	name_edit.text = ""
	msg.text = ""
	_fill()
	_open(c.dir, false)


## Opens the campaign's current scene on the table, offline or hosted online.
func _open(folder: String, online: bool) -> void:
	var c := Campaign.open(folder)
	if c == null:
		msg.text = "That campaign's files can't be read."
		return
	Session.campaign = c
	if online:
		var room: Dictionary = c.settings.get("room", {}) if typeof(c.settings.get("room")) == TYPE_DICTIONARY else {}
		Session.mode = "host"
		Session.code = str(room.get("code", ""))
		Session.resume_key = str(room.get("key", ""))
	else:
		Session.mode = ""
		Session.code = ""
	Session.go("res://ui/table/table.tscn")
