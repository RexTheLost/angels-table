class_name Trade
extends RefCounted
## Trading between two characters at the table (both confirm). A trade lives in
## state.trades until both sides accept (then the sheets change) or someone cancels.
## trade: {"id", "a": token id, "b": token id, "give": {"<token id>": {"clim": n, "items": {itemId: n}}},
##   "ok": {"<token id>": bool}}
## Changing an offer clears both acceptances, so nobody accepts something that changed after.


static func open(state: TableState, a: int, b: int) -> Dictionary:
	for tr in state.trades:
		if (int(tr.a) == a and int(tr.b) == b) or (int(tr.a) == b and int(tr.b) == a):
			return tr
	var tr := {"id": int(state.next_trade_id), "a": a, "b": b,
		"give": {str(a): {"clim": 0, "items": {}}, str(b): {"clim": 0, "items": {}}},
		"ok": {str(a): false, str(b): false}}
	state.next_trade_id = int(state.next_trade_id) + 1
	state.trades.append(tr)
	return tr


static func find(state: TableState, id: int) -> Dictionary:
	for tr in state.trades:
		if int(tr.id) == id:
			return tr
	return {}


static func side_ok(tr: Dictionary, token: int) -> bool:
	return int(tr.a) == token or int(tr.b) == token


static func other(tr: Dictionary, token: int) -> int:
	return int(tr.b) if int(tr.a) == token else int(tr.a)


## What `token` offers. Amounts are clamped to what the character has.
static func set_offer(tr: Dictionary, token: int, clim: int, items: Dictionary, ch: Character) -> void:
	var have := ch.clim if ch else 0
	var its := {}
	for k in items:
		var n := mini(int(items[k]), int(ch.items.get(k, 0)) if ch else 0)
		if n > 0:
			its[k] = n
	tr.give[str(token)] = {"clim": clampi(clim, 0, maxi(0, have)), "items": its}
	tr.ok[str(a_of(tr))] = false
	tr.ok[str(int(tr.b))] = false


static func a_of(tr: Dictionary) -> int:
	return int(tr.a)


## Can the trade go through with these sheets? "" = yes, else why not.
static func problem(tr: Dictionary, chars: Dictionary) -> String:
	for side in [int(tr.a), int(tr.b)]:
		var ch: Character = chars.get(side)
		if ch == null:
			return "a character's sheet is missing"
		var g: Dictionary = tr.give[str(side)]
		if int(g.clim) > ch.clim:
			return "%s doesn't have %d Clim" % [ch.name, int(g.clim)]
		for k in g.items:
			if int(ch.items.get(k, 0)) < int(g.items[k]):
				return "%s doesn't have enough of an item" % ch.name
	return ""


## Accept for `token`. Returns true when both sides have accepted.
static func accept(tr: Dictionary, token: int, on := true) -> bool:
	tr.ok[str(token)] = on
	return bool(tr.ok[str(int(tr.a))]) and bool(tr.ok[str(int(tr.b))])


## The changes for each side: {token id: {"clim": delta, "items": {itemId: delta}}}.
static func deltas(tr: Dictionary) -> Dictionary:
	var out := {}
	for side in [int(tr.a), int(tr.b)]:
		var mine: Dictionary = tr.give[str(side)]
		var theirs: Dictionary = tr.give[str(other(tr, side))]
		var items := {}
		for k in mine.items:
			items[k] = int(items.get(k, 0)) - int(mine.items[k])
		for k in theirs.items:
			items[k] = int(items.get(k, 0)) + int(theirs.items[k])
		out[side] = {"clim": int(theirs.clim) - int(mine.clim), "items": items}
	return out


static func describe(tr: Dictionary, state: TableState, data: RulesData) -> String:
	var parts := []
	for side in [int(tr.a), int(tr.b)]:
		var g: Dictionary = tr.give[str(side)]
		var bits := []
		if int(g.clim) > 0:
			bits.append("%d Clim" % int(g.clim))
		for k in g.items:
			bits.append("%d× %s" % [int(g.items[k]), data.find("items", "itemId", k).get("name", k) if data else k])
		parts.append("%s gives %s" % [state.token(side).get("name", "?"), ", ".join(bits) if not bits.is_empty() else "nothing"])
	return "; ".join(parts)
