class_name Mounts
extends RefCounted
## Mounts (rulebook 0.13.3 "Mounted Combat" + the Mount items). A mount is a token of kind "mount"
## owned by a character; while ridden, rider.mount = mount id and mount.rider = rider id and the
## rider stands on the mount's square. The mount never acts on its own: the rider moves it (with
## the rider's AP, at the mount's speed) and can command its basic attacks with the rider's AP.
## Most mounts move only in straight lines; flying mounts fly (straight lines) or walk at 20 ft.

const MOUNT_DC := 20              # Riding check to mount / dismount for 0 AP
const FLY_GROUND_SPEED := 20


## Stats from a Mount item's text: {name, item, hp, focus, power, agility, toughness, speed, size,
## line, flying, can_fight, text}. {} if the item isn't a mount with stats.
static func stats(item: Dictionary) -> Dictionary:
	if str(item.get("type", "")) != "Mount":
		return {}
	var txt := str(item.get("description_text", ""))
	var out := {"name": str(item.name), "item": str(item.itemId), "text": txt.strip_edges()}
	for k in ["HP", "Focus", "Power", "Agility", "Toughness"]:
		var re := RegEx.new()
		re.compile(k + r":\s*(\d+)")
		var m := re.search(txt)
		if m == null:
			return {}      # a cart: no combat stats
		out[k.to_lower()] = int(m.get_string(1))
	var sp := RegEx.new()
	sp.compile(r"Speed:\s*(\d+)")
	var ms := sp.search(txt)
	out.speed = int(ms.get_string(1)) if ms else 30
	var sz := RegEx.new()
	sz.compile(r"Size:\s*(\w+)")
	var mz := sz.search(txt)
	out.size = mz.get_string(1) if mz else "Large"
	var low := txt.to_lower()
	out.flying = "flying mount" in low or "can fly" in low
	# a flying mount on the ground: "your speed is reduced to 20ft" (the Giant Dragonfly: 5ft)
	var gs := RegEx.create_from_string(r"reduced to\s*(\d+)\s*ft")
	var mg := gs.search(low)
	out.ground_speed = int(mg.get_string(1)) if mg else FLY_GROUND_SPEED
	out.line = "straight line" in low
	out.can_fight = not ("can't be used as mount in combat" in low)
	return out


static func all(rd: RulesData) -> Array:
	var out: Array = []
	for it in rd.get_list("items"):
		var s := stats(it)
		if not s.is_empty():
			out.append(s)
	return out


## The stat block a mount token fights with (Combat.monster_profile reads it).
static func custom_block(s: Dictionary) -> Dictionary:
	return {"name": str(s.name), "type": "Heroic Beast (mount)", "hp": str(s.hp), "focus": str(s.focus),
		"power": str(s.power), "agility": str(s.agility), "toughness": str(s.toughness),
		"movementSpeed": str(s.speed), "ap": "4", "rp": "0", "mount": s}


## The speed a ridden mount moves at right now (a flying mount walking: 20 ft).
static func speed_of(mount: Dictionary) -> int:
	var s: Dictionary = mount.get("custom", {}).get("mount", {})
	if bool(s.get("flying", false)) and not bool(mount.get("flying", false)):
		return int(s.get("ground_speed", FLY_GROUND_SPEED))
	return int(s.get("speed", 30))


## Straight lines only? (Line Movement mounts, and flying mounts while flying.)
static func line_only(mount: Dictionary) -> bool:
	var s: Dictionary = mount.get("custom", {}).get("mount", {})
	if bool(s.get("flying", false)):
		# Pegasus / Wyvern: straight lines while flying; the Giant Dragonfly has no such rule
		return bool(mount.get("flying", false)) and bool(s.get("line", false))
	return bool(s.get("line", false))
