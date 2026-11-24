extends Node3D
## The 3D table (step 4, single player): map, standee tokens, camera, movement ranges, terrain
## painting, and the roll log with a dice roller, skill checks and saves.
##
## Scale: 1 world unit = 1 square = 5 ft, all under `map_root`, so VR can shrink the whole table
## later by scaling that one node.

const C_PARTY := Color("4f8fe0")
const C_ENEMY := Color("d9534f")
const C_NEUTRAL := Color("9aa0b4")
const C_ACCENT := Color("e2b55a")
const C_DIM := Color("9aa0b4")
const C_BAD := Color("ee7a6e")
const C_OK := Color("7fcf8a")
const TERRAIN_COLORS := [Color("8d8370"), Color("3a3631"), Color("5a4630"), Color("8d8370"), Color("8d8370")]
const MOVE_BAND_COLORS := [Color(0.25, 0.6, 1.0, 0.45), Color(0.2, 0.85, 0.75, 0.38),
	Color(1.0, 0.7, 0.25, 0.34), Color(1.0, 0.4, 0.35, 0.3)]

var rd: RulesData
var state := TableState.new()
var dice: Dice
var characters := {}            # token id -> Character (pcs)

# 3D
var map_root: Node3D
var floor_mesh: MeshInstance3D
var block_meshes: Array = []
var overlay: MultiMeshInstance3D
var path_overlay: MultiMeshInstance3D
var hover_mesh: MeshInstance3D
var token_nodes := {}           # id -> Node3D
var cam_pivot: Node3D
var cam: Camera3D
var yaw := -0.5
var pitch := 0.95
var dist := 22.0

# interaction
var selected := -1
var reach := {}
var hover_cell := Vector2i(-1, -1)
var painting := false
var paint_terrain := BattleMap.T.WALL
var dragging_orbit := false
var dragging_pan := false
var paint_down := false
var moving := false

# controller
const PAD_DEAD := 0.22
const PAD_CURSOR_SPEED := 7.0      # squares per second at full stick
var pad_active := false            # last input came from a controller
var pad_panel := false             # Menu button: controller drives the side panel instead of the map
var pad_cursor := Vector2(-1, -1)  # cursor position in squares (float)
var paint_btn: CheckButton
var paint_opt: OptionButton
var pad_hint: Label

# UI
var ui: CanvasLayer
var token_list: ItemList
var info_box: VBoxContainer
var log_label: RichTextLabel
var roll_input: LineEdit
var status_label: Label
var monster_search := ""


func _ready() -> void:
	rd = RulesData.open()
	dice = Dice.new()
	_build_world()
	_build_ui()
	_rebuild_map()
	_rebuild_tokens()
	_update_camera()
	_log("[color=#%s]Table ready. Rules %s. Left-click a token to select it, then a highlighted square to move. Right-drag to turn the view, middle-drag or WASD to pan, wheel to zoom.[/color]" % [C_DIM.to_html(false), rd.version])


# ================================================================ world

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color("15161c")
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("9aa3b8")
	e.ambient_light_energy = 0.55
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -35, 0)
	sun.light_energy = 1.1
	sun.shadow_enabled = true
	add_child(sun)

	map_root = Node3D.new()
	add_child(map_root)
	floor_mesh = MeshInstance3D.new()
	map_root.add_child(floor_mesh)

	overlay = _flat_multimesh(0.9, Color.WHITE, true)
	path_overlay = _flat_multimesh(0.34, Color(1, 0.85, 0.3, 0.9), false)
	hover_mesh = MeshInstance3D.new()
	var hm := PlaneMesh.new()
	hm.size = Vector2(0.98, 0.98)
	hover_mesh.mesh = hm
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(1, 1, 1, 0.18)
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hover_mesh.material_override = hmat
	map_root.add_child(hover_mesh)

	cam_pivot = Node3D.new()
	add_child(cam_pivot)
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 400
	cam_pivot.add_child(cam)


func _flat_multimesh(size: float, color: Color, per_instance_color: bool) -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = per_instance_color
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	mm.mesh = pm
	mmi.multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.vertex_color_use_as_albedo = per_instance_color
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mmi.material_override = mat
	map_root.add_child(mmi)
	return mmi


func _rebuild_map() -> void:
	var m := state.map
	var img := Image.create(m.width, m.height, false, Image.FORMAT_RGB8)
	for y in m.height:
		for x in m.width:
			img.set_pixel(x, y, TERRAIN_COLORS[m.terrain(Vector2i(x, y))])
	var pm := PlaneMesh.new()
	pm.size = Vector2(m.width, m.height)
	floor_mesh.mesh = pm
	floor_mesh.position = Vector3(m.width * 0.5, 0, m.height * 0.5)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://ui/table/grid.gdshader")
	mat.set_shader_parameter("terrain_tex", ImageTexture.create_from_image(img))
	mat.set_shader_parameter("map_size", Vector2(m.width, m.height))
	floor_mesh.material_override = mat

	for n in block_meshes:
		n.queue_free()
	block_meshes.clear()
	# table slab under the map
	var slab := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(m.width + 3, 0.6, m.height + 3)
	slab.mesh = bm
	slab.position = Vector3(m.width * 0.5, -0.31, m.height * 0.5)
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color("5b3b22")
	wood.roughness = 0.7
	slab.material_override = wood
	map_root.add_child(slab)
	block_meshes.append(slab)
	# walls, pillars (high cover), crates (low cover)
	var kinds := {BattleMap.T.WALL: [Vector3(1, 1.1, 1), Color("4a4540")],
		BattleMap.T.HIGH_COVER: [Vector3(0.7, 1.0, 0.7), Color("7c766c")],
		BattleMap.T.LOW_COVER: [Vector3(0.8, 0.42, 0.8), Color("8a6239")]}
	for k in kinds:
		var cells := []
		for y in m.height:
			for x in m.width:
				if m.terrain(Vector2i(x, y)) == k:
					cells.append(Vector2i(x, y))
		if cells.is_empty():
			continue
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var box := BoxMesh.new()
		box.size = kinds[k][0]
		mm.mesh = box
		mm.instance_count = cells.size()
		for i in cells.size():
			var c: Vector2i = cells[i]
			mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c.x + 0.5, kinds[k][0].y * 0.5, c.y + 0.5)))
		mmi.multimesh = mm
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = kinds[k][1]
		bmat.roughness = 0.85
		mmi.material_override = bmat
		map_root.add_child(mmi)
		block_meshes.append(mmi)
	cam_pivot.position = Vector3(m.width * 0.5, 0, m.height * 0.5)


# ================================================================ tokens

func _side_color(side: String) -> Color:
	return {"party": C_PARTY, "enemy": C_ENEMY}.get(side, C_NEUTRAL)


func _initials(n: String) -> String:
	var parts := n.strip_edges().split(" ", false)
	if parts.is_empty():
		return "?"
	if parts.size() == 1:
		return parts[0].substr(0, 2).to_upper()
	return (parts[0][0] + parts[-1][0]).to_upper()


func _rebuild_tokens() -> void:
	for id in token_nodes:
		token_nodes[id].queue_free()
	token_nodes.clear()
	for t in state.tokens:
		_make_token(t)
	_refresh_token_list()
	_show_info()


func _make_token(t: Dictionary) -> void:
	var n := BattleMap.size_cells(t.size)
	var root := Node3D.new()
	map_root.add_child(root)
	token_nodes[int(t.id)] = root
	root.position = _token_pos(t)
	var col := _side_color(t.side)
	var base := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.42 * n
	cyl.bottom_radius = 0.44 * n
	cyl.height = 0.08
	base.mesh = cyl
	base.position.y = 0.04
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = col.darkened(0.25)
	base.material_override = bmat
	root.add_child(base)
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	var tm := TorusMesh.new()
	tm.inner_radius = 0.46 * n
	tm.outer_radius = 0.54 * n
	ring.mesh = tm
	ring.position.y = 0.05
	var rmat := StandardMaterial3D.new()
	rmat.albedo_color = C_ACCENT
	rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material_override = rmat
	ring.visible = int(t.id) == selected
	root.add_child(ring)
	var turn := MeshInstance3D.new()
	turn.name = "TurnRing"
	var tt := TorusMesh.new()
	tt.inner_radius = 0.56 * n
	tt.outer_radius = 0.64 * n
	turn.mesh = tt
	turn.position.y = 0.04
	var tmat := StandardMaterial3D.new()
	tmat.albedo_color = C_TURN
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	turn.material_override = tmat
	turn.visible = false
	root.add_child(turn)
	# standee: card + text, turned to face the camera every frame
	var face := Node3D.new()
	face.name = "Face"
	root.add_child(face)
	var card := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(0.72, 0.95) * n
	card.mesh = qm
	card.position.y = 0.08 + 0.475 * n
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = col.darkened(0.45)
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	card.material_override = cmat
	face.add_child(card)
	var border := MeshInstance3D.new()
	var bq := QuadMesh.new()
	bq.size = Vector2(0.8, 1.03) * n
	border.mesh = bq
	border.position = Vector3(0, card.position.y, -0.01)
	var bomat := StandardMaterial3D.new()
	bomat.albedo_color = col
	bomat.cull_mode = BaseMaterial3D.CULL_DISABLED
	border.material_override = bomat
	face.add_child(border)
	var ini := Label3D.new()
	ini.text = _initials(str(t.name))
	ini.font_size = 96
	ini.pixel_size = 0.004 * n
	ini.position = Vector3(0, card.position.y + 0.05 * n, 0.01)
	ini.outline_size = 0
	face.add_child(ini)
	# HP bar above the card (world-sized, so neighbours never overlap)
	var bar_y := 0.08 + 1.03 * n + 0.1
	var bar_bg := MeshInstance3D.new()
	var bgq := QuadMesh.new()
	bgq.size = Vector2(0.76 * n, 0.1)
	bar_bg.mesh = bgq
	bar_bg.position = Vector3(0, bar_y, 0)
	var bgm := StandardMaterial3D.new()
	bgm.albedo_color = Color(0.08, 0.08, 0.1)
	bgm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bgm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bar_bg.material_override = bgm
	bar_bg.visible = t.has("hp")
	face.add_child(bar_bg)
	var bar := MeshInstance3D.new()
	bar.name = "HpBar"
	var bq2 := QuadMesh.new()
	bq2.size = Vector2(0.72 * n, 0.07)
	bar.mesh = bq2
	bar.position = Vector3(0, bar_y, 0.005)
	var fm := StandardMaterial3D.new()
	fm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bar.material_override = fm
	bar.visible = t.has("hp")
	face.add_child(bar)
	# name + HP text: constant size on screen, shown for the selected / hovered token
	var label := Label3D.new()
	label.name = "Label"
	label.font_size = 26
	label.fixed_size = true
	label.pixel_size = 0.0008
	label.outline_size = 8
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, bar_y + 0.25, 0)
	label.visible = false
	root.add_child(label)
	# initials lying on the base, readable from straight above
	var flat := Label3D.new()
	flat.text = ini.text
	flat.font_size = 64
	flat.pixel_size = 0.0045 * n
	flat.rotation_degrees = Vector3(-90, 0, 0)
	flat.position = Vector3(0, 0.085, 0.22 * n)
	flat.outline_size = 0
	flat.modulate = Color(1, 1, 1, 0.85)
	root.add_child(flat)
	_update_token_label(t)


func _update_token_label(t: Dictionary) -> void:
	var node: Node3D = token_nodes.get(int(t.id))
	if node == null:
		return
	var label: Label3D = node.get_node("Label")
	var hp := ""
	if t.has("hp"):
		hp = "\n%d / %d HP" % [t.hp, t.get("max_hp", t.hp)]
	var tags := _conditions(t)
	label.text = str(t.name) + hp + ("
" + ", ".join(tags) if not tags.is_empty() else "")
	label.modulate = C_BAD if t.has("hp") and int(t.hp) <= 0 else Color.WHITE
	node.get_node("TurnRing").visible = in_combat() and int(t.id) == cmb().current_id()
	# prone / downed standees lean back, the dead lie flat and fade
	var face: Node3D = node.get_node("Face")
	var lean := 0.0
	if bool(t.get("dead", false)):
		lean = 1.45
	elif bool(t.get("prone", false)) or bool(t.get("downed", false)):
		lean = 0.9
	face.rotation.x = -lean
	label.visible = int(t.id) == selected or (state.map.in_bounds(hover_cell) and int(state.token_at(hover_cell).get("id", -1)) == int(t.id))
	node.get_node("Ring").visible = int(t.id) == selected
	if t.has("hp"):
		var bar: MeshInstance3D = node.get_node("Face/HpBar")
		var frac := clampf(float(t.hp) / maxf(1.0, float(t.get("max_hp", t.hp))), 0.0, 1.0)
		var full_w: float = 0.72 * BattleMap.size_cells(t.size)
		bar.scale.x = maxf(0.001, frac)
		bar.position.x = -full_w * (1.0 - frac) * 0.5
		(bar.material_override as StandardMaterial3D).albedo_color = Color("d9534f").lerp(Color("6fcf7a"), frac)


func _token_pos(t: Dictionary) -> Vector3:
	var n := BattleMap.size_cells(t.size)
	var c := TableState.cell_of(t)
	return Vector3(c.x + n * 0.5, 0, c.y + n * 0.5)


func _process(_delta: float) -> void:
	_pad_axes(_delta)
	var cp := cam.global_position
	for id in token_nodes:
		var node: Node3D = token_nodes[id]
		var face: Node3D = node.get_node("Face")
		var d := cp - node.global_position
		face.rotation.y = atan2(d.x, d.z)
	var pan := Vector2.ZERO
	if not _typing():
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			pan.y -= 1
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			pan.y += 1
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			pan.x -= 1
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			pan.x += 1
		if Input.is_key_pressed(KEY_Q):
			yaw += _delta * 1.5
			_update_camera()
		if Input.is_key_pressed(KEY_E):
			yaw -= _delta * 1.5
			_update_camera()
	if pan != Vector2.ZERO:
		_pan(pan * _delta * dist * 0.6)


func _typing() -> bool:
	var f := get_viewport().gui_get_focus_owner()
	return f is LineEdit or f is SpinBox or f is TextEdit


# ================================================================ camera + input

func _update_camera() -> void:
	pitch = clampf(pitch, 0.25, 1.55)
	dist = clampf(dist, 4.0, 60.0)
	cam_pivot.rotation = Vector3(0, yaw, 0)
	cam.position = Vector3(0, sin(pitch) * dist, cos(pitch) * dist)
	cam.look_at(cam_pivot.global_position, Vector3.UP)


func _pan(v: Vector2) -> void:
	var right := cam_pivot.global_transform.basis.x
	var fwd := -cam_pivot.global_transform.basis.z
	cam_pivot.position += right * v.x - fwd * v.y
	var m := state.map
	cam_pivot.position.x = clampf(cam_pivot.position.x, -2, m.width + 2)
	cam_pivot.position.z = clampf(cam_pivot.position.z, -2, m.height + 2)


func _mouse_cell(screen: Vector2) -> Vector2i:
	var o := cam.project_ray_origin(screen)
	var d := cam.project_ray_normal(screen)
	var inv := map_root.global_transform.affine_inverse()
	o = inv * o
	d = (inv.basis * d).normalized()
	if absf(d.y) < 0.0001:
		return Vector2i(-1, -1)
	var t := -o.y / d.y
	if t < 0:
		return Vector2i(-1, -1)
	var p := o + d * t
	return Vector2i(floori(p.x), floori(p.z))


func _unhandled_input(ev: InputEvent) -> void:
	if modal:
		return
	if ev is InputEventKey and ev.pressed and (ev as InputEventKey).keycode == KEY_ESCAPE and target_mode != "":
		_cancel_target()
		return
	if ev is InputEventMouseButton:
		var mb := ev as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				dist *= 0.9
				_update_camera()
			MOUSE_BUTTON_WHEEL_DOWN:
				dist *= 1.1
				_update_camera()
			MOUSE_BUTTON_RIGHT:
				dragging_orbit = mb.pressed
			MOUSE_BUTTON_MIDDLE:
				dragging_pan = mb.pressed
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_left_click(_mouse_cell(mb.position))
				paint_down = mb.pressed and painting
	elif ev is InputEventMouseMotion:
		var mm := ev as InputEventMouseMotion
		if pad_active and mm.relative.length() > 2.0:
			pad_active = false
			_update_pad_hint()
		if dragging_orbit:
			yaw -= mm.relative.x * 0.006
			pitch += mm.relative.y * 0.006
			_update_camera()
		elif dragging_pan:
			_pan(Vector2(-mm.relative.x, -mm.relative.y) * dist * 0.0018)
		var c := _mouse_cell(mm.position)
		if c != hover_cell:
			hover_cell = c
			if paint_down:
				_paint(c)
			_show_hover()


func _left_click(c: Vector2i) -> void:
	if moving or busy or modal:
		return
	if not state.map.in_bounds(c):
		if target_mode != "":
			_cancel_target()
		return
	if painting:
		_paint(c)
		return
	if busy or modal:
		return
	if target_mode != "":
		_target_click(c)
		return
	var t := state.token_at(c)
	if not t.is_empty():
		_select(int(t.id))
		return
	if selected >= 0 and reach.has(c):
		var path := BattleMap.path_to(reach, c)
		if not path.is_empty():
			_move_selected(path)
			return
	_select(-1)


func _paint(c: Vector2i) -> void:
	if not state.map.in_bounds(c) or state.map.terrain(c) == paint_terrain:
		return
	if paint_terrain in BattleMap.BLOCKING and not state.token_at(c).is_empty():
		return
	state.map.set_terrain(c, paint_terrain)
	_rebuild_map()
	_recompute_reach()


# ================================================================ controller

const PAD_MAP_HINT := "Controller — Left stick / D-pad: cursor   A: select / move / attack target   B: deselect / cancel   X: end turn   LB / RB: previous / next token   Right stick: turn camera   LT / RT: zoom   Y: top / angled view   View: paint on/off   Menu: side panel"
const PAD_PANEL_HINT := "Controller — Side panel: D-pad / left stick: move between buttons   A: press   Right stick: scroll (hold LT/RT: scroll the roll log)   B or Menu: back to the map"
const PAD_PAINT_HINT := "Controller — Painting: A: paint square   LB / RB: change terrain   View: stop painting   Left stick: cursor"


func _update_pad_hint() -> void:
	var panel: Control = pad_hint.get_meta("panel")
	panel.visible = pad_active
	# the controller cursor needs to stand out more than a mouse hover
	var hm := hover_mesh.material_override as StandardMaterial3D
	hm.albedo_color = Color(C_ACCENT, 0.55) if pad_active and not pad_panel else Color(1, 1, 1, 0.18)
	if pad_panel:
		pad_hint.text = PAD_PANEL_HINT
	elif painting:
		pad_hint.text = PAD_PAINT_HINT
	else:
		pad_hint.text = PAD_MAP_HINT


## Controller buttons. Runs before the GUI so map-mode presses don't also move GUI focus.
func _input(ev: InputEvent) -> void:
	if ev is InputEventJoypadMotion and absf((ev as InputEventJoypadMotion).axis_value) > PAD_DEAD:
		if not pad_active:
			pad_active = true
			if pad_cursor.x < 0:
				_pad_cursor_to(Vector2(state.map.width * 0.5, state.map.height * 0.5))
			_update_pad_hint()
		return
	if not (ev is InputEventJoypadButton) or not ev.pressed:
		return
	var b := (ev as InputEventJoypadButton).button_index
	if not pad_active:
		pad_active = true
		if pad_cursor.x < 0:
			_pad_cursor_to(Vector2(state.map.width * 0.5, state.map.height * 0.5))
	if modal:
		return   # the prompt's buttons take the D-pad and A
	if b == JOY_BUTTON_START or (pad_panel and b == JOY_BUTTON_B):
		_set_pad_panel(not pad_panel)
		get_viewport().set_input_as_handled()
		return
	if pad_panel:
		_update_pad_hint()
		return   # the GUI handles A / D-pad in panel mode
	get_viewport().set_input_as_handled()
	match b:
		JOY_BUTTON_A:
			_left_click(hover_cell)
		JOY_BUTTON_B:
			if painting:
				paint_btn.button_pressed = false
			elif target_mode != "":
				_cancel_target()
			else:
				_select(-1)
		JOY_BUTTON_X:
			_end_turn()
		JOY_BUTTON_LEFT_SHOULDER, JOY_BUTTON_RIGHT_SHOULDER:
			var dir := -1 if b == JOY_BUTTON_LEFT_SHOULDER else 1
			if painting:
				paint_terrain = posmod(paint_terrain + dir, BattleMap.NAMES.size())
				paint_opt.select(paint_terrain)
				_show_hover()
			else:
				_cycle_token(dir)
		JOY_BUTTON_Y:
			if pitch > 1.3:
				pitch = 0.95
				yaw = -0.5
			else:
				pitch = 1.55
				yaw = 0.0
			_update_camera()
		JOY_BUTTON_BACK:
			paint_btn.button_pressed = not paint_btn.button_pressed
		JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT:
			var step: Vector2 = {JOY_BUTTON_DPAD_UP: Vector2(0, -1), JOY_BUTTON_DPAD_DOWN: Vector2(0, 1),
				JOY_BUTTON_DPAD_LEFT: Vector2(-1, 0), JOY_BUTTON_DPAD_RIGHT: Vector2(1, 0)}[b]
			var from := hover_cell if state.map.in_bounds(hover_cell) else Vector2i(state.map.width / 2, state.map.height / 2)
			_pad_cursor_to(Vector2(from) + Vector2(0.5, 0.5) + _camera_relative(step, true))
	_update_pad_hint()


## Turn a stick / D-pad direction (up = away from the camera) into map directions.
## snap: one D-pad press = one square along the map axis closest to that direction.
func _camera_relative(v: Vector2, snap := false) -> Vector2:
	var right := cam_pivot.global_transform.basis.x
	var fwd := -cam_pivot.global_transform.basis.z
	var w := right * v.x - fwd * v.y
	if not snap:
		return Vector2(w.x, w.z)
	return Vector2(signf(w.x), 0) if absf(w.x) >= absf(w.z) else Vector2(0, signf(w.z))


func _pad_cursor_to(p: Vector2) -> void:
	var m := state.map
	pad_cursor = Vector2(clampf(p.x, 0.01, m.width - 0.01), clampf(p.y, 0.01, m.height - 0.01))
	var c := Vector2i(floori(pad_cursor.x), floori(pad_cursor.y))
	if c != hover_cell:
		hover_cell = c
		_show_hover()


func _cycle_token(dir: int) -> void:
	if state.tokens.is_empty():
		return
	var i := -1
	for k in state.tokens.size():
		if int(state.tokens[k].id) == selected:
			i = k
	i = posmod(i + dir, state.tokens.size()) if i >= 0 else (0 if dir > 0 else state.tokens.size() - 1)
	var t: Dictionary = state.tokens[i]
	_select(int(t.id))
	var n := BattleMap.size_cells(t.size)
	_pad_cursor_to(Vector2(TableState.cell_of(t)) + Vector2(n, n) * 0.5)


func _set_pad_panel(on: bool) -> void:
	pad_panel = on
	if on:
		var first := _first_focusable(info_box)
		if first == null:
			first = token_list
		first.grab_focus()
	else:
		get_viewport().gui_release_focus()
	_update_pad_hint()


func _first_focusable(n: Node) -> Control:
	for c in n.get_children():
		if c is Control and (c as Control).visible and (c as Control).focus_mode != Control.FOCUS_NONE \
				and not (c is Label) and not (c is RichTextLabel):
			return c
		var deeper := _first_focusable(c)
		if deeper:
			return deeper
	return null


func _pad_axes(delta: float) -> void:
	var dev := 0
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		dev = pads[0]
	var ax := func(a: int) -> float:
		var v := Input.get_joy_axis(dev, a)
		return 0.0 if absf(v) < PAD_DEAD else (v - signf(v) * PAD_DEAD) / (1.0 - PAD_DEAD)
	if pad_panel:
		# side panel: right stick scrolls it (and the roll log with LT / RT held)
		var sv: float = ax.call(JOY_AXIS_RIGHT_Y)
		if sv != 0.0:
			var target: ScrollContainer = info_box.get_parent()
			if ax.call(JOY_AXIS_TRIGGER_LEFT) > 0.0 or ax.call(JOY_AXIS_TRIGGER_RIGHT) > 0.0:
				log_label.get_v_scroll_bar().value += sv * 900.0 * delta
			else:
				target.scroll_vertical += int(sv * 1100.0 * delta)
		return
	if not pad_active:
		return
	var ls := Vector2(ax.call(JOY_AXIS_LEFT_X), ax.call(JOY_AXIS_LEFT_Y))
	if ls != Vector2.ZERO:
		_pad_cursor_to(pad_cursor + _camera_relative(ls) * PAD_CURSOR_SPEED * delta)
		if paint_down or (painting and Input.is_joy_button_pressed(dev, JOY_BUTTON_A)):
			_paint(hover_cell)
	var rs := Vector2(ax.call(JOY_AXIS_RIGHT_X), ax.call(JOY_AXIS_RIGHT_Y))
	if rs != Vector2.ZERO:
		yaw -= rs.x * delta * 2.2
		pitch += rs.y * delta * 1.6
		_update_camera()
	var zoom: float = ax.call(JOY_AXIS_TRIGGER_RIGHT) - ax.call(JOY_AXIS_TRIGGER_LEFT)
	if zoom != 0.0:
		dist *= 1.0 - zoom * delta * 1.4
		_update_camera()
	# keep the cursor in view: the camera follows it
	if pad_cursor.x >= 0:
		var target := Vector3(pad_cursor.x, 0, pad_cursor.y)
		cam_pivot.position = cam_pivot.position.lerp(target, clampf(delta * 3.0, 0.0, 1.0))


# ================================================================ selection + movement

func _select(id: int) -> void:
	selected = id
	for t in state.tokens:
		_update_token_label(t)
	_recompute_reach()
	_refresh_token_list()
	_show_info()


func _token_speed(t: Dictionary) -> int:
	return int(t.get("speed", 20))


func _recompute_reach() -> void:
	reach = {}
	var mm := overlay.multimesh
	if selected < 0 or painting:
		mm.instance_count = 0
		_show_hover()
		return
	if target_mode != "":
		_show_targets()
		_show_hover()
		return
	var t := state.token(selected)
	var speed := _token_speed(t)
	var budget := speed * RulesConst.MAX_AP
	if in_combat():
		if move_mode == "move" and (bool(t.get("prone", false)) or bool(t.get("downed", false))):
			move_mode = "crawl"   # prone / downed characters can only crawl
		budget = cmb().move_budget(t, move_mode)
		if move_mode == "stride":
			speed *= 2
		elif move_mode == "crawl":
			speed = BattleMap.FEET
	if budget <= 0:
		mm.instance_count = 0
		_show_hover()
		return
	reach = state.reach_for(t, budget)
	var cells := reach.keys().filter(func(c): return not reach[c].get("pass_only", false) and c != TableState.cell_of(t))
	var n := BattleMap.size_cells(t.size)
	mm.instance_count = cells.size()
	for i in cells.size():
		var c: Vector2i = cells[i]
		var moves := BattleMap.move_actions(int(reach[c].cost), speed)
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(n, 1, n)), Vector3(c.x + n * 0.5, 0.015, c.y + n * 0.5)))
		mm.set_instance_color(i, MOVE_BAND_COLORS[clampi(moves - 1, 0, 3)])
	_show_hover()


func _show_hover() -> void:
	var m := state.map
	for t in state.tokens:
		_update_token_label(t)
	hover_mesh.visible = m.in_bounds(hover_cell)
	hover_mesh.position = Vector3(hover_cell.x + 0.5, 0.02, hover_cell.y + 0.5)
	var pmm := path_overlay.multimesh
	pmm.instance_count = 0
	if painting:
		status_label.text = "Painting %s — click or drag on the map. Turn Paint off to move tokens." % BattleMap.NAMES[paint_terrain]
		return
	if selected < 0:
		status_label.text = "Select a token." if m.in_bounds(hover_cell) else ""
		return
	if target_mode != "":
		status_label.text = _target_status()
		return
	var t := state.token(selected)
	if in_combat() and reach.is_empty():
		status_label.text = "%s: %s" % [t.name, "not their turn" if not cmb().is_current(t) else ("can't move (prone: Stand or Crawl)" if bool(t.get("prone", false)) else "no AP left to move")]
		return
	if reach.has(hover_cell) and hover_cell != TableState.cell_of(t):
		var path := BattleMap.path_to(reach, hover_cell)
		if path.is_empty():
			status_label.text = "Can't stop on another creature."
			return
		var n := BattleMap.size_cells(t.size)
		pmm.instance_count = path.size()
		for i in path.size():
			pmm.set_instance_transform(i, Transform3D(Basis(), Vector3(path[i].x + n * 0.5, 0.03, path[i].y + n * 0.5)))
		var ft: int = reach[hover_cell].cost
		var moves := BattleMap.move_actions(ft, _token_speed(t))
		status_label.text = "%s: %d ft  ·  %d Move action%s (%d AP)  ·  speed %d ft" % [t.name, ft, moves, "" if moves == 1 else "s", moves, _token_speed(t)]
	else:
		status_label.text = "%s selected  ·  speed %d ft per Move (1 AP)  ·  blue = 1 Move, teal = 2, orange = 3, red = 4" % [t.name, _token_speed(t)]


func _move_selected(path: Array[Vector2i]) -> void:
	if path.is_empty():
		return
	var t := state.token(selected)
	var ft: int = reach[path[-1]].cost
	var moves := BattleMap.move_actions(ft, _token_speed(t))
	moving = true
	var mode := move_mode if in_combat() else "move"
	var cost := cmb().pay_move(t, ft, mode) if in_combat() else moves
	var end := await _walk_path(t, path)
	moving = false
	var what: String = {"move": "moves", "crawl": "crawls", "stride": "strides"}[mode]
	var stopped := "" if end == path[-1] else " — stopped short"
	if mode == "move":
		_log("[b]%s[/b] %s %d ft (%d Move action%s, %d AP)%s." % [t.name, what, ft, moves, "" if moves == 1 else "s", cost, stopped])
	else:
		_log("[b]%s[/b] %s %d ft (%d AP)%s." % [t.name, what, ft, cost, stopped])
	if mode != "move":
		move_mode = "move"
	_after_combat_change()


# ================================================================ UI

func _build_ui() -> void:
	ui = CanvasLayer.new()
	add_child(ui)
	var th := UiTheme.make(15)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = th
	ui.add_child(root)

	# top bar
	var top := _panel(root)
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_bottom = 46
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	top.add_child(bar)
	var title := Label.new()
	title.text = "Angel's Table"
	title.add_theme_color_override("font_color", C_ACCENT)
	title.add_theme_font_size_override("font_size", 19)
	bar.add_child(title)
	bar.add_child(_button("Main menu", func(): get_tree().change_scene_to_file("res://ui/menu/menu.tscn")))
	bar.add_child(_button("Save table", _save_table))
	bar.add_child(_button("Load table", _load_table_dialog))
	bar.add_child(_button("New map", _new_map_dialog))
	bar.add_child(VSeparator.new())
	var paint := CheckButton.new()
	paint.text = "Paint"
	paint.toggled.connect(func(on):
		painting = on
		_recompute_reach()
		if pad_hint:
			_update_pad_hint())
	bar.add_child(paint)
	paint_btn = paint
	var po := OptionButton.new()
	for i in BattleMap.NAMES.size():
		po.add_item(BattleMap.NAMES[i], i)
	po.select(paint_terrain)
	po.item_selected.connect(func(i): paint_terrain = i; _show_hover())
	bar.add_child(po)
	paint_opt = po
	bar.add_child(VSeparator.new())
	bar.add_child(_button("Top view", func(): pitch = 1.55; yaw = 0; _update_camera()))
	bar.add_child(_button("Angled view", func(): pitch = 0.95; yaw = -0.5; _update_camera()))
	status_label = Label.new()
	status_label.add_theme_color_override("font_color", C_DIM)
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status_label.clip_text = true
	bar.add_child(status_label)

	# controller hints (shown while a controller is in use)
	var hp := _panel(root)
	hp.anchor_left = 0
	hp.anchor_top = 1
	hp.anchor_bottom = 1
	hp.offset_left = 566
	hp.offset_right = -370
	hp.anchor_right = 1
	hp.offset_top = -62
	hp.offset_bottom = -6
	pad_hint = Label.new()
	pad_hint.add_theme_font_size_override("font_size", 13)
	pad_hint.add_theme_color_override("font_color", C_DIM)
	pad_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hp.add_child(pad_hint)
	hp.visible = false
	pad_hint.set_meta("panel", hp)

	_build_combat_panel(root)

	# right: tokens + info
	var right := _panel(root)
	right.anchor_left = 1
	right.anchor_right = 1
	right.anchor_bottom = 1
	right.offset_left = -360
	right.offset_top = 52
	right.offset_bottom = -6
	right.offset_right = -6
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 6)
	right.add_child(rv)
	rv.add_child(_heading("Tokens"))
	token_list = ItemList.new()
	token_list.custom_minimum_size.y = 170
	token_list.item_selected.connect(func(i): _select(int(token_list.get_item_metadata(i))))
	rv.add_child(token_list)
	var addrow := HBoxContainer.new()
	rv.add_child(addrow)
	addrow.add_child(_button("Add character…", _add_character_dialog))
	addrow.add_child(_button("Add monster…", _add_monster_dialog))
	var sc := ScrollContainer.new()
	sc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rv.add_child(sc)
	info_box = VBoxContainer.new()
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(info_box)

	# bottom-left: roll log
	var lp := _panel(root)
	lp.anchor_top = 1
	lp.anchor_bottom = 1
	lp.offset_left = 6
	lp.offset_top = -270
	lp.offset_right = 560
	lp.offset_bottom = -6
	var lv := VBoxContainer.new()
	lp.add_child(lv)
	lv.add_child(_heading("Rolls"))
	log_label = RichTextLabel.new()
	log_label.bbcode_enabled = true
	log_label.scroll_following = true
	log_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_label.add_theme_font_size_override("normal_font_size", 14)
	log_label.add_theme_font_size_override("bold_font_size", 14)
	lv.add_child(log_label)
	var rr := HBoxContainer.new()
	lv.add_child(rr)
	roll_input = LineEdit.new()
	roll_input.placeholder_text = "Roll, e.g. 2d4+3"
	roll_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roll_input.text_submitted.connect(func(t): _roll_expr(t); roll_input.clear())
	rr.add_child(roll_input)
	for d in [4, 6, 8, 10, 12, 20]:
		rr.add_child(_button("d%d" % d, _roll_expr.bind("1d%d" % d)))


func _panel(parent: Control) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.14, 0.18, 0.92)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	p.add_theme_stylebox_override("panel", sb)
	parent.add_child(p)
	return p


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _heading(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.add_theme_color_override("font_color", C_ACCENT)
	l.add_theme_font_size_override("font_size", 17)
	return l


func _rich(bb: String) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.bbcode_enabled = true
	r.fit_content = true
	r.scroll_active = false
	r.text = bb
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return r


func _refresh_token_list() -> void:
	token_list.clear()
	for t in state.tokens:
		var hp := (" — %d/%d HP" % [t.hp, t.get("max_hp", t.hp)]) if t.has("hp") else ""
		var mark := ""
		if bool(t.get("dead", false)):
			mark = "† "
		elif in_combat() and int(t.id) == cmb().current_id():
			mark = "▶ "
		var cond := " (downed)" if bool(t.get("downed", false)) else ""
		token_list.add_item("%s%s%s%s" % [mark, t.name, hp, cond])
		var i := token_list.item_count - 1
		token_list.set_item_metadata(i, int(t.id))
		if int(t.id) != selected:   # selected row: theme dark-on-gold, readable
			token_list.set_item_custom_fg_color(i, _side_color(t.side).lightened(0.25))
		if int(t.id) == selected:
			token_list.select(i)


func _show_info() -> void:
	for c in info_box.get_children():
		c.queue_free()
	if selected < 0:
		info_box.add_child(_rich("[color=#%s]No token selected.[/color]" % C_DIM.to_html(false)))
		return
	var t := state.token(selected)
	info_box.add_child(_heading(str(t.name)))
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var so := OptionButton.new()
	for s in ["party", "enemy", "neutral"]:
		so.add_item(s.capitalize())
	so.select(["party", "enemy", "neutral"].find(t.side))
	so.item_selected.connect(func(i):
		t.side = ["party", "enemy", "neutral"][i]
		_rebuild_tokens()
		_recompute_reach())
	row.add_child(so)
	var zo := OptionButton.new()
	var sizes := BattleMap.SIZE_CELLS.keys()
	for s in sizes:
		zo.add_item(s)
	zo.select(sizes.find(t.size))
	zo.item_selected.connect(func(i):
		if state.set_size(t, sizes[i]):
			_rebuild_tokens()
			_recompute_reach()
		else:
			_log("[color=#%s]No room for %s at that size.[/color]" % [C_BAD.to_html(false), t.name]))
	row.add_child(zo)
	if t.has("hp"):
		var hrow := HBoxContainer.new()
		info_box.add_child(hrow)
		var hl := Label.new()
		hl.text = "HP"
		hrow.add_child(hl)
		var hs := SpinBox.new()
		hs.min_value = -999
		hs.max_value = 9999
		hs.value = int(t.hp)
		hs.value_changed.connect(func(v):
			t.hp = int(v)
			_update_token_label(t)
			_refresh_token_list())
		hrow.add_child(hs)
		var ml := Label.new()
		ml.text = "/ %d" % int(t.get("max_hp", t.hp))
		hrow.add_child(ml)
	info_box.add_child(_rich(_stat_text(t)))
	_combat_tools(t)
	if t.kind == "pc" and characters.has(int(t.id)):
		_check_tools(t)
	info_box.add_child(_button("Remove token", func():
		state.remove_token(int(t.id))
		selected = -1
		_rebuild_tokens()
		_recompute_reach()))


func _stat_text(t: Dictionary) -> String:
	if t.kind == "pc" and characters.has(int(t.id)):
		var ch: Character = characters[int(t.id)]
		return "Mana [b]%d[/b]  AP [b]%d[/b]  RP [b]%d[/b]\nEvasion [b]%d[/b]  Dodge [b]%d[/b]\nGuard [b]%d[/b]  Block [b]%d[/b]\nPotency [b]%d[/b]  Save [b]+%d[/b]\nInitiative [b]%+d[/b]  Speed [b]%d ft[/b]  Size [b]%s[/b]" % [
			ch.max_mana(), ch.max_ap(), ch.max_rp(), ch.evasion(), ch.evasion() + 13, ch.guard(),
			ch.block_guard(), ch.potency(), ch.save_bonus(), ch.initiative(), ch.speed(), ch.size]
	if t.kind == "monster":
		var m := rd.find("monsters", "monsterId", str(t.get("monster", "")))
		if not m.is_empty():
			return "[color=#%s]%s · danger %s[/color]\nAP [b]%s[/b]  RP [b]%s[/b]  Mana [b]%s[/b]\nEvasion / Dodge [b]%s[/b]\nGuard / Block [b]%s[/b]\nInitiative [b]%s[/b]  Speed [b]%s[/b]\nLight: %s\nHeavy: %s" % [
				C_DIM.to_html(false), m.type, m.dangerLevel, m.ap, m.rp, m.mana, m.evasion, m.guard,
				m.initiative, m.movementSpeed, m.lightAttack, m.heavyAttack]
	return "Speed [b]%d ft[/b]" % _token_speed(t)


func _check_tools(t: Dictionary) -> void:
	var ch: Character = characters[int(t.id)]
	info_box.add_child(_heading("Checks"))
	var row := HBoxContainer.new()
	info_box.add_child(row)
	var so := OptionButton.new()
	for s in RulesConst.SKILLS:
		so.add_item("%s %+d" % [s, ch.skill_total(s)])
		so.set_item_metadata(so.item_count - 1, s)
	row.add_child(so)
	var dc := SpinBox.new()
	dc.min_value = 0
	dc.max_value = 60
	dc.value = 15
	dc.prefix = "DC"
	row.add_child(dc)
	info_box.add_child(_button("Roll skill check", func():
		var s: String = so.get_item_metadata(so.selected)
		var r := Checks.skill_check(dice, ch, s, int(dc.value))
		_log("[b]%s[/b] %s check (DC %d %s): d20 [%d] %+d = [b]%d[/b] %s" % [t.name, s, r.dc, r.rank, r.d20, r.bonus, r.total, _mark(r.success)])))
	var srow := HBoxContainer.new()
	info_box.add_child(srow)
	var pot := SpinBox.new()
	pot.min_value = 0
	pot.max_value = 60
	pot.value = 15
	pot.prefix = "Potency"
	pot.custom_minimum_size.x = 140
	srow.add_child(pot)
	srow.add_child(_button("Roll save", func():
		var r := Checks.save(dice, ch, int(pot.value))
		_log("[b]%s[/b] save vs Potency %d: 2d10 [%d, %d] %+d = [b]%d[/b] %s" % [t.name, r.potency, r.rolls[0], r.rolls[1], r.bonus, r.total, _mark(r.success)])))
	info_box.add_child(_button("Roll initiative", func():
		var r := Checks.initiative_roll(dice, ch)
		_log("[b]%s[/b] initiative: 1d4 [%d] %+d = [b]%d[/b]" % [t.name, r.d4, r.bonus, r.total])))


func _mark(ok: bool) -> String:
	return "[color=#%s]✓ success[/color]" % C_OK.to_html(false) if ok else "[color=#%s]✗ fail[/color]" % C_BAD.to_html(false)


func _log(bb: String) -> void:
	state.add_log(bb)
	log_label.append_text(bb + "\n")


func _roll_expr(expr: String) -> void:
	var p := Dice.parse(expr)
	if p.is_empty():
		_log("[color=#%s]Can't read \"%s\" — try 2d4+3.[/color]" % [C_BAD.to_html(false), expr])
		return
	var r := dice.roll_expr(p)
	var who := str(state.token(selected).get("name", "You")) if selected >= 0 else "You"
	var flat := (" %+d" % r.flat) if int(r.flat) != 0 else ""
	_log("[b]%s[/b] rolled %s: %s%s = [b]%d[/b]" % [who, expr.replace(" ", ""), str(r.rolls), flat, r.total])


# ================================================================ adding tokens

func add_character_file(path: String) -> Dictionary:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY:
		_log("[color=#%s]Not a character file: %s[/color]" % [C_BAD.to_html(false), path])
		return {}
	var ch := Character.from_dict(d)
	var n := BattleMap.size_cells(ch.size)
	var cell := state.free_cell_near(Vector2i(3, state.map.height / 2), n)
	var t := state.add_token({"name": ch.name, "kind": "pc", "side": "party", "cell": [cell.x, cell.y],
		"size": ch.size, "hp": ch.max_hp(), "max_hp": ch.max_hp(), "speed": ch.speed(), "character": path})
	characters[int(t.id)] = ch
	_make_token(t)
	_select(int(t.id))
	_log("[b]%s[/b] joins the table." % ch.name)
	return t


func add_monster(monster_id: String, side := "enemy") -> Dictionary:
	var m := rd.find("monsters", "monsterId", monster_id)
	if m.is_empty():
		return {}
	var count := state.tokens.filter(func(x): return x.get("monster", "") == monster_id).size()
	var nm: String = m.name + ("" if count == 0 else " %d" % (count + 1))
	var cell := state.free_cell_near(Vector2i(state.map.width - 4, state.map.height / 2))
	var hp := CharacterBuilder.leading_int(m.get("hp", "0"))
	var t := state.add_token({"name": nm, "kind": "monster", "side": side, "cell": [cell.x, cell.y],
		"size": "Medium", "hp": maxi(hp, 0), "max_hp": maxi(hp, 0),
		"speed": maxi(5, CharacterBuilder.leading_int(m.get("movementSpeed", "20"))), "monster": monster_id})
	_make_token(t)
	_select(int(t.id))
	_log("[b]%s[/b] (%s, danger %s) placed." % [nm, m.type, m.dangerLevel])
	return t


func _add_character_dialog() -> void:
	# same folder the wizard saves to: next to the exe in a build, saves/characters in the project
	var dir := OS.get_executable_path().get_base_dir().path_join("characters") if OS.has_feature("template") \
		else ProjectSettings.globalize_path("res://saves/characters")
	DirAccess.make_dir_recursive_absolute(dir)
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.current_dir = dir
	fd.filters = PackedStringArray(["*.json ; Character"])
	fd.size = Vector2i(800, 500)
	fd.file_selected.connect(func(p): add_character_file(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func _add_monster_dialog() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Add a monster"
	dlg.ok_button_text = "Add"
	dlg.size = Vector2i(520, 160)
	var v := VBoxContainer.new()
	dlg.add_child(v)
	var search := LineEdit.new()
	search.placeholder_text = "Search the bestiary…"
	v.add_child(search)
	var ob := OptionButton.new()
	v.add_child(ob)
	var side := OptionButton.new()
	for s in ["Enemy", "Neutral", "Party"]:
		side.add_item(s)
	v.add_child(side)
	var fill := func(q: String):
		ob.clear()
		for m in rd.get_list("monsters"):
			if q == "" or q.to_lower() in str(m.name).to_lower() or q.to_lower() in str(m.type).to_lower():
				ob.add_item("%s  (%s, %s)" % [m.name, m.type, m.dangerLevel])
				ob.set_item_metadata(ob.item_count - 1, m.monsterId)
	fill.call("")
	search.text_changed.connect(func(q): fill.call(q))
	dlg.confirmed.connect(func():
		if ob.item_count > 0:
			add_monster(ob.get_item_metadata(ob.selected), ["enemy", "neutral", "party"][side.selected])
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


# ================================================================ save / load / new

static func tables_dir() -> String:
	if OS.has_feature("template"):
		return OS.get_executable_path().get_base_dir().path_join("tables")
	return ProjectSettings.globalize_path("res://saves/tables")


func save_table(path := "") -> String:
	DirAccess.make_dir_recursive_absolute(tables_dir())
	if path == "":
		path = tables_dir().path_join(state.map.name.to_lower().replace(" ", "-") + ".json")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(state.to_dict(), "\t"))
	f.close()
	return path


func _save_table() -> void:
	var p := save_table()
	_log("[color=#%s]Table saved → %s[/color]" % [C_OK.to_html(false), p])


func load_table(path: String) -> void:
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(d) != TYPE_DICTIONARY or not d.has("map"):
		_log("[color=#%s]Not a table file.[/color]" % C_BAD.to_html(false))
		return
	state = TableState.from_dict(d)
	characters.clear()
	for t in state.tokens:
		if t.get("kind", "") == "pc" and FileAccess.file_exists(str(t.get("character", ""))):
			characters[int(t.id)] = Character.from_dict(JSON.parse_string(FileAccess.get_file_as_string(t.character)))
	selected = -1
	log_label.clear()
	for e in state.roll_log:
		log_label.append_text(str(e.text) + "\n")
	_rebuild_map()
	_rebuild_tokens()
	_recompute_reach()
	_log("[color=#%s]Loaded %s.[/color]" % [C_OK.to_html(false), path.get_file()])


func _load_table_dialog() -> void:
	DirAccess.make_dir_recursive_absolute(tables_dir())
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.current_dir = tables_dir()
	fd.filters = PackedStringArray(["*.json ; Table"])
	fd.size = Vector2i(800, 500)
	fd.file_selected.connect(func(p): load_table(p); fd.queue_free())
	fd.canceled.connect(fd.queue_free)
	add_child(fd)
	fd.popup_centered()


func _new_map_dialog() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "New map"
	var v := VBoxContainer.new()
	dlg.add_child(v)
	var nm := LineEdit.new()
	nm.text = "New map"
	v.add_child(nm)
	var row := HBoxContainer.new()
	v.add_child(row)
	var w := SpinBox.new()
	w.min_value = 6
	w.max_value = 80
	w.value = 24
	w.prefix = "Width"
	row.add_child(w)
	var h := SpinBox.new()
	h.min_value = 6
	h.max_value = 80
	h.value = 16
	h.prefix = "Height"
	row.add_child(h)
	var keep := CheckBox.new()
	keep.text = "Keep tokens that still fit"
	keep.button_pressed = true
	v.add_child(keep)
	dlg.confirmed.connect(func():
		var m := BattleMap.new(int(w.value), int(h.value))
		m.name = nm.text.strip_edges() if nm.text.strip_edges() != "" else "New map"
		state.map = m
		if keep.button_pressed:
			state.tokens = state.tokens.filter(func(t): return m.fits(TableState.cell_of(t), BattleMap.size_cells(t.size)))
		else:
			state.tokens.clear()
		selected = -1
		_rebuild_map()
		_rebuild_tokens()
		_recompute_reach()
		dlg.queue_free())
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered(Vector2i(420, 160))


# ================================================================ combat (step 5)

const C_TURN := Color("7fcf8a")
const C_TARGET := Color(1.0, 0.3, 0.25, 0.5)
const ATTACK_BUTTONS := [["light", "Light"], ["heavy", "Heavy"], ["precise", "Precise"],
	["thrown_light", "Thrown (light)"], ["thrown_heavy", "Thrown (heavy)"]]
const CONDITION_NAMES := {"downed": "Downed", "mortal": "Mortally wounded", "prone": "Prone",
	"defend": "Defending", "disengage": "Disengaged", "hunker": "Hunkered down",
	"retreat": "Retreating", "surprised": "Surprised", "play_dead": "Playing dead", "dead": "Dead"}

signal choice_made(id: String)

var combat: Combat
var target_mode := ""          # attack kind or "push" while choosing a target
var move_mode := "move"        # move | crawl | stride
var weapon_choice := {}        # token id -> weapon index
var auto_enemies := true       # enemies pick reactions / opportunity attacks themselves
var auto_party := false        # tests: party reactions picked automatically too
var modal: Control = null
var combat_box: VBoxContainer
var busy := false              # an attack or move is being resolved


func cmb() -> Combat:
	if combat == null or combat.state != state:
		combat = Combat.new(state, dice, rd, characters)
	return combat


func in_combat() -> bool:
	return cmb().active()


func _conditions(t: Dictionary) -> Array:
	var out := []
	for k in CONDITION_NAMES:
		if bool(t.get(k, false)):
			out.append(CONDITION_NAMES[k])
	return out


# ---------------------------------------------------------------- tracker panel

func _build_combat_panel(root: Control) -> void:
	var cp := _panel(root)
	cp.offset_left = 6
	cp.offset_top = 52
	cp.offset_right = 300
	cp.offset_bottom = 52
	cp.grow_vertical = Control.GROW_DIRECTION_END
	combat_box = VBoxContainer.new()
	combat_box.add_theme_constant_override("separation", 4)
	cp.add_child(combat_box)
	_refresh_combat_panel()


func _refresh_combat_panel() -> void:
	if combat_box == null:
		return
	for c in combat_box.get_children():
		c.queue_free()
	var c := cmb()
	combat_box.add_child(_heading("Combat"))
	if not c.active():
		combat_box.add_child(_rich("[color=#%s]No fight running. Place tokens, then start.[/color]" % C_DIM.to_html(false)))
		combat_box.add_child(_button("Start combat…", _start_combat_dialog))
		var au := CheckBox.new()
		au.text = "Enemies react on their own"
		au.button_pressed = auto_enemies
		au.toggled.connect(func(on): auto_enemies = on)
		combat_box.add_child(au)
		return
	if c.phase() == "conclusion":
		combat_box.add_child(_rich("[b]Encounter Conclusion[/b]\nOne action per player character, then Finish."))
		for t in state.tokens:
			if c.profile(t).rank != "pc" or not c.alive(t):
				continue
			var row := HBoxContainer.new()
			combat_box.add_child(row)
			var nl := Label.new()
			nl.text = str(t.name)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.clip_text = true
			row.add_child(nl)
			var ok := c.can_conclude(t)
			for a in [["second_wind", "Second Wind"], ["draw_mana", "Draw Mana"]]:
				var b := _button(a[1], func():
					for l in c.conclusion_action(t, a[0]):
						_log(l)
					_after_combat_change())
				b.disabled = not ok
				row.add_child(b)
		combat_box.add_child(_button("Finish encounter", func():
			for l in c.finish_conclusion():
				_log(l)
			_after_combat_change()))
		return
	combat_box.add_child(_rich("Round [b]%d[/b]" % int(state.combat.round)))
	for id in state.combat.order:
		var t := state.token(int(id))
		if t.is_empty():
			continue
		var cur := int(id) == c.current_id()
		var b := Button.new()
		var tags := _conditions(t)
		var hp := " %d/%d" % [int(t.get("hp", 0)), int(t.get("max_hp", 0))] if t.has("hp") else ""
		b.text = "%s %s  [%d]%s  AP %d RP %d%s" % ["▶" if cur else "  ", t.name, int(t.get("initiative", 0)),
			hp, int(t.get("ap", 0)), c.rp_now(t), ("  · " + ", ".join(tags)) if not tags.is_empty() else ""]
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.clip_text = true
		b.custom_minimum_size.x = 270
		if not c.alive(t):
			b.add_theme_color_override("font_color", C_DIM.darkened(0.3))
		elif cur:
			b.add_theme_color_override("font_color", C_TURN)
		else:
			b.add_theme_color_override("font_color", _side_color(t.side).lightened(0.3))
		b.pressed.connect(_focus_token.bind(int(id)))
		combat_box.add_child(b)
	var row := HBoxContainer.new()
	combat_box.add_child(row)
	row.add_child(_button("End turn", _end_turn))
	row.add_child(_button("End combat", func():
		_cancel_target()
		for l in cmb().begin_conclusion():
			_log(l)
		_after_combat_change()))


func _focus_token(id: int) -> void:
	_select(id)
	var t := state.token(id)
	if t.is_empty():
		return
	var n := BattleMap.size_cells(t.size)
	_pad_cursor_to(Vector2(TableState.cell_of(t)) + Vector2(n, n) * 0.5)


func _after_combat_change() -> void:
	for t in state.tokens:
		_update_token_label(t)
	_refresh_token_list()
	_refresh_combat_panel()
	_recompute_reach()
	_show_info()


func _start_combat_dialog() -> void:
	var living := state.tokens.filter(func(t): return not bool(t.get("dead", false)))
	if living.is_empty():
		_log("[color=#%s]Put some tokens on the map first.[/color]" % C_BAD.to_html(false))
		return
	var v := _open_modal("Start combat")
	v.add_child(_rich("Tick anyone who is [b]surprised[/b] (0 RP until their first turn or until attacked; everyone else gets +1 initiative). Optionally pick who fired the [b]first shot[/b] — they go first."))
	var boxes := {}
	for t in living:
		var cb := CheckBox.new()
		cb.text = "%s surprised" % t.name
		v.add_child(cb)
		boxes[int(t.id)] = cb
	var fs := OptionButton.new()
	fs.add_item("First shot: nobody")
	fs.set_item_metadata(0, -1)
	for t in living:
		fs.add_item("First shot: %s" % t.name)
		fs.set_item_metadata(fs.item_count - 1, int(t.id))
	v.add_child(fs)
	var row := HBoxContainer.new()
	v.add_child(row)
	var go := _button("Roll initiative and start", func():
		var sur := []
		for id in boxes:
			if boxes[id].button_pressed:
				sur.append(id)
		var first: int = fs.get_item_metadata(fs.selected)
		_close_modal()
		start_combat(sur, first))
	row.add_child(go)
	row.add_child(_button("Cancel", _close_modal))
	go.grab_focus.call_deferred()


func start_combat(surprised: Array = [], first_shot := -1) -> void:
	for l in cmb().start(surprised, first_shot):
		_log(l)
	move_mode = "move"
	_after_combat_change()
	_focus_token(cmb().current_id())


func _end_turn() -> void:
	if busy or not in_combat():
		return
	_cancel_target()
	move_mode = "move"
	for l in cmb().end_turn():
		_log(l)
	_after_combat_change()
	_focus_token(cmb().current_id())


# ---------------------------------------------------------------- side panel: the turn

func _combat_tools(t: Dictionary) -> void:
	var c := cmb()
	var tags := _conditions(t)
	if not tags.is_empty():
		info_box.add_child(_rich("[color=#%s]%s[/color]" % [C_BAD.to_html(false), ", ".join(tags)]))
	if t.has("injuries") and not (t.injuries as Array).is_empty():
		info_box.add_child(_rich("[color=#%s]Injuries: %s[/color]" % [C_DIM.to_html(false), ", ".join(t.injuries)]))
	if not c.active() or c.phase() != "turns":
		return
	var p := c.profile(t)
	info_box.add_child(_heading("Turn" if c.is_current(t) else "Waiting"))
	info_box.add_child(_rich("AP [b]%d[/b] / %d   RP [b]%d[/b] / %d   Mana [b]%d[/b] / %d" % [int(t.get("ap", 0)), int(p.max_ap),
		c.rp_now(t), int(p.max_rp), int(t.get("mana", p.max_mana)), int(p.max_mana)]))
	if not c.is_current(t):
		info_box.add_child(_rich("[color=#%s]Not their turn. Reactions (Dodge, Block, opportunity attacks) are asked for when they come up.[/color]" % C_DIM.to_html(false)))
		return
	if bool(t.get("mortal", false)):
		info_box.add_child(_rich("Mortally wounded: no actions."))
		info_box.add_child(_button("End turn", _end_turn))
		return
	# weapon
	var weapons: Array = p.weapons
	var wi: int = clampi(int(weapon_choice.get(int(t.id), 0)), 0, weapons.size() - 1)
	var wo := OptionButton.new()
	for w in weapons:
		var desc := ("ranged %d ft" % int(w.range)) if w.ranged else ("melee %s ft" % ("5-10" if int(w.reach) > 5 else "5"))
		wo.add_item("%s (%s%s)" % [w.name, desc, ", two-handed" if w.two_handed else ""])
	wo.select(wi)
	wo.fit_to_longest_item = false
	wo.clip_text = true
	wo.custom_minimum_size.x = 10
	wo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wo.item_selected.connect(func(i): weapon_choice[int(t.id)] = i)
	info_box.add_child(wo)
	var downed := bool(t.get("downed", false))
	# attacks
	var grid := GridContainer.new()
	grid.columns = 2
	info_box.add_child(grid)
	if downed:
		var rb := _button("Throw Rock (2 AP)", _begin_target.bind("rock"))
		rb.disabled = int(t.get("ap", 0)) < 2
		grid.add_child(_fit(rb))
	else:
		for a in ATTACK_BUTTONS:
			var cost: int = Combat.AP_COST[a[0]]
			var b := _button("%s (%d AP)" % [a[1], cost], _begin_target.bind(a[0]))
			b.disabled = int(t.get("ap", 0)) < cost
			if (a[0] in ["light", "thrown_light"] and p.light.get("none", false)) or (a[0] in ["heavy", "thrown_heavy"] and p.heavy.get("none", false)):
				b.disabled = true
				b.tooltip_text = "Not in its stat block"
			grid.add_child(_fit(b))
	# movement kind
	var mrow := HBoxContainer.new()
	info_box.add_child(mrow)
	var ml := Label.new()
	ml.text = "Move:"
	mrow.add_child(ml)
	var modes := [["move", "Walk"], ["crawl", "Crawl 5 ft (2 AP)"]]
	if downed:
		modes = [["crawl", "Crawl 5 ft (2 AP)"]]
		move_mode = "crawl"
	elif bool(t.get("prone", false)) and move_mode == "move":
		move_mode = "crawl"
	if p.rank == "grunt" and not downed:
		modes.append(["stride", "Stride ×2 (1 AP)"])
	var mo := OptionButton.new()
	_fit(mo)
	mo.fit_to_longest_item = false
	for m in modes:
		mo.add_item(m[1])
		mo.set_item_metadata(mo.item_count - 1, m[0])
		if m[0] == move_mode:
			mo.select(mo.item_count - 1)
	mo.item_selected.connect(func(i):
		move_mode = mo.get_item_metadata(i)
		_recompute_reach())
	mrow.add_child(mo)
	# basic actions
	var ag := GridContainer.new()
	ag.columns = 2
	info_box.add_child(ag)
	for a in c.actions_for(t):
		var label := "%s (%d AP)" % [a.name, a.cost] if not "AP" in str(a.name) else str(a.name)
		var b := _button(label, _basic_action.bind(a.id) if not a.target else _begin_target.bind(a.id))
		b.disabled = not a.ok
		b.tooltip_text = str(a.why)
		ag.add_child(_fit(b))
	var eb := _button("End turn", _end_turn)
	info_box.add_child(eb)


## Grid buttons share the panel width and clip long labels instead of widening the panel.
func _fit(b: Control) -> Control:
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.x = 10
	if b is Button:
		(b as Button).clip_text = true
	return b


func _basic_action(id: String) -> void:
	var t := state.token(selected)
	var r := cmb().do_action(t, id)
	if id == "stand" and r.ok:
		move_mode = "move"
	for l in r.get("lines", []):
		_log(l)
	if not r.ok:
		_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), r.get("why", "")])
	_after_combat_change()


# ---------------------------------------------------------------- targeting

func _weapon_of(t: Dictionary) -> Dictionary:
	var ws: Array = cmb().profile(t).weapons
	return ws[clampi(int(weapon_choice.get(int(t.id), 0)), 0, ws.size() - 1)]


func _begin_target(kind: String) -> void:
	if busy or selected < 0:
		return
	target_mode = kind
	if pad_panel:
		_set_pad_panel(false)
	_recompute_reach()


func _cancel_target() -> void:
	if target_mode != "":
		target_mode = ""
		_recompute_reach()


## Valid targets for the current attack / push, for the red highlight.
func _valid_targets() -> Array:
	var out := []
	var att := state.token(selected)
	if att.is_empty():
		return out
	for t in state.tokens:
		if int(t.id) == int(att.id) or not cmb().alive(t):
			continue
		if target_mode == "push":
			if cmb().distance_ft(att, t) <= 5:
				out.append(t)
		elif cmb().attack_check(att, t, target_mode, _weapon_of(att)).ok:
			out.append(t)
	return out


func _show_targets() -> void:
	var mm := overlay.multimesh
	var ts := _valid_targets()
	var cells := []
	for t in ts:
		cells.append_array(state.cells_of(t))
	mm.instance_count = cells.size()
	for i in cells.size():
		var c: Vector2i = cells[i]
		mm.set_instance_transform(i, Transform3D(Basis(), Vector3(c.x + 0.5, 0.015, c.y + 0.5)))
		mm.set_instance_color(i, C_TARGET)


func _target_status() -> String:
	var att := state.token(selected)
	var name: String = "Push" if target_mode == "push" else Combat.ATTACK_NAMES.get(target_mode, target_mode)
	var base := "%s: choose a target (red). Esc / B or a click on empty ground cancels." % name
	var t := state.token_at(hover_cell) if state.map.in_bounds(hover_cell) else {}
	if t.is_empty() or att.is_empty() or int(t.id) == int(att.id):
		return base
	if target_mode == "push":
		return "Push %s" % t.name if cmb().distance_ft(att, t) <= 5 else "%s is not next to %s" % [t.name, att.name]
	var chk := cmb().attack_check(att, t, target_mode, _weapon_of(att))
	if not chk.ok:
		return "%s: %s" % [t.name, chk.why]
	var cv := "" if chk.cover == "none" else ", %s cover" % chk.cover
	return "%s on %s — %d ft%s%s" % [name, t.name, int(chk.distance), cv, " (ranged)" if chk.ranged else ""]


func _target_click(c: Vector2i) -> void:
	var t := state.token_at(c) if state.map.in_bounds(c) else {}
	var att := state.token(selected)
	if t.is_empty() or att.is_empty() or int(t.id) == int(att.id):
		_cancel_target()
		return
	var kind := target_mode
	if kind == "push":
		if cmb().distance_ft(att, t) > 5:
			return
		target_mode = ""
		busy = true
		var resist := await _ask_push_resist(t)
		var r := cmb().push(att, t, resist)
		for l in r.lines:
			_log(l)
		if r.moved:
			var node: Node3D = token_nodes[int(t.id)]
			var tw := create_tween()
			tw.tween_property(node, "position", _token_pos(t), 0.15)
			await tw.finished
		busy = false
		_after_combat_change()
		return
	var chk := cmb().attack_check(att, t, kind, _weapon_of(att))
	if not chk.ok:
		_log("[color=#%s]%s[/color]" % [C_BAD.to_html(false), chk.why])
		return
	target_mode = ""
	await attack(att, t, kind)


## One full attack: ranged attacks first draw opportunity attacks from adjacent enemies, then
## accuracy and damage are rolled, the defender picks a reaction, and the result is applied.
func attack(att: Dictionary, def: Dictionary, kind: String) -> void:
	target_mode = ""
	busy = true
	var w := _weapon_of(att)
	var chk := cmb().attack_check(att, def, kind, w)
	if chk.ok and chk.ranged and in_combat():
		for eid in _adjacent_threats(att):
			await _opportunity(state.token(eid), att, "makes a ranged attack")
			if not cmb().can_act(att) or bool(att.get("downed", false)):
				_log("   %s's attack is cancelled." % att.name)
				busy = false
				_after_combat_change()
				return
	var roll := cmb().roll_attack(att, kind, w)
	var reaction := await _choose_reaction(att, def, roll, str(chk.cover))
	var res := cmb().resolve(att, def, roll, reaction, str(chk.cover))
	for l in res.lines:
		_log(l)
	busy = false
	_after_combat_change()


## Enemies with `t` inside their melee threat range (for ranged-attack opportunity attacks).
func _adjacent_threats(t: Dictionary) -> Array:
	var out := []
	for e in state.tokens:
		if not Combat.hostile(e, t) or not cmb().can_act(e) or bool(e.get("downed", false)):
			continue
		var p := cmb().profile(e)
		var d := cmb().distance_ft(t, e)
		if d >= int(p.reach_min) and d <= int(p.reach):
			out.append(int(e.id))
	return out


## An opportunity attack by `att` on `def`. The attacker picks Light (0 RP), Heavy / Precise
## (1 RP) or skips it; then the defender reacts as usual.
func _opportunity(att: Dictionary, def: Dictionary, why: String) -> void:
	var c := cmb()
	var opts := [{"id": "skip", "label": "Let them go", "ok": true}]
	for k in [["opp_light", "Light (0 RP)"], ["opp_heavy", "Heavy (1 RP)"], ["opp_precise", "Precise (1 RP)"]]:
		var chk := c.attack_check(att, def, k[0], {"reach": int(c.profile(att).reach), "reach_min": 0})
		opts.append({"id": k[0], "label": k[1], "ok": chk.ok, "why": chk.why})
	var pick := "skip"
	if _auto_for(att):
		pick = "opp_light" if opts[1].ok else "skip"
	else:
		pick = await _ask("Attack of opportunity", "[b]%s[/b] %s next to [b]%s[/b]. Attack them?" % [def.name, why, att.name], opts)
	if pick == "skip":
		_log("   %s lets %s go." % [att.name, def.name])
		return
	var roll := c.roll_attack(att, pick, {"two_handed": false})
	var reaction := await _choose_reaction(att, def, roll, "none")
	var res := c.resolve(att, def, roll, reaction, "none")
	for l in res.lines:
		_log(l)
	_after_combat_change()


func _auto_for(t: Dictionary) -> bool:
	return auto_party or (auto_enemies and t.side != "party")


## The defender's choice after seeing the accuracy and damage rolls.
func _choose_reaction(att: Dictionary, def: Dictionary, roll: Dictionary, cover: String) -> String:
	var c := cmb()
	var opts := c.reactions_for(def)
	var prev := {}
	for o in opts:
		prev[o.id] = c.preview(att, def, roll, o.id, cover)
	if bool(def.get("downed", false)):
		return "none"
	if _auto_for(def):
		return _auto_reaction(def, opts, prev)
	var lines := ["[b]%s[/b] attacks [b]%s[/b] with a %s." % [att.name, def.name, Combat.ATTACK_NAMES.get(roll.kind, roll.kind)],
		"Accuracy: d20 [%d] %+d = [b]%d[/b]%s" % [roll.d20, roll.acc_bonus, roll.accuracy, "  [color=#e2b55a]natural 20![/color]" if int(roll.d20) == 20 else ""],
		"Damage: %s %s = [b]%d[/b]" % [roll.expr, str(roll.dice), roll.damage]]
	if cover != "none":
		lines.append("%s has %s cover." % [def.name, cover])
	var buttons := []
	var names := {"none": "Take it", "dodge": "Dodge", "block": "Block"}
	for o in opts:
		var pv: Dictionary = prev[o.id]
		var outcome := "miss" if not pv.hit else ("%d damage%s" % [pv.damage, " (crit)" if pv.crit else ""])
		var cost := "" if o.id == "none" else (" (%d RP)" % o.rp)
		buttons.append({"id": o.id, "label": "%s%s → %s" % [names[o.id], cost, outcome], "ok": o.ok, "why": o.why})
	lines.append("%s has %d RP. Choose a reaction:" % [def.name, c.rp_now(def)])
	return await _ask("%s is attacked" % def.name, "\n".join(lines), buttons)


## Simple enemy logic: Dodge if that makes it miss, else Block if it saves a lot, else nothing.
func _auto_reaction(def: Dictionary, opts: Array, prev: Dictionary) -> String:
	var ok := {}
	for o in opts:
		ok[o.id] = o.ok
	var none: Dictionary = prev.none
	if not none.hit:
		return "none"
	if ok.get("dodge", false) and not prev.dodge.hit:
		return "dodge"
	if ok.get("block", false) and int(none.damage) - int(prev.block.damage) >= 5:
		return "block"
	return "none"


func _ask_push_resist(t: Dictionary) -> bool:
	if cmb().rp_now(t) < 1 or bool(t.get("downed", false)):
		return false
	if _auto_for(t):
		return cmb().rp_now(t) >= 2
	var r := await _ask("Push", "[b]%s[/b] is being pushed 5 ft. Spend 1 RP to hold your ground? (%d RP left)" % [t.name, cmb().rp_now(t)],
		[{"id": "resist", "label": "Resist (1 RP)", "ok": true}, {"id": "no", "label": "Get pushed", "ok": true}])
	return r == "resist"


# ---------------------------------------------------------------- modal prompt

func _open_modal(title: String) -> VBoxContainer:
	_close_modal()
	var shade := ColorRect.new()
	shade.color = Color(0, 0, 0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	ui.get_child(0).add_child(shade)
	modal = shade
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var p := _panel(center)
	p.custom_minimum_size = Vector2(560, 0)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	v.add_child(_heading(title))
	return v


func _close_modal() -> void:
	if modal:
		modal.queue_free()
		modal = null
		get_viewport().gui_release_focus()


## Show a question with buttons and wait for the answer. options: [{id, label, ok, why}].
func _ask(title: String, body: String, options: Array) -> String:
	var v := _open_modal(title)
	v.add_child(_rich(body))
	var first: Button = null
	for o in options:
		var b := _button(str(o.label), func(): choice_made.emit(str(o.id)))
		b.disabled = not bool(o.get("ok", true))
		if b.disabled and str(o.get("why", "")) != "":
			b.text += "  — " + str(o.why)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		v.add_child(b)
		if first == null and not b.disabled:
			first = b
	if pad_active:
		v.add_child(_rich("[color=#%s]D-pad to choose, A to confirm.[/color]" % C_DIM.to_html(false)))
	if first:
		first.grab_focus.call_deferred()
	var id: String = await choice_made
	_close_modal()
	return id


# ---------------------------------------------------------------- movement in combat

## Walk a path square by square; leaving an enemy's reach gives it an opportunity attack first.
## Returns the cell the token actually ended on.
func _walk_path(t: Dictionary, path: Array[Vector2i]) -> Vector2i:
	var node: Node3D = token_nodes[int(t.id)]
	var n := BattleMap.size_cells(t.size)
	var at := path[0]
	for i in range(1, path.size()):
		var nxt := path[i]
		if in_combat():
			for eid in cmb().opportunity_attackers(t, at, nxt):
				t.cell = [at.x, at.y]
				await _opportunity(state.token(eid), t, "moves away")
				if not cmb().can_act(t) or bool(t.get("downed", false)):
					t.cell = [at.x, at.y]
					return at
		var tw := create_tween()
		tw.tween_property(node, "position", Vector3(nxt.x + n * 0.5, 0, nxt.y + n * 0.5), 0.12)
		await tw.finished
		at = nxt
	t.cell = [at.x, at.y]
	return at
