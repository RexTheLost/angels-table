extends Control
## "Play online": host a table as the GM, or join one with a room code and your character.
## Remembers your name, the last room you hosted (to come back to it) and the last one you joined.

var name_edit: LineEdit
var code_edit: LineEdit
var char_pick: OptionButton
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
	v.custom_minimum_size.x = 520
	center.add_child(v)
	var title := Label.new()
	title.text = "Play online"
	title.add_theme_font_size_override("font_size", 38)
	title.add_theme_color_override("font_color", Color("e2b55a"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)

	var nr := HBoxContainer.new()
	v.add_child(nr)
	var nl := Label.new()
	nl.text = "Your name  "
	nr.add_child(nl)
	name_edit = LineEdit.new()
	name_edit.text = Session.player_name()
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_edit.text_changed.connect(func(t): Session.settings.name = t.strip_edges(); Session.save_settings())
	nr.add_child(name_edit)

	var host: Button = null
	if not preload("res://ui/menu/menu.gd").is_player_app():
		v.add_child(_section("Run the game (you are the GM)"))
		host = _button("Host a new table", _host_new)
		v.add_child(host)
		var last: Dictionary = Session.settings.get("last_host", {})
		if not last.is_empty():
			v.add_child(_button("Reopen my last room (%s)" % last.get("code", "?"), func(): _host(str(last.code), str(last.key))))

	v.add_child(_section("Join a table (you are a player)"))
	var cr := HBoxContainer.new()
	v.add_child(cr)
	code_edit = LineEdit.new()
	code_edit.placeholder_text = "Room code, e.g. K7M2QX"
	code_edit.max_length = 6
	code_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	code_edit.text = str(Session.settings.get("last_join", {}).get("code", ""))
	cr.add_child(code_edit)
	char_pick = OptionButton.new()
	char_pick.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(char_pick)
	_fill_characters()
	v.add_child(_button("Join", _join))
	msg = Label.new()
	msg.add_theme_color_override("font_color", Color("ee7a6e"))
	msg.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(msg)
	v.add_child(_button("Back", func(): get_tree().change_scene_to_file("res://ui/menu/menu.tscn")))
	var hint := Label.new()
	hint.text = "Rejoining with the same PC gives you your character back. Typing needs a keyboard (or Steam's on-screen one)."
	hint.add_theme_color_override("font_color", Color("6c7186"))
	hint.add_theme_font_size_override("font_size", 13)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(hint)
	if host:
		host.grab_focus()
	else:
		code_edit.grab_focus()


func _section(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", Color("9aa0b4"))
	return l


func _button(t: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = t
	b.custom_minimum_size.y = 44
	b.pressed.connect(cb)
	return b


static func characters_dir() -> String:
	if OS.has_feature("template"):
		return preload("res://ui/session.gd").app_dir().path_join("characters")
	return ProjectSettings.globalize_path("res://saves/characters")


func _fill_characters() -> void:
	char_pick.clear()
	char_pick.add_item("Bring no character (the GM gives you one)")
	char_pick.set_item_metadata(0, "")
	var last := str(Session.settings.get("last_join", {}).get("sheet", ""))
	if DirAccess.dir_exists_absolute(characters_dir()):
		for f in DirAccess.get_files_at(characters_dir()):
			if not f.ends_with(".json"):
				continue
			var path := characters_dir().path_join(f)
			var d = JSON.parse_string(FileAccess.get_file_as_string(path))
			if typeof(d) != TYPE_DICTIONARY:
				continue
			char_pick.add_item("Bring %s" % d.get("name", f))
			char_pick.set_item_metadata(char_pick.item_count - 1, path)
			if path == last:
				char_pick.select(char_pick.item_count - 1)
	if last == "" and char_pick.item_count > 1:
		char_pick.select(1)   # first time: bring your first character


func _host_new() -> void:
	_host("", "")


func _host(code: String, key: String) -> void:
	Session.mode = "host"
	Session.code = code
	Session.resume_key = key
	get_tree().change_scene_to_file("res://ui/table/table.tscn")


func _join() -> void:
	var c := code_edit.text.strip_edges().to_upper()
	if not NetLink.is_code(c):
		msg.text = "A room code is 6 letters / digits (no I, O, 0 or 1)."
		return
	Session.mode = "join"
	Session.code = c
	Session.sheet_path = str(char_pick.get_item_metadata(char_pick.selected))
	get_tree().change_scene_to_file("res://ui/table/table.tscn")
