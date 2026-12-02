class_name Pregens
extends RefCounted
## Ready-made characters for Quick Play: 24 across the five races and seven roles. Each is built
## by AutoBuilder at the EXP the run starts at (same name, race, role and seed every time, so
## "Kael Ironvale" is always the same kind of fighter).

const LIST := [
	["Kael Ironvale", "human", "fighter", "Steady sellsword with a two-handed blade."],
	["Brann Coldiron", "demon", "fighter", "Clan soldier, hard to knock down."],
	["Hessa Oakhart", "chimera", "fighter", "Big-hearted brawler of the front line."],
	["Oren Stormcrest", "youkai", "fighter", "Disciplined blade from the eastern isles."],
	["Lira Quickwater", "fae", "rogue", "Light fingers, lighter feet."],
	["Nox Nightbloom", "demon", "rogue", "Saboteur who strikes from the shadows."],
	["Vex Thistle", "human", "rogue", "Duelling con artist with a grin."],
	["Wren Larkspur", "chimera", "ranger", "Keen-eyed archer and tracker."],
	["Talia Fairwind", "fae", "ranger", "Forest scout, never misses."],
	["Yori Greythorn", "youkai", "ranger", "Patient hunter with a crossbow."],
	["Rook Ashdown", "human", "ranger", "Frontier marksman."],
	["Mira Ravensong", "fae", "mage", "Bookish spellcaster with a staff."],
	["Isk Emberly", "demon", "mage", "Clan mage who loves fire a bit too much."],
	["Zeph Vale", "youkai", "mage", "Quiet scholar of strange powers."],
	["Cora Brightwater", "human", "mage", "Academy-trained arcanist."],
	["Elia Whitlock", "human", "healer", "Devout acolyte and field medic."],
	["Sable Underbough", "chimera", "healer", "Herbalist who patches everyone up."],
	["Asha Mossfeld", "demon", "healer", "Clan healer with steady hands."],
	["Garo Dunmore", "chimera", "brawler", "Fists like hammers."],
	["Juno Hollow", "youkai", "brawler", "Martial artist of the mountain temple."],
	["Dain Ironvale", "human", "brawler", "Tavern champion turned adventurer."],
	["Esme Larkspur", "fae", "face", "Charming idol who talks her way through."],
	["Pell Quickwater", "human", "face", "Merchant with a quick tongue and a quicker blade."],
	["Dorian Ravensong", "demon", "face", "Smooth-talking clan envoy."],
]


## [{"name", "race", "role", "blurb"}] for the picker.
static func all() -> Array:
	return LIST.map(func(p): return {"name": p[0], "race": p[1], "role": p[2], "blurb": p[3]})


## Builds pregen i at `extra` (earned EXP / IP / Clim on top of creation). The seed is fixed per
## pregen so the same one comes out the same at the same EXP.
static func make(rd: RulesData, i: int, extra := {}) -> CharacterBuilder:
	var p: Array = LIST[clampi(i, 0, LIST.size() - 1)]
	return AutoBuilder.make(rd, p[2], 1000 + i * 37, p[1], p[0], extra)


## Earned EXP / IP / Clim for a run's power level (Quick Play setup): new characters, or a few
## sessions in. IP and Clim grow with the EXP, roughly as a campaign hands them out.
const LEVELS := {"new": {"label": "New (creation)", "exp": 0},
	"seasoned": {"label": "Seasoned (+1000 EXP)", "exp": 1000},
	"veteran": {"label": "Veteran (+3000 EXP)", "exp": 3000},
	"heroic": {"label": "Heroic (+6000 EXP)", "exp": 6000}}


static func extra_for(level: String) -> Dictionary:
	var e := int(LEVELS.get(level, LEVELS.new).exp)
	return {"exp": e, "ip": e / 1000, "clim": e}
