class_name TableState
extends RefCounted
## Everything on the table: the map, the tokens and the roll log. Saved as one JSON file.
## The host owns this; in multiplayer (step 8) clients get copies of it.

var map := BattleMap.demo()
## token: {"id", "name", "kind": "pc"|"monster"|"npc", "side": "party"|"enemy"|"neutral",
##   "cell": [x, y], "size": "Medium", "hp", "max_hp", "speed", "color": "#rrggbb",
##   "character": path to a saved sheet (pc), "monster": monsterId (monster)}
var tokens: Array = []
var roll_log: Array = []     # {"text": bbcode, "time": unix}
var next_id := 1
## Combat engine state (rules/combat.gd); empty when no fight is running.
var combat := {}
## Skill-encounter events (rules/combat.gd) and the GM's fog of war ("x,y" -> true).
var events: Array = []
var next_event_id := 1
var fog := {}
## Online seats: player key -> {"name", "tokens": [ids]} (who controls what; kept for rejoins).
var seats := {}
## Open trades between characters (rules/trade.gd).
var trades: Array = []
var zones: Array = []            # lasting ability areas (Combat zones)
var placed: Array = []           # ability terrain on the map: [{name, cells: [[x, y, old terrain]]}]
var bg := ""                     # map image under the grid (base64 JPEG), "" = none
var next_trade_id := 1
var rng_seed := 0


func add_token(t: Dictionary) -> Dictionary:
	t = t.duplicate(true)
	t.id = next_id
	next_id += 1
	t.size = t.get("size", "Medium")
	t.side = t.get("side", "party")
	tokens.append(t)
	return t


func token(id: int) -> Dictionary:
	for t in tokens:
		if int(t.id) == id:
			return t
	return {}


func remove_token(id: int) -> void:
	tokens = tokens.filter(func(t): return int(t.id) != id)


static func cell_of(t: Dictionary) -> Vector2i:
	return Vector2i(int(t.cell[0]), int(t.cell[1]))


func cells_of(t: Dictionary) -> Array[Vector2i]:
	return map.footprint(cell_of(t), BattleMap.size_cells(t.size))


## The token standing on `c`, or {} (a rider before the mount under them).
func token_at(c: Vector2i) -> Dictionary:
	var under := {}
	for t in tokens:
		if cells_of(t).has(c):
			if str(t.get("kind", "")) == "mount" and t.has("rider"):
				under = t
				continue
			return t
	return under


## The mount a rider sits on / the rider on a mount ({} if none).
func mount_of(t: Dictionary) -> Dictionary:
	return token(int(t.get("mount", -1))) if t.has("mount") else {}


func rider_of(m: Dictionary) -> Dictionary:
	return token(int(m.get("rider", -1))) if m.has("rider") else {}


## A rider and their mount are one when moving: they don't block each other.
static func paired(a: Dictionary, b: Dictionary) -> bool:
	return int(a.get("mount", -2)) == int(b.id) or int(b.get("mount", -2)) == int(a.id)


## Cells for BattleMap.reachable(): hostile tokens block, everyone else can be passed.
func blockers_for(mover: Dictionary) -> Dictionary:
	var enemies := {}
	var others := {}
	for t in tokens:
		if int(t.id) == int(mover.id) or bool(t.get("dead", false)) or paired(mover, t):
			continue   # the dead (and your own mount / rider) don't block
		var hostile: bool = (mover.side == "party" and t.side == "enemy") or (mover.side == "enemy" and t.side == "party")
		for c in cells_of(t):
			if hostile:
				enemies[c] = true
			else:
				others[c] = true
	return {"enemies": enemies, "others": others}


## A teleport: every free square within `feet` (no path; walls don't matter, but the square must be
## one you can see: no wall square on the straight line to it).
func teleport_reach(t: Dictionary, feet: int) -> Dictionary:
	var start := cell_of(t)
	var n := BattleMap.size_cells(t.size)
	var k := feet / BattleMap.FEET
	var out := {start: {"cost": 0, "from": start}}
	for x in range(start.x - k, start.x + k + 1):
		for y in range(start.y - k, start.y + k + 1):
			var c := Vector2i(x, y)
			if c == start or not map.in_bounds(c) or not can_place(int(t.id), c, n):
				continue
			var seen := true
			var steps := maxi(absi(c.x - start.x), absi(c.y - start.y))
			for i in range(1, steps):
				var p := Vector2(start).lerp(Vector2(c), float(i) / steps).round()
				if map.terrain(Vector2i(p)) == BattleMap.T.WALL:
					seen = false
					break
			if seen:
				out[c] = {"cost": maxi(absi(c.x - start.x), absi(c.y - start.y)) * BattleMap.FEET, "from": start}
	return out


## Squares a token may move to: a teleporting ability move, or walking within `feet`.
func move_reach(t: Dictionary, feet: int, mode := "move") -> Dictionary:
	if mode == "free" and bool(t.get("free_move", {}).get("teleport", false)):
		return teleport_reach(t, feet)
	return reach_for(t, feet)


func reach_for(t: Dictionary, feet: int) -> Dictionary:
	var bl := blockers_for(t)
	var mount := mount_of(t)
	if not mount.is_empty():
		# riding: the mount's size moves, from the mount's square; some mounts only go straight
		var n := BattleMap.size_cells(mount.size)
		var mb := blockers_for(mount)
		for k in mb.enemies:
			bl.enemies[k] = true
		var r := map.reachable(cell_of(mount), feet, n, bl.enemies, bl.others)
		return map.straight_lines(cell_of(mount), r, n, feet) if Mounts.line_only(mount) else r
	var base := map.reachable(cell_of(t), feet, BattleMap.size_cells(t.size), bl.enemies, bl.others)
	if t.has("staff") and str(t.staff.get("mode", "aerial")) == "aerial":
		# an Aerial Staff: straight lines with a line engine; turning back limits the move to its turn rating
		var st: Dictionary = t.staff
		if bool(st.get("line", false)):
			base = map.straight_lines(cell_of(t), base, 1, feet)
		var ld: Array = st.get("last_dir", [0, 0])
		var last := Vector2(float(ld[0]), float(ld[1]))
		if int(st.get("turn", 0)) > 0 and last != Vector2.ZERO:
			var start := cell_of(t)
			for c in base.keys():
				var d := Vector2(c - start)
				if d != Vector2.ZERO and last.dot(d) < 0.0 and int(base[c].cost) > int(st.turn):
					base.erase(c)
	return base


## Can token `id` stand with its top-left on `c` at size `n` (terrain and other tokens)?
func can_place(id: int, c: Vector2i, n := 1) -> bool:
	if not map.fits(c, n):
		return false
	var want := map.footprint(c, n)
	var me := token(id)
	for t in tokens:
		if int(t.id) == id or bool(t.get("dead", false)) or (not me.is_empty() and paired(me, t)):
			continue
		for f in cells_of(t):
			if want.has(f):
				return false
	return true


## Change a token's size; if it no longer fits where it is, move it to the nearest free spot.
## Returns false if there is no room anywhere.
func set_size(t: Dictionary, size: String) -> bool:
	var n := BattleMap.size_cells(size)
	var old: String = t.size
	t.size = size
	if can_place(int(t.id), cell_of(t), n):
		return true
	for r in range(1, maxi(map.width, map.height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p := cell_of(t) + Vector2i(dx, dy)
				if can_place(int(t.id), p, n):
					t.cell = [p.x, p.y]
					return true
	t.size = old
	return false


## A free cell near `c` where a token of size `n` fits (for placing new tokens).
func free_cell_near(c: Vector2i, n := 1) -> Vector2i:
	for r in range(0, maxi(map.width, map.height)):
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var p := c + Vector2i(dx, dy)
				if not map.fits(p, n):
					continue
				var taken := false
				for f in map.footprint(p, n):
					if not token_at(f).is_empty():
						taken = true
				if not taken:
					return p
	return c


func add_log(text: String) -> void:
	roll_log.append({"text": text, "time": int(Time.get_unix_time_from_system())})


func to_dict() -> Dictionary:
	return {"map": map.to_dict(), "tokens": tokens, "log": roll_log, "next_id": next_id, "seed": rng_seed,
		"combat": combat, "events": events, "next_event_id": next_event_id, "fog": fog.keys(), "seats": seats,
		"trades": trades, "next_trade_id": next_trade_id, "placed": placed, "bg": bg, "zones": zones}


static func from_dict(d: Dictionary) -> TableState:
	var s := TableState.new()
	s.map = BattleMap.from_dict(d.map)
	s.tokens = d.get("tokens", [])
	for t in s.tokens:
		t.id = int(t.id)
		t.cell = [int(t.cell[0]), int(t.cell[1])]
		for k in ["hp", "max_hp", "speed", "ap", "rp", "mana", "temp_hp", "initiative", "downed_count"]:
			if t.has(k):
				t[k] = int(t[k])
	s.roll_log = d.get("log", [])
	s.next_id = int(d.get("next_id", s.tokens.size() + 1))
	s.rng_seed = int(d.get("seed", 0))
	s.combat = d.get("combat", {})
	s.events = d.get("events", [])
	for ev in s.events:
		for k in ["id", "hp", "max_hp", "hazard", "max_hazard", "dc", "initiative"]:
			ev[k] = int(ev.get(k, 0))
	s.next_event_id = int(d.get("next_event_id", s.events.size() + 1))
	for k in d.get("fog", []):
		s.fog[str(k)] = true
	s.seats = d.get("seats", {})
	s.trades = d.get("trades", [])
	s.placed = d.get("placed", [])
	s.zones = d.get("zones", [])
	s.bg = str(d.get("bg", ""))
	for tr in s.trades:
		tr.id = int(tr.id)
		tr.a = int(tr.a)
		tr.b = int(tr.b)
		for side in tr.give:
			tr.give[side].clim = int(tr.give[side].clim)
			for k in tr.give[side].items:
				tr.give[side].items[k] = int(tr.give[side].items[k])
	s.next_trade_id = int(d.get("next_trade_id", 1))
	for k in s.seats:
		s.seats[k].tokens = (s.seats[k].get("tokens", []) as Array).map(func(x): return int(x))
	if s.combat.has("order"):
		s.combat.order = (s.combat.order as Array).map(func(x): return int(x))
		s.combat.mode = str(s.combat.get("mode", "combat"))
		s.combat.concluded = (s.combat.get("concluded", []) as Array).map(func(x): return int(x))
		s.combat.turn = int(s.combat.turn)
		s.combat.round = int(s.combat.round)
	return s


func fogged(c: Vector2i) -> bool:
	return fog.has("%d,%d" % [c.x, c.y])


func set_fog(c: Vector2i, on: bool) -> void:
	var k := "%d,%d" % [c.x, c.y]
	if on:
		fog[k] = true
	else:
		fog.erase(k)


## Hidden from players: the GM ticked it, or every square it stands on is under fog.
func hidden_from_players(t: Dictionary) -> bool:
	if bool(t.get("hidden", false)):
		return true
	# an enemy in the Hiding state (rulebook Stealth: enemies cannot see it)
	if str(t.get("side", "")) == "enemy" and (t.get("conditions", {}) as Dictionary).has("hiding"):
		return true
	for c in cells_of(t):
		if not fogged(c):
			return false
	return true
