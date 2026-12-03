class_name AiDirector
extends Node
## Runs the AI GM on the host's table (step 11). Settings live in the campaign
## (Campaign.settings.ai, never sent to players); the API key in this device's settings file.
## State in Campaign.ai: {"declared": {character: text}, "since": unix, "pending": [checks to roll],
##   "results": [check results since the last answer], "history": [chat turns], "proposals": [...]}
## Full GM: actions happen. Co-GM: actions wait for the human GM (Do it / Skip); notes don't.

const ROUND_TIMEOUT := 60.0          # seconds after the first declaration before it answers anyway
const CONCLUSION_WAIT := 30          # full GM: seconds for the party's encounter-conclusion actions
const HYBRID_WAIT := 40.0            # Hybrid: seconds the model gets to write a beat before the script's text is used
const FLAVOUR_WAIT := 8.0            # enemy turns by the game: seconds for the model's flavour line

var tb: Node3D
var llm: LlmClient
var thinking := false
var status := ""
var _enemy_turn := ""                # "<round>:<token id>" being decided
var _conclusion_at := 0
var _flavouring := false


func _init(table: Node3D) -> void:
	tb = table


func _ready() -> void:
	llm = LlmClient.new()
	add_child(llm)


## The Session autoload, looked up at run time (scripts compiled before autoloads can't name it).
static func _session() -> Node:
	return (Engine.get_main_loop() as SceneTree).root.get_node("Session")


func camp() -> Campaign:
	return _session().campaign if not tb.is_client() else null


func cfg() -> Dictionary:
	var c := camp()
	if c == null:
		return {}
	if typeof(c.settings.get("ai")) != TYPE_DICTIONARY:
		c.settings.ai = {"enabled": false, "mode": "full", "tone": "heroic", "provider": "ollama",
			"url": LlmClient.default_url("ollama"), "model": "", "outline": "", "enemies": true}
	return c.settings.ai


## No model: the scripted GM (Quick Play runs only).
func scripted() -> bool:
	return str(cfg().get("provider", "")) == "scripted"


## Hybrid split (Quick Play runs with a model): the scripted GM decides, the model narrates.
func hybrid() -> bool:
	return not scripted() and str(cfg().get("split", "model")) == "hybrid" and not AiGm.quick_of(camp()).is_empty()


## Enemy turns picked by the game (instantly) instead of asking the model.
func game_enemies() -> bool:
	return scripted() or str(cfg().get("enemy_ai", "model")) == "game"


func enabled() -> bool:
	return camp() != null and bool(cfg().get("enabled", false))


## The API key for a provider, kept only in this device's settings (never in the campaign).
static func key_for(provider: String) -> String:
	var keys = _session().settings.get("ai_keys", {})
	return str(keys.get(provider, "")) if typeof(keys) == TYPE_DICTIONARY else ""


static func set_key(provider: String, key: String) -> void:
	var keys = _session().settings.get("ai_keys", {})
	if typeof(keys) != TYPE_DICTIONARY:
		keys = {}
	keys[provider] = key.strip_edges()
	_session().settings.ai_keys = keys
	_session().save_settings()


func _apply_cfg() -> void:
	var cf := cfg()
	llm.configure(cf, key_for(ModelSetup.key_name(cf)))


func ai() -> Dictionary:
	var c := camp()
	if c == null:
		return {}
	for k in ["declared", "pending", "results", "history", "proposals"]:
		if not c.ai.has(k):
			c.ai[k] = {} if k == "declared" else []
	if not c.ai.has("since"):
		c.ai.since = 0
	return c.ai


func _log(bb: String) -> void:
	tb._log("[color=#6a3fa0][AI GM][/color] " + bb)


# ---------------------------------------------------------------- rounds

## A player (or the GM for an offline character) says what their character does this round.
func declare(who: String, text: String) -> void:
	if not enabled() or text.strip_edges() == "":
		return
	var a := ai()
	if (a.declared as Dictionary).is_empty():
		a.since = Campaign.now()
	a.declared[who] = text.strip_edges().left(500)
	_log("[b]%s[/b]: %s" % [who, text.strip_edges().left(500)])
	camp().save()


func party_names() -> Array:
	return tb.state.tokens.filter(func(t): return str(t.get("kind", "")) == "pc").map(func(t): return str(t.name))


func _process(_delta: float) -> void:
	if enabled() and bool(cfg().get("heroes", false)):
		tb.auto_party = true      # watch mode: the heroes' reactions and pop-up choices are picked for them too
	if not enabled() or thinking or tb.busy or tb.moving or tb.modal != null:
		return
	var a := ai()
	if tb.in_combat():
		if not AiGm.quick_of(camp()).is_empty() and party_down():
			quick_wipe()
			return
		var ph: String = tb.cmb().phase()
		if str(cfg().mode) == "full" and ph == "turns" and not _foes_left():
			# full GM: the last enemy is down, so the fight wraps up (nobody presses End combat)
			for l in tb.cmb().begin_conclusion():
				tb._log(l)
			tb._after_combat_change()
			return
		if str(cfg().mode) == "full" and ph == "start":
			_log("The fight begins!")
			tb.begin_round()      # full GM: nobody presses Begin, it does
		elif str(cfg().mode) == "full" and ph == "conclusion":
			# the party gets a moment for their encounter-conclusion actions, then it wraps up
			if _conclusion_at == 0:
				_conclusion_at = Campaign.now()
			elif Campaign.now() - _conclusion_at >= CONCLUSION_WAIT:
				_conclusion_at = 0
				tb.finish_encounter()
				run_round("The fight is over. Describe the aftermath.")
		elif bool(cfg().get("enemies", true)) or bool(cfg().get("heroes", false)):
			_maybe_enemy_turn()
		return
	_conclusion_at = 0
	if bool(cfg().get("heroes", false)) and _hero_roll():
		return
	var declared: Dictionary = a.declared
	if declared.is_empty():
		return
	var waiting: Array = (a.pending as Array).filter(func(p): return not bool(p.get("done", false)))
	if not waiting.is_empty():
		return
	var everyone := party_names().all(func(n): return declared.has(n))
	if everyone or Campaign.now() - int(a.since) >= ROUND_TIMEOUT:
		run_round()


## Asks the model for the next beat of the story (the round's declarations + check results).
func run_round(extra := "") -> void:
	if thinking or not enabled():
		return
	thinking = true
	status = "Thinking..."
	_apply_cfg()
	var c := camp()
	var a := ai()
	var cf := cfg()
	var r: Dictionary = {"ok": true, "text": "", "error": ""}
	var parsed := {}
	var errors: Array = []
	if scripted() or hybrid():
		# no model: the scripted GM answers from the run plan (rules/scripted_gm.gd).
		# Hybrid: the same, and the model rewrites the narration (the script's text if it can't)
		await tb.get_tree().process_frame
		parsed = ScriptedGm.answer(tb, c, a.declared, a.results, extra)
		if hybrid() and str(parsed.narration) != "":
			status = "Telling..."
			var told: String = await _tell(parsed, a.declared, a.results, extra)
			if camp() == null:
				thinking = false
				return
			if told != "":
				parsed.narration = told
	else:
		var sys := AiGm.system_prompt(tb.rd, str(cf.mode), str(cf.tone), AiGm.monster_menu(tb.rd), not AiGm.quick_of(c).is_empty())
		var user := AiGm.state_text(tb, c, str(cf.get("outline", ""))) + "\n\n" + AiGm.round_text(a.declared, a.results, extra)
		var msgs: Array = [{"role": "system", "content": sys}]
		msgs.append_array((a.history as Array).slice(maxi(0, (a.history as Array).size() - AiGm.HISTORY * 2)))
		msgs.append({"role": "user", "content": user})
		r = await llm.chat(msgs, true, 900, func(t): tb.live_log(_gm_line(AiGm.partial_narration(t))))
		tb.live_log("")
		if r.ok:
			parsed = AiGm.parse(str(r.text))
			errors = _check_all(parsed.actions)
			if parsed.error != "" or not errors.is_empty():
				# ask again once, telling it what was wrong
				var fix := msgs.duplicate()
				fix.append({"role": "assistant", "content": str(r.text)})
				fix.append({"role": "user", "content": "That answer had problems: %s. Answer again with ONE valid JSON object." % "; ".join(errors + ([parsed.error] if parsed.error != "" else []))})
				var r2: Dictionary = await llm.chat(fix)
				if r2.ok:
					var p2 := AiGm.parse(str(r2.text))
					if p2.error == "":
						parsed = p2
						r = r2
						errors = _check_all(parsed.actions)
	thinking = false
	if not r.ok:
		status = str(r.error)
		_log("[color=#9c2a1c]%s[/color]" % str(r.error))
		return
	status = ""
	(a.history as Array).append({"role": "user", "content": AiGm.round_text(a.declared, a.results, extra)})
	(a.history as Array).append({"role": "assistant", "content": JSON.stringify({"narration": parsed.narration, "actions": parsed.actions})})
	while (a.history as Array).size() > AiGm.HISTORY * 2:
		(a.history as Array).pop_front()
	a.declared = {}
	a.results = []
	if str(parsed.narration) != "":
		tb._log("[color=#6a3fa0][b]GM:[/b][/color] " + str(parsed.narration))
		c.add_log("story", str(parsed.narration).left(400))
	for act in parsed.actions:
		if AiGm.check_action(act, tb, c) != "":
			continue
		if str(cf.mode) == "co" and AiGm.needs_confirm(act):
			(a.proposals as Array).append({"id": c.new_id(), "action": act})
		else:
			apply_action(act)
	c.save()
	tb.camp_ui.refresh()


func _gm_line(text: String) -> String:
	return "" if text.strip_edges() == "" else "[color=#6a3fa0][b]GM:[/b][/color] " + text.replace("[", "(").replace("]", ")")


## Hybrid: the model writes up the beat the scripted GM decided (streamed into the log as it
## comes). "" when it's too slow or answers badly: the script's own text is used then.
func _tell(parsed: Dictionary, declared: Dictionary, results: Array, extra: String) -> String:
	var c := camp()
	var q := AiGm.quick_of(c)
	var recent: Array = []
	for h in (ai().history as Array).slice(-6):
		if str(h.get("role", "")) == "assistant":
			var d = JSON.parse_string(str(h.content))
			if typeof(d) == TYPE_DICTIONARY and str(d.get("narration", "")) != "":
				recent.append(str(d.narration).left(240))
	var user := AiGm.narrate_text(q, str(c.scene(c.current_scene).get("name", "")), party_names(), declared, results, extra,
		str(parsed.narration), parsed.actions, recent.slice(-2))
	var r: Dictionary = await llm.chat([{"role": "system", "content": AiGm.narrator_prompt(str(cfg().get("tone", "heroic")))},
		{"role": "user", "content": user}], false, 350, func(t): tb.live_log(_gm_line(t)), HYBRID_WAIT)
	tb.live_log("")
	if not r.ok:
		if camp() != null:
			_log("[color=#7a6446](the model was slow or failed, so the game's own text is used: %s)[/color]" % str(r.error).left(120))
		return ""
	return AiGm.clean_narration(str(r.text))


func _check_all(actions: Array) -> Array:
	var errs: Array = []
	for act in actions:
		var why := AiGm.check_action(act, tb, camp())
		if why != "":
			errs.append(why)
	return errs


## Carries out one action the AI asked for (already checked).
func apply_action(act: Dictionary) -> void:
	var c := camp()
	var a := ai()
	match str(act.type):
		"check", "save":
			var t := AiGm.find_pc(tb, str(act.get("who", "")))
			var skill := AiGm.find_skill(str(act.get("skill", ""))) if str(act.type) == "check" else ""
			var dc := clampi(int(act.get("dc", 15)), 5, 40)
			(a.pending as Array).append({"id": c.new_id(), "token": int(t.id), "who": str(t.name), "kind": str(act.type),
				"skill": skill, "dc": dc, "done": false})
			_log("asks [b]%s[/b] for %s (DC %d). Roll it in Campaign, Story." % [t.name, ("%s %s check" % [AiGm.article(skill), skill]) if skill != "" else "a save", dc])
		"spawn":
			var m := AiGm.find_monster(tb.rd, str(act.get("monster", "")))
			for i in clampi(int(act.get("count", 1)), 1, 6):
				tb.add_monster(str(m.monsterId), "enemy")
		"combat":
			if bool(act.get("start", true)) and not tb.in_combat():
				tb.start_combat()
		"award":
			var names := []
			for t in tb.state.tokens:
				if str(t.get("kind", "")) == "pc" and tb.adjust_character(t, int(act.get("exp", 0)), 0, int(act.get("clim", 0)), {}):
					names.append(str(t.name))
			c.add_log("award", "AI GM: %s +%d EXP%s." % [", ".join(names), int(act.get("exp", 0)), (", +%d Clim" % int(act.get("clim", 0))) if int(act.get("clim", 0)) > 0 else ""])
		"quest":
			var title := str(act.get("title", "")).strip_edges()
			var found := false
			for q in c.quests:
				if str(q.title).to_lower() == title.to_lower():
					found = true
					c.set_quest_done(str(q.id), bool(act.get("done", false)))
			if not found and not bool(act.get("done", false)):
				c.add_quest(title)
		"note":
			c.add_note("[AI GM] " + str(act.get("text", "")).left(500))
		"scene":
			for s in c.scenes:
				if str(s.name).to_lower() == str(act.get("name", "")).strip_edges().to_lower():
					tb.camp_ui.switch_scene(str(s.id))
		"fight":
			quick_fight()
		"finish":
			quick_finish(false)
	if str(act.type) != "check" and str(act.type) != "save" and str(act.type) != "note":
		_log(AiGm.describe(act))


## Co-GM: the human GM's answer to a proposal.
func decide(pid: String, accept: bool) -> void:
	var a := ai()
	for i in (a.proposals as Array).size():
		var p: Dictionary = a.proposals[i]
		if str(p.id) == pid:
			a.proposals.remove_at(i)
			if str(p.action.get("type", "")) == "enemy":
				if accept:
					await do_enemy(tb.state.token(int(p.action.token)), p.action.option)
				else:
					var et: Dictionary = tb.state.token(int(p.action.token))
					if tb.in_combat() and int(tb.cmb().current_id()) == int(et.get("id", -1)):
						tb._end_turn()
			elif accept and AiGm.check_action(p.action, tb, camp()) == "":
				apply_action(p.action)
			else:
				_log("[color=#7a6446]Skipped: %s[/color]" % AiGm.describe(p.action))
			break
	camp().save()
	tb.camp_ui.refresh()


## Rolls a check the AI asked for (the character's player or the GM presses Roll).
func roll_pending(pid: String) -> void:
	var a := ai()
	for p in a.pending:
		if str(p.id) == pid and not bool(p.done):
			var t: Dictionary = tb.state.token(int(p.token))
			if t.is_empty():
				p.done = true
				continue
			var r: Dictionary = await tb.do_check(t, "skill" if str(p.kind) == "check" else "save", str(p.skill), int(p.dc))
			p.done = true
			if not r.is_empty():
				(a.results as Array).append("%s %s: %d vs DC %d, %s" % [t.name, str(p.skill) if str(p.kind) == "check" else "save",
					int(r.total), int(p.dc), "success" if bool(r.success) else "failure"])
	a.pending = (a.pending as Array).filter(func(p): return not bool(p.done))
	camp().save()
	# all rolled: the story goes on (full GM); a co-GM waits for "Ask the AI"
	if (a.pending as Array).is_empty() and str(cfg().mode) == "full" and not (a.results as Array).is_empty():
		run_round()
	tb.camp_ui.refresh()


# ---------------------------------------------------------------- enemy turns

func _maybe_enemy_turn() -> void:
	var c: Combat = tb.cmb()
	var cur := int(c.current_id())
	var t: Dictionary = tb.state.token(cur)
	if t.is_empty() or c.phase() != "turns":
		return
	var side := str(t.get("side", ""))
	if not ((side == "enemy" and bool(cfg().get("enemies", true))) or (side == "party" and bool(cfg().get("heroes", false)))):
		return
	var turn := "%d:%d" % [int(tb.state.combat.get("round", 0)), cur]
	if turn == _enemy_turn:
		return
	_enemy_turn = turn
	enemy_turn(t)


## The moves the rules allow this token right now: [{label, kind, target, move}]. Enemies, and
## the heroes too when "AI plays the heroes" is on (cfg().heroes: watch a run, or test one).
func enemy_options(t: Dictionary) -> Array:
	var opts: Array = []
	var c: Combat = tb.cmb()
	if bool(t.get("downed", false)):
		# downed: crawling only draws free attacks; it waits for help (or its own recovery)
		return [{"label": "Stay down and wait for help (end its turn)", "kind": "", "target": -1, "move": false}]
	var foes: Array = tb.state.tokens.filter(func(x): return x != t and Combat.hostile(t, x) and c.alive(x) and not bool(x.get("downed", false)) and not bool(x.get("hidden", false)))
	for f in foes:
		for kind in ["light", "heavy"]:
			if bool(c.attack_check(t, f, kind, tb._weapon_of(t)).ok):
				opts.append({"label": "%s attack on %s (HP %d/%d)" % [kind.capitalize(), f.name, int(f.hp), int(f.max_hp)], "kind": kind, "target": int(f.id), "move": false})
	opts.append_array(_ability_options(t, foes))
	if not opts.any(func(o): return float(o.get("score", 80)) >= 60):
		# nothing that hurts or heals reaches: closing in is on the menu (a buff alone isn't a turn).
		# No foe in sight (all hidden)? It goes looking toward the nearest one, so two hidden sides
		# never just wait each other out.
		var seek: Array = foes if not foes.is_empty() else tb.state.tokens.filter(func(x): return Combat.hostile(t, x) and c.alive(x) and not bool(x.get("downed", false)))
		for f in seek:
			opts.append({"label": "Move toward %s and attack if it reaches" % f.name, "kind": "light", "target": int(f.id), "move": true})
	opts.append({"label": "Hold back (end its turn)", "kind": "", "target": -1, "move": false})
	return opts


## Its own abilities the rules allow right now (only ones the app resolves), as options.
func _ability_options(t: Dictionary, foes: Array) -> Array:
	var out: Array = []
	var a: Abilities = tb.abl()
	var c: Combat = tb.cmb()
	var w: Dictionary = tb._weapon_of(t)
	var hurt := func(o: Dictionary) -> float:
		return 95.0 if int(o.hp) * 2 < int(o.max_hp) else 25.0
	for cd in a.list_for(t):
		if not a.automated(cd) or str(cd.kind) in ["passive", "interlude", "reaction"]:
			continue
		var x := 1 if (cd.x_ap or cd.x_mana or cd.x_rp) else 0
		if not a.check(t, cd, {"x": x}).ok:
			continue
		var sp := a.spec(cd)
		if sp.has("reaction"):
			continue
		# how much the scripted picker wants it (ScriptedGm.enemy_pick): harm 90, heal a badly
		# hurt ally 95 (25 otherwise); buffs, scans and zones 8: only when nothing else is left
		# (closing in scores 10, holding back 0)
		var js := JSON.stringify(sp)
		var harm := 90.0 if ('"attack"' in js or '"damage"' in js) else 8.0
		var n0 := out.size()
		match a.target_kind(cd):
			"enemy", "any":
				for f in foes:
					if a.valid_target(t, f, cd, w).ok:
						out.append({"label": "%s on %s (HP %d/%d)" % [cd.name, f.name, int(f.hp), int(f.max_hp)], "ability": str(cd.id), "targets": [int(f.id)], "x": x})
			"enemies_in_range":
				var hit: Array = a.area_targets(t, cd, w).filter(func(o): return Combat.hostile(t, o))
				if not hit.is_empty():
					out.append({"label": "%s (hits %d enemies around it)" % [cd.name, hit.size()], "ability": str(cd.id), "targets": hit.map(func(o): return int(o.id)), "x": x})
			"multi":
				var area := a.area_of(cd)
				if area.is_empty():
					continue
				var best: Array = []
				for f in foes:
					var hs: Array = a.area_hits(t, cd, area, TableState.cell_of(f))
					var foes_hit := hs.filter(func(o): return Combat.hostile(t, o)).size()
					var allies_hit := hs.size() - foes_hit
					if foes_hit > 0 and allies_hit == 0 and hs.size() > best.size():
						best = hs
				if not best.is_empty():
					out.append({"label": "%s (an area hitting %s)" % [cd.name, ", ".join(best.map(func(o): return str(o.name)))], "ability": str(cd.id), "targets": best.map(func(o): return int(o.id)), "x": x})
			"self":
				var heals := (sp.get("effects", []) as Array).any(func(e): return e.has("heal")) or (sp.get("self", []) as Array).any(func(e): return e.has("heal"))
				if (heals and int(t.hp) < int(t.max_hp)) or (not heals and (sp.has("effect") or sp.has("self"))):
					out.append({"label": "%s (on itself)" % cd.name, "ability": str(cd.id), "targets": [int(t.id)], "x": x, "score": hurt.call(t) if heals else harm})
			"ally", "ally_or_self", "allies_in_range":
				for o in tb.state.tokens:
					if str(o.get("side", "")) == str(t.side) and c.alive(o) and int(o.hp) < int(o.max_hp) and a.valid_target(t, o, cd, w).ok:
						out.append({"label": "%s on %s (HP %d/%d)" % [cd.name, o.name, int(o.hp), int(o.max_hp)], "ability": str(cd.id), "targets": [int(o.id)], "x": x, "score": hurt.call(o) if '"heal"' in js else harm})
		for i in range(n0, out.size()):
			if not out[i].has("score"):
				out[i].score = harm
	return out


func enemy_turn(t: Dictionary) -> void:
	thinking = true
	_apply_cfg()
	var opts := enemy_options(t)
	if game_enemies():
		# the game picks at once (no model, or "Enemy turns: the game decides"); a model adds
		# a flavour line if it answers quickly
		await tb.get_tree().process_frame
		thinking = false
		if camp() == null:
			return
		var pi := ScriptedGm.enemy_pick(opts, tb, t)
		if str(cfg().mode) == "co" and str(t.get("side", "")) == "enemy":
			(ai().proposals as Array).append({"id": camp().new_id(), "action": {"type": "enemy", "token": int(t.id), "option": opts[pi]}})
			tb.camp_ui.refresh()
			return
		if not scripted() and str(opts[pi].get("kind", "")) + str(opts[pi].get("ability", "")) != "":
			_flavour(t, str(opts[pi].label))
		await do_enemy(t, opts[pi])
		return
	var who := "the heroes" if str(t.get("side", "")) == "party" else "the enemies"
	var r: Dictionary = await llm.chat([{"role": "system", "content": "You control %s in a tabletop RPG fight. Answer only with JSON." % who},
		{"role": "user", "content": AiGm.enemy_prompt(t, opts, str(cfg().tone))}], true, 200)
	thinking = false
	var pick := {"index": -1, "narration": ""}
	if r.ok:
		pick = AiGm.parse_option(str(r.text), opts.size())
	if int(pick.index) < 0:
		pick.index = 0          # the model's answer didn't fit: the first option (the rules list it first)
	var opt: Dictionary = opts[int(pick.index)]
	if str(pick.narration) != "":
		tb._log("[color=#6a3fa0][b]GM:[/b][/color] " + str(pick.narration))
	if str(cfg().mode) == "co" and str(t.get("side", "")) == "enemy":
		var a := ai()
		(a.proposals as Array).append({"id": camp().new_id(), "action": {"type": "enemy", "token": int(t.id), "option": opt}})
		tb.camp_ui.refresh()
		return
	if camp() == null:
		return       # the table closed while the model was thinking
	await do_enemy(t, opt)


## One line of flavour from the model for a move the game picked; dropped if it's slow or
## the model is busy with something else.
func _flavour(t: Dictionary, label: String) -> void:
	if _flavouring or llm.busy:
		return
	_flavouring = true
	var r: Dictionary = await llm.chat([{"role": "user", "content": AiGm.flavour_prompt(t, label, str(cfg().get("tone", "heroic")))}], false, 60, Callable(), FLAVOUR_WAIT)
	_flavouring = false
	if not r.ok or camp() == null:
		return
	var line := AiGm.clean_narration(str(r.text))
	if line != "":
		tb._log("[color=#6a3fa0][b]GM:[/b][/color] [i]%s[/i]" % line.left(220))


func do_enemy(t: Dictionary, opt: Dictionary) -> void:
	if not tb.in_combat() or int(tb.cmb().current_id()) != int(t.id):
		return
	if opt.has("ability"):
		var cd := {}
		for x in tb.abl().list_for(t):
			if str(x.id) == str(opt.ability):
				cd = x
		var targets: Array = (opt.get("targets", []) as Array).map(func(i): return tb.state.token(int(i))).filter(func(o): return not o.is_empty())
		if not cd.is_empty() and tb.abl().check(t, cd, {"x": int(opt.get("x", 0))}).ok:
			await tb._execute_ability(t, cd, targets, int(opt.get("x", 0)))
		if tb.in_combat() and int(tb.cmb().current_id()) == int(t.id):
			tb._end_turn()
		return
	var target: Dictionary = tb.state.token(int(opt.get("target", -1)))
	if bool(opt.get("move", false)) and not target.is_empty():
		var rb: Dictionary = tb.reach_budget(t, "move")
		if int(rb.budget) > 0:
			var rch: Dictionary = tb.state.reach_for(t, int(rb.budget))
			var tc := TableState.cell_of(target)
			var best := Vector2i(-1, -1)
			var best_d := 999
			for cell in rch:
				var d := maxi(absi(cell.x - tc.x), absi(cell.y - tc.y))
				if d >= 1 and d < best_d and tb.state.token_at(cell).is_empty():
					best_d = d
					best = cell
			if best != Vector2i(-1, -1):
				var path := BattleMap.path_to(rch, best)
				if not path.is_empty():
					await tb._move_token(t, path, rch, str(rb.mode), false)
	if str(opt.get("kind", "")) != "" and not target.is_empty() and bool(tb.cmb().attack_check(t, target, str(opt.kind), tb._weapon_of(t)).ok):
		await tb.attack(t, target, str(opt.kind))
	if tb.in_combat() and int(tb.cmb().current_id()) == int(t.id):
		tb._end_turn()


## "AI plays the heroes": rolls the next check the GM asked a hero for. True while one is rolling.
func _hero_roll() -> bool:
	var waiting: Array = (ai().pending as Array).filter(func(p): return not bool(p.get("done", false)))
	if waiting.is_empty():
		return false
	if not _hero_rolling:
		_hero_roll_one(str(waiting[0].id))
	return true


var _hero_rolling := false


func _hero_roll_one(pid: String) -> void:
	_hero_rolling = true      # not "thinking": the last roll starts the GM's next round itself
	await roll_pending(pid)
	_hero_rolling = false


# ---------------------------------------------------------------- Quick Play (rules/quick_run.gd)

## The current scene's planned enemies on their start squares, then the fight starts.
func quick_fight() -> void:
	var c := camp()
	var q := AiGm.quick_of(c)
	var s := QuickRun.current(q, str(c.scene(c.current_scene).get("name", "")))
	if s.is_empty() or bool(s.get("fought", false)):
		return
	var spots: Array = (tb.state.map.starts.get("enemy", []) as Array).duplicate()
	for e in s.enemies:
		for i in clampi(int(e.count), 1, 8):
			var t: Dictionary = tb.add_monster(str(e.monster), "enemy")
			if t.is_empty():
				continue
			while not spots.is_empty():
				var p: Array = spots.pop_front()
				var cell := Vector2i(int(p[0]), int(p[1]))
				if tb.state.token_at(cell).is_empty():
					t.cell = [cell.x, cell.y]
					break
	tb._rebuild_tokens()
	s.fought = true
	c.save()
	if not tb.in_combat():
		tb.start_combat()


## Any enemy still standing (alive and not downed) on the table.
func _foes_left() -> bool:
	var c: Combat = tb.cmb()
	return tb.state.tokens.any(func(x): return str(x.get("side", "")) == "enemy" and c.alive(x) and not bool(x.get("downed", false)))


func party_down() -> bool:
	var pcs: Array = tb.state.tokens.filter(func(t): return str(t.get("kind", "")) == "pc")
	return not pcs.is_empty() and pcs.all(func(t): return int(t.get("hp", 0)) <= 0)


## The whole party fell. Mercy: the fight ends, everyone is back on their feet at 1 HP and the
## AI tells what it cost them. Game over: the run ends.
func quick_wipe() -> void:
	var c := camp()
	var q := AiGm.quick_of(c)
	tb.finish_encounter()
	if str(q.opts.get("wipe", "mercy")) == "gameover":
		quick_finish(true)
		return
	for t in tb.state.tokens:
		if str(t.get("kind", "")) == "pc":
			t.erase("dead")              # mercy: nobody dies of a mortal wound in this wipe
			t.erase("downed")
			t.hp = maxi(1, int(t.hp))
	for t in tb.state.tokens.duplicate():
		if str(t.get("side", "")) == "enemy":
			tb.state.remove_token(int(t.id))
	tb._rebuild_tokens()
	tb._refresh_token_list()
	c.add_log("wipe", "The party fell, and lived to tell of it.")
	run_round("The whole party was defeated. They survive by the GM's mercy: describe how they wake up (captured, robbed, rescued...) with a setback, and how the story goes on.")


## The run is over (the AI ended it, or the party wiped on game over).
func quick_finish(wiped: bool) -> void:
	var c := camp()
	var q := AiGm.quick_of(c)
	if q.is_empty() or bool(q.get("done", false)):
		return
	q.done = true
	q.wiped = wiped
	c.add_log("campaign", "Quick Play run \"%s\" %s." % [q.title, "ended in defeat" if wiped else "complete"])
	c.save()
	_log("[b]%s[/b]" % ("The party has fallen. The run is over." if wiped else "The run is complete!"))
	tb.quick_done(wiped)
