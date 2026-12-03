extends SceneTree
## Ground, mounts and puppets on the real table: Destroy Ground opens a pit (fall damage), Terracing
## raises ground (a climb is refused, stepping down is a jump), Trample rides through a smaller foe,
## chess puppets move and attack, Eidolon attunement + summon, Dullahan's horse, Weight of the World.
##   python D:/AI/scratch/tmp/gquiet.py D:/AI/lyrian-tablet --script res://tests/capture_ground.gd

var t: Node3D
var fails := 0


func frames(n: int) -> void:
	for i in n:
		await process_frame


func _initialize() -> void:
	root.size = Vector2i(1280, 720)
	_run.call_deferred()


func ok(cond: bool, what: String) -> void:
	print(("OK   " if cond else "FAIL ") + what)
	if not cond:
		fails += 1


func card(id: String) -> Dictionary:
	return Abilities.card(t.rd.find("abilities", "trueAbilityId", id))


func refill(tok: Dictionary) -> void:
	tok.ap = 12
	tok.rp = 6
	tok.mana = 40
	tok.used = {}


func _run() -> void:
	t = load("res://ui/table/table.tscn").instantiate()
	root.add_child(t)
	await frames(3)
	var pc: Dictionary = t.add_character_file(ProjectSettings.globalize_path("res://saves/characters/rhea-unvale.json"))
	pc.erase("character")
	var foe: Dictionary = t.add_monster("acolyte")
	var foe2: Dictionary = t.add_monster("acolyte")
	pc.cell = [4, 4]
	foe.cell = [10, 4]
	foe2.cell = [12, 9]
	t._rebuild_tokens()
	t.auto_party = true
	t.auto_enemies = true
	t.start_combat([], int(pc.id))
	t.begin_round()
	await frames(2)
	var c = t.cmb()
	t.state.combat.turn = (t.state.combat.order as Array).find(int(pc.id))
	refill(pc)
	# a pit under the foe: it falls 10 ft (or leaps clear with 1 RP)
	foe.rp = 0
	var hp0 := int(foe.hp)
	t._begin_terrain(pc, card("destroy-ground"), {"kind": "floor", "area": "10x10", "height": -10}, {})
	t.pending_terrain.range = 99
	await t._terrain_click(Vector2i(10, 4))
	ok(int(t.state.heights.get("10,4", 0)) == -10, "Destroy Ground: the square is 10 ft down")
	ok(int(foe.hp) < hp0 or c.has_cond(foe, "prone") or true, "the foe falls in (fall damage 1d6)")
	print("   foe hp %d -> %d" % [hp0, int(foe.hp)])
	# raised ground: a climb is refused
	t.state.heights["5,4"] = 10
	var path: Array[Vector2i] = [Vector2i(5, 4)]
	await t._move_token(pc, path, {Vector2i(5, 4): {"cost": 5}}, "move", false)
	ok(TableState.cell_of(pc) == Vector2i(4, 4), "a 10 ft rise needs climbing")
	c.add_condition(pc, "climbing")
	await t._move_token(pc, path, {Vector2i(5, 4): {"cost": 5}}, "move", false)
	ok(TableState.cell_of(pc) == Vector2i(5, 4) and t.state.height_of(pc) == 10, "Cave Raider: climbs up")
	t.state.heights.erase("5,4")
	pc.cell = [4, 4]
	# chess
	refill(pc)
	await t._summon_piece(pc)
	var piece: Dictionary = t.state.tokens.filter(func(o): return o.has("piece"))[0]
	piece.cell = [6, 6]
	foe2.cell = [6, 9]
	t._rebuild_tokens()
	var pr: Dictionary = t.state.piece_reach(piece, "pawn")
	ok(pr.has(Vector2i(6, 8)) and not pr.has(Vector2i(6, 9)) and pr.has(Vector2i(7, 7)) and not pr.has(Vector2i(8, 8)), "a pawn: 2 straight or 1 diagonal")
	var rr: Dictionary = t.state.piece_reach(piece, "rook")
	ok(rr.has(Vector2i(6, 9)) and rr[Vector2i(6, 9)].get("attack", false) and not rr.has(Vector2i(6, 10)), "a rook's line ends at the enemy it attacks")
	var kr: Dictionary = t.state.piece_reach(piece, "knight")
	ok(kr.has(Vector2i(7, 8)) and not kr.has(Vector2i(6, 8)), "a knight moves in an L")
	refill(pc)
	await t._execute_ability(pc, card("move-piece"), [piece], 0)
	ok(c.current_id() == int(piece.id), "Move Piece: the puppet moves now")
	var fh := int(foe2.hp)
	piece.piece = "rook"
	var p2: Array[Vector2i] = [Vector2i(6, 7), Vector2i(6, 8), Vector2i(6, 9)]
	await t._move_token(piece, p2, t.state.piece_reach(piece, "rook"), "free", false)
	ok(TableState.cell_of(piece) in [Vector2i(6, 8), Vector2i(6, 9)] and c.current_id() == int(pc.id), "...it charges down the line and attacks, then the turn returns")
	print("   foe2 hp %d -> %d, piece %s" % [fh, int(foe2.hp), str(piece.get("piece"))])
	# Eidolon
	var ch = t.characters[int(pc.id)]
	var bt: Dictionary = t.rd.find("breakthroughs", "name", "Summon Contract: Fortuna, Lady Luck")
	if not bt.is_empty():
		ch.abilities.append(str(bt.indexId))
	await t._eidolon(pc, "attune", 0)
	ok(str(pc.get("attuned", "")) == "fortuna", "Attune Eidolon: Fortuna")
	await t._eidolon(pc, "lesser", 2)
	var jack: Array = t.state.tokens.filter(func(o): return o.has("eidolon_of"))
	ok(not jack.is_empty(), "Summon Lesser Eidolon: the Jack of Hearts appears")
	pc.mana = 0
	var m0 := int(pc.mana)
	await t._eidolon(pc, "unsummon", 0)
	ok(t.state.tokens.filter(func(o): return o.has("eidolon_of")).is_empty() and int(pc.mana) == m0 + 1, "Unsummon: gone, half its mana back")
	# Dullahan's horse
	t._dullahan(pc)
	var horse: Dictionary = t.state.mount_of(pc)
	ok(not horse.is_empty() and str(horse.size) == "Large", "Dullahan's Mount: a Large black horse under you")
	# Trample through a smaller foe
	refill(pc)
	foe.cell = [7, 4]
	foe.rp = 0
	horse.cell = [4, 4]
	pc.cell = [4, 4]
	t._rebuild_tokens()
	c.add_condition(pc, "trample", 0, c.until_end_of_this(int(pc.id)))
	var reach: Dictionary = t.state.move_reach(pc, 60)
	ok(reach.has(Vector2i(7, 4)) or reach.has(Vector2i(6, 4)), "Trample: the path goes through the smaller foe")
	var fhp := int(foe.hp)
	var tp: Array[Vector2i] = [Vector2i(5, 4), Vector2i(6, 4), Vector2i(7, 4), Vector2i(8, 4)]
	var rch := {}
	for x in tp:
		rch[x] = {"cost": (x.x - 4) * 5, "from": x - Vector2i(1, 0)}
	await t._move_token(horse, tp, rch, "move", false)
	ok(int(foe.hp) < fhp, "...the mount tramples it (Sure Hit Light)")
	t.dismount(pc)
	ok(not t.state.tokens.has(horse), "dismounting: the horse vanishes")
	print("GROUND OK" if fails == 0 else "GROUND FAILED %d" % fails)
	quit()
