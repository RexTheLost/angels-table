class_name DamageTypes
extends RefCounted
## Damage types and resistances (rulebook 0.13.3 "Damage Types"). Resistance to a main type also
## covers its subtypes (Earth covers Earth(Acid)), not the other way round. Damage resistance is
## applied after Guard; true damage ignores it.
##
## Where the numbers come from (official text only):
##   - an attack's type: the ability's own text ("deals Fire damage", "Holy(Light) damage"), the
##     spec's attack.type, a wand (an element: Arcane by default), else Physical for weapons;
##   - a token's resistances: its type condition (Fire II, Dark II, Earth II, Wind II, Water II from
##     the infusion spells) and, for monsters, their passive abilities' text ("take half damage
##     from X and Y", "50% more from Z", "double damage from Z", "immune to X damage").

const MAIN := ["physical", "poison", "arcane", "fire", "water", "earth", "wind", "lightning", "frost",
	"holy", "dark", "astra"]
const SUBTYPES := {"slashing": "physical", "piercing": "physical", "bludgeoning": "physical",
	"acid": "earth", "necrotic": "dark", "light": "holy", "curse": "dark", "crushing": "physical",
	"ice": "frost"}

## The type conditions (the "Type" keyword: only one at a time) and what they do, from the
## infusion spells' text (Flame / Gloom / Earth / Wind Infusion; Water II from the monster passive).
const TYPE_CONDS := {
	"fire_type": {"fire": 0.5, "frost": 0.5, "water": 1.5},
	"gloom": {"dark": 0.5, "holy": 1.5},
	"earth_type": {"earth": 0.5, "lightning": 0.5, "wind": 1.5},
	"wind_type": {"wind": 0.5, "earth": 0.5, "frost": 1.5},
	"water_type": {"fire": 0.5, "water": 0.5, "lightning": 1.5},
}
## Conditions a type makes it immune to (Fire II: Burning; Water II: Soaked).
const TYPE_IMMUNE := {"fire_type": ["burning"], "water_type": ["soaked"]}


## "Fire" / "fire" / "Holy(Light)" / "Earth(Acid)" -> main type, or "" if it isn't one.
static func main_of(word: String) -> String:
	var w := word.to_lower().strip_edges()
	var paren := w.find("(")
	var sub := ""
	if paren >= 0:
		sub = w.substr(paren + 1).trim_suffix(")")
		w = w.substr(0, paren).strip_edges()
	if w in MAIN:
		return w
	if SUBTYPES.has(w):
		return SUBTYPES[w]
	if SUBTYPES.has(sub):
		return SUBTYPES[sub]
	return ""


## The first damage type an ability's text names ("... deals Fire Damage", "Holy(Light) damage").
static func of_text(text: String) -> String:
	var re := RegEx.create_from_string("(?i)\\b([A-Za-z]+(?:\\s*\\([A-Za-z]+\\))?)\\s+damage")
	for m in re.search_all(text):
		var t := main_of(m.get_string(1))
		if t != "":
			return t
	return ""


## Resistance multipliers from a passive's text: {type: multiplier}.
static func mods_from_text(text: String) -> Dictionary:
	var out := {}
	var low := text.to_lower()
	var put := func(list: String, mult: float):
		for w in RegEx.create_from_string("[a-z]+").search_all(list):
			var t := main_of(w.get_string(0))
			if t != "" and not out.has(t):
				out[t] = mult
	for pair in [["immune to ([a-z ,]+?) (?:damage|attacks)", 0.0],
			["(?:take|takes) (?:only )?half damage from (?:all )?([a-z ,]+?) (?:attacks|damage|weapons)", 0.5],
			["(?:take|takes) 50% more (?:damage )?from ([a-z ,]+?) (?:type )?(?:attacks|damage)", 1.5],
			["(?:take|takes) double damage from ([a-z ,]+?) (?:attacks|damage|weapons)", 2.0]]:
		for m in RegEx.create_from_string(pair[0]).search_all(low):
			put.call(m.get_string(1), pair[1])
	return out


## A monster's resistances from its passive abilities (and "your attacks deal X damage").
static func monster_info(rd: RulesData, monster_id: String) -> Dictionary:
	var out := {"mods": {}, "attack_type": "", "dr": {}, "pierce": []}
	if rd == null or monster_id == "":
		return out
	var m := rd.find("monsters", "monsterId", monster_id)
	if m.is_empty():
		return out
	var lst := rd.by_index(str(m.get("abilities", "")))
	for i in range(1, 7):
		var e := rd.by_index(str(lst.get("ability%d" % i, "")))
		if e.is_empty():
			continue
		var txt := str(e.get("description_text", e.get("description", "")))
		var mods := mods_from_text(txt)
		for k in mods:
			out.mods[k] = mods[k]
		var at := RegEx.create_from_string("(?i)your attacks deal ([a-z]+) damage").search(txt)
		if at:
			out.attack_type = main_of(at.get_string(1))
		# "You gain 10 Damage Reduction against physical damage" (Slime Type)
		for dm in RegEx.create_from_string("(?i)(\\d+) damage reduction against ([a-z]+) damage").search_all(txt):
			var dt := main_of(dm.get_string(2))
			if dt != "":
				out.dr[dt] = int(dm.get_string(1))
		# "Holy damage dealt to you is treated as Full Pierce damage" (Holy Vulnerability)
		for pm in RegEx.create_from_string("(?i)([a-z]+) damage dealt to you is treated as full pierce").search_all(txt):
			var pt := main_of(pm.get_string(1))
			if pt != "":
				(out.pierce as Array).append(pt)
	return out
