extends SceneTree
## Sheet Maker: renders a filled sheet (parchment, long and one-page), an ink-saving sheet and a
## blank sheet to PDF, and saves each page as a PNG too. Run on the hidden desktop:
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_sheet.gd -- <out_dir>

var out_dir := "D:/AI/scratch/tmp/at_sheet"
var fails := 0


func ok(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond:
		fails += 1


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0:
		out_dir = args[0]
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1200, 800)
	_run.call_deferred()


func _run() -> void:
	var host := Node.new()
	root.add_child(host)
	var rd: RulesData = CharacterBuilder.new().rd
	var d0 = JSON.parse_string(FileAccess.get_file_as_string("res://saves/characters/rhea-unvale.json"))
	var b := CharacterBuilder.from_dict(d0.creation, rd)
	var data := SheetPages.sheet_data(b, d0)
	ok(str(data.name) == "Rhea Unvale" and data.abilities.size() > 0, "sheet data: %s, %d abilities, %d items" % [data.name, data.abilities.size(), data.items.size()])
	for o in [["parchment", true, "letter", "rhea_parchment"], ["parchment", false, "letter", "rhea_onepage"], ["ink", true, "a4", "rhea_ink_a4"], ["parchment", true, "letter", "blank_parchment"], ["ink", true, "letter", "blank_ink"], ["ink", false, "letter", "blank_ink_onepage"]]:
		var sp := SheetPages.new(o[0], o[1], o[2])
		var dd: Dictionary = SheetPages.sheet_data(null) if str(o[3]).begins_with("blank") else data
		var imgs: Array[Image] = await sp.render(host, dd)
		ok(imgs.size() >= 1 and imgs[0].get_width() == sp.page_px().x, "%s: %d page(s)" % [o[3], imgs.size()])
		for i in imgs.size():
			imgs[i].save_png("%s/%s_p%d.png" % [out_dir, o[3], i + 1])
		var pdf := PdfWriter.new()
		for img in imgs:
			pdf.add_image_page(img, sp.page_pt())
		var path := "%s/%s.pdf" % [out_dir, o[3]]
		ok(pdf.save(path) == OK and FileAccess.get_file_as_bytes(path).slice(0, 5).get_string_from_ascii() == "%PDF-", "%s.pdf written" % o[3])
	print("sheet capture: %d failed" % fails)
	quit()
