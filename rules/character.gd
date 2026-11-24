class_name Character
extends RefCounted
## A character sheet. Stats and skill points are stored; everything derived is computed here and
## never stored, so a rules patch or an equipment change can't leave stale numbers behind.

var name := ""
var ruleset := ""
var main := {"power": 0, "focus": 0, "agility": 0, "toughness": 0}
var sub := {"fitness": 0, "cunning": 0, "reason": 0, "awareness": 0, "presence": 0}
## Flat bonuses from race, class passives (Heart/Soul), items. {"power": 1, ...}
var stat_bonus := {}
## Points put into main skills: {"Survival": 3}
var skills := {}
## Points put into expertises: {"Survival: Forests": {"skill": "Survival", "points": 2}}
var expertises := {}
## Bonuses to skills that ignore the cap (race grants, items): {"Magic": 5}
var skill_bonus := {}
var spirit_core := 0          # total EXP spent
var armor_guard := 0          # Equipment value added to Guard
var armor_block := 0          # Armour block value used by Block
var has_shield := false       # normal shield: +4 Guard only while Blocking
var guard_bonus := 0          # greatshields and other always-on Guard
var is_grunt := false


func stat(n: String) -> int:
	var base: int = main.get(n, sub.get(n, 0))
	return base + int(stat_bonus.get(n, 0))


# ---- derived stats ----
func max_hp() -> int:
	return RulesConst.BASE_HP + RulesConst.HP_PER_TOUGHNESS * stat("toughness")

func max_mana() -> int:
	return RulesConst.BASE_MANA + stat("power")

func max_rp() -> int:
	return RulesConst.GRUNT_RP if is_grunt else RulesConst.BASE_RP + stat("agility")

func max_ap() -> int:
	return RulesConst.GRUNT_AP if is_grunt else RulesConst.MAX_AP

func evasion() -> int:
	return RulesConst.BASE_EVASION + stat("agility")

func guard() -> int:
	return armor_guard + guard_bonus + stat("toughness")

func block_guard() -> int:
	return 2 * stat("toughness") + armor_block + guard_bonus \
		+ (RulesConst.SHIELD_BLOCK_BONUS if has_shield else 0)

## Initiative bonus (Agility; armour penalties can make it negative). The rolled initiative is
## clamped at 0 in Checks.initiative_roll, as the rulebook says initiative can't go below 0.
func initiative() -> int:
	return stat("agility")

func potency() -> int:
	return RulesConst.BASE_POTENCY + stat("focus")

func save_bonus() -> int:
	return stat("toughness")

func speed() -> int:
	return RulesConst.BASE_SPEED


# ---- skills ----
func skill_cap() -> int:
	if spirit_core >= RulesConst.SKYBOUND_AT:
		return 1 << 30
	if spirit_core >= RulesConst.SKILL_CAP_RAISE_AT:
		return RulesConst.SKILL_CAP + RulesConst.SKILL_CAP_RAISE
	return RulesConst.SKILL_CAP


## Best expertise bonus that applies to a roll with `skill`. If `expertise` is given, only that
## one is considered (the player says which specialty they are using).
func expertise_bonus(skill: String, expertise := "") -> int:
	var best := 0
	for key in expertises:
		var e: Dictionary = expertises[key]
		if e.skill != skill or (expertise != "" and key != expertise):
			continue
		best = maxi(best, int(e.points) * RulesConst.EXPERTISE_MULT)
	return best


## d20 is added by the caller: sub stat + main skill + best expertise + uncapped bonuses.
func skill_total(skill: String, expertise := "") -> int:
	assert(RulesConst.SKILLS.has(skill), "unknown skill: %s" % skill)
	return stat(RulesConst.SKILLS[skill]) + int(skills.get(skill, 0)) \
		+ expertise_bonus(skill, expertise) + int(skill_bonus.get(skill, 0))


# ---- validation ----
static func is_array_assignment(values: Array, required: Array) -> bool:
	var a := values.duplicate()
	var b := required.duplicate()
	a.sort()
	b.sort()
	return a == b


## Problems with the base stats and skill points of a new character. Empty = valid.
func creation_errors() -> Array[String]:
	var errs: Array[String] = []
	if not is_array_assignment(RulesConst.MAIN_STATS.map(func(k): return main.get(k, 0)),
			RulesConst.MAIN_ARRAY):
		errs.append("main stats must use the array 5, 4, 4, 3")
	if not is_array_assignment(RulesConst.SUB_STATS.map(func(k): return sub.get(k, 0)),
			RulesConst.SUB_ARRAY):
		errs.append("sub stats must use the array 5, 4, 3, 2, 1")
	var spent := 0
	for s in skills:
		if not RulesConst.SKILLS.has(s):
			errs.append("unknown skill: %s" % s)
		spent += int(skills[s])
		if int(skills[s]) > skill_cap():
			errs.append("%s is over the skill cap" % s)
	for key in expertises:
		var e: Dictionary = expertises[key]
		if not RulesConst.SKILLS.has(e.skill):
			errs.append("expertise %s has unknown skill %s" % [key, e.skill])
		spent += int(e.points)
		if int(e.points) * RulesConst.EXPERTISE_MULT > skill_cap():
			errs.append("expertise %s is over the cap" % key)
	if spent > RulesConst.START_SKILL_POINTS:
		errs.append("%d skill points spent, only %d allowed" % [spent, RulesConst.START_SKILL_POINTS])
	return errs


func to_dict() -> Dictionary:
	return {"name": name, "ruleset": ruleset, "main": main, "sub": sub, "stat_bonus": stat_bonus,
		"skills": skills, "expertises": expertises, "skill_bonus": skill_bonus,
		"spirit_core": spirit_core, "armor_guard": armor_guard, "armor_block": armor_block,
		"has_shield": has_shield, "guard_bonus": guard_bonus, "is_grunt": is_grunt}


static func from_dict(d: Dictionary) -> Character:
	var c := Character.new()
	for k in d:
		if k in c:
			c.set(k, d[k])
	return c
