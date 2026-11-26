class_name LevelUp
extends RefCounted
## Spending EXP / IP after creation (campaign, step 9). A purchase may only change the spending
## choices (classes and their steps / skill points, breakthroughs and their choices, proficiency
## picks that new classes bring); everything else - race, stats, awards, items - comes from the
## current sheet, so a player's game can't send more than the GM gave. Earlier purchases can't be
## undone here, and new classes are only learned during an interlude (rulebook).

const FIELDS := ["breakthroughs", "classes", "bt_choices", "prof_choices"]


## {ok, why, sheet}: the current sheet with the proposed spending choices, checked.
static func apply(rd: RulesData, current: Dictionary, proposed_creation: Dictionary, allow_new_class: bool) -> Dictionary:
	var cd: Dictionary = current.get("creation", {}) if typeof(current.get("creation")) == TYPE_DICTIONARY else {}
	if cd.is_empty():
		return {"ok": false, "why": "This sheet wasn't made in the creator, so it can't be levelled up here.", "sheet": {}}
	var merged: Dictionary = cd.duplicate(true)
	for f in FIELDS:
		if proposed_creation.has(f):
			merged[f] = proposed_creation[f].duplicate(true) if typeof(proposed_creation[f]) in [TYPE_ARRAY, TYPE_DICTIONARY] else proposed_creation[f]
	var old := CharacterBuilder.from_dict(cd, rd)
	var nb := CharacterBuilder.from_dict(merged, rd)
	var old_steps := {}
	for c in old.classes:
		old_steps[str(c.id)] = int(c.steps)
	var new_steps := {}
	for c in nb.classes:
		new_steps[str(c.id)] = int(c.steps)
	var lowered := 0
	for id in old_steps:
		if int(new_steps.get(id, 0)) < int(old_steps[id]):
			lowered += int(old_steps[id]) - int(new_steps.get(id, 0))
	if lowered > 0 and lowered > int(current.get("respec_credits", 0)) * 8:
		for id in old_steps:
			if int(new_steps.get(id, 0)) < int(old_steps[id]):
				return {"ok": false, "why": "Earlier purchases can't be undone (%s) — Human Adaptability lets you, once per errand." % str(nb.class_data(id).get("name", id)), "sheet": {}}
	var added := new_steps.keys().filter(func(id): return not old_steps.has(id))
	if not added.is_empty() and not allow_new_class:
		return {"ok": false, "why": "New classes are learned during an interlude.", "sheet": {}}
	var left: Array = nb.breakthroughs.duplicate()
	for id in old.breakthroughs:
		var i := left.find(id)
		if i < 0:
			return {"ok": false, "why": "Earlier breakthroughs can't be removed.", "sheet": {}}
		left.remove_at(i)
	# only problems this purchase creates count (an older sheet may carry an unfinished choice)
	var before: Array = []
	before.append_array(old.class_errors())
	before.append_array(old.breakthrough_errors())
	var errs: Array = []
	errs.append_array(nb.class_errors())
	errs.append_array(nb.breakthrough_errors())
	errs = errs.filter(func(e): return not before.has(e))
	if not errs.is_empty():
		return {"ok": false, "why": str(errs[0]), "sheet": {}}
	var out := nb.build().to_dict()
	for k in Character.CAMPAIGN_KEYS:
		if current.has(k):
			out[k] = current[k]
	if lowered > 0:
		out.respec_credits = maxi(0, int(current.get("respec_credits", 0)) - 1)      # used up
	for k in ["complete"]:
		if current.has(k):
			out[k] = current[k]
	return {"ok": true, "why": "", "sheet": out}


## What a purchase bought, for the log ("Blacksmith step 4, Iron Will").
static func describe(rd: RulesData, before: Dictionary, after: Dictionary) -> String:
	var a := Character.from_dict(before)
	var b := Character.from_dict(after)
	var parts := []
	for id in b.class_steps:
		var o := int(a.class_steps.get(id, 0))
		var n := int(b.class_steps[id])
		if n > o:
			var nm := str(rd.find("classes", "classId", str(id)).get("name", id))
			parts.append(("%s (new class)" % nm) if o == 0 else ("%s step %d" % [nm, n]) if n == o + 1 else ("%s steps %d-%d" % [nm, o + 1, n]))
	var bo: Array = (before.get("creation", {}) as Dictionary).get("breakthroughs", [])
	var bn: Array = (after.get("creation", {}) as Dictionary).get("breakthroughs", [])
	var left := bo.duplicate()
	for id in bn:
		var i := left.find(id)
		if i >= 0:
			left.remove_at(i)
		else:
			parts.append(str(rd.find("breakthroughs", "breakthroughId", str(id)).get("name", id)))
	return ", ".join(parts)
