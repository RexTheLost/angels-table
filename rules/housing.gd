class_name Housing
extends RefCounted
## Housing (rulebook 0.13.3 "Housing") and raising animals. Pure rules on plain dictionaries kept in
## Campaign.houses:
##   house: {"id", "name", "owner" (character key), "owner_name", "location", "size", "need": {points, Lumber,
##     Metal, Alchemy}, "done": {same}, "finished", "facilities": [facility], "uses": {facility name: used this interlude}}
##   facility: {"name", "level", "building": bool, "need": {points, <material>: units}, "done": {...}}
## A house craft can't fail and its progress is kept; materials can be added before or during.

const SIZES := ["Tiny", "Small", "Medium", "Large", "Estate"]
const LOCATIONS := ["Middle of Nowhere", "Frontier Town", "Countryside Town", "Outskirts Major City",
	"Suburbs Major City", "Major City Center"]
const PLOTS := [[3000, 7000, 10000, 16000, 32000], [7000, 15000, 26000, 48000, 96000],
	[11000, 23000, 42000, 80000, 160000], [13000, 27000, 50000, 96000, 192000],
	[18000, 37000, 70000, 136000, 272000], [28000, 57000, 110000, 216000, 432000]]
## size -> [crafting points, avg labor Clim, avg weeks, lumber, metal, alchemy]
const HOUSES := {"Tiny": [180, 1200, 3, 8000, 2700, 2700], "Small": [360, 2400, 6, 16000, 5400, 5400],
	"Medium": [900, 6000, 15, 36000, 12000, 12000], "Large": [1700, 11500, 29, 78000, 26000, 26000],
	"Estate": [5100, 34000, 86, 153000, 51000, 51000]}
const SLOTS := {"Tiny": 1, "Small": 2, "Medium": 3, "Large": 4, "Estate": 6}
const UPGRADE := 1.25

## Facility effects: uses per interlude (or slots for the Stable) by level, and what they do.
const EFFECTS := {
	"Blacksmithing Workshop": {"uses": [2, 3, 4], "craft": "Blacksmithing", "bonus": [2, 4, 6]},
	"Alchemy Atelier": {"uses": [2, 3, 4], "craft": "Alchemy", "bonus": [2, 4, 6]},
	"Carpentry Workshop": {"uses": [2, 3, 4], "craft": "Carpentry", "bonus": [2, 4, 6]},
	"Professional Kitchen": {"uses": [2, 3, 4], "craft": "Culinary", "bonus": [2, 4, 6]},
	"Artificer's Atelier": {"uses": [2, 3, 4], "craft": "Artificing", "bonus": [2, 4, 6]},
	"Greenhouse": {"uses": [2, 3, 4], "craft": "Farming", "bonus": [2, 4, 6]},
	"Infirmary": {"uses": [2, 4, 6], "text": "treat your own injury as an errand"},
	"Dojo": {"uses": [1, 1, 1], "text": "mentor 1 / 2 / 4 more people at once"},
	"Shrine": {"uses": [5, 10, 20], "text": "Rest: double the temporary Mana"},
	"Sauna": {"uses": [5, 10, 20], "text": "Rest: double the temporary HP"},
	"Appraiser's Workshop": {"uses": [2, 4, 6], "appraise": [10, 20, 30], "text": "+10 / +20 / +30 to Appraise; appraise one item for an errand"},
	"Shop": {"uses": [1, 2, 4], "text": "Open Shop without spending an IP"},
	"Stable": {"slots": [2, 4, 6], "text": "keep mounts and raise animals"},
}


static func plot_cost(location: String, size: String) -> int:
	var li := LOCATIONS.find(location)
	var si := SIZES.find(size)
	return PLOTS[li][si] if li >= 0 and si >= 0 else 0


## A new house project on a bought plot.
static func new_house(id: String, title: String, owner_key: String, owner_name: String, location: String, size: String) -> Dictionary:
	var h: Array = HOUSES[size]
	return {"id": id, "name": title, "owner": owner_key, "owner_name": owner_name, "location": location, "size": size,
		"need": {"points": int(h[0]), "Lumber": int(h[3]), "Metal": int(h[4]), "Alchemy": int(h[5])},
		"done": {"points": 0, "Lumber": 0, "Metal": 0, "Alchemy": 0}, "finished": false, "facilities": [], "uses": {}}


## Upgrade to the next size: {plot: Clim, need: added requirements} (the differences x 125%).
static func upgrade_cost(h: Dictionary) -> Dictionary:
	var si := SIZES.find(str(h.size))
	if si < 0 or si >= SIZES.size() - 1:
		return {}
	var nxt: String = SIZES[si + 1]
	var a: Array = HOUSES[h.size]
	var b: Array = HOUSES[nxt]
	return {"size": nxt, "plot": plot_cost(str(h.location), nxt) - plot_cost(str(h.location), str(h.size)),
		"need": {"points": ceili((b[0] - a[0]) * UPGRADE), "Lumber": ceili((b[3] - a[3]) * UPGRADE),
			"Metal": ceili((b[4] - a[4]) * UPGRADE), "Alchemy": ceili((b[5] - a[5]) * UPGRADE)}}


static func start_upgrade(h: Dictionary) -> bool:
	var u := upgrade_cost(h)
	if u.is_empty() or not bool(h.finished):
		return false
	h.size = u.size
	h.need = u.need
	h.done = {"points": 0, "Lumber": 0, "Metal": 0, "Alchemy": 0}
	h.finished = false
	return true


## Adds crafting points or material units to a project (a house or a facility being built);
## it finishes when everything is in. Points can't go past what the materials allow: the last
## points wait for the last materials (rulebook).
static func contribute(project: Dictionary, what: String, amount: int) -> int:
	if not (project.need as Dictionary).has(what) or amount <= 0:
		return 0
	var room := int(project.need[what]) - int(project.done.get(what, 0))
	var add := mini(room, amount)
	if what == "points":
		var mats_done := true
		for k in project.need:
			if k != "points" and int(project.done.get(k, 0)) < int(project.need[k]):
				mats_done = false
		if not mats_done:
			add = mini(add, maxi(0, int(project.need.points) - 1 - int(project.done.points)))
	project.done[what] = int(project.done.get(what, 0)) + add
	_check_done(project)
	return add


static func _check_done(project: Dictionary) -> void:
	for k in project.need:
		if int(project.done.get(k, 0)) < int(project.need[k]):
			return
	if project.has("finished"):
		project.finished = true
	if project.has("building"):
		project.building = false
		project.level = int(project.get("level", 0)) + 1


## Facility costs by level from the "Facilities" item text: {name: [{points, <material>: units} x3]}.
static func facility_costs(rd: RulesData) -> Dictionary:
	var it := rd.find("items", "name", "Facilities")
	var txt := str(it.get("description_text", ""))
	var out := {}
	var cur := ""
	var lvl: Dictionary = {}
	for raw in txt.split("\n"):
		var line := raw.strip_edges()
		if line == "":
			continue
		if line.begins_with("Level "):
			lvl = {}
			(out[cur] as Array).append(lvl)
		elif line.begins_with("- Labor Required:"):
			lvl.points = int(line.get_slice(":", 1).strip_edges().split(" ")[0].replace(",", ""))
		elif line.begins_with("- ") and ":" in line:
			var name_part := line.substr(2).get_slice(":", 0)
			var mat := name_part.get_slice(" Units", 0).strip_edges()
			if mat == "Iron":
				mat = "Metal"
			lvl[mat] = int(line.get_slice(":", 1).strip_edges().replace(",", ""))
		elif not line.begins_with("-"):
			cur = line
			out[cur] = []
	return out


## Can this house take a new facility / a facility's next level? {"ok", "why", "need"}
static func can_build_facility(rd: RulesData, h: Dictionary, fname: String) -> Dictionary:
	if not bool(h.finished):
		return {"ok": false, "why": "finish the house first"}
	var costs := facility_costs(rd)
	if not costs.has(fname) and not EFFECTS.has(fname):
		return {"ok": false, "why": "unknown facility"}
	var f := facility(h, fname)
	var level := int(f.get("level", 0)) + 1
	if not f.is_empty() and bool(f.get("building", false)):
		return {"ok": false, "why": "already being built"}
	if level > 3:
		return {"ok": false, "why": "already level 3"}
	if f.is_empty() and (h.facilities as Array).size() >= int(SLOTS[h.size]):
		return {"ok": false, "why": "no free facility slot (a %s house has %d)" % [h.size, int(SLOTS[h.size])]}
	if level == 2 and SIZES.find(str(h.size)) < 1:
		return {"ok": false, "why": "level 2 needs at least a small house"}
	if level == 3 and SIZES.find(str(h.size)) < 2:
		return {"ok": false, "why": "level 3 needs at least a medium house"}
	var lv: Array = costs.get(_cost_name(fname, costs), [])
	var need: Dictionary = lv[level - 1].duplicate() if lv.size() >= level else {"points": 150}
	return {"ok": true, "why": "", "need": need}


static func _cost_name(fname: String, costs: Dictionary) -> String:
	if costs.has(fname):
		return fname
	for k in costs:
		if str(k).to_lower().begins_with(fname.to_lower().split(" ")[0]):
			return k
	return fname


static func start_facility(rd: RulesData, h: Dictionary, fname: String) -> bool:
	var chk := can_build_facility(rd, h, fname)
	if not chk.ok:
		return false
	var f := facility(h, fname)
	var done := {}
	for k in chk.need:
		done[k] = 0
	if f.is_empty():
		f = {"name": fname, "level": 0}
		(h.facilities as Array).append(f)
	f.building = true
	f.need = chk.need
	f.done = done
	return true


static func facility(h: Dictionary, fname: String) -> Dictionary:
	for f in h.get("facilities", []):
		if str(f.name) == fname:
			return f
	return {}


## The best working facility of a kind across the party's houses: {house, facility, level, left}.
static func find_facility(houses: Array, fname: String) -> Dictionary:
	var best := {}
	for h in houses:
		var f := facility(h, fname)
		if f.is_empty() or int(f.get("level", 0)) <= 0:
			continue
		var lvl := int(f.level)
		var eff: Dictionary = EFFECTS.get(fname, {})
		var uses: Array = eff.get("uses", eff.get("slots", [0, 0, 0]))
		var left := int(uses[lvl - 1]) - int((h.get("uses", {}) as Dictionary).get(fname, 0))
		if left > 0 and (best.is_empty() or lvl > int(best.level)):
			best = {"house": h, "facility": f, "level": lvl, "left": left}
	return best


## Uses a facility once this interlude.
static func use_facility(found: Dictionary) -> void:
	var h: Dictionary = found.house
	var u: Dictionary = h.get("uses", {})
	u[str(found.facility.name)] = int(u.get(str(found.facility.name), 0)) + 1
	h.uses = u


## A new interlude: every facility's uses come back.
static func reset_uses(houses: Array) -> void:
	for h in houses:
		h.uses = {}


## The crafting bonus a workshop gives for a crafting type (0 if none free).
static func craft_bonus(houses: Array, craft_type: String) -> Dictionary:
	for fname in EFFECTS:
		if str(EFFECTS[fname].get("craft", "")) == craft_type:
			var found := find_facility(houses, fname)
			if not found.is_empty():
				return {"bonus": int(EFFECTS[fname].bonus[int(found.level) - 1]), "found": found}
	return {"bonus": 0}


# ---------------------------------------------------------------- raising animals

## An animal on a sheet: {"id", "name", "species", "becomes" (mount item id or ""), "stage": egg / young /
## grown / trained, "dc_hatch", "dc_train", "potions": growth potions still needed}
static func new_animal(id: String, title: String, species: String, becomes: String, stage := "egg", dc_hatch := 15, dc_train := 15, potions := 1) -> Dictionary:
	return {"id": id, "name": title, "species": species, "becomes": becomes, "stage": stage,
		"dc_hatch": dc_hatch, "dc_train": dc_train, "potions": potions}


## The next step for an animal: "hatch", "grow", "train" or "" when it's trained.
static func next_step(a: Dictionary) -> String:
	match str(a.stage):
		"egg":
			return "hatch"
		"young":
			return "grow"
		"grown":
			return "train"
	return ""
