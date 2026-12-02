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
## Per item: {"price": GM-set price} | {"base": itemId of the weapon it is built on} |
## {"variant": index into "2000/4000/10000"-style prices}
var item_meta := {}
## Demon racial bonus: "weapon" (1 common weapon proficiency) or "skill" (+5 in a clan skill)
var demon_bonus := ""
var demon_bonus_skill := ""
## Proficiency picks: source key -> [[names chosen for pick 0], [pick 1], ...]
var prof_choices := {}
## Proficiencies added by hand (for grants the reader can't parse); GM confirms
var manual_profs: Array = []
## Languages typed in for "a language of your choice"
var extra_languages: Array = []
## Choices for each taken breakthrough, same order as `breakthroughs`:
## {"main": stat, "sub": stat, "skills": {skill: pts}, "expertises": {...}, "language": name}
var bt_choices: Array = []
var notes := ""
## Given by the GM after creation (step 7 awards): kept apart from the creation budgets so
## reopening the character in the wizard never loses them.
var awards := {"exp": 0, "ip": 0, "clim": 0, "items": {}}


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


## Classes a race / breakthrough ability starts unlocked: {classId: free levels} (Blue Soul and
## Hydromancer: Hydromancer at level 2; Mercantile: Merchant; Mining Expertise: Miner; Lightning
## Weapon Expert: Flash Star Blade Style), plus the clan's free class.
func free_classes() -> Dictionary:
	var out := {}
	if free_class_id() != "":
		out[free_class_id()] = 1
	var re := RegEx.create_from_string("(?i)start with the (.+?) class unlocked(?: and at level (\\d))?")
	for t in owned_texts():
		for m in re.search_all(str(t)):
			var want := m.get_string(1).to_lower()
			for c in rd.get_list("classes"):
				if str(c.name).to_lower() == want:
					out[str(c.classId)] = maxi(int(out.get(str(c.classId), 0)), int(m.get_string(2)) if m.get_string(2) != "" else 1)
	return out


func is_free_class(id: String) -> bool:
	return free_classes().has(id)


## Ability ids (trueAbilityId) the character has.
func has_true_ability(true_id: String) -> bool:
	for id in abilities():
		var e := rd.by_index(str(id))
		if str(e.get("trueAbilityId", "")) == true_id:
			return true
	return false


# ================================================================ budgets

func breakthrough_exp_spent() -> int:
	var t := 0
	for id in breakthroughs:
		t += maxi(0, leading_int(breakthrough(id).get("cost", "0")))
	return t

func breakthrough_exp_left() -> int:
	return RulesConst.START_BREAKTHROUGH_EXP - breakthrough_exp_spent()


## After creation, EXP the GM awarded pays for more breakthroughs and class steps (campaign).
func breakthrough_overspend() -> int:
	return maxi(0, -breakthrough_exp_left())

func class_overspend() -> int:
	return maxi(0, -class_exp_left())

## Awarded EXP not yet spent on anything past the creation budgets.
func earned_exp_left() -> int:
	return int(awards.get("exp", 0)) - class_overspend() - breakthrough_overspend()


func class_cost(id: String, steps: int) -> Dictionary:
	if steps <= 0:
		return {"exp": 0, "ip": 0}
	var tier := int(class_data(id).get("tier", "1"))
	var fc := free_classes()
	var free_unlock := fc.has(id)
	var free_levels := int(fc.get(id, 0))
	var exp := (0 if free_unlock else RulesConst.CLASS_EXP_PER_TIER * tier) \
		+ maxi(0, steps - maxi(1, free_levels)) * RulesConst.CLASS_STEP_EXP
	if id == "aetherie" and has_true_ability("highly-sensitive-to-magic"):
		exp = maxi(0, exp - 100)      # Highly Sensitive to Magic: 100 EXP less
	return {"exp": exp, "ip": 0 if free_unlock else RulesConst.CLASS_UNLOCK_IP}


func class_exp_budget() -> int:
	return RulesConst.START_CLASS_EXP + ambition_exp() + int(bt_totals().class_exp)   # Slow Starter: -200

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


## Rulebook: Spirit Core = total EXP spent. The creation-only 300 breakthrough EXP doesn't count;
## EXP earned later (awards) does, on classes and on breakthroughs past the 300. Ambition EXP counts
## once: unspent it still adds, spent on classes it's already in the class total.
func spirit_core() -> int:
	var spent := class_exp_spent()
	var amb := ambition_exp()
	var bt_earned := mini(breakthrough_overspend(), maxi(0, int(awards.get("exp", 0)) - class_overspend()))
	return spent + bt_earned + maxi(0, amb - maxi(0, spent - RulesConst.START_CLASS_EXP))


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


## How an item's price is set: "fixed", "base" ("Original Weapon + 3000": built on a weapon you
## pick), "variant" ("2000/4000/10000 Clim": pick one) or "gm" (no price in the rules).
func price_kind(id: String) -> String:
	var cost := str(item(id).get("cost", "")).to_lower()
	if cost.contains("original weapon"):
		return "base"
	if RegEx.create_from_string("^\\s*\\d+(/\\d+)+").search(cost):
		return "variant"
	return "fixed" if leading_int(cost) >= 0 else "gm"


func price_variants(id: String) -> Array:
	var m := RegEx.create_from_string("^\\s*(\\d+(?:/\\d+)+)").search(str(item(id).get("cost", "")))
	return Array(m.get_string(1).split("/")).map(func(x): return int(x)) if m else []


## Price of one of this item, or -1 if it still needs a choice (base weapon / GM price).
func item_price(id: String) -> int:
	var meta: Dictionary = item_meta.get(id, {})
	match price_kind(id):
		"base":
			var base := str(meta.get("base", ""))
			if base == "" or base == id:
				return -1
			var m := RegEx.create_from_string("\\+\\s*(\\d+)").search(str(item(id).get("cost", "")))
			var bp := item_price(base)
			return -1 if bp < 0 else bp + (int(m.get_string(1)) if m else 0)
		"variant":
			var v := price_variants(id)
			return v[clampi(int(meta.get("variant", 0)), 0, v.size() - 1)]
		"gm":
			return int(meta.get("price", -1))
	return leading_int(item(id).get("cost", ""))


func clim_spent() -> int:
	var t := 0
	for id in items:
		t += maxi(0, item_price(id)) * int(items[id])
	return t

## 3000, plus breakthroughs like Rich Parents (+3000), plus Clim earned since (awards: an
## established character spends it on gear here; what's left stays on the sheet).
func clim_budget() -> int:
	return RulesConst.START_CLIM + int(bt_totals().clim) + int(awards.get("clim", 0))

func clim_left() -> int:
	return clim_budget() - clim_spent()

func item_burden(id: String) -> int:
	var bv := str(item(id).get("burden", ""))
	if bv.to_lower().contains("original weapon"):   # built on a weapon: that weapon's burden
		var base := str(item_meta.get(id, {}).get("base", ""))
		return item_burden(base) if base != "" and base != id else 0
	return maxi(0, leading_int(bv))


func burden() -> int:
	var t := 0
	var free_paper := 3 if has_true_ability("preparedness") else 0     # Preparedness: 3 talismans / scrolls
	var medic := has_true_ability("field-medic")
	for id in items:
		var b := item_burden(id)
		if medic and ("medical-kit" in str(id) or "surgery-kit" in str(id) or "medical kit" in str(item(id).get("name", "")).to_lower()):
			b = maxi(0, b - 1)          # Field Medic
		var n := int(items[id])
		if free_paper > 0 and ("talisman" in str(id) or "scroll" in str(id)):
			var f := mini(free_paper, n)
			free_paper -= f
			n -= f
		t += b * n
	return t


## Texts of everything the character has that can change size / burden / proficiency:
## every owned ability plus every breakthrough's own description.
func owned_texts() -> Array:
	var out := []
	for id in abilities():
		out.append(ability_text(rd.by_index(id)))
	for id in breakthroughs:
		out.append(text_of(breakthrough(id), "description"))
	return out


static func ability_text(a: Dictionary) -> String:
	var t := text_of(a, "description")
	for k in ["benefit1", "benefit2", "benefit3", "benefit4"]:
		if text_of(a, k) != "":
			t += "\n" + text_of(a, k)
	return t


## Burden limit: 10, raised by abilities/breakthroughs ("your max burden is increased by 2").
func burden_limit() -> int:
	var lim := BURDEN_LIMIT
	# "your max burden is increased by 2", "Increases your in-combat burden capacity by 1",
	# "Your in-combat Burden capacity is increased by 1"
	var re := RegEx.create_from_string("(?i)(?:max(?:imum)? burden|burden capacity)(?: limit)? (?:is )?increased by (\\d+)|increases your (?:in-combat )?burden capacity by (\\d+)")
	for t in owned_texts():
		for m in re.search_all(t):
			lim += int(m.get_string(1) + m.get_string(2))
	return lim


## Creature size: the sub-race's (or race's) "Size:" line, changed by breakthroughs like
## "you become Large size" / "your size becomes Large".
func size() -> String:
	var sz := "Medium"
	var re := RegEx.create_from_string("Size:\\s*([A-Za-z]+)")
	for src in [race(), subrace()]:
		var m := re.search(text_of(src, "description"))
		if m:
			sz = m.get_string(1)
	sz = {"T": "Tiny", "S": "Small", "M": "Medium", "L": "Large", "H": "Huge"}.get(sz, sz).capitalize()
	var ch := RegEx.create_from_string("(?i)(?:become (tiny|small|medium|large|huge) size|size becomes (tiny|small|medium|large|huge))")
	for id in breakthroughs:
		var m := ch.search(text_of(breakthrough(id), "description"))
		if m:
			sz = (m.get_string(1) + m.get_string(2)).capitalize()
	return sz


# ================================================================ languages

## {"known": [names], "slots": n languages of your choice} from the race's proficiency text.
func language_info() -> Dictionary:
	var t := text_of(race(), "proficiencies")
	var m := RegEx.create_from_string("(?i)write (.+?)\\.").search(t)
	var known := []
	var slots := 0
	if m:
		var clause := m.get_string(1).replace(" as well as ", ",").replace(" and ", ",")
		for tok in clause.split(","):
			var w := tok.strip_edges()
			if w == "":
				continue
			if w.to_lower().contains("dialect"):
				known.append((str(subrace().get("name", "Sub-race")) + " dialect"))
			elif w.to_lower().contains("of your choice"):
				slots += 1
			elif w[0] == w[0].to_upper():
				known.append(w)
	return {"known": known, "slots": slots}


func languages() -> Array:
	var info := language_info()
	var out: Array = info.known.duplicate()
	var typed: Array = extra_languages.duplicate()
	for i in breakthroughs.size():   # Language Training
		if bt_effects(breakthroughs[i]).has("language"):
			typed.append(str(bt_choice(i).get("language", "")))
	for l in typed:
		if str(l).strip_edges() != "" and not out.has(str(l).strip_edges()):
			out.append(str(l).strip_edges())
	return out


# ================================================================ proficiencies

## Every place a proficiency can come from: [{"key", "label", "text"}].
func prof_sources() -> Array:
	var out := []
	var r := race()
	if not r.is_empty():
		var t := text_of(r, "proficiencies")
		if is_demon() and demon_bonus != "weapon":
			t = RegEx.create_from_string("(?i)you also gain proficiency[^.]*\\.").sub(t, "")
		out.append({"key": "race", "label": "%s (race)" % r.name, "text": t})
	if not clan_entry().is_empty():
		out.append({"key": "clan", "label": "Clan %s" % str(clan_entry().text).split(" - ")[0], "text": str(clan_entry().text)})
	for id in abilities():
		var a := rd.by_index(id)
		out.append({"key": "ab:" + str(id), "label": str(a.get("name", id)), "text": ability_text(a)})
	for id in breakthroughs:
		out.append({"key": "bt:" + str(id), "label": "%s (breakthrough)" % breakthrough(id).get("name", id),
			"text": text_of(breakthrough(id), "description")})
	return out.filter(func(s): return "proficien" in s.text.to_lower())


## [{"key", "label", "fixed", "picks", "notes"}] for every source that grants anything.
func prof_grants() -> Array:
	var out := []
	for s in prof_sources():
		var p := Proficiency.parse(rd, s.text)
		if p.fixed.is_empty() and p.picks.is_empty() and p.notes.is_empty():
			continue
		out.append({"key": s.key, "label": s.label, "fixed": p.fixed, "picks": p.picks, "notes": p.notes})
	return out


func prof_choice(key: String, pick: int) -> Array:
	var c: Array = prof_choices.get(key, [])
	return c[pick] if pick < c.size() else []


func set_prof_choice(key: String, pick: int, names: Array) -> void:
	var c: Array = prof_choices.get(key, [])
	while c.size() <= pick:
		c.append([])
	c[pick] = names
	prof_choices[key] = c


func proficiencies() -> Array:
	var out := []
	for g in prof_grants():
		for n in g.fixed:
			if not out.has(n):
				out.append(n)
		for i in g.picks.size():
			for n in prof_choice(g.key, i):
				if g.picks[i].options.has(n) and not out.has(n):
					out.append(n)
	for n in manual_profs:
		if not out.has(n):
			out.append(n)
	return out


func is_proficient(name_: String) -> bool:
	var p := proficiencies()
	if p.has(name_):
		return true
	if name_ == "Gauntlets" and p.has(Proficiency.UNARMED):
		return true   # rulebook: proficient in unarmed attacks = proficient with gauntlets
	return p.has(Proficiency.ALL_MELEE) and Proficiency.groups(rd).common_melee.has(name_)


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
	demon_bonus = ""
	demon_bonus_skill = ""
	extra_languages = []
	prof_choices.erase("race")
	prof_choices.erase("clan")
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
	if breakthrough_exp_left() < 0 and earned_exp_left() < 0:
		e.append("Breakthroughs cost %d EXP; only %d available." % [breakthrough_exp_spent(),
			RulesConst.START_BREAKTHROUGH_EXP + maxi(0, int(awards.get("exp", 0)) - class_overspend())])
	var seen := {}
	for i in breakthroughs.size():
		var id: String = breakthroughs[i]
		var bt := breakthrough(id)
		var nm := str(bt.get("name", id))
		if seen.has(id) and not can_repeat(id):
			e.append("%s can only be taken once." % nm)
		seen[id] = true
		var req := requirement_status(id, i)
		if req.status == "no":
			e.append("%s: %s" % [nm, req.why])
		var fx := bt_effects(id)
		var ch: Dictionary = bt_choice(i)
		if fx.has("main") and str(ch.get("main", "")) == "":
			e.append("%s: choose the main stat." % nm)
		if fx.has("sub") and str(ch.get("sub", "")) == "":
			e.append("%s: choose the sub stat." % nm)
		if fx.has("skill_points"):
			var spent := 0
			for s in ch.get("skills", {}):
				spent += int(ch.skills[s])
			for x in ch.get("expertises", {}).values():
				spent += int(x.points)
			if spent != int(fx.skill_points):
				e.append("%s: spend %d skill point%s (%d spent)." % [nm, fx.skill_points, "" if fx.skill_points == 1 else "s", spent])
		if fx.has("language") and str(ch.get("language", "")).strip_edges() == "":
			e.append("%s: name the language." % nm)
	return e


# ================================================================ breakthrough requirements

## Can this breakthrough be taken more than once ("may take/select this ... multiple times")?
func can_repeat(id: String) -> bool:
	return "multiple times" in text_of(breakthrough(id), "description").to_lower()


## Choices made for the breakthrough at position i of `breakthroughs` (stat, skills, language).
func bt_choice(i: int) -> Dictionary:
	while bt_choices.size() < breakthroughs.size():
		bt_choices.append({})
	return bt_choices[i] if i < bt_choices.size() else {}


func add_breakthrough(id: String) -> void:
	bt_choice(0)   # pad the parallel array
	breakthroughs.append(id)
	bt_choices.append({})


func remove_breakthrough_at(i: int) -> void:
	bt_choice(0)
	breakthroughs.remove_at(i)
	if i < bt_choices.size():
		bt_choices.remove_at(i)


func remove_breakthrough(id: String) -> void:
	var i := breakthroughs.rfind(id)
	if i >= 0:
		remove_breakthrough_at(i)


## Names of every ability the character has (race, clan, sub-race, classes, breakthroughs).
func owned_ability_names() -> Array:
	return abilities().map(func(x): return str(rd.by_index(x).get("name", "")).to_lower())


## {"status": "ok" | "no" | "gm", "why": text}. "ok" = met, "no" = not met (yet),
## "gm" = can't be checked automatically, the GM decides. `index` = the breakthrough's own
## position when it's already taken (so it doesn't count itself).
func requirement_status(id: String, index := -1) -> Dictionary:
	var req := text_of(breakthrough(id), "requirements").replace("�", "'").strip_edges()
	if req == "" or req == "-" or req.to_lower() == "none":
		return {"status": "ok", "why": ""}
	var result := {"status": "ok", "why": ""}
	for raw in RegEx.create_from_string("[^.]+").search_all(req):
		var s := raw.get_string().strip_edges()
		if s == "":
			continue
		var r := _requirement_clause(s, id, index)
		if r.status == "no":
			return r
		if r.status == "gm":
			result = r
	return result


func _requirement_clause(s: String, own_id: String, own_index: int) -> Dictionary:
	var low := s.to_lower()
	if low.contains("character creation"):
		return {"status": "ok", "why": ""}   # we are in character creation
	if low.contains("gm approval"):
		return {"status": "gm", "why": "needs GM approval"}
	if low.contains("only") and low.contains("human") and race_id == "human":
		return {"status": "ok", "why": ""}
	# play-only events ("used at least 3 elixirs", "visited the eidolon", "killed by")
	for p in ["used at least", "visited", "killed by", "dropped below"]:
		if low.contains(p):
			return {"status": "no", "why": "happens during play (%s)" % s}
	# proficiency
	if low.contains("proficient with"):
		var missing := []
		for n in Proficiency.all_names(rd):
			for p in Proficiency.patterns(n):
				if RegEx.create_from_string("\\b%s\\b" % p).search(Proficiency._normalize(s)) and not is_proficient(n) and not missing.has(n):
					missing.append(n)
		return {"status": "no", "why": "needs proficiency with " + ", ".join(missing)} if not missing.is_empty() else {"status": "ok", "why": ""}
	# mastered classes
	if low.contains("mastered") or low.contains("maxed"):
		var named := []
		for cd in rd.get_list("classes"):
			if RegEx.create_from_string("\\b%s\\b" % str(cd.name).to_lower()).search(low):
				named.append(cd)
		# "Animal Summoner" also contains "Summoner": keep only the longest names
		named = named.filter(func(cd): return not named.any(func(o): return o != cd and str(o.name).to_lower().contains(str(cd.name).to_lower())))
		if not named.is_empty():
			var any_of := low.contains("at least 1") or low.contains(" or ")
			var have := named.filter(func(cd): return int(class_entry(cd.classId).get("steps", 0)) >= 8)
			var met := (not have.is_empty()) if any_of else have.size() == named.size()
			return {"status": "ok", "why": ""} if met else {"status": "no", "why": "needs %s mastered" % (" or " if any_of else " and ").join(named.map(func(cd): return cd.name))}
	# spirit core
	var sc := RegEx.create_from_string("(\\d+)\\+?\\s*spirit core").search(low)
	if sc:
		return {"status": "ok", "why": ""} if spirit_core() >= int(sc.get_string(1)) else {"status": "no", "why": "needs %s+ Spirit Core" % sc.get_string(1)}
	# race / sub-race
	var who := race_requirement_mismatch(s)
	if who != "":
		return {"status": "no", "why": "needs %s" % who}
	if _names_a_race(s):
		return {"status": "gm", "why": s} if low.contains("male") else {"status": "ok", "why": ""}
	# another breakthrough or an ability
	if low.contains("have"):
		var found := false
		var met := false
		var best := ""
		for b in rd.get_list("breakthroughs"):
			var bn := str(b.name).to_lower().split(" (")[0]
			# "the Wide Circuits breakthrough" means "Wide Circuits I"
			for cand in [bn, bn.trim_suffix(" i")]:
				var at := low.find(cand)
				var ends_word: bool = at >= 0 and (at + cand.length() >= low.length() or not low[at + cand.length()].is_valid_identifier())
				if cand.length() > 3 and ends_word and cand.length() > best.length():
					best = cand
		if best != "":
			found = true
			for i in breakthroughs.size():
				if i != own_index and str(breakthrough(breakthroughs[i]).get("name", "")).to_lower().split(" (")[0].begins_with(best):
					met = true
		var owned := owned_ability_names()
		for a in owned:
			if a.length() > 3 and low.contains(a):
				found = true
				met = true
		if not found:
			for a in rd.get_list("abilities"):
				var an := str(a.name).to_lower()
				if an.length() > 4 and low.contains(an):
					found = true
		if found:
			return {"status": "ok", "why": ""} if met else {"status": "no", "why": "needs " + s.trim_prefix("Must have ").trim_prefix("must have ")}
	if low.contains("summoner"):
		var summ := classes.any(func(c): return str(class_data(c.id).get("name", "")).to_lower().contains("summoner"))
		return {"status": "ok", "why": ""} if summ else {"status": "no", "why": "needs a summoner class"}
	return {"status": "gm", "why": s}


func _names_a_race(s: String) -> bool:
	var low := s.to_lower()
	for r in rd.get_list("primary_races"):
		if RegEx.create_from_string("\\b%s" % str(r.name).to_lower()).search(low):
			return true
	for a in rd.get_list("ancestries"):
		if low.contains(str(a.name).to_lower()):
			return true
	return false


# ================================================================ breakthrough effects

## What a breakthrough changes at creation, read from its description:
## {"clim": n, "class_exp": -n, "mana": n, "initiative": n, "speed": n, "main": [stats],
##  "sub": [stats], "skill_points": n, "language": true}
func bt_effects(id: String) -> Dictionary:
	var t := text_of(breakthrough(id), "description")
	var low := t.to_lower()
	var fx := {}
	var m := RegEx.create_from_string("additional (\\d[\\d,]*) clim").search(low)
	if m:
		fx.clim = int(m.get_string(1).replace(",", ""))
	m = RegEx.create_from_string("receive (\\d+) less exp at character creation").search(low)
	if m:
		fx.class_exp = -int(m.get_string(1))
	m = RegEx.create_from_string("maximum mana (?:increases|is increased) by (\\d+)").search(low)
	if m:
		fx.mana = int(m.get_string(1))
	m = RegEx.create_from_string("\\+(\\d+) to your initiative").search(low)
	if m:
		fx.initiative = int(m.get_string(1))
	m = RegEx.create_from_string("base movement speed increases by (\\d+) ?ft").search(low)
	if m:
		fx.speed = int(m.get_string(1))
	if low.contains("+1 to any primary stat") or RegEx.create_from_string("\\+1 bonus to (focus|power|agility|toughness)").search(low):
		fx.main = RulesConst.MAIN_STATS.duplicate()
	if low.contains("+1 to any secondary stat") or RegEx.create_from_string("\\+1 bonus to (fitness|cunning|reason|awareness|presence)").search(low):
		fx.sub = RulesConst.SUB_STATS.duplicate()
	m = RegEx.create_from_string("(\\d+|a single) skill points?").search(low)
	if m:
		fx.skill_points = 1 if m.get_string(1) == "a single" else int(m.get_string(1))
	if low.contains("learn a language"):
		fx.language = true
	return fx


## Sum of all taken breakthroughs' numeric effects.
func bt_totals() -> Dictionary:
	var tot := {"clim": 0, "class_exp": 0, "mana": 0, "initiative": 0, "speed": 0}
	for id in breakthroughs:
		var fx := bt_effects(id)
		for k in tot:
			tot[k] += int(fx.get(k, 0))
	return tot


## If a requirement says "must be a <race or sub-race>" and this character is none of the ones
## named, returns the names ("a Spiderfolk"); otherwise "". Other requirements are left to the GM.
func race_requirement_mismatch(req: String) -> String:
	# any race named in the requirement counts ("Must be a Lamia", "Cowfolk only",
	# "Must choose Human race"); if a sub-race is named, that exact sub-race is needed
	# ("Must be a Raijin Youkai" needs a Raijin, not just any Youkai)
	var low := req.to_lower()
	var subs := []
	for a in rd.get_list("ancestries"):
		if low.contains(str(a.name).to_lower()):
			subs.append(str(a.name))
	var prims := []
	for r in rd.get_list("primary_races"):
		if RegEx.create_from_string("\\b%s" % str(r.name).to_lower()).search(low):
			prims.append(str(r.name))
	if not subs.is_empty():
		var mine_sub := str(subrace().get("name", "")).to_lower()
		for n in subs:
			if n.to_lower() == mine_sub:
				return ""
		return "a " + " or ".join(subs)
	if not prims.is_empty():
		var mine_race := str(race().get("name", "")).to_lower()
		for n in prims:
			if n.to_lower() == mine_race:
				return ""
		return "a " + " or ".join(prims)
	return ""


func class_errors() -> Array[String]:
	var e: Array[String] = []
	if class_exp_left() < 0 and earned_exp_left() < 0:
		e.append("Classes cost %d EXP; only %d available." % [class_exp_spent(),
			class_exp_budget() + maxi(0, int(awards.get("exp", 0)) - breakthrough_overspend())])
	if ip_left() + int(awards.get("ip", 0)) < 0:
		e.append("Unlocking %d classes needs more than 3 Interlude Points." % classes.size())
	for c in classes:
		var cd := class_data(c.id)
		if not c.req_ok and not is_free_class(c.id) and not (c.id == "aetherie" and has_true_ability("highly-sensitive-to-magic")):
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


func proficiency_errors() -> Array[String]:
	var e: Array[String] = []
	if is_demon() and demon_bonus == "":
		e.append("Demon: choose a weapon proficiency or +5 skill points in a clan skill.")
	if is_demon() and demon_bonus == "skill" and not RulesConst.SKILLS.has(demon_bonus_skill):
		e.append("Demon: choose the skill for the +5 clan skill points.")
	for g in prof_grants():
		for i in g.picks.size():
			var p: Dictionary = g.picks[i]
			var got := prof_choice(g.key, i).filter(func(n): return p.options.has(n)).size()
			if got != int(p.count):
				e.append("%s: choose %d %s (%d chosen)." % [g.label, p.count, p.label if p.label != "choice" else "option", got])
	var info := language_info()
	var typed := extra_languages.filter(func(l): return str(l).strip_edges() != "").size()
	if typed < int(info.slots):
		e.append("Choose %d more language%s." % [info.slots - typed, "" if info.slots - typed == 1 else "s"])
	return e


func equipment_errors() -> Array[String]:
	var e: Array[String] = []
	if clim_left() < 0:
		e.append("Items cost %d Clim; only %d available." % [clim_spent(), clim_budget()])
	if burden() > burden_limit():
		e.append("Burden %d is over your limit of %d (you'd be Rooted)." % [burden(), burden_limit()])
	var armors := items.keys().filter(func(i): return ARMOR.has(item(i).get("name", "")))
	if armors.size() > 1:
		e.append("Only one armour can be worn.")
	for id in items:
		if item_price(id) < 0:
			var why := "pick the weapon it's built on" if price_kind(id) == "base" else "enter the price your GM sets"
			e.append("%s: %s." % [item(id).get("name", id), why])
	return e


## The proficiency an owned item needs; an item built on a weapon needs that weapon's.
func item_needs(id: String) -> String:
	if price_kind(id) == "base":
		var base := str(item_meta.get(id, {}).get("base", ""))
		return Proficiency.needed_for_item(rd, item(base)) if base != "" else ""
	return Proficiency.needed_for_item(rd, item(id))


## Things that are allowed but worth knowing (shown in amber, don't block saving as complete).
func equipment_warnings() -> Array[String]:
	var w: Array[String] = []
	for id in items:
		var need := item_needs(id)
		if need == "" or is_proficient(need):
			continue
		if need in Proficiency.ARMOR:
			w.append("Not proficient with %s: 1 less Guard and 1 more Evasion penalty." % need)
		else:
			w.append("Not proficient with %s: %s counts as an improvised weapon." % [need, item(id).get("name", id)])
	return w


func all_errors() -> Dictionary:
	return {"race": race_errors(), "stats": stat_errors(), "breakthroughs": breakthrough_errors(),
		"classes": class_errors(), "proficiencies": proficiency_errors(), "skills": skill_errors(),
		"equipment": equipment_errors(),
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
	for i in breakthroughs.size():   # Primary / Secondary / Universal Training
		var bc: Dictionary = bt_choice(i)
		for k in ["main", "sub"]:
			if str(bc.get(k, "")) != "":
				bonus[bc[k]] = int(bonus.get(bc[k], 0)) + 1
	ch.stat_bonus = bonus
	var tot := bt_totals()
	ch.extra = {"mana": tot.mana, "initiative": tot.initiative, "speed": tot.speed}
	var skills := free_skills.duplicate()
	for i in breakthroughs.size():   # Skill Training / Universal Training points
		var bc: Dictionary = bt_choice(i)
		for s in bc.get("skills", {}):
			skills[s] = int(skills.get(s, 0)) + int(bc.skills[s])
	if race_skill != "":
		skills[race_skill] = int(skills.get(race_skill, 0)) + 5
	if is_demon() and demon_bonus == "skill" and RulesConst.SKILLS.has(demon_bonus_skill):
		skills[demon_bonus_skill] = int(skills.get(demon_bonus_skill, 0)) + 5
	var exps := {}
	for k in free_expertises:
		exps[k] = free_expertises[k].duplicate()
	for i in breakthroughs.size():
		var bce: Dictionary = bt_choice(i).get("expertises", {})
		for k in bce:
			if exps.has(k):
				exps[k].points = int(exps[k].points) + int(bce[k].points)
			else:
				exps[k] = bce[k].duplicate()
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
	var profs := proficiencies()
	var has_all_melee := profs.has(Proficiency.ALL_MELEE)
	# Not proficient with armour / shield: 1 less Guard, 1 more Evasion penalty (rulebook).
	for id in items:
		var nm := str(item(id).get("name", ""))
		var need := Proficiency.needed_for_item(rd, item(id))
		var unskilled := need != "" and not profs.has(need)
		if ARMOR.has(nm):
			var a: Dictionary = ARMOR[nm]
			ch.armor_guard = maxi(0, a.guard - (1 if unskilled else 0))
			ch.armor_block = a.block
			ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)) + a.init,
				"evasion": int(ch.armor_penalty.get("evasion", 0)) + a.evasion + (1 if unskilled else 0)}
		elif Proficiency.is_greatshield(nm):
			ch.guard_bonus = 0 if unskilled else 1
			ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)) + 1,
				"evasion": int(ch.armor_penalty.get("evasion", 0)) + 2 + (1 if unskilled else 0)}
		elif nm.to_lower().begins_with("shield"):
			ch.has_shield = true
			if unskilled:
				ch.shield_block = RulesConst.SHIELD_BLOCK_BONUS - 1   # +3 instead of +4 when Blocking
				ch.armor_penalty = {"initiative": int(ch.armor_penalty.get("initiative", 0)),
					"evasion": int(ch.armor_penalty.get("evasion", 0)) + 1}
	ch.proficiencies = profs
	ch.languages = languages()
	ch.size = size()
	ch.burden_limit = burden_limit()
	ch.abilities = abilities()
	ch.race_name = race().get("name", "")
	ch.subrace_name = subrace().get("name", "")
	ch.clan_name = str(clan_entry().get("text", "")).split(" - ")[0]
	ch.class_steps = {}
	for c in classes:
		ch.class_steps[c.id] = int(c.steps)
	for fid in free_classes():
		# a class an ability starts at level N (Blue Soul: Hydromancer 2) counts even if not bought
		if int(ch.class_steps.get(fid, 0)) < int(free_classes()[fid]) and fid != free_class_id():
			ch.class_steps[fid] = int(free_classes()[fid])
	# Expertise Study: 5 expertise points in its crafts
	for st in [["expertise-study--blacksmithing-", "Blacksmithing", 3], ["expertise-study--artificing-", "Artificing", 3],
			["expertise-study--armorsmithing-", "Armorsmithing", 2], ["expertise-study--carpentry-", "Carpentry", 3]]:
		if has_true_ability(str(st[0])):
			for i in int(st[2]):
				ch.expertises["%s: Expertise Study %d" % [st[1], i + 1]] = {"skill": st[1], "points": 5}
	ch.items = items.duplicate()
	for k in awards.get("items", {}):
		ch.items[k] = int(ch.items.get(k, 0)) + int(awards.items[k])
		if int(ch.items[k]) <= 0:
			ch.items.erase(k)
	ch.clim = clim_left()             # awarded Clim is in the budget already
	ch.exp_unspent = class_exp_left() + int(awards.get("exp", 0)) - breakthrough_overspend()
	ch.ip = ip_left() + int(awards.get("ip", 0))
	ch.creation = to_dict()
	return ch


func to_dict() -> Dictionary:
	return {"name": name, "race_id": race_id, "subrace_id": subrace_id, "clan": clan,
		"race_main_choice": race_main_choice, "race_sub_choice": race_sub_choice,
		"race_skill": race_skill, "main": main, "sub": sub, "breakthroughs": breakthroughs,
		"classes": classes, "free_skills": free_skills, "free_expertises": free_expertises,
		"items": items, "item_meta": item_meta, "demon_bonus": demon_bonus,
		"demon_bonus_skill": demon_bonus_skill, "prof_choices": prof_choices,
		"manual_profs": manual_profs, "extra_languages": extra_languages, "bt_choices": bt_choices,
		"notes": notes, "awards": awards, "ruleset": rd.version}


static func from_dict(src: Dictionary, rules: RulesData = null) -> CharacterBuilder:
	var b := CharacterBuilder.new(rules)
	var d := src.duplicate(true)      # never share lists with the sheet it came from
	for k in d:
		if k != "ruleset" and k in b:
			b.set(k, d[k])
	# JSON turns ints into floats; put them back
	for k in b.items:
		b.items[k] = int(b.items[k])
	for bc in b.bt_choices:
		for k in bc.get("skills", {}):
			bc.skills[k] = int(bc.skills[k])
		for k in bc.get("expertises", {}):
			bc.expertises[k].points = int(bc.expertises[k].points)
	for k in b.item_meta:
		for f in ["price", "variant"]:
			if b.item_meta[k].has(f):
				b.item_meta[k][f] = int(b.item_meta[k][f])
	for c in b.classes:
		c.steps = int(c.steps)
		for k in c.get("skills", {}):
			c.skills[k] = int(c.skills[k])
		for k in c.get("expertises", {}):
			c.expertises[k].points = int(c.expertises[k].points)
	for k in ["exp", "ip", "clim"]:
		b.awards[k] = int(b.awards.get(k, 0))
	var ai: Dictionary = b.awards.get("items", {})
	for k in ai:
		ai[k] = int(ai[k])
	b.awards.items = ai
	for k in b.free_skills:
		b.free_skills[k] = int(b.free_skills[k])
	for k in b.free_expertises:
		b.free_expertises[k].points = int(b.free_expertises[k].points)
	for k in b.main:
		b.main[k] = int(b.main[k])
	for k in b.sub:
		b.sub[k] = int(b.sub[k])
	return b
