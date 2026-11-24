extends Control
## Start screen: create a character or open the table.


var update_box: VBoxContainer
var updater: Updater


## The Android build is the player app (export feature "player_app").
static func is_player_app() -> bool:
	# --phone: try the phone app's menus and layout on the PC (tests)
	return OS.has_feature("player_app") or OS.get_name() == "Android" or OS.get_cmdline_user_args().has("--phone")


func _ready() -> void:
	Updater.cleanup()
	theme = UiTheme.make(16)
	# launch option for checks and shortcuts:  "Angels Table.exe" -- --open=table  (or creator)
	for a in OS.get_cmdline_user_args():
		if a == "--open=table":
			get_tree().change_scene_to_file.call_deferred("res://ui/table/table.tscn")
		elif a == "--open=creator":
			get_tree().change_scene_to_file.call_deferred("res://ui/creator/creator.tscn")
		elif a == "--open=lobby":
			get_tree().change_scene_to_file.call_deferred("res://ui/lobby/lobby.tscn")
	var bg := ColorRect.new()
	bg.color = Color("1b1d26")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	center.add_child(v)
	var title := Label.new()
	title.text = "Angel's Table"
	title.add_theme_font_size_override("font_size", 46)
	title.add_theme_color_override("font_color", Color("e2b55a"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(title)
	var sub := Label.new()
	var rd := RulesData.open()
	sub.text = "Angel's Sword RPG  ·  rules %s  ·  version %s%s" % [rd.version, Updater.current_version(), "  ·  player app" if is_player_app() else ""]
	sub.add_theme_color_override("font_color", Color("9aa0b4"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	Session.mode = ""   # the menu's table is offline; "Play online" sets this
	var items := [["Create or edit a character", "res://ui/creator/creator.tscn"],
			["Open the table", "res://ui/table/table.tscn"], ["Play online", "res://ui/lobby/lobby.tscn"]]
	if is_player_app():
		# phones join games as players: no offline table / GM tools
		items = [["Create or edit a character", "res://ui/creator/creator.tscn"], ["Join a game", "res://ui/lobby/lobby.tscn"]]
	for item in items:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(360, 56)
		b.add_theme_font_size_override("font_size", 20)
		var path: String = item[1]
		b.pressed.connect(func(): get_tree().change_scene_to_file(path))
		v.add_child(b)
	var rep_b := Button.new()
	rep_b.text = "Report a bug / suggestion"
	rep_b.custom_minimum_size = Vector2(360, 40)
	rep_b.pressed.connect(func(): ReportBox.open(self, "main menu"))
	v.add_child(rep_b)
	update_box = VBoxContainer.new()
	v.add_child(update_box)
	var quit := Button.new()
	quit.text = "Quit"
	quit.custom_minimum_size = Vector2(360, 40)
	quit.pressed.connect(func(): get_tree().quit())
	v.add_child(quit)
	# keyboard / controller: D-pad or stick moves between buttons, A presses
	(v.get_child(2) as Button).grab_focus()
	var hint := Label.new()
	hint.text = "Controller: D-pad / left stick to choose, A to press"
	hint.add_theme_color_override("font_color", Color("6c7186"))
	hint.add_theme_font_size_override("font_size", 13)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(hint)
	_check_updates()


## Ask the relay once per run whether a newer build exists; offer it.
static var checked := false


func _check_updates() -> void:
	if checked or OS.get_cmdline_user_args().has("--no-update-check"):
		return
	checked = true
	updater = Updater.new()
	add_child(updater)
	var info := await updater.check()
	if info.is_empty() or not is_instance_valid(update_box):
		return
	var l := Label.new()
	l.text = "Version %s is available (you have %s).%s" % [info.version, Updater.current_version(),
		("\n" + str(info.notes)) if str(info.get("notes", "")) != "" else ""]
	l.add_theme_color_override("font_color", Color("7fcf8a"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 360
	update_box.add_child(l)
	var b := Button.new()
	b.text = "Update now" if Updater.platform() == "windows" else "Download the update"
	b.custom_minimum_size = Vector2(360, 44)
	b.pressed.connect(func():
		b.disabled = true
		updater.progress.connect(func(t): l.text = t)
		var err := await updater.install(info)
		if err != "":
			l.text = err
			b.disabled = false)
	update_box.add_child(b)
