class_name UiTheme
extends RefCounted
## One high-contrast theme for every screen: selected / toggled = gold with dark text,
## keyboard / controller focus = thick gold outline, hover = lighter background.

const GOLD := Color("e2b55a")
const INK := Color("16171d")
const BTN := Color("2c3042")
const BTN_HOVER := Color("3d4360")
const BTN_DISABLED := Color("23252f")
const PANEL := Color("2e3244")


static func _box(bg: Color, border := Color(0, 0, 0, 0), width := 0, radius := 6) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(radius)
	s.set_content_margin_all(6)
	s.content_margin_left = 10
	s.content_margin_right = 10
	if width > 0:
		s.border_color = border
		s.set_border_width_all(width)
	return s


static func make(font_size := 16) -> Theme:
	var t := Theme.new()
	t.default_font_size = font_size
	var focus := _box(Color(0, 0, 0, 0), GOLD, 3)
	focus.set_expand_margin_all(2)
	for type in ["Button", "OptionButton", "MenuButton", "CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type, _box(BTN))
		t.set_stylebox("hover", type, _box(BTN_HOVER))
		t.set_stylebox("pressed", type, _box(GOLD))
		t.set_stylebox("hover_pressed", type, _box(GOLD.lightened(0.12)))
		t.set_stylebox("disabled", type, _box(BTN_DISABLED))
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, Color(0.93, 0.94, 0.97))
		t.set_color("font_hover_color", type, Color.WHITE)
		t.set_color("font_pressed_color", type, INK)
		t.set_color("font_hover_pressed_color", type, INK)
		t.set_color("font_focus_color", type, Color.WHITE)
		t.set_color("font_disabled_color", type, Color(0.5, 0.52, 0.58))
	# check boxes: keep the box transparent so the tick shows; gold text when ticked
	for type in ["CheckBox", "CheckButton"]:
		t.set_stylebox("normal", type, _box(Color(0, 0, 0, 0)))
		t.set_stylebox("pressed", type, _box(Color(GOLD, 0.18)))
		t.set_stylebox("hover_pressed", type, _box(Color(GOLD, 0.28)))
		t.set_stylebox("hover", type, _box(Color(1, 1, 1, 0.06)))
		t.set_color("font_pressed_color", type, GOLD.lightened(0.2))
		t.set_color("font_hover_pressed_color", type, GOLD.lightened(0.3))
	# text fields and spin boxes
	t.set_stylebox("normal", "LineEdit", _box(Color("1d1f29"), Color("4a5070"), 1))
	t.set_stylebox("focus", "LineEdit", _box(Color("1d1f29"), GOLD, 3))
	# lists: selected row = gold
	t.set_stylebox("panel", "ItemList", _box(Color("1d1f29")))
	t.set_stylebox("selected", "ItemList", _box(GOLD, Color(0, 0, 0, 0), 0, 4))
	t.set_stylebox("selected_focus", "ItemList", _box(GOLD, Color.WHITE, 2, 4))
	t.set_stylebox("focus", "ItemList", _box(Color(0, 0, 0, 0), GOLD, 3))
	t.set_stylebox("hovered", "ItemList", _box(Color(1, 1, 1, 0.08), Color(0, 0, 0, 0), 0, 4))
	t.set_color("font_selected_color", "ItemList", INK)
	t.set_color("font_hovered_color", "ItemList", Color.WHITE)
	# popup menus (OptionButton lists)
	t.set_stylebox("panel", "PopupMenu", _box(Color("1d1f29"), Color("4a5070"), 1))
	t.set_stylebox("hover", "PopupMenu", _box(GOLD, Color(0, 0, 0, 0), 0, 4))
	t.set_color("font_hover_color", "PopupMenu", INK)
	t.set_stylebox("panel", "PanelContainer", _box(PANEL, Color(0, 0, 0, 0), 0))
	return t
