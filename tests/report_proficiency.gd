extends SceneTree
## Dev report: how Proficiency.parse reads every proficiency grant in the imported rules.
## Run after a rules update:  Godot console exe --headless --path . --script res://tests/report_proficiency.gd


func _initialize() -> void:
	var rd := RulesData.open()
	var g := Proficiency.groups(rd)
	for k in g:
		print("%s: %s" % [k, ", ".join(g[k])])
	var notes := 0
	var n := 0
	for src in [["primary_races", ["proficiencies"]], ["key_abilities", ["benefit1", "benefit2", "benefit3", "benefit4"]],
			["abilities", ["description"]], ["breakthroughs", ["description"]]]:
		for e in rd.get_list(src[0]):
			var txt := ""
			for f in src[1]:
				txt += CharacterBuilder.text_of(e, f) + "\n"
			if not "proficien" in txt.to_lower():
				continue
			var r := Proficiency.parse(rd, txt)
			if r.fixed.is_empty() and r.picks.is_empty() and r.notes.is_empty():
				continue
			n += 1
			var picks: Array = r.picks.map(func(p): return "%d of [%s]" % [p.count, ", ".join(p.options) if p.options.size() <= 6 else "%d %s" % [p.options.size(), p.label]])
			print("\n[%s] %s\n   fixed: %s\n   picks: %s" % [src[0], e.name, ", ".join(r.fixed), "; ".join(picks)])
			for note in r.notes:
				notes += 1
				print("   NOT READ: ", note)
	print("\nItems -> proficiency needed:")
	for it in rd.get_list("items"):
		if "Weapon" in str(it.subType) or str(it.subType) == "Armor" or "hield" in str(it.name):
			print("   %-45s %-22s -> %s" % [it.name, it.subType, Proficiency.needed_for_item(rd, it)])
	print("\n%d sources, %d sentences not read" % [n, notes])
	quit(0)
