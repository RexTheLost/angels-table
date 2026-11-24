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


## The token standing on `c`, or {}.
func token_at(c: Vector2i) -> Dictionary:
	for t in tokens:
		if cells_of(t).has(c):
			return t
	return {}


## Cells for BattleMap.reachable(): hostile tokens block, everyone else can be passed.
func blockers_for(mover: Dictionary) -> Dictionary:
	var enemies := {}
	var others := {}
	for t in tokens:
		if int(t.id) == int(mover.id) or bool(t.get("dead", false)):
			continue   # the dead don't block
		var hostile: bool = (mover.side == "party" and t.side == "enemy") or (mover.side == "enemy" and t.side == "party")
		for c in cells_of(t):
			if hostile:
				enemies[c] = true
			else:
				others[c] = true
	return {"enemies": enemies, "others": others}


func reach_for(t: Dictionary, feet: int) -> Dictionary:
	var bl := blockers_for(t)
	return map.reachable(cell_of(t), feet, BattleMap.size_cells(t.size), bl.enemies, bl.others)


## Can token `id` stand with its top-left on `c` at size `n` (terrain and other tokens)?
func can_place(id: int, c: Vector2i, n := 1) -> bool:
	if not map.fits(c, n):
		return false
	var want := map.footprint(c, n)
	for t in tokens:
		if int(t.id) == id or bool(t.get("dead", false)):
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
		"trades": trades, "next_trade_id": next_trade_id}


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
	for c in cells_of(t):
		if not fogged(c):
			return false
	return true
