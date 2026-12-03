extends SceneTree
## Builds the edge-case characters (15 in round 1, 13 in round 2, 10 in round 3, 7 in round 4, 5 in round 5, 4 in round 6) (combinations where rules are most likely to clash) through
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
	# ---- round 2 (2026-12-03): forms, sunlight sources, free classes, eye slots, sizes
	{"id": "solenne", "name": "Solenne", "race": "youkai", "sub": "suryan", "role": "mage", "exp": 400,
		"bts": [["curse-of-vampirism", {}]], "classes": [["mage", 6], ["vampire", 2]],
		"why": "A Suryan vampire: Solar Radiance 'counts as sunlight' and shines on herself; its negative effects are halved."},
	{"id": "hopper", "name": "Hopper", "race": "youkai", "sub": "jiangshi", "role": "fighter", "exp": 400,
		"bts": [["curse-of-vampirism", {}], ["flesheater--jiangshi-", {}]], "classes": [["fighter", 6], ["vampire", 2]],
		"why": "A Jiangshi vampire: Consume Enemy's mana and Flesheater's 'food' vs the curse's no-mana-from-eating; Tireless 'always rested'."},
	{"id": "biscuit", "name": "Biscuit", "race": "fae", "sub": "cu-sith", "role": "brawler", "exp": 200,
		"bts": [["small-doggy--cu-sith-", {}], ["combat-doggy--cu-sith-", {}]], "classes": [["martial-artist", 6]],
		"why": "Cu Sith: Small Doggy replaces Dog Form's numbers; Combat Doggy lifts 'only melee unarmed attacks' and the break."},
	{"id": "marina", "name": "Marina", "race": "fae", "sub": "selkie", "role": "mage", "exp": 300,
		"bts": [["navy-seal--selkie-", {}]], "classes": [["hydromancer", 5]],
		"why": "Selkie: Blue Soul starts Hydromancer at level 2; Seal Form 'only basic actions' vs Navy Seal."},
	{"id": "mittens", "name": "Mittens", "race": "fae", "sub": "cait-sith", "role": "rogue", "exp": 0,
		"bts": [], "classes": [["rogue", 6]],
		"why": "Cat Form is Tiny but may only 'occupy the same square as an ally' - not an enemy like other Tiny creatures."},
	{"id": "gallop", "name": "Gallop", "race": "chimera", "sub": "horse-folk", "role": "fighter", "exp": 0,
		"bts": [], "classes": [["cavalier", 6]], "items": ["polearm--two-handed-"],
		"why": "Horse-Folk: Horse Step (+30 ft, Line Movement) and Explosive Advance at Encounter Start."},
	{"id": "squeak", "name": "Squeak", "race": "chimera", "sub": "ratfolk", "role": "fighter", "exp": 300,
		"bts": [["curse-of-vampirism", {}]], "classes": [["fighter", 6], ["vampire", 1]], "items": ["heavy-blade--two-handed-"],
		"why": "A Ratfolk vampire: can the Prehensile Tail hold the parasol so both hands swing a two-handed blade?"},
	{"id": "lamb", "name": "Lamb", "race": "chimera", "sub": "sheepfolk", "role": "mage", "exp": 300,
		"bts": [], "classes": [["aetherie", 4]],
		"why": "Sheepfolk: Highly Sensitive to Magic enters Aetherie without its requirements, 100 EXP cheaper."},
	{"id": "porkchop", "name": "Porkchop", "race": "chimera", "sub": "pigfolk", "role": "rogue", "exp": 0,
		"bts": [], "classes": [["merchant", 4], ["rogue", 4]],
		"why": "Pigfolk: Mercantile starts Merchant unlocked at level 1 (free step)."},
	{"id": "pebble", "name": "Pebble", "race": "fae", "sub": "gnome", "role": "fighter", "exp": 0,
		"bts": [], "classes": [["miner", 4], ["fighter", 3]],
		"why": "Gnome: Mining Expertise starts Miner at level 1; burrowing."},
	{"id": "weaver", "name": "Weaver", "race": "chimera", "sub": "spiderfolk", "role": "rogue", "exp": 400,
		"bts": [["8-eyes--spiderfolk-", {}], ["third-eye", {}]], "classes": [["rogue", 6]],
		"why": "8 Eyes ('up to 8 instead of the regular 2') and Third Eye ('up to 3 instead of 2') together: 8, not 9."},
	{"id": "granite", "name": "Granite", "race": "youkai", "sub": "nio", "role": "fighter", "exp": 300,
		"bts": [], "classes": [["fighter", 8]],
		"why": "Nio: Stoneskin 'immune to Petrification' yet Statue Form petrifies yourself."},
	{"id": "bessie", "name": "Bessie", "race": "chimera", "sub": "cowfolk", "role": "fighter", "exp": 0,
		"bts": [["small-specimen--cowfolk-", {}]], "classes": [["fighter", 6]], "items": ["armor--heavy-"],
		"why": "Cowfolk Small Specimen (Small) with Dense Frame (pushed 5 ft less) in heavy armour."},
	# ---- round 3 (2026-12-03): water, depth and flight
	{"id": "zephyr", "name": "Zephyr", "race": "chimera", "sub": "harpy", "role": "mage", "exp": 300,
		"bts": [["skilled-flier", {}]], "classes": [["mage", 6]],
		"why": "Harpy + Skilled Flier: 3 mana stops the 20 ft drop until next turn; Downburst can't hit a hovering target; Swallow Acrobatics only after a melee attack while flying."},
	{"id": "kestrel", "name": "Kestrel", "race": "youkai", "sub": "tengu", "role": "fighter", "exp": 1000,
		"bts": [], "classes": [["martial-artist", 8], ["sky-talon-style", 4]],
		"why": "Tengu Sky Talon: Master of the Empty Sky (+2 cover vs ranged only while flying); a flying attacker doesn't knock a flyer down."},
	{"id": "flit", "name": "Flit", "race": "fae", "sub": "pixie", "role": "mage", "exp": 0,
		"bts": [], "classes": [["mage", 6]],
		"why": "Pixie: Hover 5 ft vs Flight; Fly says hovering creatures don't drop; Tiny Pixie walks at 5 ft but flies at full speed."},
	{"id": "scales", "name": "Scales", "race": "chimera", "sub": "lizardfolk", "role": "fighter", "exp": 300,
		"bts": [["racial-flight", {}]], "classes": [["fighter", 6]], "items": ["polearm--two-handed-"],
		"why": "Lizardfolk with Racial Flight: Amphibious (swim, hold breath an hour) and flying - can it dive from the air into water?"},
	{"id": "webb", "name": "Webb", "race": "chimera", "sub": "spiderfolk", "role": "fighter", "exp": 1000,
		"bts": [["arachne--spiderfolk-", {}]], "classes": [["cavalier", 8], ["sky-knight", 2]],
		"why": "Arachne: Large, -10 to swimming checks, 'counts as mounted' - but not on a flying mount, so no Aerial Crashdown."},
	{"id": "tide", "name": "Tide", "race": "fae", "sub": "selkie", "role": "rogue", "exp": 0,
		"bts": [], "classes": [["rogue", 6]], "items": ["shark-elixir", "falcon-elixir"],
		"why": "Selkie: Aquatic Fae swim 30, Seal Form 80, Shark Elixir 'your speed' - the best one counts, they don't add; Falcon Elixir flight in Seal Form."},
	{"id": "brine", "name": "Brine", "race": "human", "role": "fighter", "exp": 0,
		"bts": [], "classes": [["fighter", 6]], "items": ["armor--heavy-", "breathing-mask"], "clim": 2000,
		"why": "A non-swimmer in heavy armour with a Breathing Mask: air under water, but still sinks on a failed Athletics check."},
	{"id": "ryu", "name": "Ryu", "race": "youkai", "sub": "ryujin", "role": "mage", "exp": 300,
		"bts": [["celestial-dragon--ryujin-", {}]], "classes": [["mage", 6]],
		"why": "Celestial Dragon gives Flight; Dragon's Breath is a 30 ft cone - does height count for who is inside it?"},
	{"id": "lance", "name": "Lance", "race": "human", "role": "fighter", "exp": 1000,
		"bts": [], "classes": [["adventurer", 3], ["fighter", 6]], "items": ["polearm--two-handed-", "falcon-elixir"],
		"why": "Power Jump + Falcon Elixir: Skydive 'must be airborne' - flying counts; +1 damage per 10 ft fallen uses the real height."},
	{"id": "gravis", "name": "Gravis", "race": "human", "role": "mage", "exp": 1500,
		"bts": [], "classes": [["mage", 8], ["aeromancer", 4]],
		"why": "Aeromancer Downburst vs Weight of the World style drops: 'cannot be negated' falling damage vs Skilled Flier and Wind Bubble."},
	# round 4 (2026-12-03): forced movement off ledges / into water, mounts in the air and water, staffs
	{"id": "bram", "name": "Bram", "race": "human", "role": "fighter", "exp": 300,
		"bts": [], "classes": [["fighter", 8]], "items": ["shield"],
		"why": "Slam / Push off a ledge: knocked off = the full fall (not the jump's 30 ft less); a 20 ft rise behind the target stops it like a wall."},
	{"id": "tempest", "name": "Tempest", "race": "human", "role": "mage", "exp": 1500,
		"bts": [], "classes": [["mage", 8], ["aeromancer", 4]],
		"why": "Wind Blast 20 ft: a rider blown out of the saddle 30 ft up falls; a flyer blown over a cliff isn't stopped; a grappled foe blown away breaks the grapple."},
	{"id": "aurelia", "name": "Aurelia", "race": "human", "role": "fighter", "exp": 1000,
		"bts": [], "classes": [["cavalier", 8], ["sky-knight", 2]], "items": ["pegasus"], "clim": 6000,
		"why": "Pegasus: slain 40 ft up = the rider falls (prone, in their square); jumping off counts 30 ft lower; the pegasus stays up; Land only from 5 ft."},
	{"id": "dunmore", "name": "Dunmore", "race": "human", "role": "fighter", "exp": 300,
		"bts": [], "classes": [["cavalier", 6]], "items": ["horse"], "clim": 2500,
		"why": "A horse ridden into deep water: it wades at half speed, treads water on its rider's turn, can't dive with a rider, and throws the rider when it sinks."},
	{"id": "wren", "name": "Wren", "race": "human", "role": "mage", "exp": 1000,
		"bts": [], "classes": [["mage", 8], ["aerial-mage", 4]], "items": ["aerial-staff--sparrow-model-"], "clim": 4000,
		"why": "Aerial Staff: the rider is flying (Downburst can hit, height counts for range), but airships don't drop 20 ft when hit; a forced landing stows the staff."},
	{"id": "knuckles", "name": "Knuckles", "race": "human", "role": "fighter", "exp": 1000,
		"bts": [], "classes": [["martial-artist", 8], ["brawler", 4]],
		"why": "Grapple: knock the held foe more than 5 ft away and the grapple ends; Push your grappled foe off a ledge."},
	{"id": "drake", "name": "Drake", "race": "human", "role": "fighter", "exp": 1500,
		"bts": [], "classes": [["cavalier", 8], ["sky-knight", 4]], "items": ["wyvern"], "clim": 11000,
		"why": "Wyvern rider downed 40 ft up: 'they fall prone' = off the saddle and down; the Wyvern drops 20 ft when a ground attacker hits it."},
	# round 5 (2026-12-03): hiding and unseen, summons and terrain, conditions stacking, dying and reviving
	{"id": "shade", "name": "Shade", "race": "human", "role": "rogue", "exp": 1000,
		"bts": [], "classes": [["rogue", 8], ["shadow-thief", 4]],
		"why": "Hidden Attacker: only attacks of 2 AP or less get Trick Attack; Shadow Step / Vanish (Stealth) keep Hiding only if Shade still has cover afterwards; an area still hits Shade."},
	{"id": "briar", "name": "Briar", "race": "human", "role": "fighter", "exp": 0,
		"bts": [], "classes": [["farmer", 6]],
		"why": "Scarecrow's Gaze hits 'every enemy within range': an area around Briar, so hidden enemies in it must save too."},
	{"id": "caller", "name": "Caller", "race": "human", "role": "mage", "exp": 1000,
		"bts": [["summon-contract--ixilune--the-swarm", {}]], "classes": [["mage", 8], ["summoner", 4]],
		"why": "Summon keyword: 2 summons at most (a third call is refused); a summon isn't a 'willing' ally; mortally wounded, Caller's spells, zones and walls vanish at the start of their turn - the summons stay. (The contract is earned in play: GM-allowed.)"},
	{"id": "mercy", "name": "Sister Mercy", "race": "human", "role": "healer", "exp": 1000,
		"bts": [], "classes": [["acolyte", 8], ["priest", 4]],
		"why": "Light's Care grants First Aid (the target's own conclusion action prevents one injury); downed twice, two preventions = no injury roll."},
	{"id": "breeze", "name": "Breeze", "race": "human", "role": "fighter", "exp": 1000,
		"bts": [], "classes": [["fighter", 8], ["flowing-wind-style", 4]],
		"why": "Plume Treading Art (Stacking): Windflow stacks are lost on gaining a different kind of stack; Burning 6 on Burning 15 stays 15 (only the highest counts)."},
	# round 6 (2026-12-03): reactions and timing, mounted abilities, transformations, items
	{"id": "twinfang", "name": "Twinfang", "race": "human", "role": "fighter", "exp": 300,
		"bts": [], "classes": [["fighter", 6]], "items": ["axe--one-handed-", "light-sword--one-handed-"],
		"why": "Dual wield: after a basic Light attack with one One-Handed weapon, a Light attack with the other for 0 AP, once per turn (not with unarmed or a Two-Handed weapon)."},
	{"id": "greenhorn", "name": "Greenhorn", "race": "human", "role": "mage", "exp": 0,
		"bts": [], "classes": [["mage", 6]], "items": ["polearm--two-handed-"],
		"why": "A mage with a polearm and no proficiency: it counts as an improvised weapon (Heavy 2d6+Power, Light 2d4) and loses the polearm's 10 ft reach."},
	{"id": "lupa", "name": "Lupa", "race": "human", "role": "fighter", "exp": 1000,
		"bts": [], "classes": [["cavalier", 8], ["rogue", 4]], "items": ["wolf"], "clim": 3000,
		"why": "Wolf mount: Topple Prey (2 AP, +2 per ally next to the target, prone on damage, once a round). Canter ('Must be mounted') moves the wolf too; Evasive Maneuver (Rogue) leaves the wolf behind."},
	{"id": "tusk", "name": "Tusk", "race": "fae", "sub": "gnome", "role": "fighter", "exp": 300,
		"bts": [], "classes": [["cavalier", 6]], "items": ["boar"], "clim": 1500,
		"why": "Boar mount: Trample only goes into enemies a size smaller than the mount - Boar Charge lets it trample Medium enemies too, with +Power damage."},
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
	b.awards = {"exp": int(spec.get("exp", 0)), "ip": 0, "clim": int(spec.get("clim", 0)), "items": {}}
	for bt in spec.get("bts", []):     # first: hybrids change which sub-races may be picked
		b.add_breakthrough(bt[0])
		var ch: Dictionary = b.bt_choice(b.breakthroughs.size() - 1)
		for k in bt[1]:
			ch[k] = bt[1][k]
	a._race(spec.race)
	if spec.has("sub"):
		b.subrace_id = spec.sub
	if b.has_true_ability("ryujin-s-mastery"):
		b.ryujin = str(spec.get("ryujin", "wind"))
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
