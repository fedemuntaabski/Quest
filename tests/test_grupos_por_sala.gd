extends SceneTree

## reliquia-49 (owner's request): more enemies per room, by the floor's distribution and their strength. A wave
## is worth count x the mean strength of what spawns there; weak rolls leave room for extra enemies, strong ones
## don't; the extras go to the weakest room and respect the per-room and the floor caps.
##   godot --headless --path . --script res://tests/test_grupos_por_sala.gd

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	await _test()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_grupos_por_sala: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


const WEAK := preload("res://resources/enemies/goblin.tres")
const STRONG := preload("res://resources/enemies/big_demon.tres")


func _test() -> void:
	seed(5)
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.force_fallback_layout = true
	root.add_child(main2d)
	await process_frame
	main2d.relic.immune = true
	var em = main2d.enemy_manager  # untyped: the API is new
	var fm: FloorManager = main2d.floor_manager
	var rm: RoomManager = main2d.room_manager
	for group in rm.get_group_ids():
		main2d.door_turn_system.reveal_room(group)
	fm.config = fm.config.duplicate()
	fm.config.run_curve = null
	fm.config.max_enemies_by_floor = PackedInt32Array([40])
	var rooms: Array[RoomZone] = em.get_spawn_rooms()
	_expect(rooms.size() >= 2, "2 dark rooms to spread over (%d)" % rooms.size())

	# Mostly weak with a strong one in the pool: weak rolls bring more enemies than the wave's count.
	_pool(fm, [WEAK, STRONG], [4.0, 1.0])
	var most := 0
	var per_room := 0
	var stacked := false
	var strong_waves_grew := false
	for i in 60:
		_clear(em)
		seed(i)
		em._on_invasion_triggered(rooms.slice(0, 2), 4)
		var alive: Array = em.get_enemies()
		most = maxi(most, alive.size())
		_expect(alive.size() >= 4, "a wave never loses enemies (%d of 4)" % alive.size())
		for room in rooms:
			per_room = maxi(per_room, alive.filter(func(e: Enemy) -> bool: return e.current_zone_id == room.zone_id).size())
		for a: Enemy in alive:
			stacked = stacked or alive.any(func(b: Enemy) -> bool: return a != b and a.global_position.distance_to(b.global_position) < 20.0)
		if alive.slice(0, 4).all(func(e: Enemy) -> bool: return e.type == STRONG) and alive.size() > 4:
			strong_waves_grew = true
	print("wave of 4 in 2 rooms: up to %d enemies, %d in one room" % [most, per_room])
	_expect(not stacked, "two enemies of a wave were born on the same spot")
	_expect(most > 4, "a wave of weak enemies must bring more than 4 (%d)" % most)
	_expect(not strong_waves_grew, "a wave of strong enemies must not grow")
	var roll: DoorRollConfig = fm.config.door_roll
	var cap := roll.max_extra_per_room(1)
	var by_floor := DoorRollConfig.new()  # balance-51: one entry per floor, the last one rules past the end
	by_floor.strength_budget_by_floor = PackedFloat32Array([1.25, 1.0])
	by_floor.max_extra_by_floor = PackedInt32Array([2, 1])
	_expect(by_floor.strength_budget(1) == 1.25 and by_floor.strength_budget(2) == 1.0 and by_floor.strength_budget(9) == 1.0, "strength_budget by floor")
	_expect(by_floor.max_extra_per_room(1) == 2 and by_floor.max_extra_per_room(2) == 1 and by_floor.max_extra_per_room(9) == 1, "max_extra_per_room by floor")
	_expect(cap > 0 and most <= 4 + 2 * cap, "extras per room: %d, most %d" % [cap, most])

	# One type alone: its strength is the mean, so only the config's margin grows the wave.
	_pool(fm, [STRONG], [1.0])
	_clear(em)
	em._on_invasion_triggered(rooms.slice(0, 2), 2)
	_expect(em.get_enemies().size() <= 3, "2 equal enemies stay about 2 (%d)" % em.get_enemies().size())

	# The floor cap still rules.
	_pool(fm, [WEAK, STRONG], [4.0, 1.0])
	fm.config.max_enemies_by_floor = PackedInt32Array([5])
	for i in 20:
		_clear(em)
		seed(i)
		em._on_invasion_triggered(rooms.slice(0, 2), 4)
		_expect(em.get_enemies().size() <= 5, "the floor cap of 5 was passed (%d)" % em.get_enemies().size())

	# The extraction waves follow the same rule and report what really spawned.
	fm.config.max_enemies_by_floor = PackedInt32Array([40])
	var grew := false
	for i in 60:
		_clear(em)
		seed(i)
		var spawned: int = em.spawn_wave(4)
		_expect(spawned == em.get_enemies().size(), "spawn_wave says %d, %d alive" % [spawned, em.get_enemies().size()])
		grew = grew or spawned > 4
	_expect(grew, "an extraction wave of weak enemies grows too")
	_clear(em)
	main2d.queue_free()
	await process_frame


func _pool(fm: FloorManager, types: Array, weights: Array) -> void:
	var pool := EnemyPool.new()
	pool.types.assign(types)
	pool.weights = PackedFloat32Array(weights)
	fm.config.enemy_pools = [pool] as Array[EnemyPool]
	fm.config.raider_ratio_by_floor = PackedFloat32Array([0.8 if types.size() > 1 else 0.0])
	fm.config.raider_min_arrival_sec = 0.0


func _clear(em) -> void:
	for enemy: Enemy in em.get_enemies().duplicate():
		em._enemies.erase(enemy)
		enemy.free()
