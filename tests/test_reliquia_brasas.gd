extends SceneTree

## reliquia-49: the Relic lives off the Brasas. A hit takes Brasas; reaching 0 by a hit loses the run;
## lighting never spends the last one. Cracks, bar and RunState come from the Brasas, and the map pays more of them.
##   godot --headless --path . --script res://tests/test_reliquia_brasas.gd

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	await _test()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_reliquia_brasas: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


func _test() -> void:
	seed(49)
	var res := root.get_node("ResourceManager")
	res.reset_resources()
	var main2d := (load("res://scenes/Main2d.tscn") as PackedScene).instantiate()
	main2d.force_fallback_layout = true
	root.add_child(main2d)
	await process_frame
	# balance-51 (the owner's pick C): a new run starts with the Relic whole on floor 1.
	_expect(main2d.relic.crack_stage() == 0 and is_equal_approx(main2d.relic.bar_ratio(), 1.0), "a new run starts with the Relic whole (stage %d, bar %.2f)" % [main2d.relic.crack_stage(), main2d.relic.bar_ratio()])
	for enemy in main2d.enemy_manager.get_enemies():
		enemy.queue_free()
	var relic = main2d.relic  # untyped: the API is new
	var lit: RoomZone = main2d.room_manager.get_room(main2d.room_manager.get_start_zone_id())

	# A hit takes Brasas (the raider's own damage, scaled), at least one.
	res.reset_resources(0, 0, 0, 500)
	relic.take_damage(4)
	_expect(res.get_resource("embers") < 500, "a hit left the Brasas at %d" % res.get_resource("embers"))
	var one_hit: int = 500 - res.get_resource("embers")
	relic.take_damage(8)
	_expect(500 - one_hit - res.get_resource("embers") >= one_hit, "a harder hit must not take fewer Brasas")
	res.reset_resources(0, 0, 0, 500)
	relic.take_damage(1)
	_expect(res.get_resource("embers") <= 499, "the weakest hit takes at least 1 Brasa")

	# Cracks and bar from the Brasas.
	var full := int(relic.get("full_embers")) if "full_embers" in relic else 0
	_expect(full > 0, "the Relic knows how many Brasas make it whole (full_embers)")
	res.reset_resources(0, 0, 0, maxi(full, 1))
	_expect(relic.crack_stage() == 0, "whole with %d Brasas: stage %d" % [full, relic.crack_stage()])
	res.reset_resources(0, 0, 0, 1)
	_expect(relic.crack_stage() == 3 and relic.cracks[2].visible, "1 Brasa left: stage %d, must be 3 and drawn" % relic.crack_stage())
	res.reset_resources(0, 0, 0, maxi(full / 2, 1))
	_expect(relic.has_method("bar_ratio") and absf(relic.bar_ratio() - 0.5) < 0.05, "the bar follows the Brasas")

	# Spending never kills nor leaves 0.
	var zone: RoomZone = null
	for id in main2d.room_manager.get_zone_ids():
		var node: RoomZone = main2d.room_manager.get_zone_node(id)
		if node and node.kind == "room" and not node.is_lit:
			zone = node
			break
	var cost := zone.next_light_cost()
	res.reset_resources(0, 0, 0, cost)
	zone.try_light_up()
	_expect(not zone.is_lit and res.get_resource("embers") == cost, "lighting with the exact cost must be refused (it would leave 0): lit %s, %d left" % [zone.is_lit, res.get_resource("embers")])
	res.reset_resources(0, 0, 0, cost + 1)
	zone.try_light_up()
	_expect(zone.is_lit and res.get_resource("embers") == 1, "lighting leaves the last Brasa (%d)" % res.get_resource("embers"))
	_expect(relic.is_alive() and main2d.game_state_manager.is_active(), "spending in light must never lose the Relic")
	_expect(not res.spend_resource("embers", 1), "nothing may spend the last Brasa")

	# RunState: the client's copy is hit, not its Brasas.
	res.reset_resources(0, 0, 0, 100)
	var before: Dictionary = preload("res://scripts/network/RunState.gd").capture(main2d)
	relic.take_damage(4)
	var after: Dictionary = preload("res://scripts/network/RunState.gd").capture(main2d)
	_expect(int(after["relic"][0]) - int(before["relic"][0]) == 100 - res.get_resource("embers") and 100 > res.get_resource("embers"), "RunState carries the Brasas lost to hits (%s -> %s)" % [before["relic"][0], after["relic"][0]])

	# The map pays more Brasas than in 1.13 (4 per room on floor 1, nothing in chests).
	var cfg: FloorConfig = FloorManager.DEFAULT_CONFIG
	_expect(cfg.discovery_embers(1) > 4, "a discovered room pays %d Brasas on floor 1, must be > 4" % cfg.discovery_embers(1))
	res.reset_resources(0, 0, 0, 10)
	root.get_node("PartyInventory").reset()
	var chest: Chest = main2d.loot_spawner.spawn_chest(main2d.room_manager.get_start_zone_id(), load("res://resources/items/sword_iron.tres"))
	chest.try_open()
	_expect(res.get_resource("embers") > 10, "a chest pays Brasas (%d)" % (res.get_resource("embers") - 10))
	root.get_node("PartyInventory").reset()

	# reliquia-50 (variant D, the owner's pick): 1 Brasa per hit whatever the damage, and none during the extraction.
	res.reset_resources(0, 0, 0, 100)
	relic.take_damage(25)
	_expect(res.get_resource("embers") == 99, "a hit takes exactly 1 Brasa (%d left of 100)" % res.get_resource("embers"))
	_expect(cfg.relic_full_embers(1) == 20 and cfg.relic_full_embers(2) == 40 and cfg.relic_full_embers(5) == 40 and relic.full_embers == 20 and cfg.discovery_embers(1) == 8 and cfg.chest_embers == 4, "D: whole with 20 on floor 1 and 40 from floor 2, 8 per room, 4 per chest (%d / %d / %d)" % [relic.full_embers, cfg.discovery_embers(1), cfg.chest_embers])
	main2d.extraction_manager.current_phase = ExtractionManager.Phase.EXTRACTION
	relic.take_damage(25)
	_expect(res.get_resource("embers") == 99, "the extraction takes no Brasas (%d left of 99)" % res.get_resource("embers"))
	main2d.extraction_manager.current_phase = ExtractionManager.Phase.EXPLORATION

	# A hit that takes the last Brasa loses the run.
	res.reset_resources(0, 0, 0, 1)
	_expect(main2d.game_state_manager.is_active(), "still playing with 1 Brasa")
	relic.take_damage(4)
	_expect(res.get_resource("embers") == 0 and not relic.is_alive() and main2d.game_state_manager.is_dead(), "a hit to 0 Brasas must be the defeat (embers %d, alive %s)" % [res.get_resource("embers"), relic.is_alive()])
	main2d.queue_free()
	await process_frame
	res.reset_resources()
