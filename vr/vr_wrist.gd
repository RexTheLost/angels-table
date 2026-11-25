class_name VrWrist
extends PanelContainer
## The left-wrist menu on Quest: your token's HP / AP, End turn, and the VR switches.
## Drawn into its own SubViewport (VrRig shows it on a panel on the left controller).

var rig: Node
var status: Label
var end_btn: Button
var buttons := {}
var speed: HSlider
var speed_label: Label
var _t := 0.0


func _init(r: Node) -> void:
	rig = r


func _ready() -> void:
	theme = UiTheme.make(22)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.1, 0.11, 0.15, 0.95)
	sb.set_corner_radius_all(14)
	sb.set_content_margin_all(14)
	sb.border_color = Color("e2b55a")
	sb.set_border_width_all(2)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	add_child(v)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.add_theme_color_override("font_color", Color("e2b55a"))
	status.text = "Angel's Table"
	v.add_child(status)
	end_btn = _btn(v, "End turn", func(): rig.wrist_action("end_turn"))
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 8)
	g.add_theme_constant_override("v_separation", 8)
	v.add_child(g)
	for row in [["panels", "Panels: on"], ["layout", "Floating"], ["room", "Room"], ["recentre", "Recentre"],
			["tabletop", "Tabletop"], ["life", "Life size"]]:
		buttons[row[0]] = _btn(g, row[1], rig.wrist_action.bind(row[0]))
	# turning: snap steps or smooth, with a speed slider for smooth
	var tr := HBoxContainer.new()
	tr.add_theme_constant_override("separation", 8)
	v.add_child(tr)
	buttons["turn"] = _btn(tr, "Turn: snap", rig.wrist_action.bind("turn"))
	buttons.turn.custom_minimum_size.x = 200
	buttons.turn.size_flags_horizontal = Control.SIZE_FILL
	speed = HSlider.new()
	speed.min_value = 20
	speed.max_value = 240
	speed.step = 10
	speed.value = rig.turn_speed
	speed.focus_mode = Control.FOCUS_NONE
	speed.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed.custom_minimum_size.y = 40
	speed.value_changed.connect(func(x): rig.turn_speed = x; rig._save_prefs())
	tr.add_child(speed)
	speed_label = Label.new()
	speed_label.custom_minimum_size.x = 80
	tr.add_child(speed_label)


func _btn(parent: Control, text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(240, 58)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_redraw()


func _redraw() -> void:
	_t = 0.25
	buttons.panels.text = "Panels: on" if rig.panels_on else "Panels: off"
	buttons.layout.text = "Table screens" if rig.layout == "screens" else "Floating"
	buttons.room.text = "Passthrough" if rig.passthrough else "Room"
	buttons.turn.text = "Turn: smooth" if rig.turn_mode == "smooth" else "Turn: snap"
	speed.editable = rig.turn_mode == "smooth"
	speed.modulate.a = 1.0 if rig.turn_mode == "smooth" else 0.4
	speed_label.text = "%d°/s" % int(rig.turn_speed)
	var t: Node = rig.table
	end_btn.visible = t != null and t.in_combat()
	if t == null:
		status.text = "Angel's Table"
		return
	var online := ""
	if t.net:
		online = ("Online: connected (room %s)
" % t.net.link.code) if t.net.link.open else ("Online: NOT connected - %s
" % str(t.net.status_text).left(60))
	var id: int = t.selected
	if t.is_client() and not t.my_tokens.is_empty() and not t.my_tokens.has(id):
		id = int(t.my_tokens[0])
	var tok: Dictionary = t.state.token(id) if id >= 0 else {}
	if tok.is_empty():
		status.text = online + "No token selected"
		return
	var line := "%s   HP %d / %d" % [tok.get("name", "?"), int(tok.get("hp", 0)), int(tok.get("max_hp", tok.get("hp", 0)))]
	if t.in_combat():
		var cur := int(t.cmb().current_id())
		line += "\n" + ("Your turn" if cur == id else "Waiting: %s" % t.state.token(cur).get("name", "?"))
		line += "   AP %d   RP %d" % [int(tok.get("ap", 0)), int(tok.get("rp", 0))]
	status.text = online + line
