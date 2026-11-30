class_name MapGen
extends RefCounted
## Random maps for the map editor: a kind (forest, dungeon, village, ship deck...), a size, a density
## (0 = sparse, 1 = crowded) and a seed (the same seed builds the same map). Builds a BattleMap with
## terrain, ground textures, wall looks and props; each prop gets its catalog rule (cover etc.).
## Open ground mostly connects; a few closed corners are allowed.
##
## Ground ids (table.GROUNDS, 1-based): 1 grass 2 dirt 3 moss 4 sand 5 snow 6 gravel 7 rocks
## 8 cobbles 9 asphalt 10 concrete 11 tiles 12 wood 13 marble 14 flagstones 15 lava.
## Wall looks: 1 brick 2 old brick 3 stone blocks 4 cliff 5 planks 6 plaster.

const KINDS := {
	"forest": "Forest", "desert": "Desert", "swamp": "Swamp", "beach": "Beach", "pass": "Mountain pass",
	"dungeon": "Dungeon", "cave": "Cave", "village": "Village", "ship": "Ship deck",
	"hell": "Hell", "heaven": "Heaven", "lab": "Toxic lab", "station": "Space station"}

enum G { NONE, GRASS, DIRT, MOSS, SAND, SNOW, GRAVEL, ROCKS, COBBLES, ASPHALT, CONCRETE, TILES, WOOD, MARBLE, FLAGSTONES, LAVA }

var rng := RandomNumberGenerator.new()
var m: BattleMap
var rules := {}          # prop id -> its catalog rule
var density := 0.5
var noise := FastNoiseLite.new()


## Builds a map. `catalog` is table.prop_catalog() (ids not in it are skipped).
static func build(kind: String, w: int, h: int, dens: float, seed_value: int, catalog: Array) -> BattleMap:
	var g := MapGen.new()
	g.rng.seed = seed_value
	g.noise.seed = seed_value
	g.noise.frequency = 0.08
	g.density = clampf(dens, 0.0, 1.0)
	for p in catalog:
		g.rules[str(p.id)] = str(p.get("rule", "none"))
	g.m = BattleMap.new(w, h)
	g.m.name = "%s (seed %d)" % [KINDS.get(kind, kind), seed_value]
	match kind:
		"forest": g._forest()
		"desert": g._desert()
		"swamp": g._swamp()
		"beach": g._beach()
		"pass": g._pass()
		"dungeon": g._rooms(G.FLAGSTONES, G.FLAGSTONES, 3, "dungeon")
		"cave": g._cave()
		"village": g._village()
		"ship": g._ship()
		"hell": g._hell()
		"heaven": g._heaven()
		"lab": g._rooms(G.TILES, G.CONCRETE, 6, "lab")
		"station": g._rooms(G.CONCRETE, G.TILES, 6, "station")
		_: g._forest()
	return g.m


# ---------------------------------------------------------------- helpers

func _n(c: Vector2i, f := 1.0) -> float:
	return noise.get_noise_2d(c.x * f, c.y * f)


func _cells() -> Array:
	var out := []
	for y in m.height:
		for x in m.width:
			out.append(Vector2i(x, y))
	return out


func _ground_all(g: int) -> void:
	for c in _cells():
		m.set_ground(c, g)


## Patches of another ground where the noise is above `t`.
func _patches(g: int, t: float, f := 1.0, offset := 0.0) -> void:
	for c in _cells():
		if noise.get_noise_2d(c.x * f + offset, c.y * f - offset) > t:
			m.set_ground(c, g)


func _open(c: Vector2i) -> bool:
	return m.in_bounds(c) and m.terrain(c) in [BattleMap.T.FLOOR, BattleMap.T.DIFFICULT] and m.prop_at(c).is_empty()


## Places a prop (random turn) with its catalog rule. False if it didn't fit or isn't known.
func put(id: String, c: Vector2i, size := 1, tint := "", on_water := false) -> bool:
	if not rules.has(id):
		return false
	var probe := {"x": c.x, "y": c.y, "size": size}
	for pc in BattleMap.prop_cells(probe):
		if not m.in_bounds(pc) or not m.prop_at(pc).is_empty():
			return false
		var t := m.terrain(pc)
		if not (t in [BattleMap.T.FLOOR, BattleMap.T.DIFFICULT] or (on_water and t == BattleMap.T.WATER)):
			return false
	return m.add_prop(id, c, size, str(rules[id]), rng.randf() * TAU, tint)


## How many props for `per_100` per 100 squares at this density.
func _count(per_100: float) -> int:
	return int(round(m.width * m.height / 100.0 * per_100 * (0.25 + 1.5 * density)))


## Scatters props: `pool` = [[id, weight, size, tint?], ...]; `ok` filters the squares.
func scatter(pool: Array, n: int, ok := Callable(), tries_each := 12) -> int:
	var total := 0.0
	for e in pool:
		total += float(e[1])
	var placed := 0
	for i in n:
		var r := rng.randf() * total
		var pick: Array = pool[0]
		for e in pool:
			r -= float(e[1])
			if r <= 0.0:
				pick = e
				break
		for k in tries_each:
			var c := Vector2i(rng.randi_range(0, m.width - 1), rng.randi_range(0, m.height - 1))
			if ok.is_valid() and not ok.call(c):
				continue
			if put(str(pick[0]), c, int(pick[2]) if pick.size() > 2 else 1, str(pick[3]) if pick.size() > 3 else ""):
				placed += 1
				break
	return placed


## A wandering line from one side to the other (river or road): returns its centre squares.
func _wander(horizontal: bool) -> Array:
	var out := []
	var along := m.width if horizontal else m.height
	var across := m.height if horizontal else m.width
	var pos := rng.randi_range(across / 4, across * 3 / 4)
	var drift := 0
	for i in along:
		if rng.randf() < 0.35:
			drift = clampi(drift + rng.randi_range(-1, 1), -1, 1)
		pos = clampi(pos + (drift if rng.randf() < 0.5 else 0), 2, across - 3)
		out.append(Vector2i(i, pos) if horizontal else Vector2i(pos, i))
	return out


func _river(width: int) -> Array:
	var line := _wander(rng.randf() < 0.5)
	var cells := []
	for c in line:
		for dy in range(-width / 2, width - width / 2):
			for dx in range(-width / 2, width - width / 2):
				var cc: Vector2i = c + Vector2i(dx, dy)
				if m.in_bounds(cc):
					m.set_terrain(cc, BattleMap.T.WATER)
					m.set_ground(cc, G.SAND)
					cells.append(cc)
	return cells


func _road(g: int, width := 2, horizontal := true) -> Array:
	var line := _wander(horizontal)
	var cells := []
	for c in line:
		for k in width:
			var cc: Vector2i = c + (Vector2i(0, k) if horizontal else Vector2i(k, 0))
			if m.in_bounds(cc):
				if m.terrain(cc) == BattleMap.T.WATER:
					m.set_terrain(cc, BattleMap.T.FLOOR)      # a ford / bridge
					m.set_ground(cc, G.WOOD)
				else:
					m.set_ground(cc, g)
				cells.append(cc)
	return cells


func _near(c: Vector2i, cells: Dictionary, r: int) -> bool:
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			if cells.has(c + Vector2i(dx, dy)):
				return true
	return false


func _set_of(a: Array) -> Dictionary:
	var d := {}
	for c in a:
		d[c] = true
	return d


## Walls on the border squares (with a look).
func _border(look: int) -> void:
	for c in _cells():
		if c.x == 0 or c.y == 0 or c.x == m.width - 1 or c.y == m.height - 1:
			m.set_terrain(c, BattleMap.T.WALL)
			m.set_wall(c, look)


## Fills enclosed open pockets smaller than `min_size` squares with wall (keeps big areas).
func _fill_pockets(min_size: int, look: int) -> void:
	var seen := {}
	for c in _cells():
		if seen.has(c) or m.terrain(c) in BattleMap.BLOCKING:
			continue
		var region := []
		var stack := [c]
		seen[c] = true
		while not stack.is_empty():
			var cur: Vector2i = stack.pop_back()
			region.append(cur)
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nx: Vector2i = cur + d
				if m.in_bounds(nx) and not seen.has(nx) and not (m.terrain(nx) in BattleMap.BLOCKING):
					seen[nx] = true
					stack.append(nx)
		if region.size() < min_size:
			for rc in region:
				m.set_terrain(rc, BattleMap.T.WALL)
				m.set_wall(rc, look)


# ---------------------------------------------------------------- outdoors

func _forest() -> void:
	_ground_all(G.GRASS)
	_patches(G.MOSS, 0.25)
	_patches(G.DIRT, 0.4, 1.7, 50.0)
	var water := {}
	if rng.randf() < 0.55:
		water = _set_of(_river(rng.randi_range(2, 3)))
	var road := _set_of(_road(G.DIRT, 2, rng.randf() < 0.5)) if rng.randf() < 0.7 else {}
	var mid := Vector2i(m.width / 2, m.height / 2) + Vector2i(rng.randi_range(-3, 3), rng.randi_range(-3, 3))
	var clear_r := mini(m.width, m.height) / 6
	var away := func(c: Vector2i) -> bool: return not _near(c, road, 1) and not _near(c, water, 0) and (c - mid).length() > clear_r
	scatter([["nature/tree_oak", 3, 2], ["nature/tree_default", 3, 1], ["nature/tree_pineTallA", 2, 2], ["nature/tree_fat", 2, 1],
		["nature/tree_detailed_fall", 1, 1], ["poly/pine_trees", 1, 2], ["poly/willow", 1, 2], ["survival/tree-autumn-tall", 1, 1]], _count(7), away)
	scatter([["nature/plant_bushLarge", 3], ["nature/plant_bushDetailed", 3], ["poly/berry_bush", 1], ["poly/flower_bush", 1],
		["nature/rock_largeA", 1], ["nature/log", 1], ["nature/stump_round", 1], ["poly/logs", 1]], _count(4), away)
	scatter([["nature/flower_redA", 2], ["nature/flower_yellowB", 2], ["nature/mushroom_redGroup", 1], ["nature/grass_large", 3], ["poly/flowers", 1]],
		_count(3), func(c): return not _near(c, road, 0) and not water.has(c))
	if rng.randf() < 0.5:
		put("nature/campfire_stones", mid)
		put("nature/tent_detailedClosed", mid + Vector2i(2, -1), 2)
		put("nature/log_stack", mid + Vector2i(-2, 1))
	if rng.randf() < 0.4:
		scatter([["poly/deer", 1], ["poly/stag", 1], ["poly/wolf", 1]], 2, away)


func _desert() -> void:
	_ground_all(G.SAND)
	_patches(G.ROCKS, 0.35)
	_patches(G.GRAVEL, 0.45, 1.6, 30.0)
	# an oasis
	var o := Vector2i(rng.randi_range(m.width / 4, m.width * 3 / 4), rng.randi_range(m.height / 4, m.height * 3 / 4))
	var r := rng.randi_range(2, 3)
	var pool := {}
	for c in _cells():
		if (c - o).length() <= r + _n(c, 3.0):
			m.set_terrain(c, BattleMap.T.WATER)
			pool[c] = true
		elif (c - o).length() <= r + 2.5:
			m.set_ground(c, G.GRASS)
	for i in 6:
		var a := rng.randf() * TAU
		put("poly/palm_q" if i % 2 == 0 else "nature/tree_palmTall", o + Vector2i(roundi(cos(a) * (r + 2)), roundi(sin(a) * (r + 2))))
	var away := func(c: Vector2i) -> bool: return (c - o).length() > r + 3
	if rng.randf() < 0.5:
		put("poly/pyramid" if rng.randf() < 0.6 else "poly/step_pyramid", Vector2i(rng.randi_range(4, m.width - 5), rng.randi_range(4, m.height - 5)), mini(5, mini(m.width, m.height) / 5))
	scatter([["poly/cactus_q", 3], ["nature/cactus_tall", 3], ["poly/prickly_pear", 2], ["poly/desert_rock", 2, 2], ["poly/desert_boulder", 1],
		["nature/rock_tallB", 1], ["poly/sandstone_pillar", 1], ["poly/tumbleweed", 2], ["poly/desert_skull", 1], ["poly/fish_bone", 1]], _count(4), away)
	if rng.randf() < 0.5:
		var camp := Vector2i(rng.randi_range(3, m.width - 4), rng.randi_range(3, m.height - 4))
		put("poly/tent_q", camp, 2)
		put("poly/camel", camp + Vector2i(3, 1))
		put("poly/canopy", camp + Vector2i(-2, 2))


func _swamp() -> void:
	_ground_all(G.MOSS)
	_patches(G.DIRT, 0.2, 1.3, 20.0)
	var water := {}
	for c in _cells():
		var v: float = _n(c, 1.4)
		if v > 0.28:
			m.set_terrain(c, BattleMap.T.WATER)
			water[c] = true
		elif v > 0.15:
			m.set_terrain(c, BattleMap.T.DIFFICULT)       # mud
			m.set_ground(c, G.DIRT)
	var dry := func(c: Vector2i) -> bool: return not water.has(c)
	scatter([["poly/willow", 2, 2], ["poly/weeping_willow", 2, 2], ["poly/dead_tree", 2], ["poly/dead_trees", 1, 2], ["nature/tree_oak_dark", 2, 2]], _count(3), dry)
	scatter([["poly/cattail", 4], ["nature/mushroom_tanTall", 1], ["nature/mushroom_redGroup", 1], ["poly/frog", 1], ["nature/log", 1], ["nature/stump_round", 1]], _count(4), dry)
	# lilies on the water
	for i in _count(3):
		var c := Vector2i(rng.randi_range(0, m.width - 1), rng.randi_range(0, m.height - 1))
		if water.has(c):
			put(["poly/lilypad_q", "poly/water_lilies", "nature/lily_large", "poly/lotus"][rng.randi() % 4], c, 1, "", true)


func _beach() -> void:
	var sea_left := rng.randf() < 0.5
	var shore := m.width * rng.randf_range(0.3, 0.45)
	var water := {}
	for c in _cells():
		var x: float = float(c.x if sea_left else m.width - 1 - c.x)
		var edge: float = shore + _n(Vector2i(0, c.y), 2.0) * 4.0
		if x < edge:
			m.set_terrain(c, BattleMap.T.WATER)
			m.set_ground(c, G.SAND)
			water[c] = true
		elif x < edge + 5:
			m.set_ground(c, G.SAND)
		else:
			m.set_ground(c, G.GRASS)
	# a pier out into the water
	var py := rng.randi_range(3, m.height - 4)
	for i in range(int(shore) + 2):
		var x := int(shore) + 1 - i
		var c := Vector2i(x if sea_left else m.width - 1 - x, py)
		if m.in_bounds(c) and water.has(c):
			m.set_terrain(c, BattleMap.T.FLOOR)
			m.set_ground(c, G.WOOD)
			water.erase(c)
	var land := func(c: Vector2i) -> bool: return not water.has(c)
	scatter([["pirate/palm-detailed-bend", 3], ["nature/tree_palmTall", 2], ["poly/palm_trees", 1, 2], ["pirate/rocks-sand-a", 2, 2],
		["poly/crab", 1], ["poly/seashell", 2], ["poly/floating_tree", 1], ["pirate/barrel", 1], ["pirate/bottle-large", 1], ["poly/turtle", 1]], _count(4), land)
	for i in 3:
		var c := Vector2i(rng.randi_range(0, m.width - 1), rng.randi_range(0, m.height - 1))
		if water.has(c) and rng.randf() < 0.6:
			put(["poly/rowboat", "pirate/boat-row-large", "poly/coral"][i], c, 2 if i < 2 else 1, "", true)


func _pass() -> void:
	_ground_all(G.GRAVEL)
	_patches(G.SNOW, 0.3)
	var horizontal := m.width >= m.height
	var path := _set_of(_road(G.DIRT, 3, horizontal))
	for c in _cells():
		if _near(c, path, 2):
			continue
		var across: float = float(c.y if horizontal else c.x)
		var size := float(m.height if horizontal else m.width)
		var dist: float = minf(across, size - 1 - across) / size     # 0 at the edge
		if dist + _n(c, 1.5) * 0.18 < 0.22:
			m.set_terrain(c, BattleMap.T.WALL)
			m.set_wall(c, 4)
	_fill_pockets(8, 4)
	scatter([["nature/rock_largeA", 3], ["castle/rocks-large", 2, 2], ["nature/stone_largeB", 2], ["nature/tree_pineTallA", 2], ["nature/tree_pineRoundC", 2],
		["poly/snow_birch", 1], ["nature/rock_smallA", 2], ["poly/rock_q", 1]], _count(4), func(c): return not path.has(c))


# ---------------------------------------------------------------- rooms (dungeon, lab, space station)

func _rooms(room_g: int, corr_g: int, look: int, flavour: String) -> void:
	for c in _cells():
		m.set_terrain(c, BattleMap.T.WALL)
		m.set_wall(c, look)
		m.set_ground(c, corr_g)
	var rooms: Array[Rect2i] = []
	var want := clampi(m.width * m.height / 110, 3, 18)
	for attempt in want * 12:
		if rooms.size() >= want:
			break
		var rw := rng.randi_range(4, mini(11, m.width / 3))
		var rh := rng.randi_range(4, mini(9, m.height / 3))
		var r := Rect2i(rng.randi_range(1, m.width - rw - 1), rng.randi_range(1, m.height - rh - 1), rw, rh)
		var clash := false
		for o in rooms:
			if r.grow(1).intersects(o):
				clash = true
				break
		if not clash:
			rooms.append(r)
	var in_room := {}
	for r in rooms:
		for c in _rect(r):
			m.set_terrain(c, BattleMap.T.FLOOR)
			m.set_ground(c, room_g)
			in_room[c] = true
	rooms.sort_custom(func(a, b): return a.get_center().x < b.get_center().x)
	var corridor := {}
	for i in range(1, rooms.size()):
		_carve(rooms[i - 1].get_center(), rooms[i].get_center(), corridor, in_room)
	if rooms.size() > 3:      # a loop or two
		for k in 2:
			_carve(rooms[rng.randi_range(0, rooms.size() - 1)].get_center(), rooms[rng.randi_range(0, rooms.size() - 1)].get_center(), corridor, in_room)
	# doors where a corridor meets a room
	for c in corridor:
		var next_room := false
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if in_room.has(c + d):
				next_room = true
		var wl := func(a: Vector2i) -> bool: return m.in_bounds(a) and m.terrain(a) == BattleMap.T.WALL
		var walled: bool = (wl.call(c + Vector2i(1, 0)) and wl.call(c + Vector2i(-1, 0))) or (wl.call(c + Vector2i(0, 1)) and wl.call(c + Vector2i(0, -1)))
		if next_room and walled and rng.randf() < 0.55:
			m.set_terrain(c, BattleMap.T.DOOR if rng.randf() < 0.7 else BattleMap.T.DOOR_OPEN)
	var inside := func(c: Vector2i) -> bool: return in_room.has(c)
	match flavour:
		"dungeon":
			for r in rooms:
				if r.size.x >= 7 and r.size.y >= 6 and rng.randf() < 0.5:
					for cc in [r.position + Vector2i(1, 1), r.position + Vector2i(r.size.x - 2, 1), r.position + Vector2i(1, r.size.y - 2), r.end - Vector2i(2, 2)]:
						put("dungeon/column" if rng.randf() < 0.6 else "retro/column-damaged", cc)
			if not rooms.is_empty():
				var big: Rect2i = rooms[0]
				for r in rooms:
					if r.get_area() > big.get_area():
						big = r
				put("poly/throne_b", big.get_center())
				put("dungeon/banner", big.get_center() + Vector2i(-2, 0))
				put("dungeon/banner", big.get_center() + Vector2i(2, 0))
			scatter([["dungeon/barrel", 3], ["retro/detail-crate", 3], ["dungeon/chest", 1], ["poly/chest_closed", 1], ["dungeon/pot", 2], ["dungeon/table", 1],
				["dungeon/chair", 1], ["grave/fire-basket", 1], ["poly/wood_torch", 2], ["poly/bone_pile", 1], ["poly/cobweb", 1], ["dungeon/trap", 1],
				["dungeon/rocks", 1], ["poly/bookcase", 1], ["poly/sword_stand", 1], ["grave/candle-multiple", 1]], _count(4), inside)
		"lab":
			for r in rooms:
				if rng.randf() < 0.4:      # a slime spill
					var sc := r.get_center()
					for c in _rect(Rect2i(sc - Vector2i(1, 1), Vector2i(3, 2))):
						if in_room.has(c):
							m.set_terrain(c, BattleMap.T.DIFFICULT)
							m.set_ground(c, G.MOSS)
			scatter([["poly/toxic_barrel", 3, 1, "toxic"], ["poly/explode_barrel", 2], ["poly/explode_spill", 1], ["poly/gas_tank", 1], ["poly/pipes", 1],
				["poly/lab_equipment", 2], ["poly/lab_desk", 2], ["poly/hazard", 1], ["poly/mineral", 1, 1, "toxic"], ["poly/green_blob", 1], ["poly/manhole", 1],
				["poly/chemistry", 1], ["poly/cauldron", 1, 1, "toxic"]], _count(4), inside)
		"station":
			scatter([["poly/scifi_crate", 3], ["poly/pickup_crate", 2], ["space/machine_generator", 1], ["space/desk_computer", 2], ["space/barrels", 1],
				["poly/robot", 1], ["poly/arc_reactor", 1], ["poly/container", 1, 2], ["poly/turret_b", 1], ["poly/alien_plant", 1], ["space/machine_wireless", 1],
				["poly/mech", 1], ["space/supports_high", 1]], _count(4), inside)


func _rect(r: Rect2i) -> Array:
	var out := []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			out.append(Vector2i(x, y))
	return out


## An L-shaped corridor between two points (1 wide, sometimes 2).
func _carve(a: Vector2i, b: Vector2i, corridor: Dictionary, in_room: Dictionary) -> void:
	var wide := rng.randf() < 0.25
	var corner := Vector2i(b.x, a.y) if rng.randf() < 0.5 else Vector2i(a.x, b.y)
	for seg in [[a, corner], [corner, b]]:
		var p: Vector2i = seg[0]
		var q: Vector2i = seg[1]
		var step := Vector2i(signi(q.x - p.x), signi(q.y - p.y))
		var c := p
		while true:
			for extra in ([Vector2i.ZERO, Vector2i(step.y, step.x)] if wide else [Vector2i.ZERO]):
				var cc: Vector2i = c + extra
				if m.in_bounds(cc) and cc.x > 0 and cc.y > 0 and cc.x < m.width - 1 and cc.y < m.height - 1 and not in_room.has(cc):
					m.set_terrain(cc, BattleMap.T.FLOOR)
					corridor[cc] = true
			if c == q:
				break
			c += step


# ---------------------------------------------------------------- cave

func _cave() -> void:
	var wall := {}
	for c in _cells():
		var edge: bool = c.x == 0 or c.y == 0 or c.x == m.width - 1 or c.y == m.height - 1
		wall[c] = edge or rng.randf() < 0.44
	for it in 5:
		var nxt := {}
		for c in _cells():
			var n := 0
			for dy in [-1, 0, 1]:
				for dx in [-1, 0, 1]:
					if dx == 0 and dy == 0:
						continue
					var o: Vector2i = c + Vector2i(dx, dy)
					if not m.in_bounds(o) or wall[o]:
						n += 1
			nxt[c] = n >= 5 or (it < 2 and n <= 1)
		wall = nxt
	_ground_all(G.ROCKS)
	_patches(G.GRAVEL, 0.2)
	for c in _cells():
		if wall[c]:
			m.set_terrain(c, BattleMap.T.WALL)
			m.set_wall(c, 4)
		elif _n(c, 2.0) > 0.45:
			m.set_terrain(c, BattleMap.T.WATER)
	_fill_pockets(10, 4)
	scatter([["space/rock_crystalsLargeA", 1], ["space/rock_crystals", 2], ["nature/mushroom_tanTall", 2], ["nature/mushroom_redGroup", 1],
		["nature/rock_tallB", 2], ["nature/rock_smallA", 2], ["poly/bone_pile", 1], ["poly/skeleton", 1], ["poly/mushroom_king", 1], ["poly/spider", 1]], _count(4))


# ---------------------------------------------------------------- village

func _village() -> void:
	_ground_all(G.GRASS)
	_patches(G.DIRT, 0.35)
	var roads := {}
	for c in _road(G.COBBLES, 2, true):
		roads[c] = true
	if m.height > 16:
		for c in _road(G.COBBLES, 2, false):
			roads[c] = true
	# market square in the middle
	var mid := Vector2i(m.width / 2, m.height / 2)
	var sq := Rect2i(mid - Vector2i(4, 3), Vector2i(9, 7)).intersection(Rect2i(1, 1, m.width - 2, m.height - 2))
	for c in _rect(sq):
		m.set_ground(c, G.COBBLES)
		roads[c] = true
	put("poly/well", mid)
	put("town/stall-red", mid + Vector2i(-3, -2), 2)
	put("town/stall-green", mid + Vector2i(3, -2), 2)
	put("poly/market_stand", mid + Vector2i(-3, 2), 2)
	put("town/cart", mid + Vector2i(3, 2), 2)
	# houses beside the roads
	var houses := 0
	var want := clampi(m.width * m.height / 90, 3, 16)
	for attempt in want * 20:
		if houses >= want:
			break
		var hw := rng.randi_range(4, 7)
		var hh := rng.randi_range(4, 6)
		var r := Rect2i(rng.randi_range(1, m.width - hw - 1), rng.randi_range(1, m.height - hh - 1), hw, hh)
		var bad := false
		for c in _rect(r.grow(1)):
			if not m.in_bounds(c) or roads.has(c) or m.terrain(c) != BattleMap.T.FLOOR or not m.prop_at(c).is_empty():
				bad = true
				break
		if bad:
			continue
		var near_road := false
		for c in _rect(r.grow(3)):
			if roads.has(c):
				near_road = true
				break
		if not near_road:
			continue
		_house(r, [5, 6, 2, 1][rng.randi() % 4])
		houses += 1
	var outside := func(c: Vector2i) -> bool: return not roads.has(c) and m.ground_at(c) != G.WOOD
	scatter([["nature/tree_oak", 2, 2], ["town/tree", 2], ["nature/tree_default", 1], ["town/hedge", 1], ["town/fence", 2], ["poly/hay", 1],
		["town/lantern", 1], ["poly/post_lantern", 1], ["poly/broken_cart", 1], ["town/wheel", 1], ["survival/bucket", 1], ["poly/fruit_crate", 1],
		["poly/crate_q", 1], ["retro/barrels", 1], ["poly/anvil", 1], ["poly/wood_sign", 1], ["poly/fox_statue", 1]], _count(3), outside)


func _house(r: Rect2i, look: int) -> void:
	for c in _rect(r):
		var edge: bool = c.x == r.position.x or c.y == r.position.y or c.x == r.end.x - 1 or c.y == r.end.y - 1
		if edge:
			m.set_terrain(c, BattleMap.T.WALL)
			m.set_wall(c, look)
		else:
			m.set_ground(c, G.WOOD)
	# a door in a random wall (not a corner)
	var side := rng.randi() % 4
	var d: Vector2i
	match side:
		0: d = Vector2i(rng.randi_range(r.position.x + 1, r.end.x - 2), r.position.y)
		1: d = Vector2i(rng.randi_range(r.position.x + 1, r.end.x - 2), r.end.y - 1)
		2: d = Vector2i(r.position.x, rng.randi_range(r.position.y + 1, r.end.y - 2))
		_: d = Vector2i(r.end.x - 1, rng.randi_range(r.position.y + 1, r.end.y - 2))
	m.set_terrain(d, BattleMap.T.DOOR)
	var inner := Rect2i(r.position + Vector2i(1, 1), r.size - Vector2i(2, 2))
	var furn := [["furniture/table", 1], ["furniture/chair", 1], ["furniture/bedSingle", 1], ["furniture/bookcaseOpen", 1], ["furniture/kitchenStove", 1],
		["furniture/rugRound", 1], ["furniture/pottedPlant", 1], ["furniture/sideTable", 1], ["dungeon/barrel", 1]]
	for i in rng.randi_range(1, 3):
		var f: Array = furn[rng.randi() % furn.size()]
		put(str(f[0]), Vector2i(rng.randi_range(inner.position.x, inner.end.x - 1), rng.randi_range(inner.position.y, inner.end.y - 1)))


# ---------------------------------------------------------------- ship deck

func _ship() -> void:
	for c in _cells():
		m.set_terrain(c, BattleMap.T.WATER)
		m.set_ground(c, G.SAND)
	var cx := m.width / 2.0
	var cy := m.height / 2.0
	var half_l := m.width * 0.38
	var half_w := minf(m.height * 0.3, half_l * 0.4)
	var deck := {}
	for c in _cells():
		var u: float = (c.x + 0.5 - cx) / half_l          # -1 stern .. 1 bow
		var v: float = absf(c.y + 0.5 - cy) / half_w
		var shape := 1.0 if u < 0.4 else 1.0 - pow((u - 0.4) / 0.6, 2)      # the bow narrows
		if absf(u) <= 1.0 and v <= shape:
			deck[c] = true
	for c in deck:
		var rim := false
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			if not deck.has(c + d):
				rim = true
		if rim:
			m.set_terrain(c, BattleMap.T.WALL)
			m.set_wall(c, 5)
		else:
			m.set_terrain(c, BattleMap.T.FLOOR)
		m.set_ground(c, G.WOOD)
	# masts down the middle, cannons along both rails
	var row := int(cy)
	for k in [-0.5, 0.0, 0.45]:
		put("pirate/mast-ropes", Vector2i(int(cx + half_l * k), row))
	for x in range(int(cx - half_l * 0.8), int(cx + half_l * 0.4), 4):
		for sgn in [-1, 1]:
			var y: int = row + sgn * int(half_w - 1.5)
			put("pirate/cannon", Vector2i(x, y))
	var on_deck := func(c: Vector2i) -> bool: return deck.has(c)
	scatter([["pirate/barrel", 3], ["pirate/crate", 2], ["pirate/crate-bottles", 1], ["pirate/chest", 1], ["pirate/cannon-ball", 2], ["poly/fishing_net", 1],
		["poly/life_ring", 1], ["poly/anchor", 1], ["dungeon/barrel", 1]], _count(6), on_deck)
	put("pirate/flag-pirate-high", Vector2i(int(cx - half_l * 0.85), row))
	if rng.randf() < 0.6:
		for i in 10:
			var c := Vector2i(rng.randi_range(0, m.width - 1), rng.randi_range(0, m.height - 1))
			if put("pirate/boat-row-large", c, 2, "", true):
				break


# ---------------------------------------------------------------- hell / heaven

func _hell() -> void:
	_ground_all(G.ROCKS)
	_patches(G.GRAVEL, 0.25, 1.5, 10.0)
	for c in _cells():
		if _n(c, 1.2) > 0.3:
			m.set_ground(c, G.LAVA)
			m.set_terrain(c, BattleMap.T.DIFFICULT)
	var not_lava := func(c: Vector2i) -> bool: return m.ground_at(c) != G.LAVA
	if rng.randf() < 0.5:
		put("poly/volcano", Vector2i(rng.randi_range(5, m.width - 6), rng.randi_range(5, m.height - 6)), mini(5, mini(m.width, m.height) / 5))
	scatter([["poly/black_rock", 3], ["poly/spikes", 2], ["poly/tree_lava", 2], ["poly/dead_tree", 1], ["poly/bone_pile", 2], ["poly/skull", 2],
		["poly/demon_a", 1, 1, "hellish"], ["poly/demon_b", 1, 1, "hellish"], ["poly/blue_demon", 1], ["poly/cage", 1], ["poly/thorny_vine", 2],
		["poly/large_bone", 1], ["poly/torch", 1], ["poly/goat_devil", 1], ["grave/fire-basket", 1], ["poly/spiky_ball", 1]], _count(4), not_lava)


func _heaven() -> void:
	_ground_all(G.MARBLE)
	_patches(G.SNOW, 0.1, 0.8)        # clouds
	for c in _cells():
		if _n(c, 1.6) > 0.5:
			m.set_terrain(c, BattleMap.T.WATER)
	var mid := Vector2i(m.width / 2, m.height / 2)
	# a colonnade around a court
	var rx := mini(m.width / 3, 8)
	var ry := mini(m.height / 3, 6)
	for x in range(mid.x - rx, mid.x + rx + 1, 3):
		put("poly/column_round", Vector2i(x, mid.y - ry))
		put("poly/column_round", Vector2i(x, mid.y + ry))
	for c in _rect(Rect2i(mid - Vector2i(rx - 1, ry - 1), Vector2i(rx * 2 - 1, ry * 2 - 1))):
		if m.in_bounds(c) and m.terrain(c) == BattleMap.T.WATER:
			m.set_terrain(c, BattleMap.T.FLOOR)
	put("poly/angel_statue", mid, 2, "angelic")
	if rng.randf() < 0.6:
		put("poly/greek_temple", Vector2i(rng.randi_range(4, m.width - 5), rng.randi_range(3, 5)), mini(5, mini(m.width, m.height) / 4))
	put("poly/castle_gate", Vector2i(mid.x, m.height - 2), 2, "angelic")
	scatter([["poly/cloud", 3], ["poly/clouds", 1, 2], ["poly/statue_b", 1, 1, "angelic"], ["poly/statue_c", 1], ["poly/bell", 1], ["poly/dove", 2],
		["poly/unicorn", 1], ["poly/white_horse", 1], ["poly/crystal", 1, 1, "angelic"], ["poly/feather", 1], ["poly/halo", 1], ["poly/wings", 1],
		["poly/chapel", 1, 2]], _count(3))
