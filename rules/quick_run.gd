class_name QuickRun
extends RefCounted
## Quick Play (DESIGN.txt "QUICK PLAY"): the game builds a run's skeleton from templates - a
## premise, 3-5 scenes, each a random map of a fitting kind plus (for fight scenes) an encounter
## from the bestiary sized to the party - and saves it as a normal campaign. The AI GM (Full GM)
## then runs it from that plan: it narrates, plays NPCs, asks for checks, starts each scene's
## planned fight ("fight" action), moves on ("scene") and ends the run ("finish").
## Part 1: one-shot runs. Endless runs, adaptive difficulty and the scripted GM come in part 2.

const DIFFICULTY := {"easy": {"label": "Easy", "ratio": 0.6}, "normal": {"label": "Normal", "ratio": 1.0},
	"hard": {"label": "Hard", "ratio": 1.5}, "deadly": {"label": "Deadly", "ratio": 2.2}}
const FOCUS := {"mix": "Mix: story, talking and checks between fights", "fights": "Mostly fights"}
const WIPE := {"mercy": "GM's mercy: a setback, the story goes on", "gameover": "Game over: the run ends"}
const LENGTH := {"oneshot": "One-shot (3-5 scenes)"}       # part 2: "endless"

## Premises. Scene purposes: talk (meet NPCs, get the hook), explore (obstacles, checks, clues),
## fight (a planned fight), boss (the last, bigger fight). Kinds are MapGen kinds.
## "pool": monster type words that fit (matched against the bestiary's type), "" = anything.
const PREMISES := [
	{"id": "rescue", "title": "The Taken", "hook": "Someone from a village has been carried off. Get them back alive.",
		"scenes": [["The village of %s", "village", "talk"], ["The woods road", "forest", "fight"], ["The tracker's trail", "swamp", "explore"], ["The captors' den", "cave", "boss"]],
		"pool": ["Humanoid", "Beast"]},
	{"id": "ruin", "title": "The Sealed Ruin", "hook": "An old ruin has opened after a quake, and things are crawling out of it.",
		"scenes": [["The dig camp at %s", "village", "talk"], ["The mountain pass", "pass", "fight"], ["The ruin's halls", "dungeon", "explore"], ["The sealed vault", "dungeon", "boss"]],
		"pool": ["Undead", "Construct", "Elemental", "Slime"]},
	{"id": "escort", "title": "The Long Road", "hook": "A merchant caravan needs guards to cross dangerous country.",
		"scenes": [["The market at %s", "village", "talk"], ["The forest crossing", "forest", "fight"], ["The dunes", "desert", "explore"], ["The bandit pass", "pass", "boss"]],
		"pool": ["Humanoid", "Insect", "Beast"]},
	{"id": "beast", "title": "The Beast of %s", "hook": "A monster has been killing livestock - and now people. The village wants it dead.",
		"scenes": [["The village of %s", "village", "talk"], ["The trampled fields", "forest", "explore"], ["The marsh", "swamp", "fight"], ["The beast's lair", "cave", "boss"]],
		"pool": ["Beast", "Insect", "Plant", "Dragon"]},
	{"id": "smugglers", "title": "Salt and Shadows", "hook": "Smugglers are using the coast to move something dangerous. Find out what, and stop them.",
		"scenes": [["The harbour of %s", "village", "talk"], ["The beach at night", "beach", "fight"], ["The smugglers' ship", "ship", "explore"], ["The sea cave", "cave", "boss"]],
		"pool": ["Humanoid", "Slime", "Beast"]},
	{"id": "rift", "title": "The Burning Rift", "hook": "A rift to a hellish place has torn open, and fiends are coming through.",
		"scenes": [["The shrine at %s", "village", "talk"], ["The scorched forest", "forest", "fight"], ["Beyond the rift", "hell", "explore"], ["The rift's heart", "hell", "boss"]],
		"pool": ["Fiend", "Elemental", "Undead"]},
]
const PLACES := ["Ashford", "Brindle", "Coldwater", "Dunhollow", "Eastmere", "Fallowmere", "Greywick", "Harrowgate",
	"Ironbrook", "Kettlemoor", "Larkhill", "Millbrook", "Northwold", "Oakmere", "Pinecrest", "Redfern"]
const DANGER_ORDER := ["F", "E", "D", "C", "B", "A", "S", "EX"]


## The plan: {"title", "hook", "premise", "place", "opts", "scenes": [{name, kind, purpose,
## enemies: [{monster, count, rank}], seed}], "step": 0, "done": false}.
## party: sheets (Character dicts); opts: {difficulty, focus, wipe, length, tone, level}.
static func plan(rd: RulesData, party: Array, opts: Dictionary, seed_value: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pr: Dictionary = PREMISES[rng.randi() % PREMISES.size()]
	var place: String = PLACES[rng.randi() % PLACES.size()]
	var title := str(pr.title)
	if "%s" in title:
		title = title % place
	var scenes: Array = []
	var src: Array = pr.scenes
	for i in src.size():
		var s: Array = src[i]
		var purpose: String = s[2]
		if str(opts.get("focus", "mix")) == "fights" and purpose == "explore":
			purpose = "fight"            # mostly fights: the exploring scene has a fight too
		var nm := str(s[0])
		if "%s" in nm:
			nm = nm % place
		scenes.append({"name": nm, "kind": s[1], "purpose": purpose, "seed": rng.randi() % 1000000,
			"enemies": [], "fought": false})
	var sc := party_sc(party)
	var ratio := float(DIFFICULTY.get(str(opts.get("difficulty", "normal")), DIFFICULTY.normal).ratio)
	for s in scenes:
		if s.purpose == "fight":
			s.enemies = encounter(rd, party.size(), sc, ratio, pr.pool, false, rng)
		elif s.purpose == "boss":
			s.enemies = encounter(rd, party.size(), sc, ratio * 1.3, pr.pool, true, rng)
	return {"title": title, "hook": pr.hook, "premise": pr.id, "place": place, "opts": opts.duplicate(),
		"scenes": scenes, "step": 0, "done": false, "seed": seed_value}


static func party_sc(party: Array) -> int:
	var t := 0
	for p in party:
		t += int(p.get("spirit_core", 0))
	return t / maxi(1, party.size())


## Monsters the party can face: danger letter at or below the party's (Encounter.danger_for).
static func _allowed(rd: RulesData, sc: int, pool: Array) -> Array:
	var top := DANGER_ORDER.find(Encounter.danger_for(sc))
	var all: Array = rd.get_list("monsters").filter(func(m):
		var d := DANGER_ORDER.find(Encounter.danger_letter(m))
		return d >= 0 and d <= top and not "(Summon)" in str(m.get("type", "")) \
			and CharacterBuilder.leading_int(m.get("hp", "0")) > 0)
	# leave out the odd ones far tougher than their rank and danger usually are (a 250 HP Heroic F
	# slime among 70 HP ones): the rank weights assume a typical monster of that rank
	var hps := {}
	for m in all:
		var k := "%s|%s" % [Encounter.rank_of(m), Encounter.danger_letter(m)]
		if not hps.has(k):
			hps[k] = []
		hps[k].append(CharacterBuilder.leading_int(m.get("hp", "0")))
	all = all.filter(func(m):
		var v: Array = hps["%s|%s" % [Encounter.rank_of(m), Encounter.danger_letter(m)]]
		v.sort()
		return CharacterBuilder.leading_int(m.get("hp", "0")) <= int(v[v.size() / 2]) * 2)
	var themed := all.filter(func(m): return pool.is_empty() or pool.any(func(w): return w in str(m.get("type", ""))))
	return themed if themed.size() >= 4 else all


## An encounter weighing about `ratio` x the party (Encounter.rate weights: grunt 0.25, heroic 1,
## boss 4). boss: one boss-rank monster leads (when one fits), the rest fill in around it.
static func encounter(rd: RulesData, n_players: int, sc: int, ratio: float, pool: Array, boss: bool, rng: RandomNumberGenerator) -> Array:
	var mons := _allowed(rd, sc, pool)
	var target := ratio * maxi(1, n_players)
	var out: Array = []
	var w := 0.0
	var by := {"grunt": [], "heroic": [], "boss": []}
	for m in mons:
		by[Encounter.rank_of(m)].append(m)
	if boss and not (by.boss as Array).is_empty() and float(Encounter.WEIGHT.boss) <= target * 1.25:
		var bm: Dictionary = by.boss[rng.randi() % by.boss.size()]
		out.append({"monster": str(bm.monsterId), "count": 1, "rank": "boss"})
		w += Encounter.WEIGHT.boss
	elif boss and not (by.heroic as Array).is_empty():
		var hm: Dictionary = by.heroic[rng.randi() % by.heroic.size()]
		out.append({"monster": str(hm.monsterId), "count": 1, "rank": "heroic"})
		w += Encounter.WEIGHT.heroic
	var guard := 0
	while w < target - 0.12 and guard < 40:
		guard += 1
		var left := target - w
		var rank := "heroic" if left >= 0.9 and not (by.heroic as Array).is_empty() else "grunt"
		if (by[rank] as Array).is_empty():
			rank = "heroic" if rank == "grunt" else "grunt"
		if (by[rank] as Array).is_empty():
			break
		# reuse a monster already in the fight half the time: packs read better than zoos
		var pick: Dictionary = {}
		for e in out:
			if str(e.rank) == rank and rng.randf() < 0.5:
				pick = e
				break
		if pick.is_empty() or int(pick.count) >= 6:
			var m: Dictionary = by[rank][rng.randi() % by[rank].size()]
			pick = {}
			for e in out:
				if str(e.monster) == str(m.monsterId):
					pick = e
			if pick.is_empty():
				pick = {"monster": str(m.monsterId), "count": 0, "rank": rank}
				out.append(pick)
		pick.count = int(pick.count) + 1
		w += float(Encounter.WEIGHT[rank])
	return out


## The plan as a campaign: one scene per plan scene (random map; party start on the left, enemy
## start squares on the right), the hook as a quest, AI GM on in Full GM mode with `ai_cfg`.
static func create_campaign(the_plan: Dictionary, catalog: Array, ai_cfg: Dictionary, root := "") -> Campaign:
	var c := Campaign.create("Quick Play - " + str(the_plan.title), root)
	var first_blank := str(c.scenes[0].id) if not c.scenes.is_empty() else ""
	for s in the_plan.scenes:
		var m := MapGen.build(str(s.kind), 30, 22, 0.45, int(s.seed), catalog)
		m.name = str(s.name)
		_mark_starts(m)
		var st := TableState.new()
		st.map = m
		s.id = c.add_scene(str(s.name), st.to_dict())
	if first_blank != "":
		c.remove_scene(first_blank)     # Campaign.create's empty "First scene"
	c.current_scene = str(the_plan.scenes[0].id)
	c.add_quest(str(the_plan.title), str(the_plan.hook))
	var ai := ai_cfg.duplicate()
	ai.enabled = true
	ai.mode = "full"
	ai.enemies = true
	ai.tone = str(the_plan.opts.get("tone", ai.get("tone", "heroic")))
	ai.outline = ""
	c.settings.ai = ai
	c.settings.quick = the_plan
	c.settings.interlude_mode = "auto"
	c.save()
	return c


## Start squares: party along the left edge, enemies along the right, on open ground.
static func _mark_starts(m: BattleMap) -> void:
	m.starts = {"party": [], "enemy": []}
	for side in ["party", "enemy"]:
		var xs := range(1, 6) if side == "party" else range(m.width - 2, m.width - 7, -1)
		for x in xs:
			for dy in range(0, m.height / 2):
				for y in [m.height / 2 - dy, m.height / 2 + dy]:
					if (m.starts[side] as Array).size() >= 8:
						break
					var c := Vector2i(x, y)
					if m.in_bounds(c) and m.terrain(c) == BattleMap.T.FLOOR and m.prop_at(c).is_empty():
						(m.starts[side] as Array).append([x, y])
			if (m.starts[side] as Array).size() >= 8:
				break


## What the AI GM sees about the run each turn (AiGm.state_text adds it).
static func plan_text(q: Dictionary, current_scene_name: String) -> String:
	var lines := []
	lines.append("QUICK PLAY RUN \"%s\": %s" % [q.title, q.hook])
	lines.append("You run this one-shot from the plan below, scene by scene. Keep it moving: a few exchanges per talk or explore scene, then move on.")
	var i := 0
	for s in q.scenes:
		i += 1
		var here: bool = str(s.name) == current_scene_name
		var what: String = {"talk": "meet NPCs and get the hook (no fight)", "explore": "obstacles, clues and skill checks (no planned fight)",
			"fight": "a fight", "boss": "the final fight"}.get(str(s.purpose), str(s.purpose))
		var foes := ""
		if not (s.enemies as Array).is_empty():
			foes = " Enemies waiting: %s." % ", ".join((s.enemies as Array).map(func(e): return "%d x %s" % [int(e.count), e.monster]))
			if bool(s.get("fought", false)):
				foes = " (fight done)"
		lines.append("%d. %s - %s.%s%s" % [i, s.name, what, foes, "  <- THE PARTY IS HERE" if here else ""])
	lines.append("When the party reaches a fight scene's enemies, use {\"type\": \"fight\"} (it places them and starts combat; don't spawn them yourself). When a scene's goal is done, move on with {\"type\": \"scene\", \"name\": \"<next scene>\"}. After the final fight: an award, a short ending, then {\"type\": \"finish\"}.")
	if str(q.opts.get("wipe", "mercy")) == "mercy":
		lines.append("If the whole party falls, the run goes on: they wake up captured, robbed or rescued, with a setback.")
	else:
		lines.append("If the whole party falls, the run ends.")
	return "\n".join(lines)


## The plan scene the campaign is on (by name), or {}.
static func current(q: Dictionary, scene_name: String) -> Dictionary:
	for s in q.get("scenes", []):
		if str(s.name) == scene_name:
			return s
	return {}
