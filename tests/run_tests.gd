extends SceneTree
## Headless rules tests. Run:
##   Godot_v4.7.2-stable_win64_console.exe --headless --path D:/AI/angels-table --script res://tests/run_tests.gd
## Expected numbers are worked out by hand from rulebook 0.13.3.

var passed := 0
var failed := 0


func check(cond: bool, label: String) -> void:
	if cond:
		passed += 1
	else:
		failed += 1
		print("FAIL: ", label)


func eq(got, want, label: String) -> void:
	check(got == want, "%s (got %s, want %s)" % [label, got, want])


func _initialize() -> void:
	for m in get_method_list():
		if m.name.begins_with("test_"):
			call(m.name)
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed else 0)


## Power 5, Focus 4, Agility 4, Toughness 3 / Fitness 5, Cunning 4, Reason 3, Awareness 2, Presence 1.
func sample() -> Character:
	var c := Character.new()
	c.main = {"power": 5, "focus": 4, "agility": 4, "toughness": 3}
	c.sub = {"fitness": 5, "cunning": 4, "reason": 3, "awareness": 2, "presence": 1}
	c.skills = {"Survival": 3}
	c.expertises = {"Survival: Forests": {"skill": "Survival", "points": 2},
		"Survival: Snow": {"skill": "Survival", "points": 1}}
	c.armor_guard = 2
	return c


func test_derived_stats() -> void:
	var c := sample()
	eq(c.max_hp(), 50, "HP = 20 + 10 x Toughness")
	eq(c.max_mana(), 11, "Mana = 6 + Power")
	eq(c.max_rp(), 6, "RP = 2 + Agility")
	eq(c.max_ap(), 4, "AP = 4")
	eq(c.evasion(), 11, "Evasion = 7 + Agility")
	eq(c.potency(), 15, "Potency = 11 + Focus")
	eq(c.save_bonus(), 3, "Save bonus = Toughness")
	eq(c.initiative(), 4, "Initiative = Agility")
	eq(c.speed(), 20, "Speed 20")
	eq(c.guard(), 5, "Guard = armour + Toughness")
	eq(c.block_guard(), 6, "Block Guard = 2 x Toughness + armour block")
	c.has_shield = true
	eq(c.block_guard(), 10, "shield +4 while Blocking")
	eq(c.guard(), 5, "shield gives nothing when not Blocking")
	c.stat_bonus = {"toughness": 1}
	eq(c.max_hp(), 60, "stat bonus feeds derived stats")


func test_grunt() -> void:
	var c := sample()
	c.is_grunt = true
	eq(c.max_ap(), 2, "grunt AP 2")
	eq(c.max_rp(), 1, "grunt RP 1")


func test_skills() -> void:
	var c := sample()
	eq(c.skill_total("Survival"), 9, "Awareness 2 + Survival 3 + best expertise (2 pts = +4)")
	eq(c.skill_total("Survival", "Survival: Snow"), 7, "named expertise: 2 + 3 + 2")
	eq(c.skill_total("Athletics"), 5, "untrained skill = sub stat")
	eq(c.skill_total("Perception"), 2, "expertise in another skill doesn't apply")
	c.skill_bonus = {"Survival": 5}
	eq(c.skill_total("Survival"), 14, "uncapped bonus added")


func test_skill_caps() -> void:
	var c := sample()
	eq(c.skill_cap(), 15, "cap 15")
	c.spirit_core = 5000
	eq(c.skill_cap(), 20, "cap 20 at 5k spirit core")
	c.spirit_core = 10000
	check(c.skill_cap() > 1000, "no cap at Skybound")


func test_creation_validation() -> void:
	var c := sample()
	eq(c.creation_errors().size(), 0, "valid sample has no errors")
	c.main.power = 4
	check(c.creation_errors().size() == 1, "main stats off-array caught")
	c = sample()
	c.sub = {"fitness": 5, "cunning": 5, "reason": 3, "awareness": 2, "presence": 1}
	check(c.creation_errors().size() == 1, "sub stats off-array caught")
	c = sample()
	c.skills = {"Survival": 8}
	check(c.creation_errors().size() == 1, "11 skill points caught")
	c = sample()
	c.skills = {"Sword Juggling": 1}
	check(not c.creation_errors().is_empty(), "unknown skill caught")


func test_save_and_load_sheet() -> void:
	var c := sample()
	var back := Character.from_dict(JSON.parse_string(JSON.stringify(c.to_dict())))
	eq(back.max_hp(), 50, "sheet survives JSON round trip")
	eq(back.skill_total("Survival"), 9, "skills survive JSON round trip")


func test_dice_parse() -> void:
	var p := Dice.parse("2d4+3")
	eq(p.terms.size(), 1, "2d4+3 one dice term")
	eq(p.flat, 3, "2d4+3 flat 3")
	eq(Dice.parse("4d6 + 6").terms[0].sides, 6, "spaces allowed")
	eq(Dice.parse("d8").terms[0].count, 1, "d8 = 1d8")
	eq(Dice.parse("2d4-1").flat, -1, "negative flat")
	eq(Dice.parse("1d4+1d12+2").terms.size(), 2, "two dice terms")
	check(Dice.parse("abc").is_empty(), "garbage rejected")
	check(Dice.parse("2d4+").is_empty(), "dangling + rejected")
	eq(Dice.max_expr("2d4+5"), 13, "max of 2d4+5")
	eq(Dice.max_expr("5d6+10"), 40, "max of 5d6+10")


func test_dice_rolls() -> void:
	var a := Dice.new(42)
	var b := Dice.new(42)
	var same := true
	for i in 50:
		if a.d20() != b.d20():
			same = false
	check(same, "same seed gives same rolls")
	var d := Dice.new(7)
	var lo := 99
	var hi := 0
	var sum := 0
	for i in 20000:
		var r := d.roll_expr("2d10")
		lo = mini(lo, r.total)
		hi = maxi(hi, r.total)
		sum += r.total
	eq(lo, 2, "2d10 min 2")
	eq(hi, 20, "2d10 max 20")
	check(absf(sum / 20000.0 - 11.0) < 0.15, "2d10 average ~11")
	var r2 := d.roll_expr("2d4+3")
	eq(r2.rolls.size(), 2, "roll log keeps each die")
	eq(r2.total, r2.rolls[0] + r2.rolls[1] + 3, "total = dice + flat")


func test_difficulty_names() -> void:
	eq(Checks.difficulty_name(10), "Initiate", "10 Initiate")
	eq(Checks.difficulty_name(17), "Professional", "17 Professional")
	eq(Checks.difficulty_name(30), "Master", "30 Master")
	eq(Checks.difficulty_name(5), "", "below 10 unnamed")


func test_skill_check_and_save() -> void:
	var c := sample()
	var d := Dice.new(3)
	for i in 300:
		var r := Checks.skill_check(d, c, "Survival", 15)
		check(r.total == r.d20 + 9 and r.success == (r.total >= 15), "skill check math")
		var s := Checks.save(d, c, 15)
		check(s.total == s.rolls[0] + s.rolls[1] + 3 and s.success == (s.total >= 15), "save math")
		var p := Checks.pressured_task_roll(d, c, "Survival", 40)
		check(p.hp_after == maxi(0, 40 - p.total), "pressured task subtracts total")
		var ini := Checks.initiative_roll(d, c, true)
		check(ini.total == ini.d4 + 4 + 1 and ini.d4 >= 1 and ini.d4 <= 4, "initiative 1d4 + Agility + 1")
	var slow := sample()
	slow.stat_bonus = {"agility": -9}
	eq(Checks.initiative_roll(d, slow).total, 0, "initiative never below 0")


func test_guard() -> void:
	eq(Checks.apply_guard(10, 5), 5, "guard subtracts")
	eq(Checks.apply_guard(3, 5), 1, "minimum 1 without Block")
	eq(Checks.apply_guard(3, 6, {"blocked": true}), 0, "Block can reduce to 0")
	eq(Checks.apply_guard(10, 5, {"full_pierce": true}), 10, "full pierce ignores guard")
	eq(Checks.apply_guard(10, 5, {"half_pierce": true}), 10, "half pierce ignores guard")
	eq(Checks.apply_guard(10, 5, {"half_pierce": true, "dodged": true}), 5, "half pierce vs Dodge")
	eq(Checks.apply_guard(10, 5, {"half_pierce": true, "blocked": true}), 5, "half pierce vs Block")
	eq(Checks.apply_guard(10, 5, {"pinpoint": 4}), 9, "pinpoint ignores guard = Focus")
	eq(Checks.apply_guard(10, 5, {"pinpoint": 7}), 10, "pinpoint can't push guard below 0")
	eq(Checks.apply_guard(3, 5, {"reduction": 3}), 0, "reduction after guard can reach 0")
	eq(Checks.apply_guard(7, 50, {"true_damage": true}), 7, "true damage ignores guard")


func test_temp_hp() -> void:
	eq(Checks.take_damage(50, 5, 8), {"hp": 47, "temp_hp": 0, "downed": false}, "temp HP first")
	eq(Checks.take_damage(50, 5, 8, true), {"hp": 42, "temp_hp": 5, "downed": false}, "true damage skips temp HP")
	eq(Checks.take_damage(5, 0, 5).downed, true, "0 HP = downed")


func test_attacks() -> void:
	var atk := sample()     # Focus 4, Power 5
	var dfn := sample()     # Evasion 11, Guard 5, Block Guard 6
	eq(Checks.basic_damage_expr(atk, Checks.LIGHT), "2d4+5", "light 2d4 + Power")
	eq(Checks.basic_damage_expr(atk, Checks.HEAVY), "4d6+10", "heavy 4d6 + 2 x Power")
	eq(Checks.basic_damage_expr(atk, Checks.HEAVY, true), "5d6+10", "two-handed heavy 5d6")
	eq(Checks.basic_damage_expr(atk, Checks.PRECISE), "2d4+5", "precise 2d4 + Power")

	var r := Checks.resolve_attack(atk, dfn, Checks.PRECISE, 3, 9, "2d4+5")
	eq(r.accuracy, 11, "precise = d20 + 2 x Focus")
	check(r.hit, "meeting Evasion hits")
	eq(r.damage, 8, "precise Pinpoint 4 vs Guard 5: 9 - 1")
	r = Checks.resolve_attack(atk, dfn, Checks.PRECISE, 2, 9, "2d4+5")
	check(not r.hit and r.damage == 0, "below Evasion misses")

	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 6, 9, "2d4+5", "none", "low")
	eq(r.evasion, 15, "low cover +4 Evasion")
	check(not r.hit, "10 vs 15 misses")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 15, 9, "2d4+5", "none", "high")
	eq([r.evasion, r.guard], [17, 6], "high cover +6 Evasion, +1 Guard")

	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 20, 6, "2d4+5", "dodge")
	eq(r.evasion, 24, "Dodge = Evasion + 13")
	check(r.hit and r.crit, "natural 20 that hits is a crit")
	eq(r.raw_damage, 13, "crit = max damage")
	eq(r.damage, 8, "crit half-pierce doesn't ignore Guard vs Dodge")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 19, 6, "2d4+5", "dodge")
	check(not r.hit, "23 vs Dodge 24 misses")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 20, 6, "2d4+5")
	eq(r.damage, 13, "crit with no reaction ignores Guard")

	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 1, 5, "2d4+5", "block")
	check(r.hit and not r.crit, "Block always hits, no crit")
	eq(r.damage, 0, "Block Guard 6 vs 5 -> 0")
	r = Checks.resolve_attack(atk, dfn, Checks.LIGHT, 20, 5, "2d4+5", "block")
	check(not r.crit and r.damage == 0, "natural 20 against Block is not a crit")


func test_rules_data() -> void:
	var rd := RulesData.open()
	eq(rd.version, "0.13.3", "latest imported version")
	eq(rd.get_list("classes").size(), 188, "188 classes")
	eq(rd.get_list("abilities").size(), 973, "973 abilities")
	var abj := rd.find("classes", "classId", "abjurer")
	check(not abj.is_empty(), "find Abjurer")
	var key := rd.by_index(abj.keyAbility)
	check(key.get("name", "") != "", "Abjurer key ability resolves: %s" % key.get("name", "?"))
	var acolyte := rd.find("monsters", "monsterId", "acolyte")
	eq(str(acolyte.get("hp")), "30", "Acolyte HP 30")
	var actions := rd.by_index(acolyte.activeActions)
	check(not actions.is_empty(), "Acolyte action list resolves")
	eq(rd.get_list("keywords").size(), 92, "92 keywords")
