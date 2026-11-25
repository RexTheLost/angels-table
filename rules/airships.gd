class_name Airships
extends RefCounted
## Airships (rulebook 0.13.3 "Airships" + the Aerial Staff items). ONLY official material: the
## Aerial Staff models and parts are read from the item text; big airships use the rulebook's
## general rules (attacks may target the airship, damage hits its shields first, at 0 HP it
## crashes) with the numbers entered by the GM.
##
## An Aerial Staff is ridden like a flying mount (token kind "mount", custom.mount.airship = true):
##   speed / turn rating / line movement from its engine (the Sparrow: 20 ft, or 50 ft + line
##   with the Upgraded Airship Engine mod), shields from its parts / mods, weapons in slots.
##   Aerial Mode (only airship weapons and Aerial Mage abilities) or Hover Mode (normal one-handed
##   attacks, 10 ft). Moving more than 180 degrees from the last move: speed drops to the turn
##   rating for that move. Moving toward the Strafe target builds Strafe; attacking or changing
##   direction resets it. Fixed weapons fire only at the Strafe target, gimballed ones within 180
##   degrees of the last move, turrets anywhere; "Strafe N" weapons need that much Strafe.

const HOVER_SPEED := 10


## {"models": {name: {cost, slots: [..]}}, "parts": {name: {slot, cost, text, kind (fixed /
## gimballed / turret), range, strafe, ammo, rp, ap, speed, turn, line, shield}}} from the
## Custom Model item, plus the Sparrow from its own item.
static func catalogue(rd: RulesData) -> Dictionary:
	var out := {"models": {}, "parts": {}}
	var custom := rd.find("items", "name", "Aerial Staff (Custom Model)")
	var txt := str(custom.get("description_text", ""))
	var section := ""
	var cur := ""
	var lines := txt.split("\n")
	for raw in lines:
		var line := raw.strip_edges()
		if line == "":
			continue
		if line in ["Models:", "Main Weapons", "Sub Weapons", "Utility", "Engine"]:
			section = line
			cur = ""
			continue
		if section == "Models:":
			if line.ends_with("Model") and not line.begins_with("-"):
				cur = line
				out.models[cur] = {"cost": 0, "slots": []}
			elif cur != "" and line.begins_with("Cost:"):
				out.models[cur].cost = _num(line)
			elif cur != "" and line.begins_with("- "):
				(out.models[cur].slots as Array).append(line.substr(2).trim_suffix(" S").strip_edges())
			continue
		if section == "":
			continue
		if _looks_like_name(line):
			cur = line
			out.parts[cur] = {"name": cur, "slot": {"Main Weapons": "Main Weapon", "Sub Weapons": "Sub Weapon",
				"Utility": "Utility", "Engine": "Engine"}[section], "cost": 0, "text": ""}
			continue
		if cur == "":
			continue
		var p: Dictionary = out.parts[cur]
		if line.begins_with("Cost:"):
			p.cost = _num(line)
			continue
		p.text = (str(p.text) + " " + line).strip_edges()
		var low := line.to_lower()
		for k in ["fixed", "gimballed", "turret"]:
			if low.begins_with(k + " weapon"):
				p.kind = k
		var m := _re(r"(\d+)ft range", line)
		if m != "":
			p.range = int(m)
		m = _re(r"Strafe (\d+)", line)
		if m != "":
			p.strafe = int(m)
		m = _re(r"Ammo Capacity: (\d+)", line)
		if m != "":
			p.ammo = int(m)
		m = _re(r"(\d+)ft air speed", line)
		if m != "":
			p.speed = int(m)
			p.line = not "no line movement" in low
			var tm := _re(r"(\d+)ft turn", line)
			p.turn = int(tm) if tm != "" else 0
		m = _re(r"gains a (\d+) HP shield", line)
		if m != "":
			p.shield = int(m)
	var sp := rd.find("items", "name", "Aerial Staff (Sparrow Model)")
	if not sp.is_empty():
		out.models["Sparrow Model"] = {"cost": 3500, "slots": [], "sparrow": true}
	return out


static func _looks_like_name(line: String) -> bool:
	return line.length() < 40 and not line.ends_with(".") and not ":" in line and not "," in line 		and line[0] == line[0].to_upper()


static func _num(s: String) -> int:
	var m := _re(r"(\d+)", s.replace(",", ""))
	return int(m) if m != "" else 0


static func _re(pattern: String, s: String) -> String:
	var re := RegEx.new()
	re.compile(pattern)
	var m := re.search(s)
	return m.get_string(1) if m else ""


## A staff's numbers from its model, parts and (Sparrow) mods:
## {model, parts, speed, turn, line, shield, weapons: [part dicts with "slot"]}.
static func staff(cat: Dictionary, model: String, parts: Array, mods: Array = []) -> Dictionary:
	var out := {"model": model, "parts": parts.duplicate(), "mods": mods.duplicate(), "speed": 20, "turn": 0,
		"line": false, "shield": 0, "weapons": []}
	if model == "Sparrow Model":
		if mods.has("Jury Rigged Shield"):
			out.shield = 15
		if mods.has("Sorthen Shield Generator"):
			out.shield = int(out.shield) + 15
		if mods.has("Upgraded Airship Engine"):
			out.speed = 50
			out.line = true
		if mods.has("Jury-Rigged Cannon"):
			(out.weapons as Array).append({"name": "Jury-Rigged Cannon", "slot": "Main Weapon", "kind": "turret", "range": 120,
				"ap": 2, "attack": "heavy", "text": "an arcane blast from the front: heavy attack damage, 2 AP, 120 ft"})
		return out
	for pn in parts:
		var p: Dictionary = cat.parts.get(pn, {})
		if p.is_empty():
			continue
		match str(p.slot):
			"Engine":
				out.speed = int(p.get("speed", 20))
				out.turn = int(p.get("turn", 0))
				out.line = bool(p.get("line", false))
			"Utility":
				out.shield = int(out.shield) + int(p.get("shield", 0))
			_:
				var w := p.duplicate()
				w.attack = "heavy" if "heavy attack" in str(p.text).to_lower() else ("precise" if "precise attack" in str(p.text).to_lower() else "light")
				(out.weapons as Array).append(w)
	return out


## Does a staff with this model take these parts (slot counts)?
static func fits(cat: Dictionary, model: String, parts: Array) -> String:
	var m: Dictionary = cat.models.get(model, {})
	if m.is_empty():
		return "unknown model"
	var free: Array = (m.slots as Array).duplicate()
	for pn in parts:
		var p: Dictionary = cat.parts.get(pn, {})
		if p.is_empty():
			return "unknown part %s" % pn
		var i := free.find(str(p.slot))
		if i < 0:
			return "no free %s slot for %s" % [p.slot, pn]
		free.remove_at(i)
	return ""


## Turning hard: a move heading more than 180 degrees... in grid terms, a move whose direction
## points back (dot product < 0) against the last move: the speed is the turn rating for it.
static func turn_speed(last_dir: Vector2, new_dir: Vector2, speed: int, turn: int) -> int:
	if turn <= 0 or last_dir == Vector2.ZERO or new_dir == Vector2.ZERO:
		return speed
	return turn if last_dir.normalized().dot(new_dir.normalized()) < 0.0 else speed


## Strafe gained by a move: how much closer (in feet) it brought the staff to the target.
static func strafe_gain(from: Vector2, to: Vector2, target: Vector2) -> int:
	return maxi(0, int(round((from.distance_to(target) - to.distance_to(target)) * 5.0)))


## May this weapon fire at the target now? {"ok", "why"}
static func can_fire(w: Dictionary, staff_pos: Vector2, last_dir: Vector2, target_pos: Vector2, strafe: int,
		strafe_target_is_target: bool, ammo_left: int) -> Dictionary:
	var dist := staff_pos.distance_to(target_pos) * 5.0
	if w.has("range") and dist > float(w.range) + 0.1:
		return {"ok": false, "why": "out of range (%d ft)" % int(w.range)}
	if w.has("ammo") and ammo_left <= 0:
		return {"ok": false, "why": "out of ammo (reload: 1 minute)"}
	if strafe < int(w.get("strafe", 0)):
		return {"ok": false, "why": "needs Strafe %d (has %d)" % [int(w.strafe), strafe]}
	match str(w.get("kind", "turret")):
		"fixed":
			if not strafe_target_is_target:
				return {"ok": false, "why": "fixed weapons fire only at the Strafe target"}
		"gimballed":
			if last_dir != Vector2.ZERO and last_dir.normalized().dot((target_pos - staff_pos).normalized()) < 0.0:
				return {"ok": false, "why": "gimballed: only targets ahead of your last move"}
	return {"ok": true, "why": ""}


## Damage to an airship: its shield takes it first, then its HP. Returns {shield, hp, crashed}.
static func damage(shield: int, hp: int, dmg: int) -> Dictionary:
	var to_shield := mini(shield, dmg)
	var rest := dmg - to_shield
	var new_hp := hp - rest
	return {"shield": shield - to_shield, "hp": new_hp, "crashed": new_hp <= 0}
