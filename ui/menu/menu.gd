extends Control
## Start screen: create a character or open the table.


func _ready() -> void:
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
	sub.text = "Angel's Sword RPG  ·  rules %s  ·  personal build" % rd.version
	sub.add_theme_color_override("font_color", Color("9aa0b4"))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	Session.mode = ""   # the menu's table is offline; "Play online" sets this
	for item in [["Create or edit a character", "res://ui/creator/creator.tscn"],
			["Open the table", "res://ui/table/table.tscn"], ["Play online", "res://ui/lobby/lobby.tscn"]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(360, 56)
		b.add_theme_font_size_override("font_size", 20)
		var path: String = item[1]
		b.pressed.connect(func(): get_tree().change_scene_to_file(path))
		v.add_child(b)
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
