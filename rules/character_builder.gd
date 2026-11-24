class_name CharacterBuilder
extends RefCounted
## Holds every choice made while creating a character, checks the budgets, and builds the
## finished Character. All of it is saved with the character (Character.creation) so the
## wizard can reopen it.
##
## Interpretations (the rulebook doesn't spell these out):
## - Class step 1 (unlock) = 1 IP + 100 EXP x tier and gives the key ability; steps 2-8 are the
##   7 more purchases at 100 EXP each: ability 1, skills, ability 2, heart, ability 3, soul,
##   ultimate. ("steps 2, 4 and 6 are passives")
## - Demon clans that "start with the X class unlocked and at level 1" get that class's unlock
##   (step 1) free: no IP, no EXP.
## - Human Ambition: +100 EXP, counted in Spirit Core whether spent or not. The normal 1000 is
##   assumed to be spent first.
## - Racial and class skill points are skill points (count toward the 15 cap); the free 10 are
##   tracked separately for the budget.

const STEP_KEYS := ["keyAbility", "ability1", "skills", "ability2", "heart", "ability3", "soul",
	"ultimateAbility"]
const STEP_NAMES := ["Unlock (key ability)", "Ability 1", "Skills", "Ability 2", "Heart",
	"Ability 3", "Soul", "Ultimate"]
const CLAN_KEYS := ["wi", "lir", "d", "ar", "lu", "ni", "un", "vi", "none"]
const SUBRACE_RACES := ["Chimera", "Fae", "Youkai"]
const ARMOR := {
	# guard, block value, initiative penalty, evasion penalty (also applies to Dodge)
	"Armor (Clothing)": {"guard": 0, "block": 0, "init": 0, "evasion": 0},
	"Armor (Light)": {"guard": 1, "block": 4, "init": 1, "evasion": 2},
	"Armor (Medium)": {"guard": 2, "block": 8, "init": 2, "evasion": 4},
	"Armor (Heavy)": {"guard": 3, "block": 12, "init": 3, "evasion": 6},
}
const BURDEN_LIMIT := 10

var rd: RulesData
var name := ""
var race_id := ""          # primaryRaceId
var subrace_id := ""       # ancestryId (Chimera / Fae / Youkai)
var clan := ""             # demon clan key: wi, lir, d, ...
var race_main_choice := "" # Human: +1 main stat of choice
var race_sub_choice := ""  # Human: +1 sub stat of choice
var race_skill := ""       # the skill that gets the racial +5
var main := {"power": 0, "focus": 0, "agility": 0, "toughness": 0}
var sub := {"fitness": 0, "cunning": 0, "reason": 0, "awareness": 0, "presence": 0}
var breakthroughs: Array = []   # breakthroughId
## [{"id": classId, "steps": 1..8, "req_ok": bool, "skills": {skill: pts},
##   "expertises": {"Skill: Name": {"skill", "points"}}, "heart": stat, "soul": stat}]
var classes: Array = []
var free_skills := {}
var free_expertises := {}
var items := {}                 # itemId -> quantity
var notes := ""


func _init(rules: RulesData = null) -> void:
	rd = rules if rules else RulesData.open()


# ================================================================ parsing helpers

static func stats_in(text: String) -> Array:
	var out := []
	var low := text.to_lower()
	for s in RulesConst.MAIN_STATS + RulesConst.SUB_STATS:
		if RegEx.create_from_string("\\b%s\\b" % s).search(low):
			out.append(s)
	return out


static func skills_in(text: String) -> Array:
	var low := text.to_lower()
	if "any non" in low or "of your choice" in low:
		return RulesConst.SKILLS.keys()
	var out := []
	for s in RulesConst.SKILLS:
		if s.to_lower() in low:
			out.append(s)
	# "Expert Knowledge" is the old name of Common Knowledge
	if "expert knowledge" in low and not out.has("Common Knowledge"):
		out.append("Common Knowledge")
	return out


static func leading_int(v) -> int:
	var m := RegEx.create_from_string("^\\s*(\\d[\\d,]*)").search(str(v))
	return int(m.get_string(1).replace(",", "")) if m else -1


static func text_of(entry: Dictionary, field: String) -> String:
	return str(entry.get(field + "_text", entry.get(field, "")))


# ================================================================ lookups

func race() -> Dictionary:
	return rd.find("primary_races", "primaryRaceId", race_id)

func subrace() -> Dictionary:
	return rd.find("ancestries", "ancestryId", subrace_id)

func subraces_for(race_name: String) -> Array:
	return rd.get_list("ancestries").filter(func(a): return a.primaryRace == race_name)

func class_data(id: String) -> Dictionary:
	return rd.find("classes", "classId", id)

func breakthrough(id: String) -> Dictionary:
	return rd.find("breakthroughs", "breakthroughId", id)

func item(id: String) -> Dictionary:
	return rd.find("items", "itemId", id)

func class_entry(id: String) -> Dictionary:
	for c in classes:
		if c.id == id:
			return c
	return {}


func needs_subrace() -> bool:
	return race().get("name", "") in SUBRACE_RACES

func is_demon() -> bool:
	return race_id == "demon"

func is_human() -> bool:
	return race_id == "human"


## Fixed +1 stats from the race, or [] if the race lets you choose (Human).
func race_fixed_stats() -> Array:
	var t := text_of(race(), "attributes")
	return [] if "choice" in t.to_lower() else stats_in(t)


func race_stat_bonus() -> Dictionary:
	var out := {}
	if is_human():
		if race_main_choice != "":
			out[race_main_choice] = 1
		if race_sub_choice != "":
			out[race_sub_choice] = int(out.get(race_sub_choice, 0)) + 1
	else:
		for s in race_fixed_stats():
			out[s] = int(out.get(s, 0)) + 1
	return out


func race_skill_options() -> Array:
	return skills_in(text_of(race(), "skills"))


func ambition_exp() -> int:
	var t := text_of(race(), "ambition")
	var m := RegEx.create_from_string("(\\d+)\\s*exp").search(t.to_lower())
	return int(m.get_string(1)) if m else 0


func clan_entry() -> Dictionary:
	return race().get(clan, {}) if is_demon() and clan != "" else {}


## Class unlocked for free by the demon clan ("start with the Maid class unlocked").
func free_class_id() -> String:
	var t := str(clan_entry().get("text", ""))
	var m := RegEx.create_from_string("start with the (.+?) class unlocked").search(t)
	if not m:
		return ""
	var want := m.get_string(1).to_lower()
	for c in rd.get_list("classes"):
		if c.name.to_lower() == want:
			return c.classId
	return ""


# ================================================================ budgets

func breakthrough_exp_spent() -> int:
	var t := 0
	for id in breakthroughs:
		t += maxi(0, leading_int(breakthrough(id).get("cost", "0")))
	return t

func breakthrough_exp_left() -> int:
	return RulesConst.START_BREAKTHROUGH_EXP - breakthrough_exp_spent()


func class_cost(id: String, steps: int) -> Dictionary:
	if steps <= 0:
		return {"exp": 0, "ip": 0}
	var tier := int(class_data(id).get("tier", "1"))
	var free_unlock := id == free_class_id()
	var exp := (0 if free_unlock else RulesConst.CLASS_EXP_PER_TIER * tier) \
		+ (steps - 1) * RulesConst.CLASS_STEP_EXP
	return {"exp": exp, "ip": 0 if free_unlock else RulesConst.CLASS_UNLOCK_IP}


func class_exp_budget() -> int:
	return RulesConst.START_CLASS_EXP + ambition_exp()

func class_exp_spent() -> int:
	var t := 0
	for c in classes:
		t += int(class_cost(c.id, int(c.steps)).exp)
	return t

func class_exp_left() -> int:
	return class_exp_budget() - class_exp_spent()

func ip_left() -> int:
	var used := 0
	for c in classes:
		used += int(class_cost(c.id, int(c.steps)).ip)
	return RulesConst.START_IP - used


func spirit_core() -> int:
	var spent := class_exp_spent()
	var amb := ambition_exp()
	return spent + amb - maxi(0, spent - RulesConst.START_CLASS_EXP)


func free_skill_points_spent() -> int:
	var t := 0
	for s in free_skills:
		t += int(free_skills[s])
	for e in free_expertises.values():
		t += int(e.points)
	return t


## Skill points a class's Skills step gives ("You gain +5 skill points in ...").
static func class_skill_points(cd: Dictionary) -> int:
	var m := RegEx.create_from_string("\\+(\\d+) skill").search(text_of(cd, "skills"))
	return int(m.get_string(1)) if m else 5


func class_skill_points_spent(c: Dictionary) -> int:
	var t := 0
	for s in c.get("skills", {}):
		t += int(c.skills[s])
	for e in c.get("expertises", {}).values():
		t += int(e.points)
	return t


func clim_spent() -> int:
	var t := 0
	for id in items:
		t += maxi(0, leading_int(item(id).get("cost", ""))) * int(items[id])
	return t

func clim_left() -> int:
	return RulesConst.START_CLIM - clim_spent()

func burden() -> int:
	var t := 0
	for id in items:
		t += maxi(0, leading_int(item(id).get("burden", ""))) * int(items[id])
	return t


# ================================================================ edits used by the UI

func set_class_steps(id: String, steps: int) -> void:
	var e := class_entry(id)
	if steps <= 0:
		classes = classes.filter(func(c): return c.id != id)
		return
	if e.is_empty():
		e = {"id": id, "steps": 0, "req_ok": false, "skills": {}, "expertises": {},
			"heart": "", "soul": ""}
		classes.append(e)
	e.steps = clampi(steps, 1, 8)
	if e.steps < 3:
		e.skills = {}
		e.expertises = {}
	if e.steps < 5:
		e.heart = ""
	if e.steps < 7:
		e.soul = ""


func set_race(id: String) -> void:
	if id == race_id:
		return
	race_id = id
	subrace_id = ""
	clan = ""
	race_main_choice = ""
	race_sub_choice = ""
	race_skill = ""
	var free := free_class_id()
	classes = classes.filter(func(c): return c.id != free or free == "")


# ================================================================ validation

func race_errors() -> Array[String]:
	var e: Array[String] = []
	if race().is_empty():
		e.append("Choose a race.")
		return e
	if needs_subrace() and subrace().is_empty():
		e.append("Choose a sub-race.")
	if is_demon() and clan == "":
		e.append("Choose a demon clan.")
	if is_human() and (race_main_choice == "" or race_sub_choice == ""):
		e.append("Choose the +1 main stat and +1 sub stat.")
	if race_skill == "" or not race_skill_options().has(race_skill):
		e.append("Choose the skill for your racial +5 skill points.")
	return e


func stat_errors() -> Array[String]:
	var e: Array[String] = []
	if not Character.is_array_assignment(RulesConst.MAIN_STATS.map(func(k): return main[k]),
			RulesConst.MAIN_ARRAY):
		e.append("Main stats must use 5, 4, 4, 3 once each.")
	if not Character.is_array_assignment(RulesConst.SUB_STATS.map(func(k): return sub[k]),
			RulesConst.SUB_ARRAY):
		e.append("Sub stats must use 5, 4, 3, 2, 1 once each.")
	return e


func breakthrough_errors() -> Array[String]:
	var e: Array[String] = []
	if breakthrough_exp_left() < 0:
		e.append("Breakthroughs cost %d EXP; only 300 available." % breakthrough_exp_spent())
	for id in breakthroughs:
		var who := race_requirement_mismatch(text_of(breakthrough(id), "requirements"))
		if who != "":
			e.append("%s needs %s." % [breakthrough(id).get("name", id), who])
	return e


## If a requirement says "must be a <race or sub-race>" and this character is none of the ones
## named, returns the names ("a Spiderfolk"); otherwise "". Other requirements are left to the GM.
func race_requirement_mismatch(req: String) -> String:
	var low := req.to_lower()
	if not "must be" in low and not "be a " in low and not "be human" in low:
		return ""
	var named := []
	var mine := [str(race().get("name", "")).to_lower(), str(subrace().get("name", "")).to_lower()]
	for r in rd.get_list("primary_races"):
		if RegEx.create_from_string("\\b%s" % str(r.name).to_lower()).search(low):
			named.append(str(r.name))
	for a in rd.get_list("ancestries"):
		var n := str(a.name).to_lower()
		if low.contains(n):
			named.append(str(a.name))
	if named.is_empty():
		return ""
	for n in named:
		if mine.has(n.to_lower()):
			return ""
	return "a " + " or ".join(named)


func class_errors() -> Array[String]:
	var e: Array[String] = []
	if class_exp_left() < 0:
		e.append("Classes cost %d EXP; only %d available." % [class_exp_spent(), class_exp_budget()])
	if ip_left() < 0:
		e.append("Unlocking %d classes needs more than 3 Interlude Points." % classes.size())
	for c in classes:
		var cd := class_data(c.id)
		if not c.req_ok and c.id != free_class_id():
			e.append("%s: confirm its requirement is met." % cd.name)
		if c.steps >= 3:
			var cap := class_skill_points(cd)
			if class_skill_points_spent(c) != cap:
				e.append("%s: spend all %d class skill points (%d spent)." % [cd.name, cap,
					class_skill_points_spent(c)])
		if c.steps >= 5 and c.heart == "":
			e.append("%s: choose the Heart stat." % cd.name)
		if c.steps >= 7 and c.soul == "":
			e.append("%s: choose the Soul stat." % cd.name)
	return e


func skill_errors() -> Array[String]:
	var e: Array[String] = []
	var spent := free_skill_points_spent()
	if spent > RulesConst.START_SKILL_POINTS:
		e.append("%d skill points spent; only 10 available." % spent)
	var c := build()
	for s in c.skills:
		if int(c.skills[s]) > c.skill_cap():
			e.append("%s has %d points; the cap is %d." % [s, c.skills[s], c.skill_cap()])
	for k in c.expertises:
		if int(c.expertises[k].points) * RulesConst.EXPERTISE_MULT > c.skill_cap():
			e.append("Expertise %s is over the cap." % k)
	for k in free_expertises:
		if str(k).split(":")[0].strip_edges() == "" or not ":" in str(k):
			e.append("Expertise names look like \"Survival: Forests\".")
	return e


func equipment_errors() -> Array[String]:
	var e: Array[String] = []
	if clim_left() < 0:
		e.append("Items cost %d Clim; only 3000 available." % clim_spent())
	if burden() > BURDEN_LIMIT:
		e.append("Burden %d is over the limit of %d." % [burden(), BURDEN_LIMIT])
	var armors := items.keys().filter(func(i): return ARMOR.has(item(i).get("name", "")))
	if armors.size() > 1:
		e.append("Only one armour can be worn.")
	return e


func all_errors() -> Dictionary:
	return {"race": race_errors(), "stats": stat_errors(), "breakthroughs": breakthrough_errors(),
		"classes": class_errors(), "skills": skill_errors(), "equipment": equipment_errors(),
		"review": ([] as Array[String]) if name.strip_edges() != "" else (["Give your character a name."] as Array[String])}


func is_complete() -> bool:
	for v in all_errors().values():
		if not v.is_empty():
			return false
	return true


# ================================================================ build

## Index ids of every ability the character has.
func abilities() -> Array:
	var out := []
	var r := race()
	for k in ["ability1", "ability2"]:
		if str(r.get(k, "")) != "":
			out.append(r[k])
	if str(clan_entry().get("ability", "")) != "":
		out.append(clan_entry().ability)
	if str(subrace().get("trait1", "")) != "":
		out.append(subrace().trait1)
	for id in breakthroughs:
		var a := str(breakthrough(id).get("ability", ""))
		if a != "":
			out.append(a)
	for c in classes:
		var cd := class_data(c.id)
		for i in int(c.steps):
			var key: String = STEP_KEYS[i]
			if key in ["keyAbility", "ability1", "ability2", "ability3", "ultimateAbility"] \
					and str(cd.get(key, "")) != "":
				out.append(cd[key])
	return out


func build() -> Character:
	var ch := Character.new()
	ch.name = name
	ch.ruleset = rd.version
	ch.main = main.duplicate()
	ch.sub = sub.duplicate()
	var bonus := race_stat_bonus()
	for c in classes:
		for k in ["heart", "soul"]:
			if str(c.get(k, "")) != "":
				bonus[c[k]] = int(bonus.get(c[k], 0)) + 1
	ch.stat_bonus = bonus
	var skills := free_skills.duplicate()
	if race_skill != "":
		skills[race_skill] = int(skills.get(race_skill, 0)) + 5
	var exps := {}
	for k in free_expertises:
		exps[k] = free_expertises[k].duplicate()
	for c in classes:
		for s in c.get("skills", {}):
			skills[s] = int(skills.get(s, 0)) + int(c.skills[s])
		for k in c.get("expertises", {}):
			var e: Dictionary = c.expertises[k]
			if exps.has(k):
				exps[k].points = int(exps[k].points) + int(e.points)
			else:
				exps[k] = e.duplicate()
	for s in skills.keys():
		if int(skills[s]) == 0:
			skills.erase(s)
	ch.skills = skills
	ch.expertises = exps
	ch.spirit_core = spirit_core()
	for id in items:
		var nm := str(item(id).get("name", ""))
		if ARMOR.has(nm):
			var a: Dictionary = ARMOR[nm]
			ch.armor_guard = a.guard
			ch.armor_block = a.block
			ch.armor_penalty = {"initiative": a.init, "evasion": a.evasion}
		elif nm.to_lower().contains("greatshield"):
			ch.guard_bonus = 1
			ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)) + 1,
				"evasion": int(ch.armor_penalty.get("evasion", 0)) + 2}
		elif nm.to_lower().begins_with("shield"):
			ch.has_shield = true
	ch.abilities = abilities()
	ch.race_name = race().get("name", "")
	ch.subrace_name = subrace().get("name", "")
	ch.clan_name = str(clan_entry().get("text", "")).split(" - ")[0]
	ch.class_steps = {}
	for c in classes:
		ch.class_steps[c.id] = int(c.steps)
	ch.items = items.duplicate()
	ch.clim = clim_left()
	ch.exp_unspent = class_exp_left()
	ch.ip = ip_left()
	ch.creation = to_dict()
	return ch


func to_dict() -> Dictionary:
	return {"name": name, "race_id": race_id, "subrace_id": subrace_id, "clan": clan,
		"race_main_choice": race_main_choice, "race_sub_choice": race_sub_choice,
		"race_skill": race_skill, "main": main, "sub": sub, "breakthroughs": breakthroughs,
		"classes": classes, "free_skills": free_skills, "free_expertises": free_expertises,
		"items": items, "notes": notes, "ruleset": rd.version}


static func from_dict(d: Dictionary, rules: RulesData = null) -> CharacterBuilder:
	var b := CharacterBuilder.new(rules)
	for k in d:
		if k != "ruleset" and k in b:
			b.set(k, d[k])
	# JSON turns ints into floats; put them back
	for k in b.items:
		b.items[k] = int(b.items[k])
	for c in b.classes:
		c.steps = int(c.steps)
		for k in c.get("skills", {}):
			c.skills[k] = int(c.skills[k])
		for k in c.get("expertises", {}):
			c.expertises[k].points = int(c.expertises[k].points)
	for k in b.free_skills:
		b.free_skills[k] = int(b.free_skills[k])
	for k in b.free_expertises:
		b.free_expertises[k].points = int(b.free_expertises[k].points)
	for k in b.main:
		b.main[k] = int(b.main[k])
	for k in b.sub:
		b.sub[k] = int(b.sub[k])
	return b
