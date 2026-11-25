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
}

## Order shown to players.
const ORDER := ["job", "train", "rest", "recover", "heal", "learn", "gather", "craft", "investigate",
	"research", "appraise", "shop", "mentor", "class_action", "mentor_errand"]

const GATHER_MATERIALS := ["Iron", "Pine", "Alchemy units", "Hunter (leather)", "Magical Fuel", "Food", "Junk"]


## Starts an interlude: every character gets `ip` interlude points and as many errand points.
## Unspent IP from the last interlude is lost (rulebook).
static func start(c: Campaign, ip: int, party: Array) -> void:
	var chars := {}
	for p in party:
		chars[str(p.key)] = {"name": str(p.name), "ip": ip, "ep": ip, "done": []}
	c.interlude = {"active": true, "ip": ip, "arc": int(c.interlude.get("arc", 0)) + 1, "chars": chars, "requests": []}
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
	elif int(me.ip) < int(a.ip):
		return {"ok": false, "why": "no IP left"}
	var inj: Array = sheet.get("injuries", []) if typeof(sheet.get("injuries")) == TYPE_ARRAY else []
	match action:
		"recover":
			if inj.is_empty():
				return {"ok": false, "why": "no injuries"}
		"mentor":
			if not has_mastery(sheet):
				return {"ok": false, "why": "needs a mastered class"}
		"heal":
			var ch := Character.from_dict(sheet)
			var has_kit := (sheet.get("items", {}) as Dictionary).keys().any(func(k): return "surgery-kit" in str(k)) if typeof(sheet.get("items")) == TYPE_DICTIONARY else false
			var healer := ch.abilities.any(func(id): return "heal" in str(rd.find("abilities", "indexId", str(id)).get("name", "")).to_lower())
			if not healer and not (int(ch.skills.get("Medicine", 0)) >= 5 and has_kit):
				return {"ok": false, "why": "needs a healing ability, or 5+ Medicine and a surgery kit"}
	return {"ok": true, "why": ""}


## Spends the points for an action (errands use errand points first).
static func spend(c: Campaign, key: String, action: String) -> void:
	var me: Dictionary = c.interlude.chars[key]
	var a: Dictionary = ACTIONS[action]
	if bool(a.get("errand", false)):
		if int(me.ep) > 0:
			me.ep = int(me.ep) - 1
		else:
			me.ip = int(me.ip) - 1
	else:
		me.ip = int(me.ip) - int(a.ip)


## Resolves an action. Returns {"sheet": new sheet ({} = unchanged), "target_sheet": for Heal
## Injury, "text": log line, "request": true if it went to the GM}. `detail` holds the choice
## (an injury, a material, a topic + skill, a class id...). `dice` rolls checks in auto mode.
static func resolve(rd: RulesData, c: Campaign, key: String, action: String, sheet: Dictionary,
		detail: Dictionary, dice: Dice, mode: String, target_sheet := {}) -> Dictionary:
	var who := str(sheet.get("name", "?"))
	var a: Dictionary = ACTIONS[action]
	var out := {"sheet": {}, "target_sheet": {}, "text": "", "request": false}
	var entry := {"action": action, "name": a.name, "detail": detail, "result": ""}
	spend(c, key, action)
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
				out.text = "%s rests: +%d temporary HP and +%d temporary Mana at the next adventure." % [who, int(s.temp_hp), int(s.temp_mana)]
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
			_:
				var roll := _judgment_roll(action, sheet, detail, dice)
				out.text = "%s: %s%s%s" % [who, a.name, _detail_text(detail), (" — " + roll) if roll != "" else ""]
				s = {}
		out.sheet = s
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
		"appraise":
			var r := dice.d20()
			return "Appraise %d (d20 %d + %d)" % [r + ch.skill_total("Appraise"), r, ch.skill_total("Appraise")]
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
