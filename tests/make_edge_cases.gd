extends SceneTree
## Builds the 15 edge-case characters (combinations where rules are most likely to clash) through
## the real CharacterBuilder, prints every validation error, and saves each sheet to
## tests/edge_cases/<id>.json (also copied into build/characters/edge-cases/ for the exe).
## Run: godot --headless --path . --script res://tests/make_edge_cases.gd

const SPECS := [
	{"id": "strand", "name": "Strand", "race": "chimera", "sub": "spiderfolk", "role": "fighter", "exp": 1000,
		"bts": [["arachne--spiderfolk-", {}], ["fast-movement--centaur-", {}]],
		"classes": [["cavalier", 8], ["lancer", 4]], "items": ["polearm--two-handed-"],
		"why": "Arachne: Large body that counts as mounted; Cavalier mastered into Lancer; Fast Movement says Centaur OR Arachne."},
	{"id": "thimble", "name": "Thimble", "race": "fae", "sub": "pixie", "role": "fighter", "exp": 0,
		"bts": [], "classes": [["fighter", 6]], "items": ["armor--heavy-", "heavy-blade--two-handed-"],
		"why": "A Tiny pixie in heavy armour with a two-handed heavy blade: size vs gear, burden limit, squeezing."},
	{"id": "vesper", "name": "Brother Vesper", "race": "human", "role": "healer", "exp": 500,
		"bts": [["curse-of-vampirism", {}], ["divine-s-chosen", {"divine": "Kari"}]], "classes": [["acolyte", 8], ["vampire", 3]],
		"why": "A vampire priest of Kari: holy healing vs a holy-weak body; Acolyte's human route plus the Vampire curse."},
	{"id": "hal", "name": "Headless Hal", "race": "fae", "sub": "dullahan", "role": "fighter", "exp": 300,
		"bts": [], "classes": [["fighter", 8]], "items": ["shield"],
		"why": "Dullahan carries its head: hands, sight and a shield all at once."},
	{"id": "patchwork", "name": "Patchwork", "race": "chimera", "sub": "pixie", "role": "rogue", "exp": 0,
		"bts": [["faerie-chimera-hybrid--race-", {}]], "classes": [["rogue", 6]],
		"why": "Faerie-Chimera Hybrid: Chimera base race with a Fae sub-race (pixie size, chimera languages)."},
	{"id": "late-bloom", "name": "Late Bloom", "race": "human", "role": "fighter", "exp": 400,
		"bts": [["slow-starter", {}], ["early-ascension", {}]], "classes": [["fighter", 4], ["berserker", 3]],
		"why": "Slow Starter (less EXP now, double later) with Early Ascension (tier 2 without a mastery)."},
	{"id": "static", "name": "Static", "race": "youkai", "sub": "raijin", "role": "mage", "exp": 600,
		"bts": [["become-lightning--raijin-", {}], ["elemental-affinity", {"element": "Lightning"}]],
		"classes": [["pierrot", 6], ["mage", 2], ["electromancer", 1]],
		"why": "Raijin lightning body + Elemental Affinity: Electromancer by lightning mastery instead of a mastered class."},
	{"id": "goo", "name": "Goo", "race": "chimera", "sub": "slimefolk", "role": "mage", "exp": 400,
		"bts": [["rich-parents", {}], ["kit-expert", {}], ["blend-in--slimefolk-", {}]], "classes": [["alchemist", 8]],
		"why": "Slimefolk alchemist with Rich Parents and Kit Expert: money, kits and a shapeless body."},
	{"id": "kurogane", "name": "Kurogane", "race": "youkai", "sub": "oni", "role": "brawler", "exp": 3000,
		"bts": [["third-eye", {}], ["powerful-ki--oni-", {}]],
		"classes": [["fighter", 8], ["berserker", 8], ["mystic-eyes-of-destruction", 2]],
		"why": "Oni route into Mystic Eyes of Destruction (Oni + tier 2 mastered) with a Third Eye slot."},
	{"id": "ember-saint", "name": "Ember Saint", "race": "fae", "sub": "salamander", "role": "healer", "exp": 1500,
		"bts": [["divine-s-chosen", {"divine": "Ayuzi Kirara"}]], "classes": [["acolyte", 8], ["flame-sentinel", 3]],
		"why": "Divine's Chosen of a fire divine: Acolyte mastery gives Fire, not Holy, opening Flame Sentinel."},
	{"id": "sizzra", "name": "Sizzra", "race": "chimera", "sub": "lamiafolk", "role": "fighter", "exp": 3000,
		"bts": [["drag-along--lamia-", {}]],
		"classes": [["fighter", 8], ["berserker", 8], ["mystic-eyes-of-petrification", 2]],
		"why": "Lamia: Drag along + the Lamiafolk route into Mystic Eyes of Petrification."},
	{"id": "gale", "name": "Gale", "race": "human", "sub": "harpy", "role": "ranger", "exp": 200,
		"bts": [["human-chimera-hybrid--race-", {}]], "classes": [["adventurer", 6]],
		"why": "Human-Chimera Hybrid harpy: human base traits, no ambition EXP or Adaptability, harpy wings + Power Jump."},
	{"id": "whiskers", "name": "Whiskers", "race": "fae", "sub": "cait-sith", "role": "brawler", "exp": 300,
		"bts": [["combat-kitty--cait-sith-", {}]], "classes": [["martial-artist", 5], ["mime", 4]],
		"why": "Cait Sith cat form with Combat Kitty: abilities in cat form, but not ones needing hands/armour."},
	{"id": "azure", "name": "Azure", "race": "youkai", "sub": "ryujin", "role": "mage", "exp": 1000,
		"bts": [["celestial-dragon--ryujin-", {}], ["elemental-breath--ryujin-", {}]],
		"classes": [["mage", 8], ["spellblade", 4]], "items": ["light-sword--one-handed-"],
		"why": "Ryujin dragon form + Mage mastery into Spellblade (spell + element + weapon)."},
	{"id": "thunderhoof", "name": "Thunderhoof", "race": "chimera", "sub": "centaur", "role": "fighter", "exp": 600,
		"bts": [["overrun--centaur-", {}], ["fast-movement--centaur-", {}]], "classes": [["cavalier", 8], ["hussar", 2]],
		"items": ["polearm--two-handed-"],
		"why": "Centaur: Horse Body + Own Mount + Charge with a Cavalier/Hussar who 'needs a mount'."},
]


func _initialize() -> void:
	var rd := RulesData.open()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://tests/edge_cases"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/characters/edge-cases"))
	var seed_n := 100
	for spec in SPECS:
		seed_n += 1
		var b := make(rd, spec, seed_n)
		var errs := b.all_errors()
		var n := 0
		for k in errs:
			for e in errs[k]:
				print("  ERR %s [%s] %s" % [spec.id, k, e])
				n += 1
		var steps := []
		for c in b.classes:
			steps.append("%s %d%s" % [c.id, int(c.steps), " (GM)" if c.get("req_ok", false) else ""])
		print("EDGE %s: %s %s | %s | bts %s | exp left %d | errors %d" % [spec.id, b.race().get("name", ""),
			b.subrace().get("name", ""), ", ".join(steps), b.breakthroughs, b.class_exp_left() + b.earned_exp_left(), n])
		var sheet := AutoBuilder.sheet(b)
		sheet["notes"] = spec.why
		var txt := JSON.stringify(sheet, "\t", true)
		for dir in ["res://tests/edge_cases/", "res://build/characters/edge-cases/"]:
			var f := FileAccess.open(dir + spec.id + ".json", FileAccess.WRITE)
			f.store_string(txt)
	quit()


static func make(rd: RulesData, spec: Dictionary, seed_value: int) -> CharacterBuilder:
	var a := AutoBuilder.new()
	a.rd = rd
	a.rng.seed = seed_value
	a.role = AutoBuilder.ROLES[spec.role]
	a.b = CharacterBuilder.new(rd)
	var b := a.b
	b.awards = {"exp": int(spec.get("exp", 0)), "ip": 0, "clim": 0, "items": {}}
	for bt in spec.get("bts", []):     # first: hybrids change which sub-races may be picked
		b.add_breakthrough(bt[0])
		var ch: Dictionary = b.bt_choice(b.breakthroughs.size() - 1)
		for k in bt[1]:
			ch[k] = bt[1][k]
	a._race(spec.race)
	if spec.has("sub"):
		b.subrace_id = spec.sub
	a._stats()
	a._profs()
	for cs in spec.classes:
		var id: String = cs[0]
		for s in range(1, int(cs[1]) + 1):
			var before := b.classes.duplicate(true)
			b.set_class_steps(id, s)
			var e := b.class_entry(id)
			if b.is_free_class(id) or b.class_requirement_status(id).status != "ok":
				pass
			if s >= 3 and e.skills.is_empty():
				a._class_skills(id, e)
			if s >= 5 and str(e.heart) == "":
				e.heart = a._best_stat(CharacterBuilder.stats_in(CharacterBuilder.text_of(b.class_data(id), "heart")))
			if s >= 7 and str(e.soul) == "":
				e.soul = a._best_stat(CharacterBuilder.stats_in(CharacterBuilder.text_of(b.class_data(id), "soul")))
			if b.earned_exp_left() < 0 or not b.class_errors().filter(func(x): return "IP" in x).is_empty():
				print("  NOTE %s: EXP ran out at %s step %d" % [spec.id, id, s])
				b.classes = before
				break
	a._profs()
	a._free_skills()
	for it in spec.get("items", []):
		if not a._buy(it):
			print("  NOTE %s: could not buy %s: %s" % [spec.id, it, b.equipment_errors()])
	a._gear()
	b.name = spec.name
	b.notes = spec.why
	return b
