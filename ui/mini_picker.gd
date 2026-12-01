class_name MiniPicker
extends VBoxContainer
## Choose a 3D mini: a group filter and search, the list, and a turning live preview that cycles
## through the mini's animations (idle, walk, attack, hit). "Automatic" = match the race / type.
## Used by the table (a token's Mini... button) and the character creator.

signal picked(id: String)      # "" = automatic

static var _catalog: Array = []

var current := ""
var group := "All"
var search := ""
var list: ItemList
var preview_root: Node3D
var preview: TokenMini
var label: Label
var _t := 0.0
var _role_i := 0


static func catalog() -> Array:
	if _catalog.is_empty():
		var j = JSON.parse_string(FileAccess.get_file_as_string("res://data/minis.json"))
		_catalog = j if j is Array else []
	return _catalog


static func info(id: String) -> Dictionary:
	for p in catalog():
		if str(p.id) == id:
			return p
	return {}


static func groups() -> Array:
	var out := ["All"]
	for p in catalog():
		if not out.has(str(p.group)):
			out.append(str(p.group))
	return out


func _init(cur := "") -> void:
	current = cur
	add_theme_constant_override("separation", 6)
	var top := HBoxContainer.new()
	add_child(top)
	var go := OptionButton.new()
	var gs := groups()
	for i in gs.size():
		go.add_item(str(gs[i]))
	go.item_selected.connect(func(i):
		group = str(gs[i])
		_fill())
	top.add_child(go)
	var se := LineEdit.new()
	se.placeholder_text = "Search minis"
	se.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	se.clear_button_enabled = true
	se.text_changed.connect(func(t):
		search = t
		_fill())
	top.add_child(se)
	var mid := HBoxContainer.new()
	add_child(mid)
	list = ItemList.new()
	list.custom_minimum_size = Vector2(260, 320)
	list.item_selected.connect(func(i): _show(str(list.get_item_metadata(i))))
	list.item_activated.connect(func(i): picked.emit(str(list.get_item_metadata(i))))
	mid.add_child(list)
	var pv := SubViewportContainer.new()
	pv.custom_minimum_size = Vector2(280, 320)
	pv.stretch = true
	mid.add_child(pv)
	var vp := SubViewport.new()
	vp.own_world_3d = true
	vp.size = Vector2i(280, 320)
	pv.add_child(vp)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.12, 0.13, 0.17)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.environment = e
	vp.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 30, 0)
	vp.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0.75, 2.1)
	cam.rotation_degrees.x = -12
	cam.fov = 40
	vp.add_child(cam)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42
	cyl.bottom_radius = 0.44
	cyl.height = 0.08
	base.mesh = cyl
	base.position.y = 0.04
	vp.add_child(base)
	preview_root = Node3D.new()
	vp.add_child(preview_root)
	label = Label.new()
	add_child(label)
	var row := HBoxContainer.new()
	add_child(row)
	var auto := Button.new()
	auto.text = "Automatic (match race / type)"
	auto.pressed.connect(func(): picked.emit(""))
	row.add_child(auto)
	var use := Button.new()
	use.text = "Use this mini"
	use.pressed.connect(func():
		var sel := list.get_selected_items()
		picked.emit(str(list.get_item_metadata(sel[0])) if not sel.is_empty() else current))
	row.add_child(use)
	_fill()


func _fill() -> void:
	list.clear()
	var words := search.to_lower().strip_edges().split(" ", false)
	for p in catalog():
		if group != "All" and str(p.group) != group:
			continue
		var hay := ("%s %s %s" % [p.name, p.group, p.get("tags", "")]).to_lower()
		var ok := true
		for w in words:
			if not hay.contains(w):
				ok = false
		if not ok:
			continue
		var i := list.add_item(str(p.name))
		list.set_item_metadata(i, str(p.id))
		list.set_item_tooltip(i, str(p.group))
		if str(p.id) == current:
			list.select(i)
	var sel := list.get_selected_items()
	if not sel.is_empty():
		_show(str(list.get_item_metadata(sel[0])))
	elif list.item_count > 0:
		list.select(0)
		_show(str(list.get_item_metadata(0)))


func _show(id: String) -> void:
	if preview:
		preview.queue_free()
		preview = null
	var inf := info(id)
	label.text = "%s — %s" % [inf.get("name", "?"), inf.get("group", "")] if not inf.is_empty() else ""
	if inf.is_empty():
		return
	var ps: PackedScene = load(str(inf.file))
	if ps == null:
		return
	preview = TokenMini.new()
	preview_root.add_child(preview)
	preview.setup(ps.instantiate(), 1, 0.08, inf.get("anims", {}))
	_t = 0.0
	_role_i = 0


func _process(delta: float) -> void:
	if preview == null:
		return
	preview.rotation.y += delta * 0.6
	_t += delta
	if _t > 2.2:
		_t = 0.0
		_role_i = (_role_i + 1) % 4
		match _role_i:
			0: preview.set_moving(false)
			1: preview.set_moving(true)
			2:
				preview.set_moving(false)
				preview.attack()
			3: preview.hit()
