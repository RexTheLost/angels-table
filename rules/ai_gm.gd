class_name AiGm
extends RefCounted
## The AI GM's side of the rules (step 11): what the model is told, the state it sees, reading its
## answer and checking every action it asks for. It never rolls and never edits numbers: it asks
## for checks, spawns monsters from the bestiary, starts fights, gives awards, keeps quests and
## notes - and the host applies only what passes these checks.

const TONES := {"heroic": "heroic adventure: bold, hopeful, exciting",
	"grim": "grim and dangerous: tense, costly choices, a dark world",
	"comedic": "light and funny: absurd situations, banter, but real stakes",
	"mystery": "mystery and intrigue: clues, secrets, suspicious NPCs"}
const ACTION_TYPES := ["check", "save", "spawn", "combat", "award", "quest", "note", "scene", "fight", "finish"]   # fight / finish: Quick Play runs
const MAX_MONSTERS := 30
const HISTORY := 6                   # past exchanges kept in the prompt


static func system_prompt(rd: RulesData, mode: String, tone: String, monsters: Array, quick := false) -> String:
	var role := "You are the Game Master and run the whole game: the world, the NPCs, the enemies and the story." if mode == "full" \
		else "You are a co-GM helping a human Game Master: describe scenes, voice NPCs and suggest what happens; the human GM approves anything with rules effects."
	return """%s The game is the Angel's Sword RPG, set in the world of Lyr. Tone: %s.
Rules: you never roll dice and never change HP, stats or numbers yourself. Ask for checks instead and react to their results. Keep the players in control of their characters: never decide what a player character does or says.
Answer with ONE JSON object and nothing else:
{"narration": "2 to 6 sentences to the players about what happens", "actions": []}
Each action is one of:
{"type": "check", "who": "<character name>", "skill": "<skill>", "dc": 10}   (difficulty 10 easy, 15 professional, 20 expert, 25, 30)
{"type": "save", "who": "<character name>", "dc": 14}
{"type": "spawn", "monster": "<monster id>", "count": 2}
{"type": "combat", "start": true}
{"type": "award", "exp": 100, "clim": 0}
{"type": "quest", "title": "<quest>", "done": false}
{"type": "note", "text": "<something to remember for later>"}
{"type": "scene", "name": "<scene name>"}
Skills: %s.
Monsters you may use (id: name, danger): %s.
Use few actions. Ask for a check when the outcome of something a character tries is uncertain. Start combat only when a fight really begins (spawn the enemies first).%s""" % [
		role, TONES.get(tone, TONES.heroic), ", ".join(RulesConst.SKILLS.keys()),
		"; ".join(monsters.map(func(m): return "%s: %s, %s" % [m.monsterId, m.name, m.get("dangerLevel", "?")])),
		QUICK_ACTIONS if quick else ""]


## Bestiary entries the model may spawn: the lower danger grades first.
static func monster_menu(rd: RulesData) -> Array:
	var order := ["F", "F+", "E", "D", "D+", "C"]
	var all: Array = Encounter.typical(rd.get_list("monsters").filter(func(m): return order.has(str(m.get("dangerLevel", "")))))
	all.sort_custom(func(a, b): return order.find(str(a.dangerLevel)) < order.find(str(b.dangerLevel)))
	return all.slice(0, MAX_MONSTERS)


## The state block for one turn: where the party is, who they are, what's going on.
static func state_text(table: Node, c: Campaign, outline: String) -> String:
	var lines := []
	if c:
		lines.append("Campaign: %s. Scene: %s. Session %d." % [c.name, str(c.scene(c.current_scene).get("name", "?")), c.session])
		var scenes := c.scenes.map(func(s): return str(s.name))
		lines.append("Scenes you can move the party to: %s." % ", ".join(scenes))
	if outline.strip_edges() != "":
		lines.append("The GM's outline: %s" % outline.strip_edges())
	if c and typeof(c.settings.get("quick")) == TYPE_DICTIONARY:
		lines.append(QuickRun.plan_text(c.settings.quick, str(c.scene(c.current_scene).get("name", ""))))
	lines.append("Party:")
	for t in table.state.tokens:
		if str(t.get("kind", "")) != "pc":
			continue
		var ch: Character = table.characters.get(int(t.id))
		var extra := ""
		if ch:
			extra = " (%s %s, classes: %s)" % [ch.race_name, ch.subrace_name, ", ".join(ch.class_steps.keys())]
		var inj: Array = t.get("injuries", [])
		lines.append("- %s: HP %d/%d%s%s" % [t.name, int(t.hp), int(t.max_hp), extra, ("; injuries: " + ", ".join(inj)) if not inj.is_empty() else ""])
	var foes: Array = table.state.tokens.filter(func(t): return str(t.get("side", "")) == "enemy" and int(t.get("hp", 0)) > 0)
	if not foes.is_empty():
		lines.append("Enemies here: %s." % ", ".join(foes.map(func(t): return "%s (HP %d/%d)" % [t.name, int(t.hp), int(t.max_hp)])))
	lines.append("In combat: %s." % ("yes" if table.in_combat() else "no"))
	if c:
		var open_q := c.quests.filter(func(q): return not bool(q.done)).map(func(q): return str(q.title))
		if not open_q.is_empty():
			lines.append("Open quests: %s." % ", ".join(open_q))
		var sums := c.sessions.filter(func(s): return str(s.get("summary", "")) != "").map(func(s): return "Session %d: %s" % [int(s.n), s.summary])
		if not sums.is_empty():
			lines.append("Story so far: %s" % " ".join(sums.slice(maxi(0, sums.size() - 4))))
		var notes := c.notes.slice(maxi(0, c.notes.size() - 6)).map(func(n): return str(n.text))
		if not notes.is_empty():
			lines.append("Your notes: %s" % " / ".join(notes))
		var recent := c.log.slice(maxi(0, c.log.size() - 10)).map(func(l): return str(l.text))
		if not recent.is_empty():
			lines.append("Recent events: %s" % " ".join(recent))
	return "\n".join(lines)


## The round's message: what each player declared and the check results since the last answer.
static func round_text(declared: Dictionary, results: Array, extra := "") -> String:
	var lines := []
	if not declared.is_empty():
		lines.append("The players this round:")
		for who in declared:
			lines.append("- %s: %s" % [who, str(declared[who])])
	if not results.is_empty():
		lines.append("Check results:")
		for r in results:
			lines.append("- %s" % str(r))
	if extra != "":
		lines.append(extra)
	if lines.is_empty():
		lines.append("Begin (or continue) the scene.")
	return "\n".join(lines)


## The model's answer: {"narration", "actions", "error"} (tolerates text around the JSON).
static func parse(text: String) -> Dictionary:
	var s := text.strip_edges()
	var a := s.find("{")
	var b := s.rfind("}")
	if a < 0 or b <= a:
		return {"narration": s.left(1200), "actions": [], "error": "no JSON object"}
	var d = JSON.parse_string(s.substr(a, b - a + 1))
	if typeof(d) != TYPE_DICTIONARY:
		return {"narration": "", "actions": [], "error": "the JSON couldn't be read"}
	var acts: Array = []
	if typeof(d.get("actions")) == TYPE_ARRAY:
		for x in d.actions:
			if typeof(x) == TYPE_DICTIONARY:
				acts.append(x)
	return {"narration": str(d.get("narration", "")).strip_edges().left(2000), "actions": acts, "error": ""}


## The party token a name points at ("Rhea" finds "Rhea Unvale"), or {}.
static func find_pc(table: Node, who: String) -> Dictionary:
	var w := who.strip_edges().to_lower()
	if w == "":
		return {}
	for t in table.state.tokens:
		if str(t.get("kind", "")) == "pc" and str(t.name).to_lower() == w:
			return t
	for t in table.state.tokens:
		if str(t.get("kind", "")) == "pc" and (str(t.name).to_lower().begins_with(w) or w.begins_with(str(t.name).to_lower().split(" ")[0])):
			return t
	return {}


static func find_skill(name: String) -> String:
	for sk in RulesConst.SKILLS:
		if str(sk).to_lower() == name.strip_edges().to_lower():
			return sk
	return ""


static func find_monster(rd: RulesData, ref: String) -> Dictionary:
	var r := ref.strip_edges().to_lower()
	for m in rd.get_list("monsters"):
		if str(m.monsterId) == r or str(m.name).to_lower() == r:
			return m
	return {}


## Checks one action: "" if it may happen, else why not.
static func check_action(a: Dictionary, table: Node, c: Campaign) -> String:
	var t := str(a.get("type", ""))
	match t:
		"check":
			if find_pc(table, str(a.get("who", ""))).is_empty():
				return "check: no character called %s" % str(a.get("who", ""))
			if find_skill(str(a.get("skill", ""))) == "":
				return "check: %s isn't a skill (use one of the list)" % str(a.get("skill", ""))
		"save":
			if find_pc(table, str(a.get("who", ""))).is_empty():
				return "save: no character called %s" % str(a.get("who", ""))
		"spawn":
			if find_monster(table.rd, str(a.get("monster", ""))).is_empty():
				return "spawn: %s isn't in the monster list" % str(a.get("monster", ""))
		"combat":
			if bool(a.get("start", true)) and table.in_combat():
				return "combat: a fight is already running"
		"award":
			if int(a.get("exp", 0)) < 0 or int(a.get("exp", 0)) > 1000 or int(a.get("clim", 0)) < 0 or int(a.get("clim", 0)) > 20000:
				return "award: EXP 0-1000, Clim 0-20000"
		"quest":
			if str(a.get("title", "")).strip_edges() == "":
				return "quest: needs a title"
		"note":
			if str(a.get("text", "")).strip_edges() == "":
				return "note: needs text"
		"scene":
			if c == null:
				return "scene: not a campaign"
			var found := false
			for s in c.scenes:
				if str(s.name).to_lower() == str(a.get("name", "")).strip_edges().to_lower():
					found = true
			if not found:
				return "scene: there is no scene called %s" % str(a.get("name", ""))
		"fight":
			var q := quick_of(c)
			if q.is_empty():
				return "fight: only in a Quick Play run (use spawn + combat)"
			if table.in_combat():
				return "fight: a fight is already running"
			var s := QuickRun.current(q, str(c.scene(c.current_scene).get("name", "")))
			if (s.get("enemies", []) as Array).is_empty() or bool(s.get("fought", false)):
				return "fight: this scene has no planned fight left (move on with scene, or spawn + combat)"
		"finish":
			if quick_of(c).is_empty():
				return "finish: only in a Quick Play run"
		_:
			return "unknown action type %s" % t
	return ""


## The Quick Play plan (QuickRun.plan) of a campaign, or {}.
static func quick_of(c: Campaign) -> Dictionary:
	return c.settings.quick if c != null and typeof(c.settings.get("quick")) == TYPE_DICTIONARY else {}


## Human-readable line for an action (log and co-GM proposals).
static func describe(a: Dictionary) -> String:
	match str(a.get("type", "")):
		"check":
			return "%s makes a %s check (DC %d)" % [a.get("who", "?"), a.get("skill", "?"), int(a.get("dc", 15))]
		"save":
			return "%s makes a save (DC %d)" % [a.get("who", "?"), int(a.get("dc", 14))]
		"spawn":
			return "%d x %s appear%s" % [maxi(1, int(a.get("count", 1))), a.get("monster", "?"), "" if maxi(1, int(a.get("count", 1))) > 1 else "s"]
		"combat":
			return "A fight starts" if bool(a.get("start", true)) else "The fight ends"
		"award":
			return "Award: %d EXP%s" % [int(a.get("exp", 0)), (", %d Clim" % int(a.get("clim", 0))) if int(a.get("clim", 0)) > 0 else ""]
		"quest":
			return ("Quest done: %s" if bool(a.get("done", false)) else "New quest: %s") % a.get("title", "?")
		"note":
			return "Note: %s" % a.get("text", "")
		"scene":
			return "Move to the scene: %s" % a.get("name", "?")
		"fight":
			return "The scene's enemies attack"
		"finish":
			return "The run is over"
	return str(a)


## Co-GM: actions with rules effects wait for the human GM; notes don't.
static func needs_confirm(a: Dictionary) -> bool:
	return str(a.get("type", "")) != "note"


# ---------------------------------------------------------------- enemy turns

static func enemy_prompt(enemy: Dictionary, options: Array, tone: String) -> String:
	var lines := ["It is %s's turn in a fight (tone: %s). Pick ONE option for it and describe it in one sentence." % [enemy.name, TONES.get(tone, TONES.heroic)],
		"Options:"]
	for i in options.size():
		lines.append("%d) %s" % [i + 1, str(options[i].label)])
	lines.append('Answer with ONE JSON object: {"option": <number>, "narration": "<one sentence>"}')
	return "\n".join(lines)


## The option number the model picked (1-based in its answer), or -1.
static func parse_option(text: String, count: int) -> Dictionary:
	var p := parse(text)
	var s := text.strip_edges()
	var a := s.find("{")
	var b := s.rfind("}")
	var n := -1
	if a >= 0 and b > a:
		var d = JSON.parse_string(s.substr(a, b - a + 1))
		if typeof(d) == TYPE_DICTIONARY:
			n = int(d.get("option", -1)) - 1
	return {"index": n if n >= 0 and n < count else -1, "narration": str(p.narration)}


const QUICK_ACTIONS := """
Quick Play actions (this is a planned run):
{"type": "fight"}   (the current scene's planned enemies appear and the fight starts)
{"type": "finish"}  (the run is over: use after the ending)"""


## "a" or "an" before a word ("an Insight check").
static func article(word: String) -> String:
	return "an" if word.length() > 0 and "AEIOUaeiou".contains(word[0]) else "a"


# ---------------------------------------------------------------- Hybrid: the model narrates

## Hybrid split: the scripted GM decides what happens, the model only writes it up.
static func narrator_prompt(tone: String) -> String:
	return "You are the narrator of a tabletop RPG run (tone: %s). The game has already decided what happens; you only tell it, vividly, in 2 to 5 sentences of plain prose, second person plural for the party. Keep every fact you are given: names, places, who must make which check, results and rewards. Give NPCs a line of speech in quotes when they talk. No lists, no headings, no JSON, no rules talk, nothing about dice." % TONES.get(tone, TONES.heroic)


## What to narrate: the run, the scene, what the players did, the rolls, the game's own draft
## (the scripted text) and the checks / events that follow.
static func narrate_text(q: Dictionary, scene_name: String, party: Array, declared: Dictionary, results: Array, extra: String, draft: String, actions: Array, recent: Array) -> String:
	var lines: Array = []
	lines.append("Run: \"%s\" - %s" % [q.get("title", ""), q.get("hook", "")])
	lines.append("Scene: %s. Party: %s." % [scene_name, ", ".join(party)])
	if not recent.is_empty():
		lines.append("Already told (do NOT repeat or re-describe it, carry on from it): " + " / ".join(recent))
	for who in declared:
		lines.append("%s does: %s" % [who, declared[who]])
	if not results.is_empty():
		lines.append("Rolls: " + "; ".join(results))
	if extra != "":
		lines.append("Note: " + extra)
	var follows: Array = []
	for a in actions:
		if str(a.get("type", "")) != "note":
			follows.append(describe(a))
	lines.append("The game's draft of this beat (rewrite it, keep its facts): " + draft)
	if not follows.is_empty():
		lines.append("Right after your text: %s. Lead into that." % "; ".join(follows))
	lines.append("Write the narration now.")
	return "\n".join(lines)


## A model's narration cleaned up (quotes, "GM:" labels, a stray JSON wrapper); "" if unusable.
static func clean_narration(text: String) -> String:
	var t := text.strip_edges()
	if t.begins_with("{"):
		t = str(parse(t).narration)
	for p in ["GM:", "Narrator:", "Narration:", "**GM:**"]:
		if t.begins_with(p):
			t = t.trim_prefix(p).strip_edges()
	if t.length() > 2 and t.begins_with("\"") and t.ends_with("\"") and t.count("\"") == 2:
		t = t.substr(1, t.length() - 2)
	t = t.replace("[", "(").replace("]", ")").replace("**", "").replace("*", "")      # no BBCode or markdown from the model
	return t.left(1500) if t.length() >= 20 else ""


## The "narration" text of a JSON answer that is still arriving ("" until it starts).
static func partial_narration(text: String) -> String:
	var k := text.find("\"narration\"")
	if k < 0:
		return ""
	var i := text.find("\"", text.find(":", k + 11) + 1)
	if i < 0:
		return ""
	var out := ""
	i += 1
	while i < text.length():
		var ch := text[i]
		if ch == "\\":
			if i + 1 >= text.length():
				break
			var n := text[i + 1]
			out += {"n": "\n", "t": " ", "\"": "\"", "\\": "\\", "/": "/"}.get(n, "")
			i += 2
			continue
		if ch == "\"":
			break
		out += ch
		i += 1
	return out


## One short flavour sentence for a move the game already picked (enemy turns: the game decides).
static func flavour_prompt(who: Dictionary, label: String, tone: String) -> String:
	return "Tabletop RPG fight (tone: %s). %s does this: %s. Describe it in ONE short vivid sentence, present tense, no dice or numbers." % [TONES.get(tone, TONES.heroic), who.get("name", "?"), label]
