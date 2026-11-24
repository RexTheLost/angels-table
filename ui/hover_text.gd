class_name HoverText
extends CanvasLayer
## App-wide: when the pointer is over a Label or Button whose text is cut off (clip_text or
## text-overrun trimming), the full text is shown in a panel laid over it, as wide as it needs
## (wrapping at the screen edge). On a phone a tap counts as the hover. Added by Session.

var _panel: PanelContainer
var _label: Label
var _for: Control = null
var _tap_pos := Vector2(-1, -1)   # touch: last tap position (no hover without a mouse)


func _ready() -> void:
	layer = 120
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.1, 0.14, 0.97)
	sb.border_color = Color("e2b55a")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	_panel.add_theme_stylebox_override("panel", sb)
	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_label)
	_panel.visible = false
	add_child(_panel)


## The full text of c if it doesn't fit, else "".
static func cut_text(c: Control) -> String:
	var text := ""
	var trims := false
	if c is Label:
		var l := c as Label
		text = l.text
		trims = (l.clip_text or l.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING) and l.autowrap_mode == TextServer.AUTOWRAP_OFF
	elif c is Button and not (c is OptionButton):
		var b := c as Button
		text = b.text
		trims = b.clip_text or b.text_overrun_behavior != TextServer.OVERRUN_NO_TRIMMING
	if not trims or text.strip_edges() == "":
		return ""
	var font := c.get_theme_font("font")
	var fs := c.get_theme_font_size("font_size")
	var room := c.size.x - (16.0 if c is Button else 0.0)
	return text if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > room + 1.0 else ""


func _input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed:
		_tap_pos = ev.position


func _process(_dt: float) -> void:
	var vp := get_viewport()
	var c := vp.gui_get_hovered_control()
	if c == null and _tap_pos.x >= 0:
		c = _control_at(vp.get_final_transform().affine_inverse() * _tap_pos)
	var full := cut_text(c) if c != null and c.is_visible_in_tree() else ""
	if full == "":
		_panel.visible = false
		_for = null
		return
	if c == _for and _panel.visible:
		return
	_for = c
	_label.text = full
	_label.add_theme_font_override("font", c.get_theme_font("font"))
	_label.add_theme_font_size_override("font_size", c.get_theme_font_size("font_size"))
	_label.add_theme_color_override("font_color", c.get_theme_color("font_color"))
	var screen := vp.get_visible_rect().size
	var want := c.get_theme_font("font").get_string_size(full, HORIZONTAL_ALIGNMENT_LEFT, -1, c.get_theme_font_size("font_size")).x + 18.0
	var w := minf(want, screen.x - 16.0)
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if want > w else TextServer.AUTOWRAP_OFF
	_label.custom_minimum_size.x = w - 16.0 if want > w else 0.0
	_panel.size = Vector2.ZERO
	_panel.reset_size()
	var r := c.get_global_rect()
	var pos := Vector2(clampf(r.position.x, 8.0, screen.x - w - 8.0), r.position.y)
	_panel.position = pos
	_panel.visible = true
	await get_tree().process_frame     # wrapped height is known a frame later
	if is_instance_valid(_panel) and _panel.position.y + _panel.size.y > screen.y - 4.0:
		_panel.position.y = maxf(4.0, screen.y - 4.0 - _panel.size.y)


## Topmost visible Label / Button under p (canvas coordinates), for taps.
func _control_at(p: Vector2) -> Control:
	var best: Control = null
	var stack: Array = [get_tree().root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		for ch in n.get_children():
			if ch is CanvasItem and not (ch as CanvasItem).visible:
				continue
			if ch is Window:
				continue
			if (ch is Label or ch is Button) and (ch as Control).get_global_rect().has_point(p):
				best = ch
			stack.push_back(ch)
	return best
