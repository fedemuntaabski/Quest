extends SceneTree

## heroes-48: an enemy that goes for an Obra of its room walks up to it: no hit lands while it stands
## farther than its attack_range, and it does get there and hit (hunter and healer, spawned on the
## other side of the room).
##   godot --headless --path . --script res://tests/test_obra_distancia.gd

const TYPES := ["skelet", "swampy"]
const TOLERANCE := 2.0

var failures: Array[String] = []


func _initialize() -> void:
	for id: String in TYPES:
		await _run(id)
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_obra_distancia: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _run(id: String) -> void:
	var session := root.get_node("GameSession")
	session.clear()
	session.set_selection(["cleric", "ranger"] as Array[String])
	root.get_node("PlayerStats").reset_run_upgrades()
	var rm := root.get_node("ResourceManager")
	rm.reset_resources(500, 500, 500, 500)
	for entry in load("res://resources/research/research_config.tres").entries:
		rm.researched[entry.id] = true
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.force_fallback_layout = true
	main2d.standalone_floor = 1
	root.add_child(main2d)
	await process_frame
	var start: String = main2d.room_manager.get_start_zone_id()
	var cmds := root.get_node("NetCommands")
	for slot in 12:
		if str(await cmds.request("build", {"zone": start, "slot": slot, "type": Building.BuildingType.BALLESTA})) == "":
			break
		await create_timer(0.3).timeout
	var obras: Array = main2d.room_manager.get_buildings_in_group(main2d.room_manager.get_group_id(start))
	if obras.is_empty():
		failures.append("%s: no Obra built" % id)
	else:
		var obra: Building = obras[0]
		obra.max_hp = 100000
		obra.current_hp = 100000
		(obra as DefenseBuilding).fire_timer.stop()
		var center: Vector2 = main2d.room_manager.get_center(start)
		var enemy := EnemyManager.ENEMY_SCENE.instantiate() as Enemy
		main2d.enemy_manager._enemies_root.add_child(enemy)
		enemy.setup(center + (center - obra.global_position))  # the mirrored side of the room
		enemy.configure(Enemy.Variant.SWARM, start, 1000.0, 1.0, load("res://resources/enemies/%s.tres" % id))
		var from := enemy.global_position.distance_to(obra.global_position)
		var hits: Array[float] = []
		obra.damaged.connect(func(_amount: int) -> void: hits.append(enemy.global_position.distance_to(obra.global_position)))
		await create_timer(6.0, false).timeout
		var far := hits.filter(func(d: float) -> bool: return d > enemy.attack_range + TOLERANCE)
		print("%s: starts %.0f px from the Obra (reach %.0f), %d hits, %d from out of reach%s" % [id, from, enemy.attack_range, hits.size(), far.size(), " (%.0f px)" % far.max() if not far.is_empty() else ""])
		if from <= enemy.attack_range + 20.0:
			failures.append("%s: starts too close (%.0f px)" % [id, from])
		if not far.is_empty():
			failures.append("%s: hit the Obra from %.0f px, reach %.0f" % [id, far.max(), enemy.attack_range])
		if hits.is_empty():
			failures.append("%s: never got to hit the Obra" % id)
	main2d.queue_free()
	await process_frame
	await process_frame
