class_name ExpandText
extends VBoxContainer
## A description cut short, with a "More" button in its bottom-right corner that expands it to the
## full text (and "Less" to fold it again). Replaces hovering for more (user's request 2026-12-03).
## Works the same with mouse, touch and controller (the button takes focus).

var label: RichTextLabel
var button: Button
var short_bb := ""
var long_bb := ""
var open := false


static func make(full_bb: String, short_text_bb: String, font_size := 14) -> ExpandText:
	var e := ExpandText.new()
	e.long_bb = full_bb
	e.short_bb = short_text_bb
	e.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.add_theme_constant_override("separation", 0)
	e.label = RichTextLabel.new()
	e.label.bbcode_enabled = true
	e.label.fit_content = true
	e.label.scroll_active = false
	e.label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	e.label.add_theme_font_size_override("normal_font_size", font_size)
	e.label.add_theme_font_size_override("bold_font_size", font_size)
	e.label.add_theme_font_size_override("italics_font_size", font_size)
	e.label.text = short_text_bb
	e.add_child(e.label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	e.add_child(row)
	e.button = Button.new()
	e.button.name = "Expand"
	e.button.text = "More ▾"
	e.button.flat = true
	e.button.add_theme_font_size_override("font_size", maxi(12, font_size - 1))
	e.button.tooltip_text = "Show the whole description"
	e.button.pressed.connect(e.toggle)
	row.add_child(e.button)
	return e


func toggle() -> void:
	open = not open
	label.text = long_bb if open else short_bb
	button.text = "Less ▴" if open else "More ▾"
	button.tooltip_text = "Fold the description" if open else "Show the whole description"
