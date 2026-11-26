class_name VrRig
extends Node3D
## Quest VR (OpenXR), or `--vrsim` on the PC (a plain camera for the head, scripted controllers).
##
## The whole 2D app (menu, creator, lobby, table UI) runs inside one off-screen SubViewport
## (ui_vp, 1920x1080). Each panel of it is shown as its own floating VrPanel cut from that screen,
## so VR reuses the PC UI as is. The table's 3D map is moved and scaled here (map_root), sitting on
## a real-size table in a small room (or your real room with passthrough).
##
## Dice: trigger or grip at a die adds it to that hand (one after another, up to 10); swing and let
## go of the grip to throw them all as one roll, or press A / X to toss them; B puts them back.
## Controls: trigger = click (panels, squares, tokens) - grip = grab (token, panel, die; both grips
## on the map zoom + turn it on the table) - left stick: walk around the table - right stick:
## snap turn (left/right), zoom the map (up/down), scroll a panel you point at - B = back /
## cancel - Y = wrist menu - X = panels on/off.

const UI_SIZE := Vector2i(1920, 1080)
const PX_FLOAT := 0.0008         # metres per UI pixel, floating panels
const PX_SCREENS := 0.001        # table screens (further away)
const ARC_R := 0.8               # floating panels: distance from your eyes
const SCREENS_R := 1.45          # table screens: distance from you (past the far edge)
const PX_SCREEN := 0.0008        # full-screen menus
const LIFE := 1.524              # 5 ft
const RAY_LEN := 4.0
const DIE := 0.022
const WALK_SPEED := 1.4          # m/s at full left stick
const THROW_SPEED := 0.8         # m/s: letting go of the grip faster than this throws the dice
const TRAY_AT := Vector3(0.3, 0.0, -0.12)    # dice tray, relative to the table top's front-right

var sim := false
var origin: Node3D
var head: Node3D
var hands := {}                  # side -> Node3D (XRController3D, or Node3D in --vrsim)
var room: VrRoom
var ui_vp: SubViewport
var scene: Node
var table: Node3D                # the table scene while it's open

var panels := {}                 # key -> VrPanel (crops of ui_vp)
var wrist: VrPanel
var wrist_ui: VrWrist
var keyboard: VrPanel
var kb_ui: VrKeyboard
var _kb_vp: SubViewport
var _wrist_vp: SubViewport
var lasers := {}
var dots := {}

var layout := "floating"         # or "screens"
var panels_on := true
var passthrough := false
var wrist_on := true
var turn_mode := "snap"          # "snap" (30 degree steps) or "smooth"
var turn_speed := 90.0           # smooth turning, degrees per second at full stick (wrist slider)
var map_center := Vector3(0, 0.744, -0.62)
var map_yaw := 0.0
var map_scale := 0.05

var _sim_in := {"left": {}, "right": {}}
var _was := {"left": {}, "right": {}}
var _target := {"left": {}, "right": {}}   # what each laser points at this frame
var _press := {}                 # side -> {vp, pixel} while the trigger holds a UI press
var _grab := {}                  # side -> grab info
var _two := {}                   # two-hand map grab start
var _active := "right"           # the laser that drives the UI mouse
var _mouse := {}                 # vp -> last pixel sent
var _hand_hist := {"left": [], "right": []}
var _stick_flick := {"left": false, "right": false}
var _scroll_t := 0.0
var _hover_cell := Vector2i(-1, -1)
var _paint_cell := Vector2i(-1, -1)
var tray: Node3D
var _tray_slots := {}            # sides -> die
var _prefs := {}


static func start(session: Node) -> VrRig:
	var args := OS.get_cmdline_user_args()
	var is_sim := args.has("--vrsim")
	if not is_sim:
		if not (OS.has_feature("quest") or args.has("--xr")):
			return null
		var xr := XRServer.find_interface("OpenXR")
		if xr == null or not xr.is_initialized():
			return null
	var rig := VrRig.new()
	rig.sim = is_sim
	rig.name = "VR"
	session.get_tree().root.add_child.call_deferred(rig)
	return rig


func _ready() -> void:
	process_priority = 100        # after the table, so the map pose wins each frame
	_prefs = _session().settings.get("vr", {}) if typeof(_session().settings.get("vr")) == TYPE_DICTIONARY else {}
	layout = str(_prefs.get("layout", "floating"))
	turn_mode = str(_prefs.get("turn_mode", "snap"))
	turn_speed = clampf(float(_prefs.get("turn_speed", 90.0)), 20.0, 240.0)
	panels_on = bool(_prefs.get("panels_on", true))
	passthrough = bool(_prefs.get("passthrough", false))
	if sim:
		origin = Node3D.new()
		var c := Camera3D.new()
		c.fov = 90
		c.near = 0.02
		c.far = 60.0
		c.position = Vector3(0, 1.2, 0.05)
		c.rotation.x = -0.35
		head = c
	else:
		get_viewport().use_xr = true
		origin = XROrigin3D.new()
		head = XRCamera3D.new()
		(head as XRCamera3D).near = 0.02
		(head as XRCamera3D).far = 60.0     # a short range keeps depth precise (no flicker on the table)
	add_child(origin)
	origin.add_child(head)
	(head as Camera3D).current = true
	for side in ["left", "right"]:
		var h: Node3D
		if sim:
			h = Node3D.new()
			h.position = Vector3(-0.2 if side == "left" else 0.2, 0.95, -0.25)
		else:
			var xc := XRController3D.new()
			xc.tracker = "left_hand" if side == "left" else "right_hand"
			xc.pose = "aim"
			h = xc
		h.name = side.capitalize() + "Hand"
		origin.add_child(h)
		hands[side] = h
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.035, 0.03, 0.1)
		body.mesh = bm
		body.position = Vector3(0, 0, 0.04)
		body.material_override = _unshaded(Color(0.18, 0.19, 0.24))
		h.add_child(body)
		var laser := MeshInstance3D.new()
		var lm := BoxMesh.new()
		lm.size = Vector3(0.002, 0.002, 1.0)
		laser.mesh = lm
		laser.material_override = _unshaded(Color(1, 0.85, 0.4, 0.6), true)
		h.add_child(laser)
		lasers[side] = laser
		var dot := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.006
		sm.height = 0.012
		dot.mesh = sm
		dot.material_override = _unshaded(Color(1, 0.9, 0.5), false, true)
		dot.top_level = true
		h.add_child(dot)
		dots[side] = dot
	room = VrRoom.new()
	add_child(room)

	ui_vp = SubViewport.new()
	ui_vp.name = "UI"
	ui_vp.size = UI_SIZE
	ui_vp.transparent_bg = true
	ui_vp.disable_3d = true
	ui_vp.gui_embed_subwindows = true
	ui_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(ui_vp)

	_wrist_vp = _sub_vp(Vector2i(540, 470))
	wrist_ui = VrWrist.new(self)
	_wrist_vp.add_child(wrist_ui)
	wrist = VrPanel.new(_wrist_vp, 0.00026, 5)
	wrist.grabbable = false
	add_child(wrist)
	_kb_vp = _sub_vp(Vector2i(1060, 380))
	kb_ui = VrKeyboard.new()
	_kb_vp.add_child(kb_ui)
	kb_ui.key.connect(_kb_key)
	kb_ui.closed.connect(func(): ui_vp.gui_release_focus())
	keyboard = VrPanel.new(_kb_vp, 0.00052, 6)
	keyboard.grabbable = false
	keyboard.visible = false
	add_child(keyboard)

	tray = Node3D.new()
	add_child(tray)
	_set_passthrough(passthrough)
	var cur := get_tree().current_scene
	if cur:
		cur.get_parent().remove_child(cur)
		_set_scene(cur)


func _session() -> Node:
	return get_node("/root/Session")


func _sub_vp(size: Vector2i) -> SubViewport:
	var v := SubViewport.new()
	v.size = size
	v.transparent_bg = true
	v.disable_3d = true
	v.gui_embed_subwindows = true
	v.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(v)
	return v


func _unshaded(c: Color, alpha := false, on_top := false) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = c
	if alpha or c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if on_top:
		m.no_depth_test = true
		m.render_priority = 10
	return m


# ================================================================ screens

func load_scene(path: String) -> void:
	if scene and is_instance_valid(scene):
		ui_vp.remove_child(scene)
		scene.queue_free()
	_set_scene((load(path) as PackedScene).instantiate())


func _set_scene(s: Node) -> void:
	scene = s
	table = null
	for k in panels:
		(panels[k] as Node).queue_free()
	panels.clear()
	_clear_tray()
	room.show_table(true, passthrough)
	ui_vp.add_child(s)
	if s.has_method("cell_from_ray"):
		_attach_table(s)


func _attach_table(t: Node3D) -> void:
	table = t
	t.vr = self
	t.face_cam = head
	for c in t.get_children():
		if c is WorldEnvironment or c is DirectionalLight3D:
			c.queue_free()      # the room lights the map
	var top := VrRoom.TABLE_TOP
	var sz := VrRoom.TABLE_SIZE
	t.dice3d.set_area(Rect2(top.x - sz.x * 0.5, top.z - sz.y * 0.5, sz.x, sz.y), top.y, DIE, 1.0, 1.3, true, true)
	t.dice3d.use_spawn_from = true
	t.dice3d.spawn_from = top + Vector3(0, 0.18, sz.y * 0.4)
	t.dice3d.spawn_hint = top
	tabletop()
	_fill_tray()


## The map as miniatures on the table.
func tabletop() -> void:
	if table == null:
		return
	var m = table.state.map
	map_scale = minf(minf(1.45 / m.width, 0.88 / m.height), 0.07)
	map_center = VrRoom.TABLE_TOP + Vector3(0, 0.004, 0)
	map_yaw = 0.0


## The map at life size around you (1.5 m squares), centred where you stand.
func life_size() -> void:
	if table == null:
		return
	var hp := head.global_position
	var focus := Vector2(table.state.map.width * 0.5, table.state.map.height * 0.5)
	if table.selected >= 0:
		var tp: Vector3 = table._token_pos(table.state.token(table.selected))
		focus = Vector2(tp.x, tp.z)
	map_scale = LIFE
	map_yaw = 0.0
	# the focus square lands 1.5 m in front of you
	var off := Vector3(focus.x - table.state.map.width * 0.5, 0, focus.y - table.state.map.height * 0.5) * LIFE
	map_center = Vector3(hp.x, 0.012, hp.z - 1.5) - off


func _place_map() -> void:
	if table == null:
		return
	# the map lies on the table top (tabletop), or on the floor (life size): never in the air
	map_center.y = VrRoom.TABLE_TOP.y + 0.004 if map_scale < 0.2 else 0.012
	if map_scale < 0.2:
		var half := VrRoom.TABLE_SIZE * 0.5
		map_center.x = clampf(map_center.x, VrRoom.TABLE_TOP.x - half.x, VrRoom.TABLE_TOP.x + half.x)
		map_center.z = clampf(map_center.z, VrRoom.TABLE_TOP.z - half.y, VrRoom.TABLE_TOP.z + half.y)
	var m = table.state.map
	var b := Basis(Vector3.UP, map_yaw).scaled(Vector3.ONE * map_scale)
	table.map_root.transform = Transform3D(b, map_center) * Transform3D(Basis(), Vector3(-m.width * 0.5, 0, -m.height * 0.5))
	var small := map_scale < 0.2
	room.show_table(small, passthrough)
	tray.visible = small
	for s in _tray_slots:
		if is_instance_valid(_tray_slots[s]):
			(_tray_slots[s] as Node3D).visible = small


# ================================================================ panels

func _px() -> float:
	return PX_SCREENS if layout == "screens" else PX_FLOAT


func _update_panels() -> void:
	var want := {}      # key -> [rect, kind]
	if table:
		var root: Control = table.ui.get_child(0)
		_collect(root, want, false)
	elif scene is Control:
		want["screen"] = [Rect2(Vector2.ZERO, Vector2(UI_SIZE)), "screen"]
	if table:
		for w in ui_vp.get_embedded_subwindows():
			if w.visible:
				want["pop%d" % w.get_instance_id()] = [Rect2(Vector2(w.position), Vector2(w.size)), "popup"]
	for k in panels.keys():
		if not want.has(k):
			(panels[k] as Node).queue_free()
			panels.erase(k)
	for k in want:
		var r: Rect2 = want[k][0]
		var kind: String = want[k][1]
		var p: VrPanel = panels.get(k)
		if p == null:
			var px := PX_SCREEN if kind == "screen" else (PX_FLOAT if kind != "panel" else _px())
			p = VrPanel.new(ui_vp, px, 3 if kind == "modal" else (4 if kind == "popup" else 1))
			p.key = k
			p.modal = kind != "panel" and kind != "screen"
			add_child(p)
			panels[k] = p
			p.set_crop(r)
			p.global_transform = _default_pose(k, kind, r)
		p.set_crop(r)
		p.visible = panels_on or p.modal or kind == "screen"


## Panels are the direct children of the table UI; full-screen children (a dialog's shade and
## centring box) are looked through, and what's inside them is a dialog.
func _collect(c: Control, want: Dictionary, modal: bool) -> void:
	for ch in c.get_children():
		if not (ch is Control) or not (ch as Control).visible:
			continue
		var r := (ch as Control).get_global_rect()
		if r.size.x < 4 or r.size.y < 4:
			continue
		if ch.has_meta("vr_screen"):
			want["modal%d" % ch.get_instance_id()] = [r, "screen"]      # a whole screen (level-up)
		elif r.size.x >= UI_SIZE.x * 0.95 and r.size.y >= UI_SIZE.y * 0.95:
			_collect(ch, want, true)
		elif modal:
			want["modal%d" % ch.get_instance_id()] = [r, "modal"]
		else:
			want["p%d_%d" % [int(r.position.x / 50.0), int(r.position.y / 30.0)]] = [r, "panel"]


func _eye() -> Vector3:
	var h := head.global_position
	if h.y < 0.5:
		h.y = 1.2
	return h


func _default_pose(key: String, kind: String, r: Rect2) -> Transform3D:
	var e := _eye()
	var saved = _prefs.get(layout, {}).get(key) if typeof(_prefs.get(layout)) == TYPE_DICTIONARY else null
	if kind == "panel" and saved is Array and saved.size() == 12:
		return _arr_xform(saved)
	var fwd := -head.global_transform.basis.z
	fwd.y = 0
	fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
	if kind == "screen":
		return _facing(e + fwd * 1.15 + Vector3(0, -0.05, 0), e)
	if kind == "modal" or kind == "popup":
		var d := 0.62 if kind == "modal" else 0.56
		return _facing(e + fwd * d + Vector3(0, -0.12, 0), e)
	# the PC screen wrapped around you, keeping its layout (so panels never overlap)
	var cx := r.get_center().x
	var cy := r.get_center().y
	var px := _px()
	if layout == "screens":
		# a wall of GM screens standing past the far edge of the table
		var a2 := (cx - UI_SIZE.x * 0.5) * px / SCREENS_R
		var y2 := VrRoom.TABLE_TOP.y - 0.02 + (UI_SIZE.y - cy) * px
		var p2 := Vector3(sin(a2) * SCREENS_R, y2, -cos(a2) * SCREENS_R)
		return _facing(p2, Vector3(0, e.y, 0))
	# floating: the left half of the screen wraps to your left (its left edge at -75 deg), the right
	# half to your right, so the empty middle (where the PC shows the map) is the table in front of you
	var a := deg_to_rad(-75) + cx * px / ARC_R if cx < UI_SIZE.x * 0.5 else deg_to_rad(75) - (UI_SIZE.x - cx) * px / ARC_R
	var y := e.y + 0.42 - cy * px
	if r.position.y > 40:
		y -= 0.08      # a gap under the top bar, so a laser from below can't clip the panel under it
	var eye := Vector3(e.x, e.y, e.z)
	var yaw := atan2(-fwd.x, -fwd.z)
	var dir := Basis(Vector3.UP, yaw) * Vector3(sin(a), 0, -cos(a))
	var pos := eye + dir * ARC_R
	pos.y = y
	return _facing(pos, Vector3(e.x, y + (e.y - y) * 0.5, e.z))


## A transform at `pos` whose +Z faces `look`.
func _facing(pos: Vector3, look: Vector3) -> Transform3D:
	var away := pos - look
	if away.length() < 0.001:
		away = Vector3.FORWARD
	return Transform3D(Basis.looking_at(away, Vector3.UP), pos)


func _xform_arr(t: Transform3D) -> Array:
	var b := t.basis
	return [b.x.x, b.x.y, b.x.z, b.y.x, b.y.y, b.y.z, b.z.x, b.z.y, b.z.z, t.origin.x, t.origin.y, t.origin.z]


func _arr_xform(a: Array) -> Transform3D:
	return Transform3D(Basis(Vector3(a[0], a[1], a[2]), Vector3(a[3], a[4], a[5]), Vector3(a[6], a[7], a[8])), Vector3(a[9], a[10], a[11]))


func _save_prefs() -> void:
	_prefs.layout = layout
	_prefs.panels_on = panels_on
	_prefs.turn_mode = turn_mode
	_prefs.turn_speed = turn_speed
	_prefs.passthrough = passthrough
	_session().settings.vr = _prefs
	_session().save_settings()


## Lays every panel out again for the current layout (forgets where you put them in it).
func relayout() -> void:
	_prefs[layout] = {}
	for k in panels:
		var p: VrPanel = panels[k]
		var r: Rect2 = p.crop
		p.px = PX_SCREEN if k == "screen" else (_px() if not p.modal else PX_FLOAT)
		p.set_crop(Rect2())
		p.set_crop(r)
		var kind := "screen" if k == "screen" else ("panel" if not p.modal else "modal")
		p.global_transform = _default_pose(k, kind, r)


func wrist_action(what: String) -> void:
	# (the wrist menu redraws at the end of this, so its buttons and slider show the new state)
	match what:
		"end_turn":
			if table:
				table._end_turn()
		"panels":
			panels_on = not panels_on
		"layout":
			layout = "screens" if layout == "floating" else "floating"
			for k in panels:
				var p: VrPanel = panels[k]
				if p.modal or k == "screen":
					continue
				var r: Rect2 = p.crop
				p.px = _px()
				p.set_crop(Rect2())
				p.set_crop(r)
				p.global_transform = _default_pose(k, "panel", r)
		"room":
			_set_passthrough(not passthrough)
		"recentre":
			if not sim:
				XRServer.center_on_hmd(XRServer.RESET_BUT_KEEP_TILT, true)
			relayout()
		"turn":
			turn_mode = "smooth" if turn_mode == "snap" else "snap"
		"tabletop":
			tabletop()
		"life":
			life_size()
	_save_prefs()
	wrist_ui._redraw()


func _set_passthrough(on: bool) -> void:
	passthrough = on
	room.set_passthrough(on)
	get_viewport().transparent_bg = on
	if not sim:
		var xr := XRServer.find_interface("OpenXR")
		if xr:
			var modes: Array = xr.get_supported_environment_blend_modes()
			if on and modes.has(XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND):
				xr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_ALPHA_BLEND
			else:
				xr.environment_blend_mode = XRInterface.XR_ENV_BLEND_MODE_OPAQUE
	room.show_table(map_scale < 0.2, passthrough)


# ================================================================ dice tray

func _tray_origin() -> Vector3:
	var top := VrRoom.TABLE_TOP
	return Vector3(top.x + TRAY_AT.x, top.y, top.z + VrRoom.TABLE_SIZE.y * 0.5 + TRAY_AT.z)


func _fill_tray() -> void:
	if table == null:
		return
	if tray.get_child_count() == 0:
		var box := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.3, 0.012, 0.07)
		box.mesh = bm
		var m := StandardMaterial3D.new()
		m.albedo_color = Color("2e2018")
		box.material_override = m
		box.position = _tray_origin() + Vector3(0, 0.006, 0)
		tray.add_child(box)
	var sides_list := [4, 6, 8, 10, 12, 20]
	for i in sides_list.size():
		var s: int = sides_list[i]
		if _tray_slots.has(s) and is_instance_valid(_tray_slots[s]):
			continue
		var d: RigidBody3D = table.dice3d.make_die(s)
		d.set_meta("tray", true)
		table.dice3d.add_child(d)
		d.global_position = _slot_pos(i)
		_tray_slots[s] = d


func _slot_pos(i: int) -> Vector3:
	return _tray_origin() + Vector3(-0.125 + i * 0.05, 0.012 + DIE * 0.6, 0)


func _clear_tray() -> void:
	_tray_slots.clear()
	for c in tray.get_children():
		c.queue_free()


# ================================================================ input

## --vrsim / tests: hold buttons ("trigger", "grip", "ax_button", "by_button", "menu_button") and the stick.
func sim_input(side: String, state: Dictionary) -> void:
	_sim_in[side] = state


func _btn(side: String, b: String) -> bool:
	if sim:
		return bool(_sim_in[side].get(b, false))
	var c := hands[side] as XRController3D
	match b:
		"trigger":
			return c.get_float("trigger") > 0.6 or c.is_button_pressed("trigger_click")
		"grip":
			return c.get_float("grip") > 0.6 or c.is_button_pressed("grip_click")
	return c.is_button_pressed(b)


func _stick(side: String) -> Vector2:
	if sim:
		return _sim_in[side].get("stick", Vector2.ZERO)
	return (hands[side] as XRController3D).get_vector2("primary")


func _ray(side: String) -> Array:
	var h: Node3D = hands[side]
	return [h.global_position, (-h.global_transform.basis.z).normalized()]


## What a laser points at: {kind: "kb"|"wrist"|"ui"|"die"|"token"|"map"|"", ...}.
func _pick(side: String) -> Dictionary:
	var r := _ray(side)
	var o: Vector3 = r[0]
	var d: Vector3 = r[1]
	var best := {}
	var cands: Array = []
	if keyboard.visible:
		cands.append(keyboard)
	if wrist.visible and side == "right":
		cands.append(wrist)
	for k in panels:
		cands.append(panels[k])
	for p in cands:
		var h: Dictionary = (p as VrPanel).hit(o, d)
		if h.is_empty():
			continue
		var pri := (p as VrPanel).get("material_override").render_priority as int
		if best.is_empty() or pri > int(best.pri) or (pri == int(best.pri) and h.dist < best.dist):
			best = h
			best.pri = pri
			best.panel = p
			best.kind = "kb" if p == keyboard else ("wrist" if p == wrist else "ui")
	if not best.is_empty():
		return best
	if table:
		# loose dice (the tray): a sphere test
		var bd := -1.0
		for die in table.dice3d.get_children():
			if not (die is RigidBody3D) or not (die as Node3D).is_visible_in_tree() or (not die.has_meta("tray") and not (die as RigidBody3D).sleeping):
				continue
			if _held_dice().has(die):
				continue
			var c: Vector3 = (die as Node3D).global_position
			var t := (c - o).dot(d)
			if t > 0 and t < RAY_LEN and (o + d * t).distance_to(c) < DIE * 0.9 and (bd < 0 or t < bd):
				bd = t
				best = {"kind": "die", "die": die, "dist": t, "point": o + d * t}
		if not best.is_empty():
			return best
		var cell: Vector2i = table.cell_from_ray(o, d)
		if table.state.map.in_bounds(cell):
			var inv: Transform3D = table.map_root.global_transform.affine_inverse()
			var lo := inv * o
			var ld := (inv.basis * d)
			var tt := -lo.y / ld.y
			var pt: Vector3 = table.map_root.global_transform * (lo + ld * tt)
			var dist := o.distance_to(pt)
			if dist < RAY_LEN * maxf(1.0, map_scale * 4.0):
				var tok: Dictionary = table.state.token_at(cell)
				return {"kind": "token" if not tok.is_empty() else "map", "cell": cell, "dist": dist,
					"point": pt, "token": tok}
	return {}


func _process(delta: float) -> void:
	_place_map()
	_update_panels()
	_place_wrist()
	_update_keyboard()
	for side in ["left", "right"]:
		var h: Node3D = hands[side]
		var hist: Array = _hand_hist[side]
		hist.append([h.global_position, delta])
		if hist.size() > 6:
			hist.pop_front()
	var now := {}
	for side in ["left", "right"]:
		now[side] = {}
		for b in ["trigger", "grip", "ax_button", "by_button", "menu_button"]:
			now[side][b] = _btn(side, b)
	for side in ["right", "left"]:
		_target[side] = _pick(side) if not _grab.has(side) or _grab[side].kind == "dice" else _target[side]
		var down := func(b): return now[side][b] and not _was[side].get(b, false)
		var up := func(b): return not now[side][b] and _was[side].get(b, false)
		if down.call("trigger"):
			_active = side
			_trigger_down(side)
		if up.call("trigger"):
			_trigger_up(side)
		if down.call("grip"):
			_grip_down(side)
		if up.call("grip"):
			_grip_up(side)
	for side in ["right", "left"]:      # A / X with dice in hand: roll them (a gentle toss)
		if now[side].ax_button and not _was[side].get("ax_button", false) and _grab.has(side) and _grab[side].kind == "dice":
			var g: Dictionary = _grab[side]
			_grab.erase(side)
			_hand_hist[side] = []
			_throw(side, g.dice, true)
	if now.right.by_button and not _was.right.get("by_button", false):
		if _grab.has("right") and _grab.right.kind == "dice":
			_drop_dice("right")
		else:
			_back()
	if now.left.by_button and not _was.left.get("by_button", false):
		wrist_on = not wrist_on
	if now.left.ax_button and not _was.left.get("ax_button", false) and not (_grab.has("left") and _grab.left.kind == "dice"):
		panels_on = not panels_on
		_save_prefs()
	_was = now
	_hover(_active)
	_sticks(delta)
	_update_grabs()
	_draw_lasers()


func _draw_lasers() -> void:
	for side in ["left", "right"]:
		var t: Dictionary = _target[side]
		var len := float(t.get("dist", 0.6)) if not t.is_empty() else 0.6
		var l: MeshInstance3D = lasers[side]
		l.scale = Vector3(1, 1, len)
		l.position = Vector3(0, 0, -len * 0.5)
		var dot: MeshInstance3D = dots[side]
		dot.visible = not t.is_empty()
		if dot.visible:
			dot.global_position = t.point
		var on: bool = not t.is_empty() and side == _active
		(l.material_override as StandardMaterial3D).albedo_color = Color(1, 0.85, 0.4, 0.75) if on else Color(0.8, 0.85, 1, 0.35)


# ---------------------------------------------------------------- UI mouse

func _vp_of(t: Dictionary) -> SubViewport:
	return (t.panel as VrPanel).vp


func _send_move(vp: SubViewport, px: Vector2, mask := 0) -> void:
	var last: Vector2 = _mouse.get(vp, px)
	var e := InputEventMouseMotion.new()
	e.position = px
	e.global_position = px
	e.relative = px - last
	e.button_mask = mask
	vp.push_input(e)
	_mouse[vp] = px


func _send_button(vp: SubViewport, px: Vector2, button: int, pressed: bool) -> void:
	var e := InputEventMouseButton.new()
	e.position = px
	e.global_position = px
	e.button_index = button
	e.pressed = pressed
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
	vp.push_input(e)
	_mouse[vp] = px


func _hover(side: String) -> void:
	var t: Dictionary = _target[side]
	var on_vp: SubViewport = _vp_of(t) if t.get("kind", "") in ["ui", "wrist", "kb"] else null
	for vp in _mouse.keys():
		if vp != on_vp and _mouse[vp] != Vector2(-50, -50) and not (_press.has(side) and _press[side].vp == vp):
			_send_move(vp, Vector2(-50, -50))     # the laser left this screen: drop the hover
	if on_vp:
		var px: Vector2 = t.pixel
		if px.distance_to(_mouse.get(on_vp, Vector2(-99, -99))) > 0.5:
			_send_move(on_vp, px, MOUSE_BUTTON_MASK_LEFT if _press.has(side) else 0)
			if _press.has(side):
				_press[side].pixel = px
	if table == null:
		return
	var kind: String = t.get("kind", "")
	var cell: Vector2i = t.get("cell", Vector2i(-1, -1)) if kind in ["map", "token"] else Vector2i(-1, -1)
	if _grab.has(side) and _grab[side].kind == "token":
		cell = table.cell_from_ray((_grab[side].node as Node3D).global_position + Vector3.UP, Vector3.DOWN)
	if cell != _hover_cell:
		_hover_cell = cell
		table.hover_cell = cell
		table._show_hover()
		if _press.has(side) and _press[side].get("map", false) and table.painting and table.state.map.in_bounds(cell):
			table._paint(cell)


func _trigger_down(side: String) -> void:
	var t: Dictionary = _target[side]
	var kind: String = t.get("kind", "")
	if kind in ["ui", "wrist", "kb"]:
		var vp := _vp_of(t)
		_send_move(vp, t.pixel)
		_send_button(vp, t.pixel, MOUSE_BUTTON_LEFT, true)
		_press[side] = {"vp": vp, "pixel": t.pixel}
	elif kind in ["map", "token"] and table:
		table._left_click(t.cell)
		_press[side] = {"map": true, "vp": null}
	elif kind == "die":
		_take_die(side, t.die)     # one after another: each trigger at a die adds it to the handful


func _trigger_up(side: String) -> void:
	if not _press.has(side):
		return
	var p: Dictionary = _press[side]
	_press.erase(side)
	if p.vp:
		_send_button(p.vp, p.pixel, MOUSE_BUTTON_LEFT, false)


func _back() -> void:
	for code in [KEY_ESCAPE]:
		for pressed in [true, false]:
			var e := InputEventKey.new()
			e.keycode = code
			e.physical_keycode = code
			e.pressed = pressed
			ui_vp.push_input(e)
	var a := InputEventAction.new()
	a.action = "ui_cancel"
	a.pressed = true
	ui_vp.push_input(a)
	if table and table.target_mode != "":
		table._cancel_target()


func _sticks(delta: float) -> void:
	_scroll_t -= delta
	for side in ["right", "left"]:
		var v := _stick(side)
		var t: Dictionary = _target[side]
		var kind: String = t.get("kind", "")
		if kind in ["ui", "kb", "wrist"] and side == "right":   # the left stick always walks
			if absf(v.y) > 0.5 and _scroll_t <= 0.0:
				_scroll_t = 0.07
				var vp := _vp_of(t)
				var b := MOUSE_BUTTON_WHEEL_UP if v.y > 0 else MOUSE_BUTTON_WHEEL_DOWN
				_send_button(vp, t.pixel, b, true)
				_send_button(vp, t.pixel, b, false)
			continue
		if side == "left":
			# left stick: walk around the table (the way you look, flattened)
			if v.length() > 0.15:
				var fwd := -head.global_transform.basis.z
				fwd.y = 0
				fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
				var right := fwd.cross(Vector3.UP)
				var step := (right * v.x + fwd * v.y) * WALK_SPEED * delta
				origin.global_position += step
				var p := origin.global_position
				origin.global_position = Vector3(clampf(p.x, -3.2, 3.2), p.y, clampf(p.z, -3.7, 2.7))
			continue
		# right stick: left / right turns you (snap steps or smooth, wrist setting), up / down zooms
		if turn_mode == "smooth":
			if absf(v.x) > 0.2:
				_snap_turn(deg_to_rad(turn_speed) * -v.x * delta)
		elif absf(v.x) > 0.7 and not _stick_flick[side]:
			_stick_flick[side] = true
			_snap_turn(deg_to_rad(30.0) * -signf(v.x))
		elif absf(v.x) < 0.3:
			_stick_flick[side] = false
		if table and absf(v.y) > 0.2:
			map_scale = clampf(map_scale * exp(v.y * delta * 1.4), 0.015, 2.0)


## Turns you around your head (the room and the table stay put).
func _snap_turn(angle: float) -> void:
	var pivot := head.global_position
	var xf := origin.global_transform
	xf.origin -= pivot
	xf = Transform3D(Basis(Vector3.UP, angle), Vector3.ZERO) * xf
	xf.origin += pivot
	origin.global_transform = xf


# ---------------------------------------------------------------- grabbing

func _grip_down(side: String) -> void:
	if _grab.has(side):
		if _grab[side].kind == "dice":
			_grab[side].grip = true      # squeeze to throw the handful when you let go
		return
	var t: Dictionary = _target[side]
	var kind: String = t.get("kind", "")
	var h: Node3D = hands[side]
	if kind == "ui" and (t.panel as VrPanel).grabbable:
		var p: VrPanel = t.panel
		_grab[side] = {"kind": "panel", "panel": p, "rel": h.global_transform.affine_inverse() * p.global_transform}
		return
	if kind == "die":
		_take_die(side, t.die)
		return
	if table:
		var near := _token_near(h.global_position)
		var tok: Dictionary = near if not near.is_empty() else (t.get("token", {}) if kind == "token" else {})
		if not tok.is_empty() and not table.moving and not table.busy and table.modal == null and table.target_mode == "" \
				and table.can_control(tok) and table.token_nodes.has(int(tok.id)):
			table._select(int(tok.id))
			_grab[side] = {"kind": "token", "id": int(tok.id), "node": table.token_nodes[int(tok.id)],
				"near": not near.is_empty(), "lift": 0.02 + 0.3 * map_scale}
			return
		# grip on the map / air: only both hands together do something (zoom + turn the map on
		# the table); you walk with the left stick instead of dragging the map around
		_grab[side] = {"kind": "map", "h0": h.global_position, "c0": map_center}
		var other := "left" if side == "right" else "right"
		if _grab.has(other) and _grab[other].kind == "map":
			_start_two()


func _start_two() -> void:
	var l: Vector3 = (hands.left as Node3D).global_position
	var r: Vector3 = (hands.right as Node3D).global_position
	_two = {"l": l, "r": r, "center": map_center, "yaw": map_yaw, "scale": map_scale}


func _token_near(p: Vector3) -> Dictionary:
	if table == null:
		return {}
	var best := {}
	var bd := maxf(0.05, map_scale * 0.5)
	for id in table.token_nodes:
		var n: Node3D = table.token_nodes[id]
		var d := n.global_position.distance_to(p)
		if d < bd:
			bd = d
			best = table.state.token(int(id))
	return best


func _grip_up(side: String) -> void:
	if not _grab.has(side):
		return
	var g: Dictionary = _grab[side]
	_grab.erase(side)
	match g.kind:
		"panel":
			var p: VrPanel = g.panel
			var lay: Dictionary = _prefs.get(layout, {}) if typeof(_prefs.get(layout)) == TYPE_DICTIONARY else {}
			lay[p.key] = _xform_arr(p.global_transform)
			_prefs[layout] = lay
			_save_prefs()
		"dice":
			# a swing throws the handful; letting go gently keeps the dice in your hand, so you can
			# grab one after another until you have the roll you want
			if _hand_velocity(side).length() > THROW_SPEED:
				_throw(side, g.dice)
			else:
				g.grip = false
				_grab[side] = g
		"token":
			var n: Node3D = g.node
			var drop: Vector2i = table.cell_from_ray(n.global_position + Vector3.UP * 0.5, Vector3.DOWN)
			var tok: Dictionary = table.state.token(int(g.id))
			n.position = table._token_pos(tok)
			if table.state.map.in_bounds(drop) and drop != TableState.cell_of(tok):
				table._left_click(drop)
		"map":
			_two = {}


func _hand_velocity(side: String) -> Vector3:
	var hist: Array = _hand_hist[side]
	if hist.size() < 2:
		return Vector3.ZERO
	var dt := 0.0
	for i in range(1, hist.size()):
		dt += float(hist[i][1])
	return ((hist[-1][0] as Vector3) - (hist[0][0] as Vector3)) / maxf(dt, 0.001)


## Picks a die up into a hand's handful (up to 10). The tray refills its slot straight away, so
## you can take another of the same size.
func _take_die(side: String, die: RigidBody3D) -> void:
	if _grab.has(side) and _grab[side].kind != "dice":
		return
	var g: Dictionary = _grab.get(side, {"kind": "dice", "dice": [], "grip": false})
	if (g.dice as Array).size() >= 10:
		return
	die.freeze = true
	die.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	die.sleeping = false
	if die.has_meta("tray"):
		die.remove_meta("tray")
		for s in _tray_slots.keys():
			if _tray_slots[s] == die:
				_tray_slots.erase(s)
		_fill_tray.call_deferred()
	(g.dice as Array).append(die)
	if _btn(side, "grip"):
		g.grip = true
	_grab[side] = g


func _held_dice() -> Array:
	var out: Array = []
	for side in _grab:
		if _grab[side].kind == "dice":
			out.append_array(_grab[side].dice)
	return out


## B with dice in hand: put them back down (no roll).
func _drop_dice(side: String) -> void:
	var g: Dictionary = _grab.get(side, {})
	if g.get("kind", "") != "dice":
		return
	_grab.erase(side)
	for d in g.dice:
		(d as RigidBody3D).queue_free()
	_fill_tray.call_deferred()


## Throws the handful as one roll ("2d6+1d20"): the rules roll it, each die lands on its own
## value (online players: the host rolls, so their dice stay blank and the log has the result).
func _throw(side: String, dice: Array, toss := false) -> void:
	var v := _hand_velocity(side)
	if toss:      # rolled with a button: a little forward toss onto the table
		var f := -(hands[side] as Node3D).global_transform.basis.z
		f.y = 0
		v = f.normalized() * 1.2 + Vector3.UP * 0.6
	if v.length() > 6.0:
		v = v.normalized() * 6.0
	var counts := {}
	for d in dice:
		var die := d as RigidBody3D
		die.freeze = false
		die.linear_velocity = v + Vector3(randf_range(-1, 1), randf_range(0, 0.5), randf_range(-1, 1)) * 0.25
		die.angular_velocity = Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 20.0
		var sides := int(die.get_meta("sides"))
		counts[sides] = int(counts.get(sides, 0)) + 1
	var keys := counts.keys()
	keys.sort()
	keys.reverse()
	var expr := "+".join(keys.map(func(k): return "%dd%d" % [int(counts[k]), int(k)]))
	if table.is_client():
		# the host rolls: the dice tumble blank until its results arrive, then take those values
		for d in dice:
			d.set_meta("blank", true)
			table.dice3d.set_value(d, 0)
			table.dice3d._draw_labels(d)
		table.dice3d.claims.append_array(dice)
		table._roll_expr(expr)
	else:
		table.dice3d.claims = dice.duplicate()
		table._roll_expr(expr)
		for d in table.dice3d.claims:      # nothing rolled them (shouldn't happen): let them land
			table.dice3d.set_value(d, 0)
		table.dice3d.claims = []
	_fill_tray.call_deferred()


func _update_grabs() -> void:
	for side in _grab:
		var g: Dictionary = _grab[side]
		var h: Node3D = hands[side]
		match g.kind:
			"panel":
				(g.panel as VrPanel).global_transform = h.global_transform * (g.rel as Transform3D)
			"dice":
				# the handful sits in a little cluster in front of the controller
				var arr: Array = g.dice
				for i in arr.size():
					var off := Vector3(((i % 3) - 1) * DIE * 1.1, floorf(i / 3.0) * DIE * 1.1, 0)
					(arr[i] as RigidBody3D).global_position = h.global_transform * (Vector3(0, 0, -0.045) + off)
			"token":
				var n: Node3D = g.node
				if g.near:
					n.global_position = h.global_position + Vector3.DOWN * 0.01
				else:
					var r := _ray(side)
					var c: Vector2i = table.cell_from_ray(r[0], r[1])
					if table.state.map.in_bounds(c):
						var inv: Transform3D = table.map_root.global_transform.affine_inverse()
						var lo: Vector3 = inv * (r[0] as Vector3)
						var ld: Vector3 = inv.basis * (r[1] as Vector3)
						var pt: Vector3 = table.map_root.global_transform * (lo + ld * (-lo.y / ld.y))
						n.global_position = pt + Vector3.UP * float(g.lift)
	var lg: bool = _grab.has("left") and _grab.left.kind == "map"
	var rg: bool = _grab.has("right") and _grab.right.kind == "map"
	if lg and rg and not _two.is_empty():
		var l: Vector3 = (hands.left as Node3D).global_position
		var r: Vector3 = (hands.right as Node3D).global_position
		var v0: Vector3 = _two.r - _two.l
		var v1 := r - l
		var ratio := clampf(Vector2(v1.x, v1.z).length() / maxf(Vector2(v0.x, v0.z).length(), 0.01), 0.05, 20.0)
		map_scale = clampf(float(_two.scale) * ratio, 0.015, 2.0)
		ratio = map_scale / float(_two.scale)
		var dyaw := atan2(-v1.z, v1.x) - atan2(-v0.z, v0.x)
		map_yaw = float(_two.yaw) + dyaw
		var m0: Vector3 = (_two.l + _two.r) * 0.5
		var m1 := (l + r) * 0.5
		map_center = m1 + Basis(Vector3.UP, dyaw) * ((_two.center as Vector3) - m0) * ratio
	elif lg or rg:
		_two = {}


# ---------------------------------------------------------------- wrist + keyboard

func _place_wrist() -> void:
	var h: Node3D = hands.left
	wrist.visible = wrist_on
	# above the left controller, tilted up toward you
	wrist.global_transform = h.global_transform * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(-50)), Vector3(0, 0.07, 0.06))


func _update_keyboard() -> void:
	var f := ui_vp.gui_get_focus_owner()
	var typing := f != null and f.is_visible_in_tree() and ((f is LineEdit and (f as LineEdit).editable) or f is TextEdit)
	if typing and not keyboard.visible:
		var e := _eye()
		var fwd := -head.global_transform.basis.z
		fwd.y = 0
		fwd = fwd.normalized() if fwd.length() > 0.1 else Vector3.FORWARD
		keyboard.global_transform = _facing(e + fwd * 0.5 + Vector3(0, -0.38, 0), e)
	keyboard.visible = typing


func _kb_key(code: int, uni: int) -> void:
	for pressed in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = uni if pressed else 0
		e.pressed = pressed
		ui_vp.push_input(e)
