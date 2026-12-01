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

# --- Fantasy parchment look (0.23): dark wood behind, parchment panels, gold-trimmed wooden
# buttons, Cinzel headings + Alegreya body. Labels default to dark ink (they sit on parchment);
# the "OnWood" label variation is for text straight on the wood background.

const INK_BROWN := Color("3a2814")
const PARCH_TEXT := Color("f3e4c0")
const TRIM := Color("c4964a")
const UI := "res://assets/ui/"


static func font(name: String, weight := 400) -> Font:
	var f := FontVariation.new()
	f.base_font = load(UI + "fonts/%s.ttf" % name)
	f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return f


static func icon(name: String) -> Texture2D:
	return load(UI + "icons/%s.svg" % name)


static func _tex(file: String, margin: int, content := 10) -> StyleBoxTexture:
	var s := StyleBoxTexture.new()
	s.texture = load(UI + "tex/" + file)
	s.set_texture_margin_all(margin)
	s.set_content_margin_all(content)
	return s


static func parchment(font_size := 18) -> Theme:
	var t := Theme.new()
	t.default_font = font("Alegreya", 500)
	t.default_font_size = font_size
	var focus := _box(Color(0, 0, 0, 0), Color("ffd27a"), 3, 9)
	focus.set_expand_margin_all(3)
	for type in ["Button", "OptionButton", "MenuButton"]:
		var n := _tex("btn.png", 12, 10)
		n.content_margin_left = 16
		n.content_margin_right = 16
		t.set_stylebox("normal", type, n)
		var h := n.duplicate()
		h.texture = load(UI + "tex/btn_hover.png")
		t.set_stylebox("hover", type, h)
		var pr := n.duplicate()
		pr.texture = load(UI + "tex/btn_pressed.png")
		t.set_stylebox("pressed", type, pr)
		t.set_stylebox("hover_pressed", type, pr)
		var di := n.duplicate()
		di.texture = load(UI + "tex/btn_disabled.png")
		t.set_stylebox("disabled", type, di)
		t.set_stylebox("focus", type, focus)
		t.set_color("font_color", type, PARCH_TEXT)
		t.set_color("font_hover_color", type, Color("fff6dc"))
		t.set_color("font_focus_color", type, Color("fff6dc"))
		t.set_color("font_pressed_color", type, INK_BROWN)
		t.set_color("font_hover_pressed_color", type, INK_BROWN)
		t.set_color("font_disabled_color", type, Color("8a7a60"))
		t.set_color("icon_normal_color", type, Color("e8c47c"))
		t.set_color("icon_hover_color", type, Color("ffe2a0"))
		t.set_color("icon_focus_color", type, Color("ffe2a0"))
		t.set_color("icon_pressed_color", type, INK_BROWN)
		t.set_color("icon_hover_pressed_color", type, INK_BROWN)
		t.set_color("icon_disabled_color", type, Color("6e604a"))
		t.set_constant("h_separation", type, 10)
	t.set_stylebox("panel", "PanelContainer", _tex("parchment.png", 40, 34))
	t.set_color("font_color", "Label", INK_BROWN)
	t.set_type_variation("Title", "Label")
	t.set_font("font", "Title", font("Cinzel", 700))
	t.set_font_size("font_size", "Title", 46)
	t.set_color("font_color", "Title", Color("6e4415"))
	t.set_color("font_shadow_color", "Title", Color(1, 0.95, 0.8, 0.5))
	t.set_constant("shadow_offset_y", "Title", 1)
	t.set_type_variation("Heading", "Label")
	t.set_font("font", "Heading", font("Cinzel", 600))
	t.set_font_size("font_size", "Heading", 22)
	t.set_color("font_color", "Heading", Color("6e4415"))
	t.set_type_variation("Subtitle", "Label")
	t.set_font("font", "Subtitle", font("Alegreya-Italic", 500))
	t.set_color("font_color", "Subtitle", Color("6b5232"))
	t.set_type_variation("OnWood", "Label")
	t.set_color("font_color", "OnWood", Color("cdb88e"))
	t.set_color("font_shadow_color", "OnWood", Color(0, 0, 0, 0.7))
	t.set_constant("shadow_offset_y", "OnWood", 1)
	return t


## Full-screen dark wood with a soft vignette; add as the first child of a screen.
static func wood_backdrop() -> Control:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var w := TextureRect.new()
	w.texture = load(UI + "tex/wood_dark.jpg")
	w.stretch_mode = TextureRect.STRETCH_TILE
	w.set_anchors_preset(Control.PRESET_FULL_RECT)
	w.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(w)
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0))
	g.set_color(1, Color(0, 0, 0, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.05, 1.05)
	var v := TextureRect.new()
	v.texture = gt
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(v)
	return root
