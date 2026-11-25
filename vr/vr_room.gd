class_name VrRoom
extends Node3D
## The Quest room: a small tavern room with the game table in front of you (you sit at the near
## edge, facing -Z). Passthrough hides it all and shows your real room instead.

const TABLE_TOP := Vector3(0, 0.74, -0.62)     # centre of the table top
const TABLE_SIZE := Vector2(1.6, 1.0)

var env: Environment
var table: Node3D
var walls: Node3D
var _lights: Array = []


func _ready() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("120d0a")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("b8a48c")
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-60, -30, 0)
	key.light_energy = 0.7
	key.light_color = Color("ffe6c4")
	add_child(key)
	var lamp := OmniLight3D.new()
	lamp.position = Vector3(0, 1.9, -0.6)
	lamp.light_color = Color("ffc98a")
	lamp.light_energy = 1.6
	lamp.omni_range = 5.0
	add_child(lamp)
	_lights = [key, lamp]

	walls = Node3D.new()
	add_child(walls)
	var wood := _mat(Color("4a3324"), 0.85)
	var stone := _mat(Color("5d5650"), 0.95)
	var beam := _mat(Color("2e2018"), 0.8)
	_box(walls, Vector3(0, -0.01, -0.5), Vector3(7, 0.02, 7), wood)              # floor
	_box(walls, Vector3(0, 2.8, -0.5), Vector3(7, 0.05, 7), beam)                # ceiling
	_box(walls, Vector3(0, 1.4, -4.0), Vector3(7, 2.8, 0.1), stone)              # far wall
	_box(walls, Vector3(0, 1.4, 3.0), Vector3(7, 2.8, 0.1), stone)               # behind you
	_box(walls, Vector3(-3.5, 1.4, -0.5), Vector3(0.1, 2.8, 7), stone)
	_box(walls, Vector3(3.5, 1.4, -0.5), Vector3(0.1, 2.8, 7), stone)
	for x in [-2.0, 0.0, 2.0]:
		_box(walls, Vector3(x, 2.7, -0.5), Vector3(0.18, 0.16, 7), beam)
	var rug := _mat(Color("6b2a24"), 1.0)
	_box(walls, Vector3(0, 0.002, -0.62), Vector3(2.6, 0.004, 2.0), rug)
	# a hearth glow on the far wall
	var fire := OmniLight3D.new()
	fire.position = Vector3(-1.6, 0.5, -3.6)
	fire.light_color = Color("ff8a3d")
	fire.light_energy = 1.2
	fire.omni_range = 3.5
	walls.add_child(fire)
	_box(walls, Vector3(-1.6, 0.45, -3.9), Vector3(1.0, 0.9, 0.2), _mat(Color("1c1410"), 1.0))

	table = Node3D.new()
	add_child(table)
	var top_y := TABLE_TOP.y
	# the wood top ends 6 mm under the felt's surface: two faces at the same height flicker (z-fighting)
	_box(table, Vector3(TABLE_TOP.x, top_y - 0.031, TABLE_TOP.z), Vector3(TABLE_SIZE.x + 0.12, 0.05, TABLE_SIZE.y + 0.12), wood)
	_box(table, Vector3(TABLE_TOP.x, top_y - 0.004, TABLE_TOP.z), Vector3(TABLE_SIZE.x, 0.008, TABLE_SIZE.y), _mat(Color("234a32"), 1.0))
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			_box(table, Vector3(TABLE_TOP.x + sx * (TABLE_SIZE.x * 0.5 - 0.02), (top_y - 0.05) * 0.5,
				TABLE_TOP.z + sz * (TABLE_SIZE.y * 0.5 - 0.02)), Vector3(0.07, top_y - 0.05, 0.07), beam)


func _mat(c: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = rough
	return m


func _box(parent: Node3D, pos: Vector3, size: Vector3, m: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


## Passthrough: hide the room and the virtual table, clear the background to transparent.
func set_passthrough(on: bool) -> void:
	walls.visible = not on
	table.visible = not on
	env.background_color = Color(0, 0, 0, 0) if on else Color("120d0a")


## Hides the table while the map is bigger than it (diving in).
func show_table(on: bool, passthrough: bool) -> void:
	table.visible = on and not passthrough
