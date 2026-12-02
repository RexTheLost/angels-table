class_name ScriptedGm
extends RefCounted
## The no-AI GM for Quick Play runs (DESIGN.txt "QUICK PLAY"): answers exactly like the model would
## ({"narration", "actions"}), from the run plan (QuickRun), the scene's stage and the round's
## declarations / check results, using template text varied by premise, map kind and tone
## (seeded: the same run reads the same, scenes don't read alike). Everything it asks for goes
## through AiDirector's usual checks. No model, no network.
##
## Each plan scene walks through stages, kept in plan.script[<scene index>]:
##   talk:    arrive (hook + a social check)  -> checks (outcome, move on)
##   explore: arrive (obstacle + 1-2 checks)  -> checks (outcome, move on)
##   fight / boss: arrive ("fight")           -> fighting (aftermath + award, move on / the ending)
## Moving on folds the next scene's arrival into the same answer, so the run never stalls
## waiting for someone to type. A wipe (GM's mercy) gets a setback, then the run moves on.

const DC := {"easy": 10, "normal": 15, "hard": 15, "deadly": 20}
const EXP_FIGHT := 100
const EXP_BOSS := 150
const EXP_END := 100

const HOOKS := {
	"rescue": ["An old woman pushes through the crowd and grabs your sleeve. \"They took my grandson in the night. The tracks lead out past the mill. Please.\"",
		"The village headman meets you at the well, grey with worry. \"Three nights ago something carried off the miller's girl. No one here can follow where it went.\""],
	"ruin": ["The dig foreman waves you over, mud to the knees. \"The quake opened a door we never found in ten years of digging. Two of my lads went in. Only one came out, and he won't stop shaking.\"",
		"A scholar in a torn coat clutches a rubbing of strange letters. \"The seal is broken. Whatever was locked in that ruin was locked in for a reason. Someone has to close it.\""],
	"escort": ["A stout merchant counts coins into your palm. \"Half now, half at the far side of the pass. Bandits have taken three caravans this month. I'd rather not be the fourth.\"",
		"The caravan master looks you over and nods. \"You'll do. Keep the wagons rolling and the horses alive, and there's a bonus in it.\""],
	"beast": ["The reeve shows you a fence post snapped like a twig and the deep clawed tracks around it. \"First the sheep. Then old Harl. It comes from the marsh, and it's getting bolder.\"",
		"A hunter with a bandaged arm spits on the ground. \"I put two arrows in it and it didn't even slow down. The village has a purse for its head. I'm done trying.\""],
	"smugglers": ["The harbourmaster speaks low, glancing at the docks. \"Lights on the beach every new moon, and crates no one will name. Whatever they're moving, it's making people sick.\"",
		"A customs officer slides a broken vial across the table; it still smokes. \"Found this on a dead dockhand. The smugglers are moving something nasty. Find out what, and stop them.\""],
	"rift": ["The shrine keeper's hands shake as she points east, where the sky glows red at night. \"The rift opened at the old standing stones. Things are coming through it. Burning things.\"",
		"A wounded acolyte gasps out the news: \"The wardstones have cracked. Fiends walk the forest road. The rift must be closed before it widens.\""],
}
const ENDINGS := {
	"rescue": ["The captive stumbles into the light, alive. Back in the village, a grandmother weeps and hugs every one of you in turn.",
		"You lead the rescued home under the stars. By morning the whole village knows your names."],
	"ruin": ["With the last guardian fallen, the vault's seal grinds shut again. The ruin falls quiet, and the dig camp cheers your return.",
		"Dust settles in the sealed vault. Whatever stirred here sleeps once more, and the scholars are already arguing over what you found."],
	"escort": ["The wagons roll out of the pass at dawn. The merchant pays in full, and then some.",
		"The caravan reaches the far side without losing a wheel. The merchant swears to tell every trader on the road about you."],
	"beast": ["The beast lies still at last. The village will be telling this story for a generation, and the reeve pays the purse gladly.",
		"You drag proof of the kill back to the village. That night there is a feast, and no one locks their doors."],
	"smugglers": ["The smugglers' cargo sinks beneath the waves, and the ringleader's ledger names everyone who paid for it. The harbour sleeps easier.",
		"The sea cave falls silent. The vile cargo is destroyed and the coast is safe again, for now."],
	"rift": ["The rift shudders and seals with a thunderclap. The red glow fades from the sky, and the shrine bells ring out across the valley.",
		"With the rift's heart destroyed, the tear in the world closes. The forest is scorched, but it will grow back."],
}
const ARRIVE := {
	"village": ["Smoke rises from chimneys and dogs bark as you walk into %s.", "Market stalls and muddy lanes: %s is busier than you expected.", "Faces turn as you arrive in %s. Strangers are news here."],
	"forest": ["Old trees close in overhead, and the light turns green and dim.", "The path winds between mossy trunks. Somewhere a bird stops singing.", "Branches creak in the wind. Every shadow could hide something."],
	"swamp": ["Your boots sink into black mud. Mist hangs low over the reeds.", "The marsh stinks of rot. Things plop into the water as you pass.", "Twisted trees rise from still, dark water."],
	"pass": ["The trail climbs between grey cliffs, the wind howling through the gap.", "Loose stones skitter down the slope with every step.", "Snow dusts the high rocks. It's a long way down on either side."],
	"dungeon": ["Cold stone halls stretch into darkness. Your footsteps echo.", "Ancient carvings line the walls, worn smooth by time.", "The air is stale and still. No one has walked here in an age."],
	"cave": ["Water drips somewhere deep in the dark. The cave smells of animals and old bones.", "The tunnel opens into a wide cavern, its roof lost in shadow.", "Your light catches glittering rock, and scratch marks on the walls."],
	"desert": ["Heat shimmers over endless dunes. The sun is merciless.", "Wind hisses across the sand, erasing your tracks as you make them.", "Bleached bones stick out of a dune like a warning."],
	"beach": ["Waves crash on the shore under a cold moon.", "Wet sand and black rocks. Lantern light flickers far down the beach.", "The tide is going out, leaving tide pools and stranded weed."],
	"ship": ["The deck rolls under your feet. Ropes creak and the hull groans.", "Crates are lashed everywhere on deck. Someone was in a hurry.", "Salt spray stings your eyes as you climb aboard."],
	"hell": ["The ground glows with cracks of fire. The air tastes of ash.", "Red light and screaming wind. Nothing here was meant for mortals.", "Black rock and rivers of lava stretch to a burning horizon."],
	"heaven": ["White stone and golden light. It is too quiet.", "Clouds drift beneath marble walkways.", "Light pours from everywhere and nowhere."],
}
const OBSTACLES := {
	"forest": [["A fallen tree blocks the trail, and the tracks vanish beyond it.", ["Survival", "Perception"]], ["The path splits three ways, all overgrown.", ["Survival", "Perception"]]],
	"swamp": [["The only way across is a rotten log over deep, black water.", ["Athletics", "Perception"]], ["The trail sinks into bog. One wrong step and you'll be stuck.", ["Survival", "Athletics"]]],
	"pass": [["A rockslide has buried the trail. You'll have to climb around it.", ["Athletics", "Survival"]], ["Fresh tracks and a cold campfire: someone is watching the pass.", ["Perception", "Stealth"]]],
	"dungeon": [["A sealed door covered in glowing runes bars the way.", ["Magic", "History"]], ["The floor ahead is cracked and loose. Something clicks under your foot.", ["Perception", "Roguecraft"]]],
	"cave": [["The tunnel narrows to a crawl, and the air grows thin.", ["Athletics", "Survival"]], ["Bones and fresh scratch marks. Something lairs here.", ["Perception", "Stealth"]]],
	"desert": [["A sandstorm rolls in, blotting out the sun.", ["Survival", "Athletics"]], ["The water skins are running low and the dunes all look the same.", ["Survival", "Perception"]]],
	"beach": [["Lanterns move along the shore. You need to get closer unseen.", ["Stealth", "Perception"]], ["The tide is coming in fast over the rocks.", ["Athletics", "Survival"]]],
	"ship": [["The crew is below deck. The hold is locked and guarded.", ["Stealth", "Roguecraft"]], ["The captain's log is written in some kind of code.", ["Linguistics", "Insight"]]],
	"hell": [["The heat is crushing, and the ground shifts like a living thing.", ["Athletics", "Magic"]], ["Burning sigils hang in the air, warding the way forward.", ["Magic", "Religion"]]],
	"village": [["The villagers whisper behind their hands and won't meet your eyes.", ["Insight", "Negotiation"]]],
	"heaven": [["A golden barrier hums across the path.", ["Magic", "Religion"]]],
}
const SOCIAL := ["Insight", "Negotiation", "Perception"]
const TALK_OK := ["You get the whole story, and a useful detail besides: where to start looking.", "They trust you. You learn the way, and what's waiting there.", "You read the situation well and leave with a clear lead."]
const TALK_BAD := ["You only get half the story, and the rest is rumour. Still, you know where to go.", "They're too scared to say much. You'll have to find the rest yourselves.", "The trail is muddled, but there's only one road out of here."]
const EXPLORE_OK := ["You make it through cleanly, and quicker than you hoped.", "Good work: you're past it with nothing worse than tired legs.", "You find the way, and a sign that you're on the right track."]
const EXPLORE_BAD := ["It costs you time and a few bruises to your pride, but you get through.", "It goes badly for a while: you lose your way, and your enemies gain an hour on you.", "You're through, cold, soaked and grumbling, and anything ahead may have heard you coming."]
const FIGHT_START := ["Movement ahead: enemies! Weapons out!", "A shout, then the sound of steel. You've been spotted!", "They come at you out of nowhere. Fight!"]
const BOSS_START := ["Here it is, at last: the heart of it all. It sees you, and it attacks!", "This is what you came for. There's no turning back now.", "The final foe rises to meet you. Steel yourselves!"]
const AFTER := ["The last enemy falls. You catch your breath and check your wounds.", "Silence, except for your own breathing. You've won this one.", "It's over. Bloodied but standing, you gather yourselves."]
const MERCY := ["Darkness. You wake bound and aching, your purses lighter. Your captors argued over you, and that's what saved you. You slip your bonds and press on.",
	"You come to in a stranger's hut: a hermit dragged you out of there. You're battered and your pride is worse, but you're alive, and the job isn't done.",
	"When you wake, your foes are gone and so are your coins. Everything hurts. But you're breathing, and there's still a chance to finish this."]
const ACK := ["%s acts on that.", "%s's plan plays out.", "%s does just that.", "The world answers %s."]
const TONE_LINE := {
	"heroic": ["Your hearts beat a little faster.", "This is what heroes are made of.", ""],
	"grim": ["Somewhere, a crow calls. It sounds like a warning.", "No one said this would be clean.", ""],
	"comedic": ["Somebody's stomach rumbles at the worst possible moment.", "A goat watches you judgementally.", ""],
	"mystery": ["Something about this doesn't add up.", "You can't shake the feeling you're being watched.", ""],
}


## The answer for this round: {"narration", "actions", "error": ""}.
## tb: the table (party, combat); c: the campaign (settings.quick = the plan).
static func answer(tb: Node, c: Campaign, declared: Dictionary, results: Array, extra := "") -> Dictionary:
	var q: Dictionary = AiGm.quick_of(c)
	if q.is_empty():
		return {"narration": "The scripted GM only runs Quick Play runs.", "actions": [], "error": ""}
	var names: Array = tb.state.tokens.filter(func(t): return str(t.get("kind", "")) == "pc").map(func(t): return str(t.name))
	return step(q, str(c.scene(c.current_scene).get("name", "")), names, declared, results, extra, tb.in_combat())


## The rules-free core (unit-tested): what happens next in scene `scene_name` of plan `q`.
static func step(q: Dictionary, scene_name: String, names: Array, declared: Dictionary, results: Array, extra: String, in_combat := false) -> Dictionary:
	var idx := _index(q, scene_name)
	if idx < 0:
		idx = 0
	if not q.has("script"):
		q.script = {}
	var st: Dictionary = q.script
	var key := str(idx)
	var stage := str(st.get(key, "arrive"))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([int(q.get("seed", 0)), idx, stage, results.size()])
	var s: Dictionary = q.scenes[idx]
	var parts: Array = []
	var actions: Array = []
	for who in declared:
		parts.append(_pick(rng, ACK) % str(who))
	var low := extra.to_lower()
	if in_combat:
		parts.append("The fight goes on: finish it first!")
		return _out(parts, actions)
	if "defeated" in low:
		parts.append(_pick(rng, MERCY))
		_move_on(q, idx, names, rng, parts, actions, true)
		return _out(parts, actions)
	match stage:
		"arrive":
			_arrive(q, idx, names, rng, parts, actions)
		"checks":
			if results.is_empty():
				parts.append("Roll the checks the GM asked for, then the story goes on.")
				return _out(parts, actions)
			var ok := results.filter(func(r): return "success" in str(r)).size()
			var good := ok * 2 >= results.size()
			if str(s.purpose) == "talk":
				parts.append(_pick(rng, TALK_OK if good else TALK_BAD))
			else:
				parts.append(_pick(rng, EXPLORE_OK if good else EXPLORE_BAD))
			_move_on(q, idx, names, rng, parts, actions, false)
		"fighting":
			if "fight is over" in low or bool(s.get("fought", false)):
				parts.append(_pick(rng, AFTER))
				actions.append({"type": "award", "exp": EXP_BOSS if str(s.purpose) == "boss" else EXP_FIGHT})
				_move_on(q, idx, names, rng, parts, actions, false)
			else:
				parts.append(_pick(rng, FIGHT_START))
				actions.append({"type": "fight"})
		"regroup", "done":
			_move_on(q, idx, names, rng, parts, actions, false)
	return _out(parts, actions)


static func _out(parts: Array, actions: Array) -> Dictionary:
	return {"narration": " ".join(parts.filter(func(p): return str(p) != "")), "actions": actions, "error": ""}


static func _index(q: Dictionary, scene_name: String) -> int:
	var sc: Array = q.get("scenes", [])
	for i in sc.size():
		if str(sc[i].name) == scene_name:
			return i
	return -1


static func _pick(rng: RandomNumberGenerator, a: Array):
	return a[rng.randi() % a.size()] if not a.is_empty() else ""


static func _dc(q: Dictionary) -> int:
	return int(DC.get(str(q.get("opts", {}).get("difficulty", "normal")), 15))


## A scene's opening: the place, then what it holds (the hook and a social check, an obstacle and
## its checks, or the fight).
static func _arrive(q: Dictionary, idx: int, names: Array, rng: RandomNumberGenerator, parts: Array, actions: Array) -> void:
	var s: Dictionary = q.scenes[idx]
	var kind := str(s.kind)
	var arr := str(_pick(rng, ARRIVE.get(kind, ARRIVE.forest)))
	if "%s" in arr:
		arr = arr % str(q.get("place", "the village"))
	parts.append(arr)
	var tone: Array = TONE_LINE.get(str(q.get("opts", {}).get("tone", "heroic")), TONE_LINE.heroic)
	match str(s.purpose):
		"talk":
			parts.append(_pick(rng, HOOKS.get(str(q.get("premise", "")), HOOKS.rescue)))
			if not names.is_empty():
				var who := str(names[rng.randi() % names.size()])
				var skill := str(_pick(rng, SOCIAL))
				parts.append("%s, make %s %s check to learn what you can." % [who, AiGm.article(skill), skill])
				actions.append({"type": "check", "who": who, "skill": skill, "dc": _dc(q)})
				q.script[str(idx)] = "checks"
			else:
				q.script[str(idx)] = "done"
		"explore":
			var ob: Array = _pick(rng, OBSTACLES.get(kind, OBSTACLES.forest))
			parts.append(str(ob[0]))
			parts.append(_pick(rng, tone))
			var who_list := names.slice(0, mini(2, names.size()))
			var skills: Array = ob[1]
			for i in who_list.size():
				actions.append({"type": "check", "who": str(who_list[i]), "skill": str(skills[i % skills.size()]), "dc": _dc(q)})
			if not who_list.is_empty():
				parts.append(" and ".join(who_list.map(func(n): return str(n))) + ": roll to get through.")
			q.script[str(idx)] = "checks" if not who_list.is_empty() else "done"
		"fight", "boss":
			parts.append(_pick(rng, BOSS_START if str(s.purpose) == "boss" else FIGHT_START))
			actions.append({"type": "fight"})
			q.script[str(idx)] = "fighting"
		_:
			q.script[str(idx)] = "done"


## Done with scene idx: on to the next scene (its arrival in the same answer), or the ending.
## wiped: the party fell (GM's mercy) - the fight is lost, the run goes on.
static func _move_on(q: Dictionary, idx: int, names: Array, rng: RandomNumberGenerator, parts: Array, actions: Array, wiped: bool) -> void:
	q.script[str(idx)] = "done"
	var sc: Array = q.scenes
	if idx >= sc.size() - 1:
		parts.append(_pick(rng, ENDINGS.get(str(q.get("premise", "")), ENDINGS.rescue)) if not wiped
			else "You never quite finished what you came for, but you live to tell the tale, and the worst of the danger has passed.")
		actions.append({"type": "award", "exp": EXP_END})
		actions.append({"type": "finish"})
		return
	var nxt: Dictionary = sc[idx + 1]
	parts.append("On to %s." % str(nxt.name))
	actions.append({"type": "scene", "name": str(nxt.name)})
	_arrive(q, idx + 1, names, rng, parts, actions)


## Enemy turns without a model: the hardest hit it can make on the weakest foe in reach, else an
## ability it can use, else close in on the nearest foe, else hold. opts: AiDirector.enemy_options.
static func enemy_pick(opts: Array, tb: Node, t: Dictionary) -> int:
	var best := -1
	var best_score := -INF
	var here := TableState.cell_of(t)
	for i in opts.size():
		var o: Dictionary = opts[i]
		var score := -INF
		var target: Dictionary = tb.state.token(int(o.get("target", -1))) if o.has("target") else {}
		if o.has("ability"):
			score = float(o.get("score", 50.0))
		elif bool(o.get("move", false)) and not target.is_empty():
			var tc := TableState.cell_of(target)
			score = 10.0 - maxi(absi(tc.x - here.x), absi(tc.y - here.y)) * 0.1
		elif str(o.get("kind", "")) != "" and not target.is_empty():
			score = (100.0 if str(o.kind) == "heavy" else 80.0) - float(int(target.get("hp", 0))) * 0.1
		else:
			score = 0.0           # hold back
		if score > best_score:
			best_score = score
			best = i
	return maxi(0, best)
