class_name Crafting
extends RefCounted
## Crafting and gathering (rulebook 0.13.3, "Crafting & Gathering"). Pure rules on plain
## dictionaries, so a session can live in the campaign file and be shown to online players.
##
## Crafting session: {"kind": "craft", "item", "name", "type", "hp", "bonus", "dice": 5, "points": 0,
##   "used": [action ids], "mods": [], "modified": false, "log": [], "ended": false, "success": false}
## Gathering session: {"kind": "gather", "outcrop", "dice", "np", "lp", "need_np", "need_lp",
##   "bonus", "focus": 0, "die": 10, "volatile": false, "hazard": false, "used": [], "log": [], "ended"}

const CRAFT_ACTIONS := {
	"basic": {"name": "Basic Craft", "dice": 1, "rapid": true, "text": "Add a crafting check (d10 + your crafting bonus)."},
	"luck": {"name": "Beginner's Luck", "dice": 1, "rapid": false, "text": "Roll two d10, keep the higher; no crafting bonus."},
	"steady": {"name": "Steady Craft", "dice": 1, "rapid": false, "text": "Add a crafting check with the die set to 5."},
	"finish": {"name": "Standard Finish", "dice": 2, "rapid": false, "text": "Double the points and end crafting (not on a modified item)."},
}
const GATHER_ACTIONS := {
	"basic": {"name": "Basic Strike", "dice": 1, "rapid": true, "text": "Add a gathering check to the Node Points."},
	"lucky": {"name": "Lucky Strike", "dice": 1, "rapid": true, "np_cost": 10, "text": "Pay 10 NP: a gathering check +10 into the Lucky Points."},
	"novice": {"name": "Novice's Perseverance", "dice": 1, "rapid": false, "text": "Two d10, keep the higher, no skill; into NP or LP."},
	"basics": {"name": "Back To Basics", "dice": 2, "rapid": false, "text": "Turn all LP (up to 60) into NP."},
	"focus": {"name": "Iron Focus", "dice": 1, "rapid": false, "lp_cost": 5, "text": "Pay 5 LP: a gathering check, then +5 to every later check."},
}
const CRAFT_TYPES := ["Blacksmithing", "Armorsmithing", "Carpentry", "Alchemy", "Artificing", "Culinary"]
const GATHER_SKILLS := ["Mining", "Foraging", "Farming", "Woodcutting", "Hunting"]

## Outcrop presets: [NP range, LP range, yield, lucky yield] per tier and difficulty.
const NODES := {
	1: {"Safe": [[20, 25], [0, 0], 250, 0], "Easy": [[40, 45], [5, 10], 500, 250], "Standard": [[45, 50], [10, 15], 750, 250],
		"Tough": [[35, 45], [15, 20], 500, 500], "Greedy": [[25, 30], [30, 35], 250, 750]},
	2: {"Safe": [[60, 60], [0, 0], 500, 0], "Easy": [[50, 60], [25, 35], 500, 250], "Standard": [[55, 65], [30, 40], 750, 250],
		"Tough": [[45, 55], [45, 55], 500, 500], "Greedy": [[35, 45], [55, 65], 250, 750]},
}
const VARIATIONS := ["", "Explosive", "Hazard", "Barren", "Obscured", "Muddy", "Volatile", "Normal", "Normal", "Normal",
	"Normal", "Normal", "Normal", "Normal", "Normal", "Deep", "Alloy", "Hardened", "Exposed", "Rich", "Exposed Rich"]
const VARIATION_TEXT := {"Explosive": "fail the NP and it explodes: an injury", "Hazard": "every strike die deals 1d4 damage to you",
	"Barren": "no lucky yield", "Obscured": "-1 die", "Muddy": "-1 die, the others are d20s",
	"Volatile": "rolls 1-5 count as 1, 6-10 as 10", "Normal": "no changes", "Deep": "its last HP gives the lucky yield for both",
	"Alloy": "half yield, but two lucky yields", "Hardened": "tool bonuses doubled", "Exposed": "+1 die",
	"Rich": "yield and lucky yield doubled", "Exposed Rich": "+1 die, yield and lucky yield doubled"}


# ================================================================ crafting

## Items that can be crafted: [{itemId, name, type, hp}].
static func craftable(rd: RulesData) -> Array:
	var out: Array = []
	for it in rd.get_list("items"):
		var hp := str(it.get("craftingPoints", ""))
		if hp.is_valid_int() and str(it.get("craftingType", "")) in CRAFT_TYPES:
			out.append({"itemId": str(it.itemId), "name": str(it.name), "type": str(it.craftingType), "hp": int(hp)})
	out.sort_custom(func(a, b): return a.name < b.name)
	return out


## The crafting bonus: the artisan skill + its best expertise + other bonuses (no sub stat).
static func craft_bonus(sheet: Dictionary, craft_type: String) -> int:
	var ch := Character.from_dict(sheet)
	return int(ch.skills.get(craft_type, 0)) + ch.expertise_bonus(craft_type) + int(ch.skill_bonus.get(craft_type, 0))


static func start_craft(item: Dictionary, sheet: Dictionary, extra_bonus := 0) -> Dictionary:
	return {"kind": "craft", "item": str(item.itemId), "name": str(item.name), "type": str(item.type), "hp": int(item.hp),
		"bonus": craft_bonus(sheet, str(item.type)) + extra_bonus, "dice": 5, "points": 0, "used": [], "mods": [],
		"modified": false, "log": [], "ended": false, "success": false}


static func can_craft(s: Dictionary, action: String) -> Dictionary:
	var a: Dictionary = CRAFT_ACTIONS.get(action, {})
	if bool(s.get("ended", false)):
		return {"ok": false, "why": "crafting has ended"}
	if a.is_empty():
		return {"ok": false, "why": "unknown action"}
	if int(s.dice) < int(a.dice):
		return {"ok": false, "why": "not enough crafting dice"}
	if not bool(a.rapid) and (s.used as Array).has(action):
		return {"ok": false, "why": "once per craft"}
	if action == "finish" and bool(s.modified):
		return {"ok": false, "why": "the item is modified"}
	return {"ok": true, "why": ""}


static func craft_action(s: Dictionary, action: String, dice: Dice) -> String:
	var chk := can_craft(s, action)
	if not chk.ok:
		return ""
	var a: Dictionary = CRAFT_ACTIONS[action]
	s.dice = int(s.dice) - int(a.dice)
	(s.used as Array).append(action)
	var line := ""
	match action:
		"basic":
			var r := int(dice.roll(1, 10).total)
			s.points = int(s.points) + r + int(s.bonus)
			line = "Basic Craft: d10 %d + %d = %d" % [r, int(s.bonus), r + int(s.bonus)]
		"luck":
			var r2: Array = dice.roll(2, 10).rolls
			var hi := maxi(int(r2[0]), int(r2[1]))
			s.points = int(s.points) + hi
			line = "Beginner's Luck: %s, keep %d" % [str(r2), hi]
		"steady":
			s.points = int(s.points) + 5 + int(s.bonus)
			line = "Steady Craft: 5 + %d = %d" % [int(s.bonus), 5 + int(s.bonus)]
		"finish":
			s.points = int(s.points) * 2
			line = "Standard Finish: points doubled"
			end_craft(s)
	line += " → %d / %d" % [int(s.points), int(s.hp)]
	(s.log as Array).append(line)
	return line


## A class crafting ability (card): adds points and costs dice as its text says; once per craft
## unless Rapid.
static func ability(s: Dictionary, ability_name: String, points: int, dice_cost: int, rapid: bool) -> String:
	if bool(s.get("ended", false)) or int(s.dice) < dice_cost:
		return ""
	var key := "ab:" + ability_name
	if not rapid and (s.used as Array).has(key):
		return ""
	s.dice = int(s.dice) - dice_cost
	(s.used as Array).append(key)
	s.points = int(s.points) + points
	var line := "%s: %+d points → %d / %d" % [ability_name, points, int(s.points), int(s.hp)]
	(s.log as Array).append(line)
	return line


## A modification: spends crafting points (the item counts as modified).
static func add_mod(s: Dictionary, mod_name: String, cost: int) -> String:
	if bool(s.get("ended", false)) or cost > int(s.points):
		return ""
	s.points = int(s.points) - cost
	s.modified = true
	(s.mods as Array).append(mod_name)
	var line := "Mod %s: -%d points → %d / %d" % [mod_name, cost, int(s.points), int(s.hp)]
	(s.log as Array).append(line)
	return line


static func end_craft(s: Dictionary) -> void:
	s.ended = true
	s.success = int(s.points) >= int(s.hp)
	(s.log as Array).append(("Crafted %s%s!" % [s.name, (" (" + ", ".join(s.mods) + ")") if not (s.mods as Array).is_empty() else ""]) if s.success
		else "The craft failed (%d / %d): the materials are lost." % [int(s.points), int(s.hp)])


## The sheet after a finished craft (the item goes into the inventory; alchemy makes 3).
static func craft_result(rd: RulesData, sheet: Dictionary, s: Dictionary) -> Dictionary:
	if not bool(s.get("success", false)):
		return sheet
	var n := 3 if str(s.type) == "Alchemy" else 1
	var out := Encounter.adjust_sheet(rd, sheet, 0, 0, 0, {str(s.item): n})
	if not (s.mods as Array).is_empty():
		var crafted: Array = out.get("crafted", []) if typeof(out.get("crafted")) == TYPE_ARRAY else []
		crafted.append({"item": s.item, "name": s.name, "mods": s.mods})
		out.crafted = crafted
	return out


## Pays material for a craft (units of a named material). Returns the new sheet or {} if short.
static func pay_material(sheet: Dictionary, material: String, units: int) -> Dictionary:
	if units <= 0:
		return sheet
	var m: Dictionary = (sheet.get("materials", {}) as Dictionary).duplicate() if typeof(sheet.get("materials")) == TYPE_DICTIONARY else {}
	if int(m.get(material, 0)) < units:
		return {}
	var out := sheet.duplicate(true)
	m[material] = int(m[material]) - units
	if int(m[material]) <= 0:
		m.erase(material)
	out.materials = m
	return out


# ================================================================ gathering

## A new outcrop from the tables (tier 1 / 2, difficulty), with a d20 variation.
static func make_outcrop(dice: Dice, title: String, tier: int, difficulty: String, skill: String,
		material: String, lucky_material: String) -> Dictionary:
	var row: Array = NODES[tier][difficulty]
	var np := dice.rng.randi_range(int(row[0][0]), int(row[0][1]))
	var lp := dice.rng.randi_range(int(row[1][0]), int(row[1][1]))
	var v: String = VARIATIONS[dice.d20()]
	var y := int(row[2])
	var ly := int(row[3])
	if v in ["Rich", "Exposed Rich"]:
		y *= 2
		ly *= 2
	if v == "Alloy":
		y /= 2
	if v == "Barren":
		ly = 0
	return {"id": str(Time.get_ticks_usec()), "name": title, "tier": tier, "difficulty": difficulty, "skill": skill,
		"hp": dice.rng.randi_range(2, 4), "np": np, "lp": lp, "yield": y, "material": material,
		"lucky_yield": ly, "lucky_material": lucky_material, "variation": v, "attempts": {}}


static func gather_bonus(sheet: Dictionary, skill: String) -> int:
	var ch := Character.from_dict(sheet)
	return int(ch.skills.get(skill, 0)) + int(ch.skill_bonus.get(skill, 0))


static func start_gather(o: Dictionary, sheet: Dictionary, tool_bonus := 0) -> Dictionary:
	var v := str(o.variation)
	var dice_n := 5 + (1 if v in ["Exposed", "Exposed Rich"] else 0) - (1 if v in ["Obscured", "Muddy"] else 0)
	return {"kind": "gather", "outcrop": str(o.id), "name": str(o.name), "dice": dice_n, "np": 0, "lp": 0,
		"need_np": int(o.np), "need_lp": int(o.lp), "bonus": gather_bonus(sheet, str(o.skill)) + tool_bonus * (2 if v == "Hardened" else 1),
		"focus": 0, "die": 20 if v == "Muddy" else 10, "volatile": v == "Volatile", "hazard": v == "Hazard",
		"explosive": v == "Explosive", "used": [], "log": [], "ended": false, "damage": 0}


static func _die(s: Dictionary, dice: Dice) -> int:
	var r := int(dice.roll(1, int(s.die)).total)
	if bool(s.volatile):
		r = 1 if r <= 5 else 10
	if bool(s.hazard):
		var hurt := int(dice.roll(1, 4).total)
		s.damage = int(s.damage) + hurt
	return r


static func can_gather(s: Dictionary, action: String) -> Dictionary:
	var a: Dictionary = GATHER_ACTIONS.get(action, {})
	if bool(s.get("ended", false)):
		return {"ok": false, "why": "gathering has ended"}
	if a.is_empty():
		return {"ok": false, "why": "unknown action"}
	if int(s.dice) < int(a.dice):
		return {"ok": false, "why": "not enough strike dice"}
	if not bool(a.rapid) and (s.used as Array).has(action):
		return {"ok": false, "why": "once per session"}
	if int(a.get("np_cost", 0)) > int(s.np):
		return {"ok": false, "why": "needs %d NP" % int(a.np_cost)}
	if int(a.get("lp_cost", 0)) > int(s.lp):
		return {"ok": false, "why": "needs %d LP" % int(a.lp_cost)}
	return {"ok": true, "why": ""}


## `into`: "np" or "lp" for Novice's Perseverance.
static func gather_action(s: Dictionary, action: String, dice: Dice, into := "np") -> String:
	if not can_gather(s, action).ok:
		return ""
	var a: Dictionary = GATHER_ACTIONS[action]
	s.dice = int(s.dice) - int(a.dice)
	(s.used as Array).append(action)
	var bonus := int(s.bonus) + int(s.focus)
	var line := ""
	match action:
		"basic":
			var r := _die(s, dice)
			s.np = int(s.np) + r + bonus
			line = "Basic Strike: %d + %d into NP" % [r, bonus]
		"lucky":
			s.np = int(s.np) - 10
			var r2 := _die(s, dice)
			s.lp = int(s.lp) + r2 + bonus + 10
			line = "Lucky Strike: -10 NP, %d + %d + 10 into LP" % [r2, bonus]
		"novice":
			var r3 := maxi(_die(s, dice), _die(s, dice))
			s[into] = int(s[into]) + r3
			line = "Novice's Perseverance: %d into %s" % [r3, into.to_upper()]
		"basics":
			var moved := mini(60, int(s.lp))
			s.lp = int(s.lp) - moved
			s.np = int(s.np) + moved
			line = "Back To Basics: %d LP into NP" % moved
		"focus":
			s.lp = int(s.lp) - 5
			var r4 := _die(s, dice)
			s.np = int(s.np) + r4 + bonus
			s.focus = int(s.focus) + 5
			line = "Iron Focus: -5 LP, %d + %d into NP; +5 from now on" % [r4, bonus]
	line += "  (NP %d / %d, LP %d / %d)" % [int(s.np), int(s.need_np), int(s.lp), int(s.need_lp)]
	if bool(s.hazard):
		line += "  [hazard: %d damage so far]" % int(s.damage)
	(s.log as Array).append(line)
	return line


## Ends the session: {"materials": {name: units}, "injury": bool, "text"}; the outcrop loses 1 HP.
static func end_gather(s: Dictionary, o: Dictionary) -> Dictionary:
	s.ended = true
	var got := {}
	var np_ok := int(s.np) >= int(s.need_np)
	var lp_ok := np_ok and int(s.need_lp) > 0 and int(s.lp) >= int(s.need_lp) and int(o.lucky_yield) > 0
	var last := int(o.hp) == 1
	if np_ok:
		var mat := str(o.lucky_material) if str(o.variation) == "Deep" and last else str(o.material)
		got[mat] = int(got.get(mat, 0)) + int(o.yield)
	if lp_ok:
		got[str(o.lucky_material)] = int(got.get(str(o.lucky_material), 0)) + int(o.lucky_yield)
	o.hp = maxi(0, int(o.hp) - 1)
	var injury := bool(s.explosive) and not np_ok
	var parts := []
	for k in got:
		parts.append("%d %s" % [int(got[k]), k])
	var text := ("Gathered " + ", ".join(parts)) if not parts.is_empty() else "Nothing gathered (NP %d / %d)" % [int(s.np), int(s.need_np)]
	if injury:
		text += "; the node explodes!"
	if int(s.damage) > 0:
		text += "; hazard damage %d" % int(s.damage)
	(s.log as Array).append(text)
	return {"materials": got, "injury": injury, "text": text}


## Adds materials to a sheet (1000 of the same material at most).
static func add_materials(sheet: Dictionary, got: Dictionary) -> Dictionary:
	var out := sheet.duplicate(true)
	var m: Dictionary = (out.get("materials", {}) as Dictionary).duplicate() if typeof(out.get("materials")) == TYPE_DICTIONARY else {}
	for k in got:
		m[k] = mini(1000, int(m.get(k, 0)) + int(got[k]))
	out.materials = m
	return out
