extends SceneTree

## reliquia-49: a loop corridor before and after its far room is discovered (real window).
##   godot --path . --script res://tests/tools/shot_pasillos.gd -- <out_dir> [seed] [floor]
## 1_lejos.png: one end discovered, the loop door opened if the game lets you. 2_boca.png: both ends
## discovered, the loop not opened, at the end without a door. 3_abierto.png: opened.

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	var dir: String = args[0]
	var floor_index := int(args[2]) if args.size() > 2 else 5
	DirAccess.make_dir_recursive_absolute(dir)
	root.mode = Window.MODE_WINDOWED
	for i in 20:
		await process_frame
	root.size = Vector2i(1280, 720)
	var main2d: Node
	var loop: CorridorData
	for s in range(int(args[1]) if args.size() > 1 else 1, 80):
		seed(s)
		main2d = (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
		main2d.standalone_floor = floor_index
		root.add_child(main2d)
		await process_frame
		loop = _pick(main2d)
		if loop:
			print("seed %d: %s" % [s, loop.id])
			break
		main2d.queue_free()
		await process_frame
	var rm: RoomManager = main2d.room_manager
	var turn: DoorTurnSystem = main2d.door_turn_system
	_reveal(main2d, loop.room_a)
	var group := rm.get_group_id(loop.id)
	var door := rm.get_door_for_group(group)
	if door.visible:
		turn.reveal_room(group)
		door.disable_door()
	var camera := Camera2D.new()
	main2d.add_child(camera)
	camera.make_current()
	camera.zoom = Vector2.ONE * 1.6
	camera.position = rm.get_center(loop.id)
	await _save(dir.path_join("1_lejos.png"), main2d)
	_reveal(main2d, loop.room_b)
	if door.visible and not rm.is_group_revealed(group):
		pass
	camera.position = rm.get_center(loop.id)
	await _save(dir.path_join("2_boca.png"), main2d)
	turn.reveal_room(group)
	door.disable_door()
	await _save(dir.path_join("3_abierto.png"), main2d)
	quit()


## A loop whose far room isn't on the way to its near one.
func _pick(main2d: Node) -> CorridorData:
	for c: CorridorData in main2d.map_layout.corridors:
		if c.is_loop and not c.is_secret and not _chain(main2d, c.room_a).has(c.room_b):
			return c
	return null


func _chain(main2d: Node, room_id: String) -> Array[String]:
	var chain: Array[String] = [room_id]
	var entry: CorridorData = main2d.map_layout.get_entry_corridor(room_id)
	while entry:
		chain.push_front(entry.room_a)
		entry = main2d.map_layout.get_entry_corridor(entry.room_a)
	return chain


func _reveal(main2d: Node, room_id: String) -> void:
	var rm: RoomManager = main2d.room_manager
	for id in _chain(main2d, room_id):
		main2d.door_turn_system.reveal_room(id)
		var door := rm.get_door_for_group(id)
		if door:
			door.disable_door()
		var node := rm.get_zone_node(id)
		if node:
			node.apply_light(true, 0)


func _save(path: String, main2d: Node) -> void:
	await create_timer(0.8).timeout
	for i in 8:
		for enemy in main2d.enemy_manager.get_enemies():
			enemy.queue_free()
		await process_frame
	root.get_viewport().get_texture().get_image().save_png(path)
	print("saved ", path)
