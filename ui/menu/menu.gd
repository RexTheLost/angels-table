extends Control
## Start screen: create a character or open the table.


var update_box: VBoxContainer
var updater: Updater


func _ready() -> void:
	Updater.cleanup()
	theme = UiTheme.make(16)
	# launch option for checks and shortcuts:  "Angels Table.exe" -- --open=table  (or creator)
	for a in OS.get_cmdline_user_args():
		if a == "--open=table":
			Session.go.call_deferred("res://ui/table/table.tscn")
		elif a == "--open=creator":
			Session.go.call_deferred("res://ui/creator/creator.tscn")
		elif a == "--open=campaigns":
			Session.go.call_deferred("res://ui/campaign/campaign_menu.tscn")
		elif a == "--open=lobby":
			Session.go.call_deferred("res://ui/lobby/lobby.tscn")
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
	sub.text = "Angel's Sword RPG  ·  rules %s  ·  version %s%s" % [rd.version, Updater.current_version(), ""]
	sub.add_theme_color_override("font_color", Color("9aa0b4"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	Session.mode = ""   # the menu's table is offline; "Play online" sets this
	Session.campaign = null
	var items := [["Create or edit a character", "res://ui/creator/creator.tscn"],
			["Campaigns", "res://ui/campaign/campaign_menu.tscn"],
			["Open the table", "res://ui/table/table.tscn"], ["Play online", "res://ui/lobby/lobby.tscn"]]
	for item in items:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(360, 56)
		b.add_theme_font_size_override("font_size", 20)
		var path: String = item[1]
		b.pressed.connect(func(): Session.go(path))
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
	if not is_instance_valid(update_box):
		return
	var reinstall := false
	if info.is_empty():
		# phone / Quest: a quiet "Reinstall" lets you check the in-app installer works (or repair the app)
		if Updater.platform() == "windows" or updater.latest.is_empty() or not OS.has_feature("template"):
			return
		info = updater.latest
		reinstall = true
	var l := Label.new()
	if reinstall:
		l.text = "You have the newest version (%s)." % Updater.current_version()
	else:
		l.text = "Version %s is available (you have %s).%s" % [info.version, Updater.current_version(),
			("\n" + str(info.notes)) if str(info.get("notes", "")) != "" else ""]
	l.add_theme_color_override("font_color", Color("9aa0b4") if reinstall else Color("7fcf8a"))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size.x = 360
	update_box.add_child(l)
	var b := Button.new()
	b.text = "Reinstall it (tests the updater)" if reinstall else "Update now"
	b.custom_minimum_size = Vector2(360, 44)
	b.pressed.connect(func():
		b.disabled = true
		updater.progress.connect(func(t): l.text = t)
		var err := await updater.install(info)
		if err != "":
			l.text = err
			b.disabled = false)
	update_box.add_child(b)
