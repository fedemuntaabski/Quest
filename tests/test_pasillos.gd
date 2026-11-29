extends SceneTree

## reliquia-49: 200 seeds x 5 floors, doors opened in a seeded random order. At every step:
##  - a visible corridor between visible rooms lets you walk from one to the other;
##  - no visible corridor ends at an undiscovered room (a dead end with no door);
##  - no visible room shows a hole in its wall for a corridor that is not there yet (every mouth is the
##    corridor, a visible door or wall).
## The rules under test are the game's own: RoomManager (graph, doors) and MapTileRenderer (painted tiles).
##   godot --headless --path . --script res://tests/test_pasillos.gd

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	await _test()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_pasillos: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


const SEEDS := 200
const FLOORS := 5

var _found := {"blocked": 0, "dead_end": 0, "hole": 0}


func _test() -> void:
	var config: FloorConfig = FloorManager.DEFAULT_CONFIG
	var loops := 0
	var secrets := 0
	for s in range(1, SEEDS + 1):
		for f in range(1, FLOORS + 1):
			var layout := MapGenerator.generate_floor(hash([s, f]), config, f)
			for c in layout.corridors:
				loops += int(c.is_loop and not c.is_secret)
				secrets += int(c.is_secret)
			_play(layout, s, f)
	print("seeds %d x %d floors, %d loop corridors, %d secret corridors: %s" % [SEEDS, FLOORS, loops, secrets, _found])
	_expect(loops > 100 and secrets > 100, "the seeds must have loops and secret rooms")
	for kind: String in _found:
		_expect(_found[kind] == 0, "%s: %d cases" % [kind, _found[kind]])
	await _live()


func _play(layout: MapLayout, s: int, f: int) -> void:
	var turn := DoorTurnSystem.new()
	var rm := RoomManager.new()
	# A bare RoomManager: graph, groups and doors, with the renderer's pure plan.
	rm.door_turn_system = turn
	rm.set("_start_zone_id", layout.get_start_room_id())
	_build_graph(rm, layout)
	var start := rm.get_group_id(layout.get_start_room_id())
	for group in rm.get_group_ids():
		turn.register_room(group, [] as Array[Vector2i], group == start)
	var plan := MapTileRenderer.build_plan(layout, _visual_config())
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([s, f, "pasillos"])
	_check(rm, layout, plan, s, f)
	while true:
		_secret(rm, turn, layout)
		var openable: Array[CorridorData] = []
		for c in layout.corridors:
			if not c.is_secret and not rm.is_zone_revealed(c.id) and _can_open(rm, c):
				openable.append(c)
		if openable.is_empty():
			break
		var c: CorridorData = openable[rng.randi() % openable.size()]
		turn.rooms[rm.get_group_id(c.id)]["visited"] = true
		_secret(rm, turn, layout)
		_check(rm, layout, plan, s, f)
	for room in layout.rooms:
		if not room.is_exit and room.get_room_type() != RoomData.RoomType.SECRET:
			_expect(rm.is_zone_revealed(room.id), "seed %d floor %d: %s never opened" % [s, f, room.id])
	for door in rm.get_all_doors():
		door.free()
	rm.free()
	turn.free()


## Doors the game would show and let open: RoomManager's own rule (door_discovered).
func _can_open(rm: RoomManager, c: CorridorData) -> bool:
	if rm.has_method("door_discovered"):
		return rm.call("door_discovered", rm.get_door_for_group(rm.get_group_id(c.id)))
	return rm.is_zone_visible(c.room_a)  # 1.13


func _check(rm: RoomManager, layout: MapLayout, plan: Dictionary, s: int, f: int) -> void:
	for c in layout.corridors:
		var shown := rm.is_zone_visible(c.id)
		var a := rm.is_zone_visible(c.room_a)
		var b := rm.is_zone_visible(c.room_b)
		if shown and a and b and rm.find_zone_path(c.room_a, c.room_b).size() != 3:
			_report("blocked", "seed %d floor %d: %s" % [s, f, c.id])
		if shown and not (a and b):
			_report("dead_end", "seed %d floor %d: %s ends at an undiscovered room" % [s, f, c.id])
		for room_id: String in [c.room_a, c.room_b]:
			if shown or not rm.is_zone_visible(room_id):
				continue
			var door_here: bool = room_id == c.room_a and not c.is_secret and _can_open(rm, c)
			if not door_here and not _covered(plan, c, room_id):
				_report("hole", "seed %d floor %d: %s at %s" % [s, f, c.id, room_id])


## The mouth of an unseen corridor is drawn as wall in the room's plan.
func _covered(plan: Dictionary, c: CorridorData, room_id: String) -> bool:
	return not (plan.get("mouths", {}).get("%s@%s" % [c.id, room_id], {}) as Dictionary).is_empty()


func _report(kind: String, msg: String) -> void:
	_found[kind] += 1
	if _found[kind] <= 3:
		print("%s: %s" % [kind, msg])


func _secret(rm: RoomManager, turn: DoorTurnSystem, layout: MapLayout) -> void:
	for room in layout.rooms:
		if room.get_room_type() != RoomData.RoomType.SECRET or rm.is_zone_revealed(room.id):
			continue
		if room.neighbors.size() >= 2 and Array(room.neighbors).all(func(n: String) -> bool: return rm.is_zone_revealed(n)):
			for c in layout.corridors:
				if c.is_secret and c.room_b == room.id:
					turn.rooms[rm.get_group_id(c.id)]["visited"] = true


func _build_graph(rm: RoomManager, layout: MapLayout) -> void:
	for room in layout.rooms:
		rm.zones[room.id] = {"id": room.id, "kind": "room", "neighbors": [], "group_id": room.id, "node": null}
		rm.groups[room.id] = [] as Array[String]
	for c in layout.corridors:
		var group := c.id if c.is_loop else c.room_b
		rm.zones[c.id] = {"id": c.id, "kind": "corridor", "neighbors": [c.room_a, c.room_b], "group_id": group, "node": null}
		rm.zones[c.room_a]["neighbors"].append(c.id)
		rm.zones[c.room_b]["neighbors"].append(c.id)
		if not rm.groups.has(group):
			rm.groups[group] = [] as Array[String]
		rm.groups[group].append(c.id)
	for room in layout.rooms:
		rm.groups[room.id].append(room.id)
	for c in layout.corridors:
		var door := Door.new()
		door.door_id = c.id
		door.target_room_id = rm.get_group_id(c.id)
		door.from_zone_id = c.room_a
		door.is_secret = c.is_secret
		door.room_a_id = c.room_a
		door.room_b_id = c.room_b
		rm._doors_by_group[door.target_room_id] = door


func _visual_config() -> MapVisualConfig:
	return load("res://resources/maps/map_visual_config.tres") as MapVisualConfig


## One real floor with a loop: the painted walls cover the mouth, and it opens with the door.
func _live() -> void:
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.standalone_floor = 3
	for s in range(1, 60):
		var probe := MapGenerator.generate_floor(hash([s, 3]), FloorManager.DEFAULT_CONFIG, 3)
		if probe.corridors.any(func(c: CorridorData) -> bool: return c.is_loop and not c.is_secret):
			seed(s)
			break
	root.add_child(main2d)
	await process_frame
	var rm: RoomManager = main2d.room_manager
	for enemy in main2d.enemy_manager.get_enemies():
		enemy.queue_free()
	for group in rm.get_group_ids():
		if rm.get_room_zone_id_in_group(group) != "" and not rm.is_group_revealed(group):
			main2d.door_turn_system.reveal_room(group)
	await process_frame
	for c: CorridorData in main2d.map_layout.corridors:
		if not c.is_loop or c.is_secret:
			continue
		var group := rm.get_group_id(c.id)
		var door := rm.get_door_for_group(group)
		_expect(door.visible, "live: both rooms discovered, the loop door %s shows" % c.id)
		var mouth := Vector2i(c.door_cell) * ArtConfig.CELL_TILES
		var walls: TileMapLayer = rm.tile_renderer.walls_layer
		_expect(walls.get_cell_source_id(mouth) < 0, "live: %s's door cell is not walled" % c.id)
		main2d.door_turn_system.reveal_room(group)
		for cell: Vector2i in rm.get_cells(c.id):
			for tx in ArtConfig.CELL_TILES:
				for ty in ArtConfig.CELL_TILES:
					_expect(walls.get_cell_source_id(cell * ArtConfig.CELL_TILES + Vector2i(tx, ty)) < 0, "live: wall left over %s" % c.id)
		_expect(rm.find_zone_path(c.room_a, c.room_b).size() == 3, "live: %s lets you through" % c.id)
	main2d.queue_free()
	await process_frame
