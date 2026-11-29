extends SceneTree

## reliquia-49: the 24 enemies are split between heroes, Obras and the Relic; every floor's pool has the
## three, with 2 or more types going to the Relic from floor 2. The Bestiary says which.
##   godot --headless --path . --script res://tests/test_objetivos_enemigos.gd

var failures: Array[String] = []


func _initialize() -> void:
	await process_frame
	await _test()
	for failure in failures:
		printerr("FAIL: ", failure)
	print("test_objetivos_enemigos: %s (%d failures)" % ["OK" if failures.is_empty() else "FAILED", failures.size()])
	quit(0 if failures.is_empty() else 1)


func _expect(cond: bool, msg: String) -> void:
	if not cond:
		failures.append(msg)


const MIN_TYPES := 7


func _test() -> void:
	var cfg: FloorConfig = FloorManager.DEFAULT_CONFIG
	var split := {"heroes": [], "obras": [], "reliquia": []}
	var types: Array = root.get_node("BestiaryService").get_all_ordered()
	for type: EnemyType in types:
		split[_goal(type)].append(type.id)
		_expect((type.role == EnemyType.Role.RAIDER) == (_goal(type) == "reliquia"), "%s: role and goal disagree" % type.id)
		_expect(_goal(type) != "reliquia" or type.damage_vs_relic > 0, "%s goes to the Relic but can't hurt it" % type.id)
		if type.is_boss:
			_expect(_goal(type) == "heroes", "%s: bosses stay on the heroes" % type.id)
	print("heroes %d, Obras %d, Reliquia %d of %d" % [split["heroes"].size(), split["obras"].size(), split["reliquia"].size(), types.size()])
	_expect(types.size() == 24, "24 enemies (%d)" % types.size())
	for goal: String in split:
		_expect(split[goal].size() >= MIN_TYPES, "%s: %d types, want >= %d (%s)" % [goal, split[goal].size(), MIN_TYPES, split[goal]])
	for f in range(1, cfg.max_floors + 1):
		var count := {"heroes": 0, "obras": 0, "reliquia": 0}
		var pool := cfg.enemy_pool(f)
		for i in pool.types.size():
			if pool.weight_of(i) > 0.0:
				count[_goal(pool.types[i])] += 1
		print("floor %d: %s" % [f, count])
		for goal: String in count:
			_expect(count[goal] >= 1, "floor %d: nobody goes to %s" % [f, goal])
		_expect(f < 2 or count["reliquia"] >= 2, "floor %d: %d types to the Relic, want >= 2" % [f, count["reliquia"]])

	var labels := {"heroes": "Héroes", "obras": "Obras", "reliquia": "Reliquia"}
	for type: EnemyType in types:
		var entry := BestiaryEntry.new(type.id)
		entry.seen_count = 1
		_expect(BestiaryPanel.detail_text(type, entry).contains("Objetivo: %s" % labels[_goal(type)]), "the Bestiary doesn't say %s goes to %s" % [type.id, labels[_goal(type)]])


## By the profile's first rule.
func _goal(type: EnemyType) -> String:
	var rules := type.get_target_profile().rules
	if rules[0].type == TargetRule.Type.RELIC:
		return "reliquia"
	return "obras" if rules[0].type >= TargetRule.Type.BUILDING_WORKSHOP else "heroes"
