class_name VrKeyboard
extends PanelContainer
## On-screen keyboard for Quest. Pops up while a text box in the UI has focus; each key is sent to
## the UI viewport as a real key event (so LineEdit / text_submitted work unchanged).

signal key(keycode: int, unicode: int)
signal closed

const ROWS := [["1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "+"],
	["q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "'", "⌫"],
	["a", "s", "d", "f", "g", "h", "j", "k", "l", ",", ".", "Enter"],
	["⇧", "z", "x", "c", "v", "b", "n", "m", "?", "!", "/", "Close"]]

var shift := false
var _letters: Array[Button] = []


func _ready() -> void:
	theme = UiTheme.make(24)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.09, 0.12, 0.96)
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(10)
	add_theme_stylebox_override("panel", sb)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	for row in ROWS:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 6)
		v.add_child(h)
		for k in row:
			h.add_child(_key(k))
	var h2 := HBoxContainer.new()
	h2.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(h2)
	var sp := _key(" ")
	sp.text = "space"
	sp.custom_minimum_size.x = 520
	h2.add_child(sp)


func _key(k: String) -> Button:
	var b := Button.new()
	b.text = k
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(70 if k.length() == 1 else 120, 64)
	b.pressed.connect(_press.bind(k))
	if k.length() == 1 and k.to_lower() != k.to_upper():
		_letters.append(b)
	return b


func _press(k: String) -> void:
	match k:
		"⌫":
			key.emit(KEY_BACKSPACE, 0)
		"Enter":
			key.emit(KEY_ENTER, 0)
		"Close":
			closed.emit()
		"⇧":
			shift = not shift
			for b in _letters:
				b.text = b.text.to_upper() if shift else b.text.to_lower()
		_:
			var ch := k.to_upper() if shift else k
			key.emit(OS.find_keycode_from_string(ch.to_upper()) if ch != " " else KEY_SPACE, ch.unicode_at(0))
			if shift:
				_press("⇧")
