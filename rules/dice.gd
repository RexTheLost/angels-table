class_name Dice
extends RefCounted
## All randomness in the game goes through here. Seeded, so a session can be replayed and the
## host's results are the only results. Every roll returns the individual dice for the roll log.

## Every single die rolled (the table shows them as 3D dice; ui/table/dice3d.gd).
signal rolled(sides: int, value: int)

var rng := RandomNumberGenerator.new()


func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		rng.seed = seed_value
	else:
		rng.randomize()


## Roll `count` dice with `sides` sides. Returns {"rolls": [..], "total": int}.
func roll(count: int, sides: int) -> Dictionary:
	var rolls: Array[int] = []
	var total := 0
	for i in count:
		var r := rng.randi_range(1, sides)
		rolled.emit(sides, r)
		rolls.append(r)
		total += r
	return {"rolls": rolls, "total": total}


func d20() -> int:
	var r := rng.randi_range(1, 20)
	rolled.emit(20, r)
	return r


## Parse a dice expression such as "2d4+3", "4d6 + 6", "5d6+2", "1d4", "3", "2d4-1".
## Returns {"terms": [{"count", "sides"}...], "flat": int} or {} if it can't be read.
static func parse(expr: String) -> Dictionary:
	var s := expr.replace(" ", "").to_lower()
	if s.is_empty():
		return {}
	var re := RegEx.new()
	re.compile("([+-]?)(\\d*)d(\\d+)|([+-]?)(\\d+)")
	var terms: Array = []
	var flat := 0
	var pos := 0
	for m in re.search_all(s):
		if m.get_start() != pos:
			return {}
		pos = m.get_end()
		if m.get_string(3) != "":
			var count := int(m.get_string(2)) if m.get_string(2) != "" else 1
			if m.get_string(1) == "-":
				return {}  # negative dice terms are not used by the game
			terms.append({"count": count, "sides": int(m.get_string(3))})
		else:
			var v := int(m.get_string(5))
			flat += -v if m.get_string(4) == "-" else v
	if pos != s.length():
		return {}
	return {"terms": terms, "flat": flat}


## Roll a parsed or string expression. Returns {"rolls": [..], "flat": int, "total": int}.
func roll_expr(expr) -> Dictionary:
	var p: Dictionary = parse(expr) if expr is String else expr
	assert(not p.is_empty(), "bad dice expression: %s" % [expr])
	var rolls: Array[int] = []
	var total: int = p.flat
	for t in p.terms:
		var r := roll(t.count, t.sides)
		rolls.append_array(r.rolls)
		total += r.total
	return {"rolls": rolls, "flat": p.flat, "total": total}


## Highest possible result (critical hits deal maximum damage).
static func min_expr(expr) -> int:
	var p: Dictionary = parse(expr) if expr is String else expr
	var total: int = p.flat
	for t in p.terms:
		total += t.count
	return total


static func max_expr(expr) -> int:
	var p: Dictionary = parse(expr) if expr is String else expr
	var total: int = p.flat
	for t in p.terms:
		total += t.count * t.sides
	return total
