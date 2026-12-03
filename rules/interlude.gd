class_name Interlude
extends RefCounted
## Interlude actions (rulebook 0.13.3, "Interlude System"). Pure rules: what each action costs,
## whether a character can take it, and what it does to the sheet. The campaign keeps the running
## interlude in Campaign.interlude:
##   {"active": true, "ip": 2, "arc": n, "chars": {char key: {"name", "ip", "ep", "done": [entry]}},
##    "requests": [{"id", "key", "name", "action", "detail", "roll", "answer", "status"}]}
## Modes (the GM picks per campaign): "auto" resolves everything, "approve" sends judgment actions
## to the GM as requests, "tracking" only spends IP and records the choice (the GM applies effects).

const ACTIONS := {
	"job": {"name": "Job", "ip": 1, "judgment": false,
		"text": "Work for money: 300 Clim (+300 with a crafting class mastered)."},
	"train": {"name": "Train", "ip": 1, "judgment": false, "text": "Train your skills: +25 EXP."},
	"rest": {"name": "Rest", "ip": 1, "judgment": false,
		"text": "Recuperate: start the next adventure with +20% HP and Mana as temporary HP / Mana."},
	"recover": {"name": "Recover", "ip": 1, "judgment": false, "text": "Recover from one injury."},
	"heal": {"name": "Heal Injury", "ip": 1, "judgment": false,
		"text": "Heal one of another character's injuries (needs a healing ability, or 5+ Medicine and a surgery kit)."},
	"learn": {"name": "Learn Class", "ip": 1, "judgment": false,
		"text": "Learn a new class (1 IP now, 100 EXP x tier when you buy it in Spend)."},
	"mentor": {"name": "Mentor Class", "ip": 1, "judgment": false,
		"text": "Teach a class you mastered: your student learns it without spending IP."},
	"gather": {"name": "Gather", "ip": 1, "judgment": false,
		"text": "Gather 600 units of a basic material (x2 with the tier 1 gathering class mastered)."},
	"craft": {"name": "Crafting", "ip": 1, "judgment": false, "text": "Craft an item (a crafting session)."},
	"investigate": {"name": "Investigate", "ip": 1, "judgment": true,
		"text": "Fieldwork on a topic, person or organization: if there is a lead, you find it."},
	"research": {"name": "Research", "ip": 1, "judgment": true,
		"text": "Study a topic in depth: treat the skill roll as a natural 20."},
	"appraise": {"name": "Appraise Item", "ip": 1, "judgment": true,
		"text": "Find out the properties of up to two items (Appraise check)."},
	"shop": {"name": "Open Shop", "ip": 1, "judgment": true,
		"text": "Sell your wares (Negotiation, Intimidation or Deception; the GM sets the difficulty)."},
	"class_action": {"name": "Class action", "ip": 1, "judgment": true,
		"text": "Use a class ability that costs an interlude point."},
	"mentor_errand": {"name": "Learn from a Mentor", "ip": 0, "judgment": false, "errand": true,
		"text": "A mentor who mastered a class teaches you: learn it without IP (you still pay the EXP)."},
	"appraise_ws": {"name": "Appraise in the Workshop", "ip": 0, "judgment": true, "errand": true,
		"text": "Appraiser's Workshop: appraise one item as an errand (uses the workshop; its bonus applies)."},
	"infirmary": {"name": "Infirmary", "ip": 0, "judgment": false, "errand": true,
		"text": "Treat one of your own injuries in an Infirmary (an errand; uses the facility)."},
	"hatch": {"name": "Hatch an egg", "ip": 1, "judgment": false,
		"text": "In a Stable: an Animal Husbandry check against the GM's DC hatches it."},
	"grow": {"name": "Grow an animal", "ip": 1, "judgment": false,
		"text": "Give a young animal a Growth Potion: it grows up."},
	"train_animal": {"name": "Train an animal", "ip": 1, "judgment": false,
		"text": "An Animal Husbandry check against the GM's DC: trained (a mount you can ride)."},
	# class / race abilities that are interlude actions (needs: the ability's id)
	"repair": {"name": "Repair gear", "ip": 0, "errand": true, "judgment": false, "needs": ["repair-armor", "repair-artifice", "repair-weapon", "repair-wood-weapon"],
		"text": "Repair a broken armour, artifice or weapon (your repair ability)."},
	"pemmican": {"name": "Craft Pemmican", "ip": 0, "errand": true, "judgment": false, "needs": ["craft-pemmican"],
		"text": "1000 Food units into 25 Pemmican Bars."},
	"milk": {"name": "Provide Milk", "ip": 0, "errand": true, "judgment": false, "needs": ["provide-milk"], "text": "400 units of milk (Food)."},
	"deconstruct": {"name": "Deconstruction", "ip": 1, "judgment": false, "needs": ["deconstruction"],
		"text": "Break up to 5 basic items into materials (500 per ingot or block, else 1 per Clim)."},
	"siphon": {"name": "Siphon Material", "ip": 0, "errand": true, "judgment": true, "needs": ["siphon-material"],
		"text": "Take the alloyed material back out of an item (it loses the effect)."},
	"procure": {"name": "Procurement", "ip": 1, "judgment": false, "needs": ["procurement"],
		"text": "Work toward buying a base item: +500 points toward its price."},
	"talisman": {"name": "Create Talismans", "ip": 1, "judgment": false, "needs": ["create-talisman"],
		"text": "Inscribe a Spell you know on a talisman (up to 5 per IP; use it later for its AP and mana)."},
	"adapt": {"name": "Human Adaptability", "ip": 0, "errand": true, "judgment": false, "needs": ["human-adaptability"],
		"text": "Refund one earlier purchase (a class step or class) and learn something else in level-up mode."},
	"biohack": {"name": "Biohacking", "ip": 0, "errand": true, "judgment": false, "needs": ["biohacking"],
		"text": "Transmute a chimera gene from a blood sample into your DNA (gene inventory)."},
	"glove": {"name": "Artificer's Glove", "ip": 0, "errand": true, "judgment": false, "needs": ["craft-artificer-s-glove"],
		"text": "Make or re-tune your glove: Gamma (jam artifices), Sigma (heat sink), Delta (+10 to an expertise skill)."},
	"ground": {"name": "Spiritual Ground", "ip": 1, "judgment": false, "needs": ["farming-basics"],
		"text": "Create up to 10 farming plots (one spiritual ground at a time)."},
	"sow": {"name": "Sow Seeds", "ip": 1, "judgment": false, "needs": ["farming-basics"],
		"text": "Plant a set of seeds in each plot (the GM gives each seed's yield and difficulty)."},
	"harvest": {"name": "Harvest", "ip": 1, "judgment": false, "needs": ["farming-basics"],
		"text": "A crafting roll (5 d10 + Farming) against the seeds' total difficulty: harvest what it covers."},
	"regrow": {"name": "Regrow a limb", "ip": 1, "judgment": false, "needs": ["regrowing-limbs"],
		"text": "Regrow a lost limb (a hand, leg or foot injury goes)."},
	"blackbird": {"name": "Build a Blackbird", "ip": 0, "errand": true, "judgment": false, "needs": ["blackbird"],
		"text": "Make a new Blackbird drone after the last one was lost."},
}

## Order shown to players.
const ORDER := ["job", "train", "rest", "recover", "heal", "learn", "gather", "craft", "investigate",
	"research", "appraise", "shop", "mentor", "class_action", "mentor_errand", "appraise_ws", "infirmary", "hatch", "grow", "train_animal",
	"repair", "pemmican", "milk", "deconstruct", "siphon", "procure", "talisman", "adapt", "biohack", "glove", "ground", "sow", "harvest", "blackbird", "regrow"]


## Does the sheet have this ability (by its trueAbilityId)?
static func has_ability(sheet: Dictionary, rd: RulesData, id: String) -> bool:
	for idx in sheet.get("abilities", []):
		var e := rd.by_index(str(idx))
		if e.has("associatedAbility"):
			e = rd.by_index(str(e.associatedAbility))
		if str(e.get("trueAbilityId", "")) == id:
			return true
	return false

const GATHER_MATERIALS := ["Iron", "Pine", "Alchemy units", "Hunter (leather)", "Magical Fuel", "Food", "Junk"]


## Starts an interlude: every character gets `ip` interlude points and as many errand points.
## Unspent IP from the last interlude is lost (rulebook).
static func start(c: Campaign, ip: int, party: Array) -> void:
	var chars := {}
	for p in party:
		chars[str(p.key)] = {"name": str(p.name), "ip": ip, "ep": ip, "done": []}
	c.interlude = {"active": true, "ip": ip, "arc": int(c.interlude.get("arc", 0)) + 1, "chars": chars, "requests": []}
	Housing.reset_uses(c.houses)      # facilities' uses come back every interlude
	c.add_log("interlude", "Interlude: %d IP each (%s)." % [ip, ["no break", "days", "weeks", "months"][clampi(ip, 0, 3)]])


static func finish(c: Campaign) -> void:
	if not bool(c.interlude.get("active", false)):
		return
	c.interlude.active = false
	c.add_log("interlude", "The interlude ends; the next arc begins.")


static func mastered(sheet: Dictionary, role: String, rd: RulesData, tier := 0) -> bool:
	var steps: Dictionary = sheet.get("class_steps", {}) if typeof(sheet.get("class_steps")) == TYPE_DICTIONARY else {}
	for id in steps:
		if int(steps[id]) < 8:
			continue
		var cd := rd.find("classes", "classId", str(id))
		if str(cd.get("role1", "")) == role and (tier == 0 or int(cd.get("tier", "1")) == tier):
			return true
	return false


static func has_mastery(sheet: Dictionary) -> bool:
	var steps: Dictionary = sheet.get("class_steps", {}) if typeof(sheet.get("class_steps")) == TYPE_DICTIONARY else {}
	return steps.values().any(func(v): return int(v) >= 8)


## Whether a character can take the action now: {"ok", "why"}.
static func can(c: Campaign, key: String, action: String, sheet: Dictionary, rd: RulesData) -> Dictionary:
	if not bool(c.interlude.get("active", false)):
		return {"ok": false, "why": "no interlude running"}
	var a: Dictionary = ACTIONS.get(action, {})
	if a.is_empty():
		return {"ok": false, "why": "unknown action"}
	var me: Dictionary = c.interlude.get("chars", {}).get(key, {})
	if me.is_empty():
		return {"ok": false, "why": "not in this interlude"}
	if bool(a.get("errand", false)):
		if int(me.ep) <= 0 and int(me.ip) <= 0:
			return {"ok": false, "why": "no errand or interlude points left"}
	elif int(me.ip) < int(a.ip) and not (action == "shop" and not Housing.find_facility(c.houses, "Shop").is_empty()):
		return {"ok": false, "why": "no IP left"}
	if a.has("needs") and not (a.needs as Array).any(func(n): return has_ability(sheet, rd, str(n))):
		return {"ok": false, "why": "needs the ability"}
	var inj: Array = sheet.get("injuries", []) if typeof(sheet.get("injuries")) == TYPE_ARRAY else []
	var animals: Array = sheet.get("animals", []) if typeof(sheet.get("animals")) == TYPE_ARRAY else []
	match action:
		"recover":
			if inj.is_empty():
				return {"ok": false, "why": "no injuries"}
		"infirmary":
			if inj.is_empty():
				return {"ok": false, "why": "no injuries"}
			if Housing.find_facility(c.houses, "Infirmary").is_empty():
				return {"ok": false, "why": "needs an Infirmary with a use left"}
		"hatch", "grow", "train_animal":
			var stage: String = {"hatch": "egg", "grow": "young", "train_animal": "grown"}[action]
			if not animals.any(func(a): return str(a.stage) == stage):
				return {"ok": false, "why": "no animal at that stage"}
			if action == "hatch" and Housing.find_facility(c.houses, "Stable").is_empty():
				return {"ok": false, "why": "needs a Stable"}
			if action == "grow" and int((sheet.get("items", {}) as Dictionary).get("growth-potion", 0)) < 1:
				return {"ok": false, "why": "needs a Growth Potion"}
		"shop":
			if int(me.ip) < 1 and Housing.find_facility(c.houses, "Shop").is_empty():
				return {"ok": false, "why": "no IP left"}
		"mentor":
			if not has_mastery(sheet):
				return {"ok": false, "why": "needs a mastered class"}
		"appraise_ws":
			if Housing.find_facility(c.houses, "Appraiser's Workshop").is_empty():
				return {"ok": false, "why": "needs an Appraiser's Workshop with a use left"}
			if int(me.ep) < 1:
				return {"ok": false, "why": "needs an errand point (\"appraise a single item for an EP\")"}
		"heal":
			var ch := Character.from_dict(sheet)
			var has_kit := (sheet.get("items", {}) as Dictionary).keys().any(func(k): return "surgery-kit" in str(k)) if typeof(sheet.get("items")) == TYPE_DICTIONARY else false
			var healer := ch.abilities.any(func(id): return "heal" in str(rd.find("abilities", "indexId", str(id)).get("name", "")).to_lower())
			if not healer and not (int(ch.skills.get("Medicine", 0)) >= 5 and has_kit):
				return {"ok": false, "why": "needs a healing ability, or 5+ Medicine and a surgery kit"}
	return {"ok": true, "why": ""}


## Spends the points for an action (errands use errand points first). Overtime (Again!): Heal
## Injury, Appraise or Mentor taken a second time costs an errand point.
static func spend(c: Campaign, key: String, action: String, sheet := {}, rd: RulesData = null) -> void:
	var me: Dictionary = c.interlude.chars[key]
	var a: Dictionary = ACTIONS[action]
	if rd != null and action in ["heal", "appraise", "mentor"] and int(me.ep) > 0 and has_ability(sheet, rd, "overtime-again-") \
			and (me.done as Array).any(func(d): return str(d.action) == action):
		me.ep = int(me.ep) - 1
		return
	if action == "shop":
		var shop := Housing.find_facility(c.houses, "Shop")
		if not shop.is_empty():
			Housing.use_facility(shop)      # your own shop: no IP
			return
	if bool(a.get("errand", false)):
		if int(me.ep) > 0:
			me.ep = int(me.ep) - 1
		else:
			me.ip = int(me.ip) - 1
	else:
		me.ip = int(me.ip) - int(a.ip)


## Mentor Class: "You teach a person the ins and outs of your mastered class, allowing them to
## learn a class without spending IP. The student must still spend an EP and the required EXP, and
## must do so immediately when taking this action." A student at this interlude spends an errand
## point and gets the point that unlocks the class (the EXP is paid when it's bought in Spend).
## Returns {"ok", "why", "sheet"}.
static func teach(rd: RulesData, c: Campaign, student_key: String, student_sheet: Dictionary) -> Dictionary:
	var me: Dictionary = (c.interlude.get("chars", {}) as Dictionary).get(student_key, {})
	var who := str(student_sheet.get("name", "?"))
	if me.is_empty():
		return {"ok": false, "why": "%s isn't taking part in this interlude" % who, "sheet": {}}
	if int(me.get("ep", 0)) < 1:
		return {"ok": false, "why": "%s has no errand point left to learn now" % who, "sheet": {}}
	me.ep = int(me.ep) - 1
	var s := Encounter.adjust_sheet(rd, student_sheet.duplicate(true), 0, 1, 0)
	var done: Array = me.get("done", [])
	done.append({"action": "mentor_errand", "name": "Learned from a mentor", "detail": {}, "result": ""})
	me.done = done
	return {"ok": true, "why": "", "sheet": s}


## Resolves an action. Returns {"sheet": new sheet ({} = unchanged), "target_sheet": for Heal
## Injury, "text": log line, "request": true if it went to the GM}. `detail` holds the choice
## (an injury, a material, a topic + skill, a class id...). `dice` rolls checks in auto mode.
static func resolve(rd: RulesData, c: Campaign, key: String, action: String, sheet: Dictionary,
		detail: Dictionary, dice: Dice, mode: String, target_sheet := {}) -> Dictionary:
	var who := str(sheet.get("name", "?"))
	var a: Dictionary = ACTIONS[action]
	var out := {"sheet": {}, "target_sheet": {}, "text": "", "request": false}
	var entry := {"action": action, "name": a.name, "detail": detail, "result": ""}
	var ip_before := int(c.interlude.chars[key].ip)
	spend(c, key, action, sheet, rd)
	var spent_ip := ip_before - int(c.interlude.chars[key].ip)
	# facilities: the Appraiser's Workshop bonus, the Dojo's extra students (rulebook "Housing")
	if action in ["appraise", "appraise_ws"]:
		var ws := Housing.find_facility(c.houses, "Appraiser's Workshop")
		if not ws.is_empty():
			detail = detail.duplicate()
			detail.workshop_bonus = int(Housing.EFFECTS["Appraiser's Workshop"].appraise[int(ws.level) - 1])
			Housing.use_facility(ws)
	if action == "mentor":
		var studs: Array = Array(str(detail.get("student", "")).split(",", false)).map(func(x): return str(x).strip_edges()).filter(func(x): return x != "")
		var allowed := 1
		var dojo := Housing.find_facility(c.houses, "Dojo")
		if studs.size() > 1 and not dojo.is_empty():
			allowed += [1, 2, 4][int(dojo.level) - 1]
			Housing.use_facility(dojo)
		detail = detail.duplicate()
		out.students = studs.slice(0, allowed)
		detail.student = ", ".join(studs.slice(0, allowed)) if not studs.is_empty() else "a student"
		if studs.size() > allowed:
			detail.student += " (only %d at once%s)" % [allowed, "" if not dojo.is_empty() else "; a Dojo teaches more"]
	if mode == "tracking":
		out.text = "%s: %s%s (the GM applies it)." % [who, a.name, _detail_text(detail)]
	elif bool(a.judgment) and mode == "approve":
		var req := {"id": c.new_id(), "key": key, "name": who, "action": action, "detail": detail,
			"roll": _judgment_roll(action, sheet, detail, dice), "answer": "", "status": "waiting"}
		(c.interlude.requests as Array).append(req)
		out.request = true
		out.text = "%s: %s%s — waiting for the GM." % [who, a.name, _detail_text(detail)]
	else:
		var s := sheet.duplicate(true)
		match action:
			"job":
				var clim := 300 + (300 if mastered(sheet, "Artisan", rd) else 0)
				s = Encounter.adjust_sheet(rd, s, 0, 0, clim)
				out.text = "%s works a job: +%d Clim." % [who, clim]
			"train":
				s = Encounter.adjust_sheet(rd, s, 25, 0, 0)
				out.text = "%s trains: +25 EXP." % who
			"rest":
				var ch := Character.from_dict(s)
				s.temp_hp = ceili(ch.max_hp() * 0.2)
				s.temp_mana = ceili(ch.max_mana() * 0.2)
				var extra := ""
				var sauna := Housing.find_facility(c.houses, "Sauna")
				var shrine := Housing.find_facility(c.houses, "Shrine")
				if has_ability(sheet, rd, "hibernate"):
					s.temp_hp = int(s.temp_hp) * 2       # Hibernate: the Rest's temporary HP doubled
					extra += " (hibernating: HP doubled)"
				if not sauna.is_empty():
					s.temp_hp = int(s.temp_hp) * 2
					Housing.use_facility(sauna)
					extra += " (the sauna doubles the HP)"
				elif not shrine.is_empty():
					s.temp_mana = int(s.temp_mana) * 2
					Housing.use_facility(shrine)
					extra += " (the shrine doubles the Mana)"
				if (ch.creation.get("breakthroughs", []) as Array).has("curse-of-vampirism"):
					s.temp_mana = 0     # Curse of Vampirism: no mana from resting
					extra += " (a vampire regains no mana from rest)"
				out.text = "%s rests: +%d temporary HP and +%d temporary Mana at the next adventure%s." % [who, int(s.temp_hp), int(s.temp_mana), extra]
			"infirmary":
				var inj3: Array = s.get("injuries", [])
				var which3 := str(detail.get("injury", inj3[0] if not inj3.is_empty() else ""))
				inj3.erase(which3)
				s.injuries = inj3
				Housing.use_facility(Housing.find_facility(c.houses, "Infirmary"))
				out.text = "%s treats the %s in the infirmary." % [who, which3]
			"hatch", "grow", "train_animal":
				var stage: String = {"hatch": "egg", "grow": "young", "train_animal": "grown"}[action]
				var animals: Array = s.get("animals", [])
				var an := {}
				for x in animals:
					if str(x.stage) == stage and (str(detail.get("animal", "")) == "" or str(x.id) == str(detail.get("animal", ""))):
						an = x
						break
				if action == "grow":
					var its: Dictionary = s.get("items", {})
					s = Encounter.adjust_sheet(rd, s, 0, 0, 0, {"growth-potion": -1})
					animals = s.get("animals", [])
					for x in animals:
						if str(x.id) == str(an.id):
							an = x
					an.potions = int(an.get("potions", 1)) - 1
					if int(an.potions) <= 0:
						an.stage = "grown"
						out.text = "%s gives %s a Growth Potion: it's grown." % [who, an.name]
					else:
						out.text = "%s gives %s a Growth Potion (%d more to go)." % [who, an.name, int(an.potions)]
				else:
					var ch2 := Character.from_dict(s)
					var dc := int(an.get("dc_hatch" if action == "hatch" else "dc_train", 15))
					var roll := dice.d20()
					var total := roll + ch2.skill_total("Animal Husbandry")
					var ok := total >= dc
					var what := "hatch %s" % an.name if action == "hatch" else "train %s" % an.name
					if ok:
						an.stage = "young" if action == "hatch" else "trained"
						# (a Stable has slots for keeping animals, not uses per interlude: hatching doesn't use it up)
						if action != "hatch" and str(an.get("becomes", "")) != "":
							s = Encounter.adjust_sheet(rd, s, 0, 0, 0, {str(an.becomes): 1})
							for x in s.get("animals", []):
								if str(x.id) == str(an.id):
									x.stage = "trained"
					out.text = "%s tries to %s: Animal Husbandry d20 %d + %d = %d vs DC %d, %s." % [who, what, roll, total - roll, total, dc, "success" if ok else "not yet"]
				if not s.has("animals"):
					s.animals = animals
			"recover":
				var inj: Array = s.get("injuries", [])
				var which := str(detail.get("injury", inj[0] if not inj.is_empty() else ""))
				inj.erase(which)
				s.injuries = inj
				out.text = "%s recovers from the %s." % [who, which]
			"heal":
				if not target_sheet.is_empty():
					var t2 := target_sheet.duplicate(true)
					var inj2: Array = t2.get("injuries", [])
					var w2 := str(detail.get("injury", inj2[0] if not inj2.is_empty() else ""))
					inj2.erase(w2)
					t2.injuries = inj2
					out.target_sheet = t2
					out.text = "%s heals %s's %s." % [who, str(t2.get("name", "?")), w2]
				s = {}
			"learn", "mentor_errand":
				# the point that unlocks a new class (the class's EXP is paid when it's bought in Spend)
				s = Encounter.adjust_sheet(rd, s, 0, 1, 0)
				out.text = "%s can learn a new class: +1 IP to unlock it (Campaign, Spend)." % who
			"mentor":
				out.text = "%s mentors %s in a mastered class." % [who, str(detail.get("student", "a student"))]
				s = {}
			"gather":
				var mat := str(detail.get("material", "Iron"))
				var units := 600 * (2 if mastered(sheet, "Gatherer", rd, 1) else 1)
				var m: Dictionary = s.get("materials", {}) if typeof(s.get("materials")) == TYPE_DICTIONARY else {}
				m[mat] = mini(1000, int(m.get(mat, 0)) + units)
				s.materials = m
				out.text = "%s gathers %d units of %s%s." % [who, units, mat, " (carrying the limit of 1000)" if int(m[mat]) == 1000 else ""]
			"craft":
				out.text = "%s starts crafting." % who
				s = {}
			"pemmican", "milk":
				var mm: Dictionary = s.get("materials", {}) if typeof(s.get("materials")) == TYPE_DICTIONARY else {}
				if action == "pemmican":
					var food := mini(1000, int(mm.get("Food", 0)))
					mm.Food = int(mm.get("Food", 0)) - food
					mm["Pemmican Bars"] = int(mm.get("Pemmican Bars", 0)) + food / 40
					out.text = "%s turns %d Food into %d Pemmican Bars." % [who, food, food / 40]
				else:
					mm.Food = mini(1000, int(mm.get("Food", 0)) + 400)
					out.text = "%s provides 400 units of milk." % who
				s.materials = mm
			"deconstruct":
				var it := rd.find("items", "itemId", str(detail.get("item", "")))
				if it.is_empty():
					out.text = "%s: Deconstruction (pick an item)." % who
					s = {}
				else:
					var n := mini(5, int((s.get("items", {}) as Dictionary).get(str(it.itemId), 0)))
					var units := CharacterBuilder.leading_int(str(it.get("cost", "0"))) * n
					s = Encounter.adjust_sheet(rd, s, 0, 0, 0, {str(it.itemId): -n})
					var md: Dictionary = s.get("materials", {}) if typeof(s.get("materials")) == TYPE_DICTIONARY else {}
					var mat := str(detail.get("material", "Junk"))
					md[mat] = mini(1000, int(md.get(mat, 0)) + units)
					s.materials = md
					out.text = "%s deconstructs %d x %s into %d units of %s." % [who, n, it.name, units, mat]
			"procure":
				var pr: Dictionary = s.get("procurement", {}) if typeof(s.get("procurement")) == TYPE_DICTIONARY else {}
				pr.points = int(pr.get("points", 0)) + 500
				pr.item = str(detail.get("item", pr.get("item", "")))
				s.procurement = pr
				out.text = "%s works on procuring %s: %d points." % [who, pr.item if pr.item != "" else "an item", int(pr.points)]
			"adapt":
				s.respec_credits = int(s.get("respec_credits", 0)) + 1
				out.text = "%s may undo one earlier purchase in level-up mode (Human Adaptability)." % who
			"biohack":
				var gs: Array = s.get("genes", []) if typeof(s.get("genes")) == TYPE_ARRAY else []
				if str(detail.get("gene", "")) != "":
					gs.append(str(detail.gene))
				s.genes = gs
				out.text = "%s transmutes a gene into their DNA: %s." % [who, str(detail.get("gene_label", detail.get("gene", "?")))]
			"glove":
				s.glove = {"type": str(detail.get("type", "delta")), "skill": str(detail.get("skill", "Athletics"))}
				out.text = "%s tunes the Artificer's Glove: %s%s." % [who, str(s.glove.type).capitalize(), (" (+10 %s)" % s.glove.skill) if str(s.glove.type) == "delta" else ""]
			"ground":
				s.farm = {"plots": 10, "seeds": []}
				out.text = "%s creates a Spiritual Ground: 10 plots." % who
			"sow":
				var fm: Dictionary = s.get("farm", {}) if typeof(s.get("farm")) == TYPE_DICTIONARY else {}
				var seeds: Array = fm.get("seeds", [])
				var sd := {"name": str(detail.get("seed", "Seeds")), "units": int(detail.get("units", 100)), "material": str(detail.get("material", "Food")),
					"difficulty": int(detail.get("difficulty", 10))}
				var qi := 0
				if bool(detail.get("qi", false)) and Interlude.has_ability(sheet, rd, "farming-basics"):
					qi = 20 if Interlude.has_ability(sheet, rd, "expert-farmer") else 10
					sd.difficulty = int(sd.difficulty) + qi
					sd.name = "%s (infused with Qi)" % sd.name
				if bool(detail.get("bountiful", false)):
					var ex := Interlude.has_ability(sheet, rd, "expert-farmer")
					sd.units = int(sd.units) * (4 if ex else 2)
					sd.difficulty = int(sd.difficulty) + (10 if ex else 5)
				var n := mini(int(detail.get("plots", 1)), int(fm.get("plots", 0)) - seeds.size())
				for i in maxi(0, n):
					seeds.append(sd.duplicate())
				fm.seeds = seeds
				s.farm = fm
				out.text = "%s sows %d plots with %s (difficulty %d each)." % [who, maxi(0, n), sd.name, int(sd.difficulty)]
			"harvest":
				var fm2: Dictionary = s.get("farm", {}) if typeof(s.get("farm")) == TYPE_DICTIONARY else {}
				var seeds2: Array = (fm2.get("seeds", []) as Array).duplicate()
				var rolls := dice.roll(5, 10)
				var bonus := Crafting.gather_bonus(sheet, "Farming")
				var score := int(rolls.total) + bonus * 5
				seeds2.sort_custom(func(a1, b1): return int(a1.difficulty) < int(b1.difficulty))
				var got := {}
				var used := 0
				var kept := 0
				for sd2 in seeds2:
					if used + int(sd2.difficulty) <= score:
						used += int(sd2.difficulty)
						got[str(sd2.material)] = int(got.get(str(sd2.material), 0)) + int(sd2.units)
						kept += 1
				s = Crafting.add_materials(s, got)
				fm2.seeds = []
				s.farm = fm2
				out.text = "%s harvests: 5d10 %s + Farming = %d against the seeds; %d of %d plots harvested (%s)." % [who, str(rolls.rolls), score, kept, seeds2.size(), str(got)]
			"regrow":
				var injr: Array = s.get("injuries", [])
				var limb := ""
				for ij in injr:
					if str(ij) in ["Main Hand Injury", "Off Hand Injury", "Leg Injury", "Foot Injury"]:
						limb = str(ij)
						break
				injr.erase(limb)
				s.injuries = injr
				out.text = "%s regrows the limb%s." % [who, (" (" + limb + " gone)") if limb != "" else ""]
			"blackbird":
				s.blackbird_lost = false
				out.text = "%s builds a new Blackbird." % who
			"talisman":
				var tl: Array = s.get("talismans", []) if typeof(s.get("talismans")) == TYPE_ARRAY else []
				if str(detail.get("spell", "")) != "":
					tl.append(str(detail.spell))
				s.talismans = tl
				out.text = "%s inscribes a talisman: %s." % [who, str(rd.find("abilities", "trueAbilityId", str(detail.get("spell", ""))).get("name", "a Spell"))]
			"repair":
				out.text = "%s: %s%s." % [who, a.name, _detail_text(detail)]
				s = {}
			_:
				var roll := _judgment_roll(action, sheet, detail, dice)
				out.text = "%s: %s%s%s" % [who, a.name, _detail_text(detail), (" — " + roll) if roll != "" else ""]
				s = {}
		out.sheet = s
	if spent_ip > 0 and has_ability(sheet, rd, "good-fortune") and mode != "tracking":
		# Good Fortune: 500 Clim per interlude point spent
		var gs: Dictionary = out.sheet if not (out.sheet as Dictionary).is_empty() else sheet.duplicate(true)
		out.sheet = Encounter.adjust_sheet(rd, gs, 0, 0, 500 * spent_ip)
		out.text += " (Good Fortune: +%d Clim)" % (500 * spent_ip)
	entry.result = out.text
	(c.interlude.chars[key].done as Array).append(entry)
	c.add_log("interlude", out.text)
	return out


## The GM answers a request (approve mode).
static func answer(c: Campaign, rid: String, text: String) -> Dictionary:
	for r in c.interlude.get("requests", []):
		if str(r.id) == rid and str(r.status) == "waiting":
			r.answer = text
			r.status = "answered"
			var line := "GM to %s (%s): %s" % [str(r.name), str(ACTIONS[r.action].name), text]
			c.add_log("interlude", line)
			for e in c.interlude.chars.get(str(r.key), {}).get("done", []):
				if str(e.action) == str(r.action) and str(e.result).ends_with("waiting for the GM."):
					e.result = line
					break
			return r
	return {}


static func _detail_text(d: Dictionary) -> String:
	var parts := []
	for k in ["topic", "material", "injury", "items", "student", "note"]:
		if str(d.get(k, "")) != "":
			parts.append(str(d[k]))
	return (" (%s)" % ", ".join(parts)) if not parts.is_empty() else ""


static func _judgment_roll(action: String, sheet: Dictionary, detail: Dictionary, dice: Dice) -> String:
	var ch := Character.from_dict(sheet)
	match action:
		"research":
			var sk := str(detail.get("skill", "History"))
			if RulesConst.SKILLS.has(sk):
				return "%s counts as a natural 20: %d" % [sk, 20 + ch.skill_total(sk)]
		"appraise", "appraise_ws":
			var r := dice.d20()
			var wb := int(detail.get("workshop_bonus", 0))
			return "Appraise %d (d20 %d + %d%s)" % [r + ch.skill_total("Appraise") + wb, r, ch.skill_total("Appraise"), (" + %d workshop" % wb) if wb > 0 else ""]
		"shop":
			var best := "Negotiation"
			for sk2 in ["Intimidation", "Deception"]:
				if ch.skill_total(sk2) > ch.skill_total(best):
					best = sk2
			var r2 := dice.d20()
			return "%s %d (d20 %d + %d)" % [best, r2 + ch.skill_total(best), r2, ch.skill_total(best)]
		"investigate":
			return "if there is a lead, it's found"
	return ""
